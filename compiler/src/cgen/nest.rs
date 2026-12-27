//! Checks in front of loops. When the statements of a loop, or of a nest of loops, leave the lists alone whose elements they use, the address
//! of these elements is read once, and the smallest and largest value of every index that is made of loop variables and unchanging numbers is
//! computed before the first round. If all of them are inside of their lists, a version of the loop without these checks runs, which the C
//! compiler can vectorise, reorder and unroll like C code. Otherwise the ordinary version runs and raises at exactly the right place. Where
//! ranges.rs has already found that all is well, there is only the first version.
//!
//! An index may also use variables that a round sets before it uses them (`i = y * w + x`), conditions bound it (`if x + 1 < w`), and the
//! list may be a row of a list of lists: then the lengths of all rows that can come up are looked at first.
use super::changes::Changes;
use super::exprs::{const_val, te};
use super::stmts::{deep, walk, walk_expr, Counter};
use super::*;
use crate::ast::{BinOp, CmpOp};
use std::collections::BTreeMap as Map;

/// Loops with more tree nodes than this are not written twice, nor are those with more than so many nodes for each check that would go. An
/// operation that takes much longer than a check, such as a call, counts as many.
const HEAVY: u32 = 600;
const SOME: u32 = 60;
const EACH: u32 = 20;
const SLOW: u32 = 40;
/// Different places that are tested in front of one loop
const PLACES: usize = 40;
/// Loops around a loop that are written twice, and lists whose address is read in front of a loop only to have it in a register
const TWICE: usize = 3;
const ADDRESSES: usize = 8;

#[derive(Default)]
pub struct Nest {
    /// Index expressions (their addresses) whose element is reached by a pointer
    pub(super) places: HashMap<*const TE, Place>,
    /// The same for the first evaluation of the condition of a `while` loop, see few.rs
    pub(super) firsts: HashMap<*const TS, HashMap<*const TE, Place>>,
    /// Arithmetic that cannot overflow in here
    pub(super) plain: HashSet<*const TE>,
    /// Inner loops whose bounds are known to be harmless
    loops: HashSet<*const LoopSrc>,
    /// Lists that a variable on the stack keeps alive
    held: Vec<String>,
    /// Every place was tested by itself, without what ranges.rs knows
    strict: bool,
    /// The loop is written twice.
    twice: bool,
    /// It makes a row from the row before, see fills.rs.
    fill: Option<super::fills::Fill>,
}
#[derive(Clone)]
pub(super) enum Place {
    /// `pointer[index]` after a test in front of the loop
    Inside(String),
    /// The same without one: ranges.rs knows that the element exists, as long as all checks in the loop are there
    Known(String),
    /// The same for a row: `pointer[index of the row]->data[index]`, and the number of rows
    Row(String, *const TE, String),
    /// `pointer[index]` after a comparison with this length
    Tested(String, String),
    /// A variable of each element while elements run side by side (apart.rs): the array of these variables
    Lane(String),
    /// The whole C text of the element
    Far(String),
}

/// A bound of a number: the value of a C variable, whose magnitude has so many bits, plus a constant. Without a name it is the constant.
#[derive(Clone, PartialEq, Debug)]
struct Num {
    name: String,
    bits: u32,
    off: i64,
}
impl Num {
    fn is(v: i64) -> Num {
        Num { name: String::new(), bits: 0, off: v }
    }
    fn var(name: String, bits: u32) -> Num {
        Num { name, bits, off: 0 }
    }
    fn known(&self) -> Option<i64> {
        self.name.is_empty().then_some(self.off)
    }
    fn bits(&self) -> u32 {
        let off = 64 - self.off.unsigned_abs().leading_zeros();
        if self.name.is_empty() || self.off == 0 { off.max(self.bits) } else { off.max(self.bits) + 1 }
    }
    fn plus(&self, d: i64) -> Num {
        Num { off: self.off + d, ..self.clone() }
    }
}
impl std::fmt::Display for Num {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        match (self.name.is_empty(), self.off) {
            (true, v) => write!(f, "({v}LL)"),
            (_, 0) => write!(f, "{}", self.name),
            (_, v) => write!(f, "({} + ({v}))", self.name),
        }
    }
}
type Span2 = (Num, Num);
/// Loop variables, and variables that were set in this round, with their ranges at the current place
type Vars = HashMap<LocalId, Span2>;

struct Hull {
    data: String,
    low: Num,
    high: Num,
    text: String,
}

/// What the statements of a loop do
struct Doings {
    written: HashSet<LocalId>,
    changes: Changes,
    /// Variables with lists that it appends to
    grown: Vec<LocalId>,
    weight: u32,
}

struct Scan {
    body: Doings,
    /// Stable parts of index expressions -> C variable that holds the value
    names: HashMap<String, String>,
    places: HashMap<*const TE, Place>,
    plain: HashSet<*const TE>,
    /// The same places by their structure, for the matrix kernels
    hulls: HashMap<String, Hull>,
    loops: HashSet<*const LoopSrc>,
    tested: HashSet<String>,
    /// Tests that are written at the end, one for all places that only differ by a constant: the variable of the bound and the length that
    /// it is compared with (none: with 0) -> the constant
    ends: Map<(String, String), i64>,
    /// The same for rows: address of the rows, variables of the first row, the last row and the largest index -> constants
    rows: Map<[String; 4], [i64; 3]>,
    ok: String,
    /// A test can fail: the ordinary version is needed, too.
    versions: bool,
    may_test: bool,
    /// Something in the loop keeps the C compiler from reading the address of a list only once.
    reread: bool,
    /// It may be a matrix product, or a loop for blocks.rs: every place needs its test in front.
    kernel: bool,
    /// For blocks.rs, which leaves out checks that the facts of ranges.rs rely on
    strict: bool,
    /// The lists whose elements are read by address
    lists: Vec<String>,
    /// The variable of the innermost loop around the current place
    inner: Option<LocalId>,
    /// Number of rounds of the outer loop, as C text
    rounds: Option<String>,
    row_rounds: String,
    /// Variables that indices depend on
    indexed: HashSet<LocalId>,
    /// The indices that have a check
    open: Vec<*const TE>,
    /// Only the types of the indices bound them: a test is worth a try when nothing else can fail.
    by_type: bool,
    /// The address of the elements for every index with a test in front, and its smallest and largest value
    spans: HashMap<*const TE, (String, Num, Num)>,
}

/// No list is that long. An index that is only known to be a u32 or i32 has such a bound: a test in front of the loop would always say no.
const NEVER: i64 = (1 << 31) - 1024;

impl Gen<'_> {
    /// The element `b[i]`, when an enclosing nest has prepared it. `e` is the whole expression.
    pub fn nest_index(&mut self, e: &TE, i: &TE) -> Option<String> {
        if let Some(f) = self.f.nests.last().and_then(|n| n.fill.as_ref()).filter(|f| f.carried.contains(&(i as *const TE))) {
            return Some(f.name.clone());
        }
        let p = self.f.nests.iter().rev().find_map(|n| n.places.get(&(i as *const TE)).cloned())?;
        if let Place::Lane(z) = p { return Some(format!("{z}[l_]")); }
        if let Place::Far(x) = p { return Some(x); }
        let ix = self.ex(i);
        Some(match p {
            Place::Lane(_) | Place::Far(_) => unreachable!("written above"),
            Place::Inside(d) | Place::Known(d) => format!("{d}[{ix}]"),
            // SAFETY: the address of a node of the function body, which is alive while its code is written
            Place::Row(d, row, _) => format!("{d}[{}]->data[{ix}]", self.ex(unsafe { &*row })),
            Place::Tested(d, n) => match (self.index_check(e, i), self.loc(e.sp)) {
                ("", _) => format!("{d}[{ix}]"),
                (f, loc) => format!("{d}[{f}({ix}, {n}, {loc})]"),
            },
        })
    }
    /// The numbers of a minimum or maximum in the order that fills.rs has chosen
    pub fn nest_order(&self, e: &TE) -> Option<Vec<*const TE>> {
        self.f.nests.last()?.fill.as_ref()?.orders.get(&(e as *const TE)).cloned()
    }
    /// Behind a store into the element `p`: the next round has it in a variable, see fills.rs.
    pub fn nest_keeps(&mut self, o: &mut String, p: &TE) {
        let (Some(Nest { fill: Some(f), .. }), TX::Index(b, _)) = (self.f.nests.last(), &p.k) else { return };
        if f.carried.is_empty() || !matches!(self.k(b.ty), TyK::List(_)) {
            return;
        }
        let name = f.name.clone();
        let x = self.ex(p);
        writeln!(o, "{name} = {x};").unwrap();
    }
    /// Was the index tested in front of a loop?
    pub fn nest_has(&self, i: &TE) -> bool {
        self.f.nests.iter().any(|n| matches!(n.places.get(&(i as *const TE)), Some(Place::Inside(_) | Place::Row(..))))
    }
    /// ... by a test that does not rest on what other checks of the loop have shown
    pub fn nest_strict(&self, i: &TE) -> bool {
        self.f.nests.iter().any(|n| n.strict && matches!(n.places.get(&(i as *const TE)), Some(Place::Inside(_) | Place::Row(..))))
    }
    pub fn nest_knows(&self, s: &LoopSrc) -> bool {
        self.f.nests.iter().any(|n| n.loops.contains(&(s as *const LoopSrc)))
    }
    pub fn nest_plain(&self, e: &TE) -> bool {
        self.f.nests.iter().any(|n| n.plain.contains(&(e as *const TE)))
    }

    /// The structure of an expression made of locals, constants, fields, elements, lengths and + - *.
    pub(super) fn nest_key(&self, e: &TE) -> Option<String> {
        Some(match &e.k {
            TX::Local(l) if self.f.locals[*l as usize].store == Store::Plain => format!("v{l}"),
            TX::Int(v) => format!("{v}"),
            TX::Global { id, checked: false } => format!("g{id}"),
            TX::Index(b, i) if matches!(self.c.t.k(b.ty), TyK::List(_)) => format!("{}[{}]", self.nest_key(b)?, self.nest_key(i)?),
            TX::Field(b, i, _) if !self.is_struct(b.ty) && !self.late_somewhere(b.ty, *i) => format!("{}.{i}", self.nest_key(b)?),
            TX::Bin(op @ (BinOp::Add | BinOp::Sub | BinOp::Mul), a, b) if self.k(e.ty) == TyK::Int(IntK::I64) => {
                format!("({}{}{})", self.nest_key(a)?, op.symbol(), self.nest_key(b)?)
            }
            TX::Op("len", v) if matches!(self.c.t.k(v[0].ty), TyK::List(_)) => format!("len({})", self.nest_key(&v[0])?),
            TX::Num(x) if self.wider(x, e) => format!("+{}", self.nest_key(x)?),
            _ => return None,
        })
    }
    /// Is `e` the int that a smaller integer `x` is converted to?
    fn wider(&self, x: &TE, e: &TE) -> bool {
        self.c.t.sh(e.ty) == INT && matches!(self.c.t.k(x.ty), TyK::Int(k) if k.fits_in(IntK::I64))
    }

    /// Can a loop with these statements be written twice, or read the address of a list once? `vars`: the variables of the loop
    fn loop_body(&self, b: &[TS], c: Option<&TE>, vars: &[LocalId]) -> Option<Doings> {
        let ok = std::cell::Cell::new(true);
        let r = std::cell::RefCell::new(Doings { written: HashSet::new(), changes: Changes::default(), grown: vec![], weight: 0 });
        let mut expr = |e: &TE| {
            let mut r = r.borrow_mut();
            r.weight += if self.is_slow(e) { self.call_weight(e) } else { 1 };
            if let TX::Op("list.append", v) = &e.k {
                if let Some(l) = self.append_to(v) {
                    if !self.is_joined(l) {
                        r.grown.push(l); // otherwise there is no list, only a text
                    }
                    r.changes.allocates = true;
                    return;
                }
            }
            if let (TX::Call(i, v), true) = (&e.k, ok.get()) {
                // a method gets the address of a struct
                let mut me = v.first().filter(|_| self.self_by_ptr(*i));
                while let Some(TE { k: TX::Field(x, ..) | TX::Unwrap(x, _), .. }) = me {
                    me = Some(x);
                }
                if let Some(TX::Local(l)) = me.map(|x| &x.k) {
                    r.written.insert(*l);
                }
            }
            self.expr_change(&mut r.changes, e);
        };
        c.iter().for_each(|c| stmts::each_expr(c, &mut expr));
        deep(b, &mut expr, &mut |s| {
            let mut r = r.borrow_mut();
            r.weight += 1;
            ok.set(ok.get() && !matches!(s.k, SX::Try { .. } | SX::Yield(_) | SX::ParFor { .. }));
            self.stmt_change(&mut r.changes, s);
        });
        let mut r = r.into_inner();
        ranges::assigned(b, &mut |l| {
            r.written.insert(l);
        });
        c.iter().for_each(|c| stmts::each_expr(c, &mut |e| if let TX::Walrus(l, _) = e.k { r.written.insert(l); }));
        // `for row in rows: row.append(x)`: not one list, which could be compared with others in front of the loop
        for l in std::mem::take(&mut r.grown) {
            if r.written.contains(&l) || vars.contains(&l) {
                r.changes.sizes.insert(self.c.t.sh(self.f.locals[l as usize].ty));
                r.changes.elems.insert(self.c.t.sh(self.f.locals[l as usize].ty));
            } else {
                r.grown.push(l);
            }
        }
        r.written.extend(&r.grown);
        self.add_calls(&mut r.changes);
        // one that is set inside a `try` (`esc`) may be used, too: only an empty piece of assembler gets its address
        let plain = |l: &LocalId| self.f.locals[*l as usize].store == Store::Plain;
        (ok.get() && !r.changes.unknown && r.written.iter().all(plain)).then_some(r)
    }

    /// How many nodes does something slow count? A function that is as small as it looks counts its own.
    fn call_weight(&self, e: &TE) -> u32 {
        let TX::Call(i, _) = &e.k else { return SLOW };
        let (n, ok) = (std::cell::Cell::new(0), std::cell::Cell::new(true));
        deep(&self.c.insts[*i as usize].body.stmts, &mut |e| {
            n.set(n.get() + 1);
            ok.set(ok.get() && !self.is_slow(e));
        }, &mut |s| ok.set(ok.get() && !matches!(s.k, SX::For(..) | SX::While(..) | SX::Try { .. } | SX::Raise(_))));
        if ok.get() { n.get().min(SLOW) } else { SLOW }
    }
    /// Does this operation take much longer than the check of an index?
    pub fn runs_long(&self, e: &TE) -> bool {
        self.is_slow(e)
    }
    fn is_slow(&self, e: &TE) -> bool {
        match &e.k {
            TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::FStr(_) | TX::List(_) | TX::Set(_) | TX::Dict(_) | TX::Slice(..) | TX::Variant(..) | TX::MakeItem(..) => true,
            TX::New(..) => !self.is_struct(e.ty),
            TX::Index(b, _) => !matches!(self.c.t.k(b.ty), TyK::List(_)),
            TX::Op(n, v) => !matches!(*n, "len" | "min2" | "max2" | "abs" | "ord" | "float.quotient" | "list.append" | "local.checked" | "local.mark" | "int.bit_count" | "int.bit_length") || *n == "ord" && !matches!(v[0].k, TX::Local(_)),
            _ => false,
        }
    }

    /// Is this the plain loop `for v in range(a, b)`? Returns its variable.
    pub(super) fn counting(&self, s: &LoopSrc) -> Option<LocalId> {
        let step_one = matches!(s.e.get(2).map(|e| &e.k), Some(TX::Int(1)));
        let v = *s.vars.first()?;
        (s.kind == Src::Range && step_one && v != u32::MAX && self.f.locals[v as usize].store == Store::Plain && !self.f.esc.contains(&v)).then_some(v)
    }

    pub fn fast_nest(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], els: &[TS]) -> bool {
        if self.f.gen || self.many_nests() || self.f.loose.is_some() || super::why::plain_loops() || off("nest") || srcs.iter().any(|s| matches!(s.kind, Src::Iter | Src::Chan | Src::RevList)) {
            return false;
        }
        let vars: Vec<LocalId> = srcs.iter().flat_map(|s| &s.vars).copied().filter(|v| *v != u32::MAX).collect();
        let Some(mut body) = self.loop_body(b, None, &vars) else { return false };
        if vars.iter().any(|v| self.f.locals[*v as usize].store != Store::Plain) {
            return false;
        }
        let innermost = !has_loops(b);
        let first_id = self.n;
        // a loop with few rounds does not make up for the tests in front of it
        let mut may_test = true;
        let written = body.written.clone();
        // rounds that can go side by side gain so much without the tests of the places that the loop may be larger, see apart.rs
        let side = may_test && self.could_go_side_by_side(srcs, b, els);
        let mut fill = if innermost && els.is_empty() && !side { self.fills(srcs, b, &written, &vars) } else { None };
        let (mut tests, mut start, mut ascii) = (String::new(), None, None);
        let (mut head, conds, mut pre, steps, sc, sums, rest) = loop {
            let mut head = String::from("{\n");
            let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
            let counters = self.sources(&mut head, srcs, &mut conds, &mut pre, &mut steps);
            let text = self.f.walk.clone().filter(|_| fill.is_some() && srcs.iter().any(|s| s.kind == Src::Str));
            self.presize(&mut head, srcs, b, &conds);
            let simple = srcs.iter().all(|s| matches!(s.kind, Src::Range | Src::RevRange | Src::List | Src::Count | Src::Str));
            let ok = format!("k{}", self.id());
            writeln!(head, "bool {ok} = {};", if simple && !conds.is_empty() { conds.join(" && ") } else { "true".into() }).unwrap();
            // the ranges of the loop variables that nothing else sets
            let mut ranges = Vars::new();
            for (s, c) in srcs.iter().zip(&counters) {
                let (Some(c), Some(&v)) = (c, s.vars.first()) else { continue };
                if v == u32::MAX || written.contains(&v) || vars.iter().filter(|x| **x == v).count() > 1 {
                    continue;
                }
                if let (Src::Count, Some((_, _, size))) = (s.kind, &text) {
                    // a text has at most as many characters as bytes
                    let (n, bits) = (format!("z{}", self.id()), self.bits(&s.e[0]).max(47) + 1);
                    if bits < 62 {
                        writeln!(head, "const i64 {n}_ = {}, {n} = {n}_ + {size} - 1;", c.lo).unwrap();
                        ranges.insert(v, (self.constant_now(&s.e[0]).map_or(Num::var(format!("{n}_"), bits), Num::is), Num::var(n, bits)));
                    }
                } else if let Some(r) = self.counter_range(&mut head, s, c, srcs, &counters, &ok) {
                    ranges.insert(v, r);
                }
            }
            body.written.extend(&vars);
            let mut sc = self.new_scan(body, ok.clone(), b);
            // for a matrix product, and for the blocks of blocks.rs, every place needs its test in front
            sc.strict = innermost && (self.block_like(b) || self.stores_checked(b, srcs)) && self.all_even(b, srcs);
            // when nothing is left but arithmetic, the loop becomes vectors: worth a second copy, however long it is
            let smooth = innermost && self.smooth(b) && self.all_even(b, srcs);
            sc.kernel = sc.strict || srcs.len() == 1 && self.kernel_like(b);
            if fill.is_some() {
                (sc.strict, sc.kernel) = (true, true);
            }
            sc.may_test |= (sc.kernel || smooth || side) && sc.body.weight <= HEAVY;
            if !may_test || self.ends_soon(srcs, sc.open.len()) {
                (sc.may_test, sc.kernel, sc.strict) = (false, false, false);
            }
            if !sc.may_test && sc.body.weight > HEAVY {
                return false;
            }
            sc.versions = srcs.iter().any(|s| self.step_of(s).is_none());
            sc.inner = vars.first().copied();
            let rounds = if conds.len() == 1 && !conds[0].contains('?') { conds[0].split_once(" < ") } else { None };
            sc.rounds = rounds.map(|(lo, hi)| format!("{hi} - {lo}"));
            let begin = fill.as_ref().and_then(|f| ranges.get(&f.var)).map(|r| r.0.clone());
            self.scan_block(&mut head, b, &mut ranges, &mut sc);
            // Places that keep their check are better left to the inner loops, which would be written twice again; and one place in many
            // is not worth it.
            let rest = sc.open.iter().filter(|i| !matches!(sc.places.get(*i), Some(Place::Inside(_) | Place::Row(..)))).count() as u32;
            let done = sc.open.len() as u32 - rest;
            if fill.is_some() {
                let bounds = if rest == 0 && !self.f.asks { rounds.zip(begin).and_then(|(r, begin)| self.fill_tests(fill.as_ref().unwrap(), &sc, r, begin)) } else { None };
                let Some((test, first)) = bounds else {
                    fill = None;
                    body = sc.body;
                    continue;
                };
                tests = test;
                if let Some((l, i, _)) = &text {
                    // without characters of more than a byte the next one is read without a question
                    tests += &format!("if (!cy_s_ascii({l})) {ok} = false;\n");
                    let from = format!("bg_str_next({l}, ");
                    ascii = pre.split_once(&from).and_then(|x| x.1.split_once(',')).map(|(d, _)| (format!("{from}{d}, &{i})"), format!("cy_s_char((u8){d}[{i}++])")));
                }
                start = first;
                sc.versions = true;
                break (head, conds, pre, steps, sc, vec![], rest);
            }
            if sc.may_test && !sc.kernel && (rest > 0 && (!innermost || rest > 2 * done) || sc.body.weight > if smooth || side { HEAVY } else { SOME + EACH * done }) {
                may_test = false;
                body = sc.body;
                continue;
            }
            if sc.places.is_empty() {
                self.n = self.n.max(first_id);
                return false;
            }
            let sums = if innermost && sc.may_test && rest == 0 && rounds.is_some() { self.small_sums(b) } else { vec![] };
            if let (Some((lo, hi)), false) = (rounds, sums.is_empty()) {
                let fit = self.sums_fit(&sums, &format!("{hi} - {lo}"));
                writeln!(head, "if (!({fit})) {ok} = false;").unwrap();
                sc.versions = true;
            }
            break (head, conds, pre, steps, sc, sums, rest);
        };
        self.write_tests(&mut head, &sc);
        head += &tests;
        if self.f.card {
            o.push_str("cyg_flush(&card_);\n"); // the tests read lists, and the loop may do so, too
        }
        o.push_str(&head);
        let line = format!("for (; {}; {})", if conds.is_empty() { "1".to_string() } else { conds.join(" && ") }, steps.join(", "));
        let kernel = match srcs {
            // it does all rounds of the loop
            [s] if sc.kernel && els.is_empty() && fill.is_none() && !self.some_rounds(s) => self.product(s, b, &sc).or_else(|| self.turn(s, b, &sc)).or_else(|| self.sums(s, b, &sc)),
            _ => None,
        };
        if self.f.asks {
            return kernel.is_some();
        }
        if innermost && rest == 0 {
            cores::without_limits(&mut pre);
        }
        let ahead = if kernel.is_some() { String::new() } else { self.look_ahead(o, srcs, &conds, &pre, &steps, b) };
        let alone = self.f.alone;
        let (filled, ascii_text) = (fill.is_some(), ascii.is_some());
        if let (Some(f), Some((name, _))) = (&mut fill, &start) {
            f.name = name.clone();
        }
        self.filling = fill;
        self.two_versions(o, sc, |g: &mut Self, o: &mut String| {
            if filled {
                o.push_str(&start.map_or(String::new(), |s| s.1));
                let quick = ascii.map_or(pre.clone(), |(from, to)| pre.replace(&from, &to));
                let mut rounds = String::new();
                g.loop_with(&mut rounds, &line, &(quick + &ahead), b, els);
                if let Some(ch) = text_var(srcs).filter(|v| ascii_text && !written.contains(v)) {
                    g.same_chars(o, &mut rounds, ch, &|l| written.contains(&l) || vars.contains(&l));
                }
                o.push_str(&rounds);
                return;
            }
            g.f.alone |= kernel.is_some(); // what the kernel leaves is small
            if let Some(p) = &kernel {
                writeln!(o, "bool p_ = false;\n{p}if (!p_) {{").unwrap();
            }
            g.unchecked_sums(&sums, |g| {
                g.blocks(o, srcs, &conds, &pre, &steps, b);
                let copies = g.unrolled(srcs, b);
                g.lanes_before(o, srcs, &conds, &pre, b, els);
                let pre = pre.clone() + &ahead;
                let many = g.remainder_sum(o, srcs, &conds, &steps, &pre, b, els);
                if !g.wrapped_loop(o, srcs, &conds, &steps, &pre, b, els) { g.loop_with(o, &(copies + &line), &pre, b, els); }
                if many { o.push_str("}\n"); }
            });
            if kernel.is_some() {
                o.push_str("}\n");
            }
        }, |g: &mut Self, o: &mut String| {
            g.f.alone = true; // no need to share the loops of the rare version
            g.loop_with(o, &line, &pre, b, els)
        });
        self.f.alone = alone;
        o.push_str("}\n");
        true
    }
    /// Does a matrix kernel do the work of this loop?
    pub fn has_kernel(&mut self, srcs: &[LoopSrc], b: &[TS]) -> bool {
        if srcs.len() != 1 || !self.kernel_like(b) {
            return false;
        }
        self.f.asks = true;
        let r = self.fast_nest(&mut String::new(), srcs, b, &[]);
        self.f.asks = false;
        r
    }

    /// The same for `while c:`, whose variables have no range that is known before
    pub fn fast_while(&mut self, o: &mut String, c: &TE, b: &[TS], els: &[TS]) -> bool {
        if off("nest") {
            return false;
        }
        if self.f.gen || self.f.card || self.many_nests() || self.f.loose.is_some() {
            return false;
        }
        let Some(body) = self.loop_body(b, Some(c), &[]) else { return false };
        let ok = format!("k{}", self.id());
        let mut head = format!("{{\nbool {ok} = true;\n");
        let mut sc = self.new_scan(body, ok, b);
        if sc.body.weight > HEAVY {
            return false;
        }
        sc.may_test = false; // nothing is known in front of it
        let mut vars = Vars::new();
        self.scan_expr(&mut head, c, &mut vars, &mut sc);
        self.scan_block(&mut head, b, &mut vars, &mut sc);
        if sc.places.is_empty() {
            return false;
        }
        self.write_tests(&mut head, &sc);
        o.push_str(&head);
        let ahead = self.look_ahead_while(o, c, b);
        let run = |g: &mut Self, o: &mut String, pre: &str| {
            let c = g.ex(c);
            g.loop_with(o, &format!("while ({c})"), pre, b, els);
        };
        self.two_versions(o, sc, |g: &mut Self, o: &mut String| run(g, o, &ahead), |g: &mut Self, o: &mut String| run(g, o, ""));
        o.push_str("}\n");
        true
    }

    fn many_nests(&self) -> bool {
        self.f.nests.iter().filter(|n| n.twice).count() > TWICE
    }
    /// Is it known that the loop ends after a few rounds? One with several places to test is worth it earlier.
    fn ends_soon(&self, srcs: &[LoopSrc], places: usize) -> bool {
        let few = (24 / places.max(1) as i64).clamp(4, 12);
        srcs.iter().any(|s| match s.kind {
            Src::Range | Src::RevRange => {
                let far = match (self.constant_now(&s.e[0]), self.constant_now(&s.e[1])) {
                    (Some(a), Some(b)) => Some(b - a),
                    // from x - 1 to x + 2
                    _ => match (beside(&s.e[0]), beside(&s.e[1])) {
                        (Some((x, a)), Some((y, b))) if x == y => i64::try_from(b - a).ok(),
                        _ => None,
                    },
                };
                matches!((far, self.step_of(s)), (Some(d), Some(k)) if d / k < few)
            }
            Src::List => match &s.e[0].k {
                TX::List(v) => (v.len() as i64) < few,
                _ => self.list_facts(&s.e[0]).len.is_some_and(|n| n < few),
            },
            _ => false,
        })
    }
    /// Does the loop have the form of a matrix product or of a copy that turns a matrix?
    fn kernel_like(&self, b: &[TS]) -> bool {
        match b {
            [TS { k: SX::For(_, inner, _), .. }] | [TS { k: SX::Set(..), .. }, TS { k: SX::For(_, inner, _), .. }] | [TS { k: SX::Set(..), .. }, TS { k: SX::For(_, inner, _), .. }, TS { k: SX::Set(..), .. }] => {
                self.kernel_like(inner) || matches!(&inner[..], [TS { k: SX::Set(x, _) | SX::Aug(x, ..), .. }] if self.c.t.is_float(x.ty))
            }
            _ => false,
        }
    }
    /// Would the places that this loop stores into have checks between them that blocks.rs can move behind the block? Checks of indices do not count,
    /// nor those of the sums that indices are made of.
    fn stores_checked(&self, b: &[TS], srcs: &[LoopSrc]) -> bool {
        fn checked(g: &Gen, e: &TE) -> bool {
            let own = match &e.k {
                TX::Index(b, _) => return checked(g, b),
                TX::Num(x) => match (g.k(x.ty), g.k(e.ty)) {
                    (TyK::Int(a), TyK::Int(b)) => !a.fits_in(b) && !g.is_sure(e),
                    (TyK::F64 | TyK::F32, TyK::Int(_)) => true,
                    (TyK::Int(IntK::I64), TyK::F64 | TyK::F32) => const_val(x).is_none() && !g.fits_i32(x),
                    _ => false,
                },
                TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, ..) => matches!(g.k(e.ty), TyK::Int(_)) && !g.is_sure(e),
                TX::Bin(BinOp::Shl, _, c) => g.k(e.ty) == TyK::Int(IntK::I64) && const_val(c).is_some() && !g.is_sure(e),
                TX::Bin(BinOp::Div, _, d) => const_val(d).is_none() && !matches!(d.k, TX::Float(_)),
                _ => false,
            };
            let hit = std::cell::Cell::new(own);
            walk_expr(e, &mut |x| hit.set(hit.get() || checked(g, x)), &mut |_| {});
            hit.get()
        }
        let vars = |l: LocalId| self.step_in(srcs, l);
        let moves = super::lanes::Moves::new(&vars, b, true);
        let element = |p: &TE| matches!(&p.k, TX::Index(l, _) if matches!(self.k(l.ty), TyK::List(_)));
        let (stores, hit) = (std::cell::Cell::new(false), std::cell::Cell::new(false));
        deep(b, &mut |_| {}, &mut |s| match &s.k {
            SX::Set(p, v) => {
                stores.set(stores.get() || element(p));
                hit.set(hit.get() || self.slope(v, &moves).is_none() && checked(self, v));
            }
            SX::Aug(p, _, v) => {
                stores.set(stores.get() || element(p));
                hit.set(hit.get() || matches!(self.k(p.ty), TyK::Int(_)) && !self.aug_sure(p) || checked(self, v));
            }
            _ => {}
        });
        stores.get() && hit.get()
    }
    /// The step of a variable of these sources: Some(None) when it does not move evenly
    fn step_in(&self, srcs: &[LoopSrc], l: LocalId) -> Option<Option<i64>> {
        srcs.iter().find_map(|s| s.vars.contains(&l).then(|| if s.kind == Src::List { None } else { self.step_of(s) }))
    }
    /// Does the loop collect sums or lists, as blocks.rs wants it?
    fn block_like(&self, b: &[TS]) -> bool {
        b.iter().any(|s| match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, v @ TE { k: TX::Bin(BinOp::Add | BinOp::Sub, a, b), .. }) => {
                self.c.t.sh(v.ty) == INT && !self.is_sure(v) && [a, b].iter().any(|x| matches!(x.k, TX::Local(m) if m == *l) || matches!(x.k, TX::Bin(..)) && uses(x, *l))
            }
            SX::Expr(TE { k: TX::Op("list.append", _), .. }) => true,
            SX::If(_, a, b) => self.block_like(a) || self.block_like(b),
            _ => false,
        })
    }
    /// Do all indices move evenly with the loop, whatever its statements compute?
    fn all_even(&self, b: &[TS], srcs: &[LoopSrc]) -> bool {
        let vars = |l: LocalId| self.step_in(srcs, l);
        let moves = super::lanes::Moves::new(&vars, b, true);
        let ok = std::cell::Cell::new(true);
        let element = |p: &TE| matches!(&p.k, TX::Index(l, _) if matches!(self.k(l.ty), TyK::List(_)));
        deep(b, &mut |e| if let TX::Index(_, i) = &e.k { ok.set(ok.get() && (self.is_sure(e) || self.slope(i, &moves).is_some())) }, &mut |s| match &s.k {
            SX::Set(p, _) | SX::Aug(p, ..) => ok.set(ok.get() && (matches!(p.k, TX::Local(_)) || matches!(p.k, TX::Global { .. }) && matches!(s.k, SX::Set(..)) || element(p))),
            _ => {}
        });
        ok.get()
    }
    fn new_scan(&self, body: Doings, ok: String, b: &[TS]) -> Scan {
        let c = &body.changes;
        // stores of bytes and of references may hit the header of a list, as far as the C compiler knows, and calls anything
        let reread = c.allocates || !c.sizes.is_empty() || c.elems.iter().any(|t| matches!(self.c.t.k(*t), TyK::List(x) if self.is_ptr(*x) || matches!(self.c.t.k(*x), TyK::Bool | TyK::Int(IntK::U8 | IntK::I8))));
        // which elements still have a check, and which variables are part of indices?
        let (mut open, mut by_type, mut indexed) = (vec![], true, HashSet::new());
        let locals = |e: &TE, set: &mut HashSet<LocalId>| stmts::each_expr(e, &mut |x| if let TX::Local(l) = x.k { set.insert(l); });
        deep(b, &mut |e| {
            if let TX::Index(b, i) = &e.k {
                if matches!(self.c.t.k(b.ty), TyK::List(_)) && !self.nest_has(i) {
                    locals(i, &mut indexed);
                    if !self.is_sure(e) {
                        open.push(&**i as *const TE);
                        by_type &= self.narrow_type(i);
                    }
                }
            }
        }, &mut |_| {});
        for _ in 0..4 {
            let n = indexed.len();
            deep(b, &mut |_| {}, &mut |s| if let SX::Set(TE { k: TX::Local(l), .. }, v) = &s.k { if indexed.contains(l) { locals(v, &mut indexed) } });
            if indexed.len() == n {
                break;
            }
        }
        let may_test = !open.is_empty() && body.weight <= HEAVY.min(SOME + EACH * open.len() as u32);
        Scan {
            body, names: HashMap::new(), places: HashMap::new(), plain: HashSet::new(), hulls: HashMap::new(), loops: HashSet::new(), tested: HashSet::new(), ends: Map::new(), rows: Map::new(), ok, versions: false, may_test, reread,
            kernel: false, strict: false, lists: vec![], inner: None, rounds: None, row_rounds: String::new(), open, indexed, by_type, spans: HashMap::new(),
        }
    }
    fn two_versions(&mut self, o: &mut String, sc: Scan, fast: impl FnOnce(&mut Self, &mut String), slow: impl FnOnce(&mut Self, &mut String)) {
        if sc.versions {
            writeln!(o, "if ({}) {{", sc.ok).unwrap();
        }
        let mut held = sc.lists;
        held.retain(|l| !self.f.nests.iter().any(|n| n.held.contains(l)));
        if !sc.body.changes.allocates {
            held.clear();
        }
        if !held.is_empty() {
            // The collector must find the lists though the loop only has addresses inside of them.
            let q = format!("q{}", self.id());
            writeln!(o, "const void* {q}[] = {{ {} }}; CY_ESC({q});", held.join(", ")).unwrap();
        }
        let (fill, mut plain) = (self.filling.take(), sc.plain);
        plain.extend(fill.iter().flat_map(|f| &f.sums));
        self.f.nests.push(Nest { fill, places: sc.places, plain, loops: sc.loops, held, strict: sc.strict, twice: sc.versions, ..Nest::default() });
        fast(self, o);
        self.f.nests.pop();
        if sc.versions {
            o.push_str("} else {\n");
            let old = std::mem::replace(&mut self.f.no_ahead, true); // hardly ever runs
            slow(self, o);
            self.f.no_ahead = old;
            o.push_str("}\n");
        }
    }

    // ---------------------------------------------------------------- ranges of loop variables

    /// The step of a range: known, or None
    pub(super) fn step_of(&self, s: &LoopSrc) -> Option<i64> {
        match s.kind {
            Src::Range | Src::RevRange => small(&s.e[2]).filter(|k| *k != 0),
            _ => Some(1),
        }
    }
    /// The value of an expression in front of the loop, when it is known
    fn constant_now(&self, e: &TE) -> Option<i64> {
        small(e).or_else(|| self.span_of(e).filter(|x| x.0 == x.1 && x.0.abs() < 1 << 40).map(|x| x.0 as i64))
    }
    fn counter_range(&mut self, o: &mut String, s: &LoopSrc, c: &Counter, srcs: &[LoopSrc], all: &[Option<Counter>], ok: &str) -> Option<Span2> {
        let n = format!("z{}", self.id());
        match s.kind {
            Src::Range | Src::RevRange => {
                let bits = (self.bits(&s.e[0]).max(self.bits(&s.e[1])) + 1).min(62);
                let mut limit = |g: &Self, e: &TE, x: &str, tag: &str| match g.constant_now(e) {
                    Some(v) => Num::is(v),
                    None => {
                        writeln!(o, "const i64 {n}{tag} = {x};").unwrap();
                        Num::var(format!("{n}{tag}"), bits)
                    }
                };
                let (lo, hi) = (limit(self, &s.e[0], &c.lo, "_"), limit(self, &s.e[1], &c.hi, ""));
                let step = self.step_of(s);
                if step.is_none() {
                    writeln!(o, "if ({} <= 0) {ok} = false;", c.step).unwrap();
                }
                Some(if step.is_some_and(|k| k < 0) { (hi.plus(1), lo) } else { (lo, hi.plus(-1)) })
            }
            Src::Count => {
                // as many rounds as the shortest list next to it has elements
                let (_, c1) = srcs.iter().zip(all).find(|(s, c)| s.kind == Src::List && c.as_ref().is_some_and(|c| c.still))?;
                let bits = self.bits(&s.e[0]).max(47) + 1;
                writeln!(o, "const i64 {n}_ = {}, {n} = {n}_ + {} - 1;", c.lo, c1.as_ref().unwrap().hi).unwrap();
                (bits < 62).then(|| (self.constant_now(&s.e[0]).map_or(Num::var(format!("{n}_"), bits), Num::is), Num::var(n, bits)))
            }
            _ => None,
        }
    }
    /// `l.append(x)` in a loop whose checks are hoisted: `l` is a variable of the function.
    pub fn append_to(&self, v: &[TE]) -> Option<LocalId> {
        let TX::Local(l) = v[0].k else { return None };
        (self.f.locals[l as usize].store == Store::Plain && !self.f.esc.contains(&l) && self.eff(&v[1]) < 2).then_some(l)
    }

    // ---------------------------------------------------------------- matrix kernels

    /// `for r: for k: for c: x[..r..c] += a[..r..k] * y[..k..c]` with the first two loops in any order, or without the first one, on flat
    /// lists of floats: the C code that calls the matrix kernel instead, sets the variables of the loops as they would leave them, and says
    /// so in `p_`.
    fn product(&mut self, s: &LoopSrc, b: &[TS], sc: &Scan) -> Option<String> {
        let mut loops = vec![s];
        let mut body = b;
        while let [TS { k: SX::For(srcs, inner, after), .. }] = body {
            if !after.is_empty() { return None; }
            let [one] = &srcs[..] else { return None };
            loops.push(one);
            body = inner;
        }
        // x = a[...] before the innermost loop
        let mut scalar = None;
        if let [TS { k: SX::Set(p, v), .. }, TS { k: SX::For(srcs, inner, after), .. }] = body {
            if !after.is_empty() { return None; }
            let (TX::Local(l), [one]) = (&p.k, &srcs[..]) else { return None };
            scalar = Some((*l, v));
            loops.push(one);
            body = inner;
        }
        let [TS { k: last, .. }] = body else { return None };
        if !(2..=3).contains(&loops.len()) {
            return None;
        }
        let vars: Vec<LocalId> = loops.iter().map(|s| self.counting(s)).collect::<Option<_>>()?;
        // x += p, or x = x + p
        let (x, p) = match last {
            SX::Aug(x, BinOp::Add, p) => (x, p),
            SX::Set(x, TE { k: TX::Bin(BinOp::Add, l, p), .. }) if self.nest_key(x).is_some() && self.nest_key(x) == self.nest_key(l) => (x, &**p),
            _ => return None,
        };
        let float = match self.k(x.ty) {
            TyK::F32 => "f32",
            TyK::F64 => "f64",
            _ => return None,
        };
        let TX::Bin(BinOp::Mul, l, r) = &p.k else { return None };
        let c = *vars.last()?;
        let place = |e: &TE| if let TX::Index(b, i) = &e.k { Some(((**b).clone(), (**i).clone())) } else { None };
        // which factor does not move with the innermost loop?
        let mut found = None;
        for (f, g) in [(l, r), (r, l)] {
            let first = match (&f.k, &scalar) {
                (TX::Local(v), Some((s, a))) if v == s => place(a),
                (TX::Index(..), None) => place(f),
                _ => None,
            };
            if let (Some(a), Some(y)) = (first, place(g)) {
                if !uses(&a.1, c) && uses(&y.1, c) {
                    found = Some((a, y));
                    break;
                }
            }
        }
        let (a, y) = found?;
        let x = place(x)?;
        let same = |g: &Self, b: &TE| matches!(g.k(b.ty), TyK::List(t) if g.k(t) == if float == "f32" { TyK::F32 } else { TyK::F64 });
        if ![&x, &a, &y].iter().all(|p| same(self, &p.0)) {
            return None;
        }
        // x moves with one of the outer loops (the rows), y with the other one
        let (row, k) = match vars[..] {
            [k, _] => (None, k),
            [u, v, _] if uses(&x.1, u) && !uses(&x.1, v) => (Some(u), v),
            [u, v, _] if uses(&x.1, v) && !uses(&x.1, u) => (Some(v), u),
            _ => return None,
        };
        if uses(&x.1, k) || row.is_some_and(|r| uses(&y.1, r)) {
            return None;
        }
        let all: Vars = vars.iter().map(|v| (*v, (Num::is(0), Num::is(0)))).collect();
        let step = |g: &Self, e: &TE, v: LocalId| g.coefficient(e, v, &all, sc);
        if step(self, &x.1, c)? != "1" || step(self, &y.1, c)? != "1" {
            return None;
        }
        let zero = || Some("0".to_string());
        let (xr, ar) = match row {
            Some(r) => (step(self, &x.1, r)?, step(self, &a.1, r)?),
            None => (zero()?, zero()?),
        };
        let (ak, yk) = (step(self, &a.1, k)?, step(self, &y.1, k)?);
        let mut o = String::from("{\n");
        let mut counts = HashMap::new();
        for (s, v) in loops.iter().zip(&vars) {
            // the loops are independent of one another
            if s.e[..2].iter().any(|e| vars.iter().any(|v| uses(e, *v))) {
                return None;
            }
            let (lo, hi) = (self.raw(&s.e[0], &all, sc)?, self.raw(&s.e[1], &all, sc)?);
            let n = format!("n{}", self.id());
            writeln!(o, "const i64 {n}l = {lo}, {n} = {hi} - {n}l;").unwrap();
            counts.insert(*v, n);
        }
        let at = |g: &Self, p: &(TE, TE)| -> Option<(String, String)> {
            g.hull(p, sc)
        };
        let ((xt, xh), (at_, ah), (yt, yh)) = (at(self, &x)?, at(self, &a)?, at(self, &y)?);
        let rows = row.map(|r| counts[&r].clone()).unwrap_or("1".into());
        let (nk, nc) = (&counts[&k], &counts[&c]);
        let wide = if row.is_some() { format!(" && {xr} >= {nc}") } else { String::new() };
        let free = self.ranges_apart((&x.0, &xh), &[(&a.0, &ah), (&y.0, &yh)]);
        writeln!(o, "if ({rows} > 0 && {nk} > 1 && {nc} > 3 && (f64){rows} * (f64){nk} * (f64){nc} >= 256{wide} && {free}) {{").unwrap();
        for v in &vars {
            writeln!(o, "v{v} = {}l;", counts[v]).unwrap();
        }
        writeln!(o, "cy_gemm_{float}(&{xt}, {xr}, &{at_}, {ar}, {ak}, &{yt}, {yk}, {rows}, {nk}, {nc});").unwrap();
        for v in &vars {
            writeln!(o, "v{v} = {n}l + {n} - 1;", n = counts[v]).unwrap();
        }
        if let Some((l, _)) = scalar {
            writeln!(o, "v{l} = {at_};").unwrap();
        }
        o.push_str("p_ = true;\n}\n}\n");
        Some(o)
    }
    /// Lower bound and number of rounds of loops that do not depend on one another
    fn rounds(&mut self, o: &mut String, loops: &[&LoopSrc], vars: &[LocalId], sc: &Scan) -> Option<HashMap<LocalId, String>> {
        let all: Vars = vars.iter().map(|v| (*v, (Num::is(0), Num::is(0)))).collect();
        let mut counts = HashMap::new();
        for (s, v) in loops.iter().zip(vars) {
            if s.e[..2].iter().any(|e| vars.iter().any(|v| uses(e, *v))) {
                return None;
            }
            let (lo, hi) = (self.raw(&s.e[0], &all, sc)?, self.raw(&s.e[1], &all, sc)?);
            let n = format!("n{}", self.id());
            writeln!(o, "const i64 {n}l = {lo}, {n} = {hi} - {n}l;").unwrap();
            counts.insert(*v, n);
        }
        Some(counts)
    }
    /// Text of a checked element, and the range of memory that it moves in
    fn hull(&self, p: &(TE, TE), sc: &Scan) -> Option<(String, String)> {
        let key = format!("{}[{}]", self.nest_key(&p.0)?, self.nest_key(&p.1)?);
        let Hull { data: d, low, high, text } = sc.hulls.get(&key)?;
        Some((text.clone(), format!("(char*)({d} + {low}), (char*)({d} + {high})")))
    }
    fn float_list(&self, t: Ty) -> Option<&'static str> {
        let TyK::List(t) = self.k(t) else { return None };
        match self.k(t) {
            TyK::F32 => Some("f32"),
            TyK::F64 => Some("f64"),
            _ => None,
        }
    }

    /// `for i: for j: x[i + j * a] = y[i * b + j]`: a transposed copy
    fn turn(&mut self, s: &LoopSrc, b: &[TS], sc: &Scan) -> Option<String> {
        let [TS { k: SX::For(srcs, inner, after), .. }] = b else { return None };
        if !after.is_empty() { return None; }
        let ([one], [TS { k: SX::Set(x, y), .. }]) = (&srcs[..], &inner[..]) else { return None };
        let (TX::Index(xb, xi), TX::Index(yb, yi)) = (&x.k, &y.k) else { return None };
        let float = self.float_list(xb.ty).filter(|f| self.float_list(yb.ty) == Some(f))?;
        let vars = [self.counting(s)?, self.counting(one)?];
        let all: Vars = vars.iter().map(|v| (*v, (Num::is(0), Num::is(0)))).collect();
        let step = |g: &Self, e: &TE, v: LocalId| g.coefficient(e, v, &all, sc);
        // i: moves x by one, j: moves y by one
        let (i, j) = if step(self, xi, vars[0])? == "1" && step(self, yi, vars[1])? == "1" { (vars[0], vars[1]) } else { (vars[1], vars[0]) };
        let (xs, ys) = (step(self, xi, j)?, step(self, yi, i)?);
        if step(self, xi, i)? != "1" || step(self, yi, j)? != "1" || xs == "0" || ys == "0" || xs == "1" || ys == "1" {
            return None;
        }
        let mut o = String::from("{\n");
        let counts = self.rounds(&mut o, &[s, one], &vars, sc)?;
        let ((xt, xh), (yt, yh)) = (self.hull(&((**xb).clone(), (**xi).clone()), sc)?, self.hull(&((**yb).clone(), (**yi).clone()), sc)?);
        let (ni, nj) = (&counts[&i], &counts[&j]);
        let free = self.ranges_apart((xb, &xh), &[(yb, &yh)]);
        writeln!(o, "if ({ni} > 7 && {nj} > 7 && {xs} >= {ni} && {free}) {{").unwrap();
        vars.iter().for_each(|v| writeln!(o, "v{v} = {}l;", counts[v]).unwrap());
        writeln!(o, "cy_turn_{float}(&{xt}, {xs}, &{yt}, {ys}, {ni}, {nj});").unwrap();
        vars.iter().for_each(|v| writeln!(o, "v{v} = {n}l + {n} - 1;", n = counts[v]).unwrap());
        o.push_str("p_ = true;\n}\n}\n");
        Some(o)
    }

    /// The product as it is taught: `for r: for c: s = 0.0; for k: s += a[r, k] * y[k, c]; x[r, c] = s`
    fn sums(&mut self, s: &LoopSrc, b: &[TS], sc: &Scan) -> Option<String> {
        let [TS { k: SX::For(srcs, body, after), .. }] = b else { return None };
        if !after.is_empty() { return None; }
        let ([second], [TS { k: SX::Set(t0, first), .. }, TS { k: SX::For(ks, inner, after), .. }, TS { k: SX::Set(x, t2), .. }]) = (&srcs[..], &body[..]) else { return None };
        if !after.is_empty() { return None; }
        let [third] = &ks[..] else { return None };
        let (t1, p) = match &inner[..] {
            [TS { k: SX::Aug(t, BinOp::Add, p), .. }] => (t, p),
            [TS { k: SX::Set(t, TE { k: TX::Bin(BinOp::Add, u, p), .. }), .. }] if matches!((&t.k, &u.k), (TX::Local(a), TX::Local(b)) if a == b) => (t, &**p),
            _ => return None,
        };
        let (TX::Local(l), TX::Local(l1), TX::Local(l2), TX::Float(first)) = (&t0.k, &t1.k, &t2.k, &first.k) else { return None };
        if l != l1 || l != l2 {
            return None;
        }
        let (TX::Index(xb, xi), TX::Bin(BinOp::Mul, f, g)) = (&x.k, &p.k) else { return None };
        let (TX::Index(fb, fi), TX::Index(gb, gi)) = (&f.k, &g.k) else { return None };
        let float = self.float_list(xb.ty).filter(|t| self.float_list(fb.ty) == Some(t) && self.float_list(gb.ty) == Some(t))?;
        let vars = [self.counting(s)?, self.counting(second)?, self.counting(third)?];
        let k = vars[2];
        if uses(xi, k) {
            return None;
        }
        let all: Vars = vars.iter().map(|v| (*v, (Num::is(0), Num::is(0)))).collect();
        let step = |g: &Self, e: &TE, v: LocalId| g.coefficient(e, v, &all, sc);
        // c moves x and y by one, r moves x and a
        for (r, c) in [(vars[0], vars[1]), (vars[1], vars[0])] {
            for (ab, ai, yb, yi) in [(fb, fi, gb, gi), (gb, gi, fb, fi)] {
                if uses(ai, c) || uses(yi, r) || step(self, xi, c).as_deref() != Some("1") || step(self, yi, c).as_deref() != Some("1") {
                    continue;
                }
                let (xr, ar, ak, yk) = (step(self, xi, r)?, step(self, ai, r)?, step(self, ai, k)?, step(self, yi, k)?);
                let mut o = String::from("{\n");
                let n = self.rounds(&mut o, &[s, second, third], &vars, sc)?;
                let pair = |b: &TE, i: &TE| (b.clone(), i.clone());
                let ((xt, xh), (at, ah), (yt, yh)) = (self.hull(&pair(xb, xi), sc)?, self.hull(&pair(ab, ai), sc)?, self.hull(&pair(yb, yi), sc)?);
                let (rows, nk, nc) = (&n[&r], &n[&k], &n[&c]);
                let free = self.ranges_apart((xb, &xh), &[(ab, &ah), (yb, &yh)]);
                writeln!(o, "if ({rows} > 0 && {nk} > 0 && {nc} > 1 && (f64){rows} * (f64){nk} * (f64){nc} >= 256 && {xr} >= {nc} && {free}) {{").unwrap();
                vars.iter().for_each(|v| writeln!(o, "v{v} = {}l;", n[v]).unwrap());
                writeln!(o, "cy_sums_{float}(&{xt}, {xr}, &{at}, {ar}, {ak}, &{yt}, {yk}, {rows}, {nk}, {nc}, {});", self.ex(&TE { k: TX::Float(*first), ty: t0.ty, sp: t0.sp })).unwrap();
                vars.iter().for_each(|v| writeln!(o, "v{v} = {n}l + {n} - 1;", n = n[v]).unwrap());
                writeln!(o, "v{l} = {xt};").unwrap();
                o.push_str("p_ = true;\n}\n}\n");
                return Some(o);
            }
        }
        None
    }

    /// The number that `v` is multiplied with in an index, as C text; None when it is not such a sum of products.
    fn coefficient(&self, e: &TE, v: LocalId, vars: &Vars, sc: &Scan) -> Option<String> {
        if !uses(e, v) {
            return Some("0".into());
        }
        match &e.k {
            TX::Local(_) => Some("1".into()),
            TX::Bin(BinOp::Mul, a, b) => {
                let (m, f) = if uses(a, v) { (a, b) } else { (b, a) };
                if uses(f, v) || uses_any(f, vars) {
                    return None;
                }
                let (m, f) = (self.coefficient(m, v, vars, sc)?, self.raw(f, vars, sc)?);
                Some(if m == "1" { f } else { format!("({m} * {f})") })
            }
            TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) => {
                let (x, y) = (self.coefficient(a, v, vars, sc)?, self.coefficient(b, v, vars, sc)?);
                Some(match (&x[..], &y[..], op) {
                    (_, "0", _) => x,
                    ("0", _, BinOp::Add) => y,
                    _ => format!("({x} {} {y})", op.symbol()),
                })
            }
            _ => None,
        }
    }

    // ---------------------------------------------------------------- what the nest does

    fn scan_block(&mut self, o: &mut String, b: &[TS], vars: &mut Vars, sc: &mut Scan) {
        let mut inner = vars.clone();
        for s in b {
            self.scan_stmt(o, s, &mut inner, sc);
        }
        // what was set in here is not known behind it, and conditions hold no longer
        ranges::assigned(b, &mut |l| {
            vars.remove(&l);
        });
    }

    fn scan_stmt(&mut self, o: &mut String, s: &TS, vars: &mut Vars, sc: &mut Scan) {
        match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, v) => {
                self.scan_expr(o, v, vars, sc);
                let known = self.c.t.sh(v.ty) == INT && sc.may_test && sc.indexed.contains(l) && self.can_span(v, vars, sc);
                let r = if known { self.span(o, v, vars, sc) } else { None };
                vars.remove(l);
                vars.extend(r.map(|r| (*l, r)));
            }
            SX::Set(p, v) => {
                self.scan_expr(o, v, vars, sc);
                self.scan_expr(o, p, vars, sc);
            }
            SX::Aug(p, _, v) => {
                self.scan_expr(o, p, vars, sc);
                self.scan_expr(o, v, vars, sc);
            }
            SX::If(c, a, b) => {
                self.scan_expr(o, c, vars, sc);
                let mut yes = vars.clone();
                self.narrow(o, c, true, &mut yes, sc, &|l| indexes(a, l));
                self.scan_block(o, a, &mut yes, sc);
                let mut no = vars.clone();
                self.narrow(o, c, false, &mut no, sc, &|l| indexes(b, l));
                self.scan_block(o, b, &mut no, sc);
                for x in [a, b] {
                    ranges::assigned(x, &mut |l| {
                        vars.remove(&l);
                    });
                }
                if b.is_empty() && matches!(a.last().map(|s| &s.k), Some(SX::Continue | SX::Break | SX::Return(_) | SX::Raise(_))) {
                    self.narrow(o, c, false, vars, sc, &|_| true);
                }
            }
            SX::For(srcs, body, els) => {
                srcs.iter().flat_map(|s| &s.e).for_each(|e| self.scan_expr(o, e, vars, sc));
                let mut inner = vars.clone();
                ranges::assigned(std::slice::from_ref(s), &mut |l| {
                    inner.remove(&l);
                });
                let outer = sc.inner;
                if let [one] = &srcs[..] {
                    if let Some((v, r)) = self.inner_range(o, one, body, vars, sc) {
                        inner.insert(v, r);
                        sc.inner = Some(v);
                    }
                }
                self.scan_block(o, body, &mut inner, sc);
                sc.inner = outer;
                ranges::assigned(std::slice::from_ref(s), &mut |l| {
                    vars.remove(&l);
                });
                self.scan_block(o, els, vars, sc);
            }
            SX::While(c, body, els) => {
                ranges::assigned(std::slice::from_ref(s), &mut |l| {
                    vars.remove(&l);
                });
                let outer = sc.inner.take();
                self.scan_expr(o, c, vars, sc);
                self.scan_block(o, body, vars, sc);
                sc.inner = outer;
                self.scan_block(o, els, vars, sc);
            }
            SX::Arms(arms) => {
                for a in arms {
                    self.scan_expr(o, &a.cond, vars, sc);
                    let mut inner = vars.clone();
                    a.binds.iter().for_each(|s| self.scan_stmt(o, s, &mut inner, sc));
                    a.guard.iter().for_each(|g| self.scan_expr(o, g, &mut inner, sc));
                    self.scan_block(o, &a.body, &mut inner, sc);
                }
                ranges::assigned(std::slice::from_ref(s), &mut |l| {
                    vars.remove(&l);
                });
            }
            SX::Block(b) => b.iter().for_each(|s| self.scan_stmt(o, s, vars, sc)),
            SX::Expr(e) | SX::Return(Some(e)) | SX::Raise(Some(e)) => self.scan_expr(o, e, vars, sc),
            _ => {}
        }
    }

    /// The range of the variable of an inner loop `for v in range(...)`
    fn inner_range(&mut self, o: &mut String, s: &LoopSrc, body: &[TS], vars: &Vars, sc: &mut Scan) -> Option<(LocalId, Span2)> {
        let v = *s.vars.first()?;
        if !matches!(s.kind, Src::Range | Src::RevRange) || v == u32::MAX || !sc.may_test || assigns(body, v) || !self.can_span(&s.e[0], vars, sc) || !self.can_span(&s.e[1], vars, sc) {
            return None;
        }
        let step = self.step_of(s)?;
        let (a, z) = (self.span(o, &s.e[0], vars, sc)?, self.span(o, &s.e[1], vars, sc)?);
        sc.loops.insert(s);
        // the first number, or the end, is the smallest one
        let r = if step > 0 { (a.0, z.1.plus(-1)) } else { (z.0.plus(1), a.1) };
        Some((v, r))
    }
    fn scan_expr(&mut self, o: &mut String, e: &TE, vars: &mut Vars, sc: &mut Scan) {
        match &e.k {
            TX::Index(b, i) if matches!(self.c.t.k(b.ty), TyK::List(_)) => {
                if !self.nest_has(i) {
                    self.scan_place(o, e, b, i, vars, sc);
                } else if self.stable(b, sc) {
                    self.scan_row(o, b, i, sc);
                }
                self.scan_expr(o, b, vars, sc);
                self.scan_expr(o, i, vars, sc);
            }
            TX::And(a, b) | TX::Or(a, b) => {
                self.scan_expr(o, a, vars, sc);
                let mut inner = vars.clone();
                self.narrow(o, a, matches!(e.k, TX::And(..)), &mut inner, sc, &|l| index_in(b, l));
                self.scan_expr(o, b, &mut inner, sc);
            }
            TX::Cond(c, a, b) => {
                self.scan_expr(o, c, vars, sc);
                for (x, yes) in [(a, true), (b, false)] {
                    let mut inner = vars.clone();
                    self.narrow(o, c, yes, &mut inner, sc, &|l| index_in(x, l));
                    self.scan_expr(o, x, &mut inner, sc);
                }
            }
            TX::Block(b, r) => {
                b.iter().for_each(|s| self.scan_stmt(o, s, vars, sc));
                self.scan_expr(o, r, vars, sc);
            }
            TX::Walrus(l, x) => {
                self.scan_expr(o, x, vars, sc);
                vars.remove(l);
            }
            _ => {
                let mut kids: Vec<*const TE> = vec![];
                walk_expr(e, &mut |x| kids.push(x), &mut |_| {});
                // SAFETY: the pointers refer into `e`
                kids.into_iter().for_each(|k| self.scan_expr(o, unsafe { &*k }, vars, sc));
            }
        }
        // a variable that the expression sets has no known value in the rest of it
        if has_sets(e) {
            stmts::each_expr(e, &mut |x| match &x.k {
                TX::Walrus(l, _) => {
                    vars.remove(l);
                }
                TX::Block(b, _) => ranges::assigned(b, &mut |l| {
                    vars.remove(&l);
                }),
                _ => {}
            });
        }
    }

    /// `c` is true (or false): `x + 1 < n` bounds x. Only for variables that are used in an index then.
    fn narrow(&mut self, o: &mut String, c: &TE, truth: bool, vars: &mut Vars, sc: &mut Scan, used: &dyn Fn(LocalId) -> bool) {
        match &c.k {
            TX::Not(x) => self.narrow(o, x, !truth, vars, sc, used),
            TX::And(a, b) if truth => {
                self.narrow(o, a, true, vars, sc, used);
                self.narrow(o, b, true, vars, sc, used);
            }
            TX::Or(a, b) if !truth => {
                self.narrow(o, a, false, vars, sc, used);
                self.narrow(o, b, false, vars, sc, used);
            }
            TX::Cmp(op, a, b) if self.c.t.sh(a.ty) == INT && self.c.t.sh(b.ty) == INT && sc.may_test => {
                let not = |op| match op {
                    CmpOp::Lt => CmpOp::Ge,
                    CmpOp::Le => CmpOp::Gt,
                    CmpOp::Gt => CmpOp::Le,
                    CmpOp::Ge => CmpOp::Lt,
                    CmpOp::Eq => CmpOp::Ne,
                    _ => CmpOp::Eq,
                };
                if !matches!(op, CmpOp::Lt | CmpOp::Le | CmpOp::Gt | CmpOp::Ge | CmpOp::Eq | CmpOp::Ne) {
                    return;
                }
                let op = if truth { *op } else { not(*op) };
                for (a, b, op) in [(a, b, op), (b, a, op.flip())] {
                    let Some((l, k)) = offset(a) else { continue };
                    if !vars.contains_key(&l) || !sc.indexed.contains(&l) || !used(l) || !self.can_span(b, vars, sc) {
                        continue;
                    }
                    let Some((low, high)) = self.span(o, b, vars, sc) else { continue };
                    let mut x = vars[&l].clone();
                    if matches!(op, CmpOp::Lt | CmpOp::Le | CmpOp::Eq) {
                        let h = high.plus(-k - (op == CmpOp::Lt) as i64);
                        x.1 = self.least(o, &x.1, &h, true);
                    }
                    if matches!(op, CmpOp::Gt | CmpOp::Ge | CmpOp::Eq) {
                        let h = low.plus(-k + (op == CmpOp::Gt) as i64);
                        x.0 = self.least(o, &x.0, &h, false);
                    }
                    vars.insert(l, x);
                }
            }
            _ => {}
        }
    }
    /// The smaller (or larger) one of two bounds
    fn least(&mut self, o: &mut String, a: &Num, b: &Num, min: bool) -> Num {
        if a.name == b.name {
            return if (a.off < b.off) == min { a.clone() } else { b.clone() };
        }
        let n = format!("z{}", self.id());
        writeln!(o, "const i64 {n} = {a} {} {b} ? {a} : {b};", if min { "<" } else { ">" }).unwrap();
        Num::var(n, a.bits().max(b.bits()))
    }

    fn scan_place(&mut self, o: &mut String, e: &TE, b: &TE, i: &TE, vars: &Vars, sc: &mut Scan) {
        let name: *const TE = i;
        if sc.places.contains_key(&name) || self.elem_type(b).is_none() {
            return;
        }
        let known = self.is_sure(e);
        if let Some(v) = self.in_struct(b, sc) {
            // `t.cons[r]` with a struct t: the C compiler reads the address again in every round that stores a byte somewhere
            if self.worth_a_name(b, sc) && !self.f.nests.iter().any(|n| n.places.contains_key(&name)) {
                let Some((l, d)) = self.read_field(o, b, v, sc) else { return };
                let place = if known { Place::Known(d) } else { Place::Tested(d, self.length_once(o, b, &l, sc)) };
                sc.places.insert(name, place);
            }
            return;
        }
        if self.stable(b, sc) {
            // Does a loop around this one have the address already? The C compiler reads it once by itself where nothing stands in the way, but not
            // when a condition, an inner loop or a check that can fail comes first: it does not know that the list is there anyway.
            let read = self.f.nests.iter().any(|n| n.places.contains_key(&name));
            let once = !read && (sc.reread && matches!(b.k, TX::Local(_)) || self.worth_a_name(b, sc));
            if known && !sc.kernel {
                if let Some((_, d)) = if once { self.read_once(o, b, sc) } else { None } {
                    sc.places.insert(name, Place::Known(d));
                }
                return;
            }
            // places that no test in front can save: `xs[i - 1]` from i = 0, bytes as indices next to places that depend on the loop
            let hopeless = self.narrow_type(i) && !sc.by_type;
            let (mut span, mut len) = (None, String::new());
            if sc.may_test && !hopeless && sc.ends.len() <= PLACES && self.can_span(i, vars, sc) {
                span = self.span(o, i, vars, sc);
                let Some(l) = self.nest_probe(o, b, sc) else { return };
                len = self.list_parts(b, &l).0;
                let n = len.trim_end_matches('L').parse::<i64>().unwrap_or(i64::MAX);
                span = span.filter(|(low, high)| low.known().is_none_or(|v| v >= 0) && high.known().is_none_or(|v| v < n.min(NEVER)));
            }
            let Some((low, high)) = span else {
                // the check stays, but address and length are read once
                let Some((l, d)) = (if once { self.read_once(o, b, sc) } else { None }) else { return };
                let n = self.length_once(o, b, &l, sc);
                sc.places.insert(name, Place::Tested(d, n));
                return;
            };
            self.test_low(&low, i, sc);
            self.test_high(&high, &len, sc);
            let Some(d) = self.place_data(o, b, sc) else { return };
            if sc.kernel {
                if let (Some(kb), Some(ki), Some(text)) = (self.nest_key(b), self.nest_key(i), self.raw(i, vars, sc)) {
                    let (low, high) = (low.clone(), high.clone());
                    sc.hulls.insert(format!("{kb}[{ki}]"), Hull { data: d.clone(), low, high, text: format!("{d}[{text}]") });
                }
            }
            sc.spans.insert(name, (d.clone(), low.clone(), high.clone()));
            sc.places.insert(name, Place::Inside(d));
            return;
        }
        // a row of a list of lists that does not move with the innermost loop
        let TX::Index(rows, r) = &b.k else { return };
        let moves = sc.inner.is_none_or(|v| uses(r, v));
        let Some(rounds) = sc.rounds.clone().filter(|_| !known && !moves && sc.may_test && sc.ends.len() <= PLACES) else { return };
        if !self.stable(rows, sc) || !self.can_span(r, vars, sc) || !self.can_span(i, vars, sc) || !arithmetic(r) || !arithmetic(i) || self.list_facts(b).len.is_some() || !self.unsized_by(b, sc)
            || sc.body.changes.elems.contains(&self.c.t.sh(rows.ty))
        {
            return;
        }
        let (Some((first, last)), Some((low, high))) = (self.span(o, r, vars, sc), self.span(o, i, vars, sc)) else { return };
        let Some(l) = self.nest_probe(o, rows, sc) else { return };
        let (len, _) = self.list_parts(rows, &l);
        let rows_known = len.trim_end_matches('L').parse::<i64>().unwrap_or(i64::MAX);
        if low.known().is_some_and(|v| v < 0) || first.known().is_some_and(|v| v < 0) || last.known().is_some_and(|v| v >= rows_known) || [&last, &high].iter().any(|x| x.known().is_some_and(|v| v >= NEVER)) {
            return;
        }
        // The rows are read in front of the loop, where nothing holds that a condition in the loop makes sure.
        if first.known().is_none() {
            let x = sc.ends.entry((first.name.clone(), String::new())).or_insert(first.off);
            *x = first.off.min(*x);
        }
        self.test_high(&last, &len, sc);
        self.test_low(&low, i, sc);
        let Some(d) = self.place_data(o, rows, sc) else { return };
        sc.row_rounds = rounds;
        let x = sc.rows.entry([d.clone(), first.name, last.name, high.name]).or_insert([first.off, last.off, high.off]);
        *x = [x[0].min(first.off), x[1].max(last.off), x[2].max(high.off)];
        sc.versions = true;
        let key = format!("number of {d}");
        let n = match sc.names.get(&key) {
            Some(n) => n.clone(),
            None => {
                let n = format!("n{}", self.id());
                writeln!(o, "const i64 {n} = {} ? {len} : 0;", sc.ok).unwrap();
                sc.names.insert(key, n.clone());
                n
            }
        };
        sc.places.insert(name, Place::Row(d, &**r, n));
    }
    /// `rows[r][i]`, tested by an outer loop, where the row stays the same in this loop: its address is read once.
    fn scan_row(&mut self, o: &mut String, b: &TE, i: &TE, sc: &mut Scan) {
        let place = self.f.nests.iter().rev().find_map(|n| n.places.get(&(i as *const TE)).cloned());
        let (Some(Place::Row(d, row, n)), Some(key), Some(et)) = (place, self.nest_key(b), self.elem_type(b)) else { return };
        // SAFETY: a node of the function body
        let Some((l, k)) = offset(unsafe { &*row }) else { return };
        // a list that the loop appends to may move its elements, and the row may be this list under another name
        if sc.body.grown.iter().any(|g| self.may_be_same(b, &te(TX::Local(*g), self.f.locals[*g as usize].ty, b.sp))) { return; }
        let key = format!("data {key}");
        let x = match sc.names.get(&key) {
            Some(x) => x.clone(),
            None => {
                let (x, ct, r) = (format!("d{}", self.id()), self.cty(et), format!("(u64)v{l} + (u64)({k}LL)"));
                // a condition in the loop may be there for a row that does not exist
                writeln!(o, "{ct}* const {x} = {} && {r} < (u64){n} ? {d}[{r}]->data : 0;", sc.ok).unwrap();
                sc.names.insert(key, x.clone());
                x
            }
        };
        sc.places.insert(i, Place::Inside(x));
    }
    fn elem_type(&self, list: &TE) -> Option<Ty> {
        if let TyK::List(t) = self.k(list.ty) { Some(t) } else { None }
    }
    /// An index that only its type bounds, such as a byte
    fn narrow_type(&self, i: &TE) -> bool {
        match &i.k {
            TX::Num(x) => self.wider(x, i) && self.narrow_type(x),
            _ => matches!(self.c.t.k(i.ty), TyK::Int(k) if k.bits() <= 16 && self.span_of(i).is_none_or(|s| s == k.range())),
        }
    }
    fn test_low(&mut self, low: &Num, i: &TE, sc: &mut Scan) {
        if low.known().is_none() && (sc.strict || !self.nonneg(i)) {
            let x = sc.ends.entry((low.name.clone(), String::new())).or_insert(low.off);
            *x = low.off.min(*x);
            sc.versions = true;
        }
    }
    fn test_high(&mut self, high: &Num, len: &str, sc: &mut Scan) {
        if high.known().is_none() || len.trim_end_matches('L').parse::<i64>().is_err() {
            let x = sc.ends.entry((high.name.clone(), len.to_string())).or_insert(high.off);
            *x = high.off.max(*x);
            sc.versions = true;
        }
    }
    /// Writes the tests that were collected.
    fn write_tests(&mut self, o: &mut String, sc: &Scan) {
        let ok = &sc.ok;
        for ((name, len), off) in &sc.ends {
            let x = Num { name: name.clone(), bits: 0, off: *off };
            writeln!(o, "if ({ok} && {x} {}) {ok} = false;", if len.is_empty() { "< 0".to_string() } else { format!(">= {len}") }).unwrap();
        }
        for ([d, first, last, high], x) in &sc.rows {
            let [first, last, high] = [(first, x[0]), (last, x[1]), (high, x[2])].map(|(n, off)| Num { name: n.clone(), bits: 0, off });
            // the lengths of all rows that can come up, when these are not many more than the rounds of the outer loop
            let k = format!("j{}", self.id()); // not i: i64 is a type
            writeln!(o, "if ({ok} && {last} - {first} > 8 + 2 * ({})) {ok} = false;", sc.row_rounds).unwrap();
            writeln!(o, "if ({ok}) for (i64 {k} = {first}; {k} <= {last}; {k}++) if ({high} >= CY_LEN({d}[{k}])) {{ {ok} = false; break; }}").unwrap();
        }
    }
    /// For a loop of fills.rs: the test that the numbers it reads and its rounds are small enough for all its sums, and that the row it stores into
    /// is not one of those it reads; then the variable with the element that the round before has stored, and its declaration. `begin`: the first
    /// value of the loop's variable.
    fn fill_tests(&mut self, f: &super::fills::Fill, sc: &Scan, (lo, hi): (&str, &str), begin: Num) -> Option<(String, Option<(String, String)>)> {
        use super::fills::From;
        let (w, n, ok) = (f.width, self.id(), &sc.ok);
        let (great, little) = (format!("m{n}_0"), format!("m{n}_1"));
        let look = |x: String, small: bool| if small { format!("{little} |= (u{w})({x}) + ((u{w})1 << {});", w / 2 - 1) } else { format!("{great} |= (u{w})({x}) + ((u{w})1 << {});", w - 3) };
        let mut t = format!("u{w} {great} = 0, {little} = 0;\n");
        // places of one list that only differ by a constant are one row
        let mut rows: Vec<(String, Num, Num, bool)> = vec![];
        for (x, small) in &f.reads {
            match x {
                From::Local(l) => t += &(look(self.var(*l), *small) + "\n"),
                From::Place(i) => {
                    let (d, low, high) = sc.spans.get(i)?.clone();
                    match rows.iter_mut().find(|r| r.0 == d && r.3 == *small && r.1.name == low.name && r.2.name == high.name) {
                        Some(r) => (r.1.off, r.2.off) = (r.1.off.min(low.off), r.2.off.max(high.off)),
                        None => rows.push((d, low, high, *small)),
                    }
                }
            }
        }
        // Few rounds do not make up for these tests, such as those for words of five letters, nor for a look at a long list. Without any round the
        // elements below need not exist.
        let short: String = rows.iter().map(|(_, low, high, _)| format!(" && {high} - {low} <= 64 + 2 * ({hi} - {lo})")).collect();
        for (d, low, high, small) in &rows {
            let q = format!("j{}", self.id());
            writeln!(t, "for (i64 {q} = {low}; {q} <= {high}; {q}++) {}", look(format!("{d}[{q}]"), *small)).unwrap();
        }
        // The first round finds its element in the list. Conditions may bound the index of every single place more tightly than the loop does, and the
        // element may not exist when the first round does not read it. It is in front of the one that this round stores, so it is not behind the end.
        let mut start = None;
        if let Some(i) = f.carried.first() {
            let (d, first) = (sc.spans.get(i)?.0.clone(), begin.plus(f.at - 1));
            let x = match first.known() {
                Some(v) if v < 0 => "0".to_string(),
                Some(_) => format!("{d}[{first}]"),
                None => format!("({first} >= 0 ? {d}[{first}] : 0)"),
            };
            t += &(look(x.clone(), false) + "\n");
            start = Some((format!("w{n}"), format!("i{w} w{n} = {x};\n")));
        }
        let mut apart = String::new();
        for i in &f.stores {
            let (d, low, high) = sc.spans.get(i)?.clone();
            for (r, a, z, _) in rows.iter().filter(|r| r.0 != d) {
                let test = format!(" || (u64)({r} + {a}) <= (u64)({d} + {high}) && (u64)({d} + {low}) <= (u64)({r} + {z})");
                if !apart.contains(&test) {
                    apart += &test;
                }
            }
        }
        writeln!(t, "if ({great} >> {} || {little} >> {}{apart}) {ok} = false;\n}} else {ok} = false;", w - 2, w / 2).unwrap();
        let t = format!("if ({ok} && {hi} - {lo} >= 8 && {hi} - {lo} <= {}LL{short}) {{\n{t}", f.rounds);
        Some((t, start))
    }
    /// In a loop over a text of ASCII, `ch` is its character: comparisons with a text that stays the same become comparisons of two numbers.
    fn same_chars(&mut self, o: &mut String, rounds: &mut String, ch: LocalId, moves: &dyn Fn(LocalId) -> bool) {
        let from = format!("cy_str_eq({}, v", self.var(ch));
        while let Some((l, end)) = rounds.find(&from).and_then(|at| {
            let x = &rounds[at + from.len()..];
            let end = x.find(')')?;
            Some((x[..end].parse::<LocalId>().ok()?, at + from.len() + end + 1))
        }) {
            if moves(l) || self.f.locals[l as usize].store != Store::Plain {
                return;
            }
            let (n, at) = (self.id(), end - from.len() - l.to_string().len() - 1);
            writeln!(o, "const u64 uc{n} = v{l}.b == CY_S_TAG(1) ? v{l}.a : 256;").unwrap(); // no character is 256
            let old = rounds[at..end].to_string();
            *rounds = rounds.replace(&old, &format!("({}.a == uc{n})", self.var(ch)));
        }
    }
    /// The address of the elements of a stable list in a C variable
    fn place_data(&mut self, o: &mut String, b: &TE, sc: &mut Scan) -> Option<String> {
        let l = self.nest_probe(o, b, sc)?;
        let key = format!("data {}", self.nest_key(b)?);
        if let Some(d) = sc.names.get(&key) {
            return Some(d.clone());
        }
        let et = self.elem_type(b)?;
        let (d, ct, ok) = (format!("d{}", self.id()), self.cty(et), sc.ok.clone());
        let (_, data) = self.list_parts(b, &l);
        if matches!(b.k, TX::Local(_)) || self.named_list(b).is_some() && !self.sites.check {
            // the list in a variable, or in static memory, is always there
            writeln!(o, "{ct}* const {d} = {data};").unwrap();
        } else {
            writeln!(o, "{ct}* const {d} = {ok} ? {data} : 0;").unwrap();
            sc.versions = true;
        }
        if !sc.lists.contains(&l) {
            sc.lists.push(l);
        }
        sc.names.insert(key, d.clone());
        Some(d)
    }

    /// The length of the list `b`, which is in the C variable `l`, read in front of the loop
    fn length_once(&mut self, o: &mut String, b: &TE, l: &str, sc: &mut Scan) -> String {
        let key = format!("length {l}");
        if let Some(n) = sc.names.get(&key) {
            return n.clone();
        }
        let (n, (len, _)) = (format!("n{}", self.id()), self.list_parts(b, l));
        writeln!(o, "const i64 {n} = {len};").unwrap();
        sc.names.insert(key, n.clone());
        n
    }
    /// The variable with the struct whose field this list is, when neither the struct nor the length of such a list changes in the loop
    fn in_struct(&self, b: &TE, sc: &Scan) -> Option<LocalId> {
        let TX::Field(x, i, _) = &b.k else { return None };
        let TX::Local(v) = x.k else { return None };
        let plain = self.is_struct(x.ty) && self.f.locals[v as usize].store == Store::Plain && !self.f.locals[v as usize].flag && !(v == 0 && self.f.self_ptr);
        (plain && !sc.body.written.contains(&v) && self.unsized_by(b, sc) && !self.late_somewhere(x.ty, *i) && self.harmless(b)).then_some(v)
    }
    /// Such a list and the address of its elements, read in front of the loop. As in `read_once` nobody knows that the loop looks at it.
    fn read_field(&mut self, o: &mut String, b: &TE, v: LocalId, sc: &mut Scan) -> Option<(String, String)> {
        let TX::Field(x, i, _) = &b.k else { return None };
        let [list, data] = ["struct list", "struct data"].map(|w| format!("{w} v{v}.{i}"));
        if let (Some(l), Some(d)) = (sc.names.get(&list), sc.names.get(&data)) {
            return Some((l.clone(), d.clone()));
        }
        let (n, ct, et) = (self.id(), self.cty(b.ty), self.elem_type(b)?);
        let (l, d, et) = (format!("r{n}"), format!("d{n}"), self.cty(et));
        let field = self.field_of(x.ty, *i, &format!("(&v{v})"));
        let (_, from) = self.list_parts(b, &l);
        writeln!(o, "{ct} const {l} = {field} ?: ({ct})&bg_no_list; {et}* const {d} = {from};").unwrap();
        sc.lists.push(l.clone());
        sc.names.insert(list, l.clone());
        sc.names.insert(data, d.clone());
        Some((l, d))
    }

    fn worth_a_name(&self, b: &TE, sc: &Scan) -> bool {
        let grows = |g: &LocalId| self.may_be_same(b, &te(TX::Local(*g), self.f.locals[*g as usize].ty, b.sp));
        sc.lists.len() < ADDRESSES && !self.f.card && !self.list_facts(b).inside && !sc.body.grown.iter().any(grows)
    }
    /// The list in a variable, or in a field of an object in a variable, and the address of its elements: read in front of the loop, though it is
    /// not certain that the loop ever looks at it. No second version of the loop is needed.
    fn read_once(&mut self, o: &mut String, b: &TE, sc: &mut Scan) -> Option<(String, String)> {
        if let TX::Local(l) = b.k {
            return Some((format!("v{l}"), self.place_data(o, b, sc)?));
        }
        let (TX::Field(x, i, _), key) = (&b.k, self.nest_key(b)?) else { return None };
        let TX::Local(v) = x.k else { return None };
        let [list, data] = ["once list", "once data"].map(|w| format!("{w} {key}"));
        if let (Some(l), Some(d)) = (sc.names.get(&list), sc.names.get(&data)) {
            return Some((l.clone(), d.clone()));
        }
        let (n, ct, et) = (self.id(), self.cty(b.ty), self.elem_type(b)?);
        let (l, d, et) = (format!("r{n}"), format!("d{n}"), self.cty(et));
        let field = self.field_of(x.ty, *i, &format!("v{v}"));
        let (_, from) = self.list_parts(b, &l);
        // There may be no list yet: a constructor names the field behind a `continue`, and sets it later. Then nothing uses what is read here.
        writeln!(o, "{ct} const {l} = {field} ?: ({ct})&bg_no_list; {et}* const {d} = {from};").unwrap();
        sc.lists.push(l.clone());
        sc.names.insert(list, l.clone());
        sc.names.insert(data, d.clone());
        Some((l, d))
    }

    /// Does nothing in the loop change the length of this list, or move its elements?
    fn unsized_by(&self, list: &TE, sc: &Scan) -> bool {
        !sc.body.changes.sizes.contains(&self.c.t.sh(list.ty))
    }
    /// Same value during the whole nest?
    fn stable(&self, e: &TE, sc: &Scan) -> bool {
        let int = matches!(self.c.t.k(e.ty), TyK::Int(_));
        let list = matches!(self.c.t.k(e.ty), TyK::List(_));
        (!list || self.unsized_by(e, sc)) && match &e.k {
            TX::Local(l) => self.f.locals[*l as usize].store == Store::Plain && !sc.body.written.contains(l) && !(*l == 0 && self.f.self_ptr),
            TX::Int(_) => true,
            TX::Global { id, checked } => !checked && !sc.body.changes.globals.contains(id),
            TX::Index(b, i) => matches!(self.c.t.k(b.ty), TyK::List(_)) && (int || self.is_ptr(e.ty)) && !sc.body.changes.elems.contains(&self.c.t.sh(b.ty)) && self.stable(b, sc) && self.stable(i, sc),
            TX::Field(b, i, _) => {
                let owner = self.field_owner(b.ty, *i);
                !self.is_struct(b.ty) && (int || self.is_ptr(e.ty)) && !self.late_somewhere(b.ty, *i) && owner.is_some_and(|t| !sc.body.changes.fields.contains(&(t, *i))) && self.stable(b, sc)
            }
            TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, a, b) => self.k(e.ty) == TyK::Int(IntK::I64) && self.stable(a, sc) && self.stable(b, sc),
            TX::Op("len", v) => matches!(self.c.t.k(v[0].ty), TyK::List(_)) && self.stable(&v[0], sc),
            TX::Num(x) => self.wider(x, e) && self.stable(x, sc),
            _ => false,
        }
    }

    /// Bounds that do not depend on the loop: of small integer types, and what ranges.rs knows
    fn fixed_span(&self, e: &TE, sc: &Scan) -> Option<Span2> {
        const FAR: i128 = 1 << 40;
        let r = self.span_of(e).filter(|x| !sc.strict && x.0 >= -FAR && x.1 <= FAR).or(match self.c.t.k(e.ty) {
            TyK::Int(k) if k.bits() <= 16 => Some(k.range()),
            _ => None,
        })?;
        Some((Num::is(r.0 as i64), Num::is(r.1 as i64)))
    }
    /// Will `span` find bounds?
    fn can_span(&self, e: &TE, vars: &Vars, sc: &Scan) -> bool {
        let int = self.c.t.sh(e.ty) == INT;
        small(e).is_some() || self.fixed_span(e, sc).is_some()
            || int && match &e.k {
                TX::Local(l) if vars.contains_key(l) => true,
                _ if self.stable(e, sc) => self.nest_key(e).is_some(),
                TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, a, b) => self.can_span(a, vars, sc) && self.can_span(b, vars, sc),
                TX::Bin(BinOp::Mod, _, b) => self.stable(b, sc) && self.nest_key(b).is_some(),
                TX::Bin(BinOp::FloorDiv | BinOp::Shr, a, b) => small(b).is_some_and(|k| k > 0 && k < 63) && self.can_span(a, vars, sc),
                TX::Op("min2" | "max2", v) => v.iter().all(|x| self.can_span(x, vars, sc)),
                TX::Num(x) => self.wider(x, e) && self.can_span(x, vars, sc),
                _ => false,
            }
    }
    /// The smallest and the largest value of `e`; clears `ok` when a value could leave +-2**59, so that nothing overflows later.
    fn span(&mut self, o: &mut String, e: &TE, vars: &Vars, sc: &mut Scan) -> Option<Span2> {
        if let Some(v) = small(e) {
            return Some((Num::is(v), Num::is(v)));
        }
        if let (Some(v), false, true) = (self.constant_now(e), sc.kernel, self.stable(e, sc)) {
            return Some((Num::is(v), Num::is(v)));
        }
        if let TX::Local(l) = &e.k {
            if let Some(s) = vars.get(l) {
                return Some(s.clone());
            }
        }
        if self.c.t.sh(e.ty) == INT && self.stable(e, sc) && self.nest_key(e).is_some() {
            let x = self.nest_probe_int(o, e, sc)?;
            self.mark_plain(e, sc);
            return Some((x.clone(), x));
        }
        let fixed = self.fixed_span(e, sc);
        match &e.k {
            TX::Bin(op @ (BinOp::Add | BinOp::Sub | BinOp::Mul), a, b) if self.can_span(a, vars, sc) && self.can_span(b, vars, sc) => {
                let (a, b) = (self.span(o, a, vars, sc)?, self.span(o, b, vars, sc)?);
                let r = self.calc(o, *op, &a, &b, sc)?;
                sc.plain.insert(e);
                Some(r)
            }
            TX::Bin(BinOp::Mod, _, n) if small(n).is_none() && self.stable(n, sc) && self.nest_key(n).is_some() => {
                let n = self.span(o, n, vars, sc)?.0;
                if n.known().is_none_or(|v| v < 1) && sc.tested.insert(format!("{n} > 0")) {
                    writeln!(o, "if ({n} <= 0) {} = false;", sc.ok).unwrap();
                    sc.versions = true;
                }
                Some((Num::is(0), n.plus(-1)))
            }
            TX::Bin(op @ (BinOp::FloorDiv | BinOp::Shr), a, k) if small(k).is_some_and(|k| k > 0 && k < 63) && self.can_span(a, vars, sc) => {
                let (a, k) = (self.span(o, a, vars, sc)?, small(k)?);
                let mut one = |x: &Num| match x.known() {
                    Some(v) => Num::is(if *op == BinOp::Shr { v >> k } else { v.div_euclid(k) }),
                    None => {
                        let n = format!("z{}", self.id());
                        writeln!(o, "const i64 {n} = {};", if *op == BinOp::Shr { format!("{x} >> {k}") } else { format!("bg_div_pos({x}, {k})") }).unwrap();
                        Num::var(n, x.bits())
                    }
                };
                Some((one(&a.0), one(&a.1)))
            }
            TX::Op(n @ ("min2" | "max2"), v) if v.iter().all(|x| self.can_span(x, vars, sc)) => {
                let (a, b) = (self.span(o, &v[0], vars, sc)?, self.span(o, &v[1], vars, sc)?);
                let min = *n == "min2";
                Some((self.least(o, &a.0, &b.0, min), self.least(o, &a.1, &b.1, min)))
            }
            TX::Num(x) if self.wider(x, e) && self.can_span(x, vars, sc) => self.span(o, x, vars, sc),
            _ => fixed,
        }
    }
    /// The sums in a stable expression are tested as a whole.
    fn mark_plain(&self, e: &TE, sc: &mut Scan) {
        if let TX::Bin(_, a, b) = &e.k {
            sc.plain.insert(e);
            self.mark_plain(a, sc);
            self.mark_plain(b, sc);
        }
    }
    fn calc(&mut self, o: &mut String, op: BinOp, a: &Span2, b: &Span2, sc: &mut Scan) -> Option<Span2> {
        const FAR: i128 = 1 << 59;
        let (a, b) = (&(self.tame(o, &a.0, sc), self.tame(o, &a.1, sc)), &(self.tame(o, &b.0, sc), self.tame(o, &b.1, sc)));
        if let (Some(p), Some(q), Some(r), Some(s)) = (a.0.known(), a.1.known(), b.0.known(), b.1.known()) {
            let (p, q, r, s) = (p as i128, q as i128, r as i128, s as i128);
            let (lo, hi) = match op {
                BinOp::Add => (p + r, q + s),
                BinOp::Sub => (p - s, q - r),
                _ => {
                    let v = [p * r, p * s, q * r, q * s];
                    (*v.iter().min().unwrap(), *v.iter().max().unwrap())
                }
            };
            return (lo > -FAR && hi < FAR).then_some((Num::is(lo as i64), Num::is(hi as i64)));
        }
        // plus or minus a constant
        let near = |x: &Span2, d: i64| x.0.off.abs().max(x.1.off.abs()) < 1 << 40 && d.abs() < 1 << 40 && x.0.bits.max(x.1.bits) <= 60;
        match (op, a.0.known().filter(|v| a.1.known() == Some(*v)), b.0.known().filter(|v| b.1.known() == Some(*v))) {
            (BinOp::Add, _, Some(d)) if near(a, d) => return Some((a.0.plus(d), a.1.plus(d))),
            (BinOp::Sub, _, Some(d)) if near(a, d) => return Some((a.0.plus(-d), a.1.plus(-d))),
            (BinOp::Add, Some(d), _) if near(b, d) => return Some((b.0.plus(d), b.1.plus(d))),
            _ => {}
        }
        let memo = format!("{}{}{}|{}{}{}", a.0, op.symbol(), b.0, a.1, op.symbol(), b.1);
        if let Some(n) = sc.names.get(&memo) {
            let bits = sc.names[&format!("bits {n}")].parse().unwrap();
            return Some((Num::var(n.clone(), bits), Num::var(format!("{n}_"), bits)));
        }
        let (n, ok) = (format!("s{}", self.id()), sc.ok.clone());
        let (x, y) = (a.0.bits().max(a.1.bits()), b.0.bits().max(b.1.bits()));
        let mut bits = if op == BinOp::Mul { x + y } else { x.max(y) + 1 };
        match op {
            BinOp::Add => writeln!(o, "const i64 {n} = {} + {}, {n}_ = {} + {};", a.0, b.0, a.1, b.1),
            BinOp::Sub => writeln!(o, "const i64 {n} = {} - {}, {n}_ = {} - {};", a.0, b.1, a.1, b.0),
            _ if bits <= 59 && b.0.known().is_some_and(|v| v >= 0) && b.0 == b.1 => writeln!(o, "const i64 {n} = {} * {}, {n}_ = {} * {};", a.0, b.0, a.1, b.0),
            _ => {
                bits = 64;
                writeln!(o, "i64 {n} = 0, {n}_ = 0; if ({ok} && !bg_span_mul({}, {}, {}, {}, &{n}, &{n}_)) {ok} = false;", a.0, a.1, b.0, b.1)
            }
        }
        .unwrap();
        let mut name = n.clone();
        if bits > 59 {
            // later sums stay small also when the nest is not going to run
            writeln!(o, "if ({ok} && ({n} < -((i64)1 << 59) || {n}_ > (i64)1 << 59)) {ok} = false;\nconst i64 {n}c = {ok} ? {n} : 0, {n}c_ = {ok} ? {n}_ : 0;").unwrap();
            sc.versions = true;
            (name, bits) = (format!("{n}c"), 60);
        }
        sc.names.insert(memo, name.clone());
        sc.names.insert(format!("bits {name}"), bits.to_string());
        Some((Num::var(name.clone(), bits), Num::var(format!("{name}_"), bits)))
    }

    /// A bound that may be used in sums: the limits of a loop may be as large as 2**61, but no index is.
    fn tame(&mut self, o: &mut String, x: &Num, sc: &mut Scan) -> Num {
        if x.name.is_empty() || x.bits <= 59 {
            return x.clone();
        }
        let n = format!("{}t", x.name);
        if sc.tested.insert(format!("tame {n}")) {
            writeln!(o, "i64 {n} = {}; if ((u64){n} + ((u64)1 << 58) > (u64)1 << 59) {{ {n} = 0; {} = false; }}", x.name, sc.ok).unwrap();
            sc.versions = true;
        }
        Num { name: n, bits: 59, off: x.off }
    }

    fn nest_probe_int(&mut self, o: &mut String, e: &TE, sc: &mut Scan) -> Option<Num> {
        if let Some(v) = small(e) {
            return Some(Num::is(v));
        }
        let key = format!("int {}", self.nest_key(e)?);
        if let Some(n) = sc.names.get(&key) {
            return Some(Num::var(n.clone(), 59));
        }
        let ok = sc.ok.clone();
        let text = match &e.k {
            TX::Local(l) => format!("(i64)v{l}"),
            TX::Global { id, .. } => format!("(i64)g{id}"),
            TX::Num(x) => format!("(i64){}", self.nest_probe_int(o, x, sc)?),
            TX::Op("len", v) => {
                let l = self.nest_probe(o, &v[0], sc)?;
                let (len, _) = self.list_parts(&v[0], &l);
                if matches!(v[0].k, TX::Local(_)) { len } else { format!("({ok} ? {len} : 0)") }
            }
            TX::Bin(op, a, b) => {
                let (x, y) = (self.nest_probe_int(o, a, sc)?, self.nest_probe_int(o, b, sc)?);
                if let (Some(k), true) = (y.known().filter(|k| k.abs() < 1 << 31), x.off.abs() < 1 << 40) {
                    match op {
                        BinOp::Add => return Some(x.plus(k)),
                        BinOp::Sub => return Some(x.plus(-k)),
                        _ => {}
                    }
                }
                let r = format!("r{}", self.id());
                if *op == BinOp::Mul {
                    writeln!(o, "i64 {r} = 0; if ({ok} && __builtin_mul_overflow((i64){x}, (i64){y}, &{r})) {ok} = false;").unwrap();
                    sc.versions = true;
                    r
                } else {
                    format!("{x} {} {y}", op.symbol())
                }
            }
            TX::Field(b, i, _) => {
                let l = self.nest_probe(o, b, sc)?;
                let x = self.field_of(b.ty, *i, &l);
                sc.versions = true;
                format!("({ok} ? (i64){x} : 0)")
            }
            TX::Index(b, i) => {
                let l = self.nest_probe(o, b, sc)?;
                let ix = self.nest_probe_int(o, i, sc)?;
                writeln!(o, "if ({ok} && (u64){ix} >= (u64)CY_LEN({l})) {ok} = false;").unwrap();
                sc.versions = true;
                format!("({ok} ? (i64){l}->data[{ix}] : 0)")
            }
            _ => return None,
        };
        let n = format!("t{}n", self.id());
        let facts = std::mem::take(&mut self.f.facts);
        let always = self.bits(e) <= 58;
        self.f.facts = facts;
        if always {
            writeln!(o, "const i64 {n} = {text};").unwrap();
        } else if self.bits(e) <= 58 {
            // That it is small may only be true behind a condition in the loop. Nothing uses the number where it is not, but sums with it must
            // not overflow here.
            writeln!(o, "i64 {n} = {text}; if ((u64){n} + ((u64)1 << 58) > (u64)1 << 59) {n} = 0;").unwrap();
        } else {
            writeln!(o, "i64 {n} = {text}; if ((u64){n} + ((u64)1 << 58) > (u64)1 << 59) {{ {n} = 0; {ok} = false; }}").unwrap();
            sc.versions = true;
        }
        sc.names.insert(key, n.clone());
        Some(Num::var(n, 59))
    }
    /// The list or object of a place, without raising
    fn nest_probe(&mut self, o: &mut String, e: &TE, sc: &mut Scan) -> Option<String> {
        let n = self.nest_probe_(o, e, sc)?;
        // a list that the loop appends to may move its elements
        for g in sc.body.grown.clone() {
            let v = te(TX::Local(g), self.f.locals[g as usize].ty, e.sp);
            if self.may_be_same(e, &v) && sc.tested.insert(format!("{n} is not v{g}")) {
                writeln!(o, "if ({n} == v{g}) {} = false;", sc.ok).unwrap();
                sc.versions = true;
            }
        }
        Some(n)
    }
    fn nest_probe_(&mut self, o: &mut String, e: &TE, sc: &mut Scan) -> Option<String> {
        if let TX::Local(l) = &e.k {
            return Some(format!("v{l}"));
        }
        if let TX::Global { id, .. } = &e.k {
            return Some(format!("g{id}"));
        }
        let key = format!("list {}", self.nest_key(e)?);
        if let Some(n) = sc.names.get(&key) {
            return Some(n.clone());
        }
        let (n, ct, ok) = (format!("r{}", self.id()), self.cty(e.ty), sc.ok.clone());
        sc.versions = true;
        match &e.k {
            TX::Field(b, i, _) => {
                let l = self.nest_probe(o, b, sc)?;
                let x = self.field_of(b.ty, *i, &l);
                writeln!(o, "{ct} {n} = 0; if ({ok}) {{ {n} = {x}; if (!{n}) {ok} = false; }}").unwrap();
            }
            TX::Index(b, i) => {
                let l = self.nest_probe(o, b, sc)?;
                let ix = self.nest_probe_int(o, i, sc)?;
                writeln!(o, "{ct} {n} = 0; if ({ok} && (u64){ix} < (u64)CY_LEN({l})) {n} = {l}->data[{ix}]; else {ok} = false;").unwrap();
            }
            _ => return None,
        }
        sc.names.insert(key, n.clone());
        Some(n)
    }

    /// The index as C text, for the matrix kernels
    fn raw(&self, e: &TE, vars: &Vars, sc: &Scan) -> Option<String> {
        Some(match &e.k {
            TX::Local(l) => format!("v{l}"),
            TX::Int(_) => format!("({}LL)", small(e)?),
            TX::Bin(op, a, b) if !self.stable(e, sc) || matches!(op, BinOp::Add | BinOp::Sub) => format!("({} {} {})", self.raw(a, vars, sc)?, op.symbol(), self.raw(b, vars, sc)?),
            _ => sc.names.get(&format!("int {}", self.nest_key(e)?))?.clone(),
        })
    }
}

/// The variable of the text in a loop over one
fn text_var(srcs: &[LoopSrc]) -> Option<LocalId> {
    srcs.iter().find(|s| s.kind == Src::Str)?.vars.first().copied().filter(|v| *v != u32::MAX)
}
/// `v + k` for a variable and a small constant
pub(super) fn offset(e: &TE) -> Option<(LocalId, i64)> {
    match &e.k {
        TX::Local(l) => Some((*l, 0)),
        TX::Bin(BinOp::Add, a, b) => offset(a).and_then(|(l, k)| Some((l, k + small(b)?))),
        TX::Bin(BinOp::Sub, a, b) => offset(a).and_then(|(l, k)| Some((l, k - small(b)?))),
        _ => None,
    }
}
/// Does an index in this expression use the variable?
fn index_in(e: &TE, l: LocalId) -> bool {
    let mut hit = false;
    stmts::each_expr(e, &mut |x| if let TX::Index(_, i) = &x.k { hit |= uses(i, l) });
    hit
}
fn indexes(b: &[TS], l: LocalId) -> bool {
    let hit = std::cell::Cell::new(false);
    deep(b, &mut |x| if let TX::Index(_, i) = &x.k { hit.set(hit.get() || uses(i, l)) }, &mut |_| {});
    hit.get()
}
fn has_sets(e: &TE) -> bool {
    let mut hit = false;
    stmts::each_expr(e, &mut |x| hit |= matches!(x.k, TX::Walrus(..) | TX::Block(..)));
    hit
}
/// Only variables, numbers and sums: it does not matter when it is evaluated.
fn arithmetic(e: &TE) -> bool {
    match &e.k {
        TX::Local(_) | TX::Int(_) => true,
        TX::Bin(_, a, b) => arithmetic(a) && arithmetic(b),
        TX::Num(a) => arithmetic(a),
        TX::Op("min2" | "max2", v) => v.iter().all(arithmetic),
        _ => false,
    }
}
pub fn small(e: &TE) -> Option<i64> {
    match &e.k {
        TX::Int(v) if v.unsigned_abs() < 1 << 30 => Some(*v as i64),
        _ => None,
    }
}

pub(super) fn uses(e: &TE, v: LocalId) -> bool {
    match &e.k {
        TX::Local(l) => *l == v,
        _ => {
            let (mut hit, mut block) = (false, false);
            walk_expr(e, &mut |x| hit |= uses(x, v), &mut |_| block = true);
            hit || block
        }
    }
}
fn uses_any(e: &TE, vars: &Vars) -> bool {
    match &e.k {
        TX::Local(l) => vars.contains_key(l),
        TX::Bin(_, a, b) => uses_any(a, vars) || uses_any(b, vars),
        _ => false,
    }
}
/// Does the body assign to its own loop variable?
fn assigns(b: &[TS], v: LocalId) -> bool {
    b.iter().any(|s| {
        if matches!(&s.k, SX::Set(p, _) | SX::Aug(p, ..) if matches!(p.k, TX::Local(l) if l == v)) || matches!(&s.k, SX::For(srcs, ..) if srcs.iter().any(|s| s.vars.contains(&v))) {
            return true;
        }
        let mut hit = false;
        walk(s, &mut |_| {}, &mut |b| hit |= assigns(b, v));
        hit
    })
}
/// Are there loops in these statements, at any depth?
pub fn has_loops(b: &[TS]) -> bool {
    let mut r = false;
    deep(b, &mut |_| {}, &mut |s| r |= matches!(s.k, SX::For(..) | SX::While(..) | SX::ParFor { .. }));
    r
}

/// `x`, `x + 3` or `x - 3` with a variable x: the variable and the number
pub(super) fn beside(e: &TE) -> Option<(LocalId, i128)> {
    match &e.k {
        TX::Local(l) => Some((*l, 0)),
        TX::Num(x) => beside(x),
        TX::Bin(BinOp::Add, a, b) => {
            let ((l, n), k) = (beside(a)?, super::exprs::const_val(b)?);
            Some((l, n + k))
        },
        TX::Bin(BinOp::Sub, a, b) => {
            let ((l, n), k) = (beside(a)?, super::exprs::const_val(b)?);
            Some((l, n - k))
        },
        _ => None,
    }
}
