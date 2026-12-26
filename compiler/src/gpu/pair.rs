//! `parallel for i in range(n): for j in range(m): ... x[j] ...`, where the numbers that the inner loop reads are the same for every i: all pairs of something (NVIDIA's
//! cards only). A card can calculate more than its memory can deliver, so a thread takes two neighbouring i in one inner loop and reads every number once for both.
//!
//! What makes it right: iterations of a parallel loop do not depend on each other, so their statements may be mixed; what does not depend on i is calculated once, everything
//! else twice, each time by the same operations in the same order. Without a neighbour (the last one of an odd number) the thread calculates the same iteration twice, so
//! that nothing outside of the loop is touched, and writes only once.
use super::super::analyse::Plan;
use super::*;

/// Operations for each number that is read: with more of them the memory is not what the loop waits for, and two threads are as good as one with two iterations. The attraction
/// of bodies has 6.5, and gained on a T4
const LIGHT: u32 = 8;
fn work(b: &[KS]) -> u32 {
    let mut n = 0;
    walk(b, &mut |_| {}, &mut |e| n += match &e.k {
        KX::Fun("min" | "max" | "abs" | "fabs" | "fmin" | "fmax" | "floor" | "ceil" | "trunc" | "fma", _) | KX::Cmp(..) | KX::Neg(_) | KX::Sel(..) => 1,
        KX::Fun("sqrt" | "sqrt!", _) | KX::Bin(BinOp::Div | BinOp::FloorDiv | BinOp::Mod, ..) => 5,
        KX::Fun(..) => 12,
        KX::Bin(..) => 1,
        _ => 0,
    });
    n
}

struct Two<'a> {
    k: &'a Kernel,
    p: &'a Plan,
    out: Kernel,
    plan: Plan,
    /// Variables that can be different for two iterations, and their second copy
    own: HashSet<Reg>,
    new: HashMap<Reg, Reg>,
    /// Is there a second iteration?
    two: Reg,
    /// The bounds of loops whose numbers are read once for both, and whether one of the others spoils it
    good: Vec<(E, E)>,
    bad: bool,
}
/// The kernel that calculates two iterations, what is known about it, and the bounds of its loops: with a few rounds there is nothing to gain
pub(super) type Pair = (Kernel, Plan, Vec<(E, E)>);
pub(super) fn find(k: &Kernel, p: &Plan) -> Option<Pair> {
    if std::env::var("CYPRA_PTX_PAIRS").is_ok_and(|v| v == "off") || k.axes.len() != 1 || k.stage != Stage::Loop || !k.sums.is_empty() || k.opt.races { return None; }
    let (mut simple, mut lists) = (true, false);
    walk(&k.body, &mut |s| simple &= match s {
        KS::Set(..) | KS::Fresh(_) | KS::Store(..) | KS::Aug(..) | KS::If(..) | KS::For { .. } => true,
        _ => false,
    }, &mut |e| lists |= matches!(e.k, KX::Elem(..)));
    if !simple || lists || !k.body.iter().any(loops_inside) { return None; }
    let (mut k1, mut p1) = (k.clone(), p.clone());
    k1.body = vec![];
    k1.body = lift(&k.body, &mut k1.regs, &mut p1);
    let (k, p) = (&k1, &p1);
    let own = varying(k, p);
    let mut t = Two { k, p, out: k.clone(), plan: p.clone(), own, new: HashMap::new(), two: 0, good: vec![], bad: false };
    let mut all: Vec<Reg> = t.own.iter().copied().collect();
    all.sort();
    for r in all { let (info, iv) = (k.regs[r].clone(), p.regs.get(r).copied().flatten()); let n = t.reg(info, iv); t.new.insert(r, n); }
    t.two = t.reg(RegInfo { t: KT::Bool, name: "two".into(), len: 0, single: true, table: None }, None);
    let body = t.both(&k.body, false);
    if t.good.is_empty() || t.bad { return None; }
    t.out.body = body;
    // not variables of the iteration: whoever starts it hands them over
    let first = k.axes[0].clone();
    t.out.axes = vec![first.clone(), Axis { reg: t.new[&first.reg], ..first.clone() }, Axis { reg: t.two, ..first }];
    Some((t.out, t.plan, t.good))
}
/// The names of the two parameters that come after the variable of the loop
pub(super) fn names(k: &Kernel) -> (Reg, Reg) { (k.axes[1].reg, k.axes[2].reg) }

/// Does its value depend on the iteration? Numbers in lists that the loop writes count as if they did
fn depends(e: &E, p: &Plan, own: &HashSet<Reg>) -> bool {
    let mut y = false;
    e.deep(&mut |x| y |= match &x.k { KX::Reg(r) => own.contains(r), KX::Load(b, ..) => p.writes[*b], _ => false });
    y
}
/// Variables that can be different for two iterations
fn varying(k: &Kernel, p: &Plan) -> HashSet<Reg> {
    let mut own: HashSet<Reg> = HashSet::from([k.axes[0].reg]);
    loop {
        let n = own.len();
        spread(&k.body, false, p, &mut own);
        if own.len() == n { return own; }
    }
}
/// Can one of these be different for two iterations?
pub(super) fn varies(k: &Kernel, p: &Plan, e: &[&E]) -> bool { let own = varying(k, p); e.iter().any(|e| depends(e, p, &own)) }
fn spread(b: &[KS], under: bool, p: &Plan, own: &mut HashSet<Reg>) {
    for s in b {
        match s {
            KS::Set(r, e) => if under || depends(e, p, own) { own.insert(*r); },
            KS::If(c, x, y) => { let u = under || depends(c, p, own); spread(x, u, p, own); spread(y, u, p, own); }
            KS::For { var, lo, hi, body, .. } => {
                let u = under || depends(lo, p, own) || depends(hi, p, own);
                if u { own.insert(*var); }
                spread(body, u, p, own);
            }
            _ => {}
        }
    }
}

/// The same expression with some parts exchanged. What the plan knows about places and calculations is found by their address, so the new ones get it, too
fn exchange(e: &E, p: &mut Plan, f: &mut dyn FnMut(&E) -> Option<E>) -> E {
    if let Some(x) = f(e) { return x; }
    let mut changed = false;
    let mut one = |x: &E, p: &mut Plan| { let y = exchange(x, p, f); changed |= !Rc::ptr_eq(x, &y); y };
    let k = match &e.k {
        KX::Bin(op, a, b) => KX::Bin(*op, one(a, p), one(b, p)),
        KX::Cmp(op, a, b) => KX::Cmp(*op, one(a, p), one(b, p)),
        KX::And(a, b) => KX::And(one(a, p), one(b, p)),
        KX::Or(a, b) => KX::Or(one(a, p), one(b, p)),
        KX::Not(a) => KX::Not(one(a, p)),
        KX::Neg(a) => KX::Neg(one(a, p)),
        KX::Inv(a) => KX::Inv(one(a, p)),
        KX::Num(a) => KX::Num(one(a, p)),
        KX::Elem(r, a) => KX::Elem(*r, one(a, p)),
        KX::Sel(a, b, c) => KX::Sel(one(a, p), one(b, p), one(c, p)),
        KX::Fun(f, v) => KX::Fun(f, v.iter().map(|x| one(x, p)).collect()),
        KX::Load(b, q, leaf) => {
            let new = Rc::new(Place { index: q.index.iter().map(|x| one(x, p)).collect(), dims: q.dims.iter().map(|x| one(x, p)).collect(), sp: q.sp });
            if changed { if let Some(v) = p.free.get(&at(q)).cloned() { p.free.insert(at(&new), v); } }
            KX::Load(*b, new, *leaf)
        }
        _ => return e.clone(),
    };
    if !changed { return e.clone(); }
    let new = ke(k, e.t, e.sp);
    if let Some(n) = p.near.get(&(Rc::as_ptr(e) as usize)).copied() { p.near.insert(Rc::as_ptr(&new) as usize, n); }
    new
}
fn exchange_place(q: &Rc<Place>, p: &mut Plan, f: &mut dyn FnMut(&E) -> Option<E>) -> Rc<Place> {
    let new = Rc::new(Place { index: q.index.iter().map(|x| exchange(x, p, f)).collect(), dims: q.dims.iter().map(|x| exchange(x, p, f)).collect(), sp: q.sp });
    if let Some(v) = p.free.get(&at(q)).cloned() { p.free.insert(at(&new), v); }
    new
}
fn exchange_all(b: &[KS], p: &mut Plan, f: &mut dyn FnMut(&E) -> Option<E>) -> Vec<KS> {
    b.iter().map(|s| match s {
        KS::Set(r, e) => KS::Set(*r, exchange(e, p, f)),
        KS::Store(b, q, leaf, e) => KS::Store(*b, exchange_place(q, p, f), *leaf, exchange(e, p, f)),
        KS::Aug(b, q, leaf, op, e) => KS::Aug(*b, exchange_place(q, p, f), *leaf, *op, exchange(e, p, f)),
        KS::If(c, x, y) => KS::If(exchange(c, p, f), exchange_all(x, p, f), exchange_all(y, p, f)),
        KS::For { var, lo, hi, step, body } => KS::For { var: *var, lo: exchange(lo, p, f), hi: exchange(hi, p, f), step: *step, body: exchange_all(body, p, f) },
        s => s.clone(),
    }).collect()
}
/// The same calculation, written twice?
fn same(a: &E, b: &E) -> bool {
    let all = |x: &[E], y: &[E]| x.len() == y.len() && x.iter().zip(y).all(|(a, b)| same(a, b));
    Rc::ptr_eq(a, b) || a.t == b.t && match (&a.k, &b.k) {
        (KX::Int(x), KX::Int(y)) => x == y,
        (KX::Reg(x), KX::Reg(y)) => x == y,
        (KX::Word(x), KX::Word(y)) | (KX::Len(x), KX::Len(y)) => x == y,
        (KX::Bin(o, x, y), KX::Bin(q, z, w)) => o == q && same(x, z) && same(y, w),
        (KX::Num(x), KX::Num(y)) => same(x, y),
        (KX::Load(b, p, i), KX::Load(c, q, j)) => b == c && i == j && all(&p.index, &q.index) && all(&p.dims, &q.dims),
        _ => false,
    }
}
/// What an innermost loop reads in every round gets a variable of its own, and is read once, however often it stands there; what is the same place in all rounds is read
/// before the loop, if there is a round at all. Lists that the loop writes are left alone.
fn lift(b: &[KS], regs: &mut Vec<RegInfo>, p: &mut Plan) -> Vec<KS> {
    let mut o = vec![];
    for s in b {
        match s {
            KS::If(c, x, y) => { let (x, y) = (lift(x, regs, p), lift(y, regs, p)); o.push(KS::If(c.clone(), x, y)); }
            KS::For { var, lo, hi, step, body } if body.iter().any(loops_inside) => { let body = lift(body, regs, p); o.push(KS::For { var: *var, lo: lo.clone(), hi: hi.clone(), step: *step, body }); }
            KS::For { var, lo, hi, step, body } => {
                let mut sets: HashSet<Reg> = HashSet::from([*var]);
                walk(body, &mut |s| if let KS::Set(r, _) = s { sets.insert(*r); }, &mut |_| {});
                let mut fixed: HashSet<Reg> = HashSet::from([*var]); // set in the loop, but only before they are used
                let (mut before, mut now, mut rest) = (vec![], vec![], body.clone());
                while !rest.is_empty() {
                    let e = match &rest[0] { KS::Set(_, e) | KS::If(e, ..) => e.clone(), _ => { now.push(rest.remove(0)); continue; } };
                    let mut found = None;
                    sure(&e, &mut |x| if found.is_none() {
                        let KX::Load(b, q, _) = &x.k else { return };
                        let mut good = !p.writes[*b];
                        q.index.iter().chain(&q.dims).for_each(|i| i.deep(&mut |y| good &= match &y.k { KX::Reg(r) => !sets.contains(r) || fixed.contains(r), KX::Load(..) | KX::Elem(..) => false, _ => true }));
                        if good { found = Some(x.clone()); }
                    });
                    let Some(x) = found else { now.push(rest.remove(0)); continue };
                    let KX::Load(_, q, _) = &x.k else { unreachable!("a load") };
                    let mut moves = false;
                    q.index.iter().chain(&q.dims).for_each(|i| i.deep(&mut |y| if let KX::Reg(r) = &y.k { moves |= sets.contains(r) }));
                    let r = regs.len();
                    regs.push(RegInfo { t: x.t, name: "read".into(), len: 0, single: true, table: None });
                    let iv = if x.t.is_int() { range(&x, &p.regs, p.wide) } else { None };
                    p.regs.resize(regs.len(), None);
                    p.regs[r] = iv;
                    if moves { sets.insert(r); fixed.insert(r); now.push(KS::Set(r, x.clone())); } else { before.push(KS::Set(r, x.clone())); }
                    rest = exchange_all(&rest, p, &mut |y| same(y, &x).then(|| ke(KX::Reg(r), y.t, y.sp)));
                }
                if !before.is_empty() {
                    let some = ke(KX::Cmp(if *step > 0 { CmpOp::Lt } else { CmpOp::Gt }, lo.clone(), hi.clone()), KT::Bool, lo.sp);
                    o.push(KS::If(some, before, vec![]));
                }
                o.push(KS::For { var: *var, lo: lo.clone(), hi: hi.clone(), step: *step, body: now });
            }
            s => o.push(s.clone()),
        }
    }
    o
}
/// The loads that happen whenever the expression is calculated, from the inside to the outside
fn sure(e: &E, f: &mut dyn FnMut(&E)) {
    match &e.k {
        KX::Load(_, p, _) => { p.index.iter().chain(&p.dims).for_each(|x| sure(x, f)); f(e); }
        KX::Sel(c, ..) => sure(c, f),
        KX::And(a, _) | KX::Or(a, _) => sure(a, f),
        _ => e.each(&mut |x| sure(x, f)),
    }
}

impl Two<'_> {
    fn reg(&mut self, info: RegInfo, iv: Option<Iv>) -> Reg {
        self.out.regs.push(info);
        self.plan.regs.resize(self.out.regs.len(), None);
        *self.plan.regs.last_mut().unwrap() = iv;
        self.out.regs.len() - 1
    }
    // ---- the second copy
    fn e(&mut self, e: &E) -> E {
        let new = &self.new;
        exchange(e, &mut self.plan, &mut |x| if let KX::Reg(r) = &x.k { new.get(r).map(|n| ke(KX::Reg(*n), x.t, x.sp)) } else { None })
    }
    fn place(&mut self, q: &Rc<Place>) -> Rc<Place> {
        let new = &self.new;
        exchange_place(q, &mut self.plan, &mut |x| if let KX::Reg(r) = &x.k { new.get(r).map(|n| ke(KX::Reg(*n), x.t, x.sp)) } else { None })
    }
    fn second(&mut self, b: &[KS]) -> Vec<KS> {
        b.iter().map(|s| match s {
            KS::Set(r, e) => KS::Set(self.new[r], self.e(e)),
            KS::Store(b, p, leaf, e) => KS::Store(*b, self.place(p), *leaf, self.e(e)),
            KS::Aug(b, p, leaf, op, e) => KS::Aug(*b, self.place(p), *leaf, *op, self.e(e)),
            KS::If(c, x, y) => KS::If(self.e(c), self.second(x), self.second(y)),
            KS::For { var, lo, hi, step, body } => KS::For { var: self.new[var], lo: self.e(lo), hi: self.e(hi), step: *step, body: self.second(body) },
            s => s.clone(),
        }).collect()
    }
    /// ... which only writes when there is a second iteration. Everything else it may always do
    fn guarded(&self, b: Vec<KS>) -> Vec<KS> {
        let two = |b: Vec<KS>, sp: Span| KS::If(ke(KX::Reg(self.two), KT::Bool, sp), b, vec![]);
        b.into_iter().map(|s| match s {
            KS::Store(_, ref p, ..) | KS::Aug(_, ref p, ..) => { let sp = p.sp; two(vec![s], sp) }
            KS::If(c, x, y) => KS::If(c, self.guarded(x), self.guarded(y)),
            KS::For { var, lo, hi, step, body } => KS::For { var, lo, hi, step, body: self.guarded(body) },
            s => s,
        }).collect()
    }
    // ---- both together
    fn both(&mut self, b: &[KS], inside: bool) -> Vec<KS> {
        let (mut o, mut i) = (vec![], 0);
        while i < b.len() {
            let s = &b[i];
            i += 1;
            match s {
                KS::Set(r, _) if !self.own.contains(r) => o.push(s.clone()),
                KS::Set(r, e) => {
                    let other = self.e(e);
                    o.push(s.clone());
                    o.push(KS::Set(self.new[r], other));
                }
                KS::Store(..) | KS::Aug(..) => {
                    // all that is written here in a row, then the same for the other one behind one question
                    let from = i - 1;
                    while i < b.len() && matches!(b[i], KS::Store(..) | KS::Aug(..)) { i += 1; }
                    o.extend(b[from..i].iter().cloned());
                    let other = self.second(&b[from..i]);
                    o.push(KS::If(ke(KX::Reg(self.two), KT::Bool, self.k.sp), other, vec![]));
                    self.bad |= inside;
                }
                KS::If(c, x, y) if !depends(c, self.p, &self.own) => { let (x, y) = (self.both(x, inside), self.both(y, inside)); o.push(KS::If(c.clone(), x, y)); }
                KS::For { var, lo, hi, step, body } if !self.own.contains(var) => {
                    let (l, h) = (range(lo, &self.p.regs, self.p.wide), range(hi, &self.p.regs, self.p.wide));
                    let long = !matches!((l, h), (Some(l), Some(h)) if short(l, h, *step).is_some_and(|n| n < 64));
                    if long && !body.iter().any(loops_inside) { self.judge(body, lo, hi); }
                    let body = self.both(body, true);
                    o.push(KS::For { var: *var, lo: lo.clone(), hi: hi.clone(), step: *step, body });
                }
                KS::Fresh(_) => {}
                s => {
                    self.bad |= loops_inside(s);
                    // without a second iteration the first one runs twice, and the second time it must not find what the first time has written
                    let (mut writes, mut reads) = (false, false);
                    walk(std::slice::from_ref(s), &mut |x| writes |= matches!(x, KS::Store(..) | KS::Aug(..)), &mut |e| if let KX::Load(b, ..) = e.k { reads |= self.p.writes[b] });
                    self.bad |= writes && reads;
                    o.push(s.clone());
                    let other = self.second(std::slice::from_ref(s));
                    o.extend(self.guarded(other));
                }
            }
        }
        o
    }
    /// Is this innermost loop one that waits for its numbers, and are all of them the same for both?
    fn judge(&mut self, body: &[KS], lo: &E, hi: &E) {
        let (mut all, mut same) = (0, 0);
        let mut seen: HashSet<(usize, usize)> = HashSet::new();
        walk(body, &mut |_| {}, &mut |e| if let KX::Load(b, p, leaf) = &e.k {
            if !seen.insert((at(p), *leaf)) { return; }
            all += 1;
            same += (!self.p.writes[*b] && !p.index.iter().chain(&p.dims).any(|x| depends(x, self.p, &self.own))) as u32;
        });
        if all == 0 { return; }
        // how many rounds it has is known before the iteration begins
        let mut outside = true;
        for e in [lo, hi] { e.deep(&mut |x| outside &= !matches!(x.k, KX::Reg(_) | KX::Load(..) | KX::Elem(..))); }
        if same == all && outside && work(body) <= LIGHT * all { self.good.push((lo.clone(), hi.clone())); } else { self.bad = true; }
    }
}
