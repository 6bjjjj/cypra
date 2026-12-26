//! What a loop leaves as it is, and what follows for the code in front of it:
//! * `for x in xs[a:b]` walks over the list itself, without the copy, when nothing in the loop can change a list of this type;
//! * `x % n` and `x // n` with an `n` that stays the same need one division in front of the loop, and a multiplication for each `x` (bg_inv in gen.h).
use super::exprs::const_val;
use super::*;
use crate::ast::{BinOp, ClassKind};

/// A loop: what may change in it, itself and by calls, and the variables of the function that it sets
struct Round {
    ch: changes::Changes,
    locals: HashSet<LocalId>,
}

/// An `n` whose reciprocal is known: key of the expression, and the C variable
pub type Inverse = (String, String);

impl Gen<'_> {
    /// Everything that happens from the moment before the loop starts to its end: also what its header evaluates, and its own variables. What a call may change
    /// is for changes.rs to say, and for nobody else.
    fn round_of(&self, cond: Option<&TE>, srcs: &[LoopSrc], b: &[TS]) -> Round {
        let mut r = Round { ch: self.outside_changes(b), locals: HashSet::new() };
        r.ch.unknown |= srcs.iter().any(|x| matches!(x.kind, Src::Iter | Src::Chan));
        r.locals.extend(srcs.iter().flat_map(|x| &x.vars));
        ranges::assigned(b, &mut |l| _ = r.locals.insert(l));
        for e in cond.into_iter().chain(srcs.iter().flat_map(|s| &s.e)) {
            r.ch.add(&self.expr_changes(e));
            ranges::assigned(&[TS { k: SX::Expr(e.clone()), sp: e.sp }], &mut |l| _ = r.locals.insert(l));
        }
        r
    }

    /// The expressions in the header of a loop that have the same value whenever they are evaluated during the loop; of parts of lists, see below, those in them
    pub fn settled(&self, srcs: &[LoopSrc], b: &[TS]) -> HashSet<*const TE> {
        fn same(g: &Gen, e: &TE, ch: &Round) -> bool {
            match &e.k {
                TX::Int(_) => true,
                TX::Num(x) | TX::Neg(x) | TX::Cast(x, _) | TX::Unwrap(x, false) | TX::TupleGet(x, _) => same(g, x, ch),
                TX::Bin(_, a, b) => g.c.t.is_int(e.ty) && same(g, a, ch) && same(g, b, ch),
                TX::List(v) => v.iter().all(|x| same(g, x, ch)),
                _ => g.steady(e, ch).is_some(),
            }
        }
        let ch = self.round_of(None, srcs, b);
        let mut out = HashSet::new();
        for e in srcs.iter().flat_map(|s| &s.e) {
            match &e.k {
                TX::Slice(b, p) => out.extend(std::iter::once(&**b).chain(p.iter().flatten().map(|x| &**x)).filter(|x| same(self, x, &ch)).map(|x| x as *const TE)),
                _ if same(self, e, &ch) => _ = out.insert(e as *const TE),
                _ => {}
            }
        }
        out
    }

    // ---------------------------------------------------------------- for x in xs[a:b]

    /// Notes which of these sources are parts of lists that the loop leaves alone.
    pub fn find_views(&mut self, srcs: &[LoopSrc], b: &[TS]) {
        let part = |g: &Self, s: &LoopSrc| match (&s.e[0].k, s.kind) {
            (TX::Slice(x, p), Src::List | Src::RevList) if p[2].is_none() && matches!(g.c.t.k(x.ty), TyK::List(t) if !matches!(g.c.t.k(*t), TyK::Unit | TyK::Never)) => Some(x.ty),
            _ => None,
        };
        if off("parts") || !srcs.iter().any(|s| part(self, s).is_some()) {
            return;
        }
        // storing something in a dict with texts as keys changes no list, whatever its type is; what the other sources run may change one
        let ch = self.round_of(None, srcs, if self.fills_dict(b).is_some() { &[] } else { b });
        // a list that only this function knows keeps its memory when its variable gets another one, `xs = xs[2:]`
        let reused = |g: &Self, s: &LoopSrc| matches!(&s.e[0].k, TX::Slice(x, _) if g.own_list(x).is_some() && !matches!(x.k, TX::Local(l) if !ch.locals.contains(&l)));
        // a list that has its place in the frame, in an object or in static memory is made there again, by whatever variable gets the new one: such a list is short
        let placed = |g: &Self, s: &LoopSrc| matches!(&s.e[0].k, TX::Slice(x, _) if g.may_be_placed(x));
        for s in srcs {
            if !reused(self, s) && !placed(self, s) && part(self, s).is_some_and(|t| !ch.ch.unknown && !ch.ch.sizes.contains(&self.c.t.sh(t)) && !ch.ch.elems.contains(&self.c.t.sh(t))) && self.home_of(&s.e[0]).is_none() {
                self.f.views.insert(&s.e[0] as *const TE);
            }
        }
    }
    /// Such a part of a list: the C variables with the list, its first element and the number of elements
    pub fn view_parts(&mut self, o: &mut String, e: &TE) -> Option<(String, String, String)> {
        let (true, TX::Slice(b, p)) = (self.f.views.contains(&(e as *const TE)), &e.k) else { return None };
        let (x, ct) = (self.ex(b), self.cty(b.ty));
        let l = self.hidden(o, &ct, Some(b.ty), &x);
        let ends: Vec<String> = p[..2].iter().map(|e| match e {
            Some(e) => {
                let x = self.ex(e);
                self.hidden(o, "i64", None, &x)
            }
            None => "0".into(),
        }).collect();
        let has = p[0].is_some() as u8 | (p[1].is_some() as u8) << 1;
        let a = self.hidden(o, "i64", None, "0");
        let n = self.hidden(o, "i64", None, &format!("cy_slice1(CY_LEN({l}), {}, {}, {has}, &{a})", ends[0], ends[1]));
        Some((l, a, n))
    }
    /// The loop over it: first and number of its elements are fixed in front of the loop.
    pub fn view_source(&mut self, o: &mut String, s: &LoopSrc, var: Option<String>, conds: &mut Vec<String>, pre: &mut String, steps: &mut Vec<String>) -> bool {
        let Some((l, a, n)) = self.view_parts(o, &s.e[0]) else { return false };
        let i = self.hidden(o, "i64", None, &if s.kind == Src::List { "0".into() } else { format!("{n} - 1") });
        conds.push(if s.kind == Src::List { format!("{i} < {n}") } else { format!("{i} >= 0") });
        if let Some(v) = var {
            writeln!(pre, "{v} = {l}->data[{a} + {i}];").unwrap();
        }
        steps.push(format!("{i}{}", if s.kind == Src::List { "++" } else { "--" }));
        true
    }

    // ---------------------------------------------------------------- x % n

    /// Key of a whole number that is the same in every round. Reading it in front of the loop must be possible without any test.
    fn steady(&self, e: &TE, ch: &Round) -> Option<String> {
        let variable = |l: LocalId| {
            let v = &self.f.locals[l as usize];
            (v.store == Store::Plain && !v.flag && !self.f.esc.contains(&l) && !ch.locals.contains(&l) && !(l == 0 && self.f.self_ptr)).then(|| format!("v{l}"))
        };
        Some(match &e.k {
            TX::Local(l) => variable(*l)?,
            TX::Global { id, checked: false } if !ch.ch.unknown && !ch.ch.globals.contains(id) => format!("g{id}"),
            TX::Field(b, k, _) if self.c.kind_of(b.ty) == Some(ClassKind::Class) && !ch.ch.unknown && self.field_owner(b.ty, *k).is_some_and(|t| !ch.ch.fields.contains(&(t, *k))) && !self.late_somewhere(b.ty, *k) => format!("{}.{k}", self.steady(b, ch)?),
            TX::Op("len", v) if matches!(self.c.t.k(v[0].ty), TyK::List(_)) && !ch.ch.unknown && !ch.ch.sizes.contains(&self.c.t.sh(v[0].ty)) => format!("len({})", self.steady(&v[0], ch)?),
            _ => return None,
        })
    }
    /// Computes the reciprocals that a loop needs; `end_inverses` closes the block again.
    pub fn find_inverses(&mut self, o: &mut String, cond: Option<&TE>, srcs: &[LoopSrc], b: &[TS]) -> usize { self.inverses_in(o, cond, srcs, b, &[b]) }
    /// The same for the statements `from` of the loop, when the other ones are somewhere else
    pub fn inverses_in(&mut self, o: &mut String, cond: Option<&TE>, srcs: &[LoopSrc], b: &[TS], from: &[&[TS]]) -> usize {
        // generators jump into the middle of their loops
        if self.f.gen || off("inverse") {
            return 0;
        }
        let mut found: Vec<*const TE> = vec![];
        let cell = std::cell::RefCell::new(&mut found);
        let add = |op: BinOp, t: Ty, n: &TE| {
            if matches!(op, BinOp::Mod | BinOp::FloorDiv) && self.c.t.is_int(t) && const_val(n).is_none() {
                cell.borrow_mut().push(self.number(n));
            }
        };
        let pieces = std::cell::RefCell::new(vec![]);
        let mut look = |e: &TE| match &e.k {
            TX::Bin(op, _, n) => add(*op, e.ty, n),
            TX::Slice(..) if self.width(e).is_some() => pieces.borrow_mut().push(e as *const TE),
            _ => {}
        };
        cond.iter().for_each(|e| stmts::each_expr(e, &mut look));
        from.iter().for_each(|b| stmts::deep(b, &mut look, &mut |s| if let SX::Aug(p, op, n) = &s.k { add(*op, p.ty, n) }));
        let pieces = pieces.into_inner();
        if found.is_empty() && pieces.is_empty() {
            return 0;
        }
        let ch = self.round_of(cond, srcs, b);
        let mut n = 0;
        for e in pieces {
            // SAFETY: the pointers refer into `cond` and `b`
            let Some((s, k)) = self.width(unsafe { &*e }) else { continue };
            let Some(key) = self.width_key(s, k, &ch).filter(|k| !self.f.inverses.iter().any(|v| v.0 == *k)) else { continue };
            let (x, y, q) = (self.ex(s), self.ex(k), format!("q{}", self.id()));
            writeln!(o, "{}const BgWidth {q} = bg_width({x}, {y});", if n == 0 { "{ " } else { "" }).unwrap();
            self.f.inverses.push((key, q));
            n += 1;
        }
        for e in found {
            // SAFETY: the pointers refer into `cond` and `b`
            let e = unsafe { &*e };
            let Some(key) = self.steady(e, &ch).filter(|k| !self.f.inverses.iter().any(|v| v.0 == *k)) else { continue };
            // `x % n if n != 0 else 0`: what is known about n at its place need not be true in front of the loop, and bg_inv takes every number
            let check = std::mem::replace(&mut self.sites.check, false);
            let (x, q) = (self.ex(e), format!("q{}", self.id()));
            self.sites.check = check;
            writeln!(o, "{}const BgInv {q} = bg_inv((i64){x});", if n == 0 { "{ " } else { "" }).unwrap();
            self.f.inverses.push((key, q));
            n += 1;
        }
        n
    }
    pub fn end_inverses(&mut self, o: &mut String, n: usize) {
        if n > 0 {
            o.push_str("}\n");
            self.f.inverses.truncate(self.f.inverses.len() - n);
        }
    }
    /// The C variable with the reciprocal of `n`
    pub fn inverse(&self, n: &TE) -> Option<String> {
        if self.f.inverses.is_empty() {
            return None;
        }
        let key = self.steady(self.number(n), &Round { ch: Default::default(), locals: HashSet::new() })?;
        self.f.inverses.iter().find(|v| v.0 == key).map(|v| v.1.clone())
    }
    fn width_key(&self, s: &TE, n: &TE, ch: &Round) -> Option<String> {
        let n = const_val(n).map(|v| v.to_string()).or_else(|| self.steady(n, ch))?;
        Some(format!("{}[{n}]", self.steady(s, ch)?))
    }
    /// The C variable with the masks for a piece of a text, see keys.rs
    pub fn width_of(&self, e: &TE) -> Option<String> {
        if self.f.inverses.is_empty() {
            return None;
        }
        let (s, n) = self.width(e)?;
        let key = self.width_key(s, n, &Round { ch: Default::default(), locals: HashSet::new() })?;
        self.f.inverses.iter().find(|v| v.0 == key).map(|v| v.1.clone())
    }
    /// The number without conversions between sizes of whole numbers: these either keep the value or raise
    fn number<'a>(&self, e: &'a TE) -> &'a TE {
        match &e.k {
            TX::Num(x) if self.c.t.is_int(x.ty) && self.c.t.is_int(e.ty) => self.number(x),
            _ => e,
        }
    }
}
