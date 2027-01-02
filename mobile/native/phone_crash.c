/* Keeps what the app said as it ended by itself: uni's own last words (a panic, which goes to standard error),
   a signal with the calls that led to it, or an exception of the system's (ph_exceptions in phone_feel.m). One
   file, the last crash alone. Nothing here sends anything. Plain C, so that it is tried on a computer too
   (tests/crash.uni). What iOS ends from outside, for its memory or for hanging, leaves nothing. */
#define _GNU_SOURCE
#include <dlfcn.h>
#ifdef __ANDROID__
#include <unwind.h>
#else
#include <execinfo.h>
#endif
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifdef __ANDROID__
/* Android has `backtrace` from Android 13 on; this is what it is made of. */
struct calls { void **to; int n, cap; };
static _Unwind_Reason_Code one_call(struct _Unwind_Context *at, void *to) {
    struct calls *c = to;
    uintptr_t pc = _Unwind_GetIP(at);
    if (c->n >= c->cap) return _URC_END_OF_STACK;
    if (pc) c->to[c->n++] = (void *)pc;
    return _URC_NO_REASON;
}
static int backtrace(void **to, int cap) {
    struct calls c = {to, 0, cap};
    _Unwind_Backtrace(one_call, &c);
    return c.n;
}
#endif

static char path[1024], head[200];
static int file = -1;
/* The end of what went to standard error since the last line began, to see `panic:` in pieces. */
static char line[64];
static size_t line_n;

static void put(const char *s, size_t n) {
    while (n > 0) {
        ssize_t w = write(file, s, n);
        if (w <= 0) return;
        s += w;
        n -= (size_t)w;
    }
}

static void say(const char *s) { put(s, strlen(s)); }

static void say_number(unsigned long long v, unsigned base) {
    char b[24];
    size_t i = sizeof b;
    do { b[--i] = "0123456789abcdef"[v % base]; v /= base; } while (v && i > 0);
    put(b + i, sizeof b - i);
}

/* The file, begun with when this was and which version it was. Nothing here but what a signal may call. */
static int begin(void) {
    if (file >= 0) return 1;
    if (!path[0]) return 0;
    file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (file < 0) return 0;
    say("at ");
    say_number((unsigned long long)time(NULL), 10);
    say("\n");
    say(head);
    say("\n");
    return 1;
}

/* What an exception of the system's says, before it ends the app. */
void ph_crashed(const char *words) {
    if (begin()) { say(words); say("\n"); }
}

/* ---- Standard error, which goes on where it went, and into the file from `panic:` on. */

static size_t heard(const char *s, size_t n) {
    size_t done = 0;
    while (done < n) {
        ssize_t w = write(2, s + done, n - done);
        if (w <= 0) break;
        done += (size_t)w;
    }
    if (file >= 0) { put(s, n); return n; }
    for (size_t i = 0; i < n; i++) {
        if (s[i] == '\n') { line_n = 0; continue; }
        if (line_n < sizeof line - 1) line[line_n++] = s[i];
        line[line_n] = 0;
        if (line_n >= 6 && !strcmp(line + line_n - 6, "panic:") && begin()) {
            say("panic:");
            put(s + i + 1, n - i - 1);
            return n;
        }
    }
    return n;
}

#ifdef __GLIBC__
static ssize_t to_both(void *c, const char *s, size_t n) { (void)c; return (ssize_t)heard(s, n); }
static FILE *both(void) { cookie_io_functions_t f = {.write = to_both}; return fopencookie(NULL, "w", f); }
#else
static int to_both(void *c, const char *s, int n) { (void)c; return (int)heard(s, (size_t)n); }
static FILE *both(void) { return funopen(NULL, NULL, to_both, NULL, NULL); }
#endif

/* ---- Signals. */

static const int SIGNALS[] = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP, SIGABRT};
#define MANY (sizeof SIGNALS / sizeof SIGNALS[0])
static struct sigaction before[MANY];

static const char *called(int sig) {
    switch (sig) {
    case SIGSEGV: return "SIGSEGV";
    case SIGBUS: return "SIGBUS";
    case SIGILL: return "SIGILL";
    case SIGFPE: return "SIGFPE";
    case SIGTRAP: return "SIGTRAP";
    default: return "SIGABRT";
    }
}

static void struck(int sig, siginfo_t *info, void *context) {
    (void)context;
    /* What was there before is there again, so that a second fault, or this one as it happens again, ends the app
       as it would have without this. */
    for (size_t i = 0; i < MANY; i++) sigaction(SIGNALS[i], &before[i], NULL);
    if (begin()) {
        say("signal ");
        say(called(sig));
        if (sig == SIGSEGV || sig == SIGBUS) { say(" at 0x"); say_number((unsigned long long)(uintptr_t)info->si_addr, 16); }
        say("\n");
        void *calls[48];
        int n = backtrace(calls, 48);
        for (int i = 1; i < n; i++) {
            Dl_info d;
            say("  ");
            if (dladdr(calls[i], &d) && d.dli_fname) {
                const char *slash = strrchr(d.dli_fname, '/');
                say(slash ? slash + 1 : d.dli_fname);
                say(" +0x");
                say_number((unsigned long long)((uintptr_t)calls[i] - (uintptr_t)d.dli_fbase), 16);
                if (d.dli_sname) { say(" "); say(d.dli_sname); }
            } else {
                say("0x");
                say_number((unsigned long long)(uintptr_t)calls[i], 16);
            }
            say("\n");
        }
    }
    /* A fault happens again as this returns, and abort() goes on by itself. One that was sent doesn't. */
    if (info->si_code <= 0 && sig != SIGABRT) raise(sig);
}

/* From now on, the last crash is kept at `where`, with `who` (the app and its version) in it. */
void ph_keep_crash(const char *where, const char *who) {
    if (path[0] || strlen(where) >= sizeof path) return;
    strcpy(path, where);
    snprintf(head, sizeof head, "%s", who);
    /* The first call may load a library, which a signal must not do. */
    void *warm[2];
    (void)backtrace(warm, 2);
    FILE *f = both();
    if (f) { setvbuf(f, NULL, _IONBF, 0); stderr = f; }
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_sigaction = struck;
    sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigemptyset(&sa.sa_mask);
    for (size_t i = 0; i < MANY; i++) sigaction(SIGNALS[i], &sa, &before[i]);
}

/* For a test: ends the program as `how` says. */
void ph_crash_test(int32_t how) {
    if (how == 1) { volatile int *p = (int *)(uintptr_t)16; *p = 1; }
    if (how == 2) abort();
}
