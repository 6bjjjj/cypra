/* Windows: the part of window.h that knows the system. Everything that happens to the window happens on its own thread (cyww_thread); the program sends it
   requests with SendMessage and waits. That thread never touches the heap of Cypra.

   The variable CYPRA_WINDOW of the environment helps with tests: "hidden" shows no window at all, "back" puts it behind the others and leaves the focus alone. */
#ifndef CY_WINDOW_WIN_H
#define CY_WINDOW_WIN_H
#include <shellapi.h>

typedef struct CywwAsk { i32 what, a, b, c, d; const void* p; bool ok; } CywwAsk;
typedef struct CywwOpen { i32 w, h, x, y, flags; const char* title; } CywwOpen;
enum { CYWW_ASK = WM_APP + 77, CYWW_OPEN, CYWW_CLOSE };

CY_ONE struct {
  SRWLOCK lock;                    /* of the queue */
  HANDLE thread;
  HWND control, window;            /* the control window only takes requests */
  HDC dc;                          /* of the window, used by the program's thread */
  HGLRC rc;
  /* only the window's thread uses what follows */
  i32 flags;
  bool shown, focus, inside, relative, grabbed, cursor_on;
  bool drawn;                      /* written by the program's thread as well, in one piece */
  HCURSOR cursor, own_cursor;
  HICON icon;
  i32 mx, my, buttons;
  bool known_place;
  u8 down[512];
  WCHAR high;                      /* first half of a character that has two */
  WINDOWPLACEMENT before;          /* full screen */
  LONG style_before;
  i32 ax, ay; bool absolute;       /* mice that tell places instead of ways */
} cyww; /* its lock is SRWLOCK_INIT, which is all zeros */

static void cys_wlock(void) { AcquireSRWLockExclusive(&cyww.lock); }
static void cys_wunlock(void) { ReleaseSRWLockExclusive(&cyww.lock); }
static i64 cys_wnow(void) {
  LARGE_INTEGER c, each;
  QueryPerformanceFrequency(&each);
  QueryPerformanceCounter(&c);
  const i64 f = each.QuadPart;
  return c.QuadPart / f * 1000000000 + c.QuadPart % f * 1000000000 / f;
}
static void cys_wsleep(i64 ns) { /* a timer of its own for each pause: several threads may wait, and a timer wakes only one */
  HANDLE timer = CreateWaitableTimerExW(NULL, NULL, 2 /* HIGH_RESOLUTION */, TIMER_ALL_ACCESS);
  if (!timer) timer = CreateWaitableTimerExW(NULL, NULL, 0, TIMER_ALL_ACCESS);
  LARGE_INTEGER due = { .QuadPart = -(ns / 100) };
  if (timer && SetWaitableTimer(timer, &due, 0, NULL, NULL, FALSE)) WaitForSingleObject(timer, INFINITE);
  else Sleep((DWORD)(ns / 1000000));
  if (timer) CloseHandle(timer);
}

/* Real pixels instead of a picture that Windows enlarges. For the whole program, and if that is too late for this thread */
CY_ONE bool cyww_dpi_done;
static void cyww_real_pixels(void) {
  HMODULE u = GetModuleHandleW(L"user32.dll");
  BOOL (WINAPI* all)(HANDLE) = (void*)GetProcAddress(u, "SetProcessDpiAwarenessContext");
  HANDLE (WINAPI* here)(HANDLE) = (void*)GetProcAddress(u, "SetThreadDpiAwarenessContext");
  if (!cyww_dpi_done && !(all && all((HANDLE)-4))) SetProcessDPIAware();
  cyww_dpi_done = true;
  if (here) here((HANDLE)-4);
}
static i32 cyww_scale(HWND w) { /* percent */
  UINT (WINAPI* f)(HWND) = (void*)GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow");
  const UINT dpi = f && w ? f(w) : 96;
  return (i32)(dpi ? dpi * 100 / 96 : 100);
}

/* ------------------------------------------------------------------ keys */

/* Places of keys: the code of the keyboard to the numbers of USB, which SDL uses. From 128 on: codes with the prefix E0 */
static const u8 cyww_usb[256] = {
  0, 41, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 45, 46, 42, 43, 20, 26, 8, 21, 23, 28, 24, 12, 18, 19, 47, 48, 40, 224, 4, 22,
  7, 9, 10, 11, 13, 14, 15, 51, 52, 53, 225, 49, 29, 27, 6, 25, 5, 17, 16, 54, 55, 56, 229, 85, 226, 44, 57, 58, 59, 60, 61, 62,
  63, 64, 65, 66, 67, 83, 71, 95, 96, 97, 86, 92, 93, 94, 87, 89, 90, 91, 98, 99, 70, 0, 100, 68, 69, 103, 0, 0, 140, 0, 0, 0,
  0, 0, 0, 0, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 136, 0, 0, 135, 0, 0, 0, 0, 0, 138, 0, 139, 0, 137, 133, 0,
  [128 + 0x1C] = 88, [128 + 0x1D] = 228, [128 + 0x20] = 127, [128 + 0x2E] = 129, [128 + 0x30] = 128, [128 + 0x35] = 84, [128 + 0x37] = 70, [128 + 0x38] = 230, [128 + 0x45] = 83,
  [128 + 0x46] = 72, [128 + 0x47] = 74, [128 + 0x48] = 82, [128 + 0x49] = 75, [128 + 0x4B] = 80, [128 + 0x4D] = 79, [128 + 0x4F] = 77, [128 + 0x50] = 81, [128 + 0x51] = 78,
  [128 + 0x52] = 73, [128 + 0x53] = 76, [128 + 0x5B] = 227, [128 + 0x5C] = 231, [128 + 0x5D] = 101 };

/* The name of a key: letters and digits by the code of the key, which is the Latin one also on an Arabic keyboard; the other characters by the layout */
static i32 cyww_key(i32 usb, WPARAM vk) {
  if (vk >= 'A' && vk <= 'Z') return (i32)vk + 32;
  if (vk >= '0' && vk <= '9') return (i32)vk;
  switch (usb) {
    case 40: return 13;
    case 41: return 27;
    case 42: return 8;
    case 43: return 9;
    case 44: return 32;
    case 76: return 127;
  }
  if ((usb >= 45 && usb <= 56) || usb == 100) {
    const UINT ch = MapVirtualKeyW((UINT)vk, 2 /* VK_TO_CHAR */) & 0xFFFF;
    if (ch > 32 && ch < 127) return (i32)ch;
    return (i32)"-=[]\\\\;'`,./"[usb <= 56 ? usb - 45 : 4];
  }
  return usb | 1 << 30;
}
static i32 cyww_mods(void) {
  const u8* k = cyww.down;
  i32 m = (k[225] ? 1 : 0) | (k[229] ? 2 : 0) | (k[224] ? 0x40 : 0) | (k[228] ? 0x80 : 0) | (k[226] ? 0x100 : 0) | (k[230] ? 0x200 : 0) | (k[227] ? 0x400 : 0) | (k[231] ? 0x800 : 0);
  if (GetKeyState(VK_NUMLOCK) & 1) m |= 0x1000;
  if (GetKeyState(VK_CAPITAL) & 1) m |= 0x2000;
  return m | cyww.buttons << 16;
}
static void cyww_say(i32 kind, i32 a, i32 b, i32 c, i32 d, i32 e) { cyw_post((CywEvent){ kind, a, b, c, d, e, cyww_mods(), cys_wnow(), NULL }); }
static void cyww_press(i32 usb, i32 key, bool on, i32 ch) {
  const bool again = on && cyww.down[usb];
  if (!on && !cyww.down[usb]) return;
  cyww.down[usb] = on;
  cyww_say(CYW_KEY, on, usb, key, again, ch);
}
CY_ONE i32 cyww_keys[512]; /* the names under which the keys were pressed: the layout may change in between */
static void cyww_let_go(void) { /* without the focus nobody tells us when a key or button is released */
  for (i32 i = 0; i < 512; i++) if (cyww.down[i]) cyww_press(i, cyww_keys[i], false, 0);
  for (i32 b = 0; b < 5; b++) if (cyww.buttons >> b & 1) { cyww.buttons &= ~(1 << b); cyww_say(CYW_BUTTON, 0, b + 1, cyww.mx, cyww.my, 0); }
}
static void cyww_character(WCHAR c) {
  i32 v = c;
  if (c >= 0xD800 && c < 0xDC00) { cyww.high = c; return; }
  if (c >= 0xDC00 && c < 0xE000) { if (!cyww.high) return; v = 0x10000 + ((cyww.high - 0xD800) << 10) + (c - 0xDC00); }
  cyww.high = 0;
  if (v >= 32 && v != 127) cyww_say(CYW_TEXT, v, 0, 0, 0, 0);
}
static void cyww_keyboard(HWND w, UINT msg, WPARAM vk, LPARAM l) {
  const bool on = msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN;
  i32 code = l >> 16 & 0x7F;
  bool far_ = l >> 24 & 1;
  if (vk == VK_PROCESSKEY || vk == VK_PACKET) code = 0;
  if (!code && vk != VK_PACKET) code = (i32)MapVirtualKeyW((UINT)vk, 0) & 0x7F;
  if (vk == VK_CONTROL && !far_ && on) { /* AltGr arrives as Ctrl and Alt: drop the Ctrl */
    MSG next;
    const LONG when = GetMessageTime();
    if (PeekMessageW(&next, w, WM_KEYFIRST, WM_KEYLAST, PM_NOREMOVE) && (next.message == WM_KEYDOWN || next.message == WM_SYSKEYDOWN) && next.wParam == VK_MENU && (next.lParam >> 24 & 1) && (LONG)next.time == when) return;
  }
  i32 usb = vk == VK_PAUSE ? 72 : vk == VK_NUMLOCK ? 83 : vk == VK_SNAPSHOT ? 70 : cyww_usb[code + (far_ ? 128 : 0)];
  if (code == 0x36) usb = 229;
  const i32 key = cyww_key(usb, vk);
  /* the character that belongs to the key is in the queue behind it */
  MSG next;
  i32 ch = 0;
  WCHAR more[8];
  i32 n = 0;
  while (n < 8 && PeekMessageW(&next, w, msg == WM_SYSKEYDOWN ? WM_SYSCHAR : WM_CHAR, msg == WM_SYSKEYDOWN ? WM_SYSDEADCHAR : WM_DEADCHAR, PM_REMOVE)) {
    if (next.message == WM_CHAR) more[n++] = (WCHAR)next.wParam;
  }
  if (n) ch = n > 1 && more[0] >= 0xD800 && more[0] < 0xDC00 ? 0x10000 + ((more[0] - 0xD800) << 10) + (more[1] - 0xDC00) : more[0];
  if (usb) {
    if (vk == VK_SHIFT && !on) { /* two pressed, both released: only one message comes */
      if (!(GetKeyState(VK_LSHIFT) & 0x8000)) cyww_press(225, cyww_key(225, vk), false, 0);
      if (!(GetKeyState(VK_RSHIFT) & 0x8000)) cyww_press(229, cyww_key(229, vk), false, 0);
      cyww_press(usb, key, false, 0);
    } else if (vk == VK_SNAPSHOT && !on) { /* only its end is reported */
      cyww_press(usb, key, true, 0);
      cyww_press(usb, key, false, 0);
    } else {
      if (on && !cyww.down[usb]) cyww_keys[usb] = key;
      cyww_press(usb, on ? key : cyww_keys[usb], on, ch);
    }
  }
  for (i32 i = 0; i < n; i++) cyww_character(more[i]);
}

/* ------------------------------------------------------------------ mouse */

static void cyww_clip(void) { /* where the mouse may go */
  RECT r;
  if (!cyww.focus || !cyww.shown || !(cyww.relative || cyww.grabbed)) { ClipCursor(NULL); return; }
  GetClientRect(cyww.window, &r);
  MapWindowPoints(cyww.window, NULL, (POINT*)&r, 2);
  if (cyww.relative) { /* it stays in the middle, so that a click never hits another window */
    const LONG x = (r.left + r.right) / 2, y = (r.top + r.bottom) / 2;
    r = (RECT){ x, y, x + 1, y + 1 };
  }
  ClipCursor(&r);
}
static void cyww_pointer(void) { SetCursor(cyww.relative || !cyww.cursor_on ? NULL : cyww.cursor); }
static void cyww_raw_mouse(bool on) {
  RAWINPUTDEVICE d = { 1, 2, on ? 0 : RIDEV_REMOVE, on ? cyww.window : NULL };
  RegisterRawInputDevices(&d, 1, sizeof d);
}
static void cyww_raw(const RAWMOUSE* m) {
  i32 x = m->lLastX, y = m->lLastY;
  if (m->usFlags & MOUSE_MOVE_ABSOLUTE) { /* remote desktops and drawing tablets */
    const bool all = m->usFlags & MOUSE_VIRTUAL_DESKTOP;
    const i32 ax = MulDiv(x, GetSystemMetrics(all ? SM_CXVIRTUALSCREEN : SM_CXSCREEN), 65535), ay = MulDiv(y, GetSystemMetrics(all ? SM_CYVIRTUALSCREEN : SM_CYSCREEN), 65535);
    x = cyww.absolute ? ax - cyww.ax : 0;
    y = cyww.absolute ? ay - cyww.ay : 0;
    cyww.ax = ax;
    cyww.ay = ay;
    cyww.absolute = true;
  }
  if (x || y) cyww_say(CYW_RAW, 0, 0, x, y, 0);
}
static void cyww_mouse(i32 x, i32 y) {
  if (!cyww.inside) {
    TRACKMOUSEEVENT t = { sizeof t, TME_LEAVE, cyww.window, 0 };
    TrackMouseEvent(&t);
    cyww.inside = true;
    cyww_say(CYW_INSIDE, 1, 0, 0, 0, 0);
  }
  if (cyww.relative) return;
  const i32 dx = cyww.known_place ? x - cyww.mx : 0, dy = cyww.known_place ? y - cyww.my : 0;
  if (cyww.known_place && !dx && !dy) return; /* Windows repeats the last place now and then */
  cyww.mx = x;
  cyww.my = y;
  cyww.known_place = true;
  cyww_say(CYW_MOTION, x, y, dx, dy, 0);
}
static void cyww_button(i32 b, bool on, LPARAM l) {
  if (!cyww.relative) cyww_mouse((SHORT)LOWORD(l), (SHORT)HIWORD(l));
  if (on) { if (!cyww.buttons) SetCapture(cyww.window); cyww.buttons |= 1 << (b - 1); }
  else { if (!(cyww.buttons >> (b - 1) & 1)) return; cyww.buttons &= ~(1 << (b - 1)); if (!cyww.buttons) ReleaseCapture(); }
  cyww_say(CYW_BUTTON, on, b, cyww.mx, cyww.my, 0);
}

/* ------------------------------------------------------------------ the window */

static void cyww_frame(HWND w, DWORD style, i32* width, i32* height);
static char* cyww_narrow(const WCHAR* s) {
  const int n = WideCharToMultiByte(CP_UTF8, 0, s, -1, NULL, 0, NULL, NULL);
  char* r = malloc((size_t)(n > 0 ? n : 1));
  if (r) { r[0] = 0; WideCharToMultiByte(CP_UTF8, 0, s, -1, r, n, NULL, NULL); }
  return r;
}
static WCHAR* cyww_wide(const char* s) {
  const int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
  WCHAR* r = malloc((size_t)(n > 0 ? n : 1) * sizeof *r);
  if (r) { r[0] = 0; MultiByteToWideChar(CP_UTF8, 0, s, -1, r, n); }
  return r;
}
static LRESULT CALLBACK cyww_proc(HWND w, UINT msg, WPARAM a, LPARAM l) {
  if (w != cyww.window) return DefWindowProcW(w, msg, a, l);
  switch (msg) {
    case WM_KEYDOWN: case WM_KEYUP: case WM_SYSKEYDOWN: case WM_SYSKEYUP:
      cyww_keyboard(w, msg, a, l);
      if (msg == WM_SYSKEYDOWN && a == VK_F4) break; /* closes the window */
      return 0;
    case WM_CHAR: cyww_character((WCHAR)a); return 0;
    case WM_UNICHAR:
      if (a == UNICODE_NOCHAR) return TRUE;
      cyww_say(CYW_TEXT, (i32)a, 0, 0, 0, 0);
      return 0;
    case WM_SYSCOMMAND: if ((a & 0xFFF0) == SC_KEYMENU) return 0; break; /* Alt alone must not stop everything */
    case WM_INPUT: {
      RAWINPUT r;
      UINT n = sizeof r;
      if (cyww.relative && cyww.focus && GetRawInputData((HRAWINPUT)l, RID_INPUT, &r, &n, sizeof(RAWINPUTHEADER)) != (UINT)-1 && r.header.dwType == RIM_TYPEMOUSE) cyww_raw(&r.data.mouse);
      break;
    }
    case WM_MOUSEMOVE: cyww_mouse((SHORT)LOWORD(l), (SHORT)HIWORD(l)); return 0;
    case WM_MOUSELEAVE: cyww.inside = false; cyww_say(CYW_INSIDE, 0, 0, 0, 0, 0); return 0;
    case WM_LBUTTONDOWN: cyww_button(1, true, l); return 0;
    case WM_LBUTTONUP: cyww_button(1, false, l); return 0;
    case WM_MBUTTONDOWN: cyww_button(2, true, l); return 0;
    case WM_MBUTTONUP: cyww_button(2, false, l); return 0;
    case WM_RBUTTONDOWN: cyww_button(3, true, l); return 0;
    case WM_RBUTTONUP: cyww_button(3, false, l); return 0;
    case WM_XBUTTONDOWN: cyww_button(HIWORD(a) == XBUTTON1 ? 4 : 5, true, l); return TRUE;
    case WM_XBUTTONUP: cyww_button(HIWORD(a) == XBUTTON1 ? 4 : 5, false, l); return TRUE;
    case WM_MOUSEWHEEL: cyww_say(CYW_WHEEL, 0, (SHORT)HIWORD(a), cyww.mx, cyww.my, 0); return 0;
    case WM_MOUSEHWHEEL: cyww_say(CYW_WHEEL, (SHORT)HIWORD(a), 0, cyww.mx, cyww.my, 0); return 0;
    case WM_SETCURSOR:
      if (LOWORD(l) != HTCLIENT) break;
      cyww_pointer();
      return TRUE;
    case WM_SETFOCUS: cyww.focus = true; cyww.known_place = false; cyww_say(CYW_FOCUS, 1, 0, 0, 0, 0); cyww_clip(); return 0;
    case WM_KILLFOCUS: cyww_let_go(); cyww.focus = false; cyww_say(CYW_FOCUS, 0, 0, 0, 0, 0); cyww_clip(); return 0;
    case WM_SIZE:
      if (a == SIZE_MINIMIZED) { cyww_say(CYW_STATE, 1, 0, 0, 0, 0); return 0; }
      if (a == SIZE_MAXIMIZED) cyww_say(CYW_STATE, 2, 0, 0, 0, 0);
      cyww_say(CYW_SIZE, LOWORD(l), HIWORD(l), 0, 0, 0);
      cyww_clip();
      return 0;
    case WM_MOVE: cyww_say(CYW_MOVED, (SHORT)LOWORD(l), (SHORT)HIWORD(l), 0, 0, 0); cyww_clip(); return 0;
    case WM_EXITSIZEMOVE: cyww_clip(); return 0;
    case WM_GETMINMAXINFO: if (cyww.flags & CYW_FULLSCREEN) return 0; break;
    case WM_DPICHANGED: {
      const RECT* r = (const RECT*)l;
      if (!(cyww.flags & CYW_FULLSCREEN)) { /* the content keeps its size in pixels, only the frame changes */
        RECT c;
        GetClientRect(w, &c);
        i32 width = c.right, height = c.bottom;
        cyww_frame(w, (DWORD)GetWindowLongW(w, GWL_STYLE), &width, &height);
        SetWindowPos(w, NULL, r->left, r->top, width, height, SWP_NOZORDER | SWP_NOACTIVATE);
      }
      cyww_say(CYW_SCREEN, (i32)LOWORD(a) * 100 / 96, 0, 0, 0, 0);
      return 0;
    }
    case WM_ERASEBKGND:
      if (!__atomic_load_n(&cyww.drawn, __ATOMIC_RELAXED)) { RECT r; GetClientRect(w, &r); FillRect((HDC)a, &r, GetStockObject(BLACK_BRUSH)); }
      return 1;
    case WM_PAINT: ValidateRect(w, NULL); cyww_say(CYW_EXPOSED, 0, 0, 0, 0, 0); return 0;
    case WM_CLOSE: cyww_say(CYW_CLOSE, 0, 0, 0, 0, 0); return 0;
    case WM_DROPFILES: {
      WCHAR name[4096];
      const UINT n = DragQueryFileW((HDROP)a, 0xFFFFFFFF, NULL, 0);
      for (UINT i = 0; i < n; i++) if (DragQueryFileW((HDROP)a, i, name, 4096)) cyw_post((CywEvent){ .kind = CYW_DROP, .mod = cyww_mods(), .time = cys_wnow(), .text = cyww_narrow(name) });
      DragFinish((HDROP)a);
      return 0;
    }
  }
  return DefWindowProcW(w, msg, a, l);
}

static RECT cyww_monitor(HWND w, bool work) {
  MONITORINFO m = { sizeof m };
  GetMonitorInfoW(MonitorFromWindow(w, MONITOR_DEFAULTTOPRIMARY), &m);
  return work ? m.rcWork : m.rcMonitor;
}
static DWORD cyww_style(i32 flags) {
  if (flags & (CYW_FULLSCREEN | CYW_NO_FRAME)) return WS_POPUP | WS_CLIPCHILDREN | WS_CLIPSIBLINGS;
  return WS_OVERLAPPEDWINDOW & ~(DWORD)(flags & CYW_RESIZABLE ? 0 : WS_THICKFRAME | WS_MAXIMIZEBOX);
}
/* The outside of a window whose content has this size */
static void cyww_frame(HWND w, DWORD style, i32* width, i32* height) {
  BOOL (WINAPI* f)(RECT*, DWORD, BOOL, DWORD, UINT) = (void*)GetProcAddress(GetModuleHandleW(L"user32.dll"), "AdjustWindowRectExForDpi");
  RECT r = { 0, 0, *width, *height };
  if (f) f(&r, style, FALSE, 0, (UINT)cyww_scale(w) * 96 / 100); else AdjustWindowRect(&r, style, FALSE);
  *width = r.right - r.left;
  *height = r.bottom - r.top;
}
/* Size, frame and full screen at once. x, y: the place of the window, or -1: in the middle */
static void cyww_mode(i32 w, i32 h, i32 x, i32 y, i32 flags, bool keep_place) {
  HWND win = cyww.window;
  const DWORD style = cyww_style(flags), shown = GetWindowLongW(win, GWL_STYLE) & (WS_VISIBLE | WS_MAXIMIZE | WS_MINIMIZE);
  RECT m = cyww_monitor(win, !(flags & CYW_FULLSCREEN));
  cyww.flags = flags;
  if (flags & CYW_FULLSCREEN) {
    SetWindowLongW(win, GWL_STYLE, (LONG)(style | (shown & WS_VISIBLE)));
    SetWindowPos(win, flags & CYW_BACK ? HWND_BOTTOM : HWND_TOP, m.left, m.top, m.right - m.left, m.bottom - m.top, SWP_FRAMECHANGED | SWP_NOACTIVATE);
    return;
  }
  if (shown & WS_MAXIMIZE && keep_place) return;
  SetWindowLongW(win, GWL_STYLE, (LONG)(style | (shown & WS_VISIBLE)));
  cyww_frame(win, style, &w, &h);
  if (x == -1) x = m.left + (m.right - m.left - w) / 2;
  if (y == -1) y = m.top + (m.bottom - m.top - h) / 2;
  if (y < m.top && !keep_place) y = m.top; /* the title must be reachable */
  SetWindowPos(win, NULL, x, y, w, h, SWP_FRAMECHANGED | SWP_NOZORDER | SWP_NOACTIVATE | (keep_place ? SWP_NOMOVE : 0));
}
CY_ONE ATOM cyww_class;
static bool cyww_make(const CywwOpen* o) {
  WCHAR* title = cyww_wide(o->title);
  if (!cyww_class) {
    WNDCLASSEXW c = { .cbSize = sizeof c, .style = CS_OWNDC | CS_HREDRAW | CS_VREDRAW, .lpfnWndProc = cyww_proc, .hInstance = GetModuleHandleW(NULL), .lpszClassName = L"CypraWindow" };
    c.hIcon = LoadIconW(NULL, (LPCWSTR)IDI_APPLICATION);
    cyww_class = RegisterClassExW(&c);
  }
  cyww.cursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
  cyww.cursor_on = true;
  cyww.relative = cyww.grabbed = cyww.focus = cyww.inside = cyww.known_place = cyww.absolute = false;
  __atomic_store_n(&cyww.drawn, false, __ATOMIC_RELAXED);
  cyww.buttons = 0;
  memset(cyww.down, 0, sizeof cyww.down);
  const char* wish = cy_getenv("CYPRA_WINDOW");
  i32 flags = o->flags;
  if (wish && !strcmp(wish, "hidden")) flags |= CYW_HIDDEN;
  if (wish && !strcmp(wish, "back")) flags |= CYW_BACK;
  HWND w = CreateWindowExW(0, L"CypraWindow", title ? title : L"", cyww_style(flags), CW_USEDEFAULT, CW_USEDEFAULT, 640, 480, NULL, NULL, GetModuleHandleW(NULL), NULL);
  free(title);
  if (!w) { cygl_say("the window cannot be opened (error %lu)", GetLastError()); return false; }
  cyww.window = w;
  cyww_mode(o->w, o->h, o->x, o->y, flags, false);
  DragAcceptFiles(w, TRUE);
  cyww.shown = !(flags & CYW_HIDDEN);
  RECT r;
  GetClientRect(w, &r);
  cys_wlock();
  cyw.width = r.right;
  cyw.height = r.bottom;
  cys_wunlock();
  if (flags & CYW_BACK && cyww.shown) SetWindowPos(w, HWND_BOTTOM, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
  else if (cyww.shown) {
    ShowWindow(w, flags & CYW_MAXIMIZED ? SW_SHOWMAXIMIZED : SW_SHOW);
    SetForegroundWindow(w);
    SetFocus(w);
  }
  return true;
}
static void cyww_unmake(void) {
  if (cyww.relative) cyww_raw_mouse(false);
  if (cyww.focus) ClipCursor(NULL);
  cyww.relative = cyww.grabbed = cyww.shown = false;
  HWND w = cyww.window;
  cyww.window = NULL; /* its last messages are nobody's business */
  DestroyWindow(w);
  if (cyww.own_cursor) DestroyCursor(cyww.own_cursor);
  if (cyww.icon) DestroyIcon(cyww.icon);
  cyww.own_cursor = NULL;
  cyww.icon = NULL;
}
/* A picture as an icon or cursor */
static HICON cyww_picture(const u32* p, i32 w, i32 h, bool cursor, i32 x, i32 y) {
  BITMAPV5HEADER b = { .bV5Size = sizeof b, .bV5Width = w, .bV5Height = -h, .bV5Planes = 1, .bV5BitCount = 32, .bV5Compression = BI_BITFIELDS, .bV5RedMask = 0xFF0000, .bV5GreenMask = 0xFF00, .bV5BlueMask = 0xFF, .bV5AlphaMask = 0xFF000000 };
  void* bits = NULL;
  HDC dc = GetDC(NULL);
  HBITMAP color = CreateDIBSection(dc, (BITMAPINFO*)&b, DIB_RGB_COLORS, &bits, NULL, 0), mask = CreateBitmap(w, h, 1, 1, NULL);
  ReleaseDC(NULL, dc);
  HICON r = NULL;
  if (color && mask && bits) {
    memcpy(bits, p, (size_t)w * (size_t)h * 4);
    ICONINFO i = { .fIcon = !cursor, .xHotspot = (DWORD)x, .yHotspot = (DWORD)y, .hbmMask = mask, .hbmColor = color };
    r = CreateIconIndirect(&i);
  }
  if (color) DeleteObject(color);
  if (mask) DeleteObject(mask);
  return r;
}
static bool cyww_change(const CywwAsk* q) {
  HWND w = cyww.window;
  switch (q->what) {
    case CYW_DO_TITLE: { WCHAR* t = cyww_wide(q->p); if (t) SetWindowTextW(w, t); free(t); return true; }
    case CYW_DO_MODE: { /* a, b size; c flags */
      const i32 quiet = cyww.flags & (CYW_HIDDEN | CYW_BACK);
      if (q->c & CYW_FULLSCREEN && !(cyww.flags & CYW_FULLSCREEN)) { cyww.before.length = sizeof cyww.before; GetWindowPlacement(w, &cyww.before); }
      const bool back = cyww.flags & CYW_FULLSCREEN && !(q->c & CYW_FULLSCREEN);
      cyww_mode(q->a, q->b, back ? cyww.before.rcNormalPosition.left : -1, back ? cyww.before.rcNormalPosition.top : -1, (q->c & ~CYW_HIDDEN) | quiet, !back);
      return true;
    }
    case CYW_DO_MOVE: SetWindowPos(w, NULL, q->a, q->b, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE); return true;
    case CYW_DO_CURSOR: { /* a: 0 off, 1 on, 2 the shape b */
      static const LPCWSTR shapes[] = { (LPCWSTR)IDC_ARROW, (LPCWSTR)IDC_IBEAM, (LPCWSTR)IDC_WAIT, (LPCWSTR)IDC_CROSS, (LPCWSTR)IDC_APPSTARTING, (LPCWSTR)IDC_SIZENWSE, (LPCWSTR)IDC_SIZENESW,
                                        (LPCWSTR)IDC_SIZEWE, (LPCWSTR)IDC_SIZENS, (LPCWSTR)IDC_SIZEALL, (LPCWSTR)IDC_NO, (LPCWSTR)IDC_HAND };
      if (q->a < 2) cyww.cursor_on = q->a; else if (q->b >= 0 && q->b < 12) cyww.cursor = LoadCursorW(NULL, shapes[q->b]);
      if (cyww.inside) cyww_pointer();
      return true;
    }
    case CYW_DO_PICTURE_CURSOR: {
      HCURSOR c = cyww_picture(q->p, q->a, q->b, true, q->c, q->d);
      if (!c) return false;
      cyww.cursor = c;
      if (cyww.inside) cyww_pointer();
      if (cyww.own_cursor) DestroyCursor(cyww.own_cursor);
      cyww.own_cursor = c;
      return true;
    }
    case CYW_DO_ICON: {
      HICON i = cyww_picture(q->p, q->a, q->b, false, 0, 0);
      if (!i) return false;
      SendMessageW(w, WM_SETICON, ICON_BIG, (LPARAM)i);
      SendMessageW(w, WM_SETICON, ICON_SMALL, (LPARAM)i);
      if (cyww.icon) DestroyIcon(cyww.icon);
      cyww.icon = i;
      return true;
    }
    case CYW_DO_RELATIVE:
      if (cyww.relative == !!q->a) return true;
      cyww.relative = q->a;
      cyww.absolute = cyww.known_place = false;
      if (cyww.shown) cyww_raw_mouse(q->a);
      cyww_clip();
      if (!q->a && cyww.focus) { POINT p = { cyww.mx, cyww.my }; ClientToScreen(w, &p); SetCursorPos(p.x, p.y); } /* back to where it was */
      if (cyww.inside || q->a) cyww_pointer();
      return true;
    case CYW_DO_GRAB: cyww.grabbed = q->a; cyww_clip(); return true;
    case CYW_DO_WARP: { POINT p = { q->a, q->b }; if (!cyww.focus) return false; ClientToScreen(w, &p); SetCursorPos(p.x, p.y); return true; }
    case CYW_DO_RAISE: if (cyww.flags & CYW_BACK) return false; SetForegroundWindow(w); return true;
    case CYW_DO_MINIMIZE: if (!cyww.shown) return false; ShowWindow(w, SW_MINIMIZE); return true;
    case CYW_DO_MAXIMIZE: if (!cyww.shown) return false; ShowWindow(w, SW_MAXIMIZE); return true;
    case CYW_DO_RESTORE: if (!cyww.shown) return false; ShowWindow(w, SW_RESTORE); return true;
    case CYW_DO_SHOW: if (cy_getenv("CYPRA_WINDOW") && !strcmp(cy_getenv("CYPRA_WINDOW"), "hidden")) return false; cyww.shown = q->a; ShowWindow(w, q->a ? SW_SHOW : SW_HIDE); return true;
    case CYW_DO_COPY: {
      WCHAR* t = cyww_wide(q->p);
      bool ok = false;
      if (t && OpenClipboard(w)) {
        const size_t n = (wcslen(t) + 1) * sizeof *t;
        HGLOBAL g = GlobalAlloc(GMEM_MOVEABLE, n);
        if (g) { memcpy(GlobalLock(g), t, n); GlobalUnlock(g); EmptyClipboard(); ok = SetClipboardData(CF_UNICODETEXT, g) != NULL; if (!ok) GlobalFree(g); }
        CloseClipboard();
      }
      free(t);
      return ok;
    }
    case CYW_DO_PASTE:
      if (OpenClipboard(w)) {
        HANDLE g = GetClipboardData(CF_UNICODETEXT);
        const WCHAR* t = g ? GlobalLock(g) : NULL;
        if (t) { *(char**)q->p = cyww_narrow(t); GlobalUnlock(g); }
        CloseClipboard();
      }
      return true;
  }
  return false;
}
static LRESULT CALLBACK cyww_control(HWND w, UINT msg, WPARAM a, LPARAM l) {
  if (msg == CYWW_OPEN) return cyww_make((const CywwOpen*)l);
  if (msg == CYWW_CLOSE) { if (cyww.window) cyww_unmake(); return 1; }
  if (msg == CYWW_ASK) return cyww.window && cyww_change((const CywwAsk*)l);
  return DefWindowProcW(w, msg, a, l);
}
static DWORD WINAPI cyww_thread(void* ready) {
  cyww_real_pixels();
  WNDCLASSW c = { .lpfnWndProc = cyww_control, .hInstance = GetModuleHandleW(NULL), .lpszClassName = L"CypraControl" };
  RegisterClassW(&c);
  cyww.control = CreateWindowExW(0, L"CypraControl", L"", 0, 0, 0, 0, 0, HWND_MESSAGE, NULL, c.hInstance, NULL);
  SetEvent(ready);
  SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL); /* it hardly works, but it must be there at once */
  MSG m;
  while (cyww.control && GetMessageW(&m, NULL, 0, 0) > 0) {
    TranslateMessage(&m);
    DispatchMessageW(&m);
  }
  return 0;
}

static bool cys_wopen(i32 w, i32 h, i32 x, i32 y, i32 flags, const char* title) {
  cyww_real_pixels();
  if (!cyww.thread) {
    HANDLE ready = CreateEventW(NULL, FALSE, FALSE, NULL);
    cyww.thread = CreateThread(NULL, 1 << 20, cyww_thread, ready, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
    if (cyww.thread) WaitForSingleObject(ready, INFINITE);
    CloseHandle(ready);
  }
  if (!cyww.control) { cygl_say("the thread of the window cannot be started (error %lu)", GetLastError()); return false; }
  CywwOpen o = { w, h, x, y, flags, title };
  if (!SendMessageW(cyww.control, CYWW_OPEN, 0, (LPARAM)&o)) return false;
  cyww.dc = GetDC(cyww.window);
  return true;
}
static void cys_wclose(void) {
  if (cyww.rc) {
    cygl_lost(cyww.rc);
    if (cywgl.current() == cyww.rc) cywgl.use(NULL, NULL);
    cywgl.drop(cyww.rc);
    cyww.rc = NULL;
  }
  if (cyww.window) ReleaseDC(cyww.window, cyww.dc);
  cyww.dc = NULL;
  SendMessageW(cyww.control, CYWW_CLOSE, 0, 0);
}
/* The program ends with an open window: its context goes first, see cywgl_end() */
static void cyww_end(void) {
  if (!cyww.rc || cywgl.current() != cyww.rc) return; /* another thread draws in it */
  cygl_lost(cyww.rc);
  cywgl.use(NULL, NULL);
  cywgl.drop(cyww.rc);
  cyww.rc = NULL;
}
CY_ONE bool cyww_ends;
static bool cys_wgraphics(const CyGlWish* wish) {
  if (!cyww_ends) { cyww_ends = true; atexit(cyww_end); }
  if (cyww.rc) return cywgl.use(cyww.dc, cyww.rc) && cygl_attach() >= 0;
  if (!cywgl_start()) return false;
  const i64 other = cygl_here();
  HGLRC share = other >= 0 ? CYGL_CONTEXT(other)->rc : cywgl.current();
  if (!cywgl_format(cyww.dc, wish)) return false;
  cyww.rc = cywgl_create(cyww.dc, wish, share);
  if (!cyww.rc || !cywgl.use(cyww.dc, cyww.rc)) return false;
  return cygl_adopt(cyww.dc, cyww.rc, cyww.window, false, other >= 0 ? CYGL_CONTEXT(other)->group : 0) >= 0;
}
static void cys_wswap(void) {
  __atomic_store_n(&cyww.drawn, true, __ATOMIC_RELAXED);
  if (cyww.dc) cywgl.swap(cyww.dc);
  const i64 c = cygl_here();
  if (c >= 0 && CYGL_CONTEXT(c)->ndead) cygl_use(c);
}
static bool cys_winterval(i32 n) { return cyww.rc && cywgl.interval && (cywgl.interval(n) || (n < 0 && cywgl.interval(1))); }
CY_ONE struct { bool asked; HRESULT (WINAPI* flush)(void); } cyww_dwm;
static void cys_wput(const u32* pixels, i32 w, i32 h, i32 x, i32 y, i32 dw, i32 dh, bool wait) {
  const BITMAPINFO b = { .bmiHeader = { .biSize = sizeof(BITMAPINFOHEADER), .biWidth = w, .biHeight = -h, .biPlanes = 1, .biBitCount = 32, .biCompression = BI_RGB } };
  RECT r;
  if (!cyww.dc || !GetClientRect(cyww.window, &r)) return;
  __atomic_store_n(&cyww.drawn, true, __ATOMIC_RELAXED);
  if (x > 0 || y > 0 || x + dw < r.right || y + dh < r.bottom) {
    const RECT around[4] = { { 0, 0, r.right, y }, { 0, y + dh, r.right, r.bottom }, { 0, y, x, y + dh }, { x + dw, y, r.right, y + dh } };
    for (i32 i = 0; i < 4; i++) if (around[i].right > around[i].left && around[i].bottom > around[i].top) FillRect(cyww.dc, &around[i], GetStockObject(BLACK_BRUSH));
  }
  if (dw == w && dh == h) SetDIBitsToDevice(cyww.dc, x, y, (DWORD)w, (DWORD)h, 0, 0, 0, (UINT)h, pixels, &b, DIB_RGB_COLORS);
  else {
    SetStretchBltMode(cyww.dc, COLORONCOLOR);
    StretchDIBits(cyww.dc, x, y, dw, dh, 0, 0, w, h, pixels, &b, DIB_RGB_COLORS, SRCCOPY);
  }
  GdiFlush();
  if (wait) {
    if (!cyww_dwm.asked) { HMODULE d = LoadLibraryW(L"dwmapi.dll"); cyww_dwm.flush = d ? (void*)GetProcAddress(d, "DwmFlush") : NULL; cyww_dwm.asked = true; }
    if (cyww_dwm.flush) cyww_dwm.flush();
  }
}
static bool cys_wdo(i32 what, i32 a, i32 b, i32 c, i32 d, const void* p) {
  CywwAsk q = { what, a, b, c, d, p, false };
  return SendMessageW(cyww.control, CYWW_ASK, 0, (LPARAM)&q) != 0;
}
typedef struct { i32 left; HMONITOR found; } CywwFind;
static BOOL CALLBACK cyww_find(HMONITOR m, HDC dc, RECT* r, LPARAM l) {
  CywwFind* f = (CywwFind*)l;
  (void)dc; (void)r;
  f->found = m;
  return f->left-- > 0;
}
static i32 cys_wscreen(i32 i, i32 what) {
  MONITORINFOEXW m = { .cbSize = sizeof m };
  cyww_real_pixels();
  HMONITOR h = MonitorFromPoint((POINT){ 0, 0 }, MONITOR_DEFAULTTOPRIMARY); /* the first one */
  if (i > 0) { /* the others in the order of the system */
    CywwFind f = { 0, NULL };
    for (i32 k = 0, seen = 0; ; k++) {
      f = (CywwFind){ k, NULL };
      EnumDisplayMonitors(NULL, NULL, cyww_find, (LPARAM)&f);
      if (f.left >= 0) return -1; /* there are fewer than k + 1 */
      if (f.found != h && ++seen == i) break;
    }
    h = f.found;
  }
  if (i < 0 || !GetMonitorInfoW(h, (MONITORINFO*)&m)) return -1;
  switch (what) {
    case 0: return m.rcMonitor.left;
    case 1: return m.rcMonitor.top;
    case 2: return m.rcMonitor.right - m.rcMonitor.left;
    case 3: return m.rcMonitor.bottom - m.rcMonitor.top;
    case 4: { DEVMODEW d = { .dmSize = sizeof d }; return EnumDisplaySettingsW(m.szDevice, ENUM_CURRENT_SETTINGS, &d) ? (i32)d.dmDisplayFrequency : 60; }
    case 5: {
      HMODULE s = LoadLibraryW(L"shcore.dll");
      HRESULT (WINAPI* f)(HMONITOR, int, UINT*, UINT*) = s ? (void*)GetProcAddress(s, "GetDpiForMonitor") : NULL;
      UINT x = 96, y = 96;
      if (f) f(h, 0, &x, &y);
      return (i32)(x * 100 / 96);
    }
    case 6: return m.rcWork.right - m.rcWork.left; /* without the bar of the system */
    case 7: return m.rcWork.bottom - m.rcWork.top;
  }
  return -1;
}
#endif
