import Foundation
import Observation

@MainActor
@Observable
public final class SessionManager {
    public static let shared = SessionManager()

    public private(set) var activeCategory: PillarKind?
    public private(set) var startTime: Date?
    public private(set) var sessionStartDate: Date?
    public private(set) var accumulatedSeconds: TimeInterval = 0
    public private(set) var isPaused: Bool = false
    public private(set) var sessionNote: String?
    /// Raised once per session when it runs past its runaway threshold; cleared
    /// by `acknowledgeRunaway()` so the 1 Hz tick doesn't immediately re-raise it.
    public private(set) var isShowingRunawayPrompt: Bool = false
    public private(set) var runawayAcknowledged: Bool = false
    public var liveElapsedSeconds: TimeInterval = 0

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let clock: @Sendable () -> Date

    private let userDefaultsCategoryKey = "StriveRing_ActiveCategory"
    private let userDefaultsStartTimeKey = "StriveRing_StartTime"
    private let userDefaultsSessionStartKey = "StriveRing_SessionStart"
    private let userDefaultsAccumulatedKey = "StriveRing_Accumulated"
    private let userDefaultsIsPausedKey = "StriveRing_IsPaused"
    private let userDefaultsNoteKey = "StriveRing_Note"
    private let userDefaultsRunawayAckKey = "StriveRing_RunawayAcknowledged"

    private var allKeys: [String] {
        [
            userDefaultsCategoryKey, userDefaultsStartTimeKey, userDefaultsSessionStartKey,
            userDefaultsAccumulatedKey, userDefaultsIsPausedKey, userDefaultsNoteKey,
            userDefaultsRunawayAckKey,
        ]
    }

    public init(
        defaults: UserDefaults = .standard,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        clock: @escaping @Sendable () -> Date = { Date.now }
    ) {
        self.defaults = defaults
        self.clock = clock
        // UI tests reset the session store but share the simulator's UserDefaults across
        // launches; a session left running by one test would otherwise leak into
        // the next. Start clean when a test reset is requested.
        if environment["STRIVERING_UITEST_RESET"] == "1" {
            clearPersistedState()
            return
        }
        restoreState()
    }

    public var isRunning: Bool {
        activeCategory != nil
    }

    public var elapsedSeconds: TimeInterval {
        _ = liveElapsedSeconds
        guard let startTime, activeCategory != nil, !isPaused else { return accumulatedSeconds }
        return accumulatedSeconds + max(0, clock().timeIntervalSince(startTime))
    }

    public var formattedElapsed: String {
        _ = liveElapsedSeconds
        let total = Int(liveElapsedSeconds > 0 ? liveElapsedSeconds : elapsedSeconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    /// Continuous running time after which a session is treated as possibly
    /// forgotten. Sleep is exempt; family gets headroom over its 4h weekend target.
    public static func runawayThreshold(for category: PillarKind) -> TimeInterval? {
        switch category {
        case .sleep: nil
        case .family: 6.0 * 3600
        case .focusWork, .workout, .drift: 4.0 * 3600
        }
    }

    @discardableResult
    public func startSession(category: PillarKind, note: String? = nil) -> TimeSession? {
        // Preserve any in-flight session instead of silently discarding it.
        let orphaned = activeCategory != nil ? stopSession() : nil
        let now = clock()
        activeCategory = category
        startTime = now
        sessionStartDate = now
        accumulatedSeconds = 0
        isPaused = false
        sessionNote = note
        isShowingRunawayPrompt = false
        runawayAcknowledged = false

        persistState()
        startTimer()
        return orphaned
    }

    public func pauseSession() {
        guard !isPaused, let startTime else { return }
        accumulatedSeconds += max(0, clock().timeIntervalSince(startTime))
        if sessionStartDate == nil {
            sessionStartDate = startTime.addingTimeInterval(-accumulatedSeconds)
        }
        self.startTime = nil
        isPaused = true
        liveElapsedSeconds = accumulatedSeconds

        persistState()
        stopTimer()
    }

    public func resumeSession() {
        guard isPaused, activeCategory != nil else { return }
        startTime = clock()
        isPaused = false
        liveElapsedSeconds = accumulatedSeconds

        persistState()
        startTimer()
    }

    public func stopSession() -> TimeSession? {
        guard let category = activeCategory else { return nil }
        let totalDuration = elapsedSeconds
        let endDate = clock()

        let session = TimeSession(
            category: category,
            startTime: sessionStartDate ?? endDate.addingTimeInterval(-totalDuration),
            endTime: endDate,
            durationSeconds: totalDuration,
            note: sessionNote
        )

        clearState()
        return session
    }

    /// Ends the session, keeping only its last `newDurationSeconds` (never more
    /// than was actually tracked, so paused time is not credited).
    public func trimSession(to newDurationSeconds: TimeInterval) -> TimeSession? {
        guard let category = activeCategory else { return nil }

        let endDate = clock()
        let tracked = elapsedSeconds
        let duration = max(0, min(newDurationSeconds, tracked))
        let earliestStart = sessionStartDate ?? endDate.addingTimeInterval(-tracked)
        let trimmedStart = max(earliestStart, endDate.addingTimeInterval(-duration))

        let session = TimeSession(
            category: category,
            startTime: trimmedStart,
            endTime: endDate,
            durationSeconds: duration,
            note: sessionNote
        )

        clearState()
        return session
    }

    public func cancelSession() {
        clearState()
    }

    /// Dismisses the runaway prompt and keeps the session running; the prompt
    /// is not raised again for this session.
    public func acknowledgeRunaway() {
        isShowingRunawayPrompt = false
        guard activeCategory != nil else { return }
        runawayAcknowledged = true
        persistState()
    }

    public func checkRunawaySession() {
        guard let category = activeCategory, !isPaused, !runawayAcknowledged,
              let threshold = Self.runawayThreshold(for: category) else { return }
        if elapsedSeconds >= threshold, !isShowingRunawayPrompt {
            isShowingRunawayPrompt = true
        }
    }

    /// Re-reads the clock immediately, e.g. when the app returns to the
    /// foreground, instead of waiting up to a second for the next tick.
    public func refresh() {
        guard activeCategory != nil else { return }
        liveElapsedSeconds = elapsedSeconds
        checkRunawaySession()
    }

    // MARK: - Internal Timer

    private func startTimer() {
        stopTimer()
        liveElapsedSeconds = elapsedSeconds
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeCategory != nil, !self.isPaused else { return }
                self.liveElapsedSeconds = self.elapsedSeconds
                self.checkRunawaySession()
            }
        }
        // A little tolerance lets iOS coalesce wakeups without visible drift.
        timer.tolerance = 0.1
        // `.common` keeps the clock ticking while a ScrollView is being dragged
        // (`.default` mode timers pause during scroll tracking).
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - State Persistence

    private func persistState() {
        guard let category = activeCategory else {
            clearPersistedState()
            return
        }
        defaults.set(category.rawValue, forKey: userDefaultsCategoryKey)
        defaults.set(startTime?.timeIntervalSince1970, forKey: userDefaultsStartTimeKey)
        defaults.set(sessionStartDate?.timeIntervalSince1970, forKey: userDefaultsSessionStartKey)
        defaults.set(accumulatedSeconds, forKey: userDefaultsAccumulatedKey)
        defaults.set(isPaused, forKey: userDefaultsIsPausedKey)
        defaults.set(sessionNote, forKey: userDefaultsNoteKey)
        defaults.set(runawayAcknowledged, forKey: userDefaultsRunawayAckKey)
    }

    private func restoreState() {
        guard let rawCategory = defaults.string(forKey: userDefaultsCategoryKey),
              let category = PillarKind(rawValue: rawCategory) else {
            return
        }

        activeCategory = category
        isPaused = defaults.bool(forKey: userDefaultsIsPausedKey)
        accumulatedSeconds = defaults.double(forKey: userDefaultsAccumulatedKey)
        sessionNote = defaults.string(forKey: userDefaultsNoteKey)
        runawayAcknowledged = defaults.bool(forKey: userDefaultsRunawayAckKey)

        let sessionStartTimestamp = defaults.double(forKey: userDefaultsSessionStartKey)
        sessionStartDate = sessionStartTimestamp > 0 ? Date(timeIntervalSince1970: sessionStartTimestamp) : nil

        let startTimestamp = defaults.double(forKey: userDefaultsStartTimeKey)
        if !isPaused, startTimestamp > 0 {
            startTime = Date(timeIntervalSince1970: startTimestamp)
            liveElapsedSeconds = elapsedSeconds
            startTimer()
        } else {
            // A running session without a start stamp can't be resumed or
            // paused; treat it as paused so the controls stay usable.
            isPaused = true
            startTime = nil
            liveElapsedSeconds = accumulatedSeconds
        }

        checkRunawaySession()
    }

    private func clearPersistedState() {
        for key in allKeys {
            defaults.removeObject(forKey: key)
        }
    }

    private func clearState() {
        stopTimer()
        activeCategory = nil
        startTime = nil
        sessionStartDate = nil
        accumulatedSeconds = 0
        isPaused = false
        sessionNote = nil
        isShowingRunawayPrompt = false
        runawayAcknowledged = false
        liveElapsedSeconds = 0
        persistState()
    }
}
