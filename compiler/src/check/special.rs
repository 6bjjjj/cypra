//! What an object does is decided by its class, not by the type of the variable that holds it. The call of an ordinary method that a subclass overrides is
//! virtual (classes.rs). This file does the same for everything else that a subclass may have and its base class lacks or has in another form: special methods
//! (`__eq__`, `__bool__`, `__radd__`), static and class methods, a property in place of a field, class attributes, hasattr and getattr.
//!
//! Each of these is a hidden method `$kind name`. Every class has a version of it: the method that the class has, or a line of Cypra written below that does
//! what Python does with an object without one. Hidden methods are asked for only where some subclass in the program makes a difference: all other code is
//! made as if this file did not exist.
use super::classes::Method;
use super::*;
use crate::parser::Parser;

pub const NAMES: [&str; 7] = ["__send", "__below", "__same", "__none", "__raw", "__of_class", "__over"];

/// The exceptions that the runtime raises, in the order of its numbers. A program that names none of them still gets their objects.
pub const RUNTIME_ERRORS: [&str; 29] = [
    "Exception", "ValueError", "IndexError", "KeyError", "TypeError", "ZeroDivisionError", "OverflowError", "NoneError", "OSError",
    "FileNotFoundError", "RuntimeError", "AssertionError", "MemoryError", "EOFError", "StopIteration", "SystemExit", "NameError", "UnboundLocalError", "AttributeError",
    "PermissionError", "FileExistsError", "IsADirectoryError", "NotADirectoryError", "ConnectionRefusedError", "ConnectionResetError", "BrokenPipeError", "TimeoutError",
    "UnicodeDecodeError", "KeyboardInterrupt",
];

/// What `attempt` puts back
struct Mark {
    insts: InstId,
    virts: usize,
    needs: usize,
    deferred: usize,
    late: usize,
    spawned: usize,
    par: usize,
    counter: u32,
    depth: u32,
    checking: usize,
    retyped: Vec<((String, u32), Ty)>,
    bound: Vec<(Option<Ty>, bool)>,
    hits: usize,
    asked: usize,
    news: HashMap<widen::Spot, widen::Kept>,
}

/// The kind of a hidden method and the name that it stands for
fn parts(name: &str) -> (&str, &str) {
    name[1..].split_once(' ').unwrap_or((&name[1..], ""))
}
/// The method that the other side is asked for: `a < b` is `b > a`, `a + b` is `b.__radd__(a)`
fn mirror(m: &str) -> String {
    match m {
        "__eq__" | "__ne__" => m.into(),
        "__lt__" => "__gt__".into(),
        "__gt__" => "__lt__".into(),
        "__le__" => "__ge__".into(),
        "__ge__" => "__le__".into(),
        _ => match m.strip_prefix("__r") {
            Some(x) if !matches!(x, "shift__") => format!("__{x}"),
            _ => format!("__r{}", &m[2..]),
        },
    }
}
fn compares(m: &str) -> bool {
    matches!(m, "__eq__" | "__ne__" | "__lt__" | "__le__" | "__gt__" | "__ge__")
}
/// The operator of a special method as Python's messages have it, `r` in front of the name or not
fn symbol(m: &str) -> &'static str {
    let m = m.trim_matches('_');
    const ALL: [(&str, &str); 19] = [("eq", "=="), ("ne", "!="), ("lt", "<"), ("le", "<="), ("gt", ">"), ("ge", ">="), ("add", "+"), ("sub", "-"), ("mul", "*"), ("truediv", "/"), ("floordiv", "//"),
        ("mod", "%"), ("pow", "** or pow()"), ("matmul", "@"), ("and", "&"), ("or", "|"), ("xor", "^"), ("lshift", "<<"), ("rshift", ">>")];
    ALL.iter().find(|x| x.0 == m).or(ALL.iter().find(|x| m.strip_prefix('r') == Some(x.0))).map_or("?", |x| x.1)
}
/// The names of the methods that decide about a hidden one
fn deciding(name: &str) -> Vec<&str> {
    match name {
        "__ne__" => vec!["__ne__", "__eq__"],
        _ => vec![name],
    }
}
/// `==` that @dataclass has written: both sides give the same answer
fn written_by_data(f: &FuncDef) -> bool {
    matches!(f.body.as_deref(), Some([Stmt { kind: SK::Return(Some(Expr { kind: EK::Call(g, _), .. })), .. }]) if matches!(&g.kind, EK::Name(n) if n == "__data_eq"))
}
/// Parameter `i` of a method takes any value, and the body starts with `name: type = value`. `why`: other objects are refused before, with what the compiler
/// said about them: Python would find out at the same place that they lack an attribute.
fn take_over(d: &mut FuncDef, i: usize, t: TypeExpr, why: Option<&str>) {
    let (sp, name) = (d.params[i].span, d.params[i].name.clone());
    let inner = format!("$a{i}");
    (d.params[i].name, d.params[i].ty) = (inner.clone(), None);
    let mut head = vec![];
    if let Some(why) = why {
        let args = [name_expr(&inner, sp), mk_expr(EK::Type(Box::new(t.clone())), sp)].map(|value| Arg { name: None, star: false, value }).to_vec();
        let fits = mk_expr(EK::Call(Box::new(name_expr("!isinstance", sp)), args), sp);
        let missing = why.split("has no attribute '").nth(1).and_then(|x| x.split('\'').next());
        let (class, text) = match missing {
            Some(n) => ("!AttributeError", format!("object has no attribute '{n}'")),
            None => ("!TypeError", format!("object does not fit {}()", d.name)),
        };
        let mut raise = crate::parser::parse_file(0, &format!("raise error(\"'\" + kind(x).__name__ + \"' {text}\")")).unwrap_or_default();
        let names = HashMap::from([("error".to_string(), name_expr(class, sp)), ("kind".to_string(), name_expr("!type", sp)), ("x".to_string(), name_expr(&inner, sp))]);
        syntax::rewrite_stmts(&mut raise, &names, &mut |n| n.to_string(), sp);
        head.push(Stmt { kind: SK::If(mk_expr(EK::Not(Box::new(fits)), sp), raise, vec![]), span: sp });
    }
    head.push(Stmt { kind: SK::AnnAssign(name_expr(&name, sp), t, Some(name_expr(&inner, sp))), span: sp });
    d.body = d.body.take().map(|b| head.into_iter().chain(b).collect());
}
/// The name of a method in a message
pub fn shown(name: &str) -> &str {
    if name.starts_with('$') && !name.starts_with("$into ") { Some(parts(name).1).filter(|n| !n.is_empty()).unwrap_or(parts(name).0) } else { name }
}

impl Checker {
    // ---------------------------------------------------------------- the classes of the program

    /// Every class with the classes that name it as a base
    fn kids(&self) -> Rc<Vec<Vec<u32>>> {
        if let Some(k) = self.kids_of.borrow().as_ref().filter(|k| k.len() == self.classes.len()) {
            return k.clone();
        }
        let mut all = vec![vec![]; self.classes.len()];
        for (i, e) in self.classes.iter().enumerate() {
            for b in &e.def.bases {
                if let TK::Name(n, _) = &b.kind {
                    if let Some(Sym::Class(p)) = self.lookup_dotted(e.module, n) {
                        if p as usize != i && !all[p as usize].contains(&(i as u32)) {
                            all[p as usize].push(i as u32);
                        }
                    }
                }
            }
        }
        let all = Rc::new(all);
        *self.kids_of.borrow_mut() = Some(all.clone());
        all
    }
    /// The classes below class `c`, without itself
    pub fn below(&self, c: u32) -> Vec<u32> {
        let kids = self.kids();
        let (mut out, mut k) = (kids[c as usize].clone(), 0);
        while k < out.len() {
            for x in &kids[out[k] as usize] {
                if *x != c && !out.contains(x) {
                    out.push(*x);
                }
            }
            k += 1;
        }
        out
    }
    /// Is class `a` the class `b` or below it?
    fn under(&self, a: u32, b: u32) -> bool {
        a == b || self.below(b).contains(&a)
    }
    fn defines(&self, c: u32, m: &str) -> Option<&Rc<FuncDef>> {
        self.class_def(c).methods.iter().find(|x| x.name == m)
    }
    /// The version of a method that class `c` has or inherits, by the definitions alone
    fn inherited(&self, c: u32, m: &str) -> Option<&Rc<FuncDef>> {
        let (mut todo, mut k) = (vec![c], 0);
        while k < todo.len() {
            let c = todo[k];
            if let Some(f) = self.defines(c, m) {
                return Some(f);
            }
            for b in &self.class_def(c).bases {
                if let TK::Name(n, _) = &b.kind {
                    if let Some(Sym::Class(p)) = self.lookup_dotted(self.classes[c as usize].module, n) {
                        if !todo.contains(&p) {
                            todo.push(p);
                        }
                    }
                }
            }
            k += 1;
        }
        None
    }
    fn has_any(&self, c: u32, m: &str) -> bool {
        deciding(m).iter().any(|n| self.inherited(c, n).is_some())
    }
    /// Does some class below `c` have a version of its own?
    pub fn below_defines(&self, c: u32, m: &str) -> bool {
        self.below(c).iter().any(|k| deciding(m).iter().any(|n| self.defines(*k, n).is_some()))
    }
    /// The class of an object behind a reference: a variable of this type may hold an object of a subclass
    pub fn object(&self, t: Ty) -> Option<u32> {
        self.adt(t).map(|x| x.0).filter(|c| matches!(self.class_def(*c).kind, ClassKind::Class | ClassKind::Trait))
    }
    /// Does class `c` do without method `m` while a class below it has one?
    pub fn only_below(&self, t: Ty, m: &str) -> bool {
        self.object(t).is_some_and(|c| !self.has_any(c, m) && self.below_defines(c, m))
    }

    /// Makes the exceptions of the runtime known that class `ty` stands for: their objects may turn up in a variable of this type
    pub fn runtime_errors(&mut self, ty: Ty) -> Res<()> {
        let Some((c, _)) = self.adt(ty) else { return Ok(()) };
        if !self.derives(c, self.prelude_class("BaseException")) {
            return Ok(());
        }
        for n in RUNTIME_ERRORS {
            let k = self.prelude_class(n);
            if self.derives(k, c) {
                let t = self.t.mk(TyK::Adt(k, vec![]));
                self.class_inst(t)?;
            }
        }
        Ok(())
    }

    // ---------------------------------------------------------------- hidden methods

    /// The version of the hidden method `name` for objects of class `ty`
    pub fn hidden(&mut self, ty: Ty, name: &str) -> Res<Option<Method>> {
        let ty = self.t.resolve(ty);
        let (kind, of) = parts(name);
        let class = self.adt(ty).map(|x| x.0).expect("class type");
        let (mut owner, own) = (self.top_class(ty)?, self.find_method(ty, of)?);
        let src = match kind {
            "left" | "right" => {
                if own.is_some() {
                    return Ok(own);
                }
                let has = |c: &mut Self, m: &str| Ok(c.find_method(ty, m)?.map(|m| m.owner));
                if let (true, Some(o)) = (of == "__ne__", has(self, "__eq__")?) {
                    owner = o;
                    "(self, o): return not __send('left __eq__', self, o)".to_string()
                } else if kind == "left" {
                    format!("(self, o): return __send('right {}', o, self)", mirror(of))
                } else {
                    // nobody has a method. `<=` and its relatives follow from `<` or `>`.
                    let (less, more) = (has(self, "__lt__")?, has(self, "__gt__")?);
                    let from = |m: &str, swap: bool| format!("(self, o): return not __send('left {m}', {})", if swap { "o, self" } else { "self, o" });
                    match (of, less, more) {
                        ("__eq__", ..) => "(self, o): return __same(self, o)".into(),
                        ("__ne__", ..) => "(self, o): return not __same(self, o)".into(),
                        ("__ge__", _, Some(o)) => { owner = o; from("__gt__", true) }
                        ("__ge__", Some(o), _) => { owner = o; from("__lt__", false) }
                        ("__le__", Some(o), _) => { owner = o; from("__lt__", true) }
                        ("__le__", _, Some(o)) => { owner = o; from("__gt__", false) }
                        _ if compares(of) => format!("(self, o): raise TypeError(\"'{}' not supported between instances of '\" + type(o).__name__ + \"' and '\" + type(self).__name__ + \"'\")", symbol(&mirror(of))),
                        _ => format!("(self, o): raise TypeError(\"unsupported operand type(s) for {}: '\" + type(o).__name__ + \"' and '\" + type(self).__name__ + \"'\")", symbol(of)),
                    }
                }
            }
            // the whole operator: an object of a subclass on the right side is asked first
            "first" => { owner = ty; format!("(self, o): return __send('right {0}', o, self) if __below(o, self, '{0}') else __send('left {of}', self, o)", mirror(of)) }
            "plain" => { owner = ty; format!("(self, o): return __send('left {of}', self, o)") }
            "none" => { owner = ty; "(self): return __send('left __eq__', self, __none(self))".into() }
            "bool" => match (self.find_method(ty, "__bool__")?, self.find_method(ty, "__len__")?) {
                (Some(m), _) => return Ok(Some(m)),
                (_, Some(m)) => { owner = m.owner; "(self): return len(self) != 0".into() }
                _ => "(self): return True".into(),
            },
            "hash" => match self.hashed_by(ty)? {
                Some(m) if m.def.name == "__hash__" => return Ok(Some(m)),
                Some(m) => { owner = m.owner; "(self): raise TypeError(\"unhashable type: '\" + type(self).__name__ + \"'\")".into() }
                None => "(self): return __raw(self, '$hash')".into(),
            },
            "hashed" => { owner = ty; "(self): return __send('hash', self)".into() }
            "format" => match self.find_method(ty, "__format__")? {
                Some(m) => return Ok(Some(m)),
                None => "(self, spec):\n    if spec != \"\": raise TypeError(\"unsupported format string passed to \" + type(self).__name__ + \".__format__\")\n    return str(self)".into(),
            },
            "in" => match (self.find_method(ty, "__contains__")?, self.find_method(ty, "__iter__")?) {
                (Some(m), _) => return Ok(Some(m)),
                (_, Some(m)) => { owner = m.owner; "(self, x):\n    for y in self:\n        if y == x: return True\n    return False".into() }
                _ => "(self, x): raise TypeError(\"argument of type '\" + type(self).__name__ + \"' is not iterable\")".into(),
            },
            "place" => match own {
                Some(m) => return Ok(Some(m)),
                None => {
                    let plain = format!("__{}", &of[3..]);
                    if let Some(m) = self.find_method(ty, &plain)? {
                        owner = m.owner;
                    }
                    format!("(self, o): return self {} o", if plain == "__pow__" { "**" } else { symbol(&plain) })
                }
            },
            // the static or class method of the class of the object
            "static" => match own {
                Some(m) if m.def.has_decorator("staticmethod") => return Ok(Some(self.through_object(class, ty, name, &m))),
                m => return Ok(m),
            },
            // an attribute, or a method that is called, of which only classes below know
            "any" => return Ok(match own {
                Some(m) if m.def.has_decorator("staticmethod") => Some(self.through_object(class, ty, name, &m)),
                Some(m) => Some(m),
                None => self.lacking(ty, name, of),
            }),
            "get" => { owner = ty; match self.property_first(ty, of)? {
                Some(m) => return Ok(Some(m)),
                None if self.has_name(ty, of)? => format!("(self): return __raw(self, '{of}')"),
                None => format!("(self): raise AttributeError(\"'\" + type(self).__name__ + \"' object has no attribute '{of}'\")"),
            } }
            "set" => { owner = ty; match self.property_first(ty, of)? {
                Some(_) => match self.find_method(ty, &format!("{of}.setter"))? {
                    Some(m) => return Ok(Some(m)),
                    None => format!("(self, v): raise AttributeError(\"property '{of}' of '\" + type(self).__name__ + \"' object has no setter\")"),
                },
                None => format!("(self, v): self.{of} = v"),
            } }
            "has" => { owner = ty; if self.has_name(ty, of)? { format!("(self): return hasattr(self, '{of}')") } else { "(self): return False".into() } }
            "or" => { owner = ty; if self.has_name(ty, of)? { format!("(self, d): return getattr(self, '{of}', d)") } else { "(self, d): return d".into() } }
            "class" => { owner = ty; format!("(self): return __of_class(self, '{of}')") }
            _ => unreachable!("{name}"),
        };
        Ok(Some(Method { owner, def: self.line(name, &src)?, module: self.prelude }))
    }

    /// `def name(...)...` as a function of the prelude
    fn line(&mut self, name: &str, src: &str) -> Res<Rc<FuncDef>> {
        let key = format!("{name}{src}");
        if let Some(d) = self.lines.get(&key) {
            return Ok(d.clone());
        }
        let at = Span { file: self.modules[self.prelude].file, line: 0, col: 0, len: 0 };
        let Some(SK::Def(d)) = Parser::at_place(&format!("def f{src}\n"), at)?.into_iter().next().map(|s| s.kind) else { unreachable!() };
        let d = Rc::new(FuncDef { name: name.into(), ..(*d).clone() });
        self.lines.insert(key, d.clone());
        Ok(d)
    }
    /// The class from which `ty` and its relatives come: one version for all that have nothing of their own
    fn top_class(&mut self, ty: Ty) -> Res<Ty> {
        let mut at = ty;
        while let Some(p) = { let i = self.class_inst(at)?; self.class_insts[i].parent } {
            at = p;
        }
        Ok(at)
    }
    /// The method that decides about the hash of an object: `__hash__`, or an `__eq__` in the same class or below it, which takes the hash away
    fn hashed_by(&mut self, ty: Ty) -> Res<Option<Method>> {
        let mut at = Some(ty);
        while let Some(t) = at {
            let (c, _) = self.adt(t).unwrap();
            if let Some(d) = self.defines(c, "__hash__").or(self.defines(c, "__eq__")) {
                return Ok(Some(Method { owner: t, def: d.clone(), module: self.classes[c as usize].module }));
            }
            let i = self.class_inst(t)?;
            at = self.class_insts[i].parent;
        }
        Ok(match self.find_method(ty, "__hash__")? { None => self.find_method(ty, "__eq__")?, m => m })
    }
    /// The property that class `ty` has under a name that a class above it uses for a field or class attribute
    pub fn property_first(&mut self, ty: Ty, n: &str) -> Res<Option<Method>> {
        let mut at = Some(ty);
        while let Some(t) = at {
            let Some((c, _)) = self.adt(t) else { break };
            if let Some(d) = self.defines(c, n) {
                return Ok(d.has_decorator("property").then(|| Method { owner: t, def: d.clone(), module: self.classes[c as usize].module }));
            }
            if self.class_def(c).fields.iter().any(|f| f.name == n) {
                break;
            }
            let i = self.class_inst(t)?;
            at = self.class_insts[i].parent;
        }
        Ok(None)
    }
    pub fn has_name(&mut self, ty: Ty, n: &str) -> Res<bool> {
        let (c, _) = self.adt(ty).unwrap();
        let ci = self.class_inst(ty)?;
        if self.class_insts[ci].fields.iter().any(|f| f.name == n) || self.find_method(ty, n)?.is_some() {
            return Ok(true);
        }
        let shared = self.class_vars();
        Ok((0..self.classes.len() as u32).any(|k| shared.contains(&(k, n.to_string())) && self.derives(c, k)))
    }
    /// A method that calls the static method `m` as a method of class `class`
    fn through_object(&mut self, class: u32, ty: Ty, name: &str, m: &Method) -> Method {
        let key = format!("{name} {class} {}", def_key(&m.def));
        let def = match self.lines.get(&key) {
            Some(d) => d.clone(),
            None => {
                let sp = m.def.span;
                let me = Param { name: "$me".into(), ty: None, default: None, star: false, only: 0, span: sp };
                let args = m.def.params.iter().map(|p| Arg { name: (p.only == 2).then(|| p.name.clone()), star: false, value: name_expr(&p.name, sp) }).collect();
                let f = mk_expr(EK::Attr(Box::new(name_expr(&format!("$class{class}"), sp)), m.def.name.clone()), sp);
                let call = mk_expr(EK::Call(Box::new(f), args), sp);
                let d = Rc::new(FuncDef {
                    name: name.into(), params: std::iter::once(me).chain(m.def.params.clone()).collect(), body: Some(vec![Stmt { kind: SK::Return(Some(call)), span: sp }]), decorators: vec![],
                    is_gen: false, ..(*m.def).clone()
                });
                self.lines.insert(key, d.clone());
                d
            }
        };
        Method { owner: ty, def, module: m.module }
    }
    /// The version of a method for the classes that lack it: some class below has it, and what follows depends on the object
    fn lacking(&mut self, ty: Ty, name: &str, of: &str) -> Option<Method> {
        let (c, _) = self.adt(ty)?;
        let mut top = c;
        while let Some(b) = self.base_of(top) {
            top = b;
        }
        let k = self.below(top).into_iter().find(|k| self.defines(*k, of).is_some_and(|f| f.params.iter().all(|p| !p.star) && f.tparams.is_empty()))?;
        let (f, module) = (self.defines(k, of)?.clone(), self.classes[k as usize].module);
        let key = format!("{name} {}", def_key(&f));
        let def = match self.lines.get(&key) {
            Some(d) => d.clone(),
            None => {
                let raise = if of == "__call__" { "(self): raise TypeError(\"'\" + type(self).__name__ + \"' object is not callable\")".to_string() } else {
                    format!("(self): raise AttributeError(\"'\" + type(self).__name__ + \"' object has no attribute '{of}'\")")
                };
                let raise = self.line(name, &raise).ok()?;
                let mut params = f.params.clone();
                if f.has_decorator("staticmethod") {
                    params.insert(0, raise.params[0].clone());
                }
                let d = Rc::new(FuncDef { name: name.into(), params, ..(*raise).clone() });
                self.lines.insert(key, d.clone());
                d
            }
        };
        Some(Method { owner: ty, def, module })
    }

    /// The hidden method `name` of `recv` with these arguments. Its versions take the arguments as they are.
    pub fn send(&mut self, fx: &mut Fx, recv: TE, name: &str, args: Vec<TE>, sp: Span) -> Res<TE> {
        let args: Vec<TE> = args.into_iter().map(|mut a| { a.ty = self.t.settle(a.ty); a }).collect();
        let tys: Vec<Ty> = args.iter().map(|a| a.ty).collect();
        let Some(c) = self.object(recv.ty) else { return self.send_to_value(fx, recv, name, args, sp) };
        self.sync_globals(fx);
        let whole = matches!(parts(name).0, "first" | "plain" | "none" | "hashed");
        if whole || self.class_def(c).kind == ClassKind::Class && self.below(c).is_empty() {
            let m = self.hidden(recv.ty, name)?.expect("every class has one");
            let i = self.version(&m, tys, sp)?;
            self.note_par_call(fx, i, sp);
            let (ty, never) = (self.insts[i as usize].ret, self.insts[i as usize].raises);
            let mut a = vec![if self.t.resolve(recv.ty) == self.t.resolve(m.owner) { recv } else { te(TX::Cast(bx(recv), false), m.owner, sp) }];
            a.extend(args);
            let call = te(TX::Call(i, a), ty, sp);
            return Ok(if never && self.t.sh(ty) != NEVER { te(TX::Op("never", vec![call]), NEVER, sp) } else { call });
        }
        let given = (0..tys.len()).collect();
        let v = self.virtual_method(recv.ty, name, tys, given, sp)?;
        if fx.par.is_some() {
            let i: Vec<InstId> = self.virts[v as usize].impls.iter().map(|x| x.1).collect();
            i.into_iter().for_each(|i| self.par_calls.push((i, sp)));
        }
        let ty = self.virts[v as usize].ret;
        Ok(te(TX::CallVirt(v, std::iter::once(recv).chain(args).collect()), ty, sp))
    }
    /// The same when the value is no object behind a reference: None, a number, a struct
    fn send_to_value(&mut self, fx: &mut Fx, recv: TE, name: &str, args: Vec<TE>, sp: Span) -> Res<TE> {
        let (_, of) = parts(name);
        if let TyK::Opt(x) = *self.t.k(recv.ty) {
            if self.object(x).is_some() {
                let name = name.to_string();
                return self.with_temp(fx, recv, |c, fx, v| {
                    let none = te(TX::IsNone(bx(v.clone())), BOOL, sp);
                    let no = c.nothing_has(fx, v.clone(), &name, args.clone(), sp)?;
                    let yes = c.send(fx, te(TX::Unwrap(bx(v), false), x, sp), &name, args, sp)?;
                    let ty = yes.ty;
                    let no = if c.t.sh(no.ty) == NEVER { te(TX::Op("never", vec![no]), ty, sp) } else { no };
                    Ok(te(TX::Cond(bx(none), bx(no), bx(yes)), ty, sp))
                });
            }
        }
        if self.adt(recv.ty).is_some() && self.find_method(recv.ty, of)?.is_some() {
            return self.method_call_te(fx, recv, of, args, sp);
        }
        self.nothing_has(fx, recv, name, args, sp)
    }
    /// The right side is asked last and has no method for it
    fn nothing_has(&mut self, fx: &mut Fx, recv: TE, name: &str, args: Vec<TE>, sp: Span) -> Res<TE> {
        let of = parts(name).1;
        if matches!(of, "__eq__" | "__ne__") {
            return Ok(te(TX::Bool(of == "__ne__"), BOOL, sp));
        }
        let (a, b) = (args.first().map(|a| self.python_name(a.ty)).unwrap_or_default(), self.python_name(recv.ty));
        let text = if compares(of) { format!("'{}' not supported between instances of '{a}' and '{b}'", symbol(&mirror(of))) } else { format!("unsupported operand type(s) for {}: '{a}' and '{b}'", symbol(of)) };
        self.raises(fx, vec![], "TypeError", text, sp)
    }

    // ---------------------------------------------------------------- versions

    /// Checks something that may turn out not to fit. The error is given back and everything is as before; only a wider type that the program has to be checked
    /// again with goes on as an error.
    pub fn attempt<T>(&mut self, f: impl FnOnce(&mut Self) -> Res<T>) -> Res<Result<T, Error>> {
        let m = Mark {
            insts: self.insts.len() as InstId, virts: self.virts.len(), needs: self.needs.len(), deferred: self.deferred.len(), late: self.late_checks.len(), spawned: self.spawned.len(), par: self.par_calls.len(),
            counter: self.counter, depth: self.depth, checking: self.checking.len(), retyped: self.retyped.clone(), bound: self.t.vars.iter().map(|x| (x.bound, x.soft)).collect(), hits: self.hits.len(), asked: self.asked.len(), news: self.news.clone(),
        };
        let e = match f(self) {
            Ok(x) => return Ok(Ok(x)),
            Err(e) if e.msg == "restart" || e.infer => return Err(e),
            Err(e) => e,
        };
        self.t.vars.iter_mut().zip(m.bound).for_each(|(x, b)| (x.bound, x.soft) = b);
        self.hits.truncate(m.hits);
        self.asked.truncate(m.asked);
        self.needs.truncate(m.needs);
        self.deferred.truncate(m.deferred);
        self.late_checks.truncate(m.late);
        self.spawned.truncate(m.spawned);
        self.par_calls.truncate(m.par);
        self.checking.truncate(m.checking);
        (self.counter, self.depth, self.retyped, self.news) = (m.counter, m.depth, m.retyped, m.news);
        self.forget(m.insts, m.virts);
        Ok(Err(e))
    }
    /// The instances from `insts` on and the virtual calls from `virts` on are given up. A class that was met since then lacks its versions for the older
    /// calls: it gets them when it is met again.
    pub fn forget(&mut self, insts: InstId, virts: usize) {
        self.inst_map.retain(|_, i| *i < insts);
        self.insts[insts as usize..].iter_mut().for_each(|x| x.asked.clear());
        self.dunders.retain(|_, i| *i < insts);
        self.virts.truncate(virts);
        self.virt_map.retain(|_, v| (*v as usize) < virts);
        self.undecided.retain(|x| (x.0 as usize) < virts);
        let mut gone = vec![];
        for x in &mut self.virts {
            x.impls.retain(|(t, i)| {
                let keep = *i == u32::MAX || *i < insts;
                if !keep {
                    gone.push(*t);
                }
                keep
            });
        }
        for t in gone {
            let t = self.t.resolve(t);
            self.class_insts.iter_mut().filter(|c| self.t.resolve(c.ty) == t).for_each(|c| c.linked = false);
            self.class_map.remove(&t);
        }
    }

    /// An instance of method `m` for arguments of these types, which nobody has converted. A parameter may be written for objects of a subclass only
    /// (`def __gt__(self, o: "Rev")`), and code without types may use what only its own class has. The method runs as far as Python would run it:
    /// first the types are left out, then attributes are looked for in the object, and at last other objects are refused at the start.
    pub fn version(&mut self, m: &Method, params: Vec<Ty>, at: Span) -> Res<InstId> {
        let env = self.class_env(m.owner);
        let own = self.adt(m.owner).map(|x| x.0).filter(|c| self.class_def(*c).tparams.is_empty() && m.module != self.prelude);
        let mut open = (*m.def).clone();
        // (place, type) of the parameters that take their value over with a conversion, and of those whose code may fit a class below the given one only
        let (mut opened, mut up, mut close) = (false, vec![], vec![]);
        for (i, (p, want)) in m.def.params.iter().zip(std::iter::once(&m.owner).chain(&params)).enumerate().skip(1) {
            if let Some(t) = p.ty.as_ref().filter(|_| p.typed()) {
                let ty = self.resolve_type(t, m.module, &env)?;
                if self.t.can_unify(ty, *want) {
                    continue;
                }
                opened = true;
                if self.adt(ty).is_some() && self.adt(*want).is_some() && self.is_below(ty, *want)? {
                    open.params[i].ty = None;
                    close.push((i, t.clone()));
                } else {
                    // an int where a float belongs, or an object where one of its base class does
                    up.push((i, t.clone()));
                }
            } else if let (Some(c), Some((w, _))) = (own, self.adt(*want)) {
                if w != c && self.under(c, w) {
                    close.push((i, TypeExpr { kind: TK::Name(self.class_def(c).name.clone(), vec![]), span: p.span }));
                }
            }
        }
        for (i, t) in up {
            take_over(&mut open, i, t, None);
        }
        let make = |c: &mut Self, d: &Rc<FuncDef>| c.instantiate(None, d, m.module, Some(m.owner), None, params.clone(), HashMap::new(), at);
        let first = if opened { self.kept(&m.def, "open", open.clone(), &params) } else { m.def.clone() };
        let e = match self.attempt(|c| make(c, &first))? {
            Ok(i) => return Ok(i),
            Err(e) => e,
        };
        if !close.is_empty() || e.msg.contains("has no attribute") {
            // an attribute that the declared class lacks is looked for in the object
            let ask = FuncDef { decorators: m.def.decorators.iter().cloned().chain([("$asks".to_string(), m.def.span)]).collect(), ..open.clone() };
            let d = self.kept(&m.def, "ask", ask, &params);
            if let Ok(i) = self.attempt(|c| make(c, &d))? {
                return Ok(i);
            }
        }
        if !close.is_empty() {
            for (i, t) in close {
                take_over(&mut open, i, t, Some(&e.msg));
            }
            let d = self.kept(&m.def, "close", open, &params);
            if let Ok(i) = self.attempt(|c| make(c, &d))? {
                return Ok(i);
            }
        }
        if let ("first", of) = parts(&m.def.name) {
            // the two methods give values of different types: only one of them fits here
            let src = format!("(self, o):\n    if __below(o, self, '{0}'): raise TypeError(\"{0} of \" + type(o).__name__ + \" gives another type than {of} of \" + type(self).__name__)\n    return __send('left {of}', self, o)", mirror(of));
            let d = self.line(&m.def.name, &src)?;
            if let Ok(i) = self.attempt(|c| make(c, &d))? {
                return Ok(i);
            }
        }
        self.no_version(m, params, &e.msg, at)
    }
    /// The versions made for one definition stay the same object: instances are known by it
    fn kept(&mut self, def: &Rc<FuncDef>, how: &str, d: FuncDef, params: &[Ty]) -> Rc<FuncDef> {
        let key = format!("{how} {} {:?}", def_key(def), params.iter().map(|p| self.t.resolve(*p).0).collect::<Vec<_>>());
        self.lines.entry(key).or_insert_with(|| Rc::new(d)).clone()
    }
    /// The program compiles with a version that cannot be checked for these types: nobody can tell whether it ever runs. When it does, it says so.
    pub fn no_version(&mut self, m: &Method, params: Vec<Ty>, why: &str, at: Span) -> Res<InstId> {
        let text = format!("{} does not work for these types here: {why}", shown(&m.def.name)).replace('\\', "\\\\").replace('"', "\\\"").replace('\n', " ");
        let names: String = (0..params.len()).map(|i| format!(", a{i}")).collect();
        let d = self.line(&m.def.name, &format!("(self{names}): raise TypeError(\"{text}\")"))?;
        self.instantiate(None, &d, self.prelude, Some(m.owner), None, params, HashMap::new(), at)
    }

    // ---------------------------------------------------------------- operators

    /// `l op r` where the class of an object decides more than the types say; None: the types say it all.
    pub fn compare_objects(&mut self, fx: &mut Fx, op: CmpOp, l: &TE, r: &TE, sp: Span) -> Res<Option<TE>> {
        let m = match op {
            CmpOp::Eq => "__eq__",
            CmpOp::Ne => "__ne__",
            CmpOp::Lt => "__lt__",
            CmpOp::Le => "__le__",
            CmpOp::Gt => "__gt__",
            CmpOp::Ge => "__ge__",
            _ => return Ok(None),
        };
        let equal = matches!(op, CmpOp::Eq | CmpOp::Ne);
        // None == x asks x
        if equal && matches!(l.k, TX::None) && !matches!(r.k, TX::None) {
            return self.equals_none(fx, r.clone(), op == CmpOp::Ne, sp);
        }
        if equal && matches!(r.k, TX::None) {
            return self.equals_none(fx, l.clone(), op == CmpOp::Ne, sp);
        }
        let Some(a) = self.object(l.ty) else { return Ok(None) };
        let (opt, inner) = match *self.t.k(r.ty) {
            TyK::Opt(x) if equal => (true, x),
            _ => (false, r.ty),
        };
        let b = self.object(inner);
        if self.is_vartuple(l.ty).is_some() || self.is_named(l.ty) {
            return Ok(None);
        }
        let Some(name) = self.whole_operator(a, b, m) else { return Ok(None) };
        let ask = |c: &mut Self, fx: &mut Fx, l: TE, r: TE| -> Res<TE> {
            let v = c.send(fx, l, &name, vec![r], sp)?;
            if c.t.is_var(v.ty) {
                c.t.unify(v.ty, BOOL); // a comparison inside of itself
            }
            Ok(v)
        };
        if !opt {
            return ask(self, fx, l.clone(), r.clone()).map(Some);
        }
        let r = r.clone();
        self.with_temp(fx, l.clone(), |c, fx, l| {
            c.with_temp(fx, r, |c, fx, r| {
                let none = te(TX::IsNone(bx(r.clone())), BOOL, sp);
                let no = match c.equals_none(fx, l.clone(), op == CmpOp::Ne, sp)? {
                    Some(v) => v,
                    None => te(TX::Bool(op == CmpOp::Ne), BOOL, sp),
                };
                let yes = ask(c, fx, l, te(TX::Unwrap(bx(r), false), inner, sp))?;
                let yes = c.truthy(fx, yes)?;
                Ok(te(TX::Cond(bx(none), bx(no), bx(yes)), BOOL, sp))
            })
        }).map(Some)
    }
    /// The hidden method for `l op r` with objects of the classes `a` and `b` (None: no object); None: the method that the type has says it all
    fn whole_operator(&self, a: u32, b: Option<u32>, m: &str) -> Option<String> {
        let r = mirror(m);
        let has = self.has_any(a, m);
        // An object of a subclass on the right side comes first: with comparisons always, with other operators when it has a version of its own
        let first = b.is_some_and(|b| self.below(a).into_iter().any(|k| {
            (self.under(k, b) || !compares(m) && self.under(b, k))
                && if compares(m) { self.has_any(k, &r) && !(matches!(m, "__eq__" | "__ne__") && self.symmetric(a) && self.symmetric(b)) } else { self.defines(k, &r).is_some() }
        }));
        if first {
            return Some(format!("$first {m}"));
        }
        // (`a > b` of a class that has only __lt__ is `b < a` without any help)
        let plain = matches!(m, "__lt__" | "__le__" | "__gt__" | "__ge__") && self.has_any(a, &r) && !self.below_defines(a, &r);
        let other = || !plain && b.is_some_and(|b| self.has_any(b, &r) && compares(m) || !self.has_any(b, &r) && self.below_defines(b, &r));
        (!has && (self.below_defines(a, m) || other())).then(|| format!("$left {m}"))
    }
    /// Is every `==` of a class and of those below it one that @dataclass wrote?
    fn symmetric(&self, c: u32) -> bool {
        self.inherited(c, "__ne__").is_none() && self.inherited(c, "__eq__").is_none_or(|f| written_by_data(f))
            && self.below(c).into_iter().all(|k| self.defines(k, "__ne__").is_none() && self.defines(k, "__eq__").is_none_or(|f| written_by_data(f)))
    }
    /// `v == None` where a class has an `__eq__` for any object: only that knows the answer. None: it is no such class.
    pub fn equals_none(&mut self, fx: &mut Fx, v: TE, not: bool, sp: Span) -> Res<Option<TE>> {
        let (opt, ty) = match *self.t.k(v.ty) {
            TyK::Opt(x) => (true, x),
            _ => (false, v.ty),
        };
        if !self.asks_about_none(ty) {
            return Ok(None);
        }
        let ask = |c: &mut Self, fx: &mut Fx, v: TE| -> Res<TE> {
            let t = c.t.opt(ty);
            let r = c.send(fx, v, if not { "$left __ne__" } else { "$left __eq__" }, vec![te(TX::None, t, sp)], sp)?;
            if c.t.is_var(r.ty) {
                c.t.unify(r.ty, BOOL);
            }
            c.truthy(fx, r)
        };
        if !opt {
            return ask(self, fx, v).map(Some);
        }
        self.with_temp(fx, v, |c, fx, v| {
            let none = te(TX::IsNone(bx(v.clone())), BOOL, sp);
            let yes = ask(c, fx, te(TX::Unwrap(bx(v), false), ty, sp))?;
            Ok(te(TX::Cond(bx(none), bx(te(TX::Bool(!not), BOOL, sp)), bx(yes)), BOOL, sp))
        }).map(Some)
    }
    /// Has a class, or one below it, an `__eq__` whose parameter has no type, so that None may come in?
    pub fn asks_about_none(&self, t: Ty) -> bool {
        let Some(c) = self.object(t) else { return false };
        if self.modules[self.classes[c as usize].module].is_std {
            return false;
        }
        let open = |f: &Rc<FuncDef>| !written_by_data(f) && f.params.get(1).is_some_and(|p| !p.typed());
        let all: Vec<_> = self.inherited(c, "__eq__").into_iter().chain(self.below(c).into_iter().filter_map(|k| self.defines(k, "__eq__"))).collect();
        all.iter().any(|f| open(f)) && all.iter().all(|f| open(f) || written_by_data(f))
    }

    /// `x == y` for an element `y` of a tuple. The element is the left side, which the methods of a class can notice.
    pub fn equals_element(&mut self, fx: &mut Fx, x: TE, y: TE, sp: Span) -> Res<TE> {
        let by_program = |c: &Self, t: Ty| {
            let t = match *c.t.k(t) { TyK::Opt(x) => x, _ => t };
            c.object(t).is_some_and(|k| (c.has_any(k, "__eq__") || c.below_defines(k, "__eq__")) && !c.symmetric(k))
        };
        if by_program(self, x.ty) || by_program(self, y.ty) {
            let (l, r) = (y.clone(), x.clone());
            if let Ok(v) = self.attempt(|c| c.compare(fx, CmpOp::Eq, l, r, sp))? {
                return Ok(v);
            }
        }
        self.compare(fx, CmpOp::Eq, x, y, sp)
    }

    /// `l op r` of other operators, where the class of an object decides more than the types say
    pub fn operate_objects(&mut self, fx: &mut Fx, op: BinOp, l: &TE, r: &TE, sp: Span) -> Res<Option<TE>> {
        let Some(a) = self.object(l.ty) else { return Ok(None) };
        let m = format!("__{}__", op.dunder());
        let Some(name) = self.whole_operator(a, self.object(r.ty), &m) else { return Ok(None) };
        self.send(fx, l.clone(), &name, vec![r.clone()], sp).map(Some)
    }

    /// The hidden method behind a special method that generated code asks for (lists, dictionaries, sorting) when the type alone does not say which one it is
    pub fn hidden_dunder(&mut self, t: Ty, name: &str) -> Res<Option<String>> {
        let Some(c) = self.object(t) else { return Ok(None) };
        let own = self.below_defines(c, name);
        Ok(match name {
            "__eq__" | "__lt__" if own || self.has_any(c, name) => match self.whole_operator(c, Some(c), name) {
                Some(n) if n.starts_with("$first") => Some(n),
                _ => own.then(|| format!("$plain {name}")),
            },
            "__hash__" => {
                let taken = self.hashed_by(t)?.is_some_and(|m| m.def.name == "__eq__") && self.has_any(c, "__hash__");
                (taken || own || self.below_defines(c, "__eq__")).then(|| "$hashed".into())
            }
            _ => None,
        })
    }

    // ---------------------------------------------------------------- attributes

    /// Does a class below the type of the variable have a property where this class has a field?
    pub fn property_below(&self, t: Ty, n: &str) -> bool {
        self.object(t).is_some_and(|c| self.below(c).iter().any(|k| self.defines(*k, n).is_some_and(|f| f.has_decorator("property"))))
    }
    /// Does a class below give the name a value in its body?
    pub fn attribute_below(&self, t: Ty, n: &str) -> bool {
        self.object(t).is_some_and(|c| self.below(c).iter().any(|k| self.class_def(*k).fields.iter().any(|f| f.name == n && f.default.is_some())))
    }
    /// Does a class below have an attribute or method of this name?
    pub fn name_below(&self, t: Ty, n: &str) -> bool {
        self.object(t).is_some_and(|c| self.below(c).iter().any(|k| self.declares_name(*k, n)))
    }
    fn declares_name(&self, c: u32, n: &str) -> bool {
        let d = self.class_def(c);
        d.methods.iter().any(|m| m.name == n) || d.fields.iter().any(|f| f.name == n) || d.methods.iter().any(|m| late::stores_on_self(m, n))
    }
    /// Is this code a version of a hidden method, for objects of exactly one class?
    pub fn exact(&self, fx: &Fx) -> bool {
        matches!(self.insts[fx.inst as usize].def.name.split(' ').next(), Some("$get" | "$set" | "$has" | "$or" | "$class"))
    }

    /// `self.pet.name` after `isinstance(self.pet, Dog)`: another object may be there by now, so the class is looked at again. What every object of the declared
    /// class has is no question of that; and what only a Dog has is an attribute that the other object lacks.
    pub fn still(&mut self, v: TE, n: &str) -> Res<TE> {
        let TX::Cast(from, true) = &v.k else { return Ok(v) };
        let (Some(b), Some(c)) = (self.object(from.ty), self.object(v.ty)) else { return Ok(v) };
        let ci = self.class_inst(from.ty)?;
        if self.class_insts[ci].fields.iter().any(|f| f.name == n) {
            return Ok((**from).clone());
        }
        match (self.find_method(from.ty, n)?, self.find_method(v.ty, n)?) {
            (Some(p), Some(q)) if self.alike(from.ty, v.ty, &p, &q, n, v.sp)? => return Ok((**from).clone()),
            (None, _) if !self.below(b).into_iter().any(|k| !self.under(k, c) && self.declares_name(k, n)) => _ = self.casts.insert(v.sp, n.to_string()),
            _ => {}
        }
        Ok(v)
    }

    /// Do two versions of a method take the same and give the same type, so that a call for objects of class `a` can stand for one of the class `b` below it?
    fn alike(&mut self, a: Ty, b: Ty, p: &Method, q: &Method, n: &str, at: Span) -> Res<bool> {
        let over = self.adt(a).is_some_and(|(c, _)| self.is_virtual(c, n));
        if Rc::ptr_eq(&p.def, &q.def) && (p.def.ret.is_some() || !over) {
            return Ok(true);
        }
        if p.def.has_decorator("staticmethod") || q.def.has_decorator("staticmethod") || p.def.params.len() != q.def.params.len() {
            return Ok(false);
        }
        if let (Some(x), Some(y)) = (&p.def.ret, &q.def.ret) {
            let (i, j) = (self.class_env(p.owner), self.class_env(q.owner));
            let (x, y) = (self.resolve_type(x, p.module, &i)?, self.resolve_type(y, q.module, &j)?);
            return Ok(self.t.resolve(x) == self.t.resolve(y));
        }
        if p.def.params.len() != 1 {
            return Ok(false);
        }
        let found = self.attempt(|c| {
            let v = c.virtual_method(a, n, vec![], vec![], at)?;
            let w = if c.adt(b).is_some_and(|(k, _)| c.is_virtual(k, n)) { let w = c.virtual_method(b, n, vec![], vec![], at)?; c.virts[w as usize].ret } else {
                let i = c.instantiate(None, &q.def, q.module, Some(q.owner), None, vec![], HashMap::new(), at)?;
                c.insts[i as usize].ret
            };
            Ok((c.virts[v as usize].ret, w))
        })?;
        Ok(found.is_ok_and(|(x, y)| self.t.open_var(x).is_none() && self.t.resolve(x) == self.t.resolve(y)))
    }

    /// The name under which the flow remembers that `hasattr(x, "n")` or `callable(x)` was true
    pub fn fact_of(path: &str, n: &str) -> String {
        format!("{path}.?{n}")
    }
    /// Has the program just asked whether this object has the attribute? (See also `version`.)
    pub fn was_asked(&self, fx: &Fx, e: &Expr, n: &str) -> bool {
        self.insts[fx.inst as usize].def.has_decorator("$asks") || self.path(fx, e).is_some_and(|p| fx.flow.narrow.contains_key(&Self::fact_of(&p, n)))
    }

    /// Is this the version of a method that leaves it to the objects whether they have an attribute?
    pub fn asks(&self, fx: &Fx, t: Ty) -> bool {
        self.insts[fx.inst as usize].def.has_decorator("$asks") && self.object(t).is_some()
    }

    /// `type(x).n` for an attribute that the class body gives a value: that of the class, whatever the object has. None: it is no such attribute.
    pub fn of_class(&mut self, fx: &mut Fx, v: TE, n: &str, sp: Span) -> Res<Option<TE>> {
        let Some((c, _)) = self.adt(v.ty) else { return Ok(None) };
        let value = |k: &Checker, c: u32| k.class_def(c).fields.iter().any(|f| f.name == n && f.default.is_some());
        let mut at = Some(c);
        while let Some(k) = at {
            if value(self, k) || self.class_vars().contains(&(k, n.to_string())) {
                break;
            }
            at = self.base_of(k);
        }
        if at.is_none() {
            return Ok(None);
        }
        if !self.exact(fx) && self.object(v.ty).is_some_and(|c| self.below(c).iter().any(|k| value(self, *k))) {
            return self.send(fx, v, &format!("$class {n}"), vec![], sp).map(Some);
        }
        let r = match self.class_var(fx, c, n, sp)? {
            Some(x) => x,
            None => self.class_member(fx, c, n, None, sp)?,
        };
        Ok(Some(if matches!(v.k, TX::Local(_) | TX::Global { .. }) { r } else { self.wrap_pre(vec![TS { k: SX::Expr(v), sp }], r) }))
    }

    /// The functions that the lines above use
    pub fn hidden_builtin(&mut self, fx: &mut Fx, n: &str, args: &[Arg], sp: Span) -> Res<TE> {
        let word = |k: usize| match args.get(k).map(|a| &a.value.kind) {
            Some(EK::Str(s)) => s.clone(),
            _ => String::new(),
        };
        let (first, name) = if n == "__send" { (1, format!("${}", word(0))) } else { (0, word(args.len() - 1)) };
        let mut v = vec![];
        for a in args.iter().skip(first).filter(|a| !matches!(a.value.kind, EK::Str(_))) {
            v.push(self.value(fx, &a.value, None)?);
        }
        if v.is_empty() {
            return err(sp, format!("{n}() needs a value"));
        }
        let x = v.remove(0);
        match n {
            "__send" => self.send(fx, x, &name, v, sp),
            "__below" => {
                let a = v.remove(0);
                let known = self.object(x.ty).zip(self.object(a.ty)).is_some();
                Ok(if known { te(TX::Op("type.below", vec![x, a, te(TX::Str(name), STR, sp)]), BOOL, sp) } else { te(TX::Bool(false), BOOL, sp) })
            }
            "__same" => {
                let o = v.remove(0);
                Ok(match (self.object(x.ty).is_some() && self.object(o.ty).is_some(), self.join(x.ty, o.ty)?) {
                    (true, Some(t)) => te(TX::Cmp(CmpOp::Is, bx(self.coerce(fx, x, t, "this")?), bx(self.coerce(fx, o, t, "this")?)), BOOL, sp),
                    _ => te(TX::Bool(false), BOOL, sp),
                })
            }
            "__none" => {
                let t = self.t.opt(x.ty);
                Ok(te(TX::None, t, sp))
            }
            "__raw" if name == "$hash" => Ok(te(TX::Op("hash.id", vec![x]), INT, sp)),
            "__raw" => self.member(fx, x, &name, sp),
            "__of_class" => match self.of_class(fx, x, &name, sp)? {
                Some(r) => Ok(r),
                None => err(sp, format!("the class has no attribute '{name}'")),
            },
            // max() asks `x > best`, and with numbers and texts the loop looks like the one of min()
            _ => {
                let o = v.remove(0);
                if self.object(x.ty).is_some() { self.compare(fx, CmpOp::Gt, o, x, sp) } else { self.compare(fx, CmpOp::Lt, x, o, sp) }
            }
        }
    }
}
