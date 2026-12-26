//! Trains a small GPT on Shakespeare, character by character, on the CPU: the configuration that nanoGPT recommends for a laptop
//! (4 layers, 4 heads, 128 channels, 64 characters of context, batches of 12). No library: forward and backward pass are written out.
//! The program of main.cyp (bench/train/gpt.cyp) in safe Rust: slices instead of offsets, iterators where they fit, and every sum in
//! the same order as in the Cypra program, so that the losses agree. 15 steps on one thread.
use std::collections::{BTreeSet, HashMap};

const LAYERS: usize = 4;
const HEADS: usize = 4;
const C: usize = 128;
const T: usize = 64;
const BATCH: usize = 12;
const HEAD: usize = C / HEADS;
const HIDDEN: usize = 4 * C;
const RATE: f32 = 1e-3;
const BETA1: f32 = 0.9;
const BETA2: f32 = 0.99;

struct Random {
    state: i64,
}

impl Random {
    fn below(&mut self, n: i64) -> i64 {
        self.state = (self.state * 1103515245 + 12345) % 2147483648;
        (self.state >> 8) % n
    }
    fn uniform(&mut self) -> f32 {
        self.below(1 << 20) as f32 / (1 << 20) as f32 * 2.0 - 1.0
    }
}

/// All weights in one array; the offsets of the matrices
struct Shape {
    vocab: usize,
    size: usize,
    tokens: usize,
    places: usize,
    head: usize,
    q: Vec<usize>,
    k: Vec<usize>,
    v: Vec<usize>,
    o: Vec<usize>,
    up: Vec<usize>,
    down: Vec<usize>,
}

impl Shape {
    fn new(vocab: usize) -> Shape {
        let mut size = 0;
        let mut take = |n: usize| {
            let at = size;
            size += n;
            at
        };
        let tokens = take(vocab * C);
        let places = take(T * C);
        let head = take(C * vocab);
        let (mut q, mut k, mut v, mut o, mut up, mut down) = (vec![], vec![], vec![], vec![], vec![], vec![]);
        for _ in 0..LAYERS {
            q.push(take(C * C));
            k.push(take(C * C));
            v.push(take(C * C));
            o.push(take(C * C));
            up.push(take(C * HIDDEN));
            down.push(take(HIDDEN * C));
        }
        Shape { vocab, size, tokens, places, head, q, k, v, o, up, down }
    }
}

/// out[n, m] += a[n, k] * w[k, m]
fn product(a: &[f32], w: &[f32], out: &mut [f32], n: usize, k: usize, m: usize) {
    for i in 0..n {
        let row = &mut out[i * m..(i + 1) * m];
        for j in 0..k {
            let x = a[i * k + j];
            for (o, &y) in row.iter_mut().zip(&w[j * m..(j + 1) * m]) {
                *o += x * y;
            }
        }
    }
}

/// For the weights: grad[k, m] += transposed(a[n, k]) * d[n, m]
fn outer(a: &[f32], d: &[f32], grad: &mut [f32], n: usize, k: usize, m: usize) {
    for i in 0..n {
        let row = &d[i * m..(i + 1) * m];
        for j in 0..k {
            let x = a[i * k + j];
            for (g, &y) in grad[j * m..(j + 1) * m].iter_mut().zip(row) {
                *g += x * y;
            }
        }
    }
}

fn transpose(w: &[f32], out: &mut [f32], k: usize, m: usize) {
    for i in 0..k {
        for j in 0..m {
            out[j * k + i] = w[i * m + j];
        }
    }
}

fn fill(x: &mut [f32], v: f32) {
    x.iter_mut().for_each(|e| *e = v);
}

/// Every row divided by its root mean square; the factors are kept for the way back
fn norm(x: &[f32], out: &mut [f32], factor: &mut [f32]) {
    for t in 0..T {
        let row = &x[t * C..(t + 1) * C];
        let s = row.iter().fold(0.0f32, |s, &e| s + e * e);
        let f = 1.0 / (s / C as f32 + 1e-5).sqrt();
        factor[t] = f;
        for (o, &e) in out[t * C..(t + 1) * C].iter_mut().zip(row) {
            *o = e * f;
        }
    }
}

/// d is the gradient of the normed rows, the result is added to dx
fn norm_back(out: &[f32], factor: &[f32], d: &[f32], dx: &mut [f32]) {
    for t in 0..T {
        let (o, dr) = (&out[t * C..(t + 1) * C], &d[t * C..(t + 1) * C]);
        let s = o.iter().zip(dr).fold(0.0f32, |s, (&a, &b)| s + a * b);
        let (f, g) = (factor[t], s / C as f32);
        for ((x, &a), &b) in dx[t * C..(t + 1) * C].iter_mut().zip(dr).zip(o) {
            *x += f * (a - g * b);
        }
    }
}

/// What the forward pass of one layer leaves for the backward pass
struct Layer {
    n1: Vec<f32>,
    f1: Vec<f32>,
    q: Vec<f32>,
    k: Vec<f32>,
    v: Vec<f32>,
    att: Vec<f32>,
    o: Vec<f32>,
    n2: Vec<f32>,
    f2: Vec<f32>,
    h: Vec<f32>,
}

impl Layer {
    fn new() -> Layer {
        Layer {
            n1: vec![0.0; T * C],
            f1: vec![0.0; T],
            q: vec![0.0; T * C],
            k: vec![0.0; T * C],
            v: vec![0.0; T * C],
            att: vec![0.0; HEADS * T * T],
            o: vec![0.0; T * C],
            n2: vec![0.0; T * C],
            f2: vec![0.0; T],
            h: vec![0.0; T * HIDDEN],
        }
    }
}

fn attend(l: &mut Layer, kt: &mut [f32], score: &mut [f32]) {
    fill(&mut l.o, 0.0);
    let scale = 1.0 / (HEAD as f32).sqrt();
    for h in 0..HEADS {
        for t in 0..T {
            for c in 0..HEAD {
                kt[c * T + t] = l.k[t * C + h * HEAD + c];
            }
        }
        for t in 0..T {
            let score = &mut score[..=t];
            fill(score, 0.0);
            for c in 0..HEAD {
                let a = l.q[t * C + h * HEAD + c];
                for (s, &k) in score.iter_mut().zip(&kt[c * T..]) {
                    *s += a * k;
                }
            }
            let most = score.iter().fold(-1e30f32, |m, &s| if s > m { s } else { m });
            let mut total = 0.0f32;
            for s in score.iter_mut() {
                *s = ((*s - most) * scale).exp();
                total += *s;
            }
            for (u, &s) in score.iter().enumerate() {
                let a = s / total;
                l.att[(h * T + t) * T + u] = a;
                for c in 0..HEAD {
                    l.o[t * C + h * HEAD + c] += a * l.v[u * C + h * HEAD + c];
                }
            }
        }
    }
}

/// dout -> dq, dk, dv
fn attend_back(l: &Layer, vt: &mut [f32], score: &mut [f32], dout: &[f32], dq: &mut [f32], dk: &mut [f32], dv: &mut [f32]) {
    fill(dq, 0.0);
    fill(dk, 0.0);
    fill(dv, 0.0);
    let scale = 1.0 / (HEAD as f32).sqrt();
    for h in 0..HEADS {
        for t in 0..T {
            for c in 0..HEAD {
                vt[c * T + t] = l.v[t * C + h * HEAD + c];
            }
        }
        for t in 0..T {
            let score = &mut score[..=t];
            fill(score, 0.0);
            for c in 0..HEAD {
                let a = dout[t * C + h * HEAD + c];
                for (s, &v) in score.iter_mut().zip(&vt[c * T..]) {
                    *s += a * v;
                }
            }
            let att = &l.att[(h * T + t) * T..(h * T + t) * T + t + 1];
            let mean = score.iter().zip(att).fold(0.0f32, |m, (&s, &a)| m + s * a);
            for (u, (&s, &a)) in score.iter().zip(att).enumerate() {
                let g = a * (s - mean) * scale;
                for i in h * HEAD..h * HEAD + HEAD {
                    dv[u * C + i] += a * dout[t * C + i];
                    dq[t * C + i] += g * l.k[u * C + i];
                    dk[u * C + i] += g * l.q[t * C + i];
                }
            }
        }
    }
}

/// One thread's memory
struct Worker<'a> {
    s: &'a Shape,
    grad: Vec<f32>,
    x: Vec<f32>,
    dx: Vec<f32>,
    d: Vec<f32>,
    dq: Vec<f32>,
    dk: Vec<f32>,
    dv: Vec<f32>,
    dout: Vec<f32>,
    dh: Vec<f32>,
    kt: Vec<f32>,
    vt: Vec<f32>,
    score: Vec<f32>,
    logits: Vec<f32>,
    dlogits: Vec<f32>,
    wt: Vec<f32>,
    first: Vec<f32>,
    f0: Vec<f32>,
    layers: Vec<Layer>,
    loss: f64,
}

impl<'a> Worker<'a> {
    fn new(s: &'a Shape) -> Worker<'a> {
        Worker {
            s,
            grad: vec![0.0; s.size],
            x: vec![0.0; T * C],
            dx: vec![0.0; T * C],
            d: vec![0.0; T * C],
            dq: vec![0.0; T * C],
            dk: vec![0.0; T * C],
            dv: vec![0.0; T * C],
            dout: vec![0.0; T * C],
            dh: vec![0.0; T * HIDDEN],
            kt: vec![0.0; HEAD * T],
            vt: vec![0.0; HEAD * T],
            score: vec![0.0; T],
            logits: vec![0.0; T * s.vocab],
            dlogits: vec![0.0; T * s.vocab],
            wt: vec![0.0; HIDDEN * C],
            first: vec![0.0; T * C],
            f0: vec![0.0; T],
            layers: (0..LAYERS).map(|_| Layer::new()).collect(),
            loss: 0.0,
        }
    }

    /// Loss and gradients of one piece of text: text[at .. at + T] predicts the character after each one
    fn sample(&mut self, w: &[f32], text: &[usize], at: usize) {
        let s = self.s;
        let vocab = s.vocab;
        for t in 0..T {
            for c in 0..C {
                self.first[t * C + c] = w[s.tokens + text[at + t] * C + c] + w[s.places + t * C + c];
            }
        }
        norm(&self.first, &mut self.x, &mut self.f0);
        let begin = self.x.clone();
        for (i, l) in self.layers.iter_mut().enumerate() {
            norm(&self.x, &mut l.n1, &mut l.f1);
            for (y, wo) in [(&mut l.q, s.q[i]), (&mut l.k, s.k[i]), (&mut l.v, s.v[i])] {
                fill(y, 0.0);
                product(&l.n1, &w[wo..], y, T, C, C);
            }
            attend(l, &mut self.kt, &mut self.score);
            product(&l.o, &w[s.o[i]..], &mut self.x, T, C, C);
            norm(&self.x, &mut l.n2, &mut l.f2);
            fill(&mut l.h, 0.0);
            product(&l.n2, &w[s.up[i]..], &mut l.h, T, C, HIDDEN);
            for e in l.h.iter_mut() {
                *e = if *e > 0.0 { *e } else { 0.0 };
            }
            product(&l.h, &w[s.down[i]..], &mut self.x, T, HIDDEN, C);
        }
        fill(&mut self.logits, 0.0);
        product(&self.x, &w[s.head..], &mut self.logits, T, C, vocab);
        for t in 0..T {
            let logits = &mut self.logits[t * vocab..(t + 1) * vocab];
            let most = logits.iter().fold(-1e30f32, |m, &e| if e > m { e } else { m });
            let mut total = 0.0f32;
            for e in logits.iter_mut() {
                *e = (*e - most).exp();
                total += *e;
            }
            let next = text[at + t + 1];
            self.loss -= ((logits[next] / total) as f64).ln();
            for (j, (dl, &e)) in self.dlogits[t * vocab..(t + 1) * vocab].iter_mut().zip(logits.iter()).enumerate() {
                *dl = (e / total - if j == next { 1.0 } else { 0.0 }) / (T * BATCH) as f32;
            }
        }
        // and back
        outer(&self.x, &self.dlogits, &mut self.grad[s.head..], T, C, vocab);
        transpose(&w[s.head..], &mut self.wt, C, vocab);
        fill(&mut self.dx, 0.0);
        product(&self.dlogits, &self.wt, &mut self.dx, T, vocab, C);
        for i in (0..LAYERS).rev() {
            let l = &self.layers[i];
            outer(&l.h, &self.dx, &mut self.grad[s.down[i]..], T, HIDDEN, C);
            transpose(&w[s.down[i]..], &mut self.wt, HIDDEN, C);
            fill(&mut self.dh, 0.0);
            product(&self.dx, &self.wt, &mut self.dh, T, C, HIDDEN);
            for (d, &h) in self.dh.iter_mut().zip(&l.h) {
                *d = if h > 0.0 { *d } else { 0.0 };
            }
            outer(&l.n2, &self.dh, &mut self.grad[s.up[i]..], T, C, HIDDEN);
            transpose(&w[s.up[i]..], &mut self.wt, C, HIDDEN);
            fill(&mut self.d, 0.0);
            product(&self.dh, &self.wt, &mut self.d, T, HIDDEN, C);
            norm_back(&l.n2, &l.f2, &self.d, &mut self.dx);
            outer(&l.o, &self.dx, &mut self.grad[s.o[i]..], T, C, C);
            transpose(&w[s.o[i]..], &mut self.wt, C, C);
            fill(&mut self.dout, 0.0);
            product(&self.dx, &self.wt, &mut self.dout, T, C, C);
            attend_back(l, &mut self.vt, &mut self.score, &self.dout, &mut self.dq, &mut self.dk, &mut self.dv);
            fill(&mut self.d, 0.0);
            for (y, wo) in [(&self.dq, s.q[i]), (&self.dk, s.k[i]), (&self.dv, s.v[i])] {
                outer(&l.n1, y, &mut self.grad[wo..], T, C, C);
                transpose(&w[wo..], &mut self.wt, C, C);
                product(y, &self.wt, &mut self.d, T, C, C);
            }
            norm_back(&l.n1, &l.f1, &self.d, &mut self.dx);
        }
        fill(&mut self.d, 0.0);
        norm_back(&begin, &self.f0, &self.dx, &mut self.d);
        for t in 0..T {
            for c in 0..C {
                self.grad[s.tokens + text[at + t] * C + c] += self.d[t * C + c];
                self.grad[s.places + t * C + c] += self.d[t * C + c];
            }
        }
    }
}

fn work(s: &Shape, w: &[f32], text: &[usize], places: &[usize]) -> (f64, Vec<f32>) {
    let mut me = Worker::new(s);
    for &at in places {
        me.sample(w, text, at);
    }
    (me.loss, me.grad)
}

fn main() {
    let steps = 15;
    let raw = std::fs::read_to_string("shakespeare.txt").expect("shakespeare.txt next to the program");
    let letters: Vec<char> = raw.chars().collect::<BTreeSet<char>>().into_iter().collect();
    let code: HashMap<char, usize> = letters.iter().enumerate().map(|(i, &c)| (c, i)).collect();
    let text: Vec<usize> = raw.chars().map(|c| code[&c]).collect();
    let s = Shape::new(letters.len());
    let mut random = Random { state: 42 };
    let mut w: Vec<f32> = (0..s.size).map(|_| random.uniform() * 0.08).collect();
    let (mut m1, mut m2) = (vec![0.0f32; s.size], vec![0.0f32; s.size]);
    println!("{} weights, {} characters, {} kinds", s.size, text.len(), s.vocab);

    let (mut part, mut p1, mut p2, mut count) = (0.0f64, 1.0f64, 1.0f64, 0);
    for step in 1..=steps {
        let at: Vec<usize> = (0..BATCH).map(|_| random.below((text.len() - T - 1) as i64) as usize).collect();
        let (loss, g) = work(&s, &w, &text, &at);
        part += loss / (T * BATCH) as f64;
        let mut grad = vec![0.0f32; s.size];
        for (x, &y) in grad.iter_mut().zip(&g) {
            *x += y;
        }
        count += 1;
        // Adam
        p1 *= BETA1 as f64;
        p2 *= BETA2 as f64;
        let rate = RATE * 1.0f64.min(step as f64 / 100.0) as f32;
        let (a, b) = ((1.0 / (1.0 - p1)) as f32, (1.0 / (1.0 - p2)) as f32);
        for ((w, (m1, m2)), &g) in w.iter_mut().zip(m1.iter_mut().zip(m2.iter_mut())).zip(&grad) {
            *m1 = BETA1 * *m1 + (1.0 - BETA1) * g;
            *m2 = BETA2 * *m2 + (1.0 - BETA2) * g * g;
            *w -= rate * (*m1 * a) / ((*m2 * b).sqrt() + 1e-8);
        }
        if step % (steps / 10).max(1) == 0 {
            println!("step {:5}  loss {:.4}", step, part / count as f64);
            part = 0.0;
            count = 0;
        }
    }
}
