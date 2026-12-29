// A click and a turn of the wheel posted to one program, with public calls only: uni's `input`
// posts keys to a program, and the mouse only to the whole Mac.
#include <stdint.h>

#ifdef __APPLE__
#include <ApplicationServices/ApplicationServices.h>

// Says which window the event is for, as the window server does for a real one.
static void aim(CGEventRef e, int64_t window) {
    CGEventSetIntegerValueField(e, kCGMouseEventWindowUnderMousePointer, window);
    CGEventSetIntegerValueField(e, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, window);
}

void trial_click(int32_t pid, int64_t window, double x, double y) {
    CGEventType kinds[2] = {kCGEventLeftMouseDown, kCGEventLeftMouseUp};
    for (int i = 0; i < 2; i++) {
        CGEventRef e = CGEventCreateMouseEvent(NULL, kinds[i], CGPointMake(x, y), kCGMouseButtonLeft);
        if (!e) return;
        CGEventSetIntegerValueField(e, kCGMouseEventClickState, 1);
        aim(e, window);
        CGEventPostToPid(pid, e);
        CFRelease(e);
    }
}

void trial_wheel(int32_t pid, int64_t window, double x, double y, int32_t lines) {
    CGEventRef e = CGEventCreateScrollWheelEvent2(NULL, kCGScrollEventUnitLine, 1, lines, 0, 0);
    if (!e) return;
    CGEventSetLocation(e, CGPointMake(x, y));
    aim(e, window);
    CGEventPostToPid(pid, e);
    CFRelease(e);
}
#else
void trial_click(int32_t pid, int64_t window, double x, double y) { (void)pid; (void)window; (void)x; (void)y; }
void trial_wheel(int32_t pid, int64_t window, double x, double y, int32_t lines) { (void)pid; (void)window; (void)x; (void)y; (void)lines; }
#endif
