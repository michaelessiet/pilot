/* Where there is no Mac, and so no simulator: the same calls as native/pilot_device.m has, for the
   tests. Frames are counted, and what is touched, pressed and typed is noted down. A simulator
   whose name starts with "TRIAL" can be reached, and its picture is a few words. */
#ifndef __APPLE__

#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct note {
    struct note *next;
    int32_t kind, phase;
    double x, y;
    char text[64];
} note;

typedef struct {
    int64_t number, came;
    int32_t width, height;
    int seen;
    note *first, *end;
} device;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static device devices[16];
static int64_t made;

static device *find(int64_t number) {
    for (int i = 0; i < 16; i++) {
        if (number > 0 && devices[i].number == number) return &devices[i];
    }
    return NULL;
}

static void noted(int64_t number, int32_t kind, double x, double y, int32_t phase, const char *text) {
    pthread_mutex_lock(&lock);
    device *d = find(number);
    if (d) {
        note *n = calloc(1, sizeof *n);
        n->kind = kind;
        n->x = x;
        n->y = y;
        n->phase = phase;
        snprintf(n->text, sizeof n->text, "%s", text);
        if (d->end) d->end->next = n;
        else d->first = n;
        d->end = n;
    }
    pthread_mutex_unlock(&lock);
}

int64_t pdv_open(void) {
    int64_t number = 0;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < 16 && !number; i++) {
        if (!devices[i].number) {
            number = ++made;
            devices[i] = (device){.number = number, .seen = 1};
        }
    }
    pthread_mutex_unlock(&lock);
    return number;
}

void pdv_close(int64_t number) {
    pthread_mutex_lock(&lock);
    device *d = find(number);
    if (d) {
        while (d->first) {
            note *n = d->first;
            d->first = n->next;
            free(n);
        }
        memset(d, 0, sizeof *d);
    }
    pthread_mutex_unlock(&lock);
}

int32_t pdv_iphone(int64_t number, const char *udid, const char *developer, char *why, int64_t room) {
    (void)developer;
    int ok = 0;
    pthread_mutex_lock(&lock);
    device *d = find(number);
    if (d && strncmp(udid, "TRIAL", 5) == 0) {
        d->came = 1;
        d->width = 1206;
        d->height = 2622;
        ok = 1;
    }
    pthread_mutex_unlock(&lock);
    if (!ok) snprintf(why, (size_t)room, "Simulators are on a Mac.");
    return ok;
}

int32_t pdv_frame(int64_t number, const uint8_t *rgba, int32_t w, int32_t h) {
    (void)rgba;
    pthread_mutex_lock(&lock);
    device *d = find(number);
    if (d) {
        d->came++;
        d->width = w;
        d->height = h;
    }
    pthread_mutex_unlock(&lock);
    return d != NULL;
}

void *pdv_view(int64_t number) {
    (void)number;
    return NULL;
}

/* In place of a view: whether one is in sight (for the tests). */
void pdv_show(int64_t number, int32_t seen) {
    pthread_mutex_lock(&lock);
    device *d = find(number);
    if (d) d->seen = seen;
    pthread_mutex_unlock(&lock);
}

int32_t pdv_seen(int64_t number) {
    pthread_mutex_lock(&lock);
    device *d = find(number);
    int32_t seen = d ? d->seen : 0;
    pthread_mutex_unlock(&lock);
    return seen;
}

int32_t pdv_runs(int64_t number) {
    pthread_mutex_lock(&lock);
    int32_t on = find(number) != NULL;
    pthread_mutex_unlock(&lock);
    return on;
}

void pdv_touch(int64_t number, double x, double y, int32_t phase) {
    noted(number, 1, x, y, phase, "");
}

void pdv_press(int64_t number, int32_t which) {
    noted(number, 3, 0, 0, 0, which == 2 ? "GoBack" : which == 1 ? "Power" : "GoHome");
}

int32_t pdv_type(int64_t number, const char *text) {
    for (const char *c = text; *c; c++) {
        if ((unsigned char)*c > 126) return 0;
    }
    noted(number, 2, 0, 0, 0, text);
    return 1;
}

int32_t pdv_asked(int64_t number, double *at, int32_t *phase, char *text) {
    pthread_mutex_lock(&lock);
    device *d = find(number);
    note *n = d ? d->first : NULL;
    if (n) {
        d->first = n->next;
        if (!d->first) d->end = NULL;
    }
    pthread_mutex_unlock(&lock);
    if (!n) return 0;
    int32_t kind = n->kind;
    at[0] = n->x;
    at[1] = n->y;
    *phase = n->phase;
    memcpy(text, n->text, sizeof n->text);
    free(n);
    return kind;
}

void pdv_stats(int64_t number, int64_t *out) {
    memset(out, 0, 4 * sizeof *out);
    pthread_mutex_lock(&lock);
    device *d = find(number);
    if (d) {
        out[0] = out[1] = d->came;
        out[2] = d->width;
        out[3] = d->height;
    }
    pthread_mutex_unlock(&lock);
}

int64_t pdv_picture(int64_t number, int32_t side, uint8_t *out, int64_t room) {
    (void)side;
    pthread_mutex_lock(&lock);
    device *d = find(number);
    int64_t n = d && d->came ? 13 : 0;
    pthread_mutex_unlock(&lock);
    if (n > room) n = 0;
    memcpy(out, "not a picture", (size_t)n);
    return n;
}
#endif
