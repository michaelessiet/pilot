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
#include <libproc.h>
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

static void quiet_end(int32_t fd) {
#ifdef SO_NOSIGPIPE
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
#else
    (void)fd;
#endif
}

/* A connection to `path`; -1 when nobody listens there. */
int32_t pd_connect(const char *path) {
    struct sockaddr_un at;
    if (!placed(path, &at)) return -1;
    int32_t fd = own_socket();
    if (fd < 0) return -1;
    quiet_end(fd);
    if (connect(fd, (struct sockaddr *)&at, sizeof at) != 0) {
        close(fd);
        return -1;
    }
    fcntl(fd, F_SETFL, O_NONBLOCK);
    return fd;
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
    if (bound != 0 || listen(fd, 16) != 0) {
        close(fd);
        return -1;
    }
    fcntl(fd, F_SETFL, O_NONBLOCK);
    return fd;
}

/* The next connection; -1 when none is there. */
int32_t pd_accept(int32_t fd) {
    int got = accept(fd, NULL, NULL);
    if (got < 0) return -1;
    fcntl(got, F_SETFD, FD_CLOEXEC);
    fcntl(got, F_SETFL, O_NONBLOCK);
    quiet_end(got);
    return got;
}

/* Writes the path of the program at the other end, as the system has it. 0 when it isn't this
   user's, or the system doesn't say. */
int32_t pd_who(int32_t fd, char *out, int32_t size) {
    if (size < 1) return 0;
    out[0] = 0;
#ifdef __APPLE__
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
