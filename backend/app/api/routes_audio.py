from __future__ import annotations

import json
import re
from typing import Annotated, Any

import aiosqlite
from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import FileResponse, StreamingResponse

from app.core.config import settings
from app.db.database import get_db
from app.models.schemas import AudioFormat, GenerateSpeechRequest, GenerationResponse
from app.services import audio_store, history
from app.services.chunking import build_cues, chunk_text, normalize_text
from app.services.kokoro_client import KokoroClient

router = APIRouter(tags=["audio"])


@router.post("/audio/generate")
async def generate_audio(
    request: GenerateSpeechRequest,
    db: Annotated[aiosqlite.Connection, Depends(get_db)],
) -> StreamingResponse:
    text = normalize_text(request.text)
    if not text:
        raise HTTPException(status_code=400, detail="Text is required.")

    chunk_size = request.chunk_size or settings.default_chunk_chars
    chunk_size = max(settings.min_chunk_chars, min(chunk_size, settings.max_chunk_chars))
    chunks = chunk_text(text, chunk_size=chunk_size, min_chunk_chars=settings.min_chunk_chars)
    if not chunks:
        raise HTTPException(status_code=400, detail="No speakable text was found.")

    request = request.model_copy(update={"text": text, "voice": request.voice or settings.default_voice})
    generation = await history.create_generation(
        db,
        request=request,
        text=text,
        planned_chunk_count=len(chunks),
        chunk_size=chunk_size,
    )

    async def stream_events():
        yield _event(
            "generation_created",
            {
                "generation": generation.model_dump(mode="json"),
                "planned_chunk_count": len(chunks),
            },
        )
        async with aiosqlite.connect(settings.sqlite_path) as stream_db:
            stream_db.row_factory = aiosqlite.Row
            await stream_db.execute("PRAGMA foreign_keys=ON")
            client = KokoroClient()
            try:
                for chunk in chunks:
                    yield _event("chunk_started", {"generation_id": generation.id, "chunk_index": chunk.index})
                    audio = await client.speech(
                        text=chunk.text,
                        voice=request.voice or settings.default_voice,
                        speed=request.speed,
                        response_format=request.response_format,
                        pitch=request.pitch,
                    )
                    path = await audio_store.save_chunk_audio(generation.id, chunk.index, request.response_format, audio)
                    duration_seconds = await audio_store.audio_duration_seconds(path)
                    cues = build_cues(chunk, duration_seconds)
                    chunk_record = await history.insert_chunk(
                        stream_db,
                        generation_id=generation.id,
                        chunk=chunk,
                        audio_path=path,
                        response_format=request.response_format,
                        duration_seconds=duration_seconds,
                        cues=cues,
                    )
                    yield _event("chunk_ready", {"chunk": chunk_record.model_dump(mode="json")})

                await history.mark_generation_ready(stream_db, generation.id)
                ready_generation = await history.get_generation(stream_db, generation.id)
                yield _event(
                    "generation_ready",
                    {"generation": ready_generation.model_dump(mode="json") if ready_generation else None},
                )
            except Exception as exc:
                await history.mark_generation_error(stream_db, generation.id, str(exc))
                yield _event("error", {"generation_id": generation.id, "message": str(exc)})

    return StreamingResponse(stream_events(), media_type="application/x-ndjson")


@router.get("/generations/{generation_id}/manifest", response_model=GenerationResponse)
async def generation_manifest(
    generation_id: str,
    db: Annotated[aiosqlite.Connection, Depends(get_db)],
) -> GenerationResponse:
    generation = await history.get_generation(db, generation_id)
    if generation is None:
        raise HTTPException(status_code=404, detail="Generation not found.")
    return generation


@router.get("/generations/{generation_id}/download")
async def download_generation(
    generation_id: str,
    db: Annotated[aiosqlite.Connection, Depends(get_db)],
    format: AudioFormat = Query(default="mp3"),
) -> FileResponse:
    generation = await history.get_generation(db, generation_id)
    if generation is None:
        raise HTTPException(status_code=404, detail="Generation not found.")
    paths = await history.chunk_paths(db, generation_id)
    if not paths:
        raise HTTPException(status_code=404, detail="No generated audio chunks were found.")

    try:
        output_path = await audio_store.ensure_combined_audio(generation_id, paths, format)
    except Exception as exc:
        raise HTTPException(status_code=500, detail=f"Could not prepare download: {exc}") from exc

    filename = f"{_safe_filename(generation.title)}.{format}"
    return FileResponse(path=output_path, media_type=audio_store.mime_type(format), filename=filename)


def _event(event_name: str, payload: dict[str, Any]) -> str:
    return json.dumps({"event": event_name, **payload}, ensure_ascii=False) + "\n"


def _safe_filename(title: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9._-]+", "-", title.strip().lower()).strip("-")
    return cleaned[:80] or "narrato-audio"
