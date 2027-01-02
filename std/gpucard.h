/* What the graphics card of this computer can do, and how fast it is: a part of gpu.h. Nothing here goes by the name of a card. The limits come from the driver. What
   it does not tell is measured at the first use, in about a tenth of a second, and kept in the cache of Cypra for this card, this version of its driver and this
   processor:
     near, far    bytes per second when a program on the card reads memory of the processor, and memory of the card. The card has memory of its own when far is much more
     rate, host   simple operations per second on the card, and on the processor with all cores. A card that is not faster (often no card at all, but a program
                  that plays one) gets no loops
     wait         seconds until a start without work is done and the processor knows it, and with which way of waiting that is shortest
     group        iterations in a work group: 64, or more where that is clearly faster
     collect      groups that add to a short list (a histogram) do it in their own memory first

   CYPRA_GPU_LIMITS in the environment makes the card worse than it is, for tests: words with commas between them,
     nomap nolong nodouble   without memory that both sides see all the time, without whole numbers of 64 bits, without float
     own shared              memory of its own or not
     blocks=4 block=65536    storage buffers for one program, bytes of the largest one
     room=32768 threads=128  bytes that a group can share, its largest size
     alone                   the threads of a group do not share inner loops
     collect direct          they collect what they add to a list, or do not
     blocks_from=1000000     products with blocks from so many bytes on, see cyg_kept
     weak strong             slower than the processor or faster
     group=128 poll sleep    the size of a work group, how to wait
     lose=5                  the card stops working after 5 loops */
#ifndef CY_GPUCARD_H
#define CY_GPUCARD_H

/* The part of the runtime for several threads is only in programs that have parallel loops. The others have no loops for the card either */
#ifdef CY_MT
#define CYGC_THREADS cy_cpu_count()
#define CYGC_ALL(n, f, ctx) cy_parallel_for(n, f, ctx)
#else
#define CYGC_THREADS ((i64)1)
#define CYGC_ALL(n, f, ctx) f(ctx, 0, n, 0)
#endif

typedef struct {
  i32 blocks;                  /* storage buffers for one program */
  i32 slots;                   /* numbers for storage buffers; the loops use the last ones, so that those of the program keep their place */
  i64 block;                   /* bytes of the largest buffer that a program can use */
  i32 words;                   /* numbers for one program */
  i32 threads;                 /* the largest work group */
  i32 shared;                  /* bytes that the threads of a group can share; OpenGL promises 32768 */
  bool alone;                  /* they do not: slower on this card, or a test */
  bool collect;                /* blocks collect what they add to a list */
  bool map;                    /* memory that both sides see all the time */
  bool measured;
  f64 reads_host, reads_own, rate, host, wait; /* (near and far are words of Windows) */
  bool poll;                   /* asking again and again is faster than sleeping */
  i32 group;
  u64 lose;                    /* for tests, see above */
} CygCard;
CY_ONE CygCard cygc;
enum { CYGC_BLOCK = 256 };     /* threads of a block that share inner loops, see GROUP in compiler/src/gpu/ptx.rs */

static CY_COLD const char* cygc_limit(const char* name) { /* what follows the word in CYPRA_GPU_LIMITS, or NULL */
  const char* e = cy_getenv("CYPRA_GPU_LIMITS");
  const size_t n = strlen(name);
  while (e && *e) {
    if (!strncmp(e, name, n) && (!e[n] || e[n] == ',' || e[n] == '=')) return e + n + (e[n] == '=');
    e = strchr(e, ',');
    if (e) e++;
  }
  return NULL;
}
static CY_COLD void cygc_limits(void) {
  gl.GetIntegerv(0x90DD, &cygc.slots);
  gl.GetIntegerv(0x90DB, &cygc.blocks);
  gl.GetIntegerv(0x8263, &cygc.words);
  gl.GetIntegerv(0x90EB, &cygc.threads);
  gl.GetIntegerv(0x8262, &cygc.shared);
  gl.GetInteger64v(0x90DE, &cygc.block);
  if (gl.GetError() || cygc.block <= 0) { i32 v = 0; gl.GetIntegerv(0x90DE, &v); cygc.block = v > 0 ? v : (i64)1 << 24; } /* what every driver must have */
  while (gl.GetError()) {}
  cygc.map = cyold.storage && !cygc_limit("nomap");
  const char* e;
  if ((e = cygc_limit("blocks")) && atoi(e) < cygc.blocks) cygc.blocks = atoi(e);
  if ((e = cygc_limit("room")) && atoi(e) < cygc.shared) cygc.shared = atoi(e);
  if ((e = cygc_limit("threads")) && atoi(e) < cygc.threads) cygc.threads = atoi(e);
  cygc.alone = cygc_limit("alone") != NULL;
  if ((e = cygc_limit("lose"))) cygc.lose = (u64)atoll(e);
  if ((e = cygc_limit("block")) && atoll(e) < cygc.block) cygc.block = atoll(e);
}

/* ------------------------------------------------------------------ files in the cache */

CYG_FN u64 cyg_hash(u64 h, const char* s) { for (; *s; s++) h = (h ^ (u8)*s) * 0x100000001b3ull; return h; }
/* The file that belongs to a text, a card and its driver */
static bool cyg_cache_file(char* out, size_t n, const char* text, const char* ending) {
  const char* d = cy_getenv("CYPRA_CACHE");
  char dir[700];
  if (d && *d) snprintf(dir, sizeof dir, "%s/gpu", d);
#ifdef _WIN32
  else if ((d = cy_getenv("LOCALAPPDATA")) && *d) snprintf(dir, sizeof dir, "%s/cypra/gpu", d);
#else
  else if ((d = cy_getenv("HOME")) && *d) snprintf(dir, sizeof dir, "%s/.cache/cypra/gpu", d);
#endif
  else return false;
  u64 h = cyg_hash(0xcbf29ce484222325ull, text), k = cyg_hash(0x9E3779B97F4A7C15ull, text);
  const char* who[3] = { gl.GetString(0x1F00), gl.GetString(0x1F01), gl.GetString(0x1F02) };
  for (i32 i = 0; i < 3; i++) if (who[i]) { h = cyg_hash(h, who[i]); k = cyg_hash(k, who[i]); }
  for (char* p = dir + 1; ; p++) { /* make the folders */
    if (*p == '/' || *p == '\\' || !*p) {
      const char c = *p;
      *p = 0;
#ifdef _WIN32
      CreateDirectoryA(dir, NULL);
#else
      mkdir(dir, 0755);
#endif
      *p = c;
      if (!c) break;
    }
  }
  snprintf(out, n, "%s/%016llx%016llx.%s", dir, (unsigned long long)h, (unsigned long long)k, ending);
  return true;
}
/* Puts a file into its place at once, so that nobody reads half of it */
static bool cyg_cache_write(const char* file, const void* head, size_t nh, const void* body, size_t nb) {
  char tmp[900];
  static u32 turn;
  snprintf(tmp, sizeof tmp, "%s.%llx", file, (unsigned long long)(cyg_hash((u64)(uintptr_t)&turn ^ ++turn, file) ^ (u64)cygc_now()));
  FILE* f = fopen(tmp, "wb");
  if (!f) return false;
  const bool ok = (!nh || fwrite(head, nh, 1, f) == 1) && (!nb || fwrite(body, 1, nb, f) == nb);
  if (fclose(f) || !ok) { remove(tmp); return false; }
  remove(file);
  if (rename(tmp, file)) { remove(tmp); return false; }
  return true;
}

/* ------------------------------------------------------------------ measuring */

/* Reads four numbers in every thread, or calculates 64 rounds with 4 operations each */
static const char cygc_reads[] =
  "layout(local_size_x = GROUP) in;\nlayout(std430, binding = 0) readonly buffer A { uint a[]; };\nlayout(std430, binding = 1) buffer B { uint b[]; };\n"
  "layout(location = 0) uniform uint n;\nvoid main() { uint i = gl_GlobalInvocationID.x * 4u % n; uint s = a[i] + a[i + 1u] + a[i + 2u] + a[i + 3u]; if (s == 0x12345678u) b[0] = s; }\n";
static const char cygc_counts[] =
  "layout(local_size_x = GROUP) in;\nlayout(std430, binding = 0) readonly buffer A { uint a[]; };\nlayout(std430, binding = 1) buffer B { uint b[]; };\n"
  "layout(location = 0) uniform uint n;\nvoid main() { float x = float(gl_GlobalInvocationID.x) * 1e-6; uint k = gl_GlobalInvocationID.x;\n"
  "for (uint i = 0u; i < n; i++) { x = x * 0.999 + 0.001; k = (k << 1u) + i; } if (x == 7.0 || k == 0x12345678u) b[0] = k; }\n";
/* Counts how often each of 256 numbers comes, in steps of 1024: in the list itself, or in the memory of the group first */
static const char cygc_adds[] =
  "layout(local_size_x = 64) in;\nlayout(std430, binding = 0) buffer A { uint a[]; };\nlayout(location = 0) uniform uint n;\nshared uint near_[256];\n"
  "void main() { uint t = gl_LocalInvocationIndex; if (n != 0u) { for (uint k = t; k < 256u; k += 64u) near_[k] = 0u; memoryBarrierShared(); barrier(); }\n"
  "for (uint c = 0u; c < 16u; c++) { uint k = ((gl_WorkGroupID.x * 16u + c) * 64u + t) * 2654435761u >> 24; if (n != 0u) atomicAdd(near_[k], 1u); else atomicAdd(a[k], 1u); }\n"
  "if (n != 0u) { memoryBarrierShared(); barrier(); for (uint k = t; k < 256u; k += 64u) if (near_[k] != 0u) atomicAdd(a[k], near_[k]); } }\n";
enum { CYGC_BYTES = 8 << 20, CYGC_ITEMS = 1 << 19, CYGC_ROUNDS = 64 };

static CY_COLD u32 cygc_program(const char* text, i32 group) {
  char all[1400];
  const i32 n = snprintf(all, sizeof all, "#version 450\n#define GROUP %d\n%s", group, text);
  const i64 c = cygl_here();
  i64 sh = cygl_shader(c, 0x91B9, CY_SL(all, (u64)n));
  CyListStr none = { { CY_T_LIST_STR, 0 }, 0, 0, 0 };
  if (!sh) return 0;
  const i64 p = cygl_link(c, &sh, 1, &none, false, &none);
  cygl_shader_delete(c, sh);
  return (u32)p;
}
/* The shortest of some runs, in seconds; 0: impossible */
static CY_COLD f64 cygc_time(u32 program, u32 buffer, u32 n, i64 items, i32 group) {
  f64 best = 0;
  u32 q[2] = { 0 };
  gl.CreateQueries(0x8E28, 2, q);
  cygl_bind_program(cygl_last, program);
  cygl_bind_store(cygl_last, 0, buffer, 0, CYGC_BYTES + 64);
  gl.ProgramUniform1uiv(program, 0, 1, &n);
  for (i32 i = 0; i < 4; i++) {
    u64 a = 0, b = 0;
    gl.QueryCounter(q[0], 0x8E28);
    gl.DispatchCompute((u32)(items / group), 1, 1);
    gl.MemoryBarrier(0x2000);
    gl.QueryCounter(q[1], 0x8E28);
    gl.Finish(); /* some drivers write both times when the work is handed over: then they are too close together and the clock of the processor is taken */
    gl.GetQueryObjectui64v(q[0], 0x8866, &a);
    gl.GetQueryObjectui64v(q[1], 0x8866, &b);
    const f64 t = b > a ? (f64)(b - a) * 1e-9 : 0;
    if (t > 0 && (best == 0 || t < best)) best = t;
    if (i == 1 && t > 0.05) break; /* long enough to be sure */
  }
  gl.DeleteQueries(2, q);
  return best;
}
/* The same work as cygc_counts, on the processor */
typedef struct { u32 sum[256]; } CygcSums;
static void cygc_host_part(void* ctx, i64 lo, i64 hi, i64 chunk) {
  u32 sum = 0;
  for (i64 j = lo; j < hi; j += 16) {
    f32 x[16];
    u32 k[16];
    for (i32 l = 0; l < 16; l++) { x[l] = (f32)(j + l) * 1e-6f; k[l] = (u32)(j + l); }
    for (u32 i = 0; i < CYGC_ROUNDS; i++) for (i32 l = 0; l < 16; l++) { x[l] = x[l] * 0.999f + 0.001f; k[l] = (k[l] << 1) + i; }
    for (i32 l = 0; l < 16; l++) sum += k[l] + (u32)(x[l] * 100.0f);
  }
  ((CygcSums*)ctx)->sum[chunk & 255] = sum;
}
/* Operations per second of the processor, with all cores */
static CY_COLD f64 cygc_host_rate(void) {
  CygcSums sums = { { 0 } };
  i64 t = 0;
  for (i32 i = 0; i < 3; i++) {
    const i64 t0 = cygc_now();
    CYGC_ALL(CYGC_ITEMS, cygc_host_part, &sums);
    const i64 d = cygc_now() - t0;
    if (!t || d < t) t = d;
  }
  static volatile u32 seen;
  for (i32 i = 0; i < 256; i++) seen += sums.sum[i];
  return t > 0 ? (f64)CYGC_ITEMS * CYGC_ROUNDS * 4.0 / ((f64)t * 1e-9) : 0;
}
static CY_COLD void cygc_measure(void) {
  u8* map = NULL;
  u32 mine = 0, shared = 0;
  const f64 work = (f64)CYGC_ITEMS * CYGC_ROUNDS * 4.0, bytes = (f64)CYGC_ITEMS * 16.0;
  const u32 reads = cygc_program(cygc_reads, 64), counts = cygc_program(cygc_counts, 64);
  if (!reads || !counts) return;
  gl.CreateBuffers(1, &mine);
  gl.NamedBufferStorage(mine, CYGC_BYTES + 64, NULL, 0x0100);
  gl.ClearNamedBufferData(mine, 0x8236, 0x8D94, 0x1405, NULL);
  if (cygc.map) shared = cyg_buffer(CYGC_BYTES + 64, &map);
  if (map) memset(map, 1, CYGC_BYTES + 64);
  const f64 own_s = cygc_time(reads, mine, CYGC_BYTES / 4, CYGC_ITEMS, 64), host_s = map ? cygc_time(reads, shared, CYGC_BYTES / 4, CYGC_ITEMS, 64) : 0, count_s = cygc_time(counts, mine, CYGC_ROUNDS, CYGC_ITEMS, 64);
  cygc.reads_own = own_s > 0 ? bytes / own_s : 0;
  cygc.reads_host = host_s > 0 ? bytes / host_s : 0;
  cygc.rate = count_s > 0 ? work / count_s : 0;
  /* larger groups, only where they win clearly */
  cygc.group = 64;
  f64 best = own_s;
  for (i32 g = 128; g <= 256 && g <= cygc.threads && own_s > 0; g *= 2) {
    const u32 p = cygc_program(cygc_reads, g);
    if (!p) break;
    const f64 t = cygc_time(p, mine, CYGC_BYTES / 4, CYGC_ITEMS, g);
    if (t > 0 && t < best * 0.8) { best = t; cygc.group = g; }
    gl.DeleteProgram(p);
  }
  /* adding to a short list: collect first, only where that wins clearly */
  const u32 adds = cygc.shared >= 4096 ? cygc_program(cygc_adds, 64) : 0;
  if (adds) {
    const f64 there = cygc_time(adds, mine, 0, CYGC_ITEMS, 1024), near_s = cygc_time(adds, mine, 1, CYGC_ITEMS, 1024);
    cygc.collect = near_s > 0 && near_s < there * 0.8;
    gl.DeleteProgram(adds);
  }
  /* waiting: twenty starts with hardly any work, both ways */
  f64 way[2] = { 0, 0 };
  cygl_bind_program(cygl_last, counts);
  for (i32 k = 0; k < 2; k++) {
    f64 all[20];
    for (i32 i = 0; i < 20; i++) {
      const i64 t0 = cygc_now();
      gl.DispatchCompute(1, 1, 1);
      gl.MemoryBarrier(0x2000);
      void* s = gl.FenceSync(0x9117, 0);
      cygc_wait_for(s, k == 1);
      gl.DeleteSync(s);
      f64 t = (f64)(cygc_now() - t0) * 1e-9;
      i32 j = i;
      while (j > 0 && all[j - 1] > t) { all[j] = all[j - 1]; j--; }
      all[j] = t;
    }
    way[k] = all[10];
  }
  cygc.poll = way[1] < way[0] * 0.6; /* only for a clear gain, because it costs a core while it lasts */
  cygc.wait = way[cygc.poll];
  cygc.host = cygc_host_rate();
  cygc.measured = cygc.reads_own > 0 && cygc.rate > 0 && cygc.host > 0;
  cygl_bind_program(cygl_last, 0);
  gl.DeleteProgram(reads);
  gl.DeleteProgram(counts);
  cyg_drop(&mine);
  cyg_drop(&shared);
  while (gl.GetError()) {}
}
/* From the cache, or measured now */
static CY_COLD void cygc_learn(void) {
  char file[800], text[400];
  snprintf(text, sizeof text, "measured 2, %lld threads, %d%d", (long long)CYGC_THREADS, cygc.map, cyold.version);
  const bool cache = !cy_getenv("CYPRA_GPU_NO_CACHE") && cyg_cache_file(file, sizeof file, text, "card");
  FILE* f = cache ? fopen(file, "rb") : NULL;
  if (f) {
    const size_t n = fread(text, 1, sizeof text - 1, f);
    text[n] = 0;
    fclose(f);
    int poll = 0, group = 0, collect = 0;
    if (sscanf(text, "near %lf far %lf rate %lf host %lf wait %lf poll %d group %d collect %d", &cygc.reads_host, &cygc.reads_own, &cygc.rate, &cygc.host, &cygc.wait, &poll, &group, &collect) == 8
        && cygc.reads_own > 0 && cygc.rate > 0 && cygc.host > 0 && cygc.wait > 0 && (group == 64 || group == 128 || group == 256) && group <= cygc.threads) {
      cygc.poll = poll != 0;
      cygc.collect = collect != 0;
      cygc.group = group;
      cygc.measured = true;
    }
  }
  if (!cygc.measured) {
    cygc_measure();
    if (cygc.measured && cache) {
      const int n = snprintf(text, sizeof text, "near %.6g far %.6g rate %.6g host %.6g wait %.6g poll %d group %d collect %d\n%s\n", cygc.reads_host, cygc.reads_own, cygc.rate, cygc.host, cygc.wait, cygc.poll, cygc.group, cygc.collect, gl.GetString(0x1F01));
      cyg_cache_write(file, NULL, 0, text, (size_t)(n < (int)sizeof text ? n : (int)sizeof text - 1));
    }
  }
  if (!cygc.group) cygc.group = 64;
  if (!(cygc.wait > 0)) cygc.wait = 2e-4;
  const char* e = cygc_limit("group");
  if (e && (atoi(e) == 64 || atoi(e) == 128 || atoi(e) == 256) && atoi(e) <= cygc.threads) cygc.group = atoi(e);
  if (cygc_limit("collect")) cygc.collect = true;
  if (cygc_limit("direct") || cygc.shared < 16384) cygc.collect = false; /* (four lists of 1024 numbers) */
  if (cygc_limit("poll")) cygc.poll = true;
  if (cygc_limit("sleep")) cygc.poll = false;
}
#endif
