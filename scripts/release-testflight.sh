#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'USAGE'
Archive runsnext and upload a TestFlight build using Xcode's account.

Usage:
  ./scripts/release-testflight.sh --build-number NUMBER [--platform ios|macos] [--external] [--archive-only] [--archive-path PATH]
  ./scripts/release-testflight.sh --build-number NUMBER [--platform ios|macos] [--external] --upload-archive PATH

  --build-number    Required unique build integer, from 1 through 9999.
  --platform        Target platform: ios (default) or macos.
  --archive-only    Create and validate the archive without uploading it.
  --archive-path    Where to create the archive; must not already exist.
  --upload-archive  Validate and upload an existing archive without rebuilding.
  --external        Upload a build that external TestFlight groups and App Store review can use.
  --help            Show this help.

Uses the paid team 6STBABMQGJ and bundle com.fntune.buildnotifier.ios.
The default command uploads to App Store Connect for internal TestFlight only.
With --external the build can be added to external groups after beta review.
Xcode must already be signed in; no API key or password is passed to this script.
See docs/testflight.md for setup, tester installation, and release checks.
USAGE
}

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

build_number=''
platform='ios'
archive_path=''
upload_archive=''
archive_only=false
external=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --build-number|--platform|--archive-path|--upload-archive)
            [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || fail "$1 requires a value."
            case "$1" in
                --build-number) build_number="$2" ;;
                --platform) platform="$2" ;;
                --archive-path) archive_path="$2" ;;
                --upload-archive) upload_archive="$2" ;;
            esac
            shift 2
            ;;
        --archive-only) archive_only=true; shift ;;
        --external) external=true; shift ;;
        --help|-h) usage; exit 0 ;;
        *) fail "Unknown argument: $1. Run with --help for usage." ;;
    esac
done

[[ "$platform" == 'ios' || "$platform" == 'macos' ]] || fail '--platform must be ios or macos.'
[[ "$build_number" =~ ^[1-9][0-9]{0,3}$ ]] || fail '--build-number must be an integer from 1 through 9999, without leading zeros.'
if [[ -n "$upload_archive" ]]; then
    [[ -z "$archive_path" && "$archive_only" == false ]] || fail '--upload-archive cannot be combined with --archive-path or --archive-only.'
fi

for tool in xcrun python3; do
    command -v "$tool" >/dev/null || fail "Missing $tool. See docs/testflight.md."
done
xcrun --find xcodebuild >/dev/null 2>&1 || fail 'Select a full Xcode installation in Xcode Settings > Locations > Command Line Tools.'

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
release_dir="$repo_dir/build/testflight"
if [[ -n "$upload_archive" ]]; then
    archive_path="$upload_archive"
elif [[ -z "$archive_path" ]]; then
    if [[ "$platform" == 'macos' ]]; then
        archive_path="$release_dir/runsnext-macos-${build_number}.xcarchive"
    else
        archive_path="$release_dir/runsnext-${build_number}.xcarchive"
    fi
fi
archive_path="$(python3 - "$archive_path" <<'PY'
import pathlib
import sys
print(pathlib.Path(sys.argv[1]).expanduser().resolve())
PY
)"
[[ "$archive_path" == *.xcarchive ]] || fail 'The archive path must end in .xcarchive.'

cd "$repo_dir"
mkdir -p "$release_dir"
chmod 700 "$release_dir"
if [[ -z "$upload_archive" ]]; then
    [[ ! -e "$archive_path" ]] || fail "Archive already exists at $archive_path. Use --upload-archive to reuse it, or choose a different --archive-path."
    ./scripts/generate-ios-project.sh
    if [[ "$platform" == 'macos' ]]; then
        scheme='RunsnextMac'
        destination='generic/platform=macOS'
    else
        scheme='RunsnextiOS'
        destination='generic/platform=iOS'
    fi
    printf 'Archiving %s Release build %s…\n' "$platform" "$build_number"
    # macOS App Store installer packages require world-readable app files.
    umask 022
    xcrun xcodebuild archive \
        -project "$repo_dir/ios/Runsnext.xcodeproj" \
        -scheme "$scheme" \
        -configuration Release \
        -destination "$destination" \
        -archivePath "$archive_path" \
        -allowProvisioningUpdates \
        CODE_SIGN_STYLE=Automatic \
        DEVELOPMENT_TEAM=6STBABMQGJ \
        "CURRENT_PROJECT_VERSION=$build_number"
fi

[[ -d "$archive_path" ]] || fail "Archive not found: $archive_path"
python3 - "$archive_path" "$build_number" "$platform" <<'PY'
import pathlib
import plistlib
import re
import subprocess
import sys
from urllib.parse import urlsplit

archive = pathlib.Path(sys.argv[1])
build_number = sys.argv[2]
platform = sys.argv[3]
team = "6STBABMQGJ"
bundle_id = "com.fntune.buildnotifier.ios"

def require(condition, message):
    if not condition:
        sys.exit(f"Error: {message} No upload was attempted.")

def plist(path):
    try:
        with path.open("rb") as handle:
            return plistlib.load(handle)
    except (OSError, plistlib.InvalidFileException) as error:
        sys.exit(f"Error: Cannot read {path}: {error}. No upload was attempted.")

archive_info = plist(archive / "Info.plist")
application_path = archive_info.get("ApplicationProperties", {}).get("ApplicationPath", "")
require(bool(application_path), "The archive has no application product.")
products = (archive / "Products").resolve()
app = (products / application_path).resolve()
require(products in app.parents and app.suffix == ".app" and app.is_dir(),
        "The archive application path is invalid.")
info_path = app / ("Contents/Info.plist" if platform == "macos" else "Info.plist")
info = plist(info_path)
require(info.get("CFBundleIdentifier") == bundle_id, "The archive is not the runsnext app.")
version = info.get("CFBundleShortVersionString", "")
require(isinstance(version, str) and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version),
        "The app marketing version must contain three numeric components.")
require(info.get("CFBundleVersion") == build_number,
        f"The app build number does not match --build-number {build_number}.")
if platform == "ios":
    require(info.get("UIDeviceFamily") == [1], "The app must target iPhone only.")
require(info.get("BNPushEnvironment") == "production", "The app must use production push registration.")
api_url = info.get("BNAPIBaseURL", "")
require(isinstance(api_url, str), "The backend URL is missing.")
try:
    parsed = urlsplit(api_url)
    valid_api = (parsed.scheme == "https" and bool(parsed.hostname)
                 and not parsed.username and not parsed.password
                 and not parsed.query and not parsed.fragment and "$(" not in api_url)
except ValueError:
    valid_api = False
require(valid_api, "The app must have a configured HTTPS backend URL without credentials.")
require(info.get("ITSAppUsesNonExemptEncryption") is False,
        "Confirm the encryption declaration before uploading this release.")

checks = [(app, bundle_id)]
if platform == "ios":
    widgets = [path for path in (app / "PlugIns").glob("*.appex")
               if plist(path / "Info.plist").get("CFBundleIdentifier") == bundle_id + ".widgets"]
    require(len(widgets) == 1, "The archive must contain the runsnext widget extension.")
    widget = widgets[0]
    widget_info = plist(widget / "Info.plist")
    require(widget_info.get("CFBundleShortVersionString") == version
            and widget_info.get("CFBundleVersion") == build_number,
            "The widget and app versions must match.")
    require(widget_info.get("UIDeviceFamily") == [1], "The widget must target iPhone only.")
    checks.append((widget, bundle_id + ".widgets"))

for product, identifier in checks:
    privacy = product / ("Contents/Resources/PrivacyInfo.xcprivacy" if platform == "macos" else "PrivacyInfo.xcprivacy")
    require(privacy.is_file(), f"{product.name} is missing its privacy manifest.")
    verified = subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(product)],
                              capture_output=True)
    require(verified.returncode == 0, f"The code signature for {product.name} is invalid.")
    result = subprocess.run(["/usr/bin/codesign", "-d", "--entitlements", ":-", str(product)],
                            capture_output=True)
    require(result.returncode == 0, f"Cannot inspect entitlements for {product.name}.")
    try:
        entitlements = plistlib.loads(result.stdout)
    except plistlib.InvalidFileException:
        require(False, f"Cannot parse entitlements for {product.name}.")
    expected_app_id = f"{team}.{identifier}"
    id_key = "com.apple.application-identifier" if platform == "macos" else "application-identifier"
    require(entitlements.get("com.apple.developer.team-identifier") == team
            and entitlements.get(id_key) == expected_app_id,
            f"{product.name} must be signed by the runsnext team and App ID.")
    if product == app:
        aps_key = "com.apple.developer.aps-environment" if platform == "macos" else "aps-environment"
        require(entitlements.get(aps_key) in ("development", "production"),
                "The app is missing its APNs entitlement.")
        if platform == "macos":
            require(entitlements.get("com.apple.security.app-sandbox") is True,
                    "The Mac app must enable App Sandbox.")

print(f"Validated runsnext ({platform}) {version} ({build_number}), signing team, and production configuration.")
print(f"Backend: {api_url}")
print("Automatic App Store Connect export will re-sign the archive for distribution.")
PY

printf 'Archive: %s\n' "$archive_path"
if [[ "$archive_only" == true ]]; then
    printf 'Archive validated. Upload later with --build-number %s --upload-archive PATH.\n' "$build_number"
    exit 0
fi

upload_dir="$(mktemp -d "$release_dir/upload-${build_number}.XXXXXX")"
python3 - "$upload_dir/ExportOptions.plist" "$external" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "wb") as handle:
    plistlib.dump({
        "method": "app-store-connect",
        "destination": "upload",
        "signingStyle": "automatic",
        "teamID": "6STBABMQGJ",
        "manageAppVersionAndBuildNumber": False,
        "uploadSymbols": True,
        "testFlightInternalTestingOnly": sys.argv[2] != "true",
    }, handle)
PY
if [[ "$external" == true ]]; then scope='external'; else scope='internal'; fi
printf 'Uploading %s TestFlight build %s…\n' "$scope" "$build_number"
xcrun xcodebuild -exportArchive \
    -archivePath "$archive_path" \
    -exportPath "$upload_dir/export" \
    -exportOptionsPlist "$upload_dir/ExportOptions.plist" \
    -allowProvisioningUpdates
printf 'Upload completed. Wait for Apple processing, then check the %s TestFlight group.\n' "$scope"
printf 'Export records: %s\n' "$upload_dir"
