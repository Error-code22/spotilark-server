"""End-to-end API tests using FastAPI TestClient."""

from __future__ import annotations

from pathlib import Path

from app.scanner import TrackMeta, track_id_from_path
from app.scanner import mime_for_ext


def _setup(ctx, files):
    """Write files into the music dir, install a fake extractor, and scan."""
    scanner = ctx["app"].state.scanner

    def extractor(path: Path, rel: str):
        parts = Path(rel).parts
        return TrackMeta(
            title=Path(rel).stem,
            artist=parts[-3] if len(parts) >= 3 else "",
            album=parts[-2] if len(parts) >= 2 else "",
            mime_type=mime_for_ext(path.suffix),
        )

    scanner.extractor = extractor
    for rel, content in files:
        p = ctx["music"] / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(content)
    scanner.scan()


def test_scan_endpoint(app_client):
    ctx = app_client
    client = ctx["client"]
    token = ctx["settings"].token
    scanner = ctx["app"].state.scanner
    scanner.extractor = lambda path, rel: TrackMeta(
        title=Path(rel).stem, mime_type=mime_for_ext(path.suffix)
    )
    for rel, content in [("A/1.mp3", b"\x00" * 10), ("B/2.flac", b"\x00" * 20)]:
        p = ctx["music"] / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(content)

    # First scan indexes everything.
    r = client.post("/api/scan", headers={"X-Api-Token": token})
    assert r.status_code == 200
    body = r.json()
    assert body["ok"] is True
    assert body["added"] == 2
    assert body["updated"] == 0
    assert body["removed"] == 0
    assert body["total"] == 2

    # Idempotent rescan: nothing changed.
    r2 = client.post("/api/scan", headers={"X-Api-Token": token})
    body2 = r2.json()
    assert body2["added"] == 0
    assert body2["updated"] == 0
    assert body2["removed"] == 0
    assert body2["unchanged"] == 2
    assert body2["total"] == 2


def test_tracks_listing(app_client):
    ctx = app_client
    client = ctx["client"]
    token = ctx["settings"].token

    _setup(ctx, [("Zebra/Album/02.mp3", b"\x00" * 10), ("Alpha/Album/01.mp3", b"\x00" * 10)])

    r = client.get("/api/tracks", headers={"X-Api-Token": token})
    assert r.status_code == 200
    body = r.json()
    assert body["total"] == 2
    assert body["nextCursor"] is None
    assert len(body["items"]) == 2
    # Stable sort: artist NOCASE, album NOCASE, track number -> Alpha before Zebra.
    assert body["items"][0]["artist"] == "Alpha"
    assert body["items"][1]["artist"] == "Zebra"
    assert [it["title"] for it in body["items"]] == ["01", "02"]

    item = body["items"][0]
    for key in ("id", "title", "artist", "album", "albumArtist", "trackNumber",
                "discNumber", "durationMs", "mimeType", "sizeBytes", "artId",
                "year", "addedAtMs"):
        assert key in item, key


def test_tracks_query_and_pagination(app_client):
    ctx = app_client
    client = ctx["client"]
    token = ctx["settings"].token

    _setup(ctx, [("Bees/B/one.mp3", b"\x00" * 10), ("Ants/A/two.mp3", b"\x00" * 10)])

    # Query matches title/artist/album case-insensitive.
    r = client.get("/api/tracks?query=ants", headers={"X-Api-Token": token})
    assert r.status_code == 200
    assert r.json()["total"] == 1  # artist "Ants" matches

    # Pagination: limit 1 -> two pages.
    r1 = client.get("/api/tracks?limit=1", headers={"X-Api-Token": token})
    assert r1.status_code == 200
    b1 = r1.json()
    assert b1["total"] == 2
    assert len(b1["items"]) == 1
    assert b1["nextCursor"] is not None

    r2 = client.get(f"/api/tracks?limit=1&cursor={b1['nextCursor']}", headers={"X-Api-Token": token})
    assert r2.status_code == 200
    b2 = r2.json()
    assert len(b2["items"]) == 1
    assert b2["nextCursor"] is None

    # Bad cursor -> 400 badCursor.
    rb = client.get("/api/tracks?cursor=!!!not-base64", headers={"X-Api-Token": token})
    assert rb.status_code == 400
    assert rb.json() == {"error": "badCursor"}

    # Limit clamp: 999 -> 200 max; 0 -> default 100.
    r3 = client.get("/api/tracks?limit=999", headers={"X-Api-Token": token})
    assert r3.status_code == 200
    assert len(r3.json()["items"]) == 2  # only 2 exist


def test_albums_and_album_tracks(app_client):
    ctx = app_client
    client = ctx["client"]
    token = ctx["settings"].token

    _setup(ctx, [("Artist/Album One/01.mp3", b"\x00" * 10), ("Artist/Album One/02.mp3", b"\x00" * 10)])

    # album id from key (album_artist empty -> artist)
    from app.scanner import album_id_from_key
    album_id = album_id_from_key("", "Artist", "Album One")

    r = client.get("/api/albums", headers={"X-Api-Token": token})
    assert r.status_code == 200
    b = r.json()
    assert b["total"] == 1
    alb = b["items"][0]
    assert alb["id"] == album_id
    assert alb["name"] == "Album One"
    assert alb["artist"] == "Artist"
    assert alb["trackCount"] == 2
    assert alb["artist"] == "Artist"
    assert alb["trackCount"] == 2
    assert "durationMs" in alb

    r2 = client.get(f"/api/albums/{album_id}/tracks", headers={"X-Api-Token": token})
    assert r2.status_code == 200
    items = r2.json()["items"]
    assert len(items) == 2
    assert items[0]["title"] == "01"
    assert items[1]["title"] == "02"

    # Unknown album -> 404 notFound.
    r4 = client.get("/api/albums/0000000000000000/tracks", headers={"X-Api-Token": token})
    assert r4.status_code == 404
    assert r4.json() == {"error": "notFound"}


def test_stream_full_and_range(app_client):
    ctx = app_client
    client = ctx["client"]
    token = ctx["settings"].token

    content = b"\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09"
    _setup(ctx, [("Artist/Album/track.mp3", content)])
    tid = track_id_from_path("Artist/Album/track.mp3")

    # Full GET.
    r = client.get(f"/stream/{tid}", headers={"X-Api-Token": token})
    assert r.status_code == 200
    assert r.content == content
    assert r.headers["accept-ranges"] == "bytes"
    assert r.headers["content-type"] == "audio/mpeg"
    assert r.headers["content-length"] == str(len(content))

    # HEAD.
    rh = client.head(f"/stream/{tid}", headers={"X-Api-Token": token})
    assert rh.status_code == 200
    assert rh.content == b""
    assert rh.headers["content-length"] == str(len(content))

    # Range bytes=2-5 -> 4 bytes, 206.
    rr = client.get(f"/stream/{tid}", headers={"X-Api-Token": token, "Range": "bytes=2-5"})
    assert rr.status_code == 206
    assert rr.content == content[2:6]
    assert rr.headers["content-range"] == f"bytes 2-5/{len(content)}"
    assert rr.headers["content-length"] == "4"

    # Suffix range bytes=-3 -> last 3 bytes.
    rs = client.get(f"/stream/{tid}", headers={"X-Api-Token": token, "Range": "bytes=-3"})
    assert rs.status_code == 206
    assert rs.content == content[-3:]

    # Open-ended bytes=7- -> tail.
    ro = client.get(f"/stream/{tid}", headers={"X-Api-Token": token, "Range": "bytes=7-"})
    assert ro.status_code == 206
    assert ro.content == content[7:]

    # Unsatisfiable -> 416.
    ru = client.get(f"/stream/{tid}", headers={"X-Api-Token": token, "Range": "bytes=9999-"})
    assert ru.status_code == 416
    assert ru.headers["content-range"] == f"bytes */{len(content)}"

    # Unknown track -> 404.
    r4 = client.get("/stream/0000000000000000", headers={"X-Api-Token": token})
    assert r4.status_code == 404
    assert r4.json() == {"error": "notFound"}


def test_stream_auth_query_token(app_client):
    ctx = app_client
    client = ctx["client"]
    token = ctx["settings"].token
    _setup(ctx, [("A/1.mp3", b"\x00" * 10)])
    tid = track_id_from_path("A/1.mp3")

    r = client.get(f"/stream/{tid}?token={token}")
    assert r.status_code == 200
    assert r.content == b"\x00" * 10


def test_art_endpoint(app_client):
    ctx = app_client
    client = ctx["client"]
    token = ctx["settings"].token

    scanner = ctx["app"].state.scanner
    pic = b"\xff\xd8\xff" + b"\x00" * 50
    import hashlib
    art_id = hashlib.sha1(pic).hexdigest()[:16]

    scanner.extractor = lambda path, rel: TrackMeta(
        title="T", artist="Ar", album="Al", mime_type="audio/flac", picture=(pic, "image/jpeg")
    )
    p = ctx["music"] / "Ar" / "Al" / "01.flac"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(b"\x00" * 10)
    scanner.scan()

    r = client.get(f"/art/{art_id}", headers={"X-Api-Token": token})
    assert r.status_code == 200
    assert r.content == pic
    assert r.headers["content-type"] == "image/jpeg"
    assert r.headers["content-length"] == str(len(pic))
    assert r.headers["cache-control"] == "public, max-age=86400"

    # HEAD.
    rh = client.head(f"/art/{art_id}", headers={"X-Api-Token": token})
    assert rh.status_code == 200
    assert rh.content == b""

    # Invalid artId (not 16 hex) -> 404.
    ri = client.get("/art/zzzz", headers={"X-Api-Token": token})
    assert ri.status_code == 404
    assert ri.json() == {"error": "notFound"}

    # Unknown artId -> 404.
    ru = client.get("/art/" + "0" * 16, headers={"X-Api-Token": token})
    assert ru.status_code == 404
    assert ru.json() == {"error": "notFound"}
