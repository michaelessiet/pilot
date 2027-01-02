/* A device in Pilot Code's window: an iPhone simulator's or an Android emulator's screen, and the
   way your clicks, scrolling and keys reach it. code/device.uni is the only caller.

   An iPhone simulator shares its screen as an IOSurface, which is drawn as it is: nothing is
   encoded, copied or filmed from Simulator.app, which needn't be open. It is reached through
   CoreSimulator and SimulatorKit, private frameworks of Apple's that come with Xcode, opened only
   when a simulator is. Touches, buttons and keys go to the service a new simulator has for them,
   or else the way Simulator.app itself sent them before. An emulator's frames and input go by way
   of code/emulator.uni, which speaks to it; here they are only drawn, and noted down.

   A device here outlives its view: agents go on with it while another page is open. It draws only
   while its view is in sight, on a queue of its own, at most one frame ahead, so that a busy window
   holds it up no more than it holds up the window. What draws is let go of with the last view.

   Written without ARC, as the rest of the native part has no flags.

   The selectors of CoreSimulator and the layout of the older touch messages are those that
   facebook/idb (https://github.com/facebook/idb) documents, and parts are adapted from it, by way
   of Vitre (https://github.com/michaelessiet/vitre):

   MIT License

   Copyright (c) Meta Platforms, Inc. and affiliates.

   Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
   associated documentation files (the "Software"), to deal in the Software without restriction,
   including without limitation the rights to use, copy, modify, merge, publish, distribute,
   sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
   furnished to do so, subject to the following conditions:

   The above copyright notice and this permission notice shall be included in all copies or
   substantial portions of the Software.

   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT
   NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
   NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
   DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT
   OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/AppKit.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <dlfcn.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <xpc/xpc.h>

/* What CoreSimulator's objects answer to. */
@interface NSObject (PilotSimulator)
+ (id)sharedServiceContextForDeveloperDir:(id)dir error:(NSError **)error;
- (id)defaultDeviceSetWithError:(NSError **)error;
- (NSArray *)availableDevices;
- (id)io;
- (unsigned long long)state;
- (mach_port_t)lookup:(NSString *)service error:(NSError **)error;
- (NSArray *)ioPorts;
- (id)descriptor;
- (id)framebufferSurface;
- (id)ioSurface;
- (void)registerScreenCallbacksWithUUID:(NSUUID *)uuid
                          callbackQueue:(dispatch_queue_t)queue
                          frameCallback:(void (^)(void))frame
                surfacesChangedCallback:(void (^)(id, id))surfaces
              propertiesChangedCallback:(void (^)(id))properties;
- (void)unregisterScreenCallbacksWithUUID:(NSUUID *)uuid;
- (void)registerCallbackWithUUID:(NSUUID *)uuid ioSurfacesChangeCallback:(void (^)(id))callback;
- (void)registerCallbackWithUUID:(NSUUID *)uuid damageRectanglesCallback:(void (^)(id))callback;
- (void)unregisterIOSurfacesChangeCallbackWithUUID:(NSUUID *)uuid;
- (void)unregisterDamageRectanglesCallbackWithUUID:(NSUUID *)uuid;
- (id)initWithDevice:(id)device error:(NSError **)error;
- (void)sendWithMessage:(void *)message
           freeWhenDone:(BOOL)free
        completionQueue:(dispatch_queue_t)queue
             completion:(void (^)(NSError *))completion;
@end

typedef void *(*touch_maker)(CGPoint *, CGPoint *, uint32_t, NSUInteger, CGSize, uint32_t);
typedef void *(*button_maker)(int, int, int);
typedef void *(*key_maker)(int, int);

enum { DOWN = 0, MOVED = 1, UP = 2 };
/* What code/emulator.uni is told of (pdv_asked). */
enum { A_TOUCH = 1, A_TEXT = 2, A_KEY = 3 };

/* Input that waits for an emulator. */
typedef struct wish {
    struct wish *next;
    int kind, phase;
    double x, y;
    char text[64];
} wish;

/* An emulator's frames go round these, so that none is written while it is drawn. */
#define ROUND 3
#define MOST_DEVICES 16

@class PDView;

@interface PDDevice : NSObject {
  @public
    pthread_mutex_t lock;
    BOOL closed, iphone;
    /* The simulator was reached, and the line to its touch screen broke since. */
    BOOL there, deaf;
    /* The screen: a simulator's own surface, or the last of an emulator's frames. */
    IOSurfaceRef surface;
    id<MTLTexture> ring[ROUND];
    BOOL busy[ROUND];
    int last;
    /* The surface as a texture, made again when it is another surface. */
    id<MTLTexture> face;
    int width, height;
    int64_t came, drawn;
    BOOL due;
    PDView *view; /* Not held: it takes itself away. */
    dispatch_queue_t draws, frames, inputs;
    /* An iPhone's. */
    id context, set, sim, io, ports, screen;
    NSUUID *mark;
    BOOL whole;
    xpc_connection_t hid;
    id old_hid;
    touch_maker make_touch;
    button_maker make_button;
    key_maker make_key;
    uint32_t edge;
    /* An emulator's. */
    wish *first, *end;
}
- (void)arrived;
- (void)touch:(double)x y:(double)y phase:(int)phase;
- (void)press:(int)which;
- (BOOL)type:(NSString *)text;
- (void)wish:(int)kind x:(double)x y:(double)y phase:(int)phase text:(NSString *)text;
@end

@interface PDView : NSView {
  @public
    PDDevice *device;
    CAMetalLayer *glass;
    /* Where the screen is in the view, and whether any of it can be seen. */
    NSRect fit;
    BOOL seen;
    BOOL touching, scrolling, moving;
    CGPoint at, to, from;
    uint64_t turn;
}
- (void)place;
- (void)look;
@end

// ---- What draws, shared by the views there are.

static pthread_mutex_t shared = PTHREAD_MUTEX_INITIALIZER;
static int painters;
static id<MTLDevice> gpu;
static id<MTLCommandQueue> queue;
static id<MTLRenderPipelineState> pipeline;

static NSString *const SHADER =
    @"#include <metal_stdlib>\nusing namespace metal;\n"
    @"struct V { float4 p [[position]]; float2 uv; };\n"
    @"vertex V pdv_v(uint i [[vertex_id]]) { float2 q = float2(i & 1, i >> 1);"
    @" return { float4(q.x * 2 - 1, 1 - q.y * 2, 0, 1), q }; }\n"
    @"fragment float4 pdv_f(V v [[stage_in]], texture2d<float> t [[texture(0)]]) {"
    @" constexpr sampler s(filter::linear); return float4(t.sample(s, v.uv).rgb, 1); }";

static BOOL painter(void) {
    pthread_mutex_lock(&shared);
    painters++;
    if (!pipeline) {
        gpu = MTLCreateSystemDefaultDevice();
        queue = [gpu newCommandQueue];
        NSError *e = nil;
        id<MTLLibrary> lib = [gpu newLibraryWithSource:SHADER options:nil error:&e];
        MTLRenderPipelineDescriptor *d = [[MTLRenderPipelineDescriptor alloc] init];
        id<MTLFunction> v = [lib newFunctionWithName:@"pdv_v"], f = [lib newFunctionWithName:@"pdv_f"];
        d.vertexFunction = v;
        d.fragmentFunction = f;
        d.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        if (v && f) pipeline = [gpu newRenderPipelineStateWithDescriptor:d error:&e];
        if (!pipeline) NSLog(@"Pilot Code can't draw a device: %@", e);
        [v release];
        [f release];
        [d release];
        [lib release];
    }
    BOOL ok = pipeline != nil;
    pthread_mutex_unlock(&shared);
    return ok;
}

static void no_painter(void) {
    pthread_mutex_lock(&shared);
    if (--painters == 0) {
        [pipeline release];
        [queue release];
        [gpu release];
        pipeline = nil;
        queue = nil;
        gpu = nil;
    }
    pthread_mutex_unlock(&shared);
}

// ---- The service a simulator has for touches, buttons and keys.

static const char *const HID = "com.apple.coredevice.feature.remote.hid.digitizer";

static void hid_send(xpc_connection_t c, const char *type, xpc_object_t payload) {
    xpc_object_t m = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_string(m, "messageType", type);
    xpc_dictionary_set_string(m, "featureIdentifier", HID);
    xpc_dictionary_set_bool(m, "isBarrier", false);
    xpc_dictionary_set_value(m, "payload", payload);
    xpc_connection_send_message(c, m);
    xpc_release(m);
    xpc_release(payload);
}

static void hid_key(xpc_connection_t c, int usage, int state) {
    xpc_object_t p = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_uint64(p, "usageCode", (uint64_t)usage);
    xpc_dictionary_set_uint64(p, "state", (uint64_t)state);
    hid_send(c, "IndigoKeyboardButtonEvent", p);
}

/* The connection to it, or NULL. `why` is set when the simulator has the service and it doesn't
   answer yet, as while it starts. The service is the simulator's own, so its port is made an
   endpoint the way Xcode does for one: an ordinary connection's messages never reach it. */
static xpc_connection_t hid_reach(id sim, dispatch_queue_t q, NSString **why) {
    void *(*endpoint)(mach_port_t, uint64_t, uint64_t) = dlsym(RTLD_DEFAULT, "xpc_endpoint_create_mach_port_4sim");
    void (*enable)(xpc_connection_t) = dlsym(RTLD_DEFAULT, "xpc_connection_enable_sim2host_4sim");
    if (!endpoint || !enable) return NULL;
    NSError *e = nil;
    mach_port_t port = [sim lookup:[NSString stringWithUTF8String:HID] error:&e];
    if (!port) return NULL;
    xpc_object_t end = (xpc_object_t)endpoint(port, 0, 0);
    if (!end) return NULL;
    xpc_connection_t c = xpc_connection_create_from_endpoint((xpc_endpoint_t)end);
    xpc_release(end);
    if (!c) return NULL;
    enable(c);
    xpc_connection_set_target_queue(c, q);
    xpc_connection_set_event_handler(c, ^(xpc_object_t event) {
      (void)event;
    });
    xpc_connection_resume(c);
    xpc_object_t p = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_uint64(p, "usageCode", 0);
    xpc_dictionary_set_uint64(p, "state", UP);
    xpc_object_t m = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_string(m, "messageType", "IndigoKeyboardButtonEvent");
    xpc_dictionary_set_string(m, "featureIdentifier", HID);
    xpc_dictionary_set_bool(m, "isBarrier", true);
    xpc_dictionary_set_value(m, "payload", p);
    xpc_release(p);
    dispatch_semaphore_t ready = dispatch_semaphore_create(0);
    __block BOOL alive = NO;
    xpc_connection_send_message_with_reply(c, m, q, ^(xpc_object_t reply) {
      alive = xpc_get_type(reply) != XPC_TYPE_ERROR;
      dispatch_semaphore_signal(ready);
    });
    xpc_release(m);
    long late = dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC));
    if (late || !alive) {
        /* The reply may still come: what it signals is then there for it, and is left. */
        xpc_connection_cancel(c);
        xpc_release(c);
        if (!late) dispatch_release(ready);
        *why = @"The simulator's touch screen doesn't answer yet. Wait until it has started, and try again.";
        return NULL;
    }
    dispatch_release(ready);
    /* It answers before it has made its keyboard and screen. */
    [NSThread sleepForTimeInterval:0.2];
    return c;
}

/* A character as the key of a US keyboard that writes it, with Shift or not; 0 for none. */
static int usage_of(unichar c, BOOL *shift) {
    *shift = NO;
    if (c >= 'a' && c <= 'z') return c - 'a' + 4;
    if (c >= 'A' && c <= 'Z') {
        *shift = YES;
        return c - 'A' + 4;
    }
    if (c >= '1' && c <= '9') return c - '1' + 30;
    switch (c) {
    case '0': return 39;
    case '\r': case '\n': case 3: return 40;
    case 27: return 41;
    case 127: case 8: return 42;
    case '\t': return 43;
    case ' ': return 44;
    case NSDeleteFunctionKey: return 76;
    case NSRightArrowFunctionKey: return 79;
    case NSLeftArrowFunctionKey: return 80;
    case NSDownArrowFunctionKey: return 81;
    case NSUpArrowFunctionKey: return 82;
    }
    static const char plain[] = "-=[]\\;'`,./", above[] = "_+{}|:\"~<>?", over[] = ")!@#$%^&*(";
    static const int codes[] = {45, 46, 47, 48, 49, 51, 52, 53, 54, 55, 56};
    if (c > 126) return 0;
    const char *p = strchr(plain, (int)c);
    if (p && *p) return codes[p - plain];
    *shift = YES;
    p = strchr(above, (int)c);
    if (p && *p) return codes[p - above];
    p = strchr(over, (int)c);
    if (p && *p) return p == over ? 39 : 29 + (int)(p - over);
    return 0;
}

// ---- A device.

@implementation PDDevice
- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&lock, NULL);
        last = -1;
        dispatch_queue_attr_t quick = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        draws = dispatch_queue_create("pilot.device.draw", quick);
        frames = dispatch_queue_create("pilot.device.frames", quick);
        inputs = dispatch_queue_create("pilot.device.input", quick);
    }
    return self;
}

/* What a try to reach a simulator came to. Only the thread that reaches it, or the last to hold this. */
- (void)forget {
    if (hid) xpc_release(hid);
    hid = NULL;
    [old_hid release];
    [screen release];
    [ports release];
    [io release];
    [sim release];
    [set release];
    [context release];
    [mark release];
    old_hid = screen = ports = io = sim = set = context = nil;
    mark = nil;
}

- (void)dealloc {
    if (surface) CFRelease(surface);
    for (int i = 0; i < ROUND; i++) [ring[i] release];
    [face release];
    while (first) {
        wish *w = first;
        first = w->next;
        free(w);
    }
    [self forget];
    dispatch_release(draws);
    dispatch_release(frames);
    dispatch_release(inputs);
    pthread_mutex_destroy(&lock);
    [super dealloc];
}

/* There is something new to draw. Only one drawing waits at a time, and it takes the newest. */
- (void)arrived {
    pthread_mutex_lock(&lock);
    BOOL draw = !closed && view && view->seen && !due && (surface || last >= 0);
    if (draw) due = YES;
    pthread_mutex_unlock(&lock);
    if (draw) dispatch_async(draws, ^{
      @autoreleasepool {
          [self draw];
      }
    });
}

/* The size of the screen changed, or is known for the first time: its view is placed anew. Call
   with the lock held. */
- (void)sized:(int)w high:(int)h {
    if (w == width && h == height) return;
    width = w;
    height = h;
    dispatch_async(dispatch_get_main_queue(), ^{
      pthread_mutex_lock(&self->lock);
      PDView *v = [self->view retain];
      pthread_mutex_unlock(&self->lock);
      [v place];
      [v release];
      [self arrived];
    });
}

- (void)draw {
    pthread_mutex_lock(&lock);
    due = NO;
    CAMetalLayer *into = view && view->seen && !closed ? [view->glass retain] : nil;
    if (into && iphone && !face && surface) {
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                     width:IOSurfaceGetWidth(surface)
                                                                                    height:IOSurfaceGetHeight(surface)
                                                                                 mipmapped:NO];
        d.usage = MTLTextureUsageShaderRead;
        d.storageMode = MTLStorageModeShared;
        face = [into.device newTextureWithDescriptor:d iosurface:surface plane:0];
    }
    int mine = iphone ? -1 : last;
    id<MTLTexture> t = [(mine < 0 ? face : ring[mine]) retain];
    if (mine >= 0) busy[mine] = YES;
    pthread_mutex_unlock(&lock);
    pthread_mutex_lock(&shared);
    id<MTLCommandQueue> q = [queue retain];
    id<MTLRenderPipelineState> how = [pipeline retain];
    pthread_mutex_unlock(&shared);
    id<CAMetalDrawable> d = into && t && q && how ? [into nextDrawable] : nil;
    if (d) {
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = d.texture;
        pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLCommandBuffer> b = [q commandBuffer];
        id<MTLRenderCommandEncoder> e = [b renderCommandEncoderWithDescriptor:pass];
        [e setRenderPipelineState:how];
        [e setFragmentTexture:t atIndex:0];
        [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        [e endEncoding];
        [b addCompletedHandler:^(id<MTLCommandBuffer> done) {
          (void)done;
          if (mine < 0) return;
          pthread_mutex_lock(&self->lock);
          self->busy[mine] = NO;
          pthread_mutex_unlock(&self->lock);
        }];
        [b presentDrawable:d];
        [b commit];
        pthread_mutex_lock(&lock);
        drawn++;
        pthread_mutex_unlock(&lock);
    } else if (mine >= 0) {
        pthread_mutex_lock(&lock);
        busy[mine] = NO;
        pthread_mutex_unlock(&lock);
    }
    /* No room on the window just then: a screen that is still from here on would never be drawn. */
    if (into && t && q && how && !d) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), draws, ^{
      [self arrived];
    });
    [how release];
    [q release];
    [t release];
    [into release];
}

/* A simulator's screen is this surface from now on, and is drawn into in place. */
- (void)shows:(id)s {
    if (!s || CFGetTypeID((CFTypeRef)s) != IOSurfaceGetTypeID()) return;
    IOSurfaceRef now = (IOSurfaceRef)s;
    if (IOSurfaceGetPixelFormat(now) != 'BGRA') return;
    pthread_mutex_lock(&lock);
    if (!closed && now != surface) {
        CFRetain(now);
        if (surface) CFRelease(surface);
        surface = now;
        [face release];
        face = nil;
        [self sized:(int)IOSurfaceGetWidth(now) high:(int)IOSurfaceGetHeight(now)];
    }
    came++;
    pthread_mutex_unlock(&lock);
    [self arrived];
}

- (void)changed {
    pthread_mutex_lock(&lock);
    came++;
    pthread_mutex_unlock(&lock);
    [self arrived];
}

/* Takes an emulator's frame, rows of RGBA. NO when there is nowhere to put it just now. */
- (BOOL)frame:(const uint8_t *)rgba wide:(int)w high:(int)h {
    pthread_mutex_lock(&shared);
    id<MTLDevice> g = [gpu retain];
    pthread_mutex_unlock(&shared);
    if (!g) return NO;
    pthread_mutex_lock(&lock);
    int into = -1;
    for (int i = 0; i < ROUND && !closed; i++) {
        if (i != last && !busy[i]) into = i;
    }
    id<MTLTexture> t = nil;
    if (into >= 0) {
        if (!ring[into] || (int)ring[into].width != w || (int)ring[into].height != h || ring[into].device != g) {
            MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:(NSUInteger)w height:(NSUInteger)h mipmapped:NO];
            d.usage = MTLTextureUsageShaderRead;
            d.storageMode = MTLStorageModeShared;
            [ring[into] release];
            ring[into] = [g newTextureWithDescriptor:d];
        }
        t = [ring[into] retain];
    }
    pthread_mutex_unlock(&lock);
    [g release];
    if (!t) return NO;
    /* Only this thread writes frames, and this one isn't shown yet. */
    [t replaceRegion:MTLRegionMake2D(0, 0, (NSUInteger)w, (NSUInteger)h) mipmapLevel:0 withBytes:rgba bytesPerRow:(NSUInteger)w * 4];
    [t release];
    pthread_mutex_lock(&lock);
    last = into;
    came++;
    [self sized:w high:h];
    pthread_mutex_unlock(&lock);
    [self arrived];
    return YES;
}

- (void)wish:(int)kind x:(double)x y:(double)y phase:(int)phase text:(NSString *)text {
    wish *w = calloc(1, sizeof *w);
    w->kind = kind;
    w->x = x;
    w->y = y;
    w->phase = phase;
    if (text) [text getCString:w->text maxLength:sizeof w->text encoding:NSUTF8StringEncoding];
    pthread_mutex_lock(&lock);
    if (end && kind == A_TOUCH && phase == MOVED && end->kind == A_TOUCH && end->phase == MOVED) {
        /* The finger is further already: where it was on the way there is no use any more. */
        end->x = x;
        end->y = y;
        free(w);
    } else {
        if (end) end->next = w; else first = w;
        end = w;
    }
    pthread_mutex_unlock(&lock);
}

- (void)touch:(double)x y:(double)y phase:(int)phase {
    if (!iphone) {
        [self wish:A_TOUCH x:x y:y phase:phase text:nil];
        return;
    }
    dispatch_async(inputs, ^{
      /* A drag from the edge is the system's: home, its centres, going back. */
      if (phase == DOWN) self->edge = y > .97 ? 3 : y < .03 ? 1 : x < .02 ? 2 : x > .98 ? 4 : 0;
      if (self->hid) {
          xpc_object_t one = xpc_dictionary_create(NULL, NULL, 0);
          xpc_dictionary_set_double(one, "x", x);
          xpc_dictionary_set_double(one, "y", y);
          xpc_object_t p = xpc_dictionary_create(NULL, NULL, 0);
          xpc_dictionary_set_value(p, "pointOne", one);
          xpc_release(one);
          xpc_dictionary_set_uint64(p, "eventType", (uint64_t)phase);
          xpc_dictionary_set_uint64(p, "edge", self->edge);
          xpc_dictionary_set_uint64(p, "target", 0);
          hid_send(self->hid, "IndigoDigitizerEvent", p);
          return;
      }
      if (!self->old_hid || !self->make_touch) return;
      CGPoint point = CGPointMake(x, y);
      uint8_t *made = self->make_touch(&point, NULL, 0x32, phase == UP ? 2 : 1, CGSizeMake(1, 1), self->edge);
      if (!made) return;
      /* One finger as the older service takes it: a header of 0x20 bytes, then the same piece of 0x90
         twice, the second marked as such. */
      uint8_t *m = calloc(1, 0x140);
      uint32_t size = 0x90, kind = 11, one = 1, two = 2;
      uint64_t now = mach_absolute_time();
      memcpy(m + 0x18, &size, 4);
      m[0x1c] = 2;
      memcpy(m + 0x20, &kind, 4);
      memcpy(m + 0x24, &now, 8);
      memcpy(m + 0x30, made + 0x30, 0x70);
      free(made);
      memcpy(m + 0x3c, &x, 8);
      memcpy(m + 0x44, &y, 8);
      memcpy(m + 0xb0, m + 0x20, 0x90);
      memcpy(m + 0xc0, &one, 4);
      memcpy(m + 0xc4, &two, 4);
      [self send:m];
    });
}

- (void)send:(void *)message {
    if (!message) return;
    @try {
        [old_hid sendWithMessage:message freeWhenDone:YES completionQueue:inputs completion:^(NSError *e) {
          (void)e;
        }];
    } @catch (NSException *e) {
        NSLog(@"Pilot Code: a simulator refused a touch or a key: %@", e.reason);
    }
}

/* 0 is Home, 1 the side button. */
- (void)press:(int)which {
    if (!iphone) {
        [self wish:A_KEY x:0 y:0 phase:0 text:which == 2 ? @"GoBack" : which == 1 ? @"Power" : @"GoHome"];
        return;
    }
    if (which == 2) return;
    dispatch_async(inputs, ^{
      for (int state = 1; state <= 2; state++) {
          if (self->hid) {
              xpc_object_t p = xpc_dictionary_create(NULL, NULL, 0);
              xpc_dictionary_set_uint64(p, "usagePage", 0x0c);
              xpc_dictionary_set_uint64(p, "usageCode", which == 1 ? 0x30 : 0x40);
              xpc_dictionary_set_uint64(p, "state", (uint64_t)state);
              hid_send(self->hid, "IndigoButtonEvent", p);
          } else if (self->old_hid && self->make_button) {
              [self send:self->make_button(which, state, 0x33)];
          }
      }
    });
}

/* NO when a character of it is on no key. */
- (BOOL)type:(NSString *)text {
    BOOL shift;
    for (NSUInteger i = 0; i < text.length; i++) {
        if (!usage_of([text characterAtIndex:i], &shift)) return NO;
    }
    NSString *all = [text copy];
    dispatch_async(inputs, ^{
      for (NSUInteger i = 0; i < all.length; i++) {
          BOOL up = NO;
          int usage = usage_of([all characterAtIndex:i], &up);
          int keys[4] = {225, usage, usage, 225}, states[4] = {1, 1, 2, 2};
          for (int k = up ? 0 : 1; k < (up ? 4 : 3); k++) {
              if (self->hid) hid_key(self->hid, keys[k], states[k]);
              else if (self->old_hid && self->make_key) [self send:self->make_key(keys[k], states[k])];
          }
      }
    });
    [all release];
    return YES;
}

/* Reaches the simulator `udid`: its screen and its input. Why it can't be, or nil. */
- (NSString *)reach:(NSString *)udid with:(NSString *)developer {
    /* It may have been tried before. */
    [self forget];
    if (!dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_NOW | RTLD_GLOBAL)) {
        return @"Xcode's simulators aren't set up on this Mac. Open Xcode once, and let it finish installing.";
    }
    void *kit = NULL;
    for (NSString *place in @[
             [[developer stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"SharedFrameworks/SimulatorKit.framework/SimulatorKit"],
             [developer stringByAppendingPathComponent:@"Library/PrivateFrameworks/SimulatorKit.framework/SimulatorKit"]
         ]) {
        kit = dlopen(place.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
        if (kit) break;
    }
    if (!kit) return @"This version of Xcode has no SimulatorKit that Pilot Code can open.";
    NSError *e = nil;
    context = [[NSClassFromString(@"SimServiceContext") sharedServiceContextForDeveloperDir:developer error:&e] retain];
    set = [[context defaultDeviceSetWithError:&e] retain];
    for (id one in [set availableDevices]) {
        if ([[[one valueForKey:@"UDID"] UUIDString] isEqualToString:udid]) sim = [one retain];
    }
    if (!sim) return @"This simulator isn't there any more.";
    io = [[sim io] retain];
    ports = [[io ioPorts] retain];
    for (id port in ports) {
        id one = nil, s = nil;
        @try {
            one = [port descriptor];
        } @catch (NSException *x) {
        }
        @try {
            s = [one framebufferSurface];
        } @catch (NSException *x) {
        }
        if (!s) {
            @try {
                s = [one ioSurface];
            } @catch (NSException *x) {
            }
        }
        if (s && CFGetTypeID((CFTypeRef)s) == IOSurfaceGetTypeID()) {
            screen = [one retain];
            break;
        }
    }
    if (!screen) return @"The simulator has no screen yet. Wait until it has started, and try again.";
    NSString *why = nil;
    hid = hid_reach(sim, inputs, &why);
    if (why) return why;
    if (!hid) {
        Class older = NSClassFromString(@"SimulatorKit.SimDeviceLegacyHIDClient") ?: NSClassFromString(@"SimDeviceLegacyHIDClient");
        old_hid = [[older alloc] initWithDevice:sim error:&e];
        make_touch = (touch_maker)dlsym(kit, "IndigoHIDMessageForMouseNSEvent");
        make_button = (button_maker)dlsym(kit, "IndigoHIDMessageForButton");
        make_key = (key_maker)dlsym(kit, "IndigoHIDMessageForKeyboardArbitrary");
        if (!old_hid || !make_touch || !make_button) return @"Pilot Code can show this simulator but not touch it: this version of Xcode takes input in a way it doesn't know.";
    }
    if (hid) [self mind:hid];
    mark = [[NSUUID alloc] init];
    Protocol *newer = NSProtocolFromString(@"SimScreen");
    whole = newer && [screen conformsToProtocol:newer];
    if (whole) {
        [screen registerScreenCallbacksWithUUID:mark
                                  callbackQueue:frames
                                  frameCallback:^{
                                    [self changed];
                                  }
                        surfacesChangedCallback:^(id plain, id masked) {
                          (void)masked;
                          [self shows:plain];
                        }
                      propertiesChangedCallback:^(id p) {
                        (void)p;
                      }];
    } else {
        [screen registerCallbackWithUUID:mark
                ioSurfacesChangeCallback:^(id s) {
                  [self shows:s];
                }];
        [screen registerCallbackWithUUID:mark
                damageRectanglesCallback:^(id r) {
                  (void)r;
                  [self changed];
                }];
    }
    id now = nil;
    @try {
        now = [screen framebufferSurface];
    } @catch (NSException *x) {
    }
    if (!now) {
        @try {
            now = [screen ioSurface];
        } @catch (NSException *x) {
        }
    }
    [self shows:now];
    pthread_mutex_lock(&lock);
    there = YES;
    BOOL late = closed;
    pthread_mutex_unlock(&lock);
    if (late) {
        [self let_go];
        return @"It was closed.";
    }
    return nil;
}

/* The line to its touch screen can break while its picture goes on, as when the simulator's own system
   starts over. That is noted, and mended by who asks next whether it runs. */
- (void)mind:(xpc_connection_t)c {
    /* The line holds this until it is cancelled, which `let_go` and `mend` do. */
    xpc_connection_set_event_handler(c, ^(xpc_object_t event) {
      if (xpc_get_type(event) != XPC_TYPE_ERROR) return;
      pthread_mutex_lock(&self->lock);
      if (!self->closed) self->deaf = YES;
      pthread_mutex_unlock(&self->lock);
    });
}

- (void)mend {
    pthread_mutex_lock(&lock);
    BOOL needed = deaf && there && !closed;
    deaf = NO;
    pthread_mutex_unlock(&lock);
    if (!needed) return;
    NSString *why = nil;
    xpc_connection_t c = hid_reach(sim, inputs, &why);
    if (!c) {
        pthread_mutex_lock(&lock);
        deaf = YES;
        pthread_mutex_unlock(&lock);
        return;
    }
    dispatch_async(inputs, ^{
      pthread_mutex_lock(&self->lock);
      BOOL late = self->closed;
      pthread_mutex_unlock(&self->lock);
      if (self->hid) {
          xpc_connection_set_event_handler(self->hid, ^(xpc_object_t event) {
            (void)event;
          });
          xpc_connection_cancel(self->hid);
          xpc_release(self->hid);
      }
      self->hid = c;
      if (late) xpc_connection_cancel(c);
      else [self mind:c];
    });
}

/* Ends what the simulator tells this and is told by it. Once, after it was reached. */
- (void)let_go {
    pthread_mutex_lock(&lock);
    BOOL mine = there;
    there = NO;
    pthread_mutex_unlock(&lock);
    if (!mine) return;
    @try {
        if (whole) {
            [screen unregisterScreenCallbacksWithUUID:mark];
        } else {
            [screen unregisterIOSurfacesChangeCallbackWithUUID:mark];
            [screen unregisterDamageRectanglesCallbackWithUUID:mark];
        }
    } @catch (NSException *e) {
    }
    /* After what was still to be sent: a finger that is down comes up first. */
    dispatch_async(inputs, ^{
      if (self->hid) xpc_connection_cancel(self->hid);
    });
}

/* Lets go of the simulator, or the emulator's frames; the device itself runs on. */
- (void)close {
    pthread_mutex_lock(&lock);
    BOOL was = closed;
    closed = YES;
    PDView *v = [view retain];
    view = nil;
    pthread_mutex_unlock(&lock);
    if (v) dispatch_async(dispatch_get_main_queue(), ^{
      v->seen = NO;
      v->glass.hidden = YES;
      [v release];
    });
    /* One that is being reached lets go by itself when it gets there. */
    if (!was) [self let_go];
}
@end

// ---- Its view.

@implementation PDView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.wantsLayer = YES;
        painter();
        glass = [[CAMetalLayer alloc] init];
        glass.device = gpu;
        glass.pixelFormat = MTLPixelFormatBGRA8Unorm;
        glass.framebufferOnly = YES;
        glass.opaque = NO;
        CGColorSpaceRef s = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        glass.colorspace = s;
        CGColorSpaceRelease(s);
        glass.masksToBounds = YES;
        /* A light screen on a light window keeps its edge. */
        glass.borderWidth = 0.5;
        CGColorRef line = CGColorCreateGenericGray(0.5, 0.45);
        glass.borderColor = line;
        CGColorRelease(line);
        glass.cornerCurve = kCACornerCurveContinuous;
        glass.hidden = YES;
        [self.layer addSublayer:glass];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self leave];
    [device release];
    [glass release];
    no_painter();
    [super dealloc];
}

- (void)leave {
    if (!device) return;
    pthread_mutex_lock(&device->lock);
    if (device->view == self) device->view = nil;
    pthread_mutex_unlock(&device->lock);
}

- (BOOL)isFlipped {
    return YES;
}
- (BOOL)acceptsFirstResponder {
    return YES;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}
- (NSFocusRingType)focusRingType {
    return NSFocusRingTypeNone;
}
- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityImageRole;
}
- (NSString *)accessibilityLabel {
    return @"The device's screen";
}

/* As large as fits with the shape it has, in the middle, with a phone's round corners. */
- (void)place {
    if (!device) return;
    pthread_mutex_lock(&device->lock);
    int w = device->width, h = device->height;
    pthread_mutex_unlock(&device->lock);
    NSSize room = self.bounds.size;
    if (w <= 0 || h <= 0 || room.width < 8 || room.height < 8) return;
    CGFloat dots = self.window ? self.window.backingScaleFactor : 2;
    CGFloat k = MIN(room.width / w, room.height / h);
    /* Never larger than its own dots, which would only blur it. */
    k = MIN(k, 1 / dots * 1.5);
    CGFloat fw = round(w * k * dots) / dots, fh = round(h * k * dots) / dots;
    NSRect r = NSMakeRect(round((room.width - fw) / 2 * dots) / dots, round((room.height - fh) / 2 * dots) / dots, fw, fh);
    CGFloat narrow = MIN(fw, fh), wide = MAX(fw, fh);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    glass.contentsScale = dots;
    glass.frame = r;
    glass.cornerRadius = wide > narrow * 1.9 ? narrow * .12 : narrow * .025;
    glass.drawableSize = CGSizeMake(round(fw * dots), round(fh * dots));
    glass.hidden = NO;
    [CATransaction commit];
    fit = r;
}

/* Whether any of it can be seen: nothing is drawn while it can't. */
- (void)look {
    if (!device) return;
    BOOL now = self.window && !self.hiddenOrHasHiddenAncestor && (self.window.occlusionState & NSWindowOcclusionStateVisible);
    if (now == seen) return;
    pthread_mutex_lock(&device->lock);
    seen = now;
    pthread_mutex_unlock(&device->lock);
    if (now) {
        [self place];
        [device arrived];
    } else {
        [self lift];
        if (self.window.firstResponder == self) [self give_back];
    }
}

- (void)setFrameSize:(NSSize)size {
    BOOL same = NSEqualSizes(size, self.frame.size);
    [super setFrameSize:size];
    if (!same) {
        [self place];
        [device arrived];
    }
}
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self place];
    [device arrived];
}
- (void)viewDidHide {
    [super viewDidHide];
    [self look];
}
- (void)viewDidUnhide {
    [super viewDidUnhide];
    [self look];
}
- (void)viewWillMoveToWindow:(NSWindow *)to_ {
    [super viewWillMoveToWindow:to_];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (!to_) {
        [self lift];
        [self leave];
        seen = NO;
    }
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (!self.window) return;
    pthread_mutex_lock(&device->lock);
    if (!device->closed) device->view = self;
    pthread_mutex_unlock(&device->lock);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(look) name:NSWindowDidChangeOcclusionStateNotification object:self.window];
    [self place];
    [self look];
}

/* Gives the keyboard back to the window's own view, which Pilot Code's keys and boxes are in. */
- (NSView *)give_back {
    NSView *box = self.superview;
    for (NSView *v in box.superview.subviews) {
        if (v != box && v.acceptsFirstResponder && ![v isKindOfClass:[PDView class]]) {
            [self.window makeFirstResponder:v];
            return v;
        }
    }
    return nil;
}

- (void)lift {
    if (touching || scrolling) [device touch:at.x y:at.y phase:UP];
    touching = NO;
    scrolling = NO;
    moving = NO;
    turn++;
}

- (BOOL)at:(NSEvent *)event into:(CGPoint *)out {
    if (fit.size.width <= 0 || fit.size.height <= 0) return NO;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    out->x = MAX(0, MIN(1, (p.x - fit.origin.x) / fit.size.width));
    out->y = MAX(0, MIN(1, (p.y - fit.origin.y) / fit.size.height));
    return NSPointInRect(p, fit);
}

- (void)mouseDown:(NSEvent *)event {
    CGPoint p;
    if (![self at:event into:&p]) return;
    [self lift];
    [self.window makeFirstResponder:self];
    touching = YES;
    at = p;
    [device touch:p.x y:p.y phase:DOWN];
}
- (void)mouseDragged:(NSEvent *)event {
    if (!touching) return;
    [self at:event into:&at];
    [device touch:at.x y:at.y phase:MOVED];
}
- (void)mouseUp:(NSEvent *)event {
    if (!touching) return;
    [self at:event into:&at];
    touching = NO;
    [device touch:at.x y:at.y phase:UP];
}

/* Scrolling is a finger that drags from under the pointer. It is lifted as yours are, so that the
   device's own gliding takes over; a wheel, which says nothing of fingers, is lifted after a moment.
   Moves go out once a frame at most. */
- (void)scrollWheel:(NSEvent *)event {
    if (event.momentumPhase != NSEventPhaseNone || touching) return;
    if (event.phase == NSEventPhaseEnded || event.phase == NSEventPhaseCancelled) {
        if (scrolling) {
            at = to;
            [device touch:at.x y:at.y phase:MOVED];
        }
        [self lift];
        return;
    }
    if (fit.size.width <= 0) return;
    double much = event.hasPreciseScrollingDeltas ? 1 : 32;
    double dx = event.scrollingDeltaX * much / fit.size.width, dy = event.scrollingDeltaY * much / fit.size.height;
    if (dx == 0 && dy == 0) return;
    CGPoint p;
    if (!scrolling) {
        if (![self at:event into:&p]) return;
        from = p;
        [self set_down:p];
    }
    to.x += dx;
    to.y += dy;
    if (to.x < .04 || to.x > .96 || to.y < .06 || to.y > .94) {
        /* At the edge of the screen: another stroke from where it began, or from about the middle when
           that leaves too little room. Never from further down by itself: a phone's keyboard may be
           there, and would type the key it was put down on. */
        CGPoint room = CGPointMake(to.x < .04 ? MAX(from.x, .8) : to.x > .96 ? MIN(from.x, .2) : from.x,
                                   to.y < .06 ? MAX(from.y, .56) : to.y > .94 ? MIN(from.y, .3) : from.y);
        [device touch:at.x y:at.y phase:UP];
        [self set_down:room];
        [self lift_after:event];
        return;
    }
    if (!moving) {
        moving = YES;
        [self go_on:!event.hasPreciseScrollingDeltas];
    }
    [self lift_after:event];
}

/* The finger goes to where the scrolling is by now. From a wheel, whose turns are far apart, in some
   steps: a device counts a drag from its first move, so that one alone would move nothing. */
- (void)go_on:(BOOL)steps {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
      self->moving = NO;
      if (!self->scrolling) return;
      double dx = self->to.x - self->at.x, dy = self->to.y - self->at.y;
      BOOL more = steps && fabs(dx) + fabs(dy) > .004;
      self->at = more ? CGPointMake(self->at.x + dx * .4, self->at.y + dy * .4) : self->to;
      [self->device touch:self->at.x y:self->at.y phase:MOVED];
      if (more) {
          self->moving = YES;
          [self go_on:YES];
      }
    });
}

/* A wheel doesn't tell when it is done: with no more of it for a moment the finger is lifted, also one
   that was only just put down, since a finger that stays down is a long press. */
- (void)lift_after:(NSEvent *)event {
    uint64_t mine = ++turn;
    if (event.phase != NSEventPhaseNone) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 90 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
      if (self->scrolling && self->turn == mine) [self lift];
    });
}

- (void)set_down:(CGPoint)p {
    scrolling = YES;
    at = CGPointMake(MAX(.06, MIN(.94, p.x)), MAX(.08, MIN(.92, p.y)));
    to = at;
    [device touch:at.x y:at.y phase:DOWN];
}

- (void)keyDown:(NSEvent *)event {
    if (event.modifierFlags & NSEventModifierFlagCommand) {
        /* Pilot Code's own, which may open something to write in. */
        [[self give_back] keyDown:event];
        return;
    }
    NSString *text = event.characters;
    if (text.length == 0) return;
    if (device->iphone) {
        [device type:text];
        return;
    }
    NSString *key = nil;
    switch ([text characterAtIndex:0]) {
    case '\r': case '\n': case 3: key = @"Enter"; break;
    case 127: case 8: key = @"Backspace"; break;
    case 27: key = @"Escape"; break;
    case '\t': key = @"Tab"; break;
    case NSDeleteFunctionKey: key = @"Delete"; break;
    case NSUpArrowFunctionKey: key = @"ArrowUp"; break;
    case NSDownArrowFunctionKey: key = @"ArrowDown"; break;
    case NSLeftArrowFunctionKey: key = @"ArrowLeft"; break;
    case NSRightArrowFunctionKey: key = @"ArrowRight"; break;
    }
    if (key) [device wish:A_KEY x:0 y:0 phase:0 text:key];
    else if ([text characterAtIndex:0] < 0xF700 || [text characterAtIndex:0] > 0xF8FF) [device wish:A_TEXT x:0 y:0 phase:0 text:text];
}

/* Command and a period comes as this, and is Pilot Code's. */
- (void)cancelOperation:(id)sender {
    if (NSApp.currentEvent.modifierFlags & NSEventModifierFlagCommand) [[self give_back] tryToPerform:@selector(cancelOperation:) with:sender];
}
@end

// ---- What code/device.uni calls. A device is its number here.

static pthread_mutex_t table = PTHREAD_MUTEX_INITIALIZER;
static PDDevice *devices[MOST_DEVICES];
static int64_t numbers[MOST_DEVICES], made;

/* The device, held for its caller. */
static PDDevice *held(int64_t id_) {
    PDDevice *d = nil;
    pthread_mutex_lock(&table);
    for (int i = 0; i < MOST_DEVICES; i++) {
        if (devices[i] && numbers[i] == id_) d = [devices[i] retain];
    }
    pthread_mutex_unlock(&table);
    return d;
}

int64_t pdv_open(void) {
    int64_t id_ = 0;
    pthread_mutex_lock(&table);
    for (int i = 0; i < MOST_DEVICES && !id_; i++) {
        if (!devices[i]) {
            devices[i] = [[PDDevice alloc] init];
            id_ = numbers[i] = ++made;
        }
    }
    pthread_mutex_unlock(&table);
    return id_;
}

void pdv_close(int64_t id_) {
    PDDevice *d = nil;
    pthread_mutex_lock(&table);
    for (int i = 0; i < MOST_DEVICES; i++) {
        if (devices[i] && numbers[i] == id_) {
            d = devices[i];
            devices[i] = nil;
        }
    }
    pthread_mutex_unlock(&table);
    @autoreleasepool {
        [d close];
        [d release];
    }
}

/* Reaches a simulator, which may take some seconds. 1, or 0 with why not in `why`. */
int32_t pdv_iphone(int64_t id_, const char *udid, const char *developer, char *why, int64_t room) {
    int32_t ok = 0;
    @autoreleasepool {
        PDDevice *d = held(id_);
        NSString *said = nil;
        if (d) d->iphone = YES;
        @try {
            said = d ? [d reach:[NSString stringWithUTF8String:udid] with:[NSString stringWithUTF8String:developer]] : @"It was closed.";
        } @catch (NSException *e) {
            said = [NSString stringWithFormat:@"The simulator can't be shown: %@", e.reason];
        }
        if (said) strlcpy(why, said.UTF8String, (size_t)room);
        else ok = 1;
        [d release];
    }
    return ok;
}

/* An emulator's frame. 1 when it was taken, 0 when it was left out. */
int32_t pdv_frame(int64_t id_, const uint8_t *rgba, int32_t w, int32_t h) {
    int32_t ok;
    @autoreleasepool {
        PDDevice *d = held(id_);
        ok = d && [d frame:rgba wide:w high:h];
        [d release];
    }
    return ok;
}

/* A view of it, for the window. The one before it, if any, shows it no more. Main thread. */
void *pdv_view(int64_t id_) {
    PDView *v = [[PDView alloc] initWithFrame:NSZeroRect];
    v->device = held(id_) ?: [[PDDevice alloc] init];
    return [v autorelease];
}

/* Whether its view can be seen. */
int32_t pdv_seen(int64_t id_) {
    PDDevice *d = held(id_);
    if (!d) return 0;
    pthread_mutex_lock(&d->lock);
    int32_t s = d->view && d->view->seen;
    pthread_mutex_unlock(&d->lock);
    [d release];
    return s;
}

/* Whether the simulator still runs. */
int32_t pdv_runs(int64_t id_) {
    int32_t on = 0;
    @autoreleasepool {
        PDDevice *d = held(id_);
        @try {
            on = d && d->sim && [d->sim state] == 3;
            if (on) [d mend];
        } @catch (NSException *e) {
            on = 1;
        }
        [d release];
    }
    return on;
}

void pdv_touch(int64_t id_, double x, double y, int32_t phase) {
    PDDevice *d = held(id_);
    [d touch:x y:y phase:phase];
    [d release];
}

void pdv_press(int64_t id_, int32_t which) {
    PDDevice *d = held(id_);
    [d press:which];
    [d release];
}

int32_t pdv_type(int64_t id_, const char *text) {
    int32_t ok;
    @autoreleasepool {
        PDDevice *d = held(id_);
        NSString *t = [NSString stringWithUTF8String:text];
        ok = d && t && [d type:t];
        [d release];
    }
    return ok;
}

/* The next thing you did on an emulator's screen: its kind, or 0 for nothing. `at` takes x and y,
   `text` (64 bytes) the words or the key. */
int32_t pdv_asked(int64_t id_, double *at, int32_t *phase, char *text) {
    PDDevice *d = held(id_);
    if (!d) return 0;
    pthread_mutex_lock(&d->lock);
    wish *w = d->first;
    if (w) {
        d->first = w->next;
        if (!d->first) d->end = NULL;
    }
    pthread_mutex_unlock(&d->lock);
    [d release];
    if (!w) return 0;
    int32_t kind = w->kind;
    at[0] = w->x;
    at[1] = w->y;
    *phase = w->phase;
    memcpy(text, w->text, sizeof w->text);
    free(w);
    return kind;
}

/* How many frames came and were drawn, and the screen's size. */
void pdv_stats(int64_t id_, int64_t *out) {
    memset(out, 0, 4 * sizeof *out);
    PDDevice *d = held(id_);
    if (!d) return;
    pthread_mutex_lock(&d->lock);
    out[0] = d->came;
    out[1] = d->drawn;
    out[2] = d->width;
    out[3] = d->height;
    pthread_mutex_unlock(&d->lock);
    [d release];
}

/* A simulator's screen as a JPEG no larger than `side`, into `out`: its length, 0 when there is none. */
int64_t pdv_picture(int64_t id_, int32_t side, uint8_t *out, int64_t room) {
    int64_t n = 0;
    @autoreleasepool {
        PDDevice *d = held(id_);
        IOSurfaceRef s = NULL;
        if (d) {
            pthread_mutex_lock(&d->lock);
            if (d->surface) s = (IOSurfaceRef)CFRetain(d->surface);
            pthread_mutex_unlock(&d->lock);
        }
        [d release];
        if (!s) return 0;
        size_t w = IOSurfaceGetWidth(s), h = IOSurfaceGetHeight(s), row = IOSurfaceGetBytesPerRow(s);
        double k = MIN(1, side / (double)MAX(w, h));
        size_t tw = (size_t)MAX(1, w * k), th = (size_t)MAX(1, h * k);
        CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGBitmapInfo how = kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst;
        CGContextRef small = CGBitmapContextCreate(NULL, tw, th, 8, 0, rgb, how);
        IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL);
        CGContextRef large = CGBitmapContextCreate(IOSurfaceGetBaseAddress(s), w, h, 8, row, rgb, how);
        CGImageRef all = large ? CGBitmapContextCreateImage(large) : NULL;
        if (all && small) {
            CGContextSetInterpolationQuality(small, kCGInterpolationHigh);
            CGContextDrawImage(small, CGRectMake(0, 0, tw, th), all);
        }
        CGImageRelease(all);
        CGContextRelease(large);
        IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL);
        CFRelease(s);
        CGImageRef picture = all && small ? CGBitmapContextCreateImage(small) : NULL;
        if (picture) {
            NSMutableData *data = [NSMutableData data];
            CGImageDestinationRef to = CGImageDestinationCreateWithData((CFMutableDataRef)data, CFSTR("public.jpeg"), 1, NULL);
            CGImageDestinationAddImage(to, picture, (CFDictionaryRef) @{(id)kCGImageDestinationLossyCompressionQuality : @0.85});
            if (CGImageDestinationFinalize(to) && (int64_t)data.length <= room) {
                n = (int64_t)data.length;
                memcpy(out, data.bytes, data.length);
            }
            CFRelease(to);
            CGImageRelease(picture);
        }
        CGContextRelease(small);
        CGColorSpaceRelease(rgb);
    }
    return n;
}
