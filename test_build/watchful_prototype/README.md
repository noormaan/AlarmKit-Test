# Watchful — iOS prototype

A minimal haptic-anchor prototype. Not the product, and not related to the watch's UI;
this exists to feel the core loop on a phone.

`Watchful.ipa` is prebuilt and unsigned. Install it with Sideloadly (a free Apple ID works).

Status: **works as intended on device** (iPhone 15, iOS 26.6), confirmed 2026-11-28.

---

## What it does

- **HH / MM / SS wheel selectors** for the cue interval.
- **Start / Stop** button.
- **One cue**: a single steady hum, **exactly 1 second**.
- **Cycle = interval + 1 s.** The interval is measured from the *end* of the cue, so cues
  never drift by the cue's own length.
- **Screen blacks out after 10 s** of no touch — pure black, with the status bar and system
  overlays hidden too. Tap anywhere to bring the controls back.
- **The screen is held awake for the whole session**, because iOS stops haptics the moment
  the app leaves the screen.

---

## Behaviour details

### Cycle timing

One cycle is the cue plus the user's interval, so cue *n+1* begins `interval + 1 s` after
cue *n* began. Because that is a constant, it is driven by a **single repeating timer**
rather than chaining each cue off the previous cue's completion callback.

The chaining version was tried first and abandoned: anything that cancelled the pending
callback silently killed the schedule while the UI still claimed to be "Running". A
constant-cadence timer removes that failure mode entirely.

### Blackout (10 s)

A separate, presentation-only timer. The session keeps running underneath it.

- Pure black, so on an OLED iPhone those pixels are genuinely off — a real power saving,
  unlike the watch's always-on IPS backlight.
- `.statusBarHidden(true)` and `.persistentSystemOverlays(.hidden)` while dimmed, so the
  clock, battery, Wi-Fi and home indicator disappear too and the screen is actually dark.
- Any tap on the black screen restores the UI and restarts the 10 s timer.
- **Deliberately no hint text.** No "tap to wake" prompt; the black screen is blank.
- Suppressed while the info sheet is open, so the screen cannot dim behind it.
- Haptic cues do *not* count as interaction — otherwise the screen would never dim during a
  long session.

### Keep awake vs blackout

These are two different things and are easy to confuse:

| | Keeps haptics working? | How |
|---|---|---|
| `isIdleTimerDisabled` | **Yes** — required | Stops the phone auto-locking |
| Blackout | No | Only hides the UI; a power optimisation on top |

Rendering black without disabling the idle timer would let the phone lock, which suspends
the app and stops cues. The idle timer is the functional requirement; the blackout is the
saving.

### Pause and resume

- **`willResignActive`** — stops only the in-flight cue. This notification also fires for
  Control Centre, the notification shade and call banners, which are *not* backgrounding, so
  the session must not be torn down here. Doing that would fire a spurious extra cue on
  return.
- **`didEnterBackground`** — the real backgrounding signal. Pauses the session, clears
  timers, stops the cue, releases the idle timer, and records how many cues had played.
- **`didBecomeActive`** — if paused, rebuilds the `CHHapticEngine` (it is dead after
  suspension) and resumes. Nothing is created on a normal foreground when no session is
  running.

The app reports the pause rather than silently pretending: the status section shows
"Paused after *N* cue(s)". Without that, a session interrupted by a lock would report
elapsed time for cues that never fired.

---

## The iOS constraint that shapes everything

**Haptics only work while the app is on screen.** Locking the phone or switching apps
suspends the app, and the Taptic Engine stops.

This was measured, not assumed — see [`../ios_haptics_background/README.md`](../ios_haptics_background/README.md)
for the test app and its results. Summary of that round (iPhone 15, iOS 26.6):

- Background **audio** survives locking, and keeps the process alive.
- Custom **haptics** do not fire in the background even with the process alive — the block
  is on haptic actuation, not on process liveness.
- `AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)` also failed in the background,
  contradicting the widely repeated Stack Overflow claim that audio background mode fixes it.
- **AlarmKit was not tested** (needs the iOS 26 SDK). It is the only remaining candidate,
  and the only Apple-designed path for scheduled alerts. It gives system vibration only, not
  custom patterns.

Consequences for the product: on iOS, keeping the screen awake is the only way to deliver
designed haptics. Android has no such limit — a foreground service allows the screen to be
off and locked.

---

## Install

1. Download Sideloadly from [sideloadly.io](https://sideloadly.io/).
2. Connect the iPhone by USB.
3. Drag `Watchful.ipa` into Sideloadly.
4. Enter your Apple ID **in Sideloadly only**.
5. Trust the developer cert: **Settings → General → VPN & Device Management**.
6. Launch from the **home screen**.

Free Apple ID: 7-day validity, 3-app limit, and the limit counts *concurrently installed*
apps — uninstall the diagnostics when done with them. Bundle id is
`com.smitjadav.watchful.prototype`; if Sideloadly says it is taken, use its
**Change Bundle ID** option.

---

## App icon

`App_Icon.png` at the project root is the master: **1024×1024, PNG, no alpha**. A radial
burst — white bars fading to gray around a black field.

Included in the shipped `.ipa`: `Icon-20/29/40/60@{2x,3x}.png` at the bundle root,
`iTunesArtwork.png` for the store, plus `CFBundleIconFiles` / `CFBundleIconName` in
`Info.plist`.

### Why the asset catalog is not used

`Assets.xcassets` is present and correct, but `actool` **fails on this machine**:

```
Assets.xcassets: error: Failed to locate any simulator runtime matching options
```

Asset-catalog compilation needs a simulator runtime and none is installed. So the catalog is
excluded from the build (`project.yml` → `excludes:`) and icons are injected into the bundle
directly, which needs no runtime.

On a machine with Xcode 26 and an iOS runtime installed, delete the `Assets.xcassets` line
from `excludes:` and the catalog path works normally.

---

## Rebuilding

```sh
cd test_build/watchful_prototype
xcodegen generate   # required after adding/removing/renaming a source file

xcodebuild -project Watchful.xcodeproj -target Watchful \
  -configuration Release -sdk iphoneos ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
  CONFIGURATION_BUILD_DIR=/tmp/wf_build

# inject icons (see "App icon" above), then:
rm -rf /tmp/wf_ipa && mkdir -p /tmp/wf_ipa/Payload
cp -R /tmp/wf_build/Watchful.app /tmp/wf_ipa/Payload/
xattr -cr /tmp/wf_ipa/Payload/Watchful.app
(cd /tmp/wf_ipa && zip -qry /Users/smitjadav/Projects/Watchful/test_build/watchful_prototype/Watchful.ipa Payload)
```

Two build notes:

- **`-target`, not `-scheme`.** The scheme route fails on this machine because Xcode 15.2
  cannot resolve an iOS 26 destination.
- **`xcodegen generate` after any file rename.** The generated project embeds source
  filenames, so renaming a `.swift` file breaks the build until regenerated.

---

## Files

| File | Purpose |
|---|---|
| `Watchful/WatchfulApp.swift` | App entry, dark colour scheme |
| `Watchful/ContentView.swift` | Main screen, blackout overlay, info sheet |
| `Watchful/DurationSelector.swift` | HH/MM/SS wheel pickers |
| `Watchful/Cue.swift` | The single 1-second steady hum |
| `Watchful/HapticPlayer.swift` | `CHHapticEngine` wrapper, rebuild-on-foreground |
| `Watchful/SessionEngine.swift` | Scheduling, blackout, keep-awake, lifecycle |
| `project.yml` | XcodeGen manifest |
| `App_Icon.png` | Master icon |

---

## Code notes

- `SessionEngine` and `HapticPlayer` are both `@MainActor`: all their state drives SwiftUI,
  and they touch main-actor-isolated `UIApplication` properties.
- `CHHapticEngine`'s `stoppedHandler` / `resetHandler` fire on a Core Haptics queue, not
  main, so the state they mutate is only touched after hopping to main.
- Typechecks clean in both Swift 5 mode and `-strict-concurrency=complete`.
- `deinit` deliberately avoids `UIApplication`, which is not guaranteed to run on main.

### Review history

This prototype was corrected iteratively rather than written once. Notable bugs found and
fixed, recorded because several were subtle:

- `.onTapGesture` on an ancestor view competed with child controls, swallowing first taps.
- An engine-wide `@Published` update per half-second rebuilt the whole form and made the
  wheel pickers unresponsive mid-scroll.
- `simultaneousGesture` with `drag(minimumDistance: 0)` swallowed every touch in the form.
- `willResignActive` treated as backgrounding caused spurious cues on return.
- Pattern selection was plumbed through four layers; removed when the catalog became one cue.

**This is a feel-the-loop prototype.** Its session and lifecycle logic is worth rewriting
deliberately for the real product rather than extending it.
