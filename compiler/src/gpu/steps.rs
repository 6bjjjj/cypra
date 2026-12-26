//! Several rounds of a loop in one start of an NVIDIA card. `step(a, b); step(b, a); step(a, b) ...` reads and writes both arrays completely in every round,
//! and that is what such a loop waits for. When a cell depends only on cells near it, a thread can take a piece of the array with an edge around it and
//! calculate K rounds before it writes: nobody ever sees the rounds between, because the next one writes all of that array again.
//!
//! This file finds the loops for which that is certain and writes their texts; std/gpucuda.h decides at run time which starts are done together.
//!  - The loop has two dimensions and gives every cell of one array a number, which depends only on cells of one other array at fixed distances (also
//!    round the edges). The indices are proven, and the arrays have exactly the size of the loop: `same` lists what the processor compares for that.
//!  - The number is 0 or 1 (or at most 3). So a cell is one bit (or two), 32 cells lie in one register, and the body is calculated with logic: that is
//!    where the speed comes from. The body is followed once with every number as a heap of bits with weights; what cannot be followed ends the attempt.
//!  - No number may leave its type on the way, so there is no error that these rounds would have to report.
use super::analyse::{at, Plan};
use super::kir::*;
use crate::ast::{BinOp, CmpOp};
use crate::types::IntK;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fmt::Write;
use std::rc::Rc;

/// What has to be as long as a dimension of the loop
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Debug)]
pub enum Size {
    Word(usize),
    Num(i128),
}
pub struct Text {
    /// Rounds in one start; an odd number, so that the result lands in the array that nobody reads
    pub rounds: u32,
    /// A thread writes so many columns and rows
    pub cols: u32,
    pub rows: u32,
    pub threads: u32,
    /// Rows of the edge: the array must have at least as many
    pub edge: u32,
    pub ptx: String,
}
pub struct Steps {
    pub from: usize,
    pub to: usize,
    /// The texts are right for cells up to this number, and give such cells
    pub top: u8,
    /// The ordinary loop gives such cells whatever it reads
    pub makes: bool,
    pub same: Vec<(Size, usize)>,
    /// Nothing else has to be tested, not even what the ordinary loop needs for its quick text
    pub own: bool,
    /// The one with the most rounds first
    pub texts: Vec<Text>,
}

type No = String;
type R<T> = Result<T, No>;
fn no<T>(why: impl Into<String>) -> R<T> { Err(why.into()) }

// -------------------------------------------------------------------- logic on 32 cells at a time

type Id = usize;
const ZERO: Id = 0;
const ONE: Id = 1;
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
enum N {
    Const,
    /// A bit of the cell at this distance
    Cell { dy: i32, dx: i32, bit: u8 },
    /// A function of three bits: bit 4 a + 2 b + c of the table, as lop3 wants it. Inputs that do not matter are ZERO
    Of([Id; 3], u8),
}
/// Tables of the inputs themselves: a function of them is written with these
const A: u8 = 0xF0;
const B: u8 = 0xCC;
const C: u8 = 0xAA;
const XOR3: u8 = A ^ B ^ C;
const MAJ: u8 = A & B | A & C | B & C;

struct Dag {
    n: Vec<N>,
    ids: HashMap<N, Id>,
    /// The row of all cells that it depends on, when it is only one
    row: Vec<Option<i32>>,
    /// How long `build` may still search
    tries: u32,
}
impl Dag {
    fn new() -> Dag {
        Dag { n: vec![N::Const; 2], ids: HashMap::new(), row: vec![None; 2], tries: 0 }
    }
    fn put(&mut self, n: N, row: Option<i32>) -> Id {
        if let Some(i) = self.ids.get(&n) { return *i; }
        self.n.push(n);
        self.row.push(row);
        self.ids.insert(n, self.n.len() - 1);
        self.n.len() - 1
    }
    fn cell(&mut self, dy: i32, dx: i32, bit: u8) -> Id { self.put(N::Cell { dy, dx, bit }, Some(dy)) }
    /// In one form for every function of the same bits, so that nothing is calculated twice
    fn of(&mut self, mut v: [Id; 3], mut t: u8) -> Id {
        let bit = |i: usize, j: usize| i >> (2 - j) & 1;
        let table = |f: &dyn Fn(usize) -> usize, t: u8| (0..8).fold(0u8, |r, i| r | (t >> f(i) & 1) << i);
        for j in 0..3 {
            let m = 4 >> j;
            if v[j] == ZERO { t = table(&|i| i & !m, t); }
            if v[j] == ONE { t = table(&|i| i | m, t); v[j] = ZERO; }
            for i in 0..j {
                if v[j] > ONE && v[i] == v[j] { t = table(&|x| if bit(x, i) == 1 { x | m } else { x & !m }, t); v[j] = ZERO; }
            }
            if table(&|i| i & !m, t) == table(&|i| i | m, t) { v[j] = ZERO; }
        }
        // (an input may have lost its meaning through a later one)
        for j in 0..3 {
            let m = 4 >> j;
            if table(&|i| i & !m, t) == table(&|i| i | m, t) { v[j] = ZERO; }
        }
        let mut real: Vec<usize> = (0..3).filter(|j| v[*j] > ONE).collect();
        real.sort_by_key(|j| v[*j]);
        let t = table(&|i| real.iter().enumerate().fold(0, |x, (new, old)| x | bit(i, new) << (2 - old)), t);
        let mut w = [ZERO; 3];
        for (new, old) in real.iter().enumerate() { w[new] = v[*old]; }
        match real.len() {
            0 => return if t & 1 == 1 { ONE } else { ZERO },
            1 if t == A => return w[0],
            _ => {}
        }
        let first = self.row[w[0]];
        let row = if real.iter().enumerate().all(|(i, _)| self.row[w[i]] == first) { first } else { None };
        self.put(N::Of(w, t), row)
    }
    fn and(&mut self, a: Id, b: Id) -> Id { self.of([a, b, ZERO], A & B) }
    fn or(&mut self, a: Id, b: Id) -> Id { self.of([a, b, ZERO], A | B) }
    fn xor(&mut self, a: Id, b: Id) -> Id { self.of([a, b, ZERO], A ^ B) }
    fn not(&mut self, a: Id) -> Id { self.of([a, ZERO, ZERO], !A) }
    /// c ? a : b
    fn pick(&mut self, c: Id, a: Id, b: Id) -> Id { self.of([c, a, b], A & B | !A & C) }

    /// The same thing for a cell in another row
    fn moved(&mut self, x: Id, by: i32, memo: &mut HashMap<Id, Id>) -> Id {
        if x <= ONE || by == 0 { return x; }
        if let Some(y) = memo.get(&x) { return *y; }
        let y = match self.n[x] {
            N::Cell { dy, dx, bit } => self.cell(dy + by, dx, bit),
            N::Of(v, t) => {
                let w = v.map(|i| self.moved(i, by, memo));
                self.of(w, t)
            }
            N::Const => x,
        };
        memo.insert(x, y);
        y
    }
    /// As it would be for row 0, for what depends on one row only: then what a row gives to the cells above and below it has one name
    fn plain(&mut self, x: Id) -> Id {
        match self.row[x] { Some(dy) => self.moved(x, -dy, &mut HashMap::new()), None => x }
    }
    /// All that these need, the inputs before what is made of them
    fn reach(&self, outs: &[Id]) -> BTreeSet<Id> {
        let (mut seen, mut todo) = (BTreeSet::new(), outs.to_vec());
        while let Some(x) = todo.pop() {
            if x > ONE && seen.insert(x) { if let N::Of(v, _) = self.n[x] { todo.extend(v); } }
        }
        seen
    }
    /// Instructions for 32 cells; what rows share counts once
    fn cost(&mut self, outs: &[Id]) -> usize {
        let all = self.reach(outs);
        let ops: BTreeSet<Id> = all.into_iter().filter(|x| matches!(self.n[*x], N::Of(..))).collect();
        ops.into_iter().map(|x| self.plain(x)).collect::<BTreeSet<_>>().len()
    }
    /// The values of these for given values of the cells, 64 cases at a time
    fn run(&self, outs: &[Id], cell: &dyn Fn(i32, i32, u8) -> u64) -> Vec<u64> {
        let mut v: HashMap<Id, u64> = [(ZERO, 0), (ONE, !0)].into();
        for x in self.reach(outs) {
            let r = match self.n[x] {
                N::Cell { dy, dx, bit } => cell(dy, dx, bit),
                N::Of(i, t) => lop3(v[&i[0]], v[&i[1]], v[&i[2]], t),
                N::Const => 0,
            };
            v.insert(x, r);
        }
        outs.iter().map(|x| v[x]).collect()
    }
}
fn lop3(a: u64, b: u64, c: u64, t: u8) -> u64 {
    (0..8).filter(|i| t >> i & 1 == 1).fold(0, |r, i| r | (if i & 4 != 0 { a } else { !a }) & (if i & 2 != 0 { b } else { !b }) & (if i & 1 != 0 { c } else { !c }))
}

// -------------------------------------------------------------------- numbers as heaps of bits

/// off + the sum of 2^i for every bit in heap i that is set. Sums only put heaps together; they are added up when somebody asks for the digits.
#[derive(Clone, PartialEq, Debug)]
struct Num {
    off: i128,
    heap: Vec<Vec<Id>>,
    lo: i128,
    hi: i128,
}
const WIDEST: usize = 24;
const ALL: (Mark, Mark) = ((0, 0), (-1, 1));
impl Num {
    fn new(v: i128) -> Num { Num { off: v, heap: vec![], lo: v, hi: v } }
    fn known(&self) -> Option<i128> { self.heap.iter().all(|h| h.is_empty()).then_some(self.off) }
    fn push(&mut self, i: usize, x: Id) {
        match x {
            ZERO => {}
            ONE => self.off += 1 << i,
            _ => {
                while self.heap.len() <= i { self.heap.push(vec![]); }
                self.heap[i].push(x);
            }
        }
    }
    fn plus(&self, o: &Num) -> Num {
        let mut r = self.clone();
        r.off += o.off;
        for (i, h) in o.heap.iter().enumerate() { h.iter().for_each(|x| r.push(i, *x)); }
        (r.lo, r.hi) = (self.lo + o.lo, self.hi + o.hi);
        r
    }
}
impl Dag {
    fn bit(&self, x: Id) -> Num {
        let mut n = Num::new(0);
        n.push(0, x);
        (n.lo, n.hi) = ((x == ONE) as i128, (x != ZERO) as i128);
        n
    }
    /// -x: a bit that counts -1 is -1 and its opposite that counts 1
    fn minus(&mut self, x: &Num) -> Num {
        let mut r = Num { off: -x.off, heap: vec![], lo: -x.hi, hi: -x.lo };
        for (i, h) in x.heap.iter().enumerate() {
            for b in h {
                r.off -= 1 << i;
                let n = self.not(*b);
                r.push(i, n);
            }
        }
        r
    }
    fn times(&mut self, x: &Num, c: i128) -> R<Num> {
        if c < 0 {
            let y = self.times(x, -c)?;
            return Ok(self.minus(&y));
        }
        if c >= 1 << 16 { return no("a large factor"); }
        let mut r = Num::new(x.off * c);
        for (i, h) in x.heap.iter().enumerate() {
            for k in (0..16).filter(|k| c >> k & 1 == 1) { h.iter().for_each(|b| r.push(i + k, *b)); }
        }
        (r.lo, r.hi) = (x.lo * c, x.hi * c);
        Ok(r)
    }
    /// c ? a : b
    fn choose(&mut self, c: Id, a: &Num, b: &Num) -> Num {
        if c <= ONE { return if c == ONE { a.clone() } else { b.clone() }; }
        let d = a.off - b.off;
        let mut r = Num::new(if d >= 0 { b.off } else { a.off });
        let other = self.not(c);
        for i in (0..100).filter(|i| d.abs() >> i & 1 == 1) { r.push(i, if d > 0 { c } else { other }); }
        for i in 0..a.heap.len().max(b.heap.len()) {
            // what both have stays as it is
            let (mut x, mut y) = (a.heap.get(i).cloned().unwrap_or_default(), b.heap.get(i).cloned().unwrap_or_default());
            x.retain(|e| match y.iter().position(|f| f == e) {
                Some(k) => { y.remove(k); r.push(i, *e); false }
                None => true,
            });
            for k in 0..x.len().max(y.len()) {
                let one = self.pick(c, x.get(k).copied().unwrap_or(ZERO), y.get(k).copied().unwrap_or(ZERO));
                r.push(i, one);
            }
        }
        (r.lo, r.hi) = (a.lo.min(b.lo), a.hi.max(b.hi));
        r
    }
    /// One bit for each weight: x = off + digits. Three bits of one weight become one of it and one of the next. Bits of one row go together first:
    /// then the rows above and below share what that gives.
    fn digits(&mut self, x: &Num) -> R<(i128, Vec<Id>)> {
        let (mut off, mut heap) = (x.off, x.heap.clone());
        let mut i = 0;
        while i < heap.len() {
            if i > WIDEST { return no("a large number"); }
            loop {
                // (no value has a bit there)
                if x.hi - off < 1 << i { heap[i].clear(); }
                let h = &mut heap[i];
                if h.len() < 2 { break; }
                h.sort_by_key(|b| (self.row[*b].map_or(i32::MAX, |r| r), *b));
                let alike = |k: usize, n: usize| self.row[h[k]].is_some() && h[k..k + n].iter().all(|b| self.row[*b] == self.row[h[k]]);
                let three = (0..h.len().saturating_sub(2)).find(|k| alike(*k, 3));
                let two = (0..h.len() - 1).find(|k| alike(*k, 2));
                let (k, n) = match (three, two) {
                    (Some(k), _) => (k, 3),
                    (_, Some(k)) if h.len() % 2 == 0 => (k, 2),
                    _ => (0, h.len().min(3)),
                };
                let v: Vec<Id> = h.drain(k..k + n).chain([ZERO]).take(3).collect();
                let v = [v[0], v[1], v[2]];
                for (j, t) in [(i, XOR3), (i + 1, MAJ)] {
                    match self.of(v, t) {
                        ZERO => {}
                        ONE => off += 1 << j,
                        b => {
                            while heap.len() <= j { heap.push(vec![]); }
                            heap[j].push(b);
                        }
                    }
                }
            }
            i += 1;
        }
        let mut v: Vec<Id> = heap.iter().map(|h| h.first().copied().unwrap_or(ZERO)).collect();
        while v.len() > 0 && (x.hi - off < 1 << (v.len() - 1) || v[v.len() - 1] == ZERO) { v.pop(); }
        Ok((off, v))
    }
    /// The digits of a number that is not negative, without anything to add
    fn planes(&mut self, x: &Num) -> R<Vec<Id>> {
        if x.lo < 0 { return no("the digits of a negative number"); }
        let (off, v) = self.digits(x)?;
        if off == 0 { return Ok(v); }
        // the rest is added modulo 2^n
        let n = (128 - x.hi.leading_zeros()) as usize;
        let (mut out, mut carry) = (vec![], ZERO);
        for i in 0..n {
            let (a, b) = (v.get(i).copied().unwrap_or(ZERO), if off >> i & 1 == 1 { ONE } else { ZERO });
            out.push(self.of([a, b, carry], XOR3));
            carry = self.of([a, b, carry], MAJ);
        }
        Ok(out)
    }
    fn from_planes(&self, v: &[Id], hi: i128) -> Num {
        let mut r = Num::new(0);
        v.iter().enumerate().for_each(|(i, x)| r.push(i, *x));
        r.lo = r.off;
        r.hi = hi.min(r.off + r.heap.iter().enumerate().map(|(i, h)| (h.len() as i128) << i).sum::<i128>());
        r
    }
    /// x < 0, x == 0
    fn sign(&mut self, x: &Num, equal: bool) -> R<Id> {
        let (off, v) = self.digits(x)?;
        let t = -off;
        if t < 0 { return Ok(ZERO); }
        if t >= 1 << v.len() { return Ok(if equal { ZERO } else { ONE }); }
        let mut r = if equal { ONE } else { ZERO };
        for (i, b) in v.into_iter().enumerate() {
            let one = t >> i & 1 == 1;
            r = match (equal, one) {
                (true, true) => self.and(r, b),
                (true, false) => self.of([r, b, ZERO], A & !B),
                (false, true) => self.of([r, b, ZERO], A | !B),
                (false, false) => self.of([r, b, ZERO], A & !B),
            };
        }
        Ok(r)
    }
    fn compare(&mut self, op: CmpOp, a: &Num, b: &Num) -> R<Id> {
        let m = self.minus(b);
        let d = a.plus(&m);
        Ok(match op {
            CmpOp::Eq => self.sign(&d, true)?,
            CmpOp::Ne => { let x = self.sign(&d, true)?; self.not(x) }
            CmpOp::Lt => self.sign(&d, false)?,
            CmpOp::Ge => { let x = self.sign(&d, false)?; self.not(x) }
            CmpOp::Le => self.sign(&d.plus(&Num::new(-1)), false)?,
            CmpOp::Gt => { let x = self.sign(&d.plus(&Num::new(-1)), false)?; self.not(x) }
            _ => return no("a comparison"),
        })
    }
}

// -------------------------------------------------------------------- fewer instructions for the same function

impl Dag {
    /// A function of up to six bits as few lop3: three of them become one or two others, until three are left. `room`: so many are allowed
    fn build(&mut self, v: &[Id], t: u64, room: usize) -> Option<Id> {
        let n = v.len();
        let put = |i: usize, j: usize, x: usize| i & !(1 << j) | x << j;
        // bits that do not matter
        for j in 0..n {
            if (0..1usize << n).all(|i| t >> put(i, j, 0) & 1 == t >> put(i, j, 1) & 1) {
                let w: Vec<Id> = (0..n).filter(|k| *k != j).map(|k| v[k]).collect();
                let u = (0..1usize << (n - 1)).fold(0u64, |r, i| r | (t >> (i & ((1 << j) - 1) | (i >> j) << (j + 1)) & 1) << i);
                return self.build(&w, u, room);
            }
        }
        if n <= 3 {
            if room == 0 { return None; }
            let mut w = [ZERO; 3];
            w[..n].copy_from_slice(v);
            // bit j of the index is v[j]
            let u = (0..8usize).fold(0u8, |r, i| { let k = (0..n).fold(0, |k, j| k | (i >> (2 - j) & 1) << j); r | ((t >> k & 1) as u8) << i });
            return Some(self.of(w, u));
        }
        if room < n / 2 || self.tries == 0 { return None; }
        self.tries -= 1;
        for a in 0..n { for b in a + 1..n { for c in b + 1..n {
            let rest: Vec<usize> = (0..n).filter(|j| ![a, b, c].contains(j)).collect();
            // what is left of the function for each of the eight cases
            let part = |x: usize| (0..1usize << rest.len()).fold(0u64, |r, i| {
                let k = rest.iter().enumerate().fold((x & 1) << a | (x >> 1 & 1) << b | (x >> 2 & 1) << c, |k, (q, j)| k | (i >> q & 1) << j);
                r | (t >> k & 1) << i
            });
            let parts: Vec<u64> = (0..8).map(part).collect();
            let mut kinds: Vec<u64> = vec![];
            for p in &parts { if !kinds.contains(p) { kinds.push(*p); } }
            let bits = match kinds.len() { 0..=2 => 1, 3 | 4 => 2, _ => continue };
            if room < bits + 1 { continue; }
            // which number stands for which kind: this can matter for what follows
            let ways: &[[usize; 4]] = if bits == 1 { &[[0, 1, 0, 0]] } else { &[[0, 1, 2, 3], [0, 1, 3, 2], [0, 3, 1, 2]] };
            for code in ways {
                for spare in 0..if kinds.len() == 3 { 3 } else { 1 } {
                    let of_kind = |k: usize| code[k];
                    let mut now = vec![];
                    for q in 0..bits {
                        let u = (0..8usize).fold(0u8, |r, i| { let x = (i >> 2 & 1) | (i >> 1 & 1) << 1 | (i & 1) << 2; let k = kinds.iter().position(|p| *p == parts[x]).unwrap(); r | ((of_kind(k) >> q & 1) as u8) << i });
                        now.push(self.of([v[a], v[b], v[c]], u));
                    }
                    let w: Vec<Id> = now.iter().copied().chain(rest.iter().map(|j| v[*j])).collect();
                    let u = (0..1usize << w.len()).fold(0u64, |r, i| {
                        let k = (0..kinds.len()).find(|k| of_kind(*k) == i & ((1 << bits) - 1)).unwrap_or(spare);
                        r | (kinds[k] >> (i >> bits) & 1) << i
                    });
                    if let Some(x) = self.build(&w, u, room - bits) { return Some(x); }
                }
            }
        } } }
        None
    }
    /// Tries to make the outputs anew from things that lie not far behind them
    fn better(&mut self, outs: &[Id]) -> Vec<Id> {
        let mut best = outs.to_vec();
        for o in 0..outs.len() {
            let mut cut: BTreeSet<Id> = [best[o]].into();
            let start = best[o];
            for _ in 0..60 {
                let Some(x) = cut.iter().rev().copied().find(|x| matches!(self.n[*x], N::Of(..)) && self.row[*x].is_none()) else { break };
                let N::Of(v, _) = self.n[x] else { break };
                cut.remove(&x);
                cut.extend(v.into_iter().filter(|i| *i > ONE));
                if cut.len() > 9 { break; }
                if cut.len() < 2 || cut.len() > 6 { continue; }
                let v: Vec<Id> = cut.iter().copied().collect();
                let t = self.table(start, &v);
                let now = self.cost(&best);
                self.tries = 400;
                for room in 1..=6 {
                    if let Some(y) = self.build(&v, t, room) {
                        let mut with = best.clone();
                        with[o] = y;
                        if self.cost(&with) < now { best = with; }
                        break;
                    }
                }
            }
        }
        best
    }
    /// The table of x as a function of these (at most six)
    fn table(&self, x: Id, v: &[Id]) -> u64 {
        const BITS: [u64; 6] = [0xAAAA_AAAA_AAAA_AAAA, 0xCCCC_CCCC_CCCC_CCCC, 0xF0F0_F0F0_F0F0_F0F0, 0xFF00_FF00_FF00_FF00, 0xFFFF_0000_FFFF_0000, 0xFFFF_FFFF_0000_0000];
        fn go(d: &Dag, x: Id, memo: &mut HashMap<Id, u64>) -> u64 {
            if let Some(r) = memo.get(&x) { return *r; }
            let r = match d.n[x] { N::Of(i, t) => { let w = i.map(|y| go(d, y, memo)); lop3(w[0], w[1], w[2], t) } _ => 0 };
            memo.insert(x, r);
            r
        }
        let mut memo: HashMap<Id, u64> = v.iter().enumerate().map(|(i, x)| (*x, BITS[i])).chain([(ZERO, 0), (ONE, !0)]).collect();
        go(self, x, &mut memo)
    }
    /// Puts functions that are used once into the one that uses them, while there are not more than three inputs
    fn pack(&mut self, outs: &[Id]) -> Vec<Id> {
        let all = self.reach(outs);
        let mut uses: HashMap<Id, usize> = HashMap::new();
        for x in all.iter().map(|x| self.plain(*x)).collect::<BTreeSet<_>>() {
            if let N::Of(v, _) = self.n[x] { for i in v.into_iter().filter(|i| *i > ONE) { let p = self.plain(i); *uses.entry(p).or_default() += 1; } }
        }
        for x in outs { let p = self.plain(*x); *uses.entry(p).or_default() += 2; }
        let mut new: HashMap<Id, Id> = [(ZERO, ZERO), (ONE, ONE)].into();
        for x in all {
            let y = match self.n[x] {
                N::Of(v, t) => {
                    let mut v: Vec<Id> = v.into_iter().filter(|i| *i > ONE).collect();
                    let mut f = t; // (the inputs that matter come first, see `of`)
                    loop {
                        let once = (0..v.len()).find(|i| {
                            let N::Of(w, _) = self.n[v[*i]] else { return false };
                            let all: BTreeSet<Id> = v.iter().copied().filter(|j| *j != v[*i]).chain(w.into_iter().filter(|j| *j > ONE)).collect();
                            let p = self.plain(v[*i]);
                            all.len() <= 3 && uses.get(&p) == Some(&1)
                        });
                        let Some(i) = once else { break };
                        let N::Of(w, u) = self.n[v[i]] else { break };
                        let all: Vec<Id> = v.iter().copied().filter(|j| *j != v[i]).chain(w.into_iter().filter(|j| *j > ONE)).collect::<BTreeSet<_>>().into_iter().collect();
                        let old = v.clone();
                        f = (0..8usize).fold(0u8, |r, k| {
                            let is = |x: Id| x > ONE && all.iter().position(|y| *y == x).is_some_and(|q| k >> (2 - q) & 1 == 1);
                            let inner = u >> (w.iter().fold(0, |s, x| s * 2 + is(*x) as usize)) & 1;
                            let s = (0..3).fold(0, |s, q| s * 2 + old.get(q).map_or(0, |x| if q == i { inner as usize } else { is(*x) as usize }));
                            r | (f >> s & 1) << k
                        });
                        v = all;
                    }
                    let mut w = [ZERO; 3];
                    for (q, x) in v.iter().enumerate() { w[q] = new[x]; }
                    self.of(w, f)
                }
                _ => x,
            };
            new.insert(x, y);
        }
        outs.iter().map(|x| new[x]).collect()
    }
}

// -------------------------------------------------------------------- following the body

/// An index: factors of the two variables of the loop + a number + words. `round`: only its rest by the length of that dimension is known. That is enough for
/// an index that is `inside`, at least 0 and less than the length
#[derive(Clone, PartialEq, Debug, Default)]
struct Lin {
    y: [i128; 2],
    c: i128,
    w: BTreeMap<usize, i128>,
    round: Option<usize>,
    inside: bool,
}
/// A number + so many times the length of the dimension
type Mark = (i128, i128);
/// The dimensions have at least so many cells wherever the texts run
const LEAST: i128 = 4;
#[derive(Clone, PartialEq, Debug)]
enum Val {
    Num(Num),
    Bool(Id),
    At(Lin),
    /// A condition on the place alone: which dimension, the first and the last place where it can hold, and those where it does not
    Where(usize, (Mark, Mark), (Mark, Mark)),
}
#[derive(PartialEq, Clone, Copy, Debug)]
enum Flow { Next, Break, Continue, Stop }

#[derive(Clone, Default)]
struct State {
    env: HashMap<Reg, Val>,
    arr: HashMap<(Reg, i128), Val>,
    out: Option<Num>,
}
struct Follow<'a> {
    k: &'a Kernel,
    p: &'a Plan,
    d: Dag,
    from: usize,
    to: usize,
    /// Digits of a cell
    bits: u8,
    words: [BTreeSet<usize>; 2],
    fixed: [Option<i128>; 2],
    same: BTreeSet<(Size, usize)>,
    s: State,
    rounds: usize,
    reach: [i32; 2],
    /// Every index was proven here
    own: bool,
}

impl Follow<'_> {
    /// The variable of dimension a counts from 0
    fn axis(&mut self, a: usize, reg: Reg, lo: &E, hi: &E) -> R<()> {
        if lo.as_int() != Some(0) { return no("the loop does not begin with 0"); }
        let v = self.value(hi)?;
        self.length(&v, a)?;
        let mut y = [0; 2];
        y[a] = 1;
        self.s.env.insert(reg, Val::At(Lin { y, ..Lin::default() }));
        Ok(())
    }
    /// This number is the length of the dimension
    fn length(&mut self, v: &Val, a: usize) -> R<()> {
        match v {
            Val::At(l) if l.y == [0, 0] && l.c == 0 && l.round.is_none() && l.w.len() == 1 && l.w.values().all(|c| *c == 1) => {
                let w = *l.w.keys().next().unwrap();
                self.words[a].insert(w);
                self.same.insert((Size::Word(w), a));
            }
            Val::Num(n) => {
                let Some(c) = n.known().filter(|c| *c >= 1) else { return no("a length that is calculated") };
                if self.fixed[a].is_some_and(|f| f != c) { return no("two lengths of a dimension"); }
                self.fixed[a] = Some(c);
                self.same.insert((Size::Num(c), a));
            }
            _ => return no("a length that is calculated"),
        }
        Ok(())
    }
    /// The factor of variable a and the number behind it, up to multiples of the length
    fn rest(&self, l: &Lin, a: usize) -> Option<(i128, i128)> {
        if l.y[1 - a] != 0 || l.round.is_some_and(|r| r != a) || !l.w.keys().all(|w| self.words[a].contains(w)) { return None; }
        let c = match self.fixed[a] {
            Some(n) => { let r = l.c.rem_euclid(n); if r * 2 > n { r - n } else { r } }
            None => l.c,
        };
        Some((l.y[a], c))
    }
    /// Is this index inside of dimension a while the variable of the loop goes over these places?
    fn within(&self, l: &Lin, a: usize, places: (Mark, Mark)) -> bool {
        if l.round.is_some() { return l.round == Some(a) && l.inside; }
        if l.y[1 - a] != 0 || !(0..=1).contains(&l.y[a]) || !l.w.keys().all(|w| self.words[a].contains(w)) { return false; }
        let (f, k) = (l.y[a], l.w.values().sum::<i128>());
        let (first, last) = ((places.0.0 * f + l.c, places.0.1 * f + k), (places.1.0 * f + l.c, places.1.1 * f + k));
        match self.fixed[a] {
            Some(n) => first.0 + first.1 * n >= 0 && last.0 + last.1 * n < n,
            None => (first.1 >= 0 && first.0 >= -LEAST * first.1) && (last.1 == 1 && last.0 < 0 || last.1 == 0 && last.0 < LEAST),
        }
    }
    fn lin(v: &Val) -> Option<Lin> {
        match v {
            Val::At(l) => Some(l.clone()),
            Val::Num(n) => Some(Lin { c: n.known()?, ..Lin::default() }),
            _ => None,
        }
    }
    fn tidy(l: Lin) -> Val {
        if l.y == [0, 0] && l.w.is_empty() && l.round.is_none() { Val::Num(Num::new(l.c)) } else { Val::At(l) }
    }
    fn sum(a: &Lin, b: &Lin, f: i128) -> R<Lin> {
        if b.round.is_some() && (f != 1 || a.round.is_some() || a.y != [0, 0]) || a.round.is_some() && b.y != [0, 0] { return no("two places added"); }
        let mut r = a.clone();
        for i in 0..2 { r.y[i] += b.y[i] * f; }
        r.c += b.c * f;
        for (w, c) in &b.w { *r.w.entry(*w).or_default() += c * f; }
        r.w.retain(|_, c| *c != 0);
        r.round = a.round.or(b.round);
        r.inside = false;
        Ok(r)
    }
    fn fits(n: Num, t: KT) -> R<Val> {
        let r = t.range();
        if n.lo < r.0 || n.hi > r.1 { return no("a number may leave its type"); }
        Ok(Val::Num(n))
    }
    fn number(&mut self, e: &E) -> R<Num> {
        match self.value(e)? {
            Val::Num(n) => Ok(n),
            Val::Bool(b) => Ok(self.d.bit(b)),
            _ => no("a number that depends on the place or comes from outside"),
        }
    }
    fn truth(&mut self, e: &E) -> R<Id> {
        match self.value(e)? {
            Val::Bool(b) => Ok(b),
            _ => no("a condition on the place"),
        }
    }

    fn value(&mut self, e: &E) -> R<Val> {
        if self.d.n.len() > 60_000 { return no("too much"); }
        Ok(match &e.k {
            KX::Int(v) => Val::Num(Num::new(*v)),
            KX::Bool(b) => Val::Bool(if *b { ONE } else { ZERO }),
            KX::Reg(r) => match self.s.env.get(r) { Some(v) => v.clone(), None => return no("a variable without a value") },
            KX::Word(w) if self.k.words[*w].t.is_int() => Val::At(Lin { w: [(*w, 1)].into(), ..Lin::default() }),
            KX::Bin(op, a, b) if e.t.is_int() => self.calc(*op, a, b, e.t)?,
            KX::Bin(op, a, b) if e.t == KT::Bool => {
                let (x, y) = (self.truth(a)?, self.truth(b)?);
                Val::Bool(match op { BinOp::And => self.d.and(x, y), BinOp::Or => self.d.or(x, y), BinOp::Xor => self.d.xor(x, y), _ => return no("an operation") })
            }
            KX::Neg(a) if e.t.is_int() => { let x = self.number(a)?; Self::fits(self.d.minus(&x), e.t)? }
            KX::Inv(a) if e.t.is_int() && e.t.range().0 < 0 => { let x = self.number(a)?; Self::fits(self.d.minus(&x).plus(&Num::new(-1)), e.t)? }
            KX::Num(a) => match self.value(a)? {
                Val::Num(n) if e.t.is_int() => Self::fits(n, e.t)?,
                Val::Num(n) if e.t == KT::Bool => Val::Bool(self.d.compare(CmpOp::Ne, &n, &Num::new(0))?),
                Val::Bool(b) if e.t.is_int() => Val::Num(self.d.bit(b)),
                Val::Bool(b) if e.t == KT::Bool => Val::Bool(b),
                // the plan has shown that indices fit into 32 bits
                Val::At(l) if e.t.is_int() && e.t.range().1 >= i32::MAX as i128 => Val::At(l),
                _ => return no("a conversion"),
            },
            KX::Not(a) => match self.value(a)? {
                Val::Bool(b) => Val::Bool(self.d.not(b)),
                Val::Where(a, x, y) => Val::Where(a, y, x),
                _ => return no("not"),
            },
            KX::And(a, b) | KX::Or(a, b) => {
                let and = matches!(e.k, KX::And(..));
                let x = self.value(a)?;
                if x == Val::Bool(if and { ZERO } else { ONE }) { return Ok(x); }
                match (x, self.value(b)?) {
                    (Val::Bool(ZERO | ONE), y) => y,
                    (x, Val::Bool(y @ (ZERO | ONE))) => if (y == ONE) == and { x } else { Val::Bool(y) },
                    (Val::Bool(x), Val::Bool(y)) => Val::Bool(if and { self.d.and(x, y) } else { self.d.or(x, y) }),
                    (Val::Where(a, ..), Val::Where(..)) => Val::Where(a, ALL, ALL),
                    _ => return no("a value that depends on the place"),
                }
            }
            KX::Cmp(op, a, b) => self.test(*op, a, b)?,
            KX::Sel(c, a, b) => {
                let c = self.value(c)?;
                match c {
                    Val::Bool(ONE) => self.value(a)?,
                    Val::Bool(ZERO) => self.value(b)?,
                    _ => { let (x, y) = (self.value(a)?, self.value(b)?); self.merge(&c, &x, &y)? }
                }
            }
            KX::Fun(f @ ("min" | "max"), v) if e.t.is_int() && v.len() == 2 => {
                let (x, y) = (self.number(&v[0])?, self.number(&v[1])?);
                let less = self.d.compare(CmpOp::Lt, &x, &y)?;
                let mut n = if *f == "min" { self.d.choose(less, &x, &y) } else { self.d.choose(less, &y, &x) };
                if *f == "min" { n.hi = x.hi.min(y.hi) } else { n.lo = x.lo.max(y.lo) }
                Val::Num(n)
            }
            KX::Load(b, p, 0) if *b == self.from => {
                let v = self.place(p)?;
                let (dy, dx) = (v[0], v[1]);
                if dy.abs() > 8 || dx.abs() > 8 { return no("a cell far away"); }
                self.reach = [self.reach[0].max(dy.abs() as i32), self.reach[1].max(dx.abs() as i32)];
                self.cell(dy as i32, dx as i32)
            }
            KX::Elem(r, i) => {
                let Val::Num(i) = self.value(i)? else { return no("an element of a local list") };
                let info = &self.k.regs[*r];
                let of = |x: &KX| match x { KX::Int(v) => Some(Val::Num(Num::new(*v))), KX::Bool(b) => Some(Val::Bool(if *b { ONE } else { ZERO })), _ => None };
                match (i.known(), &info.table) {
                    (Some(i), Some(t)) => match t.get(i as usize).and_then(of) { Some(v) => v, None => return no("an element of a table") },
                    (Some(i), None) => match self.s.arr.get(&(*r, i)) { Some(v) => v.clone(), None => return no("an element without a value") },
                    // one of few: a rule written as a table
                    (None, Some(t)) if i.lo >= 0 && i.hi < t.len() as i128 && t.len() <= 32 => {
                        let Some(v) = t.iter().map(of).collect::<Option<Vec<Val>>>() else { return no("a table") };
                        let mut r = v[i.hi as usize].clone();
                        for n in (i.lo..i.hi).rev() {
                            let c = Val::Bool(self.d.compare(CmpOp::Eq, &i, &Num::new(n))?);
                            r = self.merge(&c, &v[n as usize], &r)?;
                        }
                        r
                    }
                    _ => return no("an element of a local list"),
                }
            }
            _ => return no("something that has no counterpart in logic"),
        })
    }
    fn cell(&mut self, dy: i32, dx: i32) -> Val {
        let kt = self.k.bufs[self.from].leaves[0].t;
        if kt == KT::Bool { return Val::Bool(self.d.cell(dy, dx, 0)); }
        let mut n = Num::new(0);
        n.hi = (1 << self.bits) - 1;
        for i in 0..self.bits {
            let mut b = self.d.cell(dy, dx, i);
            if i == 7 && kt == KT::Int(IntK::I8) { b = self.d.not(b); n.off -= 128; (n.lo, n.hi) = (-128, 127); }
            n.push(i as usize, b);
        }
        Val::Num(n)
    }
    /// The distance from the cell of this iteration
    fn place(&mut self, p: &Rc<Place>) -> R<[i128; 2]> {
        if p.index.len() != 2 || p.dims.len() != 2 { return no("an array with another shape"); }
        for a in 0..2 {
            let v = self.value(&p.dims[a])?;
            self.length(&v, a)?;
        }
        let mut out = [0; 2];
        for a in 0..2 {
            let v = self.value(&p.index[a])?;
            let Some(l) = Self::lin(&v) else { return no("an index that depends on a cell") };
            match self.rest(&l, a) {
                Some((1, c)) => out[a] = c,
                _ => return no("an index that is not at a fixed distance"),
            }
            if !self.within(&l, a, ALL) {
                // then the plan has to know it; what the processor tests for that counts, too
                self.own = false;
                if !self.p.free.get(&at(p)).is_some_and(|v| v[a]) { return no("an index without a proof"); }
            }
        }
        Ok(out)
    }
    fn calc(&mut self, op: BinOp, a: &E, b: &E, t: KT) -> R<Val> {
        let (x, y) = (self.value(a)?, self.value(b)?);
        if matches!(x, Val::At(_)) || matches!(y, Val::At(_)) {
            let (Some(l), Some(m)) = (Self::lin(&x), Self::lin(&y)) else { return no("a place and a cell") };
            return Ok(match op {
                BinOp::Add => Self::tidy(Self::sum(&l, &m, 1)?),
                BinOp::Sub => Self::tidy(Self::sum(&l, &m, -1)?),
                BinOp::Mod => {
                    // which dimension is it about? The rest by its length does not change what `rest` tells
                    let a = match l.y { [1, 0] => 0, [0, 1] => 1, _ => return no("a rest") };
                    if l.round.is_some_and(|r| r != a) { return no("a rest"); }
                    self.length(&y, a)?;
                    Val::At(Lin { round: Some(a), inside: true, ..l })
                }
                _ => return no("an index"),
            });
        }
        let (Val::Num(x), Val::Num(y)) = (x, y) else { return no("an operation") };
        let two = |v: &Num| v.known().filter(|v| *v > 0 && v & (v - 1) == 0).map(|v| v.trailing_zeros() as usize);
        let r = match op {
            BinOp::Add | BinOp::WAdd => x.plus(&y),
            BinOp::Sub | BinOp::WSub => { let m = self.d.minus(&y); x.plus(&m) }
            BinOp::Mul | BinOp::WMul => match (x.known(), y.known()) {
                (_, Some(c)) => self.d.times(&x, c)?,
                (Some(c), _) => self.d.times(&y, c)?,
                _ => {
                    let (u, v) = (self.d.planes(&x)?, self.d.planes(&y)?);
                    if u.len() * v.len() > 36 { return no("a product of large numbers"); }
                    let mut r = Num::new(0);
                    for (i, p) in u.iter().enumerate() { for (j, q) in v.iter().enumerate() { let b = self.d.and(*p, *q); r.push(i + j, b); } }
                    r.hi = x.hi * y.hi;
                    r
                }
            },
            BinOp::Shl => match y.known() { Some(n @ 0..=15) => self.d.times(&x, 1 << n)?, _ => return no("a shift") },
            BinOp::Mod | BinOp::FloorDiv | BinOp::Shr => {
                let n = if op == BinOp::Shr { y.known().filter(|n| (0..=40).contains(n)).map(|n| n as usize) } else { two(&y) };
                let Some(n) = n else { return no("a division") };
                let v = self.d.planes(&x)?;
                if op == BinOp::Mod { self.d.from_planes(&v[..n.min(v.len())], x.hi.min((1 << n) - 1)) } else { self.d.from_planes(&v[n.min(v.len())..], x.hi >> n) }
            }
            BinOp::And | BinOp::Or | BinOp::Xor => {
                let (u, v) = (self.d.planes(&x)?, self.d.planes(&y)?);
                let n = u.len().max(v.len());
                let f = match op { BinOp::And => A & B, BinOp::Or => A | B, _ => A ^ B };
                let w: Vec<Id> = (0..n).map(|i| self.d.of([u.get(i).copied().unwrap_or(ZERO), v.get(i).copied().unwrap_or(ZERO), ZERO], f)).collect();
                self.d.from_planes(&w, (1 << n) - 1)
            }
            BinOp::Min | BinOp::Max => { let c = self.d.compare(CmpOp::Lt, &x, &y)?; if op == BinOp::Min { self.d.choose(c, &x, &y) } else { self.d.choose(c, &y, &x) } }
            _ => return no("an operation"),
        };
        Self::fits(r, t)
    }
    fn test(&mut self, op: CmpOp, a: &E, b: &E) -> R<Val> {
        let (x, y) = (self.value(a)?, self.value(b)?);
        if let (Val::Bool(x), Val::Bool(y)) = (&x, &y) {
            let d = self.d.xor(*x, *y);
            return Ok(Val::Bool(match op { CmpOp::Ne => d, CmpOp::Eq => self.d.not(d), _ => return no("a comparison") }));
        }
        if matches!(x, Val::At(_)) || matches!(y, Val::At(_)) {
            let (Some(l), Some(m)) = (Self::lin(&x), Self::lin(&y)) else { return no("a place and a cell") };
            let l = Self::sum(&l, &m, -1)?;
            let a = match l.y { [_, 0] if l.y[0].abs() == 1 => 0, [0, _] if l.y[1].abs() == 1 => 1, _ => return no("a comparison of numbers from outside") };
            if l.round.is_some() || !l.w.keys().all(|w| self.words[a].contains(w)) { return Ok(Val::Where(a, ALL, ALL)); }
            // variable < c + n * length, with the variable alone on its side
            let (up, n) = (l.y[a] == 1, l.w.values().sum::<i128>());
            let (c, n, op) = if up { (-l.c, -n, op) } else { (l.c, n, op.flip()) };
            let (c, n) = match self.fixed[a] { Some(f) if n == 0 && c * 2 > f => (c - f, 1), _ => (c, n) };
            let (before, from) = ((ALL.0, (c - 1, n)), ((c, n), ALL.1)); // below c, and from c on
            let (upto, after) = ((ALL.0, (c, n)), ((c + 1, n), ALL.1));
            let but = if (c, n) == ALL.0 { after } else if (c, n) == ALL.1 { before } else { ALL };
            let (t, f) = match op {
                CmpOp::Lt => (before, from),
                CmpOp::Le => (upto, after),
                CmpOp::Ge => (from, before),
                CmpOp::Gt => (after, upto),
                CmpOp::Eq => (((c, n), (c, n)), but),
                CmpOp::Ne => (but, ((c, n), (c, n))),
                _ => return no("a comparison"),
            };
            return Ok(Val::Where(a, t, f));
        }
        match (x, y) {
            (Val::Num(x), Val::Num(y)) => Ok(Val::Bool(self.d.compare(op, &x, &y)?)),
            _ => no("a comparison"),
        }
    }
    /// c ? x : y
    fn merge(&mut self, c: &Val, x: &Val, y: &Val) -> R<Val> {
        if x == y { return Ok(x.clone()); }
        match (c, x, y) {
            (Val::Bool(ONE), ..) => Ok(x.clone()),
            (Val::Bool(ZERO), ..) => Ok(y.clone()),
            (Val::Bool(c), Val::Num(a), Val::Num(b)) => Ok(Val::Num(self.d.choose(*c, a, b))),
            (Val::Bool(c), Val::Bool(a), Val::Bool(b)) => Ok(Val::Bool(self.d.pick(*c, *a, *b))),
            (Val::Where(a, only, other), ..) => {
                // `y - 1 if y > 0 else h - 1`: two ways to write the same place
                let (Some(l), Some(m)) = (Self::lin(x), Self::lin(y)) else { return no("a value that depends on the place") };
                for d in 0..2 {
                    let (Some(p), Some(q)) = (self.rest(&l, d), self.rest(&m, d)) else { continue };
                    let inside = *a == d && self.within(&l, d, *only) && self.within(&m, d, *other);
                    let make = |(f, c): (i128, i128)| { let mut y = [0; 2]; y[d] = f; Val::At(Lin { y, c, w: BTreeMap::new(), round: Some(d), inside }) };
                    if p == q { return Ok(make(p)); }
                    // where only one place is left, both must agree there
                    let agree = |r: &(Mark, Mark)| *a == d && r.0 == r.1 && {
                        let one = |f: i128, c: i128| self.rest(&Lin { c: f * r.0.0 + c, ..Lin::default() }, d);
                        one(p.0, p.1) == one(q.0, q.1)
                    };
                    if agree(only) { return Ok(make(q)); }
                    if agree(other) { return Ok(make(p)); }
                }
                no("an index that jumps")
            }
            _ => no("a value that depends on the place"),
        }
    }

    fn block(&mut self, b: &[KS]) -> R<Flow> {
        for s in b {
            match s {
                KS::Set(r, e) => {
                    let v = self.value(e)?;
                    self.s.env.insert(*r, v);
                }
                KS::SetElem(r, i, e) => {
                    let Some(i) = self.number(i)?.known() else { return no("an element of a local list") };
                    let v = self.value(e)?;
                    self.s.arr.insert((*r, i), v);
                }
                KS::Fresh(v) => self.s.arr.retain(|k, _| !v.contains(&k.0)),
                KS::Store(b, p, 0, e) if *b == self.to => {
                    if self.place(p)? != [0, 0] { return no("a cell that is not that of the iteration"); }
                    self.s.out = Some(self.number(e)?);
                }
                KS::If(c, x, y) => {
                    let c = self.value(c)?;
                    let f = match c {
                        Val::Bool(ONE) => self.block(x)?,
                        Val::Bool(ZERO) => self.block(y)?,
                        _ => {
                            let before = self.s.clone();
                            let f = self.block(x)?;
                            let one = std::mem::replace(&mut self.s, before);
                            if (f, self.block(y)?) != (Flow::Next, Flow::Next) { return no("a way out that depends on a cell"); }
                            let two = std::mem::take(&mut self.s);
                            for (r, v) in &one.env {
                                if let Some(w) = two.env.get(r) {
                                    // (a variable that has no common value may still be one that nobody reads any more)
                                    if let Ok(v) = self.merge(&c, v, w) { self.s.env.insert(*r, v); }
                                }
                            }
                            for (r, v) in &one.arr {
                                if let Some(w) = two.arr.get(r) { if let Ok(v) = self.merge(&c, v, w) { self.s.arr.insert(*r, v); } }
                            }
                            self.s.out = match (one.out, two.out) {
                                (Some(a), Some(b)) => match self.merge(&c, &Val::Num(a), &Val::Num(b))? { Val::Num(n) => Some(n), _ => None },
                                (None, None) => None,
                                _ => return no("a cell that may not be written"),
                            };
                            Flow::Next
                        }
                    };
                    if f != Flow::Next { return Ok(f); }
                }
                KS::For { var, lo, hi, step, body } => {
                    let (Some(lo), Some(hi)) = (self.number(lo)?.known(), self.number(hi)?.known()) else { return no("a loop with unknown bounds") };
                    let mut i = lo;
                    while if *step > 0 { i < hi } else { i > hi } {
                        self.rounds += 1;
                        if self.rounds > 200 || *step == 0 { return no("a long loop"); }
                        self.s.env.insert(*var, Val::Num(Num::new(i)));
                        match self.block(body)? { Flow::Break => break, Flow::Stop => return Ok(Flow::Stop), _ => {} }
                        i += *step as i128;
                    }
                }
                KS::Break => return Ok(Flow::Break),
                KS::Continue => return Ok(Flow::Continue),
                KS::Stop => return Ok(Flow::Stop),
                _ => return no("a statement that has no counterpart in logic"),
            }
        }
        Ok(Flow::Next)
    }
}

/// The digits of the new cell as functions of digits of old cells; and the largest number it can be
fn follow<'a>(k: &'a Kernel, p: &'a Plan, bits: u8) -> R<(Follow<'a>, Vec<Id>, i128)> {
    let (from, to) = match (p.writes[0], p.writes[1]) { (false, true) => (0, 1), (true, false) => (1, 0), _ => return no("which array is new?") };
    if p.reads[to] { return no("the new array is read"); }
    let mut f = Follow { k, p, d: Dag::new(), from, to, bits, words: Default::default(), fixed: [None; 2], same: Default::default(), s: State::default(), rounds: 0, reach: [0; 2], own: true };
    f.axis(0, k.axes[0].reg, &k.axes[0].lo, &k.axes[0].hi)?;
    let mut body = &k.body[..];
    if let Some(x) = k.axes.get(1) {
        f.axis(1, x.reg, &x.lo, &x.hi)?;
    } else {
        // the loop over the columns is still an inner one: something stands in front of it that is more than a number
        let Some((KS::For { var, lo, hi, step: 1, body: inner }, before)) = k.body.split_last() else { return no("not two loops") };
        if f.block(before)? != Flow::Next { return no("a way out"); }
        f.axis(1, *var, lo, hi)?;
        // no column may see what another one has left in a variable: without a value it cannot be read
        walk(inner, &mut |s| match s {
            KS::Set(r, _) => { f.s.env.remove(r); }
            KS::SetElem(r, ..) => f.s.arr.retain(|k, _| k.0 != *r),
            _ => {}
        }, &mut |_| {});
        if f.s.out.is_some() { return no("a cell outside of the inner loop"); }
        body = inner;
    }
    match f.block(body)? { Flow::Next => {} Flow::Stop if k.axes.len() == 2 => {} Flow::Continue if k.axes.len() == 1 => {} _ => return no("a way out") }
    let Some(out) = f.s.out.take() else { return no("a cell that is not written") };
    if out.lo < 0 { return no("a negative number"); }
    let v = f.d.planes(&out)?;
    let hi = out.hi.min((1i128 << v.len()) - 1);
    Ok((f, v, hi))
}

/// The texts for several rounds, when the rule applies; otherwise why it does not
pub fn find(k: &Kernel, p: &Plan) -> Result<Steps, String> {
    if std::env::var("CYPRA_PTX_STEPS").is_ok_and(|v| v == "off") { return no("switched off"); }
    if k.stage != Stage::Loop || k.opt.races || !k.sums.is_empty() || k.axes.len() > 2 || k.bufs.len() != 2 || p.wide || !p.atomic.is_empty() { return no("another kind of loop"); }
    if !k.bufs.iter().all(|b| b.array && b.size == 1 && b.leaves.len() == 1 && matches!(b.leaves[0].t, KT::Bool | KT::Int(IntK::U8 | IntK::I8))) { return no("not two arrays of bytes"); }
    let yes = k.bufs.iter().any(|b| b.leaves[0].t == KT::Bool);
    // the largest number that a cell can get, first whatever was there before, then from small ones
    let any = if yes { None } else { follow(k, p, 8).ok().map(|r| r.2).filter(|h| *h <= 3) };
    let makes = any.is_some();
    let mut last = String::new();
    for bits in if any.is_some_and(|h| h > 1) { 2..=2u8 } else { 1..=2u8 } {
        match follow(k, p, bits) {
            Ok((f, v, hi)) if hi < 1 << bits => return finish(f, v, bits, makes),
            Ok(_) => last = "the numbers grow".into(),
            Err(e) => last = e,
        }
        if yes { break; }
    }
    Err(last)
}

fn finish(mut f: Follow, mut v: Vec<Id>, bits: u8, makes: bool) -> R<Steps> {
    let (ry, rx) = (f.reach[0], f.reach[1]);
    v.resize(bits as usize, ZERO);
    let first = v.clone();
    let mut outs = f.d.pack(&v);
    outs = f.d.better(&outs);
    outs = f.d.pack(&outs);
    if f.d.cost(&first) < f.d.cost(&outs) { outs = first.clone(); }
    // the same function as before? Every case when there are few cells, otherwise many of them
    let mut seed = 0x9E37_79B9_7F4A_7C15u64;
    let cells: Vec<(i32, i32, u8)> = f.d.reach(&[first.clone(), outs.clone()].concat()).iter().filter_map(|x| if let N::Cell { dy, dx, bit } = f.d.n[*x] { Some((dy, dx, bit)) } else { None }).collect();
    for round in 0..if cells.len() <= 12 { 1u64 << cells.len().saturating_sub(6) } else { 256 } {
        let mut v: HashMap<(i32, i32, u8), u64> = HashMap::new();
        for (i, c) in cells.iter().enumerate() {
            let x = if cells.len() > 12 { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; seed }
                else if i < 6 { [0xAAAA_AAAA_AAAA_AAAA, 0xCCCC_CCCC_CCCC_CCCC, 0xF0F0_F0F0_F0F0_F0F0, 0xFF00_FF00_FF00_FF00, 0xFFFF_0000_FFFF_0000, 0xFFFF_FFFF_0000_0000][i] }
                else if round >> (i - 6) & 1 == 1 { !0 } else { 0 };
            v.insert(*c, x);
        }
        let cell = |dy, dx, bit| v[&(dy, dx, bit)];
        if f.d.run(&first, &cell) != f.d.run(&outs, &cell) { return no("the shorter form is wrong"); }
    }
    let level = Level::new(&mut f.d, &outs, ry);
    let mut texts: Vec<Text> = vec![];
    for (rounds, words, edge, rows) in [(9, 2, 16, 32), (7, 2, 16, 32), (5, 2, 16, 32), (3, 1, 8, 16), (3, 2, 16, 32)] {
        let edge = if rx == 0 { 0 } else { edge };
        let big = texts.len() == 1;
        // room for the edge, and for the registers: 255 are the most, and with more than half of them few threads work at the same time
        if rounds * rx > edge || rounds as usize * level.held * words + 70 > 240 || big && (rounds != 3 || texts[0].rounds == 3) || texts.len() == 2 { continue; }
        let turns = (2 * ry).max(1);
        let rows = (rows + 2 * rounds * ry + turns - 1) / turns * turns - 2 * rounds * ry;
        let ptx = write(&mut f.d, &level, rounds, words, edge, rows, bits, ry);
        texts.push(Text { rounds: rounds as u32, cols: 32 * words as u32 - 2 * edge as u32, rows: rows as u32, threads: if words == 2 { 128 } else { 256 }, edge: ((rounds * ry) as u32).max(LEAST as u32), ptx });
    }
    if texts.is_empty() { return no("too many registers, or cells too far away"); }
    Ok(Steps { from: f.from, to: f.to, top: (1 << bits) - 1, makes, same: f.same.into_iter().collect(), own: f.own, texts })
}

// -------------------------------------------------------------------- the text

/// How the function is calculated while the rows come one after another. What depends on one row only is calculated once, when it is needed first, and
/// kept for the rows below. Its age: 0 for the newest row.
struct Level {
    outs: Vec<Id>,
    /// Things of one row (as for row 0): first and last age at which they are needed
    ages: BTreeMap<Id, (i32, i32)>,
    /// ... and a shorter way to them from others that are there anyway
    short: HashMap<Id, ([Id; 3], u8)>,
    /// Registers for 32 cells that one round keeps from row to row
    held: usize,
}
impl Level {
    fn new(d: &mut Dag, outs: &[Id], ry: i32) -> Level {
        let mut short = HashMap::new();
        let ages = Self::ages(d, outs, ry, &short);
        for (x, (first, _)) in &ages {
            let N::Of(..) = d.n[*x] else { continue };
            if *first == 0 { continue; }
            let there: Vec<Id> = ages.iter().filter(|(y, a)| *y != x && a.0 < *first && a.1 >= *first && !matches!(d.n[**y], N::Cell { dx, .. } if dx != 0)).map(|(y, _)| *y).collect();
            let cells: Vec<Id> = d.reach(&there.iter().copied().chain([*x]).collect::<Vec<_>>()).into_iter().filter(|c| matches!(d.n[*c], N::Cell { .. })).collect();
            if cells.len() > 6 || there.len() > 12 { continue; }
            let want = d.table(*x, &cells);
            let have: Vec<u64> = there.iter().map(|y| d.table(*y, &cells)).collect();
            'all: for i in 0..there.len() { for j in i..there.len() { for l in j..there.len() {
                let (mut t, mut set) = (0u8, 0u8);
                let mut fine = true;
                for q in 0..1u32 << cells.len() {
                    let k = (have[i] >> q & 1) << 2 | (have[j] >> q & 1) << 1 | have[l] >> q & 1;
                    let w = (want >> q & 1) as u8;
                    if set >> k & 1 == 1 && t >> k & 1 != w { fine = false; break; }
                    set |= 1 << k;
                    t |= w << k;
                }
                if fine { short.insert(*x, ([there[i], there[j], there[l]], t)); break 'all; }
            } } }
        }
        let ages = Self::ages(d, outs, ry, &short);
        let held = ages.iter().filter(|(x, _)| !matches!(d.n[**x], N::Cell { dx, .. } if dx != 0)).map(|(_, a)| (a.1 - a.0) as usize).sum();
        Level { outs: outs.to_vec(), ages, short, held }
    }
    fn ages(d: &mut Dag, outs: &[Id], ry: i32, short: &HashMap<Id, ([Id; 3], u8)>) -> BTreeMap<Id, (i32, i32)> {
        let mut need: BTreeMap<Id, (i32, i32)> = BTreeMap::new();
        let note = |need: &mut BTreeMap<Id, (i32, i32)>, x: Id, a: i32| { let e = need.entry(x).or_insert((a, a)); *e = (e.0.min(a), e.1.max(a)); };
        let (mut todo, mut seen) = (outs.to_vec(), BTreeSet::new());
        while let Some(x) = todo.pop() {
            if x <= ONE || !seen.insert(x) { continue; }
            match (d.row[x], d.n[x]) {
                (Some(dy), _) => { let p = d.plain(x); note(&mut need, p, ry - dy); }
                (None, N::Of(v, _)) => todo.extend(v),
                _ => {}
            }
        }
        // what they are made of: things have larger numbers than their parts, so the last one first
        let mut todo: BTreeSet<Id> = need.keys().copied().collect();
        while let Some(x) = todo.pop_last() {
            let a = need[&x];
            let parts: Vec<(Id, i32)> = match d.n[x] {
                // a shift is made again from the cells themselves
                N::Cell { dx, bit, .. } if dx != 0 => { let c = d.cell(0, 0, bit); vec![(c, a.0), (c, a.1)] }
                N::Of(v, _) => short.get(&x).map_or(v, |s| s.0).into_iter().filter(|y| *y > ONE).map(|y| (y, a.0)).collect(),
                _ => vec![],
            };
            for (y, age) in parts {
                let old = need.get(&y).copied();
                note(&mut need, y, age);
                if need.get(&y).copied() != old { todo.insert(y); }
            }
        }
        // cells arrive with their row
        for (x, a) in need.iter_mut() { if matches!(d.n[*x], N::Cell { .. }) { a.0 = 0; } }
        need
    }
}

struct Ptx {
    o: String,
    n: [usize; 4],
}
impl Ptx {
    fn reg(&mut self, k: usize) -> String { self.n[k] += 1; format!("{}{}", ["%r", "%rd", "%p", "$L"][k], self.n[k]) }
    fn line(&mut self, s: std::fmt::Arguments) { writeln!(self.o, "  {s};").unwrap(); }
    fn op(&mut self, op: &str, args: &[&str]) -> String { self.kind(0, op, args) }
    fn wide(&mut self, op: &str, args: &[&str]) -> String { self.kind(1, op, args) }
    fn test(&mut self, op: &str, args: &[&str]) -> String { self.kind(2, op, args) }
    fn kind(&mut self, k: usize, op: &str, args: &[&str]) -> String { let d = self.reg(k); self.line(format_args!("{op} {d}, {}", args.join(", "))); d }
}

/// The registers with what older rows left, for one round: by age, then by thing
type Slots = Vec<HashMap<Id, Vec<String>>>;
struct Round<'a> {
    d: &'a mut Dag,
    l: &'a Level,
    ry: i32,
    words: usize,
    turn: usize,
    slots: &'a Slots,
    /// The digits of the newest row
    now: &'a [Vec<String>],
    known: HashMap<Id, Vec<String>>,
}
impl Round<'_> {
    fn get(&mut self, t: &mut Ptx, x: Id) -> Vec<String> {
        if x <= ONE { return vec![if x == ONE { "-1" } else { "0" }.to_string(); self.words]; }
        if let Some(v) = self.known.get(&x) { return v.clone(); }
        let mut inner = None;
        if let Some(dy) = self.d.row[x] {
            let (p, age) = (self.d.plain(x), self.ry - dy);
            match self.d.n[p] {
                N::Cell { dx, bit, .. } if dx != 0 => {
                    let c = self.d.cell(dy, 0, bit);
                    let b = self.get(t, c);
                    let (n, w) = (dx.abs().to_string(), self.words);
                    let v: Vec<String> = (0..w).map(|k| match (dx > 0, k) {
                        (true, k) if k + 1 < w => t.op("shf.r.wrap.b32", &[&b[k], &b[k + 1], &n]),
                        (true, k) => t.op("shr.u32", &[&b[k], &n]),
                        (false, 0) => t.op("shl.b32", &[&b[0], &n]),
                        (false, k) => t.op("shf.l.wrap.b32", &[&b[k - 1], &b[k], &n]),
                    }).collect();
                    self.known.insert(x, v.clone());
                    return v;
                }
                _ => {}
            }
            if age > self.l.ages[&p].0 {
                let n = self.slots.len();
                return self.slots[(self.turn + 2 * n - age as usize) % n][&p].clone();
            }
            if let N::Cell { bit, .. } = self.d.n[p] { return self.now[bit as usize].clone(); }
            if let Some((v, f)) = self.l.short.get(&p) { inner = Some((v.map(|y| self.d.moved(y, dy, &mut HashMap::new())), *f)); }
        }
        let N::Of(v, f) = self.d.n[x] else { unreachable!("cells are done") };
        let (v, f) = inner.unwrap_or((v, f));
        let i = v.map(|y| self.get(t, y));
        let f = format!("0x{f:02X}");
        let v: Vec<String> = (0..self.words).map(|k| t.op("lop3.b32", &[&i[0][k], &i[1][k], &i[2][k], &f])).collect();
        self.known.insert(x, v.clone());
        v
    }
}

/// `words` registers of 32 columns are the window of a thread, `edge` columns on both sides of it only feed the others. w_[1] and w_[3] are height and width.
/// The caller has made sure: width % 16 == 0, width >= columns written, height >= rows of the edge, cells no larger than they may be.
#[allow(clippy::too_many_arguments)]
fn write(d: &mut Dag, l: &Level, rounds: i32, words: usize, edge: i32, rows: i32, bits: u8, ry: i32) -> String {
    let mut t = Ptx { o: String::new(), n: [0; 4] };
    let (cols, border, turns) = (32 * words as i32 - 2 * edge, rounds * ry, (2 * ry).max(1) as usize);
    let s = |v: i32| v.to_string();
    let (h, w) = (t.reg(0), t.reg(0));
    t.line(format_args!("ld.param.u32 {h}, [w+4]"));
    t.line(format_args!("ld.param.u32 {w}, [w+12]"));
    let base: Vec<String> = (0..2).map(|i| { let b = t.reg(1); t.line(format_args!("ld.param.u64 {b}, [b{i}]")); t.line(format_args!("cvta.to.global.u64 {b}, {b}")); b }).collect();
    let (b, n, i) = (t.op("mov.u32", &["%ctaid.x"]), t.op("mov.u32", &["%ntid.x"]), t.op("mov.u32", &["%tid.x"]));
    let me = t.op("mad.lo.u32", &[&b, &n, &i]);
    let up = t.op("add.u32", &[&w, &s(cols - 1)]);
    let per = t.op("div.u32", &[&up, &s(cols)]);
    let band = t.op("div.u32", &[&me, &per]);
    let y = t.op("mul.lo.u32", &[&band, &s(rows)]);
    let done = t.reg(3);
    let p = t.test("setp.ge.u32", &[&y, &h]);
    t.line(format_args!("@{p} bra {done}"));
    // the last piece of a row ends where the row ends: two threads may then give a cell the same number
    let (a, b) = (t.op("mul.lo.u32", &[&band, &per]), t.op("sub.u32", &[&w, &s(cols)]));
    let col = t.op("sub.u32", &[&me, &a]);
    let x = t.op("mul.lo.u32", &[&col, &s(cols)]);
    let x = t.op("min.u32", &[&x, &b]);
    let x64 = t.wide("cvt.u64.u32", &[&x]);
    let row = t.wide("cvt.u64.u32", &[&w]);
    // left of the first column comes the last one, right of the last one the first
    let (mut left, mut right) = (String::new(), String::new());
    if edge > 0 {
        let (p, a) = (t.test("setp.eq.u32", &[&x, "0"]), t.op("sub.u32", &[&w, &s(edge)]));
        let a = t.op("selp.b32", &[&a, &s(-edge), &p]);
        left = t.wide("cvt.s64.s32", &[&a]);
        let (p, a) = (t.test("setp.eq.u32", &[&x, &b]), t.op("neg.s32", &[&x]));
        let a = t.op("selp.b32", &[&a, &s(cols), &p]);
        right = t.wide("cvt.s64.s32", &[&a]);
    }
    let (p, a) = (t.test("setp.lt.u32", &[&y, &s(border)]), t.op("add.u32", &[&y, &h]));
    let a = t.op("selp.b32", &[&a, &y, &p]);
    let r = t.op("sub.u32", &[&a, &s(border)]);
    let out = t.op("mov.b32", &[&s(-2 * border)]);
    let to = t.wide("mad.wide.u32", &[&y, &w, &base[1]]);
    t.line(format_args!("add.s64 {to}, {to}, {x64}"));
    let slots: Vec<Slots> = (0..rounds).map(|_| (0..turns).map(|_| {
        let kept: Vec<Id> = l.ages.iter().filter(|(x, a)| a.1 > a.0 && !matches!(d.n[**x], N::Cell { dx, .. } if dx != 0)).map(|(x, _)| *x).collect();
        kept.into_iter().map(|x| (x, (0..words).map(|_| t.op("mov.b32", &["0"])).collect())).collect()
    }).collect()).collect();
    let top = t.reg(3);
    writeln!(t.o, "{top}:").unwrap();
    let chunk = if edge % 16 == 0 { 16 } else { 8 };
    for turn in 0..turns {
        // a row of the window: 4 cells in a word
        let a = t.wide("mad.wide.u32", &[&r, &w, &base[0]]);
        let a = t.wide("add.s64", &[&a, &x64]);
        let (al, ar) = if edge > 0 { (t.wide("add.s64", &[&a, &left]), t.wide("add.s64", &[&a, &right])) } else { (a.clone(), a.clone()) };
        let mut v: Vec<String> = vec![];
        for c in 0..32 * words as i32 / chunk {
            let at = c * chunk - edge;
            let (from, off) = if at < 0 { (&al, at + edge) } else if at >= cols { (&ar, at - cols) } else { (&a, at) };
            let q: Vec<String> = (0..chunk / 4).map(|_| t.reg(0)).collect();
            t.line(format_args!("ld.global.v{}.u32 {{{}}}, [{from}+{off}]", chunk / 4, q.join(", ")));
            v.extend(q);
        }
        t.line(format_args!("add.u32 {r}, {r}, 1"));
        let p = t.test("setp.eq.u32", &[&r, &h]);
        t.line(format_args!("@{p} mov.b32 {r}, 0"));
        // 32 cells in a register for each digit
        let mut now: Vec<Vec<String>> = vec![];
        for j in 0..bits {
            now.push((0..words).map(|k| {
                let mut a = "0".to_string();
                for q in (0..8).rev() {
                    let mut x = v[8 * k + q].clone();
                    if bits > 1 {
                        if j > 0 { x = t.op("shr.u32", &[&x, &j.to_string()]); }
                        x = t.op("and.b32", &[&x, "0x01010101"]);
                    }
                    let m = t.op("mul.lo.u32", &[&x, "0x10204080"]);
                    a = t.op("shf.l.wrap.b32", &[&m, &a, "4"]);
                }
                a
            }).collect());
        }
        for s in &slots {
            let mut round = Round { d, l, ry, words, turn, slots: s, now: &now, known: HashMap::new() };
            let mut next: Vec<Vec<String>> = vec![];
            for x in &l.outs {
                let v = round.get(&mut t, *x);
                // a copy, when it is a register that gets its new number below
                let own = round.known.contains_key(x);
                next.push(if own { v } else { v.iter().map(|q| t.op("mov.b32", &[q])).collect() });
            }
            let mut moves = vec![];
            for (x, (first, last)) in &l.ages {
                if last == first || !s[0].contains_key(x) { continue; }
                let y = round.d.moved(*x, ry - first, &mut HashMap::new());
                moves.push((&s[(turn + 2 * turns - *first as usize) % turns][x], round.get(&mut t, y)));
            }
            for (to, from) in moves { for (a, b) in to.iter().zip(from) { t.line(format_args!("mov.b32 {a}, {b}")); } }
            now = next;
        }
        // back to bytes: four cells are a digit of 16 in the register
        let (pa, a) = (t.test("setp.ge.s32", &[&out, "0"]), t.op("add.u32", &[&y, &out]));
        let pb = t.test("setp.lt.u32", &[&a, &h]);
        let p = t.test("and.pred", &[&pa, &pb]);
        let mut cells: Vec<String> = vec![];
        for q in 0..cols / 4 {
            let from = (edge + 4 * q) as usize;
            let mut c = String::new();
            for (j, n) in now.iter().enumerate() {
                let x = t.op("bfe.u32", &[&n[from / 32], &(from % 32).to_string(), "4"]);
                let x = t.op("mul.lo.u32", &[&x, "0x00204081"]);
                let x = t.op("and.b32", &[&x, "0x01010101"]);
                c = if j == 0 { x } else { let x = t.op("shl.b32", &[&x, &j.to_string()]); t.op("or.b32", &[&c, &x]) };
            }
            cells.push(c);
        }
        for (q, c) in cells.chunks(4).enumerate() { t.line(format_args!("@{p} st.global.v4.u32 [{to}+{}], {{{}}}", 16 * q, c.join(", "))); }
        t.line(format_args!("@{pa} add.s64 {to}, {to}, {row}"));
        t.line(format_args!("add.u32 {out}, {out}, 1"));
    }
    let p = t.test("setp.lt.s32", &[&out, &s(rows)]);
    t.line(format_args!("@{p} bra {top}"));
    writeln!(t.o, "{done}:").unwrap();
    format!(
        "// {rounds} rounds in one start: a thread writes {cols} columns x {rows} rows\n.version 6.4\n.target sm_50\n.address_size 64\n.visible .entry main(\n  .param .align 4 .b8 w[16],\n  .param .u64 b0,\n  .param .u64 b1\n)\n{{\n  .reg .pred %p<{}>;\n  .reg .b32 %r<{}>;\n  .reg .b64 %rd<{}>;\n{}  ret;\n}}\n",
        t.n[2] + 1, t.n[0] + 1, t.n[1] + 1, t.o
    )
}
