// The strongest CUDA C++ that we know for the eleven calculations: NVIDIA's own libraries where there is one (CUB, cuSPARSE, cuBLAS), and loops as an expert writes them:
// memory that a block shares, several rounds without a jump, eight cells in one number. Where there are several ways all of them run, and the quickest one counts.
//     nvcc -O3 -std=c++17 -use_fast_math -arch=native max.cu -lcublas -lcusparse -o max
#include <thread>
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cublas_v2.h>
#include <cub/cub.cuh>
#include <cuda_runtime.h>
#include <cusparse.h>
#include <functional>
#include <string>
#include <thrust/execution_policy.h>
#include <thrust/reduce.h>
#include <thrust/scan.h>
#include <utility>
#include <vector>
using std::vector;
#define CHECK(x) do { auto e_ = (x); if (int(e_) != 0) { fprintf(stderr, "%s:%d: error %d\n", __FILE__, __LINE__, int(e_)); exit(1); } } while (0)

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


// x * x is needed only inside of sums; four rounds go without a jump
__global__ void mandelbrot(int32_t* __restrict__ out, int w, int h, int limit) {
  int x = blockIdx.x * blockDim.x + threadIdx.x, y = blockIdx.y * blockDim.y + threadIdx.y;
  if (x >= w || y >= h) return;
  float cx = float(x) / float(w) * 3.5f - 2.5f, cy = float(y) / float(h) * 2.0f - 1.0f, a = 0, b = 0;
  int n = 0;
  bool on = true;
  while (on && limit - n >= 4) {
#pragma unroll
    for (int u = 0; u < 4; u++) {
      float bb = b * b;
      on = on && fmaf(a, a, bb) <= 4.0f;
      n += on;
      float t = fmaf(a, a, -bb) + cx;
      b = fmaf(a + a, b, cy);
      a = t;
    }
  }
  if (on) while (n < limit && a * a + b * b <= 4.0f) { float t = a * a - b * b + cx; b = 2.0f * a * b + cy; a = t; n++; }
  out[y * w + x] = n;
}
// four numbers in one instruction, and the card's own 1 / sqrt(x)
__global__ void attract(const float4* __restrict__ bodies, float4* __restrict__ speeds, int n, float dt) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  const float4 me = bodies[i];
  float x = 0, y = 0, z = 0;
#pragma unroll 8
  for (int j = 0; j < n; j++) {
    const float4 o = bodies[j];
    float dx = o.x - me.x, dy = o.y - me.y, dz = o.z - me.z, r = rsqrtf(fmaf(dx, dx, fmaf(dy, dy, fmaf(dz, dz, 0.0001f)))), f = o.w * r * r * r;
    x = fmaf(dx, f, x); y = fmaf(dy, f, y); z = fmaf(dz, f, z);
  }
  float4 v = speeds[i];
  v.x += x * dt; v.y += y * dt; v.z += z * dt;
  speeds[i] = v;
}
__global__ void move(float4* __restrict__ bodies, const float4* __restrict__ speeds, int n, float dt) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  float4 p = bodies[i], v = speeds[i];
  p.x += v.x * dt; p.y += v.y * dt; p.z += v.z * dt;
  bodies[i] = p;
}
// 1 4 6 4 1 in both directions, one after the other: 10 products instead of 25. A block makes 64 x 64 pixels in its shared memory
__global__ void blur_apart(const float* __restrict__ src, float* __restrict__ dst, int w, int h) {
  constexpr int S = 64;
  __shared__ float s[S + 4][S + 4], across[S + 4][S];
  const int x0 = blockIdx.x * S, y0 = blockIdx.y * S, me = threadIdx.x;
  for (int i = me; i < (S + 4) * (S + 4); i += 256) { int y = min(y0 + i / (S + 4), h - 1), x = min(x0 + i % (S + 4), w - 1); s[i / (S + 4)][i % (S + 4)] = src[y * w + x]; }
  __syncthreads();
  for (int i = me; i < (S + 4) * S; i += 256) { const float* p = &s[i / S][i % S]; across[i / S][i % S] = p[0] + p[4] + 4.0f * (p[1] + p[3]) + 6.0f * p[2]; }
  __syncthreads();
  for (int i = me; i < S * S; i += 256) {
    int y = i / S, x = i % S;
    if (y0 + y + 2 < h - 2 && x0 + x + 2 < w - 2)
      dst[(y0 + y + 2) * w + x0 + x + 2] = (across[y][x] + across[y + 4][x] + 4.0f * (across[y + 1][x] + across[y + 3][x]) + 6.0f * across[y + 2][x]) * (1.0f / 256.0f);
  }
}
__global__ void blur_plain(const float* __restrict__ src, float* __restrict__ dst, int w, int h) {
  int x = blockIdx.x * blockDim.x + threadIdx.x + 2, y = blockIdx.y * blockDim.y + threadIdx.y + 2;
  if (x >= w - 2 || y >= h - 2) return;
  float row[5];
#pragma unroll
  for (int k = 0; k < 5; k++) { const float* p = src + (y + k - 2) * w + x; row[k] = p[-2] + p[2] + 4.0f * (p[-1] + p[1]) + 6.0f * p[0]; }
  dst[y * w + x] = (row[0] + row[4] + 4.0f * (row[1] + row[3]) + 6.0f * row[2]) * (1.0f / 256.0f);
}
// eight cells in one number of 64 bits; w is a multiple of 8
__global__ void life(const uint64_t* __restrict__ old, uint64_t* __restrict__ now, int w, int h) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= w * h) return;
  int y = i / w, x = i % w, l = x ? x - 1 : w - 1, r = x + 1 < w ? x + 1 : 0;
  const uint64_t *up = old + (y ? y - 1 : h - 1) * w, *me = old + y * w, *down = old + (y + 1 < h ? y + 1 : 0) * w;
  auto beside = [&](const uint64_t* p, uint64_t m) { return (m << 8 | p[l] >> 56) + (m >> 8 | p[r] << 56); };
  uint64_t a = up[x], b = me[x], c = down[x], n = a + c + beside(up, a) + beside(me, b) + beside(down, c), t = (n | b) ^ 0x0303030303030303ull;
  now[i] = (~(t + 0x7F7F7F7F7F7F7F7Full) >> 7) & 0x0101010101010101ull;
}
__global__ void particles(float4* __restrict__ ps, const float4* __restrict__ suns, int n, int m, float dt) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  float4 p = ps[i];
  for (int j = 0; j < m; j++) {
    const float4 s = suns[j];
    float dx = s.x - p.x, dy = s.y - p.y, r = rsqrtf(fmaf(dx, dx, fmaf(dy, dy, 0.01f))), f = s.w * dt * r * r * r;
    p.z = fmaf(dx, f, p.z); p.w = fmaf(dy, f, p.w);
  }
  p.x += p.z * dt; p.y += p.w * dt;
  if (p.x < 0 || p.x > 1) p.z = -p.z;
  if (p.y < 0 || p.y > 1) p.w = -p.w;
  ps[i] = p;
}
// every block counts in its own memory first
__global__ void count_near(const uint32_t* __restrict__ keys, uint32_t* __restrict__ hist, int n) {
  __shared__ uint32_t near_[256];
  near_[threadIdx.x] = 0;
  __syncthreads();
  constexpr int PIECES = 64;
  size_t first = size_t(blockIdx.x) * PIECES * 256 + threadIdx.x;
#pragma unroll 8
  for (int k = 0; k < PIECES; k++) { size_t i = first + size_t(k) * 256; if (i < size_t(n)) atomicAdd(&near_[keys[i] & 255], 1u); }
  __syncthreads();
  atomicAdd(&hist[threadIdx.x], near_[threadIdx.x]);
}

struct Random { // as gpu.Random
  uint32_t a, b;
  static uint32_t mix(uint32_t x) { x = (x ^ (x >> 16)) * 0x7FEB352Du; x = (x ^ (x >> 15)) * 0x846CA68Bu; return x ^ (x >> 16); }
  explicit Random(uint32_t seed) { a = mix(seed + 0x9E3779B9u); b = mix(a) | 1; a = mix(b + 0x85EBCA6Bu); }
  uint32_t bits() { uint32_t old = a; a = old * 747796405u + b; uint32_t w = ((old >> ((old >> 28) + 4)) ^ old) * 277803737u; return (w >> 22) ^ w; }
  float random() { return float(bits() >> 8) * 5.9604644775390625e-8f; }
};
// Runs every way for a while; the quickest counts
static void report(const char* name, double check, int rounds, const vector<std::pair<const char*, std::function<void()>>>& ways) {
  using clock = std::chrono::steady_clock;
  auto now = [] { return std::chrono::duration<double>(clock::now().time_since_epoch()).count(); };
  double quick = 1e9, middle = 1e9;
  std::string text;
  for (auto& [way, f] : ways) {
    std::this_thread::sleep_for(std::chrono::seconds(1)); // the card is allowed 70 W: every calculation of every program starts after the same rest
    f();
    CHECK(cudaDeviceSynchronize());
    vector<double> all;
    for (const double until = now() + 1; all.size() < 2 || now() < until;) {
      double t = now();
      f();
      CHECK(cudaDeviceSynchronize());
      all.push_back(now() - t);
    }
    std::sort(all.begin(), all.end());
    char one[100];
    snprintf(one, sizeof one, " %s=%.4f", way, all[0] / rounds * 1000);
    text += one;
    quick = std::min(quick, all[0]);
    middle = std::min(middle, all[all.size() / 2]);
  }
  CHECK(cudaGetLastError());
  printf("%s %.4f %.6g %s\n~%s %.4f %.6g\n", name, quick / rounds * 1000, check, text.c_str(), name, middle / rounds * 1000, check);
  fflush(stdout);
}
int main() {
  const int M = 1024, W = 4096, R = 1000000, S = 1 << 24;
  cudaDeviceProp prop;
  CHECK(cudaGetDeviceProperties(&prop, 0));
  printf("on %s | CUDA\n", prop.name);
  cublasHandle_t blas;
  CHECK(cublasCreate(&blas));
  const float one = 1, zero = 0;
  {
    Random rng(7);
    {
      Array<int32_t> picture(1920 * 1080);
      auto f = [&] { mandelbrot<<<tiles(1920, 1080), TILE>>>(picture.p, 1920, 1080, 1000); };
      f();
      double sum = 0;
      for (int x : picture.get()) sum += x;
      report("mandelbrot", sum, 1, { { "four_rounds", f } });
    }
    {
      const int N = 16384;
      vector<float4> v;
      for (int i = 0; i < N; i++) { float x = rng.random(), y = rng.random(), z = rng.random(); v.push_back({ x, y, z, 0.001f }); }
      Array<float4> bodies(v), speeds(N);
      auto step = [&] { attract<<<blocks(N), BLOCK>>>(bodies.p, speeds.p, N, 0.001f); move<<<blocks(N), BLOCK>>>(bodies.p, speeds.p, N, 0.001f); };
      step();
      report("nbody", bodies.get()[5].x, 1, { { "rsqrt", step } });
    }
    vector<float> x(M * M), y(M * M);
    for (int i = 0; i < M; i++) for (int j = 0; j < M; j++) { x[i * M + j] = float((i * 7 + j * 3) % 10); y[i * M + j] = float((i + j * 5) % 7); }
    Array<float> a(x), b(y), c(M * M);
    auto f = [&] { CHECK(cublasSgemm(blas, CUBLAS_OP_N, CUBLAS_OP_N, M, M, M, &one, b.p, M, a.p, M, &zero, c.p, M)); };
    f();
    report("product", c.get()[17 * M + 33], 1, { { "cuBLAS", f } });
    report("library_product", c.get()[17 * M + 33], 1, { { "cuBLAS", f } });
    {
      vector<float> v(W * W);
      for (int y = 0; y < W; y++) for (int x = 0; x < W; x++) v[y * W + x] = float((x * 13 + y * 7) % 256);
      Array<float> src(v), dst(W * W);
      auto apart = [&] { blur_apart<<<dim3((W - 4 + 63) / 64, (W - 4 + 63) / 64), 256>>>(src.p, dst.p, W, W); };
      auto plain = [&] { blur_plain<<<tiles(W - 4, W - 4), TILE>>>(src.p, dst.p, W, W); };
      apart();
      float check = dst.get()[1000 * W + 1000];
      report("blur", check, 1, { { "shared", apart }, { "plain", plain } });
    }
    {
      vector<uint64_t> v(W * W / 8);
      for (int64_t y = 0; y < W; y++) for (int64_t x = 0; x < W; x++) reinterpret_cast<uint8_t*>(v.data())[y * W + x] = (x * x + y * 31 + x * y) % 7 < 3;
      Array<uint64_t> one(v), two(W * W / 8);
      auto go = [&](uint64_t* from, uint64_t* to) { life<<<blocks(W * W / 8), BLOCK>>>(from, to, W / 8, W); };
      go(one.p, two.p);
      double sum = 0;
      for (uint64_t x : two.get()) sum += __builtin_popcountll(x);
      report("life", sum, 10, { { "eight_at_once", [&] { for (int k = 0; k < 5; k++) { go(one.p, two.p); go(two.p, one.p); } } } });
    }
    {
      const int n = 1000000;
      vector<float4> v;
      for (int i = 0; i < n; i++) { float x = rng.random(), y = rng.random(); v.push_back({ x, y, 0, 0 }); }
      Array<float4> ps(v);
      Array<float4> suns(vector<float4>{ { 0.3f, 0.3f, 0, 0.01f }, { 0.7f, 0.4f, 0, 0.02f }, { 0.5f, 0.8f, 0, 0.01f }, { 0.2f, 0.7f, 0, 0.005f } });
      auto f = [&] { particles<<<blocks(n), BLOCK>>>(ps.p, suns.p, n, 4, 0.001f); };
      f();
      report("particles", ps.get()[77].x, 10, { { "float4", [&] { for (int k = 0; k < 10; k++) f(); } } });
    }
  }
  {
    Random rng(7);
    {
      vector<float> v(S);
      for (int i = 0; i < S; i++) v[i] = float(rng.bits() % 1000) / 1024.0f;
      Array<float> a(v), out(S), total(1);
      size_t bytes = 0, more = 0;
      CHECK(cub::DeviceReduce::Sum(nullptr, bytes, a.p, total.p, S));
      CHECK(cub::DeviceScan::InclusiveSum(nullptr, more, a.p, out.p, S));
      Array<char> room(std::max(bytes, more) + 16);
      double all = 0;
      auto cub_sum = [&] { size_t b = bytes; CHECK(cub::DeviceReduce::Sum(room.p, b, a.p, total.p, S)); float x; CHECK(cudaMemcpy(&x, total.p, 4, cudaMemcpyDeviceToHost)); all += x; };
      cub_sum();
      report("sum", all / 1e6, 1, { { "CUB", cub_sum }, { "thrust", [&] { all += thrust::reduce(thrust::device, a.p, a.p + S); } } });
      auto cub_scan = [&] { size_t b = more; CHECK(cub::DeviceScan::InclusiveSum(room.p, b, a.p, out.p, S)); };
      cub_scan();
      float check = out.get()[1000];
      report("running_sum", check, 1, { { "CUB", cub_scan }, { "thrust", [&] { thrust::inclusive_scan(thrust::device, a.p, a.p + S, out.p); } } });
    }
    {
      vector<uint32_t> v(S);
      for (int i = 0; i < S; i++) v[i] = rng.bits();
      Array<uint32_t> keys(v), hist(256);
      auto near_ = [&] { CHECK(cudaMemsetAsync(hist.p, 0, 1024)); count_near<<<(S + 16383) / 16384, 256>>>(keys.p, hist.p, S); };
      // the lowest byte of every key is a "colour" of a picture with four of them
      int levels[1] = { 257 }, low[1] = { 0 }, high[1] = { 256 }, *into[1] = { reinterpret_cast<int*>(hist.p) };
      size_t bytes = 0;
      CHECK((cub::DeviceHistogram::MultiHistogramEven<4, 1>(nullptr, bytes, reinterpret_cast<const uint8_t*>(keys.p), into, levels, low, high, S)));
      Array<char> room(bytes + 16);
      auto cub_hist = [&] { size_t b = bytes; CHECK((cub::DeviceHistogram::MultiHistogramEven<4, 1>(room.p, b, reinterpret_cast<const uint8_t*>(keys.p), into, levels, low, high, S))); };
      cub_hist();
      uint32_t check = hist.get()[17];
      near_();
      if (hist.get()[17] != check) printf("the two histograms differ\n");
      report("histogram", check, 1, { { "CUB", cub_hist }, { "shared", near_ } });
    }
    {
      vector<uint32_t> start(R + 1), column;
      vector<float> value, x(R);
      for (int i = 0; i < R; i++) { start[i] = uint32_t(column.size()); x[i] = float(i % 13); for (uint32_t k = 0, m = 4 + rng.bits() % 25; k < m; k++) { column.push_back(rng.bits() % R); value.push_back(float(k + 1)); } }
      start[R] = uint32_t(column.size());
      Array<uint32_t> s(start), c(column);
      Array<float> v(value), in(x), out(R);
      cusparseHandle_t h;
      CHECK(cusparseCreate(&h));
      cusparseSpMatDescr_t matrix;
      cusparseDnVecDescr_t from, to;
      CHECK(cusparseCreateCsr(&matrix, R, R, column.size(), s.p, c.p, v.p, CUSPARSE_INDEX_32I, CUSPARSE_INDEX_32I, CUSPARSE_INDEX_BASE_ZERO, CUDA_R_32F));
      CHECK(cusparseCreateDnVec(&from, R, in.p, CUDA_R_32F));
      CHECK(cusparseCreateDnVec(&to, R, out.p, CUDA_R_32F));
      vector<std::pair<const char*, std::function<void()>>> ways;
      vector<Array<char>*> rooms;
      for (auto [name, how] : { std::pair("cuSPARSE_rows", CUSPARSE_SPMV_CSR_ALG1), std::pair("cuSPARSE_merge", CUSPARSE_SPMV_CSR_ALG2) }) {
        size_t bytes = 0;
        CHECK(cusparseSpMV_bufferSize(h, CUSPARSE_OPERATION_NON_TRANSPOSE, &one, matrix, from, &zero, to, CUDA_R_32F, how, &bytes));
        auto* room = new Array<char>(bytes + 16);
        rooms.push_back(room);
        CHECK(cusparseSpMV_preprocess(h, CUSPARSE_OPERATION_NON_TRANSPOSE, &one, matrix, from, &zero, to, CUDA_R_32F, how, room->p));
        auto way = how;
        ways.push_back({ name, [&, way, room] { CHECK(cusparseSpMV(h, CUSPARSE_OPERATION_NON_TRANSPOSE, &one, matrix, from, &zero, to, CUDA_R_32F, way, room->p)); } });
        ways.back().second();
      }
      float check = out.get()[12345];
      report("sparse", check, 1, ways);
    }
  }
}
