/* The phone's camera, for the code on the Mac's screen: what it sees, as a picture the GPU draws from, and
   the text of a QR code once there is one in it. app/camera.ios.uni is the only caller, on the main thread.
   It runs only while the page that shows it is up, and nothing of it is kept. Written without ARC. */

#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#include <pthread.h>
#include <stdint.h>
#include <string.h>

/* 0 off, 1 asking or starting, 2 seeing, 3 not allowed, 4 no camera. */
static int state;
static int64_t run, seen;
static AVCaptureSession *session;
static id sink;
static dispatch_queue_t work;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static CVPixelBufferRef kept[4];
static int at;
static char text[2048];

@interface PilotPhoneEye : NSObject <AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureMetadataOutputObjectsDelegate>
@end

@implementation PilotPhoneEye
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)buffer fromConnection:(AVCaptureConnection *)connection {
    (void)output, (void)connection;
    CVPixelBufferRef px = CMSampleBufferGetImageBuffer(buffer);
    if (!px) return;
    pthread_mutex_lock(&lock);
    if (state == 1 || state == 2) {
        state = 2;
        if (kept[at]) CVPixelBufferRelease(kept[at]);
        kept[at] = CVPixelBufferRetain(px);
        at = (at + 1) % 4;
        seen++;
    }
    pthread_mutex_unlock(&lock);
}

- (void)captureOutput:(AVCaptureOutput *)output didOutputMetadataObjects:(NSArray<AVMetadataObject *> *)objects fromConnection:(AVCaptureConnection *)connection {
    (void)output, (void)connection;
    for (AVMetadataObject *o in objects) {
        if (![o isKindOfClass:AVMetadataMachineReadableCodeObject.class]) continue;
        NSString *s = ((AVMetadataMachineReadableCodeObject *)o).stringValue;
        if (!s) continue;
        pthread_mutex_lock(&lock);
        strlcpy(text, s.UTF8String ?: "", sizeof text);
        pthread_mutex_unlock(&lock);
    }
}
@end

static void set_state(int64_t mine, int to) {
    pthread_mutex_lock(&lock);
    if (mine == run && state != 0) state = to;
    pthread_mutex_unlock(&lock);
}

/* On `work`: starting a camera takes a moment. */
static void begin(int64_t mine) {
    if (mine != run) return;
    AVCaptureDevice *eye = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    AVCaptureDeviceInput *in = eye ? [AVCaptureDeviceInput deviceInputWithDevice:eye error:NULL] : nil;
    AVCaptureSession *s = [[[AVCaptureSession alloc] init] autorelease];
    if (!in || ![s canAddInput:in]) {
        set_state(mine, 4);
        return;
    }
    if (!sink) sink = [[PilotPhoneEye alloc] init];
    [s beginConfiguration];
    if ([s canSetSessionPreset:AVCaptureSessionPreset1280x720]) s.sessionPreset = AVCaptureSessionPreset1280x720;
    [s addInput:in];
    AVCaptureVideoDataOutput *pictures = [[[AVCaptureVideoDataOutput alloc] init] autorelease];
    pictures.videoSettings = @{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA), (id)kCVPixelBufferMetalCompatibilityKey: @YES, (id)kCVPixelBufferIOSurfacePropertiesKey: @{}};
    pictures.alwaysDiscardsLateVideoFrames = YES;
    [pictures setSampleBufferDelegate:sink queue:work];
    if ([s canAddOutput:pictures]) [s addOutput:pictures];
    AVCaptureMetadataOutput *codes = [[[AVCaptureMetadataOutput alloc] init] autorelease];
    if ([s canAddOutput:codes]) {
        [s addOutput:codes];
        [codes setMetadataObjectsDelegate:sink queue:work];
        if ([codes.availableMetadataObjectTypes containsObject:AVMetadataObjectTypeQRCode]) codes.metadataObjectTypes = @[AVMetadataObjectTypeQRCode];
    }
    AVCaptureConnection *c = [pictures connectionWithMediaType:AVMediaTypeVideo];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (c.isVideoOrientationSupported) c.videoOrientation = AVCaptureVideoOrientationPortrait;
#pragma clang diagnostic pop
    [s commitConfiguration];
    [session release];
    session = [s retain];
    [s startRunning];
}

void ph_camera_open(void) {
    if (!work) work = dispatch_queue_create("pilot.phone.camera", DISPATCH_QUEUE_SERIAL);
    pthread_mutex_lock(&lock);
    run++;
    state = 1;
    text[0] = 0;
    int64_t mine = run;
    pthread_mutex_unlock(&lock);
    AVAuthorizationStatus may = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (may == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL yes) {
            if (!yes) set_state(mine, 3);
            else dispatch_async(work, ^{ begin(mine); });
        }];
    } else if (may != AVAuthorizationStatusAuthorized) set_state(mine, 3);
    else dispatch_async(work, ^{ begin(mine); });
}

void ph_camera_close(void) {
    pthread_mutex_lock(&lock);
    run++;
    state = 0;
    text[0] = 0;
    pthread_mutex_unlock(&lock);
    if (!work) return;
    dispatch_async(work, ^{
        [session stopRunning];
        [session release];
        session = nil;
        pthread_mutex_lock(&lock);
        /* Opened again meanwhile: the pictures are the new one's. */
        if (state == 0) for (int i = 0; i < 4; i++) {
            if (kept[i]) CVPixelBufferRelease(kept[i]);
            kept[i] = NULL;
        }
        pthread_mutex_unlock(&lock);
    });
}

/* How it goes, the newest picture and its number, and the code's text when there is one, which is given
   once. */
int32_t ph_camera_look(int64_t *surface, int64_t *n, char *out, int64_t cap) {
    pthread_mutex_lock(&lock);
    int s = state;
    CVPixelBufferRef px = kept[(at + 3) % 4];
    *surface = s == 2 && px ? (int64_t)(intptr_t)CVPixelBufferGetIOSurface(px) : 0;
    *n = seen;
    strlcpy(out, text, (size_t)cap);
    text[0] = 0;
    pthread_mutex_unlock(&lock);
    return s;
}
