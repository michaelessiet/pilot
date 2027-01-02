/* The Mac's screen, decoded by an Android phone: H.264 in, as Pilot's encoder gives it (native/pilot_view.m on the
   Mac), and out a picture in memory that the window draws (phone_android.h). What phone_video.m is on an iPhone.
   app/decode.android.uni is the only caller, from one thread. */

#include <media/NdkImageReader.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaFormat.h>
#include <pthread.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

#include "phone_android.h"

/* How long a piece may take to be taken in, and its picture to come out, in milliseconds. */
#define TAKES_MS 200
#define GIVES_MS 60

static AMediaCodec *codec;
static AImageReader *reader;
static ph_ring ring;
/* What the decoder was set up with, and how many bytes say how long a unit is. */
static uint8_t how[1024];
static int64_t how_n;
static int32_t how_w, how_h;
static int size_bytes;
static int64_t pieces;
/* How many pictures the decoder sent to the reader, and how many came there. */
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t came = PTHREAD_COND_INITIALIZER;
static int64_t sent, arrivals;

static void arrived(void *me, AImageReader *r) {
    (void)me, (void)r;
    pthread_mutex_lock(&lock);
    arrivals++;
    pthread_cond_signal(&came);
    pthread_mutex_unlock(&lock);
}

static void let_go(void) {
    if (codec) {
        AMediaCodec_stop(codec);
        AMediaCodec_delete(codec);
        codec = NULL;
    }
    if (reader) {
        AImageReader_setImageListener(reader, NULL);
        AImageReader_delete(reader);
        reader = NULL;
    }
    sent = arrivals = 0;
}

void ph_video_close(void) {
    let_go();
    ph_ring_free(&ring);
    how_n = 0;
}

/* The two parameter sets of an `avcC` record, as `sets_of` in phone_video.m reads them. */
static int sets_of(const uint8_t *b, int64_t n, const uint8_t *set[2], size_t len[2], int *size) {
    if (n < 9 || b[0] != 1 || (b[5] & 31) < 1) return 0;
    *size = (b[4] & 3) + 1;
    int64_t k = 6;
    len[0] = (size_t)(b[k] << 8 | b[k + 1]);
    set[0] = b + k + 2;
    k += 2 + (int64_t)len[0];
    for (int more = (b[5] & 31) - 1; more > 0; more--) {
        if (k + 2 > n) return 0;
        k += 2 + (b[k] << 8 | b[k + 1]);
    }
    if (k + 3 > n || b[k] < 1) return 0;
    len[1] = (size_t)(b[k + 1] << 8 | b[k + 2]);
    set[1] = b + k + 3;
    return k + 3 + (int64_t)len[1] <= n && len[0] > 0 && len[1] > 0;
}

static int start(const uint8_t *set[2], const size_t len[2], int32_t w, int32_t h) {
    /* Each set after the four bytes that begin a unit in Android's stream. */
    uint8_t one[sizeof how + 4] = {0, 0, 0, 1}, two[sizeof how + 4] = {0, 0, 0, 1};
    memcpy(one + 4, set[0], len[0]);
    memcpy(two + 4, set[1], len[1]);
    ANativeWindow *to = NULL;
    AImageReader_ImageListener l = {NULL, arrived};
    if (AImageReader_newWithUsage(w, h, AIMAGE_FORMAT_YUV_420_888, AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN, 3, &reader) != AMEDIA_OK) return 0;
    if (AImageReader_setImageListener(reader, &l) != AMEDIA_OK || AImageReader_getWindow(reader, &to) != AMEDIA_OK) return 0;
    codec = AMediaCodec_createDecoderByType("video/avc");
    if (!codec) return 0;
    AMediaFormat *f = AMediaFormat_new();
    AMediaFormat_setString(f, "mime", "video/avc");
    AMediaFormat_setInt32(f, "width", w);
    AMediaFormat_setInt32(f, "height", h);
    AMediaFormat_setInt32(f, "max-input-size", w * h);
    /* For somebody who watches now: each picture at once, and the phone's best pace. What an older Android doesn't
       know it passes over. */
    AMediaFormat_setInt32(f, "priority", 0);
    AMediaFormat_setInt32(f, "operating-rate", 60);
    AMediaFormat_setInt32(f, "low-latency", 1);
    AMediaFormat_setBuffer(f, "csd-0", one, len[0] + 4);
    AMediaFormat_setBuffer(f, "csd-1", two, len[1] + 4);
    int ok = AMediaCodec_configure(codec, f, to, NULL, 0) == AMEDIA_OK && AMediaCodec_start(codec) == AMEDIA_OK;
    AMediaFormat_delete(f);
    return ok;
}

/* Takes how to read what follows, pictures of `w` by `h`. A decoder goes on when that is the same as before. */
int32_t ph_video_setup(const uint8_t *b, int64_t n, int32_t w, int32_t h) {
    const uint8_t *set[2];
    size_t len[2];
    if (n > (int64_t)sizeof how || w < 16 || h < 16 || w > 8192 || h > 8192 || !sets_of(b, n, set, len, &size_bytes)) return 0;
    if (codec && n == how_n && w == how_w && h == how_h && memcmp(how, b, (size_t)n) == 0) return 1;
    let_go();
    memcpy(how, b, (size_t)n);
    how_n = n;
    how_w = w;
    how_h = h;
    if (!start(set, len, w, h)) {
        let_go();
        return 0;
    }
    return 1;
}

/* A piece as Android's decoder reads it: each unit after four bytes that begin it, instead of its length. How long
   that is, or -1 when it doesn't fit or isn't whole. */
static int64_t units(const uint8_t *b, int64_t n, uint8_t *to, int64_t cap) {
    int64_t at = 0;
    for (int64_t k = 0; k < n;) {
        if (k + size_bytes > n) return -1;
        int64_t len = 0;
        for (int i = 0; i < size_bytes; i++) len = len << 8 | b[k++];
        if (len > n - k || at + 4 + len > cap) return -1;
        memcpy(to + at, (const uint8_t[4]){0, 0, 0, 1}, 4);
        memcpy(to + at + 4, b + k, (size_t)len);
        at += 4 + len;
        k += len;
    }
    return at;
}

/* The newest picture that came to the reader, in the ring's next place; waits for those on their way. */
static AHardwareBuffer *taken(void) {
    struct timespec until;
    clock_gettime(CLOCK_REALTIME, &until);
    until.tv_nsec += GIVES_MS * 1000000;
    until.tv_sec += until.tv_nsec / 1000000000;
    until.tv_nsec %= 1000000000;
    pthread_mutex_lock(&lock);
    while (arrivals < sent && pthread_cond_timedwait(&came, &lock, &until) == 0) {}
    pthread_mutex_unlock(&lock);
    AImage *i = NULL;
    if (AImageReader_acquireLatestImage(reader, &i) != AMEDIA_OK || !i) return NULL;
    ph_planes p = {0};
    AImageCropRect c;
    uint8_t *y, *cb, *cr;
    int n;
    AHardwareBuffer *out = NULL;
    if (AImage_getPlaneData(i, 0, &y, &n) == AMEDIA_OK && AImage_getPlaneData(i, 1, &cb, &n) == AMEDIA_OK && AImage_getPlaneData(i, 2, &cr, &n) == AMEDIA_OK &&
        AImage_getPlaneRowStride(i, 0, &p.y_row) == AMEDIA_OK && AImage_getPlaneRowStride(i, 1, &p.c_row) == AMEDIA_OK && AImage_getPlanePixelStride(i, 1, &p.c_step) == AMEDIA_OK && AImage_getCropRect(i, &c) == AMEDIA_OK) {
        /* What is shown of it: a decoder's memory is a multiple of 16 each way. */
        int32_t x = c.left & ~1, top = c.top & ~1;
        p.y = y + (size_t)top * (size_t)p.y_row + x;
        p.cb = cb + (size_t)(top / 2) * (size_t)p.c_row + (x / 2) * p.c_step;
        p.cr = cr + (size_t)(top / 2) * (size_t)p.c_row + (x / 2) * p.c_step;
        p.w = c.right - x < how_w ? c.right - x : how_w;
        p.h = c.bottom - top < how_h ? c.bottom - top : how_h;
        if (p.w > 0 && p.h > 0) out = ph_ring_put(&ring, &p, 0);
    }
    AImage_delete(i);
    return out;
}

/* Decodes one piece: the picture's memory, 0 when none came of it yet, or -1 when the decoder is gone, as when
   the app was away and another has it. */
int64_t ph_video_decode(const uint8_t *b, int64_t n) {
    if (!codec) return -1;
    ssize_t in = AMediaCodec_dequeueInputBuffer(codec, TAKES_MS * 1000);
    size_t cap = 0;
    uint8_t *to = in >= 0 ? AMediaCodec_getInputBuffer(codec, (size_t)in, &cap) : NULL;
    int64_t size = to ? units(b, n, to, (int64_t)cap) : -1;
    /* Times only have to grow; the app keeps each picture's own. */
    if (size < 0 || AMediaCodec_queueInputBuffer(codec, (size_t)in, 0, (size_t)size, (uint64_t)(pieces++ * 16667), 0) != AMEDIA_OK) {
        let_go();
        return -1;
    }
    int given = 0;
    for (int64_t wait = GIVES_MS * 1000;;) {
        AMediaCodecBufferInfo about;
        ssize_t at = AMediaCodec_dequeueOutputBuffer(codec, &about, wait);
        if (at >= 0) {
            if (AMediaCodec_releaseOutputBuffer(codec, (size_t)at, about.size > 0) != AMEDIA_OK) {
                let_go();
                return -1;
            }
            if (about.size > 0) given = 1, sent++;
            /* Any others that are ready, without waiting: only the newest is seen. */
            wait = 0;
        } else if (at == AMEDIACODEC_INFO_TRY_AGAIN_LATER) {
            break;
        } else if (at != AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED && at != AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) {
            let_go();
            return -1;
        }
    }
    return given ? (int64_t)(intptr_t)taken() : 0;
}
