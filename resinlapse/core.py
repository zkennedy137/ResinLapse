"""Application core shared by the desktop GUI and the web UI."""

from __future__ import annotations

import os
import re
import threading
import time
from pathlib import Path

import cv2

from . import video
from .camera import CameraManager
from .config import Config

SESSION_RE = re.compile(r"(?:resin|time)lapse_\d{8}_\d{6}(_\d+)?")
IMAGE_RE = re.compile(r"img_\d{6}\.jpg")
PARTIAL_SUFFIX = ".partial.mkv"


class Core:
    def __init__(self, config: Config | None = None, test_camera: bool = False):
        self.config = config or Config()
        self.cameras = CameraManager(include_test=test_camera)
        self.cameras.set_resolution(self.config.get("resolution"))
        self._lock = threading.Lock()
        self._phase = "idle"  # idle | capturing | encoding | verifying
        self._message = "Ready."
        self._session = ""
        self._session_dir: Path | None = None
        self._count = 0
        self._stop = threading.Event()
        self._worker: threading.Thread | None = None
        self.web = None  # WebServer, managed by apply_web_settings()
        self.web_error = ""

        cams = self.cameras.refresh()
        saved = self.config.get("camera_id")
        if not self.cameras.select(saved) and cams:
            self.cameras.select(cams[0].id)

    # ---- cameras ---------------------------------------------------------------
    def select_camera(self, camera_id: str) -> bool:
        if not self.cameras.select(camera_id):
            return False
        self.config.update(camera_id=camera_id)
        return True

    # ---- web UI ----------------------------------------------------------------
    def apply_web_settings(self) -> None:
        from .webui import WebServer

        enabled = self.config.get("webui_enabled")
        port = int(self.config.get("webui_port"))
        host = "0.0.0.0" if self.config.get("webui_lan") else "127.0.0.1"
        if self.web and (not enabled or self.web.port != port or self.web.host != host):
            self.web.stop()
            self.web = None
        self.web_error = ""
        if enabled and not self.web:
            try:
                self.web = WebServer(self, host, port)
            except OSError as exc:
                self.web_error = f"Web UI could not start on port {port}: {exc.strerror or exc}"

    # ---- time lapse ------------------------------------------------------------
    def output_dir(self) -> Path:
        return Path(self.config.get("output_dir")).expanduser()

    def state(self) -> dict:
        cam = self.cameras.current()
        with self._lock:
            return {
                "phase": self._phase,
                "message": self._message,
                "session": self._session,
                "count": self._count,
                "camera_id": cam.id if cam else "",
                "camera_error": self.cameras.error(),
                "interval": self.config.get("interval_seconds"),
                "output_dir": str(self.output_dir()),
            }

    def _set(self, phase: str | None = None, message: str | None = None) -> None:
        with self._lock:
            if phase is not None:
                self._phase = phase
            if message is not None:
                self._message = message

    def start(self) -> tuple[bool, str]:
        with self._lock:
            if self._phase != "idle":
                return False, "A time lapse is already in progress."
            if self.cameras.current() is None:
                return False, "No camera is selected."
            out = self.output_dir()
            name = base = time.strftime("resinlapse_%Y%m%d_%H%M%S")
            n = 1
            while (out / name).exists() or (out / f"{name}.mkv").exists():
                n += 1
                name = f"{base}_{n}"
            try:
                (out / name).mkdir(parents=True)
            except OSError as exc:
                return False, f"Cannot create {out / name}: {exc.strerror or exc}"
            self._session, self._session_dir, self._count = name, out / name, 0
            self._phase, self._message = "capturing", "Capturing…"
            self._stop.clear()
            self._worker = threading.Thread(
                target=self._run,
                args=(out / name, float(self.config.get("interval_seconds")), int(self.config.get("video_fps")), int(self.config.get("jpeg_quality"))),
                name="resinlapse",
                daemon=True,
            )
            self._worker.start()
        return True, "Started."

    def stop(self) -> tuple[bool, str]:
        with self._lock:
            if self._phase != "capturing":
                return False, "No capture is running."
        self._stop.set()
        return True, "Stopping…"

    def busy(self) -> bool:
        with self._lock:
            return self._phase != "idle"

    def shutdown(self) -> None:
        """Finish any running session (video is built and verified), then release everything."""
        self._stop.set()
        worker = self._worker
        if worker:
            worker.join()
        if self.web:
            self.web.stop()
        self.cameras.close()

    def _run(self, session_dir: Path, interval: float, fps: int, quality: int) -> None:
        next_shot = time.monotonic()
        count = 0
        while not self._stop.is_set():
            frame, _ = self.cameras.latest()
            if frame is None:
                self._set(message=f"Waiting for the camera… ({count} images so far)")
            else:
                ok, buf = cv2.imencode(".jpg", frame, [cv2.IMWRITE_JPEG_QUALITY, quality])
                try:
                    if not ok:
                        raise OSError("JPEG encoding failed")
                    # The counter only advances on success, so numbering never has gaps.
                    path = session_dir / video.image_name(count + 1)
                    tmp = path.with_suffix(".tmp")
                    tmp.write_bytes(buf.tobytes())
                    os.replace(tmp, path)
                    count += 1
                    with self._lock:
                        self._count = count
                        self._message = f"Capturing… {count} images"
                except OSError as exc:
                    self._set(message=f"Could not save image: {exc}")
            next_shot += interval
            now = time.monotonic()
            if next_shot < now:  # fell behind (slow disk, sleep/resume): don't burst
                next_shot = now
            self._stop.wait(next_shot - now)
        self._finish(session_dir, count, fps)

    def _finish(self, session_dir: Path, count: int, fps: int) -> None:
        final = session_dir.parent / f"{session_dir.name}.mkv"
        partial = session_dir.parent / f"{session_dir.name}{PARTIAL_SUFFIX}"
        try:
            if count == 0:
                _remove_session_images(session_dir)
                self._set("idle", "Stopped. No images were captured, so no video was made.")
                return
            self._set("encoding", f"Building video from {count} images…")
            video.encode(
                session_dir, count, fps, partial,
                crf=int(self.config.get("video_crf")),
                preset=str(self.config.get("video_preset")),
                max_height=int(self.config.get("video_max_height")),
            )
            self._set("verifying", "Verifying video…")
            ok, detail = video.verify(partial, count)
            if not ok:
                raise RuntimeError(f"verification failed — {detail}")
            os.replace(partial, final)
            # Only now, with a verified video in place, are the source images removed.
            _remove_session_images(session_dir)
            self._set("idle", f"Done: {final.name} ({detail}). Images deleted.")
        except Exception as exc:  # keep the images whenever anything goes wrong
            try:
                partial.unlink()
            except OSError:
                pass
            self._set("idle", f"Video not created: {exc}. The {count} images were kept in {session_dir}.")

    # ---- file listings (used by the web UI) ------------------------------------
    def list_images(self) -> list[dict]:
        items = []
        try:
            sessions = [d for d in self.output_dir().iterdir() if SESSION_RE.fullmatch(d.name) and d.is_dir()]
        except OSError:
            return items
        for d in sessions:
            try:
                for f in d.iterdir():
                    if IMAGE_RE.fullmatch(f.name):
                        st = f.stat()
                        items.append({"session": d.name, "name": f.name, "mtime": st.st_mtime, "size": st.st_size})
            except OSError:
                continue
        return items

    def list_videos(self) -> list[dict]:
        items = []
        try:
            for f in self.output_dir().iterdir():
                if f.suffix.lower() == ".mkv" and not f.name.endswith(PARTIAL_SUFFIX) and f.is_file():
                    st = f.stat()
                    items.append({"name": f.name, "mtime": st.st_mtime, "size": st.st_size})
        except OSError:
            pass
        items.sort(key=lambda v: v["mtime"], reverse=True)
        return items

    def image_path(self, session: str, name: str) -> Path | None:
        if SESSION_RE.fullmatch(session) and IMAGE_RE.fullmatch(name):
            p = self.output_dir() / session / name
            if p.is_file():
                return p
        return None

    def video_path(self, name: str) -> Path | None:
        if name != os.path.basename(name) or "\\" in name or not name.lower().endswith(".mkv") or name.endswith(PARTIAL_SUFFIX):
            return None
        p = self.output_dir() / name
        return p if p.is_file() else None


def _remove_session_images(session_dir: Path) -> None:
    """Delete only files this app wrote; the folder goes too if nothing else is in it."""
    try:
        for f in session_dir.iterdir():
            if IMAGE_RE.fullmatch(f.name) or (f.suffix == ".tmp" and f.stem.startswith("img_")):
                f.unlink()
        session_dir.rmdir()
    except OSError:
        pass
