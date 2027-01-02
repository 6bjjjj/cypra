//! Variables that the program gives several types, such as `self.x = 0` here and `self.x += 0.5` there. The first statement that does not fit
//! is not an error yet: the wider type is noted and the program (for local variables: the function) is checked again with it.
use super::classes::is_const;
use super::*;

/// A type that does not depend on the tables of one checker.
#[derive(Clone, PartialEq, Debug)]
pub enum Kept {
    Leaf(TyK),
    List(Box<Kept>),
    Set(Box<Kept>),
    Opt(Box<Kept>),
    Iter(Box<Kept>),
    Task(Box<Kept>),
    Chan(Box<Kept>),
    Dict(Box<Kept>, Box<Kept>),
    Tuple(Vec<Kept>),
    Fn(Vec<Kept>, Box<Kept>),
    Adt(u32, Vec<Kept>),
}

/// A variable without an annotation whose type is the same in the whole program.
#[derive(Clone, PartialEq, Eq, Hash, Debug)]
pub enum Spot {
    Field(u32, String),
    /// Parameter of `__init__`, by class and place.
    Init(u32, usize),
    /// Module, name and how many variables of that name came before it.
    Global(ModId, String, u32),
    /// Result of a method that subclasses override.
    Method(u32, String),
    /// Result of the function at this line and column of a module, for parameters of these types.
    Result(ModId, u32, u32, String),
    /// Parameter `usize` of the function at this line and column of a module: the body needs to know its value while compiling.
    Known(ModId, u32, u32, usize),
    /// The annotation at this line and column of a module in a .py file is not true, see `loosen`.
    Untrue(ModId, u32, u32),
    /// A type variable about which something was asked before its type was known, see early.rs
    Open(crate::types::OpenKey),
}

/// The way from the type of a variable to the type of a part of its value.
#[derive(Clone, Copy, Debug)]
pub enum Step {
    Elem,
    Key,
    Val,
    Inner,
    Item(usize),
    /// A type argument of a class: the T of Box[T]
    Arg(usize),
}

enum Root {
    Local(LocalId),
    Global(u32),
    Field(Ty, u32),
}

impl Checker {
    fn keep(&self, t: Ty) -> Option<Kept> {
        let one = |c: &Checker, t: Ty| Some(Box::new(c.keep(t)?));
        let all = |c: &Checker, v: Vec<Ty>| v.into_iter().map(|t| c.keep(t)).collect::<Option<Vec<_>>>();
        Some(match self.t.k(t).clone() {
            TyK::List(a) => Kept::List(one(self, a)?),
            TyK::Set(a) => Kept::Set(one(self, a)?),
            TyK::Opt(a) => Kept::Opt(one(self, a)?),
            TyK::Iter(a) => Kept::Iter(one(self, a)?),
            TyK::Task(a) => Kept::Task(one(self, a)?),
            TyK::Chan(a) => Kept::Chan(one(self, a)?),
            TyK::Dict(a, b) => Kept::Dict(one(self, a)?, one(self, b)?),
            TyK::Tuple(v) => Kept::Tuple(all(self, v)?),
            TyK::Fn(v, r) => Kept::Fn(all(self, v)?, one(self, r)?),
            TyK::Adt(c, v) => Kept::Adt(c, all(self, v)?),
            TyK::Var(v) if self.t.vars[v as usize].int_lit => Kept::Leaf(TyK::Int(IntK::I64)),
            TyK::Var(_) | TyK::Item(_) | TyK::Never => return None,
            k => Kept::Leaf(k),
        })
    }
    pub fn unkeep(&mut self, k: &Kept) -> Ty {
        let k = match k {
            Kept::Leaf(k) => k.clone(),
            Kept::List(a) => TyK::List(self.unkeep(a)),
            Kept::Set(a) => TyK::Set(self.unkeep(a)),
            Kept::Opt(a) => TyK::Opt(self.unkeep(a)),
            Kept::Iter(a) => TyK::Iter(self.unkeep(a)),
            Kept::Task(a) => TyK::Task(self.unkeep(a)),
            Kept::Chan(a) => TyK::Chan(self.unkeep(a)),
            Kept::Dict(a, b) => TyK::Dict(self.unkeep(a), self.unkeep(b)),
            Kept::Tuple(v) => TyK::Tuple(v.iter().map(|x| self.unkeep(x)).collect()),
            Kept::Fn(v, r) => TyK::Fn(v.iter().map(|x| self.unkeep(x)).collect(), self.unkeep(r)),
            Kept::Adt(c, v) => TyK::Adt(*c, v.iter().map(|x| self.unkeep(x)).collect()),
        };
        self.t.mk(k)
    }

    /// The type that an earlier check of the program found for a variable.
    pub fn hint_of(&mut self, s: &Spot) -> Option<Ty> {
        let k = self.hints.get(s)?.clone();
        Some(self.unkeep(&k))
    }

    /// The program has containers with values of different types: json.Value is the type of such values, whether it imports json or not.
    pub fn want_json(&mut self, fx: &Fx) {
        if !self.modules[fx.module].is_std {
            self.news.insert(Spot::Field(u32::MAX, "$json".into()), Kept::Leaf(TyK::Bool));
        }
    }
    /// The same for a function of the library.
    pub fn need_json(&mut self) {
        self.news.insert(Spot::Field(u32::MAX, "$json".into()), Kept::Leaf(TyK::Bool));
    }
    pub fn wants_json(&self) -> bool {
        self.hints.contains_key(&Spot::Field(u32::MAX, "$json".into()))
    }

    /// Remembers a wider type for the next check of the program. False when that does not help.
    pub fn note_type(&mut self, s: Spot, t: Ty) -> Res<bool> {
        let t = match self.news.get(&s).cloned() {
            Some(old) => {
                let old = self.unkeep(&old);
                self.widest(old, t)?.unwrap_or(t)
            }
            None => t,
        };
        let Some(k) = self.keep(t) else { return Ok(false) };
        if self.hints.get(&s) == Some(&k) {
            return Ok(false);
        }
        self.news.insert(s, k);
        Ok(true)
    }

    /// The smallest type for values of both types; unlike `join` it also looks inside containers.
    pub fn widest(&mut self, a: Ty, b: Ty) -> Res<Option<Ty>> {
        if let Some(j) = self.join(a, b)? {
            return Ok(Some(j));
        }
        Ok(match (self.t.k(a).clone(), self.t.k(b).clone()) {
            (TyK::List(x), TyK::List(y)) => self.widest(x, y)?.map(|j| self.t.list(j)),
            (TyK::Set(x), TyK::Set(y)) => self.widest(x, y)?.map(|j| self.t.mk(TyK::Set(j))),
            (TyK::Dict(k, x), TyK::Dict(l, y)) => match (self.widest(k, l)?, self.widest(x, y)?) {
                (Some(k), Some(v)) => Some(self.t.mk(TyK::Dict(k, v))),
                _ => None,
            },
            (TyK::Opt(x), TyK::Opt(y)) => self.widest(x, y)?.map(|j| self.t.opt(j)),
            (TyK::Opt(x), _) => self.widest(x, b)?.map(|j| self.t.opt(j)),
            (_, TyK::Opt(y)) => self.widest(a, y)?.map(|j| self.t.opt(j)),
            (TyK::Tuple(x), TyK::Tuple(y)) if x.len() == y.len() => {
                let mut v = vec![];
                for (p, q) in x.into_iter().zip(y) {
                    match self.widest(p, q)? {
                        Some(j) => v.push(j),
                        None => return Ok(None),
                    }
                }
                Some(self.t.mk(TyK::Tuple(v)))
            }
            _ => None,
        })
    }

    /// The variable or field that holds the value `e` or the container it is a part of.
    fn root(&self, e: &TE, path: &mut Vec<Step>) -> Option<Root> {
        Some(match &e.k {
            TX::Local(l) => Root::Local(*l),
            TX::Global { id, .. } => Root::Global(*id),
            TX::Field(b, i, _) => Root::Field(b.ty, *i),
            TX::Index(b, _) => {
                let r = self.root(b, path)?;
                path.push(if matches!(self.t.k(b.ty), TyK::Dict(..)) { Step::Val } else { Step::Elem });
                r
            }
            TX::TupleGet(b, k) => {
                let r = self.root(b, path)?;
                path.push(Step::Item(*k as usize));
                r
            }
            TX::Unwrap(b, _) => {
                let r = self.root(b, path)?;
                path.push(Step::Inner);
                r
            }
            _ => return None,
        })
    }

    /// `t` with the part at the end of `path` replaced.
    fn replace_part(&mut self, t: Ty, path: &[Step], new: Ty) -> Option<Ty> {
        let Some((s, rest)) = path.split_first() else { return Some(new) };
        let k = match (self.t.k(t).clone(), s) {
            (TyK::List(x), Step::Elem) => TyK::List(self.replace_part(x, rest, new)?),
            (TyK::Set(x), Step::Elem) => TyK::Set(self.replace_part(x, rest, new)?),
            (TyK::Dict(k, v), Step::Key) => TyK::Dict(self.replace_part(k, rest, new)?, v),
            (TyK::Dict(k, v), Step::Val) => TyK::Dict(k, self.replace_part(v, rest, new)?),
            (TyK::Opt(x), Step::Inner) => TyK::Opt(self.replace_part(x, rest, new)?),
            (TyK::Tuple(mut v), Step::Item(i)) => {
                v[*i] = self.replace_part(v[*i], rest, new)?;
                TyK::Tuple(v)
            }
            (TyK::Adt(c, mut v), Step::Arg(i)) => {
                v[*i] = self.replace_part(v[*i], rest, new)?;
                TyK::Adt(c, v)
            }
            _ => return None,
        };
        Some(self.t.mk(k))
    }

    /// Gives a variable without an annotation a new type for the part at `path`.
    fn retype(&mut self, fx: &Fx, root: Root, path: &[Step], new: Ty) -> Res<bool> {
        match root {
            Root::Local(l) => {
                let have = fx.locals[l as usize].ty;
                let Some(t) = self.replace_part(have, path, new) else { return Ok(false) };
                let t = self.t.resolve(t);
                let def = self.insts[fx.inst as usize].def.clone();
                if let Some(p) = def.params.iter().find(|p| fx.names.get(&p.name) == Some(&l) && l <= def.params.len() as u32) {
                    // the caller made the value: only the constructor's parameters can be declared again
                    let at = def.params.iter().position(|q| q.name == p.name).unwrap();
                    return match (fx.init_of, &p.ty) {
                        (Some(c), None) if at > 0 => {
                            let (c, args) = self.adt(c).unwrap();
                            if args.is_empty() { self.note_type(Spot::Init(c, at - 1), t) } else { Ok(false) }
                        }
                        (_, Some(_)) => {
                            let (m, at) = (fx.module, p.span);
                            self.loosen(m, at)
                        }
                        _ => Ok(false),
                    };
                }
                let Some(d) = fx.decl_of.get(&l).cloned() else { return Ok(false) };
                if fx.annotated.contains(&l) {
                    return self.loosen(fx.module, fx.locals[l as usize].sp);
                }
                if fx.annotated.contains(&l) || !matches!(fx.locals[l as usize].store, Store::Plain | Store::Cell) || self.t.open_var(t).is_some() || self.t.has_item(t) || fx.overrides.get(&d) == Some(&t) {
                    return Ok(false);
                }
                self.retyped.push((d, t));
                Ok(true)
            }
            Root::Global(g) => {
                let x = &self.globals[g as usize];
                if x.fixed {
                    let (m, at) = (x.module, x.span);
                    return self.loosen(m, at);
                }
                let (spot, have) = (Spot::Global(x.module, x.name.clone(), x.nth), x.ty);
                let Some(t) = self.replace_part(have, path, new) else { return Ok(false) };
                self.note_type(spot, t)
            }
            Root::Field(class, i) => {
                let mut decl = class;
                loop {
                    let ci = self.class_inst(decl)?;
                    let Some(p) = self.class_insts[ci].parent else { break };
                    let pi = self.class_inst(p)?;
                    if i as usize >= self.class_insts[pi].fields.len() {
                        break;
                    }
                    decl = p;
                }
                let ci = self.class_inst(decl)?;
                let f = self.class_insts[ci].fields[i as usize].clone();
                let (c, args) = self.adt(decl).unwrap();
                if f.fixed {
                    return self.loosen(f.module, f.span);
                }
                if !args.is_empty() {
                    return Ok(false);
                }
                let Some(t) = self.replace_part(f.ty, path, new) else { return Ok(false) };
                self.note_type(Spot::Field(c, f.name), t)
            }
        }
    }

    /// A value of type `got` is stored in `place`, or in the part of it that `step` names: gives the variable behind it a type for both.
    pub fn widen_place(&mut self, fx: &Fx, place: &TE, step: Option<Step>, got: Ty) -> Res<bool> {
        let mut path = vec![];
        let Some(root) = self.root(place, &mut path) else { return Ok(false) };
        let have = match (self.t.k(place.ty), step) {
            (TyK::List(x) | TyK::Set(x), Some(Step::Elem)) => *x,
            (TyK::Dict(k, _), Some(Step::Key)) => *k,
            (TyK::Dict(_, v), Some(Step::Val)) => *v,
            (TyK::Adt(_, v), Some(Step::Arg(i))) => v[i],
            (_, None) => place.ty,
            _ => return Ok(false),
        };
        // bytes stay bytes: an int that is stored in them is checked when the program runs, see int_as_byte
        let of_bytes = match (&place.k, step) {
            (TX::Index(b, _), None) => matches!(self.t.k(b.ty), TyK::List(_)),
            (_, Some(Step::Elem)) => matches!(self.t.k(place.ty), TyK::List(_)),
            _ => false,
        };
        if of_bytes && self.t.sh(have) == U8 && self.t.is_int(got) {
            return Ok(false);
        }
        let Some(j) = self.widest(have, got)? else { return self.loosen_root(fx, &root) };
        if self.t.resolve(j) == self.t.resolve(have) {
            return Ok(false);
        }
        path.extend(step);
        self.retype(fx, root, &path, j)
    }

    /// A value that does not fit the type `to`: can the variable it comes from have a type that does? A list[int] that is passed as list[float]
    pub fn widen_source(&mut self, fx: &Fx, v: &TE, to: Ty) -> Res<bool> {
        if !matches!(self.t.k(v.ty), TyK::List(_) | TyK::Set(_) | TyK::Dict(..) | TyK::Opt(_) | TyK::Tuple(_)) || self.t.open_var(to).is_some() {
            return Ok(false);
        }
        let mut path = vec![];
        let Some(root) = self.root(v, &mut path) else { return Ok(false) };
        match self.widest(v.ty, to)? {
            Some(j) if self.t.resolve(j) == self.t.resolve(to) => self.retype(fx, root, &path, to),
            _ => Ok(false),
        }
    }

    /// `s = 0.0` and then `s += value[k]` with an f32, in a loop on the graphics card: as in NumPy, a plain number takes the type of what it is calculated with. As a
    /// variable of 64 bits it would make the loop about thirty times slower, on every card for games and for inference. The function is checked again with f32 then.
    /// Not for variables from outside of the loop: a sum over all iterations stays exact. And @gpu(f64=True) says that 64 bits are wanted.
    pub fn is_weak(&self, fx: &Fx, v: &TE) -> Option<Option<LocalId>> {
        if self.t.sh(v.ty) != FLOAT || !self.gpu_loop(fx) {
            return None;
        }
        match v.k {
            TX::Local(l) if fx.weak.contains_key(&l) => Some(Some(l)),
            _ if is_const(v) => Some(None),
            _ => None,
        }
    }
    /// Inside of the parallel loop of an @gpu function, without f64=True
    pub fn gpu_loop(&self, fx: &Fx) -> bool {
        let def = &self.insts[fx.inst as usize].def;
        fx.par.is_some() && def.has_decorator("gpu") && !def.has_decorator("gpu:f64")
    }
    /// The weak variables in an expression that has nothing else but plain numbers
    fn weak_in(fx: &Fx, e: &TE, out: &mut Vec<LocalId>) -> bool {
        match &e.k {
            TX::Int(_) | TX::Float(_) => true,
            TX::Local(l) if fx.weak.contains_key(l) => {
                out.push(*l);
                true
            }
            TX::Neg(x) => Self::weak_in(fx, x, out),
            TX::Bin(_, a, b) | TX::Cond(_, a, b) => Self::weak_in(fx, a, out) && Self::weak_in(fx, b, out),
            TX::Op("min2" | "max2" | "abs", v) => v.iter().all(|x| Self::weak_in(fx, x, out)),
            _ => false,
        }
    }
    pub fn only_weak(fx: &Fx, e: &TE) -> bool {
        Self::weak_in(fx, e, &mut vec![])
    }
    /// Two numbers that are calculated with, or compared
    pub fn numbers_meet(&mut self, fx: &Fx, l: &TE, r: &TE) {
        if self.t.sh(l.ty) == F32 && !is_const(l) {
            self.narrow(fx, r);
        } else if self.t.sh(r.ty) == F32 && !is_const(r) {
            self.narrow(fx, l);
        }
    }
    /// `e` meets an f32. True when the function will be checked again
    pub fn narrow(&mut self, fx: &Fx, e: &TE) -> bool {
        let mut v = vec![];
        if fx.weak.is_empty() || self.t.sh(e.ty) != FLOAT || !Self::weak_in(fx, e, &mut v) || v.is_empty() {
            return false;
        }
        while let Some(l) = v.pop() {
            if let Some(d) = fx.decl_of.get(&l) {
                if !self.retyped.iter().any(|x| x.0 == *d) {
                    self.retyped.push((d.clone(), F32));
                    v.extend(fx.weak.get(&l).copied().flatten());
                }
            }
        }
        true
    }

    /// Annotations are comments in Python. In a .py file one that the program itself contradicts (`def f(x: int)` and f("a"), `next: Node = None`, a function
    /// `-> int` that returns None) is taken away, and the program is checked again as if nobody had written it. In a .cyp file it is an error.
    /// `at`: the name that has the annotation.
    pub fn loosen(&mut self, module: ModId, at: Span) -> Res<bool> {
        Ok(at.line > 0 && self.from_python(module) && self.note_type(Spot::Untrue(module, at.line, at.col), INT)?)
    }
    /// The same for the annotation of a variable or field that gets a value of quite another type
    fn loosen_root(&mut self, fx: &Fx, root: &Root) -> Res<bool> {
        let (m, at) = match root {
            Root::Local(l) => {
                let def = self.insts[fx.inst as usize].def.clone();
                match def.params.iter().find(|p| fx.names.get(&p.name) == Some(l) && *l <= def.params.len() as u32) {
                    Some(p) if p.ty.is_some() => (fx.module, p.span),
                    None if fx.annotated.contains(l) => (fx.module, fx.locals[*l as usize].sp),
                    _ => return Ok(false),
                }
            }
            Root::Global(g) => {
                let x = &self.globals[*g as usize];
                if !x.fixed { return Ok(false) }
                (x.module, x.span)
            }
            Root::Field(class, i) => {
                let ci = self.class_inst(*class)?;
                let f = &self.class_insts[ci].fields[*i as usize];
                if !f.fixed { return Ok(false) }
                (f.module, f.span)
            }
        };
        self.loosen(m, at)
    }
    pub fn from_python(&self, module: ModId) -> bool {
        !self.modules[module].is_std && crate::diag::source_path(self.modules[module].file).ends_with(".py")
    }
    /// For a result: the error, or a new check of the program without the annotation
    pub fn or_loosen<T>(&mut self, r: Res<T>, module: ModId, at: Span) -> Res<T> {
        match r {
            Err(_) if self.loosen(module, at)? => err(at, "restart"),
            r => r,
        }
    }

    /// The place of the result of an instance. The versions for True and False have results of their own.
    pub fn result_spot(&mut self, id: InstId) -> Spot {
        let x = &self.insts[id as usize];
        let (m, at, ps, me) = (x.module, x.def.span, x.params.clone(), x.self_ty);
        let known = x.known.iter().enumerate().filter_map(|(k, v)| v.as_ref().map(|v| format!("{k}={v:?}"))).collect::<Vec<_>>();
        let key = me.into_iter().chain(ps).map(|p| self.t.show(p)).chain(known).collect::<Vec<_>>().join(", ");
        Spot::Result(m, at.line, at.col, key)
    }

    /// The body of a function needs the value of `v` while compiling (the index of a tuple): the parameter it comes from gets one version of
    /// the function for every literal.
    pub fn need_known(&mut self, fx: &Fx, v: &TE) -> Res<bool> {
        let TX::Local(l) = v.k else { return Ok(false) };
        match self.param_spot(fx, l) {
            Some(s) => self.note_type(s, INT),
            None => Ok(false),
        }
    }
    /// `def rows(m, lazy: bool = True)` with `if lazy: return map(...)` and `return [...]`: no type is right for both results. Without the annotation each of the two
    /// constants has its own version of the function anyway; in a .py file, where an annotation is a comment, it does not change that. True when that is news.
    pub fn need_flags(&mut self, fx: &Fx) -> Res<bool> {
        let x = &self.insts[fx.inst as usize];
        let (def, m) = (x.def.clone(), x.module);
        let mut news = false;
        for (k, p) in def.params.iter().enumerate() {
            let flag = match &p.ty {
                Some(TypeExpr { kind: TK::Name(n, _), .. }) => n == "bool",
                Some(TypeExpr { kind: TK::Opt(_), .. }) => true,
                _ => false,
            };
            if flag && !p.star && self.from_python(m) {
                news |= self.note_type(Spot::Known(m, def.span.line, def.span.col, k), INT)?;
            }
        }
        Ok(news)
    }
    /// Was that news for this function? Then only a call tells which version is meant, and there is none for no call.
    pub fn has_flags(&self, m: ModId, def: &FuncDef) -> bool {
        (0..def.params.len()).any(|k| self.hints.contains_key(&Spot::Known(m, def.span.line, def.span.col, k)))
    }
    /// The parameter without annotation that local variable `l` is, here or in the function around this one.
    pub fn param_spot(&self, fx: &Fx, l: LocalId) -> Option<Spot> {
        let x = &self.insts[fx.inst as usize];
        if let Store::Env(i) = fx.locals[l as usize].store {
            return self.items[x.item? as usize].captures[i as usize].param.clone();
        }
        let n = &fx.locals[l as usize].name;
        let k = x.def.params.iter().position(|p| p.name == *n && p.ty.is_none() && !p.star)?;
        if fx.bound.contains(n) || fx.names.get(n) != Some(&l) {
            return None;
        }
        Some(Spot::Known(x.module, x.def.span.line, x.def.span.col, k))
    }
    /// The literals among the arguments that get their own version of a function: True, False and None, and what `need_known` asked for.
    pub fn literals(&mut self, def: &Rc<FuncDef>, module: ModId, skip: usize, args: &[TE]) -> Vec<Option<TX>> {
        let mut out = vec![];
        for (k, (p, a)) in def.params.iter().skip(skip).zip(args).enumerate() {
            let known = |c: &Checker| c.hints.contains_key(&Spot::Known(module, def.span.line, def.span.col, k + skip));
            out.push(match &a.k {
                _ if p.star || p.ty.is_some() && !known(self) => None,
                TX::Bool(_) | TX::None => Some(a.k.clone()),
                TX::Int(_) | TX::Str(_) if known(self) => Some(a.k.clone()),
                TX::Neg(x) if matches!(x.k, TX::Int(_)) && known(self) => Some(a.k.clone()),
                _ => None,
            });
        }
        if out.iter().any(|x| x.is_some()) {
            let key = def_key(def);
            if !self.rebound.contains_key(&key) {
                let mut names = HashSet::new();
                let body = def.body.as_deref().unwrap_or(&[]);
                syntax::bindings(body, &mut |n| {
                    names.insert(n.to_string());
                });
                self.rebound.insert(key, (def.clone(), names));
            }
            let names = &self.rebound[&key].1;
            for (x, p) in out.iter_mut().zip(def.params.iter().skip(skip)) {
                if names.contains(&p.name) {
                    *x = None;
                }
            }
        }
        out
    }

    /// What stands for a value while a check goes on that will be repeated anyway.
    pub fn stand_in(&self, ty: Ty, sp: Span) -> Res<TE> {
        if !self.retyped.is_empty() {
            return err(sp, "restart");
        }
        Ok(te(TX::Op("nullptr", vec![]), ty, sp))
    }
}
