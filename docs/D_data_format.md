# D — Data / Format Decisions (Locked)

Version: 1.0 — locked 2026-08-05.
Applies to: Watchful V1 renderer data format and engineering conventions.

## D1 — Glyph data format: bitmask arrays

- Each glyph is stored as a C bitmask array: one `uint8_t` per row; each bit = one cell (1 = ON/`■`, 0 = OFF/`·`).
- UI Font (5×5 glyphs): `static const uint8_t glyph[5]`, one byte per row.
  - Example `A`: `{0b01110, 0b10001, 0b11111, 0b10001, 0b10001}`.
- Clock Font (10×10 digits): `static const uint8_t glyph[10]` (or 2 bytes/row), one byte per row.
- Variable-width punctuation: glyphs store their own width (number of active columns); fixed 5×5 glyphs are always 5 columns.
- This is compact, fast, and matches the locked design-system matrices exactly.

## D2 — Rendering colors (locked)

- Background: black.
- Lit Cell: white (full brightness).
- Gray (50% white) Lit Cell: the single documented non-binary exception in V1 — battery rows (C1) and Mode Selector divider (C2).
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
