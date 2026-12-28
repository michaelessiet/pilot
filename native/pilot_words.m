/* Words in a picture of a window, found by the Mac itself (Vision), so that a mark goes round
   the very words it is about where the Accessibility API has no element for them: a canvas, a
   PDF's scan, a video, a remote desktop. Nothing leaves the Mac, and it is only asked when a
   mark's place isn't known any other way. pilot/canvas.uni is the only caller. Written without
   ARC, as the rest of the native part has no flags. */

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <Vision/Vision.h>
#include <math.h>
#include <stdint.h>

/* How far from words a point may be and still mean them, in lines of their height. */
static const double NEAR = 0.8;

/* Without case, accents and line ends: how words are compared. */
static NSString *plain(NSString *s) {
    NSString *f = [s stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:nil];
    return [[f componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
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
                NSRange r = [text.string rangeOfString:said options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch];
                BOOL whole = r.location != NSNotFound;
                if (!whole && [plain(text.string) rangeOfString:looked].location == NSNotFound) continue;
                if (whole) {
                    /* Only the words asked for, of a longer line. */
                    VNRectangleObservation *part = [text boundingBoxForRange:r error:NULL];
                    if (part && part.boundingBox.size.width > 0) at = part.boundingBox;
                }
                /* A line that says just this comes before one that has it among other words. */
                cost = (double)text.string.length - (double)said.length + (whole ? 0 : 20);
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
