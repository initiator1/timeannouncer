import XCTest
@testable import TimeAnnouncer

final class SettingsManagerTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "TimeAnnouncerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testFirstLaunchDefaultsStartPausedWithSystemVoice() {
        let settings = SettingsManager(defaults: defaults)

        XCTAssertTrue(settings.applyFirstLaunchDefaultsIfNeeded())

        XCTAssertFalse(settings.isEnabled)
        XCTAssertEqual(settings.intervalMinutes, 60)
        XCTAssertFalse(settings.launchAtLogin)
        XCTAssertEqual(settings.voiceProvider, .system)
        XCTAssertEqual(settings.timingMode, .clockAligned)
        XCTAssertEqual(settings.volume, 0.25, accuracy: 0.001)
        XCTAssertFalse(settings.quietHoursEnabled)
        XCTAssertEqual(settings.quietHoursStartMinutes, 22 * 60)
        XCTAssertEqual(settings.quietHoursEndMinutes, 7 * 60)
        XCTAssertTrue(settings.shouldShowFirstLaunchWelcome)
    }

    func testExistingConfiguredInstallKeepsLegacyEnabledKokoroBehavior() {
        defaults.set(30, forKey: "intervalMinutes")
        defaults.set("kokoro", forKey: "voiceProvider")

        let settings = SettingsManager(defaults: defaults)

        XCTAssertFalse(settings.applyFirstLaunchDefaultsIfNeeded())
        XCTAssertTrue(settings.isEnabled)
        XCTAssertEqual(settings.intervalMinutes, 30)
        XCTAssertEqual(settings.voiceProvider, .kokoro)
        XCTAssertFalse(settings.quietHoursEnabled)
        XCTAssertEqual(settings.quietHoursStartMinutes, 22 * 60)
        XCTAssertEqual(settings.quietHoursEndMinutes, 7 * 60)
        XCTAssertFalse(settings.shouldShowFirstLaunchWelcome)
    }

    func testFirstLaunchWelcomeCanBeDismissed() {
        let settings = SettingsManager(defaults: defaults)
        settings.applyFirstLaunchDefaultsIfNeeded()

        XCTAssertTrue(settings.shouldShowFirstLaunchWelcome)

        settings.markFirstLaunchWelcomeShown()

        XCTAssertFalse(settings.shouldShowFirstLaunchWelcome)
    }

    func testWhisperSelectionSurvivesRestart() {
        let settings = SettingsManager(defaults: defaults)
        settings.applyFirstLaunchDefaultsIfNeeded()
        settings.voiceProvider = .whisper

        let reopenedSettings = SettingsManager(defaults: defaults)
        XCTAssertFalse(reopenedSettings.applyFirstLaunchDefaultsIfNeeded())
        XCTAssertEqual(reopenedSettings.voiceProvider, .whisper)
        XCTAssertFalse(reopenedSettings.isEnabled)
    }

    func testQuietHoursMidnightZeroSurvivesRestartAndRejectsInvalidValues() {
        let settings = SettingsManager(defaults: defaults)
        settings.applyFirstLaunchDefaultsIfNeeded()
        settings.quietHoursEnabled = true
        settings.quietHoursStartMinutes = 0
        settings.quietHoursEndMinutes = 6 * 60 + 30

        let reopened = SettingsManager(defaults: defaults)
        XCTAssertTrue(reopened.quietHoursEnabled)
        XCTAssertEqual(reopened.quietHoursStartMinutes, 0)
        XCTAssertEqual(reopened.quietHoursEndMinutes, 390)

        defaults.set(-10, forKey: "quietHoursStartMinutes")
        defaults.set(1440, forKey: "quietHoursEndMinutes")
        XCTAssertEqual(reopened.quietHoursStartMinutes, 22 * 60)
        XCTAssertEqual(reopened.quietHoursEndMinutes, 7 * 60)
    }
}
