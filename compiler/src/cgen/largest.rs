//! The largest or smallest element of a list and its place:
//!
//!     for i in range(a, n):
//!         if xs[i] > top:
//!             top = xs[i]
//!             at = i
//!
//! (or with `x = xs[i]` in front). Nobody can foresee which element is a new largest one, and how the loop ends nobody can either, so a short list
//! costs more wrong guesses than it has elements. With AVX2 four or eight elements are compared at a time, and the last ones together with some that
//! were looked at before (bg_extreme1 in gen.h); that changes nothing, as only an element that is really larger counts. Of equal elements the first
//! one wins, as in the loop. Only for `>` and `<`, integers of 64 bits, and a loop that does nothing else and cannot raise: the elements must be
//! known to lie inside of the list already, which shows in their C text, `data[counter]`.
use super::switches::off;
use super::*;
use crate::ast::CmpOp;

impl Gen<'_> {
    /// Writes the loop `head { pre b }` when it is such a search.
    pub fn largest_loop(&mut self, o: &mut String, head: &str, pre: &str, b: &[TS]) -> bool {
        let f = &self.f;
        if f.gen || f.card || f.lane || f.quiet || f.loose.is_some() || self.opt.trace || self.sites.check || off("largest") {
            return false;
        }
        let (first, last) = match b {
            [s] => (None, s),
            [a, s] => (Some(a), s),
            _ => return false,
        };
        let SX::If(TE { k: TX::Cmp(op, l, r), .. }, then, other) = &last.k else { return false };
        let ([one, two], true) = (&then[..], other.is_empty()) else { return false };
        let set = |s: &'_ TS| -> Option<(LocalId, *const TE)> {
            let SX::Set(TE { k: TX::Local(l), ty, .. }, v) = &s.k else { return None };
            (self.c.t.sh(*ty) == INT && self.c.t.sh(v.ty) == INT).then_some((*l, v as *const TE))
        };
        // SAFETY: they point into `b`
        let get = |s: &TS| set(s).map(|(l, v)| (l, unsafe { &*v }));
        let local = |e: &TE| if let TX::Local(l) = e.k { Some(l) } else { None };
        let element = |e: &TE| matches!(&e.k, TX::Index(xs, i) if local(i).is_some() && matches!(self.c.t.k(xs.ty), TyK::List(t) if self.c.t.sh(*t) == INT));
        // x = xs[i]
        let copy = match first {
            Some(s) => match get(s) {
                Some((x, v)) if element(v) => Some((x, v)),
                _ => return false,
            },
            None => None,
        };
        let is_value = |e: &TE| match copy {
            Some((x, _)) => local(e) == Some(x) || element(e),
            None => element(e),
        };
        let (value, best, least) = match op {
            CmpOp::Gt | CmpOp::Lt if is_value(l) => (&**l, local(r), *op == CmpOp::Lt),
            CmpOp::Gt | CmpOp::Lt if is_value(r) => (&**r, local(l), *op == CmpOp::Gt),
            _ => return false,
        };
        let (Some(top), Some(x), Some(y)) = (best, get(one), get(two)) else { return false };
        // the counter is read by both statements, so their order does not matter
        let ((_, taken), (at, place)) = if x.0 == top { (x, y) } else if y.0 == top { (y, x) } else { return false };
        let (Some(i), true) = (local(place), is_value(taken)) else { return false };
        let all: Vec<LocalId> = [top, at, i].into_iter().chain(copy.map(|c| c.0)).collect();
        let plain = |l: &LocalId| {
            let x = &self.f.locals[*l as usize];
            x.store == Store::Plain && !x.flag && self.c.t.sh(x.ty) == INT && !self.f.esc.contains(l)
        };
        if all.iter().collect::<HashSet<_>>().len() != all.len() || !all.iter().all(plain) {
            return false;
        }
        let elements: Vec<&TE> = [Some(value), Some(taken), copy.map(|c| c.1)].into_iter().flatten().filter(|e| element(e)).collect();
        // for (; h1 < h2; h1++) { v3 = h1;
        let v = self.var(i);
        let name = |x: &str| !x.is_empty() && x.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_');
        let Some((counter, end)) = head.rsplit('\n').next().and_then(|h| h.strip_prefix("for (; ")).and_then(|h| {
            let (cond, step) = h.strip_suffix("++)")?.split_once("; ")?;
            let (a, z) = cond.split_once(" < ")?;
            (step == a && name(a) && name(z)).then_some((a, z))
        }) else { return false };
        if pre.trim_end() != format!("{v} = {counter};") {
            return false;
        }
        let mut data: Option<String> = None;
        for e in elements {
            let TX::Index(xs, k) = &e.k else { unreachable!("an element") };
            if !matches!(k.k, TX::Local(l) if l == i) || !self.harmless(xs) {
                return false;
            }
            let text = self.ex(e);
            let Some(d) = text.strip_suffix(&format!("[{v}]")).filter(|d| !d.contains("cy_") && !d.contains("bg_") && !d.contains('{')) else { return false };
            if data.get_or_insert_with(|| d.to_string()) != d {
                return false;
            }
        }
        let Some(d) = data else { return false };
        let (t, a) = (self.var(top), self.var(at));
        let x = copy.map(|c| format!(" {} = {d}[{v}];", self.var(c.0))).unwrap_or_default();
        writeln!(o, "if ({counter} < {end}) {{ {v} = {end} - 1;{x} }}").unwrap();
        writeln!(o, "for (; {counter} < {end}; {counter} = {end}) bg_extreme(BG_WIDE_VECTORS, {least}, {d}, {counter}, {end}, &{t}, &{a});").unwrap();
        true
    }
}
