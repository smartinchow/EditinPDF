import EditinPDFCore
import PDFKit
import UIKit
import XCTest
@testable import EditinPDF

/// Share and Print: the file the share sheet gets, and what the print sheet is given for a document,
/// protected or not. The bytes are Save As's (`SaveCopyTests`).
@MainActor
final class SharePrintTests: XCTestCase {
    private let red = RgbColor(red: 1, green: 0, blue: 0)

    /// A model of `<fixture>.pdf`, unlocked with `password` when one is given.
    private func openModel(_ fixture: String, password: String? = nil) async throws -> DocumentModel {
        let model = isolatedModel(bytes: try fixtureData(fixture))
        if let password {
            let opened = await model.unlock(password: password)
            XCTAssertTrue(opened)
        }
        await model.settle()
        return model
    }

    /// A red box, filled, on page 0 of the model's document, at `rect` as the page is shown.
    private func addRedBox(to model: DocumentModel, at rect: Rect) async {
        let added = await model.perform(.addShape(page: 0, kind: .rectangle, rect: rect, color: red, fill: red, width: 2),
                                        named: Strings.actionAddAnnotation, touching: [0])
        XCTAssertTrue(added)
    }

    /// The model's document as PDFKit reads the bytes that are printed.
    private func printedDocument(of model: DocumentModel) async throws -> PDFDocument {
        let bytes = try await model.copyBytes().get()
        return try XCTUnwrap(PDFDocument(data: bytes))
    }

    /// The pages a job draws, nil for the file itself.
    private func pages(of job: PrintJob) -> PrintedPages? {
        if case .pages(let pages) = job { pages } else { nil }
    }

    /// Page `index` as `pages` draws it on paper of `size`, no margins, one pixel to a point.
    private func image(of pages: PrintedPages, page index: Int = 0, on size: CGSize) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            pages.drawPage(at: index, in: CGRect(origin: .zero, size: size))
        }
        return try XCTUnwrap(image.cgImage)
    }

    /// The part of `rect` in `image` whose pixels pass `matches` (red, green, blue: 0 to 255), 0 to 1.
    private func share(of rect: CGRect, in image: CGImage, matching matches: (UInt8, UInt8, UInt8) -> Bool) throws -> Double {
        let part = try XCTUnwrap(image.cropping(to: rect))
        let width = part.width, height = part.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let hits = stride(from: 0, to: pixels.count, by: 4).filter { matches(pixels[$0], pixels[$0 + 1], pixels[$0 + 2]) }
        return Double(hits.count) / Double(width * height)
    }

    private nonisolated func isRed(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool { r > 200 && g < 60 && b < 60 }
    private nonisolated func isDark(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Bool { r < 110 && g < 110 && b < 110 }

    /// A one-page PDF whose security settings forbid printing: opened by "reader", all of it allowed to "owner".
    private func pdfNotToBePrinted() throws -> Data {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let info: [CFString: Any] = [kCGPDFContextUserPassword: "reader", kCGPDFContextOwnerPassword: "owner",
                                     kCGPDFContextAllowsPrinting: false]
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    // MARK: Share

    /// The file is the document's own name, no " copy", in the folder of files made for sharing; it goes
    /// when the sheet is put away, and stays for what it was shared with otherwise.
    func testTheSharedFileHasTheDocumentsNameAndGoesWhenNotShared() async throws {
        let model = try await openModel("sample")
        await addRedBox(to: model, at: Rect(x: 100, y: 100, width: 100, height: 100))
        let bytes = try await model.copyBytes().get()
        XCTAssertTrue(model.hasUnsavedChanges, "sharing saves nothing")

        let file = try SharedCopy.write(bytes, named: "Report 1/2")
        addTeardownBlock { CopyFiles.remove(file, under: shareRoot) }
        XCTAssertEqual(file.lastPathComponent, "Report 1-2.pdf")
        XCTAssertEqual(file.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL, shareRoot.standardizedFileURL)
        let shared = try PdfDocument.open(bytes: Data(contentsOf: file), password: nil)
        XCTAssertEqual(shared.annotations().map(\.kind), [.rectangle], "the change not saved yet")

        SharedCopy.finished(with: file, shared: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        SharedCopy.finished(with: file, shared: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
    }

    /// What was shared and left goes with the sweep at launch.
    func testTheSweepAtLaunchRemovesWhatWasShared() throws {
        let file = try SharedCopy.write(try fixtureData("hello"), named: "hello")
        sweepShareFolders(olderThan: 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    // MARK: Print

    /// An unprotected document is printed by the system from the same bytes, which it can print.
    func testAnUnprotectedDocumentIsPrintedAsItsBytes() async throws {
        let model = try await openModel("sample")
        await addRedBox(to: model, at: Rect(x: 100, y: 100, width: 100, height: 100))
        let bytes = try await model.copyBytes().get()
        guard case .file(let printed) = try PrintJob.make(from: bytes, password: nil).get() else { return XCTFail("not the file") }
        XCTAssertEqual(printed, bytes)
        XCTAssertTrue(UIPrintInteractionController.canPrint(printed))
    }

    /// Every mark the app makes, and every form field, is flagged to be printed (its `/F` print flag): the
    /// system leaves out those that are not.
    func testEveryMarkAndFieldIsFlaggedToPrint() async throws {
        let model = try await openModel("form")
        let box = Rect(x: 100, y: 300, width: 100, height: 50)
        let edits: [Edit] = [
            .addShape(page: 0, kind: .rectangle, rect: box, color: red, fill: nil, width: 2),
            .addLine(page: 0, from: Point(x: 50, y: 400), to: Point(x: 150, y: 450), arrow: true, color: red, width: 2),
            .addInk(page: 0, strokes: [[Point(x: 50, y: 500), Point(x: 90, y: 520)]], color: red, width: 2),
            .addSignature(page: 0, strokes: [[Point(x: 50, y: 550), Point(x: 90, y: 570)]], color: red, width: 2),
            .addTextBox(page: 0, rect: Rect(x: 300, y: 400, width: 200, height: 40), text: "Typed", fontSize: 14, color: red, fill: nil, borderWidth: 0),
            .addTextMarkup(page: 0, kind: .highlight, rects: [Rect(x: 72, y: 72, width: 40, height: 14)], color: red, contents: ""),
            .addNote(page: 0, at: Point(x: 400, y: 500), contents: "Note", color: red),
        ]
        for edit in edits {
            let made = await model.perform(edit, named: Strings.actionAddAnnotation, touching: [0])
            XCTAssertTrue(made, "\(edit)")
        }
        let document = try await printedDocument(of: model)
        // A note's pop-up window is no mark of its own.
        let annotations = try XCTUnwrap(document.page(at: 0)).annotations.filter { $0.type != "Popup" }
        XCTAssertGreaterThanOrEqual(annotations.count, edits.count + 5)
        for annotation in annotations {
            XCTAssertTrue(annotation.shouldPrint, "\(annotation.type ?? "?") would not print")
        }
    }

    /// A protected document's bytes stay encrypted, so its pages are drawn, with its marks, unlocked with
    /// the password it was opened with; without it, it says it could not be printed.
    func testAProtectedDocumentPrintsItsPagesWithItsMarks() async throws {
        let model = try await openModel("locked", password: "hunter2")
        await addRedBox(to: model, at: Rect(x: 100, y: 300, width: 200, height: 100))
        let bytes = try await model.copyBytes().get()
        let pages = try XCTUnwrap(self.pages(of: try PrintJob.make(from: bytes, password: model.openedWithPassword).get()))
        XCTAssertEqual(pages.numberOfPages, model.pageCount)

        let paper = CGSize(width: model.pages[0].widthPt, height: model.pages[0].heightPt)
        let image = try self.image(of: pages, on: paper)
        XCTAssertGreaterThan(try share(of: CGRect(x: 110, y: 310, width: 180, height: 80), in: image, matching: isRed), 0.99, "the mark")
        XCTAssertEqual(try share(of: CGRect(x: 110, y: 420, width: 180, height: 80), in: image, matching: isRed), 0, "only there")

        guard case .failure(.failed) = PrintJob.make(from: bytes, password: nil) else { return XCTFail("printed with no password") }
    }

    /// What was filled in a form prints: the field's place has the text.
    func testAFilledFieldPrints() async throws {
        let model = try await openModel("form")
        // `name`: [150 700 400 720] from the bottom of a US Letter page.
        let place = CGRect(x: 152, y: 74, width: 120, height: 16)
        let paper = CGSize(width: 612, height: 792)
        let empty = PrintedPages(try await printedDocument(of: model))
        XCTAssertEqual(try share(of: place, in: try self.image(of: empty, on: paper), matching: isDark), 0)

        let filled = await model.perform(.setFieldValue(name: "name", value: .text(text: "WWWWWWWW")), named: Strings.actionAddAnnotation, touching: [0])
        XCTAssertTrue(filled)
        let pages = PrintedPages(try await printedDocument(of: model))
        XCTAssertGreaterThan(try share(of: place, in: try self.image(of: pages, on: paper), matching: isDark), 0.02)
    }

    /// A turned page prints as it is shown: turned, a mark on it where the reader put it.
    func testATurnedPagePrintsAsShown() async throws {
        let model = try await openModel("sample")
        let turned = await model.perform(.rotatePages(pages: [0], degrees: 90), named: Strings.actionRotate, touching: [0])
        XCTAssertTrue(turned)
        await addRedBox(to: model, at: Rect(x: 600, y: 40, width: 100, height: 60))
        XCTAssertEqual(model.pages[0].widthPt, 792)
        let pages = PrintedPages(try await printedDocument(of: model))
        XCTAssertTrue(pages.startsLandscape)
        let image = try self.image(of: pages, on: CGSize(width: 792, height: 612))
        XCTAssertGreaterThan(try share(of: CGRect(x: 605, y: 45, width: 90, height: 50), in: image, matching: isRed), 0.99)
    }

    /// Security settings that forbid printing are kept: the job says so. The permissions password allows it.
    func testADocumentThatForbidsPrintingIsNotPrinted() async throws {
        let bytes = try pdfNotToBePrinted()
        let model = isolatedModel(bytes: bytes)
        let opened = await model.unlock(password: "reader")
        XCTAssertTrue(opened)
        await model.settle()
        let copy = try await model.copyBytes().get()
        guard case .failure(.notAllowed) = PrintJob.make(from: copy, password: model.openedWithPassword) else { return XCTFail("printed") }
        XCTAssertNotNil(pages(of: try PrintJob.make(from: copy, password: "owner").get()))
        XCTAssertEqual(CopyAlert.print(PrintFailure.notAllowed),
                       CopyAlert(title: Strings.printFailedTitle, message: Strings.printNotAllowedMessage))
    }

    /// A document with only a permissions password, whose settings forbid changes and not printing, prints.
    func testADocumentThatOnlyForbidsChangesPrints() throws {
        for fixture in ["restricted-form", "owner-only"] {
            let job = try PrintJob.make(from: try fixtureData(fixture), password: nil).get()
            XCTAssertNotNil(pages(of: job), fixture)
        }
    }

    func testBytesThatAreNoPDFAreNotPrinted() {
        guard case .failure(.failed) = PrintJob.make(from: Data("no PDF".utf8), password: nil) else { return XCTFail("printed") }
    }

    func testAPageIsCentredAndOnlyEverMadeSmaller() {
        let paper = CGRect(x: 10, y: 20, width: 600, height: 800)
        XCTAssertEqual(PrintedPages.place(for: CGSize(width: 200, height: 400), in: paper), CGRect(x: 210, y: 220, width: 200, height: 400))
        XCTAssertEqual(PrintedPages.place(for: CGSize(width: 1200, height: 800), in: paper), CGRect(x: 10, y: 220, width: 600, height: 400))
        XCTAssertEqual(PrintedPages.place(for: .zero, in: paper).size, .zero)
    }

    // MARK: Alerts

    /// Each says what did not happen: shared, or printed, never "saved".
    func testTheAlertsNameWhatWasAskedFor() {
        XCTAssertEqual(CopyAlert.saveAs(.failed), CopyAlert(title: Strings.copyFailedTitle, message: Strings.copyFailedMessage))
        XCTAssertEqual(CopyAlert.share(.waitingNotAdded), CopyAlert(title: Strings.shareFailedTitle, message: Strings.shareWaitingNotAddedMessage))
        XCTAssertEqual(CopyAlert.share(.failed).message, Strings.shareFailedMessage)
        XCTAssertEqual(CopyAlert.print(CopyFailure.waitingNotAdded), CopyAlert(title: Strings.printFailedTitle, message: Strings.printWaitingNotAddedMessage))
        XCTAssertEqual(CopyAlert.print(PrintFailure.unavailable).message, Strings.printUnavailableMessage)
        XCTAssertEqual(CopyAlert.print(CopyFailure.signed).message, Strings.copySignedMessage)
    }
}
