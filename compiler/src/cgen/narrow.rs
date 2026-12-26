//! Blocks (blocks.rs) in which an `int` takes 32 bits. Natural code writes `total += int(b) * w` with numbers that are small, but an `int` has 64
//! bits, and twice or four times as many numbers of 32 bits fit into a vector. When every whole number that a round computes is known to be small,
//! from the types of the lists, from masks, or from a test of the variables in front of the block, it does not matter in which width the C
//! compiler computes it, so all of them get 32 bits. A sum is collected in 32 bits for a few rounds and then added to its variable.
//!
//! Only places in lists stay as they are: `wide` is set while an index is written.
use super::blocks::{Scan, Var};
use super::*;
use crate::ast::BinOp;

/// A block that adds something up has at most 2**ROUNDS rounds.
pub const ROUNDS: u32 = 8;

/// What a round computes with whole numbers
#[derive(Default)]
pub struct Small<'a> {
    /// Every whole number (`int`) outside of indices
    nodes: Vec<&'a TE>,
    /// Counters of the loop, and variables that it does not change: tested in front of the block when they may be large
    pub tested: Vec<LocalId>,
    /// Their magnitude is less than 2**most then.
    pub most: u32,
    /// Variables that get a copy of 32 bits
    pub copies: HashSet<LocalId>,
    /// Variables in indices
    wide: HashSet<LocalId>,
    /// Is there more than copying?
    math: bool,
    /// The variables of the loop
    vars: Vec<LocalId>,
    /// Conversions to smaller numbers that may fail
    pub convs: Vec<&'a TE>,
}

impl Gen<'_> {
    /// Are whole numbers written with 32 bits now?
    pub fn is_narrow(&self) -> bool {
        self.f.loose.as_ref().is_some_and(|l| l.small.is_some() && !l.wide)
    }
    /// Runs `f` for a place in a list, where numbers have their full width.
    pub fn in_full<T>(&mut self, f: impl FnOnce(&mut Self) -> T) -> T {
        let old = self.f.loose.as_mut().map(|l| std::mem::replace(&mut l.wide, true));
        let r = f(self);
        if let (Some(l), Some(old)) = (self.f.loose.as_mut(), old) {
            l.wide = old;
        }
        r
    }
    /// The name of a variable, if it has another one with 32 bits
    pub fn narrow_var(&self, l: LocalId) -> Option<String> {
        if !self.is_narrow() || self.k(self.f.locals[l as usize].ty) != TyK::Int(IntK::I64) {
            return None;
        }
        let small = self.f.loose.as_ref()?.small.as_ref()?;
        Some(if small.contains(&l) { format!("v{l}n") } else { format!("((i32)v{l})") })
    }

    /// Finds the whole numbers of the loop `b`, when they can have 32 bits. The variables that are tested get their new sizes in `f.locals`.
    pub(super) fn small_numbers<'a>(&mut self, sc: &Scan<'a>, b: &'a [TS], vars: &[Var], counting: &[LocalId]) -> Option<Small<'a>> {
        // elements, fields and globals whose magnitude would have to be watched
        if off("narrow") || !sc.places.is_empty() || !sc.changes.is_empty() {
            return None;
        }
        let mut s = Small { vars: vars.iter().filter_map(|v| if let Var::Local(l) = v { Some(*l) } else { None }).collect(), ..Small::default() };
        for (v, op) in &sc.mask_ops {
            if *op == BinOp::And || sc.mask_ops.iter().any(|(w, o)| w == v && o != op) {
                return None;
            }
        }
        let highs: Vec<Var> = sc.chains.iter().map(|c| Var::Local(c.0)).collect();
        let sets: HashSet<LocalId> = highs.iter().chain(sc.sums.iter().map(|x| &x.0)).chain(&sc.masks).chain(sc.temps.iter().map(|x| &x.0)).filter_map(|v| if let Var::Local(l) = v { Some(*l) } else { None }).collect();
        if sets.len() < highs.iter().copied().chain(sc.sums.iter().map(|x| x.0)).chain(sc.masks.iter().copied()).chain(sc.temps.iter().map(|x| x.0)).collect::<HashSet<Var>>().len() {
            return None; // a global variable
        }
        let ok = self.small_block(&mut s, sc, b, vars, counting);
        // only counted, by a condition on numbers of 64 bits: the answers for four of them would have to be put together first
        let of_64 = |t: Ty| matches!(self.k(t), TyK::Int(IntK::I64 | IntK::U64) | TyK::F64);
        let mut beside_wide = vars.iter().any(|v| matches!(v, Var::Local(l) if !counting.contains(l) && of_64(self.f.locals[*l as usize].ty)));
        stmts::deep(b, &mut |e| beside_wide |= matches!(e.k, TX::Index(..)) && of_64(e.ty), &mut |_| {});
        if !ok || !s.math && (sc.sums.is_empty() || beside_wide) || sets.iter().any(|l| s.wide.contains(l) && self.is_i64(*l)) {
            return None;
        }
        s.tested.sort();
        s.tested.dedup();
        s.copies = sets.into_iter().chain(counting.iter().copied()).filter(|l| self.is_i64(*l)).collect();
        let saved: Vec<u32> = self.f.locals.iter().map(|l| l.bits).collect();
        for most in (12..=30).rev() {
            for l in &s.tested {
                self.f.locals[*l as usize].bits = saved[*l as usize].min(most);
            }
            for (v, x) in &sc.temps {
                if let Var::Local(l) = v {
                    self.f.locals[*l as usize].bits = self.bits(x);
                }
            }
            // of a sum of sums each number is multiplied by up to 2**ROUNDS
            let chained = sc.chains.iter().all(|c| self.added(sc, Var::Local(c.1)) + 2 * ROUNDS < 31);
            if chained && s.nodes.iter().all(|e| self.fits_small(e)) && sc.sums.iter().all(|x| self.added(sc, x.0) + ROUNDS <= 31) {
                s.most = most;
                s.tested.retain(|l| saved[*l as usize] > most);
                return Some(s);
            }
            if s.tested.is_empty() {
                break;
            }
        }
        for (l, bits) in self.f.locals.iter_mut().zip(saved) {
            l.bits = bits;
        }
        None
    }
    /// Does this number fit into an i32 while the variables have the sizes in `f.locals`?
    fn fits_small(&self, e: &TE) -> bool {
        let of_small = |x: &TE| matches!(self.k(x.ty), TyK::Int(k) if k.fits_in(IntK::I32));
        self.fits_i32(e) || self.bits(e) <= 31 || matches!(&e.k, TX::Num(x) if of_small(x))
    }
    fn is_i64(&self, l: LocalId) -> bool {
        self.k(self.f.locals[l as usize].ty) == TyK::Int(IntK::I64)
    }
    /// The size of all that a round adds to a variable
    pub(super) fn added(&self, sc: &Scan, v: Var) -> u32 {
        let sizes: Vec<u32> = sc.sums.iter().filter(|s| s.0 == v).map(|s| self.bits(s.1)).collect();
        sizes.iter().max().unwrap() + (sizes.len() as u32).next_power_of_two().trailing_zeros()
    }

    fn small_block<'a>(&self, s: &mut Small<'a>, sc: &Scan<'a>, b: &'a [TS], vars: &[Var], counting: &[LocalId]) -> bool {
        b.iter().all(|x| match &x.k {
            _ if matches!(blocks::adding(x), Some((h, _, _, TE { k: TX::Local(l), .. })) if sc.chains.contains(&(h, *l))) => true,
            SX::Set(p @ TE { k: TX::Index(..), .. }, v) => {
                in_index(s, p);
                self.small_expr(s, sc, v, vars, counting)
            }
            SX::Aug(p @ TE { k: TX::Index(..), .. }, _, v) => {
                in_index(s, p);
                self.k(p.ty) != TyK::Int(IntK::I64) && self.small_expr(s, sc, v, vars, counting)
            }
            SX::Set(TE { k: TX::Local(l), .. }, v) => {
                let mut parts = vec![];
                if self.is_i64(*l) && blocks::addends(v, Var::Local(*l), &mut parts) {
                    return parts.into_iter().all(|x| self.small_expr(s, sc, x, vars, counting));
                }
                match &v.k {
                    TX::Bin(BinOp::And | BinOp::Or | BinOp::Xor, a, x) if matches!(a.k, TX::Local(m) if m == *l) => self.small_expr(s, sc, x, vars, counting),
                    _ => self.small_expr(s, sc, v, vars, counting),
                }
            }
            SX::Aug(TE { k: TX::Local(_), .. }, _, v) => self.small_expr(s, sc, v, vars, counting),
            SX::Expr(TE { k: TX::Op("list.append", v), .. }) => self.small_expr(s, sc, &v[1], vars, counting),
            SX::If(c, x, y) => self.small_expr(s, sc, c, vars, counting) && self.small_block(s, sc, x, vars, counting) && self.small_block(s, sc, y, vars, counting),
            SX::Block(x) => self.small_block(s, sc, x, vars, counting),
            // `continue` could skip the only assignment to a copy
            _ => false,
        })
    }
    fn small_expr<'a>(&self, s: &mut Small<'a>, sc: &Scan<'a>, e: &'a TE, vars: &[Var], counting: &[LocalId]) -> bool {
        let int = self.k(e.ty) == TyK::Int(IntK::I64);
        if int {
            s.nodes.push(e);
        }
        let all = |s: &mut Small<'a>, v: &[&'a TE]| v.iter().all(|x| self.small_expr(s, sc, x, vars, counting));
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) => true,
            TX::Local(l) => {
                if int && counting.contains(l) {
                    s.tested.push(*l);
                } else if int && !sc.temps.iter().any(|t| t.0 == Var::Local(*l)) {
                    // the element of a list is not tested in front, and nobody may read what is being added up
                    if self.f.loop_sets.contains(l) || vars.contains(&Var::Local(*l)) {
                        return false;
                    }
                    s.tested.push(*l);
                }
                true
            }
            TX::Index(..) | TX::Field(..) | TX::Global { .. } | TX::Op("len", _) => {
                in_index(s, e);
                !int || self.fits_small(e)
            }
            TX::Num(x) => {
                s.math |= self.k(x.ty) == TyK::Int(IntK::I64);
                if let (TyK::Int(_), TyK::Int(k), false) = (self.k(x.ty), self.k(e.ty), self.is_sure(e)) {
                    if k != IntK::I64 {
                        s.convs.push(e);
                    }
                }
                all(s, &[x])
            }
            TX::Bin(op, a, b) if int => {
                s.math = true;
                let c = exprs::const_val(b);
                match op {
                    BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::And | BinOp::Or | BinOp::Xor => all(s, &[a, b]),
                    BinOp::Shl | BinOp::Shr => c.is_some_and(|c| (0..31).contains(&c)) && all(s, &[a]),
                    BinOp::FloorDiv | BinOp::Mod => c.is_some_and(|c| c > 0) && all(s, &[a]),
                    _ => false,
                }
            }
            TX::Bin(BinOp::Shl | BinOp::Shr, a, _) => all(s, &[a]),
            TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::And(a, b) | TX::Or(a, b) => all(s, &[a, b]),
            TX::Neg(x) | TX::Not(x) | TX::Truthy(x) => all(s, &[x]),
            TX::Inv(x) => !int && all(s, &[x]),
            TX::Cond(c, a, b) => all(s, &[c, a, b]),
            TX::Op("min2" | "max2" | "abs", v) | TX::CallExtern(_, v) => v.iter().all(|x| self.small_expr(s, sc, x, vars, counting)),
            TX::Block(b, r) => {
                b.iter().all(|x| matches!(&x.k, SX::Set(TE { k: TX::Local(_), .. }, v) if self.small_expr(s, sc, v, vars, counting))) && self.small_expr(s, sc, r, vars, counting)
            }
            _ => false,
        }
    }
}

impl Gen<'_> {
    /// Tests in front of a loop that all its conversions fit whatever is in the lists: `u8((int(a[i]) * f + int(b[i]) * g) >> 8)` does when
    /// 255 * f + 255 * g is less than 65536. A conversion that needs no test in the loop leaves it to the C compiler to compute everything in 16
    /// bits. Returns the code, which sets `r{id}`, or None when it could not say more than what is known already.
    pub(super) fn front_ranges(&mut self, id: u32, small: &Small, sc: &Scan) -> Option<String> {
        if small.convs.is_empty() || small.convs.len() > 8 {
            return None;
        }
        let (mut o, mut tests, mut open) = (String::new(), vec![], false);
        for e in &small.convs {
            let (TX::Num(x), TyK::Int(k)) = (&e.k, self.k(e.ty)) else { return None };
            let (lo, hi) = self.front_range(&mut o, x, sc, small, &mut open, 6)?;
            let (a, b) = k.range();
            tests.push(format!("{lo} >= {a}LL && {hi} <= {b}LL"));
        }
        open.then(|| format!("bool r{id}; {{\n{o}r{id} = {};\n}}\n", tests.join(" && ")))
    }
    /// The bounds of a small number as C text. `open`: do they depend on a variable?
    fn front_range(&mut self, o: &mut String, e: &TE, sc: &Scan, small: &Small, open: &mut bool, deep: u32) -> Option<(String, String)> {
        let TyK::Int(k) = self.k(e.ty) else { return (self.k(e.ty) == TyK::Bool).then(|| ("0LL".into(), "1LL".into())) };
        let of_type = (k.bits() <= 16).then(|| k.range()).map(|(a, b)| (format!("{a}LL"), format!("{b}LL")));
        if let TX::Int(v) = &e.k {
            return Some((format!("({v}LL)"), format!("({v}LL)")));
        }
        if let TX::Num(x) = &e.k {
            if matches!(self.k(x.ty), TyK::Int(a) if a.fits_in(k)) {
                return self.front_range(o, x, sc, small, open, deep);
            }
        }
        if k != IntK::I64 {
            return of_type;
        }
        let (n, i) = (self.tmp(), |v: &mut String, n: &str, lo: String, hi: String| writeln!(v, "const i64 {n} = {lo}, {n}_ = {hi};").unwrap());
        match &e.k {
            TX::Local(l) => {
                if let Some((_, x)) = sc.temps.iter().find(|t| t.0 == Var::Local(*l)) {
                    return if deep > 0 { self.front_range(o, x, sc, small, open, deep - 1) } else { None };
                }
                if small.vars.contains(l) || self.f.loop_sets.contains(l) {
                    return None; // it has another value in every round
                }
                *open = true;
                // one that is too large is refused by the block itself; here it must not overflow
                let v = self.var(*l);
                let v = if small.tested.contains(l) { format!("((u64){v} + {}ULL < {}ULL ? {v} : 0)", 1u64 << (small.most - 1), 1u64 << small.most) } else { v };
                i(o, &n, v.clone(), v);
            }
            TX::Bin(op, a, b) => {
                let ((a, a_), (b, b_)) = (self.front_range(o, a, sc, small, open, deep)?, self.front_range(o, b, sc, small, open, deep)?);
                match op {
                    BinOp::Add => i(o, &n, format!("{a} + {b}"), format!("{a_} + {b_}")),
                    BinOp::Sub => i(o, &n, format!("{a} - {b_}"), format!("{a_} - {b}")),
                    BinOp::Shr => i(o, &n, format!("{a} >> {b}"), format!("{a_} >> {b}")),
                    BinOp::FloorDiv => i(o, &n, format!("bg_div_pos({a}, {b})"), format!("bg_div_pos({a_}, {b})")),
                    BinOp::Mul => {
                        writeln!(o, "const i64 {n}a = {a} * {b}, {n}b = {a} * {b_}, {n}c = {a_} * {b}, {n}d = {a_} * {b_};").unwrap();
                        let four = |c: &str| format!("bg_{c}(bg_{c}({n}a, {n}b), bg_{c}({n}c, {n}d))");
                        i(o, &n, four("least"), four("most"));
                    }
                    _ => return None,
                }
            }
            TX::Op(m @ ("min2" | "max2"), v) => {
                let ((a, a_), (b, b_)) = (self.front_range(o, &v[0], sc, small, open, deep)?, self.front_range(o, &v[1], sc, small, open, deep)?);
                let c = if *m == "min2" { "least" } else { "most" };
                i(o, &n, format!("bg_{c}({a}, {b})"), format!("bg_{c}({a_}, {b_})"));
            }
            _ => return None,
        }
        Some((n.clone(), format!("{n}_")))
    }
}

/// These variables are used with their full width.
fn in_index(s: &mut Small, e: &TE) {
    stmts::each_expr(e, &mut |x| if let TX::Local(l) = x.k { s.wide.insert(l); });
}
