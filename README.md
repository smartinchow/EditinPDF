# EditinPDF

A free, native iOS app for reading, organizing and annotating PDFs — fully offline, no account, no telemetry.

**Status: 1.0 is on the [App Store](https://apps.apple.com/app/editinpdf/id6824090391); 1.1 is waiting for App Review.** The viewer, page organizing, mark-up, form filling and signing
work, and the Licenses screen (More menu) lists the open-source work inside the app. Website, privacy policy and
support: [smartinchow.github.io/EditinPDF](https://smartinchow.github.io/EditinPDF/).

[![CI](https://github.com/smartinchow/EditinPDF/actions/workflows/ci.yml/badge.svg)](https://github.com/smartinchow/EditinPDF/actions/workflows/ci.yml)

EditinPDF is based on [PdfCraft](https://github.com/storytold/pdfcraft) by the ArtCraft team, an open-source
PDF engine written in pure Rust. EditinPDF is an independent project and is not affiliated with or endorsed by
the ArtCraft team or Adobe Inc.

<table>
  <tr>
    <td><img src="docs/screenshots/m2/04-organize-iphone.png" width="170" alt="Organizing pages: two pages selected"></td>
    <td><img src="docs/screenshots/m3/06-shapes.png" width="170" alt="A rectangle, an oval, a line and an arrow drawn on a page"></td>
    <td><img src="docs/screenshots/m3/08-comments-iphone.png" width="170" alt="The Comments list with a highlight and a note"></td>
    <td><img src="docs/screenshots/m3/10-form-iphone.png" width="170" alt="Filling in a form: choosing from a list"></td>
    <td><img src="docs/screenshots/m3/12-sign.png" width="170" alt="A saved signature placed twice on a page"></td>
  </tr>
  <tr>
    <td align="center">Organize pages</td>
    <td align="center">Shapes and arrows</td>
    <td align="center">Comments list</td>
    <td align="center">Fill in forms</td>
    <td align="center">Sign</td>
  </tr>
</table>

The screenshots show sample documents made for testing. More are in [docs/screenshots](docs/screenshots/).

## What works today

On iPhone and iPad (iOS 17 and later; tested on the iOS 26.5 and 27.1 simulators, including iPhone Duo):

- **Open** a PDF from the Files document browser. A password-protected file asks for its password; a file that
  is not a readable PDF says so and closes.
- **Read**: scroll through the pages and pinch to zoom, up to 8x. Pages are drawn in tiles, so deep zoom stays
  sharp, and the page indicator shows where you are.
- **Thumbnails**: a sheet of page thumbnails; tap one to jump to that page.
- **Search** for text: hits are highlighted on the pages, and you can step through them or pick one from the list.
- **Select and copy** text: long-press a word, drag the handles to extend the selection, then Copy.
- **Organize pages**: select several pages, drag to reorder, rotate, delete, insert a blank page, insert the
  pages of another PDF, and extract pages to a new PDF to share or save.
- **Undo and redo** every change (the last 100). A new blank document can be started from the file browser.
- **You choose when to save.** Nothing is written to the original file until you choose **Save** (in the More
  menu, or ⌘S with a keyboard); "Edited" under the document's name says there is something to save. Save writes
  an incremental update that keeps the original bytes (a damaged file is the exception: see Known issues). Going
  **Back** (or ⌘W) with unsaved changes asks whether to **Save**, **Save As…** (a copy where you choose, leaving
  the original as it was), **Discard Changes** (the original stays as it was at the last Save) or Cancel.
  Duplicate, in the document's title menu, copies the file as last saved. If the app is stopped before you choose
  (iOS ends it in the background, or you close it from the app switcher), your unsaved changes are kept on your
  device, in the app's own folder with file protection and excluded from backups, and offered when you open the
  same document again (**Restore** or **Discard**; if the file has changed since, **Save As…** or **Discard**);
  kept changes not reopened within 30 days are deleted.
- **Mark up**: a Markup mode with a tool palette (a bar at the bottom on iPhone, a side palette on iPad). Each
  tool remembers its colour and line width.
  - **Text markup**: highlight, underline and strikethrough over text you drag across. With text selected,
    picking Highlight, Underline or Strikethrough in the palette marks it; picked over text that already
    has that mark, it takes the mark off (the selection's menu offers Remove Highlight and the like).
  - **Draw** with a finger or an Apple Pencil.
  - **Shapes and arrows**: rectangle, oval, line and arrow, with an optional fill for rectangles and ovals.
  - **Text boxes** and **notes**: type on the page, or leave a sticky note. While you type in a text box, a bar
    over the keyboard sets its text size and colour, a background and a border; Select's **Format** changes them
    later. Any language can be typed, and emoji, here and in form fields.
  - **Select, move, edit and delete** marks and notes. The **eraser** deletes whole marks it touches.
  - **Comments**: Select's **Comment** writes a comment on any mark (a highlight, a drawing, a shape, a
    signature); a note's and a text box's text are their comments. The **Comments list** shows every comment by
    page, with the kind of mark, its author and when it changed, and can show only the marks with a comment or
    all of them. Tap a comment to write or change it, tap the arrow beside it to jump to its mark, swipe to delete
    it, or use **Add Comment** to put a new one where you tap.
- **Fill in forms**: text fields, check boxes, radio buttons, and lists (drop-down and list boxes).
- **Sign**: draw your signature once, then place it on any page, as often as you need. It is a drawn mark on the
  page, not a digital signature. The saved signature is stored only on your device, in the app's own folder with
  file protection, and is excluded from backups.
- **Save As…** from the More menu: the document with all its changes, saved in the folder and under the name you
  choose (the name offered is the document's, with " copy"). The original file stays as it was, and the document
  stays open with its changes unsaved. A copy of a password-protected document keeps its password.
- **Share** from the More menu: a PDF of the document as it is on screen, unsaved changes included, through the
  share sheet. Nothing is saved to the original, and a password-protected document keeps its password.
- **Print** from the More menu: the document as it is on screen, with its marks and filled-in fields. A document
  whose security settings forbid printing says so.
- **Send Feedback** from the More menu: an email to info@consultin.ai, ready to write, that names the app's
  version, the system and the device model, and nothing of your documents. Your own mail app sends it (where none is
  set up, the app shows the address to copy); EditinPDF itself sends nothing.

The privacy manifest declares no tracking and no data collected; the App Store listing says "Data Not Collected".
The More menu's Licenses item shows `docs/THIRD-PARTY-NOTICES.md`, which is bundled into the app.

## Known issues

- iOS 17 and 18 are untested (Xcode 27 offers no simulator runtime for them).
- Apple Pencil has only been tested in the simulator, which sends finger touches. Drawing and signing use
  PencilKit's any-input policy and the other tools use ordinary drags, so a Pencil should work, but it has not
  been tried on a device.
- Text boxes are not offered on a page that has been turned (rotated), because the engine draws their text
  sideways there. Turn the page back first. The other tools are offered on turned pages.
- Pages extracted from a password-protected PDF are written without the password. The Organize screen says so.
- Forms that compute values with their own scripts (totals, formatting) are not recalculated: EditinPDF doesn't
  run scripts in documents. The usual built-in sums and number and date formats still work.
- A damaged file is written out in full the first time it changes, rather than keeping its original bytes and
  adding the changes after them. A damaged file that is digitally signed can't be changed at all, since that would
  break its signatures; the app says so.
- Undo goes back at most 100 changes.
- Comments have no replies or threads yet, and the app does not ask for an author name, so comments it writes
  have none (replies other apps wrote are kept in the file, not shown). Both are the next step for comments.
- Text boxes have no bold, italic, alignment or choice of font: the engine sets them in one standard font
  (Helvetica). A new text size or background is made by adding the text box again with the same text and author,
  so it loses what other PDF apps may have set on it (its pop-up, its name and creation date, its alignment and
  opacity) and is drawn over other marks. A text box with replies, or whose text is all rich text, or a callout,
  can only change its colour and border.
- The fonts for text outside the Latin alphabet in text boxes and form fields are the system's, embedded in the
  file, so every PDF app shows it. An app that draws a form field again itself (the file asks for that) may not
  have such a font. A text box written as "?" by EditinPDF 1.0 is drawn properly once its text or colour is changed.
- The iOS 27 SDK marks `ReferenceFileDocument` and the `DocumentGroup` initializer the app uses as deprecated, in
  favour of a `Document` protocol that needs iOS 27. The app supports iOS 17, so it keeps them. The build prints
  no warning for this today; the switch comes when the minimum moves to iOS 27.

## Feedback and support

Send feedback from the app's More menu, or email info@consultin.ai. Bug reports and pull requests are welcome on GitHub.

## Building

Requirements: macOS with Xcode 27 (iOS 27 SDK), [Homebrew](https://brew.sh).

```sh
git clone --recurse-submodules https://github.com/smartinchow/EditinPDF
cd EditinPDF
make setup          # rustup + iOS targets, cmake, xcodegen, and the engine submodule
make xcframework    # builds the Rust core for device, simulator and macOS, generates the Swift bindings
make ios            # generates EditinPDF.xcodeproj and builds for the simulator
```

Then open `ios/EditinPDF.xcodeproj` in Xcode and run. The XCFramework and the generated Swift bindings are build
output, not committed: run `make xcframework` again after changing anything in `core/` or `upstream/`.

`make help` lists the targets:

| Target | What it does |
|---|---|
| `make setup` | Installs rustup, cmake and XcodeGen with Homebrew, selects stable Rust with the iOS targets, fetches the engine submodule |
| `make core` | Builds the Rust core for the Mac (a fast check) |
| `make core-test` | Runs the Rust test suite of the bridge |
| `make lint` | `cargo fmt --check` and clippy with warnings denied |
| `make xcframework` | Builds the Rust core for device, simulator and macOS, generates the Swift bindings, assembles the XCFramework |
| `make project` | Generates `ios/EditinPDF.xcodeproj` from `ios/project.yml` |
| `make ios` | Builds the app for the simulator |
| `make test` | `cargo test`, the Swift package's tests, then the app's unit and UI tests on a simulator: the first iPhone on the newest iOS runtime installed, passing over runtimes whose document browser cannot list the app's folder, see `scripts/pick-simulator.sh` (pin one with `SIM_UDID=<udid>`). The result bundle is `ios/build/EditinPDF.xcresult` |
| `make release-check` | Builds Release for the simulator and fails if the app contains any PDF (the UI tests' sample documents are Debug-only) |
| `make update-upstream TAG=v0.8.0` | Moves the engine to a newer PdfCraft release and re-runs the bridge tests |
| `make clean` | Removes the build output |
| `make notices` | Rewrites `docs/THIRD-PARTY-NOTICES.md`, the text of the Licenses screen: every Rust crate linked into the iOS app (`cargo about`, normal dependencies, iOS targets; installed on first use), PdfCraft's license files and NOTICE, the fonts and data the engine compiles in, the vendored `num_threads`, and EditinPDF's own license, with each license text once. The output is the same on every run; run it again and commit the file after `Cargo.lock` or the engine changes |

The Xcode targets print only warnings and errors (`-quiet`); `make test XCFLAGS=` prints everything.

## Project layout

The Rust core in `core/` wraps the engine and exposes a typed API to Swift through
[UniFFI](https://mozilla.github.io/uniffi-rs/); the SwiftUI app in `ios/` (iPhone and iPad, iOS 17+) links it as an
XCFramework, through a Swift package.

```
core/                    Rust workspace
  editinpdf-core/        the bridge crate: wraps the engine, exposes a typed API to Swift through UniFFI
  uniffi-bindgen/        the binding generator, run by core/scripts/build-xcframework.sh
  scripts/               build-xcframework.sh: device, simulator and macOS libraries -> Swift bindings -> XCFramework
  vendor/num_threads/    a patched copy of one dependency that does not compile for iOS (docs/adr/0001)
  vendor/pdfcraft-engine/  the engine's session crate with one added method (its PATCH.md); its other crates are
                         the submodule's
ios/
  project.yml            XcodeGen spec; EditinPDF.xcodeproj is generated from it and committed
  Config/Base.xcconfig   bundle identifier and version numbers
  EditinPDF/             the SwiftUI app, in folders by feature:
    App/                   the app entry and the document scene
    Document/              the document model, the edit queue and saving (docs/adr/0002)
    Viewer/                the tiled page view, zoom and the screen around it
    Thumbnails/ Search/ Selection/    thumbnails, search, select and copy text
    Organize/              the page grid: reorder, rotate, delete, insert, extract
    Markup/                the tool palette, drawing, shapes, text boxes, notes, select and erase, the Comments list
    Forms/                 filling in form fields
    Sign/                  the drawn signature and where it is kept
    Open/ Support/         the password prompt; user-visible strings and diagnostics
  EditinPDFCore/         Swift package around the XCFramework (the bindings and the XCFramework are build output)
  EditinPDFTests/        unit tests
  EditinPDFUITests/      UI tests, and the sample PDFs only Debug builds bundle
scripts/                 helpers shared by make and CI: pick-simulator.sh, check-release-bundle.sh
upstream/pdfcraft/       the PdfCraft engine, a git submodule pinned to a release tag, never modified here
docs/                    design spec, plans and architecture decision records (ADRs)
.github/workflows/       CI
```

Design notes live in [docs/superpowers/specs](docs/superpowers/specs/). The build spike and its numbers are in
[docs/adr/0001-ios-build-spike.md](docs/adr/0001-ios-build-spike.md); how edits, undo and saving fit together is in
[docs/adr/0002-editing.md](docs/adr/0002-editing.md).

## Continuous integration

`.github/workflows/ci.yml` runs on pull requests and by hand (`gh workflow run CI`, or Run workflow on the
Actions tab), not on every push to `main`, on GitHub's `xcode-27` macOS image (Xcode 27 is in public preview there and not on `macos-latest` yet). It checks Rust formatting, clippy and
the Rust tests; builds the XCFramework; runs the Swift package tests; checks that the committed Xcode project is
what `project.yml` generates; runs the app's unit and UI tests on a simulator chosen from what the runner has; and
builds Release to check that no PDF ships in the app. Day to day, the checks are `make lint test release-check`
on a Mac, which run the same ones; after `make project`, `git status` shows whether the committed Xcode project
was out of date.

## Contributing, and updating the engine

Run `make lint test release-check` before sending a change. Two files are generated from others, so change the
source and regenerate: `ios/EditinPDF.xcodeproj` from `ios/project.yml` (`make project`; commit both), and the
Swift bindings from the Rust API (`make xcframework`; not committed).

The engine lives in `upstream/pdfcraft/` and is never edited here: a change it needs goes into the bridge in
`core/`, or upstream. The one exception is a copy of its `engine` crate in `core/vendor/pdfcraft-engine/`, with one
method added; `PATCH.md` there says why, and how to bring it to a new release, which comes first. To move to a newer
release:

```sh
make update-upstream TAG=v0.8.0    # fetches tags, checks the release out, re-runs the Rust tests
make xcframework test              # rebuild the libraries, then run the app's tests against them
git add upstream/pdfcraft core/Cargo.lock && git commit
```

If upstream's own `[patch.crates-io]` entries change, mirror them in `core/Cargo.toml`: Cargo only honours patches
declared in the root workspace. The vendored `num_threads` copy can go once a release of that crate compiles for
iOS.

## License

EditinPDF's own code is dual-licensed under [MIT](LICENSE-MIT) or [Apache-2.0](LICENSE-APACHE), at your option.
The PdfCraft engine and the fonts and other assets it bundles keep their own licenses. The full list is in
the app's Licenses screen and in [`docs/THIRD-PARTY-NOTICES.md`](docs/THIRD-PARTY-NOTICES.md) (made by `make notices`).
