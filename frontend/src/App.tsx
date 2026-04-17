import { useEffect, useMemo, useRef, useState } from "react";
import {
  clearHistory,
  deleteGeneration,
  extractUpload,
  extractUrl,
  generateSpeech,
  getGeneration,
  getHistory,
  getSamples,
  getSettings,
  getVoices
} from "./lib/api";
import { absoluteUrl, countWords, formatDate, formatDuration, formatNumber, titleFromText } from "./lib/format";
import { useLocalStorage } from "./hooks/useLocalStorage";
import type {
  AudioChunk,
  AudioFormat,
  GenerateEvent,
  Generation,
  HighlightMode,
  HistoryItem,
  SamplePreset,
  SettingsResponse,
  SourceType,
  Voice
} from "./types/api";

const speedOptions = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
const supportedFormats: AudioFormat[] = ["mp3", "wav"];
const defaultText =
  "Welcome to Narrato. Paste a long article, drop in a document, or extract a readable page from a URL. Narrato will chunk the text locally, send it to Kokoro, and start playback as soon as the first audio segment is ready.";

type ToastKind = "success" | "error" | "info";

interface Toast {
  id: number;
  kind: ToastKind;
  message: string;
}

export default function App() {
  const [theme, setTheme] = useLocalStorage<"dark" | "light">("narrato-theme", "dark");
  const [savedVoice, setSavedVoice] = useLocalStorage("narrato-default-voice", "af_heart");
  const [savedSpeed, setSavedSpeed] = useLocalStorage("narrato-default-speed", 1);
  const [savedChunkSize, setSavedChunkSize] = useLocalStorage("narrato-chunk-size", 1200);

  const [settings, setSettings] = useState<SettingsResponse | null>(null);
  const [voices, setVoices] = useState<Voice[]>([]);
  const [samples, setSamples] = useState<SamplePreset[]>([]);
  const [historyItems, setHistoryItems] = useState<HistoryItem[]>([]);
  const [historyQuery, setHistoryQuery] = useState("");

  const [text, setText] = useState(defaultText);
  const [title, setTitle] = useState("");
  const [url, setUrl] = useState("");
  const [sourceType, setSourceType] = useState<SourceType>("text");
  const [sourceUrl, setSourceUrl] = useState<string | null>(null);
  const [originalFilename, setOriginalFilename] = useState<string | null>(null);

  const [voice, setVoice] = useState(savedVoice);
  const [speed, setSpeed] = useState(savedSpeed);
  const [pitch, setPitch] = useState(1);
  const [format, setFormat] = useState<AudioFormat>("mp3");
  const [chunkSize, setChunkSize] = useState(savedChunkSize);
  const [highlightMode, setHighlightMode] = useState<HighlightMode>("sentence");

  const [currentGeneration, setCurrentGeneration] = useState<Generation | null>(null);
  const [currentChunkIndex, setCurrentChunkIndex] = useState(0);
  const [chunkTime, setChunkTime] = useState(0);
  const [isPlaying, setIsPlaying] = useState(false);
  const [isGenerating, setIsGenerating] = useState(false);
  const [extracting, setExtracting] = useState<"file" | "url" | null>(null);
  const [dragging, setDragging] = useState(false);

  const [volume, setVolume] = useLocalStorage("narrato-volume", 0.85);
  const [muted, setMuted] = useLocalStorage("narrato-muted", false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [toasts, setToasts] = useState<Toast[]>([]);

  const textAreaRef = useRef<HTMLTextAreaElement | null>(null);
  const audioRef = useRef<HTMLAudioElement | null>(null);
  const abortRef = useRef<AbortController | null>(null);
  const toastIdRef = useRef(0);
  const currentGenerationRef = useRef<Generation | null>(null);
  const currentChunkIndexRef = useRef(0);
  const isGeneratingRef = useRef(false);
  const chunksRef = useRef<AudioChunk[]>([]);
  const pendingChunkIndexRef = useRef<number | null>(null);
  const playIntentRef = useRef(false);
  const waitingForChunkRef = useRef(false);
  const [waitingForChunk, setWaitingForChunk] = useState(false);

  const characters = text.length;
  const words = useMemo(() => countWords(text), [text]);
  const readyDuration = useMemo(
    () => (currentGeneration?.chunks ?? []).reduce((sum, chunk) => sum + chunk.duration_seconds, 0),
    [currentGeneration]
  );
  const totalDuration = currentGeneration?.duration_seconds || readyDuration;
  const plannedChunkCount = Number(currentGeneration?.settings.planned_chunk_count ?? 0);
  const currentGlobalTime = useMemo(
    () => cumulativeDuration(currentGeneration?.chunks ?? [], currentChunkIndex) + chunkTime,
    [currentGeneration, currentChunkIndex, chunkTime]
  );
  const currentChunk = currentGeneration?.chunks[currentChunkIndex] ?? null;
  const generationProgress = plannedChunkCount
    ? Math.min(100, (currentGeneration?.chunks.length ?? 0) / plannedChunkCount * 100)
    : currentGeneration?.status === "ready"
      ? 100
      : 0;

  useEffect(() => {
    document.documentElement.classList.toggle("dark", theme === "dark");
  }, [theme]);

  useEffect(() => {
    setSavedVoice(voice);
  }, [voice, setSavedVoice]);

  useEffect(() => {
    setSavedSpeed(speed);
  }, [speed, setSavedSpeed]);

  useEffect(() => {
    setSavedChunkSize(chunkSize);
  }, [chunkSize, setSavedChunkSize]);

  useEffect(() => {
    currentGenerationRef.current = currentGeneration;
    chunksRef.current = currentGeneration?.chunks ?? [];
  }, [currentGeneration]);

  useEffect(() => {
    currentChunkIndexRef.current = currentChunkIndex;
  }, [currentChunkIndex]);

  useEffect(() => {
    isGeneratingRef.current = isGenerating;
  }, [isGenerating]);

  useEffect(() => {
    waitingForChunkRef.current = waitingForChunk;
  }, [waitingForChunk]);

  useEffect(() => {
    audioRef.current = new Audio();
    const audio = audioRef.current;
    audio.preload = "auto";

    const onTimeUpdate = () => setChunkTime(audio.currentTime);
    const onEnded = () => {
      const generation = currentGenerationRef.current;
      const index = currentChunkIndexRef.current;
      const chunks = chunksRef.current;
      const nextIndex = index + 1;

      if (chunks[nextIndex]) {
        playChunkAt(nextIndex);
        return;
      }

      if (generation?.status === "generating" || isGeneratingRef.current) {
        playIntentRef.current = true;
        pendingChunkIndexRef.current = nextIndex;
        waitingForChunkRef.current = true;
        setWaitingForChunk(true);
        setIsPlaying(true);
        return;
      }

      playIntentRef.current = false;
      pendingChunkIndexRef.current = null;
      waitingForChunkRef.current = false;
      setWaitingForChunk(false);
      setIsPlaying(false);
    };

    audio.addEventListener("timeupdate", onTimeUpdate);
    audio.addEventListener("ended", onEnded);
    return () => {
      audio.pause();
      audio.removeEventListener("timeupdate", onTimeUpdate);
      audio.removeEventListener("ended", onEnded);
    };
  }, []);

  useEffect(() => {
    const interval = window.setInterval(() => {
      const audio = audioRef.current;
      const generation = currentGenerationRef.current;
      const chunks = chunksRef.current;
      const currentIndex = currentChunkIndexRef.current;
      const pendingIndex = pendingChunkIndexRef.current;

      if (!audio || !playIntentRef.current) {
        return;
      }

      if (pendingIndex !== null) {
        if (chunks[pendingIndex]) {
          playChunkAt(pendingIndex);
        }
        return;
      }

      if (audio.ended && chunks[currentIndex + 1]) {
        playChunkAt(currentIndex + 1);
        return;
      }

      if (audio.ended && (generation?.status === "generating" || isGeneratingRef.current)) {
        pendingChunkIndexRef.current = currentIndex + 1;
        waitingForChunkRef.current = true;
        setWaitingForChunk(true);
        setIsPlaying(true);
        return;
      }

      if (audio.paused && !audio.ended && chunks[currentIndex] && !waitingForChunkRef.current) {
        void audio.play().catch((error) => {
          if (isAbortError(error)) {
            return;
          }
          playIntentRef.current = false;
          setIsPlaying(false);
        });
      }
    }, 500);

    return () => window.clearInterval(interval);
  }, []);

  useEffect(() => {
    const audio = audioRef.current;
    if (!audio) {
      return;
    }
    audio.volume = muted ? 0 : volume;
    audio.muted = muted;
  }, [volume, muted]);

  useEffect(() => {
    const audio = audioRef.current;
    if (!audio || !currentChunk) {
      return;
    }
    const nextSource = absoluteUrl(currentChunk.audio_url);
    if (audio.src !== nextSource) {
      audio.src = nextSource;
      audio.currentTime = 0;
      setChunkTime(0);
      audio.load();
    }
    if (isPlaying) {
      void audio.play().catch((error) => {
        if (isAbortError(error)) {
          return;
        }
        setIsPlaying(false);
        setWaitingForChunk(false);
        pushToast("info", "Audio is ready. Press Play to begin.");
      });
    }
  }, [currentChunk, isPlaying]);

  useEffect(() => {
    const chunks = currentGeneration?.chunks ?? [];
    const pendingIndex = pendingChunkIndexRef.current;
    if (waitingForChunk && isPlaying && pendingIndex !== null && chunks[pendingIndex]) {
      playChunkAt(pendingIndex);
    } else if (waitingForChunk && currentGeneration?.status === "ready" && pendingIndex !== null && !chunks[pendingIndex]) {
      playIntentRef.current = false;
      pendingChunkIndexRef.current = null;
      waitingForChunkRef.current = false;
      setWaitingForChunk(false);
      setIsPlaying(false);
    }
  }, [currentGeneration?.chunks.length, currentGeneration?.status, isPlaying, waitingForChunk]);

  useEffect(() => {
    void bootstrap();
    void refreshHistory();

    const sharedId = window.location.pathname.match(/^\/g\/([^/]+)/)?.[1];
    if (sharedId) {
      void loadGeneration(sharedId);
    }
  }, []);

  useEffect(() => {
    const timeout = window.setTimeout(() => {
      void refreshHistory(historyQuery);
    }, 180);
    return () => window.clearTimeout(timeout);
  }, [historyQuery]);

  useEffect(() => {
    resizeTextArea();
  }, [text]);

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      const isTyping =
        target?.tagName === "TEXTAREA" || target?.tagName === "INPUT" || target?.tagName === "SELECT";
      if (isTyping) {
        return;
      }

      if (event.code === "Space") {
        event.preventDefault();
        togglePlay();
      } else if (event.key === "ArrowRight") {
        seekBy(10);
      } else if (event.key === "ArrowLeft") {
        seekBy(-10);
      } else if (event.key === "ArrowUp") {
        event.preventDefault();
        setVolume(Math.min(1, Number((volume + 0.05).toFixed(2))));
      } else if (event.key === "ArrowDown") {
        event.preventDefault();
        setVolume(Math.max(0, Number((volume - 0.05).toFixed(2))));
      } else if (event.key === "+" || event.key === "=") {
        setSpeed(nextSpeed(speed, 1));
      } else if (event.key === "-") {
        setSpeed(nextSpeed(speed, -1));
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [speed, volume, currentGeneration, currentChunkIndex, chunkTime, isPlaying]);

  async function bootstrap() {
    try {
      const [settingsResponse, voicesResponse, samplesResponse] = await Promise.all([
        getSettings(),
        getVoices(),
        getSamples()
      ]);
      setSettings(settingsResponse);
      setVoices(voicesResponse.voices);
      if (!savedVoice || savedVoice === "af_heart") {
        const defaultVoice = voicesResponse.default_voice || settingsResponse.default_voice;
        setVoice(defaultVoice);
        setSavedVoice(defaultVoice);
      }
      if (!savedChunkSize) {
        setChunkSize(settingsResponse.default_chunk_chars);
      }
      setSamples(samplesResponse.samples);
    } catch (error) {
      pushToast("error", error instanceof Error ? error.message : "Could not load Narrato settings.");
    }
  }

  async function refreshHistory(query = historyQuery) {
    try {
      const response = await getHistory(query);
      setHistoryItems(response.items);
    } catch (error) {
      pushToast("error", error instanceof Error ? error.message : "Could not load history.");
    }
  }

  async function loadGeneration(id: string) {
    try {
      const generation = await getGeneration(id);
      setCurrentGeneration(generation);
      currentGenerationRef.current = generation;
      chunksRef.current = generation.chunks;
      setCurrentChunkIndex(0);
      currentChunkIndexRef.current = 0;
      setChunkTime(0);
      setWaitingForChunk(false);
      waitingForChunkRef.current = false;
      pendingChunkIndexRef.current = null;
      playIntentRef.current = false;
      setText(generation.text);
      setTitle(generation.title);
      setVoice(generation.voice);
      setSpeed(generation.speed);
      setFormat(generation.response_format);
      setSourceType("history");
      setSourceUrl(generation.source_url ?? null);
      setOriginalFilename(generation.original_filename ?? null);
      setIsPlaying(false);
      pushToast("success", "Loaded from history.");
    } catch (error) {
      pushToast("error", error instanceof Error ? error.message : "Could not load generation.");
    }
  }

  async function handleGenerate() {
    if (!text.trim()) {
      pushToast("error", "Add text before generating audio.");
      return;
    }

    abortRef.current?.abort();
    const controller = new AbortController();
    abortRef.current = controller;
    setIsGenerating(true);
    setCurrentGeneration(null);
    currentGenerationRef.current = null;
    chunksRef.current = [];
    setCurrentChunkIndex(0);
    currentChunkIndexRef.current = 0;
    setChunkTime(0);
    setIsPlaying(false);
    setWaitingForChunk(false);
    waitingForChunkRef.current = false;
    pendingChunkIndexRef.current = null;
    playIntentRef.current = true;
    pushToast("info", "Generating audio. Playback will begin when the first chunk is ready.");

    try {
      await generateSpeech(
        {
          text,
          voice,
          speed,
          pitch: settings?.pitch_supported ? pitch : null,
          response_format: format,
          chunk_size: chunkSize,
          source_type: sourceType,
          source_url: sourceUrl,
          original_filename: originalFilename,
          title: title || titleFromText(text),
          highlight_mode: highlightMode
        },
        handleGenerateEvent,
        controller.signal
      );
    } catch (error) {
      if (controller.signal.aborted) {
        pushToast("info", "Generation stopped.");
      } else {
        pushToast("error", error instanceof Error ? error.message : "Generation failed.");
      }
    } finally {
      setIsGenerating(false);
      abortRef.current = null;
      void refreshHistory();
    }
  }

  function handleGenerateEvent(event: GenerateEvent) {
    if (event.event === "generation_created") {
      setCurrentGeneration(event.generation);
      currentGenerationRef.current = event.generation;
      chunksRef.current = event.generation.chunks;
      setCurrentChunkIndex(0);
      currentChunkIndexRef.current = 0;
      setChunkTime(0);
      pendingChunkIndexRef.current = null;
      return;
    }

    if (event.event === "chunk_ready") {
      const previous = currentGenerationRef.current;
      if (!previous || previous.id !== event.chunk.generation_id) {
        return;
      }

      const chunks = upsertChunk(previous.chunks, event.chunk);
      const nextGeneration = {
        ...previous,
        chunks,
        chunk_count: chunks.length,
        duration_seconds: chunks.reduce((sum, chunk) => sum + chunk.duration_seconds, 0),
        updated_at: new Date().toISOString()
      };
      currentGenerationRef.current = nextGeneration;
      chunksRef.current = chunks;
      setCurrentGeneration(nextGeneration);

      const shouldStartFirstChunk = event.chunk.chunk_index === 0 && playIntentRef.current;
      const shouldResumePendingChunk =
        pendingChunkIndexRef.current === event.chunk.chunk_index && playIntentRef.current;

      if (shouldStartFirstChunk || shouldResumePendingChunk) {
        playChunkAt(event.chunk.chunk_index);
      }

      if (event.chunk.chunk_index === 0) {
        pushToast("success", "First audio chunk is ready.");
      }
      return;
    }

    if (event.event === "generation_ready") {
      if (event.generation) {
        setCurrentGeneration(event.generation);
        currentGenerationRef.current = event.generation;
        chunksRef.current = event.generation.chunks;
        const pendingIndex = pendingChunkIndexRef.current;
        if (pendingIndex !== null && playIntentRef.current && event.generation.chunks[pendingIndex]) {
          playChunkAt(pendingIndex);
        }
      }
      setIsGenerating(false);
      pushToast("success", "Generation saved to history.");
      void refreshHistory();
      return;
    }

    if (event.event === "error") {
      setIsGenerating(false);
      pushToast("error", event.message);
    }
  }

  async function handleFile(file: File) {
    setExtracting("file");
    try {
      const extracted = await extractUpload(file);
      setText(extracted.text);
      setTitle(extracted.title ?? file.name.replace(/\.[^.]+$/, ""));
      setSourceType("upload");
      setSourceUrl(null);
      setOriginalFilename(file.name);
      pushToast("success", `Extracted ${formatNumber(extracted.word_count)} words from ${file.name}.`);
    } catch (error) {
      pushToast("error", error instanceof Error ? error.message : "Could not extract file.");
    } finally {
      setExtracting(null);
      setDragging(false);
    }
  }

  async function handleUrlExtract() {
    if (!url.trim()) {
      pushToast("error", "Paste a URL first.");
      return;
    }
    setExtracting("url");
    try {
      const extracted = await extractUrl(url.trim());
      setText(extracted.text);
      setTitle(extracted.title ?? titleFromText(extracted.text));
      setSourceType("url");
      setSourceUrl(url.trim());
      setOriginalFilename(null);
      pushToast("success", `Extracted ${formatNumber(extracted.word_count)} words from the page.`);
    } catch (error) {
      pushToast("error", error instanceof Error ? error.message : "Could not extract URL.");
    } finally {
      setExtracting(null);
    }
  }

  function applySample(sample: SamplePreset) {
    setText(sample.text);
    setTitle(sample.title);
    setSourceType("preset");
    setSourceUrl(null);
    setOriginalFilename(null);
    pushToast("success", sample.label);
  }

  function togglePlay() {
    const audio = audioRef.current;
    if (!audio || !currentChunk) {
      pushToast("info", "Generate or load audio first.");
      return;
    }
    if (isPlaying) {
      audio.pause();
      setIsPlaying(false);
      setWaitingForChunk(false);
      waitingForChunkRef.current = false;
      playIntentRef.current = false;
      pendingChunkIndexRef.current = null;
      return;
    }
    const nextChunkIndex = audio.ended && chunksRef.current[currentChunkIndex + 1] ? currentChunkIndex + 1 : currentChunkIndex;
    playChunkAt(nextChunkIndex, nextChunkIndex === currentChunkIndex ? chunkTime : 0);
  }

  function stopPlayback() {
    const audio = audioRef.current;
    audio?.pause();
    if (audio) {
      audio.currentTime = 0;
    }
    setCurrentChunkIndex(0);
    currentChunkIndexRef.current = 0;
    setChunkTime(0);
    setIsPlaying(false);
    setWaitingForChunk(false);
    waitingForChunkRef.current = false;
    playIntentRef.current = false;
    pendingChunkIndexRef.current = null;
  }

  function seekBy(deltaSeconds: number) {
    seekTo(Math.max(0, Math.min(totalDuration, currentGlobalTime + deltaSeconds)));
  }

  function seekTo(globalSeconds: number) {
    const chunks = currentGeneration?.chunks ?? [];
    if (!chunks.length) {
      return;
    }
    const { index, offset } = locateChunk(chunks, globalSeconds);
    setCurrentChunkIndex(index);
    currentChunkIndexRef.current = index;
    setWaitingForChunk(false);
    waitingForChunkRef.current = false;
    pendingChunkIndexRef.current = null;
    const audio = audioRef.current;
    if (audio) {
      audio.currentTime = offset;
    }
    setChunkTime(offset);
  }

  function playChunkAt(index: number, offset = 0) {
    const audio = audioRef.current;
    const chunk = chunksRef.current[index];
    playIntentRef.current = true;

    if (!audio || !chunk) {
      pendingChunkIndexRef.current = index;
      waitingForChunkRef.current = true;
      setWaitingForChunk(true);
      setIsPlaying(true);
      return;
    }

    pendingChunkIndexRef.current = null;
    waitingForChunkRef.current = false;
    currentChunkIndexRef.current = index;
    setCurrentChunkIndex(index);
    setWaitingForChunk(false);
    setIsPlaying(true);

    const nextSource = absoluteUrl(chunk.audio_url);
    if (audio.src !== nextSource) {
      audio.src = nextSource;
      audio.load();
    }

    const applyOffset = () => {
      try {
        audio.currentTime = Math.max(0, Math.min(offset, chunk.duration_seconds || offset));
      } catch {
        audio.currentTime = 0;
      }
      setChunkTime(audio.currentTime);
    };

    if (audio.readyState >= HTMLMediaElement.HAVE_METADATA) {
      applyOffset();
    } else {
      audio.addEventListener("loadedmetadata", applyOffset, { once: true });
    }

    void audio.play().catch((error) => {
      if (isAbortError(error)) {
        return;
      }
      playIntentRef.current = false;
      pendingChunkIndexRef.current = null;
      waitingForChunkRef.current = false;
      setIsPlaying(false);
      setWaitingForChunk(false);
      pushToast("info", "Playback is ready. Press Play to continue.");
    });
  }

  function pushToast(kind: ToastKind, message: string) {
    const id = ++toastIdRef.current;
    setToasts((items) => [...items, { id, kind, message }]);
    window.setTimeout(() => {
      setToasts((items) => items.filter((item) => item.id !== id));
    }, kind === "error" ? 6500 : 3800);
  }

  function resizeTextArea() {
    const textarea = textAreaRef.current;
    if (!textarea) {
      return;
    }
    textarea.style.height = "auto";
    textarea.style.height = `${Math.min(Math.max(textarea.scrollHeight, 360), 1400)}px`;
  }

  function copyShareUrl() {
    if (!currentGeneration) {
      pushToast("info", "Generate audio before copying a local URL.");
      return;
    }
    const share = absoluteUrl(currentGeneration.share_url);
    void navigator.clipboard.writeText(share).then(
      () => pushToast("success", "Local share URL copied."),
      () => pushToast("error", "Clipboard access was blocked.")
    );
  }

  async function removeHistoryItem(id: string) {
    try {
      await deleteGeneration(id);
      if (currentGeneration?.id === id) {
        stopPlayback();
        setCurrentGeneration(null);
      }
      await refreshHistory();
      pushToast("success", "History item deleted.");
    } catch (error) {
      pushToast("error", error instanceof Error ? error.message : "Could not delete history item.");
    }
  }

  async function removeAllHistory() {
    try {
      await clearHistory();
      stopPlayback();
      setCurrentGeneration(null);
      await refreshHistory();
      pushToast("success", "History cleared.");
    } catch (error) {
      pushToast("error", error instanceof Error ? error.message : "Could not clear history.");
    }
  }

  return (
    <main className="min-h-screen bg-paper text-[#0d1512] transition-colors dark:bg-ink dark:text-white">
      <div className="flex min-h-screen flex-col lg:grid lg:grid-cols-[320px_1fr]">
        <aside className="border-b border-black/10 bg-white/80 p-4 backdrop-blur dark:border-white/10 dark:bg-[#101513]/85 lg:h-screen lg:border-b-0 lg:border-r">
          <div className="flex items-center justify-between gap-3">
            <button className="brand-mark" aria-label="Narrato home" onClick={() => window.history.pushState({}, "", "/")}>
              <span className="brand-bars" aria-hidden="true">
                <i />
                <i />
                <i />
              </span>
              <span>
                <strong>Narrato</strong>
                <small>Local voice studio</small>
              </span>
            </button>
            <button
              className="rounded-lg border border-black/10 px-3 py-2 text-sm dark:border-white/10"
              onClick={() => setTheme(theme === "dark" ? "light" : "dark")}
            >
              {theme === "dark" ? "Light" : "Dark"}
            </button>
          </div>

          <div className="mt-5">
            <label className="label" htmlFor="history-search">
              History
            </label>
            <input
              id="history-search"
              className="input"
              placeholder="Search saved audio"
              value={historyQuery}
              onChange={(event) => setHistoryQuery(event.target.value)}
            />
          </div>

          <div className="mt-4 max-h-[42vh] space-y-2 overflow-y-auto pr-1 lg:max-h-[calc(100vh-220px)]">
            {historyItems.length === 0 ? (
              <div className="rounded-lg border border-dashed border-black/15 p-4 text-sm text-black/60 dark:border-white/15 dark:text-white/60">
                Saved generations will appear here.
              </div>
            ) : (
              historyItems.map((item) => (
                <article
                  key={item.id}
                  className={`history-row ${currentGeneration?.id === item.id ? "history-row-active" : ""}`}
                >
                  <button className="min-w-0 flex-1 text-left" onClick={() => void loadGeneration(item.id)}>
                    <span className="block truncate font-medium">{item.title}</span>
                    <span className="mt-1 block text-xs text-black/55 dark:text-white/55">
                      {formatDate(item.created_at)} · {formatDuration(item.duration_seconds)} · {item.voice}
                    </span>
                  </button>
                  <button
                    className="rounded-lg px-2 py-1 text-xs text-rose hover:bg-rose/10"
                    onClick={() => void removeHistoryItem(item.id)}
                  >
                    Delete
                  </button>
                </article>
              ))
            )}
          </div>

          <button
            className="mt-4 w-full rounded-lg border border-black/10 px-3 py-2 text-sm text-black/65 hover:bg-black/5 dark:border-white/10 dark:text-white/65 dark:hover:bg-white/5"
            onClick={() => void removeAllHistory()}
            disabled={!historyItems.length}
          >
            Clear All
          </button>
        </aside>

        <section className="min-w-0 p-4 sm:p-6 lg:h-screen lg:overflow-y-auto lg:p-8">
          <header className="flex flex-col gap-5 xl:flex-row xl:items-end xl:justify-between">
            <div>
              <p className="text-sm font-semibold uppercase text-fern">Text to speech</p>
              <h1 className="mt-2 max-w-3xl text-3xl font-semibold sm:text-4xl">Turn long reads into local audio.</h1>
              <p className="mt-3 max-w-2xl text-sm leading-6 text-black/65 dark:text-white/65">
                Paste, drop, extract, generate, and replay without sending text to a hosted TTS API.
              </p>
            </div>
            <div className="flex flex-wrap gap-2">
              <button className="button-secondary" onClick={() => setSettingsOpen((open) => !open)}>
                Settings
              </button>
              <button className="button-primary" onClick={() => void handleGenerate()} disabled={isGenerating}>
                {isGenerating ? "Generating" : "Generate Audio"}
              </button>
              {isGenerating && (
                <button className="button-secondary" onClick={() => abortRef.current?.abort()}>
                  Stop Job
                </button>
              )}
            </div>
          </header>

          <div className="mt-6 grid gap-4 xl:grid-cols-[minmax(0,1fr)_360px]">
            <section className="panel p-4 sm:p-5">
              <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-4">
                <label className="field">
                  <span className="label">Voice</span>
                  <select className="input" value={voice} onChange={(event) => setVoice(event.target.value)}>
                    {voices.length === 0 ? <option value={voice}>{voice}</option> : null}
                    {voices.map((item) => (
                      <option key={item.id} value={item.id}>
                        {item.name}
                      </option>
                    ))}
                  </select>
                </label>
                <label className="field">
                  <span className="label">Speed</span>
                  <select
                    className="input"
                    value={speed}
                    onChange={(event) => setSpeed(Number(event.target.value))}
                  >
                    {speedOptions.map((option) => (
                      <option key={option} value={option}>
                        {option.toFixed(2)}x
                      </option>
                    ))}
                  </select>
                </label>
                <label className="field">
                  <span className="label">Format</span>
                  <select className="input" value={format} onChange={(event) => setFormat(event.target.value as AudioFormat)}>
                    {supportedFormats.map((item) => (
                      <option key={item} value={item}>
                        {item.toUpperCase()}
                      </option>
                    ))}
                  </select>
                </label>
                <label className="field">
                  <span className="label">Highlight</span>
                  <select
                    className="input"
                    value={highlightMode}
                    onChange={(event) => setHighlightMode(event.target.value as HighlightMode)}
                  >
                    <option value="sentence">Sentence</option>
                    <option value="word">Word</option>
                  </select>
                </label>
              </div>

              <div className="mt-4 grid gap-4 lg:grid-cols-[minmax(0,1fr)_240px]">
                <label className="field">
                  <span className="label">Title</span>
                  <input
                    className="input"
                    value={title}
                    placeholder="Auto-derived from the first line"
                    onChange={(event) => setTitle(event.target.value)}
                  />
                </label>
                <div className="rounded-lg border border-black/10 px-4 py-3 text-sm dark:border-white/10">
                  <span className="block text-black/55 dark:text-white/55">Count</span>
                  <strong>{formatNumber(characters)}</strong> chars · <strong>{formatNumber(words)}</strong> words
                </div>
              </div>

              <textarea
                ref={textAreaRef}
                className="text-area mt-4"
                value={text}
                spellCheck={false}
                onChange={(event) => {
                  setText(event.target.value);
                  setSourceType("text");
                  setSourceUrl(null);
                  setOriginalFilename(null);
                }}
                placeholder="Paste text here..."
              />
            </section>

            <section className="space-y-4">
              <div
                className={`drop-zone ${dragging ? "drop-zone-active" : ""}`}
                onDragOver={(event) => {
                  event.preventDefault();
                  setDragging(true);
                }}
                onDragLeave={() => setDragging(false)}
                onDrop={(event) => {
                  event.preventDefault();
                  const file = event.dataTransfer.files.item(0);
                  if (file) {
                    void handleFile(file);
                  }
                }}
              >
                <p className="font-medium">{extracting === "file" ? "Reading file" : "Drop a document"}</p>
                <p className="mt-1 text-sm text-black/60 dark:text-white/60">TXT, MD, PDF, DOCX, or HTML</p>
                <label className="mt-3 inline-flex cursor-pointer rounded-lg bg-black px-3 py-2 text-sm font-semibold text-white dark:bg-white dark:text-black">
                  Choose File
                  <input
                    className="sr-only"
                    type="file"
                    accept=".txt,.md,.pdf,.docx,.html,.htm"
                    onChange={(event) => {
                      const file = event.target.files?.item(0);
                      if (file) {
                        void handleFile(file);
                      }
                    }}
                  />
                </label>
              </div>

              <div className="panel p-4">
                <label className="label" htmlFor="url">
                  URL extraction
                </label>
                <div className="mt-2 flex gap-2">
                  <input
                    id="url"
                    className="input"
                    placeholder="https://example.com/article"
                    value={url}
                    onChange={(event) => setUrl(event.target.value)}
                  />
                  <button className="button-secondary" onClick={() => void handleUrlExtract()} disabled={extracting === "url"}>
                    {extracting === "url" ? "Reading" : "Extract"}
                  </button>
                </div>
              </div>

              <div className="panel p-4">
                <span className="label">Samples</span>
                <div className="mt-3 space-y-2">
                  {samples.length === 0
                    ? [0, 1, 2].map((item) => <div key={item} className="skeleton h-11" />)
                    : samples.map((sample) => (
                        <button key={sample.id} className="sample-button" onClick={() => applySample(sample)}>
                          {sample.label}
                        </button>
                      ))}
                </div>
              </div>

              {settingsOpen && (
                <div className="panel p-4">
                  <div className="flex items-center justify-between gap-3">
                    <span className="label">Defaults</span>
                    <button className="text-sm text-black/60 dark:text-white/60" onClick={() => setSettingsOpen(false)}>
                      Close
                    </button>
                  </div>
                  <label className="field mt-3">
                    <span className="label">Chunk size</span>
                    <input
                      className="input"
                      type="number"
                      min={300}
                      max={settings?.max_chunk_chars ?? 5000}
                      step={100}
                      value={chunkSize}
                      onChange={(event) => setChunkSize(Number(event.target.value))}
                    />
                  </label>
                  {settings?.pitch_supported ? (
                    <label className="field mt-3">
                      <span className="label">Pitch</span>
                      <input
                        className="range"
                        type="range"
                        min={0.5}
                        max={2}
                        step={0.05}
                        value={pitch}
                        onChange={(event) => setPitch(Number(event.target.value))}
                      />
                      <span className="text-sm text-black/60 dark:text-white/60">{pitch.toFixed(2)}x</span>
                    </label>
                  ) : (
                    <p className="mt-3 text-sm text-black/60 dark:text-white/60">
                      Pitch control will appear here when the TTS backend reports support for it.
                    </p>
                  )}
                </div>
              )}
            </section>
          </div>

          <section className="player mt-5">
            <div className="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
              <div className="min-w-0">
                <p className="truncate font-semibold">{currentGeneration?.title ?? "No audio loaded"}</p>
                <p className="mt-1 text-sm text-black/60 dark:text-white/60">
                  {currentGeneration
                    ? `${currentGeneration.voice} · ${currentGeneration.chunks.length} chunks ready · ${
                        waitingForChunk ? "waiting for next chunk" : currentGeneration.status
                      }`
                    : "Generate audio or choose a history item."}
                </p>
              </div>
              <div className="flex flex-wrap items-center gap-2">
                <button className="control-button" onClick={() => seekBy(-10)} disabled={!currentGeneration}>
                  -10s
                </button>
                <button className="control-button" onClick={togglePlay} disabled={!currentChunk}>
                  {isPlaying ? "Pause" : "Play"}
                </button>
                <button className="control-button" onClick={stopPlayback} disabled={!currentGeneration}>
                  Stop
                </button>
                <button className="control-button" onClick={() => seekBy(10)} disabled={!currentGeneration}>
                  +10s
                </button>
              </div>
            </div>

            <div className="mt-4 grid gap-3 lg:grid-cols-[90px_minmax(0,1fr)_90px] lg:items-center">
              <span className="text-sm text-black/60 dark:text-white/60">{formatDuration(currentGlobalTime)}</span>
              <input
                className="range"
                type="range"
                min={0}
                max={Math.max(totalDuration, 0.01)}
                step={0.1}
                value={Math.min(currentGlobalTime, Math.max(totalDuration, 0.01))}
                onChange={(event) => seekTo(Number(event.target.value))}
                disabled={!currentGeneration}
              />
              <span className="text-sm text-black/60 dark:text-white/60 lg:text-right">{formatDuration(totalDuration)}</span>
            </div>

            {isGenerating && (
              <div className="mt-3 h-2 overflow-hidden rounded-lg bg-black/10 dark:bg-white/10">
                <div className="h-full rounded-lg bg-fern transition-all" style={{ width: `${generationProgress || 8}%` }} />
              </div>
            )}

            <div className="mt-4 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex items-center gap-3">
                <button className="control-button" onClick={() => setMuted(!muted)}>
                  {muted ? "Unmute" : "Mute"}
                </button>
                <input
                  className="range w-40"
                  type="range"
                  min={0}
                  max={1}
                  step={0.01}
                  value={volume}
                  onChange={(event) => setVolume(Number(event.target.value))}
                />
              </div>
              <div className="flex flex-wrap gap-2">
                <a
                  className={`button-secondary ${!currentGeneration ? "pointer-events-none opacity-45" : ""}`}
                  href={currentGeneration?.download_urls.mp3 ?? "#"}
                >
                  MP3
                </a>
                <a
                  className={`button-secondary ${!currentGeneration ? "pointer-events-none opacity-45" : ""}`}
                  href={currentGeneration?.download_urls.wav ?? "#"}
                >
                  WAV
                </a>
                <button className="button-secondary" onClick={copyShareUrl} disabled={!currentGeneration}>
                  Copy Local URL
                </button>
              </div>
            </div>
          </section>

          <section className="mt-5 grid gap-4 xl:grid-cols-[minmax(0,1fr)_320px]">
            <div className="panel p-4 sm:p-5">
              <div className="flex items-center justify-between gap-3">
                <h2 className="text-lg font-semibold">Now Reading</h2>
                <span className="text-sm text-black/55 dark:text-white/55">
                  {currentChunk ? `Chunk ${currentChunk.chunk_index + 1}` : "Waiting"}
                </span>
              </div>
              <HighlightText chunk={currentChunk} time={chunkTime} mode={highlightMode} />
            </div>
            <div className="panel p-4">
              <h2 className="text-lg font-semibold">Shortcuts</h2>
              <dl className="mt-3 grid grid-cols-[80px_1fr] gap-2 text-sm text-black/65 dark:text-white/65">
                <dt>Space</dt>
                <dd>Play or pause</dd>
                <dt>Left</dt>
                <dd>Back ten seconds</dd>
                <dt>Right</dt>
                <dd>Forward ten seconds</dd>
                <dt>Up/Down</dt>
                <dd>Volume</dd>
                <dt>+ / -</dt>
                <dd>Speed for new audio</dd>
              </dl>
            </div>
          </section>
        </section>
      </div>

      <div className="fixed bottom-4 right-4 z-50 flex w-[min(380px,calc(100vw-32px))] flex-col gap-2">
        {toasts.map((toast) => (
          <div key={toast.id} className={`toast toast-${toast.kind}`}>
            {toast.message}
          </div>
        ))}
      </div>
    </main>
  );
}

function HighlightText({ chunk, time, mode }: { chunk: AudioChunk | null; time: number; mode: HighlightMode }) {
  if (!chunk) {
    return (
      <div className="mt-4 rounded-lg border border-dashed border-black/15 p-6 text-sm text-black/60 dark:border-white/15 dark:text-white/60">
        Audio cues will appear here while playback runs.
      </div>
    );
  }

  const cues = chunk.cues[mode] ?? [];
  const activeCue = cues.find((cue) => time >= cue.start && time <= cue.end) ?? null;
  const segments = segmentChunk(chunk, cues, activeCue?.character_start ?? null, activeCue?.character_end ?? null);

  return (
    <div className="reading-pane mt-4">
      {segments.map((segment, index) => (
        <span key={`${segment.text}-${index}`} className={segment.active ? "karaoke-active" : undefined}>
          {segment.text}
        </span>
      ))}
    </div>
  );
}

function segmentChunk(
  chunk: AudioChunk,
  cues: AudioChunk["cues"][HighlightMode],
  activeStart: number | null,
  activeEnd: number | null
): Array<{ text: string; active: boolean }> {
  if (activeStart === null || activeEnd === null || cues.length === 0) {
    return [{ text: chunk.text, active: false }];
  }

  const relativeStart = Math.max(0, activeStart - chunk.character_start);
  const relativeEnd = Math.min(chunk.text.length, activeEnd - chunk.character_start);
  return [
    { text: chunk.text.slice(0, relativeStart), active: false },
    { text: chunk.text.slice(relativeStart, relativeEnd), active: true },
    { text: chunk.text.slice(relativeEnd), active: false }
  ].filter((segment) => segment.text.length > 0);
}

function upsertChunk(chunks: AudioChunk[], chunk: AudioChunk): AudioChunk[] {
  const next = chunks.filter((item) => item.id !== chunk.id && item.chunk_index !== chunk.chunk_index);
  next.push(chunk);
  return next.sort((a, b) => a.chunk_index - b.chunk_index);
}

function cumulativeDuration(chunks: AudioChunk[], beforeIndex: number): number {
  return chunks.slice(0, beforeIndex).reduce((sum, chunk) => sum + chunk.duration_seconds, 0);
}

function locateChunk(chunks: AudioChunk[], seconds: number): { index: number; offset: number } {
  let elapsed = 0;
  for (let index = 0; index < chunks.length; index += 1) {
    const chunk = chunks[index];
    const end = elapsed + chunk.duration_seconds;
    if (seconds <= end || index === chunks.length - 1) {
      return { index, offset: Math.max(0, Math.min(chunk.duration_seconds, seconds - elapsed)) };
    }
    elapsed = end;
  }
  return { index: 0, offset: 0 };
}

function nextSpeed(current: number, direction: 1 | -1): number {
  const index = speedOptions.findIndex((item) => item === current);
  const safeIndex = index === -1 ? 2 : index;
  return speedOptions[Math.max(0, Math.min(speedOptions.length - 1, safeIndex + direction))];
}

function isAbortError(error: unknown): boolean {
  return error instanceof DOMException && error.name === "AbortError";
}
