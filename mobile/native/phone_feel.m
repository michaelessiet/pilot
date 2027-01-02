/* Small things of the phone's own, for app/phone.ios.uni: a tap in the hand, keeping the screen on while the
   Mac's is watched, opening a link, how much memory the app takes, whether it has another network, and the
   cover in the app switcher. Main
   thread only, but for ph_networks. Written without ARC. */

#import <Foundation/Foundation.h>
#import <Network/Network.h>
#import <UIKit/UIKit.h>
#include <mach/mach.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>

/* 0 a light touch, 1 it worked, 2 it needs you, 3 it didn't work. */
void ph_feel(int32_t kind) {
    @autoreleasepool {
        if (kind == 0) {
            static UIImpactFeedbackGenerator *light;
            if (!light) light = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [light impactOccurred];
            return;
        }
        static UINotificationFeedbackGenerator *word;
        if (!word) word = [[UINotificationFeedbackGenerator alloc] init];
        [word notificationOccurred:kind == 1 ? UINotificationFeedbackTypeSuccess : kind == 2 ? UINotificationFeedbackTypeWarning : UINotificationFeedbackTypeError];
    }
}

/* Keeps a file out of the phone's backups. */
void ph_stays(const char *path) {
    @autoreleasepool {
        NSURL *u = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path] ?: @""];
        [u setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:NULL];
    }
}

/* Whether Settings has the time in twelve hours; asked again when the region or that switch changes. */
int32_t ph_twelve(void) {
    static int known, twelve;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSCurrentLocaleDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            (void)n;
            known = 0;
        }];
    });
    if (!known) {
        @autoreleasepool {
            twelve = [[NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:NSLocale.currentLocale] rangeOfString:@"a"].location != NSNotFound;
            known = 1;
        }
    }
    return twelve;
}

/* VoiceOver says it when it has said what it is saying. */
void ph_say(const char *words) {
    @autoreleasepool {
        if (!UIAccessibilityIsVoiceOverRunning()) return;
        NSString *s = [NSString stringWithUTF8String:words] ?: @"";
        NSAttributedString *say = [[[NSAttributedString alloc] initWithString:s attributes:@{UIAccessibilitySpeechAttributeQueueAnnouncement: @YES}] autorelease];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, say);
    }
}

void ph_stay_on(int32_t on) {
    UIApplication.sharedApplication.idleTimerDisabled = on != 0;
}

/* Only the web and mail: a reply of a model's may hold any link. */
void ph_open(const char *address) {
    @autoreleasepool {
        NSURL *u = [NSURL URLWithString:[NSString stringWithUTF8String:address] ?: @""];
        if (!u || ![@[@"http", @"https", @"mailto"] containsObject:u.scheme.lowercaseString ?: @""]) return;
        [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
    }
}

void ph_copy(const char *text) {
    @autoreleasepool {
        UIPasteboard.generalPasteboard.string = [NSString stringWithUTF8String:text] ?: @"";
    }
}

/* The clipboard's text, when it fits in `cap` bytes; how long it is. */
int64_t ph_pasted(uint8_t *out, int64_t cap) {
    @autoreleasepool {
        NSData *d = [UIPasteboard.generalPasteboard.string dataUsingEncoding:NSUTF8StringEncoding];
        if (!d || (int64_t)d.length > cap) return 0;
        memcpy(out, d.bytes, d.length);
        return (int64_t)d.length;
    }
}

/* What iOS counts against the app, in bytes: the number Xcode shows. */
int64_t ph_memory(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &n) == KERN_SUCCESS ? (int64_t)info.phys_footprint : 0;
}

/* How many times there was a network again, or another one: Wi-Fi, the phone's own, a cable or a VPN. What was
   connected before is dead then, often without a word. */
int64_t ph_networks(void) {
    static _Atomic int64_t turns;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        nw_path_monitor_t m = nw_path_monitor_create();
        __block int was = -1;
        nw_path_monitor_set_queue(m, dispatch_queue_create("pilot.networks", DISPATCH_QUEUE_SERIAL));
        nw_path_monitor_set_update_handler(m, ^(nw_path_t p) {
            int now = nw_path_get_status(p) == nw_path_status_satisfied ? 1 : 0;
            if (now) {
                nw_interface_type_t kinds[] = {nw_interface_type_wifi, nw_interface_type_cellular, nw_interface_type_wired, nw_interface_type_other};
                for (int i = 0; i < 4; i++) if (nw_path_uses_interface_type(p, kinds[i])) now |= 2 << i;
            }
            if (now && was >= 0 && now != was) atomic_fetch_add(&turns, 1);
            was = now;
        });
        nw_path_monitor_start(m);
    });
    return atomic_load(&turns);
}

/* An exception of the system's that nobody takes ends the app: what it says is kept with the last crash
   (phone_crash.c), and the system's own way with it goes on. */
void ph_crashed(const char *words);
static NSUncaughtExceptionHandler *took_before;

static void taken(NSException *e) {
    @autoreleasepool {
        NSString *all = [NSString stringWithFormat:@"%@: %@\n  %@", e.name, e.reason, [e.callStackSymbols componentsJoinedByString:@"\n  "]];
        ph_crashed(all.UTF8String);
    }
    if (took_before) took_before(e);
}

void ph_exceptions(void) {
    took_before = NSGetUncaughtExceptionHandler();
    NSSetUncaughtExceptionHandler(taken);
}

/* iOS keeps a picture of an app that is left, for the app switcher, and takes it once the app is in the
   background. A plain view lies over the window by then, and goes a moment after the app is back: what was
   asked of its owner in between is drawn first. */
void ph_cover(void) {
    static UIView *cover;
    if (cover) return;
    cover = [[UIView alloc] init];
    cover.backgroundColor = UIColor.systemBackgroundColor;
    cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        (void)n;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if (![s isKindOfClass:UIWindowScene.class]) continue;
            UIWindow *w = ((UIWindowScene *)s).windows.firstObject;
            if (!w) continue;
            cover.frame = w.bounds;
            cover.alpha = 1;
            [w addSubview:cover];
            return;
        }
    }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        (void)n;
        if (!cover.superview) return;
        [UIView animateWithDuration:0.15 delay:0.08 options:0 animations:^{ cover.alpha = 0; } completion:^(BOOL done) {
            if (done) [cover removeFromSuperview];
        }];
    }];
}
