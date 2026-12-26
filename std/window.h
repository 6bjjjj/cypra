/* A window on the screen, and what the user does with keyboard and mouse. pygame is built on it; one window at a time.

   The window lives on a thread of its own, which only waits for messages of the system and puts them into a queue. So the program never misses or delays
   anything while it calculates, and it goes on drawing while the user drags or resizes the window. The program takes the events out with
   cyw_next(), the functions that change the window wait for that thread.

   This file is the interface and the queue; window_win.h is the part for Windows. Another system has to provide the functions cys_w... that are declared here.
   Sizes and places are real pixels of the screen. */
#ifndef CY_WINDOW_H
#define CY_WINDOW_H
#include "cypra.h"
#include "glcore.h"

#define CYW_FN static __attribute__((unused))

/* What happened. The numbers a to f depend on the kind. */
enum {
  CYW_KEY = 1,    /* a 1 pressed 0 released, b place on the keyboard (USB number), c key (number of SDL), d repeated by the system, e character that belongs to it or 0 */
  CYW_TEXT,       /* a character (Unicode) */
  CYW_MOTION,     /* a, b new place; c, d way since the last event */
  CYW_RAW,        /* c, d way of the mouse itself, only in relative mode */
  CYW_BUTTON,     /* a 1 pressed 0 released, b button (1 left 2 middle 3 right 4 5 the others), c, d place */
  CYW_WHEEL,      /* a sideways, b up, in 1/120 of a click; c, d place */
  CYW_SIZE,       /* a, b size of the content */
  CYW_CLOSE,      /* the user wants to close the window */
  CYW_FOCUS,      /* a 1 the keyboard belongs to the window now, 0 not any more */
  CYW_INSIDE,     /* a 1 the mouse has come into the window, 0 it has left */
  CYW_STATE,      /* a 0 normal again, 1 minimised, 2 maximised, 3 shown, 4 hidden */
  CYW_MOVED,      /* a, b new place on the screen */
  CYW_EXPOSED,    /* the content has to be drawn again */
  CYW_DROP,       /* a file was dropped; its name is text */
  CYW_SCREEN      /* the window is on a screen with a other scale: a in percent */
};
typedef struct CywEvent { i32 kind, a, b, c, d, e; i32 mod; i64 time; char* text; } CywEvent;
/* mod: the keys that change others, as SDL numbers them; bits 16 to 20: the buttons of the mouse */

enum { CYW_RESIZABLE = 1, CYW_NO_FRAME = 2, CYW_FULLSCREEN = 4, CYW_HIDDEN = 8, CYW_MAXIMIZED = 16, CYW_BACK = 32 /* behind the others, without the focus */ };

/* ------------------------------------------------------------------ provided by the part for the system */

static void cys_wlock(void);
static void cys_wunlock(void);
static i64 cys_wnow(void);                   /* nanoseconds of a clock that never goes back */
static void cys_wsleep(i64 ns);              /* as exactly as the system can; may end a little early */
static bool cys_wopen(i32 w, i32 h, i32 x, i32 y, i32 flags, const char* title);  /* false: cygl_say() has the reason */
static void cys_wclose(void);
static bool cys_wgraphics(const CyGlWish* wish); /* a context of OpenGL for the window, current on this thread */
static void cys_wswap(void);
static bool cys_winterval(i32 n);
static void cys_wput(const u32* pixels, i32 w, i32 h, i32 x, i32 y, i32 dw, i32 dh, bool wait);  /* a picture without OpenGL, see cyw_put */
enum { CYW_DO_TITLE = 1, CYW_DO_MODE, CYW_DO_MOVE, CYW_DO_CURSOR, CYW_DO_RELATIVE, CYW_DO_GRAB, CYW_DO_WARP, CYW_DO_RAISE, CYW_DO_MINIMIZE, CYW_DO_MAXIMIZE, CYW_DO_RESTORE, CYW_DO_SHOW,
       CYW_DO_ICON, CYW_DO_PICTURE_CURSOR, CYW_DO_COPY, CYW_DO_PASTE };
static bool cys_wdo(i32 what, i32 a, i32 b, i32 c, i32 d, const void* p); /* a change of the window */
static i32 cys_wscreen(i32 i, i32 what);     /* screen i: 0 x, 1 y, 2 width, 3 height, 4 frequency, 5 scale in percent; -1: there is none */

/* ------------------------------------------------------------------ the queue */

CY_ONE struct {
  CywEvent* v;
  u32 first, n, cap;                         /* a ring; cap is a power of two */
  i32 width, height;                         /* of the content now; the program hears of it by the event */
  bool open;
} cyw;

/* Called by the thread of the window */
CYW_FN void cyw_post(CywEvent e) {
  cys_wlock();
  if (e.kind == CYW_SIZE) { cyw.width = e.a; cyw.height = e.b; }
  if (cyw.n == cyw.cap) {
    const u32 cap = cyw.cap ? cyw.cap * 2 : 1024;
    CywEvent* v = cap <= 1u << 20 ? malloc(cap * sizeof *v) : NULL;
    if (v) {
      for (u32 i = 0; i < cyw.n; i++) v[i] = cyw.v[(cyw.first + i) & (cyw.cap - 1)];
      free(cyw.v);
      cyw.v = v;
      cyw.first = 0;
      cyw.cap = cap;
    }
  }
  CywEvent* last = cyw.n ? &cyw.v[(cyw.first + cyw.n - 1) & (cyw.cap - 1)] : NULL;
  /* a program that does not look for a long time gets the movements of the mouse in one piece, never too few of the others */
  if (last && last->kind == e.kind && ((cyw.n > 4096 && (e.kind == CYW_MOTION || e.kind == CYW_RAW)) || (e.kind == CYW_SIZE) || (e.kind == CYW_MOVED))) {
    e.c += last->c;
    e.d += last->d;
    *last = e;
  } else if (cyw.n < cyw.cap) cyw.v[(cyw.first + cyw.n++) & (cyw.cap - 1)] = e;
  else free(e.text);
  cys_wunlock();
}
CY_ONE char* cyw_text;                       /* of the event that was taken last */
/* The next event as nine numbers: kind, a to e, mod, time in ns, 1 when it has a text. false: there is none */
CYW_FN bool cyw_next(i64* out) {
  CywEvent e = { 0 };
  cys_wlock();
  const bool any = cyw.n > 0;
  if (any) {
    e = cyw.v[cyw.first];
    cyw.first = (cyw.first + 1) & (cyw.cap - 1);
    cyw.n--;
  }
  cys_wunlock();
  if (!any) return false;
  free(cyw_text);
  cyw_text = e.text;
  const i64 v[9] = { e.kind, e.a, e.b, e.c, e.d, e.e, e.mod, e.time, e.text != NULL };
  memcpy(out, v, sizeof v);
  return true;
}
CYW_FN CyR cyw_event_text(void) { return cy_r(cy_str_z(cyw_text ? cyw_text : "")); }
CYW_FN i64 cyw_waiting(void) { cys_wlock(); const i64 n = cyw.n; cys_wunlock(); return n; }
/* For tests, and for sources of events elsewhere */
CYW_FN void cyw_pretend(i64 kind, i64 a, i64 b, i64 c, i64 d, i64 e, i64 mod) { cyw_post((CywEvent){ (i32)kind, (i32)a, (i32)b, (i32)c, (i32)d, (i32)e, (i32)mod, cys_wnow(), NULL }); }

/* ------------------------------------------------------------------ for Cypra */

CYW_FN i64 cyw_now(void) { return cys_wnow(); }
/* Until that moment, to a few microseconds: sleeps, then watches the clock for the last bit. spin: only watches */
CYW_FN void cyw_wait_until(i64 when, bool spin) {
  for (;;) {
    const i64 left = when - cys_wnow();
    if (left <= 0) return;
    if (left > 1200000 && !spin) cys_wsleep(left - 1000000);
    else
#if defined(__x86_64__) || defined(__i386__)
      __builtin_ia32_pause();
#else
      (void)0;
#endif
  }
}
CYW_FN bool cyw_open(i64 w, i64 h, i64 x, i64 y, i64 flags, CyS title) {
  if (cyw.open) cys_wclose();
  cys_wlock();
  for (; cyw.n; cyw.n--) { free(cyw.v[cyw.first].text); cyw.first = (cyw.first + 1) & (cyw.cap - 1); }
  cys_wunlock();
  cyw.open = cys_wopen((i32)w, (i32)h, (i32)x, (i32)y, (i32)flags, cy_cstr(title));
  return cyw.open;
}
CYW_FN void cyw_close(void) { if (cyw.open) cys_wclose(); cyw.open = false; }
CYW_FN bool cyw_is_open(void) { return cyw.open; }
CYW_FN i64 cyw_width(void) { cys_wlock(); const i64 v = cyw.width; cys_wunlock(); return v; }
CYW_FN i64 cyw_height(void) { cys_wlock(); const i64 v = cyw.height; cys_wunlock(); return v; }
/* The context for the window shares its objects with the one that is current now, if there is one */
CYW_FN bool cyw_graphics(i64 version, bool debug, bool compatible, i64 alpha, i64 depth, i64 stencil, i64 samples, bool srgb) {
  const CyGlWish w = { .version = (i32)version, .debug = debug || cygl_debugging(), .compatible = compatible, .srgb = srgb, .color = 24, .alpha = (i32)alpha, .depth = (i32)depth, .stencil = (i32)stencil, .samples = (i32)samples };
  return cys_wgraphics(&w);
}
CYW_FN void cyw_swap(void) { if (cyw.open) cys_wswap(); }
CYW_FN bool cyw_interval(i64 n) { return cyw.open && cys_winterval((i32)n); }
/* w * h pixels 0x..RRGGBB, stretched to dw * dh pixels at (x, y) of the window; the rest is black. wait: for the next picture of the screen */
CYW_FN void cyw_put(void* pixels, i64 w, i64 h, i64 x, i64 y, i64 dw, i64 dh, bool wait) { if (cyw.open && pixels) cys_wput(pixels, (i32)w, (i32)h, (i32)x, (i32)y, (i32)dw, (i32)dh, wait); }
CYW_FN bool cyw_do(i64 what, i64 a, i64 b, i64 c, i64 d) { return cyw.open && cys_wdo((i32)what, (i32)a, (i32)b, (i32)c, (i32)d, NULL); }
CYW_FN bool cyw_do_text(i64 what, CyS s) { return cyw.open && cys_wdo((i32)what, 0, 0, 0, 0, cy_cstr(s)); }
/* w * h pixels 0xAARRGGBB */
CYW_FN bool cyw_do_picture(i64 what, void* pixels, i64 w, i64 h, i64 x, i64 y) { return cyw.open && pixels && cys_wdo((i32)what, (i32)w, (i32)h, (i32)x, (i32)y, pixels); }
CYW_FN CyR cyw_clipboard(void) {
  char* s = NULL;
  if (cyw.open) cys_wdo(CYW_DO_PASTE, 0, 0, 0, 0, &s);
  const CyR r = cy_r(cy_str_z(s ? s : ""));
  free(s);
  return r;
}
CYW_FN i64 cyw_screen(i64 i, i64 what) { return cys_wscreen((i32)i, (i32)what); }

#ifdef _WIN32
#include "window_win.h"
#else
static void cys_wlock(void) {}
static void cys_wunlock(void) {}
#include <time.h>
static i64 cys_wnow(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (i64)t.tv_sec * 1000000000 + t.tv_nsec; }
static void cys_wsleep(i64 ns) { struct timespec t = { ns / 1000000000, ns % 1000000000 }; nanosleep(&t, NULL); }
static bool cys_wopen(i32 w, i32 h, i32 x, i32 y, i32 flags, const char* title) { cygl_say("windows are only possible on Windows so far"); return false; }
static void cys_wclose(void) {}
static bool cys_wgraphics(const CyGlWish* wish) { return false; }
static void cys_wswap(void) {}
static bool cys_winterval(i32 n) { return false; }
static void cys_wput(const u32* pixels, i32 w, i32 h, i32 x, i32 y, i32 dw, i32 dh, bool wait) {}
static bool cys_wdo(i32 what, i32 a, i32 b, i32 c, i32 d, const void* p) { return false; }
static i32 cys_wscreen(i32 i, i32 what) { return -1; }
#endif
#endif
