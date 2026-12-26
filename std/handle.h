/* Things outside of the heap that belong to an object of the program: a buffer of the graphics card, a font, a window.

     typedef struct { CyHandle h; int number; } Mine;
     static void mine_free(void* cell) { close_it(((Mine*)cell)->number); }
     Mine* m = cy_handle(sizeof(Mine), mine_free);

   When nothing refers to the cell any more, the collector calls mine_free(cell). This happens in the middle of some allocation on the
   thread that made the cell, or when the thread ends: the function must not allocate, raise or wait. It is called once, unless the owner
   has released the thing before: cy_handle_drop(cell) does that and may be repeated.

   For Cypra the cell is a `File`: a field `_h: File` keeps it alive, objects with such a field cannot be sent to another thread, and the
   leading underscore keeps people from calling the methods of a file on it.

   Only types have finalizers, and the compiler writes the list of the types of a program. The row of the type Py belongs to the bridge to
   Python and is free in all other programs, so the cells take that one: CY_BUILTIN_TYPES is expanded after this header has been read. */
#ifndef CY_HANDLE_H
#define CY_HANDLE_H
#include "cypra.h"
#ifndef CY_HANDLES /* newer runtimes have all of this themselves */
#ifdef CY_PYBRIDGE_H
#error "this module cannot be used together with the bridge to Python"
#endif

typedef struct CyHandle { CyObj h; void (*free)(void* cell); } CyHandle;
extern void* cy_alloc_final(size_t size, u32 tid); /* gc.c: for types with a finalizer */
extern void cy_gc_external(size_t bytes);          /* gc.c: memory elsewhere counts when the time of the next collection is chosen */

static CY_UNUSED void cy_handle_drop(void* cell) {
  CyHandle* h = cell;
  void (*f)(void*) = h->free;
  h->free = 0;
  if (f) f(cell);
}
static CY_UNUSED void* cy_handle(size_t size, void (*free)(void*)) {
  CyHandle* h = cy_alloc_final(size, CY_T_PY);
  h->free = free;
  return h;
}
#undef CY_PY_FN
#define CY_PY_FN(f) cy_handle_drop
#endif
#endif
