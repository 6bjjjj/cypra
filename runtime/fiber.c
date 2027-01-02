/* Cypra runtime: several stacks in one thread, for the modules threading, queue, concurrent.futures and asyncio. Part of a program only
   when it uses them.

   Only one fiber of a thread runs at a time, until it calls cys_fiber_switch() itself: like the threads of Python they never run
   at the same moment, but share all objects of the thread. Which one is next is decided by std/_fibers.cyp. */
#ifndef _WIN32
#define _GNU_SOURCE
#endif
#include "internal.h"
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <sys/mman.h>
#include <ucontext.h>
#include <unistd.h>
#endif
#define MIN(a, b) ((a) < (b) ? (a) : (b))

enum { STACK = 8 << 20, FIRST = 64 << 10, GUARD = 1 << 20 }; /* reserved for a fiber, in use from the start, and never used */

typedef struct Fiber {
  bool used, started;
  CyClosure* run;       /* what it does; the collector keeps it */
  const char* low;      /* the part of its stack that is in use while another one runs: [low, base) */
  const char* base;
  /* its part of cy_th */
  CyHandler* handlers;
  void* extra;
  CyFrame* frames;
  i32 show_depth, gens;
  const void* showing[CY_SHOWN];
  struct CyDeep* deep;
#ifdef _WIN32
  void* os;
#else
  ucontext_t os;
  char* stack;
  void* fake;           /* for the address sanitizer */
#endif
} Fiber;
typedef struct Fibers {
  Fiber** all;          /* by number; 0 is the stack that the thread began with */
  i64 count, now, gone; /* gone: ended, but its stack was still in use when it said so; -1 for none */
  CyClosure *wait, *sleep;
} Fibers;
#ifdef CY_MT
static __thread Fibers* mine;
#else
static Fibers* mine;
#endif

void cy_deep_free(struct CyDeep* d); /* gc.c */
static CY_COLD CY_NORET void fail_memory(void) { cy_raise(CY_E_MEMORY, NULL, "out of memory for another stack"); }

static void mark_fibers(CyHeap* h, void (*mark)(CyHeap*, const char*, const char*)) {
  Fibers* a = mine;
  if (!a) return;
  for (i64 i = 0; i < a->count; i++) {
    Fiber* f = a->all[i];
    if (!f || !f->used || i == a->now) continue;
    mark(h, (const char*)&f->run, (const char*)(&f->run + 1));
    mark(h, (const char*)&f->extra, (const char*)(&f->extra + 1));
    if (f->started) mark(h, f->low, f->base);
  }
}

static void drop(Fiber* f) {
#ifdef _WIN32
  if (f->os) DeleteFiber(f->os);
#else
  if (f->stack) munmap(f->stack, STACK);
#endif
  cy_deep_free(f->deep);
  free(f);
}
static i64 add(Fibers* a) {
  i64 i = 0;
  while (i < a->count && a->all[i]) i++;
  if (i == a->count) {
    i64 n = a->count ? a->count * 2 : 16;
    Fiber** all = realloc(a->all, (size_t)n * sizeof *all);
    if (!all) fail_memory();
    memset(all + a->count, 0, (size_t)(n - a->count) * sizeof *all);
    a->all = all;
    a->count = n;
  }
  if (!(a->all[i] = calloc(1, sizeof(Fiber)))) fail_memory();
  a->all[i]->used = true;
  return i;
}
/* The fibers of this thread; the first call makes its own stack one of them. */
static Fibers* fibers(void) {
  if (mine) return mine;
  Fibers* a = calloc(1, sizeof(Fibers));
  if (!a) fail_memory();
  a->gone = -1;
  Fiber* f = a->all ? NULL : (add(a), a->all[0]);
  f->started = true;
  f->base = cy_th.stack_base;
#ifdef _WIN32
  f->os = IsThreadAFiber() ? GetCurrentFiber() : ConvertThreadToFiberEx(NULL, FIBER_FLAG_FLOAT_SWITCH);
  if (!f->os) fail_memory();
#endif
  __atomic_store_n(&cy_mark_fibers, mark_fibers, __ATOMIC_RELEASE);
  return mine = a;
}

/* The address sanitizer has to know which stack is in use, or it takes what one fiber has left for a fault of another. */
#if defined(__SANITIZE_ADDRESS__) && !defined(_WIN32)
void __sanitizer_start_switch_fiber(void** save, const void* bottom, size_t size);
void __sanitizer_finish_switch_fiber(void* save, const void** old_bottom, size_t* old_size);
static __thread const void* first_bottom; /* of the stack that the thread itself began with */
static __thread size_t first_size;
#define LEAVE_STACK(f, t, ended) __sanitizer_start_switch_fiber((ended) ? NULL : &(f)->fake, (t)->stack ? (t)->stack : first_bottom, (t)->stack ? STACK : first_size)
#define ENTER_STACK(f) do { const void* b_; size_t n_; __sanitizer_finish_switch_fiber((f)->fake, &b_, &n_); if (!first_bottom) { first_bottom = b_; first_size = n_; } } while (0)
#else
#define LEAVE_STACK(f, t, ended) ((void)0)
#define ENTER_STACK(f) ((void)0)
#endif

static __attribute__((noinline)) void go(Fibers* a, i64 to) {
  cy_regions_close();
  Fiber *f = a->all[a->now], *t = a->all[to];
  CyJmp regs; /* the callee-saved registers, on the stack where the collector finds them */
  cy_setjmp(&regs);
  f->low = MIN((const char*)&regs, (const char*)__builtin_frame_address(0));
  f->handlers = cy_th.handlers;
  f->extra = cy_th.extra;
  f->frames = cy_th.frames;
  f->show_depth = cy_th.show_depth;
  f->gens = cy_th.gens;
  if (f->show_depth > 0) memcpy(f->showing, cy_th.showing, (size_t)MIN(f->show_depth, CY_SHOWN) * sizeof *f->showing);
  f->deep = cy_th.deep;
  cy_th.handlers = t->handlers;
  cy_th.extra = t->extra;
  cy_th.frames = t->frames;
  cy_th.show_depth = t->show_depth;
  cy_th.gens = t->gens;
  if (t->show_depth > 0) memcpy(cy_th.showing, t->showing, (size_t)MIN(t->show_depth, CY_SHOWN) * sizeof *t->showing);
  cy_th.deep = t->deep;
  const i64 from = a->now;
  (void)from;
  a->now = to;
  cy_th.fiber = (u32)to;
  if (t->started) CY_STACK((void*)(uintptr_t)t->base);
  cy_th.others++;
#ifdef _WIN32
  SwitchToFiber(t->os);
#else
  LEAVE_STACK(f, t, a->gone == from);
  swapcontext(&f->os, &t->os);
  ENTER_STACK(f);
#endif
  __asm__ volatile("" : : "r"(&regs) : "memory");
  /* Somebody has switched back to this one. */
  if (a->gone >= 0 && a->gone != a->now) { drop(a->all[a->gone]); a->all[a->gone] = NULL; a->gone = -1; }
}

static void begin(void) {
  Fibers* a = mine;
  Fiber* f = a->all[a->now];
#ifdef _WIN32
  f->base = (const char*)((NT_TIB*)NtCurrentTeb())->StackBase;
  ULONG guarantee = 64 << 10; /* room for the stack overflow handler */
  SetThreadStackGuarantee(&guarantee);
#else
  ENTER_STACK(f);
  f->base = f->stack + STACK;
#endif
  CY_STACK((void*)(uintptr_t)f->base);
  f->started = true;
  if (a->gone >= 0 && a->gone != a->now) { drop(a->all[a->gone]); a->all[a->gone] = NULL; a->gone = -1; }
  CyClosure* c = f->run;
  ((void (*)(void*))c->code)(c->env); /* ends with cys_fiber_finish() */
  cy_raise(CY_E_RUNTIME, NULL, "a fiber returned");
}
#ifdef _WIN32
static VOID CALLBACK enter(void* unused) { (void)unused; begin(); }
#endif

i64 cys_fiber_new(void* run) {
  Fibers* a = fibers();
  i64 i = add(a);
  Fiber* f = a->all[i];
  f->run = run;
#ifdef _WIN32
  f->os = CreateFiberEx(FIRST, STACK, FIBER_FLAG_FLOAT_SWITCH, enter, NULL);
  if (!f->os) { free(f); a->all[i] = NULL; fail_memory(); }
#else
  char* p = mmap(NULL, STACK, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS
#ifdef MAP_NORESERVE
                 | MAP_NORESERVE
#endif
                 , -1, 0);
  if (p == MAP_FAILED) { free(f); a->all[i] = NULL; fail_memory(); }
  mprotect(p, GUARD, PROT_NONE); /* a stack that grows too long gets here; no function has so many variables that a call jumps over it */
  f->stack = p;
#if defined(__SANITIZE_ADDRESS__)
  void __asan_unpoison_memory_region(const volatile void*, size_t);
  __asan_unpoison_memory_region(p, STACK); /* the stack of a fiber that has ended may have been here */
#endif
  getcontext(&f->os);
  f->os.uc_stack.ss_sp = p;
  f->os.uc_stack.ss_size = STACK;
  f->os.uc_link = NULL;
  makecontext(&f->os, begin, 0);
#endif
  return i;
}
i64 cys_fiber_now(void) { return mine ? mine->now : 0; }
void cys_fiber_switch(i64 to) {
  Fibers* a = fibers();
  if (to < 0 || to >= a->count || !a->all[to] || !a->all[to]->used) cy_raise(CY_E_RUNTIME, NULL, "no such fiber");
  if (to != a->now) go(a, to);
}
/* The last thing that a fiber does: its stack is freed by the next one that runs. */
void cys_fiber_finish(i64 next) {
  Fibers* a = mine;
  a->all[a->now]->used = false;
  a->all[a->now]->run = NULL;
  a->gone = a->now;
  go(a, next);
}

/* Calls that would stop the whole thread ask the scheduler to run others meanwhile: wait(socket, for writing?, seconds) gives 1 when it
   is ready and 0 when time is up, sleep(seconds) returns later. The caller keeps both closures reachable. */
static int wait_for_socket(i64 s, bool write, i64 ms) {
  Fibers* a = mine;
  if (!a || !a->wait) return -2;
  return (int)((i64 (*)(void*, i64, bool, f64))a->wait->code)(a->wait->env, s, write, ms < 0 ? -1.0 : (f64)ms / 1000);
}
static bool sleep_for(f64 seconds) {
  Fibers* a = mine;
  if (!a || !a->sleep) return false;
  ((void (*)(void*, f64))a->sleep->code)(a->sleep->env, seconds);
  return true;
}
void cys_fiber_hooks(void* wait, void* sleep) {
  Fibers* a = fibers();
  a->wait = wait;
  a->sleep = sleep;
  __atomic_store_n(&cy_socket_hook, wait_for_socket, __ATOMIC_RELEASE);
  __atomic_store_n(&cy_sleep_hook, sleep_for, __ATOMIC_RELEASE);
}
