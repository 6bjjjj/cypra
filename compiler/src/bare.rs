//! Annotations that name a generic class without its type arguments, as Python programs write them: `x: np.ndarray`, `head: Node | None` with
//! `class Node(Generic[T])`. They say less than the compiler finds out by itself, so they are taken away like `Any` and a bare `list`. In .py files also
//! the ones that an earlier check of the program found to be untrue, see `loosen` in check/widen.rs.

use crate::ast::*;
use crate::diag::Span;
use std::rc::Rc;

/// Does this annotation name a class that needs type arguments and has none? `generic`: by the name in the program (`np.ndarray`).
fn bare(t: &TypeExpr, generic: &dyn Fn(&str) -> bool) -> bool {
    let any = |v: &[TypeExpr]| v.iter().any(|x| bare(x, generic));
    match &t.kind {
        TK::Name(n, a) => (a.is_empty() && !n.starts_with('!') && generic(n)) || any(a),
        TK::Opt(x) => bare(x, generic),
        TK::Tuple(v) => any(v),
        TK::Fn(v, r) => any(v) || bare(r, generic),
    }
}

pub fn drop_bare(b: &mut [Stmt], generic: &dyn Fn(&str) -> bool, untrue: &dyn Fn(Span, Option<&TypeExpr>) -> bool) {
    for s in b {
        match &mut s.kind {
            SK::AnnAssign(target, t, v) if bare(t, generic) || untrue(s.span, None) || untrue(target.span, None) => {
                s.kind = match v.take() {
                    Some(v) => SK::Assign(vec![target.clone()], v),
                    None => SK::Pass,
                }
            }
            SK::If(_, x, y) | SK::While(_, x, y) => { drop_bare(x, generic, untrue); drop_bare(y, generic, untrue); }
            SK::For { body, orelse, .. } => { drop_bare(body, generic, untrue); drop_bare(orelse, generic, untrue); }
            SK::Try { body, handlers, orelse, finally } => {
                drop_bare(body, generic, untrue);
                handlers.iter_mut().for_each(|h| drop_bare(&mut h.body, generic, untrue));
                drop_bare(orelse, generic, untrue);
                drop_bare(finally, generic, untrue);
            }
            SK::With(_, x) => drop_bare(x, generic, untrue),
            SK::Match(_, v) => v.iter_mut().for_each(|c| drop_bare(&mut c.body, generic, untrue)),
            SK::Def(f) | SK::Test(_, f) => function(f, generic, untrue),
            SK::Class(c) => {
                let c = Rc::make_mut(c);
                // inside of the class itself the name means the class with its own parameters
                let own = c.name.clone();
                let generic = |n: &str| n != own && generic(n);
                for f in &mut c.fields {
                    if f.ty.as_ref().is_some_and(|t| bare(t, &generic)) || untrue(f.span, None) {
                        f.ty = None;
                    }
                }
                c.methods.iter_mut().for_each(|f| function(f, &generic, untrue));
            }
            _ => {}
        }
    }
}

fn function(f: &mut Rc<FuncDef>, generic: &dyn Fn(&str) -> bool, untrue: &dyn Fn(Span, Option<&TypeExpr>) -> bool) {
    let f = Rc::make_mut(f);
    for p in &mut f.params {
        if p.ty.as_ref().is_some_and(|t| bare(t, generic)) || untrue(p.span, p.ty.as_ref()) {
            p.ty = None;
        }
    }
    if f.ret.as_ref().is_some_and(|t| bare(t, generic)) || untrue(f.span, None) {
        f.ret = None;
    }
    if let Some(b) = &mut f.body {
        drop_bare(b, generic, untrue);
    }
}

/// The generic classes that these statements define, and the others
pub fn classes(b: &[Stmt]) -> Vec<(String, bool)> {
    b.iter().filter_map(|s| if let SK::Class(c) = &s.kind { Some((c.name.clone(), !c.tparams.is_empty())) } else { None }).collect()
}
