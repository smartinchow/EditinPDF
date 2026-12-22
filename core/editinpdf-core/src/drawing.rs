//! Text the engine's standard font has no letters for, drawn by the system instead.
//!
//! The engine draws text boxes and form fields in Helvetica, or in the form's own font, and puts `?`
//! for each character that font does not have: Chinese, Japanese, Korean, Greek, Cyrillic, emoji.
//! It marks every annotation it did that to (`pdfcraft_fonts::UNDRAWN_MARK`). After each edit
//! ([`redraw`], within the edit's own undo step) the ones the edit drew that way have their text drawn
//! by the app's [`TextDrawer`], as a small PDF with its fonts embedded, which takes the place of the
//! engine's text in the annotation's appearance. The engine's background and border stay.
//!
//! The mark is left on: it tells the engine that it may draw the annotation again (for a new colour,
//! say), which brings the `?` back, and this module then replaces them again.
//!
//! Without a drawer, or when it gives nothing, the engine's drawing stays as it is.

use std::sync::{Arc, PoisonError, RwLock};

use pdfcraft_cos::{Dict, Document, ObjRef, Object, Stream};
use pdfcraft_forms::{Field, FieldKind, Widget, flags};

use crate::RgbColor;

/// The largest side, in points, of the area text is drawn in: the most a PDF page can measure.
const MAX_SIDE: f64 = 14_400.0;
/// The name the drawn text has among an appearance's resources.
const TEXT_NAME: &[u8] = b"EPText";

/// How the text of a [`TextDrawing`] is set in its area.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq)]
pub enum TextLayout {
    /// In lines broken to the width inside the padding, from the top. The first baseline is
    /// `first_baseline` text sizes under the top padding, each next one `line_height` text sizes lower.
    Wrapped {
        first_baseline: f64,
        line_height: f64,
    },
    /// Each line of the text on a line of its own, never broken, placed as for `Wrapped`.
    Lines {
        first_baseline: f64,
        line_height: f64,
    },
    /// On one line, centred from top to bottom; line breaks are drawn as spaces.
    SingleLine,
    /// One character in the middle of each of `cells` equal cells across the whole width.
    Comb { cells: u32 },
}

/// Which side the lines of a [`TextDrawing`] are set to.
#[derive(uniffi::Enum, Clone, Copy, Debug, PartialEq)]
pub enum TextSide {
    Left,
    Center,
    Right,
}

/// Text for the app to draw.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct TextDrawing {
    pub text: String,
    pub layout: TextLayout,
    pub side: TextSide,
    /// The area's size, in points.
    pub width: f64,
    pub height: f64,
    /// The room kept free on each side of the area, in points.
    pub padding: f64,
    /// The text size, in points; 0 for the largest from 4 through 12 at which the text fits.
    pub font_size: f64,
    pub color: RgbColor,
    /// Whether the area may be drawn taller than `height`, to hold all of the text.
    pub grows: bool,
}

/// Text the app drew.
#[derive(uniffi::Record, Clone, Debug, PartialEq)]
pub struct DrawnText {
    /// A PDF of one page, as large as the area, with the text and nothing behind it.
    pub pdf: Vec<u8>,
    /// The area's height: the one asked for, or more when it `grows` and the text needs it.
    pub height: f64,
}

/// Draws text with the system's fonts. Called while an edit is made, on the thread that makes it and
/// with the document's lock held: an implementation must not call the document.
#[uniffi::export(with_foreign)]
pub trait TextDrawer: Send + Sync {
    /// `None` when the text cannot be drawn.
    fn draw(&self, drawing: TextDrawing) -> Option<DrawnText>;
}

static DRAWER: RwLock<Option<Arc<dyn TextDrawer>>> = RwLock::new(None);

/// Sets what draws the text the engine's standard font has no letters for, in every document from now
/// on. Until it is set, such text is drawn as `?`.
#[uniffi::export]
pub fn set_text_drawer(drawer: Arc<dyn TextDrawer>) {
    *DRAWER.write().unwrap_or_else(PoisonError::into_inner) = Some(drawer);
}

/// Has the drawer draw the text of every annotation that is drawn with `?` in `after` and was not
/// drawn so, or not by the same appearance, in `before`. What cannot be drawn stays as it is.
pub(crate) fn redraw(before: &Document, after: &mut Document) {
    let Some(drawer) = DRAWER
        .read()
        .unwrap_or_else(PoisonError::into_inner)
        .clone()
    else {
        return;
    };
    let Ok(pages) = pdfcraft_annot::page_refs(after) else {
        return;
    };
    let mut undrawn: Vec<(ObjRef, bool)> = Vec::new();
    for page in pages {
        let page = after.get(page);
        let Some(list) = page.as_dict().and_then(|d| d.get(b"Annots")) else {
            continue;
        };
        for r in after
            .resolve(list)
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Object::as_ref)
        {
            let now = after.get(r);
            let Some(d) = now.as_dict() else { continue };
            if pdfcraft_fonts::undrawn_mark(d).is_none() {
                continue;
            }
            let was = before.get(r);
            if was.as_dict().is_some_and(|w| {
                w.get(b"AP") == d.get(b"AP") && pdfcraft_fonts::undrawn_mark(w).is_some()
            }) {
                continue;
            }
            match d.name(b"Subtype") {
                Some(b"FreeText") => undrawn.push((r, false)),
                Some(b"Widget") => undrawn.push((r, true)),
                _ => {}
            }
        }
    }
    if undrawn.is_empty() {
        return;
    }
    let fields = if undrawn.iter().any(|(_, widget)| *widget) {
        pdfcraft_forms::fields(after)
    } else {
        Vec::new()
    };
    for (r, widget) in undrawn {
        // `None` is a box or field that stays as the engine drew it.
        let _ = if widget {
            fields
                .iter()
                .find_map(|f| f.widgets.iter().find(|w| w.obj == r).map(|w| (f, w)))
                .and_then(|(f, w)| redraw_field(after, drawer.as_ref(), f, w))
        } else {
            redraw_text_box(after, drawer.as_ref(), r)
        };
    }
}

/// Redraws the text box `r`, taller when its text needs it: its top edge and its width stay.
fn redraw_text_box(doc: &mut Document, drawer: &dyn TextDrawer, r: ObjRef) -> Option<()> {
    let object = doc.get(r);
    let d = object.as_dict()?;
    let numbers = |key: &[u8]| -> Option<[f64; 4]> {
        let list = doc.resolve(d.get(key)?);
        let list: Vec<f64> = list
            .as_array()?
            .iter()
            .filter_map(|n| doc.resolve(n).as_f64())
            .collect();
        <[f64; 4]>::try_from(list).ok()
    };
    let rect = numbers(b"Rect")?;
    let mut area = [
        rect[0].min(rect[2]),
        rect[1].min(rect[3]),
        rect[0].max(rect[2]),
        rect[1].max(rect[3]),
    ];
    let callout = d.contains(b"CL");
    if callout {
        let inset = numbers(b"RD")?;
        area = [
            area[0] + inset[0],
            area[1] + inset[1],
            area[2] - inset[2],
            area[3] - inset[3],
        ];
    }
    let (color, font_size) = pdfcraft_annot::appearance::parse_da(d);
    let border = crate::annotations::TextBoxLook::of(doc, d).border_width;
    let drawing = TextDrawing {
        text: d
            .get(b"Contents")
            .map(|o| doc.resolve(o))?
            .as_string()?
            .to_text(),
        layout: TextLayout::Wrapped {
            first_baseline: 0.9,
            line_height: 1.2,
        },
        side: side(d.int(b"Q").unwrap_or(0)),
        width: area[2] - area[0],
        height: area[3] - area[1],
        padding: 2.0 + border,
        font_size,
        color: RgbColor {
            red: color[0],
            green: color[1],
            blue: color[2],
        },
        grows: !callout,
    };
    let height = drawing.height;
    let drawn = draw(drawer, drawing)?;
    if drawn.height > height + 0.01 {
        area[1] = area[3] - drawn.height;
        let rect = Object::Array(area.iter().map(|n| Object::Real(*n)).collect());
        doc.update_dict(r, |d| d.set(b"Rect".to_vec(), rect)).ok()?;
        // The background and the border, at the new size.
        pdfcraft_annot::set_appearance(doc, r).ok()?;
    }
    replace_text(doc, r, &drawn.pdf, [area[0], area[1]])
}

/// Redraws the text of the field `f`'s `w`, set as the engine sets it.
fn redraw_field(doc: &mut Document, drawer: &dyn TextDrawer, f: &Field, w: &Widget) -> Option<()> {
    let object = doc.get(w.obj);
    let d = object.as_dict()?;
    let resolved = |d: &Dict, key: &[u8]| d.get(key).map(|o| doc.resolve(o));
    let part = |key: &[u8]| resolved(d, key).and_then(|o| o.as_dict().cloned());
    let da = resolved(d, b"DA").and_then(|o| o.as_string().map(|s| s.to_text()));
    let da = pdfcraft_forms::appearance::parse_da(da.as_deref().unwrap_or(&f.da));
    // The border, as wide as the engine draws it: twice for a bevel, whose shade is inside the line.
    let bordered = part(b"MK").is_some_and(|mk| {
        resolved(&mk, b"BC").is_some_and(|c| c.as_array().is_some_and(|c| !c.is_empty()))
    });
    let style = part(b"BS").unwrap_or_default();
    let line = resolved(&style, b"W")
        .and_then(|n| n.as_f64())
        .unwrap_or(1.0)
        .max(0.0);
    let border = match (bordered, style.name(b"S")) {
        (false, _) => 0.0,
        (true, Some(b"B" | b"I")) => 2.0 * line,
        (true, _) => line,
    };
    let quadding = resolved(d, b"Q")
        .and_then(|q| q.as_int())
        .unwrap_or(f.quadding);

    let first = f.value.first().cloned().unwrap_or_default();
    let shown = |value: &str| {
        if f.actions.format == pdfcraft_forms::af::Format::None {
            value.to_owned()
        } else {
            pdfcraft_forms::af::format_value(&f.actions.format, value)
        }
    };
    let mut font_size = da.size;
    let cells = f.max_len.and_then(|n| u32::try_from(n).ok()).unwrap_or(0);
    let (text, layout) = match f.kind {
        FieldKind::List => {
            if font_size == 0.0 {
                font_size = 12.0;
            }
            let top = resolved(d, b"TI")
                .and_then(|n| n.as_int())
                .and_then(|n| usize::try_from(n).ok())
                .unwrap_or(0);
            let lines: Vec<String> = f
                .options
                .iter()
                .skip(top)
                .map(|(_, display)| display.replace(['\n', '\r'], " "))
                .collect();
            let layout = TextLayout::Lines {
                first_baseline: 0.9,
                line_height: 1.15,
            };
            (lines.join("\n"), layout)
        }
        FieldKind::Combo => {
            let display = |v: &String| {
                f.options
                    .iter()
                    .find(|(export, _)| export == v)
                    .map_or_else(|| shown(v), |(_, display)| display.clone())
            };
            let text = f.value.iter().map(display).collect::<Vec<_>>().join(", ");
            (text, TextLayout::SingleLine)
        }
        FieldKind::Text if f.has(flags::PASSWORD) => return None,
        FieldKind::Text if f.has(flags::MULTILINE) => (
            shown(&first),
            TextLayout::Wrapped {
                first_baseline: 0.85,
                line_height: 1.15,
            },
        ),
        FieldKind::Text if f.has(flags::COMB) && cells > 0 => {
            (shown(&first), TextLayout::Comb { cells })
        }
        FieldKind::Text => (shown(&first), TextLayout::SingleLine),
        _ => return None,
    };
    // The engine lays a turned field out upright and turns the result: its box is the area.
    let normal = appearance(doc, w.obj)?;
    let bbox: Vec<f64> = normal
        .1
        .dict
        .get(b"BBox")?
        .as_array()?
        .iter()
        .filter_map(Object::as_f64)
        .collect();
    let &[left, bottom, right, top] = bbox.as_slice() else {
        return None;
    };
    let drawing = TextDrawing {
        text,
        layout,
        side: side(quadding),
        width: right - left,
        height: top - bottom,
        padding: if matches!(layout, TextLayout::Comb { .. }) {
            0.0
        } else {
            2.0 + border
        },
        font_size,
        color: color_of(&da.color),
        grows: false,
    };
    let drawn = draw(drawer, drawing)?;
    replace_text(doc, w.obj, &drawn.pdf, [left, bottom])
}

/// What the drawer makes of `drawing`; `None` for an area no text can be drawn in, too.
fn draw(drawer: &dyn TextDrawer, drawing: TextDrawing) -> Option<DrawnText> {
    let side = |n: f64| n.is_finite() && n > 0.0 && n <= MAX_SIDE;
    if drawing.text.is_empty() || !side(drawing.width) || !side(drawing.height) {
        return None;
    }
    drawer.draw(drawing).filter(|drawn| side(drawn.height))
}

/// The normal appearance of the annotation `r`: its object and what it is.
fn appearance(doc: &Document, r: ObjRef) -> Option<(ObjRef, Stream)> {
    let object = doc.get(r);
    let ap = doc.resolve(object.as_dict()?.get(b"AP")?);
    let normal = ap.as_dict()?.reference(b"N")?;
    match doc.get(normal).as_ref() {
        Object::Stream(stream) => Some((normal, stream.clone())),
        _ => None,
    }
}

/// Puts the page of `pdf` where the engine's text is in the appearance it has just drawn for `r`
/// (its one `BT` … `ET`), with the page's bottom-left corner at `at`. The clip to the box and what is
/// drawn under the text stay.
fn replace_text(doc: &mut Document, r: ObjRef, pdf: &[u8], at: [f64; 2]) -> Option<()> {
    let (normal, mut stream) = appearance(doc, r)?;
    let content = stream.decoded().ok()?;
    let start = find(&content, b"\nBT\n")? + 1;
    let end = content.windows(3).rposition(|w| w == b"ET\n")? + 3;
    if end <= start {
        return None;
    }
    let mut resources = match stream.dict.get(b"Resources") {
        Some(o) => doc.resolve(o).as_dict().cloned().unwrap_or_default(),
        None => Dict::new(),
    };
    let source = Document::open(Arc::new(pdf.to_vec())).ok()?;
    let (page, _) = pdfcraft_organize::page_as_form(doc, &source, 0).ok()?;

    let mut objects = Dict::new();
    objects.set(TEXT_NAME.to_vec(), Object::Ref(page));
    resources.set(b"XObject".to_vec(), Object::Dict(objects));
    // Nothing is set in the engine's font any more.
    resources.remove(b"Font");
    stream
        .dict
        .set(b"Resources".to_vec(), Object::Dict(resources));

    let mut new = content[..start].to_vec();
    new.extend(format!("q 1 0 0 1 {:.3} {:.3} cm /EPText Do Q\n", at[0], at[1]).bytes());
    new.extend_from_slice(&content[end..]);
    // In place: the engine made this stream for this edit, so nothing else uses it.
    doc.set(normal, Object::Stream(Stream::flate(stream.dict, &new)));
    Some(())
}

fn find(bytes: &[u8], what: &[u8]) -> Option<usize> {
    bytes.windows(what.len()).position(|w| w == what)
}

/// The side `/Q` names.
fn side(quadding: i64) -> TextSide {
    match quadding {
        1 => TextSide::Center,
        2 => TextSide::Right,
        _ => TextSide::Left,
    }
}

/// The colour a default appearance's operator sets (`0 g`, `1 0 0 rg`, `0 0 0 1 k`): black when it
/// is none of these.
fn color_of(operator: &str) -> RgbColor {
    let n: Vec<f64> = operator
        .split_whitespace()
        .filter_map(|t| t.parse::<f64>().ok())
        .map(|n| n.clamp(0.0, 1.0))
        .collect();
    let (red, green, blue) = match *n.as_slice() {
        [g] => (g, g, g),
        [r, g, b] => (r, g, b),
        [c, m, y, k] => (
            (1.0 - c) * (1.0 - k),
            (1.0 - m) * (1.0 - k),
            (1.0 - y) * (1.0 - k),
        ),
        _ => (0.0, 0.0, 0.0),
    };
    RgbColor { red, green, blue }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_default_appearance_gives_its_colour() {
        let rgb = |red, green, blue| RgbColor { red, green, blue };
        assert_eq!(color_of("0.5 g"), rgb(0.5, 0.5, 0.5));
        assert_eq!(color_of("1 0 0.25 rg"), rgb(1.0, 0.0, 0.25));
        assert_eq!(color_of("0 1 0 0 k"), rgb(1.0, 0.0, 1.0));
        assert_eq!(color_of("rubbish"), rgb(0.0, 0.0, 0.0));
    }
}
