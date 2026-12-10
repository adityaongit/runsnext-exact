# Install on your iPhone

runsnext can be installed directly from this repository as a signed development build. It requires **iOS 26 or later**, **Xcode 26 or later**, and a Mac with enough space for a device build. This does not require a Simulator runtime.

## Prepare the phone and signing

1. Connect the iPhone to your Mac, unlock it, and accept **Trust This Computer** if prompted. Open Xcode's device window and let Xcode finish preparing the phone.
2. On the iPhone, enable **Settings → Privacy & Security → Developer Mode**, restart when prompted, and confirm enabling it after the restart. Keep the phone unlocked during installation. See [Apple's Developer Mode instructions](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
3. Add your Apple Account in **Xcode → Settings → Apple Accounts** (called **Accounts** in some versions) and select your Apple Developer Program team. The current app requires a paid program team because it uses Sign in with Apple and Push Notifications; a free Personal Team cannot provision the app's current capabilities. See [Apple's supported iOS capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-ios) and [developer account overview](https://developer.apple.com/help/account/basics/about-your-developer-account).
4. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and ensure Python 3 is available. In Xcode Settings → Locations, select your Xcode installation for Command Line Tools.

The installation script uses automatic signing. Xcode may create or update development certificates, App IDs, and provisioning profiles, and register the selected iPhone on your team. Your account needs permission for those operations. It uses the account already signed into Xcode; no password, signing key, or Apple token belongs in the script or this repository.

## Configure your build

From the repository root, copy the local configuration if you have not created it:

```sh
cp -n ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig
```

Edit the ignored `ios/Config/Local.xcconfig`:

```xcconfig
RUNSNEXT_DEVELOPMENT_TEAM = YOUR_TEAM_ID
RUNSNEXT_BUNDLE_ID = com.yourcompany.runsnext
RUNSNEXT_APP_GROUP = group.com.yourcompany.runsnext
RUNSNEXT_API_BASE_URL = https:/$()/your-backend.vercel.app
RUNSNEXT_PRIVACY_URL = https:/$()/your-domain.example/privacy
RUNSNEXT_SUPPORT_URL = https:/$()/your-domain.example/support
```

Use App IDs and an App Group owned by your team. The widget extension uses the app bundle ID with `.widgets` appended. The app needs Sign in with Apple, Push Notifications, App Groups, and Keychain Sharing; the extension needs the same App Group and the shared widget-reader Keychain group. Follow the full [iOS configuration guide](../ios/README.md#open-and-configure) if Xcode cannot provision these automatically.

For live builds, deploy and configure the [backend](../backend/README.md) first. Its Apple audience and APNs bundle ID must match `RUNSNEXT_BUNDLE_ID`. The URL must be reachable from your iPhone; `localhost` on the phone does not refer to the Mac. Debug builds use APNs sandbox. Without a backend origin, the app displays setup instructions and cannot sign in or load your builds.

## Build, install, and launch

Find the phone's hardware UDID in Xcode's device window, or list physical iPhone names and UDIDs:

```sh
xcrun xcdevice list | python3 -c 'import json, sys; [print(d["name"], d["identifier"]) for d in json.load(sys.stdin) if not d.get("simulator") and d.get("modelCode", "").startswith("iPhone")]'
```

Use the hardware UDID, which is the `identifier` field in `xcdevice` output. A CoreDevice UUID shown by some versions of `devicectl list devices` is a different identifier. Xcode 27 marks `xcdevice` deprecated, but it still provides the destination identifiers needed for this script; installation and launching use `devicectl`.

Use that UDID explicitly so the script cannot choose a different phone:

```sh
./scripts/install-on-iphone.sh --device YOUR_IPHONE_UDID
```

You can provide a team for this invocation without changing local configuration:

```sh
./scripts/install-on-iphone.sh --device YOUR_IPHONE_UDID --team YOUR_TEAM_ID
```

The script checks the selected device, regenerates the Xcode project, builds Debug with signing enabled, installs the app and embedded widget extension, and launches it. It replaces the existing development app with the same bundle ID; it does not erase the phone or uninstall other apps. Build output is stored in ignored `build/iphone/`.

For a UI walkthrough before connecting a backend:

```sh
./scripts/install-on-iphone.sh --device YOUR_IPHONE_UDID --team YOUR_TEAM_ID --demo
```

`--demo` displays illustrative sample builds and refuses provider actions. It does not verify sign-in, notifications, widgets with live data, or server integrations. Demo mode applies only to that process launch: after the app exits, opening it from the Home Screen starts the normal configured app. The flag is available only in Debug builds and does not bypass signing requirements.

## If installation stops

| Message or symptom | Next step |
| --- | --- |
| No matching phone or phone unavailable | Reconnect and unlock it, accept trust, enable Developer Mode, and check the device in Xcode. Use the hardware UDID rather than the device name or CoreDevice ID. |
| Missing team or account | Add your Apple Developer Program account in Xcode and set the team ID locally or with `--team`. |
| App ID or App Group unavailable | Choose identifiers owned by your team and update `Local.xcconfig` and the backend configuration together. |
| Signing or provisioning denied | Check account permissions and enabled capabilities in Xcode's Signing & Capabilities. The script preserves Xcode's specific error output. |
| App installed but cannot launch | Unlock the phone and resolve any Developer Mode or developer trust prompt, then retry. |
| App opens to setup instructions | Set the deployed backend origin in `Local.xcconfig` and rebuild, or explicitly launch the Debug demo. |

Once live configuration is available, follow the [device verification checklist](../ios/README.md#behavior-and-verification). Direct installation alone does not validate APNs delivery, account flows, or provider actions. For beta distribution to other people, use the [TestFlight release checklist](ios-release.md).
