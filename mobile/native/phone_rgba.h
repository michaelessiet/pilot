/* A picture of a camera's or a decoder's, its light in one plane and its colours at half the size in two others,
   as red, green, blue and alpha. Plain C of its own, so that it is tried without a phone (tests/rgba.c). */
#ifndef PHONE_RGBA_H
#define PHONE_RGBA_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
    const uint8_t *y, *cb, *cr;
    int32_t y_row, c_row; /* from one row to the next, in bytes */
    int32_t c_step;       /* from one colour to the next in a row */
    int32_t w, h;
    int32_t full; /* 1: a camera's (BT.601, full range); 0: HD video's (BT.709, video range) */
} ph_planes;

static inline uint32_t ph_byte(int32_t v) { return (uint32_t)(v < 0 ? 0 : v > 255 ? 255 : v); }

/* One row, each point `next` after the last; two share a colour. */
static inline void ph_row(uint32_t *restrict to, ptrdiff_t next, const uint8_t *restrict y, const uint8_t *restrict cb, const uint8_t *restrict cr, int32_t step, int32_t w, int32_t full) {
    const int32_t light = full ? 256 : 298, low = full ? 0 : 16, r_v = full ? 359 : 459, g_u = full ? 88 : 55, g_v = full ? 183 : 136, b_u = full ? 454 : 541;
#define PH_POINT(l, r, g, b) (ph_byte(((l) + (r)) >> 8) | ph_byte(((l) + (g)) >> 8) << 8 | ph_byte(((l) + (b)) >> 8) << 16 | 0xff000000u)
    for (int32_t x = 0; x < w / 2; x++) {
        int32_t u = cb[x * step] - 128, v = cr[x * step] - 128;
        int32_t r = r_v * v + 128 - low * light, g = 128 - g_u * u - g_v * v - low * light, b = b_u * u + 128 - low * light;
        int32_t l = y[2 * x] * light;
        to[2 * x * next] = PH_POINT(l, r, g, b);
        int32_t m = y[2 * x + 1] * light;
        to[(2 * x + 1) * next] = PH_POINT(m, r, g, b);
    }
    if (w % 2) { /* The last of an odd row. */
        int32_t u = cb[w / 2 * step] - 128, v = cr[w / 2 * step] - 128, l = (y[w - 1] - low) * light + 128;
        to[(w - 1) * next] = PH_POINT(l, r_v * v, -g_u * u - g_v * v, b_u * u);
    }
#undef PH_POINT
}

/* All of it into `to`, whose rows are `stride` points apart, turned clockwise by `turn` degrees (0, 90, 180 or
   270): on its side, the picture there is `h` wide and `w` high. */
static inline void ph_rgba(uint32_t *to, ptrdiff_t stride, const ph_planes *p, int32_t turn) {
    for (int32_t i = 0; i < p->h; i++) {
        const uint8_t *y = p->y + (size_t)i * (size_t)p->y_row, *cb = p->cb + (size_t)(i / 2) * (size_t)p->c_row, *cr = p->cr + (size_t)(i / 2) * (size_t)p->c_row;
        /* The usual ones written out, so that the compiler does many points at once. */
        if (turn == 0 && p->c_step == 2 && !p->full) ph_row(to + i * stride, 1, y, cb, cr, 2, p->w, 0);
        else if (turn == 0 && p->c_step == 1 && !p->full) ph_row(to + i * stride, 1, y, cb, cr, 1, p->w, 0);
        else if (turn == 0) ph_row(to + i * stride, 1, y, cb, cr, p->c_step, p->w, p->full);
        else if (turn == 90) ph_row(to + (p->h - 1 - i), stride, y, cb, cr, p->c_step, p->w, p->full);
        else if (turn == 180) ph_row(to + (p->h - 1 - i) * stride + p->w - 1, -1, y, cb, cr, p->c_step, p->w, p->full);
        else ph_row(to + (p->w - 1) * stride + i, -stride, y, cb, cr, p->c_step, p->w, p->full);
    }
}

#endif
