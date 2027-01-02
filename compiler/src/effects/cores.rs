//! Loops whose rounds do not depend on one another, found for `cypra run --cores`: the program runs them on all cores by itself, with exactly the result of
//! the ordinary loop (cgen/cores.rs makes the code, runtime/cores.h shares out the rounds).
//!
//! A round has two parts. The *free* part uses only what existed before the loop and what the round makes itself, so that the rounds can do theirs at the same
//! time and in any order. The *ordered* part (adding up floats, printing, filling a dict, leaving the loop) runs afterwards on the thread of the program, round
//! after round, with the values that the free part has left behind. Sums of ints and lists that grow are collected for some rounds together and joined in
//! order. The free part may write to its own variables, to objects that the round has made, and to places of lists that no other round uses; whether
//! two rounds can meet at such a place is tested when the program runs, right before the rounds are shared out.
//!
//! What this analysis does not know for sure makes a statement ordered, or leaves the loop as it is.
use super::order::*;
use super::*;
use crate::ast::BinOp;
use std::rc::Rc;

mod leaving;

/// Why a loop stays on one core: the place and a short text
pub type No = (Span, String);

/// A factor of an index
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Debug)]
pub enum Atom {
    /// Number of the round, counted from the first one that is shared out
    Round,
    /// Where source k of the loop stands at that round
    Start(u32),
    /// Counter of an inner loop, from 0 on
    Inner(u32),
    /// A number that stays the same during the loop
    Known(u32),
}
/// A sum of up to 12 products of at most three atoms, with factors below 2^24: numbers that the test in cores.h can work with
pub type Poly = BTreeMap<Vec<Atom>, i64>;

/// How a value gets from the free part to the ordered one
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Carry {
    /// It contains no references, or only ones to objects that existed before the loop
    Plain,
    /// A copy: it was made by another thread
    Copy,
}

/// The two parts of a body
pub enum Step {
    Free(*const TS),
    /// An ordered statement: expressions that the free part evaluates for it, and variables whose values it takes from there
    Ordered { s: *const TS, parts: Vec<(*const TE, Carry)>, vars: Vec<(Var, Carry)> },
    /// The condition belongs to the free part.
    If { c: *const TE, yes: Vec<Step>, no: Vec<Step> },
    /// `continue`
    Next,
}
pub struct Sum {
    pub var: Var,
    pub ty: Ty,
    pub op: BinOp,
    /// What is added has at most this many bits
    pub bits: u32,
}
/// A list that only gets longer in the loop
pub struct Grow {
    pub list: TE,
    /// The places in the body that name it
    pub at: Vec<*const TE>,
    /// The operations that append to it
    ops: Vec<*const TE>,
    /// Every round appends exactly one element
    pub one: bool,
    pub carry: Carry,
}
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Kind {
    /// Elements that contain no references
    Elements,
    /// Elements of the lists that are its elements
    Rows,
    /// The objects that are its elements
    Objects,
}
/// Places that the free part writes to: `list[stride * round + rest]`
pub struct Places {
    pub list: TE,
    pub kind: Kind,
    pub stride: Poly,
    pub rest: Vec<Poly>,
    /// Places that every round only reads: they must lie apart from all others
    pub far: Vec<Poly>,
    /// Some place is read, too
    pub reads: bool,
}
/// What has to hold when the rounds are shared out
pub enum Test {
    /// Two different lists
    Apart(TE, TE),
    /// The first one is no element of the second one
    Absent(TE, TE),
    /// Two lists without common elements
    Disjoint(TE, TE),
}

pub struct Plan {
    pub inst: InstId,
    pub sp: Span,
    /// Empty when the whole body is free
    pub steps: Vec<Step>,
    pub sums: Vec<Sum>,
    /// Variables whose copies several ordered statements share
    pub shared: Vec<Var>,
    pub grows: Vec<Grow>,
    pub places: Vec<Places>,
    pub tests: Vec<Test>,
    pub known: Vec<TE>,
    /// Number of rounds of inner loops
    pub inner: Vec<Poly>,
    /// Variables that the loop reads and nobody changes meanwhile, and those that the free part sets
    pub uses: Vec<Var>,
    pub own: Vec<Var>,
    /// The program goes on with the values of the last round: that one runs in the ordinary loop
    pub last: bool,
    /// An error ends the program, so that nobody can see what other rounds have done
    pub fatal: bool,
    /// The free part may need much memory or a deep stack
    pub hungry: bool,
    /// Rough number of steps of one round
    pub weight: u64,
    /// The ordered part gets the results of every round as soon as they are there
    pub stream: bool,
    /// Every round takes about the same time
    pub steady: bool,
    pub leaves: bool,
}

/// One line of `--explain`
pub struct Line {
    pub sp: Span,
    pub all: bool,
    pub text: String,
}
#[derive(Default)]
pub struct Found {
    /// By the address of the sources of the loop
    pub plans: HashMap<*const LoopSrc, Plan>,
    pub lines: Vec<Line>,
    /// Types of the objects that are copied from one thread to another, with all that they lead to
    pub moved: BTreeSet<Ty>,
}

/// Part of an object
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
enum What {
    Elems,
    Size,
    Field(u32),
    All,
}
impl What {
    fn meets(self, o: What) -> bool {
        self == o || self == What::All || o == What::All
    }
}
/// A use of an object that the round has not made itself
#[derive(Clone)]
struct Act<'t> {
    write: bool,
    ty: Ty,
    what: What,
    bits: Bits,
    /// The object, when it is known which one
    base: Option<&'t TE>,
    /// Place in a list; None: anywhere
    index: Option<&'t TE>,
    around: Around<'t>,
    /// The place that is written, or the call or operation
    at: *const TE,
    sp: Span,
    text: &'static str,
}
/// One write: a call may do several, to different parts of different objects
type Write = (*const TE, *const TE, Ty, What);
impl Act<'_> {
    fn id(&self) -> Write {
        (self.at, self.base.map_or(std::ptr::null(), |b| b as *const TE), self.ty, self.what)
    }
}
#[derive(Clone, Default, PartialEq)]
struct Acts {
    writes: BTreeMap<(Ty, What), Bits>,
    reads: BTreeMap<(Ty, What), Bits>,
    /// Global variables that it sets itself, that functions which it calls set, and that anybody reads
    sets: BTreeSet<u32>,
    far: BTreeSet<u32>,
    gets: BTreeSet<u32>,
    /// ... and those that functions which it calls read
    asks: BTreeSet<u32>,
    noise: Option<No>,
    /// It changes something that other rounds may see in a way that is not written down here: a loop with this stays on one core
    stuck: Option<No>,
    /// It may run code that nobody knows
    wild: bool,
}

/// Operations that change their first argument, and how
const CHANGES: &[&str] = &[
    "list.insert", "list.clear", "list.reverse", "list.reserve", "list.pop", "list.pop_at", "list.remove", "list.extend", "list.sort", "list.sort_by", "list.set_slice",
    "list.del", "list.del_slice", "dict.del", "dict.pop", "dict.pop_or", "dict.pop_opt", "dict.popitem", "dict.popfirst", "dict.move", "dict.setdefault", "dict.update", "dict.clear", "set.add", "set.remove",
    "set.discard", "set.pop", "set.clear", "set.update", "next", "next.opt", "iter.throw", "iter.finish",
];
/// Operations that only look at their arguments and may take a long time to do so, or make something new
const QUIET: &[&str] = &[
    "len", "item.size", "clone", "dict.entry", "dict.value", "prefetch", "ord", "hex", "oct", "bin", "abs", "round", "round.n", "powmod", "chr", "typename", "same.type", "type.below", "hash.id", "str", "repr", "in.str", "in.list", "in.set", "in.dict", "list.count",
    "list.index", "list.copy", "list.zeroed", "unpack.check", "nullptr", "raise", "never", "cstr", "int.parse", "float.parse", "int.bit_length", "int.bit_count", "float.is_integer",
    "bytes.decode", "bytes.decode_lossy", "dict.copy", "dict.get", "dict.get_or", "dict.keys", "dict.values", "dict.items", "dict.merge", "set.copy", "set.union", "set.intersection", "set.difference",
    "set.symmetric_difference", "set.issubset", "set.issuperset", "set.isdisjoint", "min2", "max2", "repeat", "zero", "unset", "field.has", "local.mark", "local.checked", "iter.suspended",
];

pub struct Look<'a> {
    fx: Fx<'a>,
    closures: HashMap<InstId, Rc<Vec<InstId>>>,
    contexts: HashMap<InstId, Cx>,
    acts: HashMap<InstId, Rc<Acts>>,
    changers: HashSet<InstId>,
    /// Functions whose exceptions somebody may catch
    guarded: HashSet<InstId>,
    late: HashSet<(Ty, u32)>,
    notes: HashSet<InstId>,
    /// How much work a call of a function is, by the number of calls around it
    weights: HashMap<(InstId, u32), (u64, bool)>,
    found: Found,
}

/// The loop that is looked at
struct Lp<'t> {
    srcs: &'t [LoopSrc],
    body: &'t [TS],
    locals: &'t [Local],
    sets: Sets<'t>,
    /// Variables of its header with the number of their source
    head: BTreeMap<LocalId, u32>,
    cx: Cx,
    /// Global variables that functions called by the body set, and those of the loop itself that they read
    globals: BTreeSet<u32>,
    asked: BTreeSet<u32>,
    /// Uses of shared objects by the body and its header
    acts: Vec<Act<'t>>,
    known: Vec<(String, TE)>,
    inner: Vec<(*const LoopSrc, Poly)>,
    /// Writes that the free part may do
    allowed: HashSet<Write>,
    /// Variables for objects that both parts of a round would need
    both: BTreeSet<LocalId>,
    /// Variables that somebody reads behind the loop, and what a round has surely set in front of its statements
    after: Vars,
    before: HashMap<*const TS, Vars>,
}
/// What the ordered part changes
#[derive(Default)]
struct Later<'t> {
    vars: Vars,
    writes: Vec<Act<'t>>,
    globals: BTreeSet<u32>,
}

fn show_var(c: &Checker, locals: &[Local], v: Var) -> String {
    let n = match v {
        Var::L(l) => &locals[l as usize].name,
        Var::G(g) => &c.globals[g as usize].name,
    };
    // names that the compiler has made up
    if n.is_empty() || !n.starts_with(|c: char| c.is_alphabetic() || c == '_') { "a value".into() } else { format!("'{n}'") }
}
fn line(sp: Span) -> String {
    format!("line {}", sp.line)
}

// ------------------------------------------------------------------------ sums of products

fn poly(v: i64) -> Poly {
    if v == 0 { Poly::new() } else { Poly::from([(vec![], v)]) }
}
fn atom(a: Atom) -> Poly {
    Poly::from([(vec![a], 1)])
}
/// a + b * k
fn plus(mut a: Poly, b: &Poly, k: i64) -> Option<Poly> {
    for (m, v) in b {
        let x = a.entry(m.clone()).or_default();
        *x = x.checked_add(v.checked_mul(k)?)?;
        if x.unsigned_abs() >= 1 << 24 {
            return None;
        }
    }
    a.retain(|_, v| *v != 0);
    (a.len() <= 12).then_some(a)
}
fn times(a: &Poly, b: &Poly) -> Option<Poly> {
    let mut r = Poly::new();
    for (m, v) in a {
        for (n, w) in b {
            let mut k: Vec<Atom> = m.iter().chain(n).copied().collect();
            k.sort();
            if k.len() > 3 {
                return None;
            }
            r = plus(r, &Poly::from([(k, v.checked_mul(*w)?)]), 1)?;
        }
    }
    Some(r)
}
/// p = stride * round + rest, where the stride is the same for all rounds
fn by_round(p: &Poly) -> Option<(Poly, Poly)> {
    let (mut stride, mut rest) = (Poly::new(), Poly::new());
    for (m, v) in p {
        match m.iter().filter(|a| **a == Atom::Round).count() {
            0 => rest.insert(m.clone(), *v),
            1 if !m.iter().any(|a| matches!(a, Atom::Inner(_))) => stride.insert(m.iter().filter(|a| **a != Atom::Round).copied().collect(), *v),
            _ => return None,
        };
    }
    Some((stride, rest))
}

#[derive(Clone, Copy)]
enum Outer {
    No,
    /// It has so few rounds that a loop in it may give the cores more to do.
    Few,
    Many,
}
/// The number of rounds of a loop, when the program text says it
fn rounds_of(srcs: &[LoopSrc]) -> Option<u64> {
    srcs.iter().filter_map(|x| match (x.kind, &x.e[..]) {
        (Src::Range, [TE { k: TX::Int(a), .. }, TE { k: TX::Int(b), .. }, TE { k: TX::Int(s), .. }]) => Some(((b - a) / s).clamp(0, 1 << 40) as u64),
        (Src::List, [TE { k: TX::List(v), .. }]) => Some(v.len() as u64),
        _ => None,
    }).min()
}

/// Finds the loops of the program that can run on all cores. `known`: the functions that are written; `notes`: functions that note a failure in a variable of
/// the program instead of raising an error.
pub fn find(c: &mut Checker, testing: bool, known: &[InstId], notes: &HashSet<InstId>) -> Found {
    let fx = Fx { c, sums: HashMap::new(), active: HashMap::new(), open: vec![], hidden: HashMap::new(), inside: HashMap::new(), frozen: HashSet::new(), links: HashMap::new(), touched: HashSet::new(), in_place: HashSet::new(), while_running: HashMap::new(), library: false, as_locals: HashMap::new(), apart: false, strict: false, values: None };
    let mut l = Look {
        fx, closures: HashMap::new(), contexts: HashMap::new(), acts: HashMap::new(), changers: HashSet::new(), guarded: HashSet::new(), late: HashSet::new(), notes: notes.clone(), weights: HashMap::new(), found: Found::default(),
    };
    if l.fx.c.uses_python {
        return l.found; // its objects belong to one thread
    }
    let mut roots: Vec<InstId> = l.fx.c.inits.clone();
    roots.extend(l.fx.c.dunders.values());
    if testing {
        roots.extend(l.fx.c.tests.iter().map(|t| t.1));
    }
    let mut all = BTreeSet::new();
    for r in &roots {
        all.extend(l.closure(*r).iter());
    }
    l.look_for_late_fields();
    l.look_for_handlers(&all, testing);
    for i in all.iter().copied() {
        if l.fx.self_by_ptr(i) && l.fx.summary(i).all() & own_bit(0) != 0 {
            l.changers.insert(i);
        }
    }
    let known: HashSet<InstId> = known.iter().copied().collect();
    for i in all.into_iter().filter(|i| (known.is_empty() || known.contains(i)) && !notes.contains(i)) {
        let x = &l.fx.c.insts[i as usize];
        if x.is_gen {
            let (std, stmts) = (l.fx.c.modules[x.module].is_std, l.stmts(i));
            if !std {
                walk::deep(stmts, &mut |_| {}, &mut |s| if matches!(s.k, SX::For(..)) { l.found.lines.push(Line { sp: s.sp, all: false, text: "it is part of a generator".into() }) });
            }
            continue;
        }
        l.function(i);
    }
    l.found.lines.sort_by_key(|x| (x.sp.file, x.sp.line, x.sp.col, x.all));
    l.found.lines.dedup_by(|a, b| a.sp == b.sp && a.text == b.text && a.all == b.all);
    l.found
}

impl Look<'_> {
    /// The statements of a function. They stay where they are in memory as long as nobody changes the program.
    fn stmts<'t>(&self, i: InstId) -> &'t [TS] {
        let b = &self.fx.c.insts[i as usize].body.stmts;
        // SAFETY: `summary` moves the vector out and back again, which leaves its elements alone, and nothing else touches the bodies meanwhile
        unsafe { std::slice::from_raw_parts(b.as_ptr(), b.len()) }
    }
    fn locals<'t>(&self, i: InstId) -> &'t [Local] {
        let b = &self.fx.c.insts[i as usize].body.locals;
        // SAFETY: as above
        unsafe { std::slice::from_raw_parts(b.as_ptr(), b.len()) }
    }
    /// All functions that a call of `i` may reach, itself included
    fn closure(&mut self, i: InstId) -> Rc<Vec<InstId>> {
        if let Some(v) = self.closures.get(&i) {
            return v.clone();
        }
        let (mut seen, mut todo) = (BTreeSet::from([i]), vec![i]);
        while let Some(x) = todo.pop() {
            todo.extend(self.fx.callees(x).into_iter().filter(|y| seen.insert(*y)));
        }
        let v = Rc::new(seen.into_iter().collect::<Vec<_>>());
        self.closures.insert(i, v.clone());
        v
    }
    fn look_for_late_fields(&mut self) {
        let c = &*self.fx.c;
        for x in &c.class_insts {
            for (k, _) in x.fields.iter().enumerate().filter(|f| f.1.late) {
                self.late.insert((c.t.sh(x.ty), k as u32));
            }
        }
    }
    /// A loop that runs inside of a `try`, in whatever function, must leave the memory as the ordinary loop does when it fails.
    fn look_for_handlers(&mut self, all: &BTreeSet<InstId>, testing: bool) {
        let mut todo: Vec<InstId> = if testing { self.fx.c.tests.iter().map(|t| t.1).collect() } else { vec![] };
        let mut tries = false;
        for i in all {
            walk::deep(self.stmts(*i), &mut |_| {}, &mut |s| if matches!(s.k, SX::Try { .. }) {
                tries = true;
                walk::deep(std::slice::from_ref(s), &mut |e| match &e.k {
                    TX::Call(f, _) | TX::CallItem(f, ..) | TX::New(Some(f), ..) => todo.push(*f),
                    TX::CallVirt(v, _) => todo.extend(self.fx.c.virts[*v as usize].impls.iter().map(|x| x.1)),
                    _ => {}
                }, &mut |_| {});
            });
        }
        if tries {
            // function values and generators may be called anywhere
            for i in all {
                walk::deep(self.stmts(*i), &mut |e| if let TX::ItemFn(_, f) = &e.k { todo.push(*f) }, &mut |_| {});
                if self.fx.c.insts[*i as usize].is_gen {
                    todo.push(*i);
                }
            }
            todo.extend(self.fx.c.dunders.values());
        }
        for i in todo {
            let v = self.closure(i);
            self.guarded.extend(v.iter());
        }
        // code that still runs after an exception that nobody catches: functions of atexit, and threads of the module threading that have not ended
        if self.fx.c.externs.iter().any(|x| matches!(x.def.name.as_str(), "cys_at_exit" | "cys_finish_threads" | "cys_fiber_switch")) {
            self.guarded.extend(all);
        }
    }

    // -------------------------------------------------------------------- what functions do

    /// Which objects the variables of a function may stand for
    fn context(&mut self, i: InstId) -> Cx {
        let (locals, params) = (self.locals(i), self.fx.c.insts[i as usize].body.params.clone());
        let mut cx = Cx::new(locals);
        cx.self_ptr = self.fx.self_by_ptr(i);
        cx.params = params.clone();
        for (k, l) in params.iter().enumerate() {
            if self.fx.mutable(locals[*l as usize].ty) {
                cx.add(*l, Origin { own: own_bit(k), reach: reach_bit(k) });
            }
        }
        for (k, l) in locals.iter().enumerate() {
            if matches!(l.store, Store::Env(_) | Store::EnvCell(_)) {
                cx.add(k as LocalId, Origin { own: ENV, reach: ENV });
            }
        }
        let apart = std::mem::take(&mut self.fx.apart);
        self.fx.fixpoint(&mut cx, self.stmts(i), None);
        self.fx.apart = apart;
        cx
    }
    /// Remembers the types of the objects that this loop copies from one thread to another.
    fn note_moved(&mut self, p: &Plan) {
        fn steps(v: &[Step], out: &mut Vec<(Ty, Carry)>, var: &dyn Fn(Var) -> Ty) {
            for x in v {
                match x {
                    Step::Ordered { parts, vars, .. } => {
                        // SAFETY: the pointers refer into the function's body, see `stmts`
                        out.extend(parts.iter().map(|p| (unsafe { (*p.0).ty }, p.1)));
                        out.extend(vars.iter().map(|v| (var(v.0), v.1)));
                    }
                    Step::If { yes, no, .. } => [yes, no].into_iter().for_each(|b| steps(b, out, var)),
                    _ => {}
                }
            }
        }
        let mut all = vec![];
        let c = &*self.fx.c;
        steps(&p.steps, &mut all, &|v| match v {
            Var::L(l) => c.insts[p.inst as usize].body.locals[l as usize].ty,
            Var::G(g) => c.globals[g as usize].ty,
        });
        all.extend(p.grows.iter().map(|g| (g.list.ty, g.carry)));
        for (t, _) in all.into_iter().filter(|x| x.1 == Carry::Copy) {
            let more = self.fx.reach_types(t).expect("a type whose values can be copied");
            self.found.moved.extend(more);
        }
    }
    /// The effects of a function with everything that it calls
    fn acts_of(&mut self, i: InstId) -> Rc<Acts> {
        if let Some(a) = self.acts.get(&i) {
            return a.clone();
        }
        let open: Vec<InstId> = self.closure(i).iter().copied().filter(|x| !self.acts.contains_key(x)).collect();
        open.iter().for_each(|x| {
            self.acts.insert(*x, Rc::default());
        });
        loop {
            let mut changed = false;
            for x in &open {
                let mut cx = match self.contexts.remove(x) {
                    Some(c) => c,
                    None => self.context(*x),
                };
                let (mut acts, mut out) = (vec![], Acts::default());
                let apart = std::mem::take(&mut self.fx.apart);
                self.collect(&mut cx, self.stmts(*x), &mut acts, &mut out);
                self.fx.apart = apart;
                self.contexts.insert(*x, cx);
                if self.notes.contains(x) {
                    // one variable of the program tells whether something has failed
                    out.noise.get_or_insert((self.fx.c.insts[*x as usize].def.span, "it notes failures for a loop that several passes were joined to".to_string()));
                }
                for a in acts {
                    *if a.write { &mut out.writes } else { &mut out.reads }.entry((a.ty, a.what)).or_default() |= a.bits;
                }
                if out != *self.acts[x] {
                    self.acts.insert(*x, Rc::new(out));
                    changed = true;
                }
            }
            if !changed {
                break;
            }
        }
        self.acts[&i].clone()
    }

    fn collect<'t>(&mut self, cx: &mut Cx, b: &'t [TS], acts: &mut Vec<Act<'t>>, out: &mut Acts) {
        let mut nodes: Vec<(Node<'t>, Around<'t>)> = vec![];
        each(b, &mut vec![], &mut |n, a| nodes.push((n, a.clone())));
        nodes.into_iter().for_each(|(n, a)| self.node(cx, n, a, acts, out));
    }
    fn collect_in<'t>(&mut self, cx: &mut Cx, e: &'t TE, acts: &mut Vec<Act<'t>>, out: &mut Acts) {
        let mut nodes: Vec<(Node<'t>, Around<'t>)> = vec![];
        each_in(e, &mut vec![], &mut |n, a| nodes.push((n, a.clone())));
        nodes.into_iter().for_each(|(n, a)| self.node(cx, n, a, acts, out));
    }

    /// Notes what a statement or an expression itself does to objects that it has not made, not what the parts of it do.
    fn node<'t>(&mut self, cx: &mut Cx, n: Node<'t>, around: Around<'t>, acts: &mut Vec<Act<'t>>, out: &mut Acts) {
        let noise = |out: &mut Acts, sp: Span, t: &str| {
            out.noise.get_or_insert((sp, t.to_string()));
        };
        let stuck = |out: &mut Acts, sp: Span, t: &str| {
            out.stuck.get_or_insert((sp, t.to_string()));
        };
        macro_rules! act {
            ($write:expr, $base:expr, $what:expr, $index:expr, $at:expr, $sp:expr, $text:expr) => {{
                let b: &'t TE = $base;
                let bits = self.fx.expr(cx, b).own;
                if bits != 0 {
                    let ty = self.fx.c.t.sh(b.ty);
                    acts.push(Act { write: $write, ty, what: $what, bits, base: Some(b), index: $index, around: around.clone(), at: $at, sp: $sp, text: $text });
                }
            }};
        }
        // everything that a value leads to, for showing, comparing and hashing
        macro_rules! deep {
            ($e:expr) => {{
                let e: &'t TE = $e;
                let o = self.fx.expr(cx, e);
                if o.all() != 0 {
                    match self.fx.reach_types(e.ty) {
                        Some(ts) => {
                            for t in ts {
                                let object = matches!(self.fx.c.t.k(t), TyK::List(_) | TyK::Dict(..) | TyK::Set(_)) || matches!(self.fx.c.kind_of(t), Some(ClassKind::Class | ClassKind::Trait));
                                if object {
                                    let top = t == self.fx.c.t.sh(e.ty);
                                    acts.push(Act { write: false, ty: t, what: What::All, bits: if top { o.all() } else { o.reach }, base: None, index: None, around: around.clone(), at: e, sp: e.sp, text: "" });
                                }
                            }
                        }
                        None => { out.wild = true; noise(out, e.sp, "it uses a function value or a generator") },
                    }
                }
            }};
        }
        match n {
            Node::S(s) => match &s.k {
                SX::Set(p, _) | SX::Aug(p, ..) => match home(self.fx.c, p) {
                    Home::Var(Var::L(l)) if matches!(cx.stores[l as usize], Store::Env(_) | Store::EnvCell(_)) => stuck(out, s.sp, "it sets a variable of the function around it"),
                    Home::Var(Var::L(_)) | Home::Own => {}
                    Home::Var(Var::G(g)) => drop(out.sets.insert(g)),
                    Home::Object(q, b) => match &q.k {
                        TX::Field(_, k, _) => act!(true, b, What::Field(*k), None, q, s.sp, "it changes an object"),
                        TX::Index(_, i) => {
                            let list = matches!(self.fx.c.t.k(b.ty), TyK::List(_));
                            act!(true, b, if list { What::Elems } else { What::All }, Some(i), q, s.sp, if list { "it changes a list" } else { "it changes a dict" });
                            if !list {
                                deep!(i);
                            }
                        }
                        _ => stuck(out, s.sp, "it changes something that the compiler cannot follow"),
                    },
                    Home::Unknown => stuck(out, s.sp, "it changes something that the compiler cannot follow"),
                },
                SX::For(srcs, ..) => {
                    for x in srcs {
                        match x.kind {
                            Src::Range | Src::RevRange | Src::Count | Src::Str => {}
                            Src::List | Src::RevList => {
                                act!(false, &x.e[0], What::Elems, None, &x.e[0], s.sp, "");
                                act!(false, &x.e[0], What::Size, None, &x.e[0], s.sp, "");
                            }
                            Src::DictKeys | Src::DictVals | Src::DictItems | Src::Set => act!(false, &x.e[0], What::All, None, &x.e[0], s.sp, ""),
                            Src::Iter => { out.wild = true; act!(true, &x.e[0], What::All, None, &x.e[0], s.sp, "it advances an iterator") }
                            Src::File => noise(out, s.sp, "it reads a file"),
                            Src::Chan => noise(out, s.sp, "it receives from a channel"),
                        }
                    }
                }
                SX::ParFor { .. } => noise(out, s.sp, "it contains a parallel loop"),
                _ => {}
            },
            Node::E(e) => match &e.k {
                TX::Global { id, .. } => {
                    out.gets.insert(*id);
                }
                TX::WalrusGlobal(id, _) => {
                    out.sets.insert(*id);
                }
                TX::Walrus(l, _) if matches!(cx.stores[*l as usize], Store::EnvCell(_)) => stuck(out, e.sp, "it sets a variable of the function around it"),
                TX::Field(b, k, _) if !struct_like(self.fx.c, b.ty) => act!(false, b, What::Field(*k), None, e, e.sp, ""),
                TX::Index(b, i) => match self.fx.c.t.k(b.ty) {
                    TyK::Str => {}
                    TyK::List(_) => act!(false, b, What::Elems, Some(i), e, e.sp, ""),
                    _ => {
                        act!(false, b, What::All, None, e, e.sp, "");
                        deep!(i);
                    }
                },
                TX::Slice(b, _) => act!(false, b, What::All, None, e, e.sp, ""),
                TX::Truthy(b) if !matches!(self.fx.c.t.k(b.ty), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str) => act!(false, b, What::Size, None, e, e.sp, ""),
                TX::Cmp(_, a, b) => {
                    deep!(a);
                    deep!(b);
                }
                TX::Set(v) => v.iter().for_each(|x| deep!(x)),
                TX::Dict(v) => v.iter().for_each(|x| deep!(&x.0)),
                TX::FStr(p) => {
                    for x in p {
                        if let FP::Val(v, ..) = x {
                            deep!(v);
                        }
                    }
                }
                TX::Bin(_, a, b) if matches!(self.fx.c.t.k(e.ty), TyK::List(_)) => {
                    act!(false, a, What::All, None, e, e.sp, "");
                    act!(false, b, What::All, None, e, e.sp, "");
                }
                TX::Op(n, a) => match *n {
                    "print" | "eprint" | "flush" => {
                        noise(out, e.sp, "it prints");
                        a.iter().for_each(|x| deep!(x));
                    }
                    "input" | "open" => noise(out, e.sp, "it reads input or files"),
                    "len" => act!(false, &a[0], if matches!(self.fx.c.t.k(a[0].ty), TyK::List(_)) { What::Size } else { What::All }, None, e, e.sp, ""),
                    "list.append" => {
                        act!(true, &a[0], What::All, None, e, e.sp, "it appends to a list");
                    }
                    "hash" | "id" => {
                        noise(out, e.sp, "it asks for the identity of an object");
                        deep!(&a[0]);
                    }
                    "field.del" => match &a[0].k {
                        TX::Field(b, k, _) => act!(true, b, What::Field(*k), None, e, e.sp, "it changes an object"),
                        _ => { out.wild = true; noise(out, e.sp, "it changes an object") }
                    },
                    "fuse.failed" => noise(out, e.sp, "several passes over a list were joined to one here"),
                    "global.set" => {}
                    n if CHANGES.contains(&n) => {
                        out.wild |= n.starts_with("next") || n.starts_with("iter.");
                        act!(true, &a[0], What::All, None, e, e.sp, match n.split('.').next() {
                            Some("list") => "it changes a list",
                            Some("dict") => "it changes a dict",
                            Some("set") => "it changes a set",
                            _ => "it advances an iterator",
                        });
                        a.iter().for_each(|x| deep!(x));
                    }
                    n if QUIET.contains(&n) || n.starts_with("str.") => a.iter().for_each(|x| deep!(x)),
                    n if n.starts_with("file.") => noise(out, e.sp, "it uses a file"),
                    n if n.starts_with("task.") || n.starts_with("chan.") || n.starts_with("par.") => noise(out, e.sp, "it works with other threads"),
                    _ => noise(out, e.sp, "it uses the operating system"),
                },
                TX::Spawn(_) => noise(out, e.sp, "it starts a thread"),
                TX::CallFn(..) => { out.wild = true; noise(out, e.sp, "it calls a function value") }
                TX::CallExtern(i, v) => {
                    let x = self.fx.c.externs[*i as usize].def.clone();
                    let number = |t: Ty| matches!(self.fx.c.t.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool);
                    let bits = self.fx.c.bits_function(*i).is_some() && number(e.ty) && v.iter().all(|x| number(x.ty));
                    let math = bits || self.fx.c.of_math(*i) && !self.fx.c.writes_sign(*i);
                    // random bits of the operating system: their order means nothing
                    if !math && x.name != "cys_random_u64" {
                        out.wild = true;
                        noise(out, e.sp, &format!("it calls the C function '{}'", x.name));
                    }
                }
                TX::Call(i, a) => self.call_acts(cx, *i, a.iter().collect(), None, e, &around, acts, out),
                TX::New(Some(i), a, _) => {
                    // the new object is parameter 0
                    let v = a.iter().collect();
                    self.new_acts(cx, *i, v, e, &around, acts, out)
                }
                TX::CallItem(i, env, a) => {
                    if self.fx.c.insts[*i as usize].item.is_none() {
                        let v: Vec<&'t TE> = std::iter::once(&**env).chain(a).collect();
                        self.call_acts(cx, *i, v, None, e, &around, acts, out)
                    } else {
                        self.call_acts(cx, *i, a.iter().collect(), Some(env), e, &around, acts, out)
                    }
                }
                TX::CallVirt(v, a) => {
                    for i in self.fx.c.virts[*v as usize].impls.iter().map(|x| x.1).collect::<Vec<_>>() {
                        self.call_acts(cx, i, a.iter().collect(), None, e, &around, acts, out);
                    }
                }
                _ => {}
            },
        }
        // methods that showing, comparing or hashing runs
        if let Node::E(TE { k: TX::Cmp(..) | TX::FStr(_) | TX::Op(..) | TX::Set(_) | TX::Dict(_) | TX::Index(..), .. }) = n {
            let Node::E(e) = n else { unreachable!() };
            for x in kids_of(e).0 {
                if matches!(self.fx.c.t.k(x.ty), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str) || matches!(e.k, TX::Op("len" | "list.append", _)) {
                    continue;
                }
                for i in self.fx.hidden_calls(x.ty) {
                    self.hidden_acts(cx, i, x, &around, acts, out);
                }
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn call_acts<'t>(&mut self, cx: &mut Cx, i: InstId, args: Vec<&'t TE>, env: Option<&'t TE>, at: &'t TE, around: &Around<'t>, acts: &mut Vec<Act<'t>>, out: &mut Acts) {
        let a = self.acts_of(i);
        let os: Vec<Origin> = args.iter().map(|x| self.fx.expr(cx, x)).collect();
        let eo = env.map(|e| self.fx.expr(cx, e)).unwrap_or_default();
        // a method that changes a struct writes to the place where the struct is
        if self.changers.contains(&i) {
            let place = changed_by(self.fx.c, &self.changers, at);
            match place.map_or(Home::Unknown, |p| home(self.fx.c, p)) {
                Home::Var(Var::L(l)) if matches!(cx.stores[l as usize], Store::Env(_) | Store::EnvCell(_)) => {
                    out.stuck.get_or_insert((at.sp, "it changes a variable of the function around it".into()));
                }
                // (Sets::of counts what happens to the variables of the function itself)
                Home::Var(Var::L(_)) | Home::Own => {}
                Home::Var(Var::G(g)) => drop(out.sets.insert(g)),
                Home::Object(q, b) => {
                    let bits = self.fx.expr(cx, b).own;
                    let (what, index) = match &q.k {
                        TX::Field(_, k, _) => (What::Field(*k), None),
                        TX::Index(_, i) if matches!(self.fx.c.t.k(b.ty), TyK::List(_)) => (What::Elems, Some(&**i)),
                        _ => (What::All, None),
                    };
                    if bits != 0 {
                        acts.push(Act { write: true, ty: self.fx.c.t.sh(b.ty), what, bits, base: Some(b), index, around: around.clone(), at: q, sp: at.sp, text: "it changes a struct" });
                    }
                }
                Home::Unknown => drop(out.stuck.get_or_insert((at.sp, "it changes a struct that the compiler cannot follow".into()))),
            }
        }
        self.pass(&a, &args, &os, eo, 0, at, around, acts, out);
    }
    #[allow(clippy::too_many_arguments)]
    fn new_acts<'t>(&mut self, cx: &mut Cx, i: InstId, args: Vec<&'t TE>, at: &'t TE, around: &Around<'t>, acts: &mut Vec<Act<'t>>, out: &mut Acts) {
        let a = self.acts_of(i);
        let os: Vec<Origin> = args.iter().map(|x| self.fx.expr(cx, x)).collect();
        self.pass(&a, &args, &os, Origin::default(), 1, at, around, acts, out);
    }
    fn hidden_acts<'t>(&mut self, cx: &mut Cx, i: InstId, x: &'t TE, around: &Around<'t>, acts: &mut Vec<Act<'t>>, out: &mut Acts) {
        let a = self.acts_of(i);
        if self.changers.contains(&i) {
            out.stuck.get_or_insert((x.sp, "it runs a method that changes a struct".into()));
        }
        let o = self.fx.expr(cx, x);
        let all = Origin { own: o.all(), reach: o.all() };
        // the method gets some object that the value leads to, and maybe a second one
        for (write, m) in [(true, &a.writes), (false, &a.reads)] {
            for ((ty, what), b) in m {
                let bits = if b & (SHARED | ENV) != 0 { SHARED } else { all.own };
                if bits != 0 {
                    acts.push(Act { write, ty: *ty, what: *what, bits, base: None, index: None, around: around.clone(), at: x, sp: x.sp, text: "it runs a method that changes something" });
                }
            }
        }
        self.also(&a, x.sp, i, out);
    }
    fn also(&mut self, a: &Acts, sp: Span, i: InstId, out: &mut Acts) {
        out.far.extend(a.sets.iter().chain(&a.far));
        out.gets.extend(&a.gets);
        out.asks.extend(&a.gets);
        out.wild |= a.wild;
        if let (Some((_, t)), None) = (&a.stuck, &out.stuck) {
            out.stuck = Some((sp, t.clone()));
        }
        if let (Some((at, t)), true) = (&a.noise, out.noise.is_none()) {
            let name = self.fx.c.insts[i as usize].def.name.clone();
            let t = if t.contains(" in '") || name.starts_with('<') { t.clone() } else { format!("{t} in '{}' ({})", name.replace("$raw", ""), line(*at)) };
            out.noise = Some((sp, t));
        }
    }
    /// The effects of a called function in the terms of the caller; its parameter `first` is the first argument.
    #[allow(clippy::too_many_arguments)]
    fn pass<'t>(&mut self, a: &Rc<Acts>, args: &[&'t TE], os: &[Origin], eo: Origin, first: usize, at: &'t TE, around: &Around<'t>, acts: &mut Vec<Act<'t>>, out: &mut Acts) {
        let i = match &at.k {
            TX::Call(i, _) | TX::CallItem(i, ..) | TX::New(Some(i), ..) => *i,
            TX::CallVirt(v, _) => self.fx.c.virts[*v as usize].impls[0].1,
            _ => 0,
        };
        self.also(a, at.sp, i, out);
        for (write, m) in [(true, &a.writes), (false, &a.reads)] {
            for ((ty, what), b) in m {
                let mut rest = b & SHARED;
                if b & ENV != 0 {
                    rest |= eo.all();
                }
                for (k, o) in os.iter().enumerate() {
                    if b & own_bit(k + first) != 0 && o.own != 0 {
                        acts.push(Act { write, ty: *ty, what: *what, bits: o.own, base: Some(args[k]), index: None, around: around.clone(), at, sp: at.sp, text: "it calls a function that changes something" });
                    }
                    if b & reach_bit(k + first) != 0 {
                        rest |= o.reach;
                    }
                }
                if rest != 0 {
                    acts.push(Act { write, ty: *ty, what: *what, bits: rest, base: None, index: None, around: around.clone(), at, sp: at.sp, text: "it calls a function that changes something" });
                }
            }
        }
    }

    // -------------------------------------------------------------------- the loops of a function

    fn function(&mut self, i: InstId) {
        let stmts = self.stmts(i);
        self.loops(i, stmts, false, Outer::No);
    }
    /// Looks at every loop in `b`; `caught`: inside of a `try` of this function; `outer`: does a loop around it run on all cores?
    fn loops(&mut self, i: InstId, b: &[TS], caught: bool, outer: Outer) {
        for s in b {
            self.loop_at(i, s, caught, outer);
        }
    }
    fn loop_at(&mut self, i: InstId, s: &TS, caught: bool, outer: Outer) {
        let std = self.fx.c.modules[self.fx.c.insts[i as usize].module].is_std;
        let mut deeper = outer;
        if let (SX::For(..), Outer::Many) = (&s.k, outer) {
            // its rounds are enough for all cores, and every loop for them is written twice
            if !std && s.sp.line > 0 {
                self.found.lines.push(Line { sp: s.sp, all: false, text: "the loop around it runs on all cores".into() });
            }
        } else if let SX::For(srcs, body, _) = &s.k {
            self.fx.apart = true;
            let mut plan = self.plan(i, s, srcs, body, caught, false);
            if plan.as_ref().is_ok_and(|p| !p.steps.is_empty()) {
                // Round by round is better: nothing that happens in the ordered part, be it an exception, comes too early or too late.
                let strict = self.plan(i, s, srcs, body, caught, true);
                if strict.is_ok() || plan.as_ref().is_ok_and(|p| !p.fatal || p.leaves) {
                    plan = strict;
                }
            }
            self.fx.apart = false;
            let line = |all: bool, text: String| Line { sp: s.sp, all, text };
            let l = match plan {
                Ok(p) => {
                    let mut t = "all cores".to_string();
                    if !p.steps.is_empty() {
                        t += "; its ordered part runs round after round";
                    }
                    self.note_moved(&p);
                    self.found.plans.insert(srcs.as_ptr(), p);
                    deeper = if rounds_of(srcs).is_some_and(|n| n < 8) { Outer::Few } else { Outer::Many };
                    line(true, t)
                }
                Err((sp, t)) => line(false, if sp.line == s.sp.line || sp.line == 0 { t } else { format!("{t} ({})", self::line(sp)) }),
            };
            if !std && s.sp.line > 0 {
                self.found.lines.push(l);
            }
        }
        let (es, bs) = parts_of(s);
        for e in es {
            self.loops_in(i, e, caught, outer);
        }
        let caught = caught || matches!(s.k, SX::Try { .. });
        for b in bs {
            self.loops(i, b, caught, deeper);
        }
    }
    fn loops_in(&mut self, i: InstId, e: &TE, caught: bool, outer: Outer) {
        let (es, bs) = kids_of(e);
        bs.into_iter().for_each(|b| self.loops(i, b, caught, outer));
        es.into_iter().for_each(|x| self.loops_in(i, x, caught, outer));
    }

    /// `strict`: everything that rounds add to is a matter of the ordered part.
    fn plan<'t>(&mut self, inst: InstId, s: &'t TS, srcs: &'t [LoopSrc], body: &'t [TS], caught: bool, strict: bool) -> Result<Plan, No> {
        // SAFETY: the loop is a part of the function's body, see `stmts`
        let (s, srcs, body): (&'t TS, &'t [LoopSrc], &'t [TS]) = (s, srcs, body);
        let no = |sp: Span, t: &str| Err((sp, t.to_string()));
        let locals = self.locals(inst);
        for x in srcs {
            let ok = match x.kind {
                Src::Range => matches!(x.e[2].k, TX::Int(v) if v != 0 && v.unsigned_abs() < 1 << 30),
                Src::List | Src::Count => true,
                _ => false,
            };
            if !ok {
                return no(s.sp, match x.kind {
                    Src::Range => "the step of its range is not known",
                    Src::DictKeys | Src::DictVals | Src::DictItems => "it walks over a dict",
                    Src::Set => "it walks over a set",
                    Src::Str => "it walks over the characters of a text",
                    Src::RevList | Src::RevRange => "it runs backwards",
                    _ => "it takes its values from a generator, a file or a channel",
                });
            }
        }
        if srcs.iter().all(|x| x.kind == Src::Count) {
            return no(s.sp, "it has no end");
        }
        let mut bad = None;
        walk::deep(body, &mut |_| {}, &mut |x| if matches!(x.k, SX::Yield(_)) { bad = Some(x.sp) });
        if let Some(sp) = bad {
            return no(sp, "it is part of a generator");
        }
        let changers = self.changers.clone();
        let sets = Sets::of(self.fx.c, &changers, body);
        for v in sets.count.keys() {
            if let Var::L(l) = v {
                if locals[*l as usize].store != Store::Plain {
                    return Err((s.sp, format!("{} is shared with a nested function", show_var(self.fx.c, locals, *v))));
                }
            }
        }
        let mut head = BTreeMap::new();
        for (k, x) in srcs.iter().enumerate() {
            for v in x.vars.iter().filter(|v| **v != u32::MAX) {
                if locals[*v as usize].store != Store::Plain {
                    return Err((s.sp, format!("{} is shared with a nested function", show_var(self.fx.c, locals, Var::L(*v)))));
                }
                head.insert(*v, k as u32);
            }
        }
        // the objects that existed before the loop are shared
        let mut cx = Cx::new(locals);
        for (k, l) in locals.iter().enumerate() {
            let k = k as LocalId;
            if (head.contains_key(&k) || !sets.count.contains_key(&Var::L(k))) && self.fx.mutable(l.ty) {
                cx.add(k, Origin { own: SHARED, reach: SHARED });
            }
        }
        self.fx.fixpoint(&mut cx, body, None);
        let mut lp = Lp { srcs, body, locals, sets, head, cx, globals: BTreeSet::new(), asked: BTreeSet::new(), acts: vec![], known: vec![], inner: vec![], allowed: HashSet::new(), both: BTreeSet::new(), after: Vars::new(), before: HashMap::new() };
        let mut out = Acts::default();
        let mut acts = vec![];
        self.collect(&mut lp.cx, body, &mut acts, &mut out);
        if let Some(why) = out.stuck {
            return Err(why);
        }
        for x in srcs.iter().filter(|x| x.kind == Src::List) {
            let ty = self.fx.c.t.sh(x.e[0].ty);
            for what in [What::Elems, What::Size] {
                acts.push(Act { write: false, ty, what, bits: SHARED, base: Some(&x.e[0]), index: None, around: vec![], at: &x.e[0], sp: s.sp, text: "" });
            }
        }
        lp.acts = acts;
        lp.globals = out.far.clone();

        // variables: which ones carry something from one round into the next, or out of the loop?
        let heads: Vec<Var> = lp.head.keys().map(|l| Var::L(*l)).collect();
        let (early, at_end, before) = {
            let mut o = Order::new(self.fx.c);
            let end = o.one_round(body, &heads);
            // every round may be the first one: a variable that only the loop sets, and that is surely set where it is read, was set by the same round
            let whole = Sets::of(self.fx.c, &changers, self.stmts(inst));
            let params = &self.fx.c.insts[inst as usize].body.params;
            let elsewhere = |v: &Var| {
                let mine = lp.sets.count.get(v).copied().unwrap_or(0) + matches!(v, Var::L(l) if lp.head.contains_key(l)) as u32;
                whole.count.get(v).copied().unwrap_or(0) > mine || matches!(v, Var::L(l) if params.contains(l)) || matches!(v, Var::G(g) if self.fx.c.globals[*g as usize].used_in_fn)
            };
            let mut early = std::mem::take(&mut o.early);
            early.retain(|v, _| lp.sets.count.contains_key(v) && (elsewhere(v) || o.unsure.contains(v)));
            (early, end, o.before)
        };
        let mut watched: Vars = lp.sets.count.keys().copied().collect();
        watched.extend(&heads);
        let after = {
            let mut o = Order::new(self.fx.c);
            o.watch = Some(watched.clone());
            o.cut = s;
            o.block(self.stmts(inst), Some(watched));
            let mut v: Vars = o.early.keys().copied().collect();
            v.extend(lp.sets.count.keys().filter(|v| matches!(v, Var::G(g) if self.fx.c.globals[*g as usize].used_in_fn)));
            v
        };
        if caught && !after.is_empty() {
            return Err((s.sp, format!("{} is used after an error in it", show_var(self.fx.c, locals, *after.iter().next().unwrap()))));
        }
        let mut sums = if strict { vec![] } else { self.sums(&lp, &early) };
        let mut later = Later::default();
        for v in early.keys() {
            if !sums.iter().any(|x| x.var == *v) {
                later.vars.insert(*v);
            }
        }
        // THE RULE for what a round sets and somebody reads behind the loop: it comes from the round that ended the loop.
        // - After the last round: that one runs in the ordinary loop (`last`), if every round surely sets the variable.
        // - After `break` and `return`: the statement that leaves takes over the values of its round, see `carried`.
        // - After an exception that somebody may catch: other functions see global variables, so these are set in the ordered part, round after round. The variables of this
        //   function are seen by its own handlers only, and then the loop stays as it is, see above.
        // - What a round may leave alone, or has not surely set where it leaves the loop, has the value of a round before it: it belongs to the ordered part, too.
        let ends = at_end.unwrap_or_default();
        let watched_by_others = caught || self.guarded.contains(&inst);
        let mut last = false;
        for v in &after {
            if sums.iter().any(|x| x.var == *v) || later.vars.contains(v) {
                continue;
            }
            if (ends.contains(v) || heads.contains(v)) && !(watched_by_others && matches!(v, Var::G(g) if self.fx.c.globals[*g as usize].used_in_fn)) {
                last = true;
            } else {
                later.vars.insert(*v); // some round sets it, and the program goes on with that
            }
        }
        // THE RULE for global variables: a function finds the variable of the program, never the copy that a core has of it for its round. So a variable that the loop sets and
        // that a function which runs in a round sets or reads, however it is called, has no copies: whoever sets or uses it belongs to the ordered part. Which functions run when
        // the round calls a function value, goes on with a generator or is interrupted by a signal is not known, and they may read whatever functions read.
        let anybody = out.wild || self.fx.c.externs.iter().any(|x| x.def.name == "cys_signal_function");
        for v in lp.sets.count.keys() {
            let Var::G(g) = v else { continue };
            if out.asks.contains(g) || (anybody && self.fx.c.globals[*g as usize].used_in_fn) {
                lp.asked.insert(*g);
            }
            if out.far.contains(g) || lp.asked.contains(g) {
                later.vars.insert(*v);
            }
        }
        // `del` takes a value away, which the rounds behind it have to see
        each(body, &mut vec![], &mut |n, _| if let Node::E(TE { k: TX::Op("name.del", v), .. }) = n {
            later.vars.extend(root_of(self.fx.c, &v[0]));
        });

        (lp.after, lp.before) = (after, before);

        // lists and objects
        let mut why: HashMap<*const TE, No> = HashMap::new();
        let mut tests = Tests::default();
        let mut grows = if strict { vec![] } else { self.grows(&mut lp, &mut tests, &mut why) };
        let mut places = if strict { vec![] } else { self.places(&mut lp, &mut tests, &mut why) };

        // the two parts of a round
        let mut first: Option<No> = None;
        let mut steps;
        let shared = loop {
            let size = (later.vars.len(), later.writes.len(), later.globals.len(), lp.allowed.len());
            let mut cause = None;
            steps = self.split(&mut lp, body, &mut later, &mut tests, &why, &mut cause)?;
            first = first.or(cause);
            places.retain(|p: &(Places, Vec<Write>)| p.1.iter().all(|w| lp.allowed.contains(w)));
            // all of the statements that append to a list are ordered, or none
            grows.retain(|g| {
                let all = g.ops.iter().all(|o| lp.allowed.iter().any(|w| w.0 == *o));
                if !all {
                    lp.allowed.retain(|w| !g.ops.contains(&w.0));
                }
                all
            });
            let shared = self.leaving(&mut lp, &steps, &grows, &mut later);
            if let (Some(v), true) = (shared, size == (later.vars.len(), later.writes.len(), later.globals.len(), lp.allowed.len())) {
                break v;
            }
        };
        let ordered = first.is_some();
        if !ordered {
            steps = vec![];
        }
        for a in lp.acts.clone().iter().filter(|a| a.around.is_empty() && srcs.iter().any(|x| std::ptr::eq(a.at, &x.e[0]))) {
            if let Some(w) = self.clash(&mut lp, a, &later, &mut tests) {
                return Err((w.sp, "it changes the list that it walks over".into()));
            }
        }
        sums.retain(|x| !later.vars.contains(&x.var));
        let (weight, steady) = self.weight(body, 0);
        let tail = steps.iter().map(|x| self.tail(x)).sum::<u64>();
        let rounds = rounds_of(srcs);
        if rounds.is_some_and(|n| n < 2 || n * weight < 5000) {
            return Err((s.sp, "it is too short".into()));
        }
        if let (Some(why), true) = (first, weight < 5 * tail + 10) {
            return Err(why);
        }

        // variables that the free part mentions
        let mut mentioned = Vars::new();
        let mut note = |n: Node, _: &Around| {
            if let Node::E(e) = n {
                match &e.k {
                    TX::Local(l) => drop(mentioned.insert(Var::L(*l))),
                    TX::Global { id, .. } => drop(mentioned.insert(Var::G(*id))),
                    TX::Walrus(l, _) => drop(mentioned.insert(Var::L(*l))),
                    TX::WalrusGlobal(g, _) => drop(mentioned.insert(Var::G(*g))),
                    _ => {}
                }
            }
        };
        srcs.iter().flat_map(|x| &x.e).for_each(|e| each_in(e, &mut vec![], &mut note));
        fn free<'t>(steps: &[Step], f: &mut dyn FnMut(Node<'t>, &Around<'t>)) {
            for x in steps {
                // SAFETY: the pointers refer into the function's body, see `stmts`
                unsafe {
                    match x {
                        Step::Free(s) => each(std::slice::from_ref(&**s), &mut vec![], f),
                        Step::Ordered { parts, .. } => parts.iter().for_each(|p| each_in(&*p.0, &mut vec![], f)),
                        Step::If { c, yes, no } => {
                            each_in(&**c, &mut vec![], f);
                            free(yes, f);
                            free(no, f);
                        }
                        Step::Next => {}
                    }
                }
            }
        }
        fn handed_over(steps: &[Step], out: &mut Vars) {
            for x in steps {
                match x {
                    Step::Ordered { vars, .. } => out.extend(vars.iter().map(|v| v.0)),
                    Step::If { yes, no, .. } => [yes, no].into_iter().for_each(|b| handed_over(b, out)),
                    _ => {}
                }
            }
        }
        if ordered { free(&steps, &mut note) } else { each(body, &mut vec![], &mut note) }
        handed_over(&steps, &mut mentioned);
        let own: Vec<Var> = lp.sets.count.keys().filter(|v| !later.vars.contains(v) && !sums.iter().any(|x| x.var == **v)).copied().collect();
        let uses = mentioned.into_iter().filter(|v| !own.contains(v) && !heads.contains(v) && !sums.iter().any(|x| x.var == *v)).collect();
        let hungry = self.greedy(body);
        let leaves = steps.iter().any(leaves_step);
        Ok(Plan {
            inst, sp: s.sp, steps, sums, shared, grows, places: places.into_iter().map(|p| p.0).collect(), tests: tests.list, known: lp.known.into_iter().map(|k| k.1).collect(),
            inner: lp.inner.into_iter().map(|k| k.1).collect(), uses, own, last, fatal: !caught && !self.guarded.contains(&inst), hungry, weight, stream: strict, steady, leaves,
        })
    }

    // -------------------------------------------------------------------- variables

    /// Variables that a round only adds something to: ints, and bits of ints and bools
    fn sums(&self, lp: &Lp, early: &BTreeMap<Var, Span>) -> Vec<Sum> {
        let c = &*self.fx.c;
        let var = |e: &TE| match &e.k {
            TX::Local(l) => Some(Var::L(*l)),
            TX::Global { id, checked: false } => Some(Var::G(*id)),
            _ => None,
        };
        let mentions = |e: &TE, v: Var| {
            let mut n = 0u32;
            each_in(e, &mut vec![], &mut |x, _| if let Node::E(x) = x { n += (var(x) == Some(v)) as u32 });
            n
        };
        let mut out = vec![];
        for v in early.keys() {
            let ty = match v {
                Var::L(l) => lp.locals[*l as usize].ty,
                Var::G(g) => c.globals[*g as usize].ty,
            };
            if !c.t.is_int(ty) && c.t.sh(ty) != BOOL || lp.sets.header.contains_key(v) {
                continue;
            }
            let (mut kind, mut good, mut seen, mut stmts, mut bits) = (None, true, 0, 0, 0);
            each(lp.body, &mut vec![], &mut |n, _| match n {
                Node::E(e) => seen += (var(e) == Some(*v)) as i64,
                Node::S(s) => {
                    let (op, x) = match &s.k {
                        SX::Aug(p, op, x) if var(p) == Some(*v) => (*op, x),
                        SX::Set(p, TE { k: TX::Bin(op, a, b), .. }) if var(p) == Some(*v) => {
                            seen -= 1;
                            if var(a) == Some(*v) { (*op, &**b) } else if var(b) == Some(*v) && !matches!(op, BinOp::Sub | BinOp::WSub) { (*op, &**a) } else { return good = false }
                        }
                        SX::Set(p, _) if var(p) == Some(*v) => return good = false,
                        _ => return,
                    };
                    let k = match op {
                        BinOp::Sub => BinOp::Add,
                        BinOp::WSub => BinOp::WAdd,
                        BinOp::Add | BinOp::Mul | BinOp::WAdd | BinOp::WMul | BinOp::And | BinOp::Or | BinOp::Xor => op,
                        _ => return good = false,
                    };
                    seen -= 1;
                    stmts += 1;
                    bits = bits.max(bits_of(c, x));
                    good &= kind.is_none_or(|o| o == k) && mentions(x, *v) == 0;
                    kind = Some(k);
                }
            });
            if let (true, 0, Some(op), Some(n)) = (good, seen, kind, lp.sets.count.get(v)) {
                if *n == stmts {
                    out.push(Sum { var: *v, ty, op, bits });
                }
            }
        }
        out
    }

    // -------------------------------------------------------------------- places in lists and objects

    /// Can an object of type `a` be one of type `b`?
    fn same(&mut self, a: Ty, b: Ty) -> bool {
        a == b || (self.fx.c.adt(a).is_some() && self.fx.c.adt(b).is_some() && (self.fx.c.is_sub(a, b).unwrap_or(true) || self.fx.c.is_sub(b, a).unwrap_or(true)))
    }
    fn is_late(&mut self, t: Ty, k: u32) -> bool {
        let late: Vec<(Ty, u32)> = self.late.iter().filter(|x| x.1 == k).copied().collect();
        late.into_iter().any(|x| self.same(x.0, t))
    }
    /// The name of an expression that is the same object or number in all rounds and can be asked for at any time
    fn fixed(&mut self, lp: &Lp, e: &TE) -> Option<String> {
        match &e.k {
            TX::Local(l) => (!lp.sets.count.contains_key(&Var::L(*l)) && !lp.head.contains_key(l) && !lp.locals[*l as usize].flag).then(|| format!("v{l}")),
            TX::Global { id, checked: false } => (!lp.sets.count.contains_key(&Var::G(*id)) && !lp.globals.contains(id) && !self.fx.c.globals[*id as usize].needs_flag).then(|| format!("g{id}")),
            TX::Cast(b, false) => self.fixed(lp, b),
            TX::TupleGet(b, k) => Some(format!("{}.{k}", self.fixed(lp, b)?)),
            TX::Field(b, k, _) => {
                let n = self.fixed(lp, b)?;
                let t = self.fx.c.t.sh(b.ty);
                if matches!(self.fx.c.t.k(t), TyK::Opt(_)) || self.is_late(t, *k) {
                    return None;
                }
                if !struct_like(self.fx.c, t) {
                    for i in 0..lp.acts.len() {
                        let a = &lp.acts[i];
                        if a.write && a.what.meets(What::Field(*k)) && self.same(a.ty, t) {
                            return None;
                        }
                    }
                }
                Some(format!("{n}.{k}"))
            }
            TX::Index(b, i) if matches!(self.fx.c.t.k(b.ty), TyK::List(_)) => {
                let n = self.fixed(lp, b)?;
                let k = match i.k {
                    TX::Int(v) if v >= 0 => format!("{v}"),
                    _ if self.fx.c.t.sh(i.ty) == INT => self.fixed(lp, i)?,
                    _ => return None,
                };
                let t = self.fx.c.t.sh(b.ty);
                for i in 0..lp.acts.len() {
                    let a = &lp.acts[i];
                    if a.write && a.what.meets(What::Elems) && self.same(a.ty, t) {
                        return None;
                    }
                }
                Some(format!("{n}[{k}]"))
            }
            _ => None,
        }
    }
    /// The value of a variable that gets only this one in a round, also through `a, b = x, y`
    fn behind<'t>(&self, lp: &Lp<'t>, e: &TE) -> Option<(&'t TE, Around<'t>)> {
        match &e.k {
            TX::Local(_) | TX::Global { .. } => lp.sets.single(root_of(self.fx.c, e)?).cloned(),
            TX::TupleGet(b, k) => match self.behind(lp, b)? {
                (TE { k: TX::Tuple(v), .. }, at) => Some((&v[*k as usize], at)),
                _ => None,
            },
            _ => None,
        }
    }
    fn known(&mut self, lp: &mut Lp, key: String, e: &TE) -> Poly {
        let k = match lp.known.iter().position(|x| x.0 == key) {
            Some(k) => k,
            None => {
                lp.known.push((key, e.clone()));
                lp.known.len() - 1
            }
        };
        atom(Atom::Known(k as u32))
    }
    /// An index as a sum of products
    fn poly<'t>(&mut self, lp: &mut Lp<'t>, e: &TE, around: &Around<'t>, depth: u32) -> Option<Poly> {
        if depth > 12 || !self.fx.c.t.is_int(e.ty) {
            return None;
        }
        let d = depth + 1;
        match &e.k {
            TX::Int(v) => (v.unsigned_abs() < 1 << 24).then_some(poly(*v as i64)).or_else(|| (v.unsigned_abs() < 1 << 31).then(|| self.known(lp, format!("{v}"), e))),
            TX::Num(x) => self.poly(lp, x, around, d),
            TX::Neg(x) => plus(Poly::new(), &self.poly(lp, x, around, d)?, -1),
            TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) => plus(self.poly(lp, a, around, d)?, &self.poly(lp, b, around, d)?, if *op == BinOp::Add { 1 } else { -1 }),
            TX::Bin(BinOp::Mul, a, b) => times(&self.poly(lp, a, around, d)?, &self.poly(lp, b, around, d)?),
            TX::Bin(BinOp::Shl, a, b) => match b.k {
                TX::Int(k @ 0..=23) => times(&self.poly(lp, a, around, d)?, &poly(1 << k)),
                _ => None,
            },
            TX::Local(_) | TX::Global { .. } => {
                let v = root_of(self.fx.c, e)?;
                let set = lp.sets.count.get(&v).copied().unwrap_or(0);
                if let (Var::L(l), 0) = (v, set) {
                    if let Some(k) = lp.head.get(&l).copied() {
                        let x = &lp.srcs[k as usize];
                        let step = match (x.kind, x.e.get(2).map(|s| &s.k)) {
                            (Src::Range, Some(TX::Int(s))) => *s as i64,
                            (Src::Count, _) => 1,
                            _ => return None,
                        };
                        return plus(atom(Atom::Start(k)), &atom(Atom::Round), step);
                    }
                }
                if set == 0 {
                    let k = self.fixed(lp, e)?;
                    return Some(self.known(lp, k, e));
                }
                if let (Var::L(l), true) = (v, lp.sets.header.get(&v) == Some(&set)) {
                    let mut at = (0..around.len()).filter(|i| around[*i].iter().any(|x| x.vars.contains(&l)));
                    let (k, None) = (at.next()?, at.next()) else { return None };
                    return self.counter(lp, l, k, around, d);
                }
                let (x, at) = self.behind(lp, e)?;
                self.poly(lp, x, &at, d)
            }
            TX::TupleGet(..) if self.fixed(lp, e).is_none() => {
                let (x, at) = self.behind(lp, e)?;
                self.poly(lp, x, &at, d)
            }
            TX::Op("len", v) => {
                let k = self.fixed(lp, &v[0])?;
                let t = self.fx.c.t.sh(v[0].ty);
                for i in 0..lp.acts.len() {
                    let a = &lp.acts[i];
                    if a.write && a.what.meets(What::Size) && self.same(a.ty, t) {
                        return None;
                    }
                }
                Some(self.known(lp, format!("len {k}"), e))
            }
            TX::Field(..) | TX::TupleGet(..) | TX::Index(..) => {
                let k = self.fixed(lp, e)?;
                Some(self.known(lp, k, e))
            }
            _ => None,
        }
    }
    /// The variable `l` of the header of the inner loop around[k]
    fn counter<'t>(&mut self, lp: &mut Lp<'t>, l: LocalId, k: usize, around: &Around<'t>, d: u32) -> Option<Poly> {
        let (srcs, outside) = (around[k], around[..k].to_vec());
        let x = srcs.iter().find(|x| x.vars.contains(&l))?;
        let mut rounds = None;
        let (mut from, mut down) = (None, false);
        for y in srcs {
            let n = match y.kind {
                Src::Range => {
                    let TX::Int(s) = y.e[2].k else { return None };
                    let (a, b) = (self.poly(lp, &y.e[0], &outside, d), self.poly(lp, &y.e[1], &outside, d));
                    if std::ptr::eq(x, y) {
                        (from, down) = (a.clone(), s < 0);
                    }
                    if s < 0 { plus(a?, &b?, -1) } else { plus(b?, &a?, -1) }
                }
                Src::Count => {
                    if std::ptr::eq(x, y) {
                        from = self.poly(lp, &y.e[0], &outside, d);
                    }
                    None
                }
                Src::List => {
                    let e = TE { k: TX::Op("len", vec![y.e[0].clone()]), ty: INT, sp: y.e[0].sp };
                    self.poly(lp, &e, &outside, d)
                }
                _ => None,
            };
            rounds = rounds.or(n);
        }
        let (from, rounds) = (from?, rounds?);
        let n = match lp.inner.iter().position(|i| std::ptr::eq(i.0, x)) {
            Some(n) => n,
            None => {
                lp.inner.push((x, rounds));
                lp.inner.len() - 1
            }
        };
        plus(from, &atom(Atom::Inner(n as u32)), if down { -1 } else { 1 })
    }

    fn resolve<'t>(&mut self, lp: &mut Lp<'t>, e: &TE, around: &Around<'t>, depth: u32) -> Base {
        if depth > 8 {
            return Base::Unknown;
        }
        if let Some(k) = self.fixed(lp, e) {
            return Base::Fixed(k, e.clone());
        }
        match &e.k {
            TX::Cast(b, _) | TX::Unwrap(b, _) | TX::Some(b) => self.resolve(lp, b, around, depth + 1),
            TX::Local(_) | TX::Global { .. } => {
                let Some(v) = root_of(self.fx.c, e) else { return Base::Unknown };
                if let (Var::L(l), None) = (v, lp.sets.count.get(&v)) {
                    if let Some(k) = lp.head.get(&l).copied() {
                        let (key, list) = self.source(lp, k);
                        return match (lp.srcs[k as usize].kind, plus(atom(Atom::Start(k)), &atom(Atom::Round), 1)) {
                            (Src::List, Some(p)) => Base::Element(key, list, p),
                            _ => Base::Unknown,
                        };
                    }
                }
                match self.behind(lp, e) {
                    Some((x, at)) => self.resolve(lp, x, &at, depth + 1),
                    None => Base::Unknown,
                }
            }
            TX::TupleGet(..) => match self.behind(lp, e) {
                Some((x, at)) => self.resolve(lp, x, &at, depth + 1),
                None => Base::Unknown,
            },
            TX::Index(b, i) if matches!(self.fx.c.t.k(b.ty), TyK::List(_)) => {
                let Some(k) = self.fixed(lp, b) else { return Base::Unknown };
                match self.poly(lp, i, around, 0) {
                    Some(p) => Base::Element(k, (**b).clone(), p),
                    None => Base::Some(k, (**b).clone()),
                }
            }
            _ => Base::Unknown,
        }
    }
    /// The list that source k of the loop walks over
    fn source(&mut self, lp: &Lp, k: u32) -> (String, TE) {
        let e = &lp.srcs[k as usize].e[0];
        match self.fixed(lp, e) {
            Some(n) => (n, e.clone()),
            None => (format!("source {k}"), TE { k: TX::Op("cores.source", vec![TE { k: TX::Int(k as i128), ty: INT, sp: e.sp }]), ty: e.ty, sp: e.sp }),
        }
    }
    /// Where in its list an act happens, seen from the loop's header or from the body
    fn spot<'t>(&mut self, lp: &mut Lp<'t>, a: &Act<'t>) -> Option<Poly> {
        if let Some(k) = lp.srcs.iter().position(|x| std::ptr::eq(a.at, &x.e[0])) {
            return plus(atom(Atom::Start(k as u32)), &atom(Atom::Round), 1);
        }
        self.poly(lp, a.index?, &a.around, 0)
    }

    /// Lists that existed before the loop and that the body does nothing with but append to them
    fn grows<'t>(&mut self, lp: &mut Lp<'t>, tests: &mut Tests, why: &mut HashMap<*const TE, No>) -> Vec<Grow> {
        let acts = lp.acts.clone();
        let mut out: Vec<(String, Grow)> = vec![];
        for a in acts.iter().filter(|a| a.write && a.text == "it appends to a list") {
            // SAFETY: `at` is the operation, a part of the body
            let TX::Op(_, v) = (unsafe { &(*a.at).k }) else { continue };
            let Base::Fixed(key, list) = self.resolve(lp, &v[0], &a.around, 0) else { continue };
            if out.iter().any(|g| g.0 == key) {
                continue;
            }
            let (mut good, mut mine, mut apart, mut at, mut carry) = (true, vec![], vec![], vec![], Carry::Plain);
            for b in &acts {
                if !b.what.meets(a.what) || !self.same(b.ty, a.ty) {
                    continue;
                }
                match b.base.map(|x| self.resolve(lp, x, &b.around, 0)).unwrap_or(Base::Unknown) {
                    Base::Fixed(k, _) if k == key && b.write && b.text == a.text => {
                        // SAFETY: as above
                        let TX::Op(_, v) = (unsafe { &(*b.at).k }) else { continue };
                        mine.push(b.id());
                        at.push(&v[0] as *const TE);
                        match self.carry(lp, &v[1]) {
                            Some(c) if self.fx.c.has_refs(v[1].ty).unwrap_or(true) => {
                                // a reference to an old object would have to stay one
                                good &= c == Carry::Copy;
                                carry = Carry::Copy;
                            }
                            Some(_) => {}
                            None => good = false,
                        }
                        if !good {
                            why.entry(a.at).or_insert((b.sp, "it collects objects that existed before".into()));
                        }
                    }
                    Base::Fixed(k, x) if k != key => apart.push((format!("{key}|{k}"), Test::Apart(list.clone(), x))),
                    Base::Element(k, x, _) | Base::Some(k, x) => apart.push((format!("{key} in {k}"), Test::Absent(list.clone(), x))),
                    _ => {
                        good = false;
                        why.entry(a.at).or_insert((b.sp, "the list that it appends to is used in another way, too".into()));
                    }
                }
            }
            if !good {
                continue;
            }
            apart.into_iter().for_each(|(k, t)| tests.add(k, t));
            // SAFETY: as above
            let one = mine.len() == 1 && once(lp.body, mine[0].0);
            let ops = mine.iter().map(|w: &Write| w.0).collect();
            lp.allowed.extend(mine);
            out.push((key, Grow { list, at, ops, one, carry }));
        }
        out.into_iter().map(|g| g.1).collect()
    }

    /// Writes to places that no other round uses
    fn places<'t>(&mut self, lp: &mut Lp<'t>, tests: &mut Tests, why: &mut HashMap<*const TE, No>) -> Vec<(Places, Vec<Write>)> {
        let acts = lp.acts.clone();
        let mut out: Vec<(Places, Vec<Write>)> = vec![];
        let mut done: HashSet<(String, u8, Ty)> = HashSet::new();
        for w in acts.iter().filter(|a| a.write) {
            if lp.allowed.contains(&w.id()) {
                continue;
            }
            let base = w.base.map(|x| self.resolve(lp, x, &w.around, 0)).unwrap_or(Base::Unknown);
            let (key, list, kind) = match (&base, w.what) {
                (Base::Fixed(k, l), What::Elems) => (k.clone(), l.clone(), Kind::Elements),
                (Base::Element(k, l, _), What::Elems) => (k.clone(), l.clone(), Kind::Rows),
                (Base::Element(k, l, _), What::Field(_)) => (k.clone(), l.clone(), Kind::Objects),
                (Base::Fixed(..), What::Field(_)) => {
                    why.entry(w.at).or_insert((w.sp, "every round changes the same object".into()));
                    continue;
                }
                (Base::Some(..), _) | (Base::Unknown, What::Elems | What::Field(_)) => {
                    why.entry(w.at).or_insert((w.sp, format!("the compiler cannot tell which {} it changes", if w.what == What::Elems { "list" } else { "object" })));
                    continue;
                }
                _ => continue,
            };
            if !done.insert((key.clone(), kind as u8, w.ty)) {
                continue;
            }
            match self.places_in(lp, &acts, &key, &list, kind, w) {
                Ok((p, mine, more)) => {
                    more.into_iter().for_each(|(k, t)| tests.add(k, t));
                    lp.allowed.extend(&mine);
                    out.push((p, mine));
                }
                Err(e) => {
                    for a in acts.iter().filter(|a| a.write && a.ty == w.ty) {
                        why.entry(a.at).or_insert(e.clone());
                    }
                }
            }
        }
        out
    }
    #[allow(clippy::type_complexity)]
    fn places_in<'t>(&mut self, lp: &mut Lp<'t>, acts: &[Act<'t>], key: &str, list: &TE, kind: Kind, w: &Act<'t>) -> Result<(Places, Vec<Write>, Vec<(String, Test)>), No> {
        let (mut strides, mut rest, mut far, mut mine, mut tests): (Vec<Poly>, Vec<Poly>, Vec<Poly>, Vec<Write>, Vec<(String, Test)>) = Default::default();
        let mut reads = false;
        let fields: Vec<What> = acts.iter().filter(|a| a.write && a.ty == w.ty).map(|a| a.what).collect();
        for a in acts {
            if !fields.iter().any(|f| f.meets(a.what)) || !self.same(a.ty, w.ty) {
                continue;
            }
            let base = a.base.map(|x| self.resolve(lp, x, &a.around, 0)).unwrap_or(Base::Unknown);
            let spot = match (kind, base) {
                (Kind::Elements, Base::Fixed(k, _)) if k == key => self.spot(lp, a),
                (Kind::Elements, Base::Fixed(k, x)) => {
                    tests.push((format!("{key}|{k}"), Test::Apart(list.clone(), x)));
                    continue;
                }
                (Kind::Elements, Base::Element(k, x, _) | Base::Some(k, x)) => {
                    tests.push((format!("{key} in {k}"), Test::Absent(list.clone(), x)));
                    continue;
                }
                (_, Base::Element(k, _, p)) if k == key => Some(p),
                (_, Base::Element(k, x, _) | Base::Some(k, x)) if k != key => {
                    tests.push((format!("{key} and {k}"), Test::Disjoint(list.clone(), x)));
                    continue;
                }
                (_, Base::Fixed(k, x)) => {
                    tests.push((format!("{k} in {key}"), Test::Absent(x, list.clone())));
                    continue;
                }
                _ => return Err((a.sp, "the compiler cannot tell whether another round changes what it uses here".into())),
            };
            if a.write && a.what == What::All {
                return Err((a.sp, a.text.into()));
            }
            let Some((stride, r)) = spot.and_then(|p| by_round(&p)) else {
                return Err((a.sp, "the compiler cannot tell whether two rounds use the same place of the list".into()));
            };
            if a.write {
                match self.stored(a) {
                    Some(ty) if !self.fx.c.has_refs(ty).unwrap_or(true) => {}
                    Some(ty) => return Err((a.sp, format!("it stores a value of type {} in an old object", self.fx.c.t.show(ty)))),
                    None => return Err((a.sp, a.text.into())),
                }
                if stride.is_empty() {
                    return Err((a.sp, "every round changes the same place".into()));
                }
                mine.push(a.id());
            } else if stride.is_empty() {
                far.push(r);
                continue;
            } else {
                reads = true;
            }
            strides.push(stride);
            rest.push(r);
        }
        if strides.windows(2).any(|s| s[0] != s[1]) {
            return Err((w.sp, "the compiler cannot tell whether two rounds use the same place of the list".into()));
        }
        // a[i * n + j] with a loop over j that goes on in the next row: the test would never pass
        let wide = |m: &Vec<Atom>, v: &i64| m.iter().filter(|a| matches!(a, Atom::Inner(_))).count() == 1 && {
            let m: Vec<Atom> = m.iter().filter(|a| !matches!(a, Atom::Inner(_))).copied().collect();
            strides[0].get(&m).is_some_and(|s| v.unsigned_abs() >= s.unsigned_abs())
        };
        if rest.iter().any(|r| r.iter().any(|(m, v)| wide(m, v))) {
            return Err((w.sp, "different rounds change the same places".into()));
        }
        // xs[i] = xs[i - 1] ...
        let near = |a: &Poly, b: &Poly| match (plus(a.clone(), b, -1), strides[0].len(), strides[0].get(&vec![])) {
            (Some(d), 1, Some(s)) if d.len() == 1 => d.get(&vec![]).is_some_and(|d| d.unsigned_abs() >= s.unsigned_abs()),
            _ => false,
        };
        if rest.iter().any(|a| near(a, &rest[0])) {
            return Err((w.sp, "a round uses what another one changes".into()));
        }
        // the rows and objects themselves stay where they are
        if kind != Kind::Elements {
            let t = self.fx.c.t.sh(list.ty);
            for a in acts {
                if a.write && a.what != What::Size && self.same(a.ty, t) {
                    return Err((a.sp, a.text.into()));
                }
            }
        }
        rest.sort();
        rest.dedup();
        far.sort();
        far.dedup();
        Ok((Places { list: list.clone(), kind, stride: strides.remove(0), rest, far, reads }, mine, tests))
    }

    // -------------------------------------------------------------------- the free and the ordered part

    /// The type of what this write stores; None: nobody knows
    fn stored(&mut self, a: &Act) -> Option<Ty> {
        match (a.what, self.fx.c.t.k(a.ty).clone()) {
            (What::Elems, TyK::List(t)) => Some(t),
            (What::Field(k), TyK::Adt(..)) => {
                let i = self.fx.c.class_inst(a.ty).ok()?;
                self.fx.c.class_insts[i].fields.get(k as usize).map(|f| f.ty)
            }
            _ => None,
        }
    }
    /// The first ordered act that may change what `a` uses
    fn clash<'t>(&mut self, lp: &mut Lp<'t>, a: &Act<'t>, later: &Later<'t>, tests: &mut Tests) -> Option<Act<'t>> {
        for w in &later.writes {
            if !w.what.meets(a.what) || !self.same(a.ty, w.ty) {
                continue;
            }
            let x = a.base.map(|x| self.resolve(lp, x, &a.around, 0)).unwrap_or(Base::Unknown);
            let y = w.base.map(|x| self.resolve(lp, x, &w.around, 0)).unwrap_or(Base::Unknown);
            match (x, y) {
                (Base::Fixed(j, x), Base::Fixed(k, y)) if j != k => tests.add(format!("{j}|{k}"), Test::Apart(x, y)),
                _ => return Some(w.clone()),
            }
        }
        None
    }

    /// Why this piece of the body has to run in order; `known` is a reason that was found already. When it has to, `later` learns what it changes.
    fn cause<'t>(&mut self, lp: &mut Lp<'t>, n: &Node<'t>, known: Option<No>, later: &mut Later<'t>, tests: &mut Tests, why: &HashMap<*const TE, No>) -> Option<No> {
        let (mut acts, mut out) = (vec![], Acts::default());
        let mut cx = std::mem::replace(&mut lp.cx, Cx::new(&[]));
        let mut no: Option<No> = known;
        let sets = match n {
            Node::S(s) => {
                self.collect(&mut cx, std::slice::from_ref(*s), &mut acts, &mut out);
                no = no.or(leaves(std::slice::from_ref(*s), 0).map(|sp| (sp, "the loop may end here".into())));
                Sets::of(self.fx.c, &self.changers, std::slice::from_ref(*s)).count.into_keys().collect::<Vars>()
            }
            Node::E(e) => {
                self.collect_in(&mut cx, e, &mut acts, &mut out);
                let mut v = Vars::new();
                each_in(e, &mut vec![], &mut |n, _| match n {
                    Node::E(TE { k: TX::Walrus(l, _), .. }) => drop(v.insert(Var::L(*l))),
                    Node::E(TE { k: TX::WalrusGlobal(g, _), .. }) => drop(v.insert(Var::G(*g))),
                    Node::S(s) => v.extend(Sets::of(self.fx.c, &self.changers, std::slice::from_ref(s)).count.into_keys()),
                    _ => {}
                });
                v
            }
        };
        lp.cx = cx;
        // variables that carry something from round to round
        if no.is_none() {
            let (c, vars, locals, both, asked) = (&*self.fx.c, &later.vars, lp.locals, &lp.both, &lp.asked);
            let text = |v: Var| match v {
                Var::L(l) if both.contains(&l) => format!("the object in {} would be needed on two cores at the same time", show_var(c, locals, v)),
                Var::G(g) if asked.contains(&g) => format!("a function that it calls uses the global variable '{}', which the loop changes", c.globals[g as usize].name),
                _ => format!("{} goes from one round into the next", show_var(c, locals, v)),
            };
            let mut look = |n: Node, _: &Around| {
                if let (Node::E(e), None) = (&n, &no) {
                    let v = match &e.k {
                        TX::Local(l) => Var::L(*l),
                        TX::Global { id, .. } => Var::G(*id),
                        _ => return,
                    };
                    if vars.contains(&v) {
                        no = Some((e.sp, text(v)));
                    }
                }
            };
            match n {
                Node::S(s) => each(std::slice::from_ref(*s), &mut vec![], &mut look),
                Node::E(e) => each_in(e, &mut vec![], &mut look),
            }
            if let (Some(v), true) = (sets.iter().find(|v| vars.contains(v)), no.is_none()) {
                let sp = match n {
                    Node::S(s) => s.sp,
                    Node::E(e) => e.sp,
                };
                no = Some((sp, text(*v)));
            }
        }
        let no = no.or(out.noise.clone()).or_else(|| {
            let sp = match n {
                Node::S(s) => s.sp,
                Node::E(e) => e.sp,
            };
            if let Some(g) = out.far.iter().next() {
                return Some((sp, format!("a function that it calls sets the global variable '{}'", self.fx.c.globals[*g as usize].name)));
            }
            let g = out.gets.iter().find(|g| later.globals.contains(g) || later.vars.contains(&Var::G(**g)))?;
            Some((sp, format!("a function that it calls uses the global variable '{}', which the loop changes", self.fx.c.globals[*g as usize].name)))
        });
        let no = no.or_else(|| acts.iter().find(|a| a.write && !lp.allowed.contains(&a.id())).map(|a| why.get(&a.at).cloned().unwrap_or((a.sp, a.text.to_string()))));
        let no = no.or_else(|| {
            for a in &acts {
                if let Some(w) = self.clash(lp, a, later, tests) {
                    return Some((a.sp, format!("it uses what the loop changes in {}", line(w.sp))));
                }
            }
            None
        });
        if no.is_some() {
            later.vars.extend(sets);
            later.globals.extend(&out.far);
            for a in acts {
                // places that the free part writes to are not at rest
                if lp.allowed.contains(&a.id()) {
                    lp.allowed.remove(&a.id());
                } else {
                    let met: Vec<Act<'t>> = lp.acts.iter().filter(|w| w.write && lp.allowed.contains(&w.id())).cloned().collect();
                    let mine = Later { writes: met, ..Later::default() };
                    while let Some(w) = self.clash(lp, &a, &Later { writes: mine.writes.iter().filter(|w| lp.allowed.contains(&w.id())).cloned().collect(), ..Later::default() }, tests) {
                        lp.allowed.remove(&w.id());
                    }
                }
                if a.write && !later.writes.iter().any(|w| w.id() == a.id()) {
                    later.writes.push(a);
                }
            }
        }
        no
    }

    fn split<'t>(&mut self, lp: &mut Lp<'t>, b: &'t [TS], later: &mut Later<'t>, tests: &mut Tests, why: &HashMap<*const TE, No>, first: &mut Option<No>) -> Result<Vec<Step>, No> {
        let mut out: Vec<Step> = vec![];
        for s in b {
            // a round that ends the loop does not get to what follows
            let over = out.iter().any(leaves_step).then(|| (s.sp, "the loop may end before it".to_string()));
            match &s.k {
                SX::Continue => out.push(Step::Next),
                SX::Block(b) => out.extend(self.split(lp, b, later, tests, why, first)?),
                SX::If(c, x, y) if over.is_none() && self.cause(lp, &Node::E(c), None, later, tests, why).is_none() => {
                    let (yes, no) = (self.split(lp, x, later, tests, why, first)?, self.split(lp, y, later, tests, why, first)?);
                    if yes.iter().chain(&no).all(|x| matches!(x, Step::Free(_))) {
                        out.push(Step::Free(s));
                    } else {
                        out.push(Step::If { c, yes, no });
                    }
                }
                _ => match self.cause(lp, &Node::S(s), over, later, tests, why) {
                    None => {
                        if let Some(sp) = nexts(std::slice::from_ref(s)) {
                            // the ordered part would have to know
                            if first.is_some() {
                                return Err((sp, "'continue' in the middle of a statement".into()));
                            }
                        }
                        out.push(Step::Free(s));
                    }
                    Some(no) => {
                        first.get_or_insert(no);
                        let mut parts = vec![];
                        self.hoist(lp, s, later, tests, why, &mut parts);
                        let vars = self.carried(lp, s, &parts, later);
                        out.push(Step::Ordered { s, parts, vars });
                    }
                },
            }
        }
        Ok(out)
    }

    /// Expensive parts of an ordered statement that are free themselves and that it evaluates exactly once
    fn hoist<'t>(&mut self, lp: &mut Lp<'t>, s: &'t TS, later: &mut Later<'t>, tests: &mut Tests, why: &HashMap<*const TE, No>, out: &mut Vec<(*const TE, Carry)>) {
        match &s.k {
            SX::Expr(e) | SX::Return(Some(e)) | SX::Raise(Some(e)) | SX::If(e, ..) => self.hoist_in(lp, e, later, tests, why, out),
            SX::Set(p, v) | SX::Aug(p, _, v) => {
                self.hoist_in(lp, v, later, tests, why, out);
                kids_of(p).0.into_iter().for_each(|x| self.hoist_in(lp, x, later, tests, why, out));
            }
            SX::For(srcs, ..) => for x in srcs.iter().flat_map(|x| &x.e) {
                match &x.k {
                    // the loop does not even make these lists
                    TX::List(_) | TX::Slice(..) => kids_of(x).0.into_iter().for_each(|x| self.hoist_in(lp, x, later, tests, why, out)),
                    _ => self.hoist_in(lp, x, later, tests, why, out),
                }
            },
            SX::Arms(v) => {
                if let Some(a) = v.first() {
                    self.hoist_in(lp, &a.cond, later, tests, why, out);
                }
            }
            _ => {}
        }
    }
    fn hoist_in<'t>(&mut self, lp: &mut Lp<'t>, e: &'t TE, later: &mut Later<'t>, tests: &mut Tests, why: &HashMap<*const TE, No>, out: &mut Vec<(*const TE, Carry)>) {
        if self.weight_of(e, 0).0 < 12 {
            return;
        }
        // to hand over a copy is more work than to make one
        if matches!(e.k, TX::List(_) | TX::Slice(..) | TX::Op("list.copy", _)) && kids_of(e).0.into_iter().all(|x| self.weight_of(x, 0).0 < 12) {
            return;
        }
        if !matches!(e.k, TX::Spawn(_)) && !matches!(self.fx.c.t.k(e.ty), TyK::Unit | TyK::Never | TyK::Item(_)) {
            // looking at it must not make anything ordered that is not
            let kept = (later.vars.clone(), later.writes.clone(), later.globals.clone(), lp.allowed.clone());
            let free = self.cause(lp, &Node::E(e), None, later, tests, why).is_none();
            (later.vars, later.writes, later.globals, lp.allowed) = kept;
            if free {
                if let Some(c) = self.carry(lp, e) {
                    return out.push((e, c));
                }
            }
        }
        match &e.k {
            TX::And(a, _) | TX::Or(a, _) | TX::Coalesce(a, _) | TX::Cond(a, ..) => self.hoist_in(lp, a, later, tests, why, out),
            TX::Block(..) => {}
            // the task makes the call
            TX::Spawn(c) => kids_of(c).0.into_iter().for_each(|x| self.hoist_in(lp, x, later, tests, why, out)),
            _ => kids_of(e).0.into_iter().for_each(|x| self.hoist_in(lp, x, later, tests, why, out)),
        }
    }
    /// Variables set by the free part that an ordered statement reads
    fn carried<'t>(&mut self, lp: &mut Lp<'t>, s: &'t TS, parts: &[(*const TE, Carry)], later: &mut Later<'t>) -> Vec<(Var, Carry)> {
        let mut read: BTreeMap<Var, &'t TE> = BTreeMap::new();
        fn go<'t>(e: &'t TE, parts: &[(*const TE, Carry)], f: &mut dyn FnMut(&'t TE)) {
            if parts.iter().any(|p| std::ptr::eq(p.0, e)) {
                return;
            }
            f(e);
            let (es, bs) = kids_of(e);
            es.into_iter().for_each(|x| go(x, parts, f));
            bs.into_iter().for_each(|b| all(b, parts, f));
        }
        fn all<'t>(b: &'t [TS], parts: &[(*const TE, Carry)], f: &mut dyn FnMut(&'t TE)) {
            for s in b {
                let (es, bs) = parts_of(s);
                es.into_iter().for_each(|x| go(x, parts, f));
                bs.into_iter().for_each(|b| all(b, parts, f));
            }
        }
        all(std::slice::from_ref(s), parts, &mut |e| {
            let v = match &e.k {
                TX::Local(l) => Var::L(*l),
                TX::Global { id, .. } => Var::G(*id),
                _ => return,
            };
            if lp.sets.count.contains_key(&v) && !later.vars.contains(&v) {
                read.insert(v, e);
            }
        });
        // ... and those that somebody reads behind the loop, when this statement may end it: with `return` that is only what other functions see
        let mut left: Vec<(Var, TE)> = vec![];
        if leaves(std::slice::from_ref(s), 0).is_some() {
            let all = breaks(std::slice::from_ref(s));
            for v in lp.after.clone() {
                if !lp.sets.count.contains_key(&v) || later.vars.contains(&v) || read.contains_key(&v) || !(all || matches!(v, Var::G(_))) {
                    continue;
                }
                if !lp.before.get(&(s as *const TS)).is_some_and(|b| b.contains(&v)) {
                    later.vars.insert(v); // it may have the value of an earlier round
                    continue;
                }
                let (k, ty) = match v {
                    Var::L(l) => (TX::Local(l), lp.locals[l as usize].ty),
                    Var::G(g) => (TX::Global { id: g, checked: false }, self.fx.c.globals[g as usize].ty),
                };
                left.push((v, TE { k, ty, sp: s.sp }));
            }
        }
        let mut out = vec![];
        for (v, e) in left {
            match self.carry(lp, &e) {
                Some(c) => out.push((v, c)),
                None => drop(later.vars.insert(v)),
            }
        }
        for (v, e) in read {
            match self.carry(lp, e) {
                Some(c) => out.push((v, c)),
                None => drop(later.vars.insert(v)), // whoever sets it belongs to the ordered part, too
            }
        }
        out
    }
    fn carry(&mut self, lp: &mut Lp, e: &TE) -> Option<Carry> {
        if !self.fx.c.has_refs(e.ty).unwrap_or(true) || self.old(lp, e, 0) {
            return Some(Carry::Plain);
        }
        let types = self.fx.reach_types(e.ty)?;
        if types.iter().any(|t| matches!(self.fx.c.t.k(*t), TyK::File | TyK::Task(_) | TyK::Chan(_) | TyK::Py | TyK::Ptr | TyK::CStr | TyK::Item(_))) {
            return None;
        }
        if self.fx.mutable(e.ty) && self.fx.expr(&mut lp.cx, e).all() != 0 {
            return None;
        }
        Some(Carry::Copy)
    }
    /// Is this surely an object that existed before the loop?
    fn old(&mut self, lp: &Lp, e: &TE, depth: u32) -> bool {
        match &e.k {
            _ if depth > 8 => false,
            TX::Str(_) => true,
            TX::Local(_) | TX::Global { .. } => {
                let Some(v) = root_of(self.fx.c, e) else { return false };
                match (lp.sets.count.get(&v), self.behind(lp, e)) {
                    (None, _) => true,
                    (_, Some((x, _))) => self.old(lp, x, depth + 1),
                    _ => false,
                }
            }
            TX::TupleGet(b, _) => match self.behind(lp, e) {
                Some((x, _)) => self.old(lp, x, depth + 1),
                None => self.old(lp, b, depth + 1),
            },
            TX::Field(b, ..) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::Some(b) | TX::VariantField(b, ..) => self.old(lp, b, depth + 1),
            TX::Index(b, _) => !matches!(self.fx.c.t.k(b.ty), TyK::Str) && self.old(lp, b, depth + 1),
            _ => false,
        }
    }

    // -------------------------------------------------------------------- how much work is it?

    /// Rough number of steps, and whether every run takes about as many
    fn weight(&mut self, b: &[TS], depth: u32) -> (u64, bool) {
        let mut r = (0u64, true);
        let add = |r: &mut (u64, bool), x: (u64, bool), n: u64| *r = (r.0.saturating_add(x.0.saturating_mul(n)).min(1 << 40), r.1 && x.1);
        for s in b {
            match &s.k {
                SX::For(srcs, a, e) => {
                    let mut n = None;
                    for x in srcs {
                        if let (Src::Range, [TE { k: TX::Int(a), .. }, TE { k: TX::Int(b), .. }, TE { k: TX::Int(s), .. }]) = (x.kind, &x.e[..]) {
                            n = Some(((b - a) / s).clamp(0, 1 << 30) as u64);
                        }
                        if let (Src::List, TX::List(v)) = (x.kind, &x.e[0].k) {
                            n = Some(v.len() as u64);
                        }
                        x.e.iter().for_each(|e| add(&mut r, self.weight_of(e, depth), 1));
                    }
                    add(&mut r, self.weight(a, depth), n.unwrap_or(50));
                    add(&mut r, self.weight(e, depth), 1);
                    r.1 &= n.is_some_and(|n| n <= 64);
                }
                SX::While(c, a, e) => {
                    add(&mut r, self.weight_of(c, depth), 50);
                    add(&mut r, self.weight(a, depth), 50);
                    add(&mut r, self.weight(e, depth), 1);
                    r.1 = false;
                }
                _ => {
                    let (es, bs) = parts_of(s);
                    es.into_iter().for_each(|e| add(&mut r, self.weight_of(e, depth), 1));
                    bs.into_iter().for_each(|b| add(&mut r, self.weight(b, depth), 1));
                }
            }
        }
        r
    }
    fn weight_of(&mut self, e: &TE, depth: u32) -> (u64, bool) {
        let mut r = match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::Str(_) | TX::Local(_) | TX::Global { .. } | TX::None | TX::Num(_) | TX::Cast(..) => (0, true),
            TX::Call(i, _) | TX::CallItem(i, ..) | TX::New(Some(i), ..) => {
                if depth > 4 || self.closure(*i).len() > 200 {
                    (5000, false)
                } else {
                    let x = match self.weights.get(&(*i, depth)) {
                        Some(x) => *x,
                        None => {
                            let x = self.weight(self.stmts(*i), depth + 1);
                            self.weights.insert((*i, depth), x);
                            x
                        }
                    };
                    (x.0 + 2, x.1)
                }
            }
            TX::CallVirt(..) | TX::CallFn(..) => (50, false),
            TX::New(..) if struct_like(self.fx.c, e.ty) => (1, true),
            // the 12 of f"{x:12}"
            TX::FStr(p) if p.iter().all(|x| matches!(x, FP::Lit(_))) => (0, true),
            TX::New(..) | TX::Variant(..) | TX::FStr(_) | TX::List(_) | TX::Dict(_) | TX::Set(_) | TX::MakeItem(..) => (20, false),
            TX::Slice(..) => (30, false),
            TX::Op("len" | "min2" | "max2" | "abs" | "ord" | "local.mark" | "local.checked" | "nullptr" | "unset" | "zero" | "field.has", _) => (1, true),
            TX::Op("list.append" | "dict.get" | "dict.get_or" | "in.dict" | "in.set", _) => (8, true),
            TX::Op(..) => (40, false),
            TX::CallExtern(i, _) => (if matches!(self.fx.c.externs[*i as usize].def.name.trim_start_matches("__builtin_"), "sqrt" | "fabs" | "floor" | "ceil" | "trunc" | "rint" | "copysign") { 4 } else { 20 }, true),
            TX::Bin(BinOp::Div | BinOp::FloorDiv | BinOp::Mod | BinOp::Pow, ..) => (4, true),
            TX::Index(b, _) if !matches!(self.fx.c.t.k(b.ty), TyK::List(_)) => (10, true),
            _ => (1, true),
        };
        let (es, bs) = kids_of(e);
        for x in es {
            let y = self.weight_of(x, depth);
            r = (r.0.saturating_add(y.0).min(1 << 40), r.1 && y.1);
        }
        for b in bs {
            let y = self.weight(b, depth);
            r = (r.0.saturating_add(y.0).min(1 << 40), r.1 && y.1);
        }
        r
    }
    /// What the thread of the program has to do itself for each round
    fn tail(&mut self, x: &Step) -> u64 {
        match x {
            Step::Free(_) | Step::Next => 0,
            // SAFETY: the pointers refer into the function's body, see `stmts`
            Step::Ordered { s, parts, vars } => unsafe {
                let mut n = self.weight(std::slice::from_ref(&**s), 0).0 + 2 + vars.len() as u64;
                for p in parts {
                    n = n.saturating_sub(self.weight_of(&*p.0, 0).0) + if p.1 == Carry::Copy { 30 } else { 1 };
                }
                n
            },
            Step::If { yes, no, .. } => 1 + yes.iter().chain(no).map(|x| self.tail(x)).sum::<u64>(),
        }
    }
    /// May it need much memory, or a deep stack?
    fn greedy(&mut self, b: &[TS]) -> bool {
        let (mut hit, mut calls) = (false, vec![]);
        fn check(c: &Checker, e: &TE) -> bool {
            match &e.k {
                TX::New(..) => !struct_like(c, e.ty),
                TX::List(_) | TX::Dict(_) | TX::Set(_) | TX::Slice(..) | TX::FStr(_) | TX::MakeItem(..) | TX::ItemFn(..) | TX::Variant(..) | TX::Bytes(_) => true,
                TX::Op(n, _) => !matches!(*n, "len" | "min2" | "max2" | "abs" | "ord" | "local.mark" | "local.checked" | "nullptr" | "unset" | "zero" | "field.has" | "raise" | "never" | "prefetch"),
                _ => false,
            }
        }
        walk::deep(b, &mut |e| {
            hit |= check(self.fx.c, e);
            match &e.k {
                TX::Call(i, _) | TX::CallItem(i, ..) => calls.push(*i),
                TX::CallVirt(..) | TX::CallFn(..) => hit = true,
                _ => {}
            }
        }, &mut |_| {});
        for i in calls {
            for j in self.closure(i).iter() {
                if hit {
                    return true;
                }
                let mut again = vec![];
                walk::deep(self.stmts(*j), &mut |e| {
                    hit |= check(self.fx.c, e);
                    if let TX::Call(k, _) | TX::CallItem(k, ..) = &e.k {
                        again.push(*k);
                    }
                }, &mut |_| {});
                hit |= again.into_iter().any(|k| self.closure(k).contains(j));
            }
        }
        hit
    }
}

/// Which object an expression is
enum Base {
    /// The same one in all rounds
    Fixed(String, TE),
    /// An element of such a list, at a known place
    Element(String, TE, Poly),
    /// ... or at any place
    Some(String, TE),
    Unknown,
}

#[derive(Default)]
struct Tests {
    keys: HashSet<String>,
    list: Vec<Test>,
}
impl Tests {
    fn add(&mut self, key: String, t: Test) {
        if self.keys.insert(key) {
            self.list.push(t);
        }
    }
}

/// The first `break` or `return` that leaves the loop around `b`; `depth`: loops in between
fn leaves(b: &[TS], depth: u32) -> Option<Span> {
    for s in b {
        let inner = depth + matches!(s.k, SX::For(..) | SX::While(..)) as u32;
        let hit = match &s.k {
            SX::Break if depth == 0 => Some(s.sp),
            SX::Return(_) => Some(s.sp),
            SX::For(_, a, e) | SX::While(_, a, e) => leaves(a, inner).or_else(|| leaves(e, depth)),
            _ => parts_of(s).1.into_iter().find_map(|b| leaves(b, inner)),
        };
        if hit.is_some() {
            return hit;
        }
    }
    None
}
fn nexts(b: &[TS]) -> Option<Span> {
    for s in b {
        let hit = match &s.k {
            SX::Continue => Some(s.sp),
            SX::For(_, _, e) | SX::While(_, _, e) => nexts(e),
            _ => parts_of(s).1.into_iter().find_map(nexts),
        };
        if hit.is_some() {
            return hit;
        }
    }
    None
}
fn leaves_step(x: &Step) -> bool {
    match x {
        // SAFETY: the pointer refers into the function's body
        Step::Ordered { s, .. } => leaves(std::slice::from_ref(unsafe { &**s }), 0).is_some(),
        Step::If { yes, no, .. } => yes.iter().chain(no).any(leaves_step),
        _ => false,
    }
}
/// Does every round run the expression `e`, a statement of its own, exactly once?
fn once(b: &[TS], e: *const TE) -> bool {
    for s in b {
        match &s.k {
            SX::Expr(x) if std::ptr::eq(x, e) => return true,
            SX::Block(b) if once(b, e) => return true,
            _ if nexts(std::slice::from_ref(s)).is_some() || leaves(std::slice::from_ref(s), 0).is_some() => return false,
            _ => {}
        }
    }
    false
}

/// Upper bound of log2 of the magnitude of a number
fn bits_of(c: &Checker, e: &TE) -> u32 {
    let of_type = match c.t.k(e.ty) {
        TyK::Int(k) => k.bits(),
        TyK::Bool => 1,
        _ => 64,
    };
    let r = match &e.k {
        TX::Int(v) => 128 - v.unsigned_abs().leading_zeros(),
        TX::Num(x) if c.t.is_int(x.ty) || c.t.sh(x.ty) == BOOL => bits_of(c, x),
        TX::Op("ord", _) => 21,
        TX::Op("len" | "list.count" | "str.count", _) => 47,
        TX::Bin(BinOp::Mod, _, b) => bits_of(c, b),
        TX::Bin(BinOp::And, a, b) => match (&a.k, &b.k) {
            (_, TX::Int(v)) | (TX::Int(v), _) if *v >= 0 => 128 - v.leading_zeros(),
            _ => 64,
        },
        TX::Bin(BinOp::Add | BinOp::Sub, a, b) => bits_of(c, a).max(bits_of(c, b)) + 1,
        TX::Bin(BinOp::Mul, a, b) => bits_of(c, a) + bits_of(c, b),
        TX::Bin(BinOp::Xor | BinOp::Or, a, b) => bits_of(c, a).max(bits_of(c, b)),
        TX::Cond(_, a, b) => bits_of(c, a).max(bits_of(c, b)),
        _ => 64,
    };
    r.min(of_type)
}
