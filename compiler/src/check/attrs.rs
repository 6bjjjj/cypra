//! Attributes that belong to a class and not to its objects: `Shape.count += 1`, `items = []` in a class body. Each is a hidden global
//! variable. All other names with a value in a class body are fields with a default.
use super::exprs::call_method;
use super::*;
use crate::sugar::dotted;

struct Scan {
    module: ModId,
    class: Option<u32>,
    cls: Option<String>,
    /// Assigned through a class, mentioned through a class, assigned through anything else.
    assigned: Vec<(u32, String)>,
    read: Vec<(u32, String)>,
    on_objects: HashSet<String>,
    /// Assigned to `self` in a method of this class
    on_self: Vec<(u32, String)>,
}

/// The name that a class method uses for its class.
pub fn cls_name(f: &FuncDef) -> Option<&str> {
    f.decorators.iter().find_map(|d| d.0.strip_prefix("cls:"))
}

pub fn constant(e: &Expr) -> bool {
    match &e.kind {
        EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bool(_) | EK::None | EK::Bytes(_) | EK::Name(_) => true,
        EK::Attr(b, _) => constant(b),
        EK::Un(_, a) | EK::Paren(a) => constant(a),
        EK::Bin(_, a, b) => constant(a) && constant(b),
        EK::Tuple(v) => v.iter().all(constant),
        EK::Call(f, a) => matches!(dotted(f).as_deref(), Some("float" | "int" | "str" | "bool" | "len")) && a.iter().all(|x| constant(&x.value)),
        _ => false,
    }
}

impl Checker {
    /// The base class of a class, by its definition.
    pub fn base_of(&self, c: u32) -> Option<u32> {
        let e = &self.classes[c as usize];
        e.def.bases.iter().find_map(|b| match &b.kind {
            TK::Name(n, _) => match self.lookup_dotted(e.module, n) {
                Some(Sym::Class(x)) if x != c && self.class_def(x).kind == ClassKind::Class => Some(x),
                _ => None,
            },
            _ => None,
        })
    }
    pub fn derives(&self, mut c: u32, base: u32) -> bool {
        for _ in 0..200 {
            if c == base {
                return true;
            }
            match self.base_of(c) {
                Some(b) => c = b,
                None => return false,
            }
        }
        false
    }

    /// (class, name) of every attribute that is stored with the class.
    pub fn class_vars(&mut self) -> Rc<HashSet<(u32, String)>> {
        if let Some(v) = &self.class_var_set {
            return v.clone();
        }
        let mut s = Scan { module: 0, class: None, cls: None, assigned: vec![], read: vec![], on_objects: HashSet::new(), on_self: vec![] };
        for m in 0..self.modules.len() {
            if self.modules[m].is_std {
                continue;
            }
            s.module = m;
            let stmts = self.modules[m].stmts.clone();
            self.scan_block(&stmts, &mut s);
        }
        let usable = |c: &Checker, k: u32| (c.class_def(k).kind == ClassKind::Class || c.class_def(k).named) && c.class_def(k).tparams.is_empty() && !c.modules[c.classes[k as usize].module].is_std;
        // some object of class `c`, of a class above or below it gets an attribute `n` of its own
        let on_objects = |k: &Checker, c: u32, n: &String| s.on_objects.contains(n) || s.on_self.iter().any(|(o, m)| m == n && (k.derives(*o, c) || k.derives(c, *o)));
        let mut set: HashSet<(u32, String)> = HashSet::new();
        for (c, n) in &s.assigned {
            if !usable(self, *c) || self.class_def(*c).methods.iter().any(|m| m.name == *n) {
                continue;
            }
            set.insert((*c, n.clone()));
            if let Some(o) = self.declares(*c, n) {
                set.insert((o, n.clone()));
            }
        }
        for (c, n) in &s.read {
            if let Some(o) = self.declares(*c, n).filter(|o| usable(self, *o)) {
                let f = self.class_def(o).fields.iter().find(|f| f.name == *n).unwrap();
                if f.default.as_ref().is_some_and(|d| !constant(d)) && !on_objects(self, o, n) {
                    set.insert((o, n.clone()));
                }
            }
        }
        for c in 0..self.classes.len() as u32 {
            if !usable(self, c) {
                continue;
            }
            // `cache: dict[int, int] = {}` makes one for every object, but in a .py file the class has it, as in Python
            let (d, python) = (self.class_def(c), self.from_python(self.classes[c as usize].module));
            let typed = python && d.data.is_none() && !d.named;
            for f in &d.fields {
                let own = (typed || !f.typed) && f.default.as_ref().is_some_and(|d| !constant(d)) && !on_objects(self, c, &f.name);
                if f.shared || own {
                    set.insert((c, f.name.clone()));
                }
            }
        }
        // a class and its subclasses agree
        loop {
            let mut more = vec![];
            for c in 0..self.classes.len() as u32 {
                for f in &self.class_def(c).fields {
                    let near = |k: u32| self.derives(c, k) || self.derives(k, c);
                    if !set.contains(&(c, f.name.clone())) && usable(self, c) && set.iter().any(|(k, n)| *n == f.name && near(*k)) {
                        more.push((c, f.name.clone()));
                    }
                }
            }
            if more.is_empty() {
                break;
            }
            set.extend(more);
        }
        let set = Rc::new(set);
        self.class_var_set = Some(set.clone());
        set
    }

    /// The nearest class from `c` upwards whose body gives `n` a value.
    fn declares(&self, c: u32, n: &str) -> Option<u32> {
        let mut at = Some(c);
        for _ in 0..200 {
            let k = at?;
            if self.class_def(k).fields.iter().any(|f| f.name == n) {
                return Some(k);
            }
            at = self.base_of(k);
        }
        None
    }

    fn class_ref(&self, e: &Expr, s: &Scan) -> Option<u32> {
        match &e.kind {
            EK::Name(n) if s.cls.as_ref() == Some(n) => s.class,
            EK::Attr(b, n) if n == "__class__" && matches!(b.kind, EK::Name(_)) => s.class,
            EK::Call(f, a) if a.len() == 1 && matches!(&f.kind, EK::Name(n) if n == "type") && matches!(&a[0].value.kind, EK::Name(n) if n == "self") => s.class,
            EK::Name(_) | EK::Attr(..) => match self.lookup_dotted(s.module, &dotted(e)?) {
                Some(Sym::Class(c)) => Some(c),
                _ => None,
            },
            _ => None,
        }
    }

    fn scan_block(&self, b: &[Stmt], s: &mut Scan) {
        for x in b {
            match &x.kind {
                SK::Assign(ts, _) => ts.iter().for_each(|t| self.scan_target(t, s)),
                SK::AnnAssign(t, ..) | SK::AugAssign(t, ..) | SK::For { target: t, .. } => self.scan_target(t, s),
                SK::Def(f) => self.scan_def(f, s),
                SK::Class(c) => {
                    let me = self.classes.iter().position(|k| Rc::ptr_eq(&k.def, c)).map(|k| k as u32);
                    let outer = std::mem::replace(&mut s.class, me);
                    for f in &c.methods {
                        let outer = std::mem::replace(&mut s.cls, cls_name(f).map(str::to_string));
                        self.scan_def(f, s);
                        s.cls = outer;
                    }
                    s.class = outer;
                }
                _ => {}
            }
            let mut subs: Vec<&[Stmt]> = vec![];
            let mut es: Vec<&Expr> = vec![];
            syntax::each_part(x, &mut |e| es.push(e), &mut |b| subs.push(b));
            es.into_iter().for_each(|e| self.scan_expr(e, s));
            subs.into_iter().for_each(|b| self.scan_block(b, s));
        }
    }
    fn scan_def(&self, f: &FuncDef, s: &mut Scan) {
        self.scan_block(f.body.as_deref().unwrap_or(&[]), s);
    }
    fn scan_target(&self, t: &Expr, s: &mut Scan) {
        match &t.kind {
            EK::Tuple(v) | EK::List(v) => v.iter().for_each(|x| self.scan_target(x, s)),
            EK::Star(x) => self.scan_target(x, s),
            EK::Attr(b, n) => match self.class_ref(b, s) {
                Some(c) => s.assigned.push((c, n.clone())),
                None => match s.class {
                    Some(c) if matches!(&b.kind, EK::Name(x) if x == "self") => s.on_self.push((c, n.clone())),
                    _ => _ = s.on_objects.insert(n.clone()),
                },
            },
            _ => {}
        }
    }
    fn scan_expr(&self, e: &Expr, s: &mut Scan) {
        match &e.kind {
            EK::Attr(b, n) => {
                if let Some(c) = self.class_ref(b, s) {
                    s.read.push((c, n.clone()));
                }
            }
            EK::Lambda(f) => self.scan_def(f, s),
            _ => {}
        }
        syntax::each_expr(e, &mut |x| self.scan_expr(x, s));
    }

    /// The hidden global variable of attribute `n` of class `c`.
    pub fn class_global(&mut self, c: u32, n: &str) -> Res<u32> {
        if let Some(g) = self.class_globals.get(&(c, n.to_string())) {
            return Ok(*g);
        }
        let (def, module) = (self.class_def(c).clone(), self.classes[c as usize].module);
        let name = format!("{}.{n}", def.name);
        let hint = self.hint_of(&widen::Spot::Global(module, name.clone(), 0));
        let field = def.fields.iter().find(|f| f.name == n);
        let above = self.base_of(c).and_then(|b| self.declares(b, n));
        let (ty, fixed) = match field {
            Some(Field { ty: Some(t), .. }) => (self.resolve_type(t, module, &HashMap::new())?, true),
            _ if hint.is_some() => (hint.unwrap(), false),
            Some(Field { default: Some(d), span, .. }) => {
                let id = self.scratch(module, *span);
                let mut fx = self.new_fx(id);
                let e = self.expr(&mut fx, d, None)?;
                (self.t.settle(e.ty), false)
            }
            _ => match above {
                Some(o) => {
                    let g = self.class_global(o, n)?;
                    (self.globals[g as usize].ty, self.globals[g as usize].fixed)
                }
                None => (self.t.var(def.span, "attribute of this class"), false),
            },
        };
        let g = self.globals.len() as u32;
        let span = field.map_or(def.span, |f| f.span);
        self.globals.push(Global { name, module, ty, span, ready: false, used_in_fn: true, writes: 2, needs_flag: field.is_none(), fixed, nth: 0 });
        self.class_globals.insert((c, n.to_string()), g);
        Ok(g)
    }

    /// `C.n` for an attribute that is stored with the class.
    pub fn class_var(&mut self, fx: &mut Fx, c: u32, n: &str, sp: Span) -> Res<Option<TE>> {
        let set = self.class_vars();
        let mut chain = vec![];
        let mut at = Some(c);
        while let Some(k) = at.filter(|_| chain.len() < 200) {
            if set.contains(&(k, n.to_string())) {
                chain.push(k);
                if self.class_def(k).fields.iter().any(|f| f.name == n) {
                    break;
                }
            }
            at = self.base_of(k);
        }
        let Some(last) = chain.pop() else { return Ok(None) };
        let g = self.class_global(last, n)?;
        let mut v = self.sym_value(fx, Sym::Global(g), n, sp, None)?;
        // B.n is A.n until something assigns B.n
        while let Some(k) = chain.pop() {
            let g = self.class_global(k, n)?;
            let own = te(TX::Global { id: g, checked: false }, self.globals[g as usize].ty, sp);
            let test = te(TX::Op("global.set", vec![own.clone()]), BOOL, sp);
            let ty = v.ty;
            v = te(TX::Cond(bx(test), bx(own), bx(v)), ty, sp);
        }
        Ok(Some(v))
    }

    /// The same for `obj.n`: the class of the object decides.
    pub fn object_class_var(&mut self, fx: &mut Fx, obj: &TE, n: &str, sp: Span) -> Res<Option<TE>> {
        let Some((c, _)) = self.adt(obj.ty) else { return Ok(None) };
        let Some(v) = self.class_var(fx, c, n, sp)? else { return Ok(None) };
        let set = self.class_vars();
        let mut below: Vec<u32> = set.iter().filter(|(k, m)| m == n && *k != c && self.derives(*k, c)).map(|x| x.0).collect();
        if below.is_empty() {
            return Ok(Some(v));
        }
        below.sort_by_key(|k| (0..200).scan(Some(*k), |s, _| { *s = s.and_then(|x| self.base_of(x)); *s }).count());
        let obj = obj.clone();
        let ty = v.ty;
        self.with_temp(fx, obj, |c, fx, o| {
            let mut acc = v;
            for k in below {
                let sub = c.t.mk(TyK::Adt(k, vec![]));
                c.class_inst(sub)?;
                let x = c.class_var(fx, k, n, sp)?.expect("it is in the set");
                let x = c.coerce(fx, x, ty, &format!("the attribute '{n}'"))?;
                acc = te(TX::Cond(bx(te(TX::IsInst(bx(o.clone()), sub), BOOL, sp)), bx(x), bx(acc)), ty, sp);
            }
            Ok(acc)
        }).map(Some)
    }

    /// The statement `class C: ...` gives the attributes of the class their values.
    pub fn class_statement(&mut self, fx: &mut Fx, def: &Rc<ClassDef>, out: &mut Vec<TS>) -> Res<()> {
        let Some(c) = self.classes.iter().position(|k| Rc::ptr_eq(&k.def, def)) else { return Ok(()) };
        let set = self.class_vars();
        for f in &def.fields {
            if !set.contains(&(c as u32, f.name.clone())) {
                continue;
            }
            let Some(d) = &f.default else { continue };
            let g = self.class_global(c as u32, &f.name)?;
            let ty = self.globals[g as usize].ty;
            let v = self.value(fx, d, Some(ty))?;
            let place = te(TX::Global { id: g, checked: false }, ty, f.span);
            let v = match self.convert(Some(fx), v, ty)? {
                Ok(v) => v,
                Err(v) if self.widen_place(fx, &place, None, v.ty)? => self.stand_in(ty, f.span)?,
                Err(v) => return Err(self.mismatch(&v, ty, &format!("'{}'", f.name))),
            };
            out.push(TS { k: SX::Set(place, v), sp: f.span });
            fx.flow.assigned.insert(Var::G(g));
        }
        Ok(())
    }

    // ---------------------------------------------------------------- dataclasses, named tuples, enums

    /// The fields of an object as a tuple; `all` includes those that comparisons leave out.
    pub fn field_tuple(&mut self, v: &TE, all: bool) -> Res<TE> {
        let sp = v.sp;
        let ci = self.class_inst(v.ty)?;
        let fs = self.class_insts[ci].fields.clone();
        let keep: Vec<bool> = (0..fs.len()).map(|i| self.data_field(ci, i)).collect();
        let items: Vec<TE> = fs.iter().enumerate().filter(|(i, f)| (all || f.opts.compare) && keep[*i]).map(|(i, f)| te(TX::Field(bx(v.clone()), i as u32, false), f.ty, sp)).collect();
        let ty = self.t.mk(TyK::Tuple(items.iter().map(|i| i.ty).collect()));
        Ok(te(TX::Tuple(items), ty, sp))
    }

    /// A named tuple as an ordinary one.
    pub fn as_tuple(&mut self, fx: &mut Fx, v: TE) -> Res<TE> {
        if !self.is_named(v.ty) {
            return Ok(v);
        }
        self.with_temp(fx, v, |c, _, t| c.field_tuple(&t, true))
    }
    pub fn is_named(&self, t: Ty) -> bool {
        self.adt(t).is_some_and(|(c, _)| self.class_def(c).named)
    }

    /// The name of a type inside of `t` whose values have no hash because they can change
    fn never_hashed(&self, t: Ty) -> Option<&'static str> {
        match self.t.k(t) {
            TyK::List(_) => Some("list"),
            TyK::Dict(..) => Some("dict"),
            TyK::Set(_) => Some("set"),
            TyK::Opt(x) => self.never_hashed(*x),
            TyK::Tuple(v) => v.iter().find_map(|x| self.never_hashed(*x)),
            _ => None,
        }
    }

    /// `__fields(x)`, `__data_eq(a, b)` and `__data_hash(x)`: used by the methods in sugar.rs.
    pub fn data_builtin(&mut self, fx: &mut Fx, n: &str, args: &[Arg], sp: Span) -> Res<TE> {
        let a = self.value(fx, &args[0].value, None)?;
        if n == "__fields" {
            if self.adt(a.ty).is_none() {
                return Ok(a); // a named tuple compared with a plain one
            }
            return self.with_temp(fx, a, |c, _, a| c.field_tuple(&a, false));
        }
        if n == "__data_hash" {
            let v = self.with_temp(fx, a, |c, _, a| c.field_tuple(&a, false))?;
            if let Some(t) = self.never_hashed(v.ty) {
                // Python makes such a class, too, and raises when somebody asks for the hash
                let text = mk_expr(EK::Str(format!("unhashable type: '{t}'")), sp);
                return self.template(fx, "f(t)", &[("f", name_expr("!_unhashable", sp)), ("t", text)], None, sp);
            }
            self.need(Need::Hash, v.ty, sp);
            return Ok(te(TX::Op("hash", vec![v]), INT, sp));
        }
        let b = self.value(fx, &args[1].value, None)?;
        self.data_equal(fx, a, b, sp)
    }
    /// Are two objects of a dataclass equal, field by field? `b` may be anything.
    fn data_equal(&mut self, fx: &mut Fx, a: TE, b: TE, sp: Span) -> Res<TE> {
        if let TyK::Opt(x) = *self.t.k(b.ty) {
            // `node == self.tail`: None equals no object, and what is behind the option is compared like any other object
            return self.with_temp(fx, a, |c, fx, a| {
                c.with_temp(fx, b, |c, fx, b| {
                    let none = te(TX::IsNone(bx(b.clone())), BOOL, sp);
                    let inner = te(TX::Unwrap(bx(b), false), x, sp);
                    let same = c.data_equal(fx, a, inner, sp)?;
                    Ok(te(TX::And(bx(te(TX::Not(bx(none)), BOOL, sp)), bx(same)), BOOL, sp))
                })
            });
        }
        if self.adt(b.ty).is_none() || !(self.is_sub(b.ty, a.ty)? || self.is_sub(a.ty, b.ty)?) {
            return Ok(te(TX::Bool(false), BOOL, sp));
        }
        let ty = a.ty;
        self.with_temp(fx, a, |c, fx, a| {
            c.with_temp(fx, b, |c, _, b| {
                let same = te(TX::Op("same.type", vec![a.clone(), b.clone()]), BOOL, sp);
                let b = if c.t.sh(b.ty) == c.t.sh(ty) { b } else { te(TX::Cast(bx(b), false), ty, sp) };
                let (x, y) = (c.field_tuple(&a, false)?, c.field_tuple(&b, false)?);
                c.need(Need::Eq, x.ty, sp);
                // The same object is equal without a look inside, as in Python: it may lead back to itself. (No `is`: small classes that nobody
                // compares by identity are stored as values, and for these the answer is no.)
                let one = te(TX::Op("same.object", vec![a, b]), BOOL, sp);
                let equal = te(TX::And(bx(same), bx(te(TX::Cmp(CmpOp::Eq, bx(x), bx(y)), BOOL, sp))), BOOL, sp);
                Ok(te(TX::Or(bx(one), bx(equal)), BOOL, sp))
            })
        })
    }

    /// The methods that namedtuple gives its classes.
    pub fn named_method(&mut self, fx: &mut Fx, recv: &TE, n: &str, args: &[calls::CallArg], sp: Span) -> Res<Option<TE>> {
        if !self.is_named(recv.ty) {
            return Ok(None);
        }
        let (c, _) = self.adt(recv.ty).unwrap();
        let ci = self.class_inst(recv.ty)?;
        let names: Vec<String> = self.class_insts[ci].fields.iter().map(|f| f.name.clone()).collect();
        Ok(Some(match n {
            "_replace" => self.replaced(fx, recv.clone(), args.to_vec(), sp)?,
            "_asdict" => {
                let v = recv.clone();
                self.with_temp(fx, v, |c, fx, v| {
                    let mut pre = vec![];
                    let me = c.bind(fx, v, &mut pre)?;
                    let items = names.iter().map(|n| (mk_expr(EK::Str(n.clone()), sp), mk_expr(EK::Attr(Box::new(me.clone()), n.clone()), sp))).collect();
                    let r = c.expr(fx, &mk_expr(EK::Dict(items), sp), None)?;
                    Ok(c.wrap_pre(pre, r))
                })?
            }
            "index" | "count" => {
                let _ = c;
                return Ok(None);
            }
            _ => return Ok(None),
        }))
    }

    /// A copy of an object with some fields changed: dataclasses.replace(x, a=1)
    pub fn replaced(&mut self, fx: &mut Fx, v: TE, args: Vec<calls::CallArg>, sp: Span) -> Res<TE> {
        let Some((c, targs)) = self.adt(v.ty) else { return err(sp, "replace() needs an object with fields") };
        let ci = self.class_inst(v.ty)?;
        let fields = self.class_insts[ci].fields.clone();
        self.with_temp(fx, v, |k, fx, v| {
            let mut all: Vec<calls::CallArg> = vec![];
            for a in &args {
                match &a.name {
                    Some(n) if fields.iter().any(|f| f.name == *n) => {}
                    Some(n) => return err(a.sp, format!("{} has no field '{n}'", k.t.show(v.ty))),
                    None => return err(a.sp, "the changes must be given by name"),
                }
            }
            for (i, f) in fields.iter().enumerate().filter(|(_, f)| f.opts.init) {
                let x = match args.iter().find(|a| a.name.as_ref() == Some(&f.name)) {
                    Some(a) => a.clone(),
                    None => calls::CallArg { name: Some(f.name.clone()), star: false, sp, v: calls::AV::Te(te(TX::Field(bx(v.clone()), i as u32, false), f.ty, sp)) },
                };
                all.push(x);
            }
            k.construct(fx, c, Some(targs), all, None, sp)
        })
    }

    /// The members of `class Color(Enum)` in order.
    pub fn members(&mut self, c: u32, sp: Span) -> Option<TE> {
        let def = self.class_def(c).clone();
        if def.kind != ClassKind::Enum || def.values.is_empty() && !def.methods.iter().any(|m| m.name == "_from_value") {
            return None;
        }
        let ty = self.t.mk(TyK::Adt(c, vec![]));
        let items = (0..def.variants.len()).map(|i| te(TX::Variant(i as u32, vec![]), ty, sp)).collect();
        let lt = self.t.list(ty);
        Some(te(TX::List(items), lt, sp))
    }

    /// The class that a function item stands for: `list(Color)`
    pub fn item_class(&self, t: Ty) -> Option<u32> {
        let TyK::Item(i) = self.t.k(t) else { return None };
        self.items[*i as usize].callee.as_ref()?.strip_prefix("$class")?.parse().ok()
    }

    /// `x.__init__` of the class after the fields were stored: `__post_init__`.
    pub fn after_init(&mut self, fx: &mut Fx, v: TE, sp: Span) -> Res<TE> {
        if self.find_method(v.ty, "__post_init__")?.is_none() {
            return Ok(v);
        }
        let mut pre = vec![];
        let names = fx.names.clone();
        let me = self.bind(fx, v, &mut pre)?;
        self.stmt(fx, &Stmt { kind: SK::Expr(call_method(me.clone(), "__post_init__", vec![])), span: sp }, &mut pre)?;
        let r = self.value(fx, &me, None)?;
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    /// Name or documentation of a function or class.
    pub fn function_text(&self, i: u32, n: &str) -> Option<String> {
        let it = &self.items[i as usize];
        match n {
            "__name__" | "__qualname__" => {
                let n = it.def.name.replace("$raw", "");
                Some(n.rsplit('.').next().unwrap().to_string())
            }
            _ => match it.def.body.as_deref()?.first() {
                Some(Stmt { kind: SK::Expr(Expr { kind: EK::Str(s), .. }), .. }) => Some(s.clone()),
                _ => None,
            },
        }
    }
}
