/* The door between Pilot and Pilot Code (pilot/door.uni): a socket in your home folder rather than
   a port, so that no page in a browser and no other user of the Mac can reach it, and the system
   says which program is at the other end of each connection. Nothing here knows what is said, and
   nothing here waits: uni runs as many threads as the Mac has cores beside those it knows to wait, and
   one that waited in C would keep others from starting (pilot/door.uni waits, with `rest`). */

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/un.h>
#include <unistd.h>

#ifdef __APPLE__
#include <dlfcn.h>
#include <libproc.h>
#include <sys/proc_info.h>
#else
/* What glibc keeps behind _GNU_SOURCE, as Linux has it. */
struct pd_peer {
    int32_t pid;
    uint32_t uid;
    uint32_t gid;
};
#ifndef SO_PEERCRED
#define SO_PEERCRED 17
#endif
#endif

#if defined(__APPLE__) && !defined(LOCAL_PEERTOKEN)
#define LOCAL_PEERTOKEN 0x006
#endif

#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0
#endif

static int32_t placed(const char *path, struct sockaddr_un *at) {
    memset(at, 0, sizeof *at);
    at->sun_family = AF_UNIX;
    if (strlen(path) >= sizeof at->sun_path) return 0;
    strcpy(at->sun_path, path);
    return 1;
}

static int32_t own_socket(void) {
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    /* Not for the programs an agent or Pilot runs. */
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    return fd;
}

/* Has writing to an end that is gone fail, rather than end this program. 0 when it can't: macOS refuses
   it for a connection whose other end has left already. */
static int32_t quiet_end(int32_t fd) {
#ifdef SO_NOSIGPIPE
    int on = 1;
    return setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on) == 0;
#else
    (void)fd;
    return 1;
#endif
}

/* Room for a long answer in one go: macOS gives a socket like this 8 KB. */
static void roomy(int32_t fd) {
    int size = 262144;
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &size, sizeof size);
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, sizeof size);
}

/* A connection to `path`; -1 when nobody listens there. */
int32_t pd_connect(const char *path) {
    struct sockaddr_un at;
    if (!placed(path, &at)) return -1;
    int32_t fd = own_socket();
    if (fd < 0) return -1;
    if (!quiet_end(fd)) {
        close(fd);
        return -1;
    }
    roomy(fd);
    if (connect(fd, (struct sockaddr *)&at, sizeof at) != 0) {
        close(fd);
        return -1;
    }
    fcntl(fd, F_SETFL, O_NONBLOCK);
    return fd;
}

/* Has macOS keep this program at its usual pace while its window is covered or hidden, which Pilot Code's
   is when you talk to Pilot: App Nap would have it look at the door, and its agents go on, seconds
   apart. The Mac still sleeps when it would. */
static void stay_awake(void) {
#ifdef __APPLE__
    static void *kept;
    if (kept) return;
    void *(*class_of)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "objc_getClass");
    void *(*name_of)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "sel_registerName");
    void *send = dlsym(RTLD_DEFAULT, "objc_msgSend");
    if (!class_of || !name_of || !send) return;
    void *info = class_of("NSProcessInfo"), *string = class_of("NSString");
    if (!info || !string) return;
    void *(*ask)(void *, void *) = (void *(*)(void *, void *))send;
    void *(*text)(void *, void *, const char *) = (void *(*)(void *, void *, const char *))send;
    void *(*begin)(void *, void *, uint64_t, void *) = (void *(*)(void *, void *, uint64_t, void *))send;
    void *why = text(string, name_of("stringWithUTF8String:"), "Agents are at work, and Pilot may ask about them");
    void *self = ask(info, name_of("processInfo"));
    if (!self || !why) return;
    /* NSActivityUserInitiatedAllowingIdleSystemSleep */
    void *got = begin(self, name_of("beginActivityWithOptions:reason:"), 0x00FFFFFFull & ~(1ull << 20), why);
    if (got) kept = ask(got, name_of("retain"));
#endif
}

/* Listens at `path`, for this user alone; -2 when another program does already, -1 when it can't. */
int32_t pd_listen(const char *path) {
    struct sockaddr_un at;
    if (!placed(path, &at)) return -1;
    int32_t there = pd_connect(path);
    if (there >= 0) {
        close(there);
        return -2;
    }
    /* One left by a program that ended without a word. Never anything but a socket. */
    struct stat s;
    if (lstat(path, &s) == 0) {
        if (!S_ISSOCK(s.st_mode)) return -1;
        unlink(path);
    }
    int32_t fd = own_socket();
    if (fd < 0) return -1;
    mode_t before = umask(0177);
    int bound = bind(fd, (struct sockaddr *)&at, sizeof at);
    umask(before);
    if (bound != 0 || listen(fd, 128) != 0) {
        close(fd);
        return -1;
    }
    fcntl(fd, F_SETFL, O_NONBLOCK);
    stay_awake();
    return fd;
}

/* The next connection; -1 when none is there. */
int32_t pd_accept(int32_t fd) {
    int got = accept(fd, NULL, NULL);
    if (got < 0) return -1;
    fcntl(got, F_SETFD, FD_CLOEXEC);
    fcntl(got, F_SETFL, O_NONBLOCK);
    if (!quiet_end(got)) {
        close(got);
        return -1;
    }
    roomy(got);
    return got;
}

/* Writes the path of the program at the other end, as the system has it. 0 when it isn't this
   user's, or the system doesn't say. */
int32_t pd_who(int32_t fd, char *out, int32_t size) {
    if (size < 1) return 0;
    out[0] = 0;
#ifdef __APPLE__
    /* More than this it refuses, rather than use a part of it. */
    if (size > PROC_PIDPATHINFO_MAXSIZE) size = PROC_PIDPATHINFO_MAXSIZE;
    uid_t uid;
    gid_t gid;
    if (getpeereid(fd, &uid, &gid) != 0 || uid != geteuid()) return 0;
    pid_t pid = 0;
    socklen_t n = sizeof pid;
    if (getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &n) != 0 || pid <= 0) return 0;
    return proc_pidpath(pid, out, (uint32_t)size) > 0;
#else
    struct pd_peer who;
    socklen_t n = sizeof who;
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &who, &n) != 0 || who.uid != (uint32_t)geteuid()) return 0;
    char link[64];
    snprintf(link, sizeof link, "/proc/%d/exe", who.pid);
    ssize_t len = readlink(link, out, (size_t)size - 1);
    if (len <= 0) {
        out[0] = 0;
        return 0;
    }
    out[len] = 0;
    return 1;
#endif
}

/* Writes what tells this run of the program at the other end from any other, also from what the same
   process was before or became since (macOS counts that in its audit token). 0 when the system doesn't
   say. */
int32_t pd_mark(int32_t fd, char *out, int32_t size) {
    if (size < 1) return 0;
    out[0] = 0;
#ifdef __APPLE__
    uint32_t token[8];
    socklen_t n = sizeof token;
    if (getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, token, &n) != 0 || n != sizeof token) return 0;
    return snprintf(out, (size_t)size, "%x.%x.%x.%x.%x.%x.%x.%x", token[0], token[1], token[2], token[3], token[4], token[5], token[6], token[7]) < size;
#else
    char at[4096];
    struct pd_peer who;
    socklen_t n = sizeof who;
    if (!pd_who(fd, at, sizeof at) || getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &who, &n) != 0) return 0;
    return snprintf(out, (size_t)size, "%d %s", who.pid, at) < size;
#endif
}

#ifdef __APPLE__
/* What is used of the Security framework, found as it runs: nothing else of Pilot Code needs it. */
struct signer {
    const void *(*data)(const void *, const uint8_t *, long);
    const void *(*pairs)(const void *, const void **, const void **, long, const void *, const void *);
    const void *(*text)(const void *, const char *, uint32_t);
    unsigned char (*chars)(const void *, char *, long, uint32_t);
    void (*release)(const void *);
    const void *keys, *values, **audit;
    int32_t (*guest)(const void *, const void *, uint32_t, const void **);
    int32_t (*check)(const void *, uint32_t, const void *);
    int32_t (*on_disk)(const void *, uint32_t, const void **);
    int32_t (*designated)(const void *, uint32_t, const void **);
    int32_t (*written)(const void *, uint32_t, const void **);
    int32_t (*read)(const void *, uint32_t, const void **);
};

#define UTF8 0x08000100
#define UNSIGNED (-67062) /* errSecCSUnsigned */

static int32_t signer_of(struct signer *s) {
    void *lib = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
    if (!lib) return 0;
    *(void **)&s->data = dlsym(lib, "CFDataCreate");
    *(void **)&s->pairs = dlsym(lib, "CFDictionaryCreate");
    *(void **)&s->text = dlsym(lib, "CFStringCreateWithCString");
    *(void **)&s->chars = dlsym(lib, "CFStringGetCString");
    *(void **)&s->release = dlsym(lib, "CFRelease");
    s->keys = dlsym(lib, "kCFTypeDictionaryKeyCallBacks");
    s->values = dlsym(lib, "kCFTypeDictionaryValueCallBacks");
    s->audit = (const void **)dlsym(lib, "kSecGuestAttributeAudit");
    *(void **)&s->guest = dlsym(lib, "SecCodeCopyGuestWithAttributes");
    *(void **)&s->check = dlsym(lib, "SecCodeCheckValidity");
    *(void **)&s->on_disk = dlsym(lib, "SecCodeCopyStaticCode");
    *(void **)&s->designated = dlsym(lib, "SecCodeCopyDesignatedRequirement");
    *(void **)&s->written = dlsym(lib, "SecRequirementCopyString");
    *(void **)&s->read = dlsym(lib, "SecRequirementCreateWithString");
    return s->data && s->pairs && s->text && s->chars && s->release && s->keys && s->values && s->audit && s->guest && s->check && s->on_disk && s->designated && s->written && s->read;
}

/* The program at the other end as it runs, for the Security framework; NULL when it can't say. */
static const void *running(const struct signer *s, int32_t fd) {
    uint32_t token[8];
    socklen_t n = sizeof token;
    if (getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, token, &n) != 0 || n != sizeof token) return NULL;
    const void *data = s->data(NULL, (const uint8_t *)token, sizeof token);
    if (!data) return NULL;
    const void *key = *s->audit;
    const void *which = s->pairs(NULL, &key, &data, 1, s->keys, s->values);
    s->release(data);
    if (!which) return NULL;
    const void *code = NULL;
    int32_t err = s->guest(NULL, which, 0, &code);
    s->release(which);
    return err == 0 ? code : NULL;
}
#endif

/* Writes what the program's signature says any version of it meets, and that this one does: its name and
   its signer, or, without a signer, this very build. 0 when it isn't signed at all, and -1 when that can't
   be said: it was altered, or replaced on the disk while it ran. */
int32_t pd_sign(int32_t fd, char *out, int32_t size) {
    if (size < 1) return -1;
    out[0] = 0;
#ifdef __APPLE__
    struct signer s;
    if (!signer_of(&s)) return -1;
    const void *code = running(&s, fd), *disk = NULL, *need = NULL, *text = NULL;
    int32_t err = code ? s.on_disk(code, 0, &disk) : -1;
    if (err == 0) err = s.designated(disk, 0, &need);
    if (err == 0) err = s.check(code, 0, need);
    if (err == 0) err = s.written(need, 0, &text);
    int32_t ok = err == 0 && s.chars(text, out, size, UTF8) && out[0] != 0;
    if (!ok) out[0] = 0;
    if (text) s.release(text);
    if (need) s.release(need);
    if (disk) s.release(disk);
    if (code) s.release(code);
    return ok ? 1 : err == UNSIGNED ? 0 : -1;
#else
    (void)fd;
    return 0;
#endif
}

/* Whether the program at the other end, as it runs, is unaltered and meets `sign`, once written by
   pd_sign. What a program says of itself counts for nothing here: the signature is checked. */
int32_t pd_fits(int32_t fd, const char *sign) {
#ifdef __APPLE__
    struct signer s;
    if (!signer_of(&s)) return 0;
    const void *text = s.text(NULL, sign, UTF8), *need = NULL, *code = NULL;
    int32_t ok = text && s.read(text, 0, &need) == 0 && (code = running(&s, fd)) != NULL && s.check(code, 0, need) == 0;
    if (code) s.release(code);
    if (need) s.release(need);
    if (text) s.release(text);
    return ok;
#else
    (void)fd;
    (void)sign;
    return 0;
#endif
}

static int64_t how(ssize_t n) {
    if (n >= 0) return n;
    return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR ? -1 : -2;
}

/* Up to `most` bytes; 0 at the end, -1 when none are there yet, -2 when it failed. */
int64_t pd_read(int32_t fd, uint8_t *to, int64_t most) {
    return how(read(fd, to, (size_t)most));
}

/* Writes as much as goes now; -1 when nothing does yet, -2 when it failed. */
int64_t pd_write(int32_t fd, const uint8_t *from, int64_t size) {
    return how(send(fd, from, (size_t)size, MSG_NOSIGNAL));
}

void pd_close(int32_t fd) {
    if (fd >= 0) close(fd);
}
