import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var speech: SpeechEngine
    @EnvironmentObject private var kokoro: KokoroManager
    @EnvironmentObject private var kokoroPlayback: KokoroPlaybackEngine

    @State private var text = sampleText
    @State private var title = ""
    @State private var selectedProvider: TTSProvider = .kokoro
    @State private var selectedVoice = SpeechEngine.defaultVoiceIdentifier
    @State private var selectedKokoroVoiceID = 2
    @State private var rateMultiplier = 1.0
    @State private var pitchBase = 45.0
    @State private var volume = 0.9
    @State private var historySearch = ""
    @State private var articleURL = ""
    @State private var isLoadingURL = false
    @State private var isDropTargeted = false
    @State private var selectedNarrationID: UUID?
    @State private var alertMessage: String?

    private let voices = SpeechEngine.voices

    private var filteredHistory: [Narration] {
        let query = historySearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return library.history }
        return library.history.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.text.localizedCaseInsensitiveContains(query)
                || $0.voiceIdentifier.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 380)
        } detail: {
            detail
        }
        .onAppear(perform: loadDefaults)
        .onChange(of: selectedProvider) { _, _ in
            speech.stop()
            kokoroPlayback.stop()
            library.updateSettings { $0.ttsProvider = selectedProvider.rawValue }
        }
        .alert("Narrato", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                BrandIcon()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Narrato")
                        .font(.title2.bold())
                    Text("Native local voice studio")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(isOn: Binding(
                    get: { library.settings.darkMode },
                    set: { value in library.updateSettings { $0.darkMode = value } }
                )) {
                    Image(systemName: library.settings.darkMode ? "moon.fill" : "sun.max.fill")
                }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
            }

            TextField("Search history", text: $historySearch)
                .textFieldStyle(.roundedBorder)

            ScrollView {
                LazyVStack(spacing: 8) {
                    if filteredHistory.isEmpty {
                        ContentUnavailableView("No saved narrations", systemImage: "waveform", description: Text("Save text to replay it later."))
                            .padding(.top, 40)
                    } else {
                        ForEach(filteredHistory) { narration in
                            HistoryRow(
                                narration: narration,
                                isSelected: narration.id == selectedNarrationID,
                                onSelect: { load(narration) },
                                onDelete: { library.delete(narration) }
                            )
                        }
                    }
                }
            }

            Button(role: .destructive) {
                library.clear()
            } label: {
                Label("Clear History", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(library.history.isEmpty)
        }
        .padding(18)
        .background(.thinMaterial)
    }

    private var detail: some View {
        VStack(spacing: 0) {
            header

            GeometryReader { proxy in
                ScrollView {
                VStack(spacing: 18) {
                    editorPanel(height: max(320, min(520, proxy.size.height * 0.48)))
                    playbackPanel
                    nowReadingPanel
                }
                .padding(24)
                }
            }
        }
        .background(
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor), Color.accentColor.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Apple-native text to speech")
                    .font(.caption.bold())
                    .textCase(.uppercase)
                    .foregroundStyle(.green)
                Text("Turn long reads into local audio.")
                    .font(.largeTitle.bold())
                Text("Runs offline after first Kokoro install. No Docker, no API key, no cloud TTS.")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                openDocument()
            } label: {
                Label("Open File", systemImage: "doc.badge.plus")
            }
            .buttonStyle(.bordered)

            Button {
                saveCurrentNarration()
            } label: {
                Label("Save", systemImage: "tray.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(24)
        .background(.bar)
    }

    private func editorPanel(height: CGFloat) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text("Title")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    TextField("Auto-derived from the first line", text: $title)
                        .textFieldStyle(.roundedBorder)
                }

                CountBadge(label: "Characters", value: text.count)
                CountBadge(label: "Words", value: text.wordCount)
            }

            HStack(spacing: 10) {
                TextField("Paste article URL", text: $articleURL)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { loadArticleURL() }

                Button {
                    loadArticleURL()
                } label: {
                    Label(isLoadingURL ? "Loading" : "Load URL", systemImage: "link")
                }
                .disabled(isLoadingURL || articleURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    openDocument()
                } label: {
                    Label("Open File", systemImage: "doc.badge.plus")
                }
            }

            ZStack {
                KaraokeTextEditor(text: $text, highlightedRange: activeHighlightRange)
                    .frame(height: height)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.78))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isDropTargeted ? Color.green : Color.secondary.opacity(0.28), lineWidth: isDropTargeted ? 2 : 1)
                    }

                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.green.opacity(0.16))
                    VStack(spacing: 8) {
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.largeTitle)
                        Text("Drop a document or URL")
                            .font(.headline)
                    }
                    .foregroundStyle(.green)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                handleDroppedURLs(urls)
                return true
            } isTargeted: { targeted in
                isDropTargeted = targeted
            }
        }
        .panelStyle()
    }

    private var playbackPanel: some View {
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Picker("Engine", selection: $selectedProvider) {
                    ForEach(TTSProvider.allCases) { provider in
                        Text(provider.label).tag(provider)
                    }
                }
                .frame(minWidth: 170)

                if selectedProvider == .kokoro {
                    Picker("Voice", selection: $selectedKokoroVoiceID) {
                        ForEach(KokoroVoiceCatalog.voices) { voice in
                            Text(voice.displayName).tag(voice.id)
                        }
                    }
                    .frame(minWidth: 260)
                    .disabled(!kokoro.isInstalled)
                } else {
                    Picker("Voice", selection: $selectedVoice) {
                        ForEach(voices) { voice in
                            Text(voice.displayName).tag(voice.id)
                        }
                    }
                    .frame(minWidth: 260)
                }

                VStack(alignment: .leading) {
                    Text("Speed \(rateMultiplier, specifier: "%.2f")x")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Slider(value: $rateMultiplier, in: 0.5...2.0, step: 0.25)
                }

                VStack(alignment: .leading) {
                    Text("Pitch \(Int(pitchBase))")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Slider(value: $pitchBase, in: 30...65, step: 1)
                }

                VStack(alignment: .leading) {
                    Text("Volume \(Int(volume * 100))%")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Slider(value: $volume, in: 0...1)
                }
            }

            if selectedProvider == .kokoro && !kokoro.isInstalled {
                kokoroInstallPanel
            }

            HStack(spacing: 10) {
                Button {
                    skipBackward()
                } label: {
                    Label("10s", systemImage: "gobackward.10")
                }
                .disabled(text.isEmpty)

                Button {
                    primaryPlaybackAction()
                } label: {
                    Label(primaryPlaybackTitle, systemImage: primaryPlaybackIcon)
                        .frame(minWidth: 92)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.space, modifiers: [])

                Button {
                    stopPlayback()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }

                Button {
                    skipForward()
                } label: {
                    Label("10s", systemImage: "goforward.10")
                }
                .disabled(text.isEmpty)

                Spacer()

                Menu {
                    Button("Export WAV") {
                        exportAudio(.wav)
                    }
                    Button("Export MP3") {
                        exportAudio(.mp3)
                    }
                } label: {
                    Label("Export Audio", systemImage: "square.and.arrow.down")
                }
                .disabled(!canExportAudio)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(activeProgress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Slider(
                    value: Binding(
                        get: { activeProgress },
                        set: { value in
                            scrub(to: value)
                        }
                    ),
                    in: 0...1
                )
            }
        }
        .panelStyle()
    }

    private var kokoroInstallPanel: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 4) {
                Text("Install Kokoro neural voices")
                    .font(.headline)
                Text("Downloads the local Apple Silicon runtime and Kokoro voice model once. After install, generation works offline.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(kokoro.status.message)
                    .font(.caption.monospaced())
                    .foregroundStyle(kokoro.status.isBusy ? Color.secondary : Color.green)
            }
            Spacer()
            Button {
                Task { await kokoro.install() }
            } label: {
                Label(kokoro.status.isBusy ? "Installing" : "Install", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.borderedProminent)
            .disabled(kokoro.status.isBusy)
        }
        .padding(14)
        .background(Color.green.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var nowReadingPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Now Reading")
                    .font(.headline)
                Spacer()
                Text(activeVoiceLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(activeCurrentText.isEmpty ? "Press Play to begin." : activeCurrentText)
                .font(.system(size: 18, design: .serif))
                .lineSpacing(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color.accentColor.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .panelStyle()
    }

    private var primaryPlaybackTitle: String {
        if selectedProvider == .kokoro && !kokoro.isInstalled {
            return kokoro.status.isBusy ? "Installing" : "Install"
        }

        switch activeState {
        case .installing:
            return "Installing"
        case .generating:
            return "Generating"
        case .speaking:
            return "Pause"
        case .paused:
            return "Resume"
        default:
            return "Play"
        }
    }

    private var primaryPlaybackIcon: String {
        if selectedProvider == .kokoro && !kokoro.isInstalled {
            return "arrow.down.circle.fill"
        }

        switch activeState {
        case .speaking:
            return "pause.fill"
        case .generating, .installing:
            return "sparkles"
        default:
            return "play.fill"
        }
    }

    private var statusText: String {
        if selectedProvider == .kokoro && !kokoro.isInstalled {
            return kokoro.status.message
        }

        switch activeState {
        case .idle:
            return "Ready"
        case .installing:
            return "Installing Kokoro"
        case .generating:
            return "Generating Kokoro audio"
        case .speaking:
            return selectedProvider == .kokoro ? "Playing Kokoro audio" : "Speaking locally"
        case .paused:
            return "Paused"
        case .exporting:
            return "Exporting audio"
        case .finished:
            return "Finished"
        case .failed(let message):
            return message
        }
    }

    private var effectiveTitle: String {
        title.isEmpty ? text.derivedTitle : title
    }

    private var activeState: PlaybackState {
        selectedProvider == .kokoro ? kokoroPlayback.state : speech.state
    }

    private var activeProgress: Double {
        selectedProvider == .kokoro ? kokoroPlayback.progress : speech.progress
    }

    private var activeCurrentText: String {
        selectedProvider == .kokoro ? kokoroPlayback.currentText : speech.currentText
    }

    private var activeHighlightRange: NSRange? {
        let range = selectedProvider == .kokoro ? kokoroPlayback.currentRange : speech.currentRange
        guard range.location >= 0, range.length > 0 else { return nil }
        guard range.location + range.length <= (text as NSString).length else { return nil }
        return range
    }

    private var activeVoiceLabel: String {
        selectedProvider == .kokoro ? KokoroVoiceCatalog.label(for: selectedKokoroVoiceID) : voiceLabel(for: selectedVoice)
    }

    private var canExportAudio: Bool {
        if selectedProvider == .kokoro {
            return kokoroPlayback.generatedURL != nil
        }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func loadDefaults() {
        selectedProvider = TTSProvider(rawValue: library.settings.ttsProvider) ?? .kokoro
        selectedKokoroVoiceID = library.settings.kokoroVoiceID
        if library.settings.defaultVoiceIdentifier.isEmpty {
            selectedVoice = SpeechEngine.defaultVoiceIdentifier
            library.updateSettings { $0.defaultVoiceIdentifier = selectedVoice }
        } else {
            selectedVoice = library.settings.defaultVoiceIdentifier
        }
        rateMultiplier = library.settings.rateMultiplier
        pitchBase = library.settings.pitchBase
        volume = library.settings.volume
    }

    private func primaryPlaybackAction() {
        if selectedProvider == .kokoro {
            primaryKokoroAction()
            return
        }

        switch speech.state {
        case .speaking:
            speech.pause()
        case .paused:
            speech.resume()
        default:
            let narration = saveCurrentNarration()
            speech.speak(
                text: narration.text,
                voiceIdentifier: selectedVoice,
                rateMultiplier: rateMultiplier,
                pitchBase: pitchBase,
                volume: volume
            )
            library.updateSettings {
                $0.ttsProvider = selectedProvider.rawValue
                $0.defaultVoiceIdentifier = selectedVoice
                $0.rateMultiplier = rateMultiplier
                $0.pitchBase = pitchBase
                $0.volume = volume
            }
        }
    }

    private func primaryKokoroAction() {
        if !kokoro.isInstalled {
            Task { await kokoro.install() }
            return
        }

        switch kokoroPlayback.state {
        case .speaking:
            kokoroPlayback.pause()
        case .paused:
            kokoroPlayback.resume()
        case .generating, .installing:
            return
        default:
            let narration = saveCurrentNarration()
            Task {
                await kokoroPlayback.speak(
                    text: narration.text,
                    title: narration.title,
                    voiceID: selectedKokoroVoiceID,
                    rateMultiplier: rateMultiplier,
                    volume: volume,
                    manager: kokoro
                )
            }
            library.updateSettings {
                $0.ttsProvider = selectedProvider.rawValue
                $0.kokoroVoiceID = selectedKokoroVoiceID
                $0.rateMultiplier = rateMultiplier
                $0.pitchBase = pitchBase
                $0.volume = volume
            }
        }
    }

    @discardableResult
    private func saveCurrentNarration() -> Narration {
        library.saveNarration(
            title: effectiveTitle,
            text: text,
            voiceIdentifier: currentVoiceIdentifier,
            rateMultiplier: rateMultiplier,
            pitchBase: pitchBase,
            volume: volume
        )
    }

    private var currentVoiceIdentifier: String {
        selectedProvider == .kokoro ? "kokoro:\(selectedKokoroVoiceID)" : selectedVoice
    }

    private func load(_ narration: Narration) {
        selectedNarrationID = narration.id
        title = narration.title
        text = narration.text
        if narration.voiceIdentifier.hasPrefix("kokoro:") {
            selectedProvider = .kokoro
            selectedKokoroVoiceID = Int(narration.voiceIdentifier.replacingOccurrences(of: "kokoro:", with: "")) ?? 2
        } else {
            selectedProvider = .system
            selectedVoice = narration.voiceIdentifier
        }
        rateMultiplier = narration.rateMultiplier
        pitchBase = narration.pitchBase
        volume = narration.volume
        stopPlayback()
    }

    private func openDocument() {
        do {
            if let document = try DocumentExtractor.openDocument() {
                title = document.title
                text = document.text
                selectedNarrationID = nil
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func loadArticleURL() {
        let trimmed = articleURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            alertMessage = "Paste a valid URL."
            return
        }

        isLoadingURL = true
        Task {
            do {
                let article = try await DocumentExtractor.extractArticle(from: url)
                title = article.title
                text = article.text
                selectedNarrationID = nil
                isLoadingURL = false
            } catch {
                isLoadingURL = false
                alertMessage = error.localizedDescription
            }
        }
    }

    private func handleDroppedURLs(_ urls: [URL]) {
        guard let url = urls.first else { return }
        if url.isFileURL {
            loadDocument(at: url)
            return
        }

        articleURL = url.absoluteString
        loadArticleURL()
    }

    private func loadDocument(at url: URL) {
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer {
                if access {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            title = url.deletingPathExtension().lastPathComponent
            text = try DocumentExtractor.extractText(from: url)
            selectedNarrationID = nil
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func voiceLabel(for id: String) -> String {
        voices.first { $0.id == id }?.displayName ?? "System voice"
    }

    private func stopPlayback() {
        speech.stop()
        kokoroPlayback.stop()
    }

    private func skipBackward() {
        if selectedProvider == .kokoro {
            kokoroPlayback.skip(seconds: -10)
        } else {
            speech.skip(seconds: -10, voiceIdentifier: selectedVoice, rateMultiplier: rateMultiplier, pitchBase: pitchBase, volume: volume)
        }
    }

    private func skipForward() {
        if selectedProvider == .kokoro {
            kokoroPlayback.skip(seconds: 10)
        } else {
            speech.skip(seconds: 10, voiceIdentifier: selectedVoice, rateMultiplier: rateMultiplier, pitchBase: pitchBase, volume: volume)
        }
    }

    private func scrub(to value: Double) {
        if selectedProvider == .kokoro {
            kokoroPlayback.scrub(to: value)
        } else {
            speech.scrub(to: value, voiceIdentifier: selectedVoice, rateMultiplier: rateMultiplier, pitchBase: pitchBase, volume: volume)
        }
    }

    private func exportAudio(_ format: AudioExportFormat) {
        Task {
            do {
                let sourceURL = try await audioURLForExport()
                let exportedURL = try await AudioExporter.export(sourceURL: sourceURL, title: effectiveTitle, format: format)
                NSWorkspace.shared.activateFileViewerSelecting([exportedURL])
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func audioURLForExport() async throws -> URL {
        if selectedProvider == .kokoro {
            guard let url = kokoroPlayback.generatedURL else {
                throw AudioExportError.missingAudio
            }
            return url
        }

        speech.exportAIFF(
            text: text,
            title: effectiveTitle,
            voiceIdentifier: selectedVoice,
            rateMultiplier: rateMultiplier,
            pitchBase: pitchBase,
            volume: volume
        )

        for _ in 0..<40 {
            if let url = speech.exportedURL,
               FileManager.default.fileExists(atPath: url.path),
               (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0 > 0 {
                return url
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }

        throw AudioExportError.missingAudio
    }
}

private struct HistoryRow: View {
    let narration: Narration
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(narration.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text("\(narration.createdAt.shortDisplay) · \(narration.wordCount) words")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

private struct CountBadge: View {
    let label: String
    let value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Text(value.formatted())
                .font(.title3.monospacedDigit().bold())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

private struct BrandIcon: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            Capsule().frame(width: 5, height: 14)
            Capsule().frame(width: 5, height: 24)
            Capsule().frame(width: 5, height: 18)
        }
        .foregroundStyle(.black)
        .padding(8)
        .frame(width: 38, height: 38)
        .background(Color.green)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

private extension View {
    func panelStyle() -> some View {
        padding(18)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(.quaternary)
            }
    }
}

private let sampleText = """
Welcome to Narrato for macOS. This native version runs offline with Kokoro neural voices, local SQLite history, document import, URL extraction, playback controls, and WAV export.

Paste a long article, open a document, choose a voice, and press Play. Your text stays on your Mac.
"""
