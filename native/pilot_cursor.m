/* Pilot's own cursor, over the screen, in the overlay's process: Pilot's orb drawn out to a point,
   whose tip is where Pilot clicks. pilot/cursor.uni says where it goes, and pilot/overlay.uni calls
   this on the main thread; places are in points from the top left of the main display.

   It is a picture in a clear window that takes no clicks, keys or focus. Core Animation moves it,
   so it glides at the display's own rate whatever Pilot is doing, and stands still for nothing.
   Not of glass, unlike Pilot's bar and labels: it has to be found at a glance over any page.
   Written without ARC, as the rest of the native part has no flags. */

#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdint.h>

/* As CURSOR_DOES in pilot/overlay.uni has them. */
enum { GO, CLICK, DOUBLE, RIGHT, GRAB, DROP, ASK };

/* The orb's middle, down and to the right of the tip, and its radius, in points. */
static const CGFloat ORB_AT = 13.5, ORB_R = 9.5;
static const CGFloat RING_R = 17;

/* The window over the display the cursor is on; the cursor in it, whose own middle is its tip; the
   orb's colour and halo; and the ring of a click. */
static NSPanel *cover;
static CALayer *body;
static CAShapeLayer *drop_shape, *halo;
static CALayer *rings;
/* Pixels to a point there. */
static CGFloat sharp;
/* Where a drag starts, until where it ends is known. */
static CGPoint held;

static BOOL no_motion(void) {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

static CGColorRef colour(double r, double g, double b, double a) {
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a].CGColor;
}

/* The orb with its point: two lines from near the tip that touch the circle, and the way round it.
   Counted from the tip, up the screen. */
static CGPathRef drop_path(void) {
    CGFloat far = hypot(ORB_AT, ORB_AT), side = sqrt(far * far - ORB_R * ORB_R), half = asin(ORB_R / far);
    /* The orb is down to the right: an eighth of a turn under level. */
    CGFloat to = -M_PI_4;
    CGPoint a = CGPointMake(side * cos(to + half), side * sin(to + half)), b = CGPointMake(side * cos(to - half), side * sin(to - half));
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, a.x, a.y);
    CGPathAddArc(p, NULL, ORB_AT, -ORB_AT, ORB_R, to + half + M_PI_2, to - half - M_PI_2, true);
    CGPathAddLineToPoint(p, NULL, b.x * 0.12, b.y * 0.12);
    CGPathAddQuadCurveToPoint(p, NULL, 0, 0, a.x * 0.12, a.y * 0.12);
    CGPathCloseSubpath(p);
    return (CGPathRef)[(id)p autorelease];
}

static CGPathRef round_path(CGPoint middle, CGFloat r) {
    return (CGPathRef)[(id)CGPathCreateWithEllipseInRect(CGRectMake(middle.x - r, middle.y - r, 2 * r, 2 * r), NULL) autorelease];
}

static CAShapeLayer *filled(CGPathRef path, CGColorRef fill) {
    CAShapeLayer *l = [CAShapeLayer layer];
    l.path = path;
    l.fillColor = fill;
    l.contentsScale = sharp;
    return l;
}

static void take_down(double seconds) {
    if (!cover) return;
    NSPanel *old = cover;
    cover = nil;
    body = nil;
    drop_shape = halo = nil;
    rings = nil;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
        c.duration = no_motion() ? 0 : seconds;
        old.animator.alphaValue = 0;
    } completionHandler:^{
        [old orderOut:nil];
        [old release];
    }];
}

/* The window over `on`, with the cursor in it. */
static void put_up(NSScreen *on) {
    sharp = on.backingScaleFactor;
    NSPanel *p = [[NSPanel alloc] initWithContentRect:on.frame
                                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                              backing:NSBackingStoreBuffered
                                                defer:NO];
    p.releasedWhenClosed = NO;
    p.opaque = NO;
    p.backgroundColor = NSColor.clearColor;
    p.hasShadow = NO;
    p.hidesOnDeactivate = NO;
    p.becomesKeyOnlyIfNeeded = YES;
    p.ignoresMouseEvents = YES;
    p.animationBehavior = NSWindowAnimationBehaviorNone;
    /* Over the marks and the bar. */
    p.level = NSScreenSaverWindowLevel + 1;
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorFullScreenAuxiliary;
    /* A plain view, which counts from its foot up, and so do its layers. */
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, on.frame.size.width, on.frame.size.height)] autorelease];
    view.wantsLayer = YES;
    p.contentView = view;

    CGPoint middle = CGPointMake(ORB_AT, -ORB_AT);
    rings = [CALayer layer];
    [view.layer addSublayer:rings];
    body = [CALayer layer];
    halo = filled(round_path(middle, ORB_R + 7), colour(0.96, 0.65, 0.14, 0.3));
    halo.opacity = 0;
    [body addSublayer:halo];
    drop_shape = filled(drop_path(), colour(200.0 / 255, 104.0 / 255, 74.0 / 255, 1));
    /* A white edge and a shadow, for a page of any colour. */
    drop_shape.strokeColor = colour(1, 1, 1, 1);
    drop_shape.lineWidth = 2;
    drop_shape.lineJoin = kCALineJoinRound;
    drop_shape.shadowOpacity = 0.35;
    drop_shape.shadowRadius = 3;
    drop_shape.shadowOffset = CGSizeMake(0, -1.5);
    [body addSublayer:drop_shape];
    /* The orb's light, up and to the left of its middle. */
    [body addSublayer:filled(round_path(CGPointMake(ORB_AT - ORB_R * 0.18, -ORB_AT + ORB_R * 0.32), ORB_R * 0.42), colour(1, 1, 1, 0.3))];
    [view.layer addSublayer:body];
    [p orderFrontRegardless];
    cover = p;
}

static CAMediaTimingFunction *eased(void) {
    return [CAMediaTimingFunction functionWithControlPoints:0.2:0.8:0.2:1];
}

/* Has `layer` go through `values` of `key`, from `after` seconds on. */
static void through(CALayer *layer, NSString *key, NSArray *values, NSArray *times, double after, double seconds) {
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:key];
    a.values = values;
    a.keyTimes = times;
    a.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil] + after;
    a.duration = seconds;
    /* Until its turn it is as it starts. */
    a.fillMode = kCAFillModeBackwards;
    a.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
    [layer addAnimation:a forKey:key];
}

/* A click's ring at `at`, `after` seconds from now. */
static void ring(CGPoint at, double after) {
    CAShapeLayer *r = filled(round_path(CGPointZero, RING_R), NULL);
    r.fillColor = colour(200.0 / 255, 104.0 / 255, 74.0 / 255, 0.16);
    r.strokeColor = colour(200.0 / 255, 104.0 / 255, 74.0 / 255, 1);
    r.lineWidth = 2.5;
    r.position = at;
    r.opacity = 0;
    [rings addSublayer:r];
    [CATransaction setCompletionBlock:^{
        [r removeFromSuperlayer];
    }];
    through(r, @"opacity", @[ @0.95, @0 ], @[ @0, @1 ], after, 0.42);
    if (!no_motion()) through(r, @"transform.scale", @[ @0.25, @1 ], @[ @0, @1 ], after, 0.42);
}

/* The cursor goes to (x, y) and does `does` there. */
void pc_go(int32_t does, double x, double y) {
    @autoreleasepool {
        NSArray<NSScreen *> *all = NSScreen.screens;
        if (all.count == 0) return;
        /* AppKit counts from the foot of the main display up. */
        CGFloat up = all[0].frame.size.height - y;
        NSScreen *on = nil;
        CGFloat least = 1e12;
        for (NSScreen *s in all) {
            NSRect f = s.frame;
            CGFloat dx = MAX(0, MAX(NSMinX(f) - x, x - NSMaxX(f))), dy = MAX(0, MAX(NSMinY(f) - up, up - NSMaxY(f)));
            if (dx + dy < least) {
                least = dx + dy;
                on = s;
            }
        }
        CGPoint to = CGPointMake(x - on.frame.origin.x, up - on.frame.origin.y);
        if (does == GRAB) held = to;
        /* On another display it is there at once. */
        if (cover && !NSEqualRects(cover.frame, on.frame)) take_down(0.12);
        BOOL fresh = cover == nil;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (fresh) put_up(on);
        if (does == GRAB) {
            /* Its end follows at once, and with it the whole way is known. */
            if (fresh) body.position = to;
            [CATransaction commit];
            return;
        }
        CGPoint from = body.presentationLayer ? body.presentationLayer.position : body.position;
        double way = hypot(to.x - from.x, to.y - from.y), takes = 0;
        BOOL still = no_motion();
        [body removeAllAnimations];
        body.position = to;
        if (does == DROP) {
            takes = still ? 0 : 0.34;
            if (!still) {
                through(body, @"position", @[ [NSValue valueWithPoint:from], [NSValue valueWithPoint:held], [NSValue valueWithPoint:to] ], @[ @0, @0.35, @1 ], 0, takes);
                through(body, @"transform.scale", @[ @1, @0.82, @0.82, @1 ], @[ @0, @0.35, @0.92, @1 ], 0, takes);
            }
        } else if (fresh) {
            if (!still) through(body, @"opacity", @[ @0, @1 ], @[ @0, @1 ], 0, 0.1);
        } else if (!still && way > 1) {
            /* A little longer for a long way, and always there before the app has answered. */
            takes = MIN(0.22, 0.1 + way / 8000);
            CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"position"];
            a.fromValue = [NSValue valueWithPoint:from];
            a.toValue = [NSValue valueWithPoint:to];
            a.duration = takes;
            a.timingFunction = eased();
            a.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
            [body addAnimation:a forKey:@"position"];
        }
        /* Amber, as Pilot's orb is when it needs a yes. */
        drop_shape.fillColor = does == ASK ? colour(0.96, 0.65, 0.14, 1) : colour(200.0 / 255, 104.0 / 255, 74.0 / 255, 1);
        [halo removeAllAnimations];
        halo.opacity = does == ASK ? 1 : 0;
        if (does == ASK && !still) {
            CABasicAnimation *breath = [CABasicAnimation animationWithKeyPath:@"opacity"];
            breath.fromValue = @0.25;
            breath.toValue = @1;
            breath.duration = 0.7;
            breath.autoreverses = YES;
            breath.repeatCount = HUGE_VALF;
            [halo addAnimation:breath forKey:@"opacity"];
        }
        if (does == CLICK || does == DOUBLE || does == RIGHT) {
            /* Pressed as it arrives. */
            double at = takes * 0.8;
            if (!still) through(body, @"transform.scale", @[ @1, @0.8, @1 ], @[ @0, @0.35, @1 ], at, 0.2);
            [CATransaction begin];
            ring(to, at);
            [CATransaction commit];
            if (does == DOUBLE) {
                [CATransaction begin];
                ring(to, at + 0.13);
                [CATransaction commit];
            }
        }
        [CATransaction commit];
    }
}

/* Pilot has nothing more to do on the screen. */
void pc_away(void) {
    @autoreleasepool {
        take_down(0.25);
    }
}
