/* OpenGL for the modules of the library (moderngl, pygame.display, gpu): the functions of the driver, contexts, and one thin function per
   operation. Every function takes the number `c` of a context first, makes that context current if another one was, and deletes on the way what the
   collector has given up. The Cypra side has checked sizes and ranges; what it hands over as "ptr" is the first element of a list.

   Errors: cygl_ok() asks the driver whether everything since the last question went well; cygl_reason() is the text. In a debug context the driver
   reports by itself, at the moment of the mistake: cygl_failed() only looks at a flag. A program compiled with --debug gets such a context.

   A module that makes OpenGL calls of its own includes this file and
     if (!cygl_ready()) ...cygl_reason()...      makes sure that some context is current: the one of the window, or a new one without a window
     gl.DispatchCompute(1, 1, 1)                 calls the driver
     void* cell = cygl_own(cygl_here(), CYGL_BUFFER, name, bytes)      deletes the buffer when the collector finds the cell dead
     cygl_name(cell)                             the number of the buffer
   Programs, vertex arrays, framebuffers, textures and samplers have to be bound with cygl_bind_...(), because this file remembers what is bound.
   All contexts of a program share their buffers, textures and programs, so a buffer made before the window was opened can be drawn in it.

   No header of OpenGL is needed: the functions that are used are listed below. The parts that know the system are glwin.h and glegl.h. Everything here is written for
   OpenGL 4.5; glold.h puts replacements into the table when the driver knows less, down to 3.3. */
#ifndef CY_GLCORE_H
#define CY_GLCORE_H
#include "cypra.h"
#include "handle.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#undef MemoryBarrier /* a function of OpenGL has this name, too */
#endif

#define CYGL_FN static __attribute__((unused))
#ifdef _WIN32
#define CYGL_API __stdcall
#else
#define CYGL_API
#endif

/* ------------------------------------------------------------------ the functions of the driver */

/* name, result, parameters. A function of the second group may be NULL. */
#define CYGL_NEEDED(F) \
  F(GetError, u32, (void)) F(GetString, const char*, (u32)) F(GetStringi, const char*, (u32, u32)) F(GetIntegerv, void, (u32, i32*)) \
  F(GetIntegeri_v, void, (u32, u32, i32*)) F(GetInteger64v, void, (u32, i64*)) F(GetFloatv, void, (u32, f32*)) F(Enable, void, (u32)) F(Disable, void, (u32)) \
  F(IsEnabled, u8, (u32)) F(Enablei, void, (u32, u32)) F(Disablei, void, (u32, u32)) F(Finish, void, (void)) F(Flush, void, (void)) \
  F(DebugMessageCallback, void, (void*, const void*)) F(DebugMessageControl, void, (u32, u32, u32, i32, const u32*, u8)) \
  F(ObjectLabel, void, (u32, u32, i32, const char*)) F(PushDebugGroup, void, (u32, u32, i32, const char*)) F(PopDebugGroup, void, (void)) \
  F(BlendFuncSeparate, void, (u32, u32, u32, u32)) F(BlendFuncSeparatei, void, (u32, u32, u32, u32, u32)) F(BlendEquationSeparate, void, (u32, u32)) \
  F(BlendEquationSeparatei, void, (u32, u32, u32)) F(BlendColor, void, (f32, f32, f32, f32)) F(DepthFunc, void, (u32)) F(DepthMask, void, (u8)) \
  F(ColorMaski, void, (u32, u8, u8, u8, u8)) F(CullFace, void, (u32)) F(FrontFace, void, (u32)) F(PolygonMode, void, (u32, u32)) \
  F(PolygonOffset, void, (f32, f32)) F(LineWidth, void, (f32)) F(PointSize, void, (f32)) F(PatchParameteri, void, (u32, i32)) F(ProvokingVertex, void, (u32)) \
  F(ClipControl, void, (u32, u32)) F(PixelStorei, void, (u32, i32)) F(StencilFuncSeparate, void, (u32, u32, i32, u32)) \
  F(StencilOpSeparate, void, (u32, u32, u32, u32)) F(StencilMask, void, (u32)) F(Viewport, void, (i32, i32, i32, i32)) F(Scissor, void, (i32, i32, i32, i32)) \
  F(PrimitiveRestartIndex, void, (u32)) F(CreateBuffers, void, (i32, u32*)) F(DeleteBuffers, void, (i32, const u32*)) \
  F(NamedBufferData, void, (u32, i64, const void*, u32)) F(NamedBufferStorage, void, (u32, i64, const void*, u32)) \
  F(NamedBufferSubData, void, (u32, i64, i64, const void*)) F(GetNamedBufferSubData, void, (u32, i64, i64, void*)) \
  F(ClearNamedBufferData, void, (u32, u32, u32, u32, const void*)) F(ClearNamedBufferSubData, void, (u32, u32, i64, i64, u32, u32, const void*)) \
  F(CopyNamedBufferSubData, void, (u32, u32, i64, i64, i64)) F(MapNamedBufferRange, void*, (u32, i64, i64, u32)) \
  F(FlushMappedNamedBufferRange, void, (u32, i64, i64)) F(UnmapNamedBuffer, u8, (u32)) F(InvalidateBufferData, void, (u32)) F(BindBuffer, void, (u32, u32)) \
  F(BindBufferBase, void, (u32, u32, u32)) F(BindBufferRange, void, (u32, u32, u32, i64, i64)) F(GetNamedBufferParameteri64v, void, (u32, u32, i64*)) \
  F(CreateVertexArrays, void, (i32, u32*)) F(DeleteVertexArrays, void, (i32, const u32*)) F(BindVertexArray, void, (u32)) \
  F(VertexArrayVertexBuffer, void, (u32, u32, u32, i64, i32)) F(VertexArrayElementBuffer, void, (u32, u32)) \
  F(VertexArrayAttribFormat, void, (u32, u32, i32, u32, u8, u32)) F(VertexArrayAttribIFormat, void, (u32, u32, i32, u32, u32)) \
  F(VertexArrayAttribLFormat, void, (u32, u32, i32, u32, u32)) F(VertexArrayAttribBinding, void, (u32, u32, u32)) \
  F(VertexArrayBindingDivisor, void, (u32, u32, u32)) F(EnableVertexArrayAttrib, void, (u32, u32)) F(DisableVertexArrayAttrib, void, (u32, u32)) \
  F(CreateShader, u32, (u32)) F(ShaderSource, void, (u32, i32, const char* const*, const i32*)) F(CompileShader, void, (u32)) \
  F(GetShaderiv, void, (u32, u32, i32*)) F(GetShaderInfoLog, void, (u32, i32, i32*, char*)) F(DeleteShader, void, (u32)) F(CreateProgram, u32, (void)) \
  F(AttachShader, void, (u32, u32)) F(DetachShader, void, (u32, u32)) F(LinkProgram, void, (u32)) F(GetProgramiv, void, (u32, u32, i32*)) \
  F(GetProgramInfoLog, void, (u32, i32, i32*, char*)) F(DeleteProgram, void, (u32)) F(UseProgram, void, (u32)) F(IsProgram, u8, (u32)) \
  F(TransformFeedbackVaryings, void, (u32, i32, const char* const*, u32)) F(BindFragDataLocation, void, (u32, u32, const char*)) \
  F(GetProgramInterfaceiv, void, (u32, u32, u32, i32*)) F(GetProgramResourceIndex, u32, (u32, u32, const char*)) \
  F(GetProgramResourceiv, void, (u32, u32, u32, i32, const u32*, i32, i32*, i32*)) F(GetProgramResourceName, void, (u32, u32, u32, i32, i32*, char*)) \
  F(GetProgramResourceLocation, i32, (u32, u32, const char*)) F(ProgramUniform1fv, void, (u32, i32, i32, const f32*)) \
  F(ProgramUniform2fv, void, (u32, i32, i32, const f32*)) F(ProgramUniform3fv, void, (u32, i32, i32, const f32*)) \
  F(ProgramUniform4fv, void, (u32, i32, i32, const f32*)) F(ProgramUniform1iv, void, (u32, i32, i32, const i32*)) \
  F(ProgramUniform2iv, void, (u32, i32, i32, const i32*)) F(ProgramUniform3iv, void, (u32, i32, i32, const i32*)) \
  F(ProgramUniform4iv, void, (u32, i32, i32, const i32*)) F(ProgramUniform1uiv, void, (u32, i32, i32, const u32*)) \
  F(ProgramUniform2uiv, void, (u32, i32, i32, const u32*)) F(ProgramUniform3uiv, void, (u32, i32, i32, const u32*)) \
  F(ProgramUniform4uiv, void, (u32, i32, i32, const u32*)) F(ProgramUniform1dv, void, (u32, i32, i32, const f64*)) \
  F(ProgramUniform2dv, void, (u32, i32, i32, const f64*)) F(ProgramUniform3dv, void, (u32, i32, i32, const f64*)) \
  F(ProgramUniform4dv, void, (u32, i32, i32, const f64*)) F(ProgramUniformMatrix2fv, void, (u32, i32, i32, u8, const f32*)) \
  F(ProgramUniformMatrix3fv, void, (u32, i32, i32, u8, const f32*)) F(ProgramUniformMatrix4fv, void, (u32, i32, i32, u8, const f32*)) \
  F(ProgramUniformMatrix2x3fv, void, (u32, i32, i32, u8, const f32*)) F(ProgramUniformMatrix3x2fv, void, (u32, i32, i32, u8, const f32*)) \
  F(ProgramUniformMatrix2x4fv, void, (u32, i32, i32, u8, const f32*)) F(ProgramUniformMatrix4x2fv, void, (u32, i32, i32, u8, const f32*)) \
  F(ProgramUniformMatrix3x4fv, void, (u32, i32, i32, u8, const f32*)) F(ProgramUniformMatrix4x3fv, void, (u32, i32, i32, u8, const f32*)) \
  F(GetUniformfv, void, (u32, i32, f32*)) F(GetUniformiv, void, (u32, i32, i32*)) F(GetUniformuiv, void, (u32, i32, u32*)) \
  F(GetUniformdv, void, (u32, i32, f64*)) F(UniformBlockBinding, void, (u32, u32, u32)) F(ShaderStorageBlockBinding, void, (u32, u32, u32)) \
  F(DrawArraysInstancedBaseInstance, void, (u32, i32, i32, i32, u32)) \
  F(DrawElementsInstancedBaseVertexBaseInstance, void, (u32, i32, u32, const void*, i32, i32, u32)) \
  F(MultiDrawArraysIndirect, void, (u32, const void*, i32, i32)) F(MultiDrawElementsIndirect, void, (u32, u32, const void*, i32, i32)) \
  F(BeginTransformFeedback, void, (u32)) F(EndTransformFeedback, void, (void)) F(DispatchCompute, void, (u32, u32, u32)) \
  F(DispatchComputeIndirect, void, (i64)) F(MemoryBarrier, void, (u32)) F(MemoryBarrierByRegion, void, (u32)) F(ActiveTexture, void, (u32)) \
  F(BindTexture, void, (u32, u32)) F(TexImage2D, void, (u32, i32, i32, i32, i32, i32, u32, u32, const void*)) \
  F(TexImage3D, void, (u32, i32, i32, i32, i32, i32, i32, u32, u32, const void*)) F(CreateTextures, void, (u32, i32, u32*)) \
  F(DeleteTextures, void, (i32, const u32*)) F(TextureStorage2D, void, (u32, i32, u32, i32, i32)) F(TextureStorage3D, void, (u32, i32, u32, i32, i32, i32)) \
  F(TextureStorage2DMultisample, void, (u32, i32, u32, i32, i32, u8)) F(TextureStorage3DMultisample, void, (u32, i32, u32, i32, i32, i32, u8)) \
  F(TextureSubImage2D, void, (u32, i32, i32, i32, i32, i32, u32, u32, const void*)) \
  F(TextureSubImage3D, void, (u32, i32, i32, i32, i32, i32, i32, i32, u32, u32, const void*)) \
  F(CompressedTextureSubImage2D, void, (u32, i32, i32, i32, i32, i32, u32, i32, const void*)) \
  F(CompressedTextureSubImage3D, void, (u32, i32, i32, i32, i32, i32, i32, i32, u32, i32, const void*)) \
  F(GetTextureSubImage, void, (u32, i32, i32, i32, i32, i32, i32, i32, u32, u32, i32, void*)) F(GenerateTextureMipmap, void, (u32)) \
  F(TextureParameteri, void, (u32, u32, i32)) F(TextureParameterf, void, (u32, u32, f32)) F(TextureParameterfv, void, (u32, u32, const f32*)) \
  F(TextureParameteriv, void, (u32, u32, const i32*)) F(GetTextureLevelParameteriv, void, (u32, i32, u32, i32*)) \
  F(GetTextureParameteriv, void, (u32, u32, i32*)) F(BindTextureUnit, void, (u32, u32)) F(BindImageTexture, void, (u32, u32, i32, u8, i32, u32, u32)) \
  F(ClearTexSubImage, void, (u32, i32, i32, i32, i32, i32, i32, i32, u32, u32, const void*)) \
  F(CopyImageSubData, void, (u32, u32, i32, i32, i32, i32, u32, u32, i32, i32, i32, i32, i32, i32, i32)) F(CreateSamplers, void, (i32, u32*)) \
  F(DeleteSamplers, void, (i32, const u32*)) F(BindSampler, void, (u32, u32)) F(SamplerParameteri, void, (u32, u32, i32)) \
  F(SamplerParameterf, void, (u32, u32, f32)) F(SamplerParameterfv, void, (u32, u32, const f32*)) F(CreateRenderbuffers, void, (i32, u32*)) \
  F(DeleteRenderbuffers, void, (i32, const u32*)) F(NamedRenderbufferStorageMultisample, void, (u32, i32, u32, i32, i32)) \
  F(CreateFramebuffers, void, (i32, u32*)) F(DeleteFramebuffers, void, (i32, const u32*)) F(BindFramebuffer, void, (u32, u32)) \
  F(NamedFramebufferTexture, void, (u32, u32, u32, i32)) F(NamedFramebufferTextureLayer, void, (u32, u32, u32, i32, i32)) \
  F(NamedFramebufferRenderbuffer, void, (u32, u32, u32, u32)) F(CheckNamedFramebufferStatus, u32, (u32, u32)) \
  F(NamedFramebufferDrawBuffers, void, (u32, i32, const u32*)) F(NamedFramebufferReadBuffer, void, (u32, u32)) \
  F(NamedFramebufferParameteri, void, (u32, u32, i32)) F(GetNamedFramebufferParameteriv, void, (u32, u32, i32*)) F(ClearBufferfv, void, (u32, i32, const f32*)) \
  F(ClearBufferiv, void, (u32, i32, const i32*)) F(ClearBufferuiv, void, (u32, i32, const u32*)) F(ClearBufferfi, void, (u32, i32, f32, i32)) \
  F(BlitNamedFramebuffer, void, (u32, u32, i32, i32, i32, i32, i32, i32, i32, i32, u32, u32)) F(InvalidateNamedFramebufferData, void, (u32, i32, const u32*)) \
  F(ReadPixels, void, (i32, i32, i32, i32, u32, u32, void*)) F(CreateQueries, void, (u32, i32, u32*)) F(DeleteQueries, void, (i32, const u32*)) \
  F(BeginQuery, void, (u32, u32)) F(EndQuery, void, (u32)) F(QueryCounter, void, (u32, u32)) F(GetQueryObjectui64v, void, (u32, u32, u64*)) \
  F(BeginConditionalRender, void, (u32, u32)) F(EndConditionalRender, void, (void)) F(FenceSync, void*, (u32, u32)) F(ClientWaitSync, u32, (void*, u32, u64)) \
  F(DeleteSync, void, (void*))
#define CYGL_OPTIONAL(F) \
  F(MultiDrawArraysIndirectCount, void, (u32, const void*, i64, i32, i32)) F(MultiDrawElementsIndirectCount, void, (u32, u32, const void*, i64, i32, i32)) \
  F(GetGraphicsResetStatus, u32, (void)) F(ReadnPixels, void, (i32, i32, i32, i32, u32, u32, i32, void*)) F(GetTextureHandleARB, u64, (u32)) \
  F(GetTextureSamplerHandleARB, u64, (u32, u32)) F(MakeTextureHandleResidentARB, void, (u64)) F(MakeTextureHandleNonResidentARB, void, (u64)) \
  F(ProgramUniformHandleui64ARB, void, (u32, i32, u64)) F(GetProgramBinary, void, (u32, i32, i32*, u32*, void*)) \
  F(ProgramBinary, void, (u32, u32, const void*, i32)) F(ProgramParameteri, void, (u32, u32, i32)) F(MaxShaderCompilerThreadsKHR, void, (u32))

#define CYGL_MEMBER(name, result, params) result (CYGL_API* name) params;
CY_ONE struct CyGlFunctions { CYGL_NEEDED(CYGL_MEMBER) CYGL_OPTIONAL(CYGL_MEMBER) } gl;
#undef CYGL_MEMBER

/* ------------------------------------------------------------------ contexts */

enum { CYGL_CONTEXTS = 16, CYGL_UNITS = 192, CYGL_STORES = 96 };
/* Kinds of objects, for deleting them. Those from CYGL_VERTEX_ARRAY on belong to one context, the others to all contexts that share */
enum { CYGL_BUFFER = 1, CYGL_TEXTURE, CYGL_SAMPLER, CYGL_RENDERBUFFER, CYGL_PROGRAM, CYGL_SYNC, CYGL_VERTEX_ARRAY, CYGL_FRAMEBUFFER, CYGL_QUERY };

typedef struct CyGlDead { u32 kind, name; void* sync; } CyGlDead;
typedef struct CyGlContext {
  bool used;
  bool gone;             /* its window has been closed: every use raises */
  bool current;          /* on its thread */
  bool own;              /* made here without a visible window */
  bool debug, robust;
  i32 version;           /* 460 */
  u32 thread;            /* the only one that may use it */
  u32 serial;            /* differs from that of an older context in the same place */
  u32 group;             /* contexts of one group share their objects */
  void *dc, *rc, *window; /* of the window system */
  u32 spare;             /* the texture unit that is active; only this file binds textures to it */
  /* what is bound; ~0: not known */
  u32 program, vao, draw, read, unit[CYGL_UNITS], sampler[CYGL_UNITS];
  struct { u32 name; i64 at, size; } store[CYGL_STORES]; /* storage buffers; name ~0: not known */
  /* objects whose owners are gone */
  CyGlDead* dead; i32 ndead, cdead;
  /* numbers on their way into a uniform */
  f64* arg; i64 nargs, cargs;
} CyGlContext;

CY_ONE CyGlContext cygl_context[CYGL_CONTEXTS];
CY_ONE i32 cygl_last_number; /* most likely the one that is current */
#define cygl_last (&cygl_context[cygl_last_number])
CY_ONE u32 cygl_serial, cygl_groups;
CY_ONE char cygl_text[4096];       /* what went wrong */
CY_ONE bool cygl_bad;              /* reported by the driver, not yet asked for */
CY_ONE bool cygl_loaded;

typedef struct CyGlWish { /* what a context should be like */
  i32 version;            /* 330 to 460; 0: the best there is */
  bool debug, compatible, single, srgb;
  i32 color, alpha, depth, stencil, samples; /* bits of the picture on the screen */
} CyGlWish;

/* Provided by the part for the window system */
static void* cygl_proc(const char* name);          /* address of a function, or NULL */
static bool cygl_make_current(CyGlContext* x);     /* false when that is impossible */
static bool cygl_current(void** dc, void** rc);    /* the context that is current on this thread */
static void cygl_destroy(CyGlContext* x);          /* the context, and the hidden window if it is ours */
static bool cygl_hidden(CyGlContext* x, i32 version, bool debug, CyGlContext* share); /* a context without a visible window; sets dc, rc, window */
static u32 cygl_thread(void);                      /* number of this thread; must be cheap */
static u32 cygl_count(u32* n);                     /* ++*n, also when two threads do it at once */

CYGL_FN __attribute__((format(printf, 1, 2))) void cygl_say(const char* fmt, ...) {
  va_list v;
  va_start(v, fmt);
  vsnprintf(cygl_text, sizeof cygl_text, fmt, v);
  va_end(v);
}
CYGL_FN const char* cygl_error_name(u32 e) {
  switch (e) {
    case 0: return "GL_NO_ERROR";
    case 0x500: return "GL_INVALID_ENUM";
    case 0x501: return "GL_INVALID_VALUE";
    case 0x502: return "GL_INVALID_OPERATION";
    case 0x503: return "GL_STACK_OVERFLOW";
    case 0x504: return "GL_STACK_UNDERFLOW";
    case 0x505: return "GL_OUT_OF_MEMORY";
    case 0x506: return "GL_INVALID_FRAMEBUFFER_OPERATION";
    case 0x507: return "GL_CONTEXT_LOST";
  }
  return "GL_UNKNOWN_ERROR";
}

CYGL_FN void cygl_mark_current(CyGlContext* x) { /* x may be NULL */
  const u32 me = cygl_thread();
  for (i32 i = 0; i < CYGL_CONTEXTS; i++) if (&cygl_context[i] != x && cygl_context[i].used && cygl_context[i].thread == me) cygl_context[i].current = false;
  if (x) { x->current = true; cygl_last_number = (i32)(x - cygl_context); }
}
static CY_COLD CY_NORET void cygl_closed(void) { cy_raise(CY_E_RUNTIME, NULL, "this OpenGL context has been closed"); }
static CY_COLD void cygl_switch(CyGlContext* x) {
  if (!x->used || x->gone) cygl_closed();
  if (x->thread != cygl_thread()) cy_raise(CY_E_RUNTIME, NULL, "OpenGL can only be used on the thread that created the context");
  if (!cygl_make_current(x)) cy_raise(CY_E_RUNTIME, NULL, "the OpenGL context cannot be made current");
  cygl_mark_current(x);
}

/* The number of a buffer that is deleted can come back as that of a new one, in every context */
CYGL_FN void cygl_forget_buffer(u32 name) {
  for (i32 c = 0; c < CYGL_CONTEXTS; c++) if (cygl_context[c].used) for (i32 i = 0; i < CYGL_STORES; i++) if (cygl_context[c].store[i].name == name) cygl_context[c].store[i].name = ~0u;
}
CYGL_FN void cygl_delete(CyGlContext* x, u32 kind, u32 name, void* sync) { /* the driver gives the numbers of deleted objects to new ones: forget them */
  switch (kind) {
    case CYGL_BUFFER: cygl_forget_buffer(name); gl.DeleteBuffers(1, &name); break;
    case CYGL_TEXTURE: for (i32 i = 0; i < CYGL_UNITS; i++) if (x->unit[i] == name) x->unit[i] = 0; gl.DeleteTextures(1, &name); break;
    case CYGL_SAMPLER: for (i32 i = 0; i < CYGL_UNITS; i++) if (x->sampler[i] == name) x->sampler[i] = 0; gl.DeleteSamplers(1, &name); break;
    case CYGL_RENDERBUFFER: gl.DeleteRenderbuffers(1, &name); break;
    case CYGL_PROGRAM: if (x->program == name) { gl.UseProgram(0); x->program = 0; } gl.DeleteProgram(name); break;
    case CYGL_SYNC: gl.DeleteSync(sync); break;
    case CYGL_VERTEX_ARRAY: if (x->vao == name) x->vao = 0; gl.DeleteVertexArrays(1, &name); break;
    case CYGL_FRAMEBUFFER: if (x->draw == name) x->draw = 0; if (x->read == name) x->read = 0; gl.DeleteFramebuffers(1, &name); break;
    case CYGL_QUERY: gl.DeleteQueries(1, &name); break;
  }
}
static CY_COLD void cygl_sweep(CyGlContext* x) {
  while (x->ndead > 0) {
    CyGlDead d = x->dead[--x->ndead];
    cygl_delete(x, d.kind, d.name, d.sync);
  }
}
/* The number of a context: its place, and above that its serial, so that the number of a closed context does not mean a later one */
#define CYGL_CONTEXT(c) (&cygl_context[(c) & (CYGL_CONTEXTS - 1)])
CY_INLINE i64 cygl_number(const CyGlContext* x) { return (i64)x->serial * CYGL_CONTEXTS + (x - cygl_context); }
/* Every operation begins with this: the context c is current afterwards. */
CY_INLINE CyGlContext* cygl_use(i64 c) {
  CyGlContext* x = CYGL_CONTEXT(c);
  if (CY_UNLIKELY(x->serial != (u32)(c / CYGL_CONTEXTS))) cygl_closed();
#ifdef CY_MT
  if (CY_UNLIKELY(!x->current || x->thread != cygl_thread())) cygl_switch(x);
#else
  if (CY_UNLIKELY(!x->current)) cygl_switch(x);
#endif
  if (CY_UNLIKELY(x->ndead)) cygl_sweep(x);
  return x;
}

/* ------------------------------------------------------------------ errors */

static void CYGL_API cygl_message(u32 source, u32 type, u32 id, u32 severity, i32 len, const char* text, const void* user) {
  (void)source; (void)user; (void)severity;
  if (type != 0x824C || cygl_bad) return; /* not an error, or a consequence of the first one */
  if (len < 0) len = (i32)strlen(text);
  while (len > 0 && (text[len - 1] == '\n' || text[len - 1] == ' ' || !text[len - 1])) len--;
  const char* name = id >= 0x500 && id <= 0x507 ? cygl_error_name(id) : "GL error";
  if (strstr(text, "GL_INVALID") || strstr(text, name)) cygl_say("%.*s", len, text); else cygl_say("%s: %.*s", name, len, text);
  cygl_bad = true;
}
/* Has the driver reported a mistake by itself? Only in a debug context */
CY_INLINE bool cygl_failed(void) { return cygl_bad; }
/* Asks for the errors since the last question. false: cygl_reason() tells which */
CYGL_FN bool cygl_ok(void) {
  const u32 first = gl.GetError();
  for (i32 i = 0; first && i < 32; i++) { const u32 e = gl.GetError(); if (!e || e == 0x507) break; }
  if (cygl_bad) return false;
  if (!first) return true;
  cygl_say("%s", cygl_error_name(first));
  cygl_bad = true;
  return false;
}
/* The text of the last mistake; it is settled now. */
static i64 cygl_here(void);
CYGL_FN CyR cygl_reason(void) {
  cygl_bad = false;
  if (cygl_loaded && cygl_here() >= 0) for (i32 i = 0; i < 32; i++) { const u32 e = gl.GetError(); if (!e || e == 0x507) break; }
  return cy_r(cy_str_new_lossy(cygl_text, (i64)strnlen(cygl_text, sizeof cygl_text)));
}
/* Before an operation whose own errors matter: older ones are dropped. */
CYGL_FN void cygl_clean(i64 c) {
  cygl_use(c);
  for (i32 i = 0; i < 32; i++) { const u32 e = gl.GetError(); if (!e || e == 0x507) break; }
  cygl_bad = false;
}
/* For ctx.error: the name of the last error */
CYGL_FN CyR cygl_last_error(i64 c) {
  cygl_use(c);
  u32 e = gl.GetError();
  if (cygl_bad && !e) e = 0x502;
  cygl_bad = false;
  return cy_r(cy_str_z(cygl_error_name(e)));
}

/* ------------------------------------------------------------------ objects of the card that belong to an object of the program */

typedef struct CyGlOwned {
  CyHandle h;
  u32 kind, name;
  i32 context;
  u32 serial;
  void* sync;
  u8* map;
  i64 size;
  bool shadow;           /* map is ordinary memory, see cygl_map(); what changes from lo to hi has to go to the card */
  i64 lo, hi;
} CyGlOwned;
static void cygl_shadow_gone(CyGlOwned* o);

/* Who can delete it: the context that made it, or for shared things any other of the group, best the one that is current. NULL: it is gone already */
CYGL_FN CyGlContext* cygl_heir(const CyGlOwned* o) {
  CyGlContext *x = &cygl_context[o->context], *any = NULL;
  const bool mine = x->used && !x->gone && x->serial == o->serial;
  if (o->kind >= CYGL_VERTEX_ARRAY || (mine && x->current)) return mine ? x : NULL;
  if (x->serial != o->serial) return NULL; /* its place was taken: the group may live on, but nobody knows which */
  for (i32 i = 0; i < CYGL_CONTEXTS; i++) {
    CyGlContext* y = &cygl_context[i];
    if (!y->used || y->gone || y->group != x->group || y->thread != x->thread) continue;
    if (y->current) return y;
    any = y;
  }
  return any;
}
static void cygl_owner_gone(void* cell) { /* called by the collector: only takes a note */
  CyGlOwned* o = cell;
  if (o->shadow) cygl_shadow_gone(o);
  CyGlContext* x = cygl_heir(o);
  if (!x) return;
  if (x->ndead == x->cdead) {
    const i32 n = x->cdead ? x->cdead * 2 : 64;
    CyGlDead* d = realloc(x->dead, (size_t)n * sizeof *d);
    if (!d) return; /* the object stays on the card until the context is closed */
    x->dead = d;
    x->cdead = n;
  }
  x->dead[x->ndead++] = (CyGlDead){ o->kind, o->name, o->sync };
}
/* A cell that deletes the object when nobody needs it any more. bytes: its size on the card, so that the collector knows what is at stake */
CYGL_FN void* cygl_own(i64 c, i64 kind, i64 name, i64 bytes) {
  cy_gc_external((size_t)(bytes < 0 ? 0 : bytes > (i64)1 << 26 ? (i64)1 << 26 : bytes));
  CyGlOwned* o = cy_handle(sizeof *o, cygl_owner_gone);
  o->kind = (u32)kind;
  o->name = (u32)name;
  o->context = (i32)(c & (CYGL_CONTEXTS - 1));
  o->serial = CYGL_CONTEXT(c)->serial;
  return o;
}
CY_INLINE i64 cygl_name(const void* cell) { return ((const CyGlOwned*)cell)->name; }
/* Deletes the object now; harmless when repeated */
CYGL_FN void cygl_release(void* cell) {
  CyGlOwned* o = cell;
  if (!o->h.free) return;
  o->h.free = 0;
  if (o->shadow) cygl_shadow_gone(o);
  o->map = NULL;
  CyGlContext* x = cygl_heir(o);
  if (!x) return;
  cygl_use(cygl_number(x));
  cygl_delete(x, o->kind, o->name, o->sync);
}
CYGL_FN bool cygl_alive(const void* cell) {
  const CyGlOwned* o = cell;
  const CyGlContext* x = &cygl_context[o->context];
  return o->h.free && x->used && !x->gone && x->serial == o->serial;
}

#include "glold.h"

/* ------------------------------------------------------------------ opening and closing */

CYGL_FN bool cygl_load(void) {
#define CYGL_GET(name, result, params) gl.name = (void*)cygl_proc("gl" #name);
  CYGL_NEEDED(CYGL_GET)
  CYGL_OPTIONAL(CYGL_GET)
#undef CYGL_GET
  if (!gl.MultiDrawArraysIndirectCount) gl.MultiDrawArraysIndirectCount = (void*)cygl_proc("glMultiDrawArraysIndirectCountARB");
  if (!gl.MultiDrawElementsIndirectCount) gl.MultiDrawElementsIndirectCount = (void*)cygl_proc("glMultiDrawElementsIndirectCountARB");
  if (!gl.GetGraphicsResetStatus) gl.GetGraphicsResetStatus = (void*)cygl_proc("glGetGraphicsResetStatusARB");
  if (!gl.ReadnPixels) gl.ReadnPixels = (void*)cygl_proc("glReadnPixelsARB");
  const char *missing = NULL, *v = gl.GetString ? gl.GetString(0x1F02) : NULL;
  if (gl.GetIntegerv && gl.GetStringi && gl.GetString) cyold_replace(); else missing = "glGetStringi";
#define CYGL_GET(name, result, params) if (!gl.name && !missing) missing = "gl" #name;
  CYGL_NEEDED(CYGL_GET)
#undef CYGL_GET
  if (missing || cyold.version < 330) cygl_say("OpenGL 3.3 is needed, this driver offers %s%s%s%s", v ? v : "an older version", missing ? " (" : "", missing ? missing : "", missing ? " is missing)" : "");
  return !missing && cyold.version >= 330;
}
/* A place for the context that is current. group 0: a new one. -1 when there are too many or the driver is too old */
CYGL_FN i64 cygl_adopt(void* dc, void* rc, void* window, bool own, u32 group) {
  if (!cygl_loaded && !cygl_load()) return -1;
  cygl_loaded = true;
  i64 c = 0;
  while (c < CYGL_CONTEXTS && cygl_context[c].used && !cygl_context[c].gone) c++;
  if (c == CYGL_CONTEXTS) { cygl_say("too many OpenGL contexts are open"); return -1; }
  CyGlContext *x = &cygl_context[c], old = *x;
  *x = (CyGlContext){ .used = true, .own = own, .dc = dc, .rc = rc, .window = window, .thread = cygl_thread(), .serial = cygl_count(&cygl_serial),
                      .group = group ? group : cygl_count(&cygl_groups), .dead = old.dead, .cdead = old.cdead, .arg = old.arg, .cargs = old.cargs };
  memset(&x->program, 0xFF, sizeof x->program * 4);
  memset(x->unit, 0xFF, sizeof x->unit);
  memset(x->sampler, 0xFF, sizeof x->sampler);
  memset(x->store, 0xFF, sizeof x->store);
  if (!x->arg) { x->arg = malloc(64 * sizeof *x->arg); x->cargs = x->arg ? 64 : 0; }
  i32 major = 0, minor = 0, flags = 0;
  gl.GetIntegerv(0x821B, &major);
  gl.GetIntegerv(0x821C, &minor);
  gl.GetIntegerv(0x821E, &flags);
  x->version = major * 100 + minor * 10;
  if (x->version > cyold.version) x->version = cyold.version;
  x->debug = flags & 2;
  x->robust = flags & 4;
  if (x->debug) {
    gl.Enable(0x92E0); /* DEBUG_OUTPUT, and _SYNCHRONOUS: inside of the call that is wrong */
    gl.Enable(0x8242);
    gl.DebugMessageCallback((void*)cygl_message, NULL);
    gl.DebugMessageControl(0x1100, 0x1100, 0x1100, 0, NULL, 0);  /* everything off... */
    gl.DebugMessageControl(0x1100, 0x824C, 0x1100, 0, NULL, 1);  /* ...but errors */
  }
  gl.PixelStorei(0x0CF5, 1); /* rows of pictures lie close together unless a call says otherwise */
  gl.PixelStorei(0x0D05, 1);
  gl.Enable(0x884F);         /* cube maps without seams */
  i32 units = 0;
  gl.GetIntegerv(0x8B4D, &units);
  x->spare = units > 0 ? (u32)units - 1 : 0;
  gl.ActiveTexture(0x84C0 + x->spare);
  cygl_mark_current(x);
  for (i32 i = 0; i < 32 && gl.GetError(); i++) {}
  cygl_bad = false;
  return cygl_number(x);
}
/* Is this program compiled for finding mistakes? The variable CYPRA_GL_DEBUG of the environment (0 or 1) has the last word */
CYGL_FN bool cygl_debugging(void) {
  const char* e = cy_getenv("CYPRA_GL_DEBUG");
  if (e && *e) return *e != '0';
#ifdef __OPTIMIZE__
  return false;
#else
  return true;
#endif
}
/* The context that is current on this thread, whoever made it; -1 when there is none */
CYGL_FN i64 cygl_attach(void) {
  void *dc, *rc;
  if (!cygl_current(&dc, &rc)) { cygl_say("there is no OpenGL context on this thread"); return -1; }
  for (i64 c = 0; c < CYGL_CONTEXTS; c++) {
    CyGlContext* x = &cygl_context[c];
    if (!x->used || x->gone || x->rc != rc) continue;
    x->dc = dc;
    cygl_mark_current(x);
    return cygl_number(x);
  }
  return cygl_adopt(dc, rc, NULL, false, 0);
}
/* A context of its own, without a visible window. version 0: the best there is. share: number of a context whose buffers, textures and programs it can use, or -1 */
CYGL_FN i64 cygl_open(i64 version, bool debug, i64 share) {
  CyGlContext t = { 0 };
  if (share >= 0) cygl_use(share);
  if (!cygl_hidden(&t, (i32)version, debug, share >= 0 ? CYGL_CONTEXT(share) : NULL)) return -1;
  return cygl_adopt(t.dc, t.rc, t.window, true, share >= 0 ? CYGL_CONTEXT(share)->group : 0);
}
/* The one that is current on this thread as a number, or -1 */
CYGL_FN i64 cygl_here(void) {
  const u32 me = cygl_thread();
  if (cygl_last->current && cygl_last->thread == me && !cygl_last->gone) return cygl_number(cygl_last);
  for (i64 c = 0; c < CYGL_CONTEXTS; c++) if (cygl_context[c].used && !cygl_context[c].gone && cygl_context[c].current && cygl_context[c].thread == me) { cygl_last_number = (i32)c; return cygl_number(cygl_last); }
  return -1;
}
static __attribute__((noinline)) bool cygl_ready_slow(void) { return cygl_here() >= 0 || cygl_attach() >= 0 || cygl_open(0, cygl_debugging(), -1) >= 0; }
/* For modules that compute: makes sure that a context is current on this thread, the one that is or a new one without a window. false: see
   cygl_reason(). Cheap enough to be called before every operation. */
CY_INLINE bool cygl_ready(void) {
  CyGlContext* x = cygl_last;
  if (CY_UNLIKELY(!x->current || x->gone || x->thread != cygl_thread())) { if (!cygl_ready_slow()) return false; x = cygl_last; }
  if (CY_UNLIKELY(x->ndead)) cygl_sweep(x);
  return true;
}
CYGL_FN void cygl_close(i64 c) {
  CyGlContext* x = CYGL_CONTEXT(c);
  if (!x->used || x->gone || cygl_number(x) != c) return;
  if (x->own) cygl_destroy(x);
  x->gone = true;
  x->current = false;
  x->ndead = 0;
}
/* The window with this context is about to be closed */
CYGL_FN void cygl_lost(void* rc) { for (i64 c = 0; c < CYGL_CONTEXTS; c++) if (cygl_context[c].used && cygl_context[c].rc == rc) cygl_close(cygl_number(&cygl_context[c])); }
CYGL_FN bool cygl_is_open(i64 c) { const CyGlContext* x = CYGL_CONTEXT(c); return x->used && !x->gone && cygl_number(x) == c; }
CYGL_FN i64 cygl_version(i64 c) { return CYGL_CONTEXT(c)->version; }
CYGL_FN bool cygl_is_debug(i64 c) { return CYGL_CONTEXT(c)->debug; }
CYGL_FN bool cygl_is_robust(i64 c) { return CYGL_CONTEXT(c)->robust; }
/* Has the card been reset, for example because a shader ran for too long? Everything on it is lost then. */
CYGL_FN bool cygl_was_reset(void) { return gl.GetGraphicsResetStatus && gl.GetGraphicsResetStatus() != 0; }
/* Somebody else has made OpenGL calls: nothing is known about what is bound */
CYGL_FN void cygl_changed(i64 c) {
  CyGlContext* x = cygl_use(c);
  memset(&x->program, 0xFF, sizeof x->program * 4);
  memset(x->unit, 0xFF, sizeof x->unit);
  memset(x->sampler, 0xFF, sizeof x->sampler);
  memset(x->store, 0xFF, sizeof x->store);
}
CYGL_FN CyR cygl_string(i64 c, i64 name, i64 i) { cygl_use(c); return cy_r(cy_str_z(i < 0 ? gl.GetString((u32)name) : gl.GetStringi((u32)name, (u32)i))); }
CYGL_FN i64 cygl_int(i64 c, i64 name, i64 i) { i32 v[16] = { 0 }; cygl_use(c); gl.GetIntegerv((u32)name, v); return v[i & 15]; }
CYGL_FN i64 cygl_int_at(i64 c, i64 name, i64 i, i64 k) { i32 v[4] = { 0 }; cygl_use(c); gl.GetIntegeri_v((u32)name, (u32)i, v); return v[k & 3]; }
CYGL_FN i64 cygl_int64(i64 c, i64 name) { i64 v = 0; cygl_use(c); gl.GetInteger64v((u32)name, &v); return v; }
CYGL_FN f64 cygl_float(i64 c, i64 name, i64 i) { f32 v[16] = { 0 }; cygl_use(c); gl.GetFloatv((u32)name, v); return v[i & 15]; }
/* Names for the tools that show what a program does on the card */
CYGL_FN void cygl_label(i64 c, i64 kind, i64 name, CyS text) { cygl_use(c); gl.ObjectLabel((u32)kind, (u32)name, (i32)(cy_s_size(text) < 200 ? cy_s_size(text) : 200), CY_S_DATA(text)); }
CYGL_FN void cygl_push_group(i64 c, CyS text) { cygl_use(c); gl.PushDebugGroup(0x824A, 0, (i32)(cy_s_size(text) < 200 ? cy_s_size(text) : 200), CY_S_DATA(text)); }
CYGL_FN void cygl_pop_group(i64 c) { cygl_use(c); gl.PopDebugGroup(); }

/* ------------------------------------------------------------------ state */

CYGL_FN void cygl_enable(i64 c, i64 what, bool on) { cygl_use(c); if (on) gl.Enable((u32)what); else gl.Disable((u32)what); }
CYGL_FN void cygl_enable_at(i64 c, i64 what, i64 i, bool on) { cygl_use(c); if (on) gl.Enablei((u32)what, (u32)i); else gl.Disablei((u32)what, (u32)i); }
CYGL_FN bool cygl_is_enabled(i64 c, i64 what) { cygl_use(c); return gl.IsEnabled((u32)what); }
/* i < 0: for all colour targets */
CYGL_FN void cygl_blend_func(i64 c, i64 i, i64 a, i64 b, i64 a2, i64 b2) {
  cygl_use(c);
  if (i < 0) gl.BlendFuncSeparate((u32)a, (u32)b, (u32)a2, (u32)b2); else gl.BlendFuncSeparatei((u32)i, (u32)a, (u32)b, (u32)a2, (u32)b2);
}
CYGL_FN void cygl_blend_equation(i64 c, i64 i, i64 a, i64 b) {
  cygl_use(c);
  if (i < 0) gl.BlendEquationSeparate((u32)a, (u32)b); else gl.BlendEquationSeparatei((u32)i, (u32)a, (u32)b);
}
CYGL_FN void cygl_blend_color(i64 c, f64 r, f64 g, f64 b, f64 a) { cygl_use(c); gl.BlendColor((f32)r, (f32)g, (f32)b, (f32)a); }
/* Settings that are one number; moderngl.cyp uses the same numbers for them */
enum { CYGL_DEPTH_FUNC, CYGL_CULL_FACE, CYGL_FRONT_FACE, CYGL_POLYGON_MODE, CYGL_PATCH_VERTICES, CYGL_PROVOKING_VERTEX, CYGL_RESTART_INDEX, CYGL_STENCIL_MASK, CYGL_DEPTH_MASK };
CYGL_FN void cygl_set(i64 c, i64 what, i64 v) {
  cygl_use(c);
  switch (what) {
    case CYGL_DEPTH_FUNC: gl.DepthFunc((u32)v); break;
    case CYGL_CULL_FACE: gl.CullFace((u32)v); break;
    case CYGL_FRONT_FACE: gl.FrontFace((u32)v); break;
    case CYGL_POLYGON_MODE: gl.PolygonMode(0x0408, (u32)v); break;
    case CYGL_PATCH_VERTICES: gl.PatchParameteri(0x8E72, (i32)v); break;
    case CYGL_PROVOKING_VERTEX: gl.ProvokingVertex((u32)v); break;
    case CYGL_RESTART_INDEX: gl.PrimitiveRestartIndex((u32)v); break;
    case CYGL_STENCIL_MASK: gl.StencilMask((u32)v); break;
    case CYGL_DEPTH_MASK: gl.DepthMask(v != 0); break;
  }
}
CYGL_FN void cygl_line_width(i64 c, f64 v) { cygl_use(c); gl.LineWidth((f32)v); }
CYGL_FN void cygl_point_size(i64 c, f64 v) { cygl_use(c); gl.PointSize((f32)v); }
CYGL_FN void cygl_polygon_offset(i64 c, f64 factor, f64 units) { cygl_use(c); gl.PolygonOffset((f32)factor, (f32)units); }
CYGL_FN void cygl_clip_control(i64 c, i64 origin, i64 depth) { cygl_use(c); gl.ClipControl((u32)origin, (u32)depth); }
CYGL_FN void cygl_stencil(i64 c, i64 face, i64 func, i64 ref, i64 mask, i64 fail, i64 zfail, i64 pass) {
  cygl_use(c);
  gl.StencilFuncSeparate((u32)face, (u32)func, (i32)ref, (u32)mask);
  gl.StencilOpSeparate((u32)face, (u32)fail, (u32)zfail, (u32)pass);
}
CYGL_FN void cygl_viewport(i64 c, i64 x, i64 y, i64 w, i64 h) { cygl_use(c); gl.Viewport((i32)x, (i32)y, (i32)w, (i32)h); }
CYGL_FN void cygl_scissor(i64 c, i64 x, i64 y, i64 w, i64 h) { cygl_use(c); gl.Scissor((i32)x, (i32)y, (i32)w, (i32)h); }
CYGL_FN void cygl_color_mask(i64 c, i64 i, bool r, bool g, bool b, bool a) { cygl_use(c); gl.ColorMaski((u32)i, r, g, b, a); }
CYGL_FN void cygl_finish(i64 c) { cygl_use(c); gl.Finish(); }
CYGL_FN void cygl_flush(i64 c) { cygl_use(c); gl.Flush(); }
CYGL_FN void cygl_barrier(i64 c, i64 bits, bool region) { cygl_use(c); if (region) gl.MemoryBarrierByRegion((u32)bits); else gl.MemoryBarrier((u32)bits); }

/* Binding, only where something changes. x: the result of cygl_use() */
CY_INLINE void cygl_bind_program(CyGlContext* x, u32 name) { if (x->program != name) { gl.UseProgram(name); x->program = name; } }
CY_INLINE void cygl_bind_vertex_array(CyGlContext* x, u32 name) { if (x->vao != name) { gl.BindVertexArray(name); x->vao = name; } }
CY_INLINE void cygl_bind_draw(CyGlContext* x, u32 name) { if (x->draw != name) { gl.BindFramebuffer(0x8CA9, name); x->draw = name; } }
CY_INLINE void cygl_bind_read(CyGlContext* x, u32 name) { if (x->read != name) { gl.BindFramebuffer(0x8CA8, name); x->read = name; } }
CY_INLINE void cygl_bind_texture(CyGlContext* x, u32 unit, u32 name) {
  if (unit < CYGL_UNITS) { if (x->unit[unit] == name) return; x->unit[unit] = name; }
  gl.BindTextureUnit(unit, name);
}
CY_INLINE void cygl_bind_sampler(CyGlContext* x, u32 unit, u32 name) {
  if (unit < CYGL_UNITS) { if (x->sampler[unit] == name) return; x->sampler[unit] = name; }
  gl.BindSampler(unit, name);
}

CY_INLINE void cygl_bind_store(CyGlContext* x, u32 slot, u32 name, i64 at, i64 size) {
  if (slot < CYGL_STORES) {
    if (x->store[slot].name == name && x->store[slot].at == at && x->store[slot].size == size) return;
    x->store[slot].name = name;
    x->store[slot].at = at;
    x->store[slot].size = size;
  }
  gl.BindBufferRange(0x90D2, slot, name, at, size);
}

/* ------------------------------------------------------------------ buffers */

/* A list of numbers from byte `from` on; from < 0: nothing */
#define CYGL_AT(p, from) ((p) && (from) >= 0 ? (void*)((char*)(p) + (from)) : NULL)

/* Shadows of buffers that cannot be mapped, see cygl_map() */
CY_ONE struct { i32 lock, n, room; CyGlOwned** cell; } cygl_shadows; /* the changed ones */
static void cygl_shadow_lock(void) { while (__atomic_exchange_n(&cygl_shadows.lock, 1, __ATOMIC_ACQUIRE)) {} }
static void cygl_shadow_unlock(void) { __atomic_store_n(&cygl_shadows.lock, 0, __ATOMIC_RELEASE); }
static __attribute__((noinline, unused)) void cygl_shadows_out(void) {
  cygl_shadow_lock();
  for (i32 i = 0; i < cygl_shadows.n; i++) {
    CyGlOwned* o = cygl_shadows.cell[i];
    if (o->map && o->hi > o->lo && cygl_alive(o)) gl.NamedBufferSubData(o->name, o->lo, o->hi - o->lo, o->map + o->lo);
    o->lo = o->hi = 0;
  }
  __atomic_store_n(&cygl_shadows.n, 0, __ATOMIC_RELEASE);
  cygl_shadow_unlock();
}
/* In front of every command that lets the card read buffers */
CY_INLINE void cygl_ready_buffers(void) { if (CY_UNLIKELY(__atomic_load_n(&cygl_shadows.n, __ATOMIC_ACQUIRE))) cygl_shadows_out(); }
static __attribute__((noinline, unused)) void cygl_shadow_changed(CyGlOwned* o, i64 at, i64 n) {
  cygl_shadow_lock();
  if (o->hi > o->lo) { if (at < o->lo) o->lo = at; if (at + n > o->hi) o->hi = at + n; }
  else {
    if (cygl_shadows.n == cygl_shadows.room) { /* (this may be a thread without the context, so it cannot send what is there) */
      const i32 room = cygl_shadows.room ? cygl_shadows.room * 2 : 64;
      CyGlOwned** cell = realloc(cygl_shadows.cell, (size_t)room * sizeof *cell);
      if (!cell) { cygl_shadow_unlock(); cy_raise(CY_E_MEMORY, NULL, "out of memory"); }
      cygl_shadows.cell = cell;
      cygl_shadows.room = room;
    }
    o->lo = at;
    o->hi = at + n;
    cygl_shadows.cell[cygl_shadows.n] = o;
    __atomic_store_n(&cygl_shadows.n, cygl_shadows.n + 1, __ATOMIC_RELEASE);
  }
  cygl_shadow_unlock();
}
static void cygl_shadow_gone(CyGlOwned* o) {
  cygl_shadow_lock();
  for (i32 i = 0; i < cygl_shadows.n; i++) if (cygl_shadows.cell[i] == o) { cygl_shadows.cell[i] = cygl_shadows.cell[cygl_shadows.n - 1]; __atomic_store_n(&cygl_shadows.n, cygl_shadows.n - 1, __ATOMIC_RELEASE); break; }
  cygl_shadow_unlock();
  free(o->map);
  o->map = NULL;
  o->shadow = false;
}

/* use: 0 rarely changed, 1 often changed, 2 fixed: only the card changes it, 3 fixed size but writable, 4 fixed size and mapped for as long as it lives */
CYGL_FN i64 cygl_buffer(i64 c, i64 size, void* data, i64 from, i64 use) {
  u32 b = 0;
  cygl_clean(c);
  gl.CreateBuffers(1, &b);
  const void* p = CYGL_AT(data, from);
  if (use < 2) gl.NamedBufferData(b, size, p, use ? 0x88E8 : 0x88E4);
  else gl.NamedBufferStorage(b, size, p, use == 2 ? 0 : use == 3 ? 0x0100 : 0x0100 | 0x02 | 0x01 | 0x40 | 0x80);
  return b;
}
CYGL_FN void cygl_buffer_orphan(i64 c, i64 b, i64 size, bool often) { cygl_use(c); cygl_forget_buffer((u32)b); gl.NamedBufferData((u32)b, size, NULL, often ? 0x88E8 : 0x88E4); }
CYGL_FN void cygl_buffer_write(i64 c, i64 b, i64 at, void* data, i64 from, i64 n) { cygl_use(c); if (n > 0) gl.NamedBufferSubData((u32)b, at, n, CYGL_AT(data, from)); }
CYGL_FN void cygl_buffer_read(i64 c, i64 b, i64 at, void* data, i64 from, i64 n) { cygl_use(c); cygl_ready_buffers(); if (n > 0) gl.GetNamedBufferSubData((u32)b, at, n, CYGL_AT(data, from)); }
CYGL_FN void cygl_buffer_copy(i64 c, i64 to, i64 to_at, i64 b, i64 at, i64 n) { cygl_use(c); cygl_ready_buffers(); if (n > 0) gl.CopyNamedBufferSubData((u32)b, (u32)to, at, to_at, n); }
/* Fills a range with a pattern of 1, 2, 4, 8, 12 or 16 bytes (at and n are multiples of that), or with zeros when it is NULL */
CYGL_FN void cygl_buffer_clear(i64 c, i64 b, i64 at, i64 n, void* pattern, i64 size) {
  cygl_use(c);
  if (n <= 0) return;
  u32 internal = 0x8232, format = 0x8D94, type = 0x1401;                    /* R8UI, RED_INTEGER, UNSIGNED_BYTE */
  switch (size) {
    case 2: internal = 0x8234; type = 0x1403; break;                        /* R16UI */
    case 4: internal = 0x8236; type = 0x1405; break;                        /* R32UI */
    case 8: internal = 0x823C; format = 0x8228; type = 0x1405; break;       /* RG32UI */
    case 12: internal = 0x8D71; format = 0x8D98; type = 0x1405; break;      /* RGB32UI */
    case 16: internal = 0x8D70; format = 0x8D99; type = 0x1405; break;      /* RGBA32UI */
  }
  gl.ClearNamedBufferSubData((u32)b, internal, at, n, format, type, pattern);
}
CYGL_FN void cygl_buffer_bind(i64 c, i64 target, i64 index, i64 b, i64 at, i64 n) {
  CyGlContext* x = cygl_use(c);
  if (target == 0x90D2) cygl_bind_store(x, (u32)index, (u32)b, at, n); else gl.BindBufferRange((u32)target, (u32)index, (u32)b, at, n);
}
CYGL_FN void cygl_buffer_unbind(i64 c, i64 target, i64 index) {
  CyGlContext* x = cygl_use(c);
  if (target == 0x90D2 && index < CYGL_STORES) x->store[index].name = ~0u;
  gl.BindBufferBase((u32)target, (u32)index, 0);
}
CYGL_FN i64 cygl_buffer_size(i64 c, i64 b) { i64 v = 0; cygl_use(c); gl.GetNamedBufferParameteri64v((u32)b, 0x8764, &v); return v; }

/* A mapped buffer: its memory is visible to the processor for as long as it lives. The address stays in the cell. Drivers before OpenGL 4.4 cannot do that: then it is
   ordinary memory, a shadow, and what has changed goes to the card before the next command that could read it. */
CYGL_FN bool cygl_map(i64 c, void* cell, i64 size) {
  CyGlOwned* o = cell;
  cygl_use(c);
  o->map = gl.MapNamedBufferRange(o->name, 0, size, 0x02 | 0x01 | 0x40 | 0x80); /* write, read, persistent, coherent */
  if (!o->map && !cyold.storage) {
    o->map = calloc((size_t)(size > 0 ? size : 1), 1);
    o->shadow = o->map != NULL;
    if (o->map && size > 0) gl.GetNamedBufferSubData(o->name, 0, size, o->map);
  }
  o->size = o->map ? size : 0;
  return o->map != NULL;
}
static CY_COLD CY_NORET void cygl_map_outside(const CyGlOwned* o, i64 at, i64 n) {
  if (!o->map || !cygl_alive(o)) cy_raise(CY_E_RUNTIME, NULL, "the buffer has been released");
  cy_raise(CY_E_INDEX, NULL, "%lld bytes at %lld are not inside of a buffer of %lld bytes", (long long)n, (long long)at, (long long)o->size);
}
/* The memory of n bytes from `at` on; checked, so it may be called with any numbers, and on any thread that has the cell */
CY_INLINE u8* cygl_mapped(const void* cell, i64 at, i64 n) {
  const CyGlOwned* o = cell;
  const CyGlContext* x = &cygl_context[o->context];
  if (CY_UNLIKELY(at < 0 || n < 0 || n > o->size || at > o->size - n || !o->map || x->serial != o->serial || x->gone)) cygl_map_outside(o, at, n);
  return o->map + at;
}
CY_INLINE u8* cygl_mapped_out(void* cell, i64 at, i64 n) { /* for writing */
  u8* p = cygl_mapped(cell, at, n);
  if (CY_UNLIKELY(((CyGlOwned*)cell)->shadow)) cygl_shadow_changed(cell, at, n);
  return p;
}
CY_INLINE void cygl_map_write(void* cell, i64 at, void* data, i64 from, i64 n) { if (n > 0) memcpy(cygl_mapped_out(cell, at, n), (char*)data + from, (size_t)n); }
CY_INLINE void cygl_map_read(void* cell, i64 at, void* data, i64 from, i64 n) { if (n > 0) memcpy((char*)data + from, cygl_mapped(cell, at, n), (size_t)n); }
CY_INLINE void cygl_map_u32(void* cell, i64 at, u32 v) { memcpy(cygl_mapped_out(cell, at, 4), &v, 4); }
CY_INLINE void cygl_map_f32(void* cell, i64 at, f32 v) { memcpy(cygl_mapped_out(cell, at, 4), &v, 4); }

/* ------------------------------------------------------------------ vertex arrays and drawing */

CYGL_FN i64 cygl_vertex_array(i64 c) { u32 v = 0; cygl_clean(c); gl.CreateVertexArrays(1, &v); return v; }
CYGL_FN void cygl_vertex_buffer(i64 c, i64 v, i64 slot, i64 b, i64 at, i64 stride, i64 divisor) {
  cygl_use(c);
  gl.VertexArrayVertexBuffer((u32)v, (u32)slot, (u32)b, at, (i32)stride);
  gl.VertexArrayBindingDivisor((u32)v, (u32)slot, (u32)divisor);
}
/* kind: 0 float, 1 a whole number that arrives as 0 to 1, 2 int or uint, 3 double */
CYGL_FN void cygl_vertex_attribute(i64 c, i64 v, i64 location, i64 slot, i64 count, i64 type, i64 kind, i64 at) {
  cygl_use(c);
  if (kind == 2) gl.VertexArrayAttribIFormat((u32)v, (u32)location, (i32)count, (u32)type, (u32)at);
  else if (kind == 3) gl.VertexArrayAttribLFormat((u32)v, (u32)location, (i32)count, (u32)type, (u32)at);
  else gl.VertexArrayAttribFormat((u32)v, (u32)location, (i32)count, (u32)type, kind == 1, (u32)at);
  gl.VertexArrayAttribBinding((u32)v, (u32)location, (u32)slot);
  gl.EnableVertexArrayAttrib((u32)v, (u32)location);
}
CYGL_FN void cygl_index_buffer(i64 c, i64 v, i64 b) { cygl_use(c); gl.VertexArrayElementBuffer((u32)v, (u32)b); }

/* type: that of the indices, or 0 without */
CYGL_FN void cygl_draw(i64 c, i64 program, i64 v, i64 mode, i64 type, i64 first, i64 count, i64 instances, i64 base_vertex, i64 base_instance) {
  CyGlContext* x = cygl_use(c);
  cygl_bind_program(x, (u32)program);
  cygl_bind_vertex_array(x, (u32)v);
  cygl_ready_buffers();
  if (!type) gl.DrawArraysInstancedBaseInstance((u32)mode, (i32)first, (i32)count, (i32)instances, (u32)base_instance);
  else {
    const i64 size = type == 0x1405 ? 4 : type == 0x1403 ? 2 : 1;
    gl.DrawElementsInstancedBaseVertexBaseInstance((u32)mode, (i32)count, (u32)type, (const void*)(intptr_t)(first * size), (i32)instances, (i32)base_vertex, (u32)base_instance);
  }
}
/* `count` commands from the buffer b, `stride` bytes apart. With counts > 0 the number of commands stands in that buffer, and `count` is the most */
CYGL_FN void cygl_draw_indirect(i64 c, i64 program, i64 v, i64 mode, i64 type, i64 b, i64 at, i64 count, i64 stride, i64 counts, i64 counts_at) {
  CyGlContext* x = cygl_use(c);
  const void* p = (const void*)(intptr_t)at;
  cygl_bind_program(x, (u32)program);
  cygl_bind_vertex_array(x, (u32)v);
  cygl_ready_buffers();
  if (counts > 0 && !(gl.MultiDrawArraysIndirectCount && gl.MultiDrawElementsIndirectCount)) { /* before 4.6: the processor fetches the number, which waits for the card */
    u32 k = 0;
    gl.MemoryBarrier(0x200);
    gl.GetNamedBufferSubData((u32)counts, counts_at, 4, &k);
    if (k < (u64)count) count = k;
    counts = 0;
  }
  gl.BindBuffer(cyold.indirect ? 0x8F3F : 0x8F36, (u32)b);
  if (counts > 0) {
    gl.BindBuffer(0x80EE, (u32)counts);
    gl.MemoryBarrier(0x40); /* a driver of AMD otherwise reads the count before the data of a new buffer has arrived */
    if (type) gl.MultiDrawElementsIndirectCount((u32)mode, (u32)type, p, counts_at, (i32)count, (i32)stride);
    else gl.MultiDrawArraysIndirectCount((u32)mode, p, counts_at, (i32)count, (i32)stride);
  } else if (type) gl.MultiDrawElementsIndirect((u32)mode, (u32)type, p, (i32)count, (i32)stride);
  else gl.MultiDrawArraysIndirect((u32)mode, p, (i32)count, (i32)stride);
}
CYGL_FN bool cygl_has_counts(void) { return gl.MultiDrawArraysIndirectCount && gl.MultiDrawElementsIndirectCount; }
/* What the last stage before the rasteriser writes goes into buffers; without_drawing switches the rasteriser off */
CYGL_FN void cygl_feedback_begin(i64 c, i64 program, i64 mode, bool without_drawing) {
  CyGlContext* x = cygl_use(c);
  cygl_bind_program(x, (u32)program);
  if (without_drawing) gl.Enable(0x8C89);
  gl.BeginTransformFeedback((u32)mode);
}
CYGL_FN void cygl_feedback_end(i64 c) { cygl_use(c); gl.EndTransformFeedback(); gl.Disable(0x8C89); }

CYGL_FN void cygl_dispatch(i64 c, i64 program, i64 gx, i64 gy, i64 gz) { CyGlContext* x = cygl_use(c); cygl_bind_program(x, (u32)program); cygl_ready_buffers(); gl.DispatchCompute((u32)gx, (u32)gy, (u32)gz); }
CYGL_FN void cygl_dispatch_indirect(i64 c, i64 program, i64 b, i64 at) {
  CyGlContext* x = cygl_use(c);
  cygl_bind_program(x, (u32)program);
  cygl_ready_buffers();
  gl.BindBuffer(0x90EE, (u32)b);
  gl.DispatchComputeIndirect(at);
}

/* ------------------------------------------------------------------ programs */

/* Translates one shader. 0: cygl_reason() is the log of the driver */
CYGL_FN i64 cygl_shader(i64 c, i64 kind, CyS source) {
  i32 ok = 0, n = 0, len = (i32)cy_s_size(source), asked = 0, has = 0;
  i64 size = 0;
  const char* p = CY_S_DATA(source);
  cygl_clean(c);
  const u32 s = gl.CreateShader((u32)kind);
  if (!s) {
    const char* v = gl.GetString(0x1F02);
    cygl_clean(c);
    cygl_say("%s need OpenGL %s, this driver offers %s", kind == 0x91B9 ? "compute shaders" : kind == 0x8E88 || kind == 0x8E87 ? "tessellation shaders" : "shaders of this kind", kind == 0x91B9 ? "4.3" : "4.0", v ? v : "less");
    return 0;
  }
  if (cyold_requires(p, len)) { gl.DeleteShader(s); return 0; }
  char* other = cyold_shader(p, len, &size, &asked, &has);
  if (other) { p = other; len = (i32)size; }
  gl.ShaderSource(s, 1, &p, &len);
  gl.CompileShader(s);
  gl.GetShaderiv(s, 0x8B81, &ok);
  free(other);
  if (ok) return s;
  cygl_text[0] = 0;
  gl.GetShaderInfoLog(s, sizeof cygl_text - 128, &n, cygl_text);
  if (other) { n = (i32)strlen(cygl_text); snprintf(cygl_text + n, sizeof cygl_text - (size_t)n, "%sthe shader is written for GLSL %d.%d, this driver knows %d.%d", n && cygl_text[n - 1] != '\n' ? "\n" : "", asked / 100, asked % 100, has / 100, has % 100); }
  gl.DeleteShader(s);
  return 0;
}
CYGL_FN void cygl_shader_delete(i64 c, i64 s) { cygl_use(c); gl.DeleteShader((u32)s); }
/* Links shaders. outputs: names for the feedback, all into one buffer or each into its own; targets: names of the colours of the fragment shader */
CYGL_FN i64 cygl_link(i64 c, i64* shaders, i64 n, CyListStr* outputs, bool one, CyListStr* targets) {
  i32 ok = 0, len = 0;
  const char* names[64];
  cygl_clean(c);
  const u32 p = gl.CreateProgram();
  if (gl.ProgramParameteri) gl.ProgramParameteri(p, 0x8257, 1); /* its binary may be asked for */
  for (i64 i = 0; i < n; i++) gl.AttachShader(p, (u32)shaders[i]);
  const i64 m = CY_LEN(outputs) < 64 ? CY_LEN(outputs) : 64;
  for (i64 i = 0; i < m; i++) names[i] = cy_cstr(outputs->data[i]);
  if (m) gl.TransformFeedbackVaryings(p, (i32)m, names, one ? 0x8C8C : 0x8C8D);
  for (i64 i = 0; i < CY_LEN(targets) && i < 32; i++) gl.BindFragDataLocation(p, (u32)i, cy_cstr(targets->data[i]));
  gl.LinkProgram(p);
  for (i64 i = 0; i < n; i++) gl.DetachShader(p, (u32)shaders[i]);
  gl.GetProgramiv(p, 0x8B82, &ok);
  if (ok) return p;
  cygl_text[0] = 0;
  gl.GetProgramInfoLog(p, sizeof cygl_text, &len, cygl_text);
  gl.DeleteProgram(p);
  return 0;
}
CYGL_FN i64 cygl_program_int(i64 c, i64 p, i64 name, i64 i) { i32 v[4] = { 0 }; cygl_use(c); gl.GetProgramiv((u32)p, (u32)name, v); return v[i & 3]; }
CYGL_FN bool cygl_is_program(i64 c, i64 p) { cygl_use(c); return gl.IsProgram((u32)p); }
/* How many things a program has in one of its interfaces, and what they are */
CYGL_FN i64 cygl_members(i64 c, i64 p, i64 interface_) { i32 n = 0; cygl_use(c); gl.GetProgramInterfaceiv((u32)p, (u32)interface_, 0x92F5, &n); return n; }
CYGL_FN CyR cygl_member_name(i64 c, i64 p, i64 interface_, i64 i) {
  char name[1024];
  i32 n = 0;
  cygl_use(c);
  gl.GetProgramResourceName((u32)p, (u32)interface_, (u32)i, sizeof name, &n, name);
  return cy_r(cy_str_new_lossy(name, n));
}
CYGL_FN i64 cygl_member(i64 c, i64 p, i64 interface_, i64 i, i64 what) {
  i32 v = -1, n = 0;
  const u32 q = (u32)what;
  cygl_use(c);
  gl.GetProgramResourceiv((u32)p, (u32)interface_, (u32)i, 1, &q, 1, &n, &v);
  return v;
}
CYGL_FN void cygl_block_binding(i64 c, i64 p, i64 i, i64 binding, bool storage) {
  cygl_use(c);
  if (storage) gl.ShaderStorageBlockBinding((u32)p, (u32)i, (u32)binding); else gl.UniformBlockBinding((u32)p, (u32)i, (u32)binding);
}

/* Numbers on their way into a uniform or out of it: pushed one by one, then converted to the type of the uniform */
CY_INLINE void cygl_args_begin(i64 c) { CYGL_CONTEXT(c)->nargs = 0; }
static CY_COLD void cygl_args_grow(CyGlContext* x) {
  const i64 n = x->cargs ? x->cargs * 4 : 64;
  f64* v = realloc(x->arg, (size_t)n * sizeof *v);
  if (!v) cy_raise(CY_E_MEMORY, NULL, "out of memory");
  x->arg = v;
  x->cargs = n;
}
CY_INLINE void cygl_push(i64 c, f64 v) {
  CyGlContext* x = CYGL_CONTEXT(c);
  if (CY_UNLIKELY(x->nargs == x->cargs)) cygl_args_grow(x);
  x->arg[x->nargs++] = v;
}
CY_INLINE i64 cygl_args(i64 c) { return CYGL_CONTEXT(c)->nargs; }
CY_INLINE f64 cygl_arg(i64 c, i64 i) { return i >= 0 && i < CYGL_CONTEXT(c)->nargs ? CYGL_CONTEXT(c)->arg[i] : 0.0; }

/* What the types of uniforms are made of: 'f' 'i' 'u' 'd' 'b' numbers, n of them, as a matrix with `cols` columns. Samplers and images ('s') are one int */
typedef struct { char kind; u8 n, cols; } CyGlType;
CYGL_FN CyGlType cygl_type(i64 t) {
  switch (t) {
    case 0x1406: return (CyGlType){ 'f', 1, 1 };
    case 0x8B50: case 0x8B51: case 0x8B52: return (CyGlType){ 'f', (u8)(t - 0x8B50 + 2), 1 };
    case 0x1404: return (CyGlType){ 'i', 1, 1 };
    case 0x8B53: case 0x8B54: case 0x8B55: return (CyGlType){ 'i', (u8)(t - 0x8B53 + 2), 1 };
    case 0x1405: return (CyGlType){ 'u', 1, 1 };
    case 0x8DC6: case 0x8DC7: case 0x8DC8: return (CyGlType){ 'u', (u8)(t - 0x8DC6 + 2), 1 };
    case 0x8B56: return (CyGlType){ 'b', 1, 1 };
    case 0x8B57: case 0x8B58: case 0x8B59: return (CyGlType){ 'b', (u8)(t - 0x8B57 + 2), 1 };
    case 0x140A: return (CyGlType){ 'd', 1, 1 };
    case 0x8FFC: case 0x8FFD: case 0x8FFE: return (CyGlType){ 'd', (u8)(t - 0x8FFC + 2), 1 };
    case 0x8B5A: return (CyGlType){ 'f', 4, 2 };
    case 0x8B5B: return (CyGlType){ 'f', 9, 3 };
    case 0x8B5C: return (CyGlType){ 'f', 16, 4 };
    case 0x8B65: return (CyGlType){ 'f', 6, 2 };   /* 2x3 */
    case 0x8B66: return (CyGlType){ 'f', 8, 2 };   /* 2x4 */
    case 0x8B67: return (CyGlType){ 'f', 6, 3 };   /* 3x2 */
    case 0x8B68: return (CyGlType){ 'f', 12, 3 };  /* 3x4 */
    case 0x8B69: return (CyGlType){ 'f', 8, 4 };   /* 4x2 */
    case 0x8B6A: return (CyGlType){ 'f', 12, 4 };  /* 4x3 */
  }
  return (CyGlType){ 's', 1, 1 };
}
CYGL_FN i64 cygl_type_size(i64 t) { return cygl_type(t).n; }    /* numbers in one element */
CYGL_FN i64 cygl_type_kind(i64 t) { return cygl_type(t).kind; }
/* n elements as they lie in memory: 4 bytes per number, 8 for doubles */
CYGL_FN void cygl_uniform_raw(u32 p, i32 at, i64 type, i32 n, const void* v) {
  const CyGlType t = cygl_type(type);
  if (t.kind == 'f' && t.cols > 1) {
    switch (t.cols * 10 + t.n / t.cols) {
      case 22: gl.ProgramUniformMatrix2fv(p, at, n, 0, v); return;
      case 33: gl.ProgramUniformMatrix3fv(p, at, n, 0, v); return;
      case 44: gl.ProgramUniformMatrix4fv(p, at, n, 0, v); return;
      case 23: gl.ProgramUniformMatrix2x3fv(p, at, n, 0, v); return;
      case 24: gl.ProgramUniformMatrix2x4fv(p, at, n, 0, v); return;
      case 32: gl.ProgramUniformMatrix3x2fv(p, at, n, 0, v); return;
      case 34: gl.ProgramUniformMatrix3x4fv(p, at, n, 0, v); return;
      case 42: gl.ProgramUniformMatrix4x2fv(p, at, n, 0, v); return;
      case 43: gl.ProgramUniformMatrix4x3fv(p, at, n, 0, v); return;
    }
  }
#define CYGL_BY_SIZE(s) switch (t.n) { case 1: gl.ProgramUniform1##s(p, at, n, v); return; case 2: gl.ProgramUniform2##s(p, at, n, v); return; \
                                       case 3: gl.ProgramUniform3##s(p, at, n, v); return; default: gl.ProgramUniform4##s(p, at, n, v); return; }
  if (t.kind == 'f') CYGL_BY_SIZE(fv)
  if (t.kind == 'u') CYGL_BY_SIZE(uiv)
  if (t.kind == 'd') CYGL_BY_SIZE(dv)
  CYGL_BY_SIZE(iv)
#undef CYGL_BY_SIZE
}
CYGL_FN void cygl_uniform_write(i64 c, i64 p, i64 at, i64 type, i64 n, void* data, i64 from) { cygl_use(c); cygl_uniform_raw((u32)p, (i32)at, type, (i32)n, CYGL_AT(data, from)); }
/* The numbers that were pushed; there are as many as the uniform needs */
CYGL_FN void cygl_uniform(i64 c, i64 p, i64 at, i64 type) {
  const CyGlType t = cygl_type(type);
  CyGlContext* x = cygl_use(c);
  char* v = (char*)x->arg;
  if (t.kind != 'd') for (i64 i = 0; i < x->nargs; i++) { /* in place: the numbers get smaller */
    f64 a;
    memcpy(&a, v + 8 * i, 8);
    if (t.kind == 'f') { const f32 b = (f32)a; memcpy(v + 4 * i, &b, 4); }
    else { const i32 b = t.kind == 'b' ? a != 0 : (i32)(u32)(i64)(a > -9e15 && a < 9e15 ? a : 0); memcpy(v + 4 * i, &b, 4); }
  }
  cygl_uniform_raw((u32)p, (i32)at, type, (i32)(x->nargs / t.n), v);
  x->nargs = 0;
}
/* The other way: n elements, whose places follow each other */
CYGL_FN void cygl_uniform_read(i64 c, i64 p, i64 at, i64 type, i64 n) {
  const CyGlType t = cygl_type(type);
  cygl_use(c);
  cygl_args_begin(c);
  for (i64 k = 0; k < n; k++) {
    f64 d[16] = { 0 };
    f32 f[16] = { 0 };
    i32 v[16] = { 0 };
    u32 u[16] = { 0 };
    if (t.kind == 'd') gl.GetUniformdv((u32)p, (i32)(at + k), d);
    else if (t.kind == 'f') gl.GetUniformfv((u32)p, (i32)(at + k), f);
    else if (t.kind == 'u') gl.GetUniformuiv((u32)p, (i32)(at + k), u);
    else gl.GetUniformiv((u32)p, (i32)(at + k), v);
    for (i32 i = 0; i < t.n; i++) cygl_push(c, t.kind == 'd' ? d[i] : t.kind == 'f' ? (f64)f[i] : t.kind == 'u' ? (f64)u[i] : (f64)v[i]);
  }
}
CYGL_FN void cygl_uniform_handle(i64 c, i64 p, i64 at, i64 handle) { cygl_use(c); if (gl.ProgramUniformHandleui64ARB) gl.ProgramUniformHandleui64ARB((u32)p, (i32)at, (u64)handle); }
/* The translated program as bytes, to keep on the disk; only the same driver can read it */
CYGL_FN i64 cygl_binary_size(i64 c, i64 p) { i32 n = 0; cygl_use(c); if (gl.GetProgramBinary) gl.GetProgramiv((u32)p, 0x8741, &n); return n; }
CYGL_FN i64 cygl_binary(i64 c, i64 p, void* out, i64 size) { i32 n = 0; u32 format = 0; cygl_use(c); gl.GetProgramBinary((u32)p, (i32)size, &n, &format, out); return format; }
CYGL_FN i64 cygl_program_from(i64 c, i64 format, void* data, i64 from, i64 size) {
  i32 ok = 0;
  cygl_clean(c);
  if (!gl.ProgramBinary) return 0;
  u32 p = gl.CreateProgram();
  gl.ProgramBinary(p, (u32)format, CYGL_AT(data, from), (i32)size);
  gl.GetProgramiv(p, 0x8B82, &ok);
  if (!ok) { gl.DeleteProgram(p); p = 0; }
  cygl_clean(c);
  return p;
}

/* ------------------------------------------------------------------ textures */

/* target: 2D 0x0DE1, 3D 0x806F, 2D_ARRAY 0x8C1A, CUBE_MAP 0x8513, CUBE_MAP_ARRAY 0x9009; with samples 2D_MULTISAMPLE 0x9100, ..._ARRAY 0x9102.
   levels 0: one level now, and glGenerateTextureMipmap may add the others later; format and type are only needed for that */
CYGL_FN i64 cygl_texture(i64 c, i64 target, i64 levels, i64 internal, i64 w, i64 h, i64 d, i64 samples, i64 format, i64 type) {
  u32 t = 0;
  cygl_clean(c);
  CyGlContext* x = CYGL_CONTEXT(c);
  gl.CreateTextures((u32)target, 1, &t);
  if (levels == 0 && target != 0x9100 && target != 0x9102) {
    gl.BindTexture((u32)target, t); /* on the unit that cygl_adopt() has set aside */
    if (x->spare < CYGL_UNITS) x->unit[x->spare] = t;
    if (target == 0x8513) for (u32 i = 0; i < 6; i++) gl.TexImage2D(0x8515 + i, 0, (i32)internal, (i32)w, (i32)h, 0, (u32)format, (u32)type, NULL);
    else if (target == 0x0DE1) gl.TexImage2D((u32)target, 0, (i32)internal, (i32)w, (i32)h, 0, (u32)format, (u32)type, NULL);
    else gl.TexImage3D((u32)target, 0, (i32)internal, (i32)w, (i32)h, (i32)d, 0, (u32)format, (u32)type, NULL);
  }
  else if (target == 0x9100) gl.TextureStorage2DMultisample(t, (i32)samples, (u32)internal, (i32)w, (i32)h, 1);
  else if (target == 0x9102) gl.TextureStorage3DMultisample(t, (i32)samples, (u32)internal, (i32)w, (i32)h, (i32)d, 1);
  else if (target == 0x0DE1 || target == 0x8513) gl.TextureStorage2D(t, (i32)levels, (u32)internal, (i32)w, (i32)h);
  else gl.TextureStorage3D(t, (i32)levels, (u32)internal, (i32)w, (i32)h, (i32)d);
  return t;
}
/* A box of pixels from a list, or with b > 0 from that buffer at place `from`. flat: the texture has no third dimension */
CYGL_FN void cygl_texture_write(i64 c, i64 t, bool flat, i64 level, i64 x, i64 y, i64 z, i64 w, i64 h, i64 d, i64 format, i64 type, i64 align, void* data, i64 from, i64 b) {
  cygl_use(c);
  if (w <= 0 || h <= 0 || d <= 0) return;
  if (align != 1) gl.PixelStorei(0x0CF5, (i32)align);
  if (b > 0) { cygl_ready_buffers(); gl.BindBuffer(0x88EC, (u32)b); }
  const void* p = b > 0 ? (const void*)(intptr_t)from : CYGL_AT(data, from);
  if (flat) gl.TextureSubImage2D((u32)t, (i32)level, (i32)x, (i32)y, (i32)w, (i32)h, (u32)format, (u32)type, p);
  else gl.TextureSubImage3D((u32)t, (i32)level, (i32)x, (i32)y, (i32)z, (i32)w, (i32)h, (i32)d, (u32)format, (u32)type, p);
  if (b > 0) gl.BindBuffer(0x88EC, 0);
  if (align != 1) gl.PixelStorei(0x0CF5, 1);
}
/* Blocks of a compressed format */
CYGL_FN void cygl_texture_blocks(i64 c, i64 t, bool flat, i64 level, i64 x, i64 y, i64 z, i64 w, i64 h, i64 d, i64 internal, void* data, i64 from, i64 size) {
  cygl_use(c);
  if (flat) gl.CompressedTextureSubImage2D((u32)t, (i32)level, (i32)x, (i32)y, (i32)w, (i32)h, (u32)internal, (i32)size, CYGL_AT(data, from));
  else gl.CompressedTextureSubImage3D((u32)t, (i32)level, (i32)x, (i32)y, (i32)z, (i32)w, (i32)h, (i32)d, (u32)internal, (i32)size, CYGL_AT(data, from));
}
CYGL_FN void cygl_texture_read(i64 c, i64 t, i64 level, i64 x, i64 y, i64 z, i64 w, i64 h, i64 d, i64 format, i64 type, i64 align, void* data, i64 from, i64 size, i64 b) {
  cygl_use(c);
  if (w <= 0 || h <= 0 || d <= 0) return;
  if (align != 1) gl.PixelStorei(0x0D05, (i32)align);
  if (b > 0) gl.BindBuffer(0x88EB, (u32)b);
  gl.GetTextureSubImage((u32)t, (i32)level, (i32)x, (i32)y, (i32)z, (i32)w, (i32)h, (i32)d, (u32)format, (u32)type, (i32)size, b > 0 ? (void*)(intptr_t)from : CYGL_AT(data, from));
  if (b > 0) gl.BindBuffer(0x88EB, 0);
  if (align != 1) gl.PixelStorei(0x0D05, 1);
}
CYGL_FN void cygl_texture_fill(i64 c, i64 t, i64 level, i64 x, i64 y, i64 z, i64 w, i64 h, i64 d, i64 format, i64 type, void* pixel) {
  cygl_use(c);
  gl.ClearTexSubImage((u32)t, (i32)level, (i32)x, (i32)y, (i32)z, (i32)w, (i32)h, (i32)d, (u32)format, (u32)type, pixel);
}
CYGL_FN void cygl_texture_copy(i64 c, i64 to, i64 to_target, i64 to_level, i64 x2, i64 y2, i64 z2, i64 t, i64 target, i64 level, i64 x, i64 y, i64 z, i64 w, i64 h, i64 d) {
  cygl_use(c);
  gl.CopyImageSubData((u32)t, (u32)target, (i32)level, (i32)x, (i32)y, (i32)z, (u32)to, (u32)to_target, (i32)to_level, (i32)x2, (i32)y2, (i32)z2, (i32)w, (i32)h, (i32)d);
}
CYGL_FN void cygl_texture_mipmaps(i64 c, i64 t) { cygl_use(c); gl.GenerateTextureMipmap((u32)t); }
CYGL_FN void cygl_texture_int(i64 c, i64 t, i64 name, i64 v) { cygl_use(c); gl.TextureParameteri((u32)t, (u32)name, (i32)v); }
CYGL_FN void cygl_texture_float(i64 c, i64 t, i64 name, f64 v) { cygl_use(c); gl.TextureParameterf((u32)t, (u32)name, (f32)v); }
CYGL_FN void cygl_texture_swizzle(i64 c, i64 t, i64 r, i64 g, i64 b, i64 a) { const i32 v[4] = { (i32)r, (i32)g, (i32)b, (i32)a }; cygl_use(c); gl.TextureParameteriv((u32)t, 0x8E46, v); }
CYGL_FN void cygl_texture_border(i64 c, i64 t, f64 r, f64 g, f64 b, f64 a) { const f32 v[4] = { (f32)r, (f32)g, (f32)b, (f32)a }; cygl_use(c); gl.TextureParameterfv((u32)t, 0x1004, v); }
CYGL_FN i64 cygl_texture_level_int(i64 c, i64 t, i64 level, i64 name) { i32 v = 0; cygl_use(c); gl.GetTextureLevelParameteriv((u32)t, (i32)level, (u32)name, &v); return v; }
CYGL_FN i64 cygl_texture_get(i64 c, i64 t, i64 name) { i32 v[4] = { 0 }; cygl_use(c); gl.GetTextureParameteriv((u32)t, (u32)name, v); return v[0]; }
CYGL_FN void cygl_texture_use(i64 c, i64 unit, i64 t) { CyGlContext* x = cygl_use(c); cygl_bind_texture(x, (u32)unit, (u32)t); }
/* layer < 0: all of them */
CYGL_FN void cygl_image_use(i64 c, i64 unit, i64 t, i64 level, i64 layer, i64 access, i64 format) {
  cygl_use(c);
  gl.BindImageTexture((u32)unit, (u32)t, (i32)level, layer < 0, layer < 0 ? 0 : (i32)layer, (u32)access, (u32)format);
}
CYGL_FN bool cygl_has_handles(void) { return gl.GetTextureHandleARB && gl.MakeTextureHandleResidentARB && gl.MakeTextureHandleNonResidentARB; }
CYGL_FN i64 cygl_texture_handle(i64 c, i64 t, bool resident) {
  cygl_use(c);
  const u64 h = gl.GetTextureHandleARB((u32)t);
  if (h) { if (resident) gl.MakeTextureHandleResidentARB(h); else gl.MakeTextureHandleNonResidentARB(h); }
  return (i64)h;
}

CYGL_FN i64 cygl_sampler(i64 c) { u32 s = 0; cygl_clean(c); gl.CreateSamplers(1, &s); return s; }
CYGL_FN void cygl_sampler_int(i64 c, i64 s, i64 name, i64 v) { cygl_use(c); gl.SamplerParameteri((u32)s, (u32)name, (i32)v); }
CYGL_FN void cygl_sampler_float(i64 c, i64 s, i64 name, f64 v) { cygl_use(c); gl.SamplerParameterf((u32)s, (u32)name, (f32)v); }
CYGL_FN void cygl_sampler_border(i64 c, i64 s, f64 r, f64 g, f64 b, f64 a) { const f32 v[4] = { (f32)r, (f32)g, (f32)b, (f32)a }; cygl_use(c); gl.SamplerParameterfv((u32)s, 0x1004, v); }
CYGL_FN void cygl_sampler_use(i64 c, i64 unit, i64 s) { CyGlContext* x = cygl_use(c); cygl_bind_sampler(x, (u32)unit, (u32)s); }

/* ------------------------------------------------------------------ framebuffers */

CYGL_FN i64 cygl_renderbuffer(i64 c, i64 internal, i64 w, i64 h, i64 samples) {
  u32 r = 0;
  cygl_clean(c);
  gl.CreateRenderbuffers(1, &r);
  gl.NamedRenderbufferStorageMultisample(r, (i32)samples, (u32)internal, (i32)w, (i32)h);
  return r;
}
CYGL_FN i64 cygl_framebuffer(i64 c) { u32 f = 0; cygl_clean(c); gl.CreateFramebuffers(1, &f); return f; }
/* layer < 0: the whole texture */
CYGL_FN void cygl_attach_texture(i64 c, i64 f, i64 where, i64 t, i64 level, i64 layer) {
  cygl_use(c);
  if (layer < 0) gl.NamedFramebufferTexture((u32)f, (u32)where, (u32)t, (i32)level); else gl.NamedFramebufferTextureLayer((u32)f, (u32)where, (u32)t, (i32)level, (i32)layer);
}
CYGL_FN void cygl_attach_renderbuffer(i64 c, i64 f, i64 where, i64 r) { cygl_use(c); gl.NamedFramebufferRenderbuffer((u32)f, (u32)where, 0x8D41, (u32)r); }
/* A framebuffer without pictures, for shaders that write elsewhere */
CYGL_FN void cygl_framebuffer_size(i64 c, i64 f, i64 w, i64 h, i64 samples) {
  cygl_use(c);
  gl.NamedFramebufferParameteri((u32)f, 0x9310, (i32)w);
  gl.NamedFramebufferParameteri((u32)f, 0x9311, (i32)h);
  gl.NamedFramebufferParameteri((u32)f, 0x9313, (i32)samples);
}
/* Ready to use with n colour targets; the status is 0x8CD5 when it is complete */
CYGL_FN i64 cygl_framebuffer_done(i64 c, i64 f, i64 n) {
  u32 all[8] = { 0 };
  cygl_use(c);
  for (i32 i = 0; i < 8 && i < n; i++) all[i] = 0x8CE0 + (u32)i;
  gl.NamedFramebufferDrawBuffers((u32)f, n > 8 ? 8 : n < 1 ? 1 : (i32)n, all);
  gl.NamedFramebufferReadBuffer((u32)f, n > 0 ? 0x8CE0 : 0);
  return gl.CheckNamedFramebufferStatus((u32)f, 0x8CA9);
}
CYGL_FN i64 cygl_framebuffer_status(i64 c, i64 f) { cygl_use(c); return gl.CheckNamedFramebufferStatus((u32)f, 0x8CA9); }
CYGL_FN i64 cygl_framebuffer_int(i64 c, i64 f, i64 name) { i32 v = 0; cygl_use(c); gl.GetNamedFramebufferParameteriv((u32)f, (u32)name, &v); return v; }
CYGL_FN void cygl_framebuffer_use(i64 c, i64 f) { CyGlContext* x = cygl_use(c); cygl_bind_draw(x, (u32)f); }
CYGL_FN i64 cygl_framebuffer_now(i64 c) { CyGlContext* x = cygl_use(c); if (x->draw == ~0u) { i32 v = 0; gl.GetIntegerv(0x8CA6, &v); x->draw = (u32)v; } return x->draw; }
/* kind: 'f' 'i' 'u' colour i of these numbers, 'd' depth r, 's' depth r and stencil g. The framebuffer is bound for it, because a driver of AMD
   ignores glClearNamedFramebuffer on single layers of a texture */
CYGL_FN void cygl_clear(i64 c, i64 f, i64 kind, i64 i, f64 r, f64 g, f64 b, f64 a) {
  CyGlContext* x = cygl_use(c);
  const u32 old = (u32)cygl_framebuffer_now(c);
  cygl_bind_draw(x, (u32)f);
  if (kind == 'i') { const i32 v[4] = { (i32)r, (i32)g, (i32)b, (i32)a }; gl.ClearBufferiv(0x1800, (i32)i, v); }
  else if (kind == 'u') { const u32 v[4] = { (u32)(i64)r, (u32)(i64)g, (u32)(i64)b, (u32)(i64)a }; gl.ClearBufferuiv(0x1800, (i32)i, v); }
  else if (kind == 'd') { const f32 v[1] = { (f32)r }; gl.ClearBufferfv(0x1801, 0, v); }
  else if (kind == 's') gl.ClearBufferfi(0x84F9, 0, (f32)r, (i32)g);
  else { const f32 v[4] = { (f32)r, (f32)g, (f32)b, (f32)a }; gl.ClearBufferfv(0x1800, (i32)i, v); }
  cygl_bind_draw(x, old);
}
/* attachment < 0: the depth. The pixels go into a list with room for `size` bytes from `from` on, or into the buffer b */
CYGL_FN void cygl_read_pixels(i64 c, i64 f, i64 attachment, i64 x, i64 y, i64 w, i64 h, i64 format, i64 type, i64 align, void* data, i64 from, i64 size, i64 b) {
  CyGlContext* k = cygl_use(c);
  if (w <= 0 || h <= 0) return;
  cygl_bind_read(k, (u32)f);
  if (attachment >= 0) gl.NamedFramebufferReadBuffer((u32)f, f ? 0x8CE0 + (u32)attachment : 0x0405);
  if (align != 1) gl.PixelStorei(0x0D05, (i32)align);
  if (b > 0) gl.BindBuffer(0x88EB, (u32)b);
  void* p = b > 0 ? (void*)(intptr_t)from : CYGL_AT(data, from);
  if (gl.ReadnPixels && b <= 0) gl.ReadnPixels((i32)x, (i32)y, (i32)w, (i32)h, (u32)format, (u32)type, (i32)size, p);
  else gl.ReadPixels((i32)x, (i32)y, (i32)w, (i32)h, (u32)format, (u32)type, p);
  if (b > 0) gl.BindBuffer(0x88EB, 0);
  if (align != 1) gl.PixelStorei(0x0D05, 1);
}
/* what: 1 colour, 2 depth, 4 stencil */
CYGL_FN void cygl_blit(i64 c, i64 to, i64 from, i64 x0, i64 y0, i64 x1, i64 y1, i64 u0, i64 v0, i64 u1, i64 v1, i64 what, bool smooth) {
  const u32 mask = (what & 1 ? 0x4000 : 0) | (what & 2 ? 0x100 : 0) | (what & 4 ? 0x400 : 0);
  cygl_use(c);
  gl.BlitNamedFramebuffer((u32)from, (u32)to, (i32)x0, (i32)y0, (i32)x1, (i32)y1, (i32)u0, (i32)v0, (i32)u1, (i32)v1, mask, smooth ? 0x2601 : 0x2600);
}
CYGL_FN void cygl_read_buffer(i64 c, i64 f, i64 i) { cygl_use(c); gl.NamedFramebufferReadBuffer((u32)f, f ? 0x8CE0 + (u32)i : 0x0405); }
CYGL_FN void cygl_draw_buffers(i64 c, i64 f, i64 only, i64 n) { /* only the target `only`, or with -1 all n */
  u32 v[8] = { 0 };
  cygl_use(c);
  for (i32 i = 0; i < 8 && i < n; i++) v[i] = only < 0 || only == i ? 0x8CE0 + (u32)i : 0;
  gl.NamedFramebufferDrawBuffers((u32)f, n > 8 ? 8 : n < 1 ? 1 : (i32)n, v);
}
/* The content is not needed any more: saves writing it to memory */
CYGL_FN void cygl_discard(i64 c, i64 f, i64 where) { const u32 v = (u32)where; cygl_use(c); gl.InvalidateNamedFramebufferData((u32)f, 1, &v); }

/* ------------------------------------------------------------------ questions to the card, and waiting for it */

CYGL_FN i64 cygl_query(i64 c, i64 target) { u32 q = 0; cygl_clean(c); gl.CreateQueries((u32)target, 1, &q); return q; }
CYGL_FN void cygl_query_begin(i64 c, i64 target, i64 q) { cygl_use(c); gl.BeginQuery((u32)target, (u32)q); }
CYGL_FN void cygl_query_end(i64 c, i64 target) { cygl_use(c); gl.EndQuery((u32)target); }
CYGL_FN void cygl_query_time(i64 c, i64 q) { cygl_use(c); gl.QueryCounter((u32)q, 0x8E28); }
CYGL_FN bool cygl_query_ready(i64 c, i64 q) { u64 v = 0; cygl_use(c); gl.GetQueryObjectui64v((u32)q, 0x8867, &v); return v != 0; }
CYGL_FN i64 cygl_query_value(i64 c, i64 q) { u64 v = 0; cygl_use(c); gl.GetQueryObjectui64v((u32)q, 0x8866, &v); return (i64)v; }
CYGL_FN void cygl_conditional(i64 c, i64 q, bool begin) { cygl_use(c); if (begin) gl.BeginConditionalRender((u32)q, 0x8E13); else gl.EndConditionalRender(); }

/* A mark in the stream of commands. The cell deletes it. */
CYGL_FN void* cygl_fence(i64 c) {
  cygl_use(c);
  CyGlOwned* o = cygl_own(c, CYGL_SYNC, 0, 0);
  o->sync = gl.FenceSync(0x9117, 0);
  return o;
}
/* Has the card passed it? Waits at most `ns` nanoseconds */
CYGL_FN bool cygl_fence_wait(i64 c, void* cell, i64 ns) {
  CyGlOwned* o = cell;
  cygl_use(c);
  if (!cygl_alive(o) || !o->sync) return true;
  const u32 r = gl.ClientWaitSync(o->sync, 1, ns < 0 ? 0 : (u64)ns); /* 1: send the commands before it to the card first */
  return r == 0x911A || r == 0x911C;
}

#ifdef _WIN32
#include "glwin.h"
#else
#include "glegl.h"
#endif
#endif
