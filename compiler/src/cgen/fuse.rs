//! Several passes over the same tree in one go. `root.animate(t); root.update(m); n += root.total()` walks three times through objects that
//! lie all over the memory; most of the time goes into waiting for them. When it makes no difference, every node gets its share of all passes
//! while it is at hand. It makes no difference when
//! * each pass does something with the fields of a node itself and then calls itself for the elements of one list of the node, the same in all;
//! * the objects form a tree: such lists belong to one object each (`sites::headers`), and every object that is put into one was made for it,
//!   so that no node is met twice;
//! * no pass writes a field that an earlier one still needs after it has gone on to the children;
//! * only the last pass can fail, and it changes nothing. Its share then only notes that something is wrong, and it runs once more by itself.
use super::exprs::const_val;
use super::*;
use crate::ast::{BinOp, CmpOp, FuncDef};
use crate::check::Inst;
use std::rc::Rc;

/// The fields of the node that a piece of code uses
#[derive(Default, Clone)]
struct Uses {
    reads: HashSet<u32>,
    writes: HashSet<u32>,
    raises: bool,
}
#[derive(Clone)]
struct Pass {
    inst: InstId,
    locals: Vec<Local>,
    params: Vec<LocalId>,
    ret: Ty,
    /// Class and field of the list of children, and the expression for it
    list: (Ty, u32),
    src: LoopSrc,
    sp: Span,
    pre: Vec<TS>,
    /// Arguments for a child, the variable for the result, and what happens to it
    args: Vec<TE>,
    result: Option<LocalId>,
    after: Vec<TS>,
    post: Vec<TS>,
    /// What the node's own share does before the children, for a child, and after them
    uses: [Uses; 3],
    /// Parameters that a child gets with a small constant added, like depth + 1: they cannot overflow when they start below 2**62,
    /// because no tree is that deep.
    steps: Vec<LocalId>,
}
/// Constants up to this are small.
const STEP: i128 = 1 << 20;

fn local(l: LocalId, ty: Ty, sp: Span) -> TE {
    TE { k: TX::Local(l), ty, sp }
}
fn has_loop(e: &TE) -> bool {
    let r = std::cell::Cell::new(false);
    stmts::walk_expr(e, &mut |x| r.set(r.get() || has_loop(x)), &mut |b| stmts::deep(b, &mut |_| {}, &mut |s| r.set(r.get() || matches!(s.k, SX::For(..) | SX::While(..)))));
    r.get()
}
fn sets(s: &TS, l: LocalId) -> bool {
    match &s.k {
        SX::Set(p, _) | SX::Aug(p, ..) => matches!(p.k, TX::Local(m) if m == l),
        SX::If(_, a, b) => a.iter().chain(b).any(|s| sets(s, l)),
        _ => false,
    }
}
/// Gives the variables of an expression or statement their numbers in the new function.
fn renumber_expr(e: &mut TE, f: &dyn Fn(LocalId) -> LocalId) {
    match &mut e.k {
        TX::Local(l) => *l = f(*l),
        TX::Num(a) | TX::Neg(a) | TX::Inv(a) | TX::Not(a) | TX::Truthy(a) | TX::Field(a, ..) | TX::TupleGet(a, _) => renumber_expr(a, f),
        TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::And(a, b) | TX::Or(a, b) => {
            renumber_expr(a, f);
            renumber_expr(b, f);
        }
        TX::Cond(a, b, c) => [a, b, c].into_iter().for_each(|x| renumber_expr(x, f)),
        TX::Tuple(v) | TX::Op(_, v) | TX::Call(_, v) => v.iter_mut().for_each(|x| renumber_expr(x, f)),
        TX::New(_, v, d) => {
            v.iter_mut().for_each(|x| renumber_expr(x, f));
            d.iter_mut().for_each(|x| renumber_expr(&mut x.1, f));
        }
        _ => {}
    }
}
fn renumber(b: &mut [TS], f: &dyn Fn(LocalId) -> LocalId) {
    for s in b {
        match &mut s.k {
            SX::Expr(e) | SX::Return(Some(e)) => renumber_expr(e, f),
            SX::Set(p, v) | SX::Aug(p, _, v) => {
                renumber_expr(p, f);
                renumber_expr(v, f);
            }
            SX::If(c, a, b) => {
                renumber_expr(c, f);
                renumber(a, f);
                renumber(b, f);
            }
            _ => {}
        }
    }
}

/// -2**62 <= e <= 2**62
fn small(e: &TE) -> TE {
    let (ty, sp) = (e.ty, e.sp);
    let int = |v: i128| Box::new(TE { k: TX::Int(v), ty, sp });
    let cmp = |op: CmpOp, v: i128| Box::new(TE { k: TX::Cmp(op, Box::new(e.clone()), int(v)), ty: BOOL, sp });
    TE { k: TX::And(cmp(CmpOp::Ge, -(1 << 62)), cmp(CmpOp::Le, 1 << 62)), ty: BOOL, sp }
}

type Made = HashMap<Vec<InstId>, Option<(InstId, Vec<usize>)>>;

impl Gen<'_> {
    /// Joins passes in all functions. Returns whether anything changed.
    pub fn fuse_passes(&mut self) -> bool {
        if !self.sites.on || self.c.uses_threads {
            return false;
        }
        let mut made = Made::new();
        for i in self.known_functions() {
            let mut body = std::mem::take(&mut self.c.insts[i as usize].body);
            self.fuse_block(&mut body.stmts, &mut body.locals, &mut made);
            self.c.insts[i as usize].body = body;
        }
        made.values().any(|m| m.is_some())
    }

    /// `x.f(...)`, `n += x.f(...)` or `n = x.f(...)`: the variable x, the function and its arguments
    fn pass_call(&self, s: &TS) -> Option<(LocalId, InstId, Vec<TE>)> {
        let c = match &s.k {
            SX::Expr(e) => e,
            SX::Set(p, v) | SX::Aug(p, _, v) if matches!(p.k, TX::Local(_)) => match (&v.k, &s.k) {
                (TX::Bin(BinOp::Add, a, b), SX::Set(..)) if matches!((&a.k, &p.k), (TX::Local(x), TX::Local(y)) if x == y) => b,
                _ => v,
            },
            _ => return None,
        };
        let TX::Call(i, v) = &c.k else { return None };
        let TX::Local(x) = v.first()?.k else { return None };
        if self.class_kind(v[0].ty) != Some(ClassKind::Class) {
            return None;
        }
        // arguments that no pass can change
        let mut u = Uses::default();
        if !v[1..].iter().all(|a| self.own_expr(a, None, &mut u)) || u.raises || matches!(&s.k, SX::Set(p, _) | SX::Aug(p, ..) if matches!(p.k, TX::Local(l) if l == x)) {
            return None;
        }
        Some((x, self.canon_of(*i), v[1..].to_vec()))
    }

    fn fuse_block(&mut self, b: &mut Vec<TS>, locals: &mut Vec<Local>, made: &mut Made) {
        for s in b.iter_mut() {
            match &mut s.k {
                SX::If(_, x, y) | SX::While(_, x, y) | SX::For(_, x, y) => {
                    self.fuse_block(x, locals, made);
                    self.fuse_block(y, locals, made);
                }
                SX::Block(x) => self.fuse_block(x, locals, made),
                _ => {}
            }
        }
        let mut at = 0;
        while at + 1 < b.len() {
            let mut run = vec![];
            for s in &b[at..] {
                match self.pass_call(s) {
                    Some(p) if run.first().is_none_or(|q: &(LocalId, InstId, Vec<TE>)| q.0 == p.0) && locals[p.0 as usize].store == Store::Plain => run.push(p),
                    _ => break,
                }
                // a result is for the last one
                if !matches!(s.k, SX::Expr(_)) {
                    break;
                }
            }
            while run.len() > 1 {
                let key: Vec<InstId> = run.iter().map(|r| r.1).collect();
                let f = match made.get(&key) {
                    Some(f) => f.clone(),
                    None => {
                        let f = self.fuse(&key);
                        made.insert(key, f.clone());
                        f
                    }
                };
                if let Some((f, steps)) = f {
                    let mut new = self.fused_call(&b[at + run.len() - 1], f, &run, locals);
                    // numbers that grow from level to level have to start small enough
                    let starts: Vec<TE> = run.iter().flat_map(|r| r.2.iter().cloned()).collect();
                    let small = steps.iter().filter(|k| const_val(&starts[**k]).is_none_or(|v| v.abs() > 1 << 62)).map(|k| small(&starts[*k])).reduce(|a, b| {
                        let sp = a.sp;
                        TE { k: TX::And(Box::new(a), Box::new(b)), ty: BOOL, sp }
                    });
                    let old: Vec<TS> = b.splice(at..at + run.len(), []).collect();
                    if let Some(c) = small {
                        let sp = c.sp;
                        new = vec![TS { k: SX::If(c, new, old), sp }];
                    }
                    b.splice(at..at, new);
                    break;
                }
                run.pop();
            }
            at += 1;
        }
    }

    /// The statements that take the place of the calls; `last` is the last one.
    fn fused_call(&mut self, last: &TS, f: InstId, run: &[(LocalId, InstId, Vec<TE>)], locals: &mut Vec<Local>) -> Vec<TS> {
        let (sp, ret) = (last.sp, self.c.insts[f as usize].ret);
        let me = self.c.insts[f as usize].params[0];
        let first = local(run[0].0, me, sp);
        let mut args = vec![first.clone()];
        args.extend(run.iter().flat_map(|r| r.2.iter().cloned()));
        let call = TE { k: TX::Call(f, args), ty: ret, sp };
        let set = |k: SX| TS { k, sp };
        let old = match &last.k {
            SX::Expr(_) => return vec![set(SX::Expr(call))],
            SX::Set(_, v) | SX::Aug(_, _, v) => match &v.k {
                TX::Bin(_, _, b) if matches!(b.k, TX::Call(..)) => (**b).clone(),
                _ => v.clone(),
            },
            _ => unreachable!("a pass with a result"),
        };
        let t = locals.len() as LocalId;
        locals.push(Local { name: "result".into(), ty: ret, store: Store::Plain, sp, bits: 64, nonneg: false, writes: 2, flag: false });
        let result = local(t, ret, sp);
        let mut end = last.clone();
        match &mut end.k {
            SX::Set(_, v) | SX::Aug(_, _, v) => match &mut v.k {
                TX::Bin(_, _, b) if matches!(b.k, TX::Call(..)) => **b = result.clone(),
                _ => *v = result.clone(),
            },
            _ => {}
        }
        let mut out = vec![set(SX::Set(result.clone(), call))];
        if self.quiet.contains(&f) {
            out.push(set(SX::If(TE { k: TX::Op("fuse.failed", vec![]), ty: BOOL, sp }, vec![set(SX::Set(result, old))], vec![])));
        }
        out.push(end);
        out
    }

    /// One function for the share of a node in all these passes, and which of its arguments (without the node) grow from level to level
    fn fuse(&mut self, all: &[InstId]) -> Option<(InstId, Vec<usize>)> {
        let mut ps: Vec<Pass> = vec![];
        for i in all {
            ps.push(self.take_apart(*i)?);
        }
        let (last, n) = (ps.last()?.clone(), ps.len());
        if ps.iter().any(|p| p.list != last.list || p.locals[0].ty != last.locals[0].ty) || !self.is_tree(last.list.0, last.list.1) {
            return None;
        }
        for (k, p) in ps.iter().enumerate() {
            let [pre, args, post] = &p.uses;
            let writes = !pre.writes.is_empty() || !post.writes.is_empty();
            if (pre.raises || post.raises || args.raises) && (writes || k + 1 < n) || k + 1 < n && (p.result.is_some() || !p.after.is_empty() || !p.post.is_empty()) {
                return None;
            }
            // the children of this pass come after the node's own share of all later ones
            for q in &ps[k + 1..] {
                if q.uses[0].writes.iter().any(|f| args.reads.contains(f)) {
                    return None;
                }
            }
        }
        let id = self.c.insts.len() as InstId;
        let (mut steps, mut before) = (vec![], 0);
        for p in &ps {
            steps.extend(p.steps.iter().map(|l| before + p.params[1..].iter().position(|x| x == l).unwrap()));
            before += p.params.len() - 1;
        }
        let (mut locals, mut params, mut stmts) = (vec![last.locals[0].clone()], vec![0], vec![]);
        let (mut args, mut tail, child) = (vec![], vec![], ps[0].src.vars[0] + 1);
        for p in &ps {
            // variable l of the pass; its own object and its child are the same for all
            let base = locals.len() as LocalId;
            let (kid, l0) = (p.src.vars[0], |l: LocalId| l + base);
            let f = move |l: LocalId| if l == 0 { 0 } else if l == kid { child } else { l0(l) };
            locals.extend(p.locals.iter().cloned());
            params.extend(p.params[1..].iter().map(|l| f(*l)));
            let (mut pre, mut a, mut after, mut post) = (p.pre.clone(), p.args.clone(), p.after.clone(), p.post.clone());
            renumber(&mut pre, &f);
            a.iter_mut().for_each(|x| renumber_expr(x, &f));
            renumber(&mut after, &f);
            renumber(&mut post, &f);
            stmts.extend(pre);
            args.extend(a);
            tail = vec![(p.result.map(f), after, post)];
        }
        let (result, after, post) = tail.pop()?;
        let (sp, me) = (last.sp, last.locals[0].ty);
        let mut v = vec![local(child, locals[child as usize].ty, sp)];
        v.extend(args);
        let call = TE { k: TX::Call(id, v), ty: last.ret, sp };
        let mut body = vec![TS { k: match result { Some(r) => SX::Set(local(r, last.ret, sp), call), None => SX::Expr(call) }, sp }];
        body.extend(after);
        stmts.push(TS { k: SX::For(vec![LoopSrc { kind: Src::List, e: last.src.e.clone(), vars: vec![child] }], body, vec![]), sp });
        stmts.extend(post);
        let x = &self.c.insts[last.inst as usize];
        let name = all.iter().map(|i| self.c.insts[*i as usize].name.clone()).collect::<Vec<_>>().join(" + ");
        let def = FuncDef { name: name.clone(), decorators: vec![], ..(*x.def).clone() };
        let ps: Vec<Ty> = params.iter().map(|l: &LocalId| locals[*l as usize].ty).collect();
        debug_assert!(ps[0] == me);
        self.c.insts.push(Inst {
            def: Rc::new(def), module: x.module, self_ty: None, item: None, tparams: HashMap::new(), params: ps, ret: last.ret, done: true, body: Body { locals, params, stmts },
            is_gen: false, name, ret_used: false, from: None, raises: false, known: vec![], asked: vec![], blind: false, seen_as: String::new(),
        });
        if last.uses.iter().any(|u| u.raises) {
            self.quiet.insert(id);
        }
        let b = &self.c.insts[id as usize].body;
        let large: Vec<LocalId> = b.params[1..].iter().copied().filter(|l| self.value_size(b.locals[*l as usize].ty) > 16 && !b.stmts.iter().any(|s| sets(s, *l))).collect();
        self.by_ref.extend(large.into_iter().map(|l| (id, l)));
        Some((id, steps))
    }

    /// Takes a function apart: the node's own share, the loop over its children, the rest.
    fn take_apart(&mut self, i: InstId) -> Option<Pass> {
        let x = &self.c.insts[i as usize];
        if x.is_gen || x.item.is_some() || x.body.params.first() != Some(&0) || self.class_kind(x.body.locals[0].ty) != Some(ClassKind::Class) || stmts::has_try(&x.body.stmts)
            || x.body.locals.iter().any(|l| l.store != Store::Plain || l.flag) {
            return None;
        }
        let (mut locals, params, ret, body) = (x.body.locals.clone(), x.body.params.clone(), x.ret, x.body.stmts.clone());
        let mut flat = vec![];
        for s in body {
            self.flatten(s, &mut flat, &mut locals)?;
        }
        let at = flat.iter().position(|s| matches!(s.k, SX::For(..)))?;
        let mut post = flat.split_off(at);
        let TS { k: SX::For(mut srcs, mut body, orelse), sp } = post.remove(0) else { return None };
        if srcs.len() != 1 || !orelse.is_empty() || srcs[0].kind != Src::List || srcs[0].vars.len() != 1 || srcs[0].vars[0] == u32::MAX || body.is_empty() {
            return None;
        }
        let src = srcs.pop()?;
        let TX::Field(b, k, _) = &src.e[0].k else { return None };
        if !matches!(b.k, TX::Local(0)) {
            return None;
        }
        let list = (self.field_owner(b.ty, *k)?, *k);
        // the call for a child comes first in the loop
        let kid = src.vars[0];
        let call = |e: &TE| match &e.k {
            TX::Call(j, v) if self.canon_of(*j) == i && matches!(v[0].k, TX::Local(l) if l == kid) => Some(v[1..].to_vec()),
            _ => None,
        };
        let head = body.remove(0);
        let mut first = vec![];
        let (args, result) = match &head.k {
            SX::Expr(e) => (call(e)?, None),
            SX::Set(TE { k: TX::Local(r), .. }, v) if call(v).is_some() => (call(v)?, Some(*r)),
            SX::Set(p, TE { k: TX::Bin(..), .. }) | SX::Aug(p, ..) => {
                // n += child.f(): the result gets a variable of its own
                let mut s = head.clone();
                let v = match &mut s.k {
                    SX::Aug(_, _, v) => v,
                    SX::Set(_, TE { k: TX::Bin(BinOp::Add, a, v), .. }) if matches!((&a.k, &p.k), (TX::Local(x), TX::Local(y)) if x == y) => &mut **v,
                    _ => return None,
                };
                let a = call(v)?;
                let r = locals.len() as LocalId;
                locals.push(Local { name: "part".into(), ty: v.ty, store: Store::Plain, sp, bits: 64, nonneg: false, writes: 2, flag: false });
                *v = local(r, v.ty, sp);
                first.push(s);
                (a, Some(r))
            }
            _ => return None,
        };
        first.extend(body);
        let mut steps = vec![];
        let args: Vec<TE> = args.into_iter().enumerate().map(|(k, a)| match a.k {
            TX::Bin(op @ (BinOp::Add | BinOp::Sub), x, y) if self.c.t.sh(a.ty) == INT && matches!(x.k, TX::Local(l) if params.get(k + 1) == Some(&l)) && const_val(&y).is_some_and(|v| v.abs() <= STEP) => {
                steps.push(params[k + 1]);
                TE { k: TX::Bin(if op == BinOp::Add { BinOp::WAdd } else { BinOp::WSub }, x, y), ty: a.ty, sp: a.sp }
            }
            k => TE { k, ty: a.ty, sp: a.sp },
        }).collect();
        // such a parameter must not change on the way
        if steps.iter().any(|l| flat.iter().any(|s| sets(s, *l))) {
            return None;
        }
        let mut uses = [Uses::default(), Uses::default(), Uses::default()];
        let own = flat.iter().all(|s| self.own_stmt(s, Some(list.1), &mut uses[0], false))
            && args.iter().all(|e| self.own_expr(e, Some(list.1), &mut uses[1]))
            && first.iter().all(|s| self.own_stmt(s, Some(list.1), &mut uses[2], false))
            && post.iter().enumerate().all(|(k, s)| self.own_stmt(s, Some(list.1), &mut uses[2], k + 1 == post.len()));
        if !own || !uses[1].writes.is_empty() || uses[2].reads.iter().any(|_| true) || !uses[2].writes.is_empty() {
            return None;
        }
        Some(Pass { inst: i, locals, params, ret, list, src, sp, pre: flat, args, result, after: first, post, uses, steps })
    }

    /// Brings a loop that is hidden in an expression, like `return a + sum(k.f() for k in self.kids)`, to the top.
    fn flatten(&mut self, s: TS, out: &mut Vec<TS>, locals: &mut Vec<Local>) -> Option<()> {
        let sp = s.sp;
        let k = match s.k {
            SX::Block(b) => {
                for s in b {
                    self.flatten(s, out, locals)?;
                }
                return Some(());
            }
            SX::Return(Some(e)) if has_loop(&e) => SX::Return(Some(self.lift(e, out, locals)?)),
            SX::Set(p, e) if has_loop(&e) && matches!(p.k, TX::Local(_)) => SX::Set(p, self.lift(e, out, locals)?),
            SX::Return(None) => return Some(()),
            k => k,
        };
        out.push(TS { k, sp });
        Some(())
    }
    fn lift(&mut self, e: TE, out: &mut Vec<TS>, locals: &mut Vec<Local>) -> Option<TE> {
        let (ty, sp) = (e.ty, e.sp);
        let k = match e.k {
            TX::Block(b, r) => {
                for s in b {
                    self.flatten(s, out, locals)?;
                }
                return Some(*r);
            }
            TX::Num(x) => TX::Num(Box::new(self.lift(*x, out, locals)?)),
            TX::Bin(op, a, b) if has_loop(&a) && !has_loop(&b) => TX::Bin(op, Box::new(self.lift(*a, out, locals)?), b),
            TX::Bin(op, a, b) if !has_loop(&a) => {
                // the left side is computed before the loop
                let l = locals.len() as LocalId;
                locals.push(Local { name: "left".into(), ty: a.ty, store: Store::Plain, sp, bits: 64, nonneg: false, writes: 2, flag: false });
                let a2 = local(l, a.ty, a.sp);
                out.push(TS { k: SX::Set(a2.clone(), *a), sp });
                TX::Bin(op, Box::new(a2), Box::new(self.lift(*b, out, locals)?))
            }
            _ => return None,
        };
        Some(TE { k, ty, sp })
    }

    /// Does the statement only compute with variables and with fields of the node, apart from the list of its children?
    fn own_stmt(&self, s: &TS, list: Option<u32>, u: &mut Uses, end: bool) -> bool {
        match &s.k {
            SX::Expr(e) => self.own_expr(e, list, u),
            SX::Set(p, v) => self.own_expr(v, list, u) && self.own_place(p, list, u),
            SX::Aug(p, op, v) => {
                u.raises |= !self.c.t.is_float(p.ty);
                (self.c.t.is_float(p.ty) || self.c.t.sh(p.ty) == INT) && matches!(op, BinOp::Add | BinOp::Sub | BinOp::Mul) && self.own_expr(v, list, u) && self.own_expr(p, list, u) && self.own_place(p, list, u)
            }
            SX::If(c, a, b) => self.own_expr(c, list, u) && a.iter().chain(b).all(|s| self.own_stmt(s, list, u, false)),
            SX::Return(Some(e)) if end => self.own_expr(e, list, u),
            _ => false,
        }
    }
    fn own_place(&self, p: &TE, list: Option<u32>, u: &mut Uses) -> bool {
        match &p.k {
            TX::Local(l) => *l != 0 && self.plain_value(p.ty),
            TX::Field(b, k, _) => {
                if matches!(b.k, TX::Local(0)) && !self.is_struct(b.ty) {
                    u.writes.insert(*k);
                    return list != Some(*k) && self.steady_field(b.ty, *k);
                }
                self.is_struct(b.ty) && self.own_place(b, list, u)
            }
            _ => false,
        }
    }
    /// Numbers and structs of them: values without references
    fn plain_value(&self, t: Ty) -> bool {
        match self.c.t.k(t) {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool => true,
            TyK::Adt(..) if self.class_kind(t) == Some(ClassKind::Struct) => self.c.class_map.get(&self.c.t.sh(t)).is_some_and(|c| self.c.class_insts[*c].fields.iter().all(|f| !f.late && self.plain_value(f.ty))),
            _ => false,
        }
    }
    /// Bytes of a plain value, about
    fn value_size(&self, t: Ty) -> u32 {
        match self.c.t.k(t) {
            TyK::Int(k) => k.bits() / 8,
            TyK::F32 => 4,
            TyK::Bool => 1,
            TyK::Adt(..) => self.c.class_map.get(&self.c.t.sh(t)).map_or(0, |c| self.c.class_insts[*c].fields.iter().map(|f| self.value_size(f.ty)).sum()),
            _ => 8,
        }
    }
    /// Arguments that are passed as addresses, as C text with $ for the value: the field of a node itself, which stays as it is while its
    /// children are visited, or a copy
    pub fn by_ref_args(&mut self, i: InstId, v: &[TE]) -> HashMap<usize, String> {
        let i = self.canon_of(i);
        if self.by_ref.is_empty() || !self.by_ref.iter().any(|r| r.0 == i) {
            return HashMap::new();
        }
        let params = self.c.insts[i as usize].body.params.clone();
        let mut out = HashMap::new();
        for (k, l) in params.iter().enumerate() {
            if !self.by_ref.contains(&(i, *l)) {
                continue;
            }
            let own = self.f.inst == i && matches!(&v[k].k, TX::Field(b, ..) if matches!(b.k, TX::Local(0)));
            let own = own || self.f.inst == i && matches!(v[k].k, TX::Local(m) if m == *l);
            let r = if own { format!("&{}", self.place(&v[k])) } else { format!("({}[1]){{ $ }}", self.cty(v[k].ty)) };
            out.insert(k, r);
        }
        out
    }
    /// A field of a plain value that every object has
    fn steady_field(&self, class: Ty, k: u32) -> bool {
        self.c.class_map.get(&self.c.t.sh(class)).is_some_and(|c| {
            let f = &self.c.class_insts[*c].fields[k as usize];
            !f.late && self.plain_value(f.ty)
        })
    }
    /// The same for an expression. `list` None: no fields of objects at all, only values.
    fn own_expr(&self, e: &TE, list: Option<u32>, u: &mut Uses) -> bool {
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) => true,
            TX::Local(l) => *l != 0 && self.plain_value(e.ty) || *l == 0 && self.is_struct(e.ty) || list.is_none() && self.plain_value(e.ty),
            // no pass writes to a global variable
            TX::Global { checked: false, .. } => self.plain_value(e.ty),
            TX::Field(b, k, _) => {
                if matches!(b.k, TX::Local(0)) && !self.is_struct(b.ty) {
                    u.reads.insert(*k);
                    return list.is_some_and(|l| l != *k) && self.steady_field(b.ty, *k);
                }
                self.is_struct(b.ty) && self.own_expr(b, list, u)
            }
            TX::Num(x) => {
                let ok = match (self.c.t.k(x.ty), self.c.t.k(e.ty)) {
                    (TyK::F64 | TyK::F32, TyK::Int(IntK::I64)) => {
                        u.raises = true;
                        true
                    }
                    (TyK::Int(a), TyK::Int(b)) => a == b || *b == IntK::I64 && *a != IntK::U64,
                    (TyK::Bool, _) | (TyK::Int(_) | TyK::F64 | TyK::F32, TyK::F64 | TyK::F32) => true,
                    _ => false,
                };
                ok && self.own_expr(x, list, u)
            }
            TX::Bin(op, a, b) => {
                let ok = match self.c.t.k(e.ty) {
                    TyK::F64 | TyK::F32 => matches!(op, BinOp::Add | BinOp::Sub | BinOp::Mul) || *op == BinOp::Div && matches!(b.k, TX::Float(x) if x != 0.0),
                    TyK::Int(IntK::I64) => match op {
                        BinOp::Add | BinOp::Sub | BinOp::Mul => {
                            u.raises = true;
                            true
                        }
                        BinOp::Mod | BinOp::FloorDiv => const_val(b).is_some_and(|v| v > 0),
                        BinOp::And | BinOp::Or | BinOp::Xor | BinOp::WAdd | BinOp::WSub | BinOp::WMul => true,
                        BinOp::Shr => const_val(b).is_some_and(|v| (0..64).contains(&v)),
                        _ => false,
                    },
                    TyK::Int(_) => matches!(op, BinOp::And | BinOp::Or | BinOp::Xor | BinOp::WAdd | BinOp::WSub | BinOp::WMul),
                    TyK::Bool => matches!(op, BinOp::And | BinOp::Or | BinOp::Xor),
                    _ => false,
                };
                ok && self.own_expr(a, list, u) && self.own_expr(b, list, u)
            }
            TX::Cmp(_, a, b) => self.c.t.is_num(a.ty) && self.c.t.is_num(b.ty) && self.own_expr(a, list, u) && self.own_expr(b, list, u),
            TX::And(a, b) | TX::Or(a, b) => self.own_expr(a, list, u) && self.own_expr(b, list, u),
            TX::Not(a) | TX::Truthy(a) => self.plain_value(a.ty) && self.own_expr(a, list, u),
            TX::Neg(a) => self.c.t.is_float(a.ty) && self.own_expr(a, list, u),
            TX::Cond(a, b, c) => self.own_expr(a, list, u) && self.own_expr(b, list, u) && self.own_expr(c, list, u),
            TX::New(None, v, d) => self.plain_value(e.ty) && d.is_empty() && v.iter().all(|x| self.own_expr(x, list, u)),
            // operators of structs and other functions that only compute
            TX::Call(i, v) => self.plain_value(e.ty) && self.only_computes(self.canon_of(*i), 0) && v.iter().all(|x| self.own_expr(x, list, u)),
            _ => false,
        }
    }
    /// A function of plain values that cannot fail and changes nothing, not even the struct it is a method of
    fn only_computes(&self, i: InstId, depth: u32) -> bool {
        let x = &self.c.insts[i as usize];
        if depth > 8 || x.is_gen || x.item.is_some() || x.body.locals.iter().any(|l| l.store != Store::Plain || l.flag || !self.plain_value(l.ty)) {
            return false;
        }
        fn expr(g: &Gen, e: &TE, depth: u32) -> bool {
            let mut ok = match &e.k {
                TX::Call(i, _) => g.only_computes(g.canon_of(*i), depth + 1),
                TX::Field(b, ..) => g.is_struct(b.ty),
                TX::Local(_) | TX::Int(_) | TX::Float(_) | TX::Bool(_) => true,
                _ => {
                    // one step of the rules above
                    let mut u = Uses::default();
                    let leaf = |e: &TE| TE { k: TX::Global { id: 0, checked: false }, ty: e.ty, sp: e.sp };
                    let k = match &e.k {
                        TX::Num(a) => TX::Num(Box::new(leaf(a))),
                        TX::Bin(op, a, b) => TX::Bin(*op, Box::new(leaf(a)), if matches!(b.k, TX::Int(_) | TX::Float(_)) { b.clone() } else { Box::new(leaf(b)) }),
                        TX::Cmp(op, a, b) => TX::Cmp(*op, Box::new(leaf(a)), Box::new(leaf(b))),
                        TX::And(a, b) => TX::And(Box::new(leaf(a)), Box::new(leaf(b))),
                        TX::Or(a, b) => TX::Or(Box::new(leaf(a)), Box::new(leaf(b))),
                        TX::Not(a) => TX::Not(Box::new(leaf(a))),
                        TX::Truthy(a) => TX::Truthy(Box::new(leaf(a))),
                        TX::Neg(a) => TX::Neg(Box::new(leaf(a))),
                        TX::Cond(a, b, c) => TX::Cond(Box::new(leaf(a)), Box::new(leaf(b)), Box::new(leaf(c))),
                        TX::New(None, v, d) if d.is_empty() => TX::New(None, v.iter().map(leaf).collect(), vec![]),
                        _ => return false,
                    };
                    g.own_expr(&TE { k, ty: e.ty, sp: e.sp }, None, &mut u) && !u.raises
                }
            };
            stmts::walk_expr(e, &mut |x| ok = ok && expr(g, x, depth), &mut |_| {});
            ok
        }
        fn block(g: &Gen, b: &[TS], me: bool, depth: u32) -> bool {
            b.iter().all(|s| match &s.k {
                SX::Return(Some(e)) => expr(g, e, depth),
                SX::Set(p, v) => {
                    let mut p = p;
                    while let TX::Field(b, ..) = &p.k {
                        p = b;
                    }
                    matches!(p.k, TX::Local(l) if l != 0 || !me) && expr(g, v, depth)
                }
                SX::If(c, x, y) => expr(g, c, depth) && block(g, x, me, depth) && block(g, y, me, depth),
                SX::Block(x) => block(g, x, me, depth),
                _ => false,
            })
        }
        block(self, &x.body.stmts, x.self_ty.is_some(), depth)
    }
}
