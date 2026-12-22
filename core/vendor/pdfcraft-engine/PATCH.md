# pdfcraft-engine 0.7.1: EditinPDF patch

A copy of `crates/engine` of [PdfCraft](https://github.com/storytold/pdfcraft) v0.7.1 (MIT OR Apache-2.0; the
licence files and `NOTICE` are upstream's, unchanged). It uses every other PdfCraft crate from the submodule
`upstream/pdfcraft`, which stays unmodified.

## Why

The engine draws text boxes and form fields in Helvetica, which has Western European letters only: Chinese,
Japanese, Korean, Greek, Cyrillic and emoji come out as `?`. The bridge has the system draw such text
(`core/editinpdf-core/src/drawing.rs`) and puts the result in the file. It has to do so within the edit, so that
one undo takes back both, and the engine has no public way to change the document's objects.

## The change

In `src/lib.rs`, marked `EditinPDF patch:`:

1. `Session::apply_then`: `Session::apply` with a closure run on the changed copy before it is taken in.
   `Session::apply` calls it with a closure that does nothing.

Left out: `src/tests.rs`, its `mod tests;` line and `tests/`, which need fixtures of the upstream workspace.
`Cargo.toml` names the workspace's values and the submodule's paths.

## Moving to another engine release

Copy the new `crates/engine/src`, make the change above again, and compare:
`diff -r upstream/pdfcraft/crates/engine/src core/vendor/pdfcraft-engine/src`.
