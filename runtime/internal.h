/* Shared between the runtime sources only (gc.c, str.c, os.c, thread.c). */
#ifndef CYPRA_INTERNAL_H
#define CYPRA_INTERNAL_H
#include "cypra.h"

/* gc.c */
void cy_thread_init(void* stack_base);  /* sets up cy_th and an empty heap for the calling thread */
void cy_thread_destroy(void);           /* runs finalizers and releases the calling thread's heap */
void cy_heap_finish(void);              /* runs the finalizers of Python's objects in the calling thread's heap */
void cy_heap_reset(void);               /* drops every object of the calling thread's heap (finalizers run), keeps some memory */
const void* cy_object_at(CyHeap* h, const void* p); /* the start of the object in heap h that p leads to, or NULL */
/* A table that is made at its first use. Each thread that finds none makes its own, in memory of the system that is all 0; the first one that is done makes it known to
   the others, who give theirs back. Nobody waits for another thread, because that one may be torn out of its work (cy_tear), and nobody writes what others read. */
void* cy_table_room(size_t n);
const void* cy_table_ready(const void** place, void* mine, size_t n);
extern u64 cy_text_epoch;               /* what str.c noted about long texts in another epoch may belong to other bytes: their memory was used again */
extern bool cy_text_noted;              /* somebody noted something in this epoch */
CY_NORET void cy_uncaught(CyExc* e);    /* prints the report to stderr and exits with status 1 */

/* Set by fiber.c: marks what the stacks of the waiting fibers of this thread refer to */
extern void (*cy_mark_fibers)(CyHeap* h, void (*mark)(CyHeap*, const char* lo, const char* hi));
/* cores_rt.h, a part of thread.c */
extern void (*cy_loop_leave)(const CyHandler* to); /* an exception goes there */
extern const u32* cy_loop_stop;         /* not 0: nobody needs the rounds any more */
void cy_tear(u64 thread, CyHandler* const* chunk); /* gc.c: takes a thread out of its rounds */
u64 cy_thread_id(void);
void cy_heap_renew(void);
void cy_str_forget(void);               /* str.c: what this thread has remembered about texts */

/* os.c */
/* Set by fiber.c: let other fibers run while this one waits. -2 and false: the caller has to wait itself. */
extern int (*cy_socket_hook)(i64 socket, bool write, i64 ms);
extern bool (*cy_sleep_hook)(f64 seconds);
/* Ctrl+C and other signals (see "signals" in os.c): those that have arrived and that the main thread has not answered yet, a bit for each number.
   Who waits looks at them: `if (SIGNALLED()) { give back what is held; cy_signal_answer(); wait again }`. */
extern u32 cy_signals;
#define SIGNALLED() (__builtin_expect(__atomic_load_n(&cy_signals, __ATOMIC_RELAXED) != 0, 0) && cy_signal_here())
bool cy_signal_here(void);              /* may this thread answer them now? */
void cy_signal_answer(void);            /* raises KeyboardInterrupt, or calls the function of signal.signal() and returns */
bool cy_on_main(void);                  /* is this the thread that runs the modules? */
bool cy_signal_throws(void);            /* would the answer be a KeyboardInterrupt and nothing else? */
void cy_signals_init(void);
void cy_signals_block(void);            /* for every other thread */
void cy_signals_end(bool over);         /* true: the program ends, nothing is raised any more */
#define CY_INTERRUPTED INT64_MIN        /* the code for cy_exit() then */
CY_NORET void cy_die_interrupted(void); /* the end after a KeyboardInterrupt that nobody caught, as CPython does it */
void cy_count_owned(void);              /* before a thread gets another cell of cys_own(): collects when it seems to have forgotten some */
u32 cy_finals_where(u32 tid, bool (*is)(const void* obj)); /* gc.c: how many objects of a type with a finalizer this thread has for which is() holds */
bool cy_finals_to_ask(void);                              /* gc.c: false: cy_finals_open() has nothing to look at */
u32 cy_finals_open(bool (*open)(const void* obj));         /* gc.c: the same for what holds something open, which is never true again once it was false */
void cy_slot_tls(i64 socket, i64 tls, void (*drop)(i64 tls)); /* tls.c: what goes with the socket */
void cy_io_init(void);
void cy_out_rescue(void);              /* the same for stdout, but it never waits: for a program that ends in the middle of anything */
void cy_io_shutdown(void);              /* flushes stdout and every open file */
#endif
