//! After all reachable code is checked: support code for generated helpers, unused functions, defaults for literals.
use super::*;

fn untold(name: &str, sp: Span) -> Error {
    Error::new(sp, format!("cannot infer the type argument of '{name}', and here it is shown")).hint(format!("write the type, e.g. '{name}[int]()'"))
}

impl Checker {
    /// Checks everything that is only needed later, until nothing new appears.
    pub fn finish(&mut self, test: bool) -> Res<()> {
        for g in &mut self.globals {
            g.ready = false; // helpers may run at any time: verify globals when they are read
        }
        for m in 0..self.modules.len() {
            for g in 0..self.globals.len() {
                if self.modules[m].is_std && self.globals[g].module == m {
                    self.globals[g].ready = true;
                }
            }
        }
        if test {
            let entry = *self.order.last().unwrap();
            for (n, f, m) in std::mem::take(&mut self.pending_tests) {
                if m != entry {
                    continue; // imported modules have their own test runs
                }
                let i = self.instantiate(None, &f, m, None, None, vec![], HashMap::new(), f.span)?;
                self.tests.push((n, i));
            }
        }
        self.unused()?;
        self.settle_deferred(None, true)?;
        for t in std::mem::take(&mut self.late_classes) {
            self.class_inst(t)?;
        }
        self.settle_late_fields();
        let (mut done, mut open, mut closed) = (0, vec![], false);
        loop {
            while done < self.needs.len() {
                let (n, t, sp, inst) = self.needs[done];
                done += 1;
                let t = self.t.settle(t);
                if self.t.open_var(t).is_some() {
                    open.push((n, t, sp, inst)); // what stays open is reported by `resolve_all`
                    continue;
                }
                if let Err(e) = self.provide(n, t, sp) {
                    return Err(self.trail(e, inst));
                }
            }
            if self.offer_again()? {
                continue;
            }
            if !self.settle_open_classes(&open)? && (std::mem::replace(&mut closed, true) || !self.close_generators()?) {
                break;
            }
            self.needs.append(&mut open);
        }
        self.resolve_all()
    }

    /// Classes that the program creates although nothing in it settles their type arguments, like `Queue().empty()`. No value of such a type ever exists, so
    /// every type gives the same program, and they become `int`, like the elements of an empty list. This happens after everything else has been checked and
    /// before the end, because the class needs its own versions in the tables of virtual calls, and its own __repr__, __eq__ and __hash__, as any other class.
    /// Refused is only what shows the type that was taken. Returns whether there was such a class.
    fn settle_open_classes(&mut self, needs: &[(Need, Ty, Span, Option<InstId>)]) -> Res<bool> {
        let mut live: Vec<InstId> = self.reachable().into_iter().collect();
        live.sort();
        let mut made: Vec<(Ty, Span, InstId)> = vec![];
        for i in &live {
            crate::cgen::walk::deep(&self.insts[*i as usize].body.stmts, &mut |e| if let TX::New(..) = e.k { made.push((e.ty, e.sp, *i)) }, &mut |_| {});
        }
        let mut seen = HashSet::new();
        made.retain_mut(|(t, ..)| {
            *t = self.t.settle(*t);
            self.t.open_var(*t).is_some() && seen.insert(*t)
        });
        if made.is_empty() {
            return Ok(false);
        }
        // a version of a method may be what settles the type: `self.items.append("x")`
        for (t, ..) in &made {
            for v in 0..self.virts.len() {
                let t = self.t.resolve(*t);
                if self.t.open_var(t).is_none() {
                    break;
                }
                let recv = self.t.resolve(self.virts[v].recv);
                if self.kind_of(t) == Some(ClassKind::Class) && self.is_below(t, recv)? {
                    let before: Vec<Option<Ty>> = self.t.vars.iter().map(|x| x.bound).collect();
                    if self.add_version(v as u32, t).is_err() {
                        self.t.vars.iter_mut().zip(before).for_each(|(x, b)| x.bound = b);
                    }
                }
            }
        }
        let live: HashSet<InstId> = live.into_iter().collect();
        for (_, t, sp, inst) in needs.iter().filter(|n| matches!(n.0, Need::Show) && n.3.is_none_or(|i| live.contains(&i))) {
            if let Some(name) = self.shown_with_type(*t)? {
                return Err(self.trail(untold(&name, *sp), *inst));
            }
        }
        // (`type(x).__name__` has no type arguments, and the library cuts them off by itself)
        for i in live.iter().filter(|i| !self.modules[self.insts[**i as usize].module].is_std) {
            let (mut names, mut cut) = (vec![], HashSet::new());
            crate::cgen::walk::deep(&self.insts[*i as usize].body.stmts, &mut |e| match &e.k {
                TX::Op("typename", v) => names.push((v[0].ty, e.sp)),
                TX::Call(f, a) if self.insts[*f as usize].name == "_bare_name" => cut.extend(a.iter().map(|x| (x.sp.line, x.sp.col))),
                _ => {}
            }, &mut |_| {});
            for (t, sp) in names {
                let t = self.t.resolve(t);
                if let (Some(_), Some((c, _)), false) = (self.t.open_var(t), self.adt(t), cut.contains(&(sp.line, sp.col))) {
                    let name = self.class_def(c).name.clone();
                    return Err(self.trail(untold(&name, sp), Some(*i)));
                }
            }
        }
        for (t, ..) in &made {
            let mut t = self.t.settle(*t);
            while let Some(v) = self.t.open_var(t) {
                let none = matches!(self.t.vars[v as usize].what, "optional value" | "literal None");
                self.t.vars[v as usize].bound = Some(if none { PTR } else { INT });
                self.t.vars[v as usize].guess = true;
                t = self.t.settle(t);
            }
        }
        for (t, sp, i) in made {
            let t = self.t.resolve(t);
            if let Err(e) = self.class_inst(t) {
                let name = self.class_def(self.adt(t).unwrap().0).name.clone();
                return Err(self.trail(e.note(format!("nothing in the program settles the type argument of '{name}', so it is int here"), sp), Some(i)));
            }
        }
        Ok(true)
    }

    /// Offers classes to the virtual calls whose receiver had an open type before. Returns whether one of them needed a version.
    fn offer_again(&mut self) -> Res<bool> {
        let mut found = false;
        for (v, ty) in std::mem::take(&mut self.undecided) {
            let recv = self.t.resolve(self.virts[v as usize].recv);
            if self.is_below(ty, recv)? {
                self.add_version(v, ty)?;
                found = true;
            } else if self.t.open_var(recv).is_some() {
                self.undecided.push((v, ty));
            }
        }
        Ok(found)
    }

    /// Is `a` the class `b` or below it? Unlike `is_sub` this never ties two open types together.
    pub fn is_below(&mut self, a: Ty, b: Ty) -> Res<bool> {
        let (a, b) = (self.t.resolve(a), self.t.resolve(b));
        if a == b {
            return Ok(true);
        }
        if self.adt(a).is_none() || !matches!(self.kind_of(a), Some(ClassKind::Class | ClassKind::Trait)) {
            return Ok(false);
        }
        let i = self.class_inst(a)?;
        let ups: Vec<Ty> = self.class_insts[i].parent.into_iter().chain(self.class_insts[i].traits.clone()).collect();
        for u in ups {
            if self.is_below(u, b)? {
                return Ok(true);
            }
        }
        Ok(false)
    }

    /// The first class with an open type inside `t` that is shown as `Name[type](...)`, because it does not say itself how
    fn shown_with_type(&mut self, t: Ty) -> Res<Option<String>> {
        let t = self.t.resolve(t);
        if self.t.open_var(t).is_none() {
            return Ok(None);
        }
        let inside: Vec<Ty> = match self.t.k(t).clone() {
            TyK::List(x) | TyK::Opt(x) | TyK::Set(x) => vec![x],
            TyK::Dict(k, v) => vec![k, v],
            TyK::Tuple(v) => v,
            TyK::Adt(c, _) => {
                let own = self.find_method(t, "__repr__")?.is_some() || self.find_method(t, "__str__")?.is_some();
                return Ok((!own).then(|| self.class_def(c).name.clone()));
            }
            _ => vec![],
        };
        for x in inside {
            if let Some(n) = self.shown_with_type(x)? {
                return Ok(Some(n));
            }
        }
        Ok(None)
    }

    /// Fully annotated functions and methods of the user's modules are checked even when nobody calls them.
    fn unused(&mut self) -> Res<()> {
        for m in 0..self.modules.len() {
            if self.modules[m].is_std {
                continue;
            }
            let stmts = self.modules[m].stmts.clone();
            for s in stmts.iter() {
                match &s.kind {
                    SK::Def(f) if self.has_flags(m, f) => {}
                    SK::Def(f) if f.tparams.is_empty() && f.body.is_some() && f.params.iter().all(|p| p.typed() && p.only != 3) => {
                        let env = HashMap::new();
                        let mut ps = vec![];
                        for p in &f.params {
                            let t = self.resolve_type(p.ty.as_ref().unwrap(), m, &env)?;
                            ps.push(if p.star { self.t.list(t) } else { t });
                        }
                        self.instantiate(None, f, m, None, None, ps, HashMap::new(), f.span)?;
                    }
                    SK::Class(c) if c.tparams.is_empty() => {
                        let Some(Sym::Class(id)) = self.modules[m].names.get(&c.name).cloned() else { continue };
                        let ty = self.t.mk(TyK::Adt(id, vec![]));
                        self.class_inst(ty)?;
                        for f in &c.methods {
                            let skip = !f.has_decorator("staticmethod") as usize;
                            if f.params.len() < skip || f.name == "__init__" || f.body.is_none() || !f.tparams.is_empty() || self.has_flags(m, f) || f.params.iter().skip(skip).any(|p| !p.typed() || p.only == 3) {
                                continue;
                            }
                            let env = HashMap::new();
                            let mut ps = vec![];
                            for p in &f.params[skip..] {
                                let t = self.resolve_type(p.ty.as_ref().unwrap(), m, &env)?;
                                ps.push(if p.star { self.t.list(t) } else { t });
                            }
                            let cls = attrs::cls_name(f).map(|n| (n.to_string(), ty)).into_iter().collect();
                            self.instantiate(None, f, m, Some(ty), None, ps, cls, f.span)?;
                        }
                    }
                    _ => {}
                }
            }
        }
        Ok(())
    }

    fn dunder(&mut self, t: Ty, name: &'static str, params: Vec<Ty>, ret: Ty, sp: Span) -> Res<bool> {
        if self.dunders.contains_key(&(t, name)) {
            return Ok(true);
        }
        // the version of the object that is asked, where subclasses have their own
        let hidden = self.hidden_dunder(t, name)?;
        let Some(m) = self.find_method(t, hidden.as_deref().unwrap_or(name))? else { return Ok(false) };
        if m.def.body.is_none() {
            return Ok(false);
        }
        let i = if hidden.is_some() { self.version(&m, params, sp)? } else { self.instantiate(None, &m.def, m.module, Some(m.owner), None, params, HashMap::new(), sp)? };
        let r = self.insts[i as usize].ret;
        if !self.insts[i as usize].raises && !self.t.unify(r, ret) {
            return err(m.def.span, format!("{name} must return {}", self.t.show(ret)));
        }
        self.dunders.insert((t, name), i);
        Ok(true)
    }

    /// Do values of this type have an order?
    pub fn ordered(&mut self, t: Ty) -> bool {
        let t = self.t.resolve(t);
        match self.t.k(t).clone() {
            TyK::Bool | TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Str | TyK::Py => true,
            TyK::List(x) => self.ordered(x),
            TyK::Tuple(v) => v.into_iter().next().is_none_or(|x| self.ordered(x)),
            TyK::Adt(..) => self.find_method(t, "__lt__").is_ok_and(|m| m.is_some()),
            _ => false,
        }
    }

    /// Makes sure values of type `t` can be shown, compared or hashed by generated code.
    fn provide(&mut self, n: Need, t: Ty, sp: Span) -> Res<()> {
        let t = self.t.resolve(t);
        if self.need_done.insert((n, t), ()).is_some() {
            return Ok(());
        }
        if n == Need::Copy {
            let memo = self.t.mk(TyK::Dict(STR, STR));
            self.provide(Need::Hash, STR, sp)?;
            for k in 0..self.class_insts.len() {
                let u = self.class_insts[k].ty;
                let own = self.adt(u).is_some_and(|(c, _)| !self.modules[self.classes[c as usize].module].is_std) && self.kind_of(u) == Some(ClassKind::Class);
                if own {
                    let r = self.t.var(sp, "copy");
                    self.dunder(u, "__deepcopy__", vec![memo], r, sp)?;
                }
            }
            return Ok(());
        }
        if matches!(n, Need::ToPy | Need::FromPy) {
            let to = n == Need::ToPy;
            let parts = match self.t.k(t).clone() {
                TyK::Fn(_, r) => vec![r],
                _ => self.t.children(t),
            };
            if to && parts.into_iter().any(|x| { let x = self.t.resolve(x); matches!(self.t.k(x), TyK::Fn(..)) }) {
                return Err(Error::new(sp, format!("a value of type {} cannot be passed to Python", self.t.show(t))).hint("a function can only be passed on its own"));
            }
            return match self.t.k(t).clone() {
                TyK::Bool | TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Str | TyK::Py => Ok(()),
                TyK::Unit | TyK::Never if to => Ok(()),
                TyK::List(x) | TyK::Opt(x) => self.provide(n, x, sp),
                TyK::Tuple(v) => v.into_iter().try_for_each(|x| self.provide(n, x, sp)),
                TyK::Set(x) => {
                    self.provide(Need::Hash, x, sp)?;
                    self.provide(n, x, sp)
                }
                TyK::Dict(k, v) => {
                    self.provide(Need::Hash, k, sp)?;
                    self.provide(n, k, sp)?;
                    self.provide(n, v, sp)
                }
                TyK::Fn(ps, r) if to => {
                    ps.into_iter().try_for_each(|x| self.provide(Need::FromPy, x, sp))?;
                    self.provide(Need::ToPy, r, sp)
                }
                TyK::Adt(..) if to => Err(Error::new(sp, format!("a value of type {} cannot be passed to Python", self.t.show(t))).hint("pass its fields, a tuple, or a dict")),
                TyK::Iter(_) if to => Err(Error::new(sp, format!("a value of type {} cannot be passed to Python", self.t.show(t))).hint("pass list(x)")),
                _ if to => err(sp, format!("a value of type {} cannot be passed to Python", self.t.show(t))),
                _ => Err(Error::new(sp, format!("a Python object cannot be converted to {}", self.t.show(t))).hint("read its parts one by one, for example C(float(x.a), str(x.b))")),
            };
        }
        if n == Need::Hash {
            // tables compare keys and mention them in KeyError
            self.provide(Need::Eq, t, sp)?;
            self.provide(Need::Show, t, sp)?;
        }
        let fail = |c: &Checker, why: &str| -> Res<()> { err(sp, format!("a value of type {} {why}", c.t.show(t))) };
        match self.t.k(t).clone() {
            TyK::List(x) => {
                if n == Need::Hash {
                    return Err(Error::new(sp, format!("{} cannot be a dict key or set element: it can change", self.t.show(t))).hint("use a tuple, or join it into a str"));
                }
                if n == Need::Less {
                    self.provide(Need::Eq, x, sp)?; // the first elements that are not equal decide
                }
                self.provide(n, x, sp)
            }
            TyK::Opt(x) => {
                if n == Need::Less {
                    return Err(Error::new(sp, format!("{} values cannot be ordered: they may be None", self.t.show(t))));
                }
                // None == x asks x
                if n == Need::Eq && self.asks_about_none(x) {
                    let m = self.find_method(x, "$none")?.expect("every class has one");
                    let i = self.instantiate(None, &m.def, m.module, Some(m.owner), None, vec![], HashMap::new(), sp)?;
                    self.dunders.insert((self.t.resolve(x), "$none"), i);
                }
                // null of a document is None
                if n == Need::Eq && self.is_json(x) {
                    let m = self.find_method(x, "is_null")?.expect("a method of json.Value");
                    let i = self.instantiate(None, &m.def, m.module, Some(m.owner), None, vec![], HashMap::new(), sp)?;
                    self.dunders.insert((self.t.resolve(x), "$none"), i);
                }
                self.provide(n, x, sp)
            }
            TyK::Tuple(v) => {
                for (i, x) in v.into_iter().enumerate() {
                    // (priority, counter, task): only a tie of the first parts needs an order of the last one
                    if n == Need::Less && i > 0 && !self.ordered(x) {
                        self.provide(Need::Eq, x, sp)?;
                        continue;
                    }
                    self.provide(n, x, sp)?;
                    if n == Need::Less || n == Need::Hash {
                        self.provide(Need::Eq, x, sp)?;
                    }
                }
                Ok(())
            }
            TyK::Dict(k, v) => match n {
                Need::Show | Need::Eq => {
                    self.provide(Need::Hash, k, sp)?;
                    self.provide(Need::Eq, k, sp)?;
                    self.provide(Need::Show, k, sp)?;
                    self.provide(n, v, sp)
                }
                Need::Hash => fail(self, "cannot be hashed: it can change"),
                Need::Less => fail(self, "cannot be ordered"),
                _ => unreachable!(),
            },
            TyK::Set(k) => match n {
                Need::Show | Need::Eq => {
                    self.provide(Need::Hash, k, sp)?;
                    self.provide(Need::Eq, k, sp)?;
                    self.provide(Need::Show, k, sp)
                }
                Need::Hash => fail(self, "cannot be hashed: it can change"),
                Need::Less => fail(self, "cannot be ordered"),
                _ => unreachable!(),
            },
            // functions compare by identity
            TyK::Iter(_) | TyK::Fn(..) | TyK::Item(_) | TyK::Task(_) | TyK::Chan(_) | TyK::File if n == Need::Eq => Ok(()),
            TyK::Iter(_) | TyK::Fn(..) | TyK::Item(_) | TyK::Task(_) | TyK::Chan(_) | TyK::File if n != Need::Show => fail(self, "cannot be compared or hashed"),
            TyK::Bool | TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Str | TyK::Py => Ok(()),
            TyK::Adt(c, _) => {
                let kind = self.class_def(c).kind;
                let ci = self.class_inst(t)?;
                match n {
                    Need::Show => {
                        if self.dunder(t, "__str__", vec![], STR, sp)? | self.dunder(t, "__repr__", vec![], STR, sp)? {
                            // still show fields of subclasses below
                        } else {
                            for f in self.class_insts[ci].fields.clone() {
                                let data = self.class_def(c).data.is_some() || self.class_def(c).named;
                                if f.ty != PTR && f.opts.repr && (data || !f.name.starts_with('_')) {
                                    self.provide(Need::Show, f.ty, sp)?;
                                }
                            }
                        }
                        for (_, fs) in self.class_insts[ci].variants.clone() {
                            for (_, ft) in fs {
                                self.provide(Need::Show, ft, sp)?;
                            }
                        }
                    }
                    Need::Eq => {
                        if self.dunder(t, "__eq__", vec![t], BOOL, sp)? {
                            return Ok(());
                        }
                        if matches!(kind, ClassKind::Struct) {
                            for f in self.class_insts[ci].fields.clone() {
                                self.provide(Need::Eq, f.ty, sp)?;
                            }
                        }
                        for (_, fs) in self.class_insts[ci].variants.clone() {
                            for (_, ft) in fs {
                                self.provide(Need::Eq, ft, sp)?;
                            }
                        }
                    }
                    Need::Hash => {
                        self.provide(Need::Eq, t, sp)?;
                        if self.dunder(t, "__hash__", vec![], INT, sp)? {
                            return Ok(());
                        }
                        if self.dunders.contains_key(&(t, "__eq__")) {
                            return Err(Error::new(sp, format!("{} defines __eq__ but not __hash__", self.t.show(t))).hint("add 'def __hash__(self): return hash((self.a, self.b))'"));
                        }
                        if matches!(kind, ClassKind::Struct) {
                            for f in self.class_insts[ci].fields.clone() {
                                self.provide(Need::Hash, f.ty, sp)?;
                            }
                        }
                        for (_, fs) in self.class_insts[ci].variants.clone() {
                            for (_, ft) in fs {
                                self.provide(Need::Hash, ft, sp)?;
                            }
                        }
                    }
                    Need::ToPy | Need::FromPy | Need::Copy => unreachable!(),
                    Need::Less => {
                        if !self.dunder(t, "__lt__", vec![t], BOOL, sp)? {
                            return Err(Error::new(sp, format!("{} values cannot be ordered", self.t.show(t))).hint("define __lt__(self, other) -> bool, or pass key="));
                        }
                    }
                }
                // values of a base type may hold any subclass
                if n == Need::Show && matches!(kind, ClassKind::Class | ClassKind::Trait) {
                    // The runtime raises exceptions, too: a program that never names KeyError still gets one from d[k], and KeyError has a __repr__ of
                    // its own (the only one of these classes that has one).
                    let key = self.prelude_class("KeyError");
                    let key = self.t.mk(TyK::Adt(key, vec![]));
                    if self.is_sub(key, t)? {
                        self.class_inst(key)?;
                    }
                    for k in 0..self.class_insts.len() {
                        let u = self.class_insts[k].ty;
                        if self.kind_of(u) == Some(ClassKind::Class) && u != t && self.is_sub(u, t)? {
                            self.provide(Need::Show, u, sp)?;
                        }
                    }
                }
                Ok(())
            }
            TyK::Never => Ok(()), // a function that always raises
            TyK::Unit => fail(self, "does not exist"),
            _ if n == Need::Less || n == Need::Hash => fail(self, "cannot be ordered or hashed"),
            _ => Ok(()),
        }
    }

    // ---------------------------------------------------------------- final types

    fn fin(&mut self, t: Ty, sp: Span) -> Res<Ty> {
        let mut r = self.t.settle(t);
        while let Some(v) = self.t.open_var(r) {
            // `x = None` that never gets a value, a function that only returns None and `[]` that never gets an element work with any type, and so does the result of a function that
            // hands out such an element: there is none
            let empty = |w: &str| w.contains("empty") || w == "variable argument" || w == "return value";
            let d = match self.t.vars[v as usize].what {
                "optional value" | "literal None" | "optional result" => PTR,
                w if empty(w) || self.t.joined(v, empty) => INT, // (the T of heappop(xs) is the element of xs)
                _ => break,
            };
            self.t.vars[v as usize].bound = Some(d);
            self.t.vars[v as usize].guess = true;
            r = self.t.settle(r);
        }
        if let Some(v) = self.t.open_var(r) {
            let vi = &self.t.vars[v as usize];
            let what = vi.what;
            let at = if vi.span.line > 0 { vi.span } else { sp };
            return Err(Error::new(at, format!("cannot infer the type of the {what}")).hint(match what {
                "optional value" => "add an annotation, e.g. 'x: int? = None'",
                "parameter of __init__" => "no object of this class is created: write its type, e.g. 'name: str'",
                "type argument" => "write the type arguments, e.g. 'Stack[int]()'",
                "return value" => "annotate the return type, e.g. '-> int'",
                _ => "add an annotation, e.g. 'xs: list[int] = []'",
            }));
        }
        Ok(r)
    }

    fn fin_inst(&mut self, i: usize) -> Res<()> {
        let sp = self.insts[i].def.span;
        let mut b = std::mem::take(&mut self.insts[i].body);
        let r = (|| {
            for l in &mut b.locals {
                l.ty = self.fin(l.ty, l.sp)?;
            }
            for s in &mut b.stmts {
                self.fin_stmt(s)?;
            }
            Ok(())
        })();
        self.insts[i].body = b;
        r?;
        self.insts[i].ret = self.fin(self.insts[i].ret, sp)?;
        let ps = self.insts[i].params.clone();
        self.insts[i].params = ps.into_iter().map(|p| self.fin(p, sp)).collect::<Res<_>>()?;
        if let Some(s) = self.insts[i].self_ty {
            self.insts[i].self_ty = Some(self.fin(s, sp)?);
        }
        Ok(())
    }

    /// Functions the program can reach from its modules and tests.
    pub fn reachable(&self) -> HashSet<InstId> {
        let mut todo: Vec<InstId> = self.inits.iter().copied().chain(self.tests.iter().map(|t| t.1)).chain(self.spawned.iter().map(|s| s.0)).collect();
        todo.extend(self.dunders.iter().filter(|((t, _), _)| self.t.open_var(*t).is_none()).map(|(_, i)| *i));
        let mut seen = HashSet::new();
        while let Some(i) = todo.pop() {
            if i as usize >= self.insts.len() || !seen.insert(i) {
                continue;
            }
            crate::cgen::walk::deep(&self.insts[i as usize].body.stmts, &mut |e| match &e.k {
                TX::Call(f, _) | TX::CallItem(f, ..) | TX::New(Some(f), ..) | TX::ItemFn(_, f) => todo.push(*f),
                TX::ItemFnLater(_, k) => todo.extend(self.deferred[*k as usize].inst),
                TX::CallVirt(v, _) => todo.extend(self.virts[*v as usize].impls.iter().map(|x| x.1)),
                _ => {}
            }, &mut |_| {});
        }
        seen
    }

    fn resolve_all(&mut self) -> Res<()> {
        // one class may have been met under several open types, which are the same now
        for i in 0..self.virts.len() {
            self.virts[i].recv = self.t.resolve(self.virts[i].recv);
            let mut seen = HashSet::new();
            let all = std::mem::take(&mut self.virts[i].impls);
            self.virts[i].impls = all.into_iter().map(|(t, f)| (self.t.resolve(t), f)).filter(|(t, _)| seen.insert(*t)).collect();
        }
        for (t, name, sp) in std::mem::take(&mut self.late_checks) {
            let t = self.t.settle(t);
            let by_value = matches!(self.t.k(t), TyK::Tuple(_)) || self.kind_of(t) == Some(ClassKind::Struct);
            if by_value && self.has_refs(t)? {
                return Err(Error::new(sp, format!("'self' is used before field '{name}' is set")).hint("set all fields first"));
            }
        }
        let mut failed: Vec<(usize, Error)> = vec![];
        for i in 0..self.insts.len() {
            if self.insts[i].name == "<default>" {
                continue;
            }
            if let Err(e) = self.fin_inst(i) {
                failed.push((i, e));
            }
        }
        if !failed.is_empty() {
            // specialisations made by an attempt that was given up are not part of the program
            let live = self.reachable();
            for (i, e) in failed {
                if live.contains(&(i as InstId)) {
                    return Err(self.trail(e, Some(i as InstId)));
                }
                self.insts[i].body = Body::default();
            }
        }
        for i in 0..self.globals.len() {
            let (t, sp) = (self.globals[i].ty, self.globals[i].span);
            self.globals[i].ty = self.fin(t, sp)?;
        }
        for i in 0..self.class_insts.len() {
            let t = self.class_insts[i].ty;
            let r = self.t.resolve(t);
            if self.t.open_var(r).is_some() {
                continue; // from an attempt that was given up
            }
            self.class_insts[i].ty = r;
            self.class_map.entry(r).or_insert(i);
            for k in 0..self.class_insts[i].fields.len() {
                let f = self.class_insts[i].fields[k].clone();
                self.class_insts[i].fields[k].ty = self.fin(f.ty, f.span)?;
            }
            for k in 0..self.class_insts[i].variants.len() {
                for j in 0..self.class_insts[i].variants[k].1.len() {
                    let t = self.class_insts[i].variants[k].1[j].1;
                    self.class_insts[i].variants[k].1[j].1 = self.fin(t, Span::default())?;
                }
            }
        }
        for i in 0..self.class_insts.len() {
            // the parent of a generic class was found when the type arguments were still open
            self.class_insts[i].parent = self.class_insts[i].parent.map(|p| self.t.resolve(p));
        }
        for i in 0..self.items.len() {
            for k in 0..self.items[i].captures.len() {
                let (t, sp) = (self.items[i].captures[k].ty, self.items[i].def.span);
                self.items[i].captures[k].ty = self.t.settle(t);
                let _ = sp;
            }
        }
        for i in 0..self.virts.len() {
            let sp = self.virts[i].span;
            let r = self.virts[i].ret;
            if self.t.is_var(r) {
                self.t.unify(r, UNIT);
            }
            self.virts[i].ret = self.fin(r, sp)?;
            let ps = self.virts[i].params.clone();
            self.virts[i].params = ps.into_iter().map(|p| self.fin(p, sp)).collect::<Res<_>>()?;
        }
        Ok(())
    }

    fn fin_all(&mut self, v: &mut [TE]) -> Res<()> {
        v.iter_mut().try_for_each(|e| self.fin_expr(e))
    }
    fn fin_block(&mut self, v: &mut [TS]) -> Res<()> {
        v.iter_mut().try_for_each(|e| self.fin_stmt(e))
    }

    fn fin_stmt(&mut self, s: &mut TS) -> Res<()> {
        match &mut s.k {
            SX::Expr(e) | SX::Return(Some(e)) | SX::Raise(Some(e)) | SX::Yield(e) => self.fin_expr(e),
            SX::Set(a, b) => {
                self.fin_expr(a)?;
                self.fin_expr(b)
            }
            SX::Aug(a, _, b) => {
                self.fin_expr(a)?;
                self.fin_expr(b)
            }
            SX::If(c, a, b) | SX::While(c, a, b) => {
                self.fin_expr(c)?;
                self.fin_block(a)?;
                self.fin_block(b)
            }
            SX::For(src, a, b) => {
                for s in src {
                    self.fin_all(&mut s.e)?;
                }
                self.fin_block(a)?;
                self.fin_block(b)
            }
            SX::ParFor { lo, hi, body, .. } => {
                self.fin_expr(lo)?;
                self.fin_expr(hi)?;
                self.fin_block(body)
            }
            SX::Arms(v) => {
                for a in v {
                    self.fin_expr(&mut a.cond)?;
                    self.fin_block(&mut a.binds)?;
                    if let Some(g) = &mut a.guard {
                        self.fin_expr(g)?;
                    }
                    self.fin_block(&mut a.body)?;
                }
                Ok(())
            }
            SX::Try { body, handlers, orelse, finally } => {
                self.fin_block(body)?;
                for h in handlers {
                    for t in &mut h.types {
                        *t = self.t.resolve(*t);
                    }
                    self.fin_block(&mut h.body)?;
                }
                self.fin_block(orelse)?;
                self.fin_block(finally)
            }
            SX::Block(b) => self.fin_block(b),
            SX::Return(None) | SX::Raise(None) | SX::Break | SX::Continue => Ok(()),
        }
    }

    fn fin_expr(&mut self, e: &mut TE) -> Res<()> {
        e.ty = self.fin(e.ty, e.sp)?;
        match &mut e.k {
            TX::Int(v) => {
                if let TyK::Int(k) = self.t.k(e.ty) {
                    let (a, b) = k.range();
                    if *v < a || *v > b {
                        return Err(Error::new(e.sp, format!("{v} does not fit in {}", self.t.show(e.ty))).hint("use a larger type, or BigInt from the bigint module"));
                    }
                }
                Ok(())
            }
            TX::Neg(x) => {
                self.fin_expr(x)?;
                Ok(())
            }
            TX::ItemFnLater(a, k) => {
                let i = self.deferred[*k as usize].inst.expect("settled before");
                self.fin_expr(a)?;
                e.k = TX::ItemFn(a.clone(), i);
                Ok(())
            }
            TX::EnvGet(a, ..) | TX::Num(a) | TX::Some(a) | TX::Unwrap(a, _) | TX::IsNone(a) | TX::Cast(a, _) | TX::ItemFn(a, _) | TX::Inv(a) | TX::Not(a) | TX::Truthy(a)
            | TX::VariantIs(a, _) | TX::VariantField(a, ..) | TX::Field(a, ..) | TX::TupleGet(a, _) | TX::Walrus(_, a) | TX::WalrusGlobal(_, a) | TX::Spawn(a) => self.fin_expr(a),
            TX::IsInst(a, t) => {
                *t = self.t.resolve(*t);
                self.fin_expr(a)
            }
            TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) | TX::Index(a, b) => {
                self.fin_expr(a)?;
                self.fin_expr(b)
            }
            TX::Cond(a, b, c) => {
                self.fin_expr(a)?;
                self.fin_expr(b)?;
                self.fin_expr(c)
            }
            TX::List(v) | TX::Tuple(v) | TX::Set(v) | TX::Call(_, v) | TX::CallVirt(_, v) | TX::CallExtern(_, v) | TX::Variant(_, v)
            | TX::Op(_, v) | TX::MakeItem(_, v) => self.fin_all(v),
            TX::New(_, v, d) => {
                self.fin_all(v)?;
                d.iter_mut().try_for_each(|x| self.fin_expr(&mut x.1))
            }
            TX::Dict(v) => {
                for (a, b) in v {
                    self.fin_expr(a)?;
                    self.fin_expr(b)?;
                }
                Ok(())
            }
            TX::Block(s, r) => {
                self.fin_block(s)?;
                self.fin_expr(r)
            }
            TX::CallItem(_, a, v) | TX::CallFn(a, v) => {
                self.fin_expr(a)?;
                self.fin_all(v)
            }
            TX::Slice(a, p) => {
                self.fin_expr(a)?;
                for x in p.iter_mut().flatten() {
                    self.fin_expr(x)?;
                }
                Ok(())
            }
            TX::FStr(p) => {
                for x in p {
                    if let FP::Val(v, _, s) = x {
                        self.fin_expr(v)?;
                        if let Some(s) = s {
                            self.fin_expr(s)?;
                        }
                    }
                }
                Ok(())
            }
            TX::Float(_) | TX::Str(_) | TX::Bytes(_) | TX::Bool(_) | TX::None | TX::Local(_) | TX::Global { .. } | TX::SelfItem => Ok(()),
        }
    }
}
