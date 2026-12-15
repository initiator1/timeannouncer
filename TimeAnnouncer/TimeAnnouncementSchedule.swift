import Foundation

enum TimeAnnouncementSchedule {
    static let defaultClockAlignedIntervalMinutes = 60
    static let minutesPerDay = 24 * 60
    static let defaultQuietHoursStartMinutes = 22 * 60 // 10:00 PM
    static let defaultQuietHoursEndMinutes = 7 * 60    // 7:00 AM

    static func isClockAlignedCompatibleInterval(_ minutes: Int) -> Bool {
        minutes > 0 && minutes <= 60 && 60 % minutes == 0
    }

    static func isValidMinutesFromMidnight(_ minutes: Int) -> Bool {
        minutes >= 0 && minutes < minutesPerDay
    }

    /// Returns whether `date` falls within the half-open quiet window `[startMinutes, endMinutes)`.
    /// Supports both same-day windows (e.g. 09:00–17:00) and overnight windows (e.g. 22:00–07:00).
    static func isInQuietHours(
        at date: Date = Date(),
        startMinutes: Int,
        endMinutes: Int,
        calendar: Calendar = .current
    ) -> Bool {
        guard isValidMinutesFromMidnight(startMinutes),
              isValidMinutesFromMidnight(endMinutes),
              startMinutes != endMinutes else {
            return false
        }

        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let currentMinutes = hour * 60 + minute

        if startMinutes < endMinutes {
            return currentMinutes >= startMinutes && currentMinutes < endMinutes
        } else {
            return currentMinutes >= startMinutes || currentMinutes < endMinutes
        }
    }

    static func formatMinutesFromMidnight24Hour(_ minutes: Int) -> String {
        guard isValidMinutesFromMidnight(minutes) else { return "00:00" }
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    static func formatMinutesFromMidnight(
        _ minutes: Int,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        guard isValidMinutesFromMidnight(minutes) else { return "" }
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 1
        components.hour = minutes / 60
        components.minute = minutes % 60
        guard let date = calendar.date(from: components) else {
            return formatMinutesFromMidnight24Hour(minutes)
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func formatQuietHoursRange(
        startMinutes: Int,
        endMinutes: Int,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let start = formatMinutesFromMidnight(startMinutes, calendar: calendar, locale: locale)
        let end = formatMinutesFromMidnight(endMinutes, calendar: calendar, locale: locale)
        return "\(start) – \(end)"
    }

    static func clockAlignedIntervalOrDefault(_ minutes: Int) -> Int {
        isClockAlignedCompatibleInterval(minutes) ? minutes : defaultClockAlignedIntervalMinutes
    }

    static func delayToNextClockAlignedBoundary(
        from date: Date = Date(),
        intervalMinutes requestedIntervalMinutes: Int,
        calendar: Calendar = .current
    ) -> TimeInterval {
        let intervalMinutes = clockAlignedIntervalOrDefault(requestedIntervalMinutes)
        let minute = calendar.component(.minute, from: date)
        let second = calendar.component(.second, from: date)
        let nanosecond = calendar.component(.nanosecond, from: date)

        let totalCurrentSeconds = Double(second) + Double(nanosecond) / 1_000_000_000.0
        let minutesUntilNext = (intervalMinutes - (minute % intervalMinutes)) % intervalMinutes

        if minutesUntilNext == 0 && totalCurrentSeconds < 1.0 {
            return 0
        }

        let actualMinutesUntil = minutesUntilNext == 0 ? intervalMinutes : minutesUntilNext
        return TimeInterval(actualMinutesUntil * 60) - totalCurrentSeconds
    }

    static func isClockAlignedAnnouncementTime(
        at date: Date = Date(),
        intervalMinutes requestedIntervalMinutes: Int,
        gracePeriod: TimeInterval,
        calendar: Calendar = .current
    ) -> Bool {
        let second = calendar.component(.second, from: date)
        let nanosecond = calendar.component(.nanosecond, from: date)
        let secondsAfterMinute = Double(second) + Double(nanosecond) / 1_000_000_000.0

        guard secondsAfterMinute < gracePeriod else {
            return false
        }

        let minute = calendar.component(.minute, from: date)
        let intervalMinutes = clockAlignedIntervalOrDefault(requestedIntervalMinutes)
        return minute % intervalMinutes == 0
    }
}
