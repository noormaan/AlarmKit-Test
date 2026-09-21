# C1 — Home Screen Layout (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Home screen of Watchful V1.

> **Revision 2026-09-21 — synced to the implemented firmware.** Brightness is
> **locked at 10% (26/255)** awake *and* on touch wake (was "touch wakes to
> 100%"). See also the hardware note on the black-background power principle
> under Canvas below.

## Canvas (global, all screens)

- Display: 240 × 240 physical px.
- Padding: 20 px on all four sides (global for all screens).
- Content area: 200 × 200 px = 50 × 50 Boxes.
- Box: 4 × 4 physical px; standard design-system Box = centered 2×2 Lit Cell inside the 4×4 box.
- Background: black. Lit elements: white (full brightness), unless stated.
- **Power-saving principle (GLOBAL): black background = black-rendered pixels.** All Watchful screens render lit white cells on black; no screen uses a lit/white background. *(Hardware note: the panel is an IPS LCD with a uniformly-on white backlight, so a black pixel is a blocking LC cell that is still driven from GRAM — it is not a per-pixel power-off, which is an OLED concept. The real power win is turning the whole backlight rail off during auto-sleep; see C8.)*
- **Auto-sleep (GLOBAL, power saving):** after **10 seconds** with no touch, the watch enters **light sleep** (display off, CPU halted). Any touch wakes it to the locked **10% brightness (26/255)** and restarts the 10-second timer. Sleep entry uses the validated release-delay pattern (wait for finger release + delay before sleeping, to avoid instant-wake). While asleep, haptics/bell fire via the **timer-wake loop** (see C3/C8); a touch with no vibration happening just wakes the display. The watch always sleeps and wakes on **Home** (see C8).
- **Auto-sleep is suspended during edit mode** (C7): while the user is editing time/date, the watch stays awake until they tap out to exit. Auto-sleep resumes after.
- Rendering: binary ON/OFF; hard cell-to-cell state transfer; event-driven redraw.
- Typography: uppercase only. UI Font glyph = 20×20 px (5×5 Boxes), variable-width punctuation. Clock Font digit = 40×40 px (10×10 Boxes); Clock Font colon = 8×40 px (2×10 Boxes).

## Boot sequence

- On power-on, before the Home screen, show the **Watchful boot logo**: the word `WATCHFUL` written in **UI Font** (20×20 px glyphs, 4 px spacing), **centered** on the screen, on the **default black background**.
- `WATCHFUL` is 8 glyphs → width 188 px, so it centers horizontally (x ≈ 26–214) and vertically (y ≈ 110–130) in the 240×240 space.
- After the logo is shown, proceed to the Home screen. **Boot logo duration: 3 seconds** (then Home).

## Layout (top to bottom, all x positions relative to content origin at x=20)

### 1. Clock — top-left, y = 20–60

- Clock Font, 24-hour format, leading zero: `00:00`–`23:59`.
- Structure: digit digit colon digit digit (5 glyphs).
- Spacing between every glyph: 8 px (2 Boxes).
- Width: 40 + 8 + 40 + 8 + 8 + 8 + 40 + 8 + 40 = 200 px — spans content width exactly, left-aligned.
- Glyph x positions: digit 0–40, gap 8, digit 48–88, gap 8, colon 96–104, gap 8, digit 112–152, gap 8, digit 160–200.

### 2. Date — y = 68–88 (8 px / 2 Boxes below clock)

- UI Font, format `DD:MM:YY` (day first; e.g. `05:08:26`).
- Colon: 4 px wide (1 Box); variable-width punctuation.
- Spacing between every glyph: 4 px (1 Box).
- Width: 156 px. Glyph x positions: 0–20, 24–44, colon 48–52, 56–76, 80–100, colon 104–108, 112–132, 136–156.

### 3. Day of week — y = 96–116 (8 px / 2 Boxes below date)

- UI Font, 3 uppercase letters (MON, TUE, WED, THU, FRI, SAT, SUN).
- Spacing: 4 px (1 Box). Width: 68 px. Glyph x: 0–20, 24–44, 48–68.

### 4. Blank area — y = 116–184 (68 px)

- Intentionally empty, black, unchanged.

### 5. Battery % + charging + mode indicator — y = 184–204

- **Battery %** (UI Font, left-aligned): always two digits + `%`.
  - `100%` = 4 glyphs, width 92 px (0–92).
  - `99%`–`00%` = 3 glyphs, width 68 px (0–68). Single digits zero-padded: `09`–`00`.
- **Charging indicator** (UI Font `+` punctuation glyph, 20×20 px): only shown while charging, to the right of the `%` glyph with 1 Box (4 px) gap.
  - At 100% while charging: `100%+` = 5 glyphs, width 92 + 4 + 20 = 116 px (0–116).
  - At 99%–00% while charging: `99%+` = 4 glyphs, width 68 + 4 + 20 = 92 px (0–92).
- **Mode indicator** (UI Font, 20×20 px, right-aligned): single glyph at content edge, x = 180–200. Defined per active Watchful mode (see C3); changes when mode changes. Never overlaps battery % / charging text.

### 6. Battery rows — y = 212–220 (8 px / 2 Boxes below battery text)

- Two rows × 50 Boxes = 100 Boxes, spanning full content width (x = 0–200 px).
- Each Box is a standard design-system Box: centered 2×2 Lit Cell inside the 4×4 box (segmented bar look, thin black border between cells).
- Colors: white Lit Cell = remaining battery; gray (50% white) Lit Cell = consumed battery. Gray is the single documented non-binary exception in V1 (design-system rule is binary ON/OFF).
- 1 Box = 1%. 100% → all 100 Lit Cells white. 0% → all 100 gray.
- Drain order: right to left. Within each column (from rightmost inward), the top-row box grays first, then the bottom-row box.

## Charging state

- Charging is indicated only by the `+` glyph beside the battery % number. No other charging state (plug icon, etc.) is shown.
- When not charging, the `+` is absent; the row is exactly as specified in §5.

## Out of scope (V1)

- No charging icon beyond the `+` glyph.
- Battery rows are display-only; no battery text beyond §5.
