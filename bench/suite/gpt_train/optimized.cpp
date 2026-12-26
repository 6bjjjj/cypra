// Trains a small GPT on Shakespeare, character by character, on the CPU: the configuration that nanoGPT recommends for a laptop
// (4 layers, 4 heads, 128 channels, 64 characters of context, batches of 12). No library: forward and backward pass are written out.
// The program of main.cyp (bench/train/gpt.cyp) tuned by an expert, single-threaded. Every number gets its additions and
// multiplications in the same order as in main.cyp and ordinary.cpp, but built with -ffp-contract=fast a multiplication and the
// addition after it are one fused instruction: on this processor that makes the matrix kernel about 2 times faster, and it changes
// the last bits. The losses then differ from the other versions by about 1e-6 and agree in the 4 printed digits (with
// -ffp-contract=off this file gives the losses of ordinary.cpp in every bit, about 1.4 times slower). How the work is laid out:
//   * the 12 pieces of text of a step go through the network together (768 rows), so every matrix of weights is read once per
//     step instead of 12 times; the gradients of the weights still add the rows in the order of the pieces, as one piece after
//     the other does;
//   * matrix products use one kernel that keeps a tile of 4 x 64 results in vector registers and runs through the whole inner
//     dimension, in the order of the loops of the original (x[r][c] += a[r][k] * y[k][c] for k = 0, 1, ...);
//   * the transposed weights for the way back are made once per step, not once per piece of text;
//   * all memory is allocated once, before the first step.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

constexpr int LAYERS = 4, HEADS = 4, C = 128, T = 64, BATCH = 12, HEAD = C / HEADS, HIDDEN = 4 * C, R = BATCH * T;
constexpr float RATE = 1e-3f, BETA1 = 0.9f, BETA2 = 0.99f;
constexpr int STEPS = 15;

// ------------------------------------------------------------------------------------------------------------- the kernel

#if defined(__AVX512F__)
constexpr int L = 16;                                  // floats in a vector register
#elif defined(__AVX__)
constexpr int L = 8;
#else
constexpr int L = 4;
#endif
typedef float vec __attribute__((vector_size(L * sizeof(float)), aligned(sizeof(float)), may_alias));

static inline vec load(const float* p) { return *reinterpret_cast<const vec*>(p); }
static inline void store(float* p, vec v) { *reinterpret_cast<vec*>(p) = v; }

// x[r][c] += a[r][k] * y[k][c] for MR rows and NV vectors of columns, k = 0 .. inner - 1 in this order.
// x[r][c] is x[r * xr + c], a[r][k] is a[r * ar + k * ak], y[k][c] is y[k * yk + c].
template <int MR, int NV>
[[gnu::always_inline]] static inline void tile(float* x, long xr, const float* a, long ar, long ak, const float* y, long yk, long inner) {
    vec acc[MR][NV];
    for (int r = 0; r < MR; r++)
        for (int v = 0; v < NV; v++) acc[r][v] = load(x + r * xr + v * L);
    for (long k = 0; k < inner; k++) {
        vec yv[NV];
        for (int v = 0; v < NV; v++) yv[v] = load(y + k * yk + v * L);
        for (int r = 0; r < MR; r++) {
            const vec av = vec{} + a[r * ar + k * ak];
            for (int v = 0; v < NV; v++) acc[r][v] += av * yv[v];
        }
    }
    for (int r = 0; r < MR; r++)
        for (int v = 0; v < NV; v++) store(x + r * xr + v * L, acc[r][v]);
}

template <int NV>
static void column_panel(float* x, long xr, const float* a, long ar, long ak, const float* y, long yk, long rows, long inner) {
    constexpr int MR = 4;
    long r = 0;
    for (; r + MR <= rows; r += MR) tile<MR, NV>(x + r * xr, xr, a + r * ar, ar, ak, y, yk, inner);
    for (; r < rows; r++) tile<1, NV>(x + r * xr, xr, a + r * ar, ar, ak, y, yk, inner);
}

// x[rows][cols] += a[rows][inner] * y[inner][cols], every element of x with the additions in the order of k
static void gemm(float* x, long xr, const float* a, long ar, long ak, const float* y, long yk, long rows, long inner, long cols) {
    constexpr int NV = 4;
    long c = 0;
    for (; c + NV * L <= cols; c += NV * L) column_panel<NV>(x + c, xr, a, ar, ak, y + c, yk, rows, inner);
    for (; c + 2 * L <= cols; c += 2 * L) column_panel<2>(x + c, xr, a, ar, ak, y + c, yk, rows, inner);
    for (; c + L <= cols; c += L) column_panel<1>(x + c, xr, a, ar, ak, y + c, yk, rows, inner);
    for (; c < cols; c++)                              // the last columns, one number at a time
        for (long r = 0; r < rows; r++) {
            float s = x[r * xr + c];
            for (long k = 0; k < inner; k++) s += a[r * ar + k * ak] * y[k * yk + c];
            x[r * xr + c] = s;
        }
}

// out[n, m] += a[n, k] * w[k, m]
static void product(const float* a, const float* w, float* out, int n, int k, int m) { gemm(out, m, a, k, 1, w, m, n, k, m); }
// For the weights: grad[k, m] += transposed(a[n, k]) * d[n, m], the rows n in their order
static void outer(const float* a, const float* d, float* grad, int n, int k, int m) { gemm(grad, m, a, 1, k, d, m, k, n, m); }

static void transpose(const float* w, float* out, int k, int m) {
    constexpr int B = 32;                              // in blocks, so that both sides stay in the cache
    for (int i0 = 0; i0 < k; i0 += B)
        for (int j0 = 0; j0 < m; j0 += B)
            for (int i = i0; i < std::min(i0 + B, k); i++)
                for (int j = j0; j < std::min(j0 + B, m); j++) out[j * k + i] = w[i * m + j];
}

static void zero(std::vector<float>& x) { std::memset(x.data(), 0, x.size() * sizeof(float)); }

// Every row divided by its root mean square; the factors are kept for the way back
static void norm(const float* x, float* out, float* factor, int rows) {
    for (int t = 0; t < rows; t++) {
        const float* row = x + t * C;
        float s = 0;
        for (int c = 0; c < C; c++) s += row[c] * row[c];
        float f = 1.0f / std::sqrt(s / C + 1e-5f);
        factor[t] = f;
        for (int c = 0; c < C; c++) out[t * C + c] = row[c] * f;
    }
}
// d is the gradient of the normed rows, the result is added to dx
static void norm_back(const float* out, const float* factor, const float* d, float* dx, int rows) {
    for (int t = 0; t < rows; t++) {
        const float *o = out + t * C, *g = d + t * C;
        float s = 0;
        for (int c = 0; c < C; c++) s += o[c] * g[c];
        float f = factor[t], m = s / C;
        for (int c = 0; c < C; c++) dx[t * C + c] += f * (g[c] - m * o[c]);
    }
}

// ------------------------------------------------------------------------------------------------------------- the model

struct Random {
    int64_t state;
    int64_t below(int64_t n) { state = (state * 1103515245 + 12345) % 2147483648; return (state >> 8) % n; }
    float uniform() { return float(below(1 << 20)) / float(1 << 20) * 2.0f - 1.0f; }
};

// All weights in one array; the offsets of the matrices
struct Shape {
    int vocab, tokens, places, head, size;
    int q[LAYERS], k[LAYERS], v[LAYERS], o[LAYERS], up[LAYERS], down[LAYERS];
    explicit Shape(int vocab) : vocab(vocab) {
        int at = 0;
        auto take = [&](int n) { int r = at; at += n; return r; };
        tokens = take(vocab * C); places = take(T * C); head = take(C * vocab);
        for (int l = 0; l < LAYERS; l++) {
            q[l] = take(C * C); k[l] = take(C * C); v[l] = take(C * C); o[l] = take(C * C);
            up[l] = take(C * HIDDEN); down[l] = take(HIDDEN * C);
        }
        size = at;
    }
};

// What the forward pass of one layer leaves for the backward pass, for all pieces of text of a step
struct Layer {
    std::vector<float> n1, f1, q, k, v, att, o, n2, f2, h;
    Layer() : n1(R * C), f1(R), q(R * C), k(R * C), v(R * C), att(BATCH * HEADS * T * T), o(R * C), n2(R * C), f2(R), h(R * HIDDEN) {}
};

struct Model {
    const Shape& s;
    std::vector<float> grad, wt, x, begin, first, f0, dx, d, dq, dk, dv, dout, dh, logits, dlogits;
    float kt[HEAD * T], vt[HEAD * T], scores[T * T], g[T * T];
    std::vector<Layer> layers;
    double loss = 0;

    explicit Model(const Shape& s) : s(s), grad(s.size), wt(s.size), x(R * C), begin(R * C), first(R * C), f0(R), dx(R * C), d(R * C),
        dq(R * C), dk(R * C), dv(R * C), dout(R * C), dh(R * HIDDEN), logits(R * s.vocab), dlogits(R * s.vocab), layers(LAYERS) {}

    // the transposed matrices of the way back, at the same offsets as in w
    void turn(const std::vector<float>& w) {
        transpose(&w[s.head], &wt[s.head], C, s.vocab);
        for (int i = 0; i < LAYERS; i++) {
            transpose(&w[s.down[i]], &wt[s.down[i]], HIDDEN, C);
            transpose(&w[s.up[i]], &wt[s.up[i]], C, HIDDEN);
            transpose(&w[s.o[i]], &wt[s.o[i]], C, C);
            transpose(&w[s.q[i]], &wt[s.q[i]], C, C);
            transpose(&w[s.k[i]], &wt[s.k[i]], C, C);
            transpose(&w[s.v[i]], &wt[s.v[i]], C, C);
        }
    }

    // Attention of one piece of text (rows b * T ...). The sums of the original loops are matrix products of one head:
    //   score[t][u] = q[t][c] * kt[c][u] over c, and o[t][c] = att[t][u] * v[u][c] over u <= t.
    // The products also compute the scores of u > t, which are not used, and add att[t][u] = 0 for u > t at the end of each sum:
    // the numbers that are used get the same additions in the same order as in the loops.
    void attend(Layer& l, int b) {
        const float scale = 1.0f / std::sqrt(float(HEAD));
        const float *q = &l.q[b * T * C], *k = &l.k[b * T * C], *v = &l.v[b * T * C];
        float* o = &l.o[b * T * C];
        float* att = &l.att[b * HEADS * T * T];             // above the diagonal it stays 0
        std::memset(o, 0, T * C * sizeof(float));
        for (int h = 0; h < HEADS; h++) {
            for (int t = 0; t < T; t++)
                for (int c = 0; c < HEAD; c++) kt[c * T + t] = k[t * C + h * HEAD + c];
            std::memset(scores, 0, sizeof scores);
            gemm(scores, T, q + h * HEAD, C, 1, kt, T, T, HEAD, T);
            float* a = att + h * T * T;
            for (int t = 0; t < T; t++) {
                float* score = scores + t * T;
                float most = -1e30f, sum = 0;
                for (int u = 0; u <= t; u++) most = score[u] > most ? score[u] : most;
                for (int u = 0; u <= t; u++) { score[u] = expf((score[u] - most) * scale); sum += score[u]; }
                for (int u = 0; u <= t; u++) a[t * T + u] = score[u] / sum;
            }
            gemm(o + h * HEAD, C, a, T, 1, v + h * HEAD, C, T, T, HEAD);
        }
    }

    // dout -> dq, dk, dv of one piece of text; they start at zero. Again matrix products of one head, with the order of the loops:
    //   score[t][u] = dout[t][c] * vt[c][u],   dv[u][i] += att[t][u] * dout[t][i] over t >= u,
    //   dq[t][i] += g[t][u] * k[u][i] over u <= t,   dk[u][i] += g[t][u] * q[t][i] over t >= u.
    // Where att and g are 0 (u > t) the products add zeros, before or after the numbers of the loops.
    void attend_back(const Layer& l, int b) {
        const float scale = 1.0f / std::sqrt(float(HEAD));
        const float *q = &l.q[b * T * C], *k = &l.k[b * T * C], *v = &l.v[b * T * C], *att = &l.att[b * HEADS * T * T];
        const float* go = &dout[b * T * C];
        float *gq = &dq[b * T * C], *gk = &dk[b * T * C], *gv = &dv[b * T * C];
        for (int h = 0; h < HEADS; h++) {
            const float* a = att + h * T * T;
            for (int t = 0; t < T; t++)
                for (int c = 0; c < HEAD; c++) vt[c * T + t] = v[t * C + h * HEAD + c];
            std::memset(scores, 0, sizeof scores);
            gemm(scores, T, go + h * HEAD, C, 1, vt, T, T, HEAD, T);
            for (int t = 0; t < T; t++) {
                const float* score = scores + t * T;
                float mean = 0;
                for (int u = 0; u <= t; u++) mean += score[u] * a[t * T + u];
                for (int u = 0; u <= t; u++) g[t * T + u] = a[t * T + u] * (score[u] - mean) * scale;
                for (int u = t + 1; u < T; u++) g[t * T + u] = 0;
            }
            gemm(gv + h * HEAD, C, a, 1, T, go + h * HEAD, C, T, T, HEAD);
            gemm(gq + h * HEAD, C, g, T, 1, k + h * HEAD, C, T, T, HEAD);
            gemm(gk + h * HEAD, C, g, 1, T, q + h * HEAD, C, T, T, HEAD);
        }
    }

    // Loss and gradients of the pieces of text that start at `at`: text[at .. at + T] predicts the character after each one
    void step(const std::vector<float>& w, const std::vector<int>& text, const std::vector<int>& at) {
        const int V = s.vocab;
        const float* W = w.data();
        const float* Wt = wt.data();
        zero(grad);
        loss = 0;
        turn(w);
        for (int b = 0; b < BATCH; b++)
            for (int t = 0; t < T; t++)
                for (int c = 0; c < C; c++) first[(b * T + t) * C + c] = W[s.tokens + text[at[b] + t] * C + c] + W[s.places + t * C + c];
        norm(first.data(), x.data(), f0.data(), R);
        begin = x;
        for (int i = 0; i < LAYERS; i++) {
            Layer& l = layers[i];
            norm(x.data(), l.n1.data(), l.f1.data(), R);
            zero(l.q); zero(l.k); zero(l.v);
            product(l.n1.data(), W + s.q[i], l.q.data(), R, C, C);
            product(l.n1.data(), W + s.k[i], l.k.data(), R, C, C);
            product(l.n1.data(), W + s.v[i], l.v.data(), R, C, C);
            for (int b = 0; b < BATCH; b++) attend(l, b);
            product(l.o.data(), W + s.o[i], x.data(), R, C, C);
            norm(x.data(), l.n2.data(), l.f2.data(), R);
            zero(l.h);
            product(l.n2.data(), W + s.up[i], l.h.data(), R, C, HIDDEN);
            for (float& e : l.h) e = e > 0 ? e : 0;
            product(l.h.data(), W + s.down[i], x.data(), R, HIDDEN, C);
        }
        zero(logits);
        product(x.data(), W + s.head, logits.data(), R, C, V);
        for (int b = 0; b < BATCH; b++)
            for (int t = 0; t < T; t++) {
                float* row = &logits[(b * T + t) * V];
                float most = -1e30f, sum = 0;
                for (int j = 0; j < V; j++) most = row[j] > most ? row[j] : most;
                for (int j = 0; j < V; j++) { row[j] = expf(row[j] - most); sum += row[j]; }
                int next = text[at[b] + t + 1];
                loss -= std::log(double(row[next] / sum));
                float* g = &dlogits[(b * T + t) * V];
                for (int j = 0; j < V; j++) g[j] = (row[j] / sum - (j == next ? 1.0f : 0.0f)) / float(T * BATCH);
            }
        // and back
        outer(x.data(), dlogits.data(), &grad[s.head], R, C, V);
        zero(dx);
        product(dlogits.data(), Wt + s.head, dx.data(), R, V, C);
        for (int i = LAYERS - 1; i >= 0; i--) {
            Layer& l = layers[i];
            outer(l.h.data(), dx.data(), &grad[s.down[i]], R, HIDDEN, C);
            zero(dh);
            product(dx.data(), Wt + s.down[i], dh.data(), R, C, HIDDEN);
            for (int j = 0; j < R * HIDDEN; j++) dh[j] = l.h[j] > 0 ? dh[j] : 0;
            outer(l.n2.data(), dh.data(), &grad[s.up[i]], R, C, HIDDEN);
            zero(d);
            product(dh.data(), Wt + s.up[i], d.data(), R, HIDDEN, C);
            norm_back(l.n2.data(), l.f2.data(), d.data(), dx.data(), R);
            outer(l.o.data(), dx.data(), &grad[s.o[i]], R, C, C);
            zero(dout);
            product(dx.data(), Wt + s.o[i], dout.data(), R, C, C);
            zero(dq); zero(dk); zero(dv);
            for (int b = 0; b < BATCH; b++) attend_back(l, b);
            outer(l.n1.data(), dq.data(), &grad[s.q[i]], R, C, C);
            outer(l.n1.data(), dk.data(), &grad[s.k[i]], R, C, C);
            outer(l.n1.data(), dv.data(), &grad[s.v[i]], R, C, C);
            zero(d);
            product(dq.data(), Wt + s.q[i], d.data(), R, C, C);
            product(dk.data(), Wt + s.k[i], d.data(), R, C, C);
            product(dv.data(), Wt + s.v[i], d.data(), R, C, C);
            norm_back(l.n1.data(), l.f1.data(), d.data(), dx.data(), R);
        }
        zero(d);
        norm_back(begin.data(), f0.data(), dx.data(), d.data(), R);
        for (int b = 0; b < BATCH; b++)
            for (int t = 0; t < T; t++)
                for (int c = 0; c < C; c++) {
                    grad[s.tokens + text[at[b] + t] * C + c] += d[(b * T + t) * C + c];
                    grad[s.places + t * C + c] += d[(b * T + t) * C + c];
                }
    }
};

int main() {
    std::ifstream f("shakespeare.txt", std::ios::binary);
    std::string raw((std::istreambuf_iterator<char>(f)), {});
    std::vector<int> code(256, -1), text;
    std::string letters;
    bool seen[256] = {};
    for (unsigned char c : raw) seen[c] = true;
    for (int c = 0; c < 256; c++) if (seen[c]) { code[c] = int(letters.size()); letters.push_back(char(c)); }
    text.reserve(raw.size());
    for (unsigned char c : raw) text.push_back(code[c]);
    Shape s(int(letters.size()));
    Random random{42};
    std::vector<float> w(s.size), m1(s.size), m2(s.size);
    for (int i = 0; i < s.size; i++) w[i] = random.uniform() * 0.08f;
    std::printf("%d weights, %d characters, %d kinds\n", s.size, int(text.size()), s.vocab);

    Model model(s);
    std::vector<int> at(BATCH);
    double part = 0, p1 = 1, p2 = 1;
    int count = 0;
    for (int step = 1; step <= STEPS; step++) {
        for (int& a : at) a = int(random.below(int64_t(text.size()) - T - 1));
        model.step(w, text, at);
        part += model.loss / (T * BATCH);
        count++;
        // Adam; the gradient of the one worker is the sum of the gradients
        p1 *= BETA1; p2 *= BETA2;
        const float rate = RATE * float(std::min(1.0, step / 100.0)), a = float(1 / (1 - p1)), b = float(1 / (1 - p2));
        const float* g = model.grad.data();
        float *pw = w.data(), *q1 = m1.data(), *q2 = m2.data();
        for (int i = 0; i < s.size; i++) {
            q1[i] = BETA1 * q1[i] + (1 - BETA1) * g[i];
            q2[i] = BETA2 * q2[i] + (1 - BETA2) * g[i] * g[i];
            pw[i] -= rate * (q1[i] * a) / (std::sqrt(q2[i] * b) + 1e-8f);
        }
        if (step % (STEPS < 10 ? 1 : STEPS / 10) == 0) {
            std::printf("step %5d  loss %.4f\n", step, part / count);
            part = 0; count = 0;
        }
    }
}
