//! Text the engine's standard font has no letters for, redrawn by the app's drawer. The drawer here
//! draws a black box over its whole area instead of text, and keeps what it was asked for.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

mod fixtures;
mod support;

use std::sync::{Arc, Mutex, OnceLock};

use editinpdf_core::{
    DrawnText, Edit, FieldValue, PdfDocument, Rect, SaveMode, TextDrawer, TextDrawing, TextLayout,
    TileRect, set_text_drawer,
};
use support::{BLUE, RED, reopen};

#[derive(Default)]
struct BoxDrawer {
    asked: Mutex<Vec<TextDrawing>>,
}

impl TextDrawer for BoxDrawer {
    fn draw(&self, drawing: TextDrawing) -> Option<DrawnText> {
        if drawing.text.contains('🚫') {
            return None;
        }
        let lines = drawing.text.lines().count();
        let height = if drawing.grows {
            drawing
                .height
                .max(40.0 * f64::from(u32::try_from(lines).unwrap()))
        } else {
            drawing.height
        };
        let content = format!("0 0 0 rg 0 0 {} {height} re f", drawing.width);
        let pdf = one_page(drawing.width, height, &content);
        self.asked.lock().unwrap().push(drawing);
        Some(DrawnText { pdf, height })
    }
}

fn one_page(width: f64, height: f64, content: &str) -> Vec<u8> {
    let objects = [
        "<< /Type /Catalog /Pages 2 0 R >>".to_owned(),
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".to_owned(),
        format!("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {width} {height}] /Contents 4 0 R >>"),
        format!(
            "<< /Length {} >>\nstream\n{content}\nendstream",
            content.len()
        ),
    ];
    let mut pdf = "%PDF-1.4\n".to_owned();
    let mut places = Vec::new();
    for (i, object) in objects.iter().enumerate() {
        places.push(pdf.len());
        pdf += &format!("{} 0 obj\n{object}\nendobj\n", i + 1);
    }
    let xref = pdf.len();
    pdf += "xref\n0 5\n0000000000 65535 f \n";
    for place in places {
        pdf += &format!("{place:010} 00000 n \n");
    }
    pdf += &format!("trailer << /Size 5 /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
    pdf.into_bytes()
}

/// The one drawer of this test process. What it was asked for is found by its text.
fn asked(text: &str) -> Vec<TextDrawing> {
    let asked = drawer().asked.lock().unwrap();
    asked.iter().filter(|d| d.text == text).cloned().collect()
}

fn drawer() -> &'static Arc<BoxDrawer> {
    static DRAWER: OnceLock<Arc<BoxDrawer>> = OnceLock::new();
    DRAWER.get_or_init(|| {
        let drawer = Arc::new(BoxDrawer::default());
        set_text_drawer(drawer.clone());
        drawer
    })
}

fn text_box(text: &str) -> Edit {
    Edit::AddTextBox {
        page: 0,
        rect: Rect {
            x: 50.0,
            y: 300.0,
            width: 100.0,
            height: 20.0,
        },
        text: text.to_owned(),
        font_size: 12.0,
        color: RED,
        fill: None,
        border_width: 0.0,
    }
}

/// The part of `rect` of page 0 that is black, from 0 through 1.
fn black(doc: &PdfDocument, rect: Rect) -> f64 {
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    let tile = doc
        .render_tile(
            0,
            1.0,
            Some(TileRect {
                x: rect.x as u32,
                y: rect.y as u32,
                width: rect.width as u32,
                height: rect.height as u32,
            }),
        )
        .unwrap();
    let pixels = tile.rgba.as_chunks::<4>().0;
    let black = pixels
        .iter()
        .filter(|p| p[..3].iter().all(|c| *c < 40))
        .count();
    #[allow(clippy::cast_precision_loss)]
    let part = black as f64 / pixels.len() as f64;
    part
}

const INSIDE: Rect = Rect {
    x: 60.0,
    y: 305.0,
    width: 80.0,
    height: 10.0,
};

#[test]
fn a_text_box_is_drawn_by_the_drawer_in_the_edits_own_step() {
    drawer();
    let doc = PdfDocument::open(fixtures::form_doc(), None).unwrap();
    let start = doc.revision();
    doc.apply(text_box("你好 step"), start).unwrap();
    let requests = asked("你好 step");
    assert_eq!(requests.len(), 1);
    assert!((requests[0].font_size - 12.0).abs() < 0.01);
    assert_eq!(requests[0].color, RED);
    assert!(requests[0].grows);
    assert!(black(&doc, INSIDE) > 0.99);

    doc.undo().unwrap();
    assert!(!doc.can_undo(), "one step made both");
    assert!(black(&doc, INSIDE) < 0.01);
    doc.redo().unwrap();
    assert!(black(&doc, INSIDE) > 0.99);
}

#[test]
fn a_box_too_low_for_its_text_grows_downwards() {
    drawer();
    let doc = PdfDocument::open(fixtures::form_doc(), None).unwrap();
    doc.apply(text_box("長い\n文"), doc.revision()).unwrap();
    let rect = doc.annotations().pop().unwrap().rect;
    assert!((rect.y - 300.0).abs() < 0.5, "{rect:?}");
    assert!((rect.width - 100.0).abs() < 0.5, "{rect:?}");
    assert!((rect.height - 80.0).abs() < 0.5, "{rect:?}");
    let low = Rect {
        x: 60.0,
        y: 365.0,
        width: 80.0,
        height: 10.0,
    };
    assert!(black(&doc, low) > 0.99);
}

#[test]
fn the_drawing_is_kept_by_saving_moving_and_restyling() {
    drawer();
    let doc = PdfDocument::open(fixtures::form_doc(), None).unwrap();
    doc.apply(text_box("保存"), doc.revision()).unwrap();
    for mode in [SaveMode::Incremental, SaveMode::Full] {
        let again = reopen(doc.save(mode).unwrap(), None);
        assert!(black(&again, INSIDE) > 0.99, "{mode:?}");
        let info = again.annotations().pop().unwrap();
        assert_eq!(info.contents.as_deref(), Some("保存"));
        // A new colour has the engine draw the box again.
        let restyle = Edit::RestyleTextBox {
            page: 0,
            index: info.index,
            font_size: None,
            color: BLUE,
            fill: None,
            border_width: None,
        };
        again.apply(restyle, again.revision()).unwrap();
        assert!(black(&again, INSIDE) > 0.99, "{mode:?}");
        assert_eq!(asked("保存").last().unwrap().color, BLUE);
    }
}

#[test]
fn a_field_is_drawn_by_the_drawer() {
    drawer();
    let doc = PdfDocument::open(fixtures::form_doc(), None).unwrap();
    let fill = Edit::SetFieldValue {
        name: "name".to_owned(),
        value: FieldValue::Text {
            text: "陳大文".to_owned(),
        },
    };
    doc.apply(fill, doc.revision()).unwrap();
    let request = asked("陳大文").pop().unwrap();
    assert_eq!(request.layout, TextLayout::SingleLine);
    assert!((request.width - 250.0).abs() < 0.5 && (request.height - 20.0).abs() < 0.5);
    let inside = Rect {
        x: 160.0,
        y: 77.0,
        width: 200.0,
        height: 10.0,
    };
    assert!(black(&doc, inside) > 0.99);
    let again = reopen(doc.save(SaveMode::Incremental).unwrap(), None);
    assert!(black(&again, inside) > 0.99);
    let field = again.form_fields().into_iter().find(|f| f.name == "name");
    assert_eq!(field.unwrap().value, ["陳大文"]);
}

#[test]
fn text_the_engine_can_draw_and_text_the_drawer_cannot_stay_the_engines() {
    drawer();
    let doc = PdfDocument::open(fixtures::form_doc(), None).unwrap();
    doc.apply(text_box("Plain é"), doc.revision()).unwrap();
    assert!(asked("Plain é").is_empty());
    doc.apply(text_box("🚫"), doc.revision()).unwrap();
    assert!(black(&doc, INSIDE) < 0.5);
    assert_eq!(
        doc.annotations().last().unwrap().contents.as_deref(),
        Some("🚫")
    );
}
