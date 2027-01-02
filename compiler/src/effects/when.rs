//! What does the main thread do to a global variable while a task may be running? A task reads constants: `N = 5` at the top of the program is one, but not for a task that has
//! started before this line; `CONF.resize(3, 4)` changes a struct where it lies, and that is fine as long as no task exists.
//!
//! The program is walked through in its order, with the tasks that may have started so far: the code of the modules, and every function where it is called. Of two branches both
//! count, a loop goes round until nothing new appears, and a function that is called again with more tasks around is walked through again. Tasks are never taken away: whether one
//! has ended is not asked. That is why the answer may be "while it is running" for a program that waits for its tasks, and never the other way round.
use super::order::{changed_by, home, kids_of, parts_of, Home, Var};
use super::*;

type Tasks = BTreeSet<InstId>;

#[derive(Default)]
pub(super) struct When {
    /// Global variables that are assigned or deleted, and structs in them that are changed where they lie, with the tasks that may be running then
    pub assigned: HashMap<u32, Tasks>,
    pub in_place: HashMap<u32, Tasks>,
    /// Tasks around a function when it starts, and those that it starts itself, or a function that it calls
    seen: HashMap<InstId, (Tasks, Tasks)>,
    /// The same for the functions that the walk is in now
    open: Vec<Tasks>,
    /// Functions that are used as values, each with its type: those of the same type may run where a function value is called
    values: Vec<(Ty, InstId)>,
    /// Methods that change the struct they belong to
    pub changers: HashSet<InstId>,
    news: bool,
    /// Functions that this round has gone through: each round goes through all of them once more, because of functions that call themselves
    round: HashSet<InstId>,
    /// Every statement and expression that the walk came to, by its address, with the tasks that may be running behind it
    at: HashMap<usize, Tasks>,
    /// All tasks of the program
    pub all: Tasks,
}
impl When {
    fn note(&mut self, at: usize, now: &Tasks) {
        let e = self.at.entry(at).or_default();
        if !now.is_subset(e) {
            e.extend(now);
        }
    }
    /// The tasks that may be running at this statement or expression. One that the walk never came to runs at any time.
    pub fn around(&self, at: usize) -> Tasks {
        self.at.get(&at).unwrap_or(&self.all).clone()
    }
}

impl Fx<'_> {
    pub(super) fn when(&mut self, runs: &HashSet<InstId>) -> When {
        let mut w = When::default();
        let mut all: Vec<InstId> = runs.iter().copied().collect();
        all.sort();
        let mut starts: Vec<*const TE> = vec![];
        for i in &all {
            let mut v = vec![];
            let mut spawned: Vec<*const TE> = vec![];
            walk::deep(&self.c.insts[*i as usize].body.stmts, &mut |e| match &e.k {
                TX::ItemFn(_, j) => v.push((self.c.t.sh(e.ty), *j)),
                TX::Spawn(c) => spawned.push(&**c),
                _ => {}
            }, &mut |_| {});
            w.values.extend(v);
            starts.extend(spawned);
            if self.self_by_ptr(*i) && self.summary(*i).all() & own_bit(0) != 0 {
                w.changers.insert(*i);
            }
        }
        if starts.is_empty() {
            return w;
        }
        w.values.sort();
        w.values.dedup();
        for x in starts {
            // SAFETY: the pointers refer into the bodies of functions, which stay as they are
            let v = self.when_starts(&w, unsafe { &*x });
            w.all.extend(v);
        }
        // `cypra check` looks at a program without the call of its main()
        let mut roots: Vec<InstId> = all.iter().copied().filter(|i| self.c.insts[*i as usize].def.name == "main").collect();
        roots.extend(self.c.tests.iter().map(|t| t.1));
        // (it ends: each round but the last one adds a task to one of these sets)
        loop {
            w.news = false;
            w.round.clear();
            let mut now = Tasks::new();
            for i in self.c.inits.clone() {
                now = self.when_called(&mut w, i, &now);
            }
            for i in &roots {
                if !w.round.contains(i) {
                    now = self.when_called(&mut w, *i, &now);
                }
            }
            // At any time: a generator goes on, a thread of `threading` gets its turn, the runtime calls a function that the program has left for later. And the tasks run at the same time as
            // all others, also as another one of their own kind.
            let any: BTreeSet<InstId> = all.iter().copied().filter(|i| self.c.insts[*i as usize].is_gen).chain(w.values.iter().map(|x| x.1)).chain(w.all.iter().copied()).collect();
            for i in any {
                let tasks = w.all.clone();
                self.when_called(&mut w, i, &tasks);
            }
            if !w.news {
                break;
            }
        }
        w
    }

    /// Walks through a function with these tasks around; the result: the tasks that are around afterwards.
    fn when_called(&mut self, w: &mut When, i: InstId, now: &Tasks) -> Tasks {
        let e = w.seen.entry(i).or_default();
        let known = now.is_subset(&e.0);
        if !known || !w.round.contains(&i) {
            e.0.extend(now);
            let start = e.0.clone();
            w.news |= !known;
            w.round.insert(i);
            w.open.push(Tasks::new());
            let body: *const [TS] = &self.c.insts[i as usize].body.stmts[..];
            // SAFETY: the bodies of functions stay as they are while effects are looked at
            self.when_block(w, unsafe { &*body }, start);
            let started = w.open.pop().unwrap_or_default();
            let e = w.seen.entry(i).or_default();
            if !started.is_subset(&e.1) {
                e.1.extend(started);
                w.news = true;
            }
        }
        let started = w.seen[&i].1.clone();
        if let Some(x) = w.open.last_mut() {
            x.extend(&started);
        }
        now | &started
    }

    fn when_block(&mut self, w: &mut When, b: &[TS], mut now: Tasks) -> Tasks {
        for s in b {
            now = self.when_stmt(w, s, now);
        }
        now
    }

    /// What `spawn` starts
    fn when_starts(&self, w: &When, call: &TE) -> Vec<InstId> {
        match &call.k {
            TX::Call(j, _) | TX::CallItem(j, ..) => vec![*j],
            TX::CallVirt(v, _) => self.c.virts[*v as usize].impls.iter().map(|x| x.1).collect(),
            TX::CallFn(x, _) => self.values_like(w, x.ty),
            _ => w.values.iter().map(|x| x.1).collect(),
        }
    }
    /// The functions that a value of this type may be
    fn values_like(&self, w: &When, t: Ty) -> Vec<InstId> {
        let t = self.c.t.sh(t);
        w.values.iter().filter(|x| x.0 == t).map(|x| x.1).collect()
    }

    fn when_stmt(&mut self, w: &mut When, s: &TS, now: Tasks) -> Tasks {
        let now = self.when_parts(w, s, now);
        w.note(s as *const TS as usize, &now);
        now
    }
    fn when_parts(&mut self, w: &mut When, s: &TS, mut now: Tasks) -> Tasks {
        match &s.k {
            SX::Set(p, v) | SX::Aug(p, _, v) => {
                now = self.when_expr(w, v, now);
                if !matches!(p.k, TX::Global { .. }) {
                    now = self.when_expr(w, p, now);
                }
                if let Home::Var(Var::G(g)) = home(self.c, p) {
                    let whole = matches!(p.k, TX::Global { .. }) || matches!(&p.k, TX::Op("local.checked", a) if matches!(a[0].k, TX::Global { .. }));
                    self.when_changed(w, g, whole, &now);
                }
                now
            }
            SX::If(c, a, b) => {
                now = self.when_expr(w, c, now);
                let x = self.when_block(w, a, now.clone());
                let y = self.when_block(w, b, now);
                &x | &y
            }
            SX::While(..) | SX::For(..) | SX::ParFor { .. } => {
                // again and again, until no further task appears
                loop {
                    let (es, bs) = parts_of(s);
                    let mut after = now.clone();
                    for e in es {
                        after = self.when_expr(w, e, after);
                    }
                    for b in bs {
                        after = self.when_block(w, b, after);
                    }
                    if after.is_subset(&now) {
                        return now;
                    }
                    now = &now | &after;
                }
            }
            // one part after the other: more tasks than there are, never less
            _ => {
                let (es, bs) = parts_of(s);
                for e in es {
                    now = self.when_expr(w, e, now);
                }
                for b in bs {
                    now = self.when_block(w, b, now);
                }
                now
            }
        }
    }

    fn when_changed(&mut self, w: &mut When, g: u32, whole: bool, now: &Tasks) {
        if now.is_empty() {
            return;
        }
        let e = if whole { w.assigned.entry(g).or_default() } else { w.in_place.entry(g).or_default() };
        if !now.is_subset(e) {
            e.extend(now);
            w.news = true;
        }
    }

    fn when_expr(&mut self, w: &mut When, e: &TE, mut now: Tasks) -> Tasks {
        if let TX::Spawn(c) = &e.k {
            let (es, _) = kids_of(c);
            for x in es {
                now = self.when_expr(w, x, now);
            }
            let new = self.when_starts(w, c);
            if let Some(x) = w.open.last_mut() {
                x.extend(&new);
            }
            now.extend(new);
            w.note(e as *const TE as usize, &now);
            return now;
        }
        let (es, bs) = kids_of(e);
        // (the value of a block comes behind its statements)
        for b in bs {
            now = self.when_block(w, b, now);
        }
        for x in es {
            now = self.when_expr(w, x, now);
        }
        let calls: Vec<InstId> = match &e.k {
            TX::Call(j, _) | TX::CallItem(j, ..) | TX::New(Some(j), ..) => vec![*j],
            TX::CallVirt(v, _) => self.c.virts[*v as usize].impls.iter().map(|x| x.1).collect(),
            TX::CallFn(x, _) => self.values_like(w, x.ty),
            // what is called when the main program has ended meets no assignment of it
            TX::CallExtern(i, _) if self.c.externs[*i as usize].def.ext.as_ref().is_some_and(|x| x.at_exit) => vec![],
            // C and Python know the functions that they are given. They may keep them and call them later: this is the earliest moment.
            TX::Op("py.from", a) | TX::CallExtern(_, a) => {
                let types: BTreeSet<Ty> = a.iter().flat_map(|x| self.functions_in(x.ty)).collect();
                types.into_iter().flat_map(|t| self.values_like(w, t)).collect()
            }
            TX::WalrusGlobal(g, _) => {
                self.when_changed(w, *g, true, &now);
                vec![]
            }
            TX::Op("name.del", v) => {
                if let Home::Var(Var::G(g)) = home(self.c, &v[0]) {
                    self.when_changed(w, g, true, &now);
                }
                vec![]
            }
            // methods that showing, comparing or hashing runs
            TX::Op(..) | TX::Cmp(..) | TX::FStr(_) | TX::Set(_) | TX::Dict(_) | TX::Index(..) if !self.c.dunders.is_empty() => {
                let types: BTreeSet<Ty> = kids_of(e).0.into_iter().map(|x| x.ty).collect();
                types.into_iter().flat_map(|t| self.hidden_calls(t)).collect()
            }
            _ => vec![],
        };
        for j in calls {
            now = self.when_called(w, j, &now);
        }
        if let Some(Home::Var(Var::G(g))) = changed_by(self.c, &w.changers, e).map(|p| home(self.c, p)) {
            self.when_changed(w, g, false, &now);
        }
        w.note(e as *const TE as usize, &now);
        now
    }

    /// All global variables that a function and those behind it mention, also the constants
    pub(super) fn mentions(&mut self, i: InstId) -> HashSet<u32> {
        let (mut seen, mut todo, mut out): (HashSet<InstId>, Vec<InstId>, HashSet<u32>) = (HashSet::new(), vec![i], HashSet::new());
        while let Some(i) = todo.pop() {
            if !seen.insert(i) {
                continue;
            }
            let mut types: BTreeSet<Ty> = BTreeSet::new();
            walk::deep(&self.c.insts[i as usize].body.stmts, &mut |e| match &e.k {
                TX::Global { id, .. } => { out.insert(*id); }
                TX::CallFn(x, _) => { types.insert(self.c.t.sh(x.ty)); }
                _ => {}
            }, &mut |_| {});
            todo.extend(self.callees(i));
            if !types.is_empty() {
                // any function that is used as a value of this type
                self.c.insts.iter().for_each(|x| walk::deep(&x.body.stmts, &mut |e| if let TX::ItemFn(_, j) = &e.k { if types.contains(&self.c.t.sh(e.ty)) { todo.push(*j); } }, &mut |_| {}));
            }
        }
        out
    }
}
