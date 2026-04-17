from functools import lru_cache
from pathlib import Path

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    app_env: str = "development"
    database_url: str = "sqlite:///./narrato.db"
    audio_dir: Path = Path("./audio")
    tts_base_url: str = "http://tts:8880"
    tts_model: str = "kokoro"
    tts_supports_pitch: bool = False

    max_upload_mb: int = 50
    max_url_bytes: int = 15 * 1024 * 1024
    allow_url_fetch: bool = True
    allow_private_urls: bool = False

    default_voice: str = "af_heart"
    default_chunk_chars: int = 1200
    min_chunk_chars: int = 300
    max_chunk_chars: int = 5000
    default_response_format: str = "mp3"

    cors_origins: list[str] = Field(default_factory=lambda: ["*"])

    @property
    def sqlite_path(self) -> Path:
        prefix = "sqlite:///"
        if self.database_url.startswith(prefix):
            raw_path = self.database_url[len(prefix) :]
            return Path(raw_path)
        if self.database_url.startswith("sqlite://"):
            raw_path = self.database_url[len("sqlite://") :]
            return Path(raw_path)
        return Path(self.database_url)

    @property
    def max_upload_bytes(self) -> int:
        return self.max_upload_mb * 1024 * 1024


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
