"""Entry point: `python -m resinlapse` (GUI) or `python -m resinlapse --headless` (web UI only)."""

from __future__ import annotations

import argparse
import signal
import sys
import threading


def main() -> int:
    parser = argparse.ArgumentParser(prog="resinlapse", description="Webcam time-lapse recorder.")
    parser.add_argument("--headless", action="store_true", help="no window; run the web UI only (for machines without a display)")
    parser.add_argument("--port", type=int, help="web UI port for --headless (default: the saved setting, initially 8080)")
    parser.add_argument("--lan", action="store_true", help="with --headless, let other devices on the network connect")
    parser.add_argument("--test-camera", action="store_true", help="add a synthetic test-pattern camera")
    args = parser.parse_args()

    if not args.headless:
        from .gui import run

        return run(test_camera=args.test_camera)

    from .core import Core

    core = Core(test_camera=args.test_camera)
    changes = {"webui_enabled": True}
    if args.port:
        changes["webui_port"] = args.port
    if args.lan:
        changes["webui_lan"] = True
    core.config.update(**changes)
    core.apply_web_settings()
    if core.web_error:
        print(core.web_error, file=sys.stderr)
        core.shutdown()
        return 1
    print(f"ResinLapse web UI: http://localhost:{core.web.port}  (Ctrl+C to quit)", flush=True)
    done = threading.Event()
    signal.signal(signal.SIGINT, lambda *_: done.set())
    signal.signal(signal.SIGTERM, lambda *_: done.set())
    while not done.wait(0.5):
        pass
    print("Shutting down (finishing any video in progress)…", flush=True)
    core.shutdown()
    return 0


if __name__ == "__main__":
    sys.exit(main())
