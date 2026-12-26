/* Does a program that chooses the level "basic" (runtime/cpu.h) really run on the first x86-64? It is run one instruction at a time, and every
   instruction of the program file that is newer than SSE2 is reported; what the C library does is its own choice. Linux, x86-64, first thread only.

     gcc -O2 -w stepcheck.c -o stepcheck
     cypra build some.cyp -o some
     CYPRA_CPU=basic ./stepcheck ./some ARGS...

   Two things are reported that do no harm: one XGETBV of cpu_level(), which asks cpuid before, and TZCNT, which gcc uses for operands that are not 0
   because older processors run it as BSF with the same result. About 300000 steps in a second; the variable STEPS sets the most (60 million). */
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <sys/ptrace.h>
#include <sys/user.h>
#include <sys/wait.h>
typedef unsigned char u8; typedef uint64_t u64;
/* name of the extension, or NULL */
static const char* newer(const u8* p) {
  int f3 = 0, f2 = 0, o16 = 0, i = 0;
  for (;; i++) { if (p[i] == 0xF3) f3 = 1; else if (p[i] == 0xF2) f2 = 1; else if (p[i] == 0x66) o16 = 1; else if (p[i] == 0x2E || p[i] == 0x3E || (p[i] >= 0x64 && p[i] <= 0x67) || p[i] == 0xF0) continue; else break; if (i > 8) return NULL; }
  if (p[i] == 0xC4 || p[i] == 0xC5) return "VEX (AVX, AVX2, BMI)";
  if (p[i] == 0x62) return "EVEX (AVX-512)";
  if ((p[i] & 0xF0) == 0x40) i++;
  if (p[i] != 0x0F) return NULL;
  const u8 b = p[i + 1];
  if (b == 0x38) return "SSSE3, SSE4, MOVBE or CRC32";
  if (b == 0x3A) return "SSSE3 or SSE4 (0F 3A)";
  if (b == 0xB8 && f3) return "POPCNT";
  if (b == 0xBC && f3) return "TZCNT";   /* harmless when its operand is not 0: older processors run BSF */
  if (b == 0xBD && f3) return "LZCNT";
  if ((b == 0x7C || b == 0x7D || b == 0xD0) && (o16 || f2)) return "SSE3";
  if ((b == 0x12 || b == 0x16) && (f3 || (f2 && b == 0x12))) return "SSE3 (MOVDUP)";
  if (b == 0xF0 && f2) return "SSE3 (LDDQU)";
  if (b == 0x01 && p[i + 2] == 0xD0) return "XGETBV";
  return NULL;
}
int main(int argc, char** argv) {
  if (argc < 2) return 2;
  pid_t c = fork();
  if (!c) { ptrace(PTRACE_TRACEME, 0, 0, 0); execv(argv[1], argv + 1); _exit(127); }
  int st; waitpid(c, &st, 0);
  char real[4096]; if (!realpath(argv[1], real)) return 2;
  char path[64]; snprintf(path, sizeof path, "/proc/%d/maps", c);
  u64 lo = 0, hi = 0; FILE* m = fopen(path, "r"); char line[4600];
  while (fgets(line, sizeof line, m)) { u64 a, b; char r[8]; if (sscanf(line, "%lx-%lx %7s", &a, &b, r) == 3 && r[2] == 'x' && strstr(line, real)) { if (!lo) lo = a; hi = b; } }
  fclose(m); if (!lo) { fprintf(stderr, "no code of %s found\n", real); return 2; }
  snprintf(path, sizeof path, "/proc/%d/mem", c); int fd = open(path, O_RDONLY);
  u8* code = malloc(hi - lo + 16); memset(code + (hi - lo), 0, 16); pread(fd, code, hi - lo, (off_t)lo);
  u8* seen = calloc(hi - lo, 1); long steps = 0, own = 0, places = 0, bad = 0; int sig = 0; const long most = getenv("STEPS") ? atol(getenv("STEPS")) : 60000000;
  u64 base = 0; { FILE* q; snprintf(path, sizeof path, "/proc/%d/maps", c); q = fopen(path, "r"); while (fgets(line, sizeof line, q)) if (strstr(line, real)) { sscanf(line, "%lx", &base); break; } fclose(q); }
  while (ptrace(PTRACE_SINGLESTEP, c, 0, sig) == 0) {
    if (waitpid(c, &st, 0) < 0 || WIFEXITED(st) || WIFSIGNALED(st)) break;
    sig = WSTOPSIG(st) == SIGTRAP ? 0 : WSTOPSIG(st); if (++steps > most) { printf("stopped after %ld steps\n", steps); kill(c, 9); break; }
    u64 ip = (u64)ptrace(PTRACE_PEEKUSER, c, offsetof(struct user_regs_struct, rip), 0);
    if (ip < lo || ip >= hi) continue;
    own++; if (seen[ip - lo]) continue;
    seen[ip - lo] = 1; places++; const char* n = newer(code + (ip - lo));
    if (n && bad++ < 25) printf("%lx: %s  (%02x %02x %02x %02x %02x)\n", ip - base, n, code[ip - lo], code[ip - lo + 1], code[ip - lo + 2], code[ip - lo + 3], code[ip - lo + 4]);
  }
  printf("%s: %ld steps, %ld in the program, %ld places, %ld newer than SSE2, exit %d\n", argv[1], steps, own, places, bad, WIFEXITED(st) ? WEXITSTATUS(st) : -1); return bad != 0;
}
