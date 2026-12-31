/* Words in a picture of a window, found by the Mac itself (Vision), so that a mark goes round
   the very words it is about where the Accessibility API has no element for them: a canvas, a
   PDF's scan, a video, a remote desktop. Nothing leaves the Mac, and it is only asked when a
   mark's place isn't known any other way, or for a list of all that can be clicked in a picture
   (`pw_all`). pilot/canvas.uni and pilot/stream.uni call it. Written without
   ARC, as the rest of the native part has no flags. */

#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <Vision/Vision.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

int32_t pw_find(const uint8_t *rgba, int32_t w, int32_t h, const char *want, double px, double py, int32_t letters, double *box);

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

static BOOL bounds_once(AXUIElementRef of, NSRange r, CGRect *out) {
    CFRange range = CFRangeMake(r.location, r.length);
    AXValueRef ask = AXValueCreate(kAXValueTypeCFRange, &range);
    CFTypeRef bounds = NULL;
    AXUIElementCopyParameterizedAttributeValue(of, kAXBoundsForRangeParameterizedAttribute, ask, &bounds);
    CFRelease(ask);
    BOOL ok = bounds && AXValueGetValue(bounds, kAXValueTypeCGRect, out) && out->size.width > 1 && out->size.height > 1;
    if (bounds) CFRelease(bounds);
    return ok;
}

/* Where a range of the text is. One that goes over several lines (a table's row, whose cells are
   lines of its text) is as large as all its lines. */
static BOOL bounds_of(AXUIElementRef of, NSString *text, NSRange r, CGRect *out) {
    BOOL any = NO;
    NSUInteger from = r.location, end = r.location + r.length;
    while (from < end) {
        NSRange stop = [text rangeOfString:@"\n" options:0 range:NSMakeRange(from, end - from)];
        NSUInteger to = stop.location == NSNotFound ? end : stop.location;
        CGRect part = CGRectZero;
        if (to > from && bounds_once(of, NSMakeRange(from, to - from), &part)) {
            *out = any ? CGRectUnion(*out, part) : part;
            any = YES;
        }
        from = to + 1;
    }
    return any;
}

/* Whether the line of the text that starts at `at` is given the same height and place as `b`. */
static BOOL same_band(AXUIElementRef of, NSString *text, NSUInteger at, CGRect b) {
    CGRect o = CGRectZero;
    if (!is_letter(text, at) || !bounds_once(of, NSMakeRange(at, 1), &o)) return NO;
    return fabs(o.origin.y - b.origin.y) < 1 && fabs(o.size.height - b.size.height) < 1;
}

static const int MOST_LINES = 150;

/* Which of the places of a word is meant: the first (0), the first in the text rather than in a
   heading (1), or the first in a heading (2). Told by the letters: the same word is wider there. */
enum { ANY_LETTERS, TEXT_LETTERS, HEADING_LETTERS };

/* How much wider, at least: more than bold makes it. */
static const double LARGER = 1.18;

/* Whether a line may be a heading: short, and no part of a sentence that ends or goes on. */
static BOOL may_head(NSString *line) {
    NSString *said = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return said.length > 0 && said.length <= 70 && ![@".,;" containsString:[said substringFromIndex:said.length - 1]];
}

/* Whether a place whose letters are `wide` is a better one than the best so far, which is in a line
   that may be a heading (`head`): only from one of those does the text's word go on to a smaller
   one, or it would end in a footnote. */
static BOOL better(int32_t letters, double wide, double best, BOOL head) {
    if (letters == TEXT_LETTERS) return head && wide * LARGER < best;
    return letters == HEADING_LETTERS && wide > best * LARGER;
}

/* Preview gives a word of a PDF its own left and right, and the height of the whole paragraph it is
   in. The paragraph's lines are lines of the text, each as high as the next, so the word's line is
   known by counting them. Makes `b` that line of it. 1: `b` was the word's place as it is; 2: it is
   the word's line now; 0: the app can't say. */
static int32_t own_line(AXUIElementRef of, NSString *text, NSRange r, CGRect *b, CGRect whole) {
    double wide = b->size.width / r.length;
    /* The lines before and after it in the same place. */
    int before = 0, after = 0;
    NSUInteger at = r.location;
    while (before < MOST_LINES) {
        NSRange stop = [text rangeOfString:@"\n" options:NSBackwardsSearch range:NSMakeRange(0, at)];
        if (stop.location == NSNotFound || stop.location == 0) break;
        NSRange line = [text rangeOfString:@"\n" options:NSBackwardsSearch range:NSMakeRange(0, stop.location)];
        NSUInteger start = line.location == NSNotFound ? 0 : line.location + 1;
        if (!same_band(of, text, start, *b)) break;
        before++;
        at = stop.location;
    }
    at = r.location + r.length;
    while (after < MOST_LINES) {
        NSRange stop = [text rangeOfString:@"\n" options:0 range:NSMakeRange(at, text.length - at)];
        if (stop.location == NSNotFound || !same_band(of, text, stop.location + 1, *b)) break;
        after++;
        at = stop.location + 1;
    }
    int lines = before + 1 + after;
    double high = b->size.height / lines;
    /* Beside each other rather than under each other: the cells of a table's row. */
    if (lines > 1 && high < wide * 1.25) return 1;
    if (lines > 1) {
        if (before >= MOST_LINES || after >= MOST_LINES || high > wide * 6) return 0;
        b->origin.y += before * high;
        b->size.height = high;
        return 2;
    }
    /* Higher than any letters are for their width; or as high as a text of more than one line. */
    if (b->size.height > wide * 10) return 0;
    double fills = text.length * wide / fmax(1, whole.size.width);
    if (b->size.height > whole.size.height * 0.9 && (fills > 1.3 || [text rangeOfString:@"\n"].location != NSNotFound) && [text rangeOfString:@"\n" options:0 range:r].location == NSNotFound) return 0;
    return 1;
}

/* Where `want` next is in a part of the text, with any space or line's end between its words. */
static NSRange next_place(NSString *text, NSString *want, NSRegularExpression *spaced, NSRange in) {
    NSRange r = [text rangeOfString:want options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch range:in];
    if (r.location != NSNotFound || !spaced) return r;
    return [spaced rangeOfFirstMatchInString:text options:0 range:in];
}

/* Where `want` is in the text at (x, y) of the app `pid`, by asking the app: the first place in
   view, a whole word before a part of one. In points from the top left of the main display, into
   `box` (x, y, width, height), which holds the window's frame before. 1: its place, exactly; 2: its
   line, with room round the letters; 0: the text isn't there, isn't in view, or the app can't say.
   In both the text and a heading, `letters` says which is meant (`better`). It takes some
   milliseconds, and reads nothing but the text it is asked about. */
int32_t pw_text(int32_t pid, double x, double y, const char *want, int32_t letters, double *box) {
    int32_t found = 0;
    @autoreleasepool {
        NSString *said = want ? [NSString stringWithUTF8String:want] : nil;
        if (said.length == 0) return 0;
        NSRegularExpression *spaced = nil;
        NSArray *parts = [said componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (parts.count > 1) {
            NSMutableArray *safe = [NSMutableArray array];
            for (NSString *p in parts) {
                if (p.length > 0) [safe addObject:[NSRegularExpression escapedPatternForString:p]];
            }
            spaced = [NSRegularExpression regularExpressionWithPattern:[safe componentsJoinedByString:@"\\s+"] options:NSRegularExpressionCaseInsensitive error:NULL];
        }
        CGRect window = CGRectMake(box[0], box[1], box[2], box[3]);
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
                CGRect whole = CGRectMake(o.x, o.y, s.width, s.height), view = CGRectIntersection(whole, window);
                CFTypeRef seen = attribute(at, kAXVisibleCharacterRangeAttribute);
                CFRange in_view = CFRangeMake(0, text.length);
                if (seen && AXValueGetValue(seen, kAXValueTypeCFRange, &in_view) && in_view.location + in_view.length > (CFIndex)text.length) in_view = CFRangeMake(0, text.length);
                if (seen) CFRelease(seen);
                NSUInteger from = in_view.location, end = in_view.location + in_view.length;
                BOOL alone = NO, head = NO;
                double wide = 0;
                for (int tries = 0; tries < 200 && from < end; tries++) {
                    if (alone && (letters == ANY_LETTERS || (letters == TEXT_LETTERS && !head))) break;
                    NSRange r = next_place(text, said, spaced, NSMakeRange(from, end - from));
                    if (r.location == NSNotFound || r.length == 0) break;
                    from = r.location + r.length;
                    BOOL word = !(r.location > 0 && is_letter(text, r.location - 1)) && !is_letter(text, r.location + r.length);
                    if (found && !word) continue;
                    CGRect b = CGRectZero;
                    if (!bounds_of(at, text, r, &b) || !CGRectIntersectsRect(view, b)) continue;
                    if (alone && !better(letters, b.size.width / r.length, wide, head)) continue;
                    int32_t how = own_line(at, text, r, &b, whole);
                    /* An app that can't say is one that the picture is read of instead. */
                    if (how == 0) {
                        found = 0;
                        break;
                    }
                    if (!CGRectContainsPoint(view, CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b)))) continue;
                    wide = b.size.width / r.length;
                    head = may_head([text substringWithRange:[text lineRangeForRange:r]]);
                    box[0] = b.origin.x;
                    box[1] = b.origin.y;
                    box[2] = b.size.width;
                    box[3] = b.size.height;
                    found = how;
                    alone = word;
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
    pw_find(blank, 200, 60, "a", -1, -1, ANY_LETTERS, box);
}

/* The picture as Vision takes one. The caller lets it go. */
static CGImageRef image_of(const uint8_t *rgba, int32_t w, int32_t h) {
    NSData *pixels = [NSData dataWithBytes:rgba length:(size_t)w * h * 4];
    CGDataProviderRef from = CGDataProviderCreateWithCFData((CFDataRef)pixels);
    CGColorSpaceRef colors = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(w, h, 8, 32, (size_t)w * 4, colors, (CGBitmapInfo)kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big, from, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(colors);
    CGDataProviderRelease(from);
    return image;
}

/* The lines of text in it; none when they couldn't be read. */
static NSArray *read_lines(CGImageRef image) {
    VNRecognizeTextRequest *ask = [[[VNRecognizeTextRequest alloc] init] autorelease];
    ask.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
    /* As written, not as a dictionary would have it: names, file names, buttons. */
    ask.usesLanguageCorrection = NO;
    VNImageRequestHandler *eye = [[[VNImageRequestHandler alloc] initWithCGImage:image options:@{}] autorelease];
    NSError *error = nil;
    return [eye performRequests:@[ ask ] error:&error] ? ask.results : nil;
}

/* Finds `want` in the picture (`w` by `h` pixels of RGBA), or with no words the line of text at
   (px, py). With both, the `want` nearest to the point. Its box, in pixels from the top left,
   into `box`: 1, or 0 when it isn't there; `letters` as in `pw_text`. Takes some tenths of a
   second; not on the main thread. */
int32_t pw_find(const uint8_t *rgba, int32_t w, int32_t h, const char *want, double px, double py, int32_t letters, double *box) {
    if (!rgba || w <= 0 || h <= 0) return 0;
    @autoreleasepool {
        CGImageRef image = image_of(rgba, w, h);
        if (!image) return 0;
        NSArray *lines = read_lines(image);
        CGImageRelease(image);
        NSString *said = want ? [NSString stringWithUTF8String:want] : nil;
        NSString *looked = said.length > 0 ? plain(said) : nil;
        BOOL at_point = px >= 0 && py >= 0;
        double best = 1e18, wide = 0;
        BOOL head = NO;
        int32_t found = 0;
        for (VNRecognizedTextObservation *line in lines) {
            VNRecognizedText *text = [line topCandidates:1].firstObject;
            if (!text) continue;
            CGRect at = line.boundingBox;
            double cost = 0;
            BOOL alone = NO;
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
                /* A line that says just this comes before one that has it among other words, unless
                   a word of the text is meant. */
                alone = whole && word;
                cost = (letters == TEXT_LETTERS ? 0 : (double)text.string.length - (double)said.length) + (whole ? 0 : 20) + ((whole && !word) || (letters != ANY_LETTERS && !alone) ? 1e6 : 0);
            }
            /* Vision counts from the bottom left, in parts of the whole. */
            double x = at.origin.x * w, y = (1 - at.origin.y - at.size.height) * h, bw = at.size.width * w, bh = at.size.height * h;
            if (at_point) {
                double dx = fmax(0, fmax(x - px, px - (x + bw))), dy = fmax(0, fmax(y - py, py - (y + bh)));
                double away = hypot(dx, dy);
                if (!looked && away > bh * NEAR) continue;
                cost = away * 10 + cost;
            }
            double each = said.length > 0 ? bw / said.length : 0;
            BOOL heads = alone && may_head(text.string);
            BOOL ahead = alone && wide > 0 && better(letters, each, wide, head), behind = alone && wide > 0 && better(letters, wide, each, heads);
            if (ahead || (!behind && cost < best)) {
                best = cost;
                if (alone) {
                    wide = each;
                    head = heads;
                }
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

/* All the words in the picture (`w` by `h` pixels of RGBA), a line each: the number of the line of
   text it is in, its x, y, width and height in pixels from the top left, and the word, with tabs
   between. As much of it as fits in `cap` bytes, whole lines, with a zero at its end: how many
   bytes, 0 for none. As long as `pw_find` takes; not on the main thread. */
int64_t pw_all(const uint8_t *rgba, int32_t w, int32_t h, char *out, int64_t cap) {
    int64_t at = 0;
    if (!rgba || w <= 0 || h <= 0 || cap < 1) return 0;
    out[0] = 0;
    @autoreleasepool {
        CGImageRef image = image_of(rgba, w, h);
        if (!image) return 0;
        NSArray *lines = read_lines(image);
        CGImageRelease(image);
        int number = 0;
        for (VNRecognizedTextObservation *line in lines) {
            VNRecognizedText *text = [line topCandidates:1].firstObject;
            if (!text || text.confidence < 0.3) continue;
            number++;
            NSString *said = text.string;
            NSUInteger from = 0;
            while (from < said.length) {
                NSRange gap = [said rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet options:0 range:NSMakeRange(from, said.length - from)];
                NSUInteger to = gap.location == NSNotFound ? said.length : gap.location;
                if (to > from) {
                    NSRange r = NSMakeRange(from, to - from);
                    VNRectangleObservation *part = [text boundingBoxForRange:r error:NULL];
                    CGRect b = part && part.boundingBox.size.width > 0 ? part.boundingBox : line.boundingBox;
                    const char *word = [said substringWithRange:r].UTF8String;
                    /* Vision counts from the bottom left, in parts of the whole. */
                    int n = snprintf(out + at, (size_t)(cap - at), "%d\t%.1f\t%.1f\t%.1f\t%.1f\t%s\n", number, b.origin.x * w, (1 - b.origin.y - b.size.height) * h, b.size.width * w, b.size.height * h, word ? word : "");
                    if (n < 0 || n >= cap - at) {
                        out[at] = 0;
                        return at;
                    }
                    at += n;
                }
                from = to + 1;
            }
        }
    }
    return at;
}
