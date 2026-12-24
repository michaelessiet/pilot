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

/* What the prompt that is up has said: -2 nothing yet. `asked` counts the prompts, so that a
   late word from one that was let go isn't taken for the next one's. */
static _Atomic int32_t answer = 0;
static _Atomic int64_t asked = 0;
static LAContext *prompt;

/* Asks: 1 when macOS's prompt is up, -1 when this Mac can't ask. `pr_owner_answer` has what
   came of it. */
int32_t pr_owner_ask(const char *reason) {
    @autoreleasepool {
        LAContext *c = [[LAContext alloc] init];
        /* A finger only, where there is Touch ID: no "Enter Password" beside it. */
        c.localizedFallbackTitle = @"";
        LAPolicy policy;
        if (kind_of(c, &policy) == 0) {
            [c release];
            return -1;
        }
        int64_t mine = ++asked;
        answer = -2;
        prompt = c;
        NSString *why = [NSString stringWithUTF8String:reason];
        [c evaluatePolicy:policy
            localizedReason:(why ? why : @"let a phone in")
                      reply:^(BOOL success, NSError *error) {
                          (void)error;
                          if (mine == asked) answer = success ? 1 : 0;
                      }];
        return 1;
    }
}

/* 1 for yes, 0 for no, -2 while the prompt is still up. */
int32_t pr_owner_answer(void) {
    return answer;
}

/* The prompt is over, or goes now: it no longer counts. */
void pr_owner_done(void) {
    asked++;
    answer = 0;
    LAContext *c = prompt;
    prompt = nil;
    if (c) {
        [c invalidate];
        [c release];
    }
}
