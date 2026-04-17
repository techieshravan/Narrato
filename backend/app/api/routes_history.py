from __future__ import annotations

from typing import Annotated

import aiosqlite
from fastapi import APIRouter, Depends, HTTPException, Query

from app.db.database import get_db
from app.models.schemas import GenerationResponse, HistoryListResponse
from app.services import history

router = APIRouter(tags=["history"])


@router.get("/history", response_model=HistoryListResponse)
async def list_history(
    db: Annotated[aiosqlite.Connection, Depends(get_db)],
    query: str | None = None,
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
) -> HistoryListResponse:
    return await history.list_history(db, query=query, limit=limit, offset=offset)


@router.get("/history/{generation_id}", response_model=GenerationResponse)
async def get_history_item(
    generation_id: str,
    db: Annotated[aiosqlite.Connection, Depends(get_db)],
) -> GenerationResponse:
    generation = await history.get_generation(db, generation_id)
    if generation is None:
        raise HTTPException(status_code=404, detail="Generation not found.")
    return generation


@router.delete("/history/{generation_id}")
async def delete_history_item(
    generation_id: str,
    db: Annotated[aiosqlite.Connection, Depends(get_db)],
) -> dict[str, object]:
    deleted = await history.delete_generation(db, generation_id)
    if not deleted:
        raise HTTPException(status_code=404, detail="Generation not found.")
    return {"deleted": True, "id": generation_id}


@router.delete("/history")
async def clear_history(
    db: Annotated[aiosqlite.Connection, Depends(get_db)],
) -> dict[str, object]:
    deleted_count = await history.clear_history(db)
    return {"deleted": deleted_count}
