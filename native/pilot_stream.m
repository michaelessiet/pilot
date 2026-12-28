/* Pilot's live picture of the screen, the native part: the main display streamed through
   ScreenCaptureKit, small (the system scales it), a few frames a second, and only when it
   changes, as ScreenCaptureKit sends a frame only then. Each frame is compared with the one
   before in tiles of 32 pixels, so Pilot knows where the screen changed (`ps_stream_changed`)
   and when it was last still (`ps_stream_quiet_ms`), and can take any part of the latest frame
   at once (`ps_stream_picture`) rather than ask for a screenshot. Pilot's own windows are left
   out of it.

   It never asks for the permission to record the screen: without it, `ps_stream_start` says
   no and nothing runs. Written without ARC, as the rest of the native part has no flags. */

#import <Foundation/Foundation.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#include <libproc.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define TILE 32

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static SCStream *stream;
static id sink;
static dispatch_queue_t frames_queue;
/* 0 off, 1 starting, 2 streaming. */
static volatile int state;
/* The display streamed, and which of Pilot's processes are left out of it (`which`). */
static CGDirectDisplayID streamed;
static volatile int64_t left_out;
/* The latest frame, BGRA, `fw` by `fh` pixels, of a display `dw` by `dh` points. */
static uint8_t *latest;
static int fw, fh;
static double dw, dh;
/* Frames that changed something, and when the last one came. */
static int64_t changed_frames;
static double changed_at;
/* The tiles changed since `ps_stream_mark`: the box around them; x1 < 0 for none. */
static int dx0, dy0, dx1 = -1, dy1 = -1;
/* What comparing the frames cost, in all, for the mean. */
static double compare_ms;
static int64_t compared;

static double now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000.0 + t.tv_nsec / 1e6;
}

/* Compares the frame at `base` (rows `row` bytes apart) with the latest, tile by tile, every
   other pixel of every other row, and makes it the latest. The number of tiles that changed;
   every tile on the first frame. */
static int take_frame(const uint8_t *base, size_t row, int w, int h) {
    int first = 0;
    if (w != fw || h != fh || !latest) {
        free(latest);
        latest = malloc((size_t)w * h * 4);
        if (!latest) {
            fw = fh = 0;
            return 0;
        }
        fw = w;
        fh = h;
        first = 1;
    }
    int tw = (w + TILE - 1) / TILE, th = (h + TILE - 1) / TILE;
    int count = 0;
    for (int ty = 0; ty < th; ty++) {
        for (int tx = 0; tx < tw; tx++) {
            int differs = first;
            for (int y = ty * TILE; y < (ty + 1) * TILE && y < h && !differs; y += 2) {
                const uint8_t *a = base + (size_t)y * row;
                const uint8_t *b = latest + (size_t)y * w * 4;
                for (int x = tx * TILE; x < (tx + 1) * TILE && x < w; x += 2) {
                    int d = abs(a[x * 4] - b[x * 4]) + abs(a[x * 4 + 1] - b[x * 4 + 1]) + abs(a[x * 4 + 2] - b[x * 4 + 2]);
                    if (d > 24) {
                        differs = 1;
                        break;
                    }
                }
            }
            if (differs) {
                count++;
                if (dx1 < 0) {
                    dx0 = dx1 = tx;
                    dy0 = dy1 = ty;
                } else {
                    if (tx < dx0) dx0 = tx;
                    if (tx > dx1) dx1 = tx;
                    if (ty < dy0) dy0 = ty;
                    if (ty > dy1) dy1 = ty;
                }
            }
        }
    }
    for (int y = 0; y < h; y++) memcpy(latest + (size_t)y * w * 4, base + (size_t)y * row, (size_t)w * 4);
    return count;
}

@interface PilotStreamSink : NSObject <SCStreamOutput, SCStreamDelegate>
@end

@implementation PilotStreamSink
- (void)stream:(SCStream *)s didOutputSampleBuffer:(CMSampleBufferRef)buffer ofType:(SCStreamOutputType)type {
    (void)s;
    if (type != SCStreamOutputTypeScreen || !CMSampleBufferIsValid(buffer)) return;
    /* A frame that is only "nothing changed" has no picture. */
    CFArrayRef infos = CMSampleBufferGetSampleAttachmentsArray(buffer, false);
    if (!infos || CFArrayGetCount(infos) == 0) return;
    NSDictionary *info = (NSDictionary *)CFArrayGetValueAtIndex(infos, 0);
    NSNumber *status = info[SCStreamFrameInfoStatus];
    if (!status || status.integerValue != SCFrameStatusComplete) return;
    CVPixelBufferRef px = CMSampleBufferGetImageBuffer(buffer);
    if (!px) return;
    CVPixelBufferLockBaseAddress(px, kCVPixelBufferLock_ReadOnly);
    const uint8_t *base = CVPixelBufferGetBaseAddress(px);
    double t0 = now_ms();
    pthread_mutex_lock(&lock);
    int n = base ? take_frame(base, CVPixelBufferGetBytesPerRow(px), (int)CVPixelBufferGetWidth(px), (int)CVPixelBufferGetHeight(px)) : 0;
    double t1 = now_ms();
    compare_ms += t1 - t0;
    compared++;
    if (n > 0) {
        changed_frames++;
        changed_at = t1;
    }
    pthread_mutex_unlock(&lock);
    CVPixelBufferUnlockBaseAddress(px, kCVPixelBufferLock_ReadOnly);
}

- (void)stream:(SCStream *)s didStopWithError:(NSError *)error {
    (void)s;
    (void)error;
    state = 0;
}
@end

/* Whether an app that ScreenCaptureKit lists is this one, or a process it started: the overlay,
   which draws Pilot's marks and its bar, is this program started again. It was in the model's
   pictures, with everything drawn on the screen. */
static BOOL is_ours(SCRunningApplication *a) {
    pid_t me = getpid();
    if (a.processID == me) return YES;
    struct proc_bsdinfo info;
    if (proc_pidinfo(a.processID, PROC_PIDTBSDINFO, 0, &info, sizeof info) != (int)sizeof info) return NO;
    if (info.pbi_ppid != (uint32_t)me) return NO;
    /* A program that a command started for the user isn't Pilot, though Pilot started it. */
    char its[PROC_PIDPATHINFO_MAXSIZE], mine[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(a.processID, its, sizeof its) <= 0 || proc_pidpath(me, mine, sizeof mine) <= 0) return NO;
    return !strcmp(its, mine);
}

static NSArray *our_apps(SCShareableContent *content) {
    NSMutableArray *mine = [NSMutableArray array];
    for (SCRunningApplication *a in content.applications) {
        if (is_ours(a)) [mine addObject:a];
    }
    return mine;
}

/* Processes as one number, to tell whether they are others than before; 0 for none. */
static int64_t which(NSArray *apps) {
    int64_t n = 0;
    for (SCRunningApplication *a in apps) n = n * 31 + a.processID;
    return n;
}

/* ScreenCaptureKit lists an app only once it has a window, and Pilot has none when it starts
   (its chat opens later): the stream's filter then left nothing out, and the chat window came
   into the pictures the model was given, in front of what it was asked about. So Pilot is
   looked for again after `wait` ms, then every two seconds for `tries` times, and left out once
   other processes of it are there than `had`. */
static void leave_out_pilot(CGDirectDisplayID display_id, int64_t had, int64_t wait, int tries) {
    if (tries <= 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, wait * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        if (!stream) return;
        [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:NO completionHandler:^(SCShareableContent *content, NSError *error) {
            SCStream *s = stream;
            if (!s) return;
            NSArray *mine = our_apps(content);
            SCDisplay *display = nil;
            for (SCDisplay *d in content.displays) {
                if (d.displayID == display_id) display = d;
            }
            if (error || !display || which(mine) == had) {
                leave_out_pilot(display_id, had, 2000, tries - 1);
                return;
            }
            left_out = which(mine);
            SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingApplications:mine exceptingWindows:@[]];
            [s updateContentFilter:filter completionHandler:^(NSError *e) {
                (void)e;
            }];
            [filter release];
        }];
    });
}

/* An overlay's process has started: it is left out too, once it has a window. */
void ps_stream_leave_out(void) {
    if (state == 2 && stream) leave_out_pilot(streamed, left_out, 300, 4);
}

/* Starts streaming the main display, `width` pixels wide at most `fps` frames a second: 1 when
   it is starting or running, 0 when Pilot may not record the screen (it isn't asked). */
int32_t ps_stream_start(int32_t width, int32_t fps) {
    if (state != 0) return 1;
    if (!CGPreflightScreenCaptureAccess()) return 0;
    state = 1;
    [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:NO completionHandler:^(SCShareableContent *content, NSError *error) {
        if (error || !content) {
            state = 0;
            return;
        }
        SCDisplay *display = nil;
        for (SCDisplay *d in content.displays) {
            if (!display || d.displayID == CGMainDisplayID()) display = d;
        }
        if (!display) {
            state = 0;
            return;
        }
        /* Pilot's own windows (the chat, its orb, its marks) are left out: they change as it
           works, and what is behind them is what the user means. */
        NSArray *mine = our_apps(content);
        left_out = which(mine);
        streamed = display.displayID;
        SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingApplications:mine exceptingWindows:@[]];
        SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
        int w = width < display.width ? width : (int)display.width;
        config.width = w;
        config.height = (size_t)((double)w * display.height / display.width);
        config.minimumFrameInterval = CMTimeMake(1, fps > 0 ? fps : 5);
        config.queueDepth = 3;
        config.showsCursor = NO;
        config.pixelFormat = kCVPixelFormatType_32BGRA;
        pthread_mutex_lock(&lock);
        dw = display.width;
        dh = display.height;
        pthread_mutex_unlock(&lock);
        if (!sink) sink = [[PilotStreamSink alloc] init];
        if (!frames_queue) frames_queue = dispatch_queue_create("pilot.stream", DISPATCH_QUEUE_SERIAL);
        stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:sink];
        [filter release];
        [config release];
        NSError *added = nil;
        if (![stream addStreamOutput:sink type:SCStreamOutputTypeScreen sampleHandlerQueue:frames_queue error:&added]) {
            [stream release];
            stream = nil;
            state = 0;
            return;
        }
        [stream startCaptureWithCompletionHandler:^(NSError *failed) {
            state = failed ? 0 : 2;
        }];
        if (mine.count == 0) leave_out_pilot(display.displayID, 0, 2000, 120);
    }];
    return 1;
}

/* Stops streaming, and lets the frame go. */
void ps_stream_stop(void) {
    SCStream *s = stream;
    stream = nil;
    state = 0;
    if (s) {
        [s stopCaptureWithCompletionHandler:^(NSError *e) {
            (void)e;
            [s release];
        }];
    }
    pthread_mutex_lock(&lock);
    free(latest);
    latest = NULL;
    fw = fh = 0;
    dx1 = dy1 = -1;
    pthread_mutex_unlock(&lock);
}

/* 2 when frames are coming, 1 while it starts, 0 when it isn't running. */
int32_t ps_stream_state(void) {
    return state;
}

/* How many frames have changed something since it started. */
int64_t ps_stream_changes(void) {
    return changed_frames;
}

/* How long ago the screen last changed, in ms; -1 before the first frame. */
int64_t ps_stream_quiet_ms(void) {
    pthread_mutex_lock(&lock);
    double at = changed_at;
    pthread_mutex_unlock(&lock);
    return at > 0 ? (int64_t)(now_ms() - at) : -1;
}

/* Where the screen changed since the last `ps_stream_mark`, in points from the top left of the
   main display, into `box` (x, y, width, height): 1, or 0 when nothing did. */
int32_t ps_stream_changed(double *box) {
    pthread_mutex_lock(&lock);
    int any = dx1 >= 0 && fw > 0;
    if (any) {
        double kx = dw / fw, ky = dh / fh;
        box[0] = dx0 * TILE * kx;
        box[1] = dy0 * TILE * ky;
        box[2] = (dx1 + 1 - dx0) * TILE * kx;
        box[3] = (dy1 + 1 - dy0) * TILE * ky;
    }
    pthread_mutex_unlock(&lock);
    return any;
}

/* Forgets where the screen changed: what changes next is counted from here. */
void ps_stream_mark(void) {
    pthread_mutex_lock(&lock);
    dx1 = dy1 = -1;
    pthread_mutex_unlock(&lock);
}

/* The part (x, y, width, height, in points) of the latest frame, at most `most` pixels wide,
   into `out` as RGBA (`cap` bytes); its size into `size` (also when it doesn't fit, so that
   asking with `cap` 0 tells how much room it needs). The bytes written, or 0 when there is no
   frame, the part is off the screen, or it doesn't fit. */
int64_t ps_stream_picture(double x, double y, double w, double h, int32_t most, uint8_t *out, int64_t cap, int32_t *size) {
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
            /* Every `f` pixels by `f` become one, their mean. */
            int f = most > 0 ? (pw + most - 1) / most : 1;
            if (f < 1) f = 1;
            int ow = pw / f, oh = ph / f;
            size[0] = ow;
            size[1] = oh;
            if (ow > 0 && oh > 0 && (int64_t)ow * oh * 4 <= cap) {
                for (int oy = 0; oy < oh; oy++) {
                    for (int ox = 0; ox < ow; ox++) {
                        int r = 0, g = 0, b = 0;
                        for (int dy = 0; dy < f; dy++) {
                            const uint8_t *p = latest + ((size_t)(y0 + oy * f + dy) * fw + x0 + ox * f) * 4;
                            for (int dx = 0; dx < f; dx++, p += 4) {
                                b += p[0];
                                g += p[1];
                                r += p[2];
                            }
                        }
                        uint8_t *o = out + ((size_t)oy * ow + ox) * 4;
                        o[0] = (uint8_t)(r / (f * f));
                        o[1] = (uint8_t)(g / (f * f));
                        o[2] = (uint8_t)(b / (f * f));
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

/* The latest frame's size in pixels, and what comparing a frame costs on average, in
   microseconds: for the log. */
int64_t ps_stream_stats(int32_t *size) {
    pthread_mutex_lock(&lock);
    size[0] = fw;
    size[1] = fh;
    int64_t us = compared > 0 ? (int64_t)(compare_ms * 1000 / compared) : 0;
    pthread_mutex_unlock(&lock);
    return us;
}
