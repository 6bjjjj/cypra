//! Fields that an object may lack, as attributes may in Python: `self.x = ...` in a method other than `__init__`, a field that `__init__`
//! sets on some paths only, `obj.name = ...` from outside of the class, `del obj.x`. Such a field is late: reading it before a value was
//! stored raises AttributeError with Python's text. The generator keeps a hidden flag next to a late field (a null pointer marks it when
//! the value cannot be None) and leaves out late fields that no statement of the program stores. Other fields cost nothing.
use super::widen::Spot;
use super::*;

#[derive(Default)]
pub struct Late {
    /// Names that the program assigns to attributes of something other than `self`.
    outside: Option<Rc<HashSet<String>>>,
    /// The late fields that a class has besides those it declares or `__init__` sets: class and name. Dataclass helpers leave them out.
    pub added: HashSet<(u32, String)>,
    /// For the generator: fields that are late in some class, and those that some statement stores, by the class that declares the
    /// field and its place.
    pub tables: Option<(HashSet<(u32, u32)>, HashSet<(u32, u32)>)>,
}

/// Calls `f` with every attribute that a statement of `body` assigns, also in nested functions: object, name, annotation, place.
pub fn stored_attrs<'a>(body: &'a [Stmt], f: &mut dyn FnMut(&'a Expr, &'a str, Option<&'a TypeExpr>, Span)) {
    fn target<'a>(t: &'a Expr, ty: Option<&'a TypeExpr>, f: &mut dyn FnMut(&'a Expr, &'a str, Option<&'a TypeExpr>, Span)) {
        match &t.kind {
            EK::Attr(b, n) => f(b, n, ty, t.span),
            EK::Tuple(v) | EK::List(v) => v.iter().for_each(|x| target(x, None, f)),
            EK::Star(x) | EK::Paren(x) => target(x, None, f),
            _ => {}
        }
    }
    // setattr(x, "name", value)
    fn calls<'a>(e: &'a Expr, f: &mut dyn FnMut(&'a Expr, &'a str, Option<&'a TypeExpr>, Span)) {
        if let EK::Call(c, a) = &e.kind {
            if let (EK::Name(n), [o, k, _]) = (&c.kind, &a[..]) {
                if let (true, EK::Str(k)) = (n == "setattr", &k.value.kind) {
                    f(&o.value, k, None, e.span);
                }
            }
        }
        if let EK::Lambda(d) = &e.kind {
            stored_attrs(d.body.as_deref().unwrap_or(&[]), f);
        }
        syntax::each_expr(e, &mut |x| calls(x, f));
    }
    for s in body {
        match &s.kind {
            SK::Assign(ts, _) => ts.iter().for_each(|t| target(t, None, f)),
            SK::AnnAssign(t, ty, _) => target(t, Some(ty), f),
            SK::For { target: t, .. } => target(t, None, f),
            SK::With(items, _) => items.iter().filter_map(|x| x.1.as_ref()).for_each(|t| target(t, None, f)),
            SK::Def(d) => stored_attrs(d.body.as_deref().unwrap_or(&[]), f),
            SK::Class(c) => c.methods.iter().for_each(|m| stored_attrs(m.body.as_deref().unwrap_or(&[]), f)),
            _ => {}
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        syntax::each_part(s, &mut |e| calls(e, f), &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| stored_attrs(b, f));
    }
}

/// Does a method assign the attribute `n` of its object?
pub fn stores_on_self(m: &FuncDef, n: &str) -> bool {
    let mut hit = false;
    if m.params.first().is_some_and(|p| p.name == "self") {
        stored_attrs(m.body.as_deref().unwrap_or(&[]), &mut |b, x, _, _| hit |= is_self(b) && x == n);
    }
    hit
}

fn is_self(e: &Expr) -> bool {
    matches!(&e.kind, EK::Name(n) if n == "self")
}

/// Calls `f` with every name that `body` reads as `self.name`, or as `hasattr(self, "name")` and `getattr(self, "name", ...)`, also in
/// nested functions.
fn self_reads(body: &[Stmt], f: &mut dyn FnMut(&str)) {
    fn ex(e: &Expr, f: &mut dyn FnMut(&str)) {
        match &e.kind {
            EK::Attr(b, n) if is_self(b) => f(n),
            EK::Call(c, a) => {
                if let (EK::Name(n), Some(o), Some(k)) = (&c.kind, a.first(), a.get(1)) {
                    if let (true, true, EK::Str(k)) = (matches!(n.as_str(), "hasattr" | "getattr"), is_self(&o.value), &k.value.kind) {
                        f(k);
                    }
                }
            }
            EK::Lambda(d) => self_reads(d.body.as_deref().unwrap_or(&[]), f),
            _ => {}
        }
        syntax::each_expr(e, &mut |x| ex(x, f));
    }
    for s in body {
        if let SK::Def(d) = &s.kind {
            self_reads(d.body.as_deref().unwrap_or(&[]), f);
        }
        let mut subs: Vec<&[Stmt]> = vec![];
        syntax::each_part(s, &mut |e| ex(e, f), &mut |b| subs.push(b));
        subs.into_iter().for_each(|b| self_reads(b, f));
    }
}

impl Checker {
    /// Names that the modules of the program (not the standard library) assign to attributes of other objects than `self`.
    fn outside_attrs(&mut self) -> Rc<HashSet<String>> {
        if let Some(s) = &self.late.outside {
            return s.clone();
        }
        let mut names = HashSet::new();
        for m in self.modules.iter().filter(|m| !m.is_std) {
            stored_attrs(&m.stmts, &mut |b, n, _, _| {
                if !is_self(b) {
                    names.insert(n.to_string());
                }
            });
        }
        let s = Rc::new(names);
        self.late.outside = Some(s.clone());
        s
    }

    /// The fields that the classes derived from `c` declare
    fn fields_below(&self, c: u32) -> HashSet<String> {
        self.subclasses(c).iter().flat_map(|d| d.fields.iter().map(|f| f.name.clone())).collect()
    }
    /// The classes of the program that derive from class `c`, directly or not.
    fn subclasses(&self, c: u32) -> Vec<Rc<ClassDef>> {
        let mut ids = vec![c];
        loop {
            let mut grew = false;
            for (k, e) in self.classes.iter().enumerate() {
                if ids.contains(&(k as u32)) || self.modules[e.module].is_std {
                    continue;
                }
                let derives = e.def.bases.iter().any(|b| matches!(&b.kind, TK::Name(n, _) if matches!(self.lookup_dotted(e.module, n), Some(Sym::Class(p)) if ids.contains(&p))));
                if derives {
                    ids.push(k as u32);
                    grew = true;
                }
            }
            if !grew {
                break;
            }
        }
        ids[1..].iter().map(|&k| self.classes[k as usize].def.clone()).collect()
    }

    /// Does class `c`, or one of the classes it derives from, use the name for a method or for a field in its body? The name of a class attribute (attrs.rs)
    /// is free: an object that stores one of its own hides that of the class.
    fn name_taken(&mut self, c: u32, parent: Option<Ty>, n: &str) -> Res<bool> {
        let def = self.class_def(c).clone();
        let shared = self.class_vars();
        if def.methods.iter().any(|m| m.name == n || m.name == format!("{n}.setter")) || def.fields.iter().any(|f| f.name == n) && !shared.contains(&(c, n.to_string())) {
            return Ok(true);
        }
        let mut at = parent;
        while let Some(p) = at {
            if self.find_method(p, n)?.is_some() || self.find_method(p, &format!("{n}.setter"))?.is_some() {
                return Ok(true);
            }
            let Some((k, _)) = self.adt(p) else { break };
            if self.class_def(k).fields.iter().any(|f| f.name == n) && !shared.contains(&(k, n.to_string())) {
                return Ok(true);
            }
            let pi = self.class_inst(p)?;
            at = self.class_insts[pi].parent;
        }
        Ok(false)
    }

    /// Late fields of a class: what its methods assign to `self` besides the fields of `__init__`, and, for an ordinary class of the
    /// program, every name that the program assigns to attributes of other objects. Those that no statement stores take no room.
    pub fn later_fields(&mut self, c: u32, module: ModId, env: &HashMap<String, Ty>, fields: &mut Vec<FieldInfo>, parent: Option<Ty>) -> Res<()> {
        let def = self.class_def(c).clone();
        if def.named {
            return Ok(()); // a named tuple cannot get attributes
        }
        let mut found: Vec<(String, Option<TypeExpr>, Span)> = vec![];
        for m in def.methods.iter().filter(|m| !m.has_decorator("staticmethod") && m.params.first().is_some_and(|p| p.name == "self")) {
            stored_attrs(m.body.as_deref().unwrap_or(&[]), &mut |b, n, ty, sp| {
                if is_self(b) && !found.iter().any(|f| f.0 == n) {
                    found.push((n.to_string(), ty.cloned(), sp));
                }
            });
        }
        let special = def.fields.iter().any(|f| f.name == "__slots__") || def.methods.iter().any(|m| matches!(m.name.as_str(), "__setattr__" | "__getattr__" | "__getattribute__"));
        if !self.modules[module].is_std && !special {
            // a field that a class below this one declares belongs to that class; but where both have an attribute of the class, what an object stores hides either of them
            let (below, shared) = (self.fields_below(c), self.class_vars());
            let mut more: Vec<String> = self.outside_attrs().iter().filter(|n| (!below.contains(*n) || shared.contains(&(c, n.to_string()))) && !found.iter().any(|f| &f.0 == *n)).cloned().collect();
            more.sort();
            found.extend(more.into_iter().map(|n| (n, None, def.span)));
            // a method of this class reads what only a subclass sets: `self.size` here, `self.size = 1` in a method of the child
            let mut reads: Vec<String> = vec![];
            for m in def.methods.iter().filter(|m| m.params.first().is_some_and(|p| p.name == "self")) {
                self_reads(m.body.as_deref().unwrap_or(&[]), &mut |n| {
                    if !reads.iter().any(|r| r == n) {
                        reads.push(n.to_string());
                    }
                });
            }
            reads.retain(|n| !found.iter().any(|f| &f.0 == n) && !n.starts_with("__"));
            if !reads.is_empty() {
                let subs = self.subclasses(c);
                for n in reads {
                    let set = subs.iter().any(|d| {
                        // a field that the subclass declares in its body stays its own
                        !d.fields.iter().any(|f| f.name == n)
                            && d.methods.iter().any(|m| {
                                let mut hit = false;
                                stored_attrs(m.body.as_deref().unwrap_or(&[]), &mut |b, x, _, _| hit |= is_self(b) && x == n);
                                hit
                            })
                    });
                    // a subclass that declares the field without a value, or a dataclass that declares it, needs it as its own field
                    let declared = subs.iter().any(|d| d.fields.iter().any(|f| f.name == n && (f.default.is_none() || d.data.is_some() || d.named)));
                    if set && !declared {
                        found.push((n, None, def.span));
                    }
                }
            }
        }
        for (n, ty, sp) in found {
            let fresh = self.fresh_message(c, fields, &n);
            if !fresh && (fields.iter().any(|f| f.name == n) || n.starts_with("__") || self.name_taken(c, parent, &n)?) {
                continue;
            }
            let t = match &ty {
                Some(t) => self.resolve_type(t, module, env)?,
                // a wider type that an earlier check found (widen.rs)
                None => match self.hint_of(&Spot::Field(c, n.clone())) {
                    Some(h) if env.is_empty() => h,
                    _ => self.t.var(sp, "field"),
                },
            };
            self.late.added.insert((c, n.clone()));
            // not a parameter of the constructor, nor part of what a dataclass compares
            let opts = FieldOpts { init: false, compare: false, ..FieldOpts::default() };
            // without an annotation the values decide the type, as for a field of __init__: an __init__ of a subclass that stores
            // its parameters in the field is checked once, so that later constructions may widen them (classes.rs, class_inst)
            fields.push(FieldInfo { name: n, ty: t, default: None, module, late: true, span: sp, declared: ty.is_some(), fixed: ty.is_some(), opts });
        }
        Ok(())
    }

    /// Is field `i` of class instance `ci` one that a class declares or `__init__` sets, not one that objects may get later?
    pub fn data_field(&mut self, ci: usize, i: usize) -> bool {
        let name = self.class_insts[ci].fields[i].name.clone();
        let mut at = Some(self.class_insts[ci].ty);
        while let Some(t) = at {
            let Some((c, _)) = self.adt(t) else { break };
            if self.late.added.contains(&(c, name.clone())) {
                return false;
            }
            let Ok(k) = self.class_inst(t) else { break };
            at = self.class_insts[k].parent;
        }
        true
    }

    /// Late fields that nothing stores have no type yet: they never hold a value.
    pub fn settle_late_fields(&mut self) {
        for ci in 0..self.class_insts.len() {
            for i in 0..self.class_insts[ci].fields.len() {
                let f = &self.class_insts[ci].fields[i];
                if f.late && self.t.is_var(f.ty) {
                    let t = f.ty;
                    self.t.unify(t, INT);
                }
            }
        }
    }

    /// The field of a class object that `obj.name` reads, if there is one.
    pub fn field_place(&mut self, v: &TE, n: &str) -> Res<Option<(usize, usize)>> {
        if self.kind_of(v.ty) != Some(ClassKind::Class) {
            return Ok(None);
        }
        let ci = self.class_inst(v.ty)?;
        Ok(self.class_insts[ci].fields.iter().rposition(|f| f.name == n).map(|i| (ci, i)))
    }

    /// `del obj.name`: the field may be missing from now on.
    pub fn del_attr(&mut self, fx: &mut Fx, b: &Expr, n: &str, sp: Span) -> Res<TE> {
        let v = self.value(fx, b, None)?;
        let Some((ci, i)) = self.field_place(&v, n)? else {
            return Err(Error::new(sp, format!("cannot delete '{n}' of {}", self.t.show(v.ty))).hint("only fields of objects can be deleted"));
        };
        if self.class_insts[ci].fields[i].ty != PTR {
            self.class_insts[ci].fields[i].late = true;
        }
        let f = te(TX::Field(bx(v), i as u32, false), self.class_insts[ci].fields[i].ty, sp);
        Ok(te(TX::Op("field.del", vec![f]), UNIT, sp))
    }

    /// hasattr(obj, "x") and getattr(obj, "x", default) of a field: whether the object has it is known when the program runs.
    pub fn field_attr(&mut self, fx: &mut Fx, n: &str, args: &[Arg], name: &str, sp: Span) -> Res<Option<TE>> {
        if n == "getattr" && args.len() != 3 {
            return Ok(None);
        }
        let v = self.value(fx, &args[0].value, None)?;
        let Some((ci, i)) = self.field_place(&v, name)? else { return Ok(None) };
        let c = self.class_insts[ci].def;
        if self.property_first(v.ty, name)?.is_some() || self.property_below(v.ty, name) || self.class_vars().iter().any(|x| x.1 == name && self.derives(c, x.0)) {
            return Ok(None); // the class has it, too
        }
        let mut pre = vec![];
        let v = if matches!(v.k, TX::Local(_)) { v } else {
            let l = self.temp(fx, v.ty, sp);
            let t = self.local(fx, l, sp);
            pre.push(TS { k: SX::Set(t.clone(), v), sp });
            t
        };
        let ty = self.class_insts[ci].fields[i].ty;
        // the default is evaluated although nobody may need it
        let known = if n == "getattr" && super::stmts::has_call(&args[2].value) {
            let d = self.value(fx, &args[2].value, Some(ty))?;
            Some(self.bind(fx, d, &mut pre)?)
        } else { None };
        let f = te(TX::Field(bx(v), i as u32, false), ty, sp);
        let has = te(TX::Op("field.has", vec![f.clone()]), BOOL, sp);
        if n == "hasattr" {
            return Ok(Some(self.wrap_pre(pre, has)));
        }
        // the value if the object has it, the default otherwise: of a type for both
        let d = self.value(fx, known.as_ref().unwrap_or(&args[2].value), Some(ty))?;
        let Some(t) = self.join(ty, d.ty)? else {
            return Err(Error::new(args[2].value.span, format!("the default is {} but the field is {}", self.t.show(d.ty), self.t.show(ty))).hint("give a default of the field's type"));
        };
        let (f, d) = (self.coerce(fx, f, t, "the field")?, self.coerce(fx, d, t, "the default")?);
        Ok(Some(self.wrap_pre(pre, te(TX::Cond(bx(has), bx(f), bx(d)), t, sp))))
    }
}
