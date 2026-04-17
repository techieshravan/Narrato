from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from app.api import routes_audio, routes_content, routes_health, routes_history, routes_settings
from app.core.config import settings
from app.core.logging import configure_logging
from app.db.database import ensure_storage_dirs, init_db


@asynccontextmanager
async def lifespan(app: FastAPI):
    ensure_storage_dirs()
    await init_db()
    yield


configure_logging()
ensure_storage_dirs()

app = FastAPI(
    title="Narrato Backend",
    description="Local-first file, history, and Kokoro TTS orchestration API.",
    version="0.1.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.mount("/media", StaticFiles(directory=settings.audio_dir), name="media")

app.include_router(routes_health.router, prefix="/api")
app.include_router(routes_settings.router, prefix="/api")
app.include_router(routes_content.router, prefix="/api")
app.include_router(routes_history.router, prefix="/api")
app.include_router(routes_audio.router, prefix="/api")
