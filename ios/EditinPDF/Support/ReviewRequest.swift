import Foundation

/// When the reader may be asked to rate the app (the system's own request, which StoreKit shows or not
/// as it sees fit): after enough saves that went well, over more than one day, and once for each version
/// of the app. It only counts: the document screen says when a save went well, and asks when nothing else
/// is going on (`DocumentScreen.countSave`).
///
/// Kept in the app's own user defaults: how many saves (no further than needed), the days of the first
/// two, and the version last asked for. Nothing of any document.
struct ReviewRequest {
    static let savesNeeded = 3
    static let daysNeeded = 2

    private static let savesKey = "reviewRequest.saves"
    private static let daysKey = "reviewRequest.days"
    private static let askedVersionKey = "reviewRequest.askedVersion"

    let defaults: UserDefaults
    /// The app's version, as people see it (`AppInfo.version`).
    let version: String
    /// Tells one day from another, in the reader's time zone.
    var calendar = Calendar(identifier: .gregorian)
    /// The clock.
    var now: () -> Date = { Date() }

    /// The app's own. Nil in a Debug build, which the UI tests run, unless it is launched with
    /// `FixtureStaging.allowReviewRequestArgument`: nothing is counted there, and nobody is asked.
    static func forThisApp(arguments: [String] = ProcessInfo.processInfo.arguments) -> ReviewRequest? {
        #if DEBUG
        guard arguments.contains(FixtureStaging.allowReviewRequestArgument) else { return nil }
        #endif
        return ReviewRequest(defaults: .standard, version: AppInfo.version)
    }

    /// A save the reader asked for went well.
    func countSave() {
        defaults.set(min(saves + 1, Self.savesNeeded), forKey: Self.savesKey)
        let today = day(of: now())
        if days.count < Self.daysNeeded, !days.contains(today) { defaults.set(days + [today], forKey: Self.daysKey) }
    }

    /// Whether the reader may be asked now.
    var isDue: Bool {
        saves >= Self.savesNeeded && days.count >= Self.daysNeeded && defaults.string(forKey: Self.askedVersionKey) != version
    }

    /// The reader was asked: not again in this version.
    func markAsked() {
        defaults.set(version, forKey: Self.askedVersionKey)
    }

    private var saves: Int { defaults.integer(forKey: Self.savesKey) }
    private var days: [String] { defaults.stringArray(forKey: Self.daysKey) ?? [] }

    /// `date`'s day, "2026-12-23".
    private func day(of date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}
