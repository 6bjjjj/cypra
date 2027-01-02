//! May the rounds of a loop run at the same time, or in another order? Every pass of the code generator that wants to know asks here
//! (`independent`; the matrix kernels, whose places are whole ranges of memory: `ranges_apart`). Loops on all cores have an analysis of their own, effects/cores.rs, which works on the whole
//! program before there is code; both have to be right for the same look-alikes.
//!
//! Two rounds j and j' may trade places when neither of them can notice: when no place is stored to by one of them and read or stored to by the other one. Two different things have to
//! be shown for that, and neither is enough without the other:
//!
//! * **what goes from round to round in variables.** Every variable that a round reads has been set in the same round, or only collects something whose order does not matter (`own_locals`,
//!   `gathers`, `counts`, `growing`). Nothing is called that changes something.
//! * **what goes from round to round in lists.** `list_uses` writes down every use of a list in a round: which list, at which place, inside of which loops, reading or storing, and in which
//!   statement. A list that is read as a whole, by sum() or `==`, is a use of all its places, and a function that may read a list ends the proof. Then every store is held against every
//!   other use, and one of two answers is enough:
//!     * **another list.** Lists of different types, or made at different places of the program (sites.rs), are never the same. Otherwise the running program asks in front of the loop,
//!       and what counts is every list that *some* round reads: of `a[i]` in a loop over i these are all rows of a, not the one that i means at the moment.
//!     * **places that two rounds never have in common**, whatever list it is (`far`): from the distance between the two places, as a sum of products.
//!
//! What is not proved is not independent: the loop stays as it is. No pass gets one half of the answer. Loops whose rounds the program itself promises to be independent (@gpu functions) ask
//! `promised`. tests/lang/py_apart_*.cyp have loops that look independent and are not; tests/tools/random_proofs.py compares the answers with what CPython sees when it writes down every
//! access.
use super::stmts::{deep, each_expr, walk};
use super::*;
use crate::ast::BinOp;

thread_local! { pub(super) static LAST: std::cell::RefCell<String> = const { std::cell::RefCell::new(String::new()) }; }
/// Why a loop stays as it is, for CYPRA_LANES=why; CYPRA_LANES=log names each loop with the result (tests/tools/random_proofs.py)
pub(super) fn no<T>(why: &str) -> Option<T> {
    LAST.with(|l| *l.borrow_mut() = why.lines().next().unwrap_or("").to_string());
    if std::env::var("CYPRA_LANES").is_ok_and(|x| x == "why") { eprintln!("lanes: {why}"); }
    None
}

/// The rounds of a loop as C text: how many there are, and the least and the largest value of its variable; `down`: they go from the largest to the least
pub(super) struct Rounds<'a> { pub count: &'a str, pub least: &'a str, pub most: &'a str, pub down: bool }
/// The rounds are independent when `tests`, a condition in C, holds in front of the loop.
pub(super) struct Proof { pub apart: Apart, pub tests: String }

/// What `independent` found out about the rounds of a loop
#[derive(Default, Debug)]
pub struct Apart {
    /// Variables that a round sets
    pub sets: HashSet<LocalId>,
    /// Variables with the lists or arrays that it stores into, each round into places of its own
    pub stores: HashSet<LocalId>,
    /// Variables that the rounds only collect in, see `gathers`: they are not in `sets`
    pub gathers: HashSet<LocalId>,
    /// Those of `stores` that are lists of lists, in one row of which each round stores
    pub rows: HashSet<LocalId>,
    /// Lists that each round appends to at its end, and that nothing else in the loop uses
    pub appends: Vec<LocalId>,
    /// Those of `rows` of which each round has a row of its own, `c[j][i]`: all rows have to be different lists
    pub own_row: HashSet<LocalId>,
    /// It stores into a list that is in no variable of the function
    pub elsewhere: bool,
    /// A round stores where another one, not far from it, has read before: the C compiler must not hear that they have nothing to do with one another.
    pub near: bool,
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

/// `m[r][i]` of a list of lists in a variable: the variable, the row and the place in the row
pub(super) fn in_row(p: &TE) -> Option<(LocalId, &TE, &TE)> {
    let TX::Index(row, i) = &p.k else { return None };
    let TX::Index(m, r) = &row.k else { return None };
    if let TX::Local(l) = m.k { Some((l, r, i)) } else { None }
}

pub(super) fn any_of(e: &TE, set: &HashSet<LocalId>) -> bool {
    let mut hit = false;
    each_expr(e, &mut |x| if let TX::Local(l) = x.k { hit |= set.contains(&l) });
    hit
}

/// `f` for the expressions of a statement, without the statements in it. A place that is only set counts without its variable.
pub(super) fn reads(s: &TS, f: &mut dyn FnMut(&TE)) {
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
        if let Some((_, st @ [_, ..], r)) = append_of(s) {
            open_reads(&refs(st), of, sure, run, open);
            each_expr(r, &mut |x| if let TX::Local(l) = x.k { if of.contains(&l) && !sure.contains(&l) { open.insert(l); } });
            continue;
        }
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

pub(super) fn refs(b: &[TS]) -> Vec<&TS> { b.iter().collect() }

/// `xs.append(x)` with a variable xs: the variable, what is to be done before x is known, and x
pub(super) fn append_of(s: &TS) -> Option<(LocalId, &[TS], &TE)> {
    let SX::Expr(TE { k: TX::Op("list.append", v), .. }) = &s.k else { return None };
    let ([list, x], TX::Local(l)) = (&v[..], &v.first()?.k) else { return None };
    let _ = list;
    Some(match &x.k { TX::Block(b, r) => (*l, b, r), _ => (*l, &[], x) })
}

/// Does the statement end the round of the loop that it stands in?
pub(super) fn leaves(s: &TS) -> bool { let mut hit = false; deep(std::slice::from_ref(s), &mut |_| {}, &mut |s| hit |= matches!(s.k, SX::Continue)); hit }

/// `f` for every expression of the statements at any depth, but not for the parts of an expression
pub(super) fn deep_places(b: &[TS], f: &mut dyn FnMut(&TE)) {
    for s in b {
        let mut inner: Vec<*const [TS]> = vec![];
        walk(s, f, &mut |b| inner.push(b));
        // SAFETY: parts of `b`
        for x in inner { deep_places(unsafe { &*x }, f); }
    }
}

/// One use of a list in a round of the loop
#[derive(Clone)]
struct Use<'a> {
    /// The list and the place in it; None: all of its elements, or its length
    list: &'a TE,
    at: Option<&'a TE>,
    /// The inner loops around it
    around: Vec<Around<'a>>,
    /// The statement of the round that it belongs to; `simple`: an assignment, which has read everything before it stores
    turn: usize,
    simple: bool,
    store: bool,
    /// In an inner loop
    again: bool,
}
/// What an inner loop does with one of its variables: it counts, or it stands for one row of a matrix after the other
#[derive(Clone)]
enum Around<'a> { Count(LocalId, &'a TE, Last<'a>), Row(LocalId, &'a TE) }
#[derive(Clone)]
enum Last<'a> { Below(&'a TE), Above(&'a TE), Of(&'a TE) }
/// Everything that a round uses
#[derive(Default)]
struct Uses<'a> {
    all: Vec<Use<'a>>,
    /// Lists whose length is asked for: that matters when they grow
    sizes: Vec<&'a TE>,
    around: Vec<Around<'a>>,
    /// Counters that something else than their loop sets, too
    changed: HashSet<LocalId>,
    turn: usize,
    simple: bool,
    loops: usize,
    /// Something that this file cannot see through
    why: Option<&'static str>,
}
impl<'a> Uses<'a> {
    fn add(&mut self, list: &'a TE, at: Option<&'a TE>, store: bool) { self.all.push(Use { list, at, around: self.around.clone(), turn: self.turn, simple: self.simple, store, again: self.loops > 0 }); }
}
/// Which list is it, when nothing in front of the loop is known but its variables?
enum Which { One(TE), RowOf(TE), Unknown }
/// Do two rounds never meet at these places?
enum Far { Yes, No, Ask(String) }
/// A whole number as a sum of products: the factors by their names, and how often each product counts
type Sum = std::collections::BTreeMap<Vec<String>, i64>;
fn gcd(a: i64, b: i64) -> i64 { if b == 0 { a.abs() } else { gcd(b, a % b) } }
/// What the questions about one loop have in common
struct Ask<'r> { v: LocalId, sets: HashSet<LocalId>, names: HashMap<LocalId, TE>, rounds: &'r Rounds<'r>, first_store: usize, near: bool, atoms: HashMap<String, TE> }

/// What a function names: other functions, global variables, and whether it may call something that has no name
#[derive(Default)]
pub struct Behind { calls: Vec<InstId>, globals: Vec<u32>, unknown: bool }

impl Gen<'_> {
    /// Are the rounds of the loop over `v` with the statements `b` independent of one another? Variables that only count may do so, which the caller has to see to (`counts`).
    ///
    /// What the answer means: up to `side_` rounds that follow one another may be done together, statement by statement, when each statement does its reading for all of them before it
    /// stores, or in their order; and `tests` holds. (The caller puts his number in the place of `side_`.)
    pub(super) fn independent(&mut self, v: LocalId, b: &[TS], rounds: &Rounds) -> Option<Proof> {
        let mut apart = Apart { sets: self.own_locals(v, b, true)?, gathers: self.gathers(b), ..Default::default() };
        // the variable of the loop moves like everything that a round sets: a list that depends on it is another one in each round
        let own = apart.sets.clone();
        apart.sets.insert(v);
        self.growing(b, &mut apart)?;
        let uses = self.list_uses(b)?;
        let mut ask = Ask { v, sets: apart.sets.clone(), names: self.other_names(b), rounds, first_store: uses.all.iter().filter(|u| u.store && !u.again).map(|u| u.turn).min().unwrap_or(usize::MAX), near: false, atoms: HashMap::new() };
        let named = self.aliases(v, b, &own);
        let (mut front, mut tests): (Vec<String>, Vec<String>) = (vec![], vec![]);
        let mut done = vec![];
        for (n, s) in uses.all.iter().enumerate().filter(|u| u.1.store) {
            // the variable of the list, and whether it is a list of lists
            let (l, row) = match &s.list.k {
                TX::Local(l) => (Some(*l), None),
                TX::Field(..) | TX::Global { .. } => (None, None),
                TX::Index(m, r) => match m.k { TX::Local(l) if self.f.locals[l as usize].store == Store::Plain && !self.f.locals[l as usize].flag => (Some(l), Some(&**r)), _ => return no("a store into a list that is hard to name") },
                _ => return no("a store into something else than an element of a list in a variable"),
            };
            let at = s.at?;
            let step = if numbers(at).len() == 1 { self.moves_by(at, v, &own) } else { None };
            let Some(place) = self.nest_key(at) else { return no("a store into a place that is hard to describe") };
            let name = l.map_or("a list in a field or a global variable".into(), |l| self.f.locals[l as usize].name.clone());
            apart.stores.extend(l);
            apart.elsewhere |= l.is_none();
            if row.is_some() { apart.rows.extend(l); }
            let list = self.ask_which(s, &ask);
            // each round has a row of its own, `c[j][i]`
            let own_row = row.is_some_and(|r| matches!(list, Which::RowOf(_)) && step == Some(0) && self.moves_by(r, v, &own).is_some_and(|k| k != 0));
            if row.is_some() && l.is_some_and(|l| own.contains(&l)) { return no("a matrix that gets its name in the round"); }
            if !own_row && step.is_none_or(|k| k == 0) || l.is_some_and(|l| own.contains(&l) && !named.contains_key(&l)) { return no(&format!("a store into {name} whose place is not another one in each round")); }
            let Some(key) = self.list_key(s.list, &ask) else { return no("a store into a list that is hard to name") };
            let what = (key.clone(), place.clone(), s.turn, s.simple, s.again);
            if done.contains(&what) { continue; }
            done.push(what);
            let t = self.c.t.sh(s.list.ty);
            let others: Vec<&Use> = uses.all.iter().enumerate().filter(|(m, u)| *m != n && self.c.t.sh(u.list.ty) == t).map(|u| u.1).collect();
            if own_row {
                apart.own_row.extend(l);
                tests.push(self.own_rows(l?, row?, &key, &place, s, &others, &ask)?);
                continue;
            }
            let Which::One(list) = list else { return no(&format!("a store into {name} whose place is not another one in each round")) };
            let text = match &list.k {
                TX::Index(m, r) => {
                    let (Some(m), Some(r)) = (self.front_text(m), self.front_text(r)) else { return no("a store into a row that is hard to find") };
                    // the loop may not come to this row, and then it need not be there
                    front.push(format!("(u64)({r}) < (u64)CY_LEN({m})"));
                    format!("{m}->data[{r}]")
                }
                _ => self.front_text(&list)?,
            };
            for u in others {
                // the same place of the same list belongs to the round itself
                let (same, at) = (self.list_key(u.list, &ask), u.at.and_then(|x| self.nest_key(x)));
                if same.as_ref() == Some(&key) && at.as_ref() == Some(&place) {
                    // What an inner loop stores is kept in a variable until the end, and only the places with the same text are this variable: with `row = c[i]`, `c[i][j]` would find the
                    // old element behind `row[j] += x`.
                    if (s.again || u.store && u.again) && self.nest_key(s.list) != self.nest_key(u.list) { return no("an element that an inner loop stores into has two names"); }
                    continue;
                }
                let which = if same.as_ref() == Some(&key) { None } else if self.never_same(s.list, u.list) { continue } else { Some(self.ask_which(u, &ask)) };
                let far = self.far(s, u, &mut ask);
                if let Far::Yes = far { continue; }
                let differ = match which { None => None, Some(w) => self.differs(&text, &w, b, &ask) };
                tests.push(match (differ, far) {
                    (Some(d), Far::Ask(f)) => format!("({d} || {f})"),
                    (Some(d), _) => d,
                    (None, Far::Ask(f)) => f,
                    (None, _) if same.as_ref() == Some(&key) => return no(&format!("{name} is used at another place than the one that the round stores into")),
                    (None, _) => return no("two lists may be the same one, and that cannot be asked in front of the loop"),
                });
            }
        }
        // a list that grows is used by nothing else, whatever its name is
        for (n, l) in apart.appends.iter().enumerate() {
            let list = TE { k: TX::Local(*l), ty: self.f.locals[*l as usize].ty, sp: b.first()?.sp };
            let (t, text) = (self.c.t.sh(list.ty), self.front_text(&list)?);
            for m in &apart.appends[..n] { if self.c.t.sh(self.f.locals[*m as usize].ty) == t { let m = self.var(*m); tests.push(format!("(void*){text} != (void*){m}")); } }
            for u in &uses.all {
                if self.c.t.sh(u.list.ty) != t || self.never_same(&list, u.list) { continue; }
                let w = self.ask_which(u, &ask);
                let Some(d) = self.differs(&text, &w, b, &ask) else { return no("two lists may be the same one, and that cannot be asked in front of the loop") };
                tests.push(d);
            }
            for x in &uses.sizes {
                if self.c.t.sh(x.ty) != t || self.never_same(&list, x) { continue; }
                let w = self.which(x, &[], &ask);
                let Some(d) = self.differs(&text, &w, b, &ask) else { return no("the length of a list that may be the one that grows") };
                tests.push(d);
            }
        }
        apart.near = ask.near;
        let mut all: Vec<String> = vec![];
        for x in front.into_iter().chain(tests) { if !all.contains(&x) { all.push(x); } }
        if all.len() > 24 { return no("too many lists to compare in front of the loop"); }
        Some(Proof { apart, tests: if all.is_empty() { "true".into() } else { all.join(" && ") } })
    }

    /// Lists that each round appends to in its last statements, and that nothing else uses under this name
    fn growing(&mut self, b: &[TS], r: &mut Apart) -> Option<()> {
        let mut all = 0;
        deep(b, &mut |_| {}, &mut |s| all += append_of(s).is_some() as usize);
        if all == 0 { return Some(()); }
        let mut last = vec![];
        abreast::flat(b, &mut last);
        for s in last {
            let Some((l, ..)) = append_of(s) else { continue };
            let (x, mut uses) = (&self.f.locals[l as usize], 0);
            deep(b, &mut |e| uses += matches!(e.k, TX::Local(m) if m == l) as usize, &mut |_| {});
            if uses != 1 || x.store != Store::Plain || x.flag || self.f.esc.contains(&l) || self.by_ref.contains(&(self.f.inst, l)) || r.sets.contains(&l) { return no("a list that grows and is used otherwise, too"); }
            r.appends.push(l);
        }
        if r.appends.len() != all { return no("append under a condition or in an inner loop"); }
        Some(())
    }

    // ---------------------------------------------------------------- what a round uses

    /// Every use of a list in a round, also of a whole list by a function or an operation. None: something that may read a list and cannot be looked into
    fn list_uses<'a>(&mut self, b: &'a [TS]) -> Option<Uses<'a>> {
        let mut u = Uses::default();
        // counters are set by their loops only
        let (mut times, mut loops): (HashMap<LocalId, usize>, HashMap<LocalId, usize>) = Default::default();
        ranges::assigned(b, &mut |l| *times.entry(l).or_default() += 1);
        deep(b, &mut |_| {}, &mut |s| if let SX::For(srcs, ..) = &s.k { srcs.iter().flat_map(|s| &s.vars).for_each(|l| *loops.entry(*l).or_default() += 1) });
        u.changed = times.iter().filter(|(l, n)| loops.get(l) != Some(n)).map(|x| *x.0).collect();
        self.use_block(b, true, &mut u);
        if let Some(w) = u.why { return no(w); }
        Some(u)
    }
    fn use_block<'a>(&mut self, b: &'a [TS], top: bool, u: &mut Uses<'a>) {
        for s in b {
            if top && !matches!(s.k, SX::Block(_)) { u.turn += 1; u.simple = matches!(s.k, SX::Set(..) | SX::Aug(..)); }
            if let Some((_, st, x)) = append_of(s) { self.use_block(st, false, u); self.use_value(x, u); continue; }
            match &s.k {
                SX::Block(x) => self.use_block(x, top, u),
                SX::Set(p, e) => {
                    // another name for a list or an object: nothing of it is read
                    if self.holds_no_list(e.ty) { self.use_value(e, u) } else if matches!(p.k, TX::Local(_)) { self.use_base(e, u) } else { u.why = Some("a list or an object is stored") }
                    self.use_store(p, u);
                }
                SX::Aug(p, _, e) => { if !self.holds_no_list(p.ty) { u.why = Some("a list or an object is changed"); } self.use_value(e, u); self.use_store(p, u) }
                SX::If(c, a, e) => { self.use_value(c, u); self.use_block(a, false, u); self.use_block(e, false, u) }
                SX::While(c, a, e) => { u.loops += 1; self.use_value(c, u); self.use_block(a, false, u); u.loops -= 1; self.use_block(e, false, u) }
                SX::For(srcs, a, e) => {
                    let depth = u.around.len();
                    let mut more = vec![];
                    for s in srcs {
                        let var = s.vars.first().copied().filter(|l| *l != u32::MAX && !u.changed.contains(l));
                        match s.kind {
                            Src::Range | Src::RevRange => {
                                s.e.iter().for_each(|x| self.use_value(x, u));
                                match (var, s.e.get(2).map(|x| &x.k)) { (Some(l), Some(TX::Int(k))) if *k != 0 => more.push(Around::Count(l, &s.e[0], if *k > 0 { Last::Below(&s.e[1]) } else { Last::Above(&s.e[1]) })), _ => {} }
                            }
                            Src::Count => {
                                s.e.iter().for_each(|x| self.use_value(x, u));
                                if let (Some(l), Some(x)) = (var, srcs.iter().find(|s| s.kind == Src::List)) { more.push(Around::Count(l, &s.e[0], Last::Of(&x.e[0]))); }
                            }
                            Src::List | Src::RevList => {
                                u.loops += 1;
                                u.add(&s.e[0], None, false);
                                u.loops -= 1;
                                self.use_base(&s.e[0], u);
                                if let Some(l) = var { more.push(Around::Row(l, &s.e[0])); }
                            }
                            _ => u.why = Some("an inner loop over something else than numbers and lists"),
                        }
                    }
                    u.around.extend(more);
                    u.loops += 1;
                    self.use_block(a, false, u);
                    u.loops -= 1;
                    u.around.truncate(depth);
                    self.use_block(e, false, u);
                }
                SX::Break | SX::Continue => {}
                SX::Expr(e) => self.use_value(e, u),
                _ => u.why = Some("a round does something else than calculate, set its own variables and store into lists"),
            }
        }
    }
    fn use_store<'a>(&mut self, p: &'a TE, u: &mut Uses<'a>) {
        let mut p = p;
        while let TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) = &p.k { p = b; }
        match &p.k {
            TX::Local(_) => {}
            TX::Index(l, i) if matches!(self.c.t.k(l.ty), TyK::List(_)) => { u.add(l, Some(i), true); self.use_base(l, u); self.use_value(i, u) }
            _ => u.why = Some("a store into something else than an element of a list in a variable"),
        }
    }
    /// Numbers, texts, and values that are made of them: no list can hide in them
    fn holds_no_list(&mut self, t: Ty) -> bool {
        match self.k(t) {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str | TyK::Unit => true,
            TyK::Tuple(v) => v.iter().all(|x| self.holds_no_list(*x)),
            TyK::Opt(t) => self.holds_no_list(t),
            TyK::Adt(..) if self.is_struct(t) => {
                let Ok(ci) = self.c.class_inst(t) else { return false };
                let f: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                f.iter().all(|x| self.holds_no_list(*x))
            }
            _ => false,
        }
    }
    /// An expression whose value the round works with
    fn use_value<'a>(&mut self, e: &'a TE, u: &mut Uses<'a>) {
        if u.why.is_some() { return; }
        // a value that is more than a number: all of it may be read
        let whole = |g: &mut Self, u: &mut Uses<'a>| if !g.holds_no_list(e.ty) {
            match g.k(e.ty) { TyK::List(t) if g.holds_no_list(t) => u.add(e, None, false), _ => u.why = Some("an object or a list of lists is used as a whole") }
        };
        match &e.k {
            TX::Index(..) | TX::Field(..) | TX::TupleGet(..) | TX::Unwrap(..) | TX::Local(_) | TX::Global { .. } => { if !self.holds_no_list(e.ty) { whole(self, u); } self.use_element(e, u) }
            TX::Op("len", x) if matches!(self.c.t.k(x[0].ty), TyK::List(_)) => { u.sizes.push(&x[0]); self.use_base(&x[0], u) }
            TX::IsNone(x) => self.use_base(x, u),
            TX::Block(b, r) => { self.use_block(b, false, u); self.use_value(r, u) }
            // a function that only calculates with numbers; any other one may read a list that it gets, or a global one
            TX::Call(i, v) => { let i = self.canon_of(*i) as usize; if self.soft.get(i) == Some(&true) { v.iter().for_each(|x| self.use_value(x, u)) } else { u.why = Some("a function that may read a list") } }
            TX::New(Some(i), v, d) => { let i = self.canon_of(*i) as usize; if self.fills.get(i) == Some(&true) { v.iter().chain(d.iter().map(|x| &x.1)).for_each(|x| self.use_value(x, u)) } else { u.why = Some("a function that may read a list") } }
            _ => {
                let mut parts: Vec<*const TE> = vec![];
                stmts::walk_expr(e, &mut |x| parts.push(x), &mut |_| {});
                // SAFETY: parts of `e`
                for x in parts { self.use_value(unsafe { &*x }, u); }
            }
        }
    }
    /// The way to an element or a field, which is read
    fn use_element<'a>(&mut self, e: &'a TE, u: &mut Uses<'a>) {
        match &e.k {
            TX::Index(l, i) => {
                if matches!(self.c.t.k(l.ty), TyK::List(_)) { u.add(l, Some(i), false); }
                self.use_base(l, u);
                for x in numbers(i) { self.use_value(x, u); }
            }
            _ => self.use_base(e, u),
        }
    }
    /// A list or an object that is only the way to something else: nothing is read but the way itself
    fn use_base<'a>(&mut self, e: &'a TE, u: &mut Uses<'a>) {
        match &e.k {
            TX::Local(_) | TX::Global { .. } => {}
            TX::Index(..) => self.use_element(e, u),
            TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::Some(b) => self.use_base(b, u),
            // the elements of a gpu array as a list
            TX::Call(i, v) if self.list_views.get(self.canon_of(*i) as usize) == Some(&true) => v.iter().for_each(|x| self.use_base(x, u)),
            _ => self.use_value(e, u),
        }
    }

    // ---------------------------------------------------------------- which list is it?

    /// Variables that are set once in the round, to a list: other names for it
    fn other_names(&self, b: &[TS]) -> HashMap<LocalId, TE> {
        let (mut times, mut out): (HashMap<LocalId, usize>, HashMap<LocalId, TE>) = Default::default();
        ranges::assigned(b, &mut |l| *times.entry(l).or_default() += 1);
        deep(b, &mut |_| {}, &mut |s| if let SX::Set(TE { k: TX::Local(l), .. }, e) = &s.k { if times.get(l) == Some(&1) && matches!(self.c.t.k(e.ty), TyK::List(_)) { out.insert(*l, e.clone()); } });
        out
    }
    /// The text of a list with the names of rows replaced by what they stand for: the same text, the same list in the same round
    fn list_key(&self, e: &TE, a: &Ask) -> Option<String> {
        match &e.k {
            TX::Local(l) if a.names.contains_key(l) => self.list_key(&a.names[l], a),
            // a variable that the round sets more than once
            TX::Local(l) if a.sets.contains(l) => None,
            _ => self.nest_key(e),
        }
    }
    fn ask_which(&self, u: &Use, a: &Ask) -> Which { self.which(u.list, &u.around, a) }
    fn which(&self, e: &TE, around: &[Around], a: &Ask) -> Which {
        match &e.k {
            TX::Local(l) => {
                if let Some(m) = around.iter().rev().find_map(|x| if let Around::Row(r, m) = x { (r == l).then_some(*m) } else { None }) { return if let Which::One(m) = self.which(m, around, a) { Which::RowOf(m) } else { Which::Unknown }; }
                if !a.sets.contains(l) { return if self.nest_key(e).is_some() { Which::One(e.clone()) } else { Which::Unknown }; }
                a.names.get(l).map_or(Which::Unknown, |x| self.which(x, around, a))
            }
            TX::Index(m, i) if matches!(self.c.t.k(m.ty), TyK::List(_)) => match self.which(m, around, a) {
                Which::One(m) if !any_of(i, &a.sets) && self.nest_key(i).is_some() => Which::One(TE { k: TX::Index(Box::new(m), i.clone()), ty: e.ty, sp: e.sp }),
                Which::One(m) => Which::RowOf(m),
                _ => Which::Unknown,
            },
            _ if !any_of(e, &a.sets) && self.nest_key(e).is_some() => Which::One(e.clone()),
            _ => Which::Unknown,
        }
    }
    /// C text that finds a number or a list in front of the loop, where the loop itself may not come to it: nothing that may raise, and no element, which may not be there
    fn front_text(&mut self, e: &TE) -> Option<String> {
        let mut ok = true;
        each_expr(e, &mut |x| ok &= matches!(x.k, TX::Local(_) | TX::Global { .. } | TX::Field(..) | TX::Int(_) | TX::Num(_) | TX::Bin(..) | TX::Op("len", _)));
        if !ok || self.nest_key(e).is_none() { return None; }
        let t = self.ex(e);
        self.lane_text(&t).then_some(t)
    }
    /// A C condition: the list `text` is not this one. None: that cannot be asked
    fn differs(&mut self, text: &str, w: &Which, b: &[TS], a: &Ask) -> Option<String> {
        Some(match w {
            Which::One(TE { k: TX::Index(m, i), .. }) => {
                // the loop may not come to this row, and then it need not be there
                let (m, i) = (self.front_text(m)?, self.front_text(i)?);
                format!("((i64)({i}) >= 0 && ((i64)({i}) >= CY_LEN({m}) || (void*){m}->data[{i}] != (void*){text}))")
            }
            Which::One(x) => { let x = self.front_text(x)?; format!("(void*){text} != (void*){x}") }
            // none of the rows is this list, when it does not take too long to look at them
            Which::RowOf(m) => { let (m, inner) = (self.front_text(m)?, self.inner_rounds(b, &a.sets)); format!("bg_no_row((void* const*){m}->data, CY_LEN({m}), {text}, {}, {inner})", a.rounds.count) }
            Which::Unknown => return None,
        })
    }
    /// Each round stores into a row of its own, `c[r][i]`: the rows are different lists, and none of them is read under another name
    fn own_rows(&mut self, l: LocalId, r: &TE, key: &str, place: &str, s: &Use, others: &[&Use], a: &Ask) -> Option<String> {
        let (mut lists, mut sizes) = (vec![], vec![]);
        for u in others {
            if self.list_key(u.list, a).as_deref() == Some(key) {
                // any place of its own row; a sum that an inner loop keeps in a variable until the end is not there yet
                if s.again && u.at.and_then(|x| self.nest_key(x)).as_deref() != Some(place) { return no("an inner loop stores into a row and reads another place of it"); }
                continue;
            }
            if self.never_same(s.list, u.list) { continue; }
            let of = match self.ask_which(u, a) { Which::RowOf(m) => m, Which::One(TE { k: TX::Index(m, _), .. }) => *m, Which::One(x) => {
                let x = self.front_text(&x)?;
                lists.push(format!("(void*[]){{ (void*){x} }}"));
                sizes.push("1".into());
                continue;
            } Which::Unknown => return no("two lists may be the same one, and that cannot be asked in front of the loop") };
            if matches!(of.k, TX::Local(m) if m == l) { return no("a round reads another row than the one that it stores into"); }
            let m = self.front_text(&of)?;
            lists.push(format!("(void* const*){m}->data"));
            sizes.push(format!("CY_LEN({m})"));
        }
        let (c, from, to) = (self.var(l), self.at_end(r, a.v, a.rounds.least)?, self.at_end(r, a.v, a.rounds.most)?);
        Some(format!("{} >= {} && bg_rows_apart((void* const*){c}->data, CY_LEN({c}), {from}, {to}, {}, (void* const*[]){{ {} }}, (i64[]){{ {} }})", a.rounds.count, apart::LEAST, lists.len(), if lists.is_empty() { "0".into() } else { lists.join(", ") }, if sizes.is_empty() { "0".into() } else { sizes.join(", ") }))
    }
    /// The value of an index when the counter has this value
    fn at_end(&mut self, i: &TE, v: LocalId, end: &str) -> Option<String> {
        let (x, name) = (self.front_text(i)?, self.var(v));
        Some(format!("({{ const i64 {name} = {end}; (void){name}; (i64)({x}); }})"))
    }

    // ---------------------------------------------------------------- how far are two places from one another?

    /// `e` as a sum of products of things that stay the same in the loop, and of the counters in `free`
    fn sum(&self, e: &TE, sets: &HashSet<LocalId>, free: &HashSet<LocalId>, atoms: &mut HashMap<String, TE>) -> Option<Sum> {
        if let Some(k) = exprs::const_val(e) { let k = i64::try_from(k).ok()?; return Some(if k == 0 { Sum::new() } else { Sum::from([(vec![], k)]) }); }
        let key = self.nest_key(e)?;
        let plus = |a: Sum, b: &Sum, sign: i64| -> Option<Sum> {
            let mut a = a;
            for (m, k) in b { let x = a.entry(m.clone()).or_insert(0); *x = x.checked_add(k.checked_mul(sign)?)?; }
            a.retain(|_, k| *k != 0);
            Some(a)
        };
        match &e.k {
            TX::Num(x) => return self.sum(x, sets, free, atoms),
            TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) => { let (a, b) = (self.sum(a, sets, free, atoms)?, self.sum(b, sets, free, atoms)?); return plus(a, &b, if *op == BinOp::Add { 1 } else { -1 }); }
            TX::Bin(BinOp::Mul, a, b) => {
                let (a, b) = (self.sum(a, sets, free, atoms)?, self.sum(b, sets, free, atoms)?);
                if a.len() * b.len() > 16 { return None; }
                let mut out = Sum::new();
                for (m, k) in &a { for (n, j) in &b { let mut mn: Vec<String> = m.iter().chain(n).cloned().collect(); mn.sort(); out = plus(out, &Sum::from([(mn, k.checked_mul(*j)?)]), 1)?; } }
                return Some(out);
            }
            _ => {}
        }
        let mut still = true;
        each_expr(e, &mut |x| if let TX::Local(l) = x.k { still &= !sets.contains(&l) || matches!(e.k, TX::Local(_)) && free.contains(&l) });
        if !still { return None; }
        atoms.insert(key.clone(), e.clone());
        Some(Sum::from([(vec![key], 1)]))
    }

    /// Two rounds, one that stores at the place of `s` and one that uses that of `u`: do they never meet, whatever lists these are? The place of `s` moves by k in each round.
    ///
    /// Both places are sums of products, and what they have in common falls out. Four ways to an answer:
    /// * the rest is the same number d in each round, and `u` moves by k, too: the other round is d / k rounds later. It is none when that is not a whole number, itself when d is 0. A round
    ///   further on may store there when this one has read before (`before`); one further back must have been done long ago (`bg_far`).
    /// * everything in the difference is a multiple of g, but not the number in it: `a[2 * j]` and `a[2 * k + 1]` are never the same place.
    /// * everything in it is a multiple of a length n, and the rounds do not move as far as that: `b[k * n + j]` stays in column j while there are at most n columns (`bg_turns`).
    /// * the places from the first to the last one lie apart (`bg_beside`).
    /// A place below 0 counts from the end of the list, so that each test looks for that, too.
    fn far(&mut self, s: &Use, u: &Use, a: &mut Ask) -> Far {
        let (Some(at), Some(to)) = (s.at, u.at) else { return Far::No };
        if numbers(to).len() != 1 { return Far::No; }
        // what an inner loop stores is kept in variables until the end: the round itself does not find it in the list
        let own = !s.again && !(u.store && u.again);
        if self.nest_key(at) == self.nest_key(to) { return if own { Far::Yes } else { Far::No }; }
        let counts: Vec<(LocalId, &TE, Last)> = u.around.iter().filter_map(|x| if let Around::Count(l, lo, hi) = x { Some((*l, *lo, hi.clone())) } else { None }).collect();
        let free: HashSet<LocalId> = counts.iter().map(|c| c.0).chain([a.v]).collect();
        let mut atoms = std::mem::take(&mut a.atoms);
        let sums = (self.sum(at, &a.sets, &free, &mut atoms), self.sum(to, &a.sets, &free, &mut atoms));
        a.atoms = atoms;
        let (Some(x), Some(y)) = sums else { return Far::No };
        let name = format!("v{}", a.v);
        let moving: HashSet<String> = free.iter().map(|l| format!("v{l}")).collect();
        let by = |z: &Sum| -> Option<i64> { if z.keys().any(|m| m.contains(&name) && m.len() > 1) { None } else { Some(z.get(&vec![name.clone()]).copied().unwrap_or(0)) } };
        let Some(k) = by(&x).filter(|k| *k != 0) else { return Far::No };
        // the difference, without what moves with the loop
        let mut d = Sum::new();
        for (z, sign) in [(&y, 1), (&x, -1)] { for (m, n) in z { if !m.contains(&name) { let Some(w) = d.get(m).copied().unwrap_or(0).checked_add(sign * n) else { return Far::No }; d.insert(m.clone(), w); } } }
        d.retain(|_, n| *n != 0);
        let number = d.get(&vec![]).copied().unwrap_or(0);
        let same_pace = by(&y) == Some(k);
        let down = a.rounds.down;
        // the lanes of a block stand in the order of the counter: when the loop goes down, that is not the order of the rounds
        let before = !u.store && !s.again && (u.turn < s.turn && (!down || u.turn < a.first_store) || u.turn == s.turn && s.simple && !down);
        let (Some(s0), Some(s1)) = (self.at_end(at, a.v, a.rounds.least), self.at_end(at, a.v, a.rounds.most)) else { return Far::No };
        let least = format!("bg_least({}, side_)", a.rounds.count);
        if same_pace && d.keys().all(|m| m.is_empty()) {
            // (the same place in other words)
            if number == 0 { return if own { Far::Yes } else { Far::No }; }
            let (Some(r0), Some(r1)) = (self.at_end(to, a.v, a.rounds.least), self.at_end(to, a.v, a.rounds.most)) else { return Far::No };
            let low = format!("bg_low({s0}, {s1}, {r0}, {r1})");
            if number % k != 0 { return Far::Ask(low); }
            let t = number / k * if down { -1 } else { 1 };
            if t > 0 && before { a.near |= u.turn >= a.first_store; return Far::Ask(low); }
            return if t.abs() < apart::LEAST as i64 * 2 { Far::No } else { Far::Ask(format!("({least} <= {} && {low})", t.abs())) };
        }
        let Some(span) = self.corners_of(to, &y, &counts, &moving, a) else { return Far::No };
        // everything but the number is a multiple of g
        let g = d.iter().filter(|m| !m.0.is_empty()).map(|m| *m.1).chain([k]).chain(y.iter().filter(|m| m.0.contains(&name)).map(|m| *m.1)).fold(0, gcd);
        if g > 1 && number % g != 0 { return Far::Ask(format!("bg_turns({s0}, {s1}, {span}, 0, 1)")); }
        let mut ways = vec![];
        if same_pace && counts.iter().all(|c| !y.keys().any(|m| m.contains(&format!("v{}", c.0)))) {
            let (Some(r0), Some(r1)) = (self.at_end(to, a.v, a.rounds.least), self.at_end(to, a.v, a.rounds.most)) else { return Far::No };
            a.near |= before && u.turn >= a.first_store;
            ways.push(format!("bg_far({s0}, {s1}, {r0}, {r1}, {k}, {}, {least}, {before}, {own})", if down { -1 } else { 1 }));
        } else {
            ways.push(format!("bg_beside({s0}, {s1}, {span})"));
        }
        if same_pace && own {
            // a length that everything in the difference is a multiple of
            let all = d.values().copied().fold(0, gcd);
            let length = d.keys().next().and_then(|m| m.iter().find(|x| !moving.contains(*x) && d.keys().all(|n| n.contains(x))).cloned());
            let text = match length { Some(n) => { let e = a.atoms[&n].clone(); self.front_text(&e).map(|n| format!("(i64)({n}) * {all}")) } None if all > 1 => Some(all.to_string()), None => None };
            if let Some(n) = text { ways.push(format!("bg_turns({s0}, {s1}, {span}, {} * ({least} - 1), {n})", k.abs())); }
        }
        Far::Ask(if ways.len() == 1 { ways.remove(0) } else { format!("({})", ways.join(" || ")) })
    }
    /// C text for the least and the largest value of the index `to`, for all rounds and all values of the counters around it. An index that is linear in each of
    /// them has both at the corners.
    fn corners_of(&mut self, to: &TE, y: &Sum, counts: &[(LocalId, &TE, Last)], moving: &HashSet<String>, a: &Ask) -> Option<String> {
        // no counter twice in a product
        if y.keys().any(|m| m.windows(2).any(|w| w[0] == w[1] && moving.contains(&w[0]))) { return None; }
        let used: Vec<&(LocalId, &TE, Last)> = counts.iter().filter(|c| y.keys().any(|m| m.contains(&format!("v{}", c.0)))).collect();
        if used.len() > 2 || used.iter().enumerate().any(|(i, c)| used[..i].iter().any(|x| x.0 == c.0)) { return None; }
        let x = self.front_text(to)?;
        let mut ends = vec![(self.var(a.v), a.rounds.least.to_string(), a.rounds.most.to_string())];
        for (l, lo, hi) in used {
            // the rounds of the inner loop are the same for all of them
            let from = self.front_text(lo).filter(|_| !any_of(lo, &a.sets))?;
            let last = match hi {
                Last::Below(e) if !any_of(e, &a.sets) => format!("({}) - 1", self.front_text(e)?),
                Last::Above(e) if !any_of(e, &a.sets) => format!("({}) + 1", self.front_text(e)?),
                Last::Of(e) if !any_of(e, &a.sets) => format!("({from}) + CY_LEN({}) - 1", self.front_text(e)?),
                _ => return None,
            };
            ends.push((self.var(*l), from, last));
        }
        if ends.iter().any(|e| !e.0.chars().all(|c| c.is_ascii_alphanumeric() || c == '_')) { return None; }
        let mut o = String::new();
        for corner in 0..1 << ends.len() {
            o.push_str("{ ");
            // all ends first, under names of their own: a counter may have the name of something in the end of another one
            for (i, e) in ends.iter().enumerate() { write!(o, "const i64 e{i}_ = {}; ", if corner >> i & 1 == 0 { &e.1 } else { &e.2 }).unwrap(); }
            for (i, e) in ends.iter().enumerate() { write!(o, "const i64 {} = e{i}_; (void){}; ", e.0, e.0).unwrap(); }
            write!(o, "const i64 x_ = (i64)({x}); if (x_ < lo_) lo_ = x_; if (x_ > hi_) hi_ = x_; }} ").unwrap();
        }
        Some(format!("({{ i64 lo_ = INT64_MAX, hi_ = INT64_MIN; {o}(BgSpan){{ lo_, hi_ }}; }})"))
    }

    /// The same for the body of a loop of a @gpu function: the program promises that different names there mean different lists. So it is enough that each round uses a list that it stores
    /// into only at one place, which is another one in every round.
    pub(super) fn promised(&self, v: LocalId, b: &[TS]) -> Option<Apart> {
        let mut r = Apart { sets: self.own_locals(v, b, false)?, gathers: self.gathers(b), ..Default::default() };
        let mut stores: Vec<*const TE> = vec![];
        deep(b, &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { if !matches!(root(p), Some((_, false))) { stores.push(p) } });
        for p in stores {
            // SAFETY: parts of `b`
            let mut p: &TE = unsafe { &*p };
            while let TX::Field(b, ..) = &p.k { p = b; }
            let (Some((l, true)), TX::Index(_, i)) = (root(p), &p.k) else { return no("a store into something else than an element of a list in a variable") };
            let (at, name) = (numbers(i), &self.f.locals[l as usize].name);
            let steps: Option<Vec<i64>> = at.iter().map(|x| self.moves_by(x, v, &r.sets)).collect();
            if r.sets.contains(&l) || !steps.is_some_and(|s| s.iter().any(|k| *k != 0)) { return no(&format!("a store into {name} whose place is not another one in each round")); }
            let Some(key) = self.place_key(&at) else { return no("a store into a place that is hard to describe") };
            let mut only = true;
            deep_places(b, &mut |e| only &= self.only_at(e, l, &key));
            if !only { return no(&format!("{name} is used at another place than the one that the round stores into")); }
            r.stores.insert(l);
        }
        r.sets.insert(v);
        Some(r)
    }

    /// For programs with parallel loops: what every function names, before the code is written, which takes the bodies away.
    pub(super) fn note_behind(&mut self) {
        if !self.c.uses_threads { return; }
        for i in 0..self.c.insts.len() as InstId {
            let x = self.names_in(&self.c.insts[i as usize].body.stmts);
            self.behind.insert(i, x);
        }
    }
    /// Global variables that these statements mention themselves
    pub(super) fn globals_here(&self, b: &[TS]) -> HashSet<u32> { self.names_in(b).globals.into_iter().collect() }
    fn names_in(&self, b: &[TS]) -> Behind {
        let x = std::cell::RefCell::new(Behind::default());
        deep(b, &mut |e| match &e.k {
            TX::Call(f, _) | TX::CallItem(f, ..) | TX::New(Some(f), ..) | TX::ItemFn(_, f) => x.borrow_mut().calls.push(self.canon_of(*f)),
            TX::CallVirt(v, _) => x.borrow_mut().calls.extend(self.c.virts[*v as usize].impls.iter().map(|x| self.canon_of(x.1))),
            TX::Global { id, .. } => x.borrow_mut().globals.push(*id),
            TX::CallFn(..) | TX::ItemFnLater(..) | TX::Op("next" | "next.opt", _) => x.borrow_mut().unknown = true,
            _ => {}
        }, &mut |s| if let SX::For(v, ..) = &s.k { x.borrow_mut().unknown |= v.iter().any(|s| s.kind == Src::Iter) });
        let mut x = x.into_inner();
        x.calls.sort(); x.calls.dedup(); x.globals.sort(); x.globals.dedup();
        x
    }
    /// All global variables that these statements and the functions behind them may read: those that they call, those that these call, and the methods that `==`, `<`, str() and the like
    /// call without a name. A list that a parallel loop writes may be reached through each of them.
    pub(super) fn globals_behind(&self, b: &[TS]) -> std::collections::BTreeSet<u32> {
        let first = self.names_in(b);
        let (mut out, mut todo, mut unknown): (std::collections::BTreeSet<u32>, Vec<InstId>, bool) = (first.globals.into_iter().collect(), first.calls, first.unknown);
        todo.extend(self.c.dunders.values().map(|i| self.canon_of(*i)));
        let mut seen: HashSet<InstId> = HashSet::new();
        while let Some(i) = todo.pop() {
            if !seen.insert(i) { continue; }
            let Some(x) = self.behind.get(&i) else { unknown = true; continue };
            out.extend(&x.globals);
            todo.extend(&x.calls);
            unknown |= x.unknown;
        }
        if unknown { out.extend(0..self.c.globals.len() as u32); }
        // those that only their module uses are variables of its function, and no other function sees them
        out.retain(|g| { let x = &self.c.globals[*g as usize]; !self.moved.contains(g) && x.used_in_fn && self.c.t.open_var(x.ty).is_none() && !matches!(self.c.t.k(x.ty), TyK::Unit | TyK::Never) });
        out
    }

    /// Can these two expressions stand for the same list? A list has one type, and it is made at one place of the program: when the places that sites.rs has found for the two have
    /// nothing in common, they never do. This is the first question of every pass: blocks.rs, lanes.rs, masks.rs and changes.rs leave a loop alone when the answer is yes.
    pub fn may_be_same(&self, a: &TE, b: &TE) -> bool {
        self.c.t.sh(a.ty) == self.c.t.sh(b.ty) && match (self.sites_of(a), self.sites_of(b)) {
            (Some(a), Some(b)) => a.iter().any(|s| b.contains(s)),
            _ => true,
        }
    }
    /// The opposite, for a question less in front of a loop
    pub(super) fn never_same(&self, a: &TE, b: &TE) -> bool { !self.may_be_same(a, b) }
    /// A C condition: what a nest of loops stores into one flat list, and what it reads from others, lies apart in memory. Each list comes with the first and the last address that *any*
    /// round of the whole nest reaches in it (nest.rs, `hull`), so nothing has to be known about the order of the rounds.
    pub(super) fn ranges_apart(&self, stored: (&TE, &str), read: &[(&TE, &str)]) -> String {
        let tests: Vec<String> = read.iter().filter(|r| !self.never_same(stored.0, r.0)).map(|r| format!("bg_apart({}, {})", stored.1, r.1)).collect();
        if tests.is_empty() { "true".into() } else { tests.join(" && ") }
    }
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

    /// Is the list in l only used as `l[key]` here?
    fn only_at(&self, e: &TE, l: LocalId, key: &str) -> bool {
        match &e.k {
            TX::Local(x) => *x != l,
            TX::Index(_, i) if root(e) == Some((l, true)) => self.place_key(&numbers(i)).as_deref() == Some(key) && numbers(i).iter().all(|x| self.only_at(x, l, key)),
            TX::Field(x, ..) if matches!(x.k, TX::Local(m) if m == l) => !self.is_ptr(e.ty), // its size or shape
            TX::Op("len", x) if matches!(x[0].k, TX::Local(m) if m == l) => true,
            TX::Block(b, r) => { let mut ok = self.only_at(r, l, key); deep_places(b, &mut |x| ok &= self.only_at(x, l, key)); ok }
            _ => {
                let mut ok = true;
                stmts::walk_expr(e, &mut |x| ok &= self.only_at(x, l, key), &mut |_| {});
                ok
            }
        }
    }

    /// `m[r][i]` with a list of lists m
    pub(super) fn row_place<'a>(&self, p: &'a TE) -> Option<(LocalId, &'a TE, &'a TE)> {
        let (l, r, i) = in_row(p)?;
        let x = &self.f.locals[l as usize];
        (matches!(self.c.t.k(x.ty), TyK::List(t) if matches!(self.c.t.k(*t), TyK::List(_))) && x.store == Store::Plain && !x.flag).then_some((l, r, i))
    }

    /// Variables that every round sets once, to a row that is the same in all rounds (`row = c[i]`): other names for this list, with the statements
    pub(super) fn aliases<'a>(&self, v: LocalId, b: &'a [TS], sets: &HashSet<LocalId>) -> HashMap<LocalId, &'a TS> {
        let (mut times, mut out): (HashMap<LocalId, usize>, HashMap<LocalId, &'a TS>) = Default::default();
        ranges::assigned(b, &mut |l| *times.entry(l).or_default() += 1);
        deep(b, &mut |_| {}, &mut |s| if let SX::Set(TE { k: TX::Local(l), .. }, e @ TE { k: TX::Index(m, r), .. }) = &s.k {
            let fixed = |e: &TE| { let mut ok = true; each_expr(e, &mut |x| ok &= !matches!(x.k, TX::Local(m) if m == v || sets.contains(&m)) && matches!(x.k, TX::Local(_) | TX::Int(_) | TX::Num(_) | TX::Bin(..))); ok };
            // SAFETY: a part of `b`
            if times.get(l) == Some(&1) && matches!(m.k, TX::Local(_)) && matches!(self.c.t.k(m.ty), TyK::List(_)) && matches!(self.c.t.k(e.ty), TyK::List(_)) && fixed(m) && fixed(r) { out.insert(*l, unsafe { &*(s as *const TS) }); }
        });
        out
    }

    /// `n += 1`: the variable and the number
    pub(super) fn count_of(&self, s: &TS) -> Option<(LocalId, i128, usize)> {
        let (p, by, times) = match &s.k {
            SX::Aug(p, BinOp::Add, by) => (p, by, 1),
            SX::Set(p, TE { k: TX::Bin(BinOp::Add, a, by), .. }) if matches!((&p.k, &a.k), (TX::Local(x), TX::Local(y)) if x == y) => (p, &**by, 2),
            _ => return None,
        };
        let (TX::Local(l), Some(by)) = (&p.k, exprs::const_val(by)) else { return None };
        // so small that the rounds of a block cannot count too far for 64 bits
        ((1..=1 << 16).contains(&by) && matches!(self.c.t.k(p.ty), TyK::Int(IntK::I64))).then_some((*l, by, times))
    }

    /// Variables that appear only in statements like `n += 1`
    pub(super) fn counts(&self, b: &[TS]) -> HashSet<LocalId> {
        let (mut uses, mut own): (HashMap<LocalId, usize>, HashMap<LocalId, usize>) = Default::default();
        deep(b, &mut |_| {}, &mut |s| if let Some((l, _, n)) = self.count_of(s) { *own.entry(l).or_default() += n; });
        if own.is_empty() { return HashSet::new(); }
        deep(b, &mut |e| if let TX::Local(l) = e.k { *uses.entry(l).or_default() += 1 }, &mut |_| {});
        own.iter().filter(|(l, n)| uses.get(l) == Some(n)).map(|(l, _)| *l).collect()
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

    pub(super) fn place_key(&self, v: &[&TE]) -> Option<String> { v.iter().map(|x| self.nest_key(x)).collect::<Option<Vec<_>>>().map(|v| v.join(",")) }

    /// A variable, a part of a value in a variable, or an element of a list or gpu array, but no field of an object and nothing that a dictionary holds
    fn round_place(&self, p: &TE) -> bool {
        match &p.k {
            TX::Local(_) => true,
            TX::Field(b, ..) => self.is_struct(b.ty) && self.round_place(b),
            TX::TupleGet(b, _) => self.round_place(b),
            // (a list in a field or a global variable: `independent` sees to it that it stays the same one)
            TX::Index(b, _) => matches!(self.c.t.k(b.ty), TyK::List(_)) && (root(p).is_some() || self.row_place(p).is_some() || matches!(b.k, TX::Field(..) | TX::Global { .. }) && self.nest_key(b).is_some()),
            _ => false,
        }
    }

    /// Whole numbers and bools that appear only in statements like `flags |= x` or `most = max(most, x)`, written as an operation on the variable
    pub(super) fn gathers(&self, b: &[TS]) -> HashSet<LocalId> {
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
    pub(super) fn own_locals(&self, v: LocalId, b: &[TS], count: bool) -> Option<HashSet<LocalId>> {
        let mut sets = HashSet::new();
        ranges::assigned(b, &mut |l| { sets.insert(l); });
        let ok = std::cell::Cell::new(!sets.contains(&v));
        ok.set(ok.get() && self.block_changes_nothing(b, count));
        deep(b, &mut |_| {}, &mut |s| ok.set(ok.get() && match &s.k {
            SX::Expr(_) => count && append_of(s).is_some(),
            SX::Set(p, _) | SX::Aug(p, ..) => self.round_place(p),
            SX::If(..) | SX::For(..) | SX::While(..) | SX::Block(_) | SX::Break | SX::Continue => true,
            _ => false,
        }));
        let plain = |l: &LocalId| { let x = &self.f.locals[*l as usize]; x.store == Store::Plain && !x.flag && !self.f.esc.contains(l) && !self.by_ref.contains(&(self.f.inst, *l)) };
        if !ok.get() { return no("a round does something else than calculate, set its own variables and store into lists"); }
        if !sets.iter().all(plain) { return no("a variable that is shared with another function, or that may have no value"); }
        let gathers = self.gathers(b);
        sets.retain(|l| !gathers.contains(l));
        if count { let counts = self.counts(b); sets.retain(|l| !counts.contains(l)); }
        let (mut sure, mut open) = (HashSet::new(), HashSet::new());
        open_reads(&refs(b), &sets, &mut sure, false, &mut open);
        if let Some(l) = open.iter().min() { return no(&format!("a round reads {} before it has set it", self.f.locals[*l as usize].name)); }
        Some(sets)
    }

    /// The same for all expressions of these statements; `append`: apart from appending to a list
    fn block_changes_nothing(&self, b: &[TS], append: bool) -> bool {
        b.iter().all(|s| {
            if let (true, Some((_, st, r))) = (append, append_of(s)) { return self.block_changes_nothing(st, append) && self.changes_nothing(r); }
            let (ok, mut inner): (_, Vec<*const [TS]>) = (std::cell::Cell::new(true), vec![]);
            walk(s, &mut |e| ok.set(ok.get() && self.changes_nothing(e)), &mut |b| inner.push(b));
            // SAFETY: parts of `s`
            ok.get() && inner.iter().all(|b| self.block_changes_nothing(unsafe { &**b }, append))
        })
    }

    /// How many rounds the first loop in these statements has that does not depend on `sets`, as C text
    fn inner_rounds(&mut self, b: &[TS], sets: &HashSet<LocalId>) -> String {
        let mut found: Option<(TE, TE)> = None;
        deep(b, &mut |_| {}, &mut |s| if let (SX::For(srcs, ..), None) = (&s.k, &found) {
            if let [LoopSrc { kind: Src::Range, e, .. }] = &srcs[..] { if !any_of(&e[0], sets) && !any_of(&e[1], sets) { found = Some((e[0].clone(), e[1].clone())); } }
        });
        let Some((lo, hi)) = found else { return "1".into() };
        let text = format!("({}) - ({})", self.ex(&hi), self.ex(&lo));
        if self.lane_text(&text) { text } else { "1".into() }
    }
}
