//! Rounds of a loop side by side, although each of them needs a different number of steps.
//!
//!     for x in range(w):                              every x has a `while` or a `for` with `break` of its own: Mandelbrot, ray marching,
//!         total += steps(x / w, y)                    Newton's method, Collatz. No C compiler makes vectors of that.
//!
//! The first part of a round, up to the end of such a loop, often only computes numbers from x and from what the loop leaves alone. Then this
//! part of 16 rounds is done at once, in lanes: a vector holds one variable of several rounds, and a mask says which lanes are still at work.
//! `if`, `break`, `continue` and `return` only change masks, and a loop is over when no lane is left in it. Then the rest of these rounds follows,
//! one after the other and in the right order, so sums, output and lists are as always. Functions that are called in the first part are
//! written into it, together with their loops.
//!
//! Every lane does the operations of its round in the same order with the same numbers, so the results are the same to the last bit. What a
//! lane cannot do puts it into trouble: a division by zero, a number that gets too large, `raise`. The rounds before it count, and the ordinary
//! loop goes on with that round and does whatever there is to do. A lane that waits for much longer than the first one is treated like that, too:
//! perhaps its round would never end and never be reached.
//!
//! Is it faster? That depends on the processor and on how different the rounds are. The program finds out: now and then it takes the time of
//! both ways (BgPace in gen.h). `CYPRA_MASKS=off` leaves the lanes away, `always` leaves the clock away.
use super::exprs::const_val;
use super::stmts::{deep, each_expr};
use super::*;
use crate::ast::{BinOp, CmpOp};

/// Vectors that work side by side: the next one starts while the processor still computes the one before.
const GROUPS: usize = 4;
/// With more nodes than this the C code gets too long
const MOST: u32 = 700;
/// The rest of a round is written twice. So it may not be larger than this, and such loops are not written into each other again and again.
const REST: u32 = 3000;
const NESTED: usize = 2;
/// Functions inside of functions
const DEEP: usize = 3;
/// Steps after which it is looked whether the first lane is still at work
const PATIENT: u32 = 4096;

/// The value of an expression in every lane, as C text: a vector of numbers, or of -1 and 0 for a bool. Tuples have one for each part.
#[derive(Clone, Debug)]
enum Val {
    One(String),
    Many(Vec<Val>),
}
use Val::{Many, One};

/// What a variable or a value consists of
#[derive(Clone, Copy, PartialEq, Debug)]
enum Kind {
    Float,
    Int,
    Bool,
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum What {
    /// All lanes, or those that have not come to a `continue` of the outer loop
    All,
    /// Inside of a function: those that have not returned
    Func,
    /// Inside of a loop: those that have not left it
    Loop,
    /// In one round of it, when it has a `continue`
    Round,
    If,
}
struct Mask {
    name: String,
    what: What,
    /// How often each variable is read in this loop
    reads: HashMap<LocalId, u32>,
    /// This loop is in another one, which runs it again. Then it reads at its beginning what the round before has left, except in these variables: they
    /// are set in front of it in every round.
    again: Option<HashSet<LocalId>>,
}

/// While lanes are written
struct Lanes {
    o: String,
    /// Declarations in front of everything
    decls: String,
    /// Inside of a loop over the vectors that work side by side
    open: bool,
    masks: Vec<Mask>,
    /// Variables of the current function that differ from lane to lane, and those with one value for all
    vars: HashMap<LocalId, Val>,
    same: HashSet<LocalId>,
    /// How often each variable is read in the whole function
    reads: HashMap<LocalId, u32>,
    /// Variables that every lane at work has set in this round of the innermost loop, or since the function began
    set: Vec<HashSet<LocalId>>,
    /// What the outer loop may change, and the lists that it changes: type and sites (sites.rs) of each
    changes: changes::Changes,
    lists: Vec<(Ty, Option<Vec<u32>>)>,
    /// The functions that are being written into it, with the names for the result, and whether some lanes may have returned already
    calls: Vec<(InstId, Option<Val>, bool)>,
    /// Places where a lane can get into trouble
    trouble: u32,
    /// There is a `continue` of the outer loop
    skips: bool,
    /// There are loops whose number of steps nobody knows
    waits: bool,
    work: u32,
}
impl Lanes {
    fn open(&mut self) {
        if !std::mem::replace(&mut self.open, true) {
            writeln!(self.o, "BG_EACH({GROUPS}) {{").unwrap();
        }
    }
    fn close(&mut self) {
        if std::mem::replace(&mut self.open, false) {
            self.o.push_str("}\n");
        }
    }
    fn line(&mut self, text: &str) {
        self.open();
        self.o.push_str(text);
        self.o.push('\n');
    }
    /// The lanes that are at work here; None: all of them
    fn at_work(&self) -> Option<String> {
        let m = self.masks.last().unwrap();
        (m.what != What::All || self.skips).then(|| format!("{}[g_]", m.name))
    }
    fn array(&mut self, kind: Kind, name: &str) {
        writeln!(self.decls, "{} {name}[{GROUPS}] = {{0}};", if kind == Kind::Float { "BgF" } else { "BgI" }).unwrap();
    }
    fn any(&self, name: &str) -> String {
        let all: Vec<String> = (0..GROUPS).map(|g| format!("{name}[{g}]")).collect();
        format!("BG_MASK_ANY(BG_WIDE_VECTORS, {})", all.join(" | "))
    }
}

/// How often every variable is read. A variable that a statement sets is not read there.
fn count(b: &[TS], c: Option<&TE>, reads: &mut HashMap<LocalId, u32>) {
    let set = std::cell::RefCell::new(HashMap::<LocalId, u32>::new());
    let all = std::cell::RefCell::new(std::mem::take(reads));
    let mut see = |e: &TE| if let TX::Local(l) = e.k { *all.borrow_mut().entry(l).or_default() += 1 };
    c.iter().for_each(|c| each_expr(c, &mut see));
    deep(b, &mut see, &mut |s| if let SX::Set(TE { k: TX::Local(l), .. }, _) = &s.k { *set.borrow_mut().entry(*l).or_default() += 1 });
    *reads = all.into_inner();
    set.into_inner().into_iter().for_each(|(l, n)| *reads.get_mut(&l).unwrap() -= n);
}
/// Is there a `break` or `continue` that belongs to the loop around these statements?
fn leaves(b: &[TS], brk: bool) -> bool {
    b.iter().any(|s| match &s.k {
        SX::Break => brk,
        SX::Continue => !brk,
        SX::If(_, x, y) => leaves(x, brk) || leaves(y, brk),
        SX::For(_, _, e) | SX::While(_, _, e) => leaves(e, brk),
        SX::Block(x) => leaves(x, brk),
        SX::Arms(v) => v.iter().any(|a| leaves(&a.binds, brk) || leaves(&a.body, brk)),
        SX::Try { body, handlers, orelse, finally } => leaves(body, brk) || leaves(orelse, brk) || leaves(finally, brk) || handlers.iter().any(|h| leaves(&h.body, brk)),
        _ => false,
    })
}
fn returns(b: &[TS]) -> bool {
    let r = std::cell::Cell::new(false);
    deep(b, &mut |_| {}, &mut |s| if matches!(s.k, SX::Return(_)) { r.set(true) });
    r.get()
}
/// A loop that may end after any number of rounds
fn uneven(s: &TS) -> bool {
    match &s.k {
        SX::While(..) => true,
        SX::For(_, b, _) => leaves(b, true) || returns(b),
        SX::Block(b) => b.iter().any(uneven),
        SX::If(_, a, b) => a.iter().any(uneven) || b.iter().any(uneven),
        _ => false,
    }
}
fn sorted(s: &HashSet<LocalId>) -> Vec<LocalId> {
    let mut v: Vec<LocalId> = s.iter().copied().collect();
    v.sort();
    v
}
fn calls(e: &TE) -> bool {
    let mut r = false;
    each_expr(e, &mut |x| r |= matches!(x.k, TX::Call(..) | TX::Block(..)));
    r
}

fn mode() -> &'static str {
    static MODE: std::sync::OnceLock<String> = std::sync::OnceLock::new();
    MODE.get_or_init(|| std::env::var("CYPRA_MASKS").unwrap_or_default())
}

impl Gen<'_> {
    /// Writes `for v in range(a, b)` with lanes, when that is possible.
    pub fn masked(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], els: &[TS]) -> bool {
        let [s] = srcs else { return false };
        if !b.iter().any(|s| matches!(s.k, SX::While(..) | SX::For(..) | SX::If(..) | SX::Set(..) | SX::Aug(..) | SX::Expr(_) | SX::Block(_))) {
            return false;
        }
        if mode() == "off" || !els.is_empty() || self.f.gen || self.f.card || self.opt.trace || !self.sites.on || self.f.loose.is_some() || self.f.whole.is_none() || self.f.laned.len() >= NESTED || self.f.laned.contains(&b.as_ptr()) {
            return false;
        }
        let Some(v) = self.counting(s).filter(|v| !self.f.locals[*v as usize].flag) else { return false };
        // the last statement with such a loop, or with a call of a function that has one
        let heavy = |g: &Self, s: &TS| uneven(s) || !g.heavy_calls(s).is_empty();
        let Some(last) = (0..b.len()).rev().find(|i| heavy(self, &b[*i])) else { return false };
        let first = (0..=last).find(|i| heavy(self, &b[*i])).unwrap();
        self.f.laned.push(b.as_ptr());
        let mut done = false;
        for (end, whole) in [(last, true), (last, false), (first, true), (first, false)] {
            if !done && (end == last && (whole || first == last) || end == first) {
                let mut code = String::new();
                if self.lanes(&mut code, s, v, b, end, whole).is_some() {
                    o.push_str(&code);
                    done = true;
                }
            }
        }
        self.f.laned.pop();
        done
    }

    /// Calls in a statement of functions with a loop that may end after any number of rounds
    fn heavy_calls<'e>(&self, s: &'e TS) -> Vec<&'e TE> {
        let v = std::cell::RefCell::new(Vec::<*const TE>::new());
        deep(std::slice::from_ref(s), &mut |e| if let TX::Call(i, _) = &e.k { if self.is_heavy(*i) { v.borrow_mut().push(e) } }, &mut |_| {});
        // SAFETY: they are parts of `s`
        let all: Vec<&TE> = v.into_inner().into_iter().map(|e| unsafe { &*e }).collect();
        // not those that are arguments of another one
        let within = |a: &TE, b: &TE| { let mut r = false; each_expr(b, &mut |x| r |= std::ptr::eq(x, a)); r };
        all.iter().filter(|a| !all.iter().any(|b| !std::ptr::eq(**a, *b) && within(a, b))).copied().collect()
    }
    fn is_heavy(&self, i: InstId) -> bool {
        // SAFETY: see `body_of`
        self.body_of(i).is_some_and(|b| unsafe { &*b }.iter().any(uneven)) && !self.c.insts[i as usize].is_gen
    }
    /// The statements of a function. They stay where they are when its code is written: they are put back behind it.
    fn body_of(&self, i: InstId) -> Option<*const [TS]> {
        let b = &self.c.insts[i as usize].body.stmts;
        (!b.is_empty()).then_some(&b[..] as *const [TS])
    }

    /// `end`: the last statement of the first part; if it is not `whole`, only the calls in it belong to the lanes.
    fn lanes(&mut self, o: &mut String, s: &LoopSrc, x: LocalId, b: &[TS], end: usize, whole: bool) -> Option<()> {
        let (part, rest) = b.split_at(end + whole as usize);
        let ahead: Vec<&TE> = if whole { vec![] } else { self.heavy_calls(&b[end]) };
        if !whole && ahead.is_empty() {
            return None;
        }
        let mut size = 0;
        deep(rest, &mut |_| size += 1, &mut |_| {});
        if size > REST {
            return None;
        }
        // SAFETY: the body of the function whose code is being written
        let body = unsafe { &*self.f.whole? };
        let mut set = HashSet::new();
        ranges::assigned(b, &mut |l| { set.insert(l); });
        if set.contains(&x) {
            return None;
        }
        let mut here = HashSet::new();
        ranges::assigned(part, &mut |l| { here.insert(l); });
        let plain = |g: &Self, l: LocalId| { let v = &g.f.locals[l as usize]; v.store == Store::Plain && !v.flag && !g.f.esc.contains(&l) };
        if !here.iter().all(|l| plain(self, *l)) {
            return None;
        }
        // variables that the first part sets and somebody else reads
        let (mut all, mut inside, mut round) = (HashMap::new(), HashMap::new(), HashMap::new());
        count(body, None, &mut all);
        count(part, None, &mut inside);
        count(b, None, &mut round);
        ahead.iter().for_each(|e| each_expr(e, &mut |x| if let TX::Local(l) = x.k { *inside.entry(l).or_default() += 1 }));
        let of = |m: &HashMap<LocalId, u32>, l: &LocalId| m.get(l).copied().unwrap_or(0);
        let mut outs: Vec<LocalId> = here.iter().copied().filter(|l| of(&all, l) > of(&inside, l)).collect();
        outs.sort();
        // a round must not see what the round before has left in them
        let mut known = HashSet::new();
        if !fresh(part, &here, &mut known, &outs, &|l| of(&all, &l) > of(&round, &l)) || outs.iter().any(|l| !known.contains(l)) {
            return None;
        }
        if ahead.iter().any(|e| { let mut bad = false; each_expr(e, &mut |x| if let TX::Local(l) = x.k { bad |= here.contains(&l) && !known.contains(&l) }); bad }) {
            return None;
        }
        let (lists, changes) = self.changed_lists(b).unwrap_or_else(|| (vec![], changes::Changes::all()));
        let lists = lists.into_iter().map(|l| (self.c.t.sh(l.ty), self.sites_of(l).map(|s| s.iter().copied().collect()))).collect();
        let mut m = Lanes {
            o: String::new(), decls: String::new(), open: false, masks: vec![Mask { name: "all_".into(), what: What::All, reads: HashMap::new(), again: None }], vars: HashMap::new(),
            same: (0..self.f.locals.len() as LocalId).filter(|l| !set.contains(l) && *l != x && plain(self, *l)).collect(),
            reads: all, set: vec![HashSet::new()], changes, lists, calls: vec![], trouble: 0, skips: leaves(part, false), waits: false, work: 0,
        };
        let lanes = format!("({GROUPS} * BG_MASK_N(BG_WIDE_VECTORS))");
        m.vars.insert(x, One("x_".into()));
        for l in sorted(&here) {
            let v = self.names(&mut m, self.f.locals[l as usize].ty, &format!("L{l}"))?;
            m.vars.insert(l, v);
        }
        self.lane_block(&mut m, part)?;
        // The arguments of a call must not depend on what its statement does before it
        let mut ready = vec![];
        if !ahead.is_empty() {
            let mut own = HashSet::new();
            ranges::assigned(std::slice::from_ref(&b[end]), &mut |l| { own.insert(l); });
            for e in &ahead {
                let mut free = true;
                each_expr(e, &mut |x| if let TX::Local(l) = x.k { free &= !own.contains(&l) });
                if !free {
                    return None;
                }
                let v = self.lane(&mut m, e)?;
                let k = self.kind(e.ty)?;
                let One(t) = self.lane_keep(&mut m, v, e.ty)? else { return None };
                ready.push((*e as *const TE, k, t));
            }
        }
        // what the lanes hand over
        let n = self.id();
        let (mut arrays, mut back, mut ends) = (String::new(), String::new(), String::new());
        let mut out = |g: &Self, k: Kind, name: String, from: &str| -> String {
            let (ct, vt) = if k == Kind::Float { ("f64", "BgF") } else { ("i64", "BgI") };
            writeln!(arrays, "{ct} {name}[{GROUPS} * BG_MASK_N(1)];").unwrap();
            writeln!(ends, "{{ const {vt} t_ = {from}; memcpy({name} + g_ * BG_MASK_N(BG_WIDE_VECTORS), &t_, sizeof t_); }}").unwrap();
            let _ = g;
            if k == Kind::Bool { format!("({name}[l_] != 0)") } else { format!("{name}[l_]") }
        };
        for l in &outs {
            let (v, ty) = (m.vars[l].clone(), self.f.locals[*l as usize].ty);
            let x = self.gathered(&v, ty, &format!("o{n}_{l}"), &mut out)?;
            let name = self.var(*l);
            writeln!(back, "{name} = {x};").unwrap();
        }
        for (i, (e, k, t)) in ready.iter().enumerate() {
            let x = out(self, *k, format!("o{n}_c{i}"), t);
            self.f.ready.insert(*e, x);
        }
        if m.skips {
            let x = out(self, Kind::Int, format!("o{n}_s"), "all_[g_]");
            back = format!("if (!{x}) continue;\n{back}");
        }
        if m.trouble > 0 {
            out(self, Kind::Int, format!("o{n}_b"), "bad_[g_]");
        }
        if !ends.is_empty() {
            m.line(ends.trim_end());
        }
        m.close();

        // The whole loop
        o.push_str("{\n");
        let (from, to);
        let mut stops = "";
        if self.some_rounds(s) {
            // a part of a loop that runs on several cores: `source` knows which rounds are ours (cores.rs)
            let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
            self.source(o, s, &mut conds, &mut pre, &mut steps);
            (from, to) = conds.last()?.split_once(" < ").map(|(a, z)| (a.to_string(), z.to_string()))?;
            if pre.contains("CY_STOPPED(p_)") {
                stops = "if (CY_STOPPED(p_)) break;\n";
            }
        } else {
            (from, to) = (self.ex(&s.e[0]), self.ex(&s.e[1]));
        }
        let (lo, stop, exit) = (format!("lo{n}"), format!("stop{n}"), format!("X{n}"));
        let breaks = leaves(b, true);
        writeln!(o, "static BgPace pace{n}; i64 {lo} = {from}; const i64 hi{n} = {to};").unwrap();
        let mut way = if mode() == "always" { format!("hi{n} - {lo} >= 2") } else { format!("bg_pace(&pace{n}, hi{n} - {lo}, {lanes})") };
        let mut few = format!("{lo} + 8 * {lanes}");
        if self.bits(&s.e[0]) > 60 || self.bits(&s.e[1]) > 60 {
            writeln!(o, "const bool fits{n} = BG_IN_RANGE({lo}) && BG_IN_RANGE(hi{n});").unwrap();
            way = format!("fits{n} ? {way} : 0");
            few = format!("fits{n} ? {few} : hi{n}");
        }
        writeln!(o, "while ({lo} < hi{n}) {{\n{stops}const int way{n} = {way}; const i64 was{n} = {lo}; const u64 time{n} = way{n} > 1 ? bg_ticks() : 0;").unwrap();
        writeln!(o, "i64 {stop} = way{n} ? {lo} + {lanes} : {few}; if ({stop} > hi{n}) {stop} = hi{n};").unwrap();
        writeln!(o, "if (way{n} & 1) {{\nint done{n} = (int)({stop} - {lo});\n{arrays}{{").unwrap();
        o.push_str("typedef BG_MASK_F(BG_WIDE_VECTORS) BgF; typedef BG_MASK_I(BG_WIDE_VECTORS) BgI; typedef BG_MASK_U(BG_WIDE_VECTORS) BgU;\n");
        writeln!(o, "BgI x_[{GROUPS}]; {{ i64 t_[{GROUPS} * BG_MASK_N(BG_WIDE_VECTORS)]; for (int l_ = 0; l_ < {lanes}; l_++) t_[l_] = {lo} + (l_ < done{n} ? l_ : 0); memcpy(x_, t_, sizeof x_); }}").unwrap();
        if m.skips {
            writeln!(o, "BgI all_[{GROUPS}]; BG_EACH({GROUPS}) all_[g_] = ~(BgI){{0}};").unwrap();
        }
        if m.trouble > 0 || m.waits {
            writeln!(o, "BgI bad_[{GROUPS}] = {{0}};").unwrap();
        }
        if m.waits {
            writeln!(o, "u32 steps_ = 0, most_ = {PATIENT};").unwrap();
        }
        o.push_str(&m.decls);
        o.push_str(&m.o);
        o.push_str("}\n");
        if m.trouble > 0 {
            writeln!(o, "for (int l_ = 0; l_ < done{n}; l_++) if (CY_UNLIKELY(o{n}_b[l_])) {{ done{n} = l_; break; }}").unwrap();
        }
        // the rest of these rounds
        let sets = std::mem::replace(&mut self.f.loop_sets, set.clone());
        let name = self.var(x);
        let head = format!("for (int l_ = 0; l_ < done{n}; l_++)");
        self.rounds_with(o, &head, &format!("{name} = {lo} + l_;\n{back}"), b, rest, breaks.then(|| exit.clone()));
        ready.iter().for_each(|r| { self.f.ready.remove(&r.0); });
        self.f.loop_sets = sets;
        writeln!(o, "{lo} += done{n}; if (done{n}) {stop} = {lo};\n}}").unwrap();
        // and the ordinary loop
        writeln!(o, "if ({lo} < {stop}) {{").unwrap();
        self.f.ready.insert(&s.e[0], lo.clone());
        self.f.ready.insert(&s.e[1], stop.clone());
        let outer = breaks.then(|| std::mem::replace(&mut self.f.leave, Some((b.as_ptr(), exit.clone()))));
        // these rounds have their limits now
        let hook = self.take_hook(s);
        self.for_loop(o, std::slice::from_ref(s), b, &[]);
        if let Some((at, h)) = hook {
            self.f.hooks.insert(at, h);
        }
        if let Some(l) = outer {
            self.f.leave = l;
        }
        self.f.ready.remove(&(&s.e[0] as *const TE));
        self.f.ready.remove(&(&s.e[1] as *const TE));
        writeln!(o, "{lo} = {stop};\n}}\nif (way{n} > 1) bg_pace_note(&pace{n}, way{n}, bg_ticks() - time{n}, {lo} - was{n});\n}}").unwrap();
        if breaks {
            writeln!(o, "{exit}:;").unwrap();
        }
        o.push_str("}\n");
        Some(())
    }

    fn kind(&self, t: Ty) -> Option<Kind> {
        match self.c.t.k(t) {
            TyK::F64 => Some(Kind::Float),
            TyK::Int(IntK::I64) => Some(Kind::Int),
            TyK::Bool => Some(Kind::Bool),
            _ => None,
        }
    }
    /// Declares arrays for a variable of this type.
    fn names(&mut self, m: &mut Lanes, t: Ty, name: &str) -> Option<Val> {
        if let TyK::Tuple(v) = self.k(t) {
            return Some(Many(v.into_iter().enumerate().map(|(i, t)| self.names(m, t, &format!("{name}_{i}"))).collect::<Option<_>>()?));
        }
        let k = self.kind(t)?;
        let name = format!("{name}_{}", self.id());
        m.array(k, &name);
        Some(One(name))
    }
    /// C text of the value that lane `l_` has left
    fn gathered(&mut self, v: &Val, t: Ty, name: &str, out: &mut dyn FnMut(&Self, Kind, String, &str) -> String) -> Option<String> {
        match (v, self.k(t)) {
            (Many(v), TyK::Tuple(ts)) => {
                let parts: Option<Vec<String>> = v.iter().zip(ts).enumerate().map(|(i, (v, t))| self.gathered(v, t, &format!("{name}_{i}"), out)).collect();
                Some(format!("(({}){{{}}})", self.cty(t), parts?.join(", ")))
            }
            (One(x), _) => {
                let k = self.kind(t)?;
                Some(out(self, k, name.to_string(), &format!("{x}[g_]")))
            }
            _ => None,
        }
    }

    // ---------------------------------------------------------------- statements

    fn lane_block(&mut self, m: &mut Lanes, b: &[TS]) -> Option<()> {
        for s in b {
            self.lane_stmt(m, s)?;
            if matches!(s.k, SX::Break | SX::Continue | SX::Return(_) | SX::Raise(_)) {
                break;
            }
        }
        Some(())
    }
    fn lane_stmt(&mut self, m: &mut Lanes, s: &TS) -> Option<()> {
        m.work += 1;
        match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, e) => {
                let v = self.lane(m, e)?;
                self.lane_set(m, *l, v)
            }
            SX::Aug(p @ TE { k: TX::Local(l), .. }, op, e) => {
                let (a, b) = (self.lane(m, p)?, self.lane(m, e)?);
                let (One(a), One(b)) = (a, b) else { return None };
                let k = self.kind(p.ty)?;
                let b = match (k, self.kind(e.ty)?) {
                    (x, y) if x == y => b,
                    (Kind::Float, Kind::Int) => self.lane_float(m, b, e),
                    _ => return None,
                };
                let sure = self.aug_sure(p);
                let v = self.lane_op(m, *op, k, &a, &b, const_val(e), sure, None, self.bits(p))?;
                self.lane_set(m, *l, One(v))
            }
            SX::Expr(e) => self.lane(m, e).map(|_| ()),
            SX::Block(b) => self.lane_block(m, b),
            SX::If(c, a, b) => {
                let One(c) = self.lane(m, c)? else { return None };
                if let ([one], true) = (&a[..], b.is_empty()) {
                    if self.lane_leave(m, one, Some(&c))? {
                        return Some(());
                    }
                }
                let (yes, no) = (format!("m{}", self.id()), format!("m{}", self.id()));
                let now = m.at_work();
                for (name, sign, b) in [(&yes, "", a), (&no, "~", b)] {
                    if !b.is_empty() {
                        m.array(Kind::Bool, name);
                        m.line(&format!("{name}[g_] = {sign}{c}{};", now.as_ref().map(|n| format!(" & {n}")).unwrap_or_default()));
                    }
                }
                for (name, b) in [(yes, a), (no, b)] {
                    if !b.is_empty() {
                        m.masks.push(Mask { name, what: What::If, reads: HashMap::new(), again: None });
                        let set = m.set.last().unwrap().clone();
                        m.set.push(set);
                        let r = self.lane_block(m, b);
                        m.set.pop();
                        m.masks.pop();
                        r?;
                    }
                }
                Some(())
            }
            SX::Break | SX::Continue | SX::Raise(_) => self.lane_leave(m, s, None)?.then_some(()),
            SX::Return(v) => {
                if m.calls.is_empty() {
                    return self.lane_leave(m, s, None)?.then_some(());
                }
                let v = self.lane(m, v.as_ref()?)?;
                let (_, to, before) = m.calls.last().unwrap().clone();
                let func = m.masks.last().unwrap().what == What::Func;
                self.lane_store(m, &to?, &v, !func || before)?;
                m.calls.last_mut().unwrap().2 = true;
                if !func {
                    let from = m.masks.iter().rposition(|x| x.what == What::Func)?;
                    self.lane_drop(m, from, None);
                }
                Some(())
            }
            SX::While(c, b, els) if els.is_empty() => {
                let c = if matches!(c.k, TX::Bool(true)) { None } else { Some(c) };
                self.inner_loop_in_lanes(m, c, None, b)
            }
            SX::For(src, b, els) if els.is_empty() => {
                let [s] = &src[..] else { return None };
                if s.kind != Src::Range || self.step_of(s) != Some(1) {
                    return None;
                }
                self.inner_loop_in_lanes(m, None, Some(s), b)
            }
            _ => None,
        }
    }
    /// `break`, `continue`, and what a lane cannot do: `raise`, and leaving the outer loop. `c`: only lanes in which this is so. Answers false
    /// when it is another statement.
    fn lane_leave(&mut self, m: &mut Lanes, s: &TS, c: Option<&str>) -> Option<bool> {
        let func = m.masks.iter().rposition(|x| x.what == What::Func).unwrap_or(0);
        let inner = |w: What| m.masks.iter().rposition(|x| x.what == w).filter(|i| *i > func);
        match &s.k {
            SX::Break | SX::Continue if inner(What::Loop).is_some() => {
                let from = inner(if matches!(s.k, SX::Break) { What::Loop } else { What::Round })?;
                self.lane_drop(m, from, c);
            }
            // of the outer loop: the lane has nothing left to do, and `all_` tells the rest of the round
            SX::Continue if m.calls.is_empty() => self.lane_drop(m, 0, c),
            SX::Raise(_) | SX::Break => self.lane_trouble(m, c.unwrap_or("~(BgI){0}")),
            SX::Return(_) if m.calls.is_empty() => self.lane_trouble(m, c.unwrap_or("~(BgI){0}")),
            _ => return Some(false),
        }
        Some(true)
    }
    /// Lanes leave everything inside of mask `from`.
    fn lane_drop(&mut self, m: &mut Lanes, from: usize, c: Option<&str>) {
        let now = m.at_work();
        let gone = match (c, now) {
            (Some(c), Some(n)) => format!("{c} & {n}"),
            (Some(c), None) => c.to_string(),
            (None, Some(n)) => n,
            (None, None) => "~(BgI){0}".into(),
        };
        let t = self.lane_let(m, Kind::Bool, &gone);
        let names: Vec<String> = m.masks[from..].iter().map(|x| x.name.clone()).collect();
        for n in names {
            m.line(&format!("{n}[g_] &= ~{t};"));
        }
    }
    fn lane_trouble(&mut self, m: &mut Lanes, c: &str) {
        m.trouble += 1;
        let now = m.at_work().map(|n| format!(" & {n}")).unwrap_or_default();
        m.line(&format!("bad_[g_] |= {c}{now};"));
    }

    fn lane_set(&mut self, m: &mut Lanes, l: LocalId, v: Val) -> Option<()> {
        let to = m.vars.get(&l)?.clone();
        let top = m.masks.last().unwrap();
        // does anybody read what the other lanes have in there?
        let keep = match top.what {
            What::All => m.skips,
            What::Func => false,
            // somebody behind the loop, or the loop itself, when it runs again
            What::Loop => m.reads.get(&l) > top.reads.get(&l) || top.again.as_ref().is_some_and(|set| !set.contains(&l)),
            What::Round | What::If => true,
        };
        self.lane_store(m, &to, &v, keep)?;
        m.set.last_mut().unwrap().insert(l);
        Some(())
    }
    fn lane_store(&mut self, m: &mut Lanes, to: &Val, v: &Val, keep: bool) -> Option<()> {
        match (to, v) {
            (One(t), One(v)) => {
                let text = match m.at_work().filter(|_| keep) {
                    Some(n) => format!("{t}[g_] = BG_MASK_PICK(BG_WIDE_VECTORS, {n}, {v}, {t}[g_]);"),
                    None => format!("{t}[g_] = {v};"),
                };
                m.line(&text);
                Some(())
            }
            (Many(t), Many(v)) if t.len() == v.len() => t.iter().zip(v).try_for_each(|(t, v)| self.lane_store(m, t, v, keep)),
            _ => None,
        }
    }

    fn inner_loop_in_lanes(&mut self, m: &mut Lanes, cond: Option<&TE>, src: Option<&LoopSrc>, b: &[TS]) -> Option<()> {
        let mut reads = HashMap::new();
        count(b, cond, &mut reads);
        let mut sets = HashSet::new();
        ranges::assigned(b, &mut |l| { sets.insert(l); });
        let a = format!("a{}", self.id());
        m.array(Kind::Bool, &a);
        // `for i in range(lo, hi)`: a number for all lanes, if they agree on lo and hi
        let mut head = "for (;;) {\n".to_string();
        let (mut first, mut tail, mut few) = (String::new(), String::new(), false);
        let var = src.and_then(|s| s.vars.first().copied()).filter(|v| *v != u32::MAX);
        let mut fresh_same = None;
        if let Some(s) = src {
            let alone = var.is_none_or(|v| !sets.contains(&v) && m.reads.get(&v).unwrap_or(&0) == reads.get(&v).unwrap_or(&0));
            if var.is_some_and(|v| self.f.locals[v as usize].store != Store::Plain || self.f.locals[v as usize].flag) {
                return None;
            }
            match (self.lane_one(m, &s.e[0]), self.lane_one(m, &s.e[1])) {
                (Some(lo), Some(hi)) => {
                    let h = format!("h{}", self.id());
                    if self.bits(&s.e[0]) > 60 || self.bits(&s.e[1]) > 60 {
                        // the ordinary loop raises an error for such a range
                        m.close();
                        m.trouble += 1;
                        writeln!(m.o, "if (CY_UNLIKELY(!BG_IN_RANGE({lo}) || !BG_IN_RANGE({hi}))) BG_EACH({GROUPS}) bad_[g_] = ~(BgI){{0}};").unwrap();
                    }
                    head = format!("for (i64 {h} = {lo}, e_{h} = {hi}; {h} < e_{h}; {h}++) {{\n");
                    few = matches!((const_val(&s.e[0]), const_val(&s.e[1])), (Some(a), Some(b)) if b - a <= PATIENT as i128);
                    match var {
                        Some(v) if alone => fresh_same = Some((v, h)),
                        Some(v) => first = format!("{v} {h}"),
                        None => {}
                    }
                }
                _ => {
                    let (One(lo), One(hi)) = (self.lane(m, &s.e[0])?, self.lane(m, &s.e[1])?) else { return None };
                    let (h, e) = (format!("h{}", self.id()), format!("e{}", self.id()));
                    m.array(Kind::Int, &h);
                    m.array(Kind::Int, &e);
                    for (x, b) in [(&lo, &s.e[0]), (&hi, &s.e[1])] {
                        if self.bits(b) > 60 {
                            self.lane_trouble(m, &format!("(BgI)(({x} > CY_RANGE_MAX) | ({x} < -CY_RANGE_MAX))"));
                        }
                    }
                    m.line(&format!("{h}[g_] = {lo}; {e}[g_] = {hi};"));
                    tail = format!("{h}[g_] += 1;");
                    first = format!("- {h} {e}");
                }
            }
        }
        let now = m.at_work().unwrap_or_else(|| "~(BgI){0}".into());
        m.line(&format!("{a}[g_] = {now};"));
        m.close();
        let (outside, trouble) = (std::mem::take(&mut m.o), m.trouble);
        let func = m.masks.iter().rposition(|x| x.what == What::Func).unwrap_or(0);
        let again = m.masks[func..].iter().any(|x| x.what == What::Loop).then(|| m.set.last().cloned().unwrap_or_default());
        m.masks.push(Mask { name: a.clone(), what: What::Loop, reads, again });
        m.set.push(HashSet::new());
        let mut body = || -> Option<()> {
            // the condition is tested by the lanes that are left
            if let Some(c) = cond {
                let One(c) = self.lane(m, c)? else { return None };
                m.line(&format!("{a}[g_] &= {c};"));
            }
            let words: Vec<&str> = first.split(' ').collect();
            if let ["-", h, e] = words[..] {
                m.line(&format!("{a}[g_] &= (BgI)({h}[g_] < {e}[g_]);"));
            }
            m.close();
            let any = m.any(&a);
            writeln!(m.o, "if (!{any}) break;").unwrap();
            // the variable of the loop
            match (&fresh_same, &words[..], var) {
                (Some((v, h)), ..) => {
                    // no letter in front of a number: that could be a type, such as i64
                    let name = format!("li_{}", self.id());
                    writeln!(m.o, "const i64 {name} = {h};").unwrap();
                    self.f.names.insert(*v, name);
                    m.same.insert(*v);
                }
                (None, ["-", h, _], Some(v)) => {
                    let t = self.lane_let(m, Kind::Int, &format!("{h}[g_]"));
                    self.lane_set(m, v, One(t))?;
                }
                (None, [_, h], Some(v)) => {
                    let t = self.lane_let(m, Kind::Int, &format!("BG_MASK_ALL_I(BgI, {h})"));
                    self.lane_set(m, v, One(t))?;
                }
                _ => {}
            }
            let round = leaves(b, false);
            if round {
                let r = format!("r{}", self.id());
                m.array(Kind::Bool, &r);
                m.line(&format!("{r}[g_] = {a}[g_];"));
                m.masks.push(Mask { name: r, what: What::Round, reads: HashMap::new(), again: None });
            }
            let done = self.lane_block(m, b);
            if round {
                m.masks.pop();
            }
            done?;
            if !tail.is_empty() {
                m.line(&tail);
            }
            m.close();
            Some(())
        };
        let done = body();
        m.masks.pop();
        m.set.pop();
        if let Some((v, _)) = fresh_same {
            self.f.names.remove(&v);
            m.same.remove(&v);
        }
        done?;
        let inside = std::mem::replace(&mut m.o, outside);
        m.o.push_str(&head);
        if !few {
            // a lane that needs much longer than the first one does not hold the others up
            m.waits = true;
            m.trouble += 1;
            writeln!(m.o, "if (CY_UNLIKELY(++steps_ > most_)) {{ if ({a}[0][0]) most_ = 4 * steps_ + {PATIENT}; else {{ BG_EACH({GROUPS}) bad_[g_] |= {a}[g_]; break; }} }}").unwrap();
        }
        if m.trouble > trouble + !few as u32 {
            writeln!(m.o, "BG_EACH({GROUPS}) {a}[g_] &= ~bad_[g_];").unwrap();
        }
        m.o.push_str(&inside);
        m.o.push_str("}\n");
        Some(())
    }

    // ---------------------------------------------------------------- expressions

    /// A C variable with this value, in the loop over the vectors
    fn lane_let(&mut self, m: &mut Lanes, k: Kind, text: &str) -> String {
        let t = self.tmp();
        m.line(&format!("const {} {t} = {text};", if k == Kind::Float { "BgF" } else { "BgI" }));
        t
    }
    /// The same as an array, which is still there after the end of that loop
    fn lane_keep(&mut self, m: &mut Lanes, v: Val, t: Ty) -> Option<Val> {
        match (v, self.k(t)) {
            (Many(v), TyK::Tuple(ts)) => Some(Many(v.into_iter().zip(ts).map(|(v, t)| self.lane_keep(m, v, t)).collect::<Option<_>>()?)),
            (One(x), _) => {
                let (k, s) = (self.kind(t)?, format!("s{}", self.id()));
                m.array(k, &s);
                m.line(&format!("{s}[g_] = {x};"));
                Some(One(format!("{s}[g_]")))
            }
            _ => None,
        }
    }
    fn lane_all(&mut self, m: &mut Lanes, v: &[&TE]) -> Option<Vec<Val>> {
        let mut r = vec![];
        for (i, e) in v.iter().enumerate() {
            let mut x = self.lane(m, e)?;
            if v[i + 1..].iter().any(|e| calls(e)) {
                x = self.lane_keep(m, x, e.ty)?;
            }
            r.push(x);
        }
        Some(r)
    }

    /// The C text of a number that is the same for all lanes and can be computed at any time without harm
    fn lane_one(&mut self, m: &Lanes, e: &TE) -> Option<String> {
        let number = |g: &Self, t: Ty| g.c.t.is_num(t) || matches!(g.c.t.k(t), TyK::Bool);
        Some(match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) => self.ex(e),
            TX::Local(l) if m.same.contains(l) && number(self, e.ty) => self.ex(e),
            TX::Global { id, checked: false } if !m.changes.unknown && !m.changes.globals.contains(id) && number(self, e.ty) => self.ex(e),
            TX::Field(..) if number(self, e.ty) && self.lane_object(m, e) => self.ex(e),
            TX::Op("len", v) if matches!(self.c.t.k(v[0].ty), TyK::List(_)) && self.lane_list(m, &v[0]) => self.ex(e),
            TX::Num(x) => {
                let t = self.lane_one(m, x)?;
                match (self.k(x.ty), self.k(e.ty)) {
                    (TyK::Bool, TyK::Int(_) | TyK::F64) => format!("({}){t}", self.cty(e.ty)),
                    (TyK::Int(_) | TyK::F32, TyK::F64) => format!("(f64){t}"),
                    (TyK::Int(k), TyK::Int(j)) if k.fits_in(j) => format!("({}){t}", self.cty(e.ty)),
                    _ => return None,
                }
            }
            TX::Neg(x) if self.kind(e.ty)? == Kind::Float => format!("(-{})", self.lane_one(m, x)?),
            TX::Not(x) => format!("(!{})", self.lane_one(m, x)?),
            TX::Truthy(x) if number(self, x.ty) => format!("({} != 0)", self.lane_one(m, x)?),
            TX::And(a, b) | TX::Or(a, b) if self.kind(e.ty)? == Kind::Bool && self.kind(a.ty)? == Kind::Bool && self.kind(b.ty)? == Kind::Bool => {
                format!("({} {} {})", self.lane_one(m, a)?, if matches!(e.k, TX::And(..)) { "&&" } else { "||" }, self.lane_one(m, b)?)
            }
            TX::Cond(c, a, b) if number(self, e.ty) => format!("({} ? {} : {})", self.lane_one(m, c)?, self.lane_one(m, a)?, self.lane_one(m, b)?),
            TX::Cmp(op, a, b) if self.kind(a.ty)? == self.kind(b.ty)? => format!("({} {} {})", self.lane_one(m, a)?, comparison(*op)?, self.lane_one(m, b)?),
            TX::Bin(op, a, b) => {
                let k = self.kind(e.ty)?;
                let c = const_val(b);
                let (mut x, mut y) = (self.lane_one(m, a)?, self.lane_one(m, b)?);
                for (e, x) in [(a, &mut x), (b, &mut y)] {
                    if k == Kind::Float && self.kind(e.ty)? == Kind::Int && self.kind(if std::ptr::eq(e, a) { b.ty } else { a.ty })? == Kind::Float {
                        *x = format!("((f64){x})");
                    } else if self.kind(e.ty)? != k {
                        return None;
                    }
                }
                                match op {
                    BinOp::Add | BinOp::Sub | BinOp::Mul if k == Kind::Float => format!("({x} {} {y})", op.symbol()),
                    BinOp::Add | BinOp::Sub | BinOp::Mul if k == Kind::Int && self.is_sure(e) => format!("((i64)((u64){x} {} (u64){y}))", op.symbol()),
                    BinOp::And | BinOp::Or | BinOp::Xor if k == Kind::Int => format!("({x} {} {y})", op.symbol()),
                    BinOp::Div if matches!(b.k, TX::Float(v) if v != 0.0) => format!("({x} / {y})"),
                    BinOp::FloorDiv if k == Kind::Int && c.is_some_and(|c| c > 0) => format!("bg_div_pos({x}, {y})"),
                    BinOp::Mod if k == Kind::Int && c.is_some_and(|c| c > 0) => format!("bg_mod_pos({x}, {y})"),
                    _ => return None,
                }
            }
            _ => return None,
        })
    }
    /// An object, or a part of one, that nothing in the outer loop replaces, and that is there for certain
    fn lane_object(&self, m: &Lanes, e: &TE) -> bool {
        match &e.k {
            TX::Local(l) => m.same.contains(l) && !matches!(self.c.t.k(e.ty), TyK::Opt(_)),
            TX::Global { id, checked: false } => !m.changes.unknown && !m.changes.globals.contains(id) && !matches!(self.c.t.k(e.ty), TyK::Opt(_)),
            TX::Field(b, i, _) => {
                !m.changes.unknown && !m.changes.fields.iter().any(|f| f.1 == *i) && !self.late_somewhere(b.ty, *i) && !matches!(self.c.t.k(e.ty), TyK::Opt(_))
                    && matches!(self.c.t.k(b.ty), TyK::Adt(..)) && self.lane_object(m, b)
            }
            _ => false,
        }
    }

    /// A list whose length and elements nothing in the outer loop changes
    fn lane_list(&self, m: &Lanes, l: &TE) -> bool {
        let (t, c) = (self.c.t.sh(l.ty), &m.changes);
        let apart = |other: &Option<Vec<u32>>| matches!((self.sites_of(l), other), (Some(a), Some(b)) if !a.iter().any(|s| b.contains(s)));
        !c.unknown && !c.sizes.contains(&t) && !c.elems.contains(&t) && self.lane_object(m, l) && m.lists.iter().all(|x| x.0 != t || apart(&x.1))
    }

    fn lane(&mut self, m: &mut Lanes, e: &TE) -> Option<Val> {
        m.work += 1;
        if m.work > MOST {
            return None;
        }
        if let Some(k) = self.kind(e.ty) {
            if let Some(x) = self.lane_one(m, e) {
                return Some(One(self.lane_let(m, k, &match k {
                    Kind::Float => format!("BG_MASK_ALL_F(BgF, {x})"),
                    Kind::Int => format!("BG_MASK_ALL_I(BgI, {x})"),
                    Kind::Bool => format!("BG_MASK_ALL_I(BgI, -(i64)({x}))"),
                })));
            }
        }
        let k = self.kind(e.ty);
        Some(One(match &e.k {
            TX::Local(l) => {
                let v = m.vars.get(l)?.clone();
                return self.lane_read(m, &v, e.ty);
            }
            TX::Tuple(v) => {
                let v: Vec<&TE> = v.iter().collect();
                return Some(Many(self.lane_all(m, &v)?));
            }
            TX::TupleGet(x, i) => {
                let Many(v) = self.lane(m, x)? else { return None };
                return v.into_iter().nth(*i as usize);
            }
            TX::Block(b, r) => {
                // variables of small functions that were put here (inline.rs)
                self.lane_block(m, b)?;
                return self.lane(m, r);
            }
            TX::Call(i, args) => return self.lane_call(m, *i, args),
            TX::Num(x) => {
                let One(v) = self.lane(m, x)? else { return None };
                match (self.kind(x.ty)?, k?) {
                    (a, b) if a == b => v,
                    (Kind::Bool, Kind::Int) => self.lane_let(m, Kind::Int, &format!("{v} & 1")),
                    (Kind::Bool, Kind::Float) => self.lane_let(m, Kind::Float, &format!("BG_MASK_I2F(BgF, {v} & 1)")),
                    (Kind::Int, Kind::Float) => self.lane_float(m, v, x),
                    // int(x): towards zero
                    (Kind::Float, Kind::Int) => {
                        self.lane_trouble(m, &format!("~(BgI)(({v} < 0x1p62) & ({v} > -0x1p62))"));
                        self.lane_let(m, Kind::Int, &format!("BG_MASK_1(BgI, {v}, x > -0x1p62 && x < 0x1p62 ? (i64)x : 0)"))
                    }
                    _ => return None,
                }
            }
            TX::Neg(x) => {
                let One(v) = self.lane(m, x)? else { return None };
                match k? {
                    Kind::Float => self.lane_let(m, Kind::Float, &format!("-{v}")),
                    Kind::Int => {
                        if !self.is_sure(e) {
                            self.lane_trouble(m, &format!("(BgI)({v} == INT64_MIN)"));
                        }
                        self.lane_let(m, Kind::Int, &format!("(BgI)-(BgU){v}"))
                    }
                    Kind::Bool => return None,
                }
            }
            TX::Not(x) if self.kind(x.ty)? == Kind::Bool => {
                let One(v) = self.lane(m, x)? else { return None };
                self.lane_let(m, Kind::Bool, &format!("~{v}"))
            }
            TX::Truthy(x) => {
                let One(v) = self.lane(m, x)? else { return None };
                if self.kind(x.ty)? == Kind::Bool { v } else { self.lane_let(m, Kind::Bool, &format!("(BgI)({v} != 0)")) }
            }
            TX::And(a, b) | TX::Or(a, b) if k? == Kind::Bool && self.kind(a.ty)? == Kind::Bool && self.kind(b.ty)? == Kind::Bool => {
                let and = matches!(e.k, TX::And(..));
                let mut x = self.lane(m, a)?;
                if calls(b) {
                    x = self.lane_keep(m, x, a.ty)?;
                }
                let One(x) = x else { return None };
                let One(y) = self.lane_if(m, &x, and, b)? else { return None };
                self.lane_let(m, Kind::Bool, &format!("{x} {} {y}", if and { "&" } else { "|" }))
            }
            TX::Cond(c, a, b) => {
                let mut c1 = self.lane(m, c)?;
                if calls(a) || calls(b) {
                    c1 = self.lane_keep(m, c1, c.ty)?;
                }
                let One(c1) = c1 else { return None };
                let mut x = self.lane_if(m, &c1, true, a)?;
                if calls(b) {
                    x = self.lane_keep(m, x, a.ty)?;
                }
                let y = self.lane_if(m, &c1, false, b)?;
                return self.lane_pick(m, &c1, &x, &y, e.ty);
            }
            TX::Cmp(op, a, b) => {
                let o = comparison(*op)?;
                let (x, y) = self.lane_two(m, a, b)?;
                self.lane_let(m, Kind::Bool, &format!("(BgI)({x} {o} {y})"))
            }
            TX::Bin(op, a, b) => {
                if *op == BinOp::Pow {
                    let One(x) = self.lane(m, a)? else { return None };
                    let two = const_val(b) == Some(2) || matches!(b.k, TX::Float(2.0));
                    let k = self.kind(a.ty).filter(|k| two && Some(*k) == self.kind(e.ty) && *k != Kind::Bool)?;
                    return Some(One(self.lane_op(m, *op, k, &x, &x, Some(2), self.is_sure(e), None, 64)?));
                }
                let (x, y) = self.lane_two(m, a, b)?;
                let ka = if self.kind(a.ty)? == self.kind(b.ty)? { self.kind(a.ty)? } else { Kind::Float };
                if ka == Kind::Bool && !matches!(op, BinOp::And | BinOp::Or | BinOp::Xor) {
                    return None;
                }
                let divisor = if ka == Kind::Int { self.span_of(b) } else { None };
                let c = const_val(b).filter(|c| ka == Kind::Int || *c != 0).or(match b.k { TX::Float(v) if v != 0.0 && *op == BinOp::Div => Some(1), _ => None });
                if *op == BinOp::Div && ka == Kind::Int && (self.bits(a) > 50 || self.bits(b) > 50) {
                    return None;
                }
                self.lane_op(m, *op, ka, &x, &y, c, self.is_sure(e), divisor, self.bits(a))?
            }
            TX::Op("abs", v) => {
                let One(x) = self.lane(m, &v[0])? else { return None };
                match k? {
                    Kind::Float => self.lane_let(m, Kind::Float, &format!("(BgF)((BgI){x} & INT64_MAX)")),
                    Kind::Int => {
                        if !self.is_sure(e) {
                            self.lane_trouble(m, &format!("(BgI)({x} == INT64_MIN)"));
                        }
                        let t = self.lane_let(m, Kind::Int, &format!("(BgI)({x} < 0)"));
                        self.lane_let(m, Kind::Int, &format!("(BgI)((BgU)({x} ^ {t}) - (BgU){t})"))
                    }
                    Kind::Bool => return None,
                }
            }
            TX::Op(n @ ("min2" | "max2"), v) if k? != Kind::Bool && self.kind(v[0].ty) == k && self.kind(v[1].ty) == k => {
                let r = self.lane_all(m, &[&v[0], &v[1]])?;
                let [One(a), One(b)] = &r[..] else { return None };
                self.lane_let(m, k?, &format!("BG_MASK_PICK(BG_WIDE_VECTORS, (BgI)({b} {} {a}), {b}, {a})", if *n == "min2" { "<" } else { ">" }))
            }
            TX::CallExtern(i, v) if k? == Kind::Float && v.len() == 1 && self.kind(v[0].ty) == Some(Kind::Float) => {
                let name = self.math_name(*i)?.to_string();
                let One(x) = self.lane(m, &v[0])? else { return None };
                match name.as_str() {
                    "sqrt" => {
                        if !self.unsigned(&v[0], &self.f.unsigned) {
                            self.lane_trouble(m, &format!("(BgI)({x} < 0)"));
                        }
                        self.lane_let(m, Kind::Float, &format!("BG_MASK_SQRT(BG_WIDE_VECTORS, {x})"))
                    }
                    "fabs" => self.lane_let(m, Kind::Float, &format!("(BgF)((BgI){x} & INT64_MAX)")),
                    // the function of the C library for one number after the other; it raises an error only for an infinite one
                    "sin" | "cos" => {
                        self.lane_trouble(m, &format!("~(BgI)(({x} < INFINITY) & ({x} > -INFINITY))"));
                        self.lane_let(m, Kind::Float, &format!("BG_MASK_1(BgF, {x}, {name}(x))"))
                    }
                    _ => return None,
                }
            }
            // an element of a list that nothing in the loop changes
            TX::Index(l, i) => {
                let TyK::List(t) = self.k(l.ty) else { return None };
                let k = k?;
                if k == Kind::Bool || !self.lane_list(m, l) || self.kind(t) != Some(k) {
                    return None;
                }
                let One(i) = self.lane(m, i)? else { return None };
                let list = self.ex(l);
                let (len, data) = self.list_parts(l, &list);
                self.lane_trouble(m, &format!("(BgI)(({i} < 0) | ({i} >= (i64){len}))"));
                self.lane_let(m, k, &format!("BG_MASK_1({}, {i}, (u64)x < (u64){len} ? {data}[x] : 0)", if k == Kind::Float { "BgF" } else { "BgI" }))
            }
            _ => return None,
        }))
    }
    /// `v`, the value of the int `e`, as a float
    fn lane_float(&mut self, m: &mut Lanes, v: String, e: &TE) -> String {
        if self.bits(e) > 50 {
            self.lane_trouble(m, &format!("(BgI)(({v} >= (1ll << 51)) | ({v} < -(1ll << 51)))"));
        }
        self.lane_let(m, Kind::Float, &format!("BG_MASK_I2F(BgF, {v})"))
    }
    /// Two operands; an int that meets a float becomes one.
    fn lane_two(&mut self, m: &mut Lanes, a: &TE, b: &TE) -> Option<(String, String)> {
        let mut v = self.lane_all(m, &[a, b])?.into_iter();
        let (Some(One(x)), Some(One(y))) = (v.next(), v.next()) else { return None };
        Some(match (self.kind(a.ty)?, self.kind(b.ty)?) {
            (j, k) if j == k => (x, y),
            (Kind::Int, Kind::Float) => (self.lane_float(m, x, a), y),
            (Kind::Float, Kind::Int) => (x, self.lane_float(m, y, b)),
            _ => return None,
        })
    }
    fn lane_read(&mut self, m: &mut Lanes, v: &Val, t: Ty) -> Option<Val> {
        match (v, self.k(t)) {
            (Many(v), TyK::Tuple(ts)) => Some(Many(v.iter().zip(ts).map(|(v, t)| self.lane_read(m, v, t)).collect::<Option<_>>()?)),
            (One(x), _) => {
                let k = self.kind(t)?;
                Some(One(self.lane_let(m, k, &format!("{x}[g_]"))))
            }
            _ => None,
        }
    }
    fn lane_pick(&mut self, m: &mut Lanes, c: &str, a: &Val, b: &Val, t: Ty) -> Option<Val> {
        match (a, b, self.k(t)) {
            (Many(a), Many(b), TyK::Tuple(ts)) => Some(Many(a.iter().zip(b).zip(ts).map(|((a, b), t)| self.lane_pick(m, c, a, b, t)).collect::<Option<_>>()?)),
            (One(a), One(b), _) => {
                let k = self.kind(t)?;
                Some(One(self.lane_let(m, k, &format!("BG_MASK_PICK(BG_WIDE_VECTORS, {c}, {a}, {b})"))))
            }
            _ => None,
        }
    }
    /// The value of `e` in the lanes where `c` is `yes`. The others may compute it, too, but nothing that happens there counts.
    fn lane_if(&mut self, m: &mut Lanes, c: &str, yes: bool, e: &TE) -> Option<Val> {
        let mut risky = false;
        each_expr(e, &mut |x| risky |= match &x.k {
            TX::Bin(op, a, _) => !(self.c.t.is_float(a.ty) && matches!(op, BinOp::Add | BinOp::Sub | BinOp::Mul)) && !matches!(op, BinOp::And | BinOp::Or | BinOp::Xor) && !self.is_sure(x),
            TX::Call(..) | TX::Block(..) | TX::Index(..) | TX::CallExtern(..) | TX::Op(..) | TX::Num(_) | TX::Neg(_) => true,
            _ => false,
        });
        if !risky {
            return self.lane(m, e);
        }
        let name = format!("m{}", self.id());
        m.array(Kind::Bool, &name);
        let now = m.at_work().map(|n| format!(" & {n}")).unwrap_or_default();
        m.line(&format!("{name}[g_] = {}{c}{now};", if yes { "" } else { "~" }));
        m.masks.push(Mask { name, what: What::If, reads: HashMap::new(), again: None });
        let set = m.set.last().unwrap().clone();
        m.set.push(set);
        let r = self.lane(m, e);
        m.set.pop();
        m.masks.pop();
        r
    }

    /// `c`: the value of `b`, if it is a constant; for a division of floats: something, if b is a constant that is not 0; `few`: the bits of `a`
    #[allow(clippy::too_many_arguments)]
    fn lane_op(&mut self, m: &mut Lanes, op: BinOp, k: Kind, a: &str, b: &str, c: Option<i128>, sure: bool, divisor: Option<(i128, i128)>, few: u32) -> Option<String> {
        use BinOp::*;
        let power = c.filter(|c| *c > 0 && c & (c - 1) == 0).map(|c| c.trailing_zeros());
        Some(match (k, op) {
            (Kind::Float, Add | Sub | Mul) => self.lane_let(m, k, &format!("{a} {} {b}", op.symbol())),
            (Kind::Float, Div) => {
                if c.is_none() {
                    self.lane_trouble(m, &format!("(BgI)({b} == 0)"));
                }
                self.lane_let(m, k, &format!("{a} / {b}"))
            }
            (Kind::Float, Pow) if c == Some(2) => {
                // too large for a float: whatever has to happen then happens in the ordinary loop
                let t = self.lane_let(m, k, &format!("{a} * {a}"));
                self.lane_trouble(m, &format!("(BgI)({t} == INFINITY)"));
                t
            }
            (Kind::Int | Kind::Bool, And | Or | Xor) => self.lane_let(m, k, &format!("{a} {} {b}", op.symbol())),
            (Kind::Int, WAdd | WSub | WMul) => self.lane_let(m, k, &format!("(BgI)((BgU){a} {} (BgU){b})", &op.symbol()[..1])),
            (Kind::Int, Add | Sub) => {
                let t = self.lane_let(m, k, &format!("(BgI)((BgU){a} {} (BgU){b})", op.symbol()));
                if !sure {
                    let sign = if op == Add { format!("({t} ^ {a}) & ({t} ^ {b})") } else { format!("({a} ^ {b}) & ({a} ^ {t})") };
                    self.lane_trouble(m, &format!("(BgI)(({sign}) < 0)"));
                }
                t
            }
            (Kind::Int, Mul | Pow) => {
                let b = match (op, c) { (Mul, _) => b, (_, Some(2)) => a, _ => return None };
                if !sure {
                    // only a lane whose numbers are small is certain to be right
                    match c.filter(|_| op == Mul) {
                        Some(c) if c != 0 && c.unsigned_abs() < 1 << 32 => {
                            let most = i64::MAX as i128 / c.abs();
                            self.lane_trouble(m, &format!("(BgI)(({a} > {most}LL) | ({a} < -{most}LL))"));
                        }
                        _ => self.lane_trouble(m, &format!("(BgI)(({a} >= (1ll << 31)) | ({a} < -(1ll << 31)) | ({b} >= (1ll << 31)) | ({b} < -(1ll << 31)))")),
                    }
                }
                self.lane_let(m, k, &format!("(BgI)((BgU){a} * (BgU){b})"))
            }
            (Kind::Int, FloorDiv) if power.is_some() => self.lane_let(m, k, &format!("BG_MASK_SAR(BgI, BgU, {a}, {})", power?)),
            (Kind::Int, Shr) if c.is_some_and(|c| (0..64).contains(&c)) => self.lane_let(m, k, &format!("BG_MASK_SAR(BgI, BgU, {a}, {})", c?)),
            (Kind::Int, Shl) if c.is_some_and(|c| (0..62).contains(&c)) => {
                if !sure {
                    let most = i64::MAX >> c?;
                    self.lane_trouble(m, &format!("(BgI)(({a} > {most}LL) | ({a} < -{most}LL))"));
                }
                self.lane_let(m, k, &format!("(BgI)((BgU){a} << {})", c?))
            }
            (Kind::Int, Mod) if power.is_some() => self.lane_let(m, k, &format!("{a} & {}LL", c? - 1)),
            // by a constant, and the number has few bits: a product of 32 bits, see small_divisor
            (Kind::Int, FloorDiv | Mod) if few <= 29 && c.is_some_and(|c| small_divisor(c).is_some()) => {
                let (c, (by, shift)) = (c?, small_divisor(c?)?);
                let add = ((1i128 << 29) + c - 1) / c;
                let y = self.lane_let(m, k, &format!("{a} + {}LL", add * c));
                let q = self.lane_let(m, k, &format!("(BgI)((BgU)BG_MASK_MULU(BG_WIDE_VECTORS, {y}, BG_MASK_ALL_I(BgI, {by}LL)) >> {shift})"));
                self.lane_let(m, k, &if op == Mod { format!("{y} - (BgI)BG_MASK_MULU(BG_WIDE_VECTORS, {q}, BG_MASK_ALL_I(BgI, {c}LL))") } else { format!("{q} - {add}LL") })
            }
            // one after the other: no processor divides vectors of integers
            (Kind::Int, FloorDiv | Mod) => {
                if divisor.is_none_or(|d| d.0 <= 0) {
                    self.lane_trouble(m, &format!("(BgI)({b} <= 0)"));
                }
                self.lane_let(m, k, &format!("BG_MASK_2(BgI, {a}, {b}, {}(x, y > 0 ? y : 1))", if op == Mod { "bg_mod_pos" } else { "bg_div_pos" }))
            }
            // the numbers have fewer than 52 bits
            (Kind::Int, Div) => {
                if divisor.is_none_or(|d| d.0 <= 0 && d.1 >= 0) {
                    self.lane_trouble(m, &format!("(BgI)({b} == 0)"));
                }
                self.lane_let(m, Kind::Float, &format!("BG_MASK_I2F(BgF, {a}) / BG_MASK_I2F(BgF, {b})"))
            }
            _ => return None,
        })
    }

    /// Writes a function into the lanes.
    fn lane_call(&mut self, m: &mut Lanes, i: InstId, args: &[TE]) -> Option<Val> {
        let x = &self.c.insts[i as usize];
        if m.calls.len() >= DEEP || m.calls.iter().any(|c| c.0 == i) || i == self.f.inst || x.is_gen || x.item.is_some() || self.quiet.contains(&i) || self.f.card {
            return None;
        }
        let (ret, params, locals) = (x.ret, x.body.params.clone(), x.body.locals.clone());
        if locals.iter().any(|l| l.store != Store::Plain || l.flag) || params.len() != args.len() {
            return None;
        }
        // SAFETY: see `body_of`
        let stmts = unsafe { &*self.body_of(i)? };
        let mut sets = HashSet::new();
        ranges::assigned(stmts, &mut |l| { sets.insert(l); });
        // the arguments: one value for all, if possible
        let mut one: Vec<(LocalId, String)> = vec![];
        let mut many: Vec<(LocalId, Val, Ty)> = vec![];
        for (p, a) in params.iter().zip(args) {
            let object = self.lane_object(m, a);
            let single = if sets.contains(p) { None } else if object { Some(self.ex(a)) } else { self.lane_one(m, a) };
            match single {
                Some(x) => {
                    let u = format!("lu_{}", self.id());
                    m.close();
                    let ct = self.cty(a.ty);
                    // a place in front of everything, because the results are used behind the block of this call
                    writeln!(m.decls, "{ct} {u} = {};", self.zero(a.ty)).unwrap();
                    writeln!(m.o, "{u} = {x};").unwrap();
                    one.push((*p, u));
                }
                None => {
                    let v = self.lane(m, a)?;
                    many.push((*p, self.lane_keep(m, v, a.ty)?, a.ty));
                }
            }
        }
        let result = self.names(m, ret, "R")?;
        let f = Fun { inst: i, locals, whole: Some(stmts), names: one.iter().cloned().collect(), laned: self.f.laned.clone(), ..Fun::default() };
        let saved = std::mem::replace(&mut self.f, f);
        let outer = (std::mem::take(&mut m.vars), std::mem::take(&mut m.same), std::mem::take(&mut m.reads));
        m.set.push(HashSet::new());
        m.same = one.iter().map(|x| x.0).collect();
        m.calls.push((i, Some(result.clone()), false));
        let mask = format!("lf_{}", self.id());
        m.array(Kind::Bool, &mask);
        let now = m.at_work().unwrap_or_else(|| "~(BgI){0}".into());
        m.line(&format!("{mask}[g_] = {now};"));
        m.masks.push(Mask { name: mask, what: What::Func, reads: HashMap::new(), again: None });
        let done = self.lane_body(m, i, stmts, &params, &sets, many);
        m.set.pop();
        m.masks.pop();
        m.calls.pop();
        (m.vars, m.same, m.reads) = outer;
        self.f = saved;
        done?;
        self.lane_read(m, &result, ret)
    }
    fn lane_body(&mut self, m: &mut Lanes, i: InstId, stmts: &[TS], params: &[LocalId], sets: &HashSet<LocalId>, many: Vec<(LocalId, Val, Ty)>) -> Option<()> {
        stmts::range_facts(&mut self.f.locals, params, stmts);
        self.f.facts = self.facts_of(i);
        count(stmts, None, &mut m.reads);
        for l in sorted(sets) {
            let v = self.names(m, self.f.locals[l as usize].ty, &format!("L{l}"))?;
            m.vars.insert(l, v);
        }
        for (p, v, t) in many {
            if !m.vars.contains_key(&p) {
                let to = self.names(m, t, &format!("L{p}"))?;
                m.vars.insert(p, to);
            }
            let to = m.vars[&p].clone();
            self.lane_store(m, &to, &v, false)?;
        }
        self.lane_block(m, stmts)
    }
}

/// `x / c` for 0 <= x < 2**31 is `x * m >> s`, with a product of two numbers of 32 bits, which vectors have (unlike the upper half of a product of 64
/// bits, which other numbers need). m is 2**s / c rounded up, and s = 31 + l with 2**(l - 1) < c < 2**l. Then m * c is above 2**s by less than c < 2**l, so
/// that the product is too large by less than x * 2**l / 2**s / c < 1 / c: that does not reach the next whole number.
pub fn small_divisor(c: i128) -> Option<(u64, u32)> {
    if !(3..1 << 29).contains(&c) || c & (c - 1) == 0 {
        return None;
    }
    let s = 31 + 128 - c.leading_zeros();
    Some((((1i128 << s) / c + 1) as u64, s))
}

fn comparison(op: CmpOp) -> Option<&'static str> {
    Some(match op {
        CmpOp::Eq => "==",
        CmpOp::Ne => "!=",
        CmpOp::Lt => "<",
        CmpOp::Le => "<=",
        CmpOp::Gt => ">",
        CmpOp::Ge => ">=",
        _ => return None,
    })
}

/// Is every variable of `own` set in each round before it is read? `known` holds those that are set for certain. A round that ends early must
/// have set those of `outs` that somebody reads after the loop (`late`).
fn fresh(b: &[TS], own: &HashSet<LocalId>, known: &mut HashSet<LocalId>, outs: &[LocalId], late: &dyn Fn(LocalId) -> bool) -> bool {
    fn expr(e: &TE, own: &HashSet<LocalId>, known: &mut HashSet<LocalId>, outs: &[LocalId], late: &dyn Fn(LocalId) -> bool) -> bool {
        match &e.k {
            TX::Local(l) => !own.contains(l) || known.contains(l),
            // what stands on the right side may not be computed
            TX::And(a, b) | TX::Or(a, b) => expr(a, own, known, outs, late) && expr(b, own, &mut known.clone(), outs, late),
            TX::Cond(c, a, b) => expr(c, own, known, outs, late) && expr(a, own, &mut known.clone(), outs, late) && expr(b, own, &mut known.clone(), outs, late),
            TX::Block(b, r) => fresh(b, own, known, outs, late) && expr(r, own, known, outs, late),
            _ => {
                let mut ok = true;
                stmts::walk_expr(e, &mut |x| ok = ok && expr(x, own, known, outs, late), &mut |_| {});
                ok
            }
        }
    }
    for s in b {
        let ok = match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, e) => {
                let ok = expr(e, own, known, outs, late);
                known.insert(*l);
                ok
            }
            SX::Set(p, e) | SX::Aug(p, _, e) => expr(p, own, known, outs, late) && expr(e, own, known, outs, late),
            SX::Expr(e) => expr(e, own, known, outs, late),
            SX::If(c, x, y) => {
                let (mut k1, mut k2);
                let ok = expr(c, own, known, outs, late) && {
                    (k1, k2) = (known.clone(), known.clone());
                    let ok = fresh(x, own, &mut k1, outs, late) && fresh(y, own, &mut k2, outs, late);
                    if ok {
                        *known = &k1 & &k2;
                    }
                    ok
                };
                ok
            }
            SX::While(c, x, y) => expr(c, own, known, outs, late) && fresh(x, own, &mut known.clone(), &[], late) && y.is_empty(),
            SX::For(src, x, y) => {
                let mut inner = known.clone();
                let ok = src.iter().all(|s| s.e.iter().all(|e| expr(e, own, known, outs, late)));
                src.iter().for_each(|s| inner.extend(&s.vars));
                ok && fresh(x, own, &mut inner, &[], late) && y.is_empty()
            }
            SX::Block(x) => fresh(x, own, known, outs, late),
            SX::Break | SX::Raise(_) | SX::Return(_) | SX::Continue => {
                if matches!(s.k, SX::Continue) && outs.iter().any(|l| late(*l)) {
                    return false;
                }
                // nothing after it is reached
                known.extend(own);
                return true;
            }
            _ => false,
        };
        if !ok {
            return false;
        }
    }
    true
}
