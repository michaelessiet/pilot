/* The mouse as Pilot uses it: the user's pointer, borrowed for a click and given back.

   A click that Accessibility can't do is done with the mouse, and macOS has one: the pointer goes to
   the spot and the button is pressed there. The user may be using it. So where they have it is kept,
   and a moment after the click it is put back there: moved in the meantime, by as much further. The
   click itself waits for none of this: `pp_look`, called by the thread that watches the user
   (`watch_user` in pilot_voice.c), gives it back.

   macOS does what is posted when it gets to it, which may be much later on a busy Mac. So the time
   since the click says little. Until the pointer jumps to the spot it is still the user's, and what
   they do with it is followed; the button is pressed and let go right behind that jump. The system's
   own count of buttons let go would say when the click is done, but it may be half a second behind
   (measured on macOS 27): nothing waits for it. The click lands where it was posted wherever the
   pointer is by then, and a part of it that comes after the pointer went back is put right.

   It is put back with a warp, which tells no app that the pointer moved: a menu in a web page that
   closes when the pointer leaves it stays open until the user moves the mouse again.

   Only public calls. In the tests, and where there is no Mac, a made-up pointer stands in for the
   real one (`pp_fake`), which is then never touched. */
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <ApplicationServices/ApplicationServices.h>
#endif

/* How long the pointer stays where it clicked, in ms: an app may ask where it is as it handles the
   click, and not only the click itself. `tests/cursor_check.uni --stays` counts what lands with less:
   in Chrome all of it did with 10, so this is for apps that are slower to look. */
static double stays_ms = 50;
/* The least of it once the user moves the mouse, who then has it back at once. */
static double least_ms = 25;
/* A drag, or a second click, whose first part moved the pointer and whose second doesn't within this
   time: the pointer is given back all the same. */
static const double UNSURE_MS = 400;
/* A click that didn't move the pointer by then won't: there is nothing to give back. */
static const double NEVER_MS = 5000;
/* For so long after it was given back, a pointer on the very spot again was put there by a part of
   the click that came late. */
static const double AGAIN_MS = 600;
/* The user's hand is still when the pointer hasn't moved for so long; a click that needs the pointer
   waits for that, but no longer than MOST_MS. */
static const double PAUSE_MS = 250, MOST_MS = 1500;
/* Closer than this is the same place: the system may keep whole points. */
static const double SAME = 1.5;
/* Between two looks a hand doesn't go from further than FAR to nearer than NEAR of the spot. */
static const double NEAR = 12, FAR = 60;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t borrowed = PTHREAD_COND_INITIALIZER;
static int32_t on;
/* Whether the pointer is away, or about to be; whether Pilot is still posting; whether the pointer
   has come to the spot; and whether it was just given back, with the click known to be done or not. */
static int32_t away, using, there, given, sure;
/* Where the user had it last, where Pilot's click or drag starts, and where it leaves the pointer. */
static double home_x, home_y, from_x, from_y, spot_x, spot_y;
/* Where it was as it was given back, the user's own move from the spot included. */
static double left_x, left_y;
/* Which of the two it was at when the click was found done: what it is off by is the user's doing. */
static double was_x, was_y;
/* When Pilot was done posting, when the pointer first came, when it was at the end of the click, when
   the click was found done (0 for not yet), and when the pointer was given back. */
static double since, there_at, at_end, done_at, given_at;
/* How often buttons were let go before the click, and how often Pilot lets one go. */
static uint32_t ups, ours;
/* Of the last click, from when it was posted, in ms, -1 for not yet: when the pointer came to the
   spot, when it was given back and when the count said so; and how often a late part of it had to be
   put right. */
static double times[4] = {-1, -1, -1, 0};
/* How long the last click waited for the user's hand to pause, and the one to come so far; and how many times the pointer was
   taken since the program started. */
static double waited_ms, waits_ms;
static int32_t taken;
/* When the user was last seen to move the pointer, and where it was then: Pilot's own moves aside. */
static double moved_at = -1e12, seen_x, seen_y;

static int32_t fake;
static double fake_x, fake_y, fake_now;
static int32_t fake_held;
static uint32_t fake_ups;

static double clock_ms(void) {
    if (fake) return fake_now;
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000.0 + t.tv_nsec / 1e6;
}

static void place(double *x, double *y) {
    *x = fake_x;
    *y = fake_y;
#ifdef __APPLE__
    if (fake) return;
    CGEventRef e = CGEventCreate(NULL);
    CGPoint at = e ? CGEventGetLocation(e) : CGPointZero;
    if (e) CFRelease(e);
    *x = at.x;
    *y = at.y;
#endif
}

static void put(double x, double y) {
    seen_x = fake_x = x;
    seen_y = fake_y = y;
#ifdef __APPLE__
    if (fake) return;
    CGWarpMouseCursorPosition(CGPointMake(x, y));
    /* Without this the mouse moves nothing for a quarter of a second after a warp. */
    CGAssociateMouseAndMouseCursorPosition(true);
#endif
}

/* How often a mouse button was let go since the Mac started, by the user or by a program. */
static uint32_t let_go(void) {
#ifdef __APPLE__
    CGEventSourceStateID all = kCGEventSourceStateCombinedSessionState;
    if (!fake) return CGEventSourceCounterForEventType(all, kCGEventLeftMouseUp) + CGEventSourceCounterForEventType(all, kCGEventRightMouseUp);
#endif
    return fake_ups;
}

/* Whether the user holds a mouse button down now: a click then would drop what they drag. */
int32_t pp_held(void) {
#ifdef __APPLE__
    if (!fake) return CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft) || CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonRight);
#endif
    return fake_held;
}

static double apart(double ax, double ay, double bx, double by) {
    return hypot(ax - bx, ay - by);
}

/* After the pointer was given back: it is the user's again, but for a part of the click that comes
   late and takes it to the spot once more. */
static void settle_given(double now, double x, double y) {
    double off = apart(x, y, spot_x, spot_y), off_left = apart(x, y, left_x, left_y);
    /* What was on its way as the pointer went back may also be a move from where it was then. */
    int32_t from_left = off_left < off && now - given_at <= UNSURE_MS;
    double near = sure && now - given_at > UNSURE_MS ? SAME : NEAR;
    double jump = from_left ? apart(home_x, home_y, left_x, left_y) : apart(home_x, home_y, spot_x, spot_y);
    int32_t late = jump > FAR && (from_left ? off_left : off) <= near;
    if (!late) {
        home_x = x;
        home_y = y;
    } else if (!pp_held()) {
        home_x += x - (from_left ? left_x : spot_x);
        home_y += y - (from_left ? left_y : spot_y);
        times[3] += 1;
        put(home_x, home_y);
    }
    if (now - given_at > (sure ? AGAIN_MS : NEVER_MS)) given = 0;
}

/* Looks where the pointer is, and gives it back when it is time to. With the lock held. */
static void settle(void) {
    double now = clock_ms(), x, y;
    place(&x, &y);
    /* The one jump to the spot is Pilot's. */
    if (apart(x, y, seen_x, seen_y) > SAME && !(away && (using || !there || apart(x, y, spot_x, spot_y) <= SAME))) moved_at = now;
    double jumped = apart(x, y, seen_x, seen_y);
    seen_x = x;
    seen_y = y;
    if (!away && !given) return;
    if (!using && !sure && let_go() - ups >= ours && (there || given)) {
        sure = 1;
        times[2] = now - since;
    }
    if (given) {
        settle_given(now, x, y);
        return;
    }
    double off = apart(x, y, spot_x, spot_y), off_from = apart(x, y, from_x, from_y);
    if (!there) {
        if (fmin(off, off_from) > SAME && fmin(off, off_from) >= apart(x, y, home_x, home_y)) {
            /* The click hasn't come yet: the pointer is the user's, wherever they take it. */
            home_x = x;
            home_y = y;
            if (!using && now - since > NEVER_MS) away = 0;
            return;
        }
        there = 1;
        there_at = at_end = now;
        times[0] = now - since;
    }
    if (using) return;
    if (jumped > FAR && apart(x, y, home_x, home_y) < fmin(off, off_from)) {
        /* Back at the user's place in one jump, which no hand on a mouse does from the spot. A tablet,
           a shared screen or a program says where the pointer is to be, not how far it is to go: it
           has it back already, and what it moved by isn't to be added once more. */
        away = 0;
        given = 1;
        given_at = now;
        times[1] = now - since;
        left_x = home_x = x;
        left_y = home_y = y;
        return;
    }
    if (!done_at) {
        if (!sure && off_from < off) {
            /* The drag, or the second click, is on its way. */
            if (now - fmax(since, there_at) < UNSURE_MS) {
                at_end = now;
                return;
            }
            was_x = from_x;
            was_y = from_y;
        } else {
            was_x = spot_x;
            was_y = spot_y;
        }
        done_at = fmax(since, at_end);
    }
    double dx = x - was_x, dy = y - was_y;
    int32_t moved = hypot(dx, dy) > SAME;
    /* Nor while the user holds a button there: what they drag would go with it. */
    if (now - done_at < (moved ? least_ms : stays_ms) || pp_held()) return;
    away = 0;
    given = 1;
    given_at = now;
    times[1] = now - since;
    left_x = x;
    left_y = y;
    home_x += moved ? dx : 0;
    home_y += moved ? dy : 0;
    put(home_x, home_y);
}

/* Whether the pointer is given back at all: with Pilot's cursor turned off it stays where Pilot
   clicked. */
void pp_gives_back(int32_t yes) {
    pthread_mutex_lock(&lock);
    on = yes;
    if (!yes) away = given = 0;
    pthread_mutex_unlock(&lock);
}

/* For `tests/cursor_check.uni --stays`: how long the pointer stays where it clicked. */
void pp_stays(double ms) {
    pthread_mutex_lock(&lock);
    stays_ms = ms;
    least_ms = fmin(ms, 25);
    pthread_mutex_unlock(&lock);
}

/* `times`, `waited_ms` and `taken`, for the check. */
void pp_times(double *out) {
    pthread_mutex_lock(&lock);
    for (int i = 0; i < 4; i++) out[i] = times[i];
    out[4] = waited_ms;
    out[5] = taken;
    pthread_mutex_unlock(&lock);
}

/* Waits for the user's hand to pause, if they are using the mouse. Says for how many ms it did. */
int32_t pp_pause(void) {
    double waited = 0;
    for (; on && waited < MOST_MS; waited += 10) {
        pthread_mutex_lock(&lock);
        double still = clock_ms() - moved_at;
        if (fake) fake_now += still < PAUSE_MS ? 10 : 0;
        pthread_mutex_unlock(&lock);
#ifdef __APPLE__
        if (!fake) still = fmin(still, CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, kCGEventScrollWheel) * 1000);
#endif
        if (still >= PAUSE_MS) break;
        if (!fake) usleep(10000);
    }
    pthread_mutex_lock(&lock);
    waits_ms += waited;
    pthread_mutex_unlock(&lock);
    return (int32_t)waited;
}

/* Pilot is about to use the pointer, at (x, y) first, and lets a button go `count` times. */
static void borrow(double x, double y, uint32_t count) {
    pthread_mutex_lock(&lock);
    taken++;
    waited_ms = waits_ms;
    waits_ms = 0;
    if (on) {
        double at_x, at_y;
        settle();
        place(&at_x, &at_y);
        if (!away) {
            home_x = at_x;
            home_y = at_y;
            there = 0;
        } else if (done_at) {
            /* A second click before the pointer was back: the user may have moved it meanwhile. */
            home_x += at_x - was_x;
            home_y += at_y - was_y;
        }
        if (!away || done_at) {
            ups = let_go();
            ours = 0;
            from_x = x;
            from_y = y;
        } else {
            from_x = spot_x;
            from_y = spot_y;
        }
        away = using = 1;
        given = sure = 0;
        times[0] = times[1] = times[2] = -1;
        times[3] = 0;
        done_at = 0;
        ours += count;
        spot_x = x;
        spot_y = y;
        since = clock_ms();
        pthread_cond_signal(&borrowed);
    }
    pthread_mutex_unlock(&lock);
}

/* Pilot has posted all of it, which leaves the pointer at (x, y). */
static void used(double x, double y) {
    pthread_mutex_lock(&lock);
    using = 0;
    spot_x = x;
    spot_y = y;
    since = clock_ms();
    pthread_mutex_unlock(&lock);
}

/* Time has passed. */
void pp_look(void) {
    pthread_mutex_lock(&lock);
    settle();
    pthread_mutex_unlock(&lock);
}

#ifdef __APPLE__
/* Looks for `ms`: every 4 ms while Pilot has the pointer, from the moment it takes it, and otherwise
   not at all. */
void pp_watch(int32_t ms) {
    uint64_t until = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + (uint64_t)ms * 1000000;
    pthread_mutex_lock(&lock);
    for (;;) {
        settle();
        uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        if (now >= until) break;
        long left = (long)(until - now);
        struct timespec t = {0, (away || given) && left > 4000000 ? 4000000 : left};
        pthread_cond_timedwait_relative_np(&borrowed, &lock, &t);
    }
    pthread_mutex_unlock(&lock);
}
#endif

/* Where the pointer is, into `out`, and whether Pilot has it. */
int32_t pp_where(double *out) {
    pthread_mutex_lock(&lock);
    place(&out[0], &out[1]);
    int32_t it = away;
    pthread_mutex_unlock(&lock);
    return it;
}

#ifdef __APPLE__
static void post(CGEventRef e) {
    if (!e) return;
    CGEventPost(kCGHIDEventTap, e);
    CFRelease(e);
}

/* Posted without a source, as programs do. The version that had one, to ask macOS never to hold the
   user's mouse back after an event, changed nothing for them (macOS 27), and a menu that closes when
   the pointer leaves it closed at 4 or 5 of 10 clicks, which it didn't before; it also kept the
   pointer longer, so which of the two did it isn't known. */
static void mouse(CGEventType kind, double x, double y, int32_t right, int64_t count) {
    CGEventRef e = CGEventCreateMouseEvent(NULL, kind, CGPointMake(x, y), right ? kCGMouseButtonRight : kCGMouseButtonLeft);
    if (e && count > 1) CGEventSetIntegerValueField(e, kCGMouseEventClickState, count);
    post(e);
}
#endif

/* Clicks at (x, y), `count` times: 2 is a double click. */
void pp_click(double x, double y, int32_t right, int32_t count) {
    borrow(x, y, (uint32_t)count);
#ifdef __APPLE__
    if (!fake) {
        mouse(kCGEventMouseMoved, x, y, 0, 0);
        for (int32_t n = 1; n <= count; n++) {
            mouse(right ? kCGEventRightMouseDown : kCGEventLeftMouseDown, x, y, right, n);
            mouse(right ? kCGEventRightMouseUp : kCGEventLeftMouseUp, x, y, right, n);
        }
    }
#else
    (void)right;
#endif
    used(x, y);
}

/* Drags from one place to another, in small steps, as a hand would. */
void pp_drag(double x0, double y0, double x1, double y1) {
    borrow(x0, y0, 1);
#ifdef __APPLE__
    if (!fake) {
        mouse(kCGEventMouseMoved, x0, y0, 0, 0);
        mouse(kCGEventLeftMouseDown, x0, y0, 0, 1);
        for (int i = 1; i <= 20; i++) {
            usleep(10000);
            mouse(kCGEventLeftMouseDragged, x0 + (x1 - x0) * i / 20, y0 + (y1 - y0) * i / 20, 0, 1);
        }
        usleep(10000);
        mouse(kCGEventLeftMouseUp, x1, y1, 0, 1);
    }
#endif
    used(x1, y1);
}

/* Turns the wheel over (x, y): positive `lines` towards the top. */
void pp_scroll(double x, double y, int32_t lines) {
    borrow(x, y, 0);
#ifdef __APPLE__
    if (!fake) {
        mouse(kCGEventMouseMoved, x, y, 0, 0);
        /* The wheel goes where the pointer is once the window under it is known: sent at once, the
           first scroll of a saved skill, done as the command was typed, was lost. */
        double hx = 0, hy = 0;
        for (int i = 0; i < 50 && (i < 8 || apart(hx, hy, x, y) > apart(hx, hy, home_x, home_y)); i++) {
            usleep(10000);
            place(&hx, &hy);
        }
        CGEventRef e = CGEventCreateScrollWheelEvent2(NULL, kCGScrollEventUnitLine, 1, lines, 0, 0);
        if (e) CGEventSetLocation(e, CGPointMake(x, y));
        post(e);
    }
#else
    (void)lines;
#endif
    used(x, y);
}

/* A made-up pointer at (x, y), its button held or not, from now on, `later` ms after the last; and
   whether the click posted last is `done`, as macOS counts it. */
void pp_fake(double x, double y, int32_t held, int32_t done, double later) {
    pthread_mutex_lock(&lock);
    fake = 1;
    fake_x = x;
    fake_y = y;
    fake_held = held;
    fake_now += later;
    if (done && (away || given)) fake_ups = ups + ours;
    pthread_mutex_unlock(&lock);
}

/* A click posted to one program and window, which leaves the pointer alone. Not used: in a browser it
   lands nowhere (`tests/cursor_check.uni` counts it). */
void pp_post_click(int32_t pid, int64_t window, double x, double y) {
#ifdef __APPLE__
    CGEventType kinds[2] = {kCGEventLeftMouseDown, kCGEventLeftMouseUp};
    for (int i = 0; i < 2; i++) {
        CGEventRef e = CGEventCreateMouseEvent(NULL, kinds[i], CGPointMake(x, y), kCGMouseButtonLeft);
        if (!e) return;
        CGEventSetIntegerValueField(e, kCGMouseEventClickState, 1);
        /* Which window it is for, as the window server says of a real one. */
        CGEventSetIntegerValueField(e, kCGMouseEventWindowUnderMousePointer, window);
        CGEventSetIntegerValueField(e, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, window);
        CGEventPostToPid(pid, e);
        CFRelease(e);
    }
#else
    (void)pid;
    (void)window;
    (void)x;
    (void)y;
#endif
}
