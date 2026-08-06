/**
 * Watchful Box Renderer — implementation (LVGL 9.4 canvas, RGB565).
 * All per-frame drawing is batched into one canvas layer for performance.
 */

#include "renderer.h"

void Renderer::init()
{
    // 240x240 RGB565 buffer via LVGL allocator (PSRAM-backed).
    draw_buf_ = lv_draw_buf_create(RENDERER_W, RENDERER_H, LV_COLOR_FORMAT_RGB565,
                                   LV_DRAW_BUF_STRIDE_ALIGN);
    canvas_ = lv_canvas_create(lv_screen_active());
    lv_canvas_set_draw_buf(canvas_, draw_buf_);
    lv_obj_set_size(canvas_, RENDERER_W, RENDERER_H);
    lv_obj_set_pos(canvas_, 0, 0);

    clear();
}

void Renderer::begin_frame()
{
    if (in_frame_) return;
    lv_canvas_init_layer(canvas_, &layer_);
    in_frame_ = true;
}

void Renderer::draw_box(int bx, int by, bool lit, bool gray)
{
    if (bx < 0 || bx >= RENDERER_BOXES_X || by < 0 || by >= RENDERER_BOXES_Y) {
        return; // out of content area
    }
    if (!in_frame_) {
        begin_frame();
    }

    lv_draw_rect_dsc_t dsc;
    lv_draw_rect_dsc_init(&dsc);
    dsc.bg_opa = LV_OPA_COVER;
    dsc.radius = 0;
    dsc.border_width = 0;

    int px = RENDERER_PAD + bx * BOX_PX;
    int py = RENDERER_PAD + by * BOX_PX;

    if (lit) {
        // Box ON = centered 2x2 Lit Cell (white or gray).
        dsc.bg_color = gray ? lv_color_make(128, 128, 128) : lv_color_white();
        lv_area_t area = { px + 1, py + 1, px + 2, py + 2 };
        lv_draw_rect(&layer_, &dsc, &area);
    } else {
        // Box OFF = entire Box black (erases previous Lit Cell).
        dsc.bg_color = lv_color_black();
        lv_area_t area = { px, py, px + BOX_PX - 1, py + BOX_PX - 1 };
        lv_draw_rect(&layer_, &dsc, &area);
    }
}

void Renderer::end_frame()
{
    if (!in_frame_) return;
    lv_canvas_finish_layer(canvas_, &layer_);
    in_frame_ = false;
}

void Renderer::clear()
{
    if (in_frame_) {
        end_frame();
    }
    lv_canvas_fill_bg(canvas_, lv_color_black(), LV_OPA_COVER);
}

void Renderer::clear_region(int bx, int by, int w, int h)
{
    if (w <= 0 || h <= 0) return;
    if (!in_frame_) {
        begin_frame();
    }
    lv_draw_rect_dsc_t dsc;
    lv_draw_rect_dsc_init(&dsc);
    dsc.bg_color = lv_color_black();
    dsc.bg_opa = LV_OPA_COVER;
    dsc.radius = 0;
    dsc.border_width = 0;
    int px = RENDERER_PAD + bx * BOX_PX;
    int py = RENDERER_PAD + by * BOX_PX;
    lv_area_t area = { px, py, px + w * BOX_PX - 1, py + h * BOX_PX - 1 };
    lv_draw_rect(&layer_, &dsc, &area);
}

void Renderer::draw_glyph(const Glyph *g, int bx, int by, bool gray)
{
    if (!g) return;
    for (int row = 0; row < 5; row++) {
        uint8_t bits = g->rows[row];
        for (int col = 0; col < g->width; col++) {
            // bit (width-1-col) = column at physical x = col (leftmost = MSB)
            if (bits & (1u << (g->width - 1 - col))) {
                draw_box(bx + col, by + row, true, gray);
            }
        }
        // OFF cells: nothing to draw on a clean background. If redrawing
        // over existing content, the caller clears the region first.
    }
}

int Renderer::draw_text(const char *text, int bx, int by, bool gray)
{
    int x = bx;
    for (const char *c = text; *c; c++) {
        const Glyph *g = ui_glyph(*c);
        if (g) {
            draw_glyph(g, x, by, gray);
            x += g->width + 1;   // 1 Box spacing
        } else {
            x += 6;              // unknown char: skip 5 + 1 spacing
        }
    }
    return x - bx;
}

void Renderer::draw_clock_glyph(const ClockGlyph *g, int bx, int by)
{
    if (!g) return;
    for (int row = 0; row < 10; row++) {
        uint16_t bits = g->rows[row];
        for (int col = 0; col < g->width; col++) {
            // bit (width-1-col) = column at physical x = col
            if (bits & (1u << (g->width - 1 - col))) {
                draw_box(bx + col, by + row, true, false);
            }
        }
        // OFF cells: implicit black (caller clears region if redrawing).
    }
}

int Renderer::draw_clock_text(const char *text, int bx, int by)
{
    int x = bx;
    for (const char *c = text; *c; c++) {
        const ClockGlyph *g = clock_glyph(*c);
        if (g) {
            draw_clock_glyph(g, x, by);
            x += g->width + 2;   // 2 Box spacing
        } else {
            x += 12;             // unknown char: skip 10 + 2 spacing
        }
    }
    return x - bx;
}

void Renderer::flush()
{
    if (in_frame_) {
        end_frame();
    }
    lv_obj_invalidate(canvas_);
    lv_timer_handler();
}
