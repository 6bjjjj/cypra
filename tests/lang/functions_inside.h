/* C functions that find the functions they call inside of something: a list, a value that may be missing, an object, the result of a function */
#include "cypra.h"
typedef struct { CY_LIST_FIELDS(CyClosure*) } FunctionList;
typedef struct { CyObj h; CyClosure* f; } Holder;
static i64 run_one(CyClosure* f) { return ((i64 (*)(void*))f->code)(f->env); }
static i64 run_all(void* fs) { FunctionList* v = fs; i64 s = 0; for (i64 i = 0; i < CY_LEN(v); i++) s += run_one(v->data[i]); return s; }
static i64 run_maybe(void* f) { return f ? run_one(f) : 0; }
static i64 run_held(void* o) { return run_one(((Holder*)o)->f); }
static i64 run_result(void* f) { CyClosure* c = f; return run_one(((CyClosure* (*)(void*))c->code)(c->env)); }
