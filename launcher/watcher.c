// Background document launcher for ReSmushAble on the reMarkable 2.
// Starts run.sh when the "ReSmushAble" PDF document is opened in xochitl.
// Sleeps in poll(..., -1) with zero CPU wakeups when idle; wakes on touch or
// pen input (or when a game exits) to scan a single framebuffer scanline for
// the document's 12-square marker. Only reads input events and screen pixels.
#include <dirent.h>
#include <fcntl.h>
#include <stdlib.h>
#include <linux/input.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SCAN_WINDOW_MS 8000
#define SCAN_PERIOD_MS 450

// The launch PDF shows a row of 12 black/white squares. We read that single
// scanline from xochitl's screen buffer (the mapping right after /dev/fb0:
// 8 header bytes, then 1404x1872 BGRA) in one pread() call.
#define W 1404
#define MARK_N 12
#define MARK_Y 1240
#define MARK_X0 414
#define MARK_STEP 48
static const char MARK[MARK_N + 1] = "101100101001";

static volatile sig_atomic_t child_done = 0;
static void on_sigchld(int sig) { (void)sig; child_done = 1; }

static long now_ms(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

static int xpid = -1, memfd = -1;
static unsigned long fbaddr = 0;

static int find_xochitl(void) {
    DIR *d = opendir("/proc"); struct dirent *e; int found = -1;
    if (!d) return -1;
    while ((e = readdir(d))) {
        if (e->d_name[0] < '0' || e->d_name[0] > '9') continue;
        char path[64], comm[32] = {0};
        snprintf(path, sizeof path, "/proc/%s/comm", e->d_name);
        int f = open(path, O_RDONLY); if (f < 0) continue;
        int n = read(f, comm, sizeof comm - 1); close(f);
        if (n > 0 && !strncmp(comm, "xochitl\n", 8)) { found = atoi(e->d_name); break; }
    }
    closedir(d);
    return found;
}

static int attach(void) {
    if (memfd >= 0) close(memfd);
    memfd = -1; fbaddr = 0;
    xpid = find_xochitl();
    if (xpid < 0) return 0;
    char path[64], line[512]; int next = 0;
    snprintf(path, sizeof path, "/proc/%d/maps", xpid);
    FILE *f = fopen(path, "r"); if (!f) return 0;
    while (fgets(line, sizeof line, f)) {
        if (next) { fbaddr = strtoul(line, 0, 16); break; }
        if (strstr(line, "/dev/fb0")) next = 1;
    }
    fclose(f);
    if (!fbaddr) return 0;
    snprintf(path, sizeof path, "/proc/%d/mem", xpid);
    memfd = open(path, O_RDONLY);
    return memfd >= 0;
}

// 1 = marker on screen, 0 = not, -1 = cannot read
static int marker_visible(void) {
    char path[32]; struct stat st;
    snprintf(path, sizeof path, "/proc/%d", xpid);
    if (xpid < 0 || memfd < 0 || stat(path, &st) != 0) { if (!attach()) return -1; }
    unsigned char row[MARK_N * MARK_STEP * 4];
    off_t off = (off_t)fbaddr + 8 + ((off_t)MARK_Y * W + MARK_X0) * 4;
    if (pread(memfd, row, sizeof row, off) != (ssize_t)sizeof row) { attach(); return -1; }
    for (int k = 0; k < MARK_N; k++) {
        unsigned char *px = &row[(k * MARK_STEP + MARK_STEP / 2) * 4];
        int lum = (px[0] + px[1] + px[2]) / 3;
        int black = lum < 80, white = lum > 175;
        if (MARK[k] == '1' ? !black : !white) return 0;
    }
    return 1;
}

static int game_running(void) {
    struct stat s; return stat("/tmp/wordpile.lock", &s) == 0;
}

static void launch(const char *dir) {
    pid_t p = fork();
    if (p == 0) {
        signal(SIGCHLD, SIG_DFL);
        setsid();
        setenv("WORDPILE_CLOSE_DOC", "1", 1);
        char run[512], qml[512];
        snprintf(run, sizeof run, "%s/run.sh", dir);
        snprintf(qml, sizeof qml, "%s/app/main.qml", dir);
        execl("/bin/sh", "sh", run, qml, "7200", (char *)0);
        _exit(127);
    }
}

static void drain(int fd) {
    struct input_event buf[32];
    while (read(fd, buf, sizeof buf) > 0) {}
}

int main(int argc, char **argv) {
    const char *dir = argc > 1 ? argv[1] : "/home/root/wordpile";
    const char *dev = argc > 2 ? argv[2] : "/dev/input/event2";
    const char *pendev = argc > 3 ? argv[3] : "/dev/input/event1";
    int fd = open(dev, O_RDONLY | O_NONBLOCK);
    if (fd < 0) { perror("open"); return 1; }
    int pfd = open(pendev, O_RDONLY | O_NONBLOCK);   // optional; allows waking on pen tap too
    if (pfd < 0) perror("open pen");

    struct sigaction sa; memset(&sa, 0, sizeof sa);
    sa.sa_handler = on_sigchld;
    sigaction(SIGCHLD, &sa, NULL);      // no SA_RESTART: wakes poll() when run.sh exits

    int seen = 0, doc_armed = 1;
    long now = now_ms();
    long next_check = now;
    long scan_until = now + SCAN_WINDOW_MS;
    struct pollfd pf[2] = { { fd, POLLIN, 0 }, { pfd, POLLIN, 0 } };

    for (;;) {
        now = now_ms();
        int timeout = -1;               // sleep indefinitely when idle (0 wakeups/sec)
        if (now < scan_until && !game_running()) {
            long rem = next_check - now;
            timeout = rem > 0 ? (int)rem : 0;
        }

        int r = poll(pf, pfd >= 0 ? 2 : 1, timeout);
        now = now_ms();

        if (r > 0) {
            int woke = 0;
            if (pf[0].revents & POLLIN) { drain(fd); woke = 1; }
            if (pfd >= 0 && (pf[1].revents & POLLIN)) { drain(pfd); woke = 1; }
            if (woke && !game_running()) scan_until = now + SCAN_WINDOW_MS;
        }
        if (child_done) {
            child_done = 0;
            while (waitpid(-1, 0, WNOHANG) > 0) {}
            // Give xochitl time to return to My files so doc_armed re-arms cleanly.
            scan_until = now + 30000;
            next_check = now + 2000;
        }
        if (now < scan_until && now >= next_check) {
            next_check = now + SCAN_PERIOD_MS;
            int v = game_running() ? -1 : marker_visible();
            if (v == 0) { seen = 0; doc_armed = 1; }          // must leave the page before it can fire again
            if (v == 1 && doc_armed && ++seen >= 2) {
                doc_armed = 0; seen = 0; scan_until = 0;
                printf("trigger: document\n"); fflush(stdout); launch(dir);
            }
        }
    }
}
