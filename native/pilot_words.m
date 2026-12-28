/* Words in a picture of a window, found by the Mac itself (Vision), so that a mark goes round
   the very words it is about where the Accessibility API has no element for them: a canvas, a
   PDF's scan, a video, a remote desktop. Nothing leaves the Mac, and it is only asked when a
   mark's place isn't known any other way. pilot/canvas.uni is the only caller. Written without
   ARC, as the rest of the native part has no flags. */

#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <Vision/Vision.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

int32_t pw_find(const uint8_t *rgba, int32_t w, int32_t h, const char *want, double px, double py, double *box);

/* How far from words a point may be and still mean them, in lines of their height. */
static const double NEAR = 0.8;

/* Without case, accents and line ends: how words are compared. */
static NSString *plain(NSString *s) {
    NSString *f = [s stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
    return [[f componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
}

static CFTypeRef attribute(AXUIElementRef of, CFStringRef name) {
    CFTypeRef v = NULL;
    return AXUIElementCopyAttributeValue(of, name, &v) == kAXErrorSuccess ? v : NULL;
}

static BOOL is_letter(NSString *s, NSUInteger at) {
    return at < s.length && [NSCharacterSet.alphanumericCharacterSet characterIsMember:[s characterAtIndex:at]];
}

static BOOL bounds_of(AXUIElementRef of, NSRange r, CGRect *out) {
    CFRange range = CFRangeMake(r.location, r.length);
    AXValueRef ask = AXValueCreate(kAXValueTypeCFRange, &range);
    CFTypeRef bounds = NULL;
    AXUIElementCopyParameterizedAttributeValue(of, kAXBoundsForRangeParameterizedAttribute, ask, &bounds);
    CFRelease(ask);
    BOOL ok = bounds && AXValueGetValue(bounds, kAXValueTypeCGRect, out) && out->size.width > 1 && out->size.height > 1;
    if (bounds) CFRelease(bounds);
    return ok;
}

/* Whether the place an app gives for a word is a band over all the lines of its text: Preview's is,
   for a PDF. It has the word's own left and right, and is as high as the whole paragraph. */
static BOOL is_band(AXUIElementRef of, NSString *text, NSRange r, CGRect b, CGRect whole) {
    /* No letters are this much higher than they are wide. */
    double wide = b.size.width / r.length;
    if (b.size.height > wide * 10) return YES;
    /* As high as the text it is in, which has more than one line. */
    double lines = text.length * wide / fmax(1, whole.size.width);
    if (b.size.height > whole.size.height * 0.9 && (lines > 1.3 || [text rangeOfString:@"\n"].location != NSNotFound)) return YES;
    /* A word of the line before or after is at the same height. */
    NSUInteger end = r.location + r.length;
    NSRange after = [text rangeOfString:@"\n" options:0 range:NSMakeRange(end, text.length - end)];
    NSRange before = [text rangeOfString:@"\n" options:NSBackwardsSearch range:NSMakeRange(0, r.location)];
    NSUInteger other = NSNotFound;
    if (after.location != NSNotFound && is_letter(text, after.location + 1)) other = after.location + 1;
    else if (before.location != NSNotFound && before.location > 0 && is_letter(text, before.location - 1)) other = before.location - 1;
    CGRect o = CGRectZero;
    if (other == NSNotFound || !bounds_of(of, NSMakeRange(other, 1), &o)) return NO;
    return fabs(o.origin.y - b.origin.y) < 1 && fabs(o.size.height - b.size.height) < 1;
}

/* Where `want` is in the text at (x, y) of the app `pid`, by asking the app: the first place in
   view, a whole word before a part of one. In points from the top left of the main display, into
   `box` (x, y, width, height): 1, or 0 when the text isn't there or the app can't say. It takes
   some milliseconds, and reads nothing but the text it is asked about. */
int32_t pw_text(int32_t pid, double x, double y, const char *want, double *box) {
    int32_t found = 0;
    @autoreleasepool {
        NSString *said = want ? [NSString stringWithUTF8String:want] : nil;
        if (said.length == 0) return 0;
        AXUIElementRef app = AXUIElementCreateApplication(pid);
        AXUIElementSetMessagingTimeout(app, 0.5);
        AXUIElementRef at = NULL;
        AXUIElementCopyElementAtPosition(app, (float)x, (float)y, &at);
        CFRelease(app);
        /* The element there, or one it is in. */
        for (int up = 0; at && up < 4 && !found; up++) {
            CFTypeRef value = attribute(at, kAXValueAttribute), place = attribute(at, kAXPositionAttribute), size = attribute(at, kAXSizeAttribute);
            CGPoint o = CGPointZero;
            CGSize s = CGSizeZero;
            if (place && size && AXValueGetValue(place, kAXValueTypeCGPoint, &o) && AXValueGetValue(size, kAXValueTypeCGSize, &s) && value && CFGetTypeID(value) == CFStringGetTypeID()) {
                NSString *text = (NSString *)value;
                /* What is in view of it: a document's text is longer than its window. */
                CGRect view = CGRectMake(o.x, o.y, s.width, s.height);
                CFTypeRef seen = attribute(at, kAXVisibleCharacterRangeAttribute);
                CFRange in_view = CFRangeMake(0, text.length);
                if (seen && AXValueGetValue(seen, kAXValueTypeCFRange, &in_view) && in_view.location + in_view.length > (CFIndex)text.length) in_view = CFRangeMake(0, text.length);
                if (seen) CFRelease(seen);
                NSUInteger from = in_view.location, end = in_view.location + in_view.length;
                BOOL whole = NO, banded = NO;
                for (int tries = 0; tries < 200 && !banded && from < end && !whole; tries++) {
                    NSRange r = [text rangeOfString:said options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch range:NSMakeRange(from, end - from)];
                    if (r.location == NSNotFound) break;
                    from = r.location + r.length;
                    BOOL word = !(r.location > 0 && is_letter(text, r.location - 1)) && !is_letter(text, r.location + r.length);
                    if (found && !word) continue;
                    CGRect b = CGRectZero;
                    if (bounds_of(at, r, &b) && CGRectContainsPoint(view, CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b)))) {
                        /* An app that can't say is one that the picture is read of instead. */
                        if (is_band(at, text, r, b, view)) {
                            banded = YES;
                            break;
                        }
                        box[0] = b.origin.x;
                        box[1] = b.origin.y;
                        box[2] = b.size.width;
                        box[3] = b.size.height;
                        found = 1;
                        whole = word;
                    }
                }
            }
            if (value) CFRelease(value);
            if (place) CFRelease(place);
            if (size) CFRelease(size);
            CFTypeRef parent = found ? NULL : attribute(at, kAXParentAttribute);
            CFRelease(at);
            at = (AXUIElementRef)parent;
        }
        if (at) CFRelease(at);
    }
    return found;
}

/* Has the Mac load what it reads words with, which takes half a minute the first time after it
   starts, and not while a mark waits for it: a small picture is read, in a process of its own
   that ends (`pilot --warm-words`). */
void pw_warm(void) {
    static uint8_t blank[200 * 60 * 4];
    memset(blank, 255, sizeof blank);
    double box[4];
    pw_find(blank, 200, 60, "a", -1, -1, box);
}

/* Finds `want` in the picture (`w` by `h` pixels of RGBA), or with no words the line of text at
   (px, py). With both, the `want` nearest to the point. Its box, in pixels from the top left,
   into `box`: 1, or 0 when it isn't there. Takes some tenths of a second; not on the main thread. */
int32_t pw_find(const uint8_t *rgba, int32_t w, int32_t h, const char *want, double px, double py, double *box) {
    if (!rgba || w <= 0 || h <= 0) return 0;
    @autoreleasepool {
        NSData *pixels = [NSData dataWithBytes:rgba length:(size_t)w * h * 4];
        CGDataProviderRef from = CGDataProviderCreateWithCFData((CFDataRef)pixels);
        CGColorSpaceRef colors = CGColorSpaceCreateDeviceRGB();
        CGImageRef image = CGImageCreate(w, h, 8, 32, (size_t)w * 4, colors, (CGBitmapInfo)kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big, from, NULL, false, kCGRenderingIntentDefault);
        CGColorSpaceRelease(colors);
        CGDataProviderRelease(from);
        if (!image) return 0;
        VNRecognizeTextRequest *ask = [[[VNRecognizeTextRequest alloc] init] autorelease];
        ask.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
        /* As written, not as a dictionary would have it: names, file names, buttons. */
        ask.usesLanguageCorrection = NO;
        VNImageRequestHandler *eye = [[[VNImageRequestHandler alloc] initWithCGImage:image options:@{}] autorelease];
        NSError *error = nil;
        BOOL ran = [eye performRequests:@[ ask ] error:&error];
        CGImageRelease(image);
        if (!ran) return 0;
        NSString *said = want ? [NSString stringWithUTF8String:want] : nil;
        NSString *looked = said.length > 0 ? plain(said) : nil;
        BOOL at_point = px >= 0 && py >= 0;
        double best = 1e18;
        int32_t found = 0;
        for (VNRecognizedTextObservation *line in ask.results) {
            VNRecognizedText *text = [line topCandidates:1].firstObject;
            if (!text) continue;
            CGRect at = line.boundingBox;
            double cost = 0;
            if (looked) {
                /* A word of its own before a part of one: "Harbour", and not "Harbourtown". */
                NSString *has = text.string;
                NSRange r = NSMakeRange(NSNotFound, 0);
                BOOL word = NO;
                for (NSUInteger from = 0; from < has.length && !word;) {
                    NSRange n = [has rangeOfString:said options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch range:NSMakeRange(from, has.length - from)];
                    if (n.location == NSNotFound) break;
                    word = !(n.location > 0 && is_letter(has, n.location - 1)) && !is_letter(has, n.location + n.length);
                    if (word || r.location == NSNotFound) r = n;
                    from = n.location + n.length;
                }
                BOOL whole = r.location != NSNotFound;
                if (!whole && [plain(text.string) rangeOfString:looked].location == NSNotFound) continue;
                if (whole) {
                    /* Only the words asked for, of a longer line. */
                    VNRectangleObservation *part = [text boundingBoxForRange:r error:NULL];
                    if (part && part.boundingBox.size.width > 0) at = part.boundingBox;
                }
                /* A line that says just this comes before one that has it among other words. */
                cost = (double)text.string.length - (double)said.length + (whole ? 0 : 20) + (whole && !word ? 1e6 : 0);
            }
            /* Vision counts from the bottom left, in parts of the whole. */
            double x = at.origin.x * w, y = (1 - at.origin.y - at.size.height) * h, bw = at.size.width * w, bh = at.size.height * h;
            if (at_point) {
                double dx = fmax(0, fmax(x - px, px - (x + bw))), dy = fmax(0, fmax(y - py, py - (y + bh)));
                double away = hypot(dx, dy);
                if (!looked && away > bh * NEAR) continue;
                cost = away * 10 + cost;
            }
            if (cost < best) {
                best = cost;
                box[0] = x;
                box[1] = y;
                box[2] = bw;
                box[3] = bh;
                found = 1;
            }
        }
        return found;
    }
}
