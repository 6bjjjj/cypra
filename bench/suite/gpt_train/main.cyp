# Trains a small GPT on Shakespeare, character by character, on the CPU: the configuration that nanoGPT recommends for a laptop
# (4 layers, 4 heads, 128 channels, 64 characters of context, batches of 12). No library: forward and backward pass are written out.
# This is bench/train/gpt.cyp for the benchmark suite: 15 steps on one thread (about 1.5 s), and the loss without the times.
import math

extern "math.h" def expf(x: f32) -> f32
extern "math.h" def sqrtf(x: f32) -> f32

LAYERS, HEADS, C, T, BATCH = 4, 4, 128, 64, 12
HEAD = C // HEADS
HIDDEN = 4 * C
RATE, BETA1, BETA2 = f32(1e-3), f32(0.9), f32(0.99)

type Floats = list[f32]

class Random:
    state: int
    def below(self, n: int) -> int:
        self.state = (self.state * 1103515245 + 12345) % 2147483648
        return (self.state >> 8) % n
    def uniform(self) -> f32: return f32(self.below(1 << 20)) / f32(1 << 20) * f32(2) - f32(1)

# All weights in one array; the offsets of the matrices
class Shape:
    def __init__(self, vocab: int):
        self.vocab = vocab
        self.size = 0
        self.tokens = self.take(vocab * C)
        self.places = self.take(T * C)
        self.head = self.take(C * vocab)
        self.q: list[int] = []
        self.k: list[int] = []
        self.v: list[int] = []
        self.o: list[int] = []
        self.up: list[int] = []
        self.down: list[int] = []
        for _ in range(LAYERS):
            self.q.append(self.take(C * C))
            self.k.append(self.take(C * C))
            self.v.append(self.take(C * C))
            self.o.append(self.take(C * C))
            self.up.append(self.take(C * HIDDEN))
            self.down.append(self.take(HIDDEN * C))
    def take(self, n: int) -> int:
        at = self.size
        self.size += n
        return at

def zeros(n: int) -> Floats: return [f32(0)] * n

# out[n, m] += a[n, k] * w[k, m]
def product(a: Floats, ao: int, w: Floats, wo: int, out: Floats, oo: int, n: int, k: int, m: int):
    for i in range(n):
        for j in range(k):
            x = a[ao + i * k + j]
            for c in range(m): out[oo + i * m + c] += x * w[wo + j * m + c]
# For the weights: grad[k, m] += transposed(a[n, k]) * d[n, m]
def outer(a: Floats, d: Floats, grad: Floats, go: int, n: int, k: int, m: int):
    for i in range(n):
        for j in range(k):
            x = a[i * k + j]
            for c in range(m): grad[go + j * m + c] += x * d[i * m + c]
def transpose(w: Floats, wo: int, out: Floats, k: int, m: int):
    for i in range(k):
        for j in range(m): out[j * k + i] = w[wo + i * m + j]
def fill(x: Floats, v: f32):
    for i in range(len(x)): x[i] = v

# Every row divided by its root mean square; the factors are kept for the way back
def norm(x: Floats, out: Floats, factor: Floats):
    for t in range(T):
        s = f32(0)
        for c in range(C): s += x[t * C + c] * x[t * C + c]
        f = f32(1) / sqrtf(s / f32(C) + f32(1e-5))
        factor[t] = f
        for c in range(C): out[t * C + c] = x[t * C + c] * f
# d is the gradient of the normed rows, the result is added to dx
def norm_back(out: Floats, factor: Floats, d: Floats, dx: Floats):
    for t in range(T):
        s = f32(0)
        for c in range(C): s += out[t * C + c] * d[t * C + c]
        f, g = factor[t], s / f32(C)
        for c in range(C): dx[t * C + c] += f * (d[t * C + c] - g * out[t * C + c])

# What the forward pass of one layer leaves for the backward pass
class Layer:
    def __init__(self):
        self.n1, self.f1 = zeros(T * C), zeros(T)
        self.q, self.k, self.v = zeros(T * C), zeros(T * C), zeros(T * C)
        self.att, self.o = zeros(HEADS * T * T), zeros(T * C)
        self.n2, self.f2, self.h = zeros(T * C), zeros(T), zeros(T * HIDDEN)

# One thread's memory
class Worker:
    def __init__(self, s: Shape):
        self.s = s
        self.grad = zeros(s.size)
        self.x, self.dx, self.d = zeros(T * C), zeros(T * C), zeros(T * C)
        self.dq, self.dk, self.dv, self.dout = zeros(T * C), zeros(T * C), zeros(T * C), zeros(T * C)
        self.dh = zeros(T * HIDDEN)
        self.kt, self.vt, self.score = zeros(HEAD * T), zeros(HEAD * T), zeros(T)
        self.logits, self.dlogits = zeros(T * s.vocab), zeros(T * s.vocab)
        self.wt, self.first, self.f0 = zeros(HIDDEN * C), zeros(T * C), zeros(T)
        self.layers = [Layer() for _ in range(LAYERS)]
        self.loss = 0.0

    def attend(self, l: Layer):
        fill(l.o, f32(0))
        score, kt, att, o, v, q = self.score, self.kt, l.att, l.o, l.v, l.q
        for h in range(HEADS):
            for t in range(T):
                for c in range(HEAD): kt[c * T + t] = l.k[t * C + h * HEAD + c]
            for t in range(T):
                for u in range(t + 1): score[u] = f32(0)
                for c in range(HEAD):
                    a = q[t * C + h * HEAD + c]
                    for u in range(t + 1): score[u] += a * kt[c * T + u]
                scale = f32(1) / sqrtf(f32(HEAD))
                most, total = f32(-1e30), f32(0)
                for u in range(t + 1): most = score[u] if score[u] > most else most
                for u in range(t + 1):
                    score[u] = expf((score[u] - most) * scale)
                    total += score[u]
                for u in range(t + 1):
                    a = score[u] / total
                    att[(h * T + t) * T + u] = a
                    for c in range(HEAD): o[t * C + h * HEAD + c] += a * v[u * C + h * HEAD + c]

    def attend_back(self, l: Layer):      # dout -> dq, dk, dv
        fill(self.dq, f32(0))
        fill(self.dk, f32(0))
        fill(self.dv, f32(0))
        score, vt, dout, dq, dk, dv = self.score, self.vt, self.dout, self.dq, self.dk, self.dv
        att, k, q = l.att, l.k, l.q
        scale = f32(1) / sqrtf(f32(HEAD))
        for h in range(HEADS):
            for t in range(T):
                for c in range(HEAD): vt[c * T + t] = l.v[t * C + h * HEAD + c]
            for t in range(T):
                for u in range(t + 1): score[u] = f32(0)
                for c in range(HEAD):
                    a = dout[t * C + h * HEAD + c]
                    for u in range(t + 1): score[u] += a * vt[c * T + u]
                mean = f32(0)
                for u in range(t + 1): mean += score[u] * att[(h * T + t) * T + u]
                for u in range(t + 1):
                    a = att[(h * T + t) * T + u]
                    g = a * (score[u] - mean) * scale
                    for i in range(h * HEAD, h * HEAD + HEAD):
                        dv[u * C + i] += a * dout[t * C + i]
                        dq[t * C + i] += g * k[u * C + i]
                        dk[u * C + i] += g * q[t * C + i]

    # Loss and gradients of one piece of text: text[at .. at + T] predicts the character after each one
    def sample(self, w: Floats, text: list[int], at: int):
        s, V = self.s, self.s.vocab
        x, dx, d, dh, wt, grad = self.x, self.dx, self.d, self.dh, self.wt, self.grad
        for t in range(T):
            for c in range(C): self.first[t * C + c] = w[s.tokens + text[at + t] * C + c] + w[s.places + t * C + c]
        norm(self.first, x, self.f0)
        begin = x[:]
        for i, l in enumerate(self.layers):
            norm(x, l.n1, l.f1)
            for y, wo in [(l.q, s.q[i]), (l.k, s.k[i]), (l.v, s.v[i])]:
                fill(y, f32(0))
                product(l.n1, 0, w, wo, y, 0, T, C, C)
            self.attend(l)
            product(l.o, 0, w, s.o[i], x, 0, T, C, C)
            norm(x, l.n2, l.f2)
            fill(l.h, f32(0))
            product(l.n2, 0, w, s.up[i], l.h, 0, T, C, HIDDEN)
            for j in range(T * HIDDEN): l.h[j] = l.h[j] if l.h[j] > f32(0) else f32(0)
            product(l.h, 0, w, s.down[i], x, 0, T, HIDDEN, C)
        logits, dlogits = self.logits, self.dlogits
        fill(logits, f32(0))
        product(x, 0, w, s.head, logits, 0, T, C, V)
        for t in range(T):
            most, total = f32(-1e30), f32(0)
            for j in range(V): most = logits[t * V + j] if logits[t * V + j] > most else most
            for j in range(V):
                logits[t * V + j] = expf(logits[t * V + j] - most)
                total += logits[t * V + j]
            next = text[at + t + 1]
            self.loss -= math.log(float(logits[t * V + next] / total))
            for j in range(V): dlogits[t * V + j] = (logits[t * V + j] / total - (f32(1) if j == next else f32(0))) / f32(T * BATCH)
        # and back
        outer(x, dlogits, grad, s.head, T, C, V)
        transpose(w, s.head, wt, C, V)
        fill(dx, f32(0))
        product(dlogits, 0, wt, 0, dx, 0, T, V, C)
        for i in reversed(range(LAYERS)):
            l = self.layers[i]
            outer(l.h, dx, grad, s.down[i], T, HIDDEN, C)
            transpose(w, s.down[i], wt, HIDDEN, C)
            fill(dh, f32(0))
            product(dx, 0, wt, 0, dh, 0, T, C, HIDDEN)
            for j in range(T * HIDDEN): dh[j] = dh[j] if l.h[j] > f32(0) else f32(0)
            outer(l.n2, dh, grad, s.up[i], T, C, HIDDEN)
            transpose(w, s.up[i], wt, C, HIDDEN)
            fill(d, f32(0))
            product(dh, 0, wt, 0, d, 0, T, HIDDEN, C)
            norm_back(l.n2, l.f2, d, dx)
            outer(l.o, dx, grad, s.o[i], T, C, C)
            transpose(w, s.o[i], wt, C, C)
            fill(self.dout, f32(0))
            product(dx, 0, wt, 0, self.dout, 0, T, C, C)
            self.attend_back(l)
            fill(d, f32(0))
            for y, wo in [(self.dq, s.q[i]), (self.dk, s.k[i]), (self.dv, s.v[i])]:
                outer(l.n1, y, grad, wo, T, C, C)
                transpose(w, wo, wt, C, C)
                product(y, 0, wt, 0, d, 0, T, C, C)
            norm_back(l.n1, l.f1, d, dx)
        fill(d, f32(0))
        norm_back(begin, self.f0, dx, d)
        for t in range(T):
            for c in range(C):
                grad[s.tokens + text[at + t] * C + c] += d[t * C + c]
                grad[s.places + t * C + c] += d[t * C + c]

def work(s: Shape, w: Floats, text: list[int], places: list[int]) -> (float, Floats):
    me = Worker(s)
    for at in places: me.sample(w, text, at)
    return (me.loss, me.grad)

def main():
    steps = 15
    with open("shakespeare.txt") as f: raw = f.read()
    letters = sorted(set(raw))
    code = {c: i for i, c in enumerate(letters)}
    text = [code[c] for c in raw]
    s = Shape(len(letters))
    random = Random(42)
    w = [random.uniform() * f32(0.08) for _ in range(s.size)]
    m1, m2 = zeros(s.size), zeros(s.size)
    print(f"{s.size} weights, {len(text)} characters, {s.vocab} kinds")

    part, p1, p2, count = 0.0, 1.0, 1.0, 0
    for step in range(1, steps + 1):
        at = [random.below(len(text) - T - 1) for _ in range(BATCH)]
        loss, g = work(s, w, text, at)
        part += loss / (T * BATCH)
        grad = zeros(s.size)
        for i in range(s.size): grad[i] += g[i]
        count += 1
        # Adam
        p1 *= float(BETA1)
        p2 *= float(BETA2)
        rate, a, b = RATE * f32(min(1.0, step / 100)), f32(1 / (1 - p1)), f32(1 / (1 - p2))
        for i in range(s.size):
            m1[i] = BETA1 * m1[i] + (f32(1) - BETA1) * grad[i]
            m2[i] = BETA2 * m2[i] + (f32(1) - BETA2) * grad[i] * grad[i]
            w[i] -= rate * (m1[i] * a) / (sqrtf(m2[i] * b) + f32(1e-8))
        if step % max(1, steps // 10) == 0:
            print(f"step {step:5d}  loss {part / count:.4f}")
            part, count = 0.0, 0

main()
