# Spotilark Server

A small, Docker-friendly, self-hosted music server for the Spotilark Flutter app.
It indexes a local music folder and streams original files (no transcoding) over
HTTP with Range support, reachable between two laptops (Home / School) via
Tailscale. IDs are deterministic hashes of relative paths, so two servers with
identical synced files are interchangeable.

## Stack

- Python 3.12 (`python:3.12-slim` image)
- FastAPI + uvicorn
- mutagen (tags / embedded art)
- stdlib `sqlite3` (WAL mode)

Runtime deps: `server/requirements.txt` (fastapi, uvicorn, mutagen).

## Quick start (Docker Compose)

```powershell
cd server
cp .env.example .env
# edit .env: set SPOTILARK_TOKEN to a secret (64 hex chars)
#   Linux/macOS: SPOTILARK_TOKEN=$(openssl rand -hex 32)
#   Windows PowerShell: $env:SPOTILARK_TOKEN = "-join ((48..57)+(97..102)|Get-Random -Count 32|%{[char]$_})
```

Copy your music into the host music dir (default `/srv/music`, or set
`SPOTILARK_MUSIC_DIR` in `.env`):

```powershell
mkdir /srv/music   # Linux example; on Windows use your host path
# syncthing-sync your library here so Home and School have identical files
```

Start:

```powershell
docker compose up -d
```

The server listens on `127.0.0.1:8788` (loopback only). Expose it to your other
laptop over Tailscale:

```bash
sudo tailscale serve --bg 8788
# or proxy localhost:8788 through a Tailscale Funnel/serve rule
```

Then from the Spotilark app point it at `http://<tailscale-ip>:8788` and supply
the token.

### Two laptops, Home & School

1. Syncthing-sync the same `/srv/music` layout to both laptops.
2. Run this server on both, with the **same** `SPOTILARK_TOKEN`.
3. Because track/album ids are `sha1(relative path)[:16]`, both servers produce
   identical ids for identical files — the app can switch between them seamlessly.

## Configuration (environment)

| Variable | Default | Notes |
|---|---|---|
| `SPOTILARK_MUSIC_DIR` | `/music` | Music folder (container mount point) |
| `SPOTILARK_DATA_DIR` | `/data` | Holds `library.db` and `art/` |
| `SPOTILARK_TOKEN` | *(required)* | API token; startup fails with a clear error if missing/empty |
| `SPOTILARK_NAME` | `Spotilark Server` | Returned by `/api/ping` |
| `SPOTILARK_PORT` | `8788` | uvicorn port |
| `SPOTILARK_SCAN_INTERVAL_SECONDS` | `300` | `0` disables periodic scanning |

`SPOTILARK_TOKEN` is accepted via the `X-Api-Token` header **or** a `?token=`
query parameter (handy for stream/art URLs and `curl`).

## Scanning

- Audio extensions: `mp3 m4a aac flac ogg oga opus wav aiff aif alac`.
- Hidden files/dirs (`.` prefix) and non-files are skipped.
- Track id = first 16 lowercase hex of `sha1(relative POSIX path utf-8)`.
- Metadata via mutagen (easy tags + raw track/disc/picture). Fallback: title
  from filename stem (leading track number stripped), artist/album from parent
  directory names. A bad file never crashes the scan — it is indexed with
  fallback metadata.
- Artwork: embedded picture (ID3 APIC, FLAC pictures, MP4 covr, Ogg/Opus
  metadata_block_picture), else a folder cover (`cover.jpg/.png`, `folder.jpg`,
  `front.jpg`, case-insensitive). Art id = `sha1(image bytes)[:16]`; cached to
  `<data>/art/<artId>.<ext>`.
- Incremental: rescan updates changed files (mtime + size), removes rows for
  deleted files, keeps existing art cache files.
- Scan runs in a background thread at startup (serving is not blocked) and
  every interval when > 0; a lock prevents overlapping scans.

## API contract

All endpoints require auth except `GET /health`.

- `GET /health` → `{"ok": true}` (public, container healthcheck)
- `GET /api/ping` → `{"ok": true, "serverName", "version": 1, "trackCount"}`
- `POST /api/scan` → `{"ok": true, "added", "updated", "removed", "unchanged", "total"}`
- `GET /api/tracks?query=&cursor=&limit=100` → `{"total", "nextCursor", "items": [...]}` (limit clamp 1–200)
- `GET /api/albums?query=&cursor=&limit=50` → same shape (limit clamp 1–200, default 50)
- `GET /api/albums/{albumId}/tracks` → `{"items": [...]}`; 404 `{"error":"notFound"}`
- `GET|HEAD /stream/{trackId}` → 200 or 206 for `Range: bytes=...`; `Accept-Ranges: bytes`; `Content-Type` by extension; `Content-Length` exact; 416 `Content-Range: bytes */total` on invalid/unsatisfiable; streamed in 64 KB chunks (never read fully into memory)
- `GET|HEAD /art/{artId}` → image bytes, `Cache-Control: public, max-age=86400`; 404 for invalid/unknown artId

### curl examples

```bash
TOKEN=<your token>
HOST=http://127.0.0.1:8788

curl -s "$HOST/health"
curl -s -H "X-Api-Token: $TOKEN" "$HOST/api/ping"
curl -s -H "X-Api-Token: $TOKEN" "$HOST/api/tracks?limit=5"
curl -s -H "X-Api-Token: $TOKEN" "$HOST/api/tracks?query=beatles"
curl -s -H "X-Api-Token: $TOKEN" "$HOST/api/albums?limit=10"
curl -s -H "X-Api-Token: $TOKEN" "$HOST/api/albums/<albumId>/tracks"
# Range request (seek support)
curl -s -H "X-Api-Token: $TOKEN" -H "Range: bytes=0-1023" \
     -D - "$HOST/api/stream/<trackId>" -o track.part
# Or via query token (easy for players that can't set headers)
curl -s "$HOST/api/stream/<trackId>?token=$TOKEN" -o track.mp3
```

## Security notes

- Do **not** expose this server publicly. Bind to `127.0.0.1` only (compose
  default) and reach it via Tailscale.
- The token is the only credential; treat it like a password and rotate it if
  leaked.
- The music volume is mounted read-only; the server never writes to your
  library.
- `SPOTILARK_TOKEN` must be set; the server refuses to start otherwise.

## Running tests

Tests use stdlib-style `unittest`/`pytest` with FastAPI `TestClient` and do not
require Docker.

```powershell
cd server
python -m pip install -r requirements.txt
python -m pytest tests/ -v
```

Or, with pytest unavailable, compile-check:

```powershell
python -m py_compile app\*.py tests\*.py
```

## File layout

```
server/
  app/__init__.py
  app/config.py      # env configuration (Settings)
  app/auth.py        # X-Api-Token / ?token= verification
  app/db.py          # SQLite store (WAL, tracks table)
  app/mime.py        # extension <-> MIME map
  app/range.py       # Range parsing + chunked streaming
  app/scanner.py     # incremental metadata/art scanner
  app/main.py        # FastAPI app + endpoints
  tests/             # pytest tests
  requirements.txt
  Dockerfile
  docker-compose.yml
  .env.example
  .dockerignore
  README.md
```

## Deviations from the contract

None intended. One deliberate simplification: multiple `Range` specifications
(e.g. `bytes=0-1,4-5`) are collapsed into a full `200` response rather than
returning `416`, as the contract permits ("serve 200 full or first range").
