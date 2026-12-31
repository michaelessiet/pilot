/* Pilot's pictures of the screen, the native part: the main display through ScreenCaptureKit,
   small (the system scales it), one picture at a time and only when one is asked for. Pictures
   are compared in tiles of 32 pixels, so Pilot knows where the screen changed since the one it
   keeps (`ps_stream_mark`, `ps_stream_changed`), and any part of the latest is at hand
   (`ps_stream_picture`). Pilot's own windows are left out of them.

   It was a stream, five frames a second for as long as Pilot ran. A stream that leaves any
   window out holds the whole display at 60 Hz, other apps too, on a display that draws 120
   (measured on macOS 27); one that leaves none out doesn't, but has Pilot's own windows in it.
   So nothing runs between pictures now.

   It never asks for the permission to record the screen: without it, `ps_stream_start` says
   no and no picture is taken. Written without ARC, as the rest of the native part has no
   flags. */

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#include <libproc.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define TILE 32
/* The most processes of Pilot's own looked for on the screen: itself and its overlays. */
#define OURS 8
/* A picture that hasn't come after this long, in ms, isn't waited for any more. */
#define LOST_MS 3000

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t came = PTHREAD_COND_INITIALIZER;
static dispatch_queue_t work;
/* Whether pictures may be taken, and how wide. */
static volatile int on;
static int most_wide;
/* The latest picture, BGRA, `fw` by `fh` pixels, of a display `dw` by `dh` points; when it was
   asked for; and the one changes are counted from, of the same size, when there is one. */
static uint8_t *latest, *kept;
static int fw, fh, kw, kh;
static double dw, dh;
static double latest_at;
/* The picture being taken: its number, when it was asked for, 0 for none; and how many failed. */
static int64_t taking, numbered, failures;
static double taking_at;
/* How long the pictures took, in all, for the mean. */
static double took_ms;
static int64_t taken;

/* Only on `work`: the filter used last, its display, and whose windows it leaves out. */
static SCContentFilter *filter;
static CGDirectDisplayID filter_display;
static CGRect filter_bounds;
static pid_t out_pids[OURS];
static int out_n;
/* Pilot's windows on the screen (`ours_on_screen`) when ScreenCaptureKit didn't list one of its
   processes however often it was asked: it isn't asked again while they are the same. */
static uint64_t unlisted;

static double now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000.0 + t.tv_nsec / 1e6;
}

/* Whether a process is this one, or one that it started of the same program: the overlay, which
   draws Pilot's marks and its bar. A program that a command started for the user isn't Pilot,
   though Pilot started it. */
static int is_ours(pid_t pid) {
    pid_t me = getpid();
    if (pid == me) return 1;
    struct proc_bsdinfo info;
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sizeof info) != (int)sizeof info) return 0;
    if (info.pbi_ppid != (uint32_t)me) return 0;
    char its[PROC_PIDPATHINFO_MAXSIZE], mine[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(pid, its, sizeof its) <= 0 || proc_pidpath(me, mine, sizeof mine) <= 0) return 0;
    return !strcmp(its, mine);
}

static int among(pid_t pid, const pid_t *pids, int n) {
    for (int i = 0; i < n; i++) {
        if (pids[i] == pid) return 1;
    }
    return 0;
}

/* Pilot's processes that have a window on the screen now, into `pids`; how many. And which
   windows those are, as one number, into `windows`. */
static int ours_on_screen(pid_t *pids, uint64_t *windows) {
    int n = 0, seen_n = 0;
    pid_t seen[256];
    *windows = 0;
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
    if (!list) return 0;
    for (NSDictionary *w in (NSArray *)list) {
        pid_t pid = [w[(NSString *)kCGWindowOwnerPID] intValue];
        if (!among(pid, seen, seen_n)) {
            if (seen_n < 256) seen[seen_n++] = pid;
            if (n < OURS && is_ours(pid)) pids[n++] = pid;
        }
        if (among(pid, pids, n)) *windows = *windows * 31 + [w[(NSString *)kCGWindowNumber] unsignedLongLongValue] + 1;
    }
    CFRelease(list);
    return n;
}

/* Where picture `b` (`w` by `h`) differs from `a`, tile by tile, every other pixel of every
   other row: the box of tiles into `box` (x0, y0, x1, y1), and 1; 0 when they are the same. */
static int differ(const uint8_t *a, const uint8_t *b, int w, int h, int *box) {
    int any = 0;
    for (int ty = 0; ty * TILE < h; ty++) {
        for (int tx = 0; tx * TILE < w; tx++) {
            if (any && tx >= box[0] && tx <= box[2] && ty >= box[1] && ty <= box[3]) continue;
            int differs = 0;
            for (int y = ty * TILE; y < (ty + 1) * TILE && y < h && !differs; y += 2) {
                const uint8_t *p = a + (size_t)y * w * 4, *q = b + (size_t)y * w * 4;
                for (int x = tx * TILE; x < (tx + 1) * TILE && x < w; x += 2) {
                    int d = abs(p[x * 4] - q[x * 4]) + abs(p[x * 4 + 1] - q[x * 4 + 1]) + abs(p[x * 4 + 2] - q[x * 4 + 2]);
                    if (d > 24) {
                        differs = 1;
                        break;
                    }
                }
            }
            if (!differs) continue;
            if (!any) {
                box[0] = box[2] = tx;
                box[1] = box[3] = ty;
                any = 1;
            }
            if (tx < box[0]) box[0] = tx;
            if (tx > box[2]) box[2] = tx;
            if (ty < box[1]) box[1] = ty;
            if (ty > box[3]) box[3] = ty;
        }
    }
    return any;
}

/* Picture `n` is here (`px`), or isn't coming (NULL): whoever waits for it is told. */
static void finished(int64_t n, CVPixelBufferRef px, double w_points, double h_points) {
    uint8_t *copy = NULL;
    int w = 0, h = 0;
    if (px) {
        CVPixelBufferLockBaseAddress(px, kCVPixelBufferLock_ReadOnly);
        const uint8_t *base = CVPixelBufferGetBaseAddress(px);
        size_t row = CVPixelBufferGetBytesPerRow(px);
        w = (int)CVPixelBufferGetWidth(px);
        h = (int)CVPixelBufferGetHeight(px);
        if (base && w > 0 && h > 0) copy = malloc((size_t)w * h * 4);
        for (int y = 0; copy && y < h; y++) memcpy(copy + (size_t)y * w * 4, base + (size_t)y * row, (size_t)w * 4);
        CVPixelBufferUnlockBaseAddress(px, kCVPixelBufferLock_ReadOnly);
    }
    pthread_mutex_lock(&lock);
    if (taking == n) {
        taking = 0;
        if (copy && on) {
            free(latest);
            latest = copy;
            copy = NULL;
            fw = w;
            fh = h;
            dw = w_points;
            dh = h_points;
            latest_at = taking_at;
            took_ms += now_ms() - taking_at;
            taken++;
        } else {
            failures++;
        }
        pthread_cond_broadcast(&came);
    }
    pthread_mutex_unlock(&lock);
    free(copy);
}

/* Takes picture `n` with the filter there is. On `work`. */
static void capture(int64_t n) {
    SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
    double pw = filter_bounds.size.width, ph = filter_bounds.size.height;
    int w = most_wide < pw ? most_wide : (int)pw;
    config.width = w;
    config.height = (size_t)(w * ph / pw);
    config.showsCursor = NO;
    config.pixelFormat = kCVPixelFormatType_32BGRA;
    [SCScreenshotManager captureSampleBufferWithFilter:filter configuration:config completionHandler:^(CMSampleBufferRef buffer, NSError *error) {
        finished(n, !error && buffer ? CMSampleBufferGetImageBuffer(buffer) : NULL, pw, ph);
    }];
    [config release];
}

/* Asks which displays and apps there are, and takes picture `n` with Pilot's own left out.
   ScreenCaptureKit can be late to list an app whose window has just opened, so one that is on
   the screen and not listed is asked for again, `tries` times. */
static void filter_and_capture(int64_t n, int tries) {
    [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:NO completionHandler:^(SCShareableContent *content, NSError *error) {
        [content retain];
        dispatch_async(work, ^{
            SCDisplay *display = nil;
            for (SCDisplay *d in content.displays) {
                if (!display || d.displayID == CGMainDisplayID()) display = d;
            }
            if (error || !display) {
                [content release];
                finished(n, NULL, 0, 0);
                return;
            }
            pid_t need[OURS];
            uint64_t windows;
            int need_n = ours_on_screen(need, &windows);
            NSMutableArray *mine = [NSMutableArray array];
            out_n = 0;
            for (SCRunningApplication *a in content.applications) {
                if (!is_ours(a.processID)) continue;
                [mine addObject:a];
                if (out_n < OURS) out_pids[out_n++] = a.processID;
            }
            int missing = 0;
            for (int i = 0; i < need_n; i++) missing += !among(need[i], out_pids, out_n);
            if (missing && tries > 0) {
                [content release];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), work, ^{
                    filter_and_capture(n, tries - 1);
                });
                return;
            }
            unlisted = missing ? windows : 0;
            [filter release];
            filter = [[SCContentFilter alloc] initWithDisplay:display excludingApplications:mine exceptingWindows:@[]];
            filter_display = display.displayID;
            filter_bounds = CGDisplayBounds(filter_display);
            [content release];
            capture(n);
        });
    }];
}

/* Starts taking a picture. With the lock held. */
static void begin(void) {
    int64_t n = ++numbered;
    taking = n;
    taking_at = now_ms();
    dispatch_async(work, ^{
        /* The filter used last still serves while the display is the same and leaves out every
           process of Pilot's that has a window now; a window that such a process opens later is
           left out by itself. */
        pid_t need[OURS];
        uint64_t windows;
        int need_n = ours_on_screen(need, &windows), all = 1;
        for (int i = 0; i < need_n; i++) all &= among(need[i], out_pids, out_n);
        int same = filter && filter_display == CGMainDisplayID() && CGRectEqualToRect(filter_bounds, CGDisplayBounds(filter_display));
        if (same && (all || (unlisted && windows == unlisted))) capture(n);
        else filter_and_capture(n, 3);
    });
}

/* From now on pictures can be taken, `width` pixels wide at most: 1, or 0 when Pilot may not
   record the screen (it isn't asked). */
int32_t ps_stream_start(int32_t width) {
    if (on) return 1;
    if (!CGPreflightScreenCaptureAccess()) return 0;
    pthread_mutex_lock(&lock);
    if (!work) work = dispatch_queue_create("pilot.pictures", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    most_wide = width;
    on = 1;
    pthread_mutex_unlock(&lock);
    return 1;
}

/* No more pictures, and the ones there are go. */
void ps_stream_stop(void) {
    pthread_mutex_lock(&lock);
    on = 0;
    free(latest);
    free(kept);
    latest = kept = NULL;
    fw = fh = kw = kh = 0;
    pthread_mutex_unlock(&lock);
}

/* Whether pictures can be taken. */
int32_t ps_stream_state(void) {
    return on;
}

/* Asks for a picture and doesn't wait for it: it is there, or on its way, when it is needed. */
void ps_stream_ready(void) {
    pthread_mutex_lock(&lock);
    if (on && (!taking || now_ms() - taking_at > LOST_MS)) begin();
    pthread_mutex_unlock(&lock);
}

/* Sees to it that the latest picture is of the screen at most `age` ms ago, waiting for one at
   most `wait` ms: 1, or 0 when there is none. */
int32_t ps_stream_take(int64_t age, int64_t wait) {
    pthread_mutex_lock(&lock);
    double start = now_ms();
    struct timespec until;
    clock_gettime(CLOCK_REALTIME, &until);
    until.tv_sec += wait / 1000;
    until.tv_nsec += (wait % 1000) * 1000000;
    if (until.tv_nsec >= 1000000000) {
        until.tv_nsec -= 1000000000;
        until.tv_sec++;
    }
    int64_t failed_before = failures;
    int ok = 0;
    while (on) {
        ok = latest && latest_at >= start - age;
        if (ok || failures != failed_before) break;
        /* One asked for earlier than that is of no use, and is not waited for. */
        if (!taking || taking_at < start - age) begin();
        if (pthread_cond_timedwait(&came, &lock, &until) != 0) {
            ok = latest && latest_at >= start - age;
            break;
        }
    }
    pthread_mutex_unlock(&lock);
    return ok;
}

/* Where the latest picture differs from the one kept by `ps_stream_mark`, in points from the
   top left of the main display, into `box` (x, y, width, height): 1, or 0 when nowhere. With
   none kept, or one of another size, all of it has changed. */
int32_t ps_stream_changed(double *box) {
    pthread_mutex_lock(&lock);
    int any = 0;
    if (latest) {
        int t[4] = {0, 0, (fw - 1) / TILE, (fh - 1) / TILE};
        any = kept && kw == fw && kh == fh ? differ(kept, latest, fw, fh, t) : 1;
        if (any) {
            double kx = dw / fw, ky = dh / fh;
            box[0] = t[0] * TILE * kx;
            box[1] = t[1] * TILE * ky;
            box[2] = (t[2] + 1 - t[0]) * TILE * kx;
            box[3] = (t[3] + 1 - t[1]) * TILE * ky;
        }
    }
    pthread_mutex_unlock(&lock);
    return any;
}

/* Keeps the latest picture: what changes is counted from it. */
void ps_stream_mark(void) {
    pthread_mutex_lock(&lock);
    if (latest) {
        if (kw != fw || kh != fh || !kept) {
            free(kept);
            kept = malloc((size_t)fw * fh * 4);
        }
        kw = kept ? fw : 0;
        kh = kept ? fh : 0;
        if (kept) memcpy(kept, latest, (size_t)fw * fh * 4);
    }
    pthread_mutex_unlock(&lock);
}

/* The part (x, y, width, height, in points) of the latest picture, at most `most` pixels wide,
   into `out` as RGBA (`cap` bytes); its size into `size` (also when it doesn't fit, so that
   asking with `cap` 0 tells how much room it needs), and the part that it really shows into
   `box`, in points: a window may go on past the display's edge, and a point in the picture is
   taken to be a place in that part. The bytes written, or 0 when there is no picture, the part is
   off the screen, or it doesn't fit.

   It is made as wide as asked, each pixel the mean of all it covers, by parts of pixels too. By
   whole numbers alone, a window 1,280 pixels wide came out 640 for the 768 asked for, and one 800
   wide 400: small icons were a few pixels, and one pixel off was three points off. */
int64_t ps_stream_picture(double x, double y, double w, double h, int32_t most, uint8_t *out, int64_t cap, int32_t *size, double *box) {
    pthread_mutex_lock(&lock);
    int64_t written = 0;
    if (latest && fw > 0 && dw > 0) {
        double kx = fw / dw, ky = fh / dh;
        int x0 = (int)(x * kx), y0 = (int)(y * ky), x1 = (int)((x + w) * kx), y1 = (int)((y + h) * ky);
        if (x0 < 0) x0 = 0;
        if (y0 < 0) y0 = 0;
        if (x1 > fw) x1 = fw;
        if (y1 > fh) y1 = fh;
        int pw = x1 - x0, ph = y1 - y0;
        if (pw > 0 && ph > 0) {
            int ow = most > 0 && pw > most ? most : pw;
            double f = (double)pw / ow;
            int oh = (int)(ph / f + 0.5);
            if (oh < 1) oh = 1;
            double g = (double)ph / oh;
            size[0] = ow;
            size[1] = oh;
            box[0] = x0 / kx;
            box[1] = y0 / ky;
            box[2] = pw / kx;
            box[3] = ph / ky;
            if ((int64_t)ow * oh * 4 <= cap) {
                for (int oy = 0; oy < oh; oy++) {
                    double top = oy * g, end = top + g;
                    int sy0 = (int)top, sy1 = (int)ceil(end);
                    if (sy1 > ph) sy1 = ph;
                    for (int ox = 0; ox < ow; ox++) {
                        double left = ox * f, right = left + f, r = 0, gr = 0, b = 0, all = 0;
                        int sx0 = (int)left, sx1 = (int)ceil(right);
                        if (sx1 > pw) sx1 = pw;
                        for (int sy = sy0; sy < sy1; sy++) {
                            double down = fmin(sy + 1, end) - fmax(sy, top);
                            const uint8_t *p = latest + ((size_t)(y0 + sy) * fw + x0 + sx0) * 4;
                            for (int sx = sx0; sx < sx1; sx++, p += 4) {
                                double part = down * (fmin(sx + 1, right) - fmax(sx, left));
                                b += p[0] * part;
                                gr += p[1] * part;
                                r += p[2] * part;
                                all += part;
                            }
                        }
                        uint8_t *o = out + ((size_t)oy * ow + ox) * 4;
                        if (all <= 0) all = 1;
                        o[0] = (uint8_t)(r / all + 0.5);
                        o[1] = (uint8_t)(gr / all + 0.5);
                        o[2] = (uint8_t)(b / all + 0.5);
                        o[3] = 255;
                    }
                }
                written = (int64_t)ow * oh * 4;
            }
        }
    }
    pthread_mutex_unlock(&lock);
    return written;
}

/* One part of the screen as sharp as the display draws it, for finding what is in it and for a
   close look; taken when it is asked for, given out once (`ps_sharp_copy`), and not kept. */
static uint8_t *sharp;
static int sharp_w, sharp_h;

/* How many pixels the main display has for a point. */
static double pixels_a_point(void) {
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(CGMainDisplayID());
    double k = 2;
    if (mode) {
        if (CGDisplayModeGetWidth(mode) > 0) k = (double)CGDisplayModeGetPixelWidth(mode) / CGDisplayModeGetWidth(mode);
        CGDisplayModeRelease(mode);
    }
    return k < 1 ? 1 : k > 3 ? 3 : k;
}

/* Takes it: the part (x, y, w, h) in points, Pilot's own windows left out, waiting at most `wait`
   ms. Its size in pixels into `size` and the part it shows into `box`, in points: 1, or 0 when it
   didn't come. It uses the filter the last picture was taken with, so there has to have been one
   (`ps_stream_take`). */
int32_t ps_sharp_take(double x, double y, double w, double h, int64_t wait, int32_t *size, double *box) {
    if (!on || !work) return 0;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block uint8_t *got = NULL;
    __block int gw = 0, gh = 0;
    __block double gx = 0, gy = 0, gpw = 0, gph = 0;
    /* Whether whoever asked has given up: what comes after that is let go. */
    __block int left = 0;
    dispatch_async(work, ^{
        if (!filter) {
            dispatch_semaphore_signal(done);
            return;
        }
        CGRect part = CGRectIntersection(CGRectMake(x, y, w, h), CGRectMake(0, 0, filter_bounds.size.width, filter_bounds.size.height));
        if (CGRectIsNull(part) || part.size.width < 1 || part.size.height < 1) {
            dispatch_semaphore_signal(done);
            return;
        }
        part = CGRectIntegral(part);
        double k = pixels_a_point();
        SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
        config.sourceRect = part;
        config.width = (size_t)(part.size.width * k);
        config.height = (size_t)(part.size.height * k);
        config.showsCursor = NO;
        config.pixelFormat = kCVPixelFormatType_32BGRA;
        [SCScreenshotManager captureSampleBufferWithFilter:filter configuration:config completionHandler:^(CMSampleBufferRef buffer, NSError *error) {
            CVPixelBufferRef px = !error && buffer ? CMSampleBufferGetImageBuffer(buffer) : NULL;
            uint8_t *rgba = NULL;
            int pw = 0, ph = 0;
            if (px) {
                CVPixelBufferLockBaseAddress(px, kCVPixelBufferLock_ReadOnly);
                const uint8_t *base = CVPixelBufferGetBaseAddress(px);
                size_t row = CVPixelBufferGetBytesPerRow(px);
                pw = (int)CVPixelBufferGetWidth(px);
                ph = (int)CVPixelBufferGetHeight(px);
                if (base && pw > 0 && ph > 0) rgba = malloc((size_t)pw * ph * 4);
                for (int j = 0; rgba && j < ph; j++) {
                    const uint8_t *p = base + (size_t)j * row;
                    uint8_t *o = rgba + (size_t)j * pw * 4;
                    for (int i = 0; i < pw; i++, p += 4, o += 4) {
                        o[0] = p[2];
                        o[1] = p[1];
                        o[2] = p[0];
                        o[3] = 255;
                    }
                }
                CVPixelBufferUnlockBaseAddress(px, kCVPixelBufferLock_ReadOnly);
            }
            pthread_mutex_lock(&lock);
            if (left) {
                free(rgba);
            } else {
                got = rgba;
                gw = pw;
                gh = ph;
                gx = part.origin.x;
                gy = part.origin.y;
                gpw = part.size.width;
                gph = part.size.height;
            }
            pthread_mutex_unlock(&lock);
            dispatch_semaphore_signal(done);
        }];
        [config release];
    });
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, wait * NSEC_PER_MSEC));
    pthread_mutex_lock(&lock);
    left = 1;
    free(sharp);
    sharp = got;
    got = NULL;
    sharp_w = sharp ? gw : 0;
    sharp_h = sharp ? gh : 0;
    size[0] = sharp_w;
    size[1] = sharp_h;
    box[0] = gx;
    box[1] = gy;
    box[2] = gpw;
    box[3] = gph;
    int32_t ok = sharp != NULL;
    pthread_mutex_unlock(&lock);
    dispatch_release(done);
    return ok;
}

/* The bytes of the part taken last, into `out`, and lets it go: how many, or 0. */
int64_t ps_sharp_copy(uint8_t *out, int64_t cap) {
    pthread_mutex_lock(&lock);
    int64_t n = (int64_t)sharp_w * sharp_h * 4;
    if (!sharp || n > cap) n = 0;
    if (n > 0) memcpy(out, sharp, (size_t)n);
    free(sharp);
    sharp = NULL;
    sharp_w = sharp_h = 0;
    pthread_mutex_unlock(&lock);
    return n;
}

/* The latest picture's size in pixels and how many were taken, into `out`; how long one takes
   on average, in microseconds: for the log and `--picture-check`. */
int64_t ps_stream_stats(int32_t *out) {
    pthread_mutex_lock(&lock);
    out[0] = fw;
    out[1] = fh;
    out[2] = (int32_t)taken;
    int64_t us = taken > 0 ? (int64_t)(took_ms * 1000 / taken) : 0;
    pthread_mutex_unlock(&lock);
    return us;
}
