//! Functions with `*args` and `**kwargs`. A call of such a function is a call of a copy that has one plain parameter for every argument, so
//! `def wrapper(*args, **kwargs): return f(*args, **kwargs)` costs nothing and accepts arguments of different types.
use super::calls::{CallArg, AV};
use super::*;

/// (definition, extra positional arguments (all bits: a list of them), names of extra keyword arguments, loops over the arguments are written out)
pub type SpreadKey = (usize, usize, Vec<String>, bool);

impl Checker {
    /// The definition to call for these arguments and the arguments that fit it.
    #[allow(clippy::type_complexity)]
    pub fn spread_def<'a>(&mut self, fx: &mut Fx, def: &Rc<FuncDef>, skip: usize, args: Vec<CallArg<'a>>, sp: Span) -> Res<(Rc<FuncDef>, Vec<CallArg<'a>>, Vec<TS>)> {
        let (def, args) = self.literal_def(fx.module, def, skip, args);
        let def = &def;
        let star = def.params.iter().position(|p| p.star && p.only != 3);
        let kw = def.params.iter().position(|p| p.only == 3);
        let forwards = |name: &str| def.body.as_ref().is_some_and(|b| b.iter().any(|s| forwards(s, name)));
        let (mut mixed, mut ahead) = (false, vec![]);
        let mut args = self.open_stars(fx, &def.name, def.span, &def.params[skip..], args, &mut ahead, sp)?;
        if kw.is_none() {
            let Some(k) = star.filter(|k| def.params[*k].ty.is_none()) else { return Ok((def.clone(), args, ahead)) };
            if !forwards(&def.params[k].name) {
                // arguments of one type are a list; row("a", 1, 2.5) is a tuple
                let from = k - skip;
                if !args.iter().any(|a| a.star) && args.iter().filter(|a| a.name.is_none()).count() <= from {
                    return Ok((self.without_loops(def, k), args, ahead));
                }
                if args.iter().any(|a| a.star) || args.iter().filter(|a| a.name.is_none()).count() < from + 2 {
                    return Ok((def.clone(), args, ahead));
                }
                let mut ty: Option<Ty> = None;
                let few = args.len() <= 8;
                for a in args.iter_mut().filter(|a| a.name.is_none()).skip(from) {
                    let v = self.arg_value(fx, a.v.clone(), None)?;
                    let v_ty = v.ty;
                    a.v = AV::Te(v);
                    ty = match ty {
                        None => Some(v_ty),
                        Some(t) if few && self.mixes(t, v_ty) => {
                            mixed = true; // 1 stays an int next to 2.5
                            Some(t)
                        }
                        Some(t) if self.t.can_unify(t, v_ty) => {
                            self.t.unify(t, v_ty);
                            Some(t)
                        }
                        Some(t) => match self.join(t, v_ty)? {
                            Some(t) => Some(t),
                            None => {
                                mixed = true;
                                Some(t)
                            }
                        },
                    };
                }
                if !mixed {
                    return Ok((def.clone(), args, ahead));
                }
            }
        }
        // f(*pair)
        let (mut flat, pre) = (vec![], ahead);
        for a in args {
            if a.name.as_deref() == Some("**") {
                return Err(Error::new(a.sp, "only the '**kwargs' of the enclosing function can be passed on").hint("name the arguments: f(x=1)"));
            }
            if !a.star {
                flat.push(a);
                continue;
            }
            flat.push(a); // a list for `*args`: the function gets it as it is
        }
        let listed = flat.iter().any(|a| a.star);
        if listed && kw.is_none() {
            return Ok((def.clone(), flat, pre));
        }
        let fixed = star.unwrap_or_else(|| def.params.iter().filter(|p| p.only < 2).count()) - skip;
        let given = flat.iter().filter(|a| a.name.is_none()).count();
        let extra = if listed { usize::MAX } else if star.is_some() { given.saturating_sub(fixed) } else { 0 };
        if extra > 200 && !listed || self.depth > 400 {
            return err(sp, format!("too many arguments for {}()", def.name));
        }
        let mut names = vec![];
        if let Some(k) = kw {
            for a in flat.iter_mut() {
                if let Some(n) = &a.name {
                    let given = n.strip_prefix("$kw:");
                    let n = &given.unwrap_or(n).to_string();
                    if given.is_some() || !def.params.iter().any(|p| p.name == *n && !p.star) {
                        names.push(n.clone());
                        a.name = Some(format!("{}${n}", def.params[k].name));
                    }
                }
            }
        }
        // f(name="x", at=point): values that no dict can hold together, so a loop over them is written out
        let apart = kw.is_some_and(|k| def.params[k].ty.is_none()) && (2..=32).contains(&names.len()) && self.keywords_apart(fx, &def.params[kw.unwrap()].name, &mut flat)?;
        let mut key = (def_key(def), extra, names.clone(), mixed);
        if apart { key.2.push("$apart".into()); }
        if let Some((_, d)) = self.spreads.get(&key) {
            return Ok((d.clone(), flat, pre));
        }
        let mut d = (**def).clone();
        let mut params = vec![];
        let mut head = vec![];
        let span = def.span;
        for p in &def.params {
            if p.only == 3 {
                let changed = d.body.as_mut().is_some_and(|b| super::keywords::follow(b, &p.name, &names));
                if names.is_empty() && !changed {
                    drop_loops(d.body.as_mut().unwrap_or(&mut vec![]), &p.name);
                }
                let part = |n: &String| name_expr(&format!("{}${n}", p.name), p.span);
                params.extend(names.iter().map(|n| Param { name: format!("{}${n}", p.name), star: false, only: 2, default: None, ..p.clone() }));
                for s in d.body.iter_mut().flatten() {
                    walk_mut(s, &p.name, &mut |e| {
                        if let EK::Call(_, args) = &mut e.kind {
                            if let Some(i) = args.iter().position(|a| a.name.as_deref() == Some("**") && matches!(&a.value.kind, EK::Name(n) if *n == p.name)) {
                                args.splice(i..i + 1, names.iter().map(|n| Arg { name: Some(n.clone()), star: false, value: part(n) }));
                            }
                        }
                    });
                }
                // __pairs(kwargs): (("name", value), ...); __notes("x:", kwargs): __note("x:name", value, ...)
                for s in d.body.iter_mut().flatten() {
                    walk_mut(s, &p.name, &mut |e| {
                        if let EK::Call(f, a) = &mut e.kind {
                            if let (EK::Name(n), [Arg { value: Expr { kind: EK::Str(prefix), .. }, .. }, Arg { value: Expr { kind: EK::Name(k), .. }, .. }]) = (&f.kind, &a[..]) {
                                if n == "__notes" && *k == p.name {
                                    let arg = |value| Arg { name: None, star: false, value };
                                    let all = names.iter().flat_map(|n| [arg(mk_expr(EK::Str(format!("{prefix}{n}")), p.span)), arg(part(n))]).collect();
                                    **f = name_expr("__note", p.span);
                                    *a = all;
                                }
                            }
                        }
                        if matches!(&e.kind, EK::Call(f, a) if matches!(&f.kind, EK::Name(n) if n == "__pairs") && matches!(&a[..], [Arg { value: Expr { kind: EK::Name(n), .. }, .. }] if *n == p.name)) {
                            e.kind = EK::Tuple(names.iter().map(|n| mk_expr(EK::Tuple(vec![mk_expr(EK::Str(n.clone()), p.span), part(n)]), p.span)).collect());
                        }
                    });
                }
                if apart {
                    let mut b = d.body.clone().unwrap_or_default();
                    let text = |n: &String| mk_expr(EK::Str(n.clone()), p.span);
                    over_keywords(&mut b, &p.name, &|what| mk_expr(EK::Tuple(names.iter().map(|n| match what {
                        "items" => mk_expr(EK::Tuple(vec![text(n), part(n)]), p.span),
                        "values" => part(n),
                        _ => text(n),
                    }).collect()), p.span));
                    if !mentions(&b, &p.name) { d.body = Some(b); }
                }
                if mentions(d.body.as_deref().unwrap_or(&[]), &p.name) {
                    let v = if names.is_empty() && changed && !p.typed() {
                        mk_expr(EK::Dict(vec![]), p.span)
                    } else if names.is_empty() {
                        let Some(Stmt { kind: SK::Expr(mut e), .. }) = crate::parser::parse_file(0, "dict[str, str]()").expect("fixed text").pop() else { unreachable!() };
                        if let (Some(t), EK::Call(f, _)) = (p.ty.as_ref().filter(|_| p.typed()), &mut e.kind) {
                            if let EK::Index(_, i) = &mut f.kind {
                                if let EK::Tuple(v) = &mut i.kind {
                                    v[1] = mk_expr(EK::Type(Box::new(t.clone())), p.span); // **more: int
                                }
                            }
                        }
                        e
                    } else {
                        mk_expr(EK::Dict(names.iter().map(|n| (mk_expr(EK::Str(n.clone()), p.span), part(n))).collect()), p.span)
                    };
                    head.push(Stmt { kind: SK::Assign(vec![name_expr(&p.name, p.span)], v), span });
                }
            } else if p.star && listed {
                params.push(p.clone());
            } else if p.star {
                let part = |i: usize| name_expr(&format!("{}${i}", p.name), p.span);
                params.extend((0..extra).map(|i| Param { name: format!("{}${i}", p.name), star: false, only: 0, default: None, ..p.clone() }));
                if mixed {
                    let all: Vec<Expr> = (0..extra).map(part).collect();
                    write_out(d.body.as_mut().unwrap(), &p.name, &all);
                }
                if extra == 0 {
                    for s in d.body.iter_mut().flatten() {
                        walk_mut(s, &p.name, &mut |e| {
                            if let EK::Call(_, args) = &mut e.kind {
                                args.retain(|a| !(a.star && matches!(&a.value.kind, EK::Name(n) if *n == p.name)));
                            }
                        });
                    }
                }
                if mentions(d.body.as_deref().unwrap_or(&[]), &p.name) {
                    let v = mk_expr(EK::Tuple((0..extra).map(part).collect()), p.span);
                    head.push(Stmt { kind: SK::Assign(vec![name_expr(&p.name, p.span)], v), span });
                }
            } else {
                params.push(Param { only: if star.is_some_and(|k| def.params[k + 1..].iter().any(|q| q.name == p.name)) { 2 } else { p.only }, ..p.clone() });
            }
        }
        d.params = params;
        if let Some(b) = &mut d.body {
            b.splice(0..0, head);
        }
        let d = Rc::new(d);
        self.spreads.insert(key, (def.clone(), d.clone()));
        Ok((d, flat, pre))
    }

    /// Are among the extra keywords objects that have no type in common with the others, and that json.Value cannot hold either?
    fn keywords_apart(&mut self, fx: &mut Fx, kw: &str, args: &mut [CallArg]) -> Res<bool> {
        let (mut ty, mut same, mut objects) = (None, true, false);
        for a in args.iter_mut().filter(|a| a.name.as_ref().is_some_and(|n| n.strip_prefix(kw).is_some_and(|r| r.starts_with('$')))) {
            let v = self.arg_value(fx, a.v.clone(), None)?;
            let t = self.t.sh(v.ty);
            a.v = AV::Te(v);
            objects |= match self.t.k(t) {
                TyK::Adt(..) => !self.is_json(t) && self.find_method(t, "to_json")?.is_none(),
                TyK::Fn(..) | TyK::Item(_) | TyK::Iter(_) => true,
                _ => false,
            };
            ty = match ty {
                None => Some(t),
                Some(u) => {
                    let joined = self.join(u, t)?;
                    same &= joined.is_some();
                    Some(joined.unwrap_or(u))
                }
            };
        }
        Ok(objects && !same)
    }

    /// Nothing is passed for `*args`: the loops over it do nothing, and the types in them would be unknown.
    fn without_loops(&mut self, def: &Rc<FuncDef>, k: usize) -> Rc<FuncDef> {
        let key = (def_key(def), 0, vec![], false);
        if let Some((_, d)) = self.spreads.get(&key) {
            return d.clone();
        }
        let (mut d, name) = ((**def).clone(), &def.params[k].name);
        let mut bound = false;
        syntax::bindings(d.body.as_deref().unwrap_or(&[]), &mut |n| bound |= n == name);
        let loops = |b: &Option<Vec<Stmt>>| {
            fn count(b: &[Stmt]) -> usize {
                b.iter().map(|s| {
                    let mut n = matches!(s.kind, SK::For { .. }) as usize;
                    syntax::each_part(s, &mut |_| {}, &mut |b| n += count(b));
                    n
                }).sum()
            }
            count(b.as_deref().unwrap_or(&[]))
        };
        let before = loops(&d.body);
        if !bound {
            d.body.iter_mut().for_each(|b| drop_loops(b, name));
        }
        let d = if loops(&d.body) == before { def.clone() } else { Rc::new(d) };
        self.spreads.insert(key, (def.clone(), d.clone()));
        d
    }

    /// `__memo(args)`: the dict that remembers the results of the enclosing function, one for every version of it.
    pub fn memo(&mut self, fx: &mut Fx, key: TE, sp: Span) -> Res<TE> {
        self.need(Need::Hash, key.ty, sp);
        self.need(Need::Eq, key.ty, sp);
        let ret = self.insts[fx.inst as usize].ret;
        let dict = self.t.mk(TyK::Dict(key.ty, ret));
        let ty = self.t.opt(dict);
        let g = self.globals.len() as u32;
        self.globals.push(Global { name: format!("$memo{g}"), module: self.prelude, ty, span: sp, ready: true, used_in_fn: true, writes: 2, needs_flag: false, fixed: true, nth: 0 });
        let me = te(TX::Global { id: g, checked: false }, ty, sp);
        let new = te(TX::Some(bx(te(TX::Dict(vec![]), dict, sp))), ty, sp);
        let make = TS { k: SX::If(te(TX::IsNone(bx(me.clone())), BOOL, sp), vec![TS { k: SX::Set(me.clone(), new), sp }], vec![]), sp };
        Ok(self.wrap_pre(vec![make], te(TX::Unwrap(bx(me), false), dict, sp)))
    }
}

impl Checker {
    /// `for x in (1, "a", 2.5)`: a tuple whose elements have different types. The loop is written out, so that x has the right type in each round.
    pub fn uneven_loop(&mut self, fx: &mut Fx, target: &Expr, iter: &Expr, body: &[Stmt], orelse: &[Stmt], sp: Span) -> Res<Option<Vec<TS>>> {
        let literal = match &iter.kind {
            EK::Tuple(v) | EK::List(v) if (2..=32).contains(&v.len()) && !v.iter().any(|x| matches!(x.kind, EK::Star(_))) => Some(v),
            EK::Name(_) => None,
            EK::Call(f, a) if a.len() == 1 && a[0].star && matches!(&f.kind, EK::Name(n) if n == "zip" && self.lookup(fx.module, n).is_none() && !fx.names.contains_key(n)) => None,
            _ => return Ok(None),
        };
        let simple = |x: &Expr| matches!(x.kind, EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bool(_) | EK::None);
        if literal.is_some_and(|v| v.iter().all(|x| literal_type(x) != 0 && literal_type(x) == literal_type(&v[0]))) {
            return Ok(None);
        }
        let flow = fx.flow.clone();
        let whole = literal.map_or_else(|| iter.clone(), |v| mk_expr(EK::Tuple(v.clone()), iter.span));
        let Ok(v) = self.value(fx, &whole, None) else {
            fx.flow = flow;
            return Ok(None);
        };
        let TyK::Tuple(tys) = self.t.k(v.ty).clone() else {
            fx.flow = flow;
            return Ok(None);
        };
        let mut uneven = tys.len() <= 8 && tys.iter().any(|t| self.mixes(tys[0], *t));
        if !uneven && tys.len() > 1 && tys.len() <= 32 {
            let mut ty = Some(tys[0]);
            for t in &tys[1..] {
                ty = match ty {
                    Some(x) => self.join(x, *t)?,
                    None => None,
                };
            }
            uneven = ty.is_none();
        }
        if !uneven {
            fx.flow = flow;
            return Ok(None);
        }
        let mut out = vec![];
        let names = fx.names.clone();
        let all: Vec<Expr> = match literal {
            Some(v) if v.iter().all(simple) => v.clone(),
            _ => {
                let me = self.bind(fx, v, &mut out)?;
                let item = |i: usize| mk_expr(EK::Index(Box::new(me.clone()), Box::new(mk_expr(EK::Int(i as u64), sp))), sp);
                (0..tys.len()).map(|i| literal.map(|v| &v[i]).filter(|x| simple(x)).cloned().unwrap_or_else(|| item(i))).collect()
            }
        };
        let mut body = body.to_vec();
        let once = leaves_loop(&body);
        let flag = name_expr(&self.fresh("stop"), sp);
        let set = |v: bool| Stmt { kind: SK::Assign(vec![flag.clone()], mk_expr(EK::Bool(v), sp)), span: sp };
        let stops = once && stop_at_break(&mut body, &set(true));
        let mut code = vec![];
        if stops {
            code.push(set(false));
        }
        let go = mk_expr(EK::Not(Box::new(flag.clone())), sp);
        for (i, x) in all.into_iter().enumerate() {
            let mut part = body.clone();
            if once {
                // a loop with one round, which 'continue' and 'break' leave
                let one = mk_expr(EK::Call(Box::new(name_expr("!once", sp)), vec![Arg { name: None, star: false, value: x }]), sp);
                part = vec![Stmt { kind: SK::For { target: target.clone(), iter: one, body: part, orelse: vec![], parallel: false }, span: sp }];
            } else {
                part.insert(0, Stmt { kind: SK::Assign(vec![target.clone()], x), span: target.span });
            }
            if stops && i > 0 {
                part = vec![Stmt { kind: SK::If(go.clone(), part, vec![]), span: sp }];
            }
            code.extend(part);
        }
        if stops && !orelse.is_empty() {
            code.push(Stmt { kind: SK::If(go, orelse.to_vec(), vec![]), span: sp });
        } else {
            code.extend(orelse.iter().cloned());
        }
        fx.uneven += 1;
        for s in &code {
            self.stmt(fx, s, &mut out)?;
            if fx.static_dead {
                break;
            }
        }
        fx.uneven -= 1;
        // the temporary variable is gone, what the body assigned stays
        fx.names.retain(|n, _| !n.starts_with('$') || names.contains_key(n));
        Ok(Some(out))
    }
    /// An int where the other type has a float
    fn mixes(&self, a: Ty, b: Ty) -> bool {
        match (self.t.k(a), self.t.k(b)) {
            (TyK::Tuple(x), TyK::Tuple(y)) if x.len() == y.len() => x.iter().zip(y).any(|(x, y)| self.mixes(*x, *y)),
            _ => self.t.is_float(a) && self.t.is_int(b) || self.t.is_int(a) && self.t.is_float(b) || (self.t.sh(a) == BOOL) != (self.t.sh(b) == BOOL),
        }
    }
}

/// 0 when the type of an expression cannot be seen
fn literal_type(e: &Expr) -> u32 {
    match &e.kind {
        EK::Int(_) => 1,
        EK::Str(_) | EK::FStr(_) => 2,
        EK::Float(_) => 3,
        EK::Bool(_) => 4,
        EK::Un(_, x) | EK::Paren(x) => literal_type(x),
        EK::Tuple(v) if v.iter().all(|x| literal_type(x) != 0) => v.iter().fold(7, |a, x| a.wrapping_mul(31).wrapping_add(literal_type(x))),
        _ => 0,
    }
}
/// Puts `set` before every `break` that belongs to the loop around `b`.
fn stop_at_break(b: &mut Vec<Stmt>, set: &Stmt) -> bool {
    let (mut hit, mut i) = (false, 0);
    while i < b.len() {
        match &mut b[i].kind {
            SK::Break => {
                hit = true;
                b.insert(i, set.clone());
                i += 1;
            }
            SK::While(_, _, e) | SK::For { orelse: e, .. } | SK::With(_, e) => hit |= stop_at_break(e, set),
            SK::If(_, x, y) => {
                hit |= stop_at_break(x, set);
                hit |= stop_at_break(y, set);
            }
            SK::Try { body, handlers, orelse, finally } => {
                for x in handlers.iter_mut().map(|h| &mut h.body).chain([body, orelse, finally]) {
                    hit |= stop_at_break(x, set);
                }
            }
            SK::Match(_, cases) => {
                for c in cases {
                    hit |= stop_at_break(&mut c.body, set);
                }
            }
            _ => {}
        }
        i += 1;
    }
    hit
}

/// Is there a call f(*name), other than of print, zip and the like, which take lists?
fn forwards(s: &Stmt, name: &str) -> bool {
    fn ex(e: &Expr, name: &str) -> bool {
        if let EK::Call(f, args) = &e.kind {
            let plain = matches!(&f.kind, EK::Name(n) if matches!(n.as_str(), "print" | "zip" | "max" | "min" | "eprint"));
            if !plain && args.iter().any(|a| a.star && matches!(&a.value.kind, EK::Name(n) if n == name)) {
                return true;
            }
        }
        let mut r = false;
        syntax::each_expr(e, &mut |x| r |= ex(x, name));
        r
    }
    let mut r = false;
    let mut subs: Vec<&[Stmt]> = vec![];
    if let SK::Def(f) = &s.kind {
        return !f.params.iter().any(|p| p.name == name) && f.body.iter().flatten().any(|s| forwards(s, name));
    }
    syntax::each_part(s, &mut |e| r |= ex(e, name), &mut |b| subs.push(b));
    r || subs.into_iter().any(|b| b.iter().any(|s| forwards(s, name)))
}

/// `for a in args: body` becomes `a = args$0; body; a = args$1; body ...`, and `[f(a) for a in args]` becomes `[f(args$0), f(args$1), ...]`.
fn write_out(b: &mut Vec<Stmt>, name: &str, all: &[Expr]) {
    let is = |e: &Expr| matches!(&e.kind, EK::Name(n) if n == name);
    for s in b.iter_mut() {
        walk_mut(s, name, &mut |e| {
            // any(f(a) for a in args) stops at the first one: f(args$0) or f(args$1) or ...
            let lazy = match &e.kind {
                EK::Call(f, a) => match (&f.kind, &a[..]) {
                    (EK::Name(n), [Arg { name: None, star: false, value }]) if n == "any" || n == "all" => Some((n == "any", value)),
                    _ => None,
                },
                _ => None,
            };
            let comp = lazy.map_or(&*e, |x| x.1);
            let EK::Comp { kind, elt, clauses, .. } = &comp.kind else { return };
            let [c] = &clauses[..] else { return };
            let EK::Name(var) = &c.target.kind else { return };
            if !matches!(kind, CompKind::List | CompKind::Gen) || !c.ifs.is_empty() || !is(&c.iter) || lazy.is_some() && *kind != CompKind::Gen {
                return;
            }
            let var = var.clone();
            let items = all.iter().map(|x| {
                let mut s = Stmt { kind: SK::Expr((**elt).clone()), span: elt.span };
                walk_mut(&mut s, "", &mut |e| {
                    if matches!(&e.kind, EK::Name(n) if *n == var) {
                        *e = x.clone();
                    }
                });
                let SK::Expr(x) = s.kind else { unreachable!() };
                x
            });
            let Some((any, _)) = lazy else {
                e.kind = EK::List(items.collect());
                return;
            };
            let sp = e.span;
            let truth = |x: Expr| mk_expr(EK::Call(Box::new(name_expr("!bool", x.span)), vec![Arg { name: None, star: false, value: x }]), sp);
            let all: Vec<Expr> = items.map(truth).collect();
            *e = all.into_iter().rev().reduce(|b, a| mk_expr(if any { EK::Or(Box::new(a), Box::new(b)) } else { EK::And(Box::new(a), Box::new(b)) }, sp)).unwrap_or(mk_expr(EK::Bool(!any), sp));
        });
    }
    let mut i = 0;
    while i < b.len() {
        let hit = match &b[i].kind {
            SK::For { iter, body, orelse, parallel: false, .. } => is(iter) && orelse.is_empty() && !leaves_loop(body),
            _ => false,
        };
        if hit {
            let sp = b[i].span;
            let SK::For { target, body, .. } = b.remove(i).kind else { unreachable!() };
            let mut body = body;
            write_out(&mut body, name, all);
            let mut new = vec![];
            for x in all {
                new.push(Stmt { kind: SK::Assign(vec![target.clone()], x.clone()), span: sp });
                new.extend(body.iter().cloned());
            }
            let n = new.len();
            b.splice(i..i, new);
            i += n;
            continue;
        }
        match &mut b[i].kind {
            SK::If(_, x, y) | SK::While(_, x, y) | SK::For { body: x, orelse: y, .. } => {
                write_out(x, name, all);
                write_out(y, name, all);
            }
            SK::With(_, x) => write_out(x, name, all),
            SK::Try { body, handlers, orelse, finally } => {
                write_out(body, name, all);
                handlers.iter_mut().for_each(|h| write_out(&mut h.body, name, all));
                write_out(orelse, name, all);
                write_out(finally, name, all);
            }
            _ => {}
        }
        i += 1;
    }
}
/// break or continue that belongs to the loop around `b`
fn leaves_loop(b: &[Stmt]) -> bool {
    b.iter().any(|s| match &s.kind {
        SK::Break | SK::Continue => true,
        SK::While(_, _, e) | SK::For { orelse: e, .. } => leaves_loop(e),
        _ => {
            let mut subs: Vec<&[Stmt]> = vec![];
            syntax::each_part(s, &mut |_| {}, &mut |b| subs.push(b));
            subs.into_iter().any(leaves_loop)
        }
    })
}

fn mentions(b: &[Stmt], name: &str) -> bool {
    let mut b = b.to_vec();
    let mut hit = false;
    for s in &mut b {
        walk_mut(s, name, &mut |e| hit |= matches!(&e.kind, EK::Name(n) if n == name));
    }
    hit
}

/// Gives the loops over the keywords `name` (`for k, v in name.items()`, `.values()`, `.keys()`, `for k in name`) the source that `all` makes.
fn over_keywords(b: &mut [Stmt], name: &str, all: &dyn Fn(&str) -> Expr) {
    let me = |e: &Expr| matches!(&e.kind, EK::Name(n) if n == name);
    for s in b {
        if let SK::For { iter, parallel: false, .. } = &mut s.kind {
            let what = match &iter.kind {
                EK::Call(f, a) if a.is_empty() => match &f.kind {
                    EK::Attr(o, m) if me(o) && matches!(m.as_str(), "items" | "values" | "keys") => Some(m.clone()),
                    _ => None,
                },
                _ => me(iter).then(|| "keys".to_string()),
            };
            if let Some(m) = what { *iter = all(&m); }
        }
        match &mut s.kind {
            SK::If(_, x, y) | SK::While(_, x, y) | SK::For { body: x, orelse: y, .. } => {
                over_keywords(x, name, all);
                over_keywords(y, name, all);
            }
            SK::With(_, x) => over_keywords(x, name, all),
            SK::Try { body, handlers, orelse, finally } => {
                over_keywords(body, name, all);
                handlers.iter_mut().for_each(|h| over_keywords(&mut h.body, name, all));
                over_keywords(orelse, name, all);
                over_keywords(finally, name, all);
            }
            _ => {}
        }
    }
}

/// Calls `f` for every expression below `s`, outermost first, except in functions that have a parameter `name` of their own.
/// Removes the loops over the keywords (or the variable arguments) `name` of a call that has none: the types of the names in them would be unknown.
fn drop_loops(b: &mut Vec<Stmt>, name: &str) {
    let over = |e: &Expr| match &e.kind {
        EK::Name(n) => n == name,
        EK::Call(f, a) => a.is_empty() && matches!(&f.kind, EK::Attr(o, m) if matches!(m.as_str(), "items" | "keys" | "values") && matches!(&o.kind, EK::Name(n) if n == name)),
        _ => false,
    };
    let some = !b.is_empty();
    let mut i = 0;
    while i < b.len() {
        match &mut b[i].kind {
            SK::For { iter, orelse, .. } if over(iter) => {
                let rest = std::mem::take(orelse);
                b.splice(i..i + 1, rest);
                continue;
            }
            SK::For { body, orelse, .. } | SK::While(_, body, orelse) | SK::If(_, body, orelse) => {
                drop_loops(body, name);
                drop_loops(orelse, name);
            }
            SK::With(_, body) => drop_loops(body, name),
            SK::Try { body, handlers, orelse, finally } => {
                handlers.iter_mut().for_each(|h| drop_loops(&mut h.body, name));
                [body, orelse, finally].into_iter().for_each(|b| drop_loops(b, name));
            }
            SK::Match(_, cases) => cases.iter_mut().for_each(|c| drop_loops(&mut c.body, name)),
            _ => {}
        }
        i += 1;
    }
    if some && b.is_empty() {
        b.push(Stmt { kind: SK::Pass, span: Span::default() });
    }
}

pub fn walk_mut(s: &mut Stmt, name: &str, f: &mut dyn FnMut(&mut Expr)) {
    fn def(d: &mut Rc<FuncDef>, name: &str, f: &mut dyn FnMut(&mut Expr)) {
        if d.params.iter().any(|p| p.name == name) {
            return;
        }
        let mut n = (**d).clone();
        n.params.iter_mut().flat_map(|p| &mut p.default).for_each(|x| ex(x, name, f));
        n.body.iter_mut().flatten().for_each(|s| walk_mut(s, name, f));
        *d = Rc::new(n);
    }
    fn parts(v: &mut [FPart], name: &str, f: &mut dyn FnMut(&mut Expr)) {
        for p in v {
            if let FPart::Expr { e, spec, .. } = p {
                ex(e, name, f);
                parts(spec, name, f);
            }
        }
    }
    fn ex(e: &mut Expr, name: &str, f: &mut dyn FnMut(&mut Expr)) {
        f(e);
        let mut go = |x: &mut Expr| ex(x, name, f);
        match &mut e.kind {
            EK::List(v) | EK::Tuple(v) | EK::Set(v) => v.iter_mut().for_each(go),
            EK::Dict(v) => v.iter_mut().for_each(|(a, b)| {
                go(a);
                go(b);
            }),
            EK::Comp { elt, val, clauses, .. } => {
                for c in clauses {
                    go(&mut c.iter);
                    go(&mut c.target);
                    c.ifs.iter_mut().for_each(&mut go);
                }
                go(elt);
                val.iter_mut().for_each(|v| go(v));
            }
            EK::Un(_, a) | EK::Not(a) | EK::Attr(a, _) | EK::SafeAttr(a, _) | EK::Star(a) | EK::Unwrap(a) | EK::Paren(a) | EK::Walrus(_, a) | EK::Spawn(a) => go(a),
            EK::Bin(_, a, b) | EK::And(a, b) | EK::Or(a, b) | EK::Index(a, b) | EK::Coalesce(a, b) => {
                go(a);
                go(b);
            }
            EK::Slice(a, x, y, z) => {
                go(a);
                [x, y, z].into_iter().flatten().for_each(|v| go(v));
            }
            EK::Cmp(a, v) => {
                go(a);
                v.iter_mut().for_each(|(_, x)| go(x));
            }
            EK::Call(c, args) => {
                go(c);
                args.iter_mut().for_each(|a| go(&mut a.value));
            }
            EK::Cond(a, b, c) => {
                go(a);
                go(b);
                go(c);
            }
            EK::FStr(v) => parts(v, name, f),
            EK::Lambda(d) => def(d, name, f),
            EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bytes(_) | EK::Bool(_) | EK::None | EK::Name(_) | EK::Type(_) => {}
        }
    }
    let block = |b: &mut Vec<Stmt>, f: &mut dyn FnMut(&mut Expr)| b.iter_mut().for_each(|s| walk_mut(s, name, f));
    match &mut s.kind {
        SK::Expr(e) | SK::YieldFrom(e) => ex(e, name, f),
        SK::Return(e) | SK::Raise(e) | SK::Yield(e) => e.iter_mut().for_each(|e| ex(e, name, f)),
        SK::Assign(t, v) => {
            ex(v, name, f);
            t.iter_mut().for_each(|t| ex(t, name, f));
        }
        SK::AnnAssign(t, _, v) => {
            v.iter_mut().for_each(|v| ex(v, name, f));
            ex(t, name, f);
        }
        SK::AugAssign(t, _, v) => {
            ex(t, name, f);
            ex(v, name, f);
        }
        SK::If(c, a, b) | SK::While(c, a, b) => {
            ex(c, name, f);
            block(a, f);
            block(b, f);
        }
        SK::For { target, iter, body, orelse, .. } => {
            ex(iter, name, f);
            ex(target, name, f);
            block(body, f);
            block(orelse, f);
        }
        SK::Try { body, handlers, orelse, finally } => {
            block(body, f);
            handlers.iter_mut().for_each(|h| block(&mut h.body, f));
            block(orelse, f);
            block(finally, f);
        }
        SK::With(items, body) => {
            for (e, t) in items {
                ex(e, name, f);
                t.iter_mut().for_each(|t| ex(t, name, f));
            }
            block(body, f);
        }
        SK::Match(e, cases) => {
            ex(e, name, f);
            for c in cases {
                c.guard.iter_mut().for_each(|g| ex(g, name, f));
                block(&mut c.body, f);
            }
        }
        SK::Assert(a, b) => {
            ex(a, name, f);
            b.iter_mut().for_each(|b| ex(b, name, f));
        }
        SK::Del(v) => v.iter_mut().for_each(|e| ex(e, name, f)),
        SK::Def(d) => def(d, name, f),
        SK::Break | SK::Continue | SK::Pass | SK::Global(_) | SK::Nonlocal(_) | SK::Class(_) | SK::TypeAlias(..) | SK::Import(_) | SK::FromImport(..) | SK::Test(..) => {}
    }
}
