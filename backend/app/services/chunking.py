from __future__ import annotations

import re
from dataclasses import dataclass

from app.models.schemas import Cue

WORD_RE = re.compile(r"\b[\w']+\b", re.UNICODE)
SENTENCE_ENDINGS = {".", "!", "?"}
CLOSING_PUNCTUATION = {"\"", "'", ")", "]", "}", "”", "’"}


@dataclass(frozen=True)
class TextSpan:
    text: str
    start: int
    end: int


@dataclass(frozen=True)
class ChunkPlan:
    index: int
    text: str
    character_start: int
    character_end: int
    sentences: list[TextSpan]


def count_words(text: str) -> int:
    return len(WORD_RE.findall(text))


def derive_title(text: str, fallback: str = "Untitled narration") -> str:
    for raw_line in text.splitlines():
        line = collapse_whitespace(raw_line)
        if line:
            return line[:90]
    compact = collapse_whitespace(text)
    return compact[:90] if compact else fallback


def collapse_whitespace(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def normalize_text(text: str) -> str:
    normalized = text.replace("\r\n", "\n").replace("\r", "\n")
    normalized = re.sub(r"[ \t]+\n", "\n", normalized)
    normalized = re.sub(r"\n{4,}", "\n\n\n", normalized)
    return normalized.strip()


def split_sentences(text: str) -> list[TextSpan]:
    spans: list[TextSpan] = []
    start: int | None = None
    index = 0

    while index < len(text):
        char = text[index]
        if start is None and not char.isspace():
            start = index

        if start is not None:
            is_sentence_end = char in SENTENCE_ENDINGS
            is_paragraph_break = char == "\n" and index + 1 < len(text) and text[index + 1] == "\n"
            if is_sentence_end or is_paragraph_break:
                end = index + 1
                while end < len(text) and text[end] in CLOSING_PUNCTUATION:
                    end += 1
                segment = text[start:end].strip()
                if segment:
                    leading = len(text[start:end]) - len(text[start:end].lstrip())
                    trailing = len(text[start:end].rstrip())
                    spans.append(TextSpan(segment, start + leading, start + trailing))
                start = None
                index = end
                continue
        index += 1

    if start is not None:
        segment = text[start:].strip()
        if segment:
            leading = len(text[start:]) - len(text[start:].lstrip())
            spans.append(TextSpan(segment, start + leading, len(text.rstrip())))

    if not spans and text.strip():
        leading = len(text) - len(text.lstrip())
        spans.append(TextSpan(text.strip(), leading, len(text.rstrip())))

    return spans


def split_long_span(span: TextSpan, max_chars: int) -> list[TextSpan]:
    if len(span.text) <= max_chars:
        return [span]

    pieces: list[TextSpan] = []
    word_matches = list(WORD_RE.finditer(span.text))
    if not word_matches:
        for offset in range(0, len(span.text), max_chars):
            raw = span.text[offset : offset + max_chars].strip()
            if raw:
                start = span.start + offset + (len(span.text[offset : offset + max_chars]) - len(span.text[offset : offset + max_chars].lstrip()))
                pieces.append(TextSpan(raw, start, start + len(raw)))
        return pieces

    current_start = word_matches[0].start()
    current_end = word_matches[0].end()
    for match in word_matches[1:]:
        prospective_end = match.end()
        if prospective_end - current_start > max_chars and current_end > current_start:
            raw = span.text[current_start:current_end].strip()
            if raw:
                leading = len(span.text[current_start:current_end]) - len(span.text[current_start:current_end].lstrip())
                pieces.append(TextSpan(raw, span.start + current_start + leading, span.start + current_start + leading + len(raw)))
            current_start = match.start()
        current_end = match.end()

    raw = span.text[current_start:current_end].strip()
    if raw:
        leading = len(span.text[current_start:current_end]) - len(span.text[current_start:current_end].lstrip())
        pieces.append(TextSpan(raw, span.start + current_start + leading, span.start + current_start + leading + len(raw)))
    return pieces


def chunk_text(text: str, chunk_size: int, min_chunk_chars: int = 300) -> list[ChunkPlan]:
    normalized = normalize_text(text)
    if not normalized:
        return []

    sentence_spans = []
    for span in split_sentences(normalized):
        sentence_spans.extend(split_long_span(span, chunk_size))

    chunks: list[ChunkPlan] = []
    current: list[TextSpan] = []

    def current_len() -> int:
        if not current:
            return 0
        return current[-1].end - current[0].start

    def flush() -> None:
        nonlocal current
        if not current:
            return
        start = current[0].start
        end = current[-1].end
        chunk_source = normalized[start:end].strip()
        chunks.append(
            ChunkPlan(
                index=len(chunks),
                text=chunk_source,
                character_start=start,
                character_end=end,
                sentences=[*current],
            )
        )
        current = []

    for span in sentence_spans:
        would_exceed = current and (span.end - current[0].start) > chunk_size
        if would_exceed and current_len() >= min_chunk_chars:
            flush()
        elif would_exceed:
            flush()
        current.append(span)

    flush()
    return chunks


def build_cues(chunk: ChunkPlan, duration_seconds: float) -> dict[str, list[Cue]]:
    duration = max(duration_seconds, 0.01)
    sentence_cues = _sentence_cues(chunk, duration)
    word_cues = _word_cues(chunk, duration)
    return {"sentence": sentence_cues, "word": word_cues}


def _sentence_cues(chunk: ChunkPlan, duration: float) -> list[Cue]:
    total_chars = sum(max(len(sentence.text), 1) for sentence in chunk.sentences) or 1
    elapsed = 0.0
    cues: list[Cue] = []
    for index, sentence in enumerate(chunk.sentences):
        share = max(len(sentence.text), 1) / total_chars
        start = elapsed
        end = duration if index == len(chunk.sentences) - 1 else min(duration, elapsed + duration * share)
        cues.append(
            Cue(
                kind="sentence",
                text=sentence.text,
                start=round(start, 3),
                end=round(end, 3),
                character_start=sentence.start,
                character_end=sentence.end,
            )
        )
        elapsed = end
    return cues


def _word_cues(chunk: ChunkPlan, duration: float) -> list[Cue]:
    matches = list(WORD_RE.finditer(chunk.text))
    if not matches:
        return []

    total_weight = sum(max(len(match.group(0)), 1) for match in matches) or 1
    elapsed = 0.0
    cues: list[Cue] = []
    for index, match in enumerate(matches):
        word = match.group(0)
        share = max(len(word), 1) / total_weight
        start = elapsed
        end = duration if index == len(matches) - 1 else min(duration, elapsed + duration * share)
        cues.append(
            Cue(
                kind="word",
                text=word,
                start=round(start, 3),
                end=round(end, 3),
                character_start=chunk.character_start + match.start(),
                character_end=chunk.character_start + match.end(),
            )
        )
        elapsed = end
    return cues
