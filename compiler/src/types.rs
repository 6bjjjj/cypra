//! Interned types with unification variables.
use crate::diag::Span;
use std::collections::{HashMap, HashSet};

/// What an element of an empty list or dictionary is that is written as an argument: f([])
pub const EMPTY_ARGUMENT: &str = "element of an empty argument";

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug, PartialOrd, Ord)]
pub struct Ty(pub u32);

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum IntK { I8, I16, I32, I64, U8, U16, U32, U64 }
impl IntK {
    pub const ALL: [IntK; 8] = [IntK::I8, IntK::I16, IntK::I32, IntK::I64, IntK::U8, IntK::U16, IntK::U32, IntK::U64];
    pub fn bits(self) -> u32 {
        use IntK::*;
        match self { I8 | U8 => 8, I16 | U16 => 16, I32 | U32 => 32, I64 | U64 => 64 }
    }
    pub fn signed(self) -> bool {
        matches!(self, IntK::I8 | IntK::I16 | IntK::I32 | IntK::I64)
    }
    pub fn name(self) -> &'static str {
        use IntK::*;
        match self { I8 => "i8", I16 => "i16", I32 => "i32", I64 => "int", U8 => "u8", U16 => "u16", U32 => "u32", U64 => "u64" }
    }
    pub fn c_name(self) -> &'static str {
        if self == IntK::I64 { "i64" } else { self.name() }
    }
    pub fn range(self) -> (i128, i128) {
        let b = self.bits();
        if self.signed() { (-(1i128 << (b - 1)), (1i128 << (b - 1)) - 1) } else { (0, (1i128 << b) - 1) }
    }
    /// Every value of `self` is representable in `to`.
    pub fn fits_in(self, to: IntK) -> bool {
        let (a, b) = self.range();
        let (c, d) = to.range();
        a >= c && b <= d
    }
}

#[derive(Clone, PartialEq, Eq, Hash, Debug)]
pub enum TyK {
    Int(IntK),
    F64,
    F32,
    Bool,
    Str,
    /// The type of functions that return nothing; its only value is None.
    Unit,
    /// The type of expressions that never produce a value.
    Never,
    Ptr,
    CStr,
    File,
    List(Ty),
    Dict(Ty, Ty),
    Set(Ty),
    Tuple(Vec<Ty>),
    Opt(Ty),
    Fn(Vec<Ty>, Ty),
    Iter(Ty),
    Task(Ty),
    Chan(Ty),
    /// An object of the embedded Python.
    Py,
    /// Class, struct, trait or enum with its type arguments.
    Adt(u32, Vec<Ty>),
    /// A specific function or lambda (index into the checker's item table); specialised when called.
    Item(u32),
    Var(u32),
}

pub struct VarInfo {
    pub bound: Option<Ty>,
    /// Integer literal: may become any integer or float type; defaults to int.
    pub int_lit: bool,
    pub span: Span,
    pub what: &'static str,
    /// Where it was made: an index of Types::places
    pub place: u32,
    /// Nothing told what it is, so any type is as good: there is no value of this type.
    pub guess: bool,
    /// A use told what it is, `x > 0.5`, and not a value that was stored there: see check/guesses.rs
    pub soft: bool,
    /// See Types::banned
    pub firm: bool,
}

/// How a type variable is found again when the program is checked once more: the place, line and column, and how many that place made there before.
pub type OpenKey = (u64, u32, u32, u32);

pub struct Types {
    kinds: Vec<TyK>,
    map: HashMap<TyK, Ty>,
    pub vars: Vec<VarInfo>,
    /// The bodies that were checked, each time again: the same number for the same function with the same types
    pub places: Vec<u64>,
    pub place: u32,
    /// What an earlier check of the program found for variables, see check/early.rs, and how often each of them was made in a place
    pub given: HashMap<OpenKey, Ty>,
    /// Those for which a guess has to do, because the program is an error without it
    pub banned: HashSet<OpenKey>,
    /// Those of `given` that are guesses themselves
    pub loose: HashSet<OpenKey>,
    seen: HashMap<(u32, u32, u32), u32>,
    /// Variables in the order they were bound, so that a trial unification can be undone.
    trail: Vec<u32>,
    pub adt_names: Vec<String>,
    pub item_names: Vec<String>,
}

pub const INT: Ty = Ty(0);
pub const FLOAT: Ty = Ty(1);
pub const F32: Ty = Ty(2);
pub const BOOL: Ty = Ty(3);
pub const STR: Ty = Ty(4);
pub const UNIT: Ty = Ty(5);
pub const NEVER: Ty = Ty(6);
pub const PTR: Ty = Ty(7);
pub const FILE: Ty = Ty(9);
pub const U8: Ty = Ty(10);
pub const PY: Ty = Ty(12);

impl Types {
    pub fn new() -> Types {
        let mut t = Types { kinds: vec![], map: HashMap::new(), vars: vec![], places: vec![0], place: 0, given: HashMap::new(), banned: HashSet::new(), loose: HashSet::new(), seen: HashMap::new(), trail: vec![], adt_names: vec![], item_names: vec![] };
        for k in [
            TyK::Int(IntK::I64), TyK::F64, TyK::F32, TyK::Bool, TyK::Str, TyK::Unit, TyK::Never, TyK::Ptr, TyK::CStr, TyK::File,
            TyK::Int(IntK::U8), TyK::Int(IntK::U64), TyK::Py,
        ] {
            t.mk(k);
        }
        t
    }
    pub fn mk(&mut self, k: TyK) -> Ty {
        if let Some(&t) = self.map.get(&k) {
            return t;
        }
        let t = Ty(self.kinds.len() as u32);
        self.kinds.push(k.clone());
        self.map.insert(k, t);
        t
    }
    /// Number of types so far: `Ty(0)` to `Ty(len - 1)`
    pub fn len(&self) -> usize { self.kinds.len() }
    pub fn list(&mut self, t: Ty) -> Ty { self.mk(TyK::List(t)) }
    pub fn opt(&mut self, t: Ty) -> Ty {
        if matches!(self.k(t), TyK::Opt(_)) { t } else { self.mk(TyK::Opt(t)) }
    }
    pub fn var(&mut self, span: Span, what: &'static str) -> Ty {
        let (mut bound, mut firm, mut soft) = (None, false, false);
        if !self.given.is_empty() || !self.banned.is_empty() {
            let n = self.seen.entry((self.place, span.line, span.col)).or_insert(0);
            bound = self.given.get(&(self.places[self.place as usize], span.line, span.col, *n)).copied();
            firm = self.banned.contains(&(self.places[self.place as usize], span.line, span.col, *n));
            soft = !firm && bound.is_some() && self.loose.contains(&(self.places[self.place as usize], span.line, span.col, *n));
            *n += 1;
        }
        self.vars.push(VarInfo { bound, int_lit: false, span, what, place: self.place, guess: false, soft, firm });
        self.mk(TyK::Var(self.vars.len() as u32 - 1))
    }
    pub fn int_var(&mut self, span: Span) -> Ty {
        self.vars.push(VarInfo { bound: None, int_lit: true, span, what: "number", place: self.place, guess: false, soft: false, firm: false });
        self.mk(TyK::Var(self.vars.len() as u32 - 1))
    }
    /// The type itself, also when it is a variable that has a type by now
    pub fn top(&self, t: Ty) -> &TyK { &self.kinds[t.0 as usize] }
    /// Follows variable bindings at the top level.
    /// Every type that the program has
    pub fn all(&self) -> impl Iterator<Item = Ty> { (0..self.kinds.len() as u32).map(Ty) }
    pub fn sh(&self, mut t: Ty) -> Ty {
        while let TyK::Var(v) = &self.kinds[t.0 as usize] {
            match self.vars[*v as usize].bound {
                Some(b) => t = b,
                None => break,
            }
        }
        t
    }
    /// Kind of the type after following bindings.
    pub fn k(&self, t: Ty) -> &TyK {
        &self.kinds[self.sh(t).0 as usize]
    }
    pub fn is_var(&self, t: Ty) -> bool {
        matches!(self.k(t), TyK::Var(v) if !self.vars[*v as usize].int_lit)
    }
    pub fn is_int_lit(&self, t: Ty) -> bool {
        matches!(self.k(t), TyK::Var(v) if self.vars[*v as usize].int_lit)
    }
    pub fn is_int(&self, t: Ty) -> bool {
        matches!(self.k(t), TyK::Int(_)) || self.is_int_lit(t)
    }
    pub fn is_float(&self, t: Ty) -> bool {
        matches!(self.k(t), TyK::F64 | TyK::F32)
    }
    pub fn is_num(&self, t: Ty) -> bool {
        self.is_int(t) || self.is_float(t)
    }
    pub fn children(&self, t: Ty) -> Vec<Ty> {
        match self.k(t) {
            TyK::List(a) | TyK::Set(a) | TyK::Opt(a) | TyK::Iter(a) | TyK::Task(a) | TyK::Chan(a) => vec![*a],
            TyK::Dict(a, b) => vec![*a, *b],
            TyK::Tuple(v) | TyK::Adt(_, v) => v.clone(),
            TyK::Fn(v, r) => v.iter().copied().chain([*r]).collect(),
            _ => vec![],
        }
    }
    pub fn rebuild(&mut self, t: Ty, f: &mut dyn FnMut(&mut Types, Ty) -> Ty) -> Ty {
        let k = self.k(t).clone();
        let k = match k {
            TyK::List(a) => TyK::List(f(self, a)),
            TyK::Set(a) => TyK::Set(f(self, a)),
            TyK::Opt(a) => {
                let a = f(self, a);
                return self.opt(a);
            }
            TyK::Iter(a) => TyK::Iter(f(self, a)),
            TyK::Task(a) => TyK::Task(f(self, a)),
            TyK::Chan(a) => TyK::Chan(f(self, a)),
            TyK::Dict(a, b) => TyK::Dict(f(self, a), f(self, b)),
            TyK::Tuple(v) => TyK::Tuple(v.into_iter().map(|x| f(self, x)).collect()),
            TyK::Adt(d, v) => TyK::Adt(d, v.into_iter().map(|x| f(self, x)).collect()),
            TyK::Fn(v, r) => {
                let v = v.into_iter().map(|x| f(self, x)).collect();
                TyK::Fn(v, f(self, r))
            }
            _ => return self.sh(t),
        };
        self.mk(k)
    }
    /// Replaces every bound variable, deeply.
    pub fn resolve(&mut self, t: Ty) -> Ty {
        self.rebuild(t, &mut |s, x| s.resolve(x))
    }
    /// Like `resolve`, but integer-literal variables are fixed to `int` for good.
    pub fn settle(&mut self, t: Ty) -> Ty {
        let t = self.sh(t);
        if let TyK::Var(v) = self.kinds[t.0 as usize] {
            if self.vars[v as usize].int_lit {
                self.vars[v as usize].bound = Some(INT);
                return INT;
            }
        }
        self.rebuild(t, &mut |s, x| s.settle(x))
    }
    pub fn has_item(&self, t: Ty) -> bool {
        matches!(self.k(t), TyK::Item(_)) || self.children(t).into_iter().any(|c| self.has_item(c))
    }
    /// The type with `int` for integer literals, which stay open
    pub fn as_ints(&mut self, t: Ty) -> Ty {
        if self.is_int_lit(t) { INT } else { self.rebuild(t, &mut |s, x| s.as_ints(x)) }
    }
    /// The variables on the way to the parts of type `t`: those that have no type yet, and those whose type is a guess, with the part of `from` in the same place.
    pub fn guessed(&self, t: Ty, from: Ty, open: &mut Vec<u32>, soft: &mut Vec<(u32, Ty)>) {
        let (mut t, mut last) = (t, None);
        while let TyK::Var(v) = self.kinds[t.0 as usize] {
            let x = &self.vars[v as usize];
            if !x.int_lit {
                last = Some(v);
            }
            match x.bound {
                Some(b) => t = b,
                None => {
                    if !x.int_lit { open.push(v); }
                    break;
                }
            }
        }
        // (a list that is stored in its own variable tells nothing)
        if let Some(v) = last.filter(|v| self.vars[*v as usize].soft && !(self.is_var(t) && !self.is_int_lit(t)) && !self.goes_through(from, *v)) {
            soft.push((v, from));
        }
        if std::mem::discriminant(self.k(t)) == std::mem::discriminant(self.k(from)) && !matches!(self.k(t), TyK::Var(_)) {
            for (a, b) in self.children(t).into_iter().zip(self.children(self.sh(from))) {
                self.guessed(a, b, open, soft);
            }
        }
    }
    fn goes_through(&self, mut t: Ty, v: u32) -> bool {
        while let TyK::Var(w) = self.kinds[t.0 as usize] {
            if w == v {
                return true;
            }
            let Some(b) = self.vars[w as usize].bound else { return false };
            t = b;
        }
        false
    }
    /// Is it a number, or a list of something, only because a use said so (check/guesses.rs)? Then nobody may expect that there.
    pub fn is_guess(&self, t: Ty) -> bool {
        let (mut t, mut last) = (t, None);
        while let TyK::Var(v) = self.kinds[t.0 as usize] {
            let x = &self.vars[v as usize];
            if !x.int_lit {
                last = Some(v);
            }
            match x.bound {
                Some(b) => t = b,
                None => return false,
            }
        }
        matches!(self.kinds[t.0 as usize], TyK::Int(IntK::I64) | TyK::F64 | TyK::Bool | TyK::Str | TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::Tuple(_)) && last.is_some_and(|v| self.vars[v as usize].soft)
    }
    /// First unresolved variable inside `t`.
    pub fn open_var(&self, t: Ty) -> Option<u32> {
        if let TyK::Var(v) = self.k(t) {
            return Some(*v);
        }
        self.children(t).into_iter().find_map(|c| self.open_var(c))
    }
    /// Is one of the open types that were made equal to `v` of a kind that `f` accepts?
    pub fn joined(&self, v: u32, f: impl Fn(&str) -> bool) -> bool {
        (0..self.vars.len()).any(|w| {
            let mut at = w;
            while let Some(t) = self.vars[at].bound {
                let TyK::Var(next) = self.kinds[t.0 as usize] else { return false };
                at = next as usize;
            }
            at == v as usize && f(self.vars[w].what)
        })
    }
    pub fn occurs(&self, v: u32, t: Ty) -> bool {
        match self.k(t) {
            TyK::Var(w) => *w == v,
            _ => self.children(t).into_iter().any(|c| self.occurs(v, c)),
        }
    }
    /// All type variables in `t` that are still open
    pub fn open_vars(&self, t: Ty, out: &mut Vec<u32>) {
        match self.k(t) {
            TyK::Var(v) => out.push(*v),
            _ => self.children(t).into_iter().for_each(|c| self.open_vars(c, out)),
        }
    }
    /// Makes two types equal by binding variables. Leaves partial bindings behind on failure.
    pub fn unify(&mut self, a: Ty, b: Ty) -> bool {
        let (a, b) = (self.sh(a), self.sh(b));
        if a == b {
            return true;
        }
        let (ka, kb) = (self.kinds[a.0 as usize].clone(), self.kinds[b.0 as usize].clone());
        match (ka, kb) {
            (TyK::Var(x), TyK::Var(y)) => {
                // keep the more specific (integer literal) side as representative, else the older one (short chains)
                let (lx, ly) = (self.vars[x as usize].int_lit, self.vars[y as usize].int_lit);
                let empty = |v: u32| self.vars[v as usize].what == EMPTY_ARGUMENT;
                if lx && (!ly || x < y) || !lx && !ly && empty(x) && !empty(y) {
                    self.set(y, a);
                } else {
                    self.set(x, b);
                }
                true
            }
            (TyK::Var(x), k) => self.bind(x, b, &k),
            (k, TyK::Var(y)) => self.bind(y, a, &k),
            (TyK::List(x), TyK::List(y)) | (TyK::Set(x), TyK::Set(y)) | (TyK::Opt(x), TyK::Opt(y)) | (TyK::Iter(x), TyK::Iter(y))
            | (TyK::Task(x), TyK::Task(y)) | (TyK::Chan(x), TyK::Chan(y)) => self.unify(x, y),
            (TyK::Dict(k1, v1), TyK::Dict(k2, v2)) => self.unify(k1, k2) && self.unify(v1, v2),
            (TyK::Tuple(x), TyK::Tuple(y)) => x.len() == y.len() && x.iter().zip(&y).all(|(p, q)| self.unify(*p, *q)),
            (TyK::Adt(d, x), TyK::Adt(e, y)) => d == e && x.iter().zip(&y).all(|(p, q)| self.unify(*p, *q)),
            (TyK::Fn(x, r), TyK::Fn(y, s)) => {
                x.len() == y.len() && x.iter().zip(&y).all(|(p, q)| self.unify(*p, *q)) && self.unify(r, s)
            }
            _ => false,
        }
    }
    fn bind(&mut self, v: u32, t: Ty, k: &TyK) -> bool {
        if self.vars[v as usize].int_lit && !matches!(k, TyK::Int(_) | TyK::F64 | TyK::F32) {
            return false;
        }
        if self.occurs(v, t) {
            return false;
        }
        self.set(v, t);
        true
    }
    fn set(&mut self, v: u32, t: Ty) {
        (self.vars[v as usize].bound, self.vars[v as usize].soft) = (Some(t), !self.vars[v as usize].firm);
        self.trail.push(v);
    }
    /// Would `unify` succeed? Undoes any binding it made.
    pub fn can_unify(&mut self, a: Ty, b: Ty) -> bool {
        let mark = self.trail.len();
        let ok = self.unify(a, b);
        for v in self.trail.split_off(mark) {
            self.vars[v as usize].bound = None;
        }
        ok
    }

    /// Would unifying turn an integer literal inside `lit` into a float?
    pub fn floats_literal(&mut self, value: Ty, lit: Ty) -> bool {
        let mark = self.trail.len();
        self.unify(value, lit);
        let undo = self.trail.split_off(mark);
        let hit = undo.iter().any(|v| {
            let x = &self.vars[*v as usize];
            x.int_lit && x.bound.is_some_and(|b| self.is_float(b))
        });
        for v in undo {
            self.vars[v as usize].bound = None;
        }
        hit
    }

    pub fn show(&self, t: Ty) -> String {
        let list = |v: &[Ty]| v.iter().map(|x| self.show(*x)).collect::<Vec<_>>().join(", ");
        match self.k(t) {
            TyK::Int(k) => k.name().into(),
            TyK::F64 => "float".into(),
            TyK::F32 => "f32".into(),
            TyK::Bool => "bool".into(),
            TyK::Str => "str".into(),
            TyK::Unit => "None".into(),
            TyK::Never => "Never".into(),
            TyK::Ptr => "ptr".into(),
            TyK::CStr => "cstr".into(),
            TyK::File => "File".into(),
            TyK::Py => "Py".into(),
            TyK::List(a) => format!("list[{}]", self.show(*a)),
            TyK::Set(a) => format!("set[{}]", self.show(*a)),
            TyK::Opt(a) => match self.k(*a) {
                TyK::Var(v) => if self.vars[*v as usize].int_lit { "int?".into() } else { "None".into() },
                TyK::Fn(..) => format!("({})?", self.show(*a)),
                _ => format!("{}?", self.show(*a)),
            },
            TyK::Iter(a) => format!("Iterator[{}]", self.show(*a)),
            TyK::Task(a) => format!("Task[{}]", self.show(*a)),
            TyK::Chan(a) => format!("Channel[{}]", self.show(*a)),
            TyK::Dict(a, b) => format!("dict[{}, {}]", self.show(*a), self.show(*b)),
            TyK::Tuple(v) if v.len() == 1 => format!("({},)", self.show(v[0])),
            TyK::Tuple(v) => format!("({})", list(v)),
            TyK::Fn(v, r) => format!("fn({}) -> {}", list(v), self.show(*r)),
            TyK::Adt(d, v) if v.is_empty() => self.adt_names[*d as usize].clone(),
            TyK::Adt(d, v) if self.adt_names[*d as usize] == "vartuple" => format!("tuple[{}, ...]", list(v)),
            TyK::Adt(d, v) => format!("{}[{}]", self.adt_names[*d as usize], list(v)),
            TyK::Item(i) => format!("function {}", self.item_names[*i as usize]),
            TyK::Var(v) => if self.vars[*v as usize].int_lit { "int".into() } else { "?".into() },
        }
    }
}
