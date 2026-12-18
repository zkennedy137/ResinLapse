# PyInstaller spec. Build with:  python -m PyInstaller --noconfirm ResinLapse.spec
# macOS: set RESINLAPSE_ARCH=universal2 (or arm64 / x86_64) to choose the architecture.
import os
import sys

from PyInstaller.utils.hooks import collect_data_files, collect_submodules

datas = collect_data_files("imageio_ffmpeg")  # the bundled ffmpeg binary
datas += [("resinlapse/assets/icon.png", "resinlapse/assets")]  # app icon for the window
hiddenimports = []
if not sys.platform.startswith("linux"):
    hiddenimports += collect_submodules("cv2_enumerate_cameras")

# Per-OS executable icon (optional; ignored if the file is missing).
exe_icon = None
if sys.platform == "win32" and os.path.exists("resinlapse/assets/icon.ico"):
    exe_icon = "resinlapse/assets/icon.ico"
elif sys.platform == "darwin" and os.path.exists("resinlapse/assets/icon.icns"):
    exe_icon = "resinlapse/assets/icon.icns"

a = Analysis(["run.py"], datas=datas, hiddenimports=hiddenimports,
             excludes=["tkinter", "PySide6.QtWebEngineCore", "PySide6.QtWebEngineWidgets", "PySide6.QtQml", "PySide6.QtQuick"])
pyz = PYZ(a.pure)
exe = EXE(pyz, a.scripts, [], exclude_binaries=True, name="ResinLapse", console=False,
          icon=exe_icon, target_arch=os.environ.get("RESINLAPSE_ARCH") or None)
coll = COLLECT(exe, a.binaries, a.datas, name="ResinLapse")

if sys.platform == "darwin":
    app = BUNDLE(coll, name="ResinLapse.app", bundle_identifier="local.resinlapse.app",
                 icon="resinlapse/assets/icon.icns" if os.path.exists("resinlapse/assets/icon.icns") else None,
                 info_plist={
                     "NSCameraUsageDescription": "ResinLapse uses the camera to show a live preview and record time-lapse images.",
                     "NSHighResolutionCapable": True,
                 })
