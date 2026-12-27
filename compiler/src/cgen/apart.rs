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
//! * every variable that the body sets gets its value in the same round before it is read (depend.rs), or only collects with `|=`, `&=`, min
//!   or max, where neither the order counts nor whether something is collected twice (`gathers`), and
//! * what is stored is read by nobody else: the loops of @gpu functions promise that, and for others depend.rs looks at every index.
//! The matrix may also be a list of lists (`c[i][j] = s`): a row that stays the same in this loop is a list like any other. In front of the loop its address
//! is compared with those of the rows that are read. A variable that only counts (`n += 1`) gets the sum of all 64 elements at the end of the block.
//! An element that needs a test of its place (`b[k][j]`) gets one for all 64 together, in front of the short loop: when it fails, the block counts for
//! nothing, like one with a divisor that is 0.
//! There are only two kinds of control: what does not depend on the element (an inner loop, `while` or `if` whose condition is the same for all 64) is done once
//! for all, and what does becomes a condition of each element. So nothing is said about how a loop has to look, also not about its direction.
//! A place that stays the same in an inner loop (`for k: c[i][j] += ...`) is a variable of the element until the block is over. `continue` in an inner loop is a
//! condition around the rest of its round. `xs.append(s)` as the last thing of a round is a store, too, when nothing else in the loop uses xs: the values are
//! calculated side by side and appended in their order.
//! Everything that is stored comes last. An error cannot show itself in between: a divisor that is 0 is only remembered, and when there was one,
//! nothing has been stored yet, the ordinary loop takes over at the first of the 64 elements and raises at the right one.
//!
//! A loop with few turns, as many as the program says (`for k in range(8)` over the lanes of a vector), is one block of that size.
//!
//! The statements themselves are written by the ordinary generator. What it writes is looked at afterwards: with any call that may raise or that
//! this file does not know, the loop stays as it is. When a variable of the loop is used after it, the last round is left to the ordinary loop, so that
//! it holds the right value. CYPRA_LANES=off switches all of this off, CYPRA_LANES=why tells why a loop stays as it is.
use super::depend::{any_of, append_of, in_row, leaves, no, numbers, open_reads, refs, root, Rounds, LAST};
use super::stmts::{deep, each_expr};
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
pub(super) const LEAST: usize = 4;

enum Item<'a> {
    /// Statements that each element does for itself
    Each(Vec<&'a TS>),
    /// A statement that is the same for all elements
    Once(&'a TS),
    /// A loop with the same rounds for all elements, and what its rounds count for each element
    Loop(&'a [LoopSrc], Vec<Item<'a>>, Counts),
    /// `while` and `if` with a condition that is the same for all elements
    While(&'a TE, Vec<Item<'a>>, Counts),
    Either(&'a TE, Vec<Item<'a>>, Vec<Item<'a>>, [Counts; 2]),
    /// The value that a statement stores, which may raise, and then the store itself; with a number for its array
    Value(&'a TS, usize),
    Put(&'a TS, usize),
    /// The same for `xs.append(value)`: the statement, its argument, the value (the argument may be statements with a value), and the number
    Last(&'a TE, usize),
    Append(&'a TS, &'a TE, usize),
}
/// A place in a list that is a variable of the element while a block runs: the list's variable, the place, and all indices in the loop that mean it
pub(super) struct Cell<'a> { pub list: LocalId, place: &'a TE, uses: Vec<*const TE>, name: Option<&'a TS> }
/// See `block_tests`: C variables, the tests that give them their values, and their names
#[derive(Default)]
struct Tests { decl: String, code: String, names: Vec<String> }
/// Variables with what is added to them, see `counts`
type Counts = Vec<(LocalId, i128)>;
pub struct Lanes<'a> {
    items: Vec<Item<'a>>,
    counts: Counts,
    /// All variables that are only counted
    counting: HashSet<LocalId>,
    cells: Vec<Cell<'a>>,
    /// Variables with a value for each element
    varying: HashSet<LocalId>,
    /// Those that carry a value from one item to another
    kept: HashSet<LocalId>,
    /// Elements at a time
    side: usize,
    /// They are all rounds of the loop, see `few_turns`
    all: bool,
    /// The loop goes from the last element to the first one
    down: bool,
    /// See `Apart`
    near: bool,
}

impl Lanes<'_> {
    pub fn side(&self) -> usize { self.side }
}

impl Gen<'_> {

    /// `n += 1` under a condition while elements run side by side: the C statement that adds to the sum of the block
    pub(super) fn lane_count(&self, s: &TS) -> Option<String> {
        if !self.f.lane || self.f.counting.is_empty() { return None; }
        let (l, by, _) = self.count_of(s)?;
        self.f.counting.get(&l).map(|n| format!("{n} += {by};\n"))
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
    pub(super) fn find_lanes<'a>(&mut self, v: LocalId, b: &'a [TS], last: bool, count: bool) -> Option<Lanes<'a>> {
        if self.f.gen || self.f.lane || std::env::var("CYPRA_LANES").is_ok_and(|x| x == "off") { return None; }
        let sets = self.own_locals(v, b, count)?;
        if last {
            // a variable that only some of the elements set would have to remember the last of them
            let mut sure = HashSet::new();
            let mut skips = false;
            deep(b, &mut |_| {}, &mut |s| skips |= matches!(s.k, SX::Continue));
            open_reads(&refs(b), &sets, &mut sure, !skips, &mut HashSet::new());
            if !sets.iter().all(|l| sure.contains(l)) { return no("only some rounds set a variable"); }
        }
        // what differs between the elements
        let (mut varying, gathers) = (HashSet::from([v]), self.gathers(b));
        let only_counted = if count { self.counts(b) } else { HashSet::new() };
        fn spread(b: &[TS], under: bool, set: &mut HashSet<LocalId>) {
            let mut under = under;
            for s in b {
                if let Some((_, st, _)) = append_of(s) { spread(st, under, set); }
                // what follows `continue` is done by some of the elements
                under |= !matches!(s.k, SX::For(..)) && leaves(s);
                match &s.k {
                    SX::Set(p, e) | SX::Aug(p, _, e) => if let Some((l, false)) = root(p) { if under || any_of(e, set) { set.insert(l); } },
                    SX::If(c, a, e) => { let u = under || any_of(c, set); spread(a, u, set); spread(e, u, set) }
                    SX::For(srcs, a, e) => { if under { set.extend(srcs.iter().flat_map(|s| &s.vars)); } spread(a, under, set); spread(e, under, set) }
                    SX::While(c, a, e) => { let u = under || any_of(c, set); spread(a, u, set); spread(e, u, set) }
                    SX::Block(a) => spread(a, under, set),
                    _ => {}
                }
            }
        }
        loop {
            let n = varying.len();
            spread(b, false, &mut varying);
            varying.retain(|l| !gathers.contains(l) && !only_counted.contains(l));
            if varying.len() == n { break; }
        }
        for l in &varying {
            if !self.number_parts(self.f.locals[*l as usize].ty, "", &mut vec![]) { return no("a variable that is not made of numbers"); }
        }
        let counting = only_counted;
        // stores in an inner loop: depend.rs has seen that their place stays the same there
        let mut cells = if count { self.cells(b)? } else { vec![] };
        let names = self.aliases(v, b, &sets);
        cells.iter_mut().for_each(|c| c.name = names.get(&c.list).copied());
        let inside: HashSet<LocalId> = cells.iter().map(|c| c.list).collect();
        let mut counts = vec![];
        let Some(mut items) = self.items(b, &varying, true, &counting, &mut counts, &inside) else { return no("a statement that is neither the same for all nor simple") };
        // Everything that is stored comes last.
        let is_store = |i: &Item| matches!(i, Item::Append(..)) || matches!(i, Item::Each(b) if b.iter().any(|s| stores(s, &inside)));
        let first = items.iter().position(is_store).unwrap_or(items.len());
        if first == items.len() && cells.is_empty() { return no("nothing is stored"); }
        if !items[first..].iter().all(is_store) { return no("something follows a store"); }
        let mut appends = vec![];
        items.retain(|i| if let Item::Append(s, x, n) = i { appends.push((*s, *x, *n)); false } else { true });
        // what is appended is calculated before anything is stored, and must not read it
        if first < items.len() || !cells.is_empty() { for a in &appends { let mut reads = false; each_expr(a.1, &mut |e| reads |= matches!(e.k, TX::Index(..))); if reads { return no("a value that is appended reads a list"); } } }
        // ... and no variable of it may get another value behind the first store, where the appends stand in the program
        let mut late = HashSet::new();
        for i in &items[first..] { if let Item::Each(b) = i { for s in b { ranges::assigned(std::slice::from_ref(*s), &mut |l| { late.insert(l); }); } } }
        if appends.iter().any(|a| any_of(a.1, &late)) { return no("a value that is appended changes behind a store"); }
        let mut items = self.values_first(items, first)?;
        for (k, (s, x, n)) in appends.into_iter().enumerate() {
            if !self.number_parts(x.ty, "", &mut vec![]) { return no("what is appended is no number"); }
            items.insert(first + k, Item::Last(x, n));
            items.push(Item::Append(s, x, n));
        }
        // which variables carry a value from one item to another, and is there a sum in an inner loop?
        let (mut kept, mut sums) = (HashSet::new(), false);
        carried(&items, &varying, false, &mut kept, &mut sums);
        kept.remove(&v);
        sums |= !cells.is_empty();
        let mut divides = false;
        deep(b, &mut |e| divides |= self.may_be_zero(e), &mut |_| {});
        if !sums && !divides { return no("no sums in an inner loop and no division"); }
        if !divides && self.rounds_of(&items).is_some_and(|n| n < FEW) { return no("few rounds inside, which the C compiler unrolls"); }
        if !self.near_in_memory(&items, v, &varying, false) { return no("elements that are far apart in memory"); }
        let side = if self.goes_by_rows(&items, v) { ROW } else { SIDE };
        Some(Lanes { items, counts, counting, cells, varying, kept, side, all: false, down: false, near: false })
    }
    /// The number of turns of a loop over `range` when it is known now and small enough for one block
    fn few_turns(&self, s: &LoopSrc) -> Option<usize> {
        let n = usize::try_from(exprs::const_val(&s.e[1])? - exprs::const_val(&s.e[0])?).ok()?;
        (LEAST..=SIDE).contains(&n).then_some(n)
    }
    /// One block for all `n` rounds. What follows the first store becomes one short loop: the C compiler would unroll several with little in each of
    /// them before it looks for vectors.
    fn in_one_block(l: &mut Lanes, n: usize, v: LocalId) {
        let inside: HashSet<LocalId> = l.cells.iter().map(|c| c.list).collect();
        let mut items: Vec<Item> = vec![];
        for i in std::mem::take(&mut l.items) {
            match (items.last_mut(), i) {
                (Some(Item::Each(x)), Item::Each(y)) if x.iter().any(|s| stores(s, &inside)) => x.extend(y),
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
            Item::Loop(srcs, b, _) => {
                let mut hit = false;
                let k = if let [src] = srcs { self.counting(src) } else { srcs.iter().find(|s| s.kind == Src::Count).and_then(|s| s.vars.first().copied()).filter(|k| *k != u32::MAX) };
                if let (Some(k), [Item::Each(b)]) = (k, &b[..]) {
                    let none = HashSet::new();
                    b.iter().for_each(|s| deep(std::slice::from_ref(*s), &mut |e| if let TX::Index(m, i) = &e.k {
                        let at = numbers(i);
                        let Some((last, rows)) = at.split_last() else { return };
                        // b[k][j] of a list of lists
                        let mut rows = rows.to_vec();
                        if let TX::Index(_, r) = &m.k { rows.push(r); }
                        let row = rows.iter().any(|x| any_of(x, &HashSet::from([k]))) || any_of(last, &HashSet::from([k])) && self.moves_by(last, k, &none).is_none_or(|n| n.unsigned_abs() >= SIDE as u64);
                        hit |= row && self.moves_by(last, v, &none) == Some(1) && !rows.iter().any(|x| any_of(x, &HashSet::from([v])));
                    }, &mut |_| {}));
                }
                hit || self.goes_by_rows(b, v)
            }
            Item::While(_, b, _) => self.goes_by_rows(b, v),
            Item::Either(_, a, b, _) => self.goes_by_rows(a, v) || self.goes_by_rows(b, v),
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
            let Some(l) = root(p).filter(|r| r.1).map(|r| r.0).or_else(|| self.row_place(p).map(|r| r.0)) else { return no("a variable is set after a store that may raise") };
            let changed = if let TX::Index(list, _) = &p.k { list.ty } else { self.f.locals[l as usize].ty };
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
            types.insert(self.c.t.sh(changed));
        }
        items.extend(puts);
        Some(items)
    }
    /// The rounds of the inner loops, when they are known now
    fn rounds_of(&self, items: &[Item]) -> Option<i64> {
        let mut most = 1;
        for i in items {
            if let Item::While(..) = i { return None; }
            if let Item::Either(_, a, b, _) = i { most = most.max(self.rounds_of(a)?).max(self.rounds_of(b)?); }
            if let Item::Loop(srcs, b, _) = i {
                let [s] = srcs else { return None };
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
            Item::Loop(_, b, _) | Item::While(_, b, _) => self.near_in_memory(b, v, varying, true),
            Item::Either(_, a, b, _) => self.near_in_memory(a, v, varying, inside) && self.near_in_memory(b, v, varying, inside),
            _ => true,
        })
    }

    fn items<'a>(&self, b: &'a [TS], varying: &HashSet<LocalId>, top: bool, counting: &HashSet<LocalId>, counts: &mut Counts, cells: &HashSet<LocalId>) -> Option<Vec<Item<'a>>> {
        let mut out: Vec<Item<'a>> = vec![];
        // behind `continue` everything belongs to the same short loop, in which it skips the rest
        let mut skipping = false;
        for s in b {
            // (behind `continue` only some of the elements count)
            if let (Some((l, by, _)), false) = (self.count_of(s), skipping) { if counting.contains(&l) { counts.push((l, by)); continue; } }
            let mut same = true;
            deep(std::slice::from_ref(s), &mut |e| if let TX::Local(l) = e.k { same &= !varying.contains(&l) && !counting.contains(&l) }, &mut |_| {});
            match &s.k {
                SX::Block(x) if !skipping => out.extend(self.items(x, varying, top, counting, counts, cells)?),
                SX::For(srcs, inner, e) if !skipping => {
                    let step = srcs.iter().all(|s| matches!(s.kind, Src::List | Src::Count) || matches!(s.kind, Src::Range | Src::RevRange) && matches!(s.e[2].k, TX::Int(_)));
                    if !e.is_empty() || !step || srcs.iter().any(|s| s.e.iter().any(|x| any_of(x, varying)) || s.vars.iter().any(|l| varying.contains(l))) { return None; }
                    let mut own = vec![];
                    let inner = self.items(inner, varying, false, counting, &mut own, cells)?;
                    out.push(Item::Loop(srcs, inner, own));
                }
                SX::While(c, inner, e) if !skipping && e.is_empty() && !any_of(c, varying) && !has_break(inner) => {
                    let mut own = vec![];
                    let inner = self.items(inner, varying, false, counting, &mut own, cells)?;
                    out.push(Item::While(c, inner, own));
                }
                SX::If(c, a, b) if !skipping && !simple(s, !top) && !any_of(c, varying) && !leaves(s) => {
                    let mut own = [vec![], vec![]];
                    let (a, b) = (self.items(a, varying, false, counting, &mut own[0], cells), self.items(b, varying, false, counting, &mut own[1], cells));
                    let (Some(a), Some(b)) = (a, b) else { return None };
                    out.push(Item::Either(c, a, b, own));
                }
                SX::Expr(_) if top => {
                    let (l, st, x) = append_of(s)?;
                    out.extend(self.items(st, varying, true, counting, counts, cells)?);
                    out.push(Item::Append(s, x, l as usize));
                }
                _ if same && !skipping && !stores(s, &HashSet::new()) && simple(s, false) => out.push(Item::Once(s)),
                SX::Set(..) | SX::Aug(..) | SX::If(..) if simple(s, !top) => {
                    let store = stores(s, cells);
                    if store && !top { return None; }
                    skipping |= leaves(s);
                    // what an element sets for itself must be its own: never true if `spread` has seen all statements
                    let mut own = true;
                    ranges::assigned(std::slice::from_ref(s), &mut |l| own &= varying.contains(&l) || counting.contains(&l) || self.gathers(std::slice::from_ref(s)).contains(&l));
                    if !own { return no("a variable that might be shared"); }
                    match out.last_mut() {
                        // what stores begins an item of its own: before it is the last chance to find an error
                        Some(Item::Each(v)) if !store || stores(v.last().unwrap(), cells) => v.push(s),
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
        // how many elements the block has: the last one may be smaller
        writeln!(o, "i64 w_ = 0; for (int l_ = 0; l_ < {side}; l_++) w_++; (void)w_;").unwrap();
        let mut kept: Vec<LocalId> = l.kept.iter().copied().collect();
        kept.sort();
        for k in &kept {
            for (i, (_, ct)) in self.lane_parts(*k).iter().enumerate() { writeln!(o, "{ct} s{id}_{k}_{i}[{side}];").unwrap(); }
        }
        let was = (std::mem::replace(&mut self.f.lane, true), self.f.loops.len(), self.f.still.len());
        // what is counted goes into variables of the block, and in front of the first store it is looked whether the sums have room
        let mut counting: Vec<LocalId> = vec![];
        // (also those that only count under a condition)
        counting.extend(l.counting.iter().copied());
        fn of(items: &[Item], out: &mut Vec<LocalId>) { for i in items { match i { Item::Loop(_, b, c) | Item::While(_, b, c) => { out.extend(c.iter().map(|c| c.0)); of(b, out); } Item::Either(_, a, b, _) => { of(a, out); of(b, out); } _ => {} } } }
        of(&l.items, &mut counting);
        counting.extend(l.counts.iter().map(|c| c.0));
        counting.sort();
        counting.dedup();
        for c in &counting { writeln!(o, "i64 a{id}_{c} = 0, b{id}_{c};").unwrap(); }
        self.f.counting = counting.iter().map(|c| (*c, format!("a{id}_{c}"))).collect();
        // places that are variables of the elements until the end of the block
        let mut back = String::new();
        let mut all: Vec<(*const TE, nest::Place)> = vec![];
        for (n, c) in l.cells.iter().enumerate() {
            if let Some(s) = c.name { self.f.lane = false; self.stmt(&mut o, s); self.f.lane = true; }
            let tests = self.block_tests(vec![c.place], v, first, l);
            let (at, ct, z) = (self.place(c.place), self.cty(c.place.ty), format!("z{id}_{n}"));
            self.f.nests.pop();
            if !self.lane_text(&at) { (self.f.lane, _) = (was.0, ()); return no("a place that is not tested in front of the block"); }
            // The element is read here for every round, also when a condition around the inner loop says that there is none: `if n <= len(w): for x in v: w[j] += x`.
            let TX::Index(list, i) = &c.place.k else { unreachable!("an element of a list") };
            // (of a row, first whether the row is there)
            let (row, whole) = match &list.k { TX::Index(m, r) => { let (m, r) = (self.ex(m), self.ex(r)); (format!("(u64)({r}) >= (u64)CY_LEN({m}) || "), format!("{m}->data[{r}]")) } _ => (String::new(), self.ex(list)) };
            let i = self.ex(i);
            if !self.lane_text(&row) || !self.lane_text(&whole) || !self.lane_text(&i) { (self.f.lane, _) = (was.0, ()); return no("a place that cannot be tested in front of the block"); }
            writeln!(o, "{{ u64 no_ = 0; for (int l_ = 0; l_ < {side}; l_++) {{ const i64 v{v} = {first} + l_; (void)v{v}; no_ |= {row}(u64)({i}) >= (u64)CY_LEN({whole}); }}\nif (CY_UNLIKELY(no_)) {{ bad_ |= 1; break; }} }}").unwrap();
            writeln!(o, "{}{}{ct} {z}[{side}];\nfor (int l_ = 0; l_ < {side}; l_++) {{ const i64 v{v} = {first} + l_; {z}[l_] = {at}; }}", tests.decl, tests.code).unwrap();
            writeln!(back, "for (int l_ = 0; l_ < {side}; l_++) {{ const i64 v{v} = {first} + l_; {at} = {z}[l_]; }}").unwrap();
            all.extend(c.uses.iter().map(|u| (*u, nest::Place::Lane(z.clone()))));
        }
        self.f.nests.push(nest::Nest::default());
        self.f.nests.last_mut().expect("just pushed").places.extend(all);
        let inside: HashSet<LocalId> = l.cells.iter().map(|c| c.list).collect();
        Self::write_counts(&mut o, &l.counts, side, id);
        let first_store = l.items.iter().position(|i| matches!(i, Item::Put(..) | Item::Append(..)) || matches!(i, Item::Each(b) if b.iter().any(|s| stores(s, &inside)))).unwrap_or(l.items.len());
        let mut ok = self.write_items(&mut o, v, first, &l.items[..first_store], l, id);
        for c in &counting { let x = self.var(*c); writeln!(o, "if (CY_UNLIKELY(__builtin_add_overflow({x}, a{id}_{c}, &b{id}_{c}))) break;").unwrap(); }
        // the places of all stores are looked at in front of the first one
        let last: Vec<&TS> = l.items[first_store..].iter().flat_map(|i| match i { Item::Each(b) => b.clone(), Item::Value(s, _) | Item::Put(s, _) | Item::Once(s) => vec![*s], Item::Loop(..) | Item::While(..) | Item::Either(..) | Item::Last(..) | Item::Append(..) => vec![] }).collect();
        let tests = self.block_tests(places_in(&last), v, first, l);
        if !tests.code.is_empty() { writeln!(o, "{}{}", tests.decl, tests.code).unwrap(); }
        ok = ok && self.write_items(&mut o, v, first, &l.items[first_store..], l, id);
        self.f.nests.pop();
        self.f.nests.pop();
        if !back.is_empty() && o.contains("bad_ |=") && !o.contains("if (CY_UNLIKELY(bad_)) break;") { o.push_str("if (CY_UNLIKELY(bad_)) break;\n"); }
        o.push_str(&back);
        for c in &counting { let x = self.var(*c); writeln!(o, "{x} = b{id}_{c};").unwrap(); }
        self.f.counting.clear();
        self.f.lane = was.0;
        self.f.loops.truncate(was.1);
        self.f.still.truncate(was.2);
        // a flag as wide as the divisors: then the C compiler does not have to pack the results of the tests
        if o.contains("bad_ |=") && !o.contains("const f32 ") {
            o.replace_range(..3, "i64");
        }
        ok.then_some(o)
    }
    /// Tests for a whole block in front of the short loop with these statements, for the elements of lists whose place the generator would test one by one.
    /// It leaves a Nest with the places behind, which the caller takes away.
    fn block_tests(&mut self, found: Vec<*const TE>, v: LocalId, first: &str, l: &Lanes) -> Tests {
        let mut t = Tests::default();
        self.f.nests.push(nest::Nest::default());
        let (mut moves, mut done): (_, HashSet<*const TE>) = (l.varying.clone(), HashSet::new());
        moves.remove(&v);
        {
            // the outer ones first: `b[k][j]` before `b[k]`
            for e in found {
                // SAFETY: a part of the statements of the loop
                let e = unsafe { &*e };
                let TX::Index(list, i) = &e.k else { unreachable!("an index") };
                if done.contains(&(e as *const TE)) { continue; }
                let TyK::List(et) = self.k(list.ty) else { continue };
                let text = self.ex(e);
                // (then its row, `c[i]` of `c[i][j]`, needs no test of its own either: the text has it in it, or an earlier test has found the row)
                if self.lane_text(&text) { done.insert(&**list); continue; }
                if any_of(list, &l.varying) {
                    // `c[j][i]`: each element has its own row
                    let TX::Index(m, r) = &list.k else { continue };
                    if !matches!(self.k(m.ty), TyK::List(_)) || any_of(m, &l.varying) || self.moves_by(r, v, &moves).is_none_or(|k| k.abs() != 1) || self.moves_by(i, v, &moves).is_none() { continue; }
                    let (m, r, at, n) = (self.ex(m), self.ex(r), self.ex(i), self.id());
                    if ![&m, &r, &at].iter().all(|x| self.lane_text(x)) { continue; }
                    writeln!(t.code, "{{ u64 no_ = 0; for (int l_ = 0; l_ < {}; l_++) {{ const i64 v{v} = {first} + l_; (void)v{v}; no_ |= (u64)({r}) >= (u64)CY_LEN({m}); }}\nif (CY_UNLIKELY(no_)) {{ bad_ |= 1; break; }}\nfor (int l_ = 0; l_ < {}; l_++) {{ const i64 v{v} = {first} + l_; (void)v{v}; no_ |= (u64)({at}) >= (u64)CY_LEN({m}->data[{r}]); }}\nif (CY_UNLIKELY(no_)) {{ bad_ |= 1; break; }} }}", l.side, l.side).unwrap();
                    let _ = n;
                    done.insert(&**list);
                    self.f.nests.last_mut().expect("pushed above").places.insert(&**i, nest::Place::Far(format!("{m}->data[{r}]->data[{at}]")));
                    continue;
                }
                let Some(step @ 0..=1) = self.moves_by(i, v, &moves) else { continue };
                let at = self.ex(i);
                let (n, ct, lt) = (format!("{}_", self.id()), self.cty(et), self.cty(list.ty));
                let mut whole = self.ex(list);
                let mut code = String::new();
                if !self.lane_text(&whole) {
                    // a row of a list of lists
                    let TX::Index(m, r) = &list.k else { continue };
                    let (m, r) = (self.ex(m), self.ex(r));
                    if !matches!(&list.k, TX::Index(m, _) if matches!(self.k(m.ty), TyK::List(_))) || !self.lane_text(&m) || !self.lane_text(&r) { continue; }
                    writeln!(code, "if (CY_UNLIKELY((u64)({r}) >= (u64)CY_LEN({m}))) {{ bad_ |= 1; break; }}\n{lt} lr{n} = {m}->data[{r}];").unwrap();
                    whole = format!("lr{n}");
                }
                if !self.lane_text(&at) { continue; }
                writeln!(t.decl, "{ct}* lq{n} = 0;").unwrap();
                writeln!(t.code, "{{ const i64 v{v} = {first}; (void)v{v};\n{code}if (CY_UNLIKELY((i64)({at}) < 0 || (i64)({at}) + {} > CY_LEN({whole}))) {{ bad_ |= 1; break; }}\nlq{n} = {whole}->data; }}", if step == 1 { "w_" } else { "1" }).unwrap();
                done.insert(&**list);
                t.names.push(format!("lq{n}"));
                self.f.nests.last_mut().expect("pushed above").places.insert(&**i, nest::Place::Inside(format!("lq{n}")));
            }
        }
        t
    }
    fn write_counts(o: &mut String, c: &Counts, side: usize, id: u32) { for (l, by) in c { writeln!(o, "for (int l_ = 0; l_ < {side}; l_++) a{id}_{l} += {by};").unwrap(); } }
    fn lane_parts(&mut self, l: LocalId) -> Vec<(String, String)> {
        let mut v = vec![];
        self.number_parts(self.f.locals[l as usize].ty, "", &mut v);
        v
    }
    fn write_items(&mut self, o: &mut String, v: LocalId, first: &str, items: &[Item], l: &Lanes, id: u32) -> bool {
        let side = l.side;
        for i in items {
            match i {
                Item::Once(s) => {
                    // It may not raise in the middle of a block, where other elements have errors that come first, or sums that are not stored yet: its places are tested like those of the
                    // elements, and then the ordinary loop does the block again.
                    let tests = self.block_tests(places_in(&[*s]), v, first, l);
                    let mut text = String::new();
                    self.f.lane = false;
                    self.stmt(&mut text, s);
                    self.f.lane = true;
                    if !self.lane_text(&text) { text.clear(); self.stmt(&mut text, s); }
                    self.f.nests.pop();
                    if !self.lane_text(&text) { return no::<()>(&format!("a statement that may raise in the middle of a block: {text}")).is_some(); }
                    write!(o, "{}{}{text}", tests.decl, tests.code).unwrap();
                }
                Item::While(c, b, counts) => {
                    self.f.lane = false;
                    let c = self.ex(c);
                    self.f.lane = true;
                    if !self.lane_text(&c) { return no::<()>("a condition that may raise in the middle of a block").is_some(); }
                    let mut round = String::new();
                    if !self.write_items(&mut round, v, first, b, l, id) { return false; }
                    Self::write_counts(&mut round, counts, side, id);
                    // Behind an error, in here or in front of the loop, the variables of the condition may have a value with which it never ends. The ordinary loop does the block again.
                    writeln!(o, "while (!bad_ && ({c})) {{\n{round}}}").unwrap();
                }
                Item::Either(c, a, b, counts) => {
                    self.f.lane = false;
                    let c = self.ex(c);
                    self.f.lane = true;
                    if !self.lane_text(&c) { return no::<()>("a condition that may raise in the middle of a block").is_some(); }
                    let (mut x, mut y) = (String::new(), String::new());
                    if !self.write_items(&mut x, v, first, a, l, id) || !self.write_items(&mut y, v, first, b, l, id) { return false; }
                    Self::write_counts(&mut x, &counts[0], side, id);
                    Self::write_counts(&mut y, &counts[1], side, id);
                    writeln!(o, "if ({c}) {{\n{x}}} else {{\n{y}}}").unwrap();
                }
                Item::Loop(srcs, b, counts) => {
                    // (a limit that was calculated behind an error may be any number)
                    o.push_str("if (!bad_) {\n");
                    let mut counted = String::new();
                    Self::write_counts(&mut counted, counts, side, id);
                    self.f.lane = false;
                    // nothing in here stores anything
                    for src in srcs.iter().filter(|s| s.kind == Src::List) { self.f.still.push((src as *const LoopSrc, false)); }
                    let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
                    let head = o.len();
                    for src in srcs.iter() { self.source(o, src, &mut conds, &mut pre, &mut steps); }
                    // A range with too many numbers raises, but not here: the ordinary loop does that at its place. Everything else in the head must be quiet.
                    let mut text = o.split_off(head);
                    let mut rest = text.clone();
                    while let Some(at) = rest.find("cy_fail_overflow(") { let end = rest[at..].find(");").map_or(rest.len(), |e| at + e + 2); let call = rest[at..end].to_string(); rest.replace_range(at..end, ";"); text = text.replacen(&call, "{ bad_ |= 1; break; }", 1); }
                    if !self.lane_text(&rest) || !self.lane_text(&pre) || conds.iter().chain(&steps).any(|c| !self.lane_text(c)) { self.f.lane = true; return no::<()>(&format!("an inner loop whose limits may raise in the middle of a block: {rest}")).is_some(); }
                    o.push_str(&text);
                    let only = if let [src] = srcs { self.counting(src) } else { None };
                    self.f.lane = true;
                    let mut round = String::new();
                    let tests = if let [Item::Each(b)] = &b[..] { self.block_tests(places_in(b), v, first, l) } else { self.f.nests.push(nest::Nest::default()); Tests::default() };
                    let ok = self.write_items(&mut round, v, first, b, l, id);
                    self.f.nests.pop();
                    if !ok { return false; }
                    // ROUNDS rounds in one pass over the elements: each element still adds them up in their order
                    let one = round.strip_prefix(&format!("for (int l_ = 0; l_ < {side}; l_++) {{\n")).and_then(|x| x.strip_suffix("}\n"));
                    if let (true, [Item::Each(_)], Some(one), Some(k), [cond]) = (side == ROW, &b[..], one, only, &conds[..]) {
                        if let (Some((at, end)), true) = (cond.split_once(" < "), !cond.contains(['?', '('])) {
                            let (var, ct) = (self.var(k), self.cty(self.f.locals[k as usize].ty));
                            if pre.trim_end() == format!("{var} = {at};") && steps[..] == [format!("{at}++")] {
                                writeln!(o, "for (; {at} < {end} - {}; {at} += {ROUNDS}) {{\n{var} = {at} + {};", ROUNDS - 1, ROUNDS - 1).unwrap();
                                // each round has its own row
                                let own = |text: &str, q: usize| tests.names.iter().fold(text.to_string(), |t, n| t.replace(n, &format!("{n}_{q}")));
                                if !tests.code.is_empty() { for q in 0..ROUNDS { writeln!(o, "{}{{ const {ct} {var} = {at} + {q}; (void){var};\n{}}}", own(&tests.decl, q), own(&tests.code, q)).unwrap(); } }
                                writeln!(o, "for (int l_ = 0; l_ < {side}; l_++) {{").unwrap();
                                for q in 0..ROUNDS { writeln!(o, "{{ const {ct} {var} = {at} + {q}; (void){var};\n{}}}", own(one, q)).unwrap(); }
                                writeln!(o, "}}\n{}}}", counted.repeat(ROUNDS)).unwrap();
                            }
                        }
                    }
                    writeln!(o, "for (; {}; {}) {{\n{pre}{}{}{round}{counted}}}\n}}", conds.join(" && "), steps.join(", "), tests.decl, tests.code).unwrap();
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
                Item::Last(e, n) => {
                    let (ct, x) = (self.cty(e.ty), format!("x{id}_{n}"));
                    let mut used = HashSet::new();
                    each_expr(e, &mut |e| if let TX::Local(x) = e.k { used.insert(x); });
                    let (mut code, _) = self.lane_head(v, first, l, id, &used, &used);
                    let value = self.ex(e);
                    writeln!(code, "{x}[l_] = {value};").unwrap();
                    if !self.lane_text(&code) { return no::<()>(&format!("C code that may raise or change something: {code}")).is_some(); }
                    writeln!(o, "{ct} {x}[{side}];\nfor (int l_ = 0; l_ < {side}; l_++) {{\n{code}}}").unwrap();
                }
                Item::Append(s, _, n) => {
                    if o.contains("bad_ |=") && !o.contains("if (CY_UNLIKELY(bad_)) break;") { o.push_str("if (CY_UNLIKELY(bad_)) break;\n"); }
                    let SX::Expr(TE { k: TX::Op(_, a), .. }) = &s.k else { unreachable!("an append") };
                    let mut code = String::new();
                    self.f.ready.insert(&a[1], format!("x{id}_{n}[l_]"));
                    self.f.lane = false;
                    self.stmt(&mut code, s);
                    self.f.lane = true;
                    self.f.ready.remove(&(&a[1] as *const TE));
                    // it may only leave the loop by raising
                    if !code.contains(&format!("x{id}_{n}[l_]")) || units::words(&code).iter().any(|(a, b)| matches!(&code[*a as usize..*b as usize], "break" | "continue" | "return" | "goto")) { return no::<()>("a list that is filled in another way").is_some(); }
                    // in the order of the rounds
                    if l.down { writeln!(o, "for (int q_ = 0; q_ < (int)w_; q_++) {{ const int l_ = (int)w_ - 1 - q_;\n{code}}}").unwrap(); }
                    else { writeln!(o, "for (int l_ = 0; l_ < {side}; l_++) {{\n{code}}}").unwrap(); }
                }
                Item::Each(b) => {
                    let inside: HashSet<LocalId> = l.cells.iter().map(|c| c.list).collect();
                    let store = b.iter().any(|s| stores(s, &inside));
                    if store && o.contains("bad_ |=") && !o.contains("if (CY_UNLIKELY(bad_)) break;") { o.push_str("if (CY_UNLIKELY(bad_)) break;\n"); }
                    let tests = self.block_tests(places_in(b), v, first, l);
                    if store && !tests.code.is_empty() { self.f.nests.pop(); return no::<()>("a place that is not tested in front of the first store").is_some(); }
                    o.push_str(&tests.decl);
                    o.push_str(&tests.code);
                    let (load, own) = needs(b, &l.varying);
                    let mut used = HashSet::new();
                    for s in b { deep(std::slice::from_ref(*s), &mut |e| if let TX::Local(x) = e.k { used.insert(x); }, &mut |_| {}); }
                    let (mut code, used) = self.lane_head(v, first, l, id, &used, &load);
                    let skips = b.iter().any(|s| leaves(s));
                    if skips {
                        // `continue` leaves this block and goes on where the element keeps its variables
                        self.f.loops.push(LoopLabel { cleanups: self.f.cleanups.len(), brk: None });
                        let mut round = String::new();
                        for s in b { self.stmt(&mut round, s); }
                        self.f.loops.pop();
                        if !self.lane_text(&round.replace("continue;", "")) { return no::<()>(&format!("C code that may raise or change something: {round}")).is_some(); }
                        writeln!(code, "do {{\n{round}}} while (0);").unwrap();
                    } else { for s in b { self.stmt(&mut code, s); } }
                    for x in used.iter().filter(|x| l.kept.contains(x) && own.contains(x)) {
                        for (i, (p, _)) in self.lane_parts(*x).iter().enumerate().filter(|(_, (p, _))| b.iter().any(|s| sets_part(s, *x, p))) { writeln!(code, "s{id}_{x}_{i}[l_] = v{x}{p};").unwrap(); }
                    }
                    // each round stores into places of its own (depend.rs), but the C compiler does not know that of two lists
                    if l.all && store && !l.near && self.single_numbers(b) { o.push_str("_Pragma(\"GCC ivdep\")\n"); }
                    self.f.nests.pop();
                    if !self.lane_text(&code.replace(if skips { "continue;" } else { "\0" }, "")) || store && code.contains("bad_ |=") { let _: Option<()> = no(&format!("C code that may raise or change something: {code}")); return false; }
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
        for s in b { deep(std::slice::from_ref(*s), &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { if let (TX::Index(list, _), true) = (&p.k, !matches!(root(p), Some((_, false)))) { lists.insert(list.ty); } else if let Some((l, true)) = root(p) { lists.insert(self.f.locals[l as usize].ty); } }); }
        lists.into_iter().all(|t| {
            let TyK::List(et) = self.k(t) else { return false };
            let mut parts = vec![];
            self.number_parts(et, "", &mut parts) && parts.len() == 1
        })
    }
    /// A place as text: the list, the row and the number
    fn cell_key(&self, p: &TE) -> Option<String> { let TX::Index(l, i) = &p.k else { return None }; Some(format!("{}[{}]", self.nest_key(l)?, self.nest_key(i)?)) }
    /// Places in lists that an inner loop stores into. None: something else than a number in a list
    pub(super) fn cells<'a>(&self, b: &'a [TS]) -> Option<Vec<Cell<'a>>> {
        let mut out: Vec<Cell<'a>> = vec![];
        fn find<'a>(g: &Gen, b: &'a [TS], inside: bool, out: &mut Vec<Cell<'a>>) -> bool {
            b.iter().all(|s| match &s.k {
                SX::For(_, a, e) => find(g, a, true, out) && find(g, e, true, out),
                SX::If(_, a, e) => find(g, a, inside, out) && find(g, e, inside, out),
                SX::Block(a) => find(g, a, inside, out),
                SX::Set(p, _) | SX::Aug(p, ..) if inside => {
                    let l = match root(p) { Some((_, false)) => return true, Some((l, true)) => l, None => match g.row_place(p) { Some(r) => r.0, None => return false } };
                    if !matches!(p.k, TX::Index(..)) || !matches!(g.c.t.k(p.ty), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool) { return false; }
                    let key = g.cell_key(p);
                    if key.is_none() { return false; }
                    if !out.iter().any(|c| c.list == l && g.cell_key(c.place) == key) { out.push(Cell { list: l, place: p, uses: vec![], name: None }); }
                    true
                }
                _ => true,
            })
        }
        if !find(self, b, false, &mut out) { return no("an inner loop stores something else than a number"); }
        // every use of the same place
        for c in &mut out {
            let key = self.cell_key(c.place);
            deep(b, &mut |e| if let TX::Index(_, i) = &e.k { if (root(e) == Some((c.list, true)) || in_row(e).is_some_and(|r| r.0 == c.list)) && self.cell_key(e) == key { c.uses.push(&**i); } }, &mut |_| {});
        }
        // a store outside of the inner loops, into another place of such a list, would be done before the end of the block
        let mut other = false;
        deep(b, &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k {
            let l = match root(p) { Some((_, false)) => return, Some((l, true)) => Some(l), None => self.row_place(p).map(|r| r.0) };
            other |= out.iter().any(|c| Some(c.list) == l) && !out.iter().any(|c| Some(c.list) == l && self.cell_key(c.place) == self.cell_key(p));
        });
        if other { return no("a list that is stored into in an inner loop and at another place outside of it"); }
        Some(out)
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

    /// Will the rounds of this loop run side by side when no place in it needs a test any more? (Those of a list of lists need none: a block tests its places
    /// itself, `block_tests`, and tests in front of the loop would cost small tables more than they bring.)
    pub(super) fn could_go_side_by_side(&mut self, srcs: &[LoopSrc], b: &[TS], els: &[TS]) -> bool {
        let ([s], true) = (srcs, els.is_empty() && !self.f.side && !self.f.gen && !self.f.card) else { return false };
        let Some(v) = self.counting(s) else { return false };
        let Some(p) = self.independent(v, b, &Rounds { count: "0", least: "0", most: "0", down: false }) else { return false };
        (!p.apart.stores.is_empty() || p.apart.elsewhere) && p.apart.rows.is_empty() && self.find_lanes(v, b, false, true).is_some()
    }
    /// In front of the ordinary loop with these C conditions, and with `start` at the beginning of a round, which gives the counter its value: the same loop with its rounds side by
    /// side, if that is possible. It leaves the rounds to the ordinary loop that it does not do.
    pub(super) fn lanes_before(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], start: &str, b: &[TS], els: &[TS]) {
        let before = o.len();
        LAST.with(|l| *l.borrow_mut() = "no loop over a range that goes on by one".into());
        let proved = self.lanes_before_(o, srcs, conds, start, b, els).is_some();
        if std::env::var("CYPRA_LANES").is_ok_and(|x| x == "log") {
            let v = srcs.first().and_then(|s| s.vars.first()).filter(|v| **v != u32::MAX).map_or(String::new(), |v| self.f.locals[*v as usize].name.clone());
            let name = self.f.name.clone();
            let why = LAST.with(|l| l.borrow().clone());
            if o.len() != before { eprintln!("lanes: proved {name} {v}, side by side") } else if proved { eprintln!("lanes: proved {name} {v}, but left as it is: {why}") } else { eprintln!("lanes: {name} {v}: {why}") }
        }
    }
    /// None: nothing is proved. Otherwise the rounds are independent of one another, whether that is used or not.
    fn lanes_before_(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], start: &str, b: &[TS], els: &[TS]) -> Option<()> {
        let ([s], [cond], true) = (srcs, conds, els.is_empty() && !self.f.side && self.f.loose.is_none() && !self.f.card) else { return None };
        // the C variable that the counter comes from, how many rounds are left, and what makes it go on by k rounds
        let step = match s.e.get(2).map(|e| &e.k) { Some(TX::Int(k)) => *k, _ => 0 };
        let v = s.vars.first().copied().filter(|v| *v != u32::MAX && self.f.locals[*v as usize].store == Store::Plain && !self.f.esc.contains(v));
        let (Some(v), false) = (v, cond.contains(['?', '('])) else { return no("a loop whose end is not known in front of it, or without a counter") };
        let (down, first, rounds, ends, on): (bool, String, String, (String, String), Box<dyn Fn(&str) -> String>) = match (s.kind, step, cond.split_once(" < "), cond.split_once(" > ")) {
            (Src::Range, 1, Some((lo, hi)), _) => (false, lo.into(), format!("{hi} - {lo}"), (lo.into(), format!("{hi} - 1")), Box::new(move |k| format!("{lo} += {k}"))),
            (Src::Range, -1, _, Some((lo, hi))) => (true, format!("({lo} - w_ + 1)"), format!("{lo} - {hi}"), (format!("{hi} + 1"), lo.into()), Box::new(move |k| format!("{lo} -= {k}"))),
            (Src::RevRange, 1, _, Some((n, "0"))) => {
                let Some(i) = start.lines().next().and_then(|l| l.split_once(" = ")).map(|l| l.1.trim_end_matches(';').to_string()) else { return no("a counter that comes from nowhere") };
                (true, format!("({i} - w_ + 1)"), n.into(), (format!("{i} - {n} + 1"), i.clone()), Box::new(move |k| format!("{i} -= {k}, {n} -= {k}")))
            }
            _ => return no("a loop that goes on by more than one"),
        };
        let p = self.independent(v, b, &Rounds { count: &rounds, least: &ends.0, most: &ends.1, down })?;
        let (apart, differ) = (p.apart, p.tests);
        let before = o.len();
        self.rows_abreast(o, srcs, conds, b, els, &differ);
        let abreast = o.len() != before;
        if apart.stores.is_empty() && !apart.elsewhere && apart.appends.is_empty() || abreast && !apart.appends.is_empty() { return if abreast { Some(()) } else { no("nothing is stored") }; }
        let after = self.left_behind(b, &apart.sets);
        let Some(mut lanes) = self.find_lanes(v, b, after, true) else { return Some(()) };
        lanes.down = down;
        lanes.near = apart.near;
        let differ = differ.replace("side_", &lanes.side.to_string());
        if let (Some(n), false, SIDE, false) = (self.few_turns(s), after, lanes.side, down) { Self::in_one_block(&mut lanes, n, v); }
        let Some(text) = self.write_lanes(v, &first, &lanes) else { return Some(()) };
        if lanes.all {
            writeln!(o, "if ({differ}) for (; {rounds} >= {0}; {1}) {{\n{text}}}", lanes.side, on(&lanes.side.to_string())).unwrap();
            return Some(());
        }
        // lists of lists have more to be tested
        let least = if apart.rows.is_empty() { LEAST } else { 2 * LEAST };
        let left = if after { format!("({rounds}) - 1") } else { rounds.clone() };
        // full blocks, whose size the C compiler knows, and then what is left of them; an error leaves the first loop early, and the ordinary loop has to find it
        let rest = text.replace(&format!("l_ < {};", lanes.side), "l_ < m_;");
        writeln!(o, "if ({rounds} >= {least} && {differ}) {{\nfor (; {left} >= {0}; {1}) {{\n{text}}}\nif ({left} >= {LEAST} && {left} < {0}) do {{\nconst int m_ = (int)({left});\n{rest}{2};\n}} while (0);\n}}", lanes.side, on(&lanes.side.to_string()), on("m_")).unwrap();
        Some(())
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
            Item::Loop(_, b, _) | Item::While(_, b, _) => carried(b, varying, true, kept, sums),
            Item::Either(_, a, b, _) => { carried(a, varying, inside, kept, sums); carried(b, varying, inside, kept, sums) }
            Item::Value(s, _) | Item::Put(s, _) => kept.extend(needs(&[s], varying).0),
            Item::Last(e, _) => each_expr(e, &mut |x| if let TX::Local(l) = x.k { if varying.contains(&l) { kept.insert(l); } }),
            Item::Append(..) => {}
        }
    }
}
/// The variables that a list of statements needs from before, and those that it sets
fn needs(b: &[&TS], varying: &HashSet<LocalId>) -> (HashSet<LocalId>, HashSet<LocalId>) {
    let (mut sure, mut open, mut own) = (HashSet::new(), HashSet::new(), HashSet::new());
    open_reads(b, varying, &mut sure, false, &mut open);
    for s in b { ranges::assigned(std::slice::from_ref(*s), &mut |l| { own.insert(l); }); }
    // set under a condition only: otherwise it keeps the value from before
    let skips = b.iter().any(|s| leaves(s));
    open.extend(own.iter().filter(|l| varying.contains(l) && (skips || !sure.contains(l))));
    (open, own)
}
/// Does the statement store into a list, other than those in `cells`?
fn stores(s: &TS, cells: &HashSet<LocalId>) -> bool {
    let mut hit = false;
    deep(std::slice::from_ref(s), &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { hit |= match root(p) { Some((_, false)) => false, Some((l, true)) => !cells.contains(&l), None => in_row(p).is_none_or(|r| !cells.contains(&r.0)) } });
    hit
}
/// Is there a `break` that leaves the loop with these statements?
fn has_break(b: &[TS]) -> bool { b.iter().any(|s| match &s.k { SX::Break => true, SX::If(_, a, b) => has_break(a) || has_break(b), SX::Block(a) => has_break(a), _ => false }) }
/// Only assignments and conditions, and `continue` when that is allowed?
fn simple(s: &TS, skip: bool) -> bool {
    let mut ok = true;
    deep(std::slice::from_ref(s), &mut |e| ok &= !matches!(e.k, TX::Block(..) | TX::Walrus(..)), &mut |_| {});
    deep(std::slice::from_ref(s), &mut |_| {}, &mut |s| ok &= matches!(s.k, SX::Set(..) | SX::Aug(..) | SX::If(..) | SX::Block(_)) || skip && matches!(s.k, SX::Continue));
    ok
}
/// All elements of lists in these statements, the outer ones first
fn places_in(b: &[&TS]) -> Vec<*const TE> {
    let mut found: Vec<*const TE> = vec![];
    for s in b { deep(std::slice::from_ref(*s), &mut |e| if let TX::Index(..) = &e.k { found.push(e) }, &mut |_| {}); }
    found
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
