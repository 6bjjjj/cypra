/* Drivers that know less than OpenGL 4.5: whatever is missing in the table `gl` is replaced here by older functions, down to OpenGL 3.3. The modules above do not see
   a difference. What has no replacement (compute shaders, images that shaders write) raises an error with the version that is needed. A part of glcore.h.

   Since 4.5 objects are changed by their number, before that they had to be bound first. So most functions here bind something and leave a state behind that the
   rest of glcore.h knows of: textures on the unit that is set aside, buffers on the places for copying, programs and vertex arrays noted in the context, framebuffers
   put back. CYPRA_GL_MOST=330 (or 430 ...) in the environment makes newer drivers play the part of an older one without any extension, for tests. */
#ifndef CY_GLOLD_H
#define CY_GLOLD_H

/* Functions of older versions that only the replacements use */
#define CYOLD_FUNCTIONS(F) \
  F(GenBuffers, void, (i32, u32*)) F(BufferData, void, (u32, i64, const void*, u32)) F(BufferSubData, void, (u32, i64, i64, const void*)) F(GetBufferSubData, void, (u32, i64, i64, void*)) \
  F(BufferStorage, void, (u32, i64, const void*, u32)) F(MapBufferRange, void*, (u32, i64, i64, u32)) F(FlushMappedBufferRange, void, (u32, i64, i64)) F(UnmapBuffer, u8, (u32)) \
  F(CopyBufferSubData, void, (u32, u32, i64, i64, i64)) F(ClearBufferSubData, void, (u32, u32, i64, i64, u32, u32, const void*)) F(GetBufferParameteri64v, void, (u32, u32, i64*)) \
  F(GenVertexArrays, void, (i32, u32*)) F(VertexAttribPointer, void, (u32, i32, u32, u8, i32, const void*)) F(VertexAttribIPointer, void, (u32, i32, u32, i32, const void*)) \
  F(VertexAttribLPointer, void, (u32, i32, u32, i32, const void*)) F(VertexAttribDivisor, void, (u32, u32)) F(EnableVertexAttribArray, void, (u32)) F(DisableVertexAttribArray, void, (u32)) \
  F(BindVertexBuffer, void, (u32, u32, i64, i32)) F(VertexBindingDivisor, void, (u32, u32)) F(VertexAttribFormat, void, (u32, i32, u32, u8, u32)) F(VertexAttribIFormat, void, (u32, i32, u32, u32)) \
  F(VertexAttribLFormat, void, (u32, i32, u32, u32)) F(VertexAttribBinding, void, (u32, u32)) \
  F(DrawArraysInstanced, void, (u32, i32, i32, i32)) F(DrawElementsInstancedBaseVertex, void, (u32, i32, u32, const void*, i32, i32)) F(DrawArraysIndirect, void, (u32, const void*)) \
  F(DrawElementsIndirect, void, (u32, u32, const void*)) \
  F(GetAttribLocation, i32, (u32, const char*)) F(GetUniformLocation, i32, (u32, const char*)) F(GetActiveAttrib, void, (u32, u32, i32, i32*, i32*, u32*, char*)) \
  F(GetActiveUniform, void, (u32, u32, i32, i32*, i32*, u32*, char*)) F(GetActiveUniformBlockiv, void, (u32, u32, u32, i32*)) F(GetActiveUniformBlockName, void, (u32, u32, i32, i32*, char*)) \
  F(GetUniformBlockIndex, u32, (u32, const char*)) \
  F(Uniform1fv, void, (i32, i32, const f32*)) F(Uniform2fv, void, (i32, i32, const f32*)) F(Uniform3fv, void, (i32, i32, const f32*)) F(Uniform4fv, void, (i32, i32, const f32*)) \
  F(Uniform1iv, void, (i32, i32, const i32*)) F(Uniform2iv, void, (i32, i32, const i32*)) F(Uniform3iv, void, (i32, i32, const i32*)) F(Uniform4iv, void, (i32, i32, const i32*)) \
  F(Uniform1uiv, void, (i32, i32, const u32*)) F(Uniform2uiv, void, (i32, i32, const u32*)) F(Uniform3uiv, void, (i32, i32, const u32*)) F(Uniform4uiv, void, (i32, i32, const u32*)) \
  F(Uniform1dv, void, (i32, i32, const f64*)) F(Uniform2dv, void, (i32, i32, const f64*)) F(Uniform3dv, void, (i32, i32, const f64*)) F(Uniform4dv, void, (i32, i32, const f64*)) \
  F(UniformMatrix2fv, void, (i32, i32, u8, const f32*)) F(UniformMatrix3fv, void, (i32, i32, u8, const f32*)) F(UniformMatrix4fv, void, (i32, i32, u8, const f32*)) \
  F(UniformMatrix2x3fv, void, (i32, i32, u8, const f32*)) F(UniformMatrix3x2fv, void, (i32, i32, u8, const f32*)) F(UniformMatrix2x4fv, void, (i32, i32, u8, const f32*)) \
  F(UniformMatrix4x2fv, void, (i32, i32, u8, const f32*)) F(UniformMatrix3x4fv, void, (i32, i32, u8, const f32*)) F(UniformMatrix4x3fv, void, (i32, i32, u8, const f32*)) \
  F(GenTextures, void, (i32, u32*)) F(TexImage2DMultisample, void, (u32, i32, u32, i32, i32, u8)) F(TexImage3DMultisample, void, (u32, i32, u32, i32, i32, i32, u8)) \
  F(TexStorage2D, void, (u32, i32, u32, i32, i32)) F(TexStorage3D, void, (u32, i32, u32, i32, i32, i32)) \
  F(TexSubImage2D, void, (u32, i32, i32, i32, i32, i32, u32, u32, const void*)) F(TexSubImage3D, void, (u32, i32, i32, i32, i32, i32, i32, i32, u32, u32, const void*)) \
  F(CompressedTexSubImage2D, void, (u32, i32, i32, i32, i32, i32, u32, i32, const void*)) F(CompressedTexSubImage3D, void, (u32, i32, i32, i32, i32, i32, i32, i32, u32, i32, const void*)) \
  F(GetTexImage, void, (u32, i32, u32, u32, void*)) F(GenerateMipmap, void, (u32)) F(TexParameteri, void, (u32, u32, i32)) F(TexParameterf, void, (u32, u32, f32)) \
  F(TexParameterfv, void, (u32, u32, const f32*)) F(TexParameteriv, void, (u32, u32, const i32*)) F(GetTexLevelParameteriv, void, (u32, i32, u32, i32*)) F(GetTexParameteriv, void, (u32, u32, i32*)) \
  F(CopyTexSubImage2D, void, (u32, i32, i32, i32, i32, i32, i32, i32)) F(CopyTexSubImage3D, void, (u32, i32, i32, i32, i32, i32, i32, i32, i32)) \
  F(GenSamplers, void, (i32, u32*)) F(GenRenderbuffers, void, (i32, u32*)) F(BindRenderbuffer, void, (u32, u32)) F(RenderbufferStorageMultisample, void, (u32, i32, u32, i32, i32)) \
  F(GenFramebuffers, void, (i32, u32*)) F(FramebufferTexture, void, (u32, u32, u32, i32)) F(FramebufferTextureLayer, void, (u32, u32, u32, i32, i32)) \
  F(FramebufferTexture2D, void, (u32, u32, u32, u32, i32)) F(FramebufferRenderbuffer, void, (u32, u32, u32, u32)) F(CheckFramebufferStatus, u32, (u32)) F(DrawBuffers, void, (i32, const u32*)) \
  F(ReadBuffer, void, (u32)) F(FramebufferParameteri, void, (u32, u32, i32)) F(GetFramebufferParameteriv, void, (u32, u32, i32*)) \
  F(BlitFramebuffer, void, (i32, i32, i32, i32, i32, i32, i32, i32, u32, u32)) F(GenQueries, void, (i32, u32*))

#define CYGL_MEMBER(name, result, params) result (CYGL_API* name) params;
CY_ONE struct { CYOLD_FUNCTIONS(CYGL_MEMBER) } cyold_functions;
#define go cyold_functions
#undef CYGL_MEMBER

/* What the driver has, asked once */
CY_ONE struct { i32 version; bool dsa, binding, base_instance, storage, indirect; } cyold;

static CY_COLD bool cygl_extension(const char* name) {
  i32 n = 0;
  gl.GetIntegerv(0x821D, &n);
  for (i32 i = 0; i < n; i++) { const char* x = gl.GetStringi(0x1F03, (u32)i); if (x && !strcmp(x + 3, name)) return true; }
  return false;
}
static CY_COLD i32 cyold_most(void) { const char* e = cy_getenv("CYPRA_GL_MOST"); return e && *e ? atoi(e) : 0; }
/* Is this part there: since a version, or as an extension? */
static CY_COLD bool cygl_offers(i32 version, const char* extension) {
  if (cyold.version >= version) return true;
  return extension && !cyold_most() && cygl_extension(extension);
}
static CY_COLD CY_NORET void cyold_lack(const char* what, const char* version) {
  const char* v = gl.GetString(0x1F02);
  cy_raise(CY_E_RUNTIME, NULL, "%s need%s OpenGL %s, this driver offers %s", what, what[strlen(what) - 1] == 's' ? "" : "s", version, v ? v : "less");
}

/* ------------------------------------------------------------------ notes about objects: number -> something */

typedef struct { u64* key; void** value; u32 n, cap; } CyOldNotes;
static void** cyold_note(CyOldNotes* t, u64 key, bool make) { /* its place, or NULL */
  if (t->n * 2 >= t->cap && make) {
    CyOldNotes b = { NULL, NULL, 0, t->cap ? t->cap * 2 : 64 };
    b.key = calloc(b.cap, sizeof *b.key);
    b.value = calloc(b.cap, sizeof *b.value);
    if (!b.key || !b.value) cy_raise(CY_E_MEMORY, NULL, "out of memory");
    for (u32 i = 0; i < t->cap; i++) if (t->key[i]) *cyold_note(&b, t->key[i], true) = t->value[i];
    free(t->key);
    free(t->value);
    *t = b;
  }
  if (!t->cap) return NULL;
  for (u32 i = (u32)(key * 0x9E3779B97F4A7C15ull >> 40) & (t->cap - 1); ; i = (i + 1) & (t->cap - 1)) {
    if (t->key[i] == key) return &t->value[i];
    if (!t->key[i]) { if (!make) return NULL; t->key[i] = key; t->n++; return &t->value[i]; }
  }
}
CY_ONE CyOldNotes cyold_textures, cyold_arrays;

/* ------------------------------------------------------------------ buffers */

static void CYGL_API cyold_CreateBuffers(i32 n, u32* b) { go.GenBuffers(n, b); for (i32 i = 0; i < n; i++) gl.BindBuffer(0x8F37, b[i]); }
static void CYGL_API cyold_NamedBufferData(u32 b, i64 n, const void* p, u32 use) { gl.BindBuffer(0x8F37, b); go.BufferData(0x8F37, n, p, use); }
static void CYGL_API cyold_NamedBufferStorage(u32 b, i64 n, const void* p, u32 flags) {
  gl.BindBuffer(0x8F37, b);
  if (cyold.storage) go.BufferStorage(0x8F37, n, p, flags); else go.BufferData(0x8F37, n, p, flags & 0x02 ? 0x88E0 : 0x88E4);
}
static void CYGL_API cyold_NamedBufferSubData(u32 b, i64 at, i64 n, const void* p) { gl.BindBuffer(0x8F37, b); go.BufferSubData(0x8F37, at, n, p); }
static void CYGL_API cyold_GetNamedBufferSubData(u32 b, i64 at, i64 n, void* p) { gl.BindBuffer(0x8F36, b); go.GetBufferSubData(0x8F36, at, n, p); }
static void CYGL_API cyold_CopyNamedBufferSubData(u32 from, u32 to, i64 a, i64 b, i64 n) { gl.BindBuffer(0x8F36, from); gl.BindBuffer(0x8F37, to); go.CopyBufferSubData(0x8F36, 0x8F37, a, b, n); }
static void* CYGL_API cyold_MapNamedBufferRange(u32 b, i64 at, i64 n, u32 how) {
  if (how & 0x40 && !cyold.storage) return NULL; /* the caller has another way */
  gl.BindBuffer(0x8F37, b);
  return go.MapBufferRange(0x8F37, at, n, how);
}
static void CYGL_API cyold_FlushMappedNamedBufferRange(u32 b, i64 at, i64 n) { gl.BindBuffer(0x8F37, b); go.FlushMappedBufferRange(0x8F37, at, n); }
static u8 CYGL_API cyold_UnmapNamedBuffer(u32 b) { gl.BindBuffer(0x8F37, b); return go.UnmapBuffer(0x8F37); }
static void CYGL_API cyold_InvalidateBufferData(u32 b) { (void)b; }
static void CYGL_API cyold_GetNamedBufferParameteri64v(u32 b, u32 what, i64* v) { gl.BindBuffer(0x8F36, b); go.GetBufferParameteri64v(0x8F36, what, v); }
static void CYGL_API cyold_ClearNamedBufferSubData(u32 b, u32 internal, i64 at, i64 n, u32 format, u32 type, const void* p) {
  gl.BindBuffer(0x8F37, b);
  if (go.ClearBufferSubData) { go.ClearBufferSubData(0x8F37, internal, at, n, format, type, p); return; }
  const i64 size = (format == 0x8D94 ? 1 : format == 0x8228 ? 2 : format == 0x8D98 ? 3 : 4) * (type == 0x1401 ? 1 : type == 0x1403 ? 2 : 4), part = 49152; /* a multiple of all sizes */
  u8* t = calloc((size_t)(n < part ? n + size : part), 1);
  if (!t) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  if (p) for (i64 i = 0; i < n && i < part; i += size) memcpy(t + i, p, (size_t)size);
  for (i64 i = 0; i < n; i += part) go.BufferSubData(0x8F37, at + i, n - i < part ? n - i : part, t);
  free(t);
}
static void CYGL_API cyold_ClearNamedBufferData(u32 b, u32 internal, u32 format, u32 type, const void* p) {
  i64 n = 0;
  cyold_GetNamedBufferParameteri64v(b, 0x8764, &n);
  cyold_ClearNamedBufferSubData(b, internal, 0, n, format, type, p);
}

/* ------------------------------------------------------------------ vertex arrays */

enum { CYOLD_SLOTS = 16 };
typedef struct {
  struct { u32 buffer; i64 at; i32 stride; u32 divisor; } slot[CYOLD_SLOTS];
  struct { bool on; u8 kind, whole; i32 count; u32 type, at, slot; } attribute[CYOLD_SLOTS]; /* kind: 0 float, 2 int, 3 double */
} CyOldArray;
static CyOldArray* cyold_array(u32 v) { /* of the context that is current */
  void** p = cyold_note(&cyold_arrays, (u64)cygl_last->serial << 32 | v, true);
  if (!*p) { *p = calloc(1, sizeof(CyOldArray)); if (!*p) cy_raise(CY_E_MEMORY, NULL, "out of memory"); }
  return *p;
}
static void cyold_bind_array(u32 v) { if (cygl_last->vao != v) { gl.BindVertexArray(v); cygl_last->vao = v; } }
/* The pointer of attribute i, where the instances begin with number `base` */
static void cyold_point(const CyOldArray* a, i32 i, u32 base) {
  const u32 s = a->attribute[i].slot, type = a->attribute[i].type;
  if (!a->attribute[i].on || s >= CYOLD_SLOTS || !a->slot[s].buffer) return;
  const void* p = (const void*)(intptr_t)(a->slot[s].at + a->attribute[i].at + (a->slot[s].divisor ? (i64)base * a->slot[s].stride : 0));
  gl.BindBuffer(0x8892, a->slot[s].buffer);
  if (a->attribute[i].kind == 2) go.VertexAttribIPointer((u32)i, a->attribute[i].count, type, a->slot[s].stride, p);
  else if (a->attribute[i].kind == 3) { if (!go.VertexAttribLPointer) cyold_lack("attributes with 64-bit floats", "4.1"); go.VertexAttribLPointer((u32)i, a->attribute[i].count, type, a->slot[s].stride, p); }
  else go.VertexAttribPointer((u32)i, a->attribute[i].count, type, a->attribute[i].whole, a->slot[s].stride, p);
  go.VertexAttribDivisor((u32)i, a->slot[s].divisor);
}
static void CYGL_API cyold_CreateVertexArrays(i32 n, u32* v) {
  go.GenVertexArrays(n, v);
  for (i32 i = 0; i < n; i++) {
    cyold_bind_array(v[i]);
    void** p = cyold.binding ? NULL : cyold_note(&cyold_arrays, (u64)cygl_last->serial << 32 | v[i], false);
    if (p && *p) memset(*p, 0, sizeof(CyOldArray)); /* the number belonged to one that is gone */
  }
}
static void CYGL_API cyold_VertexArrayVertexBuffer(u32 v, u32 slot, u32 b, i64 at, i32 stride) {
  cyold_bind_array(v);
  if (cyold.binding) { go.BindVertexBuffer(slot, b, at, stride); return; }
  CyOldArray* a = cyold_array(v);
  if (slot >= CYOLD_SLOTS) return;
  a->slot[slot].buffer = b;
  a->slot[slot].at = at;
  a->slot[slot].stride = stride;
  for (i32 i = 0; i < CYOLD_SLOTS; i++) if (a->attribute[i].slot == slot) cyold_point(a, i, 0);
}
static void CYGL_API cyold_VertexArrayBindingDivisor(u32 v, u32 slot, u32 divisor) {
  cyold_bind_array(v);
  if (cyold.binding) { go.VertexBindingDivisor(slot, divisor); return; }
  CyOldArray* a = cyold_array(v);
  if (slot >= CYOLD_SLOTS) return;
  a->slot[slot].divisor = divisor;
  for (i32 i = 0; i < CYOLD_SLOTS; i++) if (a->attribute[i].slot == slot) cyold_point(a, i, 0);
}
static void cyold_format(u32 v, u32 i, u8 kind, i32 count, u32 type, u8 whole, u32 at) {
  CyOldArray* a = cyold_array(v);
  if (i >= CYOLD_SLOTS) return;
  a->attribute[i].kind = kind;
  a->attribute[i].count = count;
  a->attribute[i].type = type;
  a->attribute[i].whole = whole;
  a->attribute[i].at = at;
}
static void CYGL_API cyold_VertexArrayAttribFormat(u32 v, u32 i, i32 n, u32 type, u8 whole, u32 at) { cyold_bind_array(v); if (cyold.binding) go.VertexAttribFormat(i, n, type, whole, at); else cyold_format(v, i, 0, n, type, whole, at); }
static void CYGL_API cyold_VertexArrayAttribIFormat(u32 v, u32 i, i32 n, u32 type, u32 at) { cyold_bind_array(v); if (cyold.binding) go.VertexAttribIFormat(i, n, type, at); else cyold_format(v, i, 2, n, type, 0, at); }
static void CYGL_API cyold_VertexArrayAttribLFormat(u32 v, u32 i, i32 n, u32 type, u32 at) { cyold_bind_array(v); if (cyold.binding) go.VertexAttribLFormat(i, n, type, at); else cyold_format(v, i, 3, n, type, 0, at); }
static void CYGL_API cyold_VertexArrayAttribBinding(u32 v, u32 i, u32 slot) {
  cyold_bind_array(v);
  if (cyold.binding) { go.VertexAttribBinding(i, slot); return; }
  if (i < CYOLD_SLOTS) { CyOldArray* a = cyold_array(v); a->attribute[i].slot = slot; cyold_point(a, (i32)i, 0); }
}
static void CYGL_API cyold_EnableVertexArrayAttrib(u32 v, u32 i) {
  cyold_bind_array(v);
  go.EnableVertexAttribArray(i);
  if (!cyold.binding && i < CYOLD_SLOTS) { CyOldArray* a = cyold_array(v); a->attribute[i].on = true; cyold_point(a, (i32)i, 0); }
}
static void CYGL_API cyold_DisableVertexArrayAttrib(u32 v, u32 i) { cyold_bind_array(v); go.DisableVertexAttribArray(i); if (!cyold.binding && i < CYOLD_SLOTS) cyold_array(v)->attribute[i].on = false; }
static void CYGL_API cyold_VertexArrayElementBuffer(u32 v, u32 b) { cyold_bind_array(v); gl.BindBuffer(0x8893, b); }

/* ------------------------------------------------------------------ drawing */

static void cyold_base(u32 base) { /* the instances of the vertex array that is bound begin with this number */
  const u32 v = cygl_last->vao;
  if (cyold.binding) {
    /* the buffers of the places with a divisor, moved */
    for (u32 s = 0; s < CYOLD_SLOTS; s++) {
      i32 divisor = 0, stride = 0, b = 0;
      i64 at = 0;
      gl.GetIntegeri_v(0x82D6, s, &divisor);
      if (!divisor) continue;
      gl.GetIntegeri_v(0x82D8, s, &stride);
      gl.GetIntegeri_v(0x8F4F, s, &b);
      i32 low = 0;
      gl.GetIntegeri_v(0x82D7, s, &low);
      at = low;
      go.BindVertexBuffer(s, (u32)b, at + (i64)(i32)base * stride, stride);
    }
    return;
  }
  const CyOldArray* a = cyold_array(v);
  for (i32 i = 0; i < CYOLD_SLOTS; i++) if (a->attribute[i].on && a->attribute[i].slot < CYOLD_SLOTS && a->slot[a->attribute[i].slot].divisor) cyold_point(a, i, base);
}
static void CYGL_API cyold_DrawArraysInstancedBaseInstance(u32 mode, i32 first, i32 n, i32 instances, u32 base) {
  if (base) cyold_base(base);
  go.DrawArraysInstanced(mode, first, n, instances);
  if (base) cyold_base(cyold.binding ? (u32)-(i32)base : 0);
}
static void CYGL_API cyold_DrawElementsInstancedBaseVertexBaseInstance(u32 mode, i32 n, u32 type, const void* at, i32 instances, i32 vertex, u32 base) {
  if (base) cyold_base(base);
  go.DrawElementsInstancedBaseVertex(mode, n, type, at, instances, vertex);
  if (base) cyold_base(cyold.binding ? (u32)-(i32)base : 0);
}
/* Many draws whose numbers stand in a buffer: one after the other */
static void cyold_many(u32 mode, u32 type, const void* at, i32 n, i32 stride) {
  const i32 size = type ? 20 : 16;
  if (!stride) stride = size;
  for (i32 i = 0; i < n; i++) {
    const i64 p = (intptr_t)at + (i64)i * stride;
    if (go.DrawArraysIndirect && cyold.base_instance) { if (type) go.DrawElementsIndirect(mode, type, (const void*)(intptr_t)p); else go.DrawArraysIndirect(mode, (const void*)(intptr_t)p); continue; }
    u32 v[5] = { 0 };
    go.GetBufferSubData(cyold.indirect ? 0x8F3F : 0x8F36, p, size, v);
    if (type) gl.DrawElementsInstancedBaseVertexBaseInstance(mode, (i32)v[0], type, (const void*)(intptr_t)((i64)v[2] * (type == 0x1405 ? 4 : type == 0x1403 ? 2 : 1)), (i32)v[1], (i32)v[3], v[4]);
    else gl.DrawArraysInstancedBaseInstance(mode, (i32)v[2], (i32)v[0], (i32)v[1], v[3]);
  }
}
static void CYGL_API cyold_MultiDrawArraysIndirect(u32 mode, const void* at, i32 n, i32 stride) { cyold_many(mode, 0, at, n, stride); }
static void CYGL_API cyold_MultiDrawElementsIndirect(u32 mode, u32 type, const void* at, i32 n, i32 stride) { cyold_many(mode, type, at, n, stride); }
static void CYGL_API cyold_BlendFuncSeparatei(u32 i, u32 a, u32 b, u32 a2, u32 b2) { if (i) cyold_lack("blending of its own for every target", "4.0"); gl.BlendFuncSeparate(a, b, a2, b2); }
static void CYGL_API cyold_BlendEquationSeparatei(u32 i, u32 a, u32 b) { if (i) cyold_lack("blending of its own for every target", "4.0"); gl.BlendEquationSeparate(a, b); }
static void CYGL_API cyold_PatchParameteri(u32 what, i32 v) { (void)what; (void)v; cyold_lack("tessellation shaders", "4.0"); }
static void CYGL_API cyold_ClipControl(u32 origin, u32 depth) { if (origin != 0x8CA1 || depth != 0x935E) cyold_lack("another range of the depth", "4.5 or GL_ARB_clip_control"); }
static void CYGL_API cyold_DispatchCompute(u32 x, u32 y, u32 z) { (void)x; (void)y; (void)z; cyold_lack("compute shaders", "4.3"); }
static void CYGL_API cyold_DispatchComputeIndirect(i64 at) { (void)at; cyold_lack("compute shaders", "4.3"); }
static void CYGL_API cyold_MemoryBarrier(u32 bits) { (void)bits; } /* only shaders that write into memory need it, and there are none */
static void CYGL_API cyold_MemoryBarrierByRegion(u32 bits) { gl.MemoryBarrier(bits); }
static void CYGL_API cyold_BindImageTexture(u32 a, u32 b, i32 c, u8 d, i32 e, u32 f, u32 g) { (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; (void)g; cyold_lack("pictures that shaders write", "4.2"); }

/* notes for tools: nothing happens */
static void CYGL_API cyold_DebugMessageCallback(void* f, const void* p) { (void)f; (void)p; }
static void CYGL_API cyold_DebugMessageControl(u32 a, u32 b, u32 c, i32 d, const u32* e, u8 f) { (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; }
static void CYGL_API cyold_ObjectLabel(u32 a, u32 b, i32 c, const char* d) { (void)a; (void)b; (void)c; (void)d; }
static void CYGL_API cyold_PushDebugGroup(u32 a, u32 b, i32 c, const char* d) { (void)a; (void)b; (void)c; (void)d; }
static void CYGL_API cyold_PopDebugGroup(void) {}

/* ------------------------------------------------------------------ programs */

/* What a program has in its interfaces: uniforms 0x92E1, their blocks 0x92E2, attributes 0x92E3 */
static void CYGL_API cyold_GetProgramInterfaceiv(u32 p, u32 kind, u32 what, i32* v) {
  *v = 0;
  if (what == 0x92F5 && kind >= 0x92E1 && kind <= 0x92E3) gl.GetProgramiv(p, kind == 0x92E1 ? 0x8B86 : kind == 0x92E2 ? 0x8A36 : 0x8B89, v);
}
static void CYGL_API cyold_GetProgramResourceName(u32 p, u32 kind, u32 i, i32 size, i32* n, char* name) {
  i32 count = 0;
  u32 type = 0;
  *n = 0;
  name[0] = 0;
  if (kind == 0x92E1) go.GetActiveUniform(p, i, size, n, &count, &type, name);
  else if (kind == 0x92E2) go.GetActiveUniformBlockName(p, i, size, n, name);
  else if (kind == 0x92E3) go.GetActiveAttrib(p, i, size, n, &count, &type, name);
}
static void CYGL_API cyold_GetProgramResourceiv(u32 p, u32 kind, u32 i, i32 nq, const u32* q, i32 nv, i32* n, i32* v) {
  char name[1024];
  i32 len = 0, count = 0;
  u32 type = 0;
  if (n) *n = 0;
  for (i32 k = 0; k < nq && k < nv; k++) {
    v[k] = -1;
    if (kind == 0x92E2) go.GetActiveUniformBlockiv(p, i, q[k] == 0x9303 ? 0x8A40 : 0x8A3F, &v[k]); /* size, binding */
    else if (kind == 0x92E1 || kind == 0x92E3) {
      if (kind == 0x92E1) go.GetActiveUniform(p, i, sizeof name, &len, &count, &type, name); else go.GetActiveAttrib(p, i, sizeof name, &len, &count, &type, name);
      v[k] = q[k] == 0x92FA ? (i32)type : q[k] == 0x92FB ? count : q[k] == 0x930E ? (kind == 0x92E1 ? go.GetUniformLocation(p, name) : go.GetAttribLocation(p, name)) : -1;
    }
    if (n) *n = k + 1;
  }
}
static u32 CYGL_API cyold_GetProgramResourceIndex(u32 p, u32 kind, const char* name) {
  i32 n = 0;
  if (kind == 0x92E2) return go.GetUniformBlockIndex(p, name);
  cyold_GetProgramInterfaceiv(p, kind, 0x92F5, &n);
  for (i32 i = 0; i < n; i++) { char t[1024]; i32 len; cyold_GetProgramResourceName(p, kind, (u32)i, sizeof t, &len, t); if (!strcmp(t, name)) return (u32)i; }
  return ~0u;
}
static i32 CYGL_API cyold_GetProgramResourceLocation(u32 p, u32 kind, const char* name) { return kind == 0x92E3 ? go.GetAttribLocation(p, name) : go.GetUniformLocation(p, name); }
static void CYGL_API cyold_ShaderStorageBlockBinding(u32 p, u32 i, u32 b) { (void)p; (void)i; (void)b; cyold_lack("storage buffers", "4.3"); }
static void cyold_bind_program(u32 p) { if (cygl_last->program != p) { gl.UseProgram(p); cygl_last->program = p; } }
#define CYOLD_UNIFORM(kind, type) \
  static void CYGL_API cyold_ProgramUniform##kind(u32 p, i32 at, i32 n, const type* v) { cyold_bind_program(p); if (!go.Uniform##kind) cyold_lack("uniforms of this type", "4.0"); go.Uniform##kind(at, n, v); }
#define CYOLD_MATRIX(kind) static void CYGL_API cyold_ProgramUniformMatrix##kind(u32 p, i32 at, i32 n, u8 turned, const f32* v) { cyold_bind_program(p); go.UniformMatrix##kind(at, n, turned, v); }
CYOLD_UNIFORM(1fv, f32) CYOLD_UNIFORM(2fv, f32) CYOLD_UNIFORM(3fv, f32) CYOLD_UNIFORM(4fv, f32) CYOLD_UNIFORM(1iv, i32) CYOLD_UNIFORM(2iv, i32) CYOLD_UNIFORM(3iv, i32) CYOLD_UNIFORM(4iv, i32)
CYOLD_UNIFORM(1uiv, u32) CYOLD_UNIFORM(2uiv, u32) CYOLD_UNIFORM(3uiv, u32) CYOLD_UNIFORM(4uiv, u32) CYOLD_UNIFORM(1dv, f64) CYOLD_UNIFORM(2dv, f64) CYOLD_UNIFORM(3dv, f64) CYOLD_UNIFORM(4dv, f64)
CYOLD_MATRIX(2fv) CYOLD_MATRIX(3fv) CYOLD_MATRIX(4fv) CYOLD_MATRIX(2x3fv) CYOLD_MATRIX(3x2fv) CYOLD_MATRIX(2x4fv) CYOLD_MATRIX(4x2fv) CYOLD_MATRIX(3x4fv) CYOLD_MATRIX(4x3fv)
#undef CYOLD_UNIFORM
#undef CYOLD_MATRIX
static void CYGL_API cyold_GetUniformdv(u32 p, i32 at, f64* v) { (void)p; (void)at; (void)v; cyold_lack("uniforms of this type", "4.0"); }

/* ------------------------------------------------------------------ textures */

static u32 cyold_target(u32 t) { void** p = cyold_note(&cyold_textures, t, false); return p && *p ? (u32)(uintptr_t)*p : 0x0DE1; }
static u32 cyold_edit(u32 t) { /* binds it on the unit that is set aside, which is the active one; returns the target */
  const u32 g = cyold_target(t);
  gl.BindTexture(g, t);
  if (cygl_last->spare < CYGL_UNITS) cygl_last->unit[cygl_last->spare] = t;
  return g;
}
static void CYGL_API cyold_CreateTextures(u32 target, i32 n, u32* t) {
  go.GenTextures(n, t);
  for (i32 i = 0; i < n; i++) { *cyold_note(&cyold_textures, t[i], true) = (void*)(uintptr_t)target; cyold_edit(t[i]); }
}
static void CYGL_API cyold_BindTextureUnit(u32 unit, u32 t) {
  gl.ActiveTexture(0x84C0 + unit);
  if (t) gl.BindTexture(cyold_target(t), t);
  else { static const u32 all[] = { 0x0DE1, 0x806F, 0x8C1A, 0x8513, 0x9100 }; for (i32 i = 0; i < 5; i++) gl.BindTexture(all[i], 0); }
  gl.ActiveTexture(0x84C0 + cygl_last->spare);
}
static bool cyold_flat(u32 g) { return g == 0x0DE1 || g == 0x8513; }
/* A format and a type that go with an internal format, for memory without a content */
static void cyold_describe(u32 internal, u32* format, u32* type) {
  *format = 0x1908;
  *type = 0x1401;
  if (internal == 0x81A5 || internal == 0x81A6 || internal == 0x81A7) { *format = 0x1902; *type = 0x1405; }
  else if (internal == 0x8CAC) { *format = 0x1902; *type = 0x1406; }
  else if (internal == 0x88F0) { *format = 0x84F9; *type = 0x84FA; }
  else if (internal == 0x8CAD) { *format = 0x84F9; *type = 0x8DAD; }
  else if ((internal >= 0x8D70 && internal <= 0x8D8F) || (internal >= 0x8231 && internal <= 0x823C) || internal == 0x906F) *format = 0x8D99; /* whole numbers */
}
static void CYGL_API cyold_TextureStorage3D(u32 t, i32 levels, u32 internal, i32 w, i32 h, i32 d) {
  const u32 g = cyold_edit(t);
  if (go.TexStorage3D) { if (cyold_flat(g)) go.TexStorage2D(g, levels, internal, w, h); else go.TexStorage3D(g, levels, internal, w, h, d); return; }
  u32 format, type;
  cyold_describe(internal, &format, &type);
  for (i32 l = 0; l < levels; l++) {
    const i32 a = w >> l > 1 ? w >> l : 1, b = h >> l > 1 ? h >> l : 1, c = g == 0x806F ? (d >> l > 1 ? d >> l : 1) : d;
    if (g == 0x8513) for (u32 i = 0; i < 6; i++) gl.TexImage2D(0x8515 + i, l, (i32)internal, a, b, 0, format, type, NULL);
    else if (g == 0x0DE1) gl.TexImage2D(g, l, (i32)internal, a, b, 0, format, type, NULL);
    else gl.TexImage3D(g, l, (i32)internal, a, b, c, 0, format, type, NULL);
  }
  go.TexParameteri(g, 0x813D, levels - 1);
}
static void CYGL_API cyold_TextureStorage2D(u32 t, i32 levels, u32 internal, i32 w, i32 h) { cyold_TextureStorage3D(t, levels, internal, w, h, 1); }
static void CYGL_API cyold_TextureStorage2DMultisample(u32 t, i32 samples, u32 internal, i32 w, i32 h, u8 fixed) { go.TexImage2DMultisample(cyold_edit(t), samples, internal, w, h, fixed); }
static void CYGL_API cyold_TextureStorage3DMultisample(u32 t, i32 samples, u32 internal, i32 w, i32 h, i32 d, u8 fixed) { go.TexImage3DMultisample(cyold_edit(t), samples, internal, w, h, d, fixed); }
static void CYGL_API cyold_TextureSubImage2D(u32 t, i32 l, i32 x, i32 y, i32 w, i32 h, u32 format, u32 type, const void* p) { go.TexSubImage2D(cyold_edit(t), l, x, y, w, h, format, type, p); }
/* Bytes of a pixel */
static i32 cyold_pixel(u32 format, u32 type) {
  const i32 n = format == 0x1903 || format == 0x8D94 || format == 0x1902 || format == 0x1901 ? 1 : format == 0x8227 || format == 0x8228 ? 2 : format == 0x1907 || format == 0x80E0 || format == 0x8D98 || format == 0x8D9A ? 3 : 4;
  switch (type) {
    case 0x1400: case 0x1401: return n;
    case 0x1402: case 0x1403: case 0x140B: return n * 2;
    case 0x8033: case 0x8034: case 0x8363: case 0x8365: case 0x8366: case 0x8364: return 2;
    case 0x8035: case 0x8036: case 0x8367: case 0x8368: case 0x84FA: case 0x8C3B: case 0x8C3E: return 4;
    case 0x8DAD: return 8;
  }
  return n * 4;
}
static i64 cyold_row(i32 w, i32 pixel, u32 state) { i32 a = 1; gl.GetIntegerv(state, &a); return ((i64)w * pixel + a - 1) / a * a; }
static void CYGL_API cyold_TextureSubImage3D(u32 t, i32 l, i32 x, i32 y, i32 z, i32 w, i32 h, i32 d, u32 format, u32 type, const void* p) {
  const u32 g = cyold_edit(t);
  if (g != 0x8513) { go.TexSubImage3D(g, l, x, y, z, w, h, d, format, type, p); return; }
  const i64 face = cyold_row(w, cyold_pixel(format, type), 0x0CF5) * h; /* six pictures one after the other */
  for (i32 i = 0; i < d; i++) go.TexSubImage2D(0x8515 + (u32)(z + i), l, x, y, w, h, format, type, (const char*)p + face * i);
}
static void CYGL_API cyold_CompressedTextureSubImage2D(u32 t, i32 l, i32 x, i32 y, i32 w, i32 h, u32 internal, i32 n, const void* p) { go.CompressedTexSubImage2D(cyold_edit(t), l, x, y, w, h, internal, n, p); }
static void CYGL_API cyold_CompressedTextureSubImage3D(u32 t, i32 l, i32 x, i32 y, i32 z, i32 w, i32 h, i32 d, u32 internal, i32 n, const void* p) {
  const u32 g = cyold_edit(t);
  if (g != 0x8513) { go.CompressedTexSubImage3D(g, l, x, y, z, w, h, d, internal, n, p); return; }
  for (i32 i = 0; i < d; i++) go.CompressedTexSubImage2D(0x8515 + (u32)(z + i), l, x, y, w, h, internal, n / d, (const char*)p + (i64)(n / d) * i);
}
static void CYGL_API cyold_TextureParameteri(u32 t, u32 what, i32 v) { go.TexParameteri(cyold_edit(t), what, v); }
static void CYGL_API cyold_TextureParameterf(u32 t, u32 what, f32 v) { go.TexParameterf(cyold_edit(t), what, v); }
static void CYGL_API cyold_TextureParameterfv(u32 t, u32 what, const f32* v) { go.TexParameterfv(cyold_edit(t), what, v); }
static void CYGL_API cyold_TextureParameteriv(u32 t, u32 what, const i32* v) { go.TexParameteriv(cyold_edit(t), what, v); }
static void CYGL_API cyold_GetTextureLevelParameteriv(u32 t, i32 l, u32 what, i32* v) { const u32 g = cyold_edit(t); go.GetTexLevelParameteriv(g == 0x8513 ? 0x8515 : g, l, what, v); }
static void CYGL_API cyold_GetTextureParameteriv(u32 t, u32 what, i32* v) { if (what == 0x1006) *v = (i32)cyold_target(t); else go.GetTexParameteriv(cyold_edit(t), what, v); }
static void CYGL_API cyold_GenerateTextureMipmap(u32 t) { go.GenerateMipmap(cyold_edit(t)); }
/* A box of pixels: the whole level is fetched, and the box is taken out of it here */
static void CYGL_API cyold_GetTextureSubImage(u32 t, i32 l, i32 x, i32 y, i32 z, i32 w, i32 h, i32 d, u32 format, u32 type, i32 size, void* p) {
  const u32 g = cyold_edit(t);
  i32 W = 0, H = 0, D = 1, pbo = 0;
  cyold_GetTextureLevelParameteriv(t, l, 0x1000, &W);
  cyold_GetTextureLevelParameteriv(t, l, 0x1001, &H);
  if (!cyold_flat(g)) cyold_GetTextureLevelParameteriv(t, l, 0x8071, &D);
  const i32 pixel = cyold_pixel(format, type);
  const i64 row = cyold_row(w, pixel, 0x0D05), all = cyold_row(W, pixel, 0x0D05);
  if (x < 0 || y < 0 || z < 0 || x + w > W || y + h > H || (g == 0x8513 ? z + d > 6 : z + d > D) || row * h * d > size + (row - (i64)w * pixel)) { cygl_say("GL_INVALID_VALUE: this box is not a part of the texture"); cygl_bad = true; return; }
  const bool whole = !x && !y && w == W && h == H;
  if (whole && (g == 0x8513 ? d == 1 : !z && d == D)) { go.GetTexImage(g == 0x8513 ? 0x8515 + (u32)z : g, l, format, type, p); return; }
  gl.GetIntegerv(0x88ED, &pbo);
  if (pbo) gl.BindBuffer(0x88EB, 0);
  char* v = malloc((size_t)(all * H * D) + 64);
  if (!v) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  if (g != 0x8513) go.GetTexImage(g, l, format, type, v);
  for (i32 k = 0; k < d; k++) {
    if (g == 0x8513) go.GetTexImage(0x8515 + (u32)(z + k), l, format, type, v);
    const char* from = v + (g == 0x8513 ? 0 : all * H * (z + k));
    for (i32 j = 0; j < h; j++) {
      const char* a = from + all * (y + j) + (i64)x * pixel;
      const i64 to = row * (h * (i64)k + j);
      if (pbo) cyold_NamedBufferSubData((u32)pbo, (intptr_t)p + to, (i64)w * pixel, a); else memcpy((char*)p + to, a, (size_t)w * (size_t)pixel);
    }
  }
  free(v);
  if (pbo) gl.BindBuffer(0x88EB, (u32)pbo);
}
static void CYGL_API cyold_ClearTexSubImage(u32 t, i32 l, i32 x, i32 y, i32 z, i32 w, i32 h, i32 d, u32 format, u32 type, const void* v) {
  const i32 pixel = cyold_pixel(format, type);
  if (w <= 0 || h <= 0 || d <= 0) return;
  char* p = calloc((size_t)w * (size_t)h, (size_t)pixel);
  if (!p) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  if (v) for (i64 i = 0; i < (i64)w * h; i++) memcpy(p + i * pixel, v, (size_t)pixel);
  const u32 g = cyold_target(t);
  for (i32 k = 0; k < d; k++) if (g == 0x0DE1) cyold_TextureSubImage2D(t, l, x, y, w, h, format, type, p); else cyold_TextureSubImage3D(t, l, x, y, z + k, w, h, 1, format, type, p);
  free(p);
}

/* ------------------------------------------------------------------ samplers, framebuffers, questions */

static void CYGL_API cyold_CreateSamplers(i32 n, u32* s) { go.GenSamplers(n, s); }
static void CYGL_API cyold_CreateRenderbuffers(i32 n, u32* r) { go.GenRenderbuffers(n, r); for (i32 i = 0; i < n; i++) go.BindRenderbuffer(0x8D41, r[i]); }
static void CYGL_API cyold_NamedRenderbufferStorageMultisample(u32 r, i32 samples, u32 internal, i32 w, i32 h) { go.BindRenderbuffer(0x8D41, r); go.RenderbufferStorageMultisample(0x8D41, samples, internal, w, h); }
static u32 cyold_drawn(void) { if (cygl_last->draw == ~0u) { i32 v = 0; gl.GetIntegerv(0x8CA6, &v); cygl_last->draw = (u32)v; } return cygl_last->draw; }
static u32 cyold_frame(u32 f) { const u32 old = cyold_drawn(); if (old != f) gl.BindFramebuffer(0x8CA9, f); return old; } /* binds f for a moment, returns what cyold_back() needs */
static void cyold_back(u32 f, u32 old) { if (old != f) gl.BindFramebuffer(0x8CA9, old); }
static void cyold_reads(u32 f) { if (cygl_last->read != f) { gl.BindFramebuffer(0x8CA8, f); cygl_last->read = f; } }
static void CYGL_API cyold_CreateFramebuffers(i32 n, u32* f) { go.GenFramebuffers(n, f); for (i32 i = 0; i < n; i++) { cygl_last->read = ~0u; cyold_reads(f[i]); } }
static void CYGL_API cyold_NamedFramebufferTexture(u32 f, u32 where, u32 t, i32 l) { const u32 o = cyold_frame(f); go.FramebufferTexture(0x8CA9, where, t, l); cyold_back(f, o); }
static void cyold_attach(u32 place, u32 where, u32 t, i32 l, i32 layer) { /* one layer */
  const u32 g = cyold_target(t);
  if (g == 0x8513) go.FramebufferTexture2D(place, where, 0x8515 + (u32)layer, t, l);
  else if (g == 0x0DE1 || g == 0x9100) go.FramebufferTexture2D(place, where, g, t, l);
  else go.FramebufferTextureLayer(place, where, t, l, layer);
}
static void CYGL_API cyold_NamedFramebufferTextureLayer(u32 f, u32 where, u32 t, i32 l, i32 layer) { const u32 o = cyold_frame(f); cyold_attach(0x8CA9, where, t, l, layer); cyold_back(f, o); }
static void CYGL_API cyold_NamedFramebufferRenderbuffer(u32 f, u32 where, u32 kind, u32 r) { const u32 o = cyold_frame(f); go.FramebufferRenderbuffer(0x8CA9, where, kind, r); cyold_back(f, o); }
static u32 CYGL_API cyold_CheckNamedFramebufferStatus(u32 f, u32 place) { (void)place; const u32 o = cyold_frame(f), r = go.CheckFramebufferStatus(0x8CA9); cyold_back(f, o); return r; }
static void CYGL_API cyold_NamedFramebufferDrawBuffers(u32 f, i32 n, const u32* v) { const u32 o = cyold_frame(f); go.DrawBuffers(n, v); cyold_back(f, o); }
static void CYGL_API cyold_NamedFramebufferReadBuffer(u32 f, u32 v) { cyold_reads(f); go.ReadBuffer(v); }
static void CYGL_API cyold_NamedFramebufferParameteri(u32 f, u32 what, i32 v) {
  if (!go.FramebufferParameteri) cyold_lack("framebuffers without pictures", "4.3");
  const u32 o = cyold_frame(f);
  go.FramebufferParameteri(0x8CA9, what, v);
  cyold_back(f, o);
}
static void CYGL_API cyold_GetNamedFramebufferParameteriv(u32 f, u32 what, i32* v) {
  *v = 0;
  const u32 o = cyold_frame(f);
  if (go.GetFramebufferParameteriv) go.GetFramebufferParameteriv(0x8CA9, what, v); else gl.GetIntegerv(what, v);
  cyold_back(f, o);
}
static void CYGL_API cyold_BlitNamedFramebuffer(u32 from, u32 to, i32 a, i32 b, i32 c, i32 d, i32 e, i32 f, i32 g, i32 h, u32 mask, u32 filter) {
  cyold_reads(from);
  const u32 o = cyold_frame(to);
  go.BlitFramebuffer(a, b, c, d, e, f, g, h, mask, filter);
  cyold_back(to, o);
}
static void CYGL_API cyold_InvalidateNamedFramebufferData(u32 f, i32 n, const u32* v) { (void)f; (void)n; (void)v; }
/* From one texture into another: layer by layer through a framebuffer */
CY_ONE u32 cyold_copies, cyold_copies_of; /* that framebuffer, and the serial of its context */
static void CYGL_API cyold_CopyImageSubData(u32 t, u32 tg, i32 l, i32 x, i32 y, i32 z, u32 t2, u32 tg2, i32 l2, i32 x2, i32 y2, i32 z2, i32 w, i32 h, i32 d) {
  i32 depth = 0;
  (void)tg; (void)tg2;
  cyold_GetTextureLevelParameteriv(t, l, 0x884A, &depth);
  const u32 where = depth > 0 ? 0x8D00 : 0x8CE0;
  if (!cyold_copies || cyold_copies_of != cygl_last->serial) { go.GenFramebuffers(1, &cyold_copies); cyold_copies_of = cygl_last->serial; }
  const u32 frame = cyold_copies;
  gl.BindFramebuffer(0x8CA8, frame);
  cygl_last->read = frame;
  for (i32 i = 0; i < d; i++) {
    cyold_attach(0x8CA8, where, t, l, z + i);
    go.ReadBuffer(depth > 0 ? 0 : 0x8CE0);
    const u32 g = cyold_edit(t2);
    if (g == 0x8513) go.CopyTexSubImage2D(0x8515 + (u32)(z2 + i), l2, x2, y2, x, y, w, h);
    else if (g == 0x0DE1) go.CopyTexSubImage2D(g, l2, x2, y2, x, y, w, h);
    else go.CopyTexSubImage3D(g, l2, x2, y2, z2 + i, x, y, w, h);
  }
  go.FramebufferTexture2D(0x8CA8, where, 0x0DE1, 0, 0);
}
static void CYGL_API cyold_CreateQueries(u32 target, i32 n, u32* q) { (void)target; go.GenQueries(n, q); }

/* ------------------------------------------------------------------ choosing */

/* name, the version that has it, the extension that has it before that */
#define CYOLD_LATE(F) \
  F(BlendFuncSeparatei, 400, "ARB_draw_buffers_blend_") F(BlendEquationSeparatei, 400, "ARB_draw_buffers_blend_") F(PatchParameteri, 400, "ARB_tessellation_shader") F(GetUniformdv, 400, "ARB_gpu_shader_fp64") \
  F(DrawArraysInstancedBaseInstance, 420, "ARB_base_instance") F(DrawElementsInstancedBaseVertexBaseInstance, 420, "ARB_base_instance") F(BindImageTexture, 420, "ARB_shader_image_load_store") \
  F(MemoryBarrier, 420, "ARB_shader_image_load_store") F(DispatchCompute, 430, "ARB_compute_shader") F(DispatchComputeIndirect, 430, "ARB_compute_shader") \
  F(MultiDrawArraysIndirect, 430, "ARB_multi_draw_indirect") F(MultiDrawElementsIndirect, 430, "ARB_multi_draw_indirect") F(DebugMessageCallback, 430, "KHR_debug") F(DebugMessageControl, 430, "KHR_debug") \
  F(ObjectLabel, 430, "KHR_debug") F(PushDebugGroup, 430, "KHR_debug") F(PopDebugGroup, 430, "KHR_debug") F(InvalidateBufferData, 430, "ARB_invalidate_subdata") \
  F(GetProgramInterfaceiv, 430, "ARB_program_interface_query") F(GetProgramResourceIndex, 430, "ARB_program_interface_query") F(GetProgramResourceiv, 430, "ARB_program_interface_query") \
  F(GetProgramResourceName, 430, "ARB_program_interface_query") F(GetProgramResourceLocation, 430, "ARB_program_interface_query") F(ShaderStorageBlockBinding, 430, "ARB_shader_storage_buffer_object") \
  F(CopyImageSubData, 430, "ARB_copy_image") F(ClearTexSubImage, 440, "ARB_clear_texture") F(ClipControl, 450, "ARB_clip_control") F(GetTextureSubImage, 450, "ARB_get_texture_sub_image") \
  F(MemoryBarrierByRegion, 450, "ARB_ES3_1_compatibility")
#define CYOLD_SEPARATE(F) /* 4.1 or ARB_separate_shader_objects */ \
  F(ProgramUniform1fv) F(ProgramUniform2fv) F(ProgramUniform3fv) F(ProgramUniform4fv) F(ProgramUniform1iv) F(ProgramUniform2iv) F(ProgramUniform3iv) F(ProgramUniform4iv) F(ProgramUniform1uiv) \
  F(ProgramUniform2uiv) F(ProgramUniform3uiv) F(ProgramUniform4uiv) F(ProgramUniform1dv) F(ProgramUniform2dv) F(ProgramUniform3dv) F(ProgramUniform4dv) F(ProgramUniformMatrix2fv) F(ProgramUniformMatrix3fv) \
  F(ProgramUniformMatrix4fv) F(ProgramUniformMatrix2x3fv) F(ProgramUniformMatrix3x2fv) F(ProgramUniformMatrix2x4fv) F(ProgramUniformMatrix4x2fv) F(ProgramUniformMatrix3x4fv) F(ProgramUniformMatrix4x3fv)
#define CYOLD_DIRECT(F) /* 4.5 or ARB_direct_state_access */ \
  F(CreateBuffers) F(NamedBufferData) F(NamedBufferStorage) F(NamedBufferSubData) F(GetNamedBufferSubData) F(ClearNamedBufferData) F(ClearNamedBufferSubData) F(CopyNamedBufferSubData) F(MapNamedBufferRange) \
  F(FlushMappedNamedBufferRange) F(UnmapNamedBuffer) F(GetNamedBufferParameteri64v) F(CreateVertexArrays) F(VertexArrayVertexBuffer) F(VertexArrayElementBuffer) F(VertexArrayAttribFormat) \
  F(VertexArrayAttribIFormat) F(VertexArrayAttribLFormat) F(VertexArrayAttribBinding) F(VertexArrayBindingDivisor) F(EnableVertexArrayAttrib) F(DisableVertexArrayAttrib) F(CreateTextures) \
  F(TextureStorage2D) F(TextureStorage3D) F(TextureStorage2DMultisample) F(TextureStorage3DMultisample) F(TextureSubImage2D) F(TextureSubImage3D) F(CompressedTextureSubImage2D) \
  F(CompressedTextureSubImage3D) F(GenerateTextureMipmap) F(TextureParameteri) F(TextureParameterf) F(TextureParameterfv) F(TextureParameteriv) F(GetTextureLevelParameteriv) F(GetTextureParameteriv) \
  F(BindTextureUnit) F(GetTextureSubImage) F(CreateSamplers) F(CreateRenderbuffers) F(NamedRenderbufferStorageMultisample) F(CreateFramebuffers) F(NamedFramebufferTexture) F(NamedFramebufferTextureLayer) \
  F(NamedFramebufferRenderbuffer) F(CheckNamedFramebufferStatus) F(NamedFramebufferDrawBuffers) F(NamedFramebufferReadBuffer) F(NamedFramebufferParameteri) F(GetNamedFramebufferParameteriv) \
  F(BlitNamedFramebuffer) F(InvalidateNamedFramebufferData) F(CreateQueries)

/* Puts the replacements into the table where the driver has nothing. Addresses alone do not tell: some drivers hand out one for every name. */
static CY_COLD void cyold_replace(void) {
  i32 major = 0, minor = 0;
  gl.GetIntegerv(0x821B, &major);
  gl.GetIntegerv(0x821C, &minor);
  cyold.version = major * 100 + minor * 10;
  const i32 most = cyold_most();
  if (most && most < cyold.version) cyold.version = most;
  if (cyold.version >= 450) { cyold.dsa = cyold.storage = cyold.base_instance = cyold.indirect = cyold.binding = true; return; }
#define CYOLD_GET(name, result, params) go.name = (void*)cygl_proc("gl" #name);
  CYOLD_FUNCTIONS(CYOLD_GET)
#undef CYOLD_GET
  cyold.dsa = cygl_offers(450, "ARB_direct_state_access");
  cyold.binding = cygl_offers(430, "ARB_vertex_attrib_binding");
  cyold.base_instance = cygl_offers(420, "ARB_base_instance");
  cyold.storage = cygl_offers(440, "ARB_buffer_storage");
  cyold.indirect = cygl_offers(400, "ARB_draw_indirect");
  if (!cygl_offers(420, "ARB_texture_storage")) go.TexStorage2D = NULL, go.TexStorage3D = NULL;
  if (!cygl_offers(430, "ARB_clear_buffer_object")) go.ClearBufferSubData = NULL;
  if (!cygl_offers(430, "ARB_framebuffer_no_attachments")) go.FramebufferParameteri = NULL, go.GetFramebufferParameteriv = NULL;
  if (!cygl_offers(410, "ARB_vertex_attrib_64bit")) go.VertexAttribLPointer = NULL;
  if (!cygl_offers(400, "ARB_gpu_shader_fp64")) go.Uniform1dv = go.Uniform2dv = go.Uniform3dv = go.Uniform4dv = NULL;
  if (!cyold.indirect) go.DrawArraysIndirect = NULL, go.DrawElementsIndirect = NULL;
#define CYOLD_PUT(name, version, extension) if (!gl.name || !cygl_offers(version, extension)) gl.name = cyold_##name;
  CYOLD_LATE(CYOLD_PUT)
#undef CYOLD_PUT
#define CYOLD_PUT(name) gl.name = cyold_##name;
  if (!cygl_offers(410, "ARB_separate_shader_objects")) { CYOLD_SEPARATE(CYOLD_PUT) }
  if (!cyold.dsa) { CYOLD_DIRECT(CYOLD_PUT) }
#undef CYOLD_PUT
  if (!cygl_offers(410, "ARB_get_program_binary")) gl.GetProgramBinary = NULL, gl.ProgramBinary = NULL, gl.ProgramParameteri = NULL;
  if (!cygl_offers(460, "ARB_indirect_parameters")) gl.MultiDrawArraysIndirectCount = NULL, gl.MultiDrawElementsIndirectCount = NULL;
}

/* ------------------------------------------------------------------ shaders for a newer version */

/* Does a shader require an extension that the driver does not have? Asked before the driver sees it, because Mesa's compiler can crash on such a shader. cygl_say() has the text */
static CY_COLD bool cyold_requires(const char* text, i64 len) {
  const char* end = text + len;
  for (const char* p = text; p < end; ) {
    const char* e = memchr(p, '\n', (size_t)(end - p));
    if (!e) e = end;
    char line[200], name[100], how[20];
    while (p < e && (*p == ' ' || *p == '\t')) p++;
    const i64 n = e - p;
    if (n > 11 && n < (i64)sizeof line && *p == '#') {
      memcpy(line, p, (size_t)n);
      line[n] = 0;
      if (sscanf(line, "# extension %99[A-Za-z0-9_] : %19[a-z]", name, how) == 2 && !strcmp(how, "require") && !strncmp(name, "GL_", 3) && !cygl_extension(name + 3)) {
        if (!strcmp(name, "GL_ARB_gpu_shader_int64")) cygl_say("the shader calculates with whole numbers of 64 bits, which this driver does not offer (%s); i32 instead of int may help", name);
        else cygl_say("the shader requires %s, which this driver does not offer", name);
        return true;
      }
    }
    p = e + 1;
  }
  return false;
}
static bool cyold_says(const char* p, const char* end, const char* word) {
  const i64 n = (i64)strlen(word);
  for (; end - p >= n; p++) if (!memcmp(p, word, (size_t)n)) return true;
  return false;
}
/* A shader that asks for more than the driver has gets the version of the driver, and what has become a part of OpenGL in between as extensions. The driver ignores
   those that it does not know; if the shader needs one of them, it does not compile, and the message says so. NULL: nothing to change. The numbers of the lines stay. */
static CY_COLD char* cyold_shader(const char* text, i64 len, i64* size, i32* asked, i32* has) {
  static const struct { i32 since; const char* names; } parts[] = {
    { 460, "ARB_shader_draw_parameters ARB_shader_group_vote ARB_shader_atomic_counter_ops" },
    { 450, "ARB_derivative_control ARB_cull_distance ARB_shader_texture_image_samples ARB_ES3_1_compatibility" },
    { 440, "ARB_enhanced_layouts" },
    { 430, "ARB_compute_shader ARB_shader_storage_buffer_object ARB_explicit_uniform_location ARB_arrays_of_arrays ARB_shader_image_size ARB_texture_query_levels ARB_fragment_layer_viewport" },
    { 420, "ARB_shading_language_420pack ARB_shader_image_load_store ARB_shader_atomic_counters ARB_conservative_depth ARB_shading_language_packing" },
    { 410, "ARB_separate_shader_objects ARB_vertex_attrib_64bit ARB_viewport_array ARB_ES2_compatibility" },
    { 400, "ARB_gpu_shader5 ARB_gpu_shader_fp64 ARB_tessellation_shader ARB_sample_shading ARB_texture_gather ARB_texture_cube_map_array ARB_texture_query_lod ARB_shader_subroutine" },
  };
  static const char* const renamed[] = { "gl_BaseInstance", "gl_BaseVertex", "gl_DrawID", "anyInvocation", "allInvocations", "allInvocationsEqual" }; /* + ARB before 4.60 */
  const char *v = gl.GetString(0x8B8C), *end = text + len, *p = text;
  i32 major = 0, minor = 0, line = 1;
  if (!v || sscanf(v, "%d.%d", &major, &minor) != 2) return NULL;
  *has = major * 100 + (minor < 10 ? minor * 10 : minor);
  if (*has > cyold.version) *has = cyold.version;
  for (;;) { /* only spaces and comments may stand in front of the version */
    while (p < end && (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n')) line += *p++ == '\n';
    if (p + 1 < end && p[0] == '/' && p[1] == '/') { while (p < end && *p != '\n') p++; continue; }
    if (p + 1 < end && p[0] == '/' && p[1] == '*') { p += 2; while (p + 1 < end && !(p[0] == '*' && p[1] == '/')) line += *p++ == '\n'; p = p + 2 < end ? p + 2 : end; continue; }
    break;
  }
  if (end - p < 12 || strncmp(p, "#version", 8)) return NULL;
  *asked = atoi(p + 8);
  const char* rest = memchr(p, '\n', (size_t)(end - p));
  if (*asked <= *has || *asked > 460 || !rest) return NULL;
  char head[1600];
  i32 n = snprintf(head, sizeof head, "#version %d%s\n", *has, cyold_says(p, rest, "compatibility") ? " compatibility" : "");
  for (u32 i = 0; i < sizeof parts / sizeof *parts && !cyold_most(); i++) {
    if (parts[i].since > *asked || parts[i].since <= *has) continue;
    for (const char* e = parts[i].names; *e; ) {
      const i32 k = (i32)strcspn(e, " ");
      n += snprintf(head + n, sizeof head - (size_t)n, "#extension GL_%.*s : enable\n", k, e);
      e += k + (e[k] == ' ');
    }
  }
  n += snprintf(head + n, sizeof head - (size_t)n, "#line %d\n", line + 1);
  i64 many = 0;
  const bool names = *asked >= 460;
  if (names) for (const char* c = rest; c < end; c++) many += *c == '_' || *c == 'I';
  char* out = malloc((size_t)(n + (end - rest) + many * 3 + 1));
  if (!out) return NULL;
  memcpy(out, head, (size_t)n);
  i64 w = n;
  for (const char* c = rest + 1; c < end; ) {
    if (!((*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z') || *c == '_')) { out[w++] = *c++; continue; }
    const char* e = c;
    while (e < end && ((*e >= 'a' && *e <= 'z') || (*e >= 'A' && *e <= 'Z') || (*e >= '0' && *e <= '9') || *e == '_')) e++;
    memcpy(out + w, c, (size_t)(e - c));
    w += e - c;
    for (u32 i = 0; names && i < sizeof renamed / sizeof *renamed; i++) if ((size_t)(e - c) == strlen(renamed[i]) && !memcmp(c, renamed[i], (size_t)(e - c))) { memcpy(out + w, "ARB", 3); w += 3; break; }
    c = e;
  }
  *size = w;
  return out;
}
#endif
