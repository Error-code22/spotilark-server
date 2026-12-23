"""Spotilark self-hosted music server (FastAPI).

Run directly (dev)::

    python -m app.main        # needs SPOTILARK_TOKEN in the environment

or with uvicorn (Docker)::

    uvicorn app.main:app --host 0.0.0.0 --port 8788
"""

from __future__ import annotations

import base64
import os
import re
import threading
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Optional

from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse, Response, StreamingResponse

from .auth import verify_token
from .config import Settings
from .db import Database
from .mime import IMAGE_MIME_BY_EXT, mime_for_ext
from .range import file_response
from .scanner import Scanner, album_id_from_key, track_id_from_path


# ---------------------------------------------------------------------------
# Application factory
# ---------------------------------------------------------------------------

def create_app(settings: Optional[Settings] = None) -> FastAPI:
    if settings is None:
        settings = Settings.from_env()

    if not settings.token:
        raise RuntimeError(
            "SPOTILARK_TOKEN is required but missing or empty. "
            "Generate one, e.g.:\n"
            "    SPOTILARK_TOKEN=$(openssl rand -hex 32)"
        )

    settings.data_dir.mkdir(parents=True, exist_ok=True)
    (settings.data_dir / "art").mkdir(parents=True, exist_ok=True)

    database = Database(settings.data_dir / "library.db")
    database.init()

    scanner = Scanner(settings.music_dir, settings.data_dir, database)

    @asynccontextmanager
    async def lifespan(app_: FastAPI):
        # Initial scan in a background thread so serving is not blocked.
        def initial_scan() -> None:
            try:
                scanner.scan()
            except Exception:
                # A scan failure must not prevent the server from starting.
                pass

        threading.Thread(target=initial_scan, daemon=True).start()

        stop = threading.Event()
        if settings.scan_interval_seconds > 0:
            def periodic() -> None:
                while not stop.wait(settings.scan_interval_seconds):
                    try:
                        scanner.scan()
                    except Exception:
                        pass

            threading.Thread(target=periodic, daemon=True).start()

        yield
        stop.set()

    app = FastAPI(title="Spotilark Server", lifespan=lifespan)
    app.state.settings = settings
    app.state.database = database
    app.state.scanner = scanner

    # Map every HTTPException into {"error": <detail>} so 401/400/404 match
    # the API contract exactly.
    @app.exception_handler(HTTPException)
    async def http_exception_handler(request: Request, exc: HTTPException):
        detail = exc.detail
        content = {"error": detail} if isinstance(detail, str) else detail
        return JSONResponse(status_code=exc.status_code, content=content)

    async def require_auth(request: Request) -> None:
        verify_token(request)

    # ------------------------------------------------------------------
    # Helpers
    # ------------------------------------------------------------------

    def _clamp(value: Optional[str], default: int, lo: int, hi: int) -> int:
        try:
            n = int(value)
        except (TypeError, ValueError):
            return default
        return max(lo, min(hi, n))

    def _encode_cursor(offset: int) -> str:
        return base64.urlsafe_b64encode(str(offset).encode()).rstrip(b"=").decode("ascii")

    def _decode_cursor(cursor: Optional[str]) -> int:
        if not cursor:
            return 0
        try:
            pad = "=" * (-len(cursor) % 4)
            return int(base64.urlsafe_b64decode(cursor + pad))
        except Exception:
            raise HTTPException(status_code=400, detail="badCursor")

    def track_row_to_dict(r) -> dict:
        return {
            "id": r["id"],
            "title": r["title"],
            "artist": r["artist"],
            "album": r["album"],
            "albumArtist": r["album_artist"],
            "trackNumber": r["track_number"],
            "discNumber": r["disc_number"],
            "durationMs": r["duration_ms"],
            "mimeType": r["mime_type"],
            "sizeBytes": r["size_bytes"],
            "artId": r["art_id"],
            "year": r["year"],
            "addedAtMs": r["added_at_ms"],
        }

    def album_row_to_dict(r) -> dict:
        return {
            "id": r["album_id"],
            "name": r["album"] or "Unknown Album",
            "artist": r["artist"],
            "albumArtist": r["album_artist"],
            "trackCount": r["track_count"],
            "durationMs": r["duration_ms"],
            "artId": r["art_id"],
            "year": r["year"],
        }

    db = app.state.database

    # ------------------------------------------------------------------
    # Endpoints
    # ------------------------------------------------------------------

    @app.get("/health")
    async def health():
        return {"ok": True}

    @app.get("/api/ping")
    async def ping(request: Request, _=Depends(require_auth)):
        return {
            "ok": True,
            "serverName": settings.name,
            "version": 1,
            "trackCount": db.count(),
        }

    @app.post("/api/scan")
    async def scan_endpoint(request: Request, _=Depends(require_auth)):
        stats = scanner.scan()
        return {
            "ok": True,
            "added": stats.added,
            "updated": stats.updated,
            "removed": stats.removed,
            "unchanged": stats.unchanged,
            "total": stats.total,
        }

    @app.get("/api/tracks")
    async def tracks(request: Request, _=Depends(require_auth)):
        limit = _clamp(request.query_params.get("limit"), 100, 1, 200)
        offset = _decode_cursor(request.query_params.get("cursor"))
        query = request.query_params.get("query") or ""

        total = db.tracks_count(query)
        rows = db.tracks_page(offset, limit + 1, query)
        items = [track_row_to_dict(r) for r in rows]
        next_cursor: Optional[str] = None
        if len(items) > limit:
            items = items[:limit]
            next_cursor = _encode_cursor(offset + limit)
        return {"total": total, "nextCursor": next_cursor, "items": items}

    @app.get("/api/albums")
    async def albums(request: Request, _=Depends(require_auth)):
        limit = _clamp(request.query_params.get("limit"), 50, 1, 200)
        offset = _decode_cursor(request.query_params.get("cursor"))
        query = request.query_params.get("query") or ""

        total = db.albums_count(query)
        rows = db.albums_page(offset, limit + 1, query)
        items = [album_row_to_dict(r) for r in rows]
        next_cursor: Optional[str] = None
        if len(items) > limit:
            items = items[:limit]
            next_cursor = _encode_cursor(offset + limit)
        return {"total": total, "nextCursor": next_cursor, "items": items}

    @app.get("/api/albums/{album_id}/tracks")
    async def album_tracks(album_id: str, request: Request, _=Depends(require_auth)):
        album = db.album_get(album_id)
        if album is None:
            raise HTTPException(status_code=404, detail="notFound")
        rows = db.album_tracks(album_id)
        if not rows:
            raise HTTPException(status_code=404, detail="notFound")
        return {"items": [track_row_to_dict(r) for r in rows]}

    @app.get("/stream/{track_id}")
    @app.head("/stream/{track_id}")
    async def stream_track(track_id: str, request: Request, _=Depends(require_auth)):
        row = db.get_track(track_id)
        if row is None:
            raise HTTPException(status_code=404, detail="notFound")
        file_path = settings.music_dir / row["rel_path"]
        if not file_path.is_file():
            raise HTTPException(status_code=404, detail="notFound")
        total_size = file_path.stat().st_size
        content_type = mime_for_ext(file_path.suffix)
        return file_response(request, file_path, total_size, content_type)

    @app.get("/art/{art_id}")
    @app.head("/art/{art_id}")
    async def get_art(art_id: str, request: Request, _=Depends(require_auth)):
        if not re.fullmatch(r"[0-9a-f]{16}", art_id):
            raise HTTPException(status_code=404, detail="notFound")
        art_dir = settings.data_dir / "art"
        cache_file = None
        if art_dir.is_dir():
            for cand in art_dir.iterdir():
                if cand.is_file() and cand.name.startswith(art_id + "."):
                    cache_file = cand
                    break
        if cache_file is None:
            raise HTTPException(status_code=404, detail="notFound")
        data = cache_file.read_bytes()
        content_type = IMAGE_MIME_BY_EXT.get(cache_file.suffix.lower(), "application/octet-stream")
        headers = {
            "Content-Type": content_type,
            "Content-Length": str(len(data)),
            "Cache-Control": "public, max-age=86400",
        }
        if request.method == "HEAD":
            return Response(status_code=200, headers=headers)
        return Response(status_code=200, headers=headers, content=data)

    return app


# Module-level application object for `uvicorn app.main:app`.
# Fails fast at startup if SPOTILARK_TOKEN is missing/empty.
app = create_app()

if __name__ == "__main__":  # pragma: no cover
    import uvicorn

    settings = Settings.from_env()
    uvicorn.run(app, host="0.0.0.0", port=settings.port)
