from fastapi import APIRouter, HTTPException

from app.core.config import settings
from app.models.schemas import SettingsResponse, VoicesResponse
from app.services.kokoro_client import KokoroClient

router = APIRouter(tags=["settings"])


@router.get("/settings", response_model=SettingsResponse)
async def get_settings() -> SettingsResponse:
    return SettingsResponse(
        default_voice=settings.default_voice,
        default_speed=1.0,
        default_chunk_chars=settings.default_chunk_chars,
        supported_formats=["mp3", "wav"],
        speed_options=[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0],
        pitch_supported=settings.tts_supports_pitch,
        max_upload_mb=settings.max_upload_mb,
        max_chunk_chars=settings.max_chunk_chars,
    )


@router.get("/voices", response_model=VoicesResponse)
async def list_voices() -> VoicesResponse:
    try:
        voices = await KokoroClient().voices()
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"Could not reach Kokoro voices endpoint: {exc}") from exc
    return VoicesResponse(voices=voices, default_voice=settings.default_voice)


@router.get("/samples")
async def sample_presets() -> dict[str, list[dict[str, str]]]:
    return {
        "samples": [
            {
                "id": "news",
                "label": "Try with a news article",
                "title": "Morning Brief",
                "text": (
                    "City transit officials opened a new riverfront station this morning, "
                    "cutting the downtown commute by nearly twelve minutes. Local businesses "
                    "expect the change to bring more foot traffic, while planners say the next "
                    "phase will add safer bike access and shaded pedestrian routes."
                ),
            },
            {
                "id": "poem",
                "label": "Try with a poem",
                "title": "Small Weather",
                "text": (
                    "The rain writes softly on the glass.\n"
                    "A kettle hums, the hours pass.\n"
                    "Somewhere a train unthreads the night,\n"
                    "and morning folds the dark to light."
                ),
            },
            {
                "id": "story",
                "label": "Try with a short story",
                "title": "The Lantern Map",
                "text": (
                    "Mira found the map inside an old brass lantern. Each time she lit the wick, "
                    "new streets appeared in blue ink, leading her through parts of the city that "
                    "only existed after midnight."
                ),
            },
        ]
    }
