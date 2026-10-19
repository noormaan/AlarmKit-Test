# Watchful — Project State (Session Handoff)

> **Read this first** in a new session. It captures the current on-disk state,
> behavior, hard-won lessons, and open items so work can resume without
> re-reading the whole history. Authoritative *requirements* live in `docs/`;
> the change history lives in `CHANGELOG.md`. This file describes what the code
> **actually does today**.

Last updated: 2026-10-19 (modes rework: GNRL removed, SLEP, period bars, 3 s bell).

---

## 1. What this is

Watchful is a mindfulness haptic-companion firmware for the **LILYGO T-Watch S3**
(ESP32-S3, SX1262 revision). It has two screens — **Home** (live clock/date/day +
battery %) and a **Mode Selector** — and it fires per-mode **haptic** cues on a
clock schedule, with an optional **audible bell** as an alternative output. It
auto-sleeps to save power and keeps firing cues while asleep via a timer-wake loop.

The product intent: a sitting-meditation prompt (DHYN), haptics-as-meditation-
object (ACTV), a wind-down/sleep window that resumes in the morning (SLEP), and a
mute (STOP).

---

## 2. Current status at a glance

- **Branch:** `main`. 2026-10 commits: `44cb0e2` haptics closed-loop rework,
  `455d275` ACTV backlight off, `0a305d6` next-round volume, `28afb62` quiet-hours
  removal + ACTV tap, `a3e9e2f` modes rework (GNRL removed, SLEP, period bars),
  `021fc4a` boot DHYN / ACTV→DHYN / ACTV 10 s default, `2a00c99` DHYN SVG icon,
  `6ae49e0` gray SLEP/STOP bar, `44eaee4` SLEP/ACTV cue fix, `a823651` SLEP icon,
  `2cbafb0` ACTV sound gap, `c446784` 3 s bell.
- **Working tree:** clean (only the untracked artifacts below).
- **On the device:** flashed **2026-10-19** with the 3-second-bell build
  (`c446784`), hash-verified. Everything above is live, and the user confirmed
  the behavior and the ACTV sound pacing work.
- **Untracked artifacts** (not in git): `.backup/` (whole dir),
  `test_build/audio_validation/`, `test_build/effect_audition/`. Note:
  `test_build/hw_validation/hw_validation.ino` and
  `test_build/sleep_test/sleep_test.ino` **are tracked** (they are the
  validation-round sketches).
- **Empty files:** `README.md`, `DECISIONS.md`, `LICENSE` are 0 bytes.
- **Toolchain is healthy:** clean compile, 44% flash, 44% DRAM.

Next action is almost certainly: **judge the flashed vibration by feel** —
stronger and *consistent* (the point of closed-loop), and no motor heat during a
long ACTV session. Knobs if needed: raise `HAPTIC_OVERDRIVE` / `HAPTIC_OD_CLAMP`
in small steps if it is still weak; set `HAPTIC_ERM_OPEN_LOOP 1` to compare if
it behaves oddly.

---

## 3. Build / flash / debug

Environment (known-good, verified):
- arduino-cli 1.5.1, esp32 core **3.3.11**, LilyGoLib **0.2.0**, LVGL **9.4.0**.
- Board FQBN: **`esp32:esp32:twatchs3`** (`sketch.yaml` sets this as default).
- Libraries: `/Users/smitjadav/Documents/Arduino/libraries/` (a vendored copy is
  under `Libraries/` in-repo).

Compile **with `--export-binaries`** — this is not optional:
```
arduino-cli compile --fqbn esp32:esp32:twatchs3 --export-binaries
```

Find the port, then flash:
```
arduino-cli board list                      # e.g. /dev/cu.usbmodem1101
arduino-cli upload -p /dev/cu.usbmodem1101 \
  --fqbn esp32:esp32:twatchs3 \
  --input-dir build/esp32.esp32.twatchs3 .
```

> **GOTCHA — the flash command reads a file on disk, it does NOT rebuild.**
> `arduino-cli compile` without `--export-binaries` builds into its own cache
> (`~/Library/Caches/arduino/sketches/...`) and leaves
> `build/esp32.esp32.twatchs3/` untouched. Uploading then flashes a **stale**
> binary — the code change silently never reaches the watch (this happened on
> 2026-09-28: the volume-bar build was flashed as a week-old artifact).
> Always compile with `--export-binaries` immediately before uploading, and
> sanity-check the artifact is fresh:
> ```
> ls -la build/esp32.esp32.twatchs3/Watchful.ino.bin   # mtime must be "now"
> ```
> (The exported `.bin` is a few hundred bytes larger than the `Sketch uses N
> bytes` figure — around +240 to +250, but **it is not constant** (observed +246
> and +242), so don't check an exact delta. Check the mtime.)

**Download-mode quirk:** upload sometimes fails with *"No serial data received"*
(the chip didn't enter download mode). Fix: unplug USB → hold the internal
**BOOT** button → plug in (keep holding ~2 s) → release → upload. Often it just
works without this.

**Serial monitor quirk:** `arduino-cli monitor` exits immediately on this CDC
port. Use a raw `python3` reader with `termios` (B115200, 8N1, no flow control)
+ `select()`; it holds the port and survives power-cycles. Boot traces printed by
`Watchful.ino` (`PSRAM:`, `Renderer OK`, `Boot logo done`, `Home drawn`,
`Cue: …`) are the main diagnostic.

---

## 4. Repo map

```
Watchful.ino                 Entry point: setup() (boot logo, mode init, interval
                             begin, initial Home) + loop() (RTC, input, interval
                             engine, cue dispatch, render, sleep).
src/ui/
  renderer.{h,cpp}           B1 Box renderer on the LVGL 9.4 canvas. STATIC DRAM
                             draw buffer (see §8). draw_box/glyph/text, regions.
  glyphs.{h,cpp}             UI Font (5×5) + Clock Font (10×10 digit, 2×10 colon),
                             ASCII `#`/`.` encoded bitmaps.
  screens.{h,cpp}            Home (draw_home / update_home incremental), Mode
                             Selector + bottom bar (volume / period / gray),
                             MODES[4] (DHYN, ACTV, SLEP, STOP).
  edit.{h,cpp}               Edit-mode controller (triple-tap entry, tap-to-select,
                             tap-again-to-increment, live RTC writes).
src/app/
  app.h                      Screen enum (SCREEN_HOME, SCREEN_MODE_SELECTOR).
  input.{h,cpp}              Tap/swipe via instance.getPoint() polling.
  modes.{h,cpp}              ModeState: active mode, output channel (VIB/SND),
                             volume, and the DHYN/ACTV period steps.
  interval.{h,cpp}           IntervalEngine: DHYN period cues + ACTV's 60:00
                             countdown. SLEP is handled app-side; STOP has none.
  haptics.{h,cpp}            DRV2605 driver: effect 16, calibration, overdrive,
                             chained-overdrive burst; trigger-count patterns;
                             runtime gap (ACTV period step).
  sound.{h,cpp}              MAX98357A I2S bell player (non-blocking): first 3 s
                             of the bell, 20 ms fade, inter-ring gap for ACTV.
  bell_pcm.h                 Embedded Bell.wav as 16-bit mono 48 kHz PCM.
  sleep.{h,cpp}              SleepController: auto-sleep, release-delay, timer +
                             touch wake, will_sleep()/woke() helpers.
docs/                        Locked specs C1/C2/C3/C7/C8, D, validation_results.
CHANGELOG.md                 What changed, newest first.
PROJECT_STATE.md             This file.
.backup/                     Pre-rebuild snapshots + REBUILD_NOTES.md (root-cause
                             write-up). Untracked.
test_build/                  Standalone validation sketches. hw_validation +
                             sleep_test are tracked; audio_validation +
                             effect_audition are untracked.
REVIEW_PROMPT.md             Read-only independent-audit prompt. Updated to match
                             the current code (2026-09-21).
```

---

## 5. Current behavior (authoritative)

### Screens
- **Home:** clock `HH:MM` (24 h, leading zero), date `DD:MM:YY`, day `MON`–`SUN`,
  battery `%` (+ `+` glyph while charging), mode indicator glyph, 2×50 battery
  rows. Layout per `docs/C1`.
- **Mode Selector:** title `WATCHFUL`, gray divider (starts at Box 7), 4 mode rows
  in order **DHYN, ACTV, SLEP, STOP** (DHYN = new SVG artwork, ACTV `@`, SLEP =
  star, STOP `X`), right-side indicator: **filled square = haptics**, **filled
  circle = sound**, empty = not selected. Swipe right (Home) opens it; swipe left
  closes it.
  - **Bottom bar (every mode)** in the bottom two content rows (48–49 — same rows
    as the Home battery bar), battery-bar style (white = level, gray = rest):
    - **Volume bar** while the active mode alerts by **sound** (0–100% in 10%
      steps; default 50%; not persisted; applies from the next play).
    - **Period bar** for DHYN/ACTV in **vibration**: 1–10 (DHYN = minutes between
      cues, default 1; ACTV = seconds between pulses, default 10). Step N fills
      N × 10%; applies on the next period/trigger.
    - **All-gray bar**, no function, for **SLEP and STOP**.
  - **Bar touch zones:** left 20 boxes → step down, right 20 → step up, middle 10
    inert. Touch target rows **46–51** (y 204–227, 24 px) — the drawn bar is only
    8 px, too thin to hit.
- **Boot:** `WATCHFUL` logo (UI Font, centered) for 3 s, then Home. Always boots
  in **DHYN**; the mode is **never persisted** (no NVS).

### Modes and timings
| Mode | Icon | Interval | Pattern | Auto-return |
|---|---|---|---|---|
| **DHYN** | new SVG | every **N min** (step 1–10, default 1) | **3 triggers** (effect 16 + burst) | — |
| **ACTV** | `@` | continuous; **N-second gap** (step 1–10, default 10) | 1 s effect + gap, looped | **DHYN** after **60:00** |
| **SLEP** | star | inherits the previous mode for 1 h, then 8 h silent | inherits, then none | resumes the previous mode after 9 h |
| **STOP** | `X` | — | none | **none** — stays until you switch mode |

- **SLEP:** selecting it from mode X keeps X (and its output + period step)
  running for 1 h, then silences the watch for 8 h, then restores X. The Home
  indicator shows X's icon during hour 1 and SLEP's star during the silence.
  Re-tapping SLEP is a no-op. Elapsed-time based, so it survives light sleep.
- **Output channel is per-mode and either/or:** vibration **or** sound (not both).
  Tap the already-selected **DHYN/ACTV** row to toggle; **SLEP/STOP never toggle**.
  Selecting a different mode resets the output to vibration, except entering SLEP,
  which inherits it.
- **Sound volume:** 0–100% in 10% steps, set by the volume bar (sound modes only).
  Default 50%, **not persisted**. Scaled in software (attenuate-only). A change is
  **pending** until the next play — and ACTV's next repetition — so a bell already
  sounding finishes at its starting volume.
- **Bell length:** the first **3 s** of the 6.21 s asset (144,000 samples, 20 ms
  fade-out), for both DHYN and ACTV.
- **Sound patterns:** DHYN 1 bell per cue (every N minutes); ACTV = 3 s bell,
  then N seconds of silence, repeating; SLEP/STOP none.
- Timing is tied to the RTC (24 h). Trigger model is **count-based**, not
  firmware-timed: the chip owns each effect's duration.

### Charging / time-of-day
- **No quiet hours.** The old 00:00–08:00 suppression window was **removed
  (2026-10)** — modes run at any time. Use STOP or SLEP to silence cues.
- **Modes work while charging** — charging does **not** block modes.
- **ACTV ignores the touch-stop:** a Home tap does not end an ACTV cue (nor
  SLEP's inherited ACTV hour); it runs to its 60:00 window and only a mode change
  ends it. All other modes stop on a Home tap.

### Sleep / power
- **Auto-sleep:** 10 s with no touch → **light sleep** (backlight off, CPU halted).
- **Wake by touch:** display on; the watch **always lands on Home** (it switches
  to Home *before* sleeping via `will_sleep()`, and does a pre-sleep LVGL flush so
  no stale frame flashes).
- **Wake by timer:** every 30 s while asleep the CPU briefly wakes, checks the RTC,
  fires a cue if due, and re-sleeps (haptics/bell while asleep). Display stays off.
- **Release-delay (~2 s)** before sleeping is required (low TP_INT would otherwise
  instant-wake → screen blink).
- **Brightness locked at 10% (26/255)** awake and on wake.
- **ACTV darkens the screen:** ACTV keeps the CPU awake to drive the motor for
  the whole session (it can never light-sleep), so the **backlight is switched
  off** while it runs — re-lit for `SCREEN_OFF_GRACE_MS` (10 s) after each touch
  and when the mode ends. Implemented by `SleepController::update_screen_off()`;
  it only undoes its own darkening, so a timer-wake sleep still stays dark.

### Edit mode
- **Enter:** triple-tap *anywhere* on Home. **Select:** tap a character (its unlit
  cells go gray, lit cells stay white). **Change:** tap the same character again →
  it advances one step and is written to the **RTC immediately**. **Exit:**
  triple-tap the empty area. Editable: time + date only (weekday is RTC-derived).
- Clock keeps running during edit (no frozen snapshot); no save step.
- Modes keep firing during edit; auto-sleep is suspended while editing.

---

## 6. Key constants (where to change behavior)

| Constant | Value | File |
|---|---|---|
| `DHYN_TRIGGERS` | 3 | `haptics.cpp` |
| `HAPTIC_EFFECT` | 16 | `haptics.h` |
| `HAPTIC_EFFECT_MS` | 1000 | `haptics.h` |
| `HAPTIC_GAP_MS` | 1000 | `haptics.h` |
| `HAPTIC_BURST_PERIOD_MS` | 200 (5 pulses/trigger) | `haptics.h` |
| `HAPTIC_END_LINGER_MS` | 2000 | `haptics.h` |
| `HAPTIC_ERM_OPEN_LOOP` | 0 (closed-loop; 1 = open-loop) | `haptics.h` |
| `HAPTIC_RATED_VOLTAGE` | 0x8D (≈3.0 V, closed-loop target) | `haptics.h` |
| `HAPTIC_OD_CLAMP` | 0x99 (≈3.26 V ceiling) | `haptics.h` |
| `HAPTIC_OVERDRIVE` | 12 (≈60 ms kick at the clamp) | `haptics.h` |
| `ACTV_DURATION_S` | 3600 | `interval.h` |
| `SLEP_ACTIVE_MIN` / `SLEP_SILENT_MIN` | 60 / 480 | `Watchful.ino` |
| (STOP has no duration — it stays until you switch mode) | — | `interval.h` |
| `SLEEP_IDLE_MS` | 10000 | `sleep.h` |
| `SLEEP_TIMER_US` | 30 s | `sleep.h` |
| `RELEASE_DELAY_MS` | 2000 | `sleep.h` |
| `SCREEN_OFF_GRACE_MS` | 10000 (ACTV screen-off re-light) | `sleep.h` |
| (no quiet hours — removed 2026-10) | — | `Watchful.ino` |
| `RTC_READ_MS` | 250 | `Watchful.ino` |
| `BATTERY_READ_MS` | 5000 | `Watchful.ino` |
| brightness | 26 (10%) | `Watchful.ino` `setup()` |
| `SAMPLE_RATE` / `CHUNK_FRAMES` | 48000 / 1024 | `sound.cpp` |
| `BELL_PLAY_SAMPLES` | 144000 (first 3 s of the bell) | `sound.cpp` |
| `BELL_FADE_SAMPLES` | 960 (20 ms fade-out) | `sound.cpp` |
| `VOLUME_STEP` / `VOLUME_DEFAULT` | 10 / 50 | `modes.h` |
| `DHY_STEP_DEFAULT` / `ACTV_STEP_DEFAULT` | 1 min / 10 s | `modes.h` |
| `PERIOD_STEP_MIN` / `PERIOD_STEP_MAX` | 1 / 10 | `modes.h` |
| `BAR_TAP_ZONE_BOXES` | 20 | `screens.h` |
| `BAR_TAP_PAD_BOXES` | 2 (touch pad above/below the drawn bar) | `screens.h` |

---

## 7. Loop order (`Watchful.ino::loop()`, top → bottom)

1. `instance.loop()` (device events) → RTC read (throttled).
2. Input poll → swipe/tap handling (mode select, edit, tap-to-stop output;
   ACTV ignores the tap-stop).
3. SLEP timeline (when SLEP is active): phase 1 keeps the inherited mode, at
   60 min switch the engine to STOP (silent), at 9 h restore the inherited mode
   and re-kick ACTV if needed.
4. Interval engine → fire cue on the active output channel; handle ACTV expiry
   (**→ DHYN**; STOP never expires).
5. `haptics.update()`, `sound.update()`.
6. **Render**: if `will_sleep()` and not on Home → switch to Home. Full redraw on
   `screenChanged`, else incremental `update_home`.
7. `end_frame()` + `flush()` if changed.
8. Sleep: pre-sleep flush if `will_sleep()`; `sleepCtrl.update()`; re-apply DRV2605
   calibration if `woke()`; if woke by touch → Home + full redraw.
9. `lv_timer_handler()`; `delay(sound.active() ? 1 : 20)`.

---

## 8. Hard-won lessons / gotchas (do not re-learn these)

**Display / rendering**
- **Canvas buffer must be static DRAM** via `LV_DRAW_BUF_DEFINE_STATIC` +
  `LV_DRAW_BUF_INIT_STATIC`. `lv_draw_buf_create()` → `ps_malloc` **hangs** on
  this unit (black screen, boot stops after "LVGL + brightness OK"). Never revert.
- `sleepDisplay()`/`wakeupDisplay()` are **commented out** in LilyGoLib 0.2.0.
  Display-off = `powerControl(POWER_DISPLAY_BACKLIGHT, false)`.
- `instance.setBrightness(0)` also sends SLPIN; for full-off use the powerControl
  call above.
- Black pixels on this **IPS LCD are not "off"** — the backlight is uniformly on;
  black = blocking LC cell but still driven from GRAM. Real saving = backlight off.
- LVGL is pumped by the loop (`lv_timer_handler()`); `renderer.flush()` does not.

**Haptics (the biggest saga)**
- Effect 88 then 80 failed over time; the working setup is **effect 16 (1000 ms
  Alert) + boot auto-calibration + an explicit drive config + chained overdrive
  burst**. Without overdrive this ERM **spins but does not vibrate**.
- **The drive config is explicit** (`HAPTIC_*` in `haptics.h`, written only by
  `Haptics::apply_config()`): **closed-loop** (`HAPTIC_ERM_OPEN_LOOP 0`, so
  strength holds as the battery sags / the motor warms), `RATED_VOLTAGE 0x8D`
  (≈3.0 V), `OD_CLAMP 0x99` (≈3.26 V), `OVERDRIVE 12` (≈60 ms kick), and
  `CONTROL3` from an explicit baseline (0x00 = ERM drive, supply compensation
  on) rather than read-modify-write.
  - **Open-loop fallback:** closed-loop regulates from the auto-calibration
    data, so if boot calibration failed `erm_open_loop()` forces open-loop
    rather than regulating blind.
  - History: until 2026-10 the code **forced open-loop** and never set
    RATED/OD_CLAMP (factory defaults), while the docs claimed "closed-loop" —
    open-loop is what let the buzz follow the supply. Register knobs by loop
    mode: open-loop → `OD_CLAMP` sets the drive; closed-loop → `RATED_VOLTAGE`
    is the target and `OD_CLAMP` caps it. Flip `HAPTIC_ERM_OPEN_LOOP` to 1 to
    compare (TI recommends open-loop for ERM + ROM waveforms).
- **The PMU cannot reprioritize the motor.** `POWER_HAPTIC_DRIVER` = **BLDO2** =
  the DRV2605 *enable* pin; the motor's drive comes from the chip's own output
  stage off the 3V3 rail. So there is no power-management lever here — only the
  registers above.
- Trigger-count model (chip owns duration); don't go back to firmware-timed ON/OFF.
- **Sleep power-cycles the chip** (the rail is switched off), which clears every
  register — the library's init even zeroes OVERDRIVE. `apply_calibration()` now
  **always** restores the config via `apply_config()`, calibration or not;
  it previously bailed out when calibration had failed, silently dropping the
  kick and leaving the motor "spinning but not vibrating". Still re-applied only
  after a **real** sleep (`woke()`), never every loop (writing MODE=0x00 ~50×/s
  aborts a drive).

**Sleep / input**
- Light sleep + **timer** wake only. **RTC-alarm wake does not work** (wake cause 0).
- Always use the **release-delay** before sleeping.
- Poll touch with `instance.getPoint()` (>0 = down), **never** `instance.getTouched()`
  (latched IRQ edge flag → missed touches).
- The **power button generates no in-app events** on this unit. Use touch for all
  interaction.

**Tooling**
- **`--export-binaries` is mandatory before uploading.** Without it the build
  lands in arduino-cli's cache and `build/esp32.esp32.twatchs3/` keeps whatever
  was there, so the upload flashes a **stale** binary with no error. Always
  check the `.bin` mtime is fresh first (see §3).
- Upload often needs the **BOOT-hold** download-mode procedure.
- `arduino-cli monitor` doesn't hold the port; use the python termios reader.

---

## 9. Rules / constraints to respect

- **Do not edit installed libraries** (project rule). Vendored local copies under
  `Libraries/` are allowed if needed.
- **Keep the canvas static-buffer pattern** (§8).
- **Brightness stays 10%** unless the spec changes.
- **Mode is not persisted** — every boot is **DHYN**.
- Architecture philosophy: **"no premature architecture"** — add `src/` files only
  when a working feature needs them (`docs/D`, D3).
- `docs/` are the **locked specs**; if behavior changes, update the relevant doc.

---

## 10. Open items / next steps

1. **Haptics long-term review (user)** — the closed-loop rework felt strong and
   consistent with no ACTV heat; the user is still using it. Re-check if strength
   drifts over weeks.
2. **Sound design nuance (undecided):** the earlier user idea was a **3-state tap
   cycle** (vibration → vibration+sound → sound). What exists is a **2-state**
   per-mode toggle (vibration **or** sound). If both-at-once is wanted later, the
   `OutputMode` enum + cue dispatch need extending.
3. **ACTV interruptions:** quiet hours are gone, and plain light sleep never
   interrupts ACTV (RAM is preserved). ACTV ends only at its **60:00** window or a
   mode change. Within SLEP it gets a fresh hour and is never cut by its own
   expiry (SLEP's timeline takes over).
4. **Morning charge behavior:** user planned to verify on-device that charging stops
   at 100% and resumes correctly (the `+` glyph / PMU behavior).
5. **`REVIEW_PROMPT.md` — updated 2026-10.** It matches the current code (4 modes
   DHYN/ACTV/SLEP/STOP, period bars, SLEP, 3 s bell, glyph-pointer icons). Run it
   when a fresh independent audit is wanted.
6. **Docs synced 2026-10:** `C2`/`C3`/`D` and `validation_results.md` were
   rewritten for the modes rework; `C1`/`C7`/`C8` were already consistent. Keep
   them in step when behavior changes.
7. **Empty docs:** `README.md`, `DECISIONS.md`, `LICENSE` are 0 bytes — decide
   whether to fill (a README pointing at `docs/` + `PROJECT_STATE.md` would help).
8. **Untracked artifacts:** `.backup/` (whole dir) and the two new
   `test_build/{audio_validation,effect_audition}/` sketches — decide whether to
   commit, `.gitignore`, or leave. `.backup/REBUILD_NOTES.md` holds the black-screen
   root cause and haptics write-up and is worth keeping.
9. **No automated tests / CI** — verification is compile + on-device.
10. **Volume is not persisted** — it resets to 50% every boot (deliberate, matching
    the mode/output). If it should stick, it needs NVS (nothing in the project uses
    NVS yet).
11. **Bluetooth earbud audio is NOT possible on this hardware.** ESP32-S3 is
    **BLE-only** — it has no Classic Bluetooth, so no **A2DP** (and no LE Audio:
    that needs BT 5.2/ISO). Sound output is the onboard MAX98357A speaker only.
    Recorded so it isn't re-investigated; earbud audio would need a different
    board (e.g. original ESP32, which does have Classic BT). A BLE *scan* screen
    is possible if a non-audio use ever appears.

---

## 11. Suggested reading order for a fresh session

1. This file (`PROJECT_STATE.md`).
2. `CHANGELOG.md` (recent entries).
3. `docs/C3_modes.md` (modes/timings), then `C1`/`C2` (layout), `C8` (sleep).
4. `.backup/REBUILD_NOTES.md` (root causes: black screen, haptics, power).
5. Source: `Watchful.ino` → `src/app/{haptics,interval,sound,sleep}.{h,cpp}` →
   `src/ui/{renderer,screens,edit}.{h,cpp}`.
