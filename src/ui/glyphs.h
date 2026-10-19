/**
 * Watchful UI Font — canonical glyph data (bitmask arrays)
 *
 * Source: Watchful Design System v1.0 (locked baseline).
 * Format (D1): one uint8_t per row; bit = cell (1 = ON / ■, 0 = OFF / ·).
 *   - 5x5 glyphs (A-Z, 0-9, symbols): 5 rows, 5 columns (bits 4..0).
 *   - Variable-width punctuation: 5 rows, width as specified; bits width-1..0.
 *
 * Encoding note: glyph rows use ASCII '#' = ON (■) and '.' = OFF (·) so the
 * macros work portably with single-byte characters.
 *
 * Uppercase only. Spacing handled by the renderer (1 Box between glyphs).
 */

#ifndef WATCHFUL_GLYPHS_H
#define WATCHFUL_GLYPHS_H

#include <stdint.h>

// A glyph: 5 rows of up to 5 bits each, plus its width in cells.
typedef struct {
    uint8_t width;       // number of active columns (1..5)
    uint8_t rows[5];     // bit (width-1) is the leftmost column
} Glyph;

// Build a 5x5 glyph row from a 5-char string of '#' (ON) / '.' (OFF).
// MSB of the byte = leftmost column.
#define ROW5(s) ((uint8_t)( \
    ((s)[0] == '#' ? 0x10 : 0) | \
    ((s)[1] == '#' ? 0x08 : 0) | \
    ((s)[2] == '#' ? 0x04 : 0) | \
    ((s)[3] == '#' ? 0x02 : 0) | \
    ((s)[4] == '#' ? 0x01 : 0) ))

// Macro to define a fixed 5x5 glyph: GLYPH5(row1, row2, row3, row4, row5)
#define GLYPH5(a,b,c,d,e) { 5, { ROW5(a), ROW5(b), ROW5(c), ROW5(d), ROW5(e) } }

// --- Letters A-Z (all 5x5) ---
static const Glyph GLYPH_A = GLYPH5(".###.","#...#","#####","#...#","#...#");
static const Glyph GLYPH_B = GLYPH5("####.","#...#","####.","#...#","####.");
static const Glyph GLYPH_C = GLYPH5(".####","#....","#....","#....",".####");
static const Glyph GLYPH_D = GLYPH5("####.","#...#","#...#","#...#","####.");
static const Glyph GLYPH_E = GLYPH5("#####","#....","####.","#....","#####");
static const Glyph GLYPH_F = GLYPH5("#####","#....","####.","#....","#....");
static const Glyph GLYPH_G = GLYPH5(".####","#....","#..##","#...#",".####");
static const Glyph GLYPH_H = GLYPH5("#...#","#...#","#####","#...#","#...#");
static const Glyph GLYPH_I = GLYPH5("#####","..#..","..#..","..#..","#####");
static const Glyph GLYPH_J = GLYPH5("#####","...#.","...#.","#..#.",".##..");
static const Glyph GLYPH_K = GLYPH5("#...#","#..#.","###..","#..#.","#...#");
static const Glyph GLYPH_L = GLYPH5("#....","#....","#....","#....","#####");
static const Glyph GLYPH_M = GLYPH5("#...#","##.##","#.#.#","#...#","#...#");
static const Glyph GLYPH_N = GLYPH5("#...#","##..#","#.#.#","#..##","#...#");
static const Glyph GLYPH_O = GLYPH5(".###.","#...#","#...#","#...#",".###.");
static const Glyph GLYPH_P = GLYPH5("####.","#...#","####.","#....","#....");
static const Glyph GLYPH_Q = GLYPH5(".###.","#...#","#.#.#","#..#.",".##.#");
static const Glyph GLYPH_R = GLYPH5("####.","#...#","####.","#..#.","#...#");
static const Glyph GLYPH_S = GLYPH5(".####","#....",".###.","....#","####.");
static const Glyph GLYPH_T = GLYPH5("#####","..#..","..#..","..#..","..#..");
static const Glyph GLYPH_U = GLYPH5("#...#","#...#","#...#","#...#",".###.");
static const Glyph GLYPH_V = GLYPH5("#...#","#...#","#...#",".#.#.","..#..");
static const Glyph GLYPH_W = GLYPH5("#...#","#...#","#.#.#","##.##","#...#");
static const Glyph GLYPH_X = GLYPH5("#...#",".#.#.","..#..",".#.#.","#...#");
static const Glyph GLYPH_Y = GLYPH5("#...#",".#.#.","..#..","..#..","..#..");
static const Glyph GLYPH_Z = GLYPH5("#####","...#.","..#..",".#...","#####");

// --- Numbers 0-9 (all 5x5) ---
static const Glyph GLYPH_0 = GLYPH5(".###.","#..##","#.#.#","##..#",".###.");
static const Glyph GLYPH_1 = GLYPH5("###..","..#..","..#..","..#..","#####");
static const Glyph GLYPH_2 = GLYPH5("####.","....#",".###.","#....","#####");
static const Glyph GLYPH_3 = GLYPH5("####.","....#",".###.","....#","####.");
static const Glyph GLYPH_4 = GLYPH5("..##.",".#.#.","#..#.","#####","...#.");
static const Glyph GLYPH_5 = GLYPH5("#####","#....","####.","....#","####.");
static const Glyph GLYPH_6 = GLYPH5(".####","#....","####.","#...#",".###.");
static const Glyph GLYPH_7 = GLYPH5("#####","....#","...#.","..#..",".#...");
static const Glyph GLYPH_8 = GLYPH5(".###.","#...#",".###.","#...#",".###.");
static const Glyph GLYPH_9 = GLYPH5(".###.","#...#",".####","....#","####.");

// --- Core punctuation (variable width) ---
// '.' width 1
static const Glyph GLYPH_DOT    = { 1, { 0x00, 0x00, 0x00, 0x00, 0x01 } };
// ',' width 2
static const Glyph GLYPH_COMMA  = { 2, { 0x00, 0x00, 0x00, 0x01, 0x02 } };
// ':' width 1
static const Glyph GLYPH_COLON  = { 1, { 0x00, 0x01, 0x00, 0x01, 0x00 } };
// ';' width 2
static const Glyph GLYPH_SEMI   = { 2, { 0x00, 0x01, 0x00, 0x01, 0x02 } };
// '?' width 5
static const Glyph GLYPH_QUESTION = GLYPH5(".###.","#...#","..##.",".....","..#..");
// '!' width 1
static const Glyph GLYPH_EXCLAM  = { 1, { 0x01, 0x01, 0x01, 0x00, 0x01 } };
// '-' width 3
static const Glyph GLYPH_MINUS   = { 3, { 0x00, 0x00, 0x07, 0x00, 0x00 } };
// '_' width 5
static const Glyph GLYPH_UNDER   = GLYPH5(".....",".....",".....",".....","#####");
// '+' width 3
static const Glyph GLYPH_PLUS    = { 3, { 0x00, 0x02, 0x07, 0x02, 0x00 } };
// '=' width 3
static const Glyph GLYPH_EQUAL   = { 3, { 0x00, 0x07, 0x00, 0x07, 0x00 } };
// '/' width 5
static const Glyph GLYPH_SLASH   = GLYPH5("....#","...#.","..#..",".#...","#....");
// '\' width 5
static const Glyph GLYPH_BSLASH  = GLYPH5("#....",".#...","..#..","...#.","....#");
// ''' width 2
static const Glyph GLYPH_APOST   = { 2, { 0x01, 0x02, 0x00, 0x00, 0x00 } };
// '"' width 3
static const Glyph GLYPH_QUOTE   = { 3, { 0x03, 0x06, 0x00, 0x00, 0x00 } };
// '(' width 2
static const Glyph GLYPH_LPAREN  = { 2, { 0x01, 0x02, 0x02, 0x02, 0x01 } };
// ')' width 2
static const Glyph GLYPH_RPAREN  = { 2, { 0x02, 0x01, 0x01, 0x01, 0x02 } };
// '[' width 2
static const Glyph GLYPH_LBRACK  = { 2, { 0x03, 0x02, 0x02, 0x02, 0x03 } };
// ']' width 2
static const Glyph GLYPH_RBRACK  = { 2, { 0x03, 0x01, 0x01, 0x01, 0x03 } };
// '<' width 3
static const Glyph GLYPH_LT      = { 3, { 0x01, 0x02, 0x04, 0x02, 0x01 } };
// '>' width 3
static const Glyph GLYPH_GT      = { 3, { 0x04, 0x02, 0x01, 0x02, 0x04 } };

// --- Additional symbols (all 5x5) ---
// DHYN mode icon, drawn from DHYN.svg (5x5 box grid; white cells = lit).
static const Glyph GLYPH_DHYN    = GLYPH5("#...#",".###.","#.#.#",".###.","#...#");
// Legacy star: now used as the SLEP mode icon.
static const Glyph GLYPH_STAR    = GLYPH5("#.#.#",".###.","..#..",".###.","#.#.#");
static const Glyph GLYPH_HASH    = GLYPH5(".#.#.","#####",".#.#.","#####",".#.#.");
static const Glyph GLYPH_PERCENT = GLYPH5("##..#","##.#.","..#..",".#.##","#..##");
static const Glyph GLYPH_AMP     = GLYPH5(".##..","#..#.",".##..","#.#.#",".###.");
static const Glyph GLYPH_AT      = GLYPH5(".###.","#...#","#.###","#.#.#",".####");

// --- Directional UI glyphs (all 5x5) ---
static const Glyph GLYPH_UP    = GLYPH5("..#..",".###.","#.#.#","..#..","..#..");
static const Glyph GLYPH_DOWN  = GLYPH5("..#..","..#..","#.#.#",".###.","..#..");
static const Glyph GLYPH_LEFT  = GLYPH5("..#..",".#...","#####",".#...","..#..");
static const Glyph GLYPH_RIGHT = GLYPH5("..#..","...#.","#####","...#.","..#..");

// --- UI state / action glyphs (all 5x5) ---
static const Glyph GLYPH_EMPTY   = GLYPH5("#####","#...#","#...#","#...#","#####");
static const Glyph GLYPH_FILLED  = GLYPH5("#####","#####","#####","#####","#####");
// Sound output: filled circle (corners cut) — the active mode's indicator
// when it alerts by sound instead of vibration.
static const Glyph GLYPH_CIRCLE  = GLYPH5(".###.","#####","#####","#####",".###.");
static const Glyph GLYPH_ADD     = GLYPH5("..#..","..#..","#####","..#..","..#..");
static const Glyph GLYPH_REMOVE  = GLYPH5(".....",".....","#####",".....",".....");

// ---------------------------------------------------------------------------
// Clock Font v1 — Home screen clock only (design system section 4).
// Digits: 10x10 Boxes. Colon: 2x10 Boxes. Character spacing: 2 Boxes.
// One uint16_t per row; bit (width-1) = leftmost column.
// ---------------------------------------------------------------------------
typedef struct {
    uint8_t width;        // 10 for digits, 2 for colon
    uint16_t rows[10];    // bit (width-1) is the leftmost column
} ClockGlyph;

#define ROW10(s) ((uint16_t)( \
    ((s)[0]  == '#' ? 0x0200 : 0) | ((s)[1]  == '#' ? 0x0100 : 0) | \
    ((s)[2]  == '#' ? 0x0080 : 0) | ((s)[3]  == '#' ? 0x0040 : 0) | \
    ((s)[4]  == '#' ? 0x0020 : 0) | ((s)[5]  == '#' ? 0x0010 : 0) | \
    ((s)[6]  == '#' ? 0x0008 : 0) | ((s)[7]  == '#' ? 0x0004 : 0) | \
    ((s)[8]  == '#' ? 0x0002 : 0) | ((s)[9]  == '#' ? 0x0001 : 0) ))

#define CLOCKGLYPH(a,b,c,d,e,f,g,h,i,j) { 10, { ROW10(a), ROW10(b), ROW10(c), ROW10(d), ROW10(e), ROW10(f), ROW10(g), ROW10(h), ROW10(i), ROW10(j) } }

static const ClockGlyph CLOCK_0 = CLOCKGLYPH("..######..",".########.","##....####","##...#####","##..###.##","##.###..##","#####...##","####....##",".########.","..######..");
static const ClockGlyph CLOCK_1 = CLOCKGLYPH("######....","######....","....##....","....##....","....##....","....##....","....##....","....##....","##########","##########");
static const ClockGlyph CLOCK_2 = CLOCKGLYPH("########..","#########.","........##","........##","..#######.",".#######..","##........","##........","##########","##########");
static const ClockGlyph CLOCK_3 = CLOCKGLYPH("########..","#########.","........##","........##","..#######.","..#######.","........##","........##","#########.","########..");
static const ClockGlyph CLOCK_4 = CLOCKGLYPH("....####..","...#####..","..###.##..",".###..##..","###...##..","##....##..","##########","##########","......##..","......##..");
static const ClockGlyph CLOCK_5 = CLOCKGLYPH("##########","##########","##........","##........","########..","#########.","........##","........##","#########.","########..");
static const ClockGlyph CLOCK_6 = CLOCKGLYPH("..########",".#########","##........","##........","########..","#########.","##......##","##......##",".########.","..######..");
static const ClockGlyph CLOCK_7 = CLOCKGLYPH("##########","##########","........##",".......###","......###.",".....###..","....###...","...###....","..###.....","..##......");
static const ClockGlyph CLOCK_8 = CLOCKGLYPH("..######..",".########.","##......##","##......##",".########.",".########.","##......##","##......##",".########.","..######..");
static const ClockGlyph CLOCK_9 = CLOCKGLYPH("..######..",".########.","##......##","##......##",".#########","..########","........##","........##","#########.","########..");
// ':' 2 wide, 10 tall
static const ClockGlyph CLOCK_COLON = { 2, { 0x00, 0x00, 0x03, 0x03, 0x00, 0x00, 0x03, 0x03, 0x00, 0x00 } };

// Lookup: ASCII char -> UI Font glyph. Returns NULL if not in the set.
// (uppercase A-Z, 0-9, and the punctuation/symbol set above)
const Glyph *ui_glyph(char c);

// Lookup: '0'-'9' or ':' -> Clock Font glyph. Returns NULL if not in set.
const ClockGlyph *clock_glyph(char c);

#endif // WATCHFUL_GLYPHS_H
