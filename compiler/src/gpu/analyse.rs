//! What can be known about a loop before it runs: which whole numbers fit into 32 bits, which indices are inside of their list, whether inner loops
//! can be merged with the parallel one, and whether two iterations ever touch the same element.
use super::kir::*;
use super::poly::*;
use crate::ast::{BinOp, CmpOp};
use crate::diag::*;
use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

/// The most rounds that all loops of one iteration may make together. A card that is busy for two seconds is reset by the system, so longer ones
/// have no future anyway; and a counter that goes up by one needs only 32 bits.
pub const ROUNDS: i128 = 1 << 27;
const SMALL: (i128, i128) = (i32::MIN as i128, i32::MAX as i128);
pub type Iv = (i128, i128);

#[derive(Clone, Debug, Default)]
pub struct Plan {
    /// Nothing is assumed about the numbers from outside
    pub wide: bool,
    /// The values that every variable can have
    pub regs: Vec<Option<Iv>>,
    /// Places (by address) and for each index whether it is known to be inside
    pub free: HashMap<usize, Vec<bool>>,
    /// What has to hold for that, and for the sizes of the numbers
    pub conds: Vec<Proof>,
    /// What has to hold so that no two iterations touch the same element
    pub apart: Vec<Proof>,
    /// Lists whose elements are changed by atomic operations
    pub atomic: HashMap<usize, BinOp>,
    pub reads: Vec<bool>,
    pub writes: Vec<bool>,
    /// Every element is written when there are as many iterations as elements
    pub covers: Vec<bool>,
    /// What is known about the numbers in a % b and a // b, by the address of the expression; b is at least 1 then
    pub near: HashMap<usize, Near>,
}
/// Where a number a lies when it is divided by b
#[derive(Clone, Copy, Default, Debug)]
pub struct Near {
    /// a >= 0, a >= -b, a < b, a < 2 * b
    pub zero: bool,
    pub low: bool,
    pub below: bool,
    pub twice: bool,
}

struct Access {
    buf: usize,
    index: Vec<Option<Poly>>,
    facts: Rc<Vec<Fact>>,
    write: bool,
    op: Option<BinOp>,
    sp: Span,
}

pub struct Analysis<'a> {
    k: &'a Kernel,
    wide: bool,
    iv: Vec<Option<Iv>>,
    /// Proven bounds of variables
    cap: HashMap<Reg, Iv>,
    /// Variables with a value that belongs to the current round of all loops around: the value as a sum
    live: HashMap<Reg, Poly>,
    truth: HashMap<Reg, E>,
    about: HashMap<Reg, Vec<Fact>>,
    written: HashSet<usize>,
    accesses: Vec<Access>,
    free: HashMap<usize, Vec<Option<Proof>>>,
    near: HashMap<usize, Near>,
    conds: Vec<Proof>,
    hoist: bool,
    /// Variables that hold another number in every iteration, from fetch_add, and the smallest distance of two of them
    tickets: Vec<(Reg, i128)>,
}

/// The most rounds of a loop, when there are so few that nobody has to count them
pub fn short(lo: Iv, hi: Iv, step: i64) -> Option<i128> {
    let far = if step > 0 { hi.1 - lo.0 } else { lo.1 - hi.0 };
    let n = (far.max(0) + step.unsigned_abs() as i128 - 1) / step.unsigned_abs().max(1) as i128;
    (n <= 4096).then_some(n.max(1))
}

pub fn at(p: &Rc<Place>) -> usize {
    Rc::as_ptr(p) as usize
}

fn join(a: Option<Iv>, b: Option<Iv>) -> Option<Iv> {
    match (a, b) {
        (Some(x), Some(y)) => Some((x.0.min(y.0), x.1.max(y.1))),
        (x, None) | (None, x) => x,
    }
}
pub fn within(a: Iv, b: Iv) -> bool {
    a.0 >= b.0 && a.1 <= b.1
}
fn cut(a: Iv, b: Iv) -> Iv {
    let r = (a.0.max(b.0), a.1.min(b.1));
    if r.0 > r.1 { b } else { r }
}
/// All numbers with as many bits as the largest one
fn mask(v: i128) -> i128 {
    if v <= 0 { 0 } else { (1i128 << (128 - v.leading_zeros())) - 1 }
}

/// The exact result of an operation on two ranges, before it is made to fit into a type
pub fn exact(op: BinOp, a: Iv, b: Iv) -> Option<Iv> {
    let around = |v: &[Option<i128>]| -> Option<Iv> {
        let v: Vec<i128> = v.iter().copied().collect::<Option<_>>()?;
        Some((*v.iter().min()?, *v.iter().max()?))
    };
    Some(match op {
        BinOp::Add | BinOp::WAdd => (a.0 + b.0, a.1 + b.1),
        BinOp::Sub | BinOp::WSub => (a.0 - b.1, a.1 - b.0),
        BinOp::Mul | BinOp::WMul => around(&[a.0.checked_mul(b.0), a.0.checked_mul(b.1), a.1.checked_mul(b.0), a.1.checked_mul(b.1)])?,
        BinOp::FloorDiv => {
            let fd = |x: i128, y: i128| x.div_euclid(y) - (y < 0 && x.rem_euclid(y) != 0) as i128;
            let mut v = vec![];
            for y in [b.0.max(1), b.1.max(1), b.0.min(-1), b.1.min(-1)] {
                if (b.0..=b.1).contains(&y) {
                    v.extend([Some(fd(a.0, y)), Some(fd(a.1, y))]);
                }
            }
            if v.is_empty() { (0, 0) } else { around(&v)? }
        }
        BinOp::Mod => {
            if b.0 > 0 {
                if a.0 >= 0 { (0, a.1.min(b.1 - 1)) } else { (0, b.1 - 1) }
            } else {
                ((b.0 + 1).min(0), (b.1 - 1).max(0))
            }
        }
        BinOp::And => match (a.0 >= 0, b.0 >= 0) {
            (true, true) => (0, a.1.min(b.1)),
            (true, false) => (0, a.1),
            (false, true) => (0, b.1),
            _ => {
                let m = mask(a.0.min(b.0).abs().max(a.1).max(b.1));
                (-m - 1, m)
            }
        },
        BinOp::Or | BinOp::Xor => {
            let m = mask((-(a.0.min(b.0)) - 1).max(a.1).max(b.1));
            if a.0 >= 0 && b.0 >= 0 { (0, m) } else { (-m - 1, m) }
        }
        BinOp::Shl if b.0 >= 0 && b.1 <= 64 => around(&[a.0.checked_shl(b.0 as u32), a.0.checked_shl(b.1 as u32), a.1.checked_shl(b.0 as u32), a.1.checked_shl(b.1 as u32)])?,
        BinOp::Shr => {
            let (l, h) = (b.0.clamp(0, 64) as u32, b.1.clamp(0, 64) as u32);
            around(&[Some(a.0 >> l), Some(a.0 >> h), Some(a.1 >> l), Some(a.1 >> h)])?
        }
        BinOp::Pow if b.0 >= 0 && b.1 <= 62 => {
            let m = a.0.abs().max(a.1.abs());
            let h = m.checked_pow(b.1 as u32).filter(|h| *h < 1 << 100)?;
            if a.0 >= 0 { (0, h.max(1)) } else { (-h.max(1), h.max(1)) }
        }
        BinOp::Min => (a.0.min(b.0), a.1.min(b.1)),
        BinOp::Max => (a.0.max(b.0), a.1.max(b.1)),
        _ => return None,
    })
}

/// The values an expression can have; None when it reads something that has no value yet
pub fn range(e: &KE, iv: &[Option<Iv>], wide: bool) -> Option<Iv> {
    let of = |e: &E| range(e, iv, wide);
    let full = e.t.range();
    let r = match &e.k {
        KX::Int(v) => (*v, *v),
        KX::Bool(b) => (*b as i128, *b as i128),
        KX::Reg(r) | KX::Elem(r, _) => iv.get(*r).copied().flatten()?,
        KX::Word(_) => if wide || e.t != INT { full } else { SMALL },
        KX::Len(_) => (0, i32::MAX as i128),
        KX::Bin(op, a, b) if e.t.is_int() => {
            let (x, y) = (of(a)?, of(b)?);
            match exact(*op, x, y) {
                // what wraps around can be anything; the others are checked
                Some(r) if within(r, full) || !matches!(op, BinOp::WAdd | BinOp::WSub | BinOp::WMul | BinOp::Shl) || (*op == BinOp::Shl && e.t == INT) => cut(r, full),
                _ => full,
            }
        }
        KX::Neg(a) if e.t.is_int() => {
            let x = of(a)?;
            cut((-x.1, -x.0), full)
        }
        KX::Inv(a) => {
            let x = of(a)?;
            if full.0 < 0 { (-1 - x.1, -1 - x.0) } else { full }
        }
        KX::Sel(_, a, b) => join(of(a), of(b))?,
        KX::Num(x) if x.t.is_float() => cut(match e.t {
            KT::Int(k) if k.signed() => SMALL,
            _ => (0, u32::MAX as i128),
        }, full),
        KX::Num(x) => cut(of(x)?, full),
        KX::Fun("min", v) if e.t.is_int() => exact(BinOp::Min, of(&v[0])?, of(&v[1])?)?,
        KX::Fun("max", v) if e.t.is_int() => exact(BinOp::Max, of(&v[0])?, of(&v[1])?)?,
        KX::Fun("bitCount" | "bitLength" | "lowBit" | "highBit", _) => (-1, 64),
        KX::Fun("rangeLen", _) => (0, i32::MAX as i128),
        KX::Fun("vertex" | "instance" | "drawing", _) => (0, i32::MAX as i128),
        KX::Fun("front", _) => (0, 1),
        _ => full,
    };
    Some(cut(r, full))
}

impl<'a> Analysis<'a> {
    pub fn new(k: &'a Kernel, wide: bool) -> Analysis<'a> {
        Analysis {
            k, wide, iv: vec![], cap: HashMap::new(), live: HashMap::new(), truth: HashMap::new(), about: HashMap::new(), written: HashSet::new(), accesses: vec![], free: HashMap::new(), near: HashMap::new(),
            conds: vec![], hoist: false, tickets: vec![],
        }
    }

    // ---------------------------------------------------------------- ranges of whole numbers

    pub fn range(&self, e: &KE) -> Option<Iv> {
        range(e, &self.iv, self.wide)
    }

    /// Finds the ranges of all variables: starts with nothing and adds what is assigned until nothing changes.
    fn ranges(&mut self) {
        let k = self.k;
        self.iv = vec![None; k.regs.len()];
        /// The loops around a statement: bounds and step of a `for`, None for a `while`
        type Around<'e> = Vec<Option<(&'e E, &'e E, i64)>>;
        struct Write<'e> { reg: Reg, e: &'e E, step: Option<(&'e E, bool)>, around: Around<'e> }
        fn collect<'e>(b: &'e [KS], around: &Around<'e>, k: &Kernel, out: &mut Vec<Write<'e>>, loops: &mut Vec<(Reg, &'e E, &'e E, i64)>, old: &mut Vec<Reg>) {
            for s in b {
                match s {
                    KS::Set(r, e) if k.regs[*r].t.is_int() => {
                        // x = x + 1: how often can that happen?
                        let me = |a: &E| matches!(a.k, KX::Reg(q) if q == *r);
                        let step = match &e.k {
                            KX::Bin(BinOp::Add, a, b) if me(a) => Some((b, false)),
                            KX::Bin(BinOp::Add, a, b) if me(b) => Some((a, false)),
                            KX::Bin(BinOp::Sub, a, b) if me(a) => Some((b, true)),
                            _ => None,
                        };
                        out.push(Write { reg: *r, e, step, around: around.clone() });
                    }
                    KS::SetElem(r, _, e) if k.regs[*r].t.is_int() => out.push(Write { reg: *r, e, step: None, around: vec![] }),
                    KS::Fetch(r, ..) | KS::Told(r, ..) => old.push(*r),
                    KS::Tex(v, ..) => old.extend(v.iter().filter(|r| k.regs[**r].t.is_int())),
                    KS::If(_, x, y) => {
                        collect(x, around, k, out, loops, old);
                        collect(y, around, k, out, loops, old);
                    }
                    KS::For { var, lo, hi, step, body } => {
                        loops.push((*var, lo, hi, *step));
                        let inner = around.iter().copied().chain([Some((lo, hi, *step))]).collect();
                        collect(body, &inner, k, out, loops, old);
                    }
                    KS::While(_, body) => collect(body, &around.iter().copied().chain([None]).collect(), k, out, loops, old),
                    _ => {}
                }
            }
        }
        let (mut writes, mut loops, mut old) = (vec![], vec![], vec![]);
        collect(&k.body, &vec![], k, &mut writes, &mut loops, &mut old);
        for (i, r) in k.regs.iter().enumerate() {
            // arrays start with zeros; so do variables that are read before they are assigned
            if r.len > 0 || r.t == KT::Bool || !r.t.is_int() {
                self.iv[i] = Some(if r.t.is_int() { (0, 0) } else { r.t.range() });
            }
        }
        for (i, r) in k.regs.iter().enumerate() {
            if let Some(v) = &r.table {
                let n = |f: fn(i128, i128) -> i128| v.iter().filter_map(|x| if let KX::Int(n) = x { Some(*n) } else { None }).reduce(f);
                self.iv[i] = Some(n(i128::min).zip(n(i128::max)).unwrap_or((0, 1)));
            }
        }
        for r in old {
            self.iv[r] = Some(k.regs[r].t.range());
        }
        for s in &k.sums {
            let full = s.t.range();
            self.iv[s.reg] = Some(match s.op {
                BinOp::Add | BinOp::Or | BinOp::Xor => (0, 0),
                BinOp::Mul => (1, 1),
                BinOp::Min => (full.1, full.1),
                BinOp::Max => (full.0, full.0),
                _ => if full.0 < 0 { (-1, -1) } else { (full.1, full.1) },
            });
        }
        let first = self.iv.clone();
        for round in 0..24 {
            let mut news = first.clone();
            for a in &k.axes {
                if let (Some(l), Some(h)) = (self.range(&a.lo), self.range(&a.hi)) {
                    // the card is only used when there are fewer than 2^31 iterations
                    news[a.reg] = join(news[a.reg], Some((l.0, (h.1 - 1).min(l.1 + 0x7FFF_FFEF).max(l.0))));
                }
            }
            for (r, lo, hi, step) in &loops {
                if let (Some(l), Some(h)) = (self.range(lo), self.range(hi)) {
                    let v = if *step > 0 { (l.0, (h.1 - 1).max(l.0)) } else { ((h.0 + 1).min(l.1), l.1) };
                    news[*r] = join(news[*r], Some(v));
                }
            }
            let mut steps: HashMap<Reg, Iv> = HashMap::new();
            for w in &writes {
                match w.step {
                    Some((x, minus)) => {
                        let Some(mut v) = self.range(x) else { continue };
                        if minus {
                            v = (-v.1, -v.0);
                        }
                        // all counted loops together make at most ROUNDS rounds, the `while` loops as many again
                        let times = w.around.iter().fold(1, |n: i128, l| match l {
                            Some((lo, hi, step)) => match self.range(lo).zip(self.range(hi)).map(|(l, h)| short(l, h, *step)) {
                                Some(None) => 2 * ROUNDS,
                                Some(Some(k)) => (n * k).min(1 << 80),
                                None => n,
                            },
                            None => 2 * ROUNDS,
                        });
                        let s = steps.entry(w.reg).or_insert((0, 0));
                        *s = (s.0 + v.0.min(0) * times, s.1 + v.1.max(0) * times);
                    }
                    None => news[w.reg] = join(news[w.reg], self.range(w.e)),
                }
            }
            for (r, s) in steps {
                if let Some(v) = news[r] {
                    news[r] = Some(cut((v.0 + s.0, v.1 + s.1), k.regs[r].t.range()));
                }
            }
            for (r, n) in news.iter_mut().enumerate() {
                if let (Some(v), Some(c)) = (*n, self.cap.get(&r)) {
                    *n = Some(cut(v, *c));
                }
                // still growing after some rounds: anything is possible
                if round >= 8 && k.regs[r].t.is_int() && *n != self.iv[r] && n.is_some() {
                    let full = k.regs[r].t.range();
                    let old = self.iv[r].unwrap_or((0, 0));
                    let v = n.unwrap();
                    let wide = (if v.0 < old.0 { full.0 } else { v.0 }, if v.1 > old.1 { full.1 } else { v.1 });
                    *n = Some(cut(wide, self.cap.get(&r).copied().unwrap_or(full)));
                }
            }
            let same = news == self.iv;
            self.iv = news;
            if same {
                break;
            }
            if round == 23 {
                for (r, i) in self.iv.iter_mut().enumerate() {
                    *i = Some(self.cap.get(&r).copied().unwrap_or(k.regs[r].t.range()));
                }
            }
        }
    }

    // ---------------------------------------------------------------- numbers as sums

    fn form(&self, e: &KE) -> Option<Poly> {
        if !e.t.is_int() {
            return None;
        }
        Some(match &e.k {
            KX::Int(v) => Poly::num(*v),
            KX::Word(w) => Poly::sym(Sym::Word(*w)),
            KX::Len(b) => Poly::sym(Sym::Len(*b)),
            KX::Reg(r) => self.live.get(r)?.clone(),
            KX::Num(x) if x.t.is_int() => self.form(x)?,
            KX::Neg(x) => self.form(x)?.neg(),
            KX::Sel(_, a, b) => Poly::sym(Sym::Pick(Rc::new(self.form(a)?), Rc::new(self.form(b)?))),
            KX::Fun("min", v) => Poly::sym(Sym::Min(Rc::new(self.form(&v[0])?), Rc::new(self.form(&v[1])?))),
            KX::Fun("max", v) => Poly::sym(Sym::Max(Rc::new(self.form(&v[0])?), Rc::new(self.form(&v[1])?))),
            KX::Bin(op, a, b) => {
                let (x, y) = (self.form(a), self.form(b));
                match op {
                    BinOp::Add => x?.plus(&y?, 1),
                    BinOp::Sub => x?.plus(&y?, -1),
                    BinOp::Mul => x?.times(&y?)?,
                    BinOp::Shl => x?.times(&Poly::num(1i128 << b.as_int().filter(|v| (0..=40).contains(v))?))?,
                    BinOp::FloorDiv => self.quotient(&x?, &y?)?,
                    BinOp::Shr => self.quotient(&x?, &Poly::num(1i128 << b.as_int().filter(|v| (0..=60).contains(v))?))?,
                    BinOp::Mod => self.rest(&x?, &y?)?,
                    BinOp::And => {
                        // x & 15 is x % 16
                        let (x, m) = match (x, a.as_int(), y, b.as_int()) {
                            (Some(x), _, _, Some(m)) => (x, m),
                            (_, Some(m), Some(y), _) => (y, m),
                            _ => return None,
                        };
                        if m <= 0 || (m + 1) & m != 0 {
                            return None;
                        }
                        self.rest(&x, &Poly::num(m + 1))?
                    }
                    _ => return None,
                }
            }
            _ => return None,
        })
    }
    fn quotient(&self, a: &Poly, b: &Poly) -> Option<Poly> {
        if b.varies() || b.as_num().is_some_and(|v| v <= 0) {
            return None;
        }
        if b.as_num() == Some(1) {
            return Some(a.clone());
        }
        if a.varies() {
            return Some(Poly::sym(Sym::Div(Rc::new(a.clone()), Rc::new(b.clone()))));
        }
        Some(Self::whole(a, b))
    }
    /// The quotient of two sums that are the same for all iterations; b is at least 1
    fn whole(a: &Poly, b: &Poly) -> Poly {
        match (a.as_num(), b.as_num()) {
            (Some(x), Some(y)) if y > 0 => Poly::num(x.div_euclid(y)),
            _ => Poly::sym(Sym::Quot(Rc::new(a.clone()), Rc::new(b.clone()))),
        }
    }
    /// a % b = a - b * (a // b)
    fn rest(&self, a: &Poly, b: &Poly) -> Option<Poly> {
        Some(a.plus(&self.quotient(a, b)?.times(b)?, -1))
    }

    /// What holds for a symbol wherever it appears
    fn known(&self, s: &Sym) -> Vec<Fact> {
        match s {
            Sym::Twin(s) => self.known(s).iter().map(|f| f.twin()).collect(),
            Sym::Reg(r) => {
                let mut v = self.about.get(r).cloned().unwrap_or_default();
                if let (Some(iv), true) = (self.iv.get(*r).copied().flatten(), v.len() < 2) {
                    let full = self.k.regs[*r].t.range();
                    let me = Poly::sym(s.clone());
                    if iv.0 > full.0 {
                        v.push(Fact::new(me.add(-iv.0)));
                    }
                    if iv.1 < full.1 {
                        v.push(Fact::new(me.neg().add(iv.1)));
                    }
                }
                v
            }
            Sym::Div(a, b) => {
                let (q, needs) = (Poly::sym(s.clone()), vec![b.add(-1)]);
                let Some(whole) = q.times(b) else { return vec![] };
                // b * q <= a < b * q + b
                let rest = a.plus(&whole, -1);
                let mut out = vec![Fact { p: b.add(-1).plus(&rest, -1), needs: needs.clone() }, Fact { p: rest, needs: needs.clone() }];
                let about = |s: &Sym| self.known(s);
                let p = Prover { about: &about };
                if proven(&p.show(a, &[])) {
                    out.push(Fact { p: q.clone(), needs: needs.clone() });
                }
                // with every variable at its upper end
                for top in self.tops(a, 3) {
                    out.push(Fact { p: Self::whole(&top, b).plus(&q, -1), needs: needs.clone() });
                }
                out
            }
            _ => vec![],
        }
    }
    /// Upper bounds without variables
    fn tops(&self, a: &Poly, depth: u32) -> Vec<Poly> {
        let Some(x) = a.syms().into_iter().filter(|s| s.varies()).max() else { return vec![a.clone()] };
        let (Some((c, rest)), true) = (a.split(&x), depth > 0) else { return vec![] };
        let Some(c) = c.as_num() else { return vec![] };
        let Sym::Reg(r) = &x else { return vec![] };
        let mut out = vec![];
        for f in self.about.get(r).into_iter().flatten() {
            let Some((k, b)) = f.p.split(&x) else { continue };
            let bound = match (k.as_num(), c > 0) {
                (Some(-1), true) => b,
                (Some(1), false) => b.neg(),
                _ => continue,
            };
            out.extend(self.tops(&rest.plus(&bound, c), depth - 1));
        }
        out.truncate(3);
        out
    }

    /// What follows from a condition
    fn learn(&self, c: &KE, on: bool, out: &mut Vec<Fact>) {
        match &c.k {
            KX::Not(x) => self.learn(x, !on, out),
            KX::And(a, b) if on => {
                self.learn(a, true, out);
                self.learn(b, true, out);
            }
            KX::Or(a, b) if !on => {
                self.learn(a, false, out);
                self.learn(b, false, out);
            }
            KX::Reg(r) => {
                if let Some(e) = self.truth.get(r) {
                    self.learn(&e.clone(), on, out);
                }
            }
            KX::Cmp(op, a, b) if a.t.is_int() && b.t.is_int() => {
                let (Some(x), Some(y)) = (self.form(a), self.form(b)) else { return };
                let d = y.plus(&x, -1); // b - a
                match (op, on) {
                    (CmpOp::Lt, true) | (CmpOp::Ge, false) => out.push(Fact::new(d.add(-1))),
                    (CmpOp::Le, true) | (CmpOp::Gt, false) => out.push(Fact::new(d)),
                    (CmpOp::Gt, true) | (CmpOp::Le, false) => out.push(Fact::new(d.neg().add(-1))),
                    (CmpOp::Ge, true) | (CmpOp::Lt, false) => out.push(Fact::new(d.neg())),
                    (CmpOp::Eq, true) | (CmpOp::Ne, false) => {
                        out.push(Fact::new(d.neg()));
                        out.push(Fact::new(d));
                    }
                    _ => {
                        // x != 0 for a number that is not negative: x >= 1
                        for p in [d.clone(), d.neg()] {
                            if proven(&self.show(&p, out)) {
                                out.push(Fact::new(p.add(-1)));
                                break;
                            }
                        }
                    }
                }
            }
            _ => {}
        }
    }
    fn show(&self, p: &Poly, facts: &[Fact]) -> Proof {
        let about = |s: &Sym| self.known(s);
        Prover { about: &about }.show(p, facts)
    }

    // ---------------------------------------------------------------- the walk

    fn block(&mut self, b: &[KS], facts: &mut Vec<Fact>) {
        let mark = facts.len();
        let mut mine: Vec<Reg> = vec![];
        for s in b {
            match s {
                KS::Set(r, e) => {
                    self.expr(e, facts);
                    let i = &self.k.regs[*r];
                    if !i.single {
                        continue;
                    }
                    if i.t.is_int() {
                        let f = self.form(e);
                        if let (Some(f), false, false) = (&f, self.wide, self.hoist) {
                            self.shrink(*r, e, f, facts);
                        }
                        self.live.insert(*r, f.unwrap_or_else(|| Poly::sym(Sym::Reg(*r))));
                        mine.push(*r);
                    } else if i.t == KT::Bool {
                        self.truth.insert(*r, e.clone());
                        mine.push(*r);
                    }
                }
                KS::SetElem(_, i, e) => {
                    self.expr(i, facts);
                    self.expr(e, facts);
                }
                KS::Store(b, p, _, e) => {
                    self.expr(e, facts);
                    self.place(*b, p, true, None, facts);
                }
                KS::Aug(b, p, _, op, e) => {
                    self.expr(e, facts);
                    self.place(*b, p, true, Some(*op), facts);
                }
                KS::Fetch(r, b, p, _, op, e) => {
                    self.expr(e, facts);
                    self.place(*b, p, true, Some(*op), facts);
                    self.live.insert(*r, Poly::sym(Sym::Reg(*r)));
                    mine.push(*r);
                }
                // iterations that meet there wait for each other
                KS::Tell(b, p, e) => {
                    self.expr(e, facts);
                    let n = self.accesses.len();
                    self.place(*b, p, true, None, facts);
                    self.accesses.truncate(n);
                }
                KS::Told(r, b, p) => {
                    let n = self.accesses.len();
                    self.place(*b, p, false, None, facts);
                    self.accesses.truncate(n);
                    self.live.insert(*r, Poly::sym(Sym::Reg(*r)));
                    mine.push(*r);
                }
                KS::If(c, x, y) => {
                    self.expr(c, facts);
                    for (side, on) in [(x, true), (y, false)] {
                        let n = facts.len();
                        let mut more = facts.clone();
                        self.learn(c, on, &mut more);
                        self.block(side, &mut more);
                        facts.truncate(n);
                    }
                    let (a, b) = (ends(x), ends(y));
                    if a != b {
                        self.learn(c, b, facts);
                    }
                }
                KS::For { var, lo, hi, step, body } => {
                    self.expr(lo, facts);
                    self.expr(hi, facts);
                    let me = self.bounds(*var, lo, hi, *step);
                    self.live.insert(*var, me);
                    self.block(body, facts);
                    self.live.remove(var);
                }
                KS::While(c, body) => {
                    self.expr(c, facts);
                    let n = facts.len();
                    let mut more = facts.clone();
                    self.learn(c, true, &mut more);
                    self.block(body, &mut more);
                    facts.truncate(n);
                }
                KS::Tex(_, _, _, v) | KS::Out(_, _, v) => v.iter().for_each(|e| self.expr(e, facts)),
                KS::Break | KS::Continue | KS::Fail(..) | KS::Stop | KS::Do(_) | KS::Fresh(_) => {}
            }
        }
        for r in mine {
            self.live.remove(&r);
            self.truth.remove(&r);
        }
        facts.truncate(mark);
    }
    /// Notes what is known about the variable of a loop, and returns it as a sum. When the loop starts somewhere else in every iteration, as in
    /// `for i in range(b * 256, b * 256 + 256)`, the name stands for the distance from the start: then it shows that no other b comes to the same i.
    fn bounds(&mut self, var: Reg, lo: &E, hi: &E, step: i64) -> Poly {
        let (l, h) = (self.form(lo), self.form(hi));
        let me = Poly::sym(Sym::Reg(var));
        let mut v = vec![];
        let mut value = me.clone();
        if let (Some(l), Some(h), true) = (&l, &h, l.as_ref().is_some_and(|l| l.varies())) {
            let (way, sign) = if step > 0 { (h.plus(l, -1), 1) } else { (l.plus(h, -1), -1) };
            v.extend([Fact::new(me.clone()), Fact::new(way.plus(&me, -1).add(-1))]);
            value = l.plus(&me, sign);
        } else if step > 0 {
            v.extend(l.map(|l| Fact::new(me.plus(&l, -1))));
            v.extend(h.map(|h| Fact::new(h.plus(&me, -1).add(-1))));
        } else {
            v.extend(l.map(|l| Fact::new(l.plus(&me, -1))));
            v.extend(h.map(|h| Fact::new(me.plus(&h, -1).add(-1))));
        }
        self.about.insert(var, v);
        value
    }

    fn expr(&mut self, e: &KE, facts: &mut Vec<Fact>) {
        match &e.k {
            KX::Load(b, p, _) => self.place(*b, p, false, None, facts),
            KX::Sel(c, a, b) => {
                self.expr(c, facts);
                for (x, on) in [(a, true), (b, false)] {
                    self.under(c, on, x, facts);
                }
            }
            KX::And(a, b) => {
                self.expr(a, facts);
                self.under(a, true, b, facts);
            }
            KX::Or(a, b) => {
                self.expr(a, facts);
                self.under(a, false, b, facts);
            }
            _ => {
                let mut kids = vec![];
                e.each(&mut |x| kids.push(x.clone()));
                kids.iter().for_each(|x| self.expr(x, facts));
                if let (KX::Bin(BinOp::Mod | BinOp::FloorDiv, a, b), true) = (&e.k, e.t.is_int()) {
                    self.divide(e, a, b, facts);
                }
            }
        }
    }
    /// (y + h - 1) % h and its relatives need no division: a subtraction does it.
    fn divide(&mut self, e: &KE, a: &E, b: &E, facts: &[Fact]) {
        if !self.hoist || self.wide {
            return;
        }
        let mut n = Near::default();
        if let (Some(x), Some(y)) = (self.form(a), self.form(b)) {
            let least = y.add(-1);
            let positive = self.show(&least, facts);
            if !positive.is_empty() && (self.k.stage == Stage::Loop || proven(&positive)) {
                let mut more = facts.to_vec();
                more.push(Fact::new(least));
                // what remains for the processor may be only that b is at least 1, which it tests in any case
                let mild = |p: &Poly| (1..=2).any(|k| p.plus(&y, -k).as_num().is_some_and(|c| c >= -k));
                let sure = |p: &Poly| self.show(p, &more).iter().any(|v| v.iter().all(mild));
                n = Near { zero: sure(&x), low: sure(&x.plus(&y, 1)), below: sure(&y.plus(&x, -1).add(-1)), twice: sure(&y.plus(&y, 1).plus(&x, -1).add(-1)) };
                if n.zero || n.low && n.below {
                    self.need(positive);
                } else {
                    n = Near::default();
                }
            }
        }
        // the expression may stand in several places
        let old = self.near.entry(e as *const KE as usize).or_insert(n);
        *old = Near { zero: old.zero && n.zero, low: old.low && n.low, below: old.below && n.below, twice: old.twice && n.twice };
    }
    fn under(&mut self, c: &KE, on: bool, x: &KE, facts: &mut Vec<Fact>) {
        let mut loads = false;
        x.deep(&mut |y| loads |= matches!(y.k, KX::Load(..) | KX::Bin(BinOp::Mod | BinOp::FloorDiv, ..)));
        if !loads {
            return;
        }
        let mut more = facts.clone();
        self.learn(c, on, &mut more);
        self.expr(x, &mut more);
    }

    /// Can the variable live in 32 bits? The processor tests the condition.
    fn shrink(&mut self, r: Reg, e: &E, f: &Poly, facts: &[Fact]) {
        let Some(iv) = self.range(e) else { return };
        if self.k.stage != Stage::Loop || within(iv, SMALL) || within(iv, (0, u32::MAX as i128)) || f.0.values().any(|c| c.abs() > 1 << 24) {
            return;
        }
        let low = if iv.0 >= SMALL.0 { vec![vec![]] } else { self.show(&f.add(-SMALL.0), facts) };
        let high = if low.is_empty() { vec![] } else { self.show(&f.neg().add(SMALL.1), facts) };
        if low.is_empty() || high.is_empty() {
            return;
        }
        self.need(low);
        self.need(high);
        self.cap.insert(r, SMALL);
    }
    fn need(&mut self, p: Proof) {
        if !proven(&p) && !self.conds.contains(&p) {
            self.conds.push(p);
        }
    }

    /// Does the program say itself how large this number can become: x % 256, x & 15, min(x, 99), and sums and products of these? Not a byte out of a list: its type
    /// allows 255 even when the program knows that all of them are small, and then the condition would send every start to the careful text.
    fn limited(&self, e: &KE, depth: u32) -> bool {
        match &e.k {
            _ if depth == 0 => false,
            KX::Int(_) => true,
            KX::Num(x) => self.limited(x, depth),
            KX::Bin(BinOp::Mod | BinOp::And, a, b) => a.as_int().is_some() || b.as_int().is_some(),
            KX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Shl | BinOp::Shr | BinOp::FloorDiv, a, b) => self.limited(a, depth - 1) && self.limited(b, depth - 1),
            KX::Fun("min", v) => v.iter().any(|x| self.limited(x, depth - 1)),
            KX::Reg(r) => {
                let (mut sets, mut good) = (0, false);
                walk(&self.k.body, &mut |s| match s {
                    KS::Set(x, v) if x == r => {
                        sets += 1;
                        good = self.limited(v, depth - 1);
                    }
                    KS::Fetch(x, ..) | KS::Told(x, ..) if x == r => sets += 2,
                    _ => {}
                }, &mut |_| {});
                sets == 1 && good
            }
            _ => false,
        }
    }

    fn place(&mut self, b: usize, p: &Rc<Place>, write: bool, op: Option<BinOp>, facts: &mut Vec<Fact>) {
        for x in p.index.iter().chain(&p.dims) {
            self.expr(x, facts);
        }
        if !self.hoist {
            return;
        }
        let forms: Vec<Option<Poly>> = p.index.iter().map(|x| self.form(x)).collect();
        if !self.wide {
            let mut proofs = vec![];
            for (d, f) in forms.iter().enumerate() {
                let size = match p.dims.get(d) {
                    Some(n) => self.form(n),
                    None => Some(Poly::sym(Sym::Len(b))),
                };
                let mut proof = None;
                if let (Some(f), Some(n)) = (f, size.clone()) {
                    let low = self.show(f, facts);
                    if !low.is_empty() {
                        let mut high = self.show(&n.plus(f, -1).add(-1), facts);
                        // No list for the card has 2**31 elements: a condition that needs one never holds, and would send the loop to the careful text every
                        // time. For `value[k]` with a k that was read somewhere it is right to look at the index itself.
                        high.retain(|c| !c.iter().any(|q| q.plus(&n, -1).as_num().is_some_and(|c| c + ((1 << 31) - 1) < 0)));
                        if !high.is_empty() {
                            proof = Some(all(low, high)).filter(|p| !p.is_empty());
                        }
                    }
                }
                // `hist[key % 256]`: the program itself keeps the number small. One look at the length of the list in front of the loop is enough
                if let (None, Some(n), true, Some((lo, hi))) = (&proof, size, self.limited(&p.index[d], 4), self.range(&p.index[d])) {
                    if lo >= 0 && hi < 1 << 20 {
                        proof = Some(self.show(&n.add(-1 - hi), facts)).filter(|p| !p.is_empty());
                    }
                }
                proofs.push(proof);
            }
            match self.free.get_mut(&at(p)) {
                Some(old) => {
                    for (o, n) in old.iter_mut().zip(proofs) {
                        *o = match (o.take(), n) {
                            (Some(a), Some(b)) => Some(all(a, b)).filter(|p| !p.is_empty()),
                            _ => None,
                        };
                    }
                }
                None => {
                    self.free.insert(at(p), proofs);
                }
            }
        }
        if self.written.contains(&b) {
            self.accesses.push(Access { buf: b, index: forms, facts: Rc::new(facts.clone()), write, op, sp: p.sp });
        }
    }

    // ---------------------------------------------------------------- races

    /// Shows that iterations with different numbers never use the same element of a list that is written.
    fn apart(&self, list: &[&Access]) -> Option<Vec<Proof>> {
        let axes: Vec<Sym> = self.k.axes.iter().map(|a| Sym::Reg(a.reg)).collect();
        // an element belongs to one iteration as soon as each of the merged loops is told apart by one of the indices
        let mut found: Vec<(Vec<Sym>, Vec<Proof>)> = vec![];
        for d in 0..list[0].index.len() {
            let Some(forms) = list.iter().map(|a| a.index[d].as_ref()).collect::<Option<Vec<&Poly>>>() else { continue };
            for order in orders(&axes) {
                if let Some(p) = self.by_index(list, &forms, &order, 1) {
                    if p.is_empty() && order.len() == axes.len() {
                        return Some(vec![]);
                    }
                    found.push((order, p));
                }
            }
        }
        // k = fetch_add(count, 0, n): every k is at least n away from all others
        for (r, n) in &self.tickets {
            for d in 0..list[0].index.len() {
                let Some(forms) = list.iter().map(|a| a.index[d].as_ref()).collect::<Option<Vec<&Poly>>>() else { continue };
                if let Some(p) = self.by_index(list, &forms, &[Sym::Reg(*r)], *n) {
                    return Some(p);
                }
            }
        }
        // what is certain first, then what the processor has to test
        found.sort_by_key(|(o, p)| (p.len(), usize::MAX - o.len()));
        let (mut left, mut needs) = (axes, vec![]);
        for (order, p) in found {
            if order.iter().any(|x| left.contains(x)) {
                left.retain(|x| !order.contains(x));
                needs.extend(p);
            }
        }
        left.is_empty().then_some(needs)
    }
    /// index = c1 * a + c2 * b + ... + rest, where every part is smaller than the step of the part before
    /// `gap`: how far two values of the first name are apart at least
    fn by_index(&self, list: &[&Access], forms: &[&Poly], order: &[Sym], gap: i128) -> Option<Vec<Proof>> {
        let mut steps: Vec<Poly> = vec![];
        let mut rests: Vec<Vec<Poly>> = vec![];
        for (n, f) in forms.iter().enumerate() {
            let mut rest = (*f).clone();
            let mut tails = vec![];
            for (j, x) in order.iter().enumerate() {
                let (c, r) = rest.split(x)?;
                if c.varies() || c.0.is_empty() || (n > 0 && steps[j] != c) {
                    return None;
                }
                if n == 0 {
                    steps.push(c);
                }
                tails.push(r.clone());
                rest = r;
            }
            rests.push(tails);
        }
        let mut out = vec![];
        for (j, c) in steps.iter().enumerate() {
            for (a, x) in list.iter().enumerate() {
                for (b, y) in list.iter().enumerate() {
                    if !x.write && !y.write {
                        continue;
                    }
                    // c - 1 - (rest of a - rest of b in another iteration) >= 0
                    let p = Poly::num(-1).plus(c, gap).plus(&rests[a][j], -1).plus(&rests[b][j].twin(), 1);
                    let facts: Vec<Fact> = x.facts.iter().cloned().chain(y.facts.iter().map(|f| f.twin())).collect();
                    let proof = self.show(&p, &facts);
                    if proof.is_empty() {
                        return None;
                    }
                    if !proven(&proof) && !out.contains(&proof) {
                        out.push(proof);
                    }
                }
            }
        }
        Some(out)
    }

    fn races(&mut self) -> Res<(Vec<Proof>, HashMap<usize, BinOp>)> {
        let (mut needs, mut atomic) = (vec![], HashMap::new());
        let mut bufs: Vec<usize> = self.written.iter().copied().collect();
        bufs.sort();
        for b in bufs {
            let mut list: Vec<&Access> = vec![];
            for a in self.accesses.iter().filter(|a| a.buf == b) {
                let known = list.iter().any(|x| x.index == a.index && x.write == a.write && x.op == a.op && x.facts == a.facts);
                if !known {
                    list.push(a);
                }
            }
            // only numbers that one iteration leaves for another one, which waits for them
            let Some(first) = list.first().copied() else { continue };
            let same = first.op.filter(|op| {
                matches!(op, BinOp::Add | BinOp::And | BinOp::Or | BinOp::Xor | BinOp::Min | BinOp::Max | BinOp::Mul) && list.iter().all(|a| a.op == Some(*op))
            });
            if list.len() <= 40 {
                if let Some(p) = self.apart(&list) {
                    // additions that never meet need no atomic operation, but only when that is certain
                    if p.is_empty() || same.is_none() {
                        p.into_iter().for_each(|p| if !needs.contains(&p) { needs.push(p) });
                        continue;
                    }
                }
            }
            if let Some(op) = same {
                atomic.insert(b, op);
                continue;
            }
            if self.k.opt.races {
                continue;
            }
            if std::env::var("CYPRA_GPU_SHOW").is_ok_and(|v| v == "3") {
                // why is there no proof?
                for a in &list {
                    let form = |f: &Option<Poly>| f.as_ref().map_or("?".into(), |f| f.to_string());
                    eprintln!("line {}: {} [{}] where {}", a.sp.line, if a.write { "write" } else { "read" }, a.index.iter().map(form).collect::<Vec<_>>().join(" | "), a.facts.iter().map(|f| format!("{} >= 0", f.p)).collect::<Vec<_>>().join(", "));
                }
                for (r, f) in &self.about {
                    eprintln!("  r{r} ({}): {}", self.k.regs[*r].name, f.iter().map(|f| format!("{} >= 0", f.p)).collect::<Vec<_>>().join(", "));
                }
            }
            let name = &self.k.bufs[b].name;
            // a write that alone is fine together with a read somewhere else, or writes that may meet?
            let writes: Vec<&Access> = list.iter().copied().filter(|a| a.write).collect();
            let alone = self.apart(&writes).is_some();
            let reads = list.iter().find(|a| !a.write);
            let e = match reads.filter(|_| alone) {
                Some(r) => Error::new(r.sp, format!("data race: this reads elements of '{name}' that other iterations of the parallel loop may write"))
                    .hint("read from one list and write to another; or, if the iterations cannot meet, say so with @gpu(races=True)"),
                None => Error::new(writes[0].sp, format!("data race: two iterations of the parallel loop may write the same element of '{name}'"))
                    .hint("the index must be different for every iteration, like out[i] or out[y * width + x] with x < width; 'out[k] += x' is always allowed. If they cannot meet, say so with @gpu(races=True)"),
            };
            return Err(e.note("the parallel loop is here", self.k.sp));
        }
        Ok((needs, atomic))
    }

    // ---------------------------------------------------------------- everything together

    pub fn plan(mut self) -> Res<Plan> {
        let k = self.k;
        let (reads, writes) = (RefCell::new(vec![false; k.bufs.len()]), RefCell::new(vec![false; k.bufs.len()]));
        walk(&k.body, &mut |s| match s {
            KS::Store(b, ..) => writes.borrow_mut()[*b] = true,
            KS::Aug(b, ..) | KS::Fetch(_, b, ..) | KS::Tell(b, ..) | KS::Told(_, b, _) => {
                writes.borrow_mut()[*b] = true;
                reads.borrow_mut()[*b] = true;
            }
            _ => {}
        }, &mut |e| if let KX::Load(b, ..) = &e.k {
            reads.borrow_mut()[*b] = true;
        });
        let (reads, writes) = (reads.into_inner(), writes.into_inner());
        self.written = writes.iter().enumerate().filter(|x| *x.1).map(|x| x.0).collect();
        self.ranges();
        for hoist in [false, true] {
            self.hoist = hoist;
            for a in &k.axes {
                let me = self.bounds(a.reg, &a.lo, &a.hi, 1);
                self.live.insert(a.reg, me);
            }
            self.block(&k.body, &mut vec![]);
            if !hoist && !self.cap.is_empty() {
                self.ranges();
            }
        }
        self.tickets = self.find_tickets();
        let (apart, atomic) = if k.stage == Stage::Loop { self.races()? } else { Default::default() };
        let mut free = HashMap::new();
        for (p, proofs) in std::mem::take(&mut self.free) {
            let mut v = vec![];
            for x in proofs {
                // nobody tests conditions for a drawing shader
                let x = x.filter(|x| k.stage == Stage::Loop || proven(x));
                v.push(x.is_some());
                if let Some(x) = x {
                    self.need(x);
                }
            }
            free.insert(p, v);
        }
        let covers = (0..k.bufs.len()).map(|b| writes[b] && !reads[b] && self.covered(b)).collect();
        self.conds.sort();
        Ok(Plan { wide: self.wide, regs: self.iv, free, conds: self.conds, apart, atomic, reads, writes, covers, near: self.near })
    }
    fn find_tickets(&self) -> Vec<(Reg, i128)> {
        let mut out = vec![];
        walk(&self.k.body, &mut |s| if let KS::Fetch(r, b, _, _, BinOp::Add, x) = s {
            // one counter that only goes up
            let mine: Vec<&Access> = self.accesses.iter().filter(|a| a.buf == *b).collect();
            let one = mine.iter().all(|a| a.op == Some(BinOp::Add) && a.index == mine[0].index && a.index.iter().all(|f| f.as_ref().is_some_and(|f| !f.varies())));
            if let (true, true, Some(v)) = (one, self.k.regs[*r].single, self.range(x)) {
                if v.0 >= 1 {
                    out.push((*r, v.0));
                }
            }
        }, &mut |_| {});
        // several places that add must all add something
        let mut least = true;
        walk(&self.k.body, &mut |s| if let KS::Aug(_, _, _, BinOp::Add, x) | KS::Fetch(_, _, _, _, BinOp::Add, x) = s {
            least &= !x.t.is_int() || self.range(x).is_some_and(|v| v.0 >= 0);
        }, &mut |_| {});
        if least { out } else { vec![] }
    }
    /// Does every iteration write one whole element, whatever it does otherwise?
    fn covered(&self, b: usize) -> bool {
        let mut hit: HashMap<usize, HashSet<usize>> = HashMap::new();
        for s in &self.k.body {
            match s {
                KS::Store(x, p, leaf, _) if *x == b => {
                    hit.entry(at(p)).or_default().insert(*leaf);
                }
                // an iteration that ends early may write nothing
                KS::If(_, x, y) if stops(x) || stops(y) => break,
                KS::For { body, .. } | KS::While(_, body) if stops(body) => break,
                _ => {}
            }
        }
        hit.values().any(|v| v.len() == self.k.bufs[b].leaves.len())
    }
}

fn stops(b: &[KS]) -> bool {
    let mut r = false;
    walk(b, &mut |s| r |= matches!(s, KS::Stop | KS::Fail(..)), &mut |_| {});
    r
}
/// Does control never reach the end of this block?
fn ends(b: &[KS]) -> bool {
    matches!(b.last(), Some(KS::Break | KS::Continue | KS::Stop | KS::Fail(..)))
}
/// All ways to put some of the merged loops into an order, the longest first
fn orders(v: &[Sym]) -> Vec<Vec<Sym>> {
    let mut out: Vec<Vec<Sym>> = vec![vec![]];
    let mut last = out.clone();
    for _ in 0..v.len() {
        let mut next = vec![];
        for o in &last {
            for x in v {
                if !o.contains(x) {
                    next.push(o.iter().cloned().chain([x.clone()]).collect::<Vec<_>>());
                }
            }
        }
        out.extend(next.iter().cloned());
        last = next;
    }
    out.retain(|o| !o.is_empty());
    out.reverse();
    out.sort_by_key(|o| std::cmp::Reverse(o.len()));
    out
}

// -------------------------------------------------------------------- merging loops

/// The kernel with the inner loop as one more dimension of the parallel one, when the loop is made for that
pub fn peel(k: &Kernel) -> Option<Kernel> {
    if k.axes.len() >= 3 || k.stage != Stage::Loop {
        return None;
    }
    let (last, prefix) = k.body.split_last()?;
    let KS::For { var, lo, hi, step: 1, body } = last else { return None };
    // a few rounds are better done by one iteration
    if let (Some(a), Some(b)) = (lo.as_int(), hi.as_int()) {
        if b - a <= 16 {
            return None;
        }
    }
    let sums: HashSet<Reg> = k.sums.iter().map(|s| s.reg).collect();
    let mut defs: HashMap<Reg, E> = HashMap::new();
    for s in prefix {
        let KS::Set(r, e) = s else { return None };
        if sums.contains(r) {
            return None;
        }
        let mut heavy = false;
        e.deep(&mut |x| heavy |= matches!(x.k, KX::Load(..)));
        if heavy {
            return None;
        }
        if k.regs[*r].single {
            defs.insert(*r, e.clone());
        }
    }
    let (lo, hi) = (outside(lo, &defs)?, outside(hi, &defs)?);
    // what one round leaves for the next one
    let mut set: HashSet<Reg> = HashSet::new();
    walk(body, &mut |s| if let KS::Set(r, _) | KS::SetElem(r, ..) | KS::Fetch(r, ..) | KS::Told(r, ..) = s {
        set.insert(*r);
    }, &mut |_| {});
    if prefix.iter().any(|s| matches!(s, KS::Set(r, _) if set.contains(r))) || body.iter().any(leaves) {
        return None;
    }
    let mut early = HashSet::new();
    exposed(body, &mut HashSet::new(), &mut early, &sums);
    if early.iter().any(|r| set.contains(r)) {
        return None;
    }
    let mut out = k.clone();
    out.axes.push(Axis { reg: *var, lo, hi });
    out.body = prefix.iter().cloned().chain(body.iter().map(stop)).collect();
    out.regs[*var].single = true;
    Some(out)
}
/// The expression with only things from outside of the loop in it
fn outside(e: &E, defs: &HashMap<Reg, E>) -> Option<E> {
    let sp = e.sp;
    Some(match &e.k {
        KX::Int(_) | KX::Word(_) | KX::Len(_) => e.clone(),
        KX::Reg(r) => outside(defs.get(r)?, defs)?,
        KX::Bin(op @ (BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::FloorDiv), a, b) => ke(KX::Bin(*op, outside(a, defs)?, outside(b, defs)?), e.t, sp),
        KX::Num(a) if a.t.is_int() && e.t == INT => ke(KX::Num(outside(a, defs)?), e.t, sp),
        KX::Fun(f @ ("min" | "max"), v) if e.t.is_int() => ke(KX::Fun(f, v.iter().map(|x| outside(x, defs)).collect::<Option<_>>()?), e.t, sp),
        _ => return None,
    })
}
/// `break` of the loop itself
fn leaves(s: &KS) -> bool {
    match s {
        KS::Break => true,
        KS::If(_, x, y) => x.iter().chain(y).any(leaves),
        _ => false,
    }
}
/// `continue` of a merged loop ends the iteration
fn stop(s: &KS) -> KS {
    match s {
        KS::Continue => KS::Stop,
        KS::If(c, x, y) => KS::If(c.clone(), x.iter().map(stop).collect(), y.iter().map(stop).collect()),
        s => s.clone(),
    }
}
/// Variables that may be read before the block has assigned them
pub fn exposed(b: &[KS], set: &mut HashSet<Reg>, out: &mut HashSet<Reg>, sums: &HashSet<Reg>) {
    fn look(e: &E, set: &HashSet<Reg>, out: &mut HashSet<Reg>) {
        e.deep(&mut |x| if let KX::Reg(r) | KX::Elem(r, _) = &x.k {
            if !set.contains(r) {
                out.insert(*r);
            }
        });
    }
    for s in b {
        match s {
            KS::Set(r, e) => {
                match &e.k {
                    // total += x
                    KX::Bin(_, a, x) if sums.contains(r) && matches!(a.k, KX::Reg(q) if q == *r) => look(x, set, out),
                    _ => look(e, set, out),
                }
                set.insert(*r);
            }
            KS::SetElem(r, i, e) => {
                look(i, set, out);
                look(e, set, out);
                // the other elements keep their old values
                if !set.contains(r) {
                    out.insert(*r);
                }
            }
            KS::Store(_, p, _, e) | KS::Aug(_, p, _, _, e) | KS::Fetch(_, _, p, _, _, e) => {
                p.index.iter().chain(&p.dims).for_each(|x| look(x, set, out));
                look(e, set, out);
                if let KS::Fetch(r, ..) = s {
                    set.insert(*r);
                }
            }
            KS::Tell(_, p, e) => {
                p.index.iter().chain(&p.dims).for_each(|x| look(x, set, out));
                look(e, set, out);
            }
            KS::Told(r, _, p) => {
                p.index.iter().chain(&p.dims).for_each(|x| look(x, set, out));
                set.insert(*r);
            }
            KS::If(c, x, y) => {
                look(c, set, out);
                let (mut a, mut b) = (set.clone(), set.clone());
                exposed(x, &mut a, out, sums);
                exposed(y, &mut b, out, sums);
                *set = if ends(x) { b } else if ends(y) { a } else { a.intersection(&b).copied().collect() };
            }
            KS::For { var, lo, hi, body, .. } => {
                look(lo, set, out);
                look(hi, set, out);
                let mut inner = set.clone();
                inner.insert(*var);
                exposed(body, &mut inner, out, sums);
            }
            KS::While(c, body) => {
                look(c, set, out);
                exposed(body, &mut set.clone(), out, sums);
            }
            KS::Fresh(v) => set.extend(v),
            KS::Tex(r, _, _, v) => {
                v.iter().for_each(|x| look(x, set, out));
                set.extend(r);
            }
            KS::Out(_, _, v) => v.iter().for_each(|x| look(x, set, out)),
            KS::Break | KS::Continue | KS::Fail(..) | KS::Stop | KS::Do(_) => {}
        }
    }
}
