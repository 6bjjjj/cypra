//! Generators that are thrown away half way. Python closes a generator when its last reference goes away: its `finally` blocks and `with` statements run at once.
//! There are no counts of references here, but often the program text shows who holds a generator. This file finds
//! * the generators that have something to do then (`wants`): they wait inside of a `try` that has a `finally` block or catches GeneratorExit, or they hold
//!   another generator that has, or they wait in `yield from it`, which closes `it` although others may go on using it,
//! * the variables and parameters that only use the generator that they hold and never hand it on (what is not `kept`), and
//! * the places that make a new generator (`new`),
//! and puts the end of each generator where its last user is done with it:
//! * `for x in rows():`, `zip(rows(), ...)`, `next(rows())`: behind the loop, however it is left, and behind the call,
//! * `only_even(rows())`: the function gets a version of its own, which closes its parameter when it ends,
//! * `it = rows()`: when the variable gets another value or is deleted, and at the end of the function, or of the program for a variable of the main module.
//!
//! A generator that an object, a list or a closure holds is not closed. Programs without such generators stay as they are.
//!
//! It also marks the loops of `yield from` that hand on what is thrown into the generator (`pass_on`), and that close the inner generator with the outer one.
use super::constants::each_block;
use super::stmts::sure;
use super::*;
use crate::cgen::walk::{deep, walk, walk_expr};

/// The variable of the loop that `yield from` stands for
pub const FROM: &str = "from";
/// Variables that this file makes: a parallel loop has its own ones, see `from_small` in cgen/inline.rs
const OWN: &str = "$in $gen";

#[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Debug)]
enum Spot {
    L(InstId, LocalId),
    G(u32),
}
/// What becomes of a generator that an expression gives
#[derive(Clone, Default)]
struct Use {
    /// Somebody may hold it for longer.
    keep: bool,
    /// It is an argument for these parameters.
    to: Vec<Spot>,
    /// The generator in this variable holds it.
    held: Option<Spot>,
}
#[derive(Default)]
struct Closing {
    /// Closing the generator that a call of this function gives runs code.
    wants: Vec<bool>,
    /// Every call of this function gives a new generator.
    makes: Vec<bool>,
    /// Functions that are used as values
    values: Vec<InstId>,
    kept: HashSet<Spot>,
    to: Vec<(Spot, Spot)>,
    held: Vec<(Spot, Spot)>,
    /// Variables that hold generators: how often they get one, whether it always is a new one, and in which function (None: several)
    sets: HashMap<Spot, (u32, bool, Option<InstId>)>,
    deleted: HashSet<Spot>,
    /// Variables that a function returns
    given: HashSet<Spot>,
    /// Parameters that get a generator which others know, too
    shown: HashSet<Spot>,
    /// Versions of functions that close some of their parameters
    versions: HashMap<(InstId, Vec<usize>), InstId>,
    /// `_iter_drop` and `_iter_close` for each type of iterator
    drops: HashMap<(Ty, bool), InstId>,
}

/// What happens when a variable of a function gets another generator
#[derive(Default)]
struct Renewed {
    /// Hidden variables that hold what the variables of the program hold, until it is closed
    own: HashMap<Spot, LocalId>,
    /// Variables whose generator another one uses: a hidden variable for the one before, which is closed `behind` the next value of the variable with the other one
    last: HashMap<Spot, LocalId>,
    behind: HashMap<Spot, Vec<LocalId>>,
    /// The same where nobody can tell when the others are done with it
    lost: HashSet<Spot>,
}

/// Every list of statements at any depth, the inner ones first; `f` also gets the value of the block that a list belongs to.
fn each_list(b: &mut Vec<TS>, f: &mut dyn FnMut(&mut Vec<TS>, Option<&mut Box<TE>>)) {
    fn inner(b: &mut Vec<TS>, f: &mut dyn FnMut(&mut Vec<TS>, Option<&mut Box<TE>>)) {
        let mut one = |b: &mut Vec<TS>| {
            inner(b, f);
            f(b, None);
        };
        for s in b.iter_mut() {
            match &mut s.k {
                SX::If(_, a, b) | SX::While(_, a, b) | SX::For(_, a, b) => { one(a); one(b) }
                SX::ParFor { body, .. } | SX::Block(body) => one(body),
                SX::Arms(v) => v.iter_mut().for_each(|a| { one(&mut a.binds); one(&mut a.body) }),
                SX::Try { body, handlers, orelse, finally } => {
                    one(body);
                    handlers.iter_mut().for_each(|h| one(&mut h.body));
                    one(orelse);
                    one(finally);
                }
                _ => {}
            }
        }
    }
    each_block(b, &mut |e| if let TX::Block(s, r) = &mut e.k {
        inner(s, f);
        f(s, Some(r));
    });
    inner(b, f);
    f(b, None);
}
fn mentions(b: &[TS], l: LocalId) -> usize {
    let mut n = 0;
    deep(b, &mut |e| n += matches!(&e.k, TX::Local(m) | TX::Walrus(m, _) if *m == l) as usize, &mut |_| {});
    n
}
fn yields(b: &[TS]) -> bool {
    let mut hit = false;
    deep(b, &mut |_| {}, &mut |s| hit |= matches!(s.k, SX::Yield(_)));
    hit
}

impl Closing {
    /// Is this value a generator that nothing else can know?
    fn new(&self, c: &Checker, e: &TE) -> bool {
        match &e.k {
            TX::Call(i, _) | TX::CallItem(i, ..) => self.makes[*i as usize],
            TX::CallVirt(v, _) => { let v = versions(c, *v); !v.is_empty() && v.iter().all(|i| self.makes[*i as usize]) }
            TX::CallFn(..) => { let v = self.called(c, e); !v.is_empty() && v.iter().all(|i| self.makes[*i as usize]) }
            TX::Some(x) | TX::Unwrap(x, _) | TX::Cast(x, _) | TX::Block(_, x) => self.new(c, x),
            TX::Cond(_, a, b) => self.new(c, a) && self.new(c, b),
            _ => false,
        }
    }
    /// Has a new generator something to do when it is closed?
    fn wanted(&self, c: &Checker, e: &TE) -> bool {
        match &e.k {
            TX::Call(i, v) | TX::CallItem(i, _, v) => self.wants[*i as usize] || c.insts[*i as usize].is_gen && !self.owned(c, *i, v).is_empty(),
            TX::CallVirt(v, _) => versions(c, *v).iter().any(|i| self.wants[*i as usize]),
            TX::CallFn(..) => self.called(c, e).iter().any(|i| self.wants[*i as usize]),
            TX::Some(x) | TX::Unwrap(x, _) | TX::Cast(x, _) | TX::Block(_, x) => self.wanted(c, x),
            TX::Cond(_, a, b) => self.wanted(c, a) || self.wanted(c, b),
            _ => false,
        }
    }
    /// Arguments that only the called function knows, and that it has to close
    fn owned(&self, c: &Checker, i: InstId, v: &[TE]) -> Vec<usize> {
        (0..v.len()).filter(|k| self.new(c, &v[*k]) && self.wanted(c, &v[*k]) && param(c, i, v.len(), *k).is_some_and(|p| !self.kept.contains(&p))).collect()
    }
    /// The functions that the call of a function value may mean
    fn called(&self, c: &Checker, e: &TE) -> Vec<InstId> {
        self.values.iter().copied().filter(|i| c.t.sh(c.insts[*i as usize].ret) == c.t.sh(e.ty)).collect()
    }
    fn holder(&self, c: &Checker, s: Spot) -> bool {
        !self.kept.contains(&s) && self.sets.get(&s).is_some_and(|x| x.1) && !own_param(c, s)
    }

    /// Closing the generator `i` in the middle of `yield from e` closes `e`, too. Does anybody notice that?
    fn noticed(&self, c: &Checker, i: InstId, e: &TE) -> bool {
        if self.new(c, e) { return self.wanted(c, e); }
        match spot(c, i, e) {
            Some(s) if own_param(c, s) => self.shown.contains(&s) || self.values.contains(&i),
            Some(s) => !self.holder(c, s),
            None => true,
        }
    }

    // ---------------------------------------------------------------- who uses which generator

    fn value(&mut self, c: &Checker, i: InstId, e: &TE, u: &Use) {
        let look = Use::default();
        let keep = Use { keep: true, ..Use::default() };
        if let Some(s) = spot(c, i, e) {
            if u.keep { self.kept.insert(s); }
            self.to.extend(u.to.iter().map(|t| (s, *t)));
            self.held.extend(u.held.map(|h| (s, h)));
            return;
        }
        match &e.k {
            TX::Some(x) | TX::Unwrap(x, _) | TX::Cast(x, _) => self.value(c, i, x, u),
            TX::Op("local.checked", v) => self.value(c, i, &v[0], u),
            TX::Cond(t, a, b) => { self.value(c, i, t, &look); self.value(c, i, a, u); self.value(c, i, b, u) }
            TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) => { self.value(c, i, a, u); self.value(c, i, b, u) }
            TX::IsNone(x) | TX::Truthy(x) | TX::Not(x) => self.value(c, i, x, &look),
            TX::Cmp(_, a, b) => { self.value(c, i, a, &look); self.value(c, i, b, &look) }
            TX::Block(b, r) => { self.block(c, i, b); self.value(c, i, r, u) }
            TX::Op("next" | "next.opt" | "iter.throw" | "iter.finish" | "iter.suspended", v) => v.iter().enumerate().for_each(|(k, x)| self.value(c, i, x, if k == 0 { &look } else { &keep })),
            TX::Op("name.del", v) => self.deleted.extend(spot(c, i, &v[0])),
            TX::Walrus(l, x) => { self.kept.insert(Spot::L(i, *l)); self.value(c, i, x, &keep) }
            TX::WalrusGlobal(g, x) => { self.kept.insert(Spot::G(*g)); self.value(c, i, x, &keep) }
            TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) => {
                let (of, v): (Vec<InstId>, &Vec<TE>) = match &e.k {
                    TX::Call(f, v) => (vec![*f], v),
                    TX::CallItem(f, env, v) => { self.value(c, i, env, &keep); (vec![*f], v) }
                    TX::CallVirt(f, v) => (versions(c, *f), v),
                    _ => unreachable!("a call"),
                };
                if holds(c, e.ty) && !self.new(c, e) { self.shown.extend(&u.to); }
                // the generator that a call makes holds its arguments; a function is done with them
                let gen = of.iter().any(|f| c.insts[*f as usize].is_gen);
                for (k, x) in v.iter().enumerate() {
                    let to: Option<Vec<Spot>> = of.iter().map(|f| param(c, *f, v.len(), k)).collect();
                    let u = match to {
                        Some(to) if holds(c, x.ty) && !of.is_empty() => if gen { Use { to: u.to.iter().copied().chain(to).collect(), ..u.clone() } } else { Use { to, ..Use::default() } },
                        _ => keep.clone(),
                    };
                    self.value(c, i, x, &u);
                }
            }
            // another thread
            TX::Spawn(x) => walk_expr(x, &mut |x| self.value(c, i, x, &keep), &mut |_| {}),
            _ => {
                if holds(c, e.ty) { self.shown.extend(&u.to); }
                let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
                walk_expr(e, &mut |x| es.push(x), &mut |b| bs.push(b));
                // SAFETY: the pointers refer into `e`
                es.into_iter().for_each(|x| self.value(c, i, unsafe { &*x }, &keep));
                bs.into_iter().for_each(|b| self.block(c, i, unsafe { &*b }));
            }
        }
    }
    fn block(&mut self, c: &Checker, i: InstId, b: &[TS]) {
        let look = Use::default();
        let keep = Use { keep: true, ..Use::default() };
        for s in b {
            match &s.k {
                SX::Expr(e) => self.value(c, i, e, &look),
                SX::Set(p, v) => match spot(c, i, p) {
                    Some(at) => {
                        let new = self.new(c, v) || matches!(v.k, TX::None);
                        let x = self.sets.entry(at).or_insert((0, true, Some(i)));
                        *x = (x.0 + 1, x.1 && new, x.2.filter(|f| *f == i));
                        self.value(c, i, v, &Use { held: Some(at), ..Use::default() });
                    }
                    None => { self.value(c, i, p, &keep); self.value(c, i, v, &keep) }
                },
                SX::If(e, a, b) | SX::While(e, a, b) => { self.value(c, i, e, &look); self.block(c, i, a); self.block(c, i, b) }
                SX::For(src, a, b) => {
                    for x in src {
                        x.e.iter().for_each(|e| self.value(c, i, e, if x.kind == Src::Iter { &look } else { &keep }));
                        self.kept.extend(x.vars.iter().map(|l| Spot::L(i, *l))); // its generators come from a list or another generator
                    }
                    self.block(c, i, a);
                    self.block(c, i, b);
                }
                SX::ParFor { captures, first_inner, end_inner, .. } => {
                    self.kept.extend(captures.iter().copied().chain(*first_inner..*end_inner).map(|l| Spot::L(i, l)));
                    let mut subs: Vec<*const [TS]> = vec![];
                    walk(s, &mut |e| self.value(c, i, e, &keep), &mut |b| subs.push(b));
                    // SAFETY: the pointers refer into `s`
                    subs.into_iter().for_each(|b| self.block(c, i, unsafe { &*b }));
                }
                SX::Arms(v) => for a in v {
                    self.value(c, i, &a.cond, &look);
                    self.block(c, i, &a.binds);
                    a.guard.iter().for_each(|g| self.value(c, i, g, &look));
                    self.block(c, i, &a.body);
                },
                SX::Try { body, handlers, orelse, finally } => {
                    self.block(c, i, body);
                    handlers.iter().for_each(|h| self.block(c, i, &h.body));
                    self.block(c, i, orelse);
                    self.block(c, i, finally);
                }
                SX::Block(b) => self.block(c, i, b),
                SX::Aug(p, _, v) => { self.value(c, i, p, &keep); self.value(c, i, v, &keep) }
                SX::Return(Some(e)) if spot(c, i, e).is_some() => self.given.extend(spot(c, i, e)),
                SX::Return(Some(e)) | SX::Raise(Some(e)) | SX::Yield(e) => self.value(c, i, e, &keep),
                SX::Return(None) | SX::Raise(None) | SX::Break | SX::Continue => {}
            }
        }
    }

    // ---------------------------------------------------------------- where they end

    fn local(&self, locals: &mut Vec<Local>, ty: Ty, sp: Span) -> LocalId {
        locals.push(Local { name: OWN.into(), ty, store: Store::Plain, sp, bits: 64, nonneg: false, writes: 1, flag: false });
        locals.len() as LocalId - 1
    }
    /// `_iter_drop`, or `_iter_close`, for iterators of this type
    fn ending(&mut self, c: &mut Checker, it: Ty, close: bool, sp: Span) -> Res<InstId> {
        let it = match *c.t.k(it) { TyK::Opt(t) => t, _ => it };
        let it = c.t.resolve(it);
        if let Some(f) = self.drops.get(&(it, close)) { return Ok(*f); }
        let name = if close { "_iter_close" } else { "_iter_drop" };
        let (m, Some(Sym::Func(d))) = (c.prelude, c.modules[c.prelude].names.get(name).cloned()) else { panic!("prelude lacks {name}") };
        let f = c.instantiate(None, &d, m, None, None, vec![it], HashMap::new(), sp)?;
        self.drops.insert((it, close), f);
        self.grow(c);
        Ok(f)
    }
    /// The statement that closes the generator in the variable `l`, if there is one in it
    fn drop(&mut self, c: &mut Checker, l: TE) -> Res<TS> {
        let sp = l.sp;
        let f = self.ending(c, l.ty, false, sp)?;
        let end = |l: TE| TS { k: SX::Expr(te(TX::Call(f, vec![l]), UNIT, sp)), sp };
        Ok(match *c.t.k(l.ty) {
            TyK::Opt(t) => {
                let there = te(TX::Not(bx(te(TX::IsNone(bx(l.clone())), BOOL, sp))), BOOL, sp);
                TS { k: SX::If(there, vec![end(te(TX::Unwrap(bx(l), false), t, sp))], vec![]), sp }
            }
            _ => end(l),
        })
    }
    fn grow(&mut self, c: &Checker) {
        self.wants.resize(c.insts.len(), false);
        self.makes.resize(c.insts.len(), false);
    }
    /// The version of function `i` that closes some of its arguments when it ends. `ks`: their places, counted from the end. It gets its body last of all.
    fn version(&mut self, c: &mut Checker, i: InstId, ks: Vec<usize>) -> InstId {
        if let Some(v) = self.versions.get(&(i, ks.clone())) {
            return *v;
        }
        let x = &c.insts[i as usize];
        let mut tparams = x.tparams.clone();
        tparams.insert(format!("$closes {ks:?}"), INT); // functions with the same types are one in the C code
        let new = Inst {
            def: x.def.clone(), module: x.module, self_ty: x.self_ty, item: x.item, tparams, params: x.params.clone(), ret: x.ret, done: true, body: Body::default(), is_gen: x.is_gen,
            name: x.name.clone(), ret_used: x.ret_used, from: x.from, raises: x.raises, known: x.known.clone(), asked: vec![], blind: x.blind, seen_as: x.seen_as.clone(),
        };
        c.insts.push(new);
        let v = c.insts.len() as InstId - 1;
        self.grow(c);
        (self.wants[v as usize], self.makes[v as usize]) = (self.wants[i as usize] || c.insts[i as usize].is_gen, self.makes[i as usize]);
        self.versions.insert((i, ks), v);
        v
    }
    /// Calls in expressions: a function that gets a new generator, and next()
    fn calls(&mut self, c: &mut Checker, b: &mut [TS], locals: &mut Vec<Local>) -> Res<()> {
        let mut spawned: HashSet<*const TE> = HashSet::new();
        deep(b, &mut |e| if let TX::Spawn(x) = &e.k { spawned.insert(&**x); }, &mut |_| {});
        let mut r = Ok(());
        each_block(b, &mut |e| {
            if r.is_err() || spawned.contains(&(e as *const TE)) { return; }
            r = (|| {
                match &mut e.k {
                    TX::Call(i, v) | TX::CallItem(i, _, v) => {
                        let ks = self.owned(c, *i, v);
                        if !ks.is_empty() { *i = self.version(c, *i, ks.iter().map(|k| v.len() - k).collect()); }
                    }
                    // the versions of a method that subclasses override: the call itself closes what it hands over
                    TX::CallVirt(f, v) => {
                        let of = versions(c, *f);
                        let ks: Vec<usize> = (0..v.len()).filter(|k| self.new(c, &v[*k]) && self.wanted(c, &v[*k]) && of.iter().all(|i| param(c, *i, v.len(), *k).is_some_and(|p| !self.kept.contains(&p)) && !c.insts[*i as usize].is_gen)).collect();
                        if ks.is_empty() { return Ok(()); }
                        let (ty, sp) = (e.ty, e.sp);
                        let (mut b, mut finally) = (vec![], vec![]);
                        for k in ks {
                            let (t, opt) = (v[k].ty, c.t.opt(v[k].ty));
                            let l = self.local(locals, opt, sp);
                            let me = te(TX::Local(l), opt, sp);
                            b.push(TS { k: SX::Set(me.clone(), te(TX::None, opt, sp)), sp });
                            let made = std::mem::replace(&mut v[k], te(TX::None, t, sp));
                            let made = if c.t.sh(t) == c.t.sh(opt) { made } else { te(TX::Some(bx(made)), opt, sp) };
                            let set = te(TX::Walrus(l, bx(made)), opt, sp);
                            v[k] = if c.t.sh(t) == c.t.sh(opt) { set } else { te(TX::Unwrap(bx(set), false), t, sp) };
                            finally.push(self.drop(c, me)?);
                        }
                        let call = te(std::mem::replace(&mut e.k, TX::None), ty, sp);
                        let (s, r) = if c.t.sh(ty) == UNIT { (SX::Expr(call), te(TX::None, ty, sp)) } else {
                            let x = te(TX::Local(self.local(locals, ty, sp)), ty, sp);
                            (SX::Set(x.clone(), call), x)
                        };
                        b.push(TS { k: SX::Try { body: vec![TS { k: s, sp }], handlers: vec![], orelse: vec![], finally }, sp });
                        e.k = TX::Block(b, bx(r));
                    }
                    TX::Op("next" | "next.opt", v) if self.new(c, &v[0]) && self.wanted(c, &v[0]) => {
                        let (ty, sp) = (e.ty, e.sp);
                        let (g, x) = (self.local(locals, v[0].ty, sp), self.local(locals, ty, sp));
                        let g = te(TX::Local(g), v[0].ty, sp);
                        let x = te(TX::Local(x), ty, sp);
                        let made = std::mem::replace(&mut v[0], g.clone());
                        let old = std::mem::replace(&mut e.k, TX::None);
                        let set = |p: &TE, v: TE| TS { k: SX::Set(p.clone(), v), sp };
                        let b = vec![set(&g, made), set(&x, te(old, ty, sp)), self.drop(c, g)?];
                        e.k = TX::Block(b, bx(x));
                    }
                    _ => {}
                }
                Ok(())
            })();
        });
        r
    }
    /// Loops over new generators
    fn loops(&mut self, c: &mut Checker, b: &mut Vec<TS>, locals: &mut Vec<Local>) -> Res<()> {
        let mut n = 0;
        while n < b.len() {
            let sp = b[n].sp;
            let SX::For(src, body, _) = &mut b[n].k else { n += 1; continue };
            let one = src.len() == 1;
            if is_from(locals, src) && yields(body) {
                // others may go on using one that is not new: closing it shows then
                let ends = !self.new(c, &src[0].e[0]) || self.wanted(c, &src[0].e[0]);
                if ends || c.throws_any {
                    let close = if ends { Some(self.ending(c, src[0].e[0].ty, true, sp)?) } else { None };
                    if let Some(s) = pass_on(src, body, locals, close, sp) {
                        b.insert(n, s);
                        n += 1;
                    }
                }
                n += 1;
                continue;
            }
            let (mut first, mut ends) = (vec![], vec![]);
            for x in src.iter_mut().filter(|x| x.kind == Src::Iter) {
                if !self.new(c, &x.e[0]) || !self.wanted(c, &x.e[0]) { continue; }
                let ty = x.e[0].ty;
                let opt = c.t.opt(ty);
                let l = self.local(locals, if one { ty } else { opt }, sp);
                let me = te(TX::Local(l), if one { ty } else { opt }, sp);
                if one {
                    let made = std::mem::replace(&mut x.e[0], me.clone());
                    first.push(TS { k: SX::Set(me.clone(), made), sp });
                } else {
                    // zip(rows(), f()): in the order in which they are written, and `f` may raise
                    first.push(TS { k: SX::Set(me.clone(), te(TX::None, opt, sp)), sp });
                    let made = std::mem::replace(&mut x.e[0], te(TX::None, ty, sp));
                    x.e[0] = te(TX::Unwrap(bx(te(TX::Walrus(l, bx(te(TX::Some(bx(made)), opt, sp))), opt, sp)), false), ty, sp);
                }
                ends.push(self.drop(c, me)?);
            }
            if !ends.is_empty() {
                ends.reverse(); // as zip() drops its iterators
                let whole = std::mem::replace(&mut b[n].k, SX::Break);
                b[n].k = SX::Try { body: vec![TS { k: whole, sp }], handlers: vec![], orelse: vec![], finally: ends };
                let at = n;
                n += first.len();
                b.splice(at..at, first);
            }
            n += 1;
        }
        Ok(())
    }
    /// Hidden variables end behind their last use in the list of statements that sets them. `r`: the value of the block; `open`: how often each is mentioned.
    fn hidden(&mut self, c: &mut Checker, b: &mut Vec<TS>, r: Option<&mut Box<TE>>, locals: &mut Vec<Local>, open: &mut HashMap<LocalId, usize>) -> Res<()> {
        let mut r = r;
        let mut n = 0;
        while n < b.len() {
            let SX::Set(TE { k: TX::Local(l), ty, .. }, _) = b[n].k else { n += 1; continue };
            let Some(all) = open.get(&l).copied() else { n += 1; continue };
            let sp = b[n].sp;
            let value = r.as_ref().map_or(0, |r| { let mut k = 0; crate::cgen::walk::each_expr(r, &mut |e| k += matches!(e.k, TX::Local(m) if m == l) as usize); k });
            let here: Vec<usize> = b.iter().map(|s| mentions(std::slice::from_ref(s), l)).collect();
            let Some(mut last) = here.iter().rposition(|k| *k > 0).filter(|k| *k > n || value > 0) else { n += 1; continue };
            // (a generator that is the value of the block goes on using it)
            if here[n..].iter().sum::<usize>() + value != all || value > 0 && r.as_ref().is_some_and(|r| holds(c, r.ty)) { n += 1; continue; }
            open.remove(&l);
            if let (Some(r), true) = (r.as_mut(), value > 0) {
                let ty = r.ty;
                if c.t.sh(ty) == UNIT {
                    b.push(TS { k: SX::Expr(std::mem::replace(&mut **r, te(TX::None, ty, sp))), sp });
                } else {
                    let x = te(TX::Local(self.local(locals, ty, sp)), ty, sp);
                    b.push(TS { k: SX::Set(x.clone(), std::mem::replace(&mut **r, x)), sp });
                }
                last = b.len() - 1;
            }
            let end = self.drop(c, te(TX::Local(l), ty, sp))?;
            let body: Vec<TS> = b.drain(n + 1..=last).collect();
            // (what is behind the variable and in the same list may hold others: they are in `body` now)
            b.insert(n + 1, TS { k: SX::Try { body, handlers: vec![], orelse: vec![], finally: vec![end] }, sp });
            let SX::Try { body, .. } = &mut b[n + 1].k else { unreachable!() };
            self.hidden(c, body, None, locals, open)?;
            n += 2;
        }
        Ok(())
    }
}

fn holds(c: &Checker, t: Ty) -> bool {
    match c.t.k(t) {
        TyK::Iter(_) => true,
        TyK::Opt(x) => matches!(c.t.k(*x), TyK::Iter(_)),
        _ => false,
    }
}
/// The versions of a method that the classes of the program have
fn versions(c: &Checker, v: u32) -> Vec<InstId> { c.virts[v as usize].impls.iter().map(|x| x.1).filter(|i| (*i as usize) < c.insts.len()).collect() }
fn settled(e: &TE) -> bool { matches!(e.k, TX::Local(_) | TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bool(_) | TX::None) }
/// The variable that `e` is, when it holds a generator
fn spot(c: &Checker, i: InstId, e: &TE) -> Option<Spot> {
    match &e.k {
        TX::Local(l) if holds(c, e.ty) => Some(Spot::L(i, *l)),
        TX::Global { id, .. } if holds(c, e.ty) => Some(Spot::G(*id)),
        _ => None,
    }
}
/// The parameter of `i` for argument `k` of `n`: the last arguments belong to the declared parameters.
fn param(c: &Checker, i: InstId, n: usize, k: usize) -> Option<Spot> {
    let p = &c.insts[i as usize].body.params;
    Some(Spot::L(i, p[(p.len() + k).checked_sub(n)?]))
}
/// Is this variable a parameter?
fn own_param(c: &Checker, s: Spot) -> bool { matches!(s, Spot::L(i, l) if c.insts[i as usize].body.params.contains(&l)) }
/// Marks the loop of a `yield from it`: what is thrown into the generator goes to `it`, and the function `close` ends `it` when the generator is closed. Gives the
/// statement in front of the loop that sets the variable for `it`, unless it is one already.
fn pass_on(src: &mut [LoopSrc], body: &mut Vec<TS>, locals: &mut Vec<Local>, close: Option<InstId>, sp: Span) -> Option<TS> {
    let at = body.iter().position(|s| matches!(s.k, SX::Yield(_)))?;
    let e = &mut src[0].e[0];
    let mut first = None;
    if !matches!(e.k, TX::Local(l) if locals[l as usize].store == Store::Plain) {
        locals.push(Local { name: OWN.into(), ty: e.ty, store: Store::Plain, sp, bits: 64, nonneg: false, writes: 1, flag: false });
        let me = te(TX::Local(locals.len() as LocalId - 1), e.ty, sp);
        first = Some(TS { k: SX::Set(me.clone(), std::mem::replace(e, me)), sp });
    }
    let v = std::iter::once(e.clone()).chain(close.map(|f| te(TX::Call(f, vec![e.clone()]), UNIT, sp))).collect();
    body.insert(at, TS { k: SX::Expr(te(TX::Op("iter.pass", v), UNIT, sp)), sp });
    first
}
/// Is this the loop of a `yield from it`, whose variable gets the elements themselves?
fn is_from(locals: &[Local], src: &[LoopSrc]) -> bool {
    matches!(src, [LoopSrc { kind: Src::Iter, vars, .. }] if locals.get(vars[0] as usize).is_some_and(|l| l.name.strip_prefix('$').and_then(|n| n.strip_prefix(FROM)).is_some_and(|n| n.parse::<u32>().is_ok())))
}

impl Checker {
    /// See the top of this file. New functions may need more: then the answer is true.
    pub fn close_generators(&mut self) -> Res<bool> {
        let live = self.reachable();
        let mut live: Vec<InstId> = live.into_iter().collect();
        live.sort();
        let (base, exit) = (self.prelude_class("BaseException"), self.prelude_class("GeneratorExit"));
        let own: Vec<InstId> = live.iter().copied().filter(|i| self.insts[*i as usize].is_gen && self.waits_in_try(&self.insts[*i as usize].body.stmts, base, exit)).collect();
        // `yield from it` of a generator that others may know
        let known = |i: &InstId| {
            let (x, mut hit) = (&self.insts[*i as usize], false);
            if x.is_gen { deep(&x.body.stmts, &mut |_| {}, &mut |s| if let SX::For(src, ..) = &s.k { hit = hit || is_from(&x.body.locals, src) && !matches!(src[0].e[0].k, TX::Call(..) | TX::CallItem(..)) }) }
            hit
        };
        if own.is_empty() && !live.iter().any(known) {
            if self.throws_any { live.iter().for_each(|i| self.pass_on(*i)); }
            return Ok(false);
        }
        live.iter().for_each(|i| self.join_sources(*i));
        let mut x = Closing::default();
        x.grow(self);
        own.iter().for_each(|i| x.wants[*i as usize] = true);
        // which functions give new generators? Those that are values have to be known first.
        for i in &live {
            deep(&self.insts[*i as usize].body.stmts, &mut |e| match &e.k {
                TX::ItemFn(_, f) => x.values.push(*f),
                TX::ItemFnLater(_, k) => x.values.extend(self.deferred[*k as usize].inst),
                _ => {}
            }, &mut |_| {});
            x.makes[*i as usize] = self.insts[*i as usize].is_gen;
        }
        x.values.sort();
        x.values.dedup();
        let gives: Vec<InstId> = live.iter().copied().filter(|i| !self.insts[*i as usize].is_gen && holds(self, self.insts[*i as usize].ret)).collect();
        let returned = |c: &Checker, i: InstId, f: &mut dyn FnMut(&TE)| deep(&c.insts[i as usize].body.stmts, &mut |_| {}, &mut |s| if let SX::Return(Some(e)) = &s.k { f(e) });
        let mut looked = false;
        loop {
            let more: Vec<InstId> = gives.iter().copied().filter(|i| !x.makes[*i as usize] && {
                let (mut n, mut all) = (0, true);
                returned(self, *i, &mut |e| { n += 1; all &= x.new(self, e) || spot(self, *i, e).is_some_and(|s| x.given.contains(&s) && x.holder(self, s)) });
                n > 0 && all
            }).collect();
            let found = !more.is_empty();
            more.into_iter().for_each(|i| x.makes[i as usize] = true);
            if found && !looked { continue; }
            if looked && !found { break; }
            // once more when a function was found that returns a variable: what it gives is new for others
            self.users(&mut x, &live);
            looked = true;
        }
        // a generator that waits while it holds one that wants to be closed wants it, too
        loop {
            let more: Vec<InstId> = live.iter().copied().filter(|i| !x.wants[*i as usize] && x.makes[*i as usize]).filter(|i| {
                let mut hit = false;
                let gen = self.insts[*i as usize].is_gen;
                if !gen { returned(self, *i, &mut |e| hit |= x.wanted(self, e)); }
                deep(&self.insts[*i as usize].body.stmts, &mut |_| {}, &mut |s| match &s.k {
                    SX::For(src, b, _) if gen && is_from(&self.insts[*i as usize].body.locals, src) => hit = hit || x.noticed(self, *i, &src[0].e[0]) && yields(b),
                    SX::For(src, b, _) if gen => hit = hit || src.iter().any(|s| s.kind == Src::Iter && x.new(self, &s.e[0]) && x.wanted(self, &s.e[0])) && yields(b),
                    SX::Set(p, v) => hit = hit || spot(self, *i, p).is_some_and(|p| (gen || x.given.contains(&p)) && x.holder(self, p)) && x.new(self, v) && x.wanted(self, v),
                    _ => {}
                });
                hit
            }).collect();
            if more.is_empty() { break; }
            more.into_iter().for_each(|i| x.wants[i as usize] = true);
        }
        // variables whose generator may have something to do
        let mut ends: HashSet<Spot> = HashSet::new();
        for i in &live {
            deep(&self.insts[*i as usize].body.stmts, &mut |_| {}, &mut |s| if let SX::Set(p, v) = &s.k {
                if let Some(p) = spot(self, *i, p).filter(|p| x.holder(self, *p) && !x.given.contains(p)) {
                    if x.new(self, v) && x.wanted(self, v) { ends.insert(p); }
                }
            });
        }
        let main = self.inits.last().copied();
        for i in live {
            let mut b = std::mem::take(&mut self.insts[i as usize].body);
            let r = self.close_in(&mut x, i, &mut b, &ends, main);
            self.insts[i as usize].body = b;
            r?;
        }
        // the versions that close parameters, made from the finished functions
        let mut versions: Vec<((InstId, Vec<usize>), InstId)> = x.versions.drain().collect();
        versions.sort();
        for ((i, ks), v) in versions {
            let mut b = self.insts[i as usize].body.clone();
            let sp = self.insts[i as usize].def.span;
            let mut finally = vec![];
            for k in ks {
                let l = b.params[b.params.len() - k];
                finally.push(x.drop(self, te(TX::Local(l), b.locals[l as usize].ty, sp))?);
            }
            // (z for z in zip(a, b)): as zip() drops its iterators
            if matches!(self.insts[i as usize].def.name.as_str(), "<generator>" | ITERATOR) { finally.reverse(); }
            // a generator that has not begun yet holds its arguments, too
            if self.insts[i as usize].is_gen { b.stmts.insert(0, TS { k: SX::Expr(te(TX::Op("iter.begin", vec![]), UNIT, sp)), sp }); }
            b.stmts = vec![TS { k: SX::Try { body: b.stmts, handlers: vec![], orelse: vec![], finally }, sp }];
            self.insts[v as usize].body = b;
        }
        Ok(true)
    }

    /// Finds out who keeps a generator.
    fn users(&self, x: &mut Closing, live: &[InstId]) {
        x.kept.clear();
        x.to.clear();
        x.held.clear();
        x.sets.clear();
        x.given.clear();
        x.shown.clear();
        x.deleted.clear();
        for i in live {
            let b = &self.insts[*i as usize].body;
            for (l, v) in b.locals.iter().enumerate().filter(|(_, v)| holds(self, v.ty)) {
                if v.store != Store::Plain { x.kept.insert(Spot::L(*i, l as LocalId)); }
            }
            x.block(self, *i, &b.stmts);
        }
        // a parameter that gets another value or is returned, and a variable that a generator holds and that gets a second one
        let twice = |s: &Spot| x.sets.get(s).is_some_and(|n| n.0 > 1) || x.deleted.contains(s) || x.given.contains(s);
        let odd: Vec<Spot> = x.sets.keys().chain(&x.given).filter(|s| own_param(self, **s)).copied().chain(x.held.iter().map(|h| h.0).filter(|s| twice(s))).collect();
        x.kept.extend(odd);
        let known: HashSet<InstId> = live.iter().copied().collect();
        loop {
            let n = x.kept.len();
            let more: Vec<Spot> = x.to.iter().filter(|(_, p)| x.kept.contains(p) || matches!(p, Spot::L(i, _) if !known.contains(i))).map(|t| t.0).chain(x.held.iter().filter(|(_, h)| !x.holder(self, *h) || x.given.contains(h)).map(|h| h.0)).collect();
            x.kept.extend(more);
            if x.kept.len() == n { break; }
        }
        loop {
            let n = x.shown.len();
            let more: Vec<Spot> = x.to.iter().filter(|(s, _)| !own_param(self, *s) || x.shown.contains(s)).map(|t| t.1).collect();
            x.shown.extend(more);
            if x.shown.len() == n { break; }
        }
    }

    /// Does some `yield` stand in a `try` that notices the end of the generator?
    fn waits_in_try(&self, b: &[TS], base: u32, exit: u32) -> bool {
        let mut hit = false;
        deep(b, &mut |_| {}, &mut |s| if let SX::Try { body, handlers, orelse, finally } = &s.k {
            let catches = handlers.iter().any(|h| h.types.is_empty() || h.types.iter().any(|t| self.adt(*t).is_some_and(|a| a.0 == base || a.0 == exit)));
            hit = hit || (catches || !finally.is_empty()) && yields(body) || !finally.is_empty() && (yields(orelse) || handlers.iter().any(|h| yields(&h.body)));
        });
        hit
    }

    /// `enumerate(rows())` as a value: a hidden variable gets rows(), and the generator of enumerate gets the variable. Without the variable everybody sees that
    /// this generator is the only one that knows it.
    fn join_sources(&mut self, i: InstId) {
        let mut b = std::mem::take(&mut self.insts[i as usize].body);
        let once: HashSet<LocalId> = (0..b.locals.len() as LocalId).filter(|l| { let x = &b.locals[*l as usize]; x.name.starts_with('$') && x.store == Store::Plain && holds(self, x.ty) && mentions(&b.stmts, *l) == 2 }).collect();
        if !once.is_empty() {
            each_block(&mut b.stmts, &mut |e| if let TX::Block(s, r) = &mut e.k {
                let (TX::Call(_, v) | TX::CallItem(_, _, v)) = &mut r.k else { return };
                // the last one first: what follows it among the arguments is evaluated before it from now on
                let mut end = v.len();
                while let Some(TS { k: SX::Set(TE { k: TX::Local(l), .. }, _), .. }) = s.last() {
                    let Some(k) = v[..end].iter().rposition(|x| !settled(x) || matches!(x.k, TX::Local(m) if m == *l)).filter(|k| matches!(v[*k].k, TX::Local(m) if m == *l) && once.contains(l)) else { break };
                    let Some(TS { k: SX::Set(_, made), .. }) = s.pop() else { unreachable!() };
                    v[k] = made;
                    end = k;
                }
                if s.is_empty() {
                    let r = std::mem::replace(&mut **r, te(TX::None, UNIT, e.sp));
                    *e = r;
                }
            });
        }
        // a, b = rows(), rows() goes through hidden variables, too: the values can go straight into a and b when nothing happens in between
        let quiet = |e: &TE| sure(e) || matches!(&e.k, TX::Call(f, v) if self.insts[*f as usize].is_gen && v.iter().all(sure));
        if !once.is_empty() {
            each_list(&mut b.stmts, &mut |b, _| for m in 1..b.len() {
                let SX::Set(TE { k: to, .. }, TE { k: TX::Local(l), .. }) = &b[m].k else { continue };
                if !once.contains(l) { continue; }
                let same = |e: &TX| matches!((e, to), (TX::Local(x), TX::Local(y)) if x == y) || matches!((e, to), (TX::Global { id: x, .. }, TX::Global { id: y, .. }) if x == y);
                let from = |s: &TS| matches!(&s.k, SX::Set(TE { k: TX::Local(x), .. }, _) if x == l);
                let mut n = m;
                while n > 0 && !from(&b[n - 1]) && matches!(&b[n - 1].k, SX::Set(TE { k: TX::Local(_) | TX::Global { .. }, .. }, v) if quiet(v)) {
                    let mut hit = false;
                    deep(std::slice::from_ref(&b[n - 1]), &mut |e| hit |= same(&e.k), &mut |_| {});
                    if hit { break; }
                    n -= 1;
                }
                if n == 0 || !from(&b[n - 1]) || !matches!(to, TX::Local(_) | TX::Global { .. }) { continue; }
                let SX::Set(p, _) = std::mem::replace(&mut b[m].k, SX::Block(vec![])) else { unreachable!() };
                let SX::Set(q, _) = &mut b[n - 1].k else { unreachable!() };
                *q = p;
            });
        }
        self.insts[i as usize].body = b;
    }

    /// Marks the loops of `yield from` in a program whose generators have nothing to do when they are closed.
    fn pass_on(&mut self, i: InstId) {
        if !self.insts[i as usize].is_gen { return; }
        let mut b = std::mem::take(&mut self.insts[i as usize].body);
        let locals = &mut b.locals;
        each_list(&mut b.stmts, &mut |b, _| {
            let mut n = 0;
            while n < b.len() {
                let sp = b[n].sp;
                if let SX::For(src, body, _) = &mut b[n].k {
                    if is_from(locals, src) {
                        if let Some(s) = pass_on(src, body, locals, None, sp) {
                            b.insert(n, s);
                            n += 1;
                        }
                    }
                }
                n += 1;
            }
        });
        self.insts[i as usize].body = b;
    }

    fn close_in(&mut self, x: &mut Closing, i: InstId, b: &mut Body, ends: &HashSet<Spot>, main: Option<InstId>) -> Res<()> {
        let mut locals = std::mem::take(&mut b.locals);
        let r = (|| {
            // variables of the program: `own` holds what the variable holds until it is closed
            let mut mine: Vec<LocalId> = ends.iter().filter_map(|s| if let Spot::L(j, l) = s { (*j == i).then_some(*l) } else { None }).collect();
            mine.sort();
            let (hidden, named): (Vec<LocalId>, Vec<LocalId>) = mine.into_iter().partition(|l| locals[*l as usize].name.starts_with('$') && !x.held.iter().any(|h| h.0 == Spot::L(i, *l)));
            let mut own: Vec<(LocalId, LocalId)> = vec![];
            if !self.inits.contains(&i) {
                for l in &named {
                    let (ty, sp) = (self.t.opt(locals[*l as usize].ty), locals[*l as usize].sp);
                    own.push((*l, x.local(&mut locals, ty, sp)));
                }
            }
            x.calls(self, &mut b.stmts, &mut locals)?;
            let mut open: HashMap<LocalId, usize> = hidden.iter().map(|l| (*l, mentions(&b.stmts, *l))).collect();
            let mut r = Ok(());
            each_list(&mut b.stmts, &mut |b, v| if r.is_ok() {
                r = x.loops(self, b, &mut locals).and_then(|_| x.hidden(self, b, v, &mut locals, &mut open));
            });
            r?;
            let globals: HashSet<u32> = ends.iter().filter_map(|s| if let Spot::G(g) = s { Some(*g) } else { None }).collect();
            if !own.is_empty() || !globals.is_empty() {
                let mut old = Renewed { own: own.iter().map(|o| (Spot::L(i, o.0), o.1)).collect(), ..Renewed::default() };
                // `it = rows()` and `jt = parse(it)` in a loop: the old `it` is used until `jt` has its new value
                let mut mine: Vec<Spot> = own.iter().map(|o| Spot::L(i, o.0)).chain(globals.iter().map(|g| Spot::G(*g))).collect();
                mine.sort();
                for a in mine {
                    let by: HashSet<Spot> = x.held.iter().filter(|h| h.0 == a).map(|h| h.1).collect();
                    let here = |s: &Spot| x.sets.get(s).is_some_and(|x| x.2 == Some(i));
                    match by.iter().next().filter(|h| by.len() == 1 && here(h) && here(&a) && !x.held.iter().any(|p| p.0 == **h)) {
                        Some(h) => {
                            let (ty, sp) = match a { Spot::L(_, l) => (locals[l as usize].ty, locals[l as usize].sp), Spot::G(g) => (self.globals[g as usize].ty, self.globals[g as usize].span) };
                            let ty = self.t.opt(ty);
                            let l = x.local(&mut locals, ty, sp);
                            old.last.insert(a, l);
                            old.behind.entry(*h).or_default().push(l);
                        }
                        None if by.is_empty() => {}
                        None => drop(old.lost.insert(a)),
                    }
                }
                let mut r = Ok(());
                each_list(&mut b.stmts, &mut |b, _| if r.is_ok() { r = self.renewed(x, b, i, &old, &globals, &mut locals) });
                r?;
            }
            // a generator that holds another one goes first
            let held = x.held.clone();
            let holds = |a: Spot, b: Spot| held.iter().any(|h| *h == (a, b));
            if !own.is_empty() {
                let mut order: Vec<(LocalId, LocalId)> = vec![];
                for o in &own {
                    let at = order.iter().position(|p| holds(Spot::L(i, p.0), Spot::L(i, o.0))).unwrap_or(order.len());
                    order.insert(at, *o);
                }
                let sp = self.insts[i as usize].def.span;
                let finally = order.iter().map(|(_, o)| x.drop(self, te(TX::Local(*o), locals[*o as usize].ty, sp))).collect::<Res<Vec<_>>>()?;
                b.stmts = vec![TS { k: SX::Try { body: std::mem::take(&mut b.stmts), handlers: vec![], orelse: vec![], finally }, sp }];
            }
            if main == Some(i) && !self.testing {
                let mut order: Vec<u32> = vec![];
                let mut all: Vec<u32> = globals.into_iter().collect();
                all.sort();
                for g in all {
                    let at = order.iter().position(|p| holds(Spot::G(*p), Spot::G(g))).unwrap_or(order.len());
                    order.insert(at, g);
                }
                for g in order {
                    // it may have no value: then it is a null pointer, like None
                    let (ty, sp) = (self.globals[g as usize].ty, self.globals[g as usize].span);
                    let opt = self.t.opt(ty);
                    let l = x.local(&mut locals, opt, sp);
                    let me = te(TX::Global { id: g, checked: false }, ty, sp);
                    b.stmts.push(TS { k: SX::Set(te(TX::Local(l), opt, sp), if self.t.sh(ty) == self.t.sh(opt) { me } else { te(TX::Some(bx(me)), opt, sp) }), sp });
                    b.stmts.push(x.drop(self, te(TX::Local(l), opt, sp))?);
                }
            }
            Ok(())
        })();
        b.locals = locals;
        r
    }
    /// `it = rows()` once more, `del it`: the old generator is closed when the variable has its new value.
    fn renewed(&mut self, x: &mut Closing, b: &mut Vec<TS>, i: InstId, old: &Renewed, globals: &HashSet<u32>, locals: &mut Vec<Local>) -> Res<()> {
        let mut n = 0;
        while n < b.len() {
            let sp = b[n].sp;
            let set = |p: &TE, v: TE| TS { k: SX::Set(p.clone(), v), sp };
            let some = |c: &mut Checker, v: TE| { let opt = c.t.opt(v.ty); if c.t.sh(opt) == c.t.sh(v.ty) { v } else { te(TX::Some(bx(v)), opt, sp) } };
            let var = |locals: &[Local], l: LocalId| te(TX::Local(l), locals[l as usize].ty, sp);
            let (mut front, mut back) = (vec![], vec![]);
            match &mut b[n].k {
                SX::Set(p, v) => if let Some(at) = spot(self, i, p) {
                    let (last, held) = (old.last.get(&at).copied(), old.last.contains_key(&at) || old.lost.contains(&at));
                    if let Some(o) = old.own.get(&at) {
                        let me = var(locals, *o);
                        match last {
                            Some(l) => back.push(set(&var(locals, l), me.clone())),
                            None if held => {}
                            None => back.push(x.drop(self, me.clone())?),
                        }
                        back.push(set(&me, some(self, p.clone())));
                    } else if matches!(at, Spot::G(g) if globals.contains(&g)) {
                        let now = TE { k: if let TX::Global { id, .. } = p.k { TX::Global { id, checked: false } } else { unreachable!() }, ..p.clone() };
                        let now = some(self, now);
                        if let Some(l) = last {
                            front.push(set(&var(locals, l), now));
                        } else if !held {
                            // the value first: it may use the old generator
                            let (new, me) = (x.local(locals, p.ty, sp), x.local(locals, now.ty, sp));
                            let (new, me) = (var(locals, new), var(locals, me));
                            front.push(set(&new, std::mem::replace(v, new.clone())));
                            front.push(set(&me, now));
                            back.push(x.drop(self, me)?);
                        }
                    }
                    for l in old.behind.get(&at).into_iter().flatten() {
                        back.push(x.drop(self, var(locals, *l))?);
                    }
                },
                SX::Expr(TE { k: TX::Op("name.del", v), .. }) => match spot(self, i, &v[0]) {
                    Some(at) if old.own.contains_key(&at) => back.push(x.drop(self, var(locals, old.own[&at]))?),
                    Some(Spot::G(g)) if globals.contains(&g) => {
                        let v = some(self, v[0].clone());
                        let me = x.local(locals, v.ty, sp);
                        let me = var(locals, me);
                        front.push(set(&me, v));
                        back.push(x.drop(self, me)?);
                    }
                    _ => {}
                },
                _ => {}
            }
            let (f, k) = (front.len(), back.len());
            b.splice(n + 1..n + 1, back);
            b.splice(n..n, front);
            n += f + k + 1;
        }
        Ok(())
    }
}
