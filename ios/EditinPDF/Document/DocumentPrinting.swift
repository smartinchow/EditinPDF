import PDFKit
import UIKit

/// Why Print printed nothing, when the document's bytes were made (`CopyFailure` says why they were not).
enum PrintFailure: Error, Equatable {
    /// This device cannot print.
    case unavailable
    /// The document's security settings forbid printing.
    case notAllowed
    /// The system could not read the document, or could not print it.
    case failed

    /// What the alert says under its title (`Strings.printFailedTitle`).
    var message: String {
        switch self {
        case .unavailable: Strings.printUnavailableMessage
        case .notAllowed: Strings.printNotAllowedMessage
        case .failed: Strings.printFailedMessage
        }
    }
}

/// What the system's print sheet is given for a document.
enum PrintJob {
    /// The PDF itself, which the system prints as it is.
    case file(Data)
    /// Its pages, drawn here: a protected document, whose bytes stay encrypted and which the print sheet
    /// has no password for. Nothing unprotected is written anywhere.
    case pages(PrintedPages)

    /// The job for `bytes` (`DocumentModel.copyBytes`), a document opened with `password` when it needed
    /// one. The engine's bridge does not say whether a document may be printed (`EditCapabilities`), so
    /// that is read from the bytes with PDFKit: with the permissions password, everything is allowed.
    static func make(from bytes: Data, password: String?) -> Result<PrintJob, PrintFailure> {
        guard let document = PDFDocument(data: bytes) else { return .failure(.failed) }
        if document.isLocked, !document.unlock(withPassword: password ?? "") { return .failure(.failed) }
        guard document.pageCount > 0 else { return .failure(.failed) }
        guard document.allowsPrinting else { return .failure(.notAllowed) }
        return .success(document.isEncrypted ? .pages(PrintedPages(document)) : .file(bytes))
    }
}

/// Draws the pages of an unlocked document for the print sheet, with their marks and filled fields: one
/// page to a sheet, in the middle, at its own size or as much smaller as the paper needs.
final class PrintedPages: UIPrintPageRenderer {
    private let document: PDFDocument
    /// Pages may be asked for off the main thread (UIPrintPageRenderer.h).
    private let lock = NSLock()

    init(_ document: PDFDocument) {
        self.document = document
        super.init()
        // What is only for the screen stays off the paper, as when the system prints a PDF itself.
        for index in 0..<document.pageCount {
            for annotation in document.page(at: index)?.annotations ?? [] where !annotation.shouldPrint {
                annotation.shouldDisplay = false
            }
        }
    }

    override var numberOfPages: Int { document.pageCount }

    /// Whether the first page is wider than it is tall: the paper is turned for it.
    var startsLandscape: Bool {
        guard let page = document.page(at: 0) else { return false }
        let size = Self.size(of: page)
        return size.width > size.height
    }

    override func drawPage(at index: Int, in printableRect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        lock.withLock {
            guard let page = document.page(at: index) else { return }
            let size = Self.size(of: page)
            let place = Self.place(for: size, in: printableRect)
            guard place.width > 0, place.height > 0 else { return }
            context.saveGState()
            defer { context.restoreGState() }
            // PDFKit draws from the bottom left up.
            context.translateBy(x: place.minX, y: place.maxY)
            context.scaleBy(x: place.width / size.width, y: -place.height / size.height)
            context.clip(to: CGRect(origin: .zero, size: size))
            page.draw(with: .cropBox, to: context)
        }
    }

    /// The size `page` is shown at: its crop box, turned as the page is.
    private static func size(of page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox).size
        return page.rotation % 180 == 0 ? box : CGSize(width: box.height, height: box.width)
    }

    /// Where a page of `size` goes in `area`: in the middle, no larger than it is. Empty for no size.
    static func place(for size: CGSize, in area: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(origin: area.origin, size: .zero) }
        let scale = min(1, area.width / size.width, area.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: area.midX - fitted.width / 2, y: area.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }
}

/// Puts up the system's print sheet.
@MainActor
enum PrintSheet {
    /// For `job`, named `name` in the print queue; on an iPad as a popover from `rect` in `view`. `failed`
    /// hears of a sheet that could not come up, and of a job that could not be printed; not of one
    /// cancelled.
    static func present(_ job: PrintJob, named name: String, from rect: CGRect, in view: UIView,
                        failed: @escaping @MainActor () -> Void) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.jobName = name
        info.outputType = .general
        controller.printingItem = nil
        controller.printPageRenderer = nil
        switch job {
        case .file(let bytes):
            controller.printingItem = bytes
        case .pages(let pages):
            info.orientation = pages.startsLandscape ? .landscape : .portrait
            controller.printPageRenderer = pages
        }
        controller.printInfo = info
        let done: UIPrintInteractionController.CompletionHandler = { controller, _, error in
            // The shared controller would keep the document otherwise.
            controller.printingItem = nil
            controller.printPageRenderer = nil
            if error != nil { failed() }
        }
        let isUp = view.traitCollection.userInterfaceIdiom == .pad
            ? controller.present(from: rect, in: view, animated: true, completionHandler: done)
            : controller.present(animated: true, completionHandler: done)
        if !isUp { failed() }
    }
}
