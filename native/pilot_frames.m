/* Pictures from a video, for the model, which takes pictures and no video: AVFoundation reads
   what QuickTime plays, an iPhone's videos among them. pilot/attach.uni is the only caller.
   Written without ARC, as the rest of the native part has no flags. */

#import <AVFoundation/AVFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#include <stdint.h>

/* Writes up to `most_n` pictures of the video at `path`, evenly over its length and no larger
   than `side`, as 1.jpg, 2.jpg and so on in `folder`, with where each is from in `at`
   (seconds), and the video's length in `seconds`. How many there are; -1 when it isn't a video
   macOS can read. */
int32_t pr_video_frames(const char *path, const char *folder, int32_t most_n, int32_t side, double *at, double *seconds) {
    @autoreleasepool {
        NSString *where = [NSString stringWithUTF8String:path];
        NSString *into = [NSString stringWithUTF8String:folder];
        if (!where || !into || most_n < 1) return -1;
        AVURLAsset *film = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:where] options:nil];
        double length = CMTimeGetSeconds(film.duration);
        if (!(length > 0) || [film tracksWithMediaType:AVMediaTypeVideo].count == 0) return -1;
        *seconds = length;
        AVAssetImageGenerator *eye = [AVAssetImageGenerator assetImageGeneratorWithAsset:film];
        /* The way up it was filmed. */
        eye.appliesPreferredTrackTransform = YES;
        eye.maximumSize = CGSizeMake(side, side);
        /* The nearest whole picture will do, and is found much sooner. */
        CMTime near = CMTimeMakeWithSeconds(length / most_n / 2, 600);
        eye.requestedTimeToleranceBefore = near;
        eye.requestedTimeToleranceAfter = near;
        int32_t made = 0;
        for (int32_t i = 0; i < most_n; i++) {
            @autoreleasepool {
                CMTime got = kCMTimeZero;
                double when = length * (i + 0.5) / most_n;
                CGImageRef picture = [eye copyCGImageAtTime:CMTimeMakeWithSeconds(when, 600) actualTime:&got error:NULL];
                if (!picture) continue;
                NSString *name = [into stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.jpg", made + 1]];
                CGImageDestinationRef out = CGImageDestinationCreateWithURL((CFURLRef)[NSURL fileURLWithPath:name], CFSTR("public.jpeg"), 1, NULL);
                if (out) {
                    CGImageDestinationAddImage(out, picture, NULL);
                    if (CGImageDestinationFinalize(out)) at[made++] = CMTimeGetSeconds(got);
                    CFRelease(out);
                }
                CGImageRelease(picture);
            }
        }
        return made > 0 ? made : -1;
    }
}
