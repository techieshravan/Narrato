import Foundation
import SQLite3

@MainActor
final class LibraryStore: ObservableObject {
    @Published var history: [Narration] = []
    @Published var settings: AppSettings = .defaults

    nonisolated(unsafe) private var database: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init() {
        load()
    }

    deinit {
        if let database {
            sqlite3_close(database)
        }
    }

    func load() {
        do {
            try AppPaths.ensureDirectories()
            try openDatabase()
            try createSchema()
            try migrateJSONHistoryIfNeeded()
            history = try fetchHistory()
            loadSettings()
        } catch {
            history = []
            settings = .defaults
            print("Could not load library: \(error)")
        }
    }

    func saveSettings() {
        do {
            try AppPaths.ensureDirectories()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(settings)
            try data.write(to: AppPaths.settingsURL, options: .atomic)
        } catch {
            print("Could not save settings: \(error)")
        }
    }

    func saveNarration(
        title: String,
        text: String,
        voiceIdentifier: String,
        rateMultiplier: Double,
        pitchBase: Double,
        volume: Double
    ) -> Narration {
        let now = Date()
        let narration = Narration(
            id: UUID(),
            title: title.isEmpty ? text.derivedTitle : title,
            text: text,
            voiceIdentifier: voiceIdentifier,
            rateMultiplier: rateMultiplier,
            pitchBase: pitchBase,
            volume: volume,
            createdAt: now,
            updatedAt: now
        )

        do {
            try insert(narration)
            history = try fetchHistory()
        } catch {
            print("Could not save narration: \(error)")
            history.insert(narration, at: 0)
        }
        return narration
    }

    func delete(_ narration: Narration) {
        do {
            try execute("DELETE FROM narrations WHERE id = ?;", bindings: [.text(narration.id.uuidString)])
            history = try fetchHistory()
        } catch {
            print("Could not delete narration: \(error)")
            history.removeAll { $0.id == narration.id }
        }
    }

    func clear() {
        do {
            try execute("DELETE FROM narrations;")
            history = []
        } catch {
            print("Could not clear history: \(error)")
            history.removeAll()
        }
    }

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        saveSettings()
    }

    private func loadSettings() {
        do {
            guard FileManager.default.fileExists(atPath: AppPaths.settingsURL.path) else {
                settings = .defaults
                return
            }
            let data = try Data(contentsOf: AppPaths.settingsURL)
            settings = try JSONDecoder().decode(AppSettings.self, from: data)
        } catch {
            settings = .defaults
        }
    }

    private func openDatabase() throws {
        if database != nil { return }
        if sqlite3_open(AppPaths.historyDatabaseURL.path, &database) != SQLITE_OK {
            throw SQLiteError.open(message: lastErrorMessage)
        }
    }

    private func createSchema() throws {
        try execute(
            """
            CREATE TABLE IF NOT EXISTS narrations (
                id TEXT PRIMARY KEY NOT NULL,
                title TEXT NOT NULL,
                text TEXT NOT NULL,
                voice_identifier TEXT NOT NULL,
                rate_multiplier REAL NOT NULL,
                pitch_base REAL NOT NULL,
                volume REAL NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            );
            """
        )
        try execute("CREATE INDEX IF NOT EXISTS idx_narrations_updated_at ON narrations(updated_at DESC);")
    }

    private func migrateJSONHistoryIfNeeded() throws {
        guard FileManager.default.fileExists(atPath: AppPaths.historyURL.path) else { return }
        let existing = try countNarrations()
        guard existing == 0 else { return }

        let data = try Data(contentsOf: AppPaths.historyURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let oldHistory = try decoder.decode([Narration].self, from: data)
        for narration in oldHistory {
            try insert(narration)
        }
        let migratedURL = AppPaths.historyURL.deletingPathExtension().appendingPathExtension("json.migrated")
        try? FileManager.default.moveItem(at: AppPaths.historyURL, to: migratedURL)
    }

    private func countNarrations() throws -> Int {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }

        guard sqlite3_prepare_v2(database, "SELECT COUNT(*) FROM narrations;", -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteError.prepare(message: lastErrorMessage)
        }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(statement, 0))
    }

    private func fetchHistory() throws -> [Narration] {
        let sql = """
        SELECT id, title, text, voice_identifier, rate_multiplier, pitch_base, volume, created_at, updated_at
        FROM narrations
        ORDER BY updated_at DESC;
        """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }

        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteError.prepare(message: lastErrorMessage)
        }

        var rows: [Narration] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = UUID(uuidString: columnText(statement, 0)) else { continue }
            rows.append(
                Narration(
                    id: id,
                    title: columnText(statement, 1),
                    text: columnText(statement, 2),
                    voiceIdentifier: columnText(statement, 3),
                    rateMultiplier: sqlite3_column_double(statement, 4),
                    pitchBase: sqlite3_column_double(statement, 5),
                    volume: sqlite3_column_double(statement, 6),
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 7)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 8))
                )
            )
        }
        return rows
    }

    private func insert(_ narration: Narration) throws {
        try execute(
            """
            INSERT OR REPLACE INTO narrations (
                id, title, text, voice_identifier, rate_multiplier, pitch_base, volume, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """,
            bindings: [
                .text(narration.id.uuidString),
                .text(narration.title),
                .text(narration.text),
                .text(narration.voiceIdentifier),
                .double(narration.rateMultiplier),
                .double(narration.pitchBase),
                .double(narration.volume),
                .double(narration.createdAt.timeIntervalSince1970),
                .double(narration.updatedAt.timeIntervalSince1970)
            ]
        )
    }

    private func execute(_ sql: String, bindings: [SQLiteBinding] = []) throws {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }

        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteError.prepare(message: lastErrorMessage)
        }

        for (index, binding) in bindings.enumerated() {
            let position = Int32(index + 1)
            switch binding {
            case .text(let value):
                sqlite3_bind_text(statement, position, value, -1, transient)
            case .double(let value):
                sqlite3_bind_double(statement, position, value)
            }
        }

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw SQLiteError.step(message: lastErrorMessage)
        }
    }

    private func columnText(_ statement: OpaquePointer?, _ index: Int32) -> String {
        guard let value = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: value)
    }

    private var lastErrorMessage: String {
        guard let database, let message = sqlite3_errmsg(database) else {
            return "Unknown SQLite error."
        }
        return String(cString: message)
    }
}

private enum SQLiteBinding {
    case text(String)
    case double(Double)
}

private enum SQLiteError: LocalizedError {
    case open(message: String)
    case prepare(message: String)
    case step(message: String)

    var errorDescription: String? {
        switch self {
        case .open(let message):
            return "Could not open history database: \(message)"
        case .prepare(let message):
            return "Could not prepare history database statement: \(message)"
        case .step(let message):
            return "Could not write history database statement: \(message)"
        }
    }
}
