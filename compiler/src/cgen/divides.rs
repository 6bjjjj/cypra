//! `a % b == 0`: does b divide a? The answer needs no remainder. The quotient of two whole numbers below 2^31 in a float is a whole number exactly
//! when b divides a: the next possible quotient is at least 1 / b away, much more than rounding can move it. A division of floats takes the
//! processor less time than one of integers, and it can do several at once. The sign does not matter either: Python's remainder and that of the
//! processor are 0 for the same numbers.
use super::exprs::const_val;
use super::stmts::{deep, Counter};
use super::*;
use crate::ast::{BinOp, CmpOp};

impl Gen<'_> {
    /// `a % b == 0`, `0 != a % b`, or `a % b` as a condition: the remainder, a, b, and whether it has to be 0
    fn division_test<'a>(&self, e: &'a TE) -> Option<(&'a TE, &'a TE, &'a TE, bool)> {
        let (mut m, zero): (&TE, bool) = match &e.k {
            TX::Cmp(op @ (CmpOp::Eq | CmpOp::Ne), x, y) if const_val(y) == Some(0) => (&**x, *op == CmpOp::Eq),
            TX::Cmp(op @ (CmpOp::Eq | CmpOp::Ne), x, y) if const_val(x) == Some(0) => (&**y, *op == CmpOp::Eq),
            TX::Truthy(x) => (&**x, false),
            _ => return None,
        };
        while let TX::Num(x) = &m.k {
            match (self.c.t.k(x.ty), self.c.t.k(m.ty)) {
                (TyK::Int(k), TyK::Int(to)) if k.fits_in(*to) => m = x,
                _ => return None,
            }
        }
        let TX::Bin(BinOp::Mod, a, b) = &m.k else { return None };
        let int = matches!(self.c.t.k(m.ty), TyK::Int(k) if *k != IntK::U64);
        // a constant, and a divisor that stays the same in a loop (steady.rs), need no division at all
        (int && const_val(b).is_none() && self.inverse(b).is_none() && self.wraps(m) == 0).then_some((m, a, b, zero))
    }
    /// The C code of such a condition
    pub fn divides(&mut self, e: &TE) -> Option<String> {
        if self.sites.check || self.f.loose.is_some() {
            return None;
        }
        let (m, a, b, zero) = self.division_test(e)?;
        let (sure, near, loc) = (self.not_zero(b), self.near(a, b), self.loc(m.sp));
        let r = self.seq(&[a, b], |_, x| match (sure, near) {
            (true, true) => format!("bg_divides({}, {})", x[1], x[0]),
            (true, false) => format!("bg_divides_any({}, {})", x[1], x[0]),
            _ => format!("bg_divides_or({}, {}, {loc})", x[1], x[0]),
        });
        Some(if zero { r } else { format!("(!{r})") })
    }
    /// Can this condition neither fail nor change anything, when its two numbers cannot? For sums.rs
    pub fn divides_calmly<'a>(&self, e: &'a TE) -> Option<(&'a TE, &'a TE)> {
        self.division_test(e).filter(|t| self.not_zero(t.2)).map(|t| (t.1, t.2))
    }
    fn not_zero(&self, b: &TE) -> bool {
        self.span_of(b).is_some_and(|x| x.0 > 0 || x.1 < 0)
    }
    fn near(&self, a: &TE, b: &TE) -> bool {
        self.bits(a) <= 31 && self.bits(b) <= 31
    }

    /// Variables that such conditions in a loop depend on, which the loop leaves alone or counts with, and the C code of the test that all of
    /// them stay below 2^31. The loop can be written with `bg_divides` alone then, which the C compiler makes vectors of.
    pub fn near_vars(&mut self, srcs: &[LoopSrc], counters: &[Option<Counter>], b: &[TS]) -> (Vec<LocalId>, String) {
        let (mut vars, mut test) = (vec![], String::new());
        let found = std::cell::RefCell::new(vec![]);
        deep(b, &mut |e| if let Some((x, y)) = self.divides_calmly(e) {
            for z in [x, y] {
                stmts::each_expr(z, &mut |e| if let TX::Local(l) = e.k { found.borrow_mut().push(l) });
            }
        }, &mut |_| {});
        for l in found.into_inner() {
            let x = &self.f.locals[l as usize];
            if vars.contains(&l) || x.bits <= 31 || self.c.t.sh(x.ty) != INT || x.store != Store::Plain || self.f.esc.contains(&l) || self.f.loop_sets.contains(&l) {
                continue;
            }
            let ends = match srcs.iter().zip(counters).find(|(s, _)| s.vars.contains(&l)) {
                Some((s, Some(c))) if s.kind == Src::Range => vec![c.lo.clone(), c.hi.clone()],
                Some(_) => continue,
                None => vec![self.var(l)],
            };
            ends.iter().for_each(|x| test += &format!(" && BG_NEAR({x})"));
            vars.push(l);
        }
        (vars, test)
    }
    /// Runs `f` while these variables are known to be below 2^31
    pub fn with_near(&mut self, vars: &[LocalId], f: impl FnOnce(&mut Self)) {
        let old: Vec<u32> = vars.iter().map(|l| std::mem::replace(&mut self.f.locals[*l as usize].bits, 31)).collect();
        f(self);
        for (l, b) in vars.iter().zip(old) {
            self.f.locals[*l as usize].bits = b;
        }
    }
}
