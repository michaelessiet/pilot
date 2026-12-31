/* The mouse as Pilot uses it: the user's pointer, borrowed for a click and given back.

   A click that Accessibility can't do is done with the mouse, and macOS has one: the pointer goes to
   the spot and the button is pressed there. The user may be using it. So where they have it is kept,
   and a moment after the click it is put back there: moved in the meantime, by as much further. The
   click itself waits for none of this: `pp_look`, called by the thread that watches the user
   (`watch_user` in pilot_voice.c), gives it back.

   macOS does what is posted when it gets to it, which may be much later on a busy Mac. So the time
   since the click says little. Until the pointer jumps to the spot it is still the user's, and what
   they do with it is followed; then the system's count of buttons let go says when the click is done.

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

/* How long the pointer stays where it clicked once the click is done, in ms: an app may ask where it
   is as it handles the click, and not only the click itself. */
static const double STAYS_MS = 120;
/* The least of it once the user moves the mouse, who then has it back at once. */
static const double LEAST_MS = 40;
/* The pointer is at the spot for so long and the count doesn't say that the click is done: it is
   given back all the same, and a part of the click may still come. */
static const double UNSURE_MS = 400;
/* A click that didn't move the pointer by then won't: there is nothing to give back. */
static const double NEVER_MS = 5000;
/* For so long after it was given back, a pointer on the very spot again was put there by a part of
   the click that came late. */
static const double AGAIN_MS = 600;
/* Closer than this is the same place: the system may keep whole points. */
static const double SAME = 1.5;
/* Between two looks a hand doesn't go from further than FAR to nearer than NEAR of the spot. */
static const double NEAR = 12, FAR = 60;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static int32_t on;
/* Whether the pointer is away, or about to be; whether Pilot is still posting; whether the pointer
   has come to the spot; and whether it was just given back, with the click known to be done or not. */
static int32_t away, using, there, given, sure;
/* Where the user had it last, where Pilot's click or drag starts, and where it leaves the pointer. */
static double home_x, home_y, from_x, from_y, spot_x, spot_y;
/* When Pilot was done posting, when the pointer was seen there, when the click was found done (0 for
   not yet), and when the pointer was given back. */
static double since, there_at, done_at, given_at;
/* How often buttons were let go before the click, and how often Pilot lets one go. */
static uint32_t ups, ours;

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
    fake_x = x;
    fake_y = y;
#ifdef __APPLE__
    if (fake) return;
    /* A warp too holds the user's mouse back for a quarter of a second, on some versions of macOS
       whatever is said of it after. The interval is an old call, and there is no other for a warp. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CGSetLocalEventsSuppressionInterval(0);
    CGWarpMouseCursorPosition(CGPointMake(x, y));
    CGSetLocalEventsSuppressionInterval(0.25);
#pragma clang diagnostic pop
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
    double off = apart(x, y, spot_x, spot_y);
    int32_t late = apart(home_x, home_y, spot_x, spot_y) > FAR && off <= (sure ? SAME : NEAR);
    if (!late) {
        home_x = x;
        home_y = y;
    } else if (!pp_held()) {
        home_x += x - spot_x;
        home_y += y - spot_y;
        put(home_x, home_y);
    }
    int32_t done = sure || let_go() - ups >= ours;
    if (now - given_at > (done ? AGAIN_MS : NEVER_MS)) given = 0;
}

/* Looks where the pointer is, and gives it back when it is time to. With the lock held. */
static void settle(void) {
    if (!away && !given) return;
    double now = clock_ms(), x, y;
    place(&x, &y);
    if (given) {
        settle_given(now, x, y);
        return;
    }
    if (!there) {
        double off = fmin(apart(x, y, spot_x, spot_y), apart(x, y, from_x, from_y));
        if (off > SAME && off >= apart(x, y, home_x, home_y)) {
            /* The click hasn't come yet: the pointer is the user's, wherever they take it. */
            home_x = x;
            home_y = y;
            if (!using && now - since > NEVER_MS) away = 0;
            return;
        }
        there = 1;
        there_at = now;
    }
    if (using) return;
    if (!done_at) {
        sure = let_go() - ups >= ours;
        if (!sure && now - fmax(since, there_at) < UNSURE_MS) return;
        done_at = now;
        /* Not known to be done, a drag or a second click may not have left where it started. */
        if (!sure && apart(x, y, from_x, from_y) < apart(x, y, spot_x, spot_y)) {
            spot_x = from_x;
            spot_y = from_y;
        }
    }
    double dx = x - spot_x, dy = y - spot_y;
    int32_t moved = hypot(dx, dy) > SAME;
    /* Nor while the user holds a button there: what they drag would go with it. */
    if (now - done_at < (moved ? LEAST_MS : STAYS_MS) || pp_held()) return;
    away = 0;
    given = 1;
    given_at = now;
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

/* Pilot is about to use the pointer, at (x, y) first, and lets a button go `count` times. */
static void borrow(double x, double y, uint32_t count) {
    pthread_mutex_lock(&lock);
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
            home_x += at_x - spot_x;
            home_y += at_y - spot_y;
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
        given = 0;
        done_at = 0;
        ours += count;
        spot_x = x;
        spot_y = y;
        since = clock_ms();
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

/* Time has passed. Says whether to look again soon. */
int32_t pp_look(void) {
    if (!away && !given) return 0;
    pthread_mutex_lock(&lock);
    settle();
    int32_t soon = away || given;
    pthread_mutex_unlock(&lock);
    return soon;
}

/* Where the pointer is, into `out`, and whether Pilot has it. */
int32_t pp_where(double *out) {
    pthread_mutex_lock(&lock);
    place(&out[0], &out[1]);
    int32_t it = away;
    pthread_mutex_unlock(&lock);
    return it;
}

#ifdef __APPLE__
/* What Pilot's mouse events come from. By Apple's documentation macOS may hold the user's own mouse
   and keyboard back for a quarter of a second after each event a program posts, and all through a
   drag, unless their source says otherwise: this one lets theirs through. */
static CGEventSourceRef source(void) {
    static CGEventSourceRef it;
    if (!it && (it = CGEventSourceCreate(kCGEventSourceStateCombinedSessionState))) {
        CGEventFilterMask theirs = kCGEventFilterMaskPermitLocalMouseEvents | kCGEventFilterMaskPermitLocalKeyboardEvents | kCGEventFilterMaskPermitSystemDefinedEvents;
        CGEventSourceSetLocalEventsSuppressionInterval(it, 0);
        CGEventSourceSetLocalEventsFilterDuringSuppressionState(it, theirs, kCGEventSuppressionStateSuppressionInterval);
        CGEventSourceSetLocalEventsFilterDuringSuppressionState(it, theirs, kCGEventSuppressionStateRemoteMouseDrag);
    }
    return it;
}

static void post(CGEventRef e) {
    if (!e) return;
    CGEventPost(kCGHIDEventTap, e);
    CFRelease(e);
}

static void mouse(CGEventType kind, double x, double y, int32_t right, int64_t count) {
    CGEventRef e = CGEventCreateMouseEvent(source(), kind, CGPointMake(x, y), right ? kCGMouseButtonRight : kCGMouseButtonLeft);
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
        CGEventRef e = CGEventCreateScrollWheelEvent2(source(), kCGScrollEventUnitLine, 1, lines, 0, 0);
        if (e) CGEventSetLocation(e, CGPointMake(x, y));
        post(e);
    }
#else
    (void)lines;
#endif
    used(x, y);
}

/* Tells macOS that the pointer is where it is, from `source`, or as programs do by default: for
   `tests/cursor_check.uni --hand`, to see whether the user's mouse stops for it. */
void pp_nudge(int32_t default_way) {
#ifdef __APPLE__
    if (fake) return;
    double x, y;
    place(&x, &y);
    post(CGEventCreateMouseEvent(default_way ? NULL : source(), kCGEventMouseMoved, CGPointMake(x, y), kCGMouseButtonLeft));
#else
    (void)default_way;
#endif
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
