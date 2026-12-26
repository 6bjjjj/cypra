//! The least element so far, in a loop that does more with it than largest.rs knows, or that stops early:
//!
//!     for c, n in enumerate(free):                    also `for c in range(k): if free[c] < best.least`, and with `>`
//!         if n < least:
//!             least, at = n, c
//!             if n <= 1: break
//!
//! A round whose condition is false changes nothing but the variables of the loop, so the number that the elements are compared with stays the
//! same up to the next round whose condition is true. In front of a round the rounds before that one are left out, 32 bytes of elements at a
//! time (bg_under in gen.h). The loop itself stays as it is. It also does the last round of all, so its variables have the values that they
//! always have when it is over. All elements that are looked at would have been read by the rounds that are left out: the text of the element has
//! no check in it, so it is known already that they exist.
//!
//! Only where the body changes the number: then the condition is true less and less often. A loop that counts or adds up what is below a limit
//! is better off with the vectors of the C compiler.
//!
//! One look costs as much as about sixteen rounds that do nothing. So the first rounds go without it, and when a look has saved less than that,
//! the next one waits for 16 rounds, then for 32, for 64 ... In a list that falls all the time, where every round does something, these are a few looks
//! altogether; after a look that has paid the next one comes at once.
//!
//! And only where the loop is known to have many rounds. The function gets a version for processors with AVX2 (wide.rs), which cannot stand in the
//! place of its call: with lists of 4 to 20 elements that made such functions up to twice as slow (measured).
use super::switches::off;
use super::*;
use crate::ast::CmpOp;

/// Rounds in front of the first look
const FIRST: i64 = 8;
/// Rounds that a look has to save, and that the next one waits for at first when it has not
const PAYS: i64 = 16;
/// Rounds that the loop has to have
const LONG: i64 = 100;

fn name(x: &str) -> bool {
    !x.is_empty() && x.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_')
}
/// The number that `x` stands for: a literal, or a variable that was declared with one in front of the loop
fn number(x: &str, front: &str) -> Option<i64> {
    let value = |x: &str| x.strip_suffix("LL").unwrap_or(x).parse::<i64>().ok();
    value(x).or_else(|| {
        let at = front.rfind(&format!("i64 {x} = "))?;
        value(front[at..].split_once(" = ")?.1.split_once(';')?.0)
    })
}
/// No check and no call in the text of an element's list
fn bare(d: &str) -> bool {
    !d.is_empty() && !["cy_", "bg_", "CY_", "BG_", "{", ";", "?", ","].iter().any(|x| d.contains(x))
}

impl Gen<'_> {
    /// The variable whose value, or a field of whose value, this expression is: `least`, `best.least` with a struct `best`
    fn held_in(&self, e: &TE) -> Option<LocalId> {
        match &e.k {
            TX::Local(l) => Some(*l),
            TX::Field(b, ..) if self.is_struct(b.ty) => self.held_in(b),
            _ => None,
        }
    }

    /// What goes in front of the loop `head { pre b }` and in front of its body, or nothing. `front`: the code before the loop
    pub fn rounds_under(&mut self, front: &str, head: &str, pre: &str, b: &[TS]) -> Option<(String, String)> {
        let f = &self.f;
        if f.gen || f.card || f.lane || f.quiet || f.loose.is_some() || f.side || self.opt.trace || self.sites.check || off("under") {
            return None;
        }
        let (first, last) = match b {
            [s] => (None, s),
            [a, s] => (Some(a), s),
            _ => return None,
        };
        let SX::If(TE { k: TX::Cmp(op, l, r), .. }, then, other) = &last.k else { return None };
        if !other.is_empty() || !matches!(op, CmpOp::Lt | CmpOp::Gt) {
            return None;
        }
        // for (; h1 < h2; h1++, h3++) { v4 = d5[h1]; v6 = h3;
        let (cond, step) = head.rsplit('\n').next()?.strip_prefix("for (; ")?.strip_suffix(')')?.split_once("; ")?;
        let (count, end) = cond.split_once(" < ")?;
        let steps: Vec<&str> = step.split(", ").map(|s| s.strip_suffix("++").filter(|s| name(s))).collect::<Option<_>>()?;
        if !steps.contains(&count) || !(name(end) || end.strip_suffix("LL").is_some_and(name) || end.strip_prefix("CY_LEN(").and_then(|x| x.strip_suffix(')')).is_some_and(name)) {
            return None;
        }
        if number(end, front)? - number(count, front)? < LONG {
            return None;
        }
        let mut sets: Vec<(&str, &str)> = vec![];
        for line in pre.lines().filter(|l| !l.is_empty()) {
            let (v, x) = line.strip_suffix(';')?.split_once(" = ")?;
            let read = x.strip_suffix(']').and_then(|x| x.rsplit_once('[')).is_some_and(|(d, i)| bare(d) && steps.contains(&i));
            if !name(v) || !(steps.contains(&x) || read) {
                return None;
            }
            sets.push((v, x));
        }
        // the variables of the loop, and x of `x = xs[i]` in front of the condition
        let plain = |g: &Self, l: LocalId| {
            let x = &g.f.locals[l as usize];
            x.store == Store::Plain && !x.flag && !g.f.esc.contains(&l)
        };
        let copy = match first.map(|s| &s.k) {
            Some(SX::Set(TE { k: TX::Local(x), ty, .. }, v)) if matches!(v.k, TX::Index(..)) && self.cty(*ty) == self.cty(v.ty) && plain(self, *x) => Some((*x, &*v)),
            Some(_) => return None,
            None => None,
        };
        // the address of the element in the round of the counters: d5 + h1
        let place = |g: &mut Self, e: &TE| -> Option<String> {
            let e = match (&e.k, copy) {
                (TX::Local(x), Some((y, v))) if *x == y => v,
                _ => e,
            };
            match &e.k {
                TX::Local(x) if plain(g, *x) => {
                    let v = g.var(*x);
                    let (_, x) = sets.iter().rfind(|s| s.0 == v)?;
                    let (d, i) = x.strip_suffix(']')?.rsplit_once('[')?;
                    Some(format!("{d} + {i}"))
                }
                TX::Index(xs, i) if matches!(g.k(xs.ty), TyK::List(_)) && g.harmless(xs) => {
                    let TX::Local(i) = i.k else { return None };
                    let v = g.var(i);
                    let (_, i) = sets.iter().rfind(|s| s.0 == v).filter(|s| steps.contains(&s.1))?;
                    let text = g.ex(e);
                    let d = text.strip_suffix(&format!("[{v}]")).filter(|d| bare(d))?;
                    Some(format!("{d} + {i}"))
                }
                _ => None,
            }
        };
        let (at, limit, less) = match (place(self, l), place(self, r)) {
            (Some(at), None) => (at, r, *op == CmpOp::Lt),
            (None, Some(at)) => (at, l, *op == CmpOp::Gt),
            _ => return None,
        };
        // `x = xs[i]` is left out, too: it must be the same element, read without a check. (Behind a check the text of a second xs[i] has none.)
        if let Some((_, v)) = copy {
            if place(self, v).as_deref() != Some(at.as_str()) {
                return None;
            }
        }
        if self.cty(l.ty) != self.cty(r.ty) || !matches!(self.k(l.ty), TyK::Int(_) | TyK::F64 | TyK::F32) {
            return None;
        }
        let held = self.held_in(limit)?;
        let mut changes = false;
        ranges::assigned(then, &mut |x| changes |= x == held);
        let v = self.var(held);
        if !changes || !plain(self, held) || !self.harmless(limit) || sets.iter().any(|s| s.0 == v) || copy.is_some_and(|c| c.0 == held) {
            return None;
        }
        let x = self.ex(limit);
        if ["cy_", "bg_", "{"].iter().any(|w| x.contains(w)) {
            return None;
        }
        let (t, id) = (self.cty(l.ty), self.id());
        let on: String = steps.iter().map(|s| format!(" {s} += under{id};")).collect();
        let look = format!("const i64 under{id} = bg_under(BG_WIDE_VECTORS, {t}, {at}, {end} - {count}, {x}, {});{on}", if less { "<" } else { ">" });
        Some((
            format!("i64 look{id} = {count} + {FIRST}, wait{id} = {PAYS};\n"),
            format!("if (BG_WIDE_VECTORS && {count} >= look{id}) {{ {look} if (under{id} >= {PAYS}) look{id} = {count}; else {{ look{id} = {count} + wait{id}; wait{id} += wait{id}; }} }}\n"),
        ))
    }
}
