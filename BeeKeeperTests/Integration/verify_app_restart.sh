#!/bin/bash
set -euo pipefail

repo_dir="$(cd "$(dirname "$0")/../.." && pwd)"
app_path="${1:-/private/tmp/BeeKeeperDerivedData/Build/Products/Debug-iphonesimulator/BeeKeeper.app}"
fixture_source="$repo_dir/BeeKeeperTests/Services/LocalGameSaveServiceTests.swift"
bundle_id="com.cabouezzi.BeeKeeper"
runtime="${BEEKEEPER_TEST_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-26-1}"
device_type="${BEEKEEPER_TEST_DEVICE_TYPE:-com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro}"
[[ -d "$app_path" ]] || { echo "Build the simulator app first: $app_path" >&2; exit 1; }
device="$(xcrun simctl create "BeeKeeper Save Restart Test $(uuidgen)" "$device_type" "$runtime")"
cleanup() {
  xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
  xcrun simctl delete "$device" >/dev/null 2>&1 || true
}
trap cleanup EXIT
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app_path"
container="$(xcrun simctl get_app_container "$device" "$bundle_id" data)"
save="$container/Library/Application Support/BeeKeeper/GameSave.json"
mkdir -p "$(dirname "$save")" "$container/Library/Preferences"
python3 - "$container/Library/Preferences/$bundle_id.plist" <<'PYPLIST'
import pathlib, plistlib, sys
pathlib.Path(sys.argv[1]).write_bytes(plistlib.dumps({"music-volume": b"0", "sound-effects-volume": b"0", "bee-effects-volume": b"0", "hasAcceptedTerms": b"true"}))
PYPLIST
python3 - "$fixture_source" "$save" <<'PY'
import json, pathlib, sys
source = pathlib.Path(sys.argv[1]).read_text()
fixture = source.split('private let frozenVersionThreeSave = #"""', 1)[1].split('"""#', 1)[0]
value = json.loads(fixture)
pathlib.Path(sys.argv[2]).write_text(json.dumps(value))
PY

check_save() {
  python3 - "$save" "$1" <<'PY'
import json, pathlib, sys, time
path, previous = pathlib.Path(sys.argv[1]), float(sys.argv[2])
for _ in range(120):
    try:
        value = json.loads(path.read_text())
        state = value['state']
        account = state['account']
        apiary = account['apiaries'][0]
        stamp = apiary['lastSimulatedAt']
        if stamp > previous:
            assert value['version'] == 3
            assert state['activeApiaryID'] == '00000000-0000-0000-0000-000000000002'
            assert account['id'] == '00000000-0000-0000-0000-000000000001'
            assert account['name'] == 'Saved Apiary'
            assert account['activeResearch']['reward'] == 'furII'
            assert apiary['bees'][0]['id'] == '00000000-0000-0000-0000-000000000004'
            assert apiary['bees'][0]['assignedStructureID'] == '00000000-0000-0000-0000-000000000003'
            storage = next(s for s in apiary['structures'] if s['kind'] == 'honeyStorage')
            assert storage['contents']['storage']['_0']['containing']['honey'] == 321
            print(stamp)
            break
    except (FileNotFoundError, json.JSONDecodeError, KeyError):
        pass
    time.sleep(0.5)
else:
    raise SystemExit('The app did not load and save the expected game state')
PY
}

xcrun simctl launch "$device" "$bundle_id" >/dev/null
first_stamp="$(check_save 100)"
xcrun simctl terminate "$device" "$bundle_id"
xcrun simctl launch "$device" "$bundle_id" >/dev/null
second_stamp="$(check_save "$first_stamp")"
xcrun simctl terminate "$device" "$bundle_id"
echo "PASS: game data survived two app launches on a disposable simulator ($first_stamp -> $second_stamp)."
