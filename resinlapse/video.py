"""Build the MKV from a numbered image sequence and verify the result."""

from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np

IMAGE_PATTERN = "img_%06d.jpg"


def image_name(n: int) -> str:
    return IMAGE_PATTERN % n


def find_ffmpeg() -> str | None:
    exe = shutil.which("ffmpeg")
    if exe:
        return exe
    try:
        import imageio_ffmpeg

        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return None


def read_image(path: Path):
    """cv2.imread that also works with non-ASCII paths on Windows."""
    try:
        return cv2.imdecode(np.fromfile(str(path), dtype=np.uint8), cv2.IMREAD_COLOR)
    except (OSError, ValueError):
        return None


def _last_line(text: str) -> str:
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    return lines[-1][:300] if lines else ""


def _run(cmd: list[str]) -> subprocess.CompletedProcess:
    flags = subprocess.CREATE_NO_WINDOW if sys.platform == "win32" else 0
    return subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace", creationflags=flags)


def _target_size(w: int, h: int, max_height: int) -> tuple[int, int]:
    """Even output dimensions, optionally scaled down so height <= max_height."""
    if max_height and h > max_height:
        w = round(w * max_height / h)
        h = max_height
    return w - w % 2, h - h % 2  # H.264 needs even dimensions


def encode(session_dir: Path, count: int, fps: int, out_path: Path,
           crf: int = 23, preset: str = "medium", max_height: int = 0) -> None:
    """Encode img_000001..img_<count> into out_path. Raises RuntimeError on failure.

    crf controls compression: higher = smaller file, lower quality (18 near-lossless,
    23 balanced, 28 small, 32 smallest). max_height > 0 downscales to shrink further.
    """
    first = read_image(session_dir / image_name(1))
    if first is None:
        raise RuntimeError("The first image could not be read.")
    src_h, src_w = first.shape[:2]
    w, h = _target_size(src_w, src_h, max_height)
    crf = max(0, min(51, int(crf)))

    ffmpeg = find_ffmpeg()
    if ffmpeg:
        pattern = str(session_dir).replace("%", "%%") + "/" + IMAGE_PATTERN
        result = _run([
            ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
            "-framerate", str(fps), "-start_number", "1", "-i", pattern,
            "-frames:v", str(count),
            "-vf", f"scale={w}:{h}:flags=lanczos",
            "-c:v", "libx264", "-preset", str(preset), "-crf", str(crf), "-pix_fmt", "yuv420p",
            "-f", "matroska", str(out_path),
        ])
        if result.returncode != 0:
            raise RuntimeError("ffmpeg failed: " + (_last_line(result.stderr) or f"exit code {result.returncode}"))
        return

    # No ffmpeg anywhere: fall back to OpenCV's built-in writer (CRF not available,
    # but downscaling still shrinks the file).
    writer = cv2.VideoWriter(str(out_path), cv2.VideoWriter_fourcc(*"mp4v"), float(fps), (w, h))
    if not writer.isOpened():
        raise RuntimeError("No video encoder is available (ffmpeg not found and OpenCV could not open a writer).")
    try:
        for n in range(1, count + 1):
            img = read_image(session_dir / image_name(n))
            if img is None:
                raise RuntimeError(f"{image_name(n)} could not be read.")
            if img.shape[1] != w or img.shape[0] != h:
                img = cv2.resize(img, (w, h))
            writer.write(img)
    finally:
        writer.release()


def verify(path: Path, expected_frames: int) -> tuple[bool, str]:
    """Fully decode the video and confirm every captured image made it in."""
    try:
        if path.stat().st_size == 0:
            return False, "the video file is empty"
    except OSError:
        return False, "the video file was not created"

    ffmpeg = find_ffmpeg()
    if ffmpeg:
        # Strict decode of the whole file; any corruption is reported as an error.
        result = _run([ffmpeg, "-hide_banner", "-v", "error", "-xerror", "-i", str(path), "-map", "0:v:0", "-f", "null", "-"])
        if result.returncode != 0 or result.stderr.strip():
            return False, "decode check failed: " + (_last_line(result.stderr) or f"exit code {result.returncode}")

    cap = cv2.VideoCapture(str(path))
    if not cap.isOpened():
        return False, "the video file cannot be opened"
    frames = 0
    try:
        while True:
            ok, frame = cap.read()
            if not ok:
                break
            if frame is None or frame.size == 0:
                return False, f"frame {frames + 1} is empty"
            frames += 1
    finally:
        cap.release()
    if frames != expected_frames:
        return False, f"the video has {frames} frames but {expected_frames} images were captured"
    return True, f"{frames} frames verified"
