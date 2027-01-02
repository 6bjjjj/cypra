/* Linux and its relatives: OpenGL contexts without a window through EGL. A part of glcore.h, which declares what this file provides. libEGL.so.1 is loaded when it is
   needed, so nothing has to be linked and programs also start where there is none. */
#ifndef CY_GLEGL_H
#define CY_GLEGL_H
#include <dlfcn.h>
#include <unistd.h>

CY_ONE struct {
  bool tried;
  void* dll;
  void* (*proc)(const char*);
  void* (*display)(void*);
  void* (*platform)(u32, void*, const i32*);
  u32 (*start)(void*, i32*, i32*);
  u32 (*api)(u32);
  const char* (*string)(void*, i32);
  u32 (*configs)(void*, const i32*, void**, i32, i32*);
  void* (*make)(void*, void*, void*, const i32*);
  u32 (*drop)(void*, void*);
  u32 (*use)(void*, void*, void*, void*);
  void* (*current)(void);
  void* (*current_display)(void);
  void* (*surface)(void*, void*, const i32*);
  i32 (*error)(void);
  void *dpy, *config, *small;  /* small: a surface of 16 x 16 for drivers that need one */
} cyegl;

__attribute__((weak)) __thread u32 cyegl_thread; /* the number of this thread; weak: one for all C files of the program */
CY_ONE u32 cyegl_threads;
static u32 cygl_thread(void) {
  if (CY_UNLIKELY(!cyegl_thread)) cyegl_thread = __atomic_add_fetch(&cyegl_threads, 1, __ATOMIC_RELAXED);
  return cyegl_thread;
}
static u32 cygl_count(u32* n) { return __atomic_add_fetch(n, 1, __ATOMIC_RELAXED); }

static bool cyegl_open(void* dpy) {
  if (!dpy || !cyegl.start(dpy, NULL, NULL) || !cyegl.api(0x30A2)) return false; /* the desktop's OpenGL, not the one for phones */
  const i32 want[] = { 0x3040, 0x0008, 0x3033, 0x0001, 0x3024, 8, 0x3023, 8, 0x3022, 8, 0x3038 }; /* OpenGL, off the screen */
  void* c = NULL;
  i32 n = 0;
  if (!cyegl.configs(dpy, want, &c, 1, &n) || n < 1) c = NULL;
  cyegl.dpy = dpy;
  cyegl.config = c;
  return true;
}
/* How fast a card probably is, to choose between several: the memory of its own that the system tells about. -1: the processor plays it */
static f64 cyegl_rank(const char* extensions, const char* file, bool prime) {
  char path[200], text[64] = "";
  if (extensions && strstr(extensions, "EGL_MESA_device_software")) return -1;
  if (!file || strncmp(file, "/dev/dri/", 9)) return extensions && strstr(extensions, "EGL_NV_device_cuda") ? 1e12 : 0; /* only NVIDIA's own driver calculates with CUDA, and its cards have memory of their own */
  f64 rank = 0;
  snprintf(path, sizeof path, "/sys/class/drm/%.100s/device/mem_info_vram_total", file + 9);
  FILE* f = fopen(path, "r");
  if (f) { if (fgets(text, sizeof text, f)) rank = atof(text); fclose(f); }
  if (extensions && strstr(extensions, "EGL_NV_device_cuda")) rank = 1e12;
  snprintf(path, sizeof path, "/sys/class/drm/%.100s/device/boot_vga", file + 9);
  f = fopen(path, "r");
  bool first = false; /* the one that shows the picture */
  if (f) { first = fgetc(f) == '1'; fclose(f); }
  return prime ? rank + (first ? 0 : 1) : first ? 1e13 : 0;
}
static bool cyegl_start(void) {
  if (cyegl.tried) { if (!cyegl.dpy) cygl_say("this computer has no driver for OpenGL"); return cyegl.dpy != NULL; }
  cyegl.tried = true;
  /* laptops with two cards: the fast one, unless the user has decided (DRI_PRIME=0: the one of the screen) */
  const char* wish = cy_getenv("DRI_PRIME");
  const bool prime = !wish || strcmp(wish, "0");
  if (!wish) cy_setenv("DRI_PRIME", "1");
  if (!access("/proc/driver/nvidia/version", F_OK) && !cy_getenv("__NV_PRIME_RENDER_OFFLOAD")) cy_setenv("__NV_PRIME_RENDER_OFFLOAD", "1");
  void* d = cyegl.dll = dlopen("libEGL.so.1", RTLD_NOW | RTLD_LOCAL);
  if (!d) { cygl_say("libEGL.so.1 is not installed"); return false; }
#define CYEGL_GET(field, name) if (!(cyegl.field = (void*)dlsym(d, name))) { cygl_say("%s is missing in libEGL.so.1", name); return false; }
  CYEGL_GET(proc, "eglGetProcAddress") CYEGL_GET(display, "eglGetDisplay") CYEGL_GET(start, "eglInitialize") CYEGL_GET(api, "eglBindAPI") CYEGL_GET(string, "eglQueryString")
  CYEGL_GET(configs, "eglChooseConfig") CYEGL_GET(make, "eglCreateContext") CYEGL_GET(drop, "eglDestroyContext") CYEGL_GET(use, "eglMakeCurrent")
  CYEGL_GET(current, "eglGetCurrentContext") CYEGL_GET(current_display, "eglGetCurrentDisplay") CYEGL_GET(surface, "eglCreatePbufferSurface") CYEGL_GET(error, "eglGetError")
#undef CYEGL_GET
  cyegl.platform = (void*)cyegl.proc("eglGetPlatformDisplayEXT");
  const char* known = cyegl.string(NULL, 0x3055);
  /* without a screen first: it works in every session, also over a network */
  if (known && cyegl.platform && strstr(known, "EGL_EXT_platform_device")) {
    u32 (*devices)(i32, void**, i32*) = (void*)cyegl.proc("eglQueryDevicesEXT");
    const char* (*about)(void*, i32) = (void*)cyegl.proc("eglQueryDeviceStringEXT");
    void* dev[16];
    i32 n = 0;
    if (devices && devices(16, dev, &n)) {
      f64 rank[16];
      for (i32 i = 0; i < n; i++) rank[i] = cyegl_rank(about ? about(dev[i], 0x3055) : NULL, about ? about(dev[i], 0x3233) : NULL, prime);
      for (i32 k = 0; k < n; k++) { /* the best one that works */
        i32 best = 0;
        for (i32 i = 1; i < n; i++) if (rank[i] > rank[best]) best = i;
        if (cyegl_open(cyegl.platform(0x313F, dev[best], NULL))) return true;
        rank[best] = -2;
      }
    }
  }
  if (known && cyegl.platform && strstr(known, "EGL_MESA_platform_surfaceless") && cyegl_open(cyegl.platform(0x31DD, NULL, NULL))) return true;
  if (cyegl_open(cyegl.display(NULL))) return true;
  cygl_say("this computer has no driver for OpenGL");
  return false;
}
static void* cygl_proc(const char* name) { return cyegl.proc ? cyegl.proc(name) : NULL; }
static bool cygl_make_current(CyGlContext* x) { return cyegl.use(x->dc, x->window, x->window, x->rc) != 0; }
static bool cygl_current(void** dc, void** rc) {
  if (!cyegl.current) return false; /* nobody can have made one through EGL that this program could use */
  *rc = cyegl.current();
  *dc = cyegl.current_display();
  return *rc != NULL;
}
static bool cygl_hidden(CyGlContext* x, i32 version, bool debug, CyGlContext* share) {
  if (!cyegl_start()) return false;
  static const i32 versions[] = { 460, 450, 440, 430, 420, 410, 400, 330 };
  for (i32 i = 0; i < 8; i++) {
    const i32 v = versions[i];
    if (v < version) break; /* the best one, or at least the one that is wished */
    for (i32 robust = 1; robust >= 0; robust--) { /* robust: a card that was reset can be asked about it */
      const i32 a[] = { 0x3098, v / 100, 0x30FB, v / 10 % 10, 0x30FD, 1, 0x31B0, debug, robust ? 0x31B2 : 0x3038, 1, 0x31BD, 0x31BF, 0x3038 };
      void* rc = cyegl.make(cyegl.dpy, cyegl.config, share ? share->rc : NULL, a);
      if (!rc) continue;
      void* s = NULL;
      if (!cyegl.use(cyegl.dpy, NULL, NULL, rc)) {
        const i32 size[] = { 0x3057, 16, 0x3056, 16, 0x3038 };
        if (!cyegl.small) cyegl.small = cyegl.surface(cyegl.dpy, cyegl.config, size);
        s = cyegl.small;
        if (!cyegl.use(cyegl.dpy, s, s, rc)) { cyegl.drop(cyegl.dpy, rc); continue; }
      }
      x->dc = cyegl.dpy;
      x->rc = rc;
      x->window = s;
      return true;
    }
  }
  cygl_say("the driver cannot make a context for OpenGL %d.%d (error 0x%x)", version ? version / 100 : 3, version ? version / 10 % 10 : 3, (unsigned)cyegl.error());
  return false;
}
static void cygl_destroy(CyGlContext* x) {
  if (cyegl.current() == x->rc) cyegl.use(x->dc, NULL, NULL, NULL);
  cyegl.drop(x->dc, x->rc);
}
#endif
