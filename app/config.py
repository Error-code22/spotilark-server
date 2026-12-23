"""Spotilark server configuration loaded from environment variables."""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class Settings:
    """Runtime configuration.

    Defaults match the Docker Compose service so a container and a local
    developer behave identically when the same env file is used.
    """

    music_dir: Path = Path("/music")
    data_dir: Path = Path("/data")
    token: str = ""
    name: str = "Spotilark Server"
    port: int = 8788
    scan_interval_seconds: int = 300

    @classmethod
    def from_env(cls) -> "Settings":
        def _int(name: str, default: str) -> int:
            try:
                return int(os.environ.get(name, default) or default)
            except ValueError:
                return int(default)

        return cls(
            music_dir=Path(os.environ.get("SPOTILARK_MUSIC_DIR", "/music")),
            data_dir=Path(os.environ.get("SPOTILARK_DATA_DIR", "/data")),
            token=os.environ.get("SPOTILARK_TOKEN", ""),
            name=os.environ.get("SPOTILARK_NAME", "Spotilark Server") or "Spotilark Server",
            port=_int("SPOTILARK_PORT", "8788"),
            scan_interval_seconds=_int("SPOTILARK_SCAN_INTERVAL_SECONDS", "300"),
        )
