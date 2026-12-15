# Verify the change and deliver an internal build

## Local checks

Use the lockfile and a compatible Xcode installation. Run commands from the app repo. For a fresh checkout, install dependencies with `npm ci` and use `npx expo-doctor`. Regenerate the iOS host with `npx expo prebuild --platform ios` when needed. Reinstall pods after adding Swift files. Check for local native edits before a clean regeneration. Use a compatible booted iPhone simulator and set `SIMULATOR_UDID` explicitly when several are running.

```sh
npx expo run:ios --configuration Release --device "$SIMULATOR_UDID"
npm test
ruby scripts/ui.rb
```

The UI runner needs the xcodeproj gem. Check the app launches with its bundled JS. Exercise the synthetic sample, plan, cutaway, camera selection, share sheet and unsupported-device path. For a gallery regression include a real, private movie-backed fixture locally. The built-in sample has no capture footage.

For a local replay on Apple Silicon, use an **extracted disposable copy** compatible with [the replay harness](../../../../tests/replay/main.swift). Inspect the harness's fixture assumptions before interpreting a failed assertion. It exercises analysis and movie matching. It cannot recreate missing sensor samples.

```sh
tmp=$(mktemp -d)
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -swift-version 5 -O \
  -target arm64-apple-ios26.0-simulator -sdk "$sdk" \
  modules/space-survey/ios/*.swift tests/replay/main.swift -o "$tmp/replay"
xcrun simctl spawn "$SIMULATOR_UDID" "$tmp/replay" "$SURVEY_DIR" "$tmp/result.json"
```

In [the physical checklist](../../../../docs/verification.md) focus on actual LiDAR recognition, traversing a doorway both ways, control dimensions from independent measurements with matched endpoints, repeated floor height, sustained capture, heat and interrupted recovery. Keep pending hardware checks explicit.

## Signed preview when requested

1. Check the linked Expo owner, slug and project ID with the authenticated EAS CLI. Verify the current bundle, Apple team and intended registered iPhones. Reuse the project and distribution certificate. Keep the app's provisioning profile distinct. Resolve unexpected device or account changes before proceeding.
2. Check recent builds, select an unused local iOS build number and reconcile the generated host with app config. Inspect exactly what will be uploaded, including untracked files. Record the source revision. Use the internal `preview` profile from [eas.json](../../../../eas.json) for a device IPA.
3. Start one `eas build --platform ios --profile preview` and retain its build ID. On a disconnect check `eas build:view "$ID" --json` before starting another. Follow that build through completion or a terminal failure. Diagnose the failing step before retrying. Do not distribute failed, simulator or development-client artifacts.
4. Download the finished IPA privately. From the matching checkout with authenticated `eas` on PATH run `python3 scripts/verify-ipa.py "$IPA"` without optimized Python. The [verifier](../../../../scripts/verify-ipa.py) currently expects two enabled phones. Investigate a different count. Check signature, profile and device set, expiry, bundle, version, architecture, deployment target, offline JS, native frameworks, usage descriptions and SHA-256. Keep credentials, signed download URLs, profiles and device IDs private.
5. Deliver the build's own Safari install page on Expo. Verify the build ID, and decode any QR back to that same page. Distinguish artifact availability from profile expiry and actual installation. A signed preview should open independently of Metro and Expo Go. Record what was verified and which phone tests remain.
