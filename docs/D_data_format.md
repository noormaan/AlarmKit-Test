# D — Data / Format Decisions (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 renderer data format and engineering conventions.

> **Revision 2026-09-21 — synced to the implemented firmware.** D1 now describes
> the actual `Glyph` / `ClockGlyph` structs and the ASCII `#`/`.` source encoding;
> D2 adds the edit-mode highlight to the gray exception.

## D1 — Glyph data format: bitmask arrays

- Each glyph is a bitmask: one byte (UI Font) or 16-bit word (Clock Font) per row; each bit = one cell (1 = ON, 0 = OFF).
- **UI Font (5×5 glyphs):** `typedef struct { uint8_t width; uint8_t rows[5]; } Glyph` — one byte per row, bits `width-1..0` used, **MSB = leftmost column**.
- **Clock Font (10×10 digits, 2×10 colon):** `typedef struct { uint8_t width; uint16_t rows[10]; } ClockGlyph` — one `uint16_t` per row (2 bytes/row), same bit orientation. Digits are width 10, the colon width 2.
- **Variable width:** every glyph stores its own `width` (number of active columns). Fixed 5×5 glyphs are width 5; punctuation is 1–3 wide.
- **Source encoding:** glyphs are declared as ASCII `'#'` (ON) / `'.'` (OFF) row strings and expanded at compile time by the `ROW5()` / `ROW10()` macros (`src/ui/glyphs.h`); `ui_glyph()` / `clock_glyph()` (`src/ui/glyphs.cpp`) map a char to its glyph, returning `NULL` if not in the set.
- **Mode icons** do not go through a char key: `ModeInfo.icon` is a `const Glyph *`, so one glyph can be used for a mode without overloading an ASCII char (e.g. SLEP's star vs. the battery `%`).
- This is compact, fast, and matches the locked design-system matrices exactly.

## D2 — Rendering colors (locked)

- Background: black.
- Lit Cell: white (full brightness).
- Gray (50% white) Lit Cell: the single documented non-binary exception in V1 — battery rows (C1), Mode Selector divider (C2), the Mode Selector **bottom bar** (C2 §4: the volume bar, the DHYN/ACTV period bar, and the functionless all-gray bar for SLEP/STOP — the same white/gray language as the battery rows), and the edit-mode selection highlight (C7: the selected glyph's *unlit* cells go gray, its lit cells stay white).
- Rendering: binary ON/OFF, no anti-aliasing, no intermediate brightness (except the documented gray).
- Typography: uppercase only.

## D3 — Code organization rule

- "No premature architecture": add `src/` files only when a working feature demonstrates a need.
- The `src/app`, `src/ui`, `src/drivers`, `src/utils` directories may be used, but only populated incrementally as features require.
- Do not create a large framework, dependency injection, event bus, or custom HAL upfront.

## D4 — Event-driven refresh

- Rendering is event-driven; unchanged UI is not continuously redrawn.
- Only changed cells/areas are marked and flushed (via LVGL dirty-area handling).
- Motion is hard cell-to-cell state transfer (no smooth animation).
