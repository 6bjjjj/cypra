//! Expressions.
use super::classes::is_const;
use super::maybe::Use;
use super::*;

#[derive(Default, Clone)]
pub struct Cond {
    pub yes: Facts,
    pub no: Facts,
    pub yes_vars: Vec<Var>,
    pub no_vars: Vec<Var>,
}

impl Checker {
    pub fn expr(&mut self, fx: &mut Fx, e: &Expr, want: Option<Ty>) -> Res<TE> {
        match self.expr_inner(fx, e, want) {
            Err(x) if x.infer && fx.learn => {
                let v = self.t.var(e.span, "value");
                Ok(te(TX::Op("nullptr", vec![]), v, e.span))
            }
            r => r,
        }
    }

    fn expr_inner(&mut self, fx: &mut Fx, e: &Expr, want: Option<Ty>) -> Res<TE> {
        let sp = e.span;
        let want = want.filter(|w| !self.t.is_guess(*w)).map(|w| self.t.sh(w));
        // For a wanted optional, literals look at the inner type.
        let inner = want.and_then(|w| match self.t.k(w) {
            TyK::Opt(x) => if self.t.is_guess(*x) { None } else { Some(self.t.sh(*x)) },
            _ => Some(w),
        });
        if inner == Some(PY) {
            if let Some(r) = self.py_literal(fx, e)? {
                return Ok(r);
            }
        }
        Ok(match &e.kind {
            EK::Int(v) => {
                let ty = match inner {
                    Some(w) if matches!(self.t.k(w), TyK::Int(_) | TyK::F64 | TyK::F32) => w,
                    _ => self.t.int_var(sp),
                };
                te(TX::Int(*v as i128), ty, sp)
            }
            EK::Float(v) => te(TX::Float(*v), if inner == Some(F32) { F32 } else { FLOAT }, sp),
            EK::Str(s) => te(TX::Str(s.clone()), STR, sp),
            EK::Bytes(b) => {
                let ty = self.t.list(U8);
                te(TX::Bytes(b.clone()), ty, sp)
            }
            EK::Bool(b) => te(TX::Bool(*b), BOOL, sp),
            EK::None => {
                let ty = match want {
                    Some(w) if matches!(self.t.k(w), TyK::Opt(_) | TyK::Unit) => w,
                    _ => {
                        let v = self.t.var(sp, "optional value");
                        self.t.opt(v)
                    }
                };
                te(TX::None, ty, sp)
            }
            EK::Name(n) => self.name(fx, n, sp, inner)?,
            EK::FStr(parts) => {
                let p = self.fparts(fx, parts)?;
                te(TX::FStr(p), STR, sp)
            }
            EK::List(_) | EK::Dict(_) if self.mixed_literal(fx, e, inner).is_some() => {
                let x = self.mixed_literal(fx, e, inner).unwrap();
                return self.expr(fx, &x, want);
            }
            EK::List(v) => {
                let hint = inner.and_then(|w| if let TyK::List(t) = self.t.k(w) { Some(*t) } else { None });
                if v.iter().any(|x| matches!(x.kind, EK::Star(_))) {
                    return self.spread(fx, v, hint, sp, false);
                }
                // the T of list[T] that nothing decides yet
                let open = hint.filter(|t| self.t.is_var(*t));
                let hint = hint.filter(|_| open.is_none());
                let (items, t) = match self.elements(fx, v.iter().collect(), hint, sp, "element of this empty list") {
                    Err(x) if hint.is_none() && x.msg.starts_with("this element is ") => {
                        if self.sees_json(fx) {
                            let e = if open.is_some() { mk_expr(EK::List(v.iter().map(json_expr).collect()), sp) } else { json_expr(e) };
                            return self.expr(fx, &e, want);
                        }
                        self.want_json(fx);
                        return Err(x);
                    }
                    r => r?,
                };
                let items = if self.t.sh(t) != NEVER { items } else {
                    match self.never_of(items, sp) {
                        Ok(e) => return Ok(e),
                        Err(items) => items,
                    }
                };
                if let Some(o) = open {
                    self.t.unify(o, t);
                }
                let ty = self.t.list(t);
                te(TX::List(items), ty, sp)
            }
            EK::Set(v) => {
                let hint = inner.and_then(|w| if let TyK::Set(t) = self.t.k(w) { Some(*t) } else { None });
                if v.iter().any(|x| matches!(x.kind, EK::Star(_))) {
                    return self.spread(fx, v, hint, sp, true);
                }
                let (items, t) = self.elements(fx, v.iter().collect(), hint, sp, "element")?;
                self.need(Need::Hash, t, sp);
                let ty = self.t.mk(TyK::Set(t));
                te(TX::Set(items), ty, sp)
            }
            EK::Dict(v) => {
                let (hk, hv) = match inner.map(|w| self.t.k(w).clone()) {
                    Some(TyK::Dict(a, b)) => (Some(a), Some(b)),
                    // `{}` where a set is expected
                    Some(TyK::Set(_)) if v.is_empty() => return Ok(te(TX::Set(vec![]), inner.unwrap(), sp)),
                    _ => (None, None),
                };
                if v.iter().any(|(k, _)| matches!(k.kind, EK::Star(_))) {
                    // {**a, "k": v}
                    let me = name_expr(&self.fresh("d"), sp);
                    let mut stmts = vec![];
                    for (i, (k, x)) in v.iter().enumerate() {
                        let kind = match &k.kind {
                            EK::Star(d) if i == 0 => SK::Assign(vec![me.clone()], mk_expr(EK::Call(Box::new(name_expr("!dict", sp)), vec![Arg { name: None, star: false, value: (**d).clone() }]), sp)),
                            EK::Star(d) => SK::Expr(call_method(me.clone(), "update", vec![(**d).clone()])),
                            _ if i == 0 => SK::Assign(vec![me.clone()], mk_expr(EK::Dict(vec![(k.clone(), x.clone())]), sp)),
                            _ => {
                                // the key is evaluated before the value
                                let k = if copies::is_literal(k) { k.clone() } else {
                                    let n = name_expr(&self.fresh("k"), k.span);
                                    stmts.push(Stmt { kind: SK::Assign(vec![n.clone()], k.clone()), span: sp });
                                    n
                                };
                                SK::Assign(vec![mk_expr(EK::Index(Box::new(me.clone()), Box::new(k.clone())), k.span)], x.clone())
                            }
                        };
                        stmts.push(Stmt { kind, span: sp });
                    }
                    let want = inner.filter(|w| matches!(self.t.k(*w), TyK::Dict(..)));
                    return self.block_scoped(fx, &stmts, &me, want, sp, &[]);
                }
                // Evaluate pairwise so that side effects keep their order.
                let (ks, kt) = self.elements(fx, v.iter().map(|x| &x.0).collect(), hk, sp, "key of this empty dict")?;
                let open = hv.filter(|t| self.t.is_var(*t));
                let hv = hv.filter(|_| open.is_none());
                let (vs, vt) = match self.elements(fx, v.iter().map(|x| &x.1).collect(), hv, sp, "value of this empty dict") {
                    Err(x) if hv.is_none() && x.msg.starts_with("this element is ") => {
                        if self.sees_json(fx) {
                            let e = if open.is_some() { mk_expr(EK::Dict(v.iter().map(|(k, x)| (k.clone(), json_expr(x))).collect()), sp) } else { json_expr(e) };
                            return self.expr(fx, &e, want);
                        }
                        self.want_json(fx);
                        return Err(x);
                    }
                    r => r?,
                };
                if self.t.sh(kt) == NEVER || self.t.sh(vt) == NEVER {
                    if let Ok(e) = self.never_of(ks.into_iter().zip(vs).flat_map(|(k, v)| [k, v]).collect(), sp) {
                        return Ok(e);
                    }
                    unreachable!("an element without a type")
                }
                if let Some(o) = open {
                    self.t.unify(o, vt);
                }
                self.need(Need::Hash, kt, sp);
                let ty = self.t.mk(TyK::Dict(kt, vt));
                te(TX::Dict(ks.into_iter().zip(vs).collect()), ty, sp)
            }
            EK::Tuple(v) => {
                let hints: Vec<Option<Ty>> = match inner.map(|w| self.t.k(w).clone()) {
                    Some(TyK::Tuple(h)) if h.len() == v.len() => h.into_iter().map(Some).collect(),
                    _ => vec![None; v.len()],
                };
                if v.iter().any(|x| matches!(x.kind, EK::Star(_))) {
                    return self.star_tuple(fx, v, sp);
                }
                let mut items = vec![];
                for (x, h) in v.iter().zip(hints) {
                    let mut i = self.value(fx, x, h)?;
                    if let Some(h) = h {
                        i = match self.convert(Some(fx), i, h)? {
                            Ok(i) | Err(i) => i,
                        };
                    }
                    items.push(i);
                }
                let items = match self.never_of(items, sp) {
                    Ok(e) => return Ok(e),
                    Err(items) => items,
                };
                let ty = self.t.mk(TyK::Tuple(items.iter().map(|i| i.ty).collect()));
                te(TX::Tuple(items), ty, sp)
            }
            EK::Comp { kind, elt, val, clauses, parallel } => self.comprehension(fx, *kind, elt, val.as_deref(), clauses, *parallel, inner, sp)?,
            EK::Un(op, x) => self.unary(fx, *op, x, want, sp)?,
            EK::Not(_) => self.cond(fx, e)?.0,
            EK::And(..) | EK::Or(..) if want == Some(BOOL) => self.cond(fx, e)?.0,
            EK::And(a, b) | EK::Or(a, b) => self.and_or(fx, a, b, matches!(e.kind, EK::And(..)), want, sp)?.0,
            EK::Bin(op, a, b) => {
                let hint = match (op, want) {
                    // literals adapt to a small or float target
                    (BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::And | BinOp::Or | BinOp::Xor | BinOp::Shl | BinOp::Shr, Some(w))
                        if matches!(self.t.k(w), TyK::Int(k) if *k != IntK::I64) => Some(w),
                    (BinOp::Add | BinOp::Mul, Some(w)) if matches!(self.t.k(w), TyK::List(_)) => Some(w),
                    _ => None,
                };
                if let (BinOp::Mod, EK::Str(f)) = (op, &a.kind) {
                    return self.percent(fx, f, b, sp);
                }
                let l = self.value(fx, a, if matches!(a.kind, EK::Int(_)) { None } else { hint })?;
                if *op == BinOp::Mod && self.t.sh(l.ty) == STR {
                    return self.percent_at_run_time(fx, l, b, sp);
                }
                let r = self.value(fx, b, if matches!(b.kind, EK::Int(_)) { None } else { hint })?;
                self.binary(fx, *op, l, r, sp)?
            }
            EK::Cmp(..) => self.cond_value(fx, e)?.0,
            EK::Cond(c, a, b) => {
                let literal = matches!(c.kind, EK::Bool(_));
                let (test, f) = self.cond(fx, c)?;
                let (pre, c) = decided(c, test);
                let base = fx.flow.clone();
                if let (TX::Bool(k), false) = (&c.k, literal) {
                    // decided by the types of a template: the other branch need not type-check
                    let (facts, vars) = if *k { (&f.yes, &f.yes_vars) } else { (&f.no, &f.no_vars) };
                    self.apply(fx, facts, vars);
                    let r = self.value(fx, if *k { a } else { b }, want)?;
                    return Ok(self.wrap_pre(pre, r));
                }
                // an optional is wanted: a branch other than None is checked for the type inside (see unite)
                let inner = want.and_then(|w| match *self.t.k(w) {
                    TyK::Opt(i) if !self.t.is_var(i) => Some(i),
                    _ => None,
                });
                let for_branch = |e: &Expr| if matches!(e.kind, EK::None) { want } else { inner.or(want) };
                self.apply(fx, &f.yes, &f.yes_vars);
                let x = self.value(fx, a, for_branch(a))?;
                let f1 = std::mem::replace(&mut fx.flow, base);
                self.apply(fx, &f.no, &f.no_vars);
                let y = self.value(fx, b, for_branch(b).or(Some(x.ty)))?;
                let f2 = std::mem::take(&mut fx.flow);
                fx.flow = self.merge_flow(f1, f2);
                fx.flow.dead = false;
                let (x, y) = self.unite(fx, x, y, want, sp, "both branches of this conditional expression")?;
                let ty = x.ty;
                te(TX::Cond(bx(c), bx(x), bx(y)), ty, sp)
            }
            EK::Call(f, args) => self.call(fx, f, args, want, sp)?,
            EK::Attr(b, n) => self.attr(fx, e, b, n, inner)?,
            EK::SafeAttr(b, n) => {
                let b = self.value(fx, b, None)?;
                self.safe(fx, b, sp, &mut |c, fx, v| c.member(fx, v, n, sp))?
            }
            EK::Index(b, i) => self.index(fx, b, i, sp)?,
            EK::Slice(b, lo, hi, step) => {
                let b = self.value(fx, b, None)?;
                if self.is_py(b.ty) {
                    let k = self.py_slice(fx, [lo.as_deref(), hi.as_deref(), step.as_deref()], sp)?;
                    return Ok(self.py_op("py.index", vec![b, k], PY, sp));
                }
                if self.adt(b.ty).is_some() && self.find_method(b.ty, "__getitem__")?.is_some() {
                    let k = slice_object(lo, hi, step, sp);
                    return self.method_call(fx, b, "__getitem__", &[Arg { name: None, star: false, value: k }], None, sp);
                }
                // xs[:k or None]: an optional bound that is None counts as left out
                let mut parts = [None, None, None];
                // which way it goes has to be known: from the start or from the end
                let back = match step.as_deref().map(|e| &e.kind) {
                    None => Some(false),
                    Some(EK::Int(v)) => Some(false).filter(|_| *v != 0),
                    Some(EK::Un(crate::ast::UnOp::Neg, x)) if matches!(x.kind, EK::Int(v) if v != 0) => Some(true),
                    _ => None,
                };
                if let Some(back) = back {
                    for (k, p) in [lo, hi].into_iter().enumerate() {
                        let Some(p) = p else { continue };
                        let v = self.value(fx, p, Some(INT))?;
                        if matches!(self.t.k(v.ty), TyK::Opt(x) if self.t.is_int(*x) || self.t.is_var(*x)) {
                            let whole = self.t.opt(INT);
                            let v = self.coerce(fx, v, whole, "a slice bound")?;
                            let none = te(TX::Int(match (k, back) { (0, false) => 0, (1, true) => i64::MIN as i128, _ => i64::MAX as i128 }), INT, sp);
                            parts[k] = Some(bx(te(TX::Coalesce(bx(v), bx(none)), INT, sp)));
                        }
                    }
                }
                for (k, p) in [lo, hi, step].into_iter().enumerate() {
                    if let (Some(p), None) = (p, &parts[k]) {
                        let v = self.value(fx, p, Some(INT))?;
                        parts[k] = Some(bx(self.coerce(fx, v, INT, "a slice bound")?));
                    }
                }
                match self.t.k(b.ty) {
                    TyK::Str | TyK::List(_) => {
                        let ty = b.ty;
                        te(TX::Slice(bx(b), parts), ty, sp)
                    }
                    TyK::Tuple(items) => {
                        let items = items.clone();
                        let lit = |p: &Option<Box<TE>>| -> Option<Option<i64>> {
                            match p {
                                None => Some(None),
                                Some(e) => const_int(e).map(Some),
                            }
                        };
                        let (Some(lo), Some(hi), None) = (lit(&parts[0]), lit(&parts[1]), &parts[2]) else {
                            return err(sp, "tuple slices need constant bounds");
                        };
                        let n = items.len() as i64;
                        let fix = |v: i64| (if v < 0 { v + n } else { v }).clamp(0, n);
                        let (lo, hi) = (fix(lo.unwrap_or(0)), fix(hi.unwrap_or(n)));
                        self.with_temp(fx, b, |c, _, t| {
                            let v: Vec<TE> = (lo..hi.max(lo)).map(|i| te(TX::TupleGet(bx(t.clone()), i as u32), items[i as usize], sp)).collect();
                            let ty = c.t.mk(TyK::Tuple(v.iter().map(|x| x.ty).collect()));
                            Ok(te(TX::Tuple(v), ty, sp))
                        })?
                    }
                    _ if self.no_length(fx, b.ty) => {
                        let text = format!("'{}' object is not subscriptable", self.python_name(b.ty));
                        let bounds = parts.into_iter().flatten().map(|p| *p);
                        let all = std::iter::once(b).chain(bounds).collect();
                        self.raises(fx, all, "TypeError", text, sp)?
                    }
                    _ => return Err(self.not_supported(&b, "be sliced")),
                }
            }
            EK::Lambda(f) => {
                let i = self.make_item(fx, f, sp)?;
                match inner {
                    Some(w) if matches!(self.t.k(w), TyK::Fn(..)) => match self.convert(Some(fx), i, w)? {
                        Ok(x) => x,
                        Err(x) => return Err(self.fn_mismatch(&x, w)),
                    },
                    _ => i,
                }
            }
            EK::Unwrap(x) => {
                let v = self.value(fx, x, None)?;
                match self.t.k(v.ty) {
                    TyK::Opt(t) => {
                        let t = *t;
                        if let Some(p) = self.path(fx, x) {
                            fx.flow.narrow.insert(p, t);
                        }
                        te(TX::Unwrap(bx(v), true), t, sp)
                    }
                    _ => v, // harmless in templates and after narrowing
                }
            }
            EK::Coalesce(a, b) => {
                let v = self.value(fx, a, None)?;
                let TyK::Opt(t) = *self.t.k(v.ty) else { return Ok(v) };
                let saved = fx.flow.clone();
                let d = self.value(fx, b, Some(t))?;
                fx.flow = saved;
                self.forget_walrus(fx, b, &mut Cond::default());
                match self.convert(Some(fx), d, t)? {
                    Ok(d) => te(TX::Coalesce(bx(v), bx(d)), t, sp),
                    Err(d) if matches!(self.t.k(d.ty), TyK::Opt(_)) => {
                        let ty = v.ty;
                        let d = self.coerce(fx, d, ty, "the default after '??'")?;
                        te(TX::Coalesce(bx(v), bx(d)), ty, sp)
                    }
                    Err(d) => return Err(self.mismatch(&d, t, "the default after '??'")),
                }
            }
            EK::Walrus(n, v) => {
                let v = self.value(fx, v, None)?;
                if self.t.sh(v.ty) == NEVER {
                    self.assign_name(fx, n, None, v.clone(), sp)?; // the name exists
                    return Ok(v);
                }
                let mut ss = self.assign_name(fx, n, None, v, sp)?;
                if let (Some(&l), false) = (fx.names.get(n), n.starts_with(['$', '!'])) {
                    fx.stays.insert(l);
                }
                match ss.pop().map(|s| s.k) {
                    Some(SX::Set(TE { k: TX::Local(l), ty, .. }, v)) if ss.is_empty() => te(TX::Walrus(l, bx(v)), ty, sp),
                    Some(SX::Set(TE { k: TX::Global { id, .. }, ty, .. }, v)) if ss.is_empty() => te(TX::WalrusGlobal(id, bx(v)), ty, sp),
                    _ => return err(sp, "':=' cannot be used here"),
                }
            }
            EK::Spawn(c) => self.spawn(fx, c, sp)?,
            EK::Paren(x) => self.expr(fx, x, want)?,
            EK::Star(_) => return err(sp, "'*' unpacking is not allowed here"),
            EK::Type(_) => return err(sp, "a type is not a value"),
        })
    }

    /// An expression whose value is used: rejects calls that return nothing.
    pub fn value(&mut self, fx: &mut Fx, e: &Expr, want: Option<Ty>) -> Res<TE> {
        let v = self.expr(fx, e, want)?;
        if self.t.sh(v.ty) == UNIT && !matches!(v.k, TX::None) {
            let mut last = &v;
            while let TX::Block(_, r) = &last.k {
                last = r;
            }
            if !matches!(last.k, TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallFn(..)) {
                return err(e.span, "this call does not return a value"); // xs = xs.sort()
            }
            // a function without a result gives None
            let t = self.t.var(e.span, "optional value");
            let ty = self.t.opt(t);
            return Ok(te(TX::Block(vec![TS { k: SX::Expr(v), sp: e.span }], bx(te(TX::None, ty, e.span))), ty, e.span));
        }
        Ok(v)
    }

    pub fn fn_mismatch(&self, x: &TE, w: Ty) -> Error {
        let mut e = Error::new(x.sp, format!("this function does not fit the type {}", self.t.show(w)));
        if let (TyK::Item(i), TyK::Fn(ps, _)) = (self.t.k(x.ty), self.t.k(w)) {
            let it = &self.items[*i as usize];
            let n = it.def.params.len() - it.bound.is_some() as usize;
            if n != ps.len() {
                e = e.hint(format!("it takes {n} parameter(s) but will be called with {}", ps.len()));
            }
        }
        e
    }

    pub fn not_supported(&self, v: &TE, what: &str) -> Error {
        let e = Error::new(v.sp, format!("a value of type {} cannot {what}", self.t.show(v.ty)));
        match self.t.k(v.ty) {
            _ if self.t.is_int(v.ty) => match what {
                "be unpacked" => e.hint("loop over 'enumerate(xs)' to get index and element"),
                _ => e,
            },
            TyK::Opt(_) => e.hint("the value may be None: check it first, or use 'x!'"),
            TyK::Var(_) => self.no_infer(v.ty, v.sp, "this value"),
            TyK::Iter(_) => e.hint("an iterator gives its elements once, one after the other: keep them with list(...)"),
            _ => e,
        }
    }

    /// Element expressions of a list-like literal, converted to one common type.
    /// Is `t` the type json.Value?
    pub fn is_json(&self, t: Ty) -> bool {
        matches!(self.t.k(self.t.sh(t)), TyK::Adt(c, _) if self.class_def(*c).name == "Value" && matches!(self.lookup(0, "$json.Value"), Some(Sym::Class(k)) if k == *c))
    }

    /// A program that works with JSON may write {"name": "x", "sizes": [1, 2], "ok": True}: a dict or list with values of different types
    /// is a json.Value.
    fn mixed_literal(&mut self, fx: &Fx, e: &Expr, want: Option<Ty>) -> Option<Expr> {
        if want.is_some_and(|w| self.is_json(w)) {
            return Some(json_expr(e));
        }
        if want.is_some_and(|w| !self.t.is_var(w)) || !is_mixed(e) {
            return None;
        }
        if !self.sees_json(fx) {
            self.want_json(fx);
            return None;
        }
        Some(json_expr(e))
    }
    fn sees_json(&self, fx: &Fx) -> bool {
        self.modules[fx.module].names.values().any(|s| match s {
            Sym::Module(m) | Sym::Import(m, _) => self.modules[*m].is_std && matches!(self.modules[*m].name.as_str(), "json" | "requests"),
            _ => false,
        })
    }

    fn elements(&mut self, fx: &mut Fx, v: Vec<&Expr>, hint: Option<Ty>, sp: Span, what: &'static str) -> Res<(Vec<TE>, Ty)> {
        // (nobody expects anything here because of a guess)
        let hint = hint.filter(|t| !self.t.is_guess(*t));
        let mut ty = hint;
        let mut out = vec![];
        for x in v {
            let i = self.value(fx, x, ty)?;
            ty = Some(match ty {
                None => i.ty,
                Some(t) => {
                    let widened = if hint.is_none() && matches!(self.t.k(t), TyK::Opt(_)) { None } else { Some(()) };
                    let _ = widened;
                    if self.t.can_unify(i.ty, t) {
                        self.t.unify(i.ty, t);
                        t
                    } else if hint.is_some() && !self.t.is_var(t) {
                        t
                    } else {
                        match self.join(t, i.ty)? {
                            Some(j) => j,
                            None if matches!(self.t.k(t), TyK::Item(_)) && matches!(self.t.k(i.ty), TyK::Item(_)) => {
                                return Err(Error::new(i.sp, "functions in a list or dict need a common type")
                                    .hint("annotate the variable, for example 'ops: dict[str, fn(int, int) -> int] = {...}'"))
                            }
                            None => {
                                return Err(Error::new(i.sp, format!("this element is {} but earlier ones are {}", self.t.show(i.ty), self.t.show(t)))
                                    .hint("all elements need one type; use a tuple, or an enum for mixed values"))
                            }
                        }
                    }
                }
            });
            out.push(i);
        }
        let ty = match ty {
            Some(t) => t,
            None => self.t.var(sp, what),
        };
        let mut conv = vec![];
        for i in out {
            conv.push(match self.convert(Some(fx), i, ty)? {
                Ok(i) => i,
                Err(i) if hint.is_some() && self.is_int_for_byte(ty, &i) => self.int_as_byte(fx, i)?, // data += [n, n + 1]
                Err(i) => self.coerce(fx, i, ty, "this element")?,
            });
        }
        Ok((conv, ty))
    }

    /// `(a, *xs, b)`: a plain tuple when the sizes of all parts are known.
    fn star_tuple(&mut self, fx: &mut Fx, v: &[Expr], sp: Span) -> Res<TE> {
        let mut pre = vec![];
        let names = fx.names.clone();
        let (mut items, mut known) = (vec![], true);
        for x in v {
            let EK::Star(y) = &x.kind else {
                let i = self.value(fx, x, None)?;
                items.push(self.bind(fx, i, &mut pre)?);
                continue;
            };
            let i = self.value(fx, y, None)?;
            let i = self.as_tuple(fx, i)?;
            let ty = i.ty;
            let me = self.bind(fx, i, &mut pre)?;
            match self.t.k(ty) {
                TyK::Tuple(t) => items.extend((0..t.len()).map(|k| mk_expr(EK::Index(Box::new(me.clone()), Box::new(mk_expr(EK::Int(k as u64), sp))), sp))),
                _ => {
                    known = false;
                    items.push(mk_expr(EK::Star(Box::new(me)), sp));
                }
            }
        }
        let r = if known { self.expr(fx, &mk_expr(EK::Tuple(items), sp), None)? } else {
            let l = self.expr(fx, &mk_expr(EK::List(items), sp), None)?;
            self.new_vartuple(l)?
        };
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    /// `[a, *xs, b]`
    fn spread(&mut self, fx: &mut Fx, v: &[Expr], hint: Option<Ty>, sp: Span, set: bool) -> Res<TE> {
        let n = self.fresh("s");
        let mut stmts = vec![];
        let init = mk_expr(if set { EK::Set(vec![]) } else { EK::List(vec![]) }, sp);
        let me = name_expr(&n, sp);
        stmts.push(Stmt { kind: SK::Assign(vec![me.clone()], init), span: sp });
        for x in v {
            let (m, a) = match &x.kind {
                EK::Star(y) if set => ("update", (**y).clone()),
                EK::Star(y) => ("extend", (**y).clone()),
                _ if set => ("add", x.clone()),
                _ => ("append", x.clone()),
            };
            stmts.push(Stmt { kind: SK::Expr(call_method(me.clone(), m, vec![a])), span: x.span });
        }
        let want = hint.map(|h| if set { self.t.mk(TyK::Set(h)) } else { self.t.list(h) });
        self.block_expr(fx, &stmts, &me, want, sp)
    }

    /// Checks synthesised statements followed by a result expression, in a private scope.
    pub fn block_expr(&mut self, fx: &mut Fx, stmts: &[Stmt], result: &Expr, first_want: Option<Ty>, sp: Span) -> Res<TE> {
        let names = fx.names.clone();
        let mut out = vec![];
        for (i, s) in stmts.iter().enumerate() {
            if let (0, Some(w), SK::Assign(t, v)) = (i, first_want, &s.kind) {
                // type the accumulator from the context
                let v = self.value(fx, v, Some(w))?;
                let v = match self.convert(Some(fx), v, w)? { Ok(v) | Err(v) => v };
                let EK::Name(n) = &t[0].kind else { unreachable!() };
                out.extend(self.assign_local(fx, n, None, v, sp)?);
                continue;
            }
            self.stmt(fx, s, &mut out)?;
        }
        fx.static_dead = false;
        let r = self.expr(fx, result, first_want)?;
        fx.leave_names(names);
        let ty = r.ty;
        Ok(te(TX::Block(out, bx(r)), ty, sp))
    }

    /// Evaluates `v` once, then builds an expression that may mention it several times.
    pub fn with_temp(&mut self, fx: &mut Fx, v: TE, f: impl FnOnce(&mut Checker, &mut Fx, TE) -> Res<TE>) -> Res<TE> {
        if self.settled(fx, &v) {
            return f(self, fx, v);
        }
        let sp = v.sp;
        let l = self.temp(fx, v.ty, sp);
        let t = self.local(fx, l, sp);
        let v = if self.t.sh(t.ty) == self.t.sh(v.ty) { v } else { self.coerce(fx, v, t.ty, "this value")? }; // (the variable was widened, see widen_source)
        let set = TS { k: SX::Set(t.clone(), v), sp };
        let r = f(self, fx, t)?;
        let ty = r.ty;
        Ok(te(TX::Block(vec![set], bx(r)), ty, sp))
    }

    /// `x?.f`: applies `f` to the value when there is one.
    pub fn safe(&mut self, fx: &mut Fx, b: TE, sp: Span, f: &mut dyn FnMut(&mut Checker, &mut Fx, TE) -> Res<TE>) -> Res<TE> {
        let TyK::Opt(t) = *self.t.k(b.ty) else { return f(self, fx, b) };
        self.with_temp(fx, b, |c, fx, v| {
            let inner = te(TX::Unwrap(bx(v.clone()), false), t, sp);
            let before = fx.flow.clone();
            let r = f(c, fx, inner)?;
            fx.flow = Flow::merge(before, std::mem::take(&mut fx.flow)); // the arguments run only when there is an object
            if c.t.sh(r.ty) == UNIT {
                let call = TS { k: SX::Expr(r), sp };
                let test = te(TX::Not(bx(te(TX::IsNone(bx(v)), BOOL, sp))), BOOL, sp);
                return Ok(te(TX::Block(vec![TS { k: SX::If(test, vec![call], vec![]), sp }], bx(te(TX::None, UNIT, sp))), UNIT, sp));
            }
            let ty = c.t.opt(r.ty);
            let some = if c.t.sh(r.ty) == ty { r } else { te(TX::Some(bx(r)), ty, sp) };
            Ok(te(TX::Cond(bx(te(TX::IsNone(bx(v)), BOOL, sp)), bx(te(TX::None, ty, sp)), bx(some)), ty, sp))
        })
    }

    fn unite(&mut self, fx: &Fx, x: TE, y: TE, want: Option<Ty>, sp: Span, what: &str) -> Res<(TE, TE)> {
        if let Some(w) = want {
            // An optional is wanted, but neither branch is None: the value is not optional, so that `s = s if s else "x"`
            // leaves `s` known to hold a value.
            if let TyK::Opt(inner) = *self.t.k(w) {
                let opt = |c: &Self, t: Ty| matches!(c.t.k(t), TyK::Opt(_) | TyK::Unit);
                if !opt(self, x.ty) && !opt(self, y.ty) && !(self.t.is_var(x.ty) && self.t.is_var(y.ty)) {
                    if let (Ok(a), Ok(b)) = (self.convert(Some(fx), x.clone(), inner)?, self.convert(Some(fx), y.clone(), inner)?) {
                        return Ok((a, b));
                    }
                }
            }
            if !self.t.is_var(w) {
                let x = self.convert(Some(fx), x, w)?;
                let y = self.convert(Some(fx), y, w)?;
                match (x, y) {
                    (Ok(x), Ok(y)) => return Ok((x, y)),
                    (x, y) => {
                        let (x, y) = (x.unwrap_or_else(|e| e), y.unwrap_or_else(|e| e));
                        return self.unite(fx, x, y, None, sp, what);
                    }
                }
            }
        }
        match self.join(x.ty, y.ty)? {
            Some(j) => Ok((self.coerce_use(fx, x, j, "this branch")?, self.coerce_use(fx, y, j, "this branch")?)),
            None => err(sp, format!("{what} must have the same type, not {} and {}", self.t.show(x.ty), self.t.show(y.ty))),
        }
    }

    fn fparts(&mut self, fx: &mut Fx, parts: &[FPart]) -> Res<Vec<FP>> {
        let mut out = vec![];
        for p in parts {
            out.push(match p {
                FPart::Lit(s) => FP::Lit(s.clone()),
                FPart::Expr { e, conv, spec } => {
                    let text;
                    let e = match &e.kind {
                        _ if *conv == b'a' => {
                            text = text_of(e, "!ascii");
                            &text
                        }
                        // {x if ok else ""}: only the texts are needed, so the types may differ
                        EK::Cond(..) if spec.is_empty() => {
                            text = text_of(e, if *conv == b'r' { "!repr" } else { "!str" });
                            &text
                        }
                        _ => e,
                    };
                    let logic = if spec.is_empty() { self.logic_text(fx, e, if *conv == b'r' { "!repr" } else { "!str" })? } else { None };
                    if let Some(v) = logic {
                        out.push(FP::Val(v, false, None));
                        continue;
                    }
                    let v = self.value(fx, e, None)?;
                    // some class of the object, or a class below the type, has a format of its own
                    let own = match *self.t.k(v.ty) {
                        TyK::Opt(x) => spec.is_empty() && (self.only_below(x, "__format__") || self.adt(x).is_some() && self.find_method(x, "__format__")?.is_some()),
                        _ => self.only_below(v.ty, "__format__"),
                    };
                    if own && *conv == 0 {
                        let s = self.fparts(fx, spec)?;
                        let r = self.formatted(fx, v, te(TX::FStr(s), STR, e.span), e.span)?;
                        out.push(FP::Val(r, false, None));
                        continue;
                    }
                    if self.adt(v.ty).is_some() && *conv == 0 && self.find_method(v.ty, "__format__")?.is_some() {
                        let s = self.fparts(fx, spec)?;
                        let s = te(TX::FStr(s), STR, e.span);
                        let r = self.method_call_te(fx, v, "__format__", vec![s], e.span)?;
                        let r = self.coerce(fx, r, STR, "the result of __format__")?;
                        out.push(FP::Val(r, false, None));
                        continue;
                    }
                    // format(x, "") is str(x)
                    let nothing = spec.iter().all(|p| matches!(p, FPart::Lit(s) if s.is_empty()));
                    let spec: &[FPart] = if nothing { &[] } else { spec };
                    if self.t.sh(v.ty) == BOOL && *conv == 0 && spec.iter().any(|p| matches!(p, FPart::Expr { .. })) && !spec.iter().any(|p| matches!(p, FPart::Lit(s) if !s.is_empty())) {
                        let s = self.fparts(fx, spec)?;
                        let s = te(TX::FStr(s), STR, e.span);
                        let Some(Sym::Func(d)) = self.modules[self.prelude].names.get("_format_bool").cloned() else { unreachable!() };
                        let r = self.call_def(fx, &d, self.prelude, None, super::calls::te_args(vec![v, s]), None, e.span)?;
                        out.push(FP::Val(r, false, None));
                        continue;
                    }
                    let below = if *conv == 0 { self.formats_below(v.ty) } else { vec![] };
                    if *conv == 0 && (!below.is_empty() || !spec.is_empty() && self.no_format(v.ty)) {
                        // object.__format__: TypeError, unless the specification turns out to be empty. A subclass may have one of its own.
                        let s = self.fparts(fx, spec)?;
                        let s = te(TX::FStr(s), STR, e.span);
                        let Some(Sym::Func(d)) = self.modules[self.prelude].names.get("_format_object").cloned() else { unreachable!() };
                        let sp = e.span;
                        let r = self.with_temp(fx, v, |c, fx, v| c.with_temp(fx, s, |c, fx, s| {
                            let mut r = c.call_def(fx, &d, c.prelude, None, super::calls::te_args(vec![v.clone(), s.clone()]), None, sp)?;
                            for sub in below {
                                c.class_inst(sub)?;
                                let own = te(TX::Cast(bx(v.clone()), false), sub, sp);
                                let own = c.method_call_te(fx, own, "__format__", vec![s.clone()], sp)?;
                                let own = c.coerce(fx, own, STR, "the result of __format__")?;
                                r = te(TX::Cond(bx(te(TX::IsInst(bx(v.clone()), sub), BOOL, sp)), bx(own), bx(r)), STR, sp);
                            }
                            Ok(r)
                        }))?;
                        out.push(FP::Val(r, false, None));
                        continue;
                    }
                    // as in Python, a bool with a format spec is formatted as a number
                    let v = if !spec.is_empty() && *conv == 0 { self.bool_to_int(v) } else { v };
                    self.need(Need::Show, v.ty, e.span);
                    let spec = if spec.is_empty() {
                        None
                    } else {
                        let ok = self.t.is_num(v.ty) || matches!(self.t.k(v.ty), TyK::Str | TyK::Bool | TyK::Var(_) | TyK::Py) || *conv != 0;
                        let s = self.fparts(fx, spec)?;
                        let v = v.clone();
                        if matches!(self.t.k(v.ty), TyK::Opt(_)) && *conv == 0 {
                            return Err(Error::new(e.span, format!("a format spec cannot be applied to {}: it may be None", self.t.show(v.ty)))
                                .hint("check 'if x is not None:' first, or write {x!:...} or {x ?? default:...}"));
                        }
                        if !ok && !matches!(self.t.k(v.ty), TyK::Adt(..)) {
                            return Err(Error::new(e.span, format!("a format spec cannot be applied to {}", self.t.show(v.ty)))
                                .hint("convert it first with {str(x):...}"));
                        }
                        Some(bx(te(TX::FStr(s), STR, e.span)))
                    };
                    FP::Val(v, *conv == b'r', spec)
                }
            });
        }
        Ok(out)
    }

    /// The text of an object whose class decides how it is formatted, or of None
    fn formatted(&mut self, fx: &mut Fx, v: TE, spec: TE, sp: Span) -> Res<TE> {
        let TyK::Opt(x) = *self.t.k(v.ty) else {
            // (only the class of an object can be another one than its type says)
            let r = if self.object(v.ty).is_some() { self.send(fx, v, "$format", vec![spec], sp)? } else { self.method_call_te(fx, v, "__format__", vec![spec], sp)? };
            return self.coerce(fx, r, STR, "the result of __format__");
        };
        self.with_temp(fx, v, |c, fx, v| {
            let none = te(TX::IsNone(bx(v.clone())), BOOL, sp);
            let some = c.formatted(fx, te(TX::Unwrap(bx(v), false), x, sp), spec, sp)?;
            Ok(te(TX::Cond(bx(none), bx(te(TX::Str("None".into()), STR, sp)), bx(some)), STR, sp))
        })
    }

    /// Is this a class of the program, or a tuple, without a __format__ of its own? A struct of Cypra has no model in Python, and is padded as its text.
    fn no_format(&self, t: Ty) -> bool {
        let Some((c, _)) = self.adt(t) else { return false };
        let d = self.class_def(c);
        let own = !self.modules[self.classes[c as usize].module].is_std;
        self.is_vartuple(t).is_some() || own && match d.kind {
            ClassKind::Class | ClassKind::Trait => true,
            ClassKind::Struct => d.named || d.data.is_some(),
            ClassKind::Enum => false,
        }
    }

    /// The subclasses that have a __format__ although this class has none, the ones further down behind the ones above them
    fn formats_below(&mut self, t: Ty) -> Vec<Ty> {
        let Some((c, _)) = self.adt(t).filter(|(c, a)| a.is_empty() && self.class_def(*c).kind == ClassKind::Class) else { return vec![] };
        let has = |k: u32| self.class_def(k).methods.iter().any(|m| m.name == "__format__");
        let mut v: Vec<u32> = (0..self.classes.len() as u32).filter(|k| *k != c && has(*k) && self.class_def(*k).tparams.is_empty() && self.derives(*k, c)).collect();
        v.sort_by_key(|k| (0..200).scan(Some(*k), |s, _| { *s = s.and_then(|x| self.base_of(x)); *s }).count());
        v.into_iter().map(|k| self.t.mk(TyK::Adt(k, vec![]))).collect()
    }

    pub fn need(&mut self, n: Need, t: Ty, sp: Span) {
        self.needs.push((n, t, sp, self.checking.last().copied()));
    }

    // ---------------------------------------------------------------- names

    pub fn name(&mut self, fx: &mut Fx, n: &str, sp: Span, want: Option<Ty>) -> Res<TE> {
        if let Some(&l) = fx.names.get(n) {
            let info = fx.locals[l as usize].clone();
            if !fx.flow.assigned.contains(&Var::L(l)) && !fx.flow.dead {
                if let Some(r) = self.maybe_assigned(fx, Var::L(l), info.ty, n, sp, want)? {
                    return Ok(r);
                }
                if fx.ended.contains(&Var::L(l)) && fx.par.is_none() && !fx.split.contains(n) {
                    return Ok(self.checked_local(fx, l, sp));
                }
                // a nested function may have set it, or this is one and its variable is a cell: the cell knows
                if fx.unsure.contains(&l) || (matches!(info.store, Store::Cell) && fx.rebound.contains(n)) && fx.par.is_none() {
                    return Ok(self.checked_local(fx, l, sp));
                }
                if let Some(at) = fx.deleted.get(&Var::L(l)) {
                    return Err(Error::new(sp, format!("'{n}' was deleted")).note("by this 'del'", *at));
                }
                // assigned in a loop that ended, or in an earlier round of this one
                let inside = fx.decl_path.get(&l).is_some_and(|d| fx.loops.iter().any(|x| !x.par && d.starts_with(&x.path)));
                if (inside || fx.in_loops.contains(&Var::L(l))) && fx.par.is_none() && !fx.split.contains(n) {
                    return Ok(self.checked_local(fx, l, sp));
                }
                if fx.split.contains(n) {
                    return Err(Error::new(sp, format!("'{n}' holds values of different types on the paths that lead here"))
                        .hint("use different names, or give it one type").note(format!("it is {} since this assignment", self.t.show(info.ty)), info.sp));
                }
                if self.from_python(fx.module) && fx.par.is_none() {
                    return Ok(self.checked_local(fx, l, sp)); // UnboundLocalError when it happens
                }
                return Err(Error::new(sp, format!("'{n}' may be used before it is assigned"))
                    .hint("assign it on every path, for example before the 'if' or loop").note("it is assigned here", info.sp));
            }
            if let Some(p) = &mut fx.par {
                if l < p.base {
                    if p.reductions.iter().any(|(r, _)| *r == l) {
                        return Err(Error::new(sp, format!("'{n}' is being accumulated by this parallel loop and has no value yet inside it")));
                    }
                    if matches!(info.store, Store::Cell | Store::EnvCell(_)) {
                        return Err(Error::new(sp, format!("'{n}' is shared with a closure and cannot be used in a parallel loop")));
                    }
                    p.captures.insert(l);
                }
            }
            if fx.init_of.is_some() && l == 0 {
                self.escape_self(fx, sp)?;
            }
            if let Some(k) = fx.known.get(&l) {
                return Ok(te(k.clone(), info.ty, sp));
            }
            let v = te(TX::Local(l), info.ty, sp);
            let stable = matches!(info.store, Store::Plain | Store::Env(_));
            return Ok(match fx.flow.narrow.get(&format!("L{l}")) {
                Some(&t) => self.narrowed(v, t, !stable),
                None => v,
            });
        }
        if let Some(i) = self.insts[fx.inst as usize].item {
            let it = &self.items[i as usize];
            if it.def.name == n && !it.def.is_lambda && it.bound.is_none() {
                let ty = self.t.mk(TyK::Item(i));
                return Ok(te(TX::SelfItem, ty, sp));
            }
        }
        if let Some(r) = self.later_in_loop(fx, n, sp) {
            return Ok(r);
        }
        if let Some(s) = self.lookup(fx.module, n) {
            if matches!(s, Sym::Global(_)) && fx.bound.contains(n) {
                return Err(Error::new(sp, format!("'{n}' is assigned in this function, so it is a local variable here and has no value yet"))
                    .hint(format!("add 'global {n}' at the start of the function to use the module's variable, or pick another name")));
            }
            return self.sym_value(fx, s, n, sp, want);
        }
        if let (false, false, Some(g)) = (fx.is_module, fx.bound.contains(n), self.later_global(fx.module, n, sp)) {
            return self.sym_value(fx, Sym::Global(g), n, sp, want);
        }
        if n == "__name__" {
            // under 'cypra test' the program itself does not run
            let m = &self.modules[fx.module].name;
            let m = if self.testing && m == "__main__" { "__test__" } else { m };
            return Ok(te(TX::Str(m.to_string()), STR, sp));
        }
        if n == "__file__" {
            // absolute, so that a program finds its files from every folder; see _source_file in the prelude
            let path = |f: u32| std::path::absolute(source_path(f)).unwrap_or_else(|_| source_path(f).into());
            let me = path(sp.file);
            let main = self.modules.iter().find(|m| m.name == "__main__").map(|m| path(m.file));
            let near = main.as_ref().and_then(|m| me.strip_prefix(m.parent()?).ok()).map(|p| p.to_path_buf()).or_else(|| me.file_name().map(|n| n.into())).unwrap_or_default();
            let Some(Sym::Func(f)) = self.modules[self.prelude].names.get("_source_file").cloned() else { panic!("prelude lacks _source_file") };
            let args = [me, near].iter().map(|p| te(TX::Str(p.to_string_lossy().to_string()), STR, sp)).collect();
            return self.call_def(fx, &f, self.prelude, None, super::calls::te_args(args), None, sp);
        }
        if n == "nullptr" {
            return Ok(te(TX::Op("nullptr", vec![]), PTR, sp));
        }
        let n = plain_name(n);
        if builtins::NAMES.contains(&n) {
            return Ok(self.callee_item(n, n, sp));
        }
        Err(self.undefined(fx, n, sp))
    }

    /// A local variable that may not have been assigned: its flag tells at run time.
    fn checked_local(&mut self, fx: &mut Fx, l: LocalId, sp: Span) -> TE {
        fx.locals[l as usize].flag = true;
        let v = te(TX::Local(l), fx.locals[l as usize].ty, sp);
        let ty = v.ty;
        te(TX::Op("local.checked", vec![v]), ty, sp)
    }

    /// `prev` in a loop such as `for x in xs: ... if i > 0: use(prev) ... prev = x`: the variable is declared by a later statement of the loop.
    fn later_in_loop(&mut self, fx: &mut Fx, n: &str, sp: Span) -> Option<TE> {
        let path = fx.loops.last()?.path.clone();
        if fx.par.is_some() || fx.flow.dead || n.starts_with(['$', '!']) {
            return None;
        }
        if fx.is_module {
            if self.lookup(fx.module, n).is_some() || is_builtin(n) || !self.modules[fx.module].bound.contains(n) || fx.globals.contains(&format!("!{n}")) {
                return None;
            }
            let ty = self.t.var(sp, "value");
            let g = self.new_global(fx, n, ty, false, sp);
            if let Some(d) = fx.global_decl.get_mut(&g) {
                d.0 = path;
            }
            fx.in_loops.insert(Var::G(g));
            self.globals[g as usize].needs_flag = true;
            return Some(te(TX::Global { id: g, checked: true }, self.globals[g as usize].ty, sp));
        }
        if !fx.bound.contains(n) || fx.globals.contains(n) {
            return None;
        }
        let ty = self.t.var(sp, "value");
        let l = self.declare(fx, n, ty, sp);
        fx.decl_path.insert(l, path);
        fx.in_loops.insert(Var::L(l));
        fx.stays.insert(l);
        Some(self.checked_local(fx, l, sp))
    }

    /// A variable of the module that gets its value further down or from another function, in a function that is called before: it is there from the beginning, and
    /// whether it has a value is asked when the program runs.
    pub fn later_global(&mut self, m: ModId, n: &str, sp: Span) -> Option<u32> {
        if n.starts_with(['$', '!']) || is_builtin(n) || !self.modules[m].bound.contains(n) || self.modules[m].names.contains_key(n) {
            return None;
        }
        // what an earlier attempt has found out about its type
        let mut known: Vec<widen::Spot> = self.hints.keys().filter(|s| matches!(s, widen::Spot::Global(k, x, _) if *k == m && x == n)).cloned().collect();
        known.sort_by_key(|s| if let widen::Spot::Global(_, _, k) = s { *k } else { 0 });
        let ty = match known.first() {
            Some(s) => self.hint_of(s)?,
            None => self.t.var(sp, "value"),
        };
        let g = self.globals.len() as u32;
        self.globals.push(Global { name: n.to_string(), module: m, ty, span: sp, ready: false, used_in_fn: true, writes: 0, needs_flag: true, fixed: false, nth: 0 });
        self.modules[m].names.insert(n.to_string(), Sym::Global(g));
        Some(g)
    }

    /// A class or builtin as a value; every call goes through the ordinary call rules.
    fn callee_item(&mut self, callee: &str, shown: &str, sp: Span) -> TE {
        let f = FuncDef {
            name: shown.to_string(), tparams: vec![], params: vec![], ret: None, body: None, decorators: vec![], is_gen: false, is_lambda: true, ext: None, span: sp,
        };
        self.items.push(Item { def: Rc::new(f), module: self.prelude, captures: vec![], tparams: HashMap::new(), bound: None, top_level: true, callee: Some(callee.to_string()) });
        self.t.item_names.push(shown.to_string());
        let i = self.items.len() as u32 - 1;
        let ty = self.t.mk(TyK::Item(i));
        te(TX::MakeItem(i, vec![]), ty, sp)
    }

    /// A variable assigned in a `with` block that a Python object may have cut short: checked at run time.
    fn maybe_assigned(&mut self, fx: &mut Fx, var: Var, ty: Ty, n: &str, sp: Span, want: Option<Ty>) -> Res<Option<TE>> {
        let Some(flag) = fx.flow.maybe.get(&var).cloned() else { return Ok(None) };
        if self.adt(ty).is_some_and(|(c, _)| self.class_def(c).kind == ClassKind::Struct) || !fx.names.contains_key(&flag) {
            return Ok(None); // the place of a struct is needed, not its value
        }
        let stmt = |kind: SK| Stmt { kind, span: sp };
        let text = mk_expr(EK::Str(format!("'{n}' has no value: the 'with' block that assigns it was left by an exception")), sp);
        let raise = mk_expr(EK::Call(Box::new(name_expr("!NameError", sp)), vec![Arg { name: None, star: false, value: text }]), sp);
        let mut pre = vec![];
        self.stmt(fx, &stmt(SK::If(name_expr(&flag, sp), vec![stmt(SK::Raise(Some(raise)))], vec![])), &mut pre)?;
        fx.flow.assigned.insert(var);
        let v = self.name(fx, n, sp, want)?;
        Ok(Some(self.wrap_pre(pre, v)))
    }

    /// `map(str, xs)`: wraps a builtin or constructor in a small lambda.
    fn builtin_value(&mut self, fx: &mut Fx, n: &str, arity: usize, sp: Span) -> Res<TE> {
        let params: Vec<Param> = (0..arity).map(|i| Param { name: format!("$a{i}"), ty: None, default: None, star: false, only: 0, span: sp }).collect();
        let args = params.iter().map(|p| Arg { name: None, star: false, value: name_expr(&p.name, sp) }).collect();
        let call = mk_expr(EK::Call(Box::new(name_expr(n, sp)), args), sp);
        let f = FuncDef {
            name: n.to_string(), tparams: vec![], params, ret: None, body: Some(vec![Stmt { kind: SK::Return(Some(call)), span: sp }]),
            decorators: vec![], is_gen: false, is_lambda: true, ext: None, span: sp,
        };
        self.make_item(fx, &Rc::new(f), sp)
    }

    pub fn sym_value(&mut self, fx: &mut Fx, s: Sym, n: &str, sp: Span, want: Option<Ty>) -> Res<TE> {
        match s {
            Sym::Global(g) => {
                let (ty, ready) = (self.globals[g as usize].ty, self.globals[g as usize].ready);
                let same_module = self.globals[g as usize].module == fx.module;
                if fx.is_module && same_module {
                    if !fx.flow.assigned.contains(&Var::G(g)) && !fx.flow.dead {
                        if let Some(r) = self.maybe_assigned(fx, Var::G(g), ty, n, sp, want)? {
                            return Ok(r);
                        }
                        let mut others = false; // a function may have set it
                        syntax::globals_of_functions(&self.modules[fx.module].stmts, &mut |x| others |= x == n);
                        others |= fx.ended.contains(&Var::G(g));
                        if let Some(at) = fx.deleted.get(&Var::G(g)).filter(|_| !others) {
                            return Err(Error::new(sp, format!("'{n}' was deleted")).note("by this 'del'", *at));
                        }
                        let inside = fx.global_decl.get(&g).is_some_and(|d| fx.loops.iter().any(|x| !x.par && d.0.starts_with(&x.path)));
                        if (inside || others || fx.in_loops.contains(&Var::G(g))) && !fx.split.contains(n) {
                            self.globals[g as usize].needs_flag = true;
                            return Ok(te(TX::Global { id: g, checked: true }, ty, sp));
                        }
                        if self.from_python(fx.module) && !fx.split.contains(n) {
                            self.globals[g as usize].needs_flag = true;
                            return Ok(te(TX::Global { id: g, checked: true }, ty, sp));
                        }
                        return Err(Error::new(sp, format!("'{n}' may be used before it is assigned"))
                            .hint("assign it on every path, for example before the 'if' or loop").note("it is assigned here", self.globals[g as usize].span));
                    }
                } else {
                    self.globals[g as usize].used_in_fn = true;
                }
                let gone = !self.modules[self.globals[g as usize].module].gone.is_empty() && self.modules[self.globals[g as usize].module].gone.contains(&self.globals[g as usize].name);
                let checked = !(fx.is_module && same_module) && !ready || gone;
                self.globals[g as usize].needs_flag |= checked;
                let v = te(TX::Global { id: g, checked }, ty, sp);
                Ok(match fx.flow.narrow.get(&format!("G{g}")) {
                    Some(&t) => self.narrowed(v, t, true),
                    None => v,
                })
            }
            Sym::Func(f) => {
                if f.ext.is_some() {
                    // a small function in the module that declares it
                    let params: Vec<Param> = f.params.iter().map(|p| Param { default: None, ..p.clone() }).collect();
                    let args = params.iter().map(|p| Arg { name: None, star: false, value: name_expr(&p.name, sp) }).collect();
                    let call = mk_expr(EK::Call(Box::new(name_expr(&f.name, sp)), args), sp);
                    let def = FuncDef { params, body: Some(vec![Stmt { kind: SK::Return(Some(call)), span: sp }]), ext: None, is_lambda: true, ..(*f).clone() };
                    let module = self.func_module(fx.module, n, &f);
                    self.items.push(Item { def: Rc::new(def), module, captures: vec![], tparams: HashMap::new(), bound: None, top_level: true, callee: None });
                    self.t.item_names.push(n.to_string());
                    let i = self.items.len() as u32 - 1;
                    let ty = self.t.mk(TyK::Item(i));
                    return Ok(te(TX::MakeItem(i, vec![]), ty, sp));
                }
                let module = self.func_module(fx.module, n, &f);
                let i = self.top_item(&f, module);
                let ty = self.t.mk(TyK::Item(i));
                Ok(te(TX::MakeItem(i, vec![]), ty, sp))
            }
            Sym::Class(c) => {
                if want.is_none_or(|w| !matches!(self.t.k(w), TyK::Fn(..))) {
                    return Ok(self.callee_item(&format!("$class{c}"), &self.class_def(c).name.clone(), sp));
                }
                let def = self.class_def(c).clone();
                let arity = match want.map(|w| self.t.k(w).clone()) {
                    Some(TyK::Fn(ps, _)) => ps.len(),
                    _ => match def.methods.iter().find(|m| m.name == "__init__") {
                        Some(m) => m.params.iter().skip(1).filter(|p| p.default.is_none()).count(),
                        None => def.fields.iter().filter(|f| f.default.is_none()).count().max(1),
                    },
                };
                self.builtin_value(fx, n, arity, sp)
            }
            Sym::Module(_) => Err(Error::new(sp, format!("'{n}' is a module, not a value")).hint(format!("use {n}.something"))),
            Sym::Alias(_) => err(sp, format!("'{n}' is a type, not a value")),
            Sym::Import(..) => err(sp, format!("cannot find '{n}'")),
        }
    }

    pub fn func_module(&self, from: ModId, _n: &str, f: &Rc<FuncDef>) -> ModId {
        // Spans know the file, and each module has its own file.
        self.modules.iter().position(|m| m.file == f.span.file).unwrap_or(from)
    }

    pub fn top_item(&mut self, f: &Rc<FuncDef>, module: ModId) -> u32 {
        if let Some(&i) = self.item_map.get(&def_key(f)) {
            return i;
        }
        self.items.push(Item { def: f.clone(), module, captures: vec![], tparams: HashMap::new(), bound: None, top_level: true, callee: None });
        self.t.item_names.push(f.name.clone());
        let i = self.items.len() as u32 - 1;
        self.item_map.insert(def_key(f), i);
        i
    }

    /// Creates the closure item for a nested function or lambda.
    pub fn make_item(&mut self, fx: &mut Fx, f: &Rc<FuncDef>, sp: Span) -> Res<TE> {
        if !fx.is_module && !self.nested.contains_key(&f.span) {
            let d = self.insts[fx.inst as usize].def.clone();
            let outer = self.full_name(&d.name, d.span).0;
            self.nested.insert(f.span, outer);
        }
        let mut free: Vec<String> = syntax::free_names(f).into_iter().collect();
        free.sort();
        let mut captures = vec![];
        let mut vals = vec![];
        for n in free {
            if n == f.name && !f.is_lambda {
                continue;
            }
            let own = self.insts[fx.inst as usize].item.is_some_and(|i| self.items[i as usize].def.name == n && !self.items[i as usize].def.is_lambda);
            let Some(&l) = fx.names.get(&n) else {
                if !own && self.bound_later(fx, &n) {
                    return Err(Error::new(sp, format!("this function uses '{n}', which the enclosing function defines later"))
                        .hint(format!("define '{n}' first; functions that call each other belong at the top level of the module")));
                }
                if own {
                    let v = self.name(fx, &n, sp, None)?;
                    captures.push(Capture::new(n, v.ty, false));
                    vals.push(v);
                }
                continue;
            };
            let cell = matches!(fx.locals[l as usize].store, Store::Cell | Store::EnvCell(_));
            if cell {
                if let Some(p) = &fx.par {
                    if l < p.base {
                        return err(sp, format!("'{n}' is shared with a closure and cannot be used in a parallel loop"));
                    }
                }
                let ty = fx.locals[l as usize].ty;
                // without a value now, or maybe later: whoever reads it asks the cell
                let unsure = !fx.flow.assigned.contains(&Var::L(l)) && !fx.flow.dead || fx.deletes.contains(&n);
                fx.locals[l as usize].flag |= unsure;
                captures.push(Capture { unsure, ..Capture::new(n, ty, true) });
                vals.push(self.local(fx, l, sp));
                fx.captured.insert(l);
            } else {
                if !fx.flow.assigned.contains(&Var::L(l)) && !fx.flow.dead && !fx.is_module && fx.par.is_none() {
                    // it may have no value: the closure looks when it runs
                    fx.overrides.insert((format!("<cell>{n}"), 0), INT);
                    fx.restart = true;
                    return err(sp, "restart");
                }
                if !fx.flow.assigned.contains(&Var::L(l)) && !fx.flow.dead {
                    return Err(Error::new(sp, format!("this function captures '{n}' before it is assigned")).hint("assign it before defining the function"));
                }
                let v = self.name(fx, &n, sp, None)?;
                captures.push(Capture { known: fx.known.get(&l).cloned(), param: self.param_spot(fx, l), ..Capture::new(n, v.ty, false) });
                vals.push(v);
            }
        }
        for p in &f.params {
            if let Some(d) = &p.default {
                // `lambda x, i=i: ...` keeps the value i has now
                let ty = match &p.ty {
                    Some(t) => Some(self.resolve_type(t, fx.module, &fx.tparams.clone())?),
                    None => None,
                };
                if matches!(d.kind, EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bool(_) | EK::None) {
                    continue;
                }
                let v = self.value(fx, d, ty)?;
                let v = match ty {
                    Some(t) => self.coerce(fx, v, t, &format!("the default of '{}'", p.name))?,
                    None => v,
                };
                let t = self.t.settle(v.ty);
                captures.push(Capture::new(format!("$d:{}", p.name), t, false));
                vals.push(v);
            }
        }
        for d in &f.decorators {
            return err(d.1, format!("decorator '@{}' is not supported here", d.0));
        }
        self.items.push(Item {
            def: f.clone(), module: fx.module, captures, tparams: fx.tparams.clone(), bound: None, top_level: false, callee: None,
        });
        self.t.item_names.push(f.name.clone());
        let i = self.items.len() as u32 - 1;
        let ty = self.t.mk(TyK::Item(i));
        Ok(te(TX::MakeItem(i, vals), ty, sp))
    }

    pub fn undefined(&self, fx: &Fx, n: &str, sp: Span) -> Error {
        if n == "spawn" {
            return Error::new(sp, "'spawn' needs the call of a named function").hint("write spawn f(x); define a function for a lambda");
        }
        if let Some((f, _)) = fx.later.iter().find(|w| w.0.name == n) {
            let own = self.insts[fx.inst as usize].item.map(|i| self.items[i as usize].def.name.clone());
            let has = |x: &String| fx.names.get(x).is_some_and(|l| fx.flow.assigned.contains(&Var::L(*l)));
            let mut free: Vec<String> = syntax::free_names(f).into_iter().filter(|x| x != n && fx.bound.contains(x) && own.as_ref() != Some(x) && !has(x)).collect();
            free.sort();
            let what = free.first().cloned().unwrap_or_default();
            return Error::new(sp, format!("'{n}' uses '{what}', which has no value yet here")).note(format!("'{n}' is defined here"), f.span);
        }
        let e = Error::new(sp, format!("'{n}' is not defined"));
        if fx.bound.contains(n) && self.insts[fx.inst as usize].item.is_some() {
            return Error::new(sp, format!("'{n}' is assigned in this function, so it is a local variable here and has no value yet"))
                .hint(format!("to change the variable of the enclosing function, add 'nonlocal {n}' first"));
        }
        if let Some(ty) = fx.self_ty {
            if let Some(ci) = self.class_map.get(&self.t.sh(ty)) {
                if self.class_insts[*ci].fields.iter().any(|f| f.name == n) {
                    return e.hint(format!("write self.{n} to use the field"));
                }
                let (c, _) = self.adt(ty).unwrap();
                if self.class_def(c).methods.iter().any(|m| m.name == n) {
                    return e.hint(format!("write self.{n}(...) to call the method"));
                }
            }
        }
        let std = ["math", "random", "time", "os", "sys", "json", "re", "collections", "itertools", "datetime", "hashlib", "heapq"];
        if std.contains(&n) {
            return e.hint(format!("add 'import {n}' at the top of the file"));
        }
        let hint = match n {
            "true" => Some("use 'True'"),
            "false" => Some("use 'False'"),
            "null" | "nil" | "none" => Some("use 'None'"),
            "this" => Some("use 'self'"),
            "self" => Some("'self' exists only inside methods that declare it as their first parameter"),
            "printf" | "println" | "echo" => Some("use print(...)"),
            "string" => Some("the string type is 'str'"),
            "elseif" => Some("use 'elif'"),
            _ => None,
        };
        if let Some(h) = hint {
            return e.hint(h);
        }
        let mut names: Vec<String> = fx.names.keys().filter(|k| !k.starts_with('$')).cloned().collect();
        names.extend(self.modules[fx.module].names.keys().cloned());
        names.extend(self.modules[self.prelude].names.keys().filter(|k| self.is_public(k)).cloned());
        names.extend(builtins::NAMES.iter().map(|s| s.to_string()));
        match closest(n, &names) {
            Some(c) => e.hint(format!("did you mean '{c}'?")),
            None => e,
        }
    }

    fn narrowed(&mut self, v: TE, t: Ty, check: bool) -> TE {
        let sp = v.sp;
        let from = self.t.sh(v.ty);
        if from == self.t.sh(t) {
            return v;
        }
        match self.t.k(from).clone() {
            TyK::Opt(x) => {
                let u = te(TX::Unwrap(bx(v), check), x, sp);
                self.narrowed(u, t, check)
            }
            TyK::Adt(..) if self.adt(t).is_some() => te(TX::Cast(bx(v), check), t, sp),
            // isinstance(x, str) for a json.Value
            TyK::Adt(..) if self.is_json(from) => self.json_part(v, t).unwrap_or_else(|v| v),
            _ => v,
        }
    }

    // ---------------------------------------------------------------- flow facts

    /// Stable textual key of a variable or attribute chain, for narrowing.
    pub fn path(&self, fx: &Fx, e: &Expr) -> Option<String> {
        match &e.kind {
            EK::Name(n) | EK::Walrus(n, _) => match fx.names.get(n) {
                Some(l) => Some(format!("L{l}")),
                None => match self.lookup(fx.module, n) {
                    Some(Sym::Global(g)) => Some(format!("G{g}")),
                    _ => self.class_of(fx, e).map(|c| format!("C{c}")),
                },
            },
            EK::Attr(b, n) => Some(format!("{}.{n}", self.path(fx, b)?)),
            EK::Unwrap(b) => self.path(fx, b),
            _ => None,
        }
    }

    /// Drops narrowings of variables that `e` may re-assign with ':='.
    pub fn forget_walrus(&mut self, fx: &mut Fx, e: &Expr, facts: &mut Cond) {
        let mut names = vec![];
        syntax::walruses(e, &mut |n| names.push(n.to_string()));
        for n in names {
            if let Some(p) = self.path(fx, &name_expr(&n, e.span)) {
                let hit = |q: &String| *q == p || q.starts_with(&format!("{p}."));
                fx.flow.narrow.retain(|q, _| !hit(q));
                facts.yes.retain(|(q, _)| !hit(q));
                facts.no.retain(|(q, _)| !hit(q));
            }
        }
    }

    pub fn apply(&mut self, fx: &mut Fx, f: &Facts, vars: &[Var]) {
        for (p, t) in f {
            fx.flow.narrow.insert(p.clone(), *t);
        }
        fx.flow.assigned.extend(vars.iter().copied());
    }

    /// Checks a condition: a bool plus what is known when it holds or fails.
    pub fn cond(&mut self, fx: &mut Fx, e: &Expr) -> Res<(TE, Cond)> {
        let (v, c) = match self.cond_value(fx, e) {
            Err(x) if x.infer && fx.learn => (te(TX::Op("nullptr", vec![]), BOOL, e.span), Cond::default()),
            r => r?,
        };
        Ok((if self.t.sh(v.ty) != BOOL { self.truthy(fx, v)? } else { v }, c))
    }
    /// `len(t)` of a tuple, and the number that it is compared with; also the other way round
    fn tuple_len(&mut self, fx: &mut Fx, a: &Expr, b: &Expr) -> Option<(i128, i128)> {
        let (call, number, turned) = if matches!(b.kind, EK::Int(_)) { (a, b, false) } else { (b, a, true) };
        let (EK::Call(f, args), EK::Int(k)) = (&call.kind, &number.kind) else { return None };
        let (EK::Name(n), [x]) = (&f.kind, &args[..]) else { return None };
        if plain_name(n) != "len" || fx.names.contains_key(n) || self.lookup(fx.module, n).is_some() || x.star || x.name.is_some() || !matches!(x.value.kind, EK::Name(_)) {
            return None;
        }
        let v = self.value(fx, &x.value, None).ok()?;
        let TyK::Tuple(t) = self.t.k(v.ty) else { return None };
        let (n, k) = (t.len() as i128, *k as i128);
        Some(if turned { (k, n) } else { (n, k) })
    }
    /// Same, but the comparison of Python objects keeps its value (it may be an array).
    fn cond_value(&mut self, fx: &mut Fx, e: &Expr) -> Res<(TE, Cond)> {
        let sp = e.span;
        match &e.kind {
            EK::Not(x) => {
                let (v, c) = self.cond(fx, x)?;
                let (pre, v) = decided(x, v);
                let v = if let TX::Bool(b) = v.k { self.wrap_pre(pre, te(TX::Bool(!b), BOOL, sp)) } else { te(TX::Not(bx(v)), BOOL, sp) };
                Ok((v, Cond { yes: c.no, no: c.yes, yes_vars: c.no_vars, no_vars: c.yes_vars }))
            }
            EK::And(a, b) | EK::Or(a, b) => {
                let and = matches!(e.kind, EK::And(..));
                let (x, ca) = self.cond(fx, a)?;
                let (pre, x) = decided(a, x);
                if let TX::Bool(k) = x.k {
                    // decided at compile time (e.g. isinstance in a template): the other side may not even type-check
                    let (r, c) = if k == and { self.cond(fx, b)? } else { (x, Cond::default()) };
                    return Ok((self.wrap_pre(pre, r), c));
                }
                let saved = fx.flow.clone();
                if and {
                    self.apply(fx, &ca.yes, &ca.yes_vars);
                } else {
                    self.apply(fx, &ca.no, &ca.no_vars);
                }
                let before = fx.flow.assigned.clone();
                let (y, cb) = self.cond(fx, b)?;
                let new: Vec<Var> = fx.flow.assigned.difference(&before).copied().collect();
                fx.flow = saved;
                let (mut ca, cb) = (ca, cb);
                self.forget_walrus(fx, b, &mut ca);
                let cat = |mut p: Facts, q: Facts| {
                    p.extend(q);
                    p
                };
                let vars = |mut p: Vec<Var>, q: Vec<Var>| {
                    p.extend(q);
                    p.extend(new.iter().copied());
                    p
                };
                Ok(if and {
                    (te(TX::And(bx(x), bx(y)), BOOL, sp), Cond { yes: cat(ca.yes, cb.yes), yes_vars: vars(ca.yes_vars, cb.yes_vars), ..Cond::default() })
                } else {
                    (te(TX::Or(bx(x), bx(y)), BOOL, sp), Cond { no: cat(ca.no, cb.no), no_vars: vars(ca.no_vars, cb.no_vars), ..Cond::default() })
                })
            }
            EK::Cmp(a, rest) if rest.len() == 1 && self.type_test(fx, a, rest[0].0, &rest[0].1, sp).is_some() => {
                let (test, exact) = self.type_test(fx, a, rest[0].0, &rest[0].1, sp).unwrap();
                let Some((x, c)) = exact else { return self.cond_value(fx, &test) };
                let (r, facts) = self.cond_value(fx, &test)?;
                let v = self.value(fx, &x, None)?;
                if self.adt(v.ty).is_none_or(|(k, _)| self.class_def(k).kind != ClassKind::Class) {
                    return Ok((r, facts));
                }
                let name = te(TX::Str(self.class_def(c).name.clone()), STR, sp);
                let same = te(TX::Cmp(CmpOp::Eq, bx(te(TX::Op("typename", vec![v]), STR, sp)), bx(name)), BOOL, sp);
                Ok((te(TX::And(bx(r), bx(same)), BOOL, sp), Cond { yes: facts.yes, yes_vars: facts.yes_vars, ..Cond::default() }))
            }
            // len(t) == 3 of a tuple is known while compiling: the other branch may read an element that this tuple lacks
            EK::Cmp(a, rest) if rest.len() == 1 && self.tuple_len(fx, a, &rest[0].1).is_some() => {
                let (n, k) = self.tuple_len(fx, a, &rest[0].1).unwrap();
                let r = match rest[0].0 {
                    CmpOp::Eq => n == k,
                    CmpOp::Ne => n != k,
                    CmpOp::Lt => n < k,
                    CmpOp::Le => n <= k,
                    CmpOp::Gt => n > k,
                    CmpOp::Ge => n >= k,
                    _ => return err(sp, "numbers cannot be compared like this"),
                };
                Ok((te(TX::Bool(r), BOOL, sp), Cond::default()))
            }
            EK::Cmp(a, rest) if rest.len() == 1 && matches!(rest[0].1.kind, EK::None) && matches!(rest[0].0, CmpOp::Is | CmpOp::IsNot | CmpOp::Eq | CmpOp::Ne) => {
                let v = self.value(fx, a, None)?;
                let is = matches!(rest[0].0, CmpOp::Is | CmpOp::Eq);
                if matches!(v.k, TX::None) {
                    return Ok((te(TX::Bool(is), BOOL, sp), Cond::default()));
                }
                if matches!(rest[0].0, CmpOp::Eq | CmpOp::Ne) {
                    // an object with an __eq__ of its own may be equal to None
                    let inner = match *self.t.k(v.ty) { TyK::Opt(t) => t, _ => v.ty };
                    let fact: Facts = self.path(fx, a).map(|p| vec![(p, inner)]).unwrap_or_default();
                    if let Some(r) = self.equals_none(fx, v.clone(), !is, sp)? {
                        return Ok((r, if is { Cond { no: fact, ..Cond::default() } } else { Cond { yes: fact, ..Cond::default() } }));
                    }
                }
                if let TX::Local(l) = v.k {
                    // `def f(x=None)` called without x: decided at compile time
                    let never_set = !fx.bound.contains(&fx.locals[l as usize].name);
                    // (as long as nothing is known about it: another call may pass a value, and then the program is checked again)
                    let open = matches!(*self.t.k(v.ty), TyK::Opt(t) if self.t.is_var(t));
                    if open && fx.none_params.contains(&l) && fx.locals[l as usize].writes == 0 && (fx.loops.is_empty() || never_set) {
                        self.ask(v.ty, early::Question::Filled, sp);
                        return Ok((te(TX::Bool(is), BOOL, sp), Cond::default()));
                    }
                }
                if self.is_py(v.ty) {
                    let is_op = matches!(rest[0].0, CmpOp::Is | CmpOp::IsNot);
                    if !is_op {
                        let none = self.py_op("py.none", vec![], PY, sp);
                        return Ok((self.py_compare(fx, rest[0].0, v, none, sp)?, Cond::default()));
                    }
                    let r = self.py_op("py.is_none", vec![v], BOOL, sp);
                    return Ok((if is { r } else { te(TX::Not(bx(r)), BOOL, sp) }, Cond::default()));
                }
                if self.is_json(v.ty) {
                    let r = self.method_call_te(fx, v, "is_null", vec![], sp)?;
                    return Ok((if is { r } else { te(TX::Not(bx(r)), BOOL, sp) }, Cond::default()));
                }
                let TyK::Opt(t) = *self.t.k(v.ty) else {
                    // never None: constant, but keep side effects
                    let k = te(TX::Bool(!is), BOOL, sp);
                    let r = if matches!(v.k, TX::Local(_) | TX::Global { .. } | TX::Unwrap(..) | TX::Cast(..) | TX::Int(_) | TX::Str(_) | TX::Bool(_) | TX::Float(_)) { k } else { te(TX::Block(vec![TS { k: SX::Expr(v), sp }], bx(k)), BOOL, sp) };
                    return Ok((r, Cond::default()));
                };
                let fact: Facts = self.path(fx, a).map(|p| vec![(p, t)]).unwrap_or_default();
                // null in a document is None, too: `cfg.get("port") is None`. Only `match` tells the two apart.
                let test = if self.is_json(t) {
                    self.json_none(fx, v, sp)?
                } else {
                    te(TX::IsNone(bx(v)), BOOL, sp)
                };
                Ok(if is {
                    (test, Cond { no: fact, ..Cond::default() })
                } else {
                    (te(TX::Not(bx(test)), BOOL, sp), Cond { yes: fact, ..Cond::default() })
                })
            }
            EK::Cmp(a, rest) => {
                let mut l = self.value(fx, a, None)?;
                let mut stmts: Vec<TS> = vec![];
                let mut acc: Option<TE> = None;
                let mut certain = None; // variables assigned even when the first comparison fails
                let n = rest.len();
                if n > 1 && !self.settled(fx, &l) {
                    l = self.keep_whole(fx, l, &mut stmts, sp);
                }
                for (i, (op, r)) in rest.iter().enumerate() {
                    if let (CmpOp::In | CmpOp::NotIn, true) = (op, matches!(r.kind, EK::Tuple(_)) || self.is_range_call(fx, r)) {
                        let c = self.in_fixed(fx, l.clone(), r, *op == CmpOp::NotIn, sp)?;
                        acc = Some(match acc {
                            None => c,
                            Some(p) => te(TX::And(bx(p), bx(c)), BOOL, sp),
                        });
                        certain.get_or_insert_with(|| fx.flow.assigned.clone());
                        break;
                    }
                    let want = if matches!(op, CmpOp::In | CmpOp::NotIn) || !self.literal_fits(r, l.ty) { None } else { Some(l.ty) };
                    let lazy = if want.is_none() { self.lazy_call(fx, r)? } else { None };
                    let mut r = match lazy {
                        Some((pre, gen)) => {
                            let g = self.value(fx, &gen, None)?;
                            self.wrap_pre(pre, g)
                        }
                        None => self.value(fx, r, want)?,
                    };
                    if i == 0 {
                        certain = Some(fx.flow.assigned.clone());
                    }
                    if i + 1 < n {
                        // `a < b < c` evaluates b once; keep it in a temporary assigned inside the chain
                        r = self.keep_whole(fx, r, &mut stmts, sp);
                    }
                    let c = self.compare(fx, *op, l, r.clone(), sp)?;
                    let c = if n > 1 && self.t.sh(c.ty) != BOOL { self.truthy(fx, c)? } else { c };
                    let ct = c.ty;
                    let c = if stmts.is_empty() { c } else { te(TX::Block(std::mem::take(&mut stmts), bx(c)), ct, sp) };
                    acc = Some(match acc {
                        None => c,
                        Some(p) => te(TX::And(bx(p), bx(c)), BOOL, sp),
                    });
                    l = r;
                }
                if let (true, Some(c)) = (n > 1, certain) {
                    fx.flow.assigned = c;
                }
                Ok((acc.unwrap(), Cond::default()))
            }
            EK::Call(f, args) if matches!(&f.kind, EK::Name(n) if plain_name(n) == "isinstance" && !fx.names.contains_key(n)) && args.len() == 2 => {
                let v = self.value(fx, &args[0].value, None)?;
                let tys: Vec<&Expr> = match &args[1].value.kind {
                    EK::Tuple(v) => v.iter().collect(),
                    _ => vec![&args[1].value],
                };
                let mut acc: Option<TE> = None;
                let mut fact = vec![];
                let single = tys.len() == 1;
                let containers = tys.iter().all(|x| matches!(&x.kind, EK::Name(n) if matches!(n.as_str(), "list" | "dict" | "set" | "tuple")));
                let v0 = v.clone();
                let r = self.with_temp(fx, v, |c, fx, t| {
                    for x in tys {
                        if c.is_py(t.ty) {
                            let one = c.py_isinstance(fx, t.clone(), x, sp)?;
                            acc = Some(match acc.take() {
                                Some(a) => te(TX::Or(bx(a), bx(one)), BOOL, sp),
                                None => one,
                            });
                            continue;
                        }
                        if c.is_json(t.ty) {
                            if let Some((one, ty)) = c.json_isinstance(fx, &t, x, sp)? {
                                if single {
                                    if let Some(p) = c.path(fx, &args[0].value) {
                                        fact.push((p, ty));
                                    }
                                }
                                acc = Some(match acc.take() {
                                    Some(a) => te(TX::Or(bx(a), bx(one)), BOOL, sp),
                                    None => one,
                                });
                                continue;
                            }
                        }
                        // bare container names test the kind of a (statically known) type
                        if let EK::Name(n) = &x.kind {
                            if matches!(n.as_str(), "list" | "dict" | "set" | "tuple") {
                                // (a value that may be None: is there one?)
                                let (opt, core) = match *c.t.k(t.ty) {
                                    TyK::Opt(u) => (true, u),
                                    _ => (false, t.ty),
                                };
                                let k = c.t.k(core).clone();
                                let hit = matches!((n.as_str(), &k), ("list", TyK::List(_)) | ("dict", TyK::Dict(..)) | ("set", TyK::Set(_)) | ("tuple", TyK::Tuple(_)))
                                    || (n == "tuple" && (c.is_vartuple(core).is_some() || c.is_named(core)));
                                if !hit { c.ask(t.ty, early::Question::Container(n.clone()), sp); }
                                let one = if hit && opt { te(TX::Not(bx(te(TX::IsNone(bx(t.clone())), BOOL, sp))), BOOL, sp) } else { te(TX::Bool(hit), BOOL, sp) };
                                if hit && opt && containers {
                                    if let Some(p) = c.path(fx, &args[0].value) {
                                        fact.push((p, core));
                                    }
                                }
                                acc = Some(match (acc.take(), &one.k) {
                                    (None | Some(TE { k: TX::Bool(false), .. }), _) => one,
                                    (Some(a @ TE { k: TX::Bool(true), .. }), _) | (Some(a), TX::Bool(false)) => a,
                                    (Some(a), _) => te(TX::Or(bx(a), bx(one)), BOOL, sp),
                                });
                                continue;
                            }
                        }
                        if let Some(k) = c.class_of(fx, x).filter(|k| !c.class_def(*k).tparams.is_empty()) {
                            // a generic class without type arguments: any of its types
                            let (opt, core) = match *c.t.k(t.ty) {
                                TyK::Opt(u) => (true, u),
                                _ => (false, t.ty),
                            };
                            let mut hit = false;
                            let mut up = c.adt(core).map(|_| core);
                            while let Some(u) = up {
                                hit |= c.adt(u).unwrap().0 == k;
                                let ci = c.class_inst(u)?;
                                up = c.class_insts[ci].parent;
                            }
                            if !hit { c.ask(t.ty, early::Question::Class, sp); }
                            // could the value be an object of a subclass that is generic?
                            let below = !hit && c.adt(core).is_some_and(|(d, _)| c.class_def(k).bases.iter().any(|b| c.lookup_dotted(c.classes[k as usize].module, type_name(b)).is_some_and(|s| matches!(s, Sym::Class(x) if x == d))));
                            if !below {
                                let some = te(TX::Not(bx(te(TX::IsNone(bx(t.clone())), BOOL, sp))), BOOL, sp);
                                let one = if hit && opt { some } else { te(TX::Bool(hit), BOOL, sp) };
                                if hit && opt && single {
                                    if let Some(p) = c.path(fx, &args[0].value) {
                                        fact.push((p, core));
                                    }
                                }
                                acc = Some(match (acc.take(), &one.k) {
                                    (None | Some(TE { k: TX::Bool(false), .. }), _) => one,
                                    (Some(a), TX::Bool(false)) => a,
                                    (Some(a), _) => te(TX::Or(bx(a), bx(one)), BOOL, sp),
                                });
                                continue;
                            }
                        }
                        let ty = match crate::parser::expr_to_type(x) {
                            Some(t) => c.resolve_type(&t, fx.module, &fx.tparams.clone())?,
                            None => return err(x.span, "expected a type"),
                        };
                        let one = c.is_instance(fx.module, t.clone(), ty, sp)?;
                        if single {
                            if let Some(p) = c.path(fx, &args[0].value) {
                                fact.push((p, ty));
                            }
                        }
                        acc = Some(match (acc.take(), &one.k) {
                            (None | Some(TE { k: TX::Bool(false), .. }), _) => one,
                            (Some(a @ TE { k: TX::Bool(true), .. }), _) | (Some(a), TX::Bool(false)) => a,
                            (Some(a), _) => te(TX::Or(bx(a), bx(one)), BOOL, sp),
                        });
                    }
                    Ok(acc.unwrap())
                })?;
                // decided by the types alone: the value need not be read
                let r = match &r.k {
                    TX::Block(_, x) if matches!(x.k, TX::Bool(_)) && reads_only(&v0) => (**x).clone(),
                    _ => r,
                };
                let fact = if self.adt(v0.ty).is_some() || matches!(self.t.k(v0.ty), TyK::Opt(_)) { fact } else { vec![] };
                Ok((r, Cond { yes: fact, ..Cond::default() }))
            }
            // the object may be of a subclass that has the attribute: then the program uses it next
            EK::Call(f, args) if args.len() == 2 && matches!((&f.kind, &args[1].value.kind), (EK::Name(n), EK::Str(_)) if n == "hasattr" && !fx.names.contains_key(n)) => {
                let r = self.value(fx, e, None)?;
                let mut c = Cond::default();
                if let (false, Some(p), EK::Str(n)) = (matches!(r.k, TX::Bool(_)), self.path(fx, &args[0].value), &args[1].value.kind) {
                    c.yes.push((Self::fact_of(&p, n), BOOL));
                }
                Ok((r, c))
            }
            EK::Call(f, args) if matches!(&f.kind, EK::Name(n) if n == "callable" && !fx.names.contains_key(n)) && args.len() == 1 => {
                let r = self.value(fx, e, None)?;
                let mut c = Cond::default();
                if let (TX::CallVirt(..), Some(p)) = (&r.k, self.path(fx, &args[0].value)) {
                    c.yes.push((Self::fact_of(&p, "__call__"), BOOL));
                }
                if let (TX::Not(_), Some(p)) = (&r.k, self.path(fx, &args[0].value)) {
                    let v = self.value(fx, &args[0].value, None)?; // an optional function: there is one
                    if let TyK::Opt(t) = *self.t.k(v.ty) {
                        c.yes.push((p, t));
                    }
                }
                Ok((r, c))
            }
            _ => {
                let v = self.value(fx, e, None)?;
                let mut c = Cond::default();
                if matches!(v.k, TX::None) {
                    return Ok((te(TX::Bool(false), BOOL, sp), c));
                }
                if let TyK::Opt(t) = *self.t.k(v.ty) {
                    if let Some(p) = self.path(fx, e) {
                        c.yes.push((p, t));
                    }
                }
                Ok((self.truthy(fx, v)?, c))
            }
        }
    }

    /// The test in the code of `module`. In a program a bool is an int, as in Python; the library tells the two types apart.
    pub fn is_instance(&mut self, module: ModId, v: TE, ty: Ty, sp: Span) -> Res<TE> {
        if let TyK::Opt(t) = *self.t.k(v.ty) {
            let inner = te(TX::Unwrap(bx(v.clone()), false), t, sp);
            let i = self.is_instance(module, inner, ty, sp)?;
            if matches!(i.k, TX::Bool(false)) {
                return Ok(i);
            }
            let some = te(TX::Not(bx(te(TX::IsNone(bx(v)), BOOL, sp))), BOOL, sp);
            return Ok(te(TX::And(bx(some), bx(i)), BOOL, sp));
        }
        if self.adt(v.ty).is_some() && self.adt(ty).is_some() {
            if self.is_sub(v.ty, ty)? {
                return Ok(te(TX::Bool(true), BOOL, sp));
            }
            if matches!(self.kind_of(v.ty), Some(ClassKind::Class | ClassKind::Trait)) {
                self.class_inst(ty)?;
                self.runtime_errors(ty)?;
                return Ok(te(TX::IsInst(bx(v), ty), BOOL, sp));
            }
            return Ok(te(TX::Bool(false), BOOL, sp));
        }
        // static answer for templates
        let (a, b, in_program) = (self.t.settle(v.ty), self.t.resolve(ty), !self.modules[module].is_std);
        let yes = a == b || a == BOOL && b == INT && in_program;
        if !yes {
            self.ask(v.ty, early::Question::Is(ty, in_program), sp);
        }
        Ok(te(TX::Bool(yes), BOOL, sp))
    }

    fn is_range_call(&self, fx: &Fx, e: &Expr) -> bool {
        matches!(&e.kind, EK::Call(f, a) if matches!(&f.kind, EK::Name(n) if plain_name(n) == "range" && !fx.names.contains_key(n)) && (1..=2).contains(&a.len()))
    }

    /// A json.Value that is known to hold a text, number, list ... as that.
    fn json_part(&mut self, v: TE, t: Ty) -> Result<TE, TE> {
        let m = match self.t.k(t) {
            TyK::Str => "as_str",
            TyK::Int(IntK::I64) => "as_int",
            TyK::F64 => "as_float",
            TyK::Bool => "as_bool",
            TyK::List(x) if self.t.sh(*x) == U8 => "as_bytes",
            TyK::List(_) => "as_list",
            TyK::Dict(..) => "as_obj",
            _ => return Err(v),
        };
        let sp = v.sp;
        let Ok(Some(m)) = self.find_method(v.ty, m) else { return Err(v) };
        match self.instantiate(None, &m.def, m.module, Some(m.owner), None, vec![], HashMap::new(), sp) {
            Ok(i) => Ok(te(TX::Call(i, vec![v]), self.insts[i as usize].ret, sp)),
            Err(_) => Err(v),
        }
    }
    /// Does a json.Value hold a value of the type that `x` names? With the type, for narrowing.
    fn json_isinstance(&mut self, fx: &mut Fx, v: &TE, x: &Expr, sp: Span) -> Res<Option<(TE, Ty)>> {
        let name = match &x.kind {
            EK::Name(n) if !fx.names.contains_key(n) && self.lookup(fx.module, n).is_none() => n.clone(),
            EK::Call(f, a) if a.len() == 1 && matches!(a[0].value.kind, EK::None) && matches!(&f.kind, EK::Name(n) if n == "type") => "None".into(),
            _ => return Ok(None),
        };
        let own = v.ty;
        let (kind, ty) = match name.as_str() {
            "str" => ("string", STR),
            "int" => ("int", INT),
            "float" => ("float", FLOAT),
            "bool" => ("bool", BOOL),
            "bytes" => ("bytes", self.t.list(U8)),
            "list" => ("array", self.t.list(own)),
            "dict" => ("object", self.t.mk(TyK::Dict(STR, own))),
            "None" => ("null", own),
            "tuple" | "set" => return Ok(Some((te(TX::Bool(false), BOOL, sp), own))),
            _ => return Ok(None),
        };
        let k = self.method_call_te(fx, v.clone(), "kind", vec![], sp)?;
        let test = |k: TE, s: &str| te(TX::Cmp(CmpOp::Eq, bx(k), bx(te(TX::Str(s.into()), STR, sp))), BOOL, sp);
        let mut r = test(k.clone(), kind);
        if name == "int" {
            r = te(TX::Or(bx(r), bx(test(k, "bool"))), BOOL, sp); // a bool is an int
        }
        Ok(Some((r, ty)))
    }

    /// `x in (a, b)` and `x in range(a, b)` without building the container.
    fn in_fixed(&mut self, fx: &mut Fx, l: TE, r: &Expr, neg: bool, sp: Span) -> Res<TE> {
        let x = self.with_temp(fx, l, |c, fx, t| {
            // all elements and both bounds are evaluated, also when the first comparison decides
            let mut pre = vec![];
            let x = match &r.kind {
                EK::Tuple(v) => {
                    let mut vals = v.iter().map(|x| c.value(fx, x, Some(t.ty))).collect::<Res<Vec<_>>>()?;
                    if !vals.iter().skip(1).all(stmts::sure) {
                        vals = vals.into_iter().map(|v| if c.settled(fx, &v) { Ok(v) } else { c.before(fx, v, &mut pre) }).collect::<Res<_>>()?;
                    }
                    let mut acc = te(TX::Bool(false), BOOL, sp);
                    for (i, y) in vals.into_iter().enumerate() {
                        let one = c.equals_element(fx, t.clone(), y, sp)?;
                        acc = if i == 0 { one } else { te(TX::Or(bx(acc), bx(one)), BOOL, sp) };
                    }
                    acc
                }
                EK::Call(_, args) => {
                    let mut b = vec![];
                    for a in args {
                        let v = c.value(fx, &a.value, Some(INT))?;
                        b.push(c.coerce(fx, v, INT, "a range bound")?);
                    }
                    if b.len() == 2 && !stmts::sure(&b[1]) {
                        b = b.into_iter().map(|v| if c.settled(fx, &v) { Ok(v) } else { c.before(fx, v, &mut pre) }).collect::<Res<_>>()?;
                    }
                    let hi = b.pop().unwrap();
                    let lo = b.pop().unwrap_or(te(TX::Int(0), INT, sp));
                    let p = c.compare(fx, CmpOp::Ge, t.clone(), lo, sp)?;
                    let q = c.compare(fx, CmpOp::Lt, t.clone(), hi, sp)?;
                    let both = te(TX::And(bx(p), bx(q)), BOOL, sp);
                    // 2.5 lies between the ends, but the range does not have it (nan and inf are out by now)
                    if c.t.is_float(t.ty) { te(TX::And(bx(both), bx(te(TX::Op("float.is_integer", vec![t]), BOOL, sp))), BOOL, sp) } else { both }
                }
                _ => unreachable!(),
            };
            Ok(c.wrap_pre(pre, x))
        })?;
        Ok(if neg { te(TX::Not(bx(x)), BOOL, sp) } else { x })
    }

    pub fn truthy(&mut self, fx: &mut Fx, v: TE) -> Res<TE> {
        let sp = v.sp;
        match self.t.k(v.ty).clone() {
            TyK::Bool => Ok(v),
            TyK::Adt(..) => {
                if self.only_below(v.ty, "__bool__") || self.only_below(v.ty, "__len__") && self.find_method(v.ty, "__bool__")?.is_none() {
                    let r = self.send(fx, v, "$bool", vec![], sp)?;
                    return self.truthy(fx, r);
                }
                for m in ["__bool__", "__len__"] {
                    if self.find_method(v.ty, m)?.is_some() {
                        let r = self.method_call(fx, v, m, &[], None, sp)?;
                        return self.truthy(fx, r);
                    }
                }
                Ok(te(TX::Truthy(bx(v)), BOOL, sp))
            }
            // `if queue:` where it may be None: an empty queue is false as well
            TyK::Opt(t) if self.adt(t).is_some() && (self.find_method(t, "__bool__")?.is_some() || self.find_method(t, "__len__")?.is_some() || self.only_below(t, "__bool__") || self.only_below(t, "__len__")) => self.with_temp(fx, v, |c, fx, v| {
                let there = te(TX::Not(bx(te(TX::IsNone(bx(v.clone())), BOOL, sp))), BOOL, sp);
                let itself = c.truthy(fx, te(TX::Unwrap(bx(v), false), t, sp))?;
                Ok(te(TX::And(bx(there), bx(itself)), BOOL, sp))
            }),
            TyK::Unit => err(sp, "this call does not return a value"),
            TyK::Item(_) | TyK::Fn(..) => Err(Error::new(sp, "a function is always true").hint("did you forget to call it: f()?")),
            TyK::Var(_) if self.t.is_var(v.ty) => Err(self.no_infer(v.ty, sp, "this value")),
            _ => Ok(te(TX::Truthy(bx(v)), BOOL, sp)),
        }
    }

    /// A value together with the facts its truth implies.
    fn logic(&mut self, fx: &mut Fx, e: &Expr, want: Option<Ty>) -> Res<(TE, Cond)> {
        match &e.kind {
            EK::And(a, b) | EK::Or(a, b) => self.and_or(fx, a, b, matches!(e.kind, EK::And(..)), want, e.span),
            EK::Not(_) | EK::Cmp(..) => self.cond(fx, e),
            EK::Call(f, _) if matches!(&f.kind, EK::Name(n) if matches!(plain_name(n), "isinstance" | "callable")) => self.cond(fx, e),
            _ => {
                let v = self.value(fx, e, want)?;
                let mut c = Cond::default();
                if let (TyK::Opt(t), Some(p)) = (self.t.k(v.ty), self.path(fx, e)) {
                    c.yes.push((p, *t));
                }
                Ok((v, c))
            }
        }
    }

    /// Conditions narrow between the operands; other operands use value semantics like Python.
    fn and_or(&mut self, fx: &mut Fx, a: &Expr, b: &Expr, and: bool, want: Option<Ty>, sp: Span) -> Res<(TE, Cond)> {
        let (l, cl) = self.logic(fx, a, want)?;
        let (pre, l) = decided(a, l);
        if let (TX::Bool(k), BOOL) = (&l.k, self.t.sh(l.ty)) {
            if *k != and {
                return Ok((self.wrap_pre(pre, l), Cond::default())); // decided at compile time: the other side is dead code
            }
            if !pre.is_empty() {
                let (r, c) = self.logic(fx, b, want)?;
                return Ok((self.wrap_pre(pre, r), c));
            }
        }
        if matches!(l.k, TX::None) && matches!(a.kind, EK::Name(_)) {
            // a parameter that is None in this version of the function
            return if and { Ok((l, Cond::default())) } else { self.logic(fx, b, want) };
        }
        if !and && matches!(self.t.k(l.ty), TyK::Item(_) | TyK::Fn(..)) && matches!(a.kind, EK::Name(_)) {
            // `key = key or (lambda v: v)` in the version of the function that gets a function: it is always true
            return Ok((l, Cond::default()));
        }
        let base = fx.flow.clone();
        let (f, v) = if and { (cl.yes.clone(), cl.yes_vars.clone()) } else { (cl.no.clone(), cl.no_vars.clone()) };
        self.apply(fx, &f, &v);
        let before = fx.flow.assigned.clone();
        let bool_left = self.t.sh(l.ty) == BOOL;
        let (r, cr) = self.logic(fx, b, if bool_left { want.filter(|w| *w == BOOL) } else { Some(want.unwrap_or(match self.t.k(l.ty) {
            TyK::Opt(t) if !and => *t,
            _ => l.ty,
        })) })?;
        let new: Vec<Var> = fx.flow.assigned.difference(&before).copied().collect();
        fx.flow = base;
        let mut cl = cl;
        self.forget_walrus(fx, b, &mut cl);
        let mut c = Cond::default();
        if and {
            c.yes = cl.yes.into_iter().chain(cr.yes).collect();
            c.yes_vars = cl.yes_vars.into_iter().chain(cr.yes_vars).chain(new).collect();
        } else {
            c.no = cl.no.into_iter().chain(cr.no).collect();
            c.no_vars = cl.no_vars.into_iter().chain(cr.no_vars).chain(new).collect();
        }
        let node = |l: TE, r: TE| te(if and { TX::And(bx(l), bx(r)) } else { TX::Or(bx(l), bx(r)) }, BOOL, sp);
        if bool_left {
            if self.t.sh(r.ty) == BOOL {
                return Ok((node(l, r), c));
            }
            if self.t.sh(r.ty) == NEVER {
                let r = self.coerce(fx, r, BOOL, "a condition")?;
                return Ok((node(l, r), c));
            }
            if matches!(self.t.k(r.ty), TyK::Opt(_)) {
                self.lossy = true;
                let r = self.truthy(fx, r)?;
                return Ok((node(l, r), c));
            }
            return Err(Error::new(sp, format!("'{}' mixes bool and {}", if and { "and" } else { "or" }, self.t.show(r.ty)))
                .hint("use 'x if cond else y' to choose between values"));
        }
        if self.t.sh(r.ty) == BOOL {
            self.lossy = true;
            let l = self.truthy(fx, l)?;
            return Ok((node(l, r), c));
        }
        // `opt or default` yields the plain type
        if let (false, TyK::Opt(t)) = (and, self.t.k(l.ty).clone()) {
            if let Ok(r) = self.convert_use(fx, r.clone(), t)? {
                let v = self.with_temp(fx, l, |c, fx, v| {
                    let test = c.truthy(fx, v.clone())?;
                    Ok(te(TX::Cond(bx(test), bx(te(TX::Unwrap(bx(v), false), t, sp)), bx(r)), t, sp))
                })?;
                return Ok((v, Cond::default()));
            }
        }
        // `x and x.y`: optional result when x is optional
        if let (true, TyK::Opt(t)) = (and, self.t.k(l.ty).clone()) {
            // 0 and "" are values of their own when both sides have one type; an object that counts as true leaves only None
            let ty = match self.t.k(r.ty) {
                TyK::Opt(_) => r.ty,
                _ => match self.join(t, r.ty)? {
                    Some(j) if !matches!(self.t.k(j), TyK::Opt(_)) => self.t.opt(j),
                    _ => self.t.opt(r.ty),
                },
            };
            let sides = self.adt(t).is_none();
            let v = self.with_temp(fx, l, |c, fx, v| {
                let test = c.truthy(fx, v.clone())?;
                let r = c.coerce_use(fx, r, ty, "this value")?;
                let l = match c.convert_use(fx, v, ty)? {
                    Ok(l) => l,
                    Err(_) => {
                        c.lossy |= sides;
                        te(TX::None, ty, sp)
                    }
                };
                Ok(te(TX::Cond(bx(test), bx(r), bx(l)), ty, sp))
            })?;
            return Ok((v, c));
        }
        let (l, r) = self.unite(fx, l, r, None, sp, if and { "both sides of 'and'" } else { "both sides of 'or'" })?;
        let v = self.with_temp(fx, l, |c, fx, v| {
            let ty = v.ty;
            let test = c.truthy(fx, v.clone())?;
            Ok(if and { te(TX::Cond(bx(test), bx(r), bx(v)), ty, sp) } else { te(TX::Cond(bx(test), bx(v), bx(r)), ty, sp) })
        })?;
        Ok((v, Cond::default()))
    }

    /// The text of `a and b` when only that is needed, as in print(n and n > 3): the sides may have different types then, for which there is no value that could be
    /// either of them. None: the value has all that there is to see.
    pub fn logic_text(&mut self, fx: &mut Fx, e: &Expr, show: &str) -> Res<Option<TE>> {
        let mut x = e;
        while let EK::Paren(y) = &x.kind {
            x = y;
        }
        if !matches!(x.kind, EK::And(..) | EK::Or(..)) {
            return Ok(None);
        }
        let (before, lossy) = (self.state(fx), std::mem::replace(&mut self.lossy, false));
        let r = self.value(fx, x, None);
        let lost = std::mem::replace(&mut self.lossy, lossy);
        self.back_to(fx, before);
        if !lost && r.is_ok() || fx.restart {
            return Ok(None);
        }
        // the same operators next to each other are read from the left: (a and b) and c is a and (b and c)
        let and = matches!(x.kind, EK::And(..));
        let mut sides = vec![];
        let mut at = x;
        loop {
            match &at.kind {
                EK::Paren(y) => at = y,
                EK::And(a, b) if and => {
                    sides.push(&**b);
                    at = a;
                }
                EK::Or(a, b) if !and => {
                    sides.push(&**b);
                    at = a;
                }
                _ => break,
            }
        }
        sides.push(at);
        let before = self.state(fx);
        Ok(match self.side_text(fx, &sides, and, show, e.span) {
            Ok(t) => Some(t),
            Err(_) if r.is_err() => {
                self.back_to(fx, before); // the error of the value says what is wrong
                None
            }
            Err(e) => return Err(e),
        })
    }
    /// `sides`: the last one is the leftmost
    fn side_text(&mut self, fx: &mut Fx, sides: &[&Expr], and: bool, show: &str, sp: Span) -> Res<TE> {
        let (a, rest) = sides.split_last().unwrap();
        if rest.is_empty() {
            return self.value(fx, &text_of(a, show), Some(STR));
        }
        let (l, facts) = self.logic(fx, a, None)?;
        let before = fx.flow.clone();
        let (f, v) = if and { (facts.yes, facts.yes_vars) } else { (facts.no, facts.no_vars) };
        self.apply(fx, &f, &v);
        let r = self.side_text(fx, rest, and, show, sp)?;
        fx.flow = before;
        self.with_temp(fx, l, |c, fx, v| {
            let test = c.truthy(fx, v.clone())?;
            c.need(Need::Show, v.ty, sp);
            let l = te(TX::Op(if show == "!repr" { "repr" } else { "str" }, vec![v]), STR, sp);
            Ok(if and { te(TX::Cond(bx(test), bx(r), bx(l)), STR, sp) } else { te(TX::Cond(bx(test), bx(l), bx(r)), STR, sp) })
        })
    }

    // ---------------------------------------------------------------- operators

    fn unary(&mut self, fx: &mut Fx, op: UnOp, x: &Expr, want: Option<Ty>, sp: Span) -> Res<TE> {
        let v = self.value(fx, x, want)?;
        if self.t.sh(v.ty) == NEVER {
            return Ok(v);
        }
        let v = self.taken(fx, v, Use::Text(format!("bad operand type for unary {}: 'NoneType'", match op { UnOp::Pos => "+", UnOp::Neg => "-", _ => "~" })));
        if self.is_py(v.ty) {
            let n = match op {
                UnOp::Neg => "NEG",
                UnOp::Pos => "POS",
                UnOp::Inv => "INVERT",
            };
            return Ok(self.py_op("py.un", vec![te(TX::Str(n.into()), STR, sp), v], PY, sp));
        }
        if self.adt(v.ty).is_some() {
            let m = match op {
                UnOp::Neg => "__neg__",
                UnOp::Pos => "__pos__",
                UnOp::Inv => "__invert__",
            };
            if self.find_method(v.ty, m)?.is_none() {
                return Err(Error::new(sp, format!("{} has no '{m}' method", self.t.show(v.ty))));
            }
            return self.method_call(fx, v, m, &[], None, sp);
        }
        let v = self.bool_to_int(v);
        if !self.t.is_num(v.ty) {
            return Err(self.not_supported(&v, "be negated"));
        }
        let ty = v.ty;
        Ok(match op {
            UnOp::Pos => v,
            UnOp::Neg => {
                if let TX::Int(i) = v.k {
                    return Ok(te(TX::Int(-i), ty, sp));
                }
                te(TX::Neg(bx(v)), ty, sp)
            }
            UnOp::Inv if self.t.is_int(ty) => te(TX::Inv(bx(v)), ty, sp),
            UnOp::Inv => return Err(self.not_supported(&v, "be inverted with '~'")),
        })
    }

    pub fn bool_to_int(&mut self, v: TE) -> TE {
        if self.t.sh(v.ty) == BOOL {
            let sp = v.sp;
            return te(TX::Num(bx(v)), INT, sp);
        }
        v
    }

    /// `SIZE = 4096` at the top level of a module, never assigned again and without a type: next to a number of a sized type it is what the literal
    /// would be there, as if it stood in its place.
    pub fn adapt(&mut self, l: TE, r: TE) -> (TE, TE) {
        let sized = |c: &Checker, v: &TE| matches!(c.t.k(v.ty), TyK::Int(k) if *k != IntK::I64) || c.t.sh(v.ty) == F32;
        if sized(self, &r) {
            let t = r.ty;
            (self.named_number(l, t), r)
        } else if sized(self, &l) {
            let t = l.ty;
            (l, self.named_number(r, t))
        } else {
            (l, r)
        }
    }
    /// The variable of a module `v` as a literal of type `t`, when it always is a number that fits
    pub fn named_number(&mut self, v: TE, t: Ty) -> TE {
        let TX::Global { id, .. } = v.k else { return v };
        if self.t.sh(v.ty) != INT && !self.t.is_int_lit(v.ty) {
            return v;
        }
        let g = &self.globals[id as usize];
        let (m, name) = (g.module, mk_expr(EK::Name(g.name.clone()), v.sp));
        let n = match self.plain_constant(m, &name).map(|e| e.kind) {
            Some(EK::Int(n)) => n as i128,
            Some(EK::Un(UnOp::Neg, x)) => match x.kind {
                EK::Int(n) => -(n as i128),
                _ => return v,
            },
            _ => return v,
        };
        let fits = match self.t.k(t) {
            TyK::Int(k) => k.range().0 <= n && n <= k.range().1,
            _ => n.abs() <= 1 << 24,
        };
        if fits { te(TX::Int(n), t, v.sp) } else { v }
    }

    /// Common type of two numbers, with literals adapting to the other side.
    fn num_type(&mut self, l: &TE, r: &TE, sp: Span) -> Res<Ty> {
        let (a, b) = (self.t.sh(l.ty), self.t.sh(r.ty));
        let (la, lb) = (self.t.is_int_lit(a), self.t.is_int_lit(b));
        if la && lb {
            // a named variable keeps its freedom when the other side is a plain constant
            self.t.unify(a, b);
            return Ok(self.t.sh(a));
        }
        if la || lb {
            let (lit, lt, other) = if la { (l, a, b) } else { (r, b, a) };
            // data[0] < 300, data[i] * 256: a small integer widens when the constant does not fit its type
            let wider = match (const_int(lit), self.t.k(other)) {
                (Some(v), TyK::Int(k)) if k.bits() < 64 => !(k.range().0..=k.range().1).contains(&(v as i128)),
                _ => false,
            };
            if is_const(lit) && !wider {
                self.t.unify(lt, other);
                return Ok(other);
            }
            if self.t.is_float(other) {
                return Ok(other);
            }
            if matches!(self.t.k(other), TyK::Int(k) if !k.fits_in(IntK::I64)) {
                self.t.unify(lt, other); // only u64 can hold u64 sums
                return Ok(other);
            }
            self.t.unify(lt, INT);
            return self.num_type(l, r, sp);
        }
        match (self.t.k(a).clone(), self.t.k(b).clone()) {
            (TyK::Int(x), TyK::Int(y)) => match self.join(a, b)? {
                Some(j) => Ok(j),
                None => Err(Error::new(sp, format!("cannot mix {} and {}", x.name(), y.name())).hint("convert one side explicitly, e.g. int(x)")),
            },
            (TyK::F32, TyK::F32) => Ok(F32),
            (TyK::F32, TyK::F64) if is_const(r) => Ok(F32),
            (TyK::F64, TyK::F32) if is_const(l) => Ok(F32),
            (TyK::F32, TyK::Int(k)) | (TyK::Int(k), TyK::F32) if k.bits() <= 16 => Ok(F32),
            _ => Ok(FLOAT),
        }
    }

    fn dunder_call(&mut self, fx: &mut Fx, op: BinOp, l: &TE, r: &TE, sp: Span) -> Res<Option<TE>> {
        if let Some(v) = self.operate_objects(fx, op, l, r, sp)? {
            return Ok(Some(v));
        }
        let m = format!("__{}__", op.dunder());
        if self.adt(l.ty).is_some() && self.find_method(l.ty, &m)?.is_some() {
            return Ok(Some(self.method_call_te(fx, l.clone(), &m, vec![r.clone()], sp)?));
        }
        let m = format!("__r{}__", op.dunder());
        if self.adt(r.ty).is_some() && self.find_method(r.ty, &m)?.is_some() {
            let r = r.clone();
            return self.with_temp(fx, l.clone(), |c, fx, l| c.with_temp(fx, r, |c, fx, r| c.method_call_te(fx, r, &m, vec![l], sp))).map(Some);
        }
        Ok(None)
    }

    pub fn binary(&mut self, fx: &mut Fx, op: BinOp, l: TE, r: TE, sp: Span) -> Res<TE> {
        use BinOp::*;
        if self.t.sh(l.ty) == NEVER || self.t.sh(r.ty) == NEVER {
            if let Ok(e) = self.never_of(vec![l.clone(), r.clone()], sp) {
                return Ok(e);
            }
        }
        let (l, r) = self.adapt(l, r);
        if self.adt(l.ty).is_some() || self.adt(r.ty).is_some() {
            if let Some(v) = self.dunder_call(fx, op, &l, &r, sp)? {
                return Ok(v);
            }
        }
        if self.is_py(l.ty) || self.is_py(r.ty) {
            return self.py_binary(fx, op, false, l, r, sp);
        }
        // a.keys() - b.keys(): the keys behave like a set
        if matches!(op, Sub | And | Or | Xor) && [&l, &r].iter().any(|x| matches!(x.k, TX::Op("dict.keys", _))) {
            let mut pre = vec![];
            let mut sets = vec![];
            let names = fx.names.clone();
            for x in [l, r] {
                let set = matches!(self.t.k(x.ty), TyK::Set(_));
                let n = self.bind(fx, x, &mut pre)?;
                sets.push(if set { self.value(fx, &n, None)? } else { self.template(fx, "{_x for _x in it}", &[("it", n)], None, sp)? });
            }
            fx.leave_names(names);
            let r = sets.pop().unwrap();
            let e = self.binary(fx, op, sets.pop().unwrap(), r, sp)?;
            return Ok(self.wrap_pre(pre, e));
        }
        let both_bool = self.t.sh(l.ty) == BOOL && self.t.sh(r.ty) == BOOL;
        if both_bool && matches!(op, And | Or | Xor) {
            return Ok(te(TX::Bin(op, bx(l), bx(r)), BOOL, sp));
        }
        let (l, r) = if self.t.is_num(l.ty) || self.t.is_num(r.ty) || both_bool { (self.bool_to_int(l), self.bool_to_int(r)) } else { (l, r) };
        // A still unknown operand (a recursive call, an empty list's element) takes the other side's type.
        if self.t.is_var(l.ty) != self.t.is_var(r.ty) && !matches!(self.t.k(l.ty), TyK::Opt(_)) && !matches!(self.t.k(r.ty), TyK::Opt(_)) {
            let (v, o) = if self.t.is_var(l.ty) { (l.ty, r.ty) } else { (r.ty, l.ty) };
            let o2 = if self.t.is_int_lit(o) { self.t.settle(o) } else { o };
            // [0] * n: the other side of a repetition is a number
            let o2 = if op == Mul && matches!(self.t.k(o), TyK::List(_) | TyK::Str) { INT } else { o2 };
            self.t.unify(v, o2);
        } else if self.t.is_var(l.ty) {
            self.t.unify(l.ty, r.ty);
            let ty = l.ty;
            if matches!(op, Div) {
                self.t.unify(ty, FLOAT);
            }
            return Ok(te(TX::Bin(op, bx(l), bx(r)), ty, sp));
        }
        let (kl, kr) = (self.t.k(l.ty).clone(), self.t.k(r.ty).clone());
        // `x * 10 ** n`: the power is wanted as a float, so n may be negative, see bg_ipow_float
        let (l, r) = if matches!(op, Add | Sub | Mul | Div) && self.t.is_num(l.ty) && self.t.is_num(r.ty) {
            let power = |c: &Self, x: &TE, other: Ty| matches!(x.k, TX::Bin(Pow, ..)) && c.t.sh(x.ty) == INT && (c.t.sh(other) == FLOAT || op == Div);
            let (p, q) = (power(self, &l, r.ty), power(self, &r, l.ty));
            let real = |x: TE, yes: bool| if yes { te(TX::Num(bx(x)), FLOAT, sp) } else { x };
            (real(l, p), real(r, q))
        } else {
            (l, r)
        };
        let (kl, kr) = if self.t.is_num(l.ty) && self.t.is_num(r.ty) { (self.t.k(l.ty).clone(), self.t.k(r.ty).clone()) } else { (kl, kr) };
        if self.t.is_num(l.ty) && self.t.is_num(r.ty) {
            self.numbers_meet(fx, &l, &r);
            let fl = self.t.is_float(l.ty) || self.t.is_float(r.ty);
            match op {
                Div => {
                    let ty = if matches!((&kl, &kr), (TyK::F32, TyK::F32)) || (matches!(kl, TyK::F32) && is_const(&r)) || (matches!(kr, TyK::F32) && is_const(&l)) { F32 } else { FLOAT };
                    return Ok(te(TX::Bin(op, bx(l), bx(r)), ty, sp));
                }
                Pow => {
                    if !fl && const_int(&r).is_some_and(|v| v < 0) {
                        return Ok(te(TX::Bin(op, bx(l), bx(r)), FLOAT, sp));
                    }
                    let ty = if fl {
                        self.num_type(&l, &r, sp)?
                    } else if is_const(&l) || !self.t.is_int_lit(l.ty) {
                        self.t.settle(l.ty);
                        self.t.settle(r.ty);
                        INT
                    } else {
                        self.t.settle(r.ty);
                        self.t.unify(l.ty, INT);
                        INT
                    };
                    return Ok(te(TX::Bin(op, bx(l), bx(r)), ty, sp));
                }
                And | Or | Xor | Shl | Shr | MatMul if fl => {}
                MatMul => {}
                And | Or | Xor => {
                    let ty = self.num_type(&l, &r, sp)?;
                    let ty = self.t.settle(ty); // bit operations need a real integer
                    return Ok(te(TX::Bin(op, bx(l), bx(r)), ty, sp));
                }
                Shl | Shr => {
                    self.t.settle(r.ty);
                    let ty = self.t.settle(l.ty);
                    if let (Shl, TyK::Int(k)) = (op, self.t.k(ty)) {
                        if k.bits() <= 16 {
                            // bytes[i] << 8: small integers widen to int instead of losing bits
                            let l = te(TX::Num(bx(l)), INT, sp);
                            return Ok(te(TX::Bin(op, bx(l), bx(r)), INT, sp));
                        }
                    }
                    return Ok(te(TX::Bin(op, bx(l), bx(r)), ty, sp));
                }
                _ => {
                    if matches!(op, WAdd | WSub | WMul) && fl {
                        return err(sp, format!("'{}' works on integers only", op.symbol()));
                    }
                    let ty = self.num_type(&l, &r, sp)?;
                    return Ok(te(TX::Bin(op, bx(l), bx(r)), ty, sp));
                }
            }
        }
        match (op, &kl, &kr) {
            (Add, TyK::Str, TyK::Str) => return Ok(te(TX::Bin(op, bx(l), bx(r)), STR, sp)),
            (Add, TyK::List(_), TyK::List(_)) => {
                let ty = l.ty;
                let (a, b) = (self.before_store(r.ty, l.ty), self.before_store(l.ty, r.ty));
                let fits = self.t.unify(l.ty, r.ty);
                self.after_store(a, fits);
                self.after_store(b, fits);
                if fits {
                    return Ok(te(TX::Bin(op, bx(l), bx(r)), ty, sp));
                }
            }
            (Add, TyK::Tuple(a), TyK::Tuple(b)) => {
                let (a, b) = (a.clone(), b.clone());
                return self.with_temp(fx, l, |c, fx, x| {
                    c.with_temp(fx, r, |c, _, y| {
                        let mut v: Vec<TE> = a.iter().enumerate().map(|(i, t)| te(TX::TupleGet(bx(x.clone()), i as u32), *t, sp)).collect();
                        v.extend(b.iter().enumerate().map(|(i, t)| te(TX::TupleGet(bx(y.clone()), i as u32), *t, sp)));
                        let ty = c.t.mk(TyK::Tuple(v.iter().map(|e| e.ty).collect()));
                        Ok(te(TX::Tuple(v), ty, sp))
                    })
                });
            }
            (Mul, TyK::Str | TyK::List(_), _) if self.t.is_int(r.ty) => {
                let r = self.coerce(fx, r, INT, "the repeat count")?;
                let ty = l.ty;
                return Ok(te(TX::Op("repeat", vec![l, r]), ty, sp));
            }
            (Mul, _, TyK::Str | TyK::List(_)) if self.t.is_int(l.ty) => {
                let l = self.coerce(fx, l, INT, "the repeat count")?;
                let ty = r.ty;
                return Ok(te(TX::Op("repeat", vec![r, l]), ty, sp));
            }
            (Or | And | Sub | Xor, TyK::Set(_), TyK::Set(_)) => {
                let ty = l.ty;
                if self.t.unify(l.ty, r.ty) {
                    let o = match op {
                        Or => "set.union",
                        And => "set.intersection",
                        Sub => "set.difference",
                        _ => "set.symmetric_difference",
                    };
                    return Ok(te(TX::Op(o, vec![l, r]), ty, sp));
                }
            }
            (Or, TyK::Dict(..), TyK::Dict(..)) => {
                let ty = l.ty;
                if self.t.unify(l.ty, r.ty) {
                    return Ok(te(TX::Op("dict.merge", vec![l, r]), ty, sp));
                }
            }
            _ => {}
        }
        let (a, b) = (self.t.show(l.ty), self.t.show(r.ty));
        if matches!(kl, TyK::Opt(_)) || matches!(kr, TyK::Opt(_)) {
            let text = |c: &Self| Use::Text(format!("unsupported operand type(s) for {}: '{}' and '{}'", op.symbol(), c.python_name(l.ty), c.python_name(r.ty)));
            let (how, how2) = (text(self), text(self));
            if let Some(l) = self.given(fx, &l, how) {
                return self.binary(fx, op, l, r, sp);
            }
            if let (false, Some(r)) = (matches!(kl, TyK::Opt(_)), self.given(fx, &r, how2)) {
                return self.binary(fx, op, l, r, sp);
            }
        }
        if let Some(text) = self.wrong_operands(fx, op, l.ty, r.ty) {
            return self.raises(fx, vec![l, r], "TypeError", text, sp);
        }
        let e = Error::new(sp, format!("unsupported operand types for '{}': {a} and {b}", op.symbol()));
        Err(match (op, &kl, &kr) {
            (_, TyK::Opt(_), _) | (_, _, TyK::Opt(_)) => e.hint("one side may be None: check it first, or use 'x!'"),
            (Add, TyK::Str, _) | (Add, _, TyK::Str) => e.hint("convert with str(x), or use an f-string"),
            (_, TyK::Adt(..), _) => e.hint(format!("define '__{}__' in {a}", op.dunder())),
            _ => e,
        })
    }

    /// Is `t` the type json.Value, or that or None?
    fn json_or_none(&self, t: Ty) -> bool {
        self.is_json(match *self.t.k(t) { TyK::Opt(x) => x, _ => t })
    }
    /// Is this value of a document None? null is, and one that is missing.
    fn json_none(&mut self, fx: &mut Fx, v: TE, sp: Span) -> Res<TE> {
        let TyK::Opt(t) = *self.t.k(v.ty) else { return self.method_call_te(fx, v, "is_null", vec![], sp) };
        self.with_temp(fx, v, |c, fx, v| {
            let none = te(TX::IsNone(bx(v.clone())), BOOL, sp);
            let null = c.method_call_te(fx, te(TX::Unwrap(bx(v), false), t, sp), "is_null", vec![], sp)?;
            Ok(te(TX::Or(bx(none), bx(null)), BOOL, sp))
        })
    }
    /// A number, a bool or a text that may be None
    fn plain_or_none(&self, t: Ty) -> bool {
        matches!(*self.t.k(t), TyK::Opt(x) if self.plain_value(x))
    }
    /// Such a value as one of a document, with null for None
    fn plain_json(&mut self, fx: &mut Fx, v: TE, json: Ty, sp: Span) -> Res<TE> {
        let json = match *self.t.k(json) { TyK::Opt(x) => x, _ => json };
        let TyK::Opt(t) = *self.t.k(v.ty) else { return Ok(v) };
        self.with_temp(fx, v, |c, fx, v| {
            let none = te(TX::IsNone(bx(v.clone())), BOOL, sp);
            let null = c.coerce(fx, te(TX::None, v.ty, sp), json, "null")?;
            let x = c.coerce(fx, te(TX::Unwrap(bx(v), false), t, sp), json, "this value")?;
            Ok(te(TX::Cond(bx(none), bx(null), bx(x)), json, sp))
        })
    }
    /// Can two values of these types be equal? (Two that may be None can.)
    pub fn may_equal(&mut self, a: Ty, b: Ty) -> Res<bool> {
        let inner = |c: &Self, t: Ty| match *c.t.k(t) { TyK::Opt(x) => x, _ => t };
        let (x, y) = (inner(self, a), inner(self, b));
        let (p, q) = (self.is_json(x), self.is_json(y));
        let (none_a, none_b) = (p || x != a || matches!(self.t.k(a), TyK::Unit), q || y != b || matches!(self.t.k(b), TyK::Unit));
        let number = |c: &Self, t: Ty| c.t.is_num(t) || matches!(c.t.k(t), TyK::Bool);
        Ok(none_a && none_b || p && self.in_documents(y) || q && self.in_documents(x) || number(self, x) && number(self, y) || self.widest(x, y)?.is_some())
    }
    /// Numbers, texts, and lists and dicts of them
    fn in_documents(&self, t: Ty) -> bool {
        self.plain_value(t) || self.is_json(t) || match *self.t.k(t) {
            TyK::List(x) | TyK::Opt(x) => self.in_documents(x),
            TyK::Dict(k, x) => self.t.sh(k) == STR && self.in_documents(x),
            _ => false,
        }
    }
    /// Values of two types, of which one or both may be None: both are None, or both are there and equal
    fn equal_or_none(&mut self, fx: &mut Fx, l: TE, r: TE, sp: Span) -> Res<TE> {
        self.with_temp(fx, l, |c, fx, l| {
            c.with_temp(fx, r, |c, fx, r| {
                let mut none = vec![];
                for v in [&l, &r] {
                    none.push(if c.json_or_none(v.ty) { c.json_none(fx, v.clone(), sp)? } else { te(if matches!(c.t.k(v.ty), TyK::Opt(_)) { TX::IsNone(bx(v.clone())) } else { TX::Bool(false) }, BOOL, sp) });
                }
                let there = |c: &Self, v: TE| match *c.t.k(v.ty) { TyK::Opt(t) => te(TX::Unwrap(bx(v), false), t, sp), _ => v };
                let (x, y) = (there(c, l), there(c, r));
                let no = te(TX::Bool(false), BOOL, sp);
                let same = if c.may_equal(x.ty, y.ty)? { c.compare(fx, CmpOp::Eq, x, y, sp)? } else { no.clone() };
                let (b, a) = (none.pop().unwrap(), none.pop().unwrap());
                let here = te(TX::Cond(bx(b.clone()), bx(no), bx(same)), BOOL, sp);
                Ok(te(TX::Cond(bx(a), bx(b), bx(here)), BOOL, sp))
            })
        })
    }
    /// Is that the way to compare them? When one may be None, and what is there are numbers of two kinds, or a plain value and one of a document.
    fn maybe_of_two_kinds(&self, fx: &Fx, a: Ty, b: Ty) -> bool {
        let inner = |t: Ty| match *self.t.k(t) { TyK::Opt(x) => x, _ => t };
        let (x, y) = (inner(a), inner(b));
        let plain = |t: Ty| self.plain_value(t) && !self.t.is_int_lit(t) || matches!(self.t.k(t), TyK::Int(_));
        let (p, q) = (self.is_json(x), self.is_json(y));
        if p != q {
            return if p { y != b && plain(y) } else { x != a && plain(x) };
        }
        // values of two kinds, such as a list and a number: equal only when both are None
        if !p && (x != a || y != b) && (fx.uneven > 0 || self.from_python(fx.module)) {
            let (k, m) = (self.plain_kind(x), self.plain_kind(y));
            if k != 0 && m != 0 && k != m {
                return true;
            }
        }
        // (True or None, and 1)
        let truth = |s: Ty, t: Ty| matches!(self.t.k(s), TyK::Bool) && self.t.is_int_lit(t);
        if p || x == a && y == b || !(plain(x) || truth(y, x)) || !(plain(y) || truth(x, y)) || self.t.show(x) == self.t.show(y) {
            return false;
        }
        let number = |t: Ty| self.t.is_num(t) || matches!(self.t.k(t), TyK::Bool);
        number(x) && number(y)
    }
    /// The same value with null instead of None
    fn json_plain(&mut self, fx: &mut Fx, v: TE, sp: Span) -> Res<TE> {
        let TyK::Opt(t) = *self.t.k(v.ty) else { return Ok(v) };
        self.with_temp(fx, v, |c, fx, v| {
            let none = te(TX::IsNone(bx(v.clone())), BOOL, sp);
            let opt = v.ty;
            let null = c.coerce(fx, te(TX::None, opt, sp), t, "null")?;
            Ok(te(TX::Cond(bx(none), bx(null), bx(te(TX::Unwrap(bx(v), false), t, sp))), t, sp))
        })
    }
    /// What `d.keys()` and `d.items()` give, which Python compares as sets. In Cypra they are lists where the dict is a class of the library: false for keys, true for items.
    fn view(&self, v: &TE) -> Option<bool> {
        match &v.k {
            TX::Op("dict.keys", _) => Some(false),
            TX::Op("dict.items", _) => Some(true),
            TX::Call(j, a) if a.len() == 1 && matches!(self.t.k(v.ty), TyK::List(_)) => {
                let i = &self.insts[*j as usize];
                let (c, _) = i.self_ty.and_then(|t| self.adt(t))?;
                let has = |n: &str| self.class_def(c).methods.iter().any(|m| m.name == n);
                let of_std = self.modules[self.classes[c as usize].module].is_std && has("__getitem__");
                match &i.def.name[..] {
                    "keys" if of_std => Some(false),
                    "items" if of_std && has("keys") => Some(true), // (items() of the headers of a message is a list with the same name several times)
                    _ => None,
                }
            }
            _ => None,
        }
    }
    /// A value that the next part of a chain needs again. Of a view the dict is kept, so that it stays one.
    fn keep_whole(&mut self, fx: &mut Fx, mut v: TE, stmts: &mut Vec<TS>, sp: Span) -> TE {
        let view = self.view(&v).is_some();
        let inner = match &mut v.k {
            TX::Op(_, a) | TX::Call(_, a) if view => &mut a[0],
            _ => &mut v,
        };
        let (ty, at) = (inner.ty, inner.sp);
        let t = self.temp(fx, ty, at);
        let kept = self.local(fx, t, at);
        let whole = std::mem::replace(inner, kept.clone());
        stmts.push(TS { k: SX::Set(kept, whole), sp });
        v
    }
    /// `a.keys() <= b.keys()`, `a.items() == b.items()`: the order does not matter
    fn compare_views(&mut self, fx: &mut Fx, op: CmpOp, l: TE, r: TE, items: bool, sp: Span) -> Res<TE> {
        use CmpOp::*;
        if let (TX::Op("dict.items", x), TX::Op("dict.items", y), Eq | Ne) = (&l.k, &r.k, op) {
            return self.compare(fx, op, x[0].clone(), y[0].clone(), sp);
        }
        let (mut pre, names) = (vec![], fx.names.clone());
        // (a view shows what the dict holds when it is compared: also what the right side has just put into it)
        let (l, r) = (self.keep_whole(fx, l, &mut pre, sp), self.keep_whole(fx, r, &mut pre, sp));
        let a = self.bind(fx, l, &mut pre)?;
        let b = self.bind(fx, r, &mut pre)?;
        let e = if items {
            let (a, b) = if matches!(op, Gt | Ge) { (b, a) } else { (a, b) };
            let all = match op { Lt | Gt => "_n < len(_d)", Le | Ge => "True", _ => "_n == len(_d)" };
            let src = format!("_d = {{_k: _v for _k, _v in b}}\n_r = True\n_n = 0\nfor _k, _v in a:\n    _n += 1\n    if _k not in _d or not (_d[_k] == _v):\n        _r = False\n        break\n_r and {all}");
            let e = self.template(fx, &src, &[("a", a), ("b", b)], None, sp)?;
            if op == Ne { te(TX::Not(bx(e)), BOOL, sp) } else { e }
        } else {
            let a = self.template(fx, "{_x for _x in it}", &[("it", a)], None, sp)?;
            let b = self.template(fx, "{_x for _x in it}", &[("it", b)], None, sp)?;
            self.compare(fx, op, a, b, sp)?
        };
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, e))
    }

    pub fn compare(&mut self, fx: &mut Fx, op: CmpOp, l: TE, r: TE, sp: Span) -> Res<TE> {
        use CmpOp::*;
        let (l, r) = self.adapt(l, r);
        self.numbers_meet(fx, &l, &r);
        let not = |e: TE| te(TX::Not(bx(e)), BOOL, sp);
        if self.is_py(r.ty) || (self.is_py(l.ty) && !matches!(op, In | NotIn)) {
            return self.py_compare(fx, op, l, r, sp);
        }
        // null of a document is None, like a value that is missing: `None == v`, `v in (None, "")`, `a.get("x") == b.get("x")`
        if matches!(op, Eq | Ne | Is | IsNot) {
            let none = [&l, &r].map(|v| matches!(v.k, TX::None));
            if none[0] != none[1] && self.json_or_none(if none[0] { r.ty } else { l.ty }) {
                let e = self.json_none(fx, if none[0] { r } else { l }, sp)?;
                return Ok(if matches!(op, Eq | Is) { e } else { not(e) });
            }
            if none == [false; 2] {
                // a variable that holds None and nothing else so far: what comes into it later may be a value of a document
                let inner = |c: &Self, t: Ty| match *c.t.k(t) { TyK::Opt(x) => x, _ => t };
                for (v, other) in [(&l, &r), (&r, &l)] {
                    if self.json_or_none(v.ty) && matches!(*self.t.k(other.ty), TyK::Opt(x) if self.t.is_var(x)) {
                        let (json, x) = (inner(self, v.ty), inner(self, other.ty));
                        self.t.unify(x, json);
                    }
                }
                // a function that gives nothing back
                let unit = [&l, &r].map(|v| matches!(self.t.k(v.ty), TyK::Unit));
                if unit[1] && self.json_or_none(l.ty) || unit[0] && self.json_or_none(r.ty) {
                    let (mut pre, names) = (vec![], fx.names.clone());
                    let (a, b) = (self.bind(fx, l, &mut pre)?, self.bind(fx, r, &mut pre)?);
                    let e = self.template(fx, "v is None", &[("v", if unit[1] { a } else { b })], None, sp)?;
                    fx.leave_names(names);
                    let e = self.wrap_pre(pre, e);
                    return Ok(if op == Is { e } else { not(e) });
                }
            }
            // (== asks is_null itself, see eq_fn)
            if none == [false; 2] && matches!(op, Is | IsNot) && self.json_or_none(l.ty) && self.json_or_none(r.ty) && !(self.is_json(l.ty) && self.is_json(r.ty)) {
                let (l, r) = (self.json_plain(fx, l, sp)?, self.json_plain(fx, r, sp)?);
                return self.compare(fx, op, l, r, sp);
            }
            if none == [false; 2] && matches!(op, Eq | Ne) && self.maybe_of_two_kinds(fx, l.ty, r.ty) {
                let e = self.equal_or_none(fx, l, r, sp)?;
                return Ok(if op == Eq { e } else { not(e) });
            }
        }
        // d.keys() == {"a", "b"}
        if matches!(op, Eq | Ne | Lt | Le | Gt | Ge) {
            let mut with_set = false;
            for (x, y) in [(&l, &r), (&r, &l)] {
                if let (Some(items), TyK::List(a), TyK::Set(b)) = (self.view(x), self.t.k(x.ty).clone(), self.t.k(y.ty).clone()) {
                    with_set |= if items { self.t.can_unify(a, b) } else { self.join(a, b)?.is_some() };
                }
            }
            if with_set {
                return self.compare_views(fx, op, l, r, false, sp);
            }
        }
        if !matches!(op, In | NotIn) {
            if let Some(r) = self.unlike(fx, op, &l, &r, sp)? {
                return Ok(r);
            }
        }
        match op {
            // type(a) is type(b): a type is known by its name here, and two equal names may lie at two places
            Is | IsNot if [&l, &r].into_iter().any(|v| matches!(v.k, TX::Op("typename", _)) || self.adt(v.ty).is_some_and(|(k, _)| k == self.prelude_class("_TypeOf"))) => {
                return self.compare(fx, if op == Is { Eq } else { Ne }, l, r, sp);
            }
            Is | IsNot => {
                let ok = matches!(self.t.k(l.ty), TyK::Bool | TyK::Opt(_) | TyK::Adt(..) | TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::Str);
                if !ok {
                    return Err(Error::new(sp, "'is' compares identity").hint("use '=='"));
                }
                let (l, r) = self.unify_pair(fx, l, r, op, sp)?;
                let e = te(TX::Cmp(Is, bx(l), bx(r)), BOOL, sp);
                return Ok(if op == Is { e } else { not(e) });
            }
            In | NotIn => {
                let e = self.contains(fx, l, r, sp)?;
                return Ok(if op == In { e } else { not(e) });
            }
            _ => {}
        }
        if let (Some(a), Some(b)) = (self.view(&l), self.view(&r)) {
            if a == b {
                return self.compare_views(fx, op, l, r, a, sp);
            }
        }
        // a named tuple and a plain one
        if self.is_named(l.ty) && matches!(self.t.k(r.ty), TyK::Tuple(_)) {
            let l = self.as_tuple(fx, l)?;
            return self.compare(fx, op, l, r, sp);
        }
        if self.is_named(r.ty) && matches!(self.t.k(l.ty), TyK::Tuple(_)) {
            let r = self.as_tuple(fx, r)?;
            return self.compare(fx, op, l, r, sp);
        }
        for (x, y, left) in [(&l, &r, true), (&r, &l, false)] {
            // tuple(xs) == (1, 2)
            if self.is_vartuple(x.ty).is_none() || !(matches!(self.t.k(y.ty), TyK::Tuple(_)) || self.is_named(y.ty)) {
                continue;
            }
            let (x, y) = (x.clone(), self.as_tuple(fx, y.clone())?);
            let ty = x.ty;
            return self.with_temp(fx, x, |c, fx, x| c.with_temp(fx, y, |c, fx, y| match c.convert_use(fx, y, ty)? {
                Ok(y) => if left { c.compare(fx, op, x, y, sp) } else { c.compare(fx, op, y, x, sp) },
                Err(_) if matches!(op, Eq | Ne) => Ok(te(TX::Bool(op == Ne), BOOL, sp)),
                Err(y) => Err(c.mismatch(&y, ty, "this comparison")),
            }));
        }
        if let Some(v) = self.compare_objects(fx, op, &l, &r, sp)? {
            return if matches!(self.t.k(v.ty), TyK::Unit) { self.truthy(fx, v) } else { Ok(v) };
        }
        if self.adt(l.ty).is_some() {
            let (m, swap, neg): (&[(&str, bool, bool)], _, _) = match op {
                Eq => (&[("__eq__", false, false)], 0, 0),
                Ne => (&[("__ne__", false, false), ("__eq__", false, true)], 0, 0),
                Lt => (&[("__lt__", false, false), ("__gt__", true, false)], 0, 0),
                Gt => (&[("__gt__", false, false), ("__lt__", true, false)], 0, 0),
                Le => (&[("__le__", false, false), ("__gt__", false, true), ("__lt__", true, true)], 0, 0),
                _ => (&[("__ge__", false, false), ("__lt__", false, true), ("__gt__", true, true)], 0, 0),
            };
            let _ = (swap, neg);
            for (name, swap, neg) in m {
                if self.find_method(l.ty, name)?.is_some() {
                    let v = if *swap { self.with_temp(fx, l, |c, fx, l| c.with_temp(fx, r, |c, fx, r| c.method_call_te(fx, r, name, vec![l], sp)))? } else { self.method_call_te(fx, l, name, vec![r], sp)? };
                    // a comparison may give any value, such as an array of bools
                    if !neg && self.t.sh(v.ty) != BOOL && !matches!(self.t.k(v.ty), TyK::Unit) {
                        return Ok(v);
                    }
                    let v = self.truthy(fx, v)?;
                    return Ok(if *neg { not(v) } else { v });
                }
            }
        }
        if self.adt(r.ty).is_some() && self.adt(l.ty).is_none() && !matches!(self.t.k(l.ty), TyK::Opt(_)) {
            let m = match op.flip() {
                Eq | Ne => "__eq__",
                Lt => "__lt__",
                Le => "__le__",
                Gt => "__gt__",
                _ => "__ge__",
            };
            if self.find_method(r.ty, m)?.is_some() || self.only_below(r.ty, m) {
                return self.with_temp(fx, l, |c, fx, l| c.with_temp(fx, r, |c, fx, r| c.compare(fx, op.flip(), r, l, sp)));
            }
        }
        if let (TyK::Set(_), TyK::Set(_), CmpOp::Lt | CmpOp::Le | CmpOp::Gt | CmpOp::Ge) = (self.t.k(l.ty), self.t.k(r.ty), op) {
            // subset and superset
            return self.with_temp(fx, l, |c, fx, l| {
                c.with_temp(fx, r, |c, fx, r| {
                    let (a, b) = if matches!(op, CmpOp::Lt | CmpOp::Le) { (l, r) } else { (r, l) };
                    let e = c.method_call_or_builtin(fx, a.clone(), "issubset", b.clone(), sp)?;
                    if matches!(op, CmpOp::Le | CmpOp::Ge) {
                        return Ok(e);
                    }
                    let n = [a, b].map(|x| bx(te(TX::Op("len", vec![x]), INT, sp)));
                    let [m, n] = n;
                    Ok(te(TX::And(bx(e), bx(te(TX::Cmp(CmpOp::Lt, m, n), BOOL, sp))), BOOL, sp))
                })
            });
        }
        if self.t.is_num(l.ty) || self.t.is_num(r.ty) {
            let (l, r) = (self.bool_to_int(l), self.bool_to_int(r));
            if self.t.is_num(l.ty) && self.t.is_num(r.ty) {
                // Constants adapt; otherwise mixed comparisons convert at run time.
                if is_const(&l) != is_const(&r) {
                    self.num_type(&l, &r, sp)?;
                }
                return Ok(te(TX::Cmp(op, bx(l), bx(r)), BOOL, sp));
            }
            return self.cmp_general(fx, op, l, r, sp);
        }
        self.cmp_general(fx, op, l, r, sp)
    }

    fn unify_pair(&mut self, fx: &Fx, l: TE, r: TE, op: CmpOp, sp: Span) -> Res<(TE, TE)> {
        let (a, b) = (l.ty, r.ty);
        match self.join(a, b)? {
            Some(j) => Ok((self.coerce_use(fx, l, j, "this comparison")?, self.coerce_use(fx, r, j, "this comparison")?)),
            None => {
                let e = Error::new(sp, format!("cannot compare {} {} {}", self.t.show(a), op.symbol(), self.t.show(b)));
                Err(match (self.t.k(a), self.t.k(b)) {
                    (TyK::Str, TyK::Item(_)) | (TyK::Item(_), TyK::Str) => e.hint("use isinstance(x, int), or compare with the name: type(x) == \"int\""),
                    (TyK::Str, TyK::Int(_) | TyK::Var(_)) | (TyK::Int(_) | TyK::Var(_), TyK::Str) => e.hint("convert first: int(s) or str(n)"),
                    _ => e,
                })
            }
        }
    }

    fn cmp_general(&mut self, fx: &mut Fx, op: CmpOp, l: TE, r: TE, sp: Span) -> Res<TE> {
        let order = !matches!(op, CmpOp::Eq | CmpOp::Ne);
        if order {
            let how = || format!("'{}' not supported between instances of '{}' and '{}'", op.symbol(), self.python_name(l.ty), self.python_name(r.ty));
            let (how, how2) = (Use::Text(how()), Use::Text(how()));
            if let Some(l) = self.given(fx, &l, how) {
                return self.compare(fx, op, l, r, sp);
            }
            if let (false, Some(r)) = (matches!(self.t.k(l.ty), TyK::Opt(_)), self.given(fx, &r, how2)) {
                return self.compare(fx, op, l, r, sp);
            }
            for x in [&l, &r] {
                if matches!(self.t.k(x.ty), TyK::Opt(_)) {
                    return Err(Error::new(x.sp, format!("cannot order {}: it may be None", self.t.show(x.ty))).hint("check it first, or use 'x!'"));
                }
            }
        }
        if !order && self.join(l.ty, r.ty)?.is_none() {
            // In a template, or in a loop over values of different types, x == 1 is just not true for a text. Elsewhere it is a mistake.
            let def = &self.insts[fx.inst as usize].def;
            let vague = fx.uneven > 0 || def.params.iter().any(|p| p.ty.is_none() && p.name != "self");
            if vague && !matches!((self.t.k(l.ty), self.t.k(r.ty)), (TyK::Item(_), _) | (_, TyK::Item(_))) {
                let sides = vec![TS { k: SX::Expr(l), sp }, TS { k: SX::Expr(r), sp }];
                return Ok(te(TX::Block(sides, bx(te(TX::Bool(op == CmpOp::Ne), BOOL, sp))), BOOL, sp));
            }
        }
        let (l, r) = self.unify_pair(fx, l, r, op, sp)?;
        self.need(if order { Need::Less } else { Need::Eq }, l.ty, sp);
        Ok(te(TX::Cmp(op, bx(l), bx(r)), BOOL, sp))
    }

    /// Is `v` an int of another size where an element of bytes belongs? As in Python it is taken, and has to be from 0 to 255 when the program runs.
    pub fn is_int_for_byte(&self, elem: Ty, v: &TE) -> bool {
        self.t.sh(elem) == U8 && matches!(self.t.k(v.ty), TyK::Int(k) if *k != IntK::U8)
    }
    pub fn int_as_byte(&mut self, fx: &mut Fx, v: TE) -> Res<TE> {
        let sp = v.sp;
        if self.small_range(&v).is_some_and(|(lo, hi)| lo >= 0 && hi <= 255) {
            return Ok(te(TX::Num(bx(v)), U8, sp)); // nothing to check, so that a loop over it can become vectors
        }
        let v = if self.t.sh(v.ty) == INT { v } else { te(TX::Num(bx(v)), INT, sp) };
        let mut pre = vec![];
        let names = fx.names.clone();
        let x = self.bind(fx, v, &mut pre)?;
        let r = self.template(fx, "byte(x)", &[("x", x), ("byte", name_expr("!_byte", sp))], None, sp)?;
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }
    /// The same for a list of ints that goes into bytes; None: it is no such list
    pub fn ints_as_bytes(&mut self, fx: &mut Fx, elem: Ty, v: &TE) -> Res<Option<TE>> {
        let ints = self.t.sh(elem) == U8 && matches!(self.t.k(v.ty), TyK::List(x) if matches!(self.t.k(self.t.sh(*x)), TyK::Int(k) if *k != IntK::U8));
        if !ints {
            return Ok(None);
        }
        let sp = v.sp;
        let mut pre = vec![];
        let names = fx.names.clone();
        let it = self.bind(fx, v.clone(), &mut pre)?;
        let r = self.template(fx, "[byte(int(_x)) for _x in it]", &[("it", it), ("byte", name_expr("!_byte", sp))], None, sp)?;
        fx.leave_names(names);
        Ok(Some(self.wrap_pre(pre, r)))
    }
    /// The least and the greatest value that an integer expression can have, as far as its form says so: x & 255, 65 + i % 26
    fn small_range(&self, e: &TE) -> Option<(i128, i128)> {
        let of_type = match self.t.k(e.ty) {
            TyK::Int(k) if !matches!(k, IntK::I64 | IntK::U64) => Some(k.range()),
            TyK::Bool => Some((0, 1)),
            _ => None,
        };
        let one = |e: &TE| match self.small_range(e) {
            Some((a, b)) if a == b => Some(a),
            _ => None,
        };
        let of_form = match &e.k {
            TX::Int(n) => Some((*n, *n)),
            TX::Num(x) if self.t.is_int(x.ty) || self.t.sh(x.ty) == BOOL => self.small_range(x),
            TX::Bin(BinOp::And, a, b) => one(a).or(one(b)).filter(|c| *c >= 0).map(|c| (0, c)),
            TX::Bin(BinOp::Mod, _, b) => one(b).filter(|c| *c > 0).map(|c| (0, c - 1)),
            TX::Bin(BinOp::Shr, a, b) => self.small_range(a).zip(one(b).filter(|c| (0..64).contains(c))).map(|((lo, hi), c)| (lo >> c, hi >> c)),
            TX::Bin(op @ (BinOp::Add | BinOp::Sub | BinOp::Mul), a, b) => self.small_range(a).zip(self.small_range(b)).and_then(|((a, b), (c, d))| {
                let all = match op {
                    BinOp::Add => [a + c, b + d, a + c, b + d],
                    BinOp::Sub => [a - d, b - c, a - d, b - c],
                    _ => [a.checked_mul(c)?, a.checked_mul(d)?, b.checked_mul(c)?, b.checked_mul(d)?],
                };
                Some((*all.iter().min()?, *all.iter().max()?)).filter(|r| r.0 > -(1 << 62) && r.1 < 1 << 62)
            }),
            TX::Cond(_, a, b) => self.small_range(a).zip(self.small_range(b)).map(|((a, b), (c, d))| (a.min(c), b.max(d))),
            _ => None,
        };
        of_form.or(of_type)
    }
    fn contains(&mut self, fx: &mut Fx, l: TE, r: TE, sp: Span) -> Res<TE> {
        let kind = self.t.k(r.ty).clone();
        // `None in row`: each element may be None or not, whatever else it is
        if matches!(l.k, TX::None) {
            match &kind {
                TyK::Tuple(items) => {
                    let items = items.clone();
                    return self.with_temp(fx, r, |c, fx, r| {
                        let mut any = te(TX::Bool(false), BOOL, sp);
                        for (i, ty) in items.iter().enumerate() {
                            let x = te(TX::TupleGet(bx(r.clone()), i as u32), *ty, sp);
                            let e = if c.json_or_none(*ty) { c.json_none(fx, x, sp)? } else if matches!(c.t.k(*ty), TyK::Opt(_)) { te(TX::IsNone(bx(x)), BOOL, sp) } else { continue };
                            any = if matches!(any.k, TX::Bool(_)) { e } else { te(TX::Or(bx(any), bx(e)), BOOL, sp) };
                        }
                        Ok(any)
                    });
                }
                TyK::List(t) | TyK::Iter(t) if self.json_or_none(*t) => {
                    let (mut pre, names) = (vec![], fx.names.clone());
                    let it = self.bind(fx, r, &mut pre)?;
                    let v = self.template(fx, "_r = False\nfor _y in it:\n    if _y is None:\n        _r = True\n        break\n_r", &[("it", it)], None, sp)?;
                    fx.leave_names(names);
                    return Ok(self.wrap_pre(pre, v));
                }
                TyK::List(t) | TyK::Set(t) | TyK::Dict(t, _) if self.from_python(fx.module) && (self.t.is_int_lit(*t) || !matches!(self.t.k(*t), TyK::Opt(_) | TyK::Var(_) | TyK::Py)) && !self.is_json(*t) => {
                    let pre = if matches!(r.k, TX::Local(_) | TX::Global { .. }) { vec![] } else { vec![TS { k: SX::Expr(r), sp }] };
                    return Ok(self.wrap_pre(pre, te(TX::Bool(false), BOOL, sp)));
                }
                _ => {}
            }
        }
        // a value of a document that may be missing, in a list of them: None is null there
        if matches!(kind, TyK::List(t) if self.is_json(t)) && self.json_or_none(l.ty) && !self.is_json(l.ty) {
            let l = self.json_plain(fx, l, sp)?;
            return self.contains(fx, l, r, sp);
        }
        if let (TyK::List(t), true) = (&kind, self.plain_or_none(l.ty)) {
            if self.is_json(*t) {
                let l = self.plain_json(fx, l, *t, sp)?;
                return self.contains(fx, l, r, sp);
            }
        }
        let in_bytes = matches!(kind, TyK::List(t) if self.t.sh(t) == U8);
        if in_bytes && self.t.is_int_lit(l.ty) && !matches!(l.k, TX::Int(0..=255)) {
            self.t.settle(l.ty);
        }
        if in_bytes && matches!(self.t.k(l.ty), TyK::Int(k) if *k != IntK::U8) {
            // c in b"+-" for an int, which has to be a byte
            let l = self.int_as_byte(fx, l)?;
            return self.contains(fx, l, r, sp);
        }
        if let (TyK::Opt(x), TyK::List(t) | TyK::Set(t) | TyK::Dict(t, _)) = (self.t.k(l.ty).clone(), &kind) {
            if !matches!(self.t.k(*t), TyK::Opt(_) | TyK::Var(_) | TyK::Py) {
                // `self.head in nodes`: None is in no list whose elements cannot be None
                return self.with_temp(fx, l, |c, fx, l| {
                    c.with_temp(fx, r, |c, fx, r| {
                        let none = te(TX::IsNone(bx(l.clone())), BOOL, sp);
                        let inside = c.contains(fx, te(TX::Unwrap(bx(l), false), x, sp), r, sp)?;
                        Ok(te(TX::And(bx(te(TX::Not(bx(none)), BOOL, sp)), bx(inside)), BOOL, sp))
                    })
                });
            }
        }
        if in_bytes && matches!(self.t.k(l.ty), TyK::List(t) if self.t.sh(*t) == U8) {
            // b"ab" in data
            let Some(Sym::Func(d)) = self.modules[self.prelude].names.get("_bytes_in").cloned() else { panic!("prelude lacks _bytes_in") };
            return self.call_def(fx, &d, self.prelude, None, super::calls::te_args(vec![l, r]), None, sp);
        }
        let (elem, name, need) = match kind {
            TyK::List(t) => (t, "in.list", Need::Eq),
            TyK::Set(t) => (t, "in.set", Need::Hash),
            TyK::Dict(t, _) => (t, "in.dict", Need::Hash),
            TyK::Str => (STR, "in.str", Need::Eq),
            TyK::Adt(..) if self.find_method(r.ty, "__contains__")?.is_some() || self.only_below(r.ty, "__contains__") && self.find_method(r.ty, "__iter__")?.is_some() => {
                // x in box: x is evaluated first
                let mut pre = vec![];
                let l = if self.comes_first(fx, &l, &[&r]) { self.before(fx, l, &mut pre)? } else { l };
                let v = if self.only_below(r.ty, "__contains__") { self.send(fx, r, "$in", vec![l], sp)? } else { self.method_call_te(fx, r, "__contains__", vec![l], sp)? };
                let v = self.truthy(fx, v)?;
                return Ok(self.wrap_pre(pre, v));
            }
            TyK::Iter(_) | TyK::Adt(..) if matches!(kind, TyK::Iter(_)) || self.find_method(r.ty, "__iter__")?.is_some() => {
                let mut pre = vec![];
                let names = fx.names.clone();
                let x = self.bind(fx, l, &mut pre)?;
                let it = self.bind(fx, r, &mut pre)?;
                let r = self.template(fx, "_r = False\nfor _y in it:\n    if _y == x:\n        _r = True\n        break\n_r", &[("x", x), ("it", it)], None, sp)?;
                fx.leave_names(names);
                return Ok(self.wrap_pre(pre, r));
            }
            TyK::Tuple(items) => {
                // x in (a, b, c) stored in a variable
                return self.with_temp(fx, l, |c, fx, l| {
                    c.with_temp(fx, r, |c, fx, r| {
                        let mut acc: Option<TE> = None;
                        for (i, ty) in items.iter().enumerate() {
                            if !c.may_equal(l.ty, *ty)? {
                                continue;
                            }
                            let x = te(TX::TupleGet(bx(r.clone()), i as u32), *ty, sp);
                            fx.uneven += 1;
                            let e = c.equals_element(fx, l.clone(), x, sp);
                            fx.uneven -= 1;
                            let e = e?;
                            acc = Some(match acc {
                                Some(a) => te(TX::Or(bx(a), bx(e)), BOOL, sp),
                                None => e,
                            });
                        }
                        Ok(acc.unwrap_or(te(TX::Bool(false), BOOL, sp)))
                    })
                });
            }
            _ => {
                if let Some(r) = self.given(fx, &r, Use::Text("argument of type 'NoneType' is not iterable".into())) {
                    return self.contains(fx, l, r, sp);
                }
                let e = Error::new(sp, format!("'in' does not work on {}", self.t.show(r.ty)));
                return Err(if matches!(kind, TyK::Opt(_)) { e.hint("the container may be None: check it first") } else { e });
            }
        };
        let l = self.coerce_use(fx, l, elem, "the value searched for")?;
        self.need(need, elem, sp);
        Ok(te(TX::Op(name, vec![l, r]), BOOL, sp))
    }

    // ---------------------------------------------------------------- attributes and indexing

    /// Resolves an expression that names a module, e.g. `os.path`.
    pub fn module_of(&self, fx: &Fx, e: &Expr) -> Option<ModId> {
        fn dotted(e: &Expr) -> Option<String> {
            match &e.kind {
                EK::Name(n) => Some(n.clone()),
                EK::Attr(b, n) => Some(format!("{}.{n}", dotted(b)?)),
                _ => None,
            }
        }
        // a chain of attributes asks this at every link: first what costs nothing
        let (mut root, mut depth) = (e, 0);
        while let EK::Attr(b, _) = &root.kind {
            (root, depth) = (b, depth + 1);
        }
        if depth > 64 || !matches!(&root.kind, EK::Name(n) if !fx.names.contains_key(n)) {
            return None;
        }
        let d = dotted(e)?;
        match self.lookup(fx.module, &d).or_else(|| self.lookup_dotted(fx.module, &d)) {
            Some(Sym::Module(m)) => Some(m),
            _ => None,
        }
    }
    /// Resolves an expression that names a class.
    pub fn class_of(&self, fx: &Fx, e: &Expr) -> Option<u32> {
        match &e.kind {
            EK::Name(n) if n.starts_with("$class") => n[6..].parse().ok(),
            EK::Name(n) if !fx.names.contains_key(n) => match self.lookup(fx.module, n) {
                _ if fx.tparams.contains_key(n) => self.adt(fx.tparams[n]).map(|x| x.0),
                Some(Sym::Class(c)) => Some(c),
                _ => None,
            },
            EK::Attr(b, n) => {
                if let Some(c) = self.class_of(fx, b) {
                    // a class defined inside of another one
                    let hit = self.modules[self.classes[c as usize].module].names.get(&format!("{}.{n}", self.class_def(c).name));
                    return if let Some(Sym::Class(c)) = hit { Some(*c) } else { None };
                }
                match self.lookup_member(self.module_of(fx, b)?, n) {
                    Some(Sym::Class(c)) => Some(c),
                    _ => None,
                }
            }
            _ => None,
        }
    }
    /// A public member of a module (the prelude does not leak through).
    pub fn lookup_member(&self, m: ModId, n: &str) -> Option<Sym> {
        if !self.modules[m].names.contains_key(n) {
            return None;
        }
        self.lookup(m, n)
    }

    fn attr(&mut self, fx: &mut Fx, whole: &Expr, b: &Expr, n: &str, want: Option<Ty>) -> Res<TE> {
        let sp = whole.span;
        if let EK::Call(s, a) = &b.kind {
            if a.len() == 1 && n == "__name__" && matches!(&s.kind, EK::Name(n) if n == "type" && !fx.names.contains_key(n)) {
                let v = self.value(fx, b, None)?; // type(x).__name__: type(x) is the name for a value of Cypra
                if matches!(v.k, TX::Op("typename", _)) {
                    return self.member(fx, v, "__name__", sp);
                }
                if self.t.sh(v.ty) == STR {
                    return Ok(v);
                }
            }
            if a.is_empty() && matches!(&s.kind, EK::Name(n) if n == "super") {
                let parent = match fx.self_ty {
                    Some(t) => {
                        let ci = self.class_inst(t)?;
                        self.class_insts[ci].parent
                    }
                    None => None,
                };
                if let Some(p) = parent {
                    if self.find_method(p, n)?.is_some_and(|m| m.def.has_decorator("property")) {
                        return self.super_call(fx, n, &[], want, sp);
                    }
                    if self.find_method(p, n)?.is_none() {
                        // the attribute of the class above, not the one that hides it
                        let (c, _) = self.adt(p).unwrap();
                        if let Some(v) = self.class_var(fx, c, n, sp)? {
                            return Ok(v);
                        }
                        let mut at = Some(c);
                        while let Some(k) = at {
                            if self.class_def(k).fields.iter().any(|f| f.name == n && f.default.is_some()) {
                                return self.class_member(fx, k, n, want, sp);
                            }
                            at = self.base_of(k);
                        }
                        return self.raises(fx, vec![], "AttributeError", format!("'super' object has no attribute '{n}'"), sp);
                    }
                }
                return Err(Error::new(sp, format!("super().{n} can only be called here")).hint(format!("write super().{n}(...)")));
            }
        }
        if let Some(m) = self.module_of(fx, b) {
            return match self.lookup_member(m, n) {
                Some(s) => self.sym_value(fx, s, n, sp, want),
                None => {
                    let e = Error::new(sp, format!("module '{}' has no '{n}'", self.modules[m].name));
                    let names: Vec<String> = self.modules[m].names.keys().cloned().collect();
                    Err(match closest(n, &names) {
                        Some(c) => e.hint(format!("did you mean '{c}'?")),
                        None => e,
                    })
                }
            };
        }
        if let Some(c) = self.class_of(fx, b) {
            if let Some(v) = self.class_var(fx, c, n, sp)? {
                return Ok(self.narrow_path(fx, whole, v));
            }
            return self.class_member(fx, c, n, want, sp);
        }
        // type(x).n and x.__class__.n: what the class of x has under this name
        let object = match &b.kind {
            EK::Call(f, a) if a.len() == 1 && matches!(&f.kind, EK::Name(n) if n == "type" && !fx.names.contains_key(n)) => Some(&a[0].value),
            EK::Attr(x, k) if k == "__class__" => Some(&**x),
            _ => None,
        };
        if let (Some(x), false) = (object, n.starts_with("__")) {
            let v = self.value(fx, x, None)?;
            if let Some(r) = self.of_class(fx, v.clone(), n, sp)? {
                return Ok(r);
            }
            if self.adt(v.ty).is_some() {
                return self.member(fx, v, n, sp);
            }
        }
        if self.builtin_type_name(fx, b) {
            // `key=str.lower`
            let p = Param { name: "$x".into(), ty: None, default: None, star: false, only: 0, span: sp };
            let call = call_method(name_expr("$x", sp), n, vec![]);
            let f = FuncDef {
                name: n.to_string(), tparams: vec![], params: vec![p], ret: None, body: Some(vec![Stmt { kind: SK::Return(Some(call)), span: sp }]),
                decorators: vec![], is_gen: false, is_lambda: true, ext: None, span: sp,
            };
            return self.make_item(fx, &Rc::new(f), sp);
        }
        // `self.x` inside __init__ does not make self escape
        if let (Some(ty), EK::Name(_)) = (fx.init_of, &b.kind) {
            if self.path(fx, b).as_deref() == Some("L0") {
                let ci = self.class_inst(ty)?;
                let place = self.class_insts[ci].fields.iter().rposition(|f| f.name == n);
                let c = self.class_insts[ci].def;
                // an attribute of the class is seen until the object has its own, and a property of a subclass hides the field
                let hidden = place.is_some_and(|i| {
                    let unset = !fx.flow.assigned.contains(&Var::F(i as u32)) && self.class_vars().iter().any(|x| x.1 == n && self.derives(c, x.0));
                    if unset {
                        self.class_insts[ci].fields[i].late = true;
                    }
                    unset || self.property_below(ty, n)
                });
                if let Some(i) = place.filter(|_| !hidden) {
                    // a late field may be missing: reading it is checked when the program runs
                    let late = self.class_insts[ci].fields[i].late;
                    if !fx.flow.assigned.contains(&Var::F(i as u32)) && !fx.self_escaped && !fx.flow.dead && !late {
                        return Err(Error::new(sp, format!("field '{n}' is read before it is set")).note("declared here", self.class_insts[ci].fields[i].span));
                    }
                    if !fx.flow.assigned.contains(&Var::F(i as u32)) && !late {
                        self.escape_self(fx, sp)?;
                    }
                    let base = self.local(fx, 0, b.span);
                    let v = te(TX::Field(bx(base), i as u32, false), self.class_insts[ci].fields[i].ty, sp);
                    return Ok(self.narrow_path(fx, whole, v));
                }
            }
        }
        let v = self.value(fx, b, None)?;
        // `if hasattr(x, "n"): x.n` where only classes below the type of x have it
        if self.was_asked(fx, b, n) && (self.name_below(v.ty, n) || self.asks(fx, v.ty)) && !self.has_name(v.ty, n)? {
            return self.send(fx, v, &format!("$get {n}"), vec![], sp);
        }
        let v = self.still(v, n)?;
        let r = self.member(fx, v, n, sp)?;
        Ok(if matches!(r.k, TX::Field(..)) { self.narrow_path(fx, whole, r) } else { r })
    }

    /// `type(x) == int`, `type(x) is Dog`, `type(x) in (int, float)` as calls of isinstance. For a class also x and the class: a subclass does not count.
    fn type_test(&self, fx: &Fx, a: &Expr, op: CmpOp, b: &Expr, sp: Span) -> Option<(Expr, Option<(Expr, u32)>)> {
        let of = |e: &Expr| match &e.kind {
            EK::Call(f, v) if v.len() == 1 && matches!(&f.kind, EK::Name(n) if n == "type" && !fx.names.contains_key(n)) => Some(v[0].value.clone()),
            EK::Attr(x, n) if n == "__class__" => Some((**x).clone()),
            _ => None,
        };
        let x = of(a)?;
        let cmp = |op: CmpOp, t: &Expr| mk_expr(EK::Cmp(Box::new(a.clone()), vec![(op, t.clone())]), sp);
        match op {
            CmpOp::Ne | CmpOp::IsNot | CmpOp::NotIn => {
                let op = if op == CmpOp::NotIn { CmpOp::In } else { CmpOp::Eq };
                self.type_test(fx, a, op, b, sp)?;
                Some((mk_expr(EK::Not(Box::new(cmp(op, b))), sp), None))
            }
            CmpOp::In => {
                let (EK::Tuple(v) | EK::List(v) | EK::Set(v)) = &b.kind else { return None };
                for t in v {
                    self.type_test(fx, a, CmpOp::Eq, t, sp)?;
                }
                let mut it = v.iter().map(|t| cmp(CmpOp::Eq, t));
                let first = it.next()?;
                Some((it.fold(first, |l, r| mk_expr(EK::Or(Box::new(l), Box::new(r)), sp)), None))
            }
            CmpOp::Eq | CmpOp::Is => {
                let class = self.class_of(fx, b);
                let builtin = matches!(&b.kind, EK::Name(n) if matches!(n.as_str(), "int" | "float" | "str" | "bool" | "list" | "dict" | "set" | "tuple") && !fx.names.contains_key(n) && self.lookup(fx.module, n).is_none());
                let args = vec![Arg { name: None, star: false, value: x.clone() }, Arg { name: None, star: false, value: b.clone() }];
                let test = mk_expr(EK::Call(Box::new(name_expr("!isinstance", sp)), args.clone()), sp);
                let test = if builtin && matches!(&b.kind, EK::Name(n) if n == "int") {
                    // isinstance(True, int) holds, but type(True) is another type
                    let bool_too = vec![args[0].clone(), Arg { value: name_expr("!bool", b.span), ..args[1].clone() }];
                    let other = mk_expr(EK::Not(Box::new(mk_expr(EK::Call(Box::new(name_expr("!isinstance", sp)), bool_too), sp))), sp);
                    mk_expr(EK::And(Box::new(other), Box::new(test)), sp)
                } else {
                    test
                };
                if builtin { Some((test, None)) } else { class.map(|c| (test, Some((x, c)))) }
            }
            _ => None,
        }
    }

    pub fn builtin_type_name(&self, fx: &Fx, e: &Expr) -> bool {
        matches!(&e.kind, EK::Name(n) if n.starts_with('!') || matches!(n.as_str(), "str" | "list" | "dict" | "set" | "int" | "float" | "bytes" | "bytearray") && !fx.names.contains_key(n) && self.lookup(fx.module, n).is_none())
    }

    fn narrow_path(&mut self, fx: &Fx, e: &Expr, v: TE) -> TE {
        match self.path(fx, e).and_then(|p| fx.flow.narrow.get(&p).copied()) {
            Some(t) => self.narrowed(v, t, true),
            None => v,
        }
    }

    pub fn class_member(&mut self, fx: &mut Fx, c: u32, n: &str, want: Option<Ty>, sp: Span) -> Res<TE> {
        let def = self.class_def(c).clone();
        if n == "__name__" || n == "__qualname__" {
            return Ok(te(TX::Str(def.name.rsplit('.').next().unwrap().to_string()), STR, sp));
        }
        if n == "__doc__" {
            return Ok(match &def.doc {
                Some(d) => te(TX::Str(d.clone()), STR, sp),
                None => te(TX::None, self.t.opt(STR), sp),
            });
        }
        if n == "_fields" && def.named {
            let of_class = self.class_vars();
            let all = def.fields.iter().filter(|f| !of_class.contains(&(c, f.name.clone()))).map(|f| mk_expr(EK::Str(f.name.clone()), sp)).collect();
            return self.expr(fx, &mk_expr(EK::Tuple(all), sp), None);
        }
        if let Some(i) = def.variants.iter().position(|v| v.name == n) {
            if !def.variants[i].fields.is_empty() {
                return Err(Error::new(sp, format!("variant '{n}' needs its values")).hint(format!(
                    "write {}.{n}({})", def.name, def.variants[i].fields.iter().map(|f| f.0.clone()).collect::<Vec<_>>().join(", "))));
            }
            let ty = match want {
                Some(w) if self.adt(w).is_some_and(|(d, _)| d == c) => w,
                _ => {
                    let a = def.tparams.iter().map(|_| self.t.var(sp, "type argument")).collect();
                    self.t.mk(TyK::Adt(c, a))
                }
            };
            return Ok(te(TX::Variant(i as u32, vec![]), ty, sp));
        }
        let module = self.classes[c as usize].module;
        if let Some(f) = def.fields.iter().find(|f| f.name == n) {
            if let Some(d) = &f.default {
                let want = match &f.ty {
                    Some(t) => Some(self.resolve_type(t, module, &HashMap::new())?),
                    None => None,
                };
                return self.default_value(fx, d, module, &HashMap::new(), want, &format!("field '{n}'"));
            }
            return err(sp, format!("'{n}' is a field of {} objects, not of the class itself", def.name));
        }
        if let Some(m) = def.methods.iter().find(|m| m.name == n) {
            let i = match attrs::cls_name(m) {
                Some(cls) => {
                    let own = self.t.mk(TyK::Adt(c, vec![]));
                    self.items.push(Item { def: m.clone(), module, captures: vec![], tparams: HashMap::from([(cls.to_string(), own)]), bound: None, top_level: true, callee: None });
                    self.t.item_names.push(n.to_string());
                    self.items.len() as u32 - 1
                }
                None => self.top_item(m, module),
            };
            let ty = self.t.mk(TyK::Item(i));
            return Ok(te(TX::MakeItem(i, vec![]), ty, sp));
        }
        if let Some(b) = self.base_of(c) {
            return self.class_member(fx, b, n, want, sp);
        }
        if let Some(Sym::Class(k)) = self.modules[module].names.get(&format!("{}.{n}", def.name)).cloned() {
            return self.sym_value(fx, Sym::Class(k), n, sp, want);
        }
        let mut names: Vec<String> = def.variants.iter().map(|v| v.name.clone()).collect();
        names.extend(def.methods.iter().map(|m| m.name.clone()));
        let e = Error::new(sp, format!("'{}' has no '{n}'", def.name));
        Err(match closest(n, &names) {
            Some(c) => e.hint(format!("did you mean '{c}'?")),
            None => e,
        })
    }

    /// Checks an expression in another module's scope (parameter and field defaults).
    pub fn default_value(&mut self, fx: &mut Fx, d: &Expr, module: ModId, env: &HashMap<String, Ty>, want: Option<Ty>, what: &str) -> Res<TE> {
        let names = std::mem::take(&mut fx.names);
        let tparams = std::mem::replace(&mut fx.tparams, env.clone());
        let m = std::mem::replace(&mut fx.module, module);
        let was_module = fx.is_module;
        fx.is_module = was_module && m == module;
        self.default_depth += 1;
        if self.default_depth > 60 {
            return Err(Error::new(d.span, format!("the default of {what} creates itself endlessly")).hint("make the field optional ('T?') with the default None"));
        }
        let r = self.value(fx, d, want);
        self.default_depth -= 1;
        fx.is_module = was_module;
        fx.leave_names(names);
        fx.tparams = tparams;
        fx.module = m;
        let r = r?;
        match want {
            Some(w) => self.coerce(fx, r, w, what),
            None => Ok(r),
        }
    }

    /// `v.n` on an already evaluated value.
    pub fn member(&mut self, fx: &mut Fx, v: TE, n: &str, sp: Span) -> Res<TE> {
        if self.t.sh(v.ty) == NEVER {
            return Ok(v);
        }
        if n == "__name__" && matches!(v.k, TX::Op("typename", _)) {
            // type(x) is the name already, with type arguments
            let Some(Sym::Func(d)) = self.modules[self.prelude].names.get("_bare_name").cloned() else { return Ok(v) };
            return self.call_def(fx, &d, self.prelude, None, super::calls::te_args(vec![v]), None, sp);
        }
        if n == "__class__" && !self.is_py(v.ty) {
            return Ok(te(TX::Op("typename", vec![v]), STR, sp));
        }
        if self.is_py(v.ty) {
            return Ok(self.py_op("py.attr", vec![v, te(TX::Str(n.to_string()), STR, sp)], PY, sp));
        }
        match self.t.k(v.ty).clone() {
            TyK::Adt(c, _) => {
                let ci = self.class_inst(v.ty)?;
                let place = self.class_insts[ci].fields.iter().rposition(|f| f.name == n);
                // `except Exception as e: e.message`, where a class below has a `message` of its own
                if n == "message" && self.from_python(fx.module) && place.is_some_and(|i| self.modules[self.class_insts[ci].fields[i].module].is_std) && !self.exact(fx) && self.below(c).iter().any(|k| self.own_message(*k)) {
                    return self.send(fx, v, "$get message", vec![], sp);
                }
                if place.is_some() || self.class_vars().iter().any(|x| x.1 == n) {
                    // a property hides the field or attribute of a class above it
                    if self.property_first(v.ty, n)?.is_some() {
                        return self.method_call(fx, v, n, &[], None, sp);
                    }
                    if self.property_below(v.ty, n) && !self.exact(fx) {
                        return self.send(fx, v, &format!("$get {n}"), vec![], sp);
                    }
                }
                if let Some(i) = place {
                    let ty = self.class_insts[ci].fields[i].ty;
                    let late = self.class_insts[ci].fields[i].late;
                    let field = |v: TE| te(TX::Field(bx(v), i as u32, false), ty, sp);
                    // while the object has no such field, the attribute of its class is seen
                    if self.class_vars().iter().any(|x| x.1 == n && self.derives(c, x.0)) {
                        return self.with_temp(fx, v, |c, fx, v| {
                            let Some(x) = c.object_class_var(fx, &v, n, sp)? else { return Ok(field(v)) };
                            // (0.5 in the class and 1 in the object are two floats)
                            let Some(t) = c.join(ty, x.ty)? else { return Ok(field(v)) };
                            let (own, x) = (c.coerce(fx, field(v.clone()), t, "this attribute")?, c.coerce(fx, x, t, "this attribute")?);
                            let has = te(TX::Op("field.has", vec![field(v)]), BOOL, sp);
                            Ok(te(TX::Cond(bx(has), bx(own), bx(x)), t, sp))
                        });
                    }
                    if late && n != "__getattr__" && self.find_method(v.ty, "__getattr__")?.is_some() {
                        return self.with_temp(fx, v, |c, fx, v| {
                            let name = Arg { name: None, star: false, value: mk_expr(EK::Str(n.to_string()), sp) };
                            let x = c.method_call(fx, v.clone(), "__getattr__", &[name], None, sp)?;
                            Ok(match c.convert(Some(fx), x, ty)? {
                                Ok(x) => {
                                    let has = te(TX::Op("field.has", vec![field(v.clone())]), BOOL, sp);
                                    te(TX::Cond(bx(has), bx(field(v)), bx(x)), ty, sp)
                                }
                                Err(_) => field(v),
                            })
                        });
                    }
                    return Ok(field(v));
                }
                if let Some(x) = self.object_class_var(fx, &v, n, sp)? {
                    return Ok(x);
                }
                if n == "__dict__" && self.find_method(v.ty, n)?.is_none() {
                    let mut pre = vec![];
                    let me = self.bind(fx, v, &mut pre)?;
                    let r = self.builtin_call(fx, "__asdict", &[Arg { name: None, star: false, value: me }], None, sp)?;
                    return Ok(self.wrap_pre(pre, r));
                }
                if n == "_fields" && self.is_named(v.ty) {
                    return self.class_member(fx, c, n, None, sp);
                }
                if let Some(m) = self.find_method(v.ty, n)? {
                    if m.def.has_decorator("property") {
                        // a class below may have an attribute in its place
                        if self.attribute_below(v.ty, n) && !self.exact(fx) {
                            return self.send(fx, v, &format!("$get {n}"), vec![], sp);
                        }
                        return self.method_call(fx, v, n, &[], None, sp);
                    }
                    // bound method value
                    self.items.push(Item {
                        def: m.def.clone(), module: m.module, captures: vec![Capture::new("self".into(), v.ty, false)],
                        tparams: HashMap::new(), bound: Some(self.t.resolve(v.ty)), top_level: false, callee: None,
                    });
                    self.t.item_names.push(n.to_string());
                    let ty = self.t.mk(TyK::Item(self.items.len() as u32 - 1));
                    return Ok(te(TX::MakeItem(self.items.len() as u32 - 1, vec![v]), ty, sp));
                }
                if n != "__getattr__" && self.find_method(v.ty, "__getattr__")?.is_some() {
                    let name = Arg { name: None, star: false, value: mk_expr(EK::Str(n.to_string()), sp) };
                    return self.method_call(fx, v, "__getattr__", &[name], None, sp);
                }
                let mut names: Vec<String> = self.class_insts[ci].fields.iter().map(|f| f.name.clone()).collect();
                names.extend(self.class_def(c).methods.iter().map(|m| m.name.clone()));
                let e = Error::new(sp, format!("{} has no attribute '{n}'", self.t.show(v.ty)));
                Err(match closest(n, &names) {
                    Some(c) => e.hint(format!("did you mean '{c}'?")),
                    None => e,
                })
            }
            TyK::Opt(_) => {
                if let Some(v) = self.given(fx, &v, Use::Attr(n)) {
                    return self.member(fx, v, n, sp);
                }
                Err(Error::new(sp, format!("this value may be None, so '.{n}' is not safe"))
                    .hint(format!("check 'if x is not None:' first, or use 'x?.{n}' or 'x!.{n}'")))
            }
            // the attributes that numbers have in Python and the elements of arrays have in numpy
            k if (matches!(k, TyK::F64 | TyK::F32 | TyK::Bool) || self.t.is_int(v.ty)) && self.modules[self.prelude].names.contains_key(&format!("_attr_{n}")) => {
                let Some(Sym::Func(d)) = self.modules[self.prelude].names.get(&format!("_attr_{n}")).cloned() else { unreachable!() };
                // True.real is 1, but an element of an array of bools stays one: numpy has a type of its own for it
                let array = matches!(&v.k, TX::Call(i, _) if { let m = &self.modules[self.insts[*i as usize].module]; m.is_std && (m.name.starts_with("_np") || m.name == "numpy") });
                let v = if !array && matches!(n, "real" | "imag" | "numerator" | "denominator") { self.bool_to_int(v) } else { v };
                self.call_def(fx, &d, self.prelude, None, super::calls::te_args(vec![v]), None, sp)
            }
            TyK::File if self.modules[self.prelude].names.contains_key(&format!("_file_attr_{n}")) => {
                let Some(Sym::Func(d)) = self.modules[self.prelude].names.get(&format!("_file_attr_{n}")).cloned() else { unreachable!() };
                self.call_def(fx, &d, self.prelude, None, super::calls::te_args(vec![v]), None, sp)
            }
            TyK::Var(_) if self.t.is_var(v.ty) => Err(self.no_infer(v.ty, v.sp, "this value")),
            TyK::Item(i) if matches!(n, "__name__" | "__qualname__") => {
                let name = te(TX::Str(self.function_text(i, n).unwrap()), STR, sp);
                Ok(self.wrap_pre(self.for_its_effect(&v), name))
            }
            TyK::Item(i) if n == "__doc__" => {
                let text = match self.function_text(i, n) {
                    Some(s) => te(TX::Str(s), STR, sp),
                    None => te(TX::None, self.t.opt(STR), sp),
                };
                Ok(self.wrap_pre(self.for_its_effect(&v), text))
            }
            TyK::Item(i) if self.items[i as usize].callee.as_ref().is_some_and(|c| c.starts_with('$')) => {
                let c = self.items[i as usize].def.name.clone();
                Err(Error::new(sp, format!("this is the class {c}, not one of its objects")).hint(format!("create one with {c}(...)")))
            }
            k if matches!(n, "__getitem__" | "__contains__" | "__len__") && matches!(k, TyK::List(_) | TyK::Dict(..) | TyK::Str | TyK::Set(_)) => {
                // key=xs.__getitem__
                let mut pre = vec![];
                let recv = self.bind(fx, v, &mut pre)?;
                let x = name_expr("$a0", sp);
                let (count, body) = match n {
                    "__getitem__" => (1, EK::Index(Box::new(recv), Box::new(x))),
                    "__contains__" => (1, EK::Cmp(Box::new(x), vec![(CmpOp::In, recv)])),
                    _ => (0, EK::Call(Box::new(name_expr("!len", sp)), vec![Arg { name: None, star: false, value: recv }])),
                };
                let params = (0..count).map(|i| Param { name: format!("$a{i}"), ty: None, default: None, star: false, only: 0, span: sp }).collect();
                let f = FuncDef {
                    name: n.to_string(), tparams: vec![], params, ret: None, body: Some(vec![Stmt { kind: SK::Return(Some(mk_expr(body, sp))), span: sp }]),
                    decorators: vec![], is_gen: false, is_lambda: true, ext: None, span: sp,
                };
                let r = self.make_item(fx, &Rc::new(f), sp)?;
                Ok(self.wrap_pre(pre, r))
            }
            k if builtins::method_names(&k).contains(&n) => {
                // `key=d.get`, `each(xs.append)`: a small function that calls the method
                let mut pre = vec![];
                let recv = self.bind(fx, v, &mut pre)?;
                let args = |k: usize| (0..k).map(|i| name_expr(&format!("$a{i}"), sp)).collect::<Vec<_>>();
                let k = builtins::method_arity(&k, n);
                let params = (0..k).map(|i| Param { name: format!("$a{i}"), ty: None, default: None, star: false, only: 0, span: sp }).collect();
                let f = FuncDef {
                    name: n.to_string(), tparams: vec![], params, ret: None, body: Some(vec![Stmt { kind: SK::Return(Some(call_method(recv, n, args(k)))), span: sp }]),
                    decorators: vec![], is_gen: false, is_lambda: true, ext: None, span: sp,
                };
                let r = self.make_item(fx, &Rc::new(f), sp)?;
                Ok(self.wrap_pre(pre, r))
            }
            _ => {
                let e = Error::new(sp, format!("{} has no attribute '{n}'", self.t.show(v.ty)));
                Err(if builtins::method_names(self.t.k(v.ty)).contains(&n) { e.hint(format!("it is a method: call it with .{n}(...)")) } else {
                    match (self.t.k(v.ty), n) {
                        (TyK::List(_) | TyK::Str | TyK::Dict(..) | TyK::Set(_), "length" | "size" | "len" | "count") => e.hint("use len(x)"),
                        _ => e,
                    }
                })
            }
        }
    }

    /// The list with the elements of a tuple of numbers or texts that stands in the program, or that is the only value of a variable of a module
    fn written_tuple(&self, fx: &Fx, b: &Expr) -> Option<Expr> {
        let e = match &b.kind {
            EK::Name(n) if fx.names.contains_key(n) => return None,
            EK::Name(_) | EK::Attr(..) => self.module_constant(fx.module, b)?,
            _ => b.clone(),
        };
        let EK::Tuple(v) = e.kind else { return None };
        let number = |e: &Expr| matches!(e.kind, EK::Int(_) | EK::Float(_));
        let plain = v.iter().all(|x| number(x) || matches!(&x.kind, EK::Str(_)) || matches!(&x.kind, EK::Un(UnOp::Neg, y) if number(y)));
        plain.then(|| mk_expr(EK::List(v), b.span))
    }

    pub fn index(&mut self, fx: &mut Fx, b: &Expr, i: &Expr, sp: Span) -> Res<TE> {
        if let Some(c) = self.class_of(fx, b).filter(|c| self.class_def(*c).kind == ClassKind::Enum) {
            // Color["RED"]
            let ty = self.t.mk(TyK::Adt(c, vec![]));
            if let Some(m) = self.find_method(ty, "_from_name")? {
                return self.static_call(fx, &m, ty, calls::ast_args(&[Arg { name: None, star: false, value: i.clone() }]), None, sp);
            }
        }
        let v = self.value(fx, b, None)?;
        let v = self.taken(fx, v, Use::Is("is not subscriptable"));
        let v = self.as_tuple(fx, v)?;
        if self.is_py(v.ty) {
            let k = self.py_key(fx, i)?;
            return Ok(self.py_op("py.index", vec![v, k], PY, sp));
        }
        if let (EK::Tuple(parts), None) = (&i.kind, self.adt(v.ty)) {
            if let Some(p) = parts.iter().find(|p| matches!(&p.kind, EK::Call(f, _) if matches!(&f.kind, EK::Name(n) if n == "$slice"))) {
                return Err(Error::new(p.span, format!("{} has one dimension: it takes a single index or slice", self.t.show(v.ty))).hint("index the inner lists one by one: rows[i][a:b]"));
            }
        }
        match self.t.k(v.ty).clone() {
            TyK::List(t) => {
                let i = self.value(fx, i, Some(INT))?;
                // u64 does not become an int by itself; as an index it only has to be small enough
                let i = if matches!(self.t.k(i.ty), TyK::Int(IntK::U64)) { let s = i.sp; te(TX::Num(bx(i)), INT, s) } else { i };
                let i = self.coerce(fx, i, INT, "a list index")?;
                Ok(te(TX::Index(bx(v), bx(i)), t, sp))
            }
            TyK::Str => {
                let i = self.value(fx, i, Some(INT))?;
                let i = if matches!(self.t.k(i.ty), TyK::Int(IntK::U64)) { let s = i.sp; te(TX::Num(bx(i)), INT, s) } else { i };
                let i = self.coerce(fx, i, INT, "a string index")?;
                Ok(te(TX::Index(bx(v), bx(i)), STR, sp))
            }
            TyK::Dict(k, t) => {
                let i = self.value(fx, i, Some(k))?;
                let i = self.coerce_use(fx, i, k, "a key of this dict")?;
                Ok(te(TX::Index(bx(v), bx(i)), t, sp))
            }
            TyK::Tuple(items) => {
                let ix = self.value(fx, i, Some(INT))?;
                let named = match &i.kind {
                    EK::Name(n) if fx.names.contains_key(n) => None,
                    EK::Name(_) | EK::Attr(..) => self.module_constant(fx.module, i),
                    _ => None,
                };
                let named = named.and_then(|e| match e.kind {
                    EK::Int(v) => i64::try_from(v).ok(),
                    EK::Un(UnOp::Neg, x) => match x.kind {
                        EK::Int(v) => i64::try_from(v).ok().map(|v| -v),
                        _ => None,
                    },
                    _ => None,
                });
                let Some(k) = const_int(&ix).or(named) else {
                    if self.need_known(fx, &ix)? {
                        return self.stand_in(items.first().copied().unwrap_or(INT), sp);
                    }
                    let same = items.first().is_some_and(|a| items.iter().all(|b| self.t.show(*a) == self.t.show(*b)));
                    if same && items.len() <= 256 && self.t.is_int(ix.ty) {
                        // all elements have the same type: which one it is may be found while the program runs
                        let mut pre = vec![];
                        let names = fx.names.clone();
                        let n = items.len();
                        if let (Some(all), true) = (self.written_tuple(fx, b), n > 2 && !matches!(v.k, TX::Global { checked: true, .. })) {
                            // (31, 28, 31, 30)[m]: numbers or texts that stand in the program are a table
                            let all = self.value(fx, &all, None)?;
                            if matches!(self.t.k(all.ty), TyK::List(t) if self.t.sh(*t) == self.t.sh(items[0])) {
                                let ix = self.bind(fx, ix, &mut pre)?;
                                let at = self.template(fx, &format!("at(ix, {n})"), &[("ix", ix), ("at", name_expr("!_tuple_at", sp))], None, sp)?;
                                fx.leave_names(names);
                                return Ok(self.wrap_pre(pre, te(TX::Index(bx(all), bx(at)), items[0], sp)));
                            }
                        }
                        let (it, ix) = (self.bind(fx, v, &mut pre)?, self.bind(fx, ix, &mut pre)?);
                        let all: String = (0..n - 1).map(|k| format!("it[{k}] if _k == {k} else ")).collect();
                        let r = self.template(fx, &format!("_k = at(ix, {n})\n{all}it[{}]", n - 1), &[("it", it), ("ix", ix), ("at", name_expr("!_tuple_at", sp))], None, sp)?;
                        fx.leave_names(names);
                        return Ok(self.wrap_pre(pre, r));
                    }
                    return Err(Error::new(sp, "a tuple index must be a constant").hint("use a list if you need a variable index"));
                };
                let n = items.len() as i64;
                let k = if k < 0 { k + n } else { k };
                if k < 0 || k >= n {
                    return err(sp, format!("tuple index out of range: the tuple has {n} element(s)"));
                }
                Ok(te(TX::TupleGet(bx(v), k as u32), items[k as usize], sp))
            }
            TyK::Adt(..) if self.find_method(v.ty, "__getitem__")?.is_some() => {
                let mut pre = vec![];
                if let Some(r) = self.element(fx, v.clone(), i, false, &mut pre, sp)? {
                    return Ok(self.wrap_pre(pre, r));
                }
                let i = Arg { name: None, star: false, value: i.clone() };
                self.method_call(fx, v, "__getitem__", &[i], None, sp)
            }
            _ if self.no_length(fx, v.ty) => {
                let text = format!("'{}' object is not subscriptable", self.python_name(v.ty));
                let i = self.value(fx, i, None)?;
                self.raises(fx, vec![v, i], "TypeError", text, sp)
            }
            _ => Err(self.not_supported(&v, "be indexed")),
        }
    }

    // ---------------------------------------------------------------- comprehensions

    #[allow(clippy::too_many_arguments)]
    fn comprehension(
        &mut self, fx: &mut Fx, kind: CompKind, elt: &Expr, val: Option<&Expr>, clauses: &[CompFor], parallel: bool, want: Option<Ty>, sp: Span,
    ) -> Res<TE> {
        if parallel {
            return self.parallel_comp(fx, elt, clauses, want, sp);
        }
        if kind == CompKind::Gen {
            let list = want.is_some_and(|w| matches!(self.t.k(w), TyK::List(_)));
            if !list {
                return self.generator_expr(fx, elt, clauses, sp);
            }
        }
        let (parts, whole);
        let (elt, clauses) = if kind == CompKind::Gen {
            let mut c = clauses.to_vec();
            for (i, c) in c.iter_mut().enumerate() {
                if i > 0 {
                    c.iter = self.part(fx, &c.iter);
                }
                c.ifs.iter_mut().for_each(|x| *x = self.part(fx, x));
            }
            (parts, whole) = (c, self.part(fx, elt));
            (&whole, &parts[..])
        } else {
            (elt, clauses)
        };
        let n = self.fresh("c");
        let me = name_expr(&n, sp);
        let (init, leaf) = match kind {
            CompKind::List | CompKind::Gen => (EK::List(vec![]), SK::Expr(call_method(me.clone(), "append", vec![elt.clone()]))),
            CompKind::Set => (EK::Set(vec![]), SK::Expr(call_method(me.clone(), "add", vec![elt.clone()]))),
            CompKind::Dict => {
                let t = mk_expr(EK::Index(Box::new(me.clone()), Box::new(elt.clone())), elt.span);
                let mut calls = matches!(elt.kind, EK::Call(..));
                syntax::each_expr(elt, &mut |e| calls |= matches!(e.kind, EK::Call(..)));
                if calls {
                    // the key is evaluated before the value
                    let k = name_expr(&self.fresh("k"), elt.span);
                    let t = mk_expr(EK::Index(Box::new(me.clone()), Box::new(k.clone())), elt.span);
                    let both = [(k, elt.clone()), (t, val.unwrap().clone())].map(|(t, v)| Stmt { span: elt.span, kind: SK::Assign(vec![t], v) });
                    (EK::Dict(vec![]), SK::If(mk_expr(EK::Bool(true), elt.span), both.to_vec(), vec![]))
                } else {
                    (EK::Dict(vec![]), SK::Assign(vec![t], val.unwrap().clone()))
                }
            }
        };
        let body = nest(clauses, Stmt { kind: leaf, span: elt.span });
        let want = want.filter(|w| match (kind, self.t.k(*w)) {
            (CompKind::List | CompKind::Gen, TyK::List(_)) | (CompKind::Set, TyK::Set(_)) | (CompKind::Dict, TyK::Dict(..)) => true,
            _ => false,
        });
        let first = Stmt { kind: SK::Assign(vec![me.clone()], mk_expr(init, sp)), span: sp };
        // Fresh scope: loop variables of a comprehension never touch outer variables.
        let hidden: Vec<(String, Option<LocalId>)> = comp_names(clauses).into_iter().map(|n| (n.clone(), fx.names.remove(&n))).collect();
        let r = self.comp_block(fx, &[first, body], &me, want, sp, hidden, &clauses[0].iter);
        r
    }

    /// `[xs.append(x) for x in ys]` as a statement: nobody uses the list, so the calls need not return anything.
    pub fn comp_statement(&mut self, fx: &mut Fx, e: &Expr) -> Res<Option<TE>> {
        let EK::Comp { kind: CompKind::List, elt, clauses, parallel: false, .. } = &e.kind else { return Ok(None) };
        if !matches!(elt.kind, EK::Call(..)) {
            return Ok(None);
        }
        let me = name_expr(&self.fresh("c"), e.span);
        let body = nest(clauses, Stmt { kind: SK::Expr((**elt).clone()), span: elt.span });
        let first = Stmt { kind: SK::Assign(vec![me.clone()], mk_expr(EK::Int(0), e.span)), span: e.span };
        let hidden: Vec<(String, Option<LocalId>)> = comp_names(clauses).into_iter().map(|n| (n.clone(), fx.names.remove(&n))).collect();
        self.comp_block(fx, &[first, body], &me, None, e.span, hidden, &clauses[0].iter).map(Some)
    }

    /// A generator expression that is not consumed on the spot: a call of a hidden generator function. The variables it
    /// uses are passed as arguments, so it sees their values at this moment; when one of them may change later (a cell, see
    /// syntax::cell_names), the generator is a closure instead and reads them when it runs, as in Python.
    fn generator_expr(&mut self, fx: &mut Fx, elt: &Expr, clauses: &[CompFor], sp: Span) -> Res<TE> {
        let mut clauses = clauses.to_vec();
        let name = if std::mem::take(&mut self.iterator) { ITERATOR } else { "<generator>" };
        if self.lazy(&clauses[0].iter) {
            let (mut pre, names) = (vec![], fx.names.clone());
            clauses[0].iter = self.sources_now(fx, &clauses[0].iter, &mut pre)?;
            let r = self.generator_of(fx, name, elt, clauses, sp);
            fx.leave_names(names);
            return Ok(self.wrap_pre(pre, r?));
        }
        self.generator_of(fx, name, elt, clauses, sp)
    }
    /// `(x for x in zip(f(), g()))`: f and g are called when the generator is made, not when it is asked for its first element. The same for the calls in
    /// calls, and for the variables, which may be assigned again before it runs.
    pub fn sources_now(&mut self, fx: &mut Fx, e: &Expr, pre: &mut Vec<TS>) -> Res<Expr> {
        let sp = e.span;
        let own = |c: &Checker, fx: &Fx, n: &str| fx.names.contains_key(n) || c.lookup(fx.module, n).is_some();
        Ok(match &e.kind {
            _ if copies::is_literal(e) => e.clone(),
            EK::Comp { kind: CompKind::Gen, .. } => {
                let mut e = e.clone();
                if let EK::Comp { clauses, .. } = &mut e.kind {
                    clauses[0].iter = self.sources_now(fx, &clauses[0].iter, pre)?;
                }
                e
            }
            EK::Call(f, args) if self.lazy(e) && !args.iter().any(|a| a.star) && !matches!(&f.kind, EK::Name(n) if own(self, fx, n)) => {
                if let Some((p, gen)) = self.lazy_call(fx, e)? {
                    pre.extend(p);
                    return self.sources_now(fx, &gen, pre);
                }
                let mut args = args.clone();
                for a in &mut args {
                    a.value = self.sources_now(fx, &a.value, pre)?;
                }
                let f = match &f.kind {
                    EK::Attr(o, m) => {
                        // d.items() of a dict; another class makes its iterator now
                        let v = self.value(fx, o, None)?;
                        if !matches!(self.t.k(v.ty), TyK::Dict(..)) {
                            let v = self.value(fx, e, None)?;
                            return self.bind(fx, v, pre);
                        }
                        mk_expr(EK::Attr(Box::new(self.bind(fx, v, pre)?), m.clone()), sp)
                    }
                    _ => (**f).clone(),
                };
                mk_expr(EK::Call(Box::new(f), args), sp)
            }
            _ => {
                let v = self.value(fx, e, None)?;
                self.bind(fx, v, pre)?
            }
        })
    }
    fn generator_of(&mut self, fx: &mut Fx, name: &str, elt: &Expr, clauses: Vec<CompFor>, sp: Span) -> Res<TE> {
        let mut clauses = clauses;
        let mut args = vec![];
        let mut params = vec![];
        let param = |name: String| Param { name, ty: None, default: None, star: false, only: 0, span: sp };
        // `:=` inside assigns the variable of the enclosing function or module, as in Python
        let mut walrus: Vec<String> = vec![];
        let mut add = |n: &str| walrus.push(n.to_string());
        syntax::walruses(elt, &mut add);
        for (k, c) in clauses.iter().enumerate() {
            if k > 0 {
                syntax::walruses(&c.iter, &mut add);
            }
            c.ifs.iter().for_each(|i| syntax::walruses(i, &mut add));
        }
        walrus.sort();
        walrus.dedup();
        let probe = {
            let mut cs = clauses.clone();
            cs[0].iter = name_expr("<it>", sp);
            let body = nest(&cs, Stmt { kind: SK::Yield(Some(elt.clone())), span: elt.span });
            let f = FuncDef {
                name: name.into(), tparams: vec![], params: vec![param("<it>".into())], ret: None, body: Some(vec![body]), decorators: vec![],
                is_gen: true, is_lambda: true, ext: None, span: sp,
            };
            syntax::free_names(&f)
        };
        let shared = probe.iter().any(|n| fx.names.get(n).is_some_and(|&l| matches!(fx.locals[l as usize].store, Store::Cell | Store::EnvCell(_))));
        for n in walrus.iter().filter(|n| !fx.is_module && !fx.names.contains_key(*n) && !fx.globals.contains(*n)).cloned().collect::<Vec<_>>() {
            // the generator sets it when it runs, if at all
            fx.cells.insert(n.clone());
            fx.rebound.insert(n.clone());
            let ty = self.t.var(sp, "value");
            let l = self.declare(fx, &n, ty, sp);
            fx.stays.insert(l);
        }
        if shared || !walrus.is_empty() {
            // a closure that reads the variables when it runs; the first iterable is evaluated now
            args.push(self.value(fx, &clauses[0].iter, None)?);
            let n = self.fresh("it");
            clauses[0].iter = name_expr(&n, clauses[0].iter.span);
            let mut body = vec![];
            let (outer, global): (Vec<String>, Vec<String>) = walrus.into_iter().partition(|n| fx.names.contains_key(n));
            if !outer.is_empty() {
                body.push(Stmt { kind: SK::Nonlocal(outer), span: sp });
            }
            if !global.is_empty() {
                body.push(Stmt { kind: SK::Global(global), span: sp });
            }
            body.push(nest(&clauses, Stmt { kind: SK::Yield(Some(elt.clone())), span: elt.span }));
            let f = FuncDef {
                name: name.into(), tparams: vec![], params: vec![param(n)], ret: None, body: Some(body), decorators: vec![], is_gen: true,
                is_lambda: true, ext: None, span: sp,
            };
            let g = self.make_item(fx, &Rc::new(f), sp)?;
            return self.call_value_args(fx, g, calls::te_args(args), sp);
        }
        if !self.lazy(&clauses[0].iter) {
            // the first iterable is evaluated now
            args.push(self.value(fx, &clauses[0].iter, None)?);
            let n = self.fresh("it");
            clauses[0].iter = name_expr(&n, clauses[0].iter.span);
            params.push(param(n));
        }
        let body = nest(&clauses, Stmt { kind: SK::Yield(Some(elt.clone())), span: elt.span });
        let mut f = FuncDef {
            name: name.into(), tparams: vec![], params: vec![], ret: None, body: Some(vec![body]), decorators: vec![], is_gen: true,
            is_lambda: false, ext: None, span: sp,
        };
        let mut free: Vec<String> = syntax::free_names(&f).into_iter().filter(|n| fx.names.contains_key(n)).collect();
        free.sort();
        for n in free {
            args.push(self.value(fx, &name_expr(&n, sp), None)?);
            params.push(param(n));
        }
        f.params = params;
        self.call_def(fx, &Rc::new(f), fx.module, None, calls::te_args(args), None, sp)
    }

    #[allow(clippy::too_many_arguments)]
    fn comp_block(
        &mut self, fx: &mut Fx, stmts: &[Stmt], result: &Expr, want: Option<Ty>, sp: Span, hidden: Vec<(String, Option<LocalId>)>, first_iter: &Expr,
    ) -> Res<TE> {
        // The first iterable is evaluated in the outer scope: keep hidden names it mentions visible under an alias.
        let mut stmts = stmts.to_vec();
        let clash = hidden.iter().any(|(n, l)| l.is_some() && syntax::uses_name(first_iter, n));
        if clash {
            for (n, l) in &hidden {
                if let Some(l) = l {
                    fx.names.insert(n.clone(), *l);
                }
            }
            let v = self.value(fx, first_iter, None)?;
            let t = self.fresh("i");
            let pre = self.assign_local(fx, &t, None, v, sp)?;
            for (n, _) in &hidden {
                fx.names.remove(n);
            }
            if let SK::For { iter, .. } = &mut stmts[1].kind {
                *iter = name_expr(&t, first_iter.span);
            }
            let r = self.block_scoped(fx, &stmts, result, want, sp, &hidden)?;
            let ty = r.ty;
            return Ok(te(TX::Block(pre, bx(r)), ty, sp));
        }
        self.block_scoped(fx, &stmts, result, want, sp, &hidden)
    }

    fn block_scoped(&mut self, fx: &mut Fx, stmts: &[Stmt], result: &Expr, want: Option<Ty>, sp: Span, hidden: &[(String, Option<LocalId>)]) -> Res<TE> {
        // `:=` in a comprehension sets a variable of the code around it. Without a single round it has no value.
        let mut outer = vec![];
        syntax::walruses_in(stmts, &mut |n| outer.push(n.to_string()));
        outer.retain(|n| !n.starts_with(['$', '!']) && !hidden.iter().any(|h| h.0 == *n));
        // At module level the loop variables must become locals of the initialiser, not globals.
        let mut added = vec![];
        if fx.is_module {
            syntax::bindings(stmts, &mut |n| if !outer.iter().any(|x| x == n) { added.push(format!("!{n}")) });
            added.retain(|n| fx.globals.insert(n.clone()));
        }
        let r = self.block_expr(fx, stmts, result, want, sp);
        for n in added {
            fx.globals.remove(&n);
        }
        for (n, l) in hidden {
            match l {
                Some(l) => fx.names.insert(n.clone(), *l),
                None => fx.names.remove(n),
            };
        }
        r
    }

    /// `parallel [f(x) for x in xs]`: results are computed on all cores and collected in order.
    fn parallel_comp(&mut self, fx: &mut Fx, elt: &Expr, clauses: &[CompFor], want: Option<Ty>, sp: Span) -> Res<TE> {
        if clauses.len() != 1 || !clauses[0].ifs.is_empty() {
            return Err(Error::new(sp, "a parallel comprehension has one 'for' and no 'if'").hint("filter the list first"));
        }
        let (src, out, i) = (self.fresh("src"), self.fresh("out"), self.fresh("i"));
        let nm = |s: &str| name_expr(s, sp);
        let call = |f: &str, a: Vec<Expr>| mk_expr(EK::Call(Box::new(nm(f)), a.into_iter().map(|value| Arg { name: None, star: false, value }).collect()), sp);
        let item = mk_expr(EK::Index(Box::new(nm(&src)), Box::new(nm(&i))), sp);
        // Element type: check one evaluation in a throw-away scope.
        let source = self.value(fx, &call("list", vec![clauses[0].iter.clone()]), None)?;
        let mut pre = self.assign_local(fx, &src, None, source, sp)?;
        let hidden: Vec<(String, Option<LocalId>)> = comp_names(clauses).into_iter().map(|n| (n.clone(), fx.names.remove(&n))).collect();
        let (was_mod, flow, names) = (fx.is_module, fx.flow.clone(), fx.names.clone());
        let probe = [Stmt { kind: SK::Assign(vec![clauses[0].target.clone()], mk_expr(EK::Index(Box::new(nm(&src)), Box::new(mk_expr(EK::Int(0), sp))), sp)), span: sp }];
        let hint = want.and_then(|w| if let TyK::List(t) = self.t.k(w) { Some(*t) } else { None });
        for n in comp_names(clauses) {
            fx.globals.insert(format!("!{n}"));
        }
        let mut sink = vec![];
        self.stmt(fx, &probe[0], &mut sink)?;
        let one = self.value(fx, elt, hint)?;
        let ety = self.t.settle(hint.filter(|h| !self.t.is_var(*h)).unwrap_or(one.ty));
        fx.flow = flow;
        fx.names = names;
        let _ = was_mod;
        let lt = self.t.list(ety);
        let boxed = self.has_refs(ety)?;
        let n_expr = call("len", vec![nm(&src)]);
        let len = self.value(fx, &n_expr, None)?;
        let len = self.coerce(fx, len, INT, "length")?;
        if !boxed {
            let zero = te(TX::Op("list.zeroed", vec![len.clone()]), lt, sp);
            pre.extend(self.assign_local(fx, &out, None, zero, sp)?);
        } else {
            let zero = te(TX::Op("par.slots", vec![len.clone()]), lt, sp);
            pre.extend(self.assign_local(fx, &out, None, zero, sp)?);
        }
        let set = if boxed {
            SK::Expr(mk_expr(EK::Call(Box::new(nm("$parstore")), vec![Arg { name: None, star: false, value: nm(&out) }, Arg { name: None, star: false, value: nm(&i) }, Arg { name: None, star: false, value: elt.clone() }]), sp))
        } else {
            SK::Assign(vec![mk_expr(EK::Index(Box::new(nm(&out)), Box::new(nm(&i))), sp)], elt.clone())
        };
        let body = vec![
            Stmt { kind: SK::Assign(vec![clauses[0].target.clone()], item), span: sp },
            Stmt { kind: set, span: sp },
        ];
        let l = Stmt { kind: SK::For { target: nm(&i), iter: call("range", vec![n_expr]), body, orelse: vec![], parallel: true }, span: sp };
        self.stmt(fx, &l, &mut pre)?;
        for n in comp_names(clauses) {
            fx.globals.remove(&format!("!{n}"));
        }
        for (n, l) in hidden {
            match l {
                Some(l) => fx.names.insert(n, l),
                None => fx.names.remove(&n),
            };
        }
        let r = self.name(fx, &out, sp, None)?;
        let r = if boxed { te(TX::Op("par.collect", vec![r]), lt, sp) } else { r };
        Ok(te(TX::Block(pre, bx(r)), lt, sp))
    }
}

/// Name of a base class in the class header.
fn type_name(t: &TypeExpr) -> &str {
    match &t.kind {
        TK::Name(n, _) => n,
        _ => "",
    }
}

/// Nests comprehension clauses around a statement.
fn nest(clauses: &[CompFor], leaf: Stmt) -> Stmt {
    let mut body = leaf;
    for c in clauses.iter().rev() {
        for i in c.ifs.iter().rev() {
            body = Stmt { span: i.span, kind: SK::If(i.clone(), vec![body], vec![]) };
        }
        body = Stmt { span: c.iter.span, kind: SK::For { target: c.target.clone(), iter: c.iter.clone(), body: vec![body], orelse: vec![], parallel: false } };
    }
    body
}
fn comp_names(clauses: &[CompFor]) -> Vec<String> {
    let mut v: Vec<String> = vec![];
    for c in clauses {
        let s = Stmt { span: c.iter.span, kind: SK::Assign(vec![c.target.clone()], mk_expr(EK::None, c.iter.span)) };
        syntax::bindings(std::slice::from_ref(&s), &mut |n| v.push(n.to_string()));
    }
    v
}

pub fn call_method(b: Expr, m: &str, args: Vec<Expr>) -> Expr {
    let sp = args.first().map(|a| a.span).unwrap_or(b.span);
    let f = mk_expr(EK::Attr(Box::new(b), m.to_string()), sp);
    mk_expr(EK::Call(Box::new(f), args.into_iter().map(|value| Arg { name: None, star: false, value }).collect()), sp)
}

impl Checker {
    /// Can an integer literal (`300`, `-1`) be a value of the small integer type `t`? Other expressions can.
    fn literal_fits(&self, e: &Expr, t: Ty) -> bool {
        let v = match &e.kind {
            EK::Int(v) => *v as i128,
            EK::Un(crate::ast::UnOp::Neg, x) => match x.kind {
                EK::Int(v) => -(v as i128),
                _ => return true,
            },
            _ => return true,
        };
        match self.t.k(t) {
            TyK::Int(k) => (k.range().0..=k.range().1).contains(&v),
            _ => true,
        }
    }
}

pub fn const_int(e: &TE) -> Option<i64> {
    match &e.k {
        TX::Int(v) => i64::try_from(*v).ok(),
        TX::Neg(x) => const_int(x).and_then(|v| v.checked_neg()),
        TX::Num(x) => const_int(x),
        _ => None,
    }
}

/// Best spelling suggestion within a small edit distance.
pub fn closest(n: &str, names: &[String]) -> Option<String> {
    let a: Vec<char> = n.chars().collect();
    let mut best: Option<(usize, String)> = None;
    for m in names {
        if m.starts_with('$') || m == n {
            continue;
        }
        let b: Vec<char> = m.chars().collect();
        if a.len().abs_diff(b.len()) > 2 || a.len() < 3 {
            continue;
        }
        let mut row: Vec<usize> = (0..=b.len()).collect();
        for i in 1..=a.len() {
            let mut prev = row[0];
            row[0] = i;
            for j in 1..=b.len() {
                let c = (prev + (a[i - 1] != b[j - 1]) as usize).min(row[j] + 1).min(row[j - 1] + 1);
                prev = std::mem::replace(&mut row[j], c);
            }
        }
        let d = row[b.len()];
        if d <= if a.len() <= 4 { 1 } else { 2 } && best.as_ref().is_none_or(|(bd, bn)| d < *bd || (d == *bd && m < bn)) {
            best = Some((d, m.clone()));
        }
    }
    best.map(|x| x.1)
}

/// 0 unknown, 1 text, 2 number, 3 bool, 4 None, 5 list, 6 dict
fn literal_kind(e: &Expr) -> u32 {
    match &e.kind {
        EK::Str(_) | EK::FStr(_) => 1,
        EK::Int(_) | EK::Float(_) => 2,
        EK::Un(_, x) | EK::Paren(x) => literal_kind(x),
        EK::Bool(_) => 3,
        EK::None => 4,
        EK::List(_) => 5,
        EK::Dict(_) => 6,
        _ => 0,
    }
}
/// Does this dict or list have elements that are certainly of different types?
fn is_mixed(e: &Expr) -> bool {
    let v: Vec<&Expr> = match &e.kind {
        EK::List(v) => v.iter().collect(),
        EK::Dict(v) => v.iter().map(|x| &x.1).collect(),
        _ => return false,
    };
    let mut kinds: Vec<u32> = v.iter().map(|x| literal_kind(x)).filter(|k| *k != 0 && *k != 4).collect();
    kinds.sort();
    kinds.dedup();
    kinds.len() > 1 || v.iter().any(|x| is_mixed(x))
}
/// The json.Value that a literal stands for, as a call of functions of the module json.
fn json_expr(e: &Expr) -> Expr {
    let call = |f: &str, x: Expr| mk_expr(EK::Call(Box::new(name_expr(&format!("$json.{f}"), e.span)), vec![Arg { name: None, star: false, value: x }]), e.span);
    match &e.kind {
        EK::Paren(x) => json_expr(x),
        EK::List(v) if !v.is_empty() && !v.iter().any(|x| matches!(x.kind, EK::Star(_))) => call("_list", mk_expr(EK::List(v.iter().map(json_expr).collect()), e.span)),
        EK::Dict(v) if !v.is_empty() && !v.iter().any(|x| matches!(x.0.kind, EK::Star(_))) => {
            let items = v.iter().map(|(k, x)| (if literal_kind(k) == 1 { k.clone() } else { call("_kept_key", k.clone()) }, json_expr(x))).collect();
            call("_dict", mk_expr(EK::Dict(items), e.span))
        }
        EK::List(_) => call("_list", mk_expr(EK::List(vec![]), e.span)),
        EK::Dict(v) if v.is_empty() => call("_dict", e.clone()),
        EK::None => call("_null", mk_expr(EK::Int(0), e.span)),
        _ => call("of", e.clone()),
    }
}

/// hasattr(xs[0], "name") as a condition: the types say while compiling which branch runs, so the other one need not fit them, but the object is evaluated. What does
/// that, and the answer.
pub fn decided(e: &Expr, test: TE) -> (Vec<TS>, TE) {
    match &e.kind {
        EK::Paren(x) | EK::Not(x) => decided(x, test),
        EK::Call(f, _) if matches!(&f.kind, EK::Name(n) if plain_name(n) == "hasattr") => match test.k {
            TX::Block(pre, r) if matches!(r.k, TX::Bool(_)) => (pre, *r),
            k => (vec![], TE { k, ..test }),
        },
        _ => (vec![], test),
    }
}

/// Fields and variables: reading them has no effect.
fn reads_only(e: &TE) -> bool {
    match &e.k {
        TX::Local(_) | TX::SelfItem => true,
        TX::Global { checked, .. } => !checked,
        TX::Field(b, ..) | TX::TupleGet(b, _) | TX::EnvGet(b, ..) | TX::Unwrap(b, false) | TX::Cast(b, false) => reads_only(b),
        _ => false,
    }
}

/// `str(a if c else b)` as `str(a) if c else str(b)`.
pub fn text_of(e: &Expr, f: &str) -> Expr {
    match &e.kind {
        EK::Cond(c, a, b) => mk_expr(EK::Cond(c.clone(), Box::new(text_of(a, f)), Box::new(text_of(b, f))), e.span),
        EK::Paren(x) => text_of(x, f),
        _ => mk_expr(EK::Call(Box::new(name_expr(f, e.span)), vec![Arg { name: None, star: false, value: e.clone() }]), e.span),
    }
}

/// The object that stands for `lo:hi:step` in calls of __getitem__ and __setitem__.
pub fn slice_object(lo: &Option<Box<Expr>>, hi: &Option<Box<Expr>>, step: &Option<Box<Expr>>, sp: Span) -> Expr {
    let args = [lo, hi, step].map(|x| Arg { name: None, star: false, value: x.as_ref().map(|x| (**x).clone()).unwrap_or(mk_expr(EK::None, sp)) });
    mk_expr(EK::Call(Box::new(name_expr("$slice", sp)), args.to_vec()), sp)
}
