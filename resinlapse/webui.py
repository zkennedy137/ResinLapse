"""Optional web UI: live MJPEG feed, camera selection, image sidebar, video list."""

from __future__ import annotations

import json
import shutil
import threading
from collections import OrderedDict
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlsplit

import cv2

from . import video
from .web_page import PAGE

BOUNDARY = "frame"
THUMB_WIDTH = 320
THUMB_CACHE_SIZE = 600


class WebServer:
    def __init__(self, core, host: str, port: int):
        self.core, self.host, self.port = core, host, port
        self.stopping = threading.Event()
        self._thumbs: OrderedDict[tuple, bytes] = OrderedDict()
        self._thumb_lock = threading.Lock()
        handler = type("Handler", (_Handler,), {"web": self})
        self.httpd = ThreadingHTTPServer((host, port), handler)
        self.httpd.daemon_threads = True
        threading.Thread(target=self.httpd.serve_forever, name="webui", daemon=True).start()

    def stop(self) -> None:
        self.stopping.set()
        self.httpd.shutdown()
        self.httpd.server_close()

    def thumbnail(self, session: str, name: str) -> bytes | None:
        path = self.core.image_path(session, name)
        if path is None:
            return None
        key = (str(path), path.stat().st_mtime_ns)
        with self._thumb_lock:
            if key in self._thumbs:
                self._thumbs.move_to_end(key)
                return self._thumbs[key]
        img = video.read_image(path)
        if img is None:
            return None
        h, w = img.shape[:2]
        if w > THUMB_WIDTH:
            img = cv2.resize(img, (THUMB_WIDTH, max(1, round(h * THUMB_WIDTH / w))), interpolation=cv2.INTER_AREA)
        ok, buf = cv2.imencode(".jpg", img, [cv2.IMWRITE_JPEG_QUALITY, 75])
        if not ok:
            return None
        data = buf.tobytes()
        with self._thumb_lock:
            self._thumbs[key] = data
            while len(self._thumbs) > THUMB_CACHE_SIZE:
                self._thumbs.popitem(last=False)
        return data


class _Handler(BaseHTTPRequestHandler):
    web: WebServer
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    # ---- helpers ---------------------------------------------------------------
    def _send(self, code: int, body: bytes, ctype: str, cache: str = "no-store") -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", cache)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _json(self, obj, code: int = 200) -> None:
        self._send(code, json.dumps(obj).encode(), "application/json")

    def _not_found(self) -> None:
        self._json({"ok": False, "message": "Not found"}, 404)

    def _host_ok(self) -> bool:
        """In this-computer-only mode, reject requests addressed to any other name
        (stops other websites reaching the camera through DNS rebinding)."""
        if self.web.host != "127.0.0.1":
            return True
        host = (self.headers.get("Host") or "").rsplit(":", 1)[0].lower()
        return host in ("localhost", "127.0.0.1")

    def _state(self, refresh: bool = False) -> dict:
        core = self.web.core
        cams = core.cameras.refresh() if refresh else core.cameras.cameras()
        state = core.state()
        state["cameras"] = [c.as_dict() for c in cams]
        return state

    # ---- routes ----------------------------------------------------------------
    def do_GET(self) -> None:
        if not self._host_ok():
            return self._json({"ok": False, "message": "Forbidden"}, 403)
        url = urlsplit(self.path)
        parts = [unquote(p) for p in url.path.split("/") if p]
        core = self.web.core
        if not parts:
            return self._send(200, PAGE.encode(), "text/html; charset=utf-8")
        if parts == ["stream.mjpg"]:
            return self._stream()
        if parts == ["api", "state"]:
            return self._json(self._state("refresh" in parse_qs(url.query)))
        if parts == ["api", "images"]:
            return self._json(core.list_images())
        if parts == ["api", "videos"]:
            return self._json(core.list_videos())
        if len(parts) == 3 and parts[0] == "thumb":
            data = self.web.thumbnail(parts[1], parts[2])
            return self._send(200, data, "image/jpeg", "max-age=86400") if data else self._not_found()
        if len(parts) == 3 and parts[0] == "img":
            return self._file(core.image_path(parts[1], parts[2]), "image/jpeg")
        if len(parts) == 2 and parts[0] == "video":
            return self._file(core.video_path(parts[1]), "video/x-matroska", download=parts[1])
        self._not_found()

    do_HEAD = do_GET

    def do_POST(self) -> None:
        if not self._host_ok():
            return self._json({"ok": False, "message": "Forbidden"}, 403)
        # Requiring JSON keeps other websites from triggering actions with a plain form post.
        if (self.headers.get("Content-Type") or "").split(";")[0].strip().lower() != "application/json":
            return self._json({"ok": False, "message": "Expected application/json"}, 415)
        try:
            length = int(self.headers.get("Content-Length") or 0)
            body = json.loads(self.rfile.read(length) or b"{}") if 0 <= length <= 65536 else None
        except ValueError:
            body = None
        if not isinstance(body, dict):
            return self._json({"ok": False, "message": "Bad request"}, 400)
        core = self.web.core
        path = urlsplit(self.path).path
        if path == "/api/camera":
            ok = core.select_camera(str(body.get("id", "")))
            return self._json({"ok": ok, "message": "" if ok else "Unknown camera."})
        if path == "/api/start":
            ok, msg = core.start()
            return self._json({"ok": ok, "message": msg})
        if path == "/api/stop":
            ok, msg = core.stop()
            return self._json({"ok": ok, "message": msg})
        self._not_found()

    def _file(self, path, ctype: str, download: str | None = None) -> None:
        if path is None:
            return self._not_found()
        try:
            with open(path, "rb") as f:
                size = path.stat().st_size
                self.send_response(200)
                self.send_header("Content-Type", ctype)
                self.send_header("Content-Length", str(size))
                self.send_header("Cache-Control", "no-store")
                self.send_header("X-Content-Type-Options", "nosniff")
                if download:
                    safe = download.replace('"', "")
                    self.send_header("Content-Disposition", f'attachment; filename="{safe}"')
                self.end_headers()
                if self.command != "HEAD":
                    shutil.copyfileobj(f, self.wfile)
        except OSError:
            self.close_connection = True

    def _stream(self) -> None:
        self.send_response(200)
        self.send_header("Content-Type", f"multipart/x-mixed-replace; boundary={BOUNDARY}")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        if self.command == "HEAD":
            return
        cams = self.web.core.cameras
        last = -1
        try:
            while not self.web.stopping.is_set():
                cams.wait_for_frame(last, timeout=1.0)
                jpeg, seq = cams.latest_jpeg()
                if jpeg is None or seq == last:
                    continue
                last = seq
                self.wfile.write(
                    f"--{BOUNDARY}\r\nContent-Type: image/jpeg\r\nContent-Length: {len(jpeg)}\r\n\r\n".encode() + jpeg + b"\r\n"
                )
        except OSError:
            pass  # viewer went away
