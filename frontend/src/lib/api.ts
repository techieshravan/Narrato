import type {
  ExtractedContent,
  GenerateEvent,
  GenerateSpeechPayload,
  Generation,
  HistoryListResponse,
  SamplePreset,
  SettingsResponse,
  Voice
} from "../types/api";

async function jsonRequest<T>(url: string, init?: RequestInit): Promise<T> {
  const response = await fetch(url, {
    ...init,
    headers: {
      ...(init?.body instanceof FormData ? {} : { "Content-Type": "application/json" }),
      ...init?.headers
    }
  });
  if (!response.ok) {
    throw new Error(await errorMessage(response));
  }
  return response.json() as Promise<T>;
}

export async function getSettings(): Promise<SettingsResponse> {
  return jsonRequest<SettingsResponse>("/api/settings");
}

export async function getVoices(): Promise<{ voices: Voice[]; default_voice: string }> {
  return jsonRequest<{ voices: Voice[]; default_voice: string }>("/api/voices");
}

export async function getSamples(): Promise<{ samples: SamplePreset[] }> {
  return jsonRequest<{ samples: SamplePreset[] }>("/api/samples");
}

export async function getHistory(query = ""): Promise<HistoryListResponse> {
  const params = new URLSearchParams();
  if (query.trim()) {
    params.set("query", query.trim());
  }
  params.set("limit", "100");
  return jsonRequest<HistoryListResponse>(`/api/history?${params.toString()}`);
}

export async function getGeneration(id: string): Promise<Generation> {
  return jsonRequest<Generation>(`/api/generations/${id}/manifest`);
}

export async function deleteGeneration(id: string): Promise<void> {
  await jsonRequest(`/api/history/${id}`, { method: "DELETE" });
}

export async function clearHistory(): Promise<void> {
  await jsonRequest("/api/history", { method: "DELETE" });
}

export async function extractUpload(file: File): Promise<ExtractedContent> {
  const formData = new FormData();
  formData.append("file", file);
  return jsonRequest<ExtractedContent>("/api/content/upload", {
    method: "POST",
    body: formData
  });
}

export async function extractUrl(url: string): Promise<ExtractedContent> {
  return jsonRequest<ExtractedContent>("/api/content/url", {
    method: "POST",
    body: JSON.stringify({ url })
  });
}

export async function generateSpeech(
  payload: GenerateSpeechPayload,
  onEvent: (event: GenerateEvent) => void,
  signal?: AbortSignal
): Promise<void> {
  const response = await fetch("/api/audio/generate", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
    signal
  });

  if (!response.ok || !response.body) {
    throw new Error(await errorMessage(response));
  }

  const reader = response.body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";

  while (true) {
    const { done, value } = await reader.read();
    if (done) {
      break;
    }
    buffer += decoder.decode(value, { stream: true });
    const lines = buffer.split("\n");
    buffer = lines.pop() ?? "";
    for (const line of lines) {
      const trimmed = line.trim();
      if (!trimmed) {
        continue;
      }
      onEvent(JSON.parse(trimmed) as GenerateEvent);
    }
  }

  const last = buffer.trim();
  if (last) {
    onEvent(JSON.parse(last) as GenerateEvent);
  }
}

async function errorMessage(response: Response): Promise<string> {
  try {
    const payload = (await response.json()) as { detail?: unknown; message?: unknown };
    const detail = payload.detail ?? payload.message;
    if (typeof detail === "string") {
      return detail;
    }
    if (Array.isArray(detail)) {
      return detail.map((item) => item.msg ?? JSON.stringify(item)).join(", ");
    }
  } catch {
    // Fall back to status text below.
  }
  return response.statusText || `Request failed with ${response.status}`;
}
