//! A loop for NVIDIA's cards without OpenGL: PTX, which the driver itself translates for the card, so that no toolkit has to be installed.
//! It is made from the text that glsl.rs writes (with `ptx` set, see there), so checks, errors and results are the same on every card. The text
//! uses a small part of GLSL: single numbers, pairs of 32 bits, buffers, short lists, functions without recursion.
//!
//! Functions are put in where they are called. Numbers that are known are calculated here, loops with few known rounds are written out, and elements
//! of constant lists become numbers. Everything else (registers, common parts, order) is the work of the driver.
use super::fours::By;
use std::fmt::Write;
use std::rc::Rc;
#[path = "ptx_rows.rs"]
mod ptx_rows;
type HashMap<K, V> = std::collections::HashMap<K, V, By>;
type HashSet<K> = std::collections::HashSet<K, By>;

/// A table that can go back to what it was at a mark. Then only what has changed has to be noted, instead of a copy of everything for a case that hardly ever comes
struct Table<K, V> { now: HashMap<K, V>, log: Vec<(K, Option<V>)>, marks: u32 }
impl<K: Copy + Eq + std::hash::Hash, V: Copy> Table<K, V> {
    fn new() -> Self { Table { now: HashMap::default(), log: vec![], marks: 0 } }
    fn get(&self, k: &K) -> Option<&V> { self.now.get(k) }
    fn insert(&mut self, k: K, v: V) { let old = self.now.insert(k, v); if self.marks > 0 { self.log.push((k, old)); } }
    fn clear(&mut self) { if self.marks > 0 { self.log.extend(self.now.drain().map(|(k, v)| (k, Some(v)))); } else { self.now.clear(); } }
    fn retain(&mut self, f: impl Fn(&K, &V) -> bool) {
        let (log, noted) = (&mut self.log, self.marks > 0);
        self.now.retain(|k, v| { let stays = f(k, v); if !stays && noted { log.push((*k, Some(*v))); } stays });
    }
    fn mark(&mut self) -> usize { self.marks += 1; self.log.len() }
    /// The mark is not needed any more
    fn done(&mut self) { self.marks -= 1; if self.marks == 0 { self.log.clear(); } }
    fn back(&mut self, mark: usize) {
        while self.log.len() > mark { match self.log.pop().unwrap() { (k, Some(v)) => { self.now.insert(k, v); } (k, None) => { self.now.remove(&k); } } }
        self.done();
    }
}

/// Threads in a block of loops that are counted through (std/gpucuda.h)
pub const GROUP: u32 = 256;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum T {
    B,
    I,
    U,
    L,
    UL,
    F,
    D,
    /// uvec2, dvec2
    U2,
    D2,
    Void,
}
use T::*;
impl T {
    fn of(s: &str) -> Option<T> {
        Some(match s {
            "bool" => B, "int" => I, "uint" => U, "int64_t" => L, "uint64_t" => UL, "float" => F, "double" => D, "uvec2" => U2, "dvec2" => D2, "void" => Void,
            _ => return None,
        })
    }
    /// The type in an instruction
    fn s(self) -> &'static str {
        match self { B => "pred", I => "s32", U => "u32", L => "s64", UL => "u64", F => "f32", D => "f64", _ => "?" }
    }
    fn b(self) -> &'static str {
        match self { I | U => "b32", L | UL => "b64", F => "f32", D => "f64", _ => "pred" }
    }
    fn size(self) -> u32 {
        match self { L | UL | D | U2 => 8, D2 => 16, _ => 4 }
    }
    fn int(self) -> bool { matches!(self, I | U | L | UL) }
    fn wide(self) -> bool { matches!(self, L | UL) }
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum C {
    B(bool),
    I(i32),
    U(u32),
    L(i64),
    UL(u64),
    F(f32),
    D(f64),
}
impl C {
    fn t(self) -> T {
        match self { C::B(_) => B, C::I(_) => I, C::U(_) => U, C::L(_) => L, C::UL(_) => UL, C::F(_) => F, C::D(_) => D }
    }
    fn text(self) -> String { self.name().to_string() }
    fn name(self) -> Name {
        match self {
            C::B(v) => numbered("", v as u32),
            C::I(v) => named(format_args!("{v}")),
            C::U(v) => numbered("", v),
            C::L(i64::MIN) => "0x8000000000000000".into(),
            C::L(v) => named(format_args!("{v}")),
            C::UL(v) => named(format_args!("{v}U")),
            C::F(v) => named(format_args!("0f{:08X}", v.to_bits())),
            C::D(v) => named(format_args!("0d{:016X}", v.to_bits())),
        }
    }
    fn int(self) -> Option<i128> {
        Some(match self { C::I(v) => v as i128, C::U(v) => v as i128, C::L(v) => v as i128, C::UL(v) => v as i128, C::B(v) => v as i128, _ => return None })
    }
    fn real(self) -> f64 {
        match self { C::F(v) => v as f64, C::D(v) => v, c => c.int().unwrap_or(0) as f64 }
    }
    fn whole(v: i128, t: T) -> C {
        match t { I => C::I(v as i32), U => C::U(v as u32), L => C::L(v as i64), UL => C::UL(v as u64), F => C::F(v as f32), D => C::D(v as f64), _ => C::B(v != 0) }
    }
    fn to(self, t: T) -> C {
        match (self, t) {
            (C::F(v), I) => C::I(v as i32), (C::F(v), U) => C::U(v as u32), (C::F(v), L) => C::L(v as i64), (C::F(v), UL) => C::UL(v as u64),
            (C::D(v), I) => C::I(v as i32), (C::D(v), U) => C::U(v as u32), (C::D(v), L) => C::L(v as i64), (C::D(v), UL) => C::UL(v as u64),
            (C::F(v), F) => C::F(v), (C::F(v), D) => C::D(v as f64), (C::D(v), F) => C::F(v as f32), (C::D(v), D) => C::D(v),
            (C::F(_) | C::D(_), _) => C::B(self.real() != 0.0),
            (c, t) => C::whole(c.int().unwrap(), t),
        }
    }
}

// -------------------------------------------------------------------- the text

#[derive(Clone, PartialEq, Debug)]
enum Tok {
    Id(Rc<str>),
    Num(C),
    P(&'static str),
    End,
}
const SIGNS: &[&str] = &["<<=", ">>=", "<<", ">>", "<=", ">=", "==", "!=", "&&", "||", "^^", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "++", "--", "+", "-", "*", "/", "%", "<", ">", "=", "!", "~", "&", "|", "^",
    "?", ":", ",", ";", ".", "(", ")", "[", "]", "{", "}"];

type Res<X> = Result<X, String>;

fn number(s: &str) -> Res<C> {
    let bad = |_| format!("the number {s}");
    if let Some(h) = s.strip_prefix("0x").or_else(|| s.strip_prefix("0X")) {
        let (d, u) = (h.trim_end_matches(['u', 'U', 'L']), h.len());
        let v = u64::from_str_radix(d, 16).map_err(|e| format!("the number {s}: {e}"))?;
        return Ok(if h[d.len()..].contains('L') { C::UL(v) } else if u > d.len() { C::U(v as u32) } else { C::I(v as u32 as i32) });
    }
    if let Some(d) = s.strip_suffix("lf").or_else(|| s.strip_suffix("LF")) {
        return d.parse().map(C::D).map_err(|e: std::num::ParseFloatError| bad(e.to_string()));
    }
    let whole = s.trim_end_matches(['u', 'U', 'L', 'l']);
    if whole.bytes().all(|b| b.is_ascii_digit()) {
        let v: u64 = whole.parse().map_err(|e: std::num::ParseIntError| bad(e.to_string()))?;
        let end = &s[whole.len()..];
        return Ok(match (end.to_ascii_lowercase().contains('l'), end.to_ascii_lowercase().contains('u')) { (true, true) => C::UL(v), (true, _) => C::L(v as i64), (_, true) => C::U(v as u32), _ => C::I(v as u32 as i32) });
    }
    s.trim_end_matches('f').parse::<f32>().map(C::F).map_err(|e| bad(e.to_string()))
}

/// Takes the text apart. Lines with # are decided here; `rows`: the value of ROWS
fn tokens(text: &str, rows: bool) -> Res<Vec<Tok>> {
    let mut names: HashMap<String, Vec<Tok>> = [("GROUP".to_string(), vec![Tok::Num(C::I(GROUP as i32))]), ("SLOT".to_string(), vec![Tok::Num(C::I(0))])].into_iter().collect();
    let (mut out, mut on) = (vec![], vec![true]);
    for line in text.lines() {
        let l = line.trim();
        if let Some(d) = l.strip_prefix('#') {
            let w: Vec<&str> = d.split_whitespace().collect();
            let now = on.iter().all(|x| *x);
            match w[0] {
                "if" => on.push(match w[1..].join(" ").as_str() { "ROWS" => rows, "!ROWS" => !rows, x => return Err(format!("#if {x}")) }),
                "ifdef" => on.push(w[1..] == ["GL_KHR_shader_subgroup_arithmetic"]), // the only extension that this file knows
                "else" => { let x = on.pop().ok_or("#else")?; on.push(!x) }
                "endif" => { on.pop(); }
                "define" if now => { let v = split(&w[2..].join(" "), &names)?; names.insert(w[1].to_string(), v); }
                _ => {}
            }
        } else if on.iter().all(|x| *x) {
            out.extend(split(line, &names)?);
        }
    }
    out.push(Tok::End);
    Ok(out)
}
fn split(line: &str, names: &HashMap<String, Vec<Tok>>) -> Res<Vec<Tok>> {
    let (b, mut i, mut out) = (line.as_bytes(), 0, vec![]);
    while i < b.len() {
        let c = b[i];
        if c.is_ascii_whitespace() {
            i += 1;
        } else if c == b'/' && b.get(i + 1) == Some(&b'/') {
            break;
        } else if c.is_ascii_alphabetic() || c == b'_' {
            let j = (i..b.len()).find(|j| !b[*j].is_ascii_alphanumeric() && b[*j] != b'_').unwrap_or(b.len());
            match names.get(&line[i..j]) {
                Some(v) => out.extend(v.iter().cloned()),
                None => out.push(Tok::Id(line[i..j].into())),
            }
            i = j;
        } else if c.is_ascii_digit() || c == b'.' && b.get(i + 1).is_some_and(|x| x.is_ascii_digit()) {
            let mut j = i;
            while j < b.len() && (b[j].is_ascii_alphanumeric() || b[j] == b'.' || matches!(b[j], b'+' | b'-') && matches!(b[j - 1], b'e' | b'E') && !line[i..j].starts_with("0x")) {
                j += 1;
            }
            out.push(Tok::Num(number(&line[i..j])?));
            i = j;
        } else {
            let s = SIGNS.iter().find(|s| line[i..].starts_with(**s)).ok_or_else(|| format!("the sign {}", c as char))?;
            out.push(Tok::P(s));
            i += s.len();
        }
    }
    Ok(out)
}

#[derive(Clone, Debug)]
enum X {
    C(C),
    Var(Rc<str>),
    At(Rc<str>, Box<X>),
    /// .x .y .z
    Part(Box<X>, u8),
    Un(&'static str, Box<X>),
    Bin(&'static str, Box<X>, Box<X>),
    If(Box<X>, Box<X>, Box<X>),
    Call(Rc<str>, Vec<X>),
    /// place op= value
    Set(Box<X>, &'static str, Box<X>),
    /// (a, b): both, and the value of b
    Then(Box<X>, Box<X>),
}
#[derive(Clone, Debug)]
enum S {
    Block(Vec<S>),
    Decl(T, Vec<(Rc<str>, Option<u32>, Option<X>)>),
    Do(X),
    If(X, Box<S>, Option<Box<S>>),
    Loop { first: Option<Box<S>>, cond: Option<X>, step: Vec<X>, body: Box<S> },
    Break,
    Continue,
    Return(Option<X>),
}
struct Func {
    ret: T,
    params: Vec<(Rc<str>, T, bool)>,
    body: Vec<S>,
}
#[derive(Default)]
struct Text {
    funcs: HashMap<Rc<str>, Rc<Func>>,
    globals: Vec<S>,
    tables: Vec<(Rc<str>, Vec<C>)>,
    shared: Vec<(Rc<str>, T, u32)>,
    /// Buffers in the order of their numbers: name, and whether the loop only reads it
    bufs: Vec<(Rc<str>, bool)>,
    words: u32,
    /// Threads of a block
    local: [u32; 3],
}

struct Parser {
    t: Vec<Tok>,
    i: usize,
}
impl Parser {
    fn is(&self, s: &str) -> bool { matches!(&self.t[self.i], Tok::P(p) if *p == s) }
    fn word(&self, s: &str) -> bool { matches!(&self.t[self.i], Tok::Id(p) if &**p == s) }
    fn take(&mut self, s: &str) -> bool { let y = self.is(s) || self.word(s); self.i += y as usize; y }
    fn want(&mut self, s: &str) -> Res<()> { if self.take(s) { Ok(()) } else { Err(format!("{s} is missing here: {}", self.around())) } }
    fn around(&self) -> String {
        let show = |t: &Tok| match t { Tok::Id(s) => s.to_string(), Tok::Num(c) => c.text(), Tok::P(s) => s.to_string(), Tok::End => "end".into() };
        let v: Vec<String> = self.t[self.i.saturating_sub(14)..(self.i + 6).min(self.t.len())].iter().enumerate().map(|(k, t)| if k == self.i.min(14) { format!(">>> {}", show(t)) } else { show(t) }).collect();
        v.join(" ")
    }
    fn id(&mut self) -> Res<Rc<str>> {
        match &self.t[self.i] { Tok::Id(s) => { let s = s.clone(); self.i += 1; Ok(s) } x => Err(format!("a name instead of {x:?}")) }
    }
    fn ty(&mut self) -> Option<T> {
        let Tok::Id(s) = &self.t[self.i] else { return None };
        let t = T::of(s)?;
        if matches!(self.t[self.i + 1], Tok::P("(")) { return None } // a conversion
        self.i += 1;
        Some(t)
    }
    fn int(&mut self) -> Res<u32> {
        // GROUP, or SLOT + 3
        let X::C(c) = fold(&self.binary(0)?) else { return Err("a constant".into()) };
        c.int().map(|v| v as u32).ok_or_else(|| "a whole number".into())
    }

    fn text(&mut self) -> Res<Text> {
        let mut o = Text { local: [1, 1, 1], ..Text::default() };
        while self.t[self.i] != Tok::End {
            if self.take("layout") {
                self.want("(")?;
                while !self.is(")") {
                    let n = self.id()?;
                    if self.take("=") {
                        let v = self.int()?;
                        if let Some(d) = ["local_size_x", "local_size_y", "local_size_z"].iter().position(|x| **x == *n) { o.local[d] = v }
                    }
                    self.take(",");
                }
                self.want(")")?;
                if self.take("in") { self.want(";")?; continue; }
                if self.take("uniform") {
                    self.want("uint")?;
                    self.id()?;
                    self.want("[")?;
                    o.words = self.int()?;
                    self.want("]")?;
                    self.want(";")?;
                    continue;
                }
                let read = self.take("readonly");
                while self.take("coherent") || self.take("volatile") {}
                self.want("buffer")?;
                self.id()?;
                self.want("{")?;
                self.ty().ok_or("the type of a buffer")?;
                o.bufs.push((self.id()?, read));
                for s in ["[", "]", ";", "}", ";"] { self.want(s)?; }
            } else if self.take("shared") {
                let t = self.ty().ok_or("a type after shared")?;
                let n = self.id()?;
                self.want("[")?;
                let k = self.int()?;
                self.want("]")?;
                self.want(";")?;
                o.shared.push((n, t, k));
            } else if self.take("const") {
                let t = self.ty().ok_or("a type after const")?;
                let n = self.id()?;
                self.want("[")?;
                self.int()?;
                self.want("]")?;
                self.want("=")?;
                self.id()?;
                self.want("[")?;
                self.int()?;
                self.want("]")?;
                self.want("(")?;
                let mut v = vec![];
                while !self.take(")") {
                    let X::C(c) = fold(&self.binary(0)?) else { return Err(format!("a constant in {n}")) };
                    v.push(c.to(t));
                    self.take(",");
                }
                self.want(";")?;
                o.tables.push((n, v));
            } else {
                let at = self.i;
                let t = self.ty().ok_or_else(|| format!("a type instead of {:?}", self.t[self.i]))?;
                let n = self.id()?;
                if !self.is("(") {
                    self.i = at;
                    let s = self.stmt()?;
                    o.globals.push(s);
                    continue;
                }
                self.i += 1;
                let mut params = vec![];
                while !self.take(")") {
                    let out = self.take("inout") | self.take("out");
                    let t = self.ty().ok_or("the type of a parameter")?;
                    params.push((self.id()?, t, out));
                    self.take(",");
                }
                let S::Block(body) = self.stmt()? else { return Err("the body of a function".into()) };
                o.funcs.insert(n, Rc::new(Func { ret: t, params, body }));
            }
        }
        Ok(o)
    }

    fn stmt(&mut self) -> Res<S> {
        if self.take("{") {
            let mut v = vec![];
            while !self.take("}") { v.push(self.stmt()?) }
            return Ok(S::Block(v));
        }
        if self.take("if") {
            self.want("(")?;
            let c = self.expr()?;
            self.want(")")?;
            let a = self.stmt()?;
            let b = if self.take("else") { Some(Box::new(self.stmt()?)) } else { None };
            return Ok(S::If(c, Box::new(a), b));
        }
        if self.take("while") {
            self.want("(")?;
            let c = self.expr()?;
            self.want(")")?;
            return Ok(S::Loop { first: None, cond: Some(c), step: vec![], body: Box::new(self.stmt()?) });
        }
        if self.take("for") {
            self.want("(")?;
            let first = if self.take(";") { None } else { Some(Box::new(self.simple()?)) };
            let cond = if self.is(";") { None } else { Some(self.expr()?) };
            self.want(";")?;
            let mut step = vec![];
            while !self.take(")") { step.push(self.expr()?); self.take(","); }
            return Ok(S::Loop { first, cond, step, body: Box::new(self.stmt()?) });
        }
        if self.take("break") { self.want(";")?; return Ok(S::Break); }
        if self.take("continue") { self.want(";")?; return Ok(S::Continue); }
        if self.take("return") {
            if self.take(";") { return Ok(S::Return(None)); }
            let e = self.expr()?;
            self.want(";")?;
            return Ok(S::Return(Some(e)));
        }
        self.simple()
    }
    fn simple(&mut self) -> Res<S> {
        if self.take(";") { return Ok(S::Block(vec![])); }
        if let Some(t) = self.ty() {
            let mut v = vec![];
            loop {
                let n = self.id()?;
                let k = if self.take("[") { let k = self.int()?; self.want("]")?; Some(k) } else { None };
                let e = if self.take("=") { Some(self.expr()?) } else { None };
                v.push((n, k, e));
                if !self.take(",") { break; }
            }
            self.want(";")?;
            return Ok(S::Decl(t, v));
        }
        let e = self.expr()?;
        self.want(";")?;
        Ok(S::Do(e))
    }
    fn expr(&mut self) -> Res<X> {
        let a = self.choice()?;
        for (s, op) in [("=", ""), ("+=", "+"), ("-=", "-"), ("*=", "*"), ("/=", "/"), ("%=", "%"), ("&=", "&"), ("|=", "|"), ("^=", "^"), ("<<=", "<<"), (">>=", ">>")] {
            if self.take(s) { let b = self.expr()?; return Ok(X::Set(Box::new(a), op, Box::new(b))); }
        }
        Ok(a)
    }
    fn choice(&mut self) -> Res<X> {
        let c = self.binary(0)?;
        if !self.take("?") { return Ok(c); }
        let a = self.choice()?;
        self.want(":")?;
        let b = self.choice()?;
        Ok(X::If(Box::new(c), Box::new(a), Box::new(b)))
    }
    fn binary(&mut self, level: usize) -> Res<X> {
        const LEVELS: &[&[&str]] = &[&["||"], &["^^"], &["&&"], &["|"], &["^"], &["&"], &["==", "!="], &["<", ">", "<=", ">="], &["<<", ">>"], &["+", "-"], &["*", "/", "%"]];
        let Some(ops) = LEVELS.get(level) else { return self.unary() };
        let mut a = self.binary(level + 1)?;
        while let Some(op) = ops.iter().find(|o| self.is(o)) {
            self.i += 1;
            a = X::Bin(op, Box::new(a), Box::new(self.binary(level + 1)?));
        }
        Ok(a)
    }
    fn unary(&mut self) -> Res<X> {
        for op in ["-", "!", "~"] {
            if self.take(op) { return Ok(X::Un(op, Box::new(self.unary()?))); }
        }
        if self.take("+") { return self.unary(); }
        for (op, by) in [("++", "+"), ("--", "-")] {
            if self.take(op) { let a = self.unary()?; return Ok(X::Set(Box::new(a), by, Box::new(X::C(C::I(1))))); }
        }
        let mut a = match self.t[self.i].clone() {
            Tok::Num(c) => { self.i += 1; X::C(c) }
            Tok::P("(") => { self.i += 1; let mut e = self.expr()?; while self.take(",") { e = X::Then(Box::new(e), Box::new(self.expr()?)); } self.want(")")?; e }
            Tok::Id(n) => {
                self.i += 1;
                match &*n {
                    "true" => X::C(C::B(true)),
                    "false" => X::C(C::B(false)),
                    _ if self.take("(") => {
                        let mut v = vec![];
                        while !self.take(")") { v.push(self.expr()?); self.take(","); }
                        X::Call(n, v)
                    }
                    _ if self.take("[") => { let i = self.expr()?; self.want("]")?; X::At(n, Box::new(i)) }
                    _ => X::Var(n),
                }
            }
            x => return Err(format!("an expression instead of {x:?}")),
        };
        loop {
            if self.take(".") {
                let n = self.id()?;
                a = X::Part(Box::new(a), match &*n { "x" => 0, "y" => 1, "z" => 2, _ => return Err(format!("the part .{n}")) });
            } else if self.is("++") || self.is("--") {
                // only as statements of their own: nobody uses the old value
                let by = if self.is("++") { "+" } else { "-" };
                self.i += 1;
                a = X::Set(Box::new(a), by, Box::new(X::C(C::I(1))));
            } else {
                return Ok(a);
            }
        }
    }
}
/// Only for sizes and lists of constants
fn fold(e: &X) -> X {
    match e {
        X::Bin(op, a, b) => match (fold(a), fold(b)) { (X::C(a), X::C(b)) => calc(op, a, b).map_or(e.clone(), X::C), _ => e.clone() },
        X::Un("-", a) => match fold(a) { X::C(C::F(v)) => X::C(C::F(-v)), X::C(C::D(v)) => X::C(C::D(-v)), X::C(c) => X::C(C::whole(-c.int().unwrap_or(0), c.t())), _ => e.clone() },
        X::Call(n, v) if v.len() == 1 => match (T::of(n), fold(&v[0])) {
            (Some(t), X::C(c)) => X::C(c.to(t)),
            (_, X::C(C::U(u))) if &**n == "uintBitsToFloat" => X::C(C::F(f32::from_bits(u))),
            _ => e.clone(),
        },
        X::Call(n, v) if &**n == "packDouble2x32" || &**n == "uvec2" => {
            let v = if let [X::Call(_, w)] = &v[..] { w } else { v };
            match &v.iter().map(fold).collect::<Vec<_>>()[..] { [X::C(a), X::C(b)] => X::C(C::D(f64::from_bits(a.int().unwrap_or(0) as u32 as u64 | (b.int().unwrap_or(0) as u32 as u64) << 32))), _ => e.clone() }
        }
        _ => e.clone(),
    }
}
fn promote(a: T, b: T) -> T {
    let order = [B, I, U, L, UL, F, D];
    let at = |t| order.iter().position(|x| *x == t).unwrap_or(0);
    order[at(a).max(at(b))]
}
fn calc(op: &str, a: C, b: C) -> Option<C> {
    let shift = matches!(op, "<<" | ">>");
    let t = if shift { a.t() } else { promote(a.t(), b.t()) };
    if matches!(op, "&&" | "||" | "^^") || t == B {
        let (x, y) = (a.int()? != 0, b.int()? != 0);
        return Some(C::B(match op { "&&" | "&" => x && y, "||" | "|" => x || y, "^^" | "!=" | "^" => x != y, "==" => x == y, _ => return None }));
    }
    let (a, b) = (a.to(t), if shift { b } else { b.to(t) });
    if t.int() {
        let (x, y) = (a.int()?, b.int()?);
        let bits = if t.wide() { 64 } else { 32 };
        return Some(match op {
            "+" => C::whole(x + y, t), "-" => C::whole(x - y, t), "*" => C::whole(x.wrapping_mul(y), t),
            "/" if y != 0 => C::whole(x / y, t), "%" if y != 0 => C::whole(x % y, t),
            "&" => C::whole(x & y, t), "|" => C::whole(x | y, t), "^" => C::whole(x ^ y, t),
            "<<" if (0..bits).contains(&y) => C::whole(x << y, t), ">>" if (0..bits).contains(&y) => C::whole(x >> y, t),
            "==" => C::B(x == y), "!=" => C::B(x != y), "<" => C::B(x < y), ">" => C::B(x > y), "<=" => C::B(x <= y), ">=" => C::B(x >= y),
            _ => return None,
        });
    }
    let cmp = |x: f64, y: f64| Some(C::B(match op { "==" => x == y, "!=" => x != y, "<" => x < y, ">" => x > y, "<=" => x <= y, ">=" => x >= y, _ => return None }));
    match (a, b) {
        (C::F(x), C::F(y)) => match op { "+" => Some(C::F(x + y)), "-" => Some(C::F(x - y)), "*" => Some(C::F(x * y)), "/" => Some(C::F(x / y)), _ => cmp(x as f64, y as f64) },
        (C::D(x), C::D(y)) => match op { "+" => Some(C::D(x + y)), "-" => Some(C::D(x - y)), "*" => Some(C::D(x * y)), "/" => Some(C::D(x / y)), _ => cmp(x, y) },
        _ => None,
    }
}

// -------------------------------------------------------------------- the card

/// The name of a register, or a number as it stands in an instruction. They are copied and compared all the time, so a short one is no piece of memory of its own: the
/// last byte is its length. Only the name of a shared list may be longer (255, with its number in front): those are kept for as long as the compiler runs, each of them once.
#[derive(Clone, Copy)]
struct Name([u8; 24]);
thread_local! { static LONG: std::cell::RefCell<Vec<&'static str>> = const { std::cell::RefCell::new(vec![]) }; }
impl Name {
    const NONE: Name = Name([0; 24]);
    const MOST: usize = 23;
    fn new(s: &str) -> Name {
        let mut b = [0; 24];
        if s.len() <= Name::MOST { b[..s.len()].copy_from_slice(s.as_bytes()); b[23] = s.len() as u8; return Name(b); }
        let k = LONG.with(|l| { let mut l = l.borrow_mut(); l.iter().position(|x| *x == s).unwrap_or_else(|| { l.push(Box::leak(s.into())); l.len() - 1 }) });
        b[..4].copy_from_slice(&(k as u32).to_ne_bytes());
        b[23] = 255;
        Name(b)
    }
    fn words(&self) -> [u64; 3] { [0, 8, 16].map(|k| u64::from_ne_bytes(self.0[k..k + 8].try_into().unwrap())) }
}
impl std::ops::Deref for Name {
    type Target = str;
    fn deref(&self) -> &str {
        if self.0[23] == 255 { let k = u32::from_ne_bytes(self.0[..4].try_into().unwrap()); return LONG.with(|l| l.borrow()[k as usize]); }
        std::str::from_utf8(&self.0[..self.0[23] as usize]).expect("a name")
    }
}
impl PartialEq for Name { fn eq(&self, o: &Name) -> bool { self.words() == o.words() } }
impl Eq for Name {}
impl PartialOrd for Name { fn partial_cmp(&self, o: &Name) -> Option<std::cmp::Ordering> { (**self).partial_cmp(&**o) } }
impl std::hash::Hash for Name { fn hash<H: std::hash::Hasher>(&self, h: &mut H) { let [a, b, c] = self.words(); h.write_u64(a ^ b.rotate_left(23) ^ c.rotate_left(41)) } }
impl std::fmt::Display for Name { fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result { f.write_str(self) } }
impl std::fmt::Debug for Name { fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result { write!(f, "{:?}", &**self) } }
impl From<&str> for Name { fn from(s: &str) -> Name { Name::new(s) } }
impl From<String> for Name { fn from(s: String) -> Name { Name::new(&s) } }

/// A value: a number, a register, or two of them
#[derive(Clone, Debug)]
enum K {
    C(C),
    R(Name),
    Two(Box<V>, Box<V>),
}
#[derive(Clone, Debug)]
struct V {
    t: T,
    k: K,
}
impl V {
    fn c(c: C) -> V { V { t: c.t(), k: K::C(c) } }
    fn r(t: T, r: Name) -> V { V { t, k: K::R(r) } }
    fn konst(&self) -> Option<C> { if let K::C(c) = self.k { Some(c) } else { None } }
}
#[derive(Clone, Debug)]
enum Var {
    Reg(T, Name),
    /// Both halves
    Two(T, Name, Name),
    /// Type, place in the memory of the thread, number of elements
    List(T, u32, u32),
    /// A short list whose elements are only asked for by known numbers
    Regs(T, Rc<Vec<Name>>),
    Table(Rc<Vec<C>>, Rc<str>),
    Shared(T, Rc<str>),
}
type Known = HashMap<Name, C>;

struct Gen {
    text: Rc<Text>,
    out: String,
    /// Lines in it that are more than a copy from one name to another
    work: usize,
    /// Registers so far: %p, %r, %rd, %f, %fd
    n: [u32; 5],
    label: u32,
    scopes: Vec<HashMap<Rc<str>, Var>>,
    /// The registers of the variables in these scopes. Nobody asks for them when their scope has ended, so `known` forgets them then: it is copied at every jump
    mine: Vec<Name>,
    known: Known,
    /// Tables that are not needed any more: the next copy goes there
    spare: Vec<Known>,
    /// Calculations whose result is still there, with what they were made from: instruction and operands; until the next label, or until one of these changes
    ready: Table<(Name, Name, Name), Name>,
    /// Products of floats that are still valid: register, and what was multiplied. And whole numbers that are another one plus a constant
    products: Table<Name, (Name, Name)>,
    shifted: Table<Name, (Name, i64)>,
    /// Registers that one of these three was ever made from
    used: HashSet<Name>,
    /// This point of the program is never reached.
    dead: bool,
    /// Labels for break and continue
    loops: Vec<(u32, u32)>,
    /// Where `return` goes, the place for the value, what is known at the end, and where the registers of the function begin in `mine`
    ret: Vec<(u32, Option<Var>, Vec<Known>, usize)>,
    memory: u32,
    /// Lists that cannot be registers
    lists: HashSet<Rc<str>>,
    /// Numbers from outside that are used
    words: HashSet<u32>,
    special: HashSet<&'static str>,
    depth: u32,
    /// Sums of whole blocks need memory
    sums: bool,
    /// A thread calculates several iterations that follow one another, see `run_` in glsl.rs: the register of the first one, how many there are, and a number that all of
    /// them are smaller than. Between two labels everything that is calculated or read there is only done once.
    run: Option<(Name, i64, Option<Name>)>,
    /// Variables that have the same value as another register
    copies: Table<Name, Name>,
    /// What was read from lists that nobody writes: name and register of the index -> what was added to it, the address, the numbers
    got: HashMap<(Rc<str>, Name), (i64, Name, HashMap<i64, V>)>,
    /// How many numbers a run wanted, and how many it had to fetch
    asked: usize,
    fetched: usize,
    /// Nothing may be done here that is seen from outside: the condition is not known yet (`attempt`), and how many scopes are inside of it
    trial: Option<(Name, usize)>,
}

/// Is it sure that nothing but a number comes out, whether it is needed or not?
fn light(e: &X) -> bool {
    const PURE: &[&str] = &["int", "uint", "float", "double", "bool", "int64_t", "uint64_t", "abs", "min", "max", "floor", "ceil", "trunc", "uintBitsToFloat", "floatBitsToUint", "bitfieldExtract", "packUint2x32", "uvec2", "fma", "sign"];
    match e {
        X::C(_) | X::Var(_) => true,
        X::At(n, i) => &**n == "w_" && light(i),
        X::Part(a, _) | X::Un(_, a) => light(a),
        X::Bin(op, a, b) => !matches!(*op, "/" | "%") && light(a) && light(b),
        X::If(a, b, c) => light(a) && light(b) && light(c),
        X::Call(n, v) => PURE.contains(&&**n) && v.iter().all(light),
        X::Set(..) | X::Then(..) => false,
    }
}
/// May it be calculated without being needed? What is read then has the condition itself, see shared_load()
fn mild(e: &X) -> bool {
    let mut n = 0;
    let mut good = true;
    each_expr(e, &mut |x| {
        n += 1;
        good &= match x { X::Bin(op, ..) => !matches!(*op, "/" | "%"), X::Call(f, _) => &**f == "wrapU" || light(&X::Call(f.clone(), vec![])), X::Set(..) | X::Then(..) => false, _ => true };
    });
    good && n <= 60
}
/// ... and these statements? They only set variables
fn gentle(s: &S) -> bool {
    match s {
        S::Block(b) => b.len() <= 12 && b.iter().all(gentle),
        S::Do(X::Set(p, _, v)) => matches!(**p, X::Var(_)) && mild(v),
        S::Decl(_, v) => v.iter().all(|x| x.1.is_none() && x.2.as_ref().map_or(true, mild)),
        S::If(c, a, b) => mild(c) && gentle(a) && b.as_ref().map_or(true, |b| gentle(b)),
        _ => false,
    }
}
fn each_expr(e: &X, f: &mut dyn FnMut(&X)) {
    f(e);
    match e {
        X::C(_) | X::Var(_) => {}
        X::At(_, a) | X::Part(a, _) | X::Un(_, a) => each_expr(a, f),
        X::Bin(_, a, b) | X::Set(a, _, b) | X::Then(a, b) => { each_expr(a, f); each_expr(b, f); }
        X::If(a, b, c) => { each_expr(a, f); each_expr(b, f); each_expr(c, f); }
        X::Call(_, v) => v.iter().for_each(|x| each_expr(x, f)),
    }
}
fn each(s: &S, fs: &mut dyn FnMut(&S), fe: &mut dyn FnMut(&X)) {
    fs(s);
    match s {
        S::Block(v) => v.iter().for_each(|x| each(x, fs, fe)),
        S::Decl(_, v) => v.iter().filter_map(|x| x.2.as_ref()).for_each(|x| each_expr(x, fe)),
        S::Do(e) | S::Return(Some(e)) => each_expr(e, fe),
        S::If(c, a, b) => { each_expr(c, fe); each(a, fs, fe); if let Some(b) = b { each(b, fs, fe) } }
        S::Loop { first, cond, step, body } => {
            if let Some(x) = first { each(x, fs, fe) }
            if let Some(c) = cond { each_expr(c, fe) }
            step.iter().for_each(|x| each_expr(x, fe));
            each(body, fs, fe);
        }
        _ => {}
    }
}

/// How many instructions a loop with known rounds may become
const WRITTEN_OUT: usize = 3000;
const ROUNDS: usize = 64;
/// Longer lists stay in memory
const SHORT: u32 = 256;
/// In front of the name of a list that has to be in memory after all
const DYNAMIC: &str = "in memory: ";
/// Something that cannot be done before the condition is known
const TRIAL: &str = "not without a jump";

/// Like format!, for the name of an instruction
fn named(a: std::fmt::Arguments) -> Name {
    struct To([u8; 24], usize);
    impl Write for To { fn write_str(&mut self, s: &str) -> std::fmt::Result { self.0[..Name::MOST].get_mut(self.1..self.1 + s.len()).ok_or(std::fmt::Error)?.copy_from_slice(s.as_bytes()); self.1 += s.len(); Ok(()) } }
    let mut to = To([0; 24], 0);
    if to.write_fmt(a).is_err() { return a.to_string().into(); }
    to.0[23] = to.1 as u8;
    Name(to.0)
}
/// a, b, c
fn list(v: &[Name]) -> String { v.iter().map(|n| &**n).collect::<Vec<_>>().join(", ") }
/// `%r` and 17 are %r17
fn numbered(name: &str, n: u32) -> Name {
    let (mut b, mut d, mut n, mut k) = ([0; 24], [0; 10], n, 0);
    b[..name.len()].copy_from_slice(name.as_bytes());
    loop { d[k] = b'0' + (n % 10) as u8; k += 1; n /= 10; if n == 0 { break; } }
    for j in 0..k { b[name.len() + j] = d[k - 1 - j]; }
    b[23] = (name.len() + k) as u8;
    Name(b)
}
impl Gen {
    fn reg(&mut self, t: T) -> Name {
        let (k, name) = match t { B => (0, "%p"), I | U => (1, "%r"), L | UL => (2, "%rd"), F => (3, "%f"), _ => (4, "%fd") };
        self.n[k] += 1;
        numbered(name, self.n[k])
    }
    fn lab(&mut self) -> u32 { self.label += 1; self.label }
    fn put(&mut self, s: std::fmt::Arguments) {
        let at = self.out.len();
        self.out.push_str("  ");
        self.out.write_fmt(s).unwrap();
        self.out.push_str(";\n");
        // (a copy from one name to another is no work)
        self.work += !self.out[at..].starts_with("  mov.") as usize;
    }
    fn at_label(&mut self, l: u32) { self.ready.clear(); self.products.clear(); self.shifted.clear(); self.copies.clear(); self.got.clear(); writeln!(self.out, "$L{l}:").unwrap(); self.work += 1; }

    fn find(&self, n: &str) -> Res<&Var> { self.scopes.iter().rev().find_map(|s| s.get(n)).ok_or_else(|| format!("the name {n}")) }
    /// What is known now, for later
    fn snap(&mut self) -> Known { let mut k = self.spare.pop().unwrap_or_default(); k.clone_from(&self.known); k }
    /// A scope begins, and ends
    fn open(&mut self) -> usize { self.scopes.push(HashMap::default()); self.mine.len() }
    fn close(&mut self, at: usize) { self.scopes.pop(); self.forget(at); }
    fn forget(&mut self, at: usize) { for r in self.mine.drain(at..) { self.known.remove(&r); } }
    fn own(&mut self, v: &Var) { match v { Var::Two(_, a, b) => self.mine.extend([*a, *b]), Var::Reg(_, r) => self.mine.push(*r), _ => {} } }
    fn declare(&mut self, n: &Rc<str>, t: T) -> Var {
        let v = match t {
            U2 => Var::Two(U, self.reg(U), self.reg(U)),
            D2 => Var::Two(D, self.reg(D), self.reg(D)),
            _ => Var::Reg(t, self.reg(t)),
        };
        self.own(&v);
        self.scopes.last_mut().unwrap().insert(n.clone(), v.clone());
        v
    }
    fn mov(&mut self, t: T, r: &Name, v: &V) -> Res<()> {
        let v = self.conv(v.clone(), t)?;
        let same = matches!(&v.k, K::R(q) if q == r);
        match v.konst() {
            Some(c) => { self.known.insert(*r, c); }
            None => { self.known.remove(r); }
        }
        if same { return Ok(()); }
        // (a long piece without jumps has thousands of these, and most registers are in none)
        if self.used.contains(r) {
            self.ready.retain(|k, _| k.1 != *r && k.2 != *r);
            self.products.retain(|_, v| v.0 != *r && v.1 != *r);
            self.shifted.retain(|_, v| v.0 != *r);
        }
        if self.run.is_some() {
            self.copies.retain(|k, v| k != r && v != r);
            self.got.retain(|k, _| k.1 != *r);
            // (a product that stands in a variable stays one number: a sum with it is rounded twice, here as everywhere)
            if let K::R(q) = &v.k { if self.products.get(q).is_none() { self.copies.insert(*r, *q); } }
        }
        match (t, &v.k) {
            (B, K::C(C::B(x))) => self.put(format_args!("setp.{}.u32 {r}, 0, 0", if *x { "eq" } else { "ne" })),
            (_, K::C(c)) => { let c = c.name(); self.put(format_args!("mov.{} {r}, {c}", t.b())) }
            (_, K::R(q)) => { let q = q.clone(); if t == B { self.put(format_args!("mov.pred {r}, {q}")) } else { self.put(format_args!("mov.{} {r}, {q}", t.b())) } }
            _ => return Err("a pair in one register".into()),
        }
        Ok(())
    }
    /// What stands in a variable now
    fn value(&self, p: &Var) -> V {
        let one = |t: T, r: &Name| self.known.get(r).map_or_else(|| V::r(t, *self.copies.get(r).unwrap_or(r)), |c| V::c(*c));
        match p {
            Var::Reg(t, r) => one(*t, r),
            Var::Two(t, a, b) => V { t: if *t == U { U2 } else { D2 }, k: K::Two(Box::new(one(*t, a)), Box::new(one(*t, b))) },
            _ => unreachable!("a list"),
        }
    }
    fn set(&mut self, var: &Var, v: V) -> Res<()> {
        match var {
            Var::Reg(t, r) => self.mov(*t, r, &v),
            Var::Two(t, a, b) => { let (x, y) = self.two(v)?; self.mov(*t, a, &x)?; self.mov(*t, b, &y) }
            _ => Err("a list as a whole".into()),
        }
    }
    fn two(&mut self, v: V) -> Res<(V, V)> { if let K::Two(a, b) = v.k { Ok((*a, *b)) } else { Err("a pair is needed".into()) } }
    /// The name of a register, or a number where the instruction takes one
    fn arg(&mut self, v: &V) -> Name { match &v.k { K::C(c) if c.t() != B => c.name(), _ => self.in_reg(v) } }
    fn in_reg(&mut self, v: &V) -> Name {
        match &v.k {
            K::R(r) => *r,
            K::C(c) => {
                let r = self.reg(v.t);
                match c {
                    C::B(x) => self.put(format_args!("setp.{}.u32 {r}, 0, 0", if *x { "eq" } else { "ne" })),
                    c => { let c = c.name(); self.put(format_args!("mov.{} {r}, {c}", v.t.b())) }
                }
                r
            }
            K::Two(..) => unreachable!("a pair"),
        }
    }
    fn op1(&mut self, name: &str, t: T, a: &V) -> V {
        let a = self.in_reg(a);
        let key = (Name::new(name), a, Name::NONE);
        if let Some(r) = self.ready.get(&key) { return V::r(t, *r); }
        let r = self.reg(t);
        self.put(format_args!("{name} {r}, {a}"));
        self.used.insert(a);
        self.ready.insert(key, r);
        V::r(t, r)
    }
    fn op2(&mut self, name: &str, t: T, a: &V, b: &V) -> V {
        let (a, b) = (self.in_reg(a), self.arg(b));
        // x * x has been calculated already, and x has not changed since: NVIDIA's tool does not see that any more when it has made one instruction of a product and a sum
        let key = (Name::new(name), a, b);
        if let Some(r) = self.ready.get(&key) { return V::r(t, *r); }
        let r = self.reg(t);
        self.put(format_args!("{name} {r}, {a}, {b}"));
        self.used.extend([a, b]);
        self.ready.insert(key, r);
        V::r(t, r)
    }

    fn conv(&mut self, v: V, t: T) -> Res<V> {
        if v.t == t { return Ok(v); }
        if let K::Two(..) = v.k { return Err(format!("a pair as {t:?}")); }
        if let Some(c) = v.konst() { return Ok(V::c(c.to(t))); }
        Ok(match (v.t, t) {
            (I, U) | (U, I) | (L, UL) | (UL, L) => V { t, k: v.k },
            (B, F | D) => { let (r, p) = (self.reg(t), self.in_reg(&v)); let (y, n) = (C::whole(1, t).text(), C::whole(0, t).text()); self.put(format_args!("selp.{} {r}, {y}, {n}, {p}", t.b())); V::r(t, r) }
            (B, _) => { let (r, p) = (self.reg(t), self.in_reg(&v)); self.put(format_args!("selp.{} {r}, 1, 0, {p}", t.b())); V::r(t, r) }
            (f, B) => { let (r, a) = (self.reg(B), self.in_reg(&v)); let z = C::whole(0, f).text(); self.put(format_args!("setp.{}.{} {r}, {a}, {z}", if f.int() { "ne" } else { "neu" }, f.s())); V::r(B, r) }
            (L | UL, I | U) => self.op1("cvt.u32.u64", t, &v),
            (I | U, L | UL) => self.op1(if v.t == I { "cvt.s64.s32" } else { "cvt.u64.u32" }, t, &v),
            (F, D) => self.op1("cvt.f64.f32", t, &v),
            (D, F) => self.op1("cvt.rn.f32.f64", t, &v),
            (F | D, _) => { let n = format!("cvt.rzi.{}.{}", t.s(), v.t.s()); self.op1(&n, t, &v) }
            _ => { let n = format!("cvt.rn.{}.{}", t.s(), v.t.s()); self.op1(&n, t, &v) }
        })
    }

    fn bin(&mut self, op: &str, a: V, b: V) -> Res<V> {
        if let (Some(x), Some(y)) = (a.konst(), b.konst()) {
            if let Some(c) = calc(op, x, y) { return Ok(V::c(c)); }
        }
        if matches!(op, "<<" | ">>") {
            let b = self.conv(b, U)?;
            let n: Name = if op == "<<" { if a.t.wide() { "shl.b64".into() } else { "shl.b32".into() } } else { named(format_args!("shr.{}", a.t.s())) };
            return Ok(self.op2(&n, a.t, &a, &b));
        }
        let t = promote(a.t, b.t);
        let (a, b) = (self.conv(a, t)?, self.conv(b, t)?);
        if t == B {
            // one side may be known
            for (x, y) in [(&a, &b), (&b, &a)] {
                if let Some(C::B(c)) = x.konst() {
                    return Ok(match (op, c) { ("&&" | "&", true) | ("||" | "|", false) | ("^^" | "!=" | "^", false) | ("==", true) => y.clone(), ("&&" | "&", false) => V::c(C::B(false)), ("||" | "|", true) => V::c(C::B(true)), _ => self.op1("not.pred", B, &y.clone()) });
                }
            }
            return Ok(match op {
                "&&" | "&" => self.op2("and.pred", B, &a, &b),
                "||" | "|" => self.op2("or.pred", B, &a, &b),
                "==" => { let x = self.op2("xor.pred", B, &a, &b); self.op1("not.pred", B, &x) }
                _ => self.op2("xor.pred", B, &a, &b),
            });
        }
        let zero = |v: &V| v.konst().is_some_and(|c| t.int() && c.int() == Some(0));
        let one = |v: &V| v.konst().is_some_and(|c| c.real() == 1.0);
        match op {
            "+" if zero(&b) => return Ok(a),
            "+" | "|" | "^" if zero(&a) => return Ok(b),
            "-" | "|" | "^" if zero(&b) => return Ok(a),
            "*" if one(&b) => return Ok(a),
            "*" if one(&a) => return Ok(b),
            "*" | "&" if zero(&a) || zero(&b) => return Ok(V::c(C::whole(0, t))),
            "/" if one(&b) => return Ok(a),
            _ => {}
        }
        if self.run.is_some() && matches!(t, I | U) && matches!(op, "+" | "-") {
            return Ok(self.sum(op == "-", t, a, b));
        }
        let s = t.s();
        let name = match op {
            "+" => named(format_args!("add.{}{s}", if t == D { "rn." } else { "" })),
            "-" => named(format_args!("sub.{}{s}", if t == D { "rn." } else { "" })),
            "*" => if t.int() { named(format_args!("mul.lo.{s}")) } else if t == D { "mul.rn.f64".into() } else { "mul.f32".into() },
            "/" => match t { F => "div.approx.ftz.f32".into(), D => "div.rn.f64".into(), _ => named(format_args!("div.{s}")) },
            "%" => named(format_args!("rem.{s}")),
            "&" => named(format_args!("and.{}", t.b())),
            "|" => named(format_args!("or.{}", t.b())),
            "^" => named(format_args!("xor.{}", t.b())),
            _ => {
                let c = match op { "==" => "eq", "!=" => if t.int() { "ne" } else { "neu" }, "<" => "lt", ">" => "gt", "<=" => "le", ">=" => "ge", _ => return Err(format!("the operator {op}")) };
                let n = named(format_args!("setp.{c}.{s}"));
                return Ok(self.op2(&n, B, &a, &b));
            }
        };
        if let (true, Some(d)) = (t == U && matches!(op, "/" | "%"), b.konst().and_then(|c| c.int())) {
            if d > 0 { return self.by_constant(op, a, d as u32); }
        }
        // a * b + c in one instruction, as everywhere on these cards. Which of two products it is decides how much is calculated twice: the first one goes into the sum,
        // the second one stays a number, which another sum may need, too
        if t == F && matches!(op, "+" | "-") {
            let product = |g: &Self, v: &V| match &v.k { K::R(r) => g.products.get(r).cloned(), _ => None };
            if let Some((x, y)) = product(self, &a) {
                let c = if op == "-" { match b.konst() { Some(c) => V::c(C::F(-c.real() as f32)), None => self.op1("neg.f32", F, &b) } } else { b };
                let (c, r) = (self.arg(&c), self.reg(F));
                self.put(format_args!("fma.rn.f32 {r}, {x}, {y}, {c}"));
                return Ok(V::r(F, r));
            }
            if let Some((x, y)) = product(self, &b) {
                let x = if op == "-" { let v = self.op1("neg.f32", F, &V::r(F, x)); self.in_reg(&v) } else { x };
                let (c, r) = (self.arg(&a), self.reg(F));
                self.put(format_args!("fma.rn.f32 {r}, {x}, {y}, {c}"));
                return Ok(V::r(F, r));
            }
        }
        // numbers go to the right, where every instruction takes them
        let turn = matches!(op, "+" | "*" | "&" | "|" | "^") && a.konst().is_some();
        let (a, b) = if turn { (b, a) } else { (a, b) };
        let r = self.op2(&name, t, &a, &b);
        if let (K::R(r), K::R(x)) = (&r.k, &a.k) {
            if t == F && op == "*" {
                let y = match &b.k { K::R(y) => *y, K::C(c) => c.name(), _ => return Err("a pair".into()) };
                self.used.extend([x.clone(), y.clone()]);
                self.products.insert(r.clone(), (x.clone(), y));
            } else if let (true, "+" | "-", Some(c)) = (matches!(t, I | U), op, b.konst().and_then(|c| c.int())) {
                let c = if op == "-" { -(c as i64) } else { c as i64 };
                let (root, more) = self.shifted.get(x).cloned().unwrap_or((x.clone(), 0));
                self.used.insert(root.clone());
                self.shifted.insert(r.clone(), (root, more + c));
            }
        }
        Ok(r)
    }
    /// a + b and a - b of whole numbers in a run, always in the same form: registers first, then the number that is added
    fn sum(&mut self, minus: bool, t: T, a: V, b: V) -> V {
        let parts = |g: &Self, v: &V| match &v.k {
            K::R(r) => g.shifted.get(r).map_or((Some(r.clone()), 0), |x| (Some(x.0.clone()), x.1)),
            _ => (None, v.konst().and_then(|c| c.int()).unwrap_or(0) as i64),
        };
        let ((x, m), (y, n)) = (parts(self, &a), parts(self, &b));
        let more = (if minus { m - n } else { m + n }) as i32;
        let root = match (x, y) {
            (Some(x), None) => x,
            (None, Some(y)) if !minus => y,
            (Some(x), Some(y)) if minus => { let r = self.op2("sub.s32", t, &V::r(t, x), &V::r(t, y)); self.in_reg(&r) }
            (Some(x), Some(y)) => { let (x, y) = if x <= y { (x, y) } else { (y, x) }; let r = self.op2("add.s32", t, &V::r(t, x), &V::r(t, y)); self.in_reg(&r) }
            (None, y) => { let r = self.op2("sub.s32", t, &V::c(C::I(0)), &V::r(t, y.unwrap())); self.in_reg(&r) }
        };
        if more == 0 { return V::r(t, root); }
        let r = self.op2("add.s32", t, &V::r(t, root.clone()), &V::c(C::I(more)));
        let q = self.in_reg(&r);
        self.used.insert(root.clone());
        self.shifted.insert(q, (root, more as i64));
        r
    }
    /// a - n when a is not smaller than n, for a < 2 * n: a place that goes round
    fn wrap(&mut self, a: V, n: V) -> Res<V> {
        if let (Some((first, rounds, Some(end))), K::R(x), K::R(y)) = (self.run.clone(), &a.k, &n.k) {
            if *y == end {
                let (root, more) = self.shifted.get(x).cloned().unwrap_or((x.clone(), 0));
                if (0..rounds).contains(&more) {
                    if root == first { return Ok(a); }
                    // first + n + more
                    let round = self.sum(false, U, V::r(U, first.clone()), n.clone());
                    if matches!(&round.k, K::R(r) if *r == root) { return Ok(self.sum(false, U, V::r(U, first), V::c(C::I(more as i32)))); }
                }
            }
        }
        // the difference is a very large number when a is smaller
        let d = self.bin("-", a.clone(), n)?;
        Ok(self.op2("min.u32", U, &a, &d))
    }
    /// A number of a list that nobody writes, in a run: root + 1, root + 2 ... have one address, and what was read already is not read again. (Every place that is read is one
    /// of the list, so the distance in memory is the distance of the places, even if root alone is no place of it.)
    fn shared_load(&mut self, n: &Rc<str>, i: &X) -> Res<Option<V>> {
        let Some((k, s, t, size)) = self.view(n) else { return Ok(None) };
        if self.run.is_none() || n.starts_with('v') || !self.is_buf(n) || !self.read_only(k) { return Ok(None); }
        let at = self.ex(i)?;
        let (K::R(at), false) = (&at.k, at.t.wide()) else { return Ok(None) };
        let (root, more) = self.shifted.get(at).cloned().unwrap_or((at.clone(), 0));
        let key = (n.clone(), root);
        self.asked += 1;
        let old = self.got.get(&key).cloned();
        if let Some(v) = old.as_ref().and_then(|x| x.2.get(&more)) { return Ok(Some(v.clone())); }
        let near = old.filter(|x| (more - x.0).abs() < 1 << 20);
        let (first, address, mut all) = match near {
            Some(x) => x,
            None => {
                let v = V::r(U, at.clone());
                let wide = if size == 1 { self.conv(v, UL)? } else { self.op2("mul.wide.u32", UL, &v, &V::c(C::U(size))) };
                let a = self.op2("add.s64", UL, &V::r(UL, numbered("%b_", k as u32)), &wide);
                (more, self.in_reg(&a), HashMap::default())
            }
        };
        let (r, far) = (self.reg(t), (more - first) * size as i64);
        let far = if far == 0 { String::new() } else { format!("+{far}") };
        self.fetched += 1;
        if let Some((guard, _)) = self.trial.clone() {
            // only asked for where it is needed, and nobody else may count on it
            let zero = C::whole(0, t).text();
            self.put(format_args!("mov.{} {r}, {zero}", t.b()));
            self.put(format_args!("@{guard} ld.global.nc.{s} {r}, [{address}{far}]"));
            return Ok(Some(V::r(t, r)));
        }
        self.put(format_args!("ld.global.nc.{s} {r}, [{address}{far}]"));
        let v = V::r(t, r);
        all.insert(more, v.clone());
        self.got.insert(key, (first, address, all));
        Ok(Some(v))
    }
    /// Calculates something before it is known whether it is needed: `guard` is true when it is. That works when it neither jumps nor writes; otherwise nothing has happened.
    fn attempt<R>(&mut self, guard: &Name, f: &mut dyn FnMut(&mut Self) -> Res<R>) -> Option<R> {
        if self.run.is_none() || self.trial.is_some() { return None; }
        let (known, old, got) = (self.snap(), (self.out.len(), self.n, self.label, (self.asked, self.fetched), self.scopes.len()), self.got.clone());
        let marks = (self.ready.mark(), self.products.mark(), self.shifted.mark(), self.copies.mark());
        let (work, mine) = (self.work, self.mine.len());
        self.trial = Some((*guard, self.scopes.len()));
        let r = f(self);
        self.trial = None;
        if let (Ok(r), true, false) = (r, self.label == old.2, self.dead) {
            self.ready.done();
            self.products.done();
            self.shifted.done();
            self.copies.done();
            self.spare.push(known);
            return Some(r);
        }
        self.out.truncate(old.0);
        (self.n, self.label, (self.asked, self.fetched), self.known, self.got) = (old.1, old.2, old.3, known, got);
        self.ready.back(marks.0);
        self.products.back(marks.1);
        self.shifted.back(marks.2);
        self.copies.back(marks.3);
        self.scopes.truncate(old.4);
        self.mine.truncate(mine);
        self.work = work;
        self.dead = false;
        None
    }
    /// The statements of an `if` without a jump: every variable from outside gets the new value or keeps its own
    fn both(&mut self, guard: &Name, s: &S) -> Res<()> {
        let Some((_, depth)) = self.trial.clone() else { return Err(TRIAL.into()) };
        self.trial = Some((*guard, depth));
        match s {
            S::Block(b) => {
                let at = self.open();
                for x in b { self.both(guard, x)?; }
                self.close(at);
                Ok(())
            }
            S::Do(e) => self.ex(e).map(|_| ()),
            S::Decl(_, v) if v.iter().all(|x| x.1.is_none()) => self.stmt(s),
            S::If(c, a, b) => {
                let c = self.ex(c)?;
                if let Some(C::B(v)) = c.konst() { return if v { self.both(guard, a) } else if let Some(b) = b { self.both(guard, b) } else { Ok(()) }; }
                let g = V::r(B, *guard);
                let yes = self.op2("and.pred", B, &g, &c);
                let yes = self.in_reg(&yes);
                let not = self.op1("not.pred", B, &c);
                let no = self.op2("and.pred", B, &g, &not);
                let no = self.in_reg(&no);
                self.both(&yes, a)?;
                if let Some(b) = b { self.both(&no, b)?; }
                Ok(())
            }
            _ => Err(TRIAL.into()),
        }
    }

    /// a / d and a % d without a division, for whole numbers of 32 bits without a sign
    fn by_constant(&mut self, op: &str, a: V, d: u32) -> Res<V> {
        if d.is_power_of_two() {
            return if op == "/" { self.bin(">>", a, V::c(C::U(d.trailing_zeros()))) } else { self.bin("&", a, V::c(C::U(d - 1))) };
        }
        // 2**(32 + s) / d, rounded up; right for all a when the error is small enough
        let s = 31 - d.leading_zeros();
        let m = (1u128 << (32 + s)) / d as u128 + 1;
        let q = if m <= u32::MAX as u128 && (m * d as u128 - (1u128 << (32 + s))) <= 1u128 << s {
            let h = self.op2("mul.hi.u32", U, &a, &V::c(C::U(m as u32)));
            self.bin(">>", h, V::c(C::U(s)))?
        } else {
            self.op2("div.u32", U, &a, &V::c(C::U(d)))
        };
        if op == "/" { return Ok(q); }
        let p = self.bin("*", q, V::c(C::U(d)))?;
        self.bin("-", a, p)
    }

    /// Address of an element, as it stands between [ ]
    fn address(&mut self, base: &str, size: u32, i: &X) -> Res<String> {
        // x + 3: the number becomes a part of the instruction
        let (e, more) = match i {
            X::Bin("+", a, b) => match &**b { X::C(c) => (&**a, c.int().unwrap_or(0) as i64), _ => (i, 0) },
            _ => (i, 0),
        };
        let v = self.ex(e)?;
        let v = if v.t == I { V { t: U, k: v.k } } else { v };
        let far = more * size as i64;
        if let Some(c) = v.konst() { return Ok(format!("{base}+{}", c.int().unwrap_or(0) as i64 * size as i64 + far)); }
        let wide = if size == 1 { self.conv(v, UL)? } else if v.t.wide() { self.bin("*", v, V::c(C::UL(size as u64)))? } else { self.op2("mul.wide.u32", UL, &v, &V::c(C::U(size))) };
        let r = self.op2("add.s64", UL, &V::r(UL, base.into()), &wide);
        let r = self.in_reg(&r);
        Ok(if far == 0 { r.to_string() } else { format!("{r}+{far}") })
    }
    /// A name of a buffer, seen as numbers of some type: b0 (uint), l0 (uint64_t), and with `ptx` set in glsl.rs also f0, d0, q0 (int64_t) and yu8_0, ys8_0, yu16_0, ys16_0
    fn view(&self, n: &str) -> Option<(usize, &'static str, T, u32)> {
        let (kind, k) = match n.rfind('_') { Some(p) if n.starts_with('y') => (&n[..p], &n[p + 1..]), _ => n.split_at(1) };
        let (s, t, size) = match kind { "b" => ("u32", U, 4), "i" => ("s32", I, 4), "l" => ("u64", UL, 8), "q" => ("s64", L, 8), "v" => ("u64", UL, 8), "f" => ("f32", F, 4), "d" => ("f64", D, 8), "yu8" => ("u8", U, 1), "ys8" => ("s8", I, 1), "yu16" => ("u16", U, 2), "ys16" => ("s16", I, 2), _ => return None };
        let k = if n == "err_" || n == "red_" { return None } else { k.parse::<usize>().ok()? };
        Some((k, s, t, size))
    }
    fn buf(&self, k: usize) -> impl Iterator<Item = &(Rc<str>, bool)> { let n = numbered("b", k as u32); self.text.bufs.iter().filter(move |b| *b.0 == *n) }
    fn is_buf(&self, n: &str) -> bool { n == "err_" || n == "red_" || self.view(n).is_some_and(|v| self.buf(v.0).next().is_some()) }
    fn read_only(&self, k: usize) -> bool { self.buf(k).any(|b| b.1) }

    fn load(&mut self, n: &Rc<str>, i: &X) -> Res<V> {
        if &**n == "w_" {
            let v = self.ex(i)?;
            let Some(c) = v.konst().and_then(|c| c.int()) else {
                // a table among the numbers from outside (own.rs)
                let base = self.op1("mov.b64", UL, &V::r(UL, "w".into()));
                let (base, r) = (self.in_reg(&base), self.reg(U));
                let a = self.address(&base, 4, i)?;
                self.put(format_args!("ld.param.u32 {r}, [{a}]"));
                return Ok(V::r(U, r));
            };
            let c = c as u32;
            self.words.insert(c);
            return Ok(V::r(U, numbered("%w", c)));
        }
        if let Some(v) = self.shared_load(n, i)? { return Ok(v); }
        if self.trial.is_some() && (self.is_buf(n) || matches!(self.find(n)?, Var::Shared(..) | Var::List(..))) { return Err(TRIAL.into()); }
        if self.is_buf(n) {
            if &**n == "err_" {
                let a = self.address("%b_err", 4, i)?;
                let r = self.reg(U);
                self.put(format_args!("ld.volatile.global.u32 {r}, [{a}]"));
                return Ok(V::r(U, r));
            }
            let (k, s, t, size) = self.view(n).ok_or("a buffer")?;
            let a = self.address(&format!("%b_{k}"), size, i)?;
            let r = self.reg(t);
            let way = if n.starts_with('v') { "ld.volatile.global" } else if self.read_only(k) { "ld.global.nc" } else { "ld.global" };
            self.put(format_args!("{way}.{s} {r}, [{a}]"));
            return Ok(V::r(t, r));
        }
        match self.find(n)?.clone() {
            Var::Table(v, name) => {
                let at = self.ex(i)?;
                if let Some(c) = at.konst().and_then(|c| c.int()) { if let Some(c) = v.get(c as usize) { return Ok(V::c(*c)); } }
                let t = v[0].t();
                let base = self.reg(UL);
                self.put(format_args!("mov.u64 {base}, {name}"));
                let a = self.element(&base, t.size(), at)?;
                self.fetch("const", t, &a)
            }
            Var::Shared(t, name) => {
                let at = self.ex(i)?;
                let a = self.near(&name, t.size(), at)?;
                self.fetch("shared", t, &a)
            }
            Var::List(t, place, _) => {
                let at = self.ex(i)?;
                let base = self.reg(UL);
                self.put(format_args!("mov.u64 {base}, depot"));
                let a = self.element(&base, t.size(), at)?;
                self.fetch("local", t, &format!("{a}+{place}"))
            }
            Var::Regs(t, r) => {
                let c = self.ex(i)?.konst().and_then(|c| c.int());
                match c.and_then(|c| r.get(c as usize)) { Some(r) => Ok(self.value(&Var::Reg(t, r.clone()))), None => Err(format!("{DYNAMIC}{n}")) }
            }
            _ => Err(format!("{n}[...]")),
        }
    }
    /// The address of an element in the memory that a block shares. a[k + 1], a[k + 2] ... have one register, and the rest stands in the instruction
    fn near(&mut self, name: &str, size: u32, at: V) -> Res<String> {
        let at = self.conv(at, U)?;
        if let Some(c) = at.konst() { return Ok(format!("{name}+{}", c.int().unwrap_or(0) * size as i128)); }
        let r = self.in_reg(&at);
        let (root, more) = self.shifted.get(&r).cloned().unwrap_or((r, 0));
        let far = more * size as i64;
        let (root, far) = if (-(1i64 << 20)..1 << 20).contains(&far) { (V::r(U, root), far) } else { (at, 0) };
        let w = if size == 1 { root } else { self.op2("shl.b32", U, &root, &V::c(C::U(size.trailing_zeros()))) };
        let base = self.op1("mov.u32", U, &V::r(U, name.into()));
        let a = self.op2("add.u32", U, &w, &base);
        let a = self.in_reg(&a);
        Ok(if far == 0 { a.to_string() } else { format!("{a}+{far}") })
    }
    fn element(&mut self, base: &str, size: u32, at: V) -> Res<Name> {
        let at = if at.t == I { V { t: U, k: at.k } } else { at };
        let w = if at.t.wide() { self.bin("*", at, V::c(C::UL(size as u64)))? } else { self.op2("mul.wide.u32", UL, &at, &V::c(C::U(size))) };
        let (w, r) = (self.arg(&w), self.reg(UL));
        self.put(format_args!("add.s64 {r}, {base}, {w}"));
        Ok(r)
    }
    /// bool is 0 or 1 in 32 bits there
    fn fetch(&mut self, space: &str, t: T, a: &str) -> Res<V> {
        let m = if t == B { U } else { t };
        let r = self.reg(m);
        self.put(format_args!("ld.{space}.{} {r}, [{a}]", m.s()));
        self.conv(V::r(m, r), t)
    }
    fn keep(&mut self, space: &str, t: T, a: &str, v: V) -> Res<()> {
        let v = self.conv(v, t)?;
        let v = if t == B { self.conv(v, U)? } else { v };
        let r = self.in_reg(&v);
        self.put(format_args!("st.{space}.{} [{a}], {r}", v.t.s()));
        Ok(())
    }
    fn store(&mut self, n: &Rc<str>, i: &X, v: V) -> Res<()> {
        if self.trial.is_some() { return Err(TRIAL.into()); }
        if self.is_buf(n) {
            if &**n == "err_" { let a = self.address("%b_err", 4, i)?; return self.keep("volatile.global", U, &a, v); }
            if &**n == "red_" {
                let a = self.address("%b_red", 8, i)?;
                let (x, y) = self.two(v)?;
                self.keep("global", U, &a, x)?;
                let next = match a.split_once('+') { Some((r, n)) => format!("{r}+{}", n.parse::<i64>().map_err(|e| e.to_string())? + 4), None => format!("{a}+4") };
                return self.keep("global", U, &next, y);
            }
            let (k, s, t, size) = self.view(n).ok_or("a buffer")?;
            let v = self.conv(v, t)?;
            let r = self.in_reg(&v);
            let a = self.address(&format!("%b_{k}"), size, i)?;
            self.put(format_args!("st.{}global.{s} [{a}], {r}", if n.starts_with('v') { "volatile." } else { "" }));
            return Ok(());
        }
        let (space, t, base, more) = match self.find(n)?.clone() {
            Var::Shared(t, name) => ("shared", t, name, 0),
            Var::List(t, place, _) => ("local", t, "depot".into(), place),
            Var::Regs(t, r) => {
                let c = self.ex(i)?.konst().and_then(|c| c.int());
                return match c.and_then(|c| r.get(c as usize)) { Some(r) => self.mov(t, &r.clone(), &v), None => Err(format!("{DYNAMIC}{n}")) };
            }
            _ => return Err(format!("{n}[...] = ")),
        };
        let at = self.ex(i)?;
        if space == "shared" { let a = self.near(&base, t.size(), at)?; return self.keep(space, t, &a, v); }
        let r = self.reg(UL);
        self.put(format_args!("mov.u64 {r}, {base}"));
        let a = self.element(&r, t.size(), at)?;
        self.keep(space, t, &format!("{a}+{more}"), v)
    }

    // ---------------------------------------------------------------- expressions

    fn ex(&mut self, e: &X) -> Res<V> {
        match e {
            X::C(c) => Ok(V::c(*c)),
            X::Var(n) => {
                match self.scopes.iter().rev().find_map(|s| s.get(n)) {
                    Some(v @ (Var::Reg(..) | Var::Two(..))) => Ok(self.value(v)),
                    Some(_) => Err(format!("{n} as a whole")),
                    None if &**n == "gl_SubgroupID" => { let i = self.ex(&X::Var("gl_LocalInvocationIndex".into()))?; self.bin(">>", i, V::c(C::U(5))) }
                    None if &**n == "gl_NumSubgroups" => { let l = self.text.local; Ok(V::c(C::U(l[0] * l[1] * l[2] / 32))) }
                    None if &**n == "gl_LocalInvocationIndex" => {
                        let l = self.text.local;
                        let (x, y, z) = (self.ex(&part("gl_LocalInvocationID", 0))?, self.ex(&part("gl_LocalInvocationID", 1))?, self.ex(&part("gl_LocalInvocationID", 2))?);
                        let a = self.bin("*", z, V::c(C::U(l[1])))?;
                        let a = self.bin("+", a, y)?;
                        let a = self.bin("*", a, V::c(C::U(l[0])))?;
                        self.bin("+", a, x)
                    }
                    None => Err(format!("the name {n}")),
                }
            }
            X::At(n, i) => self.load(n, i),
            X::Part(a, k) => {
                if let X::Var(n) = &**a {
                    let s = |f: &str| -> &'static str { SPECIAL.iter().find(|x| **x == format!("{f}.{}", ["x", "y", "z"][*k as usize])).unwrap() };
                    let what = match &**n { "gl_WorkGroupID" => "ctaid", "gl_LocalInvocationID" => "tid", "gl_NumWorkGroups" => "nctaid", "gl_GlobalInvocationID" => "all", _ => "" };
                    let size = self.text.local[*k as usize];
                    match what {
                        "" => {}
                        "tid" if size == 1 => return Ok(V::c(C::U(0))),
                        "all" => {
                            let (g, l) = (self.ex(&part("gl_WorkGroupID", *k))?, self.ex(&part("gl_LocalInvocationID", *k))?);
                            let g = self.bin("*", g, V::c(C::U(size)))?;
                            return self.bin("+", g, l);
                        }
                        _ => { let s = s(what); self.special.insert(s); return Ok(V::r(U, format!("%s_{}", s.replace('.', "_")).into())); }
                    }
                }
                let v = self.ex(a)?;
                let (x, y) = self.two(v)?;
                Ok(if *k == 0 { x } else { y })
            }
            X::Un(op, a) => {
                let v = self.ex(a)?;
                if let Some(c) = v.konst() {
                    return Ok(V::c(match (*op, c) { ("!", C::B(x)) => C::B(!x), ("-", C::F(x)) => C::F(-x), ("-", C::D(x)) => C::D(-x), ("-", c) => C::whole(-c.int().unwrap(), c.t()), (_, c) => C::whole(!c.int().unwrap_or(0), c.t()) }));
                }
                let t = v.t;
                let n = match *op { "!" => "not.pred".into(), "~" => named(format_args!("not.{}", t.b())), _ => named(format_args!("neg.{}", match t { U => "s32", UL => "s64", t => t.s() })) };
                Ok(self.op1(&n, t, &v))
            }
            X::Bin(op @ ("&&" | "||"), a, b) => {
                let x = self.ex(a)?;
                match x.konst() {
                    Some(C::B(v)) if v == (*op == "||") => return Ok(x),
                    Some(_) => return self.ex(b),
                    None => {}
                }
                if light(b) {
                    let y = self.ex(b)?;
                    return self.bin(op, x, y);
                }
                // the right side only when it is needed
                let p = self.in_reg(&x);
                if self.run.is_some() && self.trial.is_none() && mild(b) {
                    let guard = if *op == "&&" { p.clone() } else { let no = self.op1("not.pred", B, &x); self.in_reg(&no) };
                    if let Some(y) = self.attempt(&guard, &mut |g| g.ex(b)) { return self.bin(op, x, y); }
                }
                if self.trial.is_some() { return Err(TRIAL.into()); }
                let (r, end) = (self.reg(B), self.lab());
                self.put(format_args!("mov.pred {r}, {p}"));
                self.put(format_args!("@{}{p} bra $L{end}", if *op == "&&" { "!" } else { "" }));
                let before = self.snap();
                let y = self.ex(b)?;
                let q = self.in_reg(&y);
                self.put(format_args!("mov.pred {r}, {q}"));
                self.at_label(end);
                self.meet(before);
                Ok(V::r(B, r))
            }
            X::Bin(op, a, b) => {
                // x / sqrt(d) in f32: 1 / sqrt is one operation of the card, root and division are two, and it is nearer to the right number
                if let ("/", X::Call(f, v)) = (*op, &**b) {
                    if &**f == "sqrt" {
                        let (x, d) = (self.ex(a)?, self.ex(&v[0])?);
                        let turned = x.t == F && d.t == F && d.konst().is_none();
                        let y = if turned { self.op1("rsqrt.approx.ftz.f32", F, &d) } else { self.built_in("sqrt", vec![d])? }; // (.ftz as in root and division: without it the card needs more steps)
                        return self.bin(if turned { "*" } else { op }, x, y);
                    }
                }
                let (x, y) = (self.ex(a)?, self.ex(b)?);
                self.bin(op, x, y)
            }
            X::If(c, a, b) => {
                let c = self.ex(c)?;
                if let Some(C::B(v)) = c.konst() { return self.ex(if v { a } else { b }); }
                let p = self.in_reg(&c);
                if light(a) && light(b) {
                    let (x, y) = (self.ex(a)?, self.ex(b)?);
                    return self.select(&p, x, y);
                }
                if self.run.is_some() && self.trial.is_none() && mild(a) && mild(b) {
                    let no = self.op1("not.pred", B, &c);
                    let no = self.in_reg(&no);
                    let both = self.attempt(&p, &mut |g| { let x = g.ex(a)?; g.trial.as_mut().unwrap().0 = no.clone(); Ok((x, g.ex(b)?)) });
                    if let Some((x, y)) = both { return self.select(&p, x, y); }
                }
                if self.trial.is_some() { return Err(TRIAL.into()); }
                // x ? list[i] : 0 needs no jump: the number is only asked for where the condition holds
                for (load, other, sign) in [(a, b, ""), (b, a, "!")] {
                    let X::At(n, i) = &**load else { continue };
                    let Some((k, s, t, size)) = self.view(n).filter(|_| self.is_buf(n) && !n.starts_with('v')) else { continue };
                    if !light(other) || !light(i) { continue; }
                    let z = self.ex(other)?;
                    let z = self.conv(z, t)?;
                    let at = self.address(&format!("%b_{k}"), size, i)?;
                    let (z, r) = (self.arg(&z), self.reg(t));
                    let way = if self.read_only(k) { "ld.global.nc" } else { "ld.global" };
                    self.put(format_args!("mov.{} {r}, {z}", t.b()));
                    self.put(format_args!("@{sign}{p} {way}.{s} {r}, [{at}]"));
                    return Ok(V::r(t, r));
                }
                let (other, end) = (self.lab(), self.lab());
                self.put(format_args!("@!{p} bra $L{other}"));
                let before = self.snap();
                let x = self.ex(a)?;
                // the type of the other side is needed before it is written: both sides have the same one in these texts, up to a constant
                let t = x.t;
                let place = match t { U2 => Var::Two(U, self.reg(U), self.reg(U)), D2 => Var::Two(D, self.reg(D), self.reg(D)), _ => Var::Reg(t, self.reg(t)) };
                self.set(&place, x)?;
                self.put(format_args!("bra $L{end}"));
                self.at_label(other);
                let first = std::mem::replace(&mut self.known, before);
                let y = self.ex(b)?;
                self.set(&place, y)?;
                self.at_label(end);
                self.meet(first);
                Ok(self.value(&place))
            }
            X::Set(p, op, v) => {
                let v = self.ex(v)?;
                match &**p {
                    X::Var(n) => {
                        let var = self.find(n)?.clone();
                        let v = if op.is_empty() { v } else { let old = self.ex(p)?; let t = old.t; let r = self.bin(op, old, v)?; self.conv(r, t)? };
                        if let Some((guard, depth)) = self.trial.clone() {
                            if !matches!(var, Var::Reg(..)) { return Err(TRIAL.into()); }
                            if !self.scopes[depth..].iter().any(|s| s.contains_key(n)) {
                                let old = self.ex(p)?;
                                let (t, x) = (old.t, self.conv(v.clone(), old.t)?);
                                let x = self.select(&guard, x, old)?;
                                let x = self.conv(x, t)?;
                                self.set(&var, x)?;
                                return Ok(v);
                            }
                        }
                        self.set(&var, v.clone())?;
                        Ok(v)
                    }
                    X::At(n, i) => {
                        let v = if op.is_empty() { v } else { let old = self.ex(p)?; self.bin(op, old, v)? };
                        self.store(n, i, v.clone())?;
                        Ok(v)
                    }
                    X::Part(a, k) => {
                        if self.trial.is_some() { return Err(TRIAL.into()); }
                        let X::Var(n) = &**a else { return Err("a part of something".into()) };
                        let Var::Two(t, x, y) = self.find(n)?.clone() else { return Err("a part of a number".into()) };
                        let v = if op.is_empty() { v } else { let old = self.ex(p)?; self.bin(op, old, v)? };
                        self.mov(t, if *k == 0 { &x } else { &y }, &v)?;
                        Ok(v)
                    }
                    _ => Err("a value on the left".into()),
                }
            }
            X::Call(n, v) => self.call(n, v),
            X::Then(a, b) => { self.ex(a)?; self.ex(b) }
        }
    }
    fn select(&mut self, p: &Name, x: V, y: V) -> Res<V> {
        if let (K::Two(..), K::Two(..)) = (&x.k, &y.k) {
            let t = x.t;
            let ((a, b), (c, d)) = (self.two(x)?, self.two(y)?);
            let (l, h) = (self.select(p, a, c)?, self.select(p, b, d)?);
            return Ok(V { t, k: K::Two(Box::new(l), Box::new(h)) });
        }
        let t = promote(x.t, y.t);
        let (x, y) = (self.conv(x, t)?, self.conv(y, t)?);
        if t == B {
            let c = V::r(B, *p);
            let n = self.op1("not.pred", B, &c);
            let (a, b) = (self.bin("&&", c, x)?, self.bin("&&", n, y)?);
            return self.bin("||", a, b);
        }
        let (a, b, r) = (self.arg(&x), self.arg(&y), self.reg(t));
        self.put(format_args!("selp.{} {r}, {a}, {b}, {p}", t.b()));
        Ok(V::r(t, r))
    }
    /// Two ways come together: only what both know is still known.
    fn meet(&mut self, other: Known) { self.known.retain(|k, v| other.get(k).is_some_and(|w| same(v, w))); self.spare.push(other); }

    fn call(&mut self, n: &Rc<str>, v: &[X]) -> Res<V> {
        if &**n == "run_" {
            let (at, k, end) = (self.ex(&v[0])?, self.ex(&v[1])?, self.ex(&v[2])?);
            let k = k.konst().and_then(|c| c.int()).unwrap_or(0) as i64;
            self.run = if k > 0 { Some((self.in_reg(&at), k, if let K::R(r) = end.k { Some(r) } else { None })) } else { None };
            self.copies.clear();
            self.got.clear();
            return Ok(V::c(C::I(0)));
        }
        // (again.rs: this number goes into the next round, which stands right behind)
        if &**n == "firm_" {
            if let X::Var(x) = &v[0] { if let Var::Reg(_, r) = self.find(x)?.clone() { super::glsl::firm(&mut self.out, &r); } }
            return Ok(V::c(C::I(0)));
        }
        if &**n == "wrapU" && self.run.is_some() {
            let (a, b) = (self.ex(&v[0])?, self.ex(&v[1])?);
            let (a, b) = (self.conv(a, U)?, self.conv(b, U)?);
            return self.wrap(a, b);
        }
        if let Some(f) = self.text.funcs.get(n).cloned() { return self.inline(n, &f, v); }
        if let Some(v) = self.of_rows(n, v)? { return Ok(v); }
        if let Some(t) = T::of(n) {
            if matches!(t, U2 | D2) {
                let one = if t == U2 { U } else { D };
                let (a, b) = (self.ex(&v[0])?, self.ex(&v[1])?);
                let (a, b) = (self.conv(a, one)?, self.conv(b, one)?);
                return Ok(V { t, k: K::Two(Box::new(a), Box::new(b)) });
            }
            let a = self.ex(&v[0])?;
            return self.conv(a, t);
        }
        if let Some(op) = n.strip_prefix("atomic") {
            let X::At(b, i) = &v[0] else { return Err("an atomic operation on something else".into()) };
            if let Ok(Var::Shared(t, name)) = self.find(b).cloned() {
                let x = self.ex(&v[1])?;
                let x = self.conv(x, t)?;
                let at = self.ex(i)?;
                let base = self.reg(UL);
                self.put(format_args!("mov.u64 {base}, {name}"));
                let (at, x, r) = (self.element(&base, t.size(), at)?, self.in_reg(&x), self.reg(t));
                let op = match op { "Add" => format!("add.{}", t.s()), "Min" => format!("min.{}", t.s()), "Max" => format!("max.{}", t.s()), _ => format!("{}.{}", op.to_lowercase(), t.b()) };
                self.put(format_args!("atom.shared.{op} {r}, [{at}], {x}"));
                return Ok(V::r(t, r));
            }
            let (base, s, t, size) = if &**b == "err_" { ("%b_err".to_string(), "u32", U, 4) } else { let (k, s, t, size) = self.view(b).ok_or("a buffer")?; (format!("%b_{k}"), s, t, size) };
            let mut a = vec![];
            for x in &v[1..] { let y = self.ex(x)?; a.push(self.conv(y, t)?); }
            let at = self.address(&base, size, i)?;
            let bits = t.b();
            // reading with `| 0` is only a load that nobody may leave out
            if op == "Or" && a[0].konst().and_then(|c| c.int()) == Some(0) {
                let r = self.reg(t);
                self.put(format_args!("ld.volatile.global.{s} {r}, [{at}]"));
                return Ok(V::r(t, r));
            }
            let args: Vec<Name> = a.iter().map(|x| self.in_reg(x)).collect();
            let r = self.reg(t);
            let name = match op { "Add" => format!("add.{s}"), "Min" => format!("min.{s}"), "Max" => format!("max.{s}"), "And" => format!("and.{bits}"), "Or" => format!("or.{bits}"), "Xor" => format!("xor.{bits}"), "Exchange" => format!("exch.{bits}"), "CompSwap" => format!("cas.{bits}"), _ => return Err(format!("{n}()")) };
            self.put(format_args!("atom.global.{name} {r}, [{at}], {}", list(&args)));
            return Ok(V::r(t, r));
        }
        if &**n == "subgroupElect" {
            let i = self.ex(&X::Var("gl_LocalInvocationIndex".into()))?;
            let i = self.bin("&", i, V::c(C::U(31)))?;
            return self.bin("==", i, V::c(C::U(0)));
        }
        if let Some(op) = n.strip_prefix("group") {
            // first every warp, then the eight of them
            self.sums = true;
            let one = self.call(&format!("subgroup{op}").into(), v)?;
            let t = one.t;
            let i = self.ex(&X::Var("gl_LocalInvocationIndex".into()))?;
            let (lane, warp) = (self.bin("&", i.clone(), V::c(C::U(31)))?, self.bin(">>", i, V::c(C::U(5)))?);
            let first = self.bin("==", lane, V::c(C::U(0)))?;
            let (p, base, x) = (self.in_reg(&first), self.reg(UL), self.in_reg(&one));
            self.put(format_args!("mov.u64 {base}, warps_"));
            let at = self.element(&base, 4, warp)?;
            self.put(format_args!("@{p} st.shared.b32 [{at}], {x}"));
            self.put(format_args!("bar.sync 0"));
            let mut a: Option<V> = None;
            for k in 0..GROUP / 32 {
                let r = self.reg(t);
                self.put(format_args!("ld.shared.{} {r}, [{base}+{}]", t.s(), k * 4));
                let b = V::r(t, r);
                a = Some(match a { None => b, Some(a) => match op { "Add" => self.bin("+", a, b)?, "Min" => self.built_in("min", vec![a, b])?, "Max" => self.built_in("max", vec![a, b])?, _ => return Err(format!("{n}()")) } });
            }
            self.put(format_args!("bar.sync 0"));
            return Ok(a.unwrap());
        }
        if let Some(op) = n.strip_prefix("subgroup") {
            let a = self.ex(&v[0])?;
            if matches!(op, "All" | "Any") {
                let (p, r) = (self.in_reg(&a), self.reg(B));
                self.put(format_args!("vote.sync.{}.pred {r}, {p}, -1", if op == "All" { "all" } else { "any" }));
                return Ok(V::r(B, r));
            }
            // half of the threads give their numbers to the others, five times
            let (t, mut a) = (a.t, V::r(a.t, self.in_reg(&a)));
            for far in [16, 8, 4, 2, 1] {
                let (p, r) = (self.in_reg(&a), self.reg(t));
                self.put(format_args!("shfl.sync.bfly.b32 {r}, {p}, {far}, 0x1f, 0xffffffff"));
                let b = V::r(t, r);
                a = match op { "Add" => self.bin("+", a, b)?, "Mul" => self.bin("*", a, b)?, "And" => self.bin("&", a, b)?, "Or" => self.bin("|", a, b)?, "Xor" => self.bin("^", a, b)?, "Min" => self.built_in("min", vec![a, b])?, "Max" => self.built_in("max", vec![a, b])?, _ => return Err(format!("{n}()")) };
            }
            return Ok(a);
        }
        if &**n == "barrier" { self.put(format_args!("bar.sync 0")); return Ok(V::c(C::I(0))); }
        if matches!(&**n, "imulExtended" | "umulExtended") {
            let t = if &**n == "imulExtended" { I } else { U };
            let (a, b) = (self.ex(&v[0])?, self.ex(&v[1])?);
            let (a, b) = (self.conv(a, t)?, self.conv(b, t)?);
            let hi = self.op2(&format!("mul.hi.{}", t.s()), t, &a, &b);
            let lo = self.op2(&format!("mul.lo.{}", t.s()), t, &a, &b);
            for (x, r) in [(&v[2], hi), (&v[3], lo)] {
                let X::Var(n) = x else { return Err("a variable for a half".into()) };
                let var = self.find(n)?.clone();
                self.set(&var, r)?;
            }
            return Ok(V::c(C::I(0)));
        }
        let mut a = vec![];
        for x in v { a.push(self.ex(x)?); }
        self.built_in(n, a)
    }

    fn built_in(&mut self, n: &str, a: Vec<V>) -> Res<V> {
        let t = a[0].t;
        let near = |c: f64, t: T| V::c(if t == D { C::D(c) } else { C::F(c as f32) });
        let known: Vec<f64> = a.iter().filter_map(|v| v.konst()).map(|c| c.real()).collect();
        Ok(match n {
            "uintBitsToFloat" | "floatBitsToUint" | "floatBitsToInt" => {
                let to = match n { "uintBitsToFloat" => F, "floatBitsToUint" => U, _ => I };
                match a[0].konst() { Some(C::U(v)) => return Ok(V::c(C::F(f32::from_bits(v)))), Some(C::F(v)) => return Ok(V::c(C::U(v.to_bits()).to(to))), _ => {} }
                self.op1("mov.b32", to, &a[0])
            }
            "packUint2x32" | "packDouble2x32" => {
                let (x, y) = self.two(a.into_iter().next().unwrap())?;
                let to = if n == "packUint2x32" { UL } else { D };
                if let (Some(p), Some(q)) = (x.konst().and_then(|c| c.int()), y.konst().and_then(|c| c.int())) {
                    let v = p as u32 as u64 | (q as u32 as u64) << 32;
                    return Ok(V::c(if to == UL { C::UL(v) } else { C::D(f64::from_bits(v)) }));
                }
                let (x, y, r) = (self.in_reg(&x), self.in_reg(&y), self.reg(to));
                self.put(format_args!("mov.b64 {r}, {{{x}, {y}}}"));
                V::r(to, r)
            }
            "unpackUint2x32" | "unpackDouble2x32" => {
                let bits = match a[0].konst() { Some(C::UL(v)) => Some(v), Some(C::D(v)) => Some(v.to_bits()), _ => None };
                let (x, y) = if let Some(v) = bits { (V::c(C::U(v as u32)), V::c(C::U((v >> 32) as u32))) } else {
                    let (v, x, y) = (self.in_reg(&a[0]), self.reg(U), self.reg(U));
                    self.put(format_args!("mov.b64 {{{x}, {y}}}, {v}"));
                    (V::r(U, x), V::r(U, y))
                };
                V { t: U2, k: K::Two(Box::new(x), Box::new(y)) }
            }
            "min" | "max" => {
                let t = promote(a[0].t, a[1].t);
                let (x, y) = (self.conv(a[0].clone(), t)?, self.conv(a[1].clone(), t)?);
                if let (Some(p), Some(q)) = (x.konst(), y.konst()) { let less = calc("<", p, q) == Some(C::B(true)); return Ok(V::c(if less == (n == "min") { p } else { q })); }
                self.op2(&named(format_args!("{n}.{}", t.s())), t, &x, &y)
            }
            "clamp" => { let x = self.built_in("max", vec![a[0].clone(), a[1].clone()])?; self.built_in("min", vec![x, a[2].clone()])? }
            "abs" => {
                if let Some(c) = a[0].konst() { return Ok(V::c(match c { C::F(v) => C::F(v.abs()), C::D(v) => C::D(v.abs()), c => C::whole(c.int().unwrap().abs(), c.t()) })); }
                if matches!(t, U | UL) { return Ok(a[0].clone()); }
                self.op1(&format!("abs.{}", t.s()), t, &a[0])
            }
            "sign" => {
                let (p, q) = (self.bin(">", a[0].clone(), V::c(C::whole(0, t)))?, self.bin("<", a[0].clone(), V::c(C::whole(0, t)))?);
                let (p, q) = (self.conv(p, t)?, self.conv(q, t)?);
                self.bin("-", p, q)?
            }
            "floor" | "ceil" | "trunc" | "roundEven" => self.op1(&format!("cvt.{}.{1}.{1}", match n { "floor" => "rmi", "ceil" => "rpi", "trunc" => "rzi", _ => "rni" }, t.s()), t, &a[0]),
            "fract" => { let f = self.built_in("floor", a.clone())?; self.bin("-", a[0].clone(), f)? }
            "mod" => { let q = self.bin("/", a[0].clone(), a[1].clone())?; let f = self.built_in("floor", vec![q])?; let p = self.bin("*", a[1].clone(), f)?; self.bin("-", a[0].clone(), p)? }
            "fma" => {
                let (x, y, z, r) = (self.in_reg(&a[0]), self.in_reg(&a[1]), self.in_reg(&a[2]), self.reg(t));
                self.put(format_args!("fma.rn.{} {r}, {x}, {y}, {z}", t.s()));
                V::r(t, r)
            }
            "sqrt" => {
                if let ([v], F) = (&known[..], t) { return Ok(V::c(C::F((*v as f32).sqrt()))); }
                self.op1(if t == D { "sqrt.rn.f64" } else { "sqrt.approx.ftz.f32" }, t, &a[0])
            }
            "inversesqrt" => self.op1("rsqrt.approx.f32", F, &a[0]),
            "isnan" | "isinf" => {
                if n == "isnan" { return Ok(self.op2(&format!("setp.nan.{}", t.s()), B, &a[0], &a[0].clone())); }
                let x = self.built_in("abs", a)?;
                self.bin("==", x, near(f64::INFINITY, t))?
            }
            "bitCount" => self.op1("popc.b32", I, &a[0]),
            "findMSB" => { let n = if t == I { "bfind.s32" } else { "bfind.u32" }; self.op1(n, I, &a[0]) }
            "findLSB" => { let r = self.op1("brev.b32", U, &a[0]); self.op1("clz.b32", I, &r) }
            "bitfieldExtract" => {
                let (x, y, z, r) = (self.in_reg(&a[0]), self.arg(&a[1]), self.arg(&a[2]), self.reg(t));
                self.put(format_args!("bfe.{} {r}, {x}, {y}, {z}", t.s()));
                V::r(t, r)
            }
            "bitfieldInsert" => {
                let (x, y, p, l, r) = (self.in_reg(&a[0]), self.in_reg(&a[1]), self.arg(&a[2]), self.arg(&a[3]), self.reg(t));
                self.put(format_args!("bfi.b32 {r}, {y}, {x}, {p}, {l}"));
                V::r(t, r)
            }
            "sin" | "cos" if t == F => self.op1(&format!("{n}.approx.f32"), F, &a[0]),
            "tan" => { let (s, c) = (self.op1("sin.approx.f32", F, &a[0]), self.op1("cos.approx.f32", F, &a[0])); self.bin("/", s, c)? }
            "exp2" => self.op1("ex2.approx.f32", F, &a[0]),
            "log2" => self.op1("lg2.approx.f32", F, &a[0]),
            "exp" => {
                // in two parts, so that large arguments do not lose digits
                let x = a[0].clone();
                let k = self.bin("*", x.clone(), near(std::f64::consts::LOG2_E, F))?;
                let k = self.built_in("roundEven", vec![k])?;
                let m = self.op1("neg.f32", F, &k);
                let r = self.built_in("fma", vec![m.clone(), near(0.693145751953125, F), x])?;
                let r = self.built_in("fma", vec![m, near(1.428606765330187e-06, F), r])?;
                let r = self.bin("*", r, near(std::f64::consts::LOG2_E, F))?;
                let (p, q) = (self.op1("ex2.approx.f32", F, &r), self.op1("ex2.approx.f32", F, &k));
                self.bin("*", p, q)?
            }
            "log" => { let r = self.op1("lg2.approx.f32", F, &a[0]); self.bin("*", r, near(std::f64::consts::LN_2, F))? }
            "pow" => { let r = self.op1("lg2.approx.f32", F, &a[0]); let r = self.bin("*", r, a[1].clone())?; self.op1("ex2.approx.f32", F, &r) }
            "asin" | "acos" | "atan" | "sinh" | "cosh" | "tanh" | "asinh" | "acosh" | "atanh" => {
                let name: Rc<str> = format!("{n}{}_", a.len()).into();
                let f = self.text.funcs.get(&name).cloned().ok_or_else(|| format!("the function {name}"))?;
                // their arguments are ready
                let names: Vec<Rc<str>> = (0..a.len()).map(|i| format!("{name}{i}").into()).collect();
                let at = self.open();
                for (m, v) in names.iter().zip(a) { let var = self.declare(m, F); self.set(&var, v)?; }
                let r = self.inline(&name, &f, &names.into_iter().map(X::Var).collect::<Vec<_>>());
                self.close(at);
                r?
            }
            _ => return Err(format!("the function {n}()")),
        })
    }

    fn inline(&mut self, n: &str, f: &Func, v: &[X]) -> Res<V> {
        self.depth += 1;
        if self.depth > 24 || v.len() != f.params.len() { return Err(format!("the call of {n}()")); }
        let mut inner: HashMap<Rc<str>, Var> = HashMap::default();
        let mine = self.mine.len();
        let mut changed: HashSet<Rc<str>> = HashSet::default();
        if self.run.is_some() {
            f.body.iter().for_each(|s| changed.extend(changes(s)));
            if f.params.iter().any(|p| p.2) { changed.extend(f.params.iter().map(|p| p.0.clone())); }
        }
        for ((p, t, out), x) in f.params.iter().zip(v) {
            if *out {
                let X::Var(m) = x else { return Err("a variable for inout".into()) };
                inner.insert(p.clone(), self.find(m)?.clone());
                continue;
            }
            // in a run the same number has the same register everywhere, as long as nobody changes it
            let same = self.run.is_some() && !changed.contains(p) && { let mut own = true; each_expr(x, &mut |e| if let X::Var(n) = e { own &= !self.scopes[0].contains_key(n) }); own };
            let x = self.ex(x)?;
            let x = if matches!(t, U2 | D2) { x } else { self.conv(x, *t)? };
            if let (true, K::R(r)) = (same, &x.k) { inner.insert(p.clone(), Var::Reg(*t, r.clone())); continue; }
            // a register of its own, because the function may change it, and the variable that stands here, too
            let own = match t { U2 => Var::Two(U, self.reg(U), self.reg(U)), D2 => Var::Two(D, self.reg(D), self.reg(D)), _ => Var::Reg(*t, self.reg(*t)) };
            self.set(&own, x)?;
            self.own(&own);
            inner.insert(p.clone(), own);
        }
        // it sees the variables of the whole program, and its own
        let outside = self.scopes.split_off(1);
        self.scopes.push(inner);
        let place = match f.ret { Void => None, U2 => Some(Var::Two(U, self.reg(U), self.reg(U))), D2 => Some(Var::Two(D, self.reg(D), self.reg(D))), t => Some(Var::Reg(t, self.reg(t))) };
        let end = self.lab();
        self.ret.push((end, place.clone(), vec![], mine));
        let loops = std::mem::take(&mut self.loops);
        match f.body.split_last() {
            // a return at the end needs no jump
            Some((S::Return(Some(e)), b)) if self.run.is_some() && place.is_some() => {
                let at = self.open();
                for s in b { if !self.dead { self.stmt(s)?; } }
                if !self.dead { let v = self.ex(e)?; self.set(place.as_ref().unwrap(), v)?; }
                self.close(at);
            }
            _ => self.block(&f.body)?,
        }
        self.loops = loops;
        let (_, _, mut ways, _) = self.ret.pop().unwrap();
        if ways.is_empty() && self.dead { return Err(format!("{n}() never returns")); }
        if self.run.is_none() || !ways.is_empty() {
            if !self.dead { ways.push(std::mem::take(&mut self.known)); }
            self.at_label(end);
            let mut ways = ways.into_iter();
            self.known = ways.next().unwrap();
            ways.for_each(|w| self.meet(w));
        }
        self.dead = false;
        self.scopes.truncate(1);
        self.scopes.extend(outside);
        self.depth -= 1;
        let v = place.as_ref().map_or(V::c(C::I(0)), |p| self.value(p));
        // its variables are gone, and the place of the value is only another name for it
        if let Some(p) = place { self.own(&p); }
        self.forget(mine);
        Ok(v)
    }

    // ---------------------------------------------------------------- statements

    fn block(&mut self, b: &[S]) -> Res<()> {
        let at = self.open();
        for s in b {
            if self.dead { break; }
            self.stmt(s)?;
        }
        self.close(at);
        Ok(())
    }
    fn one(&mut self, s: &S) -> Res<()> { if let S::Block(b) = s { self.block(b) } else { self.block(std::slice::from_ref(s)) } }

    fn stmt(&mut self, s: &S) -> Res<()> {
        match s {
            S::Block(b) => self.block(b)?,
            S::Decl(t, v) => for (n, k, e) in v {
                if let Some(k) = k {
                    if *k <= SHORT && !self.lists.contains(n) {
                        // (its elements are set before they are read)
                        let r: Vec<Name> = (0..*k).map(|_| self.reg(*t)).collect();
                        self.mine.extend(&r);
                        self.scopes.last_mut().unwrap().insert(n.clone(), Var::Regs(*t, Rc::new(r)));
                        continue;
                    }
                    let at = self.memory;
                    self.memory += (k * t.size() + 7) & !7;
                    self.scopes.last_mut().unwrap().insert(n.clone(), Var::List(*t, at, *k));
                    continue;
                }
                let x = match e { Some(e) => Some(self.ex(e)?), None => None };
                let var = self.declare(n, *t);
                match x {
                    Some(x) => self.set(&var, x)?,
                    None => if let Var::Reg(t, r) = &var { let z = V::c(C::whole(0, *t)); self.mov(*t, r, &z)?; self.known.remove(r); }, // never read before it is set
                }
            },
            S::Do(e) => { self.ex(e)?; }
            S::If(c, a, b) => {
                let c = self.ex(c)?;
                if let Some(C::B(v)) = c.konst() {
                    return if v { self.one(a) } else if let Some(b) = b { self.one(b) } else { Ok(()) };
                }
                let p = self.in_reg(&c);
                if self.run.is_some() && self.trial.is_none() && gentle(a) && b.as_ref().map_or(true, |b| gentle(b)) {
                    // a register of its own: the condition may be a variable that is set there
                    let (own, p) = (self.reg(B), p.clone());
                    self.put(format_args!("mov.pred {own}, {p}"));
                    let p = own;
                    let done = self.attempt(&p, &mut |g| {
                        g.both(&p, a)?;
                        if let Some(b) = b { let no = g.op1("not.pred", B, &V::r(B, p.clone())); let no = g.in_reg(&no); g.both(&no, b)?; }
                        Ok(())
                    });
                    if done.is_some() { return Ok(()); }
                }
                if self.trial.is_some() { return Err(TRIAL.into()); }
                let (other, end) = (self.lab(), self.lab());
                self.put(format_args!("@!{p} bra $L{other}"));
                let before = self.snap();
                self.one(a)?;
                let (gone, first) = (self.dead, std::mem::replace(&mut self.known, before));
                self.dead = false;
                if b.is_some() && !gone { self.put(format_args!("bra $L{end}")); }
                self.at_label(other);
                if let Some(b) = b { self.one(b)?; self.at_label(end); }
                match (gone, self.dead) {
                    (true, _) => self.spare.push(first),
                    (_, true) => { self.known = first; self.dead = false; }
                    _ => self.meet(first),
                }
            }
            S::Loop { first, cond, step, body } => {
                let at = self.open();
                if let Some(f) = first { self.stmt(f)?; }
                self.repeat(cond.as_ref(), step, body)?;
                self.close(at);
            }
            S::Break | S::Continue => {
                let l = *self.loops.last().ok_or("break outside of a loop")?;
                let to = if matches!(s, S::Break) { l.0 } else { l.1 };
                self.put(format_args!("bra $L{to}"));
                self.dead = true;
            }
            S::Return(e) => {
                let v = match e { Some(e) => Some(self.ex(e)?), None => None };
                let Some((end, place, mine)) = self.ret.last().map(|r| (r.0, r.1.clone(), r.3)) else { return Err("return outside of a function".into()) };
                if let (Some(v), Some(p)) = (v, place) { self.set(&p, v)?; }
                self.put(format_args!("bra $L{end}"));
                // (nobody asks what is known behind it)
                let mut k = std::mem::take(&mut self.known);
                for r in &self.mine[mine..] { k.remove(r); }
                self.ret.last_mut().unwrap().2.push(k);
                self.dead = true;
            }
        }
        Ok(())
    }

    /// How many rounds, when it is known: `i < n; i += k` with known i and n that the body leaves alone
    fn rounds(&mut self, cond: Option<&X>, step: &[X], body: &S) -> Option<usize> {
        let (Some(X::Bin(op @ ("<" | "<=" | ">" | ">="), a, b)), [X::Set(p, by @ ("+" | "-"), k)]) = (cond, step) else { return None };
        let (X::Var(i), X::Var(j), X::C(k)) = (&**a, &**p, &**k) else { return None };
        if i != j { return None; }
        let mut bad = false;
        let changed = changes(body);
        each(body, &mut |s| bad |= matches!(s, S::Break | S::Continue), &mut |_| {});
        let end = match &**b { X::Var(n) => { bad |= changed.contains(n); n.clone() } X::C(_) => i.clone(), _ => return None };
        if bad || changed.contains(i) || changed.contains(&end) { return None; }
        let (mut x, y, k) = (self.ex(a).ok()?.konst()?.int()?, self.ex(b).ok()?.konst()?.int()?, k.int()? * if *by == "-" { -1 } else { 1 });
        let most = if !super::fours::off() && self.lists_in(body) { 2 * ROUNDS } else { ROUNDS };
        let mut n = 0;
        while match *op { "<" => x < y, "<=" => x <= y, ">" => x > y, _ => x >= y } { n += 1; x += k; if n > most { return None; } }
        Some(n)
    }
    /// Does it use the elements of a short list? They are registers, as long as every index is known
    fn lists_in(&self, body: &S) -> bool {
        let mut list = false;
        each(body, &mut |_| {}, &mut |e| if let X::At(n, _) = e { list |= matches!(self.find(n), Ok(Var::Regs(..))) });
        list
    }
    /// A loop that goes through a short list: as a loop it would have the list in slow memory. So it is written out when the text really becomes short enough, whatever
    /// `weight` says, which also counts the calculation of places that are known then. None: it was too much, and nothing has happened
    fn written_out(&mut self, cond: Option<&X>, step: &[X], body: &S) -> Option<Res<()>> {
        if self.run.is_some() || self.trial.is_some() || super::fours::off() || !self.lists_in(body) { return None; }
        let n = self.rounds(cond, step, body)?;
        if n * self.weight(body, 0) > 40 * WRITTEN_OUT { return None; }
        let (known, old, work) = (self.snap(), (self.out.len(), self.n, self.label, self.memory), self.work);
        let marks = (self.ready.mark(), self.products.mark(), self.shifted.mark());
        for _ in 0..n {
            if self.dead { break; }
            if let Err(e) = self.one(body) { return Some(Err(e)); }
            if !self.dead { for x in step { if let Err(e) = self.ex(x) { return Some(Err(e)); } } }
            if self.work - work > WRITTEN_OUT {
                self.out.truncate(old.0);
                (self.n, self.label, self.memory, self.known, self.work) = (old.1, old.2, old.3, known, work);
                self.ready.back(marks.0);
                self.products.back(marks.1);
                self.shifted.back(marks.2);
                self.dead = false;
                return None;
            }
        }
        self.ready.done();
        self.products.done();
        self.shifted.done();
        self.spare.push(known);
        Some(Ok(()))
    }
    fn repeat(&mut self, cond: Option<&X>, step: &[X], body: &S) -> Res<()> {
        if let Some(n) = self.rounds(cond, step, body) {
            if n * self.weight(body, 0) <= WRITTEN_OUT {
                for _ in 0..n {
                    if self.dead { return Ok(()); }
                    self.one(body)?;
                    if !self.dead { for x in step { self.ex(x)?; } }
                }
                return Ok(());
            }
        }
        if let Some(done) = self.written_out(cond, step, body) { return done; }
        // what the loop changes is not known in it, nor behind it
        let mut names = changes(body);
        let mut calls: Vec<Rc<str>> = vec![];
        let mut look = |e: &X| { if let X::Call(n, _) = e { calls.push(n.clone()); } if let X::Set(p, ..) = e { names.extend(root(p)) } };
        cond.iter().for_each(|c| each_expr(c, &mut look));
        step.iter().for_each(|c| each_expr(c, &mut look));
        each(body, &mut |_| {}, &mut |e| if let X::Call(n, _) = e { calls.push(n.clone()) });
        let mut gone: Vec<Var> = names.iter().filter_map(|n| self.find(n).ok().cloned()).collect();
        // functions may change variables of the whole program: those that are set in them, and in the ones that they call
        let (mut set, mut seen): (HashSet<Rc<str>>, HashSet<Rc<str>>) = (HashSet::default(), HashSet::default());
        while let Some(n) = calls.pop() {
            if !seen.insert(n.clone()) { continue; }
            for s in self.text.funcs.get(&n).iter().flat_map(|f| f.body.iter()) {
                set.extend(changes(s));
                each(s, &mut |_| {}, &mut |e| if let X::Call(m, _) = e { calls.push(m.clone()) });
            }
        }
        gone.extend(self.scopes[0].iter().filter(|x| set.contains(x.0)).map(|x| x.1.clone()));
        for v in gone {
            match v { Var::Reg(_, r) => { self.known.remove(&r); } Var::Two(_, a, b) => { self.known.remove(&a); self.known.remove(&b); } Var::Regs(_, v) => v.iter().for_each(|r| drop(self.known.remove(r))), _ => {} }
        }
        let inside = self.known.clone();
        let (top, next, end) = (self.lab(), self.lab(), self.lab());
        let mut work = false;
        if let Some(c) = cond { each_expr(c, &mut |e| work |= matches!(e, X::Bin("*" | "/", ..) | X::Call(..) | X::At(..))); }
        if work && step.is_empty() {
            self.at_label(top);
            let mut whole = cond.unwrap();
            if let X::Bin("&&", a, b) = whole {
                if light(a) {
                    let c = self.ex(a)?;
                    if let Some(C::B(false)) = c.konst() { self.at_label(end); self.known = inside; return Ok(()); }
                    if c.konst().is_none() { let p = self.in_reg(&c); self.put(format_args!("@!{p} bra $L{end}")); }
                    whole = b;
                }
            }
            let c = self.ex(whole)?;
            if let Some(C::B(false)) = c.konst() { self.at_label(end); self.known = inside; return Ok(()); }
            if c.konst().is_none() { let p = self.in_reg(&c); self.put(format_args!("@!{p} bra $L{end}")); }
            self.loops.push((end, next));
            self.one(body)?;
            self.loops.pop();
            if !self.dead { if let Some(x) = inside.iter().find(|(k, v)| !self.known.get(*k).is_some_and(|w| same(v, w))) { return Err(format!("{} changes in a loop", x.0)); } }
            self.dead = false;
            self.at_label(next);
            self.put(format_args!("bra $L{top}"));
            self.at_label(end);
            self.known = inside;
            return Ok(());
        }
        // the question stands in front and at the end, so that a round has one jump
        let ask = |g: &mut Self, to: u32, when: bool| -> Res<bool> {
            let Some(c) = cond else { if when { g.put(format_args!("bra $L{to}")); } return Ok(true) };
            let c = g.ex(c)?;
            match c.konst() {
                Some(C::B(v)) => { if v == when { g.put(format_args!("bra $L{to}")); } Ok(v) }
                _ => { let p = g.in_reg(&c); g.put(format_args!("@{}{p} bra $L{to}", if when { "" } else { "!" })); Ok(true) }
            }
        };
        if !ask(self, end, false)? { self.at_label(end); return Ok(()); }
        self.at_label(top);
        // an index that comes out of a list: with several rounds at a time the same piece of memory would be asked for several times
        let mut far = false;
        each(body, &mut |_| {}, &mut |e| far |= matches!(e, X::Call(n, _) if n.starts_with("try")));
        // the rounds of own.rs: when two of them stood side by side, NVIDIA's compiler could round something once that has to be rounded twice
        each(body, &mut |s| far |= matches!(s, S::Decl(_, v) if v.iter().any(|x| x.0.starts_with("own_rounds"))), &mut |_| {});
        if far && std::env::var("CYPRA_PTX_TRY").map_or(true, |v| !v.contains("unroll")) { self.out.push_str("  .pragma \"nounroll\";\n"); self.work += 1; }
        self.loops.push((end, next));
        self.one(body)?;
        self.loops.pop();
        if !self.dead { if let Some(x) = inside.iter().find(|(k, v)| !self.known.get(*k).is_some_and(|w| same(v, w))) { return Err(format!("{} changes in a loop", x.0)); } }
        self.dead = false;
        self.known = inside.clone();
        self.at_label(next);
        for x in step { self.ex(x)?; }
        for x in inside.keys().cloned().collect::<Vec<_>>() { if !self.known.contains_key(&x) { return Err(format!("{x} changes in a loop")); } }
        self.known = inside.clone();
        ask(self, top, true)?;
        self.at_label(end);
        self.known = inside;
        Ok(())
    }
    /// About how many instructions
    fn weight(&self, s: &S, depth: u32) -> usize {
        if depth > 6 { return WRITTEN_OUT; }
        let mut calls: Vec<Rc<str>> = vec![];
        let (mut n, mut loops) = (0, 0);
        each(s, &mut |s| loops += matches!(s, S::Loop { .. }) as usize, &mut |e| { n += !matches!(e, X::C(_) | X::Var(_)) as usize; if let X::Call(f, _) = e { calls.push(f.clone()) } });
        n += 4 * loops;
        for f in calls { if let Some(f) = self.text.funcs.get(&f) { n += f.body.iter().map(|s| self.weight(s, depth + 1)).sum::<usize>(); } }
        // loops inside that will be written out, too, count as if they had some rounds
        let mut inner = 0;
        each(s, &mut |s| if let S::Loop { body, .. } = s { let mut m = 0; each(body, &mut |_| {}, &mut |e| m += !matches!(e, X::C(_) | X::Var(_)) as usize); inner += 5 * m }, &mut |_| {});
        n + inner
    }
}
fn same(a: &C, b: &C) -> bool {
    match (a, b) { (C::F(x), C::F(y)) => x.to_bits() == y.to_bits(), (C::D(x), C::D(y)) => x.to_bits() == y.to_bits(), _ => a == b }
}
fn root(e: &X) -> Option<Rc<str>> {
    match e { X::Var(n) | X::At(n, _) => Some(n.clone()), X::Part(a, _) => root(a), _ => None }
}
/// Variables that are set there, also by functions that get them as inout
fn changes(s: &S) -> HashSet<Rc<str>> {
    let mut out = HashSet::default();
    each(s, &mut |_| {}, &mut |e| match e {
        X::Set(p, ..) => out.extend(root(p)),
        X::Call(_, v) => out.extend(v.iter().filter_map(|x| if let X::Var(n) = x { Some(n.clone()) } else { None })),
        _ => {}
    });
    out
}
/// Variables that nobody reads need no value: the place in a list that became registers, for example
fn unread(t: &mut Text) {
    fn clean(s: &mut S, read: &HashSet<Rc<str>>, more: &mut bool) {
        match s {
            S::Block(v) => {
                let n = v.len();
                v.retain(|s| !matches!(s, S::Do(X::Set(p, "", e)) if matches!(&**p, X::Var(n) if !read.contains(n)) && light(e)));
                *more |= v.len() != n;
                v.iter_mut().for_each(|s| clean(s, read, more));
            }
            S::If(_, a, b) => { clean(a, read, more); if let Some(b) = b { clean(b, read, more) } }
            S::Loop { body, .. } => clean(body, read, more),
            _ => {}
        }
    }
    loop {
        let mut read: HashSet<Rc<str>> = HashSet::default();
        // `a = ...` alone does not read a
        fn look(e: &X, read: &mut HashSet<Rc<str>>) {
            match e {
                X::Set(p, "", v) if matches!(**p, X::Var(_)) => look(v, read),
                X::Var(n) => { read.insert(n.clone()); }
                X::C(_) => {}
                X::At(n, a) => { read.insert(n.clone()); look(a, read) }
                X::Part(a, _) | X::Un(_, a) => look(a, read),
                X::Bin(_, a, b) | X::Set(a, _, b) | X::Then(a, b) => { look(a, read); look(b, read) }
                X::If(a, b, c) => { look(a, read); look(b, read); look(c, read) }
                X::Call(_, v) => v.iter().for_each(|x| look(x, read)),
            }
        }
        fn all(s: &S, read: &mut HashSet<Rc<str>>) {
            match s {
                S::Block(v) => v.iter().for_each(|s| all(s, read)),
                S::Decl(_, v) => v.iter().filter_map(|x| x.2.as_ref()).for_each(|e| look(e, read)),
                S::Do(e) | S::Return(Some(e)) => look(e, read),
                S::If(c, a, b) => { look(c, read); all(a, read); if let Some(b) = b { all(b, read) } }
                S::Loop { first, cond, step, body } => { if let Some(f) = first { all(f, read) } cond.iter().chain(step).for_each(|e| look(e, read)); all(body, read) }
                _ => {}
            }
        }
        t.globals.iter().for_each(|s| all(s, &mut read));
        t.funcs.values().for_each(|f| { f.body.iter().for_each(|s| all(s, &mut read)); read.extend(f.params.iter().filter(|p| p.2).map(|p| p.0.clone())); });
        // (a name of the whole program may be read by a function of the frame: those are never touched)
        t.globals.iter().for_each(|s| if let S::Decl(_, v) = s { read.extend(v.iter().map(|x| x.0.clone())) });
        let mut more = false;
        for f in t.funcs.values_mut() {
            let mut b = S::Block(f.body.clone());
            let mut now = false;
            clean(&mut b, &read, &mut now);
            if now { let S::Block(body) = b else { unreachable!() }; *f = Rc::new(Func { ret: f.ret, params: f.params.clone(), body }); more = true; }
        }
        if !more { return; }
    }
}
fn part(n: &str, k: u8) -> X { X::Part(Box::new(X::Var(n.into())), k) }
/// Four neighbours in memory that nobody writes are one instruction, and so are two: x, y, z and mass of a struct. The card asks for them once instead of four times.
/// It wants their address to be a multiple of the size of all of them: that is so when the number of the element is multiplied by it, because every buffer begins at a
/// multiple of 256 (std/gpucuda.h).
fn together(text: &str) -> String {
    let lines: Vec<&str> = text.lines().collect();
    // what stands in a register: `x = y * k`, and `x = buffer + y`
    let (mut times, mut based): (HashMap<&str, (&str, u64)>, HashMap<&str, &str>) = Default::default();
    for l in &lines {
        let Some(l) = l.strip_prefix("  ").and_then(|l| l.strip_suffix(';')) else { continue };
        let mut w = l.split([' ', ',']).filter(|x| !x.is_empty());
        let (Some(op), Some(r), Some(a), Some(b)) = (w.next(), w.next(), w.next(), w.next()) else { continue };
        match op {
            "mul.wide.u32" | "mul.lo.u32" | "mul.lo.s32" => if let Ok(k) = b.trim_end_matches('U').parse::<u64>() { times.insert(r, (a, k)); },
            "shl.b32" => if let Ok(k) = b.trim_end_matches('U').parse::<u32>() { if k < 16 { times.insert(r, (a, 1 << k)); } },
            "add.s64" if a.starts_with("%b_") => { based.insert(r, b); }
            _ => {}
        }
    }
    // a power of two that divides the distance from the beginning of the buffer
    let even = |r: &str| -> u64 {
        let Some(mut x) = based.get(r).copied() else { return 1 };
        let mut k = 1u64;
        for _ in 0..4 { let Some((y, n)) = times.get(x) else { break }; k = (k * (1 << n.trailing_zeros().min(8))).min(256); x = y; }
        k
    };
    // the loads of a piece of the program without jumps: type, address, distance -> line and register
    let mut gone: HashSet<usize> = HashSet::default();
    let mut new: HashMap<usize, String> = HashMap::default();
    let mut here: std::collections::BTreeMap<(&str, &str), std::collections::BTreeMap<u64, (usize, &str)>> = Default::default();
    let mut flush = |here: &mut std::collections::BTreeMap<(&str, &str), std::collections::BTreeMap<u64, (usize, &str)>>| {
        for ((t, r), at) in std::mem::take(here) {
            let k = even(r);
            let mut used: HashSet<u64> = HashSet::default();
            for n in [4u64, 2] {
                for &o in at.keys() {
                    if k < n * 4 || o % (n * 4) != 0 || (0..n).any(|i| used.contains(&(o + i * 4)) || !at.contains_key(&(o + i * 4))) { continue; }
                    let v: Vec<(usize, &str)> = (0..n).map(|i| at[&(o + i * 4)]).collect();
                    let first = v.iter().map(|x| x.0).min().unwrap();
                    gone.extend(v.iter().map(|x| x.0));
                    new.insert(first, format!("  ld.global.nc.v{n}.{t} {{{}}}, [{r}{}];", v.iter().map(|x| x.1).collect::<Vec<_>>().join(", "), if o == 0 { String::new() } else { format!("+{o}") }));
                    used.extend((0..n).map(|i| o + i * 4));
                }
            }
        }
    };
    for (n, l) in lines.iter().enumerate() {
        if l.starts_with('$') || l.contains(" bra ") || l.starts_with("  bra ") { flush(&mut here); continue; }
        let Some(rest) = l.strip_prefix("  ld.global.nc.") else { continue };
        let Some((t, rest)) = rest.split_once(' ') else { continue };
        if !matches!(t, "f32" | "u32" | "s32") { continue; }
        let Some((r, a)) = rest.trim_end_matches(';').split_once(", [") else { continue };
        let a = a.trim_end_matches(']');
        let (base, far) = match a.split_once('+') { Some((b, f)) => (b, f.parse::<u64>().ok()), None => (a, Some(0)) };
        if let Some(far) = far { here.entry((t, base)).or_default().entry(far).or_insert((n, r)); }
    }
    flush(&mut here);
    let mut o = String::with_capacity(text.len());
    for (n, l) in lines.iter().enumerate() {
        if let Some(x) = new.get(&n) { o.push_str(x); o.push('\n'); } else if !gone.contains(&n) { o.push_str(l); o.push('\n'); }
    }
    o
}
const SPECIAL: &[&str] = &["ctaid.x", "ctaid.y", "ctaid.z", "tid.x", "tid.y", "tid.z", "nctaid.x", "nctaid.y", "nctaid.z"];

/// Functions that the card does not have, in the words of the text; about 7 digits
const MORE: &str = "
float atan1_(float x) { float a = abs(x); bool f = a > 1.0; if (f) a = 1.0 / a; float z = a * a; float r = ((((((((0.0028662257 * z - 0.0161657367) * z + 0.0429096138) * z - 0.0752896400) * z + 0.1065626393) * z - 0.1420889944) * z + 0.1999355085) * z - 0.3333314528) * z) * a + a; if (f) r = 1.5707963268 - r; return x < 0.0 ? -r : r; }
float atan2_(float y, float x) { float r = abs(x) >= abs(y) ? atan1_(y / x) : (y < 0.0 ? -1.5707963268 : 1.5707963268) - atan1_(x / y); if (x < 0.0 && abs(x) >= abs(y)) r = y < 0.0 ? r - 3.1415926536 : r + 3.1415926536; return r; }
float asin1_(float x) { float a = abs(x); bool f = a > 0.5; float z = f ? 0.5 * (1.0 - a) : a * a; float s = f ? sqrt(z) : a; float r = ((((0.042163199048 * z + 0.024181311049) * z + 0.045470025998) * z + 0.074953002686) * z + 0.16666752422) * z * s + s; if (f) r = 1.5707963268 - 2.0 * r; return x < 0.0 ? -r : r; }
float acos1_(float x) { return abs(x) > 0.5 ? (x > 0.0 ? 2.0 * asin1_(sqrt(0.5 * (1.0 - x))) : 3.1415926536 - 2.0 * asin1_(sqrt(0.5 * (1.0 + x)))) : 1.5707963268 - asin1_(x); }
float sinh1_(float x) { if (abs(x) < 0.5) { float z = x * x; return x * (1.0 + z * (0.16666667 + z * (0.0083333333 + z * 0.0001984127))); } float e = exp(x); return 0.5 * (e - 1.0 / e); }
float cosh1_(float x) { float e = exp(abs(x)); return 0.5 * (e + 1.0 / e); }
float tanh1_(float x) { if (abs(x) < 0.3) { float z = x * x; return x * (1.0 + z * (-0.33333333 + z * (0.13333333 + z * (-0.053968254 + z * 0.021869489)))); } if (abs(x) > 9.0) return sign(x); float e = exp(2.0 * x); return (e - 1.0) / (e + 1.0); }
float asinh1_(float x) { float a = abs(x); float r = a < 0.1 ? a * (1.0 - a * a * (0.16666667 - a * a * 0.075)) : log(a + sqrt(a * a + 1.0)); return x < 0.0 ? -r : r; }
float acosh1_(float x) { return log(x + sqrt(x * x - 1.0)); }
float atanh1_(float x) { if (abs(x) < 0.1) { float z = x * x; return x * (1.0 + z * (0.33333333 + z * (0.2 + z * 0.14285714))); } return 0.5 * log((1.0 + x) / (1.0 - x)); }
";

/// The body, and what stands in front of the program. `lists`: those that are known to need memory
fn one(t: &Rc<Text>, lists: &HashSet<Rc<str>>) -> Res<(Gen, String)> {
    let mut g = Gen { text: t.clone(), out: String::new(), work: 0, mine: vec![], spare: vec![], n: [0; 5], label: 0, scopes: vec![HashMap::default()], known: HashMap::default(), ready: Table::new(), products: Table::new(), shifted: Table::new(), used: HashSet::default(), dead: false, loops: vec![], ret: vec![], memory: 0, words: HashSet::default(), special: HashSet::default(), depth: 0, lists: lists.clone(), sums: false, run: None, copies: Table::new(), got: HashMap::default(), asked: 0, fetched: 0, trial: None };
    let mut head = String::from(".version 6.4\n.target sm_50\n.address_size 64\n");
    for (n, v) in &t.tables {
        let ty = v[0].t();
        let items: Vec<String> = v.iter().map(|c| match c { C::F(x) => format!("0x{:08X}", x.to_bits()), C::D(x) => format!("0x{:016X}", x.to_bits()), c => c.text().trim_end_matches('U').to_string() }).collect();
        let name = format!("table_{n}");
        writeln!(head, ".const .align 8 .{} {name}[{}] = {{ {} }};", if ty.size() == 8 { "b64" } else { "b32" }, v.len(), items.join(", ")).unwrap();
        g.scopes[0].insert(n.clone(), Var::Table(Rc::new(v.clone()), name.into()));
    }
    for (n, ty, k) in &t.shared {
        writeln!(head, ".shared .align 16 .b8 {n}[{}];", k * ty.size()).unwrap();
        g.scopes[0].insert(n.clone(), Var::Shared(*ty, n.clone()));
    }
    for s in &t.globals { g.stmt(s)?; }
    let main = t.funcs.get("main").cloned().ok_or("no main()")?;
    g.inline("main", &main, &[])?;
    if g.sums { writeln!(head, ".shared .align 4 .b8 warps_[{}];", GROUP / 32 * 4).unwrap(); }
    Ok((g, head))
}
/// The program in which a thread calculates several neighbours (`run_` in glsl.rs), when that saves at least two of five numbers that are read
pub fn write_run(text: &str, rows: bool) -> Option<String> {
    let show = std::env::var_os("CYPRA_PTX_FOLDER").is_some();
    let pairs = text.contains("void both_("); // (pair.rs has decided already)
    let (o, asked, fetched, size) = match build(text, rows, !pairs) { Ok(x) => x, Err(e) => { if show { eprintln!("no run: {e}"); } return None } };
    if pairs { return (size <= 150_000).then_some(o); }
    if show { eprintln!("a run reads {fetched} instead of {asked} numbers, {size} bytes of text"); }
    worth(asked, fetched, size).then_some(o)
}
fn worth(asked: usize, fetched: usize, size: usize) -> bool { asked >= 16 && fetched * 5 <= asked * 3 && size <= 150_000 }
/// The whole program for the card. `rows`: every row begins with a block of its own (see glsl.rs)
pub fn write(text: &str, rows: bool) -> Res<String> { Ok(build(text, rows, false)?.0) }
/// For measuring: CYPRA_PTX_CS=r, w or rw lets everything that is read or written leave the caches first
fn passing(o: String) -> String {
    let Ok(w) = std::env::var("CYPRA_PTX_CS") else { return o };
    let o = if w.contains('r') { o.replace("ld.global.cs.", "ld.global.").replace("ld.global.", "ld.global.cs.") } else { o };
    if w.contains('w') { o.replace("st.global.", "st.global.cs.") } else { o }
}
fn build(text: &str, rows: bool, run: bool) -> Res<(String, usize, usize, usize)> {
    let mut p = Parser { t: tokens(&format!("{text}{MORE}"), rows)?, i: 0 };
    let mut t = p.text()?;
    if !super::fours::off() { unread(&mut t); }
    let t = Rc::new(t);
    let mut lists: HashSet<Rc<str>> = HashSet::default();
    let (g, head) = loop {
        match one(&t, &lists) {
            Err(e) if e.starts_with(DYNAMIC) && lists.insert(e[DYNAMIC.len()..].into()) => {}
            r => break r?,
        }
    };
    if run && !worth(g.asked, g.fetched, g.out.len()) { return Ok((String::new(), g.asked, g.fetched, g.out.len())); }
    // the parameters: the numbers, then the buffers in their order
    let mut o = head;
    write!(o, ".visible .entry main(\n  .param .align 4 .b8 w[{}]", t.words * 4).unwrap();
    let real: Vec<&(Rc<str>, bool)> = t.bufs.iter().collect();
    for i in 0..real.len() { write!(o, ",\n  .param .u64 b{i}").unwrap(); }
    o.push_str("\n)\n{\n");
    if g.memory > 0 { writeln!(o, "  .local .align 8 .b8 depot[{}];", g.memory).unwrap(); }
    for (k, (ty, n)) in [("pred", "%p"), ("b32", "%r"), ("b64", "%rd"), ("f32", "%f"), ("f64", "%fd")].iter().enumerate() {
        if g.n[k] > 0 { writeln!(o, "  .reg .{ty} {n}<{}>;", g.n[k] + 1).unwrap(); }
    }
    let mut words: Vec<u32> = g.words.iter().copied().collect();
    words.sort();
    for w in words { writeln!(o, "  .reg .b32 %w{w};\n  ld.param.u32 %w{w}, [w+{}];", w * 4).unwrap(); }
    for (i, (n, _)) in real.iter().enumerate() {
        let r = match &**n { "err_" => "%b_err".to_string(), "red_" => "%b_red".into(), n if n.starts_with('b') => format!("%b_{}", &n[1..]), _ => continue }; // l0 is b0 once more
        writeln!(o, "  .reg .b64 {r};\n  ld.param.u64 {r}, [b{i}];\n  cvta.to.global.u64 {r}, {r};").unwrap();
    }
    let mut special: Vec<&str> = g.special.iter().copied().collect();
    special.sort();
    for s in special { let r = format!("%s_{}", s.replace('.', "_")); writeln!(o, "  .reg .b32 {r};\n  mov.u32 {r}, %{s};").unwrap(); }
    let body = super::fours::write(&o, &together(&g.out));
    o.push_str(&body);
    o.push_str("  ret;\n}\n");
    let o = passing(o);
    Ok((o, g.asked, g.fetched, g.out.len()))
}

#[cfg(test)]
mod tests {
    #[test]
    fn small() {
        let t = "#version 450\nlayout(local_size_x = GROUP) in;\nlayout(location = 0) uniform uint w_[12];\nlayout(std430, binding = SLOT + 0) buffer B0 { uint b0[]; };\nlayout(std430, binding = SLOT + 1) coherent volatile buffer Err { uint err_[]; };\nvoid it_(int i) { float s = 0.0; for (int k = 0; k < 3; k += 1) { s += float(k) * uintBitsToFloat(b0[uint(i) + 1u]); } b0[uint(i)] = floatBitsToUint(s); }\nvoid main() { it_(int(gl_GlobalInvocationID.x)); }\n";
        let p = super::write(t, true).unwrap();
        assert!(p.contains(".entry main") && p.contains("mul.f32") && !p.contains("setp.lt"), "{p}");
    }
}
