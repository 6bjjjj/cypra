// What the way between processor and card costs in C++, written as one does it with OpenGL 4.5; the counterpart of calls.cyp
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#define API __stdcall
#else
#include <dlfcn.h>
#define API
#endif
typedef unsigned u; typedef int64_t L;
#define FUNCS(F) \
  F(const char*, GetString, (u)) F(void, Finish, (void)) F(u, CreateShader, (u)) F(void, ShaderSource, (u, int, const char* const*, const int*)) F(void, CompileShader, (u)) F(u, CreateProgram, (void)) \
  F(void, AttachShader, (u, u)) F(void, LinkProgram, (u)) F(void, GetProgramiv, (u, u, int*)) F(void, UseProgram, (u)) F(int, GetUniformLocation, (u, const char*)) F(int, GetAttribLocation, (u, const char*)) \
  F(void, Uniform1f, (int, float)) F(void, Uniform4f, (int, float, float, float, float)) F(void, UniformMatrix4fv, (int, int, unsigned char, const float*)) F(void, CreateBuffers, (int, u*)) \
  F(void, DeleteBuffers, (int, const u*)) F(void, NamedBufferStorage, (u, L, const void*, u)) F(void, NamedBufferData, (u, L, const void*, u)) F(void, NamedBufferSubData, (u, L, L, const void*)) \
  F(void, GetNamedBufferSubData, (u, L, L, void*)) F(void*, MapNamedBufferRange, (u, L, L, u)) F(void, BindBufferBase, (u, u, u)) F(void, DispatchCompute, (u, u, u)) F(void, MemoryBarrier, (u)) \
  F(void*, FenceSync, (u, u)) F(u, ClientWaitSync, (void*, u, uint64_t)) F(void, DeleteSync, (void*)) F(void, CreateVertexArrays, (int, u*)) F(void, BindVertexArray, (u)) \
  F(void, VertexArrayVertexBuffer, (u, u, u, L, int)) F(void, VertexArrayAttribFormat, (u, u, int, u, unsigned char, u)) F(void, VertexArrayAttribBinding, (u, u, u)) F(void, EnableVertexArrayAttrib, (u, u)) \
  F(void, DrawArrays, (u, int, int)) F(void, CreateFramebuffers, (int, u*)) F(void, CreateTextures, (u, int, u*)) F(void, TextureStorage2D, (u, int, u, int, int)) F(void, TextureSubImage2D, (u, int, int, int, int, int, u, u, const void*)) \
  F(void, NamedFramebufferTexture, (u, u, u, int)) F(void, BindFramebuffer, (u, u)) F(void, Viewport, (int, int, int, int)) F(void, ReadPixels, (int, int, int, int, u, u, void*))
#undef MemoryBarrier
#define F(r, n, p) static r (API* gl##n) p;
FUNCS(F)
#undef F
static void open_context() {
#ifdef _WIN32
  HMODULE g = LoadLibraryA("opengl32.dll");
  auto proc = (PROC (WINAPI*)(LPCSTR))GetProcAddress(g, "wglGetProcAddress");
  auto make = (HGLRC (WINAPI*)(HDC))GetProcAddress(g, "wglCreateContext");
  auto use = (BOOL (WINAPI*)(HDC, HGLRC))GetProcAddress(g, "wglMakeCurrent");
  HWND w = CreateWindowExA(0, "STATIC", "", WS_POPUP, 0, 0, 16, 16, HWND_MESSAGE, nullptr, nullptr, nullptr);
  HDC dc = GetDC(w);
  PIXELFORMATDESCRIPTOR p = {}; p.nSize = sizeof p; p.nVersion = 1; p.dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER; p.cColorBits = 32; p.cDepthBits = 24;
  SetPixelFormat(dc, ChoosePixelFormat(dc, &p), &p);
  use(dc, make(dc));
  auto with = (HGLRC (WINAPI*)(HDC, HGLRC, const int*))proc("wglCreateContextAttribsARB");
  const int a[] = { 0x2091, 4, 0x2092, 5, 0x9126, 1, 0 };
  use(dc, with(dc, nullptr, a));
  auto get = [&](const char* n) { void* f = (void*)proc(n); return f ? f : (void*)GetProcAddress(g, n); };
#else
  void* g = dlopen("libEGL.so.1", RTLD_NOW);
  auto proc = (void* (*)(const char*))dlsym(g, "eglGetProcAddress");
  auto platform = (void* (*)(u, void*, const int*))proc("eglGetPlatformDisplayEXT");
  auto start = (u (*)(void*, int*, int*))dlsym(g, "eglInitialize");
  auto api = (u (*)(u))dlsym(g, "eglBindAPI");
  auto make = (void* (*)(void*, void*, void*, const int*))dlsym(g, "eglCreateContext");
  auto use = (u (*)(void*, void*, void*, void*))dlsym(g, "eglMakeCurrent");
  void* d = platform(0x31DD, nullptr, nullptr);
  start(d, nullptr, nullptr); api(0x30A2);
  const int a[] = { 0x3098, 4, 0x30FB, 5, 0x30FD, 1, 0x3038 };
  use(d, nullptr, nullptr, make(d, nullptr, nullptr, a));
  auto get = [&](const char* n) { return proc(n); };
#endif
#define F(r, n, p) gl##n = (r (API*) p)get("gl" #n); if (!gl##n) { printf("gl" #n " is missing\n"); exit(1); }
  FUNCS(F)
#undef F
}
static u program(std::vector<std::pair<u, const char*>> parts) {
  u p = glCreateProgram();
  for (auto& [kind, text] : parts) { u s = glCreateShader(kind); glShaderSource(s, 1, &text, nullptr); glCompileShader(s); glAttachShader(p, s); }
  glLinkProgram(p);
  int ok = 0; glGetProgramiv(p, 0x8B82, &ok);
  if (!ok) { printf("a shader is wrong\n"); exit(1); }
  return p;
}
template <class T> static void timed(const char* name, int many, T f) {
  double best = 1e30;
  for (int r = 0; r < (many < 40 ? 400 / many : 15); r++) {
    auto t = std::chrono::steady_clock::now();
    f();
    best = std::min(best, std::chrono::duration<double>(std::chrono::steady_clock::now() - t).count());
  }
  printf("%-34s%14.1f\n", name, best / many * 1e9);
}
static void wait() { void* s = glFenceSync(0x9117, 0); while (glClientWaitSync(s, 1, 1000000000) == 0x911B) {} glDeleteSync(s); }
int main() {
  open_context();
  printf("card: %s\n", glGetString(0x1F01));
  const u map = 0x02 | 0x01 | 0x40 | 0x80;
  u scale = program({{0x91B9, "#version 450\nlayout(local_size_x = 64) in; layout(std430, binding = 0) buffer A { float a[]; }; uniform float k;\nvoid main() { uint i = gl_GlobalInvocationID.x; if (i < a.length()) a[i] = a[i] * k + 1.0; }"}});
  u total = program({{0x91B9, "#version 450\nlayout(local_size_x = 64) in; layout(std430, binding = 0) buffer A { float a[]; }; layout(std430, binding = 1) buffer R { float r[]; }; shared float s[64];\n"
    "void main() { uint i = gl_GlobalInvocationID.x; s[gl_LocalInvocationID.x] = i < a.length() ? a[i] : 0.0; barrier(); if (gl_LocalInvocationID.x == 0u) { float t = 0.0; for (int k = 0; k < 64; k++) t += s[k]; r[gl_WorkGroupID.x] = t; } }"}});
  u a, res; glCreateBuffers(1, &a); glNamedBufferStorage(a, 16384, nullptr, map); float* pa = (float*)glMapNamedBufferRange(a, 0, 16384, map); memset(pa, 0, 16384);
  glCreateBuffers(1, &res); glNamedBufferStorage(res, 256, nullptr, map); float* pr = (float*)glMapNamedBufferRange(res, 0, 256, map);
  int k = glGetUniformLocation(scale, "k");
  auto run = [&](float v) { glUseProgram(scale); glBindBufferBase(0x90D2, 0, a); glUniform1f(k, v); glDispatchCompute(64, 1, 1); glMemoryBarrier(0x2000 | 0x4000); };
  run(1); wait();
  timed("start of a loop", 100, [&] { for (int i = 0; i < 100; i++) run(0.5f); wait(); });
  timed("start and wait", 10, [&] { for (int i = 0; i < 10; i++) { run(0.5f); wait(); } });
  volatile float seen = 0;
  timed("start and read one number", 10, [&] { for (int i = 0; i < 10; i++) { run(0.5f); wait(); seen = seen + pa[i]; } });
  timed("sum of 4096 numbers", 10, [&] { for (int i = 0; i < 10; i++) { glUseProgram(total); glBindBufferBase(0x90D2, 0, a); glBindBufferBase(0x90D2, 1, res); glDispatchCompute(64, 1, 1); glMemoryBarrier(0x4000); wait();
    double s = 0; for (int g = 0; g < 64; g++) s += pr[g]; seen = seen + (float)s; } });
  const int N = 1 << 20;
  std::vector<float> numbers(N), back(N);
  for (int i = 0; i < N; i++) numbers[i] = float(i % 1000);
  timed("4 MB into a new array", 1, [&] { for (int i = 0; i < 1; i++) { u b; glCreateBuffers(1, &b); glNamedBufferStorage(b, N * 4, numbers.data(), 0); glDeleteBuffers(1, &b); } });
  u big; glCreateBuffers(1, &big); glNamedBufferStorage(big, N * 4, numbers.data(), 0x100);
  timed("4 MB out into a new list", 1, [&] { for (int i = 0; i < 1; i++) { std::vector<float> all(N); glGetNamedBufferSubData(big, 0, N * 4, all.data()); seen = seen + all[i]; } });
  timed("4 MB out into the same list", 1, [&] { for (int i = 0; i < 1; i++) glGetNamedBufferSubData(big, 0, N * 4, back.data()); });
  u prog = program({{0x8B31, "#version 330\nin vec2 p; uniform mat4 m; uniform vec4 c; out vec4 v; void main() { gl_Position = m * vec4(p, 0.0, 1.0); v = c; }"}, {0x8B30, "#version 330\nin vec4 v; out vec4 f; void main() { f = v; }"}});
  const float xy[] = { 0, 0, 0.01f, 0, 0, 0.01f }, one[] = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 };
  u points; glCreateBuffers(1, &points); glNamedBufferData(points, sizeof xy, xy, 0x88E4);
  u vao[2]; glCreateVertexArrays(2, vao);
  const u at = (u)glGetAttribLocation(prog, "p");
  for (u v : vao) { glVertexArrayVertexBuffer(v, 0, points, 0, 8); glVertexArrayAttribFormat(v, at, 2, 0x1406, 0, 0); glVertexArrayAttribBinding(v, at, 0); glEnableVertexArrayAttrib(v, at); }
  u tex, fbo; glCreateTextures(0x0DE1, 1, &tex); glTextureStorage2D(tex, 1, 0x8058, 64, 64); glCreateFramebuffers(1, &fbo); glNamedFramebufferTexture(fbo, 0x8CE0, tex, 0); glBindFramebuffer(0x8D40, fbo); glViewport(0, 0, 64, 64);
  glUseProgram(prog); glUniformMatrix4fv(glGetUniformLocation(prog, "m"), 1, 0, one);
  int c = glGetUniformLocation(prog, "c"); glUniform4f(c, 1, 0, 0, 1);
  timed("draw", 1000, [&] { for (int i = 0; i < 1000; i++) { glUseProgram(prog); glBindVertexArray(vao[0]); glDrawArrays(4, 0, 3); } glFinish(); });
  timed("draw with a new colour", 1000, [&] { for (int i = 0; i < 1000; i++) { glUseProgram(prog); glUniform4f(c, float(i & 1), 0, 0, 1); glBindVertexArray(vao[0]); glDrawArrays(4, 0, 3); } glFinish(); });
  timed("draw with another vertex array", 1000, [&] { for (int i = 0; i < 1000; i++) { glUseProgram(prog); glBindVertexArray(vao[i & 1]); glDrawArrays(4, 0, 3); } glFinish(); });
  float some[16]; for (int i = 0; i < 16; i++) some[i] = float(i);
  u small; glCreateBuffers(1, &small); glNamedBufferData(small, 65536, nullptr, 0x88E8);
  timed("64 bytes into a buffer", 1000, [&] { for (int i = 0; i < 1000; i++) glNamedBufferSubData(small, (i & 1023) * 64, 64, some); glFinish(); });
  u st; glCreateBuffers(1, &st); glNamedBufferStorage(st, 3 << 20, nullptr, map); char* ps = (char*)glMapNamedBufferRange(st, 0, 3 << 20, map);
  int part = 0; void* sync[3] = {};
  timed("64 bytes into a stream buffer", 1000, [&] { if (sync[part]) { while (glClientWaitSync(sync[part], 1, 1000000000) == 0x911B) {} glDeleteSync(sync[part]); }
    for (int i = 0; i < 1000; i++) memcpy(ps + (part << 20) + i * 64, some, 64); sync[part] = glFenceSync(0x9117, 0); part = (part + 1) % 3; glFinish(); });
  u pic; glCreateTextures(0x0DE1, 1, &pic); glTextureStorage2D(pic, 1, 0x8058, 256, 256);
  std::vector<unsigned char> pixels(256 * 256 * 4); for (size_t i = 0; i < pixels.size(); i++) pixels[i] = (unsigned char)i;
  timed("picture of 256 x 256", 20, [&] { for (int i = 0; i < 20; i++) glTextureSubImage2D(pic, 0, 0, 0, 256, 256, 0x1908, 0x1401, pixels.data()); glFinish(); });
  timed("64 x 64 pixels back", 20, [&] { for (int i = 0; i < 20; i++) { std::vector<unsigned char> out(64 * 64 * 4); glReadPixels(0, 0, 64, 64, 0x1908, 0x1401, out.data()); seen = seen + out[i]; } });
}
