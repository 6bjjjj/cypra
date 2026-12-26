// The six loops of loops.cyp in CUDA C++, as one writes them there: nvcc -O3 -std=c++17 loops.cu
#include <thread>
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cuda_runtime.h>
#include <functional>
#include <vector>
using std::vector;
#define CHECK(x) do { cudaError_t e_ = (x); if (e_ != cudaSuccess) { fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, cudaGetErrorString(e_)); exit(1); } } while (0)

// Memory on the card that is filled from, and copied back to, a vector
template <class T> struct Array {
  T* p; size_t n;
  explicit Array(size_t n) : n(n) { CHECK(cudaMalloc(&p, n * sizeof(T))); CHECK(cudaMemset(p, 0, n * sizeof(T))); }
  explicit Array(const vector<T>& v) : Array(v.size()) { CHECK(cudaMemcpy(p, v.data(), n * sizeof(T), cudaMemcpyHostToDevice)); }
  Array(const Array&) = delete;
  ~Array() { cudaFree(p); }
  vector<T> get() const { vector<T> v(n); CHECK(cudaMemcpy(v.data(), p, n * sizeof(T), cudaMemcpyDeviceToHost)); return v; }
};
constexpr int BLOCK = 256;
static int blocks(size_t n) { return int((n + BLOCK - 1) / BLOCK); }
static dim3 tiles(int w, int h) { return dim3((w + 15) / 16, (h + 15) / 16); }
static const dim3 TILE(16, 16);
struct Body { float x, y, z, mass; };
struct Speed { float x, y, z; };
struct Particle { float x, y, vx, vy; };

__global__ void mandelbrot(int32_t* __restrict__ out, int w, int h, int limit) {
  int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
  if (x >= w || y >= h) return;
  float cx = float(x) / float(w) * 3.5f - 2.5f, cy = float(y) / float(h) * 2.0f - 1.0f, a = 0, b = 0;
  int n = 0;
  while (n < limit && a * a + b * b <= 4.0f) { float t = a * a - b * b + cx; b = 2.0f * a * b + cy; a = t; n++; }
  out[y * w + x] = n;
}
__global__ void attract(const Body* __restrict__ bodies, Speed* __restrict__ speeds, int n, float dt) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  const Body me = bodies[i];
  float x = 0, y = 0, z = 0;
  for (int j = 0; j < n; j++) {
    const Body o = bodies[j];
    float dx = o.x - me.x, dy = o.y - me.y, dz = o.z - me.z, d = dx * dx + dy * dy + dz * dz + 0.0001f, f = o.mass / (d * sqrtf(d));
    x += dx * f; y += dy * f; z += dz * f;
  }
  speeds[i].x += x * dt; speeds[i].y += y * dt; speeds[i].z += z * dt;
}
__global__ void move(Body* __restrict__ bodies, const Speed* __restrict__ speeds, int n, float dt) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  bodies[i].x += speeds[i].x * dt; bodies[i].y += speeds[i].y * dt; bodies[i].z += speeds[i].z * dt;
}
__global__ void product(const float* __restrict__ a, const float* __restrict__ b, float* __restrict__ c, int n) {
  int j = blockIdx.x * blockDim.x + threadIdx.x, i = blockIdx.y * blockDim.y + threadIdx.y;
  if (i >= n || j >= n) return;
  float s = 0;
  for (int k = 0; k < n; k++) s += a[i * n + k] * b[k * n + j];
  c[i * n + j] = s;
}
__global__ void blur(const float* __restrict__ src, float* __restrict__ dst, int w, int h) {
  static constexpr float weights[5] = { 1, 4, 6, 4, 1 };
  int x = blockIdx.x * blockDim.x + threadIdx.x + 2, y = blockIdx.y * blockDim.y + threadIdx.y + 2;
  if (x >= w - 2 || y >= h - 2) return;
  float s = 0;
  for (int dy = 0; dy < 5; dy++) for (int dx = 0; dx < 5; dx++) s += src[(y + dy - 2) * w + x + dx - 2] * weights[dy] * weights[dx];
  dst[y * w + x] = s / 256.0f;
}
__global__ void life(const uint8_t* __restrict__ old, uint8_t* __restrict__ now, int w, int h) {
  int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
  if (x >= w || y >= h) return;
  const uint8_t *up = old + (y + h - 1) % h * w, *me = old + y * w, *down = old + (y + 1) % h * w;
  int l = (x + w - 1) % w, r = (x + 1) % w, n = up[l] + up[x] + up[r] + me[l] + me[r] + down[l] + down[x] + down[r];
  now[y * w + x] = n == 3 || (n == 2 && me[x] == 1);
}
__global__ void particles(Particle* __restrict__ ps, const Body* __restrict__ suns, int n, int m, float dt) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  Particle p = ps[i];
  for (int j = 0; j < m; j++) {
    const Body s = suns[j];
    float dx = s.x - p.x, dy = s.y - p.y, d = dx * dx + dy * dy + 0.01f, f = s.mass * dt / (d * sqrtf(d));
    p.vx += dx * f; p.vy += dy * f;
  }
  p.x += p.vx * dt; p.y += p.vy * dt;
  if (p.x < 0 || p.x > 1) p.vx = -p.vx;
  if (p.y < 0 || p.y > 1) p.vy = -p.vy;
  ps[i] = p;
}

struct Random { // as gpu.Random
  uint32_t a, b;
  static uint32_t mix(uint32_t x) { x = (x ^ (x >> 16)) * 0x7FEB352Du; x = (x ^ (x >> 15)) * 0x846CA68Bu; return x ^ (x >> 16); }
  explicit Random(uint32_t seed) { a = mix(seed + 0x9E3779B9u); b = mix(a) | 1; a = mix(b + 0x85EBCA6Bu); }
  uint32_t bits() { uint32_t old = a; a = old * 747796405u + b; uint32_t w = ((old >> ((old >> 28) + 4)) ^ old) * 277803737u; return (w >> 22) ^ w; }
  float random() { return float(bits() >> 8) * 5.9604644775390625e-8f; }
};
static void report(const char* name, double check, int rounds, const std::function<void()>& f) {
  using clock = std::chrono::steady_clock;
  auto now = [] { return std::chrono::duration<double>(clock::now().time_since_epoch()).count(); };
  std::this_thread::sleep_for(std::chrono::seconds(1)); // the card is allowed 70 W: every calculation of every program starts after the same rest
  f();
  CHECK(cudaDeviceSynchronize());
  std::vector<double> all;
  for (const double until = now() + 1; all.size() < 2 || now() < until;) {
    double t = now();
    f();
    CHECK(cudaDeviceSynchronize());
    all.push_back(now() - t);
  }
  std::sort(all.begin(), all.end());
  CHECK(cudaGetLastError());
  printf("%s %.4f %.6g\n~%s %.4f %.6g\n", name, all[0] / rounds * 1000, check, name, all[all.size() / 2] / rounds * 1000, check); // the quickest, and the one in the middle
  fflush(stdout);
}
int main() {
  const int N = 16384, M = 1024, W = 4096;
  cudaDeviceProp prop;
  CHECK(cudaGetDeviceProperties(&prop, 0));
  printf("on %s | CUDA\n", prop.name);
  Random rng(7);
  {
    Array<int32_t> picture(1920 * 1080);
    auto f = [&] { mandelbrot<<<tiles(1920, 1080), TILE>>>(picture.p, 1920, 1080, 1000); };
    f();
    double sum = 0;
    for (int x : picture.get()) sum += x;
    report("mandelbrot", sum, 1, f);
  }
  {
    vector<Body> v;
    for (int i = 0; i < N; i++) { float x = rng.random(), y = rng.random(), z = rng.random(); v.push_back({ x, y, z, 0.001f }); }
    Array<Body> bodies(v);
    Array<Speed> speeds(N);
    auto step = [&] { attract<<<blocks(N), BLOCK>>>(bodies.p, speeds.p, N, 0.001f); move<<<blocks(N), BLOCK>>>(bodies.p, speeds.p, N, 0.001f); };
    step();
    report("nbody", bodies.get()[5].x, 1, step);
  }
  {
    vector<float> x(M * M), y(M * M);
    for (int i = 0; i < M; i++) for (int j = 0; j < M; j++) { x[i * M + j] = float((i * 7 + j * 3) % 10); y[i * M + j] = float((i + j * 5) % 7); }
    Array<float> a(x), b(y), c(M * M);
    auto f = [&] { product<<<tiles(M, M), TILE>>>(a.p, b.p, c.p, M); };
    f();
    report("product", c.get()[17 * M + 33], 1, f);
  }
  {
    vector<float> v(W * W);
    for (int y = 0; y < W; y++) for (int x = 0; x < W; x++) v[y * W + x] = float((x * 13 + y * 7) % 256);
    Array<float> src(v), dst(W * W);
    auto f = [&] { blur<<<tiles(W - 4, W - 4), TILE>>>(src.p, dst.p, W, W); };
    f();
    report("blur", dst.get()[1000 * W + 1000], 1, f);
  }
  {
    vector<uint8_t> v(W * W);
    for (int64_t y = 0; y < W; y++) for (int64_t x = 0; x < W; x++) v[y * W + x] = (x * x + y * 31 + x * y) % 7 < 3;
    Array<uint8_t> one(v), two(W * W);
    auto go = [&](uint8_t* from, uint8_t* to) { life<<<tiles(W, W), TILE>>>(from, to, W, W); };
    go(one.p, two.p);
    double sum = 0;
    for (int x : two.get()) sum += x;
    report("life", sum, 10, [&] { for (int k = 0; k < 5; k++) { go(one.p, two.p); go(two.p, one.p); } });
  }
  {
    const int n = 1000000;
    vector<Particle> v;
    for (int i = 0; i < n; i++) { float x = rng.random(), y = rng.random(); v.push_back({ x, y, 0, 0 }); }
    Array<Particle> ps(v);
    Array<Body> suns(vector<Body>{ { 0.3f, 0.3f, 0, 0.01f }, { 0.7f, 0.4f, 0, 0.02f }, { 0.5f, 0.8f, 0, 0.01f }, { 0.2f, 0.7f, 0, 0.005f } });
    auto f = [&] { particles<<<blocks(n), BLOCK>>>(ps.p, suns.p, n, 4, 0.001f); };
    f();
    report("particles", ps.get()[77].x, 10, [&] { for (int k = 0; k < 10; k++) f(); });
  }
}
