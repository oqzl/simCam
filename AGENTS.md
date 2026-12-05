# AGENTS.md

Guidelines for contributors and coding agents working on `oqzl/simCam`.

## Scope & Design Invariants

`simCam` is an ultra-minimal macOS 15+ menu bar camera bridge (`net.oqzl.wh.simCam`, MIT). Preserve these invariants:

1. **Menu-bar only (`LSUIElement`)**: Use AppKit `NSStatusItem` + `NSMenu`. Do **not** add a Dock icon, settings window, or live video preview window.
2. **Explicit camera selection, zero automatic fallback**: Discover cameras via `AVCaptureDevice.DiscoverySession` (built-in + Continuity Camera iPhone + external) and select explicitly by device. When a selected Continuity Camera iPhone disconnects, stop streaming and wait for reconnection; **never** fall back automatically to the MacBook's built-in camera.
3. **Single-simulator injection & clean teardown**: Apply `xcrun simctl spawn <udid> launchctl setenv` (`DYLD_INSERT_LIBRARIES`, `FAUXCAM_SOCKET`, `FAUXCAM_WIDTH`, `FAUXCAM_HEIGHT`, `FAUXCAM_FPS`) to **at most one** selected booted iPhone Simulator at a time. Always run `unsetenv` for all five keys on disconnect, simulator switch, and app quit/termination.
4. **Diagnostic fixture mode is non-UI**: Support fixed-image diagnostics only via `--fixture <path>` or `SIMCAM_FIXTURE_PATH`. Do not expose fixture pickers or controls in the menu UI.
5. **Third-party attribution**: `Guest/` and `Shared/faux_wire.h` are incorporated from [FauxCam](https://github.com/mkemalgokce/fauxcam) (MIT, commit `aaa152ed0c07f79dff14945bcd38ddb25dbe5ed9`). Keep `THIRD_PARTY_NOTICES.md` accurate whenever vendored files change.

## Local Setup

Enable the repository git hooks once after cloning:

```bash
git config core.hooksPath .githooks
```

- `.githooks/commit-msg` enforces Conventional Commits (`Scripts/validate-commits.sh`).
- `.githooks/pre-commit` blocks `.p12`/`.p8`/private keys/tokens and hardcoded personal local paths (`Scripts/check-hygiene.sh`).

## Build & Verification

On macOS 15+:

```bash
swift test
./Scripts/package-app.sh
```

- `Scripts/build-dylib.sh` compiles universal (`arm64` + `x86_64`) `iphonesimulator` `libFaux.dylib` and verifies it via `Scripts/verify-dylib.sh`.
- `Scripts/package-app.sh` builds `SimCam` (release), embeds `Contents/Resources/libFaux.dylib`, writes `Info.plist`, and signs inside-out without `--deep`.

## Code Signing & Release Rules

- **Never** use `codesign --deep` when signing. Sign `Contents/Resources/libFaux.dylib` first, then sign `SimCam.app` with `Resources/SimCam.entitlements` (`com.apple.security.device.camera`).
- Releases are automated by `.github/workflows/release.yml` on `v*.*.*` tag pushes (Developer ID signing, DMG creation, Apple `notarytool` notarization & stapling, GitHub Release upload, and `oqzl/homebrew-tap` `Casks/simcam.rb` update).
- Never commit certificates, `.p8` keys, tokens, or personal filesystem paths.

## Commit Convention

Use Conventional Commits:

```text
<type>(<optional-scope>): <imperative summary>
```

Allowed types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`.
