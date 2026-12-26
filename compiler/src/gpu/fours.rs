//! Neighbours in memory that a thread moves one after the other are one instruction: `for q in range(4): x[t * 4 + q] = a[i, t * 4 + q]` reads four numbers at once and
//! writes four at once. This works on the finished text for NVIDIA's cards (ptx.rs), so it holds for every loop, however it was written.
//!
//! What has to be proven, and how:
//! - The four places follow one another. Every number of a piece without jumps is known as a sum of others (`Sum`), so equal sums with another constant are neighbours.
//! - The first place is a multiple of 16 bytes. Nobody knows the length of the rows here; when they are multiples of four it is so. That is asked once, at the start of the
//!   program for the card, and the pieces that need it are there twice: with four at a time, and as they were.
//! - All four are moved under the same condition. For x that is a multiple of four, x + 3 < n is the same as x < n when n is one, too: also asked once.
//! - Nothing between them minds: an order of all instructions is looked for in which everything comes after what it needs.
//! A short `if` around such copies becomes a condition of the instructions, so that a piece without jumps grows; what nobody reads afterwards is calculated without it.
//! CYPRA_PTX_FOURS=off leaves everything as it was.
//!
//! The texts have up to 7000 lines, and a piece is looked at many times: with other ifs taken away, and with other questions asked. So every string of the text gets a number
//! first (`Text`), and what is known of a value is a number, too (`Lists`): nothing is copied or compared letter by letter until the text is written. Which numbers they
//! are never decides anything: where an order counts, it is the order of the lines, or that of the names.
use std::borrow::Cow;
use std::fmt::Write;

/// Names are short, and there are very many of them: a simple hash is enough
#[derive(Default, Clone, Copy)]
pub struct Fast(u64);
impl std::hash::Hasher for Fast {
    // (a product has its best bits at the top, and the tables look at the lowest ones first)
    fn finish(&self) -> u64 { self.0.rotate_left(26) }
    fn write(&mut self, b: &[u8]) { for c in b.chunks(8) { let mut x = [0u8; 8]; x[..c.len()].copy_from_slice(c); self.write_u64(u64::from_le_bytes(x)); } }
    fn write_u8(&mut self, v: u8) { self.write_u64(v as u64) }
    fn write_usize(&mut self, v: usize) { self.write_u64(v as u64) }
    fn write_u64(&mut self, v: u64) { self.0 = (self.0.rotate_left(5) ^ v).wrapping_mul(0x517C_C1B7_2722_0A95); }
}
pub type By = std::hash::BuildHasherDefault<Fast>;
type HashMap<K, V> = std::collections::HashMap<K, V, By>;

// ---------------------------------------------------------------- the text in numbers

/// A string of the text: a register, a number, a name, a label. The same string has the same number
type Tok = u32;
const NONE: u32 = u32::MAX;

/// What can be seen in a string
struct Word<'a> {
    text: Cow<'a, str>,
    num: Option<u64>,
    /// How many twos are in it, when that has nothing to do with the instructions
    fixed: Option<u8>,
    /// `%...`, and whether that is all of it
    percent: bool,
    bare: bool,
    /// `{...}`
    brace: bool,
    dot: bool,
    /// A condition, an address with 64 bits, a number from outside, a number that never changes, a name that `flatten` made
    pred: bool,
    long: bool,
    outside: bool,
    steady: bool,
    four: bool,
    /// Memory that a block shares: it begins at a multiple of 16
    shared: bool,
    /// The registers in it, when it is more than one register: from, to in `Text::inner`
    inner: (u32, u32),
}
/// How many twos a result has, from those of the operands
#[derive(Clone, Copy, PartialEq)]
enum Rest { Nothing, Same, Least, Most, Both, Up, Down }
/// What an instruction calculates, as far as `Desk::result` knows it
#[derive(Clone, Copy, PartialEq)]
enum Does { Copy, Not, And, Preds, Compare, Add, Sub, Shift, Mul, Wide, Widen, Other }
#[derive(Clone, Copy, PartialEq)]
enum Way { Less, More, Equal, Unequal, Other }
struct Op {
    text: String,
    rest: Rest,
    does: Does,
    /// With so many operands; 255: with any number
    takes: (u8, u8),
    way: Way,
    /// Its result is calculated from conditions
    cond: bool,
    /// Whole numbers; 64 bits; with a sign (only for mul.wide and cvt)
    whole: bool,
    bits: u32,
    signed: bool,
    store: bool,
    load: bool,
    /// Nothing that touches memory goes past it
    wall: bool,
    /// It ends a piece without jumps
    edge: bool,
    bra: bool,
    ret: bool,
    mov: bool,
    selp: bool,
    /// A product, comparison or conversion
    near: bool,
    /// Memory that nobody writes
    nc: bool,
    space: u8,
    width: u64,
    /// It moves one number of 4 or 8 bytes, so it can become a part of a larger one
    one: bool,
    /// The same with two and with four numbers; `mov` instead of `selp`
    two: u32,
    four: u32,
    plain: u32,
}
/// Up to four strings. PTX has no instruction of ptx.rs with more, and with more the text stays as it is
#[derive(Clone, Copy)]
struct List { n: u8, v: [Tok; 4] }
impl std::ops::Deref for List { type Target = [Tok]; fn deref(&self) -> &[Tok] { &self.v[..self.n as usize] } }
impl List {
    const EMPTY: List = List { n: 0, v: [NONE; 4] };
    fn one(a: Tok) -> List { List { n: 1, v: [a, NONE, NONE, NONE] } }
    fn push(&mut self, a: Tok) -> Option<()> { *self.v.get_mut(self.n as usize)? = a; self.n += 1; Some(()) }
}
#[derive(Clone, Copy)]
struct Ins {
    /// The condition, or NONE. `not`: when it is NOT so
    guard: Tok,
    not: bool,
    /// The guard is only there because of an `if` that went away, see `soften`
    soft: bool,
    op: u32,
    /// Address: register or name (or NONE), and what is added
    mem: Tok,
    far: i64,
    out: List,
    args: List,
}
impl Ins { const EMPTY: Ins = Ins { guard: NONE, not: false, soft: false, op: NONE, mem: NONE, far: 0, out: List::EMPTY, args: List::EMPTY }; }

/// A line of the text: a label, or (label is NONE) an instruction. `line` is where it comes from, `of` the ifs that it was in, see `Flat`
#[derive(Clone, Copy)]
struct Item { ins: Ins, label: Tok, line: u32, of: u32, edge: bool }

/// The registers in an argument
fn regs(a: &str) -> impl Iterator<Item = &str> {
    a.match_indices('%').map(move |(i, _)| {
        let e = a[i + 1..].find(|c: char| !c.is_ascii_alphanumeric() && c != '_' && c != '.').map_or(a.len(), |e| i + 1 + e);
        &a[i..e]
    })
}
fn number(a: &str) -> Option<u64> {
    let a = a.trim_end_matches('U');
    if let Some(h) = a.strip_prefix("0x") { return u64::from_str_radix(h, 16).ok(); }
    a.parse::<i64>().map(|v| v as u64).ok().or_else(|| a.parse().ok())
}
/// All strings of a text, and its instructions
struct Text<'a> {
    words: Vec<Word<'a>>,
    by: HashMap<&'a str, Tok>,
    inner: Vec<Tok>,
    ops: Vec<Op>,
    op_by: HashMap<String, u32>,
    shared: Vec<&'a str>,
    /// %four_1, %four_2 ...
    fours: Vec<Tok>,
}
impl<'a> Text<'a> {
    fn see(&mut self, text: Cow<'a, str>) -> Tok {
        let a = &*text;
        let num = number(a);
        let percent = a.starts_with('%');
        let bare = percent && regs(a).next() == Some(a);
        let steady = a.starts_with("%w") || a.starts_with("%s_");
        let fixed = if let Some(v) = num { Some(if v == 0 { 64 } else { v.trailing_zeros() as u8 }) }
            // every buffer of the program begins at a multiple of 256 (std/gpucuda.h); the two of the runtime have other names
            else if a.strip_prefix("%b_").is_some_and(|n| n.starts_with(|c: char| c.is_ascii_digit())) { Some(8) }
            else if steady || !percent { Some(0) } else { None };
        let w = Word { num, fixed, percent, bare, brace: a.starts_with('{'), dot: a.contains('.'), pred: a.starts_with("%p") || a.starts_with("%four_"), long: a.starts_with("%rd") || a.starts_with("%b_"), outside: a.starts_with("%w"), steady, four: a.starts_with("%four_"), shared: self.shared.contains(&a), inner: (0, 0), text };
        self.words.push(w);
        self.words.len() as Tok - 1
    }
    fn word(&mut self, a: &'a str) -> Tok {
        if let Some(t) = self.by.get(a) { return *t; }
        let t = self.see(Cow::Borrowed(a));
        self.by.insert(a, t);
        if !self.words[t as usize].bare && a.contains('%') {
            let v: Vec<Tok> = regs(a).map(|r| self.word(r)).collect();
            self.words[t as usize].inner = (self.inner.len() as u32, (self.inner.len() + v.len()) as u32);
            self.inner.extend(v);
        }
        t
    }
    fn op(&mut self, op: &str) -> u32 {
        if let Some(o) = self.op_by.get(op) { return *o; }
        let w: Vec<&str> = op.split('.').collect();
        let (first, second, kind) = (w[0], w.get(1).copied().unwrap_or(""), *w.last().unwrap());
        let whole = matches!(kind, "s32" | "u32" | "b32" | "s64" | "u64" | "b64");
        let (rest, twos) = if !whole { (Rest::Nothing, 0) } else { match first {
            "mov" | "neg" => (Rest::Same, 1),
            "cvt" if op.matches("32").count() + op.matches("64").count() == 2 && !op.contains('f') => (Rest::Same, 1),
            "add" | "sub" | "min" | "max" | "or" | "xor" | "rem" => (Rest::Least, 2),
            "selp" => (Rest::Least, 3),
            "and" => (Rest::Most, 2),
            "mul" if !op.contains(".hi") => (Rest::Both, 2),
            "shl" => (Rest::Up, 2),
            "shr" => (Rest::Down, 2),
            _ => (Rest::Nothing, 0),
        } };
        let (does, takes) = match first {
            "mov" if kind == "pred" => (Does::Copy, 1),
            "not" if kind == "pred" => (Does::Not, 1),
            "and" if kind == "pred" => (Does::And, 2),
            _ if kind == "pred" => (Does::Preds, 255),
            "setp" => (Does::Compare, 255),
            _ if !whole => (Does::Other, 255),
            "mov" => (Does::Copy, 1),
            "add" => (Does::Add, 2),
            "sub" => (Does::Sub, 2),
            "shl" => (Does::Shift, 2),
            "mul" if second == "lo" => (Does::Mul, 2),
            "mul" if second == "wide" => (Does::Wide, 2),
            "cvt" if op == "cvt.s64.s32" || op == "cvt.u64.u32" => (Does::Widen, 1),
            _ => (Does::Other, 255),
        };
        let starts = |v: &[&str]| v.iter().any(|x| op.starts_with(x));
        let (store, load) = (op.starts_with("st."), op.starts_with("ld."));
        let space = ["global", "shared", "local", "const", "param"].iter().position(|s| op.contains(s)).unwrap_or(5) as u8;
        let width = (if op.contains(".v4") { 4 } else if op.contains(".v2") { 2 } else { 1 }) * match kind { "f64" | "u64" | "s64" | "b64" => 8, "u16" | "s16" | "b16" => 2, "u8" | "s8" | "b8" => 1, _ => 4 };
        let one = matches!(kind, "f32" | "u32" | "s32" | "b32" | "f64" | "u64" | "s64" | "b64") && width == if op.ends_with("64") { 8 } else { 4 } && space < 2;
        let new = Op {
            text: op.to_string(), rest, does, takes: (twos, takes), cond: kind == "pred", whole, bits: if kind.ends_with("64") { 64 } else { 32 }, store, load, space, width, one,
            way: match second { "lt" | "ge" => Way::Less, "gt" | "le" => Way::More, "eq" => Way::Equal, "ne" => Way::Unequal, _ => Way::Other },
            signed: if first == "cvt" { second == "s64" } else { kind == "s32" },
            wall: starts(&["bar", "atom", "vote", "shfl", "call", "membar", "fence"]) || op.contains("volatile"),
            edge: starts(&["bra", "ret", "."]), bra: starts(&["bra"]), ret: starts(&["ret"]), mov: starts(&["mov."]), selp: starts(&["selp."]), near: starts(&["mul", "setp", "cvt"]),
            nc: op.contains(".nc"), two: NONE, four: NONE, plain: NONE,
        };
        let me = self.ops.len();
        self.ops.push(new);
        self.op_by.insert(op.to_string(), me as u32);
        // what it can become
        if one && (store || load) { let (a, t) = op.rsplit_once('.').unwrap(); self.ops[me].two = self.op(&format!("{a}.v2.{t}")); self.ops[me].four = self.op(&format!("{a}.v4.{t}")); }
        if let Some(t) = op.strip_prefix("selp.") { self.ops[me].plain = self.op(&format!("mov.{t}")); }
        me as u32
    }
    fn ins(&mut self, line: &'a str) -> Option<Ins> {
        let mut s = line.trim().strip_suffix(';')?;
        let mut o = Ins::EMPTY;
        if let Some(r) = s.strip_prefix('@') {
            let (g, rest) = r.split_once(' ')?;
            o.not = g.starts_with('!');
            o.guard = self.word(g.strip_prefix('!').unwrap_or(g));
            s = rest.trim_start();
        }
        let (op, rest) = s.split_once(' ').unwrap_or((s, ""));
        o.op = self.op(op);
        let (mut depth, mut from, mut v, mut n) = (0, 0, [""; 8], 0);
        let mut add = |a: &'a str| -> Option<()> { *v.get_mut(n)? = a.trim(); n += 1; Some(()) };
        for (i, c) in rest.bytes().enumerate() {
            match c { b'{' | b'[' => depth += 1, b'}' | b']' => depth -= 1, b',' if depth == 0 => { add(&rest[from..i])?; from = i + 1 } _ => {} }
        }
        if !rest[from..].trim().is_empty() { add(&rest[from..])?; }
        let mut v = v[..n].iter().copied();
        let mut list = |t: &mut Self, a: &'a str| -> Option<List> { let mut l = List::EMPTY; for x in a.trim_matches(['{', '}']).split(',') { l.push(t.word(x.trim()))?; } Some(l) };
        let (store, load) = (op.starts_with("st."), op.starts_with("ld."));
        if !(store || op.starts_with("bra") || op.starts_with("bar") || op.starts_with("ret") || op.starts_with('.')) { if let Some(a) = v.next() { o.out = list(self, a)?; } }
        if load || store {
            let a = v.next()?.strip_prefix('[')?.strip_suffix(']')?;
            (o.mem, o.far) = match a.split_once('+') { Some((r, n)) => (self.word(r.trim()), n.trim().parse().ok()?), None => (self.word(a), 0) };
            if store { o.args = list(self, v.next()?)?; return Some(o); }
        }
        for a in v { o.args.push(self.word(a))?; }
        Some(o)
    }
    fn four(&mut self, n: usize) -> Tok {
        while self.fours.len() < n {
            let a = format!("%four_{}", self.fours.len() + 1);
            let t = match self.by.get(a.as_str()) { Some(t) => *t, None => self.see(Cow::Owned(a)) };
            self.fours.push(t);
        }
        self.fours[n - 1]
    }
    /// The registers of an argument
    fn regs(&self, a: Tok, f: &mut impl FnMut(Tok)) {
        let w = &self.words[a as usize];
        if w.bare { f(a) } else { for r in &self.inner[w.inner.0 as usize..w.inner.1 as usize] { f(*r) } }
    }
    fn reads(&self, i: &Ins, f: &mut impl FnMut(Tok)) {
        if i.guard != NONE { f(i.guard); i.out.iter().for_each(|r| f(*r)); }
        if i.mem != NONE && self.words[i.mem as usize].percent { f(i.mem) }
        i.args.iter().for_each(|a| self.regs(*a, f));
    }
    fn is(&self, i: &Ins) -> &Op { &self.ops[i.op as usize] }
    /// How many twos the result has, from those of the operands
    fn rest(&self, i: &Ins, get: impl Fn(usize) -> u32) -> u32 {
        let o = self.is(i);
        if o.rest == Rest::Nothing || o.takes.0 != i.args.n || i.args.iter().any(|a| self.words[*a as usize].brace) { return 0; }
        let by = || self.words[i.args[1] as usize].num;
        match o.rest {
            Rest::Nothing => 0,
            Rest::Same => get(0),
            Rest::Least => get(0).min(get(1)),
            Rest::Most => get(0).max(get(1)),
            Rest::Both => (get(0) + get(1)).min(64),
            Rest::Up => by().map_or(0, |k| get(0).wrapping_add(k as u32).min(64)),
            Rest::Down => by().map_or(0, |k| if get(0) == 64 { 64 } else { get(0).saturating_sub(k as u32) }),
        }
    }
    fn write(&self, i: &Ins, o: &mut String) {
        let text = |t: Tok| &*self.words[t as usize].text;
        o.push_str("  ");
        if i.guard != NONE { o.push_str(if i.not { "@!" } else { "@" }); o.push_str(text(i.guard)); o.push(' '); }
        o.push_str(&self.is(i).text);
        let mut first = true;
        let mut next = |o: &mut String| { o.push_str(if first { " " } else { ", " }); first = false; };
        let list = |v: &[Tok], o: &mut String| if v.len() == 1 { o.push_str(text(v[0])) } else { o.push('{'); for (k, a) in v.iter().enumerate() { if k > 0 { o.push_str(", "); } o.push_str(text(*a)); } o.push('}') };
        if !i.out.is_empty() { next(o); list(&i.out, o); }
        if i.mem != NONE { next(o); o.push('['); o.push_str(text(i.mem)); if i.far != 0 { write!(o, "+{}", i.far).unwrap(); } o.push(']'); }
        if self.is(i).store { next(o); list(&i.args, o); } else { for a in i.args.iter() { next(o); o.push_str(text(*a)); } }
        o.push_str(";\n");
    }
}

// ---------------------------------------------------------------- what is known of a number

/// How many twos are in every value that a register ever has: `t` has that for every string of the text. It begins with "any number of them" and goes down until every
/// instruction agrees. The result does not depend on the order in which they are asked, so only those are asked again that read something which went down; and
/// when a number from outside is no longer a multiple of four, it goes on from where it was.
struct Twos {
    /// The lines that read a string and set something: for every string from, to in `lines`
    users: Vec<u32>,
    lines: Vec<u32>,
    queue: Vec<u32>,
    waiting: Vec<bool>,
    /// What was there before, to go back
    log: Vec<(Tok, u8)>,
}
impl Twos {
    /// `every`: numbers from outside that are a multiple of four, by a question at the start
    fn new(x: &Text, code: &[Item], every: &[Tok]) -> (Twos, Vec<u8>) {
        let mut t: Vec<u8> = x.words.iter().map(|w| w.fixed.unwrap_or(64)).collect();
        for w in every { t[*w as usize] = 2; }
        let asks = |i: &Item| i.label == NONE && i.ins.out.n == 1 && !x.is(&i.ins).load && x.is(&i.ins).rest != Rest::Nothing;
        let mut users = vec![0u32; t.len() + 1];
        for i in code { if asks(i) { for a in i.ins.args.iter() { users[*a as usize + 1] += 1; } } }
        for k in 1..users.len() { users[k] += users[k - 1]; }
        let mut lines = vec![0u32; users[t.len()] as usize];
        let mut at = users.clone();
        for (k, i) in code.iter().enumerate() { if asks(i) { for a in i.ins.args.iter() { let p = &mut at[*a as usize]; lines[*p as usize] = k as u32; *p += 1; } } }
        let queue: Vec<u32> = (0..code.len() as u32).filter(|k| { let i = &code[*k as usize]; i.label == NONE && i.ins.out.n > 0 }).collect();
        let mut waiting = vec![false; code.len()];
        for k in &queue { waiting[*k as usize] = true; }
        let mut me = Twos { users, lines, queue, waiting, log: vec![] };
        me.settle(x, code, &mut t);
        me.log.clear();
        (me, t)
    }
    fn wake(&mut self, r: Tok) {
        for k in self.users[r as usize]..self.users[r as usize + 1] {
            let u = self.lines[k as usize];
            if !std::mem::replace(&mut self.waiting[u as usize], true) { self.queue.push(u); }
        }
    }
    fn settle(&mut self, x: &Text, code: &[Item], t: &mut [u8]) {
        let mut k = 0;
        while k < self.queue.len() {
            let u = self.queue[k] as usize;
            k += 1;
            self.waiting[u] = false;
            let i = &code[u].ins;
            let v = if i.out.n == 1 && !x.is(i).load { x.rest(i, |k| t[i.args[k] as usize] as u32) as u8 } else { 0 };
            for r in i.out.iter() {
                let old = t[*r as usize];
                if v < old && x.words[*r as usize].fixed.is_none() { self.log.push((*r, old)); t[*r as usize] = v; self.wake(*r); }
            }
        }
        self.queue.clear();
    }
    /// These numbers from outside may be anything
    fn drop(&mut self, x: &Text, code: &[Item], t: &mut [u8], words: impl Iterator<Item = Tok>) {
        self.log.clear();
        for w in words { self.log.push((w, t[w as usize])); t[w as usize] = 0; self.wake(w); }
        self.settle(x, code, t);
    }
    fn back(&mut self, t: &mut [u8]) { for (r, v) in self.log.drain(..).rev() { t[r as usize] = v; } }
}

/// Short lists of numbers, each of them once: they are equal when their numbers are equal
#[derive(Default)]
struct Lists { all: Vec<u64>, ends: Vec<u32>, places: Vec<u32>, bits: u32 }
impl Lists {
    fn clear(&mut self) { self.all.clear(); self.ends.clear(); self.places.clear(); self.places.resize(64, NONE); self.bits = 6; }
    fn get(&self, i: u32) -> &[u64] { &self.all[if i == 0 { 0 } else { self.ends[i as usize - 1] as usize }..self.ends[i as usize] as usize] }
    fn place(&self, v: &[u64]) -> usize { let mut h = Fast(v.len() as u64); for x in v { std::hash::Hasher::write_u64(&mut h, *x); } (h.0 >> (64 - self.bits)) as usize }
    /// Its number, and whether it is a new one
    fn id(&mut self, v: &[u64]) -> (u32, bool) {
        let mut p = self.place(v);
        while self.places[p] != NONE {
            if self.get(self.places[p]) == v { return (self.places[p], false); }
            p = (p + 1) & (self.places.len() - 1);
        }
        let new = self.ends.len() as u32;
        self.places[p] = new;
        self.all.extend_from_slice(v);
        self.ends.push(self.all.len() as u32);
        if self.ends.len() * 2 > self.places.len() {
            self.bits += 1;
            self.places.clear();
            self.places.resize(1 << self.bits, NONE);
            for i in 0..=new { let mut p = self.place(self.get(i)); while self.places[p] != NONE { p = (p + 1) & (self.places.len() - 1); } self.places[p] = i; }
        }
        (new, true)
    }
}

/// Something that is not known any closer: the value of a register in front of the piece, or what an instruction makes of others
type Id = u32;
/// Multiples of such numbers (a list in `Desk::sums`; 0 is the empty one), and a constant: modulo 2^32 or 2^64
#[derive(Clone, Copy, PartialEq)]
struct Sum { of: u32, more: u64 }
/// All of these hold, or do not hold (a list in `Desk::preds`; 0 is the empty one: always)
type Pred = u32;
#[derive(Clone, Copy)]
enum Val { Unknown, Num(Sum), Pred(Pred) }
fn mask(bits: u32) -> u64 { if bits == 64 { u64::MAX } else { u32::MAX as u64 } }
impl Sum {
    fn num(v: u64) -> Sum { Sum { of: 0, more: v } }
    fn konst(&self) -> Option<u64> { (self.of == 0).then_some(self.more) }
}
/// What stands in front of the numbers in the list of an `Id`: how it was made
mod made { pub const INSIDE: u64 = 0; pub const NUMBER: u64 = 1; pub const ALL: u64 = 2; pub const WIDE: u64 = 3; pub const SIGNED: u64 = 4; pub const PRED: u64 = 5; pub const NEW: u64 = 6; pub const OP: u64 = 7; }

/// What is known of a register at this place of the piece. `turn` says for which piece that is, so nothing has to be cleaned up
#[derive(Clone, Copy)]
struct Reg {
    turn: u32,
    /// Grows when it is set: what was noted about an older value counts no longer
    version: u32,
    now: Val,
    /// It is a copy of this one, which had that version
    copy: (Tok, u32),
    /// This constant stands there; or it stands there unless these conditions hold, then something was read
    filled: Tok,
    kept: (Pred, Tok),
}
const FRESH: Reg = Reg { turn: 0, version: 0, now: Val::Unknown, copy: (NONE, 0), filled: NONE, kept: (0, NONE) };

/// An instruction that reads or writes: which one, who may go together with it, the address, and whether all but its constant part is a multiple of 16 (8)
#[derive(Clone, Copy)]
struct Move {
    at: u32,
    /// Number of the part between two walls, and the condition. NONE: alone in any case
    part: u32,
    when: Pred,
    op: u32,
    sum: Sum,
    even: u32,
}
/// What `order` knows of a register
#[derive(Clone, Copy)]
struct Last { turn: u32, writer: u32, first: u32, last: u32 }
/// Memory that was touched
struct Touch { sum: Sum, size: i64, space: u8, store: bool, nc: bool, me: u32 }

/// The place where a piece is looked at. It stays there for the next one, so that small pieces need no new memory
#[derive(Default)]
struct Desk {
    turn: u32,
    regs: Vec<Reg>,
    made: Lists,
    /// How many twos are in every Id, and the sum that is only this one
    has: Vec<u8>,
    single: Vec<u32>,
    sums: Lists,
    /// How many twos are in a sum without its constant, and the registers (32, 64 bits) that have it as address: name, version, constant
    low: Vec<u8>,
    holds: Vec<[(Tok, u32, u64); 2]>,
    preds: Lists,
    key: Vec<u64>,
    list: Vec<u64>,
    seen: Vec<u32>,
    /// The registers in front of the piece whose twos counted: with the same twos in them the piece looks the same
    asks: Vec<Tok>,
    /// The instructions of the piece, with what has become clear about them, and those that become one
    code: Vec<Ins>,
    moves: Vec<Move>,
    groups: Vec<List>,
    order: Vec<u32>,
    last: Vec<Last>,
}
impl Desk {
    fn reg(&mut self, t: Tok) -> &mut Reg {
        let r = &mut self.regs[t as usize];
        if r.turn != self.turn { *r = Reg { turn: self.turn, ..FRESH }; }
        r
    }
    fn id(&mut self, key: &[u64], has: u32) -> Id {
        let (i, new) = self.made.id(key);
        if new { self.has.push(has as u8); self.single.push(NONE); }
        i
    }
    fn sum(&mut self, v: &[u64]) -> u32 {
        let (i, new) = self.sums.id(v);
        if new {
            self.low.push(v.chunks(2).map(|x| (self.has[x[0] as usize] as u32 + x[1].trailing_zeros()).min(64)).min().unwrap_or(64) as u8);
            self.holds.push([(NONE, 0, 0); 2]);
        }
        i
    }
    fn atom(&mut self, i: Id) -> Sum {
        if self.single[i as usize] == NONE { self.single[i as usize] = self.sum(&[i as u64, 1]); }
        Sum { of: self.single[i as usize], more: 0 }
    }
    /// x + y * k
    fn plus(&mut self, x: Sum, y: Sum, k: u64, bits: u32) -> Sum {
        let m = mask(bits);
        let more = x.more.wrapping_add(y.more.wrapping_mul(k)) & m;
        if y.of == 0 { return Sum { of: x.of, more }; }
        let mut l = std::mem::take(&mut self.list);
        l.clear();
        let (mut a, b) = (self.sums.get(x.of).chunks(2).peekable(), self.sums.get(y.of).chunks(2));
        for q in b {
            while let Some(p) = a.next_if(|p| p[0] < q[0]) { l.extend_from_slice(p); }
            let old = a.next_if(|p| p[0] == q[0]).map_or(0, |p| p[1]);
            let c = old.wrapping_add(q[1].wrapping_mul(k)) & m;
            if c != 0 { l.extend_from_slice(&[q[0], c]); }
        }
        for p in a { l.extend_from_slice(p); }
        let of = self.sum(&l);
        self.list = l;
        Sum { of, more }
    }
    fn times(&mut self, x: Sum, k: u64, bits: u32) -> Sum { self.plus(Sum::num(0), x, k, bits) }
    fn even_of(&self, s: Sum) -> u32 { self.even_names(s).min(if s.more == 0 { 64 } else { s.more.trailing_zeros() }) }
    fn even_names(&self, s: Sum) -> u32 { self.low[s.of as usize] as u32 }
    fn val(&mut self, x: &Text, t: &[u8], a: Tok, bits: u32) -> Sum {
        let w = &x.words[a as usize];
        if let Some(v) = w.num { return Sum::num(v & mask(bits)); }
        let i = match self.reg(a).now {
            Val::Num(s) => return s,
            Val::Pred(_) => self.id(&[made::NUMBER, a as u64], 0),
            Val::Unknown => {
                // (names that `flatten` made have no twos yet)
                let has = if w.shared { 4 } else { t.get(a as usize).copied().unwrap_or(64) as u32 };
                let n = self.has.len();
                let i = self.id(&[made::INSIDE, a as u64], has);
                if self.has.len() > n && !w.shared { self.asks.push(a); }
                i
            }
        };
        self.atom(i)
    }
    fn single(&mut self, i: Id, so: bool) -> Pred { self.preds.id(&[(i as u64) << 1 | so as u64]).0 }
    fn pred(&mut self, a: Tok) -> Pred {
        if let Val::Pred(p) = self.reg(a).now { return p; }
        let i = self.id(&[made::INSIDE, a as u64], 0);
        self.single(i, true)
    }
    fn not(&mut self, p: Pred) -> Pred {
        if let [a] = *self.preds.get(p) { return self.preds.id(&[a ^ 1]).0; }
        let i = self.id(&[made::ALL, p as u64], 0);
        self.single(i, false)
    }
    fn guard(&mut self, i: &Ins) -> Pred {
        if i.guard == NONE { return 0; }
        let p = self.pred(i.guard);
        if i.not { self.not(p) } else { p }
    }
    /// 32 bits become 64. When everything but the constant is a multiple of 4, then x + 3 does not begin again at 0: the 3 stays outside
    fn wide(&mut self, s: Sum, signed: bool) -> Sum {
        if let Some(v) = s.konst() { return Sum::num(if signed { v as u32 as i32 as i64 as u64 } else { v }); }
        let k = self.even_names(s).min(16);
        let low = s.more & ((1 << k) - 1);
        let high = Sum { of: s.of, more: s.more - low };
        let has = self.even_of(high);
        let i = self.id(&[if signed { made::SIGNED } else { made::WIDE }, high.of as u64, high.more], has);
        Sum { more: low, ..self.atom(i) }
    }
    /// The instruction happens: what are its results?
    fn step(&mut self, x: &Text, t: &[u8], i: &Ins) {
        if i.out.is_empty() { return; }
        let o = x.is(i);
        let guard = self.guard(i);
        let v = if o.load || o.wall || i.out.n != 1 || i.args.iter().any(|a| x.words[*a as usize].brace) { None } else { Some(self.result(x, t, i)) };
        for r in i.out.iter() {
            let r = self.reg(*r);
            // (copies of it, and what is noted about it as an address, end with its version)
            r.version += 1;
            r.copy.0 = NONE;
            r.kept.1 = NONE;
            let filled = std::mem::replace(&mut r.filled, NONE);
            if o.load && i.guard != NONE { r.kept = (guard, filled); }
        }
        if o.mov && i.guard == NONE && i.out.n == 1 && i.args.n == 1 {
            let (a, w) = (i.args[0], &x.words[i.args[0] as usize]);
            if w.percent && !w.dot { if a != i.out[0] { let v = self.reg(a).version; self.reg(i.out[0]).copy = (a, v); } } else if !w.brace && !w.percent { self.reg(i.out[0]).filled = a; }
        }
        for r in i.out.iter() {
            let new = match v {
                Some(v) if i.guard == NONE => v,
                _ => {
                    let n = self.has.len() as u64;
                    let id = self.id(&[made::NEW, n], 0);
                    if x.words[*r as usize].pred { Val::Pred(self.single(id, true)) } else { Val::Num(self.atom(id)) }
                }
            };
            self.reg(*r).now = new;
        }
    }
    fn result(&mut self, x: &Text, t: &[u8], i: &Ins) -> Val {
        let (o, a) = (x.is(i), i.args);
        let does = if o.takes.1 == 255 || o.takes.1 == a.n { o.does } else { Does::Other };
        let mut key = std::mem::take(&mut self.key);
        key.clear();
        key.extend([made::OP, i.op as u64]);
        let v = 'v: {
            if o.cond {
                break 'v Val::Pred(match does {
                    Does::Copy => self.pred(a[0]),
                    Does::Not => { let p = self.pred(a[0]); self.not(p) }
                    Does::And => {
                        let (p, q) = (self.pred(a[0]), self.pred(a[1]));
                        key.clear();
                        key.extend_from_slice(self.preds.get(p));
                        key.extend_from_slice(self.preds.get(q));
                        key.sort_unstable();
                        key.dedup();
                        self.preds.id(&key).0
                    }
                    _ => { for x in a.iter() { let p = self.pred(*x); key.push(p as u64); } let i = self.id(&key, 0); self.single(i, true) }
                });
            }
            if does == Does::Compare {
                if o.whole && a.n == 2 {
                    let (mut p, mut q) = (self.val(x, t, a[0], o.bits), self.val(x, t, a[1], o.bits));
                    // x + 3 < n is x < n when both are multiples of four
                    match o.way {
                        Way::Less if self.even_of(q) >= 2 && self.even_names(p) >= 2 => p.more &= !3,
                        Way::More if self.even_of(p) >= 2 && self.even_names(q) >= 2 => q.more &= !3,
                        _ => {}
                    }
                    if let (Way::Equal | Way::Unequal, Some(p), Some(q)) = (o.way, p.konst(), q.konst()) { if (p == q) == (o.way == Way::Equal) { break 'v Val::Pred(0); } }
                    key.extend([p.of as u64, p.more, q.of as u64, q.more]);
                } else {
                    for y in a.iter() { let s = self.val(x, t, *y, o.bits); key.extend([s.of as u64, s.more]); }
                }
                let i = self.id(&key, 0);
                break 'v Val::Pred(self.single(i, true));
            }
            match does {
                Does::Copy => break 'v Val::Num(self.val(x, t, a[0], o.bits)),
                Does::Add | Does::Sub => { let (p, q) = (self.val(x, t, a[0], o.bits), self.val(x, t, a[1], o.bits)); break 'v Val::Num(self.plus(p, q, if does == Does::Add { 1 } else { u64::MAX }, o.bits)); }
                Does::Shift => if let Some(k @ 0..=31) = x.words[a[1] as usize].num { let p = self.val(x, t, a[0], o.bits); break 'v Val::Num(self.times(p, 1 << k, o.bits)); },
                Does::Mul => {
                    let (p, q) = (self.val(x, t, a[0], o.bits), self.val(x, t, a[1], o.bits));
                    if let Some(k) = q.konst() { break 'v Val::Num(self.times(p, k, o.bits)); }
                    if let Some(k) = p.konst() { break 'v Val::Num(self.times(q, k, o.bits)); }
                    let has = (self.even_of(p) + self.even_of(q)).min(64);
                    // a * b is b * a
                    let (p, q) = if (p.of, p.more) <= (q.of, q.more) { (p, q) } else { (q, p) };
                    key.extend([p.of as u64, p.more, q.of as u64, q.more]);
                    let i = self.id(&key, has);
                    break 'v Val::Num(self.atom(i));
                }
                Does::Wide => {
                    let (p, q) = (self.val(x, t, a[0], 32), self.val(x, t, a[1], 32));
                    if let Some(k) = q.konst() { let k = if o.signed { k as u32 as i32 as i64 as u64 } else { k }; let w = self.wide(p, o.signed); break 'v Val::Num(self.times(w, k, 64)); }
                }
                Does::Widen => { let p = self.val(x, t, a[0], 32); break 'v Val::Num(self.wide(p, o.signed)); }
                _ => {}
            }
            // the same calculation with the same numbers is the same number
            let mut v = [Sum::num(0); 4];
            for (k, y) in a.iter().enumerate() {
                v[k] = if x.words[*y as usize].pred { let p = self.pred(*y); let i = self.id(&[made::PRED, p as u64], 0); self.atom(i) } else { self.val(x, t, *y, o.bits) };
                key.extend([v[k].of as u64, v[k].more]);
            }
            let has = x.rest(i, |k| self.even_of(v[k]));
            let i = self.id(&key, has);
            Val::Num(self.atom(i))
        };
        self.key = key;
        v
    }

    // ---------------------------------------------------------------- a piece without jumps

    /// Which instructions of the piece become one? The answer stands in `code`, `groups` and `order`; how many instructions that saves comes back
    fn look(&mut self, x: &Text, piece: &[Item], t: &[u8]) -> usize {
        self.code.clear();
        self.moves.clear();
        self.groups.clear();
        self.asks.clear();
        self.turn += 1;
        // two of a kind are needed: most pieces have nothing of that sort
        self.seen.resize(x.ops.len(), 0);
        let mut two = false;
        for (at, i) in piece.iter().enumerate() {
            if i.ins.mem == NONE || x.is(&i.ins).wall { continue; }
            two |= std::mem::replace(&mut self.seen[i.ins.op as usize], self.turn) == self.turn;
            self.moves.push(Move { at: at as u32, part: NONE, when: 0, op: i.ins.op, sum: Sum::num(0), even: 0 });
        }
        if !two { return 0; }
        self.moves.clear();
        self.regs.resize(x.words.len(), FRESH);
        self.made.clear();
        self.has.clear();
        self.single.clear();
        self.sums.clear();
        self.low.clear();
        self.holds.clear();
        self.preds.clear();
        self.sum(&[]);
        self.preds.id(&[]);
        let mut part = 0;
        for i in piece {
            let mut i = i.ins;
            // a copy is as good as what it was made from, which has one value only
            let mut other = |r: &mut Tok| { let (s, v) = self.reg(*r).copy; if s != NONE && self.reg(s).version == v { *r = s } };
            if i.guard != NONE { other(&mut i.guard) }
            if i.mem != NONE { other(&mut i.mem) }
            for a in &mut i.args.v[..i.args.n as usize] { if x.words[*a as usize].percent { other(a) } }
            // `p ? x : 0`, where x was read when p holds and is 0 otherwise
            if x.is(&i).selp && i.guard == NONE {
                let p = self.pred(i.args[2]);
                let (g, c) = self.reg(i.args[0]).kept;
                if c != NONE && c == i.args[1] && self.preds.get(p).iter().all(|x| self.preds.get(g).contains(x)) { i.op = x.is(&i).plain; i.args = List::one(i.args[0]); }
            }
            let o = x.is(&i);
            if o.wall { part += 1; }
            if i.mem != NONE && !o.wall {
                let (r, w) = (i.mem, &x.words[i.mem as usize]);
                let base = self.val(x, t, r, if w.long { 64 } else { 32 });
                let sum = Sum { of: base.of, more: base.more.wrapping_add(i.far as u64) & mask(if w.long { 64 } else { 32 }) };
                // another register has this address already, but for a constant
                if w.percent {
                    let (q, v, c) = self.holds[sum.of as usize][w.long as usize];
                    if q != NONE && self.reg(q).version == v {
                        if q != r {
                            let far = sum.more.wrapping_sub(c);
                            let far = if w.long { far as i64 } else { far as u32 as i32 as i64 };
                            if far.abs() < 1 << 20 { (i.mem, i.far) = (q, far); }
                        }
                    } else { let v = self.reg(r).version; self.holds[sum.of as usize][w.long as usize] = (r, v, base.more); }
                }
                let when = self.guard(&i);
                self.moves.push(Move { at: self.code.len() as u32, part: if o.one { part } else { NONE }, when, op: i.op, sum, even: self.even_names(sum) });
            }
            self.step(x, t, &i);
            self.code.push(i);
        }
        self.together(x);
        while !self.groups.is_empty() { match self.order(x) { Ok(()) => break, Err(bad) => { self.groups.remove(bad); } } }
        self.groups.iter().map(|g| g.n as usize - 1).sum()
    }
    /// Neighbours of the same kind, under the same condition, become groups
    fn together(&mut self, x: &Text) {
        let who = |m: &Move| (m.part, m.op, m.when, m.sum.of);
        let mut v: Vec<Move> = self.moves.iter().filter(|m| m.part != NONE).copied().collect();
        v.sort_unstable_by_key(|m| (who(m), m.sum.more, m.at));
        let mut used: Vec<bool> = vec![];
        for all in v.chunk_by_mut(|a, b| who(a) == who(b)) {
            let o = &x.ops[all[0].op as usize];
            // the first one for every place. Two that write to one place: their order counts
            let mut n = 1;
            for k in 1..all.len() { if all[k].sum.more != all[n - 1].sum.more { all[n] = all[k]; n += 1; } }
            if n < 2 || o.store && n < all.len() { continue; }
            let at = &all[..n];
            used.clear();
            used.resize(n, false);
            for n in if o.width == 4 { &[4u64, 2][..] } else { &[2] } {
                let bytes = n * o.width;
                if (1u64 << at[0].even.min(16)) < bytes { continue; }
                for k in 0..at.len() {
                    if at[k].sum.more % bytes != 0 { continue; }
                    // (between two neighbours there may be a place that is no multiple of the size)
                    let (mut g, mut p, mut places) = (List::EMPTY, k, [0; 4]);
                    for j in 0..*n {
                        let want = at[k].sum.more + j * o.width;
                        while p < at.len() && at[p].sum.more < want { p += 1; }
                        if p == at.len() || at[p].sum.more != want || used[p] { break; }
                        places[j as usize] = p;
                        g.push(at[p].at);
                    }
                    if g.n as u64 != *n { continue; }
                    if !o.store && (1..g.len()).any(|a| (0..a).any(|b| self.code[g[a] as usize].out[0] == self.code[g[b] as usize].out[0])) { continue; }
                    for p in &places[..*n as usize] { used[*p] = true; }
                    self.groups.push(g);
                }
            }
        }
        // (an instruction is in one group only)
        self.groups.sort_unstable_by_key(|g| g[0]);
    }
    /// The text in an order in which everything comes after what it needs. Or the number of a group that cannot be one instruction
    fn order(&mut self, x: &Text) -> Result<(), usize> {
        let n = self.code.len();
        // the number of the instruction that stands for all of a group
        let mut me: Vec<u32> = (0..n as u32).collect();
        let mut group = vec![NONE; n];
        let mut silent = vec![false; n];
        for (k, g) in self.groups.iter().enumerate() {
            // what is read is asked for early, what is written waits until all of it is there
            let one = if x.is(&self.code[g[0] as usize]).store { *g.iter().max().unwrap() } else { *g.iter().min().unwrap() };
            // the first one of a group has the address and the condition for all
            for a in g.iter() { me[*a as usize] = one; silent[*a as usize] = *a != g[0]; }
            group[one as usize] = k as u32;
        }
        self.turn += 1;
        let turn = self.turn;
        self.last.resize(x.words.len(), Last { turn: 0, writer: NONE, first: NONE, last: NONE });
        // who needs whom, in the order in which that is found; who reads a register: number, the next one
        let (mut needs, mut readers): (Vec<(u32, u32)>, Vec<(u32, u32)>) = (Vec::with_capacity(4 * n), Vec::with_capacity(3 * n));
        let (mut memory, mut stores, mut moves, mut wall): (Vec<Touch>, Vec<u32>, _, u32) = (vec![], vec![], self.moves.iter().peekable(), NONE);
        let last = &mut self.last;
        fn of(last: &mut [Last], r: Tok, turn: u32) -> &mut Last { let l = &mut last[r as usize]; if l.turn != turn { *l = Last { turn, writer: NONE, first: NONE, last: NONE }; } l }
        for (k, i) in self.code.iter().enumerate() {
            let (m, o) = (me[k], x.is(i));
            let mut need = |w: u32| if w != m && w != NONE { needs.push((m, w)); };
            let mut read = |r: Tok| {
                let l = of(last, r, turn);
                need(l.writer);
                let new = readers.len() as u32;
                readers.push((m, NONE));
                if l.first == NONE { l.first = new } else { readers[l.last as usize].1 = new }
                l.last = new;
            };
            if silent[k] {
                if i.guard != NONE { i.out.iter().for_each(|r| read(*r)); }
                if o.store { i.args.iter().for_each(|a| x.regs(*a, &mut read)); }
            } else {
                x.reads(i, &mut read);
            }
            for r in i.out.iter() {
                let l = of(last, *r, turn);
                let mut p = std::mem::replace(&mut l.first, NONE);
                while p != NONE { let (w, next) = readers[p as usize]; need(w); p = next; }
                need(std::mem::replace(&mut l.writer, m));
            }
            if let Some(v) = moves.next_if(|v| v.at as usize == k) {
                let new = Touch { sum: v.sum, size: o.width as i64, space: o.space, store: o.store, nc: o.nc, me: m };
                let mut meet = |p: &Touch| {
                    if p.space != new.space || p.nc { return; }
                    let d = new.sum.more.wrapping_sub(p.sum.more) as i64;
                    let d = if new.space == 0 { d } else { d as i32 as i64 };
                    if !(p.sum.of == new.sum.of && (d >= p.size || -d >= new.size)) { need(p.me); }
                };
                // two that read do not mind each other
                if !new.nc { if new.store { memory.iter().for_each(&mut meet); } else { stores.iter().for_each(|p| meet(&memory[*p as usize])); } }
                if new.store { stores.push(memory.len() as u32); }
                memory.push(new);
                need(wall);
            }
            if o.wall {
                memory.drain(..).for_each(|p| need(p.me));
                stores.clear();
                need(wall);
                wall = m;
            }
        }
        // the same sorted by who needs: from, to for each of them, in the order from above
        let mut start = vec![0u32; n + 1];
        for (m, _) in &needs { start[*m as usize + 1] += 1; }
        for k in 0..n { start[k + 1] += start[k]; }
        let (mut before, mut at) = (vec![0u32; needs.len()], start.clone());
        for (m, w) in &needs { let p = &mut at[*m as usize]; before[*p as usize] = *w; *p += 1; }
        let mut state = vec![0u8; n];
        let mut stack: Vec<(u32, u32)> = vec![];
        self.order.clear();
        for k in 0..n {
            if me[k] as usize != k || state[k] == 2 { continue; }
            // everything that k needs, then k
            stack.push((k as u32, start[k]));
            state[k] = 1;
            while let Some(top) = stack.last_mut() {
                let y = top.0 as usize;
                if top.1 < start[y + 1] {
                    let z = before[top.1 as usize] as usize;
                    top.1 += 1;
                    match state[z] {
                        0 => { state[z] = 1; before[start[z] as usize..start[z + 1] as usize].sort_unstable(); stack.push((z as u32, start[z])); }
                        1 => {
                            // a circle: one of the groups in it cannot be
                            let from = stack.iter().position(|s| s.0 as usize == z).unwrap();
                            return Err(stack[from..].iter().map(|s| group[s.0 as usize]).find(|g| *g != NONE).expect("a group in a circle") as usize);
                        }
                        _ => {}
                    }
                    continue;
                }
                state[y] = 2;
                self.order.push(y as u32);
                stack.pop();
            }
        }
        // from now on: the number of the group, or that of the instruction behind all of them
        for y in &mut self.order { let g = group[*y as usize]; *y = if g != NONE { g } else { *y + self.groups.len() as u32 }; }
        Ok(())
    }
    /// The piece in this order, without what nobody reads. `after`: what is read behind the piece, a bit for every string. `fours`: gets the new names that are in it
    fn text(&self, x: &Text, after: &[u64], o: &mut String, fours: &mut Vec<Tok>) {
        let mut live = vec![0u64; x.words.len().div_ceil(64)];
        live[..after.len()].copy_from_slice(after);
        let mut out: Vec<Ins> = Vec::with_capacity(self.order.len());
        for y in self.order.iter().rev() {
            let y = *y as usize;
            let i = if y < self.groups.len() { self.joined(x, &self.groups[y]) } else { self.code[y - self.groups.len()] };
            if !i.out.is_empty() && !x.is(&i).wall && !i.out.iter().any(|r| has(&live, *r)) { continue; }
            if i.guard == NONE { for r in i.out.iter() { live[*r as usize / 64] &= !(1 << (r % 64)); } }
            x.reads(&i, &mut |r| { live[r as usize / 64] |= 1 << (r % 64); if x.words[r as usize].four { fours.push(r); } });
            fours.extend(i.out.iter().filter(|r| x.words[**r as usize].four));
            out.push(i);
        }
        for i in out.iter().rev() { x.write(i, o); }
    }
    fn joined(&self, x: &Text, g: &List) -> Ins {
        let mut i = self.code[g[0] as usize];
        i.op = if g.n == 2 { x.is(&i).two } else { x.is(&i).four };
        for k in 1..g.len() {
            let j = &self.code[g[k] as usize];
            for r in j.out.iter() { i.out.push(*r); }
            for r in j.args.iter() { i.args.push(*r); }
        }
        i
    }
}
fn has(set: &[u64], r: Tok) -> bool { set.get(r as usize / 64).is_some_and(|x| x >> (r % 64) & 1 == 1) }

// ---------------------------------------------------------------- short ifs

/// The registers that somebody still reads, in front of every label and every line that ends a piece without jumps: a bit for every string
struct Alive { row: Vec<u32>, bits: Vec<u64>, wide: usize }
impl Alive {
    fn new(x: &Text, code: &[Item], place: &[u32]) -> Alive {
        let wide = x.words.len().div_ceil(64);
        let mut row = vec![NONE; code.len()];
        let mut n = 0;
        for (k, i) in code.iter().enumerate() { if i.edge { row[k] = n; n += 1; } }
        let mut me = Alive { row, bits: vec![0; n as usize * wide], wide };
        let mut now = vec![0u64; wide];
        loop {
            let mut again = false;
            now.fill(0);
            for (k, i) in code.iter().enumerate().rev() {
                if i.label == NONE {
                    let (i, o) = (&i.ins, x.is(&i.ins));
                    if o.bra {
                        if i.guard == NONE { now.fill(0); }
                        for (a, b) in now.iter_mut().zip(place.get(i.args[0] as usize).map_or(&[][..], |p| me.at(*p as usize))) { *a |= b; }
                    }
                    if o.ret { now.fill(0); }
                    if i.guard == NONE { for r in i.out.iter() { now[*r as usize / 64] &= !(1 << (r % 64)); } }
                    x.reads(i, &mut |r| now[r as usize / 64] |= 1 << (r % 64));
                }
                if i.edge {
                    let p = me.row[k] as usize * wide;
                    let old = &mut me.bits[p..p + wide];
                    if *old != now { old.copy_from_slice(&now); again = true; }
                }
            }
            if !again { return me; }
        }
    }
    /// Nothing for lines that end no piece, and behind the last one
    fn at(&self, line: usize) -> &[u64] { match self.row.get(line) { Some(&r) if r != NONE => &self.bits[r as usize * self.wide..][..self.wide], _ => &[] } }
}
/// The text without short ifs, and the ifs that every instruction was in: line of the label, the next one of them
#[derive(Default)]
struct Flat { code: Vec<Item>, ifs: Vec<(u32, u32)>, body: Vec<Item> }
impl Flat {
    /// Short ifs without `else` become conditions of their instructions. `not`: labels at the end of those that stay. `uses`: how many jumps go to a label
    fn make(&mut self, x: &mut Text, code: &[Item], alive: &Alive, place: &[u32], uses: &[u32], not: &[bool]) {
        let mut more = 0;
        self.ifs.clear();
        let (out, body, ifs) = (&mut self.code, &mut self.body, &mut self.ifs);
        out.clear();
        out.reserve(code.len());
        for i in code {
            let l = i.label;
            if l == NONE || uses[l as usize] != 1 || not[l as usize] { out.push(*i); continue; }
            // the jump to this label, with nothing but calculations and copies in between
            let Some(from) = out.iter().rposition(|x| x.edge) else { out.push(*i); continue };
            let jump = out[from].ins;
            if out[from].label != NONE || !x.is(&jump).bra || jump.args[0] != l { out.push(*i); continue; }
            if jump.guard == NONE {
                // a jump to the next line
                if from + 1 == out.len() { out.pop(); } else { out.push(*i); }
                continue;
            }
            let (no, p) = (jump.not, jump.guard);
            let (mut moves, mut fine, mut own) = (0, true, false);
            for y in &out[from + 1..] { fine &= !x.is(&y.ins).wall; moves += (y.ins.mem != NONE) as usize; own |= y.ins.out.contains(&p); }
            let n = out.len() - from - 1;
            if !fine || moves > 64 || n > if moves == 0 { 12 } else { 1500 } { out.push(*i); continue; }
            body.clear();
            body.extend_from_slice(&out[from + 1..]);
            out.truncate(from);
            let mut name = |x: &mut Text| { more += 1; x.four(more) };
            let calc = |x: &mut Text, op: &str, q: Tok, args: &[Tok], line: u32| { let mut a = List::EMPTY; for y in args { a.push(*y); } Item { ins: Ins { op: x.op(op), out: List::one(q), args: a, ..Ins::EMPTY }, label: NONE, line, of: NONE, edge: false } };
            let mut guard = (!no, p);
            if own {
                let q = name(x);
                out.push(calc(x, "mov.pred", q, &[p], i.line));
                guard.1 = q;
            }
            let live = alive.at(place[l as usize] as usize);
            for y in body.iter() {
                let mut y = *y;
                if y.ins.mem == NONE && !y.ins.out.iter().any(|r| has(live, *r)) { out.push(y); continue; }
                ifs.push((i.line, y.of));
                y.of = ifs.len() as u32 - 1;
                if y.ins.guard == NONE {
                    (y.ins.not, y.ins.guard) = guard;
                    y.ins.soft = y.ins.mem == NONE;
                } else {
                    // both conditions
                    let mut plain = |x: &mut Text, g: (bool, Tok), out: &mut Vec<Item>| if g.0 { let q = name(x); out.push(calc(x, "not.pred", q, &[g.1], y.line)); q } else { g.1 };
                    let (a, b) = (plain(x, guard, out), plain(x, (y.ins.not, y.ins.guard), out));
                    let q = name(x);
                    out.push(calc(x, "and.pred", q, &[a, b], y.line));
                    (y.ins.not, y.ins.guard) = (false, q);
                    y.ins.soft = false;
                }
                out.push(y);
            }
        }
    }
    /// `if t < 104: a = ...` and later `if t < 104: use(a)`: the condition is the same every time, so a thread for which it does not hold never looks at `a`, and may set it, too.
    fn soften(&mut self, x: &Text) {
        let code = &mut self.code;
        if !code.iter().any(|i| i.ins.soft) { return; }
        let mut s = Same { x, code: &code[..], defs: vec![(0, 0); x.words.len()], known: vec![Known::No(-1); x.words.len()], lists: Lists::default() };
        s.lists.clear();
        for (k, i) in code.iter().enumerate() { for r in i.ins.out.iter() { let d = &mut s.defs[*r as usize]; if d.0 == 0 { d.1 = k as u32; } d.0 += 1; } }
        // the condition of every line as a number; 0: none, or nobody knows
        let show: Vec<u64> = code.iter().map(|i| if i.ins.guard == NONE { 0 } else { s.same(i.ins.guard, 12).map_or(0, |(e, _)| (e + 1) << 1 | i.ins.not as u64) }).collect();
        // the conditions under which a register is read; 0: another one, or none
        const NOBODY: u64 = u64::MAX;
        let mut read = vec![NOBODY; x.words.len()];
        for (i, g) in code.iter().zip(&show) {
            if i.label != NONE { continue; }
            x.reads(&i.ins, &mut |r| { let y = &mut read[r as usize]; if *y == NOBODY { *y = *g } else if *y != *g { *y = 0 } });
            if i.ins.guard != NONE { read[i.ins.guard as usize] = 0; }
        }
        for (i, g) in code.iter_mut().zip(&show) {
            if i.ins.soft && *g != 0 && i.ins.out.iter().all(|r| read[*r as usize] == *g) { i.ins.guard = NONE; i.ins.not = false; }
        }
    }
}
/// What a register is calculated from: its number, and how many instructions stand one behind the other. Or: not with so many
#[derive(Clone, Copy)]
enum Known { Yes(u64, i32), No(i32) }
struct Same<'a> { x: &'a Text<'a>, code: &'a [Item], defs: Vec<(u32, u32)>, known: Vec<Known>, lists: Lists }
impl Same<'_> {
    /// Two registers with the same number always have the same value. `deep`: so many instructions may still follow
    fn same(&mut self, r: Tok, deep: i32) -> Option<(u64, i32)> {
        let w = &self.x.words[r as usize];
        // (a name is its own number; those of calculations are odd)
        let plain = Some(((r as u64) << 1, -1));
        if !w.percent { return plain; }
        let (n, at) = self.defs[r as usize];
        if n == 0 { return if w.steady { plain } else { None }; }
        match self.known[r as usize] { Known::Yes(e, d) => return (d <= deep).then_some((e, d)), Known::No(d) if deep <= d => return None, _ => {} }
        let i = self.code[at as usize].ins;
        let o = self.x.is(&i);
        if n > 1 || i.guard != NONE || i.mem != NONE || o.wall || i.args.iter().any(|a| self.x.words[*a as usize].brace) { self.known[r as usize] = Known::No(i32::MAX); return None; }
        let (mut key, mut d) = ([i.op as u64, 0, 0, 0, 0], 0);
        for (k, a) in i.args.iter().enumerate() {
            let Some((e, far)) = self.same(*a, deep - 1) else { self.known[r as usize] = Known::No(deep); return None };
            key[k + 1] = e;
            d = d.max(far + 1);
        }
        let e = if o.mov { key[1] } else { (self.lists.id(&key[..=i.args.len()]).0 as u64) << 1 | 1 };
        self.known[r as usize] = Known::Yes(e, d);
        Some((e, d))
    }
}

// ---------------------------------------------------------------- the whole text

/// Pieces without jumps: from, to
fn pieces(code: &[Item]) -> Vec<(usize, usize)> {
    let (mut out, mut from) = (vec![], None);
    for (k, i) in code.iter().enumerate() {
        if i.edge { if let Some(f) = from.take() { out.push((f, k)); } } else if from.is_none() { from = Some(k); }
    }
    if let Some(f) = from { out.push((f, code.len())); }
    out
}

/// All of this is switched off, with what helps it in ptx.rs, glsl.rs and team.rs
pub fn off() -> bool {
    static OFF: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *OFF.get_or_init(|| std::env::var("CYPRA_PTX_FOURS").is_ok_and(|v| v == "off"))
}
/// `body`: the instructions of a program for the card. `head`: what stands in front of it
pub fn write(head: &str, body: &str) -> String {
    if off() { return body.to_string(); }
    // the same text comes twice when long and short rows make no difference
    thread_local! { static LAST: std::cell::RefCell<Vec<(u64, String, String)>> = const { std::cell::RefCell::new(vec![]) } }
    let mut h = Fast::default();
    std::hash::Hasher::write(&mut h, head.as_bytes());
    let key = h.0;
    if let Some(r) = LAST.with(|l| l.borrow().iter().find(|x| x.0 == key && x.1 == body).map(|x| x.2.clone())) { return r; }
    let r = better(head, body).unwrap_or_else(|| body.to_string());
    LAST.with(|l| { let mut l = l.borrow_mut(); if l.len() >= 4 { l.remove(0); } l.push((key, body.to_string(), r.clone())); });
    r
}
/// Tables that grow with the text. They stay for the next one: new memory has to be fetched and cleaned page by page, and that took as long as the work in it
#[derive(Default)]
struct Room { code: Vec<Item>, flat: Flat, desk: Desk }
fn better(head: &str, body: &str) -> Option<String> {
    thread_local! { static ROOM: std::cell::Cell<Option<Box<Room>>> = const { std::cell::Cell::new(None) }; }
    if body.matches("  ld.").take(2).count() + body.matches(" ld.").take(2).count() + body.matches("st.").take(2).count() < 2 { return None; }
    let mut room = ROOM.take().unwrap_or_default();
    let r = inside(&mut room, head, body);
    ROOM.set(Some(room));
    r
}
/// A piece of the flat text: from, to, how many instructions can be saved, and the registers whose twos counted for that
struct Part { from: usize, to: usize, best: usize, asks: Vec<Tok> }
fn inside(room: &mut Room, head: &str, body: &str) -> Option<String> {
    let Room { code, flat, desk } = room;
    let lines: Vec<&str> = body.lines().collect();
    // memory that a block shares begins at a multiple of 16
    let shared = head.lines().filter_map(|l| l.strip_prefix(".shared .align 16 .b8 ")?.split('[').next()).collect();
    let mut x = Text { words: Vec::with_capacity(lines.len()), by: HashMap::with_capacity_and_hasher(lines.len(), By::default()), inner: vec![], ops: vec![], op_by: HashMap::default(), shared, fours: vec![] };
    code.clear();
    for (n, l) in lines.iter().enumerate() {
        let (ins, label) = match l.strip_suffix(':') { Some(l) => (Ins::EMPTY, x.word(l)), None => (x.ins(l)?, NONE) };
        code.push(Item { ins, label, line: n as u32, of: NONE, edge: label != NONE || x.is(&ins).edge });
    }
    let code = &code[..];
    // where a label is, how many jumps go there, and which ifs stay
    let (mut place, mut uses, mut not) = (vec![NONE; x.words.len()], vec![0u32; x.words.len()], vec![false; x.words.len()]);
    for (k, i) in code.iter().enumerate() { if i.label != NONE { place[i.label as usize] = k as u32; } else if x.is(&i.ins).bra { uses[i.ins.args[0] as usize] += 1; } }
    let live = Alive::new(&x, code, &place);
    // the numbers from outside that are asked about
    let mut words: Vec<Tok> = vec![];
    let mut asked_for = vec![false; x.words.len()];
    for i in code { for a in i.ins.args.iter() { if x.words[*a as usize].outside && !std::mem::replace(&mut asked_for[*a as usize], true) { words.push(*a); } } }
    let (mut twos, all) = Twos::new(&x, code, &words);
    // ifs go away where everything in them that touches memory finds its neighbours
    let (mut parts, mut grouped) = (Vec::<Part>::new(), Vec::<bool>::new());
    loop {
        flat.make(&mut x, code, &live, &place, &uses, &not);
        flat.soften(&x);
        parts.clear();
        let (mut bad, mut any) = (false, false);
        for (from, to) in pieces(&flat.code) {
            let best = desk.look(&x, &flat.code[from..to], &all);
            any |= best > 0;
            parts.push(Part { from, to, best, asks: if best > 0 { desk.asks.clone() } else { vec![] } });
            grouped.clear();
            grouped.resize(to - from, false);
            for k in desk.groups.iter().flat_map(|g| g.iter()) { grouped[*k as usize] = true; }
            for m in &desk.moves {
                if grouped[m.at as usize] { continue; }
                let mut of = flat.code[from + m.at as usize].of;
                while of != NONE { let (line, next) = flat.ifs[of as usize]; let l = code[line as usize].label as usize; bad |= !not[l]; not[l] = true; of = next; }
            }
        }
        if !any { return None; } // smaller pieces do not have more
        if !bad { break; }
    }
    let flat = &flat.code[..];
    // nothing from outside is a multiple of four
    let mut base = all.clone();
    twos.drop(&x, code, &mut base, words.iter().copied());
    // is as much saved when the twos are these? A piece is only looked at again when something that counted is not as it was. `new`: what counts then
    let enough = |desk: &mut Desk, parts: &[Part], old: &[u8], t: &[u8], new: &mut Vec<(usize, Vec<Tok>)>| {
        new.clear();
        parts.iter().enumerate().all(|(k, p)| {
            if p.best == 0 || p.asks.iter().all(|a| old.get(*a as usize) == t.get(*a as usize)) { return true; }
            let same = desk.look(&x, &flat[p.from..p.to], t) == p.best;
            new.push((k, desk.asks.clone()));
            same
        })
    };
    // only what is needed is asked
    let (mut good, mut even, mut new) = (base.clone(), vec![], vec![]);
    if !enough(desk, &parts, &all, &base, &mut new) {
        // most numbers have nothing to do with it: first all at once that no product, comparison or conversion in these pieces has
        let mut near = vec![false; x.words.len()];
        for p in parts.iter().filter(|p| p.best > 0) { for i in &flat[p.from..p.to] { if x.is(&i.ins).near { for a in i.ins.args.iter() { near[*a as usize] = true; } } } }
        good = all.clone();
        even = words.clone();
        twos.drop(&x, code, &mut good, words.iter().copied().filter(|w| !near[*w as usize]));
        if enough(desk, &parts, &all, &good, &mut new) {
            even.retain(|w| near[*w as usize]);
            for (k, a) in new.drain(..) { parts[k].asks = a; }
        } else { twos.back(&mut good); }
        for w in words.iter().filter(|w| even.contains(w)).copied().collect::<Vec<_>>() {
            let old = good.clone();
            twos.drop(&x, code, &mut good, std::iter::once(w));
            if enough(desk, &parts, &old, &good, &mut new) { even.retain(|x| *x != w); for (k, a) in new.drain(..) { parts[k].asks = a; } } else { twos.back(&mut good); }
        }
    }
    let (mut o, mut fours) = (String::with_capacity(body.len() + body.len() / 4), vec![]);
    let copy = |o: &mut String, from: usize, to: usize| for l in &lines[from..to] { o.push_str(l); o.push('\n'); };
    let (mut at, mut asked, mut label, mut old) = (0, false, 0, String::new());
    for p in &parts {
        let (from, to) = (if p.from == 0 { 0 } else { flat[p.from - 1].line as usize + 1 }, if p.to == flat.len() { code.len() } else { flat[p.to].line as usize });
        copy(&mut o, at, from);
        at = to;
        // the text as it was, with what needs no question
        old.clear();
        let (mut done, mut won, mut names) = (from, 0, vec![]);
        for (a, b) in pieces(&code[from..to]) {
            let n = desk.look(&x, &code[from + a..from + b], &base);
            if n == 0 { continue; }
            copy(&mut old, done, from + a);
            won += n;
            desk.text(&x, live.at(from + b), &mut old, &mut names);
            done = from + b;
        }
        copy(&mut old, done, to);
        fours.append(&mut names);
        if p.best <= won || p.to - p.from > 800 * (p.best - won) { o.push_str(&old); continue; }
        if desk.look(&x, &flat[p.from..p.to], &base) >= p.best { desk.text(&x, live.at(to), &mut o, &mut fours); continue; }
        asked = true;
        label += 1;
        write!(o, "  @%four bra $F{label};\n{old}  bra $E{label};\n$F{label}:\n").unwrap();
        desk.look(&x, &flat[p.from..p.to], &good);
        desk.text(&x, live.at(to), &mut o, &mut fours);
        writeln!(o, "$E{label}:").unwrap();
    }
    copy(&mut o, at, lines.len());
    let mut first = String::new();
    let mut own: Vec<&str> = fours.iter().map(|r| &*x.words[*r as usize].text).collect();
    own.sort_unstable();
    own.dedup();
    for r in own { writeln!(first, "  .reg .pred {r};").unwrap(); }
    if asked {
        let mut v: Vec<&str> = even.iter().map(|w| &*x.words[*w as usize].text).collect();
        v.sort_unstable();
        first.push_str("  .reg .pred %four;\n  .reg .b32 %fours;\n");
        writeln!(first, "  mov.b32 %fours, {};", v.first()?).unwrap();
        for w in &v[1..] { writeln!(first, "  or.b32 %fours, %fours, {w};").unwrap(); }
        first.push_str("  and.b32 %fours, %fours, 3;\n  setp.eq.u32 %four, %fours, 0;\n");
    }
    Some(first + &o)
}
