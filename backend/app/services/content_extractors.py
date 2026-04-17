from __future__ import annotations

import ipaddress
import re
import socket
from dataclasses import dataclass
from io import BytesIO
from pathlib import Path
from urllib.parse import urlparse

import httpx
from bs4 import BeautifulSoup
from docx import Document as DocxDocument
from pypdf import PdfReader
from readability import Document

from app.core.config import settings
from app.services.chunking import collapse_whitespace, count_words, derive_title, normalize_text


SUPPORTED_EXTENSIONS = {".txt", ".md", ".pdf", ".docx", ".html", ".htm"}
TEXT_EXTENSIONS = {".txt", ".md"}
HTML_EXTENSIONS = {".html", ".htm"}


@dataclass(frozen=True)
class ExtractedContent:
    title: str | None
    text: str
    content_type: str | None = None

    @property
    def character_count(self) -> int:
        return len(self.text)

    @property
    def word_count(self) -> int:
        return count_words(self.text)


async def extract_upload(filename: str, content: bytes, content_type: str | None) -> ExtractedContent:
    if len(content) > settings.max_upload_bytes:
        raise ValueError(f"File is too large. Maximum upload size is {settings.max_upload_mb} MB.")

    suffix = Path(filename).suffix.lower()
    if suffix not in SUPPORTED_EXTENSIONS:
        allowed = ", ".join(sorted(SUPPORTED_EXTENSIONS))
        raise ValueError(f"Unsupported file type '{suffix or 'unknown'}'. Supported types: {allowed}.")

    if suffix in TEXT_EXTENSIONS:
        text = _decode_text(content)
        if suffix == ".md":
            text = _markdown_to_text(text)
        return ExtractedContent(title=derive_title(text, Path(filename).stem), text=normalize_text(text), content_type=content_type)

    if suffix in HTML_EXTENSIONS:
        title, text = _extract_html(content)
        return ExtractedContent(title=title or Path(filename).stem, text=normalize_text(text), content_type=content_type)

    if suffix == ".pdf":
        text = _extract_pdf(content)
        return ExtractedContent(title=derive_title(text, Path(filename).stem), text=normalize_text(text), content_type=content_type)

    if suffix == ".docx":
        text = _extract_docx(content)
        return ExtractedContent(title=derive_title(text, Path(filename).stem), text=normalize_text(text), content_type=content_type)

    raise ValueError("Unsupported file type.")


async def extract_url(url: str) -> ExtractedContent:
    if not settings.allow_url_fetch:
        raise ValueError("URL extraction is disabled for this installation.")
    _validate_url(url)

    async with httpx.AsyncClient(
        follow_redirects=True,
        timeout=httpx.Timeout(connect=10.0, read=20.0, write=10.0, pool=5.0),
        headers={"User-Agent": "Narrato/1.0 local-first reader"},
    ) as client:
        async with client.stream("GET", url) as response:
            response.raise_for_status()
            content_type = response.headers.get("content-type")
            chunks: list[bytes] = []
            total = 0
            async for chunk in response.aiter_bytes():
                total += len(chunk)
                if total > settings.max_url_bytes:
                    raise ValueError("URL response is too large to extract safely.")
                chunks.append(chunk)

    body = b"".join(chunks)
    title, text = _extract_html(body)
    if not text:
        text = _decode_text(body)
    return ExtractedContent(title=title or derive_title(text, url), text=normalize_text(text), content_type=content_type)


def _decode_text(content: bytes) -> str:
    for encoding in ("utf-8", "utf-8-sig", "latin-1"):
        try:
            return content.decode(encoding)
        except UnicodeDecodeError:
            continue
    return content.decode("utf-8", errors="replace")


def _markdown_to_text(text: str) -> str:
    text = re.sub(r"^---[\s\S]*?---\s*", "", text, count=1)
    text = re.sub(r"```[\s\S]*?```", " ", text)
    text = re.sub(r"`([^`]+)`", r"\1", text)
    text = re.sub(r"!\[([^\]]*)\]\([^)]+\)", r"\1", text)
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    text = re.sub(r"^\s{0,3}#{1,6}\s*", "", text, flags=re.MULTILINE)
    text = re.sub(r"^\s{0,3}>\s?", "", text, flags=re.MULTILINE)
    text = re.sub(r"[*_~]{1,3}", "", text)
    return text


def _extract_html(content: bytes) -> tuple[str | None, str]:
    html = _decode_text(content)
    title: str | None = None
    readable_html = ""
    try:
        doc = Document(html)
        title = collapse_whitespace(doc.short_title() or "")
        readable_html = doc.summary(html_partial=True)
    except Exception:
        readable_html = html

    soup = BeautifulSoup(readable_html or html, "lxml")
    for tag in soup(["script", "style", "noscript", "svg"]):
        tag.decompose()
    text = soup.get_text("\n")
    lines = [collapse_whitespace(line) for line in text.splitlines()]
    text = "\n".join(line for line in lines if line)
    if not title:
        raw_title = BeautifulSoup(html, "lxml").find("title")
        title = collapse_whitespace(raw_title.get_text()) if raw_title else None
    return title or None, text


def _extract_pdf(content: bytes) -> str:
    reader = PdfReader(BytesIO(content))
    pages = []
    for page in reader.pages:
        pages.append(page.extract_text() or "")
    return "\n\n".join(pages)


def _extract_docx(content: bytes) -> str:
    doc = DocxDocument(BytesIO(content))
    paragraphs = [paragraph.text for paragraph in doc.paragraphs if paragraph.text.strip()]
    return "\n\n".join(paragraphs)


def _validate_url(url: str) -> None:
    parsed = urlparse(url)
    if parsed.scheme not in {"http", "https"} or not parsed.netloc:
        raise ValueError("Enter a valid http or https URL.")

    hostname = parsed.hostname
    if not hostname:
        raise ValueError("URL is missing a hostname.")

    if settings.allow_private_urls:
        return

    if hostname.lower() in {"localhost", "localhost.localdomain"}:
        raise ValueError("Private and localhost URLs are disabled.")

    try:
        ip = ipaddress.ip_address(hostname)
        if _is_private_ip(ip):
            raise ValueError("Private and localhost URLs are disabled.")
        return
    except ValueError as exc:
        if "Private and localhost" in str(exc):
            raise

    try:
        infos = socket.getaddrinfo(hostname, None)
    except socket.gaierror as exc:
        raise ValueError(f"Could not resolve URL hostname: {hostname}") from exc

    for family, _, _, _, sockaddr in infos:
        if family not in {socket.AF_INET, socket.AF_INET6}:
            continue
        ip = ipaddress.ip_address(sockaddr[0])
        if _is_private_ip(ip):
            raise ValueError("Private and localhost URLs are disabled.")


def _is_private_ip(ip: ipaddress.IPv4Address | ipaddress.IPv6Address) -> bool:
    return ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_reserved or ip.is_multicast
