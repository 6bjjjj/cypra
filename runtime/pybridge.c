/* Python bridge, see pybridge.h. CPython is a shared library found and loaded at run time: no headers, no import library.
   Python objects are opaque pointers here. The only layouts used are those of Py_buffer and PyMethodDef, which are public,
   part of the stable ABI and the same in every version since 3.3. Meant for CPython 3.8 and newer, 64 bits.

   References.  The finalizer of a box runs in the middle of an allocation, where Python code must not run (dropping a reference
     may run any code, and the interrupted function may hold references taken from a dead box). It only queues the reference;
     the next creation of a box releases what is queued. So a borrowed reference stays valid until the next box is made.
   Callbacks.  A Python callable around a Cypra function holds a capsule; the capsule holds a slot of the array cy_py_keep, which
     the collector knows. Every Cypra exception ends in the trampoline and goes on as a Python exception, which carries the
     original in the same way.
   Output.  sys.stdout and sys.stderr are replaced by streams that write into Cypra's own buffer, so the order is always right. */
#ifndef _WIN32
#define _GNU_SOURCE
#endif
#include "pybridge.h"
#include "internal.h"
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <psapi.h>
#else
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

extern void* cy_alloc_final(size_t size, u32 tid); /* gc.c */

/* Keeps a box reachable up to this point: its object is in use although nobody needs the box itself any more. */
#define KEEP(p) __asm__ volatile("" : : "r"(p) : "memory")
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))

/* ------------------------------------------------------------------ the interface of CPython */

typedef struct PyBuf {  /* Py_buffer */
  void *buf, *obj;
  i64 len, itemsize;
  int readonly, ndim;
  const char* format;
  i64 *shape, *strides, *suboffsets;
  void* internal;
} PyBuf;
enum { BUF_SIMPLE = 0, BUF_RECORDS_RO = 0x1C /* strides and format */ };

typedef void* (*PyFastFn)(void* self, void* const* args, i64 n, void* names);
typedef struct PyDef { const char* name; PyFastFn fn; int flags; const char* doc; } PyDef; /* PyMethodDef */
enum { METH_FASTCALL_KEYWORDS = 0x82, FILE_INPUT = 257, EVAL_INPUT = 258 };
#define VECTOR_OFFSET ((size_t)1 << 63) /* the callee may use the slot in front of the arguments */

/* F(needed, result, name, parameters); functions that are not needed may be missing in some version */
#define PY_FUNCTIONS(F) \
  F(1, void, Py_InitializeEx, (int)) F(1, int, Py_FinalizeEx, (void)) F(1, const char*, Py_GetVersion, (void)) \
  F(0, void, Py_SetProgramName, (const wchar_t*)) F(0, wchar_t*, Py_DecodeLocale, (const char*, size_t*)) \
  F(0, void*, PyInitConfig_Create, (void)) F(0, int, PyInitConfig_SetInt, (void*, const char*, i64)) \
  F(0, int, PyInitConfig_SetStr, (void*, const char*, const char*)) F(0, int, PyInitConfig_GetError, (void*, const char**)) \
  F(0, int, Py_InitializeFromInitConfig, (void*)) \
  F(1, void, Py_IncRef, (void*)) F(1, void, Py_DecRef, (void*)) \
  F(1, void*, PyEval_SaveThread, (void)) F(1, void, PyEval_RestoreThread, (void*)) \
  F(1, void*, Py_CompileString, (const char*, const char*, int)) F(1, void*, PyEval_EvalCode, (void*, void*, void*)) \
  F(1, void*, PyImport_ImportModule, (const char*)) F(1, void*, PyImport_GetModuleDict, (void)) \
  F(1, void*, PyModule_GetDict, (void*)) F(1, void*, PyEval_GetFrame, (void)) \
  F(1, void*, PyErr_Occurred, (void)) F(1, void, PyErr_Clear, (void)) F(1, int, PyErr_ExceptionMatches, (void*)) \
  F(1, void, PyErr_SetString, (void*, const char*)) F(1, void, PyErr_SetObject, (void*, void*)) F(1, void*, PyErr_NoMemory, (void)) \
  F(1, void, PyErr_WriteUnraisable, (void*)) \
  F(0, void*, PyErr_GetRaisedException, (void)) F(0, void, PyErr_SetRaisedException, (void*)) \
  F(0, void, PyErr_Fetch, (void**, void**, void**)) F(0, void, PyErr_NormalizeException, (void**, void**, void**)) \
  F(0, void, PyErr_Restore, (void*, void*, void*)) \
  F(1, int, PyException_SetTraceback, (void*, void*)) F(1, void*, PyException_GetTraceback, (void*)) \
  F(1, void*, PyObject_GetAttr, (void*, void*)) F(1, int, PyObject_SetAttr, (void*, void*, void*)) \
  F(1, void*, PyObject_GetAttrString, (void*, const char*)) F(1, int, PyObject_SetAttrString, (void*, const char*, void*)) \
  F(1, void*, PyObject_GetItem, (void*, void*)) F(1, int, PyObject_SetItem, (void*, void*, void*)) \
  F(1, int, PyObject_DelItem, (void*, void*)) \
  F(1, void*, PyObject_Call, (void*, void*, void*)) \
  F(0, void*, PyObject_Vectorcall, (void*, void* const*, size_t, void*)) \
  F(0, void*, PyObject_VectorcallMethod, (void*, void* const*, size_t, void*)) \
  F(1, void*, PyObject_RichCompare, (void*, void*, int)) F(1, int, PyObject_IsTrue, (void*)) F(1, i64, PyObject_Size, (void*)) \
  F(1, i64, PyObject_Hash, (void*)) F(1, void*, PyObject_GetIter, (void*)) F(1, void*, PyIter_Next, (void*)) \
  F(1, int, PyIter_Check, (void*)) \
  F(1, void*, PyObject_Str, (void*)) F(1, void*, PyObject_Repr, (void*)) F(1, void*, PyObject_Format, (void*, void*)) \
  F(1, unsigned long, PyType_GetFlags, (void*)) F(1, void*, PyObject_Type, (void*)) \
  F(1, int, PyObject_IsInstance, (void*, void*)) F(1, int, PyObject_IsSubclass, (void*, void*)) \
  F(1, int, PySequence_Contains, (void*, void*)) F(1, void*, PySequence_Tuple, (void*)) \
  F(1, void*, PyNumber_Add, (void*, void*)) F(1, void*, PyNumber_InPlaceAdd, (void*, void*)) \
  F(1, void*, PyNumber_Subtract, (void*, void*)) F(1, void*, PyNumber_InPlaceSubtract, (void*, void*)) \
  F(1, void*, PyNumber_Multiply, (void*, void*)) F(1, void*, PyNumber_InPlaceMultiply, (void*, void*)) \
  F(1, void*, PyNumber_TrueDivide, (void*, void*)) F(1, void*, PyNumber_InPlaceTrueDivide, (void*, void*)) \
  F(1, void*, PyNumber_FloorDivide, (void*, void*)) F(1, void*, PyNumber_InPlaceFloorDivide, (void*, void*)) \
  F(1, void*, PyNumber_Remainder, (void*, void*)) F(1, void*, PyNumber_InPlaceRemainder, (void*, void*)) \
  F(1, void*, PyNumber_Power, (void*, void*, void*)) F(1, void*, PyNumber_InPlacePower, (void*, void*, void*)) \
  F(1, void*, PyNumber_MatrixMultiply, (void*, void*)) F(1, void*, PyNumber_InPlaceMatrixMultiply, (void*, void*)) \
  F(1, void*, PyNumber_And, (void*, void*)) F(1, void*, PyNumber_InPlaceAnd, (void*, void*)) \
  F(1, void*, PyNumber_Or, (void*, void*)) F(1, void*, PyNumber_InPlaceOr, (void*, void*)) \
  F(1, void*, PyNumber_Xor, (void*, void*)) F(1, void*, PyNumber_InPlaceXor, (void*, void*)) \
  F(1, void*, PyNumber_Lshift, (void*, void*)) F(1, void*, PyNumber_InPlaceLshift, (void*, void*)) \
  F(1, void*, PyNumber_Rshift, (void*, void*)) F(1, void*, PyNumber_InPlaceRshift, (void*, void*)) \
  F(1, void*, PyNumber_Negative, (void*)) F(1, void*, PyNumber_Positive, (void*)) F(1, void*, PyNumber_Invert, (void*)) \
  F(1, void*, PyNumber_Absolute, (void*)) F(1, void*, PyNumber_Index, (void*)) F(1, void*, PyNumber_Long, (void*)) \
  F(1, void*, PyNumber_Float, (void*)) \
  F(1, void*, PyLong_FromLongLong, (i64)) F(1, void*, PyLong_FromUnsignedLongLong, (u64)) \
  F(1, i64, PyLong_AsLongLongAndOverflow, (void*, int*)) F(1, u64, PyLong_AsUnsignedLongLong, (void*)) \
  F(1, void*, PyFloat_FromDouble, (f64)) F(1, f64, PyFloat_AsDouble, (void*)) \
  F(1, void*, PyUnicode_FromStringAndSize, (const char*, i64)) F(1, void*, PyUnicode_InternFromString, (const char*)) \
  F(1, void*, PyUnicode_DecodeUTF8, (const char*, i64, const char*)) F(1, const char*, PyUnicode_AsUTF8AndSize, (void*, i64*)) \
  F(1, void*, PyUnicode_AsEncodedString, (void*, const char*, const char*)) F(1, void*, PyUnicode_Join, (void*, void*)) \
  F(1, void*, PyBytes_FromStringAndSize, (const char*, i64)) F(1, int, PyBytes_AsStringAndSize, (void*, char**, i64*)) \
  F(1, void*, PyList_New, (i64)) F(1, int, PyList_SetItem, (void*, i64, void*)) \
  F(1, void*, PyTuple_New, (i64)) F(1, int, PyTuple_SetItem, (void*, i64, void*)) F(1, void*, PyTuple_GetItem, (void*, i64)) \
  F(1, i64, PyTuple_Size, (void*)) \
  F(1, void*, PyDict_New, (void)) F(1, int, PyDict_SetItem, (void*, void*, void*)) F(1, i64, PyDict_Size, (void*)) \
  F(1, int, PyDict_Next, (void*, i64*, void**, void**)) F(1, int, PyDict_Update, (void*, void*)) \
  F(1, void*, PyDict_GetItemWithError, (void*, void*)) F(1, int, PyDict_DelItem, (void*, void*)) \
  F(1, void*, PySet_New, (void*)) F(1, int, PySet_Add, (void*, void*)) F(1, void*, PySlice_New, (void*, void*, void*)) \
  F(1, int, PyObject_GetBuffer, (void*, PyBuf*, int)) F(1, void, PyBuffer_Release, (PyBuf*)) \
  F(1, int, PyBuffer_ToContiguous, (void*, PyBuf*, i64, char)) \
  F(1, void*, PyCapsule_New, (void*, const char*, void (*)(void*))) F(1, void*, PyCapsule_GetPointer, (void*, const char*)) \
  F(1, void*, PyCFunction_NewEx, (PyDef*, void*, void*))

#define PY_TYPES(D) D(PyLong_Type) D(PyFloat_Type) D(PyBool_Type) D(PyUnicode_Type) D(PyBytes_Type) D(PyList_Type) D(PyTuple_Type) \
  D(PyDict_Type) D(PySet_Type) D(PyType_Type) D(PyModule_Type) D(PyFunction_Type) D(PyMethod_Type) D(PyCFunction_Type) D(PyMethodDescr_Type) \
  D(_Py_NoneStruct) D(_Py_TrueStruct) D(_Py_FalseStruct)
#define PY_EXCEPTIONS(D) D(BaseException) D(Exception) D(ValueError) D(IndexError) D(KeyError) D(TypeError) D(ZeroDivisionError) \
  D(OverflowError) D(OSError) D(FileNotFoundError) D(RuntimeError) D(NotImplementedError) D(AssertionError) D(MemoryError) D(EOFError) \
  D(StopIteration) D(SystemExit) D(KeyboardInterrupt) D(AttributeError) D(ModuleNotFoundError)

static struct {
#define F(needed, result, name, params) result (*name) params;
  PY_FUNCTIONS(F)
#undef F
#define D(name) void* name;
  PY_TYPES(D)
#undef D
#define D(name) void* E_##name; /* the variable PyExc_name; its value while Python runs */
  PY_EXCEPTIONS(D)
#undef D
  int* Py_UTF8Mode;
} py;

typedef struct Symbol { const char* name; u32 offset; bool needed; } Symbol;
static const Symbol symbols[] = {
#define F(needed, result, name, params) { #name, offsetof(__typeof__(py), name), needed },
  PY_FUNCTIONS(F)
#undef F
#define D(name) { #name, offsetof(__typeof__(py), name), true },
  PY_TYPES(D)
#undef D
#define D(name) { "PyExc_" #name, offsetof(__typeof__(py), E_##name), true },
  PY_EXCEPTIONS(D)
#undef D
  { "Py_UTF8Mode", offsetof(__typeof__(py), Py_UTF8Mode), false }
};

/* ------------------------------------------------------------------ state */

static enum { COLD, RUNNING, ENDING, CLOSED } state; /* ENDING: the Cypra side is gone, Python still finalizes */
static int minor;                       /* 12 for Python 3.12 */
static i32 depth;                       /* Cypra functions that Python is calling right now */
static void *builtins, *numpy_bool;     /* dict of the module; type numpy.bool_ once seen */
static void *fn_globals, *fn_locals;    /* the functions of the module: without a frame they return None or fail, as the version likes */
static CyPy fixed[3];                   /* boxes of None, True and False: never allocated, never released */
static char trouble[1400];              /* why Python could not be started */
void* cy_py_keep;

#ifdef _WIN32
static DWORD home_thread;
static inline bool here(void) { return GetCurrentThreadId() == home_thread; }
static void set_here(void) { home_thread = GetCurrentThreadId(); }
#else
static pthread_t home_thread;
static inline bool here(void) { return pthread_equal(pthread_self(), home_thread); }
static void set_here(void) { home_thread = pthread_self(); }
#endif

static CY_COLD void start(const CyLoc* loc);
/* For functions that can be the first use of Python */
static inline void ready(const CyLoc* loc) { if (CY_UNLIKELY(state == COLD)) start(loc); }

/* ------------------------------------------------------------------ boxes and memory */

static void** queue;                    /* references of dead boxes */
static size_t queued, queue_cap;
static i32 held;                        /* conversions of a borrowed reference that are running right now: its box may be in the queue */
static i32 releasing;                   /* how often release_queue() is active */
static i32 credit;                      /* boxes to create before tend() looks at the clock again */

void cy_py_finalize(void* box) {
  void* o = ((CyPy*)box)->o;
  if (!o || state == CLOSED || !here()) return;
  if (queued == queue_cap) {
    size_t n = queue_cap ? queue_cap * 2 : 256;
    void** q = realloc(queue, n * sizeof *q);
    if (!q) return; /* the object leaks */
    queue = q;
    queue_cap = n;
  }
  queue[queued++] = o;
  ((CyPy*)box)->o = NULL;
  credit = 0;
}

/* Releasing may run Python code, which may call Cypra functions, which may get here again; not too often, for the sake of the stack. */
static void release_queue(void) {
  if (held || releasing > 50) return;
  releasing++;
  while (queued) py.Py_DecRef(queue[--queued]);
  releasing--;
  if (queue_cap > 1 << 16 && !releasing) { free(queue); queue = NULL; queue_cap = 0; }
}

/* A small box may keep a huge array alive, and the collector does not know. So the memory of the whole process is watched: when it
   has grown a lot since the last look after a collection, collect. Looking costs about as much as five boxes; it is done when a
   tenth of a millisecond has passed since the last time, and every few boxes while memory grows. */
#if defined(__x86_64__)
static inline u64 ticks(void) { return __builtin_ia32_rdtsc(); }
static u64 ticks_per_ms(void) { return 3000000; } /* about */
#elif defined(__aarch64__)
static inline u64 ticks(void) { u64 t; __asm__ volatile("mrs %0, cntvct_el0" : "=r"(t)); return t; }
static u64 ticks_per_ms(void) { u64 f; __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(f)); return f / 1000 + 1; }
#endif

static struct { u64 looked, pause, yielded; i64 base, last, limit, most; } mem;
enum { MEM_STEP = 8 << 20, MEM_LIMIT = 96 << 20 };

static i64 private_memory(void) { /* 0 when unknown */
#ifdef _WIN32
  PROCESS_MEMORY_COUNTERS c;
  return K32GetProcessMemoryInfo(GetCurrentProcess(), &c, sizeof c) ? (i64)c.PagefileUsage : 0;
#else
  static int fd = -2;
  if (fd == -2) fd = open("/proc/self/statm", O_RDONLY | O_CLOEXEC);
  char text[128];
  ssize_t n = fd < 0 ? 0 : pread(fd, text, sizeof text - 1, 0);
  if (n <= 0) return 0;
  text[n] = 0;
  long long total, resident;
  return sscanf(text, "%lld %lld", &total, &resident) == 2 ? (i64)resident * sysconf(_SC_PAGESIZE) : 0;
#endif
}
static i64 physical_memory(void) {
#ifdef _WIN32
  MEMORYSTATUSEX m = { .dwLength = sizeof m };
  return GlobalMemoryStatusEx(&m) ? (i64)m.ullTotalPhys : (i64)8 << 30;
#else
  return (i64)sysconf(_SC_PHYS_PAGES) * sysconf(_SC_PAGESIZE);
#endif
}
static void mem_reset(void) {
  mem.base = mem.last = private_memory();
  mem.limit = MIN(MAX(mem.base / 2, MEM_LIMIT), MAX(mem.most, MEM_LIMIT));
}

static void sweep_dead(void);
static CY_COLD void look_at_memory(u64 now) {
  if (now - mem.yielded > 5 * ticks_per_ms()) { /* a loop that never runs Python code would starve Python's other threads */
    py.PyEval_RestoreThread(py.PyEval_SaveThread());
    mem.yielded = now;
  }
  i64 m = private_memory();
  mem.pause = m > mem.last + MEM_STEP ? 0 : MIN(2 * mem.pause + ticks_per_ms() / 1000, ticks_per_ms() / 10);
  mem.last = m;
  if (m < mem.base) mem.base = m;
  if (m - mem.base > mem.limit) {
    cy_gc_collect();
    release_queue();
    mem_reset();
  }
  mem.looked = ticks();
}
static __attribute__((noinline)) void tend(void) {
  release_queue();
  sweep_dead();
  u64 now = ticks();
  if (now - mem.looked >= mem.pause) look_at_memory(now);
  credit = 3;
}

static inline __attribute__((always_inline)) CyPy* new_box(void* ref) { /* takes the reference, which is not NULL */
  if (CY_UNLIKELY(--credit < 0)) tend();
  CyPy* b = cy_alloc_final(sizeof *b, CY_T_PY);
  b->o = ref;
  return b;
}
static inline __attribute__((always_inline)) CyPy* box(void* ref) { /* the same for a result, which is often None, True or False */
  for (int i = 0; i < 3; i++) if (ref == fixed[i].o) { py.Py_DecRef(ref); return &fixed[i]; }
  return new_box(ref);
}
static inline CyPy* result(void* ref, const CyLoc* loc) {
  if (CY_UNLIKELY(!ref)) cy_py_fail(loc);
  return box(ref);
}
CyPy* cy_py_box(void* new_ref, const CyLoc* loc) { return result(new_ref, loc); }
void* cy_py_ref(CyPy* b); /* not in pybridge.h yet: a new reference to the object of a box, without the box that gen.h makes for it now */
void* cy_py_ref(CyPy* b) { py.Py_IncRef(b->o); return b->o; }
CyPy* cy_py_wrap(void* borrowed) { py.Py_IncRef(borrowed); return new_box(borrowed); } /* never shared: gen.h takes the reference out of it */
void cy_py_drop(CyPy* b) {
  if ((size_t)((char*)b - (char*)fixed) < sizeof fixed) return;
  void* o = b->o;
  b->o = NULL;
  py.Py_DecRef(o);
}

/* ------------------------------------------------------------------ small helpers */

static void* new_ref(void* o) { py.Py_IncRef(o); return o; }
static void* made(void* ref) { if (CY_UNLIKELY(!ref)) cy_py_fail(NULL); return ref; }
static CY_COLD void* intern(CyPyName* n) { return n->ref = made(py.PyUnicode_InternFromString(n->text)); }
static inline void* name_of(CyPyName* n) { return CY_LIKELY(n->ref != NULL) ? n->ref : intern(n); }
static bool is_a(void* o, void* type) {
  int r = py.PyObject_IsInstance(o, type);
  if (r < 0) py.PyErr_Clear();
  return r > 0;
}
/* The attribute, or NULL without an error */
static void* attr_or_null(void* o, const char* name) {
  void* r = py.PyObject_GetAttrString(o, name);
  if (!r) py.PyErr_Clear();
  return r;
}
static void* call(void* f, i64 n, void* const* args) { /* borrowed arguments */
  void* t = py.PyTuple_New(n);
  if (!t) return NULL;
  for (i64 i = 0; i < n; i++) py.PyTuple_SetItem(t, i, new_ref(args[i]));
  void* r = py.PyObject_Call(f, t, NULL);
  py.Py_DecRef(t);
  return r;
}
#define CALL(f, ...) call(f, sizeof((void*[]){ __VA_ARGS__ }) / sizeof(void*), (void*[]){ __VA_ARGS__ })

/* The built-in type that the type of o is or derives from, by the flags of the type. Unlike isinstance() this runs no code of the
   object, and an object whose __class__ says something else (a Mock with a spec) does not pass for what it is not. */
enum { KIND_INT = 1 << 24, KIND_LIST = 1 << 25, KIND_TUPLE = 1 << 26, KIND_BYTES = 1 << 27, KIND_STR = 1 << 28, KIND_DICT = 1 << 29,
       KIND_EXCEPTION = 1 << 30 };
#define KIND_TYPE (1ul << 31)
static void* type_of(void* o) { void* t = py.PyObject_Type(o); py.Py_DecRef(t); return t; } /* borrowed: o keeps it alive */
static bool is_kind(void* o, unsigned long kinds) { return py.PyType_GetFlags(type_of(o)) & kinds; }

static bool is_class_of_python(void* type) { return py.PyType_GetFlags(type) & 1 << 9; } /* Py_TPFLAGS_HEAPTYPE: made by a class statement */

/* The text of a Python str, None (without an error) when o is something else. Halves of surrogate pairs become U+FFFD. */
static CyS text_of(void* o) {
  i64 n;
  const char* p = py.PyUnicode_AsUTF8AndSize(o, &n);
  if (CY_LIKELY(p != NULL)) return cy_str_new(p, n);
  py.PyErr_Clear();
  if (!is_kind(o, KIND_STR)) return CY_S_NONE;
  /* through UTF-16, which joins the halves of a pair */
  void *raw = py.PyUnicode_AsEncodedString(o, "utf-16-le", "surrogatepass"), *decode = raw ? py.PyObject_GetAttrString(raw, "decode") : NULL;
  void *enc = py.PyUnicode_InternFromString("utf-16-le"), *how = py.PyUnicode_InternFromString("replace");
  void* clean = decode && enc && how ? CALL(decode, enc, how) : NULL;
  p = clean ? py.PyUnicode_AsUTF8AndSize(clean, &n) : NULL;
  CyS s = p ? cy_str_new(p, n) : CY_S_LIT("?");
  if (!p) py.PyErr_Clear();
  py.Py_DecRef(raw); py.Py_DecRef(decode); py.Py_DecRef(enc); py.Py_DecRef(how); py.Py_DecRef(clean);
  return s;
}
/* str(o), whatever happens */
static CyS describe(void* o) {
  void* s = py.PyObject_Str(o);
  if (!s) py.PyErr_Clear();
  CyS t = s ? text_of(s) : CY_S_NONE;
  py.Py_DecRef(s);
  if (!cy_s_has(t)) { /* a built-in RecursionError where str() itself is one call too many */
    void* type = type_of(o);
    void* args = py.PyType_GetFlags(type) & KIND_EXCEPTION && !is_class_of_python(type) ? attr_or_null(o, "args") : NULL;
    if (args && py.PyTuple_Size(args) == 1) t = text_of(py.PyTuple_GetItem(args, 0));
    py.PyErr_Clear();
    py.Py_DecRef(args);
  }
  return cy_s_has(t) ? t : CY_S_LIT("<str() failed>");
}
static CyS text_attr(void* o, const char* name) { /* None when it does not exist or is no str */
  void* v = attr_or_null(o, name);
  CyS s = v ? text_of(v) : CY_S_NONE;
  py.Py_DecRef(v);
  return s;
}
static bool str_is(CyS s, const char* z) { return cy_s_has(s) && cy_s_size(s) == (i64)strlen(z) && !memcmp(CY_S_DATA(s), z, (size_t)cy_s_size(s)); }

/* ------------------------------------------------------------------ Cypra objects that Python refers to */

#define CAPSULE "cypra"
typedef struct Held { struct Held* next; u32 slot; bool foreign; /* an exception that Python raised first */ } Held;
static u32 *free_slots, nfree, nslots;
static Held* dead;                      /* released by other Python threads; the slots belong to this one */

static void** kept(u32 slot) { return (void**)(void*)((char*)cy_py_keep + sizeof(CyObj)) + slot; }
static u32 keep(void* obj) { /* may raise MemoryError */
  if (!nfree) {
    u32 n = nslots ? nslots * 2 : 64;
    size_t size = sizeof(CyObj) + (size_t)n * sizeof(void*);
    u32* f = realloc(free_slots, n * sizeof *f);
    if (!f) cy_raise(CY_E_MEMORY, NULL, "out of memory");
    free_slots = f;
    cy_py_keep = nslots ? cy_grow(cy_py_keep, sizeof(CyObj) + (size_t)nslots * sizeof(void*), size) : cy_alloc(size, CY_T_PTRS);
    while (nfree < n - nslots) { f[nfree] = n - 1 - nfree; nfree++; }
    nslots = n;
  }
  u32 slot = free_slots[--nfree];
  *kept(slot) = obj;
  return slot;
}
static void let_go(Held* h) {
  if (cy_py_keep) { *kept(h->slot) = NULL; free_slots[nfree++] = h->slot; }
  free(h);
}
static void on_capsule_death(void* capsule) {
  Held* h = py.PyCapsule_GetPointer(capsule, CAPSULE);
  if (!h) return;
  if (here()) { let_go(h); return; }
  h->next = __atomic_load_n(&dead, __ATOMIC_RELAXED);
  while (!__atomic_compare_exchange_n(&dead, &h->next, h, true, __ATOMIC_RELEASE, __ATOMIC_RELAXED)) {}
}
static void sweep_dead(void) {
  if (CY_LIKELY(!__atomic_load_n(&dead, __ATOMIC_RELAXED))) return;
  for (Held *h = __atomic_exchange_n(&dead, NULL, __ATOMIC_ACQUIRE), *next; h; h = next) { next = h->next; let_go(h); }
}

/* ------------------------------------------------------------------ errors */

#define ORIGIN "__cypra_exception__"     /* attribute of a Python exception: the capsule of the Cypra exception it stands for */
static bool any_origin;
typedef struct Exit { CyExc base; i64 code, kind; } Exit; /* class SystemExit in std/prelude.cyp: _status, _kind */

/* While Python calls Cypra functions, exceptions that came from Python are kept, so that one that leaves the function goes on as the
   same Python object. The Cypra object of pins[i] lives because the Python one refers to it. */
static struct { CyExc* cypra; void* py; } pins[16];
static u32 npins, next_pin;

static void* take_error(void) { /* the pending exception as an instance; NULL when there is none */
  if (py.PyErr_GetRaisedException) return py.PyErr_GetRaisedException();
  void *type = NULL, *e = NULL, *tb = NULL;
  py.PyErr_Fetch(&type, &e, &tb);
  if (!type) return NULL;
  py.PyErr_NormalizeException(&type, &e, &tb);
  if (tb && e) py.PyException_SetTraceback(e, tb);
  py.Py_DecRef(type);
  py.Py_DecRef(tb);
  return e;
}
static void put_error(void* e) { /* takes the reference */
  if (py.PyErr_SetRaisedException) { py.PyErr_SetRaisedException(e); return; }
  void* tb = py.PyException_GetTraceback(e); /* first: the arguments of a call are evaluated in any order */
  py.PyErr_Restore(py.PyObject_Type(e), e, tb);
}

static CyExc* origin_of(void* e, bool* foreign) {
  if (!any_origin) return NULL;
  void* c = attr_or_null(e, ORIGIN);
  Held* h = c ? py.PyCapsule_GetPointer(c, CAPSULE) : NULL;
  if (c && !h) py.PyErr_Clear();
  CyExc* x = h ? *kept(h->slot) : NULL;
  *foreign = h && h->foreign;
  py.Py_DecRef(c);
  return x;
}
static bool set_origin(void* e, CyExc* x, bool foreign) {
  u32 slot = keep(x);
  Held* h = malloc(sizeof *h);
  if (!h) { *kept(slot) = NULL; free_slots[nfree++] = slot; return false; }
  h->slot = slot;
  h->foreign = foreign;
  any_origin = true;
  void* c = py.PyCapsule_New(h, CAPSULE, on_capsule_death);
  if (!c) let_go(h);
  bool ok = c && !py.PyObject_SetAttrString(e, ORIGIN, c);
  if (!ok) py.PyErr_Clear();
  py.Py_DecRef(c);
  return ok;
}
static void unpin(void) {
  if (!npins) return;
  void* e = take_error(); /* releasing objects must not see it */
  while (npins) { npins--; py.Py_DecRef(pins[npins].py); }
  next_pin = 0;
  if (e) put_error(e);
}
static void pin(void* e, CyExc* x) {
  u32 i = next_pin++ % 16;
  void* old = i < npins ? pins[i].py : NULL;
  if (i == npins) npins++;
  pins[i].cypra = x;
  pins[i].py = new_ref(e);
  py.Py_DecRef(old);
}

/* The exception that left Python last, for `except module.Error as e`. The Python object is not marked: when Python raises it again
   that is a new exception for Cypra. */
static struct { CyExc* cypra; void* py; u32 slot; } last;
static void forget_last(void) {
  void* e = last.py;
  if (!e) return;
  last.py = NULL;
  last.cypra = NULL;
  *kept(last.slot) = NULL;
  free_slots[nfree++] = last.slot;
  py.Py_DecRef(e);
}
static void remember_last(void* e, CyExc* x) { /* no error is pending */
  new_ref(e); /* first: e may be the last one */
  forget_last();
  forget_last(); /* the first one may have run code that raised another */
  last.slot = keep(x);
  last.py = e;
  last.cypra = x;
}

/* An exception lives on in `last` or `pins` after the program has caught it. The functions that it went through have ended; their variables
   must go, as they do in Python after the except block: open files (which Windows does not delete), locks, big arrays. The line numbers
   stay. Not in generators: one that is only suspended would be closed. */
static void* cleared;                   /* the newest traceback that this was done to: an exception that goes on only gets new ones in front */
static void clear_frames(void* e) { /* borrowed; no error is pending */
  static void* names[7];
  static const char* const texts[] = { "tb_frame", "tb_next", "f_code", "co_flags", "clear", "__cause__", "__context__" };
  enum { FRAME, NEXT, CODE, FLAGS, CLEAR, CAUSE, CONTEXT };
  for (int i = 0; i < 7; i++) if (!names[i] && !(names[i] = py.PyUnicode_InternFromString(texts[i]))) { py.PyErr_Clear(); return; }
#define GET(o, name) ((o) ? py.PyObject_GetAttr(o, names[name]) : NULL)
  void *link = new_ref(e), *newest = py.PyException_GetTraceback(e);
  bool known = false;
  for (int links = 0, others = 0; links < 30 && link && link != py._Py_NoneStruct; links++) {
    void* tb = py.PyException_GetTraceback(link);
    while (tb && tb != py._Py_NoneStruct) {
      if (tb == cleared) known = true;
      if (known || (links && ++others > 300)) break;
      int over;
      void *frame = GET(tb, FRAME), *code = GET(frame, CODE), *flags = GET(code, FLAGS), *next = GET(tb, NEXT);
      if (flags && !(py.PyLong_AsLongLongAndOverflow(flags, &over) & 0x2A0 /* generator, coroutine, asynchronous generator */)) {
        void *clear = GET(frame, CLEAR), *r = clear ? call(clear, 0, NULL) : NULL; /* RuntimeError: it is still running */
        py.PyErr_Clear();
        py.Py_DecRef(clear);
        py.Py_DecRef(r);
      }
      py.PyErr_Clear();
      py.Py_DecRef(frame); py.Py_DecRef(code); py.Py_DecRef(flags); py.Py_DecRef(tb);
      tb = next;
    }
    py.Py_DecRef(tb);
    if (known) break;
    void* next = GET(link, CAUSE);
    if (!next || next == py._Py_NoneStruct) { py.PyErr_Clear(); py.Py_DecRef(next); next = GET(link, CONTEXT); }
    if (!next) py.PyErr_Clear();
    py.Py_DecRef(link);
    link = next;
  }
#undef GET
  py.Py_DecRef(link);
  void* old = cleared;
  cleared = newest;
  py.Py_DecRef(old);
}

/* Python's classes that have a namesake in Cypra */
static const struct { u32 offset; CyExcKind kind; } same_name[] = {
#define E(name, kind) { offsetof(__typeof__(py), E_##name), kind }
  E(Exception, CY_E_EXCEPTION), E(ValueError, CY_E_VALUE), E(IndexError, CY_E_INDEX), E(KeyError, CY_E_KEY), E(TypeError, CY_E_TYPE),
  E(ZeroDivisionError, CY_E_ZERODIV), E(OverflowError, CY_E_OVERFLOW), E(OSError, CY_E_OS), E(FileNotFoundError, CY_E_FILENOTFOUND),
  E(RuntimeError, CY_E_RUNTIME), E(AssertionError, CY_E_ASSERT), E(MemoryError, CY_E_MEMORY), E(EOFError, CY_E_EOF),
  E(StopIteration, CY_E_STOPITER), E(SystemExit, CY_E_EXIT), E(KeyboardInterrupt, CY_E_INTERRUPT)
#undef E
};
enum { NSAME = sizeof same_name / sizeof *same_name };
static void* class_at(u32 i) { void* c; memcpy(&c, (char*)&py + same_name[i].offset, sizeof c); return c; }

static u32 not_implemented_tid(void) { /* a class of the prelude, which has no fixed number; 0 when the program does not have it */
  static u32 found = ~0u;
  if (found == ~0u) {
    found = 0;
    for (u32 t = CY_T_USER; t < cy_type_count && !found; t++)
      if (cy_types[t].parent && cy_types[t].parent == cy_exc_tid[CY_E_RUNTIME] && cy_types[t].size == sizeof(CyExc) &&
          !strcmp(cy_types[t].name, "NotImplementedError")) found = t;
  }
  return found;
}

/* The Cypra class for a Python exception type: the first class of its MRO that has a namesake, else PythonError. */
static u32 cypra_class(void* type, bool* exact) {
  void* mro = attr_or_null(type, "__mro__");
  i64 n = mro ? py.PyTuple_Size(mro) : 0;
  u32 tid = 0;
  for (i64 i = 0; i < n && !tid; i++) {
    void* c = py.PyTuple_GetItem(mro, i);
    *exact = c == type;
    if (c == py.E_NotImplementedError) tid = not_implemented_tid();
    for (u32 k = 1; k < NSAME && !tid; k++) if (c == class_at(k)) tid = cy_exc_tid[same_name[k].kind];
  }
  py.PyErr_Clear();
  py.Py_DecRef(mro);
  if (!tid) *exact = false;
  return tid ? tid : cy_py_error_tid ? cy_py_error_tid : cy_exc_tid[CY_E_RUNTIME];
}

/* The class as a traceback shows it: "json.decoder.JSONDecodeError" */
static void put_class(CySB* sb, void* type) {
  CyS module = text_attr(type, "__module__"), name = text_attr(type, "__qualname__");
  if (cy_s_has(module) && !str_is(module, "builtins") && !str_is(module, "__main__")) { cy_sb_str(sb, module); cy_sb_lit(sb, ".", 1); }
  if (cy_s_has(name)) cy_sb_str(sb, name);
}

/* For a missing library: the command that installs it */
static void put_install_hint(CySB* sb, void* e) {
  static const struct { const char *module, *package; } known[] = {
    { "PIL", "pillow" }, { "cv2", "opencv-python" }, { "sklearn", "scikit-learn" }, { "skimage", "scikit-image" }, { "yaml", "pyyaml" },
    { "bs4", "beautifulsoup4" }, { "dateutil", "python-dateutil" }, { "Crypto", "pycryptodome" }, { "serial", "pyserial" },
    { "dotenv", "python-dotenv" }, { "docx", "python-docx" }, { "pptx", "python-pptx" }, { "fitz", "pymupdf" }, { "jwt", "pyjwt" },
    { "win32api", "pywin32" }, { "win32com", "pywin32" }, { "usb", "pyusb" }, { "zmq", "pyzmq" }, { "OpenGL", "pyopengl" } };
  CyS name = text_attr(e, "name");
  if (!cy_s_truth(name) || memchr(CY_S_DATA(name), '.', (size_t)cy_s_size(name))) return; /* its package exists */
  void* sys = py.PyImport_ImportModule("sys");
  CyS exe = sys ? text_attr(sys, "executable") : CY_S_NONE;
  if (!sys) py.PyErr_Clear();
  py.Py_DecRef(sys);
  if (!cy_s_truth(exe)) exe = CY_S_LIT("python");
  bool quote = memchr(CY_S_DATA(exe), ' ', (size_t)cy_s_size(exe)) != NULL;
  cy_sb_lit(sb, "\nhint: install it with: ", 24);
  if (quote) cy_sb_lit(sb, "\"", 1);
  cy_sb_str(sb, exe);
  if (quote) cy_sb_lit(sb, "\"", 1);
  cy_sb_lit(sb, " -m pip install ", 16);
  for (size_t i = 0; i < sizeof known / sizeof *known; i++)
    if (str_is(name, known[i].module)) { cy_sb_lit(sb, known[i].package, (i64)strlen(known[i].package)); return; }
  cy_sb_str(sb, name);
}

/* What Python itself would print. Costs nothing when no Python code was running. */
static CyS traceback_of(void* type, void* e, CyS message) {
  void *tb = py.PyException_GetTraceback(e), *text = NULL;
  while (tb) { /* leaves out the functions of the bridge itself */
    void *frame = attr_or_null(tb, "tb_frame"), *code = frame ? attr_or_null(frame, "f_code") : NULL;
    bool ours = code && str_is(text_attr(code, "co_filename"), "<cypra>");
    py.Py_DecRef(frame);
    py.Py_DecRef(code);
    if (!ours) break;
    void* next = attr_or_null(tb, "tb_next");
    py.Py_DecRef(tb);
    if (next == py._Py_NoneStruct) { py.Py_DecRef(next); next = NULL; }
    tb = next;
  }
  if (tb) {
    void *m = py.PyImport_ImportModule("traceback"), *f = m ? py.PyObject_GetAttrString(m, "format_exception") : NULL;
    void *lines = f ? CALL(f, type, e, tb) : NULL, *none = py.PyUnicode_FromStringAndSize("", 0);
    text = lines && none ? py.PyUnicode_Join(none, lines) : NULL;
    if (!text) py.PyErr_Clear();
    py.Py_DecRef(m); py.Py_DecRef(f); py.Py_DecRef(lines); py.Py_DecRef(none); py.Py_DecRef(tb);
  }
  CyS s = text ? text_of(text) : CY_S_NONE;
  py.Py_DecRef(text);
  return cy_s_has(s) ? cy_str_strip(s, CY_S_NONE, 2) : message;
}

static void write_stderr(const char* p, i64 n) { /* after everything that was printed before */
  cy_out_flush();
#ifdef _WIN32
  HANDLE h = GetStdHandle(STD_ERROR_HANDLE);
  for (DWORD done; n > 0 && WriteFile(h, p, (DWORD)MIN(n, 1 << 20), &done, NULL) && done; p += done, n -= done) {}
#else
  for (ssize_t done; n > 0 && (done = write(2, p, (size_t)n)) > 0; p += done, n -= done) {}
#endif
}

/* SystemExit ends the program as exit() does: by an exception, so that finally blocks run. THE RULE: it is the same exception on both sides. What was given
   to sys.exit() arrives as SystemExit.__init__ in std/prelude.cyp has it, and its text is printed by cy_uncaught(), which means: only when nobody catches it. */
enum { EXIT_NONE, EXIT_INT, EXIT_BOOL, EXIT_TEXT, EXIT_FLOAT, EXIT_OTHER };
static void exit_from_python(void* e, Exit* x) {
  void* c = attr_or_null(e, "code");
  x->base.message = CY_S_EMPTY;
  if (c && c != py._Py_NoneStruct) {
    int over = 0;
    x->kind = c == py._Py_TrueStruct || c == py._Py_FalseStruct ? EXIT_BOOL : is_kind(c, KIND_INT) ? EXIT_INT : is_kind(c, KIND_STR) ? EXIT_TEXT : type_of(c) == py.PyFloat_Type ? EXIT_FLOAT : EXIT_OTHER;
    x->code = x->kind == EXIT_BOOL ? c == py._Py_TrueStruct : x->kind == EXIT_INT ? py.PyLong_AsLongLongAndOverflow(c, &over) : 1;
    if (over) x->code = -1;
    x->base.message = describe(c);
  }
  py.Py_DecRef(c);
}
/* What the program gave to exit(), as an object of Python; NULL: nothing, or None */
static void* exit_to_python(const Exit* x) {
  const CyS s = x->base.message;
  switch (x->kind) {
    case EXIT_NONE: return x->code ? py.PyLong_FromLongLong(x->code) : NULL;
    case EXIT_INT: return py.PyLong_FromLongLong(x->code);
    case EXIT_BOOL: return new_ref(x->code ? py._Py_TrueStruct : py._Py_FalseStruct);
    case EXIT_FLOAT: return py.PyFloat_FromDouble(strtod(cy_cstr(s), NULL));
    default: return py.PyUnicode_DecodeUTF8(CY_S_DATA(s), cy_s_size(s), "replace");
  }
}

void cy_py_fail(const CyLoc* loc) {
  void* e = take_error();
  if (!e) cy_raise(CY_E_RUNTIME, loc, "a Python function failed without raising an exception");
  bool foreign;
  CyExc* x = origin_of(e, &foreign);
  if (x) { /* it went through a Cypra function that Python called */
    if (depth || foreign) clear_frames(e);
    if (depth) pin(e, x);
    else if (foreign) {
      if (py.PyObject_SetAttrString(e, ORIGIN, NULL)) py.PyErr_Clear(); /* Python may raise it again elsewhere */
      remember_last(e, x);
    }
    py.Py_DecRef(e);
    cy_throw(x, NULL);
  }
  void* type = py.PyObject_Type(e);
  if (py.PyObject_IsSubclass(type, py.E_SystemExit) > 0) {
    const u32 tid = cy_exc_tid[CY_E_EXIT];
    x = cy_alloc(cy_types[tid].size, tid);
    exit_from_python(e, (Exit*)(void*)x);
  } else {
    bool exact = false;
    u32 tid = cypra_class(type, &exact);
    CyS text = describe(e);
    if (!exact) {
      CySB sb;
      cy_sb_init(&sb);
      put_class(&sb, type);
      if (cy_s_truth(text)) cy_sb_lit(&sb, ": ", 2);
      cy_sb_str(&sb, text);
      if (is_a(e, py.E_ModuleNotFoundError)) put_install_hint(&sb, e);
      text = cy_sb_finish(&sb);
    }
    x = cy_alloc(cy_types[tid].size, tid);
    x->message = text;
    if (tid == cy_py_error_tid) {
      CyS kind = text_attr(type, "__name__");
      ((CyPyExc*)(void*)x)->kind = cy_s_has(kind) ? kind : CY_S_EMPTY;
      ((CyPyExc*)(void*)x)->traceback = traceback_of(type, e, text);
    }
  }
  x->loc = loc;
  py.PyErr_Clear();
  clear_frames(e);
  if (!depth) remember_last(e, x);
  else if (set_origin(e, x, true)) pin(e, x);
  else remember_last(e, x); /* an exception that takes no attributes */
  py.PyErr_Clear();
  py.Py_DecRef(type);
  py.Py_DecRef(e);
  cy_throw(x, loc);
}

/* The other direction: makes x the pending Python error. Called where a longjmp would cross Python's frames. */
static void raise_in_python(CyExc* x) {
  for (u32 i = 0; i < npins; i++) if (pins[i].cypra == x) { put_error(new_ref(pins[i].py)); return; }
  if (last.py && last.cypra == x) { put_error(new_ref(last.py)); return; }
  CyHandler h;
  if (!CY_TRY(h)) { if (!py.PyErr_Occurred()) py.PyErr_NoMemory(); return; }
  void *type = py.E_Exception, *arg = NULL;
  u32 tid = x->h.tid, t = tid, k;
  if (cy_isinstance(x, cy_exc_tid[CY_E_EXIT])) { type = py.E_SystemExit; arg = exit_to_python((const Exit*)(const void*)x); }
  else {
    for (; t; t = cy_types[t].parent) {
      if (t == not_implemented_tid()) { type = py.E_NotImplementedError; break; }
      if (t == cy_py_error_tid) { type = py.E_RuntimeError; break; }
      for (k = 0; k < NSAME && cy_exc_tid[same_name[k].kind] != t; k++) {}
      if (k < NSAME) { type = class_at(k); break; }
    }
    CySB sb;
    cy_sb_init(&sb);
    if (t != tid) { cy_sb_lit(&sb, cy_types[tid].name, (i64)strlen(cy_types[tid].name)); if (cy_s_truth(x->message)) cy_sb_lit(&sb, ": ", 2); }
    if (cy_s_has(x->message)) cy_sb_str(&sb, x->message);
    /* the message of a KeyError is the key as repr() shows it, and str() of Python's KeyError applies repr() again */
    if (type == py.E_KeyError && t == tid && sb.len >= 2 && sb.p[0] == '\'' && sb.p[sb.len - 1] == '\'' && !memchr(sb.p, '\\', (size_t)sb.len))
      arg = py.PyUnicode_DecodeUTF8(sb.p + 1, sb.len - 2, "replace");
    else arg = sb.len || type == py.E_KeyError ? py.PyUnicode_DecodeUTF8(sb.p, sb.len, "replace") : NULL;
  }
  void* e = arg ? CALL(type, arg) : py.PyErr_Occurred() ? NULL : call(type, 0, NULL);
  py.Py_DecRef(arg);
  if (e) {
    set_origin(e, x, false);
    py.PyErr_SetObject(type, e);
    py.Py_DecRef(e);
  }
  CY_POP(h);
}

CyPy* cy_py_exception(CyExc* x, const CyLoc* loc) {
  ready(loc);
  raise_in_python(x);
  return cy_py_box(take_error(), loc);
}

bool cy_py_caught(CyExc* x, const char* name) {
  void* e = last.cypra == x ? last.py : NULL;
  for (u32 i = 0; i < npins && !e; i++) if (pins[i].cypra == x) e = pins[i].py;
  if (!e || state != RUNNING) return false;
  void *m = py.PyImport_ImportModule("builtins"), *c = m ? attr_or_null(m, name) : NULL;
  bool yes = c && is_a(e, c);
  py.PyErr_Clear();
  py.Py_DecRef(m); py.Py_DecRef(c);
  return yes;
}

void cy_py_raise(CyPy* o, const CyLoc* loc) {
  void *e = o->o, *type = py.PyObject_Type(e);
  bool foreign = false;
  if (origin_of(e, &foreign) && foreign && py.PyObject_SetAttrString(e, ORIGIN, NULL)) py.PyErr_Clear(); /* this is a new exception */
  if (type && py.PyObject_IsSubclass(type, py.E_BaseException) > 0) py.PyErr_SetObject(type, e);
  else { /* a class, called without arguments; everything else is a TypeError */
    py.PyErr_Clear();
    const bool class = is_kind(e, KIND_TYPE) && py.PyObject_IsSubclass(e, py.E_BaseException) > 0;
    py.PyErr_Clear();
    void *made = class ? call(e, 0, NULL) : NULL, *its = made ? py.PyObject_Type(made) : NULL;
    if (its && py.PyObject_IsSubclass(its, py.E_BaseException) > 0) py.PyErr_SetObject(its, made); /* __new__ may return anything */
    else if (made || !class) py.PyErr_SetString(py.E_TypeError, "exceptions must derive from BaseException");
    py.Py_DecRef(its);
    py.Py_DecRef(made);
  }
  KEEP(o);
  py.Py_DecRef(type);
  cy_py_fail(loc);
}

/* ------------------------------------------------------------------ callables around Cypra functions */

typedef struct Fn { Held held; CyPyThunk thunk; const CyLoc* loc; i32 nparams; PyDef def; char text[]; } Fn;

static CY_COLD void* refuse(void* type, const char* fmt, const char* name, i64 a, i64 b) {
  char text[400];
  snprintf(text, sizeof text, fmt, name, (long long)a, a == 1 ? "" : "s", (long long)b, b == 1 ? "was" : "were");
  py.PyErr_SetString(type, text);
  return NULL;
}
static void* trampoline(void* self, void* const* args, i64 n, void* names) {
  Fn* f = py.PyCapsule_GetPointer(self, CAPSULE);
  if (CY_UNLIKELY(!f)) return NULL;
  if (CY_UNLIKELY(!here())) return refuse(py.E_RuntimeError, "%.200s() is a Cypra function: it can only be called from the main thread", f->def.name, 0, 0);
  if (CY_UNLIKELY(state != RUNNING)) return refuse(py.E_RuntimeError, "%.200s() is a Cypra function, and the Cypra program has ended", f->def.name, 0, 0);
  if (CY_UNLIKELY(names && py.PyTuple_Size(names) > 0)) return refuse(py.E_TypeError, "%.200s() takes no keyword arguments", f->def.name, 0, 0);
  if (CY_UNLIKELY(n != f->nparams)) return refuse(py.E_TypeError, "%.200s() takes %lld positional argument%s but %lld %s given", f->def.name, f->nparams, n);
  void* closure = *kept(f->held.slot);
  CyHandler h;
  void* volatile r = NULL; /* volatile: a longjmp may come back here */
  depth++;
  if (CY_LIKELY(CY_TRY(h))) { r = f->thunk(closure, args, f->loc); CY_POP(h); }
  else raise_in_python(h.exc);
  KEEP(closure);
  if (--depth == 0) unpin();
  return r;
}

void* cy_py_from_fn(void* closure, CyPyThunk thunk, i32 nparams, const char* name, const CyLoc* loc) {
  ready(loc);
  sweep_dead();
  /* The documentation string of a C function starts with its signature: inspect.signature() works, which some libraries need. */
  size_t len = strlen(name), size = 2 * (len + 1) + (size_t)nparams * 14 + 20;
  u32 slot = keep(closure);
  Fn* f = malloc(sizeof *f + size);
  if (!f) { *kept(slot) = NULL; free_slots[nfree++] = slot; cy_raise(CY_E_MEMORY, loc, "out of memory"); }
  *f = (Fn){ .held = { NULL, slot }, .thunk = thunk, .loc = loc, .nparams = nparams };
  memcpy(f->text, name, len + 1);
  char *doc = f->text + len + 1, *d = doc + sprintf(doc, "%s(", name);
  for (i32 i = 0; i < nparams; i++) d += sprintf(d, "x%d, ", (int)i);
  strcpy(d, nparams ? "/)\n--\n\n" : ")\n--\n\n");
  f->def = (PyDef){ f->text, trampoline, METH_FASTCALL_KEYWORDS, doc };
  void* c = py.PyCapsule_New(f, CAPSULE, on_capsule_death);
  if (!c) { let_go(&f->held); cy_py_fail(loc); }
  void* r = py.PyCFunction_NewEx(&f->def, c, NULL);
  py.Py_DecRef(c);
  if (!r) cy_py_fail(loc);
  return r;
}

/* ------------------------------------------------------------------ operations */

CyPy* cy_py_import(const char* path, const CyLoc* loc) {
  ready(loc);
  if (!here()) cy_raise(CY_E_RUNTIME, loc, "Python can only be used from the thread that used it first");
  size_t n = strlen(path);
  char full[n + 1], part[n + 1];
  const char *p = path, *dot = strchr(p, '.');
  void* m = NULL;
  for (bool first = true; first || (m && dot); first = false) {
    if (!first) { p = dot + 1; dot = strchr(p, '.'); }
    const char* e = dot ? dot : path + n;
    snprintf(part, sizeof part, "%.*s", (int)(e - p), p);
    snprintf(full, sizeof full, "%.*s", (int)(e - path), path);
    if (first) { m = py.PyImport_ImportModule(full); continue; }
    void* next = py.PyObject_GetAttrString(m, part);
    if (!next && py.PyErr_ExceptionMatches(py.E_AttributeError)) { /* perhaps a module of the package that nobody has loaded yet */
      void *missing = take_error(), *package = attr_or_null(m, "__path__");
      bool unknown = !package;
      if (package && !(next = py.PyImport_ImportModule(full)) && py.PyErr_ExceptionMatches(py.E_ModuleNotFoundError)) {
        void* e2 = take_error();
        unknown = str_is(text_attr(e2, "name"), full);
        if (unknown) py.Py_DecRef(e2); else put_error(e2); /* otherwise the module exists, and something that it needs does not */
      }
      if (unknown) put_error(missing); else py.Py_DecRef(missing);
      py.Py_DecRef(package);
    }
    py.Py_DecRef(m);
    m = next;
  }
  return result(m, loc);
}

/* ---- calls.  Python code may look at the frame of its caller: DataFrame.query() reads its variables, warnings show its line, pandas
   counts the references it holds. So everything written in Python is called through a small Python function of the module __main__,
   such as "lambda _o, _0, _k0: _o.name(_0, key=_k0)". Functions written in C do not care, except for a few like eval(): those fail
   at once when there is no frame at all, and are called again from a line of __main__. */

/* The form of a call. The names are static objects, so their addresses tell them apart. */
typedef struct Shape {
  struct Shape* next;
  CyPyName* method;                     /* NULL: the first operand itself is called */
  i32 npos, nkw;
  void *names, *framed;                 /* tuple of the keywords, or NULL; the Python function */
  CyPyName* kw[];
} Shape;
static void* main_dict;                 /* of the module __main__ */

static void* make_lambda(const char* source) { /* NULL, without an error, when it cannot be written down */
  void *code = py.Py_CompileString(source, "<cypra>", EVAL_INPUT), *f = code ? py.PyEval_EvalCode(code, main_dict, main_dict) : NULL;
  if (!f) py.PyErr_Clear();
  py.Py_DecRef(code);
  return f;
}
static CY_COLD Shape* new_shape(Shape** list, CyPyName* method, i32 npos, CyPyName* const* kw, i32 nkw) {
  char part[32];
  CySB sb;
  cy_sb_init(&sb);
#define PART(...) cy_sb_lit(&sb, part, snprintf(part, sizeof part, __VA_ARGS__))
  PART("lambda _o");
  for (i32 i = 0; i < npos; i++) PART(", _%d", (int)i);
  for (i32 i = 0; i < nkw; i++) PART(", _k%d", (int)i);
  PART(method ? ": _o." : ": _o");
  if (method) cy_sb_lit(&sb, method->text, (i64)strlen(method->text));
  PART("(");
  for (i32 i = 0; i < npos; i++) PART("_%d, ", (int)i);
  for (i32 i = 0; i < nkw; i++) { cy_sb_lit(&sb, kw[i]->text, (i64)strlen(kw[i]->text)); PART("=_k%d, ", (int)i); }
  cy_sb_lit(&sb, ")", 2); /* with the final NUL */
#undef PART
  Shape* s = malloc(sizeof *s + (size_t)nkw * sizeof *kw);
  if (!s) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  *s = (Shape){ .next = *list, .method = method, .npos = npos, .nkw = nkw, .framed = make_lambda(sb.p) };
  if (nkw) {
    memcpy(s->kw, kw, (size_t)nkw * sizeof *kw);
    s->names = made(py.PyTuple_New(nkw));
    for (i32 i = 0; i < nkw; i++) py.PyTuple_SetItem(s->names, i, new_ref(name_of(kw[i])));
  }
  return *list = s;
}
static Shape* shape_of(CyPyName* method, i32 npos, CyPyName* const* kw, i32 nkw) {
  static Shape* shapes[512];
  u64 h = (u64)(uintptr_t)method / sizeof *method + (u64)npos * 67;
  for (i32 i = 0; i < nkw; i++) h = h * 31 + (u64)(uintptr_t)kw[i] / sizeof **kw;
  Shape** list = &shapes[(h ^ h >> 9) % 512];
  for (Shape* s = *list; s; s = s->next)
    if (s->method == method && s->npos == npos && s->nkw == nkw && (!nkw || !memcmp(s->kw, kw, (size_t)nkw * sizeof *kw))) return s;
  return new_shape(list, method, npos, kw, nkw);
}

/* Do operations on o run Python code? */
static bool is_python(void* o) {
  void* t = type_of(o);
  return is_class_of_python(t == py.PyType_Type ? o : t);
}
static bool is_python_function(void* f) {
  void* t = type_of(f);
  if (t == py.PyCFunction_Type || t == py.PyMethodDescr_Type) return false;
  return t == py.PyFunction_Type || t == py.PyMethod_Type || is_class_of_python(t == py.PyType_Type ? f : t);
}

static CY_COLD void* call_with_tuple(void* f, void* const* v, i32 npos, void* names) {
  void *args = made(py.PyTuple_New(npos)), *kwargs = NULL;
  for (i32 i = 0; i < npos; i++) py.PyTuple_SetItem(args, i, new_ref(v[i]));
  if (names) {
    kwargs = made(py.PyDict_New());
    for (i64 i = 0, n = py.PyTuple_Size(names); i < n; i++) py.PyDict_SetItem(kwargs, py.PyTuple_GetItem(names, i), v[npos + i]);
  }
  void* r = py.PyObject_Call(f, args, kwargs);
  py.Py_DecRef(args);
  py.Py_DecRef(kwargs);
  return r;
}
static inline void* vectorcall(void* f, void* const* v, i32 npos, void* names) { /* Python 3.8 has no such function; v[-1] exists */
  return CY_LIKELY(py.PyObject_Vectorcall != NULL) ? py.PyObject_Vectorcall(f, v, (size_t)npos | VECTOR_OFFSET, names) : call_with_tuple(f, v, npos, names);
}

static CY_COLD bool wants_frame(void) { /* was that why the call failed? Then the error is gone */
  static const char* const texts[] = { "call stack is not deep enough", "frame does not exist", "globals and locals cannot be NULL",
    "eval must be given globals and locals when called without a frame" };
  void* e = take_error();
  if (!e) return false;
  if (py.PyEval_GetFrame()) { put_error(e); return false; } /* there is one: Python code called the Cypra function that we are in */
  void* s = py.PyObject_Str(e);
  const char* p = s ? py.PyUnicode_AsUTF8AndSize(s, NULL) : NULL;
  bool yes = false;
  for (size_t i = 0; p && i < sizeof texts / sizeof *texts; i++) yes = yes || !strncmp(p, texts[i], strlen(texts[i]));
  py.PyErr_Clear();
  py.Py_DecRef(s);
  if (yes) py.Py_DecRef(e); else put_error(e);
  return yes;
}
static CY_COLD void* call_from_main(void* f, void* const* v, i32 npos, void* names) {
  static void* code;
  if (!code) code = made(py.Py_CompileString("globals().pop('_cypra_call')()", "<cypra>", EVAL_INPUT)); /* dir() must not see it */
  void *partial = made(py.PyImport_ImportModule("functools")), *make = made(py.PyObject_GetAttrString(partial, "partial"));
  const i64 n = npos + (names ? py.PyTuple_Size(names) : 0);
  void* all[n + 2];
  all[1] = f;
  for (i64 i = 0; i < n; i++) all[i + 2] = v[i];
  void *key = made(py.PyUnicode_InternFromString("_cypra_call")), *bound = vectorcall(make, all + 1, npos + 1, names), *r = NULL;
  if (bound && !py.PyDict_SetItem(main_dict, key, bound)) r = py.PyEval_EvalCode(code, main_dict, main_dict);
  void* e = r ? NULL : take_error();
  if (py.PyDict_DelItem(main_dict, key)) py.PyErr_Clear();
  if (e) put_error(e);
  py.Py_DecRef(partial); py.Py_DecRef(make); py.Py_DecRef(key); py.Py_DecRef(bound);
  return r;
}

/* A function written in C may use up this argument, or have it do something, before it notices that a frame is missing:
   list(map(eval, texts)). Then it cannot be called a second time, so it gets a frame at once. */
static bool runs_code(void* o) {
  void* t = type_of(o);
  if (t == py.PyLong_Type || t == py.PyUnicode_Type || t == py.PyFloat_Type || t == py.PyList_Type || t == py.PyDict_Type || t == py.PyTuple_Type) return false;
  return t == py.PyFunction_Type || t == py.PyMethod_Type || py.PyIter_Check(o);
}

/* o(a..., kw...) or o.method(a..., kw...) */
static inline __attribute__((always_inline))
void* invoke(CyPyName* method, void* o, CyPy* const* a, i32 npos, CyPyName* const* kw, i32 nkw, bool framed) {
  i32 n = npos + nkw;
  void *v[n + 2], *names = NULL, *r;
  v[1] = o;
  for (i32 i = 0; i < n; i++) v[i + 2] = a[i]->o;
  framed = framed || (o == py.PyType_Type && npos == 3); /* a new class finds its __module__ there */
  for (i32 i = 0; i < n && !framed; i++) framed = runs_code(v[i + 2]);
  if (CY_UNLIKELY(n == 0) && !method && (o == fn_globals || o == fn_locals) && !py.PyEval_GetFrame()) return call_from_main(o, v + 2, 0, NULL);
  Shape* s = framed || nkw ? shape_of(method, npos, kw, nkw) : NULL;
  if (s) names = s->names;
  if (framed && s->framed) r = vectorcall(s->framed, v + 1, n + 1, NULL);
  else if (!method) r = vectorcall(o, v + 2, npos, names);
  else if (CY_LIKELY(py.PyObject_VectorcallMethod != NULL))
    r = py.PyObject_VectorcallMethod(name_of(method), v + 1, (size_t)(npos + 1) | VECTOR_OFFSET, names);
  else {
    void* f = py.PyObject_GetAttr(o, name_of(method));
    r = f ? vectorcall(f, v + 2, npos, names) : NULL;
    py.Py_DecRef(f);
  }
  if (CY_UNLIKELY(!r) && wants_frame()) {
    void* f = method ? py.PyObject_GetAttr(o, name_of(method)) : new_ref(o);
    r = f ? call_from_main(f, v + 2, npos, names) : NULL;
    py.Py_DecRef(f);
  }
  KEEP(a); /* the array of the caller keeps the boxes of the arguments */
  return r;
}

CyPy* cy_py_call(CyPy* f, CyPy* const* a, i32 npos, CyPyName* const* kw, i32 nkw, const CyLoc* loc) {
  void* r = invoke(NULL, f->o, a, npos, kw, nkw, is_python_function(f->o));
  KEEP(f);
  return result(r, loc);
}
CyPy* cy_py_method(CyPy* o, CyPyName* n, CyPy* const* a, i32 npos, CyPyName* const* kw, i32 nkw, const CyLoc* loc) {
  void* r;
  if (type_of(o->o) == py.PyModule_Type) { /* any kind of function */
    void* f = py.PyObject_GetAttr(o->o, name_of(n));
    if (!f) cy_py_fail(loc);
    r = invoke(NULL, f, a, npos, kw, nkw, is_python_function(f));
    py.Py_DecRef(f);
  } else r = invoke(n, o->o, a, npos, kw, nkw, is_python(o->o));
  KEEP(o);
  return result(r, loc);
}
CyPy* cy_py_apply(CyPy* f, CyPy* args, CyPy* kwargs, const CyLoc* loc) {
  static void* star;
  if (!star) star = made(make_lambda("lambda _o, _a, _k: _o(*_a, **_k)"));
  void *t = py.PySequence_Tuple(args->o), *d = t ? py.PyDict_New() : NULL, *r = NULL;
  if (d && !(kwargs && py.PyDict_Update(d, kwargs->o))) {
    bool framed = is_python_function(f->o);
    for (i64 i = 0, n = py.PyTuple_Size(t); i < n && !framed; i++) framed = runs_code(py.PyTuple_GetItem(t, i));
    if (!framed) r = py.PyObject_Call(f->o, t, d);
    if (framed || (!r && wants_frame())) r = vectorcall(star, (void*[]){ NULL, f->o, t, d } + 1, 3, NULL);
  }
  KEEP(f); KEEP(args); KEEP(kwargs);
  py.Py_DecRef(t);
  py.Py_DecRef(d);
  return result(r, loc);
}
CyPy* cy_py_builtin(CyPyName* name, CyPy* const* a, i32 n, const CyLoc* loc) {
  ready(loc);
  void* f = py.PyDict_GetItemWithError(builtins, name_of(name));
  if (!f) {
    if (py.PyErr_Occurred()) cy_py_fail(loc);
    cy_raise(CY_E_RUNTIME, loc, "Python has no built-in function '%s'", name->text);
  }
  py.Py_IncRef(f); /* the call may replace it */
  void* r = invoke(NULL, f, a, n, NULL, 0, false);
  py.Py_DecRef(f);
  return result(r, loc);
}
/* operator.<name>(a...) in a frame, for objects whose class is written in Python */
static void* operate(void** cache, const char* name, CyPy* const* a, i32 n) {
  if (!*cache) {
    void* m = made(py.PyImport_ImportModule("operator"));
    *cache = made(py.PyObject_GetAttrString(m, name));
    py.Py_DecRef(m);
  }
  return invoke(NULL, *cache, a, n, NULL, 0, true);
}

CyPy* cy_py_attr(CyPy* o, CyPyName* n, const CyLoc* loc) {
  void* r = py.PyObject_GetAttr(o->o, name_of(n));
  if (CY_UNLIKELY(!r) && wants_frame()) { /* a property that looks at its caller */
    static void* get;
    if (!get) get = made(make_lambda("lambda _o, _n: getattr(_o, _n)"));
    r = vectorcall(get, (void*[]){ NULL, o->o, name_of(n) } + 1, 2, NULL);
  }
  KEEP(o);
  return result(r, loc);
}
void cy_py_set_attr(CyPy* o, CyPyName* n, CyPy* v, const CyLoc* loc) {
  int r = py.PyObject_SetAttr(o->o, name_of(n), v->o);
  KEEP(o); KEEP(v);
  if (r < 0) cy_py_fail(loc);
}
void cy_py_del_attr(CyPy* o, CyPyName* n, const CyLoc* loc) {
  int r = py.PyObject_SetAttr(o->o, name_of(n), NULL);
  KEEP(o);
  if (r < 0) cy_py_fail(loc);
}

CyPy* cy_py_index(CyPy* o, CyPy* k, const CyLoc* loc) {
  static void* f;
  void* r = is_python(o->o) ? operate(&f, "getitem", (CyPy*[]){ o, k }, 2) : py.PyObject_GetItem(o->o, k->o);
  KEEP(o); KEEP(k);
  return result(r, loc);
}
static void done(void* r, const CyLoc* loc) { if (!r) cy_py_fail(loc); py.Py_DecRef(r); }
void cy_py_set_index(CyPy* o, CyPy* k, CyPy* v, const CyLoc* loc) {
  static void* f;
  if (is_python(o->o)) { done(operate(&f, "setitem", (CyPy*[]){ o, k, v }, 3), loc); return; }
  int r = py.PyObject_SetItem(o->o, k->o, v->o);
  KEEP(o); KEEP(k); KEEP(v);
  if (r < 0) cy_py_fail(loc);
}
void cy_py_del_index(CyPy* o, CyPy* k, const CyLoc* loc) {
  static void* f;
  if (is_python(o->o)) { done(operate(&f, "delitem", (CyPy*[]){ o, k }, 2), loc); return; }
  int r = py.PyObject_DelItem(o->o, k->o);
  KEEP(o); KEEP(k);
  if (r < 0) cy_py_fail(loc);
}
CyPy* cy_py_slice(CyPy* lo, CyPy* hi, CyPy* step, const CyLoc* loc) {
  ready(loc);
  void* r = py.PySlice_New(lo ? lo->o : NULL, hi ? hi->o : NULL, step ? step->o : NULL);
  KEEP(lo); KEEP(hi); KEEP(step);
  return result(r, loc);
}

CyPy* cy_py_binary(i32 op, bool inplace, CyPy* a, CyPy* b, const CyLoc* loc) {
  static const char* const names[] = { "iadd", "isub", "imul", "itruediv", "ifloordiv", "imod", "ipow", "imatmul",
                                       "iand", "ior", "ixor", "ilshift", "irshift" };
  static void* functions[sizeof names / sizeof *names];
  void *x = a->o, *y = b->o, *r = NULL;
  if (inplace && is_python(x)) r = operate(&functions[op], names[op], (CyPy*[]){ a, b }, 2);
  else switch (op) {
#define OP(code, name) case code: r = inplace ? py.PyNumber_InPlace##name(x, y) : py.PyNumber_##name(x, y); break;
    OP(CY_PY_ADD, Add) OP(CY_PY_SUB, Subtract) OP(CY_PY_MUL, Multiply) OP(CY_PY_DIV, TrueDivide) OP(CY_PY_FLOORDIV, FloorDivide)
    OP(CY_PY_MOD, Remainder) OP(CY_PY_MATMUL, MatrixMultiply) OP(CY_PY_AND, And) OP(CY_PY_OR, Or) OP(CY_PY_XOR, Xor)
    OP(CY_PY_SHL, Lshift) OP(CY_PY_SHR, Rshift)
#undef OP
    case CY_PY_POW: r = (inplace ? py.PyNumber_InPlacePower : py.PyNumber_Power)(x, y, py._Py_NoneStruct); break;
  }
  KEEP(a); KEEP(b);
  return result(r, loc);
}
CyPy* cy_py_unary(i32 op, CyPy* a, const CyLoc* loc) {
  void* r = op == CY_PY_NEG ? py.PyNumber_Negative(a->o) : op == CY_PY_POS ? py.PyNumber_Positive(a->o)
          : op == CY_PY_INVERT ? py.PyNumber_Invert(a->o) : py.PyNumber_Absolute(a->o);
  KEEP(a);
  return result(r, loc);
}
CyPy* cy_py_compare(i32 op, CyPy* a, CyPy* b, const CyLoc* loc) {
  void* r = py.PyObject_RichCompare(a->o, b->o, op);
  KEEP(a); KEEP(b);
  return result(r, loc);
}
static bool truth(void* o, const CyLoc* loc) { /* borrowed */
  if (o == py._Py_TrueStruct) return true;
  if (o == py._Py_FalseStruct) return false;
  int r = py.PyObject_IsTrue(o);
  if (r < 0) cy_py_fail(loc);
  return r > 0;
}
/* Not PyObject_RichCompareBool: that says that a NaN equals itself. */
bool cy_py_test(i32 op, CyPy* a, CyPy* b, const CyLoc* loc) {
  void* r = py.PyObject_RichCompare(a->o, b->o, op);
  KEEP(a); KEEP(b);
  if (!r) cy_py_fail(loc);
  if (r == py._Py_TrueStruct || r == py._Py_FalseStruct) { py.Py_DecRef(r); return r == py._Py_TrueStruct; }
  int t = py.PyObject_IsTrue(r);
  py.Py_DecRef(r);
  if (t < 0) cy_py_fail(loc);
  return t > 0;
}
bool cy_py_truth(CyPy* o, const CyLoc* loc) { bool r = truth(o->o, loc); KEEP(o); return r; }
bool cy_py_is(CyPy* a, CyPy* b) { return a->o == b->o; }
bool cy_py_is_none(CyPy* o) { return o->o == py._Py_NoneStruct; }
bool cy_py_contains(CyPy* container, CyPy* x, const CyLoc* loc) {
  int r = py.PySequence_Contains(container->o, x->o);
  KEEP(container); KEEP(x);
  if (r < 0) cy_py_fail(loc);
  return r > 0;
}
i64 cy_py_len(CyPy* o, const CyLoc* loc) {
  i64 n = py.PyObject_Size(o->o);
  KEEP(o);
  if (n < 0) cy_py_fail(loc);
  return n;
}
u64 cy_py_hash(CyPy* o, const CyLoc* loc) { /* mixed: the hash of a small Python int is the number itself */
  i64 h = py.PyObject_Hash(o->o);
  KEEP(o);
  if (h == -1) cy_py_fail(loc);
  return cy_hash_i64(h);
}
CyPy* cy_py_iter(CyPy* o, const CyLoc* loc) {
  void* r = py.PyObject_GetIter(o->o);
  KEEP(o);
  return result(r, loc);
}
/* Iterators that call functions, for which a frame may matter: classes written in Python, map, filter, those of itertools ... */
static CY_COLD bool calls_functions(void* type) {
  static const char* const names[] = { "map", "filter", "zip", "enumerate", "reversed", "callable_iterator", "iterator" };
  if (is_class_of_python(type)) return true;
  if (str_is(text_attr(type, "__module__"), "itertools")) return true;
  CyS name = text_attr(type, "__name__");
  for (size_t i = 0; i < sizeof names / sizeof *names; i++) if (str_is(name, names[i])) return true;
  return false;
}
static bool next_wants_frame(void* it) {
  static struct { void* type; bool yes; } known[16];
  void* t = type_of(it);
  u64 h = (u64)(uintptr_t)t >> 4;
  __typeof__(*known)* k = &known[(h ^ h >> 8) % 16];
  if (CY_UNLIKELY(k->type != t)) {
    void* old = k->type;
    bool yes = calls_functions(t);
    k->type = new_ref(t); /* so that no other type gets this address */
    k->yes = yes;
    py.Py_DecRef(old);
  }
  return k->yes;
}
static CyPy the_end;                    /* the default value for next(): an object that nobody else has */
CyPy* cy_py_next(CyPy* it, const CyLoc* loc) {
  if (CY_UNLIKELY(!py.PyIter_Check(it->o))) { /* next() of something else */
    CyS t = cy_py_type_name(it);
    cy_raise(CY_E_TYPE, loc, "'%.*s' object is not an iterator", (int)cy_s_size(t), CY_S_DATA(t));
  }
  void* r;
  if (next_wants_frame(it->o)) {
    static void* next;
    if (!next) {
      the_end = (CyPy){ { CY_T_PY, 0 }, made(py.PyList_New(0)) };
      next = made(py.PyObject_GetAttrString(made(py.PyImport_ImportModule("builtins")), "next"));
    }
    r = invoke(NULL, next, (CyPy*[]){ it, &the_end }, 2, NULL, 0, true);
    if (r == the_end.o) { py.Py_DecRef(r); return NULL; }
  } else r = py.PyIter_Next(it->o);
  KEEP(it);
  if (CY_LIKELY(r != NULL)) return box(r);
  if (CY_UNLIKELY(py.PyErr_Occurred() != NULL)) cy_py_fail(loc);
  return NULL;
}
static CyS take_text(void* s, const CyLoc* loc) { /* the new reference s must be a str */
  if (!s) cy_py_fail(loc);
  CyS r = text_of(s);
  py.Py_DecRef(s);
  return r;
}
CY_TEXT_FN(cy_py_str, CY_V(CyPy*, o), CY_V(const CyLoc*, loc)) { void* s = py.PyObject_Str(o->o); KEEP(o); return take_text(s, loc); }
CY_TEXT_FN(cy_py_repr, CY_V(CyPy*, o), CY_V(const CyLoc*, loc)) { void* s = py.PyObject_Repr(o->o); KEEP(o); return take_text(s, loc); }
CY_TEXT_FN(cy_py_format, CY_V(CyPy*, o), CY_S(spec), CY_V(const CyLoc*, loc)) {
  void* f = cy_py_from_str(spec);
  void* s = py.PyObject_Format(o->o, f);
  KEEP(o);
  py.Py_DecRef(f);
  return take_text(s, loc);
}
static CyS type_name(void* o) {
  void* t = py.PyObject_Type(o);
  CyS s = text_attr(t, "__name__");
  py.Py_DecRef(t);
  return cy_s_has(s) ? s : CY_S_LIT("object");
}
CY_TEXT_FN(cy_py_type_name, CY_V(CyPy*, o)) { CyS s = type_name(o->o); KEEP(o); return s; }
bool cy_py_isinstance(CyPy* o, i32 kind) {
  void* const types[] = { py.PyLong_Type, py.PyFloat_Type, py.PyBool_Type, py.PyUnicode_Type, py.PyBytes_Type, py.PyList_Type,
                          py.PyTuple_Type, py.PyDict_Type, py.PySet_Type };
  bool r = is_a(o->o, types[kind]);
  KEEP(o);
  return r;
}
bool cy_py_isinstance_of(CyPy* o, CyPy* type, const CyLoc* loc) {
  int r = py.PyObject_IsInstance(o->o, type->o);
  KEEP(o); KEEP(type);
  if (r < 0) cy_py_fail(loc);
  return r > 0;
}

/* ------------------------------------------------------------------ Cypra to Python */

void* cy_py_none(void) { ready(NULL); return new_ref(py._Py_NoneStruct); }
void* cy_py_from_bool(bool v) { ready(NULL); return new_ref(v ? py._Py_TrueStruct : py._Py_FalseStruct); }
void* cy_py_from_int(i64 v) { ready(NULL); return made(py.PyLong_FromLongLong(v)); }
void* cy_py_from_uint(u64 v) { ready(NULL); return made(py.PyLong_FromUnsignedLongLong(v)); }
void* cy_py_from_float(f64 v) { ready(NULL); return made(py.PyFloat_FromDouble(v)); }
CY_FUNC_FN(void*, cy_py_from_str, CY_S(s)) {
  ready(NULL);
  void* r = py.PyUnicode_FromStringAndSize(CY_S_DATA(s), cy_s_size(s));
  if (CY_UNLIKELY(!r)) { py.PyErr_Clear(); r = py.PyUnicode_DecodeUTF8(CY_S_DATA(s), cy_s_size(s), "replace"); }
  KEEP(s.a);
  return made(r);
}
void* cy_py_from_bytes(CyListU8* b) {
  ready(NULL);
  void* r = py.PyBytes_FromStringAndSize(CY_LEN(b) ? (const char*)b->data : "", CY_LEN(b));
  KEEP(b);
  return made(r);
}
/* PyList_SetItem can only fail for a wrong index. */
void* cy_py_list_f64(const f64* v, i64 n) {
  void* l = cy_py_new_list(n);
  for (i64 i = 0; i < n; i++) py.PyList_SetItem(l, i, made(py.PyFloat_FromDouble(v[i])));
  KEEP(v);
  return l;
}
void* cy_py_list_i64(const i64* v, i64 n) {
  void* l = cy_py_new_list(n);
  for (i64 i = 0; i < n; i++) py.PyList_SetItem(l, i, made(py.PyLong_FromLongLong(v[i])));
  KEEP(v);
  return l;
}
void* cy_py_new_list(i64 n) { ready(NULL); return made(py.PyList_New(n)); }
void cy_py_list_put(void* list, i64 i, void* ref) { if (py.PyList_SetItem(list, i, ref)) cy_py_fail(NULL); }
void* cy_py_new_tuple(i64 n) { ready(NULL); return made(py.PyTuple_New(n)); }
void cy_py_tuple_put(void* tuple, i64 i, void* ref) { if (py.PyTuple_SetItem(tuple, i, ref)) cy_py_fail(NULL); }
void* cy_py_new_dict(void) { ready(NULL); return made(py.PyDict_New()); }
void cy_py_dict_put(void* dict, void* key, void* value) {
  int r = py.PyDict_SetItem(dict, key, value);
  py.Py_DecRef(key);
  py.Py_DecRef(value);
  if (CY_UNLIKELY(r)) cy_py_fail(NULL);
}
void* cy_py_new_set(void) { ready(NULL); return made(py.PySet_New(NULL)); }
void cy_py_set_put(void* set, void* ref) {
  int r = py.PySet_Add(set, ref);
  py.Py_DecRef(ref);
  if (CY_UNLIKELY(r)) cy_py_fail(NULL);
}

/* ------------------------------------------------------------------ Python to Cypra */

/* References that come in here are borrowed, perhaps from a box that nobody needs any more. When a method of the object calls a Cypra
   function, that must not release the object: for a short operation the queue waits, longer ones take a reference of their own. */
#define HOLDING(operation) ({ held++; __typeof__(operation) v_ = (operation); held--; v_; })

static CY_COLD CY_NORET void mismatch_owned(const char* want, void* o, const CyLoc* loc) { /* takes the reference */
  py.PyErr_Clear();
  CyS t = o == py._Py_NoneStruct ? CY_S_LIT("None") : type_name(o);
  py.Py_DecRef(o);
  cy_raise(CY_E_TYPE, loc, "expected %s from Python but got %.*s", want, (int)cy_s_size(t), CY_S_DATA(t));
}
static CY_COLD CY_NORET void mismatch(const char* want, void* o, const CyLoc* loc) { mismatch_owned(want, new_ref(o), loc); }
/* A conversion failed: a TypeError says that o is of the wrong type, other errors come from its own methods. */
static CY_COLD CY_NORET void not_a(const char* want, void* o, const CyLoc* loc) {
  if (!py.PyErr_Occurred() || py.PyErr_ExceptionMatches(py.E_TypeError)) mismatch(want, o, loc);
  cy_py_fail(loc);
}
static CY_COLD CY_NORET void too_big(void* o, const char* type, const CyLoc* loc) { /* takes the reference */
  void *f = attr_or_null(o, "bit_length"), *n = f ? call(f, 0, NULL) : NULL;
  int over = 0;
  i64 bits = n ? py.PyLong_AsLongLongAndOverflow(n, &over) : 0;
  py.PyErr_Clear();
  py.Py_DecRef(f);
  py.Py_DecRef(n);
  CyS s = bits > 200 ? CY_S_NONE : describe(o); /* a long one takes a long time, or Python refuses to write it */
  py.Py_DecRef(o);
  if (!cy_s_has(s)) cy_raise(CY_E_OVERFLOW, loc, "a Python int of %lld bits does not fit in %s", (long long)bits, type);
  cy_raise(CY_E_OVERFLOW, loc, "the Python int %.*s does not fit in %s", (int)cy_s_size(s), CY_S_DATA(s), type);
}
#define INT64_NAME "int (64 bits)"

static __attribute__((noinline)) i64 to_int_slow(void* o, const CyLoc* loc) {
  if (py.PyErr_Occurred()) not_a("int", o, loc);
  void* x = HOLDING(py.PyNumber_Index(o)); /* before 3.10 the direct conversion also takes floats */
  if (!x) not_a("int", o, loc);
  int over = 0;
  i64 v = py.PyLong_AsLongLongAndOverflow(x, &over);
  if (over) too_big(x, INT64_NAME, loc);
  py.Py_DecRef(x);
  return v;
}
i64 cy_py_to_int(void* o, const CyLoc* loc) {
  int over = 0;
  if (CY_UNLIKELY(minor < 10) && !is_kind(o, KIND_INT)) return to_int_slow(o, loc);
  i64 v = HOLDING(py.PyLong_AsLongLongAndOverflow(o, &over));
  return CY_LIKELY(v != -1) ? v : to_int_slow(o, loc);
}
u64 cy_py_to_uint(void* o, const CyLoc* loc) {
  void* x = HOLDING(py.PyNumber_Index(o));
  if (!x) not_a("u64", o, loc);
  int over = 0;
  i64 v = py.PyLong_AsLongLongAndOverflow(x, &over);
  u64 u = over > 0 ? py.PyLong_AsUnsignedLongLong(x) : (u64)v;
  if (over < 0 || (!over && v < 0) || (over > 0 && py.PyErr_Occurred())) { py.PyErr_Clear(); too_big(x, "u64", loc); }
  py.Py_DecRef(x);
  return u;
}
f64 cy_py_to_float(void* o, const CyLoc* loc) {
  f64 v = HOLDING(py.PyFloat_AsDouble(o));
  if (CY_UNLIKELY(v == -1.0) && py.PyErr_Occurred()) not_a("float", o, loc);
  return v;
}
bool cy_py_to_bool(void* o, const CyLoc* loc) {
  if (CY_LIKELY(o == py._Py_TrueStruct)) return true;
  if (CY_LIKELY(o == py._Py_FalseStruct)) return false;
  py.Py_IncRef(o);
  void* t = py.PyObject_Type(o);
  if (!numpy_bool) {
    CyS n = text_attr(t, "__name__");
    if ((str_is(n, "bool") || str_is(n, "bool_")) && str_is(text_attr(t, "__module__"), "numpy")) numpy_bool = new_ref(t);
  }
  bool ok = t == numpy_bool;
  py.Py_DecRef(t);
  if (!ok) mismatch_owned("bool", o, loc);
  int r = py.PyObject_IsTrue(o);
  py.Py_DecRef(o);
  if (r < 0) cy_py_fail(loc);
  return r > 0;
}
CY_TEXT_FN(cy_py_to_str, CY_V(void*, o), CY_V(const CyLoc*, loc)) {
  CyS s = text_of(o);
  if (CY_UNLIKELY(!cy_s_has(s))) mismatch("str", o, loc);
  return s;
}

static CyListU8* bytes_new(i64 n) {
  CyListU8* l = cy_alloc(sizeof *l, CY_T_LIST_U8);
  if (n) l->data = (u8*)cy_alloc(sizeof(CyObj) + (size_t)n, CY_T_BUF_U8) + sizeof(CyObj);
  CY_SET_LEN(l, n);
  CY_SET_CAP(l, n);
  return l;
}
CyListU8* cy_py_to_bytes(void* o, const CyLoc* loc) {
  char* p;
  i64 n;
  if (is_kind(o, KIND_BYTES) && !py.PyBytes_AsStringAndSize(o, &p, &n)) {
    CyListU8* l = bytes_new(n);
    if (n) memcpy(l->data, p, (size_t)n);
    return l;
  }
  PyBuf b;
  if (HOLDING(py.PyObject_GetBuffer(o, &b, BUF_RECORDS_RO))) not_a("bytes", o, loc);
  if (b.itemsize != 1) { HOLDING((py.PyBuffer_Release(&b), 0)); mismatch("bytes", o, loc); }
  CyListU8* volatile l = NULL;
  int bad = 0;
  CyHandler h;
  if (CY_TRY(h)) { l = bytes_new(b.len); CY_POP(h); } /* a bytearray that stays locked cannot be changed any more */
  else { py.PyBuffer_Release(&b); cy_throw(h.exc, loc); }
  if (b.len) bad = py.PyBuffer_ToContiguous(l->data, &b, b.len, 'C');
  py.PyBuffer_Release(&b);
  if (bad) cy_py_fail(loc);
  return l;
}

/* ---- arrays of numbers */

/* 'i' signed, 'u' unsigned, 'f' floating point, 'b' bool, 0 not a number. The size comes from the array itself: "l" has 4 or 8 bytes. */
static char number_kind(const char* f, i64 size, bool* swap) {
  *swap = false;
  if (!f) return 'u';
  if (*f == '>' || *f == '!') { *swap = size > 1; f++; }
  else if (*f == '<' || *f == '=' || *f == '@') f++;
  if (!*f || f[1]) return 0;
  char k = strchr("bhilqn", *f) ? 'i' : strchr("BHILQN", *f) ? 'u' : strchr("efdg", *f) ? 'f' : *f == '?' ? 'b' : 0;
  bool ok = k == 'f' ? size == 2 || size == 4 || size == 8 || size == (i64)sizeof(long double)
                     : size == 1 || size == 2 || size == 4 || size == 8;
  return ok ? k : 0;
}
static f64 half(u16 h) {
  int e = h >> 10 & 31, m = h & 1023;
  f64 v = e == 31 ? (m ? NAN : INFINITY) : e ? ldexp(m + 1024, e - 25) : ldexp(m, -24);
  return h >> 15 ? -v : v;
}

/* Converts n elements that lie `step` bytes apart. */
#define EACH(T, expr) for (i64 i = 0; i < n; i++, p += step) { T v; memcpy(&v, p, sizeof v); out[i] = expr; } return
static void convert_f64(f64* out, const char* p, i64 n, i64 step, char kind, i64 size) {
  if (kind == 'f') {
    if (size == 8) { if (step == 8) { memcpy(out, p, (size_t)n * 8); return; } EACH(f64, v); }
    if (size == 4) { EACH(f32, v); }
    if (size == 2) { EACH(u16, half(v)); }
    EACH(long double, (f64)v);
  }
  if (kind == 'b') { EACH(u8, v != 0); } /* any other byte than 0 is true */
  if (kind == 'i') switch (size) { case 8: EACH(i64, (f64)v); case 4: EACH(i32, v); case 2: EACH(i16, v); default: EACH(i8, v); }
  switch (size) { case 8: EACH(u64, (f64)v); case 4: EACH(u32, v); case 2: EACH(u16, v); default: EACH(u8, v); }
}
static void convert_i64(i64* out, const char* p, i64 n, i64 step, char kind, i64 size) {
  if (kind == 'b') { EACH(u8, v != 0); }
  if (kind == 'i') switch (size) {
    case 8: if (step == 8) { memcpy(out, p, (size_t)n * 8); return; } EACH(i64, v);
    case 4: EACH(i32, v); case 2: EACH(i16, v); default: EACH(i8, v);
  }
  switch (size) { case 8: EACH(u64, (i64)v); case 4: EACH(u32, v); case 2: EACH(u16, v); default: EACH(u8, v); }
}
#undef EACH

/* What became of a copy: `bad` is the index of an element that does not fit in 64 bits, or -1 */
typedef struct Copied { bool ok, grown; i64 bad; } Copied;
static Copied copy_numbers(void* o, void* out, bool to_float, i64* count) { /* out has room for *count elements */
  PyBuf b;
  bool swap;
  const Copied no = { false, false, -1 };
  if (is_kind(o, KIND_BYTES | KIND_STR)) return no;
  if (py.PyObject_GetBuffer(o, &b, BUF_RECORDS_RO)) { py.PyErr_Clear(); return no; }
  char kind = b.ndim == 1 ? number_kind(b.format, b.itemsize, &swap) : 0;
  if (!kind || (kind == 'f' && !to_float)) { py.PyBuffer_Release(&b); return no; }
  i64 n = b.shape ? b.shape[0] : b.len / b.itemsize, size = b.itemsize, step = b.strides ? b.strides[0] : size;
  Copied done = { true, out && n > *count, -1 };
  if (out && !done.grown) {
    const char* p = b.buf;
    char native[512 * 16];
    for (i64 i = 0, k; i < n; i += k) { /* the other byte order goes through a small buffer */
      k = swap ? MIN(n - i, 512) : n;
      const char* from = p + i * step;
      i64 by = step;
      if (swap) {
        for (i64 j = 0; j < k; j++) for (i64 c = 0; c < size; c++) native[j * size + c] = from[j * step + size - 1 - c];
        from = native;
        by = size;
      }
      if (to_float) convert_f64((f64*)out + i, from, k, by, kind, size);
      else convert_i64((i64*)out + i, from, k, by, kind, size);
    }
    if (!to_float && kind == 'u' && size == 8) for (i64 i = 0; i < n && done.bad < 0; i++) if (((i64*)out)[i] < 0) done.bad = i;
  }
  *count = n;
  py.PyBuffer_Release(&b);
  return done;
}
/* A pandas Series and its like have no buffer, but numpy makes an array of them, mostly without copying. */
static void* as_array(void* o) {
  void *f = attr_or_null(o, "__array__"), *ndim = f ? attr_or_null(o, "ndim") : NULL, *r = NULL, *key, *numpy, *asarray;
  int over = 0;
  bool flat = f && (!ndim || (is_kind(ndim, KIND_INT) && py.PyLong_AsLongLongAndOverflow(ndim, &over) == 1));
  py.Py_DecRef(f);
  py.Py_DecRef(ndim);
  if (!flat) return NULL;
  key = made(py.PyUnicode_InternFromString("numpy"));
  numpy = py.PyDict_GetItemWithError(py.PyImport_GetModuleDict(), key); /* borrowed */
  py.Py_DecRef(key);
  if (numpy && (asarray = py.PyObject_GetAttrString(numpy, "asarray"))) { r = CALL(asarray, o); py.Py_DecRef(asarray); }
  py.PyErr_Clear();
  return r;
}
static bool copy(void* o, void* out, bool to_float, i64* n, const CyLoc* loc) {
  const i64 room = *n;
  py.Py_IncRef(o);
  if (is_class_of_python(type_of(o))) { /* numpy.ma: the buffer shows the old values of elements that are masked */
    void* filled = attr_or_null(o, "filled");
    py.Py_DecRef(filled);
    if (filled) { py.Py_DecRef(o); return false; }
  }
  Copied r = copy_numbers(o, out, to_float, n);
  void* a = r.ok ? NULL : as_array(o);
  if (a) r = copy_numbers(a, out, to_float, n);
  py.Py_DecRef(a);
  py.Py_DecRef(o);
  if (CY_UNLIKELY(r.grown)) cy_raise(CY_E_RUNTIME, loc, "an array changed its length from %lld to %lld while it was converted", (long long)room, (long long)*n);
  if (CY_UNLIKELY(r.bad >= 0)) cy_raise(CY_E_OVERFLOW, loc, "the element %llu at index %lld of a uint64 array does not fit in " INT64_NAME,
                                        (unsigned long long)((u64*)out)[r.bad], (long long)r.bad);
  return r.ok;
}
bool cy_py_copy_f64(void* o, f64* out, i64* n, const CyLoc* loc) { return copy(o, out, true, n, loc); }
bool cy_py_copy_i64(void* o, i64* out, i64* n, const CyLoc* loc) { return copy(o, out, false, n, loc); }

CyPy* cy_py_elements(void* o, i64 want, const char* what, const CyLoc* loc) {
  if (!what) what = "a sequence";
  if (is_kind(o, KIND_STR | KIND_BYTES | KIND_DICT)) mismatch(what, o, loc);
  py.Py_IncRef(o); /* iterating may run code that makes boxes */
  void* t = py.PySequence_Tuple(o);
  void* it = t || !py.PyErr_ExceptionMatches(py.E_TypeError) ? NULL : take_error();
  if (it) { /* not iterable, or a TypeError from its own code? */
    void* i = py.PyObject_GetIter(o);
    if (i) put_error(it); else py.Py_DecRef(it);
    py.Py_DecRef(i);
    if (!i) mismatch_owned(what, o, loc);
  }
  void* e = t ? NULL : take_error(); /* releasing o must not see it */
  py.Py_DecRef(o);
  if (e) put_error(e);
  if (!t) cy_py_fail(loc);
  i64 n = py.PyTuple_Size(t);
  if (want >= 0 && n != want) {
    py.Py_DecRef(t);
    cy_raise(CY_E_VALUE, loc, "expected %s from Python, which has %lld element%s, but got %lld", what,
             (long long)want, want == 1 ? "" : "s", (long long)n);
  }
  return box(t);
}
CyPy* cy_py_pairs(void* o, const CyLoc* loc) {
  void *t = NULL, *k, *v;
  if (type_of(o) == py.PyDict_Type) {
    i64 n, i;
    do { /* once, unless a finalizer changes the dict while the tuple is made */
      py.Py_DecRef(t);
      n = py.PyDict_Size(o);
      t = made(py.PyTuple_New(2 * n));
    } while (py.PyDict_Size(o) != n);
    for (i64 pos = i = 0; i < 2 * n && py.PyDict_Next(o, &pos, &k, &v);) {
      py.PyTuple_SetItem(t, i++, new_ref(k));
      py.PyTuple_SetItem(t, i++, new_ref(v));
    }
    return box(t);
  }
  /* an OrderedDict or another mapping: in the order of its own items() */
  py.Py_IncRef(o);
  void *keys = attr_or_null(o, "keys"), *items = keys ? attr_or_null(o, "items") : NULL;
  py.Py_DecRef(keys);
  if (!items) mismatch_owned("dict", o, loc);
  void* view = call(items, 0, NULL);
  py.Py_DecRef(items);
  void* list = view ? py.PySequence_Tuple(view) : NULL;
  if (!list) {
    void* e = take_error();
    py.Py_DecRef(view); py.Py_DecRef(o);
    put_error(e);
    cy_py_fail(loc);
  }
  py.Py_DecRef(view);
  i64 n = py.PyTuple_Size(list);
  t = made(py.PyTuple_New(2 * n));
  for (i64 i = 0; i < n; i++) {
    void* pair = py.PySequence_Tuple(py.PyTuple_GetItem(list, i));
    if (!pair || py.PyTuple_Size(pair) != 2) {
      py.PyErr_Clear();
      py.Py_DecRef(list); py.Py_DecRef(t); py.Py_DecRef(pair);
      mismatch_owned("dict", o, loc);
    }
    py.PyTuple_SetItem(t, 2 * i, new_ref(py.PyTuple_GetItem(pair, 0)));
    py.PyTuple_SetItem(t, 2 * i + 1, new_ref(py.PyTuple_GetItem(pair, 1)));
    py.Py_DecRef(pair);
  }
  py.Py_DecRef(list);
  py.Py_DecRef(o);
  return box(t);
}
i64 cy_py_count(CyPy* tuple) { return py.PyTuple_Size(tuple->o); }
void* cy_py_item(CyPy* tuple, i64 i) { return py.PyTuple_GetItem(tuple->o, i); }

i64 cy_py_int(CyPy* o, const CyLoc* loc) {
  void* x = py.PyNumber_Long(o->o);
  KEEP(o);
  if (!x) cy_py_fail(loc);
  int over = 0;
  i64 v = py.PyLong_AsLongLongAndOverflow(x, &over);
  if (over) too_big(x, INT64_NAME, loc);
  py.Py_DecRef(x);
  return v;
}
f64 cy_py_float(CyPy* o, const CyLoc* loc) {
  void* x = py.PyNumber_Float(o->o);
  KEEP(o);
  if (!x) cy_py_fail(loc);
  f64 v = py.PyFloat_AsDouble(x);
  py.Py_DecRef(x);
  return v;
}

/* ------------------------------------------------------------------ finding Python */

enum { PATH_CAP = 4096, OLDEST = 8, NEWEST = 40 };
typedef struct Place { char exe[PATH_CAP], lib[PATH_CAP], home[PATH_CAP]; } Place; /* interpreter; library; folder of the installation */
static Place place;
static void* library;

static bool set_path(char* out, const char* fmt, const char* a, const char* b) { /* false when it does not fit */
  int n = snprintf(out, PATH_CAP, fmt, a, b);
  return n > 0 && n < PATH_CAP;
}
static bool is_sep(char c) { return c == '/' || (c == '\\' && sizeof(wchar_t) == 2); }
static const char* base_name(const char* p) { const char* b = p; for (; *p; p++) if (is_sep(*p)) b = p + 1; return b; }
static void parent(char* out, const char* path) { /* out may be path */
  size_t n = (size_t)(base_name(path) - path);
  while (n > 1 && is_sep(path[n - 1]) && path[n - 2] != ':') n--;
  memmove(out, path, n);
  out[n] = 0;
}

#ifdef _WIN32
#define EXE_IN_DIR "%s%s\\python.exe"
#define LIST_SEP ';'
static wchar_t* widen(const char* s, wchar_t* w) { if (!MultiByteToWideChar(CP_UTF8, 0, s, -1, w, PATH_CAP)) *w = 0; return w; }
static bool narrow(const wchar_t* w, char* s) { return WideCharToMultiByte(CP_UTF8, 0, w, -1, s, PATH_CAP, NULL, NULL) > 0; }
static bool get_env(const char* name, char* out) {
  wchar_t key[64], w[PATH_CAP];
  *out = 0;
  DWORD n = GetEnvironmentVariableW(widen(name, key), w, PATH_CAP);
  return n && n < PATH_CAP && narrow(w, out) && *out;
}
static char* get_env_long(const char* name) { /* PATH may be long; to be freed */
  wchar_t key[64], *w;
  DWORD n = GetEnvironmentVariableW(widen(name, key), NULL, 0);
  if (!n || !(w = malloc((n + 1) * sizeof *w))) return NULL;
  char* s = malloc(3 * (size_t)n + 1);
  if (s && !(GetEnvironmentVariableW(key, w, n) && WideCharToMultiByte(CP_UTF8, 0, w, -1, s, (int)(3 * n + 1), NULL, NULL))) *s = 0;
  free(w);
  return s;
}
static bool is_dir(const char* p) {
  wchar_t w[PATH_CAP];
  DWORD a = GetFileAttributesW(widen(p, w));
  return a != INVALID_FILE_ATTRIBUTES && a & FILE_ATTRIBUTE_DIRECTORY;
}
/* The absolute path of an existing file, links followed. False for the aliases of the Microsoft Store: links that nobody can open. */
static bool real_file(const char* p, char* out) {
  wchar_t w[PATH_CAP];
  HANDLE h = CreateFileW(widen(p, w), 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
  if (h == INVALID_HANDLE_VALUE) return false;
  BY_HANDLE_FILE_INFORMATION info;
  bool ok = GetFileInformationByHandle(h, &info) && (info.nFileSizeLow || info.nFileSizeHigh);
  DWORD n = ok ? GetFinalPathNameByHandleW(h, w, PATH_CAP, 0) : 0;
  CloseHandle(h);
  if (!n || n >= PATH_CAP) return false;
  bool unc = !wcsncmp(w, L"\\\\?\\UNC\\", 8);
  if (unc) w[6] = '\\';
  return narrow(unc ? w + 6 : wcsncmp(w, L"\\\\?\\", 4) ? w : w + 4, out);
}
static bool make_absolute(char* p) {
  wchar_t w[PATH_CAP], full[PATH_CAP];
  DWORD n = GetFullPathNameW(widen(p, w), PATH_CAP, full, NULL);
  return n && n < PATH_CAP && narrow(full, p);
}
/* python312.dll, not python3.dll. A free-threaded build (python313t.dll) only when there is no other. */
static bool find_library(const char* dir, const char* exe, char* out) {
  char pattern[PATH_CAP], name[PATH_CAP], best[64] = "";
  wchar_t w[PATH_CAP];
  WIN32_FIND_DATAW f;
  int top = 0;
  (void)exe;
  if (!set_path(pattern, "%s%s\\python3*.dll", dir, "")) return false;
  HANDLE h = FindFirstFileW(widen(pattern, w), &f);
  if (h == INVALID_HANDLE_VALUE) return false;
  do {
    if (!narrow(f.cFileName, name)) continue;
    char* end;
    long v = strtol(name + 7, &end, 10);
    int rank = !_stricmp(end, ".dll") ? 2 : !_stricmp(end, "t.dll") ? 1 : 0;
    if (!rank || v < OLDEST || v > NEWEST || strlen(name) > 60 || rank * 100 + v <= top) continue;
    top = rank * 100 + (int)v;
    strcpy(best, name);
  } while (FindNextFileW(h, &f));
  FindClose(h);
  return top && set_path(out, "%s\\%s", dir, best);
}
#else
#define EXE_IN_DIR "%s%s/python3"
#define LIST_SEP ':'
static bool get_env(const char* name, char* out) { const char* v = cy_getenv(name); *out = 0; return v && *v && set_path(out, "%s%s", v, ""); }
static char* get_env_long(const char* name) { const char* v = cy_getenv(name); return v ? strdup(v) : NULL; }
static bool is_dir(const char* p) { struct stat s; return !stat(p, &s) && S_ISDIR(s.st_mode); }
static bool is_file(const char* p) { struct stat s; return !stat(p, &s) && S_ISREG(s.st_mode); }
static bool real_file(const char* p, char* out) {
  char* r = is_file(p) ? realpath(p, NULL) : NULL;
  bool ok = r && set_path(out, "%s%s", r, "");
  free(r);
  return ok;
}
static bool make_absolute(char* p) {
  char cwd[PATH_CAP], full[2 * PATH_CAP];
  if (*p == '/') return true;
  if (!getcwd(cwd, sizeof cwd)) return false;
  int n = snprintf(full, sizeof full, "%s/%s", cwd, p);
  if (n >= PATH_CAP) return false;
  memcpy(p, full, (size_t)n + 1);
  return true;
}
/* The library of an interpreter: at the usual places if its name tells the version, otherwise it is asked (it may be a script that
   starts the real one, as those of pyenv). dir is the folder of the interpreter. */
static bool find_library(const char* dir, const char* exe, char* out) {
  static const char* const places[] = { "lib/libpython3.%d.so.1.0", "lib64/libpython3.%d.so.1.0", "lib/x86_64-linux-gnu/libpython3.%d.so.1.0",
    "lib/aarch64-linux-gnu/libpython3.%d.so.1.0", "lib/libpython3.%d.so", "lib/libpython3.%d.dylib" };
  char prefix[PATH_CAP], name[128], real[PATH_CAP], command[2 * PATH_CAP + 700];
  int v = 0;
  parent(prefix, dir);
  if (real_file(exe, real) && sscanf(base_name(real), "python3.%d", &v) == 1 && v >= OLDEST)
    for (size_t i = 0; i < sizeof places / sizeof *places; i++) {
      snprintf(name, sizeof name, places[i], v);
      if (set_path(out, "%s/%s", prefix, name) && is_file(out)) return true;
    }
  if (strchr(exe, '\'')) return false;
  snprintf(command, sizeof command, "'%s' -c 'import sysconfig,os,sys\n"
    "g=lambda k:sysconfig.get_config_var(k) or \"\"\nn=g(\"INSTSONAME\")\n"
    "c=[os.path.join(d,n) for d in(g(\"LIBDIR\"),os.path.join(g(\"LIBDIR\"),g(\"MULTIARCH\")),g(\"PYTHONFRAMEWORKPREFIX\"),sys.base_prefix+\"/lib\")]\n"
    "print(next((p for p in c if os.path.isfile(p) and not p.endswith(\".a\")),\"\"))\nprint(sys.executable)' 2>/dev/null", exe);
  FILE* f = popen(command, "r");
  if (!f) return false;
  bool ok = fgets(out, PATH_CAP, f) && fgets(place.exe, PATH_CAP, f);
  ok = pclose(f) == 0 && ok;
  out[strcspn(out, "\n")] = place.exe[strcspn(place.exe, "\n")] = 0;
  return ok && *out;
}
#endif

/* "home = ..." of the pyvenv.cfg in dir: where the interpreter lives that the virtual environment was made from */
static bool venv_home(const char* dir, char* home) {
  char path[PATH_CAP], line[PATH_CAP + 32];
  if (!set_path(path, "%s%s/pyvenv.cfg", dir, "")) return false;
#ifdef _WIN32
  wchar_t w[PATH_CAP];
  FILE* f = _wfopen(widen(path, w), L"r");
#else
  FILE* f = fopen(path, "r");
#endif
  bool found = false;
  while (f && !found && fgets(line, sizeof line, f)) {
    char *p = line, *e;
    p += strspn(p, " \t");
    if (strncmp(p, "home", 4)) continue;
    p += 4 + strspn(p + 4, " \t");
    if (*p++ != '=') continue;
    p += strspn(p, " \t");
    for (e = p + strlen(p); e > p && (u8)e[-1] <= ' ';) *--e = 0;
    found = *p && set_path(home, "%s%s", p, "");
  }
  if (f) fclose(f);
  return found;
}

static bool has_ending(const char* name, const char* ending) { /* in upper or lower case */
  size_t n = strlen(name), k = strlen(ending);
  if (n < k) return false;
  for (size_t i = 0; i < k; i++) { char c = name[n - k + i]; if ((c >= 'A' && c <= 'Z' ? c + 32 : c) != ending[i]) return false; }
  return true;
}

static void note(const char* fmt, const char* a, const char* b) { snprintf(trouble, sizeof trouble, fmt, a, b); }

/* Each of these fills in `place` and loads the library; on failure `trouble` may say why. */
static bool load_library(void) {
#ifdef _WIN32
  wchar_t w[PATH_CAP];
  library = (void*)LoadLibraryExW(widen(place.lib, w), NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
  DWORD e = GetLastError();
  char why[80];
  snprintf(why, sizeof why, e == ERROR_BAD_EXE_FORMAT ? "it is not a 64-bit Python for this processor" : "error %lu", e);
  if (!library) { note("cannot load %.900s: %s", place.lib, why); return false; }
  /* For extension modules, which look for vcruntime140_1.dll and python3.dll in the folder of the program: here it is another one. */
  AddDllDirectory(widen(place.home, w));
  char conda[PATH_CAP];
  if (set_path(conda, "%s%s\\Library\\bin", place.home, "") && is_dir(conda)) AddDllDirectory(widen(conda, w));
#else
  library = dlopen(place.lib, RTLD_NOW | RTLD_GLOBAL);
  if (!library) { note("cannot load %.900s: %.400s", place.lib, dlerror()); return false; }
#endif
  return true;
}
static bool try_exe(const char* path) {
  char exe[PATH_CAP], real[PATH_CAP], dir[PATH_CAP], up[PATH_CAP], venv[PATH_CAP];
  if (!set_path(exe, "%s%s", path, "") || !make_absolute(exe) || !real_file(exe, real)) return false;
  parent(dir, exe);
  parent(up, dir);
  bool is_venv = venv_home(up, venv) || venv_home(dir, venv);
  strcpy(place.exe, exe);
  if (is_venv) strcpy(place.home, venv); else parent(place.home, real);
#ifndef _WIN32
  if (is_venv && !set_path(real, EXE_IN_DIR, venv, "")) return false;
#endif
  if (!find_library(place.home, real, place.lib)) {
    if (is_venv) note("%.600s belongs to a virtual environment made from %.600s, where no Python library is", exe, venv);
    else note("no Python library belongs to %.900s%s", exe, "");
    return false;
  }
  return load_library();
}
static bool try_dir(const char* dir) { /* an installation or a virtual environment */
  char p[PATH_CAP];
  static const char* const places[] = {
#ifdef _WIN32
    "Scripts\\python.exe", "python.exe"
#else
    "bin/python3", "bin/python", "python3"
#endif
  };
  for (size_t i = 0; i < sizeof places / sizeof *places; i++) if (set_path(p, "%s/%s", dir, places[i]) && try_exe(p)) return true;
  if (!find_library(dir, "", place.lib)) return false;
  place.exe[0] = 0;
  strcpy(place.home, dir);
  return load_library();
}
static bool try_library(const char* path) {
  if (!real_file(path, place.lib)) return false;
  parent(place.home, place.lib);
#ifdef _WIN32
  if (!_stricmp(base_name(place.lib), "python3.dll") && !find_library(place.home, "", place.lib)) { /* only refers to the real one */
    note("there is no python3X.dll next to %.900s%s", path, "");
    return false;
  }
#endif
  char exe[PATH_CAP], up[PATH_CAP], bin[PATH_CAP];
  place.exe[0] = 0;
  if (set_path(exe, EXE_IN_DIR, place.home, "") && real_file(exe, up)) strcpy(place.exe, exe);
  else for (strcpy(up, place.home); !place.exe[0] && strlen(up) > 1;) { /* /usr/lib/x86_64-linux-gnu -> /usr/bin */
    size_t n = strlen(up);
    parent(up, up);
    if (strlen(up) >= n) break;
    if (set_path(exe, EXE_IN_DIR, up, "/bin") && real_file(exe, bin)) strcpy(place.exe, exe);
  }
  return load_library();
}
static bool search_path(const char* name) { /* NULL: the usual names */
  char *list = get_env_long("PATH"), p[PATH_CAP], dir[PATH_CAP];
  bool ok = false;
  for (char *d = list, *e; d && !ok; d = e) {
    if ((e = strchr(d, LIST_SEP))) *e++ = 0;
    size_t n = strlen(d);
    if (n > 1 && *d == '"' && d[n - 1] == '"') { d[n - 1] = 0; d++; }
    if (!*d || !set_path(dir, "%s%s", d, "")) continue;
#ifdef _WIN32
    ok = name ? set_path(p, has_ending(name, ".exe") ? "%s\\%s" : "%s\\%s.exe", dir, name) && try_exe(p)
              : (set_path(p, "%s\\%s", dir, "python.exe") && try_exe(p)) || (set_path(p, "%s\\%s", dir, "python3.exe") && try_exe(p));
#else
    ok = name ? set_path(p, "%s/%s", dir, name) && try_exe(p)
              : (set_path(p, "%s/%s", dir, "python3") && try_exe(p)) || (set_path(p, "%s/%s", dir, "python") && try_exe(p));
#endif
  }
  free(list);
  return ok;
}

#ifdef _WIN32
/* Software\Python\<company>\<tag>\InstallPath (PEP 514): the newest version of python.org, then those of other companies. */
static bool search_registry(void) {
  HMODULE a = LoadLibraryW(L"advapi32.dll");
  LSTATUS (WINAPI *open_key)(HKEY, LPCWSTR, DWORD, REGSAM, PHKEY);
  LSTATUS (WINAPI *enum_key)(HKEY, DWORD, LPWSTR, LPDWORD, LPDWORD, LPWSTR, LPDWORD, PFILETIME);
  LSTATUS (WINAPI *get_value)(HKEY, LPCWSTR, LPCWSTR, DWORD, LPDWORD, PVOID, LPDWORD);
  LSTATUS (WINAPI *close_key)(HKEY);
  FARPROC f[4] = { GetProcAddress(a, "RegOpenKeyExW"), GetProcAddress(a, "RegEnumKeyExW"), GetProcAddress(a, "RegGetValueW"),
                   GetProcAddress(a, "RegCloseKey") };
  if (!f[0] || !f[1] || !f[2] || !f[3]) return false;
  memcpy(&open_key, &f[0], sizeof f[0]); memcpy(&enum_key, &f[1], sizeof f[0]);
  memcpy(&get_value, &f[2], sizeof f[0]); memcpy(&close_key, &f[3], sizeof f[0]);
  const HKEY roots[] = { HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE };
  bool ok = false;
  for (int others = 0; others < 2 && !ok; others++)
    for (int below = NEWEST + 1; !ok;) { /* versions in descending order */
      int best = 0;
      char dir[PATH_CAP] = "";
      for (int r = 0; r < 2; r++) {
        HKEY root, company;
        if (open_key(roots[r], L"Software\\Python", 0, KEY_READ | KEY_WOW64_64KEY, &root)) continue;
        wchar_t c[256], t[256], sub[600], w[PATH_CAP];
        for (DWORD i = 0, n; n = 256, !enum_key(root, i, c, &n, NULL, NULL, NULL, NULL); i++) {
          if ((_wcsicmp(c, L"PythonCore") != 0) != others || !_wcsicmp(c, L"PyLauncher")) continue;
          if (open_key(root, c, 0, KEY_READ | KEY_WOW64_64KEY, &company)) continue;
          for (DWORD k = 0; n = 256, !enum_key(company, k, t, &n, NULL, NULL, NULL, NULL); k++) {
            const wchar_t* v = t + wcscspn(t, L"0123456789"); /* "3.12", "3.12-32", "CPython3.12.15" */
            int version = wcsncmp(v, L"3.", 2) ? 0 : (int)wcstol(v + 2, NULL, 10);
            if (version < OLDEST || version >= below || version <= best) continue;
            _snwprintf(sub, 600, L"%ls\\InstallPath", t);
            DWORD size = sizeof w;
            if (!get_value(company, sub, NULL, 0x2 /* RRF_RT_REG_SZ */, NULL, w, &size) && narrow(w, dir)) best = version;
          }
          close_key(company);
        }
        close_key(root);
      }
      if (!best) break;
      size_t n = strlen(dir);
      if (n && is_sep(dir[n - 1])) dir[n - 1] = 0;
      ok = try_dir(dir);
      below = best;
    }
  return ok;
}
#else
static bool search_registry(void) { /* the names the dynamic linker knows */
  char name[64];
  for (int v = 15; v >= OLDEST; v--)
    for (int i = 0; i < 2; i++) {
      snprintf(name, sizeof name, i ? "libpython3.%d.dylib" : "libpython3.%d.so.1.0", v);
      if (!(library = dlopen(name, RTLD_NOW | RTLD_GLOBAL))) continue;
      strcpy(place.lib, name);
      place.exe[0] = place.home[0] = 0;
      return true;
    }
  return false;
}
#endif

static bool find_python(void) {
  char want[PATH_CAP], reason[500];
  if (get_env("CYPRA_PYTHON", want)) {
    size_t from = strspn(want, " \t\""), n = strlen(want); /* `set CYPRA_PYTHON="C:\..."` makes the quotes part of the value */
    while (n > from && strchr(" \t\"", want[n - 1])) n--;
    memmove(want, want + from, n - from);
    want[n - from] = 0;
  }
  if (*want) {
    const char* b = base_name(want);
    bool lib = has_ending(b, ".dll") || strstr(b, ".so") || strstr(b, ".dylib");
    if (is_dir(want) ? try_dir(want) : lib ? try_library(want) : try_exe(want) || (b == want && search_path(want))) return true;
    snprintf(reason, sizeof reason, "%.490s", trouble);
    snprintf(trouble, sizeof trouble, "CYPRA_PYTHON is set to '%.500s', where no usable Python was found%s%s\nhint: set it to the path of python.exe of a "
             "64-bit Python 3.%d or newer", want, *reason ? ": " : "", reason, OLDEST);
    return false;
  }
  if (get_env("VIRTUAL_ENV", want) && is_dir(want) && try_dir(want)) return true;
  if (search_path(NULL) || search_registry()) return true;
  snprintf(reason, sizeof reason, "%.490s", trouble);
  snprintf(trouble, sizeof trouble, "this program uses Python libraries, but no Python was found%s%s%s\nhint: install a 64-bit Python 3.%d or newer from "
           "python.org, or set the environment variable CYPRA_PYTHON to the path of its %s", *reason ? " (" : "", reason, *reason ? ")" : "", OLDEST,
           sizeof(wchar_t) == 2 ? "python.exe" : "python3 or of libpython3.X.so");
  return false;
}

/* ------------------------------------------------------------------ start and end of Python */

static bool load_symbols(void) {
  for (size_t i = 0; i < sizeof symbols / sizeof *symbols; i++) {
#ifdef _WIN32
    FARPROC p = GetProcAddress((HMODULE)library, symbols[i].name);
#else
    void* p = dlsym(library, symbols[i].name);
#endif
    _Static_assert(sizeof p == sizeof(void*), "function pointers");
    if (!p && symbols[i].needed) { note("%.900s cannot be used: it does not export %s", place.lib, symbols[i].name); return false; }
    memcpy((char*)&py + symbols[i].offset, &p, sizeof p);
  }
#ifdef CY_PY_TEST_OLD /* for tests: do without what Python 3.8 does not have */
  py.PyObject_Vectorcall = NULL; py.PyObject_VectorcallMethod = NULL;
  py.PyErr_GetRaisedException = NULL; py.PyErr_SetRaisedException = NULL;
#endif
  int major = 0;
  if (sscanf(py.Py_GetVersion(), "%d.%d", &major, &minor) != 2 || major != 3 || minor < OLDEST) {
    note("%.900s is Python %.40s, which is too old: 3.8 or newer is needed", place.lib, py.Py_GetVersion());
    return false;
  }
#ifdef CY_PY_TEST_OLD
  minor = 8;
#endif
  return true;
}

static void set_env(const char* name, const char* value) { /* NULL removes it. For this process: Python reads the copy of the C library */
#ifdef _WIN32
  wchar_t n[64], v[PATH_CAP];
  widen(name, n);
  SetEnvironmentVariableW(n, value ? widen(value, v) : NULL);
  int (*put)(const wchar_t*, const wchar_t*);
  FARPROC p = GetProcAddress(GetModuleHandleW(L"ucrtbase.dll"), "_wputenv_s");
  if (!p) return;
  memcpy(&put, &p, sizeof p);
  put(n, value ? v : L"");
#else
  cy_setenv(name, value);
#endif
}

/* From 3.15 on Py_SetProgramName is gone; 3.14 brought this. */
static bool init_by_config(bool utf8) {
  void* c = py.PyInitConfig_Create();
  if (!c) { note("out of memory%s%s", "", ""); return false; }
  static const struct { const char* name; int value; } ints[] = { { "isolated", 0 }, { "use_environment", 1 }, { "user_site_directory", 1 },
    { "safe_path", 0 }, { "install_signal_handlers", 0 }, { "parse_argv", 0 } };
  bool ok = true;
  for (size_t i = 0; i < sizeof ints / sizeof *ints; i++) ok = ok && !py.PyInitConfig_SetInt(c, ints[i].name, ints[i].value);
  ok = ok && !py.PyInitConfig_SetInt(c, "utf8_mode", utf8);
  if (place.exe[0]) ok = ok && !py.PyInitConfig_SetStr(c, "program_name", place.exe);
  ok = ok && !py.Py_InitializeFromInitConfig(c);
  const char* why = NULL;
  if (!ok) { py.PyInitConfig_GetError(c, &why); note("Python does not start: %.900s%s", why ? why : "?", ""); }
  return ok; /* c is small and needed once */
}
static bool initialize(void) {
  char value[PATH_CAP];
  bool utf8 = !get_env("PYTHONUTF8", value) || strcmp(value, "0"); /* an embedded Python does not look at the variable */
  bool config = !py.Py_SetProgramName && py.PyInitConfig_Create && py.Py_InitializeFromInitConfig && py.PyInitConfig_SetInt &&
                py.PyInitConfig_SetStr && py.PyInitConfig_GetError;
#ifdef CY_PY_TEST_INITCONFIG
  config = py.PyInitConfig_Create != NULL;
#endif
  bool threaded = strstr(base_name(place.lib), "t.dll") || strstr(base_name(place.lib), "t.so");
  if (threaded) set_env("PYTHON_GIL", "1"); /* one thread at a time touches Cypra's output buffer and roots */
  if (config) return init_by_config(utf8);
  static wchar_t name[PATH_CAP];
  if (place.exe[0] && py.Py_SetProgramName) {
#ifdef _WIN32
    widen(place.exe, name);
#else
    wchar_t* w = py.Py_DecodeLocale ? py.Py_DecodeLocale(place.exe, NULL) : NULL;
    if (w && wcslen(w) < PATH_CAP) wcscpy(name, w);
#endif
    if (*name) py.Py_SetProgramName(name);
  }
#ifdef _WIN32
  /* Up to 3.10 Python takes the running program for the interpreter, unless the launcher of a virtual environment says otherwise. */
  bool launcher = minor <= 10 && place.exe[0];
  if (launcher) set_env("__PYVENV_LAUNCHER__", place.exe);
#endif
  if (py.Py_UTF8Mode) *py.Py_UTF8Mode = utf8;
  cy_out_flush(); /* a failure inside ends the process */
  py.Py_InitializeEx(0);
#ifdef _WIN32
  if (launcher) set_env("__PYVENV_LAUNCHER__", NULL);
#endif
  return true;
}

/* sys.stdout and sys.stderr write into Cypra's buffer. Child processes write to the real streams, so the buffer is flushed first. */
static const char setup_code[] =
  "import sys, io, os, atexit\n"
  "def start(argv, exe, home, out, err, flush, change):\n"
#ifndef _WIN32
  /* setenv() and unsetenv() of the C library move the table of the variables while other threads read it: see cy_setenv(). (A library in C that calls them itself cannot be helped.) */
  "    def key(name):\n"
  "        name = os.fsencode(name)\n"
  "        if b'=' in name or not name: raise ValueError('illegal environment variable name')\n"
  "        if b'\\0' in name: raise ValueError('embedded null byte')\n"
  "        return name\n"
  "    def putenv(name, value, /):\n"
  "        value = os.fsencode(value)\n"
  "        if b'\\0' in value: raise ValueError('embedded null byte')\n"
  "        change(key(name), value)\n"
  "    def unsetenv(name, /): change(key(name))\n"
  "    os.putenv, os.unsetenv = putenv, unsetenv\n"
  "    for table in (os.environ, os.environb):\n" /* (Python 3.8 keeps them there, too) */
  "        if hasattr(table, 'putenv'): table.putenv, table.unsetenv = putenv, unsetenv\n"
#endif
  "    sys.argv = argv\n"
  "    if not getattr(sys.flags, 'safe_path', False): sys.path.insert(0, '')\n"
  /* never this program: multiprocessing would start it again and again */
  "    if exe or os.name == 'nt': sys.executable = exe\n"
  "    if os.name == 'nt':\n"
  "        base = os.path.join(home, 'python.exe')\n"
  "        sys._base_executable = base if exe and os.path.isfile(base) else exe\n"
  "    class CypraStream(io.RawIOBase):\n"
  "        def writable(self): return True\n"
  "        def fileno(self): return self.fd\n"
  "        def isatty(self): return self.tty\n"
  "    def stream(old, fd, name, write):\n"
  "        if old is None: return None\n"
  "        raw = CypraStream()\n"
  "        raw.fd, raw.name, raw.mode, raw.tty, raw.write, raw.flush = fd, name, 'wb', os.isatty(fd), write, flush\n"
  "        text = io.TextIOWrapper(raw, 'utf-8', getattr(old, 'errors', None) or 'strict', '\\n', write_through=True)\n"
  "        text.mode = 'w'\n"
  "        return text\n"
  "    sys.stdout = sys.__stdout__ = stream(sys.stdout, 1, '<stdout>', out)\n"
  "    sys.stderr = sys.__stderr__ = stream(sys.stderr, 2, '<stderr>', err)\n"
  "    def after_flush(f):\n"
  "        def call(*args, **kwargs):\n"
  "            flush()\n"
  "            return f(*args, **kwargs)\n"
  "        call.__name__ = call.__qualname__ = f.__name__\n"
  "        call.__doc__ = f.__doc__\n"
  "        return call\n"
  "    names = ('system', 'startfile', 'spawnv', 'spawnve', 'posix_spawn', 'posix_spawnp', 'execv', 'execve', 'fork', 'forkpty')\n"
  "    for module, functions in (('os', names), ('_winapi', ('CreateProcess',)), ('_posixsubprocess', ('fork_exec',))):\n"
  "        try: module = __import__(module)\n"
  "        except ImportError: continue\n"
  "        for name in functions:\n"
  "            if hasattr(module, name): setattr(module, name, after_flush(getattr(module, name)))\n"
  "def end():\n" /* what Py_FinalizeEx does first, but while Cypra functions can still be called */
  "    threading = sys.modules.get('threading')\n"
  "    try:\n"
  "        if threading: threading._shutdown()\n"
  "    finally: atexit._run_exitfuncs()\n";
static void* module_dict;               /* where setup_code ran */

static void* write_to(void* const* args, i64 n, bool err) {
  char* p;
  i64 len;
  PyBuf b;
  if (n != 1) return refuse(py.E_TypeError, "%s() takes %lld positional argument%s but %lld %s given", "write", 1, n);
  bool plain = is_kind(args[0], KIND_BYTES);
  if (plain) { if (py.PyBytes_AsStringAndSize(args[0], &p, &len)) return NULL; }
  else {
    if (py.PyObject_GetBuffer(args[0], &b, BUF_SIMPLE)) return NULL;
    p = b.buf;
    len = b.len;
  }
  if (err) write_stderr(p, len); else cy_out(p, len);
  if (!plain) py.PyBuffer_Release(&b);
  return py.PyLong_FromLongLong(len);
}
static void* write_out(void* self, void* const* args, i64 n, void* names) { (void)self; (void)names; return write_to(args, n, false); }
static void* write_err(void* self, void* const* args, i64 n, void* names) { (void)self; (void)names; return write_to(args, n, true); }
static void* flush_out(void* self, void* const* args, i64 n, void* names) {
  (void)self; (void)args; (void)n; (void)names;
  cy_out_flush();
  return new_ref(py._Py_NoneStruct);
}

#ifndef _WIN32
static void* change_env(void* self, void* const* args, i64 n, void* names) { /* (name) or (name, value), both bytes */
  (void)self; (void)names;
  char* text[2] = { NULL, NULL };
  for (i64 i = 0; i < MIN(n, 2); i++) { i64 len; if (py.PyBytes_AsStringAndSize(args[i], &text[i], &len)) return NULL; }
  if (!text[0]) return NULL;
  if (!cy_setenv(text[0], text[1])) return refuse(py.E_RuntimeError, "%.200s", "out of memory", 0, 0);
  return new_ref(py._Py_NoneStruct);
}
#endif
static void* function_of_setup(const char* name) { /* borrowed */
  void *k = made(py.PyUnicode_InternFromString(name)), *f = py.PyDict_GetItemWithError(module_dict, k);
  py.Py_DecRef(k);
  return f;
}
static void run_setup(const CyLoc* loc) {
  static PyDef out = { "write", write_out, METH_FASTCALL_KEYWORDS, NULL }, err = { "write", write_err, METH_FASTCALL_KEYWORDS, NULL },
               flush = { "flush", flush_out, METH_FASTCALL_KEYWORDS, NULL };
#ifndef _WIN32
  static PyDef change = { "change", change_env, METH_FASTCALL_KEYWORDS, NULL };
  void* changes = made(py.PyCFunction_NewEx(&change, NULL, NULL));
#else
  void* changes = new_ref(py._Py_NoneStruct);
#endif
  void* b = made(py.PyImport_ImportModule("builtins"));
  builtins = new_ref(py.PyModule_GetDict(b));
  fn_globals = made(py.PyObject_GetAttrString(b, "globals"));
  fn_locals = made(py.PyObject_GetAttrString(b, "locals"));
  module_dict = made(py.PyDict_New());
  void* main_module = made(py.PyImport_ImportModule("__main__"));
  main_dict = new_ref(py.PyModule_GetDict(main_module));
  py.Py_DecRef(main_module);
  py.PyDict_SetItem(module_dict, made(py.PyUnicode_InternFromString("__builtins__")), b);
  void* code = made(py.Py_CompileString(setup_code, "<cypra>", FILE_INPUT));
  py.Py_DecRef(made(py.PyEval_EvalCode(code, module_dict, module_dict)));
  py.Py_DecRef(code);
  void* argv = made(py.PyList_New(cy_argc));
  for (int i = 0; i < cy_argc; i++)
    py.PyList_SetItem(argv, i, made(py.PyUnicode_DecodeUTF8(cy_argv[i], (i64)strlen(cy_argv[i]), "surrogateescape")));
  void *exe = made(py.PyUnicode_DecodeUTF8(place.exe, (i64)strlen(place.exe), "surrogateescape"));
  void *home = made(py.PyUnicode_DecodeUTF8(place.home, (i64)strlen(place.home), "surrogateescape"));
  void* r = CALL(function_of_setup("start"), argv, exe, home, made(py.PyCFunction_NewEx(&out, NULL, NULL)), made(py.PyCFunction_NewEx(&err, NULL, NULL)),
                 made(py.PyCFunction_NewEx(&flush, NULL, NULL)), changes);
  if (!r) cy_py_fail(loc);
  py.Py_DecRef(r); py.Py_DecRef(argv); py.Py_DecRef(exe); py.Py_DecRef(home); py.Py_DecRef(b);
}

/* Runs in cy_exit. Inside a callback the frames of Python are still on the stack, so there Python is not taken down. */
static void shut_down(void) {
  if (state != RUNNING || !here()) return;
  py.PyErr_Clear();
  void *f = module_dict ? function_of_setup("end") : NULL, *r = f ? call(f, 0, NULL) : NULL;
  if (f && !r) py.PyErr_WriteUnraisable(f);
  py.Py_DecRef(r);
  if (depth) { state = CLOSED; return; }
  forget_last();
  py.Py_DecRef(cleared);
  cleared = NULL;
  /* As at the end of a Python program every object goes, so that files are closed and __del__ methods run: first the garbage, which
     may still call Cypra functions, then everything. */
  cy_gc_collect();
  release_queue();
  state = ENDING;
  cy_py_keep = NULL;
  cy_heap_finish();
  release_queue();
  for (u32 i = 0; i < 3; i++) fixed[i].o = NULL;
  py.Py_FinalizeEx();
  state = CLOSED;
}

static void start(const CyLoc* loc) {
  static bool tried;
  if (!tried) {
    tried = true;
    set_here();
    if (find_python() && load_symbols() && initialize()) {
#define D(name) if (py.E_##name) py.E_##name = *(void**)py.E_##name;
      PY_EXCEPTIONS(D)
#undef D
      state = RUNNING;
      fixed[0] = (CyPy){ { CY_T_PY, 0 }, py._Py_NoneStruct };
      fixed[1] = (CyPy){ { CY_T_PY, 0 }, py._Py_TrueStruct };
      fixed[2] = (CyPy){ { CY_T_PY, 0 }, py._Py_FalseStruct };
      cy_exit_hook = shut_down;
      mem.most = physical_memory() / 4;
      mem_reset();
      mem.pause = ticks_per_ms() / 10;
      run_setup(loc);
      return;
    }
  }
  cy_raise(CY_E_RUNTIME, loc, "%s", trouble);
}
