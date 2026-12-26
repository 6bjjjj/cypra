//! Memory that a loop is going to need is fetched ahead of time. Programs with much data spend most of their time waiting for memory, and often the
//! compiler can tell what the next rounds of a loop will touch. In
//!
//!     for u in queue:
//!         total += dist[u]
//!         for v in adj[u]: if dist[v] < 0: ...
//!
//! the elements behind u are known already, and with them their places in `dist` and `adj`, the lists of neighbours, and the places of those in `dist`.
//!
//! `see` walks through the body once, also into the functions it calls, and follows what can be computed from the variables of the loop. Every place in
//! memory that depends on them becomes a `Step`. Its level counts the steps that have to arrive before its address is known: the place of adj[u] has
//! level 0, the list that is found there 1, its elements 2, dist[v] 3. At the start of a round, the code of quiet.rs fetches level 3 for the round GAP
//! ahead, level 2 for the round 2 * GAP ahead, and so on: every step finds in the cache what the step before it has fetched some rounds ago.
//!
//! Where the next elements come from: a list, table or range that a `for` loop walks; counters of `while` loops; queues (`q.popleft()`) and heaps
//! (`heappop(h)`); stacks (`stack.pop()` in `while stack:`), see `next_on_stack`; variables that every round computes from nothing but themselves, such as random numbers, which run some rounds ahead in a copy,
//! also when they are global or a field of an object (`rng.next()`); and the two children of a place in a heap.
//!
//! What is computed here never has an effect. Nothing raises, no method of the program runs, nothing changes, and every index, every None and every
//! object is tested as it is at that moment, because a later round need not find what the tests in the body see to. The same holds for guesses, such as
//! that a search in a table ends at the first place: a wrong one costs time and nothing else. Since it also costs time when all data is in the cache
//! anyway, the size of the lists and tables decides at run time whether this code runs.
use super::exprs::const_val;
use super::stmts::deep;
use super::*;
use crate::ast::{BinOp, CmpOp};

/// The local variable LATER + k stands for `Look::later[k]`, PLACE for the position in a list that an inner loop walks.
pub(super) const LATER: LocalId = 1 << 30;
pub(super) const PLACE: LocalId = LATER - 1;
/// More levels than this are not worth it: every level repeats the loads of those before it.
const LEVELS: u32 = 5;
/// Expressions of a body that are looked at, and nodes of an expression that is kept
const PATIENCE: i32 = 3000;
const LARGEST: usize = 160;

/// What a variable will be some rounds later
#[derive(Clone)]
pub(super) enum Later {
    /// A number that every round changes by the same: its C text now, and the change
    Count(String, TE),
    /// The same for a global variable or a field
    Moved(TE, TE),
    /// data[i], where every round changes i by this much
    Elem(String, String, i64),
    /// Member of entry i of a table
    Entry(String, String, &'static str),
    /// A variable that every round computes from its old value: the name of its copy that runs ahead. Two entries, for the value before a round and
    /// after it
    Run(String),
    /// Position in a heap: each distance has a layer of its tree
    Layer,
    /// Element of a ring buffer: its C text up to the place where the distance is added to the index
    Ring(String),
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub(super) enum What {
    /// The element or field that the expression names
    Place,
    /// The start of an object
    Object,
    /// The place behind the last element of a list
    End,
    /// Lookup of a key in a table: the group of index slots, and the entry
    Slots,
    Entry,
    /// For keys that are texts of more than 15 bytes: the object with the hash and the bytes, and the bytes of the key in the entry
    Text,
    Key,
}

/// The elements that an inner loop walks, a list or a range of numbers
#[derive(Clone)]
pub(super) enum Fan {
    List(TE),
    Range(TE, TE),
}

/// Something to fetch
pub(super) struct Step {
    pub what: What,
    pub e: TE,
    pub key: Option<TE>,
    pub level: u32,
    pub fan: Option<Fan>,
    /// The first of some elements side by side
    pub front: bool,
    /// The size of a table decides whether it is worth it, not that of a list
    pub table: bool,
    /// Every round comes here once: neither a condition nor another loop is around it
    pub sure: bool,
    weight: f32,
    name: String,
}

/// What a nested function has captured
#[derive(Clone)]
enum Captured {
    /// Nothing, or it cannot be told
    Unknown,
    /// The environment
    Env(TE),
    /// The values that go into a new environment
    Values(Vec<Option<TE>>),
}

/// State of the walk through the body of a loop
pub(super) struct Look {
    pub later: Vec<Later>,
    pub steps: Vec<Step>,
    /// Values of local variables of the function at hand; None: cannot be told
    env: HashMap<LocalId, Option<TE>>,
    /// The function that is called; None in the function of the loop
    called: Option<(InstId, Captured)>,
    calls: Vec<InstId>,
    /// What the function returns
    results: Vec<Option<TE>>,
    /// Control has left the block
    gone: bool,
    /// How likely the statement at hand is reached
    weight: f32,
    fan: Option<Fan>,
    /// Inner loops around the statement at hand
    depth: u32,
    /// Inside of an arm of a `match`: with a single one the weight does not tell
    arm: bool,
    /// The loop takes elements from a queue: tells whether that will still have one
    pub queue: Option<TE>,
    /// It takes them from a heap
    pub heap: bool,
    /// It takes them from the end of this list; the other value is the variable that counts the elements above the one of a later round
    pub stack: Option<(TE, LocalId)>,
    /// How likely an inner loop of unknown length makes a round so long that nothing here matters
    pub long: f32,
    /// The lists that the loop walks, and whether the body makes one of them longer
    walked: Vec<String>,
    pub grows: bool,
    /// The loop walks a part of a list, such as adj[u], which is often short.
    pub inner: bool,
    /// Running variables, global ones and fields included, the entries of `later` for them, and the next value
    pub runs: Vec<(TE, u32, TE)>,
    /// Values of numbers in global variables and in fields of objects that are the same in every round, once the body has set them: the state of a
    /// generator of random numbers, for example. None: cannot be told
    held: HashMap<String, Option<TE>>,
    /// Those that every round sets, and those that only some rounds do
    set: Vec<TE>,
    unsure: HashSet<String>,
    /// A value that only one branch of an `if` changes: take the changed one
    changed: bool,
    patience: i32,
}

pub(super) fn node(k: TX, ty: Ty) -> TE {
    TE { k, ty, sp: Span::default() }
}
pub(super) fn int(v: i64) -> TE {
    node(TX::Int(v as i128), INT)
}
fn bx(e: TE) -> Box<TE> {
    Box::new(e)
}

/// A short text that tells expressions apart
pub(super) fn text(e: &TE) -> String {
    let mut parts = vec![];
    stmts::walk_expr(e, &mut |x| parts.push(text(x)), &mut |_| {});
    let head = match &e.k {
        TX::Local(l) => format!("v{l}"),
        TX::Global { id, .. } => format!("g{id}"),
        TX::Int(v) => format!("{v}"),
        TX::Bin(op, ..) => op.symbol().into(),
        TX::Cmp(op, ..) => op.symbol().into(),
        TX::Field(_, i, _) | TX::TupleGet(_, i) => format!(".{i}"),
        TX::EnvGet(_, i, k) => format!("env{i}.{k}"),
        TX::Op(n, _) => n.to_string(),
        TX::Float(_) | TX::Str(_) | TX::Bool(_) => format!("{:?}", e.k),
        TX::Num(_) => format!("num{}", e.ty.0),
        _ => format!("{:?}{}", std::mem::discriminant(&e.k), e.ty.0),
    };
    if parts.is_empty() { head } else { format!("{head}({})", parts.join(",")) }
}
/// Does `f` hold for a part of the expression? For the expressions that `see` makes, which contain no statements
pub(super) fn has(e: &TE, f: &dyn Fn(&TE) -> bool) -> bool {
    let mut r = f(e);
    if !r {
        stmts::walk_expr(e, &mut |x| r = r || has(x, f), &mut |_| {});
    }
    r
}
/// Is the value another one in every round?
pub(super) fn varies(e: &TE) -> bool {
    has(e, &|x| matches!(x.k, TX::Local(l) if l >= PLACE))
}
fn has_place(e: &TE) -> bool {
    has(e, &|x| matches!(x.k, TX::Local(PLACE)))
}
fn size(e: &TE) -> usize {
    let mut n = 1;
    stmts::walk_expr(e, &mut |x| n += size(x), &mut |_| {});
    n
}
/// Is this the position in a list, give or take something that is the same for all of its elements?
fn in_a_row(e: &TE) -> bool {
    match &e.k {
        TX::Local(PLACE) => true,
        TX::Num(x) => in_a_row(x),
        TX::Bin(BinOp::Add | BinOp::WAdd, a, b) => (in_a_row(a) && !has_place(b)) || (in_a_row(b) && !has_place(a)),
        TX::Bin(BinOp::Sub | BinOp::WSub, a, b) => in_a_row(a) && !has_place(b),
        _ => false,
    }
}
/// The expression for the first element
fn first_place(e: &TE) -> TE {
    match &e.k {
        TX::Local(PLACE) => node(TX::Int(0), e.ty),
        TX::Num(x) => node(TX::Num(bx(first_place(x))), e.ty),
        TX::Bin(op, a, b) => node(TX::Bin(*op, bx(first_place(a)), bx(first_place(b))), e.ty),
        _ => e.clone(),
    }
}
/// The index without a constant that is added
fn no_offset(e: &TE) -> &TE {
    match &e.k {
        TX::Bin(BinOp::Add | BinOp::Sub | BinOp::WAdd | BinOp::WSub, a, b) if const_val(b).is_some_and(|v| v.unsigned_abs() <= 8) => no_offset(a),
        TX::Num(x) => no_offset(x),
        _ => e,
    }
}

/// Local variables that these statements assign, and how often
fn assigned(g: &Gen, b: &[TS]) -> HashMap<LocalId, u32> {
    let set = std::cell::RefCell::new(HashMap::new());
    let add = |l: LocalId| *set.borrow_mut().entry(l).or_insert(0u32) += 1;
    fn root(p: &TE) -> Option<LocalId> {
        match &p.k {
            TX::Local(l) => Some(*l),
            TX::Field(b, ..) | TX::Unwrap(b, _) | TX::TupleGet(b, _) => root(b),
            _ => None,
        }
    }
    deep(
        b,
        &mut |e| match &e.k {
            TX::Walrus(l, _) => add(*l),
            // a method of a struct may change it
            TX::Call(_, a) => a.first().filter(|x| g.is_struct(x.ty)).and_then(root).into_iter().for_each(add),
            _ => {}
        },
        &mut |s| match &s.k {
            SX::Set(p, _) | SX::Aug(p, ..) => root(p).into_iter().for_each(add),
            SX::For(v, ..) => v.iter().flat_map(|s| &s.vars).for_each(|l| add(*l)),
            SX::ParFor { var, reductions, .. } => std::iter::once(var).chain(reductions.iter().map(|r| &r.0)).for_each(|l| add(*l)),
            SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(add),
            _ => {}
        },
    );
    set.into_inner()
}
/// Does the loop add a constant to a variable that its condition looks at?
fn counts(cond: &TE, b: &[TS]) -> bool {
    let mut r = false;
    deep(b, &mut |_| {}, &mut |s| {
        let (p, a, op, c) = match &s.k {
            SX::Aug(p, op, c) => (p, p, op, c),
            SX::Set(p, TE { k: TX::Bin(op, a, c), .. }) => (p, &**a, op, &**c),
            _ => return,
        };
        if let (TX::Local(l), TX::Local(m), BinOp::Add | BinOp::Sub, Some(_)) = (&p.k, &a.k, op, const_val(c)) {
            r |= l == m && has(cond, &|x| matches!(x.k, TX::Local(k) if k == *l));
        }
    });
    r
}
/// The numbers a and b for which an index is a * x + b. What a test adds, 0 or 1, does not count.
fn linear(e: &TE, x: LocalId) -> Option<(i64, i64)> {
    use BinOp::*;
    if let Some(v) = const_val(e) {
        return (v.abs() < 1 << 20).then_some((0, v as i64));
    }
    Some(match &e.k {
        TX::Local(l) if *l == x => (1, 0),
        TX::Num(n) if n.ty == BOOL => (0, 0),
        TX::Num(n) => linear(n, x)?,
        TX::Cond(_, p, q) => {
            let (p, q) = (linear(p, x)?, linear(q, x)?);
            (p.0.max(q.0), p.1.min(q.1))
        }
        TX::Bin(op, p, q) => {
            let (p, q) = (linear(p, x)?, linear(q, x)?);
            match op {
                Add | WAdd => (p.0 + q.0, p.1 + q.1),
                Sub | WSub => (p.0 - q.0, p.1 - q.1),
                Mul | WMul if q.0 == 0 => (p.0 * q.1, p.1 * q.1),
                Mul | WMul if p.0 == 0 => (p.1 * q.0, p.1 * q.1),
                Shl if q.0 == 0 && (0..8).contains(&q.1) => (p.0 << q.1, p.1 << q.1),
                Or if q == (0, 1) && p.0 % 2 == 0 && p.1 % 2 == 0 => (p.0, p.1 + 1),
                _ => return None,
            }
        }
        _ => return None,
    })
    .filter(|(a, b): &(i64, i64)| a.abs() < 1 << 20 && b.abs() < 1 << 20)
}
/// What a round adds to x when the next value is `e`: x + c, also (x + c) & mask or (x + c) % n, the next place in a table that starts over at its end
fn steady_change(e: &TE, x: LocalId) -> Option<TE> {
    let me = |e: &TE| matches!(e.k, TX::Local(l) if l == x);
    let sum = match &e.k {
        TX::Bin(BinOp::And | BinOp::Mod, a, m) if !varies(m) => &**a,
        _ => e,
    };
    match &sum.k {
        TX::Bin(BinOp::Add | BinOp::WAdd, a, c) | TX::Bin(BinOp::Add | BinOp::WAdd, c, a) if me(a) && !varies(c) => Some((**c).clone()),
        TX::Bin(BinOp::Sub | BinOp::WSub, a, c) if me(a) && !varies(c) => Some(node(TX::Neg(c.clone()), c.ty)),
        _ => None,
    }
}
/// Is x the only thing in the expression that later rounds change?
fn only(e: &TE, x: LocalId) -> bool {
    has(e, &|e| matches!(e.k, TX::Local(l) if l == x)) && !has(e, &|e| matches!(e.k, TX::Local(l) if l >= PLACE && l != x))
}
/// Does a statement skip the rest of the round?
fn continues(s: &TS) -> bool {
    let mut r = matches!(s.k, SX::Continue);
    if !matches!(s.k, SX::For(..) | SX::While(..) | SX::ParFor { .. }) {
        stmts::walk(s, &mut |_| {}, &mut |b| r = r || b.iter().any(continues));
    }
    r
}
fn blocks<'a>(b: &'a [TS], out: &mut Vec<&'a TS>) {
    for s in b {
        if let SX::Block(b) = &s.k { blocks(b, out) } else { out.push(s) }
    }
}

impl Look {
    fn new(later: Vec<Later>) -> Look {
        Look {
            later,
            steps: vec![],
            env: HashMap::new(),
            called: None,
            calls: vec![],
            results: vec![],
            gone: false,
            weight: 1.0,
            fan: None,
            depth: 0,
            arm: false,
            queue: None,
            heap: false,
            stack: None,
            long: 0.0,
            walked: vec![],
            grows: false,
            inner: false,
            runs: vec![],
            held: HashMap::new(),
            set: vec![],
            unsure: HashSet::new(),
            changed: false,
            patience: PATIENCE,
        }
    }
    /// A number that grows steadily from round to round: places found with it lie side by side, and the processor sees that by itself.
    fn regular(&self, e: &TE) -> bool {
        if !varies(e) {
            return true;
        }
        match &e.k {
            TX::Local(l) => *l == PLACE || matches!(self.later.get(l.wrapping_sub(LATER) as usize), Some(Later::Count(..) | Later::Moved(..) | Later::Layer)),
            TX::Num(x) | TX::Neg(x) => self.regular(x),
            TX::Bin(BinOp::Add | BinOp::Sub | BinOp::WAdd | BinOp::WSub, a, b) => self.regular(a) && self.regular(b),
            TX::Bin(BinOp::Mul | BinOp::WMul, a, b) => self.regular(a) && self.regular(b) && !(varies(a) && varies(b)),
            // the last two: places in a ring buffer
            TX::Bin(BinOp::FloorDiv | BinOp::Shr | BinOp::And | BinOp::Mod, a, b) => self.regular(a) && !varies(b),
            TX::Cond(c, a, b) => !varies(c) && self.regular(a) && self.regular(b),
            TX::Op("min2" | "max2", v) => v.iter().all(|x| self.regular(x)),
            _ => false,
        }
    }
    /// Expressions in the body, those of functions that it calls included: a measure of its length
    pub fn work(&self) -> i32 {
        PATIENCE - self.patience
    }
    /// Can the value be told for every later round without looking at memory?
    pub fn steady(&self, g: &Gen, e: &TE) -> bool {
        self.level(g, e) == 0 && !has(e, &|x| matches!(x.k, TX::Local(l) if l >= LATER && !matches!(self.later[(l - LATER) as usize], Later::Count(..) | Later::Moved(..))))
    }
    /// Does a step start at an element of the stack that the loop empties?
    pub fn on_stack(&self, s: &Step) -> bool {
        let Some((_, k)) = &self.stack else { return false };
        let from = |e: &TE| has(e, &|x| matches!(x.k, TX::Local(l) if l == *k));
        from(&s.e) || s.key.as_ref().is_some_and(from) || match &s.fan {
            Some(Fan::List(l)) => from(l),
            Some(Fan::Range(a, b)) => from(a) || from(b),
            None => false,
        }
    }
    /// The steps that have to arrive before this value is at hand
    fn level(&self, g: &Gen, e: &TE) -> u32 {
        if !varies(e) {
            return 0;
        }
        match &e.k {
            // the header of a list inside of an object is a place in that
            TX::Field(b, k, _) if !g.is_struct(b.ty) => self.level(g, b) + !g.list_in(b.ty, *k) as u32,
            TX::EnvGet(b, ..) => self.level(g, b) + 1,
            TX::Index(b, i) => match g.c.t.k(b.ty) {
                TyK::Dict(..) => self.key_level(g, b, i) + 2,
                _ if !varies(b) && self.regular(i) => 0,
                _ => self.list_level(g, b).max(self.level(g, i)) + 1,
            },
            TX::Slice(b, p) => {
                let parts = p.iter().flatten().map(|x| self.level(g, x)).max().unwrap_or(0);
                if !varies(b) && p.iter().flatten().all(|x| self.regular(x)) { 0 } else { self.level(g, b).max(parts) + 1 }
            }
            TX::Op("dict.entry", v) => self.key_level(g, &v[0], &v[1]) + 2,
            TX::Op("len", v) => self.list_level(g, &v[0]),
            _ => {
                let mut n = 0;
                stmts::walk_expr(e, &mut |x| n = n.max(self.level(g, x)), &mut |_| {});
                n
            }
        }
    }
    /// The same for the header of a list or table
    fn list_level(&self, g: &Gen, b: &TE) -> u32 {
        if varies(b) { self.level(g, b) + 1 } else { 0 }
    }
    fn key_level(&self, g: &Gen, d: &TE, k: &TE) -> u32 {
        self.list_level(g, d).max(self.level(g, k) + g.may_be_long(k) as u32)
    }
}

impl Gen<'_> {
    fn is_number(&self, t: Ty) -> bool {
        matches!(self.c.t.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool)
    }
    /// The size of a value in memory
    pub(super) fn bytes(&mut self, t: Ty) -> usize {
        self.c_size(t).0.max(1) as usize
    }
    /// Is this field a list whose header is inside of the object?
    pub(super) fn list_in(&self, class: Ty, k: u32) -> bool {
        self.field_inside(class, k).is_some() || self.field_header(class, k)
    }
    /// Is this the text of a later round, which may have more than 15 bytes? The slices that `see` makes are shorter.
    fn may_be_long(&self, k: &TE) -> bool {
        self.c.t.sh(k.ty) == STR && varies(k) && !matches!(k.k, TX::Slice(..))
    }
    /// May a value of this type be read before it was assigned? Then it is all zeros, which `solid` and the hash of a text understand.
    pub(super) fn zero_is_fine(&self, t: Ty) -> bool {
        self.is_number(t) || self.is_ptr(t) || self.is_text(t)
    }

    // ---------------------------------------------------------------- the walk

    /// Notes something that later rounds will need.
    fn step(&mut self, w: &mut Look, what: What, e: &TE, key: Option<&TE>) {
        if w.weight < 0.2 || !(varies(e) || key.is_some_and(varies)) || matches!(self.k(e.ty), TyK::Unit | TyK::Never | TyK::Var(_)) {
            return;
        }
        let (mut e, mut front) = (e.clone(), false);
        if let (What::Place, TX::Index(b, i)) = (what, &e.k) {
            if !has_place(b) && in_a_row(i) {
                (e, front) = (node(TX::Index(b.clone(), bx(first_place(i))), e.ty), true);
            }
        }
        let level = match (what, key) {
            (What::Place, _) => match w.level(self, &e) {
                0 => return, // the first of some elements side by side, and the next ones follow
                n => n - 1,
            },
            (What::Object | What::Text, _) => w.level(self, &e),
            (What::End, _) => w.level(self, &e) + 1,
            (_, k) => w.key_level(self, &e, k.unwrap()) + match what { What::Slots => 0, What::Entry => 1, _ => 2 },
        };
        let name = match (what, &e.k) {
            (What::Place, TX::Index(b, i)) => format!("place {} {}", text(b), text(no_offset(i))),
            // objects start anywhere in a line of the cache, so fields that are not close together may lie in two of them
            (What::Place, TX::Field(b, k, _)) => format!("object {} {}", text(b), self.offset(b.ty, *k) / 32),
            (What::Object, _) => format!("object {} 0", text(&e)),
            _ => format!("{what:?} {} {}", text(&e), key.map_or(String::new(), text)),
        };
        let sure = w.weight == 1.0 && w.depth == 0 && !w.arm;
        if let Some(s) = w.steps.iter_mut().find(|s| s.name == name) {
            s.weight = (s.weight + w.weight).min(1.0); // often in two branches of which one runs
            s.sure |= sure;
            return;
        }
        let fan = if has_place(&e) || key.is_some_and(has_place) { w.fan.clone() } else { None };
        w.steps.push(Step { what, e, key: key.cloned(), level, fan, front, table: false, sure, weight: w.weight, name });
    }
    /// Roughly the place of a field in its object
    fn offset(&mut self, class: Ty, k: u32) -> usize {
        let Some(ci) = self.c.class_map.get(&self.c.t.sh(class)).copied() else { return 0 };
        let mut at = if self.bare_class(class) { 0 } else { 8 };
        for i in self.field_order(class) {
            if i == k as usize {
                break;
            }
            let t = self.c.class_insts[ci].fields[i].ty;
            at += match (self.field_inside(class, i as u32), self.k(t)) {
                (Some(n), TyK::List(x)) => 32 + n as usize * self.bytes(x),
                _ if self.field_header(class, i as u32) => 32,
                _ => self.bytes(t),
            };
        }
        at
    }
    fn key_steps(&mut self, w: &mut Look, d: &TE, k: &TE) {
        let (TyK::Dict(kt, _) | TyK::Set(kt)) = self.k(d.ty) else { return };
        if self.user_code(kt) {
            return;
        }
        let text = self.c.t.sh(kt) == STR && self.may_be_long(k);
        self.step(w, What::Object, d, None);
        if text {
            self.step(w, What::Text, k, None);
        }
        self.step(w, What::Slots, d, Some(k));
        self.step(w, What::Entry, d, Some(k));
        if text {
            self.step(w, What::Key, d, Some(k));
        }
    }

    /// The value of `e` some rounds from now, made of what `later` holds, what the loop leaves alone, and loads from memory; None when that cannot be
    /// told without effects. Notes the places that the evaluation touches.
    fn see(&mut self, w: &mut Look, e: &TE) -> Option<TE> {
        w.patience -= 1;
        if w.patience < 0 || matches!(self.c.t.k(e.ty), TyK::Var(_)) {
            return None;
        }
        self.see_value(w, e).filter(|v| size(v) <= LARGEST && !matches!(self.c.t.k(v.ty), TyK::Unit | TyK::Never | TyK::Var(_)))
    }
    fn see_all<'a>(&mut self, w: &mut Look, v: impl IntoIterator<Item = &'a TE>) -> Vec<Option<TE>> {
        v.into_iter().map(|x| self.see(w, x)).collect()
    }
    /// The same for something that is evaluated only sometimes
    fn see_half(&mut self, w: &mut Look, e: &TE) -> Option<TE> {
        w.weight /= 2.0;
        let r = self.see(w, e);
        w.weight *= 2.0;
        r
    }
    fn see_value(&mut self, w: &mut Look, e: &TE) -> Option<TE> {
        let ty = e.ty;
        let to = |k: TX| Some(node(k, ty));
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::Str(_) => to(e.k.clone()),
            TX::Local(l) => self.see_local(w, *l, ty),
            TX::Global { id, checked } => {
                let r = node(TX::Global { id: *id, checked: false }, ty);
                w.held.get(&text(&r)).cloned().unwrap_or_else(|| (!checked || self.zero_is_fine(ty)).then_some(r))
            }
            TX::Num(x) | TX::Neg(x) | TX::Inv(x) => {
                let v = bx(self.see(w, x)?);
                if !self.is_number(x.ty) || !self.is_number(ty) {
                    return None;
                }
                to(match &e.k {
                    TX::Num(_) => TX::Num(v),
                    TX::Neg(_) => TX::Neg(v),
                    _ => TX::Inv(v),
                })
            }
            TX::Some(x) => to(TX::Some(bx(self.see(w, x)?))),
            TX::Unwrap(x, _) => match self.see(w, x)? {
                TE { k: TX::Some(v), .. } => Some(*v),
                v => to(TX::Unwrap(bx(v), true)),
            },
            TX::IsNone(x) => match self.see(w, x)? {
                TE { k: TX::Some(_), .. } => to(TX::Bool(false)),
                v => to(TX::IsNone(bx(v))),
            },
            TX::Not(x) => to(TX::Not(bx(self.see(w, x)?))),
            TX::Truthy(x) => {
                let v = self.see(w, x)?;
                match self.k(x.ty) {
                    _ if self.is_number(x.ty) => to(TX::Truthy(bx(v))),
                    TyK::Opt(t) if matches!(self.k(t), TyK::Adt(..)) => to(TX::Not(bx(node(TX::IsNone(bx(v)), BOOL)))),
                    TyK::List(_) | TyK::Dict(..) | TyK::Set(_) => {
                        self.step(w, What::Object, &v, None);
                        None
                    }
                    _ => None,
                }
            }
            // to a class that every such object belongs to; a test in the body says nothing about later rounds
            TX::Cast(x, _) => {
                let v = self.see(w, x)?;
                let (from, into) = (self.unwrapped(x.ty), self.unwrapped(ty));
                if !self.is_ptr(ty) || !self.is_ptr(x.ty) {
                    return (self.c.t.sh(x.ty) == self.c.t.sh(ty)).then_some(v);
                }
                (from == into || self.c.is_sub(from, into).unwrap_or(false)).then(|| node(TX::Cast(bx(v), false), ty))
            }
            TX::Bin(op, a, b) => {
                use BinOp::*;
                let (x, y) = (self.see(w, a), self.see(w, b));
                let (x, y) = (bx(x?), bx(y?));
                if !self.is_number(a.ty) || !self.is_number(b.ty) {
                    return None;
                }
                match (self.c.t.k(ty), op) {
                    (TyK::Int(_) | TyK::F64 | TyK::F32, Pow) if const_val(b) == Some(2) => to(TX::Bin(Mul, x.clone(), x)),
                    (TyK::Int(_), Add | Sub | Mul | WAdd | WSub | WMul | FloorDiv | Mod | And | Or | Xor | Shl | Shr) => to(TX::Bin(*op, x, y)),
                    (TyK::F64 | TyK::F32, Add | Sub | Mul | Div) => to(TX::Bin(*op, x, y)),
                    (TyK::Bool, And | Or | Xor) => to(TX::Bin(*op, x, y)),
                    _ => None,
                }
            }
            TX::Cmp(op, a, b) => {
                let (x, y) = (self.see(w, a), self.see(w, b));
                let ok = self.is_number(a.ty) && self.is_number(b.ty) && matches!(op, CmpOp::Eq | CmpOp::Ne | CmpOp::Lt | CmpOp::Le | CmpOp::Gt | CmpOp::Ge);
                if !ok {
                    return None;
                }
                to(TX::Cmp(*op, bx(x?), bx(y?)))
            }
            TX::And(a, b) | TX::Or(a, b) => {
                let (x, y) = (self.see(w, a), self.see_half(w, b));
                let (x, y) = (bx(x?), bx(y?));
                to(if matches!(e.k, TX::And(..)) { TX::And(x, y) } else { TX::Or(x, y) })
            }
            TX::Cond(c, a, b) => {
                let (c, x, y) = (self.see(w, c), self.see_half(w, a), self.see_half(w, b));
                to(TX::Cond(bx(c?), bx(x?), bx(y?)))
            }
            TX::Coalesce(a, b) => {
                self.see(w, a);
                self.see_half(w, b);
                None
            }
            TX::Tuple(v) if !v.is_empty() => to(TX::Tuple(self.see_all(w, v).into_iter().collect::<Option<_>>()?)),
            TX::TupleGet(x, i) => {
                let v = self.see(w, x)?;
                if let TX::Tuple(mut v) = v.k { Some(v.swap_remove(*i as usize)) } else { to(TX::TupleGet(bx(v), *i)) }
            }
            TX::Field(b, i, f) => {
                let v = self.see(w, b)?;
                if self.is_struct(b.ty) {
                    return if let TX::New(None, mut v, _) = v.k { (v.len() > *i as usize).then(|| v.swap_remove(*i as usize)) } else { to(TX::Field(bx(v), *i, *f)) };
                }
                let r = self.field_at(w, v, b.ty, *i, *f, ty)?;
                w.held.get(&text(&r)).cloned().unwrap_or(Some(r))
            }
            TX::VariantIs(x, _) | TX::VariantField(x, ..) | TX::IsInst(x, _) => {
                let v = self.see(w, x)?;
                if self.is_ptr(x.ty) {
                    self.step(w, What::Object, &v, None);
                }
                None
            }
            TX::Spawn(_) => None, // that runs elsewhere
            TX::EnvGet(x, item, k) => to(TX::EnvGet(bx(self.see(w, x)?), *item, *k)),
            TX::Index(b, i) => {
                let (x, y) = (self.see(w, b), self.see(w, i));
                let x = x?;
                match self.k(b.ty) {
                    TyK::List(_) => {
                        self.step(w, What::Object, &x, None);
                        let y = y?;
                        let regular = !varies(&x) && w.regular(&y);
                        let r = node(TX::Index(bx(x), bx(y)), ty);
                        if !regular {
                            self.step(w, What::Place, &r, None);
                        }
                        Some(r)
                    }
                    TyK::Dict(..) => {
                        let y = y?;
                        self.key_steps(w, &x, &y);
                        to(TX::Index(bx(x), bx(y)))
                    }
                    _ => None,
                }
            }
            // a few characters out of a text, such as dna[i:i + k]
            TX::Slice(b, [Some(lo), Some(hi), None]) if self.c.t.sh(ty) == STR => {
                let (x, lo, hi) = (self.see(w, b), self.see(w, lo), self.see(w, hi));
                to(TX::Slice(bx(x?), [Some(bx(lo?)), Some(bx(hi?)), None]))
            }
            TX::Op(n, v) => self.see_op(w, n, v, ty),
            TX::Call(i, v) => {
                let v = self.see_all(w, v);
                self.see_call(w, *i, Captured::Unknown, v)
            }
            TX::CallItem(i, env, v) => {
                let env = match &env.k {
                    TX::MakeItem(_, v) => Captured::Values(self.see_all(w, v)),
                    _ => self.see(w, env).map_or(Captured::Unknown, Captured::Env),
                };
                let v = self.see_all(w, v);
                self.see_call(w, *i, env, v)
            }
            TX::CallVirt(_, v) => {
                let v = self.see_all(w, v);
                self.step(w, What::Object, v[0].as_ref()?, None);
                None
            }
            TX::New(init, v, _) => {
                let v = self.see_all(w, v);
                if init.is_some() || v.is_empty() || !self.is_struct(ty) {
                    return None;
                }
                to(TX::New(None, v.into_iter().collect::<Option<_>>()?, vec![]))
            }
            TX::Walrus(l, x) => {
                let v = self.see(w, x);
                w.env.insert(*l, v.clone());
                v
            }
            TX::Block(s, r) => {
                self.see_block(w, s);
                self.see(w, r)
            }
            _ => {
                let mut kids: Vec<*const TE> = vec![];
                stmts::walk_expr(e, &mut |x| kids.push(x), &mut |_| {});
                // SAFETY: the pointers refer into `e`
                kids.into_iter().for_each(|x| drop(self.see(w, unsafe { &*x })));
                None
            }
        }
    }
    /// The field of an object that has been seen, as a place. None: some objects do not have it, and nothing in the memory tells.
    fn field_at(&mut self, w: &mut Look, v: TE, class: Ty, i: u32, f: bool, ty: Ty) -> Option<TE> {
        // a field that only a method assigns, as in `def prepare(self): self.graph = ...`: while it is missing it is a null pointer, which `solid` finds
        let has = self.has_field(class, i);
        if has != late::Has::Always && !(has == late::Has::NonNull && self.is_ptr(ty) && !self.list_in(class, i)) {
            self.step(w, What::Object, &v, None);
            return None;
        }
        let r = node(TX::Field(bx(v), i, f), ty);
        self.step(w, What::Place, &r, None);
        Some(r)
    }
    /// The type without the question mark
    fn unwrapped(&self, t: Ty) -> Ty {
        self.c.t.sh(if let TyK::Opt(x) = self.c.t.k(t) { *x } else { t })
    }

    fn see_local(&mut self, w: &mut Look, l: LocalId, ty: Ty) -> Option<TE> {
        if let Some(v) = w.env.get(&l) {
            return v.clone();
        }
        if matches!(self.k(ty), TyK::Unit | TyK::Never) {
            return None;
        }
        match &w.called {
            None if self.is_joined(l) => None, // there is no such list, only a text
            None => Some(node(TX::Local(l), ty)),
            // a variable that the function has captured
            Some((i, held)) => match (self.c.insts[*i as usize].body.locals.get(l as usize)?.store, held) {
                (Store::Env(k), Captured::Env(env)) => match self.c.t.k(env.ty) {
                    TyK::Item(item) => Some(node(TX::EnvGet(bx(env.clone()), *item, k), ty)),
                    _ => None,
                },
                (Store::Env(k), Captured::Values(v)) => v.get(k as usize)?.clone(),
                _ => None,
            },
        }
    }

    fn see_op(&mut self, w: &mut Look, n: &'static str, v: &[TE], ty: Ty) -> Option<TE> {
        let a = self.see_all(w, v);
        let get = |k: usize| a.get(k).cloned().flatten();
        match n {
            "len" if matches!(self.k(v[0].ty), TyK::List(_) | TyK::Dict(..) | TyK::Set(_)) => {
                let x = get(0)?;
                self.step(w, What::Object, &x, None);
                Some(node(TX::Op(n, vec![x]), ty))
            }
            "min2" | "max2" if self.is_number(ty) => Some(node(TX::Op(n, vec![get(0)?, get(1)?]), ty)),
            "local.checked" if self.zero_is_fine(ty) => get(0),
            "in.dict" | "in.set" => {
                self.key_steps(w, &get(1)?, &get(0)?);
                None
            }
            "dict.get" | "dict.get_or" | "dict.setdefault" | "dict.pop" | "dict.pop_or" | "dict.pop_opt" | "dict.del" | "dict.move" | "dict.entry" | "set.add" | "set.discard" | "set.remove" => {
                let (d, k) = (get(0)?, get(1)?);
                self.key_steps(w, &d, &k);
                if n == "dict.entry" {
                    return Some(node(TX::Op(n, vec![d, k]), ty));
                }
                // the value, taken for granted that the key is there
                let (TyK::Dict(_, val), false) = (self.k(d.ty), matches!(n, "dict.del" | "dict.move")) else { return None };
                let x = node(TX::Index(bx(d), bx(k)), val);
                match self.k(ty) {
                    _ if self.c.t.sh(val) == self.c.t.sh(ty) => Some(x),
                    TyK::Opt(t) if self.c.t.sh(val) == self.c.t.sh(t) => Some(node(TX::Some(bx(x)), ty)),
                    _ => None,
                }
            }
            // the entry of a key that `dict.entry` has found
            "dict.value" => match get(1)?.k {
                TX::Op("dict.entry", mut v) => {
                    let k = v.pop()?;
                    Some(node(TX::Index(bx(v.pop()?), bx(k)), ty))
                }
                _ => None,
            },
            "list.pop_at" if const_val(&v[1]) == Some(-1) => {
                let x = get(0)?;
                self.next_on_stack(w, &x)
            }
            "list.append" | "list.extend" | "list.insert" | "list.pop" => {
                let x = get(0)?;
                if let (true, Some(next)) = (n == "list.pop", self.next_on_stack(w, &x)) {
                    return Some(next);
                }
                w.grows |= n != "list.pop" && w.walked.contains(&text(&x));
                self.step(w, What::Object, &x, None);
                self.step(w, What::End, &x, None);
                None
            }
            _ => None,
        }
    }

    /// Walks through a function with these arguments.
    fn see_call(&mut self, w: &mut Look, i: InstId, env: Captured, args: Vec<Option<TE>>) -> Option<TE> {
        if let (Some(Some(q)), true) = (args.first(), w.depth == 0 && w.weight == 1.0 && w.queue.is_none() && !w.heap && w.stack.is_none()) {
            if let Some(next) = self.next_in_queue(w, i, q) {
                return Some(next);
            }
        }
        let i = self.canon(i);
        // a walk through a tree: every round goes down to its leaves
        if w.weight == 1.0 && (i == self.f.inst || w.calls.contains(&i)) {
            w.long = 1.0;
        }
        let x = &mut self.c.insts[i as usize];
        // the body is not at hand while its own code is made
        if w.calls.len() >= 5 || w.calls.contains(&i) || x.is_gen || x.raises || x.body.params.len() != args.len() || x.body.stmts.is_empty() {
            if let Some(Some(me)) = args.first() {
                if matches!(self.class_kind(me.ty), Some(ClassKind::Class)) {
                    self.step(w, What::Object, &me.clone(), None);
                }
            }
            return None;
        }
        let body = std::mem::take(&mut x.body.stmts);
        let vars = x.body.params.iter().copied().zip(args).collect();
        let old = (std::mem::replace(&mut w.env, vars), w.called.replace((i, env)), std::mem::take(&mut w.results), w.weight);
        w.calls.push(i);
        self.see_block(w, &body);
        w.calls.pop();
        w.gone = false;
        let mut r = std::mem::replace(&mut w.results, old.2);
        (w.env, w.called, w.weight) = (old.0, old.1, old.3);
        self.c.insts[i as usize].body.stmts = body;
        if r.len() == 1 {
            return r.pop()?;
        }
        // of several values the first that comes from memory: the others are often for what is missing
        r.into_iter().flatten().find(|v| w.level(self, v) > 0)
    }

    /// `q.popleft()` of a deque, once in every round: the elements that later rounds get are known. For `heappop(q)` they can be guessed: the next
    /// one is q[0], and unless the round adds a smaller one, that after it is q[1] or q[2].
    fn next_in_queue(&mut self, w: &mut Look, i: InstId, q: &TE) -> Option<TE> {
        let x = &self.c.insts[i as usize];
        if varies(q) || !self.c.modules[x.module as usize].is_std {
            return None;
        }
        if let (TyK::List(t), "heappop") = (self.c.t.k(q.ty), x.def.name.as_str()) {
            let k = node(TX::Local(LATER + w.later.len() as u32), INT);
            w.later.push(Later::Layer);
            w.heap = true;
            return Some(node(TX::Index(bx(q.clone()), bx(k)), *t));
        }
        if x.def.name != "popleft" || self.c.class_def(self.c.adt(q.ty)?.0).name != "deque" {
            return None;
        }
        let fields = &self.c.class_insts[*self.c.class_map.get(&self.c.t.sh(q.ty))?].fields;
        let field = |n: &str| fields.iter().position(|f| f.name == n).map(|k| node(TX::Field(bx(q.clone()), k as u32, false), fields[k].ty));
        let (buf, mask, head, len) = (field("_buf")?, field("_mask")?, field("_head")?, field("_len")?);
        let TyK::List(t) = *self.c.t.k(buf.ty) else { return None };
        let k = node(TX::Local(LATER + w.later.len() as u32), INT);
        w.later.push(Later::Count("0LL".into(), int(1)));
        w.queue = Some(node(TX::Cmp(CmpOp::Lt, bx(k.clone()), bx(len)), BOOL));
        let place = node(TX::Bin(BinOp::And, bx(node(TX::Bin(BinOp::Add, bx(head), bx(k)), INT)), bx(mask)), INT);
        Some(node(TX::Index(bx(buf), bx(place)), t))
    }

    /// `stack.pop()` in a loop that runs while the stack has elements, once in every round: the element below is the next one, unless the round adds
    /// others. Then it has its turn after those, and most often it is still near.
    fn next_on_stack(&mut self, w: &mut Look, s: &TE) -> Option<TE> {
        let TyK::List(t) = *self.c.t.k(s.ty) else { return None };
        if varies(s) || w.depth > 0 || w.weight < 1.0 || w.queue.is_some() || w.heap || w.stack.is_some() || !w.walked.contains(&text(s)) {
            return None;
        }
        let l = LATER + w.later.len() as u32;
        let k = node(TX::Local(l), INT);
        w.later.push(Later::Count("1LL".into(), int(1)));
        w.stack = Some((s.clone(), l));
        let place = node(TX::Bin(BinOp::Sub, bx(node(TX::Op("len", vec![s.clone()]), INT)), bx(k)), INT);
        Some(node(TX::Index(bx(s.clone()), bx(place)), t))
    }

    fn see_block(&mut self, w: &mut Look, b: &[TS]) {
        for s in b {
            if w.gone {
                break;
            }
            self.see_stmt(w, s);
        }
    }
    fn see_stmt(&mut self, w: &mut Look, s: &TS) {
        match &s.k {
            SX::Expr(e) | SX::Yield(e) => drop(self.see(w, e)),
            SX::Set(p, v) => {
                let v = self.see(w, v);
                self.see_store(w, p, v);
            }
            SX::Aug(p, op, v) => {
                let sum = TE { k: TX::Bin(*op, bx(p.clone()), bx(v.clone())), ty: p.ty, sp: s.sp };
                let r = match &p.k {
                    TX::Local(_) | TX::Global { .. } => self.see(w, &sum),
                    TX::Field(b, ..) if !self.is_struct(b.ty) && self.is_number(p.ty) => {
                        // `see_store` notes the places on the way to the field, so this must not
                        let mut aside = Look { env: w.env.clone(), held: w.held.clone(), runs: w.runs.clone(), called: w.called.clone(), calls: w.calls.clone(), ..Look::new(w.later.clone()) };
                        let r = self.see(&mut aside, &sum);
                        self.see(w, v);
                        r
                    }
                    _ => self.see(w, v),
                };
                self.see_store(w, p, r);
            }
            SX::If(c, a, b) => {
                self.see(w, c);
                let raises = |b: &[TS]| matches!(b.last(), Some(TS { k: SX::Raise(_), .. }));
                let part = if raises(a) { 0.0 } else if raises(b) { 1.0 } else { 0.5 };
                let (env, weight) = (w.env.clone(), w.weight);
                w.weight = weight * part;
                self.see_block(w, a);
                let first = (std::mem::replace(&mut w.env, env), std::mem::replace(&mut w.gone, false));
                w.weight = weight * (1.0 - part);
                self.see_block(w, b);
                match (first.1, w.gone) {
                    (true, _) => {}
                    (false, true) => (w.env, w.gone, w.weight) = (first.0, false, weight * part),
                    (false, false) => {
                        w.weight = weight;
                        // a value that only one of the two changes most likely stays
                        let (x, y) = (assigned(self, a), assigned(self, b));
                        for l in x.keys().chain(y.keys().filter(|l| !x.contains_key(l))) {
                            let (p, q) = (first.0.get(l).cloned(), w.env.get(l).cloned());
                            let v = match (x.contains_key(l), y.contains_key(l)) {
                                (true, true) => Some(None),
                                (in_a, _) => if in_a == w.changed { p } else { q },
                            };
                            match v {
                                Some(v) => w.env.insert(*l, v),
                                None => w.env.remove(l),
                            };
                        }
                    }
                }
            }
            SX::Arms(v) => {
                let (env, weight, arm) = (w.env.clone(), w.weight, std::mem::replace(&mut w.arm, true));
                for a in v {
                    self.see(w, &a.cond);
                    w.weight = weight / v.len() as f32;
                    self.see_block(w, &a.binds);
                    if let Some(g) = &a.guard {
                        self.see(w, g);
                    }
                    self.see_block(w, &a.body);
                    (w.env, w.gone) = (env.clone(), false);
                    // the later tests look at the same object
                    w.weight = weight / v.len() as f32;
                }
                (w.weight, w.arm) = (weight, arm);
                v.iter().flat_map(|a| assigned(self, &a.binds).into_keys().chain(assigned(self, &a.body).into_keys())).for_each(|l| drop(w.env.insert(l, None)));
            }
            SX::While(cond, b, e) => {
                let c = self.see(w, cond);
                let (env, weight) = (w.env.clone(), w.weight);
                w.weight /= 2.0;
                w.depth += 1;
                self.see_block(w, b); // the first round
                w.depth -= 1;
                (w.env, w.gone, w.weight) = (env, false, weight);
                // A search such as `while slots[i].key != key: i = (i + 1) & mask` mostly ends at once. A loop that counts to a limit is long.
                let search = c.is_none_or(|c| matches!(c.k, TX::Bool(true)) || w.level(self, &c) > 0);
                w.long += if search || !counts(cond, b) { 0.0 } else { w.weight };
                if !search {
                    assigned(self, b).into_keys().for_each(|l| drop(w.env.insert(l, None)));
                }
                self.see_block(w, e);
            }
            SX::For(srcs, b, e) => self.see_loop(w, srcs, b, e),
            SX::Return(v) => {
                let v = v.as_ref().and_then(|v| self.see(w, v));
                w.results.push(v);
                w.gone = true;
            }
            SX::Raise(v) => {
                v.iter().for_each(|v| drop(self.see(w, v)));
                w.gone = true;
            }
            SX::Break | SX::Continue => w.gone = true,
            SX::Try { body, handlers, orelse, finally } => {
                self.see_block(w, body);
                handlers.iter().flat_map(|h| assigned(self, &h.body).into_keys().chain(h.var)).for_each(|l| drop(w.env.insert(l, None)));
                self.see_block(w, orelse);
                self.see_block(w, finally);
            }
            SX::Block(b) => self.see_block(w, b),
            SX::ParFor { .. } => {
                w.long = 1.0;
                assigned(self, std::slice::from_ref(s)).into_keys().for_each(|l| drop(w.env.insert(l, None)));
            }
        }
    }
    fn see_store(&mut self, w: &mut Look, p: &TE, v: Option<TE>) {
        match &p.k {
            TX::Local(l) => {
                let run = w.runs.iter().find(|r| matches!(r.0.k, TX::Local(x) if x == *l) && w.called.is_none());
                let v = run.map_or(v, |r| Some(node(TX::Local(LATER + r.1 + 1), p.ty)));
                w.env.insert(*l, v);
            }
            TX::Field(b, ..) if self.is_struct(b.ty) => self.see_store(w, b, None),
            TX::Unwrap(b, _) => self.see_store(w, b, None),
            TX::Global { id, .. } => self.hold(w, node(TX::Global { id: *id, checked: false }, p.ty), v),
            TX::Field(b, i, f) => {
                let place = self.see(w, b).and_then(|x| self.field_at(w, x, b.ty, *i, *f, p.ty));
                if let Some(r) = place {
                    self.hold(w, r, v);
                }
            }
            _ => drop(self.see(w, p)),
        }
    }
    /// Remembers the new value of a global variable or a field. What only some rounds change, most likely stays.
    fn hold(&mut self, w: &mut Look, place: TE, v: Option<TE>) {
        if varies(&place) || !self.is_number(place.ty) {
            return;
        }
        let key = text(&place);
        if w.depth > 0 || w.weight < 1.0 {
            w.unsure.insert(key);
            return;
        }
        if w.held.insert(key, v).is_none() {
            w.set.push(place);
        }
    }

    /// An inner loop. One that walks a list which belongs to the round is part of what can be fetched ahead.
    fn see_loop(&mut self, w: &mut Look, srcs: &[LoopSrc], b: &[TS], e: &[TS]) {
        let at: Vec<Vec<Option<TE>>> = srcs.iter().map(|s| self.see_all(w, &s.e)).collect();
        let (env, weight, fan) = (w.env.clone(), w.weight, w.fan.clone());
        let set = assigned(self, b);
        set.keys().chain(srcs.iter().flat_map(|s| &s.vars)).for_each(|l| drop(w.env.insert(*l, None)));
        let mut short = false;
        if let (Some(s), None) = (srcs.iter().position(|s| s.kind != Src::Count), &fan) {
            let (s, at) = (&srcs[s], &at[s]);
            let var = s.vars.first().copied().filter(|v| *v != u32::MAX && !set.contains_key(v));
            let place = node(TX::Local(PLACE), INT);
            match (s.kind, &at[..]) {
                (Src::List, [Some(l)]) if varies(l) => {
                    let TyK::List(t) = self.k(l.ty) else { unreachable!("a loop over a list") };
                    short = true;
                    self.step(w, What::Object, l, None);
                    w.fan = Some(Fan::List(l.clone()));
                    let x = node(TX::Index(bx(l.clone()), bx(place)), t);
                    self.step(w, What::Place, &x, None);
                    var.into_iter().for_each(|v| drop(w.env.insert(v, Some(x.clone()))));
                }
                (Src::Range, [Some(lo), Some(hi), Some(TE { k: TX::Int(1), .. })]) if w.level(self, lo) + w.level(self, hi) > 0 || !(w.regular(lo) && w.regular(hi)) => {
                    short = true;
                    w.fan = Some(Fan::Range(lo.clone(), hi.clone()));
                    let x = if const_val(lo) == Some(0) { place } else { node(TX::Bin(BinOp::Add, bx(lo.clone()), bx(place)), INT) };
                    var.into_iter().for_each(|v| drop(w.env.insert(v, Some(x.clone()))));
                }
                (Src::Range, [Some(lo), Some(hi), _]) => short = const_val(lo).zip(const_val(hi)).is_some_and(|(a, b)| (b - a).abs() <= 8),
                (Src::List, [Some(l)]) => short = self.fixed_len(l).is_some_and(|n| n <= 8),
                (Src::List, _) => short = matches!(&s.e[0].k, TX::List(v) if v.len() <= 8),
                (Src::Str, _) => short = true,
                _ => {}
            }
        }
        w.long += if short { 0.0 } else { w.weight };
        w.depth += 1;
        self.see_block(w, b);
        w.depth -= 1;
        (w.env, w.gone, w.weight, w.fan) = (env, false, weight, fan);
        set.keys().chain(srcs.iter().flat_map(|s| &s.vars)).for_each(|l| drop(w.env.insert(*l, None)));
        self.see_block(w, e);
    }

    // ---------------------------------------------------------------- the loop itself

    /// Variables that every round of the loop changes in the same way: by a number, or by a computation that needs nothing from memory, like that of a series of
    /// random numbers. Their values in later rounds can be told.
    fn find_runs(&mut self, w: &mut Look, cond: Option<&TE>, b: &[TS], set: &HashMap<LocalId, u32>) {
        let mut top = vec![];
        blocks(b, &mut top);
        let mut skips = false;
        for s in top {
            let (l, v) = match &s.k {
                SX::Set(TE { k: TX::Local(l), .. }, v) => (*l, v.clone()),
                SX::Aug(p @ TE { k: TX::Local(l), .. }, op, v) => (*l, TE { k: TX::Bin(*op, bx(p.clone()), bx(v.clone())), ty: p.ty, sp: s.sp }),
                _ => {
                    skips |= continues(s);
                    continue;
                }
            };
            let x = &self.f.locals[l as usize];
            if set[&l] != 1 || matches!(w.env.get(&l), Some(Some(_))) || x.store != Store::Plain || !self.is_number(x.ty) {
                continue;
            }
            let (k, ty) = (LATER + w.later.len() as u32, x.ty);
            let mut try_ = Look::new(w.later.clone());
            try_.later.push(Later::Run(String::new()));
            try_.env = w.env.clone();
            try_.env.insert(l, Some(node(TX::Local(k), ty)));
            let Some(v) = self.see(&mut try_, &v) else { continue };
            if linear(&v, k).is_some_and(|v| v.0 > 1) {
                continue; // it soon is behind the end of any list
            }
            if let (Some(c), TyK::Int(_)) = (steady_change(&v, k), self.k(ty)) {
                w.later.push(Later::Count(self.var(l), c));
            } else if !skips && !self.f.gen && only(&v, k) && try_.level(self, &v) == 0 && try_.steps.is_empty() {
                let n = self.id();
                w.later.extend([Later::Run(format!("r{n}")), Later::Run(format!("s{n}"))]);
                w.runs.push((node(TX::Local(l), ty), k - LATER, v));
            } else {
                continue;
            }
            w.env.insert(l, Some(node(TX::Local(k), ty)));
        }
        self.find_held(w, b);
        // To let them run ahead costs as much as some rounds do, so the loop has to tell whether it is long.
        let mut w2 = Look { env: w.env.clone(), held: w.held.clone(), ..Look::new(w.later.clone()) };
        if cond.is_some_and(|c| self.see(&mut w2, c).is_none_or(|c| !varies(&c) || !w2.steady(self, &c))) {
            for (place, ..) in w.runs.drain(..) {
                match place.k {
                    TX::Local(l) => drop(w.env.insert(l, None)),
                    _ => drop(w.held.remove(&text(&place))),
                }
            }
        }
    }
    /// The same for global variables and fields. Functions that the body calls may set them, so all of it is looked at.
    fn find_held(&mut self, w: &mut Look, b: &[TS]) {
        let look = |g: &mut Self, w: &Look, later: Option<Later>, held: HashMap<String, Option<TE>>| {
            let mut try_ = Look { env: w.env.clone(), runs: w.runs.clone(), held, ..Look::new(w.later.iter().cloned().chain(later).collect()) };
            g.see_block(&mut try_, b);
            try_
        };
        let first = look(self, w, None, w.held.clone());
        for place in first.set.into_iter().take(4) {
            let (key, k, ty) = (text(&place), LATER + w.later.len() as u32, place.ty);
            if first.unsure.contains(&key) {
                continue;
            }
            let mut held = w.held.clone();
            held.insert(key.clone(), Some(node(TX::Local(k), ty)));
            let try_ = look(self, w, Some(Later::Run(String::new())), held);
            let Some(v) = try_.held.get(&key).cloned().flatten() else { continue };
            if linear(&v, k).is_some_and(|v| v.0 > 1) {
                continue;
            }
            if let (Some(c), TyK::Int(_)) = (steady_change(&v, k), self.k(ty)) {
                w.later.push(Later::Moved(place, c));
            } else if !self.f.gen && only(&v, k) && try_.level(self, &v) == 0 {
                let n = self.id();
                w.later.extend([Later::Run(format!("r{n}")), Later::Run(format!("s{n}"))]);
                w.runs.push((place, k - LATER, v));
            } else {
                continue;
            }
            w.held.insert(key, Some(node(TX::Local(k), ty)));
        }
    }

    /// Does a `while` loop go down a tree that lies in a list, like one that repairs a heap? There x becomes 2 * x + 1 or 2 * x + 2, and what the loop
    /// will look at after any two such steps lies side by side. Returns the list, x, the factor of x and the constant for the first of these
    /// elements, and their number.
    pub(super) fn find_descent(&mut self, c: &TE, b: &[TS]) -> Option<(TE, LocalId, i64, i64, i64)> {
        let mut vars: Vec<LocalId> = assigned(self, b).into_keys().filter(|l| self.f.locals[*l as usize].store == Store::Plain && self.c.t.sh(self.f.locals[*l as usize].ty) == INT).collect();
        vars.sort();
        for changed in [false, true] {
            let mut w = Look { changed, ..Look::new(vars.iter().map(|_| Later::Run(String::new())).collect()) };
            assigned(self, b).into_keys().for_each(|l| drop(w.env.insert(l, None)));
            vars.iter().enumerate().for_each(|(k, l)| drop(w.env.insert(*l, Some(node(TX::Local(LATER + k as u32), INT)))));
            self.see(&mut w, c);
            self.see_block(&mut w, b);
            for (k, x) in vars.iter().enumerate() {
                let me = LATER + k as u32;
                let Some((a, add)) = w.env.get(x).cloned().flatten().and_then(|v| linear(&v, me)).filter(|v| (2..=4).contains(&v.0)) else { continue };
                // the last element that a round looks at
                let last = w.steps.iter().filter_map(|s| match &s.e.k {
                    TX::Index(l, i) if s.what == What::Place && !varies(l) && !matches!(self.c.t.k(l.ty), TyK::Dict(..)) => linear(i, me).filter(|v| v.0 > 0).map(|v| (v, l)),
                    _ => None,
                });
                let Some(((m, n), list)) = last.max_by_key(|(v, _)| (v.0, -v.1)) else { continue };
                let add = add.clamp(0, a - 1);
                // after two steps of a binary tree, or one of another
                let (a, add, count) = if a == 2 { (4, 3 * add, 8) } else { (a, add, 2 * a) };
                return Some(((**list).clone(), *x, m * a, m * add + n, count));
            }
        }
        None
    }

    /// Walks through the body of the loop. `vars`: what the variables of the loop will be; `walked`: the lists that it walks
    pub(super) fn look_into(&mut self, vars: Vec<(LocalId, Later)>, walked: Vec<String>, cond: Option<&TE>, b: &[TS]) -> (Look, Option<TE>) {
        let mut w = Look { walked, ..Look::new(vec![]) };
        let mut set = assigned(self, b);
        if let Some(c) = cond {
            assigned(self, &[TS { sp: c.sp, k: SX::Expr(c.clone()) }]).into_iter().for_each(|(l, n)| *set.entry(l).or_default() += n);
        }
        set.keys().for_each(|l| drop(w.env.insert(*l, None)));
        for (l, x) in vars {
            let ty = self.f.locals[l as usize].ty;
            w.env.insert(l, Some(node(TX::Local(LATER + w.later.len() as u32), ty)));
            w.later.push(x);
        }
        self.find_runs(&mut w, cond, b, &set);
        let c = cond.and_then(|c| self.see(&mut w, c));
        self.see_block(&mut w, b);
        w.steps.retain(|s| s.weight >= 0.25 && s.level < LEVELS);
        (w, c)
    }
}
