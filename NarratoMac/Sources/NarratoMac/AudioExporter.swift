import Foundation

enum AudioExportFormat: String, CaseIterable, Identifiable {
    case wav
    case mp3

    var id: String { rawValue }

    var label: String {
        switch self {
        case .wav:
            return "WAV"
        case .mp3:
            return "MP3"
        }
    }

    var fileExtension: String { rawValue }
}

enum AudioExporter {
    static func export(sourceURL: URL, title: String, format: AudioExportFormat) async throws -> URL {
        try AppPaths.ensureDirectories()
        let outputURL = uniqueExportURL(title: title, extension: format.fileExtension)

        switch format {
        case .wav:
            if sourceURL.pathExtension.lowercased() == "wav" {
                try copy(sourceURL, to: outputURL)
            } else {
                try await convert(sourceURL: sourceURL, outputURL: outputURL, arguments: ["-f", "WAVE", "-d", "LEI16@44100"])
            }
        case .mp3:
            do {
                try await convert(sourceURL: sourceURL, outputURL: outputURL, arguments: ["-f", "MPG3", "-d", ".mp3", "-b", "128000"])
            } catch {
                throw AudioExportError.mp3Unavailable
            }
        }

        return outputURL
    }

    private static func uniqueExportURL(title: String, extension ext: String) -> URL {
        let baseName = safeFilename(title.isEmpty ? "narrato-audio" : title)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return AppPaths.exportsDirectory.appendingPathComponent("\(baseName)-\(formatter.string(from: Date())).\(ext)")
    }

    private static func copy(_ sourceURL: URL, to outputURL: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: outputURL.path) {
            try fileManager.removeItem(at: outputURL)
        }
        try fileManager.copyItem(at: sourceURL, to: outputURL)
    }

    private static func convert(sourceURL: URL, outputURL: URL, arguments: [String]) async throws {
        try await Task.detached {
            let process = Process()
            let errorPipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
            process.arguments = arguments + [sourceURL.path, outputURL.path]
            process.standardError = errorPipe

            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let message = String(data: data, encoding: .utf8) ?? "Audio conversion failed."
                throw AudioExportError.conversionFailed(message)
            }
        }.value
    }

    private static func safeFilename(_ value: String) -> String {
        let cleaned = value
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9._-]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return cleaned.isEmpty ? "narrato-audio" : String(cleaned.prefix(80))
    }
}

enum AudioExportError: LocalizedError {
    case missingAudio
    case mp3Unavailable
    case conversionFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingAudio:
            return "Generate or play audio before exporting."
        case .mp3Unavailable:
            return "This Mac does not expose a built-in MP3 encoder to Narrato. WAV export works locally; MP3 needs an optional encoder such as ffmpeg or LAME."
        case .conversionFailed(let message):
            return "Could not export audio: \(message)"
        }
    }
}
