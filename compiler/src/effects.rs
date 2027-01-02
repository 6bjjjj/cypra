//! Data-race freedom. Every function gets a summary of what it may mutate; parallel code that could touch
//! state shared with another thread is rejected at compile time.
//!
//! For every value two origin sets are tracked: `own`, whose object it is, and `reach`, whose objects can be reached
//! through it. Bits: `own_bit(k)`/`reach_bit(k)` stand for parameter k and what it leads to, `ENV` for the closure
//! environment, `SHARED` for anything other threads may see. Zero means created here and private.
//! Variables that may lead to the same objects are grouped, and a group has one `reach`.
use crate::ast::ClassKind;
use crate::cgen::walk;
use crate::check::Checker;
use crate::diag::*;
use crate::tast::*;
use crate::types::*;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

pub mod regions;
pub mod cores;
mod flows;
mod when;
pub mod order;
mod unchanged;

type Bits = u64;
const SHARED: Bits = 1 << 63;
const ENV: Bits = 1 << 62;
fn own_bit(k: usize) -> Bits {
    1 << (2 * k.min(30))
}
fn reach_bit(k: usize) -> Bits {
    2 << (2 * k.min(30))
}

#[derive(Clone, Copy, Default, PartialEq)]
struct Origin {
    own: Bits,
    reach: Bits,
}
impl Origin {
    fn all(self) -> Bits {
        self.own | self.reach
    }
    fn or(self, o: Origin) -> Origin {
        Origin { own: self.own | o.own, reach: self.reach | o.reach }
    }
}

#[derive(Clone, Default)]
struct Summary {
    /// Whose objects the function may change, by the type of the changed object (None: any).
    mutates: BTreeMap<Option<Ty>, Bits>,
    /// In whose objects, or variables, the function may store a reference or a bigger buffer (see regions.rs).
    keeps: Bits,
    returns: Origin,
    /// What each parameter, and last the captured variables, may lead to after the call.
    links: Vec<Bits>,
    /// Why a SHARED mutation happens, for the error message.
    why: Option<(String, Span)>,
    /// The statement that changes something the caller may see.
    site: Option<Span>,
    /// Mutable globals used (transitively), with one location.
    globals: Vec<(u32, Span)>,
    /// Uses Python objects, which belong to the main thread.
    python: Option<Span>,
    /// Calls a C function that does not say what it does when several threads call it: which one, and where.
    unguarded: Option<(u32, Span)>,
    /// Types of function values it calls (transitively).
    fn_calls: Vec<(Ty, Span)>,
}

impl Summary {
    fn all(&self) -> Bits {
        self.mutates.values().fold(0, |a, b| a | b)
    }
}

/// Operations whose result is an object that was in the container before.
const TAKES_ELEMENT: &[&str] = &[
    "list.pop", "list.pop_at", "dict.get", "dict.get_or", "dict.value", "dict.pop", "dict.pop_or", "dict.pop_opt", "dict.setdefault", "set.pop", "next", "next.opt", "iter.throw", "never", "min2", "max2",
];
/// Operations that change their first argument.
const CHANGES_FIRST: &[&str] = &[
    "list.append", "list.put", "list.insert", "list.clear", "list.reverse", "list.reserve", "list.pop", "list.pop_at", "list.remove", "list.extend", "list.sort", "list.sort_by", "list.set_slice", "list.del",
    "list.del_slice", "dict.del", "dict.pop", "dict.pop_or", "dict.pop_opt", "dict.popitem", "dict.popfirst", "dict.move", "dict.setdefault", "dict.update", "dict.clear", "set.add", "set.remove", "set.discard",
    "set.pop", "set.clear", "set.update", "next", "next.opt", "iter.throw", "iter.finish", "file.read", "file.readline", "file.readlines", "file.write", "file.read_bytes", "file.write_bytes", "file.flush",
    "file.close",
];
/// Operations that change nothing which another thread can see without order: they look, they make something new, or the runtime puts the threads in order. Together with
/// `regions::only_reads` these are all that there are. One that is in neither list counts as changing everything that it is given: a loop is refused rather than racing unseen.
const CHANGES_NOTHING: &[&str] = &[
    "chan.close", "chan.new", "chan.recv", "chan.send", "chan.try", "clone", "deep.copy", "generator.begin", "generator.part", "global.set", "input", "item.size", "iter.begin", "iter.pass", "iter.suspended",
    "open", "task.done", "task.join", "local.checked", "local.mark",
];
/// The list that the operation makes an address of
fn behind(e: &TE) -> Option<&TE> {
    if let TX::Op("list.ptr", v) = &e.k { v.first() } else { None }
}
/// The global variable that `e` is, or is a part of.
fn root_global(cx: &Cx, e: &TE) -> Option<u32> {
    match &e.k {
        TX::Global { id, .. } => Some(*id),
        TX::Local(l) => cx.copies.get(l).copied(),
        TX::Index(b, _) | TX::Field(b, ..) | TX::Unwrap(b, _) | TX::Cast(b, _) => root_global(cx, b),
        _ => None,
    }
}

struct Fx<'a> {
    c: &'a mut Checker,
    sums: HashMap<InstId, Summary>,
    /// Functions being summarised, with what is known so far (recursive calls use it), and in which order.
    active: HashMap<InstId, Summary>,
    open: Vec<InstId>,
    /// Methods that showing, comparing or hashing a type may call.
    hidden: HashMap<Ty, Vec<InstId>>,
    /// See `functions_in`
    inside: HashMap<Ty, Vec<Ty>>,
    /// Global variables assigned once whose objects nobody changes: every thread may read them.
    frozen: HashSet<u32>,
    /// Global variables that may lead to the same objects: representative of each group.
    links: HashMap<u32, u32>,
    /// Global variables whose objects are changed through the variable itself.
    touched: HashSet<u32>,
    /// The loops that are looked at now belong to the library: it divides its lists between the iterations itself
    library: bool,
    /// Addresses of lists that are arguments of C functions. What happens to these lists is in the declaration; an address that goes anywhere else counts as a change of the list.
    /// Global variables that are assigned while a task may be running, with these tasks
    while_running: HashMap<u32, BTreeSet<InstId>>,
    /// Global variables with a struct that is changed where it lies while a task may be running: they are not constants, whatever their type
    in_place: HashSet<u32>,
    /// Regions of module-level code: global variables that count as local ones there
    as_locals: HashMap<u32, LocalId>,
    /// What gets into an old object does not count as shared from then on (cores.rs: nobody looks there again before the loop is over).
    apart: bool,
    /// Regions: the functions that a function value of each type may be. Two types of functions are never converted into each other.
    values: Option<HashMap<Ty, Vec<InstId>>>,
    /// Proofs (unchanged.rs): whatever is not known to only read counts as a change
    strict: bool,
}

#[derive(Clone)]
struct Cx {
    own: Vec<Bits>,
    reach: Vec<Bits>,
    group: Vec<usize>,
    stores: Vec<Store>,
    params: Vec<LocalId>,
    /// Local 0 is a struct `self` passed by address.
    self_ptr: bool,
    sum: Summary,
    /// Inside a parallel loop: index variable and first private local.
    par: Option<(LocalId, LocalId)>,
    /// Locals that are copies of global variables (parallel loops at module level).
    copies: HashMap<LocalId, u32>,
    /// Inside of a region: the variables that nothing outside of it uses.
    own_vars: Option<HashSet<LocalId>>,
    types: Vec<Ty>,
}
impl Cx {
    fn new(locals: &[Local]) -> Cx {
        let n = locals.len();
        Cx {
            own: vec![0; n], reach: vec![0; n], group: (0..n).collect(), stores: locals.iter().map(|l| l.store).collect(), self_ptr: false, params: vec![],
            sum: Summary::default(), par: None, copies: HashMap::new(), own_vars: None, types: locals.iter().map(|l| l.ty).collect(),
        }
    }
    fn find(&self, mut l: usize) -> usize {
        while self.group[l] != l {
            l = self.group[l];
        }
        l
    }
    fn union(&mut self, a: LocalId, b: LocalId) {
        let (a, b) = (self.find(a as usize), self.find(b as usize));
        if a != b {
            self.group[b] = a;
            self.reach[a] |= self.reach[b];
        }
    }
    fn get(&self, l: LocalId) -> Origin {
        Origin { own: self.own[l as usize], reach: self.reach[self.find(l as usize)] }
    }
    fn add(&mut self, l: LocalId, o: Origin) {
        self.own[l as usize] |= o.own;
        let g = self.find(l as usize);
        self.reach[g] |= o.reach;
    }
}

pub fn check(c: &mut Checker) -> Res<()> {
    if !c.uses_threads {
        return Ok(());
    }
    let mut f = Fx { c, sums: HashMap::new(), active: HashMap::new(), open: vec![], hidden: HashMap::new(), inside: HashMap::new(), frozen: HashSet::new(), links: HashMap::new(), touched: HashSet::new(), in_place: HashSet::new(), while_running: HashMap::new(), library: false, as_locals: HashMap::new(), apart: false, strict: false, values: None };
    f.link_globals();
    f.find_frozen();
    // Functions used as values, by type: code that calls a value of that type may reach them.
    let mut values: Vec<(Ty, InstId)> = vec![];
    for i in 0..f.c.insts.len() {
        walk::deep(&f.c.insts[i].body.stmts, &mut |e| if let TX::ItemFn(_, i) = &e.k { values.push((f.c.t.sh(e.ty), *i)) }, &mut |_| {});
    }
    for library in [true, false] {
        // the summaries of the functions depend on it
        (f.library, f.sums) = (library, HashMap::new());
        for i in 0..f.c.insts.len() {
            if f.c.insts[i].name == "<default>" || f.c.modules[f.c.insts[i].module].is_std != library {
                continue;
            }
            let mut any = false;
            walk::deep(&f.c.insts[i].body.stmts, &mut |_| {}, &mut |s| any |= matches!(s.k, SX::ParFor { .. }));
            if any {
                let body = f.c.insts[i].body.clone(); // the loop may call its own function
                f.parallel_loops(&body, i as InstId, &values)?;
            }
        }
    }
    for (t, sp) in f.c.channels.clone() {
        f.sendable(t, sp)?;
    }
    for (i, sp) in f.c.spawned.clone() {
        let s = f.summary(i);
        let mut types: Vec<Ty> = f.c.insts[i as usize].body.params.iter().map(|l| f.c.insts[i as usize].body.locals[*l as usize].ty).collect();
        types.push(f.c.insts[i as usize].ret);
        if let Some(it) = f.c.insts[i as usize].item {
            types.extend(f.c.items[it as usize].captures.iter().map(|c| c.ty));
        }
        for t in types {
            f.sendable(t, sp)?;
        }
        if let Some(at) = s.python {
            return Err(Error::new(sp, "spawned code uses Python, which works on the main thread only")
                .hint("get the data out of Python first and pass it as Cypra values").note("Python is used here", at));
        }
        if let Some((x, value, at, func)) = f.calls_unguarded(&s, &values) {
            let (what, hint) = f.unguarded(x);
            return Err(match func {
                None => Error::new(sp, format!("data race: spawned code calls {what}")).hint(hint),
                Some(n) => Error::new(sp, format!("data race: spawned code calls a function value, which may be '{n}', and that calls {what}")).hint(hint).note("the function value is called here", value),
            }.note("it is called here", at));
        }
        // function values it calls may call further ones
        let mut todo = s.fn_calls.clone();
        let mut done: Vec<Ty> = vec![];
        while let Some((t, at)) = todo.pop() {
            if done.contains(&t) {
                continue;
            }
            done.push(t);
            for (_, v) in values.iter().filter(|v| v.0 == t) {
                let func = f.c.insts[*v as usize].def.name.clone();
                let inner = f.summary(*v);
                if let Some((g, used)) = inner.globals.first() {
                    let name = f.c.globals[*g as usize].name.clone();
                    return Err(Error::new(sp, format!("spawned code calls a function value, which may be '{func}', and that uses the global variable '{name}'"))
                        .hint("pass the data as an argument instead of using a global")
                        .note("the function value is called here", at).note("the global is used here", *used));
                }
                if let Some(used) = inner.python {
                    return Err(Error::new(sp, format!("spawned code calls a function value, which may be '{func}', and that uses Python"))
                        .hint("Python works on the main thread only: get the data out of it first").note("Python is used here", used));
                }
                todo.extend(inner.fn_calls.iter().map(|x| (x.0, at)));
            }
        }
        if let Some((g, at)) = s.globals.first() {
            let name = f.c.globals[*g as usize].name.clone();
            return Err(Error::new(sp, format!("spawned code uses the global variable '{name}', which other threads may change"))
                .hint("pass the value as an argument; only constants (assigned once, immutable type) are visible to other threads")
                .note("it is used here", *at));
        }
        // a constant for everybody, but it gets its value only when this task may be running already
        let late = if f.while_running.values().any(|v| v.contains(&i)) { let m = f.mentions(i); f.while_running.iter().filter(|(g, v)| v.contains(&i) && m.contains(g)).map(|x| *x.0).min() } else { None };
        if let Some(g) = late {
            let (name, at) = (f.c.globals[g as usize].name.clone(), f.c.globals[g as usize].span);
            return Err(Error::new(sp, format!("spawned code uses the global variable '{name}', which other threads may change"))
                .hint("give it its value before the first task starts, or pass the value as an argument").note("it may be assigned while the task is running", at));
        }
    }
    unchanged::answer(&mut f, &values);
    Ok(())
}

impl Fx<'_> {
    /// The C function without a word about threads that this code calls, itself or through a function value: which one, where the code calls it or the value, where the call is, and
    /// the name of the function that this value may be.
    fn calls_unguarded(&mut self, s: &Summary, values: &[(Ty, InstId)]) -> Option<(u32, Span, Span, Option<String>)> {
        if let Some((x, at)) = s.unguarded {
            return Some((x, at, at, None));
        }
        let (mut todo, mut done) = (s.fn_calls.clone(), HashSet::new());
        while let Some((t, at)) = todo.pop() {
            if !done.insert(t) {
                continue;
            }
            for (_, v) in values.iter().filter(|v| v.0 == t) {
                let inner = self.summary(*v);
                if let Some((x, call)) = inner.unguarded {
                    return Some((x, at, call, Some(self.c.insts[*v as usize].def.name.clone())));
                }
                todo.extend(inner.fn_calls.iter().map(|x| (x.0, at)));
            }
        }
        None
    }
    /// How a message names such a function, and what to do
    fn unguarded(&self, x: u32) -> (String, String) {
        let d = &self.c.externs[x as usize].def;
        if self.c.modules.iter().any(|m| m.is_std && m.file == d.span.file) {
            return ("a part of the library that belongs to one thread".into(), "do this before the threads start, or after they have ended".into());
        }
        let lists = d.params.iter().any(|p| !matches!(&p.ty, Some(crate::ast::TypeExpr { kind: crate::ast::TK::Name(n, _), .. }) if !matches!(n.as_str(), "ptr" | "list")));
        (format!("the C function '{}', and its declaration does not say that several threads may call it at the same time", d.name),
         format!("when they may, write 'threadsafe' behind the declaration{}", if lists { ", and 'threadsafe changes a' when it writes into the list 'a'" } else { "" }))
    }

    /// Can a value of this type lead to something mutable?
    fn mutable(&mut self, t: Ty) -> bool {
        self.mutable_in(t, 0)
    }
    fn mutable_in(&mut self, t: Ty, depth: u32) -> bool {
        match self.c.t.k(t).clone() {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str | TyK::Unit | TyK::Never | TyK::CStr | TyK::Chan(_) | TyK::Var(_) => false,
            TyK::Ptr => true, // the address of a list
            TyK::Opt(x) => self.mutable_in(x, depth),
            TyK::Tuple(v) => v.into_iter().any(|x| self.mutable_in(x, depth + 1)),
            TyK::Item(i) => !self.c.items[i as usize].captures.is_empty(),
            // tuple[T, ...] holds a list that nobody else has
            TyK::Adt(..) if self.c.is_vartuple(t).is_some() => {
                let x = self.c.is_vartuple(t).unwrap();
                self.mutable_in(x, depth + 1)
            }
            TyK::Adt(d, _) => match self.c.class_def(d).kind {
                ClassKind::Struct | ClassKind::Enum if depth < 8 => {
                    let Ok(ci) = self.c.class_inst(t) else { return true };
                    let mut fs: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                    fs.extend(self.c.class_insts[ci].variants.iter().flat_map(|v| v.1.iter().map(|f| f.1)));
                    fs.into_iter().any(|x| self.c.t.sh(x) != self.c.t.sh(t) && self.mutable_in(x, depth + 1))
                }
                _ => true,
            },
            _ => true,
        }
    }

    /// Files and running generators belong to one thread, and an address is good only as long as its list lives.
    fn sendable(&mut self, t: Ty, sp: Span) -> Res<()> {
        let mut seen = BTreeSet::new();
        let mut todo = vec![t];
        while let Some(x) = todo.pop() {
            let x = self.c.t.sh(x);
            if !seen.insert(x) {
                continue;
            }
            match self.c.t.k(x) {
                TyK::Py => {
                    return Err(Error::new(sp, "a Python object cannot be sent to another thread").hint("convert it to a Cypra value first, for example list[float](x)"));
                }
                TyK::File | TyK::Iter(_) => {
                    return Err(Error::new(sp, format!("a value of type {} cannot be sent to another thread", self.c.t.show(x))).hint("open the file (or create the generator) inside the spawned function"));
                }
                TyK::Ptr => {
                    return Err(Error::new(sp, "the address of a list cannot be sent to another thread: the list may change or end before that thread looks at it").hint("send the list; the thread can give its own copy to the C function"));
                }
                TyK::Adt(..) => {
                    let ci = self.c.class_inst(x)?;
                    // `_own: File?` in the library: a cell that threads may share, see cys_own() in os.c
                    let std = self.of_library(x);
                    todo.extend(self.c.class_insts[ci].fields.iter().enumerate().filter(|(k, f)| !(*k < std && (f.name == "_own" || matches!(self.c.t.k(f.ty), TyK::Ptr)))).map(|(_, f)| f.ty)); // (an address there is that of a constant: `_loc` of an exception)
                    todo.extend(self.c.class_insts[ci].variants.iter().flat_map(|v| v.1.iter().map(|f| f.1)));
                }
                _ => todo.extend(self.c.t.children(x)),
            }
        }
        Ok(())
    }

    /// So many fields of a class, the first ones, are those of a class of the library: its own class, or the one it is made from
    fn of_library(&self, t: Ty) -> usize {
        let mut t = self.c.t.sh(t);
        loop {
            let (Some(ci), Some((d, _))) = (self.c.class_map.get(&t), self.c.adt(t)) else { return 0 };
            if self.c.modules[self.c.classes[d as usize].module].is_std {
                return self.c.class_insts[*ci].fields.len();
            }
            let Some(p) = self.c.class_insts[*ci].parent else { return 0 };
            t = self.c.t.sh(p);
        }
    }

    fn global_is_const(&mut self, g: u32) -> bool {
        let (w, t) = (self.c.globals[g as usize].writes, self.c.globals[g as usize].ty);
        w <= 1 && !self.in_place.contains(&g) && (!self.mutable(t) || self.frozen.contains(&g))
    }

    fn summary(&mut self, i: InstId) -> Summary {
        if let Some(s) = self.sums.get(&i).or(self.active.get(&i)) {
            return s.clone();
        }
        if !self.active.is_empty() {
            // a call that `callees` does not know: the function joins those that are being summarised
            self.active.insert(i, Summary::default());
            self.open.push(i);
            return Summary::default();
        }
        self.solve(i);
        self.sums[&i].clone()
    }

    /// Summarises function `i` and all that it calls, callees first. Functions that call each other form a group.
    fn solve(&mut self, i: InstId) {
        // Tarjan's algorithm; a frame is a function, what it calls, and how much of that has been visited
        let mut number: HashMap<InstId, usize> = HashMap::from([(i, 0)]);
        let mut low: HashMap<InstId, usize> = HashMap::from([(i, 0)]);
        let mut stack = vec![i];
        let mut frames = vec![(i, self.callees(i), 0)];
        while let Some((x, calls, k)) = frames.last_mut() {
            let x = *x;
            if let Some(y) = calls.get(*k).copied() {
                *k += 1;
                if self.sums.contains_key(&y) {
                    continue;
                }
                match number.get(&y) {
                    Some(n) => {
                        let l = low.get_mut(&x).unwrap();
                        *l = (*l).min(*n);
                    }
                    None => {
                        low.insert(y, number.len());
                        number.insert(y, number.len());
                        stack.push(y);
                        let next = self.callees(y);
                        frames.push((y, next, 0));
                    }
                }
                continue;
            }
            let alone = !calls.contains(&x);
            frames.pop();
            let l = low[&x];
            if let Some((up, ..)) = frames.last() {
                let u = low.get_mut(up).unwrap();
                *u = (*u).min(l);
            }
            if l == number[&x] {
                let mut group = stack.split_off(stack.iter().rposition(|y| *y == x).unwrap());
                group.reverse();
                let once = alone && group.len() == 1;
                self.settle(group, once);
            }
        }
    }

    /// Summarises functions that call each other: all of them again and again until nothing changes. Following the calls instead takes
    /// exponential time.
    fn settle(&mut self, group: Vec<InstId>, once: bool) {
        self.active = group.iter().map(|i| (*i, Summary::default())).collect();
        self.open = group;
        let mut stable = false;
        for _ in 0..60 {
            stable = true;
            let mut k = 0;
            while k < self.open.len() {
                let i = self.open[k];
                let old = self.active[&i].clone();
                let new = self.compute(i);
                let key = |s: &Summary| (s.returns, s.globals.len(), s.fn_calls.len(), (s.python.is_some(), s.unguarded.is_some()), s.keeps);
                stable &= key(&old) == key(&new) && old.mutates == new.mutates && old.links == new.links;
                self.active.insert(i, new);
                k += 1;
            }
            stable |= once && self.open.len() == 1;
            if stable {
                break;
            }
        }
        for i in std::mem::take(&mut self.open) {
            let mut s = self.active.remove(&i).unwrap();
            if !stable {
                *s.mutates.entry(None).or_default() |= SHARED;
                s.keeps |= SHARED;
            }
            self.sums.insert(i, s);
        }
    }

    fn compute(&mut self, i: InstId) -> Summary {
        let apart = std::mem::take(&mut self.apart);
        let body = std::mem::take(&mut self.c.insts[i as usize].body);
        let mut cx = Cx::new(&body.locals);
        cx.self_ptr = self.self_by_ptr(i);
        cx.params = body.params.clone();
        for (k, l) in body.params.iter().enumerate() {
            if self.mutable(body.locals[*l as usize].ty) {
                cx.add(*l, Origin { own: own_bit(k), reach: reach_bit(k) });
            }
        }
        for (k, l) in body.locals.iter().enumerate() {
            if matches!(l.store, Store::Env(_) | Store::EnvCell(_)) {
                cx.add(k as LocalId, Origin { own: ENV, reach: ENV });
            }
        }
        self.fixpoint(&mut cx, &body.stmts, Some(i));
        self.c.insts[i as usize].body = body;
        self.apart = apart;
        cx.sum
    }

    fn self_by_ptr(&self, i: InstId) -> bool {
        let x = &self.c.insts[i as usize];
        x.item.is_none() && x.self_ty.is_some_and(|s| self.c.kind_of(s) == Some(ClassKind::Struct)) && !x.def.has_decorator("staticmethod")
    }

    /// Methods run by str(), ==, hashing and ordering of values of this type, at any depth.
    fn hidden_calls(&mut self, t: Ty) -> Vec<InstId> {
        if self.c.dunders.is_empty() {
            return vec![];
        }
        let t = self.c.t.sh(t);
        if let Some(v) = self.hidden.get(&t) {
            return v.clone();
        }
        let mut seen = BTreeSet::new();
        let mut todo = vec![t];
        let mut out = vec![];
        while let Some(x) = todo.pop() {
            let x = self.c.t.sh(x);
            if !seen.insert(x) {
                continue;
            }
            if self.c.adt(x).is_some() {
                let Ok(ci) = self.c.class_inst(x) else { continue };
                todo.extend(self.c.class_insts[ci].fields.iter().map(|f| f.ty));
                todo.extend(self.c.class_insts[ci].variants.iter().flat_map(|v| v.1.iter().map(|f| f.1)));
                let ds: Vec<(Ty, InstId)> = self.c.dunders.iter().map(|((c, _), i)| (*c, *i)).collect();
                for (c, i) in ds {
                    if c == x || self.c.is_sub(c, x).unwrap_or(true) {
                        out.push(i);
                    }
                }
            } else {
                todo.extend(self.c.t.children(x));
            }
        }
        out.sort();
        out.dedup();
        self.hidden.insert(t, out.clone());
        out
    }

    /// The types of all functions that somebody who gets a value of this type can reach: the value itself, one in a list, in an object of this class or of one below it, or one that
    /// another function gives back or puts into a list that it is given. C and Python may call all of them.
    fn functions_in(&mut self, t: Ty) -> Vec<Ty> {
        let t = self.c.t.sh(t);
        if let Some(v) = self.inside.get(&t) {
            return v.clone();
        }
        let (mut seen, mut todo) = (BTreeSet::new(), vec![t]);
        while let Some(x) = todo.pop() {
            let x = self.c.t.sh(x);
            if !seen.insert(x) {
                continue;
            }
            todo.extend(self.c.t.children(x));
            if let TyK::Item(i) = *self.c.t.k(x) {
                todo.extend(self.c.items[i as usize].captures.iter().map(|c| c.ty));
            }
            let Some((d, _)) = self.c.adt(x) else { continue };
            for k in 0..self.c.class_insts.len() {
                let (y, other) = (self.c.t.sh(self.c.class_insts[k].ty), self.c.class_insts[k].def != d);
                if y == x || other && self.c.is_sub(y, x).unwrap_or(true) {
                    let c = &self.c.class_insts[k];
                    todo.extend(c.fields.iter().map(|f| f.ty).chain(c.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1))));
                }
            }
        }
        let v: Vec<Ty> = seen.into_iter().filter(|x| matches!(self.c.t.k(*x), TyK::Fn(..))).collect();
        self.inside.insert(t, v.clone());
        v
    }

    /// Effects of showing/comparing/hashing operand `e` whose origin is `o`.
    fn implicit(&mut self, cx: &mut Cx, e: &TE, o: Origin) {
        for i in self.hidden_calls(e.ty) {
            let s = self.summary(i);
            self.inherit(cx, &s, e.sp);
            if s.keeps != 0 {
                cx.sum.keeps |= if s.keeps & (SHARED | ENV) != 0 || self.self_by_ptr(i) { SHARED } else { o.all() };
            }
            if s.all() & own_bit(0) != 0 && self.self_by_ptr(i) {
                self.store(cx, e, None, false, e.sp); // it changes the struct itself, which may be a variable
            }
            if s.all() != 0 {
                let name = self.c.insts[i as usize].def.name.clone();
                self.mutate(cx, o.all() | (s.all() & SHARED), None, &format!("'{name}', which runs here, changes an object that other threads can see"), e.sp);
            }
            if self.self_by_ptr(i) && s.all() & own_bit(0) != 0 {
                self.store(cx, e, None, false, e.sp);
            }
        }
    }

    /// Globals and function values a callee uses count for the caller too.
    fn inherit(&mut self, cx: &mut Cx, s: &Summary, sp: Span) {
        if s.python.is_some() && cx.sum.python.is_none() {
            cx.sum.python = s.python;
        }
        if cx.sum.unguarded.is_none() {
            cx.sum.unguarded = s.unguarded;
        }
        for (g, _) in &s.globals {
            if !cx.sum.globals.iter().any(|x| x.0 == *g) {
                cx.sum.globals.push((*g, sp));
            }
        }
        for (t, _) in &s.fn_calls {
            if !cx.sum.fn_calls.iter().any(|x| x.0 == *t) {
                cx.sum.fn_calls.push((*t, sp));
            }
        }
    }

    fn callees(&mut self, i: InstId) -> Vec<InstId> {
        let mut out = vec![];
        let (virts, types, values) = (&self.c.virts, &self.c.t, &self.values);
        walk::deep(
            &self.c.insts[i as usize].body.stmts,
            &mut |e| match &e.k {
                TX::Call(f, _) | TX::CallItem(f, ..) | TX::New(Some(f), ..) | TX::ItemFn(_, f) => out.push(*f),
                TX::CallVirt(v, _) => out.extend(virts[*v as usize].impls.iter().map(|x| x.1)),
                TX::CallFn(f, _) => out.extend(values.iter().filter_map(|v| v.get(&types.sh(f.ty))).flatten()),
                _ => {}
            },
            &mut |_| {},
        );
        // str(), ==, hashing ... may run methods, too
        let mut types = BTreeSet::new();
        walk::deep(&self.c.insts[i as usize].body.stmts, &mut |e| { types.insert(e.ty); }, &mut |_| {});
        for t in types {
            out.extend(self.hidden_calls(t));
        }
        out
    }

    fn fixpoint(&mut self, cx: &mut Cx, b: &[TS], me: Option<InstId>) {
        let mut stable = false;
        let params = me.map(|_| std::mem::take(&mut cx.params)).unwrap_or_default();
        for _ in 0..60 {
            let state = |c: &Cx| (c.own.clone(), c.reach.clone(), c.group.clone(), c.sum.mutates.clone(), (c.sum.keeps, c.sum.returns), c.sum.links.clone(), c.sum.globals.len(), c.sum.fn_calls.len());
            let before = state(cx);
            self.block(cx, b);
            if let Some(i) = me {
                let env = (0..cx.stores.len()).filter(|l| matches!(cx.stores[*l], Store::Env(_) | Store::EnvCell(_)));
                let env = env.fold(0, |a, l| a | cx.get(l as LocalId).reach);
                cx.sum.links = params.iter().map(|l| cx.get(*l).reach).collect();
                cx.sum.links.push(env);
                self.active.insert(i, cx.sum.clone());
            }
            if before == state(cx) {
                stable = true;
                break;
            }
        }
        if !stable {
            *cx.sum.mutates.entry(None).or_default() |= SHARED;
            cx.sum.keeps |= SHARED;
        }
    }

    /// A container of values without references: a copy of it leads nowhere.
    fn flat(&mut self, t: Ty) -> bool {
        match self.c.t.k(self.c.t.sh(t)).clone() {
            TyK::List(x) | TyK::Set(x) => !self.mutable(x),
            TyK::Dict(k, v) => !self.mutable(k) && !self.mutable(v),
            _ => false,
        }
    }

    /// Variables of modules with a container of plain values that the program only looks into: nobody can get hold of it, so nothing changes it, whatever else
    /// the program does.
    fn only_read(&mut self, runs: &HashSet<InstId>) -> HashSet<u32> {
        const READS: &[&str] = &["len", "in.list", "in.set", "in.dict", "list.count", "list.index", "list.copy", "dict.get", "dict.get_or", "dict.copy", "set.copy", "set.union", "set.intersection",
            "set.difference", "set.issubset", "set.issuperset", "set.isdisjoint", "str.join", "bytes.decode", "print", "str", "repr"];
        let global = |e: &TE| if let TX::Global { id, .. } = e.k { Some(id) } else { None };
        // how often each one is mentioned, less the places that only look; and those that are given to a function as argument k
        let left: std::cell::RefCell<HashMap<u32, i64>> = Default::default();
        let mut given: Vec<(u32, InstId, usize)> = vec![];
        let add = |e: &TE, n: i64| if let Some(g) = global(e) { *left.borrow_mut().entry(g).or_default() += n };
        for i in 0..self.c.insts.len() {
            if !runs.contains(&(i as InstId)) && self.c.insts[i].name != "<default>" {
                continue;
            }
            crate::cgen::stmts::deep(&self.c.insts[i].body.stmts, &mut |e| {
                add(e, 1);
                match &e.k {
                    TX::Index(b, _) | TX::Slice(b, _) => add(b, -1),
                    TX::Op(n, v) if READS.contains(n) => v.iter().for_each(|x| add(x, -1)),
                    TX::Call(j, v) => given.extend(v.iter().enumerate().filter_map(|(k, x)| Some((global(x)?, *j, k)))),
                    _ => {}
                }
            }, &mut |s| match &s.k {
                SX::For(srcs, ..) => srcs.iter().flat_map(|x| &x.e).for_each(|x| add(x, -1)),
                // its one value
                SX::Set(p, _) if global(p).is_some() => add(p, -1),
                SX::Set(p, _) | SX::Aug(p, ..) => {
                    let mut p = p;
                    while let TX::Index(b, _) | TX::Field(b, ..) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::TupleGet(b, _) | TX::Slice(b, _) = &p.k {
                        p = b;
                    }
                    add(p, 1 << 40);
                }
                _ => {}
            });
        }
        for (g, j, k) in given {
            let s = self.summary(j);
            let bits = own_bit(k) | reach_bit(k);
            if (s.mutates.values().fold(0, |a, b| a | b) | s.keeps | s.returns.all()) & bits == 0 {
                *left.borrow_mut().entry(g).or_default() -= 1;
            }
        }
        let left = left.into_inner();
        (0..self.c.globals.len() as u32).filter(|g| {
            let t = self.c.globals[*g as usize].ty;
            self.c.globals[*g as usize].writes <= 1 && left.get(g).is_none_or(|n| *n == 0) && self.flat(t)
        }).collect()
    }

    fn find_frozen(&mut self) {
        // the functions that can run: one that nobody calls changes nothing
        let mut runs: HashSet<InstId> = HashSet::new();
        let mut todo: Vec<InstId> = self.c.inits.iter().copied().chain(self.c.tests.iter().map(|t| t.1)).chain(self.c.spawned.iter().map(|s| s.0)).chain(self.c.dunders.values().copied()).collect();
        // `cypra check` looks at a program without the call of its main()
        todo.extend((0..self.c.insts.len()).filter(|i| self.c.insts[*i].def.name == "main").map(|i| i as InstId));
        while let Some(i) = todo.pop() {
            if runs.insert(i) {
                todo.extend(self.callees(i));
            }
        }
        let when = self.when(&runs);
        self.in_place = when.in_place.keys().copied().collect();
        self.while_running = when.assigned.clone();
        self.sums.clear(); // their lists of globals change
        let mut read = self.only_read(&runs);
        read.retain(|g| !self.in_place.contains(g));
        for i in 0..self.c.insts.len() {
            if self.c.insts[i].name != "<default>" && runs.contains(&(i as InstId)) {
                self.summary(i as InstId); // notes in `touched` what changes by its name
            }
        }
        let mut good: Vec<u32> = vec![];
        for g in 0..self.c.globals.len() {
            let t = self.c.globals[g].ty;
            let g = g as u32;
            if self.touched.contains(&g) || self.in_place.contains(&g) {
                continue;
            }
            if read.contains(&g) || self.c.globals[g as usize].writes <= 1 && self.mutable(t) && self.reach_types(t).is_some() {
                good.push(g);
            }
        }
        // An object in it may change through another variable, or without any name: `for r in ROWS: r.append(1)`. That matters while a task is running that knows this variable.
        let mut ask: Vec<(u32, BTreeSet<InstId>)> = vec![];
        if !good.is_empty() && !when.all.is_empty() {
            let knows: Vec<(InstId, HashSet<u32>)> = when.all.iter().map(|i| (*i, self.mentions(*i))).collect();
            ask = good.iter().map(|g| (*g, knows.iter().filter(|x| x.1.contains(g)).map(|x| x.0).collect::<BTreeSet<_>>())).filter(|x| !x.1.is_empty()).collect();
        }
        if !ask.is_empty() {
            let flows = self.flows(&runs, &when, &ask);
            let bad: HashSet<u32> = ask.into_iter().filter(|(g, tasks)| flows.as_ref().is_none_or(|f| f.lost.contains(g) || !f.marked(*g).is_disjoint(tasks))).map(|x| x.0).collect();
            good.retain(|g| !bad.contains(g));
        }
        self.frozen.extend(good);
        self.sums.clear(); // their lists of globals change
    }

    /// Module-level variables that refer to the same objects because of an assignment such as `h = H(out)`.
    fn link_globals(&mut self) {
        fn top(l: &HashMap<u32, u32>, mut g: u32) -> u32 {
            while let Some(x) = l.get(&g) {
                g = *x;
            }
            g
        }
        for i in self.c.inits.clone() {
            let body = self.c.insts[i as usize].body.clone();
            let mut pairs: Vec<(u32, TE)> = vec![];
            walk::deep(&body.stmts, &mut |_| {}, &mut |s| {
                if let SX::Set(TE { k: TX::Global { id, .. }, .. }, v) = &s.k {
                    pairs.push((*id, v.clone()));
                }
            });
            walk::deep(&body.stmts, &mut |e| {
                if let TX::Op(_, a) | TX::Call(_, a) = &e.k {
                    if let Some(TE { k: TX::Global { id, .. }, .. }) = a.first() {
                        pairs.extend(a[1..].iter().map(|x| (*id, x.clone())));
                    }
                }
            }, &mut |_| {});
            for (g, v) in pairs {
                let mut found = vec![];
                self.global_roots(&v, &mut found);
                for x in found {
                    let (a, b) = (top(&self.links, g), top(&self.links, x));
                    if a != b {
                        self.links.insert(b, a);
                    }
                }
            }
        }
        for g in 0..self.c.globals.len() as u32 {
            let t = top(&self.links, g);
            if t != g {
                self.links.insert(g, t);
            }
        }
    }
    fn global_roots(&mut self, e: &TE, out: &mut Vec<u32>) {
        if !self.mutable(e.ty) || (self.makes_copy(e) && self.flat(e.ty)) {
            return;
        }
        if let TX::Global { id, .. } = &e.k {
            return out.push(*id);
        }
        let mut kids: Vec<*const TE> = vec![];
        walk::walk_expr(e, &mut |x| kids.push(x), &mut |_| {});
        // SAFETY: the pointers refer into `e`.
        kids.into_iter().for_each(|k| self.global_roots(unsafe { &*k }, out));
    }
    /// Is the result a new container (not one that existed before)?
    fn makes_copy(&self, e: &TE) -> bool {
        match &e.k {
            TX::Slice(..) => true,
            TX::Op(n, _) => !TAKES_ELEMENT.contains(n) && !matches!(*n, "local.checked" | "generator.part" | "list.ptr") && !n.starts_with("py."),
            _ => false,
        }
    }

    fn parallel_loops(&mut self, body: &Body, me: InstId, values: &[(Ty, InstId)]) -> Res<()> {
        let mut loops: Vec<TS> = vec![];
        walk::deep(&body.stmts, &mut |_| {}, &mut |s| {
            // (loops for the graphics card have rules of their own: gpu/analyse.rs)
            if matches!(s.k, SX::ParFor { gpu: None, .. }) {
                loops.push(s.clone());
            }
        });
        // which variables may lead to the same objects, looking at the whole function
        let mut whole = Cx::new(&body.locals);
        whole.self_ptr = self.self_by_ptr(me);
        for (k, l) in body.params.iter().enumerate() {
            if self.mutable(body.locals[*l as usize].ty) {
                whole.add(*l, Origin { own: own_bit(k), reach: reach_bit(k) });
            }
        }
        self.fixpoint(&mut whole, &body.stmts, None);
        for s in loops {
            let SX::ParFor { var, body: b, first_inner, captures, reductions, .. } = &s.k else { unreachable!() };
            let mut cx = Cx::new(&body.locals);
            cx.par = Some((*var, *first_inner));
            let mut outer: Vec<Ty> = vec![];
            for (k, l) in body.locals.iter().enumerate() {
                if (k as LocalId) < *first_inner && self.mutable(l.ty) && captures.contains(&(k as LocalId)) {
                    cx.add(k as LocalId, Origin { own: own_bit(outer.len()), reach: reach_bit(outer.len()) });
                    outer.push(l.ty);
                }
            }
            self.fixpoint(&mut cx, b, None);
            if let Some((x, at, inside, func)) = self.calls_unguarded(&cx.sum, values) {
                let (what, hint) = self.unguarded(x);
                let e = Error::new(at, match func {
                    None => format!("data race: a parallel loop calls {what}"),
                    Some(n) => format!("data race: a parallel loop calls a function value, which may be '{n}', and that calls {what}"),
                }).hint(hint);
                return Err(if at == inside { e } else { e.note("it is called here", inside) }.note("the parallel loop is here", s.sp));
            }
            let mut race = false;
            for (ty, bits) in cx.sum.mutates.clone() {
                race |= bits & (SHARED | ENV) != 0;
                for (k, t) in outer.iter().enumerate() {
                    // the changed object has the type `ty`: it is not the captured one, or part of it, when that cannot hold such an object
                    race |= bits & (own_bit(k) | reach_bit(k)) != 0 && (k >= 30 || self.may_be_in(ty, *t));
                }
            }
            if !race {
                self.element_reads(b, *var, *first_inner, s.sp, body, reductions, &whole)?;
            } else {
                let (what, at) = cx.sum.why.clone().unwrap_or(("this changes shared data".into(), s.sp));
                let mut e = Error::new(at, format!("data race: {what} inside a parallel loop"))
                    .hint(if what.starts_with("storing a ") {
                        "only numbers can be stored like this; to build other results use: out = parallel [f(i) for i in range(n)]"
                    } else {
                        "write results to 'out[i]' at the loop index, accumulate numbers with '+=', or build new objects inside the loop"
                    });
                if let Some(site) = cx.sum.site.filter(|x| *x != at) {
                    e = e.note("the change happens here", site);
                }
                return Err(e.note("the parallel loop is here", s.sp));
            }
        }
        Ok(())
    }

    /// A list whose element `i` is written by iteration `i` must not be used any other way in the loop.
    fn element_reads(&mut self, b: &[TS], var: LocalId, inner: LocalId, at: Span, body: &Body, reductions: &[(LocalId, crate::ast::BinOp)], whole: &Cx) -> Res<()> {
        let mut written = BTreeSet::new();
        let c = &*self.c;
        walk::deep(b, &mut |_| {}, &mut |s| {
            if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k {
                if let Some((l, _)) = element_store(c, p) {
                    if l < inner {
                        written.insert(l);
                    }
                }
            }
        });
        // out[i].method() may change the element too
        let mut calls: Vec<(InstId, LocalId)> = vec![];
        walk::deep(b, &mut |e| if let TX::Call(i, a) = &e.k {
            if let Some((l, _)) = a.first().and_then(|a| element_store(c, a)) {
                if l < inner {
                    calls.push((*i, l));
                }
            }
        }, &mut |_| {});
        for (i, l) in calls {
            if self.self_by_ptr(i) && self.summary(i).all() & own_bit(0) != 0 {
                written.insert(l);
            }
        }
        let arrays = self.array_reads(b, var, inner, at)?;
        // functions called in the loop may use the same variables
        let busy: Vec<LocalId> = written.iter().chain(&arrays).copied().chain(reductions.iter().map(|r| r.0)).collect();
        let globals: Vec<(u32, LocalId)> = self.c.par_globals.iter().filter(|(s, l, _)| *s == at && busy.contains(l)).map(|(_, l, g)| (*g, *l)).collect();
        let mut called: Vec<(InstId, Span)> = vec![];
        let mut shown: Vec<(Ty, Span)> = vec![];
        let mut used: Vec<(LocalId, Span)> = vec![];
        let virts = &self.c.virts;
        walk::deep(b, &mut |e| match &e.k {
            TX::Call(i, _) | TX::New(Some(i), ..) | TX::CallItem(i, ..) => called.push((*i, e.sp)),
            TX::CallVirt(v, _) => called.extend(virts[*v as usize].impls.iter().map(|x| (x.1, e.sp))),
            TX::Op(_, a) => shown.extend(a.iter().map(|x| (x.ty, x.sp))),
            TX::FStr(p) => shown.extend(p.iter().filter_map(|p| if let FP::Val(v, ..) = p { Some((v.ty, v.sp)) } else { None })),
            TX::Cmp(_, a, _) => shown.push((a.ty, a.sp)),
            TX::Local(l) if *l < inner => used.push((*l, e.sp)),
            _ => {}
        }, &mut |_| {});
        for (t, sp) in shown {
            called.extend(self.hidden_calls(t).into_iter().map(|i| (i, sp)));
        }
        let race = |what: String, n: &str, sp: Span| Err(Error::new(sp, format!("data race: {what} '{n}' while other iterations of this parallel loop change it"))
            .hint("read from a copy, or write the results to a new list").note("the parallel loop is here", at));
        for (i, sp) in called {
            let read = self.summary(i).globals;
            if let Some((_, l)) = globals.iter().find(|(g, _)| read.iter().any(|u| u.0 == *g)) {
                let f = self.c.insts[i as usize].def.name.clone();
                return race(format!("'{f}' may read"), &body.locals[*l as usize].name, sp);
            }
        }
        // another variable that may lead to a written list
        let copies: Vec<(LocalId, u32)> = self.c.par_globals.iter().filter(|(s, ..)| *s == at).map(|(_, l, g)| (*l, *g)).collect();
        let group = |l: LocalId| copies.iter().find(|c| c.0 == l).map(|c| self.links.get(&c.1).copied().unwrap_or(c.1));
        let mut related: Vec<(LocalId, LocalId, Span)> = vec![];
        for w in written.iter().chain(&arrays) {
            for (l, sp) in &used {
                let same = whole.find(*l as usize) == whole.find(*w as usize) || (group(*l).is_some() && group(*l) == group(*w));
                if l != w && same {
                    related.push((*l, *w, *sp));
                }
            }
        }
        for (l, w, sp) in related {
            let t = self.c.t.sh(body.locals[w as usize].ty);
            if self.reach_types(body.locals[l as usize].ty).is_none_or(|ts| ts.contains(&t)) || arrays.contains(&w) {
                return race(format!("'{}' may lead to", body.locals[l as usize].name), &body.locals[w as usize].name, sp);
            }
        }
        if written.is_empty() {
            return Ok(());
        }
        let (mut uses, mut fine): (HashMap<LocalId, Vec<Span>>, HashMap<LocalId, usize>) = Default::default();
        walk::deep(
            b,
            &mut |e| {
                match &e.k {
                    TX::Local(l) if written.contains(l) => uses.entry(*l).or_default().push(e.sp),
                    TX::Index(b, i) if matches!(i.k, TX::Local(x) if x == var) => {
                        if let TX::Local(l) = b.k {
                            *fine.entry(l).or_default() += 1;
                        }
                    }
                    TX::Op("len", v) => {
                        if let TX::Local(l) = v[0].k {
                            *fine.entry(l).or_default() += 1;
                        }
                    }
                    _ => {}
                }
            },
            &mut |_| {},
        );
        for (l, v) in uses {
            if v.len() > fine.get(&l).copied().unwrap_or(0) {
                return Err(Error::new(v[v.len() - 1], "data race: this list is written by other iterations of the parallel loop")
                    .hint("read only the element at the loop index, or write the results to a second list")
                    .note("the parallel loop is here", at));
            }
        }
        Ok(())
    }

    /// Arrays of the module gpu from outside of which the loop writes elements. Every round may use only those that have the loop variable at one and the same place of their index,
    /// in writing and in reading.
    fn array_reads(&mut self, b: &[TS], var: LocalId, inner: LocalId, at: Span) -> Res<BTreeSet<LocalId>> {
        let whose = |p: &TE| match card_element(p) {
            Some((TE { k: TX::Local(l), .. }, _)) if *l < inner => Some(*l),
            _ => None,
        };
        let mut written = BTreeSet::new();
        walk::deep(b, &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { written.extend(whose(p)); });
        if written.is_empty() {
            return Ok(written);
        }
        let (mut places, mut uses): (HashMap<LocalId, u32>, HashMap<LocalId, (Vec<Span>, usize)>) = Default::default();
        let c = &*self.c;
        walk::deep(b, &mut |e| {
            match &e.k {
                TX::Local(l) if written.contains(l) => uses.entry(*l).or_default().0.push(e.sp),
                TX::Index(..) => if let (Some(l), Some((_, k))) = (whose(e), card_element(e)) {
                    *places.entry(l).or_insert(!0) &= places_of(k, var);
                    let mut n = 0;
                    walk::deep_expr(e, &mut |x| n += matches!(x.k, TX::Local(y) if y == l) as usize);
                    uses.entry(l).or_default().1 += n;
                },
                // its length and its shape never change
                TX::Field(x, ..) if !matches!(c.t.k(e.ty), TyK::File) => if let TX::Local(l) = x.k { uses.entry(l).or_default().1 += 1; },
                TX::Call(i, a) if matches!(c.insts[*i as usize].def.name.as_str(), "__len__" | "size" | "ndim") => if let Some(TX::Local(l)) = a.first().map(|x| &x.k) { uses.entry(*l).or_default().1 += 1; },
                _ => {}
            }
        }, &mut |_| {});
        for l in &written {
            let (all, fine) = &uses[l];
            if all.len() > *fine || places.get(l).is_some_and(|p| *p == 0) {
                return Err(Error::new(all[all.len() - 1], "data race: this array is written by other iterations of the parallel loop")
                    .hint("read only elements that have the loop index at the same place, or write the results to a second array").note("the parallel loop is here", at));
            }
        }
        Ok(written)
    }

    // ---------------------------------------------------------------- abstract interpretation

    /// Types of the objects reachable from a value of type `t`; None when that cannot be told (function values).
    fn reach_types(&mut self, t: Ty) -> Option<BTreeSet<Ty>> {
        let mut seen = BTreeSet::new();
        let mut todo = vec![t];
        while let Some(x) = todo.pop() {
            let x = self.c.t.sh(x);
            if !seen.insert(x) {
                continue;
            }
            match self.c.t.k(x).clone() {
                TyK::Fn(..) | TyK::Iter(_) | TyK::Var(_) | TyK::Ptr => return None,
                TyK::Item(i) => todo.extend(self.c.items[i as usize].captures.iter().map(|c| c.ty)),
                TyK::Adt(..) => {
                    let Ok(ci) = self.c.class_inst(x) else { return None };
                    // (addresses in objects of the library are those of constants: `_loc` of an exception)
                    let std = self.of_library(x);
                    todo.extend(self.c.class_insts[ci].fields.iter().enumerate().filter(|(k, f)| !(*k < std && matches!(self.c.t.k(f.ty), TyK::Ptr))).map(|(_, f)| f.ty));
                    todo.extend(self.c.class_insts[ci].variants.iter().flat_map(|v| v.1.iter().map(|f| f.1)));
                    // a value of this type may be any subclass
                    for u in self.c.class_insts.iter().map(|c| c.ty).collect::<Vec<_>>() {
                        if !seen.contains(&u) && self.c.is_sub(u, x).unwrap_or(true) {
                            todo.push(u);
                        }
                    }
                }
                _ => todo.extend(self.c.t.children(x)),
            }
        }
        Some(seen)
    }

    /// Can an object of static type `m` be one of the objects reachable from captured variables of type `t`?
    fn may_be_in(&mut self, m: Option<Ty>, t: Ty) -> bool {
        let Some(m) = m else { return true };
        let Some(ts) = self.reach_types(t) else { return true };
        let class = self.c.adt(m).is_some();
        ts.into_iter().any(|x| x == self.c.t.sh(m) || (class && self.c.adt(x).is_some() && (self.c.is_sub(m, x).unwrap_or(true) || self.c.is_sub(x, m).unwrap_or(true))))
    }

    /// A generator that goes on may change what it has given away: with it all types change that it yields.
    fn also_changed(&mut self, ty: Option<Ty>) -> Vec<Option<Ty>> {
        let Some(t) = ty.map(|t| self.c.t.sh(t)) else { return vec![None] };
        let TyK::Iter(x) = *self.c.t.k(t) else { return vec![Some(t)] };
        match self.reach_types(x) {
            Some(v) => v.into_iter().map(Some).chain([Some(t)]).collect(),
            None => vec![None],
        }
    }

    /// Records that the object `e` (or something it leads to) changes.
    fn mutate_at(&mut self, cx: &mut Cx, o: Bits, e: &TE, ty: Option<Ty>, what: &str, sp: Span) {
        if o & SHARED != 0 {
            if let Some(g) = root_global(cx, e) {
                self.touched.insert(g);
                self.mutate(cx, SHARED, Some(UNIT), what, sp);
                return self.mutate(cx, o & !SHARED, ty, what, sp);
            }
        }
        self.mutate(cx, o, ty, what, sp);
    }

    fn mutate(&mut self, cx: &mut Cx, o: Bits, ty: Option<Ty>, what: &str, sp: Span) {
        if o != 0 && cx.sum.site.is_none() {
            cx.sum.site = Some(sp);
        }
        if (o & SHARED != 0 || (cx.par.is_some() && o != 0)) && cx.sum.why.is_none() {
            cx.sum.why = Some((what.to_string(), sp));
        }
        if o != 0 {
            for ty in self.also_changed(ty) {
                *cx.sum.mutates.entry(ty).or_default() |= o;
            }
        }
    }

    /// Variables whose objects the value of `e` may be, contain or lead to.
    fn roots(&mut self, e: &TE, out: &mut Vec<LocalId>) {
        if !self.mutable(e.ty) {
            return;
        }
        match &e.k {
            TX::Local(l) => out.push(*l),
            TX::Global { id, .. } => out.extend(self.as_locals.get(id)),
            TX::Walrus(l, v) => {
                out.push(*l);
                self.roots(v, out);
            }
            TX::Block(_, r) => self.roots(r, out),
            _ if self.makes_copy(e) && self.flat(e.ty) => {}
            // of the arguments, only those the result leads to
            TX::Call(i, a) => {
                let r = self.summary(*i).returns.all();
                a.iter().enumerate().filter(|(k, _)| r & (own_bit(*k) | reach_bit(*k)) != 0).for_each(|(_, x)| self.roots(x, out));
            }
            TX::New(Some(i), a, d) => {
                let r = self.summary(*i).links.first().copied().unwrap_or(!0);
                a.iter().enumerate().filter(|(k, _)| r & (own_bit(*k + 1) | reach_bit(*k + 1)) != 0).for_each(|(_, x)| self.roots(x, out));
                d.iter().for_each(|x| self.roots(&x.1, out));
            }
            _ => {
                let mut kids: Vec<*const TE> = vec![];
                walk::walk_expr(e, &mut |x| kids.push(x), &mut |_| {});
                // SAFETY: the pointers refer into `e`.
                kids.into_iter().for_each(|k| self.roots(unsafe { &*k }, out));
            }
        }
    }

    /// `target` now also leads to everything `v` is and leads to.
    fn absorb(&mut self, cx: &mut Cx, target: &TE, v: &TE, o: Origin) {
        if self.apart && self.expr(cx, target).own & SHARED != 0 {
            return;
        }
        let (mut a, mut b) = (vec![], vec![]);
        self.roots(target, &mut a);
        self.roots(v, &mut b);
        for l in &a {
            cx.add(*l, Origin { own: 0, reach: o.all() });
            b.iter().for_each(|r| cx.union(*l, *r));
        }
    }

    fn block(&mut self, cx: &mut Cx, b: &[TS]) {
        for s in b {
            self.stmt(cx, s);
        }
    }

    fn use_global(&mut self, cx: &mut Cx, id: u32, sp: Span) {
        if !cx.sum.globals.iter().any(|x| x.0 == id) {
            cx.sum.globals.push((id, sp));
        }
    }

    /// Records a store of `v` (None: a change in place) to `p`. `direct` is false when only part of `p` changes.
    fn store(&mut self, cx: &mut Cx, p: &TE, v: Option<(&TE, Origin)>, direct: bool, sp: Span) {
        match &p.k {
            TX::Local(l) => {
                if let Some((v, o)) = v {
                    if direct { cx.add(*l, o) } else { cx.add(*l, Origin { own: 0, reach: o.all() }) }
                    let mut r = vec![];
                    self.roots(v, &mut r);
                    r.into_iter().for_each(|r| cx.union(*l, r));
                }
                if matches!(cx.stores[*l as usize], Store::EnvCell(_)) || !direct && matches!(cx.stores[*l as usize], Store::Env(_)) {
                    self.mutate(cx, ENV, None, "assigning a variable shared with other closures", sp);
                }
                if !direct {
                    if cx.self_ptr && *l == 0 {
                        self.mutate(cx, own_bit(0), None, "", sp);
                    }
                    if cx.par.is_some_and(|(_, inner)| *l < inner) {
                        self.mutate(cx, SHARED, None, "changing an outer struct variable", sp);
                    }
                }
            }
            TX::Global { id, .. } if self.as_locals.contains_key(id) => {
                let l = TE { k: TX::Local(self.as_locals[id]), ty: p.ty, sp };
                self.store(cx, &l, v, direct, sp);
            }
            TX::Global { id, .. } => {
                let n = self.c.globals[*id as usize].name.clone();
                self.use_global(cx, *id, sp);
                self.mutate(cx, SHARED, Some(UNIT), &format!("assigning the global '{n}'"), sp);
            }
            _ => {
                // out[i] = value at the loop index is the sanctioned way to produce results
                if let (Some((var, inner)), Some((l, elem))) = (cx.par, element_store(self.c, p)) {
                    if l < inner && matches!(elem, TX::Local(x) if *x == var) && !self.mutable(p.ty) && self.c.has_refs(p.ty).is_ok_and(|r| !r) {
                        return;
                    }
                    if l < inner && matches!(elem, TX::Local(x) if *x == var) {
                        // the object lives in the heap of the thread that made it
                        let what = format!("storing a {} in a list that all threads share", self.c.t.show(p.ty));
                        return self.mutate(cx, SHARED, None, &what, sp);
                    }
                }
                if let Some((a, at)) = card_element(p) {
                    // an array of the module gpu: what changes is the array (see `element` in check/stmts.rs)
                    self.expr(cx, at);
                    let o = self.expr(cx, a);
                    if cx.par.is_some_and(|(var, inner)| matches!(a.k, TX::Local(l) if l < inner) && own_place(at, var)) {
                        return;
                    }
                    for ty in self.same_memory(a.ty) {
                        self.mutate_at(cx, o.all(), a, Some(ty), "changing an array that other threads can see", sp); // (its memory: another array may have it, too)
                    }
                    return;
                }
                let b = match &p.k {
                    TX::Field(b, ..) | TX::Index(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::TupleGet(b, _) | TX::VariantField(b, ..) => b,
                    _ => return self.store_elsewhere(cx, p, v, direct, sp),
                };
                // what finds the element runs too, also when the element is a struct and the store goes on to its container
                if let TX::Index(_, i) = &p.k {
                    self.expr(cx, i);
                }
                if matches!(p.k, TX::Unwrap(..) | TX::Cast(..) | TX::TupleGet(..)) || self.is_struct(b.ty) {
                    return self.store(cx, b, v, false, sp); // part of a value: the store goes to wherever that value lives
                }
                if matches!(p.k, TX::VariantField(..)) {
                    self.store(cx, b, v, false, sp);
                }
                let o = self.expr(cx, b);
                self.mutate_at(cx, o.own, b, Some(b.ty), "changing an object that other threads can see", sp);
                if let Some((v, o)) = v {
                    self.absorb(cx, b, v, o);
                }
                // a dict holds its keys as well
                if let TX::Index(_, i) = &p.k {
                    if matches!(self.c.t.k(b.ty), TyK::Dict(..)) {
                        let o = self.expr(cx, i);
                        self.absorb(cx, b, i, o);
                    }
                }
            }
        }
    }
    /// What a C function that changes a value of this type changes: all that it leads to, or only the object itself and its type
    fn written_by_c(&mut self, t: Ty) -> (bool, Option<Ty>) {
        let t = if let TyK::Opt(x) = *self.c.t.k(t) { x } else { t };
        match self.c.t.k(t).clone() {
            TyK::File => (false, Some(t)),
            TyK::List(x) if !self.mutable(x) => (false, Some(t)),
            _ => (true, None),
        }
    }
    /// The types whose values can have the memory of an array of this type: `reshape` gives the same numbers another shape.
    fn same_memory(&mut self, t: Ty) -> Vec<Ty> {
        let Some((d, _)) = self.c.adt(t) else { return vec![t] };
        self.c.class_insts.iter().map(|c| c.ty).filter(|x| self.c.adt(*x).is_some_and(|(e, _)| e == d)).chain([t]).collect()
    }
    /// A store to a place that is not a part of an object or of a value. Only what is known to be a value of its own may be left out: whatever is not named
    /// here may be seen by others.
    fn store_elsewhere(&mut self, cx: &mut Cx, p: &TE, v: Option<(&TE, Origin)>, direct: bool, sp: Span) {
        match &p.k {
            TX::Op("local.checked", a) => self.store(cx, &a[0], v, direct, sp),
            TX::Some(a) | TX::Num(a) => self.store(cx, a, v, direct, sp),
            TX::Walrus(l, _) => {
                let me = TE { k: TX::Local(*l), ty: p.ty, sp };
                self.store(cx, &me, v, direct, sp);
            }
            TX::Block(_, r) => self.store(cx, r, v, direct, sp),
            TX::Cond(_, a, b) | TX::Coalesce(a, b) => {
                self.store(cx, a, v, direct, sp);
                self.store(cx, b, v, direct, sp);
            }
            TX::EnvGet(..) | TX::SelfItem => self.mutate(cx, ENV, None, "changing a variable shared with other closures", sp),
            // what a call, a constructor or an operation returns
            TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallExtern(..) | TX::CallFn(..) | TX::New(..) | TX::Tuple(..) | TX::List(..) | TX::Set(..) | TX::Dict(..) | TX::Variant(..)
            | TX::MakeItem(..) | TX::Bin(..) | TX::Neg(..) | TX::Inv(..) | TX::Slice(..) | TX::Int(..) | TX::Float(..) | TX::Str(..) | TX::Bytes(..) | TX::Bool(..) | TX::None | TX::FStr(..) | TX::Op(..) => {}
            _ => self.mutate(cx, SHARED, None, "changing something that other threads may see", sp),
        }
    }
    fn is_struct(&self, t: Ty) -> bool {
        self.c.kind_of(t) == Some(ClassKind::Struct) || matches!(self.c.t.k(t), TyK::Opt(x) if self.c.kind_of(*x) == Some(ClassKind::Struct))
    }

    fn stmt(&mut self, cx: &mut Cx, s: &TS) {
        if let SX::Set(TE { k: TX::Local(l), .. }, TE { k: TX::Global { id, .. }, .. }) = &s.k {
            if self.c.par_globals.iter().any(|(_, x, g)| x == l && g == id) {
                cx.copies.insert(*l, *id);
            }
        }
        match &s.k {
            SX::Set(p, v) | SX::Aug(p, _, v) => {
                self.keep(cx, p, Some(v).filter(|_| matches!(s.k, SX::Set(..))));
                let o = self.expr(cx, v);
                if let TX::Index(b, i) = &p.k {
                    let bo = self.expr(cx, b);
                    let io = self.expr(cx, i);
                    if matches!(self.c.t.k(b.ty), TyK::Dict(..)) {
                        self.implicit(cx, i, bo.or(io)); // hashing and comparing keys
                    }
                }
                self.store(cx, p, Some((v, o)), true, s.sp);
            }
            SX::For(src, b, e) => {
                for x in src {
                    self.keep_source(cx, x);
                    let mut o = Origin::default();
                    let mut roots = vec![];
                    for y in &x.e {
                        let one = self.expr(cx, y);
                        if matches!(x.kind, Src::Iter | Src::File) {
                            self.mutate(cx, one.own, Some(y.ty), "advancing a shared iterator", s.sp);
                        }
                        o = o.or(one);
                        self.roots(y, &mut roots);
                    }
                    for v in &x.vars {
                        if *v != u32::MAX {
                            cx.add(*v, Origin { own: o.reach, reach: o.reach });
                            roots.iter().for_each(|r| cx.union(*v, *r));
                        }
                    }
                }
                self.block(cx, b);
                self.block(cx, e);
            }
            SX::Return(Some(e)) | SX::Yield(e) => {
                self.keep_result(cx, e, matches!(s.k, SX::Yield(_)));
                let o = self.expr(cx, e);
                cx.sum.returns = cx.sum.returns.or(o);
            }
            SX::Try { body, handlers, orelse, finally } => {
                self.block(cx, body);
                for h in handlers {
                    if let Some(v) = h.var {
                        self.keep_var(cx, v);
                        // the exception may carry anything
                        cx.add(v, Origin { own: SHARED, reach: SHARED });
                    }
                    self.block(cx, &h.body);
                }
                self.block(cx, orelse);
                self.block(cx, finally);
            }
            _ => {
                if let (true, SX::ParFor { captures, .. }) = (self.strict, &s.k) {
                    for l in captures {
                        let o = cx.get(*l);
                        self.mutate(cx, o.all(), None, "a parallel loop may write into it", s.sp);
                    }
                }
                // The rounds store numbers in older objects, nothing else (see `parallel_loops`), and what a thread sends back is a copy in memory of
                // its own (a parcel). Memory of the graphics card may stay tied to a list.
                if matches!(&s.k, SX::ParFor { gpu, .. } if gpu.is_some() || cx.own_vars.is_some()) {
                    cx.sum.keeps |= SHARED;
                }
                let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
                walk::walk(s, &mut |e| es.push(e), &mut |b| bs.push(b));
                // SAFETY: the pointers refer into `s`, which outlives this loop.
                for e in es {
                    self.expr(cx, unsafe { &*e });
                }
                for b in bs {
                    self.block(cx, unsafe { &*b });
                }
            }
        }
    }

    fn call(&mut self, cx: &mut Cx, i: InstId, args: &[&TE], env: Option<&TE>, sp: Span) -> Origin {
        let os: Vec<Origin> = args.iter().map(|a| self.expr(cx, a)).collect();
        let eo = env.map(|e| self.expr(cx, e)).unwrap_or_default();
        let s = self.summary(i);
        let by_ptr = self.self_by_ptr(i);
        let map = |m: Bits, skip_self: bool| -> Bits {
            let mut o = m & SHARED;
            if m & ENV != 0 {
                o |= eo.all();
            }
            for (k, x) in os.iter().enumerate() {
                if m & own_bit(k) != 0 && !(k == 0 && skip_self) {
                    o |= x.own;
                }
                if m & reach_bit(k) != 0 {
                    o |= x.reach;
                }
            }
            o
        };
        self.inherit(cx, &s, sp);
        cx.sum.keeps |= map(s.keeps, by_ptr);
        if by_ptr && s.keeps & own_bit(0) != 0 {
            self.keep_at(cx, args[0]);
        }
        if !s.mutates.is_empty() {
            let name = self.c.insts[i as usize].def.name.clone();
            if let (true, Some(w), None) = (s.all() & SHARED != 0, &s.why, &cx.sum.why) {
                cx.sum.why = Some(w.clone());
            }
            let what = format!("'{name}' changes an object that other threads can see");
            for (ty, bits) in &s.mutates {
                let hit = map(*bits, by_ptr);
                if hit != 0 && cx.sum.site.is_none() {
                    cx.sum.site = s.site;
                }
                // a table passed as an argument is known by name
                let mut rest = *bits;
                for (k, a) in args.iter().enumerate() {
                    let mine = bits & (own_bit(k) | reach_bit(k));
                    if k < 30 && mine != 0 && map(mine, by_ptr) & SHARED != 0 && root_global(cx, a).is_some() {
                        rest &= !mine;
                        self.mutate_at(cx, map(mine, by_ptr), a, *ty, &what, sp);
                    }
                }
                self.mutate(cx, map(rest, by_ptr), *ty, &what, sp);
            }
            if by_ptr && s.all() & own_bit(0) != 0 {
                self.store(cx, args[0], None, false, sp);
            }
        }
        // an argument may now lead to other ones
        for (k, bits) in s.links.iter().enumerate() {
            let me = if k + 1 == s.links.len() { env } else { args.get(k).copied() };
            let Some(me) = me else { continue };
            let o = Origin { own: 0, reach: map(*bits, false) };
            for (j, b) in args.iter().enumerate() {
                if j != k && bits & (own_bit(j) | reach_bit(j)) != 0 {
                    self.absorb(cx, me, b, o);
                }
            }
            if let (Some(e), true) = (env, bits & ENV != 0 && k + 1 < s.links.len()) {
                self.absorb(cx, me, e, o);
            }
            if bits & SHARED != 0 {
                let mut r = vec![];
                self.roots(me, &mut r);
                r.iter().for_each(|l| cx.add(*l, o));
            }
        }
        if self.c.insts[i as usize].is_gen {
            // a new generator object that keeps its arguments
            return Origin { own: 0, reach: os.iter().fold(eo, |a, b| a.or(*b)).all() | (s.returns.all() & SHARED) };
        }
        Origin { own: map(s.returns.own, false), reach: map(s.returns.reach, false) }
    }

    /// Origin of the value; records mutations on the way.
    fn expr(&mut self, cx: &mut Cx, e: &TE) -> Origin {
        let sp = e.sp;
        let fresh = |reach: Bits| Origin { own: 0, reach };
        let part = |o: Origin| Origin { own: o.reach, reach: o.reach };
        let everything = Origin { own: SHARED, reach: SHARED };
        let o = match &e.k {
            TX::Local(l) => cx.get(*l),
            TX::SelfItem => Origin { own: ENV, reach: ENV },
            TX::Global { id, .. } if self.as_locals.contains_key(id) => cx.get(self.as_locals[id]),
            TX::Global { id, .. } => {
                if !self.global_is_const(*id) {
                    self.use_global(cx, *id, sp);
                }
                everything
            }
            TX::Walrus(l, v) => {
                let o = self.expr(cx, v);
                let me = TE { k: TX::Local(*l), ty: e.ty, sp };
                self.keep(cx, &me, Some(v));
                self.store(cx, &me, Some((v, o)), true, sp);
                o
            }
            TX::WalrusGlobal(id, v) => {
                cx.sum.keeps |= SHARED;
                self.expr(cx, v);
                self.use_global(cx, *id, sp);
                self.mutate(cx, SHARED, None, "assigning a global variable", sp);
                everything
            }
            TX::Field(b, ..) | TX::TupleGet(b, _) | TX::VariantField(b, ..) => part(self.expr(cx, b)),
            TX::EnvGet(b, ..) => part(self.expr(cx, b)),
            TX::Index(b, i) => {
                let o = self.expr(cx, b);
                let io = self.expr(cx, i);
                if matches!(self.c.t.k(b.ty), TyK::Dict(..)) {
                    self.implicit(cx, i, o.or(io));
                }
                part(o)
            }
            TX::Slice(b, p) => {
                let o = self.expr(cx, b);
                p.iter().flatten().for_each(|x| {
                    self.expr(cx, x);
                });
                fresh(if self.flat(e.ty) { 0 } else { o.reach })
            }
            TX::Cmp(_, a, b) => {
                let (x, y) = (self.expr(cx, a), self.expr(cx, b));
                self.implicit(cx, a, x.or(y));
                self.implicit(cx, b, x.or(y));
                Origin::default()
            }
            TX::FStr(p) => {
                for x in p {
                    if let FP::Val(v, _, spec) = x {
                        let o = self.expr(cx, v);
                        self.implicit(cx, v, o);
                        if let Some(s) = spec {
                            self.expr(cx, s);
                        }
                    }
                }
                Origin::default()
            }
            TX::Bin(_, a, b) => {
                let (x, y) = (self.expr(cx, a), self.expr(cx, b));
                fresh(x.reach | y.reach)
            }
            TX::Cond(c, a, b) => {
                self.expr(cx, c);
                self.expr(cx, a).or(self.expr(cx, b))
            }
            TX::Coalesce(a, b) => self.expr(cx, a).or(self.expr(cx, b)),
            TX::Some(a) | TX::Unwrap(a, _) | TX::Cast(a, _) | TX::Num(a) => self.expr(cx, a),
            TX::Call(i, a) => self.call(cx, *i, &a.iter().collect::<Vec<_>>(), None, sp),
            TX::CallItem(i, env, a) => {
                if self.c.insts[*i as usize].item.is_none() {
                    // bound method: the receiver is inside the environment
                    let mut v: Vec<&TE> = vec![env];
                    v.extend(a.iter());
                    let s = self.summary(*i);
                    if s.keeps & own_bit(0) != 0 {
                        cx.sum.keeps |= SHARED;
                    }
                    if s.all() & own_bit(0) != 0 {
                        let o = self.expr(cx, env);
                        self.mutate(cx, o.all(), None, "this method changes an object that other threads can see", sp);
                    }
                    self.call(cx, *i, &v, None, sp)
                } else {
                    self.call(cx, *i, &a.iter().collect::<Vec<_>>(), Some(env), sp)
                }
            }
            TX::CallVirt(v, a) => {
                let impls: Vec<InstId> = self.c.virts[*v as usize].impls.iter().map(|x| x.1).collect();
                let args: Vec<&TE> = a.iter().collect();
                impls.into_iter().fold(Origin::default(), |o, i| o.or(self.call(cx, i, &args, None, sp)))
            }
            TX::CallExtern(i, a) => {
                let os: Vec<Origin> = a.iter().map(|x| self.expr(cx, x)).collect();
                let address = |f: &Self, t: Ty| matches!(f.c.t.k(t), TyK::Ptr);
                let o = a.iter().zip(&os).filter(|(x, _)| !address(self, x.ty)).fold(Origin::default(), |o, (_, x)| o.or(*x));
                if !self.c.for_threads(*i) {
                    cx.sum.unguarded.get_or_insert((*i, sp));
                }
                // (A few loops of the library itself, see `check`, give each iteration a piece of a list and call C functions for it; what these do counts for every loop of a program.)
                if !self.library {
                    for (k, x) in a.iter().enumerate() {
                        let l = behind(x).unwrap_or(x);
                        if self.mutable(l.ty) && self.c.c_changes(*i, k) {
                            let (deep, ty) = self.written_by_c(l.ty);
                            let what = match ty.or(matches!(self.c.t.k(l.ty), TyK::Ptr).then_some(l.ty)).map(|t| self.c.t.k(t)) {
                                Some(TyK::File) => "the file has one position for all threads",
                                Some(TyK::List(_) | TyK::Ptr) => "a C function changes a list that other threads can see",
                                _ => "a C function changes something that other threads can see",
                            };
                            self.mutate_at(cx, if deep { os[k].all() } else { os[k].own }, l, ty, what, sp);
                        }
                    }
                    // it may call the functions that it gets
                    for t in a.iter().flat_map(|x| self.functions_in(x.ty)).collect::<Vec<_>>() {
                        if !cx.sum.fn_calls.iter().any(|x| x.0 == t) {
                            cx.sum.fn_calls.push((t, sp));
                        }
                        self.mutate(cx, SHARED, None, "giving a function value to a C function (its effects are unknown)", sp);
                    }
                }
                if !self.is_kernel(*i) {
                    cx.sum.keeps |= o.all();
                } else if self.strict {
                    for x in a {
                        let one = self.expr(cx, x);
                        self.mutate(cx, one.all(), Some(x.ty), "a function of the library may write into it", sp);
                    }
                }
                // (an address that it returns may be one that it got)
                if address(self, e.ty) { os.iter().fold(Origin::default(), |o, x| o.or(*x)) } else { o }
            }
            TX::CallFn(f, a) => {
                let known = self.values.as_ref().and_then(|v| v.get(&self.c.t.sh(f.ty)).cloned());
                if known.is_none_or(|v| v.into_iter().any(|i| self.summary(i).keeps != 0)) {
                    cx.sum.keeps |= SHARED;
                }
                self.expr(cx, f);
                let mut types = Some(BTreeSet::from([UNIT]));
                for x in a {
                    self.expr(cx, x);
                    types = match (types, self.reach_types(x.ty)) {
                        (Some(mut a), Some(b)) => {
                            a.extend(b);
                            Some(a)
                        }
                        _ => None,
                    };
                }
                let t = self.c.t.sh(f.ty);
                if !cx.sum.fn_calls.iter().any(|x| x.0 == t) {
                    cx.sum.fn_calls.push((t, sp));
                }
                // it may change its arguments; what else it changes shows in the summary of the function itself
                let what = "calling a function value (its effects are unknown)";
                if self.strict {
                    for x in a {
                        let o = self.expr(cx, x);
                        self.mutate(cx, o.all(), Some(x.ty), what, sp);
                    }
                    types = Some(BTreeSet::new());
                }
                match types {
                    Some(v) => v.into_iter().for_each(|t| self.mutate(cx, SHARED, Some(t), what, sp)),
                    None => self.mutate(cx, SHARED, None, what, sp),
                }
                everything
            }
            TX::New(Some(i), a, d) => {
                // parameter 0 is the new object itself
                let links = self.summary(*i).links.first().copied().unwrap_or(!0);
                let mut os = links & SHARED;
                for (k, x) in a.iter().enumerate() {
                    let o = self.expr(cx, x);
                    if links & own_bit(k + 1) != 0 {
                        os |= o.all();
                    }
                    if links & reach_bit(k + 1) != 0 {
                        os |= o.reach;
                    }
                }
                d.iter().for_each(|x| os |= self.expr(cx, &x.1).all());
                let me = TE { k: TX::None, ty: e.ty, sp };
                let mut v: Vec<&TE> = vec![&me];
                v.extend(a.iter());
                self.call(cx, *i, &v, None, sp);
                fresh(os)
            }
            TX::New(None, a, _) | TX::List(a) | TX::Tuple(a) | TX::Variant(_, a) | TX::MakeItem(_, a) => {
                if matches!(e.k, TX::MakeItem(..)) {
                    self.keep_cells(cx, a);
                }
                let o = a.iter().fold(0, |o, x| o | self.expr(cx, x).all());
                fresh(o)
            }
            TX::Set(a) => {
                let mut o = 0;
                for x in a {
                    let one = self.expr(cx, x);
                    self.implicit(cx, x, one);
                    o |= one.all();
                }
                fresh(o)
            }
            TX::Dict(a) => {
                let mut o = 0;
                for (k, v) in a {
                    let one = self.expr(cx, k);
                    self.implicit(cx, k, one);
                    o |= one.all() | self.expr(cx, v).all();
                }
                fresh(o)
            }
            TX::Block(b, r) => {
                self.block(cx, b);
                self.expr(cx, r)
            }
            TX::Op("local.checked", a) => self.expr(cx, &a[0]), // the variable itself, not something new
            // to take a value away is a change like any other
            TX::Op("field.del" | "name.del", a) => {
                a.iter().for_each(|x| {
                    self.expr(cx, x);
                });
                self.store(cx, &a[0], None, true, sp);
                Origin::default()
            }
            TX::Op("list.ptr", a) => self.expr(cx, &a[0]), // whoever has the address has the list
            TX::Op(n, a) => {
                let os: Vec<Origin> = a.iter().map(|x| self.expr(cx, x)).collect();
                let all = os.iter().fold(Origin::default(), |x, y| x.or(*y));
                if !matches!(*n, "len" | "list.append" | "list.put" | "list.pop" | "cstr" | "never") {
                    a.iter().for_each(|x| self.implicit(cx, x, all));
                }
                if n.starts_with("py.") {
                    cx.sum.python.get_or_insert(sp);
                    self.mutate(cx, SHARED, Some(UNIT), "using Python, which works on the main thread only,", sp);
                }
                let mutator = CHANGES_FIRST.contains(n);
                if !mutator && !regions::only_reads(n) && !CHANGES_NOTHING.contains(n) && !["gpu.", "par.", "py.", "cores."].iter().any(|p| n.starts_with(p)) {
                    let what = format!("'{n}' may change something that other threads can see");
                    for (x, o) in a.iter().zip(&os) {
                        self.mutate_at(cx, o.own, x, Some(x.ty), &what, sp);
                    }
                }
                // the results of a parallel loop: parcels go into a list that the loop has made, and become new objects there. Sorting puts the
                // elements into another order, in the memory where they are.
                cx.sum.keeps |= if matches!(*n, "list.sort" | "list.sort_by" | "list.reverse") { 0 } else if mutator || *n == "par.collect" { os[0].own } else if regions::only_reads(n) || matches!(*n, "par.slots" | "par.store") || self.strict && unchanged::reads(n) { 0 } else { SHARED };
                if mutator {
                    let what = format!("'{}' changes a {} that other threads can see", n.rsplit('.').next().unwrap(), n.split('.').next().unwrap());
                    self.mutate_at(cx, os[0].own, &a[0], Some(a[0].ty), &what, sp);
                    for x in 1..a.len() {
                        self.absorb(cx, &a[0], &a[x], os[x]);
                    }
                }
                if self.strict && !mutator && !unchanged::reads(n) {
                    for (k, x) in a.iter().enumerate() {
                        self.mutate(cx, os[k].all(), Some(x.ty), "an operation that may change it", sp);
                    }
                }
                let takes_element = TAKES_ELEMENT.contains(n);
                if takes_element {
                    let rest = os.iter().skip(1).fold(Origin::default(), |x, y| x.or(*y));
                    part(os[0]).or(rest).or(Origin { own: 0, reach: all.reach })
                } else {
                    fresh(if self.flat(e.ty) { 0 } else { all.all() })
                }
            }
            TX::Spawn(c) => {
                cx.sum.keeps |= SHARED;
                // arguments are copied: only evaluating them can affect this thread, and so does working out which function it is (`spawn make(c)()`)
                let mut parts: Vec<*const TE> = vec![];
                walk::walk_expr(c, &mut |x| parts.push(x), &mut |_| {});
                // SAFETY: the pointers refer into `c`
                parts.into_iter().for_each(|x| {
                    self.expr(cx, unsafe { &*x });
                });
                Origin::default()
            }
            _ => {
                let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
                walk::walk_expr(e, &mut |x| es.push(x), &mut |b| bs.push(b));
                // SAFETY: the pointers refer into `e`, which outlives this loop.
                for b in bs {
                    self.block(cx, unsafe { &*b });
                }
                es.into_iter().fold(Origin::default(), |o, x| o.or(self.expr(cx, unsafe { &*x })))
            }
        };
        if self.mutable(e.ty) { o } else { Origin::default() }
    }
}

/// For `xs[i]`, `xs[i].field...` with `xs` a local list (and struct elements): the variable and the index expression.
/// The array and the index of `a[i]`, an element of an array of the module gpu
fn card_element(p: &TE) -> Option<(&TE, &TE)> {
    let TX::Index(xs, i) = &p.k else { return None };
    match (&xs.k, &i.k) {
        (TX::Call(_, whose), TX::Op("gpu.touch" | "gpu.look", _)) => Some((whose.first()?, i)),
        _ => None,
    }
}
/// Is the loop variable one of the numbers in the index of such an element? Then every round has its own.
fn own_place(at: &TE, var: LocalId) -> bool {
    places_of(at, var) != 0
}
/// At which places of this index the loop variable stands, a bit for each
fn places_of(at: &TE, var: LocalId) -> u32 {
    let TX::Op(_, v) = &at.k else { return 0 };
    let is = |e: &TE| matches!(e.k, TX::Local(l) if l == var) as u32;
    let Some(TX::Call(_, a)) = v.get(1).map(|x| &x.k) else { return 0 };
    match a.get(1) {
        Some(TE { k: TX::Tuple(t), .. }) => t.iter().enumerate().map(|(i, x)| is(x) << i).sum(),
        Some(k) => is(k),
        None => 0,
    }
}
fn element_store<'a>(c: &Checker, e: &'a TE) -> Option<(LocalId, &'a TX)> {
    match &e.k {
        TX::Index(b, i) if matches!(c.t.k(b.ty), TyK::List(_)) => match &b.k {
            TX::Local(l) => Some((*l, &i.k)),
            _ => None,
        },
        TX::Field(b, ..) if c.kind_of(b.ty) == Some(ClassKind::Struct) => element_store(c, b),
        _ => None,
    }
}
