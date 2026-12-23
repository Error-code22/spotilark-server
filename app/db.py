"""SQLite library store.

Schema is intentionally denormalized: ``album_id`` is stored on every track
so album endpoints can group with a single indexed lookup, and the same
sha1-based id computation used by the scanner is applied here so two servers
with identical files produce identical ids.
"""

from __future__ import annotations

import sqlite3
from pathlib import Path
from typing import Callable, Optional

CREATE_SQL = """
CREATE TABLE IF NOT EXISTS tracks (
    id TEXT PRIMARY KEY,
    rel_path TEXT UNIQUE NOT NULL,
    title TEXT NOT NULL DEFAULT '',
    artist TEXT NOT NULL DEFAULT '',
    album TEXT NOT NULL DEFAULT '',
    album_artist TEXT NOT NULL DEFAULT '',
    track_number INTEGER,
    disc_number INTEGER,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    mime_type TEXT NOT NULL DEFAULT '',
    size_bytes INTEGER NOT NULL DEFAULT 0,
    mtime_ns INTEGER NOT NULL DEFAULT 0,
    art_id TEXT,
    year INTEGER,
    added_at_ms INTEGER NOT NULL,
    album_id TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_tracks_album_id ON tracks(album_id);
CREATE INDEX IF NOT EXISTS idx_tracks_rel_path ON tracks(rel_path);
"""

LIKE_CLAUSE = (
    "LOWER(title) LIKE LOWER(?) ESCAPE '\\' OR "
    "LOWER(artist) LIKE LOWER(?) ESCAPE '\\' OR "
    "LOWER(album) LIKE LOWER(?) ESCAPE '\\' OR "
    "LOWER(album_artist) LIKE LOWER(?) ESCAPE '\\'"
)


def _like_pattern(query: str) -> Optional[str]:
    query = (query or "").strip()
    if not query:
        return None
    escaped = query.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return f"%{escaped}%"


class Database:
    def __init__(self, path: Path):
        self.path = Path(path)

    def connect(self) -> sqlite3.Connection:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        conn = sqlite3.connect(str(self.path), timeout=30)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL")
        conn.execute("PRAGMA busy_timeout=5000")
        conn.execute("PRAGMA foreign_keys=ON")
        return conn

    def init(self) -> None:
        conn = self.connect()
        try:
            conn.executescript(CREATE_SQL)
            conn.commit()
        finally:
            conn.close()

    def _execute(self, fn: Callable[[sqlite3.Connection], object], commit: bool = False) -> object:
        conn = self.connect()
        try:
            result = fn(conn)
            if commit:
                conn.commit()
            return result
        finally:
            conn.close()

    def count(self) -> int:
        return self._execute(
            lambda conn: conn.execute("SELECT COUNT(*) AS c FROM tracks").fetchone()["c"]
        )

    def upsert(self, track: dict) -> None:
        cols = ", ".join(track.keys())
        placeholders = ", ".join(":" + k for k in track.keys())
        update = ", ".join(f"{k}=excluded.{k}" for k in track.keys() if k != "id")
        sql = (
            f"INSERT INTO tracks ({cols}) VALUES ({placeholders}) "
            f"ON CONFLICT(id) DO UPDATE SET {update}"
        )
        self._execute(lambda conn: conn.execute(sql, track), commit=True)

    def delete_by_path(self, rel_path: str) -> int:
        return self._execute(
            lambda conn: conn.execute(
                "DELETE FROM tracks WHERE rel_path = ?", (rel_path,)
            ).rowcount,
            commit=True,
        )

    def get_track(self, track_id: str):
        return self._execute(
            lambda conn: conn.execute(
                "SELECT * FROM tracks WHERE id = ?", (track_id,)
            ).fetchone()
        )

    def _filter(self, query: str):
        pattern = _like_pattern(query)
        if pattern is None:
            return "", []
        return f"WHERE {LIKE_CLAUSE}", [pattern] * 4

    def tracks_count(self, query: str) -> int:
        where, params = self._filter(query)
        return self._execute(
            lambda conn: conn.execute(
                f"SELECT COUNT(*) AS c FROM tracks {where}", params
            ).fetchone()["c"]
        )

    def tracks_page(self, offset: int, nrows: int, query: str):
        where, params = self._filter(query)
        sql = (
            f"SELECT * FROM tracks {where} "
            f"ORDER BY artist COLLATE NOCASE, album COLLATE NOCASE, "
            f"COALESCE(disc_number, 0), COALESCE(track_number, 0), "
            f"title COLLATE NOCASE, id "
            f"LIMIT ? OFFSET ?"
        )
        return self._execute(
            lambda conn: conn.execute(sql, (*params, nrows, offset)).fetchall()
        )

    def albums_count(self, query: str) -> int:
        where, params = self._filter(query)
        sql = f"SELECT COUNT(*) AS c FROM (SELECT 1 FROM tracks {where} GROUP BY album_id)"
        return self._execute(
            lambda conn: conn.execute(sql, params).fetchone()["c"]
        )

    def albums_page(self, offset: int, nrows: int, query: str):
        where, params = self._filter(query)
        sql = (
            f"WITH album_rows AS ("
            f"  SELECT album_id, MAX(album) AS album, MAX(artist) AS artist, "
            f"         MAX(album_artist) AS album_artist, COUNT(*) AS track_count, "
            f"         COALESCE(SUM(duration_ms), 0) AS duration_ms, "
            f"         MAX(art_id) AS art_id, MAX(year) AS year "
            f"  FROM tracks {where} GROUP BY album_id"
            f") "
            f"SELECT * FROM album_rows "
            f"ORDER BY album_artist COLLATE NOCASE, artist COLLATE NOCASE, "
            f"album COLLATE NOCASE, album_id "
            f"LIMIT ? OFFSET ?"
        )
        return self._execute(
            lambda conn: conn.execute(sql, (*params, nrows, offset)).fetchall()
        )

    def album_get(self, album_id: str):
        where, params = self._filter("")
        sql = (
            f"SELECT album_id, MAX(album) AS album, MAX(artist) AS artist, "
            f"MAX(album_artist) AS album_artist, COUNT(*) AS track_count, "
            f"COALESCE(SUM(duration_ms), 0) AS duration_ms, MAX(art_id) AS art_id, "
            f"MAX(year) AS year "
            f"FROM tracks WHERE album_id = ? GROUP BY album_id"
        )
        return self._execute(
            lambda conn: conn.execute(sql, (album_id,)).fetchone()
        )

    def album_tracks(self, album_id: str):
        sql = (
            f"SELECT * FROM tracks WHERE album_id = ? "
            f"ORDER BY COALESCE(disc_number, 0), COALESCE(track_number, 0), "
            f"title COLLATE NOCASE, id"
        )
        return self._execute(
            lambda conn: conn.execute(sql, (album_id,)).fetchall()
        )
