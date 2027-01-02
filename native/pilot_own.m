/* Whose keys and clicks reach Pilot's own windows. Pilot types and clicks as the user does, by
   posting events to the system, which gives them to whichever window has the keys, or is under the
   pointer: when that is a window of Pilot's, a line Pilot meant for a document would be a message
   from the user, its Return would send it, and a click could answer Pilot's question. So before any
   of Pilot's windows sees a key or a click, it is asked who posted it (`pv_not_yours` in
   pilot_voice.c has the rule). The user's own come from the keyboard and the mouse, or from a
   program of theirs (dictation, a text expander, a remote desktop), and go on as they were.
   Written without ARC, as the rest of the native part has no flags. */

#import <AppKit/AppKit.h>
#include <errno.h>
#include <libproc.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/param.h>
#include <unistd.h>

int32_t pv_not_yours(int64_t from, int64_t me, int32_t just_did, int32_t line_runs, int32_t works_for_it);
int32_t pv_just_did(void);
int32_t pv_line_runs(void);

static volatile int32_t holds;
static volatile int64_t kept_out;

/* Whether `from` posts what a command line of Pilot's tells it to: a program the line started
   (cliclick), one already gone, or System Events, which presses the keys for AppleScript. */
static int32_t works_for_line(pid_t from) {
    char name[2 * MAXCOMLEN + 1] = {0};
    if (proc_name(from, name, sizeof name) <= 0) return kill(from, 0) != 0 && errno == ESRCH;
    if (strcmp(name, "System Events") == 0) return 1;
    pid_t p = from;
    for (int up = 0; p > 1 && up < 32; up++) {
        if (p == getpid()) return 1;
        struct proc_bsdinfo about;
        if (proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &about, sizeof about) <= 0) return 0;
        p = (pid_t)about.pbi_ppid;
    }
    return 0;
}

static BOOL not_yours(NSEvent *e) {
    CGEventRef c = e.CGEvent;
    if (!c) return NO;
    int64_t from = CGEventGetIntegerValueField(c, kCGEventSourceUnixProcessID);
    if (from == 0) return NO;
    int32_t line = pv_line_runs();
    int32_t mine = pv_not_yours(from, getpid(), pv_just_did(), line, line && from != getpid() ? works_for_line((pid_t)from) : 0);
    if (getenv("PILOT_KEY_TRACE") && (e.type == NSEventTypeKeyDown || e.type == NSEventTypeLeftMouseDown))
        fprintf(stderr, "%s in a window of Pilot's, posted by %lld (Pilot is %d): %s\n", e.type == NSEventTypeKeyDown ? "a key" : "a click", (long long)from, getpid(), mine ? "kept out" : "let in");
    return mine != 0;
}

/* Which of Pilot's windows has the keys: 0 none, 1 one that floats over another app (the floating
   chat), 2 one with Pilot itself in front. */
static void look_who_has_them(void) {
    holds = NSApp.keyWindow ? (NSApp.isActive ? 2 : 1) : 0;
}

/* Starts keeping Pilot's own keys and clicks out of its windows, once there is an app to do it in. */
void po_watch(void) {
    static volatile int32_t asked;
    if (__sync_lock_test_and_set(&asked, 1)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!NSApp) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                asked = 0;
                po_watch();
            });
            return;
        }
        for (NSNotificationName n in @[NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification, NSApplicationDidBecomeActiveNotification, NSApplicationDidResignActiveNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:n object:nil queue:nil usingBlock:^(NSNotification *note) {
                (void)note;
                /* Now, and again once AppKit is done changing it. */
                look_who_has_them();
                dispatch_async(dispatch_get_main_queue(), ^{
                    look_who_has_them();
                });
            }];
        }
        look_who_has_them();
        NSEventMask keys = NSEventMaskKeyDown | NSEventMaskKeyUp;
        NSEventMask clicks = NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged | NSEventMaskRightMouseDown | NSEventMaskRightMouseUp | NSEventMaskRightMouseDragged | NSEventMaskOtherMouseDown | NSEventMaskOtherMouseUp | NSEventMaskOtherMouseDragged;
        [NSEvent addLocalMonitorForEventsMatchingMask:keys | clicks handler:^NSEvent *(NSEvent *e) {
            if (!not_yours(e)) return e;
            if (e.type == NSEventTypeKeyDown || e.type == NSEventTypeLeftMouseDown || e.type == NSEventTypeRightMouseDown) kept_out = kept_out + 1;
            return nil;
        }];
    });
}

int32_t po_holds(void) {
    return holds;
}

/* How many keys and clicks were kept out so far. */
int64_t po_kept_out(void) {
    return kept_out;
}

/* Whether what is on the clipboard is marked as a secret, as password managers mark what they copy
   (nspasteboard.org): only its types are read, never what it holds. */
int32_t po_clip_hidden(void) {
    @autoreleasepool {
        for (NSPasteboardType t in NSPasteboard.generalPasteboard.types) {
            if ([t isEqualToString:@"org.nspasteboard.ConcealedType"] || [t isEqualToString:@"com.agilebits.onepassword"]) return 1;
        }
        return 0;
    }
}

/* Whether a menu is open over the screen, of any program but Pilot: its window stands at the level
   macOS keeps for menus. The window server tells any program the levels and the owners. */
int32_t po_menu_open(void) {
    @autoreleasepool {
        NSArray *all = [(NSArray *)CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID) autorelease];
        NSString *mine = NSProcessInfo.processInfo.processName;
        int level = CGWindowLevelForKey(kCGPopUpMenuWindowLevelKey);
        for (NSDictionary *w in all) {
            int pid = [w[(NSString *)kCGWindowOwnerPID] intValue];
            if ([w[(NSString *)kCGWindowLayer] intValue] != level || [w[(NSString *)kCGWindowAlpha] doubleValue] < 0.05) continue;
            if (pid == getpid() || pid == getppid() || [w[(NSString *)kCGWindowOwnerName] isEqual:mine]) continue;
            return 1;
        }
        return 0;
    }
}
