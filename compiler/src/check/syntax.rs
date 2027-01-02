//! Purely syntactic questions about function bodies.
use crate::ast::*;
use std::collections::{HashMap, HashSet};

/// Calls `f` for every direct sub-expression.
pub fn each_expr<'a>(e: &'a Expr, f: &mut dyn FnMut(&'a Expr)) {
    match &e.kind {
        EK::List(v) | EK::Tuple(v) | EK::Set(v) => v.iter().for_each(f),
        EK::Dict(v) => v.iter().for_each(|(a, b)| {
            f(a);
            f(b);
        }),
        EK::Comp { elt, val, clauses, .. } => {
            for c in clauses {
                f(&c.iter);
                f(&c.target);
                c.ifs.iter().for_each(&mut *f);
            }
            f(elt);
            if let Some(v) = val {
                f(v);
            }
        }
        EK::Un(_, a) | EK::Not(a) | EK::Attr(a, _) | EK::SafeAttr(a, _) | EK::Unwrap(a) | EK::Walrus(_, a) | EK::Spawn(a) | EK::Star(a) | EK::Paren(a) => f(a),
        EK::Bin(_, a, b) | EK::And(a, b) | EK::Or(a, b) | EK::Index(a, b) | EK::Coalesce(a, b) => {
            f(a);
            f(b);
        }
        EK::Cmp(a, v) => {
            f(a);
            v.iter().for_each(|(_, x)| f(x));
        }
        EK::Call(c, args) => {
            f(c);
            args.iter().for_each(|a| f(&a.value));
        }
        EK::Slice(a, x, y, z) => {
            f(a);
            [x, y, z].into_iter().flatten().for_each(|p| f(p));
        }
        EK::Cond(a, b, c) => {
            f(a);
            f(b);
            f(c);
        }
        EK::FStr(p) => each_fpart(p, f),
        _ => {}
    }
}
/// Calls `f` for every direct sub-expression that belongs to the same scope.
pub fn each_expr_mut(e: &mut Expr, f: &mut dyn FnMut(&mut Expr)) {
    match &mut e.kind {
        EK::List(v) | EK::Tuple(v) | EK::Set(v) => v.iter_mut().for_each(f),
        EK::Dict(v) => v.iter_mut().for_each(|(a, b)| {
            f(a);
            f(b);
        }),
        EK::Un(_, a) | EK::Not(a) | EK::Attr(a, _) | EK::SafeAttr(a, _) | EK::Unwrap(a) | EK::Walrus(_, a) | EK::Spawn(a) | EK::Star(a) | EK::Paren(a) => f(a),
        EK::Bin(_, a, b) | EK::And(a, b) | EK::Or(a, b) | EK::Index(a, b) | EK::Coalesce(a, b) => {
            f(a);
            f(b);
        }
        EK::Cmp(a, v) => {
            f(a);
            v.iter_mut().for_each(|(_, x)| f(x));
        }
        EK::Call(c, args) => {
            f(c);
            args.iter_mut().for_each(|a| f(&mut a.value));
        }
        EK::Slice(a, x, y, z) => {
            f(a);
            [x, y, z].into_iter().flatten().for_each(|p| f(p));
        }
        EK::Cond(a, b, c) => {
            f(a);
            f(b);
            f(c);
        }
        EK::FStr(p) => each_fpart_mut(p, f),
        _ => {}
    }
}
fn each_fpart_mut(p: &mut [FPart], f: &mut dyn FnMut(&mut Expr)) {
    for x in p {
        if let FPart::Expr { e, spec, .. } = x {
            f(e);
            each_fpart_mut(spec, f);
        }
    }
}
fn each_fpart<'a>(p: &'a [FPart], f: &mut dyn FnMut(&'a Expr)) {
    for x in p {
        if let FPart::Expr { e, spec, .. } = x {
            f(e);
            each_fpart(spec, f);
        }
    }
}

/// Direct expressions and nested statement lists of a statement (not entering nested functions).
pub fn each_part<'a>(s: &'a Stmt, fe: &mut dyn FnMut(&'a Expr), fs: &mut dyn FnMut(&'a [Stmt])) {
    match &s.kind {
        SK::Expr(e) | SK::YieldFrom(e) => fe(e),
        SK::Assign(t, v) => {
            fe(v);
            t.iter().for_each(fe);
        }
        SK::AnnAssign(t, _, v) => {
            if let Some(v) = v {
                fe(v);
            }
            fe(t);
        }
        SK::AugAssign(t, _, v) => {
            fe(t);
            fe(v);
        }
        SK::If(c, a, b) | SK::While(c, a, b) => {
            fe(c);
            fs(a);
            fs(b);
        }
        SK::For { target, iter, body, orelse, .. } => {
            fe(iter);
            fe(target);
            fs(body);
            fs(orelse);
        }
        SK::Return(Some(e)) | SK::Raise(Some(e)) | SK::Yield(Some(e)) => fe(e),
        SK::Try { body, handlers, orelse, finally } => {
            fs(body);
            handlers.iter().for_each(|h| fs(&h.body));
            fs(orelse);
            fs(finally);
        }
        SK::With(items, b) => {
            for (e, t) in items {
                fe(e);
                if let Some(t) = t {
                    fe(t);
                }
            }
            fs(b);
        }
        SK::Match(e, cases) => {
            fe(e);
            for c in cases {
                if let Some(g) = &c.guard {
                    fe(g);
                }
                fs(&c.body);
            }
        }
        SK::Assert(a, b) => {
            fe(a);
            if let Some(b) = b {
                fe(b);
            }
        }
        SK::Del(v) => v.iter().for_each(fe),
        _ => {}
    }
}

fn target_names(t: &Expr, out: &mut dyn FnMut(&str)) {
    match &t.kind {
        EK::Name(n) => out(n),
        EK::Tuple(v) | EK::List(v) => v.iter().for_each(|x| target_names(x, out)),
        EK::Star(x) => target_names(x, out),
        _ => {}
    }
}
pub fn pat_names(p: &Pat, out: &mut dyn FnMut(&str)) {
    match &p.kind {
        PK::Name(n) => out(n),
        PK::As(p, n) => {
            out(n);
            pat_names(p, out);
        }
        PK::Ctor { args, .. } => args.iter().for_each(|(_, p)| pat_names(p, out)),
        PK::Tuple(v) | PK::Or(v) => v.iter().for_each(|p| pat_names(p, out)),
        PK::List(v, star) => {
            v.iter().for_each(|p| pat_names(p, out));
            if let Some((_, Some(n))) = star {
                out(n);
            }
        }
        _ => {}
    }
}

/// Names that `:=` sets anywhere in these statements
pub fn walruses_in(body: &[Stmt], out: &mut dyn FnMut(&str)) {
    for s in body {
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |e| walruses(e, out), &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| walruses_in(b, out));
    }
}
/// Names that these statements delete: `del x`, and the x of `except E as x`
pub fn deletes(body: &[Stmt], out: &mut dyn FnMut(&str)) {
    for s in body {
        match &s.kind {
            SK::Del(v) => v.iter().for_each(|t| target_names(t, out)),
            SK::Try { handlers, .. } => handlers.iter().filter_map(|h| h.name.as_ref()).for_each(|n| out(n)),
            _ => {}
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |_| {}, &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| deletes(b, out));
    }
}
/// Global variables that functions in these statements delete
pub fn globals_deleted(body: &[Stmt], out: &mut HashSet<String>) {
    for s in body {
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |_| {}, &mut |b| subs.push(b));
        let mut defs: Vec<&[Stmt]> = vec![];
        match &s.kind {
            SK::Def(f) | SK::Test(_, f) => defs.extend(f.body.as_deref()),
            SK::Class(c) => defs.extend(c.methods.iter().filter_map(|m| m.body.as_deref())),
            _ => {}
        }
        for d in &defs {
            let mine = global_names(d);
            if !mine.is_empty() {
                deletes(d, &mut |n| if mine.contains(n) { out.insert(n.to_string()); });
            }
        }
        subs.into_iter().chain(defs).for_each(|b| globals_deleted(b, out));
    }
}
/// Names that functions in these statements declare with `global`
pub fn globals_of_functions(body: &[Stmt], out: &mut dyn FnMut(&str)) {
    for s in body {
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |_| {}, &mut |b| subs.push(b));
        match &s.kind {
            SK::Global(v) => v.iter().for_each(|n| out(n)),
            SK::Def(f) | SK::Test(_, f) => subs.extend(f.body.as_deref()),
            SK::Class(c) => subs.extend(c.methods.iter().filter_map(|m| m.body.as_deref())),
            _ => {}
        }
        subs.into_iter().for_each(|b| globals_of_functions(b, out));
    }
}

pub fn walruses(e: &Expr, out: &mut dyn FnMut(&str)) {
    if let EK::Walrus(n, _) = &e.kind {
        out(n);
    }
    each_expr(e, &mut |x| walruses(x, out));
}

/// Reports each binding occurrence of a name in this function body (nested functions excluded).
pub fn bindings(body: &[Stmt], out: &mut dyn FnMut(&str)) {
    for s in body {
        match &s.kind {
            SK::Assign(ts, _) => ts.iter().for_each(|t| target_names(t, out)),
            SK::AnnAssign(t, _, Some(_)) | SK::AugAssign(t, _, _) | SK::For { target: t, .. } => target_names(t, out),
            SK::With(items, _) => items.iter().for_each(|(_, t)| {
                if let Some(t) = t {
                    target_names(t, out)
                }
            }),
            SK::Try { handlers, .. } => handlers.iter().for_each(|h| {
                if let Some(n) = &h.name {
                    out(n)
                }
            }),
            SK::Match(_, cases) => cases.iter().for_each(|c| pat_names(&c.pat, out)),
            SK::Def(f) => out(&f.name),
            SK::Del(v) => v.iter().for_each(|t| target_names(t, out)),
            _ => {}
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |e| walruses(e, out), &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| bindings(b, out));
    }
}

/// Names and `.attribute`s that a loop or try body may change.
pub fn changed(body: &[Stmt], out: &mut HashSet<String>) {
    bindings(body, &mut |n| {
        out.insert(n.to_string());
    });
    fn attrs(t: &Expr, out: &mut HashSet<String>) {
        match &t.kind {
            EK::Attr(_, n) => {
                out.insert(format!(".{n}"));
            }
            EK::Tuple(v) | EK::List(v) => v.iter().for_each(|x| attrs(x, out)),
            EK::Star(x) => attrs(x, out),
            _ => {}
        }
    }
    for s in body {
        match &s.kind {
            SK::Assign(ts, _) => ts.iter().for_each(|t| attrs(t, out)),
            SK::AnnAssign(t, _, _) | SK::AugAssign(t, _, _) => attrs(t, out),
            _ => {}
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |_| {}, &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| changed(b, out));
    }
}

fn defs_in<'a>(e: &'a Expr, out: &mut Vec<&'a FuncDef>) {
    if let EK::Lambda(f) = &e.kind {
        out.push(f);
    }
    each_expr(e, &mut |x| defs_in(x, out));
}
fn nested_defs<'a>(body: &'a [Stmt], out: &mut Vec<&'a FuncDef>) {
    for s in body {
        if let SK::Def(f) = &s.kind {
            out.push(f);
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        let mut es: Vec<&Expr> = vec![];
        each_part(s, &mut |e| es.push(e), &mut |b| subs.push(b));
        es.into_iter().for_each(|e| defs_in(e, out));
        subs.into_iter().for_each(|b| nested_defs(b, out));
    }
}

/// A generator expression runs when it is iterated, not where it is written: like a closure, it reads the variables of the function
/// then (except in the first iterable, which is evaluated at once). Reports the names that such expressions in `e` read, leaving out
/// those that a call consumes on the spot, as in `sum(x * k for x in xs)`.
fn lazy_reads(e: &Expr, out: &mut dyn FnMut(&str)) {
    if let EK::Call(f, args) = &e.kind {
        let eager = match &f.kind {
            EK::Name(n) => matches!(n.as_str(), "sum" | "any" | "all" | "min" | "max" | "sorted" | "list" | "set" | "tuple" | "frozenset" | "dict"),
            EK::Attr(_, m) => matches!(m.as_str(), "join" | "extend" | "update"),
            _ => false,
        };
        if eager {
            lazy_reads(f, out);
            for a in args {
                match &a.value.kind {
                    EK::Comp { kind: CompKind::Gen, .. } => {
                        // a `:=` inside still assigns the variable of the function
                        walruses(&a.value, out);
                        each_expr(&a.value, &mut |x| lazy_reads(x, out));
                    }
                    _ => lazy_reads(&a.value, out),
                }
            }
            return;
        }
    }
    if let EK::Comp { kind: CompKind::Gen, elt, clauses, .. } = &e.kind {
        let mut inner = HashSet::new();
        let part = |x: &Expr, inner: &mut HashSet<String>| {
            expr_names(x, inner);
            walruses(x, &mut |n| {
                inner.insert(n.to_string());
            });
        };
        part(elt, &mut inner);
        for (k, c) in clauses.iter().enumerate() {
            if k > 0 {
                part(&c.iter, &mut inner);
            }
            c.ifs.iter().for_each(|i| part(i, &mut inner));
        }
        for c in clauses {
            target_names(&c.target, &mut |n| {
                inner.remove(n);
            });
        }
        inner.iter().for_each(|n| out(n));
    }
    each_expr(e, &mut |x| lazy_reads(x, out));
}
fn lazy_reads_in(body: &[Stmt], out: &mut dyn FnMut(&str)) {
    for s in body {
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |e| lazy_reads(e, out), &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| lazy_reads_in(b, out));
    }
}

fn expr_names(e: &Expr, out: &mut HashSet<String>) {
    if let EK::Comp { clauses, .. } = &e.kind {
        let mut inner = HashSet::new();
        each_expr(e, &mut |x| expr_names(x, &mut inner));
        for c in clauses {
            target_names(&c.target, &mut |n| {
                inner.remove(n);
            });
        }
        // the first iterable is evaluated outside
        expr_names(&clauses[0].iter, &mut inner);
        out.extend(inner);
        return;
    }
    match &e.kind {
        EK::Name(n) => {
            out.insert(n.clone());
        }
        EK::Lambda(f) => out.extend(free_names(f)),
        _ => {}
    }
    each_expr(e, &mut |x| expr_names(x, out));
}
fn stmt_names(body: &[Stmt], out: &mut HashSet<String>) {
    for s in body {
        match &s.kind {
            SK::Def(f) => out.extend(free_names(f)),
            SK::Nonlocal(v) => out.extend(v.iter().cloned()),
            _ => {}
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |e| expr_names(e, out), &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| stmt_names(b, out));
    }
}

/// Names a function uses but does not bind itself.
pub fn free_names(f: &FuncDef) -> HashSet<String> {
    let mut used = HashSet::new();
    let body = f.body.as_deref().unwrap_or(&[]);
    stmt_names(body, &mut used);
    let nl = nonlocal_names(body);
    let mut bound = HashSet::new();
    bindings(body, &mut |n| {
        if !nl.contains(n) {
            bound.insert(n.to_string());
        }
    });
    for p in &f.params {
        used.remove(&p.name);
    }
    used.retain(|n| !bound.contains(n));
    used
}

fn decls(body: &[Stmt], global: bool, out: &mut HashSet<String>) {
    for s in body {
        match &s.kind {
            SK::Global(v) if global => out.extend(v.iter().cloned()),
            SK::Nonlocal(v) if !global => out.extend(v.iter().cloned()),
            _ => {}
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |_| {}, &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| decls(b, global, out));
    }
}
pub fn nonlocal_names(body: &[Stmt]) -> HashSet<String> {
    let mut s = HashSet::new();
    decls(body, false, &mut s);
    s
}
/// Is there a `global n` in one of the functions?
pub fn declares_global(body: &[Stmt], n: &str) -> bool {
    body.iter().any(|s| {
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |_| {}, &mut |b| subs.push(b));
        match &s.kind {
            SK::Global(v) => return v.iter().any(|x| x == n),
            SK::Def(f) | SK::Test(_, f) => subs.extend(f.body.as_deref()),
            SK::Class(c) => subs.extend(c.methods.iter().filter_map(|m| m.body.as_deref())),
            _ => {}
        }
        subs.into_iter().any(|b| declares_global(b, n))
    })
}
pub fn global_names(body: &[Stmt]) -> HashSet<String> {
    let mut s = HashSet::new();
    decls(body, true, &mut s);
    s
}

/// Variables that closures share and that may change after a closure has captured them: they must live in a heap cell. A closure keeps the
/// value of every other variable.
pub struct Cells {
    pub names: HashSet<String>,
    /// Those that one loop both assigns and captures: closures of earlier rounds see the new value.
    pub looped: HashSet<String>,
    /// All names that some loop assigns: they may have no value after it.
    pub in_loops: HashSet<String>,
    /// Names that nested functions assign
    pub rebound: HashSet<String>,
}
pub fn cell_names(body: &[Stmt]) -> Cells {
    let mut defs = vec![];
    nested_defs(body, &mut defs);
    let mut captured = HashSet::new();
    let mut rebound = HashSet::new();
    fn deep_nonlocals(f: &FuncDef, out: &mut HashSet<String>) {
        let b = f.body.as_deref().unwrap_or(&[]);
        out.extend(nonlocal_names(b));
        let mut d = vec![];
        nested_defs(b, &mut d);
        d.into_iter().for_each(|x| deep_nonlocals(x, out));
    }
    for d in defs {
        captured.extend(captures(d));
        deep_nonlocals(d, &mut rebound);
    }
    lazy_reads_in(body, &mut |n| {
        captured.insert(n.to_string());
    });
    let mut order = Order::default();
    order.block(body);
    comp_captures(body, &mut |n| {
        rebound.insert(n.to_string());
    });
    // Names this function itself borrowed from its parent are already cells there.
    let own_nl = nonlocal_names(body);
    let names = captured.into_iter().filter(|n| !own_nl.contains(n) && (rebound.contains(n) || order.late.contains(n) || order.looped.contains(n))).collect();
    Cells { names, looped: order.looped, in_loops: order.in_loops, rebound }
}

/// Variables of the enclosing function that a nested function uses; it finds itself without one.
fn captures(f: &FuncDef) -> HashSet<String> {
    let mut names = free_names(f);
    if !f.is_lambda {
        names.remove(&f.name);
    }
    names
}

/// Walks through a function in the order in which its statements run.
#[derive(Default)]
struct Order {
    /// Captured by a closure that may exist by now.
    captured: HashSet<String>,
    /// Bound after such a closure was made.
    late: HashSet<String>,
    looped: HashSet<String>,
    in_loops: HashSet<String>,
}
impl Order {
    fn bind(&mut self, n: &str) {
        if self.captured.contains(n) {
            self.late.insert(n.to_string());
        }
    }
    fn expr(&mut self, e: &Expr) {
        let mut defs = vec![];
        defs_in(e, &mut defs);
        self.captured.extend(defs.into_iter().flat_map(captures));
        let mut lazy = vec![];
        lazy_reads(e, &mut |n| lazy.push(n.to_string()));
        self.captured.extend(lazy);
        walruses(e, &mut |n| self.bind(n));
    }
    /// Statements that may run again and again: every binding comes after every capture.
    fn repeated(&mut self, target: Option<&Expr>, test: Option<&Expr>, body: &[Stmt]) {
        let mut defs = vec![];
        nested_defs(body, &mut defs);
        test.into_iter().for_each(|e| defs_in(e, &mut defs));
        let mut inside: HashSet<String> = defs.into_iter().flat_map(captures).collect();
        let mut lazy = |n: &str| {
            inside.insert(n.to_string());
        };
        lazy_reads_in(body, &mut lazy);
        test.into_iter().for_each(|e| lazy_reads(e, &mut lazy));
        let mut bound = HashSet::new();
        let mut add = |n: &str| {
            bound.insert(n.to_string());
        };
        bindings(body, &mut add);
        test.into_iter().for_each(|e| walruses(e, &mut add));
        target.into_iter().for_each(|e| target_names(e, &mut add));
        self.looped.extend(bound.intersection(&inside).cloned());
        self.in_loops.extend(bound);
    }
    fn block(&mut self, body: &[Stmt]) {
        for s in body {
            match &s.kind {
                SK::Def(f) => {
                    self.bind(&f.name);
                    self.captured.extend(captures(f));
                }
                SK::For { target, iter, body, orelse, .. } => {
                    self.expr(iter);
                    self.repeated(Some(target), None, body);
                    target_names(target, &mut |n| self.bind(n));
                    self.block(body);
                    self.block(orelse);
                }
                SK::While(c, body, orelse) => {
                    self.repeated(None, Some(c), body);
                    self.expr(c);
                    self.block(body);
                    self.block(orelse);
                }
                SK::If(c, a, b) => {
                    self.expr(c);
                    let before = self.captured.clone();
                    self.block(a);
                    let after = std::mem::replace(&mut self.captured, before);
                    self.block(b);
                    self.captured.extend(after);
                }
                SK::With(items, body) => {
                    for (e, t) in items {
                        self.expr(e);
                        t.iter().for_each(|t| target_names(t, &mut |n| self.bind(n)));
                    }
                    self.block(body);
                }
                SK::Try { body, handlers, orelse, finally } => {
                    self.block(body);
                    for h in handlers {
                        h.name.iter().for_each(|n| self.bind(n));
                        self.block(&h.body);
                    }
                    self.block(orelse);
                    self.block(finally);
                }
                SK::Match(e, cases) => {
                    self.expr(e);
                    for c in cases {
                        pat_names(&c.pat, &mut |n| self.bind(n));
                        c.guard.iter().for_each(|g| self.expr(g));
                        self.block(&c.body);
                    }
                }
                _ => {
                    let mut es: Vec<&Expr> = vec![];
                    each_part(s, &mut |e| es.push(e), &mut |_| {});
                    es.into_iter().for_each(|e| self.expr(e));
                    match &s.kind {
                        SK::Assign(ts, _) => ts.iter().for_each(|t| target_names(t, &mut |n| self.bind(n))),
                        SK::AnnAssign(t, _, Some(_)) | SK::AugAssign(t, _, _) => target_names(t, &mut |n| self.bind(n)),
                        SK::Del(ts) => ts.iter().for_each(|t| target_names(t, &mut |n| self.bind(n))),
                        _ => {}
                    }
                }
            }
        }
    }
}

/// Cells needed by module-level code: only comprehension variables, everything else is global.
pub fn comp_cells(body: &[Stmt]) -> HashSet<String> {
    let mut s = HashSet::new();
    comp_captures(body, &mut |n| {
        s.insert(n.to_string());
    });
    s
}

/// Captured names whose value may be changed in place (`s.x = 1`, `s.move()`): structs among them need a shared cell.
pub fn touched_names(body: &[Stmt]) -> HashSet<String> {
    fn root(e: &Expr) -> Option<&str> {
        match &e.kind {
            EK::Name(n) => Some(n),
            EK::Attr(b, _) | EK::Index(b, _) | EK::Slice(b, ..) | EK::Unwrap(b) => root(b),
            _ => None,
        }
    }
    fn target(t: &Expr, out: &mut HashSet<String>) {
        match &t.kind {
            EK::Attr(b, _) | EK::Index(b, _) => out.extend(root(b).map(str::to_string)),
            EK::Tuple(v) | EK::List(v) => v.iter().for_each(|x| target(x, out)),
            _ => {}
        }
    }
    fn ex(e: &Expr, out: &mut HashSet<String>) {
        match &e.kind {
            EK::Call(f, _) => {
                if let EK::Attr(b, _) = &f.kind {
                    out.extend(root(b).map(str::to_string));
                }
            }
            EK::Lambda(f) => st(f.body.as_deref().unwrap_or(&[]), out),
            _ => {}
        }
        each_expr(e, &mut |x| ex(x, out));
    }
    fn st(body: &[Stmt], out: &mut HashSet<String>) {
        for s in body {
            match &s.kind {
                SK::Assign(ts, _) => ts.iter().for_each(|t| target(t, out)),
                SK::AnnAssign(t, ..) | SK::AugAssign(t, ..) => target(t, out),
                SK::Def(f) => st(f.body.as_deref().unwrap_or(&[]), out),
                _ => {}
            }
            let mut subs: Vec<&[Stmt]> = vec![];
            let mut es: Vec<&Expr> = vec![];
            each_part(s, &mut |e| es.push(e), &mut |b| subs.push(b));
            es.into_iter().for_each(|e| ex(e, out));
            subs.into_iter().for_each(|b| st(b, out));
        }
    }
    let mut changed = HashSet::new();
    st(body, &mut changed);
    let mut defs = vec![];
    nested_defs(body, &mut defs);
    let mut captured: HashSet<String> = defs.into_iter().flat_map(free_names).collect();
    // a generator expression runs later as well
    lazy_reads_in(body, &mut |n| {
        captured.insert(n.to_string());
    });
    changed.retain(|n| captured.contains(n));
    changed
}

/// Comprehension variables used by a lambda inside the comprehension.
fn comp_captures(body: &[Stmt], out: &mut dyn FnMut(&str)) {
    fn ex(e: &Expr, out: &mut dyn FnMut(&str)) {
        if let EK::Comp { elt, val, clauses, .. } = &e.kind {
            let mut lambdas = HashSet::new();
            fn inner(e: &Expr, out: &mut HashSet<String>) {
                if let EK::Lambda(f) = &e.kind {
                    out.extend(free_names(f));
                }
                if let EK::Comp { kind: CompKind::Gen, .. } = &e.kind {
                    lazy_reads(e, &mut |n| {
                        out.insert(n.to_string());
                    });
                }
                each_expr(e, &mut |x| inner(x, out));
            }
            inner(elt, &mut lambdas);
            if let Some(v) = val {
                inner(v, &mut lambdas);
            }
            clauses.iter().for_each(|c| {
                c.ifs.iter().for_each(|i| inner(i, &mut lambdas));
                target_names(&c.target, &mut |n| {
                    if lambdas.contains(n) {
                        out(n)
                    }
                });
            });
        }
        each_expr(e, &mut |x| ex(x, out));
    }
    for s in body {
        let mut subs: Vec<&[Stmt]> = vec![];
        let mut es: Vec<&Expr> = vec![];
        each_part(s, &mut |e| es.push(e), &mut |b| subs.push(b));
        es.into_iter().for_each(|e| ex(e, out));
        subs.into_iter().for_each(|b| comp_captures(b, out));
    }
}

/// (returns a value somewhere, also returns None somewhere)
pub fn return_shape(body: &[Stmt]) -> (bool, bool) {
    let (mut val, mut none) = (false, false);
    for s in body {
        match &s.kind {
            SK::Return(Some(e)) if !matches!(e.kind, EK::None) => val = true,
            SK::Return(_) => none = true,
            _ => {}
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        each_part(s, &mut |_| {}, &mut |b| subs.push(b));
        for b in subs {
            let (v, n) = return_shape(b);
            val |= v;
            none |= n;
        }
    }
    (val, none)
}

/// Can this body certainly reach its end? A call at the end may be one that never returns.
pub fn falls_off(body: &[Stmt]) -> bool {
    let Some(s) = body.last() else { return true };
    match &s.kind {
        SK::Return(_) | SK::Raise(_) | SK::Expr(_) | SK::Match(..) | SK::Try { .. } | SK::With(..) | SK::Assert(..) | SK::Break | SK::Continue => false,
        SK::If(_, a, b) => b.is_empty() || falls_off(a) || falls_off(b),
        SK::While(c, ..) => !matches!(c.kind, EK::Bool(true) | EK::Int(1)),
        SK::For { orelse, .. } => falls_off(orelse),
        _ => true,
    }
}

pub fn mentions_call(s: &Stmt, name: &str) -> bool {
    fn ex(e: &Expr, name: &str) -> bool {
        if let EK::Call(f, _) = &e.kind {
            if matches!(&f.kind, EK::Name(n) if n == name) {
                return true;
            }
        }
        let mut r = false;
        each_expr(e, &mut |x| r |= ex(x, name));
        r
    }
    if matches!(s.kind, SK::Def(_) | SK::Class(_)) {
        return false;
    }
    let mut r = false;
    let mut subs: Vec<&[Stmt]> = vec![];
    each_part(s, &mut |e| r |= ex(e, name), &mut |b| subs.push(b));
    r || subs.into_iter().any(|b| b.iter().any(|s| mentions_call(s, name)))
}

/// Is there a call me.name(...)?
pub fn mentions_method(s: &Stmt, me: &str, name: &str) -> bool {
    fn ex(e: &Expr, me: &str, name: &str) -> bool {
        if let EK::Call(f, _) = &e.kind {
            if matches!(&f.kind, EK::Attr(b, n) if n == name && matches!(&b.kind, EK::Name(x) if x == me)) {
                return true;
            }
        }
        let mut r = false;
        each_expr(e, &mut |x| r |= ex(x, me, name));
        r
    }
    let mut r = false;
    let mut subs: Vec<&[Stmt]> = vec![];
    each_part(s, &mut |e| r |= ex(e, me, name), &mut |b| subs.push(b));
    r || subs.into_iter().any(|b| b.iter().any(|s| mentions_method(s, me, name)))
}

/// Does a `:=` in this expression set the name?
pub fn sets_name(e: &Expr, name: &str) -> bool {
    let mut hit = false;
    walruses(e, &mut |n| hit |= n == name);
    hit
}
pub fn uses_name(e: &Expr, name: &str) -> bool {
    let mut s = HashSet::new();
    expr_names(e, &mut s);
    s.contains(name)
}

/// Rewrites names in a template: `sub` gives the replacement expression, `ren` a new spelling. All spans become `sp`.
pub fn rewrite(e: &mut Expr, sub: &HashMap<String, Expr>, ren: &mut dyn FnMut(&str) -> String, sp: crate::diag::Span) {
    if let EK::Name(n) = &e.kind {
        if let Some(x) = sub.get(n) {
            *e = x.clone();
            return;
        }
        if n.starts_with('_') && !n.starts_with("__") {
            e.kind = EK::Name(ren(n));
        } else if super::is_builtin(n) || n.ends_with("Error") {
            // the user may have a variable or function of this name
            e.kind = EK::Name(format!("!{n}"));
        }
    }
    e.span = sp;
    let mut go = |x: &mut Expr| rewrite(x, sub, ren, sp);
    match &mut e.kind {
        EK::List(v) | EK::Tuple(v) | EK::Set(v) => v.iter_mut().for_each(go),
        EK::Dict(v) => v.iter_mut().for_each(|(a, b)| {
            go(a);
            go(b);
        }),
        EK::Comp { elt, val, clauses, .. } => {
            for c in clauses {
                go(&mut c.iter);
                go(&mut c.target);
                c.ifs.iter_mut().for_each(&mut go);
            }
            go(elt);
            if let Some(v) = val {
                go(v);
            }
        }
        EK::Un(_, a) | EK::Not(a) | EK::Attr(a, _) | EK::Star(a) | EK::Unwrap(a) | EK::Paren(a) => go(a),
        EK::Bin(_, a, b) | EK::And(a, b) | EK::Or(a, b) | EK::Index(a, b) => {
            go(a);
            go(b);
        }
        EK::Cmp(a, v) => {
            go(a);
            v.iter_mut().for_each(|(_, x)| go(x));
        }
        EK::Call(c, args) => {
            go(c);
            args.iter_mut().for_each(|a| go(&mut a.value));
        }
        EK::Cond(a, b, c) => {
            go(a);
            go(b);
            go(c);
        }
        EK::Slice(a, lo, hi, step) => {
            go(a);
            [lo, hi, step].into_iter().flatten().for_each(|x| go(x));
        }
        _ => {}
    }
}
pub fn rewrite_stmts(b: &mut [Stmt], sub: &HashMap<String, Expr>, ren: &mut dyn FnMut(&str) -> String, sp: crate::diag::Span) {
    for s in b {
        s.span = sp;
        match &mut s.kind {
            SK::Expr(e) | SK::Raise(Some(e)) => rewrite(e, sub, ren, sp),
            SK::Assign(t, v) => {
                rewrite(v, sub, ren, sp);
                t.iter_mut().for_each(|t| rewrite(t, sub, ren, sp));
            }
            SK::AugAssign(t, _, v) => {
                rewrite(t, sub, ren, sp);
                rewrite(v, sub, ren, sp);
            }
            SK::If(c, a, b) => {
                rewrite(c, sub, ren, sp);
                rewrite_stmts(a, sub, ren, sp);
                rewrite_stmts(b, sub, ren, sp);
            }
            SK::For { target, iter, body, .. } => {
                rewrite(iter, sub, ren, sp);
                rewrite(target, sub, ren, sp);
                rewrite_stmts(body, sub, ren, sp);
            }
            SK::Break => {}
            _ => unreachable!("statement kind not used in templates"),
        }
    }
}

/// `super().__init__(...)` or `Base.__init__(self, ...)`
pub fn calls_init(s: &Stmt) -> bool {
    fn ex(e: &Expr) -> bool {
        let mut r = matches!(&e.kind, EK::Call(f, _) if matches!(&f.kind, EK::Attr(_, n) if n.starts_with("__init__")));
        each_expr(e, &mut |x| r |= ex(x));
        r
    }
    let hit = std::cell::Cell::new(false);
    each_part(s, &mut |e| if ex(e) { hit.set(true) }, &mut |b| if b.iter().any(calls_init) { hit.set(true) });
    hit.get()
}
