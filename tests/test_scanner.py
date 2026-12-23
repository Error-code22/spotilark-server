"""Scanner tests with an injectable (fake) metadata extractor."""

from __future__ import annotations

import hashlib
import os
from pathlib import Path

from app.scanner import TrackMeta, Scanner, track_id_from_path


def _write(music: Path, rel: str, content=b"x") -> Path:
    p = music / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(content)
    return p


def _default_meta(rel: str) -> TrackMeta:
    return TrackMeta(title=Path(rel).stem, mime_type="audio/mpeg")


def test_indexes_files_and_assigns_ids(scanner_app):
    music = scanner_app["music"]
    scanner = scanner_app["scanner"]
    database = scanner_app["database"]

    _write(music, "Artist/Album/01.mp3", b"\x00" * 100)
    _write(music, "Artist/Album/02.flac", b"\x00" * 200)
    _write(music, "Other/03.ogg", b"\x00" * 300)

    stats = scanner.scan()
    assert stats.added == 3
    assert stats.total == 3

    t1 = database.get_track(track_id_from_path("Artist/Album/01.mp3"))
    assert t1 is not None
    assert t1["rel_path"] == "Artist/Album/01.mp3"
    assert t1["title"] == "01"  # fallback title from filename stem
    assert t1["artist"] == "Artist"
    assert t1["album"] == "Album"
    assert t1["size_bytes"] == 100
    assert t1["mime_type"] == "audio/mpeg"


def test_rescan_unchanged_updated_removed(scanner_app):
    music = scanner_app["music"]
    scanner = scanner_app["scanner"]
    database = scanner_app["database"]

    _write(music, "A/1.mp3", b"\x00" * 10)
    stats = scanner.scan()
    assert stats.added == 1

    # Rescan: nothing changed -> all unchanged.
    stats2 = scanner.scan()
    assert stats2.unchanged == 1
    assert stats2.added == 0
    assert stats2.updated == 0
    assert stats2.removed == 0

    # Modify the file (different size) -> updated.
    _write(music, "A/1.mp3", b"\x00" * 20)
    stats3 = scanner.scan()
    assert stats3.updated == 1
    assert stats3.unchanged == 0

    # Delete the file -> removed.
    os.remove(music / "A/1.mp3")
    stats4 = scanner.scan()
    assert stats4.removed == 1
    assert database.get_track(track_id_from_path("A/1.mp3")) is None


def test_skips_hidden_files_and_dirs_and_non_audio(scanner_app):
    music = scanner_app["music"]
    scanner = scanner_app["scanner"]
    database = scanner_app["database"]

    _write(music, "visible/1.mp3", b"\x00" * 10)
    _write(music, ".hidden/2.mp3", b"\x00" * 10)
    _write(music, "visible/.3.mp3", b"\x00" * 10)
    _write(music, "visible/readme.txt", b"not audio")

    stats = scanner.scan()
    assert stats.added == 1
    assert database.get_track(track_id_from_path("visible/1.mp3")) is not None
    assert database.get_track(track_id_from_path(".hidden/2.mp3")) is None
    assert database.get_track(track_id_from_path("visible/.3.mp3")) is None


def test_fallback_artist_album_from_parent_dirs(scanner_app):
    music = scanner_app["music"]
    scanner = scanner_app["scanner"]
    database = scanner_app["database"]

    _write(music, "Pink Floyd/Dark Side/01.mp3", b"\x00" * 10)
    scanner.scan()
    t = database.get_track(track_id_from_path("Pink Floyd/Dark Side/01.mp3"))
    assert t["artist"] == "Pink Floyd"
    assert t["album"] == "Dark Side"


def test_never_crashes_on_bad_file(scanner_app):
    music = scanner_app["music"]
    scanner = scanner_app["scanner"]
    database = scanner_app["database"]

    _write(music, "corrupt.mp3", b"\x00\x01\x02 not really audio")
    stats = scanner.scan()
    assert stats.added == 1
    t = database.get_track(track_id_from_path("corrupt.mp3"))
    assert t is not None
    assert t["title"] == "corrupt"


def test_embedded_art_produces_art_id_and_cache(scanner_app):
    music = scanner_app["music"]
    data = scanner_app["data"]
    scanner = scanner_app["scanner"]
    database = scanner_app["database"]

    pic = b"\xff\xd8\xff" + b"\x00" * 50  # jpeg-like bytes
    art_id = hashlib.sha1(pic).hexdigest()[:16]

    def extractor(path: Path, rel: str):
        return TrackMeta(
            title="T", artist="Ar", album="Al", mime_type="audio/flac",
            picture=(pic, "image/jpeg"),
        )

    scanner.extractor = extractor
    _write(music, "Ar/Al/01.flac", b"\x00" * 10)
    stats = scanner.scan()
    assert stats.added == 1
    t = database.get_track(track_id_from_path("Ar/Al/01.flac"))
    assert t["art_id"] == art_id
    cache = data / "art" / f"{art_id}.jpg"
    assert cache.exists()
    assert cache.read_bytes() == pic


def test_folder_cover_produces_art_id(scanner_app):
    music = scanner_app["music"]
    data = scanner_app["data"]
    scanner = scanner_app["scanner"]
    database = scanner_app["database"]

    cover = b"\x89PNG\r\n\x1a\n" + b"\x00" * 50
    (music / "Ar" / "Al").mkdir(parents=True)
    (music / "Ar" / "Al" / "cover.png").write_bytes(cover)
    art_id = hashlib.sha1(cover).hexdigest()[:16]  # cache ext detected from mime -> .png

    _write(music, "Ar/Al/01.mp3", b"\x00" * 10)
    scanner.scan()
    t = database.get_track(track_id_from_path("Ar/Al/01.mp3"))
    assert t["art_id"] == art_id
    assert (data / "art" / f"{art_id}.png").exists()


def test_mime_and_ext_helpers():
    from app.scanner import mime_for_ext, ext_for_mime

    assert mime_for_ext(".mp3") == "audio/mpeg"
    assert mime_for_ext(".flac") == "audio/flac"
    assert mime_for_ext(".unknown") == "application/octet-stream"
    assert ext_for_mime("image/jpeg") == ".jpg"
    assert ext_for_mime("image/png") == ".png"
