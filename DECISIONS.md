# Watchful — Decisions

Recorded decisions for the **mobile** product. The watch firmware's specs live in `docs/`
and its current state in `PROJECT_STATE.md`; this file is where choices get written down
with their reasoning so they are not re-litigated.

Format: newest first. Each entry says what was decided, why, and what it costs.

---

## 2026-12-08 — Strikes terminology, fade-to-0% paired Object ducking, 10% chart ticks, & new #636363 icon grey

**Decided.**
- **Brand palette:** Accent **`#FFA600`** (HSB 39.06°, 100%, 100%) and brand grey **`#636363`** on pure black. Updated `Watchful/AppIcon.icon/Assets/App_Icon.svg` with the diagonal `#FFA600` Keisaku stick and 6 radial `#636363` dial ticks.
- **Terminology:** Renamed Zazen `Interval` → **`Strikes`** (`Strikes` slider, `Strike Patterns`, no `Total Duration` pill, collapsible under `#FFA600` `Edit ⌄`), Object `Cues` → **`Points`** and `Total Loop` → **`Loop Duration`**, Zen `Cue` → **`Strike`**, and Lock Screen widget subtitles to **`Strike at X`** (Active) / **`Zen at Rest`** (Inactive).
- **Zazen Strikes & Paired Object rules:**
  - First strike waits the full interval after pressing `Start` (no immediate strike).
  - Removed the 50% Object cap; when Strikes is ON, Object locks to **Smooth**, requires a **1-minute minimum** Strikes interval, and runs a clean fade-to-zero envelope around every strike: **3s fade `100% → 0%`** → **2s silent pause** → **Strike** → **2s silent pause** → **3s fade `0% → 100%`** (driven live at 30 Hz without a conflicting `CHHapticParameterCurve`, hardware-muted at `0%`).
  - Haptic Editor supports **`0.0s – 3.0s` Gap** (keeping `0.1s` minimum visual separation on chart blocks), **10% intensity increments** (`0% – 100%`) across both dragging and presets, and subtle `UISelectionFeedbackGenerator` ticks when dragging blocks/points.

---

## 2026-12-04 — Renamed to Keisaku, #FFA600 accent, "Be Conscious", text-only Lock Screen widget

**Decided.**
- Product name changed from **Watchful** to **Keisaku** (bundle ID kept as `com.smitjadav.watchful.prototype` for prototype continuity on Sideloadly).
- New minimalist vertical-bar logo (`App_Icon.svg`) and brand accent colour **HSB (39.06°, 100%, 100%) / `#FFA600`** on pure black.
- Zen alarm prompt title changed to **`Conscious Now`**; Lock Screen widget simplified to text-only (`Active` / `Paused` / `Inactive`).
- Off-hours Zen resume: explicitly tapping **Resume Zen** (or enabling Zen) outside `From–To` now activates immediately — early morning bridges straight into `From`, and late night stays active for **+1 hour** (repeatable if resumed again).
- Navigation split into 2 bottom tabs (**Zazen** and **Zen**) with no redundant top tab titles and centered floating action pills (`Start` / `Stop`, plus `Paused` in Zen) matching iOS 26's 2-tab pill width. Zazen separates **Interval** (default ON) and **Object** (default OFF) into their own cards (Object snaps to top on scroll). Both modes share the reusable **Haptic Editor** (Pattern selector + interactive chart + Cues / Duration / Gap sliders): Interval is **Sharp-only** (`1–10 cues`, replacing the old 1–3s Duration slider, with `Test Haptic`), while Object supports **Sharp** and **Smooth** (`2–10 cues`, continuous Core Haptics `CHHapticParameterCurve`) and runs at **50% intensity** when paired with Interval.
- DND during Zazen: iOS does not allow third-party apps to toggle Do Not Disturb / Focus programmatically; handled via a Shortcuts Personal Automation on the user's device.

---

## 2026-12-01 — Mode names locked: Zazen & Zen, plus Control Center quick-pause

**Decided.**
- **Zazen** (formerly SIT) — sitting practice, foreground custom 1 s haptic with OLED blackout.
- **Zen** (formerly LIFE) — daily awareness AlarmKit cues:
  - Interval: **5 to 120 minutes** in 5-minute steps.
  - Daily timeframe: morning start time to night end time (silent outside).
  - Cue: **Haptic only** (`silence.caf`, default) or **Watchful Bell** (`bell.caf`).
  - Alarm prompt: Title **`Be Aware Now`**, dismiss button **`Aware`**.
  - Unattended-phone protection: Zen schedules in **3-alarm rounds** separated by a **1-hour quiet pause** (repeating inside the daily window). Tapping **`Aware`** runs a background `LiveActivityIntent` (`AwareStopIntent`) that resets the 3-alarm counter immediately — so normal intervals run continuously while the user is with the phone, and if left unattended, Zen automatically rests 1 hour after every 3 missed cues instead of buzzing nonstop.
  - Automatic handoff: starting Zazen pauses Zen; stopping Zazen resumes Zen.
- **Control Center & Shortcuts (`Watchful Zen`):**
  - Built-in Control Center tile (`ControlWidget`) silently cycles **On → Pause 1h → Pause 2h → Pause 3h → Off → On** without opening the app.
  - Five silent background `AppIntent`s (`Turn Off Zen`, `Pause Zen for 1/2/3 Hours`, `Resume Zen`) let an Apple Shortcut ("Choose from Menu") in Control Center present a Focus-style inline menu without opening Watchful.

**Why.** Third-party iOS Control Center widgets cannot open inline system popups like Apple's Focus button. Combining a silent tap-to-cycle Control Center tile with silent Shortcuts actions gives both zero-setup Control Center control and a Focus-style menu without ever launching the app. Pausing for 1–3 hours schedules upcoming Zen alarms starting at `pausedUntil`, so Zen resumes automatically without reopening the app.

---

## 2026-12-01 — AlarmKit verified on device, including haptic-only mode

**Decided.** LIFE mode supports **both** sound (Watchful bell) and **haptic-only** cues via AlarmKit. Haptic-only is implemented by passing a bundled 1 s silent audio file (`silence.caf`) to `AlertConfiguration.AlertSound.named("silence.caf")`.

**Measured, not assumed.** Built `test_build/ios_alarmkit_test/` via GitHub Actions (`macos-26` / Xcode 26) and sideloaded onto iPhone / iOS 26.6 with Sideloadly:
- Default alarm sound, bundled Watchful bell (`bell.caf`), and silent haptic-only (`silence.caf`) all fire reliably with the phone locked.
- Silent haptic-only vibrates cleanly in both Ring and Silent modes with zero audible sound (subject only to the user's iOS *Settings → Sounds & Haptics → Haptics* preference).

**Why.** AlarmKit has no built-in `.none` sound option, yet LIFE mode must work silently in offices, meetings, and quiet spaces. Using a silent alarm tone achieves vibration-only delivery cleanly and is App Store–safe (Guideline 2.5.4 targets silent background audio keeping a process alive, not AlarmKit alert tones).

**Build workflow.** Cloud builds on GitHub Actions (`macos-26`) + Sideloadly produce installable iOS 26 `.ipa`s in ~1 minute without upgrading the local macOS Ventura 13.7.8 machine. Note: the main app + required AlarmKit widget extension consume 2 of a free Apple ID's 3 active sideload slots.

---

## 2026-12-01 — Two modes: SIT and LIFE

**Decided.** The app has two cue-delivery modes, because the two jobs need opposite
delivery mechanics:

- **SIT** — a sitting session. The app runs in the foreground, plays the designed 1 s
  custom haptic, and holds the screen awake with a blackout. Already built as the iOS
  prototype (`test_build/watchful_prototype/`).
- **LIFE** — practice woven through ordinary life. **AlarmKit system alarms** ring at a
  fixed interval across the day and keep ringing until dismissed. They work with the app
  closed, the phone locked, and silent mode on, and they surface on a paired Apple Watch.

**Why.** Meditation is not only something done while sitting; daily life sweeps attention
away, and dedicated practitioners want cues they *cannot miss*. iOS forbids background
custom haptics (measured), so unmissable delivery requires the system alarm path — AlarmKit
is the only API that rings through Silent and Focus from a closed app. One mode with two
personalities was the firmware's compromise; two honest modes is the fix.

**What LIFE mode looks like.** Interval choices 15 / 30 / 60 min; a **fixed daily window**
(e.g. 07:00–22:00) outside which nothing rings; the bell as the alarm sound; a single
**Stop** button per alarm; one "stop everything" control in the app.

**AlarmKit facts this design rests on** (verified against Apple's sample and the
`hinata-platform/alarm_kit` wrapper):

- There is **no interval recurrence** — only a fixed time on chosen weekdays — so a day's
  LIFE set is N **one-time alarms** scheduled together, with launch-time reconciliation
  (cancel unknown, reschedule missing) and stable IDs per slot.
- The alarm cap is **unpublished**; empirically far above 64 (a figure that belongs to
  pending *local notifications*, not AlarmKit). 48/day is safe in practice; the code must
  still catch `maximumLimitReached`.
- A **widget extension (Live Activity) is required** — without it the system may drop the
  alarm silently. Also required: `NSAlarmKitUsageDescription` and its own authorization
  prompt (separate from notifications).
- Alarm sound must be a bundled file under 30 s — the firmware's **3 s bell trim fits
  exactly**, carrying the sound identity over.

**Costs.** LIFE mode requires iOS 26+, the widget extension, and a second authorization
ask. Alarm semantics are intrusive by design: a full-screen alert that rings until
stopped. SIT mode keeps its iOS 16+ floor.

**Rules between the modes.** Only one runs at a time. Starting SIT pauses LIFE; ending SIT
resumes it automatically. Nothing rings outside the daily window.

**Deferred, decided against for now.** No acknowledgment counting; no snooze button. Both
are candidates to add later — the Stop tap is the natural hook for counting if it returns.

---

## 2026-12-01 — Alarm haptics are the system's, not ours

**Decided.** Accept that LIFE-mode alarms use the **system alarm haptic**, which the app
cannot configure — no strength, pattern, or duration control exists in AlarmKit.

**Why.** Asked whether AlarmKit's haptic matches the prototype's 1 s hum: it does not and
cannot. AlarmKit's API exposes only the sound; the vibration is whatever the system alarm
does, shaped by the user's own Sounds & Haptics settings. It is the alarm-grade haptic —
strong and unmissable — and it is not 1 s: an alarm rings until dismissed, haptic synced
to the looping sound.

**Cost.** LIFE cues feel like alarms, by definition. The designed 1 s hum exists only in
SIT mode. This is the accepted trade for delivery that cannot be missed.

---


## 2026-11-28 — Mobile is a new product, not a port

**Decided.** The only thing carried over from the watch is the **objective**: give the user
an anchor, through haptic or sound, so they can return to the present moment. Everything
else is being designed fresh — UI, modes, haptic patterns, sounds, and new functionality.

**Explicitly discarded:** the Box/Lit Cell grid, 240×240 canvas, 20 px padding, bitmap fonts,
black/white/gray-only palette, DHYN/ACTV/SLEP/STOP, the trigger-count model and overdrive
burst, period steps, the battery/volume/period bar idiom, the 3 s bell trim with 20 ms fade,
triple-tap edit mode, 10 s auto-sleep, and the light-sleep timer wake.

**Why.** The phone is a different device with different constraints and different
affordances. Porting the watch's visual language would fight the platform for no benefit.

---

## 2026-11-28 — iOS background haptics are not available; design around it

**Decided.** Do not attempt to deliver custom haptics while the app is backgrounded on iOS.
Keep the haptics, and require the app to be on screen — keep the display awake for the
session and black it out instead of sleeping.

**Measured, not assumed.** A purpose-built test (`test_build/ios_haptics_background/`)
established on an iPhone 15 / iOS 26.6:

- Background **audio** survives locking and keeps the process alive.
- Custom **`CHHapticEngine` patterns do not fire in the background**, even with the process
  demonstrably running. The gate is haptic actuation, not process liveness.
- **`kSystemSoundID_Vibrate` also fails** in the background, contradicting the common
  Stack Overflow claim that audio background mode makes it work.
- **AlarmKit was not tested** — it needs the iOS 26 SDK, which needs Xcode 26, which needs
  macOS Sequoia 15.6+.

**Costs.** iOS haptic sessions are foreground-only, so the screen must stay awake. Battery
cost is a bright-for-an-hour problem mitigated by the blackout (see below). A user who locks
the phone loses the session — accepted as self-correcting behaviour, with an in-app note at
the point of choosing haptics rather than an onboarding screen.

**Open.** AlarmKit is the only untested iOS path. It gives system vibration only (no custom
pattern) but does fire on a locked phone with the app closed. Worth testing once on Xcode 26.

---

## 2026-11-28 — Keep-awake, and blackout as a separate concern

**Decided.** Treat two mechanisms as distinct and never conflate them:

- **`isIdleTimerDisabled`** — the *functional* requirement. Without it the phone locks, iOS
  suspends the app, and cues stop.
- **Blackout after 10 s** — a *power optimisation* on top. Pure black, status bar and system
  overlays hidden, tap anywhere to restore.

**Why.** Rendering black without disabling the idle timer is the obvious-looking mistake: the
screen is visibly dark, yet the phone still auto-locks and haptics silently stop.

**Note.** Pure black on an OLED iPhone means those pixels are genuinely off — a real saving,
unlike the watch's always-on IPS backlight. The watch's C1 hardware note explains why black
is not a per-pixel power-off there.

---

## 2026-11-28 — Pause honestly on backgrounding

**Decided.** When the app actually backgrounds, pause the session and report what was missed
("Paused after *N* cue(s)"). Pause on `didEnterBackground`, not `willResignActive`.

**Why.** `willResignActive` also fires for Control Centre, the notification shade and call
banners, which do not background the app. Pausing there caused a spurious extra cue on return.
Separately, a session that keeps counting elapsed time for cues that never fired is dishonest
data, which matters as soon as sessions are recorded.

---

## 2026-11-28 — Cue cadence uses a single repeating timer

**Decided.** Drive cues from one repeating timer with a constant cycle (cue duration +
interval), rather than chaining each cue off the previous cue's completion callback.

**Why.** The chained version was implemented first and was fragile: any code path that
cancelled the pending callback — including merely opening Control Centre — ended the
schedule silently while the UI still said "Running".

---

## 2026-11-28 — App icon: flat PNG, no alpha

**Decided.** Ship a single `1024×1024` PNG with no alpha channel and no baked rounded corners;
iOS applies the mask.

**Why.** SVG is not accepted for app icons. Alpha is the usual export trap and is rejected.

---

## Open questions

- **iOS minimum version.** Sharpened by the two-mode decision: **SIT mode runs on iOS 16+**
  (current prototype floor); **LIFE mode requires iOS 26+** (AlarmKit). Choose per-app
  minimum (26, one code path) vs 16 with LIFE gated behind availability checks.
  Undecided.
- **Apple Watch as a target.** `WKExtendedRuntimeSession` (mindfulness type, 1 h) allows
  custom-cadence haptics with the screen off — better delivery than the iPhone offers, at
  the cost of a fixed ~9-pattern haptic vocabulary. Deferred; LIFE-mode alarms already
  surface on a paired watch without a watchOS app.
- **Competitive overlap.** Apple's built-in Mindfulness app, Miratick ("Mindful Anchor"),
  and Present Anchor all deliver wrist prompts for awareness. Differentiation is structure
  (SIT/LIFE), feel (custom SIT patterns), and no biometrics. "Anchor" as a product word is
  taken by two of them.
- **Sound as an anchor.** Sound has a legitimate background path on iOS (background audio),
  whereas haptics do not. An audio-session trick to keep haptics alive was considered and
  rejected: it requires audible content for the whole session, and a near-silent loop
  purely to hold the session open is Guideline 2.5.4 rejection territory.
- **Stack.** Expo + React Native + TypeScript is the current lean — but LIFE mode needs
  AlarmKit, which no RN/Expo library wraps yet (only a Flutter wrapper exists), so a native
  module is required either way. Not locked.
- **Watch companion link.** The firmware has no BLE, WiFi or NVS today. Adding BLE means
  holding the radio awake against the watch's light-sleep strategy, and its sleep current is
  still unmeasured. Deferred.
