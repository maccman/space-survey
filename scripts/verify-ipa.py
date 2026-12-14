"""Validate an EAS iOS archive against the current project's registered devices on macOS."""
import datetime
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile


def read(*args):
    return subprocess.check_output(args, stderr=subprocess.DEVNULL)


config = json.loads((Path(__file__).resolve().parents[1] / 'app.json').read_text())['expo']
ios = config['ios']
team = ios['appleTeamId']
bundle = ios['bundleIdentifier']
ipa = Path(sys.argv[1]).resolve()
devices = json.loads(read('eas', 'device:list', '--apple-team-id', team, '--json', '--non-interactive'))
phones = {d['identifier'] for d in devices if d['enabled'] and d['deviceClass'] == 'IPHONE'}
assert len(phones) == 2, 'Verify the device set before distributing this build'
with tempfile.TemporaryDirectory() as temp:
    subprocess.run(['ditto', '-x', '-k', str(ipa), temp], check=True)
    app, = (Path(temp) / 'Payload').glob('*.app')
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    entitlements = plistlib.loads(read('codesign', '-d', '--entitlements', '-', '--xml', str(app)))
    profile = plistlib.loads(read('security', 'cms', '-D', '-i', str(app / 'embedded.mobileprovision')))
    assert info['CFBundleIdentifier'] == bundle
    assert info['CFBundleShortVersionString'] == config['version']
    assert info['CFBundleVersion'] == ios['buildNumber']
    assert info['MinimumOSVersion'].startswith('26.')
    assert 'NSCameraUsageDescription' in info and 'NSMicrophoneUsageDescription' not in info
    assert 'NSLocationWhenInUseUsageDescription' not in info
    assert (app / 'main.jsbundle').stat().st_size > 1000
    assert (app / 'PrivacyInfo.xcprivacy').exists()
    assert entitlements['application-identifier'] == team + '.' + bundle
    assert not entitlements.get('get-task-allow', False)
    assert profile['TeamIdentifier'] == [team]
    assert profile['Entitlements']['application-identifier'] == entitlements['application-identifier']
    assert set(profile['ProvisionedDevices']) == phones
    assert profile['ExpirationDate'] > datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    executable = str(app / info['CFBundleExecutable'])
    linked = read('otool', '-L', executable).decode()
    for framework in ['RoomPlan', 'ARKit', 'RealityKit', 'AVFoundation']:
        assert framework + '.framework' in linked
    assert 'arm64' in read('lipo', '-archs', executable).decode()
    print(json.dumps(dict(
        bundle=bundle, version=config['version'], build=ios['buildNumber'],
        minimumOS=info['MinimumOSVersion'], profileExpiry=profile['ExpirationDate'].isoformat()+'Z',
        enabledIPhonesMatched=len(phones), verifiedSignature=True, offlineBundle=True,
        usageDescriptions=sorted(k for k in info if k.endswith('UsageDescription')),
        ipaSHA256=hashlib.sha256(ipa.read_bytes()).hexdigest()
    ), indent=2))
