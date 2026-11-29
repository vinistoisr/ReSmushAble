// Minimal QML launcher for reMarkable 2 (Qt 6, armhf).
// Calls the tablet's own Qt libraries through dlsym so no Qt headers or
// C++ runtime are needed at build time. Usage: launcher /path/main.qml
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void (*app_ctor_t)(void *self, int *argc, char **argv, int flags);
typedef int (*app_exec_t)(void);
typedef const char *(*qversion_t)(void);
typedef void (*fromutf8_t)(void *ret, int size, const char *data);
typedef void (*engine_ctor_t)(void *self, const void *qstring, void *parent);

static void *sym(void *lib, const char *name) {
    void *p = dlsym(lib, name);
    if (!p) { fprintf(stderr, "missing symbol %s: %s\n", name, dlerror()); exit(2); }
    return p;
}

static int parse_qt_version(void *core) {
    qversion_t qver = (qversion_t)dlsym(core, "qVersion");
    if (qver) {
        const char *s = qver();
        int maj = 0, min = 0, pat = 0;
        if (s && sscanf(s, "%d.%d.%d", &maj, &min, &pat) == 3)
            return (maj << 16) | (min << 8) | pat;
    }
    return 0x060A03;   // fallback for Qt 6.10.3
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s main.qml\n", argv[0]); return 1; }
    const char *qml = argv[1];

    void *core = dlopen("libQt6Core.so.6", RTLD_NOW | RTLD_GLOBAL);
    void *gui = dlopen("libQt6Gui.so.6", RTLD_NOW | RTLD_GLOBAL);
    void *qmll = dlopen("libQt6Qml.so.6", RTLD_NOW | RTLD_GLOBAL);
    void *quick = dlopen("libQt6Quick.so.6", RTLD_NOW | RTLD_GLOBAL);
    if (!core || !gui || !qmll || !quick) { fprintf(stderr, "dlopen: %s\n", dlerror()); return 2; }

    app_ctor_t app_ctor = (app_ctor_t)sym(gui, "_ZN15QGuiApplicationC1ERiPPci");
    app_exec_t app_exec = (app_exec_t)sym(gui, "_ZN15QGuiApplication4execEv");
    fromutf8_t fromutf8 = (fromutf8_t)sym(core, "_ZN7QString8fromUtf8E14QByteArrayView");
    engine_ctor_t eng_ctor = (engine_ctor_t)sym(qmll, "_ZN21QQmlApplicationEngineC1ERK7QStringP7QObject");

    static char appbuf[4096] __attribute__((aligned(16)));
    static char engbuf[4096] __attribute__((aligned(16)));
    static char strbuf[64] __attribute__((aligned(16)));

    static int qargc;
    qargc = argc;
    app_ctor(appbuf, &qargc, argv, parse_qt_version(core));
    fromutf8(strbuf, (int)strlen(qml), qml);
    eng_ctor(engbuf, strbuf, NULL);
    return app_exec();
}
