//! Objects that live in Python (type Py): attributes, calls and operators are looked up at run time. Cypra values convert
//! to Py when they are passed to Python, and a Py converts to the type it is stored in or passed to, with a check at run time.
use super::builtins::arg0;
use super::calls::{te_args, CallArg};
use super::*;

fn text(s: &str, sp: Span) -> TE {
    te(TX::Str(s.to_string()), STR, sp)
}

impl Checker {
    pub fn is_py(&self, t: Ty) -> bool {
        self.t.sh(t) == PY
    }

    pub fn py_op(&mut self, o: &'static str, a: Vec<TE>, ty: Ty, sp: Span) -> TE {
        self.uses_python = true;
        te(TX::Op(o, a), ty, sp)
    }

    pub fn to_py(&mut self, fx: &Fx, e: TE) -> Res<TE> {
        self.coerce(fx, e, PY, "a Python value")
    }

    /// Cypra value to Python object.
    pub fn into_py(&mut self, fx: Option<&Fx>, e: TE) -> Res<Result<TE, TE>> {
        let sp = e.sp;
        if matches!(e.k, TX::None) {
            return Ok(Ok(self.py_op("py.none", vec![], PY, sp)));
        }
        match self.t.k(e.ty).clone() {
            TyK::Py => Ok(Ok(e)),
            TyK::Unit | TyK::Never | TyK::Ptr | TyK::CStr => Ok(Err(e)),
            TyK::Item(i) => {
                let it = &self.items[i as usize];
                if let Some(c) = it.callee.clone() {
                    // a class of the prelude (ValueError) stands for Python's class with that name
                    let c = match c.strip_prefix("$class").and_then(|n| n.parse::<usize>().ok()) {
                        Some(k) if matches!(self.modules[self.prelude].names.get(&self.class_def(k as _).name), Some(Sym::Class(p)) if *p as usize == k) => self.class_def(k as _).name.clone(),
                        _ => c,
                    };
                    // len, str, sorted ... mean Python's own functions there
                    let known = ["len", "str", "int", "float", "bool", "list", "dict", "set", "tuple", "sorted", "sum", "min", "max", "abs", "round", "repr", "print", "ord", "chr", "any", "all"];
                    let error = ["Exception", "SystemExit"].contains(&c.as_str()) || c.ends_with("Error") && c != "PythonError" || c == "StopIteration";
                    if known.contains(&c.as_str()) || ["bytes", "type", "object", "frozenset"].contains(&c.as_str()) || error {
                        return Ok(Ok(self.py_op("py.import", vec![text(&format!("builtins.{c}"), sp)], PY, sp)));
                    }
                    return Err(Error::new(sp, "this cannot be passed to Python").hint("wrap it in a lambda"));
                }
                let (def, module, bound, mut env) = (it.def.clone(), it.module, it.bound, it.tparams.clone());
                if let Some(b) = bound {
                    env.extend(self.class_env(b));
                }
                let mut ps = vec![];
                for p in def.params.iter().skip(bound.is_some() as usize) {
                    if p.star {
                        return Err(Error::new(sp, "a function with '*' parameters cannot be passed to Python").hint("wrap it in a lambda with plain parameters"));
                    }
                    ps.push(match &p.ty {
                        Some(t) => self.resolve_type(t, module, &env)?,
                        None => PY,
                    });
                }
                let r = self.t.var(sp, "result of this function");
                let f = self.t.mk(TyK::Fn(ps, r));
                match self.convert(fx, e, f)? {
                    Ok(e) => self.into_py(fx, e),
                    Err(e) => Ok(Err(e)),
                }
            }
            _ => {
                if self.t.is_int_lit(e.ty) {
                    self.t.unify(e.ty, INT);
                }
                self.need(Need::ToPy, e.ty, sp);
                Ok(Ok(self.py_op("py.from", vec![e], PY, sp)))
            }
        }
    }

    /// A container literal where a Python object is wanted: its parts may have different types, as in Python.
    pub fn py_literal(&mut self, fx: &mut Fx, e: &Expr) -> Res<Option<TE>> {
        // numbers, strings and names of one kind stay together in a typed list, which converts faster
        fn uniform(v: &[&Expr]) -> bool {
            let kind = |x: &Expr| match &x.kind {
                EK::Int(_) => 1,
                EK::Float(_) => 2,
                EK::Str(_) => 3,
                EK::Bool(_) => 4,
                _ => 0,
            };
            v.first().is_some_and(|f| kind(f) > 0 && v.iter().all(|x| kind(x) == kind(f)))
        }
        fn container(x: &Expr) -> bool {
            matches!(x.kind, EK::List(_) | EK::Dict(_) | EK::Set(_) | EK::Tuple(_) | EK::Comp { .. })
        }
        let sp = e.span;
        let r = match &e.kind {
            EK::List(v) | EK::Set(v) | EK::Tuple(v) => {
                if v.iter().any(|x| matches!(x.kind, EK::Star(_))) || uniform(&v.iter().collect::<Vec<_>>()) {
                    return Ok(None);
                }
                let items = v.iter().map(|x| self.py_key_want(fx, x)).collect::<Res<Vec<_>>>()?;
                match e.kind {
                    EK::List(_) => te(TX::List(items), self.t.list(PY), sp),
                    EK::Set(_) => {
                        self.need(Need::Hash, PY, sp);
                        te(TX::Set(items), self.t.mk(TyK::Set(PY)), sp)
                    }
                    _ => {
                        let ty = self.t.mk(TyK::Tuple(vec![PY; items.len()]));
                        te(TX::Tuple(items), ty, sp)
                    }
                }
            }
            EK::Dict(v) => {
                let typed = v.is_empty() || uniform(&v.iter().map(|x| &x.0).collect::<Vec<_>>());
                let mut items = vec![];
                let mut kt = if v.is_empty() { STR } else { PY };
                for (k, x) in v {
                    let k = if typed { self.value(fx, k, None)? } else { self.py_key_want(fx, k)? };
                    if typed {
                        kt = self.t.settle(k.ty);
                    }
                    items.push((k, self.py_key_want(fx, x)?));
                }
                self.need(Need::Hash, kt, sp);
                te(TX::Dict(items), self.t.mk(TyK::Dict(kt, PY)), sp)
            }
            EK::Comp { kind: CompKind::List | CompKind::Gen, elt, clauses, parallel, .. } => {
                // a generator is passed as a list
                let list = mk_expr(EK::Comp { kind: CompKind::List, elt: elt.clone(), val: None, clauses: clauses.clone(), parallel: *parallel }, sp);
                let want = if container(elt) { Some(self.t.list(PY)) } else { None };
                self.expr(fx, &list, want)?
            }
            EK::Comp { kind: CompKind::Dict, val: Some(val), .. } if container(val) => {
                let k = self.t.var(sp, "key of this dict");
                let want = self.t.mk(TyK::Dict(k, PY));
                self.expr(fx, e, Some(want))?
            }
            _ => return Ok(None),
        };
        self.to_py(fx, r).map(Some)
    }

    fn py_key_want(&mut self, fx: &mut Fx, e: &Expr) -> Res<TE> {
        let was = std::mem::replace(&mut self.py_slices, true);
        let v = self.value(fx, e, Some(PY));
        self.py_slices = was;
        let v = v?;
        self.to_py(fx, v)
    }

    /// Python object to a Cypra value of type `to`.
    pub fn from_py(&mut self, e: TE, to: Ty) -> Result<TE, TE> {
        let sp = e.sp;
        match self.t.k(to).clone() {
            TyK::Opt(x) if self.is_py(x) => Ok(te(TX::Some(bx(e)), to, sp)),
            TyK::Adt(..) | TyK::Fn(..) | TyK::Item(_) | TyK::Iter(_) | TyK::Task(_) | TyK::Chan(_) | TyK::File | TyK::Unit | TyK::Never | TyK::Ptr | TyK::CStr => Err(e),
            _ => {
                self.need(Need::FromPy, to, sp);
                Ok(self.py_op("py.to", vec![e], to, sp))
            }
        }
    }

    /// `f(args)` or `f.method(args)` for a Python object.
    pub fn py_call(&mut self, fx: &mut Fx, f: TE, method: Option<&str>, args: Vec<CallArg>, sp: Span) -> Res<TE> {
        if args.iter().any(|a| a.star || a.name.as_deref() == Some("**")) {
            return self.py_apply(fx, f, method, args, sp);
        }
        let mut v = vec![f];
        if let Some(m) = method {
            v.push(text(m, sp));
        }
        v.push(te(TX::Int(args.iter().filter(|a| a.name.is_none()).count() as i128), INT, sp));
        for a in args {
            let x = self.arg_value(fx, a.v, Some(PY))?;
            let x = self.to_py(fx, x)?;
            if let Some(n) = &a.name {
                v.push(text(n, a.sp));
            }
            v.push(x);
        }
        Ok(self.py_op(if method.is_some() { "py.method" } else { "py.call" }, v, PY, sp))
    }

    /// Calls with `*args` or `**kwargs`: the arguments are collected in a list and a dict first.
    fn py_apply(&mut self, fx: &mut Fx, f: TE, method: Option<&str>, args: Vec<CallArg>, sp: Span) -> Res<TE> {
        let f = match method {
            Some(m) => self.py_op("py.attr", vec![f, text(m, sp)], PY, sp),
            None => f,
        };
        let (lt, dt) = (self.t.list(PY), self.t.mk(TyK::Dict(STR, PY)));
        self.need(Need::Hash, STR, sp);
        let mut pre = vec![];
        let keep = |c: &mut Checker, fx: &mut Fx, e: TE, pre: &mut Vec<TS>| {
            let l = c.temp(fx, e.ty, sp);
            let t = c.local(fx, l, sp);
            pre.push(TS { k: SX::Set(t.clone(), e), sp });
            t
        };
        let f = keep(self, fx, f, &mut pre);
        let list = keep(self, fx, te(TX::List(vec![]), lt, sp), &mut pre);
        let dict = keep(self, fx, te(TX::Dict(vec![]), dt, sp), &mut pre);
        for a in args {
            let x = self.arg_value(fx, a.v, Some(PY))?;
            let x = self.to_py(fx, x)?;
            let k = match a.name.as_deref() {
                None if a.star => {
                    let x = self.coerce(fx, x, lt, "the '*' argument")?;
                    SX::Expr(te(TX::Op("list.extend", vec![list.clone(), x]), UNIT, sp))
                }
                None => SX::Expr(te(TX::Op("list.append", vec![list.clone(), x]), UNIT, sp)),
                Some("**") => {
                    let x = self.coerce(fx, x, dt, "the '**' argument")?;
                    SX::Expr(te(TX::Op("dict.update", vec![dict.clone(), x]), UNIT, sp))
                }
                Some(n) => SX::Set(te(TX::Index(bx(dict.clone()), bx(text(n, a.sp))), PY, sp), x),
            };
            pre.push(TS { k, sp });
        }
        let (list, dict) = (self.to_py(fx, list)?, self.to_py(fx, dict)?);
        let r = self.py_op("py.apply", vec![f, list, dict], PY, sp);
        Ok(self.wrap_pre(pre, r))
    }

    pub fn py_key(&mut self, fx: &mut Fx, i: &Expr) -> Res<TE> {
        self.py_key_want(fx, i)
    }

    pub fn py_slice(&mut self, fx: &mut Fx, parts: [Option<&Expr>; 3], sp: Span) -> Res<TE> {
        let mut v = vec![];
        for p in parts {
            v.push(match p {
                Some(p) => self.py_key(fx, p)?,
                None => self.py_op("py.none", vec![], PY, sp),
            });
        }
        Ok(self.py_op("py.slice", v, PY, sp))
    }

    /// The internal functions `$pyimport`, `$slice`, `__py_iter` and `__py_next`.
    pub fn py_builtin(&mut self, fx: &mut Fx, n: &str, args: &[Arg], sp: Span) -> Res<TE> {
        Ok(match n {
            "$pyimport" => {
                let EK::Str(s) = &args[0].value.kind else { unreachable!() };
                self.py_op("py.import", vec![text(s, sp)], PY, sp)
            }
            "__py_error" => {
                // the class or the object that stands for a Cypra exception in Python
                let e = self.value(fx, &args[0].value, None)?;
                let e = self.py_op("py.exception", vec![e], PY, sp);
                if matches!(args[1].value.kind, EK::Int(0)) { self.py_function(fx, "type", vec![e], sp)? } else { e }
            }
            // for an object of a Cypra class; Python objects take the path below
            "$slice" if !self.py_slices => {
                let parts = args.iter().map(|a| self.value(fx, &a.value, None)).collect::<Res<Vec<_>>>()?;
                let float = parts.iter().any(|p| matches!(self.t.k(self.t.sh(p.ty)), TyK::F64 | TyK::F32));
                let c = self.prelude_class(if float { "float_slice" } else { "slice" });
                self.construct(fx, c, None, super::calls::te_args(parts), None, sp)?
            }
            "$slice" => {
                let part = |i: usize| match &args[i].value {
                    Expr { kind: EK::None, .. } => None,
                    e => Some(e),
                };
                self.py_slice(fx, [part(0), part(1), part(2)], sp)?
            }
            _ => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                if n == "__py_iter" {
                    return Ok(self.py_op("py.iter", vec![v], PY, sp));
                }
                let t = self.t.opt(PY);
                self.py_op("py.next", vec![v], t, sp)
            }
        })
    }

    /// A Python built-in function applied to evaluated arguments.
    pub fn py_function(&mut self, fx: &Fx, n: &str, args: Vec<TE>, sp: Span) -> Res<TE> {
        let mut v = vec![text(n, sp)];
        for a in args {
            v.push(self.to_py(fx, a)?);
        }
        Ok(self.py_op("py.builtin", v, PY, sp))
    }

    pub fn py_binary(&mut self, fx: &Fx, op: BinOp, inplace: bool, l: TE, r: TE, sp: Span) -> Res<TE> {
        use BinOp::*;
        let name = match op {
            Add | WAdd => "ADD",
            Sub | WSub => "SUB",
            Mul | WMul => "MUL",
            Div => "DIV",
            FloorDiv => "FLOORDIV",
            Mod => "MOD",
            Pow => "POW",
            MatMul => "MATMUL",
            And => "AND",
            Or => "OR",
            Xor => "XOR",
            Shl => "SHL",
            Shr => "SHR",
            Min | Max => unreachable!("only for reductions"),
        };
        let (l, r) = (self.to_py(fx, l)?, self.to_py(fx, r)?);
        Ok(self.py_op("py.bin", vec![text(name, sp), te(TX::Bool(inplace), BOOL, sp), l, r], PY, sp))
    }

    pub fn py_compare(&mut self, fx: &mut Fx, op: CmpOp, l: TE, r: TE, sp: Span) -> Res<TE> {
        let not = |e: TE| te(TX::Not(bx(e)), BOOL, sp);
        Ok(match op {
            CmpOp::In | CmpOp::NotIn => {
                let l = self.to_py(fx, l)?;
                let e = self.py_op("py.contains", vec![l, r], BOOL, sp);
                if op == CmpOp::In { e } else { not(e) }
            }
            CmpOp::Is | CmpOp::IsNot => {
                let (l, r) = (self.to_py(fx, l)?, self.to_py(fx, r)?);
                let e = self.py_op("py.is", vec![l, r], BOOL, sp);
                if op == CmpOp::Is { e } else { not(e) }
            }
            _ => {
                let name = match op {
                    CmpOp::Eq => "EQ",
                    CmpOp::Ne => "NE",
                    CmpOp::Lt => "LT",
                    CmpOp::Le => "LE",
                    CmpOp::Gt => "GT",
                    _ => "GE",
                };
                let (l, r) = (self.to_py(fx, l)?, self.to_py(fx, r)?);
                self.py_op("py.cmp", vec![text(name, sp), l, r], PY, sp)
            }
        })
    }

    /// `isinstance(x, T)` for a Python object x.
    pub fn py_isinstance(&mut self, fx: &mut Fx, v: TE, x: &Expr, sp: Span) -> Res<TE> {
        if let EK::Name(n) = &x.kind {
            if !fx.names.contains_key(n) && self.lookup(fx.module, n).is_none() {
                let kind = match n.as_str() {
                    "int" => "INT",
                    "float" => "FLOAT",
                    "bool" => "BOOL",
                    "str" => "STR",
                    "bytes" => "BYTES",
                    "list" => "LIST",
                    "tuple" => "TUPLE",
                    "dict" => "DICT",
                    "set" => "SET",
                    _ => return err(x.span, format!("a Python object is never a '{n}'")),
                };
                return Ok(self.py_op("py.isinst", vec![text(kind, sp), v], BOOL, sp));
            }
        }
        if self.class_of(fx, x).is_some() {
            return Ok(te(TX::Block(vec![TS { k: SX::Expr(v), sp }], bx(te(TX::Bool(false), BOOL, sp))), BOOL, sp));
        }
        let t = self.value(fx, x, None)?;
        if !self.is_py(t.ty) {
            return err(x.span, "expected a type");
        }
        Ok(self.py_op("py.isinst_of", vec![v, t], BOOL, sp))
    }

    /// `x.a = v`, `x[k] = v`: the place was checked before.
    pub fn py_store(&mut self, fx: &mut Fx, place: TE, v: TE, sp: Span) -> Res<Vec<TS>> {
        let TX::Op(o, mut a) = place.k else { unreachable!() };
        let v = self.to_py(fx, v)?;
        a.insert(0, v); // evaluated first
        let e = self.py_op(if o == "py.attr" { "py.set_attr" } else { "py.set_index" }, a, UNIT, sp);
        Ok(vec![TS { k: SX::Expr(e), sp }])
    }

    /// `x.a += v`, `x[k] += v` for a Python object x; None when x is something else.
    pub fn py_aug(&mut self, fx: &mut Fx, target: &Expr, op: BinOp, v: &Expr, sp: Span) -> Res<Option<Vec<TS>>> {
        let b = match &target.kind {
            EK::Attr(b, _) if self.module_of(fx, b).is_none() && self.class_of(fx, b).is_none() => b,
            EK::Index(b, _) | EK::Slice(b, ..) => b,
            _ => return Ok(None),
        };
        let bv = self.value(fx, b, None)?;
        if !self.is_py(bv.ty) {
            return Ok(None);
        }
        let mut pre = vec![];
        let base = self.bind(fx, bv, &mut pre)?;
        let base = self.value(fx, &base, None)?;
        let key = match &target.kind {
            EK::Attr(_, n) => text(n, sp),
            EK::Index(_, i) => self.py_key(fx, i)?,
            EK::Slice(_, lo, hi, st) => self.py_slice(fx, [lo.as_deref(), hi.as_deref(), st.as_deref()], sp)?,
            _ => unreachable!(),
        };
        let key = if matches!(key.k, TX::Str(_)) { key } else {
            let k = self.bind(fx, key, &mut pre)?;
            self.value(fx, &k, None)?
        };
        let place = self.py_op(if matches!(target.kind, EK::Attr(..)) { "py.attr" } else { "py.index" }, vec![base, key], PY, sp);
        let r = self.value(fx, v, None)?;
        let new = self.py_binary(fx, op, true, place.clone(), r, sp)?;
        pre.extend(self.py_store(fx, place, new, sp)?);
        Ok(Some(pre))
    }

    /// A Python iterable as the source of a loop.
    pub fn py_elements(&mut self, fx: &mut Fx, v: TE, sp: Span) -> Res<TE> {
        let Some(Sym::Func(f)) = self.modules[self.prelude].names.get("_py_elements").cloned() else { panic!("prelude lacks _py_elements") };
        self.call_def(fx, &f, self.prelude, None, te_args(vec![v]), None, sp)
    }

    /// Names bound to Python objects by the imports of a module: they may be used as (parts of) type names.
    pub fn py_names(stmts: &[Stmt]) -> HashSet<String> {
        fn import(e: &Expr) -> bool {
            match &e.kind {
                EK::Call(f, _) => matches!(&f.kind, EK::Name(n) if n == "$pyimport"),
                EK::Tuple(v) => v.iter().all(import),
                _ => false,
            }
        }
        let mut out = HashSet::new();
        for s in stmts {
            if let SK::Assign(t, v) = &s.kind {
                if import(v) {
                    syntax::bindings(std::slice::from_ref(s), &mut |n| {
                        out.insert(n.to_string());
                    });
                }
                let _ = t;
            }
        }
        out
    }
}
