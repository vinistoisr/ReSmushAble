// Background trigger for Wordpile on the reMarkable 2.
// Starts the game when the "Wordpile" document is opened in the notes app, or
// when 5 or more fingers are held on the screen for 1.5 s. Either way it
// starts run.sh (which stops xochitl, runs the game, restarts xochitl).
// Ignores the gesture while the pen is near the screen (or was in the last
// 3 s), so a resting palm while writing does not close your notes.
// Sleeps with zero CPU wakeups when idle; only inspects the screen buffer for
// a brief window after touch/pen input or after a game exits.
// Only reads input events and screen pixels; never writes to either.
#include <dirent.h>
#include <errno.h>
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

#define MAX_SLOTS 32
#define FINGERS 5
#define HOLD_MS 1500
#define PEN_QUIET_MS 3000
#define SCAN_WINDOW_MS 8000
#define SCAN_PERIOD_MS 450

static volatile sig_atomic_t child_done = 0;
static void on_sigchld(int sig) { (void)sig; child_done = 1; }

static long now_ms(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

// ---- second trigger: the "Wordpile" document is open in the notes app ----
// The document shows a row of black and white squares. We read that single
// scanline from the notes app's screen buffer (the memory mapping right after
// /dev/fb0: 8 header bytes, then 1404x1872 BGRA) in one pread() call.
#define W 1404
#define MARK_N 12
#define MARK_Y 1240
#define MARK_X0 414
#define MARK_STEP 48
static const char MARK[MARK_N + 1] = "101100101001";
static int xpid = -1, memfd = -1; static unsigned long fbaddr = 0;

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

static void launch(const char *dir, int from_doc) {
    pid_t p = fork();
    if (p == 0) {
        signal(SIGCHLD, SIG_DFL);
        setsid();
        if (from_doc) setenv("WORDPILE_CLOSE_DOC", "1", 1);
        else unsetenv("WORDPILE_CLOSE_DOC");
        char run[512], qml[512];
        snprintf(run, sizeof run, "%s/run.sh", dir);
        snprintf(qml, sizeof qml, "%s/app/main.qml", dir);
        execl("/bin/sh", "sh", run, qml, "7200", (char *)0);
        _exit(127);
    }
}

int main(int argc, char **argv) {
    const char *dir = argc > 1 ? argv[1] : "/home/root/wordpile";
    const char *dev = argc > 2 ? argv[2] : "/dev/input/event2";
    const char *pendev = argc > 3 ? argv[3] : "/dev/input/event1";
    int fd = open(dev, O_RDONLY);
    if (fd < 0) { perror("open"); return 1; }
    int pfd = open(pendev, O_RDONLY);   // optional; trigger still works without it
    if (pfd < 0) perror("open pen");

    struct sigaction sa; memset(&sa, 0, sizeof sa);
    sa.sa_handler = on_sigchld;
    sigaction(SIGCHLD, &sa, NULL);      // no SA_RESTART: wakes poll() when run.sh exits

    int pen_near = 0; long pen_last = -100000;
    int active[MAX_SLOTS]; memset(active, 0, sizeof active);
    int slot = 0; long since = -1; int fired = 0;
    int seen = 0, doc_armed = 1;
    long now = now_ms();
    long next_check = now;
    long scan_until = now + SCAN_WINDOW_MS;
    struct pollfd pf[2] = { { fd, POLLIN, 0 }, { pfd, POLLIN, 0 } };

    for (;;) {
        now = now_ms();
        int timeout = -1;               // sleep indefinitely when idle (0 wakeups/sec)
        if (since >= 0 && !fired) {
            long rem = HOLD_MS - (now - since);
            timeout = rem > 0 ? (int)rem : 0;
        }
        if (now < scan_until && !game_running()) {
            long rem = next_check - now;
            int t = rem > 0 ? (int)rem : 0;
            if (timeout < 0 || t < timeout) timeout = t;
        }

        int r = poll(pf, pfd >= 0 ? 2 : 1, timeout);
        now = now_ms();

        if (r > 0 && pfd >= 0 && (pf[1].revents & POLLIN)) {
            struct input_event pe;
            if (read(pfd, &pe, sizeof pe) == sizeof pe) {
                pen_last = now;
                if (pe.type == EV_KEY && (pe.code == BTN_TOOL_PEN || pe.code == BTN_TOOL_RUBBER))
                    pen_near = pe.value != 0;
                if (!game_running()) scan_until = now + SCAN_WINDOW_MS;
            }
        }
        if (r > 0 && (pf[0].revents & POLLIN)) {
            struct input_event ev;
            if (read(fd, &ev, sizeof ev) == sizeof ev) {
                if (!game_running()) scan_until = now + SCAN_WINDOW_MS;
                if (ev.type == EV_ABS && ev.code == ABS_MT_SLOT) {
                    slot = ev.value >= 0 && ev.value < MAX_SLOTS ? ev.value : 0;
                } else if (ev.type == EV_ABS && ev.code == ABS_MT_TRACKING_ID) {
                    active[slot] = ev.value >= 0;
                } else if (ev.type == EV_SYN && ev.code == SYN_REPORT) {
                    int n = 0; for (int i = 0; i < MAX_SLOTS; i++) n += active[i];
                    if (n >= FINGERS) { if (since < 0) since = now; }
                    else { since = -1; fired = 0; }
                }
            }
        }
        if (child_done) {
            child_done = 0;
            while (waitpid(-1, 0, WNOHANG) > 0) {}
            // Give xochitl a window to come back up so doc_armed can re-arm once off the PDF.
            scan_until = now + 30000;
            next_check = now + 2000;
        }
        if (now < scan_until && now >= next_check) {
            next_check = now + SCAN_PERIOD_MS;
            int v = game_running() ? -1 : marker_visible();
            if (v == 0) { seen = 0; doc_armed = 1; }          // must leave the page before it can fire again
            if (v == 1 && doc_armed && ++seen >= 2) {
                doc_armed = 0; seen = 0; scan_until = 0;
                printf("trigger: document\n"); fflush(stdout); launch(dir, 1);
            }
        }
        if (since >= 0 && !fired && now - since >= HOLD_MS) {
            fired = 1;
            if (pen_near || now - pen_last < PEN_QUIET_MS) { printf("ignored: pen near\n"); fflush(stdout); }
            else if (!game_running()) { printf("trigger\n"); fflush(stdout); launch(dir, 0); }
        }
    }
}
