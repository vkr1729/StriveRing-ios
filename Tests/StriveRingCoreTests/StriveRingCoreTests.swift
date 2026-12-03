import Foundation
import XCTest
// SwiftPM (Linux `swift test`, xtool) builds the core as its own module; the
// XcodeGen test target compiles against the app module that embeds it.
#if canImport(StriveRingCore)
@testable import StriveRingCore
#else
@testable import StriveRing
#endif

/// Deterministic calendar so results don't depend on the host's zone/locale.
private let calendar: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    cal.locale = Locale(identifier: "en_US")
    return cal
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

final class AlignmentEngineTests: XCTestCase {

    private let testWeekday = date(2026, 9, 9)   // Wednesday noon
    private let testWeekend = date(2026, 9, 12)  // Saturday noon

    private func score(_ sessions: [TimeSession], on day: Date, now: Date? = nil) -> DayResult {
        AlignmentEngine.calculate(sessions: sessions, for: day, now: now ?? day.addingTimeInterval(30 * 86400), calendar: calendar)
    }

    // MARK: - 1. Focus Work Gate

    func testFocusWorkBelowLockInGate() {
        let session = TimeSession(category: .focusWork, startTime: testWeekday.addingTimeInterval(-4 * 3600), durationSeconds: 4 * 3600)
        let result = score([session], on: testWeekday)
        let focusScore = result.pillarScore(for: .focusWork)

        XCTAssertFalse(result.focusGatePassed, "Should not pass 6h gate with 4h logged")
        XCTAssertEqual(focusScore.points, 20.0, accuracy: 0.1, "4h should yield 20 pts (5 pts/hr)")
        XCTAssertEqual(result.focusRemainingToGate, 2 * 3600, accuracy: 1.0, "Should have 2h remaining to gate")
    }

    func testFocusWorkExactLockInGate() {
        let session = TimeSession(category: .focusWork, startTime: testWeekday.addingTimeInterval(-6 * 3600), durationSeconds: 6 * 3600)
        let result = score([session], on: testWeekday)

        XCTAssertTrue(result.focusGatePassed, "Should pass 6h gate with 6h logged")
        XCTAssertEqual(result.pillarScore(for: .focusWork).points, 30.0, accuracy: 0.1, "6h should yield 30 pts")
        XCTAssertEqual(result.focusRemainingToGate, 0, "No time remaining to gate")
    }

    func testFocusWorkFull8HourTargetAndCap() {
        let session8h = TimeSession(category: .focusWork, startTime: testWeekday.addingTimeInterval(-8 * 3600), durationSeconds: 8 * 3600)
        XCTAssertEqual(score([session8h], on: testWeekday).pillarScore(for: .focusWork).points, 40.0, accuracy: 0.1, "8h should yield max 40 pts")

        let session12h = TimeSession(category: .focusWork, startTime: testWeekday.addingTimeInterval(-12 * 3600), durationSeconds: 12 * 3600)
        XCTAssertEqual(score([session12h], on: testWeekday).pillarScore(for: .focusWork).points, 40.0, accuracy: 0.1, "Points must cap at 40 pts")
    }

    // MARK: - 2. Workout Turnaround & 40m Full Credit

    func testWorkout40MinuteFullCredit() {
        let session40m = TimeSession(category: .workout, startTime: testWeekday.addingTimeInterval(-2400), durationSeconds: 2400)
        let result = score([session40m], on: testWeekday)
        let workoutScore = result.pillarScore(for: .workout)

        XCTAssertTrue(workoutScore.isCompleted, "40m workout must qualify for completion")
        XCTAssertEqual(workoutScore.points, 20.0, accuracy: 0.1, "40m workout must receive full 20 pts")
        XCTAssertEqual(result.workoutCountThisWeek, 1, "Should count 1 workout this week")
    }

    func testWorkoutUnderQualifyingThreshold() {
        let session20m = TimeSession(category: .workout, startTime: testWeekday.addingTimeInterval(-1200), durationSeconds: 1200)
        let workoutScore = score([session20m], on: testWeekday).pillarScore(for: .workout)

        XCTAssertFalse(workoutScore.isCompleted)
        XCTAssertLessThan(workoutScore.points, 20.0)
    }

    func testWorkoutWeekRunsMondayToSundayRegardlessOfLocale() {
        // en_US weeks start on Sunday; the product counts Monday–Sunday.
        let monday = date(2026, 9, 7)
        let sunday = date(2026, 9, 13)
        let nextMonday = date(2026, 9, 14)
        let workouts = [monday, sunday, nextMonday].map {
            TimeSession(category: .workout, startTime: $0, durationSeconds: 2400)
        }

        XCTAssertEqual(score(workouts, on: sunday).workoutCountThisWeek, 2, "Sunday closes the Monday-started week")
        XCTAssertEqual(score(workouts, on: nextMonday).workoutCountThisWeek, 1, "Monday starts a new week")
    }

    // MARK: - 3. Sleep Scoring

    func testOptimalSleep() {
        let sleep = TimeSession(category: .sleep, startTime: testWeekday.addingTimeInterval(-7.5 * 3600), durationSeconds: 7.5 * 3600)
        XCTAssertEqual(score([sleep], on: testWeekday).pillarScore(for: .sleep).points, 25.0, accuracy: 0.1, "7.5h sleep must award 25 pts")
    }

    func testDeficitSleep() {
        let sleep = TimeSession(category: .sleep, startTime: testWeekday.addingTimeInterval(-5 * 3600), durationSeconds: 5 * 3600)
        XCTAssertLessThanOrEqual(score([sleep], on: testWeekday).pillarScore(for: .sleep).points, 10.0, "Deficit sleep must be penalized")
    }

    func testOversleepNeverOutscoresOptimalSleep() {
        // Previously >10h fell into the deficit branch (1.5 pts/h), so a
        // forgotten 17h sleep block earned the full 25 pts.
        for hours in [10.5, 12.0, 17.0, 20.0] {
            let sleep = TimeSession(category: .sleep, startTime: testWeekday.addingTimeInterval(-hours * 3600), durationSeconds: hours * 3600)
            let points = score([sleep], on: testWeekday).pillarScore(for: .sleep).points
            XCTAssertLessThan(points, 22.0, "\(hours)h sleep must score below extended recovery")
        }
    }

    func testOvernightSleepReflectsOnWakeDay() {
        // Tuesday 11 PM → Wednesday 7 AM (8h)
        let overnight = TimeSession(
            category: .sleep,
            startTime: testWeekday.addingTimeInterval(-13 * 3600),
            endTime: testWeekday.addingTimeInterval(-5 * 3600),
            durationSeconds: 8 * 3600
        )

        let wednesday = score([overnight], on: testWeekday)
        XCTAssertEqual(wednesday.pillarScore(for: .sleep).durationSeconds, 8 * 3600)
        XCTAssertEqual(wednesday.pillarScore(for: .sleep).points, 25.0, accuracy: 0.1)

        let tuesday = score([overnight], on: testWeekday.addingTimeInterval(-86400))
        XCTAssertEqual(tuesday.pillarScore(for: .sleep).durationSeconds, 0)
    }

    // MARK: - 4. Drift Buffer & Tiered Penalties

    func testDriftWithin30MinuteGraceBuffer() {
        let drift = TimeSession(category: .drift, startTime: testWeekday.addingTimeInterval(-1500), durationSeconds: 1500)
        XCTAssertEqual(score([drift], on: testWeekday).driftPenaltyPoints, 0, "0 to 30m drift must have 0 penalty")
    }

    func testDriftTieredPenalties() {
        for (minutes, penalty) in [(45.0, 5), (80.0, 10), (120.0, 20)] {
            let drift = TimeSession(category: .drift, startTime: testWeekday.addingTimeInterval(-minutes * 60), durationSeconds: minutes * 60)
            XCTAssertEqual(score([drift], on: testWeekday).driftPenaltyPoints, penalty, "\(minutes)m drift must deduct \(penalty) pts")
        }
    }

    // MARK: - 5. Weekend Dynamic Shift

    func testWeekendFocusOptionalAndFamilyPriority() {
        let sessions = [
            TimeSession(category: .family, startTime: testWeekend.addingTimeInterval(-4 * 3600), durationSeconds: 4 * 3600),
            TimeSession(category: .sleep, startTime: testWeekend.addingTimeInterval(-8 * 3600), durationSeconds: 8 * 3600),
            TimeSession(category: .workout, startTime: testWeekend.addingTimeInterval(-2400), durationSeconds: 2400),
        ]
        let result = score(sessions, on: testWeekend)

        XCTAssertTrue(result.isWeekend)
        XCTAssertTrue(result.focusGatePassed, "Weekend focus gate should be automatically satisfied")
        XCTAssertEqual(result.pillarScore(for: .family).points, 35.0, accuracy: 0.1, "Weekend family must award 35 pts")
        XCTAssertEqual(result.totalScore, 80, "Sleep (25) + Workout (20) + Family (35) = 80 pts without mandatory focus")
    }

    // MARK: - 6. Total Alignment Clamping

    func testScoreClampedTo100Max() {
        let sessions = [
            TimeSession(category: .focusWork, startTime: testWeekday, durationSeconds: 8 * 3600),
            TimeSession(category: .sleep, startTime: testWeekday, durationSeconds: 8 * 3600),
            TimeSession(category: .workout, startTime: testWeekday, durationSeconds: 3600),
            TimeSession(category: .family, startTime: testWeekday, durationSeconds: 2 * 3600),
        ]
        XCTAssertEqual(score(sessions, on: testWeekday).totalScore, 100, "Perfect day must equal 100 points exactly")
    }

    // MARK: - 7. Unlogged Gap Upkeep Logic

    func testUnloggedGapPastDayCalculation() {
        // Past day: 1h logged, 8h sleep → 15h waking unlogged (> 5h)
        let sessions = [
            TimeSession(category: .focusWork, startTime: testWeekday, durationSeconds: 3600),
            TimeSession(category: .sleep, startTime: testWeekday, durationSeconds: 8 * 3600),
        ]
        XCTAssertTrue(score(sessions, on: testWeekday).isUnloggedGapHigh, "Historical day with 15h unlogged gap must flag as high")
    }

    func testUnloggedGapTodayOnlyCountsElapsedTime() {
        // 9 AM today after 8h of sleep: only 1h awake, so no reminder yet.
        let nineAM = date(2026, 9, 9, 9)
        let sleep = TimeSession(category: .sleep, startTime: nineAM.addingTimeInterval(-9 * 3600), endTime: nineAM.addingTimeInterval(-3600), durationSeconds: 8 * 3600)
        let result = score([sleep], on: nineAM, now: nineAM)
        XCTAssertFalse(result.isUnloggedGapHigh)
        XCTAssertEqual(result.unloggedGapSeconds, 3600, accuracy: 1)
    }
}

// MARK: - Live session timer

private final class TestClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
final class SessionManagerTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var clock: TestClock!

    override func setUp() async throws {
        suiteName = "StriveRingCoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        clock = TestClock(date(2026, 9, 9, 9))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeManager() -> SessionManager {
        let clock = self.clock!
        return SessionManager(defaults: defaults, environment: [:], clock: { clock.now })
    }

    func testLiveTickingPauseResumeAndStop() {
        let manager = makeManager()
        manager.startSession(category: .focusWork)
        XCTAssertTrue(manager.isRunning)
        XCTAssertEqual(manager.activeCategory, .focusWork)
        XCTAssertNotNil(manager.sessionStartDate, "startSession must record the true session start")
        XCTAssertEqual(manager.formattedElapsed, "00:00:00")

        manager.liveElapsedSeconds = 65
        XCTAssertEqual(manager.formattedElapsed, "00:01:05", "Observation property must format elapsed time")

        // 10 min running, 5 min paused, 10 min running = 20 min tracked.
        let originalStart = manager.sessionStartDate
        clock.advance(600)
        manager.pauseSession()
        clock.advance(300)
        manager.resumeSession()
        clock.advance(600)
        XCTAssertEqual(manager.sessionStartDate, originalStart, "resume must not rewrite the session start")

        let session = manager.stopSession()
        XCTAssertFalse(manager.isRunning)
        XCTAssertEqual(manager.liveElapsedSeconds, 0)
        XCTAssertEqual(session?.startTime, originalStart, "finished session must carry the true start time")
        XCTAssertEqual(session?.durationSeconds ?? 0, 1200, accuracy: 0.001, "paused time must not be credited")
    }

    func testStartSessionPreservesOrphanInsteadOfDiscarding() {
        let manager = makeManager()
        manager.startSession(category: .focusWork)
        let originalStart = manager.sessionStartDate
        clock.advance(60)

        let orphaned = manager.startSession(category: .workout)
        XCTAssertEqual(orphaned?.category, .focusWork, "starting a second session must return the orphaned session")
        XCTAssertEqual(orphaned?.startTime, originalStart)
        XCTAssertEqual(manager.activeCategory, .workout)
    }

    func testRunawayPromptIsRaisedOnceAndStaysAcknowledged() {
        let manager = makeManager()
        manager.startSession(category: .focusWork)
        clock.advance(4 * 3600 + 1)
        manager.checkRunawaySession()
        XCTAssertTrue(manager.isShowingRunawayPrompt, "4h+ focus must raise the runaway prompt")

        // "Keep running": the 1 Hz tick must not immediately re-raise it.
        manager.acknowledgeRunaway()
        clock.advance(60)
        manager.checkRunawaySession()
        XCTAssertFalse(manager.isShowingRunawayPrompt, "acknowledged prompt must stay dismissed")
        XCTAssertTrue(manager.isRunning, "acknowledging must keep the session running")

        // …and that survives an app relaunch.
        let relaunched = makeManager()
        XCTAssertTrue(relaunched.isRunning)
        XCTAssertFalse(relaunched.isShowingRunawayPrompt, "acknowledgement must persist across relaunch")

        // A new session gets a fresh prompt.
        relaunched.startSession(category: .workout)
        clock.advance(4 * 3600 + 1)
        relaunched.checkRunawaySession()
        XCTAssertTrue(relaunched.isShowingRunawayPrompt)
    }

    func testFamilySessionMayReachWeekendTargetWithoutRunawayPrompt() {
        let manager = makeManager()
        manager.startSession(category: .family)
        clock.advance(4.5 * 3600)
        manager.checkRunawaySession()
        XCTAssertFalse(manager.isShowingRunawayPrompt, "4h family is the weekend target, not a runaway")
        clock.advance(2 * 3600)
        manager.checkRunawaySession()
        XCTAssertTrue(manager.isShowingRunawayPrompt)
    }

    func testTrimNeverCreditsMoreThanTrackedTime() {
        let manager = makeManager()
        manager.startSession(category: .focusWork)
        clock.advance(2 * 3600)
        manager.pauseSession()
        clock.advance(3 * 3600)   // long pause
        manager.resumeSession()
        clock.advance(2.5 * 3600)

        let trimmed = manager.trimSession(to: 4 * 3600)
        XCTAssertEqual(trimmed?.durationSeconds ?? 0, 4 * 3600, accuracy: 0.001)

        manager.startSession(category: .focusWork)
        clock.advance(3600)
        let short = manager.trimSession(to: 3 * 3600)
        XCTAssertEqual(short?.durationSeconds ?? 0, 3600, accuracy: 0.001, "trim must not invent untracked time")
        XCTAssertFalse(manager.isRunning)
    }

    func testRestoresRunningSessionAfterRelaunch() {
        let manager = makeManager()
        manager.startSession(category: .workout, note: "Pull day")
        clock.advance(900)

        let relaunched = makeManager()
        XCTAssertEqual(relaunched.activeCategory, .workout)
        XCTAssertEqual(relaunched.sessionNote, "Pull day")
        XCTAssertEqual(relaunched.elapsedSeconds, 900, accuracy: 0.001)
    }

    func testUITestResetClearsPersistedSession() {
        let manager = makeManager()
        manager.startSession(category: .focusWork)

        let clock = self.clock!
        let reset = SessionManager(defaults: defaults, environment: ["STRIVERING_UITEST_RESET": "1"], clock: { clock.now })
        XCTAssertFalse(reset.isRunning)
        XCTAssertFalse(makeManager().isRunning, "reset must also clear the stored session")
    }
}

// MARK: - Session store (JSON persistence)

@MainActor
final class SessionStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("StriveRingStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var fileURL: URL { directory.appendingPathComponent("sessions.json") }

    func testInsertDeleteAndReloadKeepNewestFirst() throws {
        let store = SessionStore(fileURL: fileURL)
        let older = TimeSession(category: .sleep, startTime: date(2026, 9, 8, 23), endTime: date(2026, 9, 9, 7), durationSeconds: 8 * 3600, note: "deep")
        let newer = TimeSession(category: .focusWork, startTime: date(2026, 9, 9, 9), durationSeconds: 5400)
        store.insert(older)
        store.insert(newer)
        XCTAssertEqual(store.sessions.map(\.id), [newer.id, older.id])

        let reloaded = SessionStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.sessions, [newer, older], "round trip must preserve every field")

        reloaded.delete(id: newer.id)
        XCTAssertEqual(SessionStore(fileURL: fileURL).sessions, [older])
    }

    func testReinsertAfterDeleteRestoresSameSession() {
        let store = SessionStore(fileURL: fileURL)
        let session = TimeSession(category: .workout, startTime: date(2026, 9, 9, 7), durationSeconds: 2400)
        store.insert(session)
        store.delete(id: session.id)
        store.insert(session)   // Undo
        store.insert(session)   // a double tap must not duplicate
        XCTAssertEqual(store.sessions, [session])
    }

    func testImportsSwiftDataEraExportAndSkipsDuplicates() throws {
        // Exactly what the previous build's "Export Sessions JSON" produced:
        // whole-second ISO-8601 strings and no endTime.
        let legacy = Data("""
        [
          {
            "id" : "6F1C6C2A-1D7B-4C11-9A55-0C6E2B1D7A10",
            "category" : "workout",
            "startTime" : "2026-09-09T07:00:00Z",
            "durationSeconds" : 2400,
            "note" : "Pull day"
          },
          {
            "id" : "0B7E1E40-8F3E-4B4E-8C9A-3F1D2E5A6B7C",
            "category" : "sleep",
            "startTime" : "2026-09-08T23:00:00Z",
            "durationSeconds" : 28800
          }
        ]
        """.utf8)

        let store = SessionStore(fileURL: fileURL)
        XCTAssertEqual(try store.importData(legacy), .init(added: 2, skipped: 0))
        XCTAssertEqual(try store.importData(legacy), .init(added: 0, skipped: 2), "re-import must not duplicate")

        let workout = try XCTUnwrap(store.sessions.first { $0.category == .workout })
        XCTAssertEqual(workout.startTime, date(2026, 9, 9, 7))
        XCTAssertEqual(workout.note, "Pull day")

        // Sleep without endTime still lands on the wake day.
        let result = AlignmentEngine.calculate(sessions: store.sessions, for: date(2026, 9, 9), now: date(2026, 10, 1), calendar: calendar)
        XCTAssertEqual(result.pillarScore(for: .sleep).durationSeconds, 8 * 3600)
        XCTAssertEqual(result.pillarScore(for: .workout).points, 20, accuracy: 0.1)

        XCTAssertEqual(SessionStore(fileURL: fileURL).sessions.count, 2, "imports must be persisted")
    }

    func testExportRoundTripsThroughImport() throws {
        let source = SessionStore(fileURL: nil)
        source.insert(TimeSession(category: .family, startTime: date(2026, 9, 9, 18), endTime: date(2026, 9, 9, 20), durationSeconds: 7200))
        let target = SessionStore(fileURL: nil)
        try target.importData(source.exportData())
        XCTAssertEqual(target.sessions, source.sessions)
    }

    func testRejectsNonExportWithoutChangingStore() {
        let store = SessionStore(fileURL: fileURL)
        store.insert(TimeSession(category: .focusWork, startTime: date(2026, 9, 9), durationSeconds: 60))
        XCTAssertThrowsError(try store.importData(Data("not json".utf8)))
        XCTAssertEqual(store.sessions.count, 1)
    }

    func testUnreadableStoreIsKeptAsideNotOverwritten() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{ corrupted".utf8).write(to: fileURL)

        let store = SessionStore(fileURL: fileURL)
        XCTAssertNotNil(store.loadError)
        XCTAssertTrue(store.sessions.isEmpty)
        store.insert(TimeSession(category: .drift, startTime: date(2026, 9, 9), durationSeconds: 600))

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let aside = try XCTUnwrap(files.first { $0.hasPrefix("sessions.unreadable-") })
        XCTAssertEqual(try String(contentsOf: directory.appendingPathComponent(aside), encoding: .utf8), "{ corrupted")
    }

    func testInMemoryStoreWritesNothing() {
        let store = SessionStore(fileURL: nil)
        store.insert(TimeSession(category: .workout, startTime: date(2026, 9, 9), durationSeconds: 2400))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }
}
