#!/bin/bash
# Build a universal2 (Apple silicon + Intel) ResinLapse.app.
#
# NOTE: written on Linux and NOT yet run on a Mac. Treat it as a starting point.
#
# Requires the universal2 Python from python.org (not Homebrew, which is single-arch).
# PySide6 ships universal2 wheels, but numpy and OpenCV ship one wheel per architecture,
# so this script downloads both and merges them with delocate before building.
set -euo pipefail
cd "$(dirname "$0")/.."

PY="${PYTHON:-python3}"
"$PY" -c 'import sysconfig,sys; sys.exit("Need a universal2 Python from python.org") if "universal2" not in sysconfig.get_platform() else 0'

"$PY" -m venv .venv-universal
source .venv-universal/bin/activate
pip install --upgrade pip delocate pyinstaller

W=build/wheels
rm -rf "$W" && mkdir -p "$W/arm64" "$W/x86_64" "$W/fat"
PYVER=$(python -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')
for arch in arm64 x86_64; do
  platforms=()
  for v in 10_13 10_15 11_0 12_0 13_0 14_0; do platforms+=(--platform "macosx_${v}_${arch}"); done
  pip download --only-binary=:all: --no-deps --python-version "$PYVER" "${platforms[@]}" \
      -d "$W/$arch" numpy opencv-python-headless imageio-ffmpeg
done

for pkg in numpy opencv_python_headless; do
  delocate-merge "$W"/arm64/${pkg}-*.whl "$W"/x86_64/${pkg}-*.whl -w "$W/fat"
done
pip install "$W"/fat/*.whl
pip install PySide6 cv2-enumerate-cameras

# imageio-ffmpeg picks its binary by architecture at run time, so ship both.
pip install --no-deps "$W"/arm64/imageio_ffmpeg-*.whl
BIN_DIR=$(python -c 'import imageio_ffmpeg, os; print(os.path.join(os.path.dirname(imageio_ffmpeg.__file__), "binaries"))')
unzip -o -j "$W"/x86_64/imageio_ffmpeg-*.whl 'imageio_ffmpeg/binaries/ffmpeg-*' -d "$BIN_DIR"
chmod +x "$BIN_DIR"/ffmpeg-*

RESINLAPSE_ARCH=universal2 python -m PyInstaller --noconfirm ResinLapse.spec
lipo -archs dist/ResinLapse.app/Contents/MacOS/ResinLapse
echo "Built dist/ResinLapse.app"
