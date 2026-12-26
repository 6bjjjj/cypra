//! Lists in fields, like `self.items = []`. The header of such a list can be a part of the object: self.items[i] then needs one load less, and a
//! new object one allocation less. It stays an ordinary list whose elements have memory of their own, so it can grow and be passed around.
//! One thing must not happen: that somebody still holds the list of a field while the field gets another one, which takes the place of the old one.
//! So a field qualifies when every list that is stored there was made for it, right in that statement, and
//! * nothing but variables and results of functions ever refers to its lists (whoever keeps such a list keeps the whole object), and
//! * the field gets them when the object is made, or while a single variable knows the object: `node = Node(); node.kids = [...]`,
//! * or also later, if its lists are never given to anybody at all, and neither the body of a loop over the list nor an expression with it can
//!   reach a statement that stores another one.
use super::*;
use std::cell::{Cell, RefCell};

#[derive(Clone, Copy, PartialEq)]
pub(super) enum When {
    /// By the expression that makes the object
    Created,
    /// At the top level of the constructor
    Constructor(InstId),
    /// Through a variable, the only one that knows the object
    Young,
    Later,
}
pub(super) struct Put {
    when: When,
    fresh: bool,
    place: *const TE,
}
impl Put {
    pub(super) const UNKNOWN: Put = Put { when: When::Later, fresh: false, place: std::ptr::null() };
}

/// Objects that nothing else knows: made on the spot, or returned by these functions
#[derive(Default)]
pub(super) struct Origin {
    pub bad: bool,
    from: Vec<InstId>,
}

/// What a piece of code can do, itself and through functions it calls: store new lists in the fields with these numbers
#[derive(Default)]
struct Acts {
    /// It runs code that is not known.
    all: bool,
    sets: HashSet<usize>,
    calls: Vec<InstId>,
}
/// The fields that get lists later on
struct Later {
    number: HashMap<(Ty, u32), usize>,
    places: HashMap<*const TE, usize>,
    acts: HashMap<InstId, Acts>,
}

/// An expression and everything in it, statements included
fn each(e: &TE, fe: &mut dyn FnMut(&TE), fs: &mut dyn FnMut(&TS)) {
    fe(e);
    let (mut kids, mut blocks): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
    stmts::walk_expr(e, &mut |x| kids.push(x), &mut |b| blocks.push(b));
    // SAFETY: the pointers refer into `e`
    blocks.into_iter().for_each(|b| stmts::deep(unsafe { &*b }, fe, fs));
    kids.into_iter().for_each(|k| each(unsafe { &*k }, fe, fs));
}

impl Gen<'_> {
    pub(super) fn put(&mut self, class: Ty, k: u32, place: &TE, when: When, fresh: bool) {
        if let Some(t) = self.field_owner(class, k) {
            self.sites.puts.entry((t, k)).or_default().push(Put { when, fresh, place });
        }
    }

    /// The expression that makes an object gives a field its first value.
    pub(super) fn put_first(&mut self, w: &Walk, class: Ty, k: u32, v: &TE, n: Option<Node>) {
        if n.is_some() {
            let fresh = self.made_here(w, v, n);
            self.put(class, k, v, When::Created, fresh);
        }
    }

    /// Does the expression make a new list that nothing else knows? `n` is the node of its value.
    pub(super) fn made_here(&self, w: &Walk, v: &TE, n: Option<Node>) -> bool {
        // `self.items = (new := [1, 2])`: a variable of the program knows it, too
        fn named(w: &Walk, v: &TE) -> bool {
            match &v.k {
                TX::Walrus(..) => true,
                TX::Block(_, r) => matches!(r.k, TX::Local(l) if !w.body.locals[l as usize].name.starts_with('$')) || named(w, r),
                TX::Cond(_, a, b) => named(w, a) || named(w, b),
                _ => false,
            }
        }
        if named(w, v) {
            return false;
        }
        if n.is_some_and(|n| self.sites.made.contains_key(&n)) {
            return true;
        }
        match &v.k {
            TX::List(_) | TX::Slice(..) | TX::Op("list.copy" | "repeat" | "list.zeroed" | "list.unset" | "str.split", _) => return true,
            TX::Cond(_, a, b) => return self.made_here(w, a, None) && self.made_here(w, b, None),
            _ => {}
        }
        // a comprehension: a variable of its own gets an empty list, grows, and is the value
        let TX::Block(b, r) = &v.k else { return false };
        let (TX::Local(l), Some(TS { k: SX::Set(p, first), .. })) = (&r.k, b.first()) else { return false };
        if !matches!(p.k, TX::Local(m) if m == *l) || !matches!(first.k, TX::List(_)) || w.body.locals[*l as usize].store != Store::Plain || w.body.params.contains(l) {
            return false;
        }
        let count = |b: &[TS]| {
            let (all, sets) = (Cell::new(0), Cell::new(0));
            stmts::deep(b, &mut |e| if matches!(e.k, TX::Local(m) | TX::Walrus(m, _) if m == *l) { all.set(all.get() + 1) },
                &mut |s| if matches!(&s.k, SX::Set(TE { k: TX::Local(m), .. }, _) if m == l) { sets.set(sets.get() + 1) });
            (all.get(), sets.get())
        };
        let ((all, _), (here, sets)) = (count(&w.body.stmts), count(b));
        sets == 1 && all == here + 1
    }

    /// Before a statement: which objects does it make known to others, and which of their fields does it read?
    pub(super) fn grow_up(&self, w: &mut Walk, s: &TS) {
        if w.young.is_empty() {
            return;
        }
        let young: HashSet<LocalId> = w.young.iter().map(|y| y.0).collect();
        let (known, reads) = (RefCell::new(HashSet::new()), RefCell::new(vec![]));
        let (bases, places) = (RefCell::new(HashSet::<*const TE>::new()), RefCell::new(HashSet::<*const TE>::new()));
        stmts::deep(std::slice::from_ref(s), &mut |e| match &e.k {
            TX::Field(b, k, _) => if let TX::Local(l) = &b.k {
                bases.borrow_mut().insert(&**b);
                if !places.borrow().contains(&(e as *const TE)) {
                    reads.borrow_mut().push((*l, *k));
                }
            },
            TX::Local(l) => if !bases.borrow().contains(&(e as *const TE)) {
                known.borrow_mut().insert(*l);
            },
            TX::Walrus(l, _) => drop(known.borrow_mut().insert(*l)),
            _ => {}
        }, &mut |s| match &s.k {
            SX::Set(p, _) => drop(places.borrow_mut().insert(p)),
            SX::For(v, ..) => v.iter().for_each(|s| known.borrow_mut().extend(&s.vars)),
            SX::Try { handlers, .. } => known.borrow_mut().extend(handlers.iter().filter_map(|h| h.var)),
            SX::ParFor { .. } => known.borrow_mut().extend(&young),
            _ => {}
        });
        w.young.retain(|y| !known.borrow().contains(&y.0));
        for (l, k) in reads.into_inner() {
            for y in w.young.iter_mut().filter(|y| y.0 == l) { y.1.insert(k); }
        }
    }
    /// After `p = v`: does a variable hold a new object that nothing else knows?
    pub(super) fn born(&mut self, w: &mut Walk, p: &TE, v: &TE) {
        let (TX::Local(l), TX::New(init, ..)) = (&p.k, &v.k) else { return };
        if w.body.locals[*l as usize].store == Store::Plain && self.class_kind(v.ty) == Some(ClassKind::Class) && self.c.t.sh(p.ty) == self.c.t.sh(v.ty) && self.discreet(w, *init) {
            w.young.push((*l, HashSet::new()));
        }
    }
    /// Does the constructor keep the object to itself?
    fn discreet(&mut self, w: &Walk, init: Option<InstId>) -> bool {
        let Some(i) = init else { return true };
        let i = self.canon(i);
        let b = if i == w.inst { w.body } else { &self.c.insts[i as usize].body };
        let (bases, told) = (RefCell::new(HashSet::<*const TE>::new()), Cell::new(b.locals.first().is_none_or(|l| l.store != Store::Plain)));
        stmts::deep(&b.stmts, &mut |e| match &e.k {
            TX::Field(b, ..) if matches!(b.k, TX::Local(0)) => drop(bases.borrow_mut().insert(&**b)),
            TX::Local(0) => told.set(told.get() || !bases.borrow().contains(&(e as *const TE))),
            _ => {}
        }, &mut |_| {});
        !told.get()
    }

    // ---------------------------------------------------------------- trees

    /// Is the value an object that nothing else knows? `own`: variables that hold such an object and are not used again
    fn origin(&mut self, w: &Walk, x: &TE, own: &[LocalId], o: &mut Origin) {
        match &x.k {
            TX::None => {}
            TX::New(init, ..) => o.bad |= !self.discreet(w, *init),
            TX::Call(i, _) => o.from.push(self.canon_of(*i)),
            TX::Cast(y, _) | TX::Some(y) | TX::Unwrap(y, _) => self.origin(w, y, own, o),
            TX::Cond(_, a, b) => {
                self.origin(w, a, own, o);
                self.origin(w, b, own, o);
            }
            TX::Local(l) => o.bad |= !own.contains(l),
            _ => o.bad = true,
        }
    }
    fn is_object(&self, t: Ty) -> bool {
        match self.c.t.k(t) {
            TyK::Opt(x) => self.class_kind(*x) == Some(ClassKind::Class),
            _ => self.class_kind(t) == Some(ClassKind::Class),
        }
    }
    fn inserted(&mut self, w: &Walk, list: Ty, x: &TE, own: &[LocalId]) {
        let TyK::List(t) = self.k(list) else { return };
        if self.is_object(t) {
            let t = self.c.t.sh(t);
            let mut o = self.sites.elems.remove(&t).unwrap_or_default();
            self.origin(w, x, own, &mut o);
            self.sites.elems.insert(t, o);
        }
    }
    /// At the start of a statement: objects that it returns or puts into a list
    pub(super) fn moved(&mut self, w: &mut Walk, s: &TS) {
        let own: Vec<LocalId> = w.young.iter().map(|y| y.0).collect();
        match &s.k {
            SX::Return(Some(e)) if self.is_object(e.ty) => {
                let mut o = self.sites.results.remove(&w.inst).unwrap_or_default();
                self.origin(w, e, &own, &mut o);
                self.sites.results.insert(w.inst, o);
            }
            SX::Expr(e) => if let TX::Op("list.append" | "list.insert", v) = &e.k {
                // the variable must not be used in the same statement for anything else
                let x = &v[v.len() - 1];
                let mut alone = true;
                if let TX::Local(l) = x.k {
                    v[..v.len() - 1].iter().for_each(|a| stmts::each_expr(a, &mut |e| alone &= !matches!(e.k, TX::Local(m) if m == l)));
                }
                self.inserted(w, v[0].ty, x, if alone { &own } else { &[] });
                w.seen.insert(e);
            },
            _ => {}
        }
    }
    /// Everything else that puts objects into lists
    pub(super) fn passed_on(&mut self, w: &mut Walk, e: &TE) {
        match &e.k {
            TX::Op("list.append" | "list.insert", v) => if !w.seen.contains(&(e as *const TE)) {
                self.inserted(w, v[0].ty, &v[v.len() - 1], &[]);
            },
            TX::Op("list.extend" | "list.set_slice", v) => if let TyK::List(t) = self.k(v[0].ty) {
                self.sites.elems.entry(self.c.t.sh(t)).or_default().bad = true;
            },
            TX::List(v) => v.iter().for_each(|x| self.inserted(w, e.ty, x, &[])),
            // these only pass a list on, or make an empty one
            TX::Local(_) | TX::Global { .. } | TX::Field(..) | TX::TupleGet(..) | TX::Index(..) | TX::Block(..) | TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::Cast(..) | TX::Some(_)
            | TX::Unwrap(..) | TX::Cond(..) | TX::Coalesce(..) | TX::None => {}
            _ => if let TyK::List(t) = self.k(e.ty) {
                self.sites.elems.entry(self.c.t.sh(t)).or_default().bad = true;
            },
        }
    }
    /// Do the lists in this field make trees? Each belongs to one object, and no object is in two of them, or twice in one.
    pub fn is_tree(&self, class: Ty, k: u32) -> bool {
        let Ok(ci) = self.c.class_map.get(&self.c.t.sh(class)).ok_or(()) else { return false };
        let TyK::List(t) = self.c.t.k(self.c.class_insts[*ci].fields[k as usize].ty) else { return false };
        if !self.field_header(class, k) || !self.is_object(*t) {
            return false;
        }
        let Some(o) = self.sites.elems.get(&self.c.t.sh(*t)) else { return true };
        let (mut seen, mut todo) = (HashSet::new(), o.from.clone());
        let mut good = !o.bad;
        while let (true, Some(i)) = (good, todo.pop()) {
            if seen.insert(i) {
                match self.sites.results.get(&i) {
                    Some(o) => {
                        good = !o.bad;
                        todo.extend(&o.from);
                    }
                    None => good = false,
                }
            }
        }
        good
    }
    /// All functions that the program can reach
    pub fn known_functions(&self) -> Vec<InstId> {
        let mut v: Vec<InstId> = self.sites.known.iter().copied().collect();
        v.sort();
        v
    }

    /// Chooses the fields whose list has its header inside of the object.
    pub(super) fn settle_headers(&mut self, shared: &HashSet<SiteId>) {
        let puts = std::mem::take(&mut self.sites.puts);
        // parallel loops look for lists that they share by address
        let Some(shares) = self.parallel_types() else { return };
        let mut later = Later { number: HashMap::new(), places: HashMap::new(), acts: HashMap::new() };
        for ((ty, k), v) in puts {
            let Ok(ci) = self.c.class_inst(ty) else { continue };
            // some subclass may have objects without the field for a while: then a pointer has to say so
            let always = self.has_field(ty, k) == super::super::late::Has::Always;
            let f = &self.c.class_insts[ci].fields[k as usize];
            if f.late || !always || self.class_kind(ty) != Some(ClassKind::Class) || !matches!(self.k(f.ty), TyK::List(_)) || self.sites.inside.contains_key(&(ty, k)) || !v.iter().all(|p| p.fresh) || shares.contains(&self.c.t.show(f.ty)) {
                continue;
            }
            let flow = &self.sites.flows[self.sites.names[&Key::Field(ty, k)] as usize];
            if flow.has.iter().any(|s| *s == ANY || shared.contains(s)) {
                continue;
            }
            let (created, mut seen) = (v.iter().any(|p| p.when == When::Created), HashSet::new());
            let again: Vec<*const TE> = v.iter().filter(|p| match p.when {
                When::Created | When::Young => false,
                When::Constructor(i) => created || self.sites.unusual.contains(&i) || !seen.insert(i),
                When::Later => true,
            }).map(|p| p.place).collect();
            if again.is_empty() {
                self.sites.headers.insert((ty, k));
            } else if flow.to.is_empty() {
                let n = later.number.len();
                later.number.insert((ty, k), n);
                later.places.extend(again.into_iter().map(|p| (p, n)));
            }
        }
        if later.number.is_empty() {
            return;
        }
        let known: Vec<InstId> = self.sites.known.iter().copied().collect();
        for i in &known {
            let a = self.acts(&later, &mut |fe, fs| stmts::deep(&self.c.insts[*i as usize].body.stmts, fe, fs));
            later.acts.insert(*i, a);
        }
        loop {
            let mut more = false;
            for i in &known {
                let a = &later.acts[i];
                let (all, sets) = self.reach_of(&later, a);
                if all != a.all || sets.len() != a.sets.len() {
                    let a = later.acts.get_mut(i).unwrap();
                    (a.all, a.sets, more) = (all, sets, true);
                }
            }
            if !more {
                break;
            }
        }
        // methods that generated code calls, like __eq__, can run anywhere
        let mut bad: HashSet<usize> = HashSet::new();
        let hidden = Acts { calls: self.c.dunders.values().map(|i| self.canon_of(*i)).collect(), ..Acts::default() };
        let (all, sets) = self.reach_of(&later, &hidden);
        bad.extend(if all { (0..later.number.len()).collect() } else { sets });
        for i in &known {
            self.clashes(&self.c.insts[*i as usize].body.stmts, &later, &mut bad);
        }
        let good: Vec<(Ty, u32)> = later.number.iter().filter(|x| !bad.contains(x.1)).map(|x| *x.0).collect();
        self.sites.headers.extend(&good);
        self.sites.lone.extend(good);
    }

    /// What the visited expressions and statements do themselves
    fn acts(&self, later: &Later, visit: &mut dyn FnMut(&mut dyn FnMut(&TE), &mut dyn FnMut(&TS))) -> Acts {
        let a = RefCell::new(Acts::default());
        visit(&mut |e| {
            let mut a = a.borrow_mut();
            if let Some(n) = later.places.get(&(e as *const TE)) {
                a.sets.insert(*n);
            }
            a.all |= self.waits(e);
            match &e.k {
                TX::Call(i, _) | TX::CallItem(i, ..) | TX::New(Some(i), ..) | TX::ItemFn(_, i) => a.calls.push(self.canon_of(*i)),
                TX::CallVirt(v, _) => a.calls.extend(self.c.virts[*v as usize].impls.iter().map(|x| self.canon_of(x.1))),
                TX::CallFn(..) | TX::ItemFnLater(..) | TX::Op("next" | "next.opt", _) => a.all = true,
                // close() and throw() run what stands in `finally`
                TX::Op(n, _) if n.starts_with("iter.") => a.all = true,
                // sorted(xs, key=f) calls f
                TX::Op(_, v) => a.all |= v.iter().any(|x| matches!(self.c.t.k(x.ty), TyK::Fn(..)) && !matches!(x.k, TX::ItemFn(..))),
                _ => {}
            }
        }, &mut |s| match &s.k {
            SX::For(v, ..) => a.borrow_mut().all |= v.iter().any(|s| self.runs_code(s)),
            SX::Yield(_) => a.borrow_mut().all = true,
            _ => {}
        });
        a.into_inner()
    }
    /// The same with everything that the called functions do
    fn reach_of(&self, later: &Later, a: &Acts) -> (bool, HashSet<usize>) {
        let (mut all, mut sets) = (a.all, a.sets.clone());
        for c in &a.calls {
            match later.acts.get(c) {
                Some(x) => {
                    all |= x.all;
                    sets.extend(&x.sets);
                }
                None => all = true,
            }
        }
        (all, sets)
    }

    /// Finds the fields whose list may be replaced while a loop or an expression still uses it.
    fn clashes(&self, b: &[TS], later: &Later, bad: &mut HashSet<usize>) {
        let held = |es: &[&TE]| {
            let mut h: HashSet<usize> = HashSet::new();
            for e in es {
                stmts::each_expr(e, &mut |e| if let TX::Field(b, k, _) = &e.k {
                    if !later.places.contains_key(&(e as *const TE)) {
                        h.extend(self.field_owner(b.ty, *k).and_then(|t| later.number.get(&(t, *k))));
                    }
                });
            }
            h
        };
        let mut clash = |h: HashSet<usize>, a: Acts| {
            if !h.is_empty() {
                let (all, sets) = self.reach_of(later, &a);
                bad.extend(h.into_iter().filter(|x| all || sets.contains(x)));
            }
        };
        let mut inner: Vec<*const [TS]> = vec![];
        for s in b {
            let mut es: Vec<*const TE> = vec![];
            stmts::walk(s, &mut |e| es.push(e), &mut |b| inner.push(b));
            // SAFETY: the pointers refer into `b`
            let es: Vec<&TE> = es.into_iter().map(|e| unsafe { &*e }).collect();
            let h = held(&es);
            if !h.is_empty() {
                // the assignment itself comes last, when nothing is held any more
                clash(h, self.acts(later, &mut |fe, fs| es.iter().for_each(|e| each(e, &mut |x| if !(std::ptr::eq(x, *e) && later.places.contains_key(&(x as *const TE))) { fe(x) }, fs))));
            }
            if let SX::For(src, body, _) = &s.k {
                let lists: Vec<&TE> = src.iter().flat_map(|s| &s.e).collect();
                let mut a = self.acts(later, &mut |fe, fs| stmts::deep(body, fe, fs));
                a.all |= src.iter().any(|s| self.runs_code(s)); // zip(self.items, numbers()): the generator runs between the rounds
                clash(held(&lists), a);
            }
        }
        for b in inner {
            self.clashes(unsafe { &*b }, later, bad);
        }
    }

    /// Is such a list never given to anybody, so that its elements are garbage as soon as the field gets another list?
    pub fn field_lone(&self, class: Ty, k: u32) -> bool {
        !self.sites.lone.is_empty() && self.field_owner(class, k).is_some_and(|t| self.sites.lone.contains(&(t, k)))
    }
    /// Is the header of the list in this field a part of the object?
    pub fn field_header(&self, class: Ty, k: u32) -> bool {
        !self.sites.headers.is_empty() && self.field_owner(class, k).is_some_and(|t| self.sites.headers.contains(&(t, k)))
    }
}
