//! Tuples that nobody sees as a whole. `s, k = xs[i], y * w + i` computes all values before the first name changes, so the checker writes it over a
//! hidden tuple: `t = (xs[i], y * w + i); s = t.0; k = t.1`. The C compiler takes such a tuple apart again, but the passes on the typed tree (ranges.rs,
//! nest.rs, blocks.rs) follow variables, not parts of tuples. So a tuple variable that is only set to tuples of the program text, and only read part
//! by part, becomes one variable for each part here: `t0 = xs[i]; t1 = y * w + i; s = t0; k = t1`. Then the value goes straight to its variable
//! where no one can notice that it is set earlier: `s = xs[i]; k = y * w + i`. In `a, b = b, a` one hidden variable is left.
//! CYPRA_PAIRS=off switches it off.
use super::*;
use crate::check::constants::each_block;

/// Hidden variables of this kind may be part of a loop that runs in parallel, see `from_small`.
const PART: &str = "$in part";
/// How many statements lie between a hidden variable and its use at most
const FAR: usize = 64;

#[derive(Clone, Copy, Default)]
struct Seen {
    /// All places that name the variable, those that set it to a tuple in the text, and those that read one part
    all: u32,
    sets: u32,
    gets: u32,
}

impl Gen<'_> {
    pub fn split_pairs(&mut self) {
        if std::env::var("CYPRA_PAIRS").is_ok_and(|v| v == "off") {
            return;
        }
        for i in 0..self.c.insts.len() {
            let mut b = std::mem::take(&mut self.c.insts[i].body);
            let gen = self.c.insts[i].is_gen;
            // (a, b), c = (1, 2), 3: one level after the other
            for _ in 0..4 {
                let split = self.split(&mut b, gen);
                if !self.forward(&mut b) && !split {
                    break;
                }
            }
            self.c.insts[i].body = b;
        }
    }

    /// Variables for the parts of tuples
    fn split(&self, b: &mut Body, gen: bool) -> bool {
        let tuple = |l: &Local| match self.c.t.k(l.ty) {
            TyK::Tuple(v) if l.store == Store::Plain && !l.flag && !v.is_empty() && v.iter().all(|t| self.storable(*t)) => Some(v.clone()),
            _ => None,
        };
        let (mut parallel, mut tries) = (false, false);
        let types: Vec<Option<Vec<Ty>>> = b.locals.iter().map(tuple).collect();
        if types.iter().all(|t| t.is_none()) {
            return false;
        }
        let mut seen = vec![Seen::default(); b.locals.len()];
        let cell = std::cell::RefCell::new(&mut seen);
        stmts::deep(&b.stmts, &mut |e| match &e.k {
            TX::Local(l) => cell.borrow_mut()[*l as usize].all += 1,
            TX::Walrus(l, _) => cell.borrow_mut()[*l as usize].all += 1,
            TX::TupleGet(x, _) => if let TX::Local(l) = x.k { cell.borrow_mut()[l as usize].gets += 1 },
            _ => {}
        }, &mut |s| {
            let mut seen = cell.borrow_mut();
            match &s.k {
                SX::Set(TE { k: TX::Local(l), .. }, v) if types[*l as usize].as_ref().is_some_and(|t| self.spelled(v, t)) => seen[*l as usize].sets += 1,
                SX::ParFor { .. } => parallel = true,
                SX::Try { .. } => tries = true,
                _ => {}
            }
            named(s, &mut |l| seen[l as usize].all += 1);
        });
        let mut parts: HashMap<LocalId, Vec<LocalId>> = HashMap::new();
        for l in 0..b.locals.len() {
            let (x, s) = (&b.locals[l], seen[l]);
            let hidden = x.name.starts_with('$');
            // A variable of the program keeps its old value when an error comes in the middle of a tuple, and a parallel loop has to know its own ones.
            if s.sets == 0 || s.all != s.sets + s.gets || b.params.contains(&(l as LocalId)) || !hidden && (tries || parallel || gen) {
                continue;
            }
            let Some(types) = &types[l] else { continue };
            let sp = x.sp;
            let name = |k: usize| if hidden { format!("{PART}{k}") } else { format!("{}.{k}", b.locals[l].name) };
            let new: Vec<Local> = types.iter().enumerate().map(|(k, t)| Local { name: name(k), ty: *t, store: Store::Plain, sp, bits: 64, nonneg: false, writes: s.sets, flag: false }).collect();
            let first = b.locals.len() as LocalId;
            parts.insert(l as LocalId, (first..first + new.len() as LocalId).collect());
            b.locals.extend(new);
        }
        if parts.is_empty() {
            return false;
        }
        each_block(&mut b.stmts, &mut |e| {
            let TX::TupleGet(x, k) = &e.k else { return };
            let TX::Local(l) = x.k else { return };
            if let Some(p) = parts.get(&l) {
                e.k = TX::Local(p[*k as usize]);
            }
        });
        let locals = &mut b.locals;
        lists(&mut b.stmts, &mut |b| {
            if !b.iter().any(|s| set_of(s).is_some_and(|l| parts.contains_key(&l))) {
                return;
            }
            // What takes the place of a statement is looked at again: the value may bring statements along, which set another one of these variables.
            let mut todo = std::mem::take(b);
            todo.reverse();
            while let Some(s) = todo.pop() {
                let mut new = vec![];
                let Some(p) = set_of(&s).and_then(|l| Some((l, parts.get(&l)?.clone()))) else {
                    b.push(s);
                    continue;
                };
                let SX::Set(_, v) = s.k else { unreachable!() };
                if locals[p.0 as usize].name.starts_with('$') {
                    spell(v, &p.1, locals, &mut new);
                    todo.extend(new.into_iter().rev());
                    continue;
                }
                // p = (p[1], p[0]): the old parts are needed until all new ones are there
                let hidden: Vec<LocalId> = p.1.iter().map(|l| {
                    let x = Local { name: PART.into(), ..locals[*l as usize].clone() };
                    locals.push(x);
                    locals.len() as LocalId - 1
                }).collect();
                spell(v, &hidden, locals, &mut new);
                for (to, from) in p.1.iter().zip(hidden) {
                    let ty = locals[*to as usize].ty;
                    let var = |l: LocalId| TE { k: TX::Local(l), ty, sp: s.sp };
                    new.push(TS { k: SX::Set(var(*to), var(from)), sp: s.sp });
                }
                todo.extend(new.into_iter().rev());
            }
        });
        // A place that was overlooked would go on with an old value. Better no program than a wrong one.
        let left = std::cell::Cell::new(false);
        stmts::deep(&b.stmts, &mut |e| if let TX::Local(l) | TX::Walrus(l, _) = e.k { left.set(left.get() || parts.contains_key(&l)) }, &mut |_| {});
        assert!(!left.get(), "a tuple was taken apart only in part");
        true
    }
    fn storable(&self, t: Ty) -> bool {
        self.c.t.open_var(t).is_none() && !matches!(self.k(t), TyK::Unit | TyK::Never | TyK::Item(_))
    }

    /// Is it a tuple of the program text with parts of these types, or a choice between two of them?
    fn spelled(&self, e: &TE, types: &[Ty]) -> bool {
        match &e.k {
            TX::Tuple(v) => v.len() == types.len() && v.iter().zip(types).all(|(x, t)| self.c.t.sh(x.ty) == self.c.t.sh(*t)),
            TX::Cond(_, a, b) => self.spelled(a, types) && self.spelled(b, types),
            TX::Block(_, r) => self.spelled(r, types),
            _ => false,
        }
    }

    /// `h = value; ...; x = h` with a hidden variable h that is used only there: `x = value; ...`, when nothing in between knows x.
    fn forward(&self, b: &mut Body) -> bool {
        if !b.locals.iter().any(|l| l.name.starts_with('$')) {
            return false;
        }
        let mut uses = vec![0u32; b.locals.len()];
        let mut tries = false;
        {
            let uses = std::cell::RefCell::new(&mut uses);
            stmts::deep(&b.stmts, &mut |e| if let TX::Local(l) | TX::Walrus(l, _) = e.k { uses.borrow_mut()[l as usize] += 1 }, &mut |s| {
                tries |= matches!(s.k, SX::Try { .. });
                named(s, &mut |l| uses.borrow_mut()[l as usize] += 9);
            });
        }
        let locals = &b.locals;
        // set once, and read once
        let hidden = |l: LocalId| {
            let x = &locals[l as usize];
            uses[l as usize] == 2 && x.name.starts_with('$') && x.store == Store::Plain && !x.flag
        };
        let mut done = false;
        lists(&mut b.stmts, &mut |b| {
            let mut n = 0;
            while n < b.len() {
                if let Some(d) = self.source_of(&b[..=n], &hidden, locals, tries) {
                    let SX::Set(x, v) = b.remove(n).k else { unreachable!() };
                    let SX::Set(to, value) = &mut b[d].k else { unreachable!() };
                    let old = std::mem::replace(value, TE { k: TX::None, ty: UNIT, sp: v.sp });
                    *value = wrapped(v, old);
                    *to = x;
                    done = true;
                } else {
                    n += 1;
                }
            }
        });
        // [t0, t1] behind `t0 = 1; t1 = 2`: the list of a loop over a tuple
        each_block(&mut b.stmts, &mut |e| {
            let TX::Block(s, r) = &mut e.k else { return };
            let (TX::List(v) | TX::Tuple(v)) = &mut r.k else { return };
            let from = s.len().wrapping_sub(v.len());
            let same = |(s, x): (&TS, &TE)| set_of(s).is_some_and(|l| hidden(l) && self.core(x) == Some(l));
            if v.is_empty() || from > s.len() || !s[from..].iter().zip(&*v).all(same) {
                return;
            }
            for (s, x) in s.drain(from..).zip(v.iter_mut()) {
                let SX::Set(_, value) = s.k else { unreachable!() };
                let old = std::mem::replace(x, TE { k: TX::None, ty: UNIT, sp: s.sp });
                *x = wrapped(old, value);
            }
            done = true;
            if s.is_empty() {
                *e = std::mem::replace(&mut **r, TE { k: TX::None, ty: UNIT, sp: e.sp });
            }
        });
        done
    }
    /// The last statement is `x = h`: where is h set, when x can be set there?
    fn source_of(&self, b: &[TS], hidden: &dyn Fn(LocalId) -> bool, locals: &[Local], tries: bool) -> Option<usize> {
        let (last, before) = b.split_last()?;
        let SX::Set(TE { k: TX::Local(x), .. }, v) = &last.k else { return None };
        let h = self.core(v).filter(|h| hidden(*h) && h != x)?;
        if locals[*x as usize].store != Store::Plain {
            return None;
        }
        for (d, s) in before.iter().enumerate().rev().take(FAR) {
            let SX::Set(p, v) = &s.k else { return None };
            if matches!(p.k, TX::Local(l) if l == h) {
                return Some(d);
            }
            // a handler would see that x is set already
            if knows(s, *x) || tries && !(matches!(p.k, TX::Local(_)) && calm(v)) {
                return None;
            }
        }
        None
    }
    /// The variable that `e` only converts, in a way that cannot fail
    fn core(&self, e: &TE) -> Option<LocalId> {
        match &e.k {
            TX::Local(l) => Some(*l),
            TX::Some(x) | TX::Cast(x, false) => self.core(x),
            TX::Num(x) => {
                let safe = match (self.c.t.k(x.ty), self.c.t.k(e.ty)) {
                    (TyK::Int(a), TyK::Int(b)) => a.fits_in(*b),
                    (TyK::Int(_) | TyK::F32, TyK::F64) => true,
                    _ => false,
                };
                self.core(x).filter(|_| safe)
            }
            _ => None,
        }
    }
}

/// `parts = e` for an expression that is `spelled`
fn spell(e: TE, parts: &[LocalId], locals: &[Local], out: &mut Vec<TS>) {
    let sp = e.sp;
    match e.k {
        TX::Tuple(v) => {
            for (l, x) in parts.iter().zip(v) {
                out.push(TS { sp: x.sp, k: SX::Set(TE { k: TX::Local(*l), ty: locals[*l as usize].ty, sp: x.sp }, x) });
            }
        }
        TX::Cond(c, a, b) => {
            let (mut yes, mut no) = (vec![], vec![]);
            spell(*a, parts, locals, &mut yes);
            spell(*b, parts, locals, &mut no);
            out.push(TS { k: SX::If(*c, yes, no), sp });
        }
        TX::Block(s, r) => {
            out.extend(s);
            spell(*r, parts, locals, out);
        }
        _ => unreachable!("not a tuple"),
    }
}
/// `v`, a chain of conversions around a variable, around `x` instead
fn wrapped(mut v: TE, x: TE) -> TE {
    match &mut v.k {
        TX::Local(_) => x,
        TX::Some(y) | TX::Cast(y, _) | TX::Num(y) => {
            let old = std::mem::replace(&mut **y, TE { k: TX::None, ty: UNIT, sp: x.sp });
            **y = wrapped(old, x);
            v
        }
        _ => unreachable!("not a variable"),
    }
}
fn set_of(s: &TS) -> Option<LocalId> {
    match &s.k {
        SX::Set(TE { k: TX::Local(l), .. }, _) => Some(*l),
        _ => None,
    }
}
/// Can its computation not fail, and does it change nothing?
fn calm(e: &TE) -> bool {
    let mut ok = true;
    stmts::each_expr(e, &mut |e| ok &= matches!(e.k, TX::Local(_) | TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bool(_) | TX::None | TX::TupleGet(..) | TX::Tuple(_)));
    ok
}
/// Does the statement read or set the variable?
fn knows(s: &TS, x: LocalId) -> bool {
    let hit = std::cell::Cell::new(false);
    stmts::deep(std::slice::from_ref(s), &mut |e| if matches!(e.k, TX::Local(l) | TX::Walrus(l, _) if l == x) { hit.set(true) }, &mut |s| named(s, &mut |l| if l == x { hit.set(true) }));
    hit.get()
}
/// Variables that a statement names without an expression
fn named(s: &TS, f: &mut dyn FnMut(LocalId)) {
    match &s.k {
        SX::For(srcs, ..) => srcs.iter().flat_map(|s| &s.vars).filter(|v| **v != u32::MAX).for_each(|v| f(*v)),
        SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(f),
        SX::ParFor { var, captures, reductions, .. } => {
            f(*var);
            captures.iter().for_each(|l| f(*l));
            reductions.iter().for_each(|r| f(r.0));
        }
        _ => {}
    }
}
/// Calls `f` with every list of statements.
fn lists(b: &mut Vec<TS>, f: &mut dyn FnMut(&mut Vec<TS>)) {
    fn go(b: &mut Vec<TS>, f: &mut dyn FnMut(&mut Vec<TS>)) {
        f(b);
        for s in b {
            match &mut s.k {
                SX::If(_, x, y) | SX::While(_, x, y) | SX::For(_, x, y) => {
                    go(x, f);
                    go(y, f);
                }
                SX::ParFor { body, .. } | SX::Block(body) => go(body, f),
                SX::Arms(v) => v.iter_mut().for_each(|a| {
                    go(&mut a.binds, f);
                    go(&mut a.body, f);
                }),
                SX::Try { body, handlers, orelse, finally } => {
                    go(body, f);
                    handlers.iter_mut().for_each(|h| go(&mut h.body, f));
                    go(orelse, f);
                    go(finally, f);
                }
                SX::Expr(_) | SX::Return(_) | SX::Raise(_) | SX::Yield(_) | SX::Set(..) | SX::Aug(..) | SX::Break | SX::Continue => {}
            }
        }
    }
    go(b, f);
    each_block(b, &mut |e| if let TX::Block(s, _) = &mut e.k { go(s, f) });
}
