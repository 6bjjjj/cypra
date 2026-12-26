//! `parallel for` inside of a loop for the card. Every iteration of the outer loop gets a whole block of threads, which share the inner loops:
//!
//!     parallel for b in range(blocks):
//!         part = [f32(0)] * 1024                          # memory of the block, which is as fast as registers nearly
//!         parallel for i in range(1024): part[i] = a[b * 1024 + i]
//!         ...
//!
//! The statements outside of the inner loops are done by all threads with the same numbers; what they write, one thread writes. After every inner
//! loop the threads wait for each other. That is right when the rounds of an inner loop do not touch what another round writes: it is proven
//! here. Without the proof every iteration stays with one thread, which goes through the inner loops round by round.
use super::analyse::{range, short, Plan};
use super::kir::*;
use crate::ast::BinOp;
use std::collections::{HashMap, HashSet};

#[derive(Default, Debug)]
pub struct Team {
    /// The inner loops, by their variable
    pub loops: HashMap<Reg, Inner>,
    /// Lists that all threads of a block see
    pub shared: HashSet<Reg>,
    /// Lists of which every thread uses its own part only, always the same one: they can stay in its registers. How many elements a part has
    pub parts: HashMap<Reg, u32>,
    /// The indices into them, by the address of the expression: the place in the part
    pub places: HashMap<usize, E>,
    /// Loops that only give the elements of such a list their first value
    pub fills: HashSet<Reg>,
}
#[derive(Default, Debug)]
pub struct Inner {
    /// Variables that the rounds add to
    pub sums: Vec<(Reg, BinOp)>,
    /// Shared lists whose elements several rounds may change at once
    pub atomics: HashSet<Reg>,
}

/// Bytes of shared memory that every card has
const ROOM: u32 = 46 * 1024;

/// The variable t of the loop, or (t + s) // k, or (t + s) % k with an s that is the same for all rounds: its number in `Look::shifts`
#[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Debug)]
enum Atom {
    All,
    Quot(i128, usize),
    Rest(i128, usize),
    /// The variable of a loop inside of the round
    Inner(Reg),
}
/// An index: multiples of the variable of the loop, plus something between lo and hi that differs inside of a round, plus sums that are the same for all rounds
#[derive(Clone, PartialEq, Debug)]
struct Form {
    c: Vec<(Atom, i128)>,
    lo: i128,
    hi: i128,
    outer: Vec<(String, i128)>,
}
impl Form {
    fn num(v: i128) -> Form { Form { c: vec![], lo: v, hi: v, outer: vec![] } }
    fn atom(a: Atom) -> Form { Form { c: vec![(a, 1)], lo: 0, hi: 0, outer: vec![] } }
    fn plus(&self, o: &Form, k: i128) -> Form {
        let (a, b) = (o.lo * k, o.hi * k);
        let mut outer = self.outer.clone();
        for (n, c) in &o.outer {
            match outer.iter_mut().find(|x| x.0 == *n) { Some(x) => x.1 += c * k, None => outer.push((n.clone(), c * k)) }
        }
        outer.retain(|x| x.1 != 0);
        outer.sort();
        let mut c = self.c.clone();
        for (n, v) in &o.c {
            match c.iter_mut().find(|x| x.0 == *n) { Some(x) => x.1 += v * k, None => c.push((*n, v * k)) }
        }
        c.retain(|x| x.1 != 0);
        c.sort();
        Form { c, lo: self.lo + a.min(b), hi: self.hi + a.max(b), outer }
    }
}
/// What is added to the variable of the loop before it is divided, and the smallest and the largest value of the sum, which never wraps around
struct Shift {
    add: i128,
    outer: Vec<(String, i128)>,
    lo: i128,
    hi: i128,
}
/// The text of an expression, without its place in the program
fn text(e: &KE) -> String {
    let list = |v: &[E]| v.iter().map(|x| text(x)).collect::<Vec<_>>().join(",");
    match &e.k {
        KX::Int(v) => format!("{v}"),
        KX::Float(v) => format!("{v:?}"),
        KX::Bool(v) => format!("{v}"),
        KX::Reg(r) => format!("r{r}"),
        KX::Word(w) => format!("w{w}"),
        KX::Len(b) => format!("len{b}"),
        KX::Bin(op, a, b) => format!("({} {op:?} {})", text(a), text(b)),
        KX::Cmp(op, a, b) => format!("({} {op:?} {})", text(a), text(b)),
        KX::Not(a) => format!("!{}", text(a)),
        KX::And(a, b) => format!("({} && {})", text(a), text(b)),
        KX::Or(a, b) => format!("({} || {})", text(a), text(b)),
        KX::Neg(a) => format!("-{}", text(a)),
        KX::Inv(a) => format!("~{}", text(a)),
        KX::Sel(a, b, c) => format!("({} ? {} : {})", text(a), text(b), text(c)),
        KX::Num(a) => format!("{:?}({})", e.t, text(a)),
        KX::Fun(f, v) => format!("{f}({})", list(v)),
        KX::Load(b, p, l) => format!("b{b}[{}].{l}", list(&p.index)),
        KX::Elem(r, i) => format!("r{r}[{}]", text(i)),
    }
}

struct Look<'a> {
    p: &'a Plan,
    var: Reg,
    /// The largest value of the variable, when it is known; the smallest one is 0 then
    most: Option<i128>,
    /// Variables that are set in the loop, and what they are when that happens once
    set: HashMap<Reg, Option<E>>,
    /// Variables of inner loops are atoms, too: in u * 256 + t % 16 every part can be told from the sum
    split: std::cell::Cell<bool>,
    /// The smallest and the largest value of the sums that are the same for all threads
    known: std::cell::RefCell<HashMap<String, Option<(i128, i128)>>>,
    shifts: std::cell::RefCell<Vec<Shift>>,
}
impl Look<'_> {
    /// The smallest and the largest value of the variable of the loop
    fn all(&self) -> Option<(i128, i128)> { self.most.map(|m| (0, m)).or(self.p.regs[self.var]) }
    /// The smallest and the largest value of an atom
    fn ends(&self, a: Atom) -> Option<(i128, i128)> {
        match a {
            Atom::All => self.all(),
            Atom::Rest(k, _) => Some((0, k - 1)),
            Atom::Quot(k, s) => { let s = &self.shifts.borrow()[s]; Some((s.lo / k, s.hi / k)) }
            Atom::Inner(r) => self.p.regs[r],
        }
    }
    /// How far two values of an atom can be from each other
    fn far(&self, a: Atom) -> Option<i128> {
        let (lo, hi) = self.ends(a)?;
        // the sum may be anywhere, but the rounds are never further apart than the values of the variable
        let near = match (a, self.all()) { (Atom::Quot(k, _), Some((from, to))) => (to - from + k - 1) / k, _ => hi - lo };
        Some(near.min(hi - lo))
    }
    /// The number of the shift when `a`, which has the form f, is the variable of the loop and something that is the same for all rounds.
    /// A quotient and a rest of the same shifted variable tell which round it was, just as those of the variable itself do.
    fn shift(&self, a: &E, f: &Form) -> Option<usize> {
        if f.c != [(Atom::All, 1)] || f.lo != f.hi { return None; }
        let (mut lo, mut hi) = self.all().map(|v| (v.0 + f.lo, v.1 + f.lo))?;
        for (n, c) in &f.outer {
            let (x, y) = self.known.borrow().get(n).copied().flatten()?;
            lo += (x * c).min(y * c);
            hi += (x * c).max(y * c);
        }
        if lo < 0 || hi > a.t.range().1 { return None; }
        let mut v = self.shifts.borrow_mut();
        Some(v.iter().position(|s| s.add == f.lo && s.outer == f.outer).unwrap_or_else(|| { v.push(Shift { add: f.lo, outer: f.outer.clone(), lo, hi }); v.len() - 1 }))
    }
    /// The form of an index; and where there is none, the smallest and the largest value: x[half * 100 + (i + 5) % 100] stays in its half
    fn loose(&self, e: &E, depth: u32) -> Option<Form> {
        if depth > 12 { return None; }
        let part = |a: &E| self.loose(a, depth + 1);
        self.form(e, 0).or_else(|| match &e.k {
            KX::Num(a) if a.t.is_int() => part(a),
            KX::Reg(r) => part(self.set.get(r)?.as_ref()?),
            KX::Bin(BinOp::Add, a, b) => Some(part(a)?.plus(&part(b)?, 1)),
            KX::Bin(BinOp::Sub, a, b) => Some(part(a)?.plus(&part(b)?, -1)),
            KX::Bin(BinOp::Mul, a, b) => match (a.as_int(), b.as_int()) { (Some(v), _) => Some(Form::num(0).plus(&part(b)?, v)), (_, Some(v)) => Some(Form::num(0).plus(&part(a)?, v)), _ => None },
            _ => None,
        }).or_else(|| range(e, &self.p.regs, false).map(|(lo, hi)| Form { c: vec![], lo, hi, outer: vec![] }))
    }
    /// The part of a list with `len` elements that this index can reach, in all threads together
    fn part(&self, i: &E, len: u32) -> Option<Part> {
        let f = self.loose(i, 0)?;
        let (mut lo, mut hi) = (f.lo, f.hi);
        for (a, c) in &f.c {
            let (x, y) = self.ends(*a)?;
            lo += (x * c).min(y * c);
            hi += (x * c).max(y * c);
        }
        let known = self.known.borrow();
        (len > 0).then(|| Part { outer: f.outer.into_iter().map(|(n, c)| { let r = known.get(&n).copied().flatten(); (n, c, r) }).collect(), lo, hi })
    }
    fn varies(&self, e: &KE) -> bool {
        let mut y = false;
        e.deep(&mut |x| y |= match &x.k { KX::Reg(r) => *r == self.var || self.set.contains_key(r), KX::Load(b, ..) => self.p.writes[*b], KX::Elem(..) => true, _ => false });
        y
    }
    fn form(&self, e: &E, depth: u32) -> Option<Form> {
        if depth > 12 || !e.t.is_int() { return None; }
        if !self.varies(e) {
            return Some(match &e.k {
                KX::Int(v) => Form::num(*v),
                KX::Num(a) if a.t.is_int() => self.form(a, depth + 1)?,
                KX::Bin(BinOp::Add, a, b) => self.form(a, depth + 1)?.plus(&self.form(b, depth + 1)?, 1),
                KX::Bin(BinOp::Sub, a, b) => self.form(a, depth + 1)?.plus(&self.form(b, depth + 1)?, -1),
                KX::Bin(BinOp::Mul, a, b) if a.as_int().is_some() || b.as_int().is_some() => { let (v, x) = match a.as_int() { Some(v) => (v, b), None => (b.as_int()?, a) }; Form::num(0).plus(&self.form(x, depth + 1)?, v) }
                _ => { self.known.borrow_mut().insert(text(e), range(e, &self.p.regs, false)); Form { c: vec![], lo: 0, hi: 0, outer: vec![(text(e), 1)] } }
            });
        }
        match &e.k {
            KX::Reg(r) if *r == self.var => Some(Form::atom(Atom::All)),
            KX::Bin(op @ (BinOp::FloorDiv | BinOp::Mod), a, b) => {
                let (f, k) = (self.form(a, depth + 1)?, b.as_int().filter(|k| *k > 0)?);
                let s = self.shift(a, &f)?;
                Some(Form::atom(if *op == BinOp::Mod { Atom::Rest(k, s) } else { Atom::Quot(k, s) }))
            }
            KX::Reg(r) => match self.set.get(r)? {
                Some(d) => self.form(d, depth + 1),
                // the variable of a loop in the round
                None if self.split.get() => { let v = self.p.regs[*r]?; (v.1 - v.0 < 1 << 20).then(|| Form::atom(Atom::Inner(*r))) }
                None => { let v = self.p.regs[*r]?; (v.1 - v.0 < 1 << 20).then_some(Form { c: vec![], lo: v.0, hi: v.1, outer: vec![] }) }
            },
            KX::Num(a) if a.t.is_int() => self.form(a, depth + 1),
            KX::Bin(BinOp::Add, a, b) => Some(self.form(a, depth + 1)?.plus(&self.form(b, depth + 1)?, 1)),
            KX::Bin(BinOp::Sub, a, b) => Some(self.form(a, depth + 1)?.plus(&self.form(b, depth + 1)?, -1)),
            KX::Bin(BinOp::Mul, a, b) => match (a.as_int(), b.as_int()) {
                (Some(v), _) => Some(Form::num(0).plus(&self.form(b, depth + 1)?, v)),
                (_, Some(v)) => Some(Form::num(0).plus(&self.form(a, depth + 1)?, v)),
                _ => None,
            },
            _ => None,
        }
    }
    /// Do different rounds always use different elements? Each access: one index for every dimension
    fn apart(&self, all: &[Vec<E>]) -> bool {
        if self.apart_as(all) { return true; }
        self.split.set(true);
        let r = self.apart_as(all);
        self.split.set(false);
        r
    }
    fn apart_as(&self, all: &[Vec<E>]) -> bool {
        let n = all.first().map_or(0, |a| a.len());
        // the dimensions in which all accesses have the same form: what each thread multiplies, and how far they spread inside of a round
        let mut dims: Vec<(Vec<(Atom, i128)>, i128)> = vec![];
        for d in 0..n {
            let forms: Option<Vec<Form>> = all.iter().map(|a| self.form(&a[d], 0)).collect();
            let Some(v) = forms else { continue };
            if v.iter().all(|f| f.c == v[0].c && f.outer == v[0].outer) {
                dims.push((v[0].c.clone(), v.iter().map(|f| f.hi).max().unwrap() - v.iter().map(|f| f.lo).min().unwrap()));
            }
        }
        // i + i // 16 grows with every round, by more than it spreads inside of one: no two rounds are the same
        if dims.iter().any(|(c, spread)| {
            let all = c.iter().find(|x| x.0 == Atom::All).map_or(0, |x| x.1);
            let one = all.signum();
            one != 0 && all.abs() > *spread && c.iter().all(|x| matches!(x.0, Atom::All) || matches!(x.0, Atom::Quot(..)) && x.1.signum() == one)
        }) { return true; }
        // two rounds that use the same element have the same value of every atom that is found here
        let mut same: HashSet<Atom> = HashSet::new();
        loop {
            let before = same.len();
            for (c, spread) in &dims {
                for (a, k) in c {
                    if same.contains(a) { continue; }
                    let others: Option<i128> = c.iter().filter(|x| x.0 != *a && !same.contains(&x.0)).map(|x| self.far(x.0).map(|f| f * x.1.abs())).sum();
                    if others.is_some_and(|o| k.abs() > spread + o) { same.insert(*a); }
                }
            }
            if same.contains(&Atom::All) || same.iter().any(|a| matches!(a, Atom::Quot(k, s) if same.contains(&Atom::Rest(*k, *s)))) { return true; }
            if same.len() == before { return false; }
        }
    }
    /// The index without the part that belongs to the thread: `t * 64 + p * 8 + q` becomes `p * 8 + q`
    fn rest(&self, e: &E) -> Option<E> {
        if !self.form(e, 0)?.c.iter().any(|x| x.0 == Atom::All) { return Some(e.clone()); }
        match &e.k {
            KX::Reg(r) if *r == self.var => Some(int(0, e.t, e.sp)),
            KX::Reg(r) => self.rest(self.set.get(r)?.as_ref()?),
            KX::Num(a) => Some(ke(KX::Num(self.rest(a)?), e.t, e.sp)),
            KX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) => {
                let (a, b) = (self.rest(a)?, self.rest(b)?);
                Some(if b.as_int() == Some(0) { a } else if a.as_int() == Some(0) && *op == BinOp::Add { b } else { ke(KX::Bin(*op, a, b), e.t, e.sp) })
            }
            KX::Bin(BinOp::Mul, a, b) => { let (a, b) = (self.rest(a)?, self.rest(b)?); Some(if a.as_int() == Some(0) || b.as_int() == Some(0) { int(0, e.t, e.sp) } else { ke(KX::Bin(BinOp::Mul, a, b), e.t, e.sp) }) }
            _ => None,
        }
    }
}

/// `r = r op x`: op
fn adds(r: Reg, e: &KE) -> Option<BinOp> {
    let me = |x: &E| matches!(x.k, KX::Reg(q) if q == r);
    let not = |x: &E| { let mut n = true; x.deep(&mut |y| n &= !matches!(y.k, KX::Reg(q) if q == r)); n };
    match &e.k {
        KX::Bin(op @ (BinOp::Add | BinOp::Mul | BinOp::And | BinOp::Or | BinOp::Xor), a, b) if me(a) && not(b) || me(b) && not(a) => Some(*op),
        KX::Fun("min", v) if me(&v[0]) && not(&v[1]) || me(&v[1]) && not(&v[0]) => Some(BinOp::Min),
        KX::Fun("max", v) if me(&v[0]) && not(&v[1]) || me(&v[1]) && not(&v[0]) => Some(BinOp::Max),
        _ => None,
    }
}
/// `a[i] = a[i] op x`: op
fn changes(r: Reg, i: &E, e: &KE) -> Option<BinOp> {
    let KX::Bin(op @ (BinOp::Add | BinOp::And | BinOp::Or | BinOp::Xor), a, b) = &e.k else { return None };
    let me = |x: &E| matches!(&x.k, KX::Elem(q, j) if *q == r && text(j) == text(i));
    let not = |x: &E| { let mut n = true; x.deep(&mut |y| n &= !matches!(y.k, KX::Elem(q, _) if q == r)); n };
    (me(a) && not(b)).then_some(*op)
}

/// Why a block of threads cannot share the inner loops, for CYPRA_GPU_SHOW
fn no<X>(k: &Kernel, var: Reg, why: &str) -> Option<X> {
    if std::env::var_os("CYPRA_GPU_SHOW").is_some() { eprintln!("---- {} at line {}: one thread for an iteration, because of loop {var}: {why}", k.name, k.sp.line); }
    None
}
/// What the variables are that a round sets: the expression, when there is only one and nothing in it changes later in the round
fn values(body: &[KS]) -> HashMap<Reg, Option<E>> {
    let mut count: HashMap<Reg, u32> = HashMap::new();
    let mut defs: HashMap<Reg, E> = HashMap::new();
    walk(body, &mut |s| match s {
        KS::For { var, .. } => *count.entry(*var).or_default() += 1,
        KS::Fetch(r, ..) | KS::Told(r, ..) => *count.entry(*r).or_default() += 2,
        KS::Set(r, e) => { *count.entry(*r).or_default() += 1; defs.insert(*r, e.clone()); }
        _ => {}
    }, &mut |_| {});
    count.keys().map(|r| {
        let e = defs.get(r).filter(|e| {
            let mut fine = count[r] == 1 && !carried(*r, body);
            e.deep(&mut |x| match &x.k { KX::Reg(q) => fine &= q != r && count.get(q).is_none_or(|n| *n == 1), KX::Elem(..) | KX::Load(..) => fine = false, _ => {} });
            fine
        });
        (*r, e.cloned())
    }).collect()
}
/// Variables that the statements outside of the inner loops read
fn outer_reads(b: &[KS], t: &Team, out: &mut HashSet<Reg>) {
    for s in b {
        let mut look = |e: &E| e.deep(&mut |x| if let KX::Reg(r) = &x.k { out.insert(*r); });
        match s {
            KS::For { var, lo, hi, .. } if t.loops.contains_key(var) => { look(lo); look(hi); }
            KS::For { lo, hi, body, .. } => { look(lo); look(hi); outer_reads(body, t, out); }
            KS::If(c, x, y) => { look(c); outer_reads(x, t, out); outer_reads(y, t, out); }
            KS::Set(_, e) => look(e),
            KS::SetElem(_, i, e) => { look(i); look(e); }
            KS::Store(_, q, _, e) | KS::Aug(_, q, _, _, e) | KS::Tell(_, q, e) => { q.index.iter().chain(&q.dims).for_each(&mut look); look(e); }
            _ => {}
        }
    }
}

/// Is it worth it, and is it right?
/// What statements read and write: shared lists, and buffers
#[derive(Default, Clone)]
pub struct Touch {
    pub lists: [HashSet<Reg>; 2],
    pub bufs: [HashSet<usize>; 2],
    /// Which part of a shared list each access can reach, and whether it writes; None: any
    parts: HashMap<Reg, Vec<(bool, Option<Part>)>>,
}
/// From lo to hi, after sums that are the same for all threads: what is multiplied, by how much, and its smallest and largest value
#[derive(Clone, PartialEq, Debug)]
struct Part {
    outer: Vec<(String, i128, Option<(i128, i128)>)>,
    lo: i128,
    hi: i128,
}
impl Part {
    /// Does no element belong to both? `x[now * 100 + i]` and `x[(1 - now) * 100 + i]` for i < 100 and a `now` that is 0 or 1: every value is tried
    fn apart(&self, o: &Part) -> bool {
        let mut d: Vec<(&str, i128, Option<(i128, i128)>)> = self.outer.iter().map(|x| (x.0.as_str(), x.1, x.2)).collect();
        for (n, c, r) in &o.outer { match d.iter_mut().find(|x| x.0 == n) { Some(x) => x.1 -= c, None => d.push((n, -c, *r)) } }
        d.retain(|x| x.1 != 0);
        let mut far = vec![0i128];
        for (_, c, r) in d {
            let Some((lo, hi)) = r else { return false };
            if hi < lo || (hi - lo + 1).saturating_mul(far.len() as i128) > 64 { return false; }
            far = far.iter().flat_map(|f| (lo..=hi).map(move |v| f + v * c)).collect();
        }
        far.iter().all(|f| f + self.lo - o.hi > 0 || f + self.hi - o.lo < 0)
    }
}
impl Touch {
    pub fn of(b: &[KS], t: &Team) -> Touch {
        let x = std::cell::RefCell::new(Touch::default());
        walk(b, &mut |s| {
            let mut x = x.borrow_mut();
            match s {
                KS::SetElem(r, ..) if t.shared.contains(r) => { x.lists[1].insert(*r); }
                KS::Store(b, ..) | KS::Aug(b, ..) | KS::Fetch(_, b, ..) | KS::Tell(b, ..) => { x.bufs[1].insert(*b); }
                KS::Told(_, b, _) => { x.bufs[0].insert(*b); }
                _ => {}
            }
        }, &mut |e| match &e.k {
            KX::Elem(r, _) if t.shared.contains(r) => { x.borrow_mut().lists[0].insert(*r); }
            KX::Load(b, ..) => { x.borrow_mut().bufs[0].insert(*b); }
            _ => {}
        });
        x.into_inner()
    }
    /// The same for one of the inner loops, with the parts of the lists
    pub fn of_loop(k: &Kernel, p: &Plan, t: &Team, var: Reg, lo: &E, hi: &E, b: &[KS]) -> Touch {
        let mut x = Touch::of(b, t);
        if super::fours::off() { return x; }
        let look = Look { p, var, most: hi.as_int().filter(|_| lo.as_int() == Some(0)).map(|h| h - 1), set: values(b), split: Default::default(), known: Default::default(), shifts: Default::default() };
        let mut all: Vec<(Reg, bool, E)> = vec![];
        walk(b, &mut |s| if let KS::SetElem(r, i, _) = s { all.push((*r, true, i.clone())); }, &mut |_| {});
        walk(b, &mut |_| {}, &mut |e| if let KX::Elem(r, i) = &e.k { all.push((*r, false, i.clone())); });
        for (r, write, i) in all { if t.shared.contains(&r) { x.parts.entry(r).or_default().push((write, look.part(&i, k.regs[r].len))); } }
        x
    }
    /// Has this to wait until `before` is over in all threads?
    pub fn after(&self, before: &Touch) -> bool {
        let meet = |r: &Reg| match (self.parts.get(r), before.parts.get(r)) {
            (Some(a), Some(b)) => a.iter().any(|x| b.iter().any(|y| (x.0 || y.0) && !matches!((&x.1, &y.1), (Some(p), Some(q)) if p.apart(q)))),
            _ => true,
        };
        [(0, 1), (1, 0), (1, 1)].iter().any(|&(a, b)| self.lists[a].intersection(&before.lists[b]).any(meet))
            || !self.bufs[0].is_disjoint(&before.bufs[1]) || !self.bufs[1].is_disjoint(&before.bufs[0]) || !self.bufs[1].is_disjoint(&before.bufs[1])
    }
    pub fn add(&mut self, o: &Touch) {
        for r in o.lists.iter().flatten() {
            // somebody uses it, and nobody knows where: that stays so
            if !o.parts.contains_key(r) || !self.parts.contains_key(r) && self.lists.iter().any(|l| l.contains(r)) { self.parts.insert(*r, vec![(true, None)]); } else { let v = o.parts[r].clone(); self.parts.entry(*r).or_default().extend(v); }
        }
        for k in 0..2 { self.lists[k].extend(&o.lists[k]); self.bufs[k].extend(&o.bufs[k]); }
    }
}

pub fn find(k: &Kernel, p: &Plan) -> Option<Team> {
    if k.stage != Stage::Loop || k.spread.is_empty() || !k.sums.is_empty() { return None; }
    let mut t = Team::default();
    let mut large = false;
    // which loops see which lists
    let mut seen: HashMap<Reg, HashSet<Option<Reg>>> = HashMap::new();
    // lists that a round makes for itself
    let mut own: HashSet<Reg> = HashSet::new();
    walk(&k.body, &mut |s| if let KS::For { var, body, .. } = s { if k.spread.contains(var) { walk(body, &mut |s| if let KS::Fresh(v) = s { own.extend(v) }, &mut |_| {}); } }, &mut |_| {});
    if !walk_outer(k, p, &k.body, &mut t, &mut seen, &mut large) { return no(k, 0, "a statement outside of the inner loops"); }
    if !large { return None; }
    let list = |r: Reg| k.regs[r].len > 0 && k.regs[r].table.is_none();
    for (r, by) in &seen {
        // (one that only the statements outside of the loops use: every thread has its own, with the same numbers)
        if list(*r) && (by.len() > 1 || !by.contains(&None) && !own.contains(r)) { t.shared.insert(*r); }
    }
    let bytes: u32 = t.shared.iter().map(|r| k.regs[*r].len * k.regs[*r].t.size().max(4)).sum();
    if bytes > ROOM && !t.shared.iter().all(|r| k.regs[*r].len as i128 <= 256 * super::ptx::GROUP as i128) { return no(k, 0, "too much memory"); }
    // what happens inside of the loops
    let mut bodies: Vec<Body> = vec![];
    collect(&k.body, &t, &mut bodies);
    let mut uses: HashMap<Reg, u32> = HashMap::new();
    let mut count = |b: &[KS], by: u32, uses: &mut HashMap<Reg, u32>| walk(b, &mut |s| if let KS::Set(r, _) | KS::Fetch(r, ..) = s { let _ = r; }, &mut |e| if let KX::Reg(r) = &e.k { *uses.entry(*r).or_default() += by; });
    count(&k.body, 1, &mut uses);
    let mut found: Vec<(Reg, Inner)> = vec![];
    let mut needed: HashSet<Reg> = HashSet::new();
    outer_reads(&k.body, &t, &mut needed);
    for (var, most, body) in &bodies {
        // variables that somebody outside of this loop reads without setting them first
        let mut needed = needed.clone();
        for (v, _, b) in &bodies { if v != var { let mut all = HashSet::new(); walk(b, &mut |_| {}, &mut |e| if let KX::Reg(r) = &e.k { all.insert(*r); }); needed.extend(all.into_iter().filter(|r| carried(*r, b))); } }
        let inner = check(k, p, &t, *var, *most, body, &uses, &needed)?;
        found.push((*var, inner));
    }
    t.loops.extend(found);
    own_parts(k, p, &mut t, &bodies);
    let bytes: u32 = t.shared.iter().map(|r| k.regs[*r].len * k.regs[*r].t.size().max(4)).sum();
    if bytes > ROOM { return no(k, 0, &format!("{bytes} bytes of shared memory")); }
    Some(t)
}

/// Statements that all threads of a block do together. false: impossible
fn walk_outer(k: &Kernel, p: &Plan, b: &[KS], t: &mut Team, seen: &mut HashMap<Reg, HashSet<Option<Reg>>>, large: &mut bool) -> bool {
    for s in b {
        // lists in the statement itself
        let mut mark = |e: &E, by: Option<Reg>| e.deep(&mut |x| if let KX::Elem(r, _) = &x.k { seen.entry(*r).or_default().insert(by); });
        match s {
            KS::For { var, lo, hi, step, body } if k.spread.contains(var) => {
                if *step != 1 { return false; }
                mark(lo, None);
                mark(hi, None);
                let (a, b) = (range(lo, &p.regs, false), range(hi, &p.regs, false));
                let (Some(a), Some(b)) = (a, b) else { return false };
                *large |= !matches!(short(a, b, 1), Some(n) if n < super::ptx::GROUP as i128);
                t.loops.insert(*var, Inner::default());
                walk(body, &mut |s| if let KS::SetElem(r, ..) = s { seen.entry(*r).or_default().insert(Some(*var)); }, &mut |_| {});
                let mut found = vec![];
                walk(body, &mut |_| {}, &mut |e| if let KX::Elem(r, _) = &e.k { found.push(*r) });
                for r in found { seen.entry(r).or_default().insert(Some(*var)); }
            }
            KS::For { lo, hi, body, .. } => {
                mark(lo, None);
                mark(hi, None);
                if !walk_outer(k, p, body, t, seen, large) { return false; }
            }
            KS::If(c, x, y) => {
                mark(c, None);
                if !walk_outer(k, p, x, t, seen, large) || !walk_outer(k, p, y, t, seen, large) { return false; }
            }
            // its condition would have to be the same for all threads at the same moment
            KS::While(..) | KS::Fetch(..) | KS::Told(..) | KS::Tex(..) | KS::Out(..) | KS::Do(_) => return false,
            KS::Tell(_, q, e) => { q.index.iter().chain(&q.dims).for_each(|x| mark(x, None)); mark(e, None); }
            KS::Set(_, e) => mark(e, None),
            KS::SetElem(r, i, e) => { mark(i, None); mark(e, None); seen.entry(*r).or_default().insert(None); }
            KS::Store(_, q, _, e) | KS::Aug(_, q, _, _, e) => { q.index.iter().chain(&q.dims).for_each(|x| mark(x, None)); mark(e, None); }
            KS::Break | KS::Continue | KS::Fail(..) | KS::Stop | KS::Fresh(_) => {}
        }
    }
    true
}
/// Variable, its largest value when it starts at 0 and that is known, and the statements
type Body<'a> = (Reg, Option<i128>, &'a [KS]);
fn collect<'a>(b: &'a [KS], t: &Team, out: &mut Vec<Body<'a>>) {
    for s in b {
        match s {
            KS::For { var, lo, hi, body, .. } if t.loops.contains_key(var) => out.push((*var, hi.as_int().filter(|_| lo.as_int() == Some(0)).map(|h| h - 1), body)),
            KS::For { body, .. } | KS::While(_, body) => collect(body, t, out),
            KS::If(_, x, y) => { collect(x, t, out); collect(y, t, out); }
            _ => {}
        }
    }
}

fn check(k: &Kernel, p: &Plan, t: &Team, var: Reg, most: Option<i128>, body: &[KS], uses: &HashMap<Reg, u32>, needed: &HashSet<Reg>) -> Option<Inner> {
    let mut out = Inner::default();
    // one thread cannot leave alone, and nobody may wait for a loop whose end is not known
    let mut bad = false;
    walk(body, &mut |s| match s {
        KS::Stop | KS::While(..) | KS::Tex(..) | KS::Out(..) | KS::Do(_) => bad = true,
        KS::For { lo, hi, step, .. } => {
            let r = (range(lo, &p.regs, false), range(hi, &p.regs, false));
            bad |= !matches!(r, (Some(a), Some(b)) if short(a, b, *step).is_some());
        }
        _ => {}
    }, &mut |_| {});
    let set = values(body);
    if bad || leaves(body, 0) { return no(k, var, "a round may not end"); }
    // variables that live longer than a round: only sums
    let mut inside: HashMap<Reg, u32> = HashMap::new();
    walk(body, &mut |_| {}, &mut |e| if let KX::Reg(r) = &e.k { *inside.entry(*r).or_default() += 1; });
    for r in set.keys().copied().collect::<Vec<_>>() {
        // it gets a value in every round, and nobody outside of the loop reads that
        if !carried(r, body) && !needed.contains(&r) { continue; }
        if uses.get(&r).copied().unwrap_or(0) == 0 { continue; }
        let (mut ops, mut n, mut fine) = (HashSet::new(), 0, true);
        walk(body, &mut |s| match s {
            KS::Set(q, e) if *q == r => { n += 1; match adds(r, e) { Some(op) => { ops.insert(op); } None => fine = false } }
            KS::Fetch(q, ..) | KS::Told(q, ..) if *q == r => fine = false,
            _ => {}
        }, &mut |_| {});
        // every use in the loop is one of these sums
        if !fine || ops.len() != 1 || inside.get(&r).copied().unwrap_or(0) != n { return no(k, var, &format!("the variable {} lives longer than a round", k.regs[r].name)); }
        // the others only as they are supported (glsl.rs, group_sum)
        if k.regs[r].t == KT::F64 || k.regs[r].t == KT::Bool { return no(k, var, "a sum of this type"); }
        out.sums.push((r, ops.into_iter().next().unwrap()));
    }
    out.sums.sort_by_key(|s| s.0);
    let look = Look { p, var, most, set, split: Default::default(), known: Default::default(), shifts: Default::default() };
    // shared lists
    let mut lists: HashMap<Reg, (Vec<Vec<E>>, bool, Vec<Option<BinOp>>, u32)> = HashMap::new();
    walk(body, &mut |s| if let KS::SetElem(r, i, e) = s {
        let x = lists.entry(*r).or_default();
        x.0.push(vec![i.clone()]);
        x.1 = true;
        x.2.push(changes(*r, i, e));
    }, &mut |_| {});
    walk(body, &mut |_| {}, &mut |e| if let KX::Elem(r, i) = &e.k { let x = lists.entry(*r).or_default(); x.0.push(vec![i.clone()]); x.3 += 1; });
    for (r, (at, written, ops, reads)) in lists {
        if !t.shared.contains(&r) || !written || look.apart(&at) { continue; }
        // several rounds may change one element: with one kind of operation, and nobody looks at the numbers in between
        let same = ops.first().copied().flatten().is_some_and(|op| ops.iter().all(|o| *o == Some(op)));
        let fine = matches!(k.regs[r].t, KT::F32) && ops[0] == Some(BinOp::Add) || matches!(k.regs[r].t, KT::Int(q) if q.bits() == 32);
        if !same || !fine || reads as usize != ops.len() { return no(k, var, &format!("rounds may meet in the list {} {r}", k.regs[r].name)); }
        out.atomics.insert(r);
    }
    // lists and arrays of the program
    let mut bufs: HashMap<usize, Vec<Vec<E>>> = HashMap::new();
    walk(body, &mut |s| if let KS::Store(b, q, ..) | KS::Aug(b, q, ..) = s { if !p.atomic.contains_key(b) { bufs.entry(*b).or_default().push(q.index.clone()); } }, &mut |_| {});
    walk(body, &mut |_| {}, &mut |e| if let KX::Load(b, q, _) = &e.k { if let Some(v) = bufs.get_mut(b) { v.push(q.index.clone()); } });
    for (b, at) in &bufs { if !look.apart(at) { return no(k, var, &format!("rounds may meet in {}", k.bufs[*b].name)); } }
    Some(out)
}
/// Does a statement of the loop itself leave it?
fn leaves(b: &[KS], depth: u32) -> bool {
    b.iter().any(|s| match s {
        KS::Break => depth == 0,
        KS::If(_, x, y) => leaves(x, depth) || leaves(y, depth),
        KS::For { body, .. } | KS::While(_, body) => leaves(body, depth + 1),
        _ => false,
    })
}
/// Is the variable read in a round before the round has set it, as far as the order of the text shows?
fn carried(r: Reg, b: &[KS]) -> bool {
    // the first mention decides: a statement that sets it at the top of the round, without using it
    fn first(r: Reg, b: &[KS]) -> Option<bool> {
        for s in b {
            let mut read = false;
            let mut look = |e: &E| e.deep(&mut |x| read |= matches!(x.k, KX::Reg(q) if q == r));
            match s {
                KS::Set(q, e) => { look(e); if read { return Some(true); } if *q == r { return Some(false); } }
                KS::Fetch(q, _, p, _, _, e) => { p.index.iter().chain(&p.dims).for_each(&mut look); look(e); if read { return Some(true); } if *q == r { return Some(false); } }
                KS::Told(q, _, p) => { p.index.iter().chain(&p.dims).for_each(&mut look); if read { return Some(true); } if *q == r { return Some(false); } }
                KS::Tell(_, p, e) => { p.index.iter().chain(&p.dims).for_each(&mut look); look(e); }
                KS::SetElem(_, i, e) => { look(i); look(e); }
                KS::Store(_, p, _, e) | KS::Aug(_, p, _, _, e) => { p.index.iter().chain(&p.dims).for_each(&mut look); look(e); }
                KS::If(c, x, y) => {
                    look(c);
                    if read { return Some(true); }
                    match (first(r, x), first(r, y)) { (Some(true), _) | (_, Some(true)) => return Some(true), (Some(false), Some(false)) => return Some(false), _ => {} }
                }
                KS::For { var, lo, hi, body, .. } => {
                    look(lo);
                    look(hi);
                    if read { return Some(true); }
                    if *var == r { return Some(false); }
                    if first(r, body) == Some(true) { return Some(true); }
                }
                KS::While(c, body) => { look(c); if read || first(r, body) == Some(true) { return Some(true); } }
                _ => {}
            }
            if read { return Some(true); }
        }
        None
    }
    first(r, b) == Some(true)
}

/// `sum[t * 64 + p * 8 + q]` in loops `parallel for t in range(256)`: thread t has the elements t * 64 ... t * 64 + 63 for itself in all of them.
fn own_parts(k: &Kernel, p: &Plan, t: &mut Team, bodies: &[Body]) {
    let mut out: HashSet<Reg> = HashSet::new();
    // statements outside of the loops use the others
    outside(&k.body, t, &mut out);
    for r in t.shared.clone() {
        if out.contains(&r) { continue; }
        let (mut size, mut fine, mut places, mut fills) = (None, true, vec![], vec![]);
        for (var, most, body) in bodies {
            let mut at: Vec<E> = vec![];
            walk(body, &mut |s| if let KS::SetElem(q, i, _) = s { if *q == r { at.push(i.clone()) } }, &mut |_| {});
            let writes = at.len();
            walk(body, &mut |_| {}, &mut |e| if let KX::Elem(q, i) = &e.k { if *q == r { at.push(i.clone()) } });
            if at.is_empty() { continue; }
            // a = [0] * n
            if let [KS::SetElem(_, i, v)] = body { if writes == at.len() && matches!(i.k, KX::Reg(q) if q == *var) && v.is_const() { fills.push(*var); continue; } }
            let set = values(body);
            let look = Look { p, var: *var, most: *most, set, split: Default::default(), known: Default::default(), shifts: Default::default() };
            // one round for a thread, so that a part belongs to one round
            fine &= most.is_some_and(|m| m < super::ptx::GROUP as i128) && !t.loops[var].atomics.contains(&r);
            for i in &at {
                let (Some(f), Some(e)) = (look.form(i, 0), look.rest(i)) else { fine = false; break };
                let [(Atom::All, c)] = f.c[..] else { fine = false; break };
                fine &= f.outer.is_empty() && f.lo >= 0 && f.hi < c && *size.get_or_insert(c) == c;
                places.push((std::rc::Rc::as_ptr(i) as usize, e));
            }
        }
        if let (true, Some(c)) = (fine, size) {
            if c <= 256 && (0..=k.regs[r].len as i128).contains(&(c * super::ptx::GROUP as i128)) || c <= 256 && k.regs[r].len as i128 % c == 0 {
                t.shared.remove(&r);
                t.parts.insert(r, c as u32);
                t.places.extend(places);
                t.fills.extend(fills);
            }
        }
    }
}
fn outside(b: &[KS], t: &Team, out: &mut HashSet<Reg>) {
    for s in b {
        let mut look = |e: &E| e.deep(&mut |x| if let KX::Elem(r, _) = &x.k { out.insert(*r); });
        match s {
            KS::For { var, lo, hi, .. } if t.loops.contains_key(var) => { look(lo); look(hi); }
            KS::For { lo, hi, body, .. } => { look(lo); look(hi); outside(body, t, out); }
            KS::If(c, x, y) => { look(c); outside(x, t, out); outside(y, t, out); }
            KS::Set(_, e) => look(e),
            KS::SetElem(r, i, e) => { look(i); look(e); out.insert(*r); }
            KS::Store(_, q, _, e) | KS::Aug(_, q, _, _, e) | KS::Tell(_, q, e) => { q.index.iter().chain(&q.dims).for_each(&mut look); look(e); }
            _ => {}
        }
    }
}
