"""Run isolated branding checks on a connected phone and restore the normal APK.
Requires prebuilt APKs. Never clears app data or writes the owner's ledger.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import time
from datetime import datetime, timezone


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--adb', required=True)
    parser.add_argument('--device', required=True)
    parser.add_argument('--normal-apk', required=True)
    parser.add_argument('--test-apk', required=True)
    parser.add_argument('--baseline-ledger')
    args = parser.parse_args()
    for apk in [args.normal_apk, args.test_apk]:
        if not Path(apk).is_file():
            raise FileNotFoundError(apk)
    package = 'com.smartkhata.smart_khata_app'
    def adb(*commands, check=True):
        return subprocess.run([args.adb, '-s', args.device, *commands],
                              capture_output=True, check=check)
    def text(*commands, check=True):
        return adb(*commands, check=check).stdout.decode('utf-8', errors='replace').strip()
    def install(apk):
        result = text('install', '-r', str(Path(apk).resolve()))
        if 'Success' not in result:
            raise RuntimeError(result)
    previews = Path('docs/previews/branding')
    previews.mkdir(parents=True, exist_ok=True)
    started = text('shell', 'date', '-u', '+%Y-%m-%dT%H:%M:%SZ')
    earliest = datetime.fromisoformat(started.replace('Z', '+00:00')).timestamp() - 2
    try:
        install(args.test_apk)
        text('shell', 'am', 'force-stop', package)
        print(text('shell', 'am', 'start', '-n', package+'/.MainActivity'), flush=True)
        deadline = time.monotonic() + 180
        report = None
        while time.monotonic() < deadline:
            result = adb('exec-out', 'run-as', package, 'cat',
                         'app_flutter/branding-device-result.json', check=False)
            if result.returncode == 0:
                try:
                    candidate = json.loads(result.stdout)
                    timestamp = datetime.fromisoformat(candidate['startedAtUtc'].replace('Z', '+00:00')).timestamp()
                    if timestamp >= earliest:
                        report = candidate
                        break
                except (ValueError, KeyError):
                    pass
            time.sleep(2)
        if report is None:
            raise TimeoutError('No fresh branding device result within 180 seconds.')
        output = Path('docs/verification/branding-vivo-v20.json')
        output.write_text(json.dumps(report, indent=2)+'\n', encoding='utf-8')
        if not report['passed']:
            raise RuntimeError(json.dumps(report, indent=2))
        for label in ['welcome', 'welcome-dark', 'welcome-dark-200',
                      'welcome-dark-200-actions', 'opening', 'home', 'loading']:
            result = adb('exec-out', 'run-as', package, 'cat', f'app_flutter/branding-{label}.png')
            if not result.stdout.startswith(b'\x89PNG\r\n\x1a\n'):
                raise ValueError('Invalid screenshot: '+label)
            (previews/(label+'.png')).write_bytes(result.stdout)
        if args.baseline_ledger:
            current = adb('exec-out', 'run-as', package, 'cat', 'app_flutter/smart_khata.sqlite').stdout
            original = Path(args.baseline_ledger).read_bytes()
            report['ownerLedgerUnchanged'] = current == original
            report['ownerLedgerSha256'] = hashlib.sha256(current).hexdigest()
            if current != original:
                raise RuntimeError('Owner ledger bytes differ from the preserved baseline; inspect before continuing.')
        report['normalApkSha256'] = hashlib.sha256(Path(args.normal_apk).read_bytes()).hexdigest()
        output.write_text(json.dumps(report, indent=2)+'\n', encoding='utf-8')
        print('PASS: isolated branding check, screenshots saved, owner ledger unchanged.', flush=True)
    finally:
        print('Restoring the optimized normal app without clearing data.', flush=True)
        install(args.normal_apk)
        text('shell', 'am', 'force-stop', package)
        print(text('shell', 'am', 'start', '-W', '-n', package+'/.MainActivity'), flush=True)


if __name__ == '__main__':
    main()
