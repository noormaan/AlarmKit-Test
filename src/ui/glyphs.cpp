/**
 * Watchful UI Font — glyph lookup.
 * Maps an ASCII character to its canonical 5x5/5-row UI-Font glyph.
 */

#include "glyphs.h"

#include <cstddef>

const Glyph *ui_glyph(char c)
{
    switch (c) {
    case 'A': return &GLYPH_A;
    case 'B': return &GLYPH_B;
    case 'C': return &GLYPH_C;
    case 'D': return &GLYPH_D;
    case 'E': return &GLYPH_E;
    case 'F': return &GLYPH_F;
    case 'G': return &GLYPH_G;
    case 'H': return &GLYPH_H;
    case 'I': return &GLYPH_I;
    case 'J': return &GLYPH_J;
    case 'K': return &GLYPH_K;
    case 'L': return &GLYPH_L;
    case 'M': return &GLYPH_M;
    case 'N': return &GLYPH_N;
    case 'O': return &GLYPH_O;
    case 'P': return &GLYPH_P;
    case 'Q': return &GLYPH_Q;
    case 'R': return &GLYPH_R;
    case 'S': return &GLYPH_S;
    case 'T': return &GLYPH_T;
    case 'U': return &GLYPH_U;
    case 'V': return &GLYPH_V;
    case 'W': return &GLYPH_W;
    case 'X': return &GLYPH_X;
    case 'Y': return &GLYPH_Y;
    case 'Z': return &GLYPH_Z;
    case '0': return &GLYPH_0;
    case '1': return &GLYPH_1;
    case '2': return &GLYPH_2;
    case '3': return &GLYPH_3;
    case '4': return &GLYPH_4;
    case '5': return &GLYPH_5;
    case '6': return &GLYPH_6;
    case '7': return &GLYPH_7;
    case '8': return &GLYPH_8;
    case '9': return &GLYPH_9;
    case '.': return &GLYPH_DOT;
    case ',': return &GLYPH_COMMA;
    case ':': return &GLYPH_COLON;
    case ';': return &GLYPH_SEMI;
    case '?': return &GLYPH_QUESTION;
    case '!': return &GLYPH_EXCLAM;
    case '-': return &GLYPH_MINUS;
    case '_': return &GLYPH_UNDER;
    case '+': return &GLYPH_PLUS;
    case '=': return &GLYPH_EQUAL;
    case '/': return &GLYPH_SLASH;
    case '\\': return &GLYPH_BSLASH;
    case '\'': return &GLYPH_APOST;
    case '"': return &GLYPH_QUOTE;
    case '(': return &GLYPH_LPAREN;
    case ')': return &GLYPH_RPAREN;
    case '[': return &GLYPH_LBRACK;
    case ']': return &GLYPH_RBRACK;
    case '<': return &GLYPH_LT;
    case '>': return &GLYPH_GT;
    case '*': return &GLYPH_DHYN;   // DHYN mode icon (from DHYN.svg)
    case '#': return &GLYPH_HASH;
    case '%': return &GLYPH_PERCENT;
    case '&': return &GLYPH_AMP;
    case '@': return &GLYPH_AT;
    default:  return NULL;
    }
}

const ClockGlyph *clock_glyph(char c)
{
    switch (c) {
    case '0': return &CLOCK_0;
    case '1': return &CLOCK_1;
    case '2': return &CLOCK_2;
    case '3': return &CLOCK_3;
    case '4': return &CLOCK_4;
    case '5': return &CLOCK_5;
    case '6': return &CLOCK_6;
    case '7': return &CLOCK_7;
    case '8': return &CLOCK_8;
    case '9': return &CLOCK_9;
    case ':': return &CLOCK_COLON;
    default:  return NULL;
    }
}
