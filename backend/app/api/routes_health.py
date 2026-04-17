from fastapi import APIRouter

from app.core.config import settings
from app.services.kokoro_client import KokoroClient

router = APIRouter(tags=["health"])


@router.get("/health")
async def health() -> dict[str, str]:
    return {"status": "healthy", "service": "narrato-backend"}


@router.get("/health/ready")
async def ready() -> dict[str, object]:
    tts_status = "unknown"
    try:
        await KokoroClient().health()
        tts_status = "healthy"
    except Exception:
        tts_status = "unreachable"
    return {
        "status": "ready" if tts_status == "healthy" else "degraded",
        "database": str(settings.sqlite_path),
        "audio_dir": str(settings.audio_dir),
        "tts": tts_status,
    }
