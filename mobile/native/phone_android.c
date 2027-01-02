/* The phone's own parts on Android, for the files of app/ that end in .android.uni: the functions that the other
   files here have for an iPhone, each passed on to a method in Java (android/pilot/phone, which the app carries
   compiled). Any thread may call them; the ones that wait for a person say so. */

#include <android/native_activity.h>
#include <jni.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "phone_android.h"

/* uni's: the activity showing now, or NULL. */
ANativeActivity *uni_android_app(void);
void ph_crashed(const char *words);

static JavaVM *vm;
static pthread_key_t attached;
static pthread_once_t once = PTHREAD_ONCE_INIT;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static jclass keys, files, things, eyes;

static void leave(void *env) {
    (void)env;
    if (vm) (*vm)->DetachCurrentThread(vm);
}

static void begin(void) { pthread_key_create(&attached, leave); }

/* This thread's way into Java, which it keeps until it ends. */
static JNIEnv *java(void) {
    JNIEnv *env = NULL;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6) == JNI_OK) return env;
    if ((*vm)->AttachCurrentThread(vm, &env, NULL) != JNI_OK) return NULL;
    pthread_once(&once, begin);
    pthread_setspecific(attached, env);
    return env;
}

static int learn(JNIEnv *env, jclass c);

static void JNICALL crashed(JNIEnv *env, jclass c, jbyteArray words) {
    (void)c;
    char b[6000];
    jsize n = (*env)->GetArrayLength(env, words);
    if (n > (jsize)sizeof b - 1) n = sizeof b - 1;
    (*env)->GetByteArrayRegion(env, words, 0, n, (jbyte *)b);
    b[n] = 0;
    ph_crashed(b);
}

static jclass find(JNIEnv *env, jobject loader, jmethodID load, const char *name) {
    jstring s = (*env)->NewStringUTF(env, name);
    jclass c = (*env)->CallObjectMethod(env, loader, load, s);
    if ((*env)->ExceptionCheck(env) || !c) return NULL;
    return (*env)->NewGlobalRef(env, c);
}

/* The classes of the app's, which only its own loader knows; once. */
static int known(JNIEnv *env, jobject activity) {
    pthread_mutex_lock(&lock);
    if (!things) {
        jclass c = (*env)->GetObjectClass(env, activity);
        jobject loader = (*env)->CallObjectMethod(env, activity, (*env)->GetMethodID(env, c, "getClassLoader", "()Ljava/lang/ClassLoader;"));
        jmethodID load = (*env)->GetMethodID(env, (*env)->GetObjectClass(env, loader), "loadClass", "(Ljava/lang/String;)Ljava/lang/Class;");
        jclass t = NULL;
        keys = find(env, loader, load, "pilot.phone.Keys");
        if (keys) files = find(env, loader, load, "pilot.phone.Files");
        if (files) t = find(env, loader, load, "pilot.phone.Things");
        JNINativeMethod m = {"crashed", "([B)V", (void *)crashed};
        if (t) eyes = find(env, loader, load, "pilot.phone.Eyes");
        if (eyes && learn(env, eyes) && (*env)->RegisterNatives(env, t, &m, 1) == 0) things = t;
        if (!things) {
            (*env)->ExceptionDescribe(env);
            (*env)->ExceptionClear(env);
        }
    }
    int ok = things != NULL;
    pthread_mutex_unlock(&lock);
    return ok;
}

/* ---- A call: `in` to begin, `out` to end, whatever happened between. */

typedef struct {
    JNIEnv *env;
    jobject activity;
} call;

static int in(call *c) {
    ANativeActivity *a = uni_android_app();
    if (!a) return 0;
    vm = a->vm;
    c->env = java();
    if (!c->env || (*c->env)->PushLocalFrame(c->env, 24) != 0) return 0;
    c->activity = (*c->env)->NewLocalRef(c->env, a->clazz);
    if (c->activity && known(c->env, c->activity)) return 1;
    (*c->env)->PopLocalFrame(c->env, NULL);
    return 0;
}

/* Whether Java threw something; with `why`, what it says goes there, and to the phone's log otherwise. */
static int threw(call *c, char *why, int64_t cap) {
    JNIEnv *env = c->env;
    jthrowable t = (*env)->ExceptionOccurred(env);
    if (!t) return 0;
    if (!why) (*env)->ExceptionDescribe(env);
    (*env)->ExceptionClear(env);
    if (why && cap > 0) {
        jstring s = (*env)->CallObjectMethod(env, t, (*env)->GetMethodID(env, (*env)->GetObjectClass(env, t), "toString", "()Ljava/lang/String;"));
        const char *w = s && !(*env)->ExceptionCheck(env) ? (*env)->GetStringUTFChars(env, s, NULL) : NULL;
        snprintf(why, (size_t)cap, "%s", w ? w : "no reason was given");
        if (w) (*env)->ReleaseStringUTFChars(env, s, w);
        (*env)->ExceptionClear(env);
    }
    return 1;
}

static void out(call *c) {
    threw(c, NULL, 0);
    (*c->env)->PopLocalFrame(c->env, NULL);
}

#define ACTIVITY "Landroid/app/Activity;"
#define STRING "Ljava/lang/String;"

static jmethodID at(call *c, jclass k, const char *name, const char *type) { return (*c->env)->GetStaticMethodID(c->env, k, name, type); }

static jbyteArray array(call *c, const uint8_t *b, int64_t n) {
    jbyteArray a = (*c->env)->NewByteArray(c->env, (jsize)n);
    if (a) (*c->env)->SetByteArrayRegion(c->env, a, 0, (jsize)n, (const jbyte *)b);
    return a;
}

/* A string of Java's from text of ours, whose emoji JNI's own way would break. */
static jstring text(call *c, const char *s) {
    JNIEnv *env = c->env;
    jclass k = (*env)->FindClass(env, "java/lang/String");
    return (*env)->NewObject(env, k, (*env)->GetMethodID(env, k, "<init>", "([BLjava/lang/String;)V"), array(c, (const uint8_t *)s, (int64_t)strlen(s)), (*env)->NewStringUTF(env, "UTF-8"));
}

/* Java's bytes in `to` when they fit; how many there are, or -1 for none or too many. */
static int64_t bytes(call *c, jbyteArray a, uint8_t *to, int64_t cap) {
    if (threw(c, NULL, 0) || !a) return -1;
    jsize n = (*c->env)->GetArrayLength(c->env, a);
    if (n > cap) return -1;
    (*c->env)->GetByteArrayRegion(c->env, a, 0, n, (jbyte *)to);
    return n;
}

static int64_t string(call *c, jstring s, uint8_t *to, int64_t cap) {
    JNIEnv *env = c->env;
    if (threw(c, NULL, 0) || !s) return -1;
    return bytes(c, (*env)->CallObjectMethod(env, s, (*env)->GetMethodID(env, (*env)->FindClass(env, "java/lang/String"), "getBytes", "(Ljava/lang/String;)[B"), (*env)->NewStringUTF(env, "UTF-8")), to, cap);
}

/* ---- Keys and the phone's owner (Keys.java). Not for the main thread; the program has one of its own. */

int32_t ph_key_make(uint8_t *to, char *why, int64_t cap) {
    call c;
    if (!in(&c)) return 0;
    jbyteArray a = (*c.env)->CallStaticObjectMethod(c.env, keys, at(&c, keys, "make", "(" ACTIVITY ")[B"), c.activity);
    int ok = !threw(&c, why, cap) && bytes(&c, a, to, 65) == 65;
    out(&c);
    return ok;
}

int32_t ph_key_agree(const uint8_t *other, uint8_t *to) {
    call c;
    if (!in(&c)) return 0;
    jbyteArray a = (*c.env)->CallStaticObjectMethod(c.env, keys, at(&c, keys, "agree", "(" ACTIVITY "[B)[B"), c.activity, array(&c, other, 65));
    int ok = bytes(&c, a, to, 32) == 32;
    out(&c);
    return ok;
}

/* 1 yes, 0 no, -1 when nothing on the phone can tell. Waits for the person. */
int32_t ph_owner(const char *reason) {
    call c;
    if (!in(&c)) return 0;
    int32_t r = (*c.env)->CallStaticIntMethod(c.env, keys, at(&c, keys, "owner", "(" ACTIVITY STRING ")I"), c.activity, text(&c, reason));
    if (threw(&c, NULL, 0)) r = 0;
    out(&c);
    return r;
}

/* As an iPhone's: 1 when the owner signed; 0 when they said no; -1 with no screen lock; -2 for anything else. */
int32_t ph_key_confirm(const uint8_t *ask, int64_t n, const char *reason, uint8_t *open, uint8_t *sig, int64_t sig_cap, int64_t *sig_n, char *why, int64_t cap) {
    int32_t who = ph_owner(reason);
    if (who != 1) return who;
    call c;
    if (!in(&c)) return -2;
    uint8_t both[65 + 128];
    jbyteArray a = (*c.env)->CallStaticObjectMethod(c.env, keys, at(&c, keys, "confirm", "([B)[B"), array(&c, ask, n));
    int64_t got = threw(&c, why, cap) ? -1 : bytes(&c, a, both, sizeof both);
    out(&c);
    if (got <= 65 || got - 65 > sig_cap) return -2;
    memcpy(open, both, 65);
    memcpy(sig, both + 65, (size_t)(got - 65));
    *sig_n = got - 65;
    return 1;
}

int32_t ph_keep(const uint8_t *data, int64_t n) {
    call c;
    if (!in(&c)) return 0;
    (*c.env)->CallStaticVoidMethod(c.env, keys, at(&c, keys, "keep", "(" ACTIVITY "[B)V"), c.activity, array(&c, data, n));
    int ok = !threw(&c, NULL, 0);
    out(&c);
    return ok;
}

int64_t ph_kept(uint8_t *to, int64_t cap) {
    call c;
    if (!in(&c)) return 0;
    int64_t n = bytes(&c, (*c.env)->CallStaticObjectMethod(c.env, keys, at(&c, keys, "kept", "(" ACTIVITY ")[B"), c.activity), to, cap);
    out(&c);
    return n < 0 ? 0 : n;
}

void ph_forget(void) {
    call c;
    if (!in(&c)) return;
    (*c.env)->CallStaticVoidMethod(c.env, keys, at(&c, keys, "forget", "(" ACTIVITY ")V"), c.activity);
    out(&c);
}

/* ---- Photos and files (Files.java). */

void ph_pick(int32_t what, int64_t most) {
    call c;
    if (!in(&c)) return;
    (*c.env)->CallStaticVoidMethod(c.env, files, at(&c, files, "pick", "(" ACTIVITY "IJ)V"), c.activity, (jint)what, (jlong)most);
    out(&c);
}

/* The copies' paths, a line each, and how long that is; -1 while the page is up. */
int64_t ph_picked(uint8_t *to, int64_t cap) {
    call c;
    if (!in(&c)) return 0;
    jstring s = (*c.env)->CallStaticObjectMethod(c.env, files, at(&c, files, "picked", "()" STRING));
    int64_t n = !threw(&c, NULL, 0) && !s ? -1 : string(&c, s, to, cap);
    if (s && n < 0) n = 0;
    out(&c);
    return n;
}

int64_t ph_small(const char *path, uint8_t *to, int64_t cap) {
    call c;
    if (!in(&c)) return 0;
    int64_t n = bytes(&c, (*c.env)->CallStaticObjectMethod(c.env, files, at(&c, files, "small", "(" STRING ")[B"), text(&c, path)), to, cap);
    out(&c);
    return n < 0 ? 0 : n;
}

static void with_text(jclass *k, const char *method, const char *words) {
    call c;
    if (!in(&c)) return;
    (*c.env)->CallStaticVoidMethod(c.env, *k, at(&c, *k, method, "(" ACTIVITY STRING ")V"), c.activity, text(&c, words));
    out(&c);
}

void ph_show(const char *path) { with_text(&files, "show", path); }
void ph_share(const char *words) { with_text(&files, "share", words); }

/* ---- Small things (Things.java). */

void ph_say(const char *words) { with_text(&things, "say", words); }
void ph_open(const char *address) { with_text(&things, "open", address); }
void ph_copy(const char *words) { with_text(&things, "copy", words); }

void ph_feel(int32_t kind) {
    call c;
    if (!in(&c)) return;
    (*c.env)->CallStaticVoidMethod(c.env, things, at(&c, things, "feel", "(" ACTIVITY "I)V"), c.activity, (jint)kind);
    out(&c);
}

void ph_stay_on(int32_t on) {
    call c;
    if (!in(&c)) return;
    (*c.env)->CallStaticVoidMethod(c.env, things, at(&c, things, "stayOn", "(" ACTIVITY "Z)V"), c.activity, (jboolean)(on != 0));
    out(&c);
}

int64_t ph_pasted(uint8_t *to, int64_t cap) {
    call c;
    if (!in(&c)) return 0;
    int64_t n = string(&c, (*c.env)->CallStaticObjectMethod(c.env, things, at(&c, things, "pasted", "(" ACTIVITY ")" STRING), c.activity), to, cap);
    out(&c);
    return n < 0 ? 0 : n;
}

int32_t ph_twelve(void) {
    call c;
    if (!in(&c)) return 0;
    int32_t r = (*c.env)->CallStaticBooleanMethod(c.env, things, at(&c, things, "twelve", "(" ACTIVITY ")Z"), c.activity);
    out(&c);
    return r;
}

int64_t ph_networks(void) {
    call c;
    if (!in(&c)) return 0;
    int64_t n = (*c.env)->CallStaticLongMethod(c.env, things, at(&c, things, "networks", "(" ACTIVITY ")J"), c.activity);
    if (threw(&c, NULL, 0)) n = 0;
    out(&c);
    return n;
}

void ph_cover(void) {
    call c;
    if (!in(&c)) return;
    (*c.env)->CallStaticVoidMethod(c.env, things, at(&c, things, "cover", "(" ACTIVITY ")V"), c.activity);
    out(&c);
}

void ph_exceptions(void) {
    call c;
    if (!in(&c)) return;
    (*c.env)->CallStaticVoidMethod(c.env, things, at(&c, things, "exceptions", "()V"));
    out(&c);
}

/* The app's files are in no backup at all (`backup = false` in uni.toml). */
void ph_stays(const char *path) { (void)path; }

/* What is the app's own and in memory now, in bytes, with what was put away packed. */
int64_t ph_memory(void) {
    FILE *f = fopen("/proc/self/status", "r");
    char line[200];
    long long all = 0, kb;
    if (!f) return 0;
    while (fgets(line, sizeof line, f)) {
        if (sscanf(line, "RssAnon: %lld", &kb) == 1 || sscanf(line, "VmSwap: %lld", &kb) == 1) all += kb;
    }
    fclose(f);
    return all * 1024;
}

/* ---- The camera (Eyes.java): its newest picture upright, in memory the window draws from, and its light for the
   one that looks for the code (app/qr_read.uni), which takes the newest each time it is ready. */

enum { OFF, STARTING, SEEING };

/* `painting` is held while a picture is written, which takes some milliseconds, and `eye` only for a moment; who
   takes both takes `painting` first. */
static pthread_mutex_t painting = PTHREAD_MUTEX_INITIALIZER, eye = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t came = PTHREAD_COND_INITIALIZER;
static int state;
static int64_t run, shown;
static ph_ring camera;
static AHardwareBuffer *newest;
static uint8_t *light;
static size_t light_room;
static int32_t light_w, light_h;
static int light_new;
static char code[2048];

static void JNICALL became(JNIEnv *env, jclass c, jint to) {
    (void)env, (void)c;
    pthread_mutex_lock(&eye);
    if (state != OFF) state = to;
    pthread_mutex_unlock(&eye);
}

static void JNICALL seen(JNIEnv *env, jclass c, jobject y, jobject cb, jobject cr, jint y_row, jint c_row, jint c_step, jint w, jint h, jint turn) {
    (void)c;
    ph_planes p = {(*env)->GetDirectBufferAddress(env, y), (*env)->GetDirectBufferAddress(env, cb), (*env)->GetDirectBufferAddress(env, cr), y_row, c_row, c_step, w, h, 1};
    if (!p.y || !p.cb || !p.cr) return;
    pthread_mutex_lock(&painting);
    pthread_mutex_lock(&eye);
    int on = state != OFF, wants = on && !light_new;
    pthread_mutex_unlock(&eye);
    if (on) {
        AHardwareBuffer *b = ph_ring_put(&camera, &p, turn);
        size_t need = (size_t)w * (size_t)h;
        /* Nobody reads the light while `light_new` is not set. */
        if (wants && light_room < need) {
            free(light);
            light = malloc(need);
            light_room = light ? need : 0;
        }
        if (wants && light) {
            for (jint i = 0; i < h; i++) memcpy(light + (size_t)i * (size_t)w, p.y + (size_t)i * (size_t)y_row, (size_t)w);
        }
        pthread_mutex_lock(&eye);
        if (b && state != OFF) {
            newest = b;
            state = SEEING;
            shown++;
        }
        if (wants && light) {
            light_w = w;
            light_h = h;
            light_new = 1;
            pthread_cond_signal(&came);
        }
        pthread_mutex_unlock(&eye);
    }
    pthread_mutex_unlock(&painting);
}

static int learn(JNIEnv *env, jclass c) {
#define BUFFER "Ljava/nio/ByteBuffer;"
    JNINativeMethod m[] = {{"seen", "(" BUFFER BUFFER BUFFER "IIIIII)V", (void *)seen}, {"became", "(I)V", (void *)became}};
    return (*env)->RegisterNatives(env, c, m, 2) == 0;
}

/* Starts it; the number of this time, for `ph_camera_light`. */
int64_t ph_camera_open(void) {
    pthread_mutex_lock(&eye);
    int64_t mine = ++run;
    state = STARTING;
    code[0] = 0;
    light_new = 0;
    pthread_mutex_unlock(&eye);
    call c;
    if (!in(&c)) return mine;
    (*c.env)->CallStaticVoidMethod(c.env, eyes, at(&c, eyes, "open", "(" ACTIVITY ")V"), c.activity);
    out(&c);
    return mine;
}

void ph_camera_close(void) {
    pthread_mutex_lock(&painting);
    pthread_mutex_lock(&eye);
    run++;
    state = OFF;
    ph_ring_free(&camera);
    newest = NULL;
    free(light);
    light = NULL;
    light_room = 0;
    light_new = 0;
    pthread_cond_broadcast(&came);
    pthread_mutex_unlock(&eye);
    pthread_mutex_unlock(&painting);
    call c;
    if (!in(&c)) return;
    (*c.env)->CallStaticVoidMethod(c.env, eyes, at(&c, eyes, "close", "()V"));
    out(&c);
}

/* As an iPhone's (phone_camera.m): how it goes, the newest picture and its number, and the code's text, once. */
int32_t ph_camera_look(int64_t *surface, int64_t *n, uint8_t *to, int64_t cap) {
    pthread_mutex_lock(&eye);
    int s = state;
    *surface = s == SEEING ? (int64_t)(intptr_t)newest : 0;
    *n = shown;
    snprintf((char *)to, (size_t)cap, "%s", code);
    code[0] = 0;
    pthread_mutex_unlock(&eye);
    return s;
}

/* Waits for the next picture's light, and gives its width with its height in `h`; 0 when the camera was closed
   since `mine`, and -1 for one larger than `cap`. */
int64_t ph_camera_light(int64_t mine, uint8_t *to, int64_t cap, int64_t *h) {
    int64_t w = 0;
    pthread_mutex_lock(&eye);
    while (mine == run && !light_new) pthread_cond_wait(&came, &eye);
    if (mine == run) {
        int64_t n = (int64_t)light_w * light_h;
        w = n <= cap ? light_w : -1;
        *h = light_h;
        if (n <= cap) memcpy(to, light, (size_t)n);
        light_new = 0;
    }
    pthread_mutex_unlock(&eye);
    return w;
}

/* What the code said, for `ph_camera_look`. */
void ph_camera_read(int64_t mine, const char *words) {
    pthread_mutex_lock(&eye);
    if (mine == run) snprintf(code, sizeof code, "%s", words);
    pthread_mutex_unlock(&eye);
}
