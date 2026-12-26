//! `StopIteration` that leaves a generator becomes a `RuntimeError`, as in Python: otherwise `next()` of an empty iterator inside of a generator would look
//! like the end of the generator to whoever catches it. The runtime does that when it throws (cy_throw): it knows how many generators are at work, and how
//! many were when the handler was set up. Only generators count that such an exception can reach; this file finds them. The others cost nothing.
//!
//! A generator expression that is used where it is written, `sum(f(x) for x in xs)`, becomes a loop without a generator. Its parts that may call something
//! are marked with the operation "generator.part", which counts as a generator at work; here the mark goes away where no StopIteration can come.
use super::constants::{each_block, each_statement};
use super::*;

/// What one function does
#[derive(Default)]
struct Node {
    raises: bool,
    /// It may pass on any exception that it has caught.
    again: bool,
    calls: Vec<InstId>,
    /// It calls a function value.
    any: bool,
}
impl Node {
    fn see(&mut self, c: &Checker, e: &TE) {
        match &e.k {
            TX::Op("next", _) => self.raises = true,
            TX::Call(i, _) | TX::CallItem(i, ..) | TX::New(Some(i), ..) => self.calls.push(*i),
            TX::CallVirt(v, _) => self.calls.extend(c.virts[*v as usize].impls.iter().map(|x| x.1)),
            TX::CallFn(..) => self.any = true,
            _ => {}
        }
    }
}

pub fn find(c: &mut Checker) {
    let stop = c.prelude_class("StopIteration");
    // an exception in a variable: of this class, or of one above it
    let above: Vec<u32> = ["StopIteration", "Exception", "BaseException"].iter().map(|n| c.prelude_class(n)).collect();
    let mut values: HashSet<InstId> = HashSet::new();
    let (mut nodes, mut marks) = (vec![], false);
    for i in 0..c.insts.len() {
        let mut body = std::mem::take(&mut c.insts[i].body.stmts);
        let mut n = Node::default();
        each_block(&mut body, &mut |e| {
            n.see(c, e);
            match &e.k {
                TX::ItemFn(_, i) => _ = values.insert(*i),
                TX::Op("generator.part", _) => marks = true,
                _ => {}
            }
        });
        let class = |t: Ty| c.adt(t).map(|a| a.0);
        each_statement(&mut body, &mut |s| match &s.k {
            SX::Raise(Some(e)) if class(e.ty) == Some(stop) => n.raises = true,
            SX::Raise(Some(e)) => n.again |= !matches!(e.k, TX::New(..)) && class(e.ty).is_some_and(|c| above.contains(&c)),
            SX::Raise(None) => n.again = true,
            _ => {}
        });
        c.insts[i].body.stmts = body;
        nodes.push(n);
    }
    let mut hit: Vec<bool> = nodes.iter().map(|n| n.raises).collect();
    // a call of a generator only makes it, and what leaves it later is no StopIteration any more
    let some = hit.contains(&true);
    if some {
        nodes.iter().zip(&mut hit).for_each(|(n, h)| *h |= n.again);
    }
    let passes = |c: &Checker, hit: &[bool], n: &Node| {
        let one = |i: &InstId| hit[*i as usize] && !c.insts[*i as usize].is_gen;
        n.raises || n.any && values.iter().any(one) || n.calls.iter().any(one)
    };
    loop {
        let more: Vec<usize> = (0..nodes.len()).filter(|k| some && !hit[*k] && passes(c, &hit, &nodes[*k])).collect();
        if more.is_empty() {
            break;
        }
        more.into_iter().for_each(|k| hit[k] = true);
    }
    if marks {
        for i in 0..c.insts.len() {
            let mut body = std::mem::take(&mut c.insts[i].body.stmts);
            each_block(&mut body, &mut |e| if let TX::Op("generator.part", v) = &mut e.k {
                let mut n = Node::default();
                let mut part = vec![TS { sp: e.sp, k: SX::Expr(v.pop().unwrap()) }];
                each_block(&mut part, &mut |x| n.see(c, x));
                let Some(TS { k: SX::Expr(x), .. }) = part.pop() else { unreachable!() };
                if passes(c, &hit, &n) {
                    v.push(x);
                } else {
                    *e = x;
                }
            });
            c.insts[i].body.stmts = body;
        }
    }
    c.stops = (0..hit.len() as InstId).filter(|i| hit[*i as usize] && c.insts[*i as usize].is_gen).collect();
}

impl Checker {
    /// The element, or a condition, of a generator expression that is written out as a loop
    pub fn part(&self, fx: &Fx, e: &Expr) -> Expr {
        let mark = |n: &str, e: &Expr| mk_expr(EK::Call(Box::new(name_expr(n, e.span)), vec![Arg { name: None, star: false, value: e.clone() }]), e.span);
        match &e.kind {
            EK::Call(f, a) if matches!(&f.kind, EK::Name(n) if n == "__plain") => a[0].value.clone(), // it stood in a list
            _ if self.may_stop(fx, e) => mark("__part", e),
            _ => e.clone(),
        }
    }
    /// `sep.join(f(x) for x in xs)`: all elements are needed before anything else happens, so a list comprehension makes them, without a generator.
    /// What it calls keeps the mark of a generator at work.
    pub fn made_at_once(&self, fx: &Fx, e: &Expr) -> Option<Expr> {
        let EK::Comp { kind: CompKind::Gen, elt, val, clauses, parallel } = &e.kind else { return None };
        let mut clauses = clauses.clone();
        for (i, c) in clauses.iter_mut().enumerate() {
            if i > 0 {
                c.iter = self.part(fx, &c.iter);
            }
            c.ifs.iter_mut().for_each(|x| *x = self.part(fx, x));
        }
        Some(mk_expr(EK::Comp { kind: CompKind::List, elt: Box::new(self.part(fx, elt)), val: val.clone(), clauses, parallel: *parallel }, e.span))
    }
    /// `[f(x) for x in xs]` that is treated like a generator is none
    pub fn no_part(&self, fx: &Fx, e: &mut Expr) {
        if self.may_stop(fx, e) {
            let x = e.clone();
            *e = mk_expr(EK::Call(Box::new(name_expr("__plain", x.span)), vec![Arg { name: None, star: false, value: x.clone() }]), x.span);
        }
    }
    /// Is something called that may raise StopIteration: `next(it)`, or anything that is not built in?
    fn may_stop(&self, fx: &Fx, e: &Expr) -> bool {
        let mut hit = match &e.kind {
            EK::Call(f, _) if matches!(&f.kind, EK::Name(n) if n == "__plain") => return false,
            EK::Call(f, a) => match &f.kind {
                EK::Name(n) if fx.names.contains_key(n) || self.lookup(fx.module, n).is_some() => true,
                EK::Name(n) => plain_name(n) == "next" && a.len() == 1,
                _ => true,
            },
            _ => false,
        };
        syntax::each_expr(e, &mut |x| hit = hit || self.may_stop(fx, x));
        hit
    }
}
