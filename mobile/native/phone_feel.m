/* Small things of the phone's own, for app/phone.ios.uni: a tap in the hand, keeping the screen on while the
   Mac's is watched, opening a link, and how much memory the app takes. Main thread only. Written without
   ARC. */

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <mach/mach.h>
#include <stdint.h>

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

/* What iOS counts against the app, in bytes: the number Xcode shows. */
int64_t ph_memory(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &n) == KERN_SUCCESS ? (int64_t)info.phys_footprint : 0;
}
