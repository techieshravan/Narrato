from __future__ import annotations

import json
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import aiosqlite

from app.models.schemas import (
    AudioChunkResponse,
    Cue,
    GenerateSpeechRequest,
    GenerationResponse,
    HistoryItem,
    HistoryListResponse,
)
from app.services import audio_store
from app.services.chunking import ChunkPlan, count_words, derive_title


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


async def create_generation(
    db: aiosqlite.Connection,
    *,
    request: GenerateSpeechRequest,
    text: str,
    planned_chunk_count: int,
    chunk_size: int,
) -> GenerationResponse:
    generation_id = str(uuid.uuid4())
    created_at = now_iso()
    title = request.title or derive_title(text)
    settings_json = json.dumps(
        {
            "chunk_size": chunk_size,
            "highlight_mode": request.highlight_mode,
            "planned_chunk_count": planned_chunk_count,
        }
    )
    await db.execute(
        """
        INSERT INTO generations (
            id, title, source_type, source_url, original_filename, text, voice, speed, pitch,
            response_format, status, error, character_count, word_count, duration_seconds,
            chunk_count, settings_json, created_at, updated_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'generating', NULL, ?, ?, 0, 0, ?, ?, ?)
        """,
        (
            generation_id,
            title,
            request.source_type,
            request.source_url,
            request.original_filename,
            text,
            request.voice or "",
            request.speed,
            request.pitch,
            request.response_format,
            len(text),
            count_words(text),
            settings_json,
            created_at,
            created_at,
        ),
    )
    await db.commit()
    generation = await get_generation(db, generation_id)
    if generation is None:
        raise RuntimeError("Failed to create generation record.")
    return generation


async def insert_chunk(
    db: aiosqlite.Connection,
    *,
    generation_id: str,
    chunk: ChunkPlan,
    audio_path: Path,
    response_format: str,
    duration_seconds: float,
    cues: dict[str, list[Cue]],
) -> AudioChunkResponse:
    chunk_id = str(uuid.uuid4())
    created_at = now_iso()
    await db.execute(
        """
        INSERT INTO generation_chunks (
            id, generation_id, chunk_index, text, audio_path, response_format,
            character_start, character_end, duration_seconds, word_count, cues_json, created_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        (
            chunk_id,
            generation_id,
            chunk.index,
            chunk.text,
            str(audio_path),
            response_format,
            chunk.character_start,
            chunk.character_end,
            duration_seconds,
            count_words(chunk.text),
            _dump_cues(cues),
            created_at,
        ),
    )
    await db.execute(
        """
        UPDATE generations
        SET chunk_count = (
            SELECT COUNT(*) FROM generation_chunks WHERE generation_id = ?
        ),
        duration_seconds = (
            SELECT COALESCE(SUM(duration_seconds), 0) FROM generation_chunks WHERE generation_id = ?
        ),
        updated_at = ?
        WHERE id = ?
        """,
        (generation_id, generation_id, now_iso(), generation_id),
    )
    await db.commit()
    row = await _fetch_chunk(db, generation_id, chunk.index)
    if row is None:
        raise RuntimeError("Failed to create chunk record.")
    return _row_to_chunk(row)


async def mark_generation_ready(db: aiosqlite.Connection, generation_id: str) -> None:
    await db.execute(
        """
        UPDATE generations
        SET status = 'ready',
            error = NULL,
            duration_seconds = (
                SELECT COALESCE(SUM(duration_seconds), 0) FROM generation_chunks WHERE generation_id = ?
            ),
            chunk_count = (
                SELECT COUNT(*) FROM generation_chunks WHERE generation_id = ?
            ),
            updated_at = ?
        WHERE id = ?
        """,
        (generation_id, generation_id, now_iso(), generation_id),
    )
    await db.commit()


async def mark_generation_error(db: aiosqlite.Connection, generation_id: str, error: str) -> None:
    await db.execute(
        """
        UPDATE generations
        SET status = 'error', error = ?, updated_at = ?
        WHERE id = ?
        """,
        (error, now_iso(), generation_id),
    )
    await db.commit()


async def get_generation(db: aiosqlite.Connection, generation_id: str) -> GenerationResponse | None:
    cursor = await db.execute("SELECT * FROM generations WHERE id = ?", (generation_id,))
    row = await cursor.fetchone()
    if row is None:
        return None
    chunks = [_row_to_chunk(chunk_row) for chunk_row in await _fetch_chunks(db, generation_id)]
    return _row_to_generation(row, chunks)


async def list_history(
    db: aiosqlite.Connection,
    *,
    query: str | None,
    limit: int,
    offset: int,
) -> HistoryListResponse:
    where = ""
    params: list[Any] = []
    if query:
        like = f"%{query}%"
        where = "WHERE title LIKE ? OR text LIKE ? OR voice LIKE ? OR COALESCE(source_url, '') LIKE ?"
        params.extend([like, like, like, like])

    count_cursor = await db.execute(f"SELECT COUNT(*) AS total FROM generations {where}", params)
    total_row = await count_cursor.fetchone()
    total = int(total_row["total"] if total_row else 0)

    cursor = await db.execute(
        f"""
        SELECT * FROM generations
        {where}
        ORDER BY created_at DESC
        LIMIT ? OFFSET ?
        """,
        [*params, limit, offset],
    )
    rows = await cursor.fetchall()
    return HistoryListResponse(
        items=[_row_to_history_item(row) for row in rows],
        total=total,
        limit=limit,
        offset=offset,
    )


async def delete_generation(db: aiosqlite.Connection, generation_id: str) -> bool:
    cursor = await db.execute("SELECT id FROM generations WHERE id = ?", (generation_id,))
    exists = await cursor.fetchone()
    if exists is None:
        return False
    await db.execute("DELETE FROM generations WHERE id = ?", (generation_id,))
    await db.commit()
    audio_store.remove_generation_audio(generation_id)
    return True


async def clear_history(db: aiosqlite.Connection) -> int:
    cursor = await db.execute("SELECT id FROM generations")
    ids = [row["id"] for row in await cursor.fetchall()]
    await db.execute("DELETE FROM generations")
    await db.commit()
    for generation_id in ids:
        audio_store.remove_generation_audio(generation_id)
    return len(ids)


async def chunk_paths(db: aiosqlite.Connection, generation_id: str) -> list[Path]:
    rows = await _fetch_chunks(db, generation_id)
    return [Path(row["audio_path"]) for row in rows]


async def _fetch_chunks(db: aiosqlite.Connection, generation_id: str) -> list[aiosqlite.Row]:
    cursor = await db.execute(
        """
        SELECT * FROM generation_chunks
        WHERE generation_id = ?
        ORDER BY chunk_index ASC
        """,
        (generation_id,),
    )
    return await cursor.fetchall()


async def _fetch_chunk(db: aiosqlite.Connection, generation_id: str, chunk_index: int) -> aiosqlite.Row | None:
    cursor = await db.execute(
        """
        SELECT * FROM generation_chunks
        WHERE generation_id = ? AND chunk_index = ?
        """,
        (generation_id, chunk_index),
    )
    return await cursor.fetchone()


def _row_to_generation(row: aiosqlite.Row, chunks: list[AudioChunkResponse]) -> GenerationResponse:
    generation_id = row["id"]
    return GenerationResponse(
        id=generation_id,
        title=row["title"],
        source_type=row["source_type"],
        source_url=row["source_url"],
        original_filename=row["original_filename"],
        text=row["text"],
        voice=row["voice"],
        speed=row["speed"],
        pitch=row["pitch"],
        response_format=row["response_format"],
        status=row["status"],
        error=row["error"],
        character_count=row["character_count"],
        word_count=row["word_count"],
        duration_seconds=row["duration_seconds"],
        chunk_count=row["chunk_count"],
        settings=json.loads(row["settings_json"] or "{}"),
        chunks=chunks,
        download_urls={
            "mp3": f"/api/generations/{generation_id}/download?format=mp3",
            "wav": f"/api/generations/{generation_id}/download?format=wav",
        },
        share_url=f"/g/{generation_id}",
        created_at=row["created_at"],
        updated_at=row["updated_at"],
    )


def _row_to_history_item(row: aiosqlite.Row) -> HistoryItem:
    return HistoryItem(
        id=row["id"],
        title=row["title"],
        source_type=row["source_type"],
        source_url=row["source_url"],
        voice=row["voice"],
        speed=row["speed"],
        status=row["status"],
        character_count=row["character_count"],
        word_count=row["word_count"],
        duration_seconds=row["duration_seconds"],
        chunk_count=row["chunk_count"],
        created_at=row["created_at"],
        updated_at=row["updated_at"],
    )


def _row_to_chunk(row: aiosqlite.Row) -> AudioChunkResponse:
    cues = _load_cues(row["cues_json"])
    return AudioChunkResponse(
        id=row["id"],
        generation_id=row["generation_id"],
        chunk_index=row["chunk_index"],
        text=row["text"],
        audio_url=audio_store.chunk_url(row["generation_id"], row["chunk_index"], row["response_format"]),
        response_format=row["response_format"],
        character_start=row["character_start"],
        character_end=row["character_end"],
        duration_seconds=row["duration_seconds"],
        word_count=row["word_count"],
        cues=cues,
        created_at=row["created_at"],
    )


def _dump_cues(cues: dict[str, list[Cue]]) -> str:
    return json.dumps({key: [cue.model_dump() for cue in value] for key, value in cues.items()})


def _load_cues(raw: str) -> dict[str, list[Cue]]:
    payload = json.loads(raw or "{}")
    return {
        "sentence": [Cue(**cue) for cue in payload.get("sentence", [])],
        "word": [Cue(**cue) for cue in payload.get("word", [])],
    }
