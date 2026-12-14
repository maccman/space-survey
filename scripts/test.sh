#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sim="${SIMULATOR_UDID:-booted}"
work="$(mktemp -d)"
mkdir -p "$work"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -swift-version 5 -target arm64-apple-ios26.0-simulator -sdk "$sdk" modules/space-survey/ios/*.swift tests/main.swift -o "$work/check"
xcrun simctl spawn "$sim" "$work/check" "$work"
python3 - "$work" <<'PY'
import sys,json,zipfile,pathlib
base=pathlib.Path(sys.argv[1])
for folder in ['fixture','full']:
    with zipfile.ZipFile(next((base/folder).glob('*.zip'))) as z:
        assert z.testzip() is None
        d=json.loads(z.read('space_spec.json'))
        assert set(z.namelist())==set(d['files'])|{'space_spec.json'}
        assert len(d['rooms'])==2 and d['units']=='meters' and d['area_m2']==48
        for p in d['photos']:
            assert len(p['pose'])==16 and len(p['intrinsics'])==4
            assert z.read(p['file']).startswith(b'\xff\xd8')
            assert len(z.read(p['depth']))==16
        print('PASS ZIP CRC, manifest and media',folder,len(z.namelist()),'files')
chat=base/'chat'/'attachments'
d=json.loads((chat/'space_spec.json').read_text())
assert all((chat/file).exists() for file in d['files'])
assert all('depth' not in p and (chat/p['file']).exists() for p in d['photos'])
assert not list(chat.glob('*.mov'))
print('PASS compact references, no video or depth')
PY
if [[ -n "${TEST_OUTPUT:-}" ]]; then
  mkdir -p "$TEST_OUTPUT"
  cp -R "$work"/{compact,full,fixture,chat} "$TEST_OUTPUT/"
fi
rm -rf "$work"
