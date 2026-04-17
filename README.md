# Narrato

Narrato is a local-first text-to-speech web app powered by Kokoro TTS. It runs with Docker Compose, stores history in SQLite, keeps generated audio in a Docker volume, and exposes only the nginx frontend on your host machine.

## Quick Start

```bash
cp .env.example .env
docker compose up -d --build
```

Open [http://localhost:8765](http://localhost:8765).

The first run pulls the Kokoro CPU image and prepares model files in the `kokoro_models` volume. Later starts reuse that cache.

To watch logs:

```bash
docker compose logs -f
```

To stop:

```bash
docker compose down
```

To reset history and generated audio:

```bash
docker compose down -v
```

## Architecture

```mermaid
flowchart LR
    Browser["Browser\nhttp://localhost:8765"] --> Nginx["frontend\nReact build served by nginx"]
    Nginx --> Backend["backend\nFastAPI"]
    Backend --> SQLite[("narrato_db\nSQLite history")]
    Backend --> Audio[("narrato_audio\ngenerated chunks")]
    Backend --> Kokoro["tts\nKokoro FastAPI CPU"]
    Kokoro --> Models[("kokoro_models\nmodel cache")]
```

Only `frontend` publishes a host port. `backend` and `tts` stay on the private Docker network.

## Features

- Paste large text into an auto-resizing editor.
- Drag and drop `.txt`, `.md`, `.pdf`, `.docx`, `.html`, or `.htm` files.
- Extract readable text from a URL with `readability-lxml`.
- Generate MP3 or WAV audio through Kokoro's OpenAI-compatible endpoint.
- Auto-chunk long text and stream chunk events to the UI.
- Play, pause, stop, skip, scrub, adjust volume, and mute.
- Sentence or word cue highlighting based on generated chunk timing estimates.
- Dynamic Kokoro voice list.
- History search, replay, delete, and clear.
- Local share URLs such as `/g/<generation-id>`.
- Dark mode by default, with a light mode toggle saved in `localStorage`.

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| Space | Play or pause |
| Left Arrow | Skip back 10 seconds |
| Right Arrow | Skip forward 10 seconds |
| Up Arrow | Increase volume |
| Down Arrow | Decrease volume |
| `+` / `-` | Adjust speed for the next generation |

## Services

| Service | Purpose | Host Exposure |
| --- | --- | --- |
| `frontend` | nginx + React app | `localhost:8765` |
| `backend` | File extraction, history, audio orchestration | private network only |
| `tts` | Kokoro FastAPI CPU image | private network only |

## Configuration

Copy `.env.example` to `.env` and adjust values as needed.

Useful settings:

- `FRONTEND_PORT`: host port for the app. Default: `8765`.
- `KOKORO_IMAGE`: CPU Kokoro image. Default: `ghcr.io/remsky/kokoro-fastapi-cpu:latest`.
- `DEFAULT_VOICE`: backend default voice. Default: `af_heart`.
- `DEFAULT_CHUNK_CHARS`: Narrato chunk size. Default: `1200`.
- `MAX_UPLOAD_MB`: maximum file upload size. Default: `50`.
- `ALLOW_URL_FETCH`: enables URL extraction. Default: `true`.
- `ALLOW_PRIVATE_URLS`: allows fetching private or localhost URLs. Default: `false`.

## Local-First Notes

Narrato does not call hosted TTS APIs or telemetry services. Docker may need network access to pull images, install dependencies during image build, and download or verify Kokoro model assets on first run. URL extraction fetches the URL you paste by design. Normal TTS generation and replay are local.

## Troubleshooting

Check container health:

```bash
docker compose ps
```

Check backend logs:

```bash
docker compose logs -f backend
```

Check Kokoro logs:

```bash
docker compose logs -f tts
```

If the UI loads but voices do not appear, verify the TTS container is healthy:

```bash
docker compose exec tts curl -fsS http://127.0.0.1:8880/health
```

If generation starts but audio never appears, inspect backend logs and confirm the audio volume is writable:

```bash
docker compose logs backend
docker compose exec backend python -c "from pathlib import Path; p=Path('/audio/probe.txt'); p.write_text('ok'); print(p.read_text())"
```

If port `8765` is already in use, set a different port in `.env`:

```bash
FRONTEND_PORT=8770
```

Then restart:

```bash
docker compose up -d
```
