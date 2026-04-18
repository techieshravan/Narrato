# Narrato for macOS

Narrato for macOS is a native SwiftUI text-to-speech app for Apple Silicon. It can use Kokoro neural voices locally without bundling the model in the app. On first use, click **Install** to download the local Kokoro runtime and model into your Mac's Application Support cache. After that, generation works offline with no Docker, Python, Node, or cloud API.

## Build

```bash
cd NarratoMac
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

The app bundle is created at:

```text
NarratoMac/dist/Narrato.app
```

Open it with:

```bash
open dist/Narrato.app
```

Install it so Spotlight can find it:

```bash
chmod +x scripts/install-app.sh
./scripts/install-app.sh
```

The install script copies Narrato to `~/Applications/Narrato.app` and registers it with LaunchServices.

## Kokoro Voices

- The app stays small because Kokoro is not bundled inside `Narrato.app`.
- First install downloads the Apple Silicon sherpa-onnx runtime and Kokoro v1.0 voice model.
- The Kokoro cache is stored at `~/Library/Application Support/Narrato/Kokoro`.
- Generated Kokoro audio is saved as local WAV files in `~/Library/Application Support/Narrato/Generated`.
- Apple system voices are still available as a fallback engine.

## Features

- Fixed-height scrollable editor that does not grow with long loaded text.
- Word-level highlighting for Apple system speech and sentence-level highlighting for Kokoro playback.
- Drag and drop TXT, Markdown, HTML, PDF, DOCX, or URLs into the editor.
- Paste an article URL and load readable content locally after the page is fetched.
- History is stored in SQLite at `~/Library/Application Support/Narrato/history.sqlite3`.
- WAV export works through macOS audio conversion. MP3 export is surfaced in the UI, but stock macOS may not expose an MP3 encoder; if that happens Narrato shows a clear error and WAV remains available.

## Notes

- Kokoro neural voices are powered by the local `sherpa-onnx-offline-tts` runtime.
- Apple fallback voices use macOS system speech through `NSSpeechSynthesizer`.
- Existing JSON history is migrated once from `~/Library/Application Support/Narrato/history.json`.
- Apple system audio is staged as AIFF before converting to WAV.
- Kokoro audio is generated as WAV.
- PDF extraction uses Apple PDFKit.
- TXT, Markdown, HTML, and DOCX text extraction are handled locally.
