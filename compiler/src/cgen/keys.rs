//! Pieces of a text that are only looked up. In
//!
//!     for i in range(len(text) - k + 1):
//!         piece = text[i:i + k]
//!         counts[piece] = counts.get(piece, 0) + 1
//!
//! nobody but the dictionary sees the piece, and most of the time it has the key already. More than 15 bytes would become an object of their own in
//! every round, only to be hashed, compared and forgotten. Such a slice stays a view of the bytes in the long text (bg_str_view in gen.h). A table
//! that adds the key takes a copy when the view would keep a much larger text alive (cy_str_keep in text.h),
//! by the rule for every other slice.
//!
//! `counts[piece] += 1`, and the same with get(), looks the piece up with D_(seek_) of textkey.h, which mostly knows the entry without a search. In a
//! loop where text and length of the pieces stay the same, the masks and the bounds for them are computed in front of the loop (bg_width in gen.h).
use super::*;
use crate::ast::BinOp;
use std::cell::RefCell;

/// What a function does with each of its variables
struct Seen {
    mentions: Vec<u32>,
    lookups: Vec<Vec<*const TE>>,
    /// The slices that are assigned to it
    slices: Vec<Vec<*const TE>>,
    views: HashSet<*const TE>,
}

impl Gen<'_> {
    /// The key, when the expression looks one up in a table of texts
    fn key_in<'t>(&self, e: &'t TE) -> Option<&'t TE> {
        let (table, key) = match &e.k {
            TX::Index(d, k) => (&**d, &**k),
            TX::Op("in.dict" | "in.set", v) => (&v[1], &v[0]),
            TX::Op("dict.get" | "dict.get_or" | "dict.setdefault" | "set.add", v) => (&v[0], &v[1]),
            _ => return None,
        };
        let texts = matches!(self.k(table.ty), TyK::Dict(k, _) | TyK::Set(k) if self.c.t.sh(k) == STR);
        (texts && self.c.t.sh(key.ty) == STR).then_some(key)
    }
    fn piece_of_text(&self, e: &TE) -> bool {
        matches!(&e.k, TX::Slice(b, [_, _, None]) if self.c.t.sh(b.ty) == STR)
    }

    /// The slices in the function that nobody but a table sees: keys themselves, or the only values of a variable that is nothing but a key; and the
    /// places where a table is asked for such a variable
    pub fn find_keys(&self, b: &Body) -> HashSet<*const TE> {
        if switches::off("keys") {
            return HashSet::new();
        }
        let n = b.locals.len();
        let seen = RefCell::new(Seen { mentions: vec![0; n], lookups: vec![vec![]; n], slices: vec![vec![]; n], views: HashSet::new() });
        stmts::deep(&b.stmts, &mut |e| {
            let mut s = seen.borrow_mut();
            if let TX::Local(l) = e.k {
                s.mentions[l as usize] += 1;
            }
            match self.key_in(e) {
                Some(k @ TE { k: TX::Local(l), .. }) => s.lookups[*l as usize].push(k),
                Some(k) if self.piece_of_text(k) => drop(s.views.insert(k)),
                _ => {}
            }
        }, &mut |x| if let SX::Set(TE { k: TX::Local(l), .. }, v) = &x.k {
            if self.piece_of_text(v) {
                seen.borrow_mut().slices[*l as usize].push(v);
            }
        });
        let mut s = seen.into_inner();
        if s.slices.iter().all(|x| x.is_empty()) {
            return s.views;
        }
        let mut times = vec![0; n];
        ranges::assigned(&b.stmts, &mut |l| times[l as usize] += 1);
        for l in 0..n {
            let k = s.slices[l].len();
            let only = k > 0 && times[l] == k && !s.lookups[l].is_empty() && s.mentions[l] as usize == s.lookups[l].len() + k;
            if only && matches!(b.locals[l].store, Store::Plain) && self.c.t.sh(b.locals[l].ty) == STR && !b.params.contains(&(l as LocalId)) {
                s.views.extend(std::mem::take(&mut s.slices[l]));
                s.views.extend(std::mem::take(&mut s.lookups[l]));
            }
        }
        s.views
    }

    /// The function of the table that finds the value of this key, which the program is going to change
    pub fn finder(&self, k: &TE) -> &'static str {
        if self.f.keys.contains(&(k as *const TE)) && !switches::off("sought") { "seek" } else { "find" }
    }
    /// Does the loop change values of this table at pieces of a text? Then `seek` says whether looking ahead is worth it.
    pub fn seeks(&self, b: &[TS], table: LocalId) -> bool {
        let mut found = false;
        stmts::deep(b, &mut |_| {}, &mut |x| {
            let p = match &x.k {
                SX::Aug(p, ..) => p,
                SX::Set(p, v) if self.count_parts(p, v).is_some() => p,
                _ => return,
            };
            if let TX::Index(d, k) = &p.k {
                found |= matches!(d.k, TX::Local(l) if l == table) && matches!(self.k(d.ty), TyK::Dict(..)) && self.finder(k) == "seek";
            }
        });
        found
    }

    /// `s[i:i + n]` as a key: the text and n
    pub fn width<'t>(&self, e: &'t TE) -> Option<(&'t TE, &'t TE)> {
        let TX::Slice(b, [Some(lo), Some(hi), None]) = &e.k else { return None };
        let (TX::Local(i), TX::Bin(BinOp::Add, x, y)) = (&lo.k, &hi.k) else { return None };
        let whole = |t: &TE| self.k(t.ty) == TyK::Int(IntK::I64);
        if !self.f.keys.contains(&(e as *const TE)) || switches::off("sought") || !matches!(b.k, TX::Local(_)) || ![&**lo, &**hi, &**x, &**y].into_iter().all(whole) {
            return None;
        }
        match (&x.k, &y.k) {
            (TX::Local(j), _) if i == j => Some((b, y)),
            (_, TX::Local(j)) if i == j => Some((b, x)),
            _ => None,
        }
    }
}
