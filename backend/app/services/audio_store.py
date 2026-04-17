from __future__ import annotations

import asyncio
import shutil
import wave
from pathlib import Path

from mutagen import File as MutagenFile

from app.core.config import settings


MIME_TYPES = {
    "mp3": "audio/mpeg",
    "wav": "audio/wav",
}


def generation_dir(generation_id: str) -> Path:
    return _safe_path(settings.audio_dir / generation_id)


def chunk_dir(generation_id: str) -> Path:
    return generation_dir(generation_id) / "chunks"


def combined_dir(generation_id: str) -> Path:
    return generation_dir(generation_id) / "combined"


def chunk_path(generation_id: str, chunk_index: int, response_format: str) -> Path:
    return chunk_dir(generation_id) / f"chunk_{chunk_index:04d}.{response_format}"


def chunk_url(generation_id: str, chunk_index: int, response_format: str) -> str:
    return f"/media/{generation_id}/chunks/chunk_{chunk_index:04d}.{response_format}"


def combined_path(generation_id: str, response_format: str) -> Path:
    return combined_dir(generation_id) / f"narrato-{generation_id}.{response_format}"


def mime_type(response_format: str) -> str:
    return MIME_TYPES.get(response_format, "application/octet-stream")


async def save_chunk_audio(generation_id: str, chunk_index: int, response_format: str, content: bytes) -> Path:
    path = chunk_path(generation_id, chunk_index, response_format)
    path.parent.mkdir(parents=True, exist_ok=True)
    await asyncio.to_thread(path.write_bytes, content)
    return path


async def audio_duration_seconds(path: Path) -> float:
    return await asyncio.to_thread(_audio_duration_seconds_sync, path)


async def ensure_combined_audio(generation_id: str, chunk_paths: list[Path], output_format: str) -> Path:
    if not chunk_paths:
        raise ValueError("No audio chunks are available to combine.")

    if len(chunk_paths) == 1 and chunk_paths[0].suffix.lower().lstrip(".") == output_format:
        return chunk_paths[0]

    output_path = combined_path(generation_id, output_format)
    if output_path.exists():
        return output_path

    output_path.parent.mkdir(parents=True, exist_ok=True)
    list_path = output_path.parent / f"concat-{output_format}.txt"
    list_content = "\n".join(f"file '{_escape_ffmpeg_path(path)}'" for path in chunk_paths)
    await asyncio.to_thread(list_path.write_text, list_content, "utf-8")

    if output_format == "mp3":
        codec_args = ["-codec:a", "libmp3lame", "-q:a", "2"]
    elif output_format == "wav":
        codec_args = ["-acodec", "pcm_s16le", "-ar", "24000"]
    else:
        raise ValueError(f"Unsupported output format: {output_format}")

    command = [
        "ffmpeg",
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-f",
        "concat",
        "-safe",
        "0",
        "-i",
        str(list_path),
        *codec_args,
        str(output_path),
    ]
    process = await asyncio.create_subprocess_exec(
        *command,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.PIPE,
    )
    _, stderr = await process.communicate()
    if process.returncode != 0:
        raise RuntimeError(f"ffmpeg failed to combine audio: {stderr.decode(errors='replace')}")

    return output_path


def remove_generation_audio(generation_id: str) -> None:
    path = generation_dir(generation_id)
    if path.exists():
        shutil.rmtree(path)


def _audio_duration_seconds_sync(path: Path) -> float:
    audio = MutagenFile(path)
    if audio is not None and audio.info is not None and getattr(audio.info, "length", None):
        return round(float(audio.info.length), 3)

    if path.suffix.lower() == ".wav":
        with wave.open(str(path), "rb") as wav_file:
            frames = wav_file.getnframes()
            rate = wav_file.getframerate()
            if rate:
                return round(frames / float(rate), 3)

    return 0.0


def _safe_path(path: Path) -> Path:
    root = settings.audio_dir.resolve()
    resolved = path.resolve()
    if root != resolved and root not in resolved.parents:
        raise ValueError("Resolved audio path is outside of the audio directory.")
    return resolved


def _escape_ffmpeg_path(path: Path) -> str:
    return str(path).replace("'", "'\\''")
