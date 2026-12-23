"""Incremental music-folder scanner with metadata and artwork extraction.

The scanner is built so tag/art extraction is injectable: pass an
``extractor`` callable to :class:`Scanner` (defaults to a real mutagen-based
extractor) and tests can supply fakes without touching the filesystem.
"""

from __future__ import annotations

import hashlib
import os
import re
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Optional, Tuple

from mutagen import File as MutagenFile

from .db import Database
from .mime import EXT_MIME, mime_for_ext, ext_for_mime


AUDIO_EXTENSIONS = set(EXT_MIME.keys())

# Case-insensitive folder cover candidates (first match wins).
COVER_NAMES = (
    "cover.jpg", "cover.jpeg", "cover.png",
    "folder.jpg", "folder.png",
    "front.jpg", "front.png",
)


def _sha1_hex(text, length: int = 16) -> str:
    if isinstance(text, (bytes, bytearray)):
        digest = hashlib.sha1(text).hexdigest()
    else:
        digest = hashlib.sha1(str(text).encode("utf-8")).hexdigest()
    return digest[:length]


def track_id_from_path(rel_path: str) -> str:
    """Deterministic track id: first 16 lowercase hex of sha1(rel_path utf-8)."""
    return _sha1_hex(rel_path)


def album_id_from_key(album_artist: str, artist: str, album: str) -> str:
    """Deterministic album id from normalized album key."""
    key = (album_artist or artist or "") + "\x00" + (album or "")
    return _sha1_hex(key)


def _to_int(val) -> Optional[int]:
    try:
        if val is None or val == "":
            return None
        s = str(val).strip()
        if not s:
            return None
        s = s.split("/", 1)[0].split(".", 1)[0]
        return int(s)
    except (ValueError, TypeError):
        return None


def _first(val):
    if val is None:
        return None
    if isinstance(val, (list, tuple)):
        return val[0] if val else None
    return val


def _strip_leading_track_number(name: str) -> str:
    cleaned = re.sub(r"^\d+[\s._\-]+", "", name).strip()
    return cleaned or name


def _fallback_meta(rel_path: str, mime_type: str) -> "TrackMeta":
    """Build metadata from filename/directory names when tags are missing."""
    stem = Path(rel_path).stem
    title = _strip_leading_track_number(stem)
    parts = Path(rel_path).as_posix().split("/")
    artist = ""
    album = ""
    if len(parts) >= 3:
        artist = parts[-3]
        album = parts[-2]
    elif len(parts) == 2:
        album = parts[-2]
    return TrackMeta(
        title=title,
        artist=artist,
        album=album,
        album_artist="",
        mime_type=mime_type,
    )


@dataclass
class TrackMeta:
    title: str = ""
    artist: str = ""
    album: str = ""
    album_artist: str = ""
    track_number: Optional[int] = None
    disc_number: Optional[int] = None
    duration_ms: int = 0
    year: Optional[int] = None
    mime_type: str = ""
    # (image bytes, mime) for embedded artwork, or None.
    picture: Optional[Tuple[bytes, str]] = None


@dataclass
class ScanStats:
    added: int = 0
    updated: int = 0
    removed: int = 0
    unchanged: int = 0
    total: int = 0


# ---------------------------------------------------------------------------
# Artwork helpers
# ---------------------------------------------------------------------------

def _picture_mime_from_bytes(data: bytes) -> str:
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data.startswith(b"GIF87a") or data.startswith(b"GIF89a"):
        return "image/gif"
    if len(data) > 12 and data[0:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return "application/octet-stream"


def _extract_picture(audio) -> Optional[Tuple[bytes, str]]:
    """Return (data, mime) of the first embedded picture, or None."""
    tags = None
    try:
        tags = audio.tags
    except Exception:
        tags = None

    # MP3 / ID3 APIC
    if tags is not None:
        try:
            apics = tags.getall("APIC")
            if apics:
                return apics[0].data, (apics[0].mime or "image/jpeg")
        except Exception:
            pass

    # FLAC / OggFLAC .pictures
    try:
        pictures = getattr(audio, "pictures", None)
        if pictures:
            return pictures[0].data, (pictures[0].mime or "image/png")
    except Exception:
        pass

    # MP4 / M4A covr
    if tags is not None:
        try:
            covrs = tags.getall("covr")
            if covrs:
                c = covrs[0]
                # MP4Cover.FORMAT_JPEG == 13, FORMAT_PNG == 14
                fmt = getattr(c, "imageformat", None)
                mime = "image/jpeg" if fmt == 13 else "image/png"
                return c.data, mime
        except Exception:
            pass

    # Ogg Vorbis / Opus metadata_block_picture (base64)
    if tags is not None:
        try:
            import base64

            mbp = tags.get("metadata_block_picture")
            if mbp:
                data = base64.b64decode(mbp[0])
                return data, _picture_mime_from_bytes(data)
        except Exception:
            pass

    return None


def _find_folder_cover(dir_path: Path) -> Optional[Tuple[bytes, str]]:
    """Return (data, mime) for a cover image sitting next to the file."""
    if not dir_path.is_dir():
        return None
    try:
        names = [f.name for f in dir_path.iterdir() if f.is_file()]
    except OSError:
        return None
    lower_to_real = {n.lower(): n for n in names}
    for candidate in COVER_NAMES:
        real = lower_to_real.get(candidate)
        if not real:
            continue
        f = dir_path / real
        try:
            data = f.read_bytes()
        except OSError:
            continue
        mime = _picture_mime_from_bytes(data)
        if mime == "application/octet-stream":
            mime = IMAGE_MIME_BY_EXT.get(f.suffix.lower(), "application/octet-stream")
        return data, mime
    return None


# ---------------------------------------------------------------------------
# Metadata extraction (real, mutagen-based) -- overridable for tests
# ---------------------------------------------------------------------------

def _real_extractor(path: Path, rel_path: str) -> TrackMeta:
    ext = path.suffix.lower()
    mime_type = mime_for_ext(ext)
    meta = TrackMeta(mime_type=mime_type)

    try:
        audio = MutagenFile(str(path))
    except Exception:
        audio = None

    if audio is None:
        return _fallback_meta(rel_path, mime_type)

    try:
        length = getattr(audio.info, "length", None)
        if length:
            meta.duration_ms = int(float(length) * 1000)
    except Exception:
        pass

    easy = None
    try:
        easy = MutagenFile(str(path), easy=True)
    except Exception:
        easy = None

    fb = _fallback_meta(rel_path, mime_type)
    if easy is not None:
        meta.title = _first(easy.get("title")) or ""
        meta.artist = _first(easy.get("artist")) or ""
        meta.album = _first(easy.get("album")) or ""
        meta.album_artist = _first(easy.get("albumartist")) or ""
        meta.track_number = _to_int(_first(easy.get("tracknumber")))
        meta.disc_number = _to_int(_first(easy.get("discnumber")))
        y = _first(easy.get("date"))
        if y is not None:
            m = re.match(r"(\d{4})", str(y))
            if m:
                meta.year = int(m.group(1))

    # Overlay fallback for anything tags did not provide.
    if not meta.title:
        meta.title = fb.title
    if not meta.artist:
        meta.artist = fb.artist
    if not meta.album:
        meta.album = fb.album

    try:
        pic = _extract_picture(audio)
        if pic:
            meta.picture = pic
    except Exception:
        pass

    return meta


# ---------------------------------------------------------------------------
# Scanner
# ---------------------------------------------------------------------------

class Scanner:
    def __init__(
        self,
        music_dir: Path,
        data_dir: Path,
        database: Database,
        extractor: Optional[Callable[[Path, str], TrackMeta]] = None,
    ):
        self.music_dir = Path(music_dir)
        self.data_dir = Path(data_dir)
        self.database = database
        self.extractor = extractor or _real_extractor
        self._lock = threading.Lock()
        self.art_dir = self.data_dir / "art"
        self.art_dir.mkdir(parents=True, exist_ok=True)

    def scan(self) -> ScanStats:
        """Run one incremental scan (thread-safe, never overlaps itself)."""
        with self._lock:
            return self._scan_locked()

    def _scan_locked(self) -> ScanStats:
        stats = ScanStats()

        # Existing rows keyed by relative path.
        existing: dict = {}
        if self.music_dir.is_dir():
            rows = self.database._execute(
                lambda conn: conn.execute(
                    "SELECT rel_path, id, mtime_ns, size_bytes, added_at_ms FROM tracks"
                ).fetchall()
            )
            for r in rows:
                existing[r["rel_path"]] = r

        found_paths = set()

        if self.music_dir.is_dir():
            for root, dirs, files in os.walk(self.music_dir):
                # Do not descend into hidden directories.
                dirs[:] = [d for d in dirs if not d.startswith(".")]
                for fname in files:
                    if fname.startswith("."):
                        continue
                    ext = Path(fname).suffix.lower()
                    if ext not in AUDIO_EXTENSIONS:
                        continue
                    full = Path(root) / fname
                    try:
                        st = full.stat()
                    except OSError:
                        continue
                    if not full.is_file():
                        continue
                    rel = full.relative_to(self.music_dir).as_posix()
                    found_paths.add(rel)

                    tid = track_id_from_path(rel)
                    mtime_ns = st.st_mtime_ns
                    size_bytes = st.st_size
                    cur = existing.get(rel)

                    if cur is not None and cur["mtime_ns"] == mtime_ns and cur["size_bytes"] == size_bytes:
                        stats.unchanged += 1
                        continue

                    try:
                        meta = self.extractor(full, rel)
                    except Exception:
                        meta = None
                    if meta is None:
                        meta = _fallback_meta(rel, mime_for_ext(ext))

                    # Artwork: embedded picture, else folder cover.
                    art_id = None
                    pic = meta.picture
                    if pic is None:
                        pic = _find_folder_cover(full.parent)
                    if pic is not None:
                        data, mime = pic
                        art_id = _sha1_hex(data, 16)
                        cache_file = self.art_dir / f"{art_id}{ext_for_mime(mime)}"
                        if not cache_file.exists():
                            try:
                                cache_file.write_bytes(data)
                            except OSError:
                                pass

                    now_ms = int(time.time() * 1000)
                    album_id = album_id_from_key(meta.album_artist, meta.artist, meta.album)
                    track = {
                        "id": tid,
                        "rel_path": rel,
                        "title": meta.title or "",
                        "artist": meta.artist or "",
                        "album": meta.album or "",
                        "album_artist": meta.album_artist or "",
                        "track_number": meta.track_number,
                        "disc_number": meta.disc_number,
                        "duration_ms": meta.duration_ms or 0,
                        "mime_type": meta.mime_type or "",
                        "size_bytes": size_bytes,
                        "mtime_ns": mtime_ns,
                        "art_id": art_id,
                        "year": meta.year,
                        "added_at_ms": cur["added_at_ms"] if cur else now_ms,
                        "album_id": album_id,
                    }
                    self.database.upsert(track)
                    if cur is None:
                        stats.added += 1
                    else:
                        stats.updated += 1

        # Remove rows for files that no longer exist.
        removed_paths = set(existing.keys()) - found_paths
        for rel in removed_paths:
            self.database.delete_by_path(rel)
        stats.removed = len(removed_paths)

        stats.total = self.database.count()
        return stats
