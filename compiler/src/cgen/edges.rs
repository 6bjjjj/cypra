//! Loops that wrap around at the edge of a grid: `left, right = (x + w - 1) % w, (x + 1) % w`.
//!
//! Only the first and the last rounds wrap. In all rounds between them the remainder is `x - 1` and `x + 1`, the elements lie side by side in memory, and the
//! C compiler calculates many of them at once. So such a loop is written with a middle of its own: the rounds before it, the middle, the rounds behind it, in
//! the same order as before. Which rounds belong to the middle is found when the program runs.
//!
//! In the middle `a and b` calculates both sides, because a jump would keep the elements apart. That is allowed when `b` only calculates and reads elements
//! whose place cannot have been proved by means of `a`: in `i < n and xs[i] > 0` the second side has to wait for the first one.
//!
//! CYPRA_LANES=off switches this off as well.
use super::stmts::{deep, each_expr};
use super::*;
use crate::ast::BinOp;

/// Loops with fewer rounds stay as they are.
const ROUNDS: u64 = 16;
/// Tree nodes of the body of a loop that may be written twice
const MOST: usize = 600;

/// While the middle of a loop is written: its variable, and the variables that may be the size of the grid
pub struct Middle {
    v: LocalId,
    sizes: HashSet<LocalId>,
}

/// The variables in `e`, without those that only choose an element of a list: what a list holds says nothing about them.
fn known(e: &TE, set: &mut HashSet<LocalId>) {
    match &e.k {
        TX::Index(..) => {}
        TX::Local(l) => { set.insert(*l); }
        _ => stmts::walk_expr(e, &mut |x| known(x, set), &mut |_| {}),
    }
}

impl Gen<'_> {
    /// c when `x` is `v + c`, `v + w + c` or `v - w + c`: then x % w is v + c in every round in which 0 <= v + c < w.
    fn shifted_by(x: &TE, w: LocalId, v: LocalId) -> Option<i64> {
        fn terms(e: &TE, sign: i64, w: LocalId, v: LocalId, sum: &mut (i64, i64, i64)) -> bool {
            match &e.k {
                TX::Int(n) => i32::try_from(*n).is_ok_and(|n| { sum.2 += sign * n as i64; true }),
                TX::Local(l) if *l == v => { sum.0 += sign; true }
                TX::Local(l) if *l == w => { sum.1 += sign; true }
                TX::Bin(BinOp::Add, a, b) => terms(a, sign, w, v, sum) && terms(b, sign, w, v, sum),
                TX::Bin(BinOp::Sub, a, b) => terms(a, sign, w, v, sum) && terms(b, -sign, w, v, sum),
                _ => false,
            }
        }
        let mut sum = (0, 0, 0);
        (terms(x, 1, w, v, &mut sum) && sum.0 == 1 && (-1..=1).contains(&sum.1) && sum.2.abs() < 1 << 32).then_some(sum.2)
    }
    /// The remainder x % w in the middle of a loop, see above
    pub(super) fn in_the_middle(&mut self, x: &TE, w: &TE) -> Option<String> {
        let TX::Local(size) = w.k else { return None };
        let v = self.f.middle.as_ref().filter(|m| m.sizes.contains(&size))?.v;
        let c = Self::shifted_by(x, size, v)?;
        Some(format!("({} + {c}LL)", self.var(v)))
    }

    /// Writes the loop with the counter and the limit in the C condition `cond` with a middle of its own. False: nothing in it wraps around.
    pub(super) fn wrapped_loop(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], steps: &[String], pre: &str, b: &[TS], els: &[TS]) -> bool {
        let ([s], [cond], true) = (srcs, conds, els.is_empty() && !self.f.gen && !self.f.lane && self.f.middle.is_none()) else { return false };
        let (Some(v), Some((at, end))) = (self.counting(s), cond.split_once(" < ")) else { return false };
        if cond.contains(['?', '(']) || std::env::var("CYPRA_LANES").is_ok_and(|x| x == "off") { return false; }
        // only statements that go on to the next one
        let (plain, nodes) = (std::cell::Cell::new(true), std::cell::Cell::new(0));
        let set = std::cell::RefCell::new(HashSet::new());
        deep(b, &mut |_| nodes.set(nodes.get() + 1), &mut |s| match &s.k {
            SX::Set(p, _) | SX::Aug(p, ..) => {
                let mut p = p;
                while let TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) = &p.k { p = b; }
                match &p.k {
                    TX::Local(l) => { set.borrow_mut().insert(*l); }
                    TX::Tuple(v) => v.iter().for_each(|x| if let TX::Local(l) = x.k { set.borrow_mut().insert(l); }),
                    TX::Index(..) => {}
                    _ => plain.set(false),
                }
            }
            SX::If(..) | SX::Expr(_) | SX::Block(_) => {}
            _ => plain.set(false),
        });
        let set = set.into_inner();
        if !plain.get() || nodes.get() > MOST || set.contains(&v) { return false; }
        let mut wraps: Vec<(LocalId, i64)> = vec![];
        deep(b, &mut |e| if let TX::Bin(BinOp::Mod, x, w) = &e.k {
            if let (TX::Local(size), TyK::Int(IntK::I64)) = (&w.k, self.c.t.k(e.ty)) {
                if let (false, Some(c)) = (set.contains(size) || *size == v, Self::shifted_by(x, *size, v)) { wraps.push((*size, c)); }
            }
        }, &mut |_| {});
        wraps.sort();
        wraps.dedup();
        if wraps.is_empty() { return false; }
        let n = self.id();
        let mut sizes: Vec<LocalId> = wraps.iter().map(|x| x.0).collect();
        sizes.dedup();
        let good: String = sizes.iter().map(|w| format!(" && {0} > 0 && {0} < (1LL << 60)", self.var(*w))).collect();
        writeln!(o, "{{ i64 a{n} = {at}, b{n} = {at};\nif ({at} < {end} && (u64){end} - (u64){at} >= {ROUNDS}{good}) {{\nb{n} = {end};").unwrap();
        for (w, c) in &wraps {
            writeln!(o, "if (a{n} < {0}LL) a{n} = {0}LL;\nif (b{n} > {1} - {c}LL) b{n} = {1} - {c}LL;", -c, self.var(*w)).unwrap();
        }
        writeln!(o, "if (b{n} <= a{n}) a{n} = b{n} = {at};\n}}\nfor (int p{n} = 0; p{n} < 2; p{n}++) {{\nconst i64 e{n} = p{n} ? {end} : a{n};").unwrap();
        let step = steps.join(", ");
        self.loop_with(o, &format!("for (; {at} < e{n}; {step})"), pre, b, &[]);
        writeln!(o, "if (p{n}) break;").unwrap();
        self.f.middle = Some(Middle { v, sizes: sizes.into_iter().collect() });
        self.loop_with(o, &format!("for (; {at} < b{n}; {step})"), pre, b, &[]);
        self.f.middle = None;
        o.push_str("}\n}\n");
        true
    }

    /// May the second side of `a and b` or `a or b` be calculated without asking the first one? `text`: its C code
    pub(super) fn both_sides(&self, a: &TE, b: &TE, text: &str) -> bool {
        self.only_numbers_in(a) && self.only_numbers_in(b) && self.lane_text(text) && {
            let (mut asked, mut used) = (HashSet::new(), HashSet::new());
            known(a, &mut asked);
            each_index(b, &mut |i| known(i, &mut used));
            // a side without elements of lists only calculates
            used.is_empty() || self.behind(&mut asked).zip(self.behind(&mut used)).is_some_and(|(x, y)| asked.is_disjoint(&used) && !(x && y))
        }
    }
    /// Adds the variables from which these got their values. Whether one of them comes from outside of the statements that are written now.
    fn behind(&self, set: &mut HashSet<LocalId>) -> Option<bool> {
        // SAFETY: see `whole`
        let whole = unsafe { &*self.f.body_now? };
        let mut own = HashSet::new();
        loop {
            let n = set.len();
            let all = std::cell::RefCell::new((&mut *set, &mut own));
            deep(whole, &mut |_| {}, &mut |s| {
                let (set, own) = &mut *all.borrow_mut();
                let mut from = |l: LocalId, e: &[&TE]| if set.contains(&l) { own.insert(l); e.iter().for_each(|e| known(e, set)); };
                match &s.k {
                    SX::Set(p, e) | SX::Aug(p, _, e) => {
                        let mut p = p;
                        while let TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) = &p.k { p = b; }
                        match &p.k {
                            TX::Local(l) => from(*l, &[e]),
                            TX::Tuple(v) => v.iter().for_each(|x| if let TX::Local(l) = x.k { from(l, &[e]) }),
                            _ => {}
                        }
                    }
                    SX::For(srcs, ..) => for s in srcs { for l in &s.vars { from(*l, &s.e.iter().collect::<Vec<_>>()) } },
                    _ => {}
                }
            });
            if set.len() == n { break; }
        }
        Some(set.iter().any(|l| !own.contains(l)))
    }
    /// Only numbers and what is calculated from them, without elements of lists, whose place a condition may protect
    pub(super) fn only_calculates(&self, e: &TE) -> bool {
        let mut reads = false;
        each_expr(e, &mut |x| reads |= matches!(x.k, TX::Index(..)));
        !reads && self.only_numbers_in(e)
    }
    /// Only numbers, comparisons and elements of lists: nothing that asks whether a value is there
    fn only_numbers_in(&self, e: &TE) -> bool {
        let number = |t: Ty| matches!(self.c.t.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool);
        number(e.ty) && match &e.k {
            TX::Local(_) | TX::Int(_) | TX::Float(_) | TX::Bool(_) => true,
            TX::Num(x) | TX::Not(x) | TX::Neg(x) => self.only_numbers_in(x),
            TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::And(a, b) | TX::Or(a, b) => self.only_numbers_in(a) && self.only_numbers_in(b),
            TX::Index(_, i) => matches!(depend::root(e), Some((_, true))) && depend::numbers(i).into_iter().all(|x| self.only_numbers_in(x)),
            _ => false,
        }
    }
}
/// `f` for the numbers of every index in `e`, also of those inside of an index
fn each_index(e: &TE, f: &mut dyn FnMut(&TE)) {
    each_expr(e, &mut |x| if let TX::Index(_, i) = &x.k { depend::numbers(i).into_iter().for_each(&mut *f) });
}
