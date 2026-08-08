/**
 * Watchful Box Renderer — B1 (LVGL 9.4 canvas, RGB565)
 *
 * Renders Watchful's 60x60 Box visual language onto an LVGL canvas.
 * A Box = 4x4 physical px with a centered 2x2 Lit Cell. Binary ON/OFF;
 * gray (50% white) is the single documented non-binary exception.
 *
 * Performance (D4 event-driven):
 *   - All drawing for a frame is BATCHED into ONE canvas layer pass:
 *     begin_frame() -> draw_box()... xN -> end_frame() -> flush().
 *   - Each box is a single 4x4 (OFF) or 2x2 (ON) rect draw.
 *   - The canvas buffer is a STATIC DRAM array (LV_DRAW_BUF_DEFINE_STATIC).
 *     The hw_validation test used this exact pattern and the display works;
 *     lv_draw_buf_create()->ps_malloc(PSRAM) hung on this unit.
 *
 * Grid: content area 200x200 px = 50x50 Boxes at a 20px screen offset.
 */

#ifndef WATCHFUL_RENDERER_H
#define WATCHFUL_RENDERER_H

#include <lvgl.h>
#include "glyphs.h"

// Canvas: full 240x240, RGB565.
#define RENDERER_W 240
#define RENDERER_H 240

// Static canvas buffer (DRAM, 115200 bytes). Matches the working
// hw_validation pattern (LV_DRAW_BUF_DEFINE_STATIC) instead of ps_malloc.
LV_DRAW_BUF_DEFINE_STATIC(renderer_buf, RENDERER_W, RENDERER_H, LV_COLOR_FORMAT_RGB565);

// Content area: 20px padding all sides -> 200x200 = 50x50 Boxes.
#define RENDERER_PAD 20
#define RENDERER_BOXES_X 50
#define RENDERER_BOXES_Y 50

// Box = 4x4 physical px; Lit Cell = centered 2x2 px.
#define BOX_PX 4

class Renderer {
public:
    // Initialize the canvas (call after beginLvglHelper).
    void init();

    // True if the canvas was created successfully.
    bool ok() const { return canvas_ != nullptr; }

    // Begin a drawing frame (opens one canvas layer). Draw calls must be
    // between begin_frame() and end_frame().
    void begin_frame();

    // Draw a single Box at box coords (0..49, 0..49).
    // lit: true = centered 2x2 Lit Cell shown; false = whole Box black.
    // gray: true = Lit Cell is gray (50% white) instead of white.
    void draw_box(int bx, int by, bool lit, bool gray = false);

    // End the drawing frame (closes the canvas layer).
    void end_frame();

    // Clear the whole canvas to black (immediate, not batched).
    void clear();

    // Clear a rectangular box region to black (bx,by top-left, w x h boxes).
    // Must be inside begin_frame()/end_frame().
    void clear_region(int bx, int by, int w, int h);

    // Draw a UI-Font glyph (5 rows high) with top-left at box (bx, by).
    // Must be inside begin_frame()/end_frame().
    void draw_glyph(const Glyph *g, int bx, int by, bool gray = false);

    // Draw a UI-Font glyph with a SELECTION highlight: every cell of the
    // glyph's box shows a gray Lit Cell (unlit cells), and the glyph's own
    // lit cells are drawn white on top. Used by edit mode.
    void draw_glyph_highlight(const Glyph *g, int bx, int by);

    // Draw a Clock-Font glyph with the same selection highlight (10x10).
    void draw_clock_glyph_highlight(const ClockGlyph *g, int bx, int by);

    // Draw UI-Font text starting at box (bx, by), 1-Box spacing.
    // Returns total boxes advanced. Must be inside begin_frame()/end_frame().
    int draw_text(const char *text, int bx, int by, bool gray = false);

    // Draw a Clock-Font glyph (10 rows high, 10 or 2 boxes wide) with
    // top-left at box (bx, by). Must be inside begin_frame()/end_frame().
    void draw_clock_glyph(const ClockGlyph *g, int bx, int by);

    // Draw a Clock-Font time string (e.g. "00:00") starting at box (bx, by),
    // 2-Box spacing. Returns total boxes advanced.
    // Must be inside begin_frame()/end_frame().
    int draw_clock_text(const char *text, int bx, int by);

    // Push the canvas to the display.
    void flush();

private:
    lv_obj_t *canvas_ = nullptr;
    lv_layer_t layer_;
    bool in_frame_ = false;
};

#endif // WATCHFUL_RENDERER_H
