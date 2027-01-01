/* A click given to one window of one program, instead of made with the mouse: the user's pointer
   stays where it is, and they can go on using it. For the window in front only. Behind another
   window, most of it came to nothing (measured with Chrome on macOS 27).

   The event is made by AppKit, for the window by its number, and posted to the program. Only
   functions that Apple documents. AppKit doesn't know how high another program's window is, and turns
   the place in it over by the main screen's height; that program turns it back by its window's. So
   the place is given from the main screen's bottom, as if the window hung from the screen's top.
   Setting the event's place on the screen afterwards (`CGEventSetLocation`) loses it: nothing of such
   a click reached the page. Whether it arrived nobody says: who uses this needs another way
   for a click that didn't (`reach.Last` in pilot/reach.uni).

   Written without ARC, as the rest of the native part has no flags. */
#import <AppKit/AppKit.h>
#include <stdint.h>
#include <unistd.h>

enum { LEFT, RIGHT, DRAG };
/* How the event is made: Pilot's way, and others that `tests/cursor_check.uni` compares it with. */
enum { PILOTS, BY_ITS_HEIGHT, BY_ITS_TOP, ON_THE_SCREEN };

typedef struct {
    pid_t pid;
    int64_t window;
    double x, y, w, h;
    int32_t how;
} Target;

/* Where (x, y) on the screen is for AppKit, which measures from the bottom. */
static NSPoint placed(Target t, double x, double y) {
    double screen = CGDisplayBounds(CGMainDisplayID()).size.height;
    switch (t.how) {
        case BY_ITS_HEIGHT: return NSMakePoint(x - t.x, t.h - (y - t.y));
        case BY_ITS_TOP: return NSMakePoint(x - t.x, t.h - (y - t.y) + t.y);
        case ON_THE_SCREEN: return NSMakePoint(x, screen - y);
        default: return NSMakePoint(x - t.x, screen - (y - t.y));
    }
}

/* One event at (x, y) on the screen, from its top left; retained, or NULL. */
static CGEventRef made(Target t, NSEventType kind, double x, double y, NSInteger count) {
    static volatile int32_t number = 7000;
    BOOL right = kind == NSEventTypeRightMouseDown || kind == NSEventTypeRightMouseUp;
    BOOL down = kind == NSEventTypeLeftMouseDown || kind == NSEventTypeRightMouseDown || kind == NSEventTypeLeftMouseDragged;
    NSEvent *its = [NSEvent mouseEventWithType:kind
                                      location:placed(t, x, y)
                                 modifierFlags:0
                                     timestamp:NSProcessInfo.processInfo.systemUptime
                                  windowNumber:t.window
                                       context:nil
                                   eventNumber:__sync_add_and_fetch(&number, 1)
                                    clickCount:count
                                      pressure:down ? 1 : 0];
    CGEventRef e = its.CGEvent;
    if (!e) return NULL;
    CFRetain(e);
    CGEventSetIntegerValueField(e, kCGMouseEventButtonNumber, right ? 1 : 0);
    CGEventSetIntegerValueField(e, kCGMouseEventWindowUnderMousePointer, t.window);
    CGEventSetIntegerValueField(e, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, t.window);
    return e;
}

static int give(Target t, NSEventType kind, double x, double y, NSInteger count) {
    CGEventRef e = made(t, kind, x, y, count);
    if (!e) return 0;
    CGEventPostToPid(t.pid, e);
    CFRelease(e);
    return 1;
}

/* Gives window `window` of program `pid`, whose place on the screen is `at` (x, y, w, h), a click at
   (x0, y0), `count` of them, or a drag from there to (x1, y1). 1 when it was posted. A button that
   went down always goes up. */
int32_t pg_give(int32_t pid, int64_t window, const double *at, int32_t kind, double x0, double y0, double x1, double y1, int32_t count, int32_t how) {
    if (pid <= 0 || pid == getpid() || window <= 0) return 0;
    Target t = {pid, window, at[0], at[1], at[2], at[3], how};
    @autoreleasepool {
        @try {
            if (!give(t, NSEventTypeMouseMoved, x0, y0, 0)) return 0;
            if (kind == DRAG) {
                if (!give(t, NSEventTypeLeftMouseDown, x0, y0, 1)) return 0;
                for (int i = 1; i <= 20; i++) {
                    usleep(10000);
                    give(t, NSEventTypeLeftMouseDragged, x0 + (x1 - x0) * i / 20, y0 + (y1 - y0) * i / 20, 1);
                }
                usleep(10000);
                return give(t, NSEventTypeLeftMouseUp, x1, y1, 1);
            }
            for (int32_t n = 1; n <= count; n++) {
                if (!give(t, kind == RIGHT ? NSEventTypeRightMouseDown : NSEventTypeLeftMouseDown, x0, y0, n)) return n > 1;
                usleep(2000);
                give(t, kind == RIGHT ? NSEventTypeRightMouseUp : NSEventTypeLeftMouseUp, x0, y0, n);
            }
        } @catch (NSException *e) {
            return 0;
        }
    }
    return 1;
}

/* For the check: how AppKit reads such an event back, into `out`: the window's number, and the place
   in it. */
void pg_reads(int64_t window, const double *at, double x, double y, int32_t how, double *out) {
    Target t = {0, window, at[0], at[1], at[2], at[3], how};
    out[0] = out[1] = out[2] = -1;
    @autoreleasepool {
        @try {
            CGEventRef e = made(t, NSEventTypeLeftMouseDown, x, y, 1);
            NSEvent *its = e ? [NSEvent eventWithCGEvent:e] : nil;
            if (its) {
                out[0] = its.windowNumber;
                out[1] = its.locationInWindow.x;
                out[2] = its.locationInWindow.y;
            }
            if (e) CFRelease(e);
        } @catch (NSException *e) {
        }
    }
}
