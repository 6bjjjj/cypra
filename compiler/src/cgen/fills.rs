//! Rows that are made from the row before, such as edit distances, common subsequences, or paths through a grid:
//! `row[i + 1] = min(before[i + 1] + 1, row[i] + 1, before[i] + cost)`. Every element waits for the one that the round before has stored, so no
//! vectors help, and the C compiler has to look after each sum whether it has left the range of int.
//!
//! Such a loop is written twice. What a round stores is at most as large as a number that the loop has read, or as what the round before has
//! stored, plus something. So the numbers that it reads, which are looked at once in front of it (that takes vectors), and the number of rounds
//! bound every sum in it. If they are small enough, and all elements exist (nest.rs), the version without any check runs. There the element of
//! the round before stays in a register, and of several numbers whose minimum is wanted it comes last: then a round waits only for one
//! addition and one comparison of the round before. Otherwise the ordinary version runs and raises at the right place.
use super::exprs::const_val;
use super::nest::offset;
use super::stmts::{deep, each_expr};
use super::*;
use crate::ast::BinOp;

/// So many different sums may a value be
const ALTERNATIVES: usize = 12;
/// A bound for fewer rounds is not worth its test
const ROUNDS: i128 = 1 << 10;

/// A number that the loop reads and that nothing in it changes: an element of a list (its index), or a variable
#[derive(Clone, Copy, PartialEq)]
pub(super) enum From {
    Place(*const TE),
    Local(LocalId),
}
/// One bound of a value: so many times the largest number of the round before, so many times these sources, and a constant
#[derive(Clone, PartialEq, Default)]
struct Sum {
    carry: i128,
    of: Vec<(usize, i128)>,
    more: i128,
}
/// The value is not larger than the largest one of these
type Form = Vec<Sum>;

#[derive(Default)]
pub(super) struct Fill {
    /// Bits of the numbers
    pub width: u32,
    /// Sums that cannot overflow
    pub sums: Vec<*const TE>,
    /// What has to be looked at, and whether it has to be small
    pub reads: Vec<(From, bool)>,
    /// The largest number of rounds
    pub rounds: i64,
    /// The variable of the loop, and what is added to it for the index of the element that a round stores
    pub var: LocalId,
    pub at: i64,
    /// The indices of the element that a round stores, one for every branch; those of the element that the round before has stored; the variable
    /// that has it
    pub stores: Vec<*const TE>,
    pub carried: Vec<*const TE>,
    pub name: String,
    /// `min` and `max` with their numbers in the best order
    pub orders: HashMap<*const TE, Vec<*const TE>>,
}

struct Walk<'a, 'b> {
    g: &'a Gen<'b>,
    kind: IntK,
    /// The list that is filled, the variable of the loop, and what is added to it for the index
    list: String,
    var: LocalId,
    at: i64,
    written: HashSet<LocalId>,
    now: HashMap<LocalId, Form>,
    /// Places with the same text are one source, but conditions bound their indices in different ways, and a variable in an index may have been set
    /// again: all of them have to be looked at.
    sources: Vec<(String, Vec<From>)>,
    stores: Form,
    /// The element of this round has been stored.
    stored: bool,
    /// Variables that keep a number for the next round
    kept: Vec<LocalId>,
    sums: Vec<(*const TE, Form)>,
    carried: Vec<*const TE>,
    chosen: Vec<(*const TE, Vec<(*const TE, bool)>)>,
}

fn join(a: &mut Form, b: Form) -> Option<()> {
    for x in b {
        if !a.contains(&x) {
            a.push(x);
        }
    }
    (a.len() <= ALTERNATIVES).then_some(())
}
fn add(a: &Form, b: &Form) -> Option<Form> {
    let mut r = vec![];
    for x in a {
        for y in b {
            let mut s = Sum { carry: x.carry + y.carry, of: x.of.clone(), more: x.more + y.more };
            for (k, n) in &y.of {
                match s.of.iter_mut().find(|z| z.0 == *k) {
                    Some(z) => z.1 += n,
                    None => s.of.push((*k, *n)),
                }
            }
            s.of.sort();
            join(&mut r, vec![s])?;
        }
    }
    Some(r)
}
fn constant(more: i128) -> Form {
    vec![Sum { more, ..Sum::default() }]
}
fn carry() -> Form {
    vec![Sum { carry: 1, ..Sum::default() }]
}

impl Walk<'_, '_> {
    fn source(&mut self, x: From, key: String) -> Form {
        let k = self.sources.iter().position(|s| s.0 == key).unwrap_or_else(|| {
            self.sources.push((key, vec![]));
            self.sources.len() - 1
        });
        self.sources[k].1.push(x);
        vec![Sum { of: vec![(k, 1)], ..Sum::default() }]
    }
    fn is_kind(&self, t: Ty) -> bool {
        self.g.k(t) == TyK::Int(self.kind)
    }
    /// A number that is small whatever it is
    fn small(&self, e: &TE) -> Option<Form> {
        let bits = self.g.bits(e);
        (bits <= self.kind.bits() / 2).then(|| constant(1 << bits))
    }
    fn local(&mut self, l: LocalId) -> Form {
        if let Some(f) = self.now.get(&l) {
            return f.clone();
        }
        if !self.kept.contains(&l) {
            self.kept.push(l);
        }
        carry()
    }
    fn form(&mut self, e: &TE) -> Option<Form> {
        match &e.k {
            TX::Int(_) => Some(constant(const_val(e)?.unsigned_abs() as i128)),
            TX::Local(l) if self.is_kind(e.ty) => {
                let x = &self.g.f.locals[*l as usize];
                if x.store != Store::Plain || x.flag {
                    return None;
                }
                if self.written.contains(l) && (self.now.contains_key(l) || *l != self.var) {
                    return Some(self.local(*l));
                }
                self.small(e).or_else(|| (*l != self.var).then(|| self.source(From::Local(*l), format!("v{l}"))))
            }
            TX::Index(b, i) if self.is_kind(e.ty) && matches!(self.g.k(b.ty), TyK::List(_)) => {
                let key = self.g.nest_key(b)?;
                if key != self.list {
                    let k = format!("{key}[{}]", self.g.nest_key(i)?);
                    return Some(self.source(From::Place(&**i), k));
                }
                if self.stored {
                    return None;
                }
                if offset(i) == Some((self.var, self.at - 1)) {
                    self.carried.push(&**i);
                    return Some(carry());
                }
                let k = format!("{key}[{}]", self.g.nest_key(i)?);
                let mut f = self.source(From::Place(&**i), k);
                join(&mut f, carry())?;
                Some(f)
            }
            TX::Bin(BinOp::Add | BinOp::Sub, a, b) if self.is_kind(e.ty) && self.is_kind(a.ty) && self.is_kind(b.ty) => {
                let (a, b) = (self.form(a)?, self.form(b)?);
                let r = add(&a, &b)?;
                self.sums.push((e, r.clone()));
                Some(r)
            }
            TX::Op(name @ ("min2" | "max2"), _) if self.is_kind(e.ty) => {
                fn leaves<'t>(e: &'t TE, name: &str, out: &mut Vec<&'t TE>) {
                    match &e.k {
                        TX::Op(n, v) if *n == name => v.iter().for_each(|x| leaves(x, name, out)),
                        _ => out.push(e),
                    }
                }
                let (mut all, mut r, mut order) = (vec![], vec![], vec![]);
                leaves(e, name, &mut all);
                for x in all {
                    let f = self.form(x)?;
                    order.push((x as *const TE, f.iter().any(|s| s.carry > 0)));
                    join(&mut r, f)?;
                }
                self.chosen.push((e, order));
                Some(r)
            }
            TX::Cond(_, a, b) => {
                let mut r = self.form(a)?;
                let b = self.form(b)?;
                join(&mut r, b)?;
                Some(r)
            }
            _ => self.small(e),
        }
    }
    fn block(&mut self, b: &[TS]) -> Option<()> {
        for s in b {
            match &s.k {
                SX::Set(TE { k: TX::Local(l), ty, .. }, v) => {
                    if self.is_kind(*ty) {
                        let f = self.form(v)?;
                        self.now.insert(*l, f);
                    }
                }
                SX::Set(TE { k: TX::Index(..), .. }, v) => {
                    let f = self.form(v)?;
                    if self.stored {
                        return None;
                    }
                    join(&mut self.stores, f)?;
                    self.stored = true;
                }
                SX::If(_, a, b) => {
                    let (now, stored) = (self.now.clone(), self.stored);
                    self.block(a)?;
                    let (yes, set) = (std::mem::replace(&mut self.now, now), std::mem::replace(&mut self.stored, stored));
                    self.block(b)?;
                    if set != self.stored {
                        return None;
                    }
                    let mut all: Vec<LocalId> = yes.keys().chain(self.now.keys()).copied().collect();
                    all.sort_unstable();
                    all.dedup();
                    for l in all {
                        // a variable that only one side sets keeps the number of the round before on the other
                        let mut f = self.local(l);
                        match yes.get(&l) {
                            Some(y) => join(&mut f, y.clone())?,
                            None => {
                                if !self.kept.contains(&l) {
                                    self.kept.push(l);
                                }
                                join(&mut f, carry())?
                            }
                        }
                        self.now.insert(l, f);
                    }
                }
                SX::Block(b) => self.block(b)?,
                _ => return None,
            }
        }
        Some(())
    }
}

impl Gen<'_> {
    /// Does the loop fill a row in this way? `written`: what its statements set, `vars`: its variables
    pub(super) fn fills(&self, srcs: &[LoopSrc], b: &[TS], written: &HashSet<LocalId>, vars: &[LocalId]) -> Option<Fill> {
        if off("fills") || self.sites.check || self.f.card || srcs.iter().filter(|s| s.kind != Src::Count).count() != 1 {
            return None;
        }
        // the one element that a round stores
        let (stores, plain) = (std::cell::RefCell::new(Vec::<&TE>::new()), std::cell::Cell::new(true));
        // SAFETY: the nodes belong to `b`
        deep(b, &mut |e| plain.set(plain.get() && !matches!(e.k, TX::Walrus(..) | TX::Block(..)) && self.eff(e) < 2), &mut |s| match &s.k {
            SX::Set(p, _) if matches!(p.k, TX::Index(..)) => stores.borrow_mut().push(unsafe { &*(p as *const TE) }),
            SX::Set(TE { k: TX::Local(_), .. }, _) | SX::If(..) | SX::Block(_) => {}
            _ => plain.set(false),
        });
        let stores = stores.into_inner();
        let (true, Some(first)) = (plain.get(), stores.first()) else { return None };
        let TX::Index(list, i) = &first.k else { return None };
        let (TyK::List(_), TyK::Int(kind @ (IntK::I64 | IntK::I32)), Some((var, at)), Some(key)) = (self.k(list.ty), self.k(first.ty), offset(i), self.nest_key(list)) else { return None };
        let same = |p: &TE| matches!(&p.k, TX::Index(b, i) if self.nest_key(b).as_ref() == Some(&key) && offset(i) == Some((var, at)));
        // the index moves by one
        let source = srcs.iter().find(|s| s.vars.first() == Some(&var))?;
        if !stores.iter().all(|p| same(p)) || written.contains(&var) || vars.iter().filter(|v| **v == var).count() != 1 || self.f.locals[var as usize].store != Store::Plain || !(source.kind == Src::Count || source.kind == Src::Range && self.step_of(source) == Some(1)) {
            return None;
        }
        let mut all = written.clone();
        all.extend(vars);
        let mut w = Walk { g: self, kind, list: key, var, at, written: all, now: HashMap::new(), sources: vec![], stores: vec![], stored: false, kept: vec![], sums: vec![], carried: vec![], chosen: vec![] };
        w.block(b)?;
        if !w.stored || w.chosen.is_empty() || w.carried.is_empty() && w.kept.is_empty() || w.sums.is_empty() {
            return None;
        }
        let mut kept = w.stores.clone();
        for l in &w.kept {
            // the loop variables get new numbers that nobody has looked at
            if vars.contains(l) || !w.is_kind(self.f.locals[*l as usize].ty) {
                return None;
            }
            join(&mut kept, w.now.get(l)?.clone())?;
        }
        // what a round adds to the numbers of the round before
        let bits = kind.bits();
        let growing: Vec<&Sum> = kept.iter().filter(|s| s.carry > 0).collect();
        if growing.iter().any(|s| s.carry > 1) {
            return None;
        }
        let small = |k: usize| growing.iter().any(|s| s.of.iter().any(|x| x.0 == k));
        let most = |k: usize| 1i128 << if small(k) { bits / 2 - 1 } else { bits - 3 };
        let value = |s: &Sum, carry: i128| s.carry * carry + s.of.iter().map(|x| x.1 * most(x.0)).sum::<i128>() + s.more;
        let step = growing.iter().map(|s| value(s, 0)).max().unwrap_or(0);
        let rounds = if step == 0 { 1 << 40 } else { ((1i128 << (bits - 4)) / step).min(1 << 40) };
        let start = kept.iter().filter(|s| s.carry == 0).map(|s| value(s, 0)).max().unwrap_or(0).max(1 << (bits - 3));
        let largest = start + (rounds + 1) * step;
        if rounds < ROUNDS || w.sums.iter().any(|s| s.1.iter().any(|x| value(x, largest) >= 1 << (bits - 1))) {
            return None;
        }
        let stores = stores.iter().filter_map(|p| if let TX::Index(_, i) = &p.k { Some(&**i as *const TE) } else { None }).collect();
        let sums: Vec<*const TE> = w.sums.iter().map(|s| s.0).collect();
        let mut orders = HashMap::new();
        for (e, v) in &w.chosen {
            let last = v.iter().filter(|x| x.1).count();
            // SAFETY: nodes of `b`
            if v.len() > 1 && last == 1 && !v[v.len() - 1].1 && v.iter().all(|x| self.cannot_fail(unsafe { &*x.0 }, &sums)) {
                let mut order: Vec<*const TE> = v.iter().filter(|x| !x.1).map(|x| x.0).collect();
                order.extend(v.iter().filter(|x| x.1).map(|x| x.0));
                orders.insert(*e, order);
            }
        }
        let mut reads: Vec<(From, bool)> = w.sources.iter().enumerate().flat_map(|(k, s)| s.1.iter().map(move |x| (*x, k))).map(|(x, k)| (x, small(k))).collect();
        reads.extend(w.kept.iter().map(|l| (From::Local(*l), false)));
        Some(Fill { width: bits, sums, reads, rounds: rounds as i64, var, at, stores, carried: w.carried, name: String::new(), orders })
    }
    /// Can it neither fail, when all elements exist and these sums do not overflow, nor change anything?
    fn cannot_fail(&self, e: &TE, sums: &[*const TE]) -> bool {
        let mut ok = true;
        each_expr(e, &mut |x| {
            ok &= match &x.k {
                TX::Local(l) => !self.f.locals[*l as usize].flag,
                TX::Int(_) | TX::Bool(_) | TX::Str(_) | TX::Cond(..) | TX::Not(_) | TX::And(..) | TX::Or(..) => true,
                TX::Truthy(y) | TX::Num(y) => matches!(self.k(y.ty), TyK::Int(_) | TyK::Bool),
                TX::Cmp(op, a, _) => matches!(self.k(a.ty), TyK::Int(_) | TyK::Bool) || self.c.t.sh(a.ty) == STR && matches!(op, crate::ast::CmpOp::Eq | crate::ast::CmpOp::Ne),
                TX::Index(b, _) => matches!(self.k(b.ty), TyK::List(_)),
                TX::Bin(..) => sums.contains(&(x as *const TE)) || self.is_sure(x),
                _ => false,
            }
        });
        ok
    }
}
