import AppKit
import Foundation
import SwiftUI

@MainActor
final class SpeechEngine: NSObject, ObservableObject, NSSpeechSynthesizerDelegate {
    @Published var state: PlaybackState = .idle
    @Published var currentRange: NSRange = NSRange(location: 0, length: 0)
    @Published var currentText: String = ""
    @Published var progress: Double = 0
    @Published var exportedURL: URL?

    private var synthesizer: NSSpeechSynthesizer
    private var fullText: String = ""
    private var speakingText: String = ""
    private var startOffset: Int = 0

    override init() {
        synthesizer = SpeechEngine.makeSynthesizer(voiceIdentifier: SpeechEngine.defaultVoiceIdentifier)
        super.init()
        synthesizer.delegate = self
        synthesizer.usesFeedbackWindow = false
    }

    static var defaultVoiceIdentifier: String {
        let defaultVoice = NSSpeechSynthesizer.defaultVoice.rawValue
        if !defaultVoice.isEmpty {
            return defaultVoice
        }
        return NSSpeechSynthesizer.availableVoices.first?.rawValue ?? ""
    }

    static var voices: [VoiceOption] {
        NSSpeechSynthesizer.availableVoices.map { voice in
            let attributes = NSSpeechSynthesizer.attributes(forVoice: voice)
            let name = attributes[.name] as? String ?? voice.rawValue
            let locale = attributes[.localeIdentifier] as? String ?? ""
            let gender = attributes[.gender] as? String ?? ""
            return VoiceOption(id: voice.rawValue, displayName: name, locale: locale, gender: gender)
        }
        .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    func speak(text: String, voiceIdentifier: String, rateMultiplier: Double, pitchBase: Double, volume: Double, from offset: Int = 0) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            state = .failed("Add text before speaking.")
            return
        }

        stop()

        fullText = text
        startOffset = min(max(offset, 0), text.count)
        speakingText = String(text.dropFirst(startOffset))

        synthesizer = SpeechEngine.makeSynthesizer(voiceIdentifier: voiceIdentifier)
        synthesizer.delegate = self
        synthesizer.usesFeedbackWindow = false
        configure(voiceIdentifier: voiceIdentifier, rateMultiplier: rateMultiplier, pitchBase: pitchBase, volume: volume)
        currentRange = NSRange(location: startOffset, length: 0)
        progress = text.isEmpty ? 0 : Double(startOffset) / Double(text.count)
        state = .speaking

        if !synthesizer.startSpeaking(speakingText) {
            state = .failed("Could not start speech.")
        }
    }

    func pause() {
        guard synthesizer.isSpeaking else { return }
        synthesizer.pauseSpeaking(at: .wordBoundary)
        state = .paused
    }

    func resume() {
        synthesizer.continueSpeaking()
        state = .speaking
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking()
        }
        state = .idle
    }

    func skip(seconds: Int, voiceIdentifier: String, rateMultiplier: Double, pitchBase: Double, volume: Double) {
        guard !fullText.isEmpty else { return }
        let charactersPerSecond = max(6.0, 14.0 * rateMultiplier)
        let delta = Int(Double(seconds) * charactersPerSecond)
        let target = min(max(currentRange.location + delta, 0), fullText.count - 1)
        speak(
            text: fullText,
            voiceIdentifier: voiceIdentifier,
            rateMultiplier: rateMultiplier,
            pitchBase: pitchBase,
            volume: volume,
            from: target
        )
    }

    func scrub(to progress: Double, voiceIdentifier: String, rateMultiplier: Double, pitchBase: Double, volume: Double) {
        guard !fullText.isEmpty else { return }
        let offset = Int(Double(fullText.count) * min(max(progress, 0), 1))
        speak(
            text: fullText,
            voiceIdentifier: voiceIdentifier,
            rateMultiplier: rateMultiplier,
            pitchBase: pitchBase,
            volume: volume,
            from: offset
        )
    }

    func exportAIFF(text: String, title: String, voiceIdentifier: String, rateMultiplier: Double, pitchBase: Double, volume: Double) {
        let cleanTitle = title.isEmpty ? text.derivedTitle : title
        let filename = cleanTitle
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9._-]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let url = AppPaths.exportsDirectory.appendingPathComponent("\(filename.isEmpty ? "narrato-audio" : filename).aiff")

        do {
            try AppPaths.ensureDirectories()
            let exportSynth = SpeechEngine.makeSynthesizer(voiceIdentifier: voiceIdentifier)
            exportSynth.rate = Float(180.0 * rateMultiplier)
            exportSynth.volume = Float(volume)
            _ = try? exportSynth.setObject(NSNumber(value: pitchBase), forProperty: .pitchBase)
            state = .exporting
            if exportSynth.startSpeaking(text, to: url) {
                exportedURL = url
                state = .finished
            } else {
                state = .failed("Could not export audio.")
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func configure(voiceIdentifier: String, rateMultiplier: Double, pitchBase: Double, volume: Double) {
        if !voiceIdentifier.isEmpty {
            synthesizer.setVoice(NSSpeechSynthesizer.VoiceName(rawValue: voiceIdentifier))
        }
        synthesizer.rate = Float(180.0 * rateMultiplier)
        synthesizer.volume = Float(volume)
        _ = try? synthesizer.setObject(NSNumber(value: pitchBase), forProperty: .pitchBase)
    }

    private static func makeSynthesizer(voiceIdentifier: String) -> NSSpeechSynthesizer {
        if !voiceIdentifier.isEmpty,
           let synthesizer = NSSpeechSynthesizer(voice: NSSpeechSynthesizer.VoiceName(rawValue: voiceIdentifier)) {
            return synthesizer
        }
        return NSSpeechSynthesizer()
    }

    func speechSynthesizer(_ sender: NSSpeechSynthesizer, didFinishSpeaking finishedSpeaking: Bool) {
        if finishedSpeaking {
            progress = 1
            state = .finished
        }
    }

    func speechSynthesizer(_ sender: NSSpeechSynthesizer, willSpeakWord characterRange: NSRange, of string: String) {
        let globalRange = NSRange(location: startOffset + characterRange.location, length: characterRange.length)
        currentRange = globalRange
        currentText = wordSnippet(around: globalRange)
        if !fullText.isEmpty {
            progress = min(1.0, Double(globalRange.location) / Double(fullText.count))
        }
    }

    func speechSynthesizer(_ sender: NSSpeechSynthesizer, didEncounterErrorAt characterIndex: Int, of string: String, message: String) {
        state = .failed(message)
    }

    private func wordSnippet(around range: NSRange) -> String {
        guard !fullText.isEmpty else { return "" }
        let lower = max(0, range.location - 90)
        let upper = min(fullText.count, range.location + range.length + 160)
        let start = fullText.index(fullText.startIndex, offsetBy: lower)
        let end = fullText.index(fullText.startIndex, offsetBy: upper)
        return String(fullText[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
