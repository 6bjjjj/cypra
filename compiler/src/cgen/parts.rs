//! Small functions that only put a text together, such as `def quote(s): return '"' + s.replace('"', '\\"') + '"'`. Where the result of such a call is a piece of
//! another text (an operand of an f-string or of a sum of texts, an element of a `join`), the expression takes the place of the call, and its pieces are
//! written into the buffer of the whole text (texts.rs) without becoming an object first. Not with --debug, whose error reports list every call.
use super::exprs::te;
use super::inline::PREFIX; // the threads of a parallel loop have variables with such names of their own
use super::*;
use crate::ast::BinOp;
use crate::check::constants::{each_block, each_stmt};

/// Nodes of the largest expression that is copied, and of all copies of it in one function
const SMALL: usize = 32;
const ALL: usize = 160;
/// A larger function than SMALL is copied, too, when the program calls it from no more places than that. (A copy of a function that check/special.rs has made counts as well.)
const FEW: usize = 3;

impl Gen<'_> {
    /// After inline_small(), which fills the tables of fields that may be missing. Not with --cores: a loop hands the text that a call returns to the thread
    /// that prints it, but not one that is put together behind statements.
    pub fn open_texts(&mut self) {
        if self.opt.trace || self.opt.cores || std::env::var("CYPRA_LISTS").is_ok_and(|v| v == "off") {
            return;
        }
        let mut all: HashMap<InstId, usize> = HashMap::new();
        self.c.insts.iter().for_each(|x| stmts::deep(&x.body.stmts, &mut |e| if let TX::Call(c, _) = &e.k { *all.entry(*c).or_default() += 1 }, &mut |_| {}));
        let few = |i: InstId| all.get(&i).is_some_and(|n| *n <= FEW);
        let makers: HashMap<InstId, (Body, usize)> = (0..self.c.insts.len() as InstId).filter_map(|i| Some((i, self.text_maker(i, if few(i) { ALL } else { SMALL })?))).collect();
        if makers.is_empty() {
            return;
        }
        // errors name the function in the program text
        let mut names: Vec<InstId> = makers.keys().copied().collect();
        names.sort();
        for i in names {
            stmts::deep(&makers[&i].0.stmts, &mut |e| {
                let v = self.origin.entry(e.sp).or_default();
                if !v.contains(&i) {
                    v.push(i);
                }
            }, &mut |_| {});
        }
        for i in 0..self.c.insts.len() {
            if self.c.insts[i].is_gen {
                continue;
            }
            let mut b = std::mem::take(&mut self.c.insts[i].body);
            let mut calls: HashMap<InstId, usize> = HashMap::new();
            stmts::deep(&b.stmts, &mut |e| if let TX::Call(c, _) = &e.k { *calls.entry(*c).or_default() += 1 }, &mut |_| {});
            let (first, mut more) = (b.locals.len(), vec![]);
            let mut open = |e: &mut TE| {
                let TX::Call(c, args) = &mut e.k else { return };
                let Some((f, nodes)) = makers.get(c).filter(|_| *c as usize != i) else { return };
                let same = |a: Ty, b: Ty| self.c.t.sh(a) == self.c.t.sh(b);
                let fits = f.params.len() == args.len() && f.params.iter().zip(&*args).all(|(p, a)| same(f.locals[*p as usize].ty, a.ty) && !assigns(a));
                if fits && calls.get(c).is_some_and(|n| n * nodes <= ALL) {
                    let args = std::mem::take(args);
                    *e = unfold(f, args, e.ty, first, &mut more);
                }
            };
            each_block(&mut b.stmts, &mut |e| {
                let text = self.c.t.sh(e.ty) == STR;
                match &mut e.k {
                    TX::FStr(p) => p.iter_mut().for_each(|x| if let FP::Val(v, false, None) = x { open(v) }),
                    TX::Bin(BinOp::Add, a, b) if text => {
                        open(a);
                        open(b);
                    }
                    TX::Op("str.join", v) => {
                        if let TX::Block(b, _) = &mut v[1].k {
                            each_stmt(b, &mut |s| if let SX::Expr(TE { k: TX::Op("list.append", v), .. }) = &mut s.k { open(&mut v[1]) });
                        }
                    }
                    _ => {}
                }
            });
            b.locals.extend(more);
            self.c.insts[i].body = b;
        }
    }

    /// Statements that set own variables, and then `return` with a text that is put together. Its pieces are worked out in the same order in the text of the caller, and when
    /// one raises an exception, that text is not finished either.
    fn text_maker(&self, i: InstId, most: usize) -> Option<(Body, usize)> {
        let x = &self.c.insts[i as usize];
        if x.is_gen || x.item.is_some() || x.raises || self.self_by_ptr(i) || x.def.has_decorator("noinline") || x.body.locals.iter().any(|l| l.store != Store::Plain || l.flag) {
            return None;
        }
        let [sets @ .., TS { k: SX::Return(Some(r)), .. }] = &x.body.stmts[..] else { return None };
        // other lists, dicts and tuples have a place of their own that depends on the statement which sets the variable
        let simple = |t: Ty| matches!(self.k(t), TyK::Str | TyK::Int(_) | TyK::Bool | TyK::F64) || self.c.class_map.contains_key(&self.c.t.sh(t));
        if !x.body.params.iter().all(|p| simple(x.body.locals[*p as usize].ty)) {
            return None;
        }
        if self.c.t.sh(r.ty) != STR || self.c.t.sh(x.ret) != STR || !matches!(r.k, TX::FStr(_) | TX::Bin(BinOp::Add, ..)) {
            return None;
        }
        let (mut nodes, mut known) = (0, x.body.params.iter().copied().collect::<HashSet<LocalId>>());
        let plain = |t: Ty| matches!(self.k(t), TyK::Str | TyK::Int(_) | TyK::Bool | TyK::F64);
        let mut fine = |e: &TE, known: &HashSet<LocalId>| {
            let mut ok = true;
            stmts::each_expr(e, &mut |e| {
                nodes += 1;
                ok &= match &e.k {
                    TX::Str(_) | TX::Int(_) | TX::Bool(_) | TX::Float(_) => true,
                    TX::Local(l) => known.contains(l),
                    TX::Field(b, k, _) => self.is_struct(b.ty) || !self.late_somewhere(b.ty, *k) && self.field_owner(b.ty, *k).is_some(),
                    TX::Bin(BinOp::Add, ..) if self.c.t.sh(e.ty) == STR => true,
                    TX::Bin(_, a, b) | TX::Cmp(_, a, b) => plain(a.ty) && plain(b.ty) && plain(e.ty),
                    TX::Neg(_) | TX::Num(_) | TX::Truthy(_) | TX::Not(_) | TX::And(..) | TX::Or(..) | TX::Cond(..) | TX::Cast(_, false) => plain(e.ty),
                    TX::FStr(p) => p.iter().all(|x| match x {
                        FP::Lit(_) => true,
                        // a specification that is known: `{x:02}`
                        FP::Val(v, _, spec) => plain(v.ty) && spec.as_ref().is_none_or(|s| matches!(&s.k, TX::Str(_)) || matches!(&s.k, TX::FStr(l) if l.iter().all(|x| matches!(x, FP::Lit(_))))),
                    }),
                    TX::Op("str" | "repr", v) => plain(v[0].ty),
                    TX::Op("len", v) => matches!(self.k(v[0].ty), TyK::Str | TyK::List(_)),
                    TX::Op("abs" | "min2" | "max2", v) => v.iter().all(|x| plain(x.ty)),
                    TX::Op("str.replace" | "str.upper" | "str.lower" | "str.strip" | "str.lstrip" | "str.rstrip", _) => true,
                    TX::Call(c, a) => *c != i && plain(e.ty) && a.iter().all(|x| simple(x.ty)),
                    TX::CallExtern(_, a) => plain(e.ty) && a.iter().all(|x| plain(x.ty)),
                    _ => false,
                };
            });
            ok
        };
        for s in sets {
            let SX::Set(TE { k: TX::Local(l), .. }, v) = &s.k else { return None };
            if !plain(v.ty) || self.c.t.sh(v.ty) != self.c.t.sh(x.body.locals[*l as usize].ty) || !fine(v, &known) {
                return None;
            }
            known.insert(*l);
        }
        (fine(r, &known) && nodes <= most).then(|| (x.body.clone(), nodes))
    }

    /// A text behind statements that only set variables, as they are made here
    pub fn text_block<'a>(&self, e: &'a TE) -> Option<(&'a [TS], &'a TE)> {
        let TX::Block(b, r) = &e.k else { return None };
        (self.c.t.sh(e.ty) == STR && b.iter().all(|s| matches!(&s.k, SX::Set(TE { k: TX::Local(_), .. }, _)))).then_some((&b[..], &**r))
    }
}

/// `(p = a; q = b; text)` for the call f(a, b): the arguments are evaluated once and before the text, as in the call
fn unfold(f: &Body, args: Vec<TE>, ty: Ty, first: usize, more: &mut Vec<Local>) -> TE {
    let mut names: HashMap<LocalId, LocalId> = HashMap::new();
    let mut b: Vec<TS> = vec![];
    for (p, a) in f.params.iter().zip(args) {
        let x = &f.locals[*p as usize];
        more.push(Local { name: format!("{PREFIX}{}", x.name), ..x.clone() });
        let l = (first + more.len() - 1) as LocalId;
        names.insert(*p, l);
        b.push(TS { sp: a.sp, k: SX::Set(te(TX::Local(l), a.ty, a.sp), a) });
    }
    let mut s = f.stmts.clone();
    for x in &s {
        if let SX::Set(TE { k: TX::Local(l), .. }, _) = &x.k {
            names.entry(*l).or_insert_with(|| {
                let x = &f.locals[*l as usize];
                more.push(Local { name: format!("{PREFIX}{}", x.name), ..x.clone() });
                (first + more.len() - 1) as LocalId
            });
        }
    }
    each_block(&mut s, &mut |e| if let TX::Local(l) = &mut e.k { *l = names[l] });
    let Some(TS { k: SX::Return(Some(r)), .. }) = s.pop() else { unreachable!("text_maker() has seen it") };
    b.extend(s);
    let sp = r.sp;
    te(TX::Block(b, Box::new(r)), ty, sp)
}

fn assigns(e: &TE) -> bool {
    let mut r = false;
    stmts::each_expr(e, &mut |e| r |= matches!(e.k, TX::Walrus(..) | TX::WalrusGlobal(..)));
    r
}
