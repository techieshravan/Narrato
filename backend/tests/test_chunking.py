from app.services.chunking import build_cues, chunk_text, count_words, derive_title


def test_chunk_text_preserves_sentence_boundaries() -> None:
    text = "First sentence. Second sentence is a little longer! Third sentence?"
    chunks = chunk_text(text, chunk_size=40, min_chunk_chars=10)

    assert len(chunks) >= 2
    assert chunks[0].text.endswith(".")
    assert chunks[0].character_start == 0
    assert chunks[-1].text.endswith("?")


def test_chunk_text_splits_long_sentence() -> None:
    text = " ".join(f"word{i}" for i in range(120))
    chunks = chunk_text(text, chunk_size=120, min_chunk_chars=40)

    assert len(chunks) > 1
    assert all(len(chunk.text) <= 130 for chunk in chunks)


def test_build_cues_returns_sentence_and_word_cues() -> None:
    chunk = chunk_text("Hello world. This is Narrato.", chunk_size=200, min_chunk_chars=10)[0]
    cues = build_cues(chunk, duration_seconds=3.0)

    assert len(cues["sentence"]) == 2
    assert len(cues["word"]) == count_words(chunk.text)
    assert cues["word"][0].text == "Hello"
    assert cues["word"][-1].end == 3.0


def test_derive_title_uses_first_non_empty_line() -> None:
    assert derive_title("\n\nA Useful Title\nMore text") == "A Useful Title"
