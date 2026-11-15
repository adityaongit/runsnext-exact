#!/usr/bin/env bash
set -euo pipefail

task_repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
task_output="$task_repo_root/docs/images"
task_runtime=""
task_device_type=""
task_settle_seconds=12
task_device=""
task_scratch=""

usage() {
  cat <<'USAGE'
Capture the real Debug app with illustrative demo data on a temporary iPhone Simulator.

Usage: ./scripts/capture-screenshots.sh [options]

  --output PATH          Destination directory (default: docs/images)
  --runtime IDENTIFIER   Installed iOS 26+ runtime; defaults to the newest available
  --device-type ID       iPhone device type; defaults to iPhone 17 Pro when available
  --settle-seconds N     Wait after each launch (default: 12; range: 1-30)
  --help                Show this help

The script builds and installs the Debug app, captures six PNGs, and deletes only
its own temporary simulator. It does not download runtimes, use real accounts, or
change an existing simulator. A missing runtime fails before a build starts.
USAGE
}

fail() {
  echo "Error: $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output|--runtime|--device-type|--settle-seconds)
      [[ $# -ge 2 ]] || fail "$1 needs a value."
      case "$1" in
        --output) task_output="$2" ;;
        --runtime) task_runtime="$2" ;;
        --device-type) task_device_type="$2" ;;
        --settle-seconds) task_settle_seconds="$2" ;;
      esac
      shift 2
      ;;
    --help|-h) usage; exit 0 ;;
    *) fail "Unknown option: $1. Use --help for usage." ;;
  esac
done

[[ "$task_settle_seconds" =~ ^([1-9]|[12][0-9]|30)$ ]] || fail '--settle-seconds must be an integer from 1 to 30, without leading zeros.'
[[ "$task_output" = /* ]] || task_output="$PWD/$task_output"
for task_command in xcrun xcodebuild xcodegen python3; do
  command -v "$task_command" >/dev/null || fail "$task_command is required. See docs/screenshots.md."
done

cleanup() {
  if [[ -n "$task_device" ]]; then
    xcrun simctl shutdown "$task_device" >/dev/null 2>&1 || true
    xcrun simctl delete "$task_device" >/dev/null 2>&1 || true
  fi
  if [[ -n "$task_scratch" ]]; then
    rm -rf "$task_scratch"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

task_scratch="$(mktemp -d "${TMPDIR:-/tmp}/build-notifier-captures.XXXXXX")"
xcrun simctl list runtimes --json > "$task_scratch/runtimes.json"
xcrun simctl list devicetypes --json > "$task_scratch/device-types.json"

# Resolve an installed runtime and compatible iPhone before generating or building.
python3 - "$task_scratch" "$task_runtime" "$task_device_type" <<'PY'
import json
import pathlib
import sys

scratch = pathlib.Path(sys.argv[1])
requested_runtime, requested_device = sys.argv[2:]
runtimes = json.loads((scratch / 'runtimes.json').read_text())['runtimes']
devices = json.loads((scratch / 'device-types.json').read_text())['devicetypes']

def version(runtime):
    return tuple(int(part) for part in runtime['version'].split('.'))

available = [runtime for runtime in runtimes
             if runtime.get('isAvailable')
             and '.iOS-' in runtime['identifier']
             and version(runtime)[0] >= 26]
if requested_runtime:
    available = [runtime for runtime in available if runtime['identifier'] == requested_runtime]
if not available:
    sys.exit('No matching installed iOS 26+ Simulator runtime. Install one in Xcode Settings → Components, then rerun. Use xcrun simctl list runtimes to inspect available identifiers.')
runtime = max(available, key=version)
parts = version(runtime) + (0, 0)
numeric_version = (parts[0] << 16) | (parts[1] << 8) | parts[2]
compatible = [device for device in devices
              if device.get('productFamily') == 'iPhone'
              and device.get('minRuntimeVersion', 0) <= numeric_version <= device.get('maxRuntimeVersion', 0xFFFFFFFF)]
if requested_device:
    compatible = [device for device in compatible if device['identifier'] == requested_device]
if not compatible:
    sys.exit('No compatible iPhone device type found. Use xcrun simctl list devicetypes and choose one with --device-type.')
preferred = ['iPhone 17 Pro', 'iPhone 17', 'iPhone 16 Pro', 'iPhone 16']
device = next((device for name in preferred for device in compatible if device['name'] == name), compatible[-1])
(scratch / 'selection.txt').write_text('\n'.join([runtime['identifier'], device['identifier'], runtime['name'], device['name']]) + '\n')
PY

task_runtime="$(sed -n '1p' "$task_scratch/selection.txt")"
task_device_type="$(sed -n '2p' "$task_scratch/selection.txt")"
task_runtime_name="$(sed -n '3p' "$task_scratch/selection.txt")"
task_device_name="$(sed -n '4p' "$task_scratch/selection.txt")"
echo "Capturing $task_device_name on $task_runtime_name."

cd "$task_repo_root"
./scripts/generate-ios-project.sh
xcodebuild build \
  -project ios/BuildNotifier.xcodeproj \
  -scheme BuildNotifier \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/screenshots \
  CODE_SIGNING_ALLOWED=NO \
  > "$task_scratch/build.log" 2>&1 || {
    tail -n 80 "$task_scratch/build.log" >&2
    fail 'The Simulator build failed; no screenshots were replaced.'
  }

task_app="$task_repo_root/build/screenshots/Build/Products/Debug-iphonesimulator/BuildNotifier.app"
[[ -d "$task_app" ]] || fail "Built app not found at $task_app"
task_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$task_app/Info.plist")"
task_device="$(xcrun simctl create "runsnext Screenshots $$" "$task_device_type" "$task_runtime")"
xcrun simctl boot "$task_device"
xcrun simctl bootstatus "$task_device" -b
xcrun simctl install "$task_device" "$task_app"
xcrun simctl status_bar "$task_device" override \
  --time '9:41' --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl ui "$task_device" content_size large
xcrun simctl ui "$task_device" increase_contrast disabled

capture() {
  local task_screen="$1"
  local task_appearance="$2"
  local task_filename="$3"
  xcrun simctl ui "$task_device" appearance "$task_appearance"
  SIMCTL_CHILD_TZ=UTC xcrun simctl launch --terminate-running-process \
    "$task_device" "$task_bundle_id" \
    --demo --screenshot-screen "$task_screen" --screenshot-appearance "$task_appearance" \
    -AppleLanguages '(en)' -AppleLocale en_US
  sleep "$task_settle_seconds"
  xcrun simctl io "$task_device" screenshot --type=png --mask=black "$task_scratch/$task_filename"
  [[ -s "$task_scratch/$task_filename" ]] || fail "Capture failed: $task_filename"
}

capture dashboard light dashboard.png
capture project-detail light project-detail.png
capture build-detail light build-detail.png
capture activity light activity.png
capture settings light settings.png
capture dashboard dark dark-dashboard.png

# Publish the complete set only after all six native captures succeed.
mkdir -p "$task_output"
for task_image in dashboard.png project-detail.png build-detail.png activity.png settings.png dark-dashboard.png; do
  cp "$task_scratch/$task_image" "$task_output/$task_image"
done
{
  printf 'Captured with the native runsnext Debug app and illustrative demo data.\n'
  printf 'Device: %s\nRuntime: %s\n' "$task_device_name" "$task_runtime_name"
  printf 'Source commit: %s\n' "$(git rev-parse HEAD)"
  printf 'Captured at: %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  printf 'Launch arguments: --demo --screenshot-screen <dashboard|project-detail|build-detail|activity|settings> --screenshot-appearance <light|dark>\n'
  printf 'Appearance: light; dark-dashboard.png uses dark. Language: English.\n'
  xcodebuild -version
  printf '\nWorking-tree changes at capture time:\n'
  git status --short
} > "$task_output/capture-info.txt"
echo "Saved six screenshots and capture-info.txt to $task_output"
echo 'Inspect each PNG before publishing the README gallery.'
