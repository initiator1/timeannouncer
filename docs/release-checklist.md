# Release Checklist

## 1.0.3 (7) · 2026-12-15

[GitHub release and downloads](https://github.com/initiator1/timeannouncer/releases/tag/v1.0.3)

- 23 tests passed on Apple silicon. The universal app and DMG passed Apple notarization, stapling and Gatekeeper checks.
- Verified the installed update preserves preferences. The isolated launch check passed. Packaged Kokoro generated Nicole and Heart audio offline.
- No physical Intel Mac, macOS 13, second Mac, earbud listening test, full login cycle or paid ElevenLabs call was part of this check.
- DMG SHA-256 `256ab483fa058d8789d0919a59cdfcff13a004ed240aaa435deedddb9c32fa51`.

## Historical 1.0.0 checklist

This checklist tracks the direct-download macOS launch path for TimeAnnouncer.

## Build Gate

Run:

```sh
./scripts/build-release.sh
```

The script must prove:

- Developer ID Application signing succeeds.
- The release signature includes a secure timestamp.
- Hardened runtime is enabled.
- `get-task-allow` is absent from the release signature.
- `KokoroSynth.py` is present in the app bundle.
- The compiled asset catalog is present in the app bundle.
- `codesign --verify --deep --strict` succeeds.
- `build/release/TimeAnnouncer.zip` is produced for notarization.
- `build/release/TimeAnnouncer.dmg` is produced for public distribution.
- SHA-256 checksum files are produced for the zip and DMG.
- The DMG contains `TimeAnnouncer.app` and an `Applications` shortcut.

## Smoke Gate

Run after a release build:

```sh
./scripts/smoke-release.sh
```

For a short first-run smoke using an isolated preferences suite:

```sh
RUN_APP=1 ./scripts/smoke-release.sh
```

The smoke script must prove:

- The zip expands into `TimeAnnouncer.app`.
- The zip and DMG match their SHA-256 checksum files.
- The DMG verifies, mounts, and contains the expected install layout.
- The built app, unzipped app, and DMG app have valid signatures.
- The app bundle has the expected bundle identifier, version, menu-bar-only setting, Kokoro helper, and asset catalog.
- Hardened runtime is enabled and `get-task-allow` is absent.
- With `RUN_APP=1`, a fresh first run starts paused on System Voice at a 60-minute interval without touching the real user preferences.

## Notarization Gate

Configure a notarytool keychain profile once:

```sh
xcrun notarytool store-credentials notarytool-profile
```

Then run:

```sh
NOTARYTOOL_PROFILE=notarytool-profile ./scripts/build-release.sh
```

The script must prove:

- Apple notarization succeeds.
- The notarization ticket is stapled to `TimeAnnouncer.app`.
- The installer DMG is notarized and stapled.
- `xcrun stapler validate` succeeds.
- Gatekeeper accepts the app with `spctl --assess --type execute`.

## Launch Gate

Run the current-state launch audit:

```sh
./scripts/launch-audit.sh
```

Before public distribution:

- Install the stapled app from the release artifact, not from DerivedData.
- Use `build/release/TimeAnnouncer.dmg` as the public download artifact.
- Verify a fresh profile starts paused on System Voice.
- Verify an existing profile with Kokoro preferences keeps Kokoro selected.
- Verify `Preview Voice`, `Announce Time Now`, pause/resume, interval changes, volume changes, and launch-at-login behavior.
- Verify **Copy Support Diagnostics** copies useful support state without API keys.
- Replace any stale `/Applications/TimeAnnouncer.app` proof with the current signed/stapled artifact.

## Remaining Product Gates

- Notarytool credential profile.
- Stapled release artifact.
- Public download page or GitHub release through `scripts/publish-github-release.sh`.
- Public support/contact path replacing the placeholder in `docs/support.md`.
