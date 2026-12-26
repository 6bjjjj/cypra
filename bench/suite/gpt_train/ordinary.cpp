// Trains a small GPT on Shakespeare, character by character, on the CPU: the configuration that nanoGPT recommends for a laptop
// (4 layers, 4 heads, 128 channels, 64 characters of context, batches of 12). No library: forward and backward pass are written out.
// This is bench/train/gpt.cpp (the same program as gpt.cyp, line by line) for the benchmark suite: 15 steps on one thread, and the
// loss without the times.
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>
using std::vector;

#ifndef GPT_SIZE                        // the sizes M and L: -DGPT_SIZE=6,6,192,128,32 (see build.py)
#define GPT_SIZE 4, 4, 128, 64, 12
#endif
constexpr int SIZE[] = {GPT_SIZE};
const int LAYERS = SIZE[0], HEADS = SIZE[1], C = SIZE[2], T = SIZE[3], BATCH = SIZE[4], HEAD = C / HEADS, HIDDEN = 4 * C;
const float RATE = 1e-3f, BETA1 = 0.9f, BETA2 = 0.99f;

struct Random {
    int64_t state;
    int64_t below(int64_t n) { state = (state * 1103515245 + 12345) % 2147483648; return (state >> 8) % n; }
    float uniform() { return float(below(1 << 20)) / float(1 << 20) * 2.0f - 1.0f; }
};

// All weights in one array; the offsets of the matrices
struct Shape {
    int vocab, tokens, places, head, size;
    vector<int> q, k, v, o, up, down;
    explicit Shape(int vocab) : vocab(vocab) {
        int at = 0;
        auto take = [&](int n) { int r = at; at += n; return r; };
        tokens = take(vocab * C); places = take(T * C); head = take(C * vocab);
        for (int l = 0; l < LAYERS; l++) {
            q.push_back(take(C * C)); k.push_back(take(C * C)); v.push_back(take(C * C)); o.push_back(take(C * C));
            up.push_back(take(C * HIDDEN)); down.push_back(take(HIDDEN * C));
        }
        size = at;
    }
};

// out[n, m] += a[n, k] * w[k, m]
void product(const vector<float>& a, int ao, const vector<float>& w, int wo, vector<float>& out, int oo, int n, int k, int m) {
    for (int i = 0; i < n; i++)
        for (int j = 0; j < k; j++) {
            float x = a[ao + i * k + j];
            for (int c = 0; c < m; c++) out[oo + i * m + c] += x * w[wo + j * m + c];
        }
}
// For the weights: grad[k, m] += transposed(a[n, k]) * d[n, m]
void outer(const vector<float>& a, const vector<float>& d, vector<float>& grad, int go, int n, int k, int m) {
    for (int i = 0; i < n; i++)
        for (int j = 0; j < k; j++) {
            float x = a[i * k + j];
            for (int c = 0; c < m; c++) grad[go + j * m + c] += x * d[i * m + c];
        }
}
void transpose(const vector<float>& w, int wo, vector<float>& out, int k, int m) {
    for (int i = 0; i < k; i++)
        for (int j = 0; j < m; j++) out[j * k + i] = w[wo + i * m + j];
}
void fill(vector<float>& x, float v) { for (size_t i = 0; i < x.size(); i++) x[i] = v; }

// Every row divided by its root mean square; the factors are kept for the way back
void norm(const vector<float>& x, vector<float>& out, vector<float>& factor) {
    for (int t = 0; t < T; t++) {
        float s = 0;
        for (int c = 0; c < C; c++) s += x[t * C + c] * x[t * C + c];
        float f = 1.0f / std::sqrt(s / C + 1e-5f);
        factor[t] = f;
        for (int c = 0; c < C; c++) out[t * C + c] = x[t * C + c] * f;
    }
}
// d is the gradient of the normed rows, the result is added to dx
void norm_back(const vector<float>& out, const vector<float>& factor, const vector<float>& d, vector<float>& dx) {
    for (int t = 0; t < T; t++) {
        float s = 0;
        for (int c = 0; c < C; c++) s += out[t * C + c] * d[t * C + c];
        float f = factor[t], g = s / C;
        for (int c = 0; c < C; c++) dx[t * C + c] += f * (d[t * C + c] - g * out[t * C + c]);
    }
}

// What the forward pass of one layer leaves for the backward pass
struct Layer {
    vector<float> n1, f1, q, k, v, att, o, n2, f2, h;
    Layer() : n1(T * C), f1(T), q(T * C), k(T * C), v(T * C), att(HEADS * T * T), o(T * C), n2(T * C), f2(T), h(T * HIDDEN) {}
};

// One thread's memory
struct Worker {
    const Shape& s;
    vector<float> grad, x, dx, d, dq, dk, dv, dout, dh, kt, vt, score, logits, dlogits, wt, first, f0;
    vector<Layer> layers;
    double loss = 0;
    explicit Worker(const Shape& s) : s(s), grad(s.size), x(T * C), dx(T * C), d(T * C), dq(T * C), dk(T * C), dv(T * C), dout(T * C), dh(T * HIDDEN),
        kt(HEAD * T), vt(HEAD * T), score(T), logits(T * s.vocab), dlogits(T * s.vocab), wt(HIDDEN * C), first(T * C), f0(T), layers(LAYERS) {}

    void attend(Layer& l) {
        fill(l.o, 0);
        for (int h = 0; h < HEADS; h++) {
            for (int t = 0; t < T; t++)
                for (int c = 0; c < HEAD; c++) kt[c * T + t] = l.k[t * C + h * HEAD + c];
            for (int t = 0; t < T; t++) {
                for (int u = 0; u <= t; u++) score[u] = 0;
                for (int c = 0; c < HEAD; c++) {
                    float a = l.q[t * C + h * HEAD + c];
                    for (int u = 0; u <= t; u++) score[u] += a * kt[c * T + u];
                }
                const float scale = 1.0f / std::sqrt(float(HEAD));
                float most = -1e30f, sum = 0;
                for (int u = 0; u <= t; u++) most = score[u] > most ? score[u] : most;
                for (int u = 0; u <= t; u++) { score[u] = expf((score[u] - most) * scale); sum += score[u]; }
                for (int u = 0; u <= t; u++) {
                    float a = score[u] / sum;
                    l.att[(h * T + t) * T + u] = a;
                    for (int c = 0; c < HEAD; c++) l.o[t * C + h * HEAD + c] += a * l.v[u * C + h * HEAD + c];
                }
            }
        }
    }
    void attend_back(Layer& l) { // dout -> dq, dk, dv
        fill(dq, 0); fill(dk, 0); fill(dv, 0);
        const float scale = 1.0f / std::sqrt(float(HEAD));
        for (int h = 0; h < HEADS; h++) {
            for (int t = 0; t < T; t++)
                for (int c = 0; c < HEAD; c++) vt[c * T + t] = l.v[t * C + h * HEAD + c];
            for (int t = 0; t < T; t++) {
                for (int u = 0; u <= t; u++) score[u] = 0;
                for (int c = 0; c < HEAD; c++) {
                    float a = dout[t * C + h * HEAD + c];
                    for (int u = 0; u <= t; u++) score[u] += a * vt[c * T + u];
                }
                float mean = 0;
                for (int u = 0; u <= t; u++) mean += score[u] * l.att[(h * T + t) * T + u];
                for (int u = 0; u <= t; u++) {
                    float a = l.att[(h * T + t) * T + u], g = a * (score[u] - mean) * scale;
                    for (int c = 0; c < HEAD; c++) {
                        int i = h * HEAD + c;
                        dv[u * C + i] += a * dout[t * C + i];
                        dq[t * C + i] += g * l.k[u * C + i];
                        dk[u * C + i] += g * l.q[t * C + i];
                    }
                }
            }
        }
    }
    // Loss and gradients of one piece of text: text[at .. at + T] predicts the character after each one
    void sample(const vector<float>& w, const vector<int>& text, int at) {
        const int V = s.vocab;
        for (int t = 0; t < T; t++)
            for (int c = 0; c < C; c++) first[t * C + c] = w[s.tokens + text[at + t] * C + c] + w[s.places + t * C + c];
        norm(first, x, f0);
        const vector<float> begin = x;
        for (int i = 0; i < LAYERS; i++) {
            Layer& l = layers[i];
            norm(x, l.n1, l.f1);
            fill(l.q, 0); fill(l.k, 0); fill(l.v, 0);
            product(l.n1, 0, w, s.q[i], l.q, 0, T, C, C);
            product(l.n1, 0, w, s.k[i], l.k, 0, T, C, C);
            product(l.n1, 0, w, s.v[i], l.v, 0, T, C, C);
            attend(l);
            product(l.o, 0, w, s.o[i], x, 0, T, C, C);
            norm(x, l.n2, l.f2);
            fill(l.h, 0);
            product(l.n2, 0, w, s.up[i], l.h, 0, T, C, HIDDEN);
            for (int j = 0; j < T * HIDDEN; j++) l.h[j] = l.h[j] > 0 ? l.h[j] : 0;
            product(l.h, 0, w, s.down[i], x, 0, T, HIDDEN, C);
        }
        fill(logits, 0);
        product(x, 0, w, s.head, logits, 0, T, C, V);
        for (int t = 0; t < T; t++) {
            float most = -1e30f, sum = 0;
            for (int j = 0; j < V; j++) most = logits[t * V + j] > most ? logits[t * V + j] : most;
            for (int j = 0; j < V; j++) { logits[t * V + j] = expf(logits[t * V + j] - most); sum += logits[t * V + j]; }
            int next = text[at + t + 1];
            loss -= std::log(double(logits[t * V + next] / sum));
            for (int j = 0; j < V; j++) dlogits[t * V + j] = (logits[t * V + j] / sum - (j == next ? 1.0f : 0.0f)) / float(T * BATCH);
        }
        // and back
        outer(x, dlogits, grad, s.head, T, C, V);
        transpose(w, s.head, wt, C, V);
        fill(dx, 0);
        product(dlogits, 0, wt, 0, dx, 0, T, V, C);
        for (int i = LAYERS - 1; i >= 0; i--) {
            Layer& l = layers[i];
            outer(l.h, dx, grad, s.down[i], T, HIDDEN, C);
            transpose(w, s.down[i], wt, HIDDEN, C);
            fill(dh, 0);
            product(dx, 0, wt, 0, dh, 0, T, C, HIDDEN);
            for (int j = 0; j < T * HIDDEN; j++) dh[j] = l.h[j] > 0 ? dh[j] : 0;
            outer(l.n2, dh, grad, s.up[i], T, C, HIDDEN);
            transpose(w, s.up[i], wt, C, HIDDEN);
            fill(d, 0);
            product(dh, 0, wt, 0, d, 0, T, HIDDEN, C);
            norm_back(l.n2, l.f2, d, dx);
            outer(l.o, dx, grad, s.o[i], T, C, C);
            transpose(w, s.o[i], wt, C, C);
            fill(dout, 0);
            product(dx, 0, wt, 0, dout, 0, T, C, C);
            attend_back(l);
            outer(l.n1, dq, grad, s.q[i], T, C, C);
            outer(l.n1, dk, grad, s.k[i], T, C, C);
            outer(l.n1, dv, grad, s.v[i], T, C, C);
            fill(d, 0);
            transpose(w, s.q[i], wt, C, C); product(dq, 0, wt, 0, d, 0, T, C, C);
            transpose(w, s.k[i], wt, C, C); product(dk, 0, wt, 0, d, 0, T, C, C);
            transpose(w, s.v[i], wt, C, C); product(dv, 0, wt, 0, d, 0, T, C, C);
            norm_back(l.n1, l.f1, d, dx);
        }
        fill(d, 0);
        norm_back(begin, f0, dx, d);
        for (int t = 0; t < T; t++)
            for (int c = 0; c < C; c++) {
                grad[s.tokens + text[at + t] * C + c] += d[t * C + c];
                grad[s.places + t * C + c] += d[t * C + c];
            }
    }
};

int main() {
    int steps = 15;
    std::ifstream f("shakespeare.txt", std::ios::binary);
    std::string raw((std::istreambuf_iterator<char>(f)), {});
    vector<int> code(256, -1), text;
    std::string letters;
    for (int c = 0; c < 256; c++) if (raw.find(char(c)) != std::string::npos) { code[c] = int(letters.size()); letters.push_back(char(c)); }
    for (unsigned char c : raw) text.push_back(code[c]);
    Shape s(int(letters.size()));
    Random random{42};
    vector<float> w(s.size), m1(s.size), m2(s.size), grad(s.size);
    for (int i = 0; i < s.size; i++) w[i] = random.uniform() * 0.08f;
    printf("%d weights, %d characters, %d kinds\n", s.size, int(text.size()), s.vocab);

    Worker me(s);
    double part = 0, p1 = 1, p2 = 1;
    int count = 0;
    for (int step = 1; step <= steps; step++) {
        vector<int> at(BATCH);
        for (int& a : at) a = int(random.below(int64_t(text.size()) - T - 1));
        fill(me.grad, 0);
        me.loss = 0;
        for (int b = 0; b < BATCH; b++) me.sample(w, text, at[b]);
        fill(grad, 0);
        part += me.loss / (T * BATCH);
        for (int i = 0; i < s.size; i++) grad[i] += me.grad[i];
        count++;
        // Adam
        p1 *= BETA1; p2 *= BETA2;
        float rate = RATE * float(std::min(1.0, step / 100.0)), a = float(1 / (1 - p1)), b = float(1 / (1 - p2));
        for (int i = 0; i < s.size; i++) {
            m1[i] = BETA1 * m1[i] + (1 - BETA1) * grad[i];
            m2[i] = BETA2 * m2[i] + (1 - BETA2) * grad[i] * grad[i];
            w[i] -= rate * (m1[i] * a) / (std::sqrt(m2[i] * b) + 1e-8f);
        }
        if (step % (steps < 10 ? 1 : steps / 10) == 0) {
            printf("step %5d  loss %.4f\n", step, part / count);
            part = 0; count = 0;
        }
    }
}
