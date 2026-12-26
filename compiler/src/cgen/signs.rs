//! Floats that are never negative, such as sums of squares: `sqrt` of one needs no test. NaN may occur, also as a root in Python; so may
//! -0.0, whose root is -0.0.
use super::exprs::const_val;
use super::stmts::deep;
use super::*;
use crate::ast::BinOp;

impl Gen<'_> {
    /// The float variables of the function that no statement gives a negative value. They start with 0.
    /// The second set: those that are never -0.0 either.
    pub fn unsigned_locals(&self, b: &Body) -> (HashSet<LocalId>, HashSet<LocalId>) {
        // where variables get a value; None: any value
        let sets: std::cell::RefCell<Vec<(LocalId, Option<*const TE>)>> = Default::default();
        let mut roots = false;
        deep(
            &b.stmts,
            &mut |e| match &e.k {
                TX::Walrus(l, v) => sets.borrow_mut().push((*l, Some(&**v))),
                TX::CallExtern(i, _) => roots |= self.root(*i),
                TX::Bin(BinOp::Pow, _, b) => roots |= matches!(b.k, TX::Float(v) if v == 0.5),
                _ => {}
            },
            &mut |s| {
                let add = |l: LocalId, v: Option<*const TE>| sets.borrow_mut().push((l, v));
                match &s.k {
                    SX::Set(TE { k: TX::Local(l), .. }, v) => add(*l, Some(v)),
                    SX::Aug(TE { k: TX::Local(l), .. }, op, v) => add(*l, matches!(op, BinOp::Add | BinOp::Mul).then_some(v)),
                    SX::For(srcs, ..) => srcs.iter().flat_map(|s| &s.vars).for_each(|v| add(*v, None)),
                    SX::ParFor { var, reductions, .. } => reductions.iter().map(|r| &r.0).chain([var]).for_each(|v| add(*v, None)),
                    SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|v| add(v, None)),
                    _ => {}
                }
            },
        );
        if !roots {
            return Default::default();
        }
        let sets = sets.into_inner();
        let mut good: HashSet<LocalId> = (0..b.locals.len() as LocalId).filter(|l| !b.params.contains(l) && b.locals[*l as usize].store == Store::Plain && self.c.t.is_float(b.locals[*l as usize].ty)).collect();
        // what remains when no variable can be taken away any more is true from statement to statement
        let settle = |good: &mut HashSet<LocalId>, fits: &dyn Fn(&TE, &HashSet<LocalId>) -> bool| loop {
            // SAFETY: the pointers refer into `b`
            let bad: Vec<LocalId> = sets.iter().filter(|(l, v)| good.contains(l) && !v.is_some_and(|v| fits(unsafe { &*v }, good))).map(|s| s.0).collect();
            if bad.is_empty() {
                break;
            }
            bad.iter().for_each(|l| {
                good.remove(l);
            });
        };
        settle(&mut good, &|e, g| self.unsigned(e, g));
        let mut plain = good.clone();
        settle(&mut plain, &|e, p| self.never_minus_zero(e, &good, p));
        (good, plain)
    }

    /// Is this float, which is never negative, not -0.0 either? `plain`: variables that never are
    pub fn never_minus_zero(&self, e: &TE, good: &HashSet<LocalId>, plain: &HashSet<LocalId>) -> bool {
        if !self.c.t.is_float(e.ty) {
            return true;
        }
        let is = |x: &TE| self.never_minus_zero(x, good, plain);
        match &e.k {
            TX::Float(v) => v.is_sign_positive(),
            TX::Local(l) => plain.contains(l),
            TX::Num(x) => is(x),
            TX::Bin(BinOp::Mul, a, b) if self.twins(a, b) => true,
            // -0.0 is the sum of two of them only
            TX::Bin(BinOp::Add, a, b) => self.unsigned(a, good) && self.unsigned(b, good) && (is(a) || is(b)),
            TX::Bin(BinOp::Mul | BinOp::Div, a, b) => self.unsigned(a, good) && self.unsigned(b, good) && is(a) && is(b),
            TX::Bin(BinOp::Pow, _, b) => const_val(b) == Some(2) || matches!(b.k, TX::Float(v) if v == 2.0 || v == 0.5),
            TX::Op("abs", _) => true,
            TX::Cond(_, a, b) => is(a) && is(b),
            TX::CallExtern(i, _) => matches!(self.math_name(*i), Some("fabs" | "exp" | "cosh" | "hypot")),
            _ => false,
        }
    }

    fn root(&self, i: u32) -> bool {
        self.math_name(i) == Some("sqrt")
    }
    pub fn math_name(&self, i: u32) -> Option<&str> {
        let d = &self.c.externs[i as usize].def;
        d.ext.as_ref().is_some_and(|x| x.header.as_deref() == Some("math.h")).then_some(d.name.as_str())
    }

    /// Is this float never negative? `good`: variables that never are
    pub fn unsigned(&self, e: &TE, good: &HashSet<LocalId>) -> bool {
        let float = |t: Ty| self.c.t.is_float(t);
        if !float(e.ty) {
            return self.nonneg(e);
        }
        match &e.k {
            TX::Float(v) => *v >= 0.0,
            TX::Local(l) => good.contains(l),
            TX::Num(x) => self.unsigned(x, good),
            TX::Bin(BinOp::Mul, a, b) if self.twins(a, b) => true,
            TX::Bin(BinOp::Add | BinOp::Mul | BinOp::Div, a, b) => self.unsigned(a, good) && self.unsigned(b, good),
            TX::Bin(BinOp::Pow, _, b) => const_val(b) == Some(2) || matches!(b.k, TX::Float(v) if v == 2.0 || v == 0.5),
            TX::Op("abs", _) => true,
            TX::Op("min2" | "max2", v) => v.iter().all(|x| self.unsigned(x, good)),
            TX::Cond(_, a, b) => self.unsigned(a, good) && self.unsigned(b, good),
            TX::CallExtern(i, _) => matches!(self.math_name(*i), Some("sqrt" | "fabs" | "exp" | "cosh" | "hypot")),
            _ => false,
        }
    }

    /// Two expressions that have the same value because they are the same, and nothing happens between them
    fn twins(&self, a: &TE, b: &TE) -> bool {
        self.eff(a) < 2 && self.eff(b) < 2 && self.c.t.sh(a.ty) == self.c.t.sh(b.ty)
            && match (&a.k, &b.k) {
                (TX::Local(x), TX::Local(y)) => x == y,
                (TX::Global { id: x, .. }, TX::Global { id: y, .. }) => x == y,
                (TX::Int(x), TX::Int(y)) => x == y,
                (TX::Field(x, i, _), TX::Field(y, j, _)) => i == j && self.twins(x, y),
                (TX::TupleGet(x, i), TX::TupleGet(y, j)) => i == j && self.twins(x, y),
                (TX::Index(x, i), TX::Index(y, j)) => self.twins(x, y) && self.twins(i, j),
                (TX::Bin(o, x, i), TX::Bin(p, y, j)) => o == p && self.twins(x, y) && self.twins(i, j),
                (TX::Neg(x), TX::Neg(y)) | (TX::Num(x), TX::Num(y)) => self.twins(x, y),
                _ => false,
            }
    }
}
