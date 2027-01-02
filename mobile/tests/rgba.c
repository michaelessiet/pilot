/* native/phone_rgba.h: its colours, and which way it turns. `cc -O2 -I native tests/rgba.c -o /tmp/rgba && /tmp/rgba` */
#include "phone_rgba.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static int near(uint32_t c, int r, int g, int b) {
    return abs((int)(c & 255) - r) < 3 && abs((int)(c >> 8 & 255) - g) < 3 && abs((int)(c >> 16 & 255) - b) < 3 && c >> 24 == 255;
}

int main(void) {
    /* Video's black, white, red, green and blue, in BT.709; a camera's in BT.601. */
    const int video[5][6] = {{16, 128, 128, 0, 0, 0}, {235, 128, 128, 255, 255, 255}, {63, 102, 240, 255, 0, 0}, {173, 42, 26, 0, 255, 0}, {32, 240, 118, 0, 0, 255}};
    const int camera[5][6] = {{0, 128, 128, 0, 0, 0}, {255, 128, 128, 255, 255, 255}, {76, 85, 255, 254, 0, 0}, {150, 44, 21, 0, 255, 1}, {29, 255, 107, 0, 0, 254}};
    for (int full = 0; full < 2; full++) {
        for (int k = 0; k < 5; k++) {
            const int *c = full ? camera[k] : video[k];
            for (int step = 1; step < 3; step++) {
                uint8_t y[6], u[4], v[4];
                uint32_t out[6];
                for (int i = 0; i < 6; i++) y[i] = (uint8_t)c[0];
                for (int i = 0; i < 4; i++) u[i] = (uint8_t)c[1], v[i] = (uint8_t)c[2];
                ph_planes p = {y, u, v, 3, 4, step, 3, 1, full};
                ph_rgba(out, 3, &p, 0);
                assert(near(out[0], c[3], c[4], c[5]) && near(out[2], c[3], c[4], c[5]));
            }
        }
    }
    /* Three by two, its lights 10 to 60, turned each way, with a row longer than the picture. */
    const uint8_t y[6] = {10, 20, 30, 40, 50, 60}, c[2] = {128, 128};
    const ph_planes p = {y, c, c, 3, 2, 1, 3, 2, 1};
    const int want[4][8] = {{10, 20, 30, 0, 40, 50, 60, 0}, {40, 10, 0, 50, 20, 0, 60, 30}, {60, 50, 40, 0, 30, 20, 10, 0}, {30, 60, 0, 20, 50, 0, 10, 40}};
    for (int t = 0; t < 4; t++) {
        uint32_t out[9] = {0};
        ph_rgba(out, t % 2 ? 3 : 4, &p, t * 90);
        for (int i = 0; i < 8; i++) assert((int)(out[i] & 255) == want[t][i]);
    }
    /* A picture of the Mac's screen. */
    enum { W = 1920, H = 1200 };
    uint8_t *light = malloc(W * H), *colour = malloc(W * H / 2);
    uint32_t *out = malloc(W * H * 4);
    for (int i = 0; i < W * H; i++) light[i] = (uint8_t)(i * 7);
    for (int i = 0; i < W * H / 2; i++) colour[i] = (uint8_t)(i * 5);
    const ph_planes big = {light, colour, colour + 1, W, W, 2, W, H, 0};
    clock_t from = clock();
    for (int i = 0; i < 50; i++) ph_rgba(out, W, &big, 0);
    fprintf(stderr, "%.2f ms for 1920 by 1200 (%d)\n", (double)(clock() - from) * 1000 / CLOCKS_PER_SEC / 50, (int)(out[W * H / 2] & 255));
    puts("ok: a camera's and a decoder's pictures in colour, and turned");
    return 0;
}
