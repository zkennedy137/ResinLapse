"""Camera discovery and a shared, always-current frame source.

One background thread owns the open camera and keeps the latest frame, so the
desktop preview, the web UI stream and the time-lapse capture all read the same
device without fighting over it.
"""

from __future__ import annotations

import glob
import os
import re
import sys
import threading
import time
from dataclasses import dataclass

# Must be set before cv2 is imported.
os.environ.setdefault("OPENCV_VIDEOIO_MSMF_ENABLE_HW_TRANSFORMS", "0")  # fast open on Windows
os.environ.setdefault("OPENCV_AVFOUNDATION_SKIP_AUTH", "1")  # the GUI asks for permission itself
os.environ.setdefault("OPENCV_LOG_LEVEL", "ERROR")

import cv2  # noqa: E402
import numpy as np  # noqa: E402

TEST_ID = "test:0"
PREVIEW_FPS = 15


@dataclass(frozen=True)
class CameraInfo:
    id: str
    name: str
    index: int
    backend: int

    def as_dict(self) -> dict:
        return {"id": self.id, "name": self.name}


def _backend() -> int:
    if sys.platform == "win32":
        return cv2.CAP_MSMF
    if sys.platform == "darwin":
        return cv2.CAP_AVFOUNDATION
    return cv2.CAP_V4L2


def _linux_cameras() -> list[CameraInfo]:
    found = []
    for dev in glob.glob("/dev/video*"):
        m = re.fullmatch(r"/dev/video(\d+)", dev)
        if not m:
            continue
        n = int(m.group(1))
        sysdir = f"/sys/class/video4linux/video{n}"
        try:
            # A device exposes several nodes; index 0 is the one that delivers video.
            with open(f"{sysdir}/index") as f:
                if f.read().strip() != "0":
                    continue
        except OSError:
            pass
        if not os.access(dev, os.R_OK | os.W_OK):
            continue  # no permission to open it
        try:
            with open(f"{sysdir}/name") as f:
                name = f.read().strip()
        except OSError:
            name = ""
        found.append(CameraInfo(f"v4l2:{n}", f"{name or 'Camera'} ({dev})", n, cv2.CAP_V4L2))
    return sorted(found, key=lambda c: c.index)


def _probe_cameras(skip_index: int | None) -> list[CameraInfo]:
    """Fallback when device names are unavailable: try opening indices."""
    backend = _backend()
    found, misses = [], 0
    for i in range(10):
        if i == skip_index:  # already open by us; reopening can fail or glitch
            found.append(CameraInfo(f"idx:{i}", f"Camera {i}", i, backend))
            continue
        cap = cv2.VideoCapture(i, backend)
        ok = cap.isOpened()
        cap.release()
        if ok:
            found.append(CameraInfo(f"idx:{i}", f"Camera {i}", i, backend))
            misses = 0
        else:
            misses += 1
            if misses >= 2:
                break
    return found


def list_cameras(include_test: bool = False, open_index: int | None = None) -> list[CameraInfo]:
    """Every camera this process is allowed to open."""
    cams: list[CameraInfo] = []
    if sys.platform.startswith("linux"):
        cams = _linux_cameras()
    else:
        try:
            from cv2_enumerate_cameras import enumerate_cameras

            backend = _backend()
            prefix = "msmf" if sys.platform == "win32" else "avf"
            for c in enumerate_cameras(backend):
                cams.append(CameraInfo(f"{prefix}:{c.index}", c.name or f"Camera {c.index}", c.index, c.backend))
        except Exception:
            cams = _probe_cameras(open_index)
    if include_test:
        cams.append(CameraInfo(TEST_ID, "Test pattern (no hardware)", -1, -1))
    return cams


class _TestCapture:
    """Synthetic camera used for development and automated tests."""

    def __init__(self):
        self.n = 0

    def isOpened(self):
        return True

    def set(self, *_):
        return True

    def release(self):
        pass

    def read(self):
        self.n += 1
        h, w = 480, 640
        x = np.linspace(0, 255, w, dtype=np.uint8)
        img = np.empty((h, w, 3), np.uint8)
        img[..., 0] = np.roll(x, self.n * 4)[None, :]
        img[..., 1] = 90
        img[..., 2] = np.roll(x[::-1], self.n * 2)[None, :]
        cv2.circle(img, (int(w / 2 + 200 * np.cos(self.n / 15)), int(h / 2 + 120 * np.sin(self.n / 15))), 30, (255, 255, 255), -1)
        cv2.putText(img, time.strftime("%H:%M:%S") + f"  #{self.n}", (16, 40), cv2.FONT_HERSHEY_SIMPLEX, 0.9, (255, 255, 255), 2)
        return True, img


class CameraManager:
    def __init__(self, include_test: bool = False):
        self.include_test = include_test
        self._lock = threading.Lock()
        self._cameras: list[CameraInfo] = []
        self._wanted: CameraInfo | None = None
        self._resolution = ""
        self._generation = 0  # bumped to force a reopen
        self._frame = None
        self._frame_time = 0.0
        self._frame_seq = 0
        self._jpeg: tuple[int, bytes] | None = None
        self._error = ""
        self._stop = threading.Event()
        self._new_frame = threading.Condition()
        self._thread = threading.Thread(target=self._run, name="camera", daemon=True)
        self._thread.start()

    # ---- discovery / selection -------------------------------------------------
    def refresh(self) -> list[CameraInfo]:
        with self._lock:
            open_index = self._wanted.index if self._wanted else None
        cams = list_cameras(self.include_test, open_index)
        with self._lock:
            self._cameras = cams
        return cams

    def cameras(self) -> list[CameraInfo]:
        with self._lock:
            return list(self._cameras)

    def current(self) -> CameraInfo | None:
        with self._lock:
            return self._wanted

    def select(self, camera_id: str) -> bool:
        with self._lock:
            match = next((c for c in self._cameras if c.id == camera_id), None)
            if match is None:
                return False
            if self._wanted != match:
                self._wanted = match
                self._generation += 1
            return True

    def set_resolution(self, resolution: str) -> None:
        with self._lock:
            if resolution != self._resolution:
                self._resolution = resolution
                self._generation += 1

    # ---- frames ----------------------------------------------------------------
    def error(self) -> str:
        with self._lock:
            return self._error

    def latest(self, max_age: float = 3.0):
        """(frame, seq) for the newest frame, or (None, seq) if there is no fresh one."""
        with self._lock:
            if self._frame is None or time.monotonic() - self._frame_time > max_age:
                return None, self._frame_seq
            return self._frame, self._frame_seq

    def latest_jpeg(self, quality: int = 80):
        frame, seq = self.latest()
        if frame is None:
            return None, seq
        with self._lock:
            cached = self._jpeg
        if cached and cached[0] == seq:
            return cached[1], seq
        ok, buf = cv2.imencode(".jpg", frame, [cv2.IMWRITE_JPEG_QUALITY, quality])
        if not ok:
            return None, seq
        data = buf.tobytes()
        with self._lock:
            self._jpeg = (seq, data)
        return data, seq

    def wait_for_frame(self, after_seq: int, timeout: float = 1.0) -> None:
        with self._new_frame:
            self._new_frame.wait_for(lambda: self._frame_seq != after_seq, timeout)

    def close(self) -> None:
        self._stop.set()
        self._thread.join(timeout=3)

    # ---- worker ----------------------------------------------------------------
    def _open(self, cam: CameraInfo, resolution: str):
        if cam.id == TEST_ID:
            return _TestCapture()
        cap = cv2.VideoCapture(cam.index, cam.backend)
        if not cap.isOpened():
            cap.release()
            return None
        m = re.fullmatch(r"(\d+)x(\d+)", resolution or "")
        if m:
            cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))  # needed for HD over USB 2
            cap.set(cv2.CAP_PROP_FRAME_WIDTH, int(m.group(1)))
            cap.set(cv2.CAP_PROP_FRAME_HEIGHT, int(m.group(2)))
        cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        return cap

    def _set_error(self, text: str) -> None:
        with self._lock:
            self._error = text

    def _run(self) -> None:
        cap, opened_gen, failures = None, -1, 0
        period = 1.0 / PREVIEW_FPS
        while not self._stop.is_set():
            with self._lock:
                cam, gen, res = self._wanted, self._generation, self._resolution
            if cam is None:
                self._stop.wait(0.2)
                continue
            if cap is None or gen != opened_gen:
                if cap is not None:
                    cap.release()
                with self._lock:
                    self._frame = None
                cap = self._open(cam, res)
                opened_gen, failures = gen, 0
                if cap is None:
                    self._set_error(f"Cannot open {cam.name}. It may be in use, unplugged, or blocked by permissions.")
                    self._stop.wait(2.0)
                    opened_gen = -1
                    continue
                self._set_error("")
            started = time.monotonic()
            ok, frame = cap.read()
            if not ok or frame is None:
                failures += 1
                if failures > 20:
                    self._set_error(f"{cam.name} stopped delivering frames. Reconnecting…")
                    cap.release()
                    cap = None
                    self._stop.wait(1.0)
                else:
                    self._stop.wait(0.05)
                continue
            failures = 0
            with self._lock:
                self._frame = frame
                self._frame_time = time.monotonic()
                self._frame_seq += 1
            with self._new_frame:
                self._new_frame.notify_all()
            self._stop.wait(max(0.0, period - (time.monotonic() - started)))
        if cap is not None:
            cap.release()
