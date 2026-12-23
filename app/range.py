"""HTTP Range header parsing and chunked file streaming.

Supports ``bytes=start-end``, ``bytes=start-`` and ``bytes=-suffix``.
Multiple ranges and syntactically invalid/unsatisfiable ranges are handled
per the API contract: multiple ranges fall back to a full 200 response,
invalid/unsatisfiable ranges return 416 with ``Content-Range: bytes */total``.
Files are streamed from disk in 64 KB chunks -- never read entirely into memory.
"""

from __future__ import annotations

from typing import Optional, Tuple

from fastapi import Request
from fastapi.responses import Response, StreamingResponse

CHUNK = 64 * 1024

# parse_range return values
_NO_RANGE = None
_MULTI = "multi"
_INVALID = "invalid"
_UNSATISFIABLE = "unsatisfiable"
RangeResult = Optional[Tuple[str, int, int]]


def parse_range(value: Optional[str], total_size: int) -> RangeResult:
    """Parse a ``Range`` header.

    Returns:
        None                      -> no usable Range header (serve 200 full)
        "multi"                   -> multiple ranges (serve 200 full)
        "invalid"                 -> syntactically invalid (serve 416)
        "unsatisfiable"           -> unsatisfiable (serve 416)
        ("range", start, end_exclusive)
    """
    if not value:
        return _NO_RANGE
    v = value.strip()
    if not v.lower().startswith("bytes="):
        return _INVALID
    spec = v[6:].strip()
    if "," in spec:
        return _MULTI
    if "-" not in spec:
        return _INVALID
    start_s, end_s = spec.split("-", 1)
    start_s = start_s.strip()
    end_s = end_s.strip()
    if start_s == "" and end_s == "":
        return _INVALID

    if end_s == "":
        # bytes=start-
        if not start_s.isdigit():
            return _INVALID
        start = int(start_s)
        if total_size == 0 or start >= total_size:
            return _UNSATISFIABLE
        return ("range", start, total_size)

    if start_s == "":
        # bytes=-suffix
        if not end_s.isdigit():
            return _INVALID
        suffix = int(end_s)
        if suffix <= 0:
            return _UNSATISFIABLE
        if suffix >= total_size:
            return ("range", 0, total_size)
        return ("range", total_size - suffix, total_size)

    # bytes=start-end
    if not (start_s.isdigit() and end_s.isdigit()):
        return _INVALID
    start = int(start_s)
    end = int(end_s)
    if start > end:
        return _INVALID
    if total_size == 0 or start >= total_size:
        return _UNSATISFIABLE
    end_excl = min(end, total_size - 1) + 1
    return ("range", start, end_excl)


def _iter_file(path, start: int, end_exclusive: int, chunk: int = CHUNK):
    with open(path, "rb") as f:
        f.seek(start)
        remaining = end_exclusive - start
        while remaining > 0:
            data = f.read(min(chunk, remaining))
            if not data:
                break
            remaining -= len(data)
            yield data


def file_response(
    request: Request,
    file_path,
    total_size: int,
    content_type: str,
    cache_control: str = "private, max-age=3600",
):
    """Build a GET/HEAD response for a file, honouring the Range header."""
    headers = {
        "Accept-Ranges": "bytes",
        "Content-Type": content_type,
        "Cache-Control": cache_control,
    }
    is_head = request.method == "HEAD"

    rng = parse_range(request.headers.get("Range"), total_size)

    if rng is _NO_RANGE or rng is _MULTI:
        # 200 full document (multiple ranges are collapsed into a full response).
        headers["Content-Length"] = str(total_size)
        if is_head:
            return Response(status_code=200, headers=headers)
        return StreamingResponse(
            _iter_file(file_path, 0, total_size), status_code=200, headers=headers
        )

    if rng is _INVALID or rng is _UNSATISFIABLE:
        err_headers = dict(headers)
        err_headers["Content-Range"] = f"bytes */{total_size}"
        err_headers["Content-Length"] = "0"
        return Response(status_code=416, headers=err_headers)

    start, end_exclusive = rng[1], rng[2]
    slice_len = end_exclusive - start
    headers["Content-Range"] = f"bytes {start}-{end_exclusive - 1}/{total_size}"
    headers["Content-Length"] = str(slice_len)
    if is_head:
        return Response(status_code=206, headers=headers)
    return StreamingResponse(
        _iter_file(file_path, start, end_exclusive),
        status_code=206,
        headers=headers,
    )
