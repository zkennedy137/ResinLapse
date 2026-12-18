#!/usr/bin/env python3
"""Build per-OS release bundles for ResinLapse into dist/release/.

Each desktop bundle carries the full source, that OS's build launcher, and a
BUILD.txt naming the exact command to run. The iOS bundle carries the signed
.ipa and install instructions. Run from anywhere:  python scripts/package_releases.py
"""
from __future__ import annotations

import os
import shutil
import tarfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "dist" / "release"

# Source every desktop build needs, regardless of OS.
COMMON = [
    "resinlapse",        # the package (includes assets/)
    "run.py",
    "ResinLapse.spec",
    "build.py",
    "requirements.txt",
    "README.md",
]

# Per-OS: extra files to include, and the exact build command for BUILD.txt.
TARGETS = {
    "macos": {
        "extra": ["build.command", "build.sh", "scripts/build_macos_universal.sh"],
        "fmt": "zip",
        "build": [
            "Double-click build.command in Finder.",
            "  (or in Terminal, from this folder:  ./build.command )",
            "",
            "If macOS blocks the downloaded file, right-click build.command -> Open once,",
            "or run:  xattr -d com.apple.quarantine build.command",
            "",
            "Result: dist/ResinLapse.app  (+ dist/ResinLapse-macos-<arch>.zip)",
            "For one app covering Apple silicon and Intel:  ./build.command --universal",
        ],
    },
    "windows": {
        "extra": ["build.bat"],
        "fmt": "zip",
        "build": [
            "Double-click build.bat  (or run it in a Command Prompt from this folder).",
            "",
            "Result: dist\\ResinLapse\\ResinLapse.exe  (+ dist\\ResinLapse-windows-<arch>.zip)",
        ],
    },
    "linux": {
        "extra": ["build.sh"],
        "fmt": "tar.gz",
        "build": [
            "From this folder, run:  bash build.sh",
            "",
            "Result: dist/ResinLapse/ResinLapse  (+ dist/ResinLapse-linux-<arch>.tar.xz)",
        ],
    },
}

BUILD_HEADER = [
    "ResinLapse - build instructions ({os})",
    "=======================================",
    "",
    "Needs Python 3.10+ and an internet connection (the launcher installs build",
    "dependencies into its own .venv-build, and offers to install Python if missing).",
    "",
]


def copy_into(stage: Path, rel: str) -> None:
    src = ROOT / rel
    dst = stage / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.is_dir():
        shutil.copytree(src, dst, ignore=shutil.ignore_patterns(
            "__pycache__", "*.pyc", ".DS_Store"))
    else:
        shutil.copy2(src, dst)


def make_desktop(os_name: str, spec: dict) -> Path:
    stage = OUT / f"stage-{os_name}" / "ResinLapse"
    if stage.parent.exists():
        shutil.rmtree(stage.parent)
    stage.mkdir(parents=True)
    for rel in COMMON + spec["extra"]:
        copy_into(stage, rel)
    lines = [h.format(os=os_name) for h in BUILD_HEADER] + spec["build"] + [""]
    (stage / "BUILD.txt").write_text("\n".join(lines))

    base = OUT / f"ResinLapse-{os_name}"
    if spec["fmt"] == "zip":
        out = base.with_suffix(".zip")
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            for p in sorted(stage.rglob("*")):
                if p.is_file():
                    zi = zipfile.ZipInfo(str(p.relative_to(stage.parent)))
                    zi.compress_type = zipfile.ZIP_DEFLATED
                    # preserve the executable bit (matters for build.command / .sh)
                    mode = p.stat().st_mode
                    zi.external_attr = (mode & 0xFFFF) << 16
                    z.writestr(zi, p.read_bytes())
    else:
        out = Path(str(base) + ".tar.gz")
        with tarfile.open(out, "w:gz") as t:
            t.add(stage, arcname="ResinLapse")
    shutil.rmtree(stage.parent)
    return out


def make_ios() -> Path | None:
    ipa = ROOT / "ios" / "build-objc" / "ResinLapse.ipa"
    if not ipa.exists():
        print("iOS: no built .ipa found, skipping (build it with ios/build_objc.sh)")
        return None
    stage = OUT / "stage-ios" / "ResinLapse-iOS"
    if stage.parent.exists():
        shutil.rmtree(stage.parent)
    stage.mkdir(parents=True)
    shutil.copy2(ipa, stage / "ResinLapse.ipa")
    (stage / "INSTALL.txt").write_text(
        "ResinLapse for iPhone/iPad - install\n"
        "====================================\n\n"
        "Signed for the device(s) in the development provisioning profile.\n\n"
        "Easiest: on the device, open the over-the-air install page in Safari:\n"
        "    https://example.com/resinlapse/\n\n"
        "Or from a computer with libimobiledevice:\n"
        "    ideviceinstaller -i ResinLapse.ipa\n\n"
        "Or with Sideloadly / AltStore / TrollStore, pointed at ResinLapse.ipa.\n\n"
        "To rebuild from source on Linux/macOS:  cd ios && ./build_objc.sh\n")
    out = OUT / "ResinLapse-iOS.zip"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for p in sorted(stage.rglob("*")):
            if p.is_file():
                z.write(p, p.relative_to(stage.parent))
    shutil.rmtree(stage.parent)
    return out


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    made = []
    for os_name, spec in TARGETS.items():
        made.append(make_desktop(os_name, spec))
    ios = make_ios()
    if ios:
        made.append(ios)
    print("\nRelease bundles in", OUT)
    for p in made:
        print(f"  {p.name:28} {p.stat().st_size // 1024:6d} KB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
