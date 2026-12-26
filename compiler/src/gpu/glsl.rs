//! Writes a kernel as GLSL 4.50. Whole numbers get the machine type that their range needs. A check never makes the card branch: it notes the number
//! of the place in a register, and the access goes to a harmless element.
use super::analyse::{at, exact, range, short, within, Iv, Plan, ROUNDS};
use super::kir::{Source, *};
use super::team::{self, Team};
use crate::ast::{BinOp, CmpOp};
use crate::diag::*;
use std::collections::{BTreeSet, HashMap, HashSet};
use std::fmt::Write;
use std::rc::Rc;
#[path = "again.rs"]
mod again;
pub use again::firm;
#[path = "pair.rs"]
mod pair;
#[path = "rows.rs"]
mod rows;

/// Types of the card
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum M {
    B,
    I,
    U,
    L,
    UL,
    F,
    D,
}
use M::*;
impl M {
    pub fn name(self) -> &'static str {
        match self { B => "bool", I => "int", U => "uint", L => "int64_t", UL => "uint64_t", F => "float", D => "double" }
    }
    fn range(self) -> Iv {
        match self {
            I => (i32::MIN as i128, i32::MAX as i128),
            U => (0, u32::MAX as i128),
            UL => (0, u64::MAX as i128),
            _ => (i64::MIN as i128, i64::MAX as i128),
        }
    }
    fn long(self) -> bool {
        matches!(self, L | UL)
    }
}
/// The smallest type that holds all these numbers
fn of_range(v: &[Iv]) -> Option<M> {
    [I, U, L, UL].into_iter().find(|m| v.iter().all(|r| within(*r, m.range())))
}

/// What the text needs from the driver
#[derive(Clone, Copy, Default, Debug)]
pub struct Needs {
    pub long: bool,
    pub double: bool,
    pub long_atomic: bool,
}
pub struct Shader {
    pub text: String,
    /// Places where something can go wrong; number n in the shader is entry n - 1
    pub sites: Vec<(Fault, Span)>,
    pub needs: Needs,
    /// The iterations are counted through, row by row; otherwise a group is a square of the picture
    pub flat: bool,
    /// Lists that the shader also sees as numbers of 64 bits
    pub views: Vec<usize>,
    /// Every iteration has a block of threads for itself (team.rs); or blocks collect what they add to lists
    pub team: bool,
    pub collects: bool,
    /// Bytes of memory that the threads of a block share
    pub room: u32,
}

struct Gen<'a> {
    k: &'a Kernel,
    p: &'a Plan,
    sites: Vec<(Fault, Span)>,
    helpers: BTreeSet<&'static str>,
    needs: Needs,
    out: String,
    /// Lists of constants
    tables: String,
    /// Depth of the loops around the current statement
    loops: u32,
    slow: Option<Error>,
    /// Element numbers that a variable holds already, by the address of the place; for places that are written also a variable that is false when
    /// the index was wrong
    places: Vec<HashMap<usize, (String, Option<String>)>>,
    /// `a[i] = x`, not `a[i] += x`: is the place of such a statement prepared, and is its index tested now?
    plain_store: bool,
    storing: bool,
    n: u32,
    /// A comparison of this variable with the end of its loop is written like this
    lower_limit: Option<(Reg, E, String)>,
    rounds: bool,
    /// Lists that are also seen as signed or as 64-bit numbers
    views: BTreeSet<(usize, &'static str)>,
    /// Blocks of threads that share the inner loops, see team.rs. `inside`: of such a loop, with its variable; `dirty`: the other threads do not see yet what one has written
    team: Option<Team>,
    inside: Option<Reg>,
    dirty: bool,
    /// What the loops of the block have read and written since its threads met last
    since: team::Touch,
    /// Declarations of memory that a block shares
    shared: String,
    /// Lists that every block adds to in its own memory first, when they are short: operation, type
    collects: std::collections::BTreeMap<usize, (BinOp, M)>,
    /// The name of a condition: what follows only counts where it is true. Nothing is jumped over; what is read has the condition itself
    mask: Option<String>,
    /// ... for these variables; the others may go on with numbers that nobody looks at. None: for all
    masked: Option<HashSet<Reg>>,
    /// So many times a place where something can go wrong was asked for
    asked: u32,
    /// Inside of the quick copy of an inner loop: its variable and the places that were tested before it, by address and dimension; see `quick`
    quick: Option<HashSet<(usize, usize)>>,
    /// The text is for ptx.rs, which knows numbers of every size in memory: y.8_0, y.16_0, i0, f0, d0, q0, l0 are the buffer b0 seen as such numbers
    ptx: bool,
    /// A thread calculates RUN rows of its column, so that they share what they read (ptx only)
    run: bool,
    /// Numbers that are in a register already, by the address of the place and the number in the element (rows.rs)
    have: HashMap<(usize, usize), String>,
    /// The iteration for two items at once (pair.rs)
    both: Option<(String, String, String, String)>,
}
/// So many neighbours has a thread then
const RUN: u32 = 8;

/// A place that is tested once for a whole loop: its address, the dimension, the list, the place, and what is added to the variable of the loop (true: taken away)
type Quick = (usize, usize, usize, Rc<Place>, Vec<(E, bool)>);

/// ptx, run: for ptx.rs, then with neighbours that share what they read. run alone: blocks of threads for OpenGL (blocks.rs), when the loop has such
/// Merges the parts of `binding =` numbers: lists first, then other views of them, then the two of the runtime
pub fn write(k: &Kernel, p: &Plan, ptx: bool, run: bool) -> Res<Shader> {
    let own = if ptx { rows::apart(k, p) } else { None };
    let k = own.as_ref().unwrap_or(k);
    let two = if ptx && run { pair::find(k, p) } else { None };
    let mut g = Gen {
        k, p, sites: vec![], helpers: BTreeSet::new(), needs: Needs::default(), out: String::new(), tables: String::new(), loops: 0, slow: None, places: vec![HashMap::new()], plain_store: false, storing: false, n: 0, lower_limit: None, rounds: false, views: BTreeSet::new(), ptx, run, team: if ptx { team::find(k, p) } else if run { team::find(k, p).filter(|t| super::blocks::possible(k, t)) } else { None }, inside: None, since: Default::default(), mask: None, masked: None, asked: 0, quick: None, dirty: false, shared: String::new(), collects: Default::default(), have: HashMap::new(), both: None,
    };
    g.find_collects();
    g.rounds = !k.opt.brief && g.many_rounds(&k.body, 1);
    let body = g.body();
    if let Some((k2, p2, loops)) = two.as_ref().filter(|_| g.team.is_none() && g.collects.is_empty()) {
        let sites = g.sites.len();
        (g.k, g.p) = (k2, p2);
        let (second, two) = pair::names(k2);
        let long: Vec<String> = loops.iter().map(|(lo, hi)| format!("{} - {} >= 64L", g.as_(hi, L), g.as_(lo, L))).collect();
        g.both = Some((format!("{} {}", g.reg_type(second).name(), g.reg(second)), g.reg(two), g.body(), long.join(" || ")));
        (g.k, g.p) = (k, p);
        if g.sites.len() != sites { g.sites.truncate(sites); g.both = None; } // (the numbers of the places are those of the ordinary text)
    }
    if let Some(e) = g.slow.take() {
        return Err(e);
    }
    let mut text = if k.stage == Stage::Loop { g.whole(body) } else { g.picture(body) };
    if !ptx && (g.team.is_some() || !g.collects.is_empty()) { text = super::blocks::finish(&text, &(0..k.bufs.len()).filter(|b| p.reads[*b] && p.writes[*b]).collect::<Vec<_>>()); }
    let room = super::blocks::room(&text);
    Ok(Shader { text, sites: g.sites, needs: g.needs, flat: flat(k), views: g.views.iter().map(|v| v.0).collect(), team: g.team.is_some(), collects: !g.collects.is_empty(), room })
}

/// The type of the card that a number in memory becomes
fn sized(t: KT) -> M {
    match t { KT::F32 => F, KT::F64 => D, KT::Bool => U, KT::Int(k) => match (k.bits(), k.signed()) { (64, true) => L, (64, _) => UL, (32, false) => U, _ => I } }
}

/// Longer lists are changed directly, by atomic operations.
const COLLECT: u32 = 1024;
/// So many rounds go by without a look at the clock.
const CHUNK: i128 = 65536;

fn loops_inside(s: &KS) -> bool {
    match s {
        KS::For { .. } | KS::While(..) => true,
        KS::If(_, x, y) => x.iter().chain(y).any(loops_inside),
        _ => false,
    }
}
/// `break` of the loop itself
fn leaves(s: &KS) -> bool {
    match s {
        KS::Break => true,
        KS::If(_, x, y) => x.iter().chain(y).any(leaves),
        _ => false,
    }
}
/// A loop `while n < limit and ...:` (or `<=`: true) whose body adds 1 to n exactly once in every round, and does not change the limit
fn counted(c: &E, body: &[KS]) -> Option<(Reg, E, bool)> {
    fn find(c: &E, out: &mut Vec<(Reg, E, bool)>) {
        match &c.k {
            KX::And(a, b) => {
                find(a, out);
                find(b, out);
            }
            KX::Cmp(op @ (CmpOp::Lt | CmpOp::Le), a, b) if b.t.is_int() => if let KX::Reg(r) = &a.k {
                out.push((*r, b.clone(), *op == CmpOp::Le));
            },
            _ => {}
        }
    }
    fn skips(s: &KS) -> bool {
        match s {
            KS::Continue => true,
            KS::If(_, x, y) => x.iter().chain(y).any(skips),
            _ => false,
        }
    }
    let mut found = vec![];
    find(c, &mut found);
    let (r, limit, same) = found.first()?.clone();
    if found.iter().any(|f| f.0 == r && !Rc::ptr_eq(&f.1, &limit)) || body.iter().any(skips) || body.iter().any(leaves) {
        return None;
    }
    let mut sets: HashMap<Reg, u32> = HashMap::new();
    walk(body, &mut |s| if let KS::Set(q, _) | KS::Fetch(q, ..) | KS::For { var: q, .. } = s {
        *sets.entry(*q).or_insert(0) += 1;
    }, &mut |_| {});
    let one = body.iter().any(|s| matches!(s, KS::Set(q, e) if *q == r && matches!(&e.k, KX::Bin(BinOp::Add, a, b) if matches!(a.k, KX::Reg(x) if x == r) && b.as_int() == Some(1))));
    let mut fixed = true;
    limit.deep(&mut |x| fixed &= match &x.k {
        KX::Reg(q) => !sets.contains_key(q),
        KX::Load(..) | KX::Elem(..) => false,
        _ => true,
    });
    (one && fixed && sets.get(&r) == Some(&1)).then_some((r, limit, same))
}

/// Groups of iterations that follow one another in memory are the best for reading and writing. When every iteration takes its own time, as in a
/// mandelbrot, squares of the picture are: neighbours are alike.
fn flat(k: &Kernel) -> bool {
    let mut uneven = false;
    walk(&k.body, &mut |s| uneven |= matches!(s, KS::While(..) | KS::Break), &mut |_| {});
    k.axes.len() < 2 || !k.sums.is_empty() || !uneven
}

fn int_text(v: i128, m: M) -> String {
    match m {
        I if v == i32::MIN as i128 => "(-2147483647 - 1)".into(),
        I if v < 0 => format!("({v})"),
        I => format!("{v}"),
        U => format!("{v}u"),
        L if v == i64::MIN as i128 => "(-9223372036854775807L - 1L)".into(),
        L if v < 0 => format!("({v}L)"),
        L => format!("{v}L"),
        UL => format!("{v}UL"),
        _ => format!("{v}"),
    }
}
fn float_text(v: f64, m: M) -> String {
    if m == F {
        let x = v as f32;
        return if x.is_nan() { "uintBitsToFloat(0x7FC00000u)".into() } else if x.is_infinite() { format!("uintBitsToFloat({}u)", x.to_bits()) } else if x < 0.0 || x.to_bits() >> 31 == 1 { format!("({x:?})") } else { format!("{x:?}") };
    }
    if !v.is_finite() {
        let b = v.to_bits();
        return format!("packDouble2x32(uvec2({}u, {}u))", b as u32, (b >> 32) as u32);
    }
    if v < 0.0 { format!("({v:?}lf)") } else { format!("{v:?}lf") }
}
fn conv(s: &str, from: M, to: M) -> String {
    if from == to { s.to_string() } else { format!("{}({s})", to.name()) }
}

impl Gen<'_> {
    pub fn iv(&self, e: &KE) -> Iv {
        range(e, &self.p.regs, self.p.wide).unwrap_or((0, 0))
    }
    /// The type in which an expression is calculated
    fn m(&self, e: &KE) -> M {
        match e.t {
            KT::Bool => B,
            KT::F32 => F,
            KT::F64 => D,
            KT::Int(_) => of_range(&[self.iv(e)]).unwrap_or(L),
        }
    }
    fn reg_type(&self, r: Reg) -> M {
        match self.k.regs[r].t {
            KT::Bool => B,
            KT::F32 => F,
            KT::F64 => D,
            t => of_range(&[self.p.regs[r].unwrap_or((0, 0))]).unwrap_or(if t.range().0 < 0 { L } else { UL }),
        }
    }
    fn reg(&self, r: Reg) -> String {
        let n: String = self.k.regs[r].name.chars().map(|c| if c.is_ascii_alphanumeric() { c } else { '_' }).collect();
        let n = n.trim_matches('_');
        let n = if n.is_empty() || n.starts_with("gl") || n.as_bytes()[0].is_ascii_digit() || n.contains("__") { "v" } else { n };
        if self.k.stage != Stage::Loop {
            return format!("{n}_{r}_"); // attributes and uniforms never end like this
        }
        format!("{n}_{r}")
    }
    fn site(&mut self, f: Fault, sp: Span) -> String {
        self.asked += 1;
        let n = match self.sites.iter().position(|s| s.0 == f && s.1 == sp) {
            Some(n) => n,
            None => {
                self.sites.push((f, sp));
                self.sites.len() - 1
            }
        };
        format!("{}u", n + 1)
    }
    fn help(&mut self, n: &'static str) -> &'static str {
        self.helpers.insert(n);
        n
    }
    fn kind(&mut self, m: M) -> M {
        self.needs.long |= m.long();
        self.needs.double |= m == D;
        m
    }
    /// A calculation with 64-bit floats
    fn heavy(&mut self, sp: Span) {
        self.needs.double = true;
        if self.loops > 0 && !self.k.opt.f64 && self.slow.is_none() {
            self.slow = Some(Error::new(sp, "this calculates with float (64 bits) in an inner loop, which the graphics card does about 30 times slower than with f32")
                .hint("convert to f32 first: f32(i) / f32(n), gpu.sin(x) for an f32 x (a variable that starts as 0.0 takes the type by itself); or allow it with @gpu(f64=True)").note("the parallel loop is here", self.k.sp));
        }
    }

    // ---------------------------------------------------------------- expressions

    fn ex(&mut self, e: &E) -> (String, M) {
        let m = self.m(e);
        self.kind(m);
        let sp = e.sp;
        let s = match &e.k {
            KX::Int(v) => int_text(*v, m),
            KX::Float(v) => float_text(*v, m),
            KX::Bool(b) => b.to_string(),
            KX::Reg(r) => {
                let t = self.reg_type(*r);
                return (self.reg(*r), t);
            }
            KX::Word(w) => return self.word(*w, e.t),
            KX::Len(b) => return (format!("len{b}"), U),
            KX::Bin(op, a, b) => return self.bin(*op, e, a, b),
            KX::Cmp(op, a, b) => match &self.lower_limit {
                Some((r, limit, text)) if Rc::ptr_eq(b, limit) && matches!((op, &a.k), (CmpOp::Lt | CmpOp::Le, KX::Reg(q)) if q == r) => text.clone(),
                _ => self.cmp(*op, a, b),
            },
            KX::Not(a) => format!("(!{})", self.ex(a).0),
            KX::And(a, b) => format!("({} && {})", self.ex(a).0, self.ex(b).0),
            KX::Or(a, b) => format!("({} || {})", self.ex(a).0, self.ex(b).0),
            KX::Neg(a) => {
                if e.t.is_float() {
                    if m == D {
                        self.heavy(sp);
                    }
                    return (format!("(-{})", self.ex(a).0), m);
                }
                let x = self.iv(a);
                let zero = int(0, e.t, sp);
                return self.whole_op(BinOp::Sub, e, &zero, a, (0, 0), x);
            }
            KX::Inv(a) => match e.t.range() {
                (0, hi) if hi < 1 << 32 => {
                    let x = self.as_(a, U);
                    return (conv(&format!("(~{x} & {hi}u)"), U, m), m);
                }
                _ => format!("(~{})", self.as_(a, m)),
            },
            KX::Sel(c, a, b) => {
                let c = self.ex(c).0;
                let (a, b) = (self.as_(a, m), self.as_(b, m));
                format!("({c} ? {a} : {b})")
            }
            KX::Num(a) => return self.convert(e, a),
            KX::Fun(f, v) => return self.fun(f, v, e),
            KX::Load(b, p, leaf) => return self.load(*b, p, *leaf),
            KX::Elem(r, i) => {
                let t = self.reg_type(*r);
                let i = self.local_index(*r, i);
                return (format!("{}[{i}]", self.reg(*r)), t);
            }
        };
        (s, m)
    }
    /// The value in this type; the program knows that it fits
    fn as_(&mut self, e: &E, m: M) -> String {
        if let (KX::Int(v), true) = (&e.k, matches!(m, I | U | L | UL)) {
            if within((*v, *v), m.range()) {
                self.kind(m);
                return int_text(*v, m);
            }
        }
        if matches!(m, I | U) && e.t.is_int() {
            return self.low(e, m);
        }
        let (s, from) = self.ex(e);
        self.kind(m);
        conv(&s, from, m)
    }
    /// The lower 32 bits. Sums and products need only those of their operands, however large they are in between.
    fn low(&mut self, e: &E, m: M) -> String {
        if !self.m(e).long() {
            let (s, from) = self.ex(e);
            return conv(&s, from, m);
        }
        if let KX::Bin(op @ (BinOp::Add | BinOp::Sub | BinOp::Mul), a, b) = &e.k {
            let fits = exact(*op, self.iv(a), self.iv(b)).is_some_and(|r| within(r, e.t.range()));
            if fits {
                let (a, b) = (self.low(a, U), self.low(b, U));
                return conv(&format!("({a} {} {b})", op.symbol()), U, m);
            }
        }
        if let KX::Num(a) = &e.k {
            if a.t.is_int() && within(self.iv(a), e.t.range()) {
                return self.low(a, m);
            }
        }
        if let KX::Load(b, p, leaf) = &e.k {
            if self.k.bufs[*b].leaves[*leaf].t.size() == 8 && self.k.bufs[*b].size % 8 == 0 && !self.have.contains_key(&(at(p), *leaf)) {
                let w = self.word_index(*b, p, *leaf);
                return conv(&format!("b{b}[{w}]"), U, m);
            }
        }
        let (s, from) = self.ex(e);
        conv(&s, from, m)
    }

    fn word(&mut self, w: usize, t: KT) -> (String, M) {
        if let Source::Text(s) = &self.k.words[w].from {
            return (s.clone(), match t { KT::Bool => B, KT::F32 | KT::F64 => F, U32 => U, _ => I });
        }
        let at = self.word_at(w);
        match t {
            KT::Bool => (format!("(w_[{at}] != 0u)"), B),
            KT::F32 => (format!("uintBitsToFloat(w_[{at}])"), F),
            KT::F64 => {
                self.kind(D);
                (format!("packDouble2x32(uvec2(w_[{at}], w_[{}]))", at + 1), D)
            }
            KT::Int(k) if k.bits() == 64 => {
                if !self.p.wide && k.signed() {
                    return (format!("int(w_[{at}])"), I);
                }
                let m = self.kind(if k.signed() { L } else { UL });
                let whole = format!("packUint2x32(uvec2(w_[{at}], w_[{}]))", at + 1);
                (if m == L { format!("int64_t({whole})") } else { whole }, m)
            }
            KT::Int(k) if k.signed() || k.bits() < 32 => (format!("int(w_[{at}])"), I),
            _ => (format!("w_[{at}]"), U),
        }
    }
    fn word_at(&self, w: usize) -> u32 {
        head(self.k) + self.k.words[..w].iter().map(|x| if x.t.size() == 8 { 2 } else { 1 }).sum::<u32>()
    }

    fn cmp(&mut self, op: CmpOp, a: &E, b: &E) -> String {
        let o = op.symbol();
        if a.t == KT::Bool && b.t == KT::Bool {
            return format!("({} {o} {})", self.ex(a).0, self.ex(b).0);
        }
        let m = match (a.t.is_float(), b.t.is_float()) {
            (false, false) => match of_range(&[self.iv(a), self.iv(b)]) {
                Some(m) => m,
                None => {
                    // an int and a u64: a negative number is smaller than all others
                    let (x, y) = (self.as_(a, L), self.as_(b, UL));
                    let (first, flip) = if a.t.range().0 < 0 { (x, false) } else { (self.as_(b, L), true) };
                    let other = if flip { self.as_(a, UL) } else { y };
                    let o = if flip { op.flip().symbol() } else { o };
                    let neg = match if flip { op.flip() } else { op } { CmpOp::Lt | CmpOp::Le | CmpOp::Ne => "true", _ => "false" };
                    return format!("({first} < 0L ? {neg} : uint64_t({first}) {o} {other})");
                }
            },
            _ if a.t == KT::F64 || b.t == KT::F64 => D,
            _ => {
                // a whole number and an f32: exact up to 2^24
                let near = |g: &Self, e: &E| e.t.is_float() || within(g.iv(e), (-(1 << 24), 1 << 24));
                if near(self, a) && near(self, b) { F } else { D }
            }
        };
        if m == D {
            self.heavy(if a.t == KT::F64 { a.sp } else { b.sp });
        }
        if m.long() && matches!(op, CmpOp::Eq | CmpOp::Ne) {
            let f = self.help(if m == L { "eqL" } else { "eqUL" });
            return format!("{}{f}({}, {})", if op == CmpOp::Ne { "!" } else { "" }, self.as_(a, m), self.as_(b, m));
        }
        format!("({} {o} {})", self.as_(a, m), self.as_(b, m))
    }

    fn bin(&mut self, op: BinOp, e: &E, a: &E, b: &E) -> (String, M) {
        let sp = e.sp;
        match e.t {
            KT::Bool => {
                let (x, y) = (self.ex(a).0, self.ex(b).0);
                // both sides are calculated
                (match op {
                    BinOp::And | BinOp::Min => format!("({x} && {y})"),
                    BinOp::Or | BinOp::Max => format!("({x} || {y})"),
                    _ => format!("({x} != {y})"),
                }, B)
            }
            KT::Int(_) => {
                let (x, y) = (self.iv(a), self.iv(b));
                self.whole_op(op, e, a, b, x, y)
            }
            t => {
                let m = if t == KT::F32 { F } else { D };
                if m == D {
                    self.heavy(sp);
                }
                (self.float_op(op, m, a, b, sp), m)
            }
        }
    }
    fn float_op(&mut self, op: BinOp, m: M, a: &E, b: &E, sp: Span) -> String {
        let konst = if let KX::Float(v) = b.k { Some(v) } else { None };
        let (x, y) = (self.as_(a, m), self.as_(b, m));
        let f = m == F;
        match op {
            BinOp::Add => format!("({x} + {y})"),
            BinOp::Sub => format!("({x} - {y})"),
            BinOp::Mul => format!("({x} * {y})"),
            BinOp::Min => format!("min({x}, {y})"),
            BinOp::Max => format!("max({x}, {y})"),
            BinOp::Div if konst.is_some_and(|v| v != 0.0) || self.nonzero(b) => format!("({x} / {y})"),
            BinOp::Div => {
                let s = self.site(Fault::ZeroDivision(if self.k.whole.contains(&sp) { "division by zero" } else { "float division by zero" }), sp);
                format!("{}({x}, {y}, {s})", self.help(if f { "divF" } else { "divD" }))
            }
            BinOp::FloorDiv | BinOp::Mod => {
                let s = self.site(Fault::ZeroDivision(if op == BinOp::Mod { "float modulo" } else { "float floor division by zero" }), sp);
                self.help(if f { "modF" } else { "modD" });
                format!("{}({x}, {y}, {s})", self.help(match (op, f) { (BinOp::Mod, true) => "modF", (BinOp::Mod, _) => "modD", (_, true) => "floorF", _ => "floorD" }))
            }
            BinOp::Pow => match konst {
                Some(2.0) => format!("{}({x})", self.help(if f { "squareF" } else { "squareD" })),
                Some(1.0) => x,
                Some(0.5) if f => {
                    let s = self.site(Fault::Domain("a negative number cannot be raised to a fractional power"), sp);
                    format!("{}({x}, {s})", self.help("sqrtF"))
                }
                Some(v) if v.fract() == 0.0 && v.abs() <= 64.0 => {
                    let p = format!("{}({x}, {}u)", self.help(if f { "powerF" } else { "powerD" }), v.abs() as u32);
                    if v > 0.0 { return p; }
                    let s = self.site(Fault::ZeroDivision("0.0 cannot be raised to a negative power"), sp);
                    format!("{}(1.0, {p}, {s})", self.help(if f { "divF" } else { "divD" }))
                }
                _ => {
                    let (s, t) = (self.site(Fault::ZeroDivision("0.0 cannot be raised to a negative power"), sp), self.site(Fault::Domain("a negative number cannot be raised to a fractional power"), sp));
                    if !f {
                        self.help("powD");
                        self.help("logD");
                        self.help("expD");
                    }
                    format!("{}({x}, {y}, {s}, {t})", self.help(if f { "raiseF" } else { "raiseD" }))
                }
            },
            _ => unreachable!("float operator {}", op.symbol()),
        }
    }
    /// Certainly not zero: something that is never negative plus a positive constant, and the like
    fn nonzero(&self, e: &E) -> bool {
        self.floor_of(e) > 1e-30
    }
    /// A lower bound of an f32, or minus infinity
    fn floor_of(&self, e: &E) -> f64 {
        let no = f64::NEG_INFINITY;
        match &e.k {
            KX::Float(v) => *v,
            KX::Num(x) if x.t.is_int() => self.iv(x).0 as f64,
            KX::Bin(BinOp::Add, a, b) => self.floor_of(a) + self.floor_of(b),
            KX::Bin(BinOp::Mul, a, b) => {
                if let (KX::Reg(x), KX::Reg(y)) = (&a.k, &b.k) {
                    if x == y {
                        return 0.0;
                    }
                }
                let (x, y) = (self.floor_of(a), self.floor_of(b));
                if x >= 0.0 && y >= 0.0 { x * y * 0.999 } else { no }
            }
            KX::Bin(BinOp::Pow, _, b) if matches!(b.k, KX::Float(v) if v == 2.0 || v == 4.0) => 0.0,
            KX::Reg(r) => self.def(*r).map_or(no, |d| self.floor_of(&d)),
            KX::Fun("sqrt" | "sqrt!", v) => self.floor_of(&v[0]).max(0.0).sqrt() * 0.999,
            KX::Fun("fabs", _) => 0.0,
            KX::Fun("max", v) => self.floor_of(&v[0]).max(self.floor_of(&v[1])),
            KX::Fun("min", v) => self.floor_of(&v[0]).min(self.floor_of(&v[1])),
            _ => no,
        }
    }
    /// The value of a variable that is assigned once
    fn def(&self, r: Reg) -> Option<E> {
        if !self.k.regs[r].single {
            return None;
        }
        let mut out = None;
        walk(&self.k.body, &mut |s| if let KS::Set(q, e) = s {
            if *q == r {
                out = Some(e.clone());
            }
        }, &mut |_| {});
        out
    }

    /// Whole numbers: exact, or an error is noted
    fn whole_op(&mut self, op: BinOp, e: &E, a: &E, b: &E, x: Iv, y: Iv) -> (String, M) {
        let (sp, full) = (e.sp, e.t.range());
        let KT::Int(ik) = e.t else { unreachable!("a whole number") };
        let ex = exact(op, x, y);
        let fits = ex.is_some_and(|r| within(r, full));
        let res = self.m(e);
        self.kind(res);
        let sym = match op { BinOp::WAdd => "+", BinOp::WSub => "-", BinOp::WMul => "*", _ => op.symbol() };
        match op {
            BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::WAdd | BinOp::WSub | BinOp::WMul => {
                if fits {
                    let r = ex.unwrap();
                    if let Some(m) = of_range(&[r]).filter(|m| !m.long()) {
                        if within(x, m.range()) && within(y, m.range()) {
                            return (format!("({} {sym} {})", self.as_(a, m), self.as_(b, m)), m);
                        }
                        // correct as long as the result fits, whatever the operands are; not with `int`, where the driver counts on no overflow
                        return (conv(&format!("({} {sym} {})", self.low(a, U), self.low(b, U)), U, m), m);
                    }
                    let m = of_range(&[r, x, y]).unwrap_or(L);
                    return (format!("({} {sym} {})", self.as_(a, m), self.as_(b, m)), m);
                }
                if matches!(op, BinOp::WAdd | BinOp::WSub | BinOp::WMul) {
                    return self.wrapped(e, ik.bits(), ik.signed(), |g, m| format!("({} {sym} {})", g.bits(a, m), g.bits(b, m)));
                }
                let s = self.site(Fault::Overflow, sp);
                // numbers of up to 32 bits are tested with 32 bits: quicker, and there are cards that have no others
                let m = if within(full, I.range()) { I } else { U };
                if within(full, m.range()) && within(x, m.range()) && within(y, m.range()) {
                    let (p, q) = (self.as_(a, m), self.as_(b, m));
                    let v = if ex.is_some_and(|r| within(r, m.range())) {
                        format!("({p} {sym} {q})")
                    } else {
                        let f = match (op, m) {
                            (BinOp::Add, I) => "addI", (BinOp::Sub, I) => "subI", (BinOp::Mul, I) => "mulI",
                            (BinOp::Add, _) => "addU", (BinOp::Sub, _) => "subU", _ => "mulU",
                        };
                        format!("{}({p}, {q}, {s})", self.help(f))
                    };
                    let v = if within(m.range(), full) { v } else { format!("{}({v}, {}, {}, {s})", self.help("insideI"), int_text(full.0, I), int_text(full.1, I)) };
                    return (conv(&v, m, res), res);
                }
                if ex.is_some_and(|r| within(r, UL.range()) && !within(r, L.range())) && full.1 < i64::MAX as i128 {
                    // the product of two u32
                    self.kind(UL);
                    let v = format!("({} {sym} {})", self.as_(a, UL), self.as_(b, UL));
                    return (conv(&format!("{}({v}, {}, {s})", self.help("belowUL"), int_text(full.1, UL)), UL, res), res);
                }
                if ex.is_some_and(|r| within(r, L.range())) {
                    self.kind(L);
                    let v = format!("({} {sym} {})", self.as_(a, L), self.as_(b, L));
                    return (conv(&format!("{}({v}, {}, {}, {s})", self.help("inside"), int_text(full.0, L), int_text(full.1.min(i64::MAX as i128), L)), L, res), res);
                }
                let m = self.kind(if ik.signed() { L } else { UL });
                let f = match (op, m) {
                    (BinOp::Add, L) => "addL", (BinOp::Sub, L) => "subL", (BinOp::Mul, L) => "mulL",
                    (BinOp::Add, _) => "addUL", (BinOp::Sub, _) => "subUL", _ => "mulUL",
                };
                self.help(f);
                (conv(&format!("{f}({}, {}, {s})", self.as_(a, m), self.as_(b, m)), m, res), res)
            }
            BinOp::FloorDiv | BinOp::Mod => {
                let div = op == BinOp::FloorDiv;
                let near = self.p.near.get(&(Rc::as_ptr(e) as usize)).copied().unwrap_or_default();
                if near.zero && near.below {
                    // the result is known, but a mistake inside of an operand is still one
                    let mut v = if div { int_text(0, res) } else { self.low(a, res) };
                    for x in if div { vec![b, a] } else { vec![b] } {
                        let t = self.ex(x).0;
                        if notes(&t) {
                            v = format!("({t}, {v})");
                        }
                    }
                    return (v, res);
                }
                if !res.long() && within(y, I.range()) && b.as_int().is_none() {
                    let short = within((0, x.1), U.range());
                    match (near.zero, div) {
                        (true, false) if near.twice => return (conv(&format!("{}({}, {})", self.help("wrapU"), self.low(a, U), self.low(b, U)), U, res), res),
                        (true, _) if short => return (conv(&format!("({} {} {})", self.low(a, U), if div { "/" } else { "%" }, self.low(b, U)), U, res), res),
                        (false, false) if near.low && near.below => return (conv(&format!("{}({}, {})", self.help("wrapI"), self.low(a, I), self.low(b, I)), I, res), res),
                        _ => {}
                    }
                }
                if let Some(v) = b.as_int().filter(|v| *v > 0 && v & (v - 1) == 0) {
                    // a power of two: shifts round down, too
                    let m = of_range(&[x]).unwrap_or(L);
                    let (p, n) = (self.as_(a, m), v.trailing_zeros());
                    return (if div { conv(&format!("({p} >> {n})"), m, res) } else { conv(&format!("({p} & {})", int_text(v - 1, m)), m, res) }, res);
                }
                let zero = y.0 <= 0 && y.1 >= 0;
                let s = if zero { self.site(Fault::ZeroDivision(if div { "integer division or modulo by zero" } else { "integer modulo by zero" }), sp) } else { "0u".into() };
                if x.0 >= 0 && y.0 >= 0 {
                    let m = if within(x, U.range()) && within(y, U.range()) { U } else { UL };
                    self.kind(m);
                    let (p, q) = (self.as_(a, m), self.as_(b, m));
                    let v = if zero {
                        let f = self.help(match (div, m) { (true, U) => "divU", (false, U) => "modU", (true, _) => "divUL", _ => "modUL" });
                        format!("{f}({p}, {q}, {s})")
                    } else {
                        format!("({p} {} {q})", if div { "/" } else { "%" })
                    };
                    return (conv(&v, m, res), res);
                }
                // (only the least number // -1 needs more than 32 bits)
                let m = if within(x, I.range()) && within(y, I.range()) && !(div && res.long() && x.0 == I.range().0 && y.0 <= -1) { I } else { L };
                self.kind(m);
                let (p, q) = (self.as_(a, m), self.as_(b, m));
                if div && x.0 <= full.0 && y.0 <= -1 && y.1 >= -1 {
                    // the least number // -1 is one too large
                    let t = self.site(Fault::Overflow, sp);
                    let v = match (within(I.range(), full), m) {
                        (true, I) => format!("{}({p}, {q}, {s}, {t})", self.help("divOI")),
                        (true, _) => format!("{}({p}, {q}, {s}, {t})", self.help("divOL")),
                        _ => format!("{}({}({p}, {q}, {s}), {}, {}, {t})", self.help("insideI"), self.help("divI"), int_text(full.0, I), int_text(full.1, I)),
                    };
                    return (conv(&v, m, res), res);
                }
                let f = self.help(match (div, m) { (true, I) => "divI", (false, I) => "modI", (true, _) => "divL", _ => "modL" });
                (conv(&format!("{f}({p}, {q}, {s})"), m, res), res)
            }
            BinOp::And | BinOp::Or | BinOp::Xor => {
                let m = of_range(&[x, y, ex.unwrap_or(full)]).unwrap_or(if ik.signed() { L } else { UL });
                self.kind(m);
                (conv(&format!("({} {} {})", self.as_(a, m), op.symbol(), self.as_(b, m)), m, res), res)
            }
            BinOp::Shl => {
                if e.t == INT {
                    let fine = fits && y.0 >= 0 && y.1 <= 62;
                    if fine {
                        let m = of_range(&[ex.unwrap(), x]).unwrap_or(L);
                        let m = if y.1 > 31 { L } else { m };
                        self.kind(m);
                        let n = self.as_(b, I);
                        return (conv(&format!("({} << {n})", self.as_(a, m)), m, res), res);
                    }
                    self.kind(L);
                    let (s, t) = (self.site(Fault::Overflow, sp), self.site(Fault::Shift, sp));
                    return (conv(&format!("{}({}, {}, {s}, {t})", self.help("shlL"), self.as_(a, L), self.as_(b, L)), L, res), res);
                }
                let n = self.count(b, y, ik.bits(), sp);
                self.wrapped(e, ik.bits(), ik.signed(), |g, m| format!("({} << {n})", g.bits(a, m)))
            }
            BinOp::Shr => {
                let m = of_range(&[x]).unwrap_or(L);
                self.kind(m);
                let width = if m.long() { 64 } else { 32 };
                let n = if e.t == INT {
                    // a large count leaves only the sign
                    let n = if y.0 < 0 {
                        let s = self.site(Fault::Domain("negative shift count"), sp);
                        self.kind(L);
                        format!("int({}({}, 0L, {}, {s}))", self.help("inside"), self.as_(b, L), int_text(i64::MAX as i128, L))
                    } else if y.1 < width {
                        return (conv(&format!("({} >> {})", self.as_(a, m), self.as_(b, I)), m, res), res);
                    } else {
                        format!("int({})", self.ex(b).0)
                    };
                    format!("clamp({n}, 0, {})", width - 1)
                } else {
                    let n = self.count(b, y, ik.bits(), sp);
                    if ik.bits() > width as u32 { format!("min({n}, {})", width - 1) } else { n }
                };
                (conv(&format!("({} >> {n})", self.as_(a, m)), m, res), res)
            }
            BinOp::Pow => {
                self.kind(L);
                if b.as_int() == Some(2) {
                    let m = if fits { of_range(&[ex.unwrap(), x]).unwrap_or(L) } else { L };
                    if fits && m == I {
                        return (conv(&format!("{}({})", self.help("squareI"), self.as_(a, I)), I, res), res);
                    }
                }
                let (s, t) = (self.site(Fault::Overflow, sp), self.site(Fault::Domain("a negative exponent needs a float"), sp));
                self.help("mulL");
                let v = format!("{}({}, {}, {s}, {t})", self.help("powL"), self.as_(a, L), self.as_(b, L));
                let v = if e.t == INT { v } else { format!("{}({v}, {}, {}, {s})", self.help("inside"), int_text(full.0, L), int_text(full.1.min(i64::MAX as i128), L)) };
                (conv(&v, L, res), res)
            }
            BinOp::Min | BinOp::Max => {
                let m = of_range(&[x, y]).unwrap_or(L);
                self.kind(m);
                let (p, q) = (self.as_(a, m), self.as_(b, m));
                (conv(&self.least(op == BinOp::Min, m, p, q), m, res), res)
            }
            BinOp::Div | BinOp::MatMul => unreachable!("integer operator"),
        }
    }
    fn least(&mut self, less: bool, m: M, p: String, q: String) -> String {
        if m.long() {
            // min() exists for 64 bits only in newer versions
            return format!("{}({p}, {q})", self.help(match (less, m) { (true, L) => "minL", (false, L) => "maxL", (true, _) => "minUL", _ => "maxUL" }));
        }
        format!("{}({p}, {q})", if less { "min" } else { "max" })
    }
    /// The bits of a number in a type of the same or a smaller size
    fn bits(&mut self, e: &E, m: M) -> String {
        if matches!(m, I | U) { self.low(e, m) } else { self.as_(e, m) }
    }
    /// An operation that wraps around
    fn wrapped(&mut self, e: &E, bits: u32, signed: bool, f: impl FnOnce(&mut Self, M) -> String) -> (String, M) {
        // the driver counts on sums of signed numbers never to overflow
        let m = self.kind(match bits { 64 => UL, _ => U });
        let v = f(self, m);
        let v = match (bits, signed) {
            (64 | 32, _) => v,
            (n, true) => return (conv(&format!("bitfieldExtract(int({v}), 0, {n})"), I, self.m(e)), self.m(e)),
            (n, false) => format!("({v} & {}u)", (1u32 << n) - 1),
        };
        let res = self.m(e);
        (conv(&v, m, res), res)
    }
    /// The count of a shift of a number with so many bits
    fn count(&mut self, b: &E, y: Iv, bits: u32, sp: Span) -> String {
        if within(y, (0, bits as i128 - 1)) {
            return self.as_(b, I);
        }
        let s = self.site(Fault::Shift, sp);
        if within(y, I.range()) {
            return format!("({}({}, 0, {}, {s}) & {})", self.help("insideI"), self.as_(b, I), bits - 1, bits - 1);
        }
        self.kind(L);
        format!("(int({}({}, 0L, {}L, {s})) & {})", self.help("inside"), self.as_(b, L), bits - 1, bits - 1)
    }

    fn convert(&mut self, e: &E, a: &E) -> (String, M) {
        let (sp, res) = (e.sp, self.m(e));
        self.kind(res);
        match (a.t, e.t) {
            (KT::Bool, KT::Int(_)) | (KT::Bool, KT::F32 | KT::F64) => (format!("{}({})", res.name(), self.ex(a).0), res),
            (KT::Int(_), KT::Int(_)) => {
                let (x, full) = (self.iv(a), e.t.range());
                if within(x, full) {
                    return (self.as_(a, res), res);
                }
                let s = self.site(Fault::Overflow, sp);
                if x.1 > i64::MAX as i128 {
                    // u64 to a smaller type
                    let v = self.as_(a, UL);
                    let v = format!("{}({v}, {}, {s})", self.help("belowUL"), int_text(full.1, UL));
                    return (conv(&v, UL, res), res);
                }
                if within(x, I.range()) && within(full, (i32::MIN as i128, u32::MAX as i128)) {
                    // short numbers
                    let v = self.as_(a, I);
                    let (lo, hi) = (full.0.max(i32::MIN as i128), full.1.min(i32::MAX as i128));
                    return (conv(&format!("{}({v}, {}, {}, {s})", self.help("insideI"), int_text(lo, I), int_text(hi, I)), I, res), res);
                }
                if within(x, U.range()) && full.1 <= U.range().1 {
                    let v = self.as_(a, U);
                    return (conv(&format!("{}({v}, {}, {s})", self.help("belowU"), int_text(full.1, U)), U, res), res);
                }
                self.kind(L);
                let v = format!("{}({}, {}, {}, {s})", self.help("inside"), self.as_(a, L), int_text(full.0, L), int_text(full.1.min(i64::MAX as i128), L));
                (conv(&v, L, res), res)
            }
            (KT::Int(_), KT::F32 | KT::F64) => {
                // f32(math.floor(x)) needs no whole number in between, which has only 32 bits here: the processor gives the same for large x
                if let (KX::Num(x), crate::gpu::kir::INT) = (&a.k, a.t) {
                    if matches!(x.t, KT::F32 | KT::F64) && matches!(x.k, KX::Fun("floor" | "ceil" | "trunc", _)) {
                        let s = self.site(Fault::Overflow, sp);
                        let v = format!("{}({}, {s})", self.help(if x.t == KT::F64 { "wholeD" } else { "wholeF" }), self.ex(x).0);
                        return (if x.t == e.t { v } else { format!("{}({v})", res.name()) }, res);
                    }
                }
                let (v, _) = self.ex(a);
                (format!("{}({v})", res.name()), res)
            }
            (KT::F64, KT::F32) => (format!("float({})", self.ex(a).0), F),
            (KT::F32, KT::F64) => (format!("double({})", self.ex(a).0), D),
            (_, KT::Int(k)) => {
                let s = self.site(Fault::Convert, sp);
                let v = self.ex(a).0;
                let (f, m) = match (a.t == KT::F64, k.signed()) { (false, true) => ("toI", I), (false, false) => ("toU", U), (true, true) => ("toID", I), _ => ("toUD", U) };
                let v = format!("{}({v}, {s})", self.help(f));
                let full = e.t.range();
                if k.bits() >= 32 {
                    return (conv(&v, m, res), res);
                }
                (conv(&format!("{}(int({v}), {}, {}, {s})", self.help("insideI"), full.0, full.1), I, res), res)
            }
            (KT::Int(_), KT::Bool) => (match self.m(a) {
                m @ (L | UL) => format!("!{}({})", self.help(if m == L { "noneL" } else { "noneUL" }), self.ex(a).0),
                m => format!("({} != {})", self.ex(a).0, int_text(0, m)),
            }, B),
            (KT::F32 | KT::F64, KT::Bool) => (format!("({} != 0.0)", self.ex(a).0), B),
            _ => self.ex(a),
        }
    }

    fn fun(&mut self, f: &'static str, v: &[E], e: &E) -> (String, M) {
        let (sp, m) = (e.sp, self.m(e));
        // whole numbers and bits
        match f {
            "min" | "max" if e.t.is_int() => {
                let c = of_range(&[self.iv(&v[0]), self.iv(&v[1])]).unwrap_or(L);
                self.kind(c);
                let (p, q) = (self.as_(&v[0], c), self.as_(&v[1], c));
                return (conv(&self.least(f == "min", c, p, q), c, m), m);
            }
            "bitCount" | "bitLength" | "lowBit" | "highBit" => {
                let x = self.iv(&v[0]);
                let abs = matches!(f, "bitCount" | "bitLength") && x.0 < 0;
                let short = within(x, U.range()) || (within(x, I.range()));
                let p = if short { if x.0 < 0 { format!("uint({}({}))", if abs { "abs" } else { "" }, self.as_(&v[0], I)) } else { self.as_(&v[0], U) } } else {
                    self.kind(L);
                    if abs { format!("{}({})", self.help("absUL"), self.as_(&v[0], L)) } else { let s = self.ex(&v[0]).0; format!("uint64_t({s})") }
                };
                let s = match (f, short) {
                    ("bitCount", true) => format!("bitCount({p})"),
                    ("bitCount", _) => format!("{}({p})", self.help("bitCountUL")),
                    ("bitLength", true) => format!("(findMSB({p}) + 1)"),
                    ("bitLength", _) => format!("({}({p}) + 1)", self.help("highUL")),
                    ("highBit", true) => format!("findMSB({p})"),
                    ("highBit", _) => format!("{}({p})", self.help("highUL")),
                    (_, true) => format!("{}({p})", self.help("lowU")),
                    _ => format!("{}({p})", self.help("lowUL")),
                };
                return (conv(&s, I, m), m);
            }
            "rangeLen" => {
                self.kind(L);
                let a: Vec<String> = v.iter().map(|x| self.as_(x, L)).collect();
                let s = self.site(Fault::Domain("range() step must not be zero"), sp);
                return (conv(&format!("{}({}, {s})", self.help("rangeLen"), a.join(", ")), L, m), m);
            }
            "same" => {
                let s = self.ex(&v[0]).0;
                return (format!("{}({s})", self.kind(m).name()), m);
            }
            "asWord" => return (conv(&format!("floatBitsToUint({})", self.ex(&v[0]).0), U, m), m),
            "asFloat" => return (format!("uintBitsToFloat({})", self.as_(&v[0], U)), F),
            "asLong" => {
                self.kind(L);
                return (format!("int64_t(packUint2x32(unpackDouble2x32({})))", self.ex(&v[0]).0), L);
            }
            "asDouble" => {
                self.kind(L);
                return (format!("packDouble2x32(unpackUint2x32(uint64_t({})))", self.as_(&v[0], L)), D);
            }
            "isnan" | "isinf" => return (format!("{f}({})", self.ex(&v[0]).0), B),
            "vertex" => return ("gl_VertexID".into(), I),
            "instance" => return ("(gl_BaseInstanceARB + gl_InstanceID)".into(), I),
            "drawing" => return ("gl_DrawIDARB".into(), I),
            "front" => return ("gl_FrontFacing".into(), B),
            "pixelX" => return ("gl_FragCoord.x".into(), F),
            "pixelY" => return ("gl_FragCoord.y".into(), F),
            _ => {}
        }
        let a: Vec<String> = v.iter().map(|x| self.as_(x, m)).collect();
        let args = a.join(", ");
        if m == D {
            if !matches!(f, "floor" | "ceil" | "trunc" | "rint" | "fabs" | "min" | "max" | "fmin" | "fmax" | "copysign") || self.loops > 0 {
                self.heavy(sp);
            }
            let plain = f.trim_end_matches('!');
            let s = match plain {
                "floor" | "ceil" | "trunc" | "min" | "max" => format!("{plain}({args})"),
                "rint" => format!("roundEven({args})"),
                "fabs" => format!("abs({args})"),
                "fmin" => format!("min({args})"),
                "fmax" => format!("max({args})"),
                "fma" => format!("fma({args})"),
                "sqrt" if f == "sqrt!" => {
                    let s = self.site(Fault::Domain("math domain error in sqrt()"), sp);
                    format!("{}({args}, {s})", self.help("sqrtCD"))
                }
                "sqrt" => format!("sqrt({args})"),
                "hypot" => format!("sqrt({0} * {0} + {1} * {1})", a[0], a[1]),
                _ => {
                    for d in double_parts(plain) {
                        self.help(d);
                    }
                    format!("{}({args})", self.help(double_name(plain)))
                }
            };
            return (s, D);
        }
        let checked = |g: &mut Self, name: &'static str, text: &'static str| {
            let s = g.site(Fault::Domain(text), sp);
            format!("{}({args}, {s})", g.help(name))
        };
        let s = match f {
            "sqrt!" => if self.floor_of(&v[0]) >= 0.0 { format!("sqrt({args})") } else { checked(self, "sqrtF", "math domain error in sqrt()") },
            "asin!" => checked(self, "asinF", "math domain error in asin()"),
            "acos!" => checked(self, "acosF", "math domain error in acos()"),
            "log2!" => checked(self, "log2F", "math domain error in log2()"),
            "log10!" => checked(self, "log10F", "math domain error in log10()"),
            "log1p!" | "log1p" => format!("{}({args})", self.help("log1pF")),
            "fmod!" | "fmod" => format!("{}({args})", self.help("fmodF")),
            "sqrt" | "sin" | "cos" | "tan" | "asin" | "acos" | "atan" | "sinh" | "cosh" | "asinh" | "acosh" | "atanh" | "exp" | "exp2" | "log" | "log2" | "floor" | "ceil" | "trunc" | "min" | "max" | "fma" => {
                format!("{f}({args})")
            }
            "tanh" => format!("tanh(clamp({args}, -20.0, 20.0))"),
            "atan2" => format!("{}({args})", self.help("atan2F")),
            "log10" => format!("(log2({args}) * 0.30102999566398120)"),
            "expm1" => format!("{}({args})", self.help("expm1F")),
            "pow" => format!("{}({args})", self.help("powF")),
            "rint" => format!("roundEven({args})"),
            "round" => format!("{}({args})", self.help("roundF")),
            "fabs" => format!("abs({args})"),
            "fmin" => format!("min({args})"),
            "fmax" => format!("max({args})"),
            "hypot" => format!("{}({args})", self.help("hypotF")),
            "cbrt" => format!("{}({args})", self.help("cbrtF")),
            "copysign" => format!("{}({args})", self.help("copysignF")),
            "dfdx" => format!("dFdx({args})"),
            "dfdy" => format!("dFdy({args})"),
            "fwidth" => format!("fwidth({args})"),
            "plus_" => format!("plus_({args})"),
            _ => unreachable!("function {f}"),
        };
        (s, m)
    }

    // ---------------------------------------------------------------- memory

    /// Number of the element: a value of type uint that is always inside of the list
    fn element(&mut self, b: usize, p: &Rc<Place>, ok: Option<&str>) -> String {
        if let Some(n) = self.places.iter().rev().find_map(|m| m.get(&at(p))) {
            return n.0.clone();
        }
        let fault = if std::mem::take(&mut self.storing) { Fault::Store } else { Fault::Index };
        let free = self.p.free.get(&at(p)).cloned().unwrap_or_else(|| vec![false; p.index.len()]);
        let mut out = String::new();
        for (d, i) in p.index.iter().enumerate() {
            let size = match p.dims.get(d) {
                Some(n) => self.as_(n, U),
                None => format!("len{b}"),
            };
            let one = if free[d] || self.quick.as_ref().is_some_and(|q| q.contains(&(at(p), d))) {
                self.low(i, U)
            } else if self.quick.is_some() {
                let (m, x) = (self.m(i), self.iv(i));
                self.kind(m);
                let v = self.ex(i).0;
                let f = self.help(match (m, x.0 >= 0) { (I, false) => "tryI", (I, true) | (U, _) => "tryU", (UL, _) => "tryUL", _ => "tryL" });
                let v = if f == "tryU" { conv(&v, m, U) } else { v };
                let v = match &self.mask { Some(on) => format!("({on} ? {v} : {})", int_text(0, if f == "tryU" { U } else { m })), None => v };
                format!("{f}({v}, {size})")
            } else {
                let (s, m, x) = (self.site(fault.clone(), p.sp), self.m(i), self.iv(i));
                self.kind(m);
                let v = self.ex(i).0;
                let f = self.help(match (m, x.0 >= 0) { (I, false) => "atI", (I, true) | (U, _) => "atU", (UL, _) => "atUL", _ => "atL" });
                let v = if f == "atU" { conv(&v, m, U) } else { v };
                match ok {
                    None => format!("{f}({v}, {size}, {s})"),
                    Some(k) => {
                        let f = self.help(match f { "atU" => "putU", "atI" => "putI", "atUL" => "putUL", _ => "putL" });
                        format!("{f}({v}, {size}, {s}, {k})")
                    }
                }
            };
            out = if d == 0 { one } else { format!("({out} * {size} + {one})") };
        }
        out
    }
    fn word_index(&mut self, b: usize, p: &Rc<Place>, leaf: usize) -> String {
        let (n, size, l) = (self.element(b, p, None), self.k.bufs[b].size / 4, self.k.bufs[b].leaves[leaf].at / 4);
        let whole = if size == 1 { n } else { format!("{n} * {size}u") };
        if l == 0 { whole } else { format!("{whole} + {l}u") }
    }
    /// Word and first bit of a number with 8 or 16 bits
    fn byte_index(&mut self, b: usize, p: &Rc<Place>, leaf: usize) -> (String, String) {
        let (size, l) = (self.k.bufs[b].size, self.k.bufs[b].leaves[leaf].at);
        if size % 4 == 0 {
            return (self.word_index(b, p, leaf), format!("{}", l % 4 * 8));
        }
        let n = self.element(b, p, None);
        let a = if size == 1 { n } else { format!("({n} * {size}u + {l}u)") };
        (format!("{a} >> 2"), format!("int(({a} & 3u) << 3)"))
    }
    fn load(&mut self, b: usize, p: &Rc<Place>, leaf: usize) -> (String, M) {
        let t = self.k.bufs[b].leaves[leaf].t;
        if self.ptx {
            if let Some(z) = self.have.get(&(at(p), leaf)) {
                let (z, m) = (format!("{z}[@j]"), sized(t));
                return (match m { F => format!("uintBitsToFloat({z})"), I => format!("int({z})"), L => format!("int64_t({z})"), _ => z }, m);
            }
            let (x, m) = (self.seen(b, p, leaf), sized(t));
            let x = match &self.mask { Some(on) => format!("({on} ? {x} : 0)"), None => x };
            if m.long() || m == D { self.kind(m); }
            return match t { KT::Bool => (format!("({x} != 0u)"), B), KT::Int(k) if k.bits() < 32 && !k.signed() => (format!("int({x})"), I), _ => (x, m) };
        }
        if t.size() < 4 {
            let (w, bit) = self.byte_index(b, p, leaf);
            let bits = t.size() * 8;
            return match t {
                KT::Bool => (format!("(bitfieldExtract(b{b}[{w}], {bit}, 8) != 0u)"), B),
                KT::Int(k) if k.signed() => (format!("bitfieldExtract(int(b{b}[{w}]), {bit}, {bits})"), I),
                _ => (format!("int(bitfieldExtract(b{b}[{w}], {bit}, {bits}))"), I),
            };
        }
        let w = self.word_index(b, p, leaf);
        let x = format!("b{b}[{w}]");
        match t {
            KT::F32 => (format!("uintBitsToFloat({x})"), F),
            KT::Int(k) if t.size() == 4 => if k.signed() { (format!("int({x})"), I) } else { (x, U) },
            _ => {
                let two = format!("uvec2({x}, b{b}[{w} + 1u])");
                match t {
                    KT::F64 => {
                        self.kind(D);
                        (format!("packDouble2x32({two})"), D)
                    }
                    KT::Int(k) if k.signed() => {
                        self.kind(L);
                        (format!("int64_t(packUint2x32({two}))"), L)
                    }
                    _ => {
                        self.kind(UL);
                        (format!("packUint2x32({two})"), UL)
                    }
                }
            }
        }
    }
    /// A number in a buffer for ptx.rs, under the name that tells its type
    fn seen(&mut self, b: usize, p: &Rc<Place>, leaf: usize) -> String {
        let (n, size, l, t) = (self.element(b, p, None), self.k.bufs[b].size, self.k.bufs[b].leaves[leaf].at, self.k.bufs[b].leaves[leaf].t);
        let u = t.size();
        let kind = match t { KT::F32 => "f", KT::F64 => "d", KT::Bool => "yu8_", KT::Int(k) => match (k.bits(), k.signed()) { (8, true) => "ys8_", (8, _) => "yu8_", (16, true) => "ys16_", (16, _) => "yu16_", (32, true) => "i", (32, _) => "b", (_, true) => "q", _ => "l" } };
        let whole = if size == u { n } else { format!("{n} * {}u", size / u) };
        if l == 0 { format!("{kind}{b}[{whole}]") } else { format!("{kind}{b}[{whole} + {}u]", l / u) }
    }
    /// The bits of a value as they stand in a list: one uint, or two for 64 bits
    fn raw(&mut self, v: &str, m: M, t: KT) -> String {
        match (t, m) {
            (KT::F32, _) => format!("floatBitsToUint({v})"),
            (KT::F64, _) => format!("unpackDouble2x32({v})"),
            (KT::Bool, _) => format!("({v} ? 1u : 0u)"),
            _ if t.size() == 8 => match m {
                I => format!("{}({v})", self.help("wideI")),
                U => format!("uvec2({v}, 0u)"),
                _ => format!("unpackUint2x32(uint64_t({v}))"),
            },
            (KT::Int(k), _) if k.bits() < 32 => format!("(uint({v}) & {}u)", (1u32 << k.bits()) - 1),
            _ => conv(v, m, U),
        }
    }
    fn store(&mut self, b: usize, p: &Rc<Place>, leaf: usize, v: (String, M)) {
        let t = self.k.bufs[b].leaves[leaf].t;
        if self.ptx {
            let at = self.seen(b, p, leaf);
            let v = if t == KT::Bool { conv(&v.0, v.1, U) } else { conv(&v.0, v.1, sized(t)) };
            writeln!(self.out, "{at} = {v};").unwrap();
            return;
        }
        let raw = self.raw(&v.0, v.1, t);
        if t.size() == 8 {
            let w = self.word_index(b, p, leaf);
            self.n += 1;
            let n = self.n;
            writeln!(self.out, "{{ uvec2 t{n} = {raw}; b{b}[{w}] = t{n}.x; b{b}[{w} + 1u] = t{n}.y; }}").unwrap();
        } else if t.size() == 4 {
            let w = self.word_index(b, p, leaf);
            writeln!(self.out, "b{b}[{w}] = {raw};").unwrap();
        } else {
            let (w, bit) = self.byte_index(b, p, leaf);
            let bits = t.size() * 8;
            if self.k.bufs[b].size % 4 == 0 {
                // the word belongs to this element alone
                writeln!(self.out, "b{b}[{w}] = bitfieldInsert(b{b}[{w}], {raw}, {bit}, {bits});").unwrap();
            } else {
                // other iterations write the bytes beside it
                self.n += 1;
                let n = self.n;
                writeln!(self.out, "{{ uint t{n} = {w}; int s{n} = {bit}; atomicXor(b{b}[t{n}], ((bitfieldExtract(b{b}[t{n}], s{n}, {bits}) ^ {raw}) << s{n})); }}").unwrap();
            }
        }
    }

    /// element op= value while other iterations may do the same; the old value goes into `old`
    fn atomic(&mut self, b: usize, p: &Rc<Place>, leaf: usize, op: BinOp, x: &E, old: Option<Reg>) {
        let (t, sp) = (self.k.bufs[b].leaves[leaf].t, p.sp);
        self.n += 1;
        let n = self.n;
        if t.size() < 4 {
            let (w, bit) = self.byte_index(b, p, leaf);
            let bits = t.size() * 8;
            let v = self.ex(x);
            let v = conv(&v.0, v.1, if t == KT::Bool { B } else { I });
            let signed = matches!(t, KT::Int(k) if k.signed());
            let now = match t { KT::Bool => format!("(bitfieldExtract(o{n}, s{n}, 8) != 0u)"), _ if signed => format!("bitfieldExtract(int(o{n}), s{n}, {bits})"), _ => format!("int(bitfieldExtract(o{n}, s{n}, {bits}))") };
            let ty = if t == KT::Bool { "bool" } else { "int" };
            let new = self.simple(op, if t == KT::Bool { B } else { I }, &format!("a{n}"), &format!("x{n}"));
            let check = if t.is_int() {
                let s = self.site(Fault::Overflow, sp);
                format!("r{n} = {}(r{n}, {}, {}, {s}); ", self.help("insideI"), t.range().0, t.range().1)
            } else { String::new() };
            let raw = self.raw(&format!("r{n}"), if t == KT::Bool { B } else { I }, t);
            writeln!(self.out, "{{ uint t{n} = {w}; int s{n} = {bit}; {ty} x{n} = {v}; {ty} a{n}; uint o{n} = atomicOr(b{b}[t{n}], 0u); for (int k{n} = 0; k{n} < 100000; k{n}++) {{ a{n} = {now}; {ty} r{n} = {new}; {check}uint c{n} = atomicCompSwap(b{b}[t{n}], o{n}, bitfieldInsert(o{n}, {raw}, s{n}, {bits})); if (c{n} == o{n}) break; o{n} = c{n}; }}{} }}",
                old.map(|r| format!(" {} = {};", self.reg(r), conv(&format!("a{n}"), if t == KT::Bool { B } else { I }, self.reg_type(r)))).unwrap_or_default()).unwrap();
            return;
        }
        let m = match t { KT::F32 => F, KT::F64 => D, KT::Int(k) => match (k.bits(), k.signed()) { (64, true) => L, (64, _) => UL, (_, true) => I, _ => U }, KT::Bool => B };
        if old.is_none() && self.collects.contains_key(&b) {
            let (v, w) = (self.as_(x, m), self.word_index(b, p, leaf));
            // A block has at most 256 pieces of GROUP iterations (w_[7] in std/gpu.h), and outside of inner loops each of them adds once: with small numbers 2^31 is far
            let few = self.loops == 0 && self.team.is_none() && x.t.is_int() && range(x, &self.p.regs, self.p.wide).is_some_and(|v| within(v, (-16, 16)));
            let (near, far) = (self.collected(b, true, few, &format!("t{n}"), &format!("x{n}"), sp), self.collected(b, false, false, &format!("t{n}"), &format!("x{n}"), sp));
            writeln!(self.out, "{{ uint t{n} = {w}; {} x{n} = {v}; if (few{b}_) {near} else {far} }}", m.name()).unwrap();
            return;
        }
        self.kind(m);
        let v = self.as_(x, m);
        let w = self.word_index(b, p, leaf);
        let name = match op { BinOp::Add => "atomicAdd", BinOp::And => "atomicAnd", BinOp::Or => "atomicOr", BinOp::Xor => "atomicXor", BinOp::Min => "atomicMin", BinOp::Max => "atomicMax", _ => "" };
        let keep = |g: &Self, s: String| old.map(|r| format!(" {} = {};", g.reg(r), conv(&s, m, g.reg_type(r)))).unwrap_or_default();
        let s = self.site(Fault::Overflow, sp);
        if t.size() == 8 {
            self.needs.long_atomic = true;
            self.kind(UL);
            self.views.insert((b, "long"));
            let at = format!("({w}) >> 1");
            if !name.is_empty() && m == UL || (m == L && !matches!(op, BinOp::Min | BinOp::Max) && !name.is_empty()) {
                let check = match (op, m) {
                    (BinOp::Add, L) => format!(" int64_t r{n} = int64_t(uint64_t(a{n}) + uint64_t(x{n})); if (((a{n} ^ r{n}) & (x{n} ^ r{n})) < 0L) e_ = min(e_, {s});"),
                    (BinOp::Add, _) => format!(" if (a{n} + x{n} < a{n}) e_ = min(e_, {s});"),
                    _ => String::new(),
                };
                let k = keep(self, format!("a{n}"));
                writeln!(self.out, "{{ {ty} x{n} = {v}; {ty} a{n} = {ty}({name}(l{b}[{at}], uint64_t(x{n})));{check}{k} }}", ty = m.name()).unwrap();
                return;
            }
            let (from, back) = if m == D { ("packDouble2x32(unpackUint2x32(o))", "packUint2x32(unpackDouble2x32(r))") } else if m == L { ("int64_t(o)", "uint64_t(r)") } else { ("o", "r") };
            let new = self.simple(op, m, &format!("a{n}"), &format!("x{n}"));
            let (k, eq) = (keep(self, format!("a{n}")), self.help("eqUL"));
            writeln!(self.out, "{{ uint t{n} = {at}; {ty} x{n} = {v}; {ty} a{n}; uint64_t o = atomicOr(l{b}[t{n}], 0UL); for (int k{n} = 0; k{n} < 100000; k{n}++) {{ a{n} = {from}; {ty} r = {new}; uint64_t c = atomicCompSwap(l{b}[t{n}], o, {back}); if ({eq}(c, o)) break; o = c; }}{k} }}", ty = m.name()).unwrap();
            return;
        }
        if m == U && !name.is_empty() || m == I && matches!(op, BinOp::Add | BinOp::And | BinOp::Or | BinOp::Xor) {
            let check = match (op, m) {
                (BinOp::Add, I) => format!(" int r{n} = int(uint(a{n}) + uint(x{n})); if (((a{n} ^ r{n}) & (x{n} ^ r{n})) < 0) e_ = min(e_, {s});"),
                (BinOp::Add, _) => format!(" if (a{n} + x{n} < a{n}) e_ = min(e_, {s});"),
                _ => String::new(),
            };
            let k = keep(self, format!("a{n}"));
            writeln!(self.out, "{{ {ty} x{n} = {v}; {ty} a{n} = {ty}({name}(b{b}[{w}], uint(x{n})));{check}{k} }}", ty = m.name()).unwrap();
            return;
        }
        if self.ptx && (m == F && op == BinOp::Add || m == I && !name.is_empty()) {
            let (k, at) = (keep(self, format!("a{n}")), self.seen(b, p, leaf));
            writeln!(self.out, "{{ {ty} a{n} = {name}({at}, {v});{k} }}", ty = m.name()).unwrap();
            return;
        }
        // compare and swap until nobody was in between
        let (from, back) = match m { F => ("uintBitsToFloat(o)", "floatBitsToUint(r)"), I => ("int(o)", "uint(r)"), _ => ("o", "r") };
        let new = self.simple(op, m, &format!("a{n}"), &format!("x{n}"));
        let k = keep(self, format!("a{n}"));
        writeln!(self.out, "{{ uint t{n} = {w}; {ty} x{n} = {v}; {ty} a{n}; uint o = atomicOr(b{b}[t{n}], 0u); for (int k{n} = 0; k{n} < 100000; k{n}++) {{ a{n} = {from}; {ty} r = {new}; uint c = atomicCompSwap(b{b}[t{n}], o, {back}); if (c == o) break; o = c; }}{k} }}", ty = m.name()).unwrap();
    }
    fn simple(&mut self, op: BinOp, m: M, a: &str, b: &str) -> String {
        match (op, m) {
            (BinOp::Min | BinOp::Max, L | UL) => self.least(op == BinOp::Min, m, a.into(), b.into()),
            (BinOp::Min, _) => format!("min({a}, {b})"),
            (BinOp::Max, _) => format!("max({a}, {b})"),
            (BinOp::And, B) => format!("({a} && {b})"),
            (BinOp::Or, B) => format!("({a} || {b})"),
            (BinOp::Xor, B) => format!("({a} != {b})"),
            _ => format!("({a} {} {b})", op.symbol()),
        }
    }

    fn local_index(&mut self, r: Reg, i: &E) -> String {
        if let Some(t) = &self.team {
            if t.parts.contains_key(&r) {
                let e = t.places[&(Rc::as_ptr(i) as usize)].clone(); // proven to be inside
                return self.low(&e, I);
            }
        }
        let len = self.k.regs[r].len;
        let x = self.iv(i);
        if within(x, (0, len as i128 - 1)) {
            return self.as_(i, I);
        }
        let (s, m) = (self.site(Fault::Index, i.sp), self.m(i));
        self.kind(m);
        let v = self.ex(i).0;
        let f = self.help(match (m, x.0 >= 0) { (I, false) => "atI", (I, true) | (U, _) => "atU", (UL, _) => "atUL", _ => "atL" });
        let v = if f == "atU" { conv(&v, m, U) } else { v };
        format!("{f}({v}, {len}u, {s})")
    }

    // ---------------------------------------------------------------- statements

    /// Element numbers that a statement needs in any case are calculated once, before it.
    fn prepare(&mut self, es: &[&E], ps: &[(usize, &Rc<Place>)]) {
        fn sure(e: &E, out: &mut Vec<(usize, Rc<Place>)>) {
            match &e.k {
                KX::Load(b, p, _) => {
                    p.index.iter().chain(&p.dims).for_each(|x| sure(x, out));
                    if !out.iter().any(|x| Rc::ptr_eq(&x.1, p)) {
                        out.push((*b, p.clone()));
                    }
                }
                KX::Sel(c, ..) => sure(c, out),
                KX::And(a, _) | KX::Or(a, _) => sure(a, out),
                _ => e.each(&mut |x| sure(x, out)),
            }
        }
        let mut need = vec![];
        es.iter().for_each(|e| sure(e, &mut need));
        for (b, p) in ps {
            if !need.iter().any(|x| Rc::ptr_eq(&x.1, p)) {
                need.push((*b, (*p).clone()));
            }
        }
        for (b, p) in need {
            if self.places.iter().any(|m| m.contains_key(&at(&p))) {
                continue;
            }
            let sure = self.p.free.get(&at(&p)).is_some_and(|v| v.iter().all(|x| *x));
            let ok = (!sure && ps.iter().any(|x| Rc::ptr_eq(x.1, &p))).then(|| format!("ok{}", self.n + 1));
            self.storing = self.plain_store && ps.iter().any(|x| Rc::ptr_eq(x.1, &p));
            let s = self.element(b, &p, ok.as_deref());
            self.storing = false;
            if s.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') {
                continue;
            }
            self.n += 1;
            let name = format!("p{}", self.n);
            if let Some(k) = &ok {
                writeln!(self.out, "bool {k} = true;").unwrap();
            }
            writeln!(self.out, "uint {name} = {s};").unwrap();
            self.places.last_mut().unwrap().insert(at(&p), (name, ok));
        }
    }

    /// An element that does not exist is not written: the next statement is left out then
    fn only_if_inside(&mut self, p: &Rc<Place>) {
        if let Some((_, Some(k))) = self.places.iter().rev().find_map(|m| m.get(&at(p))) {
            write!(self.out, "if ({k}) ").unwrap();
        }
    }

    fn block(&mut self, b: &[KS]) {
        self.places.push(HashMap::new());
        for s in b {
            self.stmt(s);
        }
        self.meet();
        self.places.pop();
    }
    /// The threads of a block wait for each other, so that all of them see what one has written.
    fn meet(&mut self) {
        if self.dirty && self.inside.is_none() {
            self.out.push_str("barrier();\n");
            self.dirty = false;
            self.since = Default::default();
        }
    }
    fn stmt(&mut self, s: &KS) {
        if self.team.is_none() || self.inside.is_some() {
            return self.plain_stmt(s);
        }
        let t = self.team.as_ref().unwrap();
        match s {
            KS::Fresh(_) => {}
            KS::SetElem(r, ..) if !t.shared.contains(r) => { self.meet(); self.plain_stmt(s) }
            // one thread writes
            KS::SetElem(..) | KS::Store(..) | KS::Aug(..) => {
                if self.since.lists.iter().any(|x| !x.is_empty()) || self.since.bufs.iter().any(|x| !x.is_empty()) { self.meet(); }
                self.out.push_str("if (gl_LocalInvocationIndex == 0u) {\n");
                self.places.push(HashMap::new());
                self.plain_stmt(s);
                self.places.pop();
                self.out.push_str("}\n");
                self.dirty = true;
            }
            KS::Tell(..) => {
                self.meet();
                self.out.push_str("if (gl_LocalInvocationIndex == 0u) {\n");
                self.places.push(HashMap::new());
                self.plain_stmt(s);
                self.places.pop();
                self.out.push_str("}\n");
            }
            KS::For { var, body, .. } if t.fills.contains(var) => {
                // every thread fills its own part
                for x in body {
                    let KS::SetElem(r, _, v) = x else { unreachable!("a list that is filled") };
                    let (n, t) = (self.team.as_ref().unwrap().parts.get(r).copied(), self.reg_type(*r));
                    let (v, name) = (self.as_(v, t), self.reg(*r));
                    self.n += 1;
                    if let Some(n) = n { writeln!(self.out, "for (int i{0} = 0; i{0} < {n}; i{0} += 1) {{ {name}[i{0}] = {v}; }}", self.n).unwrap(); }
                }
            }
            KS::For { var, lo, hi, body, .. } if t.loops.contains_key(var) => {
                // the threads need not wait for each other between two loops that have nothing to do with one another
                let mut now = team::Touch::of_loop(self.k, self.p, t, *var, lo, hi, body);
                let alone = t.loops[var].sums.is_empty() && t.loops[var].atomics.is_empty();
                let bounds: Vec<KS> = [lo, hi].into_iter().map(|e| KS::Set(0, e.clone())).collect();
                now.add(&team::Touch::of(&bounds, t));
                if !alone || self.dirty && (self.since.lists.iter().all(|x| x.is_empty()) && self.since.bufs.iter().all(|x| x.is_empty()) || now.after(&self.since)) { self.meet(); }
                self.team_loop(*var, lo, hi, body, alone);
                if alone { self.since.add(&now); self.dirty = true; } else { self.since = Default::default(); }
            }
            _ => { self.meet(); self.plain_stmt(s) }
        }
    }
    /// The threads of the block share the rounds of this loop.
    fn team_loop(&mut self, var: Reg, lo: &E, hi: &E, body: &[KS], alone: bool) {
        self.prepare(&[lo, hi], &[]);
        let sums = self.team.as_ref().unwrap().loops[&var].sums.clone();
        self.n += 1;
        let n = self.n;
        self.out.push_str("{\n");
        for (j, (r, op)) in sums.iter().enumerate() {
            let (t, name) = (self.reg_type(*r), self.reg(*r));
            let none = self.nothing(*op, t, self.k.regs[*r].t);
            writeln!(self.out, "{} old{n}_{j} = {name}; {name} = {none};", t.name()).unwrap();
        }
        let (l, h) = (self.iv(lo), self.iv(hi));
        let far = super::ptx::GROUP as i128;
        let m = of_range(&[l, h, (l.0, h.1 + far), self.p.regs[var].unwrap_or(l)]).unwrap_or(L);
        let m = if m == U { L } else { m };
        self.kind(m);
        let (a, b, v, t) = (self.as_(lo, m), self.as_(hi, m), self.reg(var), self.reg_type(var));
        // a known number of rounds, the same for every thread: then ptx.rs can write them out, and the numbers of all rounds are on their way at once
        let rounds = match (lo.as_int(), hi.as_int()) { (Some(l), Some(h)) if h > l && (h - l) % far == 0 && (h - l) / far <= 16 => Some((h - l) / far), _ => None };
        // fewer rounds than threads: some have nothing to do, and no loop is needed
        let few = !super::fours::off() && matches!((lo.as_int(), hi.as_int()), (Some(l), Some(h)) if h > l && h - l < far);
        if few {
            writeln!(self.out, "for (int u{n} = 0; u{n} < 1; u{n} += 1) {{ {ty} i{n} = {a} + {ty}(gl_LocalInvocationIndex); if (i{n} < {b}) {{ {} {v} = {};", t.name(), conv(&format!("i{n}"), m, t), ty = m.name()).unwrap();
        } else if let Some(k) = rounds {
            writeln!(self.out, "for (int u{n} = 0; u{n} < {k}; u{n} += 1) {{ {} {v} = {};", t.name(), conv(&format!("({a} + {ty}(u{n} * int(GROUP)) + {ty}(gl_LocalInvocationIndex))", ty = m.name()), m, t)).unwrap();
        } else {
        writeln!(self.out, "for ({ty} i{n} = {a} + {ty}(gl_LocalInvocationIndex), h{n} = {b}; i{n} < h{n}; i{n} += {ty}(GROUP)) {{ {} {v} = {};", t.name(), conv(&format!("i{n}"), m, t), ty = m.name()).unwrap();
        }
        self.inside = Some(var);
        self.loops += 1;
        self.block(body);
        self.loops -= 1;
        self.inside = None;
        if few { self.out.push_str("}\n"); }
        self.out.push_str(if alone { "}\n" } else { "}\nbarrier();\n" });
        for (j, (r, op)) in sums.iter().enumerate() {
            let (t, name, old) = (self.reg_type(*r), self.reg(*r), format!("old{n}_{j}"));
            if t == F && matches!(op, BinOp::Add | BinOp::Min | BinOp::Max) {
                let f = match op { BinOp::Add => "groupAdd", BinOp::Min => "groupMin", _ => "groupMax" };
                let x = self.simple(*op, F, &old, &format!("{f}({name})"));
                writeln!(self.out, "{name} = {x};").unwrap();
                continue;
            }
            // whole numbers are added up one after the other, so that an overflow is seen
            let m = if t == F { F } else if t == UL { UL } else { L };
            self.kind(m);
            let place = if m == F { "joinF_" } else { "joinL_" };
            let d = format!("shared {} {place}[GROUP];\n", if m == F { "float" } else { "int64_t" });
            if !self.shared.contains(&d) { self.shared.push_str(&d); }
            let get = conv(&format!("{place}[k{n}]"), if m == F { F } else { L }, m);
            let next = match (op, m) {
                (BinOp::Add | BinOp::Mul, L | UL) => {
                    let s = self.site(Fault::Overflow, self.k.sp);
                    let f = self.help(match (op, m) { (BinOp::Add, L) => "addL", (BinOp::Add, _) => "addUL", (_, L) => "mulL", _ => "mulUL" });
                    format!("{f}(s{n}, {get}, {s})")
                }
                _ => self.simple(*op, m, &format!("s{n}"), &get),
            };
            writeln!(self.out, "{place}[gl_LocalInvocationIndex] = {}; barrier();\n{{ {ty} s{n} = {}; for (int k{n} = 0; k{n} < GROUP; k{n}++) s{n} = {next};\n{name} = {}; }} barrier();", conv(&name, t, if m == F { F } else { L }), conv(&old, t, m), conv(&format!("s{n}"), m, t), ty = m.name()).unwrap();
        }
        self.out.push_str("}\n");
        self.dirty = false;
    }
    /// The number that changes nothing
    fn nothing(&self, op: BinOp, t: M, kt: KT) -> String {
        match (op, t) {
            (BinOp::And, B) => "true".into(),
            (_, B) => "false".into(),
            (BinOp::Mul, F | D) => "1.0".into(),
            (BinOp::Min, F | D) => float_text(f64::INFINITY, t),
            (BinOp::Max, F | D) => float_text(f64::NEG_INFINITY, t),
            (_, F | D) => "0.0".into(),
            (BinOp::Mul, m) => int_text(1, m),
            (BinOp::Min, m) => int_text(kt.range().1.min(m.range().1), m),
            (BinOp::Max, m) => int_text(kt.range().0.max(m.range().0), m),
            (BinOp::And, m) => int_text(if kt.range().0 < 0 { -1 } else { kt.range().1.min(m.range().1) }, m),
            (_, m) => int_text(0, m),
        }
    }
    /// `over` for a loop that all threads of a block go through together: they have to agree
    fn over(&mut self) -> &'static str {
        let one = self.help("over");
        if self.team.is_some() && self.inside.is_none() { self.help("allOver") } else { one }
    }

    /// Loops such as `hist[k] += 1`: when nothing but these additions touches the list, every block adds up in its own memory.
    fn find_collects(&mut self) {
        if self.team.is_some() || !flat(self.k) || self.k.stage != Stage::Loop { return; }
        let k = self.k;
        for (b, x) in k.bufs.iter().enumerate() {
            if !self.p.atomic.contains_key(&b) || x.leaves.len() != 1 || x.size != 4 { continue; }
            let m = match x.leaves[0].t { KT::F32 => F, KT::Int(q) if q.signed() => I, _ => U };
            let (mut op, mut fine) = (None, true);
            walk(&k.body, &mut |s| match s {
                KS::Aug(c, _, _, o, _) if *c == b => { fine &= op.is_none_or(|p| p == *o); op = Some(*o) }
                KS::Store(c, ..) | KS::Fetch(_, c, ..) if *c == b => fine = false,
                _ => {}
            }, &mut |_| {});
            walk(&k.body, &mut |_| {}, &mut |e| fine &= !matches!(&e.k, KX::Load(c, ..) if *c == b));
            let Some(op) = op else { continue };
            fine &= if m == F { op == BinOp::Add } else { matches!(op, BinOp::Add | BinOp::And | BinOp::Or | BinOp::Xor | BinOp::Min | BinOp::Max) };
            // GLSL has no such operations for floats, and in a list, which it sees as uint, no smallest and largest signed number
            fine &= self.ptx || m == U || m == I && !matches!(op, BinOp::Min | BinOp::Max);
            if fine && self.collects.len() < 4 { self.collects.insert(b, (op, m)); }
        }
    }
    /// One such addition: to the memory of the block (`near`) or to the list; `t`: number of the element, `x`: what is added; `few`: a block adds so little that its own
    /// numbers cannot leave their type
    fn collected(&mut self, b: usize, near: bool, few: bool, t: &str, x: &str, sp: Span) -> String {
        let (op, m) = self.collects[&b];
        self.n += 1;
        let n = self.n;
        let name = match op { BinOp::Add => "atomicAdd", BinOp::And => "atomicAnd", BinOp::Or => "atomicOr", BinOp::Xor => "atomicXor", BinOp::Min => "atomicMin", _ => "atomicMax" };
        let list = if near { format!("near{b}_") } else { format!("{}{b}", match m { F => "f", I if self.ptx => "i", _ => "b" }) };
        // (the list is made of uint there)
        let (name, given) = if !self.ptx && !near && m == I { (format!("int({name}"), format!("uint({x}))")) } else { (name.to_string(), x.to_string()) };
        if op != BinOp::Add || m == F || near && few { return format!("{name}({list}[{t}], {given});"); }
        let s = self.site(Fault::Overflow, sp);
        if m == I {
            format!("{{ int a{n} = {name}({list}[{t}], {given}); int r{n} = int(uint(a{n}) + uint({x})); if (((a{n} ^ r{n}) & ({x} ^ r{n})) < 0) e_ = min(e_, {s}); }}")
        } else {
            format!("{{ uint a{n} = {name}({list}[{t}], {x}); if (a{n} + {x} < a{n}) e_ = min(e_, {s}); }}")
        }
    }
    fn plain_stmt(&mut self, s: &KS) {
        if let (Some(on), KS::Set(r, e)) = (self.mask.clone().filter(|_| !matches!((&self.masked, s), (Some(m), KS::Set(r, _)) if !m.contains(r))), s) {
            self.prepare(&[e], &[]);
            let (t, name) = (self.reg_type(*r), self.reg(*r));
            let v = self.as_(e, t);
            self.n += 1;
            writeln!(self.out, "{} m{} = {v}; {name} = {on} ? m{} : {name};", t.name(), self.n, self.n).unwrap();
            return;
        }
        match s {
            KS::Set(r, e) => {
                self.prepare(&[e], &[]);
                let t = self.reg_type(*r);
                let v = self.as_(e, t);
                writeln!(self.out, "{} = {v};", self.reg(*r)).unwrap();
            }
            KS::SetElem(r, i, e) if self.inside.is_some_and(|v| self.team.as_ref().unwrap().loops[&v].atomics.contains(r)) => {
                let KX::Bin(op, _, x) = &e.k else { unreachable!("a sum") };
                self.prepare(&[i, x], &[]);
                self.n += 1;
                let (n, t, name) = (self.n, self.reg_type(*r), self.reg(*r));
                let f = match op { BinOp::Add => "atomicAdd", BinOp::And => "atomicAnd", BinOp::Or => "atomicOr", _ => "atomicXor" };
                let (v, i) = (self.as_(x, t), self.local_index(*r, i));
                write!(self.out, "{{ {ty} x{n} = {v}; {ty} a{n} = {f}({name}[{i}], x{n});", ty = t.name()).unwrap();
                if *op == BinOp::Add && t != F {
                    let s = self.site(Fault::Overflow, e.sp);
                    if t == I { write!(self.out, " int r{n} = int(uint(a{n}) + uint(x{n})); if (((a{n} ^ r{n}) & (x{n} ^ r{n})) < 0) e_ = min(e_, {s});").unwrap(); } else { write!(self.out, " if (a{n} + x{n} < a{n}) e_ = min(e_, {s});").unwrap(); }
                }
                self.out.push_str(" }\n");
            }
            KS::SetElem(r, i, e) => {
                self.prepare(&[i, e], &[]);
                let t = self.reg_type(*r);
                let (v, i) = (self.as_(e, t), self.local_index(*r, i));
                writeln!(self.out, "{}[{i}] = {v};", self.reg(*r)).unwrap();
            }
            KS::Store(b, p, leaf, e) => {
                self.plain_store = true;
                self.prepare(&[e], &[(*b, p)]);
                self.plain_store = false;
                let v = self.ex(e);
                self.only_if_inside(p);
                self.store(*b, p, *leaf, v);
            }
            KS::Aug(b, p, leaf, op, x) => {
                self.prepare(&[x], &[(*b, p)]);
                self.only_if_inside(p);
                if self.p.atomic.contains_key(b) {
                    return self.atomic(*b, p, *leaf, *op, x, None);
                }
                let t = self.k.bufs[*b].leaves[*leaf].t;
                let old = ke(KX::Load(*b, p.clone(), *leaf), t, p.sp);
                let v = self.ex(&ke(KX::Bin(*op, old, x.clone()), t, p.sp));
                self.store(*b, p, *leaf, v);
            }
            KS::Fetch(r, b, p, leaf, op, x) => {
                self.prepare(&[x], &[(*b, p)]);
                self.only_if_inside(p);
                self.atomic(*b, p, *leaf, *op, x, Some(*r));
            }
            KS::Tell(b, p, e) => {
                self.prepare(&[e], &[]);
                let (i, v) = (self.element(*b, p, None), self.as_(e, UL));
                if self.ptx { writeln!(self.out, "v{b}[{i}] = {v};").unwrap(); } else { self.no_waiting(p.sp); }
            }
            KS::Told(r, b, p) => {
                let i = self.element(*b, p, None);
                if !self.ptx { return self.no_waiting(p.sp); }
                self.n += 1;
                let (n, s) = (self.n, self.site(Fault::Rounds, p.sp));
                writeln!(self.out, "uint p{n} = {i}; uint64_t h{n} = 0UL; int y{n} = 0;\nwhile (h{n} == 0UL) {{ h{n} = v{b}[p{n}]; y{n} += 1; if (y{n} > 100000000) {{ e_ = min(e_, {s}); break; }} }}\n{} = {};", self.reg(*r), conv(&format!("h{n}"), UL, self.reg_type(*r))).unwrap();
            }
            KS::If(c, x, y) => {
                self.prepare(&[c], &[]);
                let mut c = self.ex(c).0;
                if self.ptx && self.either(&mut c, x, y) { return; }
                writeln!(self.out, "if ({c}) {{").unwrap();
                self.block(x);
                if !y.is_empty() {
                    self.out.push_str("} else {\n");
                    self.block(y);
                }
                self.out.push_str("}\n");
            }
            KS::For { var, lo, hi, step, body } => {
                if *step == 1 && self.again_for(*var, lo, hi, body) { return; }
                self.prepare(&[lo, hi], &[]);
                let (l, h) = (self.iv(lo), self.iv(hi));
                // the counter stops at the bound itself when it moves by one
                let far = step.unsigned_abs() as i128 - 1;
                let m = of_range(&[l, h, (h.0 - far, h.1 + far), self.p.regs[*var].unwrap_or(l)]).unwrap_or(L);
                let m = if m == U { L } else { m };
                self.kind(m);
                let (a, b) = (self.as_(lo, m), self.as_(hi, m));
                let v = self.reg(*var);
                self.n += 1;
                let n = self.n;
                let up = *step > 0;
                let (cmp, by) = (if up { "<" } else { ">" }, int_text(*step as i128, m));
                let t = self.reg_type(*var);
                // the variable of the loop is a number of its own; the others see a copy
                let copy = format!("{} {v} = {};", t.name(), conv(&format!("i{n}"), m, t));
                let quick = if *step == 1 { self.quick_places(*var, body, m) } else { None };
                if !self.rounds || short(l, h, *step).is_some() {
                    let start = if let Some(q) = &quick {
                        writeln!(self.out, "{{ {ty} i{n} = {a}, h{n} = {b};", ty = m.name()).unwrap();
                        self.quick_loop(n, m, *var, body, q);
                        String::new()
                    } else {
                        format!("{ty} i{n} = {a}, h{n} = {b}", ty = m.name())
                    };
                    writeln!(self.out, "for ({start}; i{n} {cmp} h{n}; i{n} += {by}) {{ {copy}").unwrap();
                    self.loops += 1;
                    self.block(body);
                    self.loops -= 1;
                    self.out.push_str(if quick.is_some() { "} }\n" } else { "}\n" });
                    return;
                }
                // Nobody knows how long it takes: after every 65536 rounds it looks whether the processor wants it to stop.
                let s = self.site(Fault::Rounds, lo.sp);
                let size = step.unsigned_abs() as i128;
                let (u, part) = if m == L { ("uint64_t", format!("{}UL", CHUNK * size)) } else { ("uint", format!("{}u", CHUNK * size)) };
                let (way, far, run) = if up {
                    (format!("{u}(h{n}) - {u}(i{n})"), format!("i{n} + {}", int_text(CHUNK * size, m)), format!("i{n} - from{n}"))
                } else {
                    (format!("{u}(i{n}) - {u}(h{n})"), format!("i{n} - {}", int_text(CHUNK * size, m)), format!("from{n} - i{n}"))
                };
                let run = if size == 1 { format!("int({run})") } else { format!("int(({run}) / {})", int_text(size, m)) };
                let over = self.over();
                writeln!(self.out, "{{ {ty} i{n} = {a}, h{n} = {b}, from{n} = i{n};", ty = m.name()).unwrap();
                if let Some(q) = &quick {
                    self.quick_loop(n, m, *var, body, q);
                    writeln!(self.out, "if (i{n} >= h{n}) {{ if ({over}({run})) {{ e_ = min(e_, {s}); return; }} }} else").unwrap();
                } else if !body.iter().any(loops_inside) {
                    // short enough: one plain loop, for which the driver makes better code than for a loop in a loop
                    writeln!(self.out, "if (!(i{n} {cmp} h{n}) || {way} <= {part}) {{ for (; i{n} {cmp} h{n}; i{n} += {by}) {{ {copy}").unwrap();
                    self.loops += 1;
                    self.block(body);
                    self.loops -= 1;
                    writeln!(self.out, "}}\nif ({over}({run})) {{ e_ = min(e_, {s}); return; }} }} else").unwrap();
                }
                writeln!(self.out, "while (i{n} {cmp} h{n}) {{ {ty} to{n} = h{n}; from{n} = i{n}; if ({way} > {part}) to{n} = {far};\nfor (; i{n} {cmp} to{n}; i{n} += {by}) {{ {copy}", ty = m.name()).unwrap();
                self.loops += 1;
                self.block(body);
                self.loops -= 1;
                let early = body.iter().any(leaves);
                let (note, leave) = if early { (format!("bool left{n} = i{n} {cmp} to{n}; "), format!(" if (left{n}) break;")) } else { Default::default() };
                writeln!(self.out, "}}\n{note}if ({over}({run})) {{ e_ = min(e_, {s}); return; }}{leave} }} }}").unwrap();
            }
            KS::While(c, body) => {
                if self.again_while(c, body) { return; }
                let s = self.site(Fault::Rounds, c.sp);
                let over = self.over();
                if let Some((r, limit, same)) = counted(c, body) {
                    // while n < limit and ...: n += 1. The limit is lowered for 65536 rounds at a time, instead of counting them.
                    let m = of_range(&[self.p.regs[r].unwrap_or((0, 0)), self.iv(&limit)]).unwrap_or(L);
                    if m == I && self.reg_type(r) == I {
                        self.prepare(&[&limit], &[]);
                        self.n += 1;
                        let (n, name, h) = (self.n, self.reg(r), self.as_(&limit, I));
                        let cmp = if same { "<=" } else { "<" };
                        writeln!(self.out, "int h{n} = {h}, from{n} = {name};").unwrap();
                        let round = |g: &mut Self, end: &str| {
                            g.lower_limit = Some((r, limit.clone(), format!("({name} {cmp} {end}{n})")));
                            g.loops += 1;
                            let c = g.ex(c).0;
                            g.lower_limit = None;
                            writeln!(g.out, "while ({c}) {{").unwrap();
                            g.block(body);
                            g.loops -= 1;
                            writeln!(g.out, "}}\nif ({over}({name} - from{n})) {{ e_ = min(e_, {s}); return; }}").unwrap();
                        };
                        if !body.iter().any(loops_inside) {
                            writeln!(self.out, "if ({name} >= h{n} || uint(h{n}) - uint({name}) <= {CHUNK}u) {{").unwrap();
                            self.several(c, body, r, &limit, n);
                            round(self, "h");
                            self.out.push_str("} else\n");
                        }
                        writeln!(self.out, "while (true) {{ int to{n} = h{n}; from{n} = {name}; if ({name} < h{n} && uint(h{n}) - uint({name}) > {CHUNK}u) to{n} = {name} + {CHUNK};").unwrap();
                        round(self, "to");
                        writeln!(self.out, "if ({name} {cmp} to{n} || to{n} >= h{n}) break; }}").unwrap();
                        return;
                    }
                }
                self.loops += 1;
                let c = self.ex(c).0;
                writeln!(self.out, "while ({c}) {{ if ({over}(1)) {{ e_ = min(e_, {s}); return; }}").unwrap();
                self.block(body);
                self.loops -= 1;
                self.out.push_str("}\n");
            }
            KS::Break => self.out.push_str("break;\n"),
            KS::Continue => self.out.push_str("continue;\n"),
            KS::Fail(f, sp) => {
                let s = self.site(f.clone(), *sp);
                writeln!(self.out, "e_ = min(e_, {s});").unwrap();
            }
            KS::Stop => self.out.push_str("return;\n"),
            KS::Do(f) => writeln!(self.out, "{f};").unwrap(),
            KS::Fresh(_) => {}
            KS::Tex(out, f, t, v) => {
                self.prepare(&v.iter().collect::<Vec<_>>(), &[]);
                let tex = self.k.textures[*t].clone();
                let whole = matches!(*f, "fetch2" | "fetch3" | "size2" | "size3");
                let a: Vec<String> = v.iter().map(|e| if whole || e.t.is_int() { let s = self.low(e, I); if whole { s } else { format!("float({s})") } } else { self.as_(e, F) }).collect();
                let (ty, call) = match *f {
                    "sample2" => ("vec4", format!("texture({tex}, vec2({}, {}))", a[0], a[1])),
                    "sample3" => ("vec4", format!("texture({tex}, vec3({}, {}, {}))", a[0], a[1], a[2])),
                    "level2" => ("vec4", format!("textureLod({tex}, vec2({}, {}), {})", a[0], a[1], a[2])),
                    "level3" => ("vec4", format!("textureLod({tex}, vec3({}, {}, {}), {})", a[0], a[1], a[2], a[3])),
                    "fetch2" => ("vec4", format!("texelFetch({tex}, ivec2({}, {}), {})", a[0], a[1], a[2])),
                    "fetch3" => ("vec4", format!("texelFetch({tex}, ivec3({}, {}, {}), {})", a[0], a[1], a[2], a[3])),
                    "shadow" => ("float", format!("texture({tex}, vec3({}, {}, {}))", a[0], a[1], a[2])),
                    "size2" => ("ivec2", format!("textureSize({tex}, {})", a[0])),
                    _ => ("ivec3", format!("textureSize({tex}, {})", a[0])),
                };
                self.n += 1;
                let n = self.n;
                write!(self.out, "{{ {ty} t{n} = {call};").unwrap();
                for (i, r) in out.iter().enumerate() {
                    let part = if ty == "float" { format!("t{n}") } else { format!("t{n}.{}", &"xyzw"[i..i + 1]) };
                    let v = conv(&part, if whole && ty != "vec4" { I } else { F }, self.reg_type(*r));
                    write!(self.out, " {} = {v};", self.reg(*r)).unwrap();
                }
                self.out.push_str(" }\n");
            }
            KS::Out(name, ty, v) => {
                self.prepare(&v.iter().collect::<Vec<_>>(), &[]);
                let m = match &ty[..1] { "i" => I, "u" => U, _ => F };
                let a: Vec<String> = v.iter().map(|e| self.as_(e, m)).collect();
                writeln!(self.out, "{name} = {ty}({});", a.join(", ")).unwrap();
            }
        }
    }
    /// Only NVIDIA's cards promise that waiting comes to an end; std/gpu.cyp asks _teams() before it uses such a loop
    fn no_waiting(&mut self, sp: Span) {
        let s = self.site(Fault::Rounds, sp);
        writeln!(self.out, "e_ = min(e_, {s});").unwrap();
    }
    /// `x = a[i] if i < n else 0` without a jump: an instruction with a condition reads. Then a card with memory of its own has many numbers on their way at the
    /// same time, instead of waiting for each of them before it asks for the next one.
    fn either(&mut self, c: &mut String, x: &[KS], y: &[KS]) -> bool {
        let ([KS::Set(r, a)], [KS::Set(q, b)]) = (x, y) else { return false };
        let quiet = |e: &E| matches!(e.k, KX::Reg(_) | KX::Int(_) | KX::Float(_) | KX::Bool(_));
        let (load, other, yes) = if quiet(b) { (a, b, true) } else if quiet(a) { (b, a, false) } else { return false };
        let KX::Load(b, p, leaf) = &load.k else { return false };
        let mut reads = false;
        p.index.iter().chain(&p.dims).for_each(|i| i.deep(&mut |e| reads |= matches!(e.k, KX::Load(..) | KX::Elem(..))));
        if r != q || reads || !self.p.free.get(&at(p)).is_some_and(|v| v.iter().all(|x| *x)) { return false; }
        self.n += 1;
        let n = self.n;
        writeln!(self.out, "bool q{n} = {c};").unwrap();
        *c = format!("q{n}");
        let asked = self.asked;
        let place = self.element(*b, p, None);
        if self.asked != asked { return false; }
        let pick = |x: String, z: String| if yes { format!("q{n} ? {x} : {z}") } else { format!("q{n} ? {z} : {x}") };
        writeln!(self.out, "uint p{n} = {place};").unwrap();
        self.places.push(HashMap::from([(at(p), (format!("p{n}"), None))]));
        let old = self.mask.replace(format!("{}q{n}", if yes { "" } else { "!" }));
        let (v, m) = self.load(*b, p, *leaf);
        self.mask = old;
        self.places.pop();
        let t = self.reg_type(*r);
        let other = self.as_(other, t);
        writeln!(self.out, "{0} l{n} = {1};\n{2} = {3};", t.name(), conv(&v, m, t), self.reg(*r), pick(format!("l{n}"), other)).unwrap();
        true
    }
    /// An inner loop that only reads and calculates is written twice when it has indices to check, or counts with 64 bits. The quick copy comes first: places such as
    /// a[k], which every round reads, are tested once for the whole loop; an index that comes out of a list is only noted when it is wrong. After a wrong one the
    /// loop starts again with the values from before it, in the ordinary copy, which finds out which index it was. Returns what is tested before the loop:
    /// the place, the dimension, and what is added to the variable.
    fn quick_places(&mut self, var: Reg, body: &[KS], m: M) -> Option<Vec<Quick>> {
        if self.k.stage != Stage::Loop || self.quick.is_some() || body.iter().any(loops_inside) {
            return None;
        }
        fn plain(b: &[KS]) -> bool {
            b.iter().all(|s| match s {
                KS::Set(..) | KS::Break | KS::Continue | KS::Fresh(_) => true,
                KS::If(_, x, y) => plain(x) && plain(y),
                _ => false,
            })
        }
        if !plain(body) {
            return None;
        }
        let mut sets: HashSet<Reg> = HashSet::from([var]);
        let mut checked = 0;
        let mut reads = 0;
        walk(body, &mut |s| if let KS::Set(q, _) = s { sets.insert(*q); }, &mut |_| {});
        let free = &self.p.free;
        walk(body, &mut |_| {}, &mut |e| if let KX::Load(_, p, _) = &e.k {
            reads += 1;
            checked += free.get(&at(p)).map_or(p.index.len(), |v| v.iter().filter(|x| !**x).count());
        });
        if checked == 0 && (m != L || reads == 0) {
            return None;
        }
        // what every round reads for certain: up to the first statement that may leave it
        let mut sure: Vec<(usize, Rc<Place>)> = vec![];
        fn look(e: &E, out: &mut Vec<(usize, Rc<Place>)>) {
            match &e.k {
                KX::Load(b, p, _) => {
                    p.index.iter().chain(&p.dims).for_each(|x| look(x, out));
                    if !out.iter().any(|x| Rc::ptr_eq(&x.1, p)) { out.push((*b, p.clone())) }
                }
                KX::Sel(c, ..) => look(c, out),
                KX::And(a, _) | KX::Or(a, _) => look(a, out),
                _ => e.each(&mut |x| look(x, out)),
            }
        }
        for s in body {
            match s {
                KS::Set(_, e) => look(e, &mut sure),
                KS::If(c, x, y) => {
                    look(c, &mut sure);
                    let mut out = false;
                    walk(x, &mut |s| out |= matches!(s, KS::Break | KS::Continue), &mut |_| {});
                    walk(y, &mut |s| out |= matches!(s, KS::Break | KS::Continue), &mut |_| {});
                    if out { break }
                }
                _ => break,
            }
        }
        // var + a - b, where a and b are the same in all rounds
        fn parts(e: &E, minus: bool, var: Reg, sets: &HashSet<Reg>, rest: &mut Vec<(E, bool)>) -> Option<i32> {
            if let KX::Reg(r) = &e.k {
                if *r == var { return Some(if minus { -1 } else { 1 }) }
            }
            if let KX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) = &e.k {
                return Some(parts(a, minus, var, sets, rest)? + parts(b, minus ^ (*op == BinOp::Sub), var, sets, rest)?);
            }
            let mut same = true;
            e.deep(&mut |x| same &= match &x.k { KX::Reg(q) => !sets.contains(q), KX::Load(..) | KX::Elem(..) => false, _ => true });
            rest.push((e.clone(), minus));
            same.then_some(0)
        }
        let mut out = vec![];
        for (b, p) in sure {
            for (d, i) in p.index.iter().enumerate() {
                if self.p.free.get(&at(&p)).is_some_and(|v| v[d]) { continue }
                let mut rest = vec![];
                let mut fixed = true;
                if let Some(n) = p.dims.get(d) {
                    n.deep(&mut |x| fixed &= match &x.k { KX::Reg(q) => !sets.contains(q), KX::Load(..) | KX::Elem(..) => false, _ => true });
                }
                if fixed && parts(i, false, var, &sets, &mut rest) == Some(1) && rest.len() <= 3 {
                    out.push((at(&p), d, b, p.clone(), rest));
                }
            }
        }
        Some(out)
    }
    /// See above. The names of the ordinary copy are i{n} and h{n}; afterwards i{n} is h{n} when everything is done
    fn quick_loop(&mut self, n: u32, m: M, var: Reg, body: &[KS], q: &[Quick]) {
        let wide = if m == L { "uint64_t" } else { "uint" };
        let mut test = vec![format!("i{n} < h{n}"), format!("{wide}(h{n}) - {wide}(i{n}) <= {}", int_text(CHUNK, if m == L { UL } else { U }))];
        let mut inside = false;
        for (_, d, b, p, rest) in q {
            let size = match p.dims.get(*d) { Some(x) => self.as_(x, U), None => format!("len{b}") };
            if rest.is_empty() {
                inside = true;
                test.push(format!("i{n} >= {}", int_text(0, m)));
                test.push(if m == L { format!("uint64_t(h{n}) <= uint64_t({size})") } else { format!("uint(h{n}) <= {size}") });
            } else {
                self.kind(L);
                self.n += 1;
                let k = self.n;
                let sum: String = rest.iter().map(|(e, minus)| { let v = self.as_(e, L); format!(" {} {v}", if *minus { "-" } else { "+" }) }).collect();
                writeln!(self.out, "int64_t b{k} = 0L{sum};").unwrap();
                test.push(format!("int64_t(i{n}) + b{k} >= 0L && int64_t(h{n}) + b{k} <= int64_t({size})"));
            }
        }
        if m == L && !inside {
            test.push(format!("i{n} >= -2147483648L && h{n} <= 2147483647L"));
        }
        test.dedup();
        let mut regs = vec![];
        walk(body, &mut |s| if let KS::Set(r, _) = s { if !regs.contains(r) { regs.push(*r) } }, &mut |_| {});
        writeln!(self.out, "if ({}) {{ bad_ = false; uint e{n}_ = e_, n{n}_ = n_; int x{n}_ = x_;", test.join(" && ")).unwrap();
        for r in &regs {
            let (t, name) = (self.reg_type(*r), self.reg(*r));
            writeln!(self.out, "{} o{n}_{r} = {name};", t.name()).unwrap();
        }
        let t = self.reg_type(var);
        let v = self.reg(var);
        self.quick = Some(q.iter().map(|x| (x.0, x.1)).collect());
        self.loops += 1;
        writeln!(self.out, "int c{n} = int(i{n}), d{n} = int(h{n});").unwrap();
        // A card with memory of its own waits long for a number, but many can be on their way: several rounds are written out, and what is left of the loop is one
        // more such piece, whose last rounds do not count. So neighbours with rows of different lengths go on together.
        let mut reads = 0;
        walk(body, &mut |_| {}, &mut |e| reads += matches!(e.k, KX::Load(..)) as u32);
        let straight = body.iter().all(|s| matches!(s, KS::Set(..) | KS::Fresh(_)));
        let many = if !self.ptx || !straight { 1 } else { match reads { 1..=4 => 8, 5..=8 => 4, _ => 1 } };
        let var_is = |x: String| format!("{} {v} = {};", t.name(), conv(&x, I, t));
        let mut rest = true;
        if many > 1 {
            writeln!(self.out, "for (; d{n} - c{n} >= {many}; c{n} += {many}) {{ for (int u{n} = 0; u{n} < {many}; u{n} += 1) {{ {}", var_is(format!("(c{n} + u{n})"))).unwrap();
            self.block(body);
            self.out.push_str("} }\n");
            let (mark, asked) = (self.out.len(), self.asked);
            writeln!(self.out, "if (c{n} < d{n}) {{ for (int u{n} = 0; u{n} < {many}; u{n} += 1) {{ bool on{n} = c{n} + u{n} < d{n}; {}", var_is(format!("(c{n} + u{n})"))).unwrap();
            self.mask = Some(format!("on{n}"));
            self.block(body);
            self.mask = None;
            self.out.push_str("} }\n");
            rest = self.asked != asked; // something could go wrong in a round that does not count
            if rest { self.out.truncate(mark); }
        }
        if rest {
            writeln!(self.out, "for (; c{n} < d{n}; c{n} += 1) {{ {}", var_is(format!("c{n}"))).unwrap();
            self.block(body);
            self.out.push_str("}\n");
        }
        self.loops -= 1;
        self.quick = None;
        writeln!(self.out, "if (bad_) {{ e_ = e{n}_; n_ = n{n}_; x_ = x{n}_;").unwrap();
        for r in &regs {
            let name = self.reg(*r);
            write!(self.out, " {name} = o{n}_{r};").unwrap();
        }
        writeln!(self.out, " }} else i{n} = h{n}; }}").unwrap();
    }
    /// `while n < limit and x * x + y * y <= 4: ...; n += 1`: a jump takes a card as long as several calculations. So four rounds go without one, and a variable knows from which
    /// of them on nothing counts any more. Only numbers that somebody reads after the loop are kept from changing then. The loop that follows does the last rounds.
    fn several(&mut self, c: &E, body: &[KS], r: Reg, limit: &E, n: u32) {
        const TIMES: u32 = 4;
        let mut plain = self.ptx && self.k.stage == Stage::Loop && self.team.is_none() && body.len() <= 12 && body.iter().all(|s| matches!(s, KS::Set(q, _) if self.k.regs[*q].len == 0));
        let mut look = |e: &KE| plain &= !matches!(e.k, KX::Load(..) | KX::Elem(..));
        c.deep(&mut look);
        walk(body, &mut |_| {}, &mut look);
        if !plain { return; }
        let mut kept: HashSet<Reg> = self.k.sums.iter().map(|s| s.reg).collect();
        let (mut all, mut mine): (HashMap<Reg, u32>, HashMap<Reg, u32>) = Default::default();
        walk(&self.k.body, &mut |_| {}, &mut |e| if let KX::Reg(q) = e.k { *all.entry(q).or_default() += 1 });
        c.deep(&mut |e| if let KX::Reg(q) = e.k { *mine.entry(q).or_default() += 1 });
        walk(body, &mut |_| {}, &mut |e| if let KX::Reg(q) = e.k { *mine.entry(q).or_default() += 1 });
        // inside of another loop the numbers may be needed again
        for (q, k) in &all { if self.loops > 0 || mine.get(q) != Some(k) { kept.insert(*q); } }
        kept.insert(r);
        let (mark, asked, name) = (self.out.len(), self.asked, self.reg(r));
        writeln!(self.out, "bool on{n} = true;\nwhile (on{n} && {name} < h{n} && uint(h{n}) - uint({name}) >= {TIMES}u) {{ for (int u{n} = 0; u{n} < {TIMES}; u{n} += 1) {{").unwrap();
        self.lower_limit = Some((r, limit.clone(), "true".into()));
        self.loops += 1;
        self.places.push(HashMap::new());
        let c = self.ex(c).0;
        self.lower_limit = None;
        writeln!(self.out, "on{n} = on{n} && {c};").unwrap();
        self.mask = Some(format!("on{n}"));
        self.masked = Some(kept);
        self.block(body);
        self.mask = None;
        self.masked = None;
        self.places.pop();
        self.loops -= 1;
        self.out.push_str("} }\n");
        if self.asked != asked { self.out.truncate(mark); return; } // something can go wrong in a round that does not count
        writeln!(self.out, "if (on{n})").unwrap();
    }
    /// Could the loops together make more rounds than allowed?
    fn many_rounds(&self, b: &[KS], outer: i128) -> bool {
        b.iter().any(|s| match s {
            KS::If(_, x, y) => self.many_rounds(x, outer) || self.many_rounds(y, outer),
            KS::For { lo, hi, step, body, .. } => {
                let (l, h) = (self.iv(lo), self.iv(hi));
                let n = ((h.1 - l.0).max(l.1 - h.0) / step.unsigned_abs().max(1) as i128).max(1);
                outer * n > ROUNDS || self.many_rounds(body, outer * n)
            }
            KS::While(..) => true,
            _ => false,
        })
    }

    fn body(&mut self) -> String {
        let b = &self.k.body;
        let mut decl = String::new();
        // variables of loops are declared there
        let mut loops = HashSet::new();
        walk(b, &mut |s| if let KS::For { var, .. } = s {
            loops.insert(*var);
        }, &mut |_| {});
        let mut used = HashSet::new();
        walk(b, &mut |s| match s {
            KS::Set(r, _) | KS::SetElem(r, ..) | KS::Fetch(r, ..) => {
                used.insert(*r);
            }
            KS::Tex(v, ..) => used.extend(v),
            _ => {}
        }, &mut |_| {});
        walk(b, &mut |_| {}, &mut |e| if let KX::Reg(r) | KX::Elem(r, _) = &e.k {
            used.insert(*r);
        });
        for r in 0..self.k.regs.len() {
            if !used.contains(&r) || loops.contains(&r) || self.k.axes.iter().any(|a| a.reg == r) || self.k.sums.iter().any(|s| s.reg == r) {
                continue;
            }
            let i = &self.k.regs[r];
            let t = self.reg_type(r);
            self.kind(t);
            let zero = match t { B => "false".to_string(), F | D => "0.0".into(), m => int_text(0, m) };
            if let Some(v) = &i.table {
                let v: Vec<String> = v.iter().map(|x| match x {
                    KX::Int(v) => int_text(*v, t),
                    KX::Float(v) => float_text(*v, t),
                    KX::Bool(v) => v.to_string(),
                    _ => unreachable!("a constant"),
                }).collect();
                writeln!(self.tables, "const {0} {1}[{2}] = {0}[{2}]({3});", t.name(), self.reg(r), i.len, v.join(", ")).unwrap();
            } else if let Some(n) = self.team.as_ref().and_then(|x| x.parts.get(&r)) {
                writeln!(decl, "{} {}[{n}];", t.name(), self.reg(r)).unwrap();
            } else if i.len > 0 && self.team.as_ref().is_some_and(|x| x.shared.contains(&r)) {
                writeln!(self.shared, "shared {} {}[{}];", t.name(), self.reg(r), i.len).unwrap();
            } else if i.len > 0 {
                writeln!(decl, "{} {}[{}];", t.name(), self.reg(r), i.len).unwrap();
            } else {
                writeln!(decl, "{} {} = {zero};", t.name(), self.reg(r)).unwrap();
            }
        }
        self.block(b);
        decl + &std::mem::take(&mut self.out)
    }

    // ---------------------------------------------------------------- the whole text

    fn whole(&mut self, body: String) -> String {
        let k = self.k;
        let mut o = String::from("#version 450\n");
        // expressions of the frame may need more helpers
        let mut frame = String::new();
        let axes: Vec<(String, M, String)> = k.axes.iter().map(|a| {
            let t = self.reg_type(a.reg);
            self.kind(t);
            (self.reg(a.reg), t, self.as_(&a.lo, t))
        }).collect();
        let sums: Vec<(String, M, KT, BinOp)> = k.sums.iter().map(|s| {
            let t = self.reg_type(s.reg);
            self.kind(t);
            (self.reg(s.reg), t, s.t, s.op)
        }).collect();
        for (n, t, kt, op) in &sums {
            let v = match (op, *t) {
                (BinOp::And, B) => "true".into(),
                (_, B) => "false".into(),
                (BinOp::Mul, F | D) => "1.0".into(),
                (BinOp::Min, F | D) => float_text(f64::INFINITY, *t),
                (BinOp::Max, F | D) => float_text(f64::NEG_INFINITY, *t),
                (_, F | D) => "0.0".into(),
                (BinOp::Mul, m) => int_text(1, m),
                (BinOp::Min, m) => int_text(kt.range().1.min(m.range().1), m),
                (BinOp::Max, m) => int_text(kt.range().0.max(m.range().0), m),
                (BinOp::And, m) => int_text(if kt.range().0 < 0 { -1 } else { kt.range().1 }, m),
                (_, m) => int_text(0, m),
            };
            writeln!(frame, "{} {n} = {v};", t.name()).unwrap();
        }
        let params: Vec<String> = axes.iter().map(|(n, t, _)| format!("{} {n}", t.name())).collect();
        writeln!(frame, "void it_({}) {{\n{body}}}", params.join(", ")).unwrap();
        if let Some(b) = &self.both { writeln!(frame, "void both_({}, {}, bool {}) {{\n{}}}", params[0], b.0, b.1, b.2).unwrap(); }
        let first: Vec<String> = axes.iter().enumerate().map(|(d, (_, t, lo))| format!("{lo} + {}(at_{d})", t.name())).collect();
        writeln!(frame, "void main() {{").unwrap();
        if self.helpers.contains("over") && !self.ptx {
            frame.push_str("if (err_[3] == w_[10]) return;\n"); // another group of this start was told to end
        }
        let n = axes.len();
        // short lists that the blocks add to: their memory starts with numbers that change nothing
        let collects: Vec<(usize, BinOp, M)> = self.collects.iter().map(|(b, x)| (*b, x.0, x.1)).collect();
        for (b, op, m) in &collects {
            let none = self.nothing(*op, *m, k.bufs[*b].leaves[0].t);
            writeln!(self.shared, "shared {} near{b}_[{COLLECT}];\nbool few{b}_ = false;", m.name()).unwrap();
            writeln!(frame, "few{b}_ = {}len{b} <= {COLLECT}u;\nif (few{b}_) for (uint c = gl_LocalInvocationIndex; c < len{b}; c += uint(GROUP)) near{b}_[c] = {none};", if self.ptx { "" } else { "NEAR && " }).unwrap();
        }
        if !collects.is_empty() { frame.push_str("barrier();\n"); }
        if self.team.is_some() {
            // a block for every iteration
            let size = |d: usize| format!("w_[{}]", 2 * d + 1);
            let outer: String = (1..n).map(|d| format!(" * {}", size(d))).collect();
            writeln!(frame, "uint t_ = gl_WorkGroupID.y * w_[8] + gl_WorkGroupID.x;\nif (t_ < (w_[1] - w_[0]){outer}) {{").unwrap();
            for d in (1..n).rev() { writeln!(frame, "uint at_{d} = t_ % {0}; t_ /= {0};", size(d)).unwrap(); }
            writeln!(frame, "uint at_0 = t_ + w_[0];\nit_({});\n}}", first.join(", ")).unwrap();
        } else if let Some(t) = self.gathered(&first) {
            frame.push_str(&t);
        } else if self.ptx && n == 1 && (!sums.is_empty() || !collects.is_empty()) && !k.body.iter().any(loops_inside) && body.len() < 1500 {
            // Pieces of GROUP iterations as below, but eight of them are written out: the numbers of all eight are on their way at the same time
            frame.push_str("uint g_ = (gl_WorkGroupID.y * w_[8] + gl_WorkGroupID.x) * w_[7], all_ = w_[1] - w_[0], c_ = 0u;\n");
            let (call, at) = (first.join(", "), frame.len());
            frame.push_str("while (c_ < w_[7]) {\n");
            writeln!(frame, "uint t_ = (g_ + c_) * uint(GROUP) + gl_LocalInvocationID.x;\nif (w_[7] - c_ >= 8u && t_ + 7u * uint(GROUP) < all_) {{\nfor (uint u_ = 0u; u_ < 8u; u_++) {{ uint at_0 = t_ + u_ * uint(GROUP) + w_[0]; it_({call}); }}\nc_ += 8u;\n}} else {{\nif (t_ >= all_) break;\nuint at_0 = t_ + w_[0];\nit_({call});\nc_ += 1u;\n}}\n}}").unwrap();
            if !collects.is_empty() {
                // Is there room for the list in the memory of the block? The answer is the same for every iteration: the loop is written twice, and nobody asks in there
                let work = frame.split_off(at);
                let few = |v: bool| collects.iter().map(|c| format!("few{}_ = {v};\n", c.0)).collect::<String>();
                let all: Vec<String> = collects.iter().map(|c| format!("few{}_", c.0)).collect();
                write!(frame, "if ({}) {{\n{}{work}}} else {{\n{}{work}}}\n", all.join(" && "), few(true), if collects.len() == 1 { few(false) } else { String::new() }).unwrap();
            }
        } else if flat(k) {
            // A group is GROUP iterations (64, see std/gpucard.h) that follow one another in memory, or w_[7] such pieces. Rows (ROWS 1): every row begins with a new piece, so
            // that the numbers of the row are the same for the whole group, and are calculated only once. Short rows (ROWS 0) follow one another
            // without gaps. The first iteration of a piece is found once for all threads, so that no thread has to divide.
            let size = |d: usize| format!("w_[{}]", 2 * d + 1);
            let last = n - 1;
            // Neighbours need almost the same numbers (a picture that is blurred, cells and those around them). So a thread takes RUN rows of its column: ptx.rs reads every
            // number once for all of them. Not RUN numbers of a row: then the threads next to each other would read places that are far apart, which took longer than reading
            // every number again. `run_` says which iterations these are, and that they are smaller than the end of the loop. cyg_blocks in gpu.h counts the blocks.
            let run = self.run && n > 1 && sums.is_empty() && collects.is_empty();
            if run {
                let d = last - 1;
                let end = if let KX::Int(0) = &k.axes[d].lo.k { self.as_(&k.axes[d].hi, U) } else { "0u".into() };
                writeln!(frame, "#if ROWS\nif (w_[7] == {RUN}u) {{\nuint t_ = gl_WorkGroupID.y * w_[8] + gl_WorkGroupID.x, per_ = ({0} + uint(GROUP) - 1u) / uint(GROUP);\nuint at_{last} = t_ % per_ * uint(GROUP) + gl_LocalInvocationID.x; t_ /= per_;", size(last)).unwrap();
                if d == 0 {
                    writeln!(frame, "uint end_ = w_[1], at_0 = t_ * {RUN}u + w_[0];").unwrap();
                } else {
                    writeln!(frame, "uint end_ = {}, many_ = (end_ + {RUN}u - 1u) / {RUN}u, at_{d} = t_ % many_ * {RUN}u; t_ /= many_;", size(d)).unwrap();
                    for c in (1..d).rev() { writeln!(frame, "uint at_{c} = t_ % {0}; t_ /= {0};", size(c)).unwrap(); }
                    frame.push_str("uint at_0 = t_ + w_[0];\n");
                }
                writeln!(frame, "if (at_{last} < {} && at_0 < w_[1] && at_{d} < end_) {{\nif (end_ - at_{d} >= {RUN}u) {{\nrun_(at_{d}, {RUN}u, {end});", size(last)).unwrap();
                for u in 0..RUN {
                    let call: Vec<String> = axes.iter().enumerate().map(|(c, (_, t, lo))| if c == d { format!("{lo} + {}(at_{c} + {u}u)", t.name()) } else { first[c].clone() }).collect();
                    writeln!(frame, "it_({});", call.join(", ")).unwrap();
                }
                writeln!(frame, "run_(at_{d}, 0u, 0u);\n}} else while (at_{d} < end_) {{ it_({}); at_{d}++; }}\n}}\n}} else {{\n#else\n{{\n#endif", first.join(", ")).unwrap();
            }
            let both = self.both.is_some();
            if let Some((.., long)) = &self.both {
                // a thread takes two neighbours (pair.rs). Without a second one it takes the first one twice, and writes once
                writeln!(frame, "if (w_[7] == 2u && ({2})) {{\nuint t_ = ((gl_WorkGroupID.y * w_[8] + gl_WorkGroupID.x) * uint(GROUP) + gl_LocalInvocationID.x) * 2u, all_ = w_[1] - w_[0];\nif (t_ < all_) {{ bool two_ = all_ - t_ > 1u; uint at_0 = t_ + w_[0]; {0} a_ = {1}; at_0 = two_ ? at_0 + 1u : at_0; both_(a_, {1}, two_); }}\n}} else {{", axes[0].1.name(), first[0], long).unwrap();
            }
            frame.push_str("uint g_ = (gl_WorkGroupID.y * w_[8] + gl_WorkGroupID.x) * w_[7], all_ = w_[1] - w_[0];\n");
            if n > 1 {
                let outer: String = (1..last).map(|d| format!(" * {}", size(d))).collect();
                writeln!(frame, "#if ROWS\nuint per_ = ({0} + uint(GROUP) - 1u) / uint(GROUP); all_ *= per_{outer};\n#else\nall_ *= {0}{outer};\n#endif", size(last)).unwrap();
            }
            frame.push_str("for (uint c_ = 0u; c_ < w_[7]; c_++) {\nuint t_ = g_ + c_;\n");
            if n > 1 {
                writeln!(frame, "#if ROWS\nif (t_ >= all_) break;\nuint at_{last} = (t_ % per_) * uint(GROUP) + gl_LocalInvocationID.x; t_ /= per_;\nif (at_{last} >= {}) continue;\n#else", size(last)).unwrap();
            }
            frame.push_str("t_ *= uint(GROUP);\nif (t_ + gl_LocalInvocationID.x >= all_) break;\n");
            if n > 1 {
                writeln!(frame, "uint at_{last} = t_ % {0} + gl_LocalInvocationID.x; t_ /= {0};\n#endif", size(last)).unwrap();
            } else {
                frame.push_str("t_ += gl_LocalInvocationID.x;\n");
            }
            for d in (1..last).rev() {
                writeln!(frame, "uint at_{d} = t_ % {0}; t_ /= {0};", size(d)).unwrap();
            }
            frame.push_str("uint at_0 = t_;\n");
            if n > 1 {
                frame.push_str("#if !ROWS\n");
                for d in (1..n).rev() {
                    writeln!(frame, "if ({0} >= uint(GROUP)) {{ if (at_{d} >= {0}) {{ at_{d} -= {0}; at_{1}++; }} }} else {{ at_{1} += at_{d} / {0}; at_{d} %= {0}; }}", size(d), d - 1).unwrap();
                }
                frame.push_str("#endif\n");
            }
            writeln!(frame, "at_0 += w_[0];\nit_({});\n}}", first.join(", ")).unwrap();
            if run || both { frame.push_str("}\n"); }
        } else {
            // the innermost loop runs along x
            let names = ["x", "y", "z"];
            for d in 0..n {
                writeln!(frame, "uint at_{d} = gl_GlobalInvocationID.{} + w_[{}];", names[n - 1 - d], 2 * d).unwrap();
            }
            let test: Vec<String> = (0..n).map(|d| format!("at_{d} < w_[{}]", 2 * d + 1)).collect();
            writeln!(frame, "if ({}) it_({});", test.join(" && "), first.join(", ")).unwrap();
        }
        if !collects.is_empty() { frame.push_str("barrier();\n"); }
        for (b, op, m) in &collects {
            let none = self.nothing(*op, *m, k.bufs[*b].leaves[0].t);
            let far = self.collected(*b, false, false, "c", "v", self.k.sp);
            writeln!(frame, "if (few{b}_) for (uint c = gl_LocalInvocationIndex; c < len{b}; c += uint(GROUP)) {{ {} v = near{b}_[c]; if (v != {none}) {far} }}", m.name()).unwrap();
        }
        self.join_sums(&mut frame, &sums);
        if k.opt.noted { frame.push_str(super::own::NOTED); } else
        { frame.push_str("if (e_ != 0xFFFFFFFFu && atomicCompSwap(err_[0], 0u, w_[9] | e_) == 0u) { err_[1] = uint(x_); err_[2] = n_; }\n"); }
        frame.push_str("}\n");
        if self.needs.long || self.needs.long_atomic {
            o.push_str("#extension GL_ARB_gpu_shader_int64 : require\n");
        }
        if self.needs.long_atomic {
            o.push_str("#extension GL_NV_shader_atomic_int64 : enable\n#extension GL_EXT_shader_atomic_int64 : enable\n");
        }
        if !sums.is_empty() {
            o.push_str("#extension GL_KHR_shader_subgroup_arithmetic : enable\n#extension GL_KHR_shader_subgroup_vote : enable\n");
        }
        o.push_str(match axes.len() {
            _ if flat(k) || self.team.is_some() => "layout(local_size_x = GROUP) in;\n",
            2 if self.ptx => "layout(local_size_x = 16, local_size_y = 16) in;\n",
            2 => "layout(local_size_x = 8, local_size_y = 8) in;\n",
            _ => "layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;\n",
        });
        let words = self.word_at(k.words.len());
        // for those who look at the text
        let names: Vec<String> = (0..k.words.len()).filter(|w| !k.words[*w].name.is_empty()).map(|w| format!("{} {}", self.word_at(w), k.words[w].name.replace(|c: char| !c.is_ascii_graphic(), "?"))).collect();
        if !names.is_empty() {
            writeln!(o, "// w_: {}", names.join(", ")).unwrap();
        }
        writeln!(o, "layout(location = 0) uniform uint w_[{words}];").unwrap();
        let mut binding = 0;
        for (b, x) in k.bufs.iter().enumerate() {
            let _ = x;
            writeln!(o, "layout(std430, binding = SLOT + {binding}) {}buffer B{b} {{ uint b{b}[]; }}; // {}", if self.p.writes[b] { "" } else { "readonly " }, x.name.chars().filter(|c| c.is_ascii_graphic()).collect::<String>()).unwrap();
            writeln!(o, "#define len{b} w_[{}]", HEAD + b).unwrap();
            binding += 1;
        }
        for (b, _) in &self.views {
            writeln!(o, "layout(std430, binding = SLOT + {binding}) buffer L{b} {{ uint64_t l{b}[]; }};").unwrap();
            binding += 1;
        }
        writeln!(o, "layout(std430, binding = SLOT + {binding}) coherent volatile buffer Err {{ uint err_[]; }};").unwrap();
        if !sums.is_empty() {
            writeln!(o, "layout(std430, binding = SLOT + {}) buffer Red {{ uvec2 red_[]; }};", binding + 1).unwrap();
            for (j, (_, t, ..)) in sums.iter().enumerate() {
                writeln!(o, "shared {} part{j}_[GROUP];", if *t == B { "uint" } else { t.name() }).unwrap();
            }
        }
        // the number of the first wrong place in the order of the text, the index that was wrong and the length of the list; the rounds of all loops
        o.push_str("uint e_ = 0xFFFFFFFFu; int x_ = 0; uint n_ = 0u; int turn_ = 0, seen_ = 0; bool bad_ = false;\n");
        if k.opt.noted { o.push_str(super::own::NOTE); }
        o.push_str(&self.shared);
        o.push_str(&helpers(&self.helpers));
        o.push_str(&self.tables);
        o.push_str(&frame);
        o
    }

    /// The text of a drawing shader. A mistake cannot be reported: a pixel with one becomes magenta.
    fn picture(&mut self, body: String) -> String {
        let k = self.k;
        let mut o = String::from("#version 450\n");
        if self.needs.long {
            o.push_str("#extension GL_ARB_gpu_shader_int64 : require\n");
        }
        if body.contains("ARB") {
            o.push_str("#extension GL_ARB_shader_draw_parameters : require\n");
        }
        for d in &k.decl {
            o.push_str(d);
            o.push('\n');
        }
        for (b, x) in k.bufs.iter().enumerate() {
            let n = x.size.max(4) / 4;
            // the lists of both functions of a program need numbers of their own
            writeln!(o, "layout(std430, binding = {}) readonly buffer {}_list {{ uint b{b}[]; }};", if k.stage == Stage::Vertex { b } else { b + 8 }, x.name.chars().filter(|c| c.is_ascii_alphanumeric() || *c == '_').collect::<String>().trim_matches('_')).unwrap();
            // the length of a list whose elements are smaller than a word is a multiple of 4 bytes
            writeln!(o, "#define len{b} (uint(b{b}.length()){})", if x.size < 4 { format!(" * {}u", 4 / x.size) } else if n > 1 { format!(" / {n}u") } else { String::new() }).unwrap();
        }
        if !self.sites.is_empty() {
            o.push_str("uint e_ = 0xFFFFFFFFu; int x_ = 0; uint n_ = 0u; int turn_ = 0, seen_ = 0; bool bad_ = false;\n");
        }
        // nobody watches the time of a drawing
        let clock: String = helpers(&self.helpers).lines().map(|l| if l.starts_with("bool over(") { "bool over(int k) { turn_ += k; return turn_ > 1048576; }\n".into() } else { format!("{l}\n") }).collect();
        o.push_str(&clock);
        o.push_str(&self.tables);
        let first = k.decl.iter().find_map(|d| d.strip_prefix("layout(location = 0) out vec4 ")).map(|d| d.trim_end_matches(';').to_string());
        match first {
            Some(f) if !self.sites.is_empty() => {
                writeln!(o, "void draw_() {{\n{body}}}\nvoid main() {{\ndraw_();\nif (e_ != 0xFFFFFFFFu) {f} = vec4(1.0, 0.0, 1.0, 1.0);\n}}").unwrap();
            }
            _ => writeln!(o, "void main() {{\n{body}}}").unwrap(),
        }
        o
    }

    /// The results of a group: one number for each variable. Several groups are joined by the processor.
    fn join_sums(&mut self, o: &mut String, sums: &[(String, M, KT, BinOp)]) {
        if sums.is_empty() {
            return;
        }
        let mut wave = String::new();
        for (n, t, _, op) in sums {
            let f = match (op, *t) {
                (_, L | UL | D) => continue,
                (BinOp::And, B) => { writeln!(wave, "{n} = subgroupAll({n});").unwrap(); continue }
                (BinOp::Or, B) => { writeln!(wave, "{n} = subgroupAny({n});").unwrap(); continue }
                (BinOp::Xor, B) => { writeln!(wave, "{n} = (subgroupAdd(uint({n})) & 1u) == 1u;").unwrap(); continue }
                (BinOp::Add, _) => "subgroupAdd",
                (BinOp::Mul, _) => "subgroupMul",
                (BinOp::Min, _) => "subgroupMin",
                (BinOp::Max, _) => "subgroupMax",
                (BinOp::And, _) => "subgroupAnd",
                (BinOp::Or, _) => "subgroupOr",
                _ => "subgroupXor",
            };
            writeln!(wave, "{n} = {f}({n});").unwrap();
        }
        // 64-bit numbers have no such function: the threads of the group are added up one by one
        let slow = sums.iter().any(|s| matches!(s.1, L | UL | D));
        let whole = sums.iter().any(|(_, t, _, op)| matches!(t, I | U) && matches!(op, BinOp::Add | BinOp::Mul));
        if !slow && !whole {
            writeln!(o, "#ifdef GL_KHR_shader_subgroup_arithmetic\n{wave}uint slot_ = gl_SubgroupID, many_ = gl_NumSubgroups; bool put_ = subgroupElect();\n#else\nuint slot_ = gl_LocalInvocationIndex, many_ = uint(GROUP); bool put_ = true;\n#endif").unwrap();
        } else {
            o.push_str("uint slot_ = gl_LocalInvocationIndex, many_ = uint(GROUP); bool put_ = true;\n");
        }
        o.push_str("if (put_) {");
        for (j, (n, t, ..)) in sums.iter().enumerate() {
            write!(o, " part{j}_[slot_] = {};", if *t == B { format!("uint({n})") } else { n.clone() }).unwrap();
        }
        writeln!(o, " }}\nbarrier();\nif (gl_LocalInvocationIndex == 0u) {{ uint at_ = (gl_WorkGroupID.z * gl_NumWorkGroups.y + gl_WorkGroupID.y) * gl_NumWorkGroups.x + gl_WorkGroupID.x;").unwrap();
        for (j, (_, t, kt, op)) in sums.iter().enumerate() {
            // a sum of 64 short numbers may need more bits
            let m = match (t, op) { (I | U, BinOp::Add | BinOp::Mul) => L, (B, _) => U, _ => *t };
            self.kind(m);
            let get = |i: &str| conv(&format!("part{j}_[{i}]"), if *t == B { U } else { *t }, m);
            let f = match (op, *t) { (BinOp::And, B) => format!("s{j} & {}", get("i")), (BinOp::Or, B) => format!("s{j} | {}", get("i")), (BinOp::Xor, B) => format!("s{j} ^ {}", get("i")),
                (BinOp::Add | BinOp::Mul, L | UL) => {
                    let s = self.site(Fault::Overflow, self.k.sp);
                    let f = self.help(match (op, m) { (BinOp::Add, L) => "addL", (BinOp::Add, _) => "addUL", (_, L) => "mulL", _ => "mulUL" });
                    format!("{f}(s{j}, {}, {s})", get("i"))
                }
                _ => self.simple(*op, m, &format!("s{j}"), &get("i")) };
            let raw = match m { F => format!("uvec2(floatBitsToUint(s{j}), 0u)"), D => format!("unpackDouble2x32(s{j})"), L | UL => format!("unpackUint2x32(uint64_t(s{j}))"), _ => {
                // the sign fills the upper half
                if kt.range().0 < 0 { format!("uvec2(uint(s{j}), uint(s{j} >> 31))") } else { format!("uvec2(s{j}, 0u)") }
            } };
            writeln!(o, "{ty} s{j} = {}; for (uint i = 1u; i < many_; i++) s{j} = {f};\nred_[(at_ + w_[6]) * {}u + {j}u] = {raw};", get("0"), sums.len(), ty = m.name()).unwrap();
        }
        o.push_str("}\n");
    }
}

/// What the runtime puts in front (std/gpu.h): start and end of each dimension, the first place for sums, pieces for a group, groups in a row,
/// the number of the program for errors, and that of the start
pub const HEAD: usize = 11;
/// ... and the lengths of the lists
pub fn head(k: &Kernel) -> u32 {
    (HEAD + k.bufs.len()) as u32
}

fn double_name(f: &str) -> &'static str {
    match f {
        "sin" => "sinD", "cos" => "cosD", "tan" => "tanD", "asin" => "asinD", "acos" => "acosD", "atan" => "atanD", "atan2" => "atan2D", "sinh" => "sinhD", "cosh" => "coshD",
        "tanh" => "tanhD", "exp" => "expD", "exp2" => "exp2D", "expm1" => "expm1D", "log" => "logD", "log2" => "log2D", "log10" => "log10D", "log1p" => "log1pD", "pow" => "powD",
        "round" => "roundD", "fmod" => "fmodD", "cbrt" => "cbrtD", "copysign" => "copysignD", "asinh" => "asinhD", "acosh" => "acoshD", _ => "atanhD",
    }
}
fn double_parts(f: &str) -> &'static [&'static str] {
    match f {
        "sin" | "cos" | "tan" => &["trigD"],
        "asin" | "acos" | "atan2" => &["atanD", "atan2D"],
        "sinh" | "cosh" | "tanh" | "exp2" | "expm1" => &["expD"],
        "log2" | "log10" | "log1p" | "asinh" | "acosh" | "atanh" => &["logD"],
        "pow" | "cbrt" => &["logD", "expD"],
        _ => &[],
    }
}

/// The text of the helper functions that are used, in an order in which they can be defined
fn helpers(used: &BTreeSet<&'static str>) -> String {
    let (mut used, mut o) = (used.clone(), String::new());
    // from the last to the first: one may call those before it
    for (n, text) in HELPERS.iter().rev() {
        if used.contains(n) {
            used.extend(HELPERS.iter().map(|h| h.0).filter(|m| m != n && [" ", "(", "!"].iter().any(|c| text.contains(&format!("{c}{m}(")))));
        }
    }
    for (n, text) in HELPERS {
        if used.contains(n) {
            o.push_str(text);
            o.push('\n');
        }
    }
    o
}

/// Can this expression note a mistake?
fn notes(text: &str) -> bool {
    HELPERS.iter().any(|(n, t)| t.contains("uint s") && text.contains(&format!("{n}(")))
}

/// About how many operations an iteration takes, for the choice between card and processor when the program runs (std/gpu.h)
pub fn effort(b: &[KS]) -> u32 {
    let (mut n, mut m) = (0u32, 0u32);
    walk(b, &mut |s| n += !matches!(s, KS::Fresh(_) | KS::Stop | KS::Break | KS::Continue) as u32, &mut |e| m += match &e.k {
        KX::Int(_) | KX::Float(_) | KX::Bool(_) | KX::Reg(_) | KX::Word(_) | KX::Len(_) | KX::Num(_) => 0,
        KX::Fun("min" | "max" | "abs" | "floor" | "fma", _) => 1,
        KX::Fun(..) => 12,
        KX::Bin(BinOp::Div | BinOp::FloorDiv | BinOp::Mod, ..) => 5,
        _ => 1,
    });
    (n + m).max(1)
}

const HELPERS: &[(&str, &str)] = &[
    // ---- places in lists: i as in Python, n elements; always the number of an element
    ("atU", "uint atU(uint i, uint n, uint s) { if (i >= n) { if (s < e_) { e_ = s; x_ = int(i); n_ = n; } } return min(i, max(n, 1u) - 1u); }"),
    ("atI", "uint atI(int i, uint n, uint s) { uint k = uint(i + (int(n) & (i >> 31))); if (k >= n) { if (s < e_) { e_ = s; x_ = i; n_ = n; } } return min(k, max(n, 1u) - 1u); }"),
    ("atUL", "uint atUL(uint64_t i, uint n, uint s) { if (i >= uint64_t(n)) { if (s < e_) { e_ = s; x_ = 2147483647; n_ = n; } } return min(uint(i), max(n, 1u) - 1u); }"),
    ("atL", "uint atL(int64_t i, uint n, uint s) { uint64_t k = uint64_t(i < 0L ? i + int64_t(n) : i); if (k >= uint64_t(n)) { if (s < e_) { e_ = s; x_ = int(i); n_ = n; } } return min(uint(k), max(n, 1u) - 1u); }"),
    // ... in the quick copy of a loop: it only notes that one was wrong
    ("tryU", "uint tryU(uint i, uint n) { bad_ = bad_ || i >= n; return min(i, max(n, 1u) - 1u); }"),
    ("tryI", "uint tryI(int i, uint n) { uint k = uint(i + (int(n) & (i >> 31))); bad_ = bad_ || k >= n; return min(k, max(n, 1u) - 1u); }"),
    ("tryUL", "uint tryUL(uint64_t i, uint n) { bad_ = bad_ || i >= uint64_t(n); return min(uint(i), max(n, 1u) - 1u); }"),
    ("tryL", "uint tryL(int64_t i, uint n) { uint64_t k = uint64_t(i < 0L ? i + int64_t(n) : i); bad_ = bad_ || k >= uint64_t(n); return min(uint(k), max(n, 1u) - 1u); }"),
    ("wideI", "uvec2 wideI(int v) { return uvec2(uint(v), uint(v >> 31)); }"),
    // ... and for writing: ok becomes false when there is no such element
    ("putU", "uint putU(uint i, uint n, uint s, inout bool ok) { if (i >= n) ok = false; return atU(i, n, s); }"),
    ("putI", "uint putI(int i, uint n, uint s, inout bool ok) { if (uint(i + (int(n) & (i >> 31))) >= n) ok = false; return atI(i, n, s); }"),
    ("putUL", "uint putUL(uint64_t i, uint n, uint s, inout bool ok) { if (i >= uint64_t(n)) ok = false; return atUL(i, n, s); }"),
    ("putL", "uint putL(int64_t i, uint n, uint s, inout bool ok) { if (i < -int64_t(n) || i >= int64_t(n)) ok = false; return atL(i, n, s); }"),
    // ---- k more rounds: is it too long? The processor watches the time, see std/gpu.h: a card that is busy for two seconds would be reset. A number
    // from the processor is seen only where the card has not looked before, so every look goes to another line of the cache.
    ("over", "bool over(int k) { turn_ += k; if (turn_ >> 16 == seen_) return false; seen_ = turn_ >> 16; if (turn_ <= 134217728 && int(err_[16u + uint(seen_ & 2047) * 16u] - w_[10]) < 0) return false; err_[3] = w_[10]; return true; }"),
    ("allOver", "shared int told_[1]; bool allOver(int k) { barrier(); if (gl_LocalInvocationIndex == 0u) told_[0] = over(k) ? 1 : 0; barrier(); return told_[0] != 0; }"),
    // ---- 64 bits are compared in halves: AMD's driver of 2026 makes a wrong program of `5L == x && y < z` in some loops
    ("eqL", "bool eqL(int64_t a, int64_t b) { uvec2 p = unpackUint2x32(uint64_t(a)), q = unpackUint2x32(uint64_t(b)); return p.x == q.x && p.y == q.y; }"),
    ("eqUL", "bool eqUL(uint64_t a, uint64_t b) { uvec2 p = unpackUint2x32(a), q = unpackUint2x32(b); return p.x == q.x && p.y == q.y; }"),
    ("noneL", "bool noneL(int64_t a) { uvec2 p = unpackUint2x32(uint64_t(a)); return (p.x | p.y) == 0u; }"),
    ("noneUL", "bool noneUL(uint64_t a) { uvec2 p = unpackUint2x32(a); return (p.x | p.y) == 0u; }"),
    // ---- remainders of numbers that are close to the divisor
    ("wrapU", "uint wrapU(uint a, uint n) { return a >= n ? a - n : a; }"),
    ("wrapI", "int wrapI(int a, int n) { return a < 0 ? a + n : a; }"),
    // ---- numbers that must fit
    ("inside", "int64_t inside(int64_t v, int64_t lo, int64_t hi, uint s) { if (v < lo || v > hi) e_ = min(e_, s); return v; }"),
    ("insideI", "int insideI(int v, int lo, int hi, uint s) { if (v < lo || v > hi) e_ = min(e_, s); return v; }"),
    ("belowU", "uint belowU(uint v, uint hi, uint s) { if (v > hi) e_ = min(e_, s); return v; }"),
    ("belowUL", "uint64_t belowUL(uint64_t v, uint64_t hi, uint s) { if (v > hi) e_ = min(e_, s); return v; }"),
    ("wholeF", "float wholeF(float v, uint s) { if (!(abs(v) < 9223372036854775808.0)) e_ = min(e_, s); return v; }"),
    ("wholeD", "double wholeD(double v, uint s) { if (!(abs(v) < 9223372036854775808.0lf)) e_ = min(e_, s); return v; }"),
    ("toI", "int toI(float v, uint s) { if (!(abs(v) < 2147483648.0)) { e_ = min(e_, s); v = 0.0; } return int(v); }"),
    ("toU", "uint toU(float v, uint s) { if (!(v > -1.0 && v < 4294967296.0)) { e_ = min(e_, s); v = 0.0; } return uint(max(v, 0.0)); }"),
    ("toID", "int toID(double v, uint s) { if (!(v > -2147483649.0lf && v < 2147483648.0lf)) { e_ = min(e_, s); v = 0.0lf; } return int(v); }"),
    ("toUD", "uint toUD(double v, uint s) { if (!(v > -1.0lf && v < 4294967296.0lf)) { e_ = min(e_, s); v = 0.0lf; } return uint(max(v, 0.0lf)); }"),
    // (sums of signed numbers may be taken to never overflow by the driver: these are unsigned)
    ("addI", "int addI(int a, int b, uint s) { int r = int(uint(a) + uint(b)); if (((a ^ r) & (b ^ r)) < 0) e_ = min(e_, s); return r; }"),
    ("subI", "int subI(int a, int b, uint s) { int r = int(uint(a) - uint(b)); if (((a ^ b) & (a ^ r)) < 0) e_ = min(e_, s); return r; }"),
    ("mulI", "int mulI(int a, int b, uint s) { int h, l; imulExtended(a, b, h, l); if (h != (l >> 31)) e_ = min(e_, s); return l; }"),
    ("addU", "uint addU(uint a, uint b, uint s) { uint r = a + b; if (r < a) e_ = min(e_, s); return r; }"),
    ("subU", "uint subU(uint a, uint b, uint s) { if (a < b) e_ = min(e_, s); return a - b; }"),
    ("mulU", "uint mulU(uint a, uint b, uint s) { uint h, l; umulExtended(a, b, h, l); if (h != 0u) e_ = min(e_, s); return l; }"),
    ("addL", "int64_t addL(int64_t a, int64_t b, uint s) { int64_t r = int64_t(uint64_t(a) + uint64_t(b)); if (((a ^ r) & (b ^ r)) < 0L) e_ = min(e_, s); return r; }"),
    ("subL", "int64_t subL(int64_t a, int64_t b, uint s) { int64_t r = int64_t(uint64_t(a) - uint64_t(b)); if (((a ^ b) & (a ^ r)) < 0L) e_ = min(e_, s); return r; }"),
    ("absUL", "uint64_t absUL(int64_t a) { return a < 0L ? 0UL - uint64_t(a) : uint64_t(a); }"),
    // exact, from products of the halves
    ("mulUL", "uint64_t mulUL(uint64_t a, uint64_t b, uint s) { uvec2 p = unpackUint2x32(a), q = unpackUint2x32(b); uint64_t m = uint64_t(p.y) * uint64_t(q.x) + uint64_t(p.x) * uint64_t(q.y), r = uint64_t(p.x) * uint64_t(q.x) + (m << 32); if ((p.y != 0u && q.y != 0u) || unpackUint2x32(m).y != 0u || r < (m << 32)) e_ = min(e_, s); return r; }"),
    ("mulL", "int64_t mulL(int64_t a, int64_t b, uint s) { uint64_t r = mulUL(absUL(a), absUL(b), s); if (r > ((a < 0L) != (b < 0L) ? 9223372036854775808UL : 9223372036854775807UL)) e_ = min(e_, s); return int64_t(uint64_t(a) * uint64_t(b)); }"),
    ("addUL", "uint64_t addUL(uint64_t a, uint64_t b, uint s) { uint64_t r = a + b; if (r < a) e_ = min(e_, s); return r; }"),
    ("subUL", "uint64_t subUL(uint64_t a, uint64_t b, uint s) { if (a < b) e_ = min(e_, s); return a - b; }"),
    ("shlL", "int64_t shlL(int64_t a, int64_t n, uint s, uint t) { if (n < 0L) { e_ = min(e_, t); n = 0L; } if (n > 62L) { if (!noneL(a)) e_ = min(e_, s); n = 62L; } int64_t r = a << int(n); if (!eqL(r >> int(n), a)) e_ = min(e_, s); return r; }"),
    ("powL", "int64_t powL(int64_t a, int64_t n, uint s, uint t) { if (n < 0L) { e_ = min(e_, t); n = 0L; } int64_t r = 1L; for (int k = 0; k < 64 && n > 0L; k++) { if ((int(n) & 1) == 1) r = mulL(r, a, s); n >>= 1; if (n > 0L) a = mulL(a, a, s); } return r; }"),
    ("squareI", "int squareI(int a) { return a * a; }"),
    // ---- division that rounds down. GLSL leaves % and the rounding of / open for negative numbers (Mesa differs from AMD): only with unsigned ones
    ("divU", "uint divU(uint a, uint b, uint s) { if (b == 0u) { e_ = min(e_, s); b = 1u; } return a / b; }"),
    ("modU", "uint modU(uint a, uint b, uint s) { if (b == 0u) { e_ = min(e_, s); b = 1u; } return a % b; }"),
    ("divUL", "uint64_t divUL(uint64_t a, uint64_t b, uint s) { if (noneUL(b)) { e_ = min(e_, s); b = 1UL; } return a / b; }"),
    ("modUL", "uint64_t modUL(uint64_t a, uint64_t b, uint s) { if (noneUL(b)) { e_ = min(e_, s); b = 1UL; } return a % b; }"),
    ("divI", "int divI(int a, int b, uint s) { if (b == 0) { e_ = min(e_, s); b = 1; } uint p = uint(abs(a)), q = uint(abs(b)); int r = int(p / q); if ((a ^ b) < 0) r = -r - (uint(r) * q != p ? 1 : 0); return r; }"),
    ("modI", "int modI(int a, int b, uint s) { if (b == 0) { e_ = min(e_, s); b = 1; } uint q = uint(abs(b)), r = uint(abs(a)) % q; if (r != 0u && (a ^ b) < 0) r = q - r; return b < 0 ? -int(r) : int(r); }"),
    ("divL", "int64_t divL(int64_t a, int64_t b, uint s) { if (noneL(b)) { e_ = min(e_, s); b = 1L; } uint64_t p = absUL(a), q = absUL(b), r = p / q; if ((a ^ b) >= 0L) return int64_t(r); return int64_t(0UL - r - (eqUL(r * q, p) ? 0UL : 1UL)); }"),
    ("modL", "int64_t modL(int64_t a, int64_t b, uint s) { if (noneL(b)) { e_ = min(e_, s); b = 1L; } uint64_t q = absUL(b), r = absUL(a) % q; if (!noneUL(r) && (a ^ b) < 0L) r = q - r; return b < 0L ? int64_t(0UL - r) : int64_t(r); }"),
    ("divOI", "int divOI(int a, int b, uint s, uint t) { if (b == -1 && a == -2147483647 - 1) e_ = min(e_, t); return divI(a, b, s); }"),
    ("divOL", "int64_t divOL(int64_t a, int64_t b, uint s, uint t) { if (eqL(b, -1L) && eqL(a, -9223372036854775807L - 1L)) e_ = min(e_, t); return divL(a, b, s); }"),
    ("divF", "float divF(float a, float b, uint s) { if (b == 0.0) e_ = min(e_, s); return a / b; }"),
    ("divD", "double divD(double a, double b, uint s) { if (b == 0.0lf) e_ = min(e_, s); return a / b; }"),
    ("modF", "float modF(float a, float b, uint s) { if (b == 0.0) e_ = min(e_, s); float r = a - b * trunc(a / b); if (r != 0.0 && (r < 0.0) != (b < 0.0)) r += b; return abs(r) >= abs(b) ? 0.0 : r; }"),
    ("modD", "double modD(double a, double b, uint s) { if (b == 0.0lf) e_ = min(e_, s); double r = a - b * trunc(a / b); if (r != 0.0lf && (r < 0.0lf) != (b < 0.0lf)) r += b; return abs(r) >= abs(b) ? 0.0lf : r; }"),
    ("floorF", "float floorF(float a, float b, uint s) { return roundEven((a - modF(a, b, s)) / b); }"),
    ("floorD", "double floorD(double a, double b, uint s) { return roundEven((a - modD(a, b, s)) / b); }"),
    ("rangeLen", "int64_t rangeLen(int64_t lo, int64_t hi, int64_t st, uint s) { if (noneL(st)) { e_ = min(e_, s); return 0L; } if (st > 0L) return lo < hi ? (hi - lo - 1L) / st + 1L : 0L; return lo > hi ? (lo - hi - 1L) / -st + 1L : 0L; }"),
    // ---- bits
    ("minL", "int64_t minL(int64_t a, int64_t b) { return b < a ? b : a; }"),
    ("maxL", "int64_t maxL(int64_t a, int64_t b) { return b > a ? b : a; }"),
    ("minUL", "uint64_t minUL(uint64_t a, uint64_t b) { return b < a ? b : a; }"),
    ("maxUL", "uint64_t maxUL(uint64_t a, uint64_t b) { return b > a ? b : a; }"),
    ("bitCountUL", "int bitCountUL(uint64_t a) { uvec2 u = unpackUint2x32(a); return bitCount(u.x) + bitCount(u.y); }"),
    ("highUL", "int highUL(uint64_t a) { uvec2 u = unpackUint2x32(a); return u.y != 0u ? findMSB(u.y) + 32 : findMSB(u.x); }"),
    ("lowU", "int lowU(uint a) { return a == 0u ? 64 : findLSB(a); }"),
    ("lowUL", "int lowUL(uint64_t a) { uvec2 u = unpackUint2x32(a); return u.x != 0u ? findLSB(u.x) : u.y != 0u ? findLSB(u.y) + 32 : 64; }"),
    // ---- f32
    ("squareF", "float squareF(float x) { return x * x; }"),
    ("powerF", "float powerF(float x, uint n) { float r = 1.0; for (; n != 0u; n >>= 1) { if ((n & 1u) != 0u) r *= x; x *= x; } return r; }"),
    ("sqrtF", "float sqrtF(float x, uint s) { if (x < 0.0) e_ = min(e_, s); return sqrt(x); }"),
    ("asinF", "float asinF(float x, uint s) { if (abs(x) > 1.0) e_ = min(e_, s); return asin(x); }"),
    ("acosF", "float acosF(float x, uint s) { if (abs(x) > 1.0) e_ = min(e_, s); return acos(x); }"),
    ("log2F", "float log2F(float x, uint s) { if (x <= 0.0) e_ = min(e_, s); return log2(x); }"),
    ("log10F", "float log10F(float x, uint s) { if (x <= 0.0) e_ = min(e_, s); return log2(x) * 0.30102999566398120; }"),
    ("log1pF", "float log1pF(float x) { return abs(x) < 0.01 ? x * (1.0 - x * (0.5 - x * (0.33333333 - 0.25 * x))) : log(1.0 + x); }"),
    ("expm1F", "float expm1F(float x) { return abs(x) < 0.01 ? x * (1.0 + x * (0.5 + x * (0.16666667 + x * 0.041666667))) : exp(x) - 1.0; }"),
    ("fmodF", "float fmodF(float a, float b) { float r = a - b * trunc(a / b); return abs(r) >= abs(b) ? 0.0 : r; }"),
    ("atan2F", "float atan2F(float y, float x) { return x == 0.0 && y == 0.0 ? 0.0 : atan(y, x); }"),
    ("powF", "float powF(float x, float y) { if (y == 0.0) return 1.0; if (x > 0.0) return pow(x, y); if (x == 0.0) return y > 0.0 ? 0.0 : uintBitsToFloat(0x7F800000u); float r = pow(-x, y); if (floor(y) != y) return uintBitsToFloat(0x7FC00000u); return mod(y, 2.0) == 1.0 ? -r : r; }"),
    ("raiseF", "float raiseF(float x, float y, uint s, uint t) { if (y == 0.0) return 1.0; if (x > 0.0) return pow(x, y); if (x == 0.0) { if (y < 0.0) e_ = min(e_, s); return 0.0; } if (floor(y) != y) e_ = min(e_, t); float r = pow(-x, y); return mod(y, 2.0) == 1.0 ? -r : r; }"),
    ("roundF", "float roundF(float x) { return sign(x) * floor(abs(x) + 0.5); }"),
    ("hypotF", "float hypotF(float x, float y) { return sqrt(x * x + y * y); }"),
    ("cbrtF", "float cbrtF(float x) { return x == 0.0 ? 0.0 : sign(x) * pow(abs(x), 0.33333333333); }"),
    ("copysignF", "float copysignF(float x, float y) { return uintBitsToFloat((floatBitsToUint(x) & 0x7FFFFFFFu) | (floatBitsToUint(y) & 0x80000000u)); }"),
    // ---- float: the driver has only + - * / and sqrt for 64 bits
    ("squareD", "double squareD(double x) { return x * x; }"),
    ("powerD", "double powerD(double x, uint n) { double r = 1.0lf; for (; n != 0u; n >>= 1) { if ((n & 1u) != 0u) r *= x; x *= x; } return r; }"),
    ("sqrtCD", "double sqrtCD(double x, uint s) { if (x < 0.0lf) e_ = min(e_, s); return sqrt(x); }"),
    ("expD", "double expD(double x) { if (x != x) return x; if (x > 709.78lf) return packDouble2x32(uvec2(0u, 0x7FF00000u)); if (x < -745.2lf) return 0.0lf; double n = roundEven(x * 1.4426950408889634lf); double r = (x - n * 0.693147180369123816490lf) - n * 1.90821492927058770002e-10lf; double p = 1.0lf; for (int k = 14; k > 0; k--) p = 1.0lf + p * r / double(k); int e = int(n), h = e / 2; return p * packDouble2x32(uvec2(0u, uint(h + 1023) << 20)) * packDouble2x32(uvec2(0u, uint(e - h + 1023) << 20)); }"),
    ("logD", "double logD(double x) { if (!(x > 0.0lf)) return x == 0.0lf ? packDouble2x32(uvec2(0u, 0xFFF00000u)) : packDouble2x32(uvec2(0u, 0x7FF80000u)); if (isinf(x)) return x; int e = 0; if (x < 2.3e-308lf) { x *= 18014398509481984.0lf; e = -54; } uvec2 u = unpackDouble2x32(x); e += int(u.y >> 20) - 1023; u.y = (u.y & 0xFFFFFu) | 0x3FF00000u; double m = packDouble2x32(u); if (m > 1.4142135623730951lf) { m *= 0.5lf; e++; } double t = (m - 1.0lf) / (m + 1.0lf), q = t * t, p = 0.0lf; for (int k = 23; k > 0; k -= 2) p = 1.0lf / double(k) + p * q; return double(e) * 1.90821492927058770002e-10lf + 2.0lf * t * p + double(e) * 0.693147180369123816490lf; }"),
    ("exp2D", "double exp2D(double x) { return expD(x * 0.69314718055994531lf); }"),
    ("expm1D", "double expm1D(double x) { if (abs(x) > 0.1lf) return expD(x) - 1.0lf; double p = 1.0lf; for (int k = 12; k > 1; k--) p = 1.0lf + p * x / double(k); return x * p; }"),
    ("log2D", "double log2D(double x) { return logD(x) * 1.4426950408889634lf; }"),
    ("log10D", "double log10D(double x) { return logD(x) * 0.43429448190325183lf; }"),
    ("log1pD", "double log1pD(double x) { double u = 1.0lf + x; return u == 1.0lf ? x : logD(u) * x / (u - 1.0lf); }"),
    ("powD", "double powD(double x, double y) { if (y == 0.0lf) return 1.0lf; if (x == 0.0lf) return y > 0.0lf ? 0.0lf : packDouble2x32(uvec2(0u, 0x7FF00000u)); double r = expD(y * logD(abs(x))); if (x > 0.0lf) return r; if (floor(y) != y) return packDouble2x32(uvec2(0u, 0x7FF80000u)); return y - 2.0lf * floor(y * 0.5lf) == 1.0lf ? -r : r; }"),
    ("raiseD", "double raiseD(double x, double y, uint s, uint t) { if (x == 0.0lf && y < 0.0lf) e_ = min(e_, s); if (x < 0.0lf && floor(y) != y) e_ = min(e_, t); return powD(x, y); }"),
    ("trigD", "dvec2 trigD(double x) { double n = roundEven(x * 0.63661977236758134lf); double r = ((x - n * 1.57079632673412561417lf) - n * 6.07710050630396597660e-11lf) - n * 2.02226624879595063154e-21lf; double z = r * r, s = 0.0lf, c = 0.0lf; for (int k = 21; k > 1; k -= 2) s = (1.0lf + s) * -z / double(k * (k - 1)); for (int k = 20; k > 0; k -= 2) c = (1.0lf + c) * -z / double(k * (k - 1)); s = r + r * s; c = 1.0lf + c; int q = int(n - 4.0lf * floor(n * 0.25lf)); return q == 0 ? dvec2(s, c) : q == 1 ? dvec2(c, -s) : q == 2 ? dvec2(-s, -c) : dvec2(-c, s); }"),
    ("sinD", "double sinD(double x) { return trigD(x).x; }"),
    ("cosD", "double cosD(double x) { return trigD(x).y; }"),
    ("tanD", "double tanD(double x) { dvec2 t = trigD(x); return t.x / t.y; }"),
    ("atanD", "double atanD(double x) { double a = abs(x), b = 0.0lf; if (a > 1.0lf) { a = 1.0lf / a; } int k = 0; if (a > 0.41421356237309503lf) { a = (a - 1.0lf) / (a + 1.0lf); b = 0.78539816339744828lf; } a = a / (1.0lf + sqrt(1.0lf + a * a)); double z = a * a, p = 0.0lf; for (int j = 25; j > 0; j -= 2) p = 1.0lf / double(j) - p * z; double r = b + 2.0lf * a * p; if (abs(x) > 1.0lf) r = 1.5707963267948966lf - r; return x < 0.0lf ? -r : r; }"),
    ("atan2D", "double atan2D(double y, double x) { if (x == 0.0lf && y == 0.0lf) return 0.0lf; if (abs(x) >= abs(y)) { double r = atanD(y / x); return x > 0.0lf ? r : y >= 0.0lf ? r + 3.1415926535897931lf : r - 3.1415926535897931lf; } double r = atanD(x / y); return y > 0.0lf ? 1.5707963267948966lf - r : -1.5707963267948966lf - r; }"),
    ("asinD", "double asinD(double x) { return atan2D(x, sqrt((1.0lf - x) * (1.0lf + x))); }"),
    ("acosD", "double acosD(double x) { return 2.0lf * atan2D(sqrt(1.0lf - x), sqrt(1.0lf + x)); }"),
    ("sinhD", "double sinhD(double x) { if (abs(x) < 0.5lf) { double z = x * x, p = 1.0lf; for (int k = 15; k > 1; k -= 2) p = 1.0lf + p * z / double(k * (k - 1)); return x * p; } double e = expD(x); return 0.5lf * (e - 1.0lf / e); }"),
    ("coshD", "double coshD(double x) { double e = expD(abs(x)); return 0.5lf * (e + 1.0lf / e); }"),
    ("tanhD", "double tanhD(double x) { if (abs(x) > 22.0lf) return sign(x); if (abs(x) < 0.1lf) { double z = x * x; return x * (1.0lf + z * (-1.0lf / 3.0lf + z * (2.0lf / 15.0lf + z * (-17.0lf / 315.0lf + z * (62.0lf / 2835.0lf + z * (-1382.0lf / 155925.0lf + z * (21844.0lf / 6081075.0lf))))))); } double e = expD(2.0lf * x); return (e - 1.0lf) / (e + 1.0lf); }"),
    ("asinhD", "double asinhD(double x) { double a = abs(x); double r = logD(a + sqrt(a * a + 1.0lf)); return x < 0.0lf ? -r : r; }"),
    ("acoshD", "double acoshD(double x) { return logD(x + sqrt(x * x - 1.0lf)); }"),
    ("atanhD", "double atanhD(double x) { return 0.5lf * logD((1.0lf + x) / (1.0lf - x)); }"),
    ("cbrtD", "double cbrtD(double x) { if (x == 0.0lf) return x; double a = abs(x), r = expD(logD(a) / 3.0lf); r -= (r * r * r - a) / (3.0lf * r * r); return x < 0.0lf ? -r : r; }"),
    ("roundD", "double roundD(double x) { return sign(x) * floor(abs(x) + 0.5lf); }"),
    ("fmodD", "double fmodD(double a, double b) { double r = a - b * trunc(a / b); return abs(r) >= abs(b) ? 0.0lf : r; }"),
    ("copysignD", "double copysignD(double x, double y) { uvec2 u = unpackDouble2x32(x), v = unpackDouble2x32(y); return packDouble2x32(uvec2(u.x, (u.y & 0x7FFFFFFFu) | (v.y & 0x80000000u))); }"),
];
