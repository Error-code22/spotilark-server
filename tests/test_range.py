"""Range header parsing tests."""

from __future__ import annotations

from app.range import parse_range


def full(size: int):
    return ("range", 0, size)


def test_no_range_header_is_none():
    assert parse_range(None, 1000) is None
    assert parse_range("", 1000) is None


def test_non_bytes_unit_is_invalid():
    assert parse_range("items=0-5", 1000) == "invalid"


def test_start_end():
    assert parse_range("bytes=100-199", 1000) == ("range", 100, 200)
    assert parse_range("bytes=0-0", 1000) == ("range", 0, 1)
    assert parse_range("bytes=0-999999999", 1000) == full(1000)  # clamped to EOF


def test_start_open():
    assert parse_range("bytes=1048576-", 2000000) == ("range", 1048576, 2000000)
    assert parse_range("bytes=990-", 1000) == ("range", 990, 1000)  # last 10


def test_suffix():
    assert parse_range("bytes=-500", 1000) == ("range", 500, 1000)
    assert parse_range("bytes=-999999999", 1000) == full(1000)  # whole file


def test_multi_range_falls_back_to_full():
    assert parse_range("bytes=0-1,4-5", 1000) == "multi"


def test_invalid_ranges():
    assert parse_range("bytes=5-2", 1000) == "invalid"   # start > end
    assert parse_range("bytes=abc", 1000) == "invalid"
    assert parse_range("bytes=-", 1000) == "invalid"
    assert parse_range("bytes=", 1000) == "invalid"
    assert parse_range("bytes=abc-def", 1000) == "invalid"


def test_unsatisfiable():
    assert parse_range("bytes=999999999-", 1000) == "unsatisfiable"
    assert parse_range("bytes=-0", 1000) == "unsatisfiable"
    assert parse_range("bytes=0-", 0) == "unsatisfiable"  # empty file + range


def test_empty_file_no_range():
    assert parse_range(None, 0) is None
