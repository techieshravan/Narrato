import Foundation

enum KokoroInstallStatus: Equatable {
    case checking
    case notInstalled
    case installed
    case installing(String)
    case failed(String)

    var message: String {
        switch self {
        case .checking:
            return "Checking Kokoro..."
        case .notInstalled:
            return "Kokoro is not installed."
        case .installed:
            return "Kokoro is installed."
        case .installing(let step):
            return step
        case .failed(let message):
            return message
        }
    }

    var isBusy: Bool {
        if case .installing = self { return true }
        return false
    }
}

@MainActor
final class KokoroManager: ObservableObject {
    @Published var status: KokoroInstallStatus = .checking

    private let runtimeURL = URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.39/sherpa-onnx-v1.12.39-osx-arm64-shared.tar.bz2")!
    private let modelURL = URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_0.tar.bz2")!

    init() {
        refresh()
    }

    var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: executableURL.path)
            && FileManager.default.fileExists(atPath: modelFileURL.path)
            && FileManager.default.fileExists(atPath: voicesURL.path)
            && FileManager.default.fileExists(atPath: tokensURL.path)
    }

    var executableURL: URL {
        AppPaths.kokoroRuntimeDirectory.appendingPathComponent("bin/sherpa-onnx-offline-tts")
    }

    var libraryDirectory: URL {
        AppPaths.kokoroRuntimeDirectory.appendingPathComponent("lib", isDirectory: true)
    }

    var modelFileURL: URL {
        AppPaths.kokoroModelDirectory.appendingPathComponent("model.onnx")
    }

    var voicesURL: URL {
        AppPaths.kokoroModelDirectory.appendingPathComponent("voices.bin")
    }

    var tokensURL: URL {
        AppPaths.kokoroModelDirectory.appendingPathComponent("tokens.txt")
    }

    var dataDirectoryURL: URL {
        AppPaths.kokoroModelDirectory.appendingPathComponent("espeak-ng-data", isDirectory: true)
    }

    var lexiconArgument: String {
        let us = AppPaths.kokoroModelDirectory.appendingPathComponent("lexicon-us-en.txt").path
        let zh = AppPaths.kokoroModelDirectory.appendingPathComponent("lexicon-zh.txt").path
        return "\(us),\(zh)"
    }

    func refresh() {
        do {
            try AppPaths.ensureDirectories()
            status = isInstalled ? .installed : .notInstalled
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func install() async {
        guard !status.isBusy else { return }

        do {
            try AppPaths.ensureDirectories()

            let runtimeArchive = AppPaths.kokoroDownloadsDirectory.appendingPathComponent("sherpa-onnx-osx-arm64-shared.tar.bz2")
            let modelArchive = AppPaths.kokoroDownloadsDirectory.appendingPathComponent("kokoro-multi-lang-v1_0.tar.bz2")

            status = .installing("Downloading Kokoro runtime (~25 MB)...")
            try await download(runtimeURL, to: runtimeArchive)

            status = .installing("Installing Kokoro runtime...")
            try resetDirectory(AppPaths.kokoroRuntimeDirectory)
            try await extract(archive: runtimeArchive, to: AppPaths.kokoroRuntimeDirectory)
            await clearQuarantine(in: AppPaths.kokoroRuntimeDirectory)
            try? FileManager.default.removeItem(at: runtimeArchive)

            status = .installing("Downloading Kokoro voices and model (~350 MB)...")
            try await download(modelURL, to: modelArchive)

            status = .installing("Installing Kokoro model...")
            try resetDirectory(AppPaths.kokoroModelDirectory)
            try await extract(archive: modelArchive, to: AppPaths.kokoroModelDirectory)
            await clearQuarantine(in: AppPaths.kokoroModelDirectory)
            try? FileManager.default.removeItem(at: modelArchive)

            if isInstalled {
                status = .installed
            } else {
                status = .failed("Kokoro install finished, but required files were not found.")
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func synthesisArguments(text: String, outputURL: URL, sid: Int, rateMultiplier: Double) -> [String] {
        let lengthScale = max(0.5, min(2.0, 1.0 / rateMultiplier))
        return [
            "--debug=0",
            "--provider=cpu",
            "--num-threads=4",
            "--tts-max-num-sentences=1",
            "--kokoro-model=\(modelFileURL.path)",
            "--kokoro-voices=\(voicesURL.path)",
            "--kokoro-tokens=\(tokensURL.path)",
            "--kokoro-data-dir=\(dataDirectoryURL.path)",
            "--kokoro-lexicon=\(lexiconArgument)",
            "--kokoro-length-scale=\(String(format: "%.2f", lengthScale))",
            "--sid=\(sid)",
            "--output-filename=\(outputURL.path)",
            text
        ]
    }

    private func download(_ source: URL, to destination: URL) async throws {
        let (temporaryURL, response) = try await URLSession.shared.download(from: source)
        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw KokoroError.downloadFailed(httpResponse.statusCode)
        }

        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: temporaryURL, to: destination)
    }

    private func resetDirectory(_ url: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func extract(archive: URL, to destination: URL) async throws {
        try await Task.detached {
            let process = Process()
            let errorPipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            process.arguments = [
                "-xjf",
                archive.path,
                "-C",
                destination.path,
                "--strip-components",
                "1"
            ]
            process.standardError = errorPipe

            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let message = String(data: data, encoding: .utf8) ?? "Could not extract archive."
                throw KokoroError.extractFailed(message)
            }
        }.value
    }

    private func clearQuarantine(in directory: URL) async {
        try? await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            process.arguments = ["-dr", "com.apple.quarantine", directory.path]
            try process.run()
            process.waitUntilExit()
        }.value
    }
}

enum KokoroError: LocalizedError {
    case downloadFailed(Int)
    case extractFailed(String)
    case runtimeMissing
    case synthesisFailed(String)

    var errorDescription: String? {
        switch self {
        case .downloadFailed(let code):
            return "Download failed with HTTP \(code)."
        case .extractFailed(let message):
            return "Could not install Kokoro: \(message)"
        case .runtimeMissing:
            return "Install Kokoro before using neural voices."
        case .synthesisFailed(let message):
            return "Kokoro could not generate audio: \(message)"
        }
    }
}
