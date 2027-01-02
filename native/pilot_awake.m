/* Keeps this Mac from going to sleep by itself while Pilot Code's agents work, and keeps macOS from
   slowing Pilot Code down while its window is behind others (App Nap). The screen may still go dark,
   and closing the lid still has it sleep. macOS lets go of it when the program ends, however it ends.
   code/awake.uni is the only caller, from one thread. Written without ARC, as the others here. */

#import <Foundation/Foundation.h>
#include <stdint.h>

static id held;

void pr_awake(int32_t on) {
    @autoreleasepool {
        NSProcessInfo *info = [NSProcessInfo processInfo];
        if (on && held == nil) {
            held = [[info beginActivityWithOptions:NSActivityUserInitiated
                                            reason:@"Agents are at work"] retain];
        } else if (!on && held != nil) {
            [info endActivity:held];
            [held release];
            held = nil;
        }
    }
}
