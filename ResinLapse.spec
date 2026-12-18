# PyInstaller spec. Build with:  python -m PyInstaller --noconfirm ResinLapse.spec
# macOS: set RESINLAPSE_ARCH=universal2 (or arm64 / x86_64) to choose the architecture.
import os
import sys

from PyInstaller.utils.hooks import collect_data_files, collect_submodules

datas = collect_data_files("imageio_ffmpeg")  # the bundled ffmpeg binary
hiddenimports = []
if not sys.platform.startswith("linux"):
    hiddenimports += collect_submodules("cv2_enumerate_cameras")

a = Analysis(["run.py"], datas=datas, hiddenimports=hiddenimports,
             excludes=["tkinter", "PySide6.QtWebEngineCore", "PySide6.QtWebEngineWidgets", "PySide6.QtQml", "PySide6.QtQuick"])
pyz = PYZ(a.pure)
exe = EXE(pyz, a.scripts, [], exclude_binaries=True, name="ResinLapse", console=False,
          target_arch=os.environ.get("RESINLAPSE_ARCH") or None)
coll = COLLECT(exe, a.binaries, a.datas, name="ResinLapse")

if sys.platform == "darwin":
    app = BUNDLE(coll, name="ResinLapse.app", bundle_identifier="local.resinlapse.app",
                 info_plist={
                     "NSCameraUsageDescription": "ResinLapse uses the camera to show a live preview and record time-lapse images.",
                     "NSHighResolutionCapable": True,
                 })
