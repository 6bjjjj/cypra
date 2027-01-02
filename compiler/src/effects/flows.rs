//! Which global variables may lead to an object that changes while a task is running? `H = G` is easy to see, but `H = Holder()` with a constructor that keeps G,
//! `H = [g for g in G]`, `A, B = G` or `H = make()` do the same. The race checker needs the answer for spawned code: it may read a global that nobody changes.
//!
//! Every expression that makes an object has a number. For each place (a variable, the result of a function) and for each object the numbers are collected that may be in it, round
//! after round until nothing new appears. Values go in one direction: after `for m in [A, B]` the variable m may be A or B, but A is not B. The order of the statements does not count.
//!
//! A function is looked at once, not for each call: what its parameters lead to has numbers of its own, one for each type, and each call puts its arguments there. An object that a
//! function has made, and that only the caller gets, counts as made by the call: two calls of `grid(3, 2)` give two objects.
//!
//! At the end each statement that changes an object marks its numbers, with the tasks that may be running then (when.rs).
//!
//! Large programs need two short cuts. Only types matter of which something changes, while a task is running that reads such a type; most programs have few of them, or none. And a
//! function is looked at again only when something has changed that it has read.
use super::when::When;
use super::*;
use std::cell::RefCell;

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
enum Node {
    G(u32),
    /// Variable of a function
    L(InstId, LocalId),
    /// What a function returns or yields
    Ret(InstId),
    /// The variables that a nested function shares
    Item(u32),
    /// What a variable gets at this statement (its address), as long as it keeps it
    Def(usize, order::Var),
    /// Function values, exceptions: anybody may have it
    Top,
}
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
enum Birth {
    /// By an expression (its address) of a function
    Made(usize, InstId),
    /// What the caller gives as argument number k
    Param(InstId, usize),
}
type Tasks = BTreeSet<InstId>;

/// Numbers of objects, one bit for each
#[derive(Clone, Default, PartialEq, Debug)]
struct Objs(Vec<u64>);
impl Objs {
    fn has(&self, o: u32) -> bool {
        self.0.get(o as usize / 64).is_some_and(|w| w >> (o % 64) & 1 != 0)
    }
    fn put(&mut self, o: u32) -> bool {
        let k = o as usize / 64;
        if k >= self.0.len() {
            self.0.resize(k + 1, 0);
        }
        let new = self.0[k] >> (o % 64) & 1 == 0;
        self.0[k] |= 1 << (o % 64);
        new
    }
    /// Adds the others; was one of them new?
    fn join(&mut self, v: &Objs) -> bool {
        if v.0.len() > self.0.len() {
            self.0.resize(v.0.len(), 0);
        }
        let mut new = false;
        for (a, b) in self.0.iter_mut().zip(&v.0) {
            new |= b & !*a != 0;
            *a |= b;
        }
        new
    }
    /// Adds the others 64 at a time. Those that are new, here or in `open` (when there is one), go into `todo`, the lowest first.
    fn join_new(&mut self, v: &Objs, mut open: Option<&mut Objs>, todo: &mut Vec<u32>) {
        for (k, b) in v.0.iter().enumerate().filter(|x| *x.1 != 0) {
            let mut new = 0;
            for x in std::iter::once(&mut *self).chain(open.as_deref_mut()) {
                if k >= x.0.len() {
                    x.0.resize(k + 1, 0);
                }
                new |= b & !x.0[k];
                x.0[k] |= b;
            }
            while new != 0 {
                todo.push(k as u32 * 64 + new.trailing_zeros());
                new &= new - 1;
            }
        }
    }
    fn and(&self, v: &Objs) -> Objs {
        Objs(self.0.iter().zip(&v.0).map(|(a, b)| a & b).collect())
    }
    fn is_empty(&self) -> bool {
        self.0.iter().all(|w| *w == 0)
    }
    fn iter(&self) -> impl Iterator<Item = u32> + '_ {
        self.0.iter().enumerate().flat_map(|(k, w)| {
            let mut w = *w;
            std::iter::from_fn(move || {
                (w != 0).then(|| {
                    let b = w.trailing_zeros();
                    w &= w - 1;
                    k as u32 * 64 + b
                })
            })
        })
    }
}
impl FromIterator<u32> for Objs {
    fn from_iter<T: IntoIterator<Item = u32>>(it: T) -> Objs {
        let mut v = Objs::default();
        it.into_iter().for_each(|o| {
            v.put(o);
        });
        v
    }
}
/// Which of the first n objects have a property of some type
type Mask = (u32, Objs);

#[derive(Default)]
pub(super) struct Flows {
    has: HashMap<Node, Objs>,
    objs: HashMap<(Birth, Option<Ty>), u32>,
    info: Vec<(Birth, Option<Ty>)>,
    /// What was put into an object after it was made
    inside: Vec<Objs>,
    /// The arguments that a parameter stands for, when somebody else than the function and its callers may know them
    stands_for: Vec<Objs>,
    any_stands: bool,
    /// Objects that somebody else may know: those behind global variables, function values and shared variables
    known: Objs,
    /// The first one is made in a function, or given to it, and is the second one for a caller. Everything that the function does with it counts for the second one, or only what is
    /// done after the function has returned: a generator that got it goes on later.
    kin: BTreeSet<(u32, u32)>,
    kin_later: BTreeSet<(u32, u32)>,
    news: bool,
    marks: HashMap<u32, Tasks>,
    marks_later: HashMap<u32, Tasks>,
    /// The tasks around the statement that is looked at now, and does it belong to a generator?
    now: Tasks,
    later: bool,
    /// Expressions that read a variable where its value is known to come from one statement
    reads: HashMap<usize, Node>,
    defs: HashSet<Node>,
    /// First of all only the types are written down that change
    dry: bool,
    changed: HashMap<Option<Ty>, Tasks>,
    /// Types of objects that change while somebody may read them; everything else is not followed
    wanted: Vec<Ty>,
    /// Global variables with a closure whose shared variables change while a task runs that knows it: `nonlocal n; n += 1`
    pub lost: HashSet<u32>,
    matters: HashMap<Ty, bool>,
    /// The time counts changes: when each place and each object got something new, and what the present function has read
    clock: u64,
    places: HashMap<Node, u64>,
    filled: Vec<u64>,
    read_places: RefCell<HashSet<Node>>,
    read_objs: RefCell<Objs>,
    /// The values of the expressions of the present function. They may be out of date: then the function has read something that is new, and is looked at again.
    memo: HashMap<usize, Objs>,
    fits: HashMap<Ty, Mask>,
    same: HashMap<Option<Ty>, Mask>,
    reach: HashMap<Ty, Option<BTreeSet<Ty>>>,
    /// The same for two types
    fits_type: HashMap<(Option<Ty>, Ty), bool>,
    same_type: HashMap<(Option<Ty>, Option<Ty>), bool>,
    makes: HashMap<Ty, Vec<Option<Ty>>>,
}
impl Flows {
    fn obj(&mut self, b: Birth, t: Option<Ty>) -> u32 {
        if let Some(o) = self.objs.get(&(b, t)) {
            return *o;
        }
        let o = self.info.len() as u32;
        self.objs.insert((b, t), o);
        self.info.push((b, t));
        self.inside.push(Objs::default());
        self.stands_for.push(Objs::default());
        self.filled.push(0);
        o
    }
    /// With everything that lies in them. `outside`: found where other calls of the same function have left their arguments, too, so that a parameter stands for all of them.
    fn closed(&self, mut v: Objs, outside: bool) -> Objs {
        let mut todo: Vec<u32> = v.iter().collect();
        if !self.any_stands {
            while let Some(o) = todo.pop() {
                v.join_new(&self.inside[o as usize], None, &mut todo);
            }
        } else {
            let mut open = if outside { v.clone() } else { Objs::default() };
            while let Some(o) = todo.pop() {
                let here = open.has(o);
                let through = here || self.known.has(o) && matches!(self.info[o as usize].0, Birth::Made(..));
                v.join_new(&self.inside[o as usize], through.then_some(&mut open), &mut todo);
                if here {
                    v.join_new(&self.stands_for[o as usize], Some(&mut open), &mut todo);
                }
            }
        }
        self.read_objs.borrow_mut().join(&v);
        v
    }
    fn read(&self, n: Node) -> Objs {
        self.read_places.borrow_mut().insert(n);
        self.has.get(&n).map(|v| self.closed(v.clone(), matches!(n, Node::G(_) | Node::Item(_) | Node::Top))).unwrap_or_default()
    }
    fn add(&mut self, n: Node, v: &Objs) {
        if !v.is_empty() && self.has.entry(n).or_default().join(v) {
            self.news = true;
            self.clock += 1;
            self.places.insert(n, self.clock);
        }
    }
    fn fill(&mut self, o: u32, v: &Objs) {
        if self.inside[o as usize].join(v) {
            self.news = true;
            self.clock += 1;
            self.filled[o as usize] = self.clock;
        }
    }
    fn define(&mut self, s: &TS, x: order::Var, v: &Objs) {
        let n = Node::Def(s as *const TS as usize, x);
        if self.defs.contains(&n) {
            self.add(n, v);
        }
    }
    fn outside(&self) -> Objs {
        let mut v = Objs::default();
        self.has.iter().filter(|(n, _)| matches!(n, Node::G(_) | Node::Item(_) | Node::Top)).for_each(|(_, x)| {
            v.join(x);
        });
        self.closed(v, true)
    }
    /// Tasks that may be running when something changes that `g` leads to
    pub(super) fn marked(&self, g: u32) -> Tasks {
        self.read(Node::G(g)).iter().filter_map(|o| self.marks.get(&o)).flatten().copied().collect()
    }
}
/// Passes marks on from one object to another until nothing changes.
fn pass_on(kin: &BTreeSet<(u32, u32)>, from: &mut HashMap<u32, Tasks>) {
    loop {
        let mut more = false;
        for (a, b) in kin {
            let Some(v) = from.get(a).cloned() else { continue };
            let e = from.entry(*b).or_default();
            let k = e.len();
            e.extend(v);
            more |= e.len() != k;
        }
        if !more {
            return;
        }
    }
}

/// The variables that a statement gives a value, or changes in part
fn given_by(c: &Checker, s: &TS) -> Vec<order::Var> {
    use order::Var;
    match &s.k {
        SX::Set(p, _) | SX::Aug(p, ..) => order::root_of(c, p).into_iter().collect(),
        SX::For(srcs, ..) => srcs.iter().flat_map(|x| &x.vars).map(|l| Var::L(*l)).collect(),
        SX::ParFor { var, .. } => vec![Var::L(*var)],
        SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).map(Var::L).collect(),
        _ => vec![],
    }
}
/// The same for an expression itself
fn given_in(c: &Checker, e: &TE) -> Option<order::Var> {
    use order::Var;
    match &e.k {
        TX::Walrus(l, _) => Some(Var::L(*l)),
        TX::WalrusGlobal(g, _) => Some(Var::G(*g)),
        TX::Op("name.del" | "field.del", a) => order::root_of(c, &a[0]),
        _ => None,
    }
}

type Parts = [(InstId, Vec<*const TE>, Vec<*const TS>)];

impl Fx<'_> {
    /// Collects what the global variables `ask` lead to, each with the tasks that know it. None: the program is too large, everything may lead to everything.
    pub(super) fn flows(&mut self, runs: &HashSet<InstId>, when: &When, ask: &[(u32, Tasks)]) -> Option<Flows> {
        let mut f = Flows::default();
        let mut all: Vec<InstId> = runs.iter().copied().collect();
        all.sort();
        // SAFETY of the pointers below: nothing in here changes the bodies of functions
        let parts: Vec<(InstId, Vec<*const TE>, Vec<*const TS>)> = all.iter().map(|i| {
            let (mut es, mut ss): (Vec<*const TE>, Vec<*const TS>) = (vec![], vec![]);
            walk::deep(&self.c.insts[*i as usize].body.stmts, &mut |e| es.push(e), &mut |s| ss.push(s));
            (*i, es, ss)
        }).collect();
        // `spawn work(rows)`: the task gets copies of its arguments, and changes these
        let copies: HashSet<*const TE> = parts.iter().flat_map(|p| &p.1).filter_map(|e| if let TX::Spawn(c) = unsafe { &(**e).k } { matches!(c.k, TX::Call(..)).then_some(&**c as *const TE) } else { None }).collect();
        f.dry = true;
        self.all_marks(&mut f, &parts, when, &copies);
        f.dry = false;
        let mut wanted: BTreeSet<Ty> = BTreeSet::new();
        let cells = self.changed_cells(&parts, when);
        for (g, tasks) in ask {
            for t in self.reach_types(self.c.globals[*g as usize].ty)? {
                if matches!(self.c.t.k(t), TyK::Item(it) if cells.get(it).is_some_and(|v| !v.is_disjoint(tasks))) {
                    f.lost.insert(*g);
                }
                if self.mutable(t) && !matches!(self.c.t.k(t), TyK::Opt(_) | TyK::Tuple(_)) && f.changed.iter().any(|(c, v)| !v.is_disjoint(tasks) && self.is_one(*c, Some(t))) {
                    wanted.insert(t);
                }
            }
        }
        if wanted.is_empty() {
            return Some(f);
        }
        f.wanted = wanted.into_iter().collect();
        for i in &all {
            for (k, l) in self.c.insts[*i as usize].body.params.clone().into_iter().enumerate() {
                let t = self.c.insts[*i as usize].body.locals[l as usize].ty;
                let v = self.made(&mut f, Birth::Param(*i, k), t);
                f.add(Node::L(*i, l), &v);
            }
        }
        self.find_defs(&mut f, &parts);
        let work: Vec<(InstId, Vec<*const TE>, Vec<*const TS>)> = parts.iter().map(|(i, es, ss)| {
            (*i, es.iter().copied().filter(|e| !copies.contains(e) && self.moves(&mut f, unsafe { &**e })).collect(), ss.iter().copied().filter(|s| self.moves_in(&mut f, unsafe { &**s })).collect())
        }).collect();
        // when each function was looked at, and what it has read
        let mut seen: Vec<Option<(u64, HashSet<Node>, Objs)>> = work.iter().map(|_| None).collect();
        for _ in 0..400 {
            f.news = false;
            let known = f.outside();
            let more = known != f.known;
            f.known = known;
            for (k, (i, es, ss)) in work.iter().enumerate() {
                if let (Some((at, places, objs)), false) = (&seen[k], more) {
                    if !places.iter().any(|n| f.places.get(n).is_some_and(|t| t > at)) && !objs.iter().any(|o| f.filled[o as usize] > *at) {
                        continue;
                    }
                }
                let at = f.clock;
                f.read_places.borrow_mut().clear();
                f.read_objs.borrow_mut().0.clear();
                f.memo.clear();
                if let Some(it) = self.c.insts[*i as usize].item {
                    for l in 0..self.c.insts[*i as usize].body.locals.len() {
                        let x = &self.c.insts[*i as usize].body.locals[l];
                        if matches!(x.store, Store::Env(_) | Store::EnvCell(_)) {
                            let t = x.ty;
                            self.both_ways(&mut f, *i, l as LocalId, it, t);
                        }
                    }
                }
                es.iter().for_each(|e| self.flow_of(&mut f, *i, unsafe { &**e }));
                ss.iter().for_each(|s| self.flow_in(&mut f, *i, unsafe { &**s }));
                seen[k] = Some((at, f.read_places.take(), f.read_objs.take()));
            }
            if f.news {
                continue;
            }
            self.all_marks(&mut f, &parts, when, &copies);
            // what is done to an object later on reaches everybody who has it; what a function does with it only those who have it from the function's arguments
            let mut both = f.kin_later.clone();
            both.extend(&f.kin);
            pass_on(&both, &mut f.marks_later);
            for (o, v) in &f.marks_later {
                f.marks.entry(*o).or_default().extend(v);
            }
            pass_on(&f.kin, &mut f.marks);
            return Some(f);
        }
        None
    }

    /// A variable that nested functions share lies in a cell, and is no object: `n += 1` in one of them changes what the others read. For each kind of closure: the tasks that may be running
    /// when one of its cells gets a value, in whatever function.
    fn changed_cells(&mut self, parts: &Parts, when: &When) -> HashMap<u32, Tasks> {
        use order::Var;
        #[derive(Clone, Copy, PartialEq, Eq, Hash)]
        enum Cell {
            /// A variable of a function
            L(InstId, LocalId),
            /// What a nested function captures, by its number
            Of(u32, u32),
        }
        fn top(up: &HashMap<Cell, Cell>, mut x: Cell) -> Cell {
            while let Some(y) = up.get(&x) {
                x = *y;
            }
            x
        }
        let c = &*self.c;
        let is_cell = |i: InstId, l: LocalId| c.insts[i as usize].body.locals.get(l as usize).is_some_and(|x| matches!(x.store, Store::Cell | Store::EnvCell(_)));
        let mut up: HashMap<Cell, Cell> = HashMap::new();
        let mut same = |a: Cell, b: Cell| {
            let (a, b) = (top(&up, a), top(&up, b));
            if a != b {
                up.insert(a, b);
            }
        };
        let mut all: BTreeSet<(u32, u32)> = BTreeSet::new();
        for (i, es, _) in parts {
            if let Some(it) = c.insts[*i as usize].item {
                for (l, x) in c.insts[*i as usize].body.locals.iter().enumerate() {
                    if let Store::EnvCell(k) = x.store {
                        all.insert((it, k));
                        same(Cell::L(*i, l as LocalId), Cell::Of(it, k));
                    }
                }
            }
            for e in es {
                // SAFETY: as in flows()
                let TX::MakeItem(it, a) = (unsafe { &(**e).k }) else { continue };
                for (k, x) in a.iter().enumerate() {
                    if let Some(Var::L(l)) = order::root_of(c, x) {
                        if is_cell(*i, l) {
                            all.insert((*it, k as u32));
                            same(Cell::L(*i, l), Cell::Of(*it, k as u32));
                        }
                    }
                }
            }
        }
        let mut changed: HashMap<Cell, Tasks> = HashMap::new();
        for (i, es, ss) in parts {
            let mut hit = |x: Var, at: usize| if let Var::L(l) = x {
                if is_cell(*i, l) {
                    changed.entry(top(&up, Cell::L(*i, l))).or_default().extend(when.around(at));
                }
            };
            let mut odd = Tasks::new();
            for e in es {
                let x = unsafe { &**e };
                given_in(c, x).into_iter().chain(order::changed_by(c, &when.changers, x).and_then(|p| order::root_of(c, p))).for_each(|v| hit(v, *e as usize));
            }
            for s in ss {
                let x = unsafe { &**s };
                given_by(c, x).into_iter().for_each(|v| hit(v, *s as usize));
                if matches!(&x.k, SX::Set(p, _) | SX::Aug(p, ..) if matches!(order::home(c, p), order::Home::Unknown)) {
                    odd.extend(when.around(*s as usize));
                }
            }
            // a place of an unknown kind: any variable that this function shares
            if let (Some(it), false) = (c.insts[*i as usize].item, odd.is_empty()) {
                for (_, k) in all.iter().filter(|x| x.0 == it) {
                    changed.entry(top(&up, Cell::Of(it, *k))).or_default().extend(&odd);
                }
            }
        }
        let mut out: HashMap<u32, Tasks> = HashMap::new();
        for (it, k) in all {
            if let Some(v) = changed.get(&top(&up, Cell::Of(it, k))) {
                out.entry(it).or_default().extend(v);
            }
        }
        out
    }

    fn all_marks(&mut self, f: &mut Flows, parts: &Parts, when: &When, copies: &HashSet<*const TE>) {
        // SAFETY: as in flows()
        for (i, es, ss) in parts {
            f.memo.clear();
            let gen = self.c.insts[*i as usize].is_gen;
            for e in es {
                // SAFETY: as in flows()
                let x = unsafe { &**e };
                let later = self.runs_later(x);
                f.later = gen || later;
                f.now = if later { when.all.clone() } else { when.around(*e as usize) };
                if !f.now.is_empty() && !copies.contains(e) {
                    self.marks_of(f, *i, x);
                }
            }
            for s in ss {
                f.later = gen;
                f.now = when.around(*s as usize);
                if !f.now.is_empty() {
                    self.marks_in(f, *i, unsafe { &**s });
                }
            }
        }
    }

    /// A generator goes on whenever somebody asks for its next value.
    fn runs_later(&self, e: &TE) -> bool {
        match &e.k {
            TX::Call(j, _) | TX::CallItem(j, ..) => self.c.insts[*j as usize].is_gen,
            TX::CallVirt(v, _) => self.c.virts[*v as usize].impls.iter().any(|x| self.c.insts[x.1 as usize].is_gen),
            _ => false,
        }
    }

    /// `for row in TABLE: ...` and later `for row in LOG: row.append(1)`: one variable, but the second loop has nothing to do with TABLE. A variable that gets a value and keeps it to the
    /// end of the block has this value wherever the block reads it.
    fn find_defs(&mut self, f: &mut Flows, parts: &[(InstId, Vec<*const TE>, Vec<*const TS>)]) {
        use order::Var;
        let c = &*self.c;
        let by_stmt = |s: &TS| given_by(c, s);
        let by_expr = |e: &TE| given_in(c, e);
        // how often each variable gets a value, and in which functions
        let mut often: HashMap<(InstId, Var), u32> = HashMap::new();
        let mut homes: HashMap<u32, HashSet<InstId>> = HashMap::new();
        for (i, es, ss) in parts {
            // SAFETY: the pointers refer into the bodies of functions, which stay as they are
            for x in es.iter().filter_map(|e| by_expr(unsafe { &**e })).chain(ss.iter().flat_map(|s| by_stmt(unsafe { &**s }))) {
                *often.entry((*i, x)).or_default() += 1;
                if let Var::G(g) = x {
                    homes.entry(g).or_default().insert(*i);
                }
            }
        }
        for (i, es, ss) in parts {
            let body = &c.insts[*i as usize].body;
            // only references: a struct could change in part
            let good = |x: Var| {
                let t = match x {
                    Var::L(l) => {
                        let Some(l) = body.locals.get(l as usize) else { return false };
                        if !matches!(l.store, Store::Plain) {
                            return false;
                        }
                        l.ty
                    }
                    Var::G(g) => {
                        // (a function that calls itself, or the same generator once more, may give it another value in between)
                        if homes.get(&g).is_none_or(|v| v.len() != 1) || !c.inits.contains(i) {
                            return false;
                        }
                        c.globals[g as usize].ty
                    }
                };
                let t = c.t.sh(t);
                let t = if let TyK::Opt(x) = *c.t.k(t) { c.t.sh(x) } else { t };
                often.get(&(*i, x)).is_some_and(|n| *n > 1) && (matches!(c.t.k(t), TyK::List(_) | TyK::Dict(..) | TyK::Set(_)) || c.adt(t).is_some() && c.kind_of(t) == Some(ClassKind::Class))
            };
            let mut bind = |s: &TS, x: Var, scope: &[TS]| {
                let kept = std::cell::Cell::new(true);
                let mut reads: Vec<usize> = vec![];
                walk::deep(scope, &mut |e| {
                    if by_expr(e) == Some(x) {
                        kept.set(false);
                    }
                    if matches!((&e.k, x), (TX::Local(l), Var::L(v)) if *l == v) || matches!((&e.k, x), (TX::Global { id, .. }, Var::G(v)) if *id == v) {
                        reads.push(e as *const TE as usize);
                    }
                }, &mut |s| if by_stmt(s).contains(&x) { kept.set(false) });
                if kept.get() && !reads.is_empty() {
                    let n = Node::Def(s as *const TS as usize, x);
                    f.defs.insert(n);
                    f.reads.extend(reads.into_iter().map(|r| (r, n)));
                }
            };
            let mut blocks: Vec<&[TS]> = vec![&body.stmts];
            for s in ss {
                blocks.extend(order::parts_of(unsafe { &**s }).1);
            }
            for e in es {
                blocks.extend(order::kids_of(unsafe { &**e }).1);
            }
            for b in blocks {
                for (k, s) in b.iter().enumerate() {
                    match &s.k {
                        SX::Set(p, _) => {
                            let x = match &p.k {
                                TX::Local(l) => Var::L(*l),
                                TX::Global { id, .. } => Var::G(*id),
                                _ => continue,
                            };
                            if good(x) {
                                bind(s, x, &b[k + 1..]);
                            }
                        }
                        SX::For(srcs, body, _) => srcs.iter().flat_map(|x| &x.vars).filter(|l| **l != u32::MAX && good(Var::L(**l))).for_each(|l| bind(s, Var::L(*l), body)),
                        _ => {}
                    }
                }
            }
        }
    }

    /// Can a value of this type be, or lead to, an object that is followed?
    fn matters(&mut self, f: &mut Flows, t: Ty) -> bool {
        let t = self.c.t.sh(t);
        if let Some(b) = f.matters.get(&t) {
            return *b;
        }
        let b = self.mutable(t) && f.wanted.iter().any(|w| self.may_be_in(Some(*w), t));
        f.matters.insert(t, b);
        b
    }
    /// Does this expression itself move something that is followed? (flow_of)
    fn moves(&mut self, f: &mut Flows, e: &TE) -> bool {
        match &e.k {
            TX::ItemFn(..) | TX::ItemFnLater(..) | TX::MakeItem(..) => true,
            TX::Walrus(..) | TX::WalrusGlobal(..) => self.matters(f, e.ty),
            TX::Call(..) | TX::New(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallFn(..) | TX::CallExtern(..) | TX::Op(..) | TX::Cmp(..) | TX::Set(_) | TX::Dict(_) | TX::Index(..) | TX::FStr(_) => {
                self.matters(f, e.ty) || order::kids_of(e).0.into_iter().any(|x| self.matters(f, x.ty))
            }
            _ => false,
        }
    }
    /// The same for a statement (flow_in)
    fn moves_in(&mut self, f: &mut Flows, s: &TS) -> bool {
        match &s.k {
            SX::Set(..) | SX::Aug(..) | SX::For(..) | SX::Return(Some(_)) | SX::Yield(_) | SX::Raise(Some(_)) => order::parts_of(s).0.into_iter().any(|x| self.matters(f, x.ty)),
            SX::Try { .. } => true,
            _ => false,
        }
    }

    // ---------------------------------------------------------------- types

    /// The objects that a value of type `t` may consist of when nobody knows how it was made, one for each type
    fn made(&mut self, f: &mut Flows, b: Birth, t: Ty) -> Objs {
        let t = self.c.t.sh(t);
        if !f.makes.contains_key(&t) {
            let v = if !self.mutable(t) { vec![] } else {
                match self.reach_types(t) {
                    None => vec![None],
                    Some(v) => {
                        let v: Vec<Ty> = v.into_iter().filter(|t| self.matters(f, *t) && !matches!(self.c.t.k(*t), TyK::Opt(_) | TyK::Tuple(_))).collect();
                        let v: BTreeSet<Ty> = v.into_iter().map(|t| self.top_class(t)).collect();
                        v.into_iter().map(Some).collect()
                    }
                }
            };
            f.makes.insert(t, v);
        }
        f.makes[&t].clone().into_iter().map(|t| f.obj(b, t)).collect()
    }
    /// One object stands for all classes with a common base: they reach one another through its fields, and a program with thirty of them has thirty times as much to do otherwise.
    fn top_class(&mut self, t: Ty) -> Ty {
        // (a trait may stand beside the base)
        if self.c.adt(t).is_none() || self.c.class_insts.iter().any(|c| !c.traits.is_empty()) {
            return t;
        }
        let mut t = t;
        for _ in 0..100 {
            let Ok(i) = self.c.class_inst(t) else { break };
            let Some(up) = self.c.class_insts[i].parent else { break };
            t = self.c.t.sh(up);
        }
        t
    }
    /// The object that this expression makes itself, when it has a type of its own; what lies in it is known.
    fn just(&mut self, f: &mut Flows, b: Birth, t: Ty) -> Objs {
        let t = self.c.t.sh(t);
        if !self.matters(f, t) || matches!(self.c.t.k(t), TyK::Opt(_) | TyK::Tuple(_)) { Objs::default() } else { Objs::from_iter([f.obj(b, Some(t))]) }
    }
    /// Those of `v` that a value of type `t` can be, or lead to
    fn only(&mut self, f: &mut Flows, v: &Objs, t: Ty) -> Objs {
        let t = self.c.t.sh(t);
        let (mut n, mut m) = f.fits.remove(&t).unwrap_or_default();
        if (n as usize) < f.info.len() {
            let good = self.matters(f, t);
            while (n as usize) < f.info.len() {
                let o = f.info[n as usize].1;
                if good && self.leads_to(f, t, o) {
                    m.put(n);
                }
                n += 1;
            }
        }
        let r = v.and(&m);
        f.fits.insert(t, (n, m));
        r
    }
    /// Those of `v` that are a value of type `t` themselves; None: all
    fn themselves(&mut self, f: &mut Flows, v: &Objs, t: Option<Ty>) -> Objs {
        let t = t.map(|t| self.c.t.sh(t));
        let (mut n, mut m) = f.same.remove(&t).unwrap_or_default();
        if (n as usize) < f.info.len() {
            while (n as usize) < f.info.len() {
                let o = f.info[n as usize].1;
                if self.is_same(f, o, t) {
                    m.put(n);
                }
                n += 1;
            }
        }
        let r = v.and(&m);
        f.same.insert(t, (n, m));
        r
    }
    /// Can a value of type `t` be an object of type `o`, or lead to one? The same as may_be_in(), for many questions about few types.
    fn leads_to(&mut self, f: &mut Flows, t: Ty, o: Option<Ty>) -> bool {
        if let Some(b) = f.fits_type.get(&(o, t)) {
            return *b;
        }
        if !f.reach.contains_key(&t) {
            let v = self.reach_types(t);
            f.reach.insert(t, v);
        }
        let b = match (o, &f.reach[&t]) {
            (None, _) | (_, None) => true,
            (Some(o), Some(v)) if v.contains(&o) => true,
            // (a class may stand for one that is above or below it)
            (Some(o), Some(_)) if self.c.adt(o).is_none() => false,
            (_, Some(v)) => {
                let v: Vec<Ty> = v.iter().copied().filter(|x| self.c.adt(*x).is_some()).collect();
                v.into_iter().any(|x| self.is_same(f, o, Some(x)))
            }
        };
        f.fits_type.insert((o, t), b);
        b
    }
    fn is_same(&mut self, f: &mut Flows, o: Option<Ty>, t: Option<Ty>) -> bool {
        if let Some(b) = f.same_type.get(&(o, t)) {
            return *b;
        }
        let b = self.is_one(o, t);
        f.same_type.insert((o, t), b);
        b
    }
    /// The types of what lies in a container; None: that depends
    fn elements(&mut self, t: Ty) -> Option<Vec<Ty>> {
        let t = self.c.t.sh(t);
        match self.c.t.k(t).clone() {
            TyK::List(x) | TyK::Set(x) => Some(vec![x]),
            TyK::Dict(k, v) => Some(vec![k, v]),
            TyK::Opt(x) => self.elements(x),
            _ => None,
        }
    }
    /// The same for a copy of an object: the types of its fields, also those that only a subclass has
    fn fields(&mut self, t: Ty) -> Option<Vec<Ty>> {
        let t = self.c.t.sh(t);
        if let TyK::Opt(x) = *self.c.t.k(t) {
            return self.fields(x);
        }
        if self.c.adt(t).is_none() {
            return self.elements(t);
        }
        let mut v = vec![];
        for u in self.c.class_insts.iter().map(|c| c.ty).collect::<Vec<_>>() {
            if self.c.is_sub(u, t).unwrap_or(true) {
                let i = self.c.class_inst(u).ok()?;
                v.extend(self.c.class_insts[i].fields.iter().map(|x| x.ty));
                v.extend(self.c.class_insts[i].variants.iter().flat_map(|x| x.1.iter().map(|x| x.1)));
            }
        }
        Some(v)
    }
    fn only_of(&mut self, f: &mut Flows, v: &Objs, ts: &[Ty]) -> Objs {
        let mut r = Objs::default();
        for t in ts {
            r.join(&self.only(f, v, *t));
        }
        r
    }
    /// Can an object of type `m` be one of type `t` itself?
    fn is_one(&mut self, m: Option<Ty>, t: Option<Ty>) -> bool {
        let (Some(m), Some(t)) = (m, t) else { return true };
        let (m, mut t) = (self.c.t.sh(m), self.c.t.sh(t));
        while let TyK::Opt(x) = *self.c.t.k(t) {
            t = self.c.t.sh(x);
        }
        m == t || self.c.adt(m).is_some() && self.c.adt(t).is_some() && (self.c.is_sub(m, t).unwrap_or(true) || self.c.is_sub(t, m).unwrap_or(true))
    }

    // ---------------------------------------------------------------- values

    /// All objects that the value of `e` is or leads to
    fn value(&mut self, f: &mut Flows, i: InstId, e: &TE) -> Objs {
        if !self.matters(f, e.ty) {
            return Objs::default();
        }
        let at = e as *const TE as usize;
        if let Some(v) = f.memo.get(&at) {
            return v.clone();
        }
        let mut v = self.value_of(f, i, e);
        if !matches!(e.k, TX::Local(_) | TX::Global { .. } | TX::Walrus(..) | TX::WalrusGlobal(..) | TX::SelfItem | TX::Block(..)) {
            // (a list that is made here may have been filled since: `run([])`)
            v = f.closed(v, false);
        }
        f.memo.insert(at, v.clone());
        v
    }
    fn values(&mut self, f: &mut Flows, i: InstId, v: &[&TE]) -> Vec<Objs> {
        v.iter().map(|x| self.value(f, i, x)).collect()
    }
    fn value_of(&mut self, f: &mut Flows, i: InstId, e: &TE) -> Objs {
        let at = e as *const TE as usize;
        let made = Birth::Made(at, i);
        match &e.k {
            TX::Local(l) | TX::Walrus(l, _) => f.read(f.reads.get(&at).copied().unwrap_or(Node::L(i, *l))),
            TX::Global { id, .. } | TX::WalrusGlobal(id, _) => f.read(f.reads.get(&at).copied().unwrap_or(Node::G(*id))),
            TX::SelfItem => self.c.insts[i as usize].item.map(|it| f.read(Node::Item(it))).unwrap_or_default(),
            TX::Block(_, r) => self.value(f, i, r),
            // copies in memory of their own
            TX::Spawn(_) | TX::Op("task.join" | "deep.copy" | "chan.recv" | "chan.try", _) => self.made(f, made, e.ty),
            TX::New(j, a, d) => {
                let mut v = self.fresh(f, i, e, d);
                match j {
                    Some(j) => {
                        let mut args = vec![v.clone()];
                        args.extend(self.values(f, i, &a.iter().collect::<Vec<_>>()));
                        v.join(&self.result(f, *j, &args, true, e, made));
                    }
                    None => a.iter().for_each(|x| {
                        v.join(&self.value(f, i, x));
                    }),
                }
                v
            }
            TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) => {
                let (js, a) = self.called(e);
                let args = self.values(f, i, &a);
                let mut v = Objs::default();
                for j in js {
                    v.join(&self.result(f, j, &args, false, e, made));
                }
                v
            }
            TX::Op("list.ptr", a) => self.value(f, i, &a[0]),
            TX::CallFn(..) => {
                let mut v = self.only(f, &f.read(Node::Top), e.ty);
                v.join(&self.made(f, made, e.ty));
                v
            }
            _ => {
                let mut kids: Vec<*const TE> = vec![];
                walk::walk_expr(e, &mut |x| kids.push(x), &mut |_| {});
                let mut v = Objs::default();
                for k in kids {
                    // SAFETY: the pointers refer into `e`
                    v.join(&self.value(f, i, unsafe { &*k }));
                }
                match &e.k {
                    // new containers with these elements
                    TX::List(_) | TX::Set(_) | TX::Dict(_) | TX::Slice(..) | TX::Bin(..) => {
                        if let Some(ts) = self.elements(e.ty) {
                            v = self.only_of(f, &v, &ts);
                            v.join(&self.just(f, made, e.ty));
                            return v;
                        }
                    }
                    // these hand on what is there already
                    TX::Field(..) | TX::Index(..) | TX::TupleGet(..) | TX::Unwrap(..) | TX::Cast(..) | TX::Some(_) | TX::Cond(..) | TX::Coalesce(..) | TX::And(..) | TX::Or(..) | TX::VariantField(..)
                    | TX::Tuple(_) | TX::EnvGet(..) | TX::Op("local.checked" | "generator.part", _) => return self.only(f, &v, e.ty),
                    TX::Op("clone", _) => {
                        if let Some(ts) = self.fields(e.ty) {
                            v = self.only_of(f, &v, &ts);
                            v.join(&self.just(f, made, e.ty));
                            return v;
                        }
                    }
                    // `sorted(rows)`: a new container with old elements
                    TX::Op(n, _) if self.makes_copy(e) && (regions::only_reads(n) || n.starts_with("list.") || n.starts_with("dict.") || n.starts_with("set.")) => {
                        if let Some(ts) = self.elements(e.ty) {
                            v = self.only_of(f, &v, &ts);
                            v.join(&self.made(f, made, e.ty));
                            return v;
                        }
                    }
                    _ => {}
                }
                // anything else: one of its parts, or something new
                v = self.only(f, &v, e.ty);
                v.join(&self.made(f, made, e.ty));
                v
            }
        }
    }
    /// The functions that a call may reach, and all arguments, the receiver first
    fn called<'t>(&self, e: &'t TE) -> (Vec<InstId>, Vec<&'t TE>) {
        match &e.k {
            TX::Call(j, a) => (vec![*j], a.iter().collect()),
            TX::CallItem(j, env, a) => (vec![*j], if self.c.insts[*j as usize].item.is_none() { std::iter::once(&**env).chain(a).collect() } else { a.iter().collect() }),
            TX::CallVirt(v, a) => (self.c.virts[*v as usize].impls.iter().map(|x| x.1).collect(), a.iter().collect()),
            _ => (vec![], vec![]),
        }
    }
    /// The object that a constructor gets, with the values that its fields have before
    fn fresh(&mut self, f: &mut Flows, i: InstId, e: &TE, d: &[(u32, TE)]) -> Objs {
        let mut v = self.just(f, Birth::Made(e as *const TE as usize, i), e.ty);
        d.iter().for_each(|x| {
            v.join(&self.value(f, i, &x.1));
        });
        f.closed(v, false)
    }

    /// What an object that function `j` knows is for the caller: goes into `out`.
    fn for_caller(&mut self, f: &mut Flows, j: InstId, o: u32, args: &[Objs], made: Birth, out: &mut Objs) {
        let (b, t) = f.info[o as usize];
        match b {
            Birth::Param(x, k) if x == j => match args.get(k) {
                Some(v) => {
                    out.join(&self.themselves(f, v, t));
                }
                // (a parameter without an argument: it could be any of them)
                None => args.iter().for_each(|v| {
                    out.join(v);
                }),
            },
            Birth::Made(_, x) if x == j && !f.known.has(o) => {
                out.put(f.obj(made, t));
            }
            _ => {
                out.put(o);
            }
        }
    }

    /// What function `j` gives back, or the object that it fills
    fn result(&mut self, f: &mut Flows, j: InstId, args: &[Objs], object: bool, e: &TE, made: Birth) -> Objs {
        let out = if object { self.c.insts[j as usize].body.params.first().map(|l| Node::L(j, *l)) } else { Some(Node::Ret(j)) };
        let from = out.map(|n| f.read(n)).unwrap_or_default();
        let mut v = Objs::default();
        if from.is_empty() || self.c.insts[j as usize].is_gen {
            v = self.made(f, made, e.ty);
        }
        for o in from.iter() {
            let mut x = Objs::default();
            self.for_caller(f, j, o, args, made, &mut x);
            if matches!(f.info[o as usize].0, Birth::Made(..)) {
                f.kin_later.extend(x.iter().filter(|x| *x != o).map(|x| (o, x)));
            }
            v.join(&x);
        }
        let v = f.closed(v, false);
        self.only(f, &v, e.ty)
    }

    // ---------------------------------------------------------------- what moves

    /// Puts the objects `v` into each of the objects `to`, as far as they can hold them.
    fn put(&mut self, f: &mut Flows, to: &Objs, v: &Objs) {
        if v.is_empty() {
            return;
        }
        let mut parts: HashMap<Option<Ty>, Objs> = HashMap::new();
        for o in to.iter() {
            let t = f.info[o as usize].1;
            if !parts.contains_key(&t) {
                let x = match t {
                    None => v.clone(),
                    Some(t) => {
                        let ts = self.elements(t).unwrap_or_else(|| vec![t]);
                        self.only_of(f, v, &ts)
                    }
                };
                parts.insert(t, x);
            }
            f.fill(o, &parts[&t]);
        }
    }
    /// Stores the objects `v` into the place `p`.
    fn keep_in(&mut self, f: &mut Flows, i: InstId, p: &TE, v: &Objs) {
        if v.is_empty() {
            return;
        }
        match order::home(self.c, p) {
            order::Home::Var(order::Var::L(l)) => f.add(Node::L(i, l), v),
            order::Home::Var(order::Var::G(g)) => f.add(Node::G(g), v),
            order::Home::Object(_, b) => {
                let to = self.value(f, i, b);
                let to = self.themselves(f, &to, Some(b.ty));
                self.put(f, &to, v);
            }
            order::Home::Own => {}
            order::Home::Unknown => {
                f.add(Node::Top, v);
                let to = self.value(f, i, p);
                self.put(f, &to, v);
            }
        }
    }
    fn both_ways(&mut self, f: &mut Flows, i: InstId, l: LocalId, item: u32, t: Ty) {
        if self.matters(f, t) {
            let v = self.only(f, &f.read(Node::Item(item)), t);
            f.add(Node::L(i, l), &v);
            let v = f.read(Node::L(i, l));
            f.add(Node::Item(item), &v);
        }
    }

    /// What a statement moves
    fn flow_in(&mut self, f: &mut Flows, i: InstId, s: &TS) {
        match &s.k {
            SX::Set(p, v) => {
                let v = self.value(f, i, v);
                self.keep_in(f, i, p, &v);
                if let Some(x) = order::root_of(self.c, p) {
                    f.define(s, x, &v);
                }
            }
            SX::Aug(p, _, v) => {
                // `rows += more`: the variable stays what it is, or the elements go into the list
                let v = self.value(f, i, v);
                self.keep_in(f, i, p, &v);
                let to = self.value(f, i, p);
                let to = self.themselves(f, &to, Some(p.ty));
                self.put(f, &to, &v);
            }
            SX::For(srcs, ..) => {
                for x in srcs {
                    let mut from = Objs::default();
                    for e in &x.e {
                        from.join(&self.value(f, i, e));
                    }
                    for v in x.vars.iter().filter(|v| **v != u32::MAX) {
                        let t = self.c.insts[i as usize].body.locals[*v as usize].ty;
                        let v2 = self.only(f, &from, t);
                        f.add(Node::L(i, *v), &v2);
                        f.define(s, order::Var::L(*v), &v2);
                    }
                }
            }
            SX::Return(Some(e)) | SX::Yield(e) => {
                let v = self.value(f, i, e);
                f.add(Node::Ret(i), &v);
            }
            // whoever catches it, anywhere
            SX::Raise(Some(e)) => self.to_top(f, i, e),
            SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|l| {
                let t = self.c.insts[i as usize].body.locals[l as usize].ty;
                let v = self.only(f, &f.read(Node::Top), t);
                f.add(Node::L(i, l), &v);
            }),
            _ => {}
        }
    }

    fn to_top(&mut self, f: &mut Flows, i: InstId, e: &TE) {
        let v = self.value(f, i, e);
        f.add(Node::Top, &v);
    }

    /// What an expression itself moves, not what its parts do
    fn flow_of(&mut self, f: &mut Flows, i: InstId, e: &TE) {
        let made = Birth::Made(e as *const TE as usize, i);
        match &e.k {
            TX::Walrus(l, v) => {
                let v = self.value(f, i, v);
                f.add(Node::L(i, *l), &v);
            }
            TX::WalrusGlobal(g, v) => {
                let v = self.value(f, i, v);
                f.add(Node::G(*g), &v);
            }
            TX::New(j, a, d) => {
                let this = self.fresh(f, i, e, d);
                let own = self.just(f, made, e.ty);
                // what the fields have before
                self.put(f, &own, &this);
                match j {
                    Some(j) => {
                        let mut args = vec![this];
                        args.extend(self.values(f, i, &a.iter().collect::<Vec<_>>()));
                        self.arguments(f, i, *j, &args, None, made);
                    }
                    None => {
                        for x in a {
                            let v = self.value(f, i, x);
                            self.put(f, &own, &v);
                        }
                    }
                }
            }
            TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) => {
                let (js, a) = self.called(e);
                let args = self.values(f, i, &a);
                for j in js {
                    self.arguments(f, i, j, &args, a.first().copied(), made);
                }
            }
            // whoever calls a function value: its arguments, its result and what it shares belong to anybody
            TX::ItemFn(x, j) => {
                self.to_top(f, i, x);
                let mut v = f.read(Node::Ret(*j));
                if let Some(it) = self.c.insts[*j as usize].item {
                    v.join(&f.read(Node::Item(it)));
                }
                f.add(Node::Top, &v);
                for l in self.c.insts[*j as usize].body.params.clone() {
                    let t = self.c.insts[*j as usize].body.locals[l as usize].ty;
                    let v = self.only(f, &f.read(Node::Top), t);
                    f.add(Node::L(*j, l), &v);
                }
            }
            TX::ItemFnLater(x, _) => self.to_top(f, i, x),
            TX::CallFn(x, a) => std::iter::once(&**x).chain(a).for_each(|x| self.to_top(f, i, x)),
            // (a C function keeps nothing, but it may put a part of one argument into another one)
            TX::CallExtern(_, a) => {
                // (it may put objects into objects; at an address there are only numbers)
                let b: Vec<&TE> = a.iter().filter(|x| !matches!(self.c.t.k(x.ty), TyK::Ptr)).collect();
                self.each_other(f, i, &b);
                for x in a {
                    if !self.functions_in(x.ty).is_empty() {
                        self.to_top(f, i, x);
                    }
                }
            }
            TX::MakeItem(it, a) => {
                for x in a {
                    let v = self.value(f, i, x);
                    f.add(Node::Item(*it), &v);
                    // a shared variable: the nested function may have given it another value
                    if let TX::Local(l) = &x.k {
                        self.both_ways(f, i, *l, *it, x.ty);
                    }
                }
            }
            TX::Op(n, a) => {
                // an exception goes to whoever catches it
                if matches!(*n, "raise" | "iter.throw") {
                    a.iter().for_each(|x| self.to_top(f, i, x));
                }
                // an operation that changes something may put its other arguments into the first one
                if CHANGES_FIRST.contains(n) {
                    let mut v = Objs::default();
                    for x in &a[1..] {
                        v.join(&self.value(f, i, x));
                    }
                    if !v.is_empty() {
                        let to = self.value(f, i, &a[0]);
                        let to = self.themselves(f, &to, Some(a[0].ty));
                        self.put(f, &to, &v);
                    }
                } else if !regions::only_reads(n) && !CHANGES_NOTHING.contains(n) {
                    self.each_other(f, i, &a.iter().collect::<Vec<_>>());
                }
                a.iter().for_each(|x| self.unseen(f, i, x, made));
            }
            TX::Cmp(_, a, b) => {
                self.unseen(f, i, a, made);
                self.unseen(f, i, b, made);
            }
            TX::Set(a) => a.iter().for_each(|x| self.unseen(f, i, x, made)),
            TX::Dict(a) => a.iter().for_each(|x| self.unseen(f, i, &x.0, made)),
            TX::Index(b, k) if matches!(self.c.t.k(b.ty), TyK::Dict(..)) => self.unseen(f, i, k, made),
            TX::FStr(p) => {
                for x in p {
                    if let FP::Val(v, ..) = x {
                        self.unseen(f, i, v, made);
                    }
                }
            }
            _ => {}
        }
    }
    /// Each argument may get the objects of the others.
    fn each_other(&mut self, f: &mut Flows, i: InstId, a: &[&TE]) {
        let v = self.values(f, i, a);
        for (k, to) in v.iter().enumerate() {
            let mut more = Objs::default();
            v.iter().enumerate().filter(|(m, _)| *m != k).for_each(|(_, x)| {
                more.join(x);
            });
            self.put(f, to, &more);
        }
    }

    /// Methods that showing, comparing or hashing a value runs get the value, or something in it.
    fn unseen(&mut self, f: &mut Flows, i: InstId, x: &TE, made: Birth) {
        if self.matters(f, x.ty) {
            let v = self.value(f, i, x);
            for j in self.hidden_calls(x.ty) {
                let n = self.c.insts[j as usize].body.params.len();
                self.arguments(f, i, j, &vec![v.clone(); n], Some(x), made);
            }
        }
    }

    /// What a call does with its arguments: the function puts one of them, or something new, into an object that another one leads to.
    fn arguments(&mut self, f: &mut Flows, i: InstId, j: InstId, args: &[Objs], receiver: Option<&TE>, made: Birth) {
        let params = self.c.insts[j as usize].body.params.clone();
        // (a generic call may have more arguments than the function has parameters)
        args.iter().skip(params.len()).for_each(|v| f.add(Node::Top, v));
        for (k, l) in params.iter().enumerate() {
            let t = self.c.insts[j as usize].body.locals[*l as usize].ty;
            for p in self.made(f, Birth::Param(j, k), t).iter() {
                f.read_objs.borrow_mut().put(p);
                let mut to = Objs::default();
                self.for_caller(f, j, p, args, made, &mut to);
                f.kin_later.extend(to.iter().filter(|x| *x != p).map(|x| (p, x)));
                if f.known.has(p) && f.stands_for[p as usize].join(&to) {
                    // somebody else may have the argument, and gets to know which one it is
                    f.any_stands = true;
                    f.news = true;
                    f.clock += 1;
                    f.filled[p as usize] = f.clock;
                }
                let more = f.inside[p as usize].clone();
                if !more.is_empty() {
                    let v = self.handed_on(f, j, &more, args, made);
                    self.put(f, &to, &v);
                }
            }
        }
        // a struct lies at the caller's: what the method has stored into it is there now
        if let (Some(l), Some(x), true) = (params.first(), receiver, self.self_by_ptr(j)) {
            let v = f.read(Node::L(j, *l));
            let v = self.handed_on(f, j, &v, args, made);
            let v = self.only(f, &v, x.ty);
            self.keep_in(f, i, x, &v);
        }
    }
    /// The objects `v` of function `j` for its caller, who may see them change from then on
    fn handed_on(&mut self, f: &mut Flows, j: InstId, v: &Objs, args: &[Objs], made: Birth) -> Objs {
        let mut out = Objs::default();
        for o in v.iter() {
            let mut x = Objs::default();
            self.for_caller(f, j, o, args, made, &mut x);
            if matches!(f.info[o as usize].0, Birth::Made(..)) {
                f.kin.extend(x.iter().filter(|x| *x != o).map(|x| (o, x)));
            }
            out.join(&x);
        }
        out
    }

    // ---------------------------------------------------------------- what changes

    /// An object of type `t` changes that is the value of `b`, or that `b` leads to.
    fn mark(&mut self, f: &mut Flows, i: InstId, b: &TE, t: Option<Ty>) {
        let ts = self.also_changed(t);
        if f.dry {
            for t in ts {
                f.changed.entry(t).or_default().extend(&f.now);
            }
            return;
        }
        let v = self.value(f, i, b);
        for t in ts {
            for o in self.themselves(f, &v, t).iter() {
                let to = if f.later { &mut f.marks_later } else { &mut f.marks };
                to.entry(o).or_default().extend(&f.now);
            }
        }
    }
    /// Something is stored into the place `p`, or the struct there changes.
    fn mark_store(&mut self, f: &mut Flows, i: InstId, p: &TE) {
        match order::home(self.c, p) {
            order::Home::Object(_, b) => self.mark(f, i, b, Some(b.ty)),
            // (a variable: `when` looks after those of modules)
            order::Home::Var(_) | order::Home::Own => {}
            order::Home::Unknown => self.mark(f, i, p, None),
        }
    }
    /// What a function changes in its arguments
    fn mark_call(&mut self, f: &mut Flows, i: InstId, j: InstId, args: &[&TE], env: Option<&TE>, first: usize) {
        let s = self.summary(j);
        if s.mutates.is_empty() {
            return;
        }
        let by_ptr = first == 0 && self.self_by_ptr(j);
        for (t, bits) in &s.mutates {
            // the numbers of the struct that the method belongs to, and nothing that they lead to: mark_store() below
            if by_ptr && t.is_none() && *bits == own_bit(0) {
                continue;
            }
            for (k, x) in args.iter().enumerate() {
                if bits & (own_bit(k + first) | reach_bit(k + first)) != 0 {
                    self.mark(f, i, x, *t);
                }
            }
            if let (Some(e), true) = (env, bits & ENV != 0) {
                self.mark(f, i, e, *t);
            }
        }
        if let (Some(x), true) = (args.first(), by_ptr && s.all() & own_bit(0) != 0) {
            self.mark_store(f, i, x);
        }
    }
    fn marks_in(&mut self, f: &mut Flows, i: InstId, s: &TS) {
        match &s.k {
            SX::Set(p, _) => self.mark_store(f, i, p),
            SX::Aug(p, ..) => {
                self.mark_store(f, i, p);
                self.mark(f, i, p, Some(p.ty));
            }
            SX::For(srcs, ..) => srcs.iter().filter(|x| matches!(x.kind, Src::Iter | Src::File)).flat_map(|x| &x.e).for_each(|e| self.mark(f, i, e, Some(e.ty))),
            _ => {}
        }
    }
    fn marks_of(&mut self, f: &mut Flows, i: InstId, e: &TE) {
        let mut hidden: Vec<&TE> = vec![];
        match &e.k {
            TX::Call(j, a) => self.mark_call(f, i, *j, &a.iter().collect::<Vec<_>>(), None, 0),
            TX::New(Some(j), a, _) => self.mark_call(f, i, *j, &a.iter().collect::<Vec<_>>(), None, 1),
            TX::CallItem(j, env, a) => {
                if self.c.insts[*j as usize].item.is_none() {
                    let v: Vec<&TE> = std::iter::once(&**env).chain(a).collect();
                    self.mark_call(f, i, *j, &v, None, 0);
                } else {
                    self.mark_call(f, i, *j, &a.iter().collect::<Vec<_>>(), Some(env), 0);
                }
            }
            TX::CallVirt(v, a) => {
                let v: Vec<InstId> = self.c.virts[*v as usize].impls.iter().map(|x| x.1).collect();
                v.into_iter().for_each(|j| self.mark_call(f, i, j, &a.iter().collect::<Vec<_>>(), None, 0));
            }
            // it may be any function that is used as a value: its parameters get whatever Top has, and so do these arguments
            TX::CallFn(..) => {}
            TX::CallExtern(k, a) => {
                for (n, x) in a.iter().enumerate() {
                    let l = behind(x).unwrap_or(x);
                    if self.mutable(l.ty) && self.c.c_changes(*k, n) {
                        let ty = self.written_by_c(l.ty).1;
                        self.mark(f, i, l, ty);
                    }
                }
            }
            TX::Op("field.del" | "name.del", a) => self.mark_store(f, i, &a[0]),
            TX::Op(n, a) => {
                if CHANGES_FIRST.contains(n) {
                    self.mark(f, i, &a[0], Some(a[0].ty));
                } else if !regions::only_reads(n) && !CHANGES_NOTHING.contains(n) && !["gpu.", "par.", "py.", "cores."].iter().any(|p| n.starts_with(p)) {
                    a.iter().for_each(|x| self.mark(f, i, x, Some(x.ty)));
                }
                hidden.extend(a);
            }
            TX::Cmp(_, a, b) => hidden.extend([&**a, &**b]),
            TX::Set(a) => hidden.extend(a),
            TX::Dict(a) => hidden.extend(a.iter().map(|x| &x.0)),
            TX::Index(b, k) if matches!(self.c.t.k(b.ty), TyK::Dict(..)) => hidden.extend([&**b, &**k]),
            TX::FStr(p) => hidden.extend(p.iter().filter_map(|x| if let FP::Val(v, ..) = x { Some(v) } else { None })),
            _ => {}
        }
        for x in hidden {
            if self.mutable(x.ty) {
                for j in self.hidden_calls(x.ty) {
                    for (t, bits) in self.summary(j).mutates {
                        if bits & !(SHARED | ENV) != 0 {
                            self.mark(f, i, x, t);
                        }
                    }
                }
            }
        }
    }
}
