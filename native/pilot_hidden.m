/* A trial, not part of Pilot: clicks given to one program's window, which leave the user's pointer
   alone. tests/hidden_check.uni counts where they land; nothing else calls this.

   Some of it is private to Apple: the functions named in `find` below. They are looked up as the
   program runs, and where one is missing the way that needs it says so and does nothing.

   It gives a click to a program, and gets round nothing else: it sends no authentication message
   with an event, and no Command key, as some do to get events past a filter. */
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* As WAYS and KINDS in tests/hidden_check.uni have them. */
enum { PUBLIC, PUBLIC_ACTIVE, HIDDEN, HIDDEN_PRIMER, HIDDEN_ACTIVE };
enum { LEFT, RIGHT, DRAG, SCROLL };

typedef struct {
    uint32_t high, low;
} Serial;

/* CGEventPostToPid's private twin, in SkyLight. */
static void (*post_hidden)(pid_t, CGEventRef);
/* Tells a program that one of its windows has or hasn't the keys, without raising it. The record is
   248 bytes; its layout as yabai (MIT, github.com/koekeishiya/yabai) has found it. */
static int32_t (*post_record)(Serial *, uint8_t *);
/* Where in its window an event is. */
static void (*set_in_window)(CGEventRef, CGPoint);
static int32_t (*serial_of)(pid_t, Serial *);

static void find(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
        post_hidden = sky ? dlsym(sky, "SLEventPostToPid") : NULL;
        post_record = sky ? dlsym(sky, "SLPSPostEventRecordTo") : NULL;
        set_in_window = dlsym(RTLD_DEFAULT, "CGEventSetWindowLocation");
        serial_of = dlsym(RTLD_DEFAULT, "GetProcessForPID");
    });
}

/* Which of the private functions this Mac has: 1, 2, 4 and 8, in the order above. */
int32_t ph_there(void) {
    find();
    return (post_hidden ? 1 : 0) | (post_record ? 2 : 0) | (set_in_window ? 4 : 0) | (serial_of ? 8 : 0);
}

/* What a click is for: the program, its window, and the window's place on the screen. */
typedef struct {
    pid_t pid;
    int64_t window;
    double x, y, w, h;
    int32_t hidden;
} Target;

static void give(Target t, CGEventRef e) {
    if (t.hidden) {
        post_hidden(t.pid, e);
    } else {
        CGEventPostToPid(t.pid, e);
    }
}

static void stamp(Target t, CGEventRef e, double x, double y) {
    CGEventSetLocation(e, CGPointMake(x, y));
    CGEventSetIntegerValueField(e, kCGMouseEventWindowUnderMousePointer, t.window);
    CGEventSetIntegerValueField(e, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, t.window);
    if (set_in_window) set_in_window(e, CGPointMake(x - t.x, y - t.y));
}

/* AppKit makes the event, as it fills in what a real one has: its number, its window. */
static void mouse(Target t, NSEventType kind, double x, double y, NSInteger count) {
    static NSInteger number = 7000;
    NSInteger right = kind == NSEventTypeRightMouseDown || kind == NSEventTypeRightMouseUp;
    float force = kind == NSEventTypeLeftMouseDown || kind == NSEventTypeRightMouseDown || kind == NSEventTypeLeftMouseDragged ? 1 : 0;
    NSEvent *made = [NSEvent mouseEventWithType:kind
                                       location:NSMakePoint(x - t.x, t.h - (y - t.y))
                                  modifierFlags:0
                                      timestamp:NSProcessInfo.processInfo.systemUptime
                                   windowNumber:t.window
                                        context:nil
                                    eventNumber:number++
                                     clickCount:count
                                       pressure:force];
    CGEventRef e = made.CGEvent;
    if (!e) return;
    CGEventSetIntegerValueField(e, kCGMouseEventButtonNumber, right);
    stamp(t, e, x, y);
    give(t, e);
}

/* The program is told that it is, or no longer is, the one in use: AppKit's own event for it. */
static void told_active(Target t, BOOL yes) {
    NSEvent *made = [NSEvent otherEventWithType:NSEventTypeAppKitDefined
                                       location:NSZeroPoint
                                  modifierFlags:0
                                      timestamp:NSProcessInfo.processInfo.systemUptime
                                   windowNumber:t.window
                                        context:nil
                                        subtype:yes ? NSEventSubtypeApplicationActivated : NSEventSubtypeApplicationDeactivated
                                          data1:0
                                          data2:0];
    if (made.CGEvent) CGEventPostToPid(t.pid, made.CGEvent);
}

static void keys_to(pid_t pid, int64_t window, BOOL yes) {
    Serial who;
    if (pid <= 0 || serial_of(pid, &who) != 0) return;
    uint8_t record[0xf8] = {0};
    uint32_t id = (uint32_t)window;
    record[0x04] = 0xf8;
    record[0x08] = 0x0d;
    record[0x8a] = yes ? 1 : 2;
    memcpy(record + 0x3c, &id, sizeof id);
    post_record(&who, record);
}

/* Gives window `window` of program `pid`, at `x y w h` (`at`), one click, drag or scroll at (x0, y0),
   the `way` named. `front` and `front_window` are the program and window in use, which stay so.
   0 when it was sent, 1 when this Mac hasn't what it takes, 2 when it failed. */
int32_t ph_do(int32_t way, int32_t kind, int32_t pid, int64_t window, const double *at, double x0, double y0, double x1, double y1, int32_t count, int32_t front, int64_t front_window) {
    find();
    Target t = {pid, window, at[0], at[1], at[2], at[3], way >= HIDDEN};
    BOOL behind = front != pid;
    if ((t.hidden && !post_hidden) || (way == HIDDEN_ACTIVE && (!post_record || !serial_of))) return 1;
    int32_t came = 0;
    @autoreleasepool {
        @try {
            if (behind && way == PUBLIC_ACTIVE) {
                told_active(t, YES);
                usleep(10000);
            }
            if (behind && way == HIDDEN_ACTIVE) {
                keys_to(front, front_window, NO);
                keys_to(pid, window, YES);
                usleep(10000);
            }
            if (way >= HIDDEN_PRIMER && kind != SCROLL) {
                /* A click outside every window, which does nothing but show the browser that somebody
                   is there. */
                mouse(t, NSEventTypeLeftMouseDown, -1, -1, 1);
                mouse(t, NSEventTypeLeftMouseUp, -1, -1, 1);
                usleep(5000);
            }
            mouse(t, NSEventTypeMouseMoved, x0, y0, 0);
            if (kind == SCROLL) {
                CGEventRef e = CGEventCreateScrollWheelEvent2(NULL, kCGScrollEventUnitLine, 1, count, 0, 0);
                if (e) {
                    stamp(t, e, x0, y0);
                    give(t, e);
                    CFRelease(e);
                }
            } else if (kind == DRAG) {
                mouse(t, NSEventTypeLeftMouseDown, x0, y0, 1);
                for (int i = 1; i <= 20; i++) {
                    usleep(10000);
                    mouse(t, NSEventTypeLeftMouseDragged, x0 + (x1 - x0) * i / 20, y0 + (y1 - y0) * i / 20, 1);
                }
                usleep(10000);
                mouse(t, NSEventTypeLeftMouseUp, x1, y1, 1);
            } else {
                for (int32_t n = 1; n <= count; n++) {
                    mouse(t, kind == RIGHT ? NSEventTypeRightMouseDown : NSEventTypeLeftMouseDown, x0, y0, n);
                    usleep(2000);
                    mouse(t, kind == RIGHT ? NSEventTypeRightMouseUp : NSEventTypeLeftMouseUp, x0, y0, n);
                }
            }
        } @catch (NSException *e) {
            came = 2;
        }
        /* The program the user is in has the keys again, whatever came of the click. */
        @try {
            if (behind && (way == PUBLIC_ACTIVE || way == HIDDEN_ACTIVE)) usleep(20000);
            if (behind && way == PUBLIC_ACTIVE) told_active(t, NO);
            if (behind && way == HIDDEN_ACTIVE) {
                keys_to(pid, window, NO);
                keys_to(front, front_window, YES);
            }
        } @catch (NSException *e) {
            came = 2;
        }
    }
    return came;
}

/* A plain window over (x, y, w, h), with the keys, until the program that started this one ends it or
   is gone: what the browser is behind in the second table. Without a title bar, so that a window
   manager leaves it and the browser where they are. */
@interface PilotCover : NSWindow
@end
@implementation PilotCover
- (BOOL)canBecomeKeyWindow {
    return YES;
}
@end

void ph_cover(double x, double y, double w, double h) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        double top = NSScreen.screens[0].frame.size.height;
        PilotCover *window = [[PilotCover alloc] initWithContentRect:NSMakeRect(x, top - y - h, w, h) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.title = @"Pilot cover";
        window.backgroundColor = [NSColor colorWithSRGBRed:0.96 green:0.95 blue:0.94 alpha:1];
        [window makeKeyAndOrderFront:nil];
        [app activateIgnoringOtherApps:YES];
        [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
            (void)timer;
            if (getppid() == 1) exit(0);
        }];
        [app run];
    }
}
