import Foundation

// Platform-neutral scoring engine. Only Foundation is used here so the rules
// can be unit-tested natively on Linux (`STRIVERING_CORE_ONLY=1 swift test`).

// MARK: - Session abstraction

/// The fields the scoring engine reads from a logged time block (`TimeSession`).
public protocol ScorableSession {
    var category: PillarKind { get }
    var startTime: Date { get }
    var endTime: Date? { get }
    var durationSeconds: TimeInterval { get }
}

extension ScorableSession {
    /// The moment that decides which day a block counts toward: sleep reflects
    /// on the day it ended (wake day), everything else on the day it started.
    public var attributionDate: Date {
        guard category == .sleep else { return startTime }
        return endTime ?? startTime.addingTimeInterval(durationSeconds)
    }
}

// MARK: - Pillar Categories

public enum PillarKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case focusWork
    case workout
    case sleep
    case family
    case drift

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .focusWork: "Focus Work"
        case .workout: "Workout"
        case .sleep: "Restorative Sleep"
        case .family: "Family & Kid Time"
        case .drift: "Drift / Social Leak"
        }
    }

    public var shortTitle: String {
        switch self {
        case .focusWork: "Focus"
        case .workout: "Workout"
        case .sleep: "Sleep"
        case .family: "Family"
        case .drift: "Drift"
        }
    }

    public var symbol: String {
        switch self {
        case .focusWork: "laptopcomputer"
        case .workout: "figure.run"
        case .sleep: "moon.zzz.fill"
        case .family: "figure.2.and.child.holdinghands"
        case .drift: "exclamationmark.triangle.fill"
        }
    }

    public var defaultTargetSeconds: TimeInterval {
        switch self {
        case .focusWork: 8.0 * 3600 // 8 hours
        case .workout: 45.0 * 60    // 45 mins target (35m qualifying)
        case .sleep: 8.0 * 3600     // 8 hours
        case .family: 2.0 * 3600    // 2 hours
        case .drift: 0.0            // 0 drift desired
        }
    }

    public var isNegative: Bool {
        self == .drift
    }
}

// MARK: - Pillar Score Breakdown

public struct PillarScore: Equatable, Sendable {
    public let pillar: PillarKind
    public let durationSeconds: TimeInterval
    public let targetSeconds: TimeInterval
    public let points: Double
    public let maxPoints: Double
    public let isCompleted: Bool
    public let statusNote: String

    public init(
        pillar: PillarKind,
        durationSeconds: TimeInterval,
        targetSeconds: TimeInterval,
        points: Double,
        maxPoints: Double,
        isCompleted: Bool,
        statusNote: String
    ) {
        self.pillar = pillar
        self.durationSeconds = durationSeconds
        self.targetSeconds = targetSeconds
        self.points = points
        self.maxPoints = maxPoints
        self.isCompleted = isCompleted
        self.statusNote = statusNote
    }

    public var progressFraction: Double {
        guard targetSeconds > 0 else { return 0 }
        return min(durationSeconds / targetSeconds, 1.0)
    }

    public var formattedDuration: String {
        let hours = Int(durationSeconds) / 3600
        let minutes = (Int(durationSeconds) % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    public var formattedTarget: String {
        let hours = Int(targetSeconds) / 3600
        let minutes = (Int(targetSeconds) % 3600) / 60
        if hours > 0 {
            return "\(hours)h"
        } else {
            return "\(minutes)m"
        }
    }
}

// MARK: - Daily Result Snapshot

public struct DayResult: Equatable, Sendable {
    public let date: Date
    public let isWeekend: Bool
    public let totalScore: Int
    public let pillars: [PillarKind: PillarScore]
    public let focusGatePassed: Bool
    public let focusRemainingToGate: TimeInterval
    public let workoutCountThisWeek: Int
    public let driftPenaltyPoints: Int
    public let unloggedGapSeconds: TimeInterval
    public let isUnloggedGapHigh: Bool

    public var scoreLabel: String {
        if totalScore >= 90 { return "★ Exceptional Alignment" }
        if totalScore >= 75 { return "On Track" }
        if totalScore >= 50 { return "Moderate Alignment" }
        return "Needs Realignment"
    }

    public func pillarScore(for kind: PillarKind) -> PillarScore {
        pillars[kind] ?? PillarScore(
            pillar: kind,
            durationSeconds: 0,
            targetSeconds: kind.defaultTargetSeconds,
            points: 0,
            maxPoints: 0,
            isCompleted: false,
            statusNote: ""
        )
    }
}

// MARK: - Alignment Scoring Engine

public enum AlignmentEngine {
    public static let weekdayFocusTarget: TimeInterval = 8.0 * 3600       // 8.0 hours
    public static let weekdayFocusGate: TimeInterval = 6.0 * 3600         // 6.0 hours hard gate
    public static let workoutQualifyingDuration: TimeInterval = 35.0 * 60 // 35 mins
    public static let driftGraceBuffer: TimeInterval = 30.0 * 60          // 30 mins free buffer
    public static let unloggedGapThreshold: TimeInterval = 5.0 * 3600     // 5.0 hours anomaly

    /// The Monday-to-Sunday week containing `date`, independent of the
    /// locale's first weekday (en_US would otherwise start weeks on Sunday and
    /// count a Sunday workout toward the following week).
    public static func weekInterval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        var mondayFirst = calendar
        mondayFirst.firstWeekday = 2
        if let interval = mondayFirst.dateInterval(of: .weekOfYear, for: date) {
            return interval
        }
        let start = calendar.startOfDay(for: date)
        return DateInterval(start: start, duration: 7 * 86400)
    }

    /// Unique days with a qualifying (≥35m) workout in the Monday–Sunday week of `date`.
    public static func qualifyingWorkoutDays<S: ScorableSession>(
        in sessions: [S],
        weekOf date: Date,
        calendar: Calendar = .current
    ) -> Int {
        let week = weekInterval(containing: date, calendar: calendar)
        let days = sessions.lazy
            .filter { $0.category == .workout && $0.durationSeconds >= workoutQualifyingDuration }
            .filter { $0.startTime >= week.start && $0.startTime < week.end }
            .map { calendar.startOfDay(for: $0.startTime) }
        return Set(days).count
    }

    public static func calculate<S: ScorableSession>(
        sessions: [S],
        for date: Date = .now,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> DayResult {
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)

        // Aggregate durations by pillar for sessions attributed to this day.
        var durations: [PillarKind: TimeInterval] = [:]
        for kind in PillarKind.allCases {
            durations[kind] = 0
        }
        for session in sessions {
            let attribution = session.attributionDate
            guard attribution >= dayStart && attribution < dayEnd else { continue }
            durations[session.category, default: 0] += session.durationSeconds
        }

        let isWeekend = calendar.isDateInWeekend(date)

        // 1. Focus Work Scoring
        let focusDuration = durations[.focusWork, default: 0]
        let focusScore: PillarScore
        let focusGatePassed: Bool
        let focusRemainingToGate: TimeInterval

        if isWeekend {
            // Weekend shift: Focus is optional (bonus up to 15 pts)
            let bonusPts = min((focusDuration / (4.0 * 3600)) * 15.0, 15.0)
            focusGatePassed = true
            focusRemainingToGate = 0
            focusScore = PillarScore(
                pillar: .focusWork,
                durationSeconds: focusDuration,
                targetSeconds: 4.0 * 3600,
                points: bonusPts,
                maxPoints: 15.0,
                isCompleted: focusDuration >= (2.0 * 3600),
                statusNote: "Optional on Weekends"
            )
        } else {
            // Weekday: 8h target, 6h hard gate (max 40 pts)
            focusGatePassed = focusDuration >= weekdayFocusGate
            focusRemainingToGate = max(0, weekdayFocusGate - focusDuration)

            let pts: Double
            let note: String
            if focusDuration < weekdayFocusGate {
                // Below 6h gate: linear up to 30 pts (5 pts/hr)
                pts = (focusDuration / weekdayFocusGate) * 30.0
                let remHours = focusRemainingToGate / 3600.0
                note = String(format: "%.1fh to unlock 6h gate", remHours)
            } else {
                // 6h to 8h: 30 pts + remaining 10 pts
                let excess = min(focusDuration - weekdayFocusGate, 2.0 * 3600)
                let extraPts = (excess / (2.0 * 3600)) * 10.0
                pts = min(30.0 + extraPts, 40.0)
                note = focusDuration >= weekdayFocusTarget ? "8h Target Met · Max Credit" : "★ 6.0h Gate Locked In"
            }

            focusScore = PillarScore(
                pillar: .focusWork,
                durationSeconds: focusDuration,
                targetSeconds: weekdayFocusTarget,
                points: pts,
                maxPoints: 40.0,
                isCompleted: focusGatePassed,
                statusNote: note
            )
        }

        // 2. Workout Scoring (Flexible 35-40 min session = 20 pts)
        let workoutDuration = durations[.workout, default: 0]
        let workoutQualifies = workoutDuration >= workoutQualifyingDuration
        let workoutPts = workoutQualifies ? 20.0 : (workoutDuration / workoutQualifyingDuration) * 15.0
        let workoutScore = PillarScore(
            pillar: .workout,
            durationSeconds: workoutDuration,
            targetSeconds: 45.0 * 60,
            points: min(workoutPts, 20.0),
            maxPoints: 20.0,
            isCompleted: workoutQualifies,
            statusNote: workoutQualifies ? "Full Credit (+20 pts)" : "Target: 40m session"
        )

        // Unique days with a qualifying workout this (Monday–Sunday) week
        let uniqueWorkoutDays = qualifyingWorkoutDays(in: sessions, weekOf: date, calendar: calendar)

        // 3. Sleep Scoring (7.5 - 8.5h = 25 pts)
        let sleepDuration = durations[.sleep, default: 0]
        let sleepHours = sleepDuration / 3600.0
        let sleepPts: Double
        let sleepNote: String

        if sleepHours >= 7.5 && sleepHours <= 8.5 {
            sleepPts = 25.0
            sleepNote = "Optimal Sleep (+25 pts)"
        } else if sleepHours >= 6.0 && sleepHours < 7.5 {
            sleepPts = 15.0 + ((sleepHours - 6.0) / 1.5) * 8.0
            sleepNote = "Slightly Below Target"
        } else if sleepHours > 8.5 && sleepHours <= 10.0 {
            sleepPts = 22.0
            sleepNote = "Extended Recovery"
        } else if sleepHours > 10.0 {
            // Oversleep (or a block logged twice) must never out-score the
            // 7.5–8.5h optimum; the deficit formula below grows with hours.
            sleepPts = 15.0
            sleepNote = "Oversleep (>10h)"
        } else if sleepHours > 0 {
            sleepPts = max(5.0, sleepHours * 1.5)
            sleepNote = "Deficit (<6h)"
        } else {
            sleepPts = 0.0
            sleepNote = "Not Logged Yet"
        }

        let sleepScore = PillarScore(
            pillar: .sleep,
            durationSeconds: sleepDuration,
            targetSeconds: 8.0 * 3600,
            points: min(sleepPts, 25.0),
            maxPoints: 25.0,
            isCompleted: sleepHours >= 7.0,
            statusNote: sleepNote
        )

        // 4. Family & Kid Time Scoring
        let familyDuration = durations[.family, default: 0]
        let familyTarget: TimeInterval = isWeekend ? (4.0 * 3600) : (2.0 * 3600)
        let familyMaxPts: Double = isWeekend ? 35.0 : 15.0
        let familyFraction = min(familyDuration / familyTarget, 1.0)
        let familyPts = familyFraction * familyMaxPts
        let familyScore = PillarScore(
            pillar: .family,
            durationSeconds: familyDuration,
            targetSeconds: familyTarget,
            points: familyPts,
            maxPoints: familyMaxPts,
            isCompleted: familyDuration >= (familyTarget * 0.75),
            statusNote: isWeekend ? "Family Priority" : "Evening Presence"
        )

        // 5. Drift / Social Media Leak Penalty
        let driftDuration = durations[.drift, default: 0]
        let driftPenalty = driftPenaltyPoints(forDriftSeconds: driftDuration)
        let driftNote: String
        if driftPenalty == 0 {
            driftNote = driftDuration > 0 ? "Within 30m Grace Buffer" : "Zero Leaks"
        } else {
            driftNote = "-\(driftPenalty) pts penalty applied"
        }

        let driftScore = PillarScore(
            pillar: .drift,
            durationSeconds: driftDuration,
            targetSeconds: 0,
            points: Double(-driftPenalty),
            maxPoints: 0,
            isCompleted: driftDuration <= driftGraceBuffer,
            statusNote: driftNote
        )

        // 6. Routine Upkeep Gap Calculation (relative to elapsed waking time so far today)
        let wakingLoggedDuration = focusDuration + workoutDuration + familyDuration + driftDuration
        let isToday = calendar.isDate(date, inSameDayAs: now)
        let referenceDate = isToday ? now : dayEnd
        let elapsedDaySeconds = min(max(0, referenceDate.timeIntervalSince(dayStart)), dayEnd.timeIntervalSince(dayStart))
        let wakingSecondsElapsed = max(0, elapsedDaySeconds - sleepDuration)
        let unloggedGap = max(0, wakingSecondsElapsed - wakingLoggedDuration)
        let isUnloggedGapHigh = wakingSecondsElapsed >= unloggedGapThreshold && unloggedGap >= unloggedGapThreshold

        // Total Alignment Score
        let rawScore = focusScore.points + workoutScore.points + sleepScore.points + familyScore.points - Double(driftPenalty)
        let totalScore = max(0, min(100, Int(rawScore.rounded())))

        return DayResult(
            date: date,
            isWeekend: isWeekend,
            totalScore: totalScore,
            pillars: [
                .focusWork: focusScore,
                .workout: workoutScore,
                .sleep: sleepScore,
                .family: familyScore,
                .drift: driftScore,
            ],
            focusGatePassed: focusGatePassed,
            focusRemainingToGate: focusRemainingToGate,
            workoutCountThisWeek: uniqueWorkoutDays,
            driftPenaltyPoints: driftPenalty,
            unloggedGapSeconds: unloggedGap,
            isUnloggedGapHigh: isUnloggedGapHigh
        )
    }

    /// Tiered drift penalty: free up to 30m, then -5 (≤60m), -10 (≤90m), -20 beyond.
    public static func driftPenaltyPoints(forDriftSeconds driftSeconds: TimeInterval) -> Int {
        guard driftSeconds > driftGraceBuffer else { return 0 }
        let excessSeconds = driftSeconds - driftGraceBuffer
        if excessSeconds <= 30.0 * 60 { return 5 }
        if excessSeconds <= 60.0 * 60 { return 10 }
        return 20
    }
}
