# SimCam

Ultra-minimal macOS 15+ menu bar app that streams a selected Mac camera or Continuity Camera iPhone into a single booted iPhone Simulator.

## Features

- **Menu bar only (`LSUIElement`)**: AppKit `NSStatusItem` with no Dock icon, no window, and no preview UI.
- **Explicit camera selection (no fallback)**: Lists built-in and Continuity Camera iPhone devices via `AVCaptureDevice.DiscoverySession` by exact device name. If a selected iPhone disconnects, SimCam pauses and waits instead of falling back to the MacBook built-in camera.
- **Single-simulator injection**: Configures `DYLD_INSERT_LIBRARIES`, `FAUXCAM_SOCKET`, `FAUXCAM_WIDTH`, `FAUXCAM_HEIGHT`, and `FAUXCAM_FPS` via `xcrun simctl spawn <udid> launchctl setenv` on only the one chosen booted iPhone Simulator, and restores them with `unsetenv` on disconnect or quit.
- **Diagnostic fixture mode (CLI/env only)**: Pass `--fixture <path>` or set `SIMCAM_FIXTURE_PATH` to serve a static image without exposing fixture controls in the menu bar UI.

## Installation (Homebrew)

```bash
brew install --cask oqzl/tap/simcam
```

To upgrade later:

```bash
brew update && brew upgrade --cask simcam
```

## Usage

1. Boot an iPhone Simulator in Xcode / Simulator.app.
2. Launch `SimCam.app` (an icon appears in the macOS menu bar).
3. Select a camera by device name (e.g., your Continuity Camera iPhone or built-in camera).
4. Select one booted iPhone Simulator from the menu.
5. Relaunch the target app inside the simulator so `launchctl` environment variables take effect.
6. Choose **Disconnect** or **Quit SimCam** to remove the injected simulator environment variables via `unsetenv`.

### Diagnostic Fixture Mode

For automated or camera-less verification, launch the binary with a static image:

```bash
/Applications/SimCam.app/Contents/MacOS/SimCam --fixture /path/to/image.png
# or
SIMCAM_FIXTURE_PATH=/path/to/image.png /Applications/SimCam.app/Contents/MacOS/SimCam
```

## Building from Source

Requires macOS 15+ and Xcode 16+ (with iOS Simulator SDK installed).

```bash
git config core.hooksPath .githooks
swift test
./Scripts/package-app.sh
```

The assembled app bundle is written to `dist/SimCam.app`.

## Architecture

- `Sources/SimCamCore`: Wire protocol codec, AF_UNIX frame server, CoreImage BGRA32 compositor, `simctl` discovery & `launchctl` env controller, camera selection state machine, capture service, and CLI/env launch options.
- `Sources/SimCamApp`: Minimal AppKit `NSStatusItem` lifecycle and menu controller.
- `Guest/` & `Shared/faux_wire.h`: Simulator guest camera swizzle dylib (`libFaux.dylib`) and wire contract from [FauxCam](https://github.com/mkemalgokce/fauxcam) (MIT).

## License

MIT License. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).