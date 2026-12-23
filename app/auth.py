"""Token authentication.

The API token is accepted via the ``X-Api-Token`` header or a ``token``
query parameter (convenient for stream/art URLs and curl). Comparison is
constant-time. ``/health`` is the only public endpoint.
"""

from __future__ import annotations

import hmac
from typing import Optional

from fastapi import HTTPException, Request


def token_from_request(request: Request) -> Optional[str]:
    header = request.headers.get("X-Api-Token")
    if header:
        return header
    return request.query_params.get("token")


def verify_token(request: Request) -> None:
    """Require a valid API token; raise 401 otherwise."""
    settings = getattr(request.app.state, "settings", None)
    token = token_from_request(request)
    if (
        not settings
        or not settings.token
        or not token
        or not hmac.compare_digest(token, settings.token)
    ):
        raise HTTPException(status_code=401, detail="unauthorized")
