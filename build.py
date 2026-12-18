#!/usr/bin/env python3
"""Build the standalone ResinLapse app for the operating system this is run on.

    python build.py                 # build for this OS and CPU
    python build.py --universal     # macOS only: one app for Apple silicon + Intel
    python build.py --no-venv       # use the current Python environment as-is
    python build.py --no-archive    # skip the .zip / .tar.xz

Result: dist/ResinLapse/ (Windows, Linux) or dist/ResinLapse.app (macOS), plus an
archive named dist/ResinLapse-<os>-<arch>.<zip|tar.xz>.

PyInstaller cannot cross-compile: run this once on each operating system you
want an app for. Only the Python standard library is needed to start it.
"""

from __future__ import annotations

import argparse
import platform
import shutil
import subprocess
import sys
import tarfile
import venv
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DIST = ROOT / "dist"
VENV = ROOT / ".venv-build"


def detect() -> tuple[str, str]:
    """(os name, cpu name) used for messages and the archive file name."""
    if sys.platform == "win32":
        os_name = "windows"
    elif sys.platform == "darwin":
        os_name = "macos"
    elif sys.platform.startswith("linux"):
        os_name = "linux"
    else:
        sys.exit(f"Unsupported operating system: {sys.platform}. ResinLapse builds on Windows, macOS and Linux.")
    machine = platform.machine().lower()
    arch = {"amd64": "x86_64", "x64": "x86_64", "aarch64": "arm64"}.get(machine, machine)
    return os_name, arch


def run(cmd: list[str], **kwargs) -> None:
    print("\n>", " ".join(str(c) for c in cmd), flush=True)
    result = subprocess.run(cmd, cwd=ROOT, **kwargs)
    if result.returncode != 0:
        sys.exit(f"\nBuild failed: the command above exited with code {result.returncode}.")


def build_python(use_venv: bool) -> str:
    """The interpreter to build with, with the app's dependencies and PyInstaller installed."""
    if not use_venv:
        python = sys.executable
    else:
        if not VENV.exists():
            print(f"Creating build environment in {VENV.name}/ …", flush=True)
            venv.create(VENV, with_pip=True)
        python = str(VENV / ("Scripts/python.exe" if sys.platform == "win32" else "bin/python"))
    run([python, "-m", "pip", "install", "--upgrade", "pip"])
    run([python, "-m", "pip", "install", "-r", "requirements.txt", "pyinstaller"])
    return python


def archive(os_name: str, arch: str) -> Path:
    base = DIST / f"ResinLapse-{os_name}-{arch}"
    if os_name == "macos":
        # ditto keeps the symlinks and permissions inside the .app; a plain zip breaks them.
        out = base.with_name(base.name + ".zip")
        out.unlink(missing_ok=True)
        run(["ditto", "-c", "-k", "--keepParent", str(DIST / "ResinLapse.app"), str(out)])
    elif os_name == "windows":
        out = Path(shutil.make_archive(str(base), "zip", root_dir=DIST, base_dir="ResinLapse"))
    else:
        out = base.with_name(base.name + ".tar.xz")
        with tarfile.open(out, "w:xz") as tar:
            tar.add(DIST / "ResinLapse", arcname="ResinLapse")
    return out


def main() -> None:
    parser = argparse.ArgumentParser(description="Build the standalone ResinLapse app for this operating system.")
    parser.add_argument("--universal", action="store_true", help="macOS only: build one app for Apple silicon and Intel")
    parser.add_argument("--no-venv", action="store_true", help="build with the current Python environment instead of .venv-build")
    parser.add_argument("--no-archive", action="store_true", help="do not create the .zip / .tar.xz")
    args = parser.parse_args()

    if sys.version_info < (3, 10):
        sys.exit(f"Python 3.10 or newer is required (this is {platform.python_version()}).")
    os_name, arch = detect()
    if args.universal and os_name != "macos":
        sys.exit("--universal only applies to macOS.")
    if args.universal:
        arch = "universal2"
    print(f"Building ResinLapse for {os_name} ({arch}) with Python {platform.python_version()}", flush=True)

    for old in (DIST / "ResinLapse", DIST / "ResinLapse.app"):
        shutil.rmtree(old, ignore_errors=True)

    if args.universal:
        # Needs merged numpy/OpenCV wheels; the shell script handles that in its own environment.
        import os

        run(["bash", "scripts/build_macos_universal.sh"], env={**os.environ, "PYTHON": sys.executable})
    else:
        python = build_python(use_venv=not args.no_venv)
        run([python, "-m", "PyInstaller", "--noconfirm", "--distpath", str(DIST), "--workpath", str(ROOT / "build"), "ResinLapse.spec"])

    app = DIST / ("ResinLapse.app" if os_name == "macos" else "ResinLapse")
    if not app.exists():
        sys.exit(f"Build finished but {app} is missing.")
    print(f"\nApp:     {app}")
    if not args.no_archive:
        print("Creating archive …", flush=True)
        print(f"Archive: {archive(os_name, arch)}")
    launcher = {"windows": app / "ResinLapse.exe", "macos": app, "linux": app / "ResinLapse"}[os_name]
    print(f"Run it:  {'open ' if os_name == 'macos' else ''}{launcher}")


if __name__ == "__main__":
    main()
