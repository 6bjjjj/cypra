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
#include <stdlib.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <errno.h>
#include <pthread.h>
#include <time.h>
#ifdef __APPLE__
#include <dlfcn.h>
#endif
#endif

extern void* cy_alloc_final(size_t size, u32 tid); /* gc.c: cy_alloc for types with a finalizer */
extern i64 cys_time_ns(void);                      /* os.c: monotonic clock */
extern i64 cys_cpu_count(bool all);                /* os.c: processors that this process may use */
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
  const char* set = getenv("CYPRA_THREADS");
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
  size_t alloc;  /* bytes to allocate, header included */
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
    c->alloc = c->copied = sizeof(CyObj) + (size_t)n;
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
/* Copies the graph into the current heap; the parcel stays as it is, so several threads may do this at once. */
static CyObj* parcel_copy(const CyParcel* p) {
  if (!p->count) return (CyObj*)(uintptr_t)p->fixed;
  /* First everything is allocated, reachable through `made`; then it is filled, without any chance of a collection. */
  char* few[32];
  char** made = few;
  if (p->count > 32) made = (char**)((char*)cy_alloc(8 + (size_t)p->count * sizeof(char*), CY_T_PTRS) + 8);
  u32 n = 0;
  FOR_CELLS(p, c) {
    const CyType* t = &cy_types[c->h.tid];
    made[n++] = t->finalize ? cy_alloc_final(c->alloc, c->h.tid)
                : t->kind == CY_RECORD ? cy_alloc(c->alloc, c->h.tid) : alloc_buffer(c->alloc, c->h.tid);
    KEEP(made);
  }
  n = 0;
  FOR_CELLS(p, c) {
    const CyType* t = &cy_types[c->h.tid];
    char* o = made[n++];
    memcpy(o + sizeof(CyObj), (const char*)(&c->h + 1), c->copied - sizeof(CyObj));
    ((CyObj*)(void*)o)->flags = c->h.flags;
    if (t->nptrs) FOR_FIELDS(o, c->copied, t, f, text, {
      CyS s = CY_S_NONE;
      memcpy(&s, f, text ? sizeof s : sizeof s.a);
      if (text ? !cy_s_short(s) && s.b & CY_S_ROOM : s.a & 1) {
        s.a = (u64)(uintptr_t)(made[s.a >> 4] + (s.a & 8));
        s.b &= ~CY_S_ROOM;
        memcpy(f, &s, text ? sizeof s : sizeof s.a);
      }
    });
    if (t->clone) t->clone(o, &c->h);
  }
  return (CyObj*)(void*)made[0];
}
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
