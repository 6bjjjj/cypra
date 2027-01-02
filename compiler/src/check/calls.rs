//! Calls: argument binding, generics, methods, constructors, spawn.
use super::maybe::Use;
use super::*;

#[derive(Clone)]
pub enum AV<'a> {
    Ast(&'a Expr),
    Te(TE),
    /// Element of a list whose length is known at run time only, and whether the list has it; otherwise the default value is used
    If(TE, TE),
    /// The list for a parameter `*args`, which nobody else has
    Rest(TE),
}
#[derive(Clone)]
pub struct CallArg<'a> {
    pub name: Option<String>,
    pub star: bool,
    pub v: AV<'a>,
    pub sp: Span,
}
pub fn ast_args(args: &[Arg]) -> Vec<CallArg<'_>> {
    args.iter().map(|a| CallArg { name: a.name.clone(), star: a.star, v: AV::Ast(&a.value), sp: a.value.span }).collect()
}
pub fn te_args(args: Vec<TE>) -> Vec<CallArg<'static>> {
    args.into_iter().map(|a| CallArg { name: None, star: false, sp: a.sp, v: AV::Te(a) }).collect()
}

/// Something with a parameter list.
pub struct Target {
    pub name: String,
    pub params: Vec<Param>,
    pub tparams: Vec<String>,
    pub module: ModId,
    pub env: HashMap<String, Ty>,
    pub span: Span,
    /// Defaults of nested functions: evaluated when the function was created.
    pub ready: HashMap<String, TE>,
    /// Modules in which the defaults of some parameters are evaluated: a class has fields of its base classes, too.
    pub modules: HashMap<String, ModId>,
}

pub struct Bound {
    pub pre: Vec<TS>,
    pub args: Vec<TE>,
    pub tys: Vec<Ty>,
    pub env: HashMap<String, Ty>,
    /// The parameters that the call mentions; the other ones have their default values.
    pub given: Vec<usize>,
}

impl Checker {
    pub fn call(&mut self, fx: &mut Fx, f: &Expr, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        if matches!(&f.kind, EK::Attr(b, m) if matches!(m.as_str(), "update" | "setdefault" | "pop" | "popitem" | "clear" | "__setitem__" | "__delitem__") && self.own_dict(fx, b)) {
            return Err(Self::dict_is_a_copy(f.span));
        }
        if let (EK::Call(g, named), [Arg { name: None, star: false, .. }]) = (&f.kind, args) {
            let sym = match &g.kind {
                EK::Name(n) if !fx.names.contains_key(n) => self.lookup(fx.module, n),
                EK::Attr(b, n) => self.module_of(fx, b).and_then(|m| self.lookup_member(m, n)),
                _ => None,
            };
            if let Some(Sym::Func(d)) = sym {
                let missing = d.params.first().is_some_and(|p| p.default.is_none() && !p.star && named.iter().all(|a| a.name.as_ref().is_some_and(|n| *n != p.name)));
                if missing && d.params.len() > named.len() {
                    let all: Vec<Arg> = args.iter().chain(named).cloned().collect();
                    return self.call(fx, g, &all, want, sp);
                }
            }
        }
        match &f.kind {
            EK::Name(n) if !fx.names.contains_key(n) => {
                if let Some(c) = n.strip_prefix("$class").and_then(|c| c.parse().ok()) {
                    return self.construct(fx, c, None, ast_args(args), want, sp);
                }
                if n == "$parstore" {
                    return self.par_store(fx, args, sp);
                }
                if let Some(t) = fx.tparams.get(n).copied() {
                    return self.convert_call(fx, t, args, sp);
                }
                if let Some(s) = self.lookup(fx.module, n) {
                    if !matches!(s, Sym::Global(_)) {
                        return self.call_sym(fx, s, n, f, None, args, want, sp);
                    }
                } else if let ("cast", [_, a]) = (n.as_str(), args) {
                    return self.value(fx, &a.value, want); // typing.cast(T, x) is x
                } else if is_builtin(plain_name(n)) {
                    if args.iter().any(|a| a.star) && !matches!(plain_name(n), "print" | "zip" | "eprint") {
                        // max(*pair)
                        let (mut pre, mut all) = (vec![], vec![]);
                        for a in args {
                            let v = if a.star { Some(self.value(fx, &a.value, None)?) } else { None };
                            match v.map(|v| (self.t.k(v.ty).clone(), v)) {
                                Some((TyK::Tuple(items), v)) => {
                                    let whole = self.bind(fx, v, &mut pre)?;
                                    let whole = self.value(fx, &whole, None)?;
                                    for (i, ty) in items.into_iter().enumerate() {
                                        let x = self.bind(fx, te(TX::TupleGet(bx(whole.clone()), i as u32), ty, sp), &mut pre)?;
                                        all.push(Arg { name: None, star: false, value: x });
                                    }
                                }
                                _ => all.push(a.clone()),
                            }
                        }
                        if matches!(plain_name(n), "min" | "max") && all.iter().any(|a| a.star) {
                            // max(*xs, 3): the largest of the list [*xs, 3]
                            let (pos, mut named): (Vec<_>, Vec<_>) = all.into_iter().partition(|a| a.name.is_none());
                            let items = pos.into_iter().map(|a| if a.star { mk_expr(EK::Star(Box::new(a.value)), sp) } else { a.value }).collect();
                            let arg = |value| Arg { name: None, star: false, value };
                            let list = vec![arg(mk_expr(EK::List(items), sp)), arg(mk_expr(EK::Str(plain_name(n).to_string()), sp))];
                            named.insert(0, arg(mk_expr(EK::Call(Box::new(name_expr("!_several", sp)), list), sp)));
                            all = named;
                        }
                        let r = self.builtin_call(fx, plain_name(n), &all, want, sp)?;
                        return Ok(self.wrap_pre(pre, r));
                    }
                    return self.builtin_call(fx, plain_name(n), args, want, sp);
                }
            }
            EK::Attr(b, m) => {
                if let EK::Call(s, a) = &b.kind {
                    if !a.is_empty() && matches!(&s.kind, EK::Name(n) if n == "super") {
                        return Err(Error::new(b.span, "super() takes no arguments").hint(format!("write super().{m}(...)")));
                    }
                    if a.is_empty() && matches!(&s.kind, EK::Name(n) if n == "super") {
                        return self.super_call(fx, m, args, want, sp);
                    }
                }
                if let Some(md) = self.module_of(fx, b) {
                    return match self.lookup_member(md, m) {
                        Some(Sym::Global(_)) => {
                            let v = self.expr(fx, f, None)?;
                            self.call_value(fx, v, args, sp)
                        }
                        Some(s) => self.call_sym(fx, s, m, f, None, args, want, sp),
                        None => {
                            self.expr(fx, f, None)?; // reports the unknown member
                            unreachable!()
                        }
                    };
                }
                if let Some(c) = self.class_of(fx, b) {
                    return self.class_call(fx, c, m, &[], args, want, sp);
                }
                if let (EK::Name(d), "fromkeys", [it, rest @ ..]) = (&b.kind, m.as_str(), args) {
                    if plain_name(d) == "dict" && rest.len() <= 1 && self.builtin_type_name(fx, b) {
                        let Some(v) = rest.first() else {
                            // the values are None; what counts are the keys and their order
                            let none = te(TX::None, self.t.opt(INT), sp);
                            let mut pre = vec![];
                            let n = self.bind(fx, none, &mut pre)?;
                            let r = self.template(fx, "{_k: n for _k in it}", &[("n", n), ("it", it.value.clone())], want, sp)?;
                            return Ok(self.wrap_pre(pre, r));
                        };
                        if !matches!(v.value.kind, EK::Name(_) | EK::Int(..) | EK::Float(..) | EK::Str(_) | EK::Bool(_) | EK::None) {
                            // the keys are evaluated before the value
                            return self.template(fx, "_a = it\n_v = v\n{_k: _v for _k in _a}", &[("v", v.value.clone()), ("it", it.value.clone())], want, sp);
                        }
                        let mut pre = vec![];
                        let v = self.value(fx, &v.value, None)?;
                        let v = self.bind(fx, v, &mut pre)?;
                        let r = self.template(fx, "{_k: v for _k in it}", &[("v", v), ("it", it.value.clone())], want, sp)?;
                        return Ok(self.wrap_pre(pre, r));
                    }
                }
                if self.builtin_type_name(fx, b) && !args.is_empty() && args[0].star && matches!(&b.kind, EK::Name(n) if plain_name(n) == "set") {
                    // set.intersection(*sets): the first one has the method
                    let mut pre = vec![];
                    let items = args.iter().map(|a| if a.star { mk_expr(EK::Star(Box::new(a.value.clone())), sp) } else { a.value.clone() }).collect();
                    let all = self.value(fx, &mk_expr(EK::List(items), sp), None)?;
                    let all = self.bind(fx, all, &mut pre)?;
                    let src = format!("if not l: raise TypeError(\"unbound method set.{m}() needs an argument\")\nl[0].{m}(*l[1:])");
                    let r = self.template(fx, &src, &[("l", all)], want, sp)?;
                    return Ok(self.wrap_pre(pre, r));
                }
                // (bytes.fromhex is written as a method of the text)
                if m == "fromhex" && !args.is_empty() && args[0].name.is_none() && matches!(&b.kind, EK::Name(n) if plain_name(n) == "float") && self.builtin_type_name(fx, b) {
                    let text = self.value(fx, &args[0].value, Some(STR))?;
                    return self.prelude_method(fx, "_float_fromhex", text, &args[1..], want, sp);
                }
                if self.builtin_type_name(fx, b) && !args.is_empty() && args[0].name.is_none() {
                    let recv = self.value(fx, &args[0].value, None)?;
                    return self.any_method(fx, recv, m, &args[1..], want, sp);
                }
                if let EK::Index(cb, targs) = &b.kind {
                    if let Some(c) = self.class_of(fx, cb) {
                        let targs = self.type_args(fx, targs)?;
                        return self.class_call(fx, c, m, &targs, args, want, sp);
                    }
                }
                if let Some(r) = self.method_on_copy(fx, f, args, sp)? {
                    return Ok(r);
                }
                // type(x).m(): the static method of the class of x
                if let EK::Call(g, a) = &b.kind {
                    if let ([Arg { name: None, star: false, value }], EK::Name(t)) = (&a[..], &g.kind) {
                        if t == "type" && !fx.names.contains_key(t) {
                            let x = self.value(fx, value, None)?;
                            if self.adt(x.ty).is_some() && self.find_method(x.ty, m)?.is_some_and(|m| m.def.has_decorator("staticmethod")) {
                                return self.method_call(fx, x, m, args, want, sp);
                            }
                        }
                    }
                }
                let recv = self.value(fx, b, None)?;
                // `if hasattr(x, "m"): x.m()` where only classes below the type of x have it
                if self.was_asked(fx, b, m) && (self.name_below(recv.ty, m) || self.asks(fx, recv.ty)) && !self.has_name(recv.ty, m)? {
                    return if self.below_defines(self.adt(recv.ty).unwrap().0, m) { self.method_call(fx, recv, &format!("$any {m}"), args, want, sp) } else {
                        let f = self.send(fx, recv, &format!("$get {m}"), vec![], sp)?;
                        if self.t.sh(f.ty) == NEVER { Ok(f) } else { self.call_value(fx, f, args, sp) }
                    };
                }
                let recv = self.still(recv, m)?;
                // "x".maketrans(a, b), {}.fromkeys(xs): methods that belong to the type; the value is evaluated and is no argument
                let known = if matches!(m.as_str(), "maketrans" | "fromkeys" | "from_bytes" | "fromhex") { self.t.settle(recv.ty) } else { recv.ty };
                let owner = match (m.as_str(), self.t.k(known)) {
                    ("maketrans", TyK::Str) => Some("!str"),
                    ("fromkeys", TyK::Dict(..)) => Some("!dict"),
                    ("maketrans" | "fromhex", TyK::List(t)) if self.t.sh(*t) == U8 => Some("!bytes"),
                    ("from_bytes", _) if self.t.is_int(known) => Some("!int"),
                    ("fromhex", TyK::F64 | TyK::F32) => Some("!float"),
                    _ => None,
                };
                if let Some(t) = owner {
                    let f = mk_expr(EK::Attr(Box::new(name_expr(t, b.span)), m.clone()), f.span);
                    let r = self.call(fx, &f, args, want, sp)?;
                    return Ok(if matches!(b.kind, EK::Name(_) | EK::Str(_)) { r } else { self.wrap_pre(vec![TS { k: SX::Expr(recv), sp }], r) });
                }
                return self.any_method(fx, recv, m, args, want, sp);
            }
            EK::SafeAttr(b, m) => {
                let recv = self.value(fx, b, None)?;
                return self.safe(fx, recv, sp, &mut |c, fx, v| c.any_method(fx, v, m, args, None, sp));
            }
            EK::Index(b, targs) => {
                let sym = match &b.kind {
                    EK::Name(n) if !fx.names.contains_key(n) => self.lookup(fx.module, n).map(|s| (s, n.clone())),
                    EK::Attr(mb, n) => self.module_of(fx, mb).and_then(|m| self.lookup_member(m, n)).map(|s| (s, n.clone())),
                    _ => None,
                };
                match sym {
                    Some((s @ (Sym::Class(_) | Sym::Func(_)), n)) => {
                        let targs = self.type_args(fx, targs)?;
                        return self.call_sym(fx, s, &n, f, Some(targs), args, want, sp);
                    }
                    _ => {}
                }
                if let EK::Name(n) = &b.kind {
                    if matches!(n.as_str(), "list" | "dict" | "set" | "Channel") && !fx.names.contains_key(n) {
                        let t = crate::parser::expr_to_type(f).ok_or_else(|| Error::new(f.span, "expected type arguments"))?;
                        let t = self.resolve_type(&t, fx.module, &fx.tparams.clone())?;
                        // list[float](x) for a Python object converts all of it
                        if let ([Arg { name: None, star: false, value }], true) = (args, n != "Channel") {
                            if !self.lazy(value) {
                                let v = self.value(fx, value, None)?;
                                if self.is_py(v.ty) {
                                    return self.coerce(fx, v, t, "this constructor");
                                }
                            }
                        }
                        let v = self.builtin_call(fx, n, args, Some(t), sp)?;
                        return self.coerce(fx, v, t, "this constructor");
                    }
                }
            }
            _ => {}
        }
        let v = self.expr(fx, f, None)?;
        if self.only_below(v.ty, "__call__") && self.was_asked(fx, f, "__call__") {
            return self.method_call(fx, v, "$any __call__", args, want, sp);
        }
        self.call_value(fx, v, args, sp)
    }

    fn type_args(&mut self, fx: &Fx, e: &Expr) -> Res<Vec<Ty>> {
        let items: Vec<&Expr> = match &e.kind {
            EK::Tuple(v) => v.iter().collect(),
            _ => vec![e],
        };
        let mut out = vec![];
        for x in items {
            let t = crate::parser::expr_to_type(x).ok_or_else(|| Error::new(x.span, "expected a type"))?;
            out.push(self.resolve_type(&t, fx.module, &fx.tparams)?);
        }
        Ok(out)
    }

    pub fn call_value(&mut self, fx: &mut Fx, v: TE, args: &[Arg], sp: Span) -> Res<TE> {
        self.call_value_args(fx, v, ast_args(args), sp)
    }

    pub fn call_value_args(&mut self, fx: &mut Fx, v: TE, args: Vec<CallArg>, sp: Span) -> Res<TE> {
        // pick("a")(1, 2), jobs.pop()(): the type says which function it is, so the call does not need the value; what gives it is evaluated all the same, and first
        let known = matches!(self.t.k(v.ty), TyK::Item(i) if { let it = &self.items[*i as usize]; it.callee.is_some() || it.top_level && it.bound.is_none() && it.captures.is_empty() });
        let lead = if known { self.for_its_effect(&v) } else { vec![] };
        let r = self.call_value_known(fx, v, args, sp)?;
        Ok(self.wrap_pre(lead, r))
    }

    /// The statement that evaluates `v` when only its type is used; none if nobody can notice whether that happens.
    pub fn for_its_effect(&self, v: &TE) -> Vec<TS> {
        let idle = stmts::sure(v) || matches!(&v.k, TX::MakeItem(_, caps) if caps.iter().all(stmts::sure));
        if idle { vec![] } else { vec![TS { k: SX::Expr(v.clone()), sp: v.sp }] }
    }

    fn call_value_known(&mut self, fx: &mut Fx, v: TE, args: Vec<CallArg>, sp: Span) -> Res<TE> {
        if self.is_py(v.ty) {
            return self.py_call(fx, v, None, args, sp);
        }
        match self.t.k(v.ty).clone() {
            TyK::Item(i) => {
                let it = &self.items[i as usize];
                if let Some(callee) = it.callee.clone() {
                    let mut pre = vec![];
                    let mut plain = vec![];
                    for a in args {
                        let value = match a.v {
                            AV::Ast(e) => e.clone(),
                            AV::Te(t) | AV::If(_, t) | AV::Rest(t) => self.bind(fx, t, &mut pre)?,
                        };
                        plain.push(Arg { name: a.name, star: a.star, value });
                    }
                    let r = self.call(fx, &name_expr(&callee, sp), &plain, None, sp)?;
                    return Ok(self.wrap_pre(pre, r));
                }
                let (def, module, env, top, bound) = (it.def.clone(), it.module, it.tparams.clone(), it.top_level, it.bound);
                if let Some(b) = bound {
                    let TX::MakeItem(_, mut caps) = v.k.clone() else {
                        // a stored bound method: call it on the receiver kept in its environment
                        let recv = te(TX::EnvGet(bx(v), i, 0), b, sp);
                        return self.method_call_args(fx, recv, &def.name.clone(), args, None, sp);
                    };
                    let recv = caps.pop().unwrap();
                    return self.method_call_args(fx, recv, &def.name.clone(), args, None, sp);
                }
                // the function is evaluated before its arguments
                let caps: Vec<(String, Ty)> = self.items[i as usize].captures.iter().map(|c| (c.name.clone(), c.ty)).collect();
                if caps.iter().any(|c| c.0.starts_with("$d:")) && !matches!(v.k, TX::Local(_) | TX::SelfItem) {
                    let args = args.to_vec();
                    return self.with_temp(fx, v, |c, fx, v| c.call_value_args(fx, v, args, sp));
                }
                let (def, args, first) = self.spread_def(fx, &def, 0, args, sp)?;
                let ready = caps.iter().enumerate().filter_map(|(k, (n, ty))| {
                    Some((n.strip_prefix("$d:")?.to_string(), te(TX::EnvGet(bx(v.clone()), i, k as u32), *ty, sp)))
                }).collect();
                let t = Target { name: def.name.clone(), params: def.params.clone(), tparams: def.tparams.clone(), module, env, span: def.span, ready, modules: HashMap::new() };
                let mut b = self.bind_args(fx, &t, None, args, None, sp)?;
                if let Some(r) = self.never_entered(&mut b, None, sp) {
                    return Ok(self.wrap_pre(first, r));
                }
                let own = b.env.iter().filter(|(k, _)| def.tparams.contains(k)).map(|(k, v)| (k.clone(), *v)).collect();
                self.literal_args = self.literals(&def, module, 0, &b.args);
                let inst = self.instantiate(Some(fx), &def, module, None, if top { None } else { Some(i) }, b.tys, own, sp)?;
                let ty = self.insts[inst as usize].ret;
                self.note_par_call(fx, inst, sp);
                let k = if top { TX::Call(inst, b.args) } else { TX::CallItem(inst, bx(v), b.args) };
                let r = self.wrap_pre(b.pre, te(k, ty, sp));
                Ok(self.wrap_pre(first, r))
            }
            TyK::Fn(ps, r) => {
                if ps.len() != args.len() {
                    return err(sp, format!("this function takes {} argument(s) but {} given", ps.len(), args.len()));
                }
                let mut out = vec![];
                for (a, p) in args.into_iter().zip(ps) {
                    if a.name.is_some() || a.star {
                        return err(a.sp, "function values take plain positional arguments only");
                    }
                    let x = self.arg_value(fx, a.v, Some(p))?;
                    out.push(self.coerce(fx, x, p, "this argument")?);
                }
                if fx.par.is_some() {
                    return Err(Error::new(sp, "a function value cannot be called inside a parallel loop")
                        .hint("call a named function so that the compiler can prove it has no side effects"));
                }
                if !self.deferred.is_empty() {
                    for a in &out {
                        self.t.settle(a.ty);
                    }
                    self.settle_deferred(Some(fx), false)?;
                }
                Ok(te(TX::CallFn(bx(v), out), r, sp))
            }
            TyK::Adt(..) if self.find_method(v.ty, "__call__")?.is_some() => self.method_call_args(fx, v, "__call__", args, None, sp),
            TyK::Opt(t) if matches!(self.t.k(t), TyK::Fn(..) | TyK::Item(_)) => Err(Error::new(sp, "this function may be None").hint("check it first: if f is not None: f()")),
            TyK::Var(_) if self.t.is_var(v.ty) => Err(self.no_infer(v.ty, sp, "this value")),
            _ => err(sp, format!("a value of type {} cannot be called", self.t.show(v.ty))),
        }
    }

    pub fn note_par_call(&mut self, fx: &Fx, inst: InstId, sp: Span) {
        if fx.par.is_some() {
            self.par_calls.push((inst, sp));
        }
    }

    /// An argument that always raises: the function, method or constructor is never entered. What stands before the argument is evaluated.
    fn never_entered(&self, b: &mut Bound, recv: Option<&TE>, sp: Span) -> Option<TE> {
        b.args.iter().position(|a| self.t.sh(a.ty) == NEVER)?;
        let all = recv.into_iter().cloned().chain(std::mem::take(&mut b.args)).collect();
        let last = self.never_of(all, sp).ok()?;
        let ty = last.ty;
        Some(self.wrap_pre(std::mem::take(&mut b.pre), te(TX::Block(vec![], bx(last)), ty, sp)))
    }
    pub fn wrap_pre(&self, pre: Vec<TS>, e: TE) -> TE {
        if pre.is_empty() {
            return e;
        }
        let (ty, sp) = (e.ty, e.sp);
        te(TX::Block(pre, bx(e)), ty, sp)
    }

    pub fn arg_value(&mut self, fx: &mut Fx, a: AV, want: Option<Ty>) -> Res<TE> {
        match a {
            AV::Ast(e) => self.value(fx, e, want),
            AV::Te(t) | AV::If(_, t) | AV::Rest(t) => Ok(t),
        }
    }

    /// `f(1, *xs, k=2)`: the elements of `xs` are arguments like the ones that are written there. Those of a tuple are known. A list may have any length: its
    /// elements fill the parameters that have no argument yet, in turn; a parameter with a default value has it when the list ends before, and what is
    /// left goes to `*args`. With too few or too many the call raises Python's TypeError.
    #[allow(clippy::too_many_arguments)]
    pub fn open_stars<'a>(&mut self, fx: &mut Fx, name: &str, place: Span, params: &[Param], args: Vec<CallArg<'a>>, first: &mut Vec<TS>, sp: Span) -> Res<Vec<CallArg<'a>>> {
        if !args.iter().any(|a| a.star && !matches!(a.v, AV::Rest(_))) {
            return Ok(args);
        }
        let (positional, mut named): (Vec<_>, Vec<_>) = args.into_iter().partition(|a| a.name.is_none());
        let mut flat: Vec<CallArg> = vec![];
        for a in positional {
            if !a.star {
                flat.push(a);
                continue;
            }
            let v = self.arg_value(fx, a.v.clone(), None)?;
            let TyK::Tuple(items) = self.t.k(v.ty).clone() else {
                flat.push(a);
                continue;
            };
            if !self.settled(fx, &v) {
                self.args_before(fx, &mut flat, first)?;
            }
            let whole = if self.settled(fx, &v) { v } else { self.before(fx, v, first)? };
            for (i, ty) in items.into_iter().enumerate() {
                flat.push(CallArg { name: None, star: false, sp: a.sp, v: AV::Te(te(TX::TupleGet(bx(whole.clone()), i as u32), ty, a.sp)) });
            }
        }
        let Some(at) = flat.iter().position(|a| a.star) else {
            flat.extend(named);
            return Ok(flat);
        };
        let rest = params.iter().position(|p| p.star && p.only != 3);
        let fixed = params.iter().position(|p| p.star || p.only >= 2).unwrap_or(params.len());
        // chain(a=_Missing(), b=_Missing(), *rest) of the library: these parameters give written arguments types of their own, the elements of a list have one
        let open = |p: &Param| matches!(&p.default, Some(Expr { kind: EK::Call(f, a), .. }) if a.is_empty() && matches!(&f.kind, EK::Name(n) if n == "_Missing"));
        let fixed = if rest.is_some() { params[..fixed].iter().position(open).map_or(fixed, |k| k.max(at)) } else { fixed };
        let at = at.min(fixed);
        let mut tail = flat.split_off(at);
        self.args_before(fx, &mut flat, first)?;
        // the list of all that follows
        let element = match rest.map(|k| &params[k]) {
            Some(Param { ty: Some(TypeExpr { kind: TK::Name(n, a), .. }), .. }) if a.is_empty() => match n.as_str() { "int" => Some(INT), "float" => Some(FLOAT), "str" => Some(STR), "bool" => Some(BOOL), _ => None },
            _ => None,
        };
        let hint = element.filter(|_| at == fixed).map(|t| self.t.list(t));
        let quiet = named.iter().all(|a| matches!(&a.v, AV::Ast(e) if copies::is_literal(e)));
        let list = if tail.len() == 1 {
            let v = self.arg_value(fx, tail.pop().unwrap().v, hint)?;
            if self.is_vartuple(v.ty).is_some() {
                self.vartuple_list(v)?
            } else if matches!(self.t.k(v.ty), TyK::List(_)) {
                // *args is a tuple of its own, which does not change with the list
                if matches!(v.k, TX::List(_)) || rest.is_none() && quiet { v } else {
                    let ty = v.ty;
                    te(TX::Op("list.copy", vec![v]), ty, sp)
                }
            } else {
                self.to_list(fx, v, sp)?
            }
        } else {
            let written = tail.iter().all(|a| matches!(a.v, AV::Ast(_)));
            let mut items = vec![];
            for a in tail {
                let e = match a.v {
                    AV::Ast(e) if written => e.clone(),
                    v => {
                        let v = self.arg_value(fx, v, None)?;
                        self.bind(fx, v, first)?
                    }
                };
                items.push(if a.star { mk_expr(EK::Star(Box::new(e)), a.sp) } else { e });
            }
            self.value(fx, &mk_expr(EK::List(items), sp), hint)?
        };
        if hint.is_none() {
            self.t.settle(list.ty); // [*xs, 3]: numbers are ints, before the first of them goes into a float
        }
        if at == fixed && rest.is_some() {
            let list = self.as_floats(fx, list, element, sp)?;
            let list = self.before(fx, list, first)?;
            flat.push(CallArg { name: None, star: true, v: AV::Rest(list), sp });
            flat.extend(named);
            return Ok(flat);
        }
        let list = self.bind(fx, list, first)?;
        // parameters that are given by name, in the order of the call
        let given: Vec<usize> = named.iter().filter_map(|a| params[..fixed].iter().position(|p| Some(&p.name) == a.name.as_ref())).collect();
        let end = given.iter().copied().filter(|k| *k >= at).min().unwrap_or(fixed);
        let need = (at..end).rev().find(|k| params[*k].default.is_none()).map_or(0, |k| k + 1 - at);
        let (text, me) = self.full_name(name, place); // for the texts of the exceptions
        let missing: Vec<&str> = (at..at + need).map(|k| params[k].name.as_str()).collect();
        let only = named.iter().filter(|a| params.iter().any(|p| p.only == 2 && Some(&p.name) == a.name.as_ref())).count();
        let least = params[..fixed].iter().filter(|p| p.default.is_none()).count();
        let int = |n: usize| mk_expr(EK::Int(n as u64), sp);
        let words = |s: String| mk_expr(EK::Str(s), sp);
        let call = |f: &str, a: Vec<Expr>| mk_expr(EK::Call(Box::new(name_expr(f, sp)), a.into_iter().map(|value| Arg { name: None, star: false, value }).collect()), sp);
        let len = call("!len", vec![list.clone()]);
        let most = if rest.is_some() && end == fixed { usize::MAX >> 1 } else { end - at };
        if need > 0 || most < usize::MAX >> 1 {
            self.args_before(fx, &mut named, first)?; // everything is evaluated before the numbers are compared
            let dup = given.iter().map(|k| format!("{}={}", params[*k].name, k + me)).collect::<Vec<_>>().join(",");
            let check = call("!_star_check", vec![len.clone(), int(need), int(most), words(text), words(missing.join(",")), words(dup), int(at + me), int(least + me), int(fixed + me), int(only)]);
            let check = self.expr(fx, &check, None)?;
            first.push(TS { k: SX::Expr(check), sp });
        }
        for i in 0..end - at {
            let v = self.value(fx, &mk_expr(EK::Index(Box::new(list.clone()), Box::new(int(i))), sp), None)?;
            let v = if i < need { AV::Te(v) } else {
                let has = self.value(fx, &mk_expr(EK::Cmp(Box::new(len.clone()), vec![(CmpOp::Gt, int(i))]), sp), None)?;
                AV::If(has, v)
            };
            flat.push(CallArg { name: None, star: false, v, sp });
        }
        if rest.is_some() && end == fixed {
            let v = self.value(fx, &mk_expr(EK::Slice(Box::new(list), Some(Box::new(int(end - at))), None, None), sp), None)?;
            let v = self.as_floats(fx, v, element, sp)?;
            let v = self.before(fx, v, first)?;
            flat.push(CallArg { name: None, star: true, v: AV::Rest(v), sp });
        }
        flat.extend(named);
        Ok(flat)
    }
    /// A list of ints for `*args: float`
    fn as_floats(&mut self, fx: &mut Fx, v: TE, element: Option<Ty>, sp: Span) -> Res<TE> {
        let ints = matches!(self.t.k(v.ty), TyK::List(t) if self.t.is_int(*t) && !self.t.is_int_lit(*t));
        if element != Some(FLOAT) || !ints {
            return Ok(v);
        }
        let mut pre = vec![];
        let names = fx.names.clone();
        let it = self.bind(fx, v, &mut pre)?;
        let r = self.template(fx, "[float(_x) for _x in it]", &[("it", it)], None, sp)?;
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    /// The name of a function as Python shows it, `K.f`, `K.__init__`, `make.<locals>.f`, and 1 when it has a `self` or `cls` that the caller does not write
    pub fn full_name(&self, name: &str, place: Span) -> (String, usize) {
        if place.line == 0 {
            return (name.to_string(), 0);
        }
        if let Some(outer) = self.nested.get(&place) {
            return (format!("{outer}.<locals>.{name}"), 0);
        }
        for c in &self.classes {
            let here = || c.def.methods.iter().filter(|m| m.span == place);
            if let Some(m) = here().find(|m| m.name == name).or(here().find(|m| m.name == "__init__")) {
                let me = !m.has_decorator("staticmethod") || attrs::cls_name(m).is_some();
                return (format!("{}.{}", c.def.name, m.name), me as usize);
            }
            if c.def.name == name && c.def.span == place {
                return (format!("{name}.__init__"), 1); // made from the fields
            }
        }
        (name.to_string(), 0)
    }
    /// The arguments in front of a `*` are evaluated before it.
    fn args_before(&mut self, fx: &mut Fx, args: &mut [CallArg], first: &mut Vec<TS>) -> Res<()> {
        for a in args {
            if matches!(&a.v, AV::Ast(e) if copies::is_literal(e) || matches!(e.kind, EK::Lambda(_))) || matches!(a.v, AV::If(..) | AV::Rest(_)) {
                continue;
            }
            let v = self.arg_value(fx, a.v.clone(), None)?;
            a.v = AV::Te(if self.settled(fx, &v) || matches!(self.t.k(v.ty), TyK::Item(_)) { v } else { self.before(fx, v, first)? });
        }
        Ok(())
    }

    /// Matches arguments to parameters, infers type parameters and applies conversions and defaults.
    pub fn bind_args(&mut self, fx: &mut Fx, t: &Target, targs: Option<Vec<Ty>>, args: Vec<CallArg>, want_ret: Option<(TypeExpr, Ty)>, sp: Span) -> Res<Bound> {
        let mut first = vec![];
        let args = self.open_stars(fx, &t.name, t.span, &t.params, args, &mut first, sp)?;
        let mut env = t.env.clone();
        match targs {
            Some(a) => {
                if a.len() != t.tparams.len() {
                    return err(sp, format!("'{}' takes {} type argument(s) but {} given", t.name, t.tparams.len(), a.len()));
                }
                env.extend(t.tparams.iter().cloned().zip(a));
            }
            None => {
                for p in &t.tparams {
                    let v = self.t.var(sp, "type parameter");
                    env.insert(p.clone(), v);
                }
            }
        }
        let n = t.params.len();
        let star = t.params.iter().position(|p| p.star);
        let fixed = star.unwrap_or(n);
        let mut slots: Vec<Option<usize>> = vec![None; n];
        let mut extra: Vec<usize> = vec![];
        let given = args.len();
        for (i, a) in args.iter().enumerate() {
            if let Some(name) = &a.name {
                let Some(k) = t.params.iter().position(|p| p.name == *name && !p.star) else {
                    let names: Vec<String> = t.params.iter().map(|p| p.name.clone()).collect();
                    let e = Error::new(a.sp, format!("{}() has no parameter '{name}'", t.name)).note("defined here", t.span);
                    return Err(match super::exprs::closest(name, &names) {
                        Some(c) => e.hint(format!("did you mean '{c}'?")),
                        None => e,
                    });
                };
                if slots[k].is_some() {
                    return err(a.sp, format!("argument '{name}' is given twice"));
                }
                if t.params[k].only == 1 {
                    return Err(Error::new(a.sp, format!("'{name}' of {}() can only be passed by position", t.name)).note("defined here", t.span));
                }
                slots[k] = Some(i);
            } else if a.star {
                if star.is_none() {
                    return Err(Error::new(a.sp, format!("{}() does not take a variable number of arguments", t.name)).hint("pass the elements one by one"));
                }
                extra.push(i);
            } else if i < fixed {
                if t.params[i].only == 2 {
                    return Err(Error::new(a.sp, format!("{}() takes {} positional argument(s) but {} given", t.name, t.params.iter().filter(|p| p.only != 2).count(), args.iter().filter(|a| a.name.is_none()).count()))
                        .hint(format!("pass '{}' by name: {}=...", t.params[i].name, t.params[i].name)).note("defined here", t.span));
                }
                slots[i] = Some(i);
            } else if star.is_some() {
                extra.push(i);
            } else {
                let e = Error::new(a.sp, format!("{}() takes {n} argument(s) but {given} given", t.name));
                return Err(if t.span.line > 0 { e.note("defined here", t.span) } else { e });
            }
        }
        for (k, p) in t.params.iter().enumerate() {
            if slots[k].is_none() && p.default.is_none() && !p.star {
                let ty = p.ty.as_ref().map(|_| "").unwrap_or("");
                let e = Error::new(sp, format!("{}() is missing the argument '{}'{ty}", t.name, p.name));
                return Err(if t.span.line > 0 { e.note("defined here", t.span) } else { e });
            }
        }
        let mut anns: Vec<Option<Ty>> = vec![];
        for p in &t.params {
            anns.push(match &p.ty {
                Some(ty) => Some(self.resolve_type(ty, t.module, &env)?),
                None => None,
            });
        }
        if let Some((r, w)) = want_ret {
            // The expected result can fix type parameters early (but must not fail the call).
            if !t.tparams.is_empty() {
                let rt = self.resolve_type(&r, t.module, &env)?;
                if self.t.open_var(rt).is_some() && self.t.open_var(w).is_none() && self.t.can_unify(rt, w) {
                    self.t.unify(rt, w);
                }
            }
        }
        let is_fn = |c: &Checker, t: Ty| matches!(c.t.k(t), TyK::Fn(..)) || matches!(c.t.k(t), TyK::Opt(x) if matches!(c.t.k(*x), TyK::Fn(..)));
        let what: Vec<String> = t.params.iter().map(|p| if p.star { format!("'*{}' of {}(), whose arguments all have one type,", p.name, t.name) } else { format!("parameter '{}' of {}()", p.name, t.name) }).collect();
        let mut vals: Vec<Option<TE>> = vec![None; args.len()];
        let mut later: Vec<usize> = vec![];
        let slot_of = |i: usize| slots.iter().position(|s| *s == Some(i));
        for (i, a) in args.iter().enumerate() {
            let k = slot_of(i).or(star).unwrap();
            let ann = anns[k];
            if a.star {
                let w = ann.map(|t| self.t.list(t));
                vals[i] = Some(self.arg_value(fx, a.v.clone(), w)?);
                continue;
            }
            // Functions wait until the other arguments have fixed the type parameters.
            let lambda = matches!(&a.v, AV::Ast(Expr { kind: EK::Lambda(_), .. }));
            if ann.is_some_and(|t| is_fn(self, t)) {
                if lambda {
                    later.push(i);
                    continue;
                }
                let v = self.arg_value(fx, a.v.clone(), ann)?;
                if matches!(self.t.k(v.ty), TyK::Item(_)) {
                    later.push(i);
                    vals[i] = Some(v);
                    continue;
                }
                let v = self.coerce(fx, v, ann.unwrap(), &what[k]);
                vals[i] = Some(self.or_loosen(v, t.module, t.params[k].span)?);
                continue;
            }
            let v = self.arg_value(fx, a.v.clone(), ann);
            // (f([1.5]) for a list[int]: the literal itself does not fit)
            let v = if ann.is_some() { self.or_loosen(v, t.module, t.params[k].span)? } else { v? };
            vals[i] = Some(match ann {
                Some(ty) => {
                    let v = self.coerce(fx, v, ty, &what[k]);
                    let v = self.or_loosen(v, t.module, t.params[k].span)?;
                    if let AV::Ast(e) = &a.v {
                        self.tell_empty(&v, e, t.module, t.params[k].span);
                    }
                    v
                }
                None if matches!(v.k, TX::None) && self.t.open_var(v.ty).is_some() => {
                    // a literal None: the function is specialised for it, 'if x is None' is decided at compile time
                    let t = self.t.var(v.sp, "literal None");
                    te(TX::None, self.t.opt(t), v.sp)
                }
                None => {
                    if let AV::Ast(e) = &a.v {
                        self.tell_empty(&v, e, t.module, t.params[k].span);
                    }
                    v
                }
            });
        }
        for i in later {
            let k = slot_of(i).or(star).unwrap();
            let ty = anns[k].unwrap();
            let v = match vals[i].take() {
                Some(v) => v,
                None => self.arg_value(fx, args[i].v.clone(), Some(ty))?,
            };
            vals[i] = Some(match self.convert(Some(fx), v, ty)? {
                Ok(v) => v,
                Err(v) => return Err(if matches!(self.t.k(v.ty), TyK::Item(_)) { self.fn_mismatch(&v, ty) } else { self.mismatch(&v, ty, &what[k]) }),
            });
        }
        // Keep left-to-right evaluation when keyword arguments are out of order.
        let mut pre = first;
        let order: Vec<usize> = slots.iter().flatten().copied().collect();
        if order.windows(2).any(|w| w[0] > w[1]) {
            for (v, a) in vals.iter_mut().zip(&args) {
                let x = v.take().unwrap();
                if self.settled(fx, &x) || matches!(a.v, AV::If(..)) {
                    *v = Some(x);
                    continue;
                }
                let l = self.temp(fx, x.ty, x.sp);
                let t = self.local(fx, l, x.sp);
                pre.push(TS { k: SX::Set(t.clone(), x), sp });
                *v = Some(t);
            }
        }
        let (mut out, mut tys) = (vec![], vec![]);
        for (k, p) in t.params.iter().enumerate() {
            if p.star {
                let elem = match anns[k] {
                    Some(t) => t,
                    None => self.t.var(sp, "variable argument"),
                };
                let lt = self.t.list(elem);
                if extra.len() == 1 && args[extra[0]].star {
                    let v = vals[extra[0]].take().unwrap();
                    let v = if self.is_vartuple(v.ty).is_some() { self.vartuple_list(v)? } else if matches!(self.t.k(v.ty), TyK::List(_)) { v } else { self.to_list(fx, v, sp)? };
                    out.push(self.coerce(fx, v, lt, &what[k])?);
                } else {
                    let mut items = vec![];
                    for &i in &extra {
                        if args[i].star {
                            return Err(Error::new(args[i].sp, "'*' unpacking cannot be mixed with other variable arguments").hint("build one list first"));
                        }
                        let v = vals[i].take().unwrap();
                        let v = self.coerce(fx, v, elem, &what[k]);
                        items.push(if p.ty.is_some() { self.or_loosen(v, t.module, p.span)? } else { v? });
                    }
                    out.push(te(TX::List(items), lt, sp));
                }
                tys.push(lt);
                continue;
            }
            let v = match slots[k] {
                Some(i) => {
                    let v = vals[i].take().unwrap();
                    if let AV::If(has, _) = &args[i].v {
                        let d = match t.ready.get(&p.name) {
                            Some(d) => d.clone(),
                            None => self.default_value(fx, p.default.as_ref().unwrap(), t.modules.get(&p.name).copied().unwrap_or(t.module), &env, anns[k], &what[k])?,
                        };
                        let ty = match anns[k] {
                            Some(a) => a,
                            None if matches!(d.k, TX::None) => self.t.opt(v.ty),
                            None => self.join(v.ty, d.ty)?.unwrap_or(v.ty),
                        };
                        let (v, d) = (self.coerce(fx, v, ty, &what[k])?, self.coerce(fx, d, ty, &what[k])?);
                        te(TX::Cond(bx(has.clone()), bx(v), bx(d)), ty, sp)
                    } else {
                        v
                    }
                }
                None if t.ready.contains_key(&p.name) => {
                    let v = t.ready[&p.name].clone();
                    match anns[k] {
                        Some(a) => self.coerce(fx, v, a, &what[k])?,
                        None => v,
                    }
                }
                None => {
                    let v = self.default_value(fx, p.default.as_ref().unwrap(), t.modules.get(&p.name).copied().unwrap_or(t.module), &env, anns[k], &what[k]);
                    if p.ty.is_some() { self.or_loosen(v, t.module, p.span)? } else { v? }
                }
            };
            if self.t.sh(v.ty) == UNIT && !matches!(v.k, TX::None) {
                return err(v.sp, "this call does not return a value");
            }
            tys.push(anns[k].unwrap_or(v.ty));
            out.push(v);
        }
        for p in &t.tparams {
            // `def f[T](xs: Iterable[T]) -> list[T]`: an annotation that says too little was taken away, and the body tells what T is. f([]): nobody can know
            fn names(t: &TypeExpr, n: &str) -> bool {
                match &t.kind {
                    TK::Name(m, a) => m == n || a.iter().any(|x| names(x, n)),
                    TK::Opt(x) => names(x, n),
                    TK::Tuple(v) => v.iter().any(|x| names(x, n)),
                    TK::Fn(v, r) => names(r, n) || v.iter().any(|x| names(x, n)),
                }
            }
            let told = t.params.iter().any(|q| q.ty.as_ref().is_some_and(|x| names(x, p)));
            let empty = matches!(self.t.k(self.t.sh(env[p])), TyK::Var(v) if self.t.vars[*v as usize].what == crate::types::EMPTY_ARGUMENT);
            // (as open as an argument: `heappop(xs)` with a list that nothing was put into so far)
            let open = |c: &Checker| matches!(c.t.k(c.t.sh(env[p])), TyK::Var(v) if out.iter().any(|a: &TE| c.t.occurs(*v, a.ty)));
            if self.t.is_var(env[p]) && told && !empty && !open(self) {
                return Err(Error::new(sp, format!("cannot infer type parameter '{p}' of {}()", t.name)).hint(format!("give it explicitly: {}[int](...)", t.name)));
            }
        }
        let given = (0..n).filter(|k| slots[*k].is_some() || t.params[*k].star).collect();
        Ok(Bound { pre, args: out, tys, env, given })
    }

    #[allow(clippy::too_many_arguments)]
    fn call_sym(&mut self, fx: &mut Fx, s: Sym, n: &str, f: &Expr, targs: Option<Vec<Ty>>, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        match s {
            Sym::Func(def) => {
                let module = self.func_module(fx.module, n, &def);
                if def.ext.is_some() {
                    return self.extern_call(fx, &def, module, args, sp);
                }
                if let Some(t) = self.json_target(module, &def, &targs, want) {
                    return self.json_loads(fx, module, def.name == "load", t, args, sp);
                }
                self.call_def(fx, &def, module, targs, ast_args(args), want, sp)
            }
            Sym::Class(c) => self.construct(fx, c, targs, ast_args(args), want, sp),
            Sym::Alias(i) => {
                // it may be one of another module: vectors.v(1)
                let (m, _, params, body) = self.aliases[i as usize].clone();
                let given = targs.unwrap_or_default();
                if params.len() != given.len() {
                    return err(f.span, format!("'{n}' takes {} type argument(s) but {} given", params.len(), given.len()));
                }
                let t = self.resolve_type(&body, m, &params.into_iter().zip(given).collect())?;
                match self.adt(t) {
                    Some((c, a)) => self.construct(fx, c, Some(a), ast_args(args), want, sp),
                    None => {
                        let v = self.convert_call(fx, t, args, sp)?;
                        self.coerce(fx, v, t, "this constructor")
                    }
                }
            }
            Sym::Module(_) => err(sp, format!("module '{n}' cannot be called")),
            _ => {
                let v = self.expr(fx, f, None)?;
                self.call_value(fx, v, args, sp)
            }
        }
    }

    /// `T(x)` where T is a type parameter or alias of a builtin type.
    fn convert_call(&mut self, fx: &mut Fx, t: Ty, args: &[Arg], sp: Span) -> Res<TE> {
        if let Some((c, a)) = self.adt(t) {
            return self.construct(fx, c, Some(a), ast_args(args), None, sp);
        }
        let n = match self.t.k(t) {
            TyK::List(_) => "list".to_string(),
            TyK::Dict(..) => "dict".into(),
            TyK::Set(_) => "set".into(),
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str => self.t.show(t),
            _ => return err(sp, format!("{} cannot be constructed like this", self.t.show(t))),
        };
        self.builtin_call(fx, &n, args, Some(t), sp)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn call_def(&mut self, fx: &mut Fx, def: &Rc<FuncDef>, module: ModId, targs: Option<Vec<Ty>>, args: Vec<CallArg>, want: Option<Ty>, sp: Span) -> Res<TE> {
        let args = self.expected_arg(fx, def, args, want, sp)?;
        let (def, args, first) = self.spread_def(fx, def, 0, args, sp)?;
        if !first.is_empty() {
            let r = self.call_def(fx, &def, module, targs, args, want, sp)?;
            return Ok(self.wrap_pre(first, r));
        }
        let def = &def;
        let t = Target {
            name: def.name.clone(), params: def.params.clone(), tparams: def.tparams.clone(), module, env: HashMap::new(), span: def.span, ready: HashMap::new(),
            modules: HashMap::new(),
        };
        let want_ret = def.ret.clone().zip(want);
        let mut b = self.bind_args(fx, &t, targs, args, want_ret, sp)?;
        if let Some(r) = self.never_entered(&mut b, None, sp) {
            return Ok(r);
        }
        self.literal_args = self.literals(def, module, 0, &b.args);
        let inst = self.instantiate(Some(fx), def, module, None, None, b.tys, b.env, sp)?;
        self.note_par_call(fx, inst, sp);
        let ty = self.insts[inst as usize].ret;
        Ok(self.wrap_pre(b.pre, te(TX::Call(inst, b.args), ty, sp)))
    }

    fn extern_call(&mut self, fx: &mut Fx, def: &Rc<FuncDef>, module: ModId, args: &[Arg], sp: Span) -> Res<TE> {
        let id = match self.extern_map.get(&def_key(def)) {
            Some(i) => *i,
            None => {
                let env = HashMap::new();
                let params = def.params.iter().map(|p| self.resolve_type(p.ty.as_ref().unwrap(), module, &env)).collect::<Res<Vec<_>>>()?;
                let ret = match &def.ret {
                    Some(r) => self.resolve_type(r, module, &env)?,
                    None => UNIT,
                };
                for n in def.ext.iter().flat_map(|x| &x.changes) {
                    if let Some(k) = def.params.iter().position(|p| p.name == *n) {
                        if matches!(self.t.k(params[k]), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str | TyK::CStr) {
                            return Err(Error::new(def.span, format!("'changes {n}' says nothing: {} is a value, and a C function gets a copy of it", self.t.show(params[k]))).hint("name only parameters with an address, a list, an object or a file"));
                        }
                    }
                }
                self.externs.push(ExternFn { def: def.clone(), params, ret });
                self.extern_map.insert(def_key(def), self.externs.len() as u32 - 1);
                self.externs.len() as u32 - 1
            }
        };
        let t = Target { name: def.name.clone(), params: def.params.clone(), tparams: vec![], module, env: HashMap::new(), span: def.span, ready: HashMap::new(), modules: HashMap::new() };
        let b = self.bind_args(fx, &t, None, ast_args(args), None, sp)?;
        let ty = self.externs[id as usize].ret;
        Ok(self.wrap_pre(b.pre, te(TX::CallExtern(id, b.args), ty, sp)))
    }

    // ---------------------------------------------------------------- methods

    pub fn any_method(&mut self, fx: &mut Fx, recv: TE, m: &str, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        if self.t.sh(recv.ty) == NEVER {
            return Ok(recv);
        }
        if self.is_py(recv.ty) {
            return self.py_call(fx, recv, Some(m), ast_args(args), sp);
        }
        if self.adt(recv.ty).is_some() {
            return self.method_call(fx, recv, m, args, want, sp);
        }
        self.builtin_method(fx, recv, m, args, want, sp)
    }

    pub fn method_call(&mut self, fx: &mut Fx, recv: TE, name: &str, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        self.method_call_args(fx, recv, name, ast_args(args), want, sp)
    }
    pub fn method_call_te(&mut self, fx: &mut Fx, recv: TE, name: &str, args: Vec<TE>, sp: Span) -> Res<TE> {
        self.method_call_args(fx, recv, name, te_args(args), None, sp)
    }

    pub fn method_call_args(&mut self, fx: &mut Fx, recv: TE, name: &str, args: Vec<CallArg>, want: Option<Ty>, sp: Span) -> Res<TE> {
        let Some(m) = self.find_method(recv.ty, name)? else {
            if let Some(r) = self.named_method(fx, &recv, name, &args, sp)? {
                return Ok(r);
            }
            if let Some((c, _)) = self.adt(recv.ty) {
                // self.Node(...): a class defined inside of the class
                let mut at = Some(c);
                while let Some(k) = at {
                    if let Some(Sym::Class(i)) = self.modules[self.classes[k as usize].module].names.get(&format!("{}.{name}", self.class_def(k).name)).cloned() {
                        return self.construct(fx, i, None, args, want, sp);
                    }
                    at = self.base_of(k);
                }
            }
            if self.is_json(recv.ty) {
                // data["name"].upper(): the methods of lists and dicts are written in json.cyp
                let strs = ["upper", "lower", "strip", "lstrip", "rstrip", "split", "rsplit", "splitlines", "startswith", "endswith", "replace", "join", "title", "capitalize",
                    "encode", "isdigit", "isalpha", "isalnum", "find", "rfind", "format", "zfill", "ljust", "rjust", "center", "partition", "rpartition", "removeprefix", "removesuffix"];
                if strs.contains(&name) {
                    let called = te(TX::Str(name.into()), STR, sp); // for the AttributeError
                    let inner = self.method_call_te(fx, recv, "_text", vec![called], sp)?;
                    let mut plain = vec![];
                    for a in &args {
                        match &a.v {
                            AV::Ast(e) => plain.push(Arg { name: a.name.clone(), star: a.star, value: (*e).clone() }),
                            _ => return err(sp, format!("json.Value has no method '{name}'")),
                        }
                    }
                    return self.builtin_method(fx, inner, name, &plain, want, sp);
                }
            }
            // a field that holds a function
            let v = self.member(fx, recv, name, sp)?;
            return self.call_value_args(fx, v, args, sp);
        };
        // a static or class method that a subclass has as well, or that looks at its class: that of the object
        if let (true, Some((c, _))) = (m.def.has_decorator("staticmethod"), self.adt(recv.ty)) {
            let simple = |d: &FuncDef| d.tparams.is_empty() && d.params.iter().all(|p| !p.star);
            let below = self.below(c);
            let looks = !below.is_empty() && attrs::cls_name(&m.def).is_some_and(|n| syntax::free_names(&m.def).contains(n));
            let all: Vec<Rc<FuncDef>> = below.into_iter().filter_map(|k| self.class_def(k).methods.iter().find(|x| x.name == name).cloned()).collect();
            if (looks || !all.is_empty()) && simple(&m.def) && all.iter().all(|d| simple(d)) && self.class_def(c).tparams.is_empty() {
                return self.method_call_args(fx, recv, &format!("$static {name}"), args, want, sp);
            }
        }
        let mut m = m;
        let args = self.expected_arg(fx, &m.def, args, want, sp)?;
        let (def, args, first) = self.spread_def(fx, &m.def, !m.def.has_decorator("staticmethod") as usize, args, sp)?;
        if !Rc::ptr_eq(&def, &m.def) {
            if self.adt(recv.ty).is_some_and(|(c, _)| self.is_virtual(c, name)) {
                return err(sp, format!("{name}() takes '*' arguments, which does not work for methods that a subclass overrides"));
            }
            m.def = def;
        }
        if !first.is_empty() {
            // the object is evaluated before the arguments
            let mut pre = vec![];
            let recv = if self.settled(fx, &recv) { recv } else if self.kind_of(recv.ty) == Some(ClassKind::Struct) && super::stmts::is_place(&recv) { self.stable(fx, recv, &mut pre) } else { self.before(fx, recv, &mut pre)? };
            pre.extend(first);
            let r = self.method_with(fx, recv, m, name, args, want, sp)?;
            return Ok(self.wrap_pre(pre, r));
        }
        self.method_with(fx, recv, m, name, args, want, sp)
    }

    #[allow(clippy::too_many_arguments)]
    fn method_with(&mut self, fx: &mut Fx, recv: TE, m: classes::Method, name: &str, args: Vec<CallArg>, want: Option<Ty>, sp: Span) -> Res<TE> {
        if m.def.has_decorator("staticmethod") {
            return self.static_call(fx, &m, recv.ty, args, want, sp);
        }
        if m.def.has_decorator("property") && !args.is_empty() {
            return err(sp, format!("'{name}' is a property and takes no arguments"));
        }
        let (c, _) = self.adt(recv.ty).unwrap();
        let env = self.class_env(m.owner);

        let t = Target { name: name.to_string(), params: m.def.params[1..].to_vec(), tparams: m.def.tparams.clone(), module: m.module, env, span: m.def.span, ready: HashMap::new(), modules: HashMap::new() };
        // x.f(b=1): the versions of the method get their arguments by place
        for n in args.iter().filter_map(|a| a.name.as_deref()).filter(|n| *n != "**" && !n.contains('$')) {
            let place = |d: &FuncDef| d.params.iter().position(|p| p.name == n && !p.star && p.only != 3);
            let Some(at) = place(&m.def) else { continue };
            for k in self.below(c) {
                let Some(d) = self.class_def(k).methods.iter().find(|x| x.name == name && !x.has_decorator("staticmethod")) else { continue };
                if place(d).is_some_and(|i| i != at) {
                    return Err(Error::new(sp, format!("'{n}' is given by name, and in {}.{name}() this parameter has another place", self.class_def(k).name)).note("this version of the method", d.span)
                        .hint("give the parameters of all versions the same order, or pass the arguments without names"));
                }
            }
        }
        let want_ret = m.def.ret.clone().zip(want);
        // an object of a generic class that takes another kind of value than before: box.add(Circle()), box.add(Square())
        let tparams = self.class_def(c).tparams.clone();
        let generic = |p: &Param| matches!(&p.ty, Some(TypeExpr { kind: TK::Name(n, a), .. }) if a.is_empty() && tparams.contains(n));
        let again = (c == self.adt(m.owner).map_or(c, |o| o.0) && t.params.iter().any(generic)).then(|| args.clone());
        let mut b = match self.bind_args(fx, &t, None, args, want_ret, sp) {
            Ok(b) => b,
            Err(e) => {
                for (p, a) in t.params.iter().zip(again.iter().flatten()).filter(|(p, a)| generic(p) && a.name.is_none() && !a.star) {
                    let Some(TypeExpr { kind: TK::Name(n, _), .. }) = &p.ty else { continue };
                    let ty = match &a.v {
                        AV::Ast(x) => self.value(fx, x, None).map(|v| v.ty).unwrap_or(UNIT),
                        AV::Te(v) | AV::If(_, v) | AV::Rest(v) => v.ty,
                    };
                    let k = tparams.iter().position(|x| x == n).unwrap();
                    if ty != UNIT && self.widen_place(fx, &recv, Some(widen::Step::Arg(k)), ty)? {
                        return err(sp, "restart");
                    }
                }
                return Err(e);
            }
        };
        let mut recv = recv;
        if !b.pre.is_empty() && !self.settled(fx, &recv) && self.kind_of(recv.ty) != Some(ClassKind::Struct) {
            // the object is evaluated before the arguments
            let l = self.temp(fx, recv.ty, recv.sp);
            let t = self.local(fx, l, recv.sp);
            b.pre.insert(0, TS { k: SX::Set(t.clone(), recv), sp });
            recv = t;
        }
        if let Some(r) = self.never_entered(&mut b, Some(&recv), sp) {
            return Ok(r);
        }
        if self.is_virtual(c, name) {
            if !m.def.tparams.is_empty() {
                return err(sp, "generic methods cannot be overridden");
            }
            let some = |v: Vec<TE>| v.into_iter().enumerate().filter(|(i, _)| b.given.contains(i)).map(|x| x.1).collect::<Vec<_>>();
            let tys = b.given.iter().map(|i| b.tys[*i]).collect();
            b.args = some(std::mem::take(&mut b.args));
            let v = self.virtual_method(recv.ty, name, tys, b.given.clone(), sp)?;
            if fx.par.is_some() {
                let i: Vec<InstId> = self.virts[v as usize].impls.iter().map(|x| x.1).collect();
                i.into_iter().for_each(|i| self.par_calls.push((i, sp)));
            }
            self.sync_globals(fx);
            let ty = self.virts[v as usize].ret;
            let mut a = vec![recv];
            a.extend(b.args);
            return Ok(self.wrap_pre(b.pre, te(TX::CallVirt(v, a), ty, sp)));
        }
        if m.def.body.is_none() {
            return err(sp, format!("'{name}' has no implementation"));
        }
        let own = b.env.iter().filter(|(k, _)| m.def.tparams.contains(k)).map(|(k, v)| (k.clone(), *v)).collect();
        self.literal_args = self.literals(&m.def, m.module, 1, &b.args);
        let inst = self.instantiate(Some(fx), &m.def, m.module, Some(m.owner), None, b.tys, own, sp)?;
        self.note_par_call(fx, inst, sp);
        let ty = self.insts[inst as usize].ret;
        let mut recv = self.upcast(recv, m.owner);
        if self.kind_of(recv.ty) == Some(ClassKind::Struct) {
            super::stmts::touched(&mut recv); // the method may change it
        }
        let mut a = vec![recv];
        a.extend(b.args);
        Ok(self.wrap_pre(b.pre, te(TX::Call(inst, a), ty, sp)))
    }

    fn upcast(&mut self, v: TE, to: Ty) -> TE {
        if self.t.resolve(v.ty) == self.t.resolve(to) {
            return v;
        }
        let sp = v.sp;
        te(TX::Cast(bx(v), false), to, sp)
    }

    /// `recv` is the class of the call, which a class method knows as `cls`.
    pub fn static_call(&mut self, fx: &mut Fx, m: &classes::Method, recv: Ty, args: Vec<CallArg>, want: Option<Ty>, sp: Span) -> Res<TE> {
        let (def, args, first) = self.spread_def(fx, &m.def, 0, args, sp)?;
        let m = &classes::Method { owner: m.owner, def, module: m.module };
        if !first.is_empty() {
            let r = self.static_call(fx, m, recv, args, want, sp)?;
            return Ok(self.wrap_pre(first, r));
        }
        let cls: HashMap<String, Ty> = attrs::cls_name(&m.def).map(|n| (n.to_string(), recv)).into_iter().collect();
        let env = self.class_env(m.owner);
        let t = Target { name: m.def.name.clone(), params: m.def.params.clone(), tparams: m.def.tparams.clone(), module: m.module, env, span: m.def.span, ready: HashMap::new(), modules: HashMap::new() };
        let mut b = self.bind_args(fx, &t, None, args, m.def.ret.clone().zip(want), sp)?;
        if let Some(r) = self.never_entered(&mut b, None, sp) {
            return Ok(r);
        }
        self.literal_args = self.literals(&m.def, m.module, 0, &b.args);
        let inst = self.instantiate(Some(fx), &m.def, m.module, Some(m.owner), None, b.tys, cls, sp)?;
        self.note_par_call(fx, inst, sp);
        let ty = self.insts[inst as usize].ret;
        Ok(self.wrap_pre(b.pre, te(TX::Call(inst, b.args), ty, sp)))
    }

    /// `Class.name(...)`: enum variant, static method, or a method with an explicit receiver.
    #[allow(clippy::too_many_arguments)]
    fn class_call(&mut self, fx: &mut Fx, c: u32, name: &str, targs: &[Ty], args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        let def = self.class_def(c).clone();
        if let Some(i) = def.variants.iter().position(|v| v.name == name) {
            return self.variant(fx, c, i, targs, args, want, sp);
        }
        let ty = {
            let a = if targs.is_empty() { def.tparams.iter().map(|_| self.t.var(sp, "type argument")).collect() } else { targs.to_vec() };
            self.t.mk(TyK::Adt(c, a))
        };
        match self.find_method(ty, name)? {
            Some(m) if m.def.has_decorator("staticmethod") => self.static_call(fx, &m, ty, ast_args(args), want, sp),
            Some(m) if !args.is_empty() && args[0].name.is_none() => {
                // Class.method(obj): exactly this version, no dynamic dispatch
                if name == "__init__" && fx.init_of.is_some() && self.path(fx, &args[0].value).as_deref() == Some("L0") {
                    let me = self.local(fx, 0, sp);
                    if self.is_sub(me.ty, ty)? {
                        return self.parent_init(fx, me, ty, &args[1..], want, sp);
                    }
                }
                let recv = self.value(fx, &args[0].value, None)?;
                let ty = self.t.resolve(ty);
                if !self.is_sub(recv.ty, ty)? {
                    return Err(self.mismatch(&recv, ty, "the receiver"));
                }
                self.direct_method(fx, recv, &m, &args[1..], want, sp)
            }
            Some(m) => Err(Error::new(sp, format!("'{name}' needs an instance of {}", def.name)).hint("call it on an object, or mark it with @staticmethod").note("defined here", m.def.span)),
            None => {
                // Outer.Inner(...), or an attribute that holds a function
                if let Some(Sym::Class(k)) = self.modules[self.classes[c as usize].module].names.get(&format!("{}.{name}", def.name)).cloned() {
                    return self.construct(fx, k, None, ast_args(args), want, sp);
                }
                if name == "_make" && def.named && args.len() == 1 {
                    // the fields from a list
                    let mut pre = vec![];
                    let v = self.value(fx, &args[0].value, None)?;
                    let v = if matches!(self.t.k(v.ty), TyK::Tuple(_)) { v } else { self.to_list(fx, v, sp)? };
                    let v = self.bind(fx, v, &mut pre)?;
                    let all = (0..def.fields.len()).map(|i| Arg { name: None, star: false, value: mk_expr(EK::Index(Box::new(v.clone()), Box::new(mk_expr(EK::Int(i as u64), sp))), sp) }).collect::<Vec<_>>();
                    let r = self.construct(fx, c, None, ast_args(&all), want, sp)?;
                    return Ok(self.wrap_pre(pre, r));
                }
                if let Some(v) = self.class_var(fx, c, name, sp)? {
                    return self.call_value(fx, v, args, sp);
                }
                if def.fields.iter().any(|f| f.name == name && f.default.is_some()) {
                    let v = self.class_member(fx, c, name, None, sp)?;
                    return self.call_value(fx, v, args, sp);
                }
                let mut names: Vec<String> = def.variants.iter().map(|v| v.name.clone()).collect();
                names.extend(def.methods.iter().map(|m| m.name.clone()));
                let e = Error::new(sp, format!("'{}' has no '{name}'", def.name));
                Err(match super::exprs::closest(name, &names) {
                    Some(c) => e.hint(format!("did you mean '{c}'?")),
                    None => e,
                })
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn variant(&mut self, fx: &mut Fx, c: u32, i: usize, targs: &[Ty], args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        let def = self.class_def(c).clone();
        let v = &def.variants[i];
        let module = self.classes[c as usize].module;
        let params: Vec<Param> = v.fields.iter().map(|(n, t)| Param { name: n.clone(), ty: Some(t.clone()), default: None, star: false, only: 0, span: v.span }).collect();
        if params.is_empty() {
            return Err(Error::new(sp, format!("variant '{}' has no values", v.name)).hint(format!("write {}.{} without parentheses", def.name, v.name)));
        }
        let t = Target { name: format!("{}.{}", def.name, v.name), params, tparams: vec![], module, env: self.fresh_env(&def.tparams, targs, sp), span: v.span, ready: HashMap::new(), modules: HashMap::new() };
        let a: Vec<Ty> = def.tparams.iter().map(|p| t.env[p]).collect();
        let ty = self.t.mk(TyK::Adt(c, a));
        if let Some(w) = want {
            if self.adt(w).is_some_and(|(d, _)| d == c) && self.t.can_unify(w, ty) {
                self.t.unify(w, ty);
            }
        }
        let b = self.bind_args(fx, &t, None, ast_args(args), None, sp)?;
        let ty = self.t.settle(ty);
        Ok(self.wrap_pre(b.pre, te(TX::Variant(i as u32, b.args), ty, sp)))
    }

    fn fresh_env(&mut self, tparams: &[String], targs: &[Ty], sp: Span) -> HashMap<String, Ty> {
        let mut env = HashMap::new();
        for (i, p) in tparams.iter().enumerate() {
            let t = match targs.get(i) {
                Some(t) => *t,
                None => self.t.var(sp, "type argument"),
            };
            env.insert(p.clone(), t);
        }
        env
    }

    // ---------------------------------------------------------------- construction

    /// Nearest class in the parent chain that has its own `__init__`.
    pub fn find_init(&mut self, ty: Ty) -> Res<Option<(Ty, Rc<FuncDef>, ModId)>> {
        let mut cur = ty;
        loop {
            let (c, _) = self.adt(cur).unwrap();
            let def = self.class_def(c).clone();
            if let Some(m) = def.methods.iter().find(|m| m.name == "__init__") {
                return Ok(Some((cur, m.clone(), self.classes[c as usize].module)));
            }
            let i = self.class_inst(cur)?;
            match self.class_insts[i].parent {
                Some(p) => cur = p,
                None => return Ok(None),
            }
        }
    }

    pub fn has_own_init(&self, c: u32) -> bool {
        let mut at = Some(c);
        while let Some(k) = at {
            if self.class_def(k).methods.iter().any(|m| m.name == "__init__") {
                return true;
            }
            at = self.base_of(k);
        }
        false
    }
    /// The fields that a class and its parents declare.
    fn field_names(&self, c: u32) -> HashSet<String> {
        let (mut all, mut at) = (HashSet::new(), Some(c));
        while let Some(k) = at {
            all.extend(self.class_def(k).fields.iter().map(|f| f.name.clone()));
            at = self.base_of(k);
        }
        all
    }
    /// Number of parameters of the generated constructor of an exception class.
    fn exception_fields(&self, c: u32) -> usize {
        let (mut n, mut at) = (0, Some(c));
        while let Some(k) = at {
            n += self.class_def(k).fields.iter().filter(|f| f.name != "_loc" && f.opts.init).count();
            at = self.base_of(k);
        }
        n
    }

    pub fn construct(&mut self, fx: &mut Fx, c: u32, targs: Option<Vec<Ty>>, args: Vec<CallArg>, want: Option<Ty>, sp: Span) -> Res<TE> {
        if self.class_def(c).name == "frozenset" && c == self.prelude_class("frozenset") && matches!(args[..], [] | [CallArg { v: AV::Ast(_), .. }]) {
            // frozenset(xs) for anything that set() takes
            let plain: Vec<Arg> = args.iter().map(|a| Arg { name: a.name.clone(), star: a.star, value: match a.v { AV::Ast(e) => e.clone(), _ => unreachable!() } }).collect();
            let s = self.builtin_call(fx, "set", &plain, None, sp)?;
            return self.construct(fx, c, targs, te_args(vec![s]), want, sp);
        }
        let def = self.class_def(c).clone();
        let mut args = args;
        let plain_exception = def.fields.is_empty() && def.name != "BaseException" && self.derives(c, self.prelude_class("BaseException")) && !self.has_own_init(c);
        if plain_exception && !args.is_empty() && args.iter().all(|a| a.name.is_none() && !a.star) && c != self.prelude_class("KeyError") {
            // ValueError(5), ValueError("bad", 5): the text is that of the value or of the tuple of all values
            let fields = self.exception_fields(c);
            if args.len() == 1 || args.len() > fields {
                let mut vals = vec![];
                for a in args.iter() {
                    vals.push(self.arg_value(fx, a.v.clone(), None)?);
                }
                let v = if vals.len() == 1 { vals.pop().unwrap() } else {
                    let ty = self.t.mk(TyK::Tuple(vals.iter().map(|v| v.ty).collect()));
                    te(TX::Tuple(vals), ty, sp)
                };
                let v = if self.t.sh(v.ty) == STR { v } else if matches!(self.t.k(v.ty), TyK::Opt(x) if self.t.sh(*x) == STR) || self.is_json(v.ty) {
                    self.coerce(fx, v, STR, "the message of this exception")?
                } else {
                    self.need(Need::Show, v.ty, sp);
                    te(TX::Op("str", vec![v]), STR, sp)
                };
                args = te_args(vec![v]);
            }
        }
        if let (true, Some(CallArg { v, star: false, sp: at, .. })) = (c == self.prelude_class("KeyError"), args.first_mut()) {
            // the message of a KeyError is the key as repr() shows it
            let e = match v {
                AV::Ast(e) => self.value(fx, e, None)?,
                AV::Te(t) | AV::If(_, t) | AV::Rest(t) => t.clone(),
            };
            self.need(Need::Show, e.ty, *at);
            *v = AV::Te(te(TX::Op("repr", vec![e]), STR, *at));
        }
        self.bytes_as_ints(fx, c, &mut args)?;
        match def.kind {
            ClassKind::Trait => return Err(Error::new(sp, format!("trait '{}' cannot be instantiated", def.name)).hint("create one of the classes that implement it")),
            ClassKind::Enum if def.methods.iter().any(|m| m.name == "_from_value") => {
                let ty = self.t.mk(TyK::Adt(c, vec![]));
                let m = self.find_method(ty, "_from_value")?.unwrap();
                return self.static_call(fx, &m, ty, args, want, sp);
            }
            ClassKind::Enum => {
                let v = def.variants.first().map(|v| v.name.clone()).unwrap_or_default();
                return Err(Error::new(sp, format!("enum '{}' is created through its variants", def.name)).hint(format!("for example {}.{v}", def.name)));
            }
            _ => {}
        }
        self.created.insert(c);
        if self.empty_versions.contains(&c) {
            self.note_type(widen::Spot::Field(c, "$created".into()), INT)?;
        }
        if def.kind == ClassKind::Class {
            let missing = self.abstract_methods(c)?;
            if !missing.is_empty() {
                let names = missing.iter().map(|m| format!("'{m}'")).collect::<Vec<_>>().join(", ");
                let text = format!("Can't instantiate abstract class {} without an implementation for abstract method{} {names}", def.name, if missing.len() > 1 { "s" } else { "" });
                let e = self.construct(fx, self.prelude_class("TypeError"), None, te_args(vec![te(TX::Str(text), STR, sp)]), None, sp)?;
                return Ok(te(TX::Op("raise", vec![e]), NEVER, sp));
            }
        }
        if let Some(t) = &targs {
            if t.len() != def.tparams.len() {
                return err(sp, format!("'{}' takes {} type argument(s) but {} given", def.name, def.tparams.len(), t.len()));
            }
        }
        let env = self.fresh_env(&def.tparams, targs.as_deref().unwrap_or(&[]), sp);
        let a: Vec<Ty> = def.tparams.iter().map(|p| env[p]).collect();
        let ty = self.t.mk(TyK::Adt(c, a));
        if let Some(w) = want {
            let w = if let TyK::Opt(x) = self.t.k(w) { *x } else { w };
            if self.adt(w).is_some_and(|(d, _)| d == c) && self.t.can_unify(w, ty) {
                self.t.unify(w, ty);
            }
        }
        // find __init__ without instantiating an incomplete generic class
        let own = def.methods.iter().find(|m| m.name == "__init__").cloned();
        let init = match own {
            Some(m) => Some((ty, m, self.classes[c as usize].module)),
            None if def.bases.is_empty() || def.data.is_some() => None,
            None => self.find_init(ty)?,
        };
        if let Some((owner, mut m, module)) = init {
            let (mut args, mut opened) = (args, vec![]);
            if m.params.iter().any(|p| p.only == 3 || p.special()) && sets_declared_fields(&self.field_names(c), &m) {
                // one version of __init__ for every shape of the keywords and for literals, as with functions
                let (d, rest, first) = self.spread_def(fx, &m, 1, args, sp)?;
                (m, args, opened) = (d, rest, first);
            }
            let oenv = if owner == ty { env } else { self.class_env(owner) };
            let t = Target { name: def.name.clone(), params: m.params[1.min(m.params.len())..].to_vec(), tparams: vec![], module, env: oenv, span: m.span, ready: HashMap::new(), modules: HashMap::new() };
            let mut b = self.bind_args(fx, &t, None, args, None, sp)?;
            b.pre.splice(0..0, opened);
            if let Some(r) = self.never_entered(&mut b, None, sp) {
                return Ok(r);
            }
            let ty = self.t.settle(ty);
            let owner = self.t.settle(owner);
            if m.params.iter().skip(1).any(|p| p.ty.is_none()) {
                // the body of __init__ is checked when the class is first looked at: it should know its arguments then
                let env = self.class_env(owner);
                let ps = self.init_params(&m, module, &env, owner)?;
                for (i, t) in ps.iter().enumerate() {
                    if m.params[i + 1].ty.is_none() && self.t.open_var(*t).is_some() && !matches!(b.args[i].k, TX::None) {
                        let v = self.t.settle(b.args[i].ty);
                        if !self.t.has_item(v) && self.t.can_unify(*t, v) {
                            self.t.unify(*t, v);
                        } else if let TyK::Opt(x) = *self.t.k(*t) {
                            if self.t.can_unify(x, v) {
                                self.t.unify(x, v);
                            }
                        }
                    }
                }
            }
            let ci = self.class_inst(ty)?;
            let env = self.class_env(owner);
            // un-annotated parameters are allowed when every field is declared: they take the argument's type
            let all_declared = {
                let oi = self.class_inst(owner)?;
                self.class_insts[oi].fields.iter().all(|f| f.declared)
            };
            let template = m.params.iter().skip(1).any(|p| p.ty.is_none() && (p.default.is_none() || all_declared));
            let ps = if template && all_declared { b.tys.clone() } else {
                // every construction passes the same types
                let ps = self.init_params(&m, module, &env, owner)?;
                for (i, t) in ps.iter().enumerate() {
                    if m.params[i + 1].ty.is_none() {
                        let v = b.args[i].clone();
                        if self.t.is_var(*t) && self.t.is_int_lit(v.ty) {
                            self.t.settle(v.ty);
                        }
                        b.args[i] = match self.convert(Some(fx), v, *t)? {
                            Ok(v) => v,
                            Err(v) => {
                                let (oc, oargs) = self.adt(owner).unwrap();
                                let wide = if oargs.is_empty() { self.widest(*t, v.ty)? } else { None };
                                match wide {
                                    // C(1) here and C(2.5) there
                                    Some(w) if self.note_type(widen::Spot::Init(oc, i), w)? => self.stand_in(*t, v.sp)?,
                                    _ => self.coerce(fx, v, *t, &format!("parameter '{}' of {}()", m.params[i + 1].name, def.name))?,
                                }
                            }
                        };
                    }
                }
                ps
            };
            if template && all_declared {
                self.literal_args = self.literals(&m, module, 1, &b.args);
            }
            let inst = self.instantiate(Some(fx), &m, module, Some(owner), None, ps, HashMap::new(), sp)?;
            self.note_par_call(fx, inst, sp);
            // fields declared by subclasses below the one that owns __init__
            let oi = self.class_inst(owner)?;
            let base = self.class_insts[oi].fields.len();
            let rest: Vec<FieldInfo> = self.class_insts[ci].fields[base..].to_vec();
            {
                // defaults exist before __init__ runs, which may already call methods of the subclass
                let c = self;
                let mut ds = vec![];
                // (what an __init__ stores before it calls the one above must not be overwritten there)
                for (k, f) in c.class_insts[ci].fields[..base].to_vec().iter().enumerate() {
                    if !c.at_birth(f) { continue }
                    let env = c.class_env(ty);
                    let d = c.default_value(fx, f.default.as_ref().unwrap(), f.module, &env, Some(f.ty), "this field")?;
                    ds.push((k as u32, d));
                }
                for (k, f) in rest.iter().enumerate() {
                    if f.late && f.default.is_none() {
                        continue; // set later, if at all
                    }
                    let Some(d) = &f.default else {
                        return Err(Error::new(sp, format!("field '{}' has no value: '{}' inherits an __init__ that does not set it", f.name, c.t.show(ty)))
                            .hint("give the field a default, or write an __init__").note("declared here", f.span));
                    };
                    let env = c.class_env(ty);
                    let d = c.default_value(fx, d, f.module, &env, Some(f.ty), "this field")?;
                    ds.push(((base + k) as u32, d));
                }
                return Ok(c.wrap_pre(b.pre, te(TX::New(Some(inst), b.args, ds), ty, sp)));
            }
        }
        // Generated constructor: one parameter per field.
        let ci = self.class_inst(ty)?;
        let fields = self.class_insts[ci].fields.clone();
        let (pre, vals) = self.field_values(fx, ty, &def.name, &fields, &env, args, def.span, sp)?;
        let ty = self.t.settle(ty);
        self.class_inst(ty)?;
        let v = self.after_init(fx, te(TX::New(None, vals, vec![]), ty, sp), sp)?;
        Ok(self.wrap_pre(pre, v))
    }

    #[allow(clippy::too_many_arguments)]
    fn field_values(&mut self, fx: &mut Fx, owner: Ty, name: &str, fields: &[FieldInfo], env: &HashMap<String, Ty>, args: Vec<CallArg>, def_sp: Span, sp: Span) -> Res<(Vec<TS>, Vec<TE>)> {
        // Field types are already resolved: pass them through reserved type names.
        let mut env2 = env.clone();
        let mut params = vec![];
        for (i, f) in fields.iter().enumerate() {
            if (f.ty == PTR && f.default.is_none()) || !f.opts.init || (f.late && f.default.is_none()) {
                continue;
            }
            let tn = format!("$f{i}");
            env2.insert(tn.clone(), f.ty);
            let ty = if f.fixed { Some(TypeExpr { kind: TK::Name(tn, vec![]), span: f.span }) } else { None };
            params.push(Param { name: f.name.clone(), ty, default: f.default.clone(), star: false, only: if f.opts.by_name { 2 } else { 0 }, span: f.span });
        }
        let module = fields.first().map(|f| f.module).unwrap_or(fx.module);
        let modules = fields.iter().filter(|f| f.module != module).map(|f| (f.name.clone(), f.module)).collect();
        let t = Target { name: name.to_string(), params, tparams: vec![], module, env: env2, span: def_sp, ready: HashMap::new(), modules };
        let b = self.bind_args(fx, &t, None, args, None, sp)?;
        let mut it = b.args.into_iter();
        let mut vals = vec![];
        for (i, f) in fields.iter().enumerate() {
            vals.push(if f.ty == PTR && f.default.is_none() {
                te(TX::Op("nullptr", vec![]), PTR, sp)
            } else if f.late && f.default.is_none() {
                te(TX::Op("unset", vec![]), f.ty, sp) // set later, if at all
            } else if !f.opts.init {
                match &f.default {
                    Some(d) => self.default_value(fx, d, f.module, env, Some(f.ty), &format!("field '{}'", f.name))?,
                    None => {
                        // __post_init__ stores it
                        let ci = self.class_inst(owner)?;
                        self.mark_late(ci, i, f.span)?;
                        te(TX::Op("zero", vec![]), f.ty, sp)
                    }
                }
            } else {
                let v = it.next().unwrap();
                if f.fixed { v } else {
                    let me = te(TX::None, owner, sp);
                    let place = te(TX::Field(bx(me), i as u32, false), f.ty, sp);
                    match self.convert(Some(fx), v, f.ty)? {
                        Ok(v) => v,
                        Err(v) if self.widen_place(fx, &place, None, v.ty)? => self.stand_in(f.ty, sp)?,
                        Err(v) => self.coerce(fx, v, f.ty, &format!("parameter '{}' of {name}()", f.name))?,
                    }
                }
            });
        }
        Ok((b.pre, vals))
    }

    pub fn super_call(&mut self, fx: &mut Fx, name: &str, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        let Some(st) = fx.self_ty else { return err(sp, "super() works only inside a method") };
        if let Some(cls) = attrs::cls_name(&self.insts[fx.inst as usize].def).map(|n| fx.tparams[n]) {
            // a class method: the same class, the version of the parent
            let ci = self.class_inst(st)?;
            if let Some(p) = self.class_insts[ci].parent {
                if let Some(m) = self.find_method(p, name)?.filter(|m| m.def.has_decorator("staticmethod")) {
                    return self.static_call(fx, &m, cls, ast_args(args), want, sp);
                }
            }
            return err(sp, format!("the parent class has no class method '{name}'"));
        }
        if !fx.names.contains_key("self") && fx.names.get("self") != Some(&0) && fx.locals.is_empty() {
            return err(sp, "super() needs a method with 'self'");
        }
        let ci = self.class_inst(st)?;
        let me = te(TX::Local(0), fx.locals[0].ty, sp);
        let Some(p) = self.class_insts[ci].parent else {
            // trait default methods
            for t in self.class_insts[ci].traits.clone() {
                if let Some(m) = self.find_method(t, name)? {
                    if m.def.body.is_some() {
                        return self.direct_method(fx, me, &m, args, want, sp);
                    }
                }
            }
            if name == "__init__" && args.is_empty() {
                return Ok(te(TX::None, UNIT, sp));
            }
            return err(sp, format!("{} has no parent class", self.t.show(st)));
        };
        if name == "__init__" {
            return self.parent_init(fx, me, p, args, want, sp);
        }
        self.escape_self(fx, sp)?;
        match self.find_method(p, name)? {
            Some(m) if m.def.body.is_some() => self.direct_method(fx, me, &m, args, want, sp),
            _ => err(sp, format!("{} has no method '{name}'", self.t.show(p))),
        }
    }

    /// Runs the constructor of class `p` on `me`.
    fn parent_init(&mut self, fx: &mut Fx, me: TE, p: Ty, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        {
            let pi = self.class_inst(p)?;
            let n = self.class_insts[pi].fields.len();
            let r = match self.find_init(p)? {
                Some((owner, def, module)) => {
                    let oi = self.class_inst(owner)?;
                    if self.class_insts[pi].fields[self.class_insts[oi].fields.len()..].iter().any(|f| !f.late) {
                        return Err(Error::new(sp, format!("{} inherits its __init__ and adds fields; give it an __init__ of its own", self.t.show(p))));
                    }
                    self.direct_method(fx, me, &classes::Method { owner, def, module }, args, want, sp)?
                }
                None => {
                    let fields = self.class_insts[pi].fields.clone();
                    let env = self.class_env(p);
                    let (mut pre, vals) = self.field_values(fx, p, &self.t.show(p), &fields, &env, ast_args(args), sp, sp)?;
                    // A class without __init__ has none that stores the values of its body again: they are there since the start of this __init__
                    let (mut data, mut at) = (fx.init_of.is_none() || args.iter().any(|a| a.star), self.adt(p).map(|x| x.0));
                    while let Some(c) = at {
                        data |= self.class_def(c).data.is_some() || self.class_def(c).named;
                        at = self.base_of(c);
                    }
                    let by_place = fields.iter().filter(|f| f.opts.init && !f.opts.by_name && f.ty != PTR && !(f.late && f.default.is_none())).take(args.iter().filter(|a| a.name.is_none()).count());
                    let given: HashSet<&str> = by_place.map(|f| f.name.as_str()).chain(args.iter().filter_map(|a| a.name.as_deref())).collect();
                    let stays = |f: &FieldInfo| !data && f.default.is_some() && !given.contains(f.name.as_str());
                    for (i, (f, v)) in fields.iter().zip(vals).enumerate().filter(|(_, (f, v))| !matches!(v.k, TX::Op("unset", _)) && !stays(f)) {
                        let place = te(TX::Field(bx(me.clone()), i as u32, false), f.ty, sp);
                        pre.push(TS { k: SX::Set(place, v), sp });
                    }
                    te(TX::Block(pre, bx(te(TX::None, UNIT, sp))), UNIT, sp)
                }
            };
            if let Some(own) = fx.init_of {
                let escapes = match self.find_init(p)? {
                    Some((o, ..)) => {
                        let i = self.class_inst(o)?;
                        self.class_insts[i].init_escapes
                    }
                    None => false,
                };
                if escapes {
                    // the parent's constructor may call methods that we override: our fields are not set yet
                    let ci = self.class_inst(own)?;
                    self.class_insts[ci].init_escapes = true;
                    for i in n..self.class_insts[ci].fields.len() {
                        if !fx.flow.assigned.contains(&Var::F(i as u32)) {
                            self.mark_late(ci, i, sp)?;
                        }
                    }
                }
                fx.flow.assigned.extend((0..n as u32).map(Var::F));
            }
            Ok(r)
        }
    }

    fn direct_method(&mut self, fx: &mut Fx, recv: TE, m: &classes::Method, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        let env = self.class_env(m.owner);
        let (def, args, first) = self.spread_def(fx, &m.def, 1, ast_args(args), sp)?;
        let t = Target { name: def.name.clone(), params: def.params[1..].to_vec(), tparams: def.tparams.clone(), module: m.module, env, span: def.span, ready: HashMap::new(), modules: HashMap::new() };
        let mut b = self.bind_args(fx, &t, None, args, def.ret.clone().zip(want), sp)?;
        b.pre.splice(0..0, first);
        if let Some(r) = self.never_entered(&mut b, Some(&recv), sp) {
            return Ok(r);
        }
        self.literal_args = self.literals(&def, m.module, 1, &b.args);
        let inst = self.instantiate(Some(fx), &def, m.module, Some(m.owner), None, b.tys, HashMap::new(), sp)?;
        self.note_par_call(fx, inst, sp);
        let ty = self.insts[inst as usize].ret;
        let mut a = vec![self.upcast(recv, m.owner)];
        a.extend(b.args);
        Ok(self.wrap_pre(b.pre, te(TX::Call(inst, a), ty, sp)))
    }

    // ---------------------------------------------------------------- concurrency

    pub fn spawn(&mut self, fx: &mut Fx, c: &Expr, sp: Span) -> Res<TE> {
        if !matches!(c.kind, EK::Call(..)) {
            return Err(Error::new(sp, "'spawn' needs a function call").hint("write 'task = spawn work(x)'"));
        }
        if fx.par.is_some() {
            return err(sp, "'spawn' is not allowed inside a parallel loop");
        }
        let mut v = self.expr(fx, c, None)?;
        let mut pre = vec![];
        while let TX::Block(b, call) = v.k {
            // what belongs to the arguments is done first, here
            pre.extend(b);
            v = *call;
        }
        let inst = match &v.k {
            TX::Call(i, _) | TX::CallItem(i, _, _) => *i,
            _ => return Err(Error::new(sp, "'spawn' needs a call to a function defined in Cypra").hint("wrap the work in a function")),
        };
        let ty = self.t.mk(TyK::Task(v.ty));
        self.uses_threads = true;
        self.spawned.push((inst, sp));
        Ok(self.wrap_pre(pre, te(TX::Spawn(bx(v)), ty, sp)))
    }

    fn par_store(&mut self, fx: &mut Fx, args: &[Arg], sp: Span) -> Res<TE> {
        let l = self.value(fx, &args[0].value, None)?;
        let i = self.value(fx, &args[1].value, Some(INT))?;
        let t = self.element_of(&l)?;
        let v = self.value(fx, &args[2].value, Some(t))?;
        let v = self.coerce(fx, v, t, "this element")?;
        Ok(te(TX::Op("par.store", vec![l, i, v]), UNIT, sp))
    }
}

/// Does `__init__` assign only these fields?
fn sets_declared_fields(fields: &HashSet<String>, init: &FuncDef) -> bool {
    fn check(body: &[Stmt], me: &str, fields: &HashSet<String>) -> bool {
        body.iter().all(|s| {
            let targets: Vec<&Expr> = match &s.kind {
                SK::Assign(t, _) => t.iter().collect(),
                SK::AugAssign(t, ..) | SK::AnnAssign(t, ..) => vec![t],
                _ => vec![],
            };
            let declared = |e: &Expr| !matches!(&e.kind, EK::Attr(o, n) if matches!(&o.kind, EK::Name(o) if o == me) && !fields.contains(n));
            let mut all = targets.iter().all(|t| if let EK::Tuple(v) = &t.kind { v.iter().all(declared) } else { declared(t) });
            syntax::each_part(s, &mut |_| {}, &mut |b| all &= check(b, me, fields));
            all
        })
    }
    check(init.body.as_deref().unwrap_or(&[]), init.params.first().map_or("self", |p| &p.name), fields)
}
