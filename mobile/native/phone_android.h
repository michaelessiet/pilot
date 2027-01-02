/* Pictures in memory of the system's, which uni's window draws (`ui.surface_picture`): a few that are written in
   turn, so that none is written over while the window may still copy it. */
#ifndef PHONE_ANDROID_H
#define PHONE_ANDROID_H

#include <android/hardware_buffer.h>

#include "phone_rgba.h"

#define PH_KEPT 6

typedef struct {
    AHardwareBuffer *kept[PH_KEPT];
    int at; /* the next to be written */
} ph_ring;

static inline void ph_ring_free(ph_ring *r) {
    for (int i = 0; i < PH_KEPT; i++) {
        if (r->kept[i]) AHardwareBuffer_release(r->kept[i]);
        r->kept[i] = NULL;
    }
    r->at = 0;
}

/* Writes a picture into the next, turned clockwise, and gives it; NULL when it couldn't. One of another size is
   let go only as its turn comes, since what was given before may be on its way to the window. */
static inline AHardwareBuffer *ph_ring_put(ph_ring *r, const ph_planes *p, int32_t turn) {
    int32_t w = turn % 180 ? p->h : p->w, h = turn % 180 ? p->w : p->h;
    AHardwareBuffer **b = &r->kept[r->at];
    AHardwareBuffer_Desc is = {0};
    if (*b) AHardwareBuffer_describe(*b, &is);
    if (is.width != (uint32_t)w || is.height != (uint32_t)h) {
        if (*b) AHardwareBuffer_release(*b);
        *b = NULL;
        const AHardwareBuffer_Desc d = {.width = (uint32_t)w, .height = (uint32_t)h, .layers = 1, .format = AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM, .usage = AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN | AHARDWAREBUFFER_USAGE_CPU_WRITE_OFTEN};
        if (AHardwareBuffer_allocate(&d, b) != 0) {
            *b = NULL;
            return NULL;
        }
        AHardwareBuffer_describe(*b, &is);
    }
    void *to = NULL;
    if (AHardwareBuffer_lock(*b, AHARDWAREBUFFER_USAGE_CPU_WRITE_OFTEN, -1, NULL, &to) != 0 || !to) return NULL;
    ph_rgba(to, (ptrdiff_t)is.stride, p, turn);
    AHardwareBuffer_unlock(*b, NULL);
    AHardwareBuffer *it = *b;
    r->at = (r->at + 1) % PH_KEPT;
    return it;
}

#endif
