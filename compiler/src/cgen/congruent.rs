//! Random numbers of the old kind, `seed = (seed * A + C) % M` with constants: every value waits for the one before it (a product, the product that
//! replaces the division, and one more: 16 to 21 cycles), however little work it is. The value i steps later is (A^i * seed + C_i) % M, too, so
//! up to 64 of them are computed side by side, which makes 2 cycles each, and the statement takes the next one from a table (BgRing in gen.h).
//!
//! Nothing has to be proved about the rest of the program: the table holds pairs of a value and its successor, and a pair is only taken when its
//! first half is the value that the variable has now. Whatever else changes the variable, the statement as it stands follows.
//! The table is beside the variable: on the stack of a function that has the statement in a loop, static for variables of modules and fields of objects.
use super::exprs::const_val;
use super::*;
use crate::ast::BinOp;

/// Products of two values below it, and a sum, are exact in a f64, with some bits to spare for the quotient.
const MOST: i128 = 1 << 24;
const ROOM: usize = 64;

impl Gen<'_> {
    /// The same place: a variable, or a field of the object in one
    fn same_place(&self, a: &TE, b: &TE) -> bool {
        match (&a.k, &b.k) {
            (TX::Local(x), TX::Local(y)) => x == y,
            (TX::Global { id: x, .. }, TX::Global { id: y, checked: false }) => x == y,
            (TX::Field(x, i, _), TX::Field(y, j, _)) => i == j && matches!(x.k, TX::Local(_)) && self.same_place(x, y),
            _ => false,
        }
    }
    /// `e` without conversions between whole numbers, if all types on the way hold 0 to `most`
    fn holding<'t>(&self, mut e: &'t TE, most: i128) -> Option<&'t TE> {
        loop {
            match self.k(e.ty) {
                TyK::Int(k) if k.range().1 >= most => {}
                _ => return None,
            }
            match &e.k {
                TX::Num(x) => e = x,
                _ => return Some(e),
            }
        }
    }
    /// A, C and M of `p = (p * A + C) % M`
    fn congruence(&self, p: &TE, v: &TE) -> Option<(i128, i128, i128)> {
        let last = |mut e: &TE| -> Option<i128> {
            while let TX::Num(x) = &e.k {
                e = x;
            }
            if let TX::Bin(BinOp::Mod, _, m) = &e.k { const_val(m) } else { None }
        };
        let m = last(v).filter(|m| (3..=MOST).contains(m) && m & (m - 1) != 0)?;
        let TX::Bin(_, sum, _) = &self.holding(v, m - 1)?.k else { return None };
        let parts = |e: &TE, op: BinOp| -> Option<(bool, i128)> {
            let mut e = e;
            while let TX::Num(x) = &e.k {
                e = x;
            }
            let TX::Bin(o, a, b) = &e.k else { return None };
            if *o != op {
                return None;
            }
            const_val(b).map(|c| (true, c)).or_else(|| const_val(a).map(|c| (false, c))).filter(|x| (0..1 << 40).contains(&x.1))
        };
        let (c, left) = match parts(sum, BinOp::Add) {
            Some((first, c)) => (c, Some(first)),
            None => (0, None),
        };
        let mut product: &TE = sum;
        if let Some(first) = left {
            // the largest sum is known when the factor is: looked at below
            while let TX::Num(x) = &product.k {
                product = x;
            }
            let TX::Bin(_, a, b) = &product.k else { return None };
            product = if first { a } else { b };
        }
        let (first, a) = parts(product, BinOp::Mul)?;
        let most = (m - 1) * a + c;
        if a < 2 {
            return None;
        }
        self.holding(sum, most)?;
        let TX::Bin(_, x, y) = &self.holding(product, most)?.k else { return None };
        let old = self.holding(if first { x } else { y }, m - 1)?;
        (self.same_place(p, old) && matches!(self.k(p.ty), TyK::Int(k) if k.range().1 >= m - 1)).then_some((a, c, m))
    }

    /// The table of half a kilobyte would be there once for each level: the stack would be full much earlier.
    fn calls_itself(&self) -> bool {
        let Some(b) = self.f.body_now else { return false };
        let (me, mut found) = (self.canon_of(self.f.inst), false);
        super::stmts::deep(unsafe { &*b }, &mut |e| found |= matches!(&e.k, TX::Call(c, _) if self.canon_of(*c) == me), &mut |_| {});
        found
    }
    /// Writes `p = v` if it is such a statement and may come again and again.
    pub fn set_congruent(&mut self, o: &mut String, p: &TE, v: &TE) -> bool {
        if self.f.loose.is_some() || self.f.card || self.opt.trace {
            return false;
        }
        let Some((a, c, m)) = self.congruence(p, v) else { return false };
        let (a, c) = (a % m, c % m);
        if a < 2 {
            return false;
        }
        let place = self.place(p);
        if !place.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '>' | '.')) {
            return false;
        }
        let own = match p.k {
            TX::Local(l) => {
                if self.f.gen || self.f.loops.is_empty() || self.calls_itself() || place != format!("v{l}") {
                    return false;
                }
                true
            }
            TX::Global { id, .. } => {
                let own = self.f.own_globals.contains(&id);
                if own && (self.f.gen || self.f.loops.is_empty()) || self.c.globals[id as usize].needs_flag {
                    return false;
                }
                own
            }
            _ => false,
        };
        let key = format!("{a}_{c}_{m}");
        if !self.data.contains(&format!(" BA_{key}[")) {
            let (mut x, mut y, mut xs, mut ys) = (a, c, vec![], vec![]);
            for _ in 0..ROOM {
                xs.push(x.to_string());
                ys.push(y.to_string());
                (x, y) = (x * a % m, (y * a + c) % m);
            }
            writeln!(self.data, "static const f64 BA_{key}[] = {{ {} }};\nstatic const f64 BC_{key}[] = {{ {} }};", xs.join(", "), ys.join(", ")).unwrap();
        }
        let ring = match &p.k {
            TX::Field(b, i, _) => format!("ring_{}_{i}_{key}", b.ty.0),
            _ => format!("ring_{place}_{key}"),
        };
        if own {
            if !self.f.memory.contains(&format!(" {ring};")) {
                writeln!(self.f.memory, "  BgRing {ring}; bg_ring_new(&{ring});").unwrap();
            }
        } else if !self.data.contains(&format!(" {ring} =")) {
            writeln!(self.data, "static CY_UNUSED BgRing {ring} = BG_RING_STATIC;").unwrap();
        }
        let (x, ct, t) = (self.ex(v), self.cty(p.ty), self.tmp());
        let f = if own { "bg_ring_next" } else { "BG_RING_SHARED" };
        writeln!(o, "{{ const i64 {t} = {f}(&{ring}, (u64)(i64){place}, {m}, BA_{key}, BC_{key}); if (CY_LIKELY({t} >= 0)) {place} = ({ct}){t}; else {place} = {x}; }}").unwrap();
        true
    }
}
