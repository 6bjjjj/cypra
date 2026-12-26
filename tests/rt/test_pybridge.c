/* Tests of runtime/pybridge.c with a real Python and its libraries.
     gcc -std=gnu17 -O2 -Iruntime tests/rt/test_pybridge.c runtime/{pybridge,gc,str,os}.c -o test_pybridge && ./test_pybridge
   Add -DCY_MT runtime/thread.c for the threaded runtime; -lpthread -ldl -lm on Linux. Groups of tests are chosen by name:
     test_pybridge core errors calls memory hostile leaks libs process bench
   Without a name everything except bench runs. Tests of libraries that are not installed are skipped. "process" starts this program
   again for everything that ends a process: exit codes, output order, finding Python. CY_GC_STRESS=1 in the environment collects at
   every allocation. CYPRA_PYTHON chooses the interpreter. */
#include "pybridge.h"
#include "internal.h"
#include <stdio.h>
#include <stdlib.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <psapi.h>
#undef FAILED
#endif

f64 cys_time_mono(void); CyR cys_getenv(CyS); void cys_setenv(CyS, CyS); CyR cys_cwd(void); CyR cys_tempdir(void);
i64 cys_run(CyListStr*, CyS); i64 cys_run_code(i64); CyR cys_run_out(i64); CyR cys_run_err(i64); void cys_run_free(i64);
void cys_chdir(CyS); bool cys_exists(CyS); void cys_mkdir(CyS, bool); CyR cys_abspath(CyS);
#define LEN(s) cy_s_size(s)
#define DATA(s) CY_S_DATA(s)
#define cys_getenv(...) cy_s(cys_getenv(__VA_ARGS__))
#define cys_cwd(...) cy_s(cys_cwd(__VA_ARGS__))
#define cys_tempdir(...) cy_s(cys_tempdir(__VA_ARGS__))
#define cys_run_out(...) cy_s(cys_run_out(__VA_ARGS__))
#define cys_run_err(...) cy_s(cys_run_err(__VA_ARGS__))
#define cys_abspath(...) cy_s(cys_abspath(__VA_ARGS__))

/* ---- what the compiler would emit */
typedef struct Exit { CyExc base; i64 code, kind; } Exit; /* SystemExit in std/prelude.cyp: _status, _kind */
_Static_assert(sizeof(CyExc) == 48, "a new field of CyExc: add it to exc_ptrs when it is a text, and to the classes of this file that have fields of their own");
static const u32 exc_ptrs[4] = { offsetof(CyExc, message) + 1, offsetof(CyExc, detail) + 1, offsetof(CyPyExc, kind) + 1, offsetof(CyPyExc, traceback) + 1 };
#define EXC(name, parent) { name, CY_RECORD, sizeof(CyExc), 2, exc_ptrs, parent, 0, 0 }
#define E(k) (CY_T_USER + CY_E_##k)
enum { T_NOTIMPL = CY_T_USER + CY_E_COUNT, T_PYERR, T_PARSE };
const CyType cy_types[] = { CY_BUILTIN_TYPES,
  EXC("Exception", 0), EXC("ValueError", E(EXCEPTION)), EXC("IndexError", E(EXCEPTION)), EXC("KeyError", E(EXCEPTION)),
  EXC("TypeError", E(EXCEPTION)), EXC("ZeroDivisionError", E(EXCEPTION)), EXC("OverflowError", E(EXCEPTION)),
  EXC("NoneError", E(EXCEPTION)), EXC("OSError", E(EXCEPTION)), EXC("FileNotFoundError", E(OS)), EXC("RuntimeError", E(EXCEPTION)),
  EXC("AssertionError", E(EXCEPTION)), EXC("MemoryError", E(EXCEPTION)), EXC("EOFError", E(EXCEPTION)), EXC("StopIteration", E(EXCEPTION)),
  { "SystemExit", CY_RECORD, sizeof(Exit), 2, exc_ptrs, E(EXCEPTION), 0, 0 },
  EXC("NameError", E(EXCEPTION)), EXC("UnboundLocalError", E(NAME)), EXC("AttributeError", E(EXCEPTION)),
  EXC("PermissionError", E(OS)), EXC("FileExistsError", E(OS)), EXC("IsADirectoryError", E(OS)), EXC("NotADirectoryError", E(OS)),
  EXC("ConnectionRefusedError", E(OS)), EXC("ConnectionResetError", E(OS)), EXC("BrokenPipeError", E(OS)), EXC("TimeoutError", E(OS)),
  EXC("UnicodeDecodeError", E(VALUE)), EXC("KeyboardInterrupt", 0),
  EXC("NotImplementedError", E(RUNTIME)),
  { "PythonError", CY_RECORD, sizeof(CyPyExc), 4, exc_ptrs, E(EXCEPTION), 0, 0 },
  EXC("ParseError", E(VALUE)) }; /* a class of the program */
const u32 cy_type_count = sizeof cy_types / sizeof *cy_types;
const u32 cy_exc_tid[CY_E_COUNT] = { E(EXCEPTION), E(VALUE), E(INDEX), E(KEY), E(TYPE), E(ZERODIV), E(OVERFLOW), E(NONE), E(OS),
                                     E(FILENOTFOUND), E(RUNTIME), E(ASSERT), E(MEMORY), E(EOF), E(STOPITER), E(EXIT), E(NAME), E(UNBOUND), E(ATTRIBUTE),
                                     E(PERMISSION), E(EXISTS), E(ISDIR), E(NOTDIR), E(REFUSED), E(RESET), E(PIPE), E(TIMEOUT), E(UNICODE), E(INTERRUPT) };
_Static_assert(CY_E_COUNT == 29, "a new kind of error needs a row in both tables");
const u32 cy_py_error_tid = T_PYERR;
static CyPy *g_env, *g_box;             /* globals of the program: a dict for eval(); something that lives until the end */
static CyS g_self;
void** const cy_globals[] = { (void**)&cy_py_keep, (void**)&g_env, (void**)&g_box, (void**)((char*)&g_self + 1) };
const u32 cy_global_count = 4;
const CyFuncInfo cy_funcs[] = { { 0 } };
const u32 cy_func_count = 0;

/* ---- helpers */
static int checks, failures;
static const CyLoc here = { "test.cyp", "test", 7, 3 };
#define L (&here)
#define FAILED(...) do { failures++; cy_out_flush(); fprintf(stderr, "FAILED %s:%d: ", __FILE__, __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } while (0)
#define CHECK(c) do { checks++; if (!(c)) FAILED("%s", #c); } while (0)
#define CHECK_STR(s, z) do { CyS s_ = (s); checks++; if (!eq(s_, z)) FAILED("got \"%.*s\"", (int)(LEN(s_) < 900 ? LEN(s_) : 900), DATA(s_)); } while (0)
#define CHECK_HAS(s, z) do { CyS s_ = (s); checks++; if (!has(s_, z)) FAILED("\"%s\" is not in \"%.*s\"", z, (int)(LEN(s_) < 2000 ? LEN(s_) : 2000), DATA(s_)); } while (0)
/* The statement must raise an exception of this type; its message is compared (RAISES) or searched (RAISES_HAS). */
#define RAISES_AS(check, t, text, stmt) do { CyHandler h_; if (CY_TRY(h_)) { stmt; CY_POP(h_); checks++; FAILED("no exception from %s", #stmt); } \
  else { checks++; if (h_.exc->h.tid != (u32)(t)) FAILED("%s: %.*s", cy_types[h_.exc->h.tid].name, (int)LEN(h_.exc->message), DATA(h_.exc->message)); \
         check(h_.exc->message, text); last = h_.exc; } } while (0)
#define RAISES(t, text, stmt) RAISES_AS(CHECK_STR, t, text, stmt)
#define RAISES_HAS(t, text, stmt) RAISES_AS(CHECK_HAS, t, text, stmt)
#define N(s) ({ static CyPyName n_ = { s, 0 }; &n_; })
#define ARGS(...) (CyPy*[]){ __VA_ARGS__ }
#define M0(o, name) cy_py_method(o, N(name), NULL, 0, NULL, 0, L)
#define M(o, name, ...) cy_py_method(o, N(name), ARGS(__VA_ARGS__), sizeof(ARGS(__VA_ARGS__)) / sizeof(void*), NULL, 0, L)
#define CALL(f, ...) cy_py_call(f, ARGS(__VA_ARGS__), sizeof(ARGS(__VA_ARGS__)) / sizeof(void*), NULL, 0, L)
#define ATTR(o, name) cy_py_attr(o, N(name), L)
static CyExc* last;                     /* only valid until the next allocation */

static CyS S(const char* z) { return cy_str_z(z); }
static bool eq(CyS s, const char* z) { return LEN(s) == (i64)strlen(z) && !memcmp(DATA(s), z, (size_t)LEN(s)); }
static bool has(CyS s, const char* z) { return cy_str_contains(s, S(z)); }
static CyPy* I(i64 v) { return cy_py_box(cy_py_from_int(v), L); }
static CyPy* D(f64 v) { return cy_py_box(cy_py_from_float(v), L); }
static CyPy* T(const char* z) { return cy_py_box(cy_py_from_str(S(z)), L); }
static CyPy* ev(const char* source) { return cy_py_builtin(N("eval"), ARGS(T(source), g_env), 2, L); }
static void ex(const char* source) { cy_py_builtin(N("exec"), ARGS(T(source), g_env), 2, L); }
static bool installed(const char* module) {
  CyHandler h;
  if (CY_TRY(h)) { cy_py_import(module, L); CY_POP(h); return true; }
  printf("  (%s is not installed: skipped)\n", module);
  return false;
}
static bool is_env(const char* name) { CyS v = cys_getenv(S(name)); return cy_s_truth(v); }
static f64 now(void) { return cys_time_mono(); }
static f64 memory_mb(bool peak) {
#ifdef _WIN32
  PROCESS_MEMORY_COUNTERS c;
  K32GetProcessMemoryInfo(GetCurrentProcess(), &c, sizeof c);
  return (f64)(peak ? c.PeakPagefileUsage : c.PagefileUsage) / 1048576;
#else
  (void)peak;
  return 0;
#endif
}
static void begin(void) { if (!g_env) { g_env = cy_py_box(cy_py_new_dict(), L); ex("import sys, os, io, gc, weakref, threading, collections, array, json"); } }

static void* new_ref(CyPy* b) { CyPy* w = cy_py_wrap(b->o); void* o = w->o; w->o = NULL; __asm__ volatile("" : : "r"(b)); return o; } /* as in gen.h */

/* ---- the basic operations */
static void test_import(void) {
  begin();
  CHECK_STR(cy_py_type_name(cy_py_import("os", L)), "module");
  CHECK_STR(cy_py_str(CALL(cy_py_import("os.path.basename", L), T("a/b.txt")), L), "b.txt");
  CHECK_STR(cy_py_type_name(cy_py_import("xml.etree.ElementTree", L)), "module");         /* nested, loaded one by one */
  CHECK_STR(cy_py_type_name(cy_py_import("xml.etree.ElementTree.Element", L)), "type");
  CHECK_STR(cy_py_str(ATTR(cy_py_import("collections.OrderedDict.fromkeys", L), "__name__"), L), "fromkeys");
  /* a package that hides its module behind a function of the same name, as sympy does: "from pkg import thing" gives the function */
  ex("import types\nm = types.ModuleType('hiding'); m.__path__ = []; m.thing = len\nsys.modules['hiding'] = m\nsys.modules['hiding.thing'] = types.ModuleType('hiding.thing')");
  CHECK_STR(cy_py_type_name(cy_py_import("hiding.thing", L)), "builtin_function_or_method");
  RAISES_HAS(T_PYERR, "ModuleNotFoundError: No module named 'no_such_library'\nhint: install it with: ", cy_py_import("no_such_library.sub", L));
  CHECK_HAS(last->message, " -m pip install no_such_library");
  CHECK_HAS(last->message, "python");
  RAISES(T_PYERR, "AttributeError: module 'os' has no attribute 'nothing'", cy_py_import("os.nothing", L));
  CHECK_STR(((CyPyExc*)last)->kind, "AttributeError");
  CHECK(last->loc == L);
  RAISES(T_PYERR, "AttributeError: module 'xml' has no attribute 'nothing'", cy_py_import("xml.nothing", L));
  /* a module that fails while it is loaded keeps its own error */
  ex("import tempfile\nd = tempfile.mkdtemp(); os.mkdir(d + '/pkg_x')\nopen(d + '/pkg_x/__init__.py', 'w').close()\n"
     "with open(d + '/pkg_x/bad.py', 'w') as f: f.write('import yaml_not_here')\n"
     "with open(d + '/pkg_x/worse.py', 'w') as f: f.write('1 / 0')\nsys.path.append(d)");
  RAISES_HAS(T_PYERR, "No module named 'yaml_not_here'\nhint:", cy_py_import("pkg_x.bad", L));
  RAISES(E(ZERODIV), "division by zero", cy_py_import("pkg_x.worse", L));
  ex("sys.path.remove(d)\nimport shutil; shutil.rmtree(d)");
}

static void test_ops(void) {
  begin();
  CyPy *a = I(17), *b = I(5), *l = ev("[1, 2, 3]");
  static const struct { i32 op; const char* want; } ops[] = { { CY_PY_ADD, "22" }, { CY_PY_SUB, "12" }, { CY_PY_MUL, "85" }, { CY_PY_DIV, "3.4" },
    { CY_PY_FLOORDIV, "3" }, { CY_PY_MOD, "2" }, { CY_PY_POW, "1419857" }, { CY_PY_AND, "1" }, { CY_PY_OR, "21" }, { CY_PY_XOR, "20" },
    { CY_PY_SHL, "544" }, { CY_PY_SHR, "0" } };
  for (size_t i = 0; i < sizeof ops / sizeof *ops; i++) {
    CHECK_STR(cy_py_str(cy_py_binary(ops[i].op, false, a, b, L), L), ops[i].want);
    CHECK_STR(cy_py_str(cy_py_binary(ops[i].op, true, a, b, L), L), ops[i].want);
  }
  ex("class Mat:\n  def __matmul__(self, o): return 'matmul'\n  def __imatmul__(self, o): return 'imatmul'\nmat = Mat()");
  CHECK_STR(cy_py_str(cy_py_binary(CY_PY_MATMUL, false, ev("mat"), a, L), L), "matmul");
  CHECK_STR(cy_py_str(cy_py_binary(CY_PY_MATMUL, true, ev("mat"), a, L), L), "imatmul");
  CyPy* same = cy_py_binary(CY_PY_ADD, true, l, ev("[4]"), L); /* in place: the same list */
  CHECK(cy_py_is(same, l) && cy_py_len(l, L) == 4);
  CHECK(!cy_py_is(cy_py_binary(CY_PY_ADD, false, l, l, L), l));
  CHECK_STR(cy_py_str(cy_py_unary(CY_PY_NEG, a, L), L), "-17");
  CHECK_STR(cy_py_str(cy_py_unary(CY_PY_POS, a, L), L), "17");
  CHECK_STR(cy_py_str(cy_py_unary(CY_PY_INVERT, a, L), L), "-18");
  CHECK_STR(cy_py_str(cy_py_unary(CY_PY_ABS, I(-3), L), L), "3");
  RAISES(E(TYPE), "unsupported operand type(s) for +: 'int' and 'str'", cy_py_binary(CY_PY_ADD, false, a, T("x"), L));
  RAISES_HAS(E(ZERODIV), " by zero", cy_py_binary(CY_PY_MOD, false, a, I(0), L));

  for (i32 op = CY_PY_LT; op <= CY_PY_GE; op++) {
    bool want = op == CY_PY_NE || op == CY_PY_GT || op == CY_PY_GE;
    CHECK(cy_py_test(op, a, b, L) == want);
    CHECK(cy_py_truth(cy_py_compare(op, a, b, L), L) == want);
  }
  CyPy* nan = D(NAN);
  CHECK(!cy_py_test(CY_PY_EQ, nan, nan, L) && cy_py_test(CY_PY_NE, nan, nan, L)); /* the same object, but not equal */
  RAISES(E(TYPE), "'<' not supported between instances of 'int' and 'str'", cy_py_test(CY_PY_LT, a, T("x"), L));
  RAISES(E(TYPE), "'<' not supported between instances of 'int' and 'str'", cy_py_compare(CY_PY_LT, a, T("x"), L));
  CHECK(cy_py_truth(l, L) && !cy_py_truth(ev("[]"), L) && !cy_py_truth(ev("None"), L));
  CHECK(cy_py_is_none(ev("None")) && !cy_py_is_none(a) && cy_py_is(ev("None"), cy_py_box(cy_py_none(), L)));
  CHECK(cy_py_contains(l, I(4), L) && !cy_py_contains(l, I(9), L));
  RAISES_HAS(E(TYPE), "is not ", cy_py_contains(a, b, L));
  CHECK(cy_py_len(T("\xD8\xB3\xD9\x84\xD8\xA7\xD9\x85"), L) == 4);
  RAISES(E(TYPE), "object of type 'int' has no len()", cy_py_len(a, L));
  CHECK(cy_py_hash(T("key"), L) == cy_py_hash(T("key"), L) && cy_py_hash(I(0), L) != 0 && cy_py_hash(I(1), L) != cy_py_hash(I(2), L));
  CHECK(cy_py_hash(I(1), L) == cy_py_hash(D(1.0), L));
  RAISES_HAS(E(TYPE), "unhashable type: 'list'", cy_py_hash(l, L));

  /* items, slices, attributes */
  CHECK_STR(cy_py_str(cy_py_index(l, I(-1), L), L), "4");
  RAISES(E(INDEX), "list index out of range", cy_py_index(l, I(10), L));
  RAISES(E(KEY), "'nope'", cy_py_index(ev("{'a': 1}"), T("nope"), L));
  RAISES(E(KEY), "7", cy_py_index(ev("{'a': 1}"), I(7), L));
  cy_py_set_index(l, I(0), T("first"), L);
  cy_py_del_index(l, I(1), L);
  CHECK_STR(cy_py_repr(l, L), "['first', 3, 4]");
  RAISES(E(INDEX), "list assignment index out of range", cy_py_set_index(l, I(10), a, L));
  RAISES(E(INDEX), "list assignment index out of range", cy_py_del_index(l, I(10), L));
  CHECK_STR(cy_py_repr(cy_py_slice(NULL, I(2), NULL, L), L), "slice(None, 2, None)");
  CHECK_STR(cy_py_repr(cy_py_index(ev("list(range(10))"), cy_py_slice(I(1), I(8), I(3), L), L), L), "[1, 4, 7]");
  ex("class Box: pass\nbox = Box()");
  CyPy* o = ev("box");
  cy_py_set_attr(o, N("size"), a, L);
  CHECK(cy_py_to_int(ATTR(o, "size")->o, L) == 17);
  cy_py_del_attr(o, N("size"), L);
  RAISES(T_PYERR, "AttributeError: 'Box' object has no attribute 'size'", ATTR(o, "size"));
  RAISES_HAS(T_PYERR, "AttributeError: ", cy_py_del_attr(o, N("size"), L));
  RAISES_HAS(T_PYERR, "AttributeError: ", cy_py_set_attr(a, N("size"), a, L));

  /* calls */
  ex("def f(*args, **kw): return repr(args) + repr(sorted(kw.items()))");
  CyPy* f = ev("f");
  CHECK_STR(cy_py_str(cy_py_call(f, NULL, 0, NULL, 0, L), L), "()[]");
  CHECK_STR(cy_py_str(CALL(f, a, T("x")), L), "(17, 'x')[]");
  CyPyName* kw[] = { N("b"), N("a") };
  for (int i = 0; i < 3; i++) CHECK_STR(cy_py_str(cy_py_call(f, ARGS(a, I(1), I(2)), 1, kw, 2, L), L), "(17,)[('a', 2), ('b', 1)]");
  CHECK_STR(cy_py_str(cy_py_call(f, ARGS(a, I(1), I(2)), 2, kw + 1, 1, L), L), "(17, 1)[('a', 2)]");
  CyPyName* many[] = { N("k0"), N("k1"), N("k2"), N("k3"), N("k4"), N("k5"), N("k6"), N("k7") };
  CHECK_STR(cy_py_str(cy_py_call(f, ARGS(a, a, a, a, a, a, a, a), 0, many, 8, L), L),
            "()[('k0', 17), ('k1', 17), ('k2', 17), ('k3', 17), ('k4', 17), ('k5', 17), ('k6', 17), ('k7', 17)]");
  CHECK_STR(cy_py_str(cy_py_method(T("a-b-c"), N("replace"), ARGS(T("-"), T("+")), 2, NULL, 0, L), L), "a+b+c");
  CHECK_STR(cy_py_repr(cy_py_method(T("a b c"), N("split"), ARGS(I(1)), 0, (CyPyName*[]){ N("maxsplit") }, 1, L), L), "['a', 'b c']");
  CHECK_HAS(cy_py_str(M0(ev("box"), "__repr__"), L), "Box object at 0x");
  RAISES(T_PYERR, "AttributeError: 'str' object has no attribute 'nothing'", M0(T("x"), "nothing"));
  RAISES_HAS(E(TYPE), "takes no arguments (1 given)", M(T("x"), "upper", a));
  RAISES(E(TYPE), "'int' object is not callable", CALL(a, b));
  CHECK_STR(cy_py_str(cy_py_apply(f, ev("[1, 2]"), NULL, L), L), "(1, 2)[]");
  CHECK_STR(cy_py_str(cy_py_apply(f, ev("(i for i in 'ab')"), ev("{'z': 1}"), L), L), "('a', 'b')[('z', 1)]");
  CHECK_STR(cy_py_str(cy_py_apply(f, ev("()"), ev("collections.OrderedDict(q=2)"), L), L), "()[('q', 2)]");
  RAISES(E(TYPE), "'int' object is not iterable", cy_py_apply(f, a, NULL, L));
  RAISES_HAS(T_PYERR, "AttributeError: 'int' object has no attribute 'keys'", cy_py_apply(f, ev("()"), a, L));
  CHECK(cy_py_to_int(cy_py_builtin(N("max"), ARGS(a, b), 2, L)->o, L) == 17);
  RAISES(E(RUNTIME), "Python has no built-in function 'nothing'", cy_py_builtin(N("nothing"), NULL, 0, L));

  /* functions that look at the frame of their caller, where no Python code calls them: a line of __main__ does */
  cy_py_builtin(N("exec"), ARGS(T("main_x = 5")), 1, L);
  CHECK(cy_py_to_int(cy_py_builtin(N("eval"), ARGS(T("main_x + 1")), 1, L)->o, L) == 6);
  CHECK(cy_py_to_int(ATTR(cy_py_import("__main__", L), "main_x")->o, L) == 5);
  CHECK(cy_py_contains(cy_py_builtin(N("dir"), NULL, 0, L), T("main_x"), L));
  RAISES(T_PYERR, "NameError: name 'main_y' is not defined", cy_py_builtin(N("eval"), ARGS(T("main_y")), 1, L));
  ex("def caller(a, k=0): return sys._getframe(1).f_globals['__name__'], a, k\nclass Caller:\n  go = staticmethod(caller)");
  CHECK_STR(cy_py_str(CALL(ev("caller"), a), L), "('__main__', 17, 0)");
  CHECK_STR(cy_py_str(cy_py_method(ev("Caller()"), N("go"), ARGS(a, b), 1, (CyPyName*[]){ N("k") }, 1, L), L), "('__main__', 17, 5)");
  CHECK_STR(cy_py_str(cy_py_apply(ev("caller"), ev("(1,)"), ev("{'k': 2}"), L), L), "('__main__', 1, 2)");
  RAISES(E(VALUE), "call stack is not deep enough", CALL(ev("sys._getframe"), I(100)));
  ex("class Prop:\n  @property\n  def where(self): return sys._getframe(1).f_globals['__name__']");
  CHECK_STR(cy_py_str(ATTR(ev("Prop()"), "where"), L), "__main__");
  ex("class Seen(list):\n  def look(self, *a): self.append(sys._getframe(2).f_globals['__name__']); return self\n"
     "  __getitem__ = __setitem__ = __delitem__ = __iadd__ = __call__ = lambda self, *a: self.look()\nseen = Seen()");
  CyPy* seen = ev("seen");
  cy_py_index(seen, a, L); cy_py_set_index(seen, a, b, L); cy_py_del_index(seen, a, L); cy_py_binary(CY_PY_ADD, true, seen, a, L); CALL(seen, a);
  cy_py_apply(seen, ev("()"), NULL, L);
  CHECK_STR(cy_py_str(cy_py_builtin(N("list"), ARGS(seen), 1, L), L), "['__main__', '__main__', '__main__', '__main__', '__main__', '__main__']");

  /* iteration */
  CyPy *it = cy_py_iter(ev("(i * i for i in range(4))"), L), *x;
  i64 sum = 0;
  while ((x = cy_py_next(it, L))) sum += cy_py_to_int(x->o, L);
  CHECK(sum == 14 && !cy_py_next(it, L));
  RAISES(E(TYPE), "'int' object is not iterable", cy_py_iter(a, L));
  RAISES(E(TYPE), "'list' object is not an iterator", cy_py_next(l, L));
  ex("def gen():\n  yield 1\n  raise ValueError('inside')");
  it = cy_py_iter(ev("gen()"), L);
  CHECK(cy_py_next(it, L) != NULL);
  RAISES(E(VALUE), "inside", cy_py_next(it, L));

  /* text */
  CHECK_STR(cy_py_repr(T("it's"), L), "\"it's\"");
  CHECK_STR(cy_py_format(D(3.14159), S(".2f"), L), "3.14");
  CHECK_STR(cy_py_format(T("ab"), S(">5"), L), "   ab");
  CHECK_STR(cy_py_format(I(12), S(""), L), "12");
  RAISES_HAS(E(VALUE), "Unknown format code 'd'", cy_py_format(T("ab"), S("d"), L));
  ex("class BadStr:\n  def __str__(self): raise KeyError('k')\n  def __repr__(self): return 5\nbad = BadStr()");
  RAISES(E(KEY), "'k'", cy_py_str(ev("bad"), L));
  RAISES_HAS(E(TYPE), "__repr__ returned non-string", cy_py_repr(ev("bad"), L));
  CHECK_STR(cy_py_type_name(D(1)), "float");
  CHECK_STR(cy_py_type_name(ev("None")), "NoneType");

  /* types */
  static const struct { const char* source; int kinds; } is[] = {
    { "5", 1 << CY_PY_IS_INT }, { "True", 1 << CY_PY_IS_INT | 1 << CY_PY_IS_BOOL }, { "1.5", 1 << CY_PY_IS_FLOAT }, { "'s'", 1 << CY_PY_IS_STR },
    { "b's'", 1 << CY_PY_IS_BYTES }, { "[1]", 1 << CY_PY_IS_LIST }, { "(1,)", 1 << CY_PY_IS_TUPLE }, { "{}", 1 << CY_PY_IS_DICT },
    { "collections.OrderedDict()", 1 << CY_PY_IS_DICT }, { "{1}", 1 << CY_PY_IS_SET }, { "frozenset()", 0 }, { "None", 0 }, { "bytearray()", 0 } };
  for (size_t i = 0; i < sizeof is / sizeof *is; i++) {
    CyPy* v = ev(is[i].source);
    int got = 0;
    for (i32 k = CY_PY_IS_INT; k <= CY_PY_IS_SET; k++) got |= cy_py_isinstance(v, k) << k;
    CHECK(got == is[i].kinds);
  }
  CHECK(cy_py_isinstance_of(a, ev("(str, int)"), L) && !cy_py_isinstance_of(a, ev("str"), L));
  RAISES_HAS(E(TYPE), "isinstance() arg 2 must be a type", cy_py_isinstance_of(a, b, L));

  /* boxes */
  CyPy* w = cy_py_wrap(l->o);
  CHECK(w != l && cy_py_is(w, l));
  cy_py_drop(w);
  cy_py_drop(w);
  CyPy* none = ev("None");
  cy_py_drop(ev("None"));
  CHECK(new_ref(none) == none->o && new_ref(ev("True")) == ev("True")->o); /* leaves the box alone, although boxes of None may be shared */
  CHECK(cy_py_is_none(none) && cy_py_is_none(ev("None")) && cy_py_truth(ev("True"), L) && cy_py_len(l, L) == 3);
  RAISES(E(RUNTIME), "a Python function failed without raising an exception", cy_py_box(NULL, L));
}

/* ---- conversions */
static void test_scalars(void) {
  begin();
#define TO(kind, source) cy_py_to_##kind(ev(source)->o, L)
  static const i64 ints[] = { 0, 1, -1, 255, -256, 1 << 30, -(1 << 30), INT64_MAX, INT64_MIN, INT64_MAX - 1 };
  for (size_t i = 0; i < sizeof ints / sizeof *ints; i++) {
    CyPy* p = I(ints[i]);
    char text[32];
    snprintf(text, sizeof text, "%lld", (long long)ints[i]);
    CHECK_STR(cy_py_str(p, L), text);
    CHECK(cy_py_to_int(p->o, L) == ints[i] && cy_py_int(p, L) == ints[i]);
  }
  CHECK(TO(int, "True") == 1);
  RAISES(E(OVERFLOW), "the Python int 9223372036854775808 does not fit in int (64 bits)", TO(int, "2**63"));
  RAISES(E(OVERFLOW), "the Python int -9223372036854775809 does not fit in int (64 bits)", TO(int, "-2**63 - 1"));
  RAISES(E(OVERFLOW), "a Python int of 20001 bits does not fit in int (64 bits)", TO(int, "2**20000"));
  RAISES(E(TYPE), "expected int from Python but got float", TO(int, "1.0"));
  RAISES(E(TYPE), "expected int from Python but got str", TO(int, "'5'"));
  RAISES(E(TYPE), "expected int from Python but got None", TO(int, "None"));
  ex("class Idx:\n  def __index__(self): return -1\nclass BadIdx:\n  def __index__(self): raise KeyError('i')\n"
     "class F:\n  def __float__(self): return -1.0\nclass BadF:\n  def __float__(self): raise ValueError('f')");
  CHECK(TO(int, "Idx()") == -1);
  RAISES(E(KEY), "'i'", TO(int, "BadIdx()"));

  CHECK(TO(uint, "2**64 - 1") == UINT64_MAX && TO(uint, "0") == 0 && TO(uint, "2**63") == (u64)1 << 63 && TO(uint, "True") == 1);
  CHECK_STR(cy_py_str(cy_py_box(cy_py_from_uint(UINT64_MAX), L), L), "18446744073709551615");
  RAISES(E(OVERFLOW), "the Python int -1 does not fit in u64", TO(uint, "-1"));
  RAISES(E(OVERFLOW), "the Python int 18446744073709551616 does not fit in u64", TO(uint, "2**64"));
  RAISES(E(OVERFLOW), "the Python int -36893488147419103232 does not fit in u64", TO(uint, "-2**65"));
  RAISES(E(TYPE), "expected u64 from Python but got float", TO(uint, "1.5"));

  CHECK(TO(float, "1.5") == 1.5 && TO(float, "-1.0") == -1.0 && TO(float, "3") == 3.0 && TO(float, "True") == 1.0 && TO(float, "F()") == -1.0);
  CHECK(isnan(TO(float, "float('nan')")) && TO(float, "float('-inf')") == -INFINITY && signbit(TO(float, "-0.0")));
  RAISES(E(TYPE), "expected float from Python but got str", TO(float, "'1.5'"));
  RAISES(E(TYPE), "expected float from Python but got complex", TO(float, "1j"));
  RAISES(E(TYPE), "expected float from Python but got None", TO(float, "None"));
  RAISES(E(OVERFLOW), "int too large to convert to float", TO(float, "10**400"));
  RAISES(E(VALUE), "f", TO(float, "BadF()"));

  CHECK(TO(bool, "True") && !TO(bool, "False"));
  RAISES(E(TYPE), "expected bool from Python but got int", TO(bool, "1"));
  RAISES(E(TYPE), "expected bool from Python but got None", TO(bool, "None"));
  CHECK(cy_py_box(cy_py_from_bool(true), L)->o != cy_py_box(cy_py_from_bool(false), L)->o);

  CHECK(cy_py_int(ev("'12'"), L) == 12 && cy_py_int(ev("-3.9"), L) == -3 && cy_py_float(ev("' 2.5 '"), L) == 2.5 && cy_py_float(ev("2"), L) == 2.0);
  RAISES(E(VALUE), "invalid literal for int() with base 10: 'abc'", cy_py_int(ev("'abc'"), L));
  RAISES(E(OVERFLOW), "cannot convert float infinity to integer", cy_py_int(ev("float('inf')"), L));
  RAISES(E(OVERFLOW), "the Python int 1000000000000000019884624838656 does not fit in int (64 bits)", cy_py_int(ev("1e30"), L));
  RAISES(E(VALUE), "could not convert string to float: 'x'", cy_py_float(ev("'x'"), L));

  /* text: Arabic, beyond the BMP, embedded NUL, halves of surrogate pairs */
  const char arabic[] = "\xD9\x85\xD8\xB1\xD8\xAD\xD8\xA8\xD8\xA7 \xF0\x9F\x90\x8D";
  CyS s = cy_str_new("a\0b", 3);
  CHECK_STR(cy_py_str(T(arabic), L), arabic);
  CHECK(cy_py_len(T(arabic), L) == 7);
  CyPy* z = cy_py_box(cy_py_from_str(s), L);
  CHECK(cy_py_len(z, L) == 3 && cy_str_eq(cy_py_to_str(z->o, L), s));
  CHECK_STR(TO(str, "''"), "");
  CHECK_STR(TO(str, "'x'"), "x");
  CHECK_STR(TO(str, "'\\u0633'"), "\xD8\xB3");
  CHECK_STR(TO(str, "'a\\ud800b'"), "a\xEF\xBF\xBD" "b");
  CHECK_STR(TO(str, "'\\ud83d\\udc0d!'"), "\xF0\x9F\x90\x8D!");
  RAISES(E(TYPE), "expected str from Python but got bytes", TO(str, "b'x'"));
  RAISES(E(TYPE), "expected str from Python but got None", TO(str, "None"));

  /* bytes */
  CyListU8* b = TO(bytes, "b'a\\0\\xff'");
  CHECK(CY_LEN(b) == 3 && b->data[2] == 255);
  CHECK_STR(cy_py_repr(cy_py_box(cy_py_from_bytes(b), L), L), "b'a\\x00\\xff'");
  CHECK(CY_LEN(TO(bytes, "b''")) == 0);
  CHECK_STR(cy_py_repr(cy_py_box(cy_py_from_bytes(TO(bytes, "b''")), L), L), "b''");
  CHECK(CY_LEN(TO(bytes, "bytearray(b'xyz')")) == 3);
  b = TO(bytes, "memoryview(b'0123456789')[::-3]");
  CHECK(CY_LEN(b) == 4 && !memcmp(b->data, "9630", 4));
  RAISES(E(TYPE), "expected bytes from Python but got str", TO(bytes, "'x'"));
  RAISES(E(TYPE), "expected bytes from Python but got array", TO(bytes, "array.array('d', [1.0])"));
}

static void test_containers(void) {
  begin();
  void* t = cy_py_new_tuple(2);
  cy_py_tuple_put(t, 0, cy_py_from_int(1));
  cy_py_tuple_put(t, 1, cy_py_from_str(S("two")));
  void *l = cy_py_new_list(2), *d = cy_py_new_dict(), *s = cy_py_new_set();
  cy_py_list_put(l, 0, t);
  cy_py_list_put(l, 1, cy_py_none());
  cy_py_set_put(s, cy_py_from_int(3));
  cy_py_set_put(s, cy_py_from_int(3));
  cy_py_dict_put(d, cy_py_from_str(S("list")), l);
  cy_py_dict_put(d, cy_py_from_int(4), s);
  CyPy* dict = cy_py_box(d, L);
  CHECK_STR(cy_py_repr(dict, L), "{'list': [(1, 'two'), None], 4: {3}}");
  RAISES_HAS(E(TYPE), "unhashable type: 'list'", cy_py_dict_put(dict->o, cy_py_new_list(0), cy_py_none()));
  RAISES_HAS(E(TYPE), "unhashable type: 'list'", cy_py_set_put(cy_py_box(cy_py_new_set(), L)->o, cy_py_new_list(0)));

  CyPy* p = cy_py_pairs(dict->o, L);
  CHECK(cy_py_count(p) == 4 && cy_py_to_int(cy_py_item(p, 2), L) == 4);
  CHECK_STR(cy_py_to_str(cy_py_item(p, 0), L), "list");
  ex("od = collections.OrderedDict([(1, 'a'), (2, 'b')]); od.move_to_end(1)\nimport types");
  CHECK_STR(cy_py_repr(cy_py_pairs(ev("od")->o, L), L), "(2, 'b', 1, 'a')");
  CHECK_STR(cy_py_repr(cy_py_pairs(ev("types.MappingProxyType({'x': 1})")->o, L), L), "('x', 1)");
  CHECK(cy_py_count(cy_py_pairs(ev("{}")->o, L)) == 0);
  RAISES(E(TYPE), "expected dict from Python but got list", cy_py_pairs(ev("[1]")->o, L));

  CHECK_STR(cy_py_repr(cy_py_elements(ev("[1, 2]")->o, -1, "list[int]", L), L), "(1, 2)");
  CHECK_STR(cy_py_repr(cy_py_elements(ev("(i for i in range(3))")->o, 3, "x", L), L), "(0, 1, 2)");
  CHECK_STR(cy_py_repr(cy_py_elements(ev("{7}")->o, 1, "x", L), L), "(7,)");
  RAISES(E(VALUE), "expected tuple[int, int] from Python, which has 2 elements, but got 3", cy_py_elements(ev("[1, 2, 3]")->o, 2, "tuple[int, int]", L));
  RAISES(E(TYPE), "expected list[int] from Python but got int", cy_py_elements(ev("5")->o, -1, "list[int]", L));
  RAISES(E(TYPE), "expected list[str] from Python but got str", cy_py_elements(ev("'abc'")->o, -1, "list[str]", L));
  RAISES(E(TYPE), "expected a sequence from Python but got dict", cy_py_elements(ev("{}")->o, -1, NULL, L));
  RAISES(E(TYPE), "expected a sequence from Python but got bytes", cy_py_elements(ev("b'x'")->o, -1, NULL, L));
  ex("def typed():\n  yield 1\n  raise TypeError('from the generator')");
  RAISES(E(TYPE), "from the generator", cy_py_elements(ev("typed()")->o, -1, "list[int]", L));

  f64 f[] = { 1.5, -2.0, INFINITY };
  i64 n = 3, i[] = { 1, INT64_MIN, 3 }, back[8];
  CHECK_STR(cy_py_repr(cy_py_box(cy_py_list_f64(f, 3), L), L), "[1.5, -2.0, inf]");
  CHECK_STR(cy_py_repr(cy_py_box(cy_py_list_i64(i, 3), L), L), "[1, -9223372036854775808, 3]");
  CHECK_STR(cy_py_repr(cy_py_box(cy_py_list_f64(NULL, 0), L), L), "[]");
  CHECK(cy_py_copy_i64(ev("array.array('h', [5, -6])")->o, NULL, &n, L) && n == 2);
  CHECK(cy_py_copy_i64(ev("array.array('h', [5, -6])")->o, back, &n, L) && back[0] == 5 && back[1] == -6);
  CHECK(cy_py_copy_f64(ev("memoryview(array.array('d', [1, 2, 3, 4]))[::2]")->o, f, &n, L) && n == 2 && f[1] == 3.0);
  CHECK(!cy_py_copy_i64(ev("array.array('d', [1])")->o, back, &n, L));
  CHECK(!cy_py_copy_f64(ev("[1.0]")->o, f, &n, L) && !cy_py_copy_f64(ev("b'abc'")->o, f, &n, L) && !cy_py_copy_f64(ev("'abc'")->o, f, &n, L));
}

#define COPY(kind, o, out) (n = 2000, cy_py_copy_##kind(o, out, &n, L))
static void test_numpy(void) {
  if (!installed("numpy")) return;
  begin();
  ex("import numpy as np");
  static const char* const ints[] = { "int8", "uint8", "int16", "uint16", "int32", "uint32", "int64", "uint64", "intp", "longlong" };
  char src[256];
  for (size_t k = 0; k < sizeof ints / sizeof *ints; k++) {
    snprintf(src, sizeof src, "np.%s(100)", ints[k]);
    CHECK(TO(int, src) == 100 && TO(uint, src) == 100 && TO(float, src) == 100.0);
  }
  CHECK(TO(float, "np.float32(0.5)") == 0.5 && TO(float, "np.float16(0.5)") == 0.5 && TO(float, "np.longdouble(0.5)") == 0.5 && TO(float, "np.array(2.5)") == 2.5);
  CHECK(TO(int, "np.array(3)") == 3 && TO(uint, "np.uint64(2**64 - 1)") == UINT64_MAX);
  CHECK(TO(bool, "np.bool_(True)") && !TO(bool, "np.array([1, 2])[0] > 5"));
  RAISES(E(OVERFLOW), "the Python int 18446744073709551615 does not fit in int (64 bits)", TO(int, "np.uint64(2**64 - 1)"));
  RAISES(E(TYPE), "expected int from Python but got float64", TO(int, "np.float64(1.0)"));
  RAISES(E(TYPE), "expected int from Python but got ndarray", TO(int, "np.array([1, 2])"));
  RAISES(E(TYPE), "expected float from Python but got ndarray", TO(float, "np.array([1.0, 2.0])"));
  RAISES(E(TYPE), "expected bool from Python but got int64", TO(bool, "np.int64(1)"));
  CHECK_STR(TO(str, "np.str_('np')"), "np");
  RAISES_HAS(E(VALUE), "The truth value of an array", cy_py_truth(ev("np.arange(3) > 1"), L));
  CHECK_STR(cy_py_str(cy_py_compare(CY_PY_GT, ev("np.arange(3)"), I(1), L), L), "[False False  True]");

  /* every element type, both byte orders, strides, read-only and empty arrays */
  static const char* const types[] = { "i1", "u1", "<i2", ">i2", "<u2", ">u2", "<i4", ">i4", "<u4", ">u4", "<i8", ">i8", "<u8", ">u8", "?",
                                       "<f2", ">f2", "<f4", ">f4", "<f8", ">f8", "g" };
  f64 f[2000]; i64 v[2000], n = 2000; /* n: room on entry, length afterwards; COPY sets the room */
  for (size_t k = 0; k < sizeof types / sizeof *types; k++) {
    bool is_float = strchr("fg", types[k][strlen(types[k]) - (types[k][0] == '<' || types[k][0] == '>' ? 2 : 1)]) != NULL, is_bool = *types[k] == '?';
    for (int form = 0; form < 4; form++) {
      static const char* const forms[] = { "np.arange(%s, dtype='%s')", "np.arange(%s, dtype='%s')[::-3]", "np.arange(%s, dtype='%s').reshape(1, -1)[0]", "np.arange(%s, dtype='%s')[:0]" };
      const i64 len = is_bool ? 2 : 100, step = form == 1 ? -3 : 1, want = form == 3 ? 0 : form == 1 ? (len + 2) / 3 : len, first = form == 1 ? len - 1 : 0;
      snprintf(src, sizeof src, forms[form], is_bool ? "2" : "100", types[k]);
      CyPy* a = ev(src);
      bool ok = cy_py_copy_f64(a->o, NULL, &n, L) && n == want && COPY(f64, a->o, f) && n == want;
      for (i64 i = 0; i < want && ok; i++) ok = f[i] == (f64)(first + i * step);
      if (is_float) ok = ok && !COPY(i64, a->o, v);
      else {
        ok = ok && COPY(i64, a->o, v) && n == want;
        for (i64 i = 0; i < want && ok; i++) ok = v[i] == first + i * step;
      }
      checks++;
      if (!ok) FAILED("%s (n = %lld, got %g %g ...)", src, (long long)n, f[0], f[1]);
    }
  }
  CHECK(COPY(f64, ev("np.arange(1500, dtype='>i4')[::-1]")->o, f) && n == 1500 && f[0] == 1499 && f[1499] == 0 && f[600] == 899); /* several pieces */
  CHECK(COPY(f64, ev("np.array([np.inf, -np.inf, np.nan, 6e-8, -65504, 0.333251953125], dtype='f2')")->o, f));
  CHECK(f[0] == INFINITY && f[1] == -INFINITY && isnan(f[2]) && f[3] == ldexp(1, -24) && f[4] == -65504 && f[5] == 0.333251953125);
  CHECK(COPY(i64, ev("np.array([-1, -2**63, 2**63 - 1])")->o, v) && v[0] == -1 && v[1] == INT64_MIN && v[2] == INT64_MAX);
  CHECK(COPY(f64, ev("np.array([2**64 - 1], dtype='u8')")->o, f) && f[0] == 18446744073709551615.0);
  RAISES(E(OVERFLOW), "the element 9223372036854775808 at index 1 of a uint64 array does not fit in int (64 bits)",
         COPY(i64, ev("np.array([1, 2**63], dtype='u8')")->o, v));
  ex("ro = np.arange(3.0); ro.flags.writeable = False");
  CHECK(COPY(f64, ev("ro")->o, f) && n == 3 && f[2] == 2.0);
  static const char* const not_numbers[] = { "np.zeros((2, 2))", "np.array(5.0)", "np.array(['a', 'b'])", "np.array([1, None])", "np.array([1j])",
                                             "np.array(['2020-01-01'], dtype='M8[D]')", "np.zeros(2, dtype=[('a', 'i4'), ('b', 'f8')])", "np.array([b'a'])" };
  for (size_t k = 0; k < sizeof not_numbers / sizeof *not_numbers; k++) {
    checks++;
    if (COPY(f64, ev(not_numbers[k])->o, f)) FAILED("%s", not_numbers[k]);
  }
  CHECK(cy_py_count(cy_py_elements(ev("np.zeros((2, 2))")->o, 2, "x", L)) == 2);
  CyListU8* b = TO(bytes, "np.arange(6, dtype='u1').reshape(2, 3).T"); /* not contiguous: in the order of the elements */
  CHECK(CY_LEN(b) == 6 && !memcmp(b->data, "\0\3\1\4\2\5", 6));
  RAISES(E(TYPE), "expected bytes from Python but got ndarray", TO(bytes, "np.zeros(3)"));
  if (!installed("pandas")) return;
  ex("import pandas as pd");
  CHECK(COPY(f64, ev("pd.Series([1.5, 2.5])")->o, f) && n == 2 && f[1] == 2.5);
  CHECK(COPY(i64, ev("pd.Index([4, 5, 6])")->o, v) && n == 3 && v[2] == 6);
  CHECK(!COPY(i64, ev("pd.Series([1.5])")->o, v) && !COPY(f64, ev("pd.DataFrame({'a': [1.0]})")->o, f));
  CHECK(!COPY(f64, ev("pd.Series(['a'])")->o, f));
}

/* ---- errors */
static void test_errors(void) {
  begin();
#define RAISE(source) ex("raise " source)
  RAISES(E(VALUE), "v", RAISE("ValueError('v')"));
  CHECK(last->loc == L);
  RAISES(E(INDEX), "i", RAISE("IndexError('i')"));
  RAISES(E(KEY), "'k'", RAISE("KeyError('k')"));
  RAISES(E(KEY), "(1, 2)", RAISE("KeyError((1, 2))"));
  RAISES(E(TYPE), "t", RAISE("TypeError('t')"));
  RAISES(E(ZERODIV), "z", RAISE("ZeroDivisionError('z')"));
  RAISES(E(OVERFLOW), "o", RAISE("OverflowError('o')"));
  RAISES(E(OS), "[Errno 5] text", RAISE("OSError(5, 'text')"));
  RAISES(E(OS), "PermissionError: [Errno 13] no: 'f'", RAISE("OSError(13, 'no', 'f')"));
  RAISES(E(FILENOTFOUND), "[Errno 2] No such file or directory: 'no-such-file'", ex("open('no-such-file')"));
  RAISES(E(RUNTIME), "r", RAISE("RuntimeError('r')"));
  RAISES(T_NOTIMPL, "n", RAISE("NotImplementedError('n')"));
  RAISES(E(RUNTIME), "RecursionError: maximum recursion depth exceeded", ex("def r(): r()\nr()"));
  RAISES(E(ASSERT), "a", ex("assert False, 'a'"));
  RAISES(E(ASSERT), "", ex("assert False"));
  RAISES(E(MEMORY), "m", RAISE("MemoryError('m')"));
  RAISES(E(EOF), "e", RAISE("EOFError('e')"));
  RAISES(E(STOPITER), "", cy_py_builtin(N("next"), ARGS(ev("iter([])")), 1, L));
  RAISES(T_PYERR, "Exception: base", RAISE("Exception('base')"));
  RAISES_HAS(E(VALUE), "UnicodeDecodeError: 'utf-8' codec can't decode byte 0xff", ex("b'\\xff'.decode()"));
  RAISES(E(VALUE), "json.decoder.JSONDecodeError: Expecting value: line 1 column 1 (char 0)", ex("json.loads('')"));
  ex("class Outer:\n  class Mine(LookupError): pass\nclass Multi(Outer.Mine, IndexError): pass");
  RAISES(T_PYERR, "Outer.Mine: x", RAISE("Outer.Mine('x')"));
  CHECK_STR(((CyPyExc*)last)->kind, "Mine");
  RAISES(E(INDEX), "Multi: y", RAISE("Multi('y')"));
  RAISES(T_PYERR, "Outer.Mine", RAISE("Outer.Mine"));
  RAISES(T_PYERR, "NameError: name 'undefined_name' is not defined", ev("undefined_name"));
  RAISES_HAS(T_PYERR, "SyntaxError: ", ev("1 +"));
  RAISES_HAS(T_PYERR, "ImportError: cannot import name 'nothing' from 'os'", ex("from os import nothing"));
  RAISES_HAS(T_PYERR, "hint: install it with:", ex("import PIL_not_there"));
  RAISES_HAS(T_PYERR, "No module named 'os.nothing'; 'os' is not a package", ex("import os.nothing"));
  CHECK(!has(last->message, "hint"));
  RAISES_HAS(T_PYERR, "-m pip install scikit-learn", RAISE("ModuleNotFoundError(\"No module named 'sklearn'\", name='sklearn')"));

  /* the traceback: Python's text when Python code was running, otherwise only the message */
  ex("def inner(): return undefined_name\ndef outer(): return inner()");
  RAISES_HAS(T_PYERR, "NameError", ev("outer()"));
  CyS tb = ((CyPyExc*)last)->traceback;
  CHECK_HAS(tb, "Traceback (most recent call last):\n");
  CHECK_HAS(tb, "in outer\n");
  CHECK_HAS(tb, "in inner\nNameError: name 'undefined_name' is not defined");
  RAISES_HAS(T_PYERR, "AttributeError", ATTR(T("x"), "nothing"));
  CHECK_STR(((CyPyExc*)last)->traceback, "AttributeError: 'str' object has no attribute 'nothing'");
  ex("class Rude(ArithmeticError):\n  def __str__(self): return 1 / 0");
  RAISES(T_PYERR, "Rude: <str() failed>", RAISE("Rude()"));
  RAISES_HAS(T_PYERR, "Rude: \xD8\xB3", ex("Rude.__str__ = lambda s: '\\u0633'\nraise Rude()"));

  /* no error stays behind */
  CHECK(cy_py_to_int(ev("-1")->o, L) == -1 && cy_py_to_float(ev("-1.0")->o, L) == -1.0);
#define EXITS(text, code_, kind_, stmt) do { RAISES(E(EXIT), text, stmt); CHECK(((Exit*)last)->code == (code_) && ((Exit*)last)->kind == (kind_)); } while (0)
  EXITS("5", 5, 1, ex("sys.exit(5)"));
  EXITS("0", 0, 1, ex("sys.exit(0)"));
  EXITS("", 0, 0, RAISE("SystemExit"));
  EXITS("", 0, 0, ex("sys.exit(None)"));
  EXITS("True", 1, 2, ex("sys.exit(True)"));
  EXITS("bye", 1, 3, ex("sys.exit('bye')")); /* printed only when nobody catches it */
  EXITS("2.5", 1, 4, ex("sys.exit(2.5)"));
  EXITS("[1, 2]", 1, 5, ex("sys.exit([1, 2])"));
  RAISES(E(INTERRUPT), "", RAISE("KeyboardInterrupt"));
}

/* ---- Cypra functions that Python calls */
static i64 calls_made;
static void* closure_seen;
static void* t_add(void* env, void* const* a, const CyLoc* loc) { calls_made++; closure_seen = env; return cy_py_from_int(cy_py_to_int(a[0], loc) + cy_py_to_int(a[1], loc)); }
static void* t_answer(void* env, void* const* a, const CyLoc* loc) { (void)env; (void)a; (void)loc; return cy_py_from_int(42); }
static void* t_same(void* env, void* const* a, const CyLoc* loc) { (void)env; (void)loc; CyPy* p = cy_py_wrap(a[0]); cy_gc_collect(); return new_ref(p); }
static CyExc* thrown;
static const CyLoc deep = { "deep.cyp", "f", 99, 1 };
static void throw_new(u32 tid, const char* text) {
  CyExc* e = cy_alloc(cy_types[tid].size, tid);
  e->message = S(text);
  thrown = e;
  cy_throw(e, &deep);
}
static void* t_raise(void* env, void* const* a, const CyLoc* loc) { (void)env; throw_new((u32)cy_py_to_int(a[0], loc), "from cypra"); return NULL; }
static void* t_exit(void* env, void* const* a, const CyLoc* loc) {
  (void)env;
  Exit* e = cy_alloc(sizeof *e, E(EXIT));
  e->base.message = cy_str_z("");
  e->code = cy_py_to_int(a[0], loc);
  e->kind = 1;
  cy_throw(&e->base, loc);
}
/* calls the Python function that it gets, with itself one level deeper */
static void* t_bounce(void* env, void* const* a, const CyLoc* loc) {
  (void)env;
  i64 n = cy_py_to_int(a[1], loc);
  if (n == 0) return cy_py_from_int(0);
  CyPy* f = cy_py_wrap(a[0]);
  if (n % 16 == 0) cy_gc_collect();
  CyPy* r = CALL(f, f, I(n - 1));
  return cy_py_from_int(cy_py_to_int(r->o, loc) + 1);
}
static void* t_python_error(void* env, void* const* a, const CyLoc* loc) { (void)env; cy_py_call(cy_py_wrap(a[0]), NULL, 0, NULL, 0, loc); return NULL; }
static void* t_catches(void* env, void* const* a, const CyLoc* loc) {
  (void)env;
  CyHandler h;
  if (CY_TRY(h)) { cy_py_call(cy_py_wrap(a[0]), NULL, 0, NULL, 0, loc); CY_POP(h); }
  else {
    CyExc* first = h.exc;
    CyHandler h2;
    if (CY_TRY(h2)) { cy_raise(CY_E_INDEX, loc, "another"); } /* a finally block with trouble of its own */
    cy_throw(first, NULL);
  }
  return cy_py_none();
}
static CyPy* fn_named(void* closure, CyPyThunk t, i32 n, const char* name) { return cy_py_box(cy_py_from_fn(closure, t, n, name, L), L); }
static CyClosure static_closure = { { CY_T_CLOSURE, 0 }, 0, 0 };
static CyPy* fn(CyPyThunk t, i32 n, const char* name) { return fn_named(&static_closure, t, n, name); }
static void set(const char* name, CyPy* v) { cy_py_set_index(g_env, T(name), v, L); }

static void test_calls(void) {
  begin();
  CyClosure* c = cy_alloc(sizeof *c, CY_T_CLOSURE);
  c->env = (char*)cy_cstr(S("environment of the closure")) - 8;
  CyPy* add = fn_named(c, t_add, 2, "add");
  u64 hidden = ~(u64)(uintptr_t)c;
  c = NULL;
  CHECK(cy_py_to_int(CALL(add, I(2), I(3))->o, L) == 5 && calls_made == 1);
  CHECK_STR(cy_py_str(ATTR(add, "__name__"), L), "add");
  set("add", add);
  for (int i = 0; i < 3; i++) { cy_gc_collect(); for (int k = 0; k < 1000; k++) cy_alloc(sizeof(CyClosure), CY_T_CLOSURE); }
  CHECK(cy_py_to_int(ev("add(20, 22)")->o, L) == 42);
  CHECK((u64)(uintptr_t)closure_seen == ~hidden);
  CHECK(strstr((const char*)((CyClosure*)closure_seen)->env + 8, "environment") != NULL);
  RAISES(E(TYPE), "add() takes 2 positional arguments but 1 was given", ev("add(1)"));
  RAISES(E(TYPE), "add() takes 2 positional arguments but 3 were given", ev("add(1, 2, 3)"));
  RAISES(E(TYPE), "add() takes no keyword arguments", ev("add(1, x1=2)"));
  RAISES(E(TYPE), "expected int from Python but got str", ev("add(1, 'a')"));
  CHECK(last->loc == L);
  set("one", fn(t_same, 1, "one"));
  RAISES(E(TYPE), "one() takes 1 positional argument but 0 were given", ev("one()"));
  set("answer", fn(t_answer, 0, "<lambda>"));
  CHECK(cy_py_to_int(ev("answer()")->o, L) == 42);
  CHECK_STR(cy_py_str(ev("answer.__name__"), L), "<lambda>");
  ex("import inspect, functools");
  CHECK_STR(cy_py_str(ev("inspect.signature(add)"), L), "(x0, x1, /)");
  CHECK_STR(cy_py_str(ev("inspect.signature(answer)"), L), "()");
  CHECK(cy_py_to_int(ev("functools.reduce(add, range(101))")->o, L) == 5050);
  CHECK_STR(cy_py_repr(ev("sorted([3, 1, 2], key=one)"), L), "[1, 2, 3]");

  /* a Cypra exception through Python: the same object with its first location; Python sees the class with the same name */
  set("fail", fn(t_raise, 1, "fail"));
  static const struct { u32 tid; const char *class, *text; } kinds[] = {
    { E(EXCEPTION), "Exception", "from cypra" }, { E(VALUE), "ValueError", "from cypra" }, { E(INDEX), "IndexError", "from cypra" }, { E(KEY), "KeyError", "'from cypra'" },
    { E(TYPE), "TypeError", "from cypra" }, { E(ZERODIV), "ZeroDivisionError", "from cypra" }, { E(OVERFLOW), "OverflowError", "from cypra" },
    { E(NONE), "Exception", "NoneError: from cypra" }, { E(OS), "OSError", "from cypra" }, { E(FILENOTFOUND), "FileNotFoundError", "from cypra" },
    { E(RUNTIME), "RuntimeError", "from cypra" }, { E(ASSERT), "AssertionError", "from cypra" }, { E(MEMORY), "MemoryError", "from cypra" },
    { E(EOF), "EOFError", "from cypra" }, { E(STOPITER), "StopIteration", "from cypra" }, { T_NOTIMPL, "NotImplementedError", "from cypra" },
    { T_PYERR, "RuntimeError", "from cypra" }, { T_PARSE, "ValueError", "ParseError: from cypra" } };
  ex("def attempt(n):\n  try: fail(n)\n  except Exception as e: return type(e).__name__ + '|' + str(e)");
  for (volatile size_t i = 0; i < sizeof kinds / sizeof *kinds; i++) {
    CyS s = cy_py_str(CALL(ev("attempt"), I(kinds[i].tid)), L);
    CyS want = cy_str_concat(cy_str_concat(S(kinds[i].class), S("|")), S(kinds[i].text));
    checks++;
    if (!cy_str_eq(s, want)) FAILED("%s: %.*s", kinds[i].class, (int)LEN(s), DATA(s));
    RAISES(kinds[i].tid, "from cypra", CALL(ev("fail"), I(kinds[i].tid)));
    CHECK(last == thrown && last->loc == &deep);
  }
  RAISES(T_PARSE, "from cypra", CALL(ev("lambda f, n: [f(i) for i in [n]]"), ev("fail"), I(T_PARSE)));
  CHECK(last == thrown && last->loc == &deep);
  RAISES(E(VALUE), "wrapped", CALL(ev("attempt.__class__(compile('''\ntry: fail(n)\nexcept Exception as e: raise ValueError(\"wrapped\") from e\n''', 'x', 'exec'), dict(fail=fail, n=17))")));
  CHECK(last != thrown);

  /* a Python exception through Cypra and back: the same Python object, and outside the first Cypra object */
  set("through", fn(t_python_error, 1, "through"));
  ex("class Own(Exception): pass\nown = Own('own')\ndef bad(): raise own\ndef test():\n  try: through(bad)\n  except Own as e: return e is own");
  CHECK(cy_py_truth(ev("test()"), L));
  RAISES(T_PYERR, "Own: own", ev("through(bad)"));
  set("catches", fn(t_catches, 1, "catches"));
  static const CyLoc second = { "test.cyp", "test", 8, 1 };
  RAISES(T_PYERR, "Own: own", cy_py_call(ev("bad"), NULL, 0, NULL, 0, &second)); /* raised again elsewhere: not the old Cypra object */
  CHECK(last->loc == &second);
  ex("def test2():\n  try: catches(bad)\n  except Own as e: return e is own");
  CHECK(cy_py_truth(ev("test2()"), L));

  /* exit() inside a callback unwinds through Python */
  set("quit_", fn(t_exit, 1, "quit_"));
  RAISES(E(EXIT), "", ev("quit_(3)"));
  CHECK(((Exit*)last)->code == 3);
  CHECK_STR(cy_py_str(ev("(lambda: 1)()"), L), "1");
  ex("def cleanup():\n  try: quit_(4)\n  except SystemExit as e: return e.code");
  CHECK(cy_py_to_int(ev("cleanup()")->o, L) == 4);

  /* Cypra -> Python -> Cypra -> ... */
  CyPy* bounce = fn(t_bounce, 2, "bounce");
  CHECK(cy_py_to_int(CALL(bounce, bounce, I(150))->o, L) == 150);
  ex("def forever(f, n): return f(f, n)");
  ex("depth = 0\ndef dive():\n  global depth\n  depth += 1\n  through(dive)");
  RAISES_HAS(E(RUNTIME), "RecursionError: maximum recursion depth exceeded", ev("dive()"));
  CHECK(cy_py_to_int(ev("add(1, 1)")->o, L) == 2);

  /* from another thread: refused, nothing breaks */
  ex("import threading\ndef in_thread(f):\n  r = []\n  def run():\n    try: r.append(f())\n    except Exception as e: r.append(type(e).__name__ + ': ' + str(e))\n"
     "  t = threading.Thread(target=run); t.start(); t.join()\n  return r[0]");
  CHECK_STR(cy_py_str(ev("in_thread(answer)"), L), "RuntimeError: <lambda>() is a Cypra function: it can only be called from the main thread");

  /* released when Python drops it, also by another thread */
  c = cy_alloc(sizeof *c, CY_T_CLOSURE);
  CyPy* temp = fn_named(c, t_add, 2, "temp");
  set("temp", temp);
  cy_py_drop(temp);
  hidden = ~(u64)(uintptr_t)c;
  c = NULL;
  void** slots = (void**)(void*)((char*)cy_py_keep + 8);
  i64 found = 0, cap = (i64)(cy_usable_size(cy_py_keep) - 8) / 8;
  for (i64 i = 0; i < cap; i++) found += (u64)(uintptr_t)slots[i] == ~hidden;
  CHECK(found == 1);
  ex("import threading\nholder = [temp]; del temp\nt = threading.Thread(target=holder.clear); t.start(); t.join()\ngc.collect()");
  fn(t_answer, 0, "x");
  found = 0;
  for (i64 i = 0; i < cap; i++) found += (u64)(uintptr_t)slots[i] == ~hidden;
  CHECK(found == 0);
  for (int i = 0; i < 20000; i++) { CyPy* f = fn(t_answer, 0, "tmp"); if (i % 2) cy_py_drop(f); } /* the slots are used again */
  cy_gc_collect();
  I(1);
  CHECK(cy_usable_size(cy_py_keep) < 2000000);
}

/* ---- memory */
static void* t_collect(void* env, void* const* a, const CyLoc* loc) { /* everything the caller holds must survive */
  (void)env; (void)a; (void)loc;
  for (int k = 0; k < 3; k++) { cy_gc_collect(); for (int i = 0; i < 300; i++) I(i + 1000); }
  return cy_py_from_int(1);
}
static __attribute__((noinline)) CyPy* fresh(const char* source) { return ev(source); }
static void test_memory(void) {
  begin();
  /* operands whose boxes nobody needs afterwards, while the call collects */
  set("collect", fn(t_collect, 0, "collect"));
  ex("class Op:\n  live = 0\n  def __init__(self, v=0): self.v = v; Op.live += 1\n  def __del__(self): Op.live -= 1; self.v = 'dead'\n"
     "  def go(self, *a, **k): collect(); return [self.v] + [x.v for x in a] + [x.v for x in k.values()]\n  __call__ = go\n"
     "  def __add__(self, o): return self.go(o)\n  def __getitem__(self, o): return self.go(o)\n  def __eq__(self, o): return self.go(o)\n"
     "  def __contains__(self, o): self.go(o); return self.v != 'dead'\n  def __len__(self): collect(); return 5 if self.v != 'dead' else 0\n  __hash__ = __len__\n"
     "  def __str__(self): collect(); return str(self.v)\n  def __neg__(self): return self.go()\n"
     "  def __getattr__(self, n):\n    if n.startswith('_'): raise AttributeError(n)\n    return self.go()\n"
     "  def __iter__(self):\n    for i in range(3): collect(); yield self.v\n  def __index__(self): collect(); return self.v\n  def __float__(self): collect(); return float(self.v)\n");
  CHECK_STR(cy_py_str(CALL(fresh("Op(1)"), fresh("Op(2)"), fresh("Op(3)")), L), "[1, 2, 3]");
  CHECK_STR(cy_py_str(cy_py_method(fresh("Op(1)"), N("go"), ARGS(fresh("Op(2)"), fresh("Op(3)")), 1, (CyPyName*[]){ N("k") }, 1, L), L), "[1, 2, 3]");
  CHECK_STR(cy_py_str(cy_py_binary(CY_PY_ADD, false, fresh("Op(1)"), fresh("Op(2)"), L), L), "[1, 2]");
  CHECK_STR(cy_py_str(cy_py_index(fresh("Op(1)"), fresh("Op(2)"), L), L), "[1, 2]");
  CHECK_STR(cy_py_str(cy_py_compare(CY_PY_EQ, fresh("Op(1)"), fresh("Op(2)"), L), L), "[1, 2]");
  CHECK_STR(cy_py_str(cy_py_unary(CY_PY_NEG, fresh("Op(1)"), L), L), "[1]");
  CHECK_STR(cy_py_str(ATTR(fresh("Op(1)"), "anything"), L), "[1]");
  CHECK_STR(cy_py_str(fresh("Op(8)"), L), "8");
  CHECK_STR(cy_py_str(cy_py_apply(fresh("Op(1)"), fresh("[Op(2)]"), fresh("{'k': Op(3)}"), L), L), "[1, 2, 3]");
  CHECK(cy_py_contains(fresh("Op(1)"), fresh("Op(2)"), L) && cy_py_len(fresh("Op(1)"), L) == 5 && cy_py_hash(fresh("Op(1)"), L) == cy_hash_i64(5));
  CHECK_STR(cy_py_str(cy_py_elements(fresh("Op(4)")->o, 3, "x", L), L), "(4, 4, 4)");
  CHECK(cy_py_to_int(fresh("Op(6)")->o, L) == 6 && cy_py_to_float(fresh("Op(7)")->o, L) == 7.0 && cy_py_to_uint(fresh("Op(6)")->o, L) == 6);
  CyPy *it = cy_py_iter(fresh("Op(9)"), L), *x;
  while ((x = cy_py_next(it, L))) CHECK(cy_py_to_int(x->o, L) == 9);
  it = x = NULL;
  for (int i = 0; i < 50; i++) fresh("Op()");
  for (int i = 0; i < 3; i++) { cy_gc_collect(); I(7); }
  CHECK(cy_py_to_int(ev("Op.live")->o, L) < 25); /* stale words on the stack may keep some */

  /* a queue longer than its first size; __del__ that calls back while the queue is released */
  ex("class Del:\n  n = 0\n  def __del__(self): Del.n += 1; answer() if Del.n % 100 else collect()");
  set("answer", fn(t_answer, 0, "answer"));
  CyPy* make = ev("Del");
  for (int i = 0; i < 2000; i++) cy_py_call(make, NULL, 0, NULL, 0, L);
  for (int i = 0; i < 3; i++) { cy_gc_collect(); I(7); }
  CHECK(cy_py_to_int(ev("Del.n")->o, L) > 1900);

  if (is_env("CY_GC_STRESS") || !installed("numpy")) return;
  CyPy *np = cy_py_import("numpy", L), *a = NULL;
  static const struct { const char* what; i64 n; int rounds; bool touch, drop; } loops[] = {
    { "zeros(1e6), 10000 times", 1000000, 10000, false, false }, { "ones(1e6), 2000 times", 1000000, 2000, true, false },
    { "zeros(12.5e6), 2000 times", 12500000, 2000, false, false }, { "ones(1e6), 2000 times, dropped", 1000000, 2000, true, true } };
  for (size_t k = 0; k < sizeof loops / sizeof *loops; k++) {
    f64 most = 0, before = memory_mb(false), t = now();
    i64 gcs = cy_gc_count();
    for (int i = 0; i < loops[k].rounds; i++) {
      a = loops[k].touch ? M(np, "ones", I(loops[k].n)) : M(np, "zeros", I(loops[k].n));
      if (i % 8 == 0) { f64 m = memory_mb(false); most = m > most ? m : most; }
      if (loops[k].drop) cy_py_drop(a);
    }
    printf("  %-32s %5.0f ms, memory %.0f -> at most %.0f MB, %lld collections\n", loops[k].what, (now() - t) * 1e3, before, most, (long long)(cy_gc_count() - gcs));
    CHECK(most < before + 1700);
  }
  /* small objects: a million boxes in a loop */
  f64 before = memory_mb(false), t = now();
  for (int i = 0; i < 3000000; i++) a = T("some text that is longer than a word");
  printf("  3e6 boxes of str                 %5.0f ms, memory %.0f -> %.0f MB\n", (now() - t) * 1e3, before, memory_mb(false));
  CHECK(memory_mb(false) < before + 400);
  CHECK(a != NULL);
}

/* ---- hostile objects */
static __attribute__((noinline)) void* dead(const char* source) { return ev(source)->o; } /* a borrowed reference of a box that nobody has */
static __attribute__((noinline)) void smash(int n) { char b[4000]; memset(b, n, sizeof b); __asm__ volatile("" : : "r"(b) : "memory"); }
static void* t_eval(void* env, void* const* a, const CyLoc* loc) { (void)env; return new_ref(cy_py_builtin(N("eval"), ARGS(cy_py_wrap(a[0])), 1, loc)); }
static void* t_print(void* env, void* const* a, const CyLoc* loc) { (void)env; CyS z = cy_py_str(cy_py_wrap(a[0]), loc); cy_out(DATA(z), LEN(z)); cy_out("\n", 1); return cy_py_none(); }
static void cypra_functions(void) {
  begin();
  set("fail", fn(t_raise, 1, "fail")); set("through", fn(t_python_error, 1, "through")); set("catches", fn(t_catches, 1, "catches")); set("quit_", fn(t_exit, 1, "quit_"));
  set("tell", fn(t_print, 1, "tell")); set("add", fn(t_add, 2, "add")); set("collect", fn(t_collect, 0, "collect")); set("same", fn(t_same, 1, "same"));
  ex("import time, atexit, functools\nclass Liar:\n  def __init__(self, t): self.__dict__['t'] = t\n  @property\n  def __class__(self): return self.t\n");
}
static void test_hostile(void) {
  cypra_functions();
  i64 n = 0;
  f64 f[2000];
  /* isinstance() believes these */
  RAISES(E(TYPE), "expected str from Python but got Liar", TO(str, "Liar(str)"));
  RAISES(E(TYPE), "expected int from Python but got Liar", TO(int, "Liar(int)"));
  RAISES(E(TYPE), "expected float from Python but got Liar", TO(float, "Liar(float)"));
  RAISES(E(TYPE), "expected bool from Python but got Liar", TO(bool, "Liar(bool)"));
  RAISES(E(TYPE), "expected bytes from Python but got Liar", TO(bytes, "Liar(bytes)"));
  RAISES(E(TYPE), "expected x from Python but got Liar", cy_py_elements(ev("Liar(dict)")->o, -1, "x", L));
  CHECK(!cy_py_copy_f64(ev("Liar(bytes)")->o, NULL, &n, L));
  RAISES_HAS(E(TYPE), "bytes-like object is required", ex("sys.stdout.buffer.write(Liar(bytes))"));

  /* the box of the object is dead, and its own methods collect and make boxes */
  ex("log = []\nclass Dying:\n  def __init__(self, v): self.v = v\n  def __del__(self): log.append('del'); self.v = -99\n"
     "  def __index__(self): collect(); log.append('index'); return self.v\n  def __float__(self): collect(); log.append('float'); return float(self.v)\n"
     "class DyingMap:\n  def __init__(self): self.d = {'a': 1}\n  def __del__(self): self.d = 0\n  def keys(self): collect(); return self.d.keys()\n  def items(self): collect(); return self.d.items()\n");
  for (volatile int k = 0; k < 3; k++) {
    void* o = dead("Dying(6)"); smash(k); CHECK(cy_py_to_int(o, L) == 6);
    o = dead("Dying(7)"); smash(k); CHECK(cy_py_to_uint(o, L) == 7);
    o = dead("Dying(8)"); smash(k); CHECK(cy_py_to_float(o, L) == 8);
    o = dead("Dying(1 << 70)"); smash(k); RAISES_HAS(E(OVERFLOW), "1180591620717411303424", cy_py_to_int(o, L));
    o = dead("Dying('x')"); smash(k); RAISES(E(TYPE), "expected int from Python but got Dying", cy_py_to_int(o, L));
    o = dead("DyingMap()"); smash(k); CHECK_STR(cy_py_repr(cy_py_pairs(o, L), L), "('a', 1)");
    o = dead("Dying('y')"); smash(k); RAISES(E(TYPE), "expected x from Python but got Dying", cy_py_elements(o, -1, "x", L));
  }
  cy_gc_collect(); I(5);
  CHECK(cy_py_to_int(ev("log.count('del')")->o, L) >= 15); /* later, but not never */

  /* containers that change while they are converted */
  ex("class Shrink:\n  def __index__(self): lst.clear(); collect(); return 1\nlst = [Shrink(), 'gone' * 10, 3]\n"
     "class SD(dict):\n  def items(self):\n    yield 'a', 1\n    self.clear(); collect(); yield 'b', 2\n"
     "class Key:\n  def __hash__(self): collect(); return 1\n  def __eq__(self, o): dd.clear(); collect(); return False\ndd = {}");
  CyPy *e = cy_py_elements(ev("lst")->o, -1, "x", L), *dd = ev("dd");
  CHECK(cy_py_to_int(cy_py_item(e, 0), L) == 1);
  CHECK_STR(cy_py_to_str(cy_py_item(e, 1), L), "gonegonegonegonegonegonegonegonegonegone");
  CHECK_STR(cy_py_repr(cy_py_pairs(ev("SD(x=5)")->o, L), L), "('a', 1, 'b', 2)");
  for (int i = 0; i < 20; i++) cy_py_dict_put(dd->o, new_ref(ev("Key()")), cy_py_from_int(i));
  CHECK(cy_py_len(dd, L) >= 1);

  /* lengths, truth, hashes, nesting */
  ex("class Len:\n  def __init__(self, n): self.n = n\n  def __len__(self): return self.n\n  def __iter__(self): return iter([1])\n  def __bool__(self): return 5\n  def __hash__(self): return 1 << 100");
  RAISES_HAS(E(OVERFLOW), "cannot fit 'int' into an index-sized integer", cy_py_len(ev("Len(1 << 70)"), L));
  RAISES(E(VALUE), "__len__() should return >= 0", cy_py_len(ev("Len(-1)"), L));
  RAISES_HAS(E(TYPE), "'str' object cannot be interpreted as an integer", cy_py_len(ev("Len('x')"), L));
  CHECK(cy_py_len(ev("Len(2 ** 63 - 1)"), L) == INT64_MAX);
  CyHandler h; /* as tuple() does: MemoryError up to 3.13, one element since then */
  if (CY_TRY(h)) { CHECK(cy_py_count(cy_py_elements(ev("Len(2 ** 62)")->o, -1, "x", L)) == 1); CY_POP(h); } else CHECK(h.exc->h.tid == E(MEMORY));
  RAISES(E(TYPE), "__bool__ should return bool, returned int", cy_py_truth(ev("Len(0)"), L));
  cy_py_hash(ev("Len(0)"), L);
  ex("knot = []; knot.append(knot); deep = []\nfor i in range(200000): deep = [deep]");
  CHECK_STR(cy_py_str(ev("knot"), L), "[[...]]");
  if (CY_TRY(h)) { CHECK(LEN(cy_py_repr(ev("deep"), L)) == 400002); CY_POP(h); } else CHECK_HAS(h.exc->message, "RecursionError: maximum recursion depth exceeded"); /* 3.14 looks at the stack */
  ex("del deep");
  ex("limit = sys.getrecursionlimit(); sys.setrecursionlimit(1000000)\ndef dive2(): through(dive2)");
  RAISES_HAS(E(RUNTIME), "RecursionError: ", ev("dive2()"));
  ex("sys.setrecursionlimit(limit)");

  /* functions written in C that call functions which need a frame */
  CyPy *texts = ev("['1', '2', '3']"), *it, *x;
  CHECK_STR(cy_py_str(cy_py_builtin(N("list"), ARGS(cy_py_builtin(N("map"), ARGS(ev("eval"), texts), 2, L)), 1, L), L), "[1, 2, 3]");
  it = cy_py_builtin(N("map"), ARGS(ev("eval"), texts), 2, L);
  i64 sum = 0;
  while ((x = cy_py_next(it, L))) sum += cy_py_to_int(x->o, L);
  CHECK(sum == 6);
  it = cy_py_builtin(N("map"), ARGS(ev("fail"), ev("[17]")), 2, L);
  RAISES(E(VALUE), "from cypra", cy_py_next(it, L));
  CHECK_STR(cy_py_str(M(ev("functools"), "reduce", ev("lambda a, b: a + (sys._getframe(1) is not None)"), ev("iter([0, 1, 2, 3])")), L), "3");
  texts = ev("['3', '1', '2']");
  cy_py_method(texts, N("sort"), ARGS(ev("eval")), 0, (CyPyName*[]){ N("key") }, 1, L);
  CHECK_STR(cy_py_str(texts, L), "['1', '2', '3']");
  texts = ev("['3', '1', '2']");
  cy_py_method(texts, N("sort"), ARGS(fn(t_eval, 1, "e")), 0, (CyPyName*[]){ N("key") }, 1, L); /* no frame below the callback either */
  CHECK_STR(cy_py_str(texts, L), "['1', '2', '3']");
  CHECK_STR(cy_py_str(cy_py_apply(ev("eval"), ev("['1 + 1']"), NULL, L), L), "2");
  CHECK(cy_py_isinstance(cy_py_builtin(N("globals"), NULL, 0, L), CY_PY_IS_DICT) && cy_py_contains(cy_py_builtin(N("locals"), NULL, 0, L), T("__name__"), L));
  CHECK(!has(cy_py_str(cy_py_builtin(N("dir"), NULL, 0, L), L), "_cypra"));
  CHECK_STR(cy_py_str(ATTR(cy_py_builtin(N("type"), ARGS(T("X"), ev("()"), ev("{}")), 3, L), "__module__"), L), "__main__");

  /* names that Python cannot parse in a lambda */
  ex("class Names: pass\nnames = Names(); setattr(names, 'class', lambda **k: k)");
  CHECK_STR(cy_py_str(cy_py_method(ev("names"), N("class"), ARGS(I(1)), 0, (CyPyName*[]){ N("def") }, 1, L), L), "{'def': 1}");

  /* a long queue of objects whose finalizers call back: the nesting is limited */
  ex("class Del:\n  now = most = n = 0\n  def __del__(self):\n    Del.now += 1; Del.most = max(Del.now, Del.most); same(object()); [add(300, i) for i in range(5)]; Del.now -= 1; Del.n += 1");
  CyPy* make = ev("Del");
  for (int i = 0; i < 30000; i++) cy_py_call(make, NULL, 0, NULL, 0, L);
  for (int i = 0; i < 4; i++) { cy_gc_collect(); I(7); }
  CHECK(cy_py_to_int(ev("Del.n")->o, L) > 29900 && cy_py_to_int(ev("Del.most")->o, L) <= 60);

  if (!installed("numpy")) return;
  ex("import numpy as np, ctypes\nclass Grow:\n  n = 0\n  def __array__(self, *a, **k): Grow.n += 1; return np.arange(10.0 ** (1 + Grow.n * 2))\ngrow = Grow()");
  CHECK(cy_py_copy_f64(ev("grow")->o, NULL, &n, L) && n == 1000);
  f[1000] = 0;
  RAISES(E(RUNTIME), "an array changed its length from 1000 to 100000 while it was converted", cy_py_copy_f64(ev("grow")->o, f, &n, L));
  CHECK(f[1000] == 0);
  CHECK(COPY(f64, ev("np.frombuffer(b'\\x02\\x00', bool)")->o, f) && f[0] == 1.0 && f[1] == 0);
  CHECK(!COPY(f64, ev("np.ma.array([1.0, 2.0], mask=[1, 0])")->o, f)); /* element by element: the first one is nan */
  CHECK(COPY(f64, ev("np.broadcast_to(np.float64(2.5), 4)")->o, f) && n == 4 && f[3] == 2.5); /* stride 0 */
  CHECK(COPY(f64, ev("np.frombuffer(b'x' + np.arange(3.0).tobytes(), dtype='f8', offset=1)")->o, f) && f[2] == 2.0); /* not aligned */
  CHECK(COPY(f64, ev("(ctypes.c_long * 3)(1, -2, 3)")->o, f) && f[1] == -2);
  static const char* const odd[] = { "np.zeros(3, 'V0')", "np.zeros(3, 'S0')", "np.zeros(3, [('a', 'f8')])", "np.zeros((3, 0))", "np.zeros(3, 'O')", "(ctypes.c_char * 3)()", "ctypes.c_double(5)",
    "(ctypes.c_double * 2 * 2)()", "memoryview(b'abcd').cast('c')", "(ctypes.POINTER(ctypes.c_int) * 3)()", "array.array('u', 'abc')" };
  for (size_t i = 0; i < sizeof odd / sizeof *odd; i++) { checks++; if (COPY(f64, ev(odd[i])->o, f)) FAILED("%s", odd[i]); }
  CHECK(CY_LEN(TO(bytes, "np.zeros((3, 0), 'u1')")) == 0 && CY_LEN(TO(bytes, "np.array(7, 'u1')")) == 1);
  CHECK(CY_LEN(TO(bytes, "np.zeros((2, 3, 4), 'i1', order='F')[:, ::-1, ::2]")) == 12);
  if (installed("pandas")) {
    i64 v[2];
    n = 2;
    RAISES(E(OVERFLOW), "the element 9223372036854775808 at index 1 of a uint64 array does not fit in int (64 bits)",
           cy_py_copy_i64(ev("__import__('pandas').Series(np.array([1, 2**63], dtype='u8'))")->o, v, &n, L));
  }
}

/* The Python object of an exception that the call raises */
static __attribute__((noinline)) CyPy* python_object(CyPy* f) {
  CyHandler h;
  if (CY_TRY(h)) { CALL(f, I(17)); CY_POP(h); return NULL; }
  return cy_py_exception(h.exc, L);
}
static __attribute__((noinline)) bool caught_as(CyPy* f, const char* name) {
  CyHandler h;
  if (CY_TRY(h)) { CALL(f, I(17)); CY_POP(h); return false; }
  return cy_py_caught(h.exc, name);
}
static void* t_objects(void* env, void* const* a, const CyLoc* loc) { (void)env; (void)loc; CyPy* e = python_object(cy_py_wrap(a[0])); return e ? new_ref(e) : cy_py_none(); }
static void test_exceptions(void) {
  cypra_functions();
  /* the Python object of an exception */
  ex("class HTTP(OSError):\n  def __init__(self, code): super().__init__('no'); self.code = code\nhttp = HTTP(404)\ndef get(x): raise http\n"
     "class Frozen(Exception):\n  def __setattr__(self, n, v): raise TypeError('frozen')\nice = Frozen('ice')\ndef cold(x): raise ice\ndef imp(x): import no_such_module");
  CyPy *get = ev("get"), *e = python_object(get);
  CHECK(cy_py_is(e, ev("http")) && cy_py_to_int(ATTR(e, "code")->o, L) == 404);
  CHECK(cy_py_is(python_object(ev("cold")), ev("ice")) && !cy_py_truth(ev("hasattr(http, '__cypra_exception__')"), L));
  CHECK(caught_as(get, "OSError") && !caught_as(get, "ValueError") && !caught_as(get, "no such class"));
  CHECK(caught_as(ev("imp"), "ImportError") && !caught_as(ev("fail"), "ValueError"));
  e = python_object(ev("fail"));
  CHECK_STR(cy_py_repr(e, L), "ValueError('from cypra')");
  RAISES(E(VALUE), "from cypra", cy_py_raise(e, L));
  CHECK(last == thrown);
  set("objects", fn(t_objects, 1, "objects"));
  CHECK(cy_py_truth(ev("objects(get) is http and objects(cold) is ice"), L));
  static const CyLoc second = { "test.cyp", "test", 8, 1 };
  RAISES(E(OS), "HTTP: no", cy_py_raise(ev("http"), &second));
  CHECK(last->loc == &second);
  RAISES(E(VALUE), "", cy_py_raise(ev("ValueError"), L));
  RAISES(E(INTERRUPT), "", cy_py_raise(ev("KeyboardInterrupt"), L));
  RAISES(E(EXIT), "4", cy_py_raise(ev("SystemExit(4)"), L));
  CHECK(((Exit*)last)->code == 4);
  RAISES_HAS(E(TYPE), "exceptions must derive from BaseException", cy_py_raise(ev("5"), L));
  RAISES_HAS(E(TYPE), "exceptions must derive from BaseException", cy_py_raise(ev("int"), L));
  RAISES_HAS(E(TYPE), "exceptions must derive from BaseException", cy_py_raise(ev("type('Odd', (Exception,), {'__new__': lambda c: 5})"), L));
  RAISES_HAS(E(TYPE), "required positional argument: 'code'", cy_py_raise(ev("HTTP"), L));

  /* what the failed functions held is gone, also behind a chain of exceptions; the traceback is still there, and no generator is closed */
  ex("import tempfile, traceback\nfolder = tempfile.mkdtemp(); path = os.path.join(folder, 'x')\n"
     "def leave_open(x):\n  h = open(path, 'w'); h.write('x'); raise ValueError('v')\n"
     "def chained(x):\n  try: leave_open(x)\n  except ValueError: raise KeyError('k')\n"
     "def remove(): os.remove(path); return True\n"
     "def suspended():\n  global kept\n  try: 1 / 0\n  except ZeroDivisionError as e: kept = e\n  yield 1\n  yield 2\n"
     "sus = suspended(); next(sus)\ndef again(x): raise kept");
  for (int i = 0; i < 2; i++) {
    e = python_object(ev(i ? "chained" : "leave_open"));
    CHECK(cy_py_truth(cy_py_call(ev("remove"), NULL, 0, NULL, 0, L), L));
    CHECK_HAS(cy_py_str(CALL(ev("lambda e: ''.join(traceback.format_exception(type(e), e, e.__traceback__))"), e), L), "in leave_open\n");
  }
  ex("def outside(x):\n  h = open(path, 'w'); through(lambda: leave_open(0))");
  python_object(ev("outside"));
  CHECK(cy_py_truth(cy_py_call(ev("remove"), NULL, 0, NULL, 0, L), L));
  CHECK(caught_as(ev("again"), "ZeroDivisionError"));
  CHECK(cy_py_to_int(ev("next(sus)")->o, L) == 2);
  ex("os.rmdir(folder)");

  /* many levels, each with an exception of its own; more than the bridge remembers */
  ex("def lv(n):\n  try: through((lambda: lv(n - 1)) if n else (lambda: fail(18)))\n  except Exception as e: raise type(e)(str(e) + str(n % 10)) from e\n"
     "def lv2(n): through((lambda: lv2(n - 1)) if n else (lambda: fail(18)))\n"
     "class Own2(Exception): pass\nkeep2 = Own2('k')\ndef own2(): raise keep2\ndef lv3(n): through((lambda: lv3(n - 1)) if n else own2)\n"
     "def t3():\n  try: lv3(40)\n  except Own2 as e: return e is keep2");
  RAISES(E(INDEX), "from cypra01234567890123456789012345678901234567890", ev("lv(40)"));
  RAISES(E(INDEX), "from cypra", ev("lv2(40)"));
  CHECK(last == thrown && last->loc == &deep);
  CHECK(cy_py_truth(ev("t3()"), L));
  /* interrupts and exits that Python code catches on their way */
  ex("def key(x):\n  try: through(interrupt)\n  except KeyboardInterrupt: return -x\ndef interrupt(): raise KeyboardInterrupt\ncodes = []\n"
     "def once():\n  try: through(lambda: sys.exit('not printed'))\n  except SystemExit as e: codes.append(e.code)\nonce()");
  CHECK_STR(cy_py_str(ev("sorted([1, 3, 2], key=key)"), L), "[3, 2, 1]");
  CHECK_STR(cy_py_str(ev("codes"), L), "['not printed']");
  /* a generator that is closed while a Cypra function runs; a callable that disappears while it runs; coroutines; ctypes */
  ex("closed = []\ndef g():\n  try:\n    for i in range(5): yield same(i)\n  finally: collect(); closed.append(add(1, 1))\n"
     "def gone():\n  global fleeting\n  del fleeting; collect()\ndef gs(): yield fail(30)");
  CyPy* g = ev("g()");
  CHECK(cy_py_next(g, L) != NULL);
  cy_py_drop(g);
  CHECK_STR(cy_py_str(ev("closed"), L), "[2]");
  set("fleeting", fn(t_catches, 1, "fleeting"));
  ex("functools.partial(fleeting)(gone)");
  RAISES(E(RUNTIME), "generator raised StopIteration", ex("list(gs())"));
  ex("import asyncio, ctypes\nasync def co():\n  loop = asyncio.get_running_loop(); r = []\n  loop.call_soon(lambda: r.append(add(1, 2)))\n  await asyncio.sleep(0.01)\n"
     "  try: fail(17)\n  except ValueError: r.append('v')\n  return r\nasync def co2(): await asyncio.sleep(0); fail(17)\nanswers = asyncio.run(co())\ncfn = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.c_int)(add)");
  CHECK_STR(cy_py_str(ev("answers"), L), "[3, 'v']");
  RAISES(E(VALUE), "from cypra", ex("asyncio.run(co2())"));
  CHECK(cy_py_to_int(ev("cfn(3, 4)")->o, L) == 7);
}

static bool g_np;                       /* numpy is there */
/* ---- leaks: the blocks that Python has allocated, the reference counts of the operands, and the memory of the process */
typedef struct Operands { CyPy *c, *f, *bad, *big, *neg, *l, *d, *s, *idx, *bidx, *bigi, *it, *bit, *map, *bmap, *huge, *o, *sur, *mv; } Operands;
static const char* leak_case(int k, const Operands* o, int* rounds) { /* o == NULL: only tells the name and the number of rounds; NULL at the end */
  f64 buf[16];
  i64 n = 0;
#define LEAK(rounds_, name, ...) if (k-- == 0) { if (o) { __VA_ARGS__; } else if (rounds_) *rounds = MIN_(*rounds, rounds_); return name; }
#define MIN_(a, b) ((a) < (b) ? (a) : (b))
  LEAK(0, "attr", ATTR(o->c, "x"))
  LEAK(0, "attr error", ATTR(o->c, "nope"))
  LEAK(0, "set_attr", cy_py_set_attr(o->c, N("y"), I(100000), L))
  LEAK(0, "set_attr error", cy_py_set_attr(I(100000), N("y"), I(100000), L))
  LEAK(0, "call", CALL(o->f, I(1000), o->s))
  LEAK(0, "call kw", cy_py_call(o->f, ARGS(I(100000), o->s), 1, (CyPyName*[]){ N("k") }, 1, L))
  LEAK(0, "call error", CALL(o->bad, I(1000)))
  LEAK(0, "method", M(o->s, "count", I(1000)))
  LEAK(0, "method ok", M(o->s, "replace", T("t"), T("qq")))
  LEAK(0, "apply", cy_py_apply(o->f, o->l, o->d, L))
  LEAK(0, "apply error", cy_py_apply(o->bad, o->l, o->d, L))
  LEAK(0, "apply bad args", cy_py_apply(o->f, o->o, o->d, L))
  LEAK(0, "apply bad kwargs", cy_py_apply(o->f, o->l, o->o, L))
  LEAK(0, "builtin", cy_py_builtin(N("max"), ARGS(o->l), 1, L))
  LEAK(0, "builtin error", cy_py_builtin(N("max"), ARGS(o->o), 1, L))
  LEAK(0, "builtin none", cy_py_builtin(N("mxx"), ARGS(o->o), 1, L))
  LEAK(0, "eval frame", cy_py_builtin(N("eval"), ARGS(o->s), 1, L))
  LEAK(0, "eval frame ok", cy_py_builtin(N("eval"), ARGS(T("[1, 2]")), 1, L))
  LEAK(0, "index", cy_py_index(o->l, I(1), L))
  LEAK(0, "index error", cy_py_index(o->l, I(1000), L))
  LEAK(0, "set_index", cy_py_set_index(o->l, I(1), D(5), L))
  LEAK(0, "slice", cy_py_index(o->l, cy_py_slice(I(1000), NULL, NULL, L), L))
  LEAK(0, "del_index error", cy_py_del_index(o->l, I(1000), L))
  LEAK(0, "binary", cy_py_binary(CY_PY_ADD, false, o->l, o->l, L))
  LEAK(0, "binary err", cy_py_binary(CY_PY_ADD, false, o->l, o->o, L))
  LEAK(0, "unary err", cy_py_unary(CY_PY_NEG, o->l, L))
  LEAK(0, "compare", cy_py_compare(CY_PY_LT, o->l, o->l, L))
  LEAK(0, "test", cy_py_test(CY_PY_LT, o->l, o->l, L))
  LEAK(0, "test err", cy_py_test(CY_PY_LT, o->l, o->o, L))
  LEAK(0, "contains", cy_py_contains(o->l, I(1000), L))
  LEAK(0, "len", cy_py_len(o->o, L))
  LEAK(0, "hash", cy_py_hash(o->l, L))
  LEAK(0, "truth", cy_py_truth(o->l, L))
  LEAK(0, "iter", CyPy* x = cy_py_iter(o->l, L); while (cy_py_next(x, L)) {})
  LEAK(0, "iter err", cy_py_iter(o->o, L))
  LEAK(0, "next err", cy_py_next(o->o, L))
  LEAK(0, "str", cy_py_str(o->l, L))
  LEAK(0, "repr", cy_py_repr(o->sur, L))
  LEAK(0, "format", cy_py_format(D(1.5), S(".9f"), L))
  LEAK(0, "format err", cy_py_format(o->s, S(".9f"), L))
  LEAK(0, "type_name", cy_py_type_name(o->c))
  LEAK(0, "isinstance", cy_py_isinstance(o->c, 1))
  LEAK(0, "isinstance_of err", cy_py_isinstance_of(o->c, o->c, L))
  LEAK(0, "to_int", cy_py_to_int(I(100000)->o, L))
  LEAK(0, "to_int idx", cy_py_to_int(o->idx->o, L))
  LEAK(0, "to_int bad", cy_py_to_int(o->bidx->o, L))
  LEAK(0, "to_int big", cy_py_to_int(o->big->o, L))
  LEAK(0, "to_int fresh big", cy_py_to_int(o->bigi->o, L))
  LEAK(0, "to_int huge", cy_py_to_int(o->huge->o, L))
  LEAK(0, "to_int type", cy_py_to_int(o->s->o, L))
  LEAK(0, "to_uint", cy_py_to_uint(I(100000)->o, L))
  LEAK(0, "to_uint neg", cy_py_to_uint(o->neg->o, L))
  LEAK(0, "to_uint -1", cy_py_to_uint(I(-1000)->o, L))
  LEAK(0, "to_uint bigi", cy_py_to_uint(o->bigi->o, L))
  LEAK(0, "to_uint t", cy_py_to_uint(o->s->o, L))
  LEAK(0, "int big", cy_py_int(ev("'9' * 40"), L))
  LEAK(0, "int err", cy_py_int(o->s, L))
  LEAK(0, "float", cy_py_float(ev("'1.25'"), L))
  LEAK(0, "float err", cy_py_float(o->s, L))
  LEAK(0, "to_float", cy_py_to_float(ev("F()")->o, L))
  LEAK(0, "to_float err", cy_py_to_float(o->s->o, L))
  LEAK(0, "to_float ovf", cy_py_to_float(o->huge->o, L))
  LEAK(0, "to_bool err", cy_py_to_bool(o->s->o, L))
  LEAK(0, "to_str", cy_py_to_str(o->s->o, L))
  LEAK(0, "to_str sur", cy_py_to_str(o->sur->o, L))
  LEAK(0, "to_str err", cy_py_to_str(o->l->o, L))
  LEAK(0, "to_bytes", cy_py_to_bytes(ev("b'abcdefg'")->o, L))
  LEAK(0, "to_bytes mv", cy_py_to_bytes(ev("memoryview(b'0123456789')[::-3]")->o, L))
  LEAK(0, "to_bytes err", cy_py_to_bytes(o->l->o, L))
  LEAK(0, "to_bytes item", cy_py_to_bytes(o->mv->o, L))
  LEAK(0, "copy", n = 0; cy_py_copy_f64(o->mv->o, NULL, &n, L); cy_py_copy_f64(o->mv->o, buf, &n, L))
  LEAK(0, "copy no", cy_py_copy_f64(o->l->o, NULL, &n, L))
  LEAK(0, "elements", cy_py_elements(o->l->o, -1, "l", L))
  LEAK(0, "elements gen", cy_py_elements(o->it->o, -1, "l", L))
  LEAK(0, "elements typed", cy_py_elements(ev("typed()")->o, -1, "l", L))
  LEAK(0, "elements none", cy_py_elements(o->o->o, -1, "l", L))
  LEAK(0, "elements bad iter", cy_py_elements(o->bit->o, -1, "l", L))
  LEAK(0, "elements want", cy_py_elements(o->l->o, 7, "l", L))
  LEAK(0, "elements str", cy_py_elements(o->s->o, 7, "l", L))
  LEAK(0, "pairs", cy_py_pairs(o->d->o, L))
  LEAK(0, "pairs map", cy_py_pairs(o->map->o, L))
  LEAK(0, "pairs bad", cy_py_pairs(o->bmap->o, L))
  LEAK(0, "pairs not", cy_py_pairs(o->l->o, L))
  LEAK(0, "list_f64", cy_py_box(cy_py_list_f64((f64[]){ 1, 2, 3 }, 3), L))
  LEAK(0, "list_i64", cy_py_box(cy_py_list_i64((i64[]){ 100000, 200000, 3 }, 3), L))
  LEAK(0, "dict_put", void* k = cy_py_new_dict(); cy_py_dict_put(k, cy_py_from_str(S("abc")), cy_py_from_int(70000)); cy_py_box(k, L))
  LEAK(0, "dict_put err", CyPy* k = cy_py_box(cy_py_new_dict(), L); cy_py_dict_put(k->o, cy_py_new_list(3), cy_py_from_int(70000)))
  LEAK(0, "set_put err", CyPy* k = cy_py_box(cy_py_new_set(), L); cy_py_set_put(k->o, cy_py_new_list(3)))
  LEAK(0, "import", cy_py_import("os.path", L))
  LEAK(0, "import err", cy_py_import("os.nope", L))
  LEAK(0, "import err 2", cy_py_import("xml.nope", L))
  LEAK(2000, "import err 3", cy_py_import("nope_mod", L))
  LEAK(0, "import err 4", cy_py_import("xml.etree.ElementTree.nope.a", L))
  LEAK(0, "from_fn", fn(t_add, 2, "add"))
  LEAK(0, "callback", ev("add(1000, 2000)"))
  LEAK(0, "callback fail", ev("fail(17)"))
  LEAK(0, "callback type", ev("add('x', 2)"))
  LEAK(0, "callback nargs", ev("add(2)"))
  LEAK(0, "through", CALL(ev("through"), o->bad))
  LEAK(0, "catches", CALL(ev("catches"), o->bad))
  LEAK(2000, "deep", ev("deep(20)"))
  LEAK(1000, "tries", ev("tries()"))
  LEAK(0, "next framed", CyPy* x = cy_py_builtin(N("map"), ARGS(ev("add"), ev("[1000, 2]"), ev("[1000, 2]")), 3, L); while (cy_py_next(x, L)) {})
  LEAK(0, "method from __main__", cy_py_method(ev("['2', '1']"), N("sort"), ARGS(ev("eval")), 0, (CyPyName*[]){ N("key") }, 1, L))
  LEAK(0, "apply from __main__", cy_py_apply(ev("eval"), ev("['[1, 2]']"), NULL, L))
  LEAK(0, "liar", cy_py_to_bytes(ev("Liar(bytes)")->o, L))
  LEAK(0, "exception", python_object(o->bad)) LEAK(0, "exception from Cypra", python_object(ev("fail"))) LEAK(0, "raise", cy_py_raise(ev("ValueError('x' * 20)"), L))
  LEAK(0, "raise class", cy_py_raise(ev("ValueError"), L)) LEAK(0, "raise other", cy_py_raise(o->l, L)) LEAK(0, "exit", ev("sys.exit(1000)"))
  if (!g_np) return NULL;
  LEAK(0, "np copy", cy_py_copy_f64(ev("arr")->o, NULL, &n, L))
  LEAK(0, "np copy 2d", cy_py_copy_f64(ev("arr2")->o, NULL, &n, L))
  LEAK(0, "np copy obj", cy_py_copy_f64(ev("np.array(['a'])")->o, NULL, &n, L))
  LEAK(0, "np copy u8", i64 v[1]; n = 1; cy_py_copy_i64(ev("u8")->o, v, &n, L))
  LEAK(0, "np int", cy_py_to_int(ev("npi")->o, L))
  LEAK(0, "np bool", cy_py_to_bool(ev("npb")->o, L))
  LEAK(0, "np bool err", cy_py_to_bool(ev("npi")->o, L))
  LEAK(0, "np truth", cy_py_truth(ev("arr"), L))
  LEAK(0, "np + ", cy_py_binary(CY_PY_ADD, true, ev("arr"), ev("arr2"), L))
#undef LEAK
  return NULL;
}
static __attribute__((noinline)) void leak_try(int k, const Operands* o) { CyHandler h; if (CY_TRY(h)) { leak_case(k, o, NULL); CY_POP(h); } }
static i64 python_blocks(void) {
  for (int i = 0; i < 3; i++) { cy_gc_collect(); I(i + 5000); }
  ex("gc.collect()");
  cy_gc_collect();
  I(5000);
  return cy_py_to_int(cy_py_call(ev("sys.getallocatedblocks"), NULL, 0, NULL, 0, L)->o, L);
}
static i64 references(void) { return cy_py_to_int(ev("sum(map(sys.getrefcount, operands))")->o, L); }
static void test_leaks(void) { /* CYPRA_LEAK_ROUNDS=100000 takes about a minute */
  cypra_functions();
  ex("class Idx:\n  def __index__(self): return 5\nclass BadIdx:\n  def __index__(self): raise KeyError('i')\nclass Big:\n  v = 1 << 70\n  def __index__(self): return Big.v\n"
     "class F:\n  def __float__(self): return 1.5\nclass C: pass\nc = C(); c.x = 'v' * 50\n"
     "class It:\n  def __iter__(self): return iter([1, 2, 'x' * 30])\nclass BadIt:\n  def __iter__(self): raise TypeError('no')\n"
     "class Map:\n  def keys(self): return ['a']\n  def items(self): return [('a', [1])]\nclass BadMap(Map):\n  def items(self): return [('a',)]\n"
     "def f(*a, **k): return [a, k]\ndef bad(*a, **k): raise ValueError('bad' * 10)\ndef typed():\n  yield 1\n  raise TypeError('x')\n"
     "def deep(n):\n  if n == 0: bad()\n  through(lambda: deep(n - 1))\ndef tries():\n  for i in range(40):\n    try: through(bad)\n    except ValueError: pass\n");
  CyPy* l = ev("[c, f, bad, 1 << 70, -1 << 70, [1.5, 2.5, 3.5], {'a': 1, 'b': [2]}, 'some text' * 5, Idx(), BadIdx(), Big(), It(), BadIt(), Map(), BadMap(), 1 << 5000, object(),"
               " 'a\\ud800' + 'b' * 40, memoryview(array.array('d', [1, 2, 3, 4]))[::2], Big.v, ValueError, int, eval, sys]");
  set("operands", l);
  Operands o;
  for (int i = 0; i < (int)(sizeof o / sizeof(CyPy*)); i++) ((CyPy**)&o)[i] = cy_py_index(l, I(i), L);
  g_np = installed("numpy");
  if (g_np) ex("import numpy as np\narr = np.arange(5.0); arr2 = np.zeros((2, 2)); npi = np.int64(5); npb = np.bool_(True); u8 = np.array([2**63], dtype='u8')");
  CyS wanted = cys_getenv(S("CYPRA_LEAK_ROUNDS"));
  int rounds = cy_s_truth(wanted) ? atoi(cy_cstr(wanted)) : is_env("CY_GC_STRESS") ? 100 : 3000, r;
  const char* name;
  for (int k = 0; r = rounds, (name = leak_case(k, NULL, &r)); k++) {
    for (int i = 0; i < 300 && i < rounds; i++) leak_try(k, &o);
    python_blocks();
    i64 refs = references(), blocks = python_blocks();
    f64 mb = memory_mb(false);
    for (int i = 0; i < r; i++) leak_try(k, &o);
    blocks = python_blocks() - blocks;
    refs = references() - refs;
    mb = memory_mb(false) - mb;
    checks++;
    const i64 few = r / 100 + 900; /* compiling fills some caches */
    if (blocks > few || refs > few || refs < -few || mb > 40) FAILED("%s, %d times: %lld blocks, %lld references, %.0f MB", name, r, (long long)blocks, (long long)refs, mb);
  }
  __asm__ volatile("" : : "r"(&o) : "memory");
}

/* ---- libraries */
static void* t_square(void* env, void* const* a, const CyLoc* loc) { (void)env; f64 x = cy_py_to_float(a[0], loc); return cy_py_from_float(x * x - 2); }
static void* t_model(void* env, void* const* a, const CyLoc* loc) { /* a * x + b on arrays */
  (void)env;
  return new_ref(cy_py_binary(CY_PY_ADD, false, cy_py_binary(CY_PY_MUL, false, cy_py_wrap(a[1]), cy_py_wrap(a[0]), loc), cy_py_wrap(a[2]), loc));
}
static CyPy* pair(void* a, void* b) {
  void* t = cy_py_new_tuple(2);
  cy_py_tuple_put(t, 0, a);
  cy_py_tuple_put(t, 1, b);
  return cy_py_box(t, L);
}
static void test_libs(void) {
  begin();
  if (installed("numpy")) {
    CyPy *np = cy_py_import("numpy", L), *a = M(M(np, "arange", I(12)), "reshape", I(3), I(4));
    CHECK_STR(cy_py_str(ATTR(a, "shape"), L), "(3, 4)");
    CHECK(cy_py_to_float(M0(a, "sum")->o, L) == 66.0);
    CHECK_STR(cy_py_str(cy_py_index(a, pair(cy_py_from_int(1), cy_py_from_int(-1)), L), L), "7");
    CHECK_STR(cy_py_str(ATTR(cy_py_binary(CY_PY_MATMUL, false, a, ATTR(a, "T"), L), "shape"), L), "(3, 3)");
    RAISES_HAS(E(VALUE), "operands could not be broadcast together", cy_py_binary(CY_PY_ADD, false, a, M(np, "arange", I(5)), L));
    RAISES_HAS(E(VALUE), "numpy.linalg.LinAlgError: Singular matrix", M(ATTR(np, "linalg"), "inv", M(np, "zeros", ev("(2, 2)"))));
    RAISES_HAS(E(MEMORY), "Unable to allocate", M(np, "ones", ev("10**15")));
    RAISES_HAS(E(INDEX), "index 10 is out of bounds", cy_py_index(a, I(10), L));
    CHECK_STR(cy_py_str(M(CALL(ATTR(np, "vectorize"), fn(t_square, 1, "square")), "__call__", ev("[1.0, 2.0]")), L), "[-1.  2.]");
  }
  if (installed("pandas")) {
    ex("import pandas as pd\ndf = pd.DataFrame({'name': ['a', 'b', 'a'], 'x': [1.0, 2.0, 3.0]})");
    CyPy* df = ev("df");
    CHECK(cy_py_len(df, L) == 3);
    CHECK(cy_py_to_float(cy_py_index(M0(cy_py_index(M(df, "groupby", T("name")), T("x"), L), "sum"), T("a"), L)->o, L) == 4.0);
    CHECK_STR(cy_py_str(M0(M(cy_py_index(df, T("x"), L), "apply", fn(t_square, 1, "square")), "tolist"), L), "[-1.0, 2.0, 7.0]");
    RAISES(E(KEY), "'missing'", cy_py_index(df, T("missing"), L));
    CHECK(cy_py_len(M(df, "query", T("x > 1 and name == 'a'")), L) == 1); /* looks at the frame of its caller */
    CHECK_STR(cy_py_str(M0(M(df, "eval", T("x + 1")), "tolist"), L), "[2.0, 3.0, 4.0]");
    RAISES_HAS(T_PYERR, "UndefinedVariableError: name 'nope' is not defined", M(df, "query", T("nope > 1")));
    /* pandas counts references to find chained assignments: the usual ones must not look like that */
    ex("import warnings; filters = warnings.filters[:]; warnings.simplefilter('error')");
    CyPy* col = cy_py_index(df, T("x"), L);
    cy_py_set_index(df, T("y"), cy_py_binary(CY_PY_MUL, false, col, I(2), L), L);
    cy_py_set_index(df, T("y"), cy_py_binary(CY_PY_ADD, true, cy_py_index(df, T("y"), L), I(1), L), L);
    cy_py_set_index(ATTR(df, "loc"), pair(cy_py_from_int(0), cy_py_from_str(S("y"))), I(50), L);
    cy_py_method(df, N("sort_values"), ARGS(T("y"), ev("True")), 1, (CyPyName*[]){ N("inplace") }, 1, L);
    CHECK_STR(cy_py_str(M0(cy_py_index(df, T("y"), L), "tolist"), L), "[5.0, 7.0, 50.0]");
    ex("warnings.filters[:] = filters; warnings.simplefilter('ignore', BytesWarning)");
    CHECK_HAS(cy_py_str(df, L), "  name    x     y\n1    b  2.0   5.0\n");
    CHECK_STR(cy_py_str(cy_py_index(ATTR(df, "loc"), pair(cy_py_from_int(2), cy_py_from_str(S("x"))), L), L), "3.0");
  }
  if (installed("scipy")) {
    CyPy* opt = cy_py_import("scipy.optimize", L);
    f64 root = cy_py_to_float(cy_py_call(ATTR(opt, "brentq"), ARGS(fn(t_square, 1, "square"), I(0), I(2)), 3, NULL, 0, L)->o, L);
    CHECK(fabs(root - sqrt(2)) < 1e-9);
    /* curve_fit counts the parameters with inspect.signature() */
    CyPy* fit = M(opt, "curve_fit", fn(t_model, 3, "model"), ev("__import__('numpy').arange(5.0)"), ev("__import__('numpy').arange(5.0) * 3 + 1"));
    CHECK_STR(cy_py_str(M(cy_py_index(fit, I(0), L), "round", I(6)), L), "[3. 1.]");
    RAISES(E(TYPE), "expected int from Python but got float", CALL(ATTR(opt, "brentq"), fn(t_raise, 1, "wants_int"), I(0), I(2)));
  }
  if (installed("matplotlib")) {
    M(cy_py_import("matplotlib", L), "use", T("Agg"));
    CyPy *plt = cy_py_import("matplotlib.pyplot", L), *buf = CALL(cy_py_import("io.BytesIO", L), ev("b''"));
    M(plt, "plot", ev("[1, 2, 3]"), ev("[1, 4, 9]"));
    M(plt, "title", T("\xD9\x85\xD8\xB1\xD8\xAD\xD8\xA8\xD8\xA7"));
    cy_py_method(plt, N("savefig"), ARGS(buf, T("png")), 1, (CyPyName*[]){ N("format") }, 1, L);
    CyListU8* png = cy_py_to_bytes(M0(buf, "getvalue")->o, L);
    CHECK(CY_LEN(png) > 3000 && !memcmp(png->data, "\x89PNG", 4));
    M(plt, "close", T("all"));
  }
  if (installed("sklearn")) {
    ex("from sklearn.linear_model import LinearRegression\nfrom sklearn.ensemble import RandomForestRegressor\nimport numpy as np\nX = np.arange(40.0).reshape(-1, 1); y = 2 * X[:, 0] + 1");
    CyPy* model = M(cy_py_call(ev("LinearRegression"), NULL, 0, NULL, 0, L), "fit", ev("X"), ev("y"));
    CHECK(fabs(cy_py_to_float(cy_py_index(ATTR(model, "coef_"), I(0), L)->o, L) - 2.0) < 1e-9);
    CyPy* forest = cy_py_call(ev("RandomForestRegressor"), ARGS(I(20), I(4)), 0, (CyPyName*[]){ N("n_estimators"), N("n_jobs") }, 2, L); /* threads */
    CHECK(cy_py_to_float(M(M(forest, "fit", ev("X"), ev("y")), "score", ev("X"), ev("y"))->o, L) > 0.9);
    RAISES_HAS(E(VALUE), "sklearn.exceptions.NotFittedError: ", M(cy_py_call(ev("LinearRegression"), NULL, 0, NULL, 0, L), "predict", ev("X")));
  }
  if (installed("requests")) { /* no network: a server in a thread of this process */
    ex("import requests, threading, http.server\nclass H(http.server.BaseHTTPRequestHandler):\n  def do_GET(self):\n    self.send_response(200); self.end_headers(); self.wfile.write(b'{\"ok\": [1, 2]}')\n"
       "  def log_message(self, *a): pass\nserver = http.server.HTTPServer(('127.0.0.1', 0), H)\nthreading.Thread(target=server.serve_forever, daemon=True).start()\n"
       "session = requests.Session(); session.trust_env = False\nurl = 'http://127.0.0.1:%d/' % server.server_port");
    CHECK_STR(cy_py_str(M0(M(ev("session"), "get", ev("url")), "json"), L), "{'ok': [1, 2]}");
    ex("server.shutdown(); server.server_close()");
    RAISES_HAS(E(OS), "requests.exceptions.Connect", cy_py_method(ev("session"), N("get"), ARGS(ev("url"), D(2)), 1, (CyPyName*[]){ N("timeout") }, 1, L));
  }
  if (installed("PIL")) {
    CyPy* img = M(cy_py_import("PIL.Image", L), "new", T("RGB"), ev("(4, 2)"), ev("(255, 0, 7)"));
    CyListU8* px = cy_py_to_bytes(M0(img, "tobytes")->o, L);
    CHECK(CY_LEN(px) == 24 && px->data[0] == 255 && px->data[23] == 7);
    RAISES_HAS(E(OS), "PIL.UnidentifiedImageError: cannot identify image file", M(cy_py_import("PIL.Image", L), "open", ev("io.BytesIO(b'nonsense')")));
  }
  if (installed("sqlalchemy")) {
    ex("import sqlalchemy as sa\nengine = sa.create_engine('sqlite://')\nwith engine.begin() as c:\n  c.execute(sa.text('create table t (a int, b text)'))\n"
       "  c.execute(sa.text('insert into t values (:a, :b)'), [{'a': i, 'b': str(i)} for i in range(3)])");
    CHECK_STR(cy_py_str(ev("engine.connect().execute(sa.text('select sum(a), max(b) from t')).fetchone()"), L), "(3, '2')");
    RAISES_HAS(T_PYERR, "sqlalchemy.exc.OperationalError: (sqlite3.OperationalError) no such table: no_table", ev("engine.connect().execute(sa.text('select * from no_table'))"));
    CHECK_STR(((CyPyExc*)last)->kind, "OperationalError");
  }
  if (installed("lxml") && installed("bs4")) {
    CHECK_STR(cy_py_str(ev("__import__('lxml.etree').etree.fromstring('<a><b>x</b></a>').find('b').text"), L), "x");
    ex("import bs4");
    CHECK_STR(cy_py_str(ev("bs4.BeautifulSoup('<p>Hi <b>there</b></p>', 'html.parser').b.string"), L), "there");
  }
  ex("import concurrent.futures as cf\nwith cf.ThreadPoolExecutor(4) as pool: total = sum(pool.map(lambda x: x * x, range(100)))");
  CHECK(cy_py_to_int(ev("total")->o, L) == 328350);
  ex("import subprocess\nout = subprocess.run([sys.executable, '-c', 'print(6 * 7)'], capture_output=True, text=True).stdout.strip()");
  CHECK_STR(cy_py_str(ev("out"), L), "42");
  ex("import ctypes, sqlite3, ssl, decimal, hashlib, asyncio\nasync def co(): await asyncio.sleep(0); return 5\nfive = asyncio.run(co())");
  CHECK(cy_py_to_int(ev("five")->o, L) == 5);
}

/* ---- things that need a process of their own */
static void say(const char* z) { cy_out(z, (i64)strlen(z)); }
static void* t_say(void* env, void* const* a, const CyLoc* loc) { (void)env; cy_out("cypra in callback\n", 18); (void)a; (void)loc; return cy_py_none(); }
static void* t_say_exit(void* env, void* const* a, const CyLoc* loc) { (void)env; (void)a; (void)loc; cy_out("callback at exit\n", 17); return cy_py_none(); }
static void child(const char* what) {
#define IS(name) (!strcmp(what, name))
  if (IS("lazy")) { /* nothing of Python */
#ifdef _WIN32
    say(GetModuleHandleW(L"python312.dll") || GetModuleHandleW(L"python314.dll") ? "loaded\n" : "not loaded\n");
#else
    char t[1 << 16] = ""; /* the files that lie in memory */
    FILE* f = fopen("/proc/self/maps", "r");
    bool hit = false;
    while (f && fgets(t, sizeof t, f)) hit |= strstr(t, "libpython") != NULL;
    if (f) fclose(f);
    say(hit ? "loaded\n" : "not loaded\n");
#endif
    return;
  }
  if (IS("nopython")) { cy_py_import("sys", L); return; }
  if (IS("nopython2")) {
    CyHandler h;
    for (int i = 0; i < 2; i++) if (CY_TRY(h)) { cy_py_import("sys", L); CY_POP(h); } else { say(cy_types[h.exc->h.tid].name); say("\n"); }
    return;
  }
  if (IS("order")) {
    say("1 cypra\n");
    begin();
    ex("print('2 python')");
    say("3 cypra, ");
    ex("print('4 python', end=', ')");
    say("5 cypra\n");
    ex("import sys; sys.stderr.write('6 python err, ')");
    say("7 cypra\n");
    ex("sys.stdout.write('8 python\\n'); sys.stderr.write('9 python err\\n'); sys.stdout.buffer.write(b'10 bytes\\n')");
    say("11 cypra\n");
    set("say", fn(t_say, 0, "say"));
    ex("print('12 python'); say(); print('13 python')");
    say("14 cypra\n");
    ex("import subprocess, os\nsubprocess.run([sys.executable, '-c', 'print(15, \"child\")'])");
    say("16 cypra\n");
    ex("os.system('echo 17 shell')");
    ex("import logging, warnings; logging.warning('18 log')");
    say("19 cypra \xD8\xB3\n");
    ex("print('20 \\u0633 \\ud800'.replace('\\ud800', ''))\nimport threading\nt = threading.Thread(target=print, args=('21 thread',)); t.start(); t.join()");
    say("22 cypra\n");
    return;
  }
  if (IS("exit")) { begin(); ex("import atexit; atexit.register(print, 'atexit')"); ex("sys.exit(7)"); }
  if (IS("exitmsg")) { begin(); ex("sys.exit('the end')"); }
  if (IS("interrupt")) { begin(); ex("raise KeyboardInterrupt"); }
  if (IS("uncaught")) { begin(); ex("import atexit; atexit.register(print, 'atexit')"); ex("raise ValueError('gone')"); }
  if (IS("exitcode")) { begin(); cy_exit(9); }
  if (IS("exitdeep")) { begin(); set("quit_", fn(t_exit, 1, "quit_")); ex("import atexit; atexit.register(print, 'atexit')"); ex("try: quit_(6)\nfinally: print('finally')"); }
  if (IS("shutdown")) { /* objects that are alive at the end, in the order of a Python program */
    begin();
    set("late", fn(t_say_exit, 0, "late"));
    ex("import atexit, threading, time\natexit.register(late)\ndef work(): time.sleep(0.2); print('thread done')\nthreading.Thread(target=work).start()\n"
       "threading.Thread(target=time.sleep, args=(60,), daemon=True).start()\n"
       "class Loud:\n  def __del__(self): print('deleted')\n");
    g_box = ev("Loud()");
    CyPy* f = ev("open(os.environ['CYPRA_TEST_FILE'], 'w')");
    M(f, "write", T("written at exit"));
      say("end of main\n");
    __asm__ volatile("" : : "r"(f));
    return;
  }
  if (IS("libs")) { /* exit after everything that may leave threads behind */
    test_libs();
    ex("pool = cf.ThreadPoolExecutor(2); fut = pool.submit(sum, [1, 2])");
    if (installed("matplotlib.pyplot")) g_box = cy_py_builtin(N("eval"), ARGS(T("__import__('matplotlib.pyplot').pyplot.figure()")), 1, L);
    printf("%d failures\n", failures);
    fflush(stdout);
    cy_exit(failures ? 1 : 12);
  }
  if (IS("atexit")) { /* functions that fail or exit at exit; one of a thread */
    cypra_functions();
    ex("atexit.register(tell, 'first'); atexit.register(quit_, 9); atexit.register(fail, 17)\ndef late(): collect(); tell([same(i) for i in range(3)])\natexit.register(late)");
    ex("quit_(5)");
  }
  if (IS("late")) { cypra_functions(); ex("class Z:\n  def __del__(self): tell('del')\nimport __main__; __main__.keep = Z()"); g_box = python_object(ev("fail")); return; } /* called when Cypra is gone */
  if (IS("exitmsg2")) { cypra_functions(); ex("def a():\n  try: through(b)\n  finally: tell('a')\ndef b():\n  try: through(lambda: sys.exit('bye'))\n  finally: tell('b')\natexit.register(tell, 'atexit')\na()"); }
  if (IS("daemon")) { /* threads that print until the end, and longer */
    begin();
    ex("import time\ndef spam():\n  while True: print('x' * 50)\nfor i in range(4): threading.Thread(target=spam, daemon=True).start()\ntime.sleep(0.05)");
    for (int i = 0; i < 100000; i++) I(i + 1000);
    return;
  }
  if (IS("closed")) {
    cypra_functions();
    ex("print('a' * 200000); sys.stdout.write('b' * 70000 + '\\n')");
    say("cypra\n");
    ex("import subprocess\nprint('one', end=' '); subprocess.Popen([sys.executable, '-c', 'print(\"two\")'], stdout=sys.stdout).wait(); print('three', end='')\nsys.stdout.close()");
    say(" four\n");
    return;
  }
  if (IS("heavy")) { /* libraries with threads and exit functions of their own, still in use */
    cypra_functions();
    ex("import numpy, matplotlib; matplotlib.use('Agg')\nimport matplotlib.pyplot as plt, pandas, multiprocessing as mp, concurrent.futures\nfig = plt.figure(); df = pandas.DataFrame({'a': [1]})\n"
       "pool = concurrent.futures.ThreadPoolExecutor(2); f = pool.submit(time.sleep, 0.1); p = mp.get_context('spawn').Process(target=print, args=('child',)); p.start(); p.join()");
    g_box = ev("(fig, df, plt, pool, f, p, add)");
    say("end\n");
    return;
  }
  if (IS("exe")) { say(cy_cstr(cy_py_str(cy_py_import("sys.executable", L), L))); return; }
  if (IS("where")) {
    begin();
    ex("import site\nprint(sys.executable); print(sys.prefix); print(sys.base_prefix); print(sys.argv[3:]); print(repr(sys.path[0])); print(sys.flags.utf8_mode)\n"
       "print(sys._base_executable if os.name == 'nt' else ''); print([p for p in sys.path if 'site-packages' in p or 'dist-packages' in p][:1]); print(sys.version_info[:2])\n"
       "print(sys.stdout.encoding, sys.stdout.isatty(), sys.stdout.fileno())");
    return;
  }
  if (IS("spawn")) { begin(); ex("import multiprocessing as mp, operator\nwith mp.get_context('spawn').Pool(2) as p: print(p.map(operator.neg, [1, 2, 3]))"); return; }
  if (IS("local")) { begin(); say("found "); ex("import cypra_local_module as m; print(m.value)"); return; }
  if (IS("start")) {
    f64 t = now();
    cy_py_import("sys", L);
    printf("%.1f\n", (now() - t) * 1e3);
    return;
  }
  if (IS("print")) { begin(); f64 t = now(); ex("for i in range(200000): print(i, 'x')"); fprintf(stderr, "%.0f ns\n", (now() - t) * 1e9 / 2e5); return; }
  if (IS("quiet")) { cy_py_import("sys", L); return; }
  if (IS("numpy")) { f64 t = now(); cy_py_import("numpy", L); printf("%.1f\n", (now() - t) * 1e3); return; }
}

typedef struct Result { i64 code; CyS out, err; } Result;
static Result run(const char* what) {
  CyListStr* l = cy_alloc(sizeof *l, CY_T_LIST_STR);
  const char* z[] = { NULL, "child", what, "two words", "\xD8\xB3" };
  char* b = cy_alloc(8 + 5 * sizeof(CyS), CY_T_BUF_STR);
  l->data = (CyS*)(void*)(b + 8);
  CY_SET_CAP(l, 5);
  for (int i = 0; i < 5; i++) { l->data[i] = i ? S(z[i]) : g_self; CY_SET_LEN(l, i + 1); }
  i64 h = cys_run(l, CY_S_NONE);
  Result r = { cys_run_code(h), cys_run_out(h), cys_run_err(h) };
  cys_run_free(h);
  return r;
}
#define ENV(name, value) cys_setenv(S(name), S(value))
#define EXPECT(code_, out_) do { checks++; if (r.code != (code_) || !eq(cy_str_replace(r.out, S("\r"), S(""), -1), out_)) \
  FAILED("exit %lld\n--- out\n%.*s\n--- err\n%.*s", (long long)r.code, (int)LEN(r.out), DATA(r.out), (int)LEN(r.err), DATA(r.err)); } while (0)

static void test_process(void) {
  begin();
  char text[3000];
  CyS dir = cy_str_replace(cy_py_str(ev("__import__('tempfile').mkdtemp(prefix='cypra-py-')"), L), S("\\"), S("/"), -1), old_python = cys_getenv(S("CYPRA_PYTHON"));
  CyS file = cy_str_concat(dir, S("/out.txt"));
  Result r;
  r = run("lazy"); EXPECT(0, "not loaded\n");
  r = run("exit"); EXPECT(7, "atexit\n");
  r = run("exitmsg"); EXPECT(1, ""); CHECK_HAS(r.err, "the end\n");
#ifdef _WIN32
  r = run("interrupt"); EXPECT(0xC000013A, "");
#else
  r = run("interrupt"); EXPECT(-2, ""); /* the signal, as with Python */
#endif
  CHECK_HAS(r.err, "KeyboardInterrupt");
  r = run("uncaught"); EXPECT(1, "atexit\n"); CHECK_HAS(r.err, "test.cyp:7:3:\nValueError: gone\n");
  r = run("exitcode"); EXPECT(9, "");
  r = run("exitdeep"); EXPECT(6, "finally\natexit\n");
  cys_setenv(S("CYPRA_TEST_FILE"), file);
  r = run("shutdown"); EXPECT(0, "end of main\nthread done\ncallback at exit\ndeleted\n");
  CHECK(LEN(r.err) == 0);
  set("path", cy_py_box(cy_py_from_str(file), L));
  CHECK_STR(cy_py_str(ev("open(path).read()"), L), "written at exit");

  r = run("atexit"); EXPECT(5, "[0, 1, 2]\nfirst\n"); CHECK_HAS(r.err, "ValueError: from cypra"); CHECK_HAS(r.err, "SystemExit: 9");
  r = run("late"); EXPECT(0, ""); CHECK_HAS(r.err, "RuntimeError: tell() is a Cypra function, and the Cypra program has ended");
  r = run("exitmsg2"); EXPECT(1, "b\na\natexit\n"); CHECK_STR(cy_str_replace(r.err, S("\r"), S(""), -1), "bye\n");
  r = run("daemon"); CHECK(r.code == 0 && LEN(r.err) == 0 && LEN(r.out) % 51 == 0);
  r = run("closed"); CHECK(r.code == 0 && LEN(r.err) == 0 && LEN(cy_str_replace(r.out, S("\r"), S(""), -1)) == 270001 + 1 + 6 + 8 + 5 + 6);
  CHECK_HAS(r.out, "b\ncypra\none two"); CHECK_HAS(r.out, "three four\n");
  if (installed("matplotlib") && installed("pandas")) { r = run("heavy"); EXPECT(0, "child\nend\n"); }

  /* stdout and stderr in one file: the order is that of the program */
  snprintf(text, sizeof text, "\"\"%.*s\" child order > \"%.*s\" 2>&1\"", (int)LEN(g_self), DATA(g_self), (int)LEN(file), DATA(file));
#ifndef _WIN32
  snprintf(text, sizeof text, "\"%.*s\" child order > \"%.*s\" 2>&1", (int)LEN(g_self), DATA(g_self), (int)LEN(file), DATA(file));
#endif
  CHECK(system(text) == 0);
  CHECK_STR(cy_py_str(ev("open(path, encoding='utf-8').read()"), L),
            "1 cypra\n2 python\n3 cypra, 4 python, 5 cypra\n6 python err, 7 cypra\n8 python\n9 python err\n10 bytes\n11 cypra\n12 python\ncypra in callback\n13 python\n"
            "14 cypra\n15 child\n16 cypra\n17 shell\nWARNING:root:18 log\n19 cypra \xD8\xB3\n20 \xD8\xB3 \n21 thread\n22 cypra\n");
  r = run("order"); /* a pipe */
  CHECK_HAS(cy_str_replace(r.out, S("\r"), S(""), -1), "1 cypra\n2 python\n3 cypra, 4 python, 5 cypra\n7 cypra\n8 python\n10 bytes\n11 cypra\n12 python\ncypra in callback\n13 python\n14 cypra\n15 child\n16 cypra\n17 shell\n19");

  /* the current directory is importable */
  cy_py_set_index(g_env, T("dir"), cy_py_box(cy_py_from_str(dir), L), L);
  ex("with open(dir + '/cypra_local_module.py', 'w') as f: f.write('value = 3')");
  CyS old = cys_cwd();
  cys_chdir(dir);
  r = run("local"); EXPECT(0, "found 3\n");
  cys_chdir(old);

  /* finding Python */
  ex("import venv\nwin = os.name == 'nt'\nbase = sys._base_executable if win else sys.executable\nvenv.create(dir + '/env', with_pip=False)\n"
     "py = os.path.abspath(dir + ('/env/Scripts/python.exe' if win else '/env/bin/python3'))\n"
     "def where(exe, prefix): return f'{exe}\\n{prefix}\\n{sys.base_prefix}\\n'\nenv = os.path.abspath(dir + '/env')");
  CyS in_env = cy_py_str(ev("where(py, env)"), L), in_base = cy_py_str(ev("where(base, sys.base_prefix)"), L);
  CyS rest = cy_py_str(ev("\"['two words', '\\u0633']\\n''\\n1\\n\" + (base if win else '') + '\\n'"), L);
#define WHERE(value, want) do { cys_setenv(S("CYPRA_PYTHON"), value); r = run("where"); CyS o_ = cy_str_replace(r.out, S("\r"), S(""), -1); \
  checks++; if (r.code || !cy_str_startswith(cy_str_lower(o_), cy_str_lower(cy_str_concat(want, rest)))) FAILED("exit %lld\n%.*s\n%.*s", (long long)r.code, (int)LEN(o_), DATA(o_), (int)LEN(r.err), DATA(r.err)); } while (0)
  WHERE(cy_py_str(ev("base"), L), in_base);
  CHECK_HAS(r.out, "-packages"); /* Debian calls the folder dist-packages */
  CHECK_HAS(r.out, "utf-8 False 1");
  WHERE(cy_py_str(ev("os.path.dirname(base)"), L), in_base);
  WHERE(cy_py_str(ev("py"), L), in_env);
  CHECK_HAS(r.out, "env");
  WHERE(cy_py_str(ev("env"), L), in_env);
  WHERE(cy_str_concat(dir, S("/env")), in_env);
#ifdef _WIN32
  WHERE(cy_py_str(ev("os.path.join(os.path.dirname(base), 'python%d%d.dll' % sys.version_info[:2])"), L), in_base);
#endif
  CyS path = cys_getenv(S("PATH")), virtual = cys_getenv(S("VIRTUAL_ENV"));
  cys_setenv(S("VIRTUAL_ENV"), cy_str_concat(dir, S("/env")));
  WHERE(S(""), in_env);
  ENV("VIRTUAL_ENV", "");
  cys_setenv(S("PATH"), cy_str_concat(cy_str_concat(cy_str_concat(dir, S(";\"")), cy_py_str(ev("os.path.dirname(base)"), L)), S("\"")));
#ifdef _WIN32
  WHERE(S(""), in_base);
  /* the aliases of the Microsoft Store are no Python; then the registry */
  cys_setenv(S("PATH"), cy_str_concat(cys_getenv(S("LOCALAPPDATA")), S("\\Microsoft\\WindowsApps;C:\\Windows\\System32")));
  cys_setenv(S("CYPRA_PYTHON"), S(""));
  r = run("where");
  CHECK(r.code == 0 && has(r.out, "python.exe"));
  printf("  from the registry: %.*s\n", (int)cy_str_find(r.out, S("\n"), 0) - 1, DATA(r.out));
#endif
  cys_setenv(S("PATH"), path);
  cys_setenv(S("VIRTUAL_ENV"), cy_s_has(virtual) ? virtual : S(""));
#ifdef _WIN32
  /* odd values of CYPRA_PYTHON that are clear enough */
  static const char* const forms[] = { "'\"' + base + '\"'", "'  ' + base + ' '", "os.path.dirname(base) + os.sep", "os.path.dirname(base) + '\\\\python3.dll'",
                                       "os.path.dirname(base) + '\\\\PYTHON%d%d.DLL' % sys.version_info[:2]" };
  CyS exe = cy_str_lower(cy_py_str(ev("base"), L));
  for (size_t i = 0; i < sizeof forms / sizeof *forms; i++) {
    cys_setenv(S("CYPRA_PYTHON"), cy_py_str(ev(forms[i]), L));
    r = run("exe");
    checks++;
    if (r.code || !cy_str_eq(cy_str_lower(r.out), exe)) FAILED("%s: %.*s%.*s", forms[i], (int)LEN(r.out), DATA(r.out), (int)LEN(r.err), DATA(r.err));
  }
  ENV("CYPRA_PYTHON", "C:/Windows/System32/kernel32.dll");
  r = run("nopython"); CHECK(r.code == 1); CHECK_HAS(r.err, "kernel32.dll cannot be used: it does not export Py_InitializeEx");
#endif
  ENV("CYPRA_PYTHON", "C:/no/such/python.exe");
  r = run("nopython");
  CHECK(r.code == 1);
  CHECK_HAS(r.err, "RuntimeError: CYPRA_PYTHON is set to 'C:/no/such/python.exe', where no usable Python was found\nhint: set it to the path of python.exe of a 64-bit Python 3.8 or newer");
  r = run("nopython2"); EXPECT(0, "RuntimeError\nRuntimeError\n");
  cys_setenv(S("CYPRA_PYTHON"), cy_str_concat(dir, S("/cypra_local_module.py")));
  r = run("nopython"); CHECK(r.code == 1); CHECK_HAS(r.err, "no Python library belongs to ");
#ifdef _WIN32
  ex("os.mkdir(dir + '/x86')\nd = bytearray(open(os.path.join(os.path.dirname(base), 'python3.dll'), 'rb').read())\n"
     "pe = int.from_bytes(d[60:64], 'little'); d[pe + 4:pe + 6] = (0x14c).to_bytes(2, 'little')\n"
     "for n in ('python.exe', 'python312.dll'): open(dir + '/x86/' + n, 'wb').write(d)\n");
  cys_setenv(S("CYPRA_PYTHON"), cy_str_concat(dir, S("/x86/python.exe")));
  r = run("nopython"); CHECK(r.code == 1); CHECK_HAS(r.err, "it is not a 64-bit Python for this processor");
#endif
  cys_setenv(S("CYPRA_PYTHON"), cy_s_has(old_python) ? old_python : S(""));
  ENV("PYTHONUTF8", "0");
  r = run("where"); CHECK(has(r.out, "''\r\n0\r\n") || has(r.out, "''\n0\n"));
  ENV("PYTHONUTF8", "1");
  r = run("where"); CHECK(has(r.out, "''\r\n1\r\n") || has(r.out, "''\n1\n"));
  ENV("PYTHONUTF8", "");
  r = run("spawn"); EXPECT(0, "[-1, -2, -3]\n");
  f64 t = now();
  r = run("libs");
  CHECK(r.code == 12);
  if (r.code != 12) printf("%.*s\n%.*s\n", (int)LEN(r.out), DATA(r.out), (int)LEN(r.err), DATA(r.err));
  printf("  all libraries, start to end: %.1f s\n", now() - t);
  ex("import shutil; shutil.rmtree(dir, ignore_errors=True)");
}

/* ---- speed */
#define BENCH(label, n, python, stmt) do { f64 best = 1e9; for (int r_ = 0; r_ < 5; r_++) { f64 t_ = now(); for (i64 i = 0; i < (n); i++) { stmt; } \
    f64 d_ = now() - t_; best = d_ < best ? d_ : best; } \
  f64 p_ = python ? cy_py_to_float(CALL(ev("timed"), T(python), I(n))->o, L) : 0; \
  const char* u_ = (n) == 1 ? "ms" : "ns"; const f64 k_ = (n) == 1 ? 1e-6 : 1; /* single operations on big data in ms */ \
  printf("  %-42s %7.1f %s", label, best / (f64)(n) * 1e9 * k_, u_); if (p_) printf("   Python %7.1f %s", p_ * k_, u_); printf("\n"); } while (0)
static __attribute__((noinline)) void caught(CyPy* o, bool attribute) {
  CyHandler h;
  if (CY_TRY(h)) { if (attribute) ATTR(o, "nothing"); else cy_py_int(o, L); CY_POP(h); }
}
static void bench(void) {
  begin();
  ex("import timeit\nclass C:\n  def __init__(self): self.x = 1\n  def m(self, a, b): return a\n  def e(self): pass\nc = C()\nd = {}\ndef cb(a, b): return a + b\n"
     "text = 'some text of a usual length'\ndef timed(s, n):\n  setup = 'from operator import add'\n  return min(timeit.repeat(s, setup, number=n, repeat=5, globals=globals())) / n * 1e9");
  CyPy *c = ev("c"), *one = I(1000), *two = I(2000), *m = NULL, *add = fn(t_add, 2, "add"), *text = ev("text");
  CyS s = S("some text of a usual length");
  set("badd", add);
  f64 x = 0; i64 k = 0;
  BENCH("attribute (int)", 1000000, "c.x", m = ATTR(c, "x"));
  BENCH("attribute, dropped at once", 1000000, "c.x", cy_py_drop(ATTR(c, "x")));
  BENCH("method m(int, int), boxes ready", 1000000, "c.m(1000, 2000)", M(c, "m", one, two));
  BENCH("method m(int, int), converted each time", 1000000, "c.m(1000, 2000)", M(c, "m", I(i), I(i)));
  BENCH("C method str.count(str)", 1000000, "text.count('x')", M(text, "count", T("x")));
  BENCH("call with a keyword", 1000000, "c.m(1000, b=2000)", cy_py_method(c, N("m"), ARGS(one, two), 1, (CyPyName*[]){ N("b") }, 1, L));
  BENCH("a + b (int objects)", 1000000, "c.x + c.x", cy_py_binary(CY_PY_ADD, false, one, two, L));
  BENCH("a < b", 1000000, NULL, k += cy_py_test(CY_PY_LT, one, two, L));
  BENCH("int to Python and back", 1000000, NULL, k += cy_py_to_int(I(i)->o, L));
  BENCH("float to Python and back", 1000000, NULL, x += cy_py_to_float(D((f64)i)->o, L));
  BENCH("str to Python (27 characters)", 1000000, NULL, cy_py_box(cy_py_from_str(s), L));
  BENCH("str from Python (27 characters)", 1000000, NULL, cy_py_to_str(text->o, L));
  BENCH("round trip Cypra -> Cypra function (2 ints)", 1000000, "cb(1000, 2000)", CALL(add, one, two));
  BENCH("1e6 calls of a Cypra function in Python", 1, "[cb(1000, 2000) for _ in range(1000000)]", cy_py_drop(ev("[badd(1000, 2000) for _ in range(1000000)]")));
  f64 p = cy_py_to_float(ev("timed('badd(1000, 2000)', 1000000)")->o, L);
  printf("  %-42s %7.1f ns   Python %7.1f ns\n", "Python calls a Cypra function", p, cy_py_to_float(ev("timed('cb(1000, 2000)', 1000000)")->o, L));
  BENCH("caught Python exception (ValueError)", 20000, NULL, caught(text, false));
  BENCH("caught AttributeError (PythonError)", 20000, NULL, caught(c, true));
  enum { BIG = 1000000 };
  f64* v = malloc(BIG * sizeof *v);
  for (int i = 0; i < BIG; i++) v[i] = i * 0.5;
  CyPy* l = NULL;
  BENCH("list[float] 1e6 -> Python list", 1, NULL, l = cy_py_box(cy_py_list_f64(v, BIG), L));
  BENCH("Python list -> list[float] 1e6", 1, NULL, ({ CyPy* e = cy_py_elements(l->o, -1, "", L); i64 n = cy_py_count(e); for (i64 j = 0; j < n; j++) v[j] = cy_py_to_float(cy_py_item(e, j), L); cy_py_drop(e); }));
  if (installed("numpy")) {
    ex("import numpy as np\narr = np.arange(1e6)");
    CyPy *arr = ev("arr"), *np = ev("np");
    BENCH("list[float] 1e6 -> list -> np.array", 1, NULL, l = cy_py_box(cy_py_list_f64(v, BIG), L); m = M(np, "array", l));
    BENCH("np.array of 1e6 -> list[float]", 1, "arr.tolist()", ({ i64 n = BIG; cy_py_copy_f64(arr->o, v, &n, L); }));
    BENCH("np.float32 array of 1e6 -> list[float]", 1, NULL, ({ i64 n = BIG; static CyPy* a32; if (!a32) a32 = ev("arr.astype('f4')"); cy_py_copy_f64(a32->o, v, &n, L); }));
    BENCH("np.sum of 10 numbers", 100000, "small.sum()", ({ static CyPy* sm; if (!i && !sm) { ex("small = np.arange(10.0)"); sm = ev("small"); g_box = sm; } M0(sm, "sum"); }));
  }
  CHECK(k != 1 && x != 1 && m != NULL);
  free(v);
}

/* ------------------------------------------------------------------ */
void cy_user_main(void) {
  setvbuf(stdout, NULL, _IONBF, 0);
  g_self = cys_abspath(cy_str_z(cy_argv[0]));
  if (cy_argc > 2 && !strcmp(cy_argv[1], "child")) { child(cy_argv[2]); return; }
  static const struct { const char *group, *name; void (*fn)(void); } tests[] = {
    { "core", "import", test_import }, { "core", "operations", test_ops }, { "core", "scalars", test_scalars }, { "core", "containers", test_containers },
    { "core", "numpy arrays", test_numpy }, { "errors", "errors", test_errors }, { "calls", "callbacks", test_calls }, { "memory", "memory", test_memory },
    { "hostile", "hostile objects", test_hostile }, { "hostile", "exceptions", test_exceptions }, { "leaks", "leaks", test_leaks },
    { "libs", "libraries", test_libs }, { "process", "processes", test_process }, { "bench", "speed", bench } };
  for (size_t i = 0; i < sizeof tests / sizeof *tests; i++) {
    bool wanted = cy_argc < 2 && strcmp(tests[i].group, "bench");
    for (int k = 1; k < cy_argc; k++) wanted = wanted || !strcmp(cy_argv[k], tests[i].group);
    if (!wanted) continue;
    printf("%s\n", tests[i].name);
    CyHandler h;
    f64 t = now();
    if (CY_TRY(h)) { tests[i].fn(); CY_POP(h); }
    else FAILED("%s: %.*s at %s", cy_types[h.exc->h.tid].name, (int)LEN(h.exc->message), DATA(h.exc->message), tests[i].name);
    printf("  %.2f s\n", now() - t);
  }
  printf("%d checks, %d failures, %lld collections\n", checks, failures, (long long)cy_gc_count());
  cy_exit(failures != 0);
}
