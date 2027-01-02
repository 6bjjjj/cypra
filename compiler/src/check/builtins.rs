//! Built-in functions and the methods of built-in types. Many are templates expanded at the call site,
//! which keeps them as fast as hand-written loops.
use super::calls::{ast_args, CallArg, AV};
use super::maybe::Use;
use super::*;

pub const NAMES: &[&str] = &[
    "print", "eprint", "input", "len", "range", "enumerate", "zip", "map", "filter", "reversed", "sorted", "sum", "min", "max", "any", "all",
    "abs", "round", "divmod", "pow", "ord", "chr", "hex", "bin", "oct", "repr", "ascii", "str", "int", "float", "bool", "list", "dict", "set", "tuple",
    "isinstance", "hash", "id", "next", "iter", "open", "exit", "quit", "type", "Channel", "f32", "f64", "i8", "i16", "i32", "i64", "u8", "u16", "u32",
    "u64", "bytes", "bytearray", "format", "callable", "$fmtint", "$fmtfloat", "$fmtchar", "$fmtarg", "__py_error", "$pyimport", "$slice", "__py_iter", "__py_next", "__memo", "__annotated", "__error", "__note", "__clone", "__gives_value", "__await", "__fields", "__data_eq", "__replace", "__asdict", "__astuple", "__iter_suspended", "__iter_throw", "__iter_finish", "static_error", "vars", "getattr", "setattr", "hasattr", "delattr", "issubclass",
    "__prefetch", "__itemsize", "__zero", "__gpu_list", "__gpu_glsl", "__gpu_fits", "__gpu_layout", "__json_read", "__json_part", "__json_new", "__json_put", "__quotient", "__unset_list", "__part", "__plain", "__data_hash", "__exit_code",
    "__send", "__below", "__same", "__none", "__raw", "__of_class", "__over", "__own_copies", "__deep_copy", "__own_order", "__optional", "__begin",
];

pub fn method_names(k: &TyK) -> &'static [&'static str] {
    match k {
        TyK::Str => &[
            "upper", "lower", "strip", "lstrip", "rstrip", "split", "splitlines", "join", "replace", "find", "rfind", "index", "count",
            "startswith", "endswith", "format", "isdigit", "isalpha", "isalnum", "isspace", "isupper", "islower", "title", "capitalize", "ljust", "rjust",
            "center", "zfill", "encode", "rindex", "removeprefix", "removesuffix", "partition", "rsplit", "swapcase", "expandtabs", "isidentifier", "isascii", "istitle", "isprintable", "isnumeric", "isdecimal", "casefold",
        ],
        TyK::List(_) => &["append", "extend", "insert", "pop", "remove", "clear", "index", "count", "sort", "reverse", "copy", "decode", "reserve"],
        TyK::Dict(..) => &["get", "keys", "values", "items", "pop", "popitem", "setdefault", "update", "clear", "copy"],
        TyK::Set(_) => &[
            "add", "remove", "discard", "pop", "clear", "copy", "union", "intersection", "difference", "symmetric_difference", "issubset",
            "issuperset", "isdisjoint", "update", "difference_update", "intersection_update", "symmetric_difference_update",
        ],
        TyK::File => &["read", "readline", "readlines", "write", "writelines", "close", "flush", "read_bytes", "write_bytes"],
        TyK::Task(_) => &["join", "done"],
        TyK::Chan(_) => &["send", "recv", "try_recv", "close"],
        TyK::Int(_) => &["bit_length", "bit_count"],
        TyK::F64 => &["is_integer"],
        TyK::Iter(_) => &["close", "throw"],
        _ => &[],
    }
}

/// Parameters of a method used as a value (`key=d.get`): the shortest useful form.
pub fn method_arity(k: &TyK, n: &str) -> usize {
    match (k, n) {
        (TyK::Dict(..), "pop" | "get") => 1,
        (TyK::Dict(..), "setdefault") | (TyK::List(_), "insert") => 2,
        (TyK::Str, "replace") => 2,
        (TyK::Str, "split" | "strip" | "lstrip" | "rstrip" | "encode") => 0,
        (TyK::Str, "join" | "find" | "rfind" | "index" | "count" | "startswith" | "endswith" | "ljust" | "rjust" | "center" | "zfill" | "removeprefix" | "removesuffix" | "partition" | "rsplit") => 1,
        (TyK::List(_), "append" | "extend" | "remove" | "index" | "count" | "reserve") => 1,
        (TyK::Dict(..), "update") => 1,
        (TyK::Set(_), "pop" | "clear" | "copy") => 0,
        (TyK::Set(_), _) => 1,
        (TyK::File, "write" | "writelines" | "write_bytes") | (TyK::Chan(_), "send") => 1,
        _ => 0,
    }
}

/// Is this a list that nobody else has? Only such a one may be changed, or go into a tuple, without a copy. The code of a template gives either a list that it has made
/// itself, as `[f(x) for x in xs]`, or one of others, as max(rows).
fn own_list(e: &TE) -> bool {
    fn own<'a>(e: &'a TE, around: &mut Vec<&'a [TS]>) -> bool {
        match &e.k {
            TX::List(_) | TX::Slice(..) | TX::Op("list.copy" | "list.zeroed" | "list.unset" | "dict.keys" | "dict.values" | "dict.items" | "str.split" | "str.splitlines" | "str.encode" | "par.slots" | "par.collect", _) => true,
            TX::Bin(BinOp::Add | BinOp::Mul, ..) => true,
            TX::Cond(_, a, b) => own(a, around) && own(b, around),
            TX::Block(b, r) => {
                around.push(b);
                let yes = match &r.k {
                    TX::Local(l) => made_here(*l, around),
                    _ => own(r, around),
                };
                around.pop();
                yes
            }
            _ => false,
        }
    }
    /// The variable gets nothing but new lists, and nobody takes the list out of it.
    fn made_here(l: LocalId, around: &mut Vec<&[TS]>) -> bool {
        let (mut sets, mut uses) = (vec![], 0i32);
        let is = |e: &TE| matches!(e.k, TX::Local(x) if x == l);
        for b in around.iter() {
            let (seen, set) = (std::cell::Cell::new(0), std::cell::RefCell::new(vec![]));
            crate::cgen::walk::deep(b, &mut |e| match &e.k {
                TX::Local(x) if *x == l => seen.set(seen.get() + 1),
                TX::Op(n, v) if (n.starts_with("list.") || n.starts_with("par.") || *n == "len") && v.first().is_some_and(is) => seen.set(seen.get() - 1),
                TX::Index(x, _) if is(x) => seen.set(seen.get() - 1),
                _ => {}
            }, &mut |s| match &s.k {
                SX::Set(p, v) if is(p) => {
                    seen.set(seen.get() - 1);
                    set.borrow_mut().push(v as *const TE);
                }
                SX::For(v, ..) => v.iter().flat_map(|s| &s.e).filter(|e| is(e)).for_each(|_| seen.set(seen.get() - 1)),
                _ => {}
            });
            uses += seen.get();
            sets.extend(set.into_inner());
        }
        // SAFETY: they point into `around`
        uses == 0 && !sets.is_empty() && sets.into_iter().all(|v| own(unsafe { &*v }, around))
    }
    own(e, &mut vec![])
}

pub fn arg0<'a>(args: &'a [Arg], n: &str, sp: Span) -> Res<&'a Expr> {
    match args {
        [a] if a.star => Err(Error::new(a.value.span, format!("{n}() does not accept '*' unpacking"))),
        [Arg { name: Some(k), value, .. }] => err(value.span, format!("{n}() has no parameter '{k}'")),
        [a] if a.name.is_none() && !a.star => Ok(&a.value),
        _ => err(sp, format!("{n}() takes exactly 1 argument ({} given)", args.len())),
    }
}

pub struct State {
    names: HashMap<String, LocalId>,
    flow: Flow,
    path: Vec<(u32, u32)>,
    open: Vec<(u32, u32)>,
    loops: usize,
    dead: bool,
}

impl Checker {
    /// `[f(x) for x in xs]` as `(f(x) for x in xs)`
    fn as_generator(&self, fx: &Fx, e: &Expr) -> Option<Expr> {
        let EK::Comp { kind: CompKind::List, parallel: false, .. } = &e.kind else { return None };
        let mut e = e.clone();
        if let EK::Comp { kind, elt, clauses, .. } = &mut e.kind {
            *kind = CompKind::Gen;
            self.no_part(fx, elt);
            clauses.iter_mut().skip(1).for_each(|c| self.no_part(fx, &mut c.iter));
            clauses.iter_mut().flat_map(|c| &mut c.ifs).for_each(|x| self.no_part(fx, x));
        }
        Some(e)
    }

    /// Parses `src` as Cypra, substitutes `subs`, renames `_x` names to fresh hidden ones and checks the result.
    /// The last line must be an expression: the value of the template.
    pub fn template(&mut self, fx: &mut Fx, src: &str, subs: &[(&str, Expr)], want: Option<Ty>, sp: Span) -> Res<TE> {
        let mut stmts = crate::parser::parse_file(0, src).unwrap_or_else(|e| panic!("bad template: {} in\n{src}", e.msg));
        let map: HashMap<String, Expr> = subs.iter().map(|(n, e)| (n.to_string(), e.clone())).collect();
        self.counter += 1;
        let id = self.counter;
        syntax::rewrite_stmts(&mut stmts, &map, &mut |n| format!("$t{id}{n}"), sp);
        let Some(Stmt { kind: SK::Expr(last), .. }) = stmts.pop() else { panic!("template without a value") };
        if stmts.is_empty() {
            return self.expr(fx, &last, want);
        }
        let names = fx.names.clone();
        let mut out = vec![];
        for s in &stmts {
            self.stmt(fx, s, &mut out)?;
        }
        fx.static_dead = false;
        let r = self.expr(fx, &last, want)?;
        fx.leave_names(names);
        let ty = r.ty;
        Ok(te(TX::Block(out, bx(r)), ty, sp))
    }

    /// The state of a function, to check an expression again in another way
    pub fn state(&self, fx: &Fx) -> State {
        State { names: fx.names.clone(), flow: fx.flow.clone(), path: fx.path.clone(), open: fx.open.clone(), loops: fx.loops.len(), dead: fx.static_dead }
    }
    pub fn back_to(&self, fx: &mut Fx, p: State) {
        (fx.names, fx.flow, fx.path, fx.open, fx.static_dead) = (p.names, p.flow, p.path, p.open, p.dead);
        fx.loops.truncate(p.loops);
    }

    /// Values in the order in which Python evaluates them, before the call that gets them: what a later one may change goes into a variable first.
    pub fn in_turn(&mut self, fx: &mut Fx, v: Vec<TE>, pre: &mut Vec<TS>) -> Res<Vec<TE>> {
        v.into_iter().map(|x| if self.settled(fx, &x) || matches!(self.t.sh(x.ty), NEVER | UNIT) { Ok(x) } else { self.before(fx, x, pre) }).collect()
    }
    /// Can nobody notice when this argument is evaluated? Functions of the library have no effects.
    fn calm(&self, fx: &Fx, e: &Expr) -> bool {
        match &e.kind {
            EK::Lambda(_) => true,
            EK::Name(n) => match fx.names.get(n) {
                Some(l) => matches!(fx.locals[*l as usize].store, Store::Plain | Store::Env(_)),
                None => !matches!(self.lookup(fx.module, n), Some(Sym::Global(_))),
            },
            EK::Attr(b, _) => self.module_of(fx, b).is_some_and(|m| self.modules[m].is_std), // math.inf
            EK::List(v) | EK::Tuple(v) => v.iter().all(|x| self.calm(fx, x)),
            EK::Call(f, a) => {
                let known = match &f.kind {
                    EK::Name(n) if !fx.names.contains_key(n) => self.lookup(fx.module, n),
                    EK::Attr(b, n) => self.module_of(fx, b).and_then(|m| self.lookup_member(m, n)),
                    _ => None,
                };
                let library = match known {
                    Some(Sym::Func(f)) => !self.in_program(f.span.file),
                    Some(Sym::Class(c)) => self.modules[self.classes[c as usize].module].is_std,
                    _ => false,
                };
                library && a.iter().all(|x| self.calm(fx, &x.value))
            }
            _ => copies::is_literal(e),
        }
    }
    fn in_program(&self, file: u32) -> bool {
        self.modules.iter().any(|m| m.file == file && !m.is_std)
    }

    /// Stores a value in a hidden variable and returns a name for it.
    pub fn bind(&mut self, fx: &mut Fx, v: TE, pre: &mut Vec<TS>) -> Res<Expr> {
        let n = self.fresh("b");
        let sp = v.sp;
        pre.extend(self.assign_local(fx, &n, None, v, sp)?);
        Ok(name_expr(&n, sp))
    }

    pub fn lazy(&self, e: &Expr) -> bool {
        matches!(&e.kind, EK::Comp { kind: CompKind::Gen, .. })
            || matches!(&e.kind, EK::Call(f, _) if matches!(&f.kind, EK::Name(n) if matches!(plain_name(n), "range" | "enumerate" | "zip" | "reversed" | "map" | "filter")))
            || matches!(&e.kind, EK::Call(f, a) if a.is_empty() && matches!(&f.kind, EK::Attr(_, m) if matches!(m.as_str(), "values" | "keys" | "items")))
    }

    /// Takes keyword arguments out of the list.
    pub fn kwargs<'a>(&self, args: &'a [Arg], names: &[&str], f: &str) -> Res<(Vec<&'a Expr>, HashMap<String, &'a Expr>)> {
        let mut pos = vec![];
        let mut kw = HashMap::new();
        for a in args {
            if a.star {
                return Err(Error::new(a.value.span, format!("{f}() does not accept '*' unpacking")).hint("pass the list itself"));
            }
            match &a.name {
                Some(n) if names.contains(&n.as_str()) => {
                    kw.insert(n.clone(), &a.value);
                }
                Some(n) => return err(a.value.span, format!("{f}() has no parameter '{n}'")),
                None => pos.push(&a.value),
            }
        }
        Ok((pos, kw))
    }

    /// int(b"12") and float(b"1.5"): the bytes as a text
    fn bytes_text(&mut self, fx: &mut Fx, v: TE, sp: Span) -> Res<TE> {
        if matches!(self.t.k(v.ty), TyK::List(t) if self.t.sh(*t) == U8) { self.any_method(fx, v, "decode", &[], None, sp) } else { Ok(v) }
    }

    pub fn builtin_call(&mut self, fx: &mut Fx, n: &str, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        let op = |o: &'static str, a: Vec<TE>, t: Ty| te(TX::Op(o, a), t, sp);
        let count = |k: usize| -> Res<()> {
            if args.len() == k { Ok(()) } else { err(sp, format!("{n}() takes {k} argument(s) but {} given", args.len())) }
        };
        if let ("$fmtint" | "$fmtfloat" | "$fmtchar" | "$fmtarg", [a]) = (n, args) {
            return self.format_value(fx, n, &a.value, sp);
        }
        if super::typed::NAMES.contains(&n) {
            return self.json_builtin(fx, n, args, sp);
        }
        if super::special::NAMES.contains(&n) {
            return self.hidden_builtin(fx, n, args, sp);
        }
        if matches!(n, "__fields" | "__data_eq" | "__data_hash") {
            return self.data_builtin(fx, n, args, sp);
        }
        if n.starts_with('$') || n.starts_with("__py") {
            return self.py_builtin(fx, n, args, sp);
        }
        if let Some(a) = args.iter().find(|a| a.name.as_deref() == Some("**")) {
            return err(a.value.span, format!("{n}() does not accept '**' arguments"));
        }
        Ok(match n {
            "print" | "eprint" if args.iter().any(|a| a.star || a.name.as_deref() == Some("file")) => {
                // print(*xs): all arguments in the order of the call, then their texts
                let mut src = "_l = [\"\"]\n_l.clear()\n".to_string();
                let mut subs: Vec<(String, Expr)> = vec![];
                let mut named: Vec<(&str, Expr)> = vec![];
                let mut pre = vec![];
                let names = fx.names.clone();
                let alone = args.iter().filter(|a| a.name.is_none()).count() == 1 && args.iter().all(|a| a.star || copies::is_literal(&a.value));
                for (i, a) in args.iter().enumerate() {
                    let v = match a.name.as_deref() {
                        Some("sep" | "end" | "file") if matches!(a.value.kind, EK::None) => continue,
                        Some(k @ ("sep" | "end" | "file" | "flush")) => {
                            let v = if copies::is_literal(&a.value) { a.value.clone() } else {
                                let v = self.value(fx, &a.value, if matches!(k, "sep" | "end") { Some(STR) } else { None })?;
                                self.bind(fx, v, &mut pre)?
                            };
                            named.push((k, v));
                            continue;
                        }
                        Some(k) => return err(a.value.span, format!("print() has no parameter '{k}'")),
                        None if a.star => self.shown_later(fx, &a.value, alone, args[i + 1..].iter().any(|x| super::stmts::has_call(&x.value)), &mut pre)?,
                        None => self.once(fx, &a.value, true, &mut pre)?,
                    };
                    src += &if a.star { format!("for _x in a{i}: _l.append(str(_x))\n") } else { format!("_l.append(str(a{i}))\n") };
                    subs.push((format!("a{i}"), v));
                }
                let mut take = |k: &str| named.iter().position(|x| x.0 == k).map(|i| named.remove(i).1);
                let (sep, end, file, flush) = (take("sep"), take("end"), take("file"), take("flush"));
                subs.push(("sep".into(), sep.unwrap_or(mk_expr(EK::Str(" ".into()), sp))));
                let mut subs: Vec<(&str, Expr)> = subs.iter().map(|(n, e)| (n.as_str(), e.clone())).collect();
                if let Some(f) = &file {
                    let t = self.value(fx, f, None)?.ty;
                    if self.adt(t).is_some_and(|(c, _)| !self.modules[self.classes[c as usize].module].is_std) {
                        // an object of the program sees every part as a write() of its own, as in Python
                        src += "_first = True\nfor _x in _l:\n    if not _first: file.write(sep)\n    file.write(_x)\n    _first = False\nfile.write(end)\n";
                        subs.extend([("file", f.clone()), ("end", end.unwrap_or(mk_expr(EK::Str("\n".into()), sp)))]);
                        if let Some(x) = flush {
                            src += "if flush: file.flush()\n";
                            subs.push(("flush", x));
                        }
                        let r = self.template(fx, &(src + "0"), &subs, None, sp)?;
                        pre.push(TS { k: SX::Expr(r), sp });
                        fx.leave_names(names);
                        return Ok(self.wrap_pre(pre, te(TX::None, UNIT, sp)));
                    }
                }
                let text = self.template(fx, &(src + "sep.join(_l)"), &subs, None, sp)?;
                let text = self.bind(fx, text, &mut pre)?;
                if let Some(f) = file {
                    // print(..., file=f): f.write(text + end)
                    let line = mk_expr(EK::Bin(BinOp::Add, Box::new(text), Box::new(end.unwrap_or(mk_expr(EK::Str("\n".into()), sp)))), sp);
                    self.stmt(fx, &Stmt { kind: SK::Expr(super::exprs::call_method(f.clone(), "write", vec![line])), span: sp }, &mut pre)?;
                    if let Some(x) = flush {
                        let now = Stmt { kind: SK::Expr(super::exprs::call_method(f, "flush", vec![])), span: sp };
                        self.stmt(fx, &Stmt { kind: SK::If(x, vec![now], vec![]), span: sp }, &mut pre)?;
                    }
                    fx.leave_names(names);
                    return Ok(self.wrap_pre(pre, te(TX::None, UNIT, sp)));
                }
                let mut rest = vec![Arg { name: None, star: false, value: text }];
                rest.extend([("end", end), ("flush", flush)].into_iter().filter_map(|(k, v)| Some(Arg { name: Some(k.into()), star: false, value: v? })));
                let r = self.builtin_call(fx, n, &rest, want, sp)?;
                fx.leave_names(names);
                self.wrap_pre(pre, r)
            }
            "print" | "eprint" => {
                let mut items = vec![];
                let mut flush = None;
                let (mut sep, mut end) = (te(TX::Str(" ".into()), STR, sp), te(TX::Str("\n".into()), STR, sp));
                let (mut pre, mut turned) = (vec![], false);
                for a in args {
                    if matches!(a.name.as_deref(), Some("sep" | "end" | "flush")) && !turned && !copies::is_literal(&a.value) {
                        // sep=f(): behind the other arguments, and once
                        items = self.in_turn(fx, items, &mut pre)?;
                        turned = true;
                    }
                    match a.name.as_deref() {
                        Some("sep" | "end") if matches!(a.value.kind, EK::None) => {}
                        Some(k @ ("sep" | "end")) => {
                            let v = self.value(fx, &a.value, Some(STR))?;
                            let v = self.coerce(fx, v, STR, &format!("'{k}'"))?;
                            let v = self.in_turn(fx, vec![v], &mut pre)?.pop().unwrap();
                            if k == "sep" { sep = v } else { end = v }
                        }
                        Some("flush") => {
                            let v = self.cond(fx, &a.value)?.0;
                            flush = self.in_turn(fx, vec![v], &mut pre)?.pop();
                        }
                        Some(k) => return err(a.value.span, format!("print() has no parameter '{k}'")),
                        None if a.star => return Err(Error::new(a.value.span, "print() does not accept '*' unpacking").hint("use \" \".join(str(x) for x in xs)")),
                        None => {
                            let logic = self.logic_text(fx, &a.value, "!str")?;
                            let v = match &a.value.kind {
                                _ if logic.is_some() => logic.unwrap(),
                                EK::Cond(..) => self.value(fx, &super::exprs::text_of(&a.value, "!str"), None)?,
                                _ => self.value(fx, &a.value, None)?,
                            };
                            self.need(Need::Show, v.ty, a.value.span);
                            items.push(v);
                        }
                    }
                }
                let mut a = vec![sep, end];
                a.extend(items);
                let shown = op(if n == "print" { "print" } else { "eprint" }, a, UNIT);
                let shown = match flush {
                    // standard error is not buffered
                    Some(f) if n == "print" && !matches!(f.k, TX::Bool(false)) => {
                        let now = TS { k: SX::Expr(op("flush", vec![], UNIT)), sp };
                        let after = if matches!(f.k, TX::Bool(true)) { now } else { TS { k: SX::If(f, vec![now], vec![]), sp } };
                        te(TX::Block(vec![TS { k: SX::Expr(shown), sp }, after], bx(te(TX::None, UNIT, sp))), UNIT, sp)
                    }
                    _ => shown,
                };
                if pre.is_empty() { shown } else {
                    pre.push(TS { k: SX::Expr(shown), sp });
                    te(TX::Block(pre, bx(te(TX::None, UNIT, sp))), UNIT, sp)
                }
            }
            "input" => {
                let p = match args {
                    [] => te(TX::None, self.t.opt(STR), sp),
                    [a] => {
                        let t = self.t.opt(STR);
                        let v = self.value(fx, &a.value, Some(STR))?;
                        self.coerce(fx, v, t, "the prompt")?
                    }
                    _ => return err(sp, "input() takes at most 1 argument"),
                };
                op("input", vec![p], STR)
            }
            "len" if matches!(args, [Arg { name: None, star: false, value: Expr { kind: EK::Comp { kind: CompKind::List, clauses, parallel: false, .. }, .. } }] if clauses.iter().any(|c| !c.ifs.is_empty())) => {
                // len([x for x in xs if f(x)]) counts, without a list
                let Some(Expr { kind: EK::Comp { kind, elt, val, clauses, parallel }, span }) = self.as_generator(fx, &args[0].value) else { unreachable!() };
                let one = mk_expr(EK::Index(Box::new(mk_expr(EK::Tuple(vec![*elt, mk_expr(EK::Int(1), sp)]), sp)), Box::new(mk_expr(EK::Int(1), sp))), sp);
                let all = Expr { kind: EK::Comp { kind, elt: Box::new(one), val, clauses, parallel }, span };
                self.template(fx, "_n = 0\nfor _x in it: _n += _x\n_n", &[("it", all)], None, sp)?
            }
            "len" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                let v = self.taken(fx, v, Use::Text("object of type 'NoneType' has no len()".into()));
                let v = match self.item_class(v.ty).and_then(|c| self.members(c, sp)) {
                    Some(l) => l,
                    None => self.as_tuple(fx, v)?,
                };
                match self.t.k(v.ty).clone() {
                    TyK::Str | TyK::List(_) | TyK::Dict(..) | TyK::Set(_) => op("len", vec![v], INT),
                    TyK::Chan(_) => op("chan.len", vec![v], INT), // how many messages are waiting
                    TyK::Tuple(t) => {
                        let n = te(TX::Int(t.len() as i128), INT, sp);
                        self.known_of(v, n)
                    }
                    TyK::Py => self.py_op("py.len", vec![v], INT, sp),
                    TyK::Adt(..) if self.find_method(v.ty, "__len__")?.is_some() => {
                        let r = self.method_call(fx, v, "__len__", &[], None, sp)?;
                        self.coerce(fx, r, INT, "the result of __len__")?
                    }
                    _ if self.no_length(fx, v.ty) => {
                        let text = format!("object of type '{}' has no len()", self.python_name(v.ty));
                        self.raises(fx, vec![v], "TypeError", text, sp)?
                    }
                    _ => return Err(self.not_supported(&v, "have a length")),
                }
            }
            "zip" if args.iter().any(|a| a.star) => {
                let [Arg { star: true, value, .. }] = args else {
                    return Err(Error::new(sp, "zip() accepts one '*' argument or a fixed number of sequences"));
                };
                let mut pre = vec![];
                let names = fx.names.clone();
                let v = self.list_of(fx, value, sp)?;
                let t = self.element_of(&v)?;
                let it = self.bind(fx, v, &mut pre)?;
                // a list of tuples becomes the tuple of its columns, a list of lists the list of its columns
                let src = match self.t.k(t) {
                    TyK::Tuple(ts) => format!("({},)", (0..ts.len()).map(|i| format!("tuple([_x[{i}] for _x in it])")).collect::<Vec<_>>().join(", ")),
                    // rows that are numbers: an exception as soon as there is one
                    _ if self.no_length(fx, t) => {
                        let who = self.python_name(t);
                        format!("if it: raise TypeError(\"'{who}' object is not iterable\")\n[tuple([_r for _r in it if True]) for _i in range(0)]")
                    }
                    _ => "[tuple([_r[_i] for _r in it if True]) for _i in range(min([len(_r) for _r in it], default=0))]".to_string(),
                };
                let r = self.template(fx, &src, &[("it", it)], None, sp)?;
                fx.leave_names(names);
                self.wrap_pre(pre, r)
            }
            "range" | "enumerate" | "zip" | "reversed" if !{
                let n_ok = match n {
                    "range" => (1..=3).contains(&args.len()),
                    "enumerate" => (1..=2).contains(&args.len()),
                    "zip" => !args.is_empty(),
                    _ => args.len() == 1,
                };
                n_ok && args.iter().enumerate().all(|(i, a)| !a.star && (a.name.is_none() || (n == "enumerate" && i == 1 && a.name.as_deref() == Some("start"))))
            } => {
                if let Some(a) = args.iter().find(|a| a.star) {
                    return Err(Error::new(a.value.span, format!("{n}() does not accept '*' unpacking")).hint("pass the values one by one"));
                }
                if let Some(a) = args.iter().find(|a| a.name.is_some()) {
                    return err(a.value.span, format!("{n}() has no parameter '{}'", a.name.as_deref().unwrap()));
                }
                let takes = match n {
                    "range" => "1 to 3 arguments",
                    "enumerate" => "an iterable and an optional start",
                    "zip" => "at least 1 iterable",
                    _ => "1 argument",
                };
                return err(sp, format!("{n}() takes {takes}, but {} given", args.len()));
            }
            // as a value: an iterator, which runs when somebody asks for an element
            "enumerate" | "zip" | "reversed" | "map" | "filter" if !want.is_some_and(|w| matches!(self.t.k(w), TyK::List(_))) => {
                if matches!(n, "map" | "filter") {
                    let (pos, _) = self.kwargs(args, &[], n)?;
                    if pos.len() < 2 || (n == "filter" && pos.len() != 2) {
                        return err(sp, format!("{n}() takes a function and an iterable"));
                    }
                }
                let call = mk_expr(EK::Call(Box::new(name_expr(&format!("!{n}"), sp)), args.to_vec()), sp);
                let names = fx.names.clone();
                let (pre, gen) = match self.lazy_call(fx, &call)? {
                    Some(x) => x,
                    None => {
                        let x = name_expr(&self.fresh("m"), sp);
                        (vec![], mk_expr(EK::Comp { kind: CompKind::Gen, elt: Box::new(x.clone()), val: None, clauses: vec![CompFor { target: x, iter: call, ifs: vec![] }], parallel: false }, sp))
                    }
                };
                self.iterator = true;
                let r = self.value(fx, &gen, want);
                self.iterator = false;
                let r = r?;
                fx.leave_names(names);
                self.wrap_pre(pre, r)
            }
            "range" | "enumerate" | "zip" => {
                let call = mk_expr(EK::Call(Box::new(name_expr(n, sp)), args.to_vec()), sp);
                self.template(fx, "[_x for _x in it]", &[("it", call)], want, sp)?
            }
            "reversed" => {
                let call = mk_expr(EK::Call(Box::new(name_expr(n, sp)), args.to_vec()), sp);
                self.template(fx, "[_x for _x in it]", &[("it", call)], want, sp)?
            }
            "map" | "filter" => {
                let (pos, _) = self.kwargs(args, &[], n)?;
                if pos.len() < 2 || (n == "filter" && pos.len() != 2) {
                    return err(sp, format!("{n}() takes a function and an iterable"));
                }
                let mut pre = vec![];
                let names = fx.names.clone();
                let f = self.function_arg(fx, pos[0], &mut pre)?;
                let r = match (n, pos.len()) {
                    ("map", 2) => self.template(fx, "[f(_x) for _x in it]", &[("f", f), ("it", pos[1].clone())], None, sp)?,
                    ("map", 3) => self.template(fx, "[f(_x, _y) for _x, _y in zip(it, jt)]", &[("f", f), ("it", pos[1].clone()), ("jt", pos[2].clone())], None, sp)?,
                    ("filter", _) if matches!(pos[0].kind, EK::None) => self.template(fx, "[_x for _x in it if _x]", &[("it", pos[1].clone())], None, sp)?,
                    ("filter", _) => self.template(fx, "[_x for _x in it if f(_x)]", &[("f", f), ("it", pos[1].clone())], None, sp)?,
                    _ => return err(sp, "map() supports one or two iterables"),
                };
                fx.leave_names(names);
                self.wrap_pre(pre, r)
            }
            "sorted" => {
                let (pos, kw) = self.kwargs(args, &["key", "reverse"], n)?;
                let [it] = pos[..] else { return err(sp, "sorted() takes one iterable, plus key= and reverse=") };
                let l = self.list_of(fx, it, sp)?;
                let mut pre = vec![];
                let names = fx.names.clone();
                let l = self.bind(fx, l, &mut pre)?;
                let _ = kw;
                let a: Vec<Arg> = args.iter().filter(|a| a.name.is_some()).cloned().collect(); // in the order of the call
                let lv = self.expr(fx, &l, None)?;
                let s = self.builtin_method(fx, lv, "sort", &a, None, sp)?;
                pre.push(TS { k: SX::Expr(s), sp });
                let r = self.expr(fx, &l, None)?;
                fx.leave_names(names);
                self.wrap_pre(pre, r)
            }
            "sum" => {
                let (pos, kw) = self.kwargs(args, &["start"], n)?;
                let start = pos.get(1).copied().or(kw.get("start").copied()).cloned();
                let Some(it) = pos.first() else { return err(sp, "sum() takes an iterable") };
                if let Some(s) = start.as_ref().filter(|s| super::stmts::has_call(it) && !self.calm(fx, s)) {
                    // the iterable first, then the start, and then its elements
                    let (mut pre, names) = (vec![], fx.names.clone());
                    let it = self.source_now(fx, it, &mut pre)?;
                    let s = self.value(fx, s, None)?;
                    let s = self.bind(fx, s, &mut pre)?;
                    let r = self.builtin_call(fx, n, &[it, s].map(|value| Arg { name: None, star: false, value }), want, sp)?;
                    fx.leave_names(names);
                    return Ok(self.wrap_pre(pre, r));
                }
                // sum([f(x) for x in xs]) needs no list
                let one_by_one = self.as_generator(fx, it);
                let it = &one_by_one.as_ref().unwrap_or(it);
                let zero = match (&start, want) {
                    (Some(s), _) => s.clone(),
                    _ => mk_expr(EK::Int(0), sp),
                };
                // floats: Neumaier's compensated sum (as Python 3.12), with Knuth's branch-free error term
                // (adding 0.0 would make -0.0 positive)
                let src = format!("_a = start\n_c = 0.0\nfor _x in it:\n    if isinstance(_x, float):\n        _t = _a + _x\n        _b = _t - _a\n        _c = _c + ((_a - (_t - _b)) + (_x - _b))\n        _a = _t\n    else: _a = _a + _x\nif isinstance(_a, float):\n    if _c != 0.0 and _c - _c == 0.0: _a = _a + _c\n_a");
                let before = self.state(fx);
                let r = self.template(fx, &src, &[("start", zero), ("it", (*it).clone())], None, sp);
                if start.is_none() && r.as_ref().is_err_and(|e| e.msg.starts_with("expected int for '$t") && e.msg.contains("_a' but got ")) {
                    self.back_to(fx, before);
                    return self.sum_objects(fx, it, sp);
                }
                r.map_err(|e| if e.msg.ends_with("'+': int and str") { Error::new(sp, "sum() adds numbers, not strings").hint("use \"\".join(xs)") } else { e })?
            }
            "any" | "all" => {
                let it = arg0(args, n, sp)?.clone();
                if matches!(&it.kind, EK::List(v) | EK::Tuple(v) if v.is_empty()) {
                    return Ok(te(TX::Bool(n == "all"), BOOL, sp));
                }
                let src = if n == "any" {
                    "_r = False\nfor _x in it:\n    if _x:\n        _r = True\n        break\n_r"
                } else {
                    "_r = True\nfor _x in it:\n    if not _x:\n        _r = False\n        break\n_r"
                };
                self.template(fx, src, &[("it", it)], None, sp)?
            }
            "min" | "max" => self.min_max(fx, n, args, sp)?,
            "abs" => {
                let v = self.value(fx, arg0(args, n, sp)?, want)?;
                let v = self.taken(fx, v, Use::Text("bad operand type for abs(): 'NoneType'".into()));
                if self.adt(v.ty).is_some() {
                    return self.method_call(fx, v, "__abs__", &[], None, sp);
                }
                if self.is_py(v.ty) {
                    return self.py_function(fx, "abs", vec![v], sp);
                }
                let v = self.bool_to_int(v);
                if !self.t.is_num(v.ty) {
                    return Err(self.not_supported(&v, "be used with abs()"));
                }
                let ty = v.ty;
                op("abs", vec![v], ty)
            }
            "round" => {
                let (pos, kw) = self.kwargs(args, &["ndigits"], n)?;
                let Some(x) = pos.first() else { return err(sp, "round() takes a number") };
                if pos.len() + kw.len() > 2 {
                    return err(sp, format!("round() takes at most 2 arguments but {} given", pos.len() + kw.len()));
                }
                let v = self.value(fx, x, None)?;
                let v = self.taken(fx, v, Use::Text("type NoneType doesn't define __round__ method".into()));
                let v = self.bool_to_int(v);
                if self.adt(v.ty).is_some() {
                    let a: Vec<Arg> = args[1..].iter().map(|a| Arg { name: None, ..a.clone() }).collect();
                    return self.method_call(fx, v, "__round__", &a, None, sp);
                }
                if self.is_py(v.ty) {
                    let mut a = vec![v];
                    if let Some(d) = pos.get(1).copied().or(kw.get("ndigits").copied()) {
                        a.push(self.value(fx, d, Some(INT))?);
                    }
                    return self.py_function(fx, "round", a, sp);
                }
                if !self.t.is_num(v.ty) {
                    return Err(self.not_supported(&v, "be rounded"));
                }
                match pos.get(1).copied().or(kw.get("ndigits").copied()) {
                    Some(d) if self.t.is_int(v.ty) => {
                        let v = self.coerce(fx, v, INT, "round()")?;
                        let d = self.value(fx, d, Some(INT))?;
                        let Some(Sym::Func(f)) = self.modules[self.prelude].names.get("_round_int").cloned() else { panic!("prelude lacks _round_int") };
                        self.call_def(fx, &f, self.prelude, None, calls::te_args(vec![v, d]), None, sp)?
                    }
                    None if self.t.is_int(v.ty) => v,
                    None => {
                        let v = self.coerce(fx, v, FLOAT, "round()")?;
                        op("round", vec![v], INT)
                    }
                    Some(d) => {
                        let v = self.coerce(fx, v, FLOAT, "round()")?;
                        let d = self.value(fx, d, Some(INT))?;
                        let d = self.coerce(fx, d, INT, "the number of digits")?;
                        op("round.n", vec![v, d], FLOAT)
                    }
                }
            }
            "divmod" => {
                count(2)?;
                let (a, b) = (self.value(fx, &args[0].value, None)?, self.value(fx, &args[1].value, None)?);
                // the same as (a // b, a % b), but CPython's exception has another text for floats
                let floats = self.t.is_num(a.ty) && self.t.is_num(b.ty) && (self.t.is_float(a.ty) || self.t.is_float(b.ty));
                let test = if floats { "if _b == 0: raise ZeroDivisionError(\"float divmod()\")\n" } else { "" };
                let mut pre = vec![];
                let (a, b) = (self.bind(fx, a, &mut pre)?, self.bind(fx, b, &mut pre)?);
                let r = self.template(fx, &format!("_a = x\n_b = y\n{test}(_a // _b, _a % _b)"), &[("x", a), ("y", b)], None, sp)?;
                self.wrap_pre(pre, r)
            }
            "pow" => {
                if args.len() == 3 {
                    let first = self.value(fx, &args[0].value, None)?;
                    if self.adt(first.ty).is_some() {
                        return self.method_call(fx, first, "__pow__", &args[1..], None, sp);
                    }
                    let mut a = vec![];
                    for x in args {
                        let v = self.value(fx, &x.value, Some(INT))?;
                        a.push(self.coerce(fx, v, INT, "pow()")?);
                    }
                    return Ok(op("powmod", a, INT));
                }
                count(2)?;
                let l = self.value(fx, &args[0].value, None)?;
                let r = self.value(fx, &args[1].value, None)?;
                self.binary(fx, BinOp::Pow, l, r, sp)?
            }
            "ord" => {
                let v = self.value(fx, arg0(args, n, sp)?, Some(STR))?;
                let v = self.coerce(fx, v, STR, "ord()")?;
                op("ord", vec![v], INT)
            }
            "chr" | "hex" | "bin" | "oct" => {
                let v = self.value(fx, arg0(args, n, sp)?, Some(INT))?;
                let v = self.coerce(fx, v, INT, &format!("{n}()"))?;
                let o = match n {
                    "chr" => "chr",
                    "hex" => "hex",
                    "bin" => "bin",
                    _ => "oct",
                };
                op(o, vec![v], STR)
            }
            // for generators of the library that prepare something at the call
            "__begin" => return err(sp, "__begin() is a statement of generators of the standard library"),
            "ascii" => self.template(fx, "f(repr(x))", &[("f", name_expr("!_ascii", sp)), ("x", arg0(args, n, sp)?.clone())], None, sp)?,
            "repr" | "str" => {
                // str(b, "utf-8", "replace") is b.decode("utf-8", "replace")
                if n == "str" && (args.len() > 1 || args.iter().any(|a| a.name.is_some())) && args.len() <= 3 && args[0].name.is_none() && !args.iter().any(|a| a.star) {
                    let mut e = super::exprs::call_method(args[0].value.clone(), "decode", vec![]);
                    if let EK::Call(_, rest) = &mut e.kind {
                        rest.extend(args[1..].iter().cloned());
                    }
                    return self.expr(fx, &e, want);
                }
                if args.is_empty() && n == "str" {
                    return Ok(te(TX::Str(String::new()), STR, sp));
                }
                let x = arg0(args, n, sp)?;
                if matches!(x.kind, EK::Cond(..)) {
                    return self.expr(fx, &super::exprs::text_of(x, if n == "str" { "!str" } else { "!repr" }), want);
                }
                if let Some(v) = self.logic_text(fx, x, if n == "str" { "!str" } else { "!repr" })? {
                    return Ok(v);
                }
                let v = self.value(fx, x, None)?;
                if n == "str" {
                    match self.t.k(v.ty) {
                        TyK::Str => return Ok(v),
                        TyK::CStr => return Ok(op("str.cstr", vec![v], STR)),
                        _ => {}
                    }
                }
                self.need(Need::Show, v.ty, sp);
                op(if n == "repr" { "repr" } else { "str" }, vec![v], STR)
            }
            "bool" => {
                if args.is_empty() {
                    return Ok(te(TX::Bool(false), BOOL, sp));
                }
                self.cond(fx, arg0(args, n, sp)?)?.0
            }
            "int" | "i8" | "i16" | "i32" | "i64" | "u8" | "u16" | "u32" | "u64" => {
                let k = *IntK::ALL.iter().find(|k| k.name() == n).unwrap_or(&IntK::I64);
                let ty = self.t.mk(TyK::Int(k));
                if args.is_empty() {
                    return Ok(te(TX::Int(0), ty, sp));
                }
                let (pos, kw) = self.kwargs(args, &["base"], n)?;
                if pos.len() + kw.len() > 2 {
                    return err(sp, format!("{n}() takes at most 2 arguments but {} given", pos.len() + kw.len()));
                }
                let v = self.value(fx, pos.first().ok_or_else(|| Error::new(sp, format!("{n}() needs a value")))?, None)?;
                let v = self.taken(fx, v, Use::Text("int() argument must be a string, a bytes-like object or a real number, not 'NoneType'".into()));
                let v = self.bytes_text(fx, v, sp)?;
                let base = pos.get(1).copied().or(kw.get("base").copied());
                if let (TX::Int(_), true) = (&v.k, self.t.is_int_lit(v.ty)) {
                    self.t.unify(v.ty, ty);
                    return Ok(v);
                }
                match self.t.k(v.ty).clone() {
                    TyK::Py => {
                        let r = self.py_op("py.int", vec![v], INT, sp);
                        if ty == INT { r } else { te(TX::Num(bx(r)), ty, sp) }
                    }
                    TyK::Str => {
                        let b = match base {
                            Some(b) => {
                                let b = self.value(fx, b, Some(INT))?;
                                self.coerce(fx, b, INT, "the base")?
                            }
                            None => te(TX::Int(10), INT, sp),
                        };
                        let r = op("int.parse", vec![v, b], INT);
                        if ty == INT { r } else { te(TX::Num(bx(r)), ty, sp) }
                    }
                    TyK::Int(_) | TyK::Bool | TyK::F64 | TyK::F32 => {
                        if self.t.sh(v.ty) == ty { v } else { te(TX::Num(bx(v)), ty, sp) }
                    }
                    TyK::Var(_) if self.t.is_int_lit(v.ty) => {
                        self.t.settle(v.ty);
                        if ty == INT { v } else { te(TX::Num(bx(v)), ty, sp) }
                    }
                    TyK::Adt(..) if self.find_method(v.ty, "__int__")?.is_some() => {
                        let r = self.method_call(fx, v, "__int__", &[], None, sp)?;
                        self.coerce(fx, r, ty, "__int__")?
                    }
                    _ => return Err(self.not_supported(&v, "be converted to an integer")),
                }
            }
            "float" | "f64" | "f32" => {
                let ty = if n == "f32" { F32 } else { FLOAT };
                // f64(0) in a loop on the graphics card is no plain number like 0.0, which takes the type of what it meets: somebody has written down that it has 64 bits
                let given = ty == FLOAT && self.gpu_loop(fx);
                if args.is_empty() {
                    let v = te(TX::Float(0.0), ty, sp);
                    return Ok(if given { te(TX::Num(bx(v)), ty, sp) } else { v });
                }
                let v = self.value(fx, arg0(args, n, sp)?, Some(ty))?;
                let v = self.taken(fx, v, Use::Text("float() argument must be a string or a real number, not 'NoneType'".into()));
                let v = self.bytes_text(fx, v, sp)?;
                match self.t.k(v.ty).clone() {
                    TyK::Py => {
                        let r = self.py_op("py.float", vec![v], FLOAT, sp);
                        if ty == FLOAT { r } else { te(TX::Num(bx(r)), ty, sp) }
                    }
                    TyK::Str => {
                        let r = op("float.parse", vec![v], FLOAT);
                        if ty == FLOAT { r } else { te(TX::Num(bx(r)), ty, sp) }
                    }
                    TyK::Var(_) if self.t.is_int_lit(v.ty) => {
                        if !classes::is_const(&v) {
                            self.t.settle(v.ty);
                        }
                        te(TX::Num(bx(v)), ty, sp)
                    }
                    TyK::Int(_) | TyK::Bool | TyK::F64 | TyK::F32 => if self.t.sh(v.ty) == ty && !(given && classes::is_const(&v)) { v } else { te(TX::Num(bx(v)), ty, sp) },
                    TyK::Adt(..) if self.find_method(v.ty, "__float__")?.is_some() => {
                        let r = self.method_call(fx, v, "__float__", &[], None, sp)?;
                        self.coerce(fx, r, ty, "__float__")?
                    }
                    _ => return Err(self.not_supported(&v, "be converted to float")),
                }
            }
            "list" | "bytes" | "bytearray" => {
                if args.is_empty() && n != "list" {
                    let ty = self.t.list(U8);
                    return Ok(te(TX::List(vec![]), ty, sp));
                }
                if args.is_empty() {
                    let e = mk_expr(EK::List(vec![]), sp);
                    return self.expr(fx, &e, want);
                }
                let it = arg0(args, n, sp)?;
                if n != "list" {
                    let v = self.value(fx, it, None)?;
                    let ty = self.t.list(U8);
                    if self.t.is_int(v.ty) {
                        let v = self.coerce(fx, v, INT, "bytes()")?;
                        return Ok(op("list.zeroed", vec![v], ty));
                    }
                    let mut pre = vec![];
                    // numbers that may be no bytes raise ValueError, as in Python; u8(x) would raise OverflowError
                    let ints = matches!(self.t.k(v.ty), TyK::List(x) | TyK::Set(x) | TyK::Iter(x) if self.t.is_int(*x) && self.t.sh(*x) != U8);
                    let b = self.bind(fx, v, &mut pre)?;
                    let f = name_expr(if n == "bytes" { "!_byte_of_bytes" } else { "!_byte" }, sp);
                    let r = if ints { self.template(fx, "[f(int(_x)) for _x in it]", &[("it", b), ("f", f)], None, sp)? } else { self.template(fx, "[u8(_x) for _x in it]", &[("it", b)], None, sp)? };
                    return Ok(self.wrap_pre(pre, r));
                }
                let l = self.list_of(fx, it, sp)?;
                match want {
                    Some(w) => match self.convert(Some(fx), l, w)? {
                        Ok(l) | Err(l) => l,
                    },
                    None => l,
                }
            }
            "tuple" => {
                if args.is_empty() {
                    let ty = self.t.mk(TyK::Tuple(vec![]));
                    return Ok(te(TX::Tuple(vec![]), ty, sp));
                }
                let it = arg0(args, n, sp)?;
                if let EK::List(v) | EK::Tuple(v) = &it.kind {
                    if !v.iter().any(|x| matches!(x.kind, EK::Star(_))) {
                        return self.expr(fx, &mk_expr(EK::Tuple(v.clone()), it.span), want);
                    }
                }
                let l = if self.lazy(it) { self.list_of(fx, it, sp)? } else {
                    let v = self.value(fx, it, None)?;
                    let v = self.as_tuple(fx, v)?;
                    if matches!(self.t.k(v.ty), TyK::Tuple(_)) || self.is_vartuple(v.ty).is_some() {
                        return Ok(v);
                    }
                    if matches!(self.t.k(v.ty), TyK::List(_)) {
                        let ty = v.ty;
                        if own_list(&v) { v } else { op("list.copy", vec![v], ty) }
                    } else {
                        self.to_list(fx, v, sp)?
                    }
                };
                self.new_vartuple(l)?
            }
            "set" => {
                if args.is_empty() {
                    let ty = match want {
                        Some(w) if matches!(self.t.k(w), TyK::Set(_)) => w,
                        _ => {
                            let v = self.t.var(sp, "element of this empty set");
                            self.t.mk(TyK::Set(v))
                        }
                    };
                    let TyK::Set(t) = *self.t.k(ty) else { unreachable!() };
                    self.need(Need::Hash, t, sp);
                    return Ok(te(TX::Set(vec![]), ty, sp));
                }
                let it = arg0(args, n, sp)?.clone();
                if !self.lazy(&it) {
                    let v = self.value(fx, &it, None)?;
                    if let Some(v) = self.byte_values(fx, v, "{int(_x) for _x in it}", sp)? {
                        return Ok(v);
                    }
                }
                self.template(fx, "{_x for _x in it}", &[("it", it)], None, sp)?
            }
            "dict" => {
                if args.is_empty() || matches!(args, [Arg { name: None, star: false, value: Expr { kind: EK::List(v) | EK::Tuple(v), .. } }] if v.is_empty()) {
                    let e = mk_expr(EK::Dict(vec![]), sp);
                    return self.expr(fx, &e, want);
                }
                if args.iter().all(|a| a.name.is_some()) {
                    let items = args.iter().map(|a| (mk_expr(EK::Str(a.name.clone().unwrap()), sp), a.value.clone())).collect();
                    return self.expr(fx, &mk_expr(EK::Dict(items), sp), want);
                }
                let it = arg0(args, n, sp)?;
                if !self.lazy(it) {
                    let v = self.value(fx, it, None)?;
                    if matches!(self.t.k(v.ty), TyK::Dict(..)) {
                        let ty = v.ty;
                        return Ok(op("dict.copy", vec![v], ty));
                    }
                    let items = self.adt(v.ty).is_some() && self.find_method(v.ty, "items")?.is_some();
                    let mut pre = vec![];
                    let b = self.bind(fx, v, &mut pre)?;
                    let src = if items { "{_k: _v for _k, _v in it.items()}" } else { "{_k: _v for _k, _v in it}" };
                    let r = self.template(fx, src, &[("it", b)], None, sp)?;
                    return Ok(self.wrap_pre(pre, r));
                }
                self.template(fx, "{_k: _v for _k, _v in it}", &[("it", it.clone())], None, sp)?
            }
            "isinstance" => {
                count(2)?;
                let e = mk_expr(EK::Call(Box::new(name_expr("!isinstance", sp)), args.to_vec()), sp);
                self.cond(fx, &e)?.0
            }
            "callable" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                let (opt, core) = match *self.t.k(v.ty) {
                    TyK::Opt(t) => (true, t),
                    _ => (false, v.ty),
                };
                if self.only_below(core, "__call__") {
                    let name = "$has __call__";
                    return if !opt { self.send(fx, v, name, vec![], sp) } else {
                        self.with_temp(fx, v, |c, fx, v| {
                            let some = te(TX::Not(bx(te(TX::IsNone(bx(v.clone())), BOOL, sp))), BOOL, sp);
                            let r = c.send(fx, te(TX::Unwrap(bx(v), false), core, sp), name, vec![], sp)?;
                            Ok(te(TX::And(bx(some), bx(r)), BOOL, sp))
                        })
                    };
                }
                let yes = matches!(self.t.k(core), TyK::Fn(..) | TyK::Item(_)) || (self.adt(core).is_some() && self.find_method(core, "__call__")?.is_some());
                if !yes { self.ask_attribute(v.ty, "__call__", sp); }
                if yes && opt { te(TX::Not(bx(te(TX::IsNone(bx(v)), BOOL, sp))), BOOL, sp) } else { self.known_of(v, te(TX::Bool(yes), BOOL, sp)) }
            }
            "format" => {
                let (v, spec) = match args {
                    [v] => (v, vec![]),
                    [v, s] => (v, match &s.value.kind {
                        EK::Str(t) => vec![FPart::Lit(t.clone())],
                        _ => vec![FPart::Expr { e: s.value.clone(), conv: 0, spec: vec![] }],
                    }),
                    _ => return err(sp, "format() takes a value and a format spec"),
                };
                let part = FPart::Expr { e: v.value.clone(), conv: 0, spec };
                self.expr(fx, &mk_expr(EK::FStr(vec![part]), sp), None)?
            }
            "hash" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                if self.t.sh(v.ty) == NEVER {
                    return Ok(v);
                }
                if let Some(name) = self.hidden_dunder(v.ty, "__hash__")? {
                    let r = self.send(fx, v, &name, vec![], sp)?;
                    return self.coerce(fx, r, INT, "the result of __hash__");
                }
                if self.adt(v.ty).is_some() && self.find_method(v.ty, "__hash__")?.is_some() {
                    let r = self.method_call(fx, v, "__hash__", &[], None, sp)?;
                    return self.coerce(fx, r, INT, "the result of __hash__");
                }
                self.need(Need::Hash, v.ty, sp);
                op("hash", vec![v], INT)
            }
            "id" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                if !matches!(self.t.k(v.ty), TyK::Str | TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::Adt(..)) || self.kind_of(v.ty) == Some(ClassKind::Struct) {
                    return Err(self.not_supported(&v, "be used with id(): it is not an object"));
                }
                op("id", vec![v], INT)
            }
            "iter" => {
                let it = arg0(args, n, sp)?;
                let v = self.value(fx, it, None)?;
                if matches!(self.t.k(v.ty), TyK::Iter(_) | TyK::File) {
                    return Ok(v); // a file is its own iterator
                }
                // an object gives its own iterator, which has not run yet
                let v = if self.adt(v.ty).is_some() && !self.is_named(v.ty) && self.is_vartuple(v.ty).is_none() && self.find_method(v.ty, "__iter__")?.is_some() {
                    let r = self.method_call(fx, v, "__iter__", &[], None, sp)?;
                    if matches!(self.t.k(r.ty), TyK::Iter(_)) { return Ok(r); }
                    if self.adt(r.ty).is_some() && self.find_method(r.ty, "__next__")?.is_some() { return self.drive(fx, r); }
                    r
                } else { v };
                // (a list of them would not notice that the dict changes)
                let (v, view) = match v.k {
                    TX::Op("dict.keys", mut d) => (d.remove(0), None),
                    TX::Op("dict.values", mut d) => (d.remove(0), Some("_iter_values")),
                    TX::Op("dict.items", mut d) => (d.remove(0), Some("_iter_items")),
                    _ => (v, None),
                };
                let maker = match self.t.k(v.ty) { _ if view.is_some() => view.unwrap(), TyK::Dict(..) => "_iter_dict", TyK::Set(_) => "_iter_set", _ => "_iter" };
                let v = if maker != "_iter" || matches!(self.t.k(v.ty), TyK::List(_)) { v } else { self.to_list(fx, v, sp)? };
                let Some(Sym::Func(f)) = self.modules[self.prelude].names.get(maker).cloned() else { panic!("prelude lacks {maker}") };
                self.call_def(fx, &f, self.prelude, None, calls::te_args(vec![v]), None, sp)?
            }
            "next" => {
                if args.is_empty() || args.len() > 2 {
                    return err(sp, "next() takes an iterator and an optional default");
                }
                if let EK::Comp { kind: CompKind::Gen, .. } = args[0].value.kind {
                    let mut it = args[0].value.clone();
                    let (mut pre, names) = (vec![], fx.names.clone());
                    let mut d = args.get(1).map(|d| d.value.clone());
                    if let Some(x) = d.as_mut().filter(|x| !self.calm(fx, x)) {
                        // the default is evaluated before the generator runs
                        it = self.source_now(fx, &it, &mut pre)?;
                        let v = self.value(fx, x, None)?;
                        *x = self.bind(fx, v, &mut pre)?;
                    }
                    let mut subs = vec![("it", it)];
                    let none = matches!(&d, Some(d) if matches!(d.kind, EK::None));
                    let src = match d {
                        Some(d) if matches!(d.kind, EK::None) => "_r = None\nfor _x in it:\n    _r = _x\n    break\n_r",
                        Some(d) => {
                            subs.push(("d", d));
                            "_d = d\n_r = None\nfor _x in it:\n    _r = _x\n    break\nif _r is not None: _d = _r\n_d"
                        }
                        None => "_r = None\nfor _x in it:\n    _r = _x\n    break\nif _r is None: raise StopIteration(\"next() found nothing\")\n_r",
                    };
                    // an element that may be None is no sign that there was none
                    let flagged = match subs.len() {
                        _ if none => src,
                        1 => "_n = True\nfor _x in it:\n    _r = _x\n    _n = False\n    break\nif _n: raise StopIteration(\"next() found nothing\")\n_r",
                        _ => "_d = d\nfor _x in it:\n    _d = _x\n    break\n_d",
                    };
                    let r = self.none_counts(fx, src, flagged, &["_x"], &subs, sp)?;
                    fx.leave_names(names);
                    return Ok(self.wrap_pre(pre, r));
                }
                let v = self.value(fx, &args[0].value, None)?;
                if self.adt(v.ty).is_some() {
                    if let Some(d) = args.get(1) {
                        let d = self.value(fx, &d.value, None)?;
                        let Some(Sym::Func(f)) = self.modules[self.prelude].names.get("_next_or").cloned() else { panic!("prelude lacks _next_or") };
                        return self.call_def(fx, &f, self.prelude, None, calls::te_args(vec![v, d]), None, sp);
                    }
                    return self.method_call(fx, v, "__next__", &[], None, sp);
                }
                if self.t.sh(v.ty) == FILE {
                    // the next line of a file
                    let Some(Sym::Func(f)) = self.modules[self.prelude].names.get("_next_line").cloned() else { panic!("prelude lacks _next_line") };
                    return self.call_def(fx, &f, self.prelude, None, calls::te_args(vec![v]), None, sp);
                }
                let TyK::Iter(t) = *self.t.k(v.ty) else {
                    return Err(Error::new(sp, format!("next() needs an iterator, not {}", self.t.show(v.ty))).hint("wrap it: it = iter(xs)"));
                };
                match args.get(1) {
                    None => op("next", vec![v], t),
                    Some(d) if matches!(self.t.k(t), TyK::Opt(_)) && !matches!(d.value.kind, EK::None) => {
                        // an element that is None is not the end
                        let (mut pre, names) = (vec![], fx.names.clone());
                        let it = self.bind(fx, v, &mut pre)?;
                        let d = self.value(fx, &d.value, Some(t))?;
                        let d = self.bind(fx, d, &mut pre)?;
                        let r = self.template(fx, "_d = d\nfor _x in it:\n    _d = _x\n    break\n_d", &[("d", d), ("it", it)], None, sp)?;
                        fx.leave_names(names);
                        self.wrap_pre(pre, r)
                    }
                    Some(d) => {
                        let o = self.t.opt(t);
                        let d = self.value(fx, &d.value, Some(t))?;
                        if self.wider_number(t, d.ty)? {
                            return self.or_wider(fx, "next.opt", vec![v], o, d, sp);
                        }
                        if !classes::is_const(&d) && !matches!(d.k, TX::None | TX::Str(_) | TX::Bool(_)) {
                            // the default is evaluated before the iterator moves
                            let mut pre = vec![];
                            let v = self.bind(fx, v, &mut pre)?;
                            let d = self.coerce(fx, d, t, "the default")?;
                            let d = self.bind(fx, d, &mut pre)?;
                            let (v, d) = (self.value(fx, &v, None)?, self.value(fx, &d, None)?);
                            let r = op("next.opt", vec![v], o);
                            return Ok(self.wrap_pre(pre, te(TX::Coalesce(bx(r), bx(d)), t, sp)));
                        }
                        let r = op("next.opt", vec![v], o);
                        match self.convert(Some(fx), d, t)? {
                            Ok(d) => te(TX::Coalesce(bx(r), bx(d)), t, sp),
                            Err(d) if matches!(d.k, TX::None) => r,
                            Err(d) => return Err(self.mismatch(&d, t, "the default")),
                        }
                    }
                }
            }
            "open" => {
                let (pos, kw) = self.kwargs(args, &["mode", "buffering", "encoding", "errors", "newline"], n)?;
                let Some(p) = pos.first() else { return err(sp, "open() needs a path") };
                let p = self.value(fx, p, Some(STR))?;
                let p = self.coerce(fx, p, STR, "the path")?;
                let arg = |i: usize, n: &str| pos.get(i).or(kw.get(n)).copied().filter(|e| !matches!(e.kind, EK::None));
                let m = match arg(1, "mode") {
                    Some(m) => {
                        let m = self.value(fx, m, Some(STR))?;
                        self.coerce(fx, m, STR, "the mode")?
                    }
                    None => te(TX::Str("r".into()), STR, sp),
                };
                let binary = matches!(&m.k, TX::Str(s) if s.contains('b'));
                let (encoding, errors, newline) = (arg(3, "encoding"), arg(4, "errors"), arg(5, "newline"));
                if !binary {
                    if let Some(Expr { kind: EK::Str(e), .. }) = encoding {
                        let e = e.to_lowercase().replace('_', "-");
                        if !matches!(e.as_str(), "utf-8" | "utf8" | "u8" | "cp65001") {
                            // another encoding: an object that converts everything
                            let none = |e: Option<&Expr>, d: &str| e.cloned().unwrap_or(mk_expr(EK::Str(d.into()), sp));
                            let how = self.expr(fx, &none(errors, "strict"), Some(STR))?;
                            let ends = match newline {
                                Some(e) => {
                                    let v = self.value(fx, e, Some(STR))?;
                                    if matches!(self.t.k(v.ty), TyK::Opt(_)) { self.method_or_default(fx, v, "none", sp)? } else { self.coerce(fx, v, STR, "an option of open()")? }
                                }
                                None => te(TX::Str("none".into()), STR, sp),
                            };
                            let name = te(TX::Str(e), STR, sp);
                            let Some(Sym::Func(d)) = self.modules[self.prelude].names.get("_open_encoded").cloned() else { panic!("prelude lacks _open_encoded") };
                            return self.call_def(fx, &d, self.prelude, None, calls::te_args(vec![p, m, name, how, ends]), None, sp);
                        }
                    }
                }
                let how = if encoding.or(errors).or(newline).is_none() { te(TX::Int(2), INT, sp) } else {
                    let Some(Sym::Func(d)) = self.modules[self.prelude].names.get("_open_how").cloned() else { panic!("prelude lacks _open_how") };
                    let mut a = vec![];
                    for (e, d) in [(encoding, "utf-8"), (errors, "strict"), (newline, "none")] {
                        a.push(match e {
                            Some(e) => {
                                let v = self.value(fx, e, Some(STR))?;
                                if matches!(self.t.k(v.ty), TyK::Opt(_)) { self.method_or_default(fx, v, d, sp)? } else { self.coerce(fx, v, STR, "an option of open()")? }
                            }
                            None => te(TX::Str(d.into()), STR, sp),
                        });
                    }
                    self.call_def(fx, &d, self.prelude, None, calls::te_args(a), None, sp)?
                };
                let f = op("open", vec![p, m, how], FILE);
                if binary {
                    // read() gives bytes, as in Python
                    let c = self.prelude_class("BinaryFile");
                    return self.construct(fx, c, None, calls::te_args(vec![f]), None, sp);
                }
                f
            }
            "exit" | "quit" => {
                if args.len() > 1 {
                    return err(sp, "exit() takes at most 1 argument");
                }
                let class = self.prelude_class("SystemExit");
                let none = [Arg { name: None, star: false, value: mk_expr(EK::None, sp) }];
                let e = self.construct(fx, class, None, calls::ast_args(if args.is_empty() { &none } else { args }), None, sp)?;
                op("raise", vec![e], NEVER)
            }
            "type" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                self.t.settle(v.ty);
                if self.is_py(v.ty) {
                    return self.py_function(fx, "type", vec![v], sp); // the class, as in Python
                }
                if self.from_python(fx.module) {
                    return self.python_type(fx, v, sp);
                }
                op("typename", vec![v], STR)
            }
            // __error("text"): what a template says about arguments that it cannot take
            "__error" => {
                let text = match args.first().map(|a| &a.value.kind) {
                    Some(EK::Str(s)) => s.clone(),
                    _ => return err(sp, "__error() takes a literal text"),
                };
                return Err(Error { refused: true, ..Error::new(sp, text) });
            }
            "__note" => self.note(fx, args, sp)?,
            // is the call written here one that returns something? It is only looked at, not made.
            "__gives_value" => {
                let v = self.expr(fx, arg0(args, n, sp)?, None)?;
                te(TX::Bool(!matches!(self.t.sh(v.ty), UNIT | NEVER)), BOOL, sp)
            }
            // for copy.deepcopy(): has the program a class with a __deepcopy__, which may lie anywhere in what is copied?
            "__own_copies" => {
                let own = self.classes.iter().any(|c| !self.modules[c.module].is_std && c.def.kind == ClassKind::Class && c.def.methods.iter().any(|m| m.name == "__deepcopy__"));
                te(TX::Bool(own), BOOL, sp)
            }
            "__deep_copy" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                let ty = v.ty;
                self.need(Need::Copy, ty, sp);
                self.uses_threads = true; // the runtime copies as it does for a channel
                op("deep.copy", vec![v], ty)
            }
            // for cached_property: may the value written here be None? It is only looked at, not made.
            "__optional" => {
                let v = self.expr(fx, arg0(args, n, sp)?, None)?;
                te(TX::Bool(matches!(self.t.k(v.ty), TyK::Opt(_))), BOOL, sp)
            }
            // for heapq: can comparing values of this type run code of the program?
            "__own_order" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                te(TX::Bool(self.compared_by_program(v.ty)), BOOL, sp)
            }
            // see stops.rs
            "__plain" => self.value(fx, arg0(args, n, sp)?, want)?,
            "__part" => {
                let v = self.value(fx, arg0(args, n, sp)?, want)?;
                let t = v.ty;
                te(TX::Op("generator.part", vec![v]), t, sp)
            }
            // what `await` becomes, see parser.rs
            "__await" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                if self.adt(v.ty).is_none() || self.find_method(v.ty, "_await")?.is_none() {
                    return Err(Error::new(sp, format!("a value of type {} cannot be awaited", self.t.show(v.ty))).hint("'await' needs the result of an 'async def' function, a task or a future"));
                }
                return self.method_call(fx, v, "_await", &[], want, sp);
            }
            // for copy.copy(): a new object of the same class with the same fields
            "__clone" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                if !matches!(self.kind_of(v.ty), Some(ClassKind::Class | ClassKind::Trait)) {
                    return Ok(v);
                }
                let ty = v.ty;
                op("clone", vec![v], ty)
            }
            // for libraries: this part of a template must not be reached for the types of a call
            "static_error" => {
                let x = arg0(args, n, sp)?;
                let text = self.static_text(fx, x)?.ok_or_else(|| Error::new(x.span, "static_error() needs a text that is known while compiling"))?;
                return err(sp, text);
            }
            "getattr" | "hasattr" | "setattr" | "delattr" if args.len() >= 2 => {
                let name = self.value(fx, &args[1].value, Some(STR))?;
                let TX::Str(name) = name.k.clone() else {
                    if self.need_known(fx, &name)? {
                        let t = self.t.var(sp, "attribute");
                        return self.stand_in(if n == "hasattr" { BOOL } else { t }, sp);
                    }
                    return Err(Error::new(args[1].value.span, format!("the name in {n}() must be a literal")).hint("use a dict from names to values or functions"));
                };
                let target = mk_expr(EK::Attr(Box::new(args[0].value.clone()), name.clone()), sp);
                match n {
                    "setattr" if args.len() == 3 => {
                        let mut out = vec![];
                        self.stmt(fx, &Stmt { kind: SK::Assign(vec![target], args[2].value.clone()), span: sp }, &mut out)?;
                        self.wrap_pre(out, te(TX::None, UNIT, sp))
                    }
                    "setattr" => return err(sp, "setattr() takes 3 arguments"),
                    "delattr" => return self.del_attr(fx, &args[0].value, &name, sp),
                    _ => {
                        // a field that the object may lack (check/late.rs)
                        if let Some(r) = self.field_attr(fx, n, args, &name, sp)? {
                            return Ok(r);
                        }
                        let v = self.value(fx, &args[0].value, None)?;
                        let has = self.has_attribute(fx, &v, &name)?;
                        if !has { self.ask_attribute(v.ty, &name, sp); }
                        // only classes below the type of the variable have it: the object knows
                        if !has && self.name_below(v.ty, &name) && !self.exact(fx) {
                            let (kind, d) = match args.get(2) {
                                _ if n == "hasattr" => ("has", vec![]),
                                Some(d) => ("or", vec![self.value(fx, &d.value, want)?]),
                                None => ("get", vec![]),
                            };
                            return self.send(fx, v, &format!("${kind} {name}"), d, sp);
                        }
                        if n == "hasattr" {
                            return Ok(self.known_of(v, te(TX::Bool(has), BOOL, sp)));
                        }
                        match args.get(2) {
                            Some(d) if !has => {
                                let d = self.value(fx, &d.value, want)?;
                                self.known_of(v, d)
                            }
                            // the default is evaluated although nobody needs it
                            Some(d) if super::stmts::has_call(&d.value) => {
                                let (mut pre, names) = (vec![], fx.names.clone());
                                let me = self.bind(fx, v, &mut pre)?;
                                let d = self.value(fx, &d.value, None)?;
                                pre.push(TS { k: SX::Expr(d), sp });
                                let r = self.expr(fx, &mk_expr(EK::Attr(Box::new(me), name), sp), want)?;
                                fx.leave_names(names);
                                self.wrap_pre(pre, r)
                            }
                            _ => self.expr(fx, &target, want)?,
                        }
                    }
                }
            }
            "issubclass" if args.len() == 2 => {
                let mut yes = false;
                let Some(a) = self.class_of(fx, &args[0].value) else { return err(args[0].value.span, "issubclass() needs a class") };
                let of: Vec<&Expr> = match &args[1].value.kind {
                    EK::Tuple(v) => v.iter().collect(),
                    _ => vec![&args[1].value],
                };
                for x in of {
                    let Some(b) = self.class_of(fx, x) else { return err(x.span, "issubclass() needs a class") };
                    yes |= self.derives(a, b);
                }
                te(TX::Bool(yes), BOOL, sp)
            }
            "__iter_suspended" | "__iter_finish" | "__iter_throw" => {
                self.throws_into = true;
                self.throws_any |= n == "__iter_throw" && !matches!(self.insts[fx.inst as usize].def.name.as_str(), "_iter_close" | "_iter_drop");
                let v = self.value(fx, &args[0].value, None)?;
                let TyK::Iter(t) = *self.t.k(v.ty) else { return Err(self.not_supported(&v, "be closed")) };
                match n {
                    "__iter_suspended" => op("iter.suspended", vec![v], BOOL),
                    "__iter_finish" => op("iter.finish", vec![v], UNIT),
                    _ => {
                        let e = self.value(fx, &args[1].value, None)?;
                        let r = self.t.opt(t);
                        op("iter.throw", vec![v, e], r)
                    }
                }
            }
            "__replace" => {
                let v = self.value(fx, &args[0].value, None)?;
                self.replaced(fx, v, ast_args(&args[1..]), sp)?
            }
            "__astuple" => {
                let v = self.value(fx, &args[0].value, None)?;
                self.with_temp(fx, v, |c, _, v| c.field_tuple(&v, true))?
            }
            "__asdict" => {
                let v = self.value(fx, &args[0].value, None)?;
                if self.adt(v.ty).is_none() {
                    return err(sp, "asdict() needs an object of a dataclass");
                }
                let ci = self.class_inst(v.ty)?;
                let keep: Vec<usize> = (0..self.class_insts[ci].fields.len()).filter(|i| self.data_field(ci, *i) && !self.class_insts[ci].fields[*i].name.starts_with("_have_")).collect();
                let fields: Vec<String> = keep.iter().map(|i| self.class_insts[ci].fields[*i].name.clone()).collect();
                let types: Vec<Ty> = keep.iter().map(|i| self.class_insts[ci].fields[*i].ty).collect();
                let mut pre = vec![];
                let me = self.bind(fx, v, &mut pre)?;
                let mut one = types.first().copied();
                for t in &types {
                    one = match one {
                        Some(o) if !self.holds_objects(*t) => self.join(o, *t)?,
                        _ => None,
                    };
                }
                if one.is_none() && !types.is_empty() {
                    // fields of different types, or objects inside: a json.Value, with dicts in place of the objects
                    if self.lookup(0, "$json.Value").is_none() {
                        self.need_json();
                        return err(sp, "asdict() of fields with different types needs the module json");
                    }
                    let call = |f: &str, x: Expr| mk_expr(EK::Call(Box::new(name_expr(f, sp)), vec![Arg { name: None, star: false, value: x }]), sp);
                    let items = fields.iter().map(|n| (mk_expr(EK::Str(n.clone()), sp), call("$json._deep", mk_expr(EK::Attr(Box::new(me.clone()), n.clone()), sp)))).collect();
                    let r = self.expr(fx, &call("$json._dict", mk_expr(EK::Dict(items), sp)), None)?;
                    return Ok(self.wrap_pre(pre, r));
                }
                let items = fields.iter().map(|n| (mk_expr(EK::Str(n.clone()), sp), mk_expr(EK::Attr(Box::new(me.clone()), n.clone()), sp))).collect();
                // (a class without fields: an empty dict, which has no element that tells its type)
                let want = if types.is_empty() { Some(self.t.mk(TyK::Dict(STR, INT))) } else { None };
                let r = self.expr(fx, &mk_expr(EK::Dict(items), sp), want)?;
                self.wrap_pre(pre, r)
            }
            // the attribute `code` of a SystemExit is an int, a text or None: a json.Value
            "__exit_code" => {
                if self.lookup(0, "$json.Value").is_none() {
                    self.need_json();
                    return err(sp, "the code of a SystemExit needs the module json");
                }
                self.expr(fx, &mk_expr(EK::Call(Box::new(name_expr("$json._exit_code", sp)), args.to_vec()), sp), None)?
            }
            // vars(x) is x.__dict__: the fields of an object
            "vars" => {
                let a = arg0(args, n, sp)?;
                self.expr(fx, &mk_expr(EK::Attr(Box::new(a.clone()), "__dict__".into()), sp), want)?
            }
            "__memo" => {
                let k = self.value(fx, arg0(args, n, sp)?, None)?;
                self.memo(fx, k, sp)?
            }
            // hints.prefetch(xs, i)
            "__prefetch" => {
                count(2)?;
                let xs = self.value(fx, &args[0].value, None)?;
                self.t.settle(xs.ty);
                if !matches!(self.t.k(xs.ty), TyK::List(_)) {
                    return Err(self.not_supported(&xs, "be fetched early, only elements of lists can").hint("prefetch(xs, i) announces that xs[i] will be needed"));
                }
                let i = self.value(fx, &args[1].value, Some(INT))?;
                let i = self.coerce(fx, i, INT, "the index")?;
                op("prefetch", vec![xs, i], UNIT)
            }
            // for gpu.cyp: the elements of memory on the graphics card as a list, without waiting; the type is the one that is expected
            "__gpu_list" => {
                let m = self.value(fx, arg0(args, n, sp)?, None)?;
                let Some(t) = want.filter(|t| matches!(self.t.k(*t), TyK::List(_))) else { return err(sp, format!("{n}() needs a place that says which list it is")) };
                op("gpu.list", vec![m], t)
            }
            // for templates: a value of the type of the elements of a list, all bits zero (a list or object is no usable one then)
            // for numpy: x / y of floats without a test, so that division by zero gives inf or nan as the processor does. Programs have only `/`, which raises.
            "__quotient" if self.modules[fx.module].is_std => {
                count(2)?;
                let a = self.value(fx, &args[0].value, None)?;
                let b = self.value(fx, &args[1].value, Some(a.ty))?;
                let t = self.t.sh(a.ty);
                if !self.t.is_float(t) || self.t.sh(b.ty) != t {
                    return err(sp, format!("__quotient() needs two numbers of one type, float or f32, but got {} and {}", self.t.show(a.ty), self.t.show(b.ty)));
                }
                op("float.quotient", vec![a, b], t)
            }
            "__quotient" => return err(sp, "'__quotient' is not defined"),
            // for numpy: a list of n numbers of the type of z that have no values yet, because the next loop writes all of them
            "__unset_list" if self.modules[fx.module].is_std => {
                count(2)?;
                let n = self.value(fx, &args[0].value, Some(INT))?;
                let n = self.coerce(fx, n, INT, "__unset_list()")?;
                let z = self.value(fx, &args[1].value, None)?;
                let t = self.t.sh(z.ty);
                if !self.t.is_float(t) && t != INT {
                    return err(sp, format!("__unset_list() makes lists of float, f32 and int, not of {}", self.t.show(z.ty)));
                }
                let t = self.t.list(t);
                op("list.unset", vec![n], t)
            }
            "__unset_list" => return err(sp, "'__unset_list' is not defined"),
            "__zero" => {
                let xs = self.value(fx, arg0(args, n, sp)?, None)?;
                self.t.settle(xs.ty);
                let TyK::List(t) = *self.t.k(xs.ty) else { return err(sp, format!("__zero() needs a list but got {}", self.t.show(xs.ty))) };
                op("zero", vec![], t)
            }
            // the text of a @vertex or @fragment function in the shading language
            "__gpu_glsl" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                let i = self.shader(fx, &v, None, sp)?;
                op("gpu.glsl", vec![te(TX::Int(i as i128), INT, sp)], STR)
            }
            // do the results of a @vertex function fit the parameters of a @fragment function?
            "__gpu_fits" => {
                let (v, f) = (self.value(fx, &args[0].value, None)?, self.value(fx, &args[1].value, None)?);
                let (v, f) = (self.shader(fx, &v, Some("vertex"), sp)?, self.shader(fx, &f, Some("fragment"), sp)?);
                op("gpu.fits", vec![te(TX::Int(v as i128), INT, sp), te(TX::Int(f as i128), INT, sp)], UNIT)
            }
            // how the elements of a list of structs lie in a vertex buffer: ("3f4 2f4", "pos uv")
            "__gpu_layout" => {
                let xs = self.value(fx, arg0(args, n, sp)?, None)?;
                self.t.settle(xs.ty);
                let TyK::List(t) = *self.t.k(xs.ty) else { return err(sp, format!("the vertices must be a list of structs, not {}", self.t.show(xs.ty))) };
                let (f, names) = crate::gpu::vertex_layout(self, t, sp)?;
                let ty = self.t.mk(TyK::Tuple(vec![STR, STR]));
                te(TX::Tuple(vec![te(TX::Str(f), STR, sp), te(TX::Str(names), STR, sp)]), ty, sp)
            }
            // for libraries that hand lists to C: the bytes of one element, a constant
            "__itemsize" => {
                let xs = self.value(fx, arg0(args, n, sp)?, None)?;
                self.t.settle(xs.ty);
                if !matches!(self.t.k(xs.ty), TyK::List(_)) {
                    return err(sp, format!("__itemsize() needs a list but got {}", self.t.show(xs.ty)));
                }
                op("item.size", vec![xs], INT)
            }
            // for functools.cache: can only a function with one declared parameter do, or a closure?
            "__annotated" => {
                let v = self.value(fx, arg0(args, n, sp)?, None)?;
                let yes = match self.t.k(v.ty) {
                    TyK::Item(i) => {
                        let it = &self.items[*i as usize];
                        !it.top_level || it.callee.is_some() || it.def.params.len() == 1 && it.def.params[0].ty.is_some() && !it.def.params[0].star && it.def.ret.is_some()
                    }
                    _ => true,
                };
                te(TX::Bool(yes), BOOL, sp)
            }
            "Channel" => {
                let t = match want.map(|w| self.t.k(w).clone()) {
                    Some(TyK::Chan(t)) => t,
                    _ => self.t.var(sp, "channel element"),
                };
                let cap = match args {
                    [] => te(TX::Int(64), INT, sp),
                    [a] => {
                        let v = self.value(fx, &a.value, Some(INT))?;
                        self.coerce(fx, v, INT, "the channel capacity")?
                    }
                    _ => return err(sp, "Channel() takes at most a capacity"),
                };
                self.uses_threads = true;
                self.channels.push((t, sp));
                let ty = self.t.mk(TyK::Chan(t));
                op("chan.new", vec![cap], ty)
            }
            _ => return err(sp, format!("'{n}' cannot be called")),
        })
    }

    /// Has the type of `v` an attribute of this name?
    /// The instance of a `@vertex` or `@fragment` function for the types that its parameters declare
    fn shader(&mut self, fx: &mut Fx, v: &TE, stage: Option<&str>, sp: Span) -> Res<InstId> {
        let TyK::Item(i) = *self.t.k(v.ty) else { return err(sp, format!("this needs the name of a @{} function", stage.unwrap_or("vertex or @fragment"))) };
        let it = &self.items[i as usize];
        let (def, module, env) = (it.def.clone(), it.module, it.tparams.clone());
        let ok = match stage { Some(s) => def.has_decorator(s), None => def.has_decorator("vertex") || def.has_decorator("fragment") };
        if !ok {
            return Err(Error::new(sp, format!("'{}' is not a @{} function", def.name, stage.unwrap_or("vertex or @fragment"))).hint("write the decorator above its definition"));
        }
        if !it.captures.is_empty() || it.bound.is_some() {
            return Err(Error::new(sp, format!("'{}' uses variables of the function around it, which a shader cannot see", def.name)).hint("make them parameters: they become uniforms"));
        }
        let top = it.top_level;
        let mut tys = vec![];
        for p in &def.params {
            let Some(t) = &p.ty else { return Err(Error::new(p.span, format!("the parameter '{}' of a shader needs a type", p.name)).hint("for example camera: mat4, or size: vec2")) };
            tys.push(self.resolve_type(t, module, &env)?);
        }
        self.instantiate(Some(fx), &def, module, None, if top { None } else { Some(i) }, tys, HashMap::new(), sp)
    }

    fn has_attribute(&mut self, fx: &mut Fx, v: &TE, n: &str) -> Res<bool> {
        let Some((c, _)) = self.adt(v.ty) else { return Ok(method_names(self.t.k(v.ty)).contains(&n)) };
        let ci = self.class_inst(v.ty)?;
        let _ = fx;
        let shared = self.class_vars();
        let mut at = Some(c);
        while let Some(k) = at {
            if shared.contains(&(k, n.to_string())) {
                return Ok(true);
            }
            at = self.base_of(k);
        }
        Ok(self.class_insts[ci].fields.iter().any(|f| f.name == n) || self.find_method(v.ty, n)?.is_some())
    }

    /// The value of an expression that is a text known while compiling; {type(x)} in an f-string is.
    fn static_text(&mut self, fx: &mut Fx, e: &Expr) -> Res<Option<String>> {
        let v = self.value(fx, e, None)?;
        Ok(match &v.k {
            TX::Str(s) => Some(s.clone()),
            TX::FStr(p) => {
                let mut out = String::new();
                for x in p {
                    match x {
                        FP::Lit(s) => out += s,
                        FP::Val(TE { k: TX::Str(s), .. }, false, None) => out += s,
                        FP::Val(TE { k: TX::Int(n), .. }, _, None) => out += &n.to_string(),
                        FP::Val(TE { k: TX::Op("typename", a), .. }, false, None) => out += &self.t.show(a[0].ty),
                        _ => return Ok(None),
                    }
                }
                Some(out)
            }
            _ => None,
        })
    }

    /// Evaluates a function argument once; returns an expression that can be called repeatedly.
    pub fn function_arg(&mut self, fx: &mut Fx, f: &Expr, pre: &mut Vec<TS>) -> Res<Expr> {
        if matches!(f.kind, EK::None) {
            return Ok(f.clone());
        }
        // plain function, class and builtin names are called directly
        if let EK::Name(n) = &f.kind {
            if !fx.names.contains_key(n) && !matches!(self.lookup(fx.module, n), Some(Sym::Global(_))) {
                return Ok(f.clone());
            }
        }
        let v = self.value(fx, f, None)?;
        self.bind(fx, v, pre)
    }

    /// Same for `key=`. `key=d.get` gives None for a missing key, which has no order: with `sure` it is a TypeError at once, otherwise the caller finds out.
    fn key_arg(&mut self, fx: &mut Fx, f: &Expr, sure: bool, pre: &mut Vec<TS>) -> Res<Expr> {
        if let EK::Attr(b, m) = &f.kind {
            if m == "get" && self.module_of(fx, b).is_none() && self.class_of(fx, b).is_none() && !self.builtin_type_name(fx, b) {
                let v = self.value(fx, b, None)?;
                if let TyK::Dict(_, x) = *self.t.k(v.ty) {
                    let (d, sp) = (self.bind(fx, v, pre)?, f.span);
                    let mut body = vec![Stmt { kind: SK::Return(Some(super::exprs::call_method(d.clone(), "get", vec![name_expr("$k", sp)]))), span: sp }];
                    if sure && !matches!(self.t.k(x), TyK::Opt(_)) {
                        let src = format!("_e = d._entry(k)\nif _e < 0: raise TypeError(\"'<' not supported between instances of 'NoneType' and '{}'\")", self.python_name(x));
                        body = crate::parser::parse_file(0, &src).expect("fixed text");
                        let map = HashMap::from([("k".to_string(), name_expr("$k", sp)), ("d".to_string(), d.clone())]);
                        syntax::rewrite_stmts(&mut body, &map, &mut |n| format!("${n}"), sp);
                        body.push(Stmt { kind: SK::Return(Some(super::exprs::call_method(d, "_value", vec![name_expr("$_e", sp)]))), span: sp });
                    }
                    let f = FuncDef {
                        name: "get".into(), tparams: vec![], params: vec![Param { name: "$k".into(), ty: None, default: None, star: false, only: 0, span: sp }],
                        ret: None, body: Some(body), decorators: vec![], is_gen: false, is_lambda: true, ext: None, span: sp,
                    };
                    let f = self.make_item(fx, &Rc::new(f), sp)?;
                    return self.bind(fx, f, pre);
                }
            }
        }
        self.function_arg(fx, f, pre)
    }

    /// Is `d` a number of another type than the numbers `t`, of which both are values? A float default of a dict of ints.
    fn wider_number(&mut self, t: Ty, d: Ty) -> Res<bool> {
        if !self.t.is_num(t) || !self.t.is_num(d) || self.t.is_var(t) || self.t.is_int_lit(d) {
            return Ok(false);
        }
        Ok(match self.join(t, d)? {
            Some(j) => self.t.resolve(j) != self.t.resolve(t),
            None => false,
        })
    }

    /// The value of `found` (optional) or else `d`, a number of a wider type: the result has the type of both, as
    /// `d.get(k, float("inf"))` of a dict of ints. The default is evaluated behind the other arguments, and before the operation `o` is done with them.
    fn or_wider(&mut self, fx: &mut Fx, o: &'static str, args: Vec<TE>, found: Ty, d: TE, sp: Span) -> Res<TE> {
        let TyK::Opt(t) = *self.t.k(found) else { unreachable!() };
        let j = self.join(t, d.ty)?.unwrap();
        let mut pre = vec![];
        let names = fx.names.clone();
        let (args, d) = self.with_default(fx, args, d, &mut pre)?;
        let f = self.bind(fx, te(TX::Op(o, args), found, sp), &mut pre)?;
        let f = self.value(fx, &f, None)?;
        let has = te(TX::Not(bx(te(TX::IsNone(bx(f.clone())), BOOL, sp))), BOOL, sp);
        let x = te(TX::Unwrap(bx(f), false), t, sp);
        let (x, d) = (self.coerce(fx, x, j, "the value")?, self.coerce(fx, d, j, "the default")?);
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, te(TX::Cond(bx(has), bx(x), bx(d)), j, sp)))
    }

    /// The arguments of a method and its default value, evaluated in this order, when the default is used outside of the operation
    fn with_default(&mut self, fx: &mut Fx, mut args: Vec<TE>, d: TE, pre: &mut Vec<TS>) -> Res<(Vec<TE>, TE)> {
        if self.settled(fx, &d) {
            return Ok((args, d));
        }
        args.push(d);
        let mut v = self.in_turn(fx, args, pre)?;
        let d = v.pop().unwrap();
        Ok((v, d))
    }

    /// `Counter(data)` of bytes counts ints, as in Python: a class of the standard library that takes `list[T]`, or
    /// anything as its `iterable`, gets the elements as ints.
    pub fn bytes_as_ints(&mut self, fx: &mut Fx, c: u32, args: &mut [CallArg]) -> Res<()> {
        let def = self.class_def(c).clone();
        let Some(init) = def.methods.iter().find(|m| m.name == "__init__") else { return Ok(()) };
        let takes_list = |t: &Option<TypeExpr>| matches!(t, Some(TypeExpr { kind: TK::Name(l, a), .. }) if l == "list" && matches!(&a[..], [TypeExpr { kind: TK::Name(x, b), .. }] if b.is_empty() && def.tparams.contains(x)));
        if !self.modules[self.classes[c as usize].module].is_std || !init.params.get(1).is_some_and(|p| takes_list(&p.ty) || (p.ty.is_none() && p.name == "iterable" && !def.tparams.is_empty())) {
            return Ok(());
        }
        let Some(a) = args.first_mut().filter(|a| a.name.is_none() && !a.star) else { return Ok(()) };
        let v = match &a.v {
            AV::Ast(e) => self.value(fx, e, None)?,
            AV::Te(t) | AV::If(_, t) | AV::Rest(t) => t.clone(),
        };
        let sp = a.sp;
        a.v = AV::Te(match self.byte_values(fx, v.clone(), "[int(_x) for _x in it]", sp)? {
            Some(x) => x,
            None => v,
        });
        Ok(())
    }

    /// A template that takes None for "there was no element". When one of the variables `vars` may be None itself, `flagged` stands for it, which counts otherwise.
    fn none_counts(&mut self, fx: &mut Fx, src: &str, flagged: &str, vars: &[&str], subs: &[(&str, Expr)], sp: Span) -> Res<TE> {
        let (before, id, first) = (self.state(fx), self.counter + 1, fx.locals.len());
        let r = self.template(fx, src, subs, None, sp);
        let open = vars.iter().any(|v| {
            let name = format!("$t{id}{v}");
            fx.locals[first..].iter().any(|l| l.name == name && matches!(self.t.k(l.ty), TyK::Opt(_)))
        });
        if !open || src == flagged || fx.restart {
            return r;
        }
        self.back_to(fx, before);
        self.template(fx, flagged, subs, None, sp)
    }
    /// The iterable of a call whose later arguments are evaluated before its elements: a generator with what it runs over, anything else as a value
    fn source_now(&mut self, fx: &mut Fx, it: &Expr, pre: &mut Vec<TS>) -> Res<Expr> {
        if self.lazy(it) {
            return self.sources_now(fx, it, pre);
        }
        let v = self.value(fx, it, None)?;
        self.bind(fx, v, pre)
    }
    /// The value of `print(*it)`, whose elements become texts only when all arguments are evaluated. `alone`: there are no others, `later`: they call something.
    fn shown_later(&mut self, fx: &mut Fx, it: &Expr, alone: bool, later: bool, pre: &mut Vec<TS>) -> Res<Expr> {
        let plain = |c: &Checker, t: Ty| matches!(c.t.k(t), TyK::Str | TyK::Bool | TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Var(_));
        let v = if self.lazy(it) || matches!(it.kind, EK::Comp { kind: CompKind::List, .. }) {
            let before = self.state(fx);
            let l = self.list_of(fx, it, it.span)?;
            let t = self.element_of(&l)?;
            if alone && plain(self, t) {
                self.back_to(fx, before); // nobody can see the difference: no list
                return Ok(it.clone());
            }
            l
        } else {
            let v = self.value(fx, it, None)?;
            match *self.t.k(v.ty) {
                TyK::List(_) if later && !own_list(&v) => te(TX::Op("list.copy", vec![v.clone()]), v.ty, v.sp),
                TyK::Iter(t) if !alone || !plain(self, t) => self.to_list(fx, v, it.span)?,
                TyK::Dict(..) | TyK::Set(_) if later => self.to_list(fx, v, it.span)?,
                _ => v,
            }
        };
        self.bind(fx, v, pre)
    }
    /// What the compiler knows about `v` without its value: it is evaluated all the same when that can be noticed.
    fn known_of(&self, v: TE, known: TE) -> TE {
        if super::stmts::sure(&v) {
            return known;
        }
        let (ty, sp) = (known.ty, v.sp);
        te(TX::Block(vec![TS { k: SX::Expr(v), sp }], bx(known)), ty, sp)
    }

    /// The elements of bytes as ints, as in Python: `list(data)` can take any number, and their sums and products do not overflow.
    fn byte_values(&mut self, fx: &mut Fx, v: TE, src: &str, sp: Span) -> Res<Option<TE>> {
        if !matches!(self.t.k(v.ty), TyK::List(x) if self.t.sh(*x) == U8) {
            return Ok(None);
        }
        let mut pre = vec![];
        let names = fx.names.clone();
        let b = self.bind(fx, v, &mut pre)?;
        let r = self.template(fx, src, &[("it", b)], None, sp)?;
        fx.leave_names(names);
        Ok(Some(self.wrap_pre(pre, r)))
    }

    /// The elements of any iterable as a fresh list.
    pub fn list_of(&mut self, fx: &mut Fx, it: &Expr, sp: Span) -> Res<TE> {
        if let Some(list) = self.made_at_once(fx, it) {
            return Ok(TE { sp, ..self.value(fx, &list, None)? }); // an error about the list shows the whole call
        }
        if self.lazy(it) {
            return self.template(fx, "[_x for _x in it]", &[("it", it.clone())], None, sp);
        }
        let v = self.value(fx, it, None)?;
        if let Some(v) = self.byte_values(fx, v.clone(), "[int(_x) for _x in it]", sp)? {
            return Ok(v);
        }
        if matches!(self.t.k(v.ty), TyK::List(_)) {
            let ty = v.ty;
            return Ok(if own_list(&v) { v } else { te(TX::Op("list.copy", vec![v]), ty, sp) });
        }
        self.to_list(fx, v, sp)
    }

    /// Has a value of this type objects of classes in it, besides json.Value?
    fn holds_objects(&mut self, t: Ty) -> bool {
        let t = self.t.sh(t);
        match self.t.k(t).clone() {
            TyK::Adt(..) => !self.is_json(t) && self.kind_of(t) != Some(ClassKind::Enum),
            TyK::List(x) | TyK::Set(x) | TyK::Opt(x) => self.holds_objects(x),
            TyK::Dict(_, x) => self.holds_objects(x),
            _ => false,
        }
    }

    /// `v ?? default` for an option of open() that may be None
    fn method_or_default(&mut self, fx: &mut Fx, v: TE, default: &str, sp: Span) -> Res<TE> {
        let mut pre = vec![];
        let names = fx.names.clone();
        let x = self.bind(fx, v, &mut pre)?;
        let e = mk_expr(EK::Coalesce(Box::new(x), Box::new(mk_expr(EK::Str(default.into()), sp))), sp);
        let r = self.expr(fx, &e, Some(STR))?;
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    /// sum() of Decimals, arrays and other objects: 0 + first element decides the type. Without elements it is T(0) for classes
    /// that can be made from one int.
    fn sum_objects(&mut self, fx: &mut Fx, it: &Expr, sp: Span) -> Res<TE> {
        let src = "_o = None\nfor _x in it:\n    if _o is None: _o = 0 + _x\n    else: _o = _o + _x\n_o";
        let r = self.template(fx, src, &[("it", it.clone())], None, sp)?;
        let TyK::Opt(t) = *self.t.k(r.ty) else { return Ok(r) };
        let mut from_int = false;
        if self.adt(t).is_some() {
            if let Some(m) = self.find_method(t, "__init__")? {
                let mut p = m.def.params.iter().skip(1);
                let plain = |p: &Param| p.ty.is_none() || matches!(&p.ty, Some(TypeExpr { kind: TK::Name(n, a), .. }) if n == "int" && a.is_empty());
                from_int = p.next().is_some_and(plain) && p.all(|p| p.default.is_some());
            }
        }
        let f = if from_int { "_sum_or_zero" } else { "_sum_or_error" };
        let Some(Sym::Func(d)) = self.modules[self.prelude].names.get(f).cloned() else { panic!("prelude lacks {f}") };
        self.call_def(fx, &d, self.prelude, None, calls::te_args(vec![r]), None, sp)
    }

    /// Is this an object, or a tuple or list with some in it, whose comparison may call a method of the program?
    fn compared_by_program(&self, t: Ty) -> bool {
        match self.t.k(t) {
            TyK::Adt(c, a) => !self.modules[self.classes[*c as usize].module].is_std || a.iter().any(|x| self.compared_by_program(*x)),
            TyK::Tuple(v) => v.iter().any(|x| self.compared_by_program(*x)),
            TyK::List(x) | TyK::Opt(x) => self.compared_by_program(*x),
            TyK::Item(_) | TyK::Fn(..) => true, // what cmp_to_key() keeps
            _ => false,
        }
    }
    fn min_max(&mut self, fx: &mut Fx, n: &str, args: &[Arg], sp: Span) -> Res<TE> {
        let (pos, kw) = self.kwargs(args, &["key", "default"], n)?;
        let less = n == "min";
        let over = ("over", name_expr("!__over", sp)); // max() asks `x > best`: see special.rs
        let mut pre = vec![];
        let names = fx.names.clone();
        if pos.len() >= 2 && kw.is_empty() {
            // two or more values
            let mut acc = self.value(fx, pos[0], None)?;
            for x in &pos[1..] {
                let y = self.value(fx, x, Some(acc.ty))?;
                if self.t.is_num(acc.ty) && self.t.is_num(y.ty) {
                    self.numbers_meet(fx, &acc, &y);
                    // literals adapt, mixed int/float widens
                    if classes::is_const(&acc) || classes::is_const(&y) {
                        let (c, o) = if classes::is_const(&y) { (y.ty, acc.ty) } else { (acc.ty, y.ty) };
                        if self.t.is_int_lit(c) {
                            self.t.unify(c, o);
                        }
                    }
                    let ty = match self.join(acc.ty, y.ty)? {
                        Some(t) => t,
                        None => return err(sp, format!("{n}() cannot mix {} and {}", self.t.show(acc.ty), self.t.show(y.ty))),
                    };
                    let a = self.coerce(fx, acc, ty, &format!("{n}()"))?;
                    let b = self.coerce(fx, y, ty, &format!("{n}()"))?;
                    acc = te(TX::Op(if less { "min2" } else { "max2" }, vec![a, b]), ty, sp);
                    continue;
                }
                let a = self.bind(fx, acc, &mut pre)?;
                let b = self.bind(fx, y, &mut pre)?;
                let src = if less { "b if b < a else a" } else { "b if over(a, b) else a" };
                acc = self.template(fx, src, &[("a", a), ("b", b), over.clone()], None, sp)?;
            }
            fx.leave_names(names);
            return Ok(self.wrap_pre(pre, acc));
        }
        if pos.is_empty() {
            return err(sp, format!("{n}() needs a value"));
        }
        let mut it = if pos.len() == 1 { self.as_generator(fx, pos[0]).unwrap_or_else(|| pos[0].clone()) } else { mk_expr(EK::List(pos.iter().map(|x| (*x).clone()).collect()), sp) };
        let mut kw: HashMap<String, Expr> = kw.into_iter().map(|(k, e)| (k, e.clone())).collect();
        let path = |e: &Expr| crate::sugar::dotted(e).is_some();
        if kw.iter().any(|(k, e)| !(self.calm(fx, e) || k == "key" && path(e))) {
            // Python evaluates key= and default= behind the iterable, and before it asks for the first element
            it = self.source_now(fx, if pos.len() == 1 { pos[0] } else { &it }, &mut pre)?;
            for a in args {
                match a.name.as_deref() {
                    Some("key") => {
                        let f = self.key_arg(fx, &a.value, false, &mut pre)?;
                        kw.insert("key".into(), f);
                    }
                    Some(_) => {
                        let v = self.value(fx, &a.value, None)?;
                        let v = self.bind(fx, v, &mut pre)?;
                        kw.insert("default".into(), v);
                    }
                    None => {}
                }
            }
        }
        let raise = format!("raise ValueError(\"{n}() iterable argument is empty\")");
        let r = if let Some(k) = kw.get("key") {
            // max(d, key=d.get): no key can be missing
            let own = matches!(&k.kind, EK::Attr(b, m) if m == "get" && path(b) && crate::sugar::dotted(b) == crate::sugar::dotted(&it));
            let f = self.key_arg(fx, k, own, &mut pre)?;
            let c = if less { "_k < _bk" } else { "over(_bk, _k)" };
            let tail = if kw.contains_key("default") { "_d = d\nif _b is not None: _d = _b\n_d".to_string() } else { format!("if _b is None: {raise}\n_b") };
            let src = format!("_b = None\n_bk = None\nfor _x in it:\n    _k = f(_x)\n    if _bk is None or {c}:\n        _b = _x\n        _bk = _k\n{tail}");
            let tail = if kw.contains_key("default") { "_d = d\nif not _n: _d = _b\n_d".to_string() } else { format!("if _n: {raise}\n_b") };
            let flagged = format!("_n = True\nfor _x in it:\n    _k = f(_x)\n    if _n:\n        _b = _x\n        _bk = _k\n        _n = False\n    elif {c}:\n        _b = _x\n        _bk = _k\n{tail}");
            let mut subs = vec![("f", f), ("it", it), over];
            if let Some(d) = kw.get("default") {
                subs.push(("d", d.clone()));
            }
            self.none_counts(fx, &src, &flagged, &["_x", "_k"], &subs, sp)?
        } else {
            let c = if less { "_x < _b" } else { "over(_b, _x)" };
            let flagged = |tail: &str| format!("_n = True\nfor _x in it:\n    if _n:\n        _b = _x\n        _n = False\n    elif {c}: _b = _x\n{tail}");
            if let Some(d) = kw.get("default") {
                let src = format!("_b = None\nfor _x in it:\n    if _b is None or {c}: _b = _x\n_d = d\nif _b is not None: _d = _b\n_d");
                self.none_counts(fx, &src, &flagged("_d = d\nif not _n: _d = _b\n_d"), &["_x"], &[("it", it), ("d", d.clone()), over], sp)?
            } else {
                // every element once, and the first one is compared with nobody
                let once = format!("_b = None\nfor _x in it:\n    if _b is None or {c}: _b = _x\nif _b is None: {raise}\n_b");
                if self.lazy(&it) { self.none_counts(fx, &once, &flagged(&format!("if _n: {raise}\n_b")), &["_x"], &[("it", it), over], sp)? } else {
                    let v = self.value(fx, &it, None)?;
                    let v = if matches!(self.t.k(v.ty), TyK::List(_)) { v } else { self.to_list(fx, v, sp)? };
                    let own = matches!(self.t.k(v.ty), TyK::List(x) if self.compared_by_program(*x));
                    let l = self.bind(fx, v, &mut pre)?;
                    // numbers and texts do not notice that the first one meets itself, and this loop is quicker
                    let src = if own { format!("if len(it) == 0: {raise}\n_b = it[0]\n_first = True\nfor _x in it:\n    if _first: _first = False\n    elif {c}: _b = _x\n_b") }
                        else { format!("if len(it) == 0: {raise}\n_b = it[0]\nfor _x in it:\n    if {c}: _b = _x\n_b") };
                    self.template(fx, &src, &[("it", l), over], None, sp)?
                }
            }
        };
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    /// Binds positional and keyword arguments of a builtin method against `(name, type, default)`.
    fn sig(&mut self, fx: &mut Fx, m: &str, args: &[Arg], ps: &[(&str, Ty, Option<TE>)], sp: Span) -> Res<Vec<TE>> {
        self.sig_of(fx, None, m, args, ps, sp)
    }
    /// `recv`: the container that the method stores an argument in.
    fn sig_of(&mut self, fx: &mut Fx, recv: Option<&TE>, m: &str, args: &[Arg], ps: &[(&str, Ty, Option<TE>)], sp: Span) -> Res<Vec<TE>> {
        let mut out: Vec<Option<TE>> = vec![None; ps.len()];
        for (i, a) in args.iter().enumerate() {
            let k = match &a.name {
                None => i,
                Some(n) => ps.iter().position(|p| p.0 == n).unwrap_or(usize::MAX),
            };
            if k >= ps.len() || a.star {
                return Err(match &a.name {
                    Some(n) => Error::new(a.value.span, format!("{m}() has no parameter '{n}'")),
                    None => Error::new(a.value.span, format!("{m}() takes at most {} argument(s) but {} given", ps.len(), args.len())),
                });
            }
            let v = self.value(fx, &a.value, Some(ps[k].1))?;
            out[k] = Some(match self.convert(Some(fx), v, ps[k].1)? {
                Ok(v) => v,
                Err(v) => {
                    let step = match ps[k].0 {
                        "item" => Some(widen::Step::Elem),
                        "key" => Some(widen::Step::Key),
                        "default" => Some(widen::Step::Val),
                        _ => None,
                    };
                    match recv {
                        // out.append(n) for bytes
                        Some(r) if ps[k].0 == "item" && matches!(self.t.k(r.ty), TyK::List(_)) && self.is_int_for_byte(ps[k].1, &v) => self.int_as_byte(fx, v)?,
                        Some(r) if step.is_some() && self.widen_place(fx, r, step, v.ty)? => self.stand_in(ps[k].1, v.sp)?,
                        _ => self.coerce(fx, v, ps[k].1, &format!("'{}' of {m}()", ps[k].0))?,
                    }
                }
            });
        }
        let mut r = vec![];
        for (o, p) in out.into_iter().zip(ps) {
            match o.or_else(|| p.2.clone()) {
                Some(v) => r.push(v),
                None => return err(sp, format!("{m}() is missing the argument '{}'", p.0)),
            }
        }
        Ok(r)
    }

    /// The function of the prelude that stands for a method of a built-in type, for example `_bytes_find`.
    fn library_method(&mut self, fx: &mut Fx, recv: &TE, m: &str, args: &[Arg]) -> Res<Option<String>> {
        let kind = self.t.k(self.t.sh(recv.ty)).clone();
        let family = match kind {
            TyK::Str => "str",
            TyK::List(t) if self.t.sh(t) == U8 => {
                // data.count(b"x") and data.count(120), data.decode() and data.decode("latin-1")
                let own = match m {
                    "count" | "index" => match args {
                        [a, ..] if a.name.is_none() && !a.star => {
                            let t = self.value(fx, &a.value, Some(U8))?.ty;
                            matches!(self.t.k(t), TyK::List(_)) || args.len() > 1
                        }
                        _ => true,
                    },
                    "decode" => !args.is_empty(),
                    "join" => false,
                    _ => !method_names(&TyK::List(t)).contains(&m),
                };
                if !own {
                    return Ok(None);
                }
                "bytes"
            }
            TyK::Dict(..) => "dict",
            TyK::File => "file",
            TyK::F64 | TyK::F32 | TyK::Int(_) | TyK::Bool => "num",
            _ if self.t.is_int(recv.ty) => "num",
            _ => return Ok(None),
        };
        let f = format!("_{family}_{m}");
        Ok(self.modules[self.prelude].names.contains_key(&f).then_some(f))
    }

    pub fn builtin_method(&mut self, fx: &mut Fx, recv: TE, m: &str, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        // a bool has the methods of int, and they give ints
        let recv = if matches!(m, "bit_length" | "bit_count" | "conjugate" | "to_bytes" | "as_integer_ratio" | "is_integer") { self.bool_to_int(recv) } else { recv };
        let several = matches!(m, "union" | "intersection" | "difference" | "update" | "intersection_update" | "difference_update") && args.iter().all(|a| a.name.is_none());
        if matches!(self.t.k(recv.ty), TyK::Set(_)) && several && (args.len() != 1 || args[0].star) {
            // s.union(a, b, *more): one after the other
            let (mut pre, names) = (vec![], fx.names.clone());
            let me = self.bind(fx, recv, &mut pre)?;
            let mut subs = vec![("s".to_string(), me)];
            let mut src = if m.ends_with("update") { String::new() } else { "_r = s.copy()\n".to_string() };
            for (i, a) in args.iter().enumerate() {
                let v = if self.lazy(&a.value) { self.list_of(fx, &a.value, sp)? } else { self.value(fx, &a.value, None)? };
                subs.push((format!("a{i}"), self.bind(fx, v, &mut pre)?));
                let (each, x) = if a.star { (format!("for _p in a{i}: "), "_p".to_string()) } else { (String::new(), format!("a{i}")) };
                src += &if m.ends_with("update") { format!("{each}s.{m}({x})\n") } else { format!("{each}_r = _r.{m}({x})\n") };
            }
            src += if m.ends_with("update") { "len(s)" } else { "_r" };
            let subs: Vec<(&str, Expr)> = subs.iter().map(|(n, e)| (n.as_str(), e.clone())).collect();
            let r = self.template(fx, &src, &subs, None, sp)?;
            fx.leave_names(names);
            if m.ends_with("update") {
                pre.push(TS { k: SX::Expr(r), sp });
                return Ok(te(TX::Block(pre, bx(te(TX::None, UNIT, sp))), UNIT, sp));
            }
            return Ok(self.wrap_pre(pre, r));
        }
        if !matches!(self.t.k(recv.ty), TyK::Str | TyK::Dict(..)) || !method_names(self.t.k(recv.ty)).contains(&m) {
            if let Some(f) = self.library_method(fx, &recv, m, args)? {
                return self.prelude_method(fx, &f, recv, args, want, sp);
            }
        }
        if let TyK::Item(i) = *self.t.k(recv.ty) {
            // chain.from_iterable(xs) is chain_from_iterable(xs) of the module of chain
            let f = &self.items[i as usize];
            let (name, module) = (format!("{}_{m}", f.def.name), f.module);
            if let (true, Some(Sym::Func(d))) = (f.top_level, self.modules[module].names.get(&name).cloned()) {
                return self.call_def(fx, &d, module, None, ast_args(args), want, sp);
            }
        }
        if m == "update" && matches!(self.t.k(recv.ty), TyK::Dict(..) | TyK::Set(_)) && (args.len() > 1 || args.iter().any(|a| a.name.is_some())) && args.iter().all(|a| !a.star && a.name.as_deref() != Some("**")) {
            // d.update(e, x=1) is d.update(e) and d.update({"x": 1}); s.update(a, b) is s.update(a) and s.update(b)
            let mut pre = vec![];
            let me = self.bind(fx, recv, &mut pre)?;
            let named: Vec<(Expr, Expr)> = args.iter().filter_map(|a| a.name.as_ref().map(|n| (mk_expr(EK::Str(n.clone()), a.value.span), a.value.clone()))).collect();
            let mut each: Vec<Expr> = args.iter().filter(|a| a.name.is_none()).map(|a| a.value.clone()).collect();
            if !named.is_empty() {
                each.push(mk_expr(EK::Dict(named), sp));
            }
            if each.len() > 1 && each[1..].iter().any(super::stmts::has_call) {
                // all of them are evaluated before the first one changes anything
                for x in each.iter_mut() {
                    let v = if self.lazy(x) { self.list_of(fx, x, sp)? } else { self.value(fx, x, None)? };
                    *x = self.bind(fx, v, &mut pre)?;
                }
            }
            for x in each {
                let v = self.expr(fx, &me, None)?;
                let r = self.builtin_method(fx, v, m, &[Arg { name: None, star: false, value: x }], None, sp)?;
                pre.push(TS { k: SX::Expr(r), sp });
            }
            return Ok(self.wrap_pre(pre, te(TX::None, UNIT, sp)));
        }
        if let ("update", [Arg { name: None, star: false, value }], TyK::Dict(..)) = (m, args, self.t.k(recv.ty)) {
            if !matches!(value.kind, EK::Dict(_) | EK::Name(_)) || matches!(&value.kind, EK::Name(n) if fx.names.contains_key(n)) {
                // pairs, or an object with items()
                let v = self.value(fx, value, Some(recv.ty))?;
                let object = self.adt(v.ty).is_some() && self.find_method(v.ty, "items")?.is_some();
                if object || matches!(self.t.k(v.ty), TyK::List(_) | TyK::Iter(_)) {
                    let mut pre = vec![];
                    let me = self.bind(fx, recv, &mut pre)?;
                    let it = self.bind(fx, v, &mut pre)?;
                    let src = if object { "for _k, _v in it.items(): me[_k] = _v\n0" } else { "for _k, _v in it: me[_k] = _v\n0" };
                    let r = self.template(fx, src, &[("it", it), ("me", me)], None, sp)?;
                    pre.push(TS { k: SX::Expr(r), sp });
                    return Ok(self.wrap_pre(pre, te(TX::None, UNIT, sp)));
                }
            }
        }
        let kind = self.t.k(recv.ty).clone();
        if m.starts_with("__") && !matches!(m, "__next__" | "__iter__" | "__enter__" | "__exit__") && matches!(m, "__len__" | "__getitem__" | "__contains__" | "__str__" | "__repr__" | "__eq__" | "__add__" | "__lt__" | "__hash__") {
            // xs.__len__() is len(xs)
            let mut pre = vec![];
            let me = self.bind(fx, recv, &mut pre)?;
            let arg = || args.first().map(|a| Box::new(a.value.clone())).unwrap_or(Box::new(mk_expr(EK::None, sp)));
            let call = |f: &str, x: Expr| EK::Call(Box::new(name_expr(f, sp)), vec![Arg { name: None, star: false, value: x }]);
            let e = match m {
                "__len__" => call("!len", me),
                "__str__" => call("!str", me),
                "__repr__" => call("!repr", me),
                "__hash__" => call("!hash", me),
                "__getitem__" => EK::Index(Box::new(me), arg()),
                "__contains__" => EK::Cmp(arg(), vec![(CmpOp::In, me)]),
                "__eq__" => EK::Cmp(Box::new(me), vec![(CmpOp::Eq, *arg())]),
                "__lt__" => EK::Cmp(Box::new(me), vec![(CmpOp::Lt, *arg())]),
                _ => EK::Bin(BinOp::Add, Box::new(me), arg()),
            };
            let r = self.expr(fx, &mk_expr(e, sp), want)?;
            return Ok(self.wrap_pre(pre, r));
        }
        let int = |v: i64| te(TX::Int(v as i128), INT, sp);
        let ostr = self.t.opt(STR);
        let none_str = te(TX::None, ostr, sp);
        let ls = self.t.list(STR);
        let op = |o: &'static str, recv: TE, a: Vec<TE>, t: Ty| {
            let mut v = vec![recv];
            v.extend(a);
            te(TX::Op(o, v), t, sp)
        };
        match &kind {
            TyK::Str => {
                let simple: Option<(&'static str, Ty)> = match m {
                    "upper" => Some(("str.upper", STR)),
                    "lower" => Some(("str.lower", STR)),
                    "title" => Some(("str.title", STR)),
                    "capitalize" => Some(("str.capitalize", STR)),
                    "splitlines" => Some(("str.splitlines", ls)),
                    "encode" => Some(("str.encode", self.t.list(U8))),
                    "isdigit" => Some(("str.isdigit", BOOL)),
                    "isnumeric" | "isdecimal" => return self.prelude_method(fx, &format!("_str_{m}"), recv, args, want, sp),
                    "isalpha" => Some(("str.isalpha", BOOL)),
                    "isalnum" => Some(("str.isalnum", BOOL)),
                    "isspace" => Some(("str.isspace", BOOL)),
                    "isupper" => Some(("str.isupper", BOOL)),
                    "islower" => Some(("str.islower", BOOL)),
                    _ => None,
                };
                if let Some((o, t)) = simple {
                    let utf8 = |a: &Arg| matches!(&a.value.kind, EK::Str(s) if matches!(s.to_ascii_lowercase().as_str(), "utf-8" | "utf8"));
                    if m == "splitlines" && !args.is_empty() {
                        return self.prelude_method(fx, "_str_splitlines", recv, args, want, sp);
                    }
                    if m == "encode" && !args.is_empty() {
                        if args.len() > 1 || !utf8(&args[0]) {
                            return self.prelude_method(fx, "_str_encode_as", recv, args, want, sp);
                        }
                    } else {
                        self.sig(fx, m, args, &[], sp)?;
                    }
                    return Ok(op(o, recv, vec![], t));
                }
                // the forms with a range: s.find(x, start, end)
                if (args.len() > 1 && matches!(m, "rfind" | "index" | "count" | "startswith" | "endswith")) || (args.len() > 2 && m == "find") || m == "rindex" {
                    return self.prelude_method(fx, &format!("_str_{m}"), recv, args, want, sp);
                }
                let (o, ps, t): (&'static str, Vec<(&str, Ty, Option<TE>)>, Ty) = match m {
                    "strip" => ("str.strip", vec![("chars", ostr, Some(none_str))], STR),
                    "lstrip" => ("str.lstrip", vec![("chars", ostr, Some(none_str))], STR),
                    "rstrip" => ("str.rstrip", vec![("chars", ostr, Some(none_str))], STR),
                    "split" => ("str.split", vec![("sep", ostr, Some(none_str)), ("maxsplit", INT, Some(int(-1)))], ls),
                    "replace" => ("str.replace", vec![("old", STR, None), ("new", STR, None), ("count", INT, Some(int(-1)))], STR),
                    "find" => ("str.find", vec![("sub", STR, None), ("start", INT, Some(int(0)))], INT),
                    "rfind" => ("str.rfind", vec![("sub", STR, None)], INT),
                    "index" => ("str.index", vec![("sub", STR, None)], INT),
                    "count" => ("str.count", vec![("sub", STR, None)], INT),
                    "ljust" => ("str.ljust", vec![("width", INT, None), ("fill", STR, Some(te(TX::Str(" ".into()), STR, sp)))], STR),
                    "rjust" => ("str.rjust", vec![("width", INT, None), ("fill", STR, Some(te(TX::Str(" ".into()), STR, sp)))], STR),
                    "center" => ("str.center", vec![("width", INT, None), ("fill", STR, Some(te(TX::Str(" ".into()), STR, sp)))], STR),
                    "zfill" => ("str.zfill", vec![("width", INT, None)], STR),
                    "removeprefix" => ("str.removeprefix", vec![("prefix", STR, None)], STR),
                    "removesuffix" => ("str.removesuffix", vec![("suffix", STR, None)], STR),
                    "startswith" | "endswith" => {
                        let o = if m == "startswith" { "str.startswith" } else { "str.endswith" };
                        if let [Arg { value: Expr { kind: EK::Tuple(alts), .. }, name: None, .. }] = args {
                            return self.with_temp(fx, recv, |c, fx, s| {
                                let mut all = vec![];
                                for a in alts {
                                    let v = c.value(fx, a, Some(STR))?;
                                    all.push(c.coerce(fx, v, STR, "this prefix")?);
                                }
                                // the whole tuple is evaluated before the first comparison
                                let mut pre = vec![];
                                if !all.iter().skip(1).all(super::stmts::sure) {
                                    all = c.in_turn(fx, all, &mut pre)?;
                                }
                                let r = all.into_iter().fold(te(TX::Bool(false), BOOL, sp), |acc, v| te(TX::Or(bx(acc), bx(te(TX::Op(o, vec![s.clone(), v]), BOOL, sp))), BOOL, sp));
                                Ok(c.wrap_pre(pre, r))
                            });
                        }
                        (o, vec![("prefix", STR, None)], BOOL)
                    }
                    "join" => {
                        let it = arg0(args, m, sp)?;
                        let v = if self.lazy(it) { self.list_of(fx, it, sp)? } else { self.value(fx, it, None)? };
                        let v = if self.is_py(v.ty) { self.coerce(fx, v, ls, "the strings to join")? } else { v };
                        let v = if matches!(self.t.k(v.ty), TyK::List(_)) { v } else { self.to_list(fx, v, sp)? };
                        let t = self.element_of(&v)?;
                        if self.is_json(t) {
                            // " ".join(data["words"]): every element has to be a text
                            let (mut pre, names) = (vec![], fx.names.clone());
                            let (s, l) = (self.bind(fx, recv, &mut pre)?, self.bind(fx, v, &mut pre)?);
                            let r = self.template(fx, "s.join([x.as_str() for x in l])", &[("s", s), ("l", l)], None, sp)?;
                            fx.names = names;
                            return Ok(self.wrap_pre(pre, r));
                        }
                        if !self.t.unify(t, STR) {
                            return Err(Error::new(it.span, format!("join() needs strings, not {}", self.t.show(t))).hint("convert first: \", \".join(str(x) for x in xs)"));
                        }
                        return Ok(op("str.join", recv, vec![v], STR));
                    }
                    "format" => return self.format_method(fx, recv, args, sp),
                    "partition" | "rsplit" | "swapcase" | "casefold" | "rpartition" | "expandtabs" | "isidentifier" | "isascii" | "istitle" | "isprintable" => return self.prelude_method(fx, &format!("_str_{m}"), recv, args, want, sp),
                    _ => return Err(self.no_method(&recv, m, sp)),
                };
                let a = self.sig(fx, m, args, &ps, sp)?;
                Ok(op(o, recv, a, t))
            }
            TyK::List(t) => {
                let (t, lt) = (*t, recv.ty);
                let (o, ps, r): (&'static str, Vec<(&str, Ty, Option<TE>)>, Ty) = match m {
                    "append" => ("list.append", vec![("item", t, None)], UNIT),
                    "insert" => ("list.insert", vec![("index", INT, None), ("item", t, None)], UNIT),
                    "clear" => ("list.clear", vec![], UNIT),
                    "reverse" => ("list.reverse", vec![], UNIT),
                    "copy" => ("list.copy", vec![], lt),
                    "reserve" => ("list.reserve", vec![("n", INT, None)], UNIT),
                    "pop" => if args.is_empty() { ("list.pop", vec![], t) } else { ("list.pop_at", vec![("index", INT, None)], t) },
                    "remove" | "count" | "index" => {
                        self.need(Need::Eq, t, sp);
                        if m == "index" {
                            self.need(Need::Show, t, sp);
                            if self.holds_objects(t) {
                                // the exception shows the object, which may be code of the program
                                return self.prelude_method(fx, "_list_index", recv, args, want, sp);
                            }
                        }
                        match m {
                            "remove" => ("list.remove", vec![("item", t, None)], UNIT),
                            "count" => ("list.count", vec![("item", t, None)], INT),
                            _ => ("list.index", vec![("item", t, None), ("start", INT, Some(int(0)))], INT),
                        }
                    }
                    "decode" => {
                        if self.t.sh(t) != U8 {
                            return err(sp, "only list[u8] can be decoded");
                        }
                        // decode(encoding="utf-8", errors="strict"): both must be known while compiling
                        let (pos, kw) = self.kwargs(args, &["encoding", "errors"], m)?;
                        let text = |n: usize, k: &str| pos.get(n).copied().or(kw.get(k).copied()).map(|e| match &e.kind {
                            EK::Str(s) => Ok(s.to_lowercase()),
                            _ => err(e.span, format!("the {k} of decode() must be a literal")),
                        });
                        if let Some(e) = text(0, "encoding").transpose()? {
                            if !matches!(e.as_str(), "utf-8" | "utf8" | "utf_8") {
                                return err(sp, format!("decode() knows only UTF-8, not '{e}'"));
                            }
                        }
                        let o = match text(1, "errors").transpose()?.as_deref() {
                            None | Some("strict") => "bytes.decode",
                            Some("replace") => "bytes.decode_lossy",
                            Some(e) => return err(sp, format!("decode() supports errors='strict' and 'replace', not '{e}'")),
                        };
                        return Ok(op(o, recv, vec![], STR));
                    }
                    "join" if self.t.sh(t) == U8 => {
                        // b", ".join(parts)
                        let it = arg0(args, m, sp)?.clone();
                        let mut pre = vec![];
                        let names = fx.names.clone();
                        let sep = self.bind(fx, recv, &mut pre)?;
                        let it = if self.lazy(&it) { it } else {
                            let w = self.t.list(lt);
                            let v = self.value(fx, &it, Some(w))?;
                            self.bind(fx, v, &mut pre)?
                        };
                        let src = "_out = sep[:0]\n_first = True\nfor _p in it:\n    if not _first: _out.extend(sep)\n    _out.extend(_p)\n    _first = False\n_out";
                        let r = self.template(fx, src, &[("sep", sep), ("it", it)], None, sp)?;
                        fx.leave_names(names);
                        return Ok(self.wrap_pre(pre, r));
                    }
                    "extend" => {
                        let it = arg0(args, m, sp)?;
                        let v = if self.lazy(it) { self.list_of(fx, it, sp)? } else {
                            let v = self.value(fx, it, Some(lt))?;
                            if matches!(self.t.k(v.ty), TyK::List(_)) { v } else { self.to_list(fx, v, sp)? }
                        };
                        // ids.extend(data): the bytes as ints
                        let v = if self.t.sh(t) == U8 { v } else { self.byte_values(fx, v.clone(), "[int(_x) for _x in it]", sp)?.unwrap_or(v) };
                        let v = self.ints_as_bytes(fx, t, &v)?.unwrap_or(v);
                        let v = match self.convert(Some(fx), v, lt)? {
                            Ok(v) => v,
                            Err(v) if self.widen_place(fx, &recv, None, v.ty)? => self.stand_in(lt, sp)?,
                            Err(v) => self.coerce(fx, v, lt, "extend()")?,
                        };
                        return Ok(op("list.extend", recv, vec![v], UNIT));
                    }
                    "sort" => {
                        let (pos, kw) = self.kwargs(args, &["key", "reverse"], m)?;
                        if !pos.is_empty() {
                            return err(sp, "sort() takes only key= and reverse=");
                        }
                        let mut rev = te(TX::Bool(false), BOOL, sp);
                        let reverse = |c: &mut Self, fx: &mut Fx, e: &Expr| {
                            let v = c.value(fx, e, Some(BOOL))?;
                            c.coerce(fx, v, BOOL, "'reverse'")
                        };
                        if kw.get("key").is_none_or(|k| matches!(k.kind, EK::None)) {
                            if let Some(e) = kw.get("reverse") {
                                rev = reverse(self, fx, e)?;
                            }
                            self.need(Need::Less, t, sp);
                            return Ok(op("list.sort", recv, vec![rev], UNIT));
                        }
                        let mut pre = vec![];
                        let names = fx.names.clone();
                        let l = self.bind(fx, recv, &mut pre)?;
                        // both arguments, in the order of the call, before the keys of the elements
                        let mut f = None;
                        for a in args {
                            if a.name.as_deref() == Some("key") {
                                f = Some(self.key_arg(fx, &a.value, true, &mut pre)?);
                            } else {
                                let v = reverse(self, fx, &a.value)?;
                                rev = self.in_turn(fx, vec![v], &mut pre)?.pop().unwrap();
                            }
                        }
                        // one element has no key that something could be compared with
                        let get = matches!(&kw["key"].kind, EK::Attr(_, m) if m == "get");
                        let ks = self.template(fx, if get { "_n = len(it)\n[f(it[_i]) for _i in range(_n if _n > 1 else 0)]" } else { "_n = len(it)\n[f(it[_i]) for _i in range(_n)]" }, &[("f", f.unwrap()), ("it", l.clone())], None, sp)?;
                        let kt = self.element_of(&ks)?;
                        self.need(Need::Less, kt, sp);
                        let l = self.expr(fx, &l, None)?;
                        fx.leave_names(names);
                        let many = te(TX::Cmp(CmpOp::Gt, bx(op("len", l.clone(), vec![], INT)), bx(int(1))), BOOL, sp);
                        let sort = op("list.sort_by", l, vec![ks, rev], UNIT);
                        if get {
                            pre.push(TS { k: SX::If(many, vec![TS { k: SX::Expr(sort), sp }], vec![]), sp });
                            return Ok(self.wrap_pre(pre, te(TX::None, UNIT, sp)));
                        }
                        return Ok(self.wrap_pre(pre, sort));
                    }
                    "push" | "add" => return Err(self.no_method(&recv, m, sp).hint("use .append(x)")),
                    _ => return Err(self.no_method(&recv, m, sp)),
                };
                let stores = matches!(m, "append" | "insert");
                let a = self.sig_of(fx, if stores { Some(&recv) } else { None }, m, args, &ps, sp)?;
                Ok(op(o, recv, a, r))
            }
            TyK::Dict(k, v) => {
                let (k, v, dt) = (*k, *v, recv.ty);
                self.need(Need::Hash, k, sp);
                match m {
                    "get" => {
                        if args.len() == 2 {
                            // counts.get(k, 0.5): the values stay whole numbers, the result is a float
                            let whole = self.t.is_int(v);
                            let none = matches!(args[1].value.kind, EK::None) || matches!(&args[1].value.kind, EK::Name(n) if fx.names.get(n).is_some_and(|l| matches!(fx.known.get(l), Some(TX::None))));
                            if whole && !none && !matches!(args[1].value.kind, EK::Int(_)) {
                                let saved = fx.flow.clone();
                                let d = self.value(fx, &args[1].value, None)?;
                                if self.t.is_float(d.ty) {
                                    let mut pre = vec![];
                                    let names = fx.names.clone();
                                    self.t.settle(v);
                                    let a = self.sig(fx, m, &args[..1], &[("key", k, None)], sp)?;
                                    let r = self.t.opt(v);
                                    let (a, d) = self.with_default(fx, [recv].into_iter().chain(a).collect(), d, &mut pre)?;
                                    let found = self.bind(fx, te(TX::Op("dict.get", a), r, sp), &mut pre)?;
                                    let d = self.bind(fx, d, &mut pre)?;
                                    let r = self.template(fx, "float(r) if r is not None else d", &[("r", found), ("d", d)], None, sp)?;
                                    fx.leave_names(names);
                                    return Ok(self.wrap_pre(pre, r));
                                }
                                fx.flow = saved;
                            }
                            // a default that is optional itself gives an optional result
                            let d = self.value(fx, &args[1].value, Some(v))?;
                            if let (TyK::Opt(x), false) = (self.t.k(d.ty).clone(), matches!(d.k, TX::None) || matches!(self.t.k(v), TyK::Opt(_))) {
                                if self.t.can_unify(x, v) {
                                    self.t.unify(x, v);
                                    let a = self.sig(fx, m, &args[..1], &[("key", k, None)], sp)?;
                                    let r = self.t.opt(v);
                                    let mut pre = vec![];
                                    let (a, d) = self.with_default(fx, [recv].into_iter().chain(a).collect(), d, &mut pre)?;
                                    let found = te(TX::Op("dict.get", a), r, sp);
                                    return Ok(self.wrap_pre(pre, te(TX::Coalesce(bx(found), bx(d)), r, sp)));
                                }
                            }
                            let a = self.sig(fx, m, args, &[("key", k, None), ("default", v, None)], sp);
                            if let Ok(a) = a {
                                return Ok(op("dict.get_or", recv, a, v));
                            }
                            if !none {
                                a?;
                            }
                        }
                        let a = self.sig(fx, m, &args[..args.len().min(1)], &[("key", k, None)], sp)?;
                        let r = self.t.opt(v);
                        Ok(op("dict.get", recv, a, r))
                    }
                    "keys" | "values" | "items" => {
                        self.sig(fx, m, args, &[], sp)?;
                        let (o, e) = match m {
                            "keys" => ("dict.keys", k),
                            "values" => ("dict.values", v),
                            _ => ("dict.items", self.t.mk(TyK::Tuple(vec![k, v]))),
                        };
                        let r = self.t.list(e);
                        Ok(op(o, recv, vec![], r))
                    }
                    "pop" => {
                        if args.len() == 2 && matches!(args[1].value.kind, EK::None) && !matches!(self.t.k(v), TyK::Opt(_)) {
                            let a = self.sig(fx, m, &args[..1], &[("key", k, None)], sp)?;
                            let r = self.t.opt(v);
                            return Ok(op("dict.pop_opt", recv, a, r));
                        }
                        if args.len() == 2 {
                            let d = self.value(fx, &args[1].value, Some(v))?;
                            if self.wider_number(v, d.ty)? {
                                let key = self.sig(fx, m, &args[..1], &[("key", k, None)], sp)?;
                                let r = self.t.opt(v);
                                return self.or_wider(fx, "dict.pop_opt", [recv].into_iter().chain(key).collect(), r, d, sp);
                            }
                            let a = self.sig(fx, m, args, &[("key", k, None), ("default", v, None)], sp)?;
                            return Ok(op("dict.pop_or", recv, a, v));
                        }
                        let a = self.sig(fx, m, args, &[("key", k, None)], sp)?;
                        Ok(op("dict.pop", recv, a, v))
                    }
                    "popitem" => {
                        self.sig(fx, m, args, &[], sp)?;
                        let r = self.t.mk(TyK::Tuple(vec![k, v]));
                        Ok(op("dict.popitem", recv, vec![], r))
                    }
                    // for collections.OrderedDict
                    "_pop_first" => {
                        self.sig(fx, m, args, &[], sp)?;
                        let r = self.t.mk(TyK::Tuple(vec![k, v]));
                        Ok(op("dict.popfirst", recv, vec![], r))
                    }
                    "_entry" => {
                        let a = self.sig(fx, m, args, &[("key", k, None)], sp)?;
                        Ok(op("dict.entry", recv, a, INT))
                    }
                    "_value" => {
                        let a = self.sig(fx, m, args, &[("entry", INT, None)], sp)?;
                        Ok(op("dict.value", recv, a, v))
                    }
                    "_move" => {
                        let a = self.sig(fx, m, args, &[("key", k, None), ("last", BOOL, None)], sp)?;
                        Ok(op("dict.move", recv, a, UNIT))
                    }
                    "setdefault" => {
                        let a = self.sig_of(fx, Some(&recv), m, args, &[("key", k, None), ("default", v, None)], sp)?;
                        Ok(op("dict.setdefault", recv, a, v))
                    }
                    "update" => {
                        let a = self.sig(fx, m, args, &[("other", dt, None)], sp)?;
                        Ok(op("dict.update", recv, a, UNIT))
                    }
                    "clear" => {
                        self.sig(fx, m, args, &[], sp)?;
                        Ok(op("dict.clear", recv, vec![], UNIT))
                    }
                    "copy" => {
                        self.sig(fx, m, args, &[], sp)?;
                        Ok(op("dict.copy", recv, vec![], dt))
                    }
                    "has_key" | "contains" => Err(self.no_method(&recv, m, sp).hint("use 'key in d'")),
                    _ => Err(self.no_method(&recv, m, sp)),
                }
            }
            TyK::Set(t) => {
                let (t, st) = (*t, recv.ty);
                self.need(Need::Hash, t, sp);
                let (o, ps, r): (&'static str, Vec<(&str, Ty, Option<TE>)>, Ty) = match m {
                    "add" => ("set.add", vec![("item", t, None)], UNIT),
                    "remove" => ("set.remove", vec![("item", t, None)], UNIT),
                    "discard" => ("set.discard", vec![("item", t, None)], UNIT),
                    "pop" => ("set.pop", vec![], t),
                    "clear" => ("set.clear", vec![], UNIT),
                    "copy" => ("set.copy", vec![], st),
                    "union" | "intersection" | "difference" | "symmetric_difference" | "issubset" | "issuperset" | "isdisjoint" | "update" => {
                        let it = arg0(args, m, sp)?;
                        let other = if self.lazy(it) { self.template(fx, "{_x for _x in it}", &[("it", it.clone())], None, sp)? } else {
                            let v = self.value(fx, it, None)?;
                            if matches!(self.t.k(v.ty), TyK::Set(_)) { v } else {
                                let mut pre = vec![];
                                let b = self.bind(fx, v, &mut pre)?;
                                let r = self.template(fx, "{_x for _x in it}", &[("it", b)], None, sp)?;
                                self.wrap_pre(pre, r)
                            }
                        };
                        let other = self.coerce(fx, other, st, &format!("{m}()"))?;
                        let (o, r) = match m {
                            "union" => ("set.union", st),
                            "intersection" => ("set.intersection", st),
                            "difference" => ("set.difference", st),
                            "symmetric_difference" => ("set.symmetric_difference", st),
                            "issubset" => ("set.issubset", BOOL),
                            "issuperset" => ("set.issuperset", BOOL),
                            "isdisjoint" => ("set.isdisjoint", BOOL),
                            _ => ("set.update", UNIT),
                        };
                        return Ok(op(o, recv, vec![other], r));
                    }
                    "difference_update" | "intersection_update" | "symmetric_difference_update" => return self.prelude_method(fx, &format!("_set_{m}"), recv, args, want, sp),
                    "append" => return Err(self.no_method(&recv, m, sp).hint("use .add(x)")),
                    _ => return Err(self.no_method(&recv, m, sp)),
                };
                let a = self.sig_of(fx, if m == "add" { Some(&recv) } else { None }, m, args, &ps, sp)?;
                Ok(op(o, recv, a, r))
            }
            TyK::File => {
                let bytes = self.t.list(U8);
                if let ("write", [Arg { name: None, star: false, value }]) = (m, args) {
                    // f.write(b"...") as in Python
                    let v = self.value(fx, value, Some(STR))?;
                    if self.t.resolve(v.ty) == self.t.resolve(bytes) {
                        return Ok(op("file.write_bytes", recv, vec![v], UNIT));
                    }
                }
                let (o, ps, r): (&'static str, Vec<(&str, Ty, Option<TE>)>, Ty) = match m {
                    "read" => ("file.read", vec![("n", INT, Some(int(-1)))], STR),
                    "readline" => ("file.readline", vec![], STR),
                    "readlines" => ("file.readlines", vec![], ls),
                    "write" => ("file.write", vec![("text", STR, None)], INT),
                    "writelines" => return self.prelude_method(fx, "_file_writelines", recv, args, want, sp),
                    "read_bytes" => ("file.read_bytes", vec![("n", INT, Some(int(-1)))], bytes),
                    "write_bytes" => ("file.write_bytes", vec![("data", bytes, None)], UNIT),
                    "flush" => ("file.flush", vec![], UNIT),
                    "close" | "__exit__" => ("file.close", vec![], UNIT),
                    "__enter__" => return Ok(recv),
                    _ => return Err(self.no_method(&recv, m, sp)),
                };
                let a = self.sig(fx, m, args, &ps, sp)?;
                Ok(op(o, recv, a, r))
            }
            TyK::Task(t) => match m {
                "join" => {
                    self.sig(fx, m, args, &[], sp)?;
                    self.uses_threads = true; // the runtime needs the function even if the program never starts a task
                    Ok(op("task.join", recv, vec![], *t))
                }
                "done" => {
                    self.sig(fx, m, args, &[], sp)?;
                    self.uses_threads = true;
                    Ok(op("task.done", recv, vec![], BOOL))
                }
                _ => Err(self.no_method(&recv, m, sp)),
            },
            TyK::Chan(t) => match m {
                "send" => {
                    let a = self.sig(fx, m, args, &[("value", *t, None)], sp)?;
                    Ok(op("chan.send", recv, a, UNIT))
                }
                "recv" => {
                    self.sig(fx, m, args, &[], sp)?;
                    let r = self.t.opt(*t);
                    Ok(op("chan.recv", recv, vec![], r))
                }
                // None when nothing is waiting
                "try_recv" => {
                    self.sig(fx, m, args, &[], sp)?;
                    let r = self.t.opt(*t);
                    Ok(op("chan.try", recv, vec![], r))
                }
                "close" => {
                    self.sig(fx, m, args, &[], sp)?;
                    Ok(op("chan.close", recv, vec![], UNIT))
                }
                _ => Err(self.no_method(&recv, m, sp)),
            },
            TyK::Iter(_) if matches!(m, "close" | "throw") => self.prelude_method(fx, &format!("_iter_{m}"), recv, args, want, sp),
            TyK::Iter(t) if m == "__next__" => Ok(op("next", recv, vec![], *t)),
            TyK::Iter(_) if m == "__iter__" => Ok(recv),
            TyK::Int(_) | TyK::Var(_) if self.t.is_int(recv.ty) && matches!(m, "bit_length" | "bit_count") => {
                let r = if *self.t.k(recv.ty) == TyK::Int(IntK::U64) { recv } else { self.coerce(fx, recv, INT, m)? };
                Ok(op(if m == "bit_length" { "int.bit_length" } else { "int.bit_count" }, r, vec![], INT))
            }
            TyK::F64 if m == "is_integer" => Ok(op("float.is_integer", recv, vec![], BOOL)),
            TyK::Tuple(ts) if matches!((m, args), ("count" | "index", [Arg { name: None, star: false, .. }])) => {
                // the elements that can be equal to the value, with their places
                let ts = ts.clone();
                let x = self.value(fx, &args[0].value, None)?;
                let none = matches!(x.k, TX::None);
                let mut fits = vec![];
                for (i, t) in ts.iter().enumerate() {
                    if if none { matches!(self.t.k(*t), TyK::Opt(_)) || self.is_json(*t) } else { self.may_equal(x.ty, *t)? } {
                        fits.push(i);
                    }
                }
                let mut pre = vec![];
                let names = fx.names.clone();
                let it = self.bind(fx, recv, &mut pre)?;
                let x = if none { mk_expr(EK::None, sp) } else { self.bind(fx, x, &mut pre)? };
                let same = if none { "is None" } else { "== x" };
                let src = if m == "count" {
                    ["0".to_string()].into_iter().chain(fits.iter().map(|i| format!("(1 if it[{i}] {same} else 0)"))).collect::<Vec<_>>().join(" + ")
                } else {
                    fits.iter().map(|i| format!("{i} if it[{i}] {same} else ")).collect::<String>() + "no()"
                };
                fx.uneven += 1;
                let r = self.template(fx, &src, &[("it", it), ("x", x), ("no", name_expr("!_not_in_tuple", sp))], None, sp);
                fx.uneven -= 1;
                let r = r?;
                fx.leave_names(names);
                Ok(self.wrap_pre(pre, r))
            }
            TyK::Opt(_) => match self.given(fx, &recv, Use::Attr(m)) {
                Some(v) => self.any_method(fx, v, m, args, want, sp), // of any type: d.get("a").decode()
                None => Err(Error::new(sp, format!("this value may be None, so '.{m}()' is not safe"))
                    .hint(format!("check 'if x is not None:' first, or use 'x?.{m}()' or 'x!.{m}()'"))),
            },
            TyK::Var(_) if self.t.is_var(recv.ty) => Err(self.no_infer(recv.ty, recv.sp, "this value")),
            _ => Err(self.no_method(&recv, m, sp)),
        }
    }

    /// Calls a one-argument builtin method on evaluated values.
    pub fn method_call_or_builtin(&mut self, fx: &mut Fx, recv: TE, m: &str, arg: TE, sp: Span) -> Res<TE> {
        let mut pre = vec![];
        let names = fx.names.clone();
        let a = self.bind(fx, arg, &mut pre)?;
        let r = self.builtin_method(fx, recv, m, &[Arg { name: None, star: false, value: a }], None, sp)?;
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    fn no_method(&self, recv: &TE, m: &str, sp: Span) -> Error {
        let e = Error::new(sp, format!("{} has no method '{m}'", self.t.show(recv.ty)));
        let names: Vec<String> = method_names(self.t.k(recv.ty)).iter().map(|s| s.to_string()).collect();
        match super::exprs::closest(m, &names) {
            Some(c) => e.hint(format!("did you mean '{c}'?")),
            None => e,
        }
    }

    /// Methods implemented in Cypra in the prelude: `recv` becomes the first argument.
    pub fn prelude_method(&mut self, fx: &mut Fx, f: &str, recv: TE, args: &[Arg], want: Option<Ty>, sp: Span) -> Res<TE> {
        let Some(Sym::Func(d)) = self.modules[self.prelude].names.get(f).cloned() else { panic!("prelude lacks {f}") };
        let mut a = vec![CallArg { name: None, star: false, sp, v: AV::Te(recv) }];
        a.extend(ast_args(args));
        self.call_def(fx, &d, self.prelude, None, a, want, sp)
    }
}
