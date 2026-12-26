// What CUDA is used for: sums, running sums, histograms, sparse matrices, products of matrices in CUDA C++, as one writes them there: nvcc -O3 -std=c++17 more.cu -lcublas
#include <thread>
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cuda_runtime.h>
#include <functional>
#include <vector>
#include <cublas_v2.h>
#include <thrust/execution_policy.h>
#include <thrust/reduce.h>
#include <thrust/scan.h>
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

__global__ void count(const uint32_t* __restrict__ keys, uint32_t* hist, int n) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i < n) atomicAdd(&hist[keys[i] % 256], 1u);
}
__global__ void sparse(const uint32_t* __restrict__ start, const uint32_t* __restrict__ column, const float* __restrict__ value, const float* __restrict__ x, float* __restrict__ y, int n) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  float s = 0;
  for (uint32_t k = start[i]; k < start[i + 1]; k++) s += value[k] * x[column[k]];
  y[i] = s;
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
  const int N = 1 << 24, M = 1024, R = 1000000;
  cudaDeviceProp prop;
  CHECK(cudaGetDeviceProperties(&prop, 0));
  printf("on %s | CUDA\n", prop.name);
  Random rng(7);
  {
    vector<float> v(N);
    for (int i = 0; i < N; i++) v[i] = float(rng.bits() % 1000) / 1024.0f;
    Array<float> a(v), out(N);
    double total = 0;
    float sum = thrust::reduce(thrust::device, a.p, a.p + N);
    report("sum", sum / 1e6, 1, [&] { total += thrust::reduce(thrust::device, a.p, a.p + N); });
    thrust::inclusive_scan(thrust::device, a.p, a.p + N, out.p);
    report("running_sum", out.get()[1000], 1, [&] { thrust::inclusive_scan(thrust::device, a.p, a.p + N, out.p); });
  }
  {
    vector<uint32_t> v(N);
    for (int i = 0; i < N; i++) v[i] = rng.bits();
    Array<uint32_t> keys(v), hist(256);
    auto f = [&] { CHECK(cudaMemsetAsync(hist.p, 0, 1024)); count<<<blocks(N), BLOCK>>>(keys.p, hist.p, N); };
    f();
    report("histogram", hist.get()[17], 1, f);
  }
  {
    vector<uint32_t> start(R + 1), column;
    vector<float> value, x(R);
    for (int i = 0; i < R; i++) { start[i] = uint32_t(column.size()); x[i] = float(i % 13); for (uint32_t k = 0, m = 4 + rng.bits() % 25; k < m; k++) { column.push_back(rng.bits() % R); value.push_back(float(k + 1)); } }
    start[R] = uint32_t(column.size());
    Array<uint32_t> s(start), c(column);
    Array<float> v(value), in(x), out(R);
    auto f = [&] { sparse<<<blocks(R), BLOCK>>>(s.p, c.p, v.p, in.p, out.p, R); };
    f();
    report("sparse", out.get()[12345], 1, f);
  }
  {
    vector<float> x(M * M), y(M * M);
    for (int i = 0; i < M; i++) for (int j = 0; j < M; j++) { x[i * M + j] = float((i * 7 + j * 3) % 10); y[i * M + j] = float((i + j * 5) % 7); }
    Array<float> a(x), b(y), c(M * M);
    cublasHandle_t h;
    cublasCreate(&h);
    const float one = 1, zero = 0;
    auto f = [&] { cublasSgemm(h, CUBLAS_OP_N, CUBLAS_OP_N, M, M, M, &one, b.p, M, a.p, M, &zero, c.p, M); };     // columns first there: b @ a of the turned ones
    f();
    report("library_product", c.get()[17 * M + 33], 1, f);
  }
}
