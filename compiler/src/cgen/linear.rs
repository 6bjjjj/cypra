//! Loops in which every bit of a number becomes a sum without carries (`^`) of bits that were there before: checksums such as CRC, shift registers, random
//! numbers made of shifts.
//!
//! No shape is looked for. The statements of the loop are carried out with unknown bits: a value is a list of 64 sums, and each sum says which bits of the
//! old state and of the new element are in it. `^`, shifts, `&` with a constant, `if` on a single bit, a product with a single bit, inner loops whose number of
//! rounds is known, variables on the way: whatever can be followed is followed. Where a bit is no such sum (`if c & 3`, an addition with carries), the loop
//! is left as it is.
//!
//! When the new state is known to be such a sum, one step with one element is a matrix over two elements, and so are eight steps. The state after eight elements
//! is then found in eight tables, however the steps were written. And when the matrix is a product with x^8 modulo a polynomial, in one or the other order of
//! the bits, the instruction for products without carries does 64 bytes at once (bg_crc in runtime/gen.h); that is asked of the matrix, not of the text.
//!
//! The code goes in front of the loop and leaves at least one element to it: that round sets all variables as they are afterwards.
use super::stmts::deep;
use super::*;
use crate::ast::{BinOp, CmpOp};

/// Which bits are added up: 0..64 of the state, 64..72 of the element, and the constant 1
type Sum = u128;
const ONE: Sum = 1 << 127;
type Bits = [Sum; 64];
const ZERO: Bits = [0; 64];
/// So many operations are followed at most, and fewer than FEW for one element are not worth it: the C compiler does those side by side.
const MOST: u32 = 6000;
const FEW: u32 = 24;

fn number(v: i128) -> Bits { std::array::from_fn(|i| if (v as u64) >> i & 1 == 1 { ONE } else { 0 }) }
fn known(b: &Bits) -> Option<u64> { b.iter().enumerate().try_fold(0u64, |r, (i, s)| match *s { 0 => Some(r), ONE => Some(r | 1 << i), _ => None }) }
/// The sum when only the lowest bit may be set
fn single(b: &Bits) -> Option<Sum> { b[1..].iter().all(|s| *s == 0).then_some(b[0]) }
fn truth(s: Sum) -> Bits { std::array::from_fn(|i| if i == 0 { s } else { 0 }) }
/// `x if q else y`: no product of two unknown bits may be needed
fn either(q: Sum, x: &Bits, y: &Bits) -> Option<Bits> {
    let mut r = *y;
    for i in 0..64 { match x[i] ^ y[i] { 0 => {} ONE => r[i] ^= q, _ => return None } }
    Some(r)
}

/// Does working out this expression set a variable?
fn assigns(e: &TE) -> bool { let mut hit = false; stmts::each_expr(e, &mut |x| hit |= matches!(x.k, TX::Walrus(..) | TX::WalrusGlobal(..) | TX::Block(..))); hit }

/// The statements of a loop, carried out with unknown bits
struct Walk<'a, 'b> {
    g: &'a Gen<'b>,
    env: HashMap<LocalId, Bits>,
    /// What the loop assigns to
    set: &'a HashSet<LocalId>,
    state: Option<LocalId>,
    width: u32,
    /// `data[i]` in a loop over i
    counter: Option<LocalId>,
    list: Option<&'a TE>,
    work: u32,
}
impl<'a> Walk<'a, '_> {
    /// Bits and sign of a type of whole numbers
    fn kind(&self, t: Ty) -> Option<(u32, bool)> {
        match self.g.c.t.k(t) { TyK::Int(k) => Some((k.bits(), k.signed())), TyK::Bool => Some((1, false)), _ => None }
    }
    /// Does every value that this can be belong to the type?
    fn fits(&self, v: Bits, (w, signed): (u32, bool)) -> Option<Bits> {
        let w = w as usize;
        (if signed { v[w - 1..].iter().all(|s| *s == v[w - 1]) } else { v[w.min(64)..].iter().all(|s| *s == 0) }).then_some(v)
    }
    fn local(&mut self, l: LocalId) -> Option<Bits> { if let Some(v) = self.env.get(&l) { Some(*v) } else { self.before(l) } }
    /// The value of a variable when the round begins
    fn before(&mut self, l: LocalId) -> Option<Bits> {
        // read before the loop has set it: this is what one round hands on to the next one, and there may be only one such number
        let v = &self.g.f.locals[l as usize];
        if !self.set.contains(&l) || self.state.is_some_and(|s| s != l) || v.store != Store::Plain || v.flag || self.g.f.esc.contains(&l) { return None; }
        let (w, signed) = self.kind(v.ty)?;
        if w == 1 || signed && w != 64 || self.width > w || !signed && self.width != w { return None; }
        self.state = Some(l);
        Some(std::array::from_fn(|i| if (i as u32) < self.width { 1 << i } else { 0 }))
    }
    fn shift(&self, a: &Bits, n: usize, left: bool, (w, signed): (u32, bool)) -> Option<Bits> {
        if n > 63 { return None; }
        if !left { return Some(std::array::from_fn(|i| if i + n < 64 { a[i + n] } else if signed { a[63] } else { 0 })); }
        // a number with a sign must not become too large; the others lose what leaves them at the upper end
        if signed && a[63 - n..].iter().any(|s| *s != 0) { return None; }
        Some(std::array::from_fn(|i| if i >= n && (signed || i < w as usize) { a[i - n] } else { 0 }))
    }
    fn binary(&self, op: BinOp, a: &Bits, b: &Bits, k: (u32, bool)) -> Option<Bits> {
        let (x, y) = (known(a), known(b));
        let value = |v: u64| if k.1 { v as i64 as i128 } else { v as i128 };
        let apart = || a[63] == 0 && b[63] == 0 && a.iter().zip(b).all(|(x, y)| *x == 0 || *y == 0);
        let power = |v: Option<u64>| v.filter(|v| v.is_power_of_two() && (!k.1 || *v < 1 << 63)).map(|v| v.trailing_zeros() as usize);
        let r = match op {
            BinOp::Xor => std::array::from_fn(|i| a[i] ^ b[i]),
            BinOp::And | BinOp::Or => {
                // the number that decides alone, and the one that leaves the other side as it is
                let (all, none) = if op == BinOp::And { (0, ONE) } else { (ONE, 0) };
                let mut r = ZERO;
                for i in 0..64 {
                    r[i] = match (a[i], b[i]) { (x, y) if x == all || y == all => all, (x, y) if x == none || x == y => y, (x, y) if y == none => x, _ => return None };
                }
                r
            }
            BinOp::Shl | BinOp::Shr => self.shift(a, usize::try_from(y?).ok()?, op == BinOp::Shl, k)?,
            BinOp::Add | BinOp::WAdd if apart() => std::array::from_fn(|i| a[i] ^ b[i]),
            BinOp::Mul | BinOp::WMul if power(x).is_some() || power(y).is_some() => {
                let (a, n) = if let Some(n) = power(y) { (a, n) } else { (b, power(x)?) };
                // `c * 2` raises where `c << 1` drops the uppermost bit
                if op == BinOp::Mul && !k.1 && a[(k.0 as usize).saturating_sub(n)..].iter().any(|s| *s != 0) { return None; }
                self.shift(a, n, true, k)?
            }
            // a single bit times a constant
            BinOp::Mul | BinOp::WMul if x.is_none() || y.is_none() => {
                let (q, c) = if let Some(c) = y { (single(a)?, c) } else { (single(b)?, x?) };
                std::array::from_fn(|i| if c >> i & 1 == 1 { q } else { 0 })
            }
            BinOp::Sub if x == Some(1) && single(b).is_some() => truth(single(b)? ^ ONE),
            BinOp::Sub if x == Some(0) && k.1 => [single(b)?; 64],
            BinOp::FloorDiv => self.shift(a, power(y)?, false, k)?,
            BinOp::Mod => self.binary(BinOp::And, a, &number((1i128 << power(y)?) - 1), k)?,
            BinOp::Add | BinOp::Sub | BinOp::Mul => {
                let (x, y) = (value(x?), value(y?));
                let v = match op { BinOp::Add => x + y, BinOp::Sub => x - y, _ => x * y };
                let (lo, hi) = if k.1 { (-(1i128 << (k.0 - 1)), (1i128 << (k.0 - 1)) - 1) } else { (0, (1i128 << k.0) - 1) };
                if v < lo || v > hi { return None; }
                number(v)
            }
            _ => return None,
        };
        self.fits(r, k)
    }
    fn compare(&self, op: CmpOp, a: &Bits, b: &Bits, signed: bool) -> Option<Sum> {
        let value = |v: u64| if signed { v as i64 as i128 } else { v as i128 };
        let yes = |b: bool| if b { ONE } else { 0 };
        if let (Some(x), Some(y)) = (known(a), known(b)) {
            let (x, y) = (value(x), value(y));
            return Some(yes(match op { CmpOp::Eq => x == y, CmpOp::Ne => x != y, CmpOp::Lt => x < y, CmpOp::Le => x <= y, CmpOp::Gt => x > y, CmpOp::Ge => x >= y, _ => return None }));
        }
        match op {
            CmpOp::Eq | CmpOp::Ne => {
                // they are the same when no bit differs: that is one sum only when all bits that can differ do so together
                let mut one = 0;
                for i in 0..64 { match a[i] ^ b[i] { 0 => {} x if one == 0 || x == one || x == ONE => one = x, _ if one == ONE => {} _ => return None } if one == ONE { break; } }
                Some(if op == CmpOp::Ne { one } else { one ^ ONE })
            }
            _ => {
                // against a power of two that only the uppermost bit reaches, or below zero
                if known(a).is_some() { return self.compare(match op { CmpOp::Lt => CmpOp::Gt, CmpOp::Le => CmpOp::Ge, CmpOp::Gt => CmpOp::Lt, CmpOp::Ge => CmpOp::Le, _ => return None }, b, a, signed); }
                let y = value(known(b)?);
                let (least, not) = match op { CmpOp::Ge => (y, false), CmpOp::Gt => (y + 1, false), CmpOp::Lt => (y, true), CmpOp::Le => (y + 1, true), _ => return None };
                let reached = if least == 0 && signed { a[63] ^ ONE } else if least > i64::MAX as i128 && signed { 0 } else {
                    let k = (0..64).find(|k| 1i128 << k == least)?;
                    if a[k + 1..].iter().any(|s| *s != 0) { return None; }
                    a[k]
                };
                Some(if not { reached ^ ONE } else { reached })
            }
        }
    }
    /// Both sides of a condition, each with the variables as they were before it
    fn sides<T>(&mut self, q: Sum, x: impl FnOnce(&mut Self) -> Option<T>, y: impl FnOnce(&mut Self) -> Option<T>) -> Option<(T, T)> {
        let before = self.env.clone();
        let a = x(self)?;
        let first = std::mem::replace(&mut self.env, before);
        let b = y(self)?;
        let second = std::mem::take(&mut self.env);
        // a variable that only one side has set keeps on the other one what it had
        let mut names: Vec<LocalId> = first.keys().chain(second.keys()).copied().collect();
        names.sort();
        names.dedup();
        for l in names {
            let x = match first.get(&l) { Some(x) => *x, None => self.before(l)? };
            let y = match second.get(&l) { Some(y) => *y, None => self.before(l)? };
            self.env.insert(l, either(q, &x, &y)?);
        }
        Some((a, b))
    }
    fn eval(&mut self, e: &'a TE) -> Option<Bits> {
        self.work += 1;
        if self.work > MOST { return None; }
        // Of a variable only: working out anything else may call a function, raise or set a variable, also when its value is known (`table[b] & 0`).
        if let (TX::Local(_) | TX::Global { checked: false, .. }, Some((lo, hi)), true) = (&e.k, self.g.span_of(e), self.kind(e.ty).is_some()) { if lo == hi { return Some(number(lo)); } }
        match &e.k {
            TX::Int(v) => Some(number(*v)),
            TX::Bool(b) => Some(number(*b as i128)),
            TX::Local(l) => self.local(*l),
            TX::Num(x) => {
                let (from, to) = (self.kind(x.ty)?, self.kind(e.ty)?);
                let v = self.eval(x)?;
                // the same number on both sides, or it would raise
                if from.1 != to.1 && v[63] != 0 { return None; }
                self.fits(v, to)
            }
            TX::Index(b, i) => {
                // the element of this round, of a list that the loop does not change: nothing in here stores anything but numbers
                let (TX::Local(i), true) = (&i.k, self.g.is_sure(e)) else { return None };
                if Some(*i) != self.counter || self.env.contains_key(i) || !matches!(self.g.c.t.k(b.ty), TyK::List(_)) || self.kind(e.ty) != Some((8, false)) || self.g.eff(b) != 0 { return None; }
                let mut own = false;
                stmts::each_expr(b, &mut |x| own |= matches!(x.k, TX::Local(l) if self.set.contains(&l)) || !matches!(x.k, TX::Local(_) | TX::Global { .. } | TX::Field(..)));
                if own || self.list.is_some_and(|l| !self.g.same_names(l, b)) { return None; }
                self.list = Some(b);
                Some(std::array::from_fn(|i| if i < 8 { 1 << (64 + i) } else { 0 }))
            }
            TX::Bin(op, a, b) => {
                let k = self.kind(e.ty)?;
                let (a, b) = (self.eval(a)?, self.eval(b)?);
                self.binary(*op, &a, &b, k)
            }
            TX::Neg(a) => {
                let k = self.kind(e.ty)?;
                let a = self.eval(a)?;
                self.binary(BinOp::Sub, &ZERO, &a, k)
            }
            TX::Inv(a) => {
                let (w, signed) = self.kind(e.ty)?;
                let a = self.eval(a)?;
                Some(std::array::from_fn(|i| if signed || i < w as usize { a[i] ^ ONE } else { 0 }))
            }
            TX::Cmp(op, a, b) => {
                let ((_, s), (_, t)) = (self.kind(a.ty)?, self.kind(b.ty)?);
                let (a, b) = (self.eval(a)?, self.eval(b)?);
                if s != t && (a[63] != 0 || b[63] != 0) { return None; }
                Some(truth(self.compare(*op, &a, &b, s)?))
            }
            TX::Truthy(a) => {
                let (_, s) = self.kind(a.ty)?;
                let a = self.eval(a)?;
                Some(truth(self.compare(CmpOp::Ne, &a, &ZERO, s)?))
            }
            TX::Not(a) => { let a = self.eval(a)?; Some(truth(single(&a)? ^ ONE)) }
            TX::And(a, b) | TX::Or(a, b) if self.kind(e.ty) == Some((1, false)) => {
                let (and, q) = (matches!(e.k, TX::And(..)), self.eval(a)?);
                match (single(&q)?, and) {
                    (0, true) | (ONE, false) => Some(q),
                    (0, false) | (ONE, true) => self.eval(b),
                    // (what sets a variable there sets it in some rounds only)
                    (q, _) => { if assigns(b) { return None; } let b = self.eval(b)?; self.binary(if and { BinOp::And } else { BinOp::Or }, &truth(q), &b, (1, false)) }
                }
            }
            TX::Cond(q, a, b) => {
                let q = self.eval(q)?;
                match single(&q)? {
                    0 => self.eval(b),
                    ONE => self.eval(a),
                    q => { let (x, y) = self.sides(q, |w| w.eval(a), |w| w.eval(b))?; either(q, &x, &y) }
                }
            }
            TX::Walrus(l, a) => { let v = self.eval(a)?; self.store(*l, v)?; Some(v) }
            TX::Block(b, r) => { self.run(b)?; self.eval(r) }
            TX::Op("local.checked", v) => self.eval(&v[0]),
            _ => None,
        }
    }
    fn store(&mut self, l: LocalId, v: Bits) -> Option<()> {
        if l == u32::MAX { return Some(()); }
        let x = &self.g.f.locals[l as usize];
        if x.store != Store::Plain || x.flag || self.g.f.esc.contains(&l) || Some(l) == self.counter { return None; }
        self.env.insert(l, v);
        Some(())
    }
    fn run(&mut self, b: &'a [TS]) -> Option<()> { b.iter().try_for_each(|s| self.step(s)) }
    fn step(&mut self, s: &'a TS) -> Option<()> {
        self.work += 1;
        match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, e) => { let v = self.eval(e)?; self.store(*l, v) }
            SX::Aug(p @ TE { k: TX::Local(l), .. }, op, e) => {
                let k = self.kind(p.ty)?;
                let (a, b) = (self.local(*l)?, self.eval(e)?);
                let v = self.binary(*op, &a, &b, k)?;
                self.store(*l, v)
            }
            SX::If(q, x, y) => {
                let q = self.eval(q)?;
                match single(&q)? {
                    0 => self.run(y),
                    ONE => self.run(x),
                    q => self.sides(q, |w| w.run(x), |w| w.run(y)).map(|_| ()),
                }
            }
            SX::While(q, b, e) if e.is_empty() => loop {
                let q = self.eval(q)?;
                match single(&q)? { 0 => return Some(()), ONE => self.run(b)?, _ => return None }
            },
            SX::For(srcs, b, e) if e.is_empty() => self.rounds(srcs, b),
            SX::Block(b) => self.run(b),
            _ => None,
        }
    }
    /// An inner loop whose number of rounds is known
    fn rounds(&mut self, srcs: &'a [LoopSrc], b: &'a [TS]) -> Option<()> {
                let [LoopSrc { kind: kind @ (Src::Range | Src::RevRange), e, vars }] = &srcs[..] else { return None };
                let mut limit = |k: usize| { let v = self.eval(&e[k])?; known(&v).map(|v| v as i64) };
                let (lo, hi, by) = (limit(0)?, limit(1)?, limit(2)?);
                if by == 0 || lo.unsigned_abs().max(hi.unsigned_abs()).max(by.unsigned_abs()) > 1 << 32 { return None; }
                let mut all: Vec<i64> = std::iter::successors(Some(lo), |i| Some(i + by)).take_while(|i| if by > 0 { *i < hi } else { *i > hi }).take(MOST as usize + 1).collect();
                if *kind == Src::RevRange { all.reverse(); }
                for i in all { self.store(*vars.first()?, number(i as i128))?; self.run(b)?; self.work += 1; if self.work > MOST { return None; } }
                Some(())
    }
}

/// One step as a matrix: what each bit of the state and of the element gives, and what is added always
#[derive(Clone)]
struct Matrix { width: u32, state: [u64; 64], element: [u64; 8], always: u64 }
impl Matrix {
    fn of(width: u32, b: &Bits) -> Option<Matrix> {
        if b[width as usize..].iter().any(|s| *s != 0) { return None; }
        let column = |j: u32| (0..64).fold(0u64, |r, i| r | ((b[i] >> j & 1) as u64) << i);
        Some(Matrix { width, state: std::array::from_fn(|j| column(j as u32)), element: std::array::from_fn(|j| column(64 + j as u32)), always: column(127) })
    }
    fn go(&self, s: u64) -> u64 { (0..64).filter(|j| s >> j & 1 == 1).fold(0, |r, j| r ^ self.state[j]) }
    /// The same in the other order of the bits, of the state and of the element
    fn turned(&self) -> Matrix {
        let w = self.width;
        let turn = |x: u64| x.reverse_bits() >> (64 - w);
        Matrix { width: w, state: std::array::from_fn(|j| if (j as u32) < w { turn(self.state[w as usize - 1 - j]) } else { 0 }), element: std::array::from_fn(|j| turn(self.element[7 - j])), always: turn(self.always) }
    }
    /// P, when a step with a byte is `eight times c >> 1 ^ (P if c & 1 else 0)` behind `c ^= byte`
    fn polynomial(&self) -> Option<u32> {
        if self.width > 32 || self.width < 8 || self.always != 0 { return None; }
        let p = u32::try_from(self.state[7]).ok()?;
        ((0..self.width as usize).all(|j| self.state[j] == rounds(1 << j, p, 8) as u64) && self.element[..] == self.state[..8]).then_some(p)
    }
    fn table(&self, column: impl Fn(usize) -> u64) -> Vec<u64> { (0..256usize).map(|v| (0..8).filter(|b| v >> b & 1 == 1).fold(0, |r, b| r ^ column(b))).collect() }
}
fn rounds(c: u32, p: u32, n: u32) -> u32 { (0..n).fold(c, |c, _| c >> 1 ^ if c & 1 == 1 { p } else { 0 }) }

/// What stands in front of a loop over the bytes of a list
pub struct Front {
    state: LocalId,
    step: Matrix,
    /// `data[i]` for the elements, or nothing: the loop gives them itself
    list: Option<*const TE>,
    /// n += 1 beside it
    counts: Vec<(LocalId, i128)>,
}

impl Gen<'_> {
    /// Do these two expressions, made of names and fields only, name the same place?
    fn same_names(&self, a: &TE, b: &TE) -> bool {
        match (&a.k, &b.k) {
            (TX::Local(x), TX::Local(y)) => x == y,
            (TX::Global { id: x, .. }, TX::Global { id: y, .. }) => x == y,
            (TX::Field(x, i, _), TX::Field(y, j, _)) => i == j && self.same_names(x, y),
            _ => false,
        }
    }
    /// Are bits shifted and added up in here at all?
    fn mixes(b: &[TS]) -> bool {
        let (shifts, adds) = (std::cell::Cell::new(false), std::cell::Cell::new(false));
        let note = |op: &BinOp| match op { BinOp::Shl | BinOp::Shr | BinOp::FloorDiv | BinOp::Mul => shifts.set(true), BinOp::Xor => adds.set(true), _ => {} };
        deep(b, &mut |e| if let TX::Bin(op, ..) = &e.k { note(op) }, &mut |s| if let SX::Aug(_, op, _) = &s.k { note(op) });
        shifts.get() && adds.get()
    }
    /// Carries out these statements, once or as the rounds of an inner loop; the state that they hand on, and one step
    fn follow(&self, inner: Option<&[LoopSrc]>, b: &[TS], counter: Option<LocalId>, element: Option<LocalId>, skip: &[usize]) -> Option<(LocalId, Matrix, Option<*const TE>, u32)> {
        let mut set = HashSet::new();
        ranges::assigned(b, &mut |l| { set.insert(l); });
        if element.is_some_and(|l| set.contains(&l)) || counter.is_some_and(|l| set.contains(&l)) { return None; }
        // How many bits the state has is seen in its type. A number with a sign has as many as it needs: when bits come out that did not go in, there are more of
        // them. Whether its first value has no more is tested when the program runs.
        let mut tries = vec![32, 16, 63, 64, 32, 16, 8];
        while let Some(width) = tries.pop() {
            let mut w = Walk { g: self, env: HashMap::new(), set: &set, state: None, width, counter, list: None, work: 0 };
            if let Some(l) = element { w.env.insert(l, std::array::from_fn(|i| if i < 8 { 1 << (64 + i) } else { 0 })); }
            let done = match inner { Some(srcs) => w.rounds(srcs, b), None => b.iter().enumerate().filter(|(i, _)| !skip.contains(i)).try_for_each(|(_, s)| w.step(s)) };
            let (Some(()), Some(l)) = (done, w.state) else { continue };
            let Some(v) = w.env.get(&l) else { continue };
            if let Some(m) = Matrix::of(width, v) { return Some((l, m, w.list.map(|x| x as *const TE), w.work)); }
            let needs = 64 - v.iter().rev().take_while(|s| **s == 0).count() as u32;
            if needs < 64 && matches!(self.c.t.k(self.f.locals[l as usize].ty), TyK::Int(k) if k.signed()) { tries.push(needs); }
        }
        None
    }
    /// A loop over bytes whose rounds hand on a number with bits that are sums of its old ones and those of the byte
    pub(super) fn linear_front(&mut self, srcs: &[LoopSrc], b: &[TS]) -> Option<Front> {
        if self.opt.trace || self.f.gen || self.f.card || self.f.lane || self.f.loose.is_some() || super::switches::off("crc") || !Self::mixes(b) { return None; }
        let [s] = srcs else { return None };
        let [v] = s.vars[..] else { return None };
        let plain = |g: &Self, l: LocalId| l != u32::MAX && g.f.locals[l as usize].store == Store::Plain && !g.f.esc.contains(&l);
        if !plain(self, v) { return None; }
        let (counter, element) = match s.kind {
            Src::List if matches!(self.c.t.k(s.e[0].ty), TyK::List(t) if matches!(self.c.t.k(*t), TyK::Int(k) if k.range() == (0, 255))) => (None, Some(v)),
            Src::Range if super::exprs::const_val(&s.e[2]) == Some(1) => (Some(v), None),
            _ => return None,
        };
        // n += 1 beside it, or n = n + 1: nothing else reads or sets n, and it cannot become too large
        let mentions = |l: LocalId| { let n = std::cell::Cell::new(0); deep(b, &mut |e| if matches!(e.k, TX::Local(x) | TX::Walrus(x, _) if x == l) { n.set(n.get() + 1) }, &mut |_| {}); n.get() };
        let (mut counts, mut skip) = (vec![], vec![]);
        for (i, x) in b.iter().enumerate() {
            let (p, by, times) = match &x.k {
                SX::Aug(p, BinOp::Add, n) => (p, n, 1),
                SX::Set(p, TE { k: TX::Bin(BinOp::Add, a, n), .. }) if self.same_names(p, a) => (p, &**n, 2),
                _ => continue,
            };
            let (TX::Local(l), Some(by), TyK::Int(k)) = (&p.k, super::exprs::const_val(by), self.k(p.ty)) else { continue };
            if !k.signed() || !plain(self, *l) || mentions(*l) != times { continue; }
            // no round needs a test for a number that is too large
            let mut text = String::new();
            self.stmt(&mut text, x);
            if self.lane_text(&text) { counts.push((*l, by)); skip.push(i); }
        }
        let (state, step, list, work) = self.follow(None, b, counter, element, &skip)?;
        let same = (0..step.width as usize).all(|j| step.state[j] == 1 << j);
        (work >= FEW && !same && (element.is_some() || list.is_some())).then_some(Front { state, step, list, counts })
    }
    /// Writes it: all elements but the last one of the loop, whose counter runs from `conds` and whose element is taken in `pre`
    pub(super) fn linear_write(&mut self, o: &mut String, f: Front, conds: &[String], pre: &str) {
        let [cond] = conds else { return };
        let Some((i, n)) = cond.split_once(" < ") else { return };
        let data = match f.list {
            // SAFETY: a part of the loop that is being written
            Some(l) => format!("{}->data", self.ex(unsafe { &*l })),
            None => match pre.lines().next().and_then(|l| l.split_once(" = ")).and_then(|l| l.1.strip_suffix(&format!("[{i}];"))) {
                Some(d) if !d.contains([';', '?']) => d.to_string(),
                _ => return,
            },
        };
        let (w, id) = (f.step.width, self.id());
        let (c, ct) = (self.var(f.state), self.cty(self.f.locals[f.state as usize].ty));
        // a number with a sign may be larger than the bits that were followed, or below zero
        let test = if w < 64 && matches!(self.k(self.f.locals[f.state as usize].ty), TyK::Int(k) if k.signed()) { format!(" && (u64){c} >> {w} == 0") } else { String::new() };
        let (mut code, m) = (String::new(), format!("m{id}"));
        let turned = f.step.turned();
        let found = f.step.polynomial().map(|p| (p, false)).or_else(|| turned.polynomial().map(|p| (p, true)));
        if let Some((p, back)) = found {
            // x^m modulo x^32 + P: the bits of a number stand in the opposite order, the one for x^31 is the lowest
            let power = |m: u32| u64::from(rounds(1 << 31, p, m)) << 1;
            let k = self.constant_data("u64 const", &[544, 480, 160, 96].map(|m| format!("{}ull", power(m))).join(", "));
            let t = self.constant_data("u32 const", &(0..256).map(|i| rounds(i, p, 8).to_string()).collect::<Vec<_>>().join(", "));
            let all = format!("(const u8*)({data} + {i}), {m}, {t}, {k}");
            writeln!(code, "{c} = ({ct}){};", if back { format!("bg_turn(bg_crc(bg_turn((u32){c}, {w}), {all}, true), {w})") } else { format!("bg_crc((u32){c}, {all}, false)") }).unwrap();
        } else {
            // eight elements at once: a table for each of them, and one for each byte of the state that is not the same as one of these
            let bytes = w.div_ceil(8) as usize;
            let far = |x: u64, n: usize| (0..n).fold(x, |x, _| f.step.go(x));
            let mut elements: Vec<(Vec<u64>, Option<usize>)> = (0..8).map(|k| (f.step.table(|b| far(f.step.element[b], 7 - k)), None)).collect();
            let mut own = vec![];
            for j in 0..bytes {
                let t = f.step.table(|b| if 8 * j + b < 64 { far(1u64.checked_shl((8 * j + b) as u32).filter(|x| w == 64 || *x < 1 << w).unwrap_or(0), 8) } else { 0 });
                match elements.iter_mut().find(|e| e.1.is_none() && e.0 == t) { Some(e) => e.1 = Some(j), None => own.push((t, j)) }
            }
            let always = (0..8).fold(0, |r, _| f.step.go(r) ^ f.step.always);
            let (tt, suffix) = if w <= 32 { ("u32 const", "u") } else { ("u64 const", "ull") };
            let mut data_of = |g: &mut Self, t: &[u64]| g.constant_data(tt, &t.iter().map(|x| format!("{x}{suffix}")).collect::<Vec<_>>().join(", "));
            let mut parts = vec![];
            for (k, (t, j)) in elements.iter().enumerate() {
                if t.iter().all(|x| *x == 0) { continue; }
                let (t, x) = (data_of(self, t), j.map_or(String::new(), |j| format!(" ^ (u8)(s{id} >> {})", 8 * j)));
                parts.push(format!("{t}[d{id}[{k}]{x}]"));
            }
            for (t, j) in &own { let t = data_of(self, t); parts.push(format!("{t}[(u8)(s{id} >> {})]", 8 * j)); }
            if always != 0 { parts.push(format!("{always}{suffix}")); }
            writeln!(code, "{m} &= ~(i64)7;\nu64 s{id} = (u64){c}; const u8* d{id} = (const u8*)({data} + {i});\nfor (const u8* e{id} = d{id} + {m}; d{id} < e{id}; d{id} += 8) s{id} = {};\n{c} = ({ct})s{id};", if parts.is_empty() { "0".into() } else { parts.join(" ^ ") }).unwrap();
        }
        writeln!(o, "if ({n} - {i} > 32{test}) {{\ni64 {m} = {n} - {i} - 1;\n{code}{i} += {m};").unwrap();
        for (l, by) in &f.counts { writeln!(o, "{} += {by}LL * {m};", self.var(*l)).unwrap(); }
        o.push_str("}\n");
    }

    /// A loop with a known number of rounds and no element: the state moves on in one step, with tables for the bits that are more than shifted.
    pub(super) fn linear_rounds(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS]) -> bool {
        if self.opt.trace || self.f.gen || self.f.card || self.f.lane || self.f.loose.is_some() || super::switches::off("crc") || !Self::mixes(b) { return false; }
        let [LoopSrc { kind: Src::Range | Src::RevRange, e, vars }] = srcs else { return false };
        let limits: Vec<i128> = e.iter().filter_map(super::exprs::const_val).collect();
        let ([lo, hi, by], [v]) = (&limits[..], &vars[..]) else { return false };
        if *by != 1 || !(4..=64).contains(&(hi - lo)) || *v != u32::MAX && (self.f.locals[*v as usize].store != Store::Plain || self.f.esc.contains(v)) { return false; }
        let Some((c, step, None, work)) = self.follow(Some(srcs), b, None, None, &[]) else { return false };
        let w = step.width;
        // the other variables would need their last values, too; and what may be larger than the bits that were followed needs a test
        let mut set = HashSet::new();
        ranges::assigned(b, &mut |l| { set.insert(l); });
        // a counter that the body sets, too, has another value afterwards
        if set.contains(v) { return false; }
        set.remove(&c);
        if work < FEW || matches!(self.k(self.f.locals[c as usize].ty), TyK::Int(k) if k.signed()) || !set.is_empty() && self.used_outside(b, &set) { return false; }
        let all = if w == 64 { u64::MAX } else { (1 << w) - 1 };
        let moved = |j: u32, r: i32| -> u64 { let k = j as i32 - r; if k < 0 || k >= w as i32 { 0 } else { 1 << k } };
        // the shift that agrees with most bits
        let agree = |r: i32| (0..w).filter(|j| step.state[*j as usize] == moved(*j, r)).count();
        let r = (1 - w as i32..w as i32).max_by_key(|r| (agree(*r), -r.abs())).expect("some shift");
        let (x, ct) = (self.var(c), self.cty(self.f.locals[c as usize].ty));
        let mut parts = vec![if r >= 0 { format!("(u64){x} >> {r}") } else { format!("((u64){x} << {} & {all}ull)", -r) }];
        let (tt, suffix) = if w <= 32 { ("u32 const", "u") } else { ("u64 const", "ull") };
        for j in 0..w.div_ceil(8) {
            let t = step.table(|b| { let k = 8 * j + b as u32; if k < w { step.state[k as usize] ^ moved(k, r) } else { 0 } });
            if t.iter().any(|x| *x != 0) {
                let t = self.constant_data(tt, &t.iter().map(|x| format!("{x}{suffix}")).collect::<Vec<_>>().join(", "));
                parts.push(format!("{t}[(u8)({x} >> {})]", 8 * j));
            }
        }
        if step.always != 0 { parts.push(format!("{}{suffix}", step.always)); }
        writeln!(o, "{x} = ({ct})({});", parts.join(" ^ ")).unwrap();
        if *v != u32::MAX { writeln!(o, "{} = {};{}", self.var(*v), if srcs[0].kind == Src::RevRange { *lo } else { hi - 1 }, self.mark(*v)).unwrap(); }
        true
    }
}
