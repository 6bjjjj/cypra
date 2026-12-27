//! The order in which a piece of the program reads and sets variables. Two questions about a loop are answered with it: which variables does a round read
//! before it has set them (they carry a value from one round into the next), and which ones are read after the loop.
use super::*;

/// A variable of a function, or one of a module
#[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Debug)]
pub enum Var {
    L(LocalId),
    G(u32),
}
pub type Vars = BTreeSet<Var>;
/// The variables that are surely set at a point of the program; None: the program never gets there
type At = Option<Vars>;

fn meet(a: At, b: At) -> At {
    match (a, b) {
        (None, x) | (x, None) => x,
        (Some(a), Some(b)) => Some(&a & &b),
    }
}

/// What changes when something is stored into a place, or when a method changes the struct that is there
pub enum Home<'t> {
    /// A variable, or a part of the struct or tuple in it
    Var(Var),
    /// An object: a field or an element of it, and the object itself
    Object(&'t TE, &'t TE),
    /// A new value that nobody else knows
    Own,
    /// Something else. Whoever asks has to expect the worst: a kind of place that is missing here must never look like one that nobody knows.
    Unknown,
}
/// The kinds are those of `is_place` (check/stmts.rs), which decides what a program may store into.
pub fn home<'t>(c: &Checker, p: &'t TE) -> Home<'t> {
    match &p.k {
        TX::Local(l) => Home::Var(Var::L(*l)),
        TX::Global { id, .. } => Home::Var(Var::G(*id)),
        TX::Op("local.checked", a) => home(c, &a[0]),
        TX::Unwrap(b, _) | TX::Cast(b, _) | TX::TupleGet(b, _) => home(c, b),
        TX::Field(b, ..) | TX::Index(b, _) if struct_like(c, b.ty) => home(c, b),
        TX::Field(b, ..) | TX::Index(b, _) => Home::Object(p, b),
        TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallExtern(..) | TX::CallFn(..) | TX::New(..) | TX::Tuple(..) | TX::Op(..) => Home::Own,
        _ => Home::Unknown,
    }
}
/// The variable that a place is, or is a part of: `p.x` of a struct
pub fn root_of(c: &Checker, p: &TE) -> Option<Var> {
    if let Home::Var(v) = home(c, p) { Some(v) } else { None }
}
/// Does this method change the struct that it belongs to, itself or through another method of the same struct?
pub fn changes_self(c: &Checker, i: InstId, seen: &mut HashSet<InstId>) -> bool {
    let x = &c.insts[i as usize];
    let struct_method = x.item.is_none() && x.self_ty.is_some_and(|s| c.kind_of(s) == Some(ClassKind::Struct)) && !x.def.has_decorator("staticmethod");
    if !struct_method || !seen.insert(i) {
        return false;
    }
    let Some(me) = x.body.params.first().copied() else { return false };
    let mine = |p: &TE| match home(c, p) {
        Home::Var(v) => v == Var::L(me),
        Home::Unknown => true,
        _ => false,
    };
    let (hit, mut calls) = (std::cell::Cell::new(false), vec![]);
    walk::deep(&x.body.stmts, &mut |e| match &e.k {
        TX::Call(j, a) => calls.extend(a.first().filter(|a| mine(a)).map(|_| *j)),
        TX::CallItem(j, env, _) if mine(env) => calls.push(*j),
        TX::Op("field.del", a) => hit.set(hit.get() || mine(&a[0])),
        _ => {}
    }, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { hit.set(hit.get() || mine(p)) });
    hit.get() || calls.into_iter().any(|j| changes_self(c, j, seen))
}
/// The struct that this call changes: a method gets the address of the place where it is, also when the method was taken from the struct before (`f = p.bump`).
pub fn changed_by<'t>(c: &Checker, changers: &HashSet<InstId>, e: &'t TE) -> Option<&'t TE> {
    match &e.k {
        TX::Call(i, a) if changers.contains(i) => a.first(),
        TX::CallItem(i, env, _) if changers.contains(i) && c.insts[*i as usize].item.is_none() => Some(env),
        _ => None,
    }
}
pub fn struct_like(c: &Checker, t: Ty) -> bool {
    c.kind_of(t) == Some(ClassKind::Struct) || matches!(c.t.k(t), TyK::Opt(x) if c.kind_of(*x) == Some(ClassKind::Struct))
}

/// Statements and expressions that belong directly to a statement or an expression, in the order of evaluation
pub fn parts_of(s: &TS) -> (Vec<&TE>, Vec<&[TS]>) {
    let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
    walk::walk(s, &mut |e| es.push(e), &mut |b| bs.push(b));
    // SAFETY: the pointers refer into `s`
    unsafe { (es.into_iter().map(|e| &*e).collect(), bs.into_iter().map(|b| &*b).collect()) }
}
pub fn kids_of(e: &TE) -> (Vec<&TE>, Vec<&[TS]>) {
    let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
    walk::walk_expr(e, &mut |x| es.push(x), &mut |b| bs.push(b));
    // SAFETY: the pointers refer into `e`
    unsafe { (es.into_iter().map(|e| &*e).collect(), bs.into_iter().map(|b| &*b).collect()) }
}

/// Does a `break` in `b` leave the loop around it?
pub fn breaks(b: &[TS]) -> bool {
    b.iter().any(|s| match &s.k {
        SX::Break => true,
        SX::For(_, _, e) | SX::While(_, _, e) => breaks(e),
        _ => parts_of(s).1.into_iter().any(breaks),
    })
}

pub struct Order<'a> {
    pub c: &'a Checker,
    /// Loops around the current statement: the state where they are left by `break`, and where their next round begins
    pub loops: Vec<(At, At)>,
    /// Reads of variables that may not have been set
    pub early: BTreeMap<Var, Span>,
    /// Of these the program itself does not know whether they were ever set
    pub unsure: Vars,
    /// Only reads of these are of interest
    pub watch: Option<Vars>,
    /// This loop takes the values of the watched variables away
    pub cut: *const TS,
    /// What is surely set in front of these statements, whichever way leads there
    pub before: HashMap<*const TS, Vars>,
}

impl<'a> Order<'a> {
    pub fn new(c: &'a Checker) -> Order<'a> {
        Order { c, loops: vec![], early: BTreeMap::new(), unsure: Vars::new(), watch: None, cut: std::ptr::null(), before: HashMap::new() }
    }
    /// One round of a loop. Returns the state at its end; `early` then holds what it needs from outside or from the round before.
    pub fn one_round(&mut self, b: &[TS], head: &[Var]) -> At {
        self.round(b, head, &Vars::new()).1
    }

    fn cuts(&self, b: &[TS]) -> bool {
        let mut hit = false;
        if !self.cut.is_null() {
            walk::deep(b, &mut |_| {}, &mut |s| hit |= std::ptr::eq(s, self.cut));
        }
        hit
    }
    fn round(&mut self, b: &[TS], head: &[Var], st: &Vars) -> (At, At) {
        self.loops.push((None, None));
        let mut s = st.clone();
        s.extend(head);
        let end = self.block(b, Some(s));
        let (left, next) = self.loops.pop().unwrap();
        (left, meet(end, next))
    }
    /// All rounds: the state after a `break`, and the one after the last round or without any
    fn rounds(&mut self, b: &[TS], head: &[Var], st: Vars) -> (At, At) {
        let (left, end) = self.round(b, head, &st);
        if !self.cuts(b) {
            return (left, Some(st)); // what is set stays set
        }
        let again = meet(Some(st), end).unwrap();
        let (left2, end2) = self.round(b, head, &again);
        (meet(left, left2), meet(Some(again), end2))
    }

    pub fn block(&mut self, b: &[TS], mut st: At) -> At {
        for s in b {
            st = self.stmt(s, st);
        }
        st
    }
    fn stmt(&mut self, s: &TS, st: At) -> At {
        let mut st = st?;
        self.before.entry(s).and_modify(|b| *b = &*b & &st).or_insert_with(|| st.clone());
        match &s.k {
            SX::Expr(e) | SX::Yield(e) => self.expr(e, &mut st),
            SX::Set(p, v) => {
                self.expr(v, &mut st);
                self.store(p, s.sp, &mut st);
            }
            SX::Aug(p, _, v) => {
                self.expr(p, &mut st);
                self.expr(v, &mut st);
                self.store(p, s.sp, &mut st);
            }
            SX::If(c, a, b) => {
                self.expr(c, &mut st);
                let x = self.block(a, Some(st.clone()));
                return meet(x, self.block(b, Some(st)));
            }
            SX::While(c, b, e) => {
                self.expr(c, &mut st);
                let (left, mut next) = self.rounds(b, &[], st);
                if let Some(n) = &mut next {
                    self.expr(c, n);
                }
                let done = if matches!(c.k, TX::Bool(true)) { None } else { next };
                return meet(left, self.block(e, done));
            }
            SX::For(srcs, b, e) => {
                srcs.iter().flat_map(|x| &x.e).for_each(|x| self.expr(x, &mut st));
                if std::ptr::eq(s, self.cut) {
                    let end = self.block(e, Some(Vars::new()));
                    // `break` goes past the else block
                    return if breaks(b) { Some(Vars::new()) } else { end };
                }
                let head: Vec<Var> = srcs.iter().flat_map(|x| &x.vars).filter(|v| **v != u32::MAX).map(|v| Var::L(*v)).collect();
                let (left, next) = self.rounds(b, &head, st);
                return meet(left, self.block(e, next));
            }
            SX::ParFor { lo, hi, body, .. } => {
                self.expr(lo, &mut st);
                self.expr(hi, &mut st);
                self.rounds(body, &[], st.clone());
            }
            SX::Arms(v) => {
                let mut out = None;
                for a in v {
                    self.expr(&a.cond, &mut st);
                    let mut t = self.block(&a.binds, Some(st.clone()));
                    if let (Some(g), Some(t)) = (&a.guard, &mut t) {
                        self.expr(g, t);
                    }
                    out = meet(out, self.block(&a.body, t));
                }
                return meet(out, Some(st));
            }
            SX::Return(e) | SX::Raise(e) => {
                if let Some(e) = e {
                    self.expr(e, &mut st);
                }
                return None;
            }
            SX::Break | SX::Continue => {
                if let Some(l) = self.loops.last_mut() {
                    let to = if matches!(s.k, SX::Break) { &mut l.0 } else { &mut l.1 };
                    *to = meet(to.take(), Some(st));
                }
                return None;
            }
            SX::Try { body, handlers, orelse, finally } => {
                // an exception may come at any point of the body
                let from = if self.cuts(body) { Vars::new() } else { st.clone() };
                let end = self.block(body, Some(st));
                let mut out = self.block(orelse, end);
                for h in handlers {
                    let mut t = from.clone();
                    t.extend(h.var.map(Var::L));
                    out = meet(out, self.block(&h.body, Some(t)));
                }
                self.block(finally, Some(from));
                return self.block(finally, out);
            }
            SX::Block(b) => return self.block(b, Some(st)),
        }
        Some(st)
    }

    fn read(&mut self, v: Var, sp: Span, st: &Vars) {
        if !st.contains(&v) && self.watch.as_ref().is_none_or(|w| w.contains(&v)) {
            self.early.entry(v).or_insert(sp);
        }
    }
    fn store(&mut self, p: &TE, sp: Span, st: &mut Vars) {
        match &p.k {
            TX::Local(l) => {
                st.insert(Var::L(*l));
            }
            TX::Global { id, .. } => {
                st.insert(Var::G(*id));
            }
            // a part of a struct in a variable: the rest keeps its value, so this reads the variable
            _ => kids_of(p).0.into_iter().for_each(|x| self.expr(x, st)),
        }
    }
    fn expr(&mut self, e: &TE, st: &mut Vars) {
        match &e.k {
            TX::Local(l) => self.read(Var::L(*l), e.sp, st),
            TX::Global { id, checked } => {
                if *checked {
                    self.unsure.insert(Var::G(*id));
                }
                self.read(Var::G(*id), e.sp, st);
            }
            TX::Op("local.mark" | "global.set", _) => {}
            TX::Op("local.checked", v) => {
                if let TX::Local(l) = v[0].k {
                    self.unsure.insert(Var::L(l));
                }
                self.expr(&v[0], st);
            }
            TX::Walrus(l, v) => {
                self.expr(v, st);
                st.insert(Var::L(*l));
            }
            TX::WalrusGlobal(g, v) => {
                self.expr(v, st);
                st.insert(Var::G(*g));
            }
            TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) => {
                self.expr(a, st);
                self.expr(b, &mut st.clone());
            }
            TX::Cond(c, a, b) => {
                self.expr(c, st);
                let mut t = st.clone();
                self.expr(a, &mut t);
                self.expr(b, st);
                *st = &t & st;
            }
            TX::Block(b, r) => {
                let before = st.clone();
                if let Some(s) = self.block(b, Some(std::mem::take(st))) {
                    *st = s;
                    self.expr(r, st);
                } else {
                    *st = before;
                }
            }
            _ => {
                let (es, bs) = kids_of(e);
                es.into_iter().for_each(|x| self.expr(x, st));
                bs.into_iter().for_each(|b| {
                    self.block(b, Some(st.clone()));
                });
            }
        }
    }
}

/// Header variables of the loops around a place, the innermost loop last
pub type Around<'t> = Vec<&'t [LoopSrc]>;
pub enum Node<'t> {
    S(&'t TS),
    E(&'t TE),
}
/// Every statement and expression at any depth, with the loops around it
pub fn each<'t>(b: &'t [TS], around: &mut Around<'t>, f: &mut dyn FnMut(Node<'t>, &Around<'t>)) {
    for s in b {
        f(Node::S(s), around);
        if let SX::For(srcs, a, e) = &s.k {
            srcs.iter().flat_map(|x| &x.e).for_each(|x| each_in(x, around, f));
            around.push(srcs);
            each(a, around, f);
            around.pop();
            each(e, around, f);
            continue;
        }
        let (es, bs) = parts_of(s);
        es.into_iter().for_each(|e| each_in(e, around, f));
        bs.into_iter().for_each(|b| each(b, around, f));
    }
}
pub fn each_in<'t>(e: &'t TE, around: &mut Around<'t>, f: &mut dyn FnMut(Node<'t>, &Around<'t>)) {
    f(Node::E(e), around);
    let (es, bs) = kids_of(e);
    bs.into_iter().for_each(|b| each(b, around, f));
    es.into_iter().for_each(|x| each_in(x, around, f));
}

/// How variables get their values in a piece of the program, whatever the order
#[derive(Default)]
pub struct Sets<'t> {
    /// Number of statements that set the variable; 1000 more for each one that only changes a part of it
    pub count: BTreeMap<Var, u32>,
    /// The value and the loops around it, when it is the only one
    pub value: BTreeMap<Var, (&'t TE, Around<'t>)>,
    /// Number of loops that have the variable in their header
    pub header: BTreeMap<Var, u32>,
}
impl<'t> Sets<'t> {
    pub fn of(c: &Checker, changers: &HashSet<InstId>, b: &'t [TS]) -> Sets<'t> {
        let mut out = Sets::default();
        let mut around = vec![];
        each(b, &mut around, &mut |n, around| {
            let mut place = |p: &TE, value: Option<&'t TE>| {
                let (v, n) = match &p.k {
                    TX::Local(l) => (Var::L(*l), 1),
                    TX::Global { id, .. } => (Var::G(*id), 1),
                    _ => match root_of(c, p) {
                        Some(v) => (v, 1000),
                        None => return,
                    },
                };
                *out.count.entry(v).or_default() += n;
                if let (Some(x), 1) = (value, n) {
                    out.value.insert(v, (x, around.clone()));
                }
            };
            match n {
                Node::E(e) => match &e.k {
                    TX::Walrus(l, v) => place(&TE { k: TX::Local(*l), ty: e.ty, sp: e.sp }, Some(v)),
                    TX::WalrusGlobal(g, v) => place(&TE { k: TX::Global { id: *g, checked: false }, ty: e.ty, sp: e.sp }, Some(v)),
                    TX::Op("name.del", v) => place(&v[0], None),
                    // the struct in the variable changes
                    _ => if let Some(v) = changed_by(c, changers, e).and_then(|p| root_of(c, p)) {
                        *out.count.entry(v).or_default() += 1000;
                    }
                },
                Node::S(s) => match &s.k {
                    SX::Set(p, v) => place(p, Some(v)),
                    SX::Aug(p, ..) => place(p, None),
                    SX::For(srcs, ..) => {
                        for v in srcs.iter().flat_map(|x| &x.vars).filter(|v| **v != u32::MAX) {
                            *out.count.entry(Var::L(*v)).or_default() += 1;
                            *out.header.entry(Var::L(*v)).or_default() += 1;
                        }
                    }
                    SX::ParFor { reductions, .. } => reductions.iter().for_each(|r| *out.count.entry(Var::L(r.0)).or_default() += 1000),
                    SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|v| *out.count.entry(Var::L(v)).or_default() += 1),
                    _ => {}
                },
            }
        });
        out
    }
    /// The only value that the variable ever gets, outside of loop headers
    pub fn single(&self, v: Var) -> Option<&(&'t TE, Around<'t>)> {
        if self.count.get(&v) == Some(&1) { self.value.get(&v) } else { None }
    }
}
