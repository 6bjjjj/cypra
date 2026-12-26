//! `import` inside of functions and blocks. Cypra links modules while compiling, so it makes no difference where an import stands, as long as the
//! name does not mean something else in the module and loading the module runs no code: then the import moves to the top.
//!
//! `try: import x` with `except ImportError` is decided here, too: whether there is a module x is known.
use crate::ast::*;
use crate::check::syntax;
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

/// What a name stands for: a module, or something in it
type Target = (String, Option<String>);

pub struct Lift<'a> {
    /// Is there a module of this name?
    pub there: &'a dyn Fn(&str) -> bool,
    bound: HashMap<String, Target>,
    /// Names of the module that are no imports
    own: HashSet<String>,
    out: Vec<Stmt>,
}

fn targets(s: &Stmt) -> Vec<(String, Target)> {
    match &s.kind {
        SK::Import(v) => v.iter().map(|(m, a)| (a.clone().unwrap_or_else(|| m.clone()), (m.clone(), None))).collect(),
        SK::FromImport(m, v) => v.iter().map(|(n, a)| (a.clone().unwrap_or_else(|| n.clone()), (m.clone(), Some(n.clone())))).collect(),
        _ => vec![],
    }
}
fn modules(s: &Stmt) -> Vec<&str> {
    match &s.kind {
        SK::Import(v) => v.iter().map(|x| x.0.as_str()).collect(),
        SK::FromImport(m, _) => vec![m],
        _ => vec![],
    }
}
fn is_import(s: &Stmt) -> bool {
    matches!(s.kind, SK::Import(_) | SK::FromImport(..))
}
/// `except ImportError`, `except Exception` and `except` without a type
fn for_imports(h: &Handler) -> bool {
    h.name.is_none() && h.types.iter().all(|t| matches!(&t.kind, TK::Name(n, _) if matches!(n.as_str(), "ImportError" | "ModuleNotFoundError" | "Exception")))
}

/// Takes the imports out of functions and blocks of a module and returns them. Those that cannot move stay, and the checker reports them.
pub fn lift(b: &mut Vec<Stmt>, there: &dyn Fn(&str) -> bool) -> Vec<Stmt> {
    let mut l = Lift { there, bound: HashMap::new(), own: HashSet::new(), out: vec![] };
    for s in b.iter() {
        l.bound.extend(targets(s));
        if let SK::Class(c) = &s.kind {
            l.own.insert(c.name.clone());
        }
    }
    syntax::bindings(b, &mut |n| { l.own.insert(n.to_string()); });
    l.block(b, true);
    l.out
}

impl Lift<'_> {
    fn block(&mut self, b: &mut Vec<Stmt>, top: bool) {
        let mut k = 0;
        while k < b.len() {
            if let SK::Try { body, handlers, orelse, finally } = &mut b[k].kind {
                let only_imports = body.iter().any(is_import) && body.iter().all(|s| is_import(s) || matches!(&s.kind, SK::Assign(_, v) if simple(v)) || matches!(s.kind, SK::Pass));
                if only_imports && !handlers.is_empty() && handlers.iter().all(for_imports) {
                    let found = body.iter().flat_map(modules).all(|m| (self.there)(m));
                    let mut new = if found { [std::mem::take(body), std::mem::take(orelse)].concat() } else { std::mem::take(&mut handlers[0].body) };
                    new.append(finally);
                    b.splice(k..k + 1, new);
                    continue;
                }
            }
            if !top && is_import(&b[k]) {
                let new = targets(&b[k]);
                if new.iter().all(|(n, t)| n != "*" && !self.own.contains(n) && self.bound.get(n).is_none_or(|x| x == t)) {
                    let sp = b[k].span;
                    self.bound.extend(new);
                    self.out.push(std::mem::replace(&mut b[k], Stmt { kind: SK::Pass, span: sp }));
                }
            }
            match &mut b[k].kind {
                SK::If(_, x, y) | SK::While(_, x, y) => { self.block(x, false); self.block(y, false); }
                SK::For { body, orelse, .. } => { self.block(body, false); self.block(orelse, false); }
                SK::Try { body, handlers, orelse, finally } => {
                    self.block(body, false);
                    handlers.iter_mut().for_each(|h| self.block(&mut h.body, false));
                    self.block(orelse, false);
                    self.block(finally, false);
                }
                SK::With(_, x) => self.block(x, false),
                SK::Match(_, v) => v.iter_mut().for_each(|c| self.block(&mut c.body, false)),
                SK::Def(f) | SK::Test(_, f) => self.function(f),
                SK::Class(c) => {
                    if c.methods.iter().any(|f| has_import(f)) {
                        Rc::make_mut(c).methods.iter_mut().for_each(|f| self.function(f));
                    }
                }
                _ => {}
            }
            k += 1;
        }
    }
    fn function(&mut self, f: &mut Rc<FuncDef>) {
        if has_import(f) {
            if let Some(b) = &mut Rc::make_mut(f).body {
                self.block(b, false);
            }
        }
    }
}

/// Constants, whose assignment can neither fail nor be seen
fn simple(e: &Expr) -> bool {
    matches!(e.kind, EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bool(_) | EK::None | EK::Name(_))
}
fn has_import(f: &FuncDef) -> bool {
    fn any(b: &[Stmt]) -> bool {
        b.iter().any(|s| {
            if is_import(s) {
                return true;
            }
            if let SK::Def(f) = &s.kind {
                return has_import(f);
            }
            let mut found = false;
            syntax::each_part(s, &mut |_| {}, &mut |b| found |= any(b));
            found
        })
    }
    f.body.as_ref().is_some_and(|b| any(b))
}

/// Does loading this module only define things? An import inside of a function may load a module much later than the start of the program, so
/// what the module prints or changes must not depend on it.
pub fn is_quiet(b: &[Stmt]) -> bool {
    b.iter().all(|s| match &s.kind {
        SK::Def(_) | SK::Class(_) | SK::TypeAlias(..) | SK::Import(_) | SK::FromImport(..) | SK::Pass | SK::Test(..) => true,
        SK::Expr(e) => matches!(e.kind, EK::Str(_)),
        SK::Assign(_, e) | SK::AnnAssign(_, _, Some(e)) => {
            let mut calm = true;
            syntax::each_expr(e, &mut |x| if let EK::Call(f, _) = &x.kind {
                calm &= matches!(&f.kind, EK::Name(n) if matches!(n.as_str(), "set" | "dict" | "list" | "tuple" | "frozenset" | "range" | "len" | "int" | "float" | "str" | "sorted" | "sum" | "min" | "max" | "abs" | "TypeVar" | "bytes" | "namedtuple"))
                    || matches!(&f.kind, EK::Attr(b, _) if matches!(&b.kind, EK::Name(m) if m == "math"));
            });
            calm
        }
        SK::AnnAssign(_, _, None) => true,
        // `if __name__ == "__main__":` is false in a module that is imported
        SK::If(c, _, y) => y.is_empty() && matches!(&c.kind, EK::Cmp(..)) && format!("{:?}", c.kind).contains("__name__"),
        _ => false,
    })
}
