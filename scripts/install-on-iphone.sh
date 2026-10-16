#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'USAGE'
Build, install, and launch Build Notifier on one physical iPhone.

Usage: ./scripts/install-on-iphone.sh --device IPHONE_UDID [--team TEAM_ID] [--demo]

  --device  The iPhone's hardware UDID (`identifier` in `xcrun xcdevice list`).
  --team    Apple Developer team ID; otherwise use BN_DEVELOPMENT_TEAM in
            ios/Config/Local.xcconfig.
  --demo    Launch this Debug build with illustrative data for this launch only.
  --help    Show this help.

Requires Xcode 26+, XcodeGen, Python 3, an unlocked/trusted iOS 26+ iPhone
with Developer Mode enabled, and an Apple Developer Program team in Xcode.
Automatic signing may register this device and create/update development
certificates, App IDs, and provisioning profiles on the selected team.
See docs/iphone-install.md for setup and capability requirements.
USAGE
}

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

device_id=''
team_id=''
demo=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --device|--team)
            [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || fail "$1 requires a value."
            if [[ "$1" == --device ]]; then
                device_id="$2"
            else
                team_id="$2"
            fi
            shift 2
            ;;
        --demo) demo=true; shift ;;
        --help|-h) usage; exit 0 ;;
        *) fail "Unknown argument: $1. Run with --help for usage." ;;
    esac
done

[[ -n "$device_id" ]] || fail 'Choose an iPhone with --device UDID. Find its hardware identifier with: xcrun xcdevice list'
[[ "$device_id" =~ ^[A-Fa-f0-9-]+$ ]] || fail 'Use the iPhone hardware UDID, not its name or a CoreDevice identifier.'
if [[ -n "$team_id" && ! "$team_id" =~ ^[A-Z0-9]{10}$ ]]; then
    fail '--team must be the 10-character Apple Developer team ID.'
fi

for tool in xcrun xcodegen python3; do
    command -v "$tool" >/dev/null || fail "Missing $tool. See docs/iphone-install.md."
done
xcrun --find xcodebuild >/dev/null 2>&1 || fail 'Select a full Xcode installation in Xcode Settings > Locations > Command Line Tools.'
xcrun --find devicectl >/dev/null 2>&1 || fail 'Xcode with devicectl is required. See docs/iphone-install.md.'

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"
umask 077
install_tmp="$(mktemp -d "${TMPDIR:-/tmp}/build-notifier-install.XXXXXX")"
trap 'rm -rf "$install_tmp"' EXIT

# xcdevice exposes the Xcode destination UDID and availability consistently
# across Xcode 26 and 27. Installation and launching use CoreDevice below.
xcrun xcdevice list --timeout=10 > "$install_tmp/devices.json"
python3 - "$install_tmp/devices.json" "$device_id" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    devices = json.load(handle)
device = next((item for item in devices
               if item.get("identifier", "").lower() == sys.argv[2].lower()), None)
if not device:
    sys.exit("Error: iPhone UDID not found. Connect and unlock the phone, trust this Mac, "
             "then copy its hardware identifier from: xcrun xcdevice list")
if (device.get("simulator") or device.get("platform") != "com.apple.platform.iphoneos"
        or not device.get("modelCode", "").startswith("iPhone")):
    sys.exit("Error: --device must identify a physical iPhone.")
if not device.get("available", False):
    sys.exit("Error: The iPhone is unavailable. Unlock it, enable Developer Mode, "
             "and resolve the connection issue in Xcode's device window.")
version = re.match(r"\d+", device.get("operatingSystemVersion", ""))
if not version or int(version.group()) < 26:
    sys.exit("Error: Build Notifier requires iOS 26 or newer on the selected iPhone.")
PY

./scripts/generate-ios-project.sh
build_args=(
    -project "$repo_dir/ios/BuildNotifier.xcodeproj"
    -scheme BuildNotifier
    -configuration Debug
    -destination "platform=iOS,id=$device_id"
    -destination-timeout 30
    -derivedDataPath "$repo_dir/build/iphone"
    CODE_SIGN_STYLE=Automatic
    CODE_SIGNING_ALLOWED=YES
)
if [[ -n "$team_id" ]]; then
    build_args+=("DEVELOPMENT_TEAM=$team_id")
fi

# Resolve the same build settings used by the signed build. Do not source or
# eval the user's xcconfig, or write credentials/team settings into the repo.
xcrun xcodebuild "${build_args[@]}" -showBuildSettings -json > "$install_tmp/settings.json"
python3 - "$install_tmp/settings.json" "$install_tmp" <<'PY'
import json
import pathlib
import re
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    targets = json.load(handle)
settings = next((target["buildSettings"] for target in targets
                 if target.get("target") == "BuildNotifier"), None)
if not settings:
    sys.exit("Error: Xcode did not resolve the BuildNotifier app target.")
team = settings.get("DEVELOPMENT_TEAM", "")
if not re.fullmatch(r"[A-Z0-9]{10}", team):
    sys.exit("Error: Set BN_DEVELOPMENT_TEAM in ios/Config/Local.xcconfig, "
             "or pass --team TEAM_ID. Add that Apple Developer Program account in Xcode first.")
output = pathlib.Path(sys.argv[2])
app = pathlib.Path(settings["TARGET_BUILD_DIR"]) / settings["FULL_PRODUCT_NAME"]
(output / "app-path").write_text(str(app), encoding="utf-8")
PY

printf 'Building a signed Debug app for the selected iPhone…\n'
if ! xcrun xcodebuild "${build_args[@]}" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration build; then
    fail 'Build failed. Check the Xcode error above, the selected team, and capabilities in docs/iphone-install.md. No installation was attempted.'
fi

app_path="$(cat "$install_tmp/app-path")"
[[ -d "$app_path" ]] || fail "Built app was not found at $app_path."
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app_path/Info.plist")"
[[ -n "$bundle_id" ]] || fail 'The built app has no bundle identifier.'

if ! xcrun devicectl device install app --device "$device_id" "$app_path" --timeout 120; then
    fail 'Installation failed. Unlock the iPhone and check trust, Developer Mode, and provisioning in Xcode.'
fi

launch_args=(device process launch --device "$device_id" --terminate-existing --timeout 30 "$bundle_id")
if [[ "$demo" == true ]]; then
    launch_args+=(-- --demo)
fi
if ! xcrun devicectl "${launch_args[@]}"; then
    fail 'The app installed, but launch failed. Unlock the phone and resolve any Developer Mode or developer trust prompt, then rerun the script.'
fi
printf 'Installed and launched Build Notifier on the selected iPhone.\n'
if [[ "$demo" == true ]]; then
    printf 'This launch uses sample builds. A later launch from the Home Screen uses the configured backend.\n'
fi
