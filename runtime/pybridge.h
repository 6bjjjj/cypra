/* Python bridge: a Cypra program loads the CPython library at run time and uses Python objects through these functions.
   Only programs that import Python modules include this file and link pybridge.c.

   Objects.  A Cypra value of type Py is a CyPy*: a GC object that owns one reference. "ref" below is a raw PyObject* as void*.
             "new ref" means the receiver owns it; "borrowed" means it does not. No function here returns NULL unless it says so.
             A borrowed ref taken from a box stays valid until the next function that returns a box, even when the box itself is
             dead by then. Boxes of None, True and False may be shared: only a box from cy_py_wrap may be written to.
   Errors.   A Python exception becomes a Cypra exception raised at `loc` (see cy_py_fail).
   Threads.  Everything runs on the thread that used Python first (the compiler guarantees that this is the main thread); it
             holds the GIL, and lets other Python threads run when Python itself does and now and then when boxes are made.
   Frames.   Python code expects to be called from a Python frame: DataFrame.query() uses sys._getframe(1), pandas counts references
             to find chained assignments, eval("x") without globals needs those of its caller. Therefore calls of functions, methods
             and classes written in Python, o[k], o[k] = v, del o[k] and o += v of their objects go through a small Python function
             of the module __main__. Functions and types written in C are used directly, because a frame costs 20 to 30 ns, and so
             are attributes; when one of them (eval, exec, dir, a property ...) complains that there is no frame, it is used again
             from __main__. That would be too late when it has used up an iterator or run a function meanwhile, so functions written in
             C with such an argument get a frame at once, as does next() of map, filter, itertools and classes written in Python.
             Other operators and comparisons never have a frame.
   Output.   sys.stdout and sys.stderr of Python write into the buffer of cy_out, so the order of all output is that of the program.
   The end.  cy_exit_hook runs threading._shutdown() and the atexit functions, which may still call Cypra functions, then gives
             back the objects of the main heap that are Python's (cy_heap_finish), so that Python closes its files, and finalizes Python. */
#ifndef CY_PYBRIDGE_H
#define CY_PYBRIDGE_H
#include "cypra.h"

typedef struct CyPy { CyObj h; void* o; } CyPy;
void cy_py_finalize(void* box);                              /* finalizer of type CY_T_PY */
extern void* cy_py_keep;                                     /* GC root of the runtime; listed in cy_globals */
/* Supplied by the program: type id of PythonError. Its layout is CyPyExc. */
extern const u32 cy_py_error_tid;
typedef struct CyPyExc { CyExc base; CyS kind, traceback; } CyPyExc;

/* A name used by the program; a static object per distinct name. `ref` is the interned str, filled in at first use. */
typedef struct CyPyName { const char* text; void* ref; } CyPyName;

/* ---- modules and boxes */
/* "numpy", "matplotlib.pyplot", "os.path.join". As in `from a import b`, an attribute of the module goes before a submodule that is
   not loaded yet. Loads Python when needed; RuntimeError when there is none (see CYPRA_PYTHON in pybridge.c). */
CyPy* cy_py_import(const char* path, const CyLoc* loc);
CyPy* cy_py_box(void* new_ref, const CyLoc* loc);            /* takes the reference; NULL raises the pending Python error */
CyPy* cy_py_wrap(void* borrowed);                            /* a box with its own reference */
void cy_py_drop(CyPy* temporary);                            /* releases the reference now; the box must not be used again */
/* Raises the pending Python error. The first class of its MRO that Cypra has under the same name decides the type; Exception and
   everything else is PythonError, whose `kind` is the bare class name ("AttributeError"). The message is str(e), with the full class
   name in front unless the class is exactly that one: "json.decoder.JSONDecodeError: Expecting value: ...". SystemExit and
   KeyboardInterrupt (code 130) become the SystemExit of exit(); sys.exit("text") prints the text when it leaves Python. */
CY_COLD CY_NORET void cy_py_fail(const CyLoc* loc);
/* `except requests.HTTPError as e`: the Python object of the exception x. For the exception that was raised last it is the original
   object, with all its attributes; for one that came from Cypra a new object of the class with the same name. The local variables of the
   functions in its traceback are gone, so that what they had open is closed. */
CyPy* cy_py_exception(CyExc* x, const CyLoc* loc);
/* Did x come from a Python exception that is an instance of the built-in class `name`? For `except ValueError`. */
bool cy_py_caught(CyExc* x, const char* name);
/* `raise o` for a Python exception, or a class of exceptions (BaseException, as in Python) */
CY_COLD CY_NORET void cy_py_raise(CyPy* o, const CyLoc* loc);

/* ---- operations; operands are never dropped */
CyPy* cy_py_attr(CyPy* o, CyPyName* n, const CyLoc* loc);
void cy_py_set_attr(CyPy* o, CyPyName* n, CyPy* v, const CyLoc* loc);
void cy_py_del_attr(CyPy* o, CyPyName* n, const CyLoc* loc);
/* a[0..npos) are the positional arguments, a[npos..npos+nkw) the values of the keywords kw[0..nkw) */
CyPy* cy_py_call(CyPy* f, CyPy* const* a, i32 npos, CyPyName* const* kw, i32 nkw, const CyLoc* loc);
CyPy* cy_py_method(CyPy* o, CyPyName* n, CyPy* const* a, i32 npos, CyPyName* const* kw, i32 nkw, const CyLoc* loc);
/* f(*args, **kwargs); args is any iterable, kwargs a mapping or NULL */
CyPy* cy_py_apply(CyPy* f, CyPy* args, CyPy* kwargs, const CyLoc* loc);
CyPy* cy_py_builtin(CyPyName* name, CyPy* const* a, i32 n, const CyLoc* loc);  /* builtins.<name>(a...) */
CyPy* cy_py_index(CyPy* o, CyPy* k, const CyLoc* loc);
void cy_py_set_index(CyPy* o, CyPy* k, CyPy* v, const CyLoc* loc);
void cy_py_del_index(CyPy* o, CyPy* k, const CyLoc* loc);
CyPy* cy_py_slice(CyPy* lo, CyPy* hi, CyPy* step, const CyLoc* loc);            /* NULL stands for None */
enum { CY_PY_ADD, CY_PY_SUB, CY_PY_MUL, CY_PY_DIV, CY_PY_FLOORDIV, CY_PY_MOD, CY_PY_POW, CY_PY_MATMUL, CY_PY_AND, CY_PY_OR,
       CY_PY_XOR, CY_PY_SHL, CY_PY_SHR };
CyPy* cy_py_binary(i32 op, bool inplace, CyPy* a, CyPy* b, const CyLoc* loc);
enum { CY_PY_NEG, CY_PY_POS, CY_PY_INVERT, CY_PY_ABS };
CyPy* cy_py_unary(i32 op, CyPy* a, const CyLoc* loc);
enum { CY_PY_LT, CY_PY_LE, CY_PY_EQ, CY_PY_NE, CY_PY_GT, CY_PY_GE };             /* the numbers of Python's Py_LT ... Py_GE */
CyPy* cy_py_compare(i32 op, CyPy* a, CyPy* b, const CyLoc* loc);                 /* may be any object, such as an array */
bool cy_py_test(i32 op, CyPy* a, CyPy* b, const CyLoc* loc);                     /* truth of the comparison */
bool cy_py_truth(CyPy* o, const CyLoc* loc);
bool cy_py_is(CyPy* a, CyPy* b);
bool cy_py_is_none(CyPy* o);
bool cy_py_contains(CyPy* container, CyPy* x, const CyLoc* loc);
i64 cy_py_len(CyPy* o, const CyLoc* loc);
u64 cy_py_hash(CyPy* o, const CyLoc* loc);
CyPy* cy_py_iter(CyPy* o, const CyLoc* loc);
CyPy* cy_py_next(CyPy* it, const CyLoc* loc);                /* NULL at the end */
CY_TEXT(cy_py_str, CY_V(CyPy*, o), CY_V(const CyLoc*, loc))
CY_TEXT(cy_py_repr, CY_V(CyPy*, o), CY_V(const CyLoc*, loc))
CY_TEXT(cy_py_format, CY_V(CyPy*, o), CY_S(spec), CY_V(const CyLoc*, loc))
CY_TEXT(cy_py_type_name, CY_V(CyPy*, o))                             /* "ndarray", "int" */
enum { CY_PY_IS_INT, CY_PY_IS_FLOAT, CY_PY_IS_BOOL, CY_PY_IS_STR, CY_PY_IS_BYTES, CY_PY_IS_LIST, CY_PY_IS_TUPLE, CY_PY_IS_DICT, CY_PY_IS_SET };
bool cy_py_isinstance(CyPy* o, i32 kind);                    /* as isinstance(o, int) in Python: True for a bool */
bool cy_py_isinstance_of(CyPy* o, CyPy* type, const CyLoc* loc);

/* ---- Cypra to Python: new refs; they raise only when memory runs out */
void* cy_py_none(void);
void* cy_py_from_bool(bool v);
void* cy_py_from_int(i64 v);
void* cy_py_from_uint(u64 v);
void* cy_py_from_float(f64 v);
CY_FUNC(void*, cy_py_from_str, CY_S(s))
void* cy_py_from_bytes(CyListU8* b);                         /* bytes */
void* cy_py_list_f64(const f64* v, i64 n);
void* cy_py_list_i64(const i64* v, i64 n);
void* cy_py_new_list(i64 n);                                 /* to be filled with cy_py_list_put */
void cy_py_list_put(void* list, i64 i, void* new_ref);
void* cy_py_new_tuple(i64 n);
void cy_py_tuple_put(void* tuple, i64 i, void* new_ref);
void* cy_py_new_dict(void);
void cy_py_dict_put(void* dict, void* key, void* value);     /* takes both references; an unhashable key raises */
void* cy_py_new_set(void);
void cy_py_set_put(void* set, void* new_ref);
/* A Python callable around a Cypra function value. `thunk` gets borrowed refs, converts them, calls the function and returns
   a new ref. A Cypra exception inside it becomes a Python exception, and the same Cypra exception object again (with its
   original location) when it comes back out of Python uncaught. The closure stays alive as long as Python holds the callable.
   Called with another number of arguments or with keywords it raises TypeError, from another Python thread RuntimeError. */
typedef void* (*CyPyThunk)(void* closure, void* const* args, const CyLoc* loc);
void* cy_py_from_fn(void* closure, CyPyThunk thunk, i32 nparams, const char* name, const CyLoc* loc);

/* ---- Python to Cypra: borrowed refs in; a value of another type raises TypeError: "expected float from Python but got str" */
i64 cy_py_to_int(void* o, const CyLoc* loc);                 /* int and anything with __index__ (numpy integers); not float */
u64 cy_py_to_uint(void* o, const CyLoc* loc);
f64 cy_py_to_float(void* o, const CyLoc* loc);               /* int, float, numpy scalars; not str */
bool cy_py_to_bool(void* o, const CyLoc* loc);               /* bool and numpy.bool_ only */
CY_TEXT(cy_py_to_str, CY_V(void*, o), CY_V(const CyLoc*, loc))              /* str only; a lone half of a surrogate pair becomes U+FFFD */
CyListU8* cy_py_to_bytes(void* o, const CyLoc* loc);         /* bytes, bytearray, memoryview, any buffer of 1-byte elements */
/* When o is a one-dimensional buffer (numpy array, array.array) of numbers: writes n = its length; with out != NULL also copies the
   elements, converted to f64 / i64 (integers and bools convert to f64; floats do not convert to i64). Also takes a pandas Series and
   others that numpy.asarray() turns into such an array; not bytes. Both byte orders, any stride. A uint64 beyond the i64 range
   raises OverflowError. Returns false when o is something else; the caller then converts element by element.
   With out != NULL, *n must say on entry how many elements out has room for (the length from the first call): code of the object may
   run in between, and RuntimeError is raised if it is longer now. Masked arrays of numpy.ma are converted element by element. */
bool cy_py_copy_f64(void* o, f64* out, i64* n, const CyLoc* loc);
bool cy_py_copy_i64(void* o, i64* out, i64* n, const CyLoc* loc);
/* The elements of any iterable except str, bytes and dict as a tuple; `want` >= 0 also checks the number of elements (ValueError).
   `what` names the wanted type in messages: "list[int]". */
CyPy* cy_py_elements(void* o, i64 want, const char* what, const CyLoc* loc);
/* Keys and values of a mapping in turn, as one tuple k0, v0, k1, v1, ... */
CyPy* cy_py_pairs(void* o, const CyLoc* loc);
i64 cy_py_count(CyPy* tuple);
void* cy_py_item(CyPy* tuple, i64 i);                        /* borrowed */
/* int(x), float(x) as Python's own functions do it */
i64 cy_py_int(CyPy* o, const CyLoc* loc);
f64 cy_py_float(CyPy* o, const CyLoc* loc);
#endif
