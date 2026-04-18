import Foundation

struct Narration: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var text: String
    var voiceIdentifier: String
    var rateMultiplier: Double
    var pitchBase: Double
    var volume: Double
    var createdAt: Date
    var updatedAt: Date

    var characterCount: Int {
        text.count
    }

    var wordCount: Int {
        text.wordCount
    }
}

struct AppSettings: Codable, Equatable {
    var defaultVoiceIdentifier: String
    var ttsProvider: String
    var kokoroVoiceID: Int
    var rateMultiplier: Double
    var pitchBase: Double
    var volume: Double
    var darkMode: Bool

    static let defaults = AppSettings(
        defaultVoiceIdentifier: "",
        ttsProvider: TTSProvider.kokoro.rawValue,
        kokoroVoiceID: 2,
        rateMultiplier: 1.0,
        pitchBase: 45.0,
        volume: 0.9,
        darkMode: true
    )

    init(
        defaultVoiceIdentifier: String,
        ttsProvider: String,
        kokoroVoiceID: Int,
        rateMultiplier: Double,
        pitchBase: Double,
        volume: Double,
        darkMode: Bool
    ) {
        self.defaultVoiceIdentifier = defaultVoiceIdentifier
        self.ttsProvider = ttsProvider
        self.kokoroVoiceID = kokoroVoiceID
        self.rateMultiplier = rateMultiplier
        self.pitchBase = pitchBase
        self.volume = volume
        self.darkMode = darkMode
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        defaultVoiceIdentifier = try values.decodeIfPresent(String.self, forKey: .defaultVoiceIdentifier) ?? ""
        ttsProvider = try values.decodeIfPresent(String.self, forKey: .ttsProvider) ?? TTSProvider.kokoro.rawValue
        kokoroVoiceID = try values.decodeIfPresent(Int.self, forKey: .kokoroVoiceID) ?? 2
        rateMultiplier = try values.decodeIfPresent(Double.self, forKey: .rateMultiplier) ?? 1.0
        pitchBase = try values.decodeIfPresent(Double.self, forKey: .pitchBase) ?? 45.0
        volume = try values.decodeIfPresent(Double.self, forKey: .volume) ?? 0.9
        darkMode = try values.decodeIfPresent(Bool.self, forKey: .darkMode) ?? true
    }
}

struct VoiceOption: Identifiable, Hashable {
    let id: String
    let displayName: String
    let locale: String
    let gender: String

    var subtitle: String {
        [locale, gender].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

enum PlaybackState: Equatable {
    case idle
    case installing
    case generating
    case speaking
    case paused
    case exporting
    case finished
    case failed(String)
}

enum TTSProvider: String, CaseIterable, Identifiable, Codable {
    case kokoro
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .kokoro:
            return "Kokoro Neural"
        case .system:
            return "Apple System"
        }
    }
}

struct KokoroVoice: Identifiable, Hashable {
    let id: Int
    let name: String

    var displayName: String {
        "\(name) · \(groupLabel)"
    }

    private var groupLabel: String {
        if name.hasPrefix("af_") { return "American female" }
        if name.hasPrefix("am_") { return "American male" }
        if name.hasPrefix("bf_") { return "British female" }
        if name.hasPrefix("bm_") { return "British male" }
        if name.hasPrefix("ef_") { return "Spanish female" }
        if name.hasPrefix("em_") { return "Spanish male" }
        if name.hasPrefix("ff_") { return "French female" }
        if name.hasPrefix("hf_") { return "Hindi female" }
        if name.hasPrefix("hm_") { return "Hindi male" }
        if name.hasPrefix("if_") { return "Italian female" }
        if name.hasPrefix("im_") { return "Italian male" }
        if name.hasPrefix("jf_") { return "Japanese female" }
        if name.hasPrefix("jm_") { return "Japanese male" }
        if name.hasPrefix("pf_") { return "Portuguese female" }
        if name.hasPrefix("pm_") { return "Portuguese male" }
        if name.hasPrefix("zf_") { return "Chinese female" }
        if name.hasPrefix("zm_") { return "Chinese male" }
        return "Kokoro"
    }
}

enum KokoroVoiceCatalog {
    static let voices: [KokoroVoice] = [
        KokoroVoice(id: 0, name: "af_alloy"),
        KokoroVoice(id: 1, name: "af_aoede"),
        KokoroVoice(id: 2, name: "af_bella"),
        KokoroVoice(id: 3, name: "af_heart"),
        KokoroVoice(id: 4, name: "af_jessica"),
        KokoroVoice(id: 5, name: "af_kore"),
        KokoroVoice(id: 6, name: "af_nicole"),
        KokoroVoice(id: 7, name: "af_nova"),
        KokoroVoice(id: 8, name: "af_river"),
        KokoroVoice(id: 9, name: "af_sarah"),
        KokoroVoice(id: 10, name: "af_sky"),
        KokoroVoice(id: 11, name: "am_adam"),
        KokoroVoice(id: 12, name: "am_echo"),
        KokoroVoice(id: 13, name: "am_eric"),
        KokoroVoice(id: 14, name: "am_fenrir"),
        KokoroVoice(id: 15, name: "am_liam"),
        KokoroVoice(id: 16, name: "am_michael"),
        KokoroVoice(id: 17, name: "am_onyx"),
        KokoroVoice(id: 18, name: "am_puck"),
        KokoroVoice(id: 19, name: "am_santa"),
        KokoroVoice(id: 20, name: "bf_alice"),
        KokoroVoice(id: 21, name: "bf_emma"),
        KokoroVoice(id: 22, name: "bf_isabella"),
        KokoroVoice(id: 23, name: "bf_lily"),
        KokoroVoice(id: 24, name: "bm_daniel"),
        KokoroVoice(id: 25, name: "bm_fable"),
        KokoroVoice(id: 26, name: "bm_george"),
        KokoroVoice(id: 27, name: "bm_lewis"),
        KokoroVoice(id: 28, name: "ef_dora"),
        KokoroVoice(id: 29, name: "em_alex"),
        KokoroVoice(id: 30, name: "ff_siwis"),
        KokoroVoice(id: 31, name: "hf_alpha"),
        KokoroVoice(id: 32, name: "hf_beta"),
        KokoroVoice(id: 33, name: "hm_omega"),
        KokoroVoice(id: 34, name: "hm_psi"),
        KokoroVoice(id: 35, name: "if_sara"),
        KokoroVoice(id: 36, name: "im_nicola"),
        KokoroVoice(id: 37, name: "jf_alpha"),
        KokoroVoice(id: 38, name: "jf_gongitsune"),
        KokoroVoice(id: 39, name: "jf_nezumi"),
        KokoroVoice(id: 40, name: "jf_tebukuro"),
        KokoroVoice(id: 41, name: "jm_kumo"),
        KokoroVoice(id: 42, name: "pf_dora"),
        KokoroVoice(id: 43, name: "pm_alex"),
        KokoroVoice(id: 44, name: "pm_santa"),
        KokoroVoice(id: 45, name: "zf_xiaobei"),
        KokoroVoice(id: 46, name: "zf_xiaoni"),
        KokoroVoice(id: 47, name: "zf_xiaoxiao"),
        KokoroVoice(id: 48, name: "zf_xiaoyi"),
        KokoroVoice(id: 49, name: "zm_yunjian"),
        KokoroVoice(id: 50, name: "zm_yunxi"),
        KokoroVoice(id: 51, name: "zm_yunxia"),
        KokoroVoice(id: 52, name: "zm_yunyang")
    ]

    static func label(for id: Int) -> String {
        voices.first { $0.id == id }?.displayName ?? "Kokoro Voice \(id)"
    }
}

extension String {
    var wordCount: Int {
        let pattern = #"\b[\p{L}\p{N}']+\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return split(whereSeparator: \.isWhitespace).count
        }
        let range = NSRange(startIndex..<endIndex, in: self)
        return regex.numberOfMatches(in: self, range: range)
    }

    var derivedTitle: String {
        let firstLine = split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        let value = firstLine ?? trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return "Untitled narration"
        }
        return String(value.prefix(90))
    }
}

extension Date {
    var shortDisplay: String {
        formatted(date: .abbreviated, time: .shortened)
    }
}
