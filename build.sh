#!/bin/bash
# Build ResinLapse on macOS or Linux. Finds Python 3.10+, offers to install it if
# it is missing, then hands over to build.py.
#
#     bash build.sh              # same options as build.py, e.g. --universal
#     bash build.sh --yes        # install Python without asking first
set -u
cd "$(dirname "$0")" || exit 1

PY_VERSION=3.13.11   # installed on macOS when no suitable Python is found
PY_SERIES=3.13
MAC_PKG_URL="https://www.python.org/ftp/python/${PY_VERSION}/python-${PY_VERSION}-macos11.pkg"

ASSUME_YES=0
ARGS=()
for arg in "$@"; do
  if [ "$arg" = "--yes" ] || [ "$arg" = "-y" ]; then ASSUME_YES=1; else ARGS+=("$arg"); fi
done

OS=$(uname -s)

# A usable Python is 3.10+ and able to create virtual environments.
usable() {
  "$1" -c 'import sys, venv, ensurepip; sys.exit(0 if sys.version_info >= (3, 10) else 1)' >/dev/null 2>&1
}

find_python() {
  local c path
  for c in python3.14 python3.13 python3.12 python3.11 python3.10 python3 python \
           "/Library/Frameworks/Python.framework/Versions/${PY_SERIES}/bin/python3" \
           /Library/Frameworks/Python.framework/Versions/Current/bin/python3 \
           /opt/homebrew/bin/python3 /usr/local/bin/python3; do
    path=$(command -v "$c" 2>/dev/null) || continue
    # On macOS, /usr/bin/python3 is either Apple's old 3.9 or a stub that pops up
    # an "install developer tools" dialog. Never run it.
    if [ "$OS" = "Darwin" ] && [ "$path" = "/usr/bin/python3" ]; then continue; fi
    if usable "$path"; then echo "$path"; return 0; fi
  done
  return 1
}

confirm() {
  [ "$ASSUME_YES" = 1 ] && return 0
  local reply
  printf '%s [y/N] ' "$1"
  read -r reply || return 1
  case "$reply" in [yY]|[yY][eE][sS]) return 0 ;; *) return 1 ;; esac
}

install_python_macos() {
  echo "This will download Python ${PY_VERSION} from python.org (about 70 MB) and install it."
  echo "macOS will ask for your password to run the installer."
  confirm "Install Python ${PY_VERSION} now?" || return 1
  local tmp pkg
  tmp=$(mktemp -d) || return 1
  pkg="$tmp/python-${PY_VERSION}.pkg"
  echo "Downloading ${MAC_PKG_URL} …"
  curl -fL --progress-bar -o "$pkg" "$MAC_PKG_URL" || { echo "Download failed."; rm -rf "$tmp"; return 1; }
  # Only install a package that Apple's tools confirm is signed by the Python Software Foundation.
  if ! pkgutil --check-signature "$pkg" | grep -q "Python Software Foundation"; then
    echo "The downloaded installer is not signed by the Python Software Foundation. Not installing it."
    rm -rf "$tmp"; return 1
  fi
  sudo installer -pkg "$pkg" -target / || { echo "The installer failed."; rm -rf "$tmp"; return 1; }
  rm -rf "$tmp"
}

install_python_linux() {
  local cmd
  if command -v apt-get >/dev/null 2>&1; then
    cmd="apt-get install -y python3 python3-venv python3-pip binutils"
  elif command -v dnf >/dev/null 2>&1; then
    cmd="dnf install -y python3 python3-pip binutils"
  elif command -v pacman >/dev/null 2>&1; then
    cmd="pacman -S --needed --noconfirm python python-pip binutils"
  elif command -v zypper >/dev/null 2>&1; then
    cmd="zypper install -y python3 python3-pip binutils"
  else
    echo "No supported package manager found (apt, dnf, pacman, zypper)."
    return 1
  fi
  [ "$(id -u)" -ne 0 ] && cmd="sudo $cmd"
  echo "This will run:  $cmd"
  confirm "Install Python now?" || return 1
  $cmd
}

PYTHON=$(find_python)
if [ -z "$PYTHON" ]; then
  echo "Python 3.10 or newer (with venv) was not found on this computer."
  case "$OS" in
    Darwin) install_python_macos ;;
    Linux)  install_python_linux ;;
    *) echo "Unsupported system: $OS"; exit 1 ;;
  esac || { echo; echo "Python was not installed. Install Python 3.10+ from https://www.python.org/downloads/ and run this again."; exit 1; }
  hash -r
  PYTHON=$(find_python)
  if [ -z "$PYTHON" ]; then
    echo "Python was installed but a 3.10+ version still cannot be found."
    echo "Your system's packaged Python may be too old; install a newer one from https://www.python.org/downloads/."
    exit 1
  fi
fi

echo "Using $PYTHON ($("$PYTHON" --version 2>&1))"
exec "$PYTHON" build.py ${ARGS[@]+"${ARGS[@]}"}
