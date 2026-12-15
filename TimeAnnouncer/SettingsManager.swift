import Foundation

class SettingsManager {
    private let defaults: UserDefaults

    private enum Keys {
        static let isEnabled = "isEnabled"
        static let intervalMinutes = "intervalMinutes"
        static let launchAtLogin = "launchAtLogin"
        static let voiceProvider = "voiceProvider"
        static let timingMode = "timingMode"
        static let volume = "volume"
        static let quietHoursEnabled = "quietHoursEnabled"
        static let quietHoursStartMinutes = "quietHoursStartMinutes"
        static let quietHoursEndMinutes = "quietHoursEndMinutes"
        static let hasAppliedFirstLaunchDefaults = "hasAppliedFirstLaunchDefaults"
        static let shouldShowFirstLaunchWelcome = "shouldShowFirstLaunchWelcome"

        static let userPreferenceKeys = [
            isEnabled,
            intervalMinutes,
            launchAtLogin,
            voiceProvider,
            timingMode,
            volume
        ]
    }

    enum VoiceProvider: String {
        case system = "system"
        case elevenlabs = "elevenlabs"
        case kokoro = "kokoro"
        case whisper = "whisper"
    }

    enum TimingMode: String {
        case clockAligned = "clockAligned"
        case fixedInterval = "fixedInterval"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    @discardableResult
    func applyFirstLaunchDefaultsIfNeeded() -> Bool {
        guard defaults.object(forKey: Keys.hasAppliedFirstLaunchDefaults) == nil else {
            return false
        }

        guard !hasExistingUserPreferences else {
            defaults.set(true, forKey: Keys.hasAppliedFirstLaunchDefaults)
            return false
        }

        defaults.set(false, forKey: Keys.isEnabled)
        defaults.set(60, forKey: Keys.intervalMinutes)
        defaults.set(false, forKey: Keys.launchAtLogin)
        defaults.set(VoiceProvider.system.rawValue, forKey: Keys.voiceProvider)
        defaults.set(TimingMode.clockAligned.rawValue, forKey: Keys.timingMode)
        defaults.set(Float(0.25), forKey: Keys.volume)
        defaults.set(false, forKey: Keys.quietHoursEnabled)
        defaults.set(TimeAnnouncementSchedule.defaultQuietHoursStartMinutes, forKey: Keys.quietHoursStartMinutes)
        defaults.set(TimeAnnouncementSchedule.defaultQuietHoursEndMinutes, forKey: Keys.quietHoursEndMinutes)
        defaults.set(true, forKey: Keys.hasAppliedFirstLaunchDefaults)
        defaults.set(true, forKey: Keys.shouldShowFirstLaunchWelcome)

        return true
    }

    var shouldShowFirstLaunchWelcome: Bool {
        defaults.bool(forKey: Keys.shouldShowFirstLaunchWelcome)
    }

    func markFirstLaunchWelcomeShown() {
        defaults.set(false, forKey: Keys.shouldShowFirstLaunchWelcome)
    }

    var isEnabled: Bool {
        get {
            // Preserve the pre-launch behavior for already configured installs
            // that have no explicit enabled flag yet.
            if defaults.object(forKey: Keys.isEnabled) == nil {
                return hasExistingUserPreferences
            }
            return defaults.bool(forKey: Keys.isEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.isEnabled)
        }
    }

    var intervalMinutes: Int {
        get {
            let value = defaults.integer(forKey: Keys.intervalMinutes)
            // Default to 60 minutes (hourly) if not set or invalid
            return value > 0 ? value : 60
        }
        set {
            defaults.set(newValue, forKey: Keys.intervalMinutes)
        }
    }

    var launchAtLogin: Bool {
        get {
            return defaults.bool(forKey: Keys.launchAtLogin)
        }
        set {
            defaults.set(newValue, forKey: Keys.launchAtLogin)
        }
    }

    var voiceProvider: VoiceProvider {
        get {
            guard let rawValue = defaults.string(forKey: Keys.voiceProvider),
                  let provider = VoiceProvider(rawValue: rawValue) else {
                return hasExistingUserPreferences ? .kokoro : .system
            }
            return provider
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.voiceProvider)
        }
    }

    var timingMode: TimingMode {
        get {
            guard let rawValue = defaults.string(forKey: Keys.timingMode),
                  let mode = TimingMode(rawValue: rawValue) else {
                return .clockAligned
            }
            return mode
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.timingMode)
        }
    }

    var volume: Float {
        get {
            if defaults.object(forKey: Keys.volume) == nil {
                return 0.1
            }
            return defaults.float(forKey: Keys.volume)
        }
        set {
            defaults.set(newValue, forKey: Keys.volume)
        }
    }

    var quietHoursEnabled: Bool {
        get {
            defaults.bool(forKey: Keys.quietHoursEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.quietHoursEnabled)
        }
    }

    var quietHoursStartMinutes: Int {
        get {
            guard let value = defaults.object(forKey: Keys.quietHoursStartMinutes) as? Int,
                  TimeAnnouncementSchedule.isValidMinutesFromMidnight(value) else {
                return TimeAnnouncementSchedule.defaultQuietHoursStartMinutes
            }
            return value
        }
        set {
            guard TimeAnnouncementSchedule.isValidMinutesFromMidnight(newValue) else { return }
            defaults.set(newValue, forKey: Keys.quietHoursStartMinutes)
        }
    }

    var quietHoursEndMinutes: Int {
        get {
            guard let value = defaults.object(forKey: Keys.quietHoursEndMinutes) as? Int,
                  TimeAnnouncementSchedule.isValidMinutesFromMidnight(value) else {
                return TimeAnnouncementSchedule.defaultQuietHoursEndMinutes
            }
            return value
        }
        set {
            guard TimeAnnouncementSchedule.isValidMinutesFromMidnight(newValue) else { return }
            defaults.set(newValue, forKey: Keys.quietHoursEndMinutes)
        }
    }

    func isInQuietHours(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard quietHoursEnabled else { return false }
        return TimeAnnouncementSchedule.isInQuietHours(
            at: date,
            startMinutes: quietHoursStartMinutes,
            endMinutes: quietHoursEndMinutes,
            calendar: calendar
        )
    }

    var hasElevenLabsApiKey: Bool {
        guard let key = KeychainHelper.load(forKey: "elevenlabs_api_key") else {
            return false
        }
        return !key.isEmpty
    }

    func setElevenLabsApiKey(_ key: String) throws {
        try KeychainHelper.save(key, forKey: "elevenlabs_api_key")
    }

    private var hasExistingUserPreferences: Bool {
        Keys.userPreferenceKeys.contains { defaults.object(forKey: $0) != nil }
    }
}
