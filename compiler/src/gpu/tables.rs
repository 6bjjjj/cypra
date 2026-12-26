//! Lists of constants that nobody ever changes, such as the weights of a blur or the corners of a cube, and variables of a module with one value:
//! they become a part of the shader.
use crate::ast::ClassKind;
use crate::cgen::walk as tree;
use crate::check::Checker;
use crate::tast::*;
use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum Name {
    Local(InstId, LocalId),
    Global(u32),
}
#[derive(Default)]
pub struct Constants {
    pub lists: HashMap<Name, Vec<TE>>,
    /// What a variable of a module is, when it is assigned only once
    pub values: HashMap<u32, TE>,
}
pub type Tables = Rc<Constants>;

#[derive(Default)]
struct Seen {
    /// How often the name appears, and how often only for reading elements, for the length, or as the target of its only assignment
    all: u32,
    fine: u32,
    list: Option<Vec<TE>>,
    changed: bool,
}

fn name(i: InstId, e: &TE) -> Option<Name> {
    match &e.k {
        TX::Local(l) => Some(Name::Local(i, *l)),
        TX::Global { id, .. } => Some(Name::Global(*id)),
        _ => None,
    }
}
/// The list of which the place is a part of an element
fn root(i: InstId, e: &TE) -> Option<Name> {
    match &e.k {
        TX::Index(b, _) => name(i, b).or_else(|| root(i, b)),
        TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) => root(i, b),
        _ => None,
    }
}
/// The variable of a module of which the place is a part
fn base(e: &TE) -> Option<u32> {
    match &e.k {
        TX::Global { id, .. } => Some(*id),
        TX::Index(b, _) | TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) => base(b),
        _ => None,
    }
}
fn by_ptr(c: &Checker, i: InstId) -> bool {
    let x = &c.insts[i as usize];
    x.item.is_none() && x.self_ty.is_some_and(|s| c.kind_of(s) == Some(ClassKind::Struct)) && !x.def.has_decorator("staticmethod")
}
/// Does the method change the struct it belongs to?
fn alters(c: &Checker, i: InstId, seen: &mut HashMap<InstId, bool>) -> bool {
    if let Some(x) = seen.get(&i) {
        return *x;
    }
    seen.insert(i, true); // in a circle: yes, to be safe
    fn me(e: &TE) -> bool {
        match &e.k {
            TX::Local(0) => true,
            TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) => me(b),
            _ => false,
        }
    }
    let (hit, calls) = (RefCell::new(false), RefCell::new(vec![]));
    tree::deep(&c.insts[i as usize].body.stmts, &mut |e| match &e.k {
        TX::Call(f, a) if a.first().is_some_and(me) && by_ptr(c, *f) => calls.borrow_mut().push(*f),
        TX::MakeItem(_, v) if v.iter().any(me) => *hit.borrow_mut() = true,
        _ => {}
    }, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k {
        *hit.borrow_mut() |= me(p);
    });
    let r = hit.into_inner() || calls.into_inner().into_iter().any(|f| alters(c, f, seen));
    seen.insert(i, r);
    r
}

pub fn find(c: &Checker) -> Tables {
    let all: RefCell<HashMap<Name, Seen>> = Default::default();
    let known = RefCell::new(HashMap::new());
    let (values, moved): (RefCell<HashMap<u32, TE>>, RefCell<HashSet<u32>>) = Default::default();
    let at = |n: Name, f: &dyn Fn(&mut Seen)| f(all.borrow_mut().entry(n).or_default());
    for i in 0..c.insts.len() as InstId {
        tree::deep(&c.insts[i as usize].body.stmts, &mut |e| {
            if let Some(n) = name(i, e) {
                at(n, &|s| s.all += 1);
            }
            match &e.k {
                TX::Index(b, _) => if let Some(n) = name(i, b) { at(n, &|s| s.fine += 1) },
                TX::Op("len", v) => if let Some(n) = name(i, &v[0]) { at(n, &|s| s.fine += 1) },
                // a method may change the element
                TX::Call(f, a) if by_ptr(c, *f) && !a.is_empty() && (root(i, &a[0]).is_some() || base(&a[0]).is_some()) => if alters(c, *f, &mut known.borrow_mut()) {
                    if let Some(n) = root(i, &a[0]) { at(n, &|s| s.changed = true) }
                    moved.borrow_mut().extend(base(&a[0]));
                },
                _ => {}
            }
        }, &mut |s| {
            match &s.k {
                SX::Set(TE { k: TX::Global { id, .. }, .. }, v) => {
                    values.borrow_mut().insert(*id, v.clone());
                }
                SX::Set(p, _) | SX::Aug(p, ..) => moved.borrow_mut().extend(base(p)),
                _ => {}
            }
            match &s.k {
            SX::Set(p, v) => match (name(i, p), &v.k) {
                (Some(n), TX::List(x)) => at(n, &|s| {
                    s.fine += 1;
                    s.changed |= s.list.is_some();
                    s.list = Some(x.clone());
                }),
                _ => if let Some(n) = root(i, p) { at(n, &|s| s.changed = true) },
            },
            SX::Aug(p, ..) => if let Some(n) = root(i, p) { at(n, &|s| s.changed = true) },
            SX::For(src, ..) => for x in src {
                if matches!(x.kind, Src::List | Src::RevList) {
                    if let Some(n) = name(i, &x.e[0]) { at(n, &|s| s.fine += 1) }
                }
            },
            _ => {}
            }
        });
    }
    let globals: HashSet<u32> = (0..c.globals.len() as u32).filter(|g| c.globals[*g as usize].writes <= 1).collect();
    let lists = all.into_inner().into_iter().filter(|(n, s)| !s.changed && s.all == s.fine && !matches!(n, Name::Global(g) if !globals.contains(g)))
        .filter_map(|(n, s)| s.list.filter(|v| !v.is_empty() && v.len() <= 512).map(|v| (n, v))).collect();
    let moved = moved.into_inner();
    let values = values.into_inner().into_iter().filter(|(g, _)| globals.contains(g) && !moved.contains(g)).collect();
    Rc::new(Constants { lists, values })
}
