//! CRCs that are written bit by bit, the way every textbook has them:
//!
//!     for byte in data:                                       8 rounds for a byte, and in every one of them a jump that nobody can predict
//!         crc ^= byte
//!         for _ in range(8):
//!             if crc & 1: crc = (crc >> 1) ^ 0xEDB88320       also with `x if crc & 1 else y`, on one side or around both
//!             else: crc >>= 1
//!
//! What a round does with two numbers it does with their `^`, too, for every constant P. So eight rounds are `crc >> 8 ^ table[crc & 255]`, with 256 numbers that are
//! known here (clang does the same). And a round is a product with x in the polynomials modulo x^32 + P, so the whole loop over the bytes can take many of them at
//! once: bg_crc in runtime/gen.h. All variables have the values afterwards that they have after the last round.
use super::exprs::const_val;
use super::*;
use crate::ast::{BinOp, CmpOp};

/// The value without conversions between whole numbers that change nothing: all types on the way hold every value of the inner one
fn bare<'t>(g: &Gen, mut e: &'t TE) -> &'t TE {
    while let TX::Num(x) = &e.k {
        let (TyK::Int(a), TyK::Int(b)) = (g.c.t.k(e.ty), g.c.t.k(x.ty)) else { return e };
        if a.range().0 > b.range().0 || a.range().1 < b.range().1 { return e; }
        e = x;
    }
    e
}
fn flat<'a>(b: &'a [TS], out: &mut Vec<&'a TS>) { b.iter().for_each(|s| if let SX::Block(b) = &s.k { flat(b, out) } else { out.push(s) }); }

impl Gen<'_> {
    /// A variable of 32 bits without a sign that only this function sees
    fn crc_variable(&self, e: &TE) -> Option<LocalId> {
        let TX::Local(l) = e.k else { return None };
        let v = &self.f.locals[l as usize];
        (matches!(self.c.t.k(v.ty), TyK::Int(k) if k.range() == (0, u32::MAX as i128)) && v.store == Store::Plain && !v.flag && !self.f.esc.contains(&l)).then_some(l)
    }
    fn is_var(&self, e: &TE, c: LocalId) -> bool { matches!(bare(self, e).k, TX::Local(l) if l == c) }
    fn is_half(&self, e: &TE, c: LocalId) -> bool { matches!(&bare(self, e).k, TX::Bin(BinOp::Shr, a, n) if self.is_var(a, c) && const_val(n) == Some(1)) }
    /// `c & 1` as a condition, with false when it asks for 0
    fn asks_odd(&self, e: &TE, c: LocalId) -> Option<bool> {
        let low = |e: &TE| matches!(&bare(self, e).k, TX::Bin(BinOp::And, a, b) if self.is_var(a, c) && const_val(b) == Some(1) || self.is_var(b, c) && const_val(a) == Some(1));
        match &e.k {
            TX::Truthy(x) => low(x).then_some(true),
            TX::Not(x) => self.asks_odd(x, c).map(|x| !x),
            TX::Cmp(op @ (CmpOp::Eq | CmpOp::Ne), x, y) if low(x) => match const_val(y) {
                Some(n @ (0 | 1)) => Some((n == 1) == (*op == CmpOp::Eq)),
                _ => None,
            },
            _ => None,
        }
    }
    /// `c >> 1 ^ P`, or `c >> 1` as P = 0
    fn crc_side(&self, e: &TE, c: LocalId) -> Option<u32> {
        if self.is_half(e, c) { return Some(0); }
        let TX::Bin(BinOp::Xor, a, b) = &bare(self, e).k else { return None };
        let p = if self.is_half(a, c) { b } else if self.is_half(b, c) { a } else { return None };
        u32::try_from(const_val(p)?).ok()
    }
    /// P of the value that one round gives c
    fn crc_value(&self, e: &TE, c: LocalId) -> Option<u32> {
        match &bare(self, e).k {
            TX::Cond(q, x, y) => {
                let (yes, no) = if self.asks_odd(q, c)? { (x, y) } else { (y, x) };
                self.crc_side(no, c).filter(|p| *p == 0)?;
                self.crc_side(yes, c)
            }
            TX::Bin(BinOp::Xor, a, b) => {
                let x = if self.is_half(a, c) { b } else if self.is_half(b, c) { a } else { return None };
                let TX::Cond(q, x, y) = &bare(self, x).k else { return None };
                let (yes, no) = if self.asks_odd(q, c)? { (x, y) } else { (y, x) };
                if const_val(no) == Some(0) { u32::try_from(const_val(yes)?).ok() } else { None }
            }
            _ => None,
        }
    }
    /// The variable and P of the statements of one round
    fn crc_round(&self, b: &[TS]) -> Option<(LocalId, u32)> {
        let mut all = vec![];
        flat(b, &mut all);
        let [s] = all[..] else { return None };
        match &s.k {
            SX::Set(p, e) => {
                let c = self.crc_variable(p)?;
                Some((c, self.crc_value(e, c)?))
            }
            SX::If(q, x, y) => {
                // what one side leaves in c, as in crc_side
                let side = |b: &[TS]| -> Option<(LocalId, u32)> {
                    let mut all = vec![];
                    flat(b, &mut all);
                    let [s] = all[..] else { return None };
                    match &s.k {
                        SX::Set(p, e) => self.crc_variable(p).and_then(|c| Some((c, self.crc_side(e, c)?))),
                        SX::Aug(p, BinOp::Shr, n) if const_val(n) == Some(1) => Some((self.crc_variable(p)?, 0)),
                        _ => None,
                    }
                };
                let ((c, x), (d, y)) = (side(x)?, side(y)?);
                let (yes, no) = if self.asks_odd(q, c)? { (x, y) } else { (y, x) };
                (c == d && no == 0).then_some((c, yes))
            }
            _ => None,
        }
    }
    /// Eight of these rounds: the variable, P, and the counter, which has the value 7 after them
    fn crc_byte(&self, srcs: &[LoopSrc], b: &[TS]) -> Option<(LocalId, u32, Option<LocalId>)> {
        let [s] = srcs else { return None };
        if s.kind != Src::Range || [0, 8, 1].iter().zip(&s.e).any(|(n, e)| const_val(e) != Some(*n)) || s.vars.len() != 1 { return None; }
        let v = Some(s.vars[0]).filter(|v| *v != u32::MAX);
        if v.is_some_and(|v| self.f.locals[v as usize].store != Store::Plain || self.f.esc.contains(&v)) { return None; }
        let (c, p) = self.crc_round(b)?;
        (v != Some(c)).then_some((c, p, v))
    }

    /// Writes such a loop, over 8 bits or over all bytes of a list
    pub(super) fn crc_loop(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS]) -> bool {
        if self.opt.trace || self.f.gen || self.f.card || self.f.lane || self.f.loose.is_some() || super::switches::off("crc") { return false; }
        let table = |p: u32| (0..256u32).map(|i| (0..8).fold(i, |c, _| c >> 1 ^ if c & 1 == 1 { p } else { 0 }).to_string()).collect::<Vec<_>>().join(", ");
        if let Some((c, p, v)) = self.crc_byte(srcs, b) {
            let (t, c) = (self.constant_data("u32 const", &table(p)), self.var(c));
            writeln!(o, "{c} = {c} >> 8 ^ {t}[{c} & 255];").unwrap();
            if let Some(v) = v { writeln!(o, "{} = 7;{}", self.var(v), self.mark(v)).unwrap(); }
            return true;
        }
        let [s @ LoopSrc { kind: Src::List, .. }] = srcs else { return false };
        let ([byte], TyK::List(t)) = (&s.vars[..], self.k(s.e[0].ty)) else { return false };
        if *byte == u32::MAX || !matches!(self.c.t.k(t), TyK::Int(k) if k.range() == (0, 255)) || self.f.locals[*byte as usize].store != Store::Plain || self.f.esc.contains(byte) { return false; }
        let mut all = vec![];
        flat(b, &mut all);
        let [first, rounds] = all[..] else { return false };
        let SX::For(inner, body, els) = &rounds.k else { return false };
        let (Some((c, p, v)), true) = (self.crc_byte(inner, body), els.is_empty()) else { return false };
        // `c ^= byte` in front of them
        let enters = match &first.k {
            SX::Aug(x, BinOp::Xor, e) => self.is_var(x, c) && self.is_var(e, *byte),
            SX::Set(x, e) => self.is_var(x, c) && matches!(&bare(self, e).k, TX::Bin(BinOp::Xor, a, b) if self.is_var(a, c) && self.is_var(b, *byte) || self.is_var(b, c) && self.is_var(a, *byte)),
            _ => false,
        };
        if !enters || c == *byte || v == Some(*byte) { return false; }
        let begin = o.len();
        o.push_str("{\n");
        let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
        self.source(o, s, &mut conds, &mut pre, &mut steps);
        let bv = self.var(*byte);
        // `byte = data[i];`, i < n
        let found = (|| {
            let [cond] = &conds[..] else { return None };
            let (i, n) = cond.split_once(" < ")?;
            let place = pre.strip_prefix(&format!("{bv} = "))?.strip_suffix(&format!("[{i}];\n"))?;
            (steps == [format!("{i}++")] && !place.contains([';', '?'])).then(|| (i.to_string(), n.to_string(), place.to_string()))
        })();
        let Some((i, n, data)) = found else {
            o.truncate(begin);
            return false;
        };
        // x^m modulo x^32 + P: the bits of a number of the program stand in the opposite order, the one for x^31 is the lowest
        let power = |m: u32| u64::from((0..m).fold(1u32 << 31, |c, _| c >> 1 ^ if c & 1 == 1 { p } else { 0 })) << 1;
        let k = self.constant_data("u64 const", &[544, 480, 160, 96].map(|m| format!("{}ull", power(m))).join(", "));
        let (t, c) = (self.constant_data("u32 const", &table(p)), self.var(c));
        writeln!(o, "if ({i} < {n}) {{\n{c} = bg_crc({c}, {data} + {i}, {n} - {i}, {t}, {k});\n{i} = {n} - 1;\n{pre}").unwrap();
        if let Some(v) = v { writeln!(o, "{} = 7;{}", self.var(v), self.mark(v)).unwrap(); }
        o.push_str("}\n}\n");
        true
    }
}
