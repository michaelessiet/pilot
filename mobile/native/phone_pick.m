/* The system's pages for choosing photos and files, for looking at a file, and for passing text on.
   app/pick.ios.uni is the only caller, on the main thread but for ph_small. The pages run apart from the app, so it
   asks for no permission and sees only what was chosen, as copies in a folder of its own. Written without ARC. */

#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <PhotosUI/PhotosUI.h>
#import <QuickLook/QuickLook.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <pthread.h>
#include <stdint.h>
#include <string.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
/* Whether a page is up or its files are still being copied, and the copies. */
static int choosing;
static NSMutableArray<NSString *> *chosen;

static UIViewController *top(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        UIViewController *c = ((UIWindowScene *)s).windows.firstObject.rootViewController;
        while (c.presentedViewController) c = c.presentedViewController;
        if (c) return c;
    }
    return nil;
}

static void over(NSArray<NSString *> *paths) {
    pthread_mutex_lock(&lock);
    [chosen release];
    chosen = [paths mutableCopy];
    choosing = 0;
    pthread_mutex_unlock(&lock);
}

/* A copy in a folder of its own, under the name it has; nil when it couldn't be made. */
static NSString *copied(NSURL *from) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"pilot-passing/" stringByAppendingString:NSUUID.UUID.UUIDString]];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]) return nil;
    NSString *to = [dir stringByAppendingPathComponent:from.lastPathComponent ?: @"file"];
    return [fm copyItemAtPath:from.path toPath:to error:NULL] ? to : nil;
}

/* A file as the system's page shows it: by its whole name, where the page's own title drops the ending. */
@interface PilotShown : NSObject <QLPreviewItem>
@property(copy) NSURL *previewItemURL;
@property(copy) NSString *previewItemTitle;
@end
@implementation PilotShown
- (void)dealloc {
    [_previewItemURL release];
    [_previewItemTitle release];
    [super dealloc];
}
@end

@interface PilotPhonePages : NSObject <PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate, QLPreviewControllerDataSource>
@property(copy) NSURL *shown;
@property(retain) PilotShown *item;
@end

@implementation PilotPhonePages
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) {
        over(@[]);
        return;
    }
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < results.count; i++) [all addObject:@""];
    dispatch_group_t g = dispatch_group_create();
    [results enumerateObjectsUsingBlock:^(PHPickerResult *r, NSUInteger i, BOOL *stop) {
        (void)stop;
        NSItemProvider *p = r.itemProvider;
        NSString *type = nil;
        for (UTType *want in @[UTTypeMovie, UTTypeImage]) {
            if (type) break;
            for (NSString *t in p.registeredTypeIdentifiers) {
                if ([[UTType typeWithIdentifier:t] conformsToType:want]) {
                    type = t;
                    break;
                }
            }
        }
        if (!type) return;
        dispatch_group_enter(g);
        /* The file is there only until the block ends. */
        [p loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *e) {
            (void)e;
            NSString *to = url ? copied(url) : nil;
            if (to) {
                @synchronized(all) {
                    all[i] = to;
                }
            }
            dispatch_group_leave(g);
        }];
    }];
    dispatch_group_notify(g, dispatch_get_main_queue(), ^{
        over([all filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]]);
    });
    dispatch_release(g);
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)picker;
    NSMutableArray *all = [NSMutableArray array];
    for (NSURL *u in urls) {
        NSString *to = copied(u);
        if (to) [all addObject:to];
    }
    over(all);
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)picker {
    (void)picker;
    over(@[]);
}

/* Pushed down, which no other word comes of. */
- (void)presentationControllerDidDismiss:(UIPresentationController *)c {
    (void)c;
    over(@[]);
}

- (NSInteger)numberOfPreviewItemsInPreviewController:(QLPreviewController *)c {
    (void)c;
    return self.shown ? 1 : 0;
}

- (id<QLPreviewItem>)previewController:(QLPreviewController *)c previewItemAtIndex:(NSInteger)i {
    (void)c, (void)i;
    self.item = [[[PilotShown alloc] init] autorelease];
    self.item.previewItemURL = self.shown;
    self.item.previewItemTitle = self.shown.lastPathComponent;
    return self.item;
}
@end

static PilotPhonePages *pages(void) {
    static PilotPhonePages *p;
    if (!p) p = [[PilotPhonePages alloc] init];
    return p;
}

/* 0 photos and videos, 1 files. */
void ph_pick(int32_t what, int64_t most) {
    @autoreleasepool {
        UIViewController *from = top();
        pthread_mutex_lock(&lock);
        choosing = 1;
        pthread_mutex_unlock(&lock);
        if (!from) {
            over(@[]);
            return;
        }
        UIViewController *c;
        if (what == 0) {
            PHPickerConfiguration *how = [[[PHPickerConfiguration alloc] init] autorelease];
            how.selectionLimit = (NSInteger)most;
            how.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
            PHPickerViewController *p = [[[PHPickerViewController alloc] initWithConfiguration:how] autorelease];
            p.delegate = pages();
            c = p;
        } else {
            UIDocumentPickerViewController *p = [[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES] autorelease];
            p.allowsMultipleSelection = YES;
            p.delegate = pages();
            c = p;
        }
        c.presentationController.delegate = pages();
        [from presentViewController:c animated:YES completion:nil];
    }
}

/* The copies' paths, a line each, and how long that is; -1 while the page is up. */
int64_t ph_picked(uint8_t *out, int64_t cap) {
    @autoreleasepool {
        pthread_mutex_lock(&lock);
        int up = choosing;
        NSString *s = [chosen componentsJoinedByString:@"\n"] ?: @"";
        pthread_mutex_unlock(&lock);
        if (up) return -1;
        NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
        if ((int64_t)d.length > cap) return 0;
        memcpy(out, d.bytes, d.length);
        return (int64_t)d.length;
    }
}

/* A picture or a video's first frame, 240 across at most, as a JPEG; its length, 0 when there is none. */
int64_t ph_small(const char *path, uint8_t *out, int64_t cap) {
    @autoreleasepool {
        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path] ?: @""];
        CGImageRef img = NULL;
        CGImageSourceRef src = CGImageSourceCreateWithURL((CFURLRef)url, NULL);
        NSDictionary *how = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceCreateThumbnailWithTransform: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @240};
        if (src) {
            if (CGImageSourceGetCount(src) > 0) img = CGImageSourceCreateThumbnailAtIndex(src, 0, (CFDictionaryRef)how);
            CFRelease(src);
        }
        if (!img) {
            AVAssetImageGenerator *g = [AVAssetImageGenerator assetImageGeneratorWithAsset:[AVURLAsset URLAssetWithURL:url options:nil]];
            g.appliesPreferredTrackTransform = YES;
            g.maximumSize = CGSizeMake(240, 240);
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            img = [g copyCGImageAtTime:kCMTimeZero actualTime:NULL error:NULL];
#pragma clang diagnostic pop
        }
        if (!img) return 0;
        NSData *d = UIImageJPEGRepresentation([UIImage imageWithCGImage:img], 0.8);
        CGImageRelease(img);
        if (!d || (int64_t)d.length > cap) return 0;
        memcpy(out, d.bytes, d.length);
        return (int64_t)d.length;
    }
}

void ph_show(const char *path) {
    @autoreleasepool {
        PilotPhonePages *p = pages();
        p.shown = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path] ?: @""];
        QLPreviewController *c = [[[QLPreviewController alloc] init] autorelease];
        c.dataSource = p;
        [top() presentViewController:c animated:YES completion:nil];
    }
}

void ph_share(const char *text) {
    @autoreleasepool {
        UIViewController *from = top();
        UIActivityViewController *c = [[[UIActivityViewController alloc] initWithActivityItems:@[[NSString stringWithUTF8String:text] ?: @""] applicationActivities:nil] autorelease];
        /* An iPad hangs the page from a place. */
        c.popoverPresentationController.sourceView = from.view;
        c.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(from.view.bounds), 60, 1, 1);
        [from presentViewController:c animated:YES completion:nil];
    }
}
