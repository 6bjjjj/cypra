/* Cypra runtime: parcels, tasks, channels and parallel loops. Part of a program only when it uses threads (CY_MT).

   Every thread has a heap of its own, and no heap ever points into another one. What crosses threads is copied into a
   parcel (malloc memory) by the sender and out of it by the receiver. The one exception are the chunks of a parallel loop:
   they read the objects of the waiting caller, which the compiler proves to be read-only. */
#ifndef _WIN32
#define _GNU_SOURCE
#endif
#include "internal.h"
#ifndef CY_MT
typedef int cy_threads_are_off; /* a translation unit must not be empty */
#else
#include <stdio.h>
#include <time.h>
#include <stdlib.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <errno.h>
#include <pthread.h>
#include <unistd.h>
#include <sys/resource.h>
#include <time.h>
#ifdef __APPLE__
#include <dlfcn.h>
#endif
#endif

extern void* cy_alloc_final(size_t size, u32 tid); /* gc.c: cy_alloc for types with a finalizer */
extern i64 cys_time_ns(void);                      /* os.c: monotonic clock */
extern i64 cys_cpu_count(bool all);                /* os.c: processors that this process may use */
extern f64 cys_time_mono(void);                    /* os.c, and the next four */
extern i64 cys_tcp_guest(i64 h);
extern void cy_guest_gone(i64 h);
extern i64 cy_sock_recv(i64 socket, char* p, i64 n);
extern CyListU8* cy_list_bytes(const char* p, i64 n);
#ifdef __linux__
extern i64 cy_sock_send(i64 socket, const char* p, i64 n);
extern void cy_sock_end(i64 socket);
extern char* cy_http_send_now(i64 socket, CyS head, bool date, CyListU8* body, i64* left);
#endif
extern void cys_tcp_close(i64 h);
extern void cys_sleep(f64 seconds);
extern u32 cys_left_open(void);
extern bool cys_is_open(i64 h);
#ifdef CY_GC_STRESS /* for tests: a collection before every allocation of this file */
static inline void* stress_alloc(size_t size, u32 tid) { cy_gc_collect(); return cy_alloc(size, tid); }
static inline void* stress_alloc_final(size_t size, u32 tid) { cy_gc_collect(); return cy_alloc_final(size, tid); }
#define cy_alloc stress_alloc
#define cy_alloc_final stress_alloc_final
#endif

/* Keeps a GC object reachable up to this point, and makes stores into stack arrays visible to the stack scan. */
#define KEEP(p) __asm__ volatile("" : : "r"(p) : "memory")
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))
#define LOAD(p) __atomic_load_n(p, __ATOMIC_ACQUIRE)
#define PEEK(p) __atomic_load_n(p, __ATOMIC_RELAXED)
#define STORE(p, v) __atomic_store_n(p, v, __ATOMIC_RELEASE)

/* ------------------------------------------------------------------ operating system */

enum { STACK_SIZE = 64 << 20, GUARD = 1 << 20, FOREVER = -1 }; /* GUARD: no function has so many variables that a call jumps over it */

#ifdef _WIN32
typedef SRWLOCK Mutex;
typedef CONDITION_VARIABLE Cond;
#define MUTEX_INIT SRWLOCK_INIT
#define COND_INIT CONDITION_VARIABLE_INIT
#define mutex_init(m) InitializeSRWLock(m)
#define mutex_free(m) ((void)(m))
#define mutex_lock(m) AcquireSRWLockExclusive(m)
#define mutex_unlock(m) ReleaseSRWLockExclusive(m)
#define cond_init(c) InitializeConditionVariable(c)
#define cond_free(c) ((void)(c))
#define cond_signal(c) WakeConditionVariable(c)
#define cond_broadcast(c) WakeAllConditionVariable(c)
static bool cond_wait(Cond* c, Mutex* m, int ms) { return SleepConditionVariableSRW(c, m, ms < 0 ? INFINITE : (DWORD)ms, 0); }
#define THREAD_FN(name, arg) static DWORD WINAPI name(void* arg)
static bool thread_start(LPTHREAD_START_ROUTINE fn, void* arg) {
  HANDLE h = CreateThread(NULL, STACK_SIZE, fn, arg, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
  if (h) CloseHandle(h);
  return h != NULL;
}
#else
typedef pthread_mutex_t Mutex;
typedef pthread_cond_t Cond;
#define MUTEX_INIT PTHREAD_MUTEX_INITIALIZER
#define COND_INIT PTHREAD_COND_INITIALIZER
#define mutex_init(m) pthread_mutex_init(m, NULL)
#define mutex_free(m) pthread_mutex_destroy(m)
#define mutex_lock(m) pthread_mutex_lock(m)
#define mutex_unlock(m) pthread_mutex_unlock(m)
#define cond_init(c) pthread_cond_init(c, NULL)
#define cond_free(c) pthread_cond_destroy(c)
#define cond_signal(c) pthread_cond_signal(c)
#define cond_broadcast(c) pthread_cond_broadcast(c)
static bool cond_wait(Cond* c, Mutex* m, int ms) {
  if (ms < 0) return pthread_cond_wait(c, m) == 0;
  struct timespec t;
  clock_gettime(CLOCK_REALTIME, &t);
  t.tv_sec += ms / 1000;
  t.tv_nsec += ms % 1000 * 1000000L;
  if (t.tv_nsec >= 1000000000L) { t.tv_sec++; t.tv_nsec -= 1000000000L; }
  return pthread_cond_timedwait(c, m, &t) == 0;
}
#define THREAD_FN(name, arg) static void* name(void* arg)
static bool thread_start(void* (*fn)(void*), void* arg) {
  pthread_attr_t a;
  pthread_t t;
  pthread_attr_init(&a);
  pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
  pthread_attr_setstacksize(&a, STACK_SIZE);
  pthread_attr_setguardsize(&a, GUARD);
  int e = pthread_create(&t, &a, fn, arg);
  pthread_attr_destroy(&a);
  return e == 0;
}
#endif

static inline void cpu_relax(void) {
#if defined(__x86_64__)
  __builtin_ia32_pause();
#elif defined(__aarch64__)
  __asm__ volatile("yield");
#endif
}
/* A container may get only a part of the time of the processors that it sees: how many whole ones that would be, rounded up. INT64_MAX: no limit */
#if defined(__linux__)
static bool read_text(char* to, size_t n, const char* format, const char* a, const char* b) {
  char path[600];
  if ((size_t)snprintf(path, sizeof path, format, a, b) >= sizeof path) return false;
  FILE* f = fopen(path, "re");
  if (!f) return false;
  n = fread(to, 1, n - 1, f);
  fclose(f);
  to[n] = 0;
  return n > 0;
}
static CY_COLD i64 cpu_quota(void) {
  char groups[2000], text[80], more[80];
  f64 least = 1e9;
  if (!read_text(groups, sizeof groups, "%s%s", "/proc/self/", "cgroup")) return INT64_MAX;
  for (char *line = groups, *next; line && *line; line = next) { /* 0::/a/b or 4:cpu,cpuacct:/a/b; the limits of all groups around it count */
    if ((next = strchr(line, '\n'))) *next++ = 0;
    char *kinds = strchr(line, ':'), *path = kinds ? strchr(kinds + 1, ':') : NULL;
    if (!path) continue;
    *kinds++ = *path++ = 0;
    const bool two = !strcmp(line, "0"), one = !two && (strstr(kinds, "cpu,") || strstr(kinds, ",cpu") || !strcmp(kinds, "cpu"));
    while (two || one) {
      f64 time = 0, period = 0;
      if (two && read_text(text, sizeof text, "/sys/fs/cgroup%s/cpu.max%s", path, "") && sscanf(text, "%lf %lf", &time, &period) != 2) time = 0;
      if (one && read_text(text, sizeof text, "/sys/fs/cgroup/cpu%s/cpu.cfs_quota_us%s", path, "") && read_text(more, sizeof more, "/sys/fs/cgroup/cpu%s/cpu.cfs_period_us%s", path, "")) {
        time = strtod(text, NULL);
        period = strtod(more, NULL);
      }
      if (time > 0 && period > 0 && time / period < least) least = time / period;
      char* up = strrchr(path, '/');
      if (!up || !*path) break;
      *up = 0; /* "/a/b", "/a", "" */
    }
  }
  return least < 1e8 ? (i64)(least + 0.999) : INT64_MAX;
}
#elif defined(_WIN32)
static CY_COLD i64 cpu_quota(void) {
  JOBOBJECT_CPU_RATE_CONTROL_INFORMATION r = { 0 };
  if (!QueryInformationJobObject(NULL, JobObjectCpuRateControlInformation, &r, sizeof r, NULL)) return INT64_MAX;
  if (!(r.ControlFlags & JOB_OBJECT_CPU_RATE_CONTROL_ENABLE) || !(r.ControlFlags & JOB_OBJECT_CPU_RATE_CONTROL_HARD_CAP)) return INT64_MAX;
  return (cys_cpu_count(true) * (i64)r.CpuRate + 9999) / 10000; /* hundredths of a percent of all processors */
}
#else
static i64 cpu_quota(void) { return INT64_MAX; }
#endif
/* Threads that a parallel loop uses: one for each processor that this process may use, or fewer if the variable CYPRA_THREADS of the
   environment says so. It is read once, by the first loop. */
static CY_COLD i64 loop_threads(void) {
  i64 n = MIN(cys_cpu_count(false), cpu_quota());
  if (n < 1) n = 1;
  char text[24] = "";
#ifdef _WIN32
  GetEnvironmentVariableA("CYPRA_THREADS", text, sizeof text); /* getenv does not see what os.environ changes */
#else
  const char* set = cy_getenv("CYPRA_THREADS");
  if (set) snprintf(text, sizeof text, "%s", set);
#endif
  if (!*text) return n;
  char* end;
  const long long most = strtoll(text, &end, 10);
  if (*end || most < 1) {
    fprintf(stderr, "cypra: CYPRA_THREADS is '%s' instead of a number from 1 on: ignored\n", text);
    return n;
  }
  return MIN(n, most);
}
/* Waits for a sign, which may come too early. The main thread also looks for signals: false when it has one to answer, without the lock. */
enum { LOOK_MS = 50 };
static bool cond_look(Cond* c, Mutex* m) {
  cond_wait(c, m, cy_on_main() ? LOOK_MS : FOREVER);
  if (!SIGNALLED()) return true;
  mutex_unlock(m);
  return false;
}
/* Lets another thread run that waits for this processor */
static inline void give_way(void) {
#ifdef _WIN32
  SwitchToThread();
#else
  sched_yield();
#endif
}
i64 cy_cpu_count(void) {
  static i64 cached;
  i64 n = PEEK(&cached);
  if (!n) __atomic_store_n(&cached, n = loop_threads(), __ATOMIC_RELAXED);
  return n;
}
/* Waits a moment for *word to differ from `old` before the caller goes to sleep, which costs far more than a hand-over
   between two running threads. */
static void spin_while(const u32* word, u32 old) {
  static i64 cpus; /* 1, or 2 for several */
  i64 n = PEEK(&cpus);
  if (!n) __atomic_store_n(&cpus, n = cys_cpu_count(false) > 1 ? 2 : 1, __ATOMIC_RELAXED);
  if (n == 1) return;
  for (int i = 0; i < 200 && PEEK(word) == old; i++) cpu_relax();
}
static CY_COLD CY_NORET void fail_memory(void) { cy_raise(CY_E_MEMORY, NULL, "out of memory"); }

/* ------------------------------------------------------------------ parcels */

/* One object. `h` and what follows are a byte copy of it in which every reference to another object of the parcel is
   replaced by REF(number of that object, offset 0 or 8). Pointers to static objects stay as they are. The bytes of a long text are an
   object of their own there; a text that refers to one is marked with CY_S_ROOM, which means nothing else in a parcel. */
typedef struct Cell {
  size_t alloc;  /* bytes to allocate, header included. 0: a text, which never grows, so `copied` says it */
  size_t copied; /* bytes present here, header included; the rest is zero */
  CyObj h;
} Cell;
typedef struct Chunk { struct Chunk* next; size_t used, cap; } Chunk; /* cells follow; they never move */
struct CyParcel {
  const CyObj* fixed; /* the root when it is a static object; then there are no cells */
  u32 count, clones;  /* objects; those that own something and need finalizing */
  Chunk first;
};
#define REF(number, offset) ((u64)(number) << 4 | (offset) | 1)
#define CELL_SIZE(copied) (((copied) + offsetof(Cell, h) + 7) & ~(size_t)7)
#define FIRST_CELL(chunk) ((char*)((chunk) + 1))
#define FOR_CELLS(p, c) \
  for (Chunk* k_ = (Chunk*)(uintptr_t)&(p)->first; k_; k_ = k_->next) \
    for (Cell* c = (Cell*)(void*)FIRST_CELL(k_); (char*)c < FIRST_CELL(k_) + k_->used; c = (Cell*)(void*)((char*)c + CELL_SIZE(c->copied)))

typedef struct Entry { uintptr_t key; u64 number; i64 size; } Entry; /* size: bytes of a text, whose key is their address */
typedef struct Packer {
  CyParcel* p;
  Chunk* last;
  Entry* map;      /* open addressing, keyed by address: no text starts where an object does */
  size_t mask;
  uintptr_t image, image_size;
  CyHeap *heap, *shared; /* of this thread; of the caller of the parallel loop that is running here, or NULL */
  CyOwnCopy own;   /* for cy_deep_copy, or NULL */
  CyObj* kept;     /* what own() has returned, for the collector: an object with a pointer to a list of cells {object, next cell} */
  Entry small[64];
} Packer;
#define OWN (-1) /* size of an Entry whose number is the address of an object that own() has returned */

/* loop_heap(): the heap of the caller of the parallel loop whose chunks this thread is running, or NULL. gcc for Windows may
   emulate __thread with a slow library call, so a plain TLS slot is used there. It is allocated by the first loop. */
#ifdef _WIN32
static DWORD loop_slot = TLS_OUT_OF_INDEXES;
static CyHeap* loop_heap(void) {
  DWORD slot = PEEK(&loop_slot);
  return slot == TLS_OUT_OF_INDEXES ? NULL : TlsGetValue(slot);
}
static bool set_loop_heap(CyHeap* h) {
  if (loop_slot == TLS_OUT_OF_INDEXES) __atomic_store_n(&loop_slot, TlsAlloc(), __ATOMIC_RELAXED);
  return TlsSetValue(loop_slot, h);
}
#else
static __thread CyHeap* loop_heap_;
static CyHeap* loop_heap(void) { return loop_heap_; }
static bool set_loop_heap(CyHeap* h) { loop_heap_ = h; return true; }
#endif

static void find_image(Packer* k) {
#ifdef _WIN32
  extern const char __ImageBase[];
  const IMAGE_DOS_HEADER* dos = (const IMAGE_DOS_HEADER*)(const void*)__ImageBase;
  const IMAGE_NT_HEADERS* nt = (const IMAGE_NT_HEADERS*)(const void*)(__ImageBase + dos->e_lfanew);
  k->image = (uintptr_t)__ImageBase;
  k->image_size = nt->OptionalHeader.SizeOfImage;
#elif !defined(__APPLE__)
  extern const char __executable_start[], _end[];
  k->image = (uintptr_t)__executable_start;
  k->image_size = (uintptr_t)_end - k->image;
#endif
}
static inline bool is_static(const Packer* k, const void* p) {
#ifdef __APPLE__
  Dl_info info;
  return dladdr(p, &info) != 0;
#else
  return (uintptr_t)p - k->image < k->image_size;
#endif
}

/* Tasks and channels inside a parcel may own further parcels, and so on. Those are put on a list (linked through `fixed`)
   and freed one after the other: the chain may be longer than the stack is deep. */
typedef struct TaskImpl TaskImpl;
typedef struct ChanImpl ChanImpl;
static void task_release(TaskImpl* t, CyParcel** later);
static void chan_release(ChanImpl* c, CyParcel** later);
static void put_off(CyParcel** later, CyParcel* p) {
  if (!p) return;
  p->fixed = (const CyObj*)(const void*)*later;
  *later = p;
}
static void parcels_free(CyParcel* later) {
  for (CyParcel* p; (p = later);) {
    later = (CyParcel*)(uintptr_t)p->fixed;
    if (p->clones) FOR_CELLS(p, c) {
      if (c->h.tid == CY_T_TASK) task_release(((CyTask*)(void*)&c->h)->impl, &later);
      else if (c->h.tid == CY_T_CHAN) chan_release(((CyChan*)(void*)&c->h)->impl, &later);
      else if (c->h.tid == CY_T_OWNER) cy_owner_gone(&c->h);
    }
    for (Chunk *k = p->first.next, *next; k; k = next) { next = k->next; free(k); }
    free(p);
  }
}
static void parcel_free(CyParcel* p) {
  if (!p) return;
  p->fixed = NULL; /* the end of the list */
  parcels_free(p);
}
static CY_COLD void pack_abort(Packer* k) {
  if (k->map != k->small) free(k->map);
  parcel_free(k->p);
  k->map = k->small;
  k->p = NULL;
}

/* cy_usable_size knows the heap of the calling thread only and answers with the type's size for other objects. */
static size_t usable_size(const CyObj* o, CyHeap* shared) {
  size_t n = cy_usable_size(o);
  if (CY_UNLIKELY(shared != NULL) && n == cy_types[o->tid].size) {
    CyHeap* mine = cy_th.heap;
    cy_th.heap = shared;
    n = cy_usable_size(o);
    cy_th.heap = mine;
  }
  return n;
}

/* Neighbours in memory stay neighbours in the table: objects are mostly visited in the order they were allocated in. */
static inline size_t hash_address(uintptr_t a) { return (size_t)((a >> 8) * 0x9E3779B97F4A7C15ull >> 24) * 16 + (a >> 4 & 15); }

static Entry* map_find(const Packer* k, uintptr_t key) {
  size_t i = hash_address(key) & k->mask;
  while (k->map[i].key && k->map[i].key != key) i = (i + 1) & k->mask;
  return &k->map[i];
}
static bool map_grow(Packer* k) {
  Entry* old = k->map;
  size_t n = k->mask + 1;
  Entry* map = calloc(n * 4, sizeof(Entry));
  if (!map) return false;
  k->map = map;
  k->mask = n * 4 - 1;
  for (size_t i = 0; i < n; i++) if (old[i].key) *map_find(k, old[i].key) = old[i];
  if (old != k->small) free(old);
  return true;
}
static Cell* new_cell(Packer* k, size_t copied) {
  size_t need = CELL_SIZE(copied);
  Chunk* c = k->last;
  if (need > c->cap - c->used) {
    size_t cap = MIN(c->cap * 4, (size_t)1 << 20);
    if (cap < need) cap = need;
    Chunk* fresh = malloc(sizeof(Chunk) + cap);
    if (!fresh) { pack_abort(k); fail_memory(); }
    *fresh = (Chunk){ NULL, 0, cap };
    c->next = k->last = fresh;
    c = fresh;
  }
  Cell* cell = (Cell*)(void*)(FIRST_CELL(c) + c->used);
  c->used += need;
  return cell;
}
typedef struct Extent { size_t alloc, copied; } Extent;

static Extent measure(const Packer* k, const CyObj* o) {
  const CyType* t = &cy_types[o->tid];
  if (t->kind == CY_RECORD) return (Extent){ t->size, t->size };
  size_t n = usable_size(o, k->shared), used = n & ~(size_t)7;
  const char* p = (const char*)o;
  for (u64 w; used > sizeof(CyObj); used -= 8) { /* spare capacity is zero and not worth moving */
    memcpy(&w, p + used - 8, 8);
    if (w) break;
  }
  if (t->kind == CY_ARRAY) used = MIN(n, sizeof(CyObj) + (used - sizeof(CyObj) + t->size - 1) / t->size * t->size);
  return (Extent){ n, used };
}
static u64 add_object(Packer* k, const CyObj* o, Extent x) {
  Cell* c = new_cell(k, x.copied);
  const CyType* t = &cy_types[o->tid];
  c->alloc = x.alloc;
  c->copied = x.copied;
  c->h = *o; /* flags hold the identity hash of class instances (cy_hash_id) */
  memcpy(&c->h + 1, o + 1, x.copied - sizeof(CyObj));
  if (t->clone) { t->clone(&c->h, o); k->p->clones++; }
  return k->p->count++;
}
static CY_COLD CY_NORET void refuse(Packer* k, const CyType* t) {
  pack_abort(k);
  cy_raise(CY_E_VALUE, NULL, "a %s cannot be sent to another thread", t->name);
}
static inline void map_check(Packer* k) {
  if ((size_t)k->p->count * 2 > k->mask && !map_grow(k)) { pack_abort(k); fail_memory(); }
}
/* Texts that begin at one place, such as the stages of a growing one, share the copy when the first is long enough. */
static void pack_text(Packer* k, char* field) {
  CyS s;
  memcpy(&s, field, sizeof s);
  if (!cy_s_has(s) || cy_s_short(s) || is_static(k, CY_S_PTR(s))) return;
  const i64 n = cy_s_size(s);
  Entry* e = map_find(k, s.a);
  if (e->size < n) {
    Cell* c = new_cell(k, sizeof(CyObj) + (size_t)n);
    c->alloc = 0;
    c->copied = sizeof(CyObj) + (size_t)n;
    c->h = (CyObj){ CY_T_BYTES, 0 };
    memcpy(&c->h + 1, CY_S_PTR(s), (size_t)n);
    *e = (Entry){ s.a, k->p->count++, n };
  }
  s.a = REF(e->number, 8);
  s.b |= CY_S_ROOM;
  memcpy(field, &s, sizeof s);
  map_check(k);
}
/* `field` is the first of three words in the header of a list whose elements lie behind a header in one object, at a: see L_(whole_)(). They get an object of
   their own in the parcel. */
static CY_COLD void pack_whole(Packer* k, char* field, uintptr_t a) {
  CyListU8 l;
  memcpy(&l.data, field, sizeof l - offsetof(CyListU8, data));
  Entry* e = map_find(k, a);
  if (!e->key) {
    const u32 tid = ((const CyObj*)a - 1)->tid;
    const size_t size = cy_types[tid].size, bytes = (size_t)CY_LEN(&l) * size;
    Cell* c = new_cell(k, sizeof(CyObj) + bytes);
    c->alloc = sizeof(CyObj) + (size_t)CY_CAP(&l) * size;
    c->copied = sizeof(CyObj) + bytes;
    c->h = (CyObj){ tid, 0 };
    memcpy(&c->h + 1, (const void*)a, bytes);
    *e = (Entry){ a, k->p->count++, 0 };
    map_check(k);
    e = map_find(k, a);
  }
  const u64 ref = REF(e->number, 8);
  memcpy(field, &ref, sizeof ref);
}
static void pack_field(Packer* k, char* field) {
  uintptr_t a;
  memcpy(&a, field, sizeof a);
  if (!a || is_static(k, (const void*)a)) return;
  /* The only pointers to the inside of an object lead to the payload of a buffer, or to the elements of a list that is one object with them. */
  uintptr_t key = (uintptr_t)cy_object_at(k->heap, (const void*)a);
  if (!key && !(key = (uintptr_t)cy_object_at(k->shared, (const void*)a))) key = a;
  uintptr_t offset = a - key;
  if (offset == CY_WHOLE_AT && ((const CyObj*)a - 1)->flags & CY_FIRST) { pack_whole(k, field, a); return; }
  Entry* e = map_find(k, key);
  if (CY_UNLIKELY(k->own != NULL) && !e->key) {
    CyObj* r = k->own((CyObj*)key); /* runs code of the program */
    if ((uintptr_t)r == key) { memcpy(field, &key, sizeof key); return; } /* the object itself; Python asks it again at the next place, too */
    if (r) {
      CyObj *cell = cy_alloc(sizeof(CyObj) + 2 * sizeof(CyObj*), CY_T_PTRS), **first = (CyObj**)(void*)(k->kept + 1);
      ((CyObj**)(void*)(cell + 1))[0] = r;
      ((CyObj**)(void*)(cell + 1))[1] = *first;
      *first = cell;
      *e = (Entry){ key, (u64)(uintptr_t)r, OWN };
      map_check(k);
      e = map_find(k, key);
    }
  }
  u64 number = e->number;
  if (CY_UNLIKELY(e->size == OWN) && e->key) { memcpy(field, &number, sizeof number); return; } /* as it is, like the address of a static object */
  if (!e->key) {
    const CyObj* o = (const CyObj*)key;
    const CyType* t = &cy_types[o->tid];
    if (CY_UNLIKELY(t->finalize && !t->clone)) refuse(k, t);
    number = add_object(k, o, measure(k, o));
    *e = (Entry){ key, number, 0 };
    map_check(k);
  }
  u64 ref = REF(number, offset);
  memcpy(field, &ref, sizeof ref);
}
/* Runs ACTION with f = the address of every field with a reference; `text` tells whether it is a text. */
#define FOR_FIELDS(o, bytes, t, f, text, ACTION) do { \
    const bool array_ = (t)->kind == CY_ARRAY; \
    char *e_ = (o) + (array_ ? sizeof(CyObj) : 0), *end_ = array_ ? (o) + (bytes) : e_ + (t)->size; \
    for (; e_ + (t)->size <= end_; e_ += (t)->size) \
      for (u32 i_ = 0; i_ < (t)->nptrs; i_++) { const bool text = (t)->ptrs[i_] & 1; char* f = e_ + ((t)->ptrs[i_] & ~1u); ACTION; } \
  } while (0)

static CyParcel* pack(Packer* k, const CyObj* root) {
  const CyType* t = &cy_types[root->tid];
  k->map = k->small;
  k->mask = sizeof k->small / sizeof(Entry) - 1;
  k->p = NULL;
  k->heap = cy_th.heap;
  k->shared = loop_heap();
  find_image(k);
  if (is_static(k, root)) {
    if (!(k->p = malloc(sizeof(CyParcel)))) fail_memory();
    *k->p = (CyParcel){ .fixed = root };
    return k->p;
  }
  if (t->finalize && !t->clone) refuse(k, t);
  Extent x = measure(k, root);
  bool leaf = !t->nptrs;
  size_t cap = CELL_SIZE(x.copied) + (leaf ? 0 : 400);
  if (!(k->p = malloc(sizeof(CyParcel) + cap))) fail_memory();
  *k->p = (CyParcel){ .first = { NULL, 0, cap } };
  k->last = &k->p->first;
  add_object(k, root, x);
  if (leaf) return k->p;
  memset(k->small, 0, sizeof k->small);
  *map_find(k, (uintptr_t)root) = (Entry){ (uintptr_t)root, 0, 0 };
  /* The parcel is its own work list: every cell is visited once, in the order in which they are added. */
  FOR_CELLS(k->p, c) {
    t = &cy_types[c->h.tid];
    if (t->nptrs) FOR_FIELDS((char*)&c->h, c->copied, t, f, text, if (text) pack_text(k, f); else pack_field(k, f));
  }
  if (k->map != k->small) free(k->map);
  return k->p;
}
CyParcel* cy_pack(const CyObj* root) {
  if (!root) return NULL;
  Packer k;
  k.own = NULL;
  return pack(&k, root);
}

/* A buffer whose usable size is at least n. gc.c pads the slots of larger size classes by 64 bytes. Asking for a padded size
   would lead to the next class, and a list that travels back and forth would grow with every trip. */
static void* alloc_buffer(size_t n, u32 tid) {
  if (n > 2048 && n <= 32768) {
    void* o = cy_alloc(n - 64, tid);
    if (cy_usable_size(o) >= n) return o;
  }
  return cy_alloc(n, tid);
}
/* What the objects of a graph looked like when it was made, so that a later look tells whether somebody has changed it. Texts are left out: they never change. The others
   stand in the order of the parcel, where each comes after one that refers to it. */
typedef struct Seen { const char* object; size_t bytes; } Seen;
typedef struct Look { u32 count; char* bytes; Seen seen[]; } Look; /* bytes: of all of them, one after the other */

static Look* look_new(const CyParcel* p) {
  size_t bytes = 0;
  FOR_CELLS(p, c) bytes += c->alloc;
  Look* l = calloc(1, sizeof(Look) + p->count * sizeof(Seen) + bytes);
  if (l) l->bytes = (char*)&l->seen[p->count];
  return l;
}
/* Is everything that can be reached from `root` still as it was? Whatever has changed, the change is in the bytes of one of these objects. All that stand before an object
   are the same when its turn comes, so one of them still refers to it: it is alive, and the same object as then. */
static bool look_same(const Look* l, const CyObj* root) {
  if (!l || !l->count || l->seen[0].object != (const char*)root) return false;
  const char* was = l->bytes;
  for (u32 i = 0; i < l->count; i++) {
    if (memcmp(l->seen[i].object, was, l->seen[i].bytes)) return false;
    was += l->seen[i].bytes;
  }
  return true;
}
/* Copies the graph into the current heap; the parcel stays as it is, so several threads may do this at once. look: NULL, or it is told what the copy
   looks like, all but the root: that is the box of a message. With it the parcel stays for as long as the thread does, too, and then long texts are not copied: nobody
   can change a text, so all threads read the one in the parcel. */
#define SHARED 4096
static inline bool cell_shared(const Cell* c) { return !c->alloc && c->copied >= SHARED; }
static CyObj* parcel_copy_seen(const CyParcel* p, Look* look) {
  if (!p->count) return (CyObj*)(uintptr_t)p->fixed;
  /* First everything is allocated, reachable through `made`; then it is filled, without any chance of a collection. */
  char* few[32];
  char** made = few;
  if (p->count > 32) made = (char**)((char*)cy_alloc(8 + (size_t)p->count * sizeof(char*), CY_T_PTRS) + 8);
  u32 n = 0;
  FOR_CELLS(p, c) {
    const CyType* t = &cy_types[c->h.tid];
    if (look && cell_shared(c)) { made[n++] = (char*)(uintptr_t)&c->h + 1; continue; } /* + 1: not in the heap */
    made[n++] = !c->alloc ? alloc_buffer(c->copied, CY_T_BYTES)
                : t->finalize ? cy_alloc_final(c->alloc, c->h.tid)
                : t->kind == CY_RECORD ? cy_alloc(c->alloc, c->h.tid) : alloc_buffer(c->alloc, c->h.tid);
    KEEP(made);
  }
  n = 0;
  char* now = look ? look->bytes : NULL;
  FOR_CELLS(p, c) {
    const CyType* t = &cy_types[c->h.tid];
    char* o = made[n++];
    if ((uintptr_t)o & 1) continue;
    memcpy(o + sizeof(CyObj), (const char*)(&c->h + 1), c->copied - sizeof(CyObj));
    ((CyObj*)(void*)o)->flags = c->h.flags;
    if (t->nptrs) FOR_FIELDS(o, c->copied, t, f, text, {
      CyS s = CY_S_NONE;
      memcpy(&s, f, text ? sizeof s : sizeof s.a);
      if (text ? !cy_s_short(s) && s.b & CY_S_ROOM : s.a & 1) {
        if (look && text) look->seen[s.a >> 4].bytes = 1; /* a text; its turn comes later */
        const uintptr_t to = (uintptr_t)made[s.a >> 4];
        s.a = (u64)((to & ~(uintptr_t)1) + (s.a & 8));
        s.b &= to & 1 ? ~(CY_S_ROOM | CY_S_WHOLE) : ~CY_S_ROOM; /* the header of a shared one is not the place for its hash */
        memcpy(f, &s, text ? sizeof s : sizeof s.a);
      }
    });
    if (t->clone) t->clone(o, &c->h);
    if (look && n > 1 && !look->seen[n - 1].bytes) {
      memcpy(now, o, c->alloc); /* with the spare room: an element there may be written without a change of the length */
      now += c->alloc;
      look->seen[look->count++] = (Seen){ o, c->alloc };
    }
  }
  return (CyObj*)(void*)made[0];
}
static CyObj* parcel_copy(const CyParcel* p) { return parcel_copy_seen(p, NULL); }
CyObj* cy_unpack(CyParcel* p) {
  if (p && p->clones) cy_count_owned(); /* tasks and channels do not count, but they are looked at no more often than that */
  if (!p) return NULL;
  CyHandler h;
  if (!CY_TRY(h)) { /* no memory for the copy */
    parcel_free(p);
    cy_throw(h.exc, NULL);
  }
  CyObj* o = parcel_copy(p);
  CY_POP(h);
  parcel_free(p);
  return o;
}
/* copy.deepcopy() in a program with a class that has a __deepcopy__: where own(o) is an object, that one takes the place of `o`, and what lies behind `o` is not looked at. */
CyObj* cy_deep_copy(CyObj* root, CyOwnCopy own) {
  CyObj* kept = cy_alloc(sizeof(CyObj) + sizeof(CyObj*), CY_T_PTRS);
  Packer* k = malloc(sizeof *k); /* not on the stack: an exception of own() comes back here */
  if (!k) fail_memory();
  k->own = own;
  k->kept = kept;
  k->map = k->small;
  k->p = NULL;
  CyHandler h;
  if (!CY_TRY(h)) {
    pack_abort(k);
    free(k);
    cy_throw(h.exc, NULL);
  }
  CyParcel* p = pack(k, root);
  CY_POP(h);
  free(k);
  CyObj* r = cy_unpack(p);
  KEEP(kept);
  KEEP(root);
  return r;
}
/* Never raises. NULL when neither the exception nor the reason why it cannot be copied fits into a parcel. */
static CY_COLD CyParcel* pack_exc(CyExc* exc) {
  CyExc* volatile e = exc;
  for (int i = 0; i < 2; i++) {
    CyHandler h;
    if (CY_TRY(h)) { /* the exception stays as it is: it may be an object of the caller of a parallel loop */
      CyParcel* p = cy_pack(&e->h);
      CY_POP(h);
      return p;
    }
    e = h.exc;
  }
  return NULL;
}
static CY_COLD CY_NORET void fail_lost(const CyLoc* loc) {
  cy_raise(CY_E_RUNTIME, loc, "a thread failed with an exception that cannot be copied");
}

/* ------------------------------------------------------------------ tasks */

struct TaskImpl {
  u32 refs;                      /* Task objects, parcels that contain one, and the running thread */
  u32 done;
  bool failed;
  CyTaskFn fn;
  CyParcel *args, *result, *error;
  Mutex lock;
  Cond finished;
  char* report;                  /* description of an exception that no join has seen yet */
  TaskImpl *prev, *next;         /* list of tasks with a report */
};

/* A thread that ran a task stays for a while to take the next one: starting it costs less than creating a thread and a heap. */
typedef struct Worker { struct Worker* next; TaskImpl* job; Cond wake; } Worker;
enum { MAX_IDLE = 256, IDLE_MS = 2000 };
static struct { Mutex lock; Worker* idle; int count; TaskImpl* failed; bool at_exit; } crew = { .lock = MUTEX_INIT };

/* Removes the report of a failed task, and shows it when the task can no longer be joined. */
static CY_COLD void settle(TaskImpl* t, bool show) {
  mutex_lock(&crew.lock);
  char* report = t->report;
  if (report) {
    if (t->prev) t->prev->next = t->next; else crew.failed = t->next;
    if (t->next) t->next->prev = t->prev;
    t->report = NULL;
  }
  mutex_unlock(&crew.lock);
  if (report && show) fprintf(stderr, "Exception in a task that was never joined: %s\n", report);
  free(report);
}
static CY_COLD void show_reports(void) {
  mutex_lock(&crew.lock);
  for (TaskImpl* t = crew.failed; t; t = t->next) fprintf(stderr, "Exception in a task that was never joined: %s\n", t->report);
  mutex_unlock(&crew.lock);
}
static void task_release(TaskImpl* t, CyParcel** later) {
  if (!t || __atomic_sub_fetch(&t->refs, 1, __ATOMIC_ACQ_REL)) return;
  if (t->report) settle(t, true);
  put_off(later, t->args);
  put_off(later, t->result);
  put_off(later, t->error);
  mutex_free(&t->lock);
  cond_free(&t->finished);
  free(t);
}
static CY_COLD void task_failed(TaskImpl* t, CyExc* e) {
  t->failed = true;
  t->error = pack_exc(e);
  CyHandler h;
  char* report = NULL;
  if (CY_TRY(h)) {
    CySB sb;
    cy_sb_init(&sb);
    cy_describe_exc(e, &sb);
    if ((report = malloc((size_t)sb.len + 1))) { memcpy(report, sb.p, (size_t)sb.len); report[sb.len] = 0; }
    CY_POP(h);
  } else return;
  if (!report) return;
  mutex_lock(&crew.lock);
  t->report = report;
  t->next = crew.failed;
  if (t->next) t->next->prev = t;
  crew.failed = t;
  bool first = !crew.at_exit;
  crew.at_exit = true;
  mutex_unlock(&crew.lock);
  if (first) atexit(show_reports);
}
static __attribute__((noinline)) void task_run(TaskImpl* t) {
  CyHandler h;
  if (CY_TRY(h)) {
    CyParcel* args = t->args;
    t->args = NULL;
    t->result = cy_pack(t->fn(cy_unpack(args)));
    CY_POP(h);
  } else if (cy_exc_tid[CY_E_EXIT] && cy_isinstance(h.exc, cy_exc_tid[CY_E_EXIT])) cy_uncaught(h.exc); /* exit() ends the program, wherever it is called */
  else task_failed(t, h.exc);
  /* Before the task counts as finished: whoever joins it may rely on the files it left open being closed. */
  cy_heap_reset();
  mutex_lock(&t->lock);
  STORE(&t->done, 1);
  cond_broadcast(&t->finished);
  mutex_unlock(&t->lock);
  CyParcel* later = NULL;
  task_release(t, &later);
  parcels_free(later);
}
THREAD_FN(task_thread, arg) {
  Worker self = { .job = arg };
  cond_init(&self.wake);
  cy_thread_init(__builtin_frame_address(0));
  while (self.job) {
    task_run(self.job);
    self.job = NULL;
    mutex_lock(&crew.lock);
    if (crew.count < MAX_IDLE) {
      self.next = crew.idle;
      crew.idle = &self;
      crew.count++;
      while (!self.job && cond_wait(&self.wake, &crew.lock, IDLE_MS)) { }
      if (!self.job) { /* nobody needed this thread */
        Worker** w = &crew.idle;
        while (*w != &self) w = &(*w)->next;
        *w = self.next;
        crew.count--;
      }
    }
    mutex_unlock(&crew.lock);
  }
  cond_free(&self.wake);
  cy_thread_destroy();
  return 0;
}
static bool task_start(TaskImpl* t) {
  mutex_lock(&crew.lock);
  Worker* w = crew.idle;
  if (w) {
    crew.idle = w->next;
    crew.count--;
    w->job = t;
    cond_signal(&w->wake); /* under the lock: `w` lives on the stack of its thread, which may end as soon as it can run */
  }
  mutex_unlock(&crew.lock);
  return w || thread_start(task_thread, t);
}
CyTask* cy_spawn(CyTaskFn fn, CyObj* args) {
  CyTask* task = cy_alloc_final(sizeof(CyTask), CY_T_TASK);
  TaskImpl* t = calloc(1, sizeof(TaskImpl));
  if (!t) fail_memory();
  t->refs = 1;
  t->fn = fn;
  mutex_init(&t->lock);
  cond_init(&t->finished);
  task->impl = t;
  t->args = cy_pack(args);
  t->refs = 2;
  if (!task_start(t)) {
    t->refs = 1;
    cy_raise(CY_E_RUNTIME, NULL, "cannot start another thread");
  }
  return task;
}
CyObj* cy_task_join(CyTask* task, const CyLoc* loc) {
  TaskImpl* t = task->impl;
  if (!LOAD(&t->done)) {
    spin_while(&t->done, 0);
    mutex_lock(&t->lock);
    while (!t->done) if (!cond_look(&t->finished, &t->lock)) {
      cy_signal_answer();
      mutex_lock(&t->lock);
    }
    mutex_unlock(&t->lock);
  }
  if (CY_UNLIKELY(t->failed)) {
    settle(t, false);
    if (!t->error) fail_lost(loc);
  }
  const CyParcel* p = t->failed ? t->error : t->result;
  CyObj* r = p ? parcel_copy(p) : NULL;
  bool failed = t->failed;
  KEEP(task); /* its finalizer would free the parcel during the copy */
  if (CY_UNLIKELY(failed)) cy_throw((CyExc*)(void*)r, NULL);
  return r;
}
bool cy_task_done(CyTask* task) { return LOAD(&((TaskImpl*)task->impl)->done); }
void cy_task_finalize(void* task) {
  CyParcel* later = NULL;
  task_release(((CyTask*)task)->impl, &later);
  parcels_free(later);
}
void cy_task_clone(void* copy, const void* src) {
  TaskImpl* t = ((const CyTask*)src)->impl;
  ((CyTask*)copy)->impl = t;
  if (t) __atomic_add_fetch(&t->refs, 1, __ATOMIC_RELAXED);
}

/* ------------------------------------------------------------------ channels */

/* A message. Small objects without references, also short texts, travel in the ring itself, everything else as a parcel. */
typedef struct Item {
  CyObj h;
  u32 size;                      /* bytes behind the header; 0: a parcel */
  union { CyParcel* parcel; char data[48]; };
} Item;
_Static_assert(sizeof(Item) == 64, "a message is one cache line");

struct ChanImpl {
  Mutex lock;
  Cond readable, writable;
  i64 capacity, size, head;      /* the ring grows up to the capacity on demand */
  Item* ring;
  u32 count, closed;             /* changed under the lock, also read without it while spinning */
  u32 readers, writers;          /* threads asleep */
  u32 refs;
};

/* Capacity 0 behaves like 1: a sender does not wait until its message has been received. */
CyChan* cy_chan_new(i64 capacity, const CyLoc* loc) {
  if (capacity < 0 || capacity > INT32_MAX) cy_raise(CY_E_VALUE, loc, "channel capacity must be between 0 and 2147483647");
  CyChan* chan = cy_alloc_final(sizeof(CyChan), CY_T_CHAN);
  ChanImpl* c = calloc(1, sizeof(ChanImpl));
  if (!c) fail_memory();
  mutex_init(&c->lock);
  cond_init(&c->readable);
  cond_init(&c->writable);
  c->capacity = capacity ? capacity : 1;
  c->refs = 1;
  chan->impl = c;
  return chan;
}
static bool ring_grow(ChanImpl* c) {
  i64 size = MIN(c->size ? c->size * 2 : 16, c->capacity);
  Item* ring = malloc((size_t)size * sizeof(Item));
  if (!ring) return false;
  for (i64 i = 0; i < c->count; i++) ring[i] = c->ring[(c->head + i) % c->size];
  free(c->ring);
  c->ring = ring;
  c->size = size;
  c->head = 0;
  return true;
}
/* Bytes behind the header of a small object that is complete in itself, else 0 */
static u32 item_size(const CyObj* box, const CyType* t) {
  if (t->finalize) return 0;
  size_t n;
  if (t->kind == CY_LEAF) return (n = usable_size(box, loop_heap()) - sizeof(CyObj)) <= sizeof ((Item*)0)->data ? (u32)n : 0;
  if (t->kind != CY_RECORD || (n = t->size - sizeof(CyObj)) > sizeof ((Item*)0)->data) return 0;
  for (u32 i = 0; i < t->nptrs; i++) {
    CyS s;
    if (!(t->ptrs[i] & 1)) return 0;
    memcpy(&s, (const char*)box + t->ptrs[i] - 1, sizeof s);
    if (cy_s_has(s) && !cy_s_short(s)) return 0;
  }
  return (u32)n;
}
void cy_chan_send(CyChan* chan, CyObj* box, const CyLoc* loc) {
  ChanImpl* c = chan->impl;
  const CyType* t = &cy_types[box->tid];
  Item item;
  item.h = *box;
  item.size = item_size(box, t);
  if (item.size) memcpy(item.data, box + 1, item.size);
  else item.parcel = cy_pack(box);

  if (PEEK(&c->count) == c->capacity) spin_while(&c->count, (u32)c->capacity);
  mutex_lock(&c->lock);
  while (!c->closed && c->count == c->capacity) {
    c->writers++;
    const bool on = cond_look(&c->writable, &c->lock);
    if (!on) {
      CyHandler h;
      const bool ok = CY_TRY(h);
      if (ok) { cy_signal_answer(); CY_POP(h); }
      mutex_lock(&c->lock);
      if (!ok) {
        c->writers--;
        mutex_unlock(&c->lock);
        if (!item.size) parcel_free(item.parcel);
        cy_throw(h.exc, NULL);
      }
    }
    c->writers--;
  }
  bool closed = c->closed, full = !closed && c->count == c->size && !ring_grow(c);
  if (CY_UNLIKELY(closed || full)) {
    mutex_unlock(&c->lock);
    if (!item.size) parcel_free(item.parcel);
    if (full) fail_memory();
    cy_raise(CY_E_RUNTIME, loc, "send on a closed channel");
  }
  i64 at = c->head + c->count;
  c->ring[at >= c->size ? at - c->size : at] = item;
  __atomic_store_n(&c->count, c->count + 1, __ATOMIC_RELAXED);
  bool wake = c->readers;
  mutex_unlock(&c->lock);
  if (wake) cond_signal(&c->readable);
  KEEP(chan);
}
static const CyParcel* chan_first(CyChan* chan) {
  ChanImpl* c = chan->impl;
  mutex_lock(&c->lock);
  const CyParcel* p = c->count && !c->ring[c->head].size ? c->ring[c->head].parcel : NULL;
  mutex_unlock(&c->lock);
  return p;
}
/* An object of a class travels through a channel in a box: a record with one field, the reference to it. */
static CyObj* unbox(const CyObj* box) {
  CyObj* o = NULL;
  if (box) memcpy(&o, box + 1, sizeof o);
  return o;
}
/* For std/http.cyp: a copy of the object that is the first message of the channel, which stays there. Nobody may take it out meanwhile. hand: of the thread, from cys_crowd_begin(); it
   remembers what the copy looks like. The caller keeps the copy until the next call. */
static Look** look_of(i64 hand);
CyObj* cys_chan_look(CyChan* chan, i64 hand) {
  const CyParcel* p = chan_first(chan);
  Look** const mine = look_of(hand);
  if (mine) {
    free(*mine);
    *mine = p && p->count ? look_new(p) : NULL; /* without memory for it the long way remains */
  }
  CyObj* o = p ? unbox(parcel_copy_seen(p, mine ? *mine : NULL)) : NULL;
  KEEP(chan);
  return o;
}
/* Open sockets and child processes that objects of the parcel hold */
static u32 owners_in(const CyParcel* p) {
  u32 n = 0;
  if (p->clones) FOR_CELLS(p, c) n += c->h.tid == CY_T_OWNER && cys_is_open(((const CyOwner*)(const void*)&c->h)->handle);
  return n;
}
/* Do two cells hold the same? y is spoilt by it. An object may point into itself, to a short list that lies in it for instance; only its type knows where. So the
   bytes of x move to the place of y as in every copy, and are compared there with what y was. */
static bool cell_same(const Cell* x, Cell* y) {
  if (x->copied != y->copied || x->h.tid != y->h.tid) return false;
  if (!memcmp(&x->h, &y->h, x->copied)) return true;
  const CyType* t = &cy_types[x->h.tid];
  if (!t->clone || t->finalize) return false;
  char* was = malloc(x->copied);
  if (!was) return false;
  memcpy(was, &y->h, x->copied);
  memcpy(&y->h, &x->h, x->copied);
  t->clone(&y->h, &x->h);
  const bool same = !memcmp(was, &y->h, x->copied);
  free(was);
  return same;
}
/* For std/http.cyp: is `o` the same as the object that is the first message of the channel, object for object and byte for byte? Nobody may take that message out meanwhile. */
i64 cys_others(void) { return cy_th.others; }
bool cys_chan_holds(CyChan* chan, CyObj* o, i64 hand) {
  Look** const mine = look_of(hand);
  if (mine && look_same(*mine, o)) { KEEP(o); return true; }
  ChanImpl* c = chan->impl;
  mutex_lock(&c->lock);
  const CyParcel* a = c->count && !c->ring[c->head].size ? c->ring[c->head].parcel : NULL;
  mutex_unlock(&c->lock);
  if (!a || !a->count) return false;
  const Cell* top = (const Cell*)(const void*)FIRST_CELL(&a->first);
  CyObj* box = cy_alloc(top->alloc, top->h.tid);
  memcpy(box + 1, &o, sizeof o);
  CyParcel* b = cy_pack(box);
  bool same = a->fixed == b->fixed && a->count == b->count;
  const Chunk *k = &a->first, *l = &b->first;
  /* Chunks are cut by the sizes of the objects, so equal ones are cut equally. Between the objects lie bytes without a meaning. */
  for (; same && a->count && k && l; k = k->next, l = l->next) {
    same = k->used == l->used && !k->next == !l->next;
    for (size_t at = 0; same && at < k->used;) {
      const Cell* x = (const Cell*)(const void*)(FIRST_CELL(k) + at);
      same = cell_same(x, (Cell*)(void*)(FIRST_CELL(l) + at));
      at += CELL_SIZE(x->copied);
    }
  }
  const u32 more = same ? 0 : owners_in(b) > owners_in(a);
  parcel_free(b);
  KEEP(chan);
  if (more) cy_raise(CY_E_VALUE, NULL, "a handler keeps a connection"); /* a copy of it elsewhere could not go on with it */
  return same;
}
i64 cy_chan_len(CyChan* chan) {
  ChanImpl* c = chan->impl;
  i64 n = PEEK(&c->count);
  KEEP(chan);
  return n;
}
static CyObj* chan_take(CyChan* chan, bool wait) {
  ChanImpl* c = chan->impl;
  if (!PEEK(&c->count) && !PEEK(&c->closed)) {
    if (!wait) return NULL;
    spin_while(&c->count, 0);
  }
  mutex_lock(&c->lock);
  while (wait && !c->count && !c->closed) {
    c->readers++;
    const bool on = cond_look(&c->readable, &c->lock);
    if (!on) mutex_lock(&c->lock);
    c->readers--;
    if (!on) {
      mutex_unlock(&c->lock);
      cy_signal_answer();
      mutex_lock(&c->lock);
    }
  }
  if (!c->count) { mutex_unlock(&c->lock); return NULL; }
  Item item = c->ring[c->head];
  if (++c->head == c->size) c->head = 0;
  __atomic_store_n(&c->count, c->count - 1, __ATOMIC_RELAXED);
  bool wake = c->writers;
  mutex_unlock(&c->lock);
  if (wake) cond_signal(&c->writable);
  KEEP(chan);
  if (!item.size) return cy_unpack(item.parcel);
  CyObj* o = cy_alloc(item.size + sizeof(CyObj), item.h.tid);
  *o = item.h;
  memcpy(o + 1, item.data, item.size);
  return o;
}
CyObj* cy_chan_recv(CyChan* chan) { return chan_take(chan, true); }
CyObj* cy_chan_try(CyChan* chan) { return chan_take(chan, false); }
void cy_chan_close(CyChan* chan) {
  ChanImpl* c = chan->impl;
  mutex_lock(&c->lock);
  __atomic_store_n(&c->closed, 1, __ATOMIC_RELAXED);
  mutex_unlock(&c->lock);
  cond_broadcast(&c->readable);
  cond_broadcast(&c->writable);
  KEEP(chan);
}
static void chan_release(ChanImpl* c, CyParcel** later) {
  if (!c || __atomic_sub_fetch(&c->refs, 1, __ATOMIC_ACQ_REL)) return;
  for (i64 i = 0; i < c->count; i++) {
    Item* item = &c->ring[(c->head + i) % c->size];
    if (!item->size) put_off(later, item->parcel);
  }
  free(c->ring);
  mutex_free(&c->lock);
  cond_free(&c->readable);
  cond_free(&c->writable);
  free(c);
}
void cy_chan_finalize(void* chan) {
  CyParcel* later = NULL;
  chan_release(((CyChan*)chan)->impl, &later);
  parcels_free(later);
}
void cy_chan_clone(void* copy, const void* src) {
  ChanImpl* c = ((const CyChan*)src)->impl;
  ((CyChan*)copy)->impl = c;
  if (c) __atomic_add_fetch(&c->refs, 1, __ATOMIC_RELAXED);
}

/* ------------------------------------------------------------------ the clients of a server */

/* For std/http.cyp. A client that has nothing to say has no thread: it lies here as a parcel until its socket can be read or its time is up. Then whichever thread of
   the crew is free takes it out. It keeps its place until the connection ends; whether the parcel is there says whether a thread has the client, so it is never with two.
   Linux hears of a client once, when it comes, and tells of everything that arrives from then on (edge-triggered), also while a thread has the client: that is noted, and the
   client does not wait when it is put back. Data and the end behind it are told of at once: so nobody waits whose end is known, or who may have sent more than was read. The others are asked again every time (kqueue, a completion port) and tell once. What the system has told lies in a queue for
   the whole crew, since a thread that asks gets the news of many clients. It may be old news, which somebody has read already: the library reads without waiting then.
   The number that the library holds is the address of a Crowd; it lives until everybody has left it. */
/* Where a body sent in chunks (RFC 9112, section 7.1) ends: enough of its grammar to find that place in pieces that come one after the other. The library reads it then. */
typedef struct Chunks { u8 state, digits; bool cr, beyond; u32 line, trailers; u64 left; } Chunks;
enum { CHUNK_SIZE, CHUNK_DATA, CHUNK_END, CHUNK_TRAILERS };
/* > 0: it ends before p[..], 0: more has to come, -1: this is none */
static i64 chunks_scan(Chunks* s, const char* p, i64 n) {
  for (i64 i = 0; i < n;) {
    if (s->state == CHUNK_DATA) {
      const u64 k = MIN(s->left, (u64)(n - i));
      i += (i64)k;
      if (!(s->left -= k)) s->state = CHUNK_END;
      continue;
    }
    const char ch = p[i++];
    if (s->cr != (ch == '\n')) return -1; /* they come together or not at all */
    if (ch == '\r') { s->cr = true; continue; }
    if (s->state == CHUNK_SIZE) {
      if (++s->line > 4096) return -1;
      if (ch == '\n') {
        if (!s->digits) return -1;
        s->state = s->left ? CHUNK_DATA : CHUNK_TRAILERS;
        s->digits = 0; s->beyond = false; s->line = 0;
      } else if (!s->beyond) {
        const int d = ch >= '0' && ch <= '9' ? ch - '0' : (ch | 32) >= 'a' && (ch | 32) <= 'f' ? (ch | 32) - 'a' + 10 : -1;
        if (d < 0) s->beyond = true; /* an extension; whether it may stand here is seen later */
        else if (++s->digits > 15) return -1;
        else s->left = s->left * 16 + (u64)d;
      }
    } else if (s->state == CHUNK_END) {
      if (ch != '\n') return -1;
      s->state = CHUNK_SIZE;
    } else { /* lines until an empty one */
      if (++s->trailers > 65536) return -1;
      if (ch != '\n') s->line++;
      else if (!s->line) return i;
      else s->line = 0;
    }
    s->cr = false;
  }
  return 0;
}
/* What the crowd does for a client by itself, so that nobody who sends or reads slowly keeps a thread: it sends the rest of an answer, it collects the rest of a request, and before
   it closes a connection whose client is still sending it reads on for a moment, or the client would lose the answer. */
typedef struct Transfer {
  char *out, *in;
  i64 out_at, out_n, in_n, in_cap;
  i64 want, most;                /* so many bytes are missing, 0: until `chunks` end, which may take `most` bytes */
  Chunks chunks;
  bool reads, more;              /* more: the library has to see him afterwards in any case */
  bool shut, drain;              /* then the connection ends; drain: he may still be sending */
  i64 dropped;                   /* of what he still sends; -1: not begun */
  f64 patience, began, last;     /* seconds without any progress; when it began, and went on last */
  i64 moved;                     /* bytes in both directions */
  int how;                       /* 0: the request is whole, 1: that is all that comes, 2: too much */
} Transfer;
enum { SLOWEST = 500, DRAIN = 5, DRAIN_MOST = 32 << 20 }; /* bytes a second, on average, that a client has to manage; seconds and bytes of drain */
static i64 held; /* bytes in transfers, of all servers of the program */
static void hold(i64 n) { __atomic_add_fetch(&held, n, __ATOMIC_RELAXED); }
#ifdef __linux__
/* The least that the groups of processes allow which this program is in: a container has far less memory than the computer. */
static i64 group_memory(i64 least) {
  char path[600], dir[512] = "", line[64];
  FILE* f = fopen("/proc/self/cgroup", "re");
  if (!f) return least;
  while (fgets(path, sizeof path, f)) if (!strncmp(path, "0::/", 4)) { path[strcspn(path, "\n")] = 0; snprintf(dir, sizeof dir, "%s", path + 3); }
  fclose(f);
  for (;;) {
    snprintf(path, sizeof path, "/sys/fs/cgroup%s/memory.max", dir);
    if ((f = fopen(path, "re"))) {
      if (fgets(line, sizeof line, f) && line[0] >= '0' && line[0] <= '9') least = MIN(least, (i64)strtoll(line, NULL, 10));
      fclose(f);
    }
    char* up = strrchr(dir, '/');
    if (!up) return least;
    *up = 0;
  }
}
#endif
/* A quarter of the memory that the program may have */
static i64 quarter(void) {
  static i64 most;
  i64 m = __atomic_load_n(&most, __ATOMIC_RELAXED);
  if (!m) {
#ifdef _WIN32
    MEMORYSTATUSEX x = { .dwLength = sizeof x };
    m = GlobalMemoryStatusEx(&x) ? (i64)(x.ullTotalPhys / 4) : (i64)1 << 30;
#else
    m = (i64)sysconf(_SC_PHYS_PAGES) * (i64)sysconf(_SC_PAGESIZE);
#ifdef __linux__
    m = group_memory(m);
#endif
    m /= 4;
#endif
    __atomic_store_n(&most, m = MAX(m, (i64)64 << 20), __ATOMIC_RELAXED);
  }
  return m;
}
/* Together the transfers may take that much. */
static bool may_hold(i64 n) { return __atomic_load_n(&held, __ATOMIC_RELAXED) + n <= quarter(); }
static void transfer_free(Transfer* t) {
  if (!t) return;
  hold(-(t->in_cap + (t->out ? t->out_n : 0)));
  free(t->out);
  free(t->in);
  free(t);
}
typedef struct Guest {
#ifdef _WIN32
  OVERLAPPED told;               /* first: the port gives this address back */
#endif
  struct Guest *prev, *next;     /* neighbours in the crowd; `next` also of a free place */
  struct Guest* after;           /* in the queue */
  CyParcel* box;                 /* NULL: a thread has the client, or this place is free; BARE: nothing is known of him but the numbers here */
  i64 handle, socket;            /* for the library, for the system */
  f64 until;
  u64 ticket;                    /* number of the place + 1, and above it how often it was used: what the system says about an earlier guest is ignored */
  Transfer* t;                   /* NULL as nearly always */
  bool busy;                     /* a thread is at work on `t`; the client lies here all the same */
  bool late, queued, news, ends; /* news: something has arrived while a thread had the client; ends: he sends nothing more, or the connection is broken */
} Guest;
typedef struct News { u64 ticket; bool ends; } News; /* what the system tells; ticket 0: the bell */
enum { ROW = 256, ROWS = 4096, NEWS = 32 };
static CyParcel bare;
#define BARE (&bare)
typedef struct Hand {            /* one thread of the crew */
#ifdef _WIN32
  HANDLE thread;
#else
  int thread;                    /* Linux: the number that the system gives it */
#endif
  f64 since;                     /* when it took its client */
  Guest* guest;                  /* the place of that client */
  bool bare;                     /* he came as BARE, and nobody has asked for him yet */
  int how;                       /* Transfer.how of what cys_crowd_rest() has returned */
  Look* look;                    /* at the data of the handlers, as this thread has got them */
  struct Hand *prev, *next;
} Hand;
static Look** look_of(i64 hand) { return hand ? &((Hand*)(uintptr_t)hand)->look : NULL; }
typedef struct Crowd {
  Mutex lock;
  Cond alone;                    /* somebody has to look: nobody waits for a client any more, a time is up earlier, or it was closed */
  Guest *rows[ROWS], *here, *oldest, *free; /* here: the last one that came in, and the others behind him up to the oldest */
  i64 places, most;              /* places in use; more than `most` connections would leave the program no files of its own */
  Guest *first, *last;           /* the queue: who is to be served next. As long as it is not empty and a thread waits, the bell rings. */
  f64 soonest;                   /* no time is up before */
  i64 waiting, told;             /* threads that wait for a client; places that the system still holds (Windows) */
  u32 refs, nrows;
  Hand* crew;                    /* the threads that work for it */
  u32 ncrew, coming;             /* coming: started, but not there yet */
  i64 crew_most;                 /* so many threads may there be, 0: any number. See cys_crowd_data() */
  i64 batch;                     /* so many were started together last time */
  f64 hired;                     /* when that was */
  f64 end;                       /* after closing: when the transfers are over, too */
  bool closed;
#ifdef _WIN32
  HANDLE port;
#else
  int port, bell;
#endif
} Crowd;
#define NEVER 1e300
#define CROWD(q) ((Crowd*)(uintptr_t)(q))

#ifdef _WIN32
bool cy_sock_tell(i64 socket, void* told); /* os.c: the port hears of it when the socket can be read */
/* The port could count the threads that are awake by itself, but then nobody could help when all of them calculate for long: see cys_crowd_need(). */
static bool port_open(Crowd* c) { return (c->port = CreateIoCompletionPort(INVALID_HANDLE_VALUE, NULL, 0, 1 << 16)) != NULL; }
static void port_close(Crowd* c) { CloseHandle(c->port); }
static bool port_add(Crowd* c, Guest* g, bool fresh) {
  if (fresh && !CreateIoCompletionPort((HANDLE)(uintptr_t)g->socket, c->port, 1, 0) && GetLastError() != ERROR_INVALID_PARAMETER /* it belongs to the port already */) return false;
  g->told = (OVERLAPPED){ 0 };
  const bool ok = cy_sock_tell(g->socket, &g->told); /* not when the connection is broken or the system has no memory */
  c->told += ok;
  return ok;
}
static void port_hurry(Crowd* c, Guest* g) { (void)c; CancelIoEx((HANDLE)(uintptr_t)g->socket, &g->told); }
static void port_ring(Crowd* c) { PostQueuedCompletionStatus(c->port, 0, 0, NULL); }
/* What the system tells of guests, up to `most`. Returns how many, 0: the time is up. */
static int port_wait(Crowd* c, int ms, News* news, int most) {
  DWORD bytes;
  ULONG_PTR key;
  OVERLAPPED* told = NULL;
  (void)most;
  const BOOL ok = GetQueuedCompletionStatus(c->port, &bytes, &key, &told, (DWORD)ms);
  if (!told && !ok) return 0;
  news[0] = (News){ told ? ((const Guest*)(const void*)told)->ticket : 0, false }; /* the place stays as it is as long as the system may write into it */
  return 1;
}
#else
#include <poll.h>
#include <sys/socket.h>
/* A socket can nearly always be written to, so that wakes a thread for it. Only when the client does not read what he was sent it cannot; then the connection ends here. */
static void hurry(i64 socket) {
  struct pollfd p = { (int)socket, POLLIN | POLLOUT, 0 };
  if (poll(&p, 1, 0) == 0) shutdown((int)socket, SHUT_RDWR);
}
#ifdef __linux__
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/syscall.h>
#include <fcntl.h>
#include <unistd.h>
static bool port_say(Crowd* c, int how, i64 socket, u32 events, u64 ticket) {
  struct epoll_event e = { .events = events, .data = { .u64 = ticket } };
  return epoll_ctl(c->port, how, (int)socket, &e) == 0;
}
static bool port_open(Crowd* c) {
  c->port = epoll_create1(EPOLL_CLOEXEC);
  c->bell = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
  return c->port >= 0 && c->bell >= 0 && port_say(c, EPOLL_CTL_ADD, c->bell, EPOLLIN | EPOLLET, 0); /* every ringing wakes one thread */
}
static bool port_add(Crowd* c, Guest* g, bool fresh) { return !fresh || port_say(c, EPOLL_CTL_ADD, g->socket, EPOLLIN | EPOLLRDHUP | EPOLLET, g->ticket); }
/* The system is to tell as well when there is room for more of an answer. */
static void port_out(Crowd* c, Guest* g) { port_say(c, EPOLL_CTL_MOD, g->socket, EPOLLIN | EPOLLOUT | EPOLLRDHUP | EPOLLET, g->ticket); }
static void port_ring(Crowd* c) { const u64 one = 1; if (write(c->bell, &one, sizeof one) < 0) { } }
static void queue_up(Crowd* c, Guest* g);
static void port_hurry(Crowd* c, Guest* g) {
  hurry(g->socket);
  queue_up(c, g);
}
static int port_wait(Crowd* c, int ms, News* news, int most) {
  struct epoll_event e[NEWS];
  const int n = epoll_wait(c->port, e, most, ms);
  for (int i = 0; i < n; i++) news[i] = (News){ e[i].data.u64, (e[i].events & (EPOLLRDHUP | EPOLLHUP | EPOLLERR)) != 0 };
  return n;
}
#else /* macOS, never tried */
#include <sys/event.h>
#include <unistd.h>
static bool port_say(Crowd* c, uintptr_t what, int filter, int flags, unsigned more, u64 ticket) {
  struct kevent e;
  EV_SET(&e, what, filter, flags, more, 0, (void*)(uintptr_t)ticket);
  return kevent(c->port, &e, 1, NULL, 0, NULL) == 0;
}
static bool port_open(Crowd* c) {
  c->bell = -1;
  return (c->port = kqueue()) >= 0 && port_say(c, 1, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0);
}
static bool port_add(Crowd* c, Guest* g, bool fresh) { (void)fresh; return port_say(c, (uintptr_t)g->socket, EVFILT_READ, EV_ADD | EV_ONESHOT, 0, g->ticket); }
static void port_hurry(Crowd* c, Guest* g) {
  hurry(g->socket);
  port_say(c, (uintptr_t)g->socket, EVFILT_WRITE, EV_ADD | EV_ONESHOT, 0, g->ticket);
}
static void port_ring(Crowd* c) { port_say(c, 1, EVFILT_USER, 0, NOTE_TRIGGER, 0); }
static int port_wait(Crowd* c, int ms, News* news, int most) {
  struct kevent e;
  const struct timespec t = { ms / 1000, ms % 1000 * 1000000L };
  (void)most;
  const int n = kevent(c->port, NULL, 0, &e, 1, &t);
  if (n > 0) news[0] = (News){ (u64)(uintptr_t)e.udata, false };
  return n;
}
#endif
static void port_close(Crowd* c) {
  if (c->port >= 0) close(c->port);
  if (c->bell >= 0) close(c->bell);
}
#endif

/* A condition that waits by the clock that nobody sets */
static void alone_init(Crowd* c) {
#ifdef __linux__
  pthread_condattr_t a;
  pthread_condattr_init(&a);
  pthread_condattr_setclock(&a, CLOCK_MONOTONIC);
  pthread_cond_init(&c->alone, &a);
  pthread_condattr_destroy(&a);
#else
  cond_init(&c->alone);
#endif
}
static void alone_wait(Crowd* c, f64 seconds) {
#ifdef __linux__
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  t.tv_sec += (time_t)seconds;
  t.tv_nsec += (long)((seconds - (f64)(time_t)seconds) * 1e9);
  if (t.tv_nsec >= 1000000000L) { t.tv_sec++; t.tv_nsec -= 1000000000L; }
  pthread_cond_timedwait(&c->alone, &c->lock, &t);
#elif defined(__APPLE__)
  const struct timespec t = { (time_t)seconds, (long)((seconds - (f64)(time_t)seconds) * 1e9) };
  pthread_cond_timedwait_relative_np(&c->alone, &c->lock, &t);
#else
  cond_wait(&c->alone, &c->lock, (int)(seconds * 1e3) + 1);
#endif
}

/* Closed, and the last one has been taken out */
#define EMPTY(c) ((c)->closed && !(c)->here)

/* All with the lock */
static Guest* guest_new(Crowd* c) {
  if (!c->free) {
    Guest* row = c->nrows < ROWS ? calloc(ROW, sizeof(Guest)) : NULL;
    if (!row) return NULL;
    for (u32 i = ROW; i-- > 0;) { row[i].ticket = (u64)c->nrows * ROW + i + 1; row[i].next = c->free; c->free = &row[i]; }
    c->rows[c->nrows++] = row;
  }
  Guest* g = c->free;
  c->free = g->next;
  g->ticket += (u64)1 << 32;
  g->news = g->queued = g->late = g->ends = g->busy = false;
  __atomic_add_fetch(&c->places, 1, __ATOMIC_RELAXED);
  return g;
}
static void guest_free(Crowd* c, Guest* g) {
  transfer_free(g->t);
  g->t = NULL;
  g->ticket += (u64)1 << 32;
  g->next = c->free;
  c->free = g;
  __atomic_sub_fetch(&c->places, 1, __ATOMIC_RELAXED);
}
/* He lies here now. */
static void guest_in(Crowd* c, Guest* g, CyParcel* box) {
  g->box = box;
  g->prev = NULL;
  if ((g->next = c->here)) g->next->prev = g; else c->oldest = g;
  c->here = g;
}
/* To be served next; for one that lies here and is not in the queue yet */
static void queue_up(Crowd* c, Guest* g) {
  g->queued = true;
  g->after = NULL;
  if (c->first) c->last->after = g; else c->first = g;
  c->last = g;
}
/* What the system has told of a guest */
static void told(Crowd* c, News n) {
  const u32 at = (u32)n.ticket - 1;
  if (!n.ticket || at / ROW >= c->nrows) return;
  Guest* g = &c->rows[at / ROW][at % ROW];
  if (g->ticket != n.ticket) return; /* that one has gone */
  g->ends |= n.ends;
  if (g->box && g->t) g->t->more = true; /* perhaps his next request: the library has to look when the transfer is over */
  if (!g->box || g->busy) g->news = true;
  else if (!g->queued) queue_up(c, g);
}
static CyParcel* guest_out(Crowd* c, Guest* g) {
  if (g->prev) g->prev->next = g->next; else c->here = g->next;
  if (g->next) g->next->prev = g->prev; else c->oldest = g->prev;
  CyParcel* box = g->box;
  g->box = NULL;
  return box;
}
/* Whose time is up comes out as if he had said something. */
static void crowd_hurry(Crowd* c, f64 now) {
  c->soonest = NEVER;
  for (Guest* g = c->here; g; g = g->next) {
    if (g->late || g->queued || g->busy) continue; /* who is in the queue is looked at soon, and says himself then until when he waits */
    if (g->until <= now) { g->late = true; port_hurry(c, g); }
    else c->soonest = MIN(c->soonest, g->until);
  }
}

/* Whoever makes one has joined it. */
i64 cys_crowd_new(void) {
  Crowd* c = calloc(1, sizeof(Crowd));
  if (!c) fail_memory();
  if (!port_open(c)) {
#ifndef _WIN32
    port_close(c);
#endif
    free(c);
    cy_raise(CY_E_OS, NULL, "the system has no place for another server");
  }
  mutex_init(&c->lock);
  alone_init(c);
  c->soonest = NEVER;
  c->refs = 1;
  c->most = (i64)ROW * ROWS;
#ifndef _WIN32
  /* Many systems begin with 1024 files for a program although they would give it far more: a thousand idle connections would keep everybody else out. */
  struct rlimit r;
  if (!getrlimit(RLIMIT_NOFILE, &r)) {
    if (r.rlim_cur < r.rlim_max && r.rlim_cur < 1 << 20) {
      const rlim_t was = r.rlim_cur;
      r.rlim_cur = MIN(r.rlim_max, (rlim_t)1 << 20);
      if (setrlimit(RLIMIT_NOFILE, &r)) r.rlim_cur = was;
    }
    c->most = MIN(c->most, (i64)MIN(r.rlim_cur, (rlim_t)1 << 30) - MAX((i64)MIN(r.rlim_cur, (rlim_t)1 << 30) / 16, 48));
  }
#endif
  return (i64)(uintptr_t)c;
}
void cys_crowd_join(i64 q) { __atomic_add_fetch(&CROWD(q)->refs, 1, __ATOMIC_RELAXED); }
void cys_crowd_leave(i64 q) {
  Crowd* c = CROWD(q);
  if (__atomic_sub_fetch(&c->refs, 1, __ATOMIC_ACQ_REL)) return;
#ifdef _WIN32
  News n;
  for (const f64 end = cys_time_mono() + 1; c->told > 0 && cys_time_mono() < end;) if (port_wait(c, 100, &n, 1) && n.ticket) c->told--; /* the system may still write into these places */
  if (c->told > 0) return;
#endif
  CyParcel* later = NULL;
  while (c->here) { /* only when no thread could be started for them */
    cys_tcp_close(c->here->handle);
    Guest* g = c->here;
    CyParcel* box = guest_out(c, g);
    guest_free(c, g);
    if (box != BARE) put_off(&later, box);
  }
  parcels_free(later);
  port_close(c);
  for (u32 i = 0; i < c->nrows; i++) free(c->rows[i]);
  mutex_free(&c->lock);
  cond_free(&c->alone);
  free(c);
}
/* Puts a client in, whose connection has the handle h. hand: of the thread that has served it, 0: it comes for the first time. guest: NULL when there is nothing to keep but h
   and `until`. more: there may be something to read that nobody has read yet. False when the crowd is closed or has no place left. */
bool cys_crowd_put(i64 q, i64 hand, i64 h, CyObj* guest, f64 until, bool more) {
  Crowd* c = CROWD(q);
  Hand* const me = (Hand*)(uintptr_t)hand;
  const bool fresh = !me || !me->guest;
  const i64 socket = fresh ? cys_tcp_guest(h) : me->guest->socket;
  CyParcel* box = guest ? cy_pack(guest) : BARE;
  mutex_lock(&c->lock);
  Guest* g = c->closed ? NULL : fresh ? guest_new(c) : me->guest;
  bool ok = g != NULL, sooner = false, ring = false;
  if (ok) {
    g->handle = h;
    g->socket = socket;
    g->until = until;
    g->late = false;
    guest_in(c, g, box);
    if (me) me->guest = NULL;
    if (g->t) {
      g->t->began = g->t->last = cys_time_mono();
      g->t->patience = until - g->t->began;
      g->t->more = more || g->news;
    }
    if (!(ok = port_add(c, g, fresh))) { guest_out(c, g); guest_free(c, g); }
#ifdef __linux__
    else if (g->t) { /* it goes on at once: what the system has told so far says nothing about it */
      if (g->t->out) port_out(c, g);
      g->news = false;
      queue_up(c, g);
      ring = c->waiting > 0;
    }
    else if (!fresh && (more || g->news || g->ends)) { g->news = false; queue_up(c, g); ring = c->waiting > 0; }
#endif
    else if ((sooner = until < c->soonest)) c->soonest = until;
  }
  mutex_unlock(&c->lock);
  (void)more; /* the others look by themselves when they are asked again */
  if (ring) port_ring(c);
  if (sooner) cond_signal(&c->alone);
  if (!ok && box != BARE) parcel_free(box);
  return ok;
}
/* With the lock: the client that this thread has had is not coming back. The library has closed the connection already. */
static void hand_free(Crowd* c, Hand* me) {
  if (!me->guest) return;
  cy_guest_gone(me->guest->handle);
  guest_free(c, me->guest);
  me->guest = NULL;
}
enum { WAITS, AGAIN, FLUSHED, READY, GONE };
/* Goes on with the transfer of a client as far as that is possible without waiting. The thread has no lock, but nobody else touches g->t while g->busy is set. */
static int go_on(Guest* g) {
  Transfer* t = g->t;
  i64 turn = 1 << 20, k; /* then it is the turn of the others */
#ifdef __linux__
  while (t->out) {
    if ((k = cy_sock_send(g->socket, t->out + t->out_at, MIN(t->out_n - t->out_at, 1 << 18))) < 0) return k == -1 ? WAITS : GONE;
    t->out_at += k;
    t->moved += k;
    if (t->out_at == t->out_n) { hold(-t->out_n); free(t->out); t->out = NULL; }
    else if ((turn -= k) <= 0) return AGAIN;
  }
  if (t->shut) {
    if (!t->drain) return GONE;
    if (t->dropped < 0) { cy_sock_end(g->socket); t->dropped = 0; t->began = cys_time_mono(); }
    for (char no[1 << 14];;) {
      if ((k = cy_sock_recv(g->socket, no, sizeof no)) <= 0) return k == -1 ? WAITS : GONE;
      if ((t->dropped += k) > DRAIN_MOST) return GONE;
      if ((turn -= k) <= 0) return AGAIN;
    }
  }
#endif
  if (!t->reads) return FLUSHED;
  for (;;) {
    if (t->in_n == t->in_cap) {
      const i64 cap = t->want ? MIN(MAX(2 * t->in_cap, 1 << 14), t->in_n + t->want) : MAX(2 * t->in_cap, 1 << 14); /* as it comes, not as he says that it will be */
      char* in = may_hold(cap - t->in_cap) ? realloc(t->in, (size_t)cap) : NULL;
      if (!in) { t->how = 2; return READY; }
      hold(cap - t->in_cap);
      t->in = in;
      t->in_cap = cap;
    }
    if ((k = cy_sock_recv(g->socket, t->in + t->in_n, t->in_cap - t->in_n)) == -1) return WAITS;
    if (k <= 0) { t->how = 1; return READY; }
    t->in_n += k;
    t->moved += k;
    if (t->want ? !(t->want -= k) : chunks_scan(&t->chunks, t->in + t->in_n - k, k) != 0) return READY; /* what is behind the last chunk belongs to the next request */
    if (!t->want && t->in_n > t->most) { t->how = 2; return READY; }
#ifndef __linux__
    return WAITS; /* it has to be asked again before the next piece */
#endif
    if ((turn -= k) <= 0) return AGAIN;
  }
}
/* With the lock, which it lets go of meanwhile. True: now the library has to see to the client. */
static bool transfer(Crowd* c, Guest* g) {
  Transfer* t = g->t;
  int r = GONE;
  if (g->late) { /* his time is up; who still had something to send may do so without the rest */
    if (!t->out && !t->shut) { t->how = 1; return true; }
  } else {
    const i64 before = t->moved;
    const bool ring = c->first && c->waiting > 0;
    g->busy = true;
    mutex_unlock(&c->lock);
    if (ring) port_ring(c);
    r = go_on(g);
    mutex_lock(&c->lock);
    g->busy = false;
    const f64 now = cys_time_mono();
    if (t->moved != before) t->last = now;
    if (r == FLUSHED) {
      if (t->more || g->news || g->ends) r = READY;
      else if (c->closed) r = GONE;
      g->until = now + t->patience;
      transfer_free(t);
      g->t = NULL;
      if (r == READY) return true;
    } else if (r == READY) return true;
    if (r == AGAIN || (r == WAITS && g->news)) { g->news = false; queue_up(c, g); return false; }
    if (r == WAITS) {
      if (c->closed && !t->out && !t->shut) { t->how = 1; g->late = true; return true; }
      g->until = t->dropped >= 0 && t->drain ? t->began + DRAIN : MIN(t->last + t->patience, t->began + t->patience + (f64)t->moved / SLOWEST);
      if (c->closed) g->until = MIN(g->until, c->end);
#ifndef __linux__
      if (!port_add(c, g, false)) r = GONE;
#endif
    }
    if (r == WAITS || r == FLUSHED) {
      if (g->until < c->soonest) { c->soonest = g->until; cond_signal(&c->alone); }
      return false;
    }
  }
  CyParcel* box = guest_out(c, g);
  const i64 h = g->handle;
  guest_free(c, g);
  mutex_unlock(&c->lock);
  cys_tcp_close(h);
  if (box != BARE) parcel_free(box);
  mutex_lock(&c->lock);
  return false;
}
/* The next client that has something to say or whose time is up; NULL when there is none for so many seconds, or none will come any more, and also when it is one
   for cys_crowd_bare(). */
CyObj* cys_crowd_take(i64 q, i64 hand, f64 seconds) {
  Crowd* c = CROWD(q);
  Hand* const me = (Hand*)(uintptr_t)hand;
  CyParcel* box = NULL;
  i64 handle = 0;
  bool alone = false;
  mutex_lock(&c->lock);
  hand_free(c, me);
  Guest* g;
  for (;;) {
    while (!c->first && !EMPTY(c)) {
      News news[NEWS];
      const int most = c->waiting++ ? 1 : NEWS; /* while others wait as well, everybody takes one */
      mutex_unlock(&c->lock);
      const int got = port_wait(c, (int)(seconds * 1e3), news, most);
      mutex_lock(&c->lock);
      alone = !--c->waiting;
      if (got <= 0) break;
      for (int i = 0; i < got; i++) {
#ifdef _WIN32
        c->told -= news[i].ticket != 0;
#endif
        told(c, news[i]);
      }
    }
    if (!(g = c->first)) break;
    c->first = g->after;
    g->queued = false;
    if (!g->t || transfer(c, g)) break;
  }
  if (g) {
    handle = g->handle;
    box = guest_out(c, g);
    me->guest = g;
    me->bare = box == BARE;
    me->since = cys_time_mono();
  }
  const bool over = EMPTY(c), ring = (c->first || over) && c->waiting > 0; /* over: the others need not wait any longer, one tells the next */
  mutex_unlock(&c->lock);
  if (ring) port_ring(c);
  if (alone || over) cond_signal(&c->alone);
  if (!box || box == BARE) return NULL;
  CyHandler h;
  if (!CY_TRY(h)) { /* no memory for him: he is not to wait for an answer */
    cys_tcp_close(handle);
    cy_throw(h.exc, NULL);
  }
  CyObj* guest = cy_unpack(box);
  CY_POP(h);
  return guest;
}
/* When take() has returned nothing: the handle of a client of whom nothing else is kept, and until when he may wait. 0: there is no client. */
i64 cys_crowd_bare(i64 hand) {
  Hand* const me = (Hand*)(uintptr_t)hand;
  const i64 h = me->bare ? me->guest->handle : 0;
  me->bare = false;
  return h;
}
/* What the crowd has collected of the request of this client since he was put in; None when nothing was collected for him. how: see Transfer */
CyListU8* cys_crowd_rest(i64 hand) {
  Hand* const me = (Hand*)(uintptr_t)hand;
  Transfer* t = me->guest->t;
  if (!t) return NULL;
  CyListU8* l = t->reads ? cy_list_bytes(t->in ? t->in : "", t->in_n) : NULL;
  me->how = t->how;
  transfer_free(t);
  me->guest->t = NULL;
  return l;
}
i64 cys_crowd_how(i64 hand) { return ((const Hand*)(uintptr_t)hand)->how; }
static Transfer* transfer_new(Hand* me) {
  if (!me->guest->t && !(me->guest->t = calloc(1, sizeof(Transfer)))) fail_memory();
  me->guest->t->dropped = -1;
  return me->guest->t;
}
/* The library needs so many bytes more before it can go on with this client. */
void cys_crowd_want(i64 hand, i64 n) {
  Transfer* t = transfer_new((Hand*)(uintptr_t)hand);
  t->reads = true;
  t->want = n;
}
/* Where the chunks end that begin at buf[at]; -1: these are none, 0: something is missing, and the crowd collects it as with cys_crowd_want(). */
i64 cys_crowd_chunks(i64 hand, CyListU8* buf, i64 at, i64 most) {
  Chunks s = { 0 };
  const i64 end = chunks_scan(&s, (const char*)buf->data + at, CY_LEN(buf) - at);
  if (end) return end > 0 ? at + end : -1;
  Transfer* t = transfer_new((Hand*)(uintptr_t)hand);
  t->reads = true;
  t->chunks = s;
  t->most = most;
  return 0;
}
/* Sends an answer (see cys_http_send() in os.c). False: the client reads slowly, and the crowd sends the rest when he is put back. */
bool cys_crowd_send(i64 q, i64 hand, i64 h, CyS head, bool date, CyListU8* body) {
#ifdef __linux__
  Hand* const me = (Hand*)(uintptr_t)hand;
  i64 left = 0;
  (void)h;
  char* rest = cy_http_send_now(me->guest->socket, head, date, body, &left);
  if (!rest) return true;
  if (!may_hold(left)) { /* those who have not read anything for the longest time make room */
    Crowd* c = CROWD(q);
    const f64 now = cys_time_mono();
    i64 need = left;
    mutex_lock(&c->lock);
    while (need > 0) {
      Guest* old = NULL;
      for (Guest* g = c->here; g; g = g->next) if (g->t && g->t->out && !g->late && !g->busy && !g->queued && g->t->last < now - 1 && (!old || g->t->last < old->t->last)) old = g;
      if (!old) break;
      need -= old->t->out_n;
      old->late = true;
      port_hurry(c, old);
    }
    const bool ring = c->first && c->waiting > 0;
    mutex_unlock(&c->lock);
    if (ring) port_ring(c);
    if (need > 0) { free(rest); cy_raise(CY_E_OS, NULL, "too much is waiting to be sent"); } /* everybody else is reading */
  }
  CyHandler f;
  if (!CY_TRY(f)) { free(rest); cy_throw(f.exc, NULL); }
  Transfer* t = transfer_new(me);
  CY_POP(f);
  t->out = rest;
  t->out_at = 0;
  t->out_n = left;
  hold(left);
  return false;
#else
  extern void cys_http_send(i64 h, CyS head, bool date, CyListU8* body);
  (void)q; (void)hand;
  cys_http_send(h, head, date, body);
  return true;
#endif
}
/* The library is done with this client, but not all of his answer has gone, or (drain) he may still be sending. True: the crowd ends the connection when that is over. */
bool cys_crowd_finish(i64 q, i64 hand, bool drain, f64 seconds) {
#ifdef __linux__
  Crowd* c = CROWD(q);
  Hand* const me = (Hand*)(uintptr_t)hand;
  Guest* g = me->guest;
  if (!g || !(g->t || drain)) return false;
  Transfer* t = transfer_new(me);
  if (t->reads) { hold(-t->in_cap); free(t->in); t->in = NULL; t->in_n = t->in_cap = 0; t->reads = false; } /* he was refused */
  t->shut = true;
  t->drain = drain;
  const f64 now = cys_time_mono();
  t->began = t->last = now;
  t->patience = seconds > 0 ? seconds : NEVER;
  mutex_lock(&c->lock);
  me->guest = NULL;
  g->until = now + t->patience;
  g->late = false;
  guest_in(c, g, BARE);
  if (t->out) port_out(c, g);
  g->news = false;
  queue_up(c, g);
  const bool ring = c->waiting > 0;
  mutex_unlock(&c->lock);
  if (ring) port_ring(c);
  return true;
#else
  (void)q; (void)hand; (void)drain; (void)seconds;
  return false;
#endif
}
/* Is there room for one more connection? And the clients who have said nothing for the longest time go home, up to n of them. */
bool cys_crowd_room(i64 q) { const Crowd* c = CROWD(q); return __atomic_load_n(&c->places, __ATOMIC_RELAXED) < c->most; }
void cys_crowd_evict(i64 q, i64 n) {
  Crowd* c = CROWD(q);
  mutex_lock(&c->lock);
  for (Guest* g = c->oldest; g && n > 0; g = g->prev) if (!g->late && !g->queued && !g->busy && !g->t) { g->late = true; port_hurry(c, g); n--; }
  const bool ring = c->first && c->waiting > 0;
  mutex_unlock(&c->lock);
  if (ring) port_ring(c);
}
f64 cys_crowd_until(i64 hand) { return ((const Hand*)(uintptr_t)hand)->guest->until; }
/* For the thread that looks after the crew: waits until no thread waits for a client; false when none will come any more. Meanwhile it sees to those whose time is up. */
bool cys_crowd_watch(i64 q) {
  Crowd* c = CROWD(q);
  mutex_lock(&c->lock);
  for (;;) {
    const f64 now = cys_time_mono();
    if (c->soonest <= now) crowd_hurry(c, now);
    if (EMPTY(c) || !c->waiting) break;
    alone_wait(c, MIN(MAX(c->soonest - now, 0), 3600));
  }
  const bool open = !EMPTY(c), ring = c->first && c->waiting > 0; /* crowd_hurry() may have put some into the queue */
  mutex_unlock(&c->lock);
  if (ring) port_ring(c);
  return open;
}
/* A thread is about to be started for the crew; false: it could not be started. */
void cys_crowd_hire(i64 q, bool ok) {
  Crowd* c = CROWD(q);
  mutex_lock(&c->lock);
  if (ok) { __atomic_add_fetch(&c->refs, 1, __ATOMIC_RELAXED); c->coming++; c->hired = cys_time_mono(); }
  else c->coming -= c->coming > 0;
  mutex_unlock(&c->lock);
  if (!ok) cys_crowd_leave(q);
}
/* A thread begins to work for the crowd. What it gets is its number for take() and end(). */
i64 cys_crowd_begin(i64 q) {
  Crowd* c = CROWD(q);
  Hand* me = calloc(1, sizeof(Hand));
  mutex_lock(&c->lock);
  c->coming -= c->coming > 0;
  if (me) {
    me->since = cys_time_mono();
#ifdef __linux__
    me->thread = (int)syscall(SYS_gettid);
#elif defined(_WIN32)
    if (!DuplicateHandle(GetCurrentProcess(), GetCurrentThread(), GetCurrentProcess(), &me->thread, THREAD_QUERY_LIMITED_INFORMATION, FALSE, 0)) me->thread = NULL;
#endif
    if ((me->next = c->crew)) me->next->prev = me;
    c->crew = me;
    c->ncrew++;
  }
  mutex_unlock(&c->lock);
  if (!me) { cys_crowd_leave(q); fail_memory(); } /* another thread will be hired */
  return (i64)(uintptr_t)me;
}
void cys_crowd_end(i64 q, i64 hand) {
  Crowd* c = CROWD(q);
  Hand* me = (Hand*)(uintptr_t)hand;
  mutex_lock(&c->lock);
  hand_free(c, me);
  if (me->prev) me->prev->next = me->next; else c->crew = me->next;
  if (me->next) me->next->prev = me->prev;
  c->ncrew--;
  mutex_unlock(&c->lock);
#ifdef _WIN32
  if (me->thread) CloseHandle(me->thread);
#endif
  free(me->look);
  free(me);
}
/* May a waiting thread go home? When others wait as well, or no client will come any more. */
bool cys_crowd_over(i64 q) {
  Crowd* c = CROWD(q);
  mutex_lock(&c->lock);
  const bool over = EMPTY(c) || c->waiting > 0;
  mutex_unlock(&c->lock);
  return over;
}
bool cys_crowd_closed(i64 q) { return __atomic_load_n(&CROWD(q)->closed, __ATOMIC_ACQUIRE); }
/* A handler may forget to close a file or a connection, open(path).read() for instance. In a thread that ended with its client that did not matter; the crew lives on, so whoever
   has served a client looks whether more of them are open than those that `first` holds from the beginning. */
void cys_crowd_tidy(CyChan* first) {
  const u32 open = cys_left_open();
  if (!open) return; /* none is open: no need to count those of `first`, which takes time when it holds a lot */
  const CyParcel* p = chan_first(first);
  if (open > (p ? owners_in(p) : 0)) cy_gc_collect();
  KEEP(first);
}
/* For std/http.cyp. The compiler writes its answer in the place of this call; who is not told anything else looks through the data. */
bool cys_handlers_only_read(CyObj* shared, CyObj* parts, CyObj* answer, CyObj* headers) { (void)shared; (void)parts; (void)answer; (void)headers; return false; }
CyS cys_handlers_lose(CyObj* shared) { (void)shared; return cy_str_z(""); }
bool cys_checks_proofs(void) { return cy_getenv("CY_PROOF_CHECK") != NULL; }
/* Is this thread asleep, waiting for something? One that only waits for a processor is not. -1: the system does not tell. */
static int asleep(const Hand* h) {
#ifdef __linux__
  char path[48], text[80];
  snprintf(path, sizeof path, "/proc/self/task/%d/stat", h->thread);
  const int f = open(path, O_RDONLY | O_CLOEXEC);
  if (f < 0) return -1;
  const ssize_t n = read(f, text, sizeof text - 1);
  close(f);
  text[MAX(n, 0)] = 0;
  const char* name_ends = strrchr(text, ')');
  return name_ends && name_ends[1] == ' ' && name_ends[2] ? name_ends[2] != 'R' : -1;
#elif defined(_WIN32)
  typedef struct Info { LARGE_INTEGER times[3]; ULONG waited; void *start, *process, *thread; LONG priority, base; ULONG switches, state, reason; } Info; /* SYSTEM_THREAD_INFORMATION */
  typedef LONG (NTAPI *Query)(HANDLE, int, void*, ULONG, ULONG*);
  static Query known;
  Query query = __atomic_load_n(&known, __ATOMIC_RELAXED);
  if (!query) { /* another server's thread finds the same */
    query = (Query)(void*)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryInformationThread");
    __atomic_store_n(&known, query, __ATOMIC_RELAXED);
  }
  Info x;
  if (!query || !h->thread || query(h->thread, 40 /* ThreadSystemThreadInformation */, &x, sizeof x, NULL) < 0) return -1;
  return x.state == 5; /* waiting; 1: ready, 2: running */
#else
  (void)h;
  return -1;
#endif
}
/* How many more threads would be of use? None while one waits for the next client or is on its way. The others of the crew have work; those that sleep over it (their
   handlers wait for something) leave their processor to somebody else. Who has been at work for the same client for long shares his processor with one more, so that the
   others get their answers, too, if slower. */
/* Each thread of the crew has a copy of the data of the handlers, which lies in the channel, and takes about 160 KB besides. When many clients ask for something that
   handlers have to wait for, the threads must not take all the memory: then the system would end the program. They may take a quarter of it, the other clients wait. */
void cys_crowd_data(i64 q, CyChan* first, i64 cores) {
  const CyParcel* p = chan_first(first);
  i64 bytes = 160 << 10;
  if (p && p->count) FOR_CELLS(p, c) if (!cell_shared(c)) bytes += (i64)CELL_SIZE(c->copied);
  KEEP(first);
  CROWD(q)->crew_most = MAX(quarter() / bytes, 2 * cores + 2);
}
i64 cys_crowd_need(i64 q, i64 most) {
  const f64 LONG = 0.2, ON_ITS_WAY = 1, AT_ONCE = 0.05; /* seconds; a thread that is not there after ON_ITS_WAY will not come */
  Crowd* c = CROWD(q);
  mutex_lock(&c->lock);
  const f64 now = cys_time_mono();
  if (c->coming && now - c->hired >= ON_ITS_WAY) c->coming = 0;
  const i64 room = c->crew_most ? c->crew_most - c->ncrew : INT32_MAX;
  const bool enough = c->waiting > 0 || c->coming || room <= 0;
  Hand* crew = enough || !c->ncrew ? NULL : malloc(c->ncrew * sizeof(Hand));
  u32 n = 0;
  /* of each only which thread it is: the rest is its own to change */
  if (crew) for (const Hand* h = c->crew; h; h = h->next) if (now - h->since < LONG) crew[n++] = (Hand){ .thread = h->thread }; /* the others do not count */
  /* When thousands of handlers wait, event streams for instance, a few at a time would take long: twice as many as last time, if those had to do at once */
  if (!enough) c->batch = now - c->hired < AT_ONCE ? MIN(2 * c->batch, MAX(most, c->ncrew / 4)) : most;
  const i64 batch = c->batch;
  mutex_unlock(&c->lock);
  if (enough) return 0;
  if (!crew) return 1;
  i64 awake = 0;
  u32 sleep = 0;
  bool dark = false;
  /* It takes some microseconds for each. Many sleep for a moment only, over a lock for instance, so those who do are asked again a little later. */
  for (u32 i = 0; i < n && awake < most && !dark; i++) {
    const int s = asleep(&crew[i]);
    dark = s < 0;
    if (s > 0) crew[sleep++] = crew[i]; else awake++;
  }
  if (awake < most && !dark && sleep) {
    cys_sleep(0.001);
    for (u32 i = 0; i < sleep && awake < most; i++) awake += asleep(&crew[i]) <= 0;
  }
  free(crew);
  return dark ? 1 : awake < most ? MIN(MAX(most - awake, batch > most ? batch : 0), room) : 0;
}
/* Nobody comes in any more. Those who are in it come out now, as if their time were up: whoever has asked for something already gets his answer, and the others go home. */
void cys_crowd_close(i64 q) {
  Crowd* c = CROWD(q);
  mutex_lock(&c->lock);
  const bool again = c->closed;
  __atomic_store_n(&c->closed, true, __ATOMIC_RELEASE);
  if (!again) {
    c->end = cys_time_mono() + 5; /* so long the rest of an answer may take */
    for (Guest* g = c->here; g; g = g->next) {
      if (g->late || g->queued || g->busy) continue;
      if (g->t && (g->t->out || g->t->shut)) { g->until = MIN(g->until, c->end); c->soonest = MIN(c->soonest, g->until); }
      else { g->late = true; port_hurry(c, g); }
    }
  }
  const bool ring = !c->here || c->first;
  mutex_unlock(&c->lock);
  if (ring) port_ring(c);
  cond_broadcast(&c->alone);
}

/* ------------------------------------------------------------------ parallel loops */

/* The caller publishes a job by opening `state`, works on it itself and closes it when no chunk is left. Then it waits only for
   the workers that have entered, so a worker that wakes up late costs nothing and never sees a job that is over. */
#define OPEN ((u64)1 << 32)
#define INSIDE(s) ((u32)(s))
#define EPOCH(s) ((s) >> 33)
enum {
  LINGER_LEAST = 200000,  /* ns: how long a thread without work looks out for the next loop; waking a sleeping one takes 10 to 100 us */
  LINGER_MOST = 3000000,  /* the same while loops follow one another closely */
  PATIENT = 20000,        /* ns: a thread that waits longer lets others have its processor in between */
  FAN = 2             /* sleeping workers woken by the caller, and by each woken worker in turn */
};

static struct {
  _Alignas(64) u64 state;        /* epoch, OPEN, number of workers inside */
  u32 asleep;                    /* workers waiting for `work` */
  u32 caller_asleep;
  _Alignas(64) i64 next;         /* first chunk that nobody has claimed */
  _Alignas(64) i64 n, chunks;    /* the job; constant while it is open */
  CyParFn fn;
  void* ctx;
  CyHeap* heap;
  i64 failed;                    /* lowest chunk that raised an exception */
  CyParcel* error;               /* NULL when that was a chunk of the caller */
  u32 busy;
  i64 workers;                   /* 0 until the first loop */
  i64 linger;                    /* ns: a worker looks out for the next job no longer than this */
  Mutex lock;
  Cond work, idle;
} pool = { .linger = LINGER_MOST, .lock = MUTEX_INIT, .work = COND_INIT, .idle = COND_INIT };

i64 cy_par_chunks(i64 n) { return n <= 0 ? 0 : MIN(n, 256); }

static inline void run_chunk(CyParFn fn, void* ctx, i64 n, i64 chunks, i64 k) {
  if (SIGNALLED()) cy_signal_answer(); /* an exception ends the loop as one of this chunk */
  i64 size = n / chunks, extra = n % chunks, lo = k * size + MIN(k, extra);
  fn(ctx, lo, lo + size + (k < extra), k);
}
/* Chunks are claimed in ascending order: when one fails, every lower one has been claimed and will be completed. */
static inline i64 claim(void) {
  i64 k = __atomic_fetch_add(&pool.next, 1, __ATOMIC_RELAXED);
  return k < pool.chunks && k < PEEK(&pool.failed) ? k : -1;
}
static CY_COLD void chunk_failed(i64 k, CyParcel* error) {
  mutex_lock(&pool.lock);
  if (k < pool.failed) {
    CyParcel* old = pool.error;
    pool.error = error;
    error = old;
    __atomic_store_n(&pool.failed, k, __ATOMIC_RELAXED);
  }
  mutex_unlock(&pool.lock);
  parcel_free(error);
}
/* Runs chunks until none is left; the exception that ended it early, raised by chunk *at, or NULL. */
static __attribute__((noinline)) CyExc* pool_work(i64* at) {
  CyHandler h;
  if (!CY_TRY(h)) return h.exc;
  while ((*at = claim()) >= 0) run_chunk(pool.fn, pool.ctx, pool.n, pool.chunks, *at);
  CY_POP(h);
  return NULL;
}
static inline bool joinable(u64 s, u64 seen) { return (s & OPEN) && EPOCH(s) != seen; }

static void wake_workers(i64 most) {
  mutex_lock(&pool.lock); /* a worker that was about to sleep now does, and gets the signal */
  mutex_unlock(&pool.lock);
  for (i64 i = 0; i < most; i++) cond_signal(&pool.work);
}
static bool pool_threads(i64 first);
/* One round of waiting for a word to change; `begin` is 0 before the first one. False when it has taken `most` ns. */
static inline bool wait_round(u32* round, i64* begin, i64 most) {
  cpu_relax();
  if (++*round % 32) return true;
  const i64 t = cys_time_ns();
  if (!*begin) *begin = t;
  if (t - *begin > PATIENT) give_way();
  return t - *begin <= most;
}

THREAD_FN(pool_thread, arg) {
  i64 id = (i64)(intptr_t)arg;
  if (2 * id + 2 < pool.workers) pool_threads(2 * id + 2);
  cy_thread_init(__builtin_frame_address(0));
  i64 linger = LINGER_LEAST, most = LINGER_MOST;
  for (u64 seen = 0;;) {
    u64 s = LOAD(&pool.state);
    bool slept = false;
    i64 begin = 0;
    for (u32 i = 0; !joinable(s, seen) && wait_round(&i, &begin, MIN(linger, most)); ) s = LOAD(&pool.state);
    if (!joinable(s, seen)) {
      slept = true;
      mutex_lock(&pool.lock);
      __atomic_add_fetch(&pool.asleep, 1, __ATOMIC_SEQ_CST);
      while (!joinable(s = __atomic_load_n(&pool.state, __ATOMIC_SEQ_CST), seen)) cond_wait(&pool.work, &pool.lock, FOREVER);
      __atomic_sub_fetch(&pool.asleep, 1, __ATOMIC_SEQ_CST);
      mutex_unlock(&pool.lock);
      const i64 gap = cys_time_ns() - begin; /* would it have been better to stay awake? */
      linger = gap < LINGER_MOST ? MIN(2 * gap, LINGER_MOST) : LINGER_LEAST;
    }
    if (!__atomic_compare_exchange_n(&pool.state, &s, s + 1, false, __ATOMIC_ACQ_REL, __ATOMIC_RELAXED)) continue;
    seen = EPOCH(s);
    most = PEEK(&pool.linger);
    if (slept && PEEK(&pool.asleep) && PEEK(&pool.next) < pool.chunks) wake_workers(FAN); /* spreads like a tree */
    set_loop_heap(pool.heap);
    i64 k;
    CyExc* e = pool_work(&k);
    if (e) chunk_failed(k, pack_exc(e));
    set_loop_heap(NULL);
    cy_heap_reset();
    s = __atomic_sub_fetch(&pool.state, 1, __ATOMIC_SEQ_CST);
    if (!(s & OPEN) && !INSIDE(s) && __atomic_load_n(&pool.caller_asleep, __ATOMIC_SEQ_CST)) {
      mutex_lock(&pool.lock);
      cond_signal(&pool.idle);
      mutex_unlock(&pool.lock);
    }
  }
  return 0;
}
/* Starts workers `first` and `first` + 1; each of them starts two more, so the first loop is not held up by all of them. */
static bool pool_threads(i64 first) {
  bool ok = false;
  for (i64 id = first; id < MIN(first + 2, pool.workers); id++) ok |= thread_start(pool_thread, (void*)(intptr_t)id);
  return ok;
}

static bool pool_take(void) { return !PEEK(&pool.busy) && !__atomic_exchange_n(&pool.busy, 1, __ATOMIC_ACQUIRE); }
/* Lets the workers in: each one that comes takes chunks of `fn` until none is left; up to `helpers` of them are useful. The first job starts `threads`
   workers. The caller holds the pool, see pool_take(), and calls pool_close() later. */
static void pool_open(i64 n, i64 chunks, CyParFn fn, void* ctx, i64 threads, i64 helpers) {
  pool.n = n; pool.chunks = chunks; pool.fn = fn; pool.ctx = ctx;
  pool.heap = cy_th.heap;
  pool.failed = INT64_MAX;
  pool.error = NULL;
  __atomic_store_n(&pool.next, 0, __ATOMIC_RELAXED);
  __atomic_store_n(&pool.state, (EPOCH(PEEK(&pool.state)) + 1) << 33 | OPEN, __ATOMIC_SEQ_CST);
  if (!pool.workers) {
    __atomic_store_n(&pool.workers, threads, __ATOMIC_RELAXED); /* threads that do not hold the pool look at it, too */
    pool_threads(0);
  } else {
    u32 asleep = __atomic_load_n(&pool.asleep, __ATOMIC_SEQ_CST);
    if (asleep) wake_workers(MIN(MIN(FAN, asleep), helpers));
  }
}
static u64 pool_shut(void) { return __atomic_and_fetch(&pool.state, ~OPEN, __ATOMIC_SEQ_CST); }
/* Waits for the workers that have entered. */
static void pool_close(void) {
  u64 s = pool_shut();
  i64 begin = 0;
  for (u32 i = 0; INSIDE(s) && wait_round(&i, &begin, LINGER_MOST); ) s = LOAD(&pool.state);
  if (INSIDE(s)) {
    mutex_lock(&pool.lock);
    __atomic_store_n(&pool.caller_asleep, 1, __ATOMIC_SEQ_CST);
    while (INSIDE(__atomic_load_n(&pool.state, __ATOMIC_SEQ_CST))) cond_wait(&pool.idle, &pool.lock, FOREVER);
    __atomic_store_n(&pool.caller_asleep, 0, __ATOMIC_RELAXED);
    mutex_unlock(&pool.lock);
  }
}

/* What the loop does is right either way, only slower: nobody would see why. One loop of the source may stand in several places of the C code (a generic function, `finally`). */
typedef struct Said { struct Said* next; const char* file; i32 line, col; } Said;
static Said* said_loops;
static bool said_before(const CyLoc* loc) {
  bool before = false;
  mutex_lock(&pool.lock);
  for (Said* s = said_loops; s && !before; s = s->next) before = s->line == loc->line && s->col == loc->col && !strcmp(s->file, loc->file);
  Said* s = before ? NULL : malloc(sizeof *s);
  if (s) {
    *s = (Said){ said_loops, loc->file, loc->line, loc->col };
    said_loops = s;
  }
  mutex_unlock(&pool.lock);
  return before;
}
static bool notes_off(void) {
  char off[8] = "";
#ifdef _WIN32
  GetEnvironmentVariableA("CYPRA_NOTES", off, sizeof off); /* getenv does not see what os.environ changes */
#else
  const char* set = cy_getenv("CYPRA_NOTES");
  if (set) snprintf(off, sizeof off, "%s", set);
#endif
  return !strcmp(off, "off");
}
void cys_note(CyS text) { /* a note for the one who wrote the program, once */
  static u8 said;
  if (!cy_s_size(text) || notes_off() || __atomic_exchange_n(&said, 1, __ATOMIC_RELAXED)) return;
  fprintf(stderr, "%.*s\n", (int)cy_s_size(text), (const char*)CY_S_DATA(text));
}
void cy_in_order(u8* said, const CyLoc* loc, i64 n, const char* list, const char* holder) {
  const bool full = cy_th.reach_full;
  cy_th.reach_full = false;
  /* with one round, one thread or inside of another loop it would stay on one core anyway */
  if (__atomic_load_n(said, __ATOMIC_RELAXED) || n < 2 || loop_heap() || cy_cpu_count() == 1) return;
  if (__atomic_exchange_n(said, 1, __ATOMIC_RELAXED) || notes_off() || said_before(loc)) return;
  if (!list) {
    fprintf(stderr, "%s:%d: note: this parallel loop runs in order on one core: it goes from a negative number beyond 0, so two rounds may write the same element\nhint: begin at 0, or make two loops of it\n", loc->file, (int)loc->line);
  } else if (full) {
    fprintf(stderr, "%s:%d: note: this parallel loop runs in order on one core: %s may be %s; there are too many objects to look at all of them\nhint: copy what the loop needs into a list before it\n",
      loc->file, (int)loc->line, list, holder);
  } else {
    fprintf(stderr, "%s:%d: note: this parallel loop runs in order on one core: %s is %s\nhint: write into a list of its own, and store that after the loop\n", loc->file, (int)loc->line, list, holder);
  }
}

void cy_parallel_here(i64 n, CyParFn fn, void* ctx) {
  const i64 chunks = cy_par_chunks(n);
  for (i64 k = 0; k < chunks; k++) run_chunk(fn, ctx, n, chunks, k);
}
void cy_parallel_for(i64 n, CyParFn fn, void* ctx) {
  const i64 chunks = cy_par_chunks(n), threads = cy_cpu_count();
  /* Inside another loop, or while another thread uses the pool, this thread does all the work. */
  bool alone = chunks <= 1 || threads == 1 || loop_heap() || !pool_take();
  if (!alone && !set_loop_heap(cy_th.heap)) {
    __atomic_store_n(&pool.busy, 0, __ATOMIC_RELEASE);
    alone = true;
  }
  if (alone) {
    for (i64 k = 0; k < chunks; k++) run_chunk(fn, ctx, n, chunks, k);
    return;
  }
  pool_open(n, chunks, fn, ctx, threads - 1, chunks - 1);

  i64 at;
  CyExc* mine = pool_work(&at);
  if (mine) chunk_failed(at, NULL);

  pool_close();
  set_loop_heap(NULL);
  i64 failed = pool.failed;
  CyParcel* error = pool.error;
  __atomic_store_n(&pool.busy, 0, __ATOMIC_RELEASE);
  if (CY_LIKELY(failed == INT64_MAX)) {
    if (SIGNALLED()) cy_signal_answer(); /* it came while this thread waited for the others */
    return;
  }
  if (mine && at == failed) cy_throw(mine, NULL);
  if (!error) fail_lost(NULL);
  cy_throw((CyExc*)(void*)cy_unpack(error), NULL);
}

#include "cores_rt.h" /* loops that run on all cores by themselves */
#endif
