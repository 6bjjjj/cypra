/* Bytes for the standard output, for the module sys */
#ifndef CYPRA_SYSOUT_H
#define CYPRA_SYSOUT_H
#include "cypra.h"
#include "textarg.h"
CYA_FN void cyo_write(const void* data) { cy_out((const char*)CYA_BYTES(data), CYA_LEN(data)); }
#endif
