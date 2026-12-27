//! Sums of the remainders of a counter: `for j in range(n): a[i] += j % u`, `s -= (j + k) % 7 * 2 + 1`, `sum(j % u for j in range(n))`.
//!
//! A division for every round is slow, also as a product with the reciprocal, and it is done one by one, since every addition is checked. But the remainders of
//! 64 neighbouring numbers follow from those of the 64 before: r + 64 % u, minus u when that is too large. That takes no division, and the C compiler
//! puts many of them into a vector (bg_remainders in gen.h).
//!
//! The body of the loop may only add to numbers and set temporary variables. What it adds has to be a sum of remainders, of numbers that stay the same and of
//! the counter (`Line`). The largest and the smallest value of every step of such an expression follow from limits for its variables (`Limits`), which are tested
//! in front of the rounds: then no step of it can leave its type. All that is positive and all that is negative is added up apart; when the number plus the
//! first and the number minus the second fit in its type, no addition on the way has left it, in whichever order they come. When they do not fit, nothing has been
//! changed, and ordinary rounds follow, which raise at the right one. The first round is an ordinary one, too: it has every check of the statements (places in
//! lists, missing fields, a divisor of 0). So are the last ones, which leave the counter and the temporary variables as they have to be.
use super::exprs::const_val;
use super::*;
use crate::ast::BinOp;

/// Loops with fewer rounds do not make up for the first 64 remainders; the second number is for divisors that are all constant, where a round costs half as much.
const ROUNDS: (u64, u64) = (256, 512);
/// The sum of 64 remainders has to fit into 32 bits.
const LARGEST: i128 = 1 << 25;
/// Rounds between two looks at the sums, and what one round may add: together they stay below 2^61.
const PIECE: i64 = 1 << 20;
const MOST: i128 = 1 << 41;
/// Statements and parts of what they add
const PARTS: usize = 8;

/// What is supposed about the variables: the counter lies in `low..=high`, the numbers that stay the same and the divisors are at most `same`
#[derive(Clone, Copy)]
struct Limits { low: i128, high: i128, same: i128 }

enum Part<'a> {
    /// The remainder of `first + step * counter` by a number that stays the same
    Rest { first: Vec<(i128, Option<&'a TE>)>, step: i128, by: Vec<(i128, Option<&'a TE>)> },
    Counter,
    /// A number that stays the same; None: 1
    Same(Option<&'a TE>),
}
impl Part<'_> {
    /// The largest amount it can have within these limits
    fn most(&self, lim: &Limits) -> i128 {
        match self { Part::Rest { .. } | Part::Same(Some(_)) => lim.same, Part::Counter => lim.high.max(-lim.low), Part::Same(None) => 1 }
    }
}
/// A whole number as a sum of parts, each of them so many times, and the smallest and the largest value it can have
struct Line<'a> { parts: Vec<(i128, Part<'a>)>, low: i128, high: i128 }

/// The loop body: its counter, all variables that it sets, fields that it adds to, and the temporary variables so far
struct Body<'a> { v: LocalId, sets: HashSet<LocalId>, fields: Vec<(LocalId, u32)>, now: HashMap<LocalId, &'a TE> }

impl Gen<'_> {
    /// A variable that only this function sees
    fn own_number(&self, e: &TE) -> Option<LocalId> {
        let TX::Local(l) = e.k else { return None };
        let v = &self.f.locals[l as usize];
        (v.store == Store::Plain && !v.flag && !self.f.esc.contains(&l) && !(l == 0 && self.f.self_ptr)).then_some(l)
    }
    /// A variable, or the field of an object in a variable, that the loop does not change
    fn stays_same(&self, e: &TE, body: &Body) -> bool {
        match &e.k {
            TX::Field(b, k, _) => self.own_number(b).is_some_and(|l| !body.sets.contains(&l) && body.fields.iter().all(|f| f.0 == l && f.1 != *k)),
            _ => self.own_number(e).is_some_and(|l| !body.sets.contains(&l)),
        }
    }
    /// `e` as a sum, when none of its steps can fail within these limits
    fn line<'a>(&self, e: &'a TE, body: &Body<'a>, lim: &Limits, deep: u32) -> Option<Line<'a>> {
        let TyK::Int(kind) = self.c.t.k(e.ty) else { return None };
        if deep > 12 { return None; }
        let part = |p, low, high| Some(Line { parts: vec![(1, p)], low, high });
        let line = if let Some(c) = const_val(e) {
            Line { parts: vec![(c, Part::Same(None))], low: c, high: c }
        } else { match &e.k {
            TX::Local(l) if *l == body.v => part(Part::Counter, lim.low, lim.high)?,
            TX::Local(l) if body.now.contains_key(l) => self.line(body.now[l], body, lim, deep + 1)?,
            TX::Local(_) | TX::Field(..) if self.stays_same(e, body) => part(Part::Same(Some(e)), if kind.signed() { -lim.same } else { 0 }, lim.same)?,
            TX::Num(x) => self.line(x, body, lim, deep + 1)?,
            TX::Neg(x) => Self::times(self.line(x, body, lim, deep + 1)?, -1),
            TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) => {
                let (mut a, b) = (self.line(a, body, lim, deep + 1)?, self.line(b, body, lim, deep + 1)?);
                let b = if *op == BinOp::Sub { Self::times(b, -1) } else { b };
                a.parts.extend(b.parts);
                Line { parts: a.parts, low: a.low + b.low, high: a.high + b.high }
            }
            TX::Bin(BinOp::Mul, a, b) => {
                let (c, x) = match (const_val(a), const_val(b)) { (Some(c), None) => (c, b), (None, Some(c)) => (c, a), _ => return None };
                if c.abs() > MOST { return None; }
                Self::times(self.line(x, body, lim, deep + 1)?, c)
            }
            TX::Bin(BinOp::Mod, a, w) => {
                let (a, w) = (self.line(a, body, lim, deep + 1)?, self.line(w, body, lim, deep + 1)?);
                let known = if let [(c, Part::Same(None))] = w.parts[..] { if !(1..=LARGEST.min(lim.same)).contains(&c) { return None; } c } else { lim.same };
                let (mut first, mut step) = (vec![], 0);
                for (n, p) in a.parts {
                    match p { Part::Counter => step += n, Part::Same(e) => first.push((n, e)), Part::Rest { .. } => return None }
                }
                let by = w.parts.into_iter().map(|(n, p)| if let Part::Same(e) = p { Some((n, e)) } else { None }).collect::<Option<Vec<_>>>()?;
                if step == 0 || i64::try_from(step).is_err() { return None; }
                part(Part::Rest { first, step, by }, 0, known - 1)?
            }
            _ => return None,
        } };
        let (least, most) = kind.range();
        // the parts are added up in any order, so all of them together have to be far from the limits of i64, too
        let reach: i128 = line.parts.iter().map(|(n, p)| n.abs().saturating_mul(p.most(lim))).fold(0, i128::saturating_add);
        (line.low >= least && line.high <= most && reach <= 1 << 62 && line.parts.len() <= PARTS).then_some(line)
    }
    fn times(mut l: Line, n: i128) -> Line {
        l.parts.iter_mut().for_each(|p| p.0 *= n);
        let (a, b) = (l.low * n, l.high * n);
        Line { low: a.min(b), high: a.max(b), ..l }
    }
    /// What `p = e` adds to p, with true for what it takes away
    fn adds_to<'a>(p: LocalId, e: &'a TE, ty: Ty) -> Option<Vec<(bool, &'a TE)>> {
        if e.ty != ty { return None; }
        match &e.k {
            TX::Local(l) if *l == p => Some(vec![]),
            TX::Bin(BinOp::Add, a, b) => {
                let (mut all, x) = if let Some(all) = Self::adds_to(p, a, ty) { (all, b) } else { (Self::adds_to(p, b, ty)?, a) };
                all.push((false, x));
                Some(all)
            }
            TX::Bin(BinOp::Sub, a, b) => {
                let mut all = Self::adds_to(p, a, ty)?;
                all.push((true, b));
                Some(all)
            }
            _ => None,
        }
    }

    /// The numbers that the loop adds to, with all parts of what is added
    fn remainder_parts<'a>(&self, v: LocalId, b: &[&'a TS], lim: &Limits) -> Option<Vec<(&'a TE, Vec<(i128, Part<'a>)>)>> {
        let mut body = Body { v, sets: HashSet::from([v]), fields: vec![], now: HashMap::new() };
        let sums: Vec<Option<Vec<(bool, &'a TE)>>> = b.iter().map(|s| match &s.k {
            SX::Aug(_, BinOp::Add, x) => Some(vec![(false, x)]),
            SX::Aug(_, BinOp::Sub, x) => Some(vec![(true, x)]),
            SX::Set(TE { k: TX::Local(l), ty, .. }, x) => Self::adds_to(*l, x, *ty).filter(|a| !a.is_empty()),
            _ => None,
        }).collect();
        for s in b {
            let (SX::Set(p, _) | SX::Aug(p, ..)) = &s.k else { return None };
            match &p.k {
                TX::Local(_) => {
                    let l = self.own_number(p)?;
                    if l == v { return None; }
                    body.sets.insert(l);
                }
                TX::Field(o, k, _) => body.fields.push((self.own_number(o)?, *k)),
                TX::Index(..) => {}
                _ => return None,
            }
        }
        // two places that are no variables could be the same one
        if b.iter().filter(|s| matches!(&s.k, SX::Set(p, _) | SX::Aug(p, ..) if !matches!(p.k, TX::Local(_)))).count() > 1 { return None; }
        let mut out: Vec<(&TE, Vec<(i128, Part)>)> = vec![];
        for (s, sum) in b.iter().zip(sums) {
            let s: &'a TS = s;
            let (p, x): (&'a TE, &'a TE) = match &s.k { SX::Set(p, x) | SX::Aug(p, _, x) => (p, x), _ => return None };
            let Some(sum) = sum else {
                let TX::Local(l) = p.k else { return None };
                if out.iter().any(|o| matches!(o.0.k, TX::Local(m) if l == m)) { return None; }
                self.line(x, &body, lim, 0)?;
                // the variable stands for this expression from here on, also inside of others: `t = q; q = j % 7` would change t
                if body.now.insert(l, x).is_some() { return None; }
                continue;
            };
            let TyK::Int(_) = self.c.t.k(p.ty) else { return None };
            match &p.k {
                TX::Local(l) if body.now.contains_key(l) || out.iter().any(|o| matches!(o.0.k, TX::Local(m) if *l == m)) => return None,
                TX::Local(_) => {}
                TX::Field(o, ..) => if body.sets.contains(&self.own_number(o)?) { return None },
                TX::Index(l, i) if matches!(self.c.t.k(l.ty), TyK::List(_)) => if !(self.stays_same(l, &body) && (const_val(i).is_some() || self.own_number(i).is_some() && self.stays_same(i, &body))) { return None },
                _ => return None,
            }
            let (mut parts, mut most) = (vec![], 0);
            for (less, x) in sum {
                if self.c.t.sh(x.ty) != self.c.t.sh(p.ty) { return None; }
                let l = self.line(x, &body, lim, 0)?;
                for (n, p) in if less { Self::times(l, -1) } else { l }.parts {
                    if lim.low < 0 && matches!(p, Part::Counter) { return None; }
                    most += n.abs() * p.most(lim);
                    parts.push((n, p));
                }
            }
            if most > MOST || parts.len() > PARTS { return None; }
            out.push((p, parts));
        }
        let rests = out.iter().flat_map(|o| &o.1).filter(|p| matches!(p.1, Part::Rest { .. })).count();
        (rests > 0 && rests <= PARTS / 2).then_some(out)
    }

    /// The value of a sum of numbers that stay the same, and in `tests` what has to be true of them; with true when it can be asked in front of the first round,
    /// because reading them cannot fail
    fn same_value(&mut self, sum: &[(i128, Option<&TE>)], same: i128, tests: &mut Vec<(bool, String)>) -> (bool, String) {
        let (mut text, mut calm) = (String::from("0LL"), true);
        for (n, e) in sum {
            match e {
                None => text += &format!(" + ({n}LL)"),
                Some(e) => {
                    let x = self.ex(e);
                    let TyK::Int(k) = self.c.t.k(e.ty) else { unreachable!("a whole number") };
                    let test = if k.signed() { format!("(i64)({x}) >= -{same}LL && (i64)({x}) <= {same}LL") } else { format!("(u64)({x}) <= {same}ULL") };
                    let quiet = !x.contains(['(', '?']);
                    calm &= quiet;
                    if !tests.contains(&(quiet, test.clone())) { tests.push((quiet, test)); }
                    text += &format!(" + ({n}LL) * (i64)({x})");
                }
            }
        }
        (calm, format!("({text})"))
    }

    /// Writes `if (the loop has many rounds) { all of them, 64 at a time } else {` for such a sum: the caller writes the ordinary loop and `}` after it when this
    /// returns true. With the ordinary rounds of the long loop in the first branch the short one keeps its known beginning.
    pub(super) fn remainder_sum(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], steps: &[String], pre: &str, b: &[TS], els: &[TS]) -> bool {
        let ([s], [cond], [step], true) = (srcs, conds, steps, els.is_empty() && !self.f.gen && !self.f.lane && !self.f.card && !self.f.asks && self.f.loose.is_none() && self.f.middle.is_none()) else { return false };
        let (Some(v), Some((at, end))) = (self.counting(s), cond.split_once(" < ")) else { return false };
        if cond.contains(['?', '(']) || self.c.t.sh(self.f.locals[v as usize].ty) != INT || std::env::var("CYPRA_LANES").is_ok_and(|x| x == "off") { return false; }
        fn flat<'a>(b: &'a [TS], out: &mut Vec<&'a TS>) {
            b.iter().for_each(|s| if let SX::Block(b) = &s.k { flat(b, out) } else { out.push(s) });
        }
        let mut all = vec![];
        flat(b, &mut all);
        if all.is_empty() || all.len() > PARTS || !all.iter().any(|s| matches!(&s.k, SX::Aug(..) | SX::Set(..))) { return false; }
        // the widest limits for which everything fits
        let mut found = None;
        'all: for high in [1i128 << 50, (1 << 32) - 1, (1 << 31) - 1, 65535, 32767, 255, 127] {
            for low in [-high, 0] {
                for same in [LARGEST, 65535, 32767, 255, 127] {
                    let lim = Limits { low, high, same };
                    if let Some(x) = self.remainder_parts(v, &all, &lim) { found = Some((x, lim)); break 'all; }
                }
            }
        }
        let Some((sums, lim)) = found else { return false };
        let n = self.id();
        let (mut tests, mut adds, mut fits, mut puts, mut places) = (vec![], String::new(), vec![], String::new(), String::new());
        for (i, (p, parts)) in sums.iter().enumerate() {
            let mut place = self.place(p);
            if !matches!(p.k, TX::Local(_)) {
                writeln!(places, "__typeof__({place}) *const p{n}_{i} = &({place});").unwrap();
                place = format!("(*p{n}_{i})");
            }
            writeln!(adds, "i64 a{n}_{i} = 0, l{n}_{i} = 0;").unwrap();
            for (times, part) in parts {
                let (to, count) = (if *times < 0 { "l" } else { "a" }, times.abs());
                match part {
                    Part::Rest { first, step, by } => {
                        let ((_, first), (calm, by)) = (self.same_value(first, lim.same, &mut tests), self.same_value(by, lim.same, &mut tests));
                        let test = (calm, format!("{by} > 0 && {by} <= {}LL", lim.same));
                        if !tests.contains(&test) { tests.push(test); }
                        writeln!(adds, "{to}{n}_{i} += {count}LL * bg_remainders({first} + ({step}LL) * {at}, {step}LL, m{n}, {by});").unwrap();
                    }
                    Part::Counter => writeln!(adds, "{to}{n}_{i} += {count}LL * ({at} * m{n} + m{n} * (m{n} - 1) / 2);").unwrap(),
                    Part::Same(None) => writeln!(adds, "{to}{n}_{i} += {count}LL * m{n};").unwrap(),
                    Part::Same(Some(e)) => {
                        let (_, x) = self.same_value(&[(*times, Some(*e))], lim.same, &mut tests);
                        writeln!(adds, "{{ const i64 k_ = {x}; if (k_ > 0) a{n}_{i} += k_ * m{n}; else l{n}_{i} -= k_ * m{n}; }}").unwrap();
                    }
                }
            }
            fits.push(format!("({{ __typeof__({place}) x_; __builtin_add_overflow({place}, a{n}_{i}, &x_) || __builtin_sub_overflow({place}, l{n}_{i}, &x_); }})"));
            writeln!(puts, "{place} = (__typeof__({place}))((u64){place} + (u64)(a{n}_{i} - l{n}_{i}));").unwrap();
        }
        let constant = |p: &(i128, Part)| if let Part::Rest { by, .. } = &p.1 { by.iter().all(|b| b.1.is_none()) } else { true };
        let rounds = if sums.iter().all(|s| s.1.iter().all(constant)) { ROUNDS.1 } else { ROUNDS.0 };
        // Where a test in front fails, the ordinary loop has all rounds: it is quicker than the ordinary rounds of the long one.
        tests.insert(0, (true, format!("{at} >= {}LL && {end} - 1 <= {}LL", lim.low, lim.high)));
        let (front, later): (Vec<_>, Vec<_>) = tests.into_iter().partition(|t| t.0);
        let all = |t: Vec<(bool, String)>| if t.is_empty() { "true".to_string() } else { t.into_iter().map(|t| t.1).collect::<Vec<_>>().join(" && ") };
        // not unlikely at all, but a short loop inside of another one needs the registers more
        writeln!(o, "if (CY_UNLIKELY({at} < {end} && (u64){end} - (u64){at} >= {rounds} && {})) {{\ni64 e{n} = {at} + 1;\nfor (bool q{n} = false;; q{n} = true) {{", all(front)).unwrap();
        self.loop_with(o, &format!("for (; {at} < e{n}; {step})"), pre, b, &[]);
        writeln!(o, "if (q{n}) break;\ne{n} = {end};").unwrap();
        writeln!(o, "if ({}) {{\n{places}while ({end} - {at} > 64) {{\ni64 m{n} = ({end} - {at} - 1) & ~63LL; if (m{n} > {PIECE}LL) m{n} = {PIECE}LL;", all(later)).unwrap();
        writeln!(o, "{adds}if ({}) break;\n{puts}{at} += m{n};\n}}\n}}\n}}\n}} else {{", fits.join(" || ")).unwrap();
        true
    }
}
