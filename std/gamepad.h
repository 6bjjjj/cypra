/* Game controllers for pygame.joystick, through XInput (part of Windows since Vista). Asking for a controller that is not there can take a millisecond, so a
   thread looks after the empty places twice per second and the program reads only what exists. */
#ifndef CY_GAMEPAD_H
#define CY_GAMEPAD_H
#include "cypra.h"
#include <string.h>
typedef struct { u32 packet; u16 buttons; u8 lt, rt; i16 lx, ly, rx, ry; } CyPad; /* the layout of XINPUT_STATE */
/* one and the same variable in all C files of a program, see sound.h */
struct CyPads { int here[4]; int run, fake, threads; CyPad pad[4]; };
/* `run`: whether the thread is there. Who starts again before it has noticed the end takes the same thread: otherwise it would go on beside the new one. */
enum { CYJ_NONE, CYJ_RUNS, CYJ_ENDS };
static bool cyj_turn(int from, int to);
__attribute__((common)) struct CyPads cyj;
#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
typedef struct { u16 left, right; } CyRumble;
typedef struct { u8 type, level; } CyBattery;
__attribute__((common)) DWORD (WINAPI *cyj_get)(DWORD, CyPad*);
__attribute__((common)) DWORD (WINAPI *cyj_set)(DWORD, CyRumble*);
__attribute__((common)) DWORD (WINAPI *cyj_battery)(DWORD, BYTE, CyBattery*);
static DWORD WINAPI cyj_watch(void* first) {
  CyPad p;
  if (!first) __atomic_add_fetch(&cyj.threads, 1, __ATOMIC_RELAXED);
  do {
    for (DWORD i = 0; i < 4; i++) if (!__atomic_load_n(&cyj.fake, __ATOMIC_ACQUIRE) && !__atomic_load_n(&cyj.here[i], __ATOMIC_ACQUIRE) && cyj_get(i, &p) == 0) __atomic_store_n(&cyj.here[i], 1, __ATOMIC_RELEASE);
    if (first) return 0;
    Sleep(500);
  } while (!cyj_turn(CYJ_ENDS, CYJ_NONE));
  __atomic_sub_fetch(&cyj.threads, 1, __ATOMIC_RELAXED);
  return 0;
}
static bool cyj_start(void) {
  if (__atomic_load_n(&cyj.run, __ATOMIC_ACQUIRE) == CYJ_RUNS) return true;
  if (!cyj_get) {
    HMODULE m = LoadLibraryA("xinput1_4.dll");
    if (!m) m = LoadLibraryA("xinput9_1_0.dll");
    if (!m) return false;
    void* f = (void*)GetProcAddress(m, (LPCSTR)(uintptr_t)100); /* like XInputGetState, but it knows the button in the middle, too */
    if (!f) f = (void*)GetProcAddress(m, "XInputGetState");
    cyj_get = (DWORD (WINAPI*)(DWORD, CyPad*))f;
    cyj_set = (DWORD (WINAPI*)(DWORD, CyRumble*))(void*)GetProcAddress(m, "XInputSetState");
    cyj_battery = (DWORD (WINAPI*)(DWORD, BYTE, CyBattery*))(void*)GetProcAddress(m, "XInputGetBatteryInformation");
    if (!cyj_get) return false;
  }
  cyj_watch(&cyj);
  if (cyj_turn(CYJ_ENDS, CYJ_RUNS)) return true;
  __atomic_store_n(&cyj.run, CYJ_RUNS, __ATOMIC_RELEASE);
  HANDLE t = CreateThread(0, 1 << 16, cyj_watch, 0, 0, 0);
  if (t) CloseHandle(t);
  else __atomic_store_n(&cyj.run, CYJ_NONE, __ATOMIC_RELEASE);
  return true;
}
static void cyj_read_(i64 i) {
  if (!cyj.fake && __atomic_load_n(&cyj.here[i], __ATOMIC_ACQUIRE) && cyj_get(( DWORD)i, &cyj.pad[i]) != 0) __atomic_store_n(&cyj.here[i], 0, __ATOMIC_RELEASE);
}
static bool cyj_rumble(i64 i, f64 low, f64 high) {
  CyRumble r = { (u16)(low * 65535), (u16)(high * 65535) };
  return !cyj.fake && cyj_set && __atomic_load_n(&cyj.here[i & 3], __ATOMIC_ACQUIRE) && cyj_set((DWORD)i & 3, &r) == 0;
}
static i64 cyj_power(i64 i) { /* 0 empty ... 3 full, 4 cable, -1 unknown */
  CyBattery b = { 255, 0 };
  if (cyj.fake || !cyj_battery || cyj_battery((DWORD)i & 3, 0, &b) != 0 || b.type == 255 || b.type == 0) return -1;
  return b.type == 1 ? 4 : b.level;
}
#else
static bool cyj_start(void) { return true; }
static void cyj_read_(i64 i) { (void)i; }
static bool cyj_rumble(i64 i, f64 low, f64 high) { (void)i; (void)low; (void)high; return false; }
static i64 cyj_power(i64 i) { (void)i; return -1; }
#endif
static bool cyj_turn(int from, int to) { return __atomic_compare_exchange_n(&cyj.run, &from, to, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE); }
static void cyj_stop(void) { cyj_turn(CYJ_RUNS, CYJ_ENDS); }
/* Reads place i (0 to 3); false when nothing is there. out: list[int] with buttons, two triggers, four halves of the sticks */
static bool cyj_read(i64 i, const void* out) {
  i &= 3;
  cyj_read_(i);
  if (!__atomic_load_n(&cyj.here[i], __ATOMIC_ACQUIRE)) return false;
  const CyPad* p = &cyj.pad[i];
  i64 v[7] = { p->buttons, p->lt, p->rt, p->lx, p->ly, p->rx, p->ry };
  memcpy(((const CyListU8*)out)->data, v, sizeof v);
  return true;
}
/* For tests: how many threads look for controllers */
static i64 cyj_threads(void) { return __atomic_load_n(&cyj.threads, __ATOMIC_RELAXED); }
/* For tests: from now on only controllers made up here exist */
static void cyj_pretend(i64 i, bool here, i64 buttons, i64 lt, i64 rt, i64 lx, i64 ly, i64 rx, i64 ry) {
  if (!cyj.fake) {
    __atomic_store_n(&cyj.fake, 1, __ATOMIC_RELEASE);
    for (i32 k = 0; k < 4; k++) __atomic_store_n(&cyj.here[k], 0, __ATOMIC_RELEASE);
  }
  cyj.pad[i & 3] = (CyPad){ 0, (u16)buttons, (u8)lt, (u8)rt, (i16)lx, (i16)ly, (i16)rx, (i16)ry };
  __atomic_store_n(&cyj.here[i & 3], here, __ATOMIC_RELEASE);
}
#endif
