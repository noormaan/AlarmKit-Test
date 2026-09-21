# C2 — Mode Selector Screen Layout (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful Mode Selector screen of Watchful V1.

> **Revision 2026-09-21 — synced to the implemented firmware.** The catalog is
> **4 modes (GNRL, DHYN, ACTV, STOP)**, and the selection indicator has a third
> state: a **filled circle** marks an active mode that alerts by **sound** rather
> than vibration (added with the MAX98357A bell, `fd4883b`).

## Canvas

- Same as C1: 240 × 240 px display, 20 px padding all sides, 200 × 200 px content area (= 50 × 50 Boxes).
- Background black; lit elements white; gray is the single documented non-binary exception (50% white Lit Cell).
- **Power-saving principle (GLOBAL, same as C1): black background = unlit LCD pixels.** All screens render lit white cells on black; black areas are physically unlit (power-saving). No lit/white background.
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

- **Mode icon** — 20×20 px UI-Font glyph, left-aligned x = 0–20. Per-mode glyph, defined in C3.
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
    filled square (vibration) and the filled circle (sound). Selecting a
    different mode resets the output to vibration; STOP has nothing to output,
    so it never toggles.
  - EMPTY / FILLED are from the design-system UI State / Action Glyphs set. The
    filled circle is `GLYPH_CIRCLE` in `src/ui/glyphs.h` (5×5, corners cut) — a
    code addition made for the sound output, not part of the locked design
    system.

### Vertical capacity

- Rows at y = 40, 68, 96, 124, 152; the 6th row lands at y = 180–200.
- Screen fits exactly **6 mode rows**.
- Catalog has **4 modes (GNRL, DHYN, ACTV, STOP)** — capacity is more than sufficient.

## Design-system references

- EMPTY / FILLED glyphs: Watchful Design System v1.0, section "UI State / Action Glyphs" (5×5; EMPTY = outline `■···■`, FILLED = full `■■■■■`).
- FILLED CIRCLE (sound output): `GLYPH_CIRCLE` in `src/ui/glyphs.h` — not in the design system; added for the bell output.
- `+` / `.` punctuation glyphs: UI Font core punctuation set.
- Gray Lit Cell: same documented non-binary exception as C1 battery rows.
