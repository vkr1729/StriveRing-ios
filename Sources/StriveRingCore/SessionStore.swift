import Foundation
import Observation

// MARK: - Time Session

/// One logged time block. Its JSON shape is both the on-disk store format and
/// the Export/Import format, and matches what the SwiftData-era app exported
/// (`id`, `category`, ISO-8601 `startTime`, optional `endTime`, `durationSeconds`,
/// optional `note`), so those backups import unchanged.
public struct TimeSession: ScorableSession, Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var category: PillarKind
    public var startTime: Date
    public var endTime: Date?
    public var durationSeconds: TimeInterval
    public var note: String?

    public init(
        id: UUID = UUID(),
        category: PillarKind,
        startTime: Date = .now,
        endTime: Date? = nil,
        durationSeconds: TimeInterval = 0,
        note: String? = nil
    ) {
        self.id = id
        self.category = category
        self.startTime = startTime
        self.endTime = endTime
        self.durationSeconds = durationSeconds
        self.note = note
    }

    private enum CodingKeys: String, CodingKey {
        case id, category, startTime, endTime, durationSeconds, note
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        // Same fallback the SwiftData model used for unknown raw values.
        let raw = try container.decode(String.self, forKey: .category)
        category = PillarKind(rawValue: raw) ?? .focusWork
        startTime = try container.decode(Date.self, forKey: .startTime)
        endTime = try container.decodeIfPresent(Date.self, forKey: .endTime)
        durationSeconds = try container.decode(TimeInterval.self, forKey: .durationSeconds)
        note = try container.decodeIfPresent(String.self, forKey: .note)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(category.rawValue, forKey: .category)
        try container.encode(startTime, forKey: .startTime)
        try container.encodeIfPresent(endTime, forKey: .endTime)
        try container.encode(durationSeconds, forKey: .durationSeconds)
        try container.encodeIfPresent(note, forKey: .note)
    }
}

// MARK: - Session Store

/// Local, offline persistence for logged sessions: a JSON array in Application
/// Support, rewritten atomically on every change. A year of daily logging is a
/// few hundred KB, so whole-file writes stay well under a frame.
///
/// Replaces SwiftData, whose `@Model`/`@Query` macros can't be expanded by the
/// Linux (xtool) toolchain.
@MainActor
@Observable
public final class SessionStore {
    /// All sessions, newest `startTime` first.
    public private(set) var sessions: [TimeSession] = []
    /// Set when the store file existed but couldn't be read. The unreadable
    /// file is kept beside the store (never overwritten) for recovery.
    public private(set) var loadError: String?
    public private(set) var lastSaveError: String?

    @ObservationIgnored public let fileURL: URL?

    /// - Parameter fileURL: where to persist; `nil` keeps everything in memory
    ///   (tests and UI-test launches).
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        load()
    }

    /// `Application Support/StriveRing/sessions.json` in the app container.
    public static func defaultFileURL() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return support.appendingPathComponent("StriveRing", isDirectory: true)
            .appendingPathComponent("sessions.json")
    }

    /// Sessions that started at or after `cutoff` (a prefix of the sorted list).
    public func sessions(startingOnOrAfter cutoff: Date) -> [TimeSession] {
        Array(sessions.prefix { $0.startTime >= cutoff })
    }

    public func insert(_ session: TimeSession) {
        sessions.removeAll { $0.id == session.id }
        let index = sessions.firstIndex { $0.startTime < session.startTime } ?? sessions.endIndex
        sessions.insert(session, at: index)
        save()
    }

    public func delete(id: UUID) {
        let before = sessions.count
        sessions.removeAll { $0.id == id }
        if sessions.count != before { save() }
    }

    public func deleteAll() {
        sessions.removeAll()
        save()
    }

    // MARK: Export / Import

    public func exportData() throws -> Data {
        try Self.encoder.encode(sessions)
    }

    public struct ImportResult: Equatable, Sendable {
        public let added: Int
        public let skipped: Int
    }

    /// Merges an exported JSON array; sessions whose `id` already exists are skipped.
    @discardableResult
    public func importData(_ data: Data) throws -> ImportResult {
        let incoming = try Self.decoder.decode([TimeSession].self, from: data)
        var known = Set(sessions.map(\.id))
        var added = 0
        for session in incoming where known.insert(session.id).inserted {
            sessions.append(session)
            added += 1
        }
        if added > 0 {
            sessions.sort { $0.startTime > $1.startTime }
            save()
        }
        return ImportResult(added: added, skipped: incoming.count - added)
    }

    // MARK: Persistence

    private func load() {
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            sessions = try Self.decoder.decode([TimeSession].self, from: data)
                .sorted { $0.startTime > $1.startTime }
        } catch {
            // Never let the next save clobber data we failed to read.
            let stamp = Int(Date.now.timeIntervalSince1970)
            let aside = fileURL.deletingLastPathComponent()
                .appendingPathComponent("sessions.unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            loadError = "Saved sessions couldn't be read (\(error.localizedDescription)). The file was kept as \(aside.lastPathComponent)."
        }
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            let data = try Self.encoder.encode(sessions)
            #if os(iOS)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: fileURL, options: .atomic)
            #endif
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
        }
    }

    // ISO-8601 with fractional seconds on write; plain ISO-8601 (what the
    // SwiftData-era export produced) is accepted on read.
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
            if let date = try? Date(string, strategy: Date.ISO8601FormatStyle()) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected an ISO-8601 date, got \(string)")
        }
        return decoder
    }()
}
