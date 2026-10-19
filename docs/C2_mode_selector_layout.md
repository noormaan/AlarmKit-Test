# C2 — Mode Selector Screen Layout (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful Mode Selector screen of Watchful V1.

> **Revision 2026-10 — synced to the implemented firmware.** The catalog is
> **4 modes: DHYN, ACTV, SLEP, STOP** (GNRL was removed; SLEP sits above STOP,
> which stays last). The selection indicator's third state is the **filled
> circle** = alerting by **sound** rather than vibration. Every mode now shows a
> **bottom bar** — volume (sound), period step (DHYN/ACTV vibration), or a
> functionless all-gray bar for SLEP/STOP (see §4).

## Canvas

- Same as C1: 240 × 240 px display, 20 px padding all sides, 200 × 200 px content area (= 50 × 50 Boxes).
- Background black; lit elements white; gray is the single documented non-binary exception (50% white Lit Cell).
- **Rendering principle (GLOBAL, same as C1):** all screens render lit cells on
  black. (The IPS backlight is uniformly on, so black is not per-pixel power-off
  — C1 has the hardware note.)
- **Auto-sleep (GLOBAL, same as C1):** after 10s no touch, watch enters light sleep; touch wakes to the locked **10% brightness (26/255)** and restarts the timer. Suspended during edit mode (C7).
- Box: standard design-system Box = centered 2×2 Lit Cell inside the 4×4 box.
- Typography: uppercase, UI Font (20×20 px glyphs, variable-width punctuation), 4 px (1 Box) spacing between glyphs.

## Layout (top to bottom)

### 1. Title — `WATCHFUL`, top-left, y = 0–20

- UI Font, 8 glyphs, all fixed 5×5 (20×20 px), 4 px gaps.
- Width = 8×20 + 7×4 = 188 px → x = 0–188. Left-aligned.

### 2. Divider row — y = 28–32 (2 Box / 8 px below title)

- One row of 50 gray standard Boxes (centered 2×2 gray Lit Cells), spanning full content width x = 0–200.
- Decorative only.

### 3. Mode rows — start y = 40 (2 Box / 8 px below divider)

Each mode occupies one row. Row pitch: 20 px row + 8 px gap = 28 px.
Order: **DHYN, ACTV, SLEP, STOP** (STOP last).

- **Mode icon** — 20×20 px UI-Font glyph, left-aligned x = 0–20. Per-mode glyph,
  defined in C3: DHYN uses the SVG artwork (`GLYPH_DHYN`), ACTV `@`, SLEP the
  star (`GLYPH_STAR`), STOP `X`.
- **8 px gap** (x = 20–28).
- **Mode name** — UI Font, max 5 characters, left-aligned x = 28.
  - 5 chars: 5×20 + 4×4 = 116 px → x = 28–144.
  - Truncation rule (>5 chars): first 4 chars + `...` (three `.` punctuation glyphs, 4 px each). Also 116 px — no overflow.
  - Names are kept short (planned ≤ 5 chars), so truncation should not normally trigger.
- **Selection indicator** — 20×20 px glyph, right-aligned x = 180–200, same row.
  - EMPTY (hollow square) = mode not selected.
  - FILLED (solid square) = mode active/selected, alerting by **vibration**.
  - FILLED CIRCLE = mode active/selected, alerting by **sound** (the bell).
  - Tapping the **already-selected** row toggles that mode's output between the
    filled square (vibration) and the filled circle (sound) — only for the
    alerting modes **DHYN and ACTV**. **SLEP and STOP never toggle** (SLEP
    inherits its output from the mode it took over; STOP has nothing to output).
  - Selecting a different mode resets the output to vibration, except entering
    SLEP, which inherits the current output.
  - EMPTY / FILLED are from the design-system UI State / Action Glyphs set. The
    filled circle is `GLYPH_CIRCLE` in `src/ui/glyphs.h` (5×5, corners cut) — a
    code addition made for the sound output, not part of the locked design
    system.

### 4. Bottom bar (every mode)

The bottom two content rows always show one bar, drawn exactly like the C1
battery bar: 2 rows × 50 Boxes, every Box lit (never black), white = the level,
gray = the remainder, filling from the left/bottom end.

- **Position:** content boxes **48–49** (screen px 212–220) — the same rows the
  Home screen uses for its battery bar.
- **Which bar:**
  - **Volume bar** — when the active mode alerts by **sound**. 0–100% in 10%
    increments (eleven positions). Default **50%**, not persisted. A change is
    pending until the next play (and, for ACTV's loop, the next repetition).
  - **Period bar** — when the active, alerting mode uses **vibration**.
    **DHYN:** step 1–10 = cue every N **minutes** (default 1). **ACTV:** step
    1–10 = N-second gap after each 1 s pulse (default 10). Step N fills N × 10%
    of the bar. A change takes effect on the next period/trigger, never cutting
    the one running.
  - **Gray bar** — **SLEP and STOP**: all gray, no white cells, **no tap
    function** (purely visual).
- **Interaction (volume / period only):** tap the **left 20 Boxes** → step down;
  tap the **right 20 Boxes** → step up; the middle 10 Boxes are inert.
- **Touch target is taller than the drawn bar.** The bar is drawn in rows 48–49
  (screen y 212–219), but the touch target extends **2 Boxes above and below**,
  i.e. content rows **46–51** (screen **y 204–227**, 24 px tall) — the 8 px drawn
  bar alone is far too thin for a fingertip. The extra rows above sit in empty
  space (mode rows end at row 35) and the extra rows below fall in the screen's
  bottom margin.
  - Horizontal zones: decrease **x 20–99**, inert middle **x 100–139**,
    increase **x 140–219**.
- Implementation: `draw_mode_selector()` + `bar_step_for_tap()`
  (`src/ui/screens.*`), state in `ModeState` (`src/app/modes.*`), volume in
  `Sound::set_volume()` / `Sound::set_loop_gap_ms()` (`src/app/sound.*`), the
  ACTV gap in `Haptics::set_gap_ms()` (`src/app/haptics.*`).

### Vertical capacity

- Mode rows start at content box 10 with a 7-box pitch: 10, 17, 24, 31
  (screen y = 40, 68, 96, 124).
- The bottom bar owns the bottom two content rows (48–49), so **5 mode rows**
  fit before it; a 6th row (content box 38 is the 5th) would still clear it, and
  a 7th (box 45) would overlap.
- Catalog has **4 modes (DHYN, ACTV, SLEP, STOP)** — one row of headroom.

## Design-system references

- EMPTY / FILLED glyphs: Watchful Design System v1.0, section "UI State / Action Glyphs" (5×5; EMPTY = outline `■···■`, FILLED = full `■■■■■`).
- FILLED CIRCLE (sound output): `GLYPH_CIRCLE` in `src/ui/glyphs.h` — not in the design system; added for the bell output.
- DHYN icon: `GLYPH_DHYN` — derived from `DHYN.svg` (5×5 box grid; white cells lit).
- SLEP icon: `GLYPH_STAR` (the previous DHYN artwork).
- `+` / `.` punctuation glyphs: UI Font core punctuation set.
- Gray Lit Cell: same documented non-binary exception as C1 battery rows.
