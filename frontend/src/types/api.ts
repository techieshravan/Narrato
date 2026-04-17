export type AudioFormat = "mp3" | "wav";
export type GenerationStatus = "generating" | "ready" | "error";
export type SourceType = "text" | "upload" | "url" | "preset" | "history";
export type HighlightMode = "sentence" | "word";

export interface Cue {
  kind: HighlightMode;
  text: string;
  start: number;
  end: number;
  character_start: number;
  character_end: number;
}

export interface AudioChunk {
  id: string;
  generation_id: string;
  chunk_index: number;
  text: string;
  audio_url: string;
  response_format: AudioFormat;
  character_start: number;
  character_end: number;
  duration_seconds: number;
  word_count: number;
  cues: Record<HighlightMode, Cue[]>;
  created_at: string;
}

export interface Generation {
  id: string;
  title: string;
  source_type: SourceType;
  source_url?: string | null;
  original_filename?: string | null;
  text: string;
  voice: string;
  speed: number;
  pitch?: number | null;
  response_format: AudioFormat;
  status: GenerationStatus;
  error?: string | null;
  character_count: number;
  word_count: number;
  duration_seconds: number;
  chunk_count: number;
  settings: Record<string, unknown>;
  chunks: AudioChunk[];
  download_urls: Record<AudioFormat, string>;
  share_url: string;
  created_at: string;
  updated_at: string;
}

export interface HistoryItem {
  id: string;
  title: string;
  source_type: SourceType;
  source_url?: string | null;
  voice: string;
  speed: number;
  status: GenerationStatus;
  character_count: number;
  word_count: number;
  duration_seconds: number;
  chunk_count: number;
  created_at: string;
  updated_at: string;
}

export interface HistoryListResponse {
  items: HistoryItem[];
  total: number;
  limit: number;
  offset: number;
}

export interface Voice {
  id: string;
  name: string;
  language?: string | null;
  gender?: string | null;
  raw?: unknown;
}

export interface SettingsResponse {
  default_voice: string;
  default_speed: number;
  default_chunk_chars: number;
  supported_formats: AudioFormat[];
  speed_options: number[];
  pitch_supported: boolean;
  max_upload_mb: number;
  max_chunk_chars: number;
}

export interface SamplePreset {
  id: string;
  label: string;
  title: string;
  text: string;
}

export interface ExtractedContent {
  title?: string | null;
  text: string;
  source_type: "upload" | "url";
  source_url?: string | null;
  filename?: string | null;
  content_type?: string | null;
  character_count: number;
  word_count: number;
}

export interface GenerateSpeechPayload {
  text: string;
  voice: string;
  speed: number;
  pitch?: number | null;
  response_format: AudioFormat;
  chunk_size: number;
  source_type: SourceType;
  source_url?: string | null;
  original_filename?: string | null;
  title?: string | null;
  highlight_mode: HighlightMode;
}

export type GenerateEvent =
  | {
      event: "generation_created";
      generation: Generation;
      planned_chunk_count: number;
    }
  | {
      event: "chunk_started";
      generation_id: string;
      chunk_index: number;
    }
  | {
      event: "chunk_ready";
      chunk: AudioChunk;
    }
  | {
      event: "generation_ready";
      generation: Generation | null;
    }
  | {
      event: "error";
      generation_id?: string | null;
      message: string;
    };
