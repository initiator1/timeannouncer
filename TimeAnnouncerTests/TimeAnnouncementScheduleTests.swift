import XCTest
@testable import TimeAnnouncer

final class TimeAnnouncementScheduleTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testClockAlignedCompatibilityOnlyAllowsHourDivisors() {
        XCTAssertTrue(TimeAnnouncementSchedule.isClockAlignedCompatibleInterval(5))
        XCTAssertTrue(TimeAnnouncementSchedule.isClockAlignedCompatibleInterval(15))
        XCTAssertTrue(TimeAnnouncementSchedule.isClockAlignedCompatibleInterval(30))
        XCTAssertTrue(TimeAnnouncementSchedule.isClockAlignedCompatibleInterval(60))

        XCTAssertFalse(TimeAnnouncementSchedule.isClockAlignedCompatibleInterval(0))
        XCTAssertFalse(TimeAnnouncementSchedule.isClockAlignedCompatibleInterval(7))
        XCTAssertFalse(TimeAnnouncementSchedule.isClockAlignedCompatibleInterval(90))
    }

    func testThirtyMinuteClockAlignedBoundaries() {
        XCTAssertTrue(TimeAnnouncementSchedule.isClockAlignedAnnouncementTime(
            at: date(hour: 10, minute: 0, second: 0),
            intervalMinutes: 30,
            gracePeriod: 2,
            calendar: calendar
        ))
        XCTAssertTrue(TimeAnnouncementSchedule.isClockAlignedAnnouncementTime(
            at: date(hour: 10, minute: 30, second: 1),
            intervalMinutes: 30,
            gracePeriod: 2,
            calendar: calendar
        ))
        XCTAssertFalse(TimeAnnouncementSchedule.isClockAlignedAnnouncementTime(
            at: date(hour: 10, minute: 59, second: 0),
            intervalMinutes: 30,
            gracePeriod: 2,
            calendar: calendar
        ))
    }

    func testDelayUsesNextThirtyMinuteBoundary() {
        let delay = TimeAnnouncementSchedule.delayToNextClockAlignedBoundary(
            from: date(hour: 10, minute: 29, second: 30),
            intervalMinutes: 30,
            calendar: calendar
        )

        XCTAssertEqual(delay, 30, accuracy: 0.001)
    }

    func testOvernightQuietHoursIsHalfOpenAcrossMidnight() {
        let start = 22 * 60 // 22:00
        let end = 7 * 60    // 07:00

        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 21, minute: 59, second: 59),
            startMinutes: start,
            endMinutes: end,
            calendar: calendar
        ))
        XCTAssertTrue(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 22, minute: 0, second: 0),
            startMinutes: start,
            endMinutes: end,
            calendar: calendar
        ))
        XCTAssertTrue(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 0, minute: 0, second: 0),
            startMinutes: start,
            endMinutes: end,
            calendar: calendar
        ))
        XCTAssertTrue(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 6, minute: 59, second: 59),
            startMinutes: start,
            endMinutes: end,
            calendar: calendar
        ))
        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 7, minute: 0, second: 0),
            startMinutes: start,
            endMinutes: end,
            calendar: calendar
        ))
    }

    func testSameDayAndMidnightBoundaryQuietHours() {
        // Same-day window: 09:00–17:00
        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 8, minute: 59, second: 0),
            startMinutes: 9 * 60,
            endMinutes: 17 * 60,
            calendar: calendar
        ))
        XCTAssertTrue(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 9, minute: 0, second: 0),
            startMinutes: 9 * 60,
            endMinutes: 17 * 60,
            calendar: calendar
        ))
        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 17, minute: 0, second: 0),
            startMinutes: 9 * 60,
            endMinutes: 17 * 60,
            calendar: calendar
        ))

        // Midnight start: 00:00–06:00
        XCTAssertTrue(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 0, minute: 0, second: 0),
            startMinutes: 0,
            endMinutes: 6 * 60,
            calendar: calendar
        ))
        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 23, minute: 59, second: 0),
            startMinutes: 0,
            endMinutes: 6 * 60,
            calendar: calendar
        ))

        // Midnight end: 22:00–00:00
        XCTAssertTrue(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 23, minute: 59, second: 0),
            startMinutes: 22 * 60,
            endMinutes: 0,
            calendar: calendar
        ))
        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 0, minute: 0, second: 0),
            startMinutes: 22 * 60,
            endMinutes: 0,
            calendar: calendar
        ))
    }

    func testEqualOrInvalidQuietHoursNeverSilenceAnnouncements() {
        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 12, minute: 0, second: 0),
            startMinutes: 12 * 60,
            endMinutes: 12 * 60,
            calendar: calendar
        ))
        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 12, minute: 0, second: 0),
            startMinutes: -1,
            endMinutes: 7 * 60,
            calendar: calendar
        ))
        XCTAssertFalse(TimeAnnouncementSchedule.isInQuietHours(
            at: date(hour: 12, minute: 0, second: 0),
            startMinutes: 22 * 60,
            endMinutes: 24 * 60,
            calendar: calendar
        ))
    }

    @MainActor
    func testTimeAnnouncerSuppressesAutomaticSpeechInQuietHoursButAllowsManualForce() {
        let suiteName = "TimeAnnouncerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsManager(defaults: defaults)
        settings.quietHoursEnabled = true
        settings.quietHoursStartMinutes = 22 * 60
        settings.quietHoursEndMinutes = 7 * 60

        let announcer = TimeAnnouncer(settingsManager: settings)
        let quietDate = date(hour: 23, minute: 0, second: 0)
        let activeDate = date(hour: 8, minute: 0, second: 0)

        XCTAssertFalse(announcer.shouldDeliverAnnouncement(force: false, at: quietDate, calendar: calendar))
        XCTAssertTrue(announcer.shouldDeliverAnnouncement(force: true, at: quietDate, calendar: calendar))
        XCTAssertTrue(announcer.shouldDeliverAnnouncement(force: false, at: activeDate, calendar: calendar))

        settings.quietHoursEnabled = false
        XCTAssertTrue(announcer.shouldDeliverAnnouncement(force: false, at: quietDate, calendar: calendar))
    }

    private func date(hour: Int, minute: Int, second: Int) -> Date {
        DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: 2026,
            month: 5,
            day: 21,
            hour: hour,
            minute: minute,
            second: second
        ).date!
    }
}
