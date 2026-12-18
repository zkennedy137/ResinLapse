#!/bin/bash
# Cross-compile the ResinLapse iOS app on Linux and sign it with a real certificate.
#
# Pipeline:
#   swiftc (swift.org Linux toolchain)  ->  compile Swift for arm64e-apple-ios
#   ld64.lld (Theos toolchain)          ->  link a Mach-O against the iPhoneOS SDK
#   zsign (.p12 + .mobileprovision)     ->  code-sign and package the .ipa
#
# Everything is configurable below; defaults match this machine.
set -euo pipefail
cd "$(dirname "$0")"

# ---- configuration ---------------------------------------------------------
SWIFT_BIN="${SWIFT_BIN:-$(ls -d "$HOME"/swift-toolchain/swift-*/usr/bin 2>/dev/null | head -1)}"
THEOS="${THEOS:-$HOME/theos}"
SDK="${SDK:-$THEOS/sdks/iPhoneOS27.2.sdk}"
LD64="${LD64:-$THEOS/toolchain/linux/iphone/bin/ld64.lld}"
CLANG="${CLANG:-$THEOS/toolchain/linux/iphone/bin/clang}"

CERTS="${CERTS:-$HOME/certs}"
P12="${P12:-$CERTS/Development.p12}"                       # Development.p12 installs on your registered device
PROFILE="${PROFILE:-$CERTS/Development.mobileprovision}"
P12_PASS="${P12_PASS:-123456}"

DEPLOY_TARGET="${DEPLOY_TARGET:-17.0}"
APP_NAME="ResinLapse"
BUILD="build"
APPDIR="$BUILD/Payload/$APP_NAME.app"

# ---- checks ----------------------------------------------------------------
SWIFTC="$SWIFT_BIN/swiftc"
for tool in "$SWIFTC" "$LD64" "$CLANG"; do
  [ -x "$tool" ] || { echo "Missing or not executable: $tool"; exit 1; }
done
[ -d "$SDK" ] || { echo "iPhoneOS SDK not found: $SDK"; exit 1; }
command -v zsign >/dev/null || { echo "zsign not found on PATH"; exit 1; }

echo "swiftc: $($SWIFTC --version | head -1)"
echo "SDK:    $SDK"

# ---- compile ---------------------------------------------------------------
rm -rf "$BUILD"
mkdir -p "$APPDIR"
SOURCES=(ResinLapse/*.swift)
echo "Compiling ${#SOURCES[@]} Swift files for arm64e-apple-ios$DEPLOY_TARGET ..."

# Whole-module compile to a single object. Linking is done separately so we can
# use the Mach-O linker from Theos instead of the Linux ELF linker.
"$SWIFTC" \
  -target "arm64e-apple-ios$DEPLOY_TARGET" \
  -sdk "$SDK" \
  -resource-dir "$SDK/usr/lib/swift" \
  -O -wmo -parse-as-library \
  -emit-object \
  -o "$BUILD/$APP_NAME.o" \
  "${SOURCES[@]}"

echo "Linking ..."
"$CLANG" \
  -target "arm64e-apple-ios$DEPLOY_TARGET" \
  -isysroot "$SDK" \
  -fuse-ld="$LD64" \
  -L"$SDK/usr/lib/swift" -L"$SDK/usr/lib" \
  -framework SwiftUI -framework UIKit -framework Foundation \
  -o "$APPDIR/$APP_NAME" \
  "$BUILD/$APP_NAME.o"

# ---- assemble the bundle ---------------------------------------------------
cp ResinLapse/Info.plist "$APPDIR/Info.plist"

# ---- sign + package .ipa ---------------------------------------------------
echo "Signing with $(basename "$P12") and $(basename "$PROFILE") ..."
zsign -f \
  -k "$P12" -p "$P12_PASS" \
  -m "$PROFILE" \
  -e entitlements.plist \
  -o "$BUILD/$APP_NAME.ipa" \
  "$APPDIR"

echo
echo "Built and signed: $BUILD/$APP_NAME.ipa"
echo "Install it on the registered device with your sideloading tool, or re-sign with"
echo "Distribution.p12 / Distribution.mobileprovision (set P12=... PROFILE=... and get-task-allow=false)."
