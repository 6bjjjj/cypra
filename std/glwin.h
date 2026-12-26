/* Windows: OpenGL contexts through WGL. A part of glcore.h, which declares what this file provides. window_win.h makes the contexts of visible windows with
   cywgl_format() and cywgl_create(). opengl32.dll and gdi32.dll are loaded when they are needed, so nothing has to be linked. */
#ifndef CY_GLWIN_H
#define CY_GLWIN_H

/* Laptops with two cards: the drivers of NVIDIA and AMD look for these names in the program and give it the fast one. (selectany: once, also when several C files have them) */
#define CYWGL_EXPORT __declspec(dllexport) __attribute__((used, selectany))
CYWGL_EXPORT DWORD NvOptimusEnablement = 1;
CYWGL_EXPORT int AmdPowerXpressRequestHighPerformance = 1;

CY_ONE struct {
  bool tried, good;
  HGLRC (WINAPI* make)(HDC);
  BOOL (WINAPI* drop)(HGLRC);
  HGLRC (WINAPI* current)(void);
  HDC (WINAPI* current_dc)(void);
  BOOL (WINAPI* use)(HDC, HGLRC);
  PROC (WINAPI* proc)(LPCSTR);
  int (WINAPI* choose_simple)(HDC, const PIXELFORMATDESCRIPTOR*);
  int (WINAPI* describe)(HDC, int, UINT, PIXELFORMATDESCRIPTOR*);
  BOOL (WINAPI* set)(HDC, int, const PIXELFORMATDESCRIPTOR*);
  BOOL (WINAPI* swap)(HDC);
  /* extensions, known after cywgl_start() */
  BOOL (WINAPI* choose)(HDC, const int*, const FLOAT*, UINT, int*, UINT*);
  HGLRC (WINAPI* make_with)(HDC, HGLRC, const int*);
  BOOL (WINAPI* interval)(int);
  HMODULE dll;
} cywgl;

static u32 cygl_thread(void) {
#if defined(__x86_64__)
  u32 id;
  __asm__("movl %%gs:0x48, %0" : "=r"(id)); /* what GetCurrentThreadId() does */
  return id;
#else
  return GetCurrentThreadId();
#endif
}
static u32 cygl_count(u32* n) { return (u32)__atomic_add_fetch(n, 1, __ATOMIC_RELAXED); }

static bool cywgl_load(void) {
  if (cywgl.dll) return true;
  HMODULE o = LoadLibraryW(L"opengl32.dll"), g = LoadLibraryW(L"gdi32.dll");
  if (!o || !g) { cygl_say("opengl32.dll cannot be loaded"); return false; }
  cywgl.make = (void*)GetProcAddress(o, "wglCreateContext");
  cywgl.drop = (void*)GetProcAddress(o, "wglDeleteContext");
  cywgl.current = (void*)GetProcAddress(o, "wglGetCurrentContext");
  cywgl.current_dc = (void*)GetProcAddress(o, "wglGetCurrentDC");
  cywgl.use = (void*)GetProcAddress(o, "wglMakeCurrent");
  cywgl.proc = (void*)GetProcAddress(o, "wglGetProcAddress");
  cywgl.choose_simple = (void*)GetProcAddress(g, "ChoosePixelFormat");
  cywgl.describe = (void*)GetProcAddress(g, "DescribePixelFormat");
  cywgl.set = (void*)GetProcAddress(g, "SetPixelFormat");
  cywgl.swap = (void*)GetProcAddress(g, "SwapBuffers");
  if (!cywgl.make || !cywgl.proc || !cywgl.set || !cywgl.swap) { cygl_say("opengl32.dll is damaged"); return false; }
  cywgl.dll = o;
  return true;
}
static void* cygl_proc(const char* name) {
  if (!cywgl_load()) return NULL;
  void* p = (void*)cywgl.proc(name);
  if ((intptr_t)p >= -1 && (intptr_t)p <= 3) p = (void*)GetProcAddress(cywgl.dll, name); /* the oldest functions are in the library itself */
  return p;
}
static bool cygl_make_current(CyGlContext* x) { return cywgl.use(x->dc, x->rc); }
static bool cygl_current(void** dc, void** rc) {
  if (!cywgl_load()) return false;
  *rc = cywgl.current();
  *dc = cywgl.current_dc();
  return *rc != NULL;
}

/* A window that nobody sees and that gets no messages from other programs */
CY_ONE ATOM cywgl_class;
static HWND cywgl_window(void) {
  if (!cywgl_class) {
    WNDCLASSW c = { .style = CS_OWNDC, .lpfnWndProc = DefWindowProcW, .hInstance = GetModuleHandleW(NULL), .lpszClassName = L"CypraHidden" };
    cywgl_class = RegisterClassW(&c);
  }
  return CreateWindowExW(0, L"CypraHidden", L"", WS_POPUP, 0, 0, 16, 16, HWND_MESSAGE, NULL, GetModuleHandleW(NULL), NULL);
}
static const PIXELFORMATDESCRIPTOR cywgl_simple = { .nSize = sizeof(PIXELFORMATDESCRIPTOR), .nVersion = 1, .dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER,
                                                    .iPixelType = PFD_TYPE_RGBA, .cColorBits = 32, .cAlphaBits = 8, .cDepthBits = 24, .cStencilBits = 8 };
/* The functions that make modern contexts are only known while an old one is current. */
static bool cywgl_start(void) {
  if (cywgl.tried) { if (!cywgl.good) cygl_say("this computer has no driver for OpenGL"); return cywgl.good; }
  if (!cywgl_load()) return false;
  cywgl.tried = true;
  HDC old_dc = cywgl.current_dc();
  HGLRC old = cywgl.current(), rc = NULL;
  HWND w = cywgl_window();
  HDC dc = w ? GetDC(w) : NULL;
  if (dc) {
    const int f = cywgl.choose_simple(dc, &cywgl_simple);
    if (f && cywgl.set(dc, f, &cywgl_simple)) rc = cywgl.make(dc);
  }
  if (rc && cywgl.use(dc, rc)) {
    cywgl.choose = (void*)cywgl.proc("wglChoosePixelFormatARB");
    cywgl.make_with = (void*)cywgl.proc("wglCreateContextAttribsARB");
    cywgl.interval = (void*)cywgl.proc("wglSwapIntervalEXT");
    cywgl.good = cywgl.make_with != NULL;
  }
  cywgl.use(old_dc, old);
  if (rc) cywgl.drop(rc);
  if (dc) ReleaseDC(w, dc);
  if (w) DestroyWindow(w);
  if (!cywgl.good) cygl_say("this computer has no driver for OpenGL");
  return cywgl.good;
}

/* Chooses the format of the pixels of a window; possible once in the life of a window. Fewer samples and bits than wished are better than nothing. */
static bool cywgl_format(HDC dc, const CyGlWish* wish) {
  if (!cywgl_start()) return false;
  int f = 0;
  for (i32 samples = wish->samples; cywgl.choose && !f; samples /= 2) {
    for (i32 srgb = wish->srgb; srgb >= 0 && !f; srgb--) {
      const int a[] = { 0x2001, 1, 0x2010, 1, 0x2011, !wish->single, 0x2013, 0x202B, 0x2003, 0x2027, 0x2014, wish->color, 0x201B, wish->alpha, 0x2022, wish->depth, 0x2023, wish->stencil,
                        0x2041, samples > 1, 0x2042, samples > 1 ? samples : 0, srgb ? 0x20A9 : 0, 1, 0 };
      UINT n = 0;
      if (!cywgl.choose(dc, a, NULL, 1, &f, &n) || !n) f = 0;
    }
    if (samples <= 1) break;
  }
  if (!f) f = cywgl.choose_simple(dc, &cywgl_simple);
  PIXELFORMATDESCRIPTOR p = cywgl_simple;
  if (f) cywgl.describe(dc, f, sizeof p, &p);
  if (f && cywgl.set(dc, f, &p)) return true;
  cygl_say("no pixel format of this window works with OpenGL (error %lu)", GetLastError());
  return false;
}
/* A context for a window whose format has been chosen. Accesses outside of a buffer give zeros (robust), and a card that was reset can be asked about it, if the driver
   can do that. */
static HGLRC cywgl_create(HDC dc, const CyGlWish* wish, HGLRC share) {
  static const i32 versions[] = { 460, 450, 440, 430, 420, 410, 400, 330 };
  if (!cywgl_start()) return NULL;
  /* the best one, or at least the one that is wished: a program for 3.3 also gets the quick ways of 4.5 */
  for (i32 i = 0; i < 8; i++) {
    const i32 v = wish->version > versions[i] && i == 0 ? wish->version : versions[i];
    if (wish->version > v) break;
    for (i32 robust = 2; robust >= 0; robust--) {
      const int a[] = { 0x2091, v / 100, 0x2092, v / 10 % 10, 0x9126, wish->compatible ? 2 : 1, 0x2094, (wish->debug ? 1 : 0) | (robust ? 4 : 0), robust == 2 ? 0x8256 : 0, 0x8252, 0 };
      HGLRC rc = cywgl.make_with(dc, share, a);
      if (rc) return rc;
    }
  }
  cygl_say("the driver cannot make a context for OpenGL %d.%d (error 0x%lx)", wish->version ? wish->version / 100 : 3, wish->version ? wish->version / 10 % 10 : 3, GetLastError());
  return NULL;
}

/* When the program ends, contexts are given back while the threads of the driver are still alive. Windows ends all threads before the driver hears of the end, and that of
   AMD (2026) sometimes waited for its own ones for ever. */
static void cywgl_end(void) {
  for (i32 c = 0; c < CYGL_CONTEXTS; c++) {
    CyGlContext* x = &cygl_context[c];
    if (x->used && !x->gone && x->own && x->thread == cygl_thread()) cygl_close(cygl_number(x));
  }
}
CY_ONE bool cywgl_ends;
static bool cygl_hidden(CyGlContext* x, i32 version, bool debug, CyGlContext* share) {
  if (!cywgl_ends) { cywgl_ends = true; atexit(cywgl_end); }
  const CyGlWish wish = { .version = version, .debug = debug, .color = 24, .alpha = 8, .depth = 24, .stencil = 8 };
  if (!cywgl_start()) return false;
  HWND w = cywgl_window();
  HDC dc = w ? GetDC(w) : NULL;
  HGLRC rc = dc && cywgl_format(dc, &wish) ? cywgl_create(dc, &wish, share ? share->rc : NULL) : NULL;
  if (rc && cywgl.use(dc, rc)) {
    x->dc = dc;
    x->rc = rc;
    x->window = w;
    return true;
  }
  if (!w) cygl_say("a hidden window cannot be made (error %lu)", GetLastError());
  if (rc) cywgl.drop(rc);
  if (dc) ReleaseDC(w, dc);
  if (w) DestroyWindow(w);
  return false;
}
static void cygl_destroy(CyGlContext* x) {
  if (cywgl.current() == x->rc) cywgl.use(NULL, NULL);
  cywgl.drop(x->rc);
  ReleaseDC(x->window, x->dc);
  DestroyWindow(x->window);
}
#endif
