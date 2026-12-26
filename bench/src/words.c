#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { char k[16]; int len; unsigned long long h; long long n; } E;
static E *t; static size_t cap = 1024, cnt;
static E *slot(const char *k, int len, unsigned long long h) { size_t i = h & (cap - 1); while (t[i].n && (t[i].h != h || t[i].len != len || memcmp(t[i].k, k, len))) i = (i + 1) & (cap - 1); return &t[i]; }
static void add(const char *k, int len) { unsigned long long h = 1469598103934665603ULL; for (int i = 0; i < len; i++) h = (h ^ (unsigned char)k[i]) * 1099511628211ULL; h ^= h >> 32; E *e = slot(k, len, h); if (!e->n) { memcpy(e->k, k, len + 1); e->len = len; e->h = h; cnt++; } e->n++;
  if (cnt * 10 > cap * 6) { E *o = t; size_t oc = cap; cap *= 2; t = calloc(cap, sizeof *t); for (size_t i = 0; i < oc; i++) if (o[i].n) *slot(o[i].k, o[i].len, o[i].h) = o[i]; free(o); } }
static int cmp(const void *a, const void *b) { const E *x = a, *y = b; if (x->n != y->n) return x->n > y->n ? -1 : 1; return strcmp(x->k, y->k); }
int main(void) { t = calloc(cap, sizeof *t); long long s = 42; char b[32]; for (int i = 0; i < 5000000; i++) { s = (s * 1103515245 + 12345) % 2147483648LL; int n = sprintf(b, "w%lld", s % 50000); add(b, n); }
  E *v = malloc(cnt * sizeof *v); size_t m = 0; for (size_t i = 0; i < cap; i++) if (t[i].n) v[m++] = t[i]; qsort(v, m, sizeof *v, cmp); printf("%zu [('%s', %lld), ('%s', %lld), ('%s', %lld)]\n", cnt, v[0].k, v[0].n, v[1].k, v[1].n, v[2].k, v[2].n); }
