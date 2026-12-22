import XCTest
@testable import EditinPDF

/// When the reader may be asked for a rating: three saves that went well, on two days, once a version.
final class ReviewRequestTests: XCTestCase {
    private var defaults = UserDefaults()
    /// The clock: 2026-12-23, 10:00 UTC.
    private var time = Date(timeIntervalSince1970: 1_798_020_000)
    private let day: TimeInterval = 86_400

    override func setUpWithError() throws {
        let suite = "EditinPDFTests.reviewRequest"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
    }

    /// The request of the app at `version`, made anew as each launch makes it.
    private func request(version: String = "1.1") throws -> ReviewRequest {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        return ReviewRequest(defaults: defaults, version: version, calendar: calendar, now: { self.time })
    }

    func testNothingIsDueAtFirst() throws {
        XCTAssertFalse(try request().isDue)
    }

    func testManySavesOnOneDayAreNotEnough() throws {
        for _ in 0..<10 { try request().countSave() }
        XCTAssertFalse(try request().isDue)
    }

    func testTwoSavesOnTwoDaysAreNotEnough() throws {
        try request().countSave()
        time += day
        try request().countSave()
        XCTAssertFalse(try request().isDue)
    }

    func testTheThirdSaveOnASecondDayIsDue() throws {
        try request().countSave()
        try request().countSave()
        time += day
        XCTAssertFalse(try request().isDue, "a new day alone is not enough")
        try request().countSave()
        XCTAssertTrue(try request().isDue)
    }

    /// Days of the calendar, not spans of 24 hours: a save before midnight and one after are two days.
    func testDaysAreTheCalendars() throws {
        time += 13.9 * 3600   // 23:54
        try request().countSave()
        try request().countSave()
        time += 600           // 00:04
        try request().countSave()
        XCTAssertTrue(try request().isDue)
    }

    func testAskedOnceForEachVersion() throws {
        for _ in 0..<3 {
            try request().countSave()
            time += day
        }
        try request().markAsked()
        XCTAssertFalse(try request().isDue)
        for _ in 0..<5 {
            time += day
            try request().countSave()
        }
        XCTAssertFalse(try request().isDue, "not again in this version")
        XCTAssertTrue(try request(version: "1.2").isDue, "the next one may ask")
    }

    /// A Debug build, which the UI tests run, counts and asks nothing unless told to at launch.
    func testADebugBuildDoesNotAskUnlessToldTo() {
        XCTAssertNil(ReviewRequest.forThisApp(arguments: ["EditinPDF"]))
        XCTAssertNil(ReviewRequest.forThisApp(arguments: ["EditinPDF", "-openFixture", "sample.pdf", "-ApplePersistenceIgnoreState", "YES"]))
        XCTAssertNil(ReviewRequest.forThisApp(), "nor do these tests")
        XCTAssertNotNil(ReviewRequest.forThisApp(arguments: ["EditinPDF", FixtureStaging.allowReviewRequestArgument]))
    }
}
