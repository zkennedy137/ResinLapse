# ResinLapse for iPhone

A client for the ResinLapse desktop app. It connects to the computer's web UI over your
local network and gives you, on your phone:

- the live camera feed,
- the same camera menu as the desktop app, with a rescan button,
- start / stop of a time lapse,
- a slide-in sidebar of captured images (sort by newest, oldest or name) with full-size view,
- the list of finished `.mkv` videos, each downloadable through the iOS share sheet.

It is a **network client** — it does not use the iPhone's own camera. The desktop app does the
capturing, encoding, verifying and deleting; the phone views and controls it.

There are two implementations of the same app:

| Version | Source | Builds where |
| --- | --- | --- |
| **Objective-C / UIKit** | `ResinLapseObjC/` | **This Linux machine** (and macOS) |
| SwiftUI | `ResinLapse/` | macOS + Xcode only |

The SwiftUI version is cleaner modern code, but **cannot be built on Linux**: Apple's iOS SDK
requires Apple's own Swift compiler (`swiftlang`), which only exists on macOS. The open-source
Linux Swift toolchain is refused by the SDK ("this SDK is not supported by the compiler"). UIKit
is plain Objective-C and has no such restriction, so the ObjC version cross-compiles on Linux.

## Connect

1. On the computer: ResinLapse → Settings → enable the web UI and "Allow other devices on my
   network to connect".
2. On the phone (same Wi-Fi): enter the computer's address, e.g. `192.168.1.20:8080`.

iOS asks for Local Network permission the first time — allow it, or the app can't reach the computer.

## Build on Linux (Objective-C)

```
cd ios
./build_objc.sh
```

Pipeline: Theos `clang` compiles the ObjC for `arm64-apple-ios`, `ld64.lld` links it against the
iPhoneOS SDK, and `zsign` signs it with a `.p12` + `.mobileprovision`. Output: `build-objc/ResinLapse.ipa`.

Override any of these on the command line (defaults in parentheses):

| Variable | Default |
| --- | --- |
| `THEOS` | `$HOME/theos` |
| `SDK` | `$THEOS/sdks/iPhoneOS27.2.sdk` |
| `P12` / `P12_PASS` | `$HOME/certs/Development.p12` / `123456` |
| `PROFILE` | `$HOME/certs/Development.mobileprovision` |
| `MIN_IOS` / `SDK_IOS` | `15.0` / `27.2` |

To sign for distribution instead, set `P12=.../Distribution.p12 PROFILE=.../Distribution.mobileprovision`
and change `get-task-allow` to `false` in `entitlements.plist`.

> The signing certificates are locked to the bundle id `app.currant2264.dusk3737`, so that is the
> app's bundle id; the name shown on the Home Screen is "ResinLapse". The development profile installs
> only on the one device registered in it.

## Build on a Mac (SwiftUI)

```
brew install xcodegen
cd ios
xcodegen generate
open ResinLapse.xcodeproj
```

Set your team under Signing & Capabilities and run on a device or simulator.

## Install the .ipa

Use any signed-IPA installer for the registered device: Sideloadly, AltStore, TrollStore, or
`ideviceinstaller -i build-objc/ResinLapse.ipa`.

## Not included

- An app icon (the Home Screen icon is blank). Add an `AppIcon` asset on the Mac build, or a
  pre-rendered `AppIcon60x60@2x.png` etc. in the bundle for the Linux build.

## Files (Objective-C version)

| File | Purpose |
| --- | --- |
| `ResinLapseObjC/main.m` | Entry point |
| `ResinLapseObjC/TLAppDelegate.*` / `TLSceneDelegate.m` | App/scene lifecycle, connect↔main switch |
| `ResinLapseObjC/TLModel.*` | Server address, web API calls, polling, state |
| `ResinLapseObjC/TLMJPEGView.*` | Decodes the live MJPEG feed |
| `ResinLapseObjC/TLConnectViewController.*` | Enter the computer's address |
| `ResinLapseObjC/TLMainViewController.*` | Feed, camera menu, start/stop, videos, sidebar |
| `ResinLapseObjC/TLImagesViewController.*` | Images grid, sort, full-size viewer |
| `ResinLapseObjC/Info.plist` | Bundle id, scene manifest, local-network permission, ATS |
| `entitlements.plist` | Signing entitlements (minimal) |
| `build_objc.sh` | Linux cross-compile + sign pipeline |
