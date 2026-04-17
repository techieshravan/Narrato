from __future__ import annotations

from typing import Any, Literal

from pydantic import BaseModel, Field, field_validator


AudioFormat = Literal["mp3", "wav"]
GenerationStatus = Literal["generating", "ready", "error"]
SourceType = Literal["text", "upload", "url", "preset", "history"]
HighlightMode = Literal["sentence", "word"]


class Cue(BaseModel):
    kind: Literal["sentence", "word"]
    text: str
    start: float
    end: float
    character_start: int
    character_end: int


class AudioChunkResponse(BaseModel):
    id: str
    generation_id: str
    chunk_index: int
    text: str
    audio_url: str
    response_format: AudioFormat
    character_start: int
    character_end: int
    duration_seconds: float
    word_count: int
    cues: dict[str, list[Cue]]
    created_at: str


class GenerationResponse(BaseModel):
    id: str
    title: str
    source_type: SourceType
    source_url: str | None = None
    original_filename: str | None = None
    text: str
    voice: str
    speed: float
    pitch: float | None = None
    response_format: AudioFormat
    status: GenerationStatus
    error: str | None = None
    character_count: int
    word_count: int
    duration_seconds: float
    chunk_count: int
    settings: dict[str, Any] = Field(default_factory=dict)
    chunks: list[AudioChunkResponse] = Field(default_factory=list)
    download_urls: dict[str, str] = Field(default_factory=dict)
    share_url: str
    created_at: str
    updated_at: str


class HistoryItem(BaseModel):
    id: str
    title: str
    source_type: SourceType
    source_url: str | None = None
    voice: str
    speed: float
    status: GenerationStatus
    character_count: int
    word_count: int
    duration_seconds: float
    chunk_count: int
    created_at: str
    updated_at: str


class HistoryListResponse(BaseModel):
    items: list[HistoryItem]
    total: int
    limit: int
    offset: int


class GenerateSpeechRequest(BaseModel):
    text: str = Field(min_length=1)
    voice: str | None = None
    speed: float = Field(default=1.0, ge=0.5, le=2.0)
    pitch: float | None = Field(default=None, ge=0.5, le=2.0)
    response_format: AudioFormat = "mp3"
    chunk_size: int | None = Field(default=None, ge=300, le=5000)
    source_type: SourceType = "text"
    source_url: str | None = None
    original_filename: str | None = None
    title: str | None = None
    highlight_mode: HighlightMode = "sentence"

    @field_validator("speed")
    @classmethod
    def validate_speed_step(cls, value: float) -> float:
        step_value = round((value - 0.5) / 0.25)
        expected = 0.5 + step_value * 0.25
        if abs(value - expected) > 1e-9:
            raise ValueError("speed must use 0.25 increments between 0.5 and 2.0")
        return value


class ExtractedContentResponse(BaseModel):
    title: str | None = None
    text: str
    source_type: Literal["upload", "url"]
    source_url: str | None = None
    filename: str | None = None
    content_type: str | None = None
    character_count: int
    word_count: int


class UrlExtractRequest(BaseModel):
    url: str


class Voice(BaseModel):
    id: str
    name: str
    language: str | None = None
    gender: str | None = None
    raw: Any = None


class VoicesResponse(BaseModel):
    voices: list[Voice]
    default_voice: str


class SettingsResponse(BaseModel):
    default_voice: str
    default_speed: float
    default_chunk_chars: int
    supported_formats: list[AudioFormat]
    speed_options: list[float]
    pitch_supported: bool
    max_upload_mb: int
    max_chunk_chars: int


class ErrorEvent(BaseModel):
    event: Literal["error"]
    generation_id: str | None = None
    message: str
