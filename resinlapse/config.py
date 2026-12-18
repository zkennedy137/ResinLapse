"""Persistent settings, stored as JSON in the per-user config directory."""

from __future__ import annotations

import json
import os
import sys
import threading
from pathlib import Path

DEFAULTS = {
    "output_dir": str(Path.home() / "ResinLapse"),
    "camera_id": "",
    "interval_seconds": 5.0,
    "video_fps": 30,
    "video_crf": 23,          # H.264 quality/size: higher = smaller file (18 best … 32 smallest)
    "video_preset": "medium",  # ffmpeg x264 preset (slower = smaller for same quality)
    "video_max_height": 0,     # 0 = keep source resolution; else downscale to this height
    "jpeg_quality": 92,
    "resolution": "",  # "" = camera default, otherwise "WIDTHxHEIGHT"
    "webui_enabled": False,
    "webui_port": 8080,
    "webui_lan": False,  # False = this computer only (127.0.0.1)
}


def config_dir() -> Path:
    if sys.platform == "win32":
        base = Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming")
    elif sys.platform == "darwin":
        base = Path.home() / "Library" / "Application Support"
    else:
        base = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    return base / "ResinLapse"


class Config:
    def __init__(self, path: Path | None = None):
        self.path = path or config_dir() / "settings.json"
        self._lock = threading.Lock()
        self._data = dict(DEFAULTS)
        try:
            loaded = json.loads(self.path.read_text(encoding="utf-8"))
            for key, default in DEFAULTS.items():
                value = loaded.get(key)
                if isinstance(default, bool):
                    ok = isinstance(value, bool)
                elif isinstance(default, (int, float)):
                    ok = isinstance(value, (int, float)) and not isinstance(value, bool)
                else:
                    ok = isinstance(value, str)
                if ok:
                    self._data[key] = type(default)(value)
        except (OSError, ValueError, AttributeError):
            pass

    def get(self, key: str):
        with self._lock:
            return self._data[key]

    def update(self, **values) -> None:
        with self._lock:
            for key, value in values.items():
                if key not in DEFAULTS:
                    raise KeyError(key)
                self._data[key] = value
            snapshot = dict(self._data)
        try:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.path.with_suffix(".tmp")
            tmp.write_text(json.dumps(snapshot, indent=2), encoding="utf-8")
            os.replace(tmp, self.path)
        except OSError:
            pass  # settings still apply for this run
