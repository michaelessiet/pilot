/* The Mac's screen as live video, for a phone that watches Pilot work: the main display
   through ScreenCaptureKit, up to 60 frames a second and only when something changes, encoded
   as H.264 by the Mac's own encoder. pilot/view.uni is the only caller, and hands the pieces
   on, sealed. It runs only while someone watches, and only where Pilot may already record the
   screen: it never asks. macOS shows its own sign in the menu bar meanwhile.

   Apart from the small stream the model looks at (pilot_stream.m): this one shows Pilot's own
   windows and the pointer too. Written without ARC, as the rest of the native part has no
   flags. */

#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <VideoToolbox/VideoToolbox.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

/* A piece: 2 says how to read what follows (the decoder's `avcC`), 1 is a whole picture, 0 what
   changed since the one before. */
typedef struct piece {
    struct piece *next;
    int64_t kind, at_ms, n;
    uint8_t data[];
} piece;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static piece *first, *last;
static int64_t waiting;
/* 0 off, 1 starting, 2 streaming. `run` counts the starts, so that what an earlier one still
   does is told apart. */
static int state;
static int64_t run;
static int vw, vh, rate_kbps;
static bool want_key;

static SCStream *stream;
static id sink;
/* Everything of the encoder's happens on this queue. */
static dispatch_queue_t work;
static VTCompressionSessionRef encoder;
static CVPixelBufferRef newest;
static int64_t newest_n;

static int64_t wall_ms(void) {
    struct timeval t;
    gettimeofday(&t, NULL);
    return (int64_t)t.tv_sec * 1000 + t.tv_usec / 1000;
}

static void clear_pieces(void) {
    while (first) {
        piece *p = first;
        first = p->next;
        free(p);
    }
    last = NULL;
    waiting = 0;
}

static void put(int64_t kind, int64_t at_ms, const uint8_t *data, CMBlockBufferRef block, size_t n) {
    piece *p = malloc(sizeof(piece) + n);
    if (!p) return;
    p->next = NULL;
    p->kind = kind;
    p->at_ms = at_ms;
    p->n = (int64_t)n;
    if (data) memcpy(p->data, data, n);
    else if (CMBlockBufferCopyDataBytes(block, 0, n, p->data) != kCMBlockBufferNoErr) {
        free(p);
        return;
    }
    pthread_mutex_lock(&lock);
    if (waiting > 240) {
        /* Nobody takes them: start again from a whole picture when someone does. */
        clear_pieces();
        want_key = true;
    }
    if (last) last->next = p;
    else first = p;
    last = p;
    waiting++;
    pthread_mutex_unlock(&lock);
}

/* What a decoder has to know: the `avcC` record, from the format's own copy of it, or made from
   the parameter sets. */
static void put_setup(CMFormatDescriptionRef format, int64_t at_ms) {
    CFDictionaryRef atoms = CMFormatDescriptionGetExtension(format, kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms);
    CFDataRef made = atoms ? CFDictionaryGetValue(atoms, CFSTR("avcC")) : NULL;
    if (made && CFGetTypeID(made) == CFDataGetTypeID()) {
        put(2, at_ms, CFDataGetBytePtr(made), NULL, (size_t)CFDataGetLength(made));
        return;
    }
    const uint8_t *sps, *pps;
    size_t sn, pn;
    if (CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, 0, &sps, &sn, NULL, NULL) || CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, 1, &pps, &pn, NULL, NULL)) return;
    if (sn < 4 || sn > 1000 || pn > 1000) return;
    uint8_t b[2048];
    size_t k = 0;
    b[k++] = 1;
    b[k++] = sps[1];
    b[k++] = sps[2];
    b[k++] = sps[3];
    b[k++] = 0xff;
    b[k++] = 0xe1;
    b[k++] = (uint8_t)(sn >> 8);
    b[k++] = (uint8_t)sn;
    memcpy(b + k, sps, sn);
    k += sn;
    b[k++] = 1;
    b[k++] = (uint8_t)(pn >> 8);
    b[k++] = (uint8_t)pn;
    memcpy(b + k, pps, pn);
    k += pn;
    put(2, at_ms, b, NULL, k);
}

static void encoded(void *me, void *frame, OSStatus status, VTEncodeInfoFlags flags, CMSampleBufferRef sample) {
    (void)me;
    (void)flags;
    if (status != noErr || !sample || !CMSampleBufferDataIsReady(sample)) return;
    CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample);
    size_t n = block ? CMBlockBufferGetDataLength(block) : 0;
    if (n == 0) return;
    int64_t at_ms = (int64_t)(intptr_t)frame;
    bool whole = true;
    CFArrayRef infos = CMSampleBufferGetSampleAttachmentsArray(sample, false);
    if (infos && CFArrayGetCount(infos) > 0) {
        CFBooleanRef depends = CFDictionaryGetValue(CFArrayGetValueAtIndex(infos, 0), kCMSampleAttachmentKey_NotSync);
        whole = !(depends && CFBooleanGetValue(depends));
    }
    if (whole) put_setup(CMSampleBufferGetFormatDescription(sample), at_ms);
    put(whole ? 1 : 0, at_ms, NULL, block, n);
}

static void set_number(CFStringRef key, double value) {
    VTSessionSetProperty(encoder, key, (CFTypeRef)[NSNumber numberWithDouble:value]);
}

static void set_rate(int kbps) {
    if (!encoder) return;
    set_number(kVTCompressionPropertyKey_AverageBitRate, kbps * 1000.0);
    /* A moment of much movement may take twice that, and no more. */
    NSArray *most = @[@(kbps * 1000.0 / 8 * 2), @1];
    VTSessionSetProperty(encoder, kVTCompressionPropertyKey_DataRateLimits, (CFTypeRef)most);
}

/* Encodes a frame, on `work`. */
static void encode(CVPixelBufferRef px, bool whole) {
    if (!encoder || !px) return;
    static int64_t then;
    NSDictionary *how = whole ? @{(id)kVTEncodeFrameOptionKey_ForceKeyFrame: @YES} : nil;
    int64_t at_ms = wall_ms();
    then = at_ms > then ? at_ms : then + 1;
    VTCompressionSessionEncodeFrame(encoder, px, CMTimeMake(then, 1000), kCMTimeInvalid, (CFDictionaryRef)how, (void *)(intptr_t)at_ms, NULL);
}

/* A screen that stands still sends no more frames, and the last of a movement was squeezed: it
   is encoded again a moment later, twice, which sharpens it. */
static void sharpen(int64_t n, int64_t mine, int left) {
    if (left == 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (left == 2 ? 120 : 400) * NSEC_PER_MSEC), work, ^{
        if (mine != run || n != newest_n) return;
        encode(newest, false);
        sharpen(n, mine, left - 1);
    });
}

@interface PilotViewSink : NSObject <SCStreamOutput, SCStreamDelegate>
@end

@implementation PilotViewSink
- (void)stream:(SCStream *)s didOutputSampleBuffer:(CMSampleBufferRef)buffer ofType:(SCStreamOutputType)type {
    if (s != stream || type != SCStreamOutputTypeScreen || !CMSampleBufferIsValid(buffer)) return;
    CFArrayRef infos = CMSampleBufferGetSampleAttachmentsArray(buffer, false);
    if (!infos || CFArrayGetCount(infos) == 0) return;
    NSNumber *status = ((NSDictionary *)CFArrayGetValueAtIndex(infos, 0))[SCStreamFrameInfoStatus];
    if (!status || status.integerValue != SCFrameStatusComplete) return;
    CVPixelBufferRef px = CMSampleBufferGetImageBuffer(buffer);
    if (!px) return;
    CVPixelBufferRetain(px);
    if (newest) CVPixelBufferRelease(newest);
    newest = px;
    newest_n++;
    pthread_mutex_lock(&lock);
    bool whole = want_key;
    want_key = false;
    int64_t mine = run;
    pthread_mutex_unlock(&lock);
    encode(px, whole);
    sharpen(newest_n, mine, 2);
}

- (void)stream:(SCStream *)s didStopWithError:(NSError *)error {
    (void)error;
    if (s != stream) return;
    pthread_mutex_lock(&lock);
    state = 0;
    pthread_mutex_unlock(&lock);
}
@end

static void failed(int64_t mine) {
    pthread_mutex_lock(&lock);
    if (mine == run) state = 0;
    pthread_mutex_unlock(&lock);
}

static bool make_encoder(int w, int h) {
    if (VTCompressionSessionCreate(NULL, w, h, kCMVideoCodecType_H264, NULL, NULL, NULL, encoded, NULL, &encoder) != noErr) {
        encoder = NULL;
        return false;
    }
    VTSessionSetProperty(encoder, kVTCompressionPropertyKey_RealTime, kCFBooleanTrue);
    VTSessionSetProperty(encoder, kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse);
    VTSessionSetProperty(encoder, kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_High_AutoLevel);
    set_number(kVTCompressionPropertyKey_ExpectedFrameRate, 60);
    set_number(kVTCompressionPropertyKey_MaxKeyFrameInterval, 36000);
    set_rate(rate_kbps);
    VTCompressionSessionPrepareToEncodeFrames(encoder);
    return true;
}

/* Starts, with the longer side at most `side` pixels: 1 when it is starting or running, 0 when
   Pilot may not record the screen. */
int32_t pw_start(int32_t side, int32_t fps, int32_t kbps) {
    if (!CGPreflightScreenCaptureAccess()) return 0;
    pthread_mutex_lock(&lock);
    if (state != 0) {
        pthread_mutex_unlock(&lock);
        return 1;
    }
    state = 1;
    int64_t mine = ++run;
    rate_kbps = kbps;
    want_key = true;
    clear_pieces();
    if (!work) work = dispatch_queue_create("pilot.view", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    pthread_mutex_unlock(&lock);
    [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:NO completionHandler:^(SCShareableContent *content, NSError *error) {
        SCDisplay *display = nil;
        for (SCDisplay *d in content.displays) {
            if (!display || d.displayID == CGMainDisplayID()) display = d;
        }
        if (error || !display) {
            failed(mine);
            return;
        }
        [display retain];
        dispatch_async(work, ^{
            if (mine != run) {
                [display release];
                return;
            }
            CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display.displayID);
            double pw = mode ? (double)CGDisplayModeGetPixelWidth(mode) : display.width;
            double ph = mode ? (double)CGDisplayModeGetPixelHeight(mode) : display.height;
            if (mode) CGDisplayModeRelease(mode);
            double longer = pw > ph ? pw : ph, k = longer > side ? side / longer : 1;
            /* Even, as the encoder wants. */
            int w = (int)(pw * k / 2) * 2, h = (int)(ph * k / 2) * 2;
            if (!make_encoder(w, h)) {
                [display release];
                failed(mine);
                return;
            }
            SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];
            SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
            config.width = w;
            config.height = h;
            config.minimumFrameInterval = CMTimeMake(1, fps);
            config.queueDepth = 5;
            config.showsCursor = YES;
            config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange;
            if (!sink) sink = [[PilotViewSink alloc] init];
            SCStream *s = [[SCStream alloc] initWithFilter:filter configuration:config delegate:sink];
            [filter release];
            [config release];
            [display release];
            stream = s;
            pthread_mutex_lock(&lock);
            vw = w;
            vh = h;
            pthread_mutex_unlock(&lock);
            NSError *added = nil;
            if (![s addStreamOutput:sink type:SCStreamOutputTypeScreen sampleHandlerQueue:work error:&added]) {
                failed(mine);
                return;
            }
            [s startCaptureWithCompletionHandler:^(NSError *no) {
                if (no) {
                    failed(mine);
                    return;
                }
                pthread_mutex_lock(&lock);
                if (mine == run && state == 1) state = 2;
                pthread_mutex_unlock(&lock);
            }];
        });
    }];
    return 1;
}

/* Stops, and lets everything go. */
void pw_stop(void) {
    pthread_mutex_lock(&lock);
    run++;
    state = 0;
    clear_pieces();
    dispatch_queue_t q = work;
    pthread_mutex_unlock(&lock);
    if (!q) return;
    dispatch_sync(q, ^{
        SCStream *s = stream;
        stream = nil;
        if (s) {
            [s stopCaptureWithCompletionHandler:^(NSError *e) {
                (void)e;
                [s release];
            }];
        }
        if (encoder) {
            VTCompressionSessionInvalidate(encoder);
            CFRelease(encoder);
            encoder = NULL;
        }
        if (newest) CVPixelBufferRelease(newest);
        newest = NULL;
        newest_n++;
    });
    pthread_mutex_lock(&lock);
    clear_pieces();
    pthread_mutex_unlock(&lock);
}

/* The next piece into `out` (`cap` bytes): its length, 0 when there is none yet, -1 when the
   stream is over. `about` gets its kind, when it was on the screen (ms), and the picture's
   width and height. It never waits: pilot/view.uni does, in a way uni knows of. */
int64_t pw_next(uint8_t *out, int64_t cap, int64_t *about) {
    pthread_mutex_lock(&lock);
    piece *p = first;
    int64_t n = state == 0 && !p ? -1 : 0;
    if (p) {
        first = p->next;
        if (!first) last = NULL;
        waiting--;
        if (p->n <= cap) {
            memcpy(out, p->data, (size_t)p->n);
            about[0] = p->kind;
            about[1] = p->at_ms;
            about[2] = vw;
            about[3] = vh;
            n = p->n;
        }
        free(p);
    }
    pthread_mutex_unlock(&lock);
    return n;
}

/* Has a whole picture come next, for one who starts to watch now or missed some, at `kbps` from
   now on (0: as it is). A screen that stands still is sent again. */
void pw_again(int32_t whole, int32_t kbps) {
    pthread_mutex_lock(&lock);
    dispatch_queue_t q = state != 0 ? work : NULL;
    int64_t mine = run;
    if (kbps > 0) rate_kbps = kbps;
    if (whole) want_key = true;
    pthread_mutex_unlock(&lock);
    if (!q) return;
    dispatch_async(q, ^{
        if (mine != run) return;
        if (kbps > 0) set_rate(kbps);
        if (whole && newest) {
            pthread_mutex_lock(&lock);
            bool still = want_key;
            want_key = false;
            pthread_mutex_unlock(&lock);
            if (still) encode(newest, true);
        }
    });
}
