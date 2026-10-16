# Capture the iPhone app

README screenshots must come from the running native app. The screenshot workflow uses Debug demo mode with illustrative builds, so it needs no backend, provider token, Apple account, or signing setup. It does not substitute mockups for app screenshots.

## Requirements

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

## Capture all four screens

From the repository root:

```sh
./scripts/capture-screenshots.sh
```

The script chooses the newest installed iOS 26+ runtime and a compatible iPhone, preferring iPhone 17 Pro. It builds the app, creates a temporary simulator, installs the Debug build, fixes the status bar, and captures the app directly through `simctl io screenshot`. Its temporary simulator is shut down and removed on completion or failure; existing simulators are untouched.

The complete image set is copied to `docs/images/` only after all captures succeed:

| File | Screen |
| --- | --- |
| `dashboard.png` | Builds dashboard in light mode |
| `build-detail.png` | The demo CircleCI build awaiting approval |
| `activity.png` | Recent demo activity |
| `dark-dashboard.png` | Builds dashboard in dark mode |

`capture-info.txt` records the runtime, device, Xcode version, commit, and working-tree state for provenance. Check the working tree before capturing a release so the recorded source is unambiguous. Generated build artifacts remain under `build/screenshots/` for subsequent runs.

To choose an installed runtime and device explicitly, take their identifiers from `simctl list`:

```sh
./scripts/capture-screenshots.sh \
  --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-0 \
  --device-type com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro
```

The identifiers above are examples; they must exist in your installed Xcode. `--output /absolute/path` changes the output folder. `--settle-seconds 8` allows extra time for slower simulators after each launch. Use `--help` for all options.

## Debug launch contract

Screenshot navigation requires both `--demo` and `--screenshot-screen`, followed by one of:

- `dashboard`: select the Builds tab and reset its navigation path.
- `build-detail`: select Builds and open the demo approval workflow (`circleci:demo-approval`).
- `activity`: select the Activity tab.

These arguments are for Debug previews and must not enable demo data or navigation overrides in Release builds. Normal demo mode continues to work with `--demo` alone. Screenshot fixtures are illustrative; they do not prove live monitoring or notification delivery.

The capture process uses English, the standard Large text size, portrait orientation, a 9:41 status bar, and full battery. A fresh simulator avoids earlier navigation state or account data appearing in a capture.

## Review before publishing

Open all four PNGs and check the following:

- The expected app screen is visible, with no launch screen, alert, keyboard, or permission dialog.
- Text is readable and unclipped; the Light and Dark images show the intended appearance.
- The detail screen shows the expected branch, workflow jobs, and approval control.
- No personal accounts, provider secrets, or private project data appear.

Keep a caption beside the README gallery: **“Native app screenshots using illustrative demo data.”** Commit the PNGs and their provenance file with the README that references them.

If a runtime is unavailable or captures have not passed visual review, omit the image gallery from the published README and link to this guide from the preview section. Do not publish broken image links or replacement images that imply the native app was captured. Add the gallery only when all referenced files exist.
