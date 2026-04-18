import Foundation

enum AppPaths {
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Narrato", isDirectory: true)
    }

    static var historyURL: URL {
        supportDirectory.appendingPathComponent("history.json")
    }

    static var historyDatabaseURL: URL {
        supportDirectory.appendingPathComponent("history.sqlite3")
    }

    static var settingsURL: URL {
        supportDirectory.appendingPathComponent("settings.json")
    }

    static var exportsDirectory: URL {
        supportDirectory.appendingPathComponent("Exports", isDirectory: true)
    }

    static var generatedAudioDirectory: URL {
        supportDirectory.appendingPathComponent("Generated", isDirectory: true)
    }

    static var kokoroDirectory: URL {
        supportDirectory.appendingPathComponent("Kokoro", isDirectory: true)
    }

    static var kokoroDownloadsDirectory: URL {
        kokoroDirectory.appendingPathComponent("Downloads", isDirectory: true)
    }

    static var kokoroRuntimeDirectory: URL {
        kokoroDirectory.appendingPathComponent("Runtime", isDirectory: true)
    }

    static var kokoroModelDirectory: URL {
        kokoroDirectory.appendingPathComponent("Model", isDirectory: true)
    }

    static func ensureDirectories() throws {
        try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: exportsDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: generatedAudioDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: kokoroDownloadsDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: kokoroRuntimeDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: kokoroModelDirectory, withIntermediateDirectories: true)
    }
}
