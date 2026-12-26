//! Loops that only move an index over the characters of a text: `while i < n and s[i] != ",": i += 1`, `while self.pos < len(t) and t[self.pos] in " \t":
//! self.pos += 1`, or the last branch of a loop that looks for a quote or a backslash. For every ASCII character it is worked out here what one round of the
//! loop does with it. Characters for which a round is nothing but `i += 1` make a class; behind that statement the index goes on over all of them, 16 at a
//! time (bg_run in gen.h). The loop itself stays as it is and does the rest: the first other character, the end, an index that is wrong, and
//! texts with characters that are not ASCII, for which bg_run does nothing. So nobody can tell the difference, and a loop that is not entered costs nothing.
use super::exprs::const_val;
use super::*;
use crate::ast::{BinOp, CmpOp};

const ASCII: u128 = u128::MAX;

/// What is known about a loop: the index, the text, and the variable that holds the character
struct Run<'a> {
    at: &'a TE,
    text: &'a TE,
    ch: Option<LocalId>,
}

/// The same variable, or the same field of the same variable
fn same(a: &TE, b: &TE) -> bool {
    match (&a.k, &b.k) {
        (TX::Local(x), TX::Local(y)) => x == y,
        (TX::Global { id: x, .. }, TX::Global { id: y, .. }) => x == y,
        (TX::Field(x, i, _), TX::Field(y, j, _)) => i == j && same(x, y),
        _ => false,
    }
}
fn set(f: impl Fn(u8) -> bool) -> u128 {
    (0..128u8).filter(|c| f(*c)).fold(0, |w, c| w | 1 << c)
}

impl Gen<'_> {
    /// A place that nothing but a statement of the loop can change: a variable of the function, or a field of an object that such a variable holds
    fn still_place(&self, e: &TE) -> bool {
        match &e.k {
            TX::Local(l) => self.f.locals[*l as usize].store == Store::Plain,
            TX::Field(b, ..) => matches!(b.k, TX::Local(_)) && self.still_place(b) && self.harmless(e),
            _ => false,
        }
    }
    /// `P += 1` for an int: P
    fn skip_step<'a>(&self, s: &'a TS) -> Option<&'a TE> {
        let p = match &s.k {
            SX::Aug(p, BinOp::Add, n) if const_val(n) == Some(1) => p,
            SX::Set(p, TE { k: TX::Bin(BinOp::Add, a, n), .. }) if const_val(n) == Some(1) && same(p, a) => p,
            _ => return None,
        };
        (self.c.t.sh(p.ty) == INT && self.still_place(p)).then_some(p)
    }

    /// The ASCII characters for which `e` is true; None when that depends on something else
    fn class(&self, e: &TE, r: &Run) -> Option<u128> {
        let is_char = |x: &TE| match &x.k {
            TX::Index(s, i) => same(s, r.text) && same(i, r.at),
            TX::Local(l) => r.ch == Some(*l),
            _ => false,
        };
        Some(match &e.k {
            TX::Bool(b) => if *b { ASCII } else { 0 },
            TX::Not(x) => !self.class(x, r)?,
            TX::And(a, b) => self.class(a, r)? & self.class(b, r)?,
            TX::Or(a, b) => self.class(a, r)? | self.class(b, r)?,
            TX::Cmp(op, a, b) => {
                let (x, y, op) = if is_char(a) { (a, b, *op) } else if is_char(b) { (b, a, op.flip()) } else {
                    // ord(s[i]) >= 48
                    let code = |x: &TE| matches!(&x.k, TX::Op("ord", v) if is_char(&v[0]));
                    let (n, op) = if code(a) { (const_val(b)?, *op) } else if code(b) { (const_val(a)?, op.flip()) } else { return None };
                    return Some(set(|c| order(op, (c as i128).cmp(&n))));
                };
                debug_assert!(is_char(x));
                let TX::Str(l) = &y.k else { return None };
                if matches!(op, CmpOp::Is | CmpOp::IsNot) {
                    return None;
                }
                set(|c| order(op, [c][..].cmp(l.as_bytes()))) // (UTF-8 keeps the order of the characters)
            }
            TX::Op("in.str", v) if is_char(&v[0]) => {
                let TX::Str(l) = &v[1].k else { return None };
                set(|c| l.as_bytes().contains(&c))
            }
            TX::Op("in.set" | "in.list", v) if is_char(&v[0]) => {
                let items = match &v[1].k {
                    TX::List(x) | TX::Set(x) => x.clone(),
                    _ if self.fixed_set(&v[1]).is_some() => self.fixed_set(&v[1]).unwrap().to_vec(),
                    _ => self.constant_items(&v[1])?.to_vec(),
                };
                let texts: Vec<&str> = items.iter().map(|x| if let TX::Str(s) = &x.k { Some(s.as_str()) } else { None }).collect::<Option<_>>()?;
                set(|c| texts.iter().any(|t| t.as_bytes() == [c]))
            }
            TX::Op(n, v) if v.len() == 1 && is_char(&v[0]) => match *n {
                "str.isdigit" => set(|c| c.is_ascii_digit()),
                "str.isalpha" => set(|c| c.is_ascii_alphabetic()),
                "str.isalnum" => set(|c| c.is_ascii_alphanumeric()),
                "str.isspace" => set(|c| c == b' ' || (9..14).contains(&c) || (28..32).contains(&c)),
                "str.isupper" => set(|c| c.is_ascii_uppercase()),
                "str.islower" => set(|c| c.is_ascii_lowercase()),
                _ => return None,
            },
            _ => return None,
        })
    }

    /// The condition of the loop: the class of the characters that go on, and the bounds `P < N` in it
    fn goes_on<'a>(&self, c: &'a TE, r: &Run, bounds: &mut Vec<&'a TE>) -> Option<u128> {
        match &c.k {
            TX::And(a, b) => Some(self.goes_on(a, r, bounds)? & self.goes_on(b, r, bounds)?),
            TX::Cmp(op @ (CmpOp::Lt | CmpOp::Gt), a, b) if same(if *op == CmpOp::Lt { a } else { b }, r.at) => {
                let n = if *op == CmpOp::Lt { b } else { a };
                let fixed = match &n.k {
                    TX::Op("len", v) => self.still_place(&v[0]),
                    TX::Int(_) => true,
                    _ => self.still_place(n) && !same(n, r.at),
                };
                (fixed && self.c.t.sh(n.ty) == INT).then(|| bounds.push(n))?;
                Some(ASCII)
            }
            _ => self.class(c, r),
        }
    }

    /// Which characters pass through `b` and do nothing but reach the statement `end`? `from`: the characters that arrive here. Returns those that
    /// arrive at the end of `b` instead, having done nothing.
    fn pass_over<'a>(&self, b: &'a [TS], from: u128, r: &mut Run<'a>, ends: &mut Vec<(&'a TS, u128, Option<LocalId>)>, last: bool) -> Option<u128> {
        let mut now = from;
        for (k, s) in b.iter().enumerate() {
            let last = last && k + 1 == b.len();
            if now == 0 {
                break;
            }
            match &s.k {
                _ if self.skip_step(s).is_some_and(|p| same(p, r.at)) => {
                    // the end of a round, or something comes behind it
                    if last { ends.push((s, now, r.ch)); }
                    now = 0;
                }
                SX::Set(TE { k: TX::Local(l), .. }, TE { k: TX::Index(t, i), .. }) if same(t, r.text) && same(i, r.at) && r.ch.is_none_or(|c| c == *l) && self.f.locals[*l as usize].store == Store::Plain => {
                    r.ch = Some(*l);
                }
                SX::If(c, x, y) => {
                    let Some(yes) = self.class(c, r) else { return Some(0) };
                    let before = r.ch;
                    let a = self.pass_over(x, now & yes, r, ends, last)?;
                    let after = std::mem::replace(&mut r.ch, before);
                    now = a | self.pass_over(y, now & !yes, r, ends, last)?;
                    if r.ch != after {
                        r.ch = before; // only one of the ways has read the character
                    }
                }
                SX::Block(x) => now = self.pass_over(x, now, r, ends, last)?,
                _ => now = 0,
            }
        }
        Some(now)
    }

    /// `for i, c in enumerate(s): if c < " " or c == '"': ...` with nothing else in the loop: the characters for which a round does nothing
    pub fn idle_chars(&self, srcs: &[LoopSrc], b: &[TS]) -> Option<u128> {
        if switches::off("skip") {
            return None;
        }
        let [TS { k: SX::If(c, _, y), .. }] = b else { return None };
        let mut texts = srcs.iter().filter(|s| s.kind == Src::Str);
        let (Some(s), None) = (texts.next(), texts.next()) else { return None };
        let v = *s.vars.first().filter(|v| **v != u32::MAX)?;
        if !y.is_empty() || !srcs.iter().all(|s| matches!(s.kind, Src::Str | Src::Count)) || self.f.gen || self.f.card || self.f.locals[v as usize].store != Store::Plain {
            return None;
        }
        let nothing = super::exprs::te(TX::None, STR, Span::default());
        let class = !self.class(c, &Run { at: &nothing, text: &nothing, ch: Some(v) })?;
        (class.count_ones() >= 90).then_some(class)
    }
    /// What such a loop does first in every round. `walk`: the C variables of the text, the offset and the size; `count`: those of the counter and
    /// of the variable that gets it
    pub fn idle_run(&mut self, class: u128, ch: &str, walk: &(String, String, String), count: &[(String, Option<String>)]) -> String {
        let ((t, i, n), q) = (walk, self.tmp());
        let moved: String = count.iter().map(|(c, _)| format!("{c} += {q} - {i}; ")).collect();
        let last: String = count.iter().filter_map(|(c, v)| v.as_ref().map(|v| format!("{v} = {c} - 1; "))).collect();
        format!("{{ const i64 {q} = {}; if ({q} != {i}) {{ {moved}{i} = {q}; if ({q} == {n}) {{ {ch} = cy_s_char((u8)cy_s_ascii_at({t}, {q} - 1)); {last}break; }} }} }}\n", run_call(t, i, n, class))
    }

    /// Finds the statements `i += 1` of the loop `while c: b` behind which the index can go on, and remembers the code for them.
    pub fn find_skips(&mut self, c: &TE, b: &[TS]) {
        if self.sites.check || self.f.card || switches::off("skip") {
            return;
        }
        // the text: the first s[i] in the condition or at the beginning of the body
        let mut found: Option<(TE, TE)> = None;
        let mut look = |x: &TE| if let (None, TX::Index(s, i)) = (&found, &x.k) { found = Some(((**s).clone(), (**i).clone())); };
        stmts::each_expr(c, &mut look);
        if let Some(SX::Set(_, v) | SX::If(v, ..)) = b.first().map(|s| &s.k) {
            stmts::each_expr(v, &mut look);
        }
        let Some((text, at)) = found else { return };
        if self.c.t.sh(text.ty) != STR || self.c.t.sh(at.ty) != INT || !self.still_place(&text) || !self.still_place(&at) {
            return;
        }
        let mut r = Run { at: &at, text: &text, ch: None };
        let mut bounds = vec![];
        let Some(on) = self.goes_on(c, &r, &mut bounds) else { return };
        let mut ends = vec![];
        if self.pass_over(b, on, &mut r, &mut ends, true).is_none() {
            return;
        }
        let alone = b.len() == 1 && self.skip_step(&b[0]).is_some();
        let mut code = vec![];
        for (s, class, ch) in ends {
            // a short run costs more than it gives when the loop does other things, too: only where nearly every character passes
            if class == 0 || !alone && class.count_ones() < 90 {
                continue;
            }
            code.push((s as *const TS, class, ch));
        }
        if code.is_empty() {
            return;
        }
        let (p, t) = (self.place(&at), self.ex(&text));
        let limit = bounds.iter().map(|n| self.ex(n)).collect::<Vec<_>>();
        for (s, class, ch) in code {
            let n = if limit.is_empty() { "INT64_MAX".to_string() } else { limit.iter().skip(1).fold(limit[0].clone(), |a, b| format!("BG_LEAST({a}, {b})")) };
            let run = run_call(&t, &p, &n, class);
            let text = match ch {
                Some(l) => {
                    let (x, ch) = (self.tmp(), self.place(&super::exprs::te(TX::Local(l), STR, at.sp)));
                    format!("{{ const i64 {x} = {run}; if ({x} != {p}) {{ {ch} = cy_s_char((u8)cy_s_ascii_at({t}, {x} - 1)); {p} = {x}; }} }}")
                }
                None => format!("{p} = {run};"),
            };
            self.f.runs.insert(s, text);
        }
    }
}

/// The call of bg_run for these characters
fn run_call(text: &str, at: &str, n: &str, class: u128) -> String {
    let runs = |w: u128| {
        let mut v: Vec<(u8, u8)> = vec![];
        for c in (0..128u8).filter(|c| w >> c & 1 == 1) {
            match v.last_mut() {
                Some(x) if x.1 + 1 == c => x.1 = c,
                _ => v.push((c, c)),
            }
        }
        v
    };
    let (inside, outside) = (runs(class), runs(!class));
    let not = outside.len() < inside.len();
    let v = if not { outside } else { inside };
    let count = if v.len() <= 4 { v.len() } else { 0 };
    let part = |k: usize| v.get(k).filter(|_| count > 0).map_or("0".to_string(), |(a, b)| format!("{:#x}", (*a as u32) << 8 | (b - a) as u32));
    format!("bg_run({text}, {at}, {n}, {:#x}ull, {:#x}ull, {count}, {not}, {}, {}, {}, {})", class as u64, (class >> 64) as u64, part(0), part(1), part(2), part(3))
}

fn order(op: CmpOp, o: std::cmp::Ordering) -> bool {
    match op {
        CmpOp::Eq => o.is_eq(),
        CmpOp::Ne => o.is_ne(),
        CmpOp::Lt => o.is_lt(),
        CmpOp::Le => o.is_le(),
        CmpOp::Gt => o.is_gt(),
        CmpOp::Ge => o.is_ge(),
        _ => false,
    }
}
