/* What the processor can do, asked once when the program starts; part of gc.c. The number is the level of the x86-64 ABI:
     1  every x86-64 (SSE2)
     2  SSE4.2, POPCNT
     3  AVX2, BMI, BMI2, LZCNT, F16C
     4  AVX-512 F, BW, CD, DQ, VL
   The maker and the name of the processor do not count, only what it says it can do, and whether the system saves the wide registers when it
   changes from one thread to another: without that their contents would be lost. LZCNT and TZCNT need the question, too: older processors run
   them as other instructions, without an error.
   Some instructions belong to no level, because processors of the same age have them or do not: cy_special has a bit for each kind (CY_HAS_... in cypra.h).
   CYPRA_CPU=basic, v2, v3 or v4 lowers the level and leaves out the special instructions, to test what other processors would do; v2+clmul and
   basic+sha+clmul leave the named ones in. */
#include <stdio.h>
#include <stdlib.h>
int cy_cpu = 1;
int cy_special = 0;

#if defined(__x86_64__)
#include <cpuid.h>
static int cpu_level(void) {
  u32 a, b, c, d, saved, high;
  const u32 v2 = 1u << 9 | 1u << 13 | 1u << 19 | 1u << 20 | 1u << 23; /* SSSE3, CMPXCHG16B, SSE4.1, SSE4.2, POPCNT */
  if (!__get_cpuid(1, &a, &b, &c, &d) || (c & v2) != v2) return 1;
  const u32 avx = 1u << 27 | 1u << 28 | 1u << 29; /* XGETBV works, AVX, F16C */
  if ((c & avx) != avx) return 2;
  __asm__ volatile(".byte 0x0f, 0x01, 0xd0" : "=a"(saved), "=d"(high) : "c"(0)); /* xgetbv: what the system saves */
  if ((saved & 6) != 6) return 2;
  if (!__get_cpuid(0x80000001u, &a, &b, &c, &d) || !(c >> 5 & 1)) return 2; /* LZCNT */
  const u32 v3 = 1u << 3 | 1u << 5 | 1u << 8; /* BMI, AVX2, BMI2 */
  if (!__get_cpuid_count(7, 0, &a, &b, &c, &d) || (b & v3) != v3) return 2;
  const u32 v4 = 1u << 16 | 1u << 17 | 1u << 28 | 1u << 30 | 1u << 31;
  return (b & v4) == v4 && (saved & 0xe6) == 0xe6 ? 4 : 3;
}
static int cpu_special(void) {
  u32 a, b, c, d;
  const u32 sse = 1u << 9 | 1u << 19; /* SSSE3, SSE4.1 */
  if (!__get_cpuid(1, &a, &b, &c, &d) || (c & sse) != sse) return 0;
  int has = c >> 1 & 1 ? CY_HAS_CLMUL : 0;
  if (__get_cpuid_count(7, 0, &a, &b, &c, &d) && b >> 29 & 1) has |= CY_HAS_SHA;
  return has;
}
#else
static int cpu_level(void) { return 1; }
static int cpu_special(void) { return 0; }
#endif

/* One line for people: "AMD EPYC Processor, level v3 (AVX2)" */
const char* cy_cpu_describe(void) {
  static char line[200];
  char name[49] = "";
#if defined(__x86_64__)
  u32 a, b, c, d;
  if (__get_cpuid(0x80000004u, &a, &b, &c, &d))
    for (u32 i = 0; i < 3; i++) {
      __get_cpuid(0x80000002u + i, &a, &b, &c, &d);
      const u32 part[4] = { a, b, c, d };
      memcpy(name + 16 * i, part, 16);
    }
  static const char* const levels[] = { "", "basic (SSE2)", "v2 (SSE4.2)", "v3 (AVX2)", "v4 (AVX-512)" };
  const char* from = name;
  while (*from == ' ') from++;
  for (size_t n = strlen(name); n && name[n - 1] == ' ';) name[--n] = 0;
  const int most = cpu_level();
  snprintf(line, sizeof line, "%s, level %s%s%s%s", *from ? from : "x86-64 processor", levels[cy_cpu], cy_special & CY_HAS_SHA ? ", SHA" : "",
           cy_special & CY_HAS_CLMUL ? ", CLMUL" : "", cy_cpu < most || cy_special != cpu_special() ? ", lowered by CYPRA_CPU" : "");
#elif defined(__aarch64__)
  snprintf(line, sizeof line, "%sARM64 processor, NEON", name);
#else
  snprintf(line, sizeof line, "%sprocessor", name);
#endif
  return line;
}

static void cpu_look(void) {
  const char* most = getenv("CYPRA_CPU");
  cy_cpu = cpu_level();
  cy_special = cpu_special();
  if (!most) return;
  const size_t len = strcspn(most, "+");
  const int n = len == 5 && !memcmp(most, "basic", 5) ? 1 : len == 2 && most[0] == 'v' && most[1] >= '1' && most[1] <= '4' ? most[1] - '0' : 0;
  if (!n) return;
  if (n < cy_cpu) cy_cpu = n;
  cy_special &= (strstr(most, "+sha") ? CY_HAS_SHA : 0) | (strstr(most, "+clmul") ? CY_HAS_CLMUL : 0);
}
