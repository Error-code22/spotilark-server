"""Deterministic id tests."""

from __future__ import annotations

import hashlib

from app.scanner import album_id_from_key, track_id_from_path


def test_track_id_is_deterministic_16_hex():
    path = "Artist/Album/01.flac"
    a = track_id_from_path(path)
    b = track_id_from_path(path)
    assert a == b
    assert len(a) == 16
    assert a == a.lower()
    assert all(c in "0123456789abcdef" for c in a)
    assert a == hashlib.sha1(path.encode("utf-8")).hexdigest()[:16]


def test_track_id_differs_by_path():
    assert track_id_from_path("A/1.mp3") != track_id_from_path("A/2.mp3")
    assert track_id_from_path("a/1.mp3") != track_id_from_path("A/1.mp3")


def test_album_id_is_stable():
    a = album_id_from_key("Album Artist", "Artist", "Album")
    b = album_id_from_key("Album Artist", "Artist", "Album")
    assert a == b
    assert len(a) == 16
    assert a == a.lower()
    # Different album => different id (stable grouping).
    assert album_id_from_key("AA", "A", "X") != album_id_from_key("AA", "A", "Y")
