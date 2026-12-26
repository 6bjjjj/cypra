// The three expressions of chains.cyp, each in three ways: the kernel that an expert writes for it (`axpy`), cuBLAS where it has the operations (`axpy_cublas`), and Thrust with one
// call for every operation (`axpy_thrust`). The arrays in between are there already, so that only the calculation is measured.
//     nvcc -O3 -std=c++17 -use_fast_math chains.cu -lcublas -o chains
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cublas_v2.h>
#include <cuda_runtime.h>
#include <functional>
#include <thrust/execution_policy.h>
#include <thrust/functional.h>
#include <thrust/inner_product.h>
#include <thrust/reduce.h>
#include <thrust/transform.h>
#include <vector>
using std::vector;
#define CHECK(x) do { auto e_ = (x); if (int(e_) != 0) { fprintf(stderr, "%s:%d: error %d\n", __FILE__, __LINE__, int(e_)); exit(1); } } while (0)

// Memory on the card that is filled from, and copied back to, a vector
template <class T> struct Array {
  T* p; size_t n;
  explicit Array(size_t n) : n(n) { CHECK(cudaMalloc(&p, n * sizeof(T))); CHECK(cudaMemset(p, 0, n * sizeof(T))); }
  explicit Array(const vector<T>& v) : Array(v.size()) { CHECK(cudaMemcpy(p, v.data(), n * sizeof(T), cudaMemcpyHostToDevice)); }
  Array(const Array&) = delete;
  ~Array() { cudaFree(p); }
  T at(size_t i) const { T x; CHECK(cudaMemcpy(&x, p + i, sizeof(T), cudaMemcpyDeviceToHost)); return x; }
};
constexpr int BLOCK = 256;
static int blocks(size_t n) { return int((n + BLOCK - 1) / BLOCK); }

__global__ void axpy(const float* __restrict__ x, const float* __restrict__ z, float* __restrict__ y, int n, float a, float b, float c) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i < n) y[i] = fmaf(a, x[i], fmaf(b, z[i], -c));
}
__global__ void gauss(const float* __restrict__ x, const float* __restrict__ z, float* __restrict__ y, int n) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  const float v = x[i];
  y[i] = fmaf(expf(-(v * v) * 0.5f), z[i], sqrtf(v + 1.0f));
}
// Every block adds up `rounds` times 256 numbers; the processor adds up the results of the blocks, which it sees without a copy
__global__ void distance_parts(const float* __restrict__ p, const float* __restrict__ q, float* __restrict__ parts, int n, int rounds) {
  __shared__ float rows[BLOCK / 32];
  const int me = threadIdx.x;
  int i = blockIdx.x * rounds * BLOCK + me;
  float s = 0;
#pragma unroll 8
  for (int k = 0; k < rounds; k++) {
    if (i < n) { float d = p[i] - q[i]; s = fmaf(d, d, s); }
    i += BLOCK;
  }
#pragma unroll
  for (int w = 16; w > 0; w /= 2) s += __shfl_xor_sync(0xFFFFFFFFu, s, w);
  if (me % 32 == 0) rows[me / 32] = s;
  __syncthreads();
  if (me == 0) {
    float t = 0;
#pragma unroll
    for (int k = 0; k < BLOCK / 32; k++) t += rows[k];
    parts[blockIdx.x] = t;
  }
}

// One operation of the libraries
struct Times { float k; __host__ __device__ float operator()(float x) const { return k * x; } };
struct Plus { float k; __host__ __device__ float operator()(float x) const { return x + k; } };
struct Exp { __host__ __device__ float operator()(float x) const { return expf(x); } };
struct Sqrt { __host__ __device__ float operator()(float x) const { return sqrtf(x); } };
struct Square { __host__ __device__ float operator()(float a, float b) const { float d = a - b; return d * d; } };

struct Random { // as gpu.Random
  uint32_t a, b;
  static uint32_t mix(uint32_t x) { x = (x ^ (x >> 16)) * 0x7FEB352Du; x = (x ^ (x >> 15)) * 0x846CA68Bu; return x ^ (x >> 16); }
  explicit Random(uint32_t seed) { a = mix(seed + 0x9E3779B9u); b = mix(a) | 1; a = mix(b + 0x85EBCA6Bu); }
  uint32_t bits() { uint32_t old = a; a = old * 747796405u + b; uint32_t w = ((old >> ((old >> 28) + 4)) ^ old) * 277803737u; return (w >> 22) ^ w; }
};
static double timed(const std::function<void()>& f) {
  using clock = std::chrono::steady_clock;
  auto now = [] { return std::chrono::duration<double>(clock::now().time_since_epoch()).count(); };
  f();
  CHECK(cudaDeviceSynchronize());
  double best = 1e9, until = now() + 1.5;
  for (int k = 0; k < 200; k++) {
    double t = now();
    f();
    CHECK(cudaDeviceSynchronize());
    best = std::min(best, now() - t);
    if (k >= 1 && now() > until) break;
  }
  CHECK(cudaGetLastError());
  return best * 1000;
}
static void report(const char* name, double ms, double check) {
  printf("%s %.4f %.6g\n", name, ms, check);
  fflush(stdout);
}
int main() {
  const int N = 1 << 24;
  cudaDeviceProp prop;
  CHECK(cudaGetDeviceProperties(&prop, 0));
  printf("on %s | CUDA\n", prop.name);
  cublasHandle_t blas;
  CHECK(cublasCreate(&blas));
  Random rng(7);
  vector<float> v(N), u(N);
  for (float& a : v) a = float(rng.bits() % 1000) / 1024.0f;
  for (float& a : u) a = float(rng.bits() % 1000) / 1024.0f;
  Array<float> x(v), z(u), y(N), t(N), s(N);
  const auto on = thrust::device;
  double ms;

  ms = timed([&] { axpy<<<blocks(N), BLOCK>>>(x.p, z.p, y.p, N, 1.5f, 0.25f, 3.0f); });
  report("axpy", ms, y.at(1000));
  ms = timed([&] {
    const float a = 1.5f, b = 0.25f;
    CHECK(cublasScopy(blas, N, x.p, 1, y.p, 1));
    CHECK(cublasSscal(blas, N, &a, y.p, 1));
    CHECK(cublasSaxpy(blas, N, &b, z.p, 1, y.p, 1));
    thrust::transform(on, y.p, y.p + N, y.p, Plus{-3.0f});     // it has nothing for a number that is added
  });
  report("axpy_cublas", ms, y.at(1000));
  ms = timed([&] {
    thrust::transform(on, x.p, x.p + N, t.p, Times{1.5f});
    thrust::transform(on, z.p, z.p + N, s.p, Times{0.25f});
    thrust::transform(on, t.p, t.p + N, s.p, t.p, thrust::plus<float>());
    thrust::transform(on, t.p, t.p + N, y.p, Plus{-3.0f});
  });
  report("axpy_thrust", ms, y.at(1000));

  // the quicker one of the kernel above and Thrust's own single pass
  const int rounds = 16, many = (N + rounds * BLOCK - 1) / (rounds * BLOCK);
  float* parts;
  CHECK(cudaHostAlloc(&parts, many * sizeof(float), cudaHostAllocDefault));
  double sum = 0;
  const double own = timed([&] {
    distance_parts<<<many, BLOCK>>>(x.p, z.p, parts, N, rounds);
    CHECK(cudaDeviceSynchronize());
    sum = 0;
    for (int i = 0; i < many; i++) sum += parts[i];
  });
  const double check = sum / 1e6;
  const double pass = timed([&] { sum = thrust::inner_product(on, x.p, x.p + N, z.p, 0.0f, thrust::plus<float>(), Square()); });
  report("distance", std::min(own, pass), check);
  ms = timed([&] {
    const float minus = -1;
    float r;
    CHECK(cublasScopy(blas, N, x.p, 1, t.p, 1));
    CHECK(cublasSaxpy(blas, N, &minus, z.p, 1, t.p, 1));
    CHECK(cublasSdot(blas, N, t.p, 1, t.p, 1, &r));
    sum = r;
  });
  report("distance_cublas", ms, sum / 1e6);
  ms = timed([&] {
    thrust::transform(on, x.p, x.p + N, z.p, t.p, thrust::minus<float>());
    thrust::transform(on, t.p, t.p + N, t.p, s.p, thrust::multiplies<float>());
    sum = thrust::reduce(on, s.p, s.p + N);
  });
  report("distance_thrust", ms, sum / 1e6);

  ms = timed([&] { gauss<<<blocks(N), BLOCK>>>(x.p, z.p, y.p, N); });
  report("gauss", ms, y.at(1000));
  ms = timed([&] {
    thrust::transform(on, x.p, x.p + N, x.p, t.p, thrust::multiplies<float>());
    thrust::transform(on, t.p, t.p + N, t.p, thrust::negate<float>());
    thrust::transform(on, t.p, t.p + N, t.p, Times{0.5f});
    thrust::transform(on, t.p, t.p + N, t.p, Exp());
    thrust::transform(on, t.p, t.p + N, z.p, t.p, thrust::multiplies<float>());
    thrust::transform(on, x.p, x.p + N, s.p, Plus{1.0f});
    thrust::transform(on, s.p, s.p + N, s.p, Sqrt());
    thrust::transform(on, t.p, t.p + N, s.p, y.p, thrust::plus<float>());
  });
  report("gauss_thrust", ms, y.at(1000));
  cudaFreeHost(parts);
  cublasDestroy(blas);
}
