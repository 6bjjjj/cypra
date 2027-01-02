/* The way to the loudspeakers for pygame.mixer (WASAPI on Windows). What is heard, voices, volumes, fades, loops and pitch, is calculated in pygame/_mix.cyp; that
   code runs on a thread of its own and asks here how many frames the device takes. */
#ifndef CY_SOUND_H
#define CY_SOUND_H
#include "cypra.h"
/* The compiler may put a big program into several C files, and each of them reads this header: variables that remember something must be one and the same in all
   of them. `common` does that for variables that begin with 0. */
#define CY_ONE __attribute__((common))
/* the numbers of a list, whatever their type */
#define CYB_DATA_(list) (((const CyListU8*)(list))->data)
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef COBJMACROS
#define COBJMACROS
#endif
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#else
#include <time.h>
#endif

/* ------------------------------------------------------------------ between the program and the thread that mixes */

struct CyMixer {
  i64 late;                            /* how often the device ran empty */
  int stop;
  uintptr_t taken;                     /* the thread that has the device, from cym_open() to cym_shut(); 0: nobody */
  int saying;                          /* somebody reads or writes `why` */
  char why[160];
};
CY_ONE struct CyMixer cym;
static void cym_ask_stop(bool on) { __atomic_store_n(&cym.stop, on, __ATOMIC_RELEASE); }
static i64 cym_late(void) { return __atomic_load_n(&cym.late, __ATOMIC_RELAXED); }
static void cym_say_lock(void) { while (__atomic_exchange_n(&cym.saying, 1, __ATOMIC_ACQUIRE)) {} }
static void cym_say_unlock(void) { __atomic_store_n(&cym.saying, 0, __ATOMIC_RELEASE); }
static void cym_say(const char* what, unsigned long code) { /* code 0: no number */
  char text[sizeof cym.why];
  if (code) snprintf(text, sizeof text, "%s (WASAPI: 0x%08lX)", what, code); else snprintf(text, sizeof text, "%s", what);
  cym_say_lock();
  memcpy(cym.why, text, sizeof text);
  cym_say_unlock();
}
static CyR cym_why(void) {
  char text[sizeof cym.why];
  cym_say_lock();
  memcpy(text, cym.why, sizeof text);
  cym_say_unlock();
  return cy_r(cy_str_z(text));
}

/* ------------------------------------------------------------------ the device; everything below runs on the mixing thread */

static bool cym_mine(void) { return __atomic_load_n(&cym.taken, __ATOMIC_ACQUIRE) == (uintptr_t)&cy_th; }
static bool cym_take(void) { uintptr_t nobody = 0; return __atomic_compare_exchange_n(&cym.taken, &nobody, (uintptr_t)&cy_th, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE); }
static void cym_give(void) { __atomic_store_n(&cym.taken, 0, __ATOMIC_RELEASE); }
static void cym_check(void) { if (!cym_mine()) cy_raise(CY_E_RUNTIME, NULL, "the sound device belongs to another thread"); }

struct CySpeakers {
  bool quiet;                          /* everything as usual, but only zeros reach the loudspeakers: for tests */
  i64 rate, size;                      /* frames per second; frames that wait in the device at most */
  f64 since, given;                    /* without a device: a clock and the frames it has taken */
  f32* at; i64 want, have;
#ifdef _WIN32
  IMMDeviceEnumerator* all; IMMDevice* device; IAudioClient* client; IAudioRenderClient* render; HANDLE event;
  UINT32 frames; bool com, broken, begun; f64 retry;
#endif
};
CY_ONE struct CySpeakers cyd;
#ifdef _WIN32
static f64 cym_clock(void) { LARGE_INTEGER f, t; QueryPerformanceFrequency(&f); QueryPerformanceCounter(&t); return (f64)t.QuadPart / (f64)f.QuadPart; }
static void cym_nap(int ms) { Sleep((DWORD)ms); }
static const GUID cym_CLSID_enum = { 0xBCDE0395, 0xE52F, 0x467C, { 0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E } };
static const GUID cym_IID_enum = { 0xA95664D2, 0x9614, 0x4F35, { 0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6 } };
static const GUID cym_IID_client = { 0x1CB9AD4C, 0xDBFA, 0x4C32, { 0xB1, 0x78, 0xC2, 0xF5, 0x68, 0xA7, 0x03, 0xB2 } };
static const GUID cym_IID_render = { 0xF294ACFC, 0x3146, 0x4483, { 0xA7, 0xBF, 0xAD, 0xDC, 0xA7, 0xC2, 0x60, 0xE2 } };
static void cym_close_device(void) {
  if (cyd.client && cyd.begun) IAudioClient_Stop(cyd.client);
  if (cyd.render) IAudioRenderClient_Release(cyd.render);
  if (cyd.client) IAudioClient_Release(cyd.client);
  if (cyd.device) IMMDevice_Release(cyd.device);
  cyd.render = 0; cyd.client = 0; cyd.device = 0; cyd.begun = false;
}
static bool cym_open_device(void) {
  const char* step = "there is no sound output";
  HRESULT r = IMMDeviceEnumerator_GetDefaultAudioEndpoint(cyd.all, eRender, eConsole, &cyd.device);
  if (SUCCEEDED(r)) { step = "the sound output cannot be used"; r = IMMDevice_Activate(cyd.device, &cym_IID_client, CLSCTX_ALL, 0, (void**)&cyd.client); }
  if (SUCCEEDED(r)) {
    /* two channels of floats at our rate; Windows converts to what the device wants */
    WAVEFORMATEX f = { 3 /* floats */, 2, (DWORD)cyd.rate, (DWORD)cyd.rate * 8, 8, 32, 0 };
    r = IAudioClient_Initialize(cyd.client, AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
                                (REFERENCE_TIME)(cyd.size * 10000000 / cyd.rate), 0, &f, 0);
  }
  if (SUCCEEDED(r)) r = IAudioClient_SetEventHandle(cyd.client, cyd.event);
  if (SUCCEEDED(r)) r = IAudioClient_GetBufferSize(cyd.client, &cyd.frames);
  if (SUCCEEDED(r)) r = IAudioClient_GetService(cyd.client, &cym_IID_render, (void**)&cyd.render);
  if (SUCCEEDED(r)) return true;
  cym_say(step, (unsigned long)r);
  cym_close_device();
  return false;
}
static bool cym_open(i64 rate, i64 size, i64 how) { /* how 0: loudspeakers, 1: the same, but silent, 2: only a clock */
  if (!cym_take()) { cym_say("another thread mixes the sound of this program", 0); return false; }
  memset(&cyd, 0, sizeof cyd);
  __atomic_store_n(&cym.late, 0, __ATOMIC_RELAXED);
  cym_say("", 0);
  cyd.rate = rate; cyd.size = size; cyd.quiet = how == 1;
  /* the scheduler prefers threads that make sound; avrt.dll does that, and a high priority is the way without it */
  HMODULE avrt = LoadLibraryA("avrt.dll");
  typedef HANDLE (WINAPI *Join)(LPCSTR, LPDWORD);
  Join join = avrt ? (Join)(void*)GetProcAddress(avrt, "AvSetMmThreadCharacteristicsA") : 0;
  DWORD index = 0;
  if (!join || !join("Pro Audio", &index)) SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);
  if (how != 2) {
    HRESULT r = CoInitializeEx(0, COINIT_MULTITHREADED);
    cyd.com = SUCCEEDED(r);
    cyd.event = CreateEventA(0, FALSE, FALSE, 0);
    r = CoCreateInstance(&cym_CLSID_enum, 0, CLSCTX_ALL, &cym_IID_enum, (void**)&cyd.all);
    if (FAILED(r)) { cym_say("Windows has no sound service", (unsigned long)r); return false; }
    if (!cym_open_device()) return false;
  }
  cyd.since = cym_clock();
  return true;
}
static void cym_shut(void) {
  if (!cym_mine()) return; /* nothing was opened here */
  cym_close_device();
  if (cyd.all) IMMDeviceEnumerator_Release(cyd.all);
  if (cyd.event) CloseHandle(cyd.event);
  cyd.all = 0; cyd.event = 0;
  if (cyd.com) CoUninitialize();
  cyd.com = false;
  cym_give();
}
#else
static f64 cym_clock(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (f64)t.tv_sec + (f64)t.tv_nsec * 1e-9; }
static void cym_nap(int ms) { struct timespec t = { ms / 1000, ms % 1000 * 1000000L }; nanosleep(&t, 0); }
static bool cym_open(i64 rate, i64 size, i64 how) {
  if (!cym_take()) { cym_say("another thread mixes the sound of this program", 0); return false; }
  memset(&cyd, 0, sizeof cyd);
  __atomic_store_n(&cym.late, 0, __ATOMIC_RELAXED);
  cym_say("", 0);
  cyd.rate = rate; cyd.size = size;
  if (how != 2) { cym_say("this system has no way to the loudspeakers yet: only init(devicename=\"off\") and \"memory\" work", 0); return false; }
  cyd.since = cym_clock();
  return true;
}
static void cym_shut(void) { if (cym_mine()) cym_give(); }
#endif
/* Waits until there is room and tells how many frames; -1 when the thread shall end */
static i64 cym_wait(void) {
  cym_check();
  for (;;) {
    if (__atomic_load_n(&cym.stop, __ATOMIC_ACQUIRE)) return -1;
#ifdef _WIN32
    if (cyd.client) {
      if (cyd.begun) WaitForSingleObject(cyd.event, 200);
      UINT32 waiting = 0;
      BYTE* p = 0;
      HRESULT r = IAudioClient_GetCurrentPadding(cyd.client, &waiting);
      if (SUCCEEDED(r)) {
        if (waiting >= cyd.frames) continue;
        if (!waiting && cyd.begun) __atomic_add_fetch(&cym.late, 1, __ATOMIC_RELAXED);
        r = IAudioRenderClient_GetBuffer(cyd.render, cyd.frames - waiting, &p);
      }
      if (FAILED(r)) { cym_close_device(); cyd.broken = true; cyd.retry = cym_clock() + 0.2; cyd.since = cym_clock(); cyd.given = 0; continue; } /* unplugged */
      cyd.at = (f32*)(void*)p; cyd.want = (i64)(cyd.frames - waiting); cyd.have = 0;
      return cyd.want;
    }
    if (cyd.broken && cym_clock() > cyd.retry) { /* perhaps there is another output by now */
      cyd.retry = cym_clock() + 1;
      if (cym_open_device()) { cyd.broken = false; continue; }
    }
#endif
    i64 n = (i64)((cym_clock() - cyd.since) * (f64)cyd.rate - cyd.given); /* the time goes on without a device, too */
    if (n >= cyd.rate / 200) {
      if (n > cyd.size) n = cyd.size;
      cyd.given = (cym_clock() - cyd.since) * (f64)cyd.rate;
      cyd.at = 0; cyd.want = n; cyd.have = 0;
      return n;
    }
    cym_nap(3);
  }
}
static void cym_put(const void* list, i64 from, i64 n) {
  cym_check();
  if (n > cyd.want - cyd.have) n = cyd.want - cyd.have;
  if (cyd.at && n > 0) {
    if (cyd.quiet) memset(cyd.at + 2 * cyd.have, 0, (size_t)n * 8);
    else memcpy(cyd.at + 2 * cyd.have, (const f32*)(const void*)CYB_DATA_(list) + 2 * from, (size_t)n * 8);
  }
  cyd.have += n;
}
static void cym_done(void) {
  cym_check();
#ifdef _WIN32
  if (cyd.client) {
    IAudioRenderClient_ReleaseBuffer(cyd.render, (UINT32)cyd.have, 0);
    if (!cyd.begun) { IAudioClient_Start(cyd.client); cyd.begun = true; }
  }
#endif
}
#endif
