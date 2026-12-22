import UIKit

/// The file Share hands to the share sheet: the document's bytes as Save As makes them
/// (`DocumentModel.copyBytes`), written by `CopyFiles` as "<document's name>.pdf" in a folder of its own
/// under the folder of the files made for sharing (`shareRoot`, Organize's extracted pages too), which is
/// emptied at launch (`sweepShareFolders`).
enum SharedCopy {
    /// Writes `bytes` as `<name>.pdf`, complete file protection and all; files shared over an hour ago go.
    static func write(_ bytes: Data, named name: String) throws -> URL {
        sweepShareFolders(olderThan: 3600)
        return try CopyFiles.write(bytes, named: name, under: shareRoot)
    }

    /// The share sheet has finished with `file`, having `shared` it or not. One put away without sharing
    /// removes the file. One shared leaves it for the sweep: what it was shared with (a paste, another
    /// app's upload) may still read it.
    static func finished(with file: URL, shared: Bool) {
        if !shared { CopyFiles.remove(file, under: shareRoot) }
    }
}

/// Puts up the system's share sheet for a file `SharedCopy` wrote.
@MainActor
enum ShareSheet {
    /// Over `presenter`; on an iPad as a popover from `source`, the More menu's button, or, when the bar
    /// has none to point at, from `fallback` (in `presenter`'s view).
    static func present(_ file: URL, over presenter: UIViewController,
                        from source: (any UIPopoverPresentationControllerSourceItem)?, fallback: CGRect) {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        // An activity picked and then cancelled (Save to Files, say) leaves the sheet up, and is told of
        // here with its name: only the sheet going, with no name, ends it.
        var shared = false
        sheet.completionWithItemsHandler = { activity, completed, _, _ in
            if completed { shared = true }
            if activity == nil || completed { SharedCopy.finished(with: file, shared: shared) }
        }
        if let popover = sheet.popoverPresentationController {
            if let source {
                popover.sourceItem = source
            } else {
                popover.sourceView = presenter.view
                popover.sourceRect = fallback
            }
        }
        presenter.present(sheet, animated: true)
    }
}
