/* The Mac's screen, decoded by the phone: H.264 in, as Pilot's encoder gives it (native/pilot_view.m on
   the Mac), and out a picture in memory that the GPU draws from as it is (an IOSurface), with nothing
   copied. app/decode.ios.uni is the only caller, from one thread. Written without ARC. */

#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#import <VideoToolbox/VideoToolbox.h>
#include <stdint.h>

/* The pictures given out last are kept, so that none is written over while the window may still draw it:
   the display shows a picture at most two or three refreshes after it was given. */
#define KEPT 6

static CMVideoFormatDescriptionRef format;
static VTDecompressionSessionRef session;
static CVPixelBufferRef kept[KEPT];
static int at;
/* What the decoder gave for the piece it was just handed. */
static CVPixelBufferRef newest;
static OSStatus went;

static void decoded(void *me, void *frame, OSStatus status, VTDecodeInfoFlags flags, CVImageBufferRef image, CMTime shown, CMTime lasts) {
    (void)me, (void)frame, (void)flags, (void)shown, (void)lasts;
    went = status;
    if (status == noErr && image) newest = CVPixelBufferRetain(image);
}

static void let_go(void) {
    if (session) {
        VTDecompressionSessionInvalidate(session);
        CFRelease(session);
        session = NULL;
    }
}

void ph_video_close(void) {
    let_go();
    if (format) CFRelease(format);
    format = NULL;
    for (int i = 0; i < KEPT; i++) {
        if (kept[i]) CVPixelBufferRelease(kept[i]);
        kept[i] = NULL;
    }
}

/* The two parameter sets in an `avcC` record, and how many bytes say how long a unit is. */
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

/* Takes how to read what follows. A session goes on when that is the same as before. The pictures' size is in it:
   only an Android phone's decoder is told of it apart. */
int32_t ph_video_setup(const uint8_t *b, int64_t n, int32_t w, int32_t h) {
    (void)w, (void)h;
    @autoreleasepool {
        const uint8_t *set[2];
        size_t len[2];
        int size = 4;
        if (!sets_of(b, n, set, len, &size)) return 0;
        CMVideoFormatDescriptionRef made = NULL;
        if (CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, 2, set, len, size, &made) != noErr) return 0;
        if (session && format && CMFormatDescriptionEqual(made, format)) {
            CFRelease(made);
            return 1;
        }
        let_go();
        if (format) CFRelease(format);
        format = made;
        NSDictionary *pictures = @{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferIOSurfacePropertiesKey: @{},
            (id)kCVPixelBufferMetalCompatibilityKey: @YES,
        };
        VTDecompressionOutputCallbackRecord back = {decoded, NULL};
        if (VTDecompressionSessionCreate(NULL, format, NULL, (CFDictionaryRef)pictures, &back, &session) != noErr) {
            session = NULL;
            return 0;
        }
        VTSessionSetProperty(session, kVTDecompressionPropertyKey_RealTime, kCFBooleanTrue);
        return 1;
    }
}

/* Decodes one picture, which is there when this returns: its IOSurface, NULL when it gave none, or -1 when
   the decoder is gone, as when the app was away. */
int64_t ph_video_decode(const uint8_t *b, int64_t n) {
    if (!session) return -1;
    int64_t out = 0;
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef sample = NULL;
    size_t size = (size_t)n;
    /* Not copied: the decoder is done with it before this returns. */
    if (CMBlockBufferCreateWithMemoryBlock(NULL, (void *)b, size, kCFAllocatorNull, NULL, 0, size, 0, &block) == noErr &&
        CMSampleBufferCreateReady(NULL, block, format, 1, 0, NULL, 1, &size, &sample) == noErr) {
        newest = NULL;
        went = noErr;
        OSStatus s = VTDecompressionSessionDecodeFrame(session, sample, kVTDecodeFrame_1xRealTimePlayback, NULL, NULL);
        if (s != noErr || went != noErr) {
            out = -1;
            if (newest) CVPixelBufferRelease(newest);
            let_go();
        } else if (newest) {
            if (kept[at]) CVPixelBufferRelease(kept[at]);
            kept[at] = newest;
            at = (at + 1) % KEPT;
            out = (int64_t)(intptr_t)CVPixelBufferGetIOSurface(newest);
        }
    }
    if (sample) CFRelease(sample);
    if (block) CFRelease(block);
    return out;
}
