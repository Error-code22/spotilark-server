"""MIME type helpers shared by the scanner and the stream/art endpoints."""

from __future__ import annotations

EXT_MIME = {
    ".mp3": "audio/mpeg",
    ".m4a": "audio/mp4",
    ".aac": "audio/aac",
    ".flac": "audio/flac",
    ".ogg": "audio/ogg",
    ".oga": "audio/ogg",
    ".opus": "audio/ogg",
    ".wav": "audio/wav",
    ".aiff": "audio/aiff",
    ".aif": "audio/aiff",
    ".alac": "audio/mp4",
}

MIME_EXT = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
    "image/gif": ".gif",
}

IMAGE_MIME_BY_EXT = {
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".png": "image/png",
    ".webp": "image/webp",
    ".gif": "image/gif",
}


def mime_for_ext(ext: str) -> str:
    return EXT_MIME.get(ext.lower(), "application/octet-stream")


def ext_for_mime(mime: str) -> str:
    return MIME_EXT.get(mime, ".jpg")
