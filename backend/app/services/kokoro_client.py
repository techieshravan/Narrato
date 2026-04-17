from __future__ import annotations

import asyncio
from typing import Any

import httpx

from app.core.config import settings
from app.models.schemas import Voice


class KokoroClient:
    def __init__(self, base_url: str | None = None) -> None:
        self.base_url = (base_url or settings.tts_base_url).rstrip("/")

    async def health(self) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=5.0) as client:
            response = await client.get(f"{self.base_url}/health")
            response.raise_for_status()
            return response.json()

    async def voices(self) -> list[Voice]:
        async with httpx.AsyncClient(timeout=15.0) as client:
            response = await client.get(f"{self.base_url}/v1/audio/voices")
            response.raise_for_status()
            payload = response.json()

        raw_voices = payload.get("voices", payload) if isinstance(payload, dict) else payload
        if not isinstance(raw_voices, list):
            return []
        return [self._normalize_voice(raw_voice) for raw_voice in raw_voices]

    async def speech(
        self,
        *,
        text: str,
        voice: str,
        speed: float,
        response_format: str,
        pitch: float | None = None,
    ) -> bytes:
        last_error: Exception | None = None
        for attempt in range(3):
            try:
                return await self._speech_once(
                    text=text,
                    voice=voice,
                    speed=speed,
                    response_format=response_format,
                    pitch=pitch,
                )
            except (httpx.ConnectError, httpx.ReadError, httpx.RemoteProtocolError, httpx.ReadTimeout, RuntimeError) as exc:
                last_error = exc
                if attempt == 2:
                    break
                await asyncio.sleep(1.5 * (attempt + 1))
                await self._wait_for_health()

        raise RuntimeError(f"Kokoro speech request failed after retries: {last_error}") from last_error

    async def _speech_once(
        self,
        *,
        text: str,
        voice: str,
        speed: float,
        response_format: str,
        pitch: float | None = None,
    ) -> bytes:
        payload: dict[str, Any] = {
            "model": settings.tts_model,
            "input": text,
            "voice": voice,
            "response_format": response_format,
            "speed": speed,
        }
        if pitch is not None and settings.tts_supports_pitch:
            payload["pitch"] = pitch

        timeout = httpx.Timeout(connect=10.0, read=180.0, write=15.0, pool=10.0)
        async with httpx.AsyncClient(timeout=timeout) as client:
            response = await client.post(f"{self.base_url}/v1/audio/speech", json=payload)
            try:
                response.raise_for_status()
            except httpx.HTTPStatusError as exc:
                detail = response.text[:500]
                raise RuntimeError(f"Kokoro speech request failed: {response.status_code} {detail}") from exc

        if not response.content:
            raise RuntimeError("Kokoro returned an empty audio response")
        return response.content

    async def _wait_for_health(self) -> None:
        for _ in range(12):
            try:
                await self.health()
                return
            except Exception:
                await asyncio.sleep(1.0)

    def _normalize_voice(self, raw_voice: Any) -> Voice:
        if isinstance(raw_voice, str):
            return Voice(id=raw_voice, name=_voice_label(raw_voice), raw=raw_voice)
        if isinstance(raw_voice, dict):
            voice_id = str(raw_voice.get("id") or raw_voice.get("name") or raw_voice.get("voice") or "")
            return Voice(
                id=voice_id,
                name=str(raw_voice.get("name") or _voice_label(voice_id)),
                language=raw_voice.get("language") or raw_voice.get("lang"),
                gender=raw_voice.get("gender"),
                raw=raw_voice,
            )
        raw_text = str(raw_voice)
        return Voice(id=raw_text, name=_voice_label(raw_text), raw=raw_voice)


def _voice_label(voice_id: str) -> str:
    if not voice_id:
        return "Unknown voice"
    return voice_id.replace("_", " ").replace("-", " ").title()
