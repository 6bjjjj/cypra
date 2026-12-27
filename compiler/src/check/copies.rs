//! Changes behind a method. A struct is a value, but a program that says `c.place.x = 5`, `m[0][1] += 2` or `c.first().grow(3)` means the struct that the
//! property, the index or the method hands out, as in Python, where that is the object itself. The value that such a method returns is a copy here, and
//! a change of it would be lost without a word.
//!
//! The rule: a method that returns a place hands out this place when the caller changes it. The call uses a version of the method in which every
//! `return self.hidden` has become the change itself, `self.hidden.x = 5; return`. So the method runs once, no setter runs that Python would not call,
//! and it does not matter how deep the place lies. What the program writes behind the method (`m[0][next()] += f()`) goes into it as small functions, so
//! that it is evaluated where Python does it. When a result is no place (a new struct, one in a variable), or when a subclass has its own version of the
//! method, the program is refused and told what to write.
use super::*;
use crate::ast::*;
use crate::diag::{Error, Res, Span};
use super::calls::{ast_args, CallArg, AV};

/// What happens to the place
pub enum Deed<'a> {
    Set(&'a Expr),
    SetTo(TE),
    Aug(BinOp, &'a Expr),
    Call(&'a [Arg]),
}
/// One step on the way from the struct that a method hands out to the place that changes
#[derive(Clone)]
enum Step {
    Attr(String),
    Index(Expr),
    Call(String, Vec<Expr>),
}

/// Where a thing lies that a method of a struct changes
enum Part {
    /// In the struct itself, with its type: a struct or a tuple
    Of(Ty),
    /// Behind a reference (a list, an object of a class), or somewhere else altogether
    Elsewhere,
    /// It starts at the struct, and nobody knows where it leads: a property, a method, an index of its own
    Unknown,
}
fn mk_attr(me: &str, name: &str) -> Expr {
    let sp = Span::default();
    Expr { kind: EK::Attr(Box::new(Expr { kind: EK::Name(me.to_string()), span: sp }), name.to_string()), span: sp }
}

/// Is this struct a copy, so that nobody sees a change of it? In doubt no.
fn is_copy(c: &Checker, e: &TE) -> bool {
    match &e.k {
        TX::Field(b, ..) => c.kind_of(b.ty) == Some(ClassKind::Struct) && is_copy(c, b),
        TX::TupleGet(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::Block(_, b) => is_copy(c, b),
        TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallFn(..) | TX::Cond(..) | TX::Walrus(..) => true,
        // what `pop()` takes out of a list belongs to nobody else, but what these give is still in the dict or a variable
        TX::Op("dict.get" | "dict.get_or" | "dict.value" | "dict.setdefault" | "min2" | "max2", _) => true,
        _ => false,
    }
}

impl Checker {
    /// Does this method change the numbers of the struct itself, not only what its fields point to (as an array of numpy does)?
    fn changes_self(&mut self, ty: Ty, name: &str) -> Res<bool> {
        self.changes_self_in(ty, name, &mut HashSet::new())
    }
    /// `seen`: methods that are being looked at already
    fn changes_self_in(&mut self, ty: Ty, name: &str, seen: &mut HashSet<(Ty, String)>) -> Res<bool> {
        let ty = self.t.sh(ty);
        // (a tuple on the way has no methods that change it)
        if self.kind_of(ty) != Some(ClassKind::Struct) || !seen.insert((ty, name.to_string())) {
            return Ok(false);
        }
        let Some(m) = self.find_method(ty, name)? else { return Ok(false) };
        let (Some(me), Some(body)) = (m.def.params.first().map(|p| p.name.clone()), m.def.body.as_ref()) else { return Ok(false) };
        let (mut targets, mut calls, mut inner) = (vec![], vec![], vec![]);
        fn walk(b: &[Stmt], me: &str, targets: &mut Vec<Expr>, calls: &mut Vec<String>, inner: &mut Vec<Expr>) {
            for s in b {
                match &s.kind {
                    SK::Assign(t, _) | SK::Del(t) => targets.extend(t.iter().cloned()),
                    SK::AugAssign(t, ..) | SK::AnnAssign(t, ..) | SK::For { target: t, .. } => targets.push(t.clone()),
                    _ => {}
                }
                let (mut es, mut bs) = (vec![], vec![]);
                syntax::each_part(s, &mut |e| es.push(e.clone()), &mut |b| bs.push(b.to_vec()));
                while let Some(e) = es.pop() {
                    // `self.move(1)`, and `f = self.move`
                    if let EK::Attr(o, n) = &e.kind {
                        if matches!(&o.kind, EK::Name(o) if o == me) {
                            calls.push(n.clone());
                        }
                    }
                    if let EK::Call(f, a) = &e.kind {
                        match &f.kind {
                            // `self.place.move(1)`
                            EK::Attr(o, _) if !matches!(o.kind, EK::Name(_)) => inner.push((**f).clone()),
                            // `Place.move(self, 1)`
                            EK::Attr(_, n) if a.first().is_some_and(|x| matches!(&x.value.kind, EK::Name(o) if o == me)) => calls.push(n.clone()),
                            // `self.place(1)`, `self(1)`: its `__call__`
                            EK::Name(n) if n == me => calls.push("__call__".into()),
                            EK::Name(n) if (n == "setattr" || n == "delattr") && a.first().is_some_and(|x| matches!(&x.value.kind, EK::Name(o) if o == me)) => {
                                targets.push(a[0].value.clone());
                            }
                            _ => {}
                        }
                    }
                    syntax::each_expr(&e, &mut |x| es.push(x.clone()));
                }
                bs.iter().for_each(|b| walk(b, me, targets, calls, inner));
            }
        }
        walk(body, &me, &mut targets, &mut calls, &mut inner);
        for f in inner {
            let EK::Attr(o, n) = &f.kind else { continue };
            match self.part_of_self(ty, &me, o)? {
                Part::Of(t) if self.changes_self_in(t, n, seen)? => return Ok(true),
                Part::Unknown if self.some_struct_changes(n, seen)? => return Ok(true),
                _ => {}
            }
        }
        for n in calls.clone() {
            // `self.place(1)` where the field is a struct with `__call__`
            if let Part::Of(t) = self.part_of_self(ty, &me, &mk_attr(&me, &n))? {
                if self.changes_self_in(t, "__call__", seen)? {
                    return Ok(true);
                }
            }
        }
        while let Some(t) = targets.pop() {
            match &t.kind {
                EK::Tuple(v) | EK::List(v) => targets.extend(v.iter().cloned()),
                EK::Star(x) | EK::Paren(x) => targets.push((**x).clone()),
                EK::Name(n) if *n == me => return Ok(true),
                EK::Attr(b, _) => match &b.kind {
                    EK::Name(n) if *n == me => return Ok(true),
                    // `self.place.x = 1`, `self.pair[0].x = 1`, `self.maybe!.x = 1`: a change of this struct when all on the way lies in it
                    _ => if matches!(self.part_of_self(ty, &me, b)?, Part::Of(_) | Part::Unknown) {
                        return Ok(true);
                    },
                },
                // self.column[i] = v: a column that is a struct lies in this one
                EK::Index(b, _) => match &b.kind {
                    EK::Name(n) if *n == me => calls.push("__setitem__".into()),
                    _ => match self.part_of_self(ty, &me, b)? {
                        Part::Of(t) if self.changes_self_in(t, "__setitem__", seen)? => return Ok(true),
                        Part::Unknown if self.some_struct_changes("__setitem__", seen)? => return Ok(true),
                        _ => {}
                    },
                },
                _ => {}
            }
        }
        for n in calls {
            if n != name && self.changes_self_in(ty, &n, seen)? {
                return Ok(true);
            }
        }
        Ok(false)
    }

    /// Does some struct of the program have a method of this name that changes it?
    fn some_struct_changes(&mut self, name: &str, seen: &mut HashSet<(Ty, String)>) -> Res<bool> {
        for t in self.class_insts.iter().map(|c| c.ty).collect::<Vec<_>>() {
            if self.kind_of(t) == Some(ClassKind::Struct) && self.changes_self_in(t, name, seen)? {
                return Ok(true);
            }
        }
        Ok(false)
    }

    /// Does a method give back a part of its struct? `return self.pos` does; `return Vec(self.x, 0)` and a variable of the method do not: a change of these reaches nobody, and is refused
    /// where it is written.
    fn hands_out(&mut self, ty: Ty, name: &str) -> Res<Part> {
        let ty = self.t.sh(ty);
        let Some(m) = self.find_method(ty, name)? else { return Ok(Part::Elsewhere) };
        let (Some(me), Some(body)) = (m.def.params.first().map(|p| p.name.clone()), m.def.body.clone()) else { return Ok(Part::Elsewhere) };
        // (methods that ask one another: in doubt a part)
        if self.handing.contains(&(ty, name.to_string())) {
            return Ok(Part::Unknown);
        }
        fn returns(b: &[Stmt], out: &mut Vec<Expr>) {
            for s in b {
                if let SK::Return(Some(e)) | SK::Yield(Some(e)) = &s.kind {
                    out.push(e.clone());
                }
                syntax::each_part(s, &mut |_| {}, &mut |b| returns(b, out));
            }
        }
        let mut all = vec![];
        returns(&body, &mut all);
        self.handing.push((ty, name.to_string()));
        let mut hit = Ok(false);
        for e in &all {
            hit = self.part_of_self(ty, &me, e).map(|p| !matches!(p, Part::Elsewhere));
            if !matches!(hit, Ok(false)) {
                break;
            }
        }
        self.handing.pop();
        Ok(if hit? { Part::Unknown } else { Part::Elsewhere })
    }

    /// Where does `self.a.b[0]!` lie?
    fn part_of_self(&mut self, ty: Ty, me: &str, e: &Expr) -> Res<Part> {
        let (b, how) = match &e.kind {
            EK::Name(n) => return Ok(if n == me { Part::Of(ty) } else { Part::Elsewhere }),
            EK::Paren(x) | EK::Unwrap(x) => return self.part_of_self(ty, me, x),
            EK::Attr(b, f) => (b, Err(f)),
            EK::Index(b, i) => (b, Ok(i)),
            // `(self.a if c else self.b)`
            EK::Cond(x, y, z) => {
                for e in [x, y, z] {
                    if !matches!(self.part_of_self(ty, me, e)?, Part::Elsewhere) {
                        return Ok(Part::Unknown);
                    }
                }
                return Ok(Part::Elsewhere);
            }
            // what a method hands out may be a part of the struct
            EK::Call(f, _) => {
                return Ok(match &f.kind {
                    EK::Attr(o, n) => match self.part_of_self(ty, me, o)? {
                        Part::Of(t) => self.hands_out(t, n)?,
                        other => other,
                    },
                    _ => Part::Elsewhere,
                });
            }
            _ => return Ok(Part::Elsewhere),
        };
        let t = match self.part_of_self(ty, me, b)? {
            Part::Of(t) => t,
            other => return Ok(other),
        };
        let part = match (how, self.t.k(t).clone()) {
            (Err(f), _) if self.kind_of(t) == Some(ClassKind::Struct) => {
                let ci = self.class_inst(t)?;
                match self.class_insts[ci].fields.iter().find(|x| x.name == *f).map(|x| x.ty) {
                    Some(t) => t,
                    None => return self.hands_out(t, f), // a property
                }
            }
            (Ok(i), TyK::Tuple(v)) => match &i.kind {
                EK::Int(k) if (*k as usize) < v.len() => v[*k as usize],
                _ => return Ok(Part::Unknown),
            },
            (Ok(_), _) if self.kind_of(t) == Some(ClassKind::Struct) => return self.hands_out(t, "__getitem__"),
            _ => return Ok(Part::Elsewhere),
        };
        // (an optional struct that a test has made sure of)
        let part = self.t.resolve(part);
        let part = if let TyK::Opt(x) = *self.t.k(part) { self.t.resolve(x) } else { part };
        Ok(if self.kind_of(part) == Some(ClassKind::Struct) || matches!(self.t.k(part), TyK::Tuple(_)) { Part::Of(part) } else { Part::Elsewhere })
    }

    /// Would an assignment to `target` change a copy of a struct?
    fn into_copy(&mut self, fx: &mut Fx, target: &Expr) -> Res<bool> {
        let (EK::Index(b, _) | EK::Attr(b, _)) = &target.kind else { return Ok(false) };
        if !matches!(b.kind, EK::Index(..) | EK::Attr(..) | EK::Call(..) | EK::Paren(..)) {
            return Ok(false);
        }
        if matches!(b.kind, EK::Attr(..)) && (self.module_of(fx, b).is_some() || self.class_of(fx, b).is_some()) {
            return Ok(false);
        }
        let v = self.value(fx, b, None)?;
        if self.kind_of(v.ty) != Some(ClassKind::Struct) || !is_copy(self, &v) {
            return Ok(false);
        }
        let how = match &target.kind {
            EK::Index(..) => "__setitem__".to_string(),
            EK::Attr(_, n) => format!("{n}.setter"),
            _ => unreachable!(),
        };
        // a field that is stored to directly, or a method that changes the fields
        let field = matches!(target.kind, EK::Attr(..)) && self.find_method(v.ty, &how)?.is_none();
        Ok(field || self.changes_self(v.ty, &how)?)
    }
    /// `target = v` and `target op= v` for such a target
    pub fn behind_method(&mut self, fx: &mut Fx, target: &Expr, deed: Deed, sp: Span) -> Res<Option<Vec<TS>>> {
        if !self.into_copy(fx, target)? {
            return Ok(None);
        }
        let (EK::Index(b, _) | EK::Attr(b, _)) = &target.kind else { unreachable!() };
        let last = match &target.kind {
            EK::Index(_, i) => Step::Index((**i).clone()),
            EK::Attr(_, n) => Step::Attr(n.clone()),
            _ => unreachable!(),
        };
        // the value of an assignment comes before everything else
        let mut pre = vec![];
        let first;
        let deed = match deed {
            Deed::Set(v) if !is_literal(v) => {
                let v = self.value(fx, v, None)?;
                first = self.bind(fx, v, &mut pre)?;
                Deed::Set(&first)
            }
            Deed::SetTo(v) => {
                first = self.bind(fx, v, &mut pre)?;
                Deed::Set(&first)
            }
            d => d,
        };
        let r = self.change(fx, b, last, deed, sp)?;
        pre.push(TS { k: SX::Expr(r), sp });
        Ok(Some(pre))
    }
    /// `m[0].grow(3)`: a method that changes the struct itself, called on a copy
    pub fn method_on_copy(&mut self, fx: &mut Fx, f: &Expr, args: &[Arg], sp: Span) -> Res<Option<TE>> {
        let EK::Attr(b, m) = &f.kind else { return Ok(None) };
        // `(b := S(1)).grow(3)` changes the value of the expression, not the variable
        if let EK::Walrus(_, x) = &b.kind {
            let t = self.value(fx, x, None)?.ty;
            if self.kind_of(t) == Some(ClassKind::Struct) && self.changes_self(t, m)? {
                return Err(self.lost(t, sp, "it is the value of ':=', not the variable"));
            }
            return Ok(None);
        }
        if !matches!(b.kind, EK::Index(..) | EK::Attr(..) | EK::Call(..) | EK::Paren(..) | EK::Unwrap(..)) {
            return Ok(None);
        }
        let v = self.value(fx, b, None)?;
        if self.kind_of(v.ty) != Some(ClassKind::Struct) || !is_copy(self, &v) || !self.changes_self(v.ty, m)? || self.makes_new(&v) {
            return Ok(None);
        }
        self.change(fx, b, Step::Attr(m.clone()), Deed::Call(args), sp).map(Some)
    }
    fn lost(&self, t: Ty, sp: Span, why: &str) -> Error {
        Error::new(sp, format!("this would change a copy of a {}, and nobody would see it: {why}", self.t.show(t)))
            .hint("a struct is a value: keep it in a variable, change it there, and store it where it belongs; or write it as a class")
    }

    /// The part of `e` that is a call of a method which hands out a struct, the first one from the left. `steps` gets the way from there on.
    fn handed_out(&mut self, fx: &mut Fx, e: &Expr, steps: &mut Vec<Step>) -> Res<Option<Expr>> {
        let (o, step) = match &e.kind {
            EK::Paren(x) => return self.handed_out(fx, x, steps),
            EK::Attr(o, n) => (o, Step::Attr(n.clone())),
            EK::Index(o, i) => (o, Step::Index((**i).clone())),
            EK::Call(f, a) => match &f.kind {
                EK::Attr(o, m) if a.iter().all(|x| x.name.is_none() && !x.star) => (o, Step::Call(m.clone(), a.iter().map(|x| x.value.clone()).collect())),
                _ => return Ok(None),
            },
            _ => return Ok(None),
        };
        if matches!(o.kind, EK::Attr(..) | EK::Name(_)) && (self.module_of(fx, o).is_some() || self.class_of(fx, o).is_some()) {
            return Ok(None);
        }
        let v = self.value(fx, o, None)?;
        if matches!(self.kind_of(v.ty), Some(ClassKind::Struct)) || matches!(self.t.k(v.ty), TyK::Tuple(_)) {
            if is_copy(self, &v) {
                let r = self.handed_out(fx, o, steps)?;
                steps.push(step);
                return Ok(r);
            }
        }
        Ok(self.adt(v.ty).is_some().then(|| e.clone()))
    }

    /// Calls the version of the method behind `b` that does `deed` to the place `b.steps.last`.
    fn change(&mut self, fx: &mut Fx, b: &Expr, last: Step, deed: Deed, sp: Span) -> Res<TE> {
        let ty = self.value(fx, b, None)?.ty;
        let mut steps = vec![];
        let Some(p) = self.handed_out(fx, b, &mut steps)? else { return Err(self.lost(ty, b.span, "it is the result of a function or of a calculation")) };
        steps.push(last);
        let none: Vec<Arg> = vec![];
        let index;
        let (o, name, own): (&Expr, &str, &[Arg]) = match &p.kind {
            EK::Attr(o, n) => (o, n, &none),
            EK::Index(o, i) => {
                index = [Arg { name: None, star: false, value: (**i).clone() }];
                (o, "__getitem__", &index)
            }
            EK::Call(f, a) => match &f.kind {
                EK::Attr(o, m) => (o, m, a),
                _ => unreachable!(),
            },
            _ => unreachable!(),
        };
        let recv = self.value(fx, o, None)?;
        let (class, _) = self.adt(recv.ty).expect("a class or struct");
        let Some(m) = self.find_method(recv.ty, name)? else { return Err(self.lost(ty, b.span, "it is the result of a calculation")) };
        if self.is_virtual(class, name) {
            return Err(self.lost(ty, b.span, &format!("a subclass has a {name} of its own")));
        }
        let plain = m.def.decorators.iter().all(|d| matches!(d.0.as_str(), "property" | "inline" | "noinline")) && !m.def.is_gen && !m.def.params.iter().any(|p| p.star || p.special());
        let body = m.def.body.clone().unwrap_or_default();
        let me = m.def.params.first().map(|p| p.name.clone()).unwrap_or_default();
        let mut bound: HashSet<String> = m.def.params.iter().map(|p| p.name.clone()).collect();
        let mut again = false;
        syntax::bindings(&body, &mut |n| {
            again |= n == me;
            bound.insert(n.to_string());
        });
        if !plain || again || !only_plain(&body) {
            return Err(self.lost(ty, b.span, &format!("{name} is not a simple method")));
        }
        let (mut key, mut params, mut given): (String, Vec<Param>, Vec<CallArg>) = (format!("$into {name}"), vec![], vec![]);
        let mut later = |c: &mut Checker, fx: &mut Fx, e: &Expr| -> Res<Expr> {
            if is_literal(e) {
                key += &format!(" {:?}", e.kind);
                return Ok(e.clone());
            }
            let n = format!("$p{}", params.len());
            params.push(Param { name: n.clone(), ty: None, default: None, star: false, span: e.span, only: 2 });
            if let EK::Call(f, a) = &e.kind {
                if let (EK::Name(p), true) = (&f.kind, a.is_empty()) {
                    if p.starts_with("$p") {
                        // one of these functions, in a method that calls itself or another one that hands out a struct: it goes on as it is
                        key += " $()";
                        given.push(CallArg { name: Some(n.clone()), star: false, v: AV::Te(c.value(fx, f, None)?), sp: e.span });
                        return Ok(mk_expr(EK::Call(Box::new(name_expr(&n, e.span)), vec![]), e.span));
                    }
                }
            }
            let v = c.value(fx, e, None)?;
            let now = c.settled(fx, &v);
            let v = if now { v } else {
                if has_walrus(e) {
                    return Err(Error::new(e.span, format!("':=' behind {name}, which hands out a struct, is not supported")).hint("give the variable its value in a statement of its own"));
                }
                let f = FuncDef {
                    name: "<lambda>".into(), tparams: vec![], params: vec![], ret: None, body: Some(vec![Stmt { kind: SK::Return(Some(e.clone())), span: e.span }]),
                    decorators: vec![], is_gen: false, is_lambda: true, ext: None, span: e.span,
                };
                c.make_item(fx, &Rc::new(f), e.span)?
            };
            key += if now { " $" } else { " $()" };
            given.push(CallArg { name: Some(n.clone()), star: false, v: AV::Te(v), sp: e.span });
            let n = name_expr(&n, e.span);
            Ok(if now { n } else { mk_expr(EK::Call(Box::new(n), vec![]), e.span) })
        };
        let mut way = vec![];
        for s in steps {
            way.push(match s {
                Step::Attr(n) => Step::Attr(n),
                Step::Index(i) => Step::Index(later(self, fx, &i)?),
                Step::Call(n, a) => Step::Call(n, a.iter().map(|x| later(self, fx, x)).collect::<Res<_>>()?),
            });
        }
        let (mut value, mut op, mut call) = (None, None, None);
        match deed {
            Deed::Set(v) => value = Some(later(self, fx, v)?),
            Deed::SetTo(_) => unreachable!(),
            Deed::Aug(o, v) => {
                op = Some(o);
                value = Some(later(self, fx, v)?);
            }
            Deed::Call(a) => {
                if let Some(x) = a.iter().find(|x| x.star) {
                    return Err(self.lost(ty, x.value.span, "the arguments are not known here"));
                }
                call = Some(a.iter().map(|x| Ok(Arg { name: x.name.clone(), star: false, value: later(self, fx, &x.value)? })).collect::<Res<Vec<_>>>()?);
            }
        }
        for s in &way {
            match s {
                Step::Attr(n) => key += &format!(" .{n}"),
                Step::Index(_) => key += " []",
                Step::Call(n, a) => key += &format!(" .{n}/{}", a.len()),
            }
        }
        key += &format!(" {:?} {}", op, call.is_some());
        if !self.into.contains_key(&(m.owner, key.clone())) {
            let done = |r: &Expr| -> Vec<Stmt> {
                let mut t = r.clone();
                for s in &way {
                    t = match s {
                        Step::Attr(n) => mk_expr(EK::Attr(Box::new(t), n.clone()), sp),
                        Step::Index(i) => mk_expr(EK::Index(Box::new(t), Box::new(i.clone())), sp),
                        Step::Call(n, a) => mk_expr(EK::Call(Box::new(mk_expr(EK::Attr(Box::new(t), n.clone()), sp)), a.iter().map(|x| Arg { name: None, star: false, value: x.clone() }).collect()), sp),
                    };
                }
                let st = |kind| Stmt { kind, span: sp };
                match (&call, op) {
                    (Some(a), _) => vec![st(SK::Return(Some(mk_expr(EK::Call(Box::new(t), a.clone()), sp))))],
                    (_, Some(o)) => vec![st(SK::AugAssign(t, o, value.clone().unwrap())), st(SK::Return(None))],
                    _ => vec![st(SK::Assign(vec![t], value.clone().unwrap())), st(SK::Return(None))],
                }
            };
            let mut body = body;
            bound.remove(&me);
            if !hand_out(&mut body, &|r| is_ours(r, &me, &bound), &done) {
                return Err(self.lost(ty, b.span, &format!("{name} returns a struct that is not a part of anything")));
            }
            let mut def = (*m.def).clone();
            def.body = Some(body);
            def.ret = call.is_none().then(|| TypeExpr { kind: TK::Name("None".into(), vec![]), span: sp });
            def.decorators.retain(|d| d.0 != "property");
            def.params.extend(params);
            self.into.insert((m.owner, key.clone()), classes::Method { owner: m.owner, def: Rc::new(def), module: m.module });
        }
        let mut args = ast_args(own);
        args.extend(given);
        self.method_call_args(fx, recv, &key, args, None, sp)
    }

    /// Does this call always make a new object, which nobody else has?
    fn makes_new(&self, e: &TE) -> bool {
        let TX::Call(i, _) = &e.k else { return false };
        let i = &self.insts[*i as usize];
        fn returns<'a>(b: &'a [Stmt], out: &mut Vec<Option<&'a Expr>>) {
            for s in b {
                if let SK::Return(e) = &s.kind {
                    out.push(e.as_ref());
                }
                syntax::each_part(s, &mut |_| {}, &mut |b| returns(b, out));
            }
        }
        let mut all = vec![];
        returns(i.def.body.as_deref().unwrap_or(&[]), &mut all);
        !all.is_empty() && all.iter().all(|e| {
            let Some(EK::Call(f, _)) = e.map(|e| &e.kind) else { return false };
            matches!(&f.kind, EK::Name(n) if matches!(self.lookup(i.module, n), Some(Sym::Class(_))))
        })
    }
}

/// Statements in which a `return` can be replaced: nothing runs behind it (`finally`, `with`), and there is no `yield`.
fn only_plain(b: &[Stmt]) -> bool {
    b.iter().all(|s| {
        let mut ok = !matches!(s.kind, SK::Try { .. } | SK::With(..) | SK::Yield(_) | SK::YieldFrom(_) | SK::Def(_) | SK::Class(_));
        syntax::each_part(s, &mut |_| {}, &mut |b| ok &= only_plain(b));
        ok
    })
}
fn has_walrus(e: &Expr) -> bool {
    let mut hit = matches!(e.kind, EK::Walrus(..));
    syntax::each_expr(e, &mut |x| hit |= has_walrus(x));
    hit
}
pub fn is_literal(e: &Expr) -> bool {
    match &e.kind {
        EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bool(_) | EK::None => true,
        EK::Un(UnOp::Neg, x) => matches!(x.kind, EK::Int(_) | EK::Float(_)),
        EK::List(v) | EK::Tuple(v) => v.iter().all(is_literal),
        EK::Dict(v) => v.is_empty(),
        _ => false,
    }
}
/// Is this result a part of the object, or of something else that lives on: `self.xs[i]`, `TABLE[k].place`? Not a variable of the method, which may be a copy.
fn is_ours(e: &Expr, me: &str, bound: &HashSet<String>) -> bool {
    match &e.kind {
        EK::Paren(x) => is_ours(x, me, bound),
        EK::Attr(b, _) | EK::Index(b, _) => match &b.kind {
            EK::Name(n) => n == me || !bound.contains(n),
            _ => is_ours(b, me, bound),
        },
        EK::Call(f, _) => matches!(&f.kind, EK::Attr(b, _) if matches!(&b.kind, EK::Name(n) if n == me) || is_ours(b, me, bound)),
        _ => false,
    }
}
/// Puts `done(place)` in the place of every `return place`; false when one returns something else.
fn hand_out(b: &mut Vec<Stmt>, ours: &dyn Fn(&Expr) -> bool, done: &dyn Fn(&Expr) -> Vec<Stmt>) -> bool {
    fn one(e: &Expr, sp: Span, ours: &dyn Fn(&Expr) -> bool, done: &dyn Fn(&Expr) -> Vec<Stmt>) -> Option<Vec<Stmt>> {
        match &e.kind {
            EK::Paren(x) => one(x, sp, ours, done),
            EK::Cond(c, x, y) => Some(vec![Stmt { kind: SK::If((**c).clone(), one(x, sp, ours, done)?, one(y, sp, ours, done)?), span: sp }]),
            _ if ours(e) => Some(done(e)),
            _ => None,
        }
    }
    let mut out = vec![];
    for mut s in std::mem::take(b) {
        let ok = match &mut s.kind {
            SK::Return(Some(e)) => match one(e, s.span, ours, done) {
                Some(v) => {
                    out.extend(v);
                    continue;
                }
                None => return false,
            },
            SK::Return(None) => return false,
            SK::If(_, x, y) | SK::While(_, x, y) | SK::For { body: x, orelse: y, .. } => hand_out(x, ours, done) && hand_out(y, ours, done),
            SK::Match(_, cases) => cases.iter_mut().all(|c| hand_out(&mut c.body, ours, done)),
            _ => true,
        };
        if !ok {
            return false;
        }
        out.push(s);
    }
    *b = out;
    true
}
