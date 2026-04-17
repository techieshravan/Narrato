SCHEMA_SQL = """
PRAGMA journal_mode=WAL;
PRAGMA foreign_keys=ON;

CREATE TABLE IF NOT EXISTS generations (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    source_type TEXT NOT NULL DEFAULT 'text',
    source_url TEXT,
    original_filename TEXT,
    text TEXT NOT NULL,
    voice TEXT NOT NULL,
    speed REAL NOT NULL,
    pitch REAL,
    response_format TEXT NOT NULL,
    status TEXT NOT NULL,
    error TEXT,
    character_count INTEGER NOT NULL,
    word_count INTEGER NOT NULL,
    duration_seconds REAL NOT NULL DEFAULT 0,
    chunk_count INTEGER NOT NULL DEFAULT 0,
    settings_json TEXT NOT NULL DEFAULT '{}',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS generation_chunks (
    id TEXT PRIMARY KEY,
    generation_id TEXT NOT NULL,
    chunk_index INTEGER NOT NULL,
    text TEXT NOT NULL,
    audio_path TEXT NOT NULL,
    response_format TEXT NOT NULL,
    character_start INTEGER NOT NULL,
    character_end INTEGER NOT NULL,
    duration_seconds REAL NOT NULL DEFAULT 0,
    word_count INTEGER NOT NULL DEFAULT 0,
    cues_json TEXT NOT NULL DEFAULT '{}',
    created_at TEXT NOT NULL,
    FOREIGN KEY(generation_id) REFERENCES generations(id) ON DELETE CASCADE,
    UNIQUE(generation_id, chunk_index)
);

CREATE INDEX IF NOT EXISTS idx_generations_created_at
    ON generations(created_at DESC);

CREATE INDEX IF NOT EXISTS idx_generations_search
    ON generations(title, voice, source_url);

CREATE INDEX IF NOT EXISTS idx_generation_chunks_generation
    ON generation_chunks(generation_id, chunk_index);
"""
