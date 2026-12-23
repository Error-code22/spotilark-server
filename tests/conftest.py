"""Pytest fixtures for the Spotilark server tests.

Sets a known API token before importing ``app.main`` so the module-level
application object (which requires ``SPOTILARK_TOKEN``) can be constructed.
Each fixture then builds its own app pointed at fresh temp directories.
"""

from __future__ import annotations

import os
import shutil
import tempfile
from pathlib import Path

os.environ["SPOTILARK_TOKEN"] = "testtoken1234567890abcdef"
os.environ.setdefault("SPOTILARK_MUSIC_DIR", "/tmp/spotilark-test-music")
os.environ.setdefault("SPOTILARK_DATA_DIR", "/tmp/spotilark-test-data")

import pytest  # noqa: E402

from app.config import Settings  # noqa: E402
from app.db import Database  # noqa: E402
from app.main import create_app  # noqa: E402
from app.scanner import Scanner, TrackMeta  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402


def _make_track_meta(title="Song", artist="Artist", album="Album", **overrides):
    return TrackMeta(
        title=title,
        artist=artist,
        album=album,
        album_artist="",
        track_number=None,
        disc_number=None,
        duration_ms=0,
        year=None,
        mime_type="audio/mpeg",
        picture=None,
        **overrides,
    )


@pytest.fixture
def app_client(tmp_path):
    """A TestClient backed by a fresh temp music + data dir."""
    music = tmp_path / "music"
    data = tmp_path / "data"
    music.mkdir()
    data.mkdir()
    settings = Settings(
        music_dir=music,
        data_dir=data,
        token="testtoken1234567890abcdef",
        name="Test Server",
        scan_interval_seconds=0,
    )
    app = create_app(settings)
    client = TestClient(app)
    yield {"client": client, "app": app, "settings": settings, "music": music, "data": data}
    client.close()


@pytest.fixture
def scanner_app(tmp_path):
    """A Scanner + Database pointed at fresh temp dirs (no TestClient)."""
    music = tmp_path / "music"
    data = tmp_path / "data"
    music.mkdir()
    data.mkdir()
    settings = Settings(
        music_dir=music,
        data_dir=data,
        token="testtoken1234567890abcdef",
        name="Test Server",
        scan_interval_seconds=0,
    )
    database = Database(data / "library.db")
    database.init()
    scanner = Scanner(music, data, database)
    yield {"scanner": scanner, "database": database, "settings": settings, "music": music, "data": data}
