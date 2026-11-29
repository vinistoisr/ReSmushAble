// Simulates a one-finger tap on the rM2 touchscreen by writing evdev
// multitouch (protocol B) events. Usage: tap X Y [device]
#include <fcntl.h>
#include <linux/input.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <unistd.h>

static int fd;
static void ev(int type, int code, int value) {
    struct input_event e; memset(&e, 0, sizeof e);
    gettimeofday(&e.time, 0);
    e.type = type; e.code = code; e.value = value;
    write(fd, &e, sizeof e);
}

static int hold(int n, int ms, const char *dev) {
    fd = open(dev, O_WRONLY);
    if (fd < 0) return 2;
    for (int k = 0; k < n; k++) {
        ev(EV_ABS, ABS_MT_SLOT, k);
        ev(EV_ABS, ABS_MT_TRACKING_ID, 500 + k);
        ev(EV_ABS, ABS_MT_POSITION_X, 300 + 200 * k);
        ev(EV_ABS, ABS_MT_POSITION_Y, 900);
    }
    ev(EV_SYN, SYN_REPORT, 0);
    usleep(ms * 1000);
    for (int k = 0; k < n; k++) { ev(EV_ABS, ABS_MT_SLOT, k); ev(EV_ABS, ABS_MT_TRACKING_ID, -1); }
    ev(EV_SYN, SYN_REPORT, 0);
    close(fd);
    return 0;
}

// Simulates the pen hovering near the screen for MS milliseconds.
static int pen(int ms, const char *dev) {
    fd = open(dev, O_WRONLY);
    if (fd < 0) return 2;
    ev(EV_KEY, BTN_TOOL_PEN, 1); ev(EV_SYN, SYN_REPORT, 0);
    usleep(ms * 1000);
    ev(EV_KEY, BTN_TOOL_PEN, 0); ev(EV_SYN, SYN_REPORT, 0);
    close(fd);
    return 0;
}

// Usage: tap X Y [device] | tap hold N MS [device] | tap pen MS [device]
int main(int argc, char **argv) {
    if (argc < 3) return 1;
    if (!strcmp(argv[1], "pen")) return pen(atoi(argv[2]), argc > 3 ? argv[3] : "/dev/input/event1");
    if (!strcmp(argv[1], "hold")) return hold(atoi(argv[2]), atoi(argv[3]), argc > 4 ? argv[4] : "/dev/input/event2");
    int x = atoi(argv[1]), y = atoi(argv[2]);
    fd = open(argc > 3 ? argv[3] : "/dev/input/event2", O_WRONLY);
    if (fd < 0) return 2;
    static int id = 100;
    id = getpid() & 0xffff;
    ev(EV_ABS, ABS_MT_SLOT, 0);
    ev(EV_ABS, ABS_MT_TRACKING_ID, id);
    ev(EV_ABS, ABS_MT_POSITION_X, x);
    ev(EV_ABS, ABS_MT_POSITION_Y, y);
    ev(EV_ABS, ABS_MT_TOUCH_MAJOR, 10);
    ev(EV_SYN, SYN_REPORT, 0);
    usleep(80000);
    ev(EV_ABS, ABS_MT_SLOT, 0);
    ev(EV_ABS, ABS_MT_TRACKING_ID, -1);
    ev(EV_SYN, SYN_REPORT, 0);
    close(fd);
    return 0;
}
