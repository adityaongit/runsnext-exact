# Capture the iPhone app

README screenshots must come from the running native app. Both capture workflows use Debug demo mode with illustrative builds, so they need no backend or provider token. Simulator capture needs no signing setup; physical iPhone capture requires an installed, signed Debug build. Neither workflow substitutes mockups for app screenshots.

## Simulator requirements

- A Mac with Xcode 26+ selected through `xcode-select`.
- An installed **iOS 26+ Simulator runtime**. Install one from **Xcode → Settings → Components** if needed; downloading Xcode alone does not install a Simulator runtime.
- XcodeGen (`brew install xcodegen`) and Python 3.
- Enough free disk space for the runtime, an iPhone simulator, and the Debug build. The script does not install runtimes or reclaim disk space automatically.

Inspect local availability with:

```sh
xcodebuild -version
xcrun simctl list runtimes
xcrun simctl list devicetypes
```

## Capture the six-image gallery on Simulator

From the repository root:

```sh
./scripts/capture-screenshots.sh
```

The script chooses the newest installed iOS 26+ runtime and a compatible iPhone, preferring iPhone 17 Pro. It builds the app, creates a temporary simulator, installs the Debug build, fixes the status bar, and captures the app directly through `simctl io screenshot`. Its temporary simulator is shut down and removed on completion or failure; existing simulators are untouched.

The complete image set is copied to `docs/images/` only after all captures succeed:

| File | Screen |
| --- | --- |
| `dashboard.png` | Projects home with watched projects and branch summaries in light mode |
| `project-detail.png` | All observed branches and recent runs for a demo project |
| `build-detail.png` | The demo CircleCI build awaiting approval |
| `activity.png` | Recent demo activity grouped by day |
| `settings.png` | Connections, alerts, appearance, and account settings |
| `dark-dashboard.png` | Projects home in dark mode |

`capture-info.txt` records the runtime, device, Xcode version, commit, and working-tree state for provenance. Check the working tree before capturing a release so the recorded source is unambiguous. Generated build artifacts remain under `build/screenshots/` for subsequent runs.

To choose an installed runtime and device explicitly, take their identifiers from `simctl list`:

```sh
./scripts/capture-screenshots.sh \
  --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-0 \
  --device-type com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro
```

The identifiers above are examples; they must exist in your installed Xcode. `--output /absolute/path` changes the output folder. The default settle time is 12 seconds; `--settle-seconds 20` allows more time for slower simulators after each launch. Inspect every capture for a loading screen before publishing. Use `--help` for all options.

## Capture on a physical iPhone

The current README gallery uses **iPhone 17 Pro Simulator running iOS 27.2**. Physical-device capture is also supported using the workflow below. Both methods capture the native Debug app using demo fixtures.

Install a signed Debug build using the [iPhone installation guide](iphone-install.md). Keep the iPhone unlocked, paired with the Mac, and available to Xcode, with Developer Mode enabled. This capture method uses the screenshot command provided by **Xcode 27's `devicectl`**; check your selected Xcode before starting:

```sh
xcrun devicectl list devices
xcrun devicectl device capture screenshot --help
```

From the repository root, set the identifier shown for your own device and the installed app's bundle identifier. The bundle identifier below is the project default; use your `BN_BUNDLE_ID` if you changed it.

```sh
task_device_id='YOUR_DEVICE_IDENTIFIER'
task_bundle_id='com.fntune.buildnotifier.ios'
task_capture_dir="$PWD/docs/images"
mkdir -p "$task_capture_dir"
```

The Debug `--screenshot-appearance` argument sets the app’s appearance for that launch without changing the saved app preference or the iPhone’s appearance schedule. Keep the device’s text size and accessibility preferences unchanged.

Define this helper in the same shell. It relaunches only runsnext, selects the requested demo screen and appearance, and saves a native PNG:

```sh
capture_phone() {
  xcrun devicectl device process launch \
    --device "$task_device_id" --terminate-existing \
    "$task_bundle_id" -- --demo --screenshot-screen "$1" --screenshot-appearance "$2" &&
  sleep 4 &&
  xcrun devicectl device capture screenshot \
    --device "$task_device_id" \
    --destination "$task_capture_dir/$3"
}

capture_phone dashboard light dashboard.png
capture_phone project-detail light project-detail.png
capture_phone build-detail light build-detail.png
capture_phone activity light activity.png
capture_phone settings light settings.png
capture_phone dashboard dark dark-dashboard.png
```

Inspect each image while the phone is available. If the screen is still transitioning, wait for the expected screen and repeat that capture. Save `dark-dashboard.png` only after confirming that the app is visibly in dark mode.

After capture, reopen the app without screenshot or demo arguments to return to the live account and saved appearance:

```sh
xcrun devicectl device process launch \
  --device "$task_device_id" --terminate-existing "$task_bundle_id"
```

Record the device model, iOS version, Xcode version, source commit, capture date, and demo launch arguments in `docs/images/capture-info.txt`. Do not commit device identifiers, device names, or account details. Physical screenshots retain the iPhone's actual status bar; the Simulator-only status bar override does not apply here.

## Debug launch contract

Screenshot navigation requires both `--demo` and `--screenshot-screen`, followed by one of:

- `dashboard`: select the Projects tab and reset its navigation path.
- `project-detail`: select Projects and open the illustrative API project (`circleci:api`).
- `build-detail`: select Projects and open the demo approval workflow (`circleci:demo-approval`).
- `activity`: select the Activity tab.
- `settings`: select the Settings tab.
- `onboarding`: show guided setup using the demo workspace; available for an additional setup capture outside the six-image gallery.

Add `--screenshot-appearance light` or `--screenshot-appearance dark` to lock the appearance for a capture. This launch override does not write the user’s System/Light/Dark preference. Screenshot sessions keep the Debug preview awake while it is open; launching the app normally restores regular behavior. These arguments are for Debug previews and must not enable demo data, navigation, or appearance overrides in Release builds. Normal demo mode continues to work with `--demo` alone. Screenshot fixtures are illustrative; they do not prove live monitoring or notification delivery.

The Simulator script uses English, the standard Large text size, portrait orientation, a 9:41 status bar, and full battery. Its fresh simulator avoids earlier navigation state or account data appearing in a capture. Physical captures use the phone's current language, status bar, and text settings.

## Review before publishing

Open all six PNGs and check the following:

- The expected app screen is visible, with no launch screen, alert, keyboard, or permission dialog.
- Text is readable and unclipped; the Light and Dark images show the intended appearance.
- The project screen shows branch summaries; the build detail screen shows the expected branch, workflow jobs, and approval control.
- Settings shows sample connections and the appearance picker. Its notification state is demo data, not evidence of live delivery.
- No personal accounts, provider secrets, or private project data appear.

Keep a caption beside the README gallery identifying the capture device, OS version, and **illustrative demo data**. Commit the PNGs and their provenance file with the README that references them.

If neither a suitable Simulator runtime nor a connected iPhone is available, or captures have not passed visual review, omit the image gallery from the published README and link to this guide from the preview section. Do not publish broken image links or replacement images that imply the native app was captured. Add the gallery only when all referenced files exist.
