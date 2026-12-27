//! Small classes whose objects never change are values. `@dataclass class Vec` with `x`, `y`, `z` and operators that return new ones costs an
//! allocation for every operation, and every use of a field is a load from memory. If nobody can tell whether two names mean the same object or
//! equal ones, the object may as well be copied: then it lives in registers, in the elements of a list, inside of other objects. That is what
//! `struct` says; here the compiler finds it out, and from then on the class is a struct.
//!
//! Nobody can tell when
//! * no field is assigned outside of the constructor, which itself only stores into the fields and does not hand out the unfinished object;
//! * nothing asks for the identity: `is`, id(), the hash or the comparison of a class without __hash__ or __eq__, the text of a class without
//!   __repr__ (it shows the address);
//! * the class has no base class, no subclass, no trait: then no variable of another type holds it, and its methods are known;
//! * no C function and no Python gets its address.
//!
//! It pays for small ones. What is kept in lists, dictionaries and other objects may be there many times, so the limit is lower for these.
use crate::ast::{ClassKind, CmpOp};
use crate::cgen::stmts::deep;
use crate::check::{Checker, ClassInst, FieldInfo, Need};
use crate::diag::Span;
use crate::tast::*;
use crate::types::{Ty, TyK};
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

/// Bytes of an object that lists, dictionaries, sets or other objects hold
const MOST_KEPT: i64 = 48;
/// ... and of one that only variables, parameters and results hold
const MOST_PASSED: i64 = 128;

/// The methods that may set the fields
fn builds(name: &str) -> bool { name == "__init__" }

type Reason = (&'static str, Option<Span>);

struct Finder<'a> {
    c: &'a Checker,
    /// Classes that stay objects, with the reason and a place in the program that shows it
    no: HashMap<u32, Vec<Reason>>,
    /// The expression or statement that is being looked at
    at: Option<Span>,
    /// Structs of which some place in the program changes a part
    changed: HashSet<u32>,
}

impl Finder<'_> {
    /// The class of a value of type `t` or `t?`
    fn class(&self, t: Ty) -> Option<u32> {
        match self.c.t.k(t) {
            TyK::Adt(c, _) => (self.c.class_def(*c).kind == ClassKind::Class).then_some(*c),
            TyK::Opt(x) => self.class(*x),
            _ => None,
        }
    }
    fn mark(&mut self, c: u32, why: &'static str, at: Option<Span>) {
        let v = self.no.entry(c).or_default();
        if v.iter().all(|x| x.0 != why) {
            v.push((why, at));
        }
    }
    fn stays(&mut self, t: Ty, why: &'static str) {
        if let Some(c) = self.class(t) {
            let at = self.at;
            self.mark(c, why, at);
        }
    }

    /// The fields of a class without those that it only has because the program somewhere sets a field of this name (`obj.name = ...`, where the
    /// class of obj was not known yet). They come last. An object that never gets one has no room for it.
    fn fields<'b>(&self, x: &'b ClassInst) -> &'b [FieldInfo] {
        let n = x.fields.iter().rev().take_while(|f| f.late && self.c.late.added.contains(&(x.def, f.name.clone()))).count();
        &x.fields[..x.fields.len() - n]
    }
    fn is_field(&self, t: Ty, k: u32) -> bool {
        self.c.class_map.get(&self.c.t.sh(t)).is_some_and(|i| (k as usize) < self.fields(&self.c.class_insts[*i]).len())
    }

    /// Something writes to the place `e`: every object on the way to it that is not behind a pointer changes. `own`: the class whose constructor this is
    fn written(&mut self, e: &TE, own: Option<u32>) {
        let mut e = e;
        loop {
            match &e.k {
                TX::Field(b, ..) => {
                    let c = self.class(b.ty);
                    if !(c.is_some() && c == own && matches!(b.k, TX::Local(0))) {
                        self.stays(b.ty, "a field is assigned");
                    }
                    if let TyK::Adt(s, _) = self.c.t.k(b.ty) {
                        self.changed.insert(*s);
                    }
                    e = b;
                }
                TX::Unwrap(b, _) | TX::TupleGet(b, _) | TX::Index(b, _) | TX::Cast(b, _) => e = b,
                _ => return,
            }
        }
    }

    fn expr(&mut self, e: &TE, changing: &HashSet<InstId>) {
        match &e.k {
            TX::Cmp(CmpOp::Is | CmpOp::IsNot, a, b) => [a, b].into_iter().for_each(|x| self.stays(x.ty, "compared with `is`")),
            TX::Cmp(_, a, b) => {
                for x in [a, b] {
                    if self.class(x.ty).is_some() && !self.has(x.ty, "__eq__") {
                        self.stays(x.ty, "compared, but has no __eq__");
                    }
                }
            }
            TX::Cast(a, _) => {
                if self.class(a.ty) != self.class(e.ty) {
                    self.stays(a.ty, "used as another type");
                    self.stays(e.ty, "made from another type");
                }
            }
            TX::IsInst(a, _) => self.stays(a.ty, "asked for its type"),
            TX::CallExtern(_, v) => {
                v.iter().for_each(|x| self.stays(x.ty, "given to a C function"));
                self.stays(e.ty, "made by a C function");
            }
            TX::CallVirt(_, v) => self.stays(v[0].ty, "has versions of a method"),
            TX::Call(i, v) => {
                let x = &self.c.insts[*i as usize];
                if x.self_ty.is_some() && builds(&x.def.name) {
                    v.iter().take(1).for_each(|x| self.stays(x.ty, "constructed again"));
                }
                // a struct inside of an object, changed by one of its own methods
                if changing.contains(i) {
                    v.iter().take(1).for_each(|x| self.written(x, None));
                }
            }
            TX::Field(b, k, _) if self.class(b.ty).is_some() && !self.is_field(b.ty, *k) => self.stays(b.ty, "has fields that may be missing"),
            TX::New(_, v, d) => {
                if v.iter().enumerate().any(|(k, x)| matches!(x.k, TX::Op("unset" | "zero", _)) && self.is_field(e.ty, k as u32)) || d.iter().any(|x| matches!(x.1.k, TX::Op("unset" | "zero", _))) {
                    self.stays(e.ty, "has fields without a value");
                }
            }
            TX::Op(n, v) => {
                let fine = ["list.", "dict.", "set.", "in.", "chan.", "fuse.", "tuple."].iter().any(|p| n.starts_with(p)) || matches!(*n, "same.type" | "same.object" | "len" | "str" | "repr" | "print" | "min2" | "max2" | "hash" | "truth" | "nop");
                if *n == "field.del" || *n == "field.has" {
                    v.iter().take(1).for_each(|x| self.written(x, None));
                }
                if !fine {
                    v.iter().for_each(|x| self.stays(x.ty, "used by a special operation"));
                    self.stays(e.ty, "made by a special operation");
                }
            }
            _ => {}
        }
    }

    fn has(&self, t: Ty, method: &str) -> bool {
        self.class(t).is_some_and(|c| self.c.class_def(c).methods.iter().any(|m| m.name == method))
    }

    /// About how many bytes a value takes; None: more than any limit, or there is no end to it
    fn size(&self, t: Ty, inside: &mut Vec<u32>) -> Option<i64> {
        Some(match self.c.t.k(t) {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool => 8,
            TyK::Str => 16,
            // an object may have the header of its list inside of it, which is worth more
            TyK::List(_) | TyK::Dict(..) | TyK::Set(_) => return None,
            TyK::Tuple(v) => v.iter().map(|x| self.size(*x, inside)).sum::<Option<i64>>()?,
            TyK::Opt(x) => match self.class(*x) {
                Some(c) if self.no.contains_key(&c) => 8,
                _ => 8 + self.size(*x, inside)?,
            },
            TyK::Adt(c, _) => match self.c.class_def(*c).kind {
                ClassKind::Class if self.no.contains_key(c) => 8,
                ClassKind::Class | ClassKind::Struct => {
                    if inside.contains(c) {
                        return None;
                    }
                    let i = *self.c.class_map.get(&self.c.t.sh(t))?;
                    inside.push(*c);
                    let n = self.fields(&self.c.class_insts[i]).iter().map(|f| self.size(f.ty, inside)).sum::<Option<i64>>();
                    inside.pop();
                    n?
                }
                ClassKind::Enum => 16,
                _ => 16,
            },
            _ => 8,
        })
    }
}

/// Methods of structs that change their struct, by themselves or through others that they call
fn changing(c: &Checker) -> HashSet<InstId> {
    fn root(e: &TE) -> bool {
        match &e.k {
            TX::Local(0) => true,
            TX::Field(b, ..) | TX::Unwrap(b, _) | TX::TupleGet(b, _) => root(b),
            _ => false,
        }
    }
    let methods: Vec<InstId> = (0..c.insts.len() as u32).filter(|i| c.insts[*i as usize].self_ty.is_some_and(|t| c.kind_of(t) == Some(ClassKind::Struct))).collect();
    let mut out = HashSet::new();
    loop {
        let before = out.len();
        for i in &methods {
            if out.contains(i) {
                continue;
            }
            let mut found = false;
            let mut calls = false;
            deep(&c.insts[*i as usize].body.stmts, &mut |e| {
                if let TX::Call(f, v) = &e.k {
                    calls |= out.contains(f) && v.first().is_some_and(root);
                }
            }, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { found |= !matches!(p.k, TX::Local(_)) && root(p) });
            if found || calls {
                out.insert(*i);
            }
        }
        if out.len() == before {
            return out;
        }
    }
}

/// Makes structs out of the classes that nobody can tell from structs.
pub fn find(c: &mut Checker) {
    let off = std::env::var_os("CYPRA_VALUES").is_some_and(|v| v == "off");
    // for measurements: another limit
    let most_kept = std::env::var("CYPRA_VALUES").ok().and_then(|v| v.parse().ok()).unwrap_or(MOST_KEPT);
    let mut f = Finder { c, no: HashMap::new(), at: None, changed: HashSet::new() };
    let mut used = HashSet::new();
    for x in &f.c.class_insts {
        let d = f.c.class_def(x.def);
        if d.kind != ClassKind::Class {
            continue;
        }
        used.insert(x.def);
        if let Some(p) = x.parent {
            f.mark(x.def, "has a base class", None);
            if let TyK::Adt(b, _) = f.c.t.k(p) {
                let (b, at) = (*b, d.span);
                f.mark(b, "has a subclass", Some(at));
            }
        }
        let why = if !x.traits.is_empty() || !d.bases.is_empty() {
            "has a base class"
        } else if f.fields(x).is_empty() {
            "has no fields"
        } else if f.fields(x).iter().any(|f| f.late) {
            "has fields that may be missing"
        } else if { let m = &f.c.modules[f.c.classes[x.def as usize].module]; m.is_std && m.name == "gpu" } {
            "is known to the graphics card as an object"
        } else if d.methods.iter().any(|m| matches!(m.name.as_str(), "__del__" | "__post_init__" | "__enter__" | "__exit__" | "__next__" | "__setattr__" | "__getattr__")) {
            "has a method that needs an object"
        } else {
            continue;
        };
        f.mark(x.def, why, None);
    }
    // what generated code compares, hashes, shows or converts
    for (n, t) in f.c.need_done.keys().copied().collect::<Vec<_>>() {
        if f.class(t).is_none() || matches!(f.c.t.k(t), TyK::Opt(_)) {
            continue;
        }
        match n {
            Need::Eq if !f.has(t, "__eq__") => f.stays(t, "compared, but has no __eq__"),
            Need::Hash if !f.has(t, "__hash__") => f.stays(t, "hashed, but has no __hash__"),
            Need::Show if !f.has(t, "__repr__") && !f.has(t, "__str__") && f.class(t).is_some_and(|c| f.c.class_def(c).data.is_none()) => f.stays(t, "shown, but has no __repr__"),
            Need::ToPy | Need::FromPy => f.stays(t, "given to Python"),
            _ => {}
        }
    }
    for (t, _) in f.c.dunders.keys().filter(|k| k.1 == "__deepcopy__").copied().collect::<Vec<_>>() {
        f.stays(t, "deepcopy() asks its __deepcopy__");
    }
    let changing = changing(f.c);
    for i in 0..f.c.insts.len() {
        let x = &f.c.insts[i];
        let own = x.self_ty.filter(|_| builds(&x.def.name)).and_then(|t| f.class(t));
        let me = x.self_ty.filter(|_| x.item.is_none());
        let f = std::cell::RefCell::new(&mut f);
        // how often `self` is there at all, and how often as the object whose field is read or set
        let (mut all, mut fields) = (0, 0);
        deep(&x.body.stmts, &mut |e| {
            if own.is_some() {
                all += matches!(e.k, TX::Local(0)) as u32;
                fields += matches!(&e.k, TX::Field(b, ..) if matches!(b.k, TX::Local(0))) as u32;
            }
            let mut f = f.borrow_mut();
            f.at = Some(e.sp);
            if let (TX::Walrus(0, _), Some(t)) = (&e.k, me) {
                f.stays(t, "a method assigns to `self`");
            }
            f.expr(e, &changing)
        }, &mut |s| {
            let mut f = f.borrow_mut();
            f.at = Some(s.sp);
            // methods of structs get `self` by address: the variable of the caller would change
            let sets = match &s.k {
                SX::Set(p, _) | SX::Aug(p, ..) => matches!(p.k, TX::Local(0)),
                SX::For(v, ..) => v.iter().any(|x| x.vars.contains(&0)),
                _ => false,
            };
            if let (true, Some(t)) = (sets, me) {
                f.stays(t, "a method assigns to `self`");
            }
            match &s.k {
                SX::Set(p, _) => f.written(p, own),
                SX::Aug(p, _, _) => f.written(p, None),
                SX::Raise(Some(e)) => f.stays(e.ty, "raised"),
                _ => {}
            }
        });
        f.borrow_mut().at = None;
        if let Some(c) = own {
            if all != fields {
                f.borrow_mut().mark(c, "__init__ hands out the object", Some(x.def.span));
            }
        }
    }
    // What is held by lists, dictionaries and other objects
    let mut kept = HashSet::new();
    for t in f.c.t.all() {
        match f.c.t.k(t) {
            TyK::List(x) | TyK::Set(x) | TyK::Chan(x) => kept.extend(f.class(*x)),
            TyK::Dict(k, v) => kept.extend([*k, *v].into_iter().filter_map(|x| f.class(x))),
            _ => {}
        }
    }
    for x in &f.c.class_insts {
        for y in &x.fields {
            kept.extend(f.class(y.ty));
        }
    }
    // the size depends on which others are values, and the other way round: from the outside in, a class that is too large becomes a pointer in the rest
    loop {
        let mut large = vec![];
        for x in &f.c.class_insts {
            if f.no.contains_key(&x.def) || f.c.class_def(x.def).kind != ClassKind::Class {
                continue;
            }
            let most = if kept.contains(&x.def) { most_kept } else { MOST_PASSED };
            match f.size(x.ty, &mut vec![]) {
                Some(n) if n <= most => {}
                n => large.push((n.unwrap_or(i64::MAX), x.def)),
            }
        }
        // the largest first: without it, others may be small enough
        let Some(top) = large.iter().map(|x| x.0).max() else { break };
        for (n, d) in large {
            if n == top {
                f.mark(d, "is too large", None);
            }
        }
    }
    let real: Vec<usize> = f.c.class_insts.iter().map(|x| f.fields(x).len()).collect();
    let sizes: HashMap<u32, i64> = f.c.class_insts.iter().filter_map(|x| Some((x.def, f.fields(x).iter().map(|y| f.size(y.ty, &mut vec![x.def])).sum::<Option<i64>>()?))).collect();
    let show = std::env::var_os("CYPRA_VALUES").is_some_and(|v| v == "show");
    let (no, changed) = (std::mem::take(&mut f.no), std::mem::take(&mut f.changed));
    c.changed_structs = changed;
    let mut used: Vec<u32> = used.into_iter().collect();
    used.sort();
    for d in used {
        if show {
            eprintln!("{}: {}", c.class_def(d).name, no.get(&d).map_or("a value", |x| x[0].0));
        }
        if !c.modules[c.classes[d as usize].module].is_std {
            let text = remark(c, d, no.get(&d).map_or(&[], |v| v), sizes.get(&d).copied(), kept.contains(&d));
            c.remarks.push((c.class_def(d).span, text));
        }
        if !off && !no.contains_key(&d) {
            c.was_class.insert(d);
            Rc::make_mut(&mut c.classes[d as usize].def).kind = ClassKind::Struct;
            for (x, n) in c.class_insts.iter_mut().zip(&real).filter(|x| x.0.def == d) {
                x.fields.truncate(*n);
            }
        }
    }
}

/// What `cypra check --explain` says about a class
fn remark(c: &Checker, d: u32, no: &[Reason], size: Option<i64>, kept: bool) -> String {
    let name = &c.class_def(d).name;
    let limit = if kept { MOST_KEPT } else { MOST_PASSED };
    if no.is_empty() {
        return format!("class {name}: its objects are values of {} bytes, without an allocation", size.unwrap_or(0));
    }
    let why: Vec<String> = no.iter().map(|(why, at)| {
        let place = at.map(|p| format!(" ({}:{})", crate::diag::source_path(p.file), p.line)).unwrap_or_default();
        match (*why, size) {
            ("is too large", Some(n)) => format!("they take {n} bytes, and the limit is {limit}{}", if kept { " for objects that lists, dictionaries or other objects hold" } else { "" }),
            ("is too large", None) => "a list, dictionary or set in a field, or a field that leads back to the class, needs an object".to_string(),
            ("a field is assigned", _) => format!("a field is assigned after __init__{place}"),
            ("__init__ hands out the object", _) => format!("__init__ uses `self` for more than its fields{place}"),
            _ if why.starts_with("has ") => format!("the class {why}{place}"),
            _ => format!("an object is {why}{place}"),
        }
    }).collect();
    format!("class {name}: its objects stay in the heap: {}", why.join("; "))
}
