//! Statements, assignment, loops, pattern matching.
use super::classes::is_const;
use super::exprs::call_method;
use super::maybe::Use;
use super::*;

/// How loop sources map to values of the loop target.
enum Shape {
    Leaf(usize, usize, Ty),
    Tuple(Vec<Shape>),
    /// Always this value.
    Given(TE),
}

/// For `min(n, x, ...)` and `max(...)`: the operator, and which argument is the variable n itself.
fn min_max_of(n: &str, v: &Expr) -> Option<(BinOp, usize)> {
    let EK::Call(f, args) = &v.kind else { return None };
    let op = match &f.kind {
        EK::Name(f) if f == "min" => BinOp::Min,
        EK::Name(f) if f == "max" => BinOp::Max,
        _ => return None,
    };
    if args.len() < 2 || args.iter().any(|a| a.name.is_some() || a.star) {
        return None;
    }
    let mut mine = args.iter().enumerate().filter(|(_, a)| matches!(&a.value.kind, EK::Name(x) if x == n));
    let (k, _) = mine.next()?;
    mine.next().is_none().then_some((op, k))
}

impl Checker {
    pub fn block(&mut self, fx: &mut Fx, body: &[Stmt]) -> Res<Vec<TS>> {
        fx.enter();
        let mut out = vec![];
        for s in body {
            self.stmt(fx, s, &mut out)?;
            if std::mem::take(&mut fx.static_dead) {
                break;
            }
            if !fx.later.is_empty() {
                self.make_waiting(fx, &mut out)?;
            }
        }
        let path = fx.path.clone();
        fx.later.retain(|w| w.1 != path);
        fx.leave();
        Ok(out)
    }

    /// Does this function give `n` a value further down? Then it is this variable, also when the module has something of the same name.
    pub fn bound_later(&self, fx: &Fx, n: &str) -> bool {
        fx.bound.contains(n) && !fx.globals.contains(n) && (!fx.is_module || self.lookup(fx.module, n).is_none())
    }
    /// Names that a nested function uses and that this function gives a value further down.
    fn awaits(&self, fx: &Fx, f: &FuncDef) -> Vec<String> {
        let own = self.insts[fx.inst as usize].item.map(|i| self.items[i as usize].def.name.clone());
        let mut v: Vec<String> = syntax::free_names(f).into_iter().filter(|n| {
            *n != f.name && fx.bound.contains(n) && own.as_ref() != Some(n) && match fx.names.get(n) {
                // a shared variable that may have no value yet: whoever reads it asks the cell
                Some(l) => !fx.flow.assigned.contains(&Var::L(*l)) && !fx.flow.dead && !matches!(fx.locals[*l as usize].store, Store::Cell),
                None => self.bound_later(fx, n),
            }
        }).collect();
        v.sort();
        v
    }
    /// Makes the functions that waited for a name and have it now.
    fn make_waiting(&mut self, fx: &mut Fx, out: &mut Vec<TS>) -> Res<()> {
        let mut i = 0;
        while i < fx.later.len() {
            let (f, path) = fx.later[i].clone();
            if path == fx.path && self.awaits(fx, &f).is_empty() {
                fx.later.remove(i);
                let v = self.make_item(fx, &f, f.span)?;
                out.extend(self.assign_local(fx, &f.name, None, v, f.span)?);
                i = 0;
            } else {
                i += 1;
            }
        }
        Ok(())
    }
    /// `f` and functions above it call each other: each of those gets its own copy of the ones that are defined after it.
    fn make_circle(&mut self, fx: &mut Fx, f: &Rc<FuncDef>, out: &mut Vec<TS>) -> Res<()> {
        loop {
            let need = self.awaits(fx, f);
            let waiting: Vec<Rc<FuncDef>> = fx.later.iter().map(|w| w.0.clone()).collect();
            let Some(w) = waiting.iter().find(|w| need.contains(&w.name)) else { return Ok(()) };
            // all that w needs, directly or not
            let mut inner: Vec<Rc<FuncDef>> = vec![];
            let mut todo = self.awaits(fx, w);
            while let Some(n) = todo.pop() {
                if n == w.name || inner.iter().any(|x| x.name == n) {
                    continue;
                }
                let Some(d) = waiting.iter().chain([f]).find(|x| x.name == n) else { return Ok(()) };
                todo.extend(self.awaits(fx, d));
                inner.push(d.clone());
            }
            inner.sort_by_key(|d| (d.span.line, d.span.col));
            let mut whole = (**w).clone();
            let defs = inner.into_iter().map(|d| Stmt { span: d.span, kind: SK::Def(d) });
            whole.body = Some(defs.chain(whole.body.take().unwrap_or_default()).collect());
            fx.later.retain(|x| !Rc::ptr_eq(&x.0, w));
            let whole = Rc::new(whole);
            let v = self.make_item(fx, &whole, w.span)?;
            out.extend(self.assign_local(fx, &whole.name, None, v, w.span)?);
        }
    }

    /// Forgets narrowings that `body` may invalidate.
    fn kill_changed(&mut self, fx: &mut Fx, body: &[Stmt]) {
        let mut set = HashSet::new();
        syntax::changed(body, &mut set);
        for n in set {
            if let Some(a) = n.strip_prefix('.') {
                fx.flow.narrow.retain(|p, _| !p.split('.').skip(1).any(|s| s == a));
            } else if let Some(p) = self.path(fx, &name_expr(&n, Span::default())) {
                fx.flow.narrow.retain(|q, _| q != &p && !q.starts_with(&format!("{p}.")));
            }
        }
    }

    /// At a loop head: local variables that the body assigns stay narrowed if every way back to the head leaves them
    /// narrowed. That is assumed here and verified by `loop_end`; when it is wrong the function is checked again.
    fn loop_start(&mut self, fx: &mut Fx, body: &[Stmt], sp: Span) -> Vec<(String, Ty, (String, u32))> {
        let mut set = HashSet::new();
        syntax::changed(body, &mut set);
        let mut keep = vec![];
        for n in set.iter().filter(|n| !n.starts_with('.')) {
            let Some(p) = self.path(fx, &name_expr(n, Span::default())) else { continue };
            let key = (format!("<loop>{n}"), sp.line << 10 ^ sp.col);
            if let (Some(t), true, false) = (fx.flow.narrow.get(&p), p.starts_with('L'), fx.overrides.contains_key(&key)) {
                keep.push((p, *t, key));
            }
        }
        self.kill_changed(fx, body);
        for (p, t, _) in &keep {
            fx.flow.narrow.insert(p.clone(), *t);
        }
        // what a round deletes may have no value in the next one, nor behind the loop
        for var in self.deleted_in(fx, body) {
            if fx.flow.assigned.remove(&var) {
                fx.in_loops.insert(var);
            }
        }
        keep
    }

    fn loop_end(&mut self, fx: &mut Fx, keep: Vec<(String, Ty, (String, u32))>, conts: Vec<Flow>) {
        let end = fx.flow.clone();
        for (p, t, key) in keep {
            if conts.iter().chain([&end]).any(|f| !f.dead && f.narrow.get(&p) != Some(&t)) {
                fx.overrides.insert(key, INT);
                fx.restart = true;
            }
        }
    }

    pub fn stmt(&mut self, fx: &mut Fx, s: &Stmt, out: &mut Vec<TS>) -> Res<()> {
        fx.open.push((fx.next_stmt, 0));
        fx.next_stmt += 1;
        let r = self.stmt_inner(fx, s, out);
        fx.open.pop();
        r
    }

    /// `x.__dict__` or `vars(x)`: a new dict with the attributes of the object
    pub fn own_dict(&self, fx: &Fx, e: &Expr) -> bool {
        match &e.kind {
            EK::Attr(_, n) => n == "__dict__",
            EK::Call(f, a) => a.len() == 1 && matches!(&f.kind, EK::Name(n) if n == "vars" && !fx.names.contains_key(n) && self.lookup(fx.module, n).is_none()),
            EK::Paren(x) => self.own_dict(fx, x),
            _ => false,
        }
    }
    pub fn dict_is_a_copy(sp: Span) -> Error {
        Error::new(sp, "the attributes of an object cannot be changed through its __dict__: it is a new dict with their values").hint("write obj.name = value for each of them")
    }
    fn stmt_inner(&mut self, fx: &mut Fx, s: &Stmt, out: &mut Vec<TS>) -> Res<()> {
        let sp = s.span;
        let places: &[Expr] = match &s.kind { SK::Assign(t, _) => t, SK::AugAssign(t, ..) => std::slice::from_ref(t), SK::Del(v) => v, _ => &[] };
        if let Some(t) = places.iter().find(|t| matches!(&t.kind, EK::Index(b, _) if self.own_dict(fx, b))) {
            return Err(Self::dict_is_a_copy(t.span));
        }
        let mut push = |k: SX| out.push(TS { k, sp });
        match &s.kind {
            SK::Pass => {}
            // what stands above it in a generator of the library runs when the generator is made; see `begins` in cgen/mod.rs
            SK::Expr(Expr { kind: EK::Call(f, a), .. }) if a.is_empty() && fx.yields.is_some() && self.modules[fx.module].is_std && matches!(&f.kind, EK::Name(n) if n == "__begin") => {
                push(SX::Yield(te(TX::Op("generator.begin", vec![]), fx.yields.unwrap(), sp)));
            }
            SK::Expr(e) => {
                if let EK::Str(_) = e.kind {
                    return Ok(()); // docstring
                }
                let v = match self.comp_statement(fx, e)? {
                    Some(v) => v,
                    None => self.expr(fx, e, None)?,
                };
                if self.t.sh(v.ty) == NEVER {
                    fx.flow.dead = true;
                }
                if matches!(self.t.k(v.ty), TyK::Item(_)) && !matches!(e.kind, EK::Call(..)) {
                    return Err(Error::new(sp, "this function is not called").hint("add parentheses to call it"));
                }
                if matches!(&e.kind, EK::Cmp(_, r) if r[0].0 == CmpOp::Eq) && !self.from_python(fx.module) {
                    return Err(Error::new(sp, "the result of this comparison is not used").hint("use '=' to assign"));
                }
                push(SX::Expr(v));
            }
            SK::Assign(targets, v) => {
                if targets.len() == 1 {
                    let was = std::mem::replace(&mut self.postpone, fx.is_module);
                    let ss = self.assign(fx, &targets[0], v, sp);
                    self.postpone = was;
                    out.extend(ss?);
                    if fx.is_module && !self.deferred.is_empty() {
                        self.settle_deferred(Some(fx), false)?;
                    }
                } else {
                    let v = self.value(fx, v, None)?;
                    if let Some(None) = self.is_weak(fx, &v) {
                        // a = b = 0.0 in a loop on the graphics card: every variable finds its type by itself (see widen.rs)
                        for x in targets {
                            let ss = self.assign_value(fx, x, v.clone(), sp)?;
                            out.extend(ss);
                        }
                        return Ok(());
                    }
                    let l = self.temp(fx, v.ty, sp);
                    let t = self.local(fx, l, sp);
                    push(SX::Set(t.clone(), v));
                    for x in targets {
                        let ss = self.assign_value(fx, x, t.clone(), sp)?;
                        out.extend(ss);
                    }
                }
            }
            SK::AnnAssign(t, ty, v) => {
                let ty = self.resolve_type(ty, fx.module, &fx.tparams.clone())?;
                if ty == UNIT {
                    return err(sp, "a variable cannot have type None");
                }
                match &t.kind {
                    EK::Name(n) => {
                        let v = match v {
                            Some(v) => {
                                let v = self.value(fx, v, Some(ty));
                                let v = self.or_loosen(v, fx.module, t.span)?;
                                Some(match self.convert(Some(fx), v, ty)? {
                                    Ok(v) => v,
                                    Err(v) if self.widen_source(fx, &v, ty)? => self.stand_in(ty, sp)?,
                                    Err(_) if self.loosen(fx.module, t.span)? => self.stand_in(ty, sp)?,
                                    Err(v) => return Err(if matches!(self.t.k(v.ty), TyK::Item(_)) { self.fn_mismatch(&v, ty) } else { self.mismatch(&v, ty, &format!("'{n}'")) }),
                                })
                            }
                            None => None,
                        };
                        let ss = self.declare_annotated(fx, n, ty, v, sp)?;
                        out.extend(ss);
                    }
                    _ => {
                        if let Some(v) = v {
                            let ss = self.assign(fx, t, v, sp)?;
                            out.extend(ss);
                        }
                    }
                }
            }
            SK::AugAssign(t, op, v) => {
                let ss = self.aug_assign(fx, t, *op, v, sp)?;
                out.extend(ss);
            }
            SK::If(c, a, b) => {
                let (test, f) = self.cond(fx, c)?;
                let (pre, c) = super::exprs::decided(c, test);
                if let TX::Bool(k) = c.k {
                    out.extend(pre);
                    // decided at compile time: only the live branch is checked and generated
                    if k {
                        self.apply(fx, &f.yes, &f.yes_vars);
                    } else {
                        self.apply(fx, &f.no, &f.no_vars);
                    }
                    for s in if k { a } else { b } {
                        self.stmt(fx, s, out)?;
                        if fx.static_dead {
                            break;
                        }
                    }
                    // `if isinstance(x, list): return ...`: what follows is for other types
                    fx.static_dead = fx.flow.dead;
                    return Ok(());
                }
                let base = fx.flow.clone();
                self.apply(fx, &f.yes, &f.yes_vars);
                let x = self.block(fx, a)?;
                let f1 = std::mem::replace(&mut fx.flow, base);
                self.apply(fx, &f.no, &f.no_vars);
                let y = self.block(fx, b)?;
                let f2 = std::mem::take(&mut fx.flow);
                fx.flow = self.merge_flow(f1, f2);
                push(SX::If(c, x, y));
            }
            SK::While(c, body, orelse) => {
                let keep = self.loop_start(fx, body, sp);
                self.forget_walrus(fx, c, &mut Default::default());
                let before_vars = fx.flow.assigned.clone();
                let (c, f) = self.cond(fx, c)?;
                let base = fx.flow.clone();
                self.apply(fx, &f.yes, &f.yes_vars);
                let mut path = fx.path.clone();
                path.push(fx.open.last().map_or((0, 0), |s| (s.0, s.1 + 1)));
                fx.loops.push(LoopCx { breaks: vec![], conts: vec![], par: false, path });
                let b = self.block(fx, body)?;
                let l = fx.loops.pop().unwrap();
                self.loop_end(fx, keep, l.conts);
                fx.flow = base;
                let _ = before_vars;
                self.apply(fx, &f.no, &f.no_vars);
                if matches!(c.k, TX::Bool(true)) {
                    fx.flow.dead = true;
                }
                let e = self.block(fx, orelse)?;
                for x in l.breaks {
                    fx.flow = self.merge_flow(std::mem::take(&mut fx.flow), x);
                }
                push(SX::While(c, b, e));
            }
            SK::For { target, iter, body, orelse, parallel } => {
                if *parallel {
                    let s = self.parallel_for(fx, target, iter, body, orelse, sp)?;
                    out.extend(s);
                } else {
                    let s = self.for_loop(fx, target, iter, body, orelse, sp)?;
                    out.extend(s);
                }
            }
            SK::Break | SK::Continue => {
                let word = if matches!(s.kind, SK::Break) { "break" } else { "continue" };
                let flow = fx.flow.clone();
                match fx.loops.last_mut() {
                    None => return err(sp, format!("'{word}' outside a loop")),
                    Some(l) if l.par && word == "break" => return err(sp, "'break' cannot leave a parallel loop"),
                    Some(l) => {
                        if word == "break" {
                            l.breaks.push(flow);
                        } else {
                            l.conts.push(flow);
                        }
                    }
                }
                fx.flow.dead = true;
                push(if word == "break" { SX::Break } else { SX::Continue });
            }
            SK::Return(v) => {
                if fx.is_module {
                    return err(sp, "'return' outside a function");
                }
                if fx.par.is_some() {
                    return err(sp, "'return' cannot leave a parallel loop");
                }
                if fx.in_finally {
                    return err(sp, "'return' is not allowed in a 'finally' block");
                }
                if fx.init_of.is_some() {
                    let def = self.insts[fx.inst as usize].def.clone();
                    self.finish_init(fx, &def)?;
                }
                if fx.yields.is_some() {
                    if v.is_some() {
                        return err(sp, "a generator cannot return a value");
                    }
                    fx.flow.dead = true;
                    push(SX::Return(None));
                    return Ok(());
                }
                let k = self.return_stmt(fx, v.as_ref(), sp)?;
                fx.flow.dead = true;
                push(k);
            }
            SK::Raise(v) => {
                let k = match v {
                    None => {
                        if !fx.in_except {
                            return Err(Error::new(sp, "a bare 'raise' works only inside 'except'").hint("raise a specific error: raise ValueError(\"...\")"));
                        }
                        SX::Raise(None)
                    }
                    Some(e) => {
                        let v = match self.class_of(fx, e) {
                            Some(c) => self.construct(fx, c, None, vec![], None, sp)?,
                            None => self.value(fx, e, None)?,
                        };
                        if self.is_py(v.ty) {
                            fx.flow.dead = true;
                            let v = self.py_op("py.raise", vec![v], UNIT, sp);
                            push(SX::Expr(v));
                            return Ok(());
                        }
                        if self.t.sh(v.ty) == NEVER {
                            fx.flow.dead = true;
                            push(SX::Expr(v));
                            return Ok(());
                        }
                        let base = self.base_exception();
                        if self.adt(v.ty).is_none() || !self.is_sub(v.ty, base)? {
                            return Err(Error::new(e.span, format!("only exceptions can be raised, not {}", self.t.show(v.ty)))
                                .hint("raise ValueError(\"message\"), or make your class inherit from Exception"));
                        }
                        SX::Raise(Some(v))
                    }
                };
                fx.flow.dead = true;
                push(k);
            }
            SK::Assert(Expr { kind: EK::Tuple(v), span }, None) if !v.is_empty() => {
                return Err(Error::new(*span, "this assert is always true: it checks a tuple").hint("remove the parentheses: assert condition, \"message\""));
            }
            SK::Assert(c, msg) => {
                let ss = self.assert_stmt(fx, c, msg.as_ref(), sp)?;
                out.extend(ss);
            }
            SK::Try { body, handlers, orelse, finally } => {
                let k = self.try_stmt(fx, body, handlers, orelse, finally)?;
                push(k);
            }
            SK::With(items, body) => {
                let ss = self.with_stmt(fx, items, body, sp)?;
                out.extend(ss);
            }
            SK::Match(e, cases) => {
                let ss = self.match_stmt(fx, e, cases, sp)?;
                out.extend(ss);
            }
            SK::Del(v) => {
                for x in v {
                    let k = self.del(fx, x)?;
                    if let Some(k) = k {
                        out.push(TS { k: SX::Expr(k), sp });
                    }
                }
            }
            SK::Global(names) => {
                for n in names {
                    if !matches!(self.lookup(fx.module, n), Some(Sym::Global(_))) && !fx.is_module && self.later_global(fx.module, n, sp).is_none() {
                        return Err(Error::new(sp, format!("global '{n}' is not defined")).hint("assign it at the top level of the module first"));
                    }
                }
            }
            SK::Nonlocal(names) => {
                for n in names {
                    let ok = fx.names.get(n).is_some_and(|l| matches!(fx.locals[*l as usize].store, Store::EnvCell(_)));
                    if !ok {
                        return err(sp, format!("no outer function variable '{n}' to rebind"));
                    }
                }
            }
            SK::Yield(v) => {
                let Some(t) = fx.yields else { return err(sp, "'yield' outside a function") };
                let v = match v {
                    Some(v) => self.value(fx, v, Some(t))?,
                    None => self.value(fx, &mk_expr(EK::None, sp), Some(t))?,
                };
                let v = self.coerce(fx, v, t, "the yielded value")?;
                push(SX::Yield(v));
            }
            SK::YieldFrom(e) => {
                let n = self.fresh(closing::FROM);
                let body = vec![Stmt { kind: SK::Yield(Some(name_expr(&n, sp))), span: sp }];
                let ss = self.for_loop(fx, &name_expr(&n, sp), e, &body, &[], sp)?;
                out.extend(ss);
            }
            SK::Def(f) => {
                if fx.is_module {
                    if fx.path.len() != 1 || fx.open.len() != 1 {
                        // inside of if, for, with ...: a function value
                        let v = self.make_item(fx, f, f.span)?;
                        let ss = self.assign_name(fx, &f.name, None, v, f.span)?;
                        out.extend(ss);
                        return Ok(());
                    }
                    for d in &f.decorators {
                        if !matches!(d.0.as_str(), "inline" | "noinline" | "vertex" | "fragment") && !d.0.starts_with("gpu") {
                            return Err(Error::new(d.1, format!("decorator '@{}' is not supported", d.0)).hint("call the wrapper explicitly: g = wrapper(f)"));
                        }
                    }
                    return Ok(());
                }
                if f.body.is_none() {
                    return err(f.span, "this function needs a body");
                }
                if !fx.later.is_empty() {
                    self.make_circle(fx, f, out)?;
                }
                if !self.awaits(fx, f).is_empty() && f.decorators.is_empty() {
                    fx.later.push((f.clone(), fx.path.clone()));
                    return Ok(());
                }
                let v = self.make_item(fx, f, f.span)?;
                let ss = self.assign_local(fx, &f.name, None, v, f.span)?;
                out.extend(ss);
            }
            SK::Class(c) => {
                if !fx.is_module || fx.path.len() != 1 || fx.open.len() != 1 {
                    return err(c.span, "classes must be defined at the top level of a module");
                }
                self.class_statement(fx, c, out)?;
            }
            SK::TypeAlias(..) | SK::Test(..) => {
                if !fx.is_module || fx.path.len() != 1 {
                    return err(sp, "this must be at the top level of a module");
                }
                if let SK::Test(n, f) = &s.kind {
                    let m = fx.module;
                    if !self.modules[m].is_std {
                        self.sync_globals(fx);
                        self.tests_pending(n, f, m);
                    }
                }
            }
            SK::Import(_) | SK::FromImport(..) => {
                if !fx.is_module || fx.path.len() != 1 {
                    return Err(Error::new(sp, "imports must be at the top level of the module").hint("move it to the top of the file"));
                }
            }
        }
        Ok(())
    }

    fn tests_pending(&mut self, n: &str, f: &Rc<FuncDef>, m: ModId) {
        self.pending_tests.push((n.to_string(), f.clone(), m));
    }

    pub fn base_exception(&mut self) -> Ty {
        let c = self.prelude_class("BaseException");
        self.t.mk(TyK::Adt(c, vec![]))
    }
    pub fn exception_type(&mut self) -> Ty {
        let Some(Sym::Class(c)) = self.modules[self.prelude].names.get("Exception").cloned() else { panic!("prelude lacks Exception") };
        self.t.mk(TyK::Adt(c, vec![]))
    }

    fn return_stmt(&mut self, fx: &mut Fx, v: Option<&Expr>, sp: Span) -> Res<SX> {
        fx.returns += 1;
        let ret = self.t.sh(fx.ret);
        let def = self.insts[fx.inst as usize].def.clone();
        let written = |c: &mut Self| if def.ret.is_some() { c.loosen(fx.module, def.span) } else { Ok(false) };
        let Some(e) = v else {
            return Ok(match self.t.k(ret).clone() {
                TyK::Unit => SX::Return(None),
                TyK::Opt(_) => SX::Return(Some(te(TX::None, ret, sp))),
                TyK::Var(_) => {
                    self.t.unify(ret, UNIT);
                    SX::Return(None)
                }
                _ if written(self)? => return err(sp, "restart"),
                _ => return err(sp, format!("this function must return {}", self.t.show(ret))),
            });
        };
        let v = self.expr(fx, e, if self.t.is_var(ret) { None } else { Some(ret) });
        let v = match v {
            v if def.ret.is_some() => self.or_loosen(v, fx.module, def.span)?,
            // `return [n]` where the return before gave a list of texts
            Err(x) if x.msg != "restart" && !x.infer && !self.t.is_var(ret) && self.need_flags(fx)? => return Ok(SX::Return(Some(self.stand_in(ret, sp)?))),
            v => v?,
        };
        let vt = self.t.sh(v.ty);
        if vt == UNIT || vt == NEVER {
            if vt == NEVER {
                fx.returns -= 1;
                return Ok(SX::Expr(v));
            }
            if ret == UNIT || self.t.unify(ret, UNIT) {
                return Ok(if matches!(v.k, TX::None) { SX::Return(None) } else { SX::Block(vec![TS { k: SX::Expr(v), sp }, TS { k: SX::Return(None), sp }]) });
            }
            if let TyK::Opt(_) = self.t.k(ret) {
                // `return f()` with an f that returns nothing gives None, as in Python; other ways of this function say `return` or return a value
                fx.nothing = true;
                let none = te(TX::None, ret, sp);
                return Ok(SX::Block(vec![TS { k: SX::Expr(v), sp }, TS { k: SX::Return(Some(none)), sp }]));
            }
            if def.ret.is_some() && self.loosen(fx.module, def.span)? {
                return err(sp, "restart");
            }
            return err(sp, format!("this returns nothing but the function returns {}", self.t.show(ret)));
        }
        let annotated = self.insts[fx.inst as usize].def.ret.is_some();
        // `-> int` in a .py file, and the value comes from a list with several types: only the running program knows whether it is an int, and Python does not care
        if annotated && self.of_many_types(fx, v.ty, ret) && self.loosen(fx.module, def.span)? {
            return Ok(SX::Return(Some(self.stand_in(ret, sp)?)));
        }
        match self.convert(Some(fx), v, ret)? {
            Ok(v) => Ok(SX::Return(Some(v))),
            Err(v) if annotated && self.widen_source(fx, &v, ret)? => Ok(SX::Return(Some(self.stand_in(ret, sp)?))),
            Err(_) if annotated && self.loosen(fx.module, def.span)? => Ok(SX::Return(Some(self.stand_in(ret, sp)?))),
            Err(v) if annotated => Err(if ret == UNIT {
                Error::new(v.sp, format!("this function returns None but this is {}", self.t.show(v.ty))).hint("fix the return type annotation")
            } else {
                self.mismatch(&v, ret, "the return value")
            }),
            Err(v) => {
                if self.insts[fx.inst as usize].ret_used {
                    // a recursive function: the next check starts with the common type
                    if let Some(j) = self.widest(ret, v.ty)? {
                        let s = self.result_spot(fx.inst);
                        if self.note_type(s, j)? {
                            return Ok(SX::Return(Some(self.stand_in(ret, sp)?)));
                        }
                    }
                    if self.need_flags(fx)? {
                        return Ok(SX::Return(Some(self.stand_in(ret, sp)?)));
                    }
                    return Err(Error::new(sp, format!("this recursive function returns both {} and {}", self.t.show(ret), self.t.show(v.ty))).hint("annotate its return type"));
                }
                match self.join(ret, v.ty)? {
                    Some(j) => {
                        fx.overrides.insert(("<return>".into(), 0), j);
                        fx.restart = true;
                        err(sp, "restart")
                    }
                    None if self.need_flags(fx)? => Ok(SX::Return(Some(self.stand_in(ret, sp)?))),
                    None => Err(Error::new(v.sp, format!("this function returns {} here but {} elsewhere", self.t.show(v.ty), self.t.show(ret)))
                        .hint("all 'return's need one type; use an optional, a base class or an enum")),
                }
            }
        }
    }

    fn assert_stmt(&mut self, fx: &mut Fx, c: &Expr, msg: Option<&Expr>, sp: Span) -> Res<Vec<TS>> {
        let mut pre = vec![];
        // For `assert a == b` keep both values so that the failure message can show them.
        let mut shown = vec![];
        if let (EK::Cmp(a, rest), None) = (&c.kind, msg) {
            if let ([(op, b)], true) = (&rest[..], true) {
                if !matches!(op, CmpOp::In | CmpOp::NotIn | CmpOp::Is | CmpOp::IsNot) && !matches!(b.kind, EK::None) {
                    let l = self.value(fx, a, None)?;
                    let r = self.value(fx, b, Some(l.ty))?;
                    let (lt, rt) = (self.temp(fx, l.ty, l.sp), self.temp(fx, r.ty, r.sp));
                    // comparing first lets literals adapt to the other side
                    let (x, y) = (self.local(fx, lt, l.sp), self.local(fx, rt, r.sp));
                    pre.push(TS { k: SX::Set(x.clone(), l), sp });
                    pre.push(TS { k: SX::Set(y.clone(), r), sp });
                    let test = self.compare(fx, *op, x.clone(), y.clone(), sp)?;
                    self.need(Need::Show, x.ty, sp);
                    self.need(Need::Show, y.ty, sp);
                    shown = vec![x, y];
                    let e = self.assert_fail(fx, sp, &shown)?;
                    pre.push(TS { k: SX::If(te(TX::Not(bx(test)), BOOL, sp), vec![TS { k: SX::Raise(Some(e)), sp }], vec![]), sp });
                    return Ok(pre);
                }
            }
        }
        let (t, f) = self.cond(fx, c)?;
        let e = match msg {
            Some(m) => {
                let saved = fx.flow.clone();
                self.apply(fx, &f.no, &f.no_vars);
                let m = self.value(fx, m, None)?;
                fx.flow = saved;
                self.need(Need::Show, m.ty, m.sp);
                let m = if self.t.sh(m.ty) == STR { m } else { te(TX::FStr(vec![FP::Val(m, false, None)]), STR, sp) };
                let c = self.prelude_class("AssertionError");
                self.construct(fx, c, None, calls::te_args(vec![m]), None, sp)?
            }
            None => self.assert_fail(fx, sp, &shown)?,
        };
        self.apply(fx, &f.yes, &f.yes_vars);
        pre.push(TS { k: SX::If(te(TX::Not(bx(t)), BOOL, sp), vec![TS { k: SX::Raise(Some(e)), sp }], vec![]), sp });
        Ok(pre)
    }

    fn assert_fail(&mut self, fx: &mut Fx, sp: Span, shown: &[TE]) -> Res<TE> {
        let line = source_line(sp.file, sp.line).unwrap_or_default();
        let text = line.trim().trim_start_matches("assert").trim().to_string();
        let mut parts = vec![FP::Lit(text)];
        if let [a, b] = shown {
            parts.push(FP::Lit("  (left: ".into()));
            parts.push(FP::Val(a.clone(), true, None));
            parts.push(FP::Lit(", right: ".into()));
            parts.push(FP::Val(b.clone(), true, None));
            parts.push(FP::Lit(")".into()));
        }
        // the program sees no text, as in Python; the report shows what was compared: the last field, _detail
        let c = self.prelude_class("AssertionError");
        let mut e = self.construct(fx, c, None, vec![], None, sp)?;
        if let TX::New(None, fields, _) = &mut e.k {
            *fields.last_mut().expect("the fields of an exception") = te(TX::FStr(parts), STR, sp);
        }
        Ok(e)
    }

    pub fn prelude_has(&self, n: &str) -> bool {
        matches!(self.modules[self.prelude].names.get(n), Some(Sym::Class(_)))
    }

    pub fn prelude_class(&self, n: &str) -> u32 {
        match self.modules[self.prelude].names.get(n) {
            Some(Sym::Class(c)) => *c,
            _ => panic!("prelude lacks {n}"),
        }
    }

    // ---------------------------------------------------------------- assignment

    /// `best = min(best, x)` in a parallel loop, where `best` comes from outside of it: a reduction like `total += x`.
    fn min_max_reduction(&mut self, fx: &mut Fx, n: &str, v: &Expr, sp: Span) -> Res<Option<Vec<TS>>> {
        let (Some(p), Some(&l), Some((op, me))) = (&fx.par, fx.names.get(n), min_max_of(n, v)) else { return Ok(None) };
        let EK::Call(f, args) = &v.kind else { unreachable!() };
        let builtin = matches!(&f.kind, EK::Name(f) if !fx.names.contains_key(f) && self.lookup(fx.module, f).is_none());
        let ty = fx.locals[l as usize].ty;
        if l >= p.base || !builtin || !self.t.is_num(ty) {
            return Ok(None);
        }
        self.add_reduction(fx, n, l, op, sp)?;
        let rest: Vec<Arg> = args.iter().enumerate().filter(|(k, _)| *k != me).map(|(_, a)| a.clone()).collect();
        let r = match &rest[..] {
            [a] => self.value(fx, &a.value, Some(ty))?,
            _ => self.value(fx, &mk_expr(EK::Call(f.clone(), rest), sp), Some(ty))?,
        };
        let r = self.coerce(fx, r, ty, &format!("'{n}'"))?;
        let place = te(TX::Local(l), ty, sp);
        Ok(Some(vec![TS { k: SX::Set(place.clone(), te(TX::Bin(op, bx(place), bx(r)), ty, sp)), sp }]))
    }
    /// Notes that a parallel loop accumulates the outer variable `l`.
    fn add_reduction(&mut self, fx: &mut Fx, n: &str, l: LocalId, op: BinOp, sp: Span) -> Res<()> {
        let p = fx.par.as_mut().unwrap();
        match p.reductions.iter().find(|(r, _)| *r == l) {
            Some((_, o)) if *o != op => return err(sp, format!("'{n}' is accumulated with two different operators")),
            Some(_) => {}
            None if p.captures.contains(&l) => return err(sp, format!("'{n}' is read in this parallel loop and cannot also be accumulated")),
            None => p.reductions.push((l, op)),
        }
        Ok(())
    }

    fn assign(&mut self, fx: &mut Fx, target: &Expr, v: &Expr, sp: Span) -> Res<Vec<TS>> {
        if let Some(t) = self.object_slice(fx, target)? {
            return self.assign(fx, &t, v, sp);
        }
        match &target.kind {
            EK::Name(n) => {
                if let Some(r) = self.min_max_reduction(fx, n, v, sp)? {
                    return Ok(r);
                }
                let want = match fx.names.get(n) {
                    Some(&l) => Some(fx.locals[l as usize].ty),
                    None => match self.modules[fx.module].names.get(n) {
                        Some(Sym::Global(g)) if fx.is_module || fx.globals.contains(n) => Some(self.globals[*g as usize].ty),
                        _ => None,
                    },
                };
                // a non-empty literal may start a new variable of another type
                let literal = match &v.kind {
                    EK::List(_) | EK::Set(_) | EK::Dict(_) | EK::Comp { .. } | EK::Int(_) => true,
                    _ => false,
                };
                let free = literal && match (fx.names.get(n), self.modules[fx.module].names.get(n)) {
                    (Some(l), _) => fx.is_private(*l) && !self.is_annotated(fx, *l) && fx.decl_path.get(l).is_some_and(|d| fx.may_shadow(d)),
                    (None, Some(Sym::Global(g))) => {
                        fx.is_module && !self.globals[*g as usize].used_in_fn && !fx.annotated_globals.contains(g) && fx.global_decl.get(g).is_some_and(|d| fx.may_shadow(&d.0))
                    }
                    _ => false,
                };
                // xs = [] again: another list, perhaps of another type
                let empty = matches!(&v.kind, EK::List(x) if x.is_empty()) || matches!(&v.kind, EK::Dict(x) if x.is_empty());
                let v = self.value(fx, v, want.filter(|w| !free && !self.t.is_var(*w)))?;
                fx.force_new = free && empty;
                self.assign_name(fx, n, None, v, sp)
            }
            EK::Attr(..) | EK::Index(..) | EK::Slice(..) => {
                if let Some(r) = self.behind_method(fx, target, copies::Deed::Set(v), sp)? {
                    return Ok(r);
                }
                if let Some(r) = self.setter(fx, target, |c, fx, t| c.value(fx, v, t), sp)? {
                    return Ok(r);
                }
                // `obj[i] = v` on a user class is a method call
                if let EK::Index(b, i) = &target.kind {
                    let bv = self.item_owner(fx, b, i)?;
                    if self.adt(bv.ty).is_some() {
                        let mut pre = vec![];
                        if let Some(place) = self.element(fx, bv.clone(), i, true, &mut pre, sp)? {
                            let v = self.value(fx, v, Some(place.ty))?;
                            pre.extend(self.store(fx, target, place, v, sp)?);
                            return Ok(pre);
                        }
                        if self.find_method(bv.ty, "__setitem__")?.is_none() {
                            return Err(Error::new(target.span, format!("{} does not support item assignment", self.t.show(bv.ty))).hint("define __setitem__"));
                        }
                        if !is_simple(v) {
                            let want = self.wanted(bv.ty, "__setitem__", 2)?;
                            match (self.value(fx, i, None), self.value(fx, v, want)) {
                                (Err(e), _) | (_, Err(e)) if e.msg == "restart" => return Err(e),
                                (Ok(k), Ok(x)) if self.comes_first(fx, &x, &[&bv, &k]) => {
                                    let mut pre = vec![];
                                    let x = self.before(fx, x, &mut pre)?;
                                    let r = self.method_call_te(fx, bv, "__setitem__", vec![k, x], sp)?;
                                    pre.push(TS { k: SX::Expr(r), sp });
                                    return Ok(pre);
                                }
                                _ => {}
                            }
                        }
                        let a = [i, v].map(|x: &Expr| Arg { name: None, star: false, value: x.clone() });
                        let r = self.method_call(fx, bv, "__setitem__", &a, None, sp)?;
                        return Ok(vec![TS { k: SX::Expr(r), sp }]);
                    }
                }
                let place = self.place(fx, target)?;
                let v = self.value(fx, v, Some(place.ty))?;
                self.store(fx, target, place, v, sp)
            }
            EK::Tuple(ts) | EK::List(ts) => {
                // xs[0], ys[1] = 2, 1 for lists of u8: each number is one of its place
                let mut v = v.clone();
                if let EK::Tuple(vs) = &mut v.kind {
                    if vs.len() == ts.len() && !ts.iter().any(|t| matches!(t.kind, EK::Star(_))) {
                        for (t, v) in ts.iter().zip(vs) {
                            let number = matches!(&v.kind, EK::Int(_) | EK::Float(_)) || matches!(&v.kind, EK::Un(UnOp::Neg, x) if matches!(x.kind, EK::Int(_) | EK::Float(_)));
                            if !number || !matches!(t.kind, EK::Index(..) | EK::Attr(..)) || has_call(t) {
                                continue;
                            }
                            let ty = match &t.kind {
                                EK::Index(b, _) => match self.value(fx, b, None).map(|b| self.t.k(b.ty).clone()) {
                                    Ok(TyK::List(e)) => e,
                                    _ => continue,
                                },
                                _ => match self.expr(fx, t, None) {
                                    Ok(e) => e.ty,
                                    _ => continue,
                                },
                            };
                            if matches!(self.t.k(ty), TyK::Int(k) if *k != IntK::I64) && !matches!(v.kind, EK::Float(_)) || matches!(self.t.k(ty), TyK::F32) {
                                let kind = EK::Call(Box::new(name_expr(&self.t.show(ty), v.span)), vec![Arg { name: None, star: false, value: v.clone() }]);
                                *v = mk_expr(kind, v.span);
                            }
                        }
                    }
                }
                if let (EK::Tuple(vs), false) = (&v.kind, ts.iter().any(|t| matches!(t.kind, EK::Star(_)))) {
                    if vs.len() == ts.len() && !vs.iter().any(|v| matches!(v.kind, EK::Star(_))) {
                        // a, b = w, self.names: every object gets a variable of its own. In one tuple the race check would take them for parts of one thing.
                        let vals = vs.iter().map(|v| self.value(fx, v, None)).collect::<Res<Vec<_>>>()?;
                        let plain = |t: Ty| matches!(self.t.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str | TyK::Var(_) | TyK::Py | TyK::Unit);
                        // a, b = 0.0, 0.0 in a loop on the graphics card: each is a plain number by itself (see widen.rs, is_weak)
                        if vals.iter().any(|v| self.is_weak(fx, v).is_some()) {
                            let (mut out, mut held) = (vec![], vec![]);
                            for v in vals {
                                if is_const(&v) {
                                    held.push(v);
                                    continue;
                                }
                                let l = self.temp(fx, v.ty, sp);
                                let t = self.local(fx, l, sp);
                                let v = self.coerce(fx, v, t.ty, "this value")?;
                                out.push(TS { k: SX::Set(t.clone(), v), sp });
                                held.push(t);
                            }
                            for (t, v) in ts.iter().zip(held) {
                                out.extend(self.assign_value(fx, t, v, sp)?);
                            }
                            return Ok(out);
                        }
                        if vals.iter().all(|v| plain(v.ty)) {
                            let ty = self.t.mk(TyK::Tuple(vals.iter().map(|v| v.ty).collect()));
                            return self.assign_value(fx, target, te(TX::Tuple(vals), ty, sp), sp);
                        }
                        let (mut out, mut held) = (vec![], vec![]);
                        // a, b = [0.0] * 8, [0.0] * 8: nothing on the right uses these variables, so each value goes straight into its own
                        // (inside of a try a handler could see that the first one is set when a later one raises)
                        let apart = (fx.try_depth == 0 || vs[1..].iter().all(cannot_raise)) && ts.iter().all(|t| match &t.kind {
                            EK::Name(n) => !self.is_global_scope(fx, n) && fx.names.get(n).is_none_or(|l| fx.is_private(*l)) && !vs.iter().any(|v| syntax::uses_name(v, n) || syntax::sets_name(v, n)),
                            _ => false,
                        });
                        if apart {
                            for (t, v) in ts.iter().zip(vals) {
                                out.extend(self.assign_value(fx, t, v, sp)?);
                            }
                            return Ok(out);
                        }
                        for v in vals {
                            let l = self.temp(fx, v.ty, sp);
                            let t = self.local(fx, l, sp);
                            let v = self.coerce(fx, v, t.ty, "this value")?;
                            out.push(TS { k: SX::Set(t.clone(), v), sp });
                            held.push(t);
                        }
                        for (t, v) in ts.iter().zip(held) {
                            out.extend(self.assign_value(fx, t, v, sp)?);
                        }
                        return Ok(out);
                    }
                }
                // a, b = map(int, s.split()): all elements at once
                let all = self.lazy(&v) && !matches!(&v.kind, EK::Call(_, a) if a.iter().any(|a| a.star));
                let v = if all { self.list_of(fx, &v, sp)? } else { self.value(fx, &v, None)? };
                self.assign_value(fx, target, v, sp)
            }
            EK::Star(_) => err(target.span, "a starred target must be part of a list: first, *rest = xs"),
            _ => err(target.span, "cannot assign to this expression"),
        }
    }

    /// Assigns an already evaluated value.
    pub fn assign_value(&mut self, fx: &mut Fx, target: &Expr, v: TE, sp: Span) -> Res<Vec<TS>> {
        match &target.kind {
            EK::Name(n) => self.assign_name(fx, n, None, v, sp),
            EK::Tuple(ts) | EK::List(ts) => {
                let mut out = vec![];
                let any_star = ts.iter().any(|t| matches!(t.kind, EK::Star(_)));
                let v = match self.t.k(v.ty).clone() {
                    TyK::Py => {
                        let t = self.t.list(PY);
                        self.coerce(fx, v, t, "the values to unpack")?
                    }
                    TyK::Iter(_) | TyK::Set(_) | TyK::Dict(..) => self.to_list(fx, v, sp)?,
                    TyK::Str if any_star => self.to_list(fx, v, sp)?,
                    TyK::Adt(..) if self.is_named(v.ty) => self.as_tuple(fx, v)?,
                    TyK::Adt(..) if self.is_vartuple(v.ty).is_some() => self.vartuple_list(v)?,
                    TyK::Adt(..) if self.find_method(v.ty, "__iter__")?.is_some() => self.to_list(fx, v, sp)?,
                    _ => v,
                };
                let v = if matches!(v.k, TX::Local(l) if fx.locals[l as usize].name.starts_with('$')) {
                    v
                } else {
                    let l = self.temp(fx, v.ty, sp);
                    let t = self.local(fx, l, sp);
                    let v = self.coerce(fx, v, t.ty, "the values to unpack")?; // an earlier attempt may have found another type
                    out.push(TS { k: SX::Set(t.clone(), v), sp });
                    t
                };
                let star = ts.iter().position(|t| matches!(t.kind, EK::Star(_)));
                let need = ts.len() - star.is_some() as usize;
                match self.t.k(v.ty).clone() {
                    TyK::Tuple(items) => {
                        if (star.is_none() && items.len() != ts.len()) || items.len() < need {
                            return err(target.span, format!("cannot unpack a tuple of {} into {} name(s)", items.len(), ts.len()));
                        }
                        let get = |i: usize| te(TX::TupleGet(bx(v.clone()), i as u32), items[i], sp);
                        for (k, t) in ts.iter().enumerate() {
                            match star {
                                Some(s) if k == s => {
                                    let EK::Star(inner) = &t.kind else { unreachable!() };
                                    let vals: Vec<TE> = (s..items.len() - (need - s)).map(get).collect();
                                    let mut ty = match vals.first() {
                                        Some(x) => x.ty,
                                        None => self.t.var(sp, "element"),
                                    };
                                    for x in &vals {
                                        ty = self.join(ty, x.ty)?.ok_or_else(|| Error::new(t.span, "the starred values have different types"))?;
                                    }
                                    let vals = vals.into_iter().map(|x| self.coerce(fx, x, ty, "this element")).collect::<Res<Vec<_>>>()?;
                                    let lt = self.t.list(ty);
                                    out.extend(self.assign_value(fx, inner, te(TX::List(vals), lt, sp), sp)?);
                                }
                                Some(s) if k > s => out.extend(self.assign_value(fx, t, get(items.len() - (ts.len() - k)), sp)?),
                                _ => out.extend(self.assign_value(fx, t, get(k), sp)?),
                            }
                        }
                    }
                    TyK::List(_) | TyK::Str => {
                        let elem = if let TyK::List(t) = self.t.k(v.ty) { *t } else { STR };
                        let n = te(TX::Int(need as i128), INT, sp);
                        let exact = te(TX::Bool(star.is_none()), BOOL, sp);
                        out.push(TS { k: SX::Expr(te(TX::Op("unpack.check", vec![v.clone(), n, exact]), UNIT, sp)), sp });
                        let int = |i: i64| te(TX::Int(i as i128), INT, sp);
                        // xs[1], *rest = xs: all values are taken out before the first one is stored, unless storing them cannot change the list
                        let direct = ts.iter().all(only_names);
                        let mut parts = vec![];
                        for (k, t) in ts.iter().enumerate() {
                            let (t, e) = match (star, &t.kind) {
                                (Some(s), EK::Star(inner)) if k == s => {
                                    let back = (ts.len() - 1 - s) as i64;
                                    let hi = if back == 0 { None } else { Some(bx(int(-back))) };
                                    (&**inner, te(TX::Slice(bx(v.clone()), [Some(bx(int(s as i64))), hi, None]), v.ty, sp))
                                }
                                (Some(s), _) if k > s => (t, te(TX::Index(bx(v.clone()), bx(int(k as i64 - ts.len() as i64))), elem, sp)),
                                _ => (t, te(TX::Index(bx(v.clone()), bx(int(k as i64))), elem, sp)),
                            };
                            if direct {
                                out.extend(self.assign_value(fx, t, e, sp)?);
                            } else {
                                parts.push((t, self.before(fx, e, &mut out)?));
                            }
                        }
                        for (t, e) in parts {
                            out.extend(self.assign_value(fx, t, e, sp)?);
                        }
                    }
                    _ => return Err(self.not_supported(&v, "be unpacked")),
                }
                Ok(out)
            }
            EK::Attr(..) | EK::Index(..) | EK::Slice(..) => {
                if let Some(r) = self.behind_method(fx, target, copies::Deed::SetTo(v.clone()), sp)? {
                    return Ok(r);
                }
                if let Some(r) = self.setter(fx, target, |_, _, _| Ok(v.clone()), sp)? {
                    return Ok(r);
                }
                if let EK::Index(b, i) = &target.kind {
                    let bv = self.item_owner(fx, b, i)?;
                    if self.adt(bv.ty).is_some() {
                        let mut pre = vec![];
                        if let Some(place) = self.element(fx, bv.clone(), i, true, &mut pre, sp)? {
                            pre.extend(self.store(fx, target, place, v, sp)?);
                            return Ok(pre);
                        }
                        let i = self.value(fx, i, None)?;
                        let v = if self.comes_first(fx, &v, &[&bv, &i]) { self.before(fx, v, &mut pre)? } else { v };
                        let r = self.method_call_te(fx, bv, "__setitem__", vec![i, v], sp)?;
                        pre.push(TS { k: SX::Expr(r), sp });
                        return Ok(pre);
                    }
                }
                let place = self.place(fx, target)?;
                self.store(fx, target, place, v, sp)
            }
            _ => err(target.span, "cannot assign to this expression"),
        }
    }

    fn store(&mut self, fx: &mut Fx, target: &Expr, place: TE, v: TE, sp: Span) -> Res<Vec<TS>> {
        if matches!(&place.k, TX::Op("py.attr" | "py.index", _)) {
            return self.py_store(fx, place, v, sp);
        }
        if let TX::Slice(b, parts) = place.k {
            let ty = b.ty;
            let v = match *self.t.k(ty) {
                TyK::List(t) => self.ints_as_bytes(fx, t, &v)?.unwrap_or(v),
                _ => v,
            };
            let v = match self.convert(Some(fx), v, ty)? {
                Ok(v) => v,
                Err(v) if self.widen_place(fx, &b, None, v.ty)? => self.stand_in(ty, sp)?,
                Err(v) => self.coerce(fx, v, ty, "this slice")?,
            };
            // the right side runs before the container and the bounds are looked at
            let mut pre = vec![];
            // xs[:k] = ys[k:]: the part of ys needs no list of its own, see set_part in list.h
            let part = |e: &TE| matches!(&e.k, TX::Slice(b, p) if plain(b) && p.iter().flatten().all(|x| plain(x)));
            let direct = matches!(self.t.k(ty), TyK::List(_)) && parts[2].is_none() && part(&v) && plain(&b) && parts.iter().flatten().all(|x| plain(x));
            let place: Vec<&TE> = std::iter::once(&*b).chain(parts.iter().flatten().map(|p| &**p)).collect();
            let v = if direct || !self.comes_first(fx, &v, &place) { v } else { self.before(fx, v, &mut pre)? };
            let mut a = vec![*b];
            let mut has = 0;
            for (i, p) in parts.into_iter().enumerate() {
                if p.is_some() {
                    has |= 1 << i;
                }
                a.push(p.map(|p| *p).unwrap_or(te(TX::Int(if i == 2 { 1 } else { 0 }), INT, sp)));
            }
            a.push(te(TX::Int(has), INT, sp));
            a.push(v);
            pre.push(TS { k: SX::Expr(te(TX::Op("list.set_slice", a), UNIT, sp)), sp });
            return Ok(pre);
        }
        if let TX::Field(b, i, _) = &place.k {
            // a frozen dataclass or a named tuple
            let init = matches!(self.insts[fx.inst as usize].def.name.as_str(), "__init__" | "__post_init__");
            let c = self.adt(b.ty).map(|x| x.0);
            if let (false, Some(def)) = (init, c.map(|c| self.class_def(c).clone())) {
                if def.named || def.data.is_some_and(|d| d.frozen) {
                    let ci = self.class_inst(b.ty)?;
                    let f = self.class_insts[ci].fields[*i as usize].name.clone();
                    let (class, text) = if def.named { ("AttributeError", "can't set attribute".to_string()) } else { ("FrozenInstanceError", format!("cannot assign to field '{f}'")) };
                    let k = self.prelude_class(class);
                    let e = self.construct(fx, k, None, calls::te_args(vec![te(TX::Str(text), STR, sp)]), None, sp)?;
                    return Ok(vec![TS { k: SX::Expr(v), sp }, TS { k: SX::Raise(Some(e)), sp }]);
                }
            }
        }
        let orig = v.ty;
        let none = matches!(v.k, TX::None);
        let what = match &target.kind {
            EK::Attr(_, n) => format!("field '{n}'"),
            _ => "this element".to_string(),
        };
        let v = match self.convert(Some(fx), v, place.ty)? {
            Ok(v) => v,
            // data[i] = n for bytes and an int
            Err(v) if matches!(&place.k, TX::Index(b, _) if matches!(self.t.k(b.ty), TyK::List(_))) && self.is_int_for_byte(place.ty, &v) => self.int_as_byte(fx, v)?,
            Err(v) if self.widen_place(fx, &place, None, v.ty)? => self.stand_in(place.ty, sp)?,
            Err(v) => self.coerce(fx, v, place.ty, &what)?,
        };
        if let EK::Attr(_, n) = &target.kind {
            // any path through a field of this name may alias the one we store to
            fx.flow.narrow.retain(|p, _| !p.split('.').skip(1).any(|s| s == n));
        }
        if let Some(p) = self.path(fx, target) {
            self.narrow_after(fx, &p, place.ty, orig, none);
        }
        if let (TX::Field(b, i, _), Some(_)) = (&place.k, fx.init_of) {
            if matches!(b.k, TX::Local(0)) {
                fx.flow.assigned.insert(Var::F(*i));
            }
        }
        Ok(vec![TS { k: SX::Set(place, v), sp }])
    }

    fn narrow_after(&mut self, fx: &mut Fx, p: &str, declared: Ty, orig: Ty, none: bool) {
        fx.flow.narrow.retain(|q, _| q != p && !q.starts_with(&format!("{p}.")));
        if let TyK::Opt(t) = *self.t.k(declared) {
            if !none && !matches!(self.t.k(orig), TyK::Opt(_)) {
                fx.flow.narrow.insert(p.to_string(), t);
            }
        }
    }

    /// `b` of `b[i] = v`; an object that may be None is looked at when the program runs, as for its fields and methods
    fn item_owner(&mut self, fx: &mut Fx, b: &Expr, i: &Expr) -> Res<TE> {
        let v = self.value(fx, b, None)?;
        // Python evaluates the index before it finds out: with a call in it the program has to look itself
        let object = !has_call(i) && matches!(self.t.k(v.ty), TyK::Opt(t) if self.adt(*t).is_some());
        Ok(match object {
            true => self.given(fx, &v, Use::Text("'NoneType' object does not support item assignment".into())).unwrap_or(v),
            false => v,
        })
    }
    /// The value of an assignment is evaluated before the object and the index that it is stored in. Must it be kept in a variable for that, when a method
    /// stores it, whose arguments are evaluated in their order?
    pub fn comes_first(&self, fx: &Fx, v: &TE, place: &[&TE]) -> bool {
        !self.settled(fx, v) && !place.iter().all(|p| self.settled(fx, p)) && !(plain(v) && place.iter().all(|p| sure(p) || sure(v) && plain(p)))
    }
    pub fn before(&mut self, fx: &mut Fx, v: TE, pre: &mut Vec<TS>) -> Res<TE> {
        let sp = v.sp;
        let l = self.temp(fx, v.ty, sp);
        let t = self.local(fx, l, sp);
        let v = self.coerce(fx, v, t.ty, "this value")?; // an earlier attempt may have found another type
        pre.push(TS { k: SX::Set(t.clone(), v), sp });
        Ok(t)
    }
    /// The type that parameter `k` of a method is written with
    fn wanted(&mut self, ty: Ty, method: &str, k: usize) -> Res<Option<Ty>> {
        let Some(m) = self.find_method(ty, method)? else { return Ok(None) };
        match m.def.params.get(k).and_then(|p| p.ty.clone()) {
            Some(t) if self.class_env(m.owner).is_empty() && m.def.tparams.is_empty() => Ok(Some(self.resolve_type(&t, m.module, &HashMap::new())?)),
            _ => Ok(None),
        }
    }

    /// `b` of a target `b.n` that is a property with a setter
    fn has_setter(&mut self, fx: &mut Fx, target: &Expr) -> Res<Option<TE>> {
        let EK::Attr(b, n) = &target.kind else { return Ok(None) };
        let own = n == "message" && self.from_python(fx.module); // (of a class below: see setter_of)
        if !(own || self.setters.contains(n) || self.is_property(n)) || self.module_of(fx, b).is_some() || self.class_of(fx, b).is_some() || fx.init_of.is_some() && self.path(fx, b).as_deref() == Some("L0") && !self.setters.contains(n) {
            return Ok(None);
        }
        let bv = self.value(fx, b, None)?;
        Ok(if self.adt(bv.ty).is_some() && self.setter_of(fx, bv.ty, n)?.is_some() { Some(bv) } else { None })
    }
    fn is_property(&mut self, n: &str) -> bool {
        if self.properties.is_none() {
            let all = self.classes.iter().flat_map(|c| &c.def.methods).filter(|m| m.has_decorator("property")).map(|m| m.name.clone()).collect();
            self.properties = Some(Rc::new(all));
        }
        self.properties.as_ref().is_some_and(|p| p.contains(n))
    }
    /// The method that stores attribute `n`: the setter of a property, or that of the class of the object where a subclass has a property and this class a field
    fn setter_of(&mut self, fx: &Fx, ty: Ty, n: &str) -> Res<Option<String>> {
        let name = format!("{n}.setter");
        if self.find_method(ty, &name)?.is_some() {
            return Ok(Some(name));
        }
        let ci = self.class_inst(ty)?;
        let field = self.class_insts[ci].fields.iter().any(|f| f.name == n);
        // (a class below has a `message` that is not the text of the exception)
        let other = n == "message" && self.from_python(fx.module) && self.class_insts[ci].fields.iter().rev().find(|f| f.name == n).is_some_and(|f| self.modules[f.module].is_std)
            && self.adt(ty).is_some_and(|(c, _)| self.below(c).iter().any(|k| self.own_message(*k)));
        Ok((field && (self.property_below(ty, n) || other) && !self.exact(fx)).then(|| format!("$set {n}")))
    }
    /// `x.p = v` for a property with a setter.
    fn setter(&mut self, fx: &mut Fx, target: &Expr, v: impl FnOnce(&mut Checker, &mut Fx, Option<Ty>) -> Res<TE>, sp: Span) -> Res<Option<Vec<TS>>> {
        let (Some(bv), EK::Attr(_, n)) = (self.has_setter(fx, target)?, &target.kind) else { return Ok(None) };
        let name = self.setter_of(fx, bv.ty, n)?.expect("asked before");
        let want = self.wanted(bv.ty, &name, 1)?;
        let (v, mut pre) = (v(self, fx, want)?, vec![]);
        let v = if self.comes_first(fx, &v, &[&bv]) { self.before(fx, v, &mut pre)? } else { v };
        if let (true, Some(ty), TX::Local(0)) = (name.starts_with('$'), fx.init_of, &bv.k) {
            // the constructor has set it, though objects of the subclass have it nowhere
            let ci = self.class_inst(ty)?;
            if let Some(i) = self.class_insts[ci].fields.iter().rposition(|f| f.name == *n) {
                self.mark_late(ci, i, sp)?;
                fx.flow.assigned.insert(Var::F(i as u32));
            }
        }
        let r = if name.starts_with('$') { self.send(fx, bv, &name, vec![v], sp)? } else { self.method_call_te(fx, bv, &name, vec![v], sp)? };
        pre.push(TS { k: SX::Expr(r), sp });
        Ok(Some(pre))
    }

    /// `obj[a:b]` of a user class as `obj[slice(a, b)]`.
    fn object_slice(&mut self, fx: &mut Fx, target: &Expr) -> Res<Option<Expr>> {
        let EK::Slice(b, lo, hi, step) = &target.kind else { return Ok(None) };
        let bv = self.value(fx, b, None)?;
        if self.adt(bv.ty).is_none() {
            return Ok(None);
        }
        let k = super::exprs::slice_object(lo, hi, step, target.span);
        Ok(Some(mk_expr(EK::Index(b.clone(), Box::new(k)), target.span)))
    }

    /// `a[i]` of an array of the module gpu: element number `a.__place__(i)` of the list `a.__elements__()`, which can be read, assigned and changed in
    /// place. The index is wrapped in an operation that waits for the card, `write`: also for loops that only read the array. None for slices and
    /// the like: `__getitem__` knows about them.
    pub fn element(&mut self, fx: &mut Fx, a: TE, i: &Expr, write: bool, pre: &mut Vec<TS>, sp: Span) -> Res<Option<TE>> {
        let slice = |e: &Expr| matches!(&e.kind, EK::Slice(..)) || matches!(&e.kind, EK::Call(f, _) if matches!(&f.kind, EK::Name(n) if n == "$slice"));
        if self.find_method(a.ty, "__elements__")?.is_none() || slice(i) || matches!(&i.kind, EK::Tuple(v) if v.iter().any(slice)) {
            return Ok(None);
        }
        let k = self.value(fx, i, None)?;
        self.t.settle(k.ty);
        let whole = match self.t.k(k.ty) {
            TyK::Tuple(v) => v.iter().all(|t| self.t.is_int(*t)),
            _ => self.t.is_int(k.ty),
        };
        if !whole {
            return Ok(None);
        }
        // the array appears twice: what is not simple goes into a variable
        let a = if plain(&a) { a } else {
            let l = self.temp(fx, a.ty, a.sp);
            let t = self.local(fx, l, a.sp);
            pre.push(TS { k: SX::Set(t.clone(), a), sp });
            t
        };
        let ci = self.class_inst(a.ty)?;
        let Some(m) = self.class_insts[ci].fields.iter().position(|f| f.name == "_m") else { return Ok(None) };
        let mem = te(TX::Field(bx(a.clone()), m as u32, false), self.class_insts[ci].fields[m].ty, sp);
        let xs = self.method_call_te(fx, a.clone(), "__elements__", vec![], sp)?;
        let at = self.method_call_te(fx, a, "__place__", vec![k], sp)?;
        let at = te(TX::Op(if write { "gpu.touch" } else { "gpu.look" }, vec![mem, at]), INT, sp);
        let TyK::List(t) = *self.t.k(xs.ty) else { return err(sp, "__elements__ must return a list") };
        Ok(Some(te(TX::Index(bx(xs), bx(at)), t, sp)))
    }

    /// A storable location without narrowing applied.
    pub fn place(&mut self, fx: &mut Fx, e: &Expr) -> Res<TE> {
        let sp = e.span;
        match &e.kind {
            EK::Name(_) => {
                let saved = std::mem::take(&mut fx.flow.narrow);
                let r = self.expr(fx, e, None);
                fx.flow.narrow = saved;
                r
            }
            EK::Attr(b, n) => {
                if let (Some(ty), Some("L0")) = (fx.init_of, self.path(fx, b).as_deref()) {
                    let ci = self.class_inst(ty)?;
                    if let Some(i) = self.class_insts[ci].fields.iter().rposition(|f| f.name == *n) {
                        let ty = self.class_insts[ci].fields[i].ty;
                        return Ok(te(TX::Field(bx(self.local(fx, 0, sp)), i as u32, false), ty, sp));
                    }
                }
                if let Some(c) = self.class_of(fx, b) {
                    if self.class_vars().contains(&(c, n.clone())) {
                        let g = self.class_global(c, n)?;
                        return Ok(te(TX::Global { id: g, checked: false }, self.globals[g as usize].ty, sp));
                    }
                    return Err(Error::new(sp, format!("'{n}' cannot be changed through the class")).hint("change it on an object, or use a module-level variable for shared state"));
                }
                if let Some(m) = self.module_of(fx, b) {
                    return err(sp, format!("cannot assign to '{n}' of module '{}' from outside", self.modules[m].name));
                }
                let mut bv = self.value(fx, b, None)?;
                touched(&mut bv);
                if self.kind_of(bv.ty) == Some(ClassKind::Struct) && !is_place(&bv) {
                    return Err(Error::new(sp, "this changes a temporary copy of a struct").hint("store the struct in a variable first, or make it a class"));
                }
                if self.kind_of(bv.ty) == Some(ClassKind::Enum) {
                    return err(sp, "enum values are immutable");
                }
                // a field is stored where it is, also when a class attribute or __getattr__ stands in for a missing one
                if let (Some((ci, i)), None) = (self.field_place(&bv, n)?, self.property_first(bv.ty, n)?) {
                    let ty = self.class_insts[ci].fields[i].ty;
                    return Ok(te(TX::Field(bx(bv), i as u32, false), ty, sp));
                }
                let r = self.member(fx, bv, n, sp)?;
                if !matches!(r.k, TX::Field(..) | TX::Op("py.attr", _)) {
                    return Err(Error::new(sp, format!("'{n}' is a method or property and cannot be assigned")));
                }
                Ok(r)
            }
            EK::Index(b, i) => {
                let r = self.index(fx, b, i, sp)?;
                match &r.k {
                    TX::Index(b, _) if self.t.sh(b.ty) == STR => Err(Error::new(sp, "strings are immutable").hint("build a new string, or use a list")),
                    TX::Index(..) | TX::Op("py.index", _) => Ok(r),
                    TX::TupleGet(..) => Err(Error::new(sp, "tuples are immutable").hint("build a new tuple, or use a struct or list")),
                    _ => err(sp, "cannot assign to this expression"),
                }
            }
            EK::Slice(..) => {
                let r = self.expr(fx, e, None)?;
                if self.t.sh(r.ty) == STR {
                    return err(sp, "strings are immutable");
                }
                Ok(r)
            }
            EK::Unwrap(b) => {
                let r = self.place(fx, b)?;
                Ok(r)
            }
            _ => err(sp, "cannot assign to this expression"),
        }
    }

    /// Whether assignments to `n` in this scope create module globals.
    fn is_global_scope(&self, fx: &Fx, n: &str) -> bool {
        (fx.is_module && !n.starts_with('$') && !fx.globals.contains(&format!("!{n}")) && !fx.names.contains_key(n)) || (!fx.is_module && fx.globals.contains(n))
    }

    pub fn assign_name(&mut self, fx: &mut Fx, n: &str, ty: Option<Ty>, v: TE, sp: Span) -> Res<Vec<TS>> {
        if self.is_global_scope(fx, n) {
            return self.assign_global(fx, n, ty, v, sp);
        }
        self.assign_local(fx, n, ty, v, sp)
    }

    fn check_storable(&self, v: &TE, n: &str) -> Res<()> {
        match self.t.k(v.ty) {
            TyK::Unit => Err(Error::new(v.sp, "this call does not return a value").hint(format!("'{n}' would have nothing to hold"))),
            TyK::CStr => Err(Error::new(v.sp, "a C string cannot be stored").hint("convert it with str(x)")),
            _ => Ok(()),
        }
    }

    pub fn assign_local(&mut self, fx: &mut Fx, n: &str, ty: Option<Ty>, v: TE, sp: Span) -> Res<Vec<TS>> {
        self.check_storable(&v, n)?;
        let orig = v.ty;
        let none = matches!(v.k, TX::None);
        let mut v = v;
        if let (Some(&l), None) = (fx.names.get(n), ty) {
            if let Some(p) = &fx.par {
                if l == p.base {
                    return err(sp, format!("the index '{n}' of a parallel loop cannot be assigned"));
                }
                if l < p.base {
                    return Err(Error::new(sp, format!("a parallel loop cannot assign the outer variable '{n}'"))
                        .hint("accumulate with '+=' or '*=', or write results to a list element: out[i] = ..."));
                }
            }
            let t = fx.locals[l as usize].ty;
            let same_block = fx.decl_path.get(&l).is_some_and(|d| fx.may_shadow(d));
            // `x = 5 ... x = 2.5`: the earlier variable stays an int
            let objects = self.is_py(v.ty) && !self.is_py(t) && !self.is_annotated(fx, l) && !self.t.is_var(t);
            let objects = objects || self.of_many_types(fx, v.ty, t) && !self.is_annotated(fx, l) && fx.is_private(l);
            let force = std::mem::take(&mut fx.force_new);
            let ended = fx.decl_path.get(&l).is_some_and(|d| !d.is_empty() && *d != fx.path);
            let kind = self.other_sequence(v.ty, t);
            let split = same_block && fx.is_private(l) && (force || objects || kind || self.stays_int(v.ty, t) || (ended && self.resized(&v, t) && !self.is_annotated(fx, l)));
            match if split || objects || kind { Err(v) } else { self.convert_variable(fx, v, t)? } {
                Ok(v) => return Ok(self.set_local(fx, l, v, orig, none, sp)),
                Err(x) if split => v = x,
                Err(x) => {
                    let cell = !fx.is_private(l);
                    // `it = it.next` keeps one optional variable; unrelated types start a new one.
                    // a type that did not take the value cannot be the common one
                    let joined = if kind { None } else { self.join(t, x.ty)?.filter(|j| self.t.resolve(*j) != self.t.resolve(t)) };
                    if let (Some(j), false, Some(d)) = (joined, cell, fx.decl_of.get(&l).cloned()) {
                        let numeric = self.t.is_num(t) && self.t.is_num(x.ty);
                        if !(same_block && numeric) && !self.is_annotated(fx, l) {
                            fx.overrides.insert(d, j);
                            fx.restart = true;
                            return err(sp, "restart");
                        }
                    }
                    // `arg = int(arg)` in a try or if: the old variable belongs to an enclosing block and no loop between them
                    // comes back to code that reads it, so the name starts a new variable here as well. A later read on a path
                    // that skipped this assignment is an error (see Checker::name).
                    let enclosing = fx.decl_path.get(&l).is_some_and(|d| fx.path.starts_with(d) && fx.loops.iter().all(|x| x.par || d.starts_with(&x.path)));
                    // no value of the old type can reach this path: the name starts a new variable here
                    let apart = joined.is_none() && (!fx.flow.assigned.contains(&Var::L(l)) || enclosing) && !self.is_annotated(fx, l);
                    if (same_block || apart) && !cell {
                        if !same_block {
                            fx.split.insert(n.to_string());
                        }
                        v = x;
                    } else {
                        let place = te(TX::Local(l), t, sp);
                        if self.is_annotated(fx, l) && self.widen_place(fx, &place, None, x.ty)? {
                            return Ok(vec![]);
                        }
                        if self.is_annotated(fx, l) && self.loosen(fx.module, fx.locals[l as usize].sp)? {
                            return Ok(vec![]);
                        }
                        let e = self.mismatch(&x, t, &format!("'{n}'"));
                        return Err(e.note(format!("'{n}' is {} since this assignment", self.t.show(t)), fx.locals[l as usize].sp));
                    }
                }
            }
        }
        let weak = if ty.is_none() { self.is_weak(fx, &v) } else { None };
        let l = self.declare(fx, n, ty.unwrap_or(v.ty), sp);
        if let (Some(w), false) = (weak, fx.decl_of.get(&l).is_some_and(|d| fx.overrides.contains_key(d))) {
            fx.weak.insert(l, w);
        }
        let t = fx.locals[l as usize].ty;
        let v = self.coerce_variable(fx, v, t, &format!("'{n}'"))?;
        Ok(self.set_local(fx, l, v, orig, none, sp))
    }

    /// `x = []`, later `x = tuple(xs)`: a tuple of any length would become a list in the variable of the list, and print as one
    fn other_sequence(&self, v: Ty, t: Ty) -> bool {
        let list = |t: Ty| matches!(self.t.k(t), TyK::List(_));
        self.is_vartuple(v).is_some() && list(t) || list(v) && self.is_vartuple(t).is_some()
    }
    /// `total = 0` and later `total += x` with an element of [1, 2.5, "a"], in a .py file: whether it is an int turns out when the program runs, so the
    /// variable takes any of them. (Where somebody wrote `total: int`, and in a .cyp file, the value is converted, or raises.)
    fn of_many_types(&self, fx: &Fx, v: Ty, t: Ty) -> bool {
        self.from_python(fx.module) && self.is_json(v) && matches!(self.t.k(t), TyK::Int(_) | TyK::F64 | TyK::Bool | TyK::Str)
    }
    /// Would an int become a float in a variable of type `t`?
    fn stays_int(&mut self, v: Ty, t: Ty) -> bool {
        let t = if let TyK::Opt(x) = self.t.k(t) { *x } else { t };
        self.t.floats_literal(v, t) || (self.t.is_float(t) && self.t.is_int(v))
    }
    /// `for s in range(9): ...` and later, in another block, `s = cells[i]` with a u16: a new variable, not a u16 in an int, as `s -% 1` shows
    fn resized(&self, v: &TE, t: Ty) -> bool {
        matches!((self.t.k(v.ty), self.t.k(t)), (TyK::Int(a), TyK::Int(IntK::I64)) if *a != IntK::I64)
    }
    fn is_annotated(&self, fx: &Fx, l: LocalId) -> bool {
        fx.annotated.contains(&l) || self.insts[fx.inst as usize].def.params.iter().any(|p| p.ty.is_some() && Some(&l) == fx.names.get(&p.name) && l < 64)
    }

    fn set_local(&mut self, fx: &mut Fx, l: LocalId, v: TE, orig: Ty, none: bool, sp: Span) -> Vec<TS> {
        fx.move_in(l);
        fx.flow.assigned.insert(Var::L(l));
        if !fx.loops.is_empty() {
            fx.in_loops.insert(Var::L(l));
        }
        fx.locals[l as usize].writes += 1;
        if fx.weak.contains_key(&l) && !Self::only_weak(fx, &v) {
            fx.weak.remove(&l); // a number with 64 bits that the program asks for
        }
        let t = fx.locals[l as usize].ty;
        self.narrow_after(fx, &format!("L{l}"), t, orig, none);
        vec![TS { k: SX::Set(te(TX::Local(l), t, sp), v), sp }]
    }

    fn declare_annotated(&mut self, fx: &mut Fx, n: &str, ty: Ty, v: Option<TE>, sp: Span) -> Res<Vec<TS>> {
        if self.is_global_scope(fx, n) {
            return match v {
                Some(v) => self.assign_global(fx, n, Some(ty), v, sp),
                None => {
                    let old = self.modules[fx.module].names.get(n).and_then(|s| if let Sym::Global(g) = s { Some(*g) } else { None });
                    if !old.is_some_and(|g| self.t.resolve(self.globals[g as usize].ty) == self.t.resolve(ty)) {
                        self.new_global(fx, n, ty, true, sp);
                    }
                    Ok(vec![])
                }
            };
        }
        // The same variable once more, as in the other branch of an `if`. In a later block it can be one of its own, unless a function has captured it.
        let same = fx.names.get(n).copied().filter(|l| {
            // a round of a loop around it may have looked at the variable already: then it is that one
            let own = v.is_some() && fx.decl_path.get(l).is_some_and(|d| fx.may_shadow(d)) && !fx.cells.contains(n) && !(fx.in_loops.contains(&Var::L(*l)) && !fx.loops.is_empty());
            let t = fx.locals[*l as usize].ty;
            // the elements of `x = [1, 2]` may not have been settled yet
            !own && self.t.open_var(ty).is_none() && (self.t.resolve(t) == self.t.resolve(ty) || self.t.show(t) == self.t.show(ty) && self.t.unify(t, ty))
        });
        if let (Some(&l), None) = (fx.names.get(n), same) {
            if self.t.resolve(fx.locals[l as usize].ty) != self.t.resolve(ty) && !fx.decl_path.get(&l).is_some_and(|d| fx.may_shadow(d)) {
                return Err(Error::new(sp, format!("'{n}' already has type {}", self.t.show(fx.locals[l as usize].ty))).note("declared here", fx.locals[l as usize].sp));
            }
        }
        let l = same.unwrap_or_else(|| self.declare(fx, n, ty, sp));
        fx.annotated.insert(l);
        Ok(match v {
            Some(v) => {
                let (orig, none) = match &v.k {
                    TX::Some(x) => (x.ty, false),
                    TX::None => (v.ty, true),
                    _ => (v.ty, false),
                };
                self.set_local(fx, l, v, orig, none, sp)
            }
            None => vec![],
        })
    }

    /// Is an annotated assignment here one to the variable `g` that exists? Not when it can be a variable of its own.
    fn same_global(&mut self, fx: &Fx, g: u32, ty: Ty) -> bool {
        let own = fx.global_decl.get(&g).is_some_and(|d| fx.may_shadow(&d.0)) && !self.globals[g as usize].used_in_fn && !(fx.in_loops.contains(&Var::G(g)) && !fx.loops.is_empty());
        let t = self.globals[g as usize].ty;
        !own && self.t.open_var(ty).is_none() && (self.t.resolve(t) == self.t.resolve(ty) || self.t.show(t) == self.t.show(ty) && self.t.unify(t, ty))
    }
    pub fn new_global(&mut self, fx: &mut Fx, n: &str, ty: Ty, fixed: bool, sp: Span) -> u32 {
        let nth = fx.number(n, sp);
        let ty = match fx.overrides.get(&(n.to_string(), nth)) {
            Some(t) => *t,
            None if fixed => ty,
            None => self.hint_of(&widen::Spot::Global(fx.module, n.to_string(), nth)).unwrap_or(ty),
        };
        let g = self.globals.len() as u32;
        self.globals.push(Global { name: n.to_string(), module: fx.module, ty, span: sp, ready: false, used_in_fn: false, writes: 0, needs_flag: false, fixed, nth });
        self.modules[fx.module].names.insert(n.to_string(), Sym::Global(g));
        fx.global_decl.insert(g, (fx.path.clone(), nth));
        if self.t.open_var(ty).is_some() {
            fx.open_globals.insert(g);
        }
        g
    }

    fn assign_global(&mut self, fx: &mut Fx, n: &str, ty: Option<Ty>, v: TE, sp: Span) -> Res<Vec<TS>> {
        self.check_storable(&v, n)?;
        let orig = v.ty;
        let none = matches!(v.k, TX::None);
        let mut v = v;
        let existing = match self.modules[fx.module].names.get(n) {
            Some(Sym::Global(g)) => Some(*g),
            Some(Sym::Func(_) | Sym::Class(_)) => {
                return Err(Error::new(sp, format!("'{n}' is already the name of a function or class in this module")).hint("pick another variable name"));
            }
            _ => None,
        };
        if let Some(p) = &fx.par {
            let _ = p;
            return Err(Error::new(sp, format!("a parallel loop cannot assign the outer variable '{n}'")).hint("accumulate with '+=' or '*='"));
        }
        let mut target = None;
        // annotated once more, as in the other branch of an `if`: the same variable
        let ty = ty.filter(|ty| !existing.is_some_and(|g| self.same_global(fx, g, *ty)));
        if let (Some(g), None) = (existing, ty) {
            let t = self.globals[g as usize].ty;
            let decl = fx.global_decl.get(&g).cloned();
            let same_block = decl.as_ref().is_some_and(|d| fx.may_shadow(&d.0));
            let objects = self.is_py(v.ty) && !self.is_py(t) && !fx.annotated_globals.contains(&g) && !self.t.is_var(t) && fx.is_module && !self.globals[g as usize].used_in_fn;
            let objects = objects || self.of_many_types(fx, v.ty, t) && !fx.annotated_globals.contains(&g) && (fx.is_module && !self.globals[g as usize].used_in_fn);
            let force = std::mem::take(&mut fx.force_new);
            let ended = decl.as_ref().is_some_and(|d| !d.0.is_empty() && d.0 != fx.path);
            let kind = self.other_sequence(v.ty, t);
            let split = fx.is_module && same_block && !self.globals[g as usize].used_in_fn && (force || objects || kind || self.stays_int(v.ty, t) || (ended && self.resized(&v, t) && !fx.annotated_globals.contains(&g)));
            match if split || objects || kind { Err(v) } else { self.convert_variable(fx, v, t)? } {
                Err(x) if split => v = x,
                Ok(x) => {
                    v = x;
                    target = Some(g);
                }
                Err(x) => {
                    if !fx.is_module || self.globals[g as usize].used_in_fn || decl.is_none() {
                        let place = te(TX::Global { id: g, checked: false }, t, sp);
                        if self.widen_place(fx, &place, None, x.ty)? {
                            return Ok(vec![]);
                        }
                        let e = self.mismatch(&x, t, &format!("global '{n}'"));
                        return Err(e.note(format!("'{n}' is {} since this assignment", self.t.show(t)), self.globals[g as usize].span));
                    }
                    let numeric = self.t.is_num(t) && self.t.is_num(x.ty);
                    // a type that did not take the value cannot be the common one
                    let joined = if kind { None } else { self.join(t, x.ty)?.filter(|j| self.t.resolve(*j) != self.t.resolve(t)) };
                    if let (Some(j), false) = (joined, same_block && numeric) {
                        if !fx.annotated_globals.contains(&g) {
                            fx.overrides.insert((n.to_string(), decl.unwrap().1), j);
                            fx.restart = true;
                            return err(sp, "restart");
                        }
                    }
                    let apart = joined.is_none() && !fx.flow.assigned.contains(&Var::G(g)) && !fx.annotated_globals.contains(&g);
                    if apart {
                        fx.split.insert(n.to_string());
                    }
                    if !same_block && !apart {
                        let e = self.mismatch(&x, t, &format!("'{n}'"));
                        return Err(e.note(format!("'{n}' is {} since this assignment", self.t.show(t)), self.globals[g as usize].span));
                    }
                    v = x;
                }
            }
        }
        let g = match target {
            Some(g) => {
                // as Fx::move_in does for local variables
                if let Some(d) = fx.global_decl.get(&g).filter(|d| fx.is_module && !d.0.is_empty() && d.0 != fx.path && fx.may_shadow(&d.0)) {
                    let nth = d.1;
                    fx.global_decl.insert(g, (fx.path.clone(), nth));
                }
                // a function has asked for it before
                if fx.is_module && self.globals[g as usize].module == fx.module && !fx.global_decl.contains_key(&g) {
                    let nth = fx.number(n, sp);
                    self.globals[g as usize].nth = nth;
                    fx.global_decl.insert(g, (fx.path.clone(), nth));
                    fx.open_globals.insert(g);
                }
                g
            }
            None => {
                let g = self.new_global(fx, n, ty.unwrap_or(v.ty), ty.is_some(), sp);
                if ty.is_some() {
                    fx.annotated_globals.insert(g);
                }
                g
            }
        };
        let t = self.globals[g as usize].ty;
        let v = self.coerce_variable(fx, v, t, &format!("'{n}'"))?;
        self.globals[g as usize].writes += if fx.loops.is_empty() && fx.is_module { 1 } else { 2 };
        if !fx.is_module {
            self.globals[g as usize].used_in_fn = true;
        }
        fx.flow.assigned.insert(Var::G(g));
        if !fx.loops.is_empty() {
            fx.in_loops.insert(Var::G(g));
        }
        self.narrow_after(fx, &format!("G{g}"), t, orig, none);
        Ok(vec![TS { k: SX::Set(te(TX::Global { id: g, checked: false }, t, sp), v), sp }])
    }

    /// Replaces sub-expressions of a place by temporaries so that it can be used twice. A struct inside of the place is itself a place: a temporary would be
    /// a copy, and what is stored into it would be lost.
    pub fn stable(&mut self, fx: &mut Fx, p: TE, pre: &mut Vec<TS>) -> TE {
        let (ty, sp) = (p.ty, p.sp);
        // (xs[i] += (i := 2) stores where i pointed before)
        let private: Vec<bool> = fx.locals.iter().map(|l| matches!(l.store, Store::Plain | Store::Env(_)) && !fx.walrus.contains(&l.name)).collect();
        let simple = |e: &TE| match e.k {
            TX::Local(l) => private.get(l as usize).copied().unwrap_or(true),
            TX::Int(_) | TX::Str(_) | TX::SelfItem => true,
            _ => false,
        };
        let keep = |c: &mut Checker, fx: &mut Fx, e: TE, pre: &mut Vec<TS>| {
            if simple(&e) {
                return e;
            }
            let l = c.temp(fx, e.ty, e.sp);
            let t = c.local(fx, l, e.sp);
            pre.push(TS { k: SX::Set(t.clone(), e), sp });
            t
        };
        let inner = |c: &Checker, b: &TE| {
            let t = match c.t.k(b.ty) { TyK::Opt(t) => *t, _ => b.ty };
            c.kind_of(t) == Some(ClassKind::Struct)
        };
        match p.k {
            TX::Field(b, i, f) => {
                let b = if inner(self, &b) { self.stable(fx, *b, pre) } else { keep(self, fx, *b, pre) };
                te(TX::Field(bx(b), i, f), ty, sp)
            }
            TX::TupleGet(b, i) => te(TX::TupleGet(bx(self.stable(fx, *b, pre)), i), ty, sp),
            TX::Unwrap(b, check) => te(TX::Unwrap(bx(self.stable(fx, *b, pre)), check), ty, sp),
            TX::Cast(b, check) => te(TX::Cast(bx(self.stable(fx, *b, pre)), check), ty, sp),
            TX::Index(mut b, mut i) => {
                // an element of an array of the module gpu, see `element`: the array and the index are kept, not the list and the number
                if let (TX::Op("gpu.look" | "gpu.touch", v), TX::Call(_, whose)) = (&mut i.k, &mut b.k) {
                    let a = keep(self, fx, whose[0].clone(), pre);
                    whose[0] = a.clone();
                    if let TX::Field(m, ..) = &mut v[0].k {
                        **m = a.clone();
                    }
                    if let TX::Call(_, k) = &mut v[1].k {
                        k[0] = a;
                        let old = std::mem::replace(&mut k[1], te(TX::None, UNIT, sp));
                        k[1] = match old.k {
                            TX::Tuple(x) => te(TX::Tuple(x.into_iter().map(|x| keep(self, fx, x, pre)).collect()), old.ty, old.sp),
                            _ => keep(self, fx, old, pre),
                        };
                    }
                    return te(TX::Index(b, i), ty, sp);
                }
                let b = if inner(self, &b) { self.stable(fx, *b, pre) } else { keep(self, fx, *b, pre) };
                let i = keep(self, fx, *i, pre);
                te(TX::Index(bx(b), bx(i)), ty, sp)
            }
            TX::Local(_) | TX::Global { .. } | TX::EnvGet(..) | TX::Op("local.checked", _) => te(p.k, ty, sp),
            k => keep(self, fx, te(k, ty, sp), pre),
        }
    }

    /// The value that `old op= r` stores when a method returned `old`: `__iadd__` and its relatives are used when the type has them, and
    /// containers change in place, as in Python.
    fn updated(&mut self, fx: &mut Fx, op: BinOp, old: TE, r: TE, sp: Span) -> Res<TE> {
        let own = format!("__i{}__", op.dunder());
        if self.only_below(old.ty, &own) {
            return self.send(fx, old, &format!("$place {own}"), vec![r], sp);
        }
        if self.adt(old.ty).is_some() && self.find_method(old.ty, &own)?.is_some() {
            return self.method_call_te(fx, old, &own, vec![r], sp);
        }
        let m = match (self.t.k(old.ty), op) {
            (TyK::List(_), BinOp::Add) => "extend",
            (TyK::Set(_), BinOp::Or) | (TyK::Dict(..), BinOp::Or) => "update",
            _ => return self.binary(fx, op, old, r, sp),
        };
        let (ty, mut pre) = (old.ty, vec![]);
        let old = self.bind(fx, old, &mut pre)?;
        let r = self.bind(fx, r, &mut pre)?;
        let call = self.expr(fx, &call_method(old.clone(), m, vec![r]), None)?;
        pre.push(TS { k: SX::Expr(call), sp });
        let v = self.value(fx, &old, None)?;
        Ok(te(TX::Block(pre, bx(v)), ty, sp))
    }

    fn aug_assign(&mut self, fx: &mut Fx, target: &Expr, op: BinOp, v: &Expr, sp: Span) -> Res<Vec<TS>> {
        // reductions in parallel loops
        if let (EK::Name(n), Some(p)) = (&target.kind, &fx.par) {
            if let Some(&l) = fx.names.get(n) {
                if l < p.base {
                    let ty = fx.locals[l as usize].ty;
                    if !matches!(op, BinOp::Add | BinOp::Mul | BinOp::And | BinOp::Or | BinOp::Xor) || !(self.t.is_num(ty) || self.t.sh(ty) == BOOL) {
                        return Err(Error::new(sp, format!("a parallel loop cannot update the outer variable '{n}' like this"))
                            .hint("only '+=', '*=', '&=', '|=' and '^=' on numbers can be combined across cores, and x = min(x, ...) or x = max(x, ...)"));
                    }
                    self.add_reduction(fx, n, l, op, sp)?;
                    let place = te(TX::Local(l), ty, sp);
                    let r = self.value(fx, v, None)?;
                    let res = self.binary(fx, op, place.clone(), r, sp)?;
                    let res = self.coerce(fx, res, ty, &format!("'{n}'"))?;
                    return Ok(vec![TS { k: SX::Set(place, res), sp }]);
                }
            }
        }
        if let Some(r) = self.py_aug(fx, target, op, v, sp)? {
            return Ok(r);
        }
        if let Some(t) = self.object_slice(fx, target)? {
            return self.aug_assign(fx, &t, op, v, sp);
        }
        if let Some(r) = self.behind_method(fx, target, copies::Deed::Aug(op, v), sp)? {
            return Ok(r);
        }
        if let EK::Slice(..) = target.kind {
            return err(sp, "augmented assignment to a slice is not supported");
        }
        // user containers: obj[i] op= v
        if let EK::Index(b, i) = &target.kind {
            let bv = self.item_owner(fx, b, i)?;
            if self.adt(bv.ty).is_some() {
                let mut pre = vec![];
                if let Some(place) = self.element(fx, bv.clone(), i, true, &mut pre, sp)? {
                    let mut r = self.value(fx, v, if self.t.is_num(place.ty) { None } else { Some(place.ty) })?;
                    if has_call(v) && !plain(&r) {
                        // it may start another loop that uses the array: the wait comes afterwards
                        let l = self.temp(fx, r.ty, sp);
                        let t = self.local(fx, l, sp);
                        pre.push(TS { k: SX::Set(t.clone(), r), sp });
                        r = t;
                    }
                    let res = self.binary(fx, op, place.clone(), r, sp)?;
                    match &res.k {
                        TX::Bin(o, l, r) if self.t.sh(res.ty) == self.t.sh(place.ty) && matches!(l.k, TX::Index(..)) => {
                            self.need(Need::Eq, place.ty, sp);
                            pre.push(TS { k: SX::Aug(place, *o, (**r).clone()), sp });
                        }
                        _ => pre.extend(self.store(fx, target, place, res, sp)?),
                    }
                    return Ok(pre);
                }
                let iv = self.value(fx, i, None)?;
                let whole = self.stable(fx, te(TX::Index(bx(bv), bx(iv)), INT, sp), &mut pre);
                let TX::Index(bv, iv) = whole.k else { unreachable!() };
                let old = self.method_call_te(fx, (*bv).clone(), "__getitem__", vec![(*iv).clone()], sp)?;
                let r = self.value(fx, v, None)?;
                let new = self.updated(fx, op, old, r, sp)?;
                if matches!(self.t.k(new.ty), TyK::Never) {
                    pre.push(TS { k: SX::Expr(new), sp }); // always raises: there is nothing to store
                    return Ok(pre);
                }
                let c = self.method_call_te(fx, *bv, "__setitem__", vec![*iv, new], sp)?;
                pre.push(TS { k: SX::Expr(c), sp });
                return Ok(pre);
            }
        }
        // the object is evaluated once, then the property is read, changed and stored
        if let (Some(bv), EK::Attr(_, n)) = (self.has_setter(fx, target)?, &target.kind) {
            let mut pre = vec![];
            let bv = if self.kind_of(bv.ty) == Some(ClassKind::Struct) { self.stable(fx, bv, &mut pre) } else if self.settled(fx, &bv) { bv } else { self.before(fx, bv, &mut pre)? };
            let cur = self.member(fx, bv.clone(), n, sp)?;
            let r = self.value(fx, v, None)?;
            let new = self.updated(fx, op, cur, r, sp)?;
            let name = self.setter_of(fx, bv.ty, n)?.expect("asked before");
            let r = if name.starts_with('$') { self.send(fx, bv, &name, vec![new], sp)? } else { self.method_call_te(fx, bv, &name, vec![new], sp)? };
            pre.push(TS { k: SX::Expr(r), sp });
            return Ok(pre);
        }
        // the current value must exist, and narrowing applies to it
        let cur = self.value(fx, target, None)?;
        if self.adt(cur.ty).is_some() {
            let m = format!("__i{}__", op.dunder());
            // only a subclass has it: the class of the object decides whether it changes in place
            let below = self.only_below(cur.ty, &m);
            if below || self.find_method(cur.ty, &m)?.is_some() {
                let r = self.value(fx, v, None)?;
                let mut pre = vec![];
                let place = self.place(fx, target)?;
                let place = self.stable(fx, place, &mut pre);
                let cur = if plain(&cur) || place.ty != cur.ty { cur } else { place.clone() }; // what the place contains is evaluated once
                let res = if below { self.send(fx, cur, &format!("$place {m}"), vec![r], sp)? } else { self.method_call_te(fx, cur, &m, vec![r], sp)? };
                if let EK::Name(n) = &target.kind {
                    return self.assign_name(fx, n, None, res, sp);
                }
                pre.extend(self.store(fx, target, place, res, sp)?);
                return Ok(pre);
            }
        }
        if self.is_py(cur.ty) {
            let r = self.value(fx, v, None)?;
            let EK::Name(n) = &target.kind else {
                let place = self.place(fx, target)?;
                let mut pre = vec![];
                let place = self.stable(fx, place, &mut pre);
                let cur = if plain(&cur) || place.ty != cur.ty { cur } else { place.clone() };
                let res = self.py_binary(fx, op, true, cur, r, sp)?;
                pre.extend(self.store(fx, target, place, res, sp)?);
                return Ok(pre);
            };
            let res = self.py_binary(fx, op, true, cur, r, sp)?;
            return self.assign_name(fx, n, None, res, sp);
        }
        // xs *= n changes the list itself, which its other names see
        if let (TyK::List(_), BinOp::Mul) = (self.t.k(cur.ty), op) {
            let mut pre = vec![];
            let xs = self.bind(fx, cur, &mut pre)?;
            let n = self.value(fx, v, Some(INT))?;
            let n = self.bind(fx, n, &mut pre)?;
            let done = self.template(fx, "if n <= 0:\n    xs.clear()\nelse:\n    xs.extend(xs * (n - 1))\nlen(xs)", &[("xs", xs), ("n", n)], None, sp)?;
            pre.push(TS { k: SX::Expr(done), sp });
            return Ok(pre);
        }
        // in-place updates of containers keep identity, like Python
        let name = match (self.t.k(cur.ty), op) {
            (TyK::List(_), BinOp::Add) => Some("extend"),
            (TyK::Set(_), BinOp::Or) => Some("update"),
            // in place, too: another name of the same set sees the change
            (TyK::Set(_), BinOp::Sub) => Some("difference_update"),
            (TyK::Set(_), BinOp::And) => Some("intersection_update"),
            (TyK::Set(_), BinOp::Xor) => Some("symmetric_difference_update"),
            (TyK::Dict(..), BinOp::Or) => Some("update"),
            _ => None,
        };
        if let (Some(m), EK::Name(n)) = (name, &target.kind) {
            let r = self.value(fx, v, Some(cur.ty))?;
            if !plain(&r) {
                // the operand may rebind the variable: update the old object, then store it back
                let mut pre = vec![];
                let old = self.bind(fx, cur, &mut pre)?;
                let r = self.bind(fx, r, &mut pre)?;
                let call = self.expr(fx, &call_method(old.clone(), m, vec![r]), None)?;
                pre.push(TS { k: SX::Expr(call), sp });
                if !self.is_global_scope(fx, n) && !fx.names.contains_key(n) {
                    return Ok(pre);
                }
                let back = self.value(fx, &old, None)?;
                pre.extend(self.assign_name(fx, n, None, back, sp)?);
                return Ok(pre);
            }
        }
        if let Some(m) = name {
            let r = self.expr(fx, &call_method(target.clone(), m, vec![v.clone()]), None)?;
            return Ok(vec![TS { k: SX::Expr(r), sp }]);
        }
        let place = self.place(fx, target)?;
        if let EK::Name(n) = &target.kind {
            if self.is_global_scope(fx, n) || !matches!(place.k, TX::Global { .. }) {
            } else {
                return Err(Error::new(sp, format!("'{n}' is a global variable; this would create a local one")).hint(format!("add 'global {n}' at the start of the function")));
            }
            let r = self.value(fx, v, None)?;
            let res = self.binary(fx, op, cur, r, sp)?;
            return self.assign_name(fx, n, None, res, sp);
        }
        let mut pre = vec![];
        let r = self.value(fx, v, if self.t.is_num(place.ty) { None } else { Some(place.ty) })?;
        // Sub-expressions of the place run once, and before the operand.
        let place = if plain(&place) && plain(&r) { place } else { self.stable(fx, place, &mut pre) };
        // (a class attribute may stand in for a field that the object lacks)
        let res = self.binary(fx, op, if matches!(self.t.k(place.ty), TyK::Opt(_)) || matches!(place.k, TX::Global { .. }) || matches!(cur.k, TX::Cond(..) | TX::Block(..)) { cur } else { place.clone() }, r, sp)?;
        if let TX::Bin(o, l, r) = &res.k {
            if self.t.sh(res.ty) == self.t.sh(place.ty) && matches!(l.k, TX::Field(..) | TX::Index(..)) && !matches!(self.t.k(place.ty), TyK::List(_)) {
                self.need(Need::Eq, place.ty, sp);
                pre.push(TS { k: SX::Aug(place, *o, (**r).clone()), sp });
                return Ok(pre);
            }
        }
        pre.extend(self.store(fx, target, place, res, sp)?);
        Ok(pre)
    }

    fn del(&mut self, fx: &mut Fx, x: &Expr) -> Res<Option<TE>> {
        let sp = x.span;
        match &x.kind {
            EK::Name(n) => {
                if let (false, Some(Sym::Func(_) | Sym::Class(_))) = (fx.names.contains_key(n), self.lookup(fx.module, n)) {
                    return Err(Error::new(sp, format!("'{n}' is a function or a class and cannot be deleted")));
                }
                // who deletes a variable needs its value, like everybody who reads it
                let dead = fx.flow.dead;
                let read = self.name(fx, n, sp, None)?;
                let (var, k, ty, path) = match fx.names.get(n) {
                    Some(&l) => {
                        let x = &fx.locals[l as usize];
                        if matches!(x.store, Store::EnvCell(_) | Store::Env(_)) {
                            return Err(Error::new(sp, format!("'{n}' belongs to the function around this one and cannot be deleted here")).hint("assign None to it instead"));
                        }
                        if fx.par.as_ref().is_some_and(|p| l <= p.base) {
                            return Err(Error::new(sp, format!("a parallel loop cannot delete the outer variable '{n}'")));
                        }
                        (Var::L(l), TX::Local(l), x.ty, format!("L{l}"))
                    }
                    None => match self.lookup(fx.module, n) {
                        Some(Sym::Global(g)) => (Var::G(g), TX::Global { id: g, checked: false }, self.globals[g as usize].ty, format!("G{g}")),
                        _ => return err(sp, "cannot delete this expression"),
                    },
                };
                let mut v = vec![te(k, ty, sp)];
                if !fx.flow.assigned.contains(&var) && !dead {
                    v.push(read);
                }
                fx.flow.assigned.remove(&var);
                fx.flow.narrow.retain(|p, _| *p != path && !p.starts_with(&format!("{path}.")));
                fx.deleted.insert(var, sp);
                Ok(Some(te(TX::Op("name.del", v), UNIT, sp)))
            }
            EK::Index(b, i) => {
                let bv = self.value(fx, b, None)?;
                if self.is_py(bv.ty) {
                    let k = self.py_key(fx, i)?;
                    return Ok(Some(self.py_op("py.del_index", vec![bv, k], UNIT, sp)));
                }
                match self.t.k(bv.ty).clone() {
                    TyK::List(_) => {
                        let i = self.value(fx, i, Some(INT))?;
                        let i = self.coerce(fx, i, INT, "a list index")?;
                        Ok(Some(te(TX::Op("list.del", vec![bv, i]), UNIT, sp)))
                    }
                    TyK::Dict(k, _) => {
                        let i = self.value(fx, i, Some(k))?;
                        let i = self.coerce(fx, i, k, "a key of this dict")?;
                        self.need(Need::Hash, k, sp);
                        Ok(Some(te(TX::Op("dict.del", vec![bv, i]), UNIT, sp)))
                    }
                    TyK::Adt(..) => {
                        let i = self.value(fx, i, None)?;
                        Ok(Some(self.method_call_te(fx, bv, "__delitem__", vec![i], sp)?))
                    }
                    _ => Err(self.not_supported(&bv, "have items deleted")),
                }
            }
            EK::Slice(..) => {
                let r = self.expr(fx, x, None)?;
                let TX::Slice(b, parts) = r.k else { return err(sp, "cannot delete this") };
                if self.t.sh(b.ty) == STR {
                    return err(sp, "strings are immutable");
                }
                let mut a = vec![*b];
                let mut has = 0;
                for (i, p) in parts.into_iter().enumerate() {
                    if p.is_some() {
                        has |= 1 << i;
                    }
                    a.push(p.map(|p| *p).unwrap_or(te(TX::Int(if i == 2 { 1 } else { 0 }), INT, sp)));
                }
                a.push(te(TX::Int(has), INT, sp));
                Ok(Some(te(TX::Op("list.del_slice", a), UNIT, sp)))
            }
            EK::Attr(b, n) if self.module_of(fx, b).is_none() && self.class_of(fx, b).is_none() => Ok(Some(self.del_attr(fx, b, n, sp)?)),
            _ => err(sp, "cannot delete this expression"),
        }
    }

    // ---------------------------------------------------------------- loops

    /// Splits an iterable into primitive sources that advance together.
    fn sources(&mut self, fx: &mut Fx, e: &Expr, out: &mut Vec<LoopSrc>) -> Res<Shape> {
        let sp = e.span;
        if let EK::Call(f, args) = &e.kind {
            let plain = args.iter().all(|a| a.name.is_none() && !a.star);
            match &f.kind {
                EK::Name(n) if !fx.names.contains_key(n) && self.lookup(fx.module, n).is_none() => match (plain_name(n), args.len()) {
                    ("range", 1..=3) if plain => {
                        let r = self.range_args(fx, args, sp)?;
                        let ty = r[1].ty;
                        out.push(LoopSrc { kind: Src::Range, e: r, vars: vec![] });
                        return Ok(Shape::Leaf(out.len() - 1, 0, ty));
                    }
                    ("once", 1) => {
                        // one round of a loop that is written out, see uneven_loop
                        let v = self.value(fx, &args[0].value, None)?;
                        let one = Arg { name: None, star: false, value: mk_expr(EK::Int(1), sp) };
                        let r = self.range_args(fx, &[one], sp)?;
                        out.push(LoopSrc { kind: Src::Range, e: r, vars: vec![] });
                        return Ok(Shape::Given(v));
                    }
                    ("enumerate", 1..=2) => {
                        let start = match args.get(1) {
                            Some(a) => {
                                let v = self.value(fx, &a.value, Some(INT))?;
                                self.coerce(fx, v, INT, "the start of enumerate()")?
                            }
                            None => te(TX::Int(0), INT, sp),
                        };
                        let inner = self.sources(fx, &args[0].value, out)?;
                        out.push(LoopSrc { kind: Src::Count, e: vec![start], vars: vec![] });
                        return Ok(Shape::Tuple(vec![Shape::Leaf(out.len() - 1, 0, INT), inner]));
                    }
                    ("zip", 1..) if plain => {
                        let mut v = vec![];
                        for a in args {
                            v.push(self.sources(fx, &a.value, out)?);
                        }
                        return Ok(Shape::Tuple(v));
                    }
                    ("reversed", 1) if plain => {
                        if let EK::Call(g, ra) = &args[0].value.kind {
                            if matches!(&g.kind, EK::Name(n) if plain_name(n) == "range" && !fx.names.contains_key(n)) && ra.iter().all(|a| a.name.is_none() && !a.star) {
                                let r = self.range_args(fx, ra, args[0].value.span)?;
                                out.push(LoopSrc { kind: Src::RevRange, e: r, vars: vec![] });
                                return Ok(Shape::Leaf(out.len() - 1, 0, INT));
                            }
                        }
                        let v = self.value(fx, &args[0].value, None)?;
                        let v = match self.t.k(v.ty).clone() {
                            TyK::List(_) => v,
                            TyK::Adt(..) if self.find_method(v.ty, "__reversed__")?.is_some() => {
                                let r = self.method_call(fx, v, "__reversed__", &[], None, sp)?;
                                return self.value_source(fx, r, out);
                            }
                            _ => self.to_list(fx, v, sp)?,
                        };
                        let t = self.element_of(&v)?;
                        out.push(LoopSrc { kind: Src::RevList, e: vec![v], vars: vec![] });
                        return Ok(Shape::Leaf(out.len() - 1, 0, t));
                    }
                    _ => {}
                },
                EK::Attr(b, m) if args.is_empty() && matches!(m.as_str(), "items" | "keys" | "values") && self.module_of(fx, b).is_none() && self.class_of(fx, b).is_none() => {
                    let v = self.value(fx, b, None)?;
                    if let TyK::Dict(k, t) = *self.t.k(v.ty) {
                        let (kind, shape) = match m.as_str() {
                            "keys" => (Src::DictKeys, Shape::Leaf(out.len(), 0, k)),
                            "values" => (Src::DictVals, Shape::Leaf(out.len(), 0, t)),
                            _ => (Src::DictItems, Shape::Tuple(vec![Shape::Leaf(out.len(), 0, k), Shape::Leaf(out.len(), 1, t)])),
                        };
                        out.push(LoopSrc { kind, e: vec![v], vars: vec![] });
                        return Ok(shape);
                    }
                    let r = self.any_method(fx, v, m, args, None, sp)?;
                    return self.value_source(fx, r, out);
                }
                _ => {}
            }
        }
        if let Some((pre, gen)) = self.lazy_call(fx, e)? {
            // enumerate(map(f, xs)): advance it step by step
            let g = self.value(fx, &gen, None)?;
            return self.value_source(fx, self.wrap_pre(pre, g), out);
        }
        if let EK::Tuple(v) = &e.kind {
            // `for x in 1, 2, 3`
            let l = self.value(fx, &mk_expr(EK::List(v.clone()), sp), None)?;
            return self.value_source(fx, l, out);
        }
        let v = self.value(fx, e, None)?;
        self.value_source(fx, v, out)
    }

    pub fn range_args(&mut self, fx: &mut Fx, args: &[Arg], at: Span) -> Res<Vec<TE>> {
        if !(1..=3).contains(&args.len()) {
            return err(at, format!("range() takes 1 to 3 arguments, but {} given", args.len()));
        }
        let mut v = vec![];
        for a in args {
            let x = self.value(fx, &a.value, Some(INT))?;
            v.push(self.coerce(fx, x, INT, "a range() argument")?);
        }
        let sp = v[0].sp;
        if v.len() == 1 {
            v.insert(0, te(TX::Int(0), INT, sp));
        }
        if v.len() == 2 {
            v.push(te(TX::Int(1), INT, sp));
        }
        if super::exprs::const_int(&v[2]) == Some(0) {
            return err(v[2].sp, "the range() step cannot be 0");
        }
        Ok(v)
    }

    fn value_source(&mut self, fx: &mut Fx, v: TE, out: &mut Vec<LoopSrc>) -> Res<Shape> {
        let sp = v.sp;
        let (kind, ty) = match self.t.k(v.ty).clone() {
            TyK::List(t) => (Src::List, t),
            TyK::Str => (Src::Str, STR),
            TyK::Dict(k, _) => (Src::DictKeys, k),
            TyK::Set(t) => (Src::Set, t),
            TyK::Iter(t) => (Src::Iter, t),
            TyK::File => (Src::File, STR),
            TyK::Py => {
                let v = self.py_elements(fx, v, sp)?;
                return self.value_source(fx, v, out);
            }
            TyK::Chan(t) => (Src::Chan, t),
            TyK::Tuple(items) => {
                let l = self.with_temp(fx, v, |c, fx, t| {
                    let mut ty = match items.first() {
                        Some(x) => *x,
                        None => c.t.var(sp, "element of this empty tuple"),
                    };
                    for x in &items {
                        ty = c.join(ty, *x)?.ok_or_else(|| Error::new(sp, "cannot loop over a tuple whose elements have different types").hint("unpack it: a, b = ...; zip(*rows) of tuples is a tuple with one list per column"))?;
                    }
                    let mut v = vec![];
                    for (i, x) in items.iter().enumerate() {
                        v.push(c.coerce(fx, te(TX::TupleGet(bx(t.clone()), i as u32), *x, sp), ty, "this element")?);
                    }
                    let lt = c.t.list(ty);
                    Ok(te(TX::List(v), lt, sp))
                })?;
                return self.value_source(fx, l, out);
            }
            TyK::Item(_) if self.item_class(v.ty).is_some_and(|c| self.class_def(c).kind == ClassKind::Enum) => {
                // for c in Color
                let c = self.item_class(v.ty).unwrap();
                match self.members(c, sp) {
                    Some(l) => return self.value_source(fx, l, out),
                    None => return err(sp, "cannot loop over this enum: its variants have no values"),
                }
            }
            TyK::Adt(..) if self.is_named(v.ty) => {
                let t = self.as_tuple(fx, v)?;
                return self.value_source(fx, t, out);
            }
            TyK::Adt(..) if self.is_vartuple(v.ty).is_some() => {
                let l = self.vartuple_list(v)?;
                return self.value_source(fx, l, out);
            }
            TyK::Adt(..) => {
                // inside of a loop for the graphics card, which has waited for its arrays: the elements themselves
                let row = matches!(self.t.k(v.ty), TyK::Adt(_, a) if a.len() == 2 && matches!(self.t.k(a[1]), TyK::Tuple(s) if s.len() == 1));
                if fx.par.as_ref().is_some_and(|p| p.card) && row && plain(&v) && self.find_method(v.ty, "__elements__")?.is_some() {
                    let xs = self.method_call_te(fx, v, "__elements__", vec![], sp)?;
                    return self.value_source(fx, xs, out);
                }
                if self.find_method(v.ty, "__iter__")?.is_some() {
                    let r = self.method_call(fx, v, "__iter__", &[], None, sp)?;
                    if self.adt(r.ty).is_some() {
                        return self.next_source(fx, r, out);
                    }
                    return self.value_source(fx, r, out);
                }
                if self.find_method(v.ty, "__next__")?.is_some() {
                    return self.next_source(fx, v, out);
                }
                return Err(Error::new(sp, format!("cannot loop over {}", self.t.show(v.ty))).hint("define __iter__ with 'yield'"));
            }
            _ => {
                if let Some(v) = self.given(fx, &v, Use::Is("is not iterable")) {
                    return self.value_source(fx, v, out);
                }
                let e = Error::new(sp, format!("cannot loop over {}", self.t.show(v.ty)));
                return Err(match self.t.k(v.ty) {
                    TyK::Int(_) | TyK::Var(_) if self.t.is_int(v.ty) => e.hint("use range(n)"),
                    TyK::Opt(_) => e.hint("the value may be None: check it first, or use 'x ?? []'"),
                    TyK::Var(_) => self.no_infer(v.ty, sp, "this value"),
                    _ => e,
                });
            }
        };
        out.push(LoopSrc { kind, e: vec![v], vars: vec![] });
        Ok(Shape::Leaf(out.len() - 1, 0, ty))
    }

    /// Objects with `__next__` raising StopIteration: adapt through a prelude generator.
    fn next_source(&mut self, fx: &mut Fx, v: TE, out: &mut Vec<LoopSrc>) -> Res<Shape> {
        let r = self.drive(fx, v)?;
        self.value_source(fx, r, out)
    }
    /// An iterator that calls the `__next__` of this object
    pub fn drive(&mut self, fx: &mut Fx, v: TE) -> Res<TE> {
        let sp = v.sp;
        if self.find_method(v.ty, "__next__")?.is_none() {
            return err(sp, format!("{} is not an iterator: it has no __next__", self.t.show(v.ty)));
        }
        let Some(Sym::Func(f)) = self.modules[self.prelude].names.get("_drive").cloned() else { panic!("prelude lacks _drive") };
        self.call_def(fx, &f, self.prelude, None, calls::te_args(vec![v]), None, sp)
    }

    /// Any iterable value as a new list.
    pub fn to_list(&mut self, fx: &mut Fx, v: TE, sp: Span) -> Res<TE> {
        if self.is_py(v.ty) {
            let t = self.t.list(PY);
            return self.coerce(fx, v, t, "a list");
        }
        if self.is_vartuple(v.ty).is_some() {
            let l = self.vartuple_list(v)?;
            let ty = l.ty;
            return Ok(te(TX::Op("list.copy", vec![l]), ty, sp));
        }
        let n = self.fresh("it");
        let ss = self.assign_local(fx, &n, None, v, sp)?;
        let r = self.template(fx, "[_x for _x in it]", &[("it", name_expr(&n, sp))], None, sp)?;
        Ok(self.wrap_pre(ss, r))
    }

    /// Binds loop variables: plain names receive the value directly, everything else through body statements.
    fn bind_target(&mut self, fx: &mut Fx, target: &Expr, shape: &Shape, vars: &mut Vec<(usize, usize, LocalId)>, pre: &mut Vec<TS>) -> Res<()> {
        let sp = target.span;
        match (shape, &target.kind) {
            (Shape::Leaf(s, k, ty), EK::Name(n)) if !self.is_global_scope(fx, n) => {
                if self.t.sh(*ty) == UNIT {
                    return err(sp, "there is no value to loop over");
                }
                let l = match fx.names.get(n) {
                    Some(&l) if self.ask_same(fx.locals[l as usize].ty, *ty, sp) => self.declare(fx, n, *ty, sp),
                    Some(&l) if fx.par.as_ref().is_none_or(|p| l > p.base) && !self.t.floats_literal(*ty, fx.locals[l as usize].ty) && !self.t.floats_literal(fx.locals[l as usize].ty, *ty) && self.t.can_unify(fx.locals[l as usize].ty, *ty) && !self.t.has_item(*ty) && !matches!(self.t.k(*ty), TyK::Fn(..)) && !matches!(fx.locals[l as usize].store, Store::Env(_)) => {
                        // also when a nested function shares it (a cell): Python has one variable of a name, and the function sees what the loop has set
                        self.t.unify(fx.locals[l as usize].ty, *ty);
                        fx.move_in(l);
                        l
                    }
                    // `b = 99; for b in data:` with bytes: every one of them is a whole number, and without a round b stays 99
                    Some(&l) if fx.par.as_ref().is_none_or(|p| l > p.base) && !matches!(fx.locals[l as usize].store, Store::Env(_))
                        && matches!((self.t.k(fx.locals[l as usize].ty), self.t.k(*ty)), (TyK::Int(a), TyK::Int(b)) if a.range().0 <= b.range().0 && a.range().1 >= b.range().1) => {
                        fx.move_in(l);
                        l
                    }
                    _ => self.declare(fx, n, *ty, sp),
                };
                fx.flow.narrow.retain(|p, _| p != &format!("L{l}") && !p.starts_with(&format!("L{l}.")));
                fx.flow.assigned.insert(Var::L(l));
                fx.in_loops.insert(Var::L(l));
                let lt = fx.locals[l as usize].ty;
                if self.t.sh(lt) != self.t.sh(*ty) || vars.iter().any(|v| v.2 == l) || !matches!(fx.locals[l as usize].store, Store::Plain) {
                    // widened by an earlier attempt, or shared with a closure: go through a temporary
                    let t = self.temp(fx, *ty, sp);
                    vars.push((*s, *k, t));
                    let v = self.local(fx, t, sp);
                    let (orig, v) = (v.ty, self.coerce_variable(fx, v, lt, "the loop variable")?);
                    pre.push(TS { k: SX::Set(te(TX::Local(l), lt, sp), v), sp });
                    self.narrow_after(fx, &format!("L{l}"), lt, orig, false);
                } else {
                    vars.push((*s, *k, l));
                }
                Ok(())
            }
            (Shape::Tuple(v), EK::Tuple(ts) | EK::List(ts)) if v.len() == ts.len() && !ts.iter().any(|t| matches!(t.kind, EK::Star(_))) => {
                for (s, t) in v.iter().zip(ts) {
                    self.bind_target(fx, t, s, vars, pre)?;
                }
                Ok(())
            }
            (Shape::Tuple(v), EK::Tuple(ts)) if !ts.iter().any(|t| matches!(t.kind, EK::Star(_))) => {
                err(sp, format!("this loop yields {} values per step but there are {} names", v.len(), ts.len()))
            }
            _ => {
                let v = self.shape_value(fx, shape, vars, sp);
                // the names belong to the block of the loop, so that they can start new variables there
                let inner = fx.path.pop();
                let r = self.assign_value(fx, target, v, sp);
                fx.path.extend(inner);
                pre.extend(r?);
                Ok(())
            }
        }
    }

    fn shape_value(&mut self, fx: &mut Fx, shape: &Shape, vars: &mut Vec<(usize, usize, LocalId)>, sp: Span) -> TE {
        match shape {
            Shape::Given(v) => v.clone(),
            Shape::Leaf(s, k, ty) => {
                let t = self.temp(fx, *ty, sp);
                vars.push((*s, *k, t));
                self.local(fx, t, sp)
            }
            Shape::Tuple(v) => {
                let items: Vec<TE> = v.iter().map(|x| self.shape_value(fx, x, vars, sp)).collect();
                let ty = self.t.mk(TyK::Tuple(items.iter().map(|i| i.ty).collect()));
                te(TX::Tuple(items), ty, sp)
            }
        }
    }

    /// `map(f, xs)` and `filter(f, xs)` as a generator expression.
    pub fn lazy_call(&mut self, fx: &mut Fx, e: &Expr) -> Res<Option<(Vec<TS>, Expr)>> {
        let EK::Call(g, args) = &e.kind else { return Ok(None) };
        let EK::Name(n) = &g.kind else { return Ok(None) };
        let (plain, sp) = (args.iter().all(|a| a.name.is_none() && !a.star), e.span);
        let known = (plain_name(n) == "map" && args.len() >= 2) || (plain_name(n) == "filter" && args.len() == 2);
        if !plain || !known || fx.names.contains_key(n) || self.lookup(fx.module, n).is_some() {
            return Ok(None);
        }
        let mut pre = vec![];
        let f = self.function_arg(fx, &args[0].value, &mut pre)?;
        let xs: Vec<Expr> = args[1..].iter().map(|_| name_expr(&self.fresh("m"), sp)).collect();
        let call = mk_expr(EK::Call(Box::new(f.clone()), xs.iter().map(|x| Arg { name: None, star: false, value: x.clone() }).collect()), sp);
        let (elt, ifs) = match plain_name(n) {
            "map" => (call, vec![]),
            _ if matches!(f.kind, EK::None) => (xs[0].clone(), vec![xs[0].clone()]),
            _ => (xs[0].clone(), vec![call]),
        };
        let (target, source) = if args.len() > 2 {
            (mk_expr(EK::Tuple(xs), sp), mk_expr(EK::Call(Box::new(name_expr("!zip", sp)), args[1..].to_vec()), sp))
        } else {
            (xs[0].clone(), args[1].value.clone())
        };
        let clause = CompFor { target, iter: source, ifs };
        Ok(Some((pre, mk_expr(EK::Comp { kind: CompKind::Gen, elt: Box::new(elt), val: None, clauses: vec![clause], parallel: false }, sp))))
    }

    pub fn for_loop(&mut self, fx: &mut Fx, target: &Expr, iter: &Expr, body: &[Stmt], orelse: &[Stmt], sp: Span) -> Res<Vec<TS>> {
        // `for x in map(f, ys)` and `filter(f, ys)` are generators
        if let Some((mut pre, gen)) = self.lazy_call(fx, iter)? {
            pre.extend(self.for_loop(fx, target, &gen, body, orelse, sp)?);
            return Ok(pre);
        }
        if let Some(all) = self.uneven_loop(fx, target, iter, body, orelse, sp)? {
            return Ok(all);
        }
        // `for x in (f(y) for y in ys if c)`: run the inner loop directly
        if let EK::Comp { kind: CompKind::Gen, elt, clauses, .. } = &iter.kind {
            if clauses.len() == 1 {
                let c = &clauses[0];
                let mut inner = vec![];
                for i in &c.ifs {
                    let not = mk_expr(EK::Not(Box::new(self.part(fx, i))), i.span);
                    inner.push(Stmt { kind: SK::If(not, vec![Stmt { kind: SK::Continue, span: sp }], vec![]), span: i.span });
                }
                inner.push(Stmt { kind: SK::Assign(vec![target.clone()], self.part(fx, elt)), span: elt.span });
                inner.extend(body.iter().cloned());
                // the generator's own variable stays private
                let names: Vec<String> = {
                    let s = Stmt { kind: SK::Assign(vec![c.target.clone()], mk_expr(EK::None, sp)), span: sp };
                    let mut v = vec![];
                    syntax::bindings(std::slice::from_ref(&s), &mut |n| v.push(n.to_string()));
                    v
                };
                if !names.iter().any(|n| fx.names.contains_key(n) || matches!(self.lookup(fx.module, n), Some(Sym::Global(_)))) {
                    let added: Vec<String> = if fx.is_module { names.iter().map(|n| format!("!{n}")).filter(|n| fx.globals.insert(n.clone())).collect() } else { vec![] };
                    let r = self.for_loop(fx, &c.target, &c.iter, &inner, orelse, sp)?;
                    for n in added {
                        fx.globals.remove(&n);
                    }
                    for n in names {
                        fx.names.remove(&n);
                    }
                    return Ok(r);
                }
            }
        }
        let mut srcs = vec![];
        let shape = self.sources(fx, iter, &mut srcs)?;
        let mut keep = self.loop_start(fx, body, sp);
        self.kill_changed(fx, &[Stmt { kind: SK::Assign(vec![target.clone()], mk_expr(EK::None, sp)), span: sp }]);
        keep.retain(|k| fx.flow.narrow.contains_key(&k.0));
        let base = fx.flow.clone();
        fx.enter();
        let path = fx.path.clone();
        fx.loops.push(LoopCx { breaks: vec![], conts: vec![], par: false, path });
        let (mut vars, mut pre) = (vec![], vec![]);
        self.bind_target(fx, target, &shape, &mut vars, &mut pre)?;
        for s in body {
            self.stmt(fx, s, &mut pre)?;
            if std::mem::take(&mut fx.static_dead) {
                break; // decided at compile time: the rest of the body never runs
            }
        }
        fx.leave();
        let l = fx.loops.pop().unwrap();
        self.loop_end(fx, keep, l.conts);
        for (i, s) in srcs.iter_mut().enumerate() {
            let n = if s.kind == Src::DictItems { 2 } else { 1 };
            for k in 0..n {
                let v = match vars.iter().find(|v| v.0 == i && v.1 == k) {
                    Some(v) => v.2,
                    None => u32::MAX,
                };
                s.vars.push(v);
            }
        }
        let mut end = base;
        end.assigned.retain(|v| !matches!(v, Var::L(l) if *l as usize >= fx.locals.len()));
        fx.flow = end;
        let e = self.block(fx, orelse)?;
        for x in l.breaks {
            fx.flow = self.merge_flow(std::mem::take(&mut fx.flow), x);
        }
        Ok(vec![TS { k: SX::For(srcs, pre, e), sp }])
    }

    fn parallel_for(&mut self, fx: &mut Fx, target: &Expr, iter: &Expr, body: &[Stmt], orelse: &[Stmt], sp: Span) -> Res<Vec<TS>> {
        if !orelse.is_empty() {
            return err(sp, "a parallel loop has no 'else' block");
        }
        if fx.par.is_some() {
            // already parallel outside. On the graphics card a block of threads can share the rounds, see gpu/team.rs
            self.inner_parallel.insert(sp);
            return self.for_loop(fx, target, iter, body, orelse, sp);
        }
        if fx.yields.is_some() {
            return Err(Error::new(sp, "parallel loops are not supported inside a generator").hint("move the loop into its own function"));
        }
        if !fx.product && self.insts[fx.inst as usize].def.has_decorator("gpu") {
            if let Some(done) = self.product_of(fx, target, iter, body, sp)? {
                fx.product = true;
                let plain = self.parallel_for(fx, target, iter, body, orelse, sp);
                fx.product = false;
                return Ok(vec![TS { k: SX::If(te(TX::Not(bx(done)), BOOL, sp), plain?, vec![]), sp }]);
            }
        }
        self.uses_threads = true;
        let gpu = self.insts[fx.inst as usize].def.has_decorator("gpu").then_some(u32::MAX);
        let mut out = vec![];
        // Locals of module level code are globals: give the loop private copies to capture.
        let range = matches!(&iter.kind, EK::Call(f, a) if matches!(&f.kind, EK::Name(n) if plain_name(n) == "range") && a.len() <= 2 && a.iter().all(|x| x.name.is_none() && !x.star));
        // `parallel for i, x in enumerate(xs)`: i is the loop index itself
        let mut index_name = None;
        let (mut target, mut iter) = (target, iter);
        if let (EK::Call(f, a), EK::Tuple(ts)) = (&iter.kind, &target.kind) {
            if let ([one], [Expr { kind: EK::Name(n), .. }, rest]) = (&a[..], &ts[..]) {
                if matches!(&f.kind, EK::Name(e) if plain_name(e) == "enumerate" && !fx.names.contains_key(e)) && one.name.is_none() && !one.star {
                    index_name = Some(n.clone());
                    target = rest;
                    iter = &one.value;
                }
            }
        }
        let range = range && index_name.is_none();
        let (lo, hi, list) = if range {
            let EK::Call(_, a) = &iter.kind else { unreachable!() };
            let r = self.range_args(fx, a, iter.span)?;
            let mut it = r.into_iter();
            (it.next().unwrap(), it.next().unwrap(), None)
        } else {
            let v = self.value(fx, iter, None)?;
            // an array of the module gpu stays where it is
            let whole = self.adt(v.ty).is_some() && self.find_method(v.ty, "__elements__")?.is_some();
            let v = if whole || matches!(self.t.k(v.ty), TyK::List(_)) { v } else { self.to_list(fx, v, sp)? };
            let l = self.temp(fx, v.ty, sp);
            let t = self.local(fx, l, sp);
            out.push(TS { k: SX::Set(t.clone(), v), sp });
            let n = if whole { self.method_call_te(fx, t.clone(), "__len__", vec![], sp)? } else { te(TX::Op("len", vec![t.clone()]), INT, sp) };
            (te(TX::Int(0), INT, sp), n, Some(t))
        };
        self.kill_changed(fx, body);
        if fx.is_module {
            return self.parallel_at_module(fx, target, index_name, lo, hi, list, body, out, sp);
        }
        let base = fx.locals.len() as LocalId;
        let (names, flow) = (fx.names.clone(), fx.flow.clone());
        let var = self.temp(fx, INT, sp);
        fx.par = Some(ParCx { base, captures: BTreeSet::new(), reductions: vec![], card: gpu.is_some() });
        fx.loops.push(LoopCx { breaks: vec![], conts: vec![], par: true, path: vec![] });
        fx.enter();
        let mut b = vec![];
        let i = self.local(fx, var, sp);
        match list {
            None => match &target.kind {
                EK::Name(n) => {
                    // the user's name is the loop index itself
                    fx.names.insert(n.clone(), var);
                    fx.locals[var as usize].name = n.clone();
                }
                _ => return err(target.span, "a parallel range loop needs one variable"),
            },
            Some(l) => {
                let TX::Local(ll) = l.k else { unreachable!() };
                fx.par.as_mut().unwrap().captures.insert(ll);
                // fresh names so that outer variables of the same name are not touched
                let mut tn = vec![];
                let s = Stmt { kind: SK::Assign(vec![target.clone()], mk_expr(EK::None, sp)), span: sp };
                syntax::bindings(std::slice::from_ref(&s), &mut |n| tn.push(n.to_string()));
                for n in tn {
                    fx.names.remove(&n);
                }
                if let Some(n) = &index_name {
                    fx.names.insert(n.clone(), var);
                    fx.locals[var as usize].name = n.clone();
                }
                let l = if self.adt(l.ty).is_some() { self.method_call_te(fx, l, "__elements__", vec![], sp)? } else { l };
                let TyK::List(t) = *self.t.k(l.ty) else { return err(sp, "__elements__ must return a list") };
                let v = te(TX::Index(bx(l), bx(i)), t, sp);
                b.extend(self.assign_value(fx, target, v, sp)?);
            }
        }
        for s in body {
            self.stmt(fx, s, &mut b)?;
        }
        fx.leave();
        fx.loops.pop();
        let p = fx.par.take().unwrap();
        fx.leave_names(names);
        fx.flow = flow;
        let end = fx.locals.len() as LocalId;
        out.push(TS {
            k: SX::ParFor { var, lo, hi, body: b, first_inner: base, end_inner: end, captures: p.captures.into_iter().collect(), reductions: p.reductions, gpu },
            sp,
        });
        Ok(out)
    }

    /// At module level, outer variables are globals. Reductions run on local copies that are written back.
    #[allow(clippy::too_many_arguments)]
    fn parallel_at_module(&mut self, fx: &mut Fx, target: &Expr, index_name: Option<String>, lo: TE, hi: TE, list: Option<TE>, body: &[Stmt], mut out: Vec<TS>, sp: Span) -> Res<Vec<TS>> {
        let mut reduced: Vec<String> = vec![];
        fn find(body: &[Stmt], out: &mut Vec<String>) {
            for s in body {
                let name = match &s.kind {
                    SK::AugAssign(Expr { kind: EK::Name(n), .. }, ..) => Some(n),
                    SK::Assign(t, v) => match &t[..] {
                        [Expr { kind: EK::Name(n), .. }] if min_max_of(n, v).is_some() => Some(n),
                        _ => None,
                    },
                    _ => None,
                };
                if let Some(n) = name {
                    if !out.contains(n) {
                        out.push(n.clone());
                    }
                }
                let mut subs: Vec<&[Stmt]> = vec![];
                syntax::each_part(s, &mut |_| {}, &mut |b| subs.push(b));
                subs.into_iter().for_each(|b| find(b, out));
            }
        }
        find(body, &mut reduced);
        let mut written: HashSet<String> = HashSet::new();
        syntax::bindings(body, &mut |n| {
            written.insert(n.to_string());
        });
        let s = Stmt { kind: SK::Assign(vec![target.clone()], mk_expr(EK::None, sp)), span: sp };
        syntax::bindings(std::slice::from_ref(&s), &mut |n| {
            written.insert(n.to_string());
        });
        let saved_names = fx.names.clone();
        let mut back = vec![];
        // local shadows of the globals the body mentions
        let mut used = HashSet::new();
        let probe = FuncDef {
            name: String::new(), tparams: vec![], params: vec![], ret: None, body: Some(body.to_vec()), decorators: vec![], is_gen: false,
            is_lambda: true, ext: None, span: sp,
        };
        used.extend(syntax::free_names(&probe));
        used.extend(reduced.iter().cloned());
        // assigned names that already exist outside are outer variables too, and assigning them is an error
        let mut assigned: HashSet<String> = HashSet::new();
        syntax::bindings(body, &mut |n| {
            assigned.insert(n.to_string());
        });
        used.extend(assigned);
        let mut used: Vec<String> = used.into_iter().collect();
        used.sort();
        for n in used {
            let Some(Sym::Global(g)) = self.lookup(fx.module, &n) else { continue };
            if fx.names.contains_key(&n) || !fx.flow.assigned.contains(&Var::G(g)) {
                continue;
            }
            let v = self.name(fx, &n, sp, None)?;
            let l = self.temp(fx, v.ty, sp);
            fx.names.insert(n.clone(), l);
            fx.locals[l as usize].name = n.clone();
            self.par_globals.push((sp, l, g));
            out.push(TS { k: SX::Set(self.local(fx, l, sp), v), sp });
            if reduced.contains(&n) {
                back.push((g, l));
            }
        }
        let added: Vec<String> = written.iter().map(|n| format!("!{n}")).filter(|n| fx.globals.insert(n.clone())).collect();
        fx.is_module = false;
        let globals = std::mem::take(&mut fx.globals);
        // run the ordinary path on the local copies
        let base = fx.locals.len() as LocalId;
        let _ = base;
        let r = self.parallel_checked(fx, target, index_name, lo, hi, list, body, sp);
        fx.globals = globals;
        fx.is_module = true;
        for n in added {
            fx.globals.remove(&n);
        }
        out.extend(r?);
        for (g, l) in back {
            let ty = self.globals[g as usize].ty;
            let v = self.local(fx, l, sp);
            out.push(TS { k: SX::Set(te(TX::Global { id: g, checked: false }, ty, sp), v), sp });
        }
        fx.names = saved_names;
        Ok(out)
    }

    #[allow(clippy::too_many_arguments)]
    fn parallel_checked(&mut self, fx: &mut Fx, target: &Expr, index_name: Option<String>, lo: TE, hi: TE, list: Option<TE>, body: &[Stmt], sp: Span) -> Res<Vec<TS>> {
        // Rebuild an iterable expression over temporaries and reuse the function-level code.
        let mut pre = vec![];
        let mut bind = |c: &mut Checker, fx: &mut Fx, v: TE| -> Expr {
            // (a number stays one: a loop that begins at 0 needs no look at negative places)
            if let (TX::Int(k), true) = (&v.k, v.ty == INT) {
                if *k >= 0 {
                    return mk_expr(EK::Int(*k as _), sp);
                }
            }
            let n = c.fresh("p");
            let l = c.declare(fx, &n, v.ty, sp);
            fx.flow.assigned.insert(Var::L(l));
            pre.push(TS { k: SX::Set(c.local(fx, l, sp), v), sp });
            name_expr(&n, sp)
        };
        let iter = match list {
            Some(l) => bind(self, fx, l),
            None => {
                let (a, b) = (bind(self, fx, lo), bind(self, fx, hi));
                let args = [a, b].into_iter().map(|value| Arg { name: None, star: false, value }).collect();
                mk_expr(EK::Call(Box::new(name_expr("!range", sp)), args), sp)
            }
        };
        let r = match index_name {
            Some(n) => {
                let call = mk_expr(EK::Call(Box::new(name_expr("!enumerate", sp)), vec![Arg { name: None, star: false, value: iter }]), sp);
                let t = mk_expr(EK::Tuple(vec![name_expr(&n, sp), target.clone()]), sp);
                self.parallel_for(fx, &t, &call, body, &[], sp)?
            }
            None => self.parallel_for(fx, target, &iter, body, &[], sp)?,
        };
        pre.extend(r);
        Ok(pre)
    }

    // ---------------------------------------------------------------- try / with

    fn try_stmt(&mut self, fx: &mut Fx, body: &[Stmt], handlers: &[Handler], orelse: &[Stmt], finally: &[Stmt]) -> Res<SX> {
        if let Some(hs) = self.python_handlers(fx, handlers) {
            return self.try_stmt(fx, body, &hs, orelse, finally);
        }
        let before = fx.flow.clone();
        let guard = fx.py_guard.take_if(|g| handlers.first().is_some_and(|h| h.name.as_ref() == Some(&g.0)));
        let exits: Vec<usize> = fx.loops.iter().map(|l| l.breaks.len()).collect();
        fx.try_depth += 1;
        let mut b = self.block(fx, body)?;
        let mut after_body = std::mem::replace(&mut fx.flow, before.clone());
        self.kill_changed(fx, body);
        let mut entry = std::mem::take(&mut fx.flow);
        self.perhaps_deleted(fx, body, &mut entry);
        let o = if orelse.is_empty() {
            vec![]
        } else {
            fx.flow = after_body;
            let o = self.block(fx, orelse)?;
            after_body = std::mem::take(&mut fx.flow);
            o
        };
        let _ = &mut b;
        let full = after_body.clone();
        let mut result = after_body;
        let (base, all) = (self.exception_type(), self.base_exception());
        let (mut hs, mut named) = (vec![], vec![]);
        let was = std::mem::replace(&mut fx.in_except, true);
        for h in handlers {
            fx.flow = entry.clone();
            let mut types = vec![];
            for t in &h.types {
                let ty = self.resolve_type(t, fx.module, &fx.tparams.clone())?;
                if self.adt(ty).is_none() || !self.is_sub(ty, all)? {
                    return Err(Error::new(t.span, format!("{} is not an exception class", self.t.show(ty))));
                }
                self.class_inst(ty)?;
                types.push(ty);
            }
            let saved = h.name.as_ref().map(|n| (n.clone(), fx.names.get(n).copied()));
            let mut hb: Vec<TS> = vec![];
            if let Some((v, end)) = h.name.as_ref().and_then(|n| self.end_name(fx, n, h.span)) {
                named.push(v);
                hb.push(end);
            }
            let var = match &h.name {
                Some(n) => {
                    let mut ty = base;
                    if types.len() == 1 {
                        ty = types[0];
                    }
                    for t in types.clone() {
                        if !self.is_sub(t, ty)? {
                            ty = all;
                        }
                    }
                    let l = self.declare(fx, n, ty, h.span);
                    fx.flow.assigned.insert(Var::L(l));
                    Some(l)
                }
                None => None,
            };
            let mut hidden = None;
            if h.py {
                // the name stands for the Python object
                let n = h.name.as_ref().expect("a Python handler has a name");
                let x = te(TX::Local(var.unwrap()), types[0], h.span);
                let v = self.py_op("py.exception", vec![x], PY, h.span);
                let l = self.declare(fx, n, PY, h.span);
                fx.flow.assigned.insert(Var::L(l));
                hb.push(TS { k: SX::Set(te(TX::Local(l), PY, h.span), v), sp: h.span });
                hidden = Some(());
            }
            let _ = hidden;
            hb.extend(self.block(fx, &h.body)?);
            if let Some((n, old)) = saved {
                match old {
                    Some(l) => fx.names.insert(n, l),
                    None => fx.names.remove(&n),
                };
            }
            result = self.merge_flow(result, std::mem::take(&mut fx.flow));
            hs.push(THandler { types, var, body: hb });
        }
        fx.in_except = was;
        if let (Some((_, flag)), false, false) = (guard, full.dead, result.dead) {
            // `with` of a Python object may swallow an exception; the flag tells whether it did
            for v in full.assigned.difference(&result.assigned.clone()) {
                result.maybe.insert(*v, flag.clone());
            }
        }
        let mut f = vec![];
        if !finally.is_empty() {
            for h in handlers {
                self.perhaps_deleted(fx, &h.body, &mut entry);
            }
            self.perhaps_deleted(fx, orelse, &mut entry);
            entry.assigned.retain(|v| !named.contains(v));
            fx.flow = entry;
            for h in handlers {
                self.kill_changed(fx, &h.body);
            }
            self.kill_changed(fx, orelse);
            let was = std::mem::replace(&mut fx.in_finally, true);
            let loops = std::mem::take(&mut fx.loops);
            f = self.block(fx, finally)?;
            fx.loops = loops;
            fx.in_finally = was;
            let fin = std::mem::take(&mut fx.flow);
            result.assigned.extend(fin.assigned);
            result.dead |= fin.dead;
            let mut ch = HashSet::new();
            syntax::changed(finally, &mut ch);
            fx.flow = result;
            self.kill_changed(fx, finally);
            result = std::mem::take(&mut fx.flow);
            for (k, n) in exits.into_iter().enumerate() {
                for b in n..fx.loops[k].breaks.len() {
                    fx.flow = std::mem::take(&mut fx.loops[k].breaks[b]);
                    self.kill_changed(fx, finally);
                    fx.loops[k].breaks[b] = std::mem::take(&mut fx.flow);
                }
            }
        }
        fx.flow = result;
        fx.try_depth -= 1;
        Ok(SX::Try { body: b, handlers: hs, orelse: o, finally: f })
    }

    /// `except E as e:` takes the name for itself and deletes it at the end: what an older variable `e` held is gone as soon as the handler begins.
    fn end_name(&mut self, fx: &mut Fx, n: &str, sp: Span) -> Option<(Var, TS)> {
        let (var, k, ty, path) = match fx.names.get(n) {
            _ if n.starts_with('$') => return None,
            Some(&l) => {
                let x = &fx.locals[l as usize];
                if matches!(x.store, Store::EnvCell(_) | Store::Env(_)) || fx.par.as_ref().is_some_and(|p| l <= p.base) {
                    return None;
                }
                (Var::L(l), TX::Local(l), x.ty, format!("L{l}"))
            }
            None => match self.modules[fx.module].names.get(n) {
                Some(Sym::Global(g)) if self.is_global_scope(fx, n) => (Var::G(*g), TX::Global { id: *g, checked: false }, self.globals[*g as usize].ty, format!("G{g}")),
                _ => return None,
            },
        };
        fx.flow.narrow.retain(|p, _| *p != path && !p.starts_with(&format!("{path}.")));
        fx.flow.assigned.remove(&var);
        fx.ended.insert(var);
        Some((var, TS { k: SX::Expr(te(TX::Op("name.del", vec![te(k, ty, sp)]), UNIT, sp)), sp }))
    }
    /// Variables that these statements delete somewhere
    fn deleted_in(&self, fx: &Fx, body: &[Stmt]) -> Vec<Var> {
        let mut gone = vec![];
        syntax::deletes(body, &mut |n| gone.extend(match (fx.names.get(n), self.modules[fx.module].names.get(n)) {
            (Some(&l), _) => Some(Var::L(l)),
            (None, Some(Sym::Global(g))) => Some(Var::G(*g)),
            _ => None,
        }));
        gone
    }
    /// For whoever comes after an exception in these statements: the variables that they delete may have no value then.
    fn perhaps_deleted(&self, fx: &mut Fx, body: &[Stmt], flow: &mut Flow) {
        for var in self.deleted_in(fx, body) {
            if flow.assigned.remove(&var) {
                fx.ended.insert(var);
            }
        }
    }

    /// `except requests.HTTPError as e:` where the class is a Python object:
    ///     except Exception as e:                (e is the Python object)
    ///         if isinstance(e, requests.HTTPError): body
    ///         else:
    ///             try: raise
    ///             except ...: the other handlers
    fn python_handlers(&mut self, fx: &mut Fx, handlers: &[Handler]) -> Option<Vec<Handler>> {
        let mut found = None;
        for (i, h) in handlers.iter().enumerate() {
            if !h.py && h.types.iter().any(|t| self.python_class(fx, t).is_some()) {
                found = Some(i);
                break;
            }
        }
        let i = found?;
        let h = &handlers[i];
        let sp = h.span;
        let stmt = |kind: SK| Stmt { kind, span: sp };
        let name = h.name.clone().unwrap_or_else(|| self.fresh("e"));
        let mut test: Option<Expr> = None;
        for t in &h.types {
            let class = match self.python_class(fx, t) {
                Some(e) => e,
                // a class of Cypra in the same list: by its name in Python
                None => match &t.kind {
                    TK::Name(n, _) => mk_expr(EK::Attr(Box::new(mk_expr(EK::Call(Box::new(name_expr("$pyimport", t.span)),
                        vec![Arg { name: None, star: false, value: mk_expr(EK::Str("builtins".into()), t.span) }]), t.span)), n.clone()), t.span),
                    _ => continue,
                },
            };
            let args = [name_expr(&name, sp), class].into_iter().map(|value| Arg { name: None, star: false, value }).collect();
            let one = mk_expr(EK::Call(Box::new(name_expr("!isinstance", t.span)), args), t.span);
            test = Some(match test {
                Some(a) => mk_expr(EK::Or(Box::new(a), Box::new(one)), sp),
                None => one,
            });
        }
        let rest = handlers[i + 1..].to_vec();
        let again = if rest.is_empty() {
            stmt(SK::Raise(None))
        } else {
            stmt(SK::Try { body: vec![stmt(SK::Raise(None))], handlers: rest.clone(), orelse: vec![], finally: vec![] })
        };
        let body = vec![stmt(SK::If(test?, h.body.clone(), vec![again]))];
        let ty = TypeExpr { kind: TK::Name("Exception".into(), vec![]), span: sp };
        let mut out = handlers[..i].to_vec();
        out.push(Handler { py: true, types: vec![ty], name: Some(name), body, span: sp });
        out.extend(rest.into_iter().filter(|h| h.types.iter().any(|t| matches!(&t.kind, TK::Name(n, _) if n == "SystemExit"))));
        Some(out)
    }

    /// The expression for `requests.HTTPError` when `requests` is a Python object.
    fn python_class(&mut self, fx: &Fx, t: &TypeExpr) -> Option<Expr> {
        let TK::Name(n, a) = &t.kind else { return None };
        let mut parts = n.split('.');
        let root = parts.next()?;
        let ty = match fx.names.get(root) {
            Some(l) => fx.locals[*l as usize].ty,
            None => match self.lookup(fx.module, root) {
                Some(Sym::Global(g)) => self.globals[g as usize].ty,
                _ => return None,
            },
        };
        if !a.is_empty() || !self.is_py(ty) {
            return None;
        }
        Some(parts.fold(name_expr(root, t.span), |e, p| mk_expr(EK::Attr(Box::new(e), p.to_string()), t.span)))
    }

    fn with_stmt(&mut self, fx: &mut Fx, items: &[(Expr, Option<Expr>)], body: &[Stmt], sp: Span) -> Res<Vec<TS>> {
        let (e, target) = &items[0];
        if let EK::Call(f, args) = &e.kind {
            let own = |c: &Checker, k: u32| c.class_def(k).name == "suppress" && c.modules[c.classes[k as usize].module].name == "contextlib";
            if self.class_of(fx, f).is_some_and(|k| own(self, k)) {
                // with suppress(A, B): body
                let mut types = vec![];
                for a in args {
                    types.push(crate::parser::expr_to_type(&a.value).ok_or_else(|| Error::new(a.value.span, "expected an exception class"))?);
                }
                let inner = if items.len() > 1 { vec![Stmt { kind: SK::With(items[1..].to_vec(), body.to_vec()), span: sp }] } else { body.to_vec() };
                if types.is_empty() {
                    return self.block(fx, &inner);
                }
                let h = Handler { py: false, types, name: None, body: vec![Stmt { kind: SK::Pass, span: sp }], span: sp };
                let mut out = vec![];
                self.stmt(fx, &Stmt { kind: SK::Try { body: inner, handlers: vec![h], orelse: vec![], finally: vec![] }, span: sp }, &mut out)?;
                return Ok(out);
            }
        }
        let n = self.fresh("w");
        let me = name_expr(&n, e.span);
        let v = self.value(fx, e, None)?;
        if self.adt(v.ty).is_some() {
            for m in ["__enter__", "__exit__"] {
                if self.find_method(v.ty, m)?.is_none() {
                    return Err(Error::new(e.span, format!("{} cannot be used with 'with': it has no {m}", self.t.show(v.ty))));
                }
            }
        }
        let mut out = self.assign_local(fx, &n, None, v, sp)?;
        let enter = call_method(me.clone(), "__enter__", vec![]);
        match target {
            Some(t) => out.extend(self.assign(fx, t, &enter, sp)?),
            None => {
                let v = self.expr(fx, &enter, None)?;
                out.push(TS { k: SX::Expr(v), sp });
            }
        }
        let inner = if items.len() > 1 { vec![Stmt { kind: SK::With(items[1..].to_vec(), body.to_vec()), span: sp }] } else { body.to_vec() };
        // Python's three-argument form is accepted; the arguments are always None
        let extra = match self.adt(fx.locals[fx.names[&n] as usize].ty) {
            Some(_) => {
                let m = self.find_method(fx.locals[fx.names[&n] as usize].ty, "__exit__")?.expect("checked above");
                m.def.params.iter().skip(1).filter(|p| p.default.is_none() && !p.star).count()
            }
            None if self.is_py(fx.locals[fx.names[&n] as usize].ty) => 3,
            None => 0,
        };
        let wt = fx.locals[fx.names[&n] as usize].ty;
        let py = self.is_py(wt);
        let returns = match self.adt(wt) {
            Some(_) => {
                let m = self.find_method(wt, "__exit__")?.expect("checked above");
                match &m.def.ret {
                    Some(t) => !matches!(&t.kind, TK::Name(n, _) if n == "None"),
                    None => m.def.body.as_ref().is_some_and(|b| syntax::return_shape(b).0),
                }
            }
            None => py,
        };
        let none = || mk_expr(EK::None, sp);
        let stmt = |kind: SK| Stmt { kind, span: sp };
        let normal = call_method(me.clone(), "__exit__", (0..extra).map(|_| none()).collect());
        if extra < 3 && !returns {
            let t = self.try_stmt(fx, &inner, &[], &[], &[stmt(SK::Expr(normal))])?;
            out.push(TS { k: t, sp });
            return Ok(out);
        }
        // done = False
        // try:
        //     try: body
        //     except Exception as e:
        //         done = True
        //         if not w.__exit__(type(e), e, None): raise
        // finally:
        //     if not done: w.__exit__(None, None, None)
        let (done, exc) = (self.fresh("x"), self.fresh("e"));
        let flag = |v: bool| stmt(SK::Assign(vec![name_expr(&done, sp)], mk_expr(EK::Bool(v), sp)));
        let not = |e: Expr| mk_expr(EK::Not(Box::new(e)), sp);
        let call = |f: &str, a: Vec<Expr>| mk_expr(EK::Call(Box::new(name_expr(f, sp)), a.into_iter().map(|value| Arg { name: None, star: false, value }).collect()), sp);
        let on_error = |args: Vec<Expr>| {
            let c = call_method(me.clone(), "__exit__", args);
            let mut b = vec![flag(true)];
            if returns {
                b.push(stmt(SK::If(not(c), vec![stmt(SK::Raise(None))], vec![])));
            } else {
                b.push(stmt(SK::Expr(c)));
                b.push(stmt(SK::Raise(None)));
            }
            b
        };
        let e = || name_expr(&exc, sp);
        let args = match extra {
            0 => vec![],
            _ if py => vec![call("__py_error", vec![e(), mk_expr(EK::Int(0), sp)]), call("__py_error", vec![e(), mk_expr(EK::Int(1), sp)]), none()],
            _ => vec![call("!type", vec![e()]), e(), none()],
        };
        let ty = |n: &str| TypeExpr { kind: TK::Name(n.into(), vec![]), span: sp };
        let mut handlers = vec![Handler { py: false, types: vec![ty("Exception")], name: Some(exc.clone()), body: on_error(args), span: sp }];
        if extra == 0 || self.adt(wt).is_some() {
            // SystemExit, KeyboardInterrupt and asyncio.CancelledError; a method that declares an Exception does not get the object
            let any = self.adt(wt).is_some() && self.find_method(wt, "__exit__")?.is_some_and(|m| m.def.params.get(2).is_some_and(|p| p.ty.is_none()));
            let args = if extra == 0 { vec![] } else { vec![call("!type", vec![e()]), if any { e() } else { none() }, none()] };
            handlers.push(Handler { py: false, types: vec![ty("BaseException")], name: Some(exc.clone()), body: on_error(args), span: sp });
        }
        self.stmt(fx, &flag(false), &mut out)?;
        if py {
            fx.py_guard = Some((exc.clone(), done.clone()));
        }
        let guarded = stmt(SK::Try { body: inner, handlers, orelse: vec![], finally: vec![] });
        let last = stmt(SK::If(not(name_expr(&done, sp)), vec![stmt(SK::Expr(normal))], vec![]));
        let t = self.try_stmt(fx, &[guarded], &[], &[], &[last])?;
        out.push(TS { k: t, sp });
        Ok(out)
    }

    // ---------------------------------------------------------------- match

    fn match_stmt(&mut self, fx: &mut Fx, e: &Expr, cases: &[Case], sp: Span) -> Res<Vec<TS>> {
        // case A(s) | B(s): one case per alternative, each with its own variables
        let binds = |p: &Pat| {
            let mut hit = false;
            syntax::pat_names(p, &mut |_| hit = true);
            hit
        };
        if cases.iter().any(|c| matches!(&c.pat.kind, PK::Or(v) if v.iter().any(|p| binds(p) && !matches!(p.kind, PK::Name(_) | PK::Wild)))) {
            let mut all = vec![];
            for c in cases {
                match &c.pat.kind {
                    PK::Or(v) => all.extend(v.iter().map(|p| Case { pat: p.clone(), ..c.clone() })),
                    _ => all.push(c.clone()),
                }
            }
            return self.match_stmt(fx, e, &all, sp);
        }
        let v = self.value(fx, e, None)?;
        let mut out = vec![];
        self.t.settle(v.ty);
        if self.t.is_var(v.ty) {
            return Err(self.no_infer(v.ty, e.span, "the value to match"));
        }
        let subj = if matches!(v.k, TX::Local(l) if fx.locals[l as usize].name.starts_with('$')) {
            v
        } else {
            let l = self.temp(fx, v.ty, sp);
            let t = self.local(fx, l, sp);
            out.push(TS { k: SX::Set(t.clone(), v), sp });
            t
        };
        let settled = self.type_cases(fx, cases, subj.ty);
        let cases = &settled[..];
        let base = fx.flow.clone();
        let mut result: Option<Flow> = None;
        let mut arms = vec![];
        let mut seen: Vec<Pat> = vec![];
        let mut subject = subj.clone();
        for c in cases {
            if matches!(c.pat.kind, PK::Wild) && c.guard.is_none() && !seen.is_empty() && self.covered(&seen, subj.ty) {
                continue; // a careful `case _:` after cases that cover everything
            }
            if self.covered(&seen, subj.ty) {
                if seen.iter().any(names_type) {
                    continue; // int(), str() ...: the other cases are for values of other types
                }
                return Err(Error::new(c.pat.span, "this case can never match: earlier cases cover everything"));
            }
            fx.flow = base.clone();
            let mut binds = vec![];
            let names = fx.names.clone();
            fx.enter();
            let test = self.pattern(fx, &c.pat, &subject, &mut binds)?;
            let guard = match &c.guard {
                Some(g) => {
                    let (g, f) = self.cond(fx, g)?;
                    self.apply(fx, &f.yes, &f.yes_vars);
                    Some(g)
                }
                None => None,
            };
            if let (EK::Name(_), PK::Ctor { path, .. }) = (&e.kind, &c.pat.kind) {
                // class pattern narrows the subject variable
                if let Some(Sym::Class(k)) = self.lookup_dotted(fx.module, path) {
                    if self.class_def(k).kind == ClassKind::Class && self.class_def(k).tparams.is_empty() {
                        let ty = self.t.mk(TyK::Adt(k, vec![]));
                        if let Some(p) = self.path(fx, e) {
                            fx.flow.narrow.insert(p, ty);
                        }
                    }
                }
            }
            let mut body = vec![];
            for s in &c.body {
                self.stmt(fx, s, &mut body)?;
                if std::mem::take(&mut fx.static_dead) {
                    break;
                }
            }
            fx.leave();
            // a capture that hides a variable of another type ends with its case
            for (n, l) in names {
                if fx.names.get(&n) != Some(&l) {
                    fx.flow.assigned.remove(&Var::L(l));
                    fx.split.insert(n.clone());
                    fx.names.insert(n, l);
                }
            }
            let f = std::mem::take(&mut fx.flow);
            result = Some(match result {
                None => f,
                Some(r) => self.merge_flow(r, f),
            });
            if c.guard.is_none() {
                seen.push(c.pat.clone());
                // after `case None` the subject is known to have a value
                if let (PK::Lit(Expr { kind: EK::None, .. }), TyK::Opt(t)) = (&c.pat.kind, self.t.k(subject.ty).clone()) {
                    subject = te(TX::Unwrap(bx(subject), false), t, sp);
                }
            }
            arms.push(Arm { cond: test, binds, guard, body });
        }
        if self.covered(&seen, subj.ty) {
            fx.flow = result.unwrap_or(base);
            // The last case has all values that get there: an enum needs no test for its last variant.
            fn of_variants(e: &TE) -> bool {
                match &e.k {
                    TX::VariantIs(..) | TX::IsNone(_) | TX::Bool(_) => true,
                    TX::Not(a) => of_variants(a),
                    TX::And(a, b) | TX::Or(a, b) => of_variants(a) && of_variants(b),
                    _ => false,
                }
            }
            if let Some(a) = arms.last_mut().filter(|a| a.guard.is_none() && of_variants(&a.cond)) {
                a.cond = te(TX::Bool(true), BOOL, sp);
            }
        } else {
            if let Some(m) = self.missing(&seen, subj.ty) {
                return Err(Error::new(sp, format!("this match does not handle {m}")).hint("add the missing case, or 'case _:'"));
            }
            fx.flow = self.merge_flow(result.unwrap_or_else(|| base.clone()), base);
        }
        out.push(TS { k: SX::Arms(arms), sp });
        Ok(out)
    }

    /// `int()`, `str(x)`, `list()` ... as a pattern for values of type `ty`: Some(true) when every value fits, Some(false) when none does.
    /// None: it is no such pattern, or only None does not fit.
    fn type_pattern(&self, fx: &Fx, p: &Pat, ty: Ty) -> Option<bool> {
        match &p.kind {
            PK::Ctor { path, args, parens: true } if args.len() < 2 && args.iter().all(|a| a.0.is_none()) => {
                let known = match self.lookup_dotted(fx.module, path) {
                    None => matches!(path.as_str(), "int" | "float" | "bool" | "str" | "bytes" | "bytearray" | "list" | "dict" | "set" | "tuple" | "object"),
                    // an object pattern for numbers, texts and so on
                    Some(Sym::Class(_)) => return (self.adt(ty).is_none() && !matches!(self.t.k(ty), TyK::Opt(_) | TyK::Py | TyK::Var(_))).then_some(false),
                    _ => false,
                };
                if !known || fx.names.contains_key(path) || matches!(self.t.k(ty), TyK::Opt(_) | TyK::Py) || self.is_json(ty) {
                    return None;
                }
                Some(self.fits_name(path, ty))
            }
            PK::Or(v) => {
                let all: Vec<Option<bool>> = v.iter().map(|p| self.type_pattern(fx, p, ty)).collect();
                if all.contains(&Some(true)) { Some(true) } else { all.iter().all(|x| *x == Some(false)).then_some(false) }
            }
            // (int(), str(s)) never fits when one of its parts never does
            PK::Tuple(v) => match self.t.k(ty) {
                TyK::Tuple(ts) if ts.len() == v.len() => v.iter().zip(ts).any(|(p, t)| self.type_pattern(fx, p, *t) == Some(false)).then_some(false),
                _ => None,
            },
            PK::List(v, _) => match self.t.k(ty) {
                TyK::List(t) => v.iter().any(|p| self.type_pattern(fx, p, *t) == Some(false)).then_some(false),
                _ => None,
            },
            PK::As(p, _) => self.type_pattern(fx, p, ty).filter(|x| !x),
            _ => None,
        }
    }
    /// Is every value of type `ty` an `int`, a `list` ...?
    fn fits_name(&self, name: &str, ty: Ty) -> bool {
        match (name, self.t.k(ty)) {
            ("object", _) | ("int", TyK::Int(_) | TyK::Bool) | ("float", TyK::F64 | TyK::F32) | ("bool", TyK::Bool) | ("str", TyK::Str) | ("dict", TyK::Dict(..)) | ("set", TyK::Set(_)) | ("tuple", TyK::Tuple(_)) => true,
            ("int", TyK::Var(_)) => self.t.is_int_lit(ty),
            ("list", TyK::List(x)) => self.t.sh(*x) != U8,
            ("bytes" | "bytearray", TyK::List(x)) => self.t.sh(*x) == U8,
            ("tuple", _) => self.is_vartuple(ty).is_some(),
            _ => false,
        }
    }
    /// The cases without those whose type pattern never fits; one that always fits becomes `case _`, or `case x` for `case int(x)`.
    fn type_cases(&self, fx: &Fx, cases: &[Case], ty: Ty) -> Vec<Case> {
        let mut out = vec![];
        let by_type = cases.iter().any(|c| names_type(&c.pat));
        for c in cases {
            let mut c = c.clone();
            // case Dog(name=n) for a text, next to case str(): a function for values of any type
            let other = |c: &Self| matches!(&c.t.k(ty), TyK::Str | TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::Tuple(_)) || c.t.is_int_lit(ty);
            let object = matches!(&c.pat.kind, PK::Ctor { parens: true, .. }) && !names_type(&c.pat);
            if by_type && object && other(self) {
                continue;
            }
            match self.type_pattern(fx, &c.pat, ty) {
                Some(false) => continue,
                Some(true) => {
                    c.pat = match c.pat.kind {
                        PK::Ctor { mut args, .. } if args.len() == 1 => args.remove(0).1,
                        _ => Pat { kind: PK::Wild, span: c.pat.span },
                    };
                    if c.guard.is_none() && matches!(c.pat.kind, PK::Wild | PK::Name(_)) {
                        out.push(c);
                        break;
                    }
                }
                None => {}
            }
            out.push(c);
        }
        out
    }

    /// Whether these patterns (without guards) match every value of the type.
    fn covered(&mut self, pats: &[Pat], ty: Ty) -> bool {
        self.uncovered(pats, ty).is_none()
    }

    /// A readable example of a value that no pattern matches, for types where that can be decided.
    fn missing(&mut self, pats: &[Pat], ty: Ty) -> Option<String> {
        if !self.finite(ty) {
            return None;
        }
        self.uncovered(pats, ty)
    }

    /// Enums, bool, optionals and tuples of them must be matched completely.
    fn finite(&self, ty: Ty) -> bool {
        match self.t.k(ty) {
            TyK::Bool | TyK::Opt(_) => true,
            TyK::Adt(c, _) => self.class_def(*c).kind == ClassKind::Enum,
            TyK::Tuple(v) => !v.is_empty() && v.iter().any(|t| self.finite(*t)) && v.iter().all(|t| self.finite(*t)),
            _ => false,
        }
    }

    fn uncovered(&mut self, pats: &[Pat], ty: Ty) -> Option<String> {
        let mut rows = vec![];
        if let TyK::List(_) = self.t.k(self.t.sh(ty)) {
            // case []: ... case [first, *rest]: ... covers every length
            let wild = |ps: &[Pat]| ps.iter().all(|p| matches!(&p.kind, PK::Wild) || matches!(&p.kind, PK::Name(_)));
            let (mut exact, mut least) = (HashSet::new(), usize::MAX);
            for p in pats {
                match &p.kind {
                    PK::Wild | PK::Name(_) => return None,
                    PK::List(ps, None) if wild(ps) => {
                        exact.insert(ps.len());
                    }
                    PK::List(ps, Some(_)) if wild(ps) => least = least.min(ps.len()),
                    _ => {}
                }
            }
            if least != usize::MAX && (0..least).all(|n| exact.contains(&n)) {
                return None;
            }
        }
        if let (TyK::Adt(c, _), true) = (self.t.k(ty).clone(), pats.len() > 8) {
            if self.class_def(c).kind == ClassKind::Enum && pats.iter().all(|p| !matches!(p.kind, PK::Or(_) | PK::As(..) | PK::Tuple(_))) {
                let mut seen = vec![false; self.class_def(c).variants.len()];
                let mut simple = true;
                for p in pats {
                    for q in self.expand(p, ty) {
                        match q {
                            CPat::Any => return None,
                            CPat::Ctor(i, v) if v.iter().all(|x| matches!(x, CPat::Any)) => seen[i] = true,
                            _ => simple = false,
                        }
                    }
                }
                if seen.iter().all(|x| *x) {
                    return None;
                }
                if simple {
                    let v = &self.class_def(c).variants[seen.iter().position(|x| !*x).unwrap()];
                    return Some(if v.fields.is_empty() { v.name.clone() } else { format!("{}({})", v.name, vec!["_"; v.fields.len()].join(", ")) });
                }
            }
        }
        for p in pats {
            for q in self.expand(p, ty) {
                rows.push(vec![q]);
            }
        }
        self.gap(rows, &[ty], 0).map(|mut w| w.remove(0))
    }

    /// Normalises a pattern for a value of type `ty`; alternatives become several rows.
    fn expand(&mut self, p: &Pat, ty: Ty) -> Vec<CPat> {
        let k = self.t.k(ty).clone();
        let enum_def = |c: &Checker, n: &str| match &k {
            TyK::Adt(d, _) if c.class_def(*d).kind == ClassKind::Enum => c.class_def(*d).variants.iter().position(|v| v.name == n),
            _ => None,
        };
        let some = |v: Vec<CPat>| v.into_iter().map(|q| CPat::Ctor(1, vec![q])).collect::<Vec<_>>();
        match &p.kind {
            PK::Wild => vec![CPat::Any],
            // int(n) for a number: every value fits
            PK::Ctor { path, args, parens: true } if !matches!(k, TyK::Opt(_) | TyK::Adt(..)) && args.len() < 2 && self.fits_name(path, ty) => match args.first() {
                Some((_, q)) => self.expand(q, ty),
                None => vec![CPat::Any],
            },
            PK::Or(v) => v.iter().flat_map(|q| self.expand(q, ty)).collect(),
            PK::As(q, _) => self.expand(q, ty),
            PK::Lit(Expr { kind: EK::None, .. }) => vec![CPat::Ctor(0, vec![])],
            PK::Name(n) => {
                if let Some(i) = enum_def(self, n) {
                    return vec![CPat::Ctor(i, vec![])];
                }
                if let TyK::Opt(t) = k {
                    if let Some((c, _)) = self.adt(t) {
                        if self.class_def(c).variants.iter().any(|v| v.name == *n) {
                            return some(self.expand(p, t));
                        }
                    }
                }
                vec![CPat::Any]
            }
            _ if matches!(k, TyK::Opt(_)) => {
                let TyK::Opt(t) = k else { unreachable!() };
                some(self.expand(p, t))
            }
            PK::Lit(Expr { kind: EK::Bool(b), .. }) if k == TyK::Bool => vec![CPat::Ctor(*b as usize, vec![])],
            PK::Lit(_) => vec![CPat::Partial],
            PK::Tuple(ps) => match k {
                TyK::Tuple(ts) if ts.len() == ps.len() => self.combine(0, ps.iter().zip(ts).map(|(q, t)| (q.clone(), t)).collect()),
                _ => vec![CPat::Partial],
            },
            PK::List(ps, star) => if ps.is_empty() && star.is_some() { vec![CPat::Any] } else { vec![CPat::Partial] },
            PK::Ctor { path, args, .. } => {
                let last = path.rsplit('.').next().unwrap();
                let fields: Vec<(String, Ty)> = if let Some(i) = enum_def(self, last) {
                    let Ok(ci) = self.class_inst(ty) else { return vec![CPat::Partial] };
                    let fs = self.class_insts[ci].variants[i].1.clone();
                    let sub = fill(&fs, args);
                    return self.combine(i, sub);
                } else {
                    match &k {
                        TyK::Adt(d, _) if self.class_def(*d).kind != ClassKind::Trait && self.class_def(*d).name == last => {
                            let Ok(ci) = self.class_inst(ty) else { return vec![CPat::Partial] };
                            self.class_insts[ci].fields.iter().map(|f| (f.name.clone(), f.ty)).collect()
                        }
                        _ => return vec![CPat::Partial],
                    }
                };
                // a class pattern of the static type covers everything when its fields do
                let sub = fill(&fields, args);
                let all = sub.iter().all(|(q, t)| self.expand(q, *t).iter().any(|c| matches!(c, CPat::Any)));
                vec![if all { CPat::Any } else { CPat::Partial }]
            }
        }
    }

    /// One constructor row per combination of expanded sub-patterns.
    fn combine(&mut self, ctor: usize, parts: Vec<(Pat, Ty)>) -> Vec<CPat> {
        let mut rows: Vec<Vec<CPat>> = vec![vec![]];
        for (p, t) in parts {
            let alts = self.expand(&p, t);
            rows = rows.into_iter().flat_map(|r| alts.iter().map(move |a| r.iter().cloned().chain([a.clone()]).collect())).collect();
        }
        rows.into_iter().map(|r| CPat::Ctor(ctor, r)).collect()
    }

    /// Finds values (one text per column) that no row matches.
    fn gap(&mut self, rows: Vec<Vec<CPat>>, tys: &[Ty], depth: u32) -> Option<Vec<String>> {
        let Some((&ty, rest)) = tys.split_first() else {
            return if rows.is_empty() { Some(vec![]) } else { None };
        };
        if rows.is_empty() {
            return Some(tys.iter().map(|_| "_".to_string()).collect());
        }
        // constructors of the first column's type: (label, argument types)
        let ctors: Vec<(String, Vec<Ty>)> = match self.t.k(ty).clone() {
            TyK::Bool => vec![("False".into(), vec![]), ("True".into(), vec![])],
            TyK::Opt(t) => vec![("None".into(), vec![]), (String::new(), vec![t])],
            TyK::Tuple(v) => vec![("(".into(), v)],
            TyK::Adt(c, _) if self.class_def(c).kind == ClassKind::Enum => match self.class_inst(ty) {
                Ok(ci) => self.class_insts[ci].variants.iter().map(|v| (v.0.clone(), v.1.iter().map(|f| f.1).collect())).collect(),
                Err(_) => vec![],
            },
            _ => vec![],
        };
        let used = rows.iter().any(|r| matches!(r[0], CPat::Ctor(..)));
        if ctors.is_empty() || !used || depth > 60 {
            let rows = rows.into_iter().filter(|r| matches!(r[0], CPat::Any)).map(|r| r[1..].to_vec()).collect();
            let mut w = self.gap(rows, rest, depth + 1)?;
            w.insert(0, "_".into());
            return Some(w);
        }
        for (i, (label, args)) in ctors.into_iter().enumerate() {
            let sub: Vec<Vec<CPat>> = rows
                .iter()
                .filter_map(|r| {
                    let mut head = match &r[0] {
                        CPat::Any => vec![CPat::Any; args.len()],
                        CPat::Ctor(k, a) if *k == i => a.clone(),
                        _ => return None,
                    };
                    head.extend(r[1..].iter().cloned());
                    Some(head)
                })
                .collect();
            let cols: Vec<Ty> = args.iter().copied().chain(rest.iter().copied()).collect();
            if let Some(w) = self.gap(sub, &cols, depth + 1) {
                let (a, r) = w.split_at(args.len());
                let text = match label.as_str() {
                    "" => if a[0] == "_" { "every other value".to_string() } else { a[0].clone() },
                    "(" => format!("({})", a.join(", ")),
                    l if a.is_empty() => l.to_string(),
                    l => format!("{l}({})", a.join(", ")),
                };
                return Some([text].into_iter().chain(r.iter().cloned()).collect());
            }
        }
        None
    }

    /// Test for a pattern; captures become statements run after the test succeeds.
    fn pattern(&mut self, fx: &mut Fx, p: &Pat, v: &TE, binds: &mut Vec<TS>) -> Res<TE> {
        let sp = p.span;
        let yes = te(TX::Bool(true), BOOL, sp);
        let and = |a: TE, b: TE| match (&a.k, &b.k) {
            (TX::Bool(true), _) => b,
            (_, TX::Bool(true)) => a,
            _ => te(TX::And(bx(a), bx(b)), BOOL, sp),
        };
        // Patterns other than None and plain captures look inside an optional.
        if let TyK::Opt(t) = self.t.k(v.ty).clone() {
            match &p.kind {
                PK::Wild | PK::Name(_) if !matches!(&p.kind, PK::Name(n) if self.adt(t).is_some_and(|(c, _)| self.class_def(c).variants.iter().any(|x| x.name == *n))) => {}
                PK::Lit(Expr { kind: EK::None, .. }) => return Ok(te(TX::IsNone(bx(v.clone())), BOOL, sp)),
                PK::Or(_) | PK::As(..) => {}
                _ => {
                    let inner = te(TX::Unwrap(bx(v.clone()), false), t, sp);
                    let r = self.pattern(fx, p, &inner, binds)?;
                    let some = te(TX::Not(bx(te(TX::IsNone(bx(v.clone())), BOOL, sp))), BOOL, sp);
                    return Ok(and(some, r));
                }
            }
        }
        let enum_def = self.adt(v.ty).filter(|(c, _)| self.class_def(*c).kind == ClassKind::Enum).map(|(c, _)| (c, self.class_def(c).clone()));
        Ok(match &p.kind {
            PK::Wild => yes,
            PK::Name(n) => {
                if let Some((_, d)) = &enum_def {
                    if let Some(i) = d.variants.iter().position(|x| x.name == *n) {
                        if !d.variants[i].fields.is_empty() {
                            let args = d.variants[i].fields.iter().map(|_| "_").collect::<Vec<_>>().join(", ");
                            return Err(Error::new(sp, format!("variant '{n}' carries values")).hint(format!("write {n}({args})")));
                        }
                        return Ok(te(TX::VariantIs(bx(v.clone()), i as u32), BOOL, sp));
                    }
                    if n.starts_with(char::is_uppercase) {
                        let names: Vec<String> = d.variants.iter().map(|x| x.name.clone()).collect();
                        let e = Error::new(sp, format!("enum '{}' has no variant '{n}'", d.name));
                        return Err(match super::exprs::closest(n, &names) {
                            Some(c) => e.hint(format!("did you mean '{c}'?")),
                            None => e.hint("use a lower-case name to capture the value, or '_'"),
                        });
                    }
                }
                binds.extend(self.capture(fx, n, v.clone(), sp)?);
                yes
            }
            PK::As(q, n) => {
                let r = self.pattern(fx, q, v, binds)?;
                binds.extend(self.capture(fx, n, v.clone(), sp)?);
                r
            }
            PK::Lit(e) => {
                if matches!(e.kind, EK::None) {
                    return err(sp, format!("a value of type {} is never None", self.t.show(v.ty)));
                }
                let l = self.value(fx, e, Some(v.ty))?;
                self.compare(fx, CmpOp::Eq, v.clone(), l, sp)?
            }
            PK::Or(alts) => {
                let mut acc: Option<TE> = None;
                for a in alts {
                    let mut b = vec![];
                    let t = self.pattern(fx, a, v, &mut b)?;
                    if !b.is_empty() {
                        return Err(Error::new(a.span, "alternatives of a '|' pattern cannot capture names").hint("write separate cases"));
                    }
                    acc = Some(match acc {
                        None => t,
                        Some(x) => te(TX::Or(bx(x), bx(t)), BOOL, sp),
                    });
                }
                acc.unwrap()
            }
            PK::Tuple(ps) => {
                let TyK::Tuple(items) = self.t.k(v.ty).clone() else {
                    return err(sp, format!("a tuple pattern cannot match {}", self.t.show(v.ty)));
                };
                if items.len() != ps.len() {
                    return err(sp, format!("this pattern has {} element(s) but the value has {}", ps.len(), items.len()));
                }
                let mut acc = yes;
                for (i, (q, t)) in ps.iter().zip(items).enumerate() {
                    let x = te(TX::TupleGet(bx(v.clone()), i as u32), t, sp);
                    let r = self.pattern(fx, q, &x, binds)?;
                    acc = and(acc, r);
                }
                acc
            }
            PK::List(ps, star) => {
                let TyK::List(t) = *self.t.k(v.ty) else {
                    return err(sp, format!("a list pattern cannot match {}", self.t.show(v.ty)));
                };
                let int = |i: i64| te(TX::Int(i as i128), INT, sp);
                let len = te(TX::Op("len", vec![v.clone()]), INT, sp);
                let op = if star.is_some() { CmpOp::Ge } else { CmpOp::Eq };
                let mut acc = te(TX::Cmp(op, bx(len), bx(int(ps.len() as i64))), BOOL, sp);
                for (i, q) in ps.iter().enumerate() {
                    let ix = match star {
                        Some((s, _)) if i >= *s => i as i64 - ps.len() as i64,
                        _ => i as i64,
                    };
                    let x = te(TX::Index(bx(v.clone()), bx(int(ix))), t, sp);
                    let r = self.pattern(fx, q, &x, binds)?;
                    acc = and(acc, r);
                }
                if let Some((s, Some(n))) = star {
                    let back = (ps.len() - s) as i64;
                    let hi = if back == 0 { None } else { Some(bx(int(-back))) };
                    let rest = te(TX::Slice(bx(v.clone()), [Some(bx(int(*s as i64))), hi, None]), v.ty, sp);
                    binds.extend(self.capture(fx, n, rest, sp)?);
                }
                acc
            }
            // int() inside of another pattern
            PK::Ctor { args, .. } if enum_def.is_none() && self.type_pattern(fx, p, v.ty).is_some() => {
                let fits = self.type_pattern(fx, p, v.ty) == Some(true);
                match args.first() {
                    Some((_, q)) if fits => self.pattern(fx, q, v, binds)?,
                    _ => te(TX::Bool(fits), BOOL, sp),
                }
            }
            PK::Ctor { path, args, parens } => {
                let last = path.rsplit('.').next().unwrap();
                if let Some((_, d)) = &enum_def {
                    let prefix_ok = match path.rsplit_once('.') {
                        Some((pre, _)) => pre.rsplit('.').next() == Some(&d.name) || pre == "cls",
                        None => true,
                    };
                    let Some(i) = d.variants.iter().position(|x| x.name == last).filter(|_| prefix_ok) else {
                        let names: Vec<String> = d.variants.iter().map(|x| x.name.clone()).collect();
                        let e = Error::new(sp, format!("enum '{}' has no variant '{path}'", d.name));
                        return Err(match super::exprs::closest(last, &names) {
                            Some(c) => e.hint(format!("did you mean '{c}'?")),
                            None => e,
                        });
                    };
                    let ci = self.class_inst(v.ty)?;
                    let fields = self.class_insts[ci].variants[i].1.clone();
                    if *parens && !args.is_empty() && args.len() != fields.len() && args.iter().all(|a| a.0.is_none()) || !*parens && !fields.is_empty() {
                        return Err(Error::new(sp, format!("variant '{last}' has {} value(s) but the pattern has {}", fields.len(), args.len()))
                            .note("declared here", d.variants[i].span));
                    }
                    let mut acc = te(TX::VariantIs(bx(v.clone()), i as u32), BOOL, sp);
                    for (k, (n, q)) in args.iter().enumerate() {
                        let k = match n {
                            Some(n) => fields.iter().position(|f| f.0 == *n).ok_or_else(|| Error::new(q.span, format!("variant '{last}' has no field '{n}'")))?,
                            None => k,
                        };
                        let x = te(TX::VariantField(bx(v.clone()), i as u32, k as u32), fields[k].1, sp);
                        let r = self.pattern(fx, q, &x, binds)?;
                        acc = and(acc, r);
                    }
                    return Ok(acc);
                }
                if !*parens {
                    // dotted constant
                    let e = path.split('.').skip(1).fold(name_expr(path.split('.').next().unwrap(), sp), |b, n| mk_expr(EK::Attr(Box::new(b), n.to_string()), sp));
                    let l = self.value(fx, &e, Some(v.ty))?;
                    return self.compare(fx, CmpOp::Eq, v.clone(), l, sp);
                }
                let Some(Sym::Class(c)) = self.lookup_dotted(fx.module, path) else {
                    // int(x), str(x) patterns are not type tests in a static language
                    return Err(Error::new(sp, format!("'{path}' is not a class or variant")));
                };
                let d = self.class_def(c).clone();
                let ty = if self.adt(v.ty).is_some_and(|(x, _)| x == c) { v.ty } else {
                    if !d.tparams.is_empty() {
                        return err(sp, "generic class patterns are not supported");
                    }
                    self.t.mk(TyK::Adt(c, vec![]))
                };
                if self.adt(v.ty).is_none() || !(self.is_sub(ty, v.ty)? || self.is_sub(v.ty, ty)?) {
                    return err(sp, format!("a value of type {} is never a {}", self.t.show(v.ty), d.name));
                }
                let mut acc = self.is_instance(fx.module, v.clone(), ty, sp)?;
                let ci = self.class_inst(ty)?;
                let fields = self.class_insts[ci].fields.clone();
                let me = if self.t.sh(v.ty) == self.t.sh(ty) { v.clone() } else { te(TX::Cast(bx(v.clone()), false), ty, sp) };
                if args.len() > fields.len() {
                    return err(sp, format!("{} has only {} field(s)", d.name, fields.len()));
                }
                for (k, (n, q)) in args.iter().enumerate() {
                    let k = match n {
                        Some(n) => fields.iter().position(|f| f.name == *n).ok_or_else(|| Error::new(q.span, format!("{} has no field '{n}'", d.name)))?,
                        None => k,
                    };
                    let x = te(TX::Field(bx(me.clone()), k as u32, false), fields[k].ty, sp);
                    let r = self.pattern(fx, q, &x, binds)?;
                    acc = and(acc, r);
                }
                acc
            }
        })
    }

    fn capture(&mut self, fx: &mut Fx, n: &str, v: TE, sp: Span) -> Res<Vec<TS>> {
        // Captures are fresh variables of the case.
        if !self.is_global_scope(fx, n) {
            if let Some(&l) = fx.names.get(n) {
                if !self.t.can_unify(fx.locals[l as usize].ty, v.ty) {
                    fx.names.remove(n);
                }
            }
        } else if let Some(Sym::Global(g)) = self.modules[fx.module].names.get(n).cloned() {
            if !self.t.can_unify(self.globals[g as usize].ty, v.ty) && !self.globals[g as usize].used_in_fn {
                self.modules[fx.module].names.remove(n);
            }
        }
        self.assign_name(fx, n, None, v, sp)
    }
}

/// Normalised pattern for the completeness check.
#[derive(Clone, Debug)]
enum CPat {
    Any,
    /// Constructor number of the column's type, with sub-patterns.
    Ctor(usize, Vec<CPat>),
    /// Matches some values only (literals, list shapes, subclasses).
    Partial,
}

/// Sub-patterns in field order; fields the pattern does not mention match anything.
fn fill(fields: &[(String, Ty)], args: &[(Option<String>, Pat)]) -> Vec<(Pat, Ty)> {
    fields
        .iter()
        .enumerate()
        .map(|(i, (n, t))| {
            let p = args.iter().enumerate().find(|(k, (an, _))| an.as_ref().map(|a| a == n).unwrap_or(*k == i)).map(|x| x.1 .1.clone());
            (p.unwrap_or(Pat { kind: PK::Wild, span: Span::default() }), *t)
        })
        .collect()
}

/// Targets that are nothing but variables
fn only_names(t: &Expr) -> bool {
    match &t.kind {
        EK::Name(_) => true,
        EK::Star(x) | EK::Paren(x) => only_names(x),
        EK::Tuple(v) | EK::List(v) => v.iter().all(only_names),
        _ => false,
    }
}
/// A number, a text or a function: it does not matter when it is evaluated
/// Values that are there without anything that could fail
fn cannot_raise(e: &Expr) -> bool {
    match &e.kind {
        EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bytes(_) | EK::Bool(_) | EK::None => true,
        EK::List(v) | EK::Tuple(v) => v.iter().all(cannot_raise),
        EK::Dict(v) => v.is_empty(),
        EK::Paren(x) => cannot_raise(x),
        _ => false,
    }
}
fn is_simple(e: &Expr) -> bool {
    match &e.kind {
        EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bool(_) | EK::None | EK::Lambda(_) => true,
        EK::Un(_, x) | EK::Paren(x) => is_simple(x),
        _ => false,
    }
}

/// Free of calls and other effects: evaluating it twice, or in another order, changes nothing.
fn plain(e: &TE) -> bool {
    match &e.k {
        TX::Local(_) | TX::Global { .. } | TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bool(_) | TX::None | TX::SelfItem => true,
        TX::Num(a) | TX::Neg(a) | TX::Not(a) | TX::Inv(a) | TX::Field(a, ..) | TX::TupleGet(a, _) | TX::Unwrap(a, _) | TX::Cast(a, _) | TX::Some(a) => plain(a),
        TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::Index(a, b) | TX::And(a, b) | TX::Or(a, b) => plain(a) && plain(b),
        TX::Cond(a, b, c) => plain(a) && plain(b) && plain(c),
        TX::Op("len", v) => plain(&v[0]),
        _ => false,
    }
}

/// Free of calls, and it cannot raise either: nobody can notice whether it is evaluated at all.
pub fn sure(e: &TE) -> bool {
    match &e.k {
        TX::Local(_) | TX::Global { checked: false, .. } | TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bool(_) | TX::None | TX::SelfItem => true,
        TX::Num(a) | TX::Not(a) | TX::Field(a, ..) | TX::TupleGet(a, _) | TX::Unwrap(a, false) | TX::Cast(a, false) | TX::Some(a) => sure(a),
        TX::Tuple(v) => v.iter().all(sure),
        _ => false,
    }
}

/// A part of an element of an array of the module gpu is going to be changed: the wait for the card includes the loops that read the array.
pub fn touched(e: &mut TE) {
    match &mut e.k {
        TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) => touched(b),
        TX::Index(b, i) => match &mut i.k {
            TX::Op(n @ "gpu.look", _) => *n = "gpu.touch",
            _ => touched(b),
        },
        _ => {}
    }
}

/// Can be stored to without modifying a copy.
pub fn is_place(e: &TE) -> bool {
    match &e.k {
        TX::Local(_) | TX::Global { .. } | TX::Index(..) | TX::Op("local.checked", _) => true,
        TX::Field(..) => true,
        TX::Unwrap(x, _) | TX::Cast(x, _) | TX::TupleGet(x, _) => is_place(x), // a struct in a tuple lies there; the tuple itself stays as it is
        _ => false,
    }
}

pub fn has_call(e: &Expr) -> bool {
    let mut hit = matches!(e.kind, EK::Call(..));
    syntax::each_expr(e, &mut |x| hit |= has_call(x));
    hit
}

/// Is there `int()`, `str(x)` or the like in this pattern?
fn names_type(p: &Pat) -> bool {
    match &p.kind {
        PK::Ctor { path, args, .. } => matches!(path.as_str(), "int" | "float" | "bool" | "str" | "bytes" | "bytearray" | "list" | "dict" | "set" | "tuple" | "object") || args.iter().any(|a| names_type(&a.1)),
        PK::Or(v) | PK::Tuple(v) | PK::List(v, _) => v.iter().any(names_type),
        _ => false,
    }
}
