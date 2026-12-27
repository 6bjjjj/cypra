//! Which values can the integers of a function have? This pass follows the statements in the order in which they run and keeps, for every point,
//! the smallest and the largest value of each variable, and how variables and lengths of lists compare: `i <= n - 1`, `n <= len(xs)`.
//! Conditions, loop headers, assignments and successful checks teach it something; what a call may change is forgotten (changes.rs). Loops are
//! walked again until nothing new comes up. So the code generator can leave out the checks of sums that stay in the range of their type,
//! of negative places, and of places behind the end of a list.
//!
//! For a function that is only called by name, the numbers that it is called with are known, too, and how they compare: `find(xs, 0, len(xs) - 1)`.
//! That needs a walk through all functions, again until nothing new comes up.
//!
//! The facts belong to places in the program text (addresses of tree nodes), not to variables: after `if i < len(xs):` more is known about i
//! than before. They hold because the checks in front of them have passed. Code that leaves checks out and tests afterwards whether it was
//! allowed to (blocks.rs) must not use them for memory accesses.
use super::changes::Changes;
use super::exprs::{const_val, te};
use super::stmts::deep;
use super::*;
use crate::ast::{BinOp, CmpOp};
use std::collections::BTreeMap as Map;

/// No list or text is longer.
const LONGEST: i128 = 1 << 47;
/// The ends of a range() are not further from 0: a loop tests that before its first round (CY_RANGE_MAX in gen.h).
const FARTHEST: i128 = 1 << 61;
/// Relations that are kept at one point
const MOST: usize = 40;
/// Tree nodes that are looked at in one function, and in the whole program
const PATIENCE: u32 = 400_000;
const PATIENCE_ALL: u32 = 4_000_000;

/// The addresses of tree nodes are spread well enough with a multiplication.
#[derive(Default, Clone, Copy)]
struct Spread(u64);
impl std::hash::Hasher for Spread {
    fn write(&mut self, b: &[u8]) {
        b.iter().for_each(|b| self.write_usize(*b as usize));
    }
    fn write_usize(&mut self, n: usize) {
        self.0 = (self.0.rotate_left(5) ^ n as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15);
    }
    fn finish(&self) -> u64 {
        self.0 ^ self.0 >> 32
    }
}
type ByPlace<T, V> = HashMap<*const T, V, std::hash::BuildHasherDefault<Spread>>;

/// What the generator can ask for, by the address of an expression
#[derive(Default)]
pub struct Facts {
    spans: ByPlace<TE, (i128, i128)>,
    /// Arithmetic whose result fits its type, conversions that change nothing, elements that exist
    sure: ByPlace<TE, bool>,
    /// `place op= value` whose result fits, by the place
    augs: ByPlace<TE, bool>,
    /// `a % b` with b > 0: 1 when -b <= a < 2 * b, 2 when 0 <= a < b
    wraps: ByPlace<TE, u8>,
}
impl Facts {
    /// Facts from another way through the same statements: only what holds for both stays.
    fn add(&mut self, new: Facts) {
        if self.spans.is_empty() && self.sure.is_empty() && self.augs.is_empty() && self.wraps.is_empty() {
            *self = new;
            return;
        }
        new.spans.into_iter().for_each(|(e, v)| self.span(e, v));
        for (to, from) in [(&mut self.sure, new.sure), (&mut self.augs, new.augs)] {
            from.into_iter().for_each(|(e, v)| *to.entry(e).or_insert(true) &= v);
        }
        new.wraps.into_iter().for_each(|(e, w)| self.wrap(e, w));
    }
    fn span(&mut self, e: *const TE, (lo, hi): (i128, i128)) {
        self.spans.entry(e).and_modify(|x| *x = (x.0.min(lo), x.1.max(hi))).or_insert((lo, hi));
    }
    fn wrap(&mut self, e: *const TE, w: u8) {
        self.wraps.entry(e).and_modify(|x| *x = w.min(*x)).or_insert(w);
    }
}

/// What is known about functions
#[derive(Default)]
pub struct Calls {
    results: HashMap<InstId, Returned>,
    facts: HashMap<InstId, std::rc::Rc<Facts>>,
}
/// An integer that a function returns: its bounds, and that it is at most (at least) parameter p, or the length of parameter p, plus k
#[derive(Clone, Default)]
struct Returned {
    lo: i128,
    hi: i128,
    up: Vec<((usize, bool), i64)>,
    down: Vec<((usize, bool), i64)>,
}

/// A number that relations speak about: an integer variable (even), the length of the list or text in a variable (odd), or a number that a
/// loop computed when it started
type Sym = u32;
const GHOST: Sym = 1 << 30;
fn var(l: LocalId) -> Sym {
    l * 2
}
fn len(l: LocalId) -> Sym {
    l * 2 + 1
}

/// A small map, sorted: states are copied all the time.
#[derive(Clone, Default, PartialEq)]
struct Bounds(Vec<(Sym, (i128, i128))>);
impl Bounds {
    fn get(&self, s: Sym) -> Option<(i128, i128)> {
        self.0.binary_search_by_key(&s, |x| x.0).ok().map(|i| self.0[i].1)
    }
    fn insert(&mut self, s: Sym, v: (i128, i128)) {
        match self.0.binary_search_by_key(&s, |x| x.0) {
            Ok(i) => self.0[i].1 = v,
            Err(i) => self.0.insert(i, (s, v)),
        }
    }
    fn remove(&mut self, s: Sym) {
        if let Ok(i) = self.0.binary_search_by_key(&s, |x| x.0) {
            self.0.remove(i);
        }
    }
}

#[derive(Clone, Default, PartialEq)]
struct State {
    /// Nothing gets here.
    dead: bool,
    /// Bounds that are better than those of the type
    vals: Bounds,
    /// (a, b, k): a <= b + k
    rels: Vec<(Sym, Sym, i64)>,
}

/// An integer, or the length of a list or text
#[derive(Clone, Debug)]
struct Val {
    lo: i128,
    hi: i128,
    /// (s, k): the value is at most s + k, at least s + k
    up: Vec<(Sym, i64)>,
    down: Vec<(Sym, i64)>,
    /// The two numbers whose sum it is, when half of it is wanted
    sum: Option<std::rc::Rc<(Val, Val)>>,
}
impl Val {
    fn of(lo: i128, hi: i128) -> Val {
        Val { lo, hi, up: vec![], down: vec![], sum: None }
    }
    fn sym(s: Sym, (lo, hi): (i128, i128)) -> Val {
        Val { up: vec![(s, 0)], down: vec![(s, 0)], ..Val::of(lo, hi) }
    }
    fn any() -> Val {
        Val::of(i128::MIN / 4, i128::MAX / 4)
    }
    /// The same number plus something between a and b
    fn moved(&self, a: i128, b: i128) -> Val {
        let add = |v: &[(Sym, i64)], d: i128| v.iter().filter_map(|(s, k)| Some((*s, small(*k as i128 + d)?))).collect();
        Val { up: add(&self.up, b), down: add(&self.down, a), ..Val::of(self.lo + a, self.hi + b) }
    }
    /// `s + k` when the value is exactly that
    fn exact(&self) -> Option<(Sym, i64)> {
        self.up.iter().find(|x| self.down.contains(x)).copied()
    }
    fn constant(&self) -> Option<i128> {
        (self.lo == self.hi).then_some(self.lo)
    }
}
fn small(k: i128) -> Option<i64> {
    (k.abs() < 1 << 50).then_some(k as i64)
}
/// Adds a relation to one of these lists, the strongest one for each partner
fn note(v: &mut Vec<(Sym, i64)>, s: Sym, k: i64, up: bool) -> bool {
    match v.iter_mut().find(|x| x.0 == s) {
        Some(x) if up && k < x.1 || !up && k > x.1 => x.1 = k,
        Some(_) => return false,
        None => v.push((s, k)),
    }
    true
}

impl State {
    fn relate(&mut self, a: Sym, b: Sym, k: i64) {
        if a == b {
            self.dead |= k < 0;
            return;
        }
        if let Some(r) = self.rels.iter_mut().find(|r| r.0 == a && r.1 == b) {
            r.2 = r.2.min(k);
        } else if self.rels.len() < MOST {
            self.rels.push((a, b, k));
        }
    }
    /// Everything that `s` is known to be at most (at least)
    fn reach(&self, s: Sym, up: bool) -> Vec<(Sym, i64)> {
        let mut out = Vec::with_capacity(8);
        out.push((s, 0i64));
        // each number is followed from again when a better relation to it was found; a contradiction would never end
        let (mut at, mut left) = (0, 4 * MOST);
        while at < out.len() && left > 0 {
            left -= 1;
            let (x, d) = out[at];
            let mut next = at + 1;
            for (a, b, k) in &self.rels {
                let (from, to, k) = if up { (*a, *b, *k) } else { (*b, *a, -*k) };
                if from != x || to == s {
                    continue;
                }
                let Some(k) = small(d as i128 + k as i128) else { continue };
                match out.iter().position(|q| q.0 == to) {
                    None => out.push((to, k)),
                    Some(i) if up && k < out[i].1 || !up && k > out[i].1 => {
                        out[i].1 = k;
                        next = next.min(i);
                    }
                    _ => {}
                }
            }
            at = next;
        }
        out
    }
    /// Forgets the number that `s` stood for, but not what follows about others.
    fn kill(&mut self, s: Sym) {
        let (below, above): (Vec<_>, Vec<_>) = (self.rels.iter().filter(|r| r.1 == s).map(|r| (r.0, r.2)).collect(), self.rels.iter().filter(|r| r.0 == s).map(|r| (r.1, r.2)).collect());
        self.rels.retain(|r| r.0 != s && r.1 != s);
        for (a, j) in &below {
            for (b, k) in &above {
                if let (Some(k), true) = (small(*j as i128 + *k as i128), a != b) {
                    self.relate(*a, *b, k);
                }
            }
        }
        self.vals.remove(s);
    }
    /// `s` becomes `s + k`.
    fn shift(&mut self, s: Sym, k: i64) {
        self.rels.retain_mut(|r| {
            let d = if r.0 == s { k } else if r.1 == s { -k } else { return true };
            small(r.2 as i128 + d as i128).map(|x| r.2 = x).is_some()
        });
    }
}

/// What a state says about the numbers in relations: (number, upper bound, all that it is at most), and (number, lower bound)
#[derive(Default)]
struct Seen {
    ups: Vec<(Sym, i128, Vec<(Sym, i64)>)>,
    lows: Vec<(Sym, i128)>,
}

/// Where control goes that leaves a loop in the middle
#[derive(Default)]
struct Exits {
    breaks: Option<State>,
    continues: Option<State>,
}

/// What was found out before a round of a loop
struct Found {
    facts: Facts,
    calls: usize,
    returned: Option<Returned>,
}
struct Round {
    end: State,
    exit: State,
    breaks: Option<State>,
    before: Found,
}

struct Ranges<'a, 'b> {
    g: &'a Gen<'b>,
    st: State,
    facts: Facts,
    writing: bool,
    loops: Vec<Exits>,
    /// Loops that were walked already: the state in front of them, and the one at the start of every round
    heads: ByPlace<TS, (State, State)>,
    /// Successful checks of the statement that is being looked at: they are known from the next statement on
    passed: Vec<(Sym, Sym, i64)>,
    least: Vec<(Sym, i128, i128)>,
    steps: u32,
    /// Counts the changes of numbers that relations speak about: what an operand said about them may be out of date after the next operand
    epoch: u32,
    ghosts: u32,
    ghost_of: HashMap<(*const TS, usize), Sym>,
    /// Numbers and lists in tuples: (variable, place) -> name of the number or length, type
    parts: Map<(LocalId, u32), (Sym, Ty)>,
    /// Calls of functions by name, with what is known about the arguments
    calls: Vec<(InstId, State)>,
    /// Parameters of the function that keep their value, and what the function returns
    params: Vec<LocalId>,
    returned: Option<Returned>,
    tables: ByPlace<TE, Option<(i128, i128)>>,
    /// The same for lists of tuples: a pair for each place that holds integers
    columns: ByPlace<TE, Option<std::rc::Rc<Vec<Option<(i128, i128)>>>>>,
    /// Is half of the value wanted that is being looked at?
    halving: bool,
    /// Variables that nothing mentions after a statement
    ends: ByPlace<TS, Vec<LocalId>>,
}

impl Gen<'_> {
    /// Finds the facts about function `self.f`, whose body this is.
    pub fn find_ranges(&mut self, b: &Body) {
        let i = self.f.inst;
        self.f.facts = match self.calls.facts.get(&i) {
            Some(f) => f.clone(),
            None => self.walk_ranges(b, State::default()).facts,
        };
    }
    /// What is known about the expressions of function `i`, wherever its code is written
    pub fn facts_of(&self, i: InstId) -> std::rc::Rc<Facts> { self.calls.facts.get(&i).cloned().unwrap_or_default() }
    /// Walks through function `self.f`, which starts in this state.
    fn walk_ranges(&mut self, b: &Body, start: State) -> Walked {
        // where failures are only noted (fuse.rs), a check that was passed says nothing
        if !self.sites.on || self.patience == 0 || self.quiet.contains(&self.f.inst) || off("ranges") {
            return Walked::default();
        }
        let mut set = HashSet::new();
        assigned(&b.stmts, &mut |l| {
            set.insert(l);
        });
        let mut r = Ranges::new(self);
        r.st = start;
        r.params = b.params.iter().map(|p| if set.contains(p) { u32::MAX } else { *p }).collect();
        r.ends = last_uses(b);
        r.block(&b.stmts);
        let (steps, facts, calls, returned) = (r.steps, r.facts, r.calls, r.returned);
        self.patience = self.patience.saturating_sub(steps);
        if steps > PATIENCE {
            return Walked::default();
        }
        Walked { done: true, facts: std::rc::Rc::new(facts), calls, returned }
    }

    /// Finds the facts about all functions.
    pub fn find_calls(&mut self) {
        let all = self.reached();
        if !self.sites.on || all.len() < 2 {
            return;
        }
        // functions that something else than a call by name may start
        let mut open: HashSet<InstId> = self.c.inits.iter().chain(self.c.tests.iter().map(|t| &t.1)).chain(self.c.dunders.values()).copied().collect();
        open.extend(self.c.virts.iter().flat_map(|v| v.impls.iter().map(|x| x.1)));
        let (mut weight, mut calls): (HashMap<InstId, u32>, HashMap<InstId, Vec<InstId>>) = Default::default();
        for i in &all {
            deep(&self.c.insts[*i as usize].body.stmts, &mut |e| {
                *weight.entry(*i).or_default() += 1;
                match &e.k {
                    TX::ItemFn(_, f) | TX::New(Some(f), ..) | TX::CallItem(f, ..) => {
                        open.insert(*f);
                    }
                    TX::Spawn(c) => open.extend(if let TX::Call(f, _) = &c.k { Some(*f) } else { None }),
                    TX::Call(f, _) => calls.entry(*i).or_default().push(self.canon_of(*f)),
                    _ => {}
                }
            }, &mut |_| {});
        }
        let open: HashSet<InstId> = open.into_iter().map(|i| self.canon_of(i)).collect();
        // Functions behind those that they call. This order for what they return, the opposite one for what they are called with: then most of
        // them are only looked at once.
        let (mut order, mut seen): (Vec<InstId>, HashSet<InstId>) = Default::default();
        for i in all.iter().filter(|i| open.contains(i)).chain(&all) {
            let mut todo = vec![(*i, false)];
            while let Some((i, done)) = todo.pop() {
                if done {
                    order.push(i);
                } else if seen.insert(i) {
                    todo.push((i, true));
                    todo.extend(calls.get(&i).into_iter().flatten().rev().map(|f| (*f, false)));
                }
            }
        }
        let rank: HashMap<InstId, usize> = order.iter().rev().enumerate().map(|(k, i)| (*i, k)).collect();
        // what these walks found out is true for every start; it is all there is to know about a function that starts with nothing known
        let mut free: HashMap<InstId, Walked> = HashMap::new();
        for i in &order {
            let x = &self.c.insts[*i as usize];
            if matches!(self.k(x.ret), TyK::Int(_)) && !x.is_gen && weight.get(i).is_some_and(|w| *w < 400) {
                let mut w = self.walk_function(*i, State::default());
                if let Some(r) = w.returned.take() {
                    self.calls.results.insert(*i, r);
                }
                if w.done {
                    free.insert(*i, w);
                }
            }
        }
        // what they are called with: what holds whenever a function starts that nothing calls in another way than by name
        let mut todo: std::collections::BTreeSet<(usize, InstId)> = all.iter().filter(|i| open.contains(i)).map(|i| (rank[i], *i)).collect();
        let mut walks: HashMap<InstId, u32> = HashMap::new();
        let mut facts = HashMap::new();
        let mut starts: HashMap<InstId, State> = HashMap::new();
        while let Some((_, i)) = todo.pop_first() {
            *walks.entry(i).or_default() += 1;
            let start = starts.get(&i).cloned().unwrap_or_default();
            let known = if start == State::default() { free.remove(&i) } else { None };
            let w = known.unwrap_or_else(|| self.walk_function(i, start));
            if !w.done && self.patience == 0 {
                // what was found is only true when everything has been seen: each function on its own, then
                self.patience = PATIENCE_ALL;
                return;
            }
            facts.insert(i, w.facts);
            if !w.done {
                // too large: its calls may pass anything
                let mut called = vec![];
                deep(&self.c.insts[i as usize].body.stmts, &mut |e| if let TX::Call(f, _) = &e.k { called.push(self.canon_of(*f)) }, &mut |_| {});
                called.into_iter().for_each(|f| if starts.insert(f, State::default()) != Some(State::default()) { todo.insert((rank[&f], f)); });
                continue;
            }
            for (f, st) in w.calls {
                if open.contains(&f) {
                    continue;
                }
                let new = match starts.get(&f) {
                    None => st,
                    Some(old) => {
                        let old = old.clone();
                        let locals = std::mem::take(&mut self.c.insts[f as usize].body.locals);
                        let me = std::mem::replace(&mut self.f, Fun { inst: f, locals, ..Fun::default() });
                        let r = Ranges::new(self);
                        let same = r.implies(&st, &old);
                        let new = if walks.get(&f).is_none_or(|n| *n < 2) { r.join(&old, &st) } else { r.widen(&old, &r.join(&old, &st)) };
                        self.c.insts[f as usize].body.locals = std::mem::replace(&mut self.f, me).locals;
                        if same {
                            continue;
                        }
                        new
                    }
                };
                starts.insert(f, new);
                todo.insert((rank[&f], f));
            }
        }
        self.calls.facts = facts;
        self.patience = PATIENCE_ALL;
    }
    fn walk_function(&mut self, i: InstId, start: State) -> Walked {
        let body = std::mem::take(&mut self.c.insts[i as usize].body);
        let x = &self.c.insts[i as usize];
        let f = Fun { inst: i, locals: body.locals.clone(), gen: x.is_gen, env: x.item, ..Fun::default() };
        // calls of itself need the parameters
        self.c.insts[i as usize].body = Body { locals: body.locals.clone(), params: body.params.clone(), stmts: vec![] };
        let me = std::mem::replace(&mut self.f, f);
        let w = self.walk_ranges(&body, start);
        self.f = me;
        self.c.insts[i as usize].body = body;
        w
    }

    /// Bounds of an integer expression of this function
    pub fn span_of(&self, e: &TE) -> Option<(i128, i128)> {
        self.f.facts.spans.get(&(e as *const TE)).copied()
    }
    /// Is this arithmetic without overflow, this conversion without change, this element inside of its list?
    pub fn is_sure(&self, e: &TE) -> bool {
        self.f.facts.sure.get(&(e as *const TE)) == Some(&true) && !self.adds_partly(e) || self.nest_plain(e)
    }
    pub fn aug_sure(&self, p: &TE) -> bool {
        self.f.facts.augs.get(&(p as *const TE)) == Some(&true) && own::var_of(p).is_none_or(|v| !self.f.partial.contains(&v))
    }
    /// Is this an addition to a sum that only covers some rounds of a loop?
    fn adds_partly(&self, e: &TE) -> bool {
        !self.f.partial.is_empty() && matches!(&e.k, TX::Bin(_, a, b) if [a, b].into_iter().any(|x| own::var_of(x).is_some_and(|v| self.f.partial.contains(&v))))
    }
    /// 1: this `a % b` is a, a + b or a - b; 2: it is a
    pub fn wraps(&self, e: &TE) -> u8 {
        self.f.facts.wraps.get(&(e as *const TE)).copied().unwrap_or(0)
    }
}
pub fn patience() -> u32 {
    PATIENCE_ALL
}

/// The result of a walk through one function
#[derive(Default)]
struct Walked {
    done: bool,
    facts: std::rc::Rc<Facts>,
    calls: Vec<(InstId, State)>,
    returned: Option<Returned>,
}

impl<'a, 'b> Ranges<'a, 'b> {
    fn new(g: &'a Gen<'b>) -> Self {
        Ranges {
            g, st: State::default(), facts: Facts::default(), writing: true, loops: vec![], heads: ByPlace::default(), passed: vec![], least: vec![], steps: 0, epoch: 0, ghosts: 0, ghost_of: HashMap::new(),
            parts: Map::new(), calls: vec![], params: vec![], returned: None, tables: ByPlace::default(), columns: ByPlace::default(), halving: false, ends: ByPlace::default(),
        }
    }
}

impl Ranges<'_, '_> {
    /// Notes what function `i` is called with, and says what it returns.
    fn called(&mut self, i: InstId, args: &[Val]) -> Val {
        let i = self.g.canon_of(i);
        let x = &self.g.c.insts[i as usize];
        if self.writing && !self.st.dead && x.item.is_none() && x.body.params.len() == args.len() {
            // the numbers that the parameters stand for: of a list its length, which has changed when a generator starts
            let syms: Vec<Option<Sym>> = x.body.params.iter().map(|p| {
                let l = &x.body.locals[*p as usize];
                match self.g.c.t.k(l.ty) {
                    _ if l.store != Store::Plain => None,
                    TyK::Int(_) | TyK::Bool => Some(var(*p)),
                    TyK::List(_) | TyK::Str if !x.is_gen => Some(len(*p)),
                    _ => None,
                }
            }).collect();
            let mut st = State::default();
            let side = |up: bool| -> Vec<Vec<(Sym, i64)>> { args.iter().map(|v| self.all(&self.st, if up { &v.up } else { &v.down }, up)).collect() };
            let (above, below) = (side(true), side(false));
            for (k, (s, v)) in syms.iter().zip(args).enumerate() {
                let Some(s) = s else { continue };
                let all = self.of_type(x.body.locals[x.body.params[k] as usize].ty).unwrap();
                if (v.lo, v.hi) != all {
                    st.vals.insert(*s, (v.lo.max(all.0), v.hi.min(all.1)));
                }
                for (j, (t, w)) in syms.iter().zip(args).enumerate() {
                    if let (Some(t), true) = (t, st.rels.len() < MOST / 2) {
                        if let Some(d) = gap(v.hi - w.lo, &above[k], &below[j]).filter(|d| s != t && d.abs() < 1 << 20 && v.constant().is_none_or(|_| w.constant().is_none())) {
                            st.relate(*s, *t, d);
                        }
                    }
                }
            }
            self.calls.push((i, st));
        }
        let Some(r) = self.g.calls.results.get(&i) else { return Val::any() };
        let mut v = Val::of(r.lo, r.hi);
        for ((p, _), k) in &r.up {
            let a = args[*p].moved(*k as i128, *k as i128);
            v.hi = v.hi.min(a.hi);
            v.up.extend(a.up);
        }
        for ((p, _), k) in &r.down {
            let a = args[*p].moved(*k as i128, *k as i128);
            v.lo = v.lo.max(a.lo);
            v.down.extend(a.down);
        }
        v
    }
    /// The function returns `v`.
    fn returns(&mut self, v: &Val) {
        if !self.writing || self.st.dead {
            return;
        }
        let sizes = &self.g.call_changes(self.g.f.inst);
        let side = |up: bool| -> Vec<((usize, bool), i64)> {
            let all = self.all(&self.st, if up { &v.up } else { &v.down }, up);
            let mut out = vec![];
            for (n, p) in self.params.iter().enumerate().filter(|p| *p.1 != u32::MAX) {
                let kept = !sizes.unknown && !sizes.sizes.contains(&self.g.c.t.sh(self.g.f.locals[*p as usize].ty));
                for (s, is_len) in [(var(*p), false), (len(*p), true)] {
                    if !is_len || kept || matches!(self.g.c.t.k(self.g.f.locals[*p as usize].ty), TyK::Str) {
                        out.extend(all.iter().find(|x| x.0 == s).map(|x| ((n, is_len), x.1)));
                    }
                }
            }
            out
        };
        let new = Returned { lo: v.lo, hi: v.hi, up: side(true), down: side(false) };
        self.returned = Some(match self.returned.take() {
            None => new,
            Some(old) => {
                let both = |a: &[((usize, bool), i64)], b: &[((usize, bool), i64)], up: bool| a.iter().filter_map(|(p, k)| b.iter().find(|x| x.0 == *p).map(|x| (*p, if up { x.1.max(*k) } else { x.1.min(*k) }))).collect();
                Returned { lo: old.lo.min(new.lo), hi: old.hi.max(new.hi), up: both(&old.up, &new.up, true), down: both(&old.down, &new.down, false) }
            }
        });
    }

    /// Integer and bool variables that only the statements of this function change
    fn tracked(&self, l: LocalId) -> bool {
        self.g.f.locals.get(l as usize).is_some_and(|x| x.store == Store::Plain && matches!(self.g.c.t.k(x.ty), TyK::Int(_) | TyK::Bool))
    }
    /// Variables that hold a list or a text
    fn measured(&self, l: LocalId) -> bool {
        self.g.f.locals.get(l as usize).is_some_and(|x| x.store == Store::Plain && matches!(self.g.c.t.k(x.ty), TyK::List(_) | TyK::Str))
    }
    fn of_type(&self, t: Ty) -> Option<(i128, i128)> {
        match self.g.c.t.k(t) {
            TyK::Int(k) => Some(k.range()),
            TyK::Bool => Some((0, 1)),
            TyK::List(_) | TyK::Str => Some((0, LONGEST)),
            _ => None,
        }
    }
    fn of_sym(&self, s: Sym) -> (i128, i128) {
        if s >= GHOST {
            return (-(1 << 63), (1 << 64) - 1);
        }
        if s & 1 == 1 { (0, LONGEST) } else { self.of_type(self.g.f.locals[s as usize / 2].ty).unwrap() }
    }
    fn get(&self, st: &State, s: Sym) -> (i128, i128) {
        st.vals.get(s).unwrap_or_else(|| self.of_sym(s))
    }
    /// The bounds of `s`, also those that follow from other numbers
    fn tight(&self, st: &State, s: Sym) -> (i128, i128) {
        (self.bottom(st, s), if st.rels.iter().any(|r| r.0 == s) { self.top(st, &st.reach(s, true)) } else { self.get(st, s).1 })
    }
    /// The upper bound of a number, by way of all that it is at most
    fn top(&self, st: &State, reach: &[(Sym, i64)]) -> i128 {
        reach.iter().map(|(t, k)| self.get(st, *t).1 + *k as i128).min().unwrap()
    }
    fn bottom(&self, st: &State, s: Sym) -> i128 {
        if !st.rels.iter().any(|r| r.1 == s) {
            return self.get(st, s).0;
        }
        st.reach(s, false).into_iter().map(|(t, k)| self.get(st, t).0 + k as i128).max().unwrap()
    }
    fn bound(&self, st: &mut State, s: Sym, lo: i128, hi: i128) {
        let (a, b) = self.get(st, s);
        let (lo, hi) = (lo.max(a), hi.min(b));
        if lo > hi {
            st.dead = true;
            return;
        }
        if (lo, hi) != (a, b) {
            st.vals.insert(s, (lo, hi));
        }
    }
    /// All that a value is known to be at most (at least), directly or by way of others
    fn all(&self, st: &State, v: &[(Sym, i64)], up: bool) -> Vec<(Sym, i64)> {
        let mut out = vec![];
        for (s, k) in v {
            for (t, j) in st.reach(*s, up) {
                if let Some(k) = small(*k as i128 + j as i128) {
                    note(&mut out, t, k, up);
                }
            }
        }
        out
    }
    /// The smallest k with a <= b + k. `seen`: what was found out about this state before
    fn above(&self, st: &State, a: Sym, b: Sym, seen: &mut Seen) -> Option<i64> {
        let i = seen.ups.iter().position(|x| x.0 == a).unwrap_or_else(|| {
            let r = st.reach(a, true);
            seen.ups.push((a, self.top(st, &r), r));
            seen.ups.len() - 1
        });
        let j = seen.lows.iter().position(|x| x.0 == b).unwrap_or_else(|| {
            seen.lows.push((b, self.bottom(st, b)));
            seen.lows.len() - 1
        });
        let direct = seen.ups[i].2.iter().find(|x| x.0 == b).map(|x| x.1);
        match (direct, small(seen.ups[i].1 - seen.lows[j].1)) {
            (Some(x), Some(y)) => Some(x.min(y)),
            (x, y) => x.or(y),
        }
    }
    /// Is a <= b + k certain?
    fn holds(&self, st: &State, (a, b, k): (Sym, Sym, i64), seen: &mut Seen) -> bool {
        st.rels.iter().any(|r| r.0 == a && r.1 == b && r.2 <= k) || self.above(st, a, b, seen).is_some_and(|j| j <= k)
    }

    // ---------------------------------------------------------------- states

    fn join(&self, a: &State, b: &State) -> State {
        if a.dead {
            return b.clone();
        }
        if b.dead || a == b {
            return a.clone();
        }
        let mut r = State::default();
        let mut i = 0;
        for (s, x) in &a.vals.0 {
            while i < b.vals.0.len() && b.vals.0[i].0 < *s {
                i += 1;
            }
            if let Some((_, y)) = b.vals.0.get(i).filter(|y| y.0 == *s) {
                let z = (x.0.min(y.0), x.1.max(y.1));
                if z != self.of_sym(*s) {
                    r.vals.0.push((*s, z));
                }
            }
        }
        let find = |st: &State, i: usize, (x, y): (Sym, Sym)| {
            let same = |q: &&(Sym, Sym, i64)| q.0 == x && q.1 == y;
            st.rels.get(i).filter(same).or_else(|| st.rels.iter().find(same)).map(|q| q.2) // mostly in the same place
        };
        let mut seen = Seen::default();
        for (i, (x, y, k)) in a.rels.iter().enumerate() {
            if let Some(j) = find(b, i, (*x, *y)).or_else(|| self.above(b, *x, *y, &mut seen)) {
                r.rels.push((*x, *y, j.max(*k)));
            }
        }
        seen = Seen::default();
        for (i, (x, y, k)) in b.rels.iter().enumerate() {
            if r.rels.len() < MOST && find(a, i, (*x, *y)).is_none() {
                r.rels.extend(self.above(a, *x, *y, &mut seen).map(|j| (*x, *y, j.max(*k))));
            }
        }
        r
    }
    fn join_opt(&self, a: State, b: Option<State>) -> State {
        match b {
            Some(b) => self.join(&a, &b),
            None => a,
        }
    }
    /// Is everything that `b` says true in `a`?
    fn implies(&self, a: &State, b: &State) -> bool {
        if a.dead {
            return true;
        }
        let mut seen = Seen::default();
        !b.dead && b.vals.0.iter().all(|(s, y)| {
            let x = self.get(a, *s);
            x.0 >= y.0 && x.1 <= y.1
        }) && b.rels.iter().all(|r| self.holds(a, *r, &mut seen))
    }
    /// A state that is true in `new`, too, and that a loop can only reach a few times
    fn widen(&self, old: &State, new: &State) -> State {
        const STEPS: [i128; 19] = [
            -(1 << 63), -(1 << 61), -(1 << 47), -(1 << 31), -(1 << 15), -256, -1, 0, 1, 7, 63, 255, 256, 65535, (1 << 31) - 1, (1 << 32) - 1, 1 << 47, 1 << 61, (1 << 63) - 1,
        ];
        let mut r = State::default();
        for (s, x) in &old.vals.0 {
            let y = self.get(new, *s);
            let all = self.of_sym(*s);
            let lo = if y.0 >= x.0 { x.0 } else { STEPS.iter().rev().copied().find(|k| *k <= y.0).unwrap_or(all.0).max(all.0) };
            let hi = if y.1 <= x.1 { x.1 } else { STEPS.iter().copied().find(|k| *k >= y.1).unwrap_or(all.1).min(all.1) };
            if (lo, hi) != all {
                r.vals.insert(*s, (lo, hi));
            }
        }
        let mut seen = Seen::default();
        r.rels = old.rels.iter().filter(|r| self.holds(new, **r, &mut seen)).copied().collect();
        r
    }

    // ---------------------------------------------------------------- changes

    /// Forgets the number that `s` stood for. Its partners keep the bounds that they had from it.
    fn kill(&mut self, s: Sym) {
        self.epoch += 1;
        self.passed.retain(|r| r.0 != s && r.1 != s);
        self.least.retain(|r| r.0 != s);
        if self.st.rels.iter().any(|r| r.0 == s || r.1 == s) {
            let (lo, hi) = self.tight(&self.st, s);
            let mut st = std::mem::take(&mut self.st);
            for (a, b, k) in st.rels.clone() {
                if b == s && a != s {
                    self.bound(&mut st, a, i128::MIN / 4, hi + k as i128);
                } else if a == s && b != s {
                    self.bound(&mut st, b, lo - k as i128, i128::MAX / 4);
                }
            }
            st.kill(s);
            self.st = st;
        }
        self.st.vals.remove(s);
    }
    /// Variable `l` gets the value `v`.
    fn assign(&mut self, s: Sym, v: &Val) {
        if self.st.dead {
            return;
        }
        self.epoch += 1;
        if let Some((_, k)) = v.exact().filter(|x| x.0 == s) {
            self.st.shift(s, k);
            // what other relations said about the old value, the bounds of the new one say as well
        } else {
            let ups: Vec<_> = self.all(&self.st, &v.up, true).into_iter().filter(|x| x.0 != s).collect();
            let downs: Vec<_> = self.all(&self.st, &v.down, false).into_iter().filter(|x| x.0 != s).collect();
            let direct = |t: &Sym, own: &[(Sym, i64)]| own.iter().any(|x| x.0 == *t) || own.iter().any(|x| x.0 == s);
            self.kill(s);
            for (t, k) in ups.iter().filter(|x| direct(&x.0, &v.up)) {
                self.st.relate(s, *t, *k);
            }
            for (t, k) in downs.iter().filter(|x| direct(&x.0, &v.down)) {
                self.st.relate(*t, s, -*k);
            }
        }
        let all = self.of_sym(s);
        let (lo, hi) = (v.lo.max(all.0), v.hi.min(all.1));
        if lo > hi {
            self.st.dead = true;
        } else if (lo, hi) == all {
            self.st.vals.remove(s);
        } else {
            self.st.vals.insert(s, (lo, hi));
        }
        self.passed.retain(|r| r.0 != s && r.1 != s);
        self.least.retain(|r| r.0 != s);
    }
    fn set_local(&mut self, l: LocalId, v: &Val) {
        if l == u32::MAX {
            return;
        }
        self.forget_parts(l);
        if self.tracked(l) {
            self.assign(var(l), v);
        } else if self.measured(l) {
            self.assign(len(l), v);
        }
    }
    fn top_local(&mut self, l: LocalId) {
        self.set_local(l, &Val::any());
    }

    /// May the list in variable `l` be the list `e`?
    fn same_list(&self, l: LocalId, e: &TE) -> bool {
        self.g.may_be_same(&te(TX::Local(l), self.g.f.locals[l as usize].ty, e.sp), e)
    }
    /// The variables with lists about whose length something is known
    fn known_lists(&self) -> Vec<LocalId> {
        let mut v: Vec<Sym> = self.st.vals.0.iter().map(|x| x.0).chain(self.st.rels.iter().flat_map(|r| [r.0, r.1])).filter(|s| *s < GHOST && s & 1 == 1).collect();
        v.sort();
        v.dedup();
        v.into_iter().map(|s| s / 2).filter(|l| matches!(self.g.c.t.k(self.g.f.locals[*l as usize].ty), TyK::List(_))).collect()
    }
    /// Forgets the lengths of all lists that may have changed, also of those that are in tuples.
    fn clobber(&mut self, c: &Changes) {
        if !c.unknown && c.sizes.is_empty() {
            return;
        }
        let hit = |me: &Self, t: Ty| matches!(me.g.c.t.k(t), TyK::List(_)) && (c.unknown || c.sizes.contains(&me.g.c.t.sh(t)));
        for l in self.known_lists() {
            if hit(self, self.g.f.locals[l as usize].ty) {
                self.kill(len(l));
            }
        }
        self.lose_parts(|me, t| hit(me, t));
    }
    fn lose_parts(&mut self, hit: impl Fn(&Self, Ty) -> bool) {
        let lost: Vec<Sym> = self.parts.values().filter(|p| hit(self, p.1)).map(|p| p.0).collect();
        lost.into_iter().for_each(|s| self.kill(s));
    }
    /// A list operation changes the length of list `e`: by one, or in an unknown way.
    fn resized(&mut self, e: &TE, one_more: bool) {
        let me = if let TX::Local(l) = e.k { Some(l).filter(|l| self.measured(*l)) } else { None };
        let list = self.g.c.t.sh(e.ty);
        self.lose_parts(|me, t| me.g.c.t.sh(t) == list);
        for l in self.known_lists() {
            if !self.same_list(l, e) {
                continue;
            }
            let s = len(l);
            if !one_more {
                self.kill(s);
                continue;
            }
            self.epoch += 1;
            let (lo, hi) = self.get(&self.st, s);
            let certain = me == Some(l);
            for r in &mut self.st.rels {
                if r.1 == s && certain && !(r.0 < GHOST && r.0 & 1 == 1) {
                    r.2 -= 1;
                } else if r.0 == s {
                    r.2 += 1;
                }
            }
            self.st.vals.insert(s, (if certain { lo + 1 } else { lo }, (hi + 1).min(LONGEST)));
            self.passed.retain(|r| r.0 != s);
        }
    }

    /// Every variable that these statements may assign to, and what else they may change, is unknown.
    fn havoc(&mut self, b: &[TS]) {
        let mut set: Vec<LocalId> = vec![];
        assigned(b, &mut |l| set.push(l));
        set.sort();
        set.dedup();
        set.into_iter().for_each(|l| if l != u32::MAX { self.forget(l) });
        let c = self.g.total_changes(b);
        self.clobber(&c);
    }
    fn forget(&mut self, l: LocalId) {
        self.forget_parts(l);
        if self.tracked(l) {
            self.kill(var(l));
        } else if self.measured(l) {
            self.kill(len(l));
        }
    }
    fn forget_parts(&mut self, l: LocalId) {
        let own: Vec<Sym> = self.parts.iter().filter(|p| p.0.0 == l).map(|p| p.1.0).collect();
        own.into_iter().for_each(|s| self.kill(s));
    }
    /// `t = (a, b)`: the parts of the hidden tuple behind `x, y = a, b`
    fn set_parts(&mut self, l: LocalId, types: &[Ty], vals: &[Val]) {
        for (k, (ty, v)) in types.iter().zip(vals).enumerate() {
            if self.of_type(*ty).is_some() {
                let next = GHOST + self.ghosts;
                let s = self.parts.entry((l, k as u32)).or_insert((next, *ty)).0;
                self.ghosts += (s == next) as u32;
                self.assign(s, v);
            }
        }
    }

    // ---------------------------------------------------------------- statements

    fn patient(&mut self) -> bool {
        self.steps += 1;
        self.steps <= PATIENCE
    }

    fn block(&mut self, b: &[TS]) {
        for s in b {
            if self.st.dead {
                return;
            }
            self.stmt(s);
            if let (Some(v), false) = (self.ends.get(&(s as *const TS)), self.st.dead) {
                v.clone().into_iter().for_each(|l| self.forget(l));
            }
        }
    }

    /// The checks of a statement, or of a condition, have passed.
    fn settle(&mut self) {
        if self.least.is_empty() && self.passed.is_empty() {
            return;
        }
        let mut st = std::mem::take(&mut self.st);
        for (s, lo, hi) in std::mem::take(&mut self.least) {
            self.bound(&mut st, s, lo, hi);
        }
        for (a, b, k) in std::mem::take(&mut self.passed) {
            st.relate(a, b, k);
        }
        self.st = st;
    }

    fn stmt(&mut self, s: &TS) {
        if !self.patient() {
            self.st = State { dead: true, ..State::default() };
            return;
        }
        // a statement inside of an expression runs after the operands in front of it
        self.settle();
        match &s.k {
            SX::Expr(e) => {
                self.eval(e);
                self.settle();
                self.st.dead |= matches!(self.g.c.t.k(e.ty), TyK::Never);
            }
            SX::Set(p, v) => {
                match (&p.k, &v.k) {
                    (TX::Local(l), TX::Tuple(items)) if self.g.f.locals[*l as usize].store == Store::Plain => {
                        let mut vals = self.vals(&items.iter().collect::<Vec<_>>());
                        // p = (p[1], p[0]): the old parts are gone
                        let old: Vec<Sym> = self.parts.iter().filter(|p| p.0.0 == *l).map(|p| p.1.0).collect();
                        vals.iter_mut().for_each(|v| {
                            v.up.retain(|x| !old.contains(&x.0));
                            v.down.retain(|x| !old.contains(&x.0));
                        });
                        self.forget(*l);
                        self.set_parts(*l, &items.iter().map(|x| x.ty).collect::<Vec<_>>(), &vals);
                    }
                    (TX::Local(l), _) => {
                        let x = self.eval(v);
                        self.set_local(*l, &x);
                        // dx, dy = STEPS[k] with a list of pairs that never changes
                        if let TX::Index(list, _) = &v.k {
                            self.set_columns(*l, list);
                        }
                        // the parts of a hidden tuple are used once
                        if let TX::TupleGet(t, k) = &v.k {
                            if let Some(t) = if let TX::Local(t) = t.k { Some(t).filter(|t| self.g.f.locals[*t as usize].name.starts_with('$')) } else { None } {
                                self.parts.get(&(t, *k)).map(|p| p.0).into_iter().for_each(|s| self.kill(s));
                            }
                        }
                    }
                    _ => {
                        self.eval(v);
                        self.place(p);
                    }
                }
                self.settle();
                self.st.dead |= matches!(self.g.c.t.k(v.ty), TyK::Never);
            }
            SX::Aug(p, op, v) => {
                self.place(p);
                let x = self.eval(v);
                if let TX::Local(l) = p.k {
                    self.top_local(l);
                }
                if matches!(self.g.c.t.k(p.ty), TyK::List(_)) { self.resized(p, false); }
                if let Some(t) = self.of_type(p.ty) {
                    if !matches!(self.g.c.t.k(p.ty), TyK::List(_) | TyK::Str) {
                        let (_, sure) = self.arith(*op, p.ty, &Val::of(t.0, t.1), &x, None);
                        self.write_sure(p, sure, 1);
                    }
                }
                self.settle();
            }
            SX::If(c, a, b) => {
                let (t, f) = self.cond(c);
                self.st = t;
                self.block(a);
                let t = std::mem::replace(&mut self.st, f);
                self.block(b);
                self.st = self.join(&t, &self.st);
            }
            SX::While(c, b, e) => {
                let entry = std::mem::take(&mut self.st);
                let (exit, breaks) = self.rounds(s, entry, |me| {
                    let (t, f) = me.cond(c);
                    me.st = t;
                    me.block(b);
                    f
                });
                self.st = exit;
                self.block(e);
                let end = std::mem::take(&mut self.st);
                self.st = self.join_opt(end, breaks);
            }
            SX::For(srcs, b, e) => self.for_loop(s, srcs, b, e),
            SX::ParFor { var: v, lo, hi, body, first_inner, end_inner, reductions, .. } => {
                let (lo, hi) = (self.eval(lo), self.eval(hi));
                self.settle();
                let entry = self.st.clone();
                for l in *first_inner..*end_inner {
                    self.forget(l);
                }
                reductions.iter().for_each(|r| self.forget(r.0));
                self.havoc(body);
                // the body does not change what the ends are made of
                let mut set = vec![];
                assigned(body, &mut |l| set.push(l));
                self.tested_end(&lo, &set);
                self.tested_end(&hi, &set);
                let stays = |v: &[(Sym, i64)]| -> Vec<(Sym, i64)> { v.iter().filter(|x| x.0 >= GHOST || !set.contains(&(x.0 / 2)) && x.0 % 2 == 0).copied().collect() };
                self.set_local(*v, &Val { up: stays(&hi.moved(-1, -1).up), down: stays(&lo.down), ..Val::of(lo.lo.max(-FARTHEST), hi.hi.min(FARTHEST) - 1) });
                let loops = std::mem::replace(&mut self.loops, vec![Exits::default()]);
                self.block(body);
                self.loops = loops;
                self.st = entry;
                reductions.iter().for_each(|r| self.forget(r.0));
                self.havoc(body);
            }
            SX::Arms(arms) => {
                let mut out = State { dead: true, ..State::default() };
                for a in arms {
                    let (t, mut f) = self.cond(&a.cond);
                    self.st = t;
                    self.block(&a.binds);
                    if let Some(g) = &a.guard {
                        let (t, g) = self.cond(g);
                        f = self.join(&f, &g);
                        self.st = t;
                    }
                    self.block(&a.body);
                    out = self.join(&out, &self.st);
                    self.st = f;
                }
                self.st = self.join(&out, &self.st);
            }
            SX::Return(v) => {
                if let Some(v) = v {
                    let x = self.eval(v);
                    if matches!(self.g.c.t.k(v.ty), TyK::Int(_)) {
                        self.returns(&x);
                    }
                }
                self.end();
            }
            SX::Raise(v) => {
                v.iter().for_each(|v| {
                    self.eval(v);
                });
                self.end();
            }
            SX::Break | SX::Continue => {
                let st = std::mem::replace(&mut self.st, State { dead: true, ..State::default() });
                if let Some(mut l) = self.loops.pop() {
                    let to = if matches!(s.k, SX::Break) { &mut l.breaks } else { &mut l.continues };
                    let old = to.take();
                    *to = Some(self.join_opt(st, old));
                    self.loops.push(l);
                }
            }
            SX::Yield(v) => {
                self.eval(v);
                self.settle();
                // the consumer runs now
                self.clobber(&Changes::all());
            }
            SX::Block(b) => self.block(b),
            SX::Try { body, handlers, orelse, finally } => self.try_block(body, handlers, orelse, finally),
        }
    }
    fn end(&mut self) {
        self.passed.clear();
        self.least.clear();
        self.st = State { dead: true, ..State::default() };
    }

    fn try_block(&mut self, body: &[TS], handlers: &[THandler], orelse: &[TS], finally: &[TS]) {
        // an exception may come from anywhere in the body
        let mut thrown = self.st.clone();
        std::mem::swap(&mut self.st, &mut thrown);
        self.havoc(body);
        std::mem::swap(&mut self.st, &mut thrown);
        // a `break` in here runs `finally` first
        let depth = self.loops.len();
        self.loops.push(Exits::default());
        self.block(body);
        let mut out = if orelse.is_empty() {
            std::mem::take(&mut self.st)
        } else {
            self.block(orelse);
            std::mem::take(&mut self.st)
        };
        for h in handlers {
            self.st = thrown.clone();
            self.block(&h.body);
            out = self.join(&out, &self.st);
        }
        let own = self.loops.pop().unwrap();
        debug_assert_eq!(depth, self.loops.len());
        if !finally.is_empty() {
            // it is written several times: after the body, before every `break` and `return`, and for exceptions. One walk covers all of them.
            self.st = thrown.clone();
            handlers.iter().for_each(|h| self.havoc(&h.body));
            self.havoc(orelse);
            self.block(finally);
            let after = std::mem::replace(&mut self.st, out);
            let writing = std::mem::replace(&mut self.writing, false);
            self.block(finally);
            out = std::mem::take(&mut self.st);
            self.writing = writing;
            out.dead |= after.dead;
        }
        if let Some(mut l) = self.loops.pop() {
            for (from, to) in [(own.breaks, &mut l.breaks), (own.continues, &mut l.continues)] {
                if let Some(mut st) = from {
                    std::mem::swap(&mut self.st, &mut st);
                    self.havoc(finally);
                    std::mem::swap(&mut self.st, &mut st);
                    let old = to.take();
                    *to = Some(self.join_opt(st, old));
                }
            }
            self.loops.push(l);
        }
        self.st = out;
    }

    /// Walks a loop until what is known at the start of a round is true for every round. `round` runs one and returns the state in which the
    /// loop ends. Returns that state, and the one of `break`.
    fn rounds(&mut self, s: &TS, entry: State, mut round: impl FnMut(&mut Self) -> State) -> (State, Option<State>) {
        let key = s as *const TS;
        let mut one = |me: &mut Self, head: State| {
            let found = Found { facts: std::mem::take(&mut me.facts), calls: me.calls.len(), returned: me.returned.clone() };
            me.st = head;
            me.loops.push(Exits::default());
            let exit = round(me);
            let l = me.loops.pop().unwrap();
            let end = std::mem::take(&mut me.st);
            Round { end: me.join_opt(end, l.continues), exit, breaks: l.breaks, before: found }
        };
        // what a round has found out holds if the state that it began with is true for every round
        let (mut head, known) = match self.heads.get(&key) {
            Some((before, head)) if *before == entry => (head.clone(), true),
            Some((_, h)) => (self.join(&entry, h), false),
            None => (entry.clone(), false),
        };
        let mut turn = 0;
        let last = loop {
            let r = one(self, head.clone());
            if known {
                break r;
            }
            let next = self.join(&entry, &r.end);
            if self.implies(&next, &head) {
                if self.implies(&head, &next) {
                    break r;
                }
                self.undo(r);
                // what one round makes of a state that is always true is always true, and says more
                let r = one(self, next.clone());
                let more = self.join(&entry, &r.end);
                head = next;
                if self.implies(&head, &more) || !self.implies(&more, &head) {
                    break r;
                }
                self.undo(r);
                head = more;
                break one(self, head.clone());
            }
            self.undo(r);
            turn += 1;
            head = if turn < 2 { self.join(&head, &next) } else { self.widen(&head, &next) };
            if turn > 12 {
                // it does not settle: nothing is known
                head = State::default();
                break one(self, head.clone());
            }
        };
        if !known {
            self.heads.insert(key, (entry, head));
        }
        let new = std::mem::replace(&mut self.facts, last.before.facts);
        self.facts.add(new);
        (last.exit, last.breaks)
    }
    /// Forgets what was found out in a round.
    fn undo(&mut self, r: Round) {
        self.facts = r.before.facts;
        self.calls.truncate(r.before.calls);
        self.returned = r.before.returned;
    }

    fn for_loop(&mut self, s: &TS, srcs: &[LoopSrc], b: &[TS], e: &[TS]) {
        let all: Vec<&TE> = srcs.iter().flat_map(|s| s.e.iter()).collect();
        let mut rest = self.vals(&all).into_iter();
        let vals: Vec<Vec<Val>> = srcs.iter().map(|s| rest.by_ref().take(s.e.len()).collect()).collect();
        self.settle();
        if self.st.dead {
            return;
        }
        // The limits are read once: they get names of their own, which nothing in the loop changes.
        let mut limits: Vec<Vec<Val>> = vec![];
        for (k, (src, v)) in srcs.iter().zip(&vals).enumerate() {
            limits.push(match src.kind {
                Src::Range | Src::RevRange => vec![self.named(s, 2 * k, &v[0]), self.named(s, 2 * k + 1, &v[1])],
                Src::List | Src::Str => vec![self.named(s, 2 * k, &v[0])],
                _ => vec![],
            });
        }
        let mut set = vec![];
        assigned(b, &mut |l| set.push(l));
        let grown = self.append_loop(srcs, b, &vals, &limits, &set);
        let entry = self.st.clone();
        let runs = srcs.iter().any(|s| self.g.runs_code(s));
        let (exit, breaks) = self.rounds(s, entry, |me| {
            if runs {
                // other code runs until the next value is there, or until it is certain that there is none
                me.clobber(&Changes::all());
            }
            let end = me.st.clone();
            for (src, (v, l)) in srcs.iter().zip(vals.iter().zip(&limits)) {
                me.next_value(srcs, src, v, l, &set);
            }
            me.block(b);
            end
        });
        self.st = exit;
        if let (Some((out, n)), false) = (grown, self.st.dead) {
            self.assign(len(out), &n);
        }
        self.block(e);
        let end = std::mem::take(&mut self.st);
        self.st = self.join_opt(end, breaks);
        for v in limits.iter().flatten() {
            v.exact().into_iter().for_each(|x| self.kill(x.0));
        }
    }
    /// A name for the number `v` that lasts as long as loop `s`; constants need none.
    fn named(&mut self, s: &TS, k: usize, v: &Val) -> Val {
        if v.constant().is_some() {
            return Val::of(v.lo, v.hi);
        }
        let next = GHOST + self.ghosts;
        let g = *self.ghost_of.entry((s as *const TS, k)).or_insert(next);
        self.ghosts += (g == next) as u32;
        self.assign(g, v);
        Val::sym(g, (v.lo, v.hi))
    }
    /// The variables of a source get their values for the next round.
    fn next_value(&mut self, srcs: &[LoopSrc], src: &LoopSrc, vals: &[Val], limits: &[Val], set: &[LocalId]) {
        let Some(&v) = src.vars.first() else { return };
        // the list in a variable that the loop does not assign to
        // (a generator beside it may have changed the list after its element was taken)
        let runs = srcs.iter().any(|s| self.g.runs_code(s));
        let kept = |me: &Self, e: &TE| if let TX::Local(l) = e.k { Some(l).filter(|l| !runs && me.measured(*l) && !set.contains(l)) } else { None };
        match src.kind {
            Src::Range | Src::RevRange => {
                limits.iter().chain(&vals[..2]).for_each(|v| self.tested_end(v, set));
                let near = |v: &Val| Val { lo: v.lo.max(-FARTHEST), hi: v.hi.min(FARTHEST), ..v.clone() };
                let (lo, hi, step) = (&near(&limits[0]), &near(&limits[1]), &vals[2]);
                let x = if step.lo > 0 {
                    // the loop runs, so the first number is below the end
                    self.assume(lo, hi, -1);
                    Val { up: hi.moved(-1, -1).up, down: lo.down.clone(), ..Val::of(lo.lo, hi.hi - 1) }
                } else if step.hi < 0 {
                    self.assume(hi, lo, -1);
                    Val { up: lo.up.clone(), down: hi.moved(1, 1).down, ..Val::of(hi.lo + 1, lo.hi) }
                } else {
                    Val::of(lo.lo.min(hi.lo), lo.hi.max(hi.hi))
                };
                self.set_local(v, &x);
            }
            Src::Count => {
                // enumerate: the number of the element of the list next to it, which is as long as the loop finds it now
                let mut x = Val::of(vals[0].lo, vals[0].hi + LONGEST - 1);
                for s in srcs.iter().filter(|s| s.kind == Src::List) {
                    if let Some(l) = kept(self, &s.e[0]) {
                        x.hi = x.hi.min(vals[0].hi + self.tight(&self.st, len(l)).1 - 1);
                        x.up.extend(vals[0].constant().and_then(|c| small(c - 1)).map(|d| (len(l), d)));
                    } else if let Some(n) = self.g.list_facts(&s.e[0]).len {
                        x.hi = x.hi.min(vals[0].hi + n as i128 - 1);
                    }
                }
                self.set_local(v, &x);
            }
            Src::List => {
                if let Some(l) = kept(self, &src.e[0]) {
                    // a round means that the list is not empty
                    let mut st = std::mem::take(&mut self.st);
                    self.bound(&mut st, len(l), 1, LONGEST);
                    self.st = st;
                }
                let x = self.elements(&src.e[0]).map_or_else(Val::any, |x| Val::of(x.0, x.1));
                self.set_local(v, &x);
                self.set_columns(v, &src.e[0]);
            }
            _ => src.vars.iter().for_each(|v| self.top_local(*v)),
        }
    }
    /// The body of a loop runs: so the end `v` of its range has been tested, see FARTHEST. `set`: what the body changes
    fn tested_end(&mut self, v: &Val, set: &[LocalId]) {
        if let Some((s, k)) = v.exact().filter(|x| x.0 >= GHOST || !set.contains(&(x.0 / 2))) {
            let mut st = std::mem::take(&mut self.st);
            self.bound(&mut st, s, -FARTHEST - k as i128, FARTHEST - k as i128);
            self.st = st;
        }
    }
    /// `for x in ...: out.append(...)`: the length of `out` after the loop
    fn append_loop(&mut self, srcs: &[LoopSrc], b: &[TS], vals: &[Vec<Val>], limits: &[Vec<Val>], set: &[LocalId]) -> Option<(LocalId, Val)> {
        let ([src], [TS { k: SX::Expr(TE { k: TX::Op("list.append", v), .. }), .. }]) = (srcs, b) else { return None };
        let TX::Local(out) = v[0].k else { return None };
        if !self.measured(out) || set.contains(&out) || src.vars.contains(&out) {
            return None;
        }
        let c = self.g.expr_changes(&v[1]);
        // the list that the loop walks over may get longer or shorter, too
        if c.unknown || c.sizes.contains(&self.g.c.t.sh(v[0].ty)) || src.kind == Src::List && c.sizes.contains(&self.g.c.t.sh(src.e[0].ty)) {
            return None;
        }
        let rounds = match src.kind {
            Src::Range if vals[0][2].constant() == Some(1) => {
                let (from, to) = (limits[0][0].constant()?, &limits[0][1]);
                // at least to - from rounds, and no more unless that is negative
                let mut n = to.moved(-from, -from);
                if n.lo < 0 {
                    n.up.clear();
                }
                (n.lo, n.hi) = (n.lo.max(0), n.hi.max(0));
                n
            }
            Src::List if !self.same_list(out, &src.e[0]) => limits[0][0].clone(),
            Src::Str => limits[0][0].clone(),
            _ => return None,
        };
        let (lo, hi) = self.get(&self.st, len(out));
        (lo == hi).then(|| (out, rounds.moved(lo, lo)))
    }
    /// Bounds of the numbers in a list that never changes
    fn elements(&mut self, e: &TE) -> Option<(i128, i128)> {
        let TyK::List(t) = self.g.c.t.k(e.ty) else { return None };
        if !matches!(self.g.c.t.k(*t), TyK::Int(_)) {
            return None;
        }
        if let Some(x) = self.tables.get(&(e as *const TE)) {
            return *x;
        }
        let span = |v: &[TE]| {
            let v: Vec<i128> = v.iter().map(const_val).collect::<Option<_>>()?;
            Some((*v.iter().min()?, *v.iter().max()?))
        };
        let x = if let TX::List(v) = &e.k { span(v) } else { self.g.constant_items(e).and_then(|v| span(&v)).or_else(|| self.g.constant_rows(e).map(|r| (r.1, r.2))) };
        self.tables.insert(e, x);
        x
    }

    /// Variable `l` is an element of `list`: bounds of its parts, when this is a list of tuples that never changes.
    fn set_columns(&mut self, l: LocalId, list: &TE) {
        let TyK::List(t) = self.g.c.t.k(list.ty) else { return };
        let TyK::Tuple(types) = self.g.c.t.k(*t).clone() else { return };
        if self.g.f.locals.get(l as usize).is_none_or(|x| x.store != Store::Plain) {
            return;
        }
        let found = match self.columns.get(&(list as *const TE)) {
            Some(x) => x.clone(),
            None => {
                let items = if let TX::List(v) = &list.k { Some(std::rc::Rc::new(v.clone())) } else { self.g.constant_items(list) };
                let column = |k: usize| {
                    let v: Vec<i128> = items.as_ref()?.iter().map(|x| if let TX::Tuple(p) = &x.k { const_val(p.get(k)?) } else { None }).collect::<Option<_>>()?;
                    Some((*v.iter().min()?, *v.iter().max()?))
                };
                let v: Vec<Option<(i128, i128)>> = (0..types.len()).map(column).collect();
                let x = v.iter().any(|x| x.is_some()).then(|| std::rc::Rc::new(v));
                self.columns.insert(list, x.clone());
                x
            }
        };
        if let Some(v) = found {
            let vals: Vec<Val> = v.iter().map(|x| x.map_or_else(Val::any, |x| Val::of(x.0, x.1))).collect();
            self.set_parts(l, &types, &vals);
        }
    }

    // ---------------------------------------------------------------- conditions

    /// The states in which the condition is true, and in which it is false
    fn cond(&mut self, e: &TE) -> (State, State) {
        self.settle(); // checks that have passed before the condition
        let nowhere = || State { dead: true, ..State::default() };
        let int = |me: &Self, t: Ty| matches!(me.g.c.t.k(t), TyK::Int(_) | TyK::Bool);
        match &e.k {
            _ if self.st.dead => (nowhere(), nowhere()),
            TX::Not(x) => {
                let (t, f) = self.cond(x);
                (f, t)
            }
            TX::And(a, b) => {
                let (t, f) = self.cond(a);
                self.st = t;
                let (t, g) = self.cond(b);
                (t, self.join(&f, &g))
            }
            TX::Or(a, b) => {
                let (t, f) = self.cond(a);
                self.st = f;
                let (u, f) = self.cond(b);
                (self.join(&t, &u), f)
            }
            TX::Cond(c, a, b) => {
                let (t, f) = self.cond(c);
                self.st = t;
                let (t1, f1) = self.cond(a);
                self.st = f;
                let (t2, f2) = self.cond(b);
                (self.join(&t1, &t2), self.join(&f1, &f2))
            }
            TX::Block(b, r) => {
                self.block(b);
                self.cond(r)
            }
            TX::Truthy(x) if self.of_type(x.ty).is_some() => {
                let v = self.eval(x);
                self.settle();
                let (st, zero) = (std::mem::take(&mut self.st), Val::of(0, 0));
                (self.refine(st.clone(), CmpOp::Ne, &v, &zero), self.refine(st, CmpOp::Eq, &v, &zero))
            }
            TX::Cmp(op, a, b) if int(self, a.ty) && int(self, b.ty) => {
                let v = self.vals(&[a, b]);
                self.settle();
                let not = match op {
                    CmpOp::Lt => CmpOp::Ge,
                    CmpOp::Le => CmpOp::Gt,
                    CmpOp::Gt => CmpOp::Le,
                    CmpOp::Ge => CmpOp::Lt,
                    CmpOp::Eq => CmpOp::Ne,
                    CmpOp::Ne => CmpOp::Eq,
                    _ => return (self.st.clone(), std::mem::take(&mut self.st)),
                };
                let st = std::mem::take(&mut self.st);
                (self.refine(st.clone(), *op, &v[0], &v[1]), self.refine(st, not, &v[0], &v[1]))
            }
            _ => {
                let v = self.eval(e);
                self.settle();
                let st = std::mem::take(&mut self.st);
                match v.constant() {
                    Some(0) => (nowhere(), st),
                    Some(1) => (st, nowhere()),
                    _ => (st.clone(), st),
                }
            }
        }
    }
    /// The state `st` when `a op b` is true
    fn refine(&self, mut st: State, op: CmpOp, a: &Val, b: &Val) -> State {
        match op {
            CmpOp::Lt => self.at_most(&mut st, a, b, -1),
            CmpOp::Le => self.at_most(&mut st, a, b, 0),
            CmpOp::Gt => self.at_most(&mut st, b, a, -1),
            CmpOp::Ge => self.at_most(&mut st, b, a, 0),
            CmpOp::Eq => {
                self.at_most(&mut st, a, b, 0);
                self.at_most(&mut st, b, a, 0);
            }
            _ => {
                if a.constant().is_some() && a.constant() == b.constant() {
                    st.dead = true;
                }
                // different numbers, and one is not larger than the other
                if self.least_gap(&st, a, b) == Some(0) {
                    self.at_most(&mut st, a, b, -1);
                } else if self.least_gap(&st, b, a) == Some(0) {
                    self.at_most(&mut st, b, a, -1);
                }
            }
        }
        st
    }
    fn assume(&mut self, a: &Val, b: &Val, d: i64) {
        let mut st = std::mem::take(&mut self.st);
        self.at_most(&mut st, a, b, d);
        self.st = st;
    }
    /// Now a <= b + d.
    fn at_most(&self, st: &mut State, a: &Val, b: &Val, d: i64) {
        if a.lo > b.hi + d as i128 {
            st.dead = true;
            return;
        }
        for (s, k) in &a.down {
            self.bound(st, *s, i128::MIN / 4, b.hi + d as i128 - *k as i128);
            for (t, j) in &b.up {
                if let Some(k) = small(*j as i128 + d as i128 - *k as i128) {
                    st.relate(*s, *t, k);
                }
            }
        }
        for (t, j) in &b.up {
            self.bound(st, *t, a.lo - d as i128 - *j as i128, i128::MAX / 4);
        }
    }
    /// The smallest d for which a <= b + d is certain
    fn least_gap(&self, st: &State, a: &Val, b: &Val) -> Option<i64> {
        if a.up.is_empty() || b.down.is_empty() {
            return small(a.hi - b.lo);
        }
        gap(a.hi - b.lo, &self.all(st, &a.up, true), &self.all(st, &b.down, false))
    }

    // ---------------------------------------------------------------- expressions

    fn write_sure(&mut self, e: &TE, sure: bool, table: u8) {
        if self.writing && !self.st.dead {
            let t = if table == 0 { &mut self.facts.sure } else { &mut self.facts.augs };
            *t.entry(e).or_insert(true) &= sure;
        }
    }
    /// The values of operands that are evaluated one after the other
    fn vals(&mut self, es: &[&TE]) -> Vec<Val> {
        let mut out: Vec<Val> = vec![];
        for e in es {
            let before = self.epoch;
            let v = self.eval(e);
            if self.epoch != before {
                // what the others were compared with may have changed; and of a list only the reference is taken, so its length may be another one now: xs[drain(xs)], xs + [xs.pop()]
                for (x, old) in out.iter_mut().zip(es) {
                    (x.up, x.down, x.sum) = (vec![], vec![], None);
                    if matches!(self.g.c.t.k(old.ty), TyK::List(_)) && !matches!(old.k, TX::List(_) | TX::Bytes(_)) && self.g.list_facts(old).len.is_none() { (x.lo, x.hi) = (0, LONGEST); }
                }
            }
            out.push(v);
        }
        out
    }
    fn place(&mut self, p: &TE) {
        match &p.k {
            TX::Index(..) => {
                self.eval(p);
            }
            TX::Field(b, ..) | TX::Unwrap(b, _) => self.place(b),
            TX::Local(_) | TX::Global { .. } => {}
            _ => {
                self.eval(p);
            }
        }
    }

    /// The value of an integer expression, or the length of a list or text
    fn eval(&mut self, e: &TE) -> Val {
        self.steps += 1;
        let mut v = self.value(e);
        let Some((lo, hi)) = self.of_type(e.ty) else { return v };
        (v.lo, v.hi) = (v.lo.max(lo), v.hi.min(hi));
        if v.lo > v.hi {
            // the operation always fails
            self.st.dead = true;
            return Val::of(lo, hi);
        }
        if self.writing && !self.st.dead && !matches!(e.k, TX::Int(_) | TX::Bool(_)) && !matches!(self.g.c.t.k(e.ty), TyK::List(_) | TyK::Str) {
            self.facts.span(e, (v.lo, v.hi));
        }
        v
    }

    fn value(&mut self, e: &TE) -> Val {
        let int = |me: &Self, t: Ty| matches!(me.g.c.t.k(t), TyK::Int(_) | TyK::Bool);
        match &e.k {
            TX::Int(v) => Val::of(*v, *v),
            TX::Bool(b) => Val::of(*b as i128, *b as i128),
            TX::Str(s) => Val::of(s.chars().count() as i128, s.chars().count() as i128),
            TX::Bytes(b) => Val::of(b.len() as i128, b.len() as i128),
            TX::Local(l) if self.tracked(*l) => Val::sym(var(*l), self.tight(&self.st, var(*l))),
            TX::Local(l) if self.measured(*l) => {
                let mut v = Val::sym(len(*l), self.tight(&self.st, len(*l)));
                if let Some(n) = self.g.list_facts(e).len {
                    (v.lo, v.hi) = (n as i128, n as i128);
                }
                v
            }
            TX::Local(_) | TX::Global { .. } | TX::Float(_) | TX::None | TX::SelfItem => match self.g.list_facts(e).len {
                Some(n) => Val::of(n as i128, n as i128),
                None => Val::any(),
            },
            TX::Num(x) => {
                let v = self.eval(x);
                if !int(self, x.ty) || !int(self, e.ty) {
                    return Val::any();
                }
                let (lo, hi) = self.of_type(e.ty).unwrap();
                self.write_sure(e, v.lo >= lo && v.hi <= hi, 0);
                v
            }
            TX::Bin(op, a, b) => {
                let halving = std::mem::replace(&mut self.halving, halves(*op, b));
                let v = self.vals(&[a, b]);
                self.halving = halving;
                if matches!(self.g.c.t.k(e.ty), TyK::Int(_)) && int(self, a.ty) && int(self, b.ty) {
                    let (mut r, sure) = self.arith(*op, e.ty, &v[0], &v[1], Some((a, b)));
                    if let Some(h) = self.middle(*op, a, b, &v[0]) {
                        (r.up, r.down) = (h.up, h.down);
                    }
                    self.write_sure(e, sure, 0);
                    if *op == BinOp::Mod && v[1].lo > 0 {
                        let none = v[0].lo >= 0 && self.least_gap(&self.st, &v[0], &v[1]).is_some_and(|d| d < 0);
                        let once = v[0].lo + v[1].lo >= 0 && (self.below_twice(&v[0], &v[1]) || self.two_below(a, &v[1]));
                        if self.writing && !self.st.dead {
                            let w = if none { 2 } else { once as u8 };
                            self.facts.wrap(e, w);
                        }
                    }
                    return r;
                }
                if *op == BinOp::Add && matches!(self.g.c.t.k(e.ty), TyK::List(_) | TyK::Str) && self.g.c.t.sh(a.ty) == self.g.c.t.sh(b.ty) {
                    return v[0].plus(&v[1]);
                }
                self.own_changes(e);
                Val::any()
            }
            TX::Cmp(..) | TX::And(..) | TX::Or(..) | TX::Not(_) | TX::Truthy(_) if matches!(self.g.c.t.k(e.ty), TyK::Bool) => {
                if let TX::Cmp(_, a, b) = &e.k {
                    if !int(self, a.ty) || !int(self, b.ty) {
                        self.vals(&[a, b]);
                        self.own_changes(e);
                        return Val::of(0, 1);
                    }
                }
                if let TX::Truthy(x) = &e.k {
                    if self.of_type(x.ty).is_none() {
                        self.eval(x);
                        self.own_changes(e);
                        return Val::of(0, 1);
                    }
                }
                let (t, f) = self.cond(e);
                self.st = self.join(&t, &f);
                Val::of(f.dead as i128, !t.dead as i128)
            }
            TX::Cond(c, a, b) => {
                let (t, f) = self.cond(c);
                self.st = t;
                let x = self.eval(a);
                // what the checks in one branch say is only true in this branch
                self.settle();
                let t = std::mem::replace(&mut self.st, f);
                let y = self.eval(b);
                self.settle();
                let f = std::mem::take(&mut self.st);
                self.st = self.join(&t, &f);
                match (t.dead, f.dead) {
                    (true, _) => y,
                    (_, true) => x,
                    _ => {
                        let up = self.common((&t, &x), (&f, &y), true);
                        let down = self.common((&t, &x), (&f, &y), false);
                        Val { up, down, ..Val::of(x.lo.min(y.lo), x.hi.max(y.hi)) }
                    }
                }
            }
            TX::Coalesce(a, b) => {
                self.eval(a);
                self.settle();
                let st = self.st.clone();
                self.eval(b);
                self.settle();
                self.st = self.join(&st, &self.st);
                Val::any()
            }
            TX::Neg(x) if int(self, x.ty) => {
                let v = self.eval(x);
                let (lo, hi) = self.of_type(e.ty).unwrap_or((0, 0));
                self.write_sure(e, -v.hi >= lo && -v.lo <= hi, 0);
                Val::of(-v.hi, -v.lo)
            }
            TX::Inv(x) if matches!(self.g.c.t.k(e.ty), TyK::Int(k) if k.signed()) => {
                let v = self.eval(x);
                Val::of(-v.hi - 1, -v.lo - 1)
            }
            TX::Block(b, r) => {
                self.block(b);
                self.eval(r)
            }
            TX::Walrus(l, x) => {
                let v = self.eval(x);
                self.set_local(*l, &v);
                match (self.tracked(*l), self.measured(*l)) {
                    (true, _) => Val::sym(var(*l), self.tight(&self.st, var(*l))),
                    (_, true) => Val::sym(len(*l), self.tight(&self.st, len(*l))),
                    _ => Val::any(),
                }
            }
            TX::TupleGet(x, k) => {
                if let TX::Local(l) = x.k {
                    if let Some((s, _)) = self.parts.get(&(l, *k)) {
                        return Val::sym(*s, self.tight(&self.st, *s));
                    }
                }
                self.eval(x);
                Val::any()
            }
            TX::Index(b, i) => {
                let v = self.vals(&[b, i]);
                if !matches!(self.g.c.t.k(b.ty), TyK::List(_) | TyK::Str) {
                    self.own_changes(e);
                    return Val::any();
                }
                let (n, i) = (&v[0], &v[1]);
                let inside = i.lo >= 0 && self.least_gap(&self.st, i, n).is_some_and(|d| d < 0);
                self.write_sure(e, inside, 0);
                // when the check has passed, the list has such an element
                if let Some((s, k)) = i.exact() {
                    // a negative index counts from the end, so it is not below -len
                    self.least.push((s, -n.hi - k as i128, n.hi - 1 - k as i128));
                    for (t, j) in n.up.iter().take(4) {
                        self.passed.extend(small(*j as i128 - 1 - k as i128).filter(|_| s != *t).map(|d| (s, *t, d)));
                    }
                }
                if let Some((t, j)) = n.exact() {
                    self.least.push((t, 1 - j as i128, i128::MAX / 4));
                }
                if matches!(self.g.c.t.k(b.ty), TyK::Str) {
                    return Val::of(1, 1);
                }
                self.elements(b).map_or_else(Val::any, |x| Val::of(x.0, x.1))
            }
            TX::Slice(b, p) => {
                let mut es: Vec<&TE> = vec![b];
                es.extend(p.iter().flatten().map(|x| &**x));
                let v = self.vals(&es);
                Val { up: v[0].up.clone(), ..Val::of(0, v[0].hi) }
            }
            TX::List(v) => {
                self.vals(&v.iter().collect::<Vec<_>>());
                Val::of(v.len() as i128, v.len() as i128)
            }
            TX::Op(n, v) => self.op_value(e, n, v),
            TX::CallExtern(i, v) if matches!(self.g.c.bits_function(*i), Some("cyb_low" | "cyb_high")) => {
                let low = self.g.c.bits_function(*i) == Some("cyb_low");
                let some = self.eval(&v[0]).lo >= 1;
                Val::of(if low || some { 0 } else { -1 }, if low && !some { 64 } else { 63 })
            }
            TX::Call(i, v) => {
                let args = self.vals(&v.iter().collect::<Vec<_>>());
                let mut r = self.called(*i, &args);
                let before = self.epoch;
                self.own_changes(e);
                if self.epoch != before {
                    (r.up, r.down) = (vec![], vec![]);
                }
                let x = &self.g.c.insts[*i as usize];
                self.st.dead |= x.raises || matches!(self.g.c.t.k(x.ret), TyK::Never);
                r
            }
            _ => {
                let mut kids: Vec<*const TE> = vec![];
                let mut blocks: Vec<*const [TS]> = vec![];
                stmts::walk_expr(e, &mut |x| kids.push(x), &mut |b| blocks.push(b));
                debug_assert!(blocks.is_empty());
                // SAFETY: the pointers refer into `e`
                kids.into_iter().for_each(|k| {
                    self.eval(unsafe { &*k });
                });
                self.own_changes(e);
                if let TX::CallItem(i, ..) = &e.k {
                    let x = &self.g.c.insts[*i as usize];
                    self.st.dead |= x.raises || matches!(self.g.c.t.k(x.ret), TyK::Never);
                }
                Val::any()
            }
        }
    }
    /// What the operation at the top of this expression does to lists
    fn own_changes(&mut self, e: &TE) {
        if let TX::Call(i, _) = &e.k {
            if !self.g.self_by_ptr(*i) {
                let c = self.g.call_changes(self.g.canon_of(*i));
                return self.clobber(&c);
            }
        }
        let c = self.g.node_changes(e);
        self.clobber(&c);
    }

    fn op_value(&mut self, e: &TE, n: &str, v: &[TE]) -> Val {
        let vals = self.vals(&v.iter().collect::<Vec<_>>());
        let int = |me: &Self, t: Ty| matches!(me.g.c.t.k(t), TyK::Int(_) | TyK::Bool);
        let counted = |me: &Self, t: Ty| matches!(me.g.c.t.k(t), TyK::List(_) | TyK::Str);
        match n {
            "len" if counted(self, v[0].ty) => vals[0].clone(),
            "list.count" => {
                self.own_changes(e); // it may ask an __eq__ of the program
                Val::of(0, LONGEST)
            }
            "len" | "str.count" | "str.index" => Val::of(0, LONGEST),
            "str.find" | "str.rfind" => Val::of(-1, LONGEST),
            "list.index" => {
                self.own_changes(e);
                Val { up: vals[0].moved(-1, -1).up, ..Val::of(0, vals[0].hi - 1) }
            }
            "ord" => Val::of(0, 0x10FFFF),
            "int.bit_length" | "int.bit_count" => Val::of(0, 64),
            "local.checked" => vals.into_iter().next().unwrap(),
            "abs" if int(self, v[0].ty) => {
                let (x, (lo, hi)) = (&vals[0], self.of_type(e.ty).unwrap_or((0, 0)));
                let r = if x.lo >= 0 { x.clone() } else { Val::of((-x.hi).max(0), x.hi.max(-x.lo)) };
                self.write_sure(e, r.lo >= lo && r.hi <= hi, 0);
                r
            }
            "min2" | "max2" if v.iter().all(|x| int(self, x.ty)) => {
                let (x, y) = (&vals[0], &vals[1]);
                let max = n == "max2";
                let st = &self.st;
                // smaller than both, or at least as large as both; for the other side what holds for both numbers
                let both = |a: &[(Sym, i64)], b: &[(Sym, i64)], up: bool| {
                    let mut r = a.to_vec();
                    b.iter().for_each(|(s, k)| {
                        note(&mut r, *s, *k, up);
                    });
                    r
                };
                let (up, down) = if max {
                    (self.common((st, x), (st, y), true), both(&x.down, &y.down, false))
                } else {
                    (both(&x.up, &y.up, true), self.common((st, x), (st, y), false))
                };
                let (lo, hi) = if max { (x.lo.max(y.lo), x.hi.max(y.hi)) } else { (x.lo.min(y.lo), x.hi.min(y.hi)) };
                Val { up, down, ..Val::of(lo, hi) }
            }
            "list.append" => {
                self.resized(&v[0], true);
                Val::any()
            }
            "repeat" if counted(self, v[0].ty) && int(self, v[1].ty) => repeated(vals[0].constant(), &vals[1]),
            "list.zeroed" => repeated(Some(1), &vals[0]),
            "list.copy" => vals[0].clone(),
            "unpack.check" => {
                if let (Some((s, 0)), Some(n), TX::Bool(exact)) = (vals[0].exact(), vals[1].constant(), &v[2].k) {
                    self.least.push((s, n, if *exact { n } else { LONGEST }));
                }
                Val::any()
            }
            _ if super::sites::RESIZES.contains(&n) => {
                self.resized(&v[0], false);
                if self.g.compares(n, v) { self.clobber(&Changes::all()); }
                Val::any()
            }
            _ => {
                self.own_changes(e);
                Val::any()
            }
        }
    }

    /// The relations that two values have in common, each in its own state
    fn common(&self, a: (&State, &Val), b: (&State, &Val), up: bool) -> Vec<(Sym, i64)> {
        let side = |x: (&State, &Val)| self.all(x.0, if up { &x.1.up } else { &x.1.down }, up);
        let (x, y) = (side(a), side(b));
        let other = |(st, v): (&State, &Val), known: &[(Sym, i64)], s: Sym| {
            let direct = known.iter().find(|q| q.0 == s).map(|q| q.1);
            let (lo, hi) = self.get(st, s);
            let wide = small(if up { v.hi - lo } else { v.lo - hi });
            match (direct, wide) {
                (Some(p), Some(q)) => Some(if up { p.min(q) } else { p.max(q) }),
                (p, q) => p.or(q),
            }
        };
        let mut out = vec![];
        for (s, _) in x.iter().chain(&y) {
            if out.len() < 8 && !out.iter().any(|q: &(Sym, i64)| q.0 == *s) {
                if let (Some(p), Some(q)) = (other(a, &x, *s), other(b, &y, *s)) {
                    out.push((*s, if up { p.max(q) } else { p.min(q) }));
                }
            }
        }
        out
    }

    /// `(a + b) // 2` and `a + (b - a) // 2` lie between a and b.
    fn middle(&self, op: BinOp, a: &TE, b: &TE, x: &Val) -> Option<Val> {
        if halves(op, b) {
            let (p, q) = &**x.sum.as_ref()?;
            return Some(self.half(p, q));
        }
        if let (BinOp::Add, TX::Local(l), TX::Bin(o, d, k)) = (op, &a.k, &b.k) {
            if let (true, TX::Bin(BinOp::Sub, to, from)) = (halves(*o, k), &d.k) {
                if let (TX::Local(m), TX::Local(h)) = (&from.k, &to.k) {
                    if m == l && self.tracked(*h) && self.tracked(*l) {
                        return Some(self.half(x, &Val::sym(var(*h), (0, 0))));
                    }
                }
            }
        }
        None
    }
    fn half(&self, p: &Val, q: &Val) -> Val {
        let mut r = Val::any();
        for up in [true, false] {
            let side = |v: &Val| self.all(&self.st, if up { &v.up } else { &v.down }, up);
            let other = side(q);
            for (s, k) in side(p) {
                if let Some((_, j)) = other.iter().find(|x| x.0 == s) {
                    let list = if up { &mut r.up } else { &mut r.down };
                    list.push((s, (k + j) >> 1));
                }
            }
        }
        r
    }
    /// Is a < 2 * b?
    /// `x + w - 1` is less than `2 * w` when x < w: a sum of two variables, each of which is not much more than b
    fn two_below(&self, a: &TE, b: &Val) -> bool {
        fn terms(e: &TE, sign: i128, vars: &mut Vec<LocalId>, k: &mut i128) -> bool {
            match &e.k {
                TX::Int(v) => { *k += sign * *v; true }
                TX::Local(l) if sign == 1 => { vars.push(*l); true }
                TX::Bin(BinOp::Add, x, y) => terms(x, sign, vars, k) && terms(y, sign, vars, k),
                TX::Bin(BinOp::Sub, x, y) => terms(x, sign, vars, k) && terms(y, -sign, vars, k),
                _ => false,
            }
        }
        let (mut vars, mut k) = (vec![], 0);
        if !terms(a, 1, &mut vars, &mut k) || vars.len() != 2 || !vars.iter().all(|l| self.tracked(*l)) { return false; }
        let gap = |l: LocalId| self.least_gap(&self.st, &Val::sym(var(l), self.tight(&self.st, var(l))), b).map(|d| d as i128);
        matches!((gap(vars[0]), gap(vars[1])), (Some(x), Some(y)) if x + y + k < 0)
    }
    fn below_twice(&self, a: &Val, b: &Val) -> bool {
        a.hi < 2 * b.lo || self.least_gap(&self.st, a, b).is_some_and(|d| (d as i128) < b.lo)
    }

    /// The result of an operation that has not failed, and whether it cannot fail with an overflow
    fn arith(&self, op: BinOp, ty: Ty, a: &Val, b: &Val, nodes: Option<(&TE, &TE)>) -> (Val, bool) {
        let (min, max) = self.of_type(ty).unwrap_or((0, 0));
        let fits = |v: &Val| v.lo >= min && v.hi <= max;
        let within = |a: &Val| a.lo >= min && a.hi <= max;
        let corners = |f: &dyn Fn(i128, i128) -> i128| {
            let v = [f(a.lo, b.lo), f(a.lo, b.hi), f(a.hi, b.lo), f(a.hi, b.hi)];
            (*v.iter().min().unwrap(), *v.iter().max().unwrap())
        };
        // the operands are converted to the type of the result, which checks them
        let good = within(a) && within(b);
        let any = Val::any();
        match op {
            BinOp::Add | BinOp::WAdd => {
                let mut r = a.plus(b);
                if self.halving {
                    let bare = |v: &Val| Val { sum: None, ..v.clone() };
                    r.sum = Some(std::rc::Rc::new((bare(a), bare(b))));
                }
                let sure = fits(&r) && good;
                (if op == BinOp::Add || sure { r } else { any }, sure)
            }
            BinOp::Sub | BinOp::WSub => {
                let mut r = a.moved(-b.hi, -b.lo);
                // what is known about the distance of the two
                if let Some(d) = self.least_gap(&self.st, a, b) {
                    r.hi = r.hi.min(d as i128);
                }
                if let Some(d) = self.least_gap(&self.st, b, a) {
                    r.lo = r.lo.max(-d as i128);
                }
                let sure = fits(&r) && good;
                (if op == BinOp::Sub || sure { r } else { any }, sure)
            }
            BinOp::Mul | BinOp::WMul => {
                let (lo, hi) = corners(&|x, y| x.saturating_mul(y));
                let mut r = Val::of(lo, hi);
                let same = nodes.is_some_and(|(x, y)| matches!((&x.k, &y.k), (TX::Local(l), TX::Local(m)) if l == m));
                if same {
                    r.lo = r.lo.max(if a.lo >= 0 { a.lo * a.lo } else { 0 });
                    r.down = a.down.clone(); // x * x >= x
                }
                if b.lo >= 1 && a.lo >= 0 {
                    r.down.extend(&a.down);
                }
                if a.lo >= 1 && b.lo >= 0 {
                    r.down.extend(&b.down);
                }
                let sure = fits(&r) && good;
                (if op == BinOp::Mul || sure { r } else { any }, sure)
            }
            BinOp::FloorDiv if b.lo >= 1 => {
                let (lo, hi) = corners(&|x, y| x.div_euclid(y));
                let mut r = Val::of(lo, hi);
                if a.lo >= 0 {
                    r.up = a.up.clone();
                }
                (r, good)
            }
            BinOp::Mod if b.lo >= 1 => {
                let mut r = Val { up: b.moved(-1, -1).up, ..Val::of(0, b.hi - 1) };
                if a.lo >= 0 {
                    r.hi = r.hi.min(a.hi);
                    r.up.extend(&a.up);
                    if a.hi < b.lo {
                        return (a.clone(), good);
                    }
                }
                (r, good)
            }
            BinOp::Mod if b.hi <= -1 => (Val::of(b.lo + 1, 0), good),
            BinOp::Pow if nodes.is_some_and(|n| const_val(n.1) == Some(2)) => {
                let (x, y) = (a.lo.saturating_mul(a.lo), a.hi.saturating_mul(a.hi));
                let r = Val { down: a.down.clone(), ..Val::of(if a.lo <= 0 && a.hi >= 0 { 0 } else { x.min(y) }, x.max(y)) };
                let sure = fits(&r) && good;
                (r, sure)
            }
            BinOp::Pow if a.lo >= 0 => (Val::of(0, max), false),
            BinOp::Shl if b.lo >= 0 && (b.hi < 64 || ty == INT) => {
                // larger shifts of an int fail, except for 0
                let (lo, hi) = corners(&|x, y| x.saturating_mul(1 << y.min(63)));
                let r = Val::of(lo, hi);
                let sure = fits(&r) && within(a) && b.hi < 64;
                // sized integers lose their upper bits
                (if sure { r } else if ty == INT { Val::of(lo, hi) } else { any }, sure)
            }
            BinOp::Shr if b.lo >= 0 => {
                let (lo, hi) = corners(&|x, y| x >> y.min(127));
                let mut r = Val::of(lo, hi);
                if a.lo >= 0 {
                    r.up = a.up.clone();
                }
                (r, within(a))
            }
            BinOp::And => {
                let mut r = any;
                if a.lo >= 0 {
                    (r.lo, r.hi) = (0, a.hi);
                    r.up.extend(&a.up);
                }
                if b.lo >= 0 {
                    (r.lo, r.hi) = (0, if a.lo >= 0 { r.hi.min(b.hi) } else { b.hi });
                    r.up.extend(&b.up);
                }
                if a.lo < 0 && b.lo < 0 {
                    r = box_of(a, b);
                }
                (r, good)
            }
            BinOp::Or | BinOp::Xor => {
                let mut r = box_of(a, b);
                if a.lo >= 0 && b.lo >= 0 && op == BinOp::Or {
                    r.lo = a.lo.max(b.lo);
                }
                (r, good)
            }
            _ => (any, false),
        }
    }
}

impl Val {
    fn plus(&self, b: &Val) -> Val {
        let mut r = self.moved(b.lo, b.hi);
        let other = b.moved(self.lo, self.hi);
        r.up.extend(other.up);
        r.down.extend(other.down);
        r
    }
}

/// Is `a op b` half of a?
fn halves(op: BinOp, b: &TE) -> bool {
    matches!((op, const_val(b)), (BinOp::FloorDiv, Some(2)) | (BinOp::Shr, Some(1)))
}
/// The distance of two numbers: at most `d`, and what the numbers say that the first one is at most and the second one at least
fn gap(d: i128, above: &[(Sym, i64)], below: &[(Sym, i64)]) -> Option<i64> {
    small(above.iter().filter_map(|(s, k)| below.iter().find(|x| x.0 == *s).map(|x| *k as i128 - x.1 as i128)).fold(d, i128::min))
}
/// Length of `[x] * n`, for a list with `len` elements
fn repeated(len: Option<i128>, n: &Val) -> Val {
    let Some(k) = len else { return Val::of(0, LONGEST) };
    let mut r = Val::of(k * n.lo.max(0), (k * n.hi.max(0)).min(LONGEST));
    if k >= 1 {
        r.down = n.down.clone();
    }
    if k == 1 && n.lo >= 0 {
        r.up = n.up.clone();
    }
    r
}
/// For every statement the variables that are only mentioned in it: what is known about them is of no use after it. Not the parameters, which
/// results are compared with.
fn last_uses(b: &Body) -> ByPlace<TS, Vec<LocalId>> {
    struct Uses {
        /// First and last mention of each variable
        at: Vec<(u32, u32)>,
        n: u32,
    }
    fn block(b: &[TS], u: &mut Uses, spans: &mut Vec<(*const TS, u32, u32)>) {
        for s in b {
            let from = u.n;
            let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
            stmts::walk(s, &mut |e| es.push(e), &mut |b| bs.push(b));
            match &s.k {
                SX::For(srcs, ..) => srcs.iter().flat_map(|s| &s.vars).for_each(|l| u.mention(*l)),
                SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|l| u.mention(l)),
                SX::ParFor { var, captures, reductions, .. } => captures.iter().copied().chain(reductions.iter().map(|r| r.0)).chain([*var]).for_each(|l| u.mention(l)),
                _ => {}
            }
            // SAFETY: the pointers refer into `s`
            es.into_iter().for_each(|e| expr(unsafe { &*e }, u, spans));
            bs.into_iter().for_each(|b| block(unsafe { &*b }, u, spans));
            spans.push((s, from, u.n));
        }
    }
    fn expr(e: &TE, u: &mut Uses, spans: &mut Vec<(*const TS, u32, u32)>) {
        match &e.k {
            TX::Local(l) => u.mention(*l),
            TX::Walrus(l, _) => u.mention(*l),
            TX::Block(b, r) => {
                block(b, u, spans);
                return expr(r, u, spans);
            }
            _ => {}
        }
        stmts::walk_expr(e, &mut |x| expr(x, u, spans), &mut |_| {});
    }
    impl Uses {
        fn mention(&mut self, l: LocalId) {
            self.n += 1;
            if let Some(x) = self.at.get_mut(l as usize) {
                *x = (x.0.min(self.n), self.n);
            }
        }
    }
    let (mut u, mut spans) = (Uses { at: vec![(u32::MAX, 0); b.locals.len()], n: 0 }, vec![]);
    block(&b.stmts, &mut u, &mut spans);
    // inner statements come first
    let mut open: Vec<LocalId> = (0..b.locals.len() as LocalId).filter(|l| u.at[*l as usize].1 > 0 && !b.params.contains(l)).collect();
    open.sort_by_key(|l| u.at[*l as usize].1);
    let mut out: ByPlace<TS, Vec<LocalId>> = ByPlace::default();
    for (s, from, to) in spans {
        // those whose last mention lies in the statement, which ends here
        while let Some(k) = open.iter().take_while(|l| u.at[**l as usize].1 <= to).position(|l| u.at[*l as usize].0 > from) {
            out.entry(s).or_default().push(open.remove(k));
        }
    }
    out
}

/// The smallest range -2**k .. 2**k - 1, or 0 .. 2**k - 1, that has room for both
fn box_of(a: &Val, b: &Val) -> Val {
    let (lo, hi) = (a.lo.min(b.lo), a.hi.max(b.hi));
    let mut k = 0;
    while k < 100 && (hi >= 1 << k || lo < -(1 << k)) {
        k += 1;
    }
    Val::of(if lo < 0 { -(1 << k) } else { 0 }, (1 << k) - 1)
}

/// Calls `f` with every variable of the function that these statements may assign to, at any depth.
pub fn assigned(b: &[TS], f: &mut dyn FnMut(LocalId)) {
    let f = std::cell::RefCell::new(f);
    deep(
        b,
        &mut |e| match &e.k {
            TX::Walrus(l, _) => (f.borrow_mut())(*l),
            TX::Op("name.del", v) => if let TX::Local(l) = v[0].k { (f.borrow_mut())(l) },
            _ => {}
        },
        &mut |s| match &s.k {
            SX::Set(p, _) | SX::Aug(p, ..) => {
                let mut p = p;
                while let TX::Field(b, ..) | TX::Unwrap(b, _) | TX::TupleGet(b, _) = &p.k {
                    p = b;
                }
                if let TX::Local(l) = p.k {
                    (f.borrow_mut())(l);
                }
            }
            SX::For(srcs, ..) => srcs.iter().flat_map(|s| &s.vars).filter(|v| **v != u32::MAX).for_each(|v| (f.borrow_mut())(*v)),
            SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|v| (f.borrow_mut())(v)),
            SX::ParFor { var, reductions, .. } => reductions.iter().map(|r| r.0).chain([*var]).for_each(|v| (f.borrow_mut())(v)),
            _ => {}
        },
    );
}
