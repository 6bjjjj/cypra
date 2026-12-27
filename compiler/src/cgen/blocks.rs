//! Sums of integers in vectors. The C compiler cannot put checked additions into vectors. So a loop that only collects sums, such as
//! `s += x * y` or `n += 1`, also under conditions, runs in blocks of up to 1024 rounds without checks, and the magnitude of every number
//! that takes part is collected on the way. From the expressions follows how large these numbers may be so that nothing in the block, not
//! even a sum on the way, can have left the range of int. When they are not larger, the block is right. Otherwise it is forgotten, and the
//! ordinary loop with its checks does the rest: if there is an overflow, it raises at the right place and with the right values in all
//! variables. For that the block works on copies of the variables that it sets, and it sets nothing else.
//!
//! Lists of numbers that the loop appends to may grow, too: the block writes behind the end of the list, and its length changes when the
//! block is right. That makes comprehensions such as `[x * 2 for x in xs]` as fast as in C. Divisors must not be 0: they are tested on the way.
//!
//! A block may also store into lists, one place after the other: `px[o + x] = u32(t[4 * x + 1]) << 8 | u32(t[4 * x])`. The old elements are saved
//! before it begins and are put back when it does not count. lanes.rs has the forms for conversions and for numbers of a fixed size.
//! A filter such as `[x for x in xs if x > 0]` writes every number and only sometimes moves on. No C compiler makes vectors of that. With AVX2
//! the block writes all numbers and all answers side by side, which takes vectors, and bg_pack in gen.h moves four of them together at a time.
//!
//! What makes it safe is `bits`: it bounds every operation by the bounds of its operands, and a number that nobody tests counts as 64 bits,
//! for which no block is written. The arithmetic inside of a block wraps (C's undefined overflow would let gcc remove the test).
use super::exprs::{const_val, te};
use super::nest::uses;
use super::*;
use crate::ast::BinOp;

/// Rounds of a block, as a power of two
const ROUNDS: u32 = 10;
/// Rounds of the first block: little is lost when its numbers are too large
const FIRST: u32 = 128;
/// Shorter loops are not worth it, unless they only add something up
const LEAST: i64 = 16;
const LEAST_SUMS: i64 = 8;
/// Bytes of a list that a block saves: they fit into the cache with everything else, and on the stack of a fiber
const SAVED: i64 = 4096;
/// The largest step from one stored element to that of the next round, and the smallest number of rounds that a block with stores has to have
const STEP: i64 = 16;
const ENOUGH: i64 = 32;
/// So many elements may a round store: each of them may need its own saved part of a list
const PLACES: usize = 6;
/// The largest step of a counter, and the longest list that is appended in a round
const FAR: i128 = 8;
const PIECES: usize = 16;
/// No loop without checks may contain one of these
const CHECKS: &[&str] = &["cy_fail", "cy_raise", "CY_ADD", "CY_SUB", "CY_MUL", "CY_CONV", "BG_SHLK", "cy_index", "bg_iabs", "cy_f2i", "bg_f2i", "cy_fdiv", "cy_idiv", "cy_truediv", "cy_ipow", "bg_m_", "_push(", "_pushk(", "_add(", "_extend(", "_add_raw(", "bg_square(", "bg_powered(", "bg_fpow("];

/// Rounds of a block whose filters are packed: the numbers and the answers of the block stay in the nearest cache
const PACKED: i64 = 512;
/// A filter with one of these gains nothing, because it is computed one by one anyway
const ONE_BY_ONE: &[&str] = &["cy_mod(", "cy_floordiv(", "bg_mod_", "bg_div_", "cy_umod(", "cy_udiv(", "bg_umod_", "bg_udiv_", "if (", " ? "];

/// While the loop without checks is written
pub struct Loose {
    /// Variables with a copy of 32 bits, when whole numbers have 32 bits, see narrow.rs; not where `wide` says so
    pub small: Option<HashSet<LocalId>>,
    /// Conversions that are known to fit
    pub fits: HashSet<*const TE>,
    pub wide: bool,
    /// (high, low) for `low += x; high += low`
    chains: Vec<(LocalId, LocalId)>,
    /// Values that are added to `low` behind `high += low`
    late: HashSet<*const TE>,
    /// Sums of floats that are made strip by strip, see order.rs
    pub later: Vec<order::Later>,
    /// Number of the block, in the names of its variables
    pub id: u32,
    /// The magnitude of every number that matters is less than 2**most
    pub most: u32,
    /// C variable that collects the magnitudes
    pub seen: String,
    /// Elements, fields and global variables that matter
    places: HashSet<*const TE>,
    /// Those of them whose C code has been written
    done: HashSet<*const TE>,
    /// The lists that grow, with the ending of the names for their data (`o`) and length (`k`)
    lists: HashMap<LocalId, String>,
    /// Those of them whose filter may be packed, with the C type of the numbers
    packs: HashMap<LocalId, String>,
}

impl Loose {
    /// For whole numbers of 32 bits outside of a block, see abreast.rs: these variables have copies
    pub(super) fn narrow(id: u32, small: HashSet<LocalId>) -> Self {
        Loose { small: Some(small), fits: HashSet::new(), wide: false, chains: vec![], late: HashSet::new(), later: vec![], id, most: 31, seen: format!("m{id}"), places: HashSet::new(), done: HashSet::new(), lists: HashMap::new(), packs: HashMap::new() }
    }
}

/// A variable of the function or of the module
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub(super) enum Var {
    Local(LocalId),
    Global(u32),
}
/// The step of a counter
fn by_of(s: &LoopSrc) -> i64 {
    if let (Src::Range, Some(TX::Int(k))) = (s.kind, s.e.get(2).map(|e| &e.k)) { *k as i64 } else { 1 }
}
fn var_of(e: &TE) -> Option<Var> {
    match e.k {
        TX::Local(l) => Some(Var::Local(l)),
        TX::Global { id, checked: false } => Some(Var::Global(id)),
        _ => None,
    }
}

#[derive(Default)]
pub(super) struct Scan<'a> {
    /// Variables with what is added to or subtracted from them in a round
    pub(super) sums: Vec<(Var, &'a TE)>,
    /// Variables that collect bits, which never overflow
    pub(super) masks: Vec<Var>,
    /// ... and in which way
    pub(super) mask_ops: Vec<(Var, BinOp)>,
    /// Variables that are set anew in every round, before they are used
    pub(super) temps: Vec<(Var, &'a TE)>,
    reads: HashSet<Var>,
    /// Variables whose magnitude matters
    needed: HashSet<LocalId>,
    pub(super) places: HashSet<*const TE>,
    /// Operations that must not overflow
    ops: Vec<&'a TE>,
    /// Products or comparisons, which need vectors with such instructions
    hard: bool,
    /// Variables that hold floats or bools: nothing is wrong with any value
    free: Vec<Var>,
    /// Lists that grow, once for every place that appends to them
    lists: Vec<LocalId>,
    /// Lists whose length is read
    lengths: Vec<&'a TE>,
    /// Integers that become floats: vectors of them are converted by a trick that works up to 2**51
    exact: Vec<&'a TE>,
    /// Elements that a round replaces
    stores: Vec<Kept<'a>>,
    /// `element op= x` for i64: the old value and x must not be too large together
    pub(super) changes: Vec<(BinOp, &'a TE)>,
    /// Is there a conversion, or arithmetic on numbers of a fixed size, that may fail?
    fails: bool,
    /// Do we want `x % c` and `x // c` as short products? Then these are all x whose c has a small_divisor (masks.rs).
    small: bool,
    rests: Vec<&'a TE>,
    /// Does something set all bits of `Loose::seen` when the block must not be used?
    flags: bool,
    around: Option<lanes::Moves<'a>>,
    /// Is there a product of two i64?
    heavy: bool,
    /// So many of `places` are the same element in all rounds.
    still: usize,
    front: Vec<Front<'a>>,
    /// Variables that top level statements add something to
    tops: HashSet<LocalId>,
    /// (high, low) for a sum of sums, `low += x; high += low`. In a block, n rounds make n * low + (n - k) * x[k] of it
    pub(super) chains: Vec<(LocalId, LocalId)>,
    late: HashSet<*const TE>,
}

/// What a block does before it begins, in this order
enum Front<'a> {
    /// The value of a variable in the first round, if a place depends on it
    Set(Var, &'a TE),
    /// A place that moves by so much from round to round
    Place(&'a TE, i64),
    /// A list that has to be longer than this
    Table(&'a TE, i64),
}
/// An element that every round replaces
struct Kept<'a> {
    place: &'a TE,
    list: &'a TE,
    /// By how much the index grows in a round
    step: i64,
}

/// A source of the loop with its counter, end and step
type Counter<'a> = (&'a LoopSrc, String, Option<String>, i64);

impl Gen<'_> {
    /// In a loop without checks: a bound for a number that the loop tests
    pub fn loose_bits(&self, e: &TE) -> Option<u32> {
        self.f.loose.as_ref().filter(|l| l.places.contains(&(e as *const TE))).map(|l| l.most)
    }
    /// In a loop without checks: notes the magnitude of `x`, the value of `e`, if it matters
    pub fn collected(&mut self, e: &TE, x: String) -> String {
        if self.f.loose.as_ref().is_none_or(|l| !l.places.contains(&(e as *const TE))) {
            return x;
        }
        let t = self.tmp();
        let l = self.f.loose.as_mut().unwrap();
        l.done.insert(e);
        format!("({{ const i64 {t} = {x}; {} |= (u64){t} + {}ULL; {t}; }})", l.seen, half(l.most))
    }

    /// `a / b` of floats in a loop without checks
    pub fn loose_div(&mut self, a: &str, b: &str, ct: &str) -> String {
        let (t, m) = (self.tmp(), self.f.loose.as_ref().unwrap().seen.clone());
        format!("({{ const {ct} {t} = {b}; {m} |= -(u64)({t} == 0); {a} / {t}; }})")
    }
    /// A square root in a loop without checks
    pub fn loose_square(&mut self, x: &str) -> String {
        let (t, r, m) = (self.tmp(), self.tmp(), self.f.loose.as_ref().unwrap().seen.clone());
        format!("({{ const f64 {t} = {x}, {r} = {t} * {t}; {m} |= -(u64)({r} == INFINITY); {r}; }})")
    }
    pub fn loose_sqrt(&mut self, x: &str) -> String {
        let (t, m) = (self.tmp(), self.f.loose.as_ref().unwrap().seen.clone());
        format!("({{ const f64 {t} = {x}; {m} |= -(u64)({t} < 0); sqrt({t}); }})")
    }
    fn grows(&self, e: &TE) -> Option<String> {
        let TX::Local(l) = e.k else { return None };
        self.f.loose.as_ref()?.lists.get(&l).cloned()
    }
    /// `l.append(x)` in a loop without checks, which has made room for it
    pub fn loose_append(&mut self, v: &[TE]) -> Option<String> {
        let at = self.grows(&v[0])?;
        let x = self.ex(&v[1]);
        Some(format!("o{at}[k{at}++] = {x}"))
    }
    /// `l += [a, b, c]`
    pub fn loose_extend(&mut self, xs: &TE, ys: &TE) -> Option<String> {
        let (at, TX::List(v)) = (self.grows(xs)?, &ys.k) else { return None };
        let put: String = v.iter().map(|x| format!("o{at}[k{at}++] = {}; ", self.ex(x))).collect();
        Some(format!("({{ {put}}})"))
    }
    /// `if c: l.append(x)` in a loop without checks: without a jump, which the processor would often guess wrong
    pub fn loose_filter(&mut self, c: &TE, a: &[TS], b: &[TS]) -> Option<String> {
        let ([TS { k: SX::Expr(TE { k: TX::Op("list.append", v), .. }), .. }], []) = (a, b) else { return None };
        let at = self.grows(&v[0])?;
        // the condition may also be there for the sake of an index
        let mut index = false;
        stmts::each_expr(&v[1], &mut |x| index |= matches!(x.k, TX::Index(..)));
        let mut sc = Scan::default();
        if index || !self.loose(&mut sc, &[], &v[1], false) || !sc.exact.is_empty() && !sc.places.is_empty() || sc.flags || sc.fails {
            // the condition may be there for the value's sake. Not when the value is computed from variables only: the block tests their size
            // in every round
            return None;
        }
        let (x, c) = (self.ex(&v[1]), self.ex(c));
        let TX::Local(l) = v[0].k else { return None };
        if self.f.loose.as_ref()?.packs.contains_key(&l) {
            let q = at.split('_').next()?;
            return Some(format!("if (BG_WIDE_VECTORS) {{ p{at}[q{q}] = {x}; c{at}[q{q}] = -(i64)(bool){c}; }} else {{ o{at}[k{at}] = {x}; k{at} += (bool){c}; }}\n"));
        }
        Some(format!("o{at}[k{at}] = {x}; k{at} += (bool){c};\n"))
    }

    /// Writes the blocks in front of the ordinary loop, which then has less to do or nothing. `conds`, `pre` and `steps` are the parts of
    /// that loop: one condition for every source that ends, one step for every source.
    pub fn blocks(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], pre: &str, steps: &[String], b: &[TS]) {
        self.blocks_in(o, srcs, conds, pre, steps, b, false);
    }
    /// `narrow`: the loop has no tests, so only blocks with numbers of 32 bits would be faster.
    #[allow(clippy::too_many_arguments)]
    pub fn blocks_in(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], pre: &str, steps: &[String], b: &[TS], narrow: bool) {
        if self.opt.trace || self.f.loose.is_some() || !self.sites.on || super::why::plain_loops() || off("blocks") || b.is_empty() {
            return;
        }
        self.no_reason();
        if !self.blocks_(o, srcs, conds, pre, steps, b, narrow) && !narrow && self.explains() {
            let mut plain = String::new();
            self.loop_with(&mut plain, "", pre, b, &[]);
            self.loop_stays(srcs.first().map_or(b[0].sp, |s| s.e[0].sp), b, |x| CHECKS.iter().any(|c| x.contains(c)), &plain);
        }
    }
    /// Is it certain that the loop has a form with blocks now?
    #[allow(clippy::too_many_arguments)]
    fn blocks_(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], pre: &str, steps: &[String], b: &[TS], narrow: bool) -> bool {
        let here = srcs.first().map_or(b[0].sp, |s| s.e[0].sp);
        if self.f.gen || steps.len() != srcs.len() {
            return self.no(here, "it stands in a generator, or goes over something else than numbers and lists");
        }
        let mut plain = pre.to_string();
        cores::without_limits(&mut plain);
        let pre = &plain[..];
        let (mut left, mut counters): (_, Vec<Counter>) = (conds.iter(), vec![]);
        for (s, step) in srcs.iter().zip(steps) {
            let by = match s.e.get(2).map(|e| &e.k) {
                Some(TX::Int(k)) if s.kind == Src::Range && (2..=FAR).contains(k) => *k as i64,
                _ => 1,
            };
            let Some(at) = step.strip_suffix(&if by == 1 { "++".to_string() } else { format!(" += {by}") }) else { return self.no(here, "it does not count in small constant steps") };
            let end = match s.kind {
                Src::Count => None,
                Src::List => left.next(),
                Src::Range => left.next(),
                _ => return self.no(here, "it goes over something else than numbers and lists"),
            };
            let end = match (s.kind == Src::Count, end.and_then(|c| c.split_once(" < "))) {
                (true, _) => None,
                (false, Some((a, z))) if a == at => Some(z.to_string()),
                _ => return self.no(here, "its end is not known before it begins"),
            };
            counters.push((s, at.to_string(), end, by));
        }
        if left.next().is_some() || counters.iter().all(|c| c.2.is_none()) || counters.iter().any(|c| self.few_rounds(c)) {
            return self.no(here, "it ends after a few rounds");
        }
        let vars: Vec<Var> = srcs.iter().flat_map(|s| s.vars.iter()).filter(|v| **v != u32::MAX).map(|v| Var::Local(*v)).collect();
        if vars.iter().enumerate().any(|(i, v)| !self.own(*v) || vars[..i].contains(v)) {
            return self.no(here, "its variable is shared with other functions");
        }
        let steps_of = |l: LocalId| srcs.iter().find_map(|s| s.vars.iter().any(|v| *v == l).then_some((s.kind != Src::List).then(|| by_of(s))));
        let mut sc = Scan { around: Some(lanes::Moves::new(&steps_of, b, false)), ..Scan::default() };
        // variables that numbers are added to, and those to which such a variable is added
        fn tops<'a>(g: &Gen, b: &'a [TS], out: &mut Vec<(LocalId, &'a TE)>) {
            for s in b {
                match (adding(s), &s.k) {
                    (Some((l, ty, _, x)), _) if g.k(ty) == TyK::Int(IntK::I64) => out.push((l, x)),
                    (_, SX::Block(b)) => tops(g, b, out),
                    _ => {}
                }
            }
        }
        let mut adds = vec![];
        tops(self, b, &mut adds);
        sc.tops = adds.iter().filter(|a| !matches!(a.1.k, TX::Local(y) if adds.iter().any(|b| b.0 == y))).map(|a| a.0).collect();
        let nothing = |sc: &Scan| sc.sums.is_empty() && sc.lists.is_empty() && sc.ops.is_empty() && sc.stores.is_empty() && !sc.flags && !sc.fails;
        if !self.loose_block(&mut sc, b, &vars, true) || nothing(&sc) && self.ordered_sums(b, false).is_empty() {
            return false;
        }
        // what the loop collects is used by nothing else in it, and in one way only
        let sum = |v: &Var| sc.sums.iter().any(|s| s.0 == *v);
        let written = |v: &Var| sum(v) || sc.masks.contains(v);
        if sc.masks.iter().any(sum) || sc.reads.iter().any(written) || sc.temps.iter().any(|t| written(&t.0)) || vars.iter().any(written) || sc.lists.iter().any(|l| sc.reads.contains(&Var::Local(*l)) || vars.contains(&Var::Local(*l))) {
            return self.no(here, "what it collects is also read in it");
        }
        let mut adds: HashMap<LocalId, usize> = HashMap::new();
        stmts::deep(b, &mut |_| {}, &mut |s| if let Some((l, ..)) = adding(s) { *adds.entry(l).or_default() += 1 });
        let mut skips = false;
        stmts::deep(b, &mut |_| {}, &mut |s| skips |= matches!(s.k, SX::Continue));
        for (high, low) in &sc.chains {
            let (h, l) = (Var::Local(*high), Var::Local(*low));
            let of_low = sc.sums.iter().filter(|s| s.0 == l).count();
            let once = sc.chains.iter().filter(|c| c.0 == *high || c.0 == *low || c.1 == *low || c.1 == *high).count() == 1;
            if skips || high == low || !once || of_low == 0 || adds.get(low) != Some(&of_low) || written(&h) || sc.reads.contains(&h) || sc.temps.iter().any(|t| t.0 == h) || vars.contains(&h) || !self.own(h) || sc.masks.contains(&l) {
                return self.no(here, "what it collects is also read in it");
            }
        }
        // Another variable may stand for the same list: each of them would write at the end of its own.
        let list = |l: &LocalId| te(TX::Local(*l), self.f.locals[*l as usize].ty, b[0].sp);
        for (k, l) in sc.lists.iter().enumerate() {
            let same = |e: &TE| self.may_be_same(&list(l), e);
            if sc.lists[..k].iter().any(|m| m != l && same(&list(m))) || sc.lengths.iter().any(|e| same(e)) {
                return self.no(here, "two names may stand for the same list");
            }
        }
        if sc.stores.iter().any(|s| sc.lists.iter().any(|l| self.may_be_same(&list(l), s.list))) {
            return self.no(here, "two names may stand for the same list");
        }
        if self.waits_for_itself(b, &sc) {
            return self.no(here, "a round needs what one of the last rounds has stored");
        }
        let room = sc.stores.iter().map(|s| SAVED / (self.element_bytes(s.place.ty) * s.step.abs())).min().unwrap_or(1 << ROUNDS).min(1 << ROUNDS);
        if room < ENOUGH {
            return self.no(here, "the elements that it stores are too far apart");
        }
        let id = self.id();
        let saved = self.f.locals.clone();
        // lists that one filter fills with numbers of 64 bits
        let mut packs: HashMap<LocalId, String> = HashMap::new();
        for s in b {
            if let SX::If(_, a, no) = &s.k {
                if let ([TS { k: SX::Expr(TE { k: TX::Op("list.append", v), .. }), .. }], true) = (&a[..], no.is_empty()) {
                    if let (TX::Local(l), TyK::F64 | TyK::Int(IntK::I64 | IntK::U64)) = (&v[0].k, self.k(v[1].ty)) {
                        if sc.lists.iter().filter(|x| *x == l).count() == 1 {
                            packs.insert(*l, self.cty(v[1].ty));
                        }
                    }
                }
            }
        }
        let mut emitted = false;
        let lists: HashMap<LocalId, String> = sc.lists.iter().map(|l| (*l, format!("{id}_{l}"))).collect();
        // first with numbers of 32 bits, if they are all small
        let counting: Vec<LocalId> = srcs.iter().filter(|s| matches!(s.kind, Src::Range | Src::Count)).filter_map(|s| s.vars.first().copied()).filter(|v| *v != u32::MAX).collect();
        if let Some(small) = self.small_numbers(&sc, b, &vars, &counting) {
            let mut text = String::new();
            let loose = Loose { small: None, fits: HashSet::new(), wide: false, chains: sc.chains.clone(), late: sc.late.clone(), later: vec![], id, most: small.most, seen: format!("m{id}"), places: HashSet::new(), done: HashSet::new(), lists: lists.clone(), packs: packs.clone() };
            let room = if sc.sums.is_empty() { room } else { room.min(1 << narrow::ROUNDS) };
            self.f.loose = Some(loose);
            // before that without any test in the block, if it can be seen in front that all conversions fit
            let bits: Vec<u32> = self.f.locals.iter().map(|l| l.bits).collect();
            let ranges = self.front_ranges(id, &small, &sc);
            if let Some(front) = &ranges {
                self.f.loose.as_mut().unwrap().fits = small.convs.iter().map(|e| *e as *const TE).collect();
                let mut calm = String::new();
                self.write_blocks(&mut calm, id, &sc, &vars, &counters, &saved, pre, steps, b, room, Some(&small));
                if !["e", "ng", "j"].iter().any(|x| calm.contains(&format!("{x}{id} |="))) {
                    writeln!(text, "{{\n{front}if (r{id}) {calm}}}").unwrap();
                }
                self.f.loose.as_mut().unwrap().fits.clear();
                self.f.locals.iter_mut().zip(bits).for_each(|(l, b)| l.bits = b);
            }
            self.write_blocks(&mut text, id, &sc, &vars, &counters, &saved, pre, steps, b, room, Some(&small));
            self.f.loose = None;
            self.f.locals = saved.clone();
            let clean = !CHECKS.iter().any(|c| text.contains(c));
            debug_assert!(clean, "a loop with small numbers has checks:\n{text}");
            if clean {
                o.push_str(&text);
                if small.tested.is_empty() || ranges.is_some() {
                    return true;
                }
                emitted = true;
            }
        }
        if narrow {
            return false;
        }
        // a loop that has no checks, such as one whose sums cannot overflow, see sums.rs, is best as it is, unless it makes floats of large integers
        // or has a sum of floats that keeps it out of vectors
        let mut plain = String::new();
        self.loop_with(&mut plain, "", pre, b, &[]);
        let converts = !(sc.exact.is_empty() || sc.lists.is_empty() && sc.stores.is_empty());
        let normal = converts || !self.ordered_sums(b, false).is_empty() || CHECKS.iter().any(|c| plain.contains(c));
        // With numbers of few bits a division by a constant is a short product, and vectors have that. The first number that is larger ends these
        // blocks; those for any numbers go on.
        let mut ways = vec![];
        if !emitted {
            let mut few = Scan { small: true, tops: sc.tops.clone(), around: Some(lanes::Moves::new(&steps_of, b, false)), ..Scan::default() };
            if self.loose_block(&mut few, b, &vars, true) && !few.rests.is_empty() {
                ways.push(few);
            }
        }
        if normal {
            ways.push(sc);
        }
        if ways.is_empty() {
            return false;
        }
        let mut any = false;
        for mut sc in ways {
            let id = self.id();
            let places = std::mem::take(&mut sc.places);
            let lists: HashMap<LocalId, String> = sc.lists.iter().map(|l| (*l, format!("{id}_{l}"))).collect();
            let mut found = false;
            for most in (14..=52).rev() {
                self.f.loose = Some(Loose { small: None, fits: HashSet::new(), wide: false, chains: sc.chains.clone(), late: sc.late.clone(), later: vec![], id, most, seen: format!("m{id}"), places: places.clone(), done: HashSet::new(), lists: lists.clone(), packs: packs.clone() });
                for l in &sc.needed {
                    self.f.locals[*l as usize].bits = saved[*l as usize].bits.min(most);
                }
                for (v, x) in &sc.temps {
                    if let Var::Local(l) = v {
                        self.f.locals[*l as usize].bits = self.bits(x);
                    }
                }
                // all that a round adds to a variable
                let round = |g: &Self, v: Var| {
                    let sizes: Vec<u32> = sc.sums.iter().filter(|s| s.0 == v).map(|s| g.bits(s.1)).collect();
                    sizes.iter().max().unwrap() + (sizes.len() as u32).next_power_of_two().trailing_zeros()
                };
                // (n - k) * x takes ROUNDS + 1 bits more, and so many are added up
                let chained = sc.chains.iter().all(|c| round(self, Var::Local(c.1)) + 2 * ROUNDS < 62);
                if chained && sc.rests.iter().all(|e| self.bits(e) <= 29) && sc.ops.iter().all(|e| self.bits(e) <= 62) && sc.exact.iter().all(|e| self.bits(e) <= 51) && sc.changes.iter().all(|c| if c.0 == BinOp::Mul { most + self.bits(c.1) <= 62 } else { most.max(self.bits(c.1)) <= 61 }) && sc.sums.iter().all(|s| round(self, s.0) + ROUNDS <= 62) {
                    found = true;
                    break;
                }
            }
            if found {
                let mut text = String::new();
                self.write_blocks(&mut text, id, &sc, &vars, &counters, &saved, pre, steps, b, room, None);
                let l = self.f.loose.as_ref().unwrap();
                let clean = l.done == places && !CHECKS.iter().any(|c| text.contains(c));
                debug_assert!(clean, "a loop without checks has checks or misses a test:\n{text}");
                if clean {
                    o.push_str(&text);
                }
            }
            self.f.loose = None;
            self.f.locals = saved.clone();
            any |= found;
        }
        any || self.no(here, "the products or sums in it may be too large for 64 bits even when the numbers are small")
    }

    #[allow(clippy::too_many_arguments)]
    fn write_blocks(&mut self, o: &mut String, id: u32, sc: &Scan, vars: &[Var], counters: &[Counter], saved: &[Local], pre: &str, steps: &[String], b: &[TS], room: i64, small: Option<&narrow::Small>) {
        let l = self.f.loose.as_ref().unwrap();
        let (most, mut collects) = (l.most, !l.places.is_empty() || sc.flags || !sc.changes.is_empty());
        let (bare, mut pre) = (pre, pre.to_string());
        // what has to hold before the block starts
        let least = if sc.lists.is_empty() && sc.stores.is_empty() { LEAST_SUMS } else { LEAST };
        let mut tests: Vec<String> = counters.iter().filter_map(|(_, at, end, by)| Some(format!("{} - {at} >= {}", end.as_ref()?, least * by))).collect();
        // without AVX2 only sums of a single number per round are faster
        let from_lists = sc.needed.iter().filter(|l| counters.iter().any(|c| c.0.kind == Src::List && c.0.vars.contains(l))).count();
        let only_sums = sc.lists.is_empty() && sc.stores.is_empty() && sc.free.is_empty() && !sc.sums.is_empty();
        // nor are products of two numbers of 64 bits that a float sum is made of
        let products = sc.heavy && !sc.exact.is_empty() && sc.lists.is_empty() && sc.stores.is_empty();
        if small.is_none() && (products || only_sums && (sc.hard || self.f.loose.as_ref().unwrap().places.len().saturating_sub(sc.still) + from_lists > 1)) {
            tests.insert(0, "BG_WIDE_VECTORS".into());
        }
        let mut needed: Vec<LocalId> = sc.needed.iter().copied().filter(|l| saved[*l as usize].bits > most && !sc.temps.iter().any(|t| t.0 == Var::Local(*l))).collect();
        needed.sort();
        if let Some(s) = small {
            needed = s.tested.clone();
        }
        for l in needed {
            let v = self.var(l);
            match counters.iter().find(|c| c.0.vars.contains(&l)) {
                Some((s, ..)) if s.kind == Src::List => {
                    writeln!(pre, "m{id} |= (u64){v} + {}ULL;", half(most)).unwrap();
                    collects = true;
                }
                // it moves by less than 2**ROUNDS in the block
                Some((_, at, _, by)) => tests.push(format!("(u64){at} + {}ULL < {}ULL", half(most), (1u64 << most).saturating_sub((*by as u64) << ROUNDS))),
                None => tests.push(format!("(u64){v} + {}ULL < {}ULL", half(most), 1u64 << most)),
            }
        }
        // every variable that the block sets, with its C type
        let mut set: Vec<Var> = sc.sums.iter().map(|s| s.0).chain(sc.masks.iter().copied()).chain(sc.temps.iter().map(|t| t.0)).chain(sc.free.iter().copied()).chain(vars.iter().copied()).chain(sc.chains.iter().map(|c| Var::Local(c.0))).collect();
        set.sort();
        set.dedup();
        let mut names: Vec<(String, String)> = counters.iter().map(|c| ("i64".to_string(), c.1.clone())).collect();
        for v in set {
            let (ty, name) = match v {
                Var::Local(l) => (saved[l as usize].ty, self.var(l)),
                Var::Global(g) => (self.c.globals[g as usize].ty, format!("g{g}")),
            };
            let is = |l: LocalId| v == Var::Local(l);
            if sc.chains.iter().any(|c| is(c.1)) {
                tests.push(format!("(u64){name} + ((u64)1 << 47) < (u64)1 << 48"));
            } else if sc.sums.iter().any(|s| s.0 == v) || sc.chains.iter().any(|c| is(c.0)) {
                tests.push(format!("(u64){name} + ((u64)1 << 62) < (u64)1 << 63"));
            }
            names.push((self.cty(ty), name));
        }
        // the loop first: it shows which failures are noted, and which filters are packed
        let mut body = String::new();
        let mut around = (String::new(), String::new());
        let head = if let Some(s) = small {
            around = self.narrow_copies(&mut pre, id, sc, counters, s);
            self.f.loose.as_mut().unwrap().small = Some(s.copies.clone());
            format!("for (i32 q{id} = 0; q{id} < (i32)n{id}; q{id}++, {})", steps.join(", "))
        } else {
            format!("for (i64 q{id} = 0; q{id} < n{id}; q{id}++, {})", steps.join(", "))
        };
        let sums = self.ordered_sums(b, small.is_some());
        let mut packs: Vec<(String, String)>;
        loop {
            body.clear();
            if sums.is_empty() {
                self.loop_with(&mut body, &head, &pre, b, &[]);
            } else {
                self.f.loose.as_mut().unwrap().later = sums.clone();
                self.loop_with(&mut body, "", &pre, b, &[]);
                let sums = std::mem::take(&mut self.f.loose.as_mut().unwrap().later);
                body = self.strips(id, if small.is_some() { "i32" } else { "i64" }, &steps.join(", "), &body, &sums);
            }
            // which filters are worth packing?
            let l = self.f.loose.as_mut().unwrap();
            packs = l.packs.iter().filter_map(|(v, ct)| Some((l.lists.get(v)?.clone(), ct.clone()))).filter(|(at, _)| body.contains(&format!("p{at}["))).collect();
            packs.sort();
            if packs.is_empty() || !ONE_BY_ONE.iter().any(|w| body.replace("if (BG_WIDE_VECTORS)", "").contains(w)) {
                break;
            }
            l.packs.clear();
        }
        self.f.loose.as_mut().unwrap().small = None;
        writeln!(o, "{{\ni64 z{id} = {};\nwhile ({}) {{\ni64 n{id} = z{id}; z{id} = {};", room.min(FIRST as i64), tests.join(" && "), if packs.is_empty() { room.to_string() } else { format!("BG_WIDE_VECTORS ? {} : {room}", room.min(PACKED)) }).unwrap();
        for (_, at, end, by) in counters {
            match end {
                Some(end) if *by == 1 => writeln!(o, "if (n{id} > {end} - {at}) n{id} = {end} - {at};").unwrap(),
                Some(end) => writeln!(o, "if (n{id} > ({end} - {at} + {0}) / {by}) n{id} = ({end} - {at} + {0}) / {by};", by - 1).unwrap(),
                None => {}
            }
        }
        let noted: Vec<String> = ["ng", "e", "j"].iter().map(|x| format!("{x}{id}")).filter(|x| body.contains(&format!("{x} |="))).collect();
        for x in &noted {
            writeln!(o, "{} {x} = 0;", if x.starts_with("ng") { "u64" } else { "u32" }).unwrap();
        }
        if collects {
            writeln!(o, "u64 m{id} = 0;").unwrap();
        }
        self.write_front(o, id, sc, bare);
        let back = if noted.is_empty() && !collects { String::new() } else { self.save_elements(o, id, sc, room) };
        let mut lists = sc.lists.clone();
        lists.sort();
        lists.dedup();
        let mut grown = String::new();
        for l in lists.iter().copied() {
            let ty = saved[l as usize].ty;
            let TyK::List(t) = self.k(ty) else { unreachable!() };
            let (n, v, ct, times) = (self.tname(ty), self.var(l), self.cty(t), sc.lists.iter().filter(|x| **x == l).count());
            // a value that a filter does not take is written at a place that this makes room for, too
            let reserve = if self.fills_own(&te(TX::Local(l), ty, b[0].sp)) { "spare" } else { "reserve" };
            writeln!(o, "{n}_{reserve}({v}, CY_LEN({v}) + n{id} * {times}); {ct}* restrict o{id}_{l} = {v}->data; i64 k{id}_{l} = CY_LEN({v});").unwrap();
            write!(grown, " CY_SET_LEN({v}, k{id}_{l});").unwrap();
        }
        for (at, ct) in &packs {
            writeln!(o, "{ct} p{at}[BG_WIDE_VECTORS ? {PACKED} : 1]; i64 c{at}[BG_WIDE_VECTORS ? {PACKED} : 1];").unwrap();
        }
        // the copies have the names of the variables
        let all = |f: &dyn Fn(usize, &str, &str) -> String| names.iter().enumerate().map(|(k, (ct, x))| f(k, ct, x)).collect::<String>();
        writeln!(o, "{}{{ {}", all(&|k, ct, x| format!("{ct} w{id}_{k} = {x}; ")), all(&|k, ct, x| format!("{ct} {x} = w{id}_{k}; "))).unwrap();
        o.push_str(&around.0);
        o.push_str(&body);
        for (at, _) in &packs {
            writeln!(o, "if (BG_WIDE_VECTORS) k{at} = bg_pack(o{at}, k{at}, p{at}, c{at}, n{id});").unwrap();
        }
        for (high, low) in &sc.chains {
            let (h, l) = (self.var(*high), self.var(*low));
            let k = names.iter().position(|n| n.1 == l).expect("a variable of the block");
            writeln!(around.1, "{h} = (i64)((u64){h} + (u64)n{id} * (u64)w{id}_{k});").unwrap();
        }
        writeln!(o, "{}{}}}", around.1, all(&|k, _, x| format!("w{id}_{k} = {x}; "))).unwrap();
        let mut bad: Vec<String> = noted.into_iter().map(|x| if x.starts_with('j') { format!("(i32){x} < 0") } else { x }).collect();
        if collects {
            bad.push(format!("m{id} >= {}ULL", 1u64 << most));
        }
        if !bad.is_empty() {
            writeln!(o, "if (CY_UNLIKELY({})) {{ {back}break; }}", bad.join(" || ")).unwrap();
        }
        writeln!(o, "{}{grown}\n}}\n}}", all(&|k, _, x| format!("{x} = w{id}_{k}; "))).unwrap();
        lists.into_iter().for_each(|l| self.look_again(o, l));
    }

    /// The copies with 32 bits: what is written in front of the loop and behind it. `pre`: what begins every round
    fn narrow_copies(&mut self, pre: &mut String, id: u32, sc: &Scan, counters: &[Counter], s: &narrow::Small) -> (String, String) {
        let (mut front, mut back) = (String::new(), String::new());
        let mut copies: Vec<LocalId> = s.copies.iter().copied().collect();
        copies.sort();
        for l in copies {
            let v = Var::Local(l);
            if let Some((_, at, _, by)) = counters.iter().find(|c| c.0.vars.contains(&l)) {
                writeln!(front, "const i32 b{id}_{l} = (i32){at}; i32 v{l}n = 0;").unwrap();
                writeln!(pre, "v{l}n = (i32)((u32)b{id}_{l} + (u32)q{id}{});", if *by == 1 { String::new() } else { format!(" * {by}") }).unwrap();
                continue;
            }
            writeln!(front, "i32 v{l}n = 0;").unwrap();
            if sc.sums.iter().any(|x| x.0 == v) || sc.chains.iter().any(|c| c.0 == l) {
                writeln!(back, "v{l} = (i64)((u64)v{l} + (u64)(i64)v{l}n);").unwrap();
            } else if let Some((_, op)) = sc.mask_ops.iter().find(|x| x.0 == v) {
                writeln!(back, "v{l} {}= (i64)v{l}n;", op.symbol()).unwrap();
            } else {
                writeln!(back, "v{l} = v{l}n;").unwrap();
            }
        }
        (front, back)
    }

    fn element_bytes(&self, t: Ty) -> i64 {
        match self.k(t) {
            TyK::Int(k) => k.bits() as i64 / 8,
            TyK::Bool => 1,
            TyK::F32 => 4,
            _ => 8,
        }
    }
    /// The places of the first round, and tests of those that nothing has tested yet. What is set for them here, every round sets anew before it
    /// reads it.
    fn write_front(&mut self, o: &mut String, id: u32, sc: &Scan, pre: &str) {
        let mut todo: Vec<&TE> = sc.stores.iter().map(|s| s.place).chain(sc.front.iter().filter_map(|f| if let Front::Place(e, _) = f { Some(*e) } else { None })).collect();
        if todo.is_empty() && !sc.front.iter().any(|f| matches!(f, Front::Table(..))) {
            return;
        }
        o.push_str(pre);
        let defs = &sc.around.as_ref().expect("a loop").defs;
        let mut used: HashSet<LocalId> = HashSet::new();
        while let Some(e) = todo.pop() {
            stmts::each_expr(e, &mut |x| if let TX::Local(l) = x.k {
                if let (true, Some(d)) = (used.insert(l), defs.get(&l)) {
                    todo.push(d);
                }
            });
        }
        let len = |g: &mut Self, l: &TE| match g.list_facts(l).len {
            Some(n) => format!("{n}LL"),
            None => {
                let n = te(TX::Op("len", vec![l.clone()]), g.c.t.mk(TyK::Int(IntK::I64)), l.sp);
                g.ex(&n)
            }
        };
        let mut tested: HashSet<String> = HashSet::new();
        for f in &sc.front {
            match f {
                Front::Set(Var::Local(l), x) if used.contains(l) => {
                    let (v, x) = (self.var(*l), self.ex(x));
                    writeln!(o, "{v} = {x};").unwrap();
                }
                Front::Set(..) => {}
                Front::Table(l, most) => {
                    let n = len(self, l);
                    if tested.insert(format!("{n} {most}")) {
                        writeln!(o, "if ({n} <= {most}LL) break;").unwrap();
                    }
                }
                Front::Place(e, step) => {
                    let TX::Index(l, i) = &e.k else { unreachable!() };
                    let (n, i, t) = (len(self, l), self.ex(i), self.tmp());
                    let last = if *step == 0 { String::new() } else { format!(" || (u64){t} + (u64)({step}LL * (n{id} - 1)) >= (u64){n}") };
                    if tested.insert(format!("{n} {step} {i}")) {
                        writeln!(o, "{{ const i64 {t} = {i}; if ((u64){t} >= (u64){n}{last}) break; }}").unwrap();
                    }
                }
            }
        }
    }
    /// Copies the elements that the block is going to replace. Returns the code that puts them back: those only, because another thread may work on
    /// their neighbours.
    fn save_elements(&mut self, o: &mut String, id: u32, sc: &Scan, room: i64) -> String {
        if sc.stores.is_empty() {
            return String::new();
        }
        // elements of one list with the same step are saved together
        let mut groups: Vec<(String, i64, String, Vec<usize>)> = vec![];
        for (k, s) in sc.stores.iter().enumerate() {
            let (at, ct) = (self.place(s.place), self.cty(s.place.ty));
            writeln!(o, "{ct}* const a{id}_{k} = &{at};").unwrap();
            let key = self.nest_key(s.list).unwrap_or_else(|| format!("{k}"));
            match groups.iter_mut().find(|g| g.0 == key && g.1 == s.step) {
                Some(g) => g.3.push(k),
                None => groups.push((key, s.step, ct, vec![k])),
            }
        }
        let mut back = String::new();
        for (g, (_, step, ct, v)) in groups.iter().enumerate() {
            let (lo, hi, old) = (format!("lo{id}_{g}"), format!("hi{id}_{g}"), format!("old{id}_{g}"));
            writeln!(o, "{ct} *{lo} = a{id}_{0}, *{hi} = {lo};", v[0]).unwrap();
            for k in &v[1..] {
                writeln!(o, "if (a{id}_{k} < {lo}) {lo} = a{id}_{k}; if (a{id}_{k} > {hi}) {hi} = a{id}_{k};").unwrap();
            }
            writeln!(o, "{} += {step} * (n{id} - 1);", if *step > 0 { &hi } else { &lo }).unwrap();
            // far apart, such as two rows of a picture: too much to save
            let most = room * step.abs() + 64;
            writeln!(o, "if ({hi} - {lo} >= {most}) break;\n{ct} {old}[{most}]; memcpy({old}, {lo}, (size_t)({hi} - {lo} + 1) * sizeof({ct}));").unwrap();
            for k in v {
                write!(back, "for (i64 r_ = 0; r_ < n{id}; r_++) a{id}_{k}[{step} * r_] = {old}[a{id}_{k} - {lo} + {step} * r_]; ").unwrap();
            }
        }
        back
    }

    /// `low += x; high += low` in a block: the second statement disappears, the first one adds to both.
    pub fn chained(&mut self, o: &mut String, s: &TS) -> bool {
        if self.later(o, s) {
            return true;
        }
        let (Some(l), Some((v, ty, op, x))) = (&self.f.loose, adding(s)) else { return false };
        if matches!(x.k, TX::Local(y) if l.chains.contains(&(v, y))) {
            return true;
        }
        let Some((high, _)) = l.chains.iter().find(|c| c.1 == v).copied() else { return false };
        let (id, late, w) = (l.id, l.late.contains(&(x as *const TE)), if self.is_narrow() { "u32" } else { "u64" });
        let (ct, r, t) = (self.cty(ty), self.tmp(), self.ex(x));
        let (low, high, sign) = (self.var(v), self.var(high), if op == BinOp::Sub { "-" } else { "+" });
        // short factors: gcc makes one instruction of two such products and their sum
        let short = self.is_narrow() && self.bits(x) <= 15;
        let times = format!("({w})(n{id} - q{id}{})", if late { " - 1" } else { "" });
        let product = if short { format!("({w})((i32)(i16){times} * (i32)(i16){r})") } else { format!("{times} * ({w}){r}") };
        writeln!(o, "{{ const {ct} {r} = {t}; {low} = ({ct})(({w}){low} {sign} ({w}){r}); {high} = ({ct})(({w}){high} {sign} {product}); }}").unwrap();
        true
    }
    /// `out[i] = out[i - 1] + x`: no two rounds of such a loop can be worked out at once, so a block would only cost time.
    fn waits_for_itself(&self, b: &[TS], sc: &Scan) -> bool {
        const LANES: i128 = 8;
        let hit = std::cell::Cell::new(false);
        for s in &sc.stores {
            let (TX::Index(l, i), step) = (&s.place.k, s.step as i128) else { continue };
            let (TX::Local(l), Some((x, at))) = (&l.k, nest::beside(i)) else { continue };
            stmts::deep(b, &mut |e| if let TX::Index(m, j) = &e.k {
                if let (true, Some((y, from))) = (matches!(m.k, TX::Local(m) if m == *l), nest::beside(j)) {
                    let d = (at - from) * step.signum();
                    hit.set(hit.get() || x == y && d > 0 && d % step.abs() == 0 && d / step.abs() < LANES);
                }
            }, &mut |_| {});
        }
        hit.get()
    }
    /// Is it known that a loop ends after a few rounds?
    fn few_rounds(&self, c: &Counter) -> bool {
        const FEW: i128 = 48;
        match c.0.kind {
            Src::Range => matches!((const_val(&c.0.e[0]), const_val(&c.0.e[1])), (Some(a), Some(b)) if b - a < FEW),
            Src::List => c.2.as_ref().and_then(|n| n.trim_end_matches('L').parse::<i128>().ok()).is_some_and(|n| n < FEW),
            _ => false,
        }
    }

    /// Statements that only collect sums and bits in variables, set other variables on the way and append to lists of numbers
    fn loose_block<'a>(&self, sc: &mut Scan<'a>, b: &'a [TS], vars: &[Var], top: bool) -> bool {
        b.iter().all(|s| self.loose_stmt(sc, s, vars, top) || self.no_stmt(s))
    }
    fn loose_stmt<'a>(&self, sc: &mut Scan<'a>, s: &'a TS, vars: &[Var], top: bool) -> bool {
        if let Some((l, ty, op, x)) = adding(s).filter(|a| self.k(a.1) == TyK::Int(IntK::I64)) {
            match x.k {
                TX::Local(low) if top && op == BinOp::Add && self.k(x.ty) == self.k(ty) && sc.tops.contains(&low) => {
                    sc.chains.push((l, low));
                    return true;
                }
                _ if sc.chains.iter().any(|c| c.1 == l) => drop(sc.late.insert(x)),
                _ => {}
            }
        }
        match &s.k {
            SX::Set(p @ TE { k: TX::Index(l, i), .. }, v) => top && self.stores(sc, vars, p, l, i) && self.loose(sc, vars, v, false),
            SX::Aug(p @ TE { k: TX::Index(l, i), .. }, op, x) => {
                if !top || !self.stores(sc, vars, p, l, i) {
                    return false;
                }
                match self.k(p.ty) {
                    TyK::F64 | TyK::F32 => {
                        sc.flags |= *op == BinOp::Div && !nonzero(x);
                        matches!(op, BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div) && self.to_float(sc, vars, x)
                    }
                    TyK::Int(IntK::I64) if self.k(x.ty) == TyK::Int(IntK::I64) => match op {
                        BinOp::Add | BinOp::Sub | BinOp::Mul => {
                            sc.changes.push((*op, x));
                            self.loose(sc, vars, x, true)
                        }
                        BinOp::And | BinOp::Or | BinOp::Xor => self.loose(sc, vars, x, false),
                        _ => false,
                    },
                    TyK::Int(k) if self.k(x.ty) == TyK::Int(k) => self.sized(sc, k, *op, x) && self.loose(sc, vars, x, false),
                    _ => false,
                }
            }
            SX::Set(p, v) => {
                let Some(l) = var_of(p) else { return false };
                if self.free(p.ty) {
                    sc.free.push(l);
                    return self.own(l) && !vars.contains(&l) && self.loose(sc, vars, v, false);
                }
                let mut parts = vec![];
                if self.k(p.ty) == TyK::Int(IntK::I64) && addends(v, l, &mut parts) {
                    return parts.into_iter().all(|x| self.collect_in(sc, vars, l, p.ty, x, true));
                }
                if let TX::Bin(op @ (BinOp::And | BinOp::Or | BinOp::Xor), a, x) = &v.k {
                    if var_of(a) == Some(l) {
                        sc.mask_ops.push((l, *op));
                        return self.collect_in(sc, vars, l, p.ty, x, false);
                    }
                }
                // before it is read in this round or in the value itself, and not a variable that the loop sets
                let new = top && self.own(l) && !vars.contains(&l) && !sc.temps.iter().any(|t| t.0 == l) && !sc.reads.contains(&l);
                let ok = new && self.loose(sc, vars, v, true) && !sc.reads.contains(&l);
                sc.temps.push((l, v));
                sc.front.push(Front::Set(l, v));
                ok
            }
            SX::Aug(p, op @ (BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div), x) if self.c.t.is_float(p.ty) => {
                let Some(l) = var_of(p) else { return false };
                sc.free.push(l);
                sc.flags |= *op == BinOp::Div && !nonzero(x);
                self.own(l) && !vars.contains(&l) && self.loose(sc, vars, x, false)
            }
            SX::Expr(TE { k: TX::Op("list.append", v), .. }) => {
                let (TX::Local(l), TyK::List(t)) = (&v[0].k, self.k(v[0].ty)) else { return false };
                sc.lists.push(*l);
                self.own(Var::Local(*l)) && matches!(self.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool) && self.loose(sc, vars, &v[1], false)
            }
            // out += [a, b, c]
            SX::Expr(TE { k: TX::Op("list.extend", v), .. }) => {
                let (TX::Local(l), TyK::List(t), TX::List(x)) = (&v[0].k, self.k(v[0].ty), &v[1].k) else { return false };
                sc.lists.extend(vec![*l; x.len()]);
                self.own(Var::Local(*l)) && x.len() <= PIECES && matches!(self.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool) && x.iter().all(|x| self.loose(sc, vars, x, false))
            }
            SX::Aug(p, op @ (BinOp::Add | BinOp::Sub | BinOp::And | BinOp::Or | BinOp::Xor), x) => {
                let (sum, Some(l)) = (matches!(op, BinOp::Add | BinOp::Sub), var_of(p)) else { return false };
                if !sum {
                    sc.mask_ops.push((l, *op));
                }
                self.collect_in(sc, vars, l, p.ty, x, sum)
            }
            SX::If(c, a, b) => {
                sc.hard = true;
                self.loose(sc, vars, c, false) && self.loose_block(sc, a, vars, false) && self.loose_block(sc, b, vars, false)
            }
            SX::Block(b) => self.loose_block(sc, b, vars, top),
            SX::Continue => true,
            _ => false,
        }
    }
    fn free(&self, t: Ty) -> bool {
        matches!(self.k(t), TyK::F64 | TyK::F32 | TyK::Bool)
    }
    /// Does the place `l[i]` move evenly from round to round, whatever the block computes? By how much?
    fn moves(&self, sc: &Scan, l: &TE, i: &TE) -> Option<i64> {
        let a = sc.around.as_ref()?;
        if let TX::Index(_, r) = &l.k {
            // a row: always the same one
            if self.slope(r, a) != Some(0) {
                return None;
            }
        }
        self.slope(i, a)
    }
    /// Does the place `e`, `l[i]`, lie in its list in all rounds, even in a block that will not count? What ranges.rs knows is not enough for that: it
    /// may follow from a check that was passed, such as that of `u8(i)`, which a block only notes. So the block tests the first and the last place
    /// itself, or the length of a table whose index is small by its form, if nest.rs has not made such tests in front of the loop.
    fn safe<'a>(&self, sc: &mut Scan<'a>, vars: &[Var], e: &'a TE, l: &'a TE, i: &'a TE) -> bool {
        let step = self.moves(sc, l, i);
        if matches!(l.k, TX::Index(..)) {
            return step.is_some() && self.nest_strict(i);
        }
        if !self.harmless(l) {
            return false;
        }
        let Some(step) = step else {
            let (lo, hi) = self.spread(i, sc.around.as_ref().expect("a loop"), 4);
            if lo < 0 || hi >= 1 << 40 {
                return false;
            }
            sc.lengths.push(l);
            sc.front.push(Front::Table(l, hi as i64));
            return self.loose(sc, vars, i, false);
        };
        // elements that the index is made of
        fn inner<'a>(e: &'a TE, out: &mut Vec<&'a TE>) {
            match &e.k {
                TX::Index(..) => out.push(e),
                TX::Bin(_, a, b) => {
                    inner(a, out);
                    inner(b, out);
                }
                TX::Num(x) => inner(x, out),
                _ => {}
            }
        }
        let mut parts = vec![];
        inner(i, &mut parts);
        for x in parts {
            if !matches!(&x.k, TX::Index(m, j) if self.placed(x) && self.safe(sc, vars, x, m, j)) {
                return false;
            }
        }
        if !self.nest_strict(i) {
            sc.lengths.push(l);
            sc.front.push(Front::Place(e, step));
        }
        true
    }
    /// Does this element of a list need no test of its index in the loop?
    pub fn placed(&self, e: &TE) -> bool {
        matches!(&e.k, TX::Index(l, i) if self.nest_has(i) || self.is_sure(e) && self.eff(l) < 2 && !self.sites.check)
    }
    /// `l[i] = ...` in every round
    fn stores<'a>(&self, sc: &mut Scan<'a>, vars: &[Var], place: &'a TE, list: &'a TE, index: &'a TE) -> bool {
        let number = matches!(self.k(place.ty), TyK::Int(_) | TyK::Bool | TyK::F64 | TyK::F32);
        if !matches!(self.k(list.ty), TyK::List(_)) || !number {
            return self.no(place.sp, "something is stored that is no number in a list");
        }
        if !self.placed(place) {
            return self.no_expr(place);
        }
        if sc.stores.len() == PLACES {
            return self.no(place.sp, "too many elements are stored in one round");
        }
        let Some(step) = self.moves(sc, list, index).filter(|k| *k != 0 && k.abs() <= STEP) else {
            return self.no(place.sp, "the places that it stores into do not follow each other evenly");
        };
        // the variables in the index are read, too
        if !matches!(&place.k, TX::Index(l, i) if self.safe(sc, vars, place, l, i)) {
            return self.no_expr(place);
        }
        stmts::each_expr(place, &mut |x| sc.reads.extend(var_of(x).filter(|v| !vars.contains(v))));
        sc.stores.push(Kept { place, list, step });
        true
    }
    /// Is this operation on numbers of a fixed size possible in a block?
    fn sized(&self, sc: &mut Scan, k: IntK, op: BinOp, b: &TE) -> bool {
        let c = const_val(b);
        sc.fails |= matches!(op, BinOp::Add | BinOp::Sub | BinOp::Mul);
        match op {
            BinOp::And | BinOp::Or | BinOp::Xor | BinOp::WAdd | BinOp::WSub | BinOp::WMul | BinOp::Add | BinOp::Sub => true,
            BinOp::Mul => k.bits() < 64,
            BinOp::Shl | BinOp::Shr => c.is_some_and(|c| (0..k.bits() as i128).contains(&c)),
            BinOp::Mod | BinOp::FloorDiv => !k.signed() && c.is_some_and(|c| c > 0),
            _ => false,
        }
    }
    /// An operand of a float operation: a float, or a number that becomes one
    fn to_float<'a>(&self, sc: &mut Scan<'a>, vars: &[Var], x: &'a TE) -> bool {
        match self.k(x.ty) {
            TyK::Int(IntK::U64) => false,
            TyK::Int(IntK::I64) if const_val(x).is_none() && !self.fits_i32(x) => {
                sc.exact.push(x);
                self.loose(sc, vars, x, true)
            }
            _ => self.loose(sc, vars, x, false),
        }
    }
    /// A variable that nothing else can see while the block runs, and whose use needs no test
    fn own(&self, v: Var) -> bool {
        match v {
            Var::Local(l) => {
                let x = &self.f.locals[l as usize];
                x.store == Store::Plain && !x.flag && !(l == 0 && self.f.self_ptr)
            }
            Var::Global(g) => !self.c.globals[g as usize].needs_flag && (!self.c.uses_threads || self.f.own_globals.contains(&g)),
        }
    }
    fn collect_in<'a>(&self, sc: &mut Scan<'a>, vars: &[Var], l: Var, ty: Ty, x: &'a TE, sum: bool) -> bool {
        let int = |t: Ty| matches!(self.k(t), TyK::Int(_) | TyK::Bool);
        if self.k(ty) != TyK::Int(IntK::I64) || !int(x.ty) || !self.own(l) || !self.loose(sc, vars, x, sum) {
            return false;
        }
        if sum {
            sc.sums.push((l, x));
        } else {
            sc.masks.push(l);
        }
        true
    }

    /// Can this expression be evaluated without its checks? `needed`: the magnitude of its value matters.
    fn loose<'a>(&self, sc: &mut Scan<'a>, vars: &[Var], e: &'a TE, needed: bool) -> bool {
        self.loose_(sc, vars, e, needed) || self.no_expr(e)
    }
    fn loose_<'a>(&self, sc: &mut Scan<'a>, vars: &[Var], e: &'a TE, needed: bool) -> bool {
        let (t, i64_) = (self.k(e.ty), TyK::Int(IntK::I64));
        let number = |t: &TyK| matches!(t, TyK::Int(_) | TyK::Bool | TyK::F64 | TyK::F32);
        if !number(&t) {
            return false;
        }
        let needed = needed && t == i64_;
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) => true,
            TX::Local(l) => {
                sc.reads.insert(Var::Local(*l));
                if needed {
                    sc.needed.insert(*l);
                }
                self.own(Var::Local(*l))
            }
            TX::Index(l, i) => {
                // only elements that need no test of their own any more, at places that do not depend on what a block computes
                if needed {
                    sc.places.insert(e);
                    sc.still += (self.moves(sc, l, i) == Some(0)) as usize;
                }
                stmts::each_expr(e, &mut |x| sc.reads.extend(var_of(x).filter(|v| !vars.contains(v))));
                self.placed(e) && self.safe(sc, vars, e, l, i)
            }
            TX::Field(..) | TX::Global { .. } => {
                sc.reads.extend(var_of(e));
                if needed {
                    sc.places.insert(e);
                }
                // fields of the objects in a list are not one behind the other
                self.harmless(e) && !vars.iter().any(|v| matches!(v, Var::Local(l) if uses(e, *l)))
            }
            TX::Num(x) => match (self.k(x.ty), &t) {
                (TyK::Int(a), TyK::Int(b)) if a.fits_in(*b) => self.loose(sc, vars, x, needed),
                (TyK::Int(_), TyK::Int(_)) => {
                    sc.fails = true;
                    !needed && self.loose(sc, vars, x, false)
                }
                (TyK::F64 | TyK::F32, TyK::Int(k)) => {
                    sc.fails = true;
                    *k != IntK::U64 && self.loose(sc, vars, x, false)
                }
                (_, TyK::F64 | TyK::F32) => self.to_float(sc, vars, x),
                (TyK::Bool, TyK::Int(_)) => self.loose(sc, vars, x, false),
                _ => false,
            },
            TX::Bin(BinOp::WAdd | BinOp::WSub | BinOp::WMul, a, b) if t == i64_ => !needed && self.loose(sc, vars, a, false) && self.loose(sc, vars, b, false),
            TX::Bin(op, a, b) if t != i64_ && matches!(t, TyK::Int(_)) => {
                let TyK::Int(k) = t else { unreachable!() };
                let shift = matches!(op, BinOp::Shl | BinOp::Shr);
                self.k(a.ty) == t && (shift || self.k(b.ty) == t) && self.sized(sc, k, *op, b) && self.loose(sc, vars, a, false) && (shift || self.loose(sc, vars, b, false))
            }
            TX::Bin(op, a, b) if t == i64_ && self.k(a.ty) == i64_ && self.k(b.ty) == i64_ => {
                let c = const_val(b);
                match op {
                    BinOp::Add | BinOp::Sub | BinOp::Mul => {
                        sc.ops.push(e);
                        // the product with a byte or a short number is cheap enough
                        sc.hard |= *op == BinOp::Mul && self.bits(a).min(self.bits(b)) > 16;
                        sc.heavy |= *op == BinOp::Mul && const_val(a).is_none() && const_val(b).is_none();
                        self.loose(sc, vars, a, true) && self.loose(sc, vars, b, true)
                    }
                    BinOp::Pow if c == Some(2) => {
                        sc.ops.push(e);
                        sc.hard = true;
                        self.loose(sc, vars, a, true)
                    }
                    BinOp::Shl if c.is_some_and(|c| (0..62).contains(&c)) => {
                        sc.ops.push(e);
                        self.loose(sc, vars, a, true)
                    }
                    // the constant bounds the result
                    BinOp::And if c.is_some_and(|c| c >= 0) => self.loose(sc, vars, a, false),
                    BinOp::Mod if c.is_some_and(|c| c > 0) => {
                        let small = sc.small && c.is_some_and(|c| super::masks::small_divisor(c).is_some());
                        if small {
                            sc.rests.push(a);
                        }
                        self.loose(sc, vars, a, small)
                    }
                    BinOp::And | BinOp::Or | BinOp::Xor => self.loose(sc, vars, a, needed) && self.loose(sc, vars, b, needed),
                    BinOp::Shr if c.is_some_and(|c| (0..64).contains(&c)) => self.loose(sc, vars, a, needed),
                    BinOp::FloorDiv if c.is_some_and(|c| c > 0) => {
                        let small = sc.small && c.is_some_and(|c| super::masks::small_divisor(c).is_some());
                        if small {
                            sc.rests.push(a);
                        }
                        self.loose(sc, vars, a, needed || small)
                    }
                    _ => false,
                }
            }
            TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, a, b) if self.c.t.is_float(e.ty) => self.to_float(sc, vars, a) && self.to_float(sc, vars, b),
            // the quotient of two ints is rounded once, which division of floats does for ints that a float holds
            // a product
            TX::Bin(BinOp::Pow, a, b) if self.c.t.is_float(e.ty) && (const_val(b) == Some(2) || matches!(b.k, TX::Float(v) if v == 2.0)) => {
                sc.flags |= self.k(e.ty) == TyK::F64;
                self.loose(sc, vars, a, false)
            }
            // a square root
            TX::Bin(BinOp::Pow, a, b) if self.c.t.is_float(e.ty) && matches!(b.k, TX::Float(v) if v == 0.5) => {
                sc.flags |= !self.unsigned(a, &self.f.unsigned);
                self.loose(sc, vars, a, false)
            }
            TX::Bin(BinOp::Div, a, b) if self.c.t.is_float(e.ty) => {
                sc.flags |= !nonzero(b);
                self.to_float(sc, vars, a) && self.to_float(sc, vars, b)
            }
            TX::CallExtern(i, v) => match self.math_name(*i) {
                Some("sqrt") => {
                    sc.flags |= !self.unsigned(&v[0], &self.f.unsigned);
                    self.loose(sc, vars, &v[0], false)
                }
                Some(_) => self.eff(e) == 0 && v.iter().all(|x| self.loose(sc, vars, x, false)),
                None => false,
            },
            // the body of a small function: its variables are set right before they are read
            TX::Block(b, r) => {
                b.iter().all(|s| {
                    let SX::Set(p @ TE { k: TX::Local(l), .. }, v) = &s.k else { return false };
                    let free = self.free(p.ty);
                    let ok = self.from_small(*l) && self.loose(sc, vars, v, !free);
                    sc.front.push(Front::Set(Var::Local(*l), v));
                    if free { sc.free.push(Var::Local(*l)) } else { sc.temps.push((Var::Local(*l), v)) }
                    ok
                }) && self.loose(sc, vars, r, needed)
            }
            TX::Op("len", v) => {
                sc.lengths.push(&v[0]);
                stmts::each_expr(e, &mut |x| sc.reads.extend(var_of(x)));
                self.harmless(e) && !vars.iter().any(|v| matches!(v, Var::Local(l) if uses(e, *l)))
            }
            TX::Neg(x) if t == i64_ => {
                sc.ops.push(e);
                self.loose(sc, vars, x, true)
            }
            TX::Neg(x) if self.c.t.is_float(e.ty) => self.loose(sc, vars, x, false),
            TX::Inv(x) if t == i64_ => self.loose(sc, vars, x, needed),
            TX::Not(x) => self.loose(sc, vars, x, false),
            TX::And(a, b) | TX::Or(a, b) => self.loose(sc, vars, a, false) && self.loose(sc, vars, b, false),
            TX::Truthy(x) => self.loose(sc, vars, x, false),
            // numbers of the same type: others are compared by functions
            TX::Cmp(_, a, b) => {
                sc.hard = true;
                self.c.t.sh(a.ty) == self.c.t.sh(b.ty) && self.loose(sc, vars, a, false) && self.loose(sc, vars, b, false)
            }
            TX::Cond(c, a, b) => {
                sc.hard = true;
                self.loose(sc, vars, c, false) && self.loose(sc, vars, a, needed) && self.loose(sc, vars, b, needed)
            }
            TX::Op("min2" | "max2" | "float.quotient", v) => {
                sc.hard = true;
                v.iter().all(|x| self.loose(sc, vars, x, needed))
            }
            TX::Op("abs", v) if self.c.t.is_float(e.ty) => self.loose(sc, vars, &v[0], false),
            TX::Op("abs", v) if t == i64_ => {
                sc.ops.push(e);
                self.loose(sc, vars, &v[0], true)
            }
            _ => false,
        }
    }
}

/// Is this divisor a constant other than 0?
fn nonzero(e: &TE) -> bool {
    const_val(e).map_or(matches!(e.k, TX::Float(v) if v != 0.0), |v| v != 0)
}

fn half(most: u32) -> u64 {
    1 << (most - 1)
}

/// `l + x - y`: what is added to and subtracted from variable `l`, if the value has this form
/// `l += x`, `l -= x`, also written as `l = l + x`
pub(super) fn adding(s: &TS) -> Option<(LocalId, Ty, BinOp, &TE)> {
    match &s.k {
        SX::Aug(TE { k: TX::Local(l), ty, .. }, op @ (BinOp::Add | BinOp::Sub), x) => Some((*l, *ty, *op, x)),
        SX::Set(TE { k: TX::Local(l), ty, .. }, TE { k: TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, x), .. }) if matches!(a.k, TX::Local(m) if m == *l) => Some((*l, *ty, *op, x)),
        _ => None,
    }
}
pub(super) fn addends<'a>(v: &'a TE, l: Var, out: &mut Vec<&'a TE>) -> bool {
    let TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) = &v.k else { return false };
    let same = |e: &TE| var_of(e) == Some(l);
    if same(a) || addends(a, l, out) {
        out.push(b);
        return true;
    }
    if *op == BinOp::Add && (same(b) || addends(b, l, out)) {
        out.push(a);
        return true;
    }
    false
}
