/* For headers of the library whose functions get texts and lists of the program. A text is an object before texts became values and a pair of
   words after that; both are read and made with these names. */
#ifndef CYPRA_TEXTARG_H
#define CYPRA_TEXTARG_H
#include "cypra.h"
#include <string.h>
#ifdef CY_S_DATA
typedef CyS CyaText;                 /* a parameter */
typedef CyR CyaResult;               /* what a function returns: return CYA_NEW(bytes, length) */
#define CYA_DATA(s) ((const u8*)CY_S_DATA(s))
#define CYA_SIZE(s) cy_s_size(s)
#define CYA_KEEP(s) __asm__ volatile("" : : "g"((s).a))
#define CYA_NEW(p, n) cy_r(cy_str_new((const char*)(p), n))
#else
typedef CyStr* CyaText;
typedef CyStr* CyaResult;
#define CYA_DATA(s) ((const u8*)(s)->data)
#define CYA_SIZE(s) ((s)->len)
#define CYA_KEEP(s) __asm__ volatile("" : : "g"(s)) /* the collector may not take it before this place */
#define CYA_NEW(p, n) cy_str_new((const char*)(p), n)
#endif
#define CYA_FN static __attribute__((unused))
/* Any list of the program. Its C type belongs to the program, and gcc takes it for granted that objects of different types are different
   objects: without `may_alias` it would move the writes of the program behind what is read here. */
typedef struct CyaAny { CY_LIST_FIELDS(void) } __attribute__((may_alias)) CyaAny;
typedef i64 __attribute__((may_alias)) cya_int;
#define CYA_INTS(l) ((cya_int*)((const CyaAny*)(l))->data)
#define CYA_BYTES(l) ((u8*)((const CyaAny*)(l))->data)
#define CYA_LEN(l) CY_LEN((CyaAny*)(l))
#define CYA_SET_LEN(l, n) CY_SET_LEN((CyaAny*)(l), n)
#endif
