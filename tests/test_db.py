"""Database layer tests."""

from __future__ import annotations

from app.db import Database
from app.scanner import album_id_from_key, track_id_from_path


def _track(rel_path: str, overrides=None) -> dict:
    from app.scanner import _fallback_meta

    meta = _fallback_meta(rel_path, "audio/mpeg")
    album_id = album_id_from_key(meta.album_artist, meta.artist, meta.album)
    return {
        "id": track_id_from_path(rel_path),
        "rel_path": rel_path,
        "title": meta.title,
        "artist": meta.artist,
        "album": meta.album,
        "album_artist": meta.album_artist,
        "track_number": meta.track_number,
        "disc_number": meta.disc_number,
        "duration_ms": meta.duration_ms,
        "mime_type": meta.mime_type,
        "size_bytes": 100,
        "mtime_ns": 1234567890,
        "art_id": None,
        "year": None,
        "added_at_ms": 1000000,
        "album_id": album_id,
        **(overrides or {}),
    }


def test_upsert_get_delete_count(tmp_path):
    db = Database(tmp_path / "library.db")
    db.init()
    assert db.count() == 0

    t1 = _track("A/1.mp3")
    t2 = _track("A/2.mp3", overrides={"album_id": album_id_from_key("Ar", "Ar", "Same Album")})
    t3 = _track("B/1.mp3", overrides={"album_id": t2["album_id"]})
    db.upsert(t1)
    db.upsert(t2)
    db.upsert(t3)
    assert db.count() == 3

    got = db.get_track(t1["id"])
    assert got is not None
    assert got["title"] == t1["title"]
    assert got["rel_path"] == "A/1.mp3"

    # Update same path -> count stays 3, fields replaced.
    updated = dict(t1, title="New Title")
    db.upsert(updated)
    assert db.count() == 3
    assert db.get_track(t1["id"])["title"] == "New Title"

    db.delete_by_path("A/1.mp3")
    assert db.count() == 2
    assert db.get_track(t1["id"]) is None


def test_album_grouping(scanner_app):  # noqa: F811
    database = scanner_app["database"]
    music = scanner_app["music"]

    # Two tracks same album -> one album row.
    from app.scanner import TrackMeta

    def upsert(rel, title, artist, album, album_artist="", disc=1, track=1):
        from app.scanner import track_id_from_path as tid
        album_id = album_id_from_key(album_artist, artist, album)
        database.upsert({
            "id": tid(rel), "rel_path": rel, "title": title, "artist": artist,
            "album": album, "album_artist": album_artist,
            "track_number": track, "disc_number": disc, "duration_ms": 1000,
            "mime_type": "audio/mpeg", "size_bytes": 100, "mtime_ns": 1,
            "art_id": None, "year": 1990, "added_at_ms": 1, "album_id": album_id,
        })

    upsert("A/1.mp3", "Track One", "Artist", "Album One", disc=1, track=1)
    upsert("A/2.mp3", "Track Two", "Artist", "Album One", disc=1, track=2)

    album = database.album_get(album_id_from_key("", "Artist", "Album One"))
    assert album is not None
    assert album["track_count"] == 2
    assert album["duration_ms"] == 2000
    assert album["name"] if "name" in album else True

    tracks = database.album_tracks(album["album_id"])
    assert len(tracks) == 2
    assert tracks[0]["title"] == "Track One"
    assert tracks[1]["title"] == "Track Two"


def test_albums_pagination_and_query(tmp_path):
    db = Database(tmp_path / "library.db")
    db.init()
    from app.scanner import album_id_from_key

    for i in range(5):
        aid = album_id_from_key("", "Artist", f"Album {i}")
        db.upsert({
            "id": f"id{i}", "rel_path": f"p{i}.mp3", "title": f"T{i}", "artist": "Artist",
            "album": f"Album {i}", "album_artist": "", "track_number": 1, "disc_number": 1,
            "duration_ms": 1000, "mime_type": "audio/mpeg", "size_bytes": 10, "mtime_ns": 1,
            "art_id": None, "year": 1990, "added_at_ms": 1, "album_id": aid,
        })

    assert db.albums_count("") == 5
    page = db.albums_page(0, 2, "")
    assert len(page) == 2
    assert db.albums_count("Album 1") == 1
    assert db.albums_count("nope") == 0


def test_wal_mode(tmp_path):
    db = Database(tmp_path / "library.db")
    db.init()
    conn = db.connect()
    try:
        mode = conn.execute("PRAGMA journal_mode").fetchone()[0]
        assert mode.lower() == "wal"
    finally:
        conn.close()
