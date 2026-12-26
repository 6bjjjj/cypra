/* Letters from the fonts of the system, for pygame.font. A line of text becomes numbered glyphs with places (cyf_shape), and a glyph becomes a small
   picture of its coverage (cyf_glyph). Joined Arabic letters, right-to-left text mixed with Latin and digits, and marks above letters are done by Uniscribe.
   Characters that a font does not have are taken from others.

   Only Windows so far; elsewhere cyf_there() is false and pygame.font uses its own pixel font. */
#ifndef CY_FONTS_H
#define CY_FONTS_H
#include "cypra.h"
#include "handle.h"
#include <stdlib.h>
#define CYF_FN static __attribute__((unused))
#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#undef MemoryBarrier
#include <usp10.h>

enum { CYF_FACES = 6 };
typedef struct CyfFont {
  CyHandle h;
  HFONT face[CYF_FACES];         /* the one that was asked for, then those that help out */
  SCRIPT_CACHE cache[CYF_FACES];
  i32 size;
  bool bold, italic;
  TEXTMETRICW m;
} CyfFont;
typedef struct CyfPlace { i32 face, glyph, x, y; } CyfPlace; /* x, y: the point on the base line from which it is drawn */
CY_ONE struct {
  HDC dc;
  CyfPlace* v; i64 n, cap;       /* the line that was shaped last */
  i32 width;
} cyf;

static HDC cyf_dc(void) { if (!cyf.dc) cyf.dc = CreateCompatibleDC(NULL); return cyf.dc; }
static WCHAR* cyf_wide(CyS s, int* n) {
  *n = MultiByteToWideChar(CP_UTF8, 0, CY_S_DATA(s), (int)cy_s_size(s), NULL, 0);
  WCHAR* w = malloc(((size_t)*n + 1) * sizeof *w);
  if (!w) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  MultiByteToWideChar(CP_UTF8, 0, CY_S_DATA(s), (int)cy_s_size(s), w, *n);
  w[*n] = 0;
  return w;
}
static CyS cyf_narrow(const WCHAR* w) {
  char s[512];
  s[0] = 0;
  WideCharToMultiByte(CP_UTF8, 0, w, -1, s, sizeof s, NULL, NULL);
  s[sizeof s - 1] = 0;
  return cy_str_z(s);
}
static void cyf_free(void* cell) {
  CyfFont* f = cell;
  for (i32 i = 0; i < CYF_FACES; i++) { ScriptFreeCache(&f->cache[i]); if (f->face[i]) DeleteObject(f->face[i]); f->face[i] = NULL; }
}
static HFONT cyf_face(CyfFont* f, i32 i) {
  static const WCHAR* const helpers[] = { NULL, L"Segoe UI", L"Segoe UI Symbol", L"Yu Gothic UI", L"Microsoft YaHei UI", L"Microsoft Sans Serif" };
  if (!f->face[i]) f->face[i] = CreateFontW(-f->size, 0, 0, 0, f->bold ? 700 : 400, f->italic, 0, 0, DEFAULT_CHARSET, OUT_TT_PRECIS, 0, ANTIALIASED_QUALITY, 0, helpers[i]);
  return f->face[i];
}
CYF_FN bool cyf_there(void) { return true; }
/* size: pixels of the em square */
CYF_FN void* cyf_open(CyS name, i64 size, bool bold, bool italic) {
  int n;
  WCHAR* w = cyf_wide(name, &n);
  CyfFont* f = cy_handle(sizeof *f, cyf_free);
  f->size = (i32)size;
  f->bold = bold;
  f->italic = italic;
  if (n > 31) w[31] = 0;
  f->face[0] = CreateFontW(-f->size, 0, 0, 0, bold ? 700 : 400, italic, 0, 0, DEFAULT_CHARSET, OUT_TT_PRECIS, 0, ANTIALIASED_QUALITY, 0, w);
  free(w);
  SelectObject(cyf_dc(), f->face[0]);
  GetTextMetricsW(cyf.dc, &f->m);
  return f;
}
/* 0 ascent, 1 descent, 2 distance of lines, 3 width of a digit */
CYF_FN i64 cyf_metric(const void* cell, i64 what) {
  const TEXTMETRICW* m = &((const CyfFont*)cell)->m;
  return what == 0 ? m->tmAscent : what == 1 ? m->tmDescent : what == 2 ? m->tmHeight + m->tmExternalLeading : m->tmAveCharWidth;
}
/* The name that the system uses in the place of this one */
CYF_FN CyR cyf_real_name(const void* cell) { WCHAR w[64] = { 0 }; SelectObject(cyf_dc(), ((const CyfFont*)cell)->face[0]); GetTextFaceW(cyf.dc, 64, w); return cy_r(cyf_narrow(w)); }
/* Makes the fonts of a file known to this program only. */
CYF_FN i64 cyf_add_file(CyS path) { int n; WCHAR* w = cyf_wide(path, &n); const int r = AddFontResourceExW(w, FR_PRIVATE, 0); free(w); return r; }
static int CALLBACK cyf_name(const LOGFONTW* f, const TEXTMETRICW* m, DWORD type, LPARAM l) {
  (void)m;
  if (type != TRUETYPE_FONTTYPE || f->lfFaceName[0] == L'@') return 1;
  CyS** at = (CyS**)l;
  if (at[0] < at[1]) *at[0]++ = cyf_narrow(f->lfFaceName);
  return 1;
}
/* The names of all fonts into a list with room for them (texts, which the caller has filled with "") ; gives their number */
CYF_FN i64 cyf_names(CyListStr* out) {
  LOGFONTW f = { .lfCharSet = DEFAULT_CHARSET };
  CyS* at[2] = { out->data, out->data + CY_LEN(out) };
  EnumFontFamiliesExW(cyf_dc(), &f, cyf_name, (LPARAM)at, 0);
  return at[0] - out->data;
}

static void cyf_put(i32 face, i32 glyph, i32 x, i32 y) {
  if (cyf.n == cyf.cap) {
    const i64 cap = cyf.cap ? cyf.cap * 2 : 256;
    CyfPlace* v = realloc(cyf.v, (size_t)cap * sizeof *v);
    if (!v) return;
    cyf.v = v;
    cyf.cap = cap;
  }
  cyf.v[cyf.n++] = (CyfPlace){ face, glyph, x, y };
}
/* Lays out one line. rtl: 0 from the left, 1 from the right, -1 as its first letter says. Gives the number of glyphs, from left to right */
CYF_FN i64 cyf_shape(void* cell, CyS text, i64 rtl) {
  CyfFont* f = cell;
  int len;
  cyf.n = 0;
  cyf.width = 0;
  if (!cy_s_truth(text)) return 0;
  WCHAR* w = cyf_wide(text, &len);
  if (rtl < 0) {
    rtl = 0;
    for (int i = 0; i < len; i++) {
      WORD t = 0;
      GetStringTypeW(CT_CTYPE2, w + i, 1, &t);
      if (t == C2_LEFTTORIGHT) break;
      if (t == C2_RIGHTTOLEFT) { rtl = 1; break; }
    }
  }
  const int most = len + 1, room = len * 3 / 2 + 16;
  SCRIPT_ITEM* items = malloc((size_t)(most + 1) * sizeof *items);
  BYTE* levels = malloc((size_t)most);
  int *order = malloc((size_t)most * sizeof *order), *step = malloc((size_t)room * sizeof *step), n = 0;
  WORD *glyphs = malloc((size_t)room * sizeof *glyphs), *clusters = malloc((size_t)(len + 1) * sizeof *clusters);
  SCRIPT_VISATTR* attr = malloc((size_t)room * sizeof *attr);
  GOFFSET* off = malloc((size_t)room * sizeof *off);
  SCRIPT_CONTROL control = { 0 };
  SCRIPT_STATE state = { .uBidiLevel = (WORD)rtl };
  i32 x = 0;
  HDC dc = cyf_dc();
  if (items && levels && order && step && glyphs && clusters && attr && off && ScriptItemize(w, len, most, &control, &state, items, &n) == S_OK) {
    for (int i = 0; i < n; i++) levels[i] = items[i].a.s.uBidiLevel;
    ScriptLayout(n, levels, order, NULL);
    for (int k = 0; k < n; k++) {
      const int i = order[k], from = items[i].iCharPos, count = items[i + 1].iCharPos - from;
      int best = -1, got = 0;
      for (int face = 0; face < CYF_FACES && best < 0; face++) {
        SelectObject(dc, cyf_face(f, face));
        SCRIPT_ANALYSIS a = items[i].a;
        HRESULT r = ScriptShape(dc, &f->cache[face], w + from, count, room, &a, glyphs, clusters, attr, &got);
        SCRIPT_FONTPROPERTIES p = { .cBytes = sizeof p };
        ScriptGetFontProperties(dc, &f->cache[face], &p);
        bool all = r == S_OK;
        for (int g = 0; all && g < got; g++) if (glyphs[g] == p.wgDefault && !attr[g].fZeroWidth) all = false;
        if (all) best = face;
      }
      if (best < 0) { /* nobody has them: boxes */
        best = 0;
        SelectObject(dc, f->face[0]);
        items[i].a.eScript = SCRIPT_UNDEFINED;
        if (ScriptShape(dc, &f->cache[0], w + from, count, room, &items[i].a, glyphs, clusters, attr, &got) != S_OK) continue;
      }
      ABC abc;
      if (ScriptPlace(dc, &f->cache[best], glyphs, got, attr, &items[i].a, step, off, &abc) != S_OK) continue;
      for (int g = 0; g < got; g++) {
        if (!attr[g].fZeroWidth || step[g] || off[g].du || off[g].dv) cyf_put(best, glyphs[g], x + off[g].du, -off[g].dv);
        else cyf_put(best, glyphs[g], x, 0);
        x += step[g];
      }
    }
  }
  cyf.width = x;
  free(items); free(levels); free(order); free(step); free(glyphs); free(clusters); free(attr); free(off); free(w);
  return cyf.n;
}
CYF_FN i64 cyf_width(void) { return cyf.width; }
/* what: 0 number of the font that has it, 1 number of the glyph, 2 x, 3 y */
CYF_FN i64 cyf_place(i64 i, i64 what) {
  if (i < 0 || i >= cyf.n) return 0;
  const CyfPlace* p = &cyf.v[i];
  return what == 0 ? p->face : what == 1 ? p->glyph : what == 2 ? p->x : p->y;
}
/* The size of the picture of a glyph: width << 48 | height << 32 | (left + 32768) << 16 | (top + 32768); left and top from the point on the base line, top upwards.
   smooth: in shades, otherwise only 0 and 255 */
CY_ONE struct { GLYPHMETRICS m; DWORD bytes; BYTE* v; DWORD cap; bool smooth; } cyf_last;
CYF_FN i64 cyf_glyph(void* cell, i64 face, i64 glyph, bool smooth) {
  static const MAT2 one = { { 0, 1 }, { 0, 0 }, { 0, 0 }, { 0, 1 } };
  CyfFont* f = cell;
  const UINT how = (smooth ? GGO_GRAY8_BITMAP : GGO_BITMAP) | GGO_GLYPH_INDEX;
  HDC dc = cyf_dc();
  if (face < 0 || face >= CYF_FACES) return 0;
  SelectObject(dc, cyf_face(f, (i32)face));
  memset(&cyf_last.m, 0, sizeof cyf_last.m);
  cyf_last.bytes = GetGlyphOutlineW(dc, (UINT)glyph, how, &cyf_last.m, 0, NULL, &one);
  cyf_last.smooth = smooth;
  if (cyf_last.bytes == GDI_ERROR || !cyf_last.bytes) { cyf_last.bytes = 0; return (i64)32768 << 16 | 32768; } /* a space */
  if (cyf_last.bytes > cyf_last.cap) { free(cyf_last.v); cyf_last.v = malloc(cyf_last.bytes); cyf_last.cap = cyf_last.v ? cyf_last.bytes : 0; }
  if (!cyf_last.v) return 0;
  GetGlyphOutlineW(dc, (UINT)glyph, how, &cyf_last.m, cyf_last.bytes, cyf_last.v, &one);
  const GLYPHMETRICS* m = &cyf_last.m;
  return (i64)m->gmBlackBoxX << 48 | (i64)m->gmBlackBoxY << 32 | (i64)(m->gmptGlyphOrigin.x + 32768) << 16 | (i64)(m->gmptGlyphOrigin.y + 32768);
}
/* Its picture, one byte per pixel; the list has width * height elements */
CYF_FN void cyf_coverage(void* out, i64 n) {
  const i64 w = cyf_last.m.gmBlackBoxX, h = cyf_last.m.gmBlackBoxY;
  if (!cyf_last.bytes || n != w * h) return;
  const i64 pitch = cyf_last.smooth ? (w + 3) & ~(i64)3 : ((w + 31) & ~(i64)31) / 8;
  if (pitch * h > cyf_last.bytes) return;
  for (i64 y = 0; y < h; y++) for (i64 x = 0; x < w; x++) {
    const BYTE* row = cyf_last.v + y * pitch;
    ((u8*)out)[y * w + x] = cyf_last.smooth ? (u8)(row[x] * 255 / 64) : row[x >> 3] >> (7 - (x & 7)) & 1 ? 255 : 0;
  }
}
#else
CYF_FN bool cyf_there(void) { return false; }
CYF_FN void* cyf_open(CyS name, i64 size, bool bold, bool italic) { cy_raise(CY_E_OS, NULL, "the fonts of the system can only be used on Windows so far"); }
CYF_FN i64 cyf_metric(const void* cell, i64 what) { return 0; }
CYF_FN CyR cyf_real_name(const void* cell) { return cy_r(CY_S_EMPTY); }
CYF_FN i64 cyf_add_file(CyS path) { return 0; }
CYF_FN i64 cyf_names(CyListStr* out) { return 0; }
CYF_FN i64 cyf_shape(void* cell, CyS text, i64 rtl) { return 0; }
CYF_FN i64 cyf_width(void) { return 0; }
CYF_FN i64 cyf_place(i64 i, i64 what) { return 0; }
CYF_FN i64 cyf_glyph(void* cell, i64 face, i64 glyph, bool smooth) { return 0; }
CYF_FN void cyf_coverage(void* out, i64 n) {}
#endif
#endif
