//! Conditions that no processor can guess: counting elements with a property.
//!
//!     if prime[n]:
//!         last = n
//!         count += 1
//!
//! A wrong guess costs as much as twenty additions, and here every seventh one is wrong. So the condition becomes a mask, m = -(i64)c, and all
//! variables get their new value from it without a jump: `count += 1 & m`, `last ^= (last ^ n) & m`. The C compiler would make a jump again out of
//! `c ? x : y` for more than one variable, and it does nothing with __builtin_expect_with_probability.
//!
//! Nothing may be calculated that the program would not have calculated, unless nobody can notice: variables, constants, and elements that the
//! condition has read just before (so they exist), sums of these without a trap when they leave 64 bits. The C code of both ways must be free of checks.
//!
//! Only for conditions that are not to be guessed: the element is found with the variable of a loop, so no round waits for the one before it. One variable
//! that is counted up is left to the C compiler: it needs no help there, and it may use vectors. Counting is never slower like this.
//!
//! The step of a merge (`if left[i] <= right[j]: .. i += 1 else: .. j += 1`) keeps its jump: with random numbers it would take half the time without it, but every
//! round would wait for the comparison of the last one, and lists that are nearly in order, as most of them are, took up to five times as long.
//!
//! The same goes for the step from a node of a heap to its smaller child: only large heaps of different numbers were quicker, equal ones took three times as long.
use super::exprs::const_val;
use super::stmts::walk_expr;
use super::switches::off;
use super::*;
use crate::ast::BinOp;

/// More assignments than this in one way of the `if` cost more than guessing.
const MOST: usize = 3;

/// One way of the `if`
struct Way<'a> {
    sets: Vec<(LocalId, New<'a>)>,
}
enum New<'a> {
    /// x += n
    Step(i128),
    To(&'a TE),
}
pub struct Choice<'a> {
    yes: Way<'a>,
    no: Way<'a>,
}

fn same(a: &TE, b: &TE) -> bool {
    a.ty == b.ty
        && match (&a.k, &b.k) {
            (TX::Local(x), TX::Local(y)) => x == y,
            (TX::Int(x), TX::Int(y)) => x == y,
            (TX::Num(x), TX::Num(y)) => same(x, y),
            (TX::Field(x, i, _), TX::Field(y, j, _)) => i == j && same(x, y),
            (TX::Index(x, i), TX::Index(y, j)) => same(x, y) && same(i, j),
            (TX::Bin(p, x, i), TX::Bin(q, y, j)) => p == q && same(x, y) && same(i, j),
            _ => false,
        }
}
fn locals(e: &TE, out: &mut Vec<LocalId>) {
    if let TX::Local(l) = e.k {
        out.push(l);
    }
    walk_expr(e, &mut |x| locals(x, out), &mut |_| {});
}
/// Code without checks and without calls
fn quiet(x: &str) -> bool {
    !["cy_", "bg_", "CY_", "BG_", "_(", "{", ";", "?", "&LOC"].iter().any(|w| x.contains(w))
}
impl Gen<'_> {
    fn number_type(&self, t: Ty) -> bool { matches!(self.k(t), TyK::Int(_) | TyK::Bool) }
    /// A variable that only this function sees
    fn plain_number(&self, l: LocalId) -> bool {
        let x = &self.f.locals[l as usize];
        x.store == Store::Plain && !x.flag && self.number_type(x.ty) && !self.f.esc.contains(&l) && !self.by_ref.contains(&(self.f.inst, l))
    }
    /// Elements that the condition reads in any case
    fn read_first<'a>(&self, e: &'a TE, out: &mut Vec<&'a TE>) -> bool {
        match &e.k {
            TX::Index(xs, i) => {
                let list = matches!(self.k(xs.ty), TyK::List(_)) && matches!(&xs.k, TX::Local(_) | TX::Field(..)) && self.harmless(xs);
                out.push(e);
                list && self.simple(i)
            }
            TX::Num(x) | TX::Not(x) | TX::Truthy(x) => self.read_first(x, out),
            TX::Cmp(_, a, b) | TX::Bin(BinOp::And | BinOp::Shr, a, b) => self.read_first(a, out) && self.read_first(b, out),
            _ => self.simple(e),
        }
    }
    /// Variables, constants and sums of them
    fn simple(&self, e: &TE) -> bool {
        match &e.k {
            TX::Int(_) | TX::Bool(_) => true,
            TX::Local(l) => self.plain_number(*l),
            TX::Num(x) => self.number_type(e.ty) && self.simple(x),
            TX::Bin(BinOp::Add | BinOp::Sub, a, b) => self.c.t.sh(e.ty) == INT && self.simple(a) && self.simple(b),
            _ => false,
        }
    }

    fn way<'a>(&self, b: &'a [TS], read: &[&TE]) -> Option<Way<'a>> {
        let mut w = Way { sets: vec![] };
        for s in b {
            let (p, new) = match &s.k {
                SX::Aug(p, op @ (BinOp::Add | BinOp::Sub), x) => (p, New::Step(const_val(x).map(|v| if *op == BinOp::Sub { -v } else { v })?)),
                SX::Set(p, x) => match &x.k {
                    TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, c) if same(p, a) && const_val(c).is_some() => (p, New::Step(const_val(c).map(|v| if *op == BinOp::Sub { -v } else { v })?)),
                    _ => (p, New::To(x)),
                },
                _ => return None,
            };
            match (&p.k, new) {
                (TX::Local(l), new) if self.plain_number(*l) && w.sets.iter().all(|s| s.0 != *l) => {
                    match new {
                        New::Step(v) if self.c.t.sh(p.ty) != INT || v.unsigned_abs() >= 1 << 31 => return None,
                        New::To(x) if x.ty != p.ty => return None,
                        New::To(x) => {
                            // the new value of a variable that this way has changed already is not at hand; an element may have changed, too
                            let mut used = vec![];
                            locals(x, &mut used);
                            if !(self.simple(x) || read.iter().any(|r| same(r, x))) || used.iter().any(|l| w.sets.iter().any(|s| s.0 == *l)) {
                                return None;
                            }
                        }
                        _ => {}
                    }
                    w.sets.push((*l, new));
                }
                _ => return None,
            }
        }
        (w.sets.len() <= MOST).then_some(w)
    }

    /// Does `if c: a else: b` count elements?
    pub fn choice<'a>(&self, c: &TE, a: &'a [TS], b: &'a [TS]) -> Option<Choice<'a>> {
        let f = &self.f;
        if f.loops.is_empty() || f.gen || f.card || f.lane || f.quiet || f.loose.is_some() || f.side || self.opt.trace || self.sites.check || off("choose") {
            return None;
        }
        let mut read = vec![];
        if !self.read_first(c, &mut read) || read.is_empty() {
            return None;
        }
        let (yes, no) = (self.way(a, &read)?, self.way(b, &read)?);
        // the element belongs to the round of a loop, and the condition does not depend on what the statements change
        let target = |l: LocalId| yes.sets.iter().chain(&no.sets).any(|s| s.0 == l);
        let of_round = |r: &&TE| matches!(&r.k, TX::Index(_, i) if matches!(i.k, TX::Local(l) if f.locals[l as usize].writes == 0));
        let mut used = vec![];
        locals(c, &mut used);
        (!used.iter().any(|l| target(*l)) && read.iter().all(of_round) && yes.sets.len().max(no.sets.len()) >= 2).then_some(Choice { yes, no })
    }

    /// A value that can be calculated in any case
    fn free_value(&mut self, e: &TE) -> Option<String> {
        if let TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) = &e.k {
            let (a, b) = (self.free_value(a)?, self.free_value(b)?);
            return Some(format!("((i64)((u64){a} {} (u64){b}))", if *op == BinOp::Add { "+" } else { "-" }));
        }
        let x = self.ex(e);
        quiet(&x).then_some(x)
    }

    /// The code of both ways in one; `c`, `a` and `b` are the C code of the condition and of the two ways.
    pub fn without_jump(&mut self, how: &Choice, c: &str, a: &str, b: &str) -> Option<String> {
        let code = |l: &&str| !l.is_empty() && !l.starts_with("//@");
        let lines = |x: &str| x.lines().filter(code).map(str::to_string).collect::<Vec<_>>();
        let (mut a, mut b) = (lines(a), lines(b));
        // nothing but the assignments: `v7 = ((i64)(v7 + 1LL));`
        for (w, x) in [(&how.yes, &mut a), (&how.no, &mut b)] {
            for (l, _) in w.sets.iter().rev() {
                let line = x.pop()?;
                if !quiet(line.strip_prefix(&format!("{} = ", self.var(*l)))?.strip_suffix(';')?) {
                    return None;
                }
            }
            if !x.is_empty() {
                return None;
            }
        }
        let (c_, m) = (format!("c{}", self.id()), format!("m{}", self.id()));
        let mut o = format!("{{\nconst bool {c_} = {c};\nconst i64 {m} = -(i64){c_};\n");
        // all new values first: a variable may be used for another one
        let mut late = String::new();
        let mut done: Vec<LocalId> = vec![];
        for (l, _) in how.yes.sets.iter().chain(&how.no.sets) {
            if done.contains(l) {
                continue;
            }
            done.push(*l);
            let (v, ct) = (self.var(*l), self.cty(self.f.locals[*l as usize].ty));
            let of = |w: &'_ Way| w.sets.iter().position(|s| s.0 == *l);
            let step = |w: &Way| match of(w).map(|i| &w.sets[i].1) {
                Some(New::Step(n)) => Some(*n),
                Some(_) => None,
                None => Some(0),
            };
            match (step(&how.yes), step(&how.no)) {
                (Some(x), Some(y)) if x == y => writeln!(late, "{v} += {x}LL;").unwrap(),
                (Some(x), Some(0)) => writeln!(late, "{v} += {x}LL & {m};").unwrap(),
                (Some(x), Some(y)) => writeln!(late, "{v} += {y}LL + ({}LL & {m});", x - y).unwrap(),
                _ => {
                    let value = |g: &mut Self, w: &Way| match of(w).map(|i| &w.sets[i].1) {
                        Some(New::To(x)) => g.free_value(x),
                        Some(New::Step(n)) => Some(format!("((i64)((u64){v} + (u64){n}LL))")),
                        None => Some(v.clone()),
                    };
                    let (x, y) = (value(self, &how.yes)?, value(self, &how.no)?);
                    let t = format!("t{}", self.id());
                    writeln!(o, "const {ct} {t} = ({ct})({y} ^ (({x} ^ {y}) & ({ct}){m}));").unwrap();
                    writeln!(late, "{v} = {t};").unwrap();
                }
            }
        }
        Some(o + &late + "}\n")
    }
}
