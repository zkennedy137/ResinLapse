#!/bin/bash
# Build the Objective-C/UIKit ResinLapse iPhone app on Linux and sign it into a .ipa.
#
#   clang (Theos toolchain)  ->  compile Objective-C for arm64-apple-ios  ->  Mach-O
#   ld64.lld (Theos)         ->  link against the iPhoneOS SDK
#   zsign (.p12 + profile)   ->  code-sign and package the .ipa
#
# Defaults match this machine; override any VAR=... on the command line.
set -euo pipefail
cd "$(dirname "$0")"

THEOS="${THEOS:-$HOME/theos}"
SDK="${SDK:-$THEOS/sdks/iPhoneOS27.2.sdk}"
CLANG="${CLANG:-$THEOS/toolchain/linux/iphone/bin/clang}"
LD64="${LD64:-$THEOS/toolchain/linux/iphone/bin/ld64.lld}"

CERTS="${CERTS:-$HOME/certs}"
P12="${P12:-$CERTS/Development.p12}"
PROFILE="${PROFILE:-$CERTS/Development.mobileprovision}"
P12_PASS="${P12_PASS:-123456}"

MIN_IOS="${MIN_IOS:-15.0}"
SDK_IOS="${SDK_IOS:-27.2}"
ARCH="${ARCH:-arm64}"

APP_NAME="ResinLapse"
SRC="ResinLapseObjC"
BUILD="build-objc"
APPDIR="$BUILD/Payload/$APP_NAME.app"

for t in "$CLANG" "$LD64"; do [ -x "$t" ] || { echo "Not executable: $t"; exit 1; }; done
[ -d "$SDK" ] || { echo "SDK not found: $SDK"; exit 1; }
command -v zsign >/dev/null || { echo "zsign not found on PATH"; exit 1; }

rm -rf "$BUILD"
mkdir -p "$APPDIR"

COMMON=(-target "$ARCH-apple-ios$MIN_IOS" -isysroot "$SDK" -fobjc-arc
        -Wall -O2
        -I"$SRC")

echo "Compiling Objective-C sources for $ARCH-apple-ios$MIN_IOS ..."
OBJS=()
for m in "$SRC"/*.m; do
  o="$BUILD/$(basename "${m%.m}").o"
  "$CLANG" "${COMMON[@]}" -c "$m" -o "$o"
  OBJS+=("$o")
done

echo "Linking ..."
"$CLANG" -target "$ARCH-apple-ios$MIN_IOS" -isysroot "$SDK" -fobjc-arc \
  -fuse-ld="$LD64" \
  -Wl,-platform_version,ios,"$MIN_IOS","$SDK_IOS" -Wl,-arch,"$ARCH" \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -framework QuartzCore -framework CoreFoundation -framework ImageIO \
  -o "$APPDIR/$APP_NAME" "${OBJS[@]}"

echo "Assembling bundle ..."
cp "$SRC/Info.plist" "$APPDIR/Info.plist"
printf 'APPL????' > "$APPDIR/PkgInfo"
# App icons (loose PNGs referenced by CFBundleIcons in Info.plist)
if compgen -G "$SRC/icons/*.png" > /dev/null; then
  cp "$SRC"/icons/*.png "$APPDIR"/
fi

echo "Signing with $(basename "$P12") + $(basename "$PROFILE") ..."
# Sign the .app in place (no -o): zsign's own .ipa packaging has misbehaved here,
# so the archive is built with zip below instead.
zsign -f \
  -k "$P12" -p "$P12_PASS" \
  -m "$PROFILE" \
  -e entitlements.plist \
  "$APPDIR"

echo "Packaging .ipa ..."
( cd "$BUILD" && rm -f "$APP_NAME.ipa" && zip -qr -y -X "$APP_NAME.ipa" Payload )

echo
echo "Done: $BUILD/$APP_NAME.ipa"
ls -lh "$BUILD/$APP_NAME.ipa"
