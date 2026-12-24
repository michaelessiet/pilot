/* Touch ID, before Pilot shows the code that lets a phone in. macOS draws the prompt and
   answers it; Pilot learns only yes or no, and can't press it itself. A Mac whose Touch ID
   can't be used now (none fitted, no finger set up, the lid shut, too many wrong tries) is
   asked for its user's password instead, by macOS too. pilot/remote.uni is the only caller.
   Written without ARC, as the rest of the native part has no flags. */

#import <Foundation/Foundation.h>
#import <LocalAuthentication/LocalAuthentication.h>
#include <stdint.h>

/* The check this Mac can do: 1 Touch ID, 2 the password (or a paired watch), 0 neither. */
static int32_t kind_of(LAContext *c, LAPolicy *policy) {
    if ([c canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:NULL]) {
        *policy = LAPolicyDeviceOwnerAuthenticationWithBiometrics;
        return 1;
    }
    if ([c canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:NULL]) {
        *policy = LAPolicyDeviceOwnerAuthentication;
        return 2;
    }
    return 0;
}

int32_t pr_owner_kind(void) {
    @autoreleasepool {
        LAContext *c = [[LAContext alloc] init];
        LAPolicy policy;
        int32_t kind = kind_of(c, &policy);
        [c release];
        return kind;
    }
}

/* Asks, and waits up to `wait_ms` for the answer: 1 for yes, 0 for no, -1 when this Mac can't
   ask. Never called on the main thread, which draws Pilot's windows meanwhile. */
int32_t pr_owner_ask(const char *reason, int64_t wait_ms) {
    @autoreleasepool {
        LAContext *c = [[LAContext alloc] init];
        /* A finger only, where there is Touch ID: no "Enter Password" beside it. */
        c.localizedFallbackTitle = @"";
        LAPolicy policy;
        int32_t kind = kind_of(c, &policy);
        if (kind == 0) {
            [c release];
            return -1;
        }
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block int32_t yes = 0;
        NSString *why = [NSString stringWithUTF8String:reason];
        [c evaluatePolicy:policy
            localizedReason:(why ? why : @"let a phone in")
                      reply:^(BOOL success, NSError *error) {
                          (void)error;
                          yes = success ? 1 : 0;
                          dispatch_semaphore_signal(done);
                      }];
        if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, wait_ms * NSEC_PER_MSEC)) != 0) {
            /* Too late: the prompt goes, and its reply (a no) comes at once. */
            [c invalidate];
            dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
            yes = 0;
        }
        int32_t answer = yes;
        [c release];
        /* `done` is left to the block: it may still hold it. */
        return answer;
    }
}
