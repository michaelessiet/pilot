/* What Pilot draws over the screen, put there: marks in a clear window on each display that has
   any, and a diagram on a sheet of its own that can be dragged and closed. pilot/overlay.uni
   decides what is drawn, where and for how long, in the overlay's process, and calls this on
   its main thread; all places here are in points from the top left of the main display.

   Lines draw themselves, and words come and go, with Core Animation: the window server moves
   them at the display's own rate (120 a second where it can), and nothing here runs meanwhile.
   Written without ARC, as the rest of the native part has no flags. */

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <notify.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* As pilot/overlay.uni numbers them (`kind_number`, `tone_number`). */
enum { LINE, FILL, WASH, CARD, WORDS, PILL, PAPER };
enum { ACCENT, MARKER, INK, SOFT, DARK };

static const CGFloat SHEET_RADIUS = 22;

static NSMutableDictionary<NSNumber *, id> *drawings;
static NSMutableArray *panels;
static id now_drawing;
static int32_t closed;
static double moved_at = -1;
/* The window in front at the last look (`look_in_front`). */
static uint64_t front;
static BOOL front_known;

static double now_ms(void) {
    return CACurrentMediaTime() * 1000;
}

static BOOL still(void) {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

static BOOL has_glass(void) {
    const char *off = getenv("UNI_UI_GLASS");
    return NSClassFromString(@"NSGlassEffectView") && !(off && !strcmp(off, "off"));
}

/* AppKit counts from the bottom of the main display up, and Pilot from its top down. */
static CGFloat main_height(void) {
    NSArray<NSScreen *> *all = NSScreen.screens;
    return all.count > 0 ? all[0].frame.size.height : 900;
}

static NSRect turned(NSRect r) {
    return NSMakeRect(r.origin.x, main_height() - r.origin.y - r.size.height, r.size.width, r.size.height);
}

// ---- Views.

/* Counted from its top, as Pilot counts. */
@interface PilotTopDown : NSView
@end

@implementation PilotTopDown
- (BOOL)isFlipped {
    return YES;
}
@end

/* The lines: a view that holds Core Animation layers and nothing else, counted from its top as
   the rest is. */
@interface PilotLines : PilotTopDown {
@public
    CALayer *under, *over;
}
- (void)straighten;
@end

@implementation PilotLines
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.wantsLayer = YES;
        under = [CALayer layer];
        over = [CALayer layer];
        under.frame = over.frame = CGRectMake(0, 0, frame.size.width, frame.size.height);
        [self.layer addSublayer:under];
        [self.layer addSublayer:over];
    }
    return self;
}
/* Layers count from the bottom unless something they are in is flipped, which AppKit does for a
   view like this one when it puts it on the screen. Whichever it did, these count from the top. */
- (void)straighten {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CALayer *l in @[ under, over ]) {
        if (!l.contentsAreFlipped) l.geometryFlipped = !l.geometryFlipped;
    }
    [CATransaction commit];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self straighten];
}
- (void)layout {
    [super layout];
    [self straighten];
}
- (NSView *)hitTest:(NSPoint)point {
    (void)point;
    return nil;
}
@end

/* A sheet's content: the mouse drags the sheet from anywhere on it but its button. */
@interface PilotSheetView : PilotTopDown
@end

@implementation PilotSheetView
- (NSView *)hitTest:(NSPoint)point {
    NSView *v = [super hitTest:point];
    if (!v) return nil;
    return [v isKindOfClass:[NSButton class]] ? v : self;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}
- (void)mouseDown:(NSEvent *)event {
    [self.window performWindowDragWithEvent:event];
}
@end

@interface PilotSheetButton : NSButton
@end

@implementation PilotSheetButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}
@end

// ---- One drawing: a mark, or the diagram.

@interface PilotDrawing : NSObject {
@public
    /* The diagram's sheet; nil for a mark, whose views are in its display's window. */
    NSPanel *sheet;
    NSView *holder;
    PilotLines *lines;
    /* A picture's paper: its shapes are in it, and cut at its edge. */
    CALayer *paper;
    NSPoint origin;
    double began;
}
- (void)close:(id)sender;
@end

@implementation PilotDrawing
- (void)close:(id)sender {
    (void)sender;
    closed = 1;
}
- (void)dealloc {
    [holder release];
    [lines release];
    [sheet release];
    [super dealloc];
}
@end

static NSPanel *clear_panel(NSRect frame) {
    NSPanel *p = [[NSPanel alloc] initWithContentRect:frame
                                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                              backing:NSBackingStoreBuffered
                                                defer:NO];
    p.releasedWhenClosed = NO;
    p.opaque = NO;
    p.backgroundColor = NSColor.clearColor;
    p.hidesOnDeactivate = NO;
    p.becomesKeyOnlyIfNeeded = YES;
    p.animationBehavior = NSWindowAnimationBehaviorNone;
    return p;
}

/* The window marks are in on the display that has the point, made when it is first needed. */
static NSPanel *panel_at(NSPoint at) {
    NSScreen *on = nil;
    CGFloat least = 1e12;
    for (NSScreen *s in NSScreen.screens) {
        NSRect f = turned(s.frame);
        CGFloat dx = MAX(0, MAX(NSMinX(f) - at.x, at.x - NSMaxX(f))), dy = MAX(0, MAX(NSMinY(f) - at.y, at.y - NSMaxY(f)));
        if (dx + dy < least) {
            least = dx + dy;
            on = s;
        }
    }
    if (!on) return nil;
    for (NSPanel *p in panels) {
        if (NSEqualRects(p.frame, on.frame)) return p;
    }
    NSPanel *p = clear_panel(on.frame);
    p.hasShadow = NO;
    p.ignoresMouseEvents = YES;
    p.level = NSScreenSaverWindowLevel;
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorFullScreenAuxiliary;
    PilotTopDown *content = [[PilotTopDown alloc] initWithFrame:NSMakeRect(0, 0, on.frame.size.width, on.frame.size.height)];
    content.wantsLayer = YES;
    p.contentView = content;
    [content release];
    [p orderFrontRegardless];
    [panels addObject:p];
    [p release];
    return p;
}

/* Displays came, went or changed size: windows that cover none are made again when needed. */
static void screens_changed(void) {
    for (NSPanel *p in [[panels copy] autorelease]) {
        BOOL fits = NO;
        for (NSScreen *s in NSScreen.screens) {
            if (NSEqualRects(p.frame, s.frame)) fits = YES;
        }
        if (!fits) {
            [p orderOut:nil];
            [panels removeObject:p];
        }
    }
}

/* The agent's process: the overlay's parent, or this one. A test has both in one process. */
static pid_t agent_pid;

/* Called once, on the main thread, when the overlay starts. */
void pd_open(void) {
    agent_pid = getppid();
    drawings = [[NSMutableDictionary alloc] init];
    panels = [[NSMutableArray alloc] init];
    NSNotificationCenter *spaces = NSWorkspace.sharedWorkspace.notificationCenter;
    [spaces addObserverForName:NSWorkspaceActiveSpaceDidChangeNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *n) {
                        (void)n;
                        moved_at = now_ms();
                    }];
    [spaces addObserverForName:NSWorkspaceDidActivateApplicationNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *n) {
                        NSRunningApplication *a = n.userInfo[NSWorkspaceApplicationKey];
                        /* Pilot's own chat coming forward leaves what is under the marks where it was. */
                        if (![a.bundleIdentifier isEqualToString:NSBundle.mainBundle.bundleIdentifier]) moved_at = now_ms();
                    }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) {
                                                    (void)n;
                                                    screens_changed();
                                                }];
}

/* Each display, eight numbers: all of it (x, y, width, height), then the part that windows may
   use. The main one, where Pilot's coordinates start, comes first. How many there are. */
int32_t pd_displays(double *out, int32_t cap) {
    int32_t n = 0;
    for (NSScreen *s in NSScreen.screens) {
        if (n >= cap) break;
        NSRect all = turned(s.frame), free = turned(s.visibleFrame);
        double *o = out + n * 8;
        o[0] = all.origin.x;
        o[1] = all.origin.y;
        o[2] = all.size.width;
        o[3] = all.size.height;
        o[4] = free.origin.x;
        o[5] = free.origin.y;
        o[6] = free.size.width;
        o[7] = free.size.height;
        n++;
    }
    return n;
}

// ---- Words.

static NSAttributedString *words(const char *text, double size, int32_t bold, NSColor *color) {
    NSMutableParagraphStyle *middle = [[[NSMutableParagraphStyle alloc] init] autorelease];
    middle.alignment = NSTextAlignmentCenter;
    NSString *t = [NSString stringWithUTF8String:text];
    return [[[NSAttributedString alloc] initWithString:(t ? t : @"")
                                            attributes:@{
                                                NSFontAttributeName : [NSFont systemFontOfSize:size weight:bold ? NSFontWeightSemibold : NSFontWeightRegular],
                                                NSForegroundColorAttributeName : color,
                                                NSParagraphStyleAttributeName : middle
                                            }] autorelease];
}

/* How large words are, wrapped at `most`, into `out` (width, height). */
void pd_measure(const char *text, double size, int32_t bold, double most, double *out) {
    @autoreleasepool {
        NSAttributedString *s = words(text, size, bold, NSColor.labelColor);
        NSRect r = [s boundingRectWithSize:NSMakeSize(most, 10000) options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading];
        out[0] = ceil(r.size.width) + 1;
        out[1] = ceil(r.size.height);
    }
}

/* Draws its words in the middle of itself. */
@interface PilotWords : PilotTopDown {
@public
    NSAttributedString *text;
    CGFloat inset;
}
@end

@implementation PilotWords
- (void)dealloc {
    [text release];
    [super dealloc];
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSRect room = NSInsetRect(self.bounds, inset, 0);
    NSStringDrawingOptions how = NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading;
    CGFloat h = ceil([text boundingRectWithSize:NSMakeSize(room.size.width, 10000) options:how].size.height);
    [text drawWithRect:NSMakeRect(room.origin.x, room.origin.y + (room.size.height - h) / 2, room.size.width, h) options:how];
}
/* What it says, for VoiceOver. */
- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityStaticTextRole;
}
- (id)accessibilityValue {
    return text.string;
}
@end

// ---- Colours.

static NSColor *rgb(double r, double g, double b, double a) {
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a];
}

static NSColor *color_of(int32_t tone) {
    switch (tone) {
    case ACCENT: return rgb(200.0 / 255, 104.0 / 255, 74.0 / 255, 1);
    case MARKER: return rgb(1, 0.84, 0.04, 0.42);
    case INK: return NSColor.labelColor;
    case SOFT: return NSColor.secondaryLabelColor;
    default: return rgb(0.105, 0.098, 0.092, 0.92);
    }
}

/* A colour as Core Animation takes it, for the look (light or dark) that `view` has. */
static CGColorRef cg(NSColor *c, NSView *view) {
    __block CGColorRef out = NULL;
    [view.effectiveAppearance performAsCurrentDrawingAppearance:^{
        out = CGColorRetain(c.CGColor);
    }];
    return (CGColorRef)[(id)out autorelease];
}

static BOOL is_dark(NSView *view) {
    NSAppearanceName best = [view.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
    return [best isEqualToString:NSAppearanceNameDarkAqua];
}

// ---- Moving.

/* Has `layer` change `key` from `from` to what it is, `after` ms after its drawing began. */
static void change(CALayer *layer, NSString *key, double from, double to, PilotDrawing *d, int32_t after, int32_t takes) {
    if (takes <= 0 || still()) return;
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:key];
    a.fromValue = @(from);
    a.toValue = @(to);
    a.beginTime = [layer convertTime:d->began + after / 1000.0 fromLayer:nil];
    a.duration = takes / 1000.0;
    /* Until its turn comes it is as it starts: not there. */
    a.fillMode = kCAFillModeBackwards;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    a.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
    [layer addAnimation:a forKey:key];
}

/* The same for a view: it appears. */
static void appear(NSView *view, PilotDrawing *d, int32_t after, int32_t takes) {
    view.wantsLayer = YES;
    if (takes <= 0 || still()) return;
    view.alphaValue = 0;
    double wait = d->began + after / 1000.0 - CACurrentMediaTime();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(0, wait) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
            c.duration = takes / 1000.0;
            view.animator.alphaValue = 1;
        } completionHandler:nil];
    });
}

// ---- Drawing.

/* With no mark left, the clear windows go too: nothing is over the screen that shows nothing. */
static void tidy(void) {
    for (PilotDrawing *d in drawings.allValues) {
        if (!d->sheet) return;
    }
    for (NSPanel *p in panels) [p orderOut:nil];
    [panels removeAllObjects];
}

static void take_away(PilotDrawing *d, int32_t ms) {
    NSPanel *sheet = [[d->sheet retain] autorelease];
    NSView *holder = [[d->holder retain] autorelease];
    void (^gone)(void) = ^{
        if (sheet) [sheet orderOut:nil];
        [holder removeFromSuperview];
    };
    if (ms <= 0 || still()) {
        gone();
        return;
    }
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
        c.duration = ms / 1000.0;
        if (sheet) sheet.animator.alphaValue = 0;
        else holder.animator.alphaValue = 0;
    } completionHandler:gone];
}

void pd_remove(int64_t id_, int32_t ms) {
    PilotDrawing *d = drawings[@(id_)];
    if (!d) return;
    [[d retain] autorelease];
    [drawings removeObjectForKey:@(id_)];
    take_away(d, ms);
    if (!d->sheet) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(ms + 50) * 1000000), dispatch_get_main_queue(), ^{
            tidy();
        });
    }
}

/* The sheet's back: Liquid Glass where the system has it, tinted so that words read on it over
   anything, and a menu's material before macOS 26. */
static NSView *sheet_back(NSView *content) {
    if (has_glass()) {
        NSView *g = [[[NSClassFromString(@"NSGlassEffectView") alloc] initWithFrame:content.frame] autorelease];
        [g setValue:@(SHEET_RADIUS) forKey:@"cornerRadius"];
        [g setValue:[NSColor.windowBackgroundColor colorWithAlphaComponent:0.62] forKey:@"tintColor"];
        /* The glass lightens over a white page whatever its tint: in a dark look, white words on it
           read only with a shade of the window's own colour under them. */
        content.wantsLayer = YES;
        content.layer.cornerRadius = SHEET_RADIUS;
        content.layer.cornerCurve = kCACornerCurveContinuous;
        content.layer.backgroundColor = cg([NSColor.windowBackgroundColor colorWithAlphaComponent:0.5], content);
        [g setValue:content forKey:@"contentView"];
        return g;
    }
    NSVisualEffectView *v = [[[NSVisualEffectView alloc] initWithFrame:content.frame] autorelease];
    v.material = NSVisualEffectMaterialPopover;
    v.state = NSVisualEffectStateActive;
    v.wantsLayer = YES;
    v.layer.cornerRadius = SHEET_RADIUS;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.masksToBounds = YES;
    [v addSubview:content];
    return v;
}

static void add_close(PilotDrawing *d, NSView *content) {
    NSImage *x = [NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Close the diagram"];
    PilotSheetButton *b = [PilotSheetButton buttonWithImage:x target:d action:@selector(close:)];
    b.bordered = NO;
    b.imagePosition = NSImageOnly;
    b.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightSemibold];
    b.contentTintColor = NSColor.secondaryLabelColor;
    b.toolTip = @"Close";
    b.frame = NSMakeRect(content.bounds.size.width - 34, 10, 24, 24);
    b.autoresizingMask = NSViewMinXMargin | NSViewMaxYMargin;
    [content addSubview:b];
}

/* Starts a drawing, in place of the one with its id: on a sheet at (x, y), `w` by `h`, whose
   pieces count from its own top left, or (`sheet` 0) over the display its first piece is on. The
   pieces follow, then `pd_end`. */
void pd_begin(int64_t id_, int32_t sheet, double x, double y, double w, double h) {
    PilotDrawing *old = [[drawings[@(id_)] retain] autorelease];
    PilotDrawing *d = [[[PilotDrawing alloc] init] autorelease];
    d->began = CACurrentMediaTime();
    if (sheet) {
        closed = 0;
        NSRect frame = turned(NSMakeRect(x, y, w, h));
        NSRect inside = NSMakeRect(0, 0, w, h);
        /* Changed, it is the same window: it grows or shrinks to its new size where it is. */
        BOOL kept = old && old->sheet;
        d->sheet = kept ? [old->sheet retain] : clear_panel(frame);
        PilotSheetView *content = [[PilotSheetView alloc] initWithFrame:inside];
        d->holder = content;
        d->lines = [[PilotLines alloc] initWithFrame:inside];
        [content addSubview:d->lines];
        d->sheet.contentView = sheet_back(content);
        [d->sheet setFrame:frame display:YES animate:NO];
        if (!kept) {
            d->sheet.hasShadow = YES;
            /* Said outright, or a click on a see-through part of the glass goes to what is under it. */
            d->sheet.ignoresMouseEvents = NO;
            d->sheet.level = NSFloatingWindowLevel;
            d->sheet.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorFullScreenAuxiliary;
            d->sheet.title = @"Diagram";
            d->sheet.alphaValue = still() ? 1 : 0;
            [d->sheet orderFrontRegardless];
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
                c.duration = 0.16;
                d->sheet.animator.alphaValue = 1;
            } completionHandler:nil];
        } else {
            d->sheet.alphaValue = 1;
        }
        [d->sheet invalidateShadow];
        add_close(d, content);
    } else if (old) {
        take_away(old, 0);
    }
    drawings[@(id_)] = d;
    now_drawing = d;
}

/* A path from its start and then three points for each curve. */
static CGPathRef path_of(const double *p, int32_t n, NSPoint o) {
    CGMutablePathRef path = CGPathCreateMutable();
    if (n > 0) CGPathMoveToPoint(path, NULL, p[0] - o.x, p[1] - o.y);
    for (int32_t i = 1; i + 2 < n; i += 3) {
        const double *q = p + i * 2;
        CGPathAddCurveToPoint(path, NULL, q[0] - o.x, q[1] - o.y, q[2] - o.x, q[3] - o.y, q[4] - o.x, q[5] - o.y);
    }
    return (CGPathRef)[(id)path autorelease];
}

static CAShapeLayer *shape(CGPathRef path, CGColorRef stroke, CGFloat width, CGColorRef fill) {
    CAShapeLayer *l = [CAShapeLayer layer];
    l.path = path;
    l.strokeColor = stroke;
    l.fillColor = fill;
    l.lineWidth = width;
    l.lineCap = kCALineCapRound;
    l.lineJoin = kCALineJoinRound;
    l.contentsScale = 2;
    return l;
}

/* Words on a pill: glass where the system has it, the pill's own colour before. */
static NSView *pill(NSRect frame, int32_t tone, PilotWords *inside) {
    CGFloat radius = MIN(frame.size.height / 2, 15);
    NSColor *fill = color_of(tone);
    if (has_glass()) {
        NSView *g = [[[NSClassFromString(@"NSGlassEffectView") alloc] initWithFrame:frame] autorelease];
        [g setValue:@(radius) forKey:@"cornerRadius"];
        /* Tinted well, for white words over a white page. */
        [g setValue:[fill colorWithAlphaComponent:tone == ACCENT ? 0.86 : 0.72] forKey:@"tintColor"];
        [g setValue:inside forKey:@"contentView"];
        return g;
    }
    PilotTopDown *v = [[[PilotTopDown alloc] initWithFrame:frame] autorelease];
    v.wantsLayer = YES;
    v.layer.backgroundColor = fill.CGColor;
    v.layer.cornerRadius = radius;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.shadowOpacity = 0.3;
    v.layer.shadowRadius = 5;
    v.layer.shadowOffset = CGSizeMake(0, 2);
    [v addSubview:inside];
    return v;
}

/* One piece of the drawing begun: `path` has `points` points, `frame` is x, y, width, height. */
void pd_piece(int32_t kind, int32_t tone, const double *path, int32_t points, const double *frame, double size, const char *text, int32_t bold, int32_t after, int32_t takes) {
    PilotDrawing *d = now_drawing;
    if (!d) return;
    @autoreleasepool {
        if (!d->holder) {
            /* A mark is over the display its first piece is on. */
            NSPoint at = kind == LINE || kind == FILL ? NSMakePoint(path[0], path[1]) : NSMakePoint(frame[0] + frame[2] / 2, frame[1] + frame[3] / 2);
            NSPanel *p = panel_at(at);
            if (!p) return;
            NSRect on = turned(p.frame);
            d->origin = on.origin;
            PilotTopDown *holder = [[PilotTopDown alloc] initWithFrame:NSMakeRect(0, 0, on.size.width, on.size.height)];
            holder.wantsLayer = YES;
            d->holder = holder;
            d->lines = [[PilotLines alloc] initWithFrame:holder.bounds];
            [holder addSubview:d->lines];
            [p.contentView addSubview:holder];
        }
        NSRect r = NSMakeRect(frame[0] - d->origin.x, frame[1] - d->origin.y, frame[2], frame[3]);
        NSView *look = d->sheet ? d->sheet.contentView : d->holder;
        /* Added without the small changes Core Animation makes by itself. */
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        switch (kind) {
        case LINE: {
            CGPathRef p = path_of(path, points, d->origin);
            if (tone == ACCENT) {
                /* A white edge, so that it stands out from what is behind it, whatever that is. */
                CAShapeLayer *edge = shape(p, rgb(1, 1, 1, 0.92).CGColor, size + 3, NULL);
                [d->lines->under addSublayer:edge];
                change(edge, @"strokeEnd", 0, 1, d, after, takes);
            }
            CAShapeLayer *l = shape(p, cg(tone == INK ? [NSColor.labelColor colorWithAlphaComponent:0.75] : color_of(tone), look), size, NULL);
            [d->lines->over addSublayer:l];
            change(l, @"strokeEnd", 0, 1, d, after, takes);
            break;
        }
        case FILL: {
            CGPathRef p = path_of(path, points, d->origin);
            CGColorRef c = cg(tone == INK ? [NSColor.labelColor colorWithAlphaComponent:0.85] : color_of(tone), look);
            if (tone == ACCENT) {
                CAShapeLayer *edge = shape(p, rgb(1, 1, 1, 0.92).CGColor, 4, NULL);
                [d->lines->under addSublayer:edge];
                change(edge, @"opacity", 0, 1, d, after, takes);
            }
            CAShapeLayer *l = shape(p, c, 1, c);
            [d->lines->over addSublayer:l];
            change(l, @"opacity", 0, 1, d, after, takes);
            break;
        }
        case WASH: {
            /* A marker's stroke: a line as wide as the words are high. */
            CGMutablePathRef line = CGPathCreateMutable();
            CGPathMoveToPoint(line, NULL, NSMinX(r), NSMidY(r));
            CGPathAddLineToPoint(line, NULL, NSMaxX(r), NSMidY(r));
            CAShapeLayer *l = shape(line, color_of(tone).CGColor, r.size.height, NULL);
            l.lineCap = kCALineCapButt;
            CGPathRelease(line);
            [d->lines->under addSublayer:l];
            change(l, @"strokeEnd", 0, 1, d, after, takes);
            break;
        }
        case CARD: {
            BOOL dark = is_dark(look);
            CALayer *l = [CALayer layer];
            l.frame = r;
            l.cornerRadius = 10;
            l.cornerCurve = kCACornerCurveContinuous;
            l.backgroundColor = (dark ? rgb(1, 1, 1, 0.12) : rgb(1, 1, 1, 0.82)).CGColor;
            l.borderWidth = 1;
            l.borderColor = (dark ? rgb(1, 1, 1, 0.16) : rgb(0, 0, 0, 0.1)).CGColor;
            [d->lines->under addSublayer:l];
            change(l, @"opacity", 0, 1, d, after, takes);
            change(l, @"transform.scale", 0.94, 1, d, after, takes);
            break;
        }
        case PAPER: {
            /* White in a dark look too: the picture's colours were chosen for it. */
            CALayer *l = [CALayer layer];
            l.frame = r;
            /* What is in it counts from the sheet's corner, as all else does. */
            l.bounds = r;
            l.cornerRadius = 12;
            l.cornerCurve = kCACornerCurveContinuous;
            l.masksToBounds = YES;
            l.backgroundColor = rgb(1, 1, 1, 0.96).CGColor;
            [d->lines->over addSublayer:l];
            d->paper = l;
            break;
        }
        default: {
            PilotWords *w = [[[PilotWords alloc] initWithFrame:kind == PILL ? NSMakeRect(0, 0, r.size.width, r.size.height) : r] autorelease];
            BOOL on_pill = kind == PILL && tone != SOFT;
            w->text = [words(text, size, bold, on_pill ? NSColor.whiteColor : color_of(tone)) retain];
            /* Plain words are laid out as wide as `pd_measure` says: any inset would wrap their last word. */
            w->inset = on_pill ? 8 : kind == PILL ? 2 : 0;
            NSView *v = w;
            if (on_pill) {
                v = pill(r, tone, w);
            } else if (kind == PILL) {
                /* An arrow's words, on the sheet: the line stops behind them. */
                PilotTopDown *back = [[[PilotTopDown alloc] initWithFrame:r] autorelease];
                back.wantsLayer = YES;
                back.layer.backgroundColor = cg([NSColor.windowBackgroundColor colorWithAlphaComponent:1], look);
                back.layer.cornerRadius = MIN(r.size.height / 2, 9);
                [back addSubview:w];
                v = back;
            }
            /* Under the sheet's button. */
            [d->holder addSubview:v positioned:NSWindowAbove relativeTo:d->lines];
            appear(v, d, after, takes);
            break;
        }
        }
        [CATransaction commit];
    }
}

/* Goes on with the drawing that has this id: what follows is added to it, from now. */
void pd_more(int64_t id_) {
    now_drawing = drawings[@(id_)];
    if (now_drawing) ((PilotDrawing *)now_drawing)->began = CACurrentMediaTime();
}

static void finish(CALayer *l) {
    [l removeAllAnimations];
    for (CALayer *s in l.sublayers) finish(s);
}

/* All that is still being drawn is there at once, whole. When "stop" is said, so that no shape is
   left as it was that moment; and after the last stroke, in case the screen stopped showing the
   steps before their end (seen on a Mac: a fill that stood half faded for as long as the picture
   did). */
void pd_settle(void) {
    @autoreleasepool {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        for (PilotDrawing *d in drawings.allValues) {
            if (!d->holder) continue;
            finish(d->lines->under);
            finish(d->lines->over);
            /* A change of its own, which has the whole of it shown again. */
            d->lines->over.zPosition = d->lines->over.zPosition > 0 ? 0 : 1;
            [NSAnimationContext beginGrouping];
            NSAnimationContext.currentContext.duration = 0;
            for (NSView *v in d->holder.subviews) {
                if (v.alphaValue < 1) v.animator.alphaValue = 1;
            }
            [NSAnimationContext endGrouping];
        }
        [CATransaction commit];
        [CATransaction flush];
    }
}

/* One shape of a picture. `path` holds its lines one after the other, `lens` how many points each
   has (a start, then three for each curve). `look`: the line's colour (red, green, blue, alpha),
   the fill's, how wide the line is, 1 where a line in another is a hole, and how high words
   are. With `text`, those words, in the frame `path` gives (x, y, width, height). */
void pd_ink(const double *path, const int32_t *lens, int32_t lines, const double *look, const char *text, int32_t after, int32_t takes) {
    PilotDrawing *d = now_drawing;
    if (!d || !d->paper) return;
    @autoreleasepool {
        NSColor *line = rgb(look[0], look[1], look[2], look[3]), *fill = rgb(look[4], look[5], look[6], look[7]);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (text && *text) {
            PilotWords *w = [[[PilotWords alloc] initWithFrame:NSMakeRect(path[0], path[1], path[2], path[3])] autorelease];
            w->text = [words(text, look[10], 0, fill) retain];
            [d->holder addSubview:w positioned:NSWindowAbove relativeTo:d->lines];
            appear(w, d, after, takes);
        } else {
            CGMutablePathRef p = CGPathCreateMutable();
            const double *q = path;
            for (int32_t i = 0; i < lines; i++) {
                int32_t n = lens[i];
                CGPathAddPath(p, NULL, path_of(q, n, NSZeroPoint));
                if (n > 1 && fabs(q[0] - q[n * 2 - 2]) < 0.01 && fabs(q[1] - q[n * 2 - 1]) < 0.01) CGPathCloseSubpath(p);
                q += n * 2;
            }
            if (look[7] > 0) {
                /* Filled as the pen comes round. */
                CAShapeLayer *l = shape(p, NULL, 0, fill.CGColor);
                l.fillRule = look[9] > 0 ? kCAFillRuleEvenOdd : kCAFillRuleNonZero;
                [d->paper addSublayer:l];
                change(l, @"opacity", 0, 1, d, after + takes / 2, takes / 2 + 60);
            }
            BOOL lined = look[3] > 0;
            /* A shape without a line is drawn by hand too: its edge first, in its own colour. */
            CAShapeLayer *l = shape(p, (lined ? line : fill).CGColor, lined ? look[8] : 1, NULL);
            [d->paper addSublayer:l];
            change(l, @"strokeEnd", 0, 1, d, after, takes);
            CGPathRelease(p);
        }
        [CATransaction commit];
    }
}

void pd_end(void) {
    PilotLines *lines = now_drawing ? ((PilotDrawing *)now_drawing)->lines : nil;
    now_drawing = nil;
    if (!lines) return;
    [lines straighten];
    /* Again once it has been on the screen, when AppKit has settled the layers it is in. */
    dispatch_async(dispatch_get_main_queue(), ^{
        [lines straighten];
    });
}

/* Moves the sheet's top left to (x, y). */
void pd_move(int64_t id_, double x, double y) {
    PilotDrawing *d = drawings[@(id_)];
    if (!d || !d->sheet) return;
    NSRect to = d->sheet.frame;
    to.origin = turned(NSMakeRect(x, y, to.size.width, to.size.height)).origin;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
        c.duration = still() ? 0 : 0.28;
        c.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [d->sheet.animator setFrame:to display:YES];
    } completionHandler:nil];
}

/* Where the sheet is now, into `out` (x, y, width, height); 0 when there is none. */
int32_t pd_place(int64_t id_, double *out) {
    PilotDrawing *d = drawings[@(id_)];
    if (!d || !d->sheet) return 0;
    NSRect r = turned(d->sheet.frame);
    out[0] = r.origin.x;
    out[1] = r.origin.y;
    out[2] = r.size.width;
    out[3] = r.size.height;
    return 1;
}

/* Whether the person closed the sheet since this was last asked. */
int32_t pd_closed(void) {
    int32_t was = closed;
    closed = 0;
    return was;
}

static double ago_ms(CGEventType type) {
    return CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, type) * 1000;
}

/* The window in front that isn't Pilot's, and where it is, as one number. A tiling window manager
   (AeroSpace) moves windows off the screen to change its workspace, and tells nobody. */
static uint64_t front_window(void) {
    uint64_t it = 0;
    CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    if (!list) return 0;
    for (NSDictionary *w in (NSArray *)list) {
        pid_t pid = [w[(NSString *)kCGWindowOwnerPID] intValue];
        if ([w[(NSString *)kCGWindowLayer] intValue] != 0 || pid == getpid() || pid == getppid()) continue;
        CGRect r = CGRectZero;
        CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)w[(NSString *)kCGWindowBounds], &r);
        it = [w[(NSString *)kCGWindowNumber] unsignedLongLongValue];
        for (int i = 0; i < 4; i++) it = it * 1000003 + (uint64_t)(int64_t)(i == 0 ? r.origin.x : i == 1 ? r.origin.y : i == 2 ? r.size.width : r.size.height);
        break;
    }
    CFRelease(list);
    return it;
}

/* While a mark is up, whether the window in front is another one or has moved since the last look. */
static void look_in_front(void) {
    BOOL marks = NO;
    for (PilotDrawing *d in drawings.allValues) marks |= d->sheet == nil;
    if (!marks) {
        front_known = NO;
        return;
    }
    uint64_t now = front_window();
    if (front_known && now != front) moved_at = now_ms();
    front = now;
    front_known = YES;
}

/* How long ago what is under the marks last moved on, in ms: a click, a scroll, another app or
   Space, another window in front. Asking when the last click was needs no permission, and says
   nothing of where. */
double pd_moved_ms(void) {
    look_in_front();
    double least = moved_at < 0 ? 1e12 : now_ms() - moved_at;
    least = MIN(least, ago_ms(kCGEventLeftMouseDown));
    least = MIN(least, ago_ms(kCGEventRightMouseDown));
    least = MIN(least, ago_ms(kCGEventScrollWheel));
    return least;
}

// ---- Between the agent's process and the overlay's: whether the pen draws, and that it is to stop.

/* Two numbers that macOS keeps by name (notify(3)), so that either side is told at once, whatever
   its other threads are busy with. Named by the agent's process, so that two Pilots don't stop each
   other's. */
static int noted(const char *what) {
    char name[80];
    snprintf(name, sizeof name, "dev.uni.examples.pilot.%s.%d", what, (int)(agent_pid ? agent_pid : getpid()));
    int token = -1;
    return notify_register_check(name, &token) == NOTIFY_STATUS_OK ? token : -1;
}

static double noted_ms(int token) {
    uint64_t ms = 0;
    return token >= 0 && notify_get_state(token, &ms) == NOTIFY_STATUS_OK ? (double)ms : 0;
}

/* How long the overlay's word that it draws holds, in ms: it says so every tenth of a second. */
static const double PEN_WORD_MS = 400;

/* In the overlay: the pen draws a picture now, or doesn't. */
void pd_pen(int32_t draws) {
    static int token = -2;
    if (token == -2) token = noted("pen");
    if (token >= 0) notify_set_state(token, draws ? (uint64_t)(now_ms() + PEN_WORD_MS) : 0);
}

/* In the overlay: whether the pen was told to stop since this was last asked. */
int32_t pd_escaped(void) {
    static int token = -2;
    static double seen;
    if (token == -2) token = noted("stop");
    double at = noted_ms(token);
    if (at <= seen) return 0;
    seen = at;
    /* Not one from before this picture: it is asked for only while something is drawn. */
    return now_ms() - at < 1000;
}

/* In the agent: whether the pen draws. */
int32_t pd_pen_draws(void) {
    static int token = -2;
    if (token == -2) token = noted("pen");
    return noted_ms(token) > now_ms();
}

/* In the agent: the pen stops, if it draws. */
void pd_stop_pen(void) {
    static int token = -2;
    if (token == -2) token = noted("stop");
    if (token >= 0) notify_set_state(token, (uint64_t)now_ms());
}

// ---- In the agent's process: Esc, wherever it is pressed.

void pv_escape_pressed(double ago_ms, const char *where);

/* Has every Esc told to `pv_escape_pressed`, by AppKit: one in a window of Pilot's, which needs no
   permission, and one in another app, which needs Accessibility, as all of Pilot does. Whether a
   key is down (`CGEventSourceKeyState`) can also be asked, but in two tests a Pilot with
   Accessibility was told it wasn't. Asked every second until both are there, as the user may allow
   Pilot while it runs; 1 when they are. The key goes on to where it was meant. */
int32_t pd_watch_escape(void) {
    static volatile int32_t here, elsewhere, asked;
    if (here && elsewhere) return 1;
    if (asked) return 0;
    asked = 1;
    dispatch_async(dispatch_get_main_queue(), ^{
        void (^note)(NSEvent *, const char *) = ^(NSEvent *e, const char *where) {
            if (e.keyCode != 53 || e.isARepeat) return;
            double ago = (NSProcessInfo.processInfo.systemUptime - e.timestamp) * 1000;
            /* A press that a program posts may have no time. */
            pv_escape_pressed(ago > 0 && ago < 5000 ? ago : 0, where);
        };
        if (NSApp && !here) {
            [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e) {
                note(e, "a window of Pilot's");
                return e;
            }];
            here = 1;
        }
        if (NSApp && !elsewhere && AXIsProcessTrusted()) {
            [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^(NSEvent *e) {
                note(e, "another app");
            }];
            elsewhere = 1;
        }
        asked = 0;
    });
    return 0;
}

/* A line for the agent. */
void pd_say(const char *line) {
    fputs(line, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

// ---- In the agent's process, for a guide that waits for the person to do a step.

/* When the person last pressed the mouse and a key, in ms ago, and where the pointer is, into
   `out` (four numbers). */
void pd_hand(double *out) {
    out[0] = ago_ms(kCGEventLeftMouseDown);
    out[1] = ago_ms(kCGEventKeyDown);
    CGEventRef e = CGEventCreate(NULL);
    CGPoint at = e ? CGEventGetLocation(e) : CGPointZero;
    if (e) CFRelease(e);
    out[2] = at.x;
    out[3] = at.y;
}
