//! Classes: instantiation, inheritance, method lookup, virtual dispatch, conversions along the hierarchy.
use super::widen::Spot;
use super::*;

#[derive(Clone)]
pub struct Method {
    /// The class instance that defines the method.
    pub owner: Ty,
    pub def: Rc<FuncDef>,
    pub module: ModId,
}

impl Checker {
    pub fn class_def(&self, c: u32) -> &Rc<ClassDef> {
        &self.classes[c as usize].def
    }
    pub fn adt(&self, t: Ty) -> Option<(u32, Vec<Ty>)> {
        match self.t.k(t) {
            TyK::Adt(c, a) => Some((*c, a.clone())),
            _ => None,
        }
    }
    pub fn kind_of(&self, t: Ty) -> Option<ClassKind> {
        self.adt(t).map(|(c, _)| self.class_def(c).kind)
    }
    pub fn class_env(&self, t: Ty) -> HashMap<String, Ty> {
        match self.adt(t) {
            Some((c, a)) => self.class_def(c).tparams.iter().cloned().zip(a).collect(),
            None => HashMap::new(),
        }
    }

    /// Fields, bases and variants of a class type; created and its `__init__` checked on first use.
    pub fn class_inst(&mut self, ty: Ty) -> Res<usize> {
        let ty = self.t.resolve(ty);
        if let Some(&i) = self.class_map.get(&ty) {
            return Ok(i);
        }
        let (c, args) = self.adt(ty).expect("class type");
        for i in 0..self.class_insts.len() {
            if self.class_insts[i].def == c && self.t.resolve(self.class_insts[i].ty) == ty {
                self.class_map.insert(ty, i);
                self.class_insts[i].ty = ty;
                self.link(i)?;
                return Ok(i);
            }
        }
        let def = self.class_def(c).clone();
        let module = self.classes[c as usize].module;
        let env: HashMap<String, Ty> = def.tparams.iter().cloned().zip(args).collect();
        self.depth += 1;
        if self.depth > 300 {
            return Err(if def.kind == ClassKind::Struct {
                Error::new(def.span, format!("struct '{}' contains itself", def.name)).hint("make it a class, or store it in a list")
            } else {
                Error::new(def.span, format!("class '{}' inherits from itself or expands endlessly", def.name))
            });
        }
        if def.kind != ClassKind::Trait {
            if let Some(m) = def.methods.iter().find(|m| m.body.is_none() && !m.has_decorator("abstractmethod")) {
                return Err(Error::new(m.span, format!("method '{}' has no body", m.name)).hint("only traits declare methods without a body; here, write the body or 'raise NotImplementedError()'"));
            }
        }
        let (mut parent, mut traits, mut fields) = (None, vec![], vec![]);
        for b in &def.bases {
            if matches!(&b.kind, TK::Name(n, _) if matches!(n.as_str(), "ABC" | "abc.ABC" | "object") && self.lookup_dotted(module, n).is_none()) {
                continue; // means nothing here
            }
            let bt = self.resolve_type(b, module, &env)?;
            match self.kind_of(bt) {
                Some(ClassKind::Class) if def.kind == ClassKind::Class => {
                    if parent.is_some() {
                        return Err(Error::new(b.span, "a class can have only one parent class").hint("use traits for additional interfaces"));
                    }
                    parent = Some(bt);
                    let p = self.class_inst(bt)?;
                    fields = self.class_insts[p].fields.clone();
                }
                Some(ClassKind::Trait) if matches!(def.kind, ClassKind::Class | ClassKind::Trait) => {
                    self.class_inst(bt)?;
                    traits.push(bt);
                }
                Some(ClassKind::Trait) => {
                    return Err(Error::new(b.span, "only classes can implement traits")
                        .hint("structs work with un-annotated (template) parameters without any trait"))
                }
                _ => return err(b.span, format!("'{}' cannot be a base class here", self.t.show(bt))),
            }
        }
        let mut variants = vec![];
        for v in &def.variants {
            let mut fs = vec![];
            for (n, t) in &v.fields {
                fs.push((n.clone(), self.resolve_type(t, module, &env)?));
            }
            variants.push((v.name.clone(), fs));
        }
        let shared = self.class_vars();
        for f in &def.fields {
            if shared.contains(&(c, f.name.clone())) {
                continue;
            }
            let fresh = self.fresh_message(c, &fields, &f.name);
            if !fresh && fields.iter().any(|x: &FieldInfo| x.name == f.name) {
                if let Some(x) = fields.iter_mut().rev().find(|x| x.name == f.name) {
                    if f.default.is_some() {
                        x.default = f.default.clone(); // a subclass may change an inherited default
                        x.module = module;
                        continue;
                    }
                }
                return err(f.span, format!("field '{}' already exists in the parent class", f.name));
            }
            let ty = match (&f.ty, &f.default) {
                (Some(t), _) => {
                    let t = self.resolve_type(t, module, &env)?;
                    if t == UNIT {
                        return Err(Error::new(f.span, "a field cannot have type None").hint("write 'T?' for an optional field"));
                    }
                    t
                }
                (None, Some(d)) => match self.hint_of(&Spot::Field(c, f.name.clone())) {
                    Some(h) if env.is_empty() => h,
                    _ => {
                        let id = self.scratch(module, f.span);
                        let mut fx = self.new_fx(id);
                        let e = self.expr(&mut fx, d, None)?;
                        self.t.settle(e.ty)
                    }
                },
                // a named tuple: the first one that is made decides
                (None, None) => match self.hint_of(&Spot::Field(c, f.name.clone())) {
                    Some(h) => h,
                    None => self.t.var(f.span, "field"),
                },
            };
            fields.push(FieldInfo { name: f.name.clone(), ty, default: f.default.clone(), module, late: false, span: f.span, declared: true, fixed: f.ty.is_some(), opts: if fresh { FieldOpts { init: false, ..f.opts } } else { f.opts } });
        }
        let init = def.methods.iter().find(|m| m.name == "__init__").cloned();
        if let Some(init) = &init {
            self.init_fields(init, module, &env, &mut fields, ty)?;
        }
        if def.kind == ClassKind::Class {
            self.later_fields(c, module, &env, &mut fields, parent)?;
        }
        if def.kind == ClassKind::Struct {
            // A struct that contains itself by value has no finite size.
            for f in &fields {
                if self.contains_by_value(f.ty, ty, 0)? {
                    return Err(Error::new(f.span, format!("struct '{}' contains itself", def.name)).hint("make it a class, or store it in a list"));
                }
            }
        }
        let i = self.class_insts.len();
        self.class_insts.push(ClassInst { ty, def: c, parent, traits, fields, variants, init_checked: false, init_escapes: false, linked: false });
        self.class_map.insert(ty, i);
        if def.kind == ClassKind::Class {
            self.check_traits(ty, &def)?;
        }
        let template = init.as_ref().is_some_and(|i| i.params.iter().skip(1).any(|p| !p.typed()));
        if template && self.class_insts[i].fields.iter().all(|f| f.declared) {
            self.class_insts[i].init_escapes = true; // checked per construction; assume the worst for subclasses
        } else if let Some(init) = init {
            let ps = self.init_params(&init, module, &env, ty)?;
            self.instantiate(None, &init, module, Some(ty), None, ps, HashMap::new(), def.span)?;
        }
        self.class_insts[i].init_checked = true;
        self.link(i)?;
        self.depth -= 1;
        Ok(i)
    }

    /// Offers a class whose type is completely known to the virtual calls seen so far.
    fn link(&mut self, i: usize) -> Res<()> {
        let ty = self.class_insts[i].ty;
        if self.class_insts[i].linked || self.t.open_var(ty).is_some() {
            return Ok(());
        }
        self.class_insts[i].linked = true;
        for v in 0..self.virts.len() {
            self.add_impl(v as u32, ty)?;
        }
        Ok(())
    }

    /// A throw-away instance to check expressions outside any function (field defaults).
    pub fn scratch(&mut self, module: ModId, sp: Span) -> InstId {
        let def = Rc::new(FuncDef {
            name: "<default>".into(), tparams: vec![], params: vec![], ret: None, body: None, decorators: vec![], is_gen: false,
            is_lambda: false, ext: None, span: sp,
        });
        self.insts.push(Inst {
            def, module, self_ty: None, item: None, tparams: HashMap::new(), params: vec![], ret: UNIT, done: true, body: Body::default(),
            is_gen: false, name: "<default>".into(), ret_used: false, from: None, raises: false, known: vec![], asked: vec![], blind: false, seen_as: String::new(),
        });
        self.insts.len() as InstId - 1
    }

    fn contains_by_value(&mut self, t: Ty, target: Ty, depth: u32) -> Res<bool> {
        if self.t.resolve(t) == target {
            return Ok(true);
        }
        if depth > 50 {
            return Ok(false);
        }
        Ok(match self.t.k(t).clone() {
            TyK::Tuple(v) => {
                for x in v {
                    if self.contains_by_value(x, target, depth + 1)? {
                        return Ok(true);
                    }
                }
                false
            }
            TyK::Opt(x) => self.contains_by_value(x, target, depth + 1)?,
            TyK::Adt(c, _) if self.class_def(c).kind == ClassKind::Struct => {
                let i = self.class_inst(t)?;
                for f in self.class_insts[i].fields.clone() {
                    if self.contains_by_value(f.ty, target, depth + 1)? {
                        return Ok(true);
                    }
                }
                false
            }
            _ => false,
        })
    }

pub fn init_params(&mut self, init: &Rc<FuncDef>, module: ModId, env: &HashMap<String, Ty>, owner: Ty) -> Res<Vec<Ty>> {
        let owner = self.t.sh(owner);
        if let Some(v) = self.init_types.get(&(owner, def_key(init))) {
            return Ok(v.clone());
        }
        let mut out = vec![];
        let class = self.adt(owner).map(|(c, _)| c).unwrap_or(u32::MAX);
        for (i, p) in init.params.iter().skip(1).enumerate() {
            if let (None, true, Some(h)) = (&p.ty, env.is_empty(), self.hint_of(&Spot::Init(class, i))) {
                out.push(h);
                continue;
            }
            out.push(match (p.ty.as_ref().filter(|_| p.typed()), &p.default) {
                (Some(t), _) => {
                    let t = self.resolve_type(t, module, env)?;
                    if p.star { self.t.list(t) } else { t }
                }
                (None, Some(d)) if !matches!(d.kind, EK::None) => {
                    let id = self.scratch(module, p.span);
                    let mut fx = self.new_fx(id);
                    let e = self.expr(&mut fx, d, None)?;
                    self.t.settle(e.ty)
                }
                // the arguments of the first construction decide
                (None, d) => {
                    let t = self.t.var(p.span, "parameter of __init__");
                    if p.star { self.t.list(t) } else if d.is_some() { self.t.opt(t) } else { t }
                }
            });
        }
        self.init_types.insert((owner, def_key(init)), out.clone());
        Ok(out)
    }

    /// Finds fields created by `self.x = ...` in `__init__`.
    fn init_fields(&mut self, init: &Rc<FuncDef>, module: ModId, env: &HashMap<String, Ty>, fields: &mut Vec<FieldInfo>, owner: Ty) -> Res<()> {
        let Some(me) = init.params.first().map(|p| p.name.clone()) else {
            return err(init.span, "__init__ needs a 'self' parameter");
        };
        let mut found: Vec<(String, Option<TypeExpr>, Option<Expr>, Span)> = vec![];
        fn walk(body: &[Stmt], me: &str, out: &mut Vec<(String, Option<TypeExpr>, Option<Expr>, Span)>) {
            fn target(t: &Expr, ty: Option<&TypeExpr>, v: Option<&Expr>, me: &str, out: &mut Vec<(String, Option<TypeExpr>, Option<Expr>, Span)>) {
                match &t.kind {
                    EK::Attr(b, n) if matches!(&b.kind, EK::Name(x) if x == me) => out.push((n.clone(), ty.cloned(), v.cloned(), t.span)),
                    EK::Tuple(ts) => ts.iter().for_each(|x| target(x, None, None, me, out)),
                    _ => {}
                }
            }
            for s in body {
                match &s.kind {
                    SK::Assign(ts, v) => ts.iter().for_each(|t| target(t, None, Some(v), me, out)),
                    SK::AnnAssign(t, ty, v) => target(t, Some(ty), v.as_ref(), me, out),
                    SK::For { target: t, .. } => target(t, None, None, me, out),
                    _ => {}
                }
                let mut subs: Vec<&[Stmt]> = vec![];
                syntax::each_part(s, &mut |_| {}, &mut |b| subs.push(b));
                subs.into_iter().for_each(|b| walk(b, me, out));
            }
        }
        walk(init.body.as_deref().unwrap_or(&[]), &me, &mut found);
        // __init__ may leave the work to another method: self.reset()
        let class_id = self.adt(owner).map(|(c, _)| c).unwrap_or(u32::MAX);
        let class = self.adt(owner).map(|(c, _)| self.class_def(c).clone());
        for m in class.iter().flat_map(|c| &c.methods).filter(|m| m.name != "__init__") {
            let Some(p) = m.params.first() else { continue };
            let used = init.body.iter().flatten().any(|s| syntax::mentions_method(s, &me, &m.name));
            if !used {
                continue;
            }
            let mut more = vec![];
            walk(m.body.as_deref().unwrap_or(&[]), &p.name, &mut more);
            for (n, ty, _, sp) in more {
                if !found.iter().any(|f| f.0 == n) {
                    found.push((n, ty, None, sp));
                }
            }
        }
        // those of the base class; what the class declares in its body has a type already
        let inherited: HashSet<String> = fields.iter().filter(|f| !f.declared).map(|f| f.name.clone()).collect();
        for (n, ty, v, sp) in found {
            let fresh = self.fresh_message(class_id, fields, &n);
            if let Some(t) = &ty {
                let t = self.resolve_type(t, module, env)?;
                match fields.iter_mut().rev().find(|f| f.name == n && !fresh) {
                    Some(f) if f.declared => {}
                    // The base class and its methods use the same field of the same object. So the annotation says what type it has there, too, when
                    // that is still open; and when the base class stores something else, the values decide, as without an annotation.
                    Some(f) if inherited.contains(&n) => {
                        if self.t.unify(f.ty, t) {
                            f.declared = true;
                            f.fixed = true;
                        }
                    }
                    Some(f) => {
                        f.ty = t;
                        f.declared = true;
                        f.fixed = true;
                    }
                    None => fields.push(FieldInfo { name: n, ty: t, default: None, module, late: false, span: sp, declared: true, fixed: true, opts: FieldOpts::default() }),
                }
                continue;
            }
            if !fresh && fields.iter().any(|f| f.name == n) {
                continue;
            }
            let from_param = match v.as_ref().map(|v| &v.kind) {
                Some(EK::Name(p)) => init.params.iter().find(|q| q.name == *p && !q.star).and_then(|q| q.ty.clone()),
                _ => None,
            };
            // `self.x = x` of an un-annotated parameter shares its type
            let shared = match v.as_ref().map(|v| &v.kind) {
                Some(EK::Name(p)) => init.params.iter().skip(1).position(|q| q.name == *p && q.ty.is_none()),
                _ => None,
            };
            let t = match from_param {
                _ if shared.is_some() => self.init_params(init, module, env, owner)?[shared.unwrap()],
                // `x: int? = None`, `if x is None: x = 5`, `self.x = x`: what is stored decides
                Some(t) if !matches!(t.kind, TK::Opt(_)) => self.resolve_type(&t, module, env)?,
                _ => self.t.var(sp, "field"),
            };
            let t = match self.hint_of(&Spot::Field(class_id, n.clone())) {
                Some(h) if env.is_empty() => h,
                _ => t,
            };
            fields.push(FieldInfo { name: n, ty: t, default: None, module, late: false, span: sp, declared: false, fixed: false, opts: FieldOpts::default() });
        }
        Ok(())
    }

    /// The text of an exception is its first field, `message`. In Python an attribute of that name is another thing: `class ApiError(Exception)` with
    /// `super().__init__(f"{code}: {text}")` and `self.message = text` has both. So has a class of a .py file that says what its text is; when it does not call the
    /// __init__ above, what it stores there serves as the text.
    pub fn own_message(&self, c: u32) -> bool {
        if c == u32::MAX || !self.from_python(self.classes[c as usize].module) || !self.derives(c, self.prelude_class("BaseException")) { return false }
        let def = self.class_def(c);
        if def.fields.iter().any(|f| f.name == "message") { return true }
        let stores = |m: &FuncDef| {
            let mut hit = false;
            if let Some(me) = m.params.first().map(|p| &p.name) {
                late::stored_attrs(m.body.as_deref().unwrap_or(&[]), &mut |b, x, _, _| hit |= x == "message" && matches!(&b.kind, EK::Name(n) if n == me));
            }
            hit
        };
        if !def.methods.iter().any(|m| stores(m)) { return false }
        let Some(init) = def.methods.iter().find(|m| m.name == "__init__").filter(|m| stores(m)) else { return true };
        init.body.iter().flatten().any(|s| syntax::calls_init(s))
    }
    /// Does class `c` need a field `message` that it has not got yet?
    pub fn fresh_message(&self, c: u32, fields: &[FieldInfo], n: &str) -> bool {
        n == "message" && fields.iter().rev().find(|f| f.name == n).is_some_and(|f| self.modules[f.module].is_std) && self.own_message(c)
    }

    /// At the end of `__init__`: every field must have a value.
    pub fn finish_init(&mut self, fx: &mut Fx, def: &Rc<FuncDef>) -> Res<()> {
        let ty = fx.init_of.unwrap();
        let ci = self.class_inst(ty)?;
        for i in 0..self.class_insts[ci].fields.len() {
            let f = self.class_insts[ci].fields[i].clone();
            if fx.flow.dead || fx.flow.assigned.contains(&Var::F(i as u32)) || f.ty == PTR || f.late {
                continue;
            }
            if fx.self_escaped {
                self.mark_late(ci, i, def.span)?;
            } else {
                if let Some(p) = self.class_insts[ci].parent {
                    let pi = self.class_inst(p)?;
                    if i < self.class_insts[pi].fields.len() {
                        return Err(Error::new(def.span, format!("__init__ does not set the inherited field '{}'", f.name))
                            .hint("call super().__init__(...) first"));
                    }
                }
                if !f.declared || self.from_python(f.module) {
                    self.mark_late(ci, i, def.span)?;
                    continue;
                }
                return Err(Error::new(def.span, format!("__init__ does not set field '{}' on every path", f.name))
                    .hint("give it a value, or make it optional ('T?') and set it to None")
                    .note("the field is declared here", f.span));
            }
        }
        Ok(())
    }

    /// `self` becomes visible to other code while some fields are still unset.
    pub fn escape_self(&mut self, fx: &mut Fx, sp: Span) -> Res<()> {
        let Some(ty) = fx.init_of else { return Ok(()) };
        fx.self_escaped = true;
        let ci = self.class_inst(ty)?;
        self.class_insts[ci].init_escapes = true;
        for i in 0..self.class_insts[ci].fields.len() {
            if !fx.flow.assigned.contains(&Var::F(i as u32)) && !fx.flow.dead {
                self.mark_late(ci, i, sp)?;
            }
        }
        Ok(())
    }

    pub fn mark_late(&mut self, ci: usize, i: usize, sp: Span) -> Res<()> {
        let _ = sp;
        if self.class_insts[ci].fields[i].ty == PTR {
            return Ok(());
        }
        self.class_insts[ci].fields[i].late = true;
        Ok(())
    }

    /// Does a value of this type contain references to heap objects?
    pub fn has_refs(&mut self, t: Ty) -> Res<bool> {
        Ok(match self.t.k(t).clone() {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Unit | TyK::Never | TyK::Ptr | TyK::CStr => false,
            TyK::Var(_) => !self.t.is_int_lit(t),
            TyK::Tuple(v) => {
                for x in v {
                    if self.has_refs(x)? {
                        return Ok(true);
                    }
                }
                false
            }
            TyK::Opt(x) => self.has_refs(x)?,
            TyK::Adt(c, _) => match self.class_def(c).kind {
                ClassKind::Struct => {
                    let i = self.class_inst(t)?;
                    for f in self.class_insts[i].fields.clone() {
                        if self.has_refs(f.ty)? {
                            return Ok(true);
                        }
                    }
                    false
                }
                ClassKind::Enum => !self.class_def(c).variants.iter().all(|v| v.fields.is_empty()),
                _ => true,
            },
            _ => true,
        })
    }

    fn check_traits(&mut self, ty: Ty, def: &Rc<ClassDef>) -> Res<()> {
        let mut all = vec![];
        let i = self.class_map[&ty];
        let mut todo = self.class_insts[i].traits.clone();
        while let Some(t) = todo.pop() {
            all.push(t);
            let k = self.class_inst(t)?;
            todo.extend(self.class_insts[k].traits.clone());
        }
        for t in all {
            let (c, _) = self.adt(t).unwrap();
            for m in self.class_def(c).methods.clone() {
                if m.body.is_some() {
                    continue;
                }
                match self.find_method(ty, &m.name)? {
                    Some(f) if f.def.body.is_some() => {
                        if f.def.params.len() != m.params.len() {
                            return Err(Error::new(f.def.span, format!("'{}' takes {} parameters but trait {} declares {}", m.name,
                                f.def.params.len(), self.t.show(t), m.params.len())).note("declared here", m.span));
                        }
                    }
                    _ => {
                        return Err(Error::new(def.span, format!("class '{}' does not implement '{}' required by {}", def.name, m.name, self.t.show(t)))
                            .note("declared here", m.span))
                    }
                }
            }
        }
        Ok(())
    }

    /// Own methods, then the parent chain, then trait defaults, then abstract declarations.
    pub fn find_method(&mut self, ty: Ty, name: &str) -> Res<Option<Method>> {
        if name.starts_with('$') && !name.starts_with("$into ") {
            return self.hidden(ty, name); // see special.rs
        }
        if name.starts_with("$into ") {
            // a version of a method that changes what it would return, see copies.rs
            let mut cur = Some(ty);
            while let Some(t) = cur {
                if let Some(m) = self.into.get(&(t, name.to_string())) {
                    return Ok(Some(m.clone()));
                }
                let i = self.class_inst(t)?;
                cur = self.class_insts[i].parent;
            }
            return Ok(None);
        }
        let mut abstract_one = None;
        let mut chain = vec![ty];
        let mut cur = ty;
        loop {
            let i = self.class_inst(cur)?;
            match self.class_insts[i].parent {
                Some(p) => {
                    chain.push(p);
                    cur = p;
                }
                None => break,
            }
        }
        let mut order = chain.clone();
        let mut k = 0;
        // breadth-first over traits of the whole chain
        while k < order.len() {
            let i = self.class_inst(order[k])?;
            for t in self.class_insts[i].traits.clone() {
                if !order.contains(&t) {
                    order.push(t);
                }
            }
            k += 1;
        }
        for t in order {
            let (c, _) = self.adt(t).unwrap();
            if let Some(m) = self.class_def(c).methods.iter().find(|m| m.name == name) {
                let r = Method { owner: t, def: m.clone(), module: self.classes[c as usize].module };
                if r.def.body.is_some() {
                    return Ok(Some(r));
                }
                abstract_one.get_or_insert(r);
            }
        }
        Ok(abstract_one)
    }

    /// Whether some subclass or implementer (anywhere in the program) defines `name` too.
    pub fn is_virtual(&self, c: u32, name: &str) -> bool {
        if self.class_def(c).kind == ClassKind::Trait {
            return true;
        }
        self.class_def(c).kind == ClassKind::Class && (name.starts_with("$static ") || name.starts_with("$any ") || self.below(c).into_iter().any(|k| self.class_def(k).methods.iter().any(|m| m.name == name)))
    }

    pub fn is_sub(&mut self, a: Ty, b: Ty) -> Res<bool> {
        let (a, b) = (self.t.resolve(a), self.t.resolve(b));
        if a == b {
            return Ok(true);
        }
        let (Some((ca, _)), Some((cb, _))) = (self.adt(a), self.adt(b)) else { return Ok(false) };
        if ca == cb {
            return Ok(self.t.can_unify(a, b) && self.t.unify(a, b));
        }
        if !matches!(self.class_def(ca).kind, ClassKind::Class | ClassKind::Trait) || self.class_def(ca).bases.is_empty() {
            return Ok(false);
        }
        let i = self.class_inst(a)?;
        let ups: Vec<Ty> = self.class_insts[i].parent.into_iter().chain(self.class_insts[i].traits.clone()).collect();
        for u in ups {
            if self.is_sub(u, b)? {
                return Ok(true);
            }
        }
        Ok(false)
    }

    fn common_base(&mut self, a: Ty, b: Ty) -> Res<Option<Ty>> {
        let mut order = vec![a];
        let mut k = 0;
        while k < order.len() {
            if self.is_sub(b, order[k])? {
                return Ok(Some(order[k]));
            }
            if matches!(self.kind_of(order[k]), Some(ClassKind::Class | ClassKind::Trait)) {
                let i = self.class_inst(order[k])?;
                order.extend(self.class_insts[i].parent);
                order.extend(self.class_insts[i].traits.clone());
            }
            k += 1;
        }
        Ok(None)
    }

    /// Two ways through the code meet. A variable known to be a Dog on one and an Animal on the other is an Animal after them.
    pub fn merge_flow(&mut self, a: Flow, b: Flow) -> Flow {
        let mut both = vec![];
        if !a.dead && !b.dead {
            both.extend(a.narrow.iter().filter_map(|(p, x)| b.narrow.get(p).filter(|y| *y != x).map(|y| (p.clone(), *x, *y))));
        }
        let mut r = Flow::merge(a, b);
        both.sort();
        for (p, x, y) in both {
            if self.adt(x).is_some() && self.adt(y).is_some() {
                if let Ok(Some(t)) = self.common_base(x, y) {
                    r.narrow.insert(p, t);
                }
            }
        }
        r
    }

    /// The smallest type both sides convert to.
    pub fn join(&mut self, a: Ty, b: Ty) -> Res<Option<Ty>> {
        let (a, b) = (self.t.sh(a), self.t.sh(b));
        if self.t.is_int_lit(a) && self.t.is_float(b) {
            return Ok(Some(b));
        }
        if self.t.is_int_lit(b) && self.t.is_float(a) {
            return Ok(Some(a));
        }
        if self.is_complex(a) && self.t.is_num(b) || self.is_complex(b) && self.t.is_num(a) {
            return Ok(Some(if self.t.is_num(a) { b } else { a }));
        }
        if self.t.can_unify(a, b) {
            self.t.unify(a, b);
            return Ok(Some(a));
        }
        Ok(match (self.t.k(a).clone(), self.t.k(b).clone()) {
            (TyK::Never, _) => Some(b),
            (_, TyK::Never) => Some(a),
            (TyK::Py, x) | (x, TyK::Py) if !matches!(x, TyK::Unit | TyK::Opt(_) | TyK::Adt(..) | TyK::Iter(_) | TyK::Task(_) | TyK::Chan(_) | TyK::File) => Some(PY),
            (TyK::Unit, _) if !self.t.is_var(b) => Some(self.t.opt(b)),
            (_, TyK::Unit) => Some(self.t.opt(a)),
            (TyK::Opt(x), TyK::Opt(y)) => self.join(x, y)?.map(|j| self.t.opt(j)),
            (TyK::Opt(x), _) => self.join(x, b)?.map(|j| self.t.opt(j)),
            (_, TyK::Opt(y)) => self.join(a, y)?.map(|j| self.t.opt(j)),
            (TyK::Int(x), TyK::Int(y)) => Some(if x.fits_in(y) { b } else if y.fits_in(x) { a } else if x.fits_in(IntK::I64) && y.fits_in(IntK::I64) { INT } else { return Ok(None) }),
            (TyK::F64, _) if self.t.is_num(b) => Some(a),
            (_, TyK::F64) if self.t.is_num(a) => Some(b),
            (TyK::Adt(..), _) if self.plain_value(b) && self.is_json(a) => Some(a),
            (_, TyK::Adt(..)) if self.plain_value(a) && self.is_json(b) => Some(b),
            (TyK::Adt(..), TyK::Adt(..)) => self.common_base(a, b)?,
            // another function joins a list or variable of functions
            (TyK::Fn(ps, _), TyK::Item(y)) if self.plain_arity(y) == Some(ps.len()) => Some(a),
            (TyK::Item(x), TyK::Fn(ps, _)) if self.plain_arity(x) == Some(ps.len()) => Some(b),
            (TyK::Item(x), TyK::Item(y)) => match (self.item_fn_type(x)?, self.item_fn_type(y)?) {
                (Some(p), Some(q)) if p == q => Some(p),
                _ => {
                    match (self.plain_arity(x), self.plain_arity(y)) {
                        (Some(m), Some(n)) if m == n => {
                            let sp = self.items[y as usize].def.span;
                            let ps = (0..n).map(|_| self.t.var(sp, "parameter of this function")).collect();
                            let r = self.t.var(sp, "result of this function");
                            Some(self.t.mk(TyK::Fn(ps, r)))
                        }
                        _ => None,
                    }
                }
            },
            (TyK::Item(x), TyK::Fn(..)) => if self.item_fn_type(x)? == Some(b) { Some(b) } else { None },
            (TyK::Fn(..), TyK::Item(x)) => if self.item_fn_type(x)? == Some(a) { Some(a) } else { None },
            // (1, 2) and (1, 2, 3)
            (TyK::Tuple(x), TyK::Tuple(y)) if x.len() != y.len() => {
                let mut all = x.into_iter().chain(y);
                let mut ty = all.next().unwrap();
                for t in all {
                    ty = match self.join(ty, t)? {
                        Some(j) => j,
                        None => return Ok(None),
                    };
                }
                let ty = self.t.settle(ty);
                Some(self.vartuple(ty))
            }
            (TyK::Tuple(x), TyK::Adt(..)) | (TyK::Adt(..), TyK::Tuple(x)) if self.is_vartuple(a).or(self.is_vartuple(b)).is_some() => {
                let t = self.is_vartuple(a).or(self.is_vartuple(b)).unwrap();
                let mut ty = t;
                for y in x {
                    ty = match self.join(ty, y)? {
                        Some(j) => j,
                        None => return Ok(None),
                    };
                }
                Some(self.vartuple(ty))
            }
            (TyK::Tuple(x), TyK::Tuple(y)) if x.len() == y.len() => {
                let mut v = vec![];
                for (p, q) in x.into_iter().zip(y) {
                    match self.join(p, q)? {
                        Some(j) => v.push(j),
                        None => return Ok(None),
                    }
                }
                Some(self.t.mk(TyK::Tuple(v)))
            }
            _ => None,
        })
    }

    /// Number of arguments a function needs, when it is not a built-in or variadic one.
    fn plain_arity(&self, i: u32) -> Option<usize> {
        let it = &self.items[i as usize];
        let ps = &it.def.params[it.bound.is_some() as usize..];
        if it.callee.is_some() || ps.iter().any(|p| p.star || p.only == 2 && p.default.is_none()) { None } else { Some(ps.iter().filter(|p| p.default.is_none()).count()) }
    }

    /// `fn(...) -> ...` type of a fully annotated function. Such a value is called by position, so what can only be given by name keeps its default value and
    /// is no part of the type: `for h in (sha256, md5): h(data)`, where both have `*, usedforsecurity=True`.
    pub fn item_fn_type(&mut self, i: u32) -> Res<Option<Ty>> {
        if self.items[i as usize].callee.is_some() {
            return Ok(None);
        }
        let it = &self.items[i as usize];
        let (def, module, env, skip) = (it.def.clone(), it.module, it.tparams.clone(), it.bound.is_some() as usize);
        let bound_env = it.bound;
        let mut env = env;
        if let Some(b) = bound_env {
            env.extend(self.class_env(b));
        }
        if !def.tparams.is_empty() || def.params.iter().skip(skip).any(|p| !p.typed() || p.star || p.only == 2 && p.default.is_none()) {
            return Ok(None);
        }
        let mut ps = vec![];
        for p in def.params.iter().skip(skip) {
            ps.push(self.resolve_type(p.ty.as_ref().unwrap(), module, &env)?);
        }
        let ret = match &def.ret {
            Some(r) => self.resolve_type(r, module, &env)?,
            None => {
                let id = self.item_inst(None, i, ps.clone(), def.span)?;
                self.insts[id as usize].ret
            }
        };
        let ret = self.t.settle(ret);
        ps.truncate(def.params.iter().skip(skip).take_while(|p| p.only != 2).count());
        Ok(Some(self.t.mk(TyK::Fn(ps, ret))))
    }

    pub fn item_inst(&mut self, fx: Option<&Fx>, i: u32, params: Vec<Ty>, at: Span) -> Res<InstId> {
        let it = &self.items[i as usize];
        let (def, module, top, bound) = (it.def.clone(), it.module, it.top_level, it.bound);
        if let Some(b) = bound {
            let owner = self.find_method(b, &def.name)?.map(|m| m.owner).unwrap_or(b);
            return self.instantiate(fx, &def, module, Some(owner), None, params, HashMap::new(), at);
        }
        self.instantiate(fx, &def, module, None, if top { None } else { Some(i) }, params, HashMap::new(), at)
    }

    // ---------------------------------------------------------------- virtual calls

    /// The methods that a class inherits or declares without a body.
    pub fn abstract_methods(&mut self, c: u32) -> Res<Vec<String>> {
        let (mut names, mut at) = (vec![], Some(c));
        while let Some(k) = at {
            names.extend(self.class_def(k).methods.iter().filter(|m| m.has_decorator("abstractmethod")).map(|m| m.name.clone()));
            let (def, module) = (self.class_def(k).clone(), self.classes[k as usize].module);
            at = def.bases.iter().find_map(|b| match &b.kind {
                TK::Name(n, _) => match self.lookup_dotted(module, n) {
                    Some(Sym::Class(x)) if x != k && self.class_def(x).kind == ClassKind::Class => Some(x),
                    _ => None,
                },
                _ => None,
            });
            if names.len() > 1000 {
                break;
            }
        }
        if names.is_empty() || !self.class_def(c).tparams.is_empty() {
            return Ok(vec![]);
        }
        names.sort();
        names.dedup();
        let ty = self.t.mk(TyK::Adt(c, vec![]));
        let mut out = vec![];
        for n in names {
            if self.find_method(ty, &n)?.is_some_and(|m| m.def.has_decorator("abstractmethod")) {
                out.push(n);
            }
        }
        Ok(out)
    }

    /// `def` for calls that pass only the parameters `given`: the other ones get their defaults at the start of the body.
    fn trimmed_def(&mut self, def: &Rc<FuncDef>, given: &[usize]) -> Option<Rc<FuncDef>> {
        let n = def.params.len() - 1;
        if given.len() == n && given.iter().enumerate().all(|(i, g)| i == *g) {
            return Some(def.clone());
        }
        if given.iter().any(|g| *g >= n) || (0..n).any(|i| !given.contains(&i) && (def.params[i + 1].default.is_none() || def.params[i + 1].star)) {
            return None;
        }
        let key = (def_key(def), given.to_vec());
        if let Some((_, d)) = self.trimmed.get(&key) {
            return Some(d.clone());
        }
        let mut d = (**def).clone();
        let mut head = vec![];
        for (i, p) in def.params.iter().skip(1).enumerate().filter(|(i, _)| !given.contains(i)) {
            let _ = i;
            let (me, v) = (name_expr(&p.name, p.span), p.default.clone().unwrap());
            head.push(Stmt { kind: match &p.ty { Some(t) => SK::AnnAssign(me, t.clone(), Some(v)), None => SK::Assign(vec![me], v) }, span: p.span });
        }
        d.params = def.params.iter().enumerate().filter(|(i, _)| *i == 0 || given.contains(&(i - 1))).map(|x| x.1.clone()).collect();
        d.body = d.body.map(|b| head.into_iter().chain(b).collect());
        let d = Rc::new(d);
        self.trimmed.insert(key, (def.clone(), d.clone()));
        Some(d)
    }

    /// Can a method that returns `got` stand in for one that returns `want`? The dispatcher converts the result.
    fn result_fits(&mut self, got: Ty, want: Ty) -> Res<bool> {
        if got == NEVER || self.t.unify(want, got) || self.is_sub(got, want)? {
            return Ok(true);
        }
        Ok(match (self.t.k(got).clone(), self.t.k(want).clone()) {
            (TyK::Int(_) | TyK::F32, TyK::F64) => true,
            (TyK::Int(a), TyK::Int(b)) => a.fits_in(b),
            (TyK::Unit, TyK::Opt(_)) => true,
            (TyK::Opt(a), TyK::Opt(b)) => self.result_fits(a, b)?,
            (_, TyK::Opt(b)) => self.result_fits(got, b)?,
            _ => false,
        })
    }

    pub fn virtual_method(&mut self, recv: Ty, name: &str, params: Vec<Ty>, given: Vec<usize>, at: Span) -> Res<u32> {
        let recv = self.t.resolve(recv);
        let params: Vec<Ty> = params.into_iter().map(|p| self.t.settle(p)).collect();
        if let Some(&v) = self.virt_map.get(&(recv, name.to_string(), params.clone(), given.clone())) {
            return Ok(v);
        }
        let m = self.find_method(recv, name)?.expect("method exists");
        let env = self.class_env(m.owner);
        let ret = match &m.def.ret {
            Some(r) => self.resolve_type(r, m.module, &env)?,
            None => match self.hint_of(&Spot::Method(self.adt(recv).unwrap().0, name.to_string())) {
                Some(t) if env.is_empty() => t,
                _ => match self.open_result(&m.def) {
                    UNIT => self.t.var(m.def.span, "return value"), // an override may return something
                    t => t,
                },
            },
        };
        self.runtime_errors(recv)?;
        let v = self.virts.len() as u32;
        self.virts.push(Virt { recv, method: name.to_string(), params: params.clone(), given: given.clone(), ret, impls: vec![], span: at });
        self.virt_map.insert((recv, name.to_string(), params, given), v);
        // the receiver's own version first: it usually fixes the return type
        self.class_inst(recv)?;
        let mut tys: Vec<Ty> = vec![recv];
        tys.extend(self.class_insts.iter().map(|c| c.ty).filter(|t| *t != recv));
        for t in tys {
            self.add_impl(v, t)?;
        }
        Ok(v)
    }

    pub fn add_impl(&mut self, v: u32, ty: Ty) -> Res<()> {
        let ty = self.t.resolve(ty);
        if self.kind_of(ty) != Some(ClassKind::Class) || self.t.open_var(ty).is_some() {
            return Ok(()); // see `settle_open_classes`
        }
        // Only a comparison: a queue of texts somewhere in the program says nothing about the elements of another queue, whose type may still be open
        let recv = self.t.resolve(self.virts[v as usize].recv);
        if self.is_below(ty, recv)? {
            return self.add_version(v, ty);
        }
        if self.t.open_var(recv).is_some() {
            self.undecided.push((v, ty)); // see `offer_again`
        }
        Ok(())
    }
    pub fn add_version(&mut self, v: u32, ty: Ty) -> Res<()> {
        let known: Vec<Ty> = self.virts[v as usize].impls.iter().map(|x| x.0).collect();
        if known.into_iter().any(|t| self.t.resolve(t) == ty) {
            return Ok(());
        }
        let (recv, name, params, given, at) = {
            let x = &self.virts[v as usize];
            (x.recv, x.method.clone(), x.params.clone(), x.given.clone(), x.span)
        };
        let Some(mut m) = self.find_method(ty, &name)? else { return Ok(()) };
        let Some(body) = &m.def.body else { return Ok(()) };
        let (class, targs) = self.adt(ty).unwrap();
        let empty = body.iter().all(|s| matches!(&s.kind, SK::Pass | SK::Expr(Expr { kind: EK::Str(_), .. })));
        if empty && targs.is_empty() && m.def.ret.is_none() && self.is_virtual(class, &name) && !self.created.contains(&class) && !self.hints.contains_key(&Spot::Field(class, "$created".into())) {
            self.empty_versions.insert(class);
            return Ok(());
        }
        let env = self.class_env(m.owner);
        let total = m.def.params.len() - 1;
        match self.trimmed_def(&m.def, &given) {
            Some(d) => m.def = d,
            None if name.starts_with('$') => {
                let why = format!("it takes {total} argument(s) but {} given", params.len());
                let i = self.no_version(&m, params, &why, at)?;
                self.virts[v as usize].impls.push((ty, i));
                return Ok(());
            }
            None => return Err(Error::new(m.def.span, format!("override of '{name}' takes {total} parameter(s) but the call passes {}", params.len())).note("called here", at)),
        }
        let hidden = name.starts_with('$');
        for (p, want) in m.def.params.iter().skip(1).zip(&params).filter(|_| !hidden) {
            if let Some(t) = &p.ty {
                let t = self.resolve_type(t, m.module, &env)?;
                if !self.t.can_unify(t, *want) {
                    return Err(Error::new(p.span, format!("override of '{name}' takes {} here but the overridden method takes {}", self.t.show(t), self.t.show(*want))));
                }
            }
        }
        self.virts[v as usize].impls.push((ty, u32::MAX));
        let slot = self.virts[v as usize].impls.len() - 1;
        let made = if hidden { self.version(&m, params.clone(), at) } else { self.instantiate(None, &m.def, m.module, Some(m.owner), None, params.clone(), HashMap::new(), at) };
        let inst = match made {
            Ok(i) => i,
            Err(e) => {
                self.virts[v as usize].impls.remove(slot);
                return Err(e);
            }
        };
        self.virts[v as usize].impls[slot].1 = inst;
        let (ret, got) = (self.virts[v as usize].ret, if self.insts[inst as usize].raises { NEVER } else { self.insts[inst as usize].ret });
        if self.result_fits(got, ret)? {
            return Ok(());
        }
        // The other versions return nothing, and this one was found to return nothing but None. Not while its body is still being checked: a value
        // that turns up later would be lost without a word.
        if self.t.sh(ret) == UNIT && self.insts[inst as usize].done && matches!(self.t.k(self.t.sh(got)), TyK::Opt(x) if self.t.is_var(*x)) {
            return Ok(());
        }
        if self.find_method(recv, &name)?.is_some_and(|b| b.def.ret.is_none()) {
            if let Some(w) = self.widest(ret, got)? {
                if self.note_type(Spot::Method(self.adt(recv).unwrap().0, name.clone()), w)? {
                    return Ok(());
                }
            }
        }
        if hidden {
            let why = format!("its result is {}, but other classes have {}", self.t.show(got), self.t.show(ret));
            self.virts[v as usize].impls[slot].1 = self.no_version(&m, params, &why, at)?;
            return Ok(());
        }
        // Un-annotated methods returning different subclasses: widen while nobody depends on it.
        Err(Error::new(m.def.span, format!("override of '{name}' returns {} but other versions return {}", self.t.show(got), self.t.show(ret)))
            .hint("annotate the return type of the base method"))
    }

    // ---------------------------------------------------------------- conversions

    /// Is this the type `complex`? It is a struct of the prelude; numbers become one where one is needed, as int becomes float.
    pub fn is_complex(&self, t: Ty) -> bool {
        self.adt(t).is_some_and(|(c, _)| self.classes[c as usize].module == self.prelude && self.classes[c as usize].def.name == "complex")
    }
    /// A number, bool or text, and bytes, which stay the same object: what a json.Value can take over without anybody noticing. (Another list or a dict would become
    /// a second object: json.of(xs) says so.)
    pub(super) fn plain_value(&self, t: Ty) -> bool {
        self.t.is_int_lit(t) || matches!(self.t.k(t), TyK::List(x) if self.t.sh(*x) == U8) || matches!(self.t.k(t), TyK::Str | TyK::Bool | TyK::F64 | TyK::F32) || matches!(self.t.k(t), TyK::Int(k) if k.fits_in(IntK::I64))
    }
    /// A plain value or None where a json.Value is expected: `row.append(5)`, `data["n"] or 1`
    fn to_json(&mut self, fx: Option<&Fx>, e: TE) -> Res<TE> {
        let sp = e.sp;
        if self.t.is_int_lit(e.ty) {
            self.t.unify(e.ty, INT);
        }
        let (name, e) = if matches!(e.k, TX::None) { ("$json._null", te(TX::Int(0), INT, sp)) } else { ("$json.of", e) };
        let Some(Sym::Func(d)) = self.lookup(0, name) else { panic!("json lacks {name}") };
        let m = self.modules.iter().position(|m| m.is_std && m.name == "json").unwrap();
        let i = self.instantiate(fx, &d, m, None, None, vec![e.ty], HashMap::new(), sp)?;
        Ok(te(TX::Call(i, vec![e]), self.insts[i as usize].ret, sp))
    }

    /// Implicit conversion; gives the expression back when there is none.
    pub fn convert(&mut self, fx: Option<&Fx>, e: TE, to: Ty) -> Res<Result<TE, TE>> {
        let store = self.before_store(e.ty, to);
        let r = self.convert_to(fx, e, to)?;
        self.after_store(store, r.is_ok());
        Ok(r)
    }
    /// The same for a variable: it may be the x of `for x in xs`, and what it gets now is no element of xs.
    pub fn convert_variable(&mut self, fx: &Fx, e: TE, to: Ty) -> Res<Result<TE, TE>> {
        let outer = std::mem::replace(&mut self.loosely, matches!(self.t.top(to), TyK::Var(_)));
        let r = self.convert(Some(fx), e, to);
        self.loosely = outer;
        r
    }
    pub fn coerce_variable(&mut self, fx: &Fx, e: TE, to: Ty, what: &str) -> Res<TE> {
        if matches!(self.t.top(to), TyK::Var(_)) { self.coerce_use(fx, e, to, what) } else { self.coerce(fx, e, to, what) }
    }
    /// The same for a value that is only compared, or looked for: nothing is stored.
    pub fn convert_use(&mut self, fx: &Fx, e: TE, to: Ty) -> Res<Result<TE, TE>> {
        let outer = std::mem::replace(&mut self.loosely, true);
        let r = self.convert(Some(fx), e, to);
        self.loosely = outer;
        r
    }
    pub fn coerce_use(&mut self, fx: &Fx, e: TE, to: Ty, what: &str) -> Res<TE> {
        let outer = std::mem::replace(&mut self.loosely, true);
        let r = self.coerce(fx, e, to, what);
        self.loosely = outer;
        r
    }
    fn convert_to(&mut self, fx: Option<&Fx>, e: TE, to: Ty) -> Res<Result<TE, TE>> {
        let (from, to) = (self.t.sh(e.ty), self.t.sh(to));
        if from == to {
            return Ok(Ok(e));
        }
        let sp = e.sp;
        if self.is_complex(to) && self.t.is_num(from) {
            // 0 and 2.5 where a complex number belongs
            return Ok(match self.convert(fx, e, FLOAT)? {
                Ok(x) => Ok(te(TX::New(None, vec![x, te(TX::Float(0.0), FLOAT, sp)], vec![]), to, sp)),
                Err(e) => Err(e),
            });
        }
        let (kf, kt) = (self.t.k(from).clone(), self.t.k(to).clone());
        let ok = |e: TE| Ok(Ok(e));
        if let (TyK::F64, TyK::F32, Some(fx), false) = (&kf, &kt, fx, is_const(&e)) {
            if self.narrow(fx, &e) {
                return ok(te(TX::Num(bx(e)), to, sp));
            }
        }
        if matches!(kt, TyK::Adt(..)) && (self.plain_value(from) || matches!(e.k, TX::None)) && self.is_json(to) {
            return Ok(Ok(self.to_json(fx, e)?));
        }
        match (&kf, &kt) {
            (TyK::Never, _) => return ok(te(TX::Op("never", vec![e]), to, sp)),
            (TyK::Var(_), _) if self.t.is_int_lit(from) => match &kt {
                TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Var(_) if is_const(&e) => {
                    self.t.unify(from, to);
                    return ok(e);
                }
                TyK::Var(_) => {
                    self.t.unify(from, to);
                    return ok(e);
                }
                TyK::Int(IntK::I64) => {
                    self.t.unify(from, to);
                    return ok(e);
                }
                TyK::F64 => return ok(te(TX::Num(bx(e)), to, sp)),
                TyK::Int(_) | TyK::F32 => {
                    self.t.unify(from, INT);
                    return Ok(Err(e));
                }
                _ => {}
            },
            (_, TyK::Var(_)) => {
                if self.t.is_int_lit(to) {
                    if let TyK::Int(k) = kf {
                        if k != IntK::I64 && k.fits_in(IntK::I64) {
                            self.t.unify(to, INT);
                            return ok(te(TX::Num(bx(e)), INT, sp));
                        }
                    }
                }
                return Ok(if self.t.unify(from, to) { Ok(e) } else { Err(e) });
            }
            (TyK::Var(_), TyK::Opt(b)) => {
                // an element of unknown type stored in an optional: it is a plain value
                let b = *b;
                return Ok(if self.t.unify(from, b) { Ok(te(TX::Some(bx(e)), to, sp)) } else { Err(e) });
            }
            (TyK::Var(_), _) => return Ok(if self.t.unify(from, to) { Ok(e) } else { Err(e) }),
            _ => {}
        }
        match (kf, kt) {
            (_, TyK::Py) => return self.into_py(fx, e),
            (TyK::Py, _) => return Ok(self.from_py(e, to)),
            // name: str = data["name"]
            (TyK::Adt(..), TyK::Str | TyK::Int(IntK::I64) | TyK::F64 | TyK::Bool) if self.is_json(from) => {
                let m = match self.t.k(to) {
                    TyK::Str => "as_str",
                    TyK::Int(_) => "as_int",
                    TyK::F64 => "as_float",
                    _ => "as_bool",
                };
                let m = self.find_method(from, m)?.expect("a method of json.Value");
                let inst = self.instantiate(fx, &m.def, m.module, Some(m.owner), None, vec![], HashMap::new(), sp)?;
                let ty = self.insts[inst as usize].ret;
                return ok(te(TX::Call(inst, vec![e]), ty, sp));
            }
            (TyK::Adt(..), TyK::List(x)) if self.t.sh(x) == U8 && self.is_json(from) => {
                let m = self.find_method(from, "as_bytes")?.expect("a method of json.Value");
                let inst = self.instantiate(fx, &m.def, m.module, Some(m.owner), None, vec![], HashMap::new(), sp)?;
                return ok(te(TX::Call(inst, vec![e]), self.insts[inst as usize].ret, sp));
            }
            // open(Path("a.txt"))
            (TyK::Adt(..), TyK::Str) if self.find_method(from, "__fspath__")?.is_some() => {
                let m = self.find_method(from, "__fspath__")?.unwrap();
                let inst = self.instantiate(fx, &m.def, m.module, Some(m.owner), None, vec![], HashMap::new(), sp)?;
                return ok(te(TX::Call(inst, vec![e]), STR, sp));
            }
            (TyK::Adt(..), TyK::List(t)) if self.is_vartuple(from).is_some_and(|x| self.t.can_unify(x, t)) => {
                // a tuple where a list is expected: a copy
                let l = self.vartuple_list(e)?;
                self.t.unify(l.ty, to);
                return ok(te(TX::Op("list.copy", vec![l]), to, sp));
            }
            (TyK::Tuple(items), TyK::Adt(..)) if self.is_vartuple(to).is_some() => {
                let t = self.is_vartuple(to).unwrap();
                if let (TX::Tuple(v), true) = (&e.k, items.len() < 2 || matches!(e.k, TX::Tuple(_))) {
                    let mut out = vec![];
                    for x in v.clone() {
                        match self.convert(fx, x, t)? {
                            Ok(x) => out.push(x),
                            Err(_) => return Ok(Err(e)),
                        }
                    }
                    let lt = self.t.list(t);
                    return ok(self.new_vartuple(te(TX::List(out), lt, sp))?);
                }
                // a tuple in a variable
                if !matches!(e.k, TX::Local(_)) || !items.iter().all(|x| self.t.can_unify(*x, t)) {
                    return Ok(Err(e));
                }
                let v = items.iter().enumerate().map(|(i, x)| te(TX::TupleGet(bx(e.clone()), i as u32), *x, sp)).collect();
                items.iter().for_each(|x| {
                    self.t.unify(*x, t);
                });
                let lt = self.t.list(t);
                return ok(self.new_vartuple(te(TX::List(v), lt, sp))?);
            }
            (_, TyK::Unit) if matches!(e.k, TX::None) => return ok(te(TX::None, UNIT, sp)),
            (TyK::Unit, TyK::Opt(_)) if matches!(e.k, TX::None) => return ok(te(TX::None, to, sp)),
            (TyK::Opt(a), TyK::Opt(b)) => {
                if matches!(e.k, TX::None) {
                    return ok(te(TX::None, to, sp));
                }
                if self.t.can_unify(a, b) {
                    self.t.unify(a, b);
                    return ok(e);
                }
                if self.adt(a).is_some() && self.is_sub(a, b)? {
                    return ok(te(TX::Cast(bx(e), false), to, sp));
                }
            }
            // `port: int? = doc["port"]`: null is None
            (TyK::Adt(..), TyK::Opt(b)) if self.is_json(from) && matches!(self.t.k(b), TyK::Str | TyK::Int(IntK::I64) | TyK::F64 | TyK::Bool) => {
                let m = match self.t.k(b) {
                    TyK::Str => "_maybe_str",
                    TyK::Int(_) => "_maybe_int",
                    TyK::F64 => "_maybe_float",
                    _ => "_maybe_bool",
                };
                let m = self.find_method(from, m)?.expect("a method of json.Value");
                let inst = self.instantiate(fx, &m.def, m.module, Some(m.owner), None, vec![], HashMap::new(), sp)?;
                let ty = self.insts[inst as usize].ret;
                return ok(te(TX::Call(inst, vec![e]), ty, sp));
            }
            (_, TyK::Opt(b)) => {
                return Ok(match self.convert(fx, e, b)? {
                    Ok(x) => Ok(te(TX::Some(bx(x)), to, sp)),
                    Err(x) => Err(x),
                })
            }
            (TyK::Int(a), TyK::Int(b)) if a.fits_in(b) => return ok(te(TX::Num(bx(e)), to, sp)),
            (TyK::Int(_) | TyK::F32, TyK::F64) => return ok(te(TX::Num(bx(e)), to, sp)),
            (TyK::Int(k), TyK::F32) if k.bits() <= 16 => return ok(te(TX::Num(bx(e)), to, sp)),
            (TyK::F64, TyK::F32) if is_const(&e) => {
                let mut e = e;
                retype_float(&mut e);
                return ok(e);
            }
            (TyK::Str, TyK::CStr) => return ok(te(TX::Op("cstr", vec![e]), to, sp)),
            // a list of numbers, or of structs and tuples of numbers, as a C array: valid until the list grows
            (TyK::List(x), TyK::Ptr) if self.has_refs(x).is_ok_and(|r| !r) => return ok(te(TX::Op("list.ptr", vec![e]), to, sp)),
            (TyK::Adt(..), TyK::Adt(..)) => {
                if self.is_sub(from, to)? {
                    return ok(te(TX::Cast(bx(e), false), to, sp));
                }
            }
            // an object with __call__
            (TyK::Adt(..), TyK::Fn(ps, _)) if self.find_method(from, "__call__")?.is_some() => {
                return self.convert_calling(fx, e, "__call__".into(), self.prelude, None, ps.len(), to);
            }
            (TyK::Item(i), TyK::Fn(ps, r)) => {
                let wrap = {
                    let it = &self.items[i as usize];
                    let dynamic = it.bound.and_then(|b| self.adt(b)).is_some_and(|(c, _)| self.is_virtual(c, &it.def.name));
                    it.callee.is_some() || dynamic
                };
                if wrap {
                    return self.convert_through(fx, e, i, ps.len(), to);
                }
                let it = &self.items[i as usize];
                let n = it.def.params.len() - it.bound.is_some() as usize;
                if n > ps.len() && it.def.params.iter().skip(it.bound.is_some() as usize + ps.len()).all(|p| p.default.is_some()) {
                    return self.convert_through(fx, e, i, ps.len(), to);
                }
                if n != ps.len() {
                    return Ok(Err(e));
                }
                let env = it.tparams.clone();
                let (def, module, skip) = (it.def.clone(), it.module, it.bound.is_some() as usize);
                let mut env2 = env;
                if let Some(b) = it.bound {
                    env2.extend(self.class_env(b));
                }
                for (p, want) in def.params.iter().skip(skip).zip(&ps) {
                    if let (Some(t), true) = (&p.ty, def.tparams.is_empty()) {
                        let t = self.resolve_type(t, module, &env2)?;
                        if !self.t.unify(t, *want) {
                            return Ok(Err(e));
                        }
                    }
                }
                if ps.iter().any(|p| self.t.open_var(*p).is_some_and(|v| !self.t.vars[v as usize].int_lit)) {
                    // the parameter types are fixed by the first call
                    self.deferred.push(Deferred { item: i, ty: to, sp, inst: None });
                    let k = self.deferred.len() as u32 - 1;
                    return ok(te(TX::ItemFnLater(bx(e), k), to, sp));
                }
                if let (true, Some(t), true) = (self.postpone, &def.ret, def.params.iter().skip(skip).all(|p| p.ty.is_some())) {
                    let t = self.resolve_type(t, module, &env2)?;
                    if self.t.unify(r, t) {
                        self.deferred.push(Deferred { item: i, ty: to, sp, inst: None });
                        let k = self.deferred.len() as u32 - 1;
                        return ok(te(TX::ItemFnLater(bx(e), k), to, sp));
                    }
                }
                let inst = self.item_inst(fx, i, ps, sp)?;
                let got = self.insts[inst as usize].ret;
                if !(self.t.sh(got) == NEVER || self.t.unify(r, got)) {
                    // allow int -> float and subclass results through a generated adapter
                    return Ok(Err(e));
                }
                return ok(te(TX::ItemFn(bx(e), inst), to, sp));
            }
            (TyK::Tuple(a), TyK::Tuple(b)) if a.len() == b.len() => {
                if self.t.can_unify(from, to) {
                    self.t.unify(from, to);
                    return ok(e);
                }
                if let TX::Tuple(v) = e.k {
                    let mut out = vec![];
                    let mut bad = false;
                    for (x, t) in v.into_iter().zip(b) {
                        match self.convert(fx, x, t)? {
                            Ok(x) => out.push(x),
                            Err(x) => {
                                bad = true;
                                out.push(x)
                            }
                        }
                    }
                    let e = te(TX::Tuple(out), if bad { from } else { to }, sp);
                    return Ok(if bad { Err(e) } else { Ok(e) });
                }
                return Ok(Err(e));
            }
            _ => {}
        }
        if self.t.can_unify(from, to) {
            self.t.unify(from, to);
            return ok(e);
        }
        Ok(Err(e))
    }

    /// Specialises functions that were waiting for the parameter types of function type `t`.
    pub fn settle_deferred(&mut self, fx: Option<&Fx>, all: bool) -> Res<()> {
        for k in 0..self.deferred.len() {
            let (item, ty, sp) = (self.deferred[k].item, self.deferred[k].ty, self.deferred[k].sp);
            let TyK::Fn(ps, r) = self.t.k(ty).clone() else { unreachable!() };
            let open = ps.iter().any(|p| self.t.open_var(*p).is_some_and(|v| !self.t.vars[v as usize].int_lit));
            if self.deferred[k].inst.is_some() || (open && !all) {
                continue;
            }
            if open {
                return Err(Error::new(sp, "this function is never called, so its parameter types are unknown").hint("annotate it, or remove it"));
            }
            self.deferred[k].inst = Some(0);
            let inst = self.item_inst(fx, item, ps, sp)?;
            self.deferred[k].inst = Some(inst);
            let got = self.insts[inst as usize].ret;
            if self.t.sh(got) != NEVER && !self.t.unify(r, got) {
                let (g, w) = (self.t.show(got), self.t.show(r));
                return Err(Error::new(sp, format!("this function returns {g} but the other ones return {w}")));
            }
        }
        Ok(())
    }

    /// Converts callable item `i` through a small lambda with `n` parameters that calls it.
    fn convert_through(&mut self, fx: Option<&Fx>, e: TE, i: u32, n: usize, to: Ty) -> Res<Result<TE, TE>> {
        let (name, module, callee) = {
            let it = &self.items[i as usize];
            (it.def.name.clone(), it.module, it.callee.clone())
        };
        self.convert_calling(fx, e, name, module, callee, n, to)
    }
    #[allow(clippy::too_many_arguments)]
    fn convert_calling(&mut self, fx: Option<&Fx>, e: TE, name: String, module: ModId, callee: Option<String>, n: usize, to: Ty) -> Res<Result<TE, TE>> {
        let sp = e.sp;
        let params: Vec<Param> = (0..n).map(|k| Param { name: format!("$a{k}"), ty: None, default: None, star: false, only: 0, span: sp }).collect();
        let args = params.iter().map(|p| Arg { name: None, star: false, value: name_expr(&p.name, sp) }).collect();
        let call = mk_expr(EK::Call(Box::new(name_expr(callee.as_deref().unwrap_or("$f"), sp)), args), sp);
        let f = FuncDef {
            name, tparams: vec![], params, ret: None, body: Some(vec![Stmt { kind: SK::Return(Some(call)), span: sp }]), decorators: vec![], is_gen: false,
            is_lambda: true, ext: None, span: sp,
        };
        let captures = if callee.is_some() { vec![] } else { vec![Capture::new("$f".into(), e.ty, false)] };
        let vals = if callee.is_some() { vec![] } else { vec![e] };
        self.items.push(Item { def: Rc::new(f), module, captures, tparams: HashMap::new(), bound: None, top_level: false, callee: None });
        self.t.item_names.push("function".into());
        let w = self.items.len() as u32 - 1;
        let wt = self.t.mk(TyK::Item(w));
        self.convert(fx, te(TX::MakeItem(w, vals), wt, sp), to)
    }

    /// Converts or reports a type mismatch. `what` completes "expected T for ...".
    pub fn coerce(&mut self, fx: &Fx, e: TE, to: Ty, what: &str) -> Res<TE> {
        match self.convert(Some(fx), e, to)? {
            Ok(e) => Ok(e),
            Err(e) if self.widen_source(fx, &e, to)? => self.stand_in(to, e.sp),
            Err(e) => Err(self.mismatch(&e, to, what)),
        }
    }

    pub fn mismatch(&self, e: &TE, to: Ty, what: &str) -> Error {
        let (f, t) = (self.t.show(e.ty), self.t.show(to));
        let er = Error::new(e.sp, format!("expected {t} for {what} but got {f}"));
        let (kf, kt) = (self.t.k(e.ty), self.t.k(to));
        match (kf, kt) {
            (TyK::Unit, _) => er.hint("this function does not return a value"),
            (TyK::Opt(x), _) if self.t.sh(*x) == self.t.sh(to) => {
                er.hint("the value may be None: check 'if x is not None:', or use 'x ?? default' or 'x!'")
            }
            (TyK::F64 | TyK::F32, TyK::Int(_)) => er.hint("convert with int(x), round(x), or use '//' instead of '/'"),
            (TyK::Str, TyK::Int(_) | TyK::F64) => er.hint(format!("parse it with {t}(x)")),
            (TyK::Int(_), TyK::Int(_)) | (TyK::Int(_), TyK::F32) | (TyK::F64, TyK::F32) | (TyK::Var(_), TyK::Int(_)) => {
                er.hint(format!("convert explicitly with {t}(x)"))
            }
            (_, TyK::Str) if !matches!(kf, TyK::Opt(_)) => er.hint("convert with str(x) or an f-string"),
            (TyK::Iter(_), TyK::List(_)) | (TyK::List(_), TyK::Iter(_)) => er.hint("an iterator gives its elements once, a list as often as you like: write list(...) around the iterator"),
            (_, TyK::Unit) => er.hint("add a return type annotation such as '-> int' if it should return a value"),
            _ => er,
        }
    }
}

pub fn is_const(e: &TE) -> bool {
    match &e.k {
        TX::Int(_) | TX::Float(_) => true,
        TX::Neg(x) => is_const(x),
        TX::Cond(_, a, b) => is_const(a) && is_const(b),
        _ => false,
    }
}
fn retype_float(e: &mut TE) {
    e.ty = F32;
    match &mut e.k {
        TX::Neg(x) => retype_float(x),
        TX::Cond(_, a, b) => {
            retype_float(a);
            retype_float(b);
        }
        _ => {}
    }
}
