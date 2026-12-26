//! The C code that fetches memory ahead of time; ahead.rs tells what for. It computes values of later rounds without any effect: where the code of
//! the body would raise, the code here leaves the `do { } while (0)` around it.
use super::ahead::*;
use super::exprs::const_val;
use super::*;
use crate::ast::BinOp;

/// Lists of up to this many bytes are most likely near anyway. The processor works on several rounds of a short loop at once, which hides the way to
/// the farther parts of the cache; there it takes larger ones.
const NEAR: usize = 1 << 19;
/// The same for tables: a part of the cache
const NEAR_TABLE: &str = "cy_cache() / 4";
/// Elements of an inner list that are looked at
const FAN: u32 = 16;
/// A stack with up to this many elements is empty soon, or the round puts others on top: what is fetched for the element below is not worth the tests
const FEW: i64 = 8;
/// Elements of a ring buffer, and with it the furthest round
const RING: i64 = 32;
/// Rounds between the fetch of an inner list and its use where only those are fetched, see `beside`
const BESIDE: i64 = 48;

/// The environment variable CYPRA_AHEAD, for measurements and tests: `off`, or `always`, which takes every list and table for a large one, looks only a
/// few rounds ahead and tests that whatever is taken for an object is one. `beside` does the same for the code of `beside`, which `always` leaves out.
#[derive(Clone, Copy, PartialEq)]
enum Mode {
    Off,
    Auto,
    Always,
    Beside,
}
fn mode() -> Mode {
    static MODE: std::sync::OnceLock<Mode> = std::sync::OnceLock::new();
    *MODE.get_or_init(|| match std::env::var("CYPRA_AHEAD").as_deref() {
        Ok("off") => Mode::Off,
        Ok("always") => Mode::Always,
        Ok("beside") => Mode::Beside,
        _ => Mode::Auto,
    })
}

/// How many rounds ahead a loop looks that takes its elements from a stack. The farther below the top one lies, the longer the rounds may take until it has
/// its turn, since they add others. So whatever is needed of the next one is fetched at once, and the processor waits for it beside the round itself.
fn stack_distance(level: i64, top: i64) -> i64 {
    if level == 0 && top > 0 { 2 } else { 1 }
}

/// Names that are at hand while a step is written: computed values, and pointers that were tested
#[derive(Clone)]
struct Quiet {
    /// How many rounds from now
    dist: String,
    known: HashMap<String, String>,
    solid: HashSet<String>,
}
impl Quiet {
    fn new(dist: &str) -> Quiet {
        Quiet { dist: dist.into(), known: HashMap::new(), solid: HashSet::new() }
    }
}

/// Does the loop still run in a later round? The counter, its change in every round, the comparison and the limit; or a table and the place in it
enum Guard {
    Below(String, i64, &'static str, String),
    Table(String, String),
}
impl Guard {
    fn text(&self, dist: i64) -> String {
        match self {
            Guard::Below(i, by, op, end) => format!("{i} + {} {op} {end}", dist * by),
            Guard::Table(d, i) => format!("{i} + {dist} < {d}->used && {d}->ents[{i} + {dist}].hash"),
        }
    }
    /// The number of rounds that are left
    fn rounds(&self) -> String {
        match self {
            Guard::Below(i, 1, _, end) => format!("({end} - {i})"),
            Guard::Below(i, by, "<", end) => format!("(({end} - {i}) / {by})"),
            Guard::Below(i, by, _, end) => format!("(({i} - {end}) / {})", -by),
            Guard::Table(d, i) => format!("({d}->used - {i})"),
        }
    }
}

/// Where the chain of loads that leads to a step starts
enum Root {
    /// In a list or table that is the same in every round
    List(TE),
    /// In an object that the loop walks to
    Elem,
    Unknown,
}
/// The lists and tables whose size tells whether it is worth it to fetch something: with the largest number of elements of a list that is not, and the
/// bytes for each slot of a table
struct Roots {
    lists: Vec<(TE, usize)>,
    tables: Vec<(TE, usize)>,
    elems: bool,
    near: usize,
}
fn root(e: &TE) -> Root {
    match &e.k {
        TX::Index(b, _) if !varies(b) => Root::List((**b).clone()),
        TX::Index(b, _) | TX::Field(b, ..) | TX::EnvGet(b, ..) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::Num(b) | TX::Some(b) | TX::TupleGet(b, _) => root(b),
        TX::Op(_, v) => root(&v[0]),
        TX::Local(l) if *l >= LATER => Root::Elem,
        _ => Root::Unknown,
    }
}
fn kids(e: &mut TE) -> Vec<&mut TE> {
    match &mut e.k {
        TX::Num(a) | TX::Some(a) | TX::Unwrap(a, _) | TX::IsNone(a) | TX::Cast(a, _) | TX::Neg(a) | TX::Inv(a) | TX::Not(a) | TX::Truthy(a) | TX::Field(a, ..) | TX::TupleGet(a, _)
        | TX::EnvGet(a, ..) => vec![a],
        TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::And(a, b) | TX::Or(a, b) | TX::Index(a, b) => vec![a, b],
        TX::Cond(a, b, c) => vec![a, b, c],
        TX::Tuple(v) | TX::Op(_, v) | TX::New(_, v, _) => v.iter_mut().collect(),
        TX::Slice(a, p) => std::iter::once(&mut **a).chain(p.iter_mut().flatten().map(|x| &mut **x)).collect(),
        _ => vec![],
    }
}

impl Gen<'_> {
    // ---------------------------------------------------------------- values without effects

    /// Leaves when the object `x` of type `t` is missing.
    fn solid(&mut self, q: &mut Quiet, o: &mut String, x: &str, t: Ty) {
        if q.solid.insert(x.to_string()) {
            writeln!(o, "if (!{x}) break;").unwrap();
            let t = if let TyK::Opt(t) = self.k(t) { t } else { t };
            let header = matches!(self.k(t), TyK::List(_) | TyK::Dict(..) | TyK::Set(_)) || self.class_kind(t) == Some(crate::ast::ClassKind::Class) && !self.bare_class(t);
            if matches!(mode(), Mode::Always | Mode::Beside) && header {
                writeln!(o, "CY_AHEAD_CHECK({x});").unwrap();
            }
        }
    }
    /// C text of a value some rounds from now; statements that load it go to `o`.
    fn quiet_value(&mut self, q: &mut Quiet, later: &[Later], o: &mut String, e: &TE) -> String {
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::Str(_) => return self.ex_value(e),
            TX::Local(PLACE) => return "j_".into(),
            TX::Local(l) if *l < PLACE => return self.var(*l),
            TX::Global { id, .. } => return format!("g{id}"),
            _ => {}
        }
        let key = text(e);
        if let Some(x) = q.known.get(&key) {
            return x.clone();
        }
        let ct = self.cty(e.ty);
        let x = match &e.k {
            TX::Local(l) => {
                let d = q.dist.clone();
                match &later[(*l - LATER) as usize] {
                    Later::Count(x, TE { k: TX::Int(1), .. }) => format!("({ct})((u64){x} + {d})"),
                    Later::Count(x, by) => format!("({ct})((u64){x} + (u64){d} * (u64){})", self.quiet_value(q, later, o, by)),
                    Later::Moved(place, by) => {
                        let (x, by) = (self.quiet_value(q, later, o, place), self.quiet_value(q, later, o, by));
                        format!("({ct})((u64){x} + (u64){d} * (u64){by})")
                    }
                    Later::Elem(data, i, by) => format!("{data}[{i} + {d} * {by}]"),
                    Later::Entry(table, i, member) => format!("{table}->ents[{i} + {d}].{member}"),
                    Later::Run(x) => return x.clone(),
                    Later::Layer => return "k_".into(),
                    Later::Ring(x) => format!("{x}{d}) & {}]", RING - 1),
                }
            }
            TX::Num(x) => {
                let v = self.quiet_value(q, later, o, x);
                match (self.k(x.ty), self.k(e.ty)) {
                    (TyK::F64 | TyK::F32, TyK::Int(_)) => format!("({ct})cy_ahead_int({v})"),
                    _ => format!("({ct}){v}"),
                }
            }
            TX::Neg(x) if self.c.t.is_float(e.ty) => format!("-{}", self.quiet_value(q, later, o, x)),
            TX::Neg(x) => format!("({ct})(0 - (u64){})", self.quiet_value(q, later, o, x)),
            TX::Inv(x) => format!("({ct})~{}", self.quiet_value(q, later, o, x)),
            TX::Not(x) => format!("!{}", self.quiet_value(q, later, o, x)),
            TX::Truthy(x) => format!("{} != 0", self.quiet_value(q, later, o, x)),
            TX::IsNone(x) => {
                let v = self.quiet_value(q, later, o, x);
                format!("!{}", self.there(x.ty, &v))
            }
            TX::Some(x) => {
                let v = self.quiet_value(q, later, o, x);
                self.some(e.ty, &v)
            }
            TX::Unwrap(x, _) => {
                let v = self.quiet_value(q, later, o, x);
                if self.is_ptr(x.ty) {
                    self.solid(q, o, &v, x.ty);
                    return v;
                }
                writeln!(o, "if (!{}) break;", self.there(x.ty, &v)).unwrap();
                self.inner(x.ty, &v)
            }
            TX::Cast(x, _) => format!("({ct}){}", self.quiet_value(q, later, o, x)),
            TX::Bin(op, a, b) => {
                let (x, y) = (self.quiet_value(q, later, o, a), self.quiet_value(q, later, o, b));
                let by = if matches!(op, BinOp::FloorDiv | BinOp::Mod) && !varies(b) { self.inverse(b) } else { None };
                self.quiet_bin(*op, e.ty, &x, &y, by)
            }
            TX::Cmp(op, a, b) => {
                let (x, y) = (self.quiet_value(q, later, o, a), self.quiet_value(q, later, o, b));
                let wide = if self.c.t.is_float(a.ty) || self.c.t.is_float(b.ty) { "f64" } else { "i64" };
                if self.c.t.sh(a.ty) == self.c.t.sh(b.ty) { format!("{x} {} {y}", op.symbol()) } else { format!("({wide}){x} {} ({wide}){y}", op.symbol()) }
            }
            TX::And(a, b) => format!("{} & {}", self.quiet_value(q, later, o, a), self.quiet_value(q, later, o, b)),
            TX::Or(a, b) => format!("{} | {}", self.quiet_value(q, later, o, a), self.quiet_value(q, later, o, b)),
            TX::Cond(c, a, b) => {
                let (c, t) = (self.quiet_value(q, later, o, c), format!("q{}", self.id()));
                writeln!(o, "{ct} {t};").unwrap();
                for (head, x) in [(format!("if ({c})"), a), ("else".into(), b)] {
                    let mut part = String::new();
                    let v = self.quiet_value(&mut q.clone(), later, &mut part, x);
                    writeln!(o, "{head} {{\n{part}{t} = {v}; }}").unwrap();
                }
                q.known.insert(key, t.clone());
                return t;
            }
            TX::Tuple(v) | TX::New(_, v, _) => {
                // the hash of a key looks into all of its parts, so what is missing never becomes one
                let v: Vec<String> = v.iter().map(|x| self.quiet_key(q, later, o, x)).collect();
                format!("({ct}){{ {} }}", v.join(", "))
            }
            TX::TupleGet(x, i) => format!("{}.f{i}", self.quiet_value(q, later, o, x)),
            TX::Field(x, i, _) if self.is_struct(x.ty) => format!("{}.f{i}", self.quiet_value(q, later, o, x)),
            TX::Field(x, i, _) => {
                let v = self.quiet_value(q, later, o, x);
                self.solid(q, o, &v, x.ty);
                self.field_of(x.ty, *i, &v)
            }
            TX::EnvGet(x, item, k) => {
                let (v, (n, _)) = (self.quiet_value(q, later, o, x), self.env_type(*item));
                self.solid(q, o, &v, x.ty);
                format!("(({n}*){v})->c{k}")
            }
            TX::Index(d, k) if matches!(self.k(d.ty), TyK::Dict(..)) => {
                let (n, table, t) = (self.tname(d.ty), self.quiet_value(q, later, o, d), format!("q{}", self.id()));
                self.solid(q, o, &table, d.ty);
                let k = self.quiet_key(q, later, o, k);
                writeln!(o, "{n}E* {t} = {n}_ahead_find({table}, {k});\nif (!{t}) break;").unwrap();
                format!("{t}->val")
            }
            TX::Index(..) => self.quiet_place(q, later, o, e),
            TX::Slice(b, p) => {
                let v: Vec<String> = std::iter::once(b).chain(p.iter().flatten()).map(|x| self.quiet_value(q, later, o, x)).collect();
                let t = format!("q{}", self.id());
                writeln!(o, "CyS {t} = cy_ahead_slice({});\nif (!cy_s_has({t})) break;", v.join(", ")).unwrap();
                q.known.insert(key, t.clone());
                return t;
            }
            TX::Op("dict.entry", v) => {
                let (n, table, t) = (self.tname(v[0].ty), self.quiet_value(q, later, o, &v[0]), format!("q{}", self.id()));
                self.solid(q, o, &table, v[0].ty);
                let k = self.quiet_key(q, later, o, &v[1]);
                writeln!(o, "{n}E* {t} = {n}_ahead_find({table}, {k});").unwrap();
                format!("{t} ? {t} - {table}->ents : -1")
            }
            TX::Op("len", v) => {
                let x = self.quiet_value(q, later, o, &v[0]);
                self.solid(q, o, &x, v[0].ty);
                if matches!(self.k(v[0].ty), TyK::List(_)) { format!("CY_LEN({x})") } else { format!("{x}->count") }
            }
            TX::Op(n, v) => {
                let (x, y) = (self.quiet_value(q, later, o, &v[0]), self.quiet_value(q, later, o, &v[1]));
                format!("{x} {} {y} ? {x} : {y}", if *n == "min2" { "<" } else { ">" })
            }
            _ => unreachable!("not a quiet expression"),
        };
        let t = format!("q{}", self.id());
        writeln!(o, "{ct} {t} = {x};").unwrap();
        q.known.insert(key, t.clone());
        t
    }
    /// Arithmetic that cannot fail: numbers that are too large wrap around, and nothing divides by zero.
    /// `by`: the reciprocal of y, see steady.rs
    fn quiet_bin(&mut self, op: BinOp, ty: Ty, x: &str, y: &str, by: Option<String>) -> String {
        use BinOp::*;
        let ct = self.cty(ty);
        let sign = match op {
            Add | WAdd => "+",
            Sub | WSub => "-",
            Mul | WMul => "*",
            Div => "/",
            And => "&",
            Or => "|",
            Xor => "^",
            _ => "",
        };
        match self.k(ty) {
            TyK::Int(k) => {
                let wide = if k.signed() { "i64" } else { "u64" };
                match op {
                    Shl => format!("({ct})((u64){x} << ((u64){y} & 63))"),
                    Shr => format!("({ct})(({wide}){x} >> ((u64){y} & 63))"),
                    FloorDiv | Mod => {
                        let f = format!("cy_ahead_{}{}", if k.signed() { "" } else { "u" }, if op == Mod { "mod" } else { "div" });
                        by.map_or_else(|| format!("({ct}){f}(({wide}){x}, ({wide}){y})"), |v| format!("({ct}){f}_by(({wide}){x}, ({wide}){y}, {v})"))
                    }
                    _ => format!("({ct})((u64){x} {sign} (u64){y})"),
                }
            }
            TyK::Bool => format!("({x} {sign} {y}) != 0"),
            _ => format!("({ct})((f64){x} {sign} (f64){y})"),
        }
    }
    /// C lvalue of an element of a list or a field of an object
    fn quiet_place(&mut self, q: &mut Quiet, later: &[Later], o: &mut String, e: &TE) -> String {
        match &e.k {
            TX::Index(b, i) => {
                let l = self.quiet_value(q, later, o, b);
                self.solid(q, o, &l, b.ty);
                let i = self.quiet_value(q, later, o, i);
                writeln!(o, "if ((u64){i} >= (u64)CY_LEN({l})) break;").unwrap();
                format!("{l}->data[{i}]")
            }
            TX::Field(b, i, _) => {
                let p = self.quiet_value(q, later, o, b);
                self.solid(q, o, &p, b.ty);
                self.field_of(b.ty, *i, &p)
            }
            _ => unreachable!("a place"),
        }
    }
    fn quiet_key(&mut self, q: &mut Quiet, later: &[Later], o: &mut String, k: &TE) -> String {
        let x = self.quiet_value(q, later, o, k);
        if self.is_ptr(k.ty) && !matches!(self.k(k.ty), TyK::Opt(_)) {
            self.solid(q, o, &x, k.ty);
        }
        x
    }

    // ---------------------------------------------------------------- the steps

    /// Address of a step other than those of a lookup
    fn step_address(&mut self, q: &mut Quiet, later: &[Later], o: &mut String, s: &Step) -> String {
        match s.what {
            What::Place => {
                let x = self.quiet_place(q, later, o, &s.e);
                // a list inside of the object is an address already
                if matches!(&s.e.k, TX::Field(b, i, _) if self.list_in(b.ty, *i)) { x } else { format!("&{x}") }
            }
            What::End => {
                let l = self.quiet_value(q, later, o, &s.e);
                self.solid(q, o, &l, s.e.ty);
                format!("{l}->data + CY_LEN({l})")
            }
            _ => {
                let x = self.quiet_value(q, later, o, &s.e);
                self.solid(q, o, &x, s.e.ty);
                x
            }
        }
    }
    /// Fetches what a step names for the round `dist` from now.
    fn fetch(&mut self, later: &[Later], s: &Step, dist: i64) -> String {
        let (mut q, mut o) = (Quiet::new(&dist.to_string()), String::from("do {\n"));
        if let Some(f) = &s.fan {
            let n = match f {
                Fan::List(l) => {
                    let (l, t) = (self.quiet_value(&mut q, later, &mut o, l), l.ty);
                    self.solid(&mut q, &mut o, &l, t);
                    format!("CY_LEN({l})")
                }
                Fan::Range(a, b) => format!("(i64)((u64){1} - (u64){0})", self.quiet_value(&mut q, later, &mut o, a), self.quiet_value(&mut q, later, &mut o, b)),
            };
            writeln!(o, "for (i64 j_ = 0, n_ = {n}; j_ < n_ && j_ < {FAN}; j_++) do {{").unwrap();
        }
        match (s.what, &s.key) {
            (What::Slots | What::Entry | What::Key, Some(k)) => {
                let (n, d) = (self.tname(s.e.ty), self.quiet_value(&mut q, later, &mut o, &s.e));
                self.solid(&mut q, &mut o, &d, s.e.ty);
                let k = self.quiet_key(&mut q, later, &mut o, k);
                if s.what == What::Key {
                    writeln!(o, "if (cy_s_short({k})) break;").unwrap(); // the entry has all of it
                }
                let what = if s.what == What::Slots { "slots" } else { "entry" };
                let t = format!("q{}", self.id());
                if s.what == What::Key {
                    writeln!(o, "{n}E* {t} = {n}_ahead_entry({d}, {k});\nif (!{t} || cy_s_short({t}->key)) break;\n__builtin_prefetch(CY_S_PTR({t}->key));").unwrap();
                } else {
                    writeln!(o, "const char* {t} = (const char*){n}_ahead_{what}({d}, {k});\nif (!{t}) break;\n__builtin_prefetch({t});").unwrap();
                }
                if s.what == What::Entry {
                    writeln!(o, "__builtin_prefetch({t} + sizeof({n}E) - 1);").unwrap(); // often in the next line of the cache
                }
            }
            (What::Text, _) => {
                let k = self.quiet_value(&mut q, later, &mut o, &s.e);
                writeln!(o, "if (cy_s_short({k})) break;\n__builtin_prefetch(CY_S_PTR({k}) - sizeof(CyObj));").unwrap();
            }
            _ => {
                let at = self.step_address(&mut q, later, &mut o, s);
                writeln!(o, "__builtin_prefetch({at});").unwrap();
                if s.front {
                    writeln!(o, "__builtin_prefetch((const char*)({at}) + 64);").unwrap();
                }
            }
        }
        if s.fan.is_some() {
            o.push_str("} while (0);\n");
        }
        o + "} while (0);\n"
    }

    /// Replaces the parts of an expression that only running variables decide by elements of ring buffers. An element that could not be computed is all
    /// zeros, so only values for which that says "missing" may wait there; of others, such as tuples, the parts do.
    fn to_rings(&mut self, w: &Look, e: &mut TE, rings: &mut Vec<TE>, first: u32) {
        let run = |l: LocalId| l >= LATER && matches!(w.later.get((l - LATER) as usize), Some(Later::Run(_)));
        if self.zero_is_fine(e.ty) && has(e, &|x| matches!(x.k, TX::Local(l) if run(l))) && !has(e, &|x| matches!(x.k, TX::Local(l) if l >= PLACE && !run(l)) || matches!(x.k, TX::Index(..) | TX::Field(..) | TX::Op(..)) && varies(x)) {
            let key = text(e);
            let k = rings.iter().position(|r| text(r) == key).unwrap_or_else(|| {
                rings.push(e.clone());
                rings.len() - 1
            });
            *e = node(TX::Local(LATER + first + k as u32), e.ty);
            return;
        }
        for x in kids(e) {
            self.to_rings(w, x, rings, first);
        }
    }

    /// Finds the lists and tables whose size decides, and drops steps into lists that are known to be small.
    fn find_roots(&mut self, w: &mut Look) -> Roots {
        let always = mode() == Mode::Always;
        let short = w.work() <= 40 && w.steps.iter().all(|s| s.fan.is_none()) && !w.heap && w.queue.is_none() && w.stack.is_none();
        let deep = w.steps.iter().any(|s| s.key.is_none() && s.level > 1);
        let near = if always { 0 } else if short && !deep { 2 * NEAR } else { NEAR };
        let on_stack: Vec<bool> = w.steps.iter().map(|s| w.on_stack(s)).collect();
        let mut on_stack = on_stack.into_iter();
        let mut r = Roots { lists: vec![], tables: vec![], elems: false, near };
        let add = |v: &mut Vec<(TE, usize)>, e: TE, n: usize| {
            let name = text(&e);
            if v.iter().all(|x| text(&x.0) != name) {
                v.push((e, n));
            }
        };
        w.steps.retain_mut(|s| {
            let on_stack = on_stack.next().unwrap();
            if s.what == What::Text {
                s.table = true; // the table decides
                return true;
            }
            let start = if s.key.is_some() && !varies(&s.e) { Root::List(s.e.clone()) } else { root(&s.e) };
            match start {
                // how large a stack is before the loop tells nothing: most of them begin with one element
                Root::List(b) if on_stack && w.stack.as_ref().is_some_and(|x| text(&x.0) == text(&b)) => return false,
                Root::List(b) => match self.k(b.ty) {
                    TyK::List(t) => {
                        let most = near / (self.bytes(t).max(1) + if self.is_ptr(t) { 56 } else { 0 });
                        if !always && self.fixed_len(&b).is_some_and(|n| n as usize <= most) {
                            return false;
                        }
                        add(&mut r.lists, b, most);
                    }
                    TyK::Dict(k, _) | TyK::Set(k) => {
                        let value = if let TyK::Dict(_, v) = self.k(b.ty) { self.bytes(v) } else { 0 };
                        s.table = true;
                        // half as many entries as slots
                        add(&mut r.tables, b, 4 + (8 + self.bytes(k) + value) / 2);
                    }
                    _ => return false,
                },
                Root::Elem => r.elems |= s.fan.is_none() && s.key.is_none(),
                Root::Unknown => {}
            }
            true
        });
        r
    }

    /// Code in front of the loop that sets `far`: are the lists large, and do the places not lie one behind the other? The processor fetches
    /// those by itself.
    fn far_test(&mut self, o: &mut String, w: &Look, r: &Roots, guards: &[Guard], cond: Option<&TE>, gap: i64, far: &str) {
        let (always, n) = (mode() == Mode::Always, format!("n{}", self.id()));
        o.push_str("{\n");
        for (k, g) in guards.iter().enumerate() {
            let rounds = g.rounds();
            writeln!(o, "{}", if k == 0 { format!("i64 {n} = {rounds};") } else { format!("if ({rounds} < {n}) {n} = {rounds};") }).unwrap();
        }
        // a list that grows may have few elements now
        let known = !guards.is_empty() && !w.grows;
        writeln!(o, "{}do {{", if known { format!("if ({n} > {}) ", 2 * gap) } else { String::new() }).unwrap();
        if let (Some(c), false) = (cond, w.grows) {
            let x = self.quiet_value(&mut Quiet::new(&(2 * gap).to_string()), &w.later, o, c);
            writeln!(o, "if (!{x}) break;").unwrap();
        }
        for (b, most) in &r.lists {
            let (mut q, mut c) = (Quiet::new("0"), String::new());
            let l = self.quiet_value(&mut q, &w.later, &mut c, b);
            self.solid(&mut q, &mut c, &l, b.ty);
            writeln!(o, "do {{ {c}if (CY_LEN({l}) > {most}) {far} = true; }} while (0);").unwrap();
        }
        if !guards.is_empty() && r.elems {
            writeln!(o, "if ({n} > {}) {far} = true;", r.near / 64).unwrap();
        }
        // looks at the furthest step in a few places, each with the round after it
        let run = |e: &TE| has(e, &|x| matches!(x.k, TX::Local(l) if l >= LATER && matches!(w.later[(l - LATER) as usize], Later::Run(_))));
        let sample = w.steps.iter().filter(|s| !s.table && s.key.is_none() && !run(&s.e)).max_by_key(|s| s.level);
        if let (true, Some(s)) = (known, sample) {
            let (mut q, mut c) = (Quiet::new("a_"), String::new());
            let p = self.step_address(&mut q, &w.later, &mut c, s);
            writeln!(o, "if ({far} && {n} > {}) {{\ni64 apart = 0; const i64 j_ = 0;", if always { 8 } else { 2048 }).unwrap();
            writeln!(o, "for (i64 s_ = 0; s_ < 8; s_++) {{ uintptr_t at_[2] = {{ 0, 0 }};").unwrap();
            writeln!(o, "for (i64 k_ = 0; k_ < 2; k_++) do {{ const i64 a_ = {n} / 8 * s_ + k_;\n{c}at_[k_] = (uintptr_t)({p}); }} while (0);").unwrap();
            writeln!(o, "apart += at_[0] && at_[1] && at_[1] - at_[0] + 1024 > 2048; }}\n{far} = apart > 2; }}").unwrap();
        }
        writeln!(o, "}} while (0);\n}}{}", if always { format!("\n{far} = true;") } else { String::new() }).unwrap();
    }

    /// Lets the running variables run ahead: what the steps need of them is computed when the furthest round is, and waits in ring buffers. Returns
    /// the code for a round, and what comes after the steps and after all of it.
    fn run_ahead(&mut self, o: &mut String, w: &mut Look, furthest: i64) -> (String, (String, String)) {
        let (mut rings, first, mut steps) = (vec![], w.later.len() as u32, std::mem::take(&mut w.steps));
        for s in &mut steps {
            let fan = match &mut s.fan {
                Some(Fan::List(l)) => vec![l],
                Some(Fan::Range(a, b)) => vec![a, b],
                None => vec![],
            };
            std::iter::once(&mut s.e).chain(&mut s.key).chain(fan).for_each(|e| self.to_rings(w, e, &mut rings, first));
        }
        w.steps = steps;
        if rings.is_empty() {
            return Default::default();
        }
        let ring = format!("w{}", self.id());
        let (mut start, mut run, mut end) = (String::new(), String::new(), String::new());
        // The code below leaves where something is missing. Then nothing is known of that round, and what the memory of the ring held before must not be taken for a value.
        for k in 0..rings.len() {
            writeln!(run, "memset(&{ring}_{k}[{ring}_to & {}], 0, sizeof {ring}_{k}[0]);", RING - 1).unwrap();
        }
        writeln!(o, "bool {ring}_on = false; i64 {ring}_at = 0, {ring}_to = 0;").unwrap();
        for (place, k, next) in &w.runs {
            let (Later::Run(x), Later::Run(y)) = (&w.later[*k as usize], &w.later[*k as usize + 1]) else { unreachable!("a running variable") };
            let ct = self.cty(next.ty);
            writeln!(o, "{ct} {x} = 0;").unwrap();
            let mut now = String::new();
            let v = self.quiet_value(&mut Quiet::new("0"), &w.later, &mut now, place);
            write!(start, "\ndo {{ {now}{x} = {v}; }} while (0);").unwrap();
            let v = self.quiet_value(&mut Quiet::new("0"), &w.later, &mut run, next);
            writeln!(run, "const {ct} {y} = {v};").unwrap();
            write!(end, "{x} = {y}; ").unwrap();
        }
        for (k, r) in rings.iter().enumerate() {
            writeln!(o, "{} {ring}_{k}[{RING}];", self.cty(r.ty)).unwrap();
            run.push_str("do {\n");
            let v = self.quiet_value(&mut Quiet::new("0"), &w.later, &mut run, r);
            writeln!(run, "{ring}_{k}[{ring}_to & {}] = {v}; }} while (0);", RING - 1).unwrap();
        }
        w.later.extend((0..rings.len()).map(|k| Later::Ring(format!("{ring}_{k}[({ring}_at + "))));
        let code = format!("if (!{ring}_on) {{ {ring}_on = true; {ring}_at = {ring}_to = 0;{start} }}\nfor (; {ring}_to <= {ring}_at + {furthest}; {ring}_to++) do {{\n{run}{end}}} while (0);\n");
        (code, (format!("{ring}_at++;\n"), format!(" else {ring}_on = false;")))
    }

    /// Code for the steps of one level, either of those that start at the stack or of the others, and `dist` rounds ahead
    #[allow(clippy::too_many_arguments)]
    fn level_code(&mut self, w: &Look, (on_stack, level, dist): (bool, i64, i64), gap: i64, guards: &[Guard], cond: Option<&TE>, mixed: bool, flags: [&str; 2]) -> String {
        let (mut c, mut part) = (String::new(), String::new());
        for (table, flag) in [(false, flags[0]), (true, flags[1])] {
            let some: String = w.steps.iter().filter(|s| s.level as i64 == level && s.table == table && w.on_stack(s) == on_stack).map(|s| self.fetch(&w.later, s, dist)).collect();
            if mixed && !some.is_empty() { writeln!(part, "if ({flag}) {{\n{some}}}").unwrap() } else { part += &some }
        }
        if part.is_empty() {
            return part;
        }
        c += "do {\n";
        if !guards.is_empty() && dist > gap {
            writeln!(c, "if (!({})) break;", guards.iter().map(|g| g.text(dist)).collect::<Vec<_>>().join(" && ")).unwrap();
        }
        for e in cond.into_iter().chain(&w.queue) {
            let x = self.quiet_value(&mut Quiet::new(&dist.to_string()), &w.later, &mut c, e);
            writeln!(c, "if (!{x}) break;").unwrap();
        }
        if w.heap {
            let first = 1i64 << (dist / gap - 1);
            part = format!("for (i64 k_ = {}; k_ < {}; k_++) {{\n{part}}}\n", first - 1, 2 * first - 1);
        }
        writeln!(c, "{part}}} while (0);").unwrap();
        c
    }

    /// Code for the start of a round. What it needs itself is declared in `o`, in front of the loop.
    fn ahead_code(&mut self, o: &mut String, mut w: Look, guards: &[Guard], cond: Option<TE>, b: &[TS]) -> String {
        let always = mode() == Mode::Always;
        if w.stack.is_some() {
            // Most of what the elements of an inner loop lead to is fetched in vain: many rounds end early, and the others put these elements on top of the stack,
            // so they have their turn soon.
            // Neither is a place needed that a later step loads itself, at most one round after it would be fetched. Steps that start elsewhere, at a counter for
            // instance, stay as they are.
            let steps = std::mem::take(&mut w.steps);
            let on_the_way = |s: &Step| s.level == 0 && s.what == What::Place && steps.iter().any(|t| t.level > 0 && t.fan.is_none() && has(&t.e, &|x| text(x) == text(&s.e)));
            let keep: Vec<bool> = steps.iter().map(|s| !w.on_stack(s) || s.fan.is_none() && !on_the_way(s)).collect();
            w.steps = steps.into_iter().zip(keep).filter(|s| s.1).map(|s| s.0).collect();
        }
        let r = self.find_roots(&mut w);
        if w.heap {
            w.steps.retain(|s| s.level < 3); // the layer for one more level would have 8 elements
        }
        if (w.long >= 0.4 && !always) || (r.lists.is_empty() && r.tables.is_empty() && !r.elems) {
            return String::new();
        }
        if w.steps.is_empty() {
            return String::new();
        }
        // the steps that start at the stack have distances of their own
        let highest = |on_stack: bool| w.steps.iter().filter(|s| w.on_stack(s) == on_stack).map(|s| s.level as i64).max();
        let (top, top_on_stack) = (highest(false), highest(true));
        // The more a round loads, the longer it takes, and the fewer rounds the memory needs for an answer. Half or twice as many rounds make hardly
        // a difference.
        let loads: i64 = w.steps.iter().map(|s| if s.fan.is_some() { 8 } else { 1 }).sum();
        let gap = if always || top.is_none() { 1 } else { (36 / loads).clamp(4, 16).min((RING - 1) / (top.unwrap_or(0) + 1)) };

        let far = self.hidden(o, "bool", None, "false");
        if !r.lists.is_empty() || r.elems {
            self.far_test(o, &w, &r, guards, cond.as_ref(), gap, &far);
        }
        let test = |dist: i64| guards.iter().map(|g| g.text(dist)).collect::<Vec<_>>().join(" && ");
        let beside = if always || cond.is_some() || guards.is_empty() || !r.elems { None } else { self.beside(o, &w, &test, &far) };
        // Tables often grow in the loop, so every round looks at their size. That is all it costs when they are small.
        let mut large: Vec<String> = vec![];
        for (d, slot) in &r.tables {
            let (n, mut limit) = (self.id(), format!("{NEAR_TABLE} / {slot}"));
            if !self.f.gen && !always {
                writeln!(o, "const i64 l{n} = {limit};").unwrap();
                limit = format!("l{n}");
            }
            large.push(match &d.k {
                _ if always => "true".into(),
                TX::Local(l) if !self.f.gen && self.f.locals[*l as usize].store == Store::Plain => {
                    let v = self.var(*l);
                    writeln!(o, "const i64 *const m{n} = {v} ? &{v}->mask : &cy_no_mask;").unwrap();
                    let astray = if self.seeks(b, *l) { format!(" && CY_ASTRAY(*m{n})") } else { String::new() }; // see textkey.h
                    format!("*m{n} > {limit}{astray}")
                }
                _ => {
                    let (mut q, mut t) = (Quiet::new("0"), String::new());
                    let x = self.quiet_value(&mut q, &w.later, &mut t, d);
                    self.solid(&mut q, &mut t, &x, d.ty);
                    format!("({{ i64 m_ = 0; do {{ {t}m_ = {x}->mask; }} while (0); m_ > {limit}; }})")
                }
            });
        }
        let mixed = !large.is_empty() && w.steps.iter().any(|s| !s.table);
        let (mut c, go) = (String::new(), format!("go{}", self.id()));
        let mut now = if large.is_empty() { far.clone() } else { large.join(" || ") };
        if mixed {
            writeln!(c, "const bool {go} = {now};").unwrap();
            now = format!("({go} || {far})");
        }
        let (run, back) = self.run_ahead(o, &mut w, (gap * (top.unwrap_or(0) + 1)).max(2));
        if !run.is_empty() && !always {
            // to let variables run ahead costs as much as some rounds do: not for a short loop
            let long = format!("n{}", self.id());
            writeln!(o, "bool {long} = false;\ndo {{{}", if guards.is_empty() { String::new() } else { format!("\nif (!({})) break;", test(4 * gap)) }).unwrap();
            if let Some(e) = &cond {
                let x = self.quiet_value(&mut Quiet::new(&(4 * gap).to_string()), &w.later, o, e);
                writeln!(o, "if (!{x}) break;").unwrap();
            }
            writeln!(o, "{long} = true; }} while (0);").unwrap();
            now = format!("{long} && ({now})");
        }
        // The registers belong to the loop itself, which has small data more often. In loops over parts of a list GCC does better without the hint.
        if !w.inner {
            now = format!("CY_UNLIKELY({now})");
        }
        // near the end of the loop, or in a short one, nothing is left to do
        writeln!(c, "if ({now}) {{\n{}{run}", if guards.is_empty() { String::new() } else { format!("if ({}) {{\n", test(gap)) }).unwrap();
        for level in 0..=top.unwrap_or(-1) {
            c += &self.level_code(&w, (false, level, gap * (top.unwrap_or(0) - level + 1)), gap, guards, cond.as_ref(), mixed, [&far, &go]);
        }
        if let (Some(top), Some((stack, _))) = (top_on_stack, w.stack.clone()) {
            let (mut q, mut few) = (Quiet::new("0"), String::from("do {\n"));
            if !always {
                let l = self.quiet_value(&mut q, &w.later, &mut few, &stack);
                self.solid(&mut q, &mut few, &l, stack.ty);
                writeln!(few, "if (CY_LEN({l}) <= {FEW}) break;").unwrap();
            }
            c += &few;
            for level in 0..=top {
                c += &self.level_code(&w, (true, level, stack_distance(level, top)), gap, guards, cond.as_ref(), mixed, [&far, &go]);
            }
            c += "} while (0);\n";
        }
        writeln!(c, "{}{}}}{}", back.0, if guards.is_empty() { "" } else { "}\n" }, back.1).unwrap();
        match beside {
            Some((flag, part)) => format!("if ({flag}) {{\n{part}}} else {c}"),
            None => c,
        }
    }

    /// A row of up to some thousand objects that each have a list, which the body walks: `for cell in row: for other in cell.others: ...`. Such rows are
    /// near themselves, but the program may have many of them, and then the lists are not: the processor sees the way to them too late, and what it
    /// loads by itself ends at every page. Where the objects of the program take more than half of the cache, every round fetches the list of a later
    /// one, nothing else; the steps behind it cost more than they bring here. Only lists that every round walks: behind an `if` that is seldom true
    /// it would load what nobody asks for. Returns the flag and the code for a round.
    fn beside(&mut self, o: &mut String, w: &Look, test: &dyn Fn(i64) -> String, far: &str) -> Option<(String, String)> {
        let lists: Vec<&Step> = w.steps.iter().filter(|s| s.sure && s.front && s.level > 0 && !s.table && s.fan.is_none() && s.key.is_none()).collect();
        if lists.is_empty() || lists.len() > 2 || w.heap || w.queue.is_some() || !w.runs.is_empty() || w.steps.iter().any(|s| s.table) {
            return None;
        }
        let flag = self.hidden(o, "bool", None, "false");
        let forced = mode() == Mode::Beside;
        let dist = if forced { 2 } else { BESIDE };
        if forced {
            writeln!(o, "{flag} = true;").unwrap();
        } else {
            // A row that this loop has walked the last time is near, however much the program holds; that is what a loop over a single row looks like.
            // Other threads may come here, too: then the answer is a guess, as the rest of it.
            let row = w.later.iter().find_map(|l| match l {
                Later::Elem(row, ..) | Later::Entry(row, ..) => Some(row.clone()),
                _ => None,
            });
            let Some(row) = row else { return None };
            let last = format!("s{}", self.id());
            writeln!(o, "if (!{far} && {} && cy_gc_live_bytes() > cy_cache() / 2) {{\nstatic const void* {last};", test(4 * dist)).unwrap();
            writeln!(o, "if (__atomic_load_n(&{last}, __ATOMIC_RELAXED) != (const void*){row}) {{ {flag} = true; __atomic_store_n(&{last}, (const void*){row}, __ATOMIC_RELAXED); }} }}").unwrap();
        }
        let steps: String = lists.iter().map(|s| self.fetch(&w.later, s, dist)).collect();
        Some((flag, format!("if ({}) {{\n{steps}}}\n", test(dist))))
    }

    /// Is this a loop that is better left alone? Lists that the graphics card has borrowed may be older here than there.
    fn no_look(&self) -> bool {
        mode() == Mode::Off || self.f.no_ahead || self.f.card
    }

    /// For a `for` loop whose sources have been written: `conds`, `pre` and `steps` are what `source` made of them.
    pub fn look_ahead(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], pre: &str, steps: &[String], b: &[TS]) -> String {
        if self.no_look() {
            return String::new();
        }
        let (mut conds, mut lines, mut steps) = (conds.iter(), pre.lines(), steps.iter());
        let (mut vars, mut guards) = (vec![], vec![]);
        for s in srcs {
            let used: Vec<LocalId> = s.vars.iter().copied().filter(|v| *v != u32::MAX).collect();
            let cond = if s.kind == Src::Count { "" } else { conds.next().map_or("", |c| c) };
            let step = if matches!(s.kind, Src::Str | Src::Iter | Src::File | Src::Chan) { "" } else { steps.next().map_or("", |c| c) };
            if s.kind == Src::Str && used.is_empty() {
                lines.next(); // this one moves on also without a variable
            }
            let made: Vec<&str> = used.iter().filter_map(|_| lines.next()).map(|l| l.split_once(" = ").map_or("", |l| l.1.trim_end_matches(';'))).collect();
            match s.kind {
                Src::Count => {
                    let Some(i) = step.strip_suffix("++") else { return String::new() };
                    used.first().iter().for_each(|v| vars.push((**v, Later::Count(i.into(), int(1)))));
                }
                Src::Range => {
                    if let (Some(a), Some(z)) = (const_val(&s.e[0]), const_val(&s.e[1])) {
                        if (z - a).abs() <= 64 && mode() == Mode::Auto {
                            return String::new();
                        }
                    }
                    let by = if step.ends_with("++") { Some(1) } else { step.split_once(" += ").and_then(|x| x.1.parse().ok()).filter(|n: &i64| n.abs() < 1 << 32) };
                    let (up, down) = (cond.split_once(" < "), cond.split_once(" > "));
                    let (Some(by), Some((i, end)), false) = (by, up.or(down), cond.starts_with('(')) else { return String::new() };
                    used.first().iter().for_each(|v| vars.push((**v, Later::Count(i.into(), int(by)))));
                    guards.push(Guard::Below(i.into(), by, if up.is_some() { "<" } else { ">" }, end.into()));
                }
                Src::List | Src::RevList => {
                    let back = s.kind == Src::RevList;
                    let i = if back { step.strip_suffix("--") } else { cond.split_once(" < ").map(|c| c.0) };
                    let end = if back { "0" } else { cond.split_once(" < ").map_or("", |c| c.1) };
                    let Some(i) = i else { return String::new() };
                    if end.strip_suffix("LL").and_then(|n| n.parse::<i64>().ok()).is_some_and(|n| n <= 64 && mode() == Mode::Auto) {
                        return String::new();
                    }
                    // data[i], or data[first + i] for a part of a list
                    let place = made.first().and_then(|m| m.strip_suffix(']')?.split_once('[')).filter(|(_, at)| at.strip_suffix(i).is_some_and(|a| a.is_empty() || a.ends_with(" + ")));
                    if let (Some(v), Some((data, at))) = (used.first(), place) {
                        vars.push((*v, Later::Elem(data.into(), at.into(), if back { -1 } else { 1 })));
                    }
                    guards.push(Guard::Below(i.into(), if back { -1 } else { 1 }, if back { ">=" } else { "<" }, end.into()));
                }
                Src::DictKeys | Src::DictVals | Src::DictItems | Src::Set => {
                    let Some(i) = step.strip_suffix("++") else { return String::new() };
                    let mut table = None;
                    for (v, m) in s.vars.iter().filter(|v| **v != u32::MAX).zip(&made) {
                        let Some((d, member)) = m.split_once(&format!("->ents[{i}].")) else { return String::new() };
                        vars.push((*v, Later::Entry(d.into(), i.into(), if member == "key" { "key" } else { "val" })));
                        table = Some(d.to_string());
                    }
                    table.into_iter().for_each(|d| guards.push(Guard::Table(d, i.into())));
                }
                Src::RevRange => return String::new(),
                Src::Str | Src::Iter | Src::File | Src::Chan => {}
            }
        }
        let lists = srcs.iter().filter(|s| matches!(s.kind, Src::List)).map(|s| text(&s.e[0])).collect();
        let (mut w, _) = self.look_into(vars, lists, None, b);
        w.inner = srcs.iter().any(|s| s.e.iter().any(|e| has(e, &|x| matches!(x.k, TX::Index(..)))));
        self.ahead_code(o, w, &guards, None, b)
    }

    /// For a parallel loop, whose rounds `lo` to `hi` this thread runs with the counter i_, which the function of the loop has
    pub fn look_ahead_parallel(&mut self, o: &mut String, var: LocalId, b: &[TS]) -> String {
        if self.no_look() {
            return String::new();
        }
        let i = self.var(var);
        writeln!(o, "  {i} = c->base + i_;").unwrap();
        let (w, _) = self.look_into(vec![(var, Later::Count(i, int(1)))], vec![], None, b);
        self.ahead_code(o, w, &[Guard::Below("i_".into(), 1, "<", "hi".into())], None, &[])
    }

    /// For a `while` loop
    pub fn look_ahead_while(&mut self, o: &mut String, c: &TE, b: &[TS]) -> String {
        if self.no_look() {
            return String::new();
        }
        // `while head < len(queue)`
        let mut lists = vec![];
        stmts::each_expr(c, &mut |e| match &e.k {
            TX::Op("len", v) => lists.push(text(&v[0])),
            TX::Truthy(x) => lists.push(text(x)),
            _ => {}
        });
        let (w, seen) = self.look_into(vec![], lists, Some(c), b);
        // the condition tells when the loop ends, if it can be computed
        let steady = seen.filter(|c| varies(c) && w.steady(self, c));
        let code = self.ahead_code(o, w, &[], steady, b);
        if code.is_empty() { self.descend(o, c, b) } else { code }
    }
    /// For a loop that goes down a tree in a list
    fn descend(&mut self, o: &mut String, c: &TE, b: &[TS]) -> String {
        let Some((list, x, by, add, count)) = self.find_descent(c, b) else { return String::new() };
        let TyK::List(t) = self.k(list.ty) else { return String::new() };
        let (always, size, x) = (mode() == Mode::Always, self.bytes(t).max(1), self.var(x));
        let far = self.hidden(o, "bool", None, "false");
        let (mut q, mut test) = (Quiet::new("0"), String::new());
        let l = self.quiet_value(&mut q, &[], &mut test, &list);
        self.solid(&mut q, &mut test, &l, list.ty);
        writeln!(o, "do {{ {test}{far} = CY_LEN({l}) > {}; }} while (0);", if always { 0 } else { 2 * NEAR / size }).unwrap();
        let mut r = format!("if ({far}) do {{\n{test}const u64 g_ = (u64){x} * {by} + (u64){add}LL;\nif (g_ >= (u64)CY_LEN({l})) break;\nconst char* p_ = (const char*)&{l}->data[g_];\n");
        let bytes = count as usize * size;
        for at in (0..bytes - 1).step_by(64).chain([bytes - 1]) {
            writeln!(r, "__builtin_prefetch(p_ + {at});").unwrap();
        }
        r + "} while (0);\n"
    }
}
