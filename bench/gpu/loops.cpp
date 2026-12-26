// The loops of loops.cyp in C++, as one would write them there: g++ -O3 -march=native [-fopenmp]
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <functional>
#include <vector>
using std::vector;
struct Body { float x, y, z, mass; };
struct Speed { float x, y, z; };
struct Particle { float x, y, vx, vy; };

static void mandelbrot(vector<int32_t>& out, int w, int h, int64_t limit) {
#pragma omp parallel for schedule(dynamic, 8)
  for (int y = 0; y < h; y++)
    for (int x = 0; x < w; x++) {
      float cx = float(x) / float(w) * 3.5f - 2.5f, cy = float(y) / float(h) * 2.0f - 1.0f, a = 0, b = 0;
      int64_t n = 0;
      while (n < limit && a * a + b * b <= 4.0f) { float t = a * a - b * b + cx; b = 2.0f * a * b + cy; a = t; n++; }
      out[(size_t)y * w + x] = (int32_t)n;
    }
}
static void attract(const vector<Body>& bodies, vector<Speed>& speeds, float dt) {
  const int n = (int)bodies.size();
#pragma omp parallel for
  for (int i = 0; i < n; i++) {
    const Body me = bodies[i];
    float x = 0, y = 0, z = 0;
    for (const Body& o : bodies) {
      float dx = o.x - me.x, dy = o.y - me.y, dz = o.z - me.z, d = dx * dx + dy * dy + dz * dz + 0.0001f, f = o.mass / (d * std::sqrt(d));
      x += dx * f; y += dy * f; z += dz * f;
    }
    speeds[i].x += x * dt; speeds[i].y += y * dt; speeds[i].z += z * dt;
  }
}
static void move(vector<Body>& bodies, const vector<Speed>& speeds, float dt) {
#pragma omp parallel for
  for (int i = 0; i < (int)bodies.size(); i++) { bodies[i].x += speeds[i].x * dt; bodies[i].y += speeds[i].y * dt; bodies[i].z += speeds[i].z * dt; }
}
static void product(const vector<float>& a, const vector<float>& b, vector<float>& c, int n) { // the order that suits a processor
#pragma omp parallel for
  for (int i = 0; i < n; i++) {
    float* row = &c[(size_t)i * n];
    std::fill(row, row + n, 0.0f);
    for (int k = 0; k < n; k++) {
      const float x = a[(size_t)i * n + k];
      const float* other = &b[(size_t)k * n];
      for (int j = 0; j < n; j++) row[j] += x * other[j];
    }
  }
}
static void blur(const vector<float>& src, vector<float>& dst, int w, int h) {
  static const float weights[5] = { 1, 4, 6, 4, 1 };
#pragma omp parallel for
  for (int y = 2; y < h - 2; y++)
    for (int x = 2; x < w - 2; x++) {
      float s = 0;
      for (int dy = 0; dy < 5; dy++) for (int dx = 0; dx < 5; dx++) s += src[(size_t)(y + dy - 2) * w + x + dx - 2] * weights[dy] * weights[dx];
      dst[(size_t)y * w + x] = s / 256.0f;
    }
}
static void life(const vector<uint8_t>& old, vector<uint8_t>& now, int w, int h) {
#pragma omp parallel for
  for (int y = 0; y < h; y++) {
    const uint8_t *up = &old[(size_t)((y + h - 1) % h) * w], *me = &old[(size_t)y * w], *down = &old[(size_t)((y + 1) % h) * w];
    for (int x = 0; x < w; x++) {
      int l = (x + w - 1) % w, r = (x + 1) % w, n = up[l] + up[x] + up[r] + me[l] + me[r] + down[l] + down[x] + down[r];
      now[(size_t)y * w + x] = n == 3 || (n == 2 && me[x] == 1);
    }
  }
}
static void particles(vector<Particle>& ps, const vector<Body>& suns, float dt) {
#pragma omp parallel for
  for (int i = 0; i < (int)ps.size(); i++) {
    Particle p = ps[i];
    for (const Body& s : suns) {
      float dx = s.x - p.x, dy = s.y - p.y, d = dx * dx + dy * dy + 0.01f, f = s.mass * dt / (d * std::sqrt(d));
      p.vx += dx * f; p.vy += dy * f;
    }
    p.x += p.vx * dt; p.y += p.vy * dt;
    if (p.x < 0 || p.x > 1) p.vx = -p.vx;
    if (p.y < 0 || p.y > 1) p.vy = -p.vy;
    ps[i] = p;
  }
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
  f();
  double best = 1e9, until = now() + 4;
  for (int k = 0; k < 200; k++) {
    double t = now();
    f();
    best = std::min(best, now() - t);
    if (k >= 1 && now() > until) break;
  }
  printf("%s %.4f %.6g\n", name, best / rounds * 1000, check);
  fflush(stdout);
}
int main() {
  const int N = 16384, M = 1024, W = 4096;
  Random rng(7);
  vector<int32_t> picture(1920 * 1080);
  mandelbrot(picture, 1920, 1080, 1000);
  double sum = 0;
  for (int x : picture) sum += x;
  report("mandelbrot", sum, 1, [&] { mandelbrot(picture, 1920, 1080, 1000); });
  vector<Body> bodies;
  for (int i = 0; i < N; i++) { float x = rng.random(), y = rng.random(), z = rng.random(); bodies.push_back({ x, y, z, 0.001f }); }
  vector<Speed> speeds(N);
  auto step = [&] { attract(bodies, speeds, 0.001f); move(bodies, speeds, 0.001f); };
  step();
  report("nbody", bodies[5].x, 1, step);
  vector<float> a(M * M), b(M * M), c(M * M);
  for (int i = 0; i < M; i++) for (int j = 0; j < M; j++) { a[i * M + j] = float((i * 7 + j * 3) % 10); b[i * M + j] = float((i + j * 5) % 7); }
  product(a, b, c, M);
  report("product", c[17 * M + 33], 1, [&] { product(a, b, c, M); });
  vector<float> src(W * W), dst(W * W);
  for (int y = 0; y < W; y++) for (int x = 0; x < W; x++) src[y * W + x] = float((x * 13 + y * 7) % 256);
  blur(src, dst, W, W);
  report("blur", dst[1000 * W + 1000], 1, [&] { blur(src, dst, W, W); });
  vector<uint8_t> one(W * W), two(W * W);
  for (int64_t y = 0; y < W; y++) for (int64_t x = 0; x < W; x++) one[y * W + x] = (x * x + y * 31 + x * y) % 7 < 3;
  life(one, two, W, W);
  sum = 0;
  for (int x : two) sum += x;
  report("life", sum, 10, [&] { for (int k = 0; k < 5; k++) { life(one, two, W, W); life(two, one, W, W); } });
  vector<Particle> ps;
  for (int i = 0; i < 1000000; i++) { float x = rng.random(), y = rng.random(); ps.push_back({ x, y, 0, 0 }); }
  vector<Body> suns = { { 0.3f, 0.3f, 0, 0.01f }, { 0.7f, 0.4f, 0, 0.02f }, { 0.5f, 0.8f, 0, 0.01f }, { 0.2f, 0.7f, 0, 0.005f } };
  particles(ps, suns, 0.001f);
  report("particles", ps[77].x, 10, [&] { for (int k = 0; k < 10; k++) particles(ps, suns, 0.001f); });
}
