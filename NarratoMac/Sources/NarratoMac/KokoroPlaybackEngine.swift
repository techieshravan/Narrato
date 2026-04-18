import AVFoundation
import Foundation

@MainActor
final class KokoroPlaybackEngine: NSObject, ObservableObject, @preconcurrency AVAudioPlayerDelegate {
    @Published var state: PlaybackState = .idle
    @Published var currentText: String = ""
    @Published var currentRange: NSRange = NSRange(location: 0, length: 0)
    @Published var progress: Double = 0
    @Published var generatedURL: URL?

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var fullText: String = ""

    func speak(
        text: String,
        title: String,
        voiceID: Int,
        rateMultiplier: Double,
        volume: Double,
        manager: KokoroManager
    ) async {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else {
            state = .failed("Add text before speaking.")
            return
        }
        guard manager.isInstalled else {
            state = .failed(KokoroError.runtimeMissing.localizedDescription)
            return
        }

        stop()
        fullText = text
        currentRange = NSRange(location: 0, length: 0)
        currentText = "Generating Kokoro audio..."
        state = .generating

        do {
            try AppPaths.ensureDirectories()
            let outputURL = AppPaths.generatedAudioDirectory.appendingPathComponent("\(safeFilename(title.isEmpty ? text.derivedTitle : title))-\(UUID().uuidString.prefix(8)).wav")
            try await synthesize(
                text: cleanText,
                outputURL: outputURL,
                voiceID: voiceID,
                rateMultiplier: rateMultiplier,
                manager: manager
            )
            generatedURL = outputURL
            try startPlayback(url: outputURL, volume: volume)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func pause() {
        guard let player, player.isPlaying else { return }
        player.pause()
        state = .paused
    }

    func resume() {
        guard let player else { return }
        player.play()
        state = .speaking
    }

    func stop() {
        progressTimer?.invalidate()
        progressTimer = nil
        player?.stop()
        player = nil
        progress = 0
        currentRange = NSRange(location: 0, length: 0)
        state = .idle
    }

    func skip(seconds: TimeInterval) {
        guard let player else { return }
        player.currentTime = min(max(player.currentTime + seconds, 0), player.duration)
        updateProgress()
    }

    func scrub(to value: Double) {
        guard let player else { return }
        player.currentTime = min(max(value, 0), 1) * player.duration
        updateProgress()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        progressTimer?.invalidate()
        progressTimer = nil
        progress = 1
        state = flag ? .finished : .failed("Playback stopped unexpectedly.")
    }

    private func synthesize(
        text: String,
        outputURL: URL,
        voiceID: Int,
        rateMultiplier: Double,
        manager: KokoroManager
    ) async throws {
        let executableURL = manager.executableURL
        let libraryPath = manager.libraryDirectory.path
        let arguments = manager.synthesisArguments(
            text: text,
            outputURL: outputURL,
            sid: voiceID,
            rateMultiplier: rateMultiplier
        )

        try await Task.detached {
            let process = Process()
            let outputPipe = Pipe()
            let errorPipe = Pipe()
            var environment = ProcessInfo.processInfo.environment
            environment["DYLD_LIBRARY_PATH"] = libraryPath

            process.executableURL = executableURL
            process.arguments = arguments
            process.environment = environment
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                let stderr = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let message = String(data: stderr + stdout, encoding: .utf8) ?? "Unknown Kokoro error."
                throw KokoroError.synthesisFailed(message)
            }
        }.value
    }

    private func startPlayback(url: URL, volume: Double) throws {
        let audioPlayer = try AVAudioPlayer(contentsOf: url)
        audioPlayer.delegate = self
        audioPlayer.volume = Float(volume)
        audioPlayer.prepareToPlay()
        player = audioPlayer
        progress = 0
        state = .speaking
        audioPlayer.play()
        startProgressTimer()
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateProgress()
            }
        }
    }

    private func updateProgress() {
        guard let player else { return }
        progress = player.duration <= 0 ? 0 : min(1, player.currentTime / player.duration)
        currentRange = sentenceRange(at: progress)
        currentText = textSnippet(around: currentRange)
    }

    private func sentenceRange(at progress: Double) -> NSRange {
        guard !fullText.isEmpty else { return NSRange(location: 0, length: 0) }
        let nsText = fullText as NSString
        let center = Int(Double(nsText.length) * min(max(progress, 0), 1))
        let punctuation = CharacterSet(charactersIn: ".!?\n")

        var lower = center
        while lower > 0 {
            let scalar = UnicodeScalar(nsText.character(at: lower - 1))
            if let scalar, punctuation.contains(scalar) { break }
            lower -= 1
        }

        var upper = center
        while upper < nsText.length {
            let scalar = UnicodeScalar(nsText.character(at: upper))
            upper += 1
            if let scalar, punctuation.contains(scalar) { break }
        }

        return NSRange(location: lower, length: max(0, upper - lower))
    }

    private func textSnippet(around range: NSRange) -> String {
        guard !fullText.isEmpty else { return "" }
        let nsText = fullText as NSString
        let lower = max(0, range.location - 90)
        let upper = min(nsText.length, range.location + range.length + 160)
        return nsText.substring(with: NSRange(location: lower, length: max(0, upper - lower)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func safeFilename(_ value: String) -> String {
        let cleaned = value
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9._-]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return cleaned.isEmpty ? "narrato-kokoro" : String(cleaned.prefix(80))
    }
}
