//! Loops that add up small numbers: `for x in xs: total += x ^ p`. Every addition to an int is checked, and the C compiler cannot use vectors
//! for a loop that may stop at each step. When the numbers have few bits, n additions cannot leave the range of an int; that is tested once in
//! front of the loop, and a version without the checks runs. The checked version stays for everything else.
use super::stmts::deep;
use super::*;
use crate::ast::BinOp;

/// A round adds at most this many bits, so that even long loops qualify (2^18 rounds with 44 bits, 2^30 with 32).
const MOST: u32 = 44;

impl Gen<'_> {
    /// `acc += x` or `acc = acc + x` for an int: the variable, x, and how often the statement mentions the variable
    fn addition<'a>(&self, s: &'a TS) -> Option<(LocalId, &'a TE, u32)> {
        let (p, op, x, n) = match &s.k {
            SX::Aug(p, op, x) => (p, op, x, 1),
            SX::Set(p, TE { k: TX::Bin(op, a, x), .. }) => match (&p.k, &a.k) {
                (TX::Local(l), TX::Local(m)) if l == m => (p, op, &**x, 2),
                _ => return None,
            },
            _ => return None,
        };
        let TX::Local(l) = p.k else { return None };
        let v = &self.f.locals[l as usize];
        (matches!(op, BinOp::Add | BinOp::Sub) && self.c.t.sh(p.ty) == INT && v.store == Store::Plain && !self.f.esc.contains(&l)).then_some((l, x, n))
    }

    /// Variables that a loop body only adds small numbers to and uses for nothing else, with the bits of what one round adds
    pub fn small_sums(&self, b: &[TS]) -> Vec<(LocalId, u32)> {
        fn top(g: &Gen, b: &[TS], f: &mut dyn FnMut(LocalId, u32, u32)) {
            for s in b {
                if let Some((l, x, n)) = g.addition(s) {
                    f(l, g.bits(x), n);
                } else if let SX::If(_, x, y) = &s.k {
                    top(g, x, f);
                    top(g, y, f);
                }
            }
        }
        let mut found: Vec<(LocalId, u32, u32, u32)> = vec![]; // variable, bits, additions, mentions
        top(self, b, &mut |l, bits, n| match found.iter_mut().find(|f| f.0 == l) {
            Some(f) => *f = (l, f.1.max(bits), f.2 + 1, f.3 + n),
            None => found.push((l, bits, 1, n)),
        });
        if found.is_empty() {
            return vec![];
        }
        let mentions = std::cell::RefCell::new(HashMap::<LocalId, u32>::new());
        let add = |l: LocalId, n: u32| *mentions.borrow_mut().entry(l).or_default() += n;
        deep(
            b,
            &mut |e| match &e.k {
                TX::Local(l) => add(*l, 1),
                TX::Walrus(l, _) => add(*l, 1000),
                _ => {}
            },
            &mut |s| match &s.k {
                SX::For(src, ..) => src.iter().for_each(|s| s.vars.iter().for_each(|v| add(*v, 1000))),
                SX::ParFor { .. } | SX::Try { .. } => found.iter().for_each(|f| add(f.0, 1000)),
                _ => {}
            },
        );
        let seen = mentions.into_inner();
        found.retain(|f| seen.get(&f.0) == Some(&f.3) && f.1 + f.2.next_power_of_two().trailing_zeros() <= MOST);
        found.into_iter().map(|f| (f.0, f.1 + f.2.next_power_of_two().trailing_zeros())).collect()
    }
    /// The test that `rounds` additions cannot overflow. A variable starts within 2^62, and at most 2^62 is added.
    pub fn sums_fit(&mut self, sums: &[(LocalId, u32)], rounds: &str) -> String {
        let most = sums.iter().map(|s| s.1).max().unwrap_or(0);
        let mut t = format!("({rounds}) <= {}LL", 1i64 << (62 - most));
        for (l, _) in sums {
            let v = self.var(*l);
            t += &format!(" && {v} > -(1LL << 62) && {v} < 1LL << 62");
        }
        t
    }
    /// Runs `f` while additions to these variables need no check
    pub fn unchecked_sums(&mut self, sums: &[(LocalId, u32)], f: impl FnOnce(&mut Self)) {
        let old: Vec<u32> = sums.iter().map(|s| std::mem::replace(&mut self.f.locals[s.0 as usize].bits, 62)).collect();
        f(self);
        for (s, b) in sums.iter().zip(old) {
            self.f.locals[s.0 as usize].bits = b;
        }
    }

    /// Can the expression neither fail nor change anything? Arithmetic on numbers with few bits is never checked.
    fn calm(&self, e: &TE) -> bool {
        let number = |t: Ty| matches!(self.c.t.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool);
        match &e.k {
            TX::Local(l) => self.f.locals[*l as usize].store == Store::Plain,
            TX::Int(_) | TX::Float(_) | TX::Bool(_) => true,
            TX::Num(x) => {
                let fits = match (self.c.t.k(x.ty), self.c.t.k(e.ty)) {
                    (TyK::Int(a), TyK::Int(b)) => a == b || (self.bits(x) <= b.bits() - b.signed() as u32 && (b.signed() || self.nonneg(x))),
                    (TyK::Bool, TyK::Int(_)) | (TyK::Int(_) | TyK::F64 | TyK::F32, TyK::F64 | TyK::F32) => true,
                    _ => false,
                };
                fits && self.calm(x)
            }
            TX::Bin(op, a, b) => {
                let ok = match (self.c.t.k(e.ty), op) {
                    (TyK::F64 | TyK::F32, BinOp::Add | BinOp::Sub | BinOp::Mul) => true,
                    (TyK::Int(k), _) => {
                        let max = k.bits() - k.signed() as u32;
                        match op {
                            BinOp::Add => self.bits(a).max(self.bits(b)) < max,
                            BinOp::Sub => k.signed() && self.bits(a).max(self.bits(b)) < max,
                            BinOp::Mul => self.bits(a) + self.bits(b) <= max,
                            BinOp::And | BinOp::Or | BinOp::Xor | BinOp::WAdd | BinOp::WSub | BinOp::WMul => true,
                            BinOp::Shr => exprs::const_val(b).is_some_and(|v| (0..k.bits() as i128).contains(&v)),
                            BinOp::FloorDiv | BinOp::Mod => exprs::const_val(b).is_some_and(|v| v > 0) || *k == IntK::I64 && self.span_of(b).is_some_and(|x| x.0 > 0),
                            _ => false,
                        }
                    }
                    _ => false,
                };
                ok && self.calm(a) && self.calm(b)
            }
            _ if self.divides_calmly(e).is_some() => self.divides_calmly(e).is_some_and(|(a, b)| self.calm(a) && self.calm(b)),
            TX::Cmp(_, a, b) => number(a.ty) && number(b.ty) && self.calm(a) && self.calm(b),
            TX::And(a, b) | TX::Or(a, b) => self.calm(a) && self.calm(b),
            TX::Not(a) | TX::TupleGet(a, _) => self.calm(a),
            TX::Truthy(a) => number(a.ty) && self.calm(a),
            TX::Op("min2" | "max2", v) => number(e.ty) && v.iter().all(|x| self.calm(x)),
            TX::Op("int.bit_count" | "int.bit_length", v) => self.calm(&v[0]),
            TX::Op("abs", v) => (self.c.t.is_float(e.ty) || self.c.t.sh(e.ty) == INT && self.bits(&v[0]) < 63) && self.calm(&v[0]),
            TX::Neg(x) => (self.c.t.is_float(e.ty) || self.c.t.sh(e.ty) == INT && self.bits(x) < 63) && self.calm(x),
            TX::Cond(a, b, c) => self.calm(a) && self.calm(b) && self.calm(c),
            TX::Field(b, k, _) => {
                let late = |ci: &usize| self.c.class_insts[*ci].fields[*k as usize].late;
                self.c.class_map.get(&self.c.t.sh(b.ty)).is_some_and(|ci| !late(ci)) && self.calm(b)
            }
            _ => false,
        }
    }

    /// Emits a loop that does nothing but such sums, twice; returns false when it is another kind of loop.
    pub fn sum_loop(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS]) -> bool {
        if off("sums") {
            return false;
        }
        if self.f.gen || srcs.iter().any(|s| !matches!(s.kind, Src::List | Src::Range | Src::Count)) {
            return false;
        }
        let plain = |g: &Self, l: LocalId| l == u32::MAX || (g.f.locals[l as usize].store == Store::Plain && !g.f.esc.contains(&l));
        if srcs.iter().any(|s| s.vars.iter().any(|v| !plain(self, *v))) {
            return false;
        }
        // additions, temporaries, and ifs around them
        fn simple(g: &Gen, b: &[TS]) -> bool {
            b.iter().all(|s| match &s.k {
                SX::Set(TE { k: TX::Local(l), .. }, x) if g.addition(s).is_none() => g.f.locals[*l as usize].store == Store::Plain && !g.f.esc.contains(l) && g.calm(x),
                SX::If(c, x, y) => g.calm(c) && simple(g, x) && simple(g, y),
                _ => g.addition(s).is_some_and(|(_, x, _)| g.calm(x)),
            })
        }
        if !simple(self, b) {
            return false;
        }
        let sums = self.small_sums(b);
        // every addition of the loop must be one of them, or the loop keeps a check
        let mut all = true;
        fn every(g: &Gen, b: &[TS], f: &mut dyn FnMut(LocalId)) {
            b.iter().for_each(|s| match (g.addition(s), &s.k) {
                (Some((l, ..)), _) => f(l),
                (None, SX::If(_, x, y)) => {
                    every(g, x, f);
                    every(g, y, f);
                }
                _ => {}
            });
        }
        every(self, b, &mut |l| all &= sums.iter().any(|s| s.0 == l));
        if sums.is_empty() || !all {
            return false;
        }
        o.push_str("{\n");
        let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
        let counters: Vec<_> = srcs.iter().map(|s| self.source(o, s, &mut conds, &mut pre, &mut steps)).collect();
        cores::without_limits(&mut pre);
        let head = format!("for (; {}; {})", if conds.is_empty() { "1".to_string() } else { conds.join(" && ") }, steps.join(", "));
        // the difference of counter and limit is at least the number of rounds
        let rounds = conds.iter().find_map(|c| match (c.split_once(" < "), c.split_once(" > ")) {
            (Some((a, z)), None) => Some(format!("{z} - {a}")),
            (None, Some((a, z))) => Some(format!("{a} - {z}")),
            _ => None,
        });
        if let Some(n) = rounds {
            let many = self.remainder_sum(o, srcs, &conds, &steps, &pre, b, &[]);
            self.blocks_in(o, srcs, &conds, &pre, &steps, b, true);
            let (fit, ahead) = (self.sums_fit(&sums, &n), self.look_ahead(o, srcs, &conds, &pre, &steps, b));
            let (near, small) = self.near_vars(srcs, &counters, b);
            writeln!(o, "if (CY_LIKELY({fit}{small})) {{").unwrap();
            self.with_near(&near, |g| g.unchecked_sums(&sums, |g| g.loop_with(o, &head, &(pre.clone() + &ahead), b, &[])));
            o.push_str("} else {\n");
            self.loop_with(o, &head, &pre, b, &[]);
            o.push_str(if many { "}\n}\n" } else { "}\n" });
        } else {
            self.loop_with(o, &head, &pre, b, &[]);
        }
        o.push_str("}\n");
        true
    }
}
