import Foundation
import AppKit
import AVFoundation

@MainActor
class TimeAnnouncer: NSObject, AVAudioPlayerDelegate, NSSpeechSynthesizerDelegate {
    private var timer: Timer?
    private let synthesizer = NSSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private let settingsManager: SettingsManager

    // Fix 1: Prevent double-firing at clock boundaries
    private var lastAnnouncementTime: Date?
    private let minimumAnnouncementGap: TimeInterval = 2.0
    private let clockBoundaryGracePeriod: TimeInterval = 2.0
    private var audioGeneration = 0

    // Fix 3: Track in-flight ElevenLabs tasks for cancellation
    private var currentAnnouncementTask: Task<Void, Never>?
    private var pendingAnnouncementText: String?
    private(set) var speechStatus: String?
    var onSpeechStatusChange: (() -> Void)?
    private var systemSpeechActive = false
    private var fallbackStatus: String?

    init(settingsManager: SettingsManager) {
        self.settingsManager = settingsManager
        super.init()
        synthesizer.delegate = self
    }

    func start() {
        stop() // Clear any existing timer
        scheduleNextAnnouncement()
    }

    /// Calculates the delay until the next clock-aligned announcement time
    private func calculateDelayToNextBoundary() -> TimeInterval {
        TimeAnnouncementSchedule.delayToNextClockAlignedBoundary(
            intervalMinutes: settingsManager.intervalMinutes
        )
    }

    /// Schedules the next announcement based on the current timing mode
    private func scheduleNextAnnouncement() {
        switch settingsManager.timingMode {
        case .clockAligned:
            scheduleClockAligned()
        case .fixedInterval:
            scheduleFixedInterval()
        }
    }

    /// Schedules announcements aligned to clock boundaries (:00, :15, :30, :45)
    private func scheduleClockAligned() {
        let delay = calculateDelayToNextBoundary()

        if delay == 0 {
            handleClockAlignedTimerFire()
        } else {
            scheduleTimer(after: delay) { [weak self] in
                self?.handleClockAlignedTimerFire()
            }
        }
    }

    private func handleClockAlignedTimerFire() {
        if isClockAlignedAnnouncementTime() {
            announceCurrentTime()
            rescheduleAfterBoundary()
        } else {
            // Timer callbacks can arrive at the edge of a boundary. Re-check the
            // wall clock before speaking so a :00 timer cannot announce :59.
            let retryDelay = max(calculateDelayToNextBoundary(), 0.05)
            scheduleTimer(after: retryDelay) { [weak self] in
                self?.handleClockAlignedTimerFire()
            }
        }
    }

    private func isClockAlignedAnnouncementTime(at date: Date = Date()) -> Bool {
        TimeAnnouncementSchedule.isClockAlignedAnnouncementTime(
            at: date,
            intervalMinutes: settingsManager.intervalMinutes,
            gracePeriod: clockBoundaryGracePeriod
        )
    }

    /// Waits 1.5s so calculateDelayToNextBoundary() sees totalCurrentSeconds >= 1.0
    /// and correctly computes the delay to the NEXT boundary, not the current one.
    private func rescheduleAfterBoundary() {
        scheduleTimer(after: 1.5) { [weak self] in
            self?.scheduleClockAligned()
        }
    }

    /// Creates a one-shot timer added to .common run loop mode so it fires even
    /// while NSMenu is open (.eventTracking mode).
    private func scheduleTimer(after interval: TimeInterval, block: @escaping () -> Void) {
        let t = Timer(timeInterval: interval, repeats: false) { _ in block() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Schedules announcements at a fixed interval from now
    private func scheduleFixedInterval() {
        announceCurrentTime()
        // Convert before multiplying so a persisted large interval cannot trap.
        let interval = TimeInterval(settingsManager.intervalMinutes) * 60
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            // This timer is installed only on RunLoop.main below.
            MainActor.assumeIsolated { self?.announceCurrentTime() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        stopAllAudio()
    }

    func cancelCurrentSpeech() {
        stopAllAudio()
    }

    private func setSpeechStatus(_ status: String?) {
        guard speechStatus != status else { return }
        speechStatus = status
        onSpeechStatusChange?()
    }

    func updateInterval(minutes: Int) {
        if settingsManager.isEnabled {
            start() // Restart with new interval
        }
    }

    // Fix 1: Guard against rapid-fire announcements
    private func shouldAnnounce(at date: Date = Date()) -> Bool {
        guard let last = lastAnnouncementTime else { return true }
        return date.timeIntervalSince(last) >= minimumAnnouncementGap
    }

    func shouldDeliverAnnouncement(
        force: Bool = false,
        at date: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        if force {
            return true
        }
        if settingsManager.isInQuietHours(at: date, calendar: calendar) {
            return false
        }
        return shouldAnnounce(at: date)
    }

    // Fix 2: Clean audio state before new playback
    @discardableResult
    private func stopAllAudio() -> Int {
        audioGeneration += 1
        currentAnnouncementTask?.cancel()
        currentAnnouncementTask = nil
        pendingAnnouncementText = nil
        audioPlayer?.stop()
        audioPlayer = nil
        systemSpeechActive = false
        fallbackStatus = nil
        synthesizer.stopSpeaking()
        setSpeechStatus(nil)
        return audioGeneration
    }

    private func isCurrentAnnouncement(_ generation: Int) -> Bool {
        audioGeneration == generation
    }

    func announceCurrentTime(force: Bool = false) {
        let now = Date()
        let time = Calendar.current.dateComponents([.hour, .minute], from: now)
        let timeString = Self.formatTimeForSpeech(hour: time.hour ?? 0, minute: time.minute ?? 0)
        announce(timeString, force: force, at: now)
    }

    static let voicePreviewText = "It's ten thirty"

    func previewSelectedVoice() {
        announce(Self.voicePreviewText, force: true)
    }

    private func announce(_ text: String, force: Bool = false, at date: Date = Date()) {
        if force, currentAnnouncementTask != nil, pendingAnnouncementText == text {
            return
        }

        guard shouldDeliverAnnouncement(force: force, at: date) else { return }
        lastAnnouncementTime = date

        switch settingsManager.voiceProvider {
        case .elevenlabs:
            announceWithElevenLabs(text)
        case .kokoro:
            announceWithKokoro(text, voice: .heart)
        case .whisper:
            announceWithKokoro(text, voice: .nicole)
        case .system:
            announceWithSystemVoice(text)
        }
    }

    private func announceWithSystemVoice(_ text: String) {
        stopAllAudio()
        speakWithSystemVoice(text)
    }

    private func speakWithSystemVoice(
        _ text: String,
        fallbackFrom provider: String? = nil,
        fallbackGuidance: String? = nil
    ) {
        fallbackStatus = provider.map { "\($0) unavailable. Using System Voice. \(fallbackGuidance ?? "See Voice menu.")" }
        synthesizer.volume = settingsManager.volume
        systemSpeechActive = synthesizer.startSpeaking(text)
        setSpeechStatus(systemSpeechActive
            ? fallbackStatus ?? "Playing System Voice"
            : "Speech could not start. Try Preview Voice again.")
    }

    private func announceWithElevenLabs(_ text: String) {
        let generation = stopAllAudio()
        setSpeechStatus("Preparing ElevenLabs voice…")
        pendingAnnouncementText = text
        currentAnnouncementTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do {
                let audioData = try await ElevenLabsClient.fetchSpeech(text: text)
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self = self, self.isCurrentAnnouncement(generation) else { return }
                    self.currentAnnouncementTask = nil
                    self.pendingAnnouncementText = nil
                    self.playAudio(data: audioData, fallbackText: text, provider: "ElevenLabs")
                }
            } catch {
                guard !Task.isCancelled else { return }
                print("ElevenLabs error: \(error), falling back to system voice")
                await MainActor.run { [weak self] in
                    guard let self = self, self.isCurrentAnnouncement(generation) else { return }
                    self.currentAnnouncementTask = nil
                    self.pendingAnnouncementText = nil
                    self.speakWithSystemVoice(text, fallbackFrom: "ElevenLabs")
                }
            }
        }
    }

    private func announceWithKokoro(_ text: String, voice: KokoroClient.Voice) {
        let generation = stopAllAudio()
        let provider = voice.playbackName
        setSpeechStatus("Preparing \(provider) voice…")
        pendingAnnouncementText = text
        currentAnnouncementTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            do {
                let audioData = try await KokoroClient.fetchSpeech(text: text, voice: voice)
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self = self, self.isCurrentAnnouncement(generation) else { return }
                    self.currentAnnouncementTask = nil
                    self.pendingAnnouncementText = nil
                    self.playAudio(data: audioData, fallbackText: text, provider: provider)
                }
            } catch {
                guard !Task.isCancelled else { return }
                print("Kokoro error: \(error), falling back to system voice")
                await MainActor.run { [weak self] in
                    guard let self = self, self.isCurrentAnnouncement(generation) else { return }
                    self.currentAnnouncementTask = nil
                    self.pendingAnnouncementText = nil
                    let guidance: String?
                    if case .repairRequired? = error as? KokoroError {
                        guidance = "Choose Voice > Repair Kokoro Install."
                    } else {
                        guidance = nil
                    }
                    self.speakWithSystemVoice(text, fallbackFrom: provider, fallbackGuidance: guidance)
                }
            }
        }
    }

    private func playAudio(data: Data, fallbackText: String, provider: String) {
        // Stop any existing audio before new playback
        audioPlayer?.stop()
        audioPlayer = nil
        synthesizer.stopSpeaking()

        do {
            audioPlayer = try AVAudioPlayer(data: data)
            audioPlayer?.delegate = self
            audioPlayer?.volume = settingsManager.volume
            audioPlayer?.prepareToPlay()
            if audioPlayer?.play() == true {
                setSpeechStatus("Playing \(provider) voice")
            } else {
                stopAllAudio()
                speakWithSystemVoice(fallbackText, fallbackFrom: provider)
            }
        } catch {
            print("Audio playback error: \(error)")
            stopAllAudio()
            speakWithSystemVoice(fallbackText, fallbackFrom: provider)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self, weak player] in
            guard let self, let player, self.audioPlayer === player else { return }
            self.audioPlayer = nil
            self.setSpeechStatus(flag ? nil : "Audio playback stopped. Try Preview Voice again.")
        }
    }

    nonisolated func speechSynthesizer(_ sender: NSSpeechSynthesizer, didFinishSpeaking finishedSpeaking: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.systemSpeechActive, !self.synthesizer.isSpeaking else { return }
            self.systemSpeechActive = false
            self.setSpeechStatus(finishedSpeaking
                ? self.fallbackStatus
                : "Speech stopped before completion. Try Preview Voice again.")
        }
    }

    static func formatTimeForSpeech(hour: Int, minute: Int) -> String {
        let period = hour >= 12 ? "P.M." : "A.M."
        let hourWord = numberToWord((hour + 11) % 12 + 1)

        // Format the spoken time
        if minute == 0 {
            // On the hour: "It's three A.M." or "It's three P.M."
            return "It's \(hourWord) \(period)"
        } else {
            // Off the hour - spell out for natural flow
            let minuteWord = minuteToWord(minute)
            return "It's \(hourWord) \(minuteWord)"
        }
    }

    private static func numberToWord(_ n: Int) -> String {
        let words = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        return n <= 12 ? words[n] : "\(n)"
    }

    private static func minuteToWord(_ minute: Int) -> String {
        let ones = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        let teens = ["ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
        let tens = ["", "", "twenty", "thirty", "forty", "fifty"]

        if minute < 10 {
            return "oh \(ones[minute])"
        } else if minute < 20 {
            return teens[minute - 10]
        } else {
            let t = minute / 10
            let o = minute % 10
            if o == 0 {
                return tens[t]
            } else {
                return "\(tens[t]) \(ones[o])"
            }
        }
    }
}
