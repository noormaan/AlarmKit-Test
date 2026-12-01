# AlarmKit Buzz Test (iOS 26+)

Minimal test app to feel how iOS 26 **AlarmKit** alarms buzz on a real iPhone (Ring vs Silent mode, locked screen, default sound vs Watchful bell).

## What's inside
- `AlarmKitTest/` — Main SwiftUI app with 3 test buttons (Default Sound alarm in 10s, Watchful Bell alarm in 10s, 10s Timer) + Cancel All.
- `AlarmKitWidget/` — Minimal Live Activity widget extension (required by AlarmKit).
- `Shared/WatchfulAlarmMetadata.swift` — Shared metadata type between the app and widget.
- `project.yml` — XcodeGen spec targeting iOS 26.0.

## How to build in the cloud (GitHub Actions)
1. Push this repo to GitHub (private or public).
2. Open the **Actions** tab on GitHub → select **Build AlarmKit Test IPA** → click **Run workflow** (or it runs automatically on push).
3. Wait ~2–3 minutes for it to finish, then download **`AlarmKitTest-IPA`** from the **Artifacts** section and unzip it to get `AlarmKitTest.ipa`.

## How to install with Sideloadly
1. Make sure you have **2 free app slots** available on your free Apple ID (this app + its widget extension use 2 of your 3 slots). If you have other test apps installed, uninstall one first.
2. Open **Sideloadly**, connect your iPhone by USB, and drag `AlarmKitTest.ipa` into Sideloadly.
3. Under **Advanced Options**, make sure **Remove PlugIns / Remove extensions** is **NOT** checked (AlarmKit needs its widget extension).
4. Click **Start** and sign in with your Apple ID inside Sideloadly.
5. Open **AlarmKit Test** on your iPhone, tap a button, allow Alarm permission, lock your phone, and wait 10 seconds.
