<p align="center">
  <img src="icon.png" alt="ResinLapse icon" width="160">
</p>

<h1 align="center">ResinLapse</h1>

<p align="center">Webcam time-lapse recorder for macOS, Windows and Linux, with a desktop GUI and an optional web UI.</p>

## Run from source

Python 3.10 or newer.

```
python -m venv .venv
.venv/bin/pip install -r requirements.txt        # Windows: .venv\Scripts\pip
.venv/bin/python -m resinlapse
```

Other ways to start it:

| Command | What it does |
| --- | --- |
| `python -m resinlapse --headless` | No window, web UI only (for a machine without a display). Add `--port N` and `--lan`. |
| `python -m resinlapse --test-camera` | Adds a synthetic "Test pattern" camera so you can try it without hardware. |

## How it works

1. Pick a camera, a folder, a capture interval and a video frame rate, then press **Start time lapse**.
2. Images are written to `<folder>/resinlapse_<date>_<time>/img_000001.jpg …`.
3. **Stop and build video** encodes them to `<folder>/resinlapse_<date>_<time>.mkv` (H.264).
4. The video is then checked automatically: the whole file is decoded with ffmpeg in strict mode, and the
   decoded frame count must equal the number of images captured.
5. Only if that check passes are the images deleted. If encoding or the check fails, the bad video is
   removed, the images stay where they are, and the status line says why.

Quitting while recording stops the capture and builds the video first.

## Web UI

Turn it on in **Settings → Web UI**. The port defaults to 8080. It shows the live feed, the same camera
menu as the desktop app, start/stop, the list of finished MKV files below the feed, and a collapsible
sidebar of captured images on the right (sort by newest, oldest or name).

By default only this computer can open it (`http://localhost:8080`). **Allow other devices on my network
to connect** opens it to your network; there is no password, so anyone on that network can view the
camera and start or stop a recording.

## Cameras

The list contains every camera the app is allowed to open; **Refresh** rescans after plugging one in.

- **Linux:** your user needs access to `/dev/video*` (usually membership of the `video` group).
- **macOS:** the first launch asks for camera access. If it was denied, enable it in System Settings →
  Privacy & Security → Camera. When running from source, the permission belongs to your terminal app.
- **Windows:** camera access for desktop apps must be on in Settings → Privacy & security → Camera.

## Build a standalone app

| System | Command |
| --- | --- |
| macOS | double-click `build.command` (or run `./build.command`) |
| Windows | run `build.bat` (or double-click it) |
| Linux | `bash build.sh` |

These launchers look for Python 3.10 or newer. If there is none, they offer to install it — on macOS and
Windows the official installer from python.org (signature checked before it runs), on Linux through
the system package manager — and ask before installing anything. Then they run `build.py`. If you
already have Python, `python build.py` does the same thing directly.

`build.py` checks which operating system it is running on, sets up its own build environment
(`.venv-build/`), and produces:

| System | App | Archive |
| --- | --- | --- |
| Windows | `dist/ResinLapse/ResinLapse.exe` | `dist/ResinLapse-windows-<arch>.zip` |
| macOS | `dist/ResinLapse.app` | `dist/ResinLapse-macos-<arch>.zip` |
| Linux | `dist/ResinLapse/ResinLapse` | `dist/ResinLapse-linux-<arch>.tar.xz` |

It builds for the system it runs on; PyInstaller cannot cross-compile, so run it once on each system
you want an app for. `.github/workflows/build.yml` does that on GitHub's Windows, macOS and Linux
machines.

Options: `--no-venv` (use the current Python environment), `--no-archive` (skip the archive), and on
macOS `--universal` for one app covering Apple silicon and Intel. `--universal` needs the universal2
Python from python.org, because numpy and OpenCV publish one wheel per architecture and have to be
merged first (`scripts/build_macos_universal.sh`).

## Settings file

- Linux: `~/.config/ResinLapse/settings.json`
- macOS: `~/Library/Application Support/ResinLapse/settings.json`
- Windows: `%APPDATA%\ResinLapse\settings.json`
