/* The user's pointer, borrowed for a click and given back.

   A click that Accessibility can't do is done with the mouse, and macOS has one: the pointer goes to
   the spot and the button is pressed there. The user may be using it. So where it was is kept, and
   a moment after the click it is put back there: moved in the meantime, by as much further. The
   click itself waits for none of this: `pp_look`, called some 30 times a second by the thread that
   watches the user (`watch_user` in pilot_voice.c), gives it back.

   It is put back with a warp, which tells no app that the pointer moved: a menu in a web page that
   closes when the pointer leaves it stays open until the user moves the mouse again.

   Only public calls. In the tests, and where there is no Mac, a made-up pointer stands in for the
   real one (`pp_fake`), which is then never touched. */
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <time.h>
#ifdef __APPLE__
#include <ApplicationServices/ApplicationServices.h>
#endif

/* How long the pointer stays where it clicked, in ms: an app may ask where it is as it handles the
   click, and not only the click itself. */
static const double STAYS_MS = 120;
/* The least of it once the user moves the mouse, who then has it back at once. */
static const double LEAST_MS = 40;
/* A click that didn't bring the pointer to its spot by then didn't move it: nothing to give back. */
static const double NEVER_MS = 250;
/* Closer than this is the same place: the system may keep whole points. */
static const double SAME = 1.5;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static int32_t on;
/* Whether the pointer is away; where the user had it, and where Pilot's click put it, when. */
static int32_t away;
static double home_x, home_y, spot_x, spot_y, since;

static int32_t fake;
static double fake_x, fake_y;
static int32_t fake_held;
static double fake_now;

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
    CGWarpMouseCursorPosition(CGPointMake(x, y));
    /* Without this the mouse moves nothing for a quarter of a second after a warp. */
    CGAssociateMouseAndMouseCursorPosition(true);
#endif
}

static double apart(double ax, double ay, double bx, double by) {
    return hypot(ax - bx, ay - by);
}

/* Whether the user holds a mouse button down now: a click then would drop what they drag. */
int32_t pp_held(void) {
#ifdef __APPLE__
    if (!fake) return CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft) || CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonRight);
#endif
    return fake_held;
}

/* Gives the pointer back, if it is away and it is time to. With the lock held. */
static void settle(double now) {
    if (!away) return;
    double x, y;
    place(&x, &y);
    double went = now - since;
    /* The click's own move may still be on its way: the pointer is where the user has it. */
    if (apart(x, y, home_x, home_y) < apart(x, y, spot_x, spot_y)) {
        if (went > NEVER_MS) away = 0;
        return;
    }
    double dx = x - spot_x, dy = y - spot_y;
    int32_t moved = hypot(dx, dy) > SAME;
    /* Nor while the user holds a button there: what they drag would go with it. */
    if (went < (moved ? LEAST_MS : STAYS_MS) || pp_held()) return;
    away = 0;
    put(home_x + (moved ? dx : 0), home_y + (moved ? dy : 0));
}

/* Whether the pointer is given back at all: with Pilot's cursor turned off it stays where Pilot
   clicked. */
void pp_gives_back(int32_t yes) {
    pthread_mutex_lock(&lock);
    on = yes;
    if (!yes) away = 0;
    pthread_mutex_unlock(&lock);
}

/* Pilot is about to use the pointer. */
void pp_borrow(void) {
    pthread_mutex_lock(&lock);
    double x, y;
    place(&x, &y);
    if (on && !away) {
        home_x = x;
        home_y = y;
    } else if (on && apart(x, y, spot_x, spot_y) < apart(x, y, home_x, home_y) && apart(x, y, spot_x, spot_y) > SAME) {
        /* A second click before the pointer was back, and the user moved it meanwhile. */
        home_x += x - spot_x;
        home_y += y - spot_y;
    }
    pthread_mutex_unlock(&lock);
}

/* Pilot has used it, and left it at (x, y). */
void pp_used(double x, double y) {
    pthread_mutex_lock(&lock);
    if (on) {
        away = 1;
        spot_x = x;
        spot_y = y;
        since = clock_ms();
    }
    if (fake) {
        fake_x = x;
        fake_y = y;
    }
    pthread_mutex_unlock(&lock);
}

/* Time has passed. */
void pp_look(void) {
    if (!away) return;
    pthread_mutex_lock(&lock);
    settle(clock_ms());
    pthread_mutex_unlock(&lock);
}

/* Whether it is away, for the tests and `--cursor-check`; and where it is, into `out`. */
int32_t pp_where(double *out) {
    pthread_mutex_lock(&lock);
    place(&out[0], &out[1]);
    int32_t it = away;
    pthread_mutex_unlock(&lock);
    return it;
}

/* A made-up pointer at (x, y), its button held or not, from now on, `later` ms after the last. */
void pp_fake(double x, double y, int32_t held, double later) {
    pthread_mutex_lock(&lock);
    fake = 1;
    fake_x = x;
    fake_y = y;
    fake_held = held;
    fake_now += later;
    pthread_mutex_unlock(&lock);
}

/* A click posted to one program and window, which leaves the pointer alone. Not used yet: whether
   it lands in web pages and in windows that an app draws itself is what `--cursor-check` counts. */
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
