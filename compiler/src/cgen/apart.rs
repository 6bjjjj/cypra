//! Elements side by side. In
//!
//!     for j in range(m):
//!         s = 0.0
//!         for k in range(n): s += a[i, k] * b[k, j]
//!         c[i, j] = s
//!
//! the C compiler cannot use vectors: the additions of one sum have an order, and another order gives other digits. But the sums of different j
//! have nothing to do with one another. So 64 of them run at the same time: every statement is done for all 64 elements before the next one
//! begins, and the loop over k runs once for all of them. Each sum still gets its own additions in its own order: the result is the same to the
//! last bit. The variables of an element become arrays of 64 (`s1_9[64]`), and the C compiler makes vectors of the short loops over them. In
//! the example the matrix b is read along its rows then, too, and not down its columns.
//!
//! A loop without an inner loop gains, too, when it divides: `r[i] = a[i] / b[i]` may raise in every round, so the C compiler makes no vectors of
//! it. Here all 64 quotients are computed before the first of them is stored.
//!
//! When may that be done? When no element sees anything of another one:
//! * every variable that the body sets gets its value in the same round before it is read (`rounds_apart`), or only collects with `|=`, `&=`, min
//!   or max, where neither the order counts nor whether something is collected twice (`gathers`), and
//! * what is stored is read by nobody else: the loops of @gpu functions promise that, and for others `rounds_apart` looks at every index.
//! Everything that is stored comes last. An error cannot show itself in between: a divisor that is 0 is only remembered, and when there was one,
//! nothing has been stored yet, the ordinary loop takes over at the first of the 64 elements and raises at the right one.
//!
//! A loop with few turns, as many as the program says (`for k in range(8)` over the lanes of a vector), is one block of that size.
//!
//! The statements themselves are written by the ordinary generator. What it writes is looked at afterwards: with any call that may raise or that
//! this file does not know, the loop stays as it is. When a variable of the loop is used after it, the last round is left to the ordinary loop, so that
//! it holds the right value. CYPRA_LANES=off switches all of this off, CYPRA_LANES=why tells why a loop stays as it is.
use super::stmts::{deep, each_expr, walk};
use super::*;
use crate::ast::BinOp;

/// Elements at a time: with fewer, the short loops wait for what they have just stored; more bring nothing.
const SIDE: usize = 64;
/// The same where each round of the inner loop reads another row of a matrix, as in s += a[i, k] * b[k, j]: a piece of a row that is long enough for the
/// processor to fetch it ahead. The sums no longer fit into registers, so that ROUNDS rounds go together to load and store them once.
/// (Measured with a product of 1024 x 1024, median of 40 rounds in turns, million cycles: 128: 243, 256: 260, 512: 226, 1024: 199, exchanged by hand: 226.)
const ROW: usize = 1024;
const ROUNDS: usize = 4;
/// Inner loops with fewer rounds than this, all together, are unrolled by the C compiler, and then it finds the vectors by itself.
const FEW: i64 = 33;
/// A rest with fewer elements goes one by one.
const LEAST: usize = 4;

/// Why a loop stays as it is, for CYPRA_LANES=why
fn no<T>(why: &str) -> Option<T> {
    if std::env::var("CYPRA_LANES").is_ok_and(|x| x == "why") { eprintln!("lanes: {why}"); }
    None
}

/// What `rounds_apart` found out about the rounds of a loop
#[derive(Default, Debug)]
pub struct Apart {
    /// Variables that a round sets
    pub sets: HashSet<LocalId>,
    /// Variables with the lists or arrays that it stores into, each round into places of its own
    pub stores: HashSet<LocalId>,
    /// Variables that the rounds only collect in, see `gathers`: they are not in `sets`
    pub gathers: HashSet<LocalId>,
}

enum Item<'a> {
    /// Statements that each element does for itself
    Each(Vec<&'a TS>),
    /// A statement that is the same for all elements
    Once(&'a TS),
    /// A loop with the same rounds for all elements
    Loop(&'a LoopSrc, Vec<Item<'a>>),
    /// The value that a statement stores, which may raise, and then the store itself; with a number for its array
    Value(&'a TS, usize),
    Put(&'a TS, usize),
}
pub struct Lanes<'a> {
    items: Vec<Item<'a>>,
    /// Variables with a value for each element
    varying: HashSet<LocalId>,
    /// Those that carry a value from one item to another
    kept: HashSet<LocalId>,
    /// Elements at a time
    side: usize,
    /// They are all rounds of the loop, see `few_turns`
    all: bool,
}

impl Lanes<'_> {
    pub fn side(&self) -> usize { self.side }
}

/// The variable that a place belongs to, and whether an element of a list is stored instead of the variable
pub(super) fn root(p: &TE) -> Option<(LocalId, bool)> {
    match &p.k {
        TX::Local(l) => Some((*l, false)),
        TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) => root(b),
        TX::Index(b, i) => match (&b.k, &i.k) {
            (TX::Local(l), _) => Some((*l, true)),
            (_, TX::Op("gpu.look" | "gpu.touch", v)) => match &v.get(1)?.k {
                TX::Call(_, a) => if let TX::Local(l) = a.first()?.k { Some((l, true)) } else { None },
                _ => None,
            },
            _ => None,
        },
        _ => None,
    }
}
/// The numbers of an index: `i` of xs[i], `i` and `j` of an array's a[i, j]
pub(super) fn numbers(i: &TE) -> Vec<&TE> {
    let at = match &i.k {
        TX::Op("gpu.look" | "gpu.touch", v) => match v.get(1).map(|x| &x.k) {
            Some(TX::Call(_, a)) if a.len() > 1 => &a[1],
            _ => i,
        },
        _ => i,
    };
    if let TX::Tuple(v) = &at.k { v.iter().collect() } else { vec![at] }
}
fn any_of(e: &TE, set: &HashSet<LocalId>) -> bool {
    let mut hit = false;
    each_expr(e, &mut |x| if let TX::Local(l) = x.k { hit |= set.contains(&l) });
    hit
}
/// `f` for the expressions of a statement, without the statements in it. A place that is only set counts without its variable.
fn reads(s: &TS, f: &mut dyn FnMut(&TE)) {
    match &s.k {
        SX::Set(p, v) => {
            f(v);
            let mut p = p;
            while let TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) = &p.k { p = b; }
            if !matches!(p.k, TX::Local(_)) { f(p); }
        }
        _ => walk(s, f, &mut |_| {}),
    }
}
/// Which of the variables `of` may be read before the statements have set them? `sure` collects those that are certainly set at the end; with
/// `run` a loop counts as if it had at least one round.
pub(super) fn open_reads(b: &[&TS], of: &HashSet<LocalId>, sure: &mut HashSet<LocalId>, run: bool, open: &mut HashSet<LocalId>) {
    for s in b {
        let mut late = vec![];
        reads(s, &mut |e| each_expr(e, &mut |x| if let TX::Local(l) = x.k { late.push(l) }));
        open.extend(late.into_iter().filter(|l| of.contains(l) && !sure.contains(l)));
        let list = |b: &'_ [TS]| -> Vec<*const TS> { b.iter().map(|s| s as *const TS).collect() };
        // SAFETY: the statements live as long as `b`
        let part = |v: Vec<*const TS>, sure: &mut HashSet<LocalId>, open: &mut HashSet<LocalId>| open_reads(&v.iter().map(|s| unsafe { &**s }).collect::<Vec<_>>(), of, sure, run, open);
        match &s.k {
            SX::Set(p, _) => match &p.k {
                TX::Local(l) => { sure.insert(*l); }
                // one field of a value: the others stay as they were
                _ => if let Some((l, false)) = root(p) { if of.contains(&l) && !sure.contains(&l) { open.insert(l); } },
            },
            SX::If(_, a, e) => {
                let (mut x, mut y) = (sure.clone(), sure.clone());
                part(list(a), &mut x, open);
                part(list(e), &mut y, open);
                *sure = x.intersection(&y).copied().collect();
            }
            SX::For(srcs, a, e) => {
                let mut x = sure.clone();
                x.extend(srcs.iter().flat_map(|s| &s.vars).filter(|v| **v != u32::MAX));
                part(list(a), &mut x, open);
                if run { *sure = x; }
                part(list(e), &mut sure.clone(), open);
            }
            SX::While(_, a, e) => {
                part(list(a), &mut sure.clone(), open);
                part(list(e), &mut sure.clone(), open);
            }
            SX::Block(a) => part(list(a), sure, open),
            _ => {}
        }
    }
}
fn refs(b: &[TS]) -> Vec<&TS> { b.iter().collect() }

impl Gen<'_> {
    /// How far `e` moves when the variable v goes on by 1. None: not by the same number each time. `moves`: what else changes from round to round
    pub(super) fn moves_by(&self, e: &TE, v: LocalId, moves: &HashSet<LocalId>) -> Option<i64> {
        match &e.k {
            TX::Local(l) if *l == v => Some(1),
            TX::Num(x) if self.c.t.is_int(x.ty) && self.c.t.is_int(e.ty) => self.moves_by(x, v, moves),
            TX::Bin(BinOp::Add, a, b) => self.moves_by(a, v, moves)?.checked_add(self.moves_by(b, v, moves)?),
            TX::Bin(BinOp::Sub, a, b) => self.moves_by(a, v, moves)?.checked_sub(self.moves_by(b, v, moves)?),
            TX::Bin(BinOp::Mul, a, b) => match (self.moves_by(a, v, moves)?, self.moves_by(b, v, moves)?, exprs::const_val(a), exprs::const_val(b)) {
                (0, 0, ..) => Some(0),
                (x, 0, _, Some(k)) => x.checked_mul(i64::try_from(k).ok()?),
                (0, x, Some(k), _) => x.checked_mul(i64::try_from(k).ok()?),
                _ => None,
            },
            _ => {
                let mut still = true;
                each_expr(e, &mut |x| if let TX::Local(l) = x.k { still &= l != v && !moves.contains(&l) });
                still.then_some(0)
            }
        }
    }

    /// Do the rounds of a loop over `v` with the statements `b` have nothing to do with one another? Then they may run in any order, also in pieces.
    /// Every variable that a round sets is set in this round before it is read, functions that it calls change nothing, and a list that it stores into
    /// is only used at one place, which is another one in every round. Two variables may still hold the same list: that has to be tested when the
    /// program runs. What may raise an error, or ends the loop, is not looked at.
    pub(super) fn rounds_apart(&self, v: LocalId, b: &[TS]) -> Option<Apart> {
        let mut r = Apart { sets: self.own_locals(v, b)?, stores: HashSet::new(), gathers: self.gathers(b) };
        // stores: variable -> the index, as text
        let mut places: HashMap<LocalId, Vec<&TE>> = HashMap::new();
        let mut ok = true;
        let found = std::cell::RefCell::new(&mut places);
        deep(b, &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k {
            match root(p) {
                Some((l, true)) => {
                    let mut p = p;
                    while let TX::Field(b, ..) = &p.k { p = b; }
                    // SAFETY: a part of `b`, which outlives this function
                    let p: &TE = unsafe { &*(p as *const TE) };
                    if let TX::Index(_, i) = &p.k { found.borrow_mut().entry(l).or_default().push(i) } else { ok = false }
                }
                Some((_, false)) => {}
                None => ok = false,
            }
        });
        let mut moves = r.sets.clone();
        moves.remove(&v);
        for (l, at) in &places {
            let first = numbers(at[0]);
            // one of the numbers goes on with v, and the others stay
            let steps: Option<Vec<i64>> = first.iter().map(|x| self.moves_by(x, v, &moves)).collect();
            if !steps.is_some_and(|s| s.iter().any(|k| *k != 0)) || r.sets.contains(l) { return None; }
            let key = self.place_key(&first)?;
            // every use of the variable is an element at this place, or a question for its length or shape
            let mut only = true;
            deep_places(b, &mut |e| only &= self.only_at(e, *l, &key));
            if !only { return None; }
        }
        r.stores = places.keys().copied().collect();
        ok.then_some(r)
    }
    /// Is the list in l only used as `l[key]` here?
    fn only_at(&self, e: &TE, l: LocalId, key: &str) -> bool {
        match &e.k {
            TX::Local(x) => *x != l,
            TX::Index(_, i) if root(e) == Some((l, true)) => self.place_key(&numbers(i)).as_deref() == Some(key) && numbers(i).iter().all(|x| self.only_at(x, l, key)),
            TX::Field(x, ..) if matches!(x.k, TX::Local(m) if m == l) => !self.is_ptr(e.ty), // its size or shape
            TX::Op("len", x) if matches!(x[0].k, TX::Local(m) if m == l) => true,
            TX::Block(..) => false,
            _ => {
                let mut ok = true;
                stmts::walk_expr(e, &mut |x| ok &= self.only_at(x, l, key), &mut |_| {});
                ok
            }
        }
    }
    /// Does the expression change nothing, and is everything that it calls known?
    fn changes_nothing(&self, e: &TE) -> bool {
        let known = match &e.k {
            TX::Walrus(..) | TX::WalrusGlobal(..) | TX::Block(..) | TX::Spawn(_) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallFn(..) | TX::Global { checked: true, .. } => false,
            // an element that is reached by its address: the function that would find its place is not called
            TX::Index(_, i) if self.sure.contains(&e.sp) && root(e).is_some_and(|(l, _)| self.direct.contains(&l)) => return numbers(i).iter().all(|x| self.changes_nothing(x)),
            // the elements of a gpu array as a list: the loop has waited for the card before it began
            TX::Call(i, _) if self.calm && self.list_views.get(self.canon_of(*i) as usize) == Some(&true) => true,
            TX::New(Some(i), ..) => self.is_struct(e.ty) && self.fills.get(self.canon_of(*i) as usize) == Some(&true),
            TX::Call(i, _) => { let c = self.call_changes(self.canon_of(*i)); !c.unknown && !c.allocates && c.elems.is_empty() && c.sizes.is_empty() && c.fields.is_empty() && c.globals.is_empty() }
            _ => { let mut c = changes::Changes::default(); self.expr_change(&mut c, e); !c.unknown && !c.allocates && c.elems.is_empty() && c.sizes.is_empty() && c.fields.is_empty() && c.globals.is_empty() }
        };
        let all = std::cell::Cell::new(known);
        stmts::walk_expr(e, &mut |x| all.set(all.get() && self.changes_nothing(x)), &mut |_| all.set(false));
        all.get()
    }
    fn place_key(&self, v: &[&TE]) -> Option<String> { v.iter().map(|x| self.nest_key(x)).collect::<Option<Vec<_>>>().map(|v| v.join(",")) }

    /// A variable, a part of a value in a variable, or an element of a list or gpu array, but nothing that an object or a dictionary holds
    fn round_place(&self, p: &TE) -> bool {
        match &p.k {
            TX::Local(_) => true,
            TX::Field(b, ..) => self.is_struct(b.ty) && self.round_place(b),
            TX::TupleGet(b, _) => self.round_place(b),
            TX::Index(b, _) => matches!(self.c.t.k(b.ty), TyK::List(_)) && root(p).is_some(),
            _ => false,
        }
    }
    /// Whole numbers and bools that appear only in statements like `flags |= x` or `most = max(most, x)`, written as an operation on the variable
    fn gathers(&self, b: &[TS]) -> HashSet<LocalId> {
        let (mut uses, mut own): (HashMap<LocalId, usize>, HashMap<LocalId, usize>) = Default::default();
        let own_ = std::cell::RefCell::new(&mut own);
        deep(b, &mut |e| if let TX::Local(l) = e.k { *uses.entry(l).or_default() += 1 }, &mut |s| {
            // the variable, the operation, and how often the statement names the variable
            let (l, ty, op, n) = match &s.k {
                SX::Aug(TE { k: TX::Local(l), ty, .. }, op, _) => (*l, *ty, *op, 1),
                SX::Set(TE { k: TX::Local(l), ty, .. }, TE { k: TX::Bin(op, x, _), .. }) if matches!(x.k, TX::Local(m) if m == *l) => (*l, *ty, *op, 2),
                _ => return,
            };
            if matches!(op, BinOp::Or | BinOp::And | BinOp::Min | BinOp::Max) && !self.c.t.is_float(ty) { *own_.borrow_mut().entry(l).or_default() += n; }
        });
        own.iter().filter(|(l, n)| uses.get(l) == Some(n)).map(|(l, _)| *l).collect()
    }
    /// The variables that a round sets, when each is set before it is read and nothing but variables and elements of lists changes
    fn own_locals(&self, v: LocalId, b: &[TS]) -> Option<HashSet<LocalId>> {
        let mut sets = HashSet::new();
        ranges::assigned(b, &mut |l| { sets.insert(l); });
        let ok = std::cell::Cell::new(!sets.contains(&v));
        deep_places(b, &mut |e| ok.set(ok.get() && self.changes_nothing(e)));
        deep(b, &mut |_| {}, &mut |s| ok.set(ok.get() && match &s.k {
            SX::Set(p, _) | SX::Aug(p, ..) => self.round_place(p),
            SX::If(..) | SX::For(..) | SX::While(..) | SX::Block(_) | SX::Break | SX::Continue => true,
            _ => false,
        }));
        let plain = |l: &LocalId| { let x = &self.f.locals[*l as usize]; x.store == Store::Plain && !x.flag && !self.f.esc.contains(l) && !self.by_ref.contains(&(self.f.inst, *l)) };
        if !sets.iter().all(plain) { return None; }
        let gathers = self.gathers(b);
        sets.retain(|l| !gathers.contains(l));
        let (mut sure, mut open) = (HashSet::new(), HashSet::new());
        open_reads(&refs(b), &sets, &mut sure, false, &mut open);
        (ok.get() && open.is_empty()).then_some(sets)
    }

    /// Numbers, and values that are made of numbers: the paths to them and their C types
    fn number_parts(&mut self, t: Ty, path: &str, out: &mut Vec<(String, String)>) -> bool {
        match self.k(t) {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool => { let ct = self.cty(t); out.push((path.into(), ct)); true }
            TyK::Tuple(v) => v.iter().enumerate().all(|(i, x)| self.number_parts(*x, &format!("{path}.f{i}"), out)),
            TyK::Adt(..) if self.is_struct(t) => {
                let Ok(ci) = self.c.class_inst(t) else { return false };
                let f: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                !f.is_empty() && f.iter().enumerate().all(|(i, x)| self.number_parts(*x, &format!("{path}.f{i}"), out))
            }
            _ => false,
        }
    }

    /// Can 64 rounds of the loop over `v` run side by side, and does it pay? `last`: what the variables hold after the loop matters.
    pub(super) fn find_lanes<'a>(&mut self, v: LocalId, b: &'a [TS], last: bool) -> Option<Lanes<'a>> {
        if self.f.gen || self.f.lane || std::env::var("CYPRA_LANES").is_ok_and(|x| x == "off") { return None; }
        let Some(sets) = self.own_locals(v, b) else { return no("a round uses a variable before it sets it, or calls something") };
        if last {
            // a variable that only some of the elements set would have to remember the last of them
            let mut sure = HashSet::new();
            open_reads(&refs(b), &sets, &mut sure, true, &mut HashSet::new());
            if !sets.iter().all(|l| sure.contains(l)) { return no("only some rounds set a variable"); }
        }
        // what differs between the elements
        let (mut varying, gathers) = (HashSet::from([v]), self.gathers(b));
        fn spread(b: &[TS], under: bool, set: &mut HashSet<LocalId>) {
            for s in b {
                match &s.k {
                    SX::Set(p, e) | SX::Aug(p, _, e) => if let Some((l, false)) = root(p) { if under || any_of(e, set) { set.insert(l); } },
                    SX::If(c, a, e) => { let u = under || any_of(c, set); spread(a, u, set); spread(e, u, set) }
                    SX::For(srcs, a, e) => { if under { set.extend(srcs.iter().flat_map(|s| &s.vars)); } spread(a, under, set); spread(e, under, set) }
                    SX::Block(a) => spread(a, under, set),
                    _ => {}
                }
            }
        }
        loop {
            let n = varying.len();
            spread(b, false, &mut varying);
            varying.retain(|l| !gathers.contains(l));
            if varying.len() == n { break; }
        }
        for l in &varying {
            if !self.number_parts(self.f.locals[*l as usize].ty, "", &mut vec![]) { return no("a variable that is not made of numbers"); }
        }
        let Some(items) = self.items(b, &varying, true) else { return no("a statement that is neither the same for all nor simple") };
        // Everything that is stored comes last.
        let Some(first) = items.iter().position(|i| matches!(i, Item::Each(b) if b.iter().any(|s| stores(s)))) else { return no("nothing is stored") };
        if !items[first..].iter().all(|i| matches!(i, Item::Each(_))) { return no("something follows a store"); }
        let items = self.values_first(items, first)?;
        // which variables carry a value from one item to another, and is there a sum in an inner loop?
        let (mut kept, mut sums) = (HashSet::new(), false);
        carried(&items, &varying, false, &mut kept, &mut sums);
        kept.remove(&v);
        let mut divides = false;
        deep(b, &mut |e| divides |= self.may_be_zero(e), &mut |_| {});
        if !sums && !divides { return no("no sums in an inner loop and no division"); }
        if !divides && self.rounds_of(&items).is_some_and(|n| n < FEW) { return no("few rounds inside, which the C compiler unrolls"); }
        if !self.near_in_memory(&items, v, &varying, false) { return no("elements that are far apart in memory"); }
        let side = if self.goes_by_rows(&items, v) { ROW } else { SIDE };
        Some(Lanes { items, varying, kept, side, all: false })
    }
    /// The number of turns of a loop over `range` when it is known now and small enough for one block
    fn few_turns(&self, s: &LoopSrc) -> Option<usize> {
        let n = usize::try_from(exprs::const_val(&s.e[1])? - exprs::const_val(&s.e[0])?).ok()?;
        (LEAST..=SIDE).contains(&n).then_some(n)
    }
    /// One block for all `n` rounds. What follows the first store becomes one short loop: the C compiler would unroll several with little in each of
    /// them before it looks for vectors.
    fn in_one_block(l: &mut Lanes, n: usize, v: LocalId) {
        let mut items: Vec<Item> = vec![];
        for i in std::mem::take(&mut l.items) {
            match (items.last_mut(), i) {
                (Some(Item::Each(x)), Item::Each(y)) if x.iter().any(|s| stores(s)) => x.extend(y),
                (_, i) => items.push(i),
            }
        }
        l.kept.clear();
        carried(&items, &l.varying, false, &mut l.kept, &mut false);
        l.kept.remove(&v);
        (l.items, l.side, l.all) = (items, n, true);
    }
    /// Is there an inner loop whose rounds each read another row of a matrix, b[k, j] or b[k * m + j], from left to right with the elements?
    fn goes_by_rows(&self, items: &[Item], v: LocalId) -> bool {
        items.iter().any(|i| match i {
            Item::Loop(src, b) => {
                let mut hit = false;
                if let (Some(k), [Item::Each(b)]) = (self.counting(src), &b[..]) {
                    let none = HashSet::new();
                    b.iter().for_each(|s| deep(std::slice::from_ref(*s), &mut |e| if let TX::Index(_, i) = &e.k {
                        let at = numbers(i);
                        let Some((last, rows)) = at.split_last() else { return };
                        let row = rows.iter().any(|x| any_of(x, &HashSet::from([k]))) || any_of(last, &HashSet::from([k])) && self.moves_by(last, k, &none).is_none_or(|n| n.unsigned_abs() >= SIDE as u64);
                        hit |= row && self.moves_by(last, v, &none) == Some(1) && !rows.iter().any(|x| any_of(x, &HashSet::from([v])));
                    }, &mut |_| {}));
                }
                hit || self.goes_by_rows(b, v)
            }
            _ => false,
        })
    }
    /// A division of floats by something that may be 0
    fn may_be_zero(&self, e: &TE) -> bool { matches!(&e.k, TX::Bin(BinOp::Div, _, d) if self.c.t.is_float(e.ty) && !matches!(d.k, TX::Float(_) | TX::Int(_))) }
    /// Statements that store and may raise are divided: first the values of all of them, and when nothing has raised, the stores. From `first` on
    /// the items store.
    fn values_first<'a>(&self, mut items: Vec<Item<'a>>, first: usize) -> Option<Vec<Item<'a>>> {
        let raises = |s: &TS| { let mut r = false; deep(std::slice::from_ref(s), &mut |e| r |= self.may_be_zero(e), &mut |_| {}); r };
        let rest: Vec<&'a TS> = items[first..].iter().flat_map(|i| if let Item::Each(v) = i { v.clone() } else { vec![] }).collect();
        if !rest.iter().any(|s| raises(s)) { return Some(items); }
        items.truncate(first);
        // the lists that have been stored into so far: a value that is computed earlier must not read them
        let mut stored: HashSet<LocalId> = HashSet::new();
        let mut types = HashSet::new();
        let mut puts = vec![];
        for (n, s) in rest.iter().enumerate() {
            let (p, v) = match &s.k {
                SX::Set(p, v) => (p, v),
                SX::Aug(p, BinOp::Add | BinOp::Sub | BinOp::Mul, v) => (p, v),
                _ => return no("a statement after a store that is not a store"),
            };
            let Some((l, true)) = root(p) else { return no("a variable is set after a store that may raise") };
            if raises(s) {
                let mut divided = false;
                each_expr(p, &mut |e| divided |= self.may_be_zero(e));
                // two variables may hold the same list, except for the arrays of a @gpu loop
                let mut read = false;
                each_expr(v, &mut |e| if let TX::Index(b, _) = &e.k { read |= !self.f.side && types.contains(&self.c.t.sh(b.ty)) });
                if divided || read || any_of(v, &stored) { return no("a value depends on what has been stored just before"); }
                items.push(Item::Value(s, n));
                puts.push(Item::Put(s, n));
            } else {
                puts.push(Item::Each(vec![s]));
            }
            stored.insert(l);
            types.insert(self.c.t.sh(self.f.locals[l as usize].ty));
        }
        items.extend(puts);
        Some(items)
    }
    /// The rounds of the inner loops, when they are known now
    fn rounds_of(&self, items: &[Item]) -> Option<i64> {
        let mut most = 1;
        for i in items {
            if let Item::Loop(s, b) = i {
                let n = match s.kind {
                    Src::Range => match (exprs::const_val(&s.e[0]), exprs::const_val(&s.e[1])) { (Some(a), Some(b)) => i64::try_from(b - a).ok()?, _ => return None },
                    _ => return None,
                };
                most = most.max(n.max(0).saturating_mul(self.rounds_of(b)?));
            }
        }
        Some(most)
    }
    /// In the inner loops the elements must read what is the same for all of them, or what lies side by side in memory.
    fn near_in_memory(&self, items: &[Item], v: LocalId, varying: &HashSet<LocalId>, inside: bool) -> bool {
        let mut moves = varying.clone();
        moves.remove(&v);
        items.iter().all(|i| match i {
            Item::Each(b) if inside => {
                let ok = std::cell::Cell::new(true);
                for s in b {
                    deep(std::slice::from_ref(*s), &mut |e| if let TX::Index(_, i) = &e.k {
                        let at = numbers(i);
                        let steps: Option<Vec<i64>> = at.iter().map(|x| self.moves_by(x, v, &moves)).collect();
                        let good = steps.is_some_and(|k| { let (last, rest) = k.split_last().unwrap(); (0..=1).contains(last) && rest.iter().all(|k| *k == 0) });
                        ok.set(ok.get() && good);
                    }, &mut |_| {});
                }
                ok.get()
            }
            Item::Loop(_, b) => self.near_in_memory(b, v, varying, true),
            _ => true,
        })
    }

    fn items<'a>(&self, b: &'a [TS], varying: &HashSet<LocalId>, top: bool) -> Option<Vec<Item<'a>>> {
        let mut out: Vec<Item<'a>> = vec![];
        for s in b {
            let mut same = true;
            deep(std::slice::from_ref(s), &mut |e| if let TX::Local(l) = e.k { same &= !varying.contains(&l) }, &mut |_| {});
            match &s.k {
                SX::Block(x) => out.extend(self.items(x, varying, top)?),
                SX::For(srcs, inner, e) => {
                    let [src] = &srcs[..] else { return None };
                    let step = matches!(src.kind, Src::List) || src.kind == Src::Range && matches!(src.e[2].k, TX::Int(_));
                    if !e.is_empty() || !step || src.e.iter().any(|x| any_of(x, varying)) || src.vars.iter().any(|l| varying.contains(l)) { return None; }
                    out.push(Item::Loop(src, self.items(inner, varying, false)?));
                }
                _ if same && !stores(s) && simple(s) => out.push(Item::Once(s)),
                SX::Set(..) | SX::Aug(..) | SX::If(..) if simple(s) => {
                    let store = stores(s);
                    if store && !top { return None; }
                    match out.last_mut() {
                        // what stores begins an item of its own: before it is the last chance to find an error
                        Some(Item::Each(v)) if !store || stores(v.last().unwrap()) => v.push(s),
                        _ => out.push(Item::Each(vec![s])),
                    }
                }
                _ => return None,
            }
        }
        Some(out)
    }

    /// The loop over full blocks and what is left of them, from the C variable `i` up to `end`. What it does not do is left to the ordinary loop behind it.
    pub(super) fn lane_blocks(text: &str, i: &str, end: &str, side: usize) -> String {
        let rest = text.replace(&format!("l_ < {side};"), "l_ < m_;");
        // an error leaves the first loop early: then the ordinary loop has to find it
        format!("for (; {i} + {side} <= {end}; {i} += {side}) {{\n{text}}}\nif ({i} + {LEAST} <= {end} && {i} + {side} > {end}) do {{\nconst int m_ = (int)({end} - {i});\n{rest}{i} = {end};\n}} while (0);\n")
    }
    /// Is one of these variables used in the body of the function or parallel loop outside of the statements `b`?
    pub(super) fn used_outside(&self, b: &[TS], sets: &HashSet<LocalId>) -> bool {
        fn count(b: &[TS], sets: &HashSet<LocalId>) -> usize {
            let mut n = 0;
            deep(b, &mut |e| if let TX::Local(l) = e.k { n += sets.contains(&l) as usize; }, &mut |_| {});
            n
        }
        // SAFETY: `function` and `par_for` set it for the time in which they write the body
        let whole = unsafe { &*self.f.body_now.expect("the body of a function") };
        count(whole, sets) != count(b, sets)
    }

    /// The code for 64 elements, the first of which is `first`. It belongs into a loop: `break` leaves the rest to the ordinary loop.
    pub(super) fn write_lanes(&mut self, v: LocalId, first: &str, l: &Lanes) -> Option<String> {
        let side = l.side;
        let mut o = String::from("i32 bad_ = 0;\n");
        let id = self.id();
        let mut kept: Vec<LocalId> = l.kept.iter().copied().collect();
        kept.sort();
        for k in &kept {
            for (i, (_, ct)) in self.lane_parts(*k).iter().enumerate() { writeln!(o, "{ct} s{id}_{k}_{i}[{side}];").unwrap(); }
        }
        let was = (std::mem::replace(&mut self.f.lane, true), self.f.loops.len(), self.f.still.len());
        let ok = self.write_items(&mut o, v, first, &l.items, l, id);
        self.f.lane = was.0;
        self.f.loops.truncate(was.1);
        self.f.still.truncate(was.2);
        // a flag as wide as the divisors: then the C compiler does not have to pack the results of the tests
        if o.contains("bad_ |=") && !o.contains("const f32 ") {
            o.replace_range(..3, "i64");
        }
        ok.then_some(o)
    }
    fn lane_parts(&mut self, l: LocalId) -> Vec<(String, String)> {
        let mut v = vec![];
        self.number_parts(self.f.locals[l as usize].ty, "", &mut v);
        v
    }
    fn write_items(&mut self, o: &mut String, v: LocalId, first: &str, items: &[Item], l: &Lanes, id: u32) -> bool {
        let side = l.side;
        for i in items {
            match i {
                Item::Once(s) => { self.f.lane = false; self.stmt(o, s); self.f.lane = true }
                Item::Loop(src, b) => {
                    o.push_str("{\n");
                    self.f.lane = false;
                    if src.kind == Src::List {
                        // nothing in here stores anything
                        self.f.still.push((*src as *const LoopSrc, false));
                    }
                    let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
                    self.source(o, src, &mut conds, &mut pre, &mut steps);
                    self.f.lane = true;
                    let mut round = String::new();
                    if !self.write_items(&mut round, v, first, b, l, id) { return false; }
                    // ROUNDS rounds in one pass over the elements: each element still adds them up in their order
                    let one = round.strip_prefix(&format!("for (int l_ = 0; l_ < {side}; l_++) {{\n")).and_then(|x| x.strip_suffix("}\n"));
                    if let (true, [Item::Each(_)], Some(one), Some(k), [cond]) = (side == ROW, &b[..], one, self.counting(src), &conds[..]) {
                        if let (Some((at, end)), true) = (cond.split_once(" < "), !cond.contains(['?', '('])) {
                            let (var, ct) = (self.var(k), self.cty(self.f.locals[k as usize].ty));
                            if pre.trim_end() == format!("{var} = {at};") && steps[..] == [format!("{at}++")] {
                                writeln!(o, "for (; {at} < {end} - {}; {at} += {ROUNDS}) {{\n{var} = {at} + {};\nfor (int l_ = 0; l_ < {side}; l_++) {{", ROUNDS - 1, ROUNDS - 1).unwrap();
                                for q in 0..ROUNDS { writeln!(o, "{{ const {ct} {var} = {at} + {q};\n{one}}}").unwrap(); }
                                o.push_str("}\n}\n");
                            }
                        }
                    }
                    writeln!(o, "for (; {}; {}) {{\n{pre}{round}}}\n}}", conds.join(" && "), steps.join(", ")).unwrap();
                }
                Item::Value(s, n) | Item::Put(s, n) => {
                    let value = matches!(i, Item::Value(..));
                    let (SX::Set(p, e) | SX::Aug(p, _, e)) = &s.k else { unreachable!("a store") };
                    if !value && !o.contains("if (CY_UNLIKELY(bad_)) break;") { o.push_str("if (CY_UNLIKELY(bad_)) break;\n"); }
                    let mut parts = vec![];
                    if !self.number_parts(e.ty, "", &mut parts) { return no::<()>("a value that is not made of numbers").is_some(); }
                    let (ct, x) = (self.cty(e.ty), format!("x{id}_{n}"));
                    let mut used = HashSet::new();
                    each_expr(if value { e } else { p }, &mut |e| if let TX::Local(x) = e.k { used.insert(x); });
                    let (mut code, _) = self.lane_head(v, first, l, id, &used, &used);
                    if value {
                        for (i, (_, t)) in parts.iter().enumerate() { writeln!(o, "{t} {x}_{i}[{side}];").unwrap(); }
                        let e = self.ex(e);
                        writeln!(code, "const {ct} {x} = {e};").unwrap();
                        for (i, (p, _)) in parts.iter().enumerate() { writeln!(code, "{x}_{i}[l_] = {x}{p};").unwrap(); }
                    } else {
                        write!(code, "{ct} {x};").unwrap();
                        for (i, (p, _)) in parts.iter().enumerate() { write!(code, " {x}{p} = {x}_{i}[l_];").unwrap(); }
                        let at = self.place(p);
                        match &s.k {
                            SX::Aug(_, op, _) => {
                                let (pt, q) = (self.cty(p.ty), self.tmp());
                                let r = self.bin_text(*op, p.ty, &format!("(*{q})"), p.ty, None, &x, e.ty, None, p.sp);
                                writeln!(code, "\n{pt}* {q} = &{at}; *{q} = {r};").unwrap();
                            }
                            _ => writeln!(code, "\n{at} = {x};").unwrap(),
                        }
                    }
                    if !self.lane_text(&code) || !value && code.contains("bad_ |=") { return no::<()>(&format!("C code that may raise or change something: {code}")).is_some(); }
                    writeln!(o, "for (int l_ = 0; l_ < {side}; l_++) {{\n{code}}}").unwrap();
                }
                Item::Each(b) => {
                    let store = b.iter().any(|s| stores(s));
                    if store && o.contains("bad_ |=") && !o.contains("if (CY_UNLIKELY(bad_)) break;") { o.push_str("if (CY_UNLIKELY(bad_)) break;\n"); }
                    let (load, own) = needs(b, &l.varying);
                    let mut used = HashSet::new();
                    for s in b { deep(std::slice::from_ref(*s), &mut |e| if let TX::Local(x) = e.k { used.insert(x); }, &mut |_| {}); }
                    let (mut code, used) = self.lane_head(v, first, l, id, &used, &load);
                    for s in b { self.stmt(&mut code, s); }
                    for x in used.iter().filter(|x| l.kept.contains(x) && own.contains(x)) {
                        for (i, (p, _)) in self.lane_parts(*x).iter().enumerate().filter(|(_, (p, _))| b.iter().any(|s| sets_part(s, *x, p))) { writeln!(code, "s{id}_{x}_{i}[l_] = v{x}{p};").unwrap(); }
                    }
                    // each round stores into places of its own (`rounds_apart`), but the C compiler does not know that of two lists
                    if l.all && store && self.single_numbers(b) { o.push_str("_Pragma(\"GCC ivdep\")\n"); }
                    if !self.lane_text(&code) || store && code.contains("bad_ |=") { let _: Option<()> = no(&format!("C code that may raise or change something: {code}")); return false; }
                    writeln!(o, "for (int l_ = 0; l_ < {side}; l_++) {{\n{code}}}").unwrap();
                }
            }
        }
        true
    }
    /// Is each element of the lists that these statements store into one number? Two variables may hold the same list. Then a round sees at once in one of
    /// them what it has stored into the other. With ivdep GCC forgets that when it moves the parts of an element together, as the x and y of a struct.
    fn single_numbers(&mut self, b: &[&TS]) -> bool {
        let mut lists = HashSet::new();
        for s in b { deep(std::slice::from_ref(*s), &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { if let Some((l, true)) = root(p) { lists.insert(l); } }); }
        lists.into_iter().all(|l| {
            let TyK::List(et) = self.k(self.f.locals[l as usize].ty) else { return false };
            let mut parts = vec![];
            self.number_parts(et, "", &mut parts) && parts.len() == 1
        })
    }
    /// What the short loop over the elements begins with: the variables that it uses, with their values from before for those in `load`
    fn lane_head(&mut self, v: LocalId, first: &str, l: &Lanes, id: u32, used: &HashSet<LocalId>, load: &HashSet<LocalId>) -> (String, Vec<LocalId>) {
        let mut used: Vec<LocalId> = used.iter().copied().filter(|x| l.varying.contains(x)).collect();
        used.sort();
        let mut code = String::new();
        for x in &used {
            let ct = self.cty(self.f.locals[*x as usize].ty);
            if *x == v { writeln!(code, "const i64 v{v} = {first} + l_;").unwrap(); continue; }
            write!(code, "{ct} v{x};").unwrap();
            if load.contains(x) { for (i, (p, _)) in self.lane_parts(*x).iter().enumerate() { write!(code, " v{x}{p} = s{id}_{x}_{i}[l_];").unwrap(); } }
            code.push('\n');
        }
        (code, used)
    }

    /// Will the rounds of this loop run side by side when no place in it needs a test any more?
    pub(super) fn could_go_side_by_side(&mut self, srcs: &[LoopSrc], b: &[TS], els: &[TS]) -> bool {
        let ([s], true) = (srcs, els.is_empty() && !self.f.side && !self.f.gen && !self.f.card) else { return false };
        let Some(v) = self.counting(s) else { return false };
        let Some(apart) = self.rounds_apart(v, b).filter(|a| !a.stores.is_empty()) else { return false };
        self.lists_differ(b, &apart).is_some() && self.find_lanes(v, b, false).is_some()
    }
    /// In front of the ordinary loop `for v in range(lo, hi)` with the counter and the limit in these C variables: the same loop with its rounds side by
    /// side, if that is possible. It leaves the rounds to the ordinary loop that it does not do.
    pub(super) fn lanes_before(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], b: &[TS], els: &[TS]) {
        self.rows_abreast(o, srcs, conds, b, els);
        let ([s], [cond], true) = (srcs, conds, els.is_empty() && !self.f.side && self.f.loose.is_none() && !self.f.card) else { return };
        let (Some(v), Some((lo, hi))) = (self.counting(s), cond.split_once(" < ")) else { return };
        if cond.contains(['?', '(']) { return; }
        let Some(mut apart) = self.rounds_apart(v, b) else { let _: Option<()> = no("a round may see what another one stores, or a variable of it"); return };
        if apart.stores.is_empty() { return; }
        let Some(differ) = self.lists_differ(b, &apart) else { let _: Option<()> = no("two lists may be the same one, and that cannot be asked in front of the loop"); return };
        apart.sets.insert(v);
        let after = self.left_behind(b, &apart.sets);
        let Some(mut lanes) = self.find_lanes(v, b, after) else { return };
        if let (Some(n), false, SIDE) = (self.few_turns(s), after, lanes.side) { Self::in_one_block(&mut lanes, n, v); }
        let Some(text) = self.write_lanes(v, lo, &lanes) else { return };
        let n = self.id();
        if lanes.all {
            writeln!(o, "if ({differ}) for (; {lo} + {0} <= {hi}; {lo} += {0}) {{\n{text}}}", lanes.side).unwrap();
            return;
        }
        writeln!(o, "if ({differ}) {{ const i64 e{n} = {hi}{};\n{}}}", if after { " - 1" } else { "" }, Self::lane_blocks(&text, lo, &format!("e{n}"), lanes.side)).unwrap();
    }
    /// A C condition: none of the lists that the rounds store into is read under another name at another place. Lists of different types are never the
    /// same, and two lists never share memory. None: that cannot be asked in front of the loop.
    fn lists_differ(&mut self, b: &[TS], a: &Apart) -> Option<String> {
        let all = std::cell::RefCell::new(vec![]);
        let add = |e: &TE| if matches!(self.c.t.k(e.ty), TyK::List(_)) { all.borrow_mut().push(e.clone()) };
        deep(b, &mut |e| if let TX::Index(x, _) = &e.k { add(x) }, &mut |s| if let SX::For(srcs, ..) = &s.k { srcs.iter().filter(|s| matches!(s.kind, Src::List)).for_each(|s| add(&s.e[0])) });
        // each list once
        let mut reads: Vec<TE> = vec![];
        for e in all.into_inner() {
            let key = self.nest_key(&e);
            if key.is_none() || !reads.iter().any(|x| self.nest_key(x) == key) { reads.push(e); }
        }
        let mut out: Vec<String> = vec![];
        let mut stores: Vec<LocalId> = a.stores.iter().copied().collect();
        stores.sort();
        for l in stores {
            let t = self.c.t.sh(self.f.locals[l as usize].ty);
            if !matches!(self.c.t.k(t), TyK::List(_)) { return None; }
            // the place that it is used at
            let mut key = None;
            deep(b, &mut |e| if let (TX::Index(_, i), true) = (&e.k, root(e) == Some((l, true))) { key = key.take().or(self.place_key(&numbers(i))); }, &mut |_| {});
            let key = key?;
            for r in &reads {
                if self.c.t.sh(r.ty) != t || matches!(r.k, TX::Local(x) if x == l) { continue; }
                if let TX::Local(x) = r.k {
                    let mut same = true;
                    deep_places(b, &mut |e| same &= self.only_at(e, x, &key));
                    if same { continue; } // each round reads what only it stores
                }
                if any_of(r, &a.sets) || self.nest_key(r).is_none() { return None; }
                let (x, y) = (self.var(l), self.ex(r));
                out.push(format!("(void*){x} != (void*){y}"));
            }
        }
        Some(if out.is_empty() { "true".into() } else { out.join(" && ") })
    }

    /// Is there nothing in this C code that may raise an error, change something or leave the loop?
    pub(super) fn lane_text(&self, text: &str) -> bool {
        units::words(text).iter().all(|(a, b)| {
            let w = &text[*a as usize..*b as usize];
            if matches!(w, "goto" | "return" | "break" | "continue" | "CY_CONV" | "BG_SHLK") || w.starts_with("cy_fail") || w.starts_with("cy_raise") { return false; }
            if text.as_bytes().get(*b as usize) != Some(&b'(') { return true; }
            if let Some(n) = w.strip_prefix("fn").and_then(|n| n.parse::<usize>().ok()) { return [&self.soft, &self.fills, &self.list_views].iter().any(|v| v.get(n) == Some(&true)); }
            wide::harmless(w, text, *b as usize)
        })
    }
    /// Does the function only give the list that a gpu array keeps its elements in?
    pub(super) fn is_view(&self, i: usize) -> bool { matches!(&self.c.insts[i].body.stmts[..], [TS { k: SX::Return(Some(TE { k: TX::Op("gpu.list", _), .. })), .. }]) }
    /// Does the function only calculate with numbers, without anything that may raise, change something outside or take long? `init`: it may also fill in the
    /// value that it makes. Asked before the code is written: that takes the bodies away.
    pub(super) fn is_soft(&self, i: usize, init: bool, depth: u32) -> bool {
        let x = &self.c.insts[i];
        depth < 6 && !x.is_gen && x.item.is_none() && !x.body.stmts.is_empty() && self.soft_block(&x.body.stmts, init, depth)
    }
    fn soft_block(&self, b: &[TS], init: bool, depth: u32) -> bool {
        b.iter().all(|s| match &s.k {
            SX::Return(None) => true,
            SX::Return(Some(e)) | SX::Expr(e) => self.soft_expr(e, depth),
            SX::Set(p, e) => self.soft_expr(e, depth) && match &p.k {
                TX::Local(_) => true,
                TX::Field(b, ..) => init && self.is_struct(b.ty) && matches!(b.k, TX::Local(0)),
                _ => false,
            },
            SX::If(c, a, b) => self.soft_expr(c, depth) && self.soft_block(a, init, depth) && self.soft_block(b, init, depth),
            SX::Block(b) => self.soft_block(b, init, depth),
            _ => false,
        })
    }
    fn soft_expr(&self, e: &TE, depth: u32) -> bool {
        let t = |t: Ty| self.is_struct(t) || matches!(self.c.t.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Tuple(_) | TyK::Unit);
        let mut all = t(e.ty) && match &e.k {
            TX::Local(_) | TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::None | TX::Neg(_) | TX::Cmp(..) | TX::Cond(..) | TX::Not(_) | TX::Truthy(_) | TX::And(..) | TX::Or(..) | TX::Tuple(_) | TX::TupleGet(..) => true,
            TX::Field(b, ..) => self.is_struct(b.ty),
            // to a float, or to a whole number that has room for all values
            TX::Num(x) => self.c.t.is_float(e.ty) || matches!((self.c.t.k(x.ty), self.c.t.k(e.ty)), (TyK::Int(a), TyK::Int(b)) if a.fits_in(*b)),
            TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, ..) => self.c.t.is_float(e.ty),
            TX::New(None, ..) => self.is_struct(e.ty),
            TX::New(Some(i), ..) => self.is_struct(e.ty) && self.is_soft(*i as usize, true, depth + 1),
            TX::Call(i, _) => self.is_soft(*i as usize, false, depth + 1),
            TX::CallExtern(f, _) => matches!(&self.c.externs[*f as usize].def.name[..], "__builtin_sqrtf" | "__builtin_sqrt" | "__builtin_fabsf" | "__builtin_fabs" | "sqrtf" | "fabsf"),
            _ => false,
        };
        // (a negated whole number may overflow)
        all &= !matches!(&e.k, TX::Neg(_)) || self.c.t.is_float(e.ty);
        stmts::walk_expr(e, &mut |x| all = all && self.soft_expr(x, depth), &mut |_| {});
        all
    }
}
/// `f` for every expression of the statements at any depth, but not for the parts of an expression
fn deep_places(b: &[TS], f: &mut dyn FnMut(&TE)) {
    for s in b {
        let mut inner: Vec<*const [TS]> = vec![];
        walk(s, f, &mut |b| inner.push(b));
        // SAFETY: parts of `b`
        for x in inner { deep_places(unsafe { &*x }, f); }
    }
}
/// The variables that carry a value from one item to another. `sums`: is there a sum in an inner loop?
fn carried(items: &[Item], varying: &HashSet<LocalId>, inside: bool, kept: &mut HashSet<LocalId>, sums: &mut bool) {
    for i in items {
        match i {
            Item::Each(b) => {
                let (needs, own) = needs(b, varying);
                *sums |= inside && needs.iter().any(|l| own.contains(l));
                kept.extend(needs);
            }
            Item::Once(_) => {}
            Item::Loop(_, b) => carried(b, varying, true, kept, sums),
            Item::Value(s, _) | Item::Put(s, _) => kept.extend(needs(&[s], varying).0),
        }
    }
}
/// The variables that a list of statements needs from before, and those that it sets
fn needs(b: &[&TS], varying: &HashSet<LocalId>) -> (HashSet<LocalId>, HashSet<LocalId>) {
    let (mut sure, mut open, mut own) = (HashSet::new(), HashSet::new(), HashSet::new());
    open_reads(b, varying, &mut sure, false, &mut open);
    for s in b { ranges::assigned(std::slice::from_ref(*s), &mut |l| { own.insert(l); }); }
    // set under a condition only: otherwise it keeps the value from before
    open.extend(own.iter().filter(|l| varying.contains(l) && !sure.contains(l)));
    (open, own)
}
/// Does the statement store into a list?
fn stores(s: &TS) -> bool {
    let mut hit = false;
    deep(std::slice::from_ref(s), &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { hit |= !matches!(root(p), Some((_, false))) });
    hit
}
/// Only assignments and conditions?
fn simple(s: &TS) -> bool {
    let mut ok = true;
    deep(std::slice::from_ref(s), &mut |e| ok &= !matches!(e.k, TX::Block(..) | TX::Walrus(..)), &mut |_| {});
    deep(std::slice::from_ref(s), &mut |_| {}, &mut |s| ok &= matches!(s.k, SX::Set(..) | SX::Aug(..) | SX::If(..) | SX::Block(_)));
    ok
}
/// Does the statement set the part `path` (".f0.f1") of the variable l?
fn sets_part(s: &TS, l: LocalId, path: &str) -> bool {
    fn way(p: &TE) -> Option<(LocalId, String)> {
        match &p.k {
            TX::Local(l) => Some((*l, String::new())),
            TX::Field(b, i, _) | TX::TupleGet(b, i) => way(b).map(|(l, w)| (l, format!("{w}.f{i}"))),
            _ => None,
        }
    }
    let mut hit = false;
    deep(std::slice::from_ref(s), &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k {
        hit |= way(p).is_some_and(|(x, w)| x == l && (path == w || w.is_empty() || path.strip_prefix(&w[..]).is_some_and(|r| r.starts_with('.'))));
    });
    hit
}
