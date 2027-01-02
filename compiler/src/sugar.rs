//! Python's ways to define classes that Cypra writes differently: enum.Enum, namedtuple, typing.NamedTuple and the options of @dataclass.
//! They become ordinary classes with a few methods written in Cypra.
use crate::ast::*;
use crate::diag::*;
use crate::parser::Parser;
use std::rc::Rc;

/// The last part of a dotted name: `enum.Enum` is `Enum`.
pub fn dotted(e: &Expr) -> Option<String> {
    match &e.kind {
        EK::Name(n) => Some(n.clone()),
        EK::Attr(b, n) => Some(format!("{}.{n}", dotted(b)?)),
        _ => None,
    }
}
fn ex(kind: EK, span: Span) -> Expr {
    Expr { kind, span }
}
fn name(n: &str, sp: Span) -> Expr {
    ex(EK::Name(n.to_string()), sp)
}
fn st(kind: SK, span: Span) -> Stmt {
    Stmt { kind, span }
}
pub fn is_enum_base(t: &TypeExpr) -> Option<&str> {
    match &t.kind {
        TK::Name(n, a) if a.is_empty() => {
            let n = n.strip_prefix("enum.").unwrap_or(n);
            matches!(n, "Enum" | "IntEnum" | "StrEnum" | "IntFlag" | "Flag").then_some(n)
        }
        _ => None,
    }
}

/// Functions written in Cypra, for the methods of a class at `span`.
fn methods(src: &str, span: Span) -> Vec<Rc<FuncDef>> {
    let stmts = Parser::at_place(src, span).unwrap_or_else(|e| panic!("bad template: {} in\n{src}", e.msg));
    let mut out = vec![];
    for s in stmts {
        if let SK::Def(f) = s.kind {
            out.push(f);
        }
    }
    out
}
fn add(c: &mut ClassDef, fs: Vec<Rc<FuncDef>>) {
    for f in fs {
        if !c.methods.iter().any(|m| m.name == f.name) {
            c.methods.push(f);
        }
    }
}
/// @cached_property: `f` calculates the value when the property is read for the first time, a hidden field keeps it.
pub fn cached_property(c: &mut ClassDef, f: Rc<FuncDef>) -> Rc<FuncDef> {
    let (n, sp) = (f.name.clone(), f.span);
    let opts = FieldOpts { init: false, repr: false, compare: false, by_name: false, each: false };
    let field = |name: String, d: EK| Field { name, ty: None, default: Some(ex(d, sp)), span: sp, opts, shared: false, typed: false };
    c.fields.push(field(format!("_have_{n}"), EK::None));
    c.methods.push(Rc::new(FuncDef { name: format!("_make_{n}"), decorators: vec![], ..(*f).clone() }));
    // a value that may be None itself does not say whether it is known
    let (test, mark) = if f.ret.as_ref().is_some_and(|t| !matches!(&t.kind, TK::Opt(_))) { (String::new(), String::new()) } else {
        c.fields.push(field(format!("_have_{n}_"), EK::Bool(false)));
        (format!("        if __optional(self._make_{n}()):\n            if self._have_{n}_: return None\n"), format!("        if __optional(self._make_{n}()): self._have_{n}_ = True\n"))
    };
    let src = format!("@property\ndef {n}(self):\n    v = self._have_{n}\n    if v is None:\n{test}        v = self._make_{n}()\n        self._have_{n} = v\n{mark}    return v\n");
    methods(&src, sp).remove(0)
}
/// A method without annotations that gives one value for each member.
fn by_member(c: &ClassDef, n: &str, vals: Vec<Expr>, property: bool) -> Rc<FuncDef> {
    let sp = c.span;
    let cases = c.variants.iter().zip(vals).map(|(v, x)| Case { pat: Pat { kind: PK::Name(v.name.clone()), span: v.span }, guard: None, body: vec![st(SK::Return(Some(x)), v.span)] }).collect();
    let me = Param { name: "self".into(), ty: None, default: None, star: false, only: 0, span: sp };
    Rc::new(FuncDef {
        name: n.to_string(), tparams: vec![], params: vec![me], ret: None, body: Some(vec![st(SK::Match(name("self", sp), cases), sp)]),
        decorators: if property { vec![("property".into(), sp)] } else { vec![] }, is_gen: false, is_lambda: false, ext: None, span: sp,
    })
}

/// `class Color(Enum): RED = 1`
pub fn finish_enum(c: &mut ClassDef, base: &str, mixed: bool) -> Res<()> {
    let sp = c.span;
    // a second name for a value stands for the first one
    let (mut keep, mut vals): (Vec<Variant>, Vec<Expr>) = (vec![], vec![]);
    let mut next = 1;
    for (v, x) in std::mem::take(&mut c.variants).into_iter().zip(std::mem::take(&mut c.values)) {
        let auto = matches!(&x.kind, EK::Call(f, a) if a.is_empty() && matches!(dotted(f).as_deref(), Some("auto" | "enum.auto")));
        let x = if auto {
            if base == "StrEnum" { ex(EK::Str(v.name.to_lowercase()), x.span) } else { ex(EK::Int(next), x.span) }
        } else {
            x
        };
        if let EK::Int(n) = x.kind {
            next = if base.ends_with("Flag") { (n + 1).next_power_of_two() } else { n + 1 };
        }
        keep.push(v);
        vals.push(x);
    }
    c.variants = keep;
    if c.variants.is_empty() {
        return Ok(());
    }
    let names = c.variants.iter().map(|v| ex(EK::Str(v.name.clone()), v.span)).collect();
    add(c, vec![by_member(c, "name", names, true), by_member(c, "value", vals.clone(), true)]);
    let me = c.name.clone();
    // Color(1) and Color["RED"]
    let find = |fname: &str, keys: Vec<Expr>, c: &ClassDef, fail: &str| {
        let mut f = (*methods(&format!("@staticmethod\ndef {fname}(v):\n    {fail}"), sp)[0]).clone();
        let tests: Vec<Stmt> = c.variants.iter().zip(keys).map(|(v, k)| {
            let test = ex(EK::Cmp(Box::new(name("v", sp)), vec![(CmpOp::Eq, k)]), sp);
            st(SK::If(test, vec![st(SK::Return(Some(ex(EK::Attr(Box::new(name(&me, sp)), v.name.clone()), sp))), sp)], vec![]), sp)
        }).collect();
        f.body.as_mut().unwrap().splice(0..0, tests);
        Rc::new(f)
    };
    let strs = c.variants.iter().map(|v| ex(EK::Str(v.name.clone()), v.span)).collect();
    let by_value = find("_from_value", vals, c, &format!("raise ValueError(f\"{{v!r}} is not a valid {}\")", c.name));
    let by_name = find("_from_name", strs, c, "raise KeyError(v)");
    add(c, vec![by_value, by_name]);
    let numbers = base == "IntEnum" || base == "IntFlag";
    let plain = base == "StrEnum" || numbers;
    let mut src = format!("def __repr__(self): return f\"<{}.{{self.name}}: {{self.value!r}}>\"\n", c.name);
    src += &if plain { "def __str__(self): return str(self.value)\n".to_string() } else { format!("def __str__(self): return \"{}.\" + self.name\n", c.name) };
    if plain || mixed {
        src += "def _is_plain(self): return True\n"; // for json: the value stands for the member
    } else {
        src += "def _is_member(self): return True\n"; // and here it does not
    }
    if numbers {
        src += "def __int__(self): return int(self.value)\ndef __index__(self): return int(self.value)\ndef __format__(self, spec): return format(int(self.value), spec)\ndef __hash__(self): return hash(int(self.value))\n";
        for (n, op) in [("eq", "=="), ("ne", "!="), ("lt", "<"), ("le", "<="), ("gt", ">"), ("ge", ">="), ("add", "+"), ("sub", "-"), ("mul", "*"), ("floordiv", "//"), ("mod", "%"), ("truediv", "/")] {
            src += &format!("def __{n}__(self, o): return int(self.value) {op} int(o)\n");
        }
        src += "def __radd__(self, o): return int(o) + int(self.value)\ndef __rsub__(self, o): return int(o) - int(self.value)\ndef __rmul__(self, o): return int(o) * int(self.value)\n";
    }
    if base == "StrEnum" {
        src += "def __eq__(self, o): return str(self.value) == str(o)\ndef __hash__(self): return hash(str(self.value))\ndef __add__(self, o): return str(self.value) + o\n";
    }
    add(c, methods(&src, sp));
    Ok(())
}

/// Methods that @dataclass writes.
pub fn finish_data(c: &mut ClassDef) {
    let (Some(d), sp) = (c.data, c.span) else { return };
    let mut src = String::new();
    if d.eq {
        src += "def __eq__(self, other): return __data_eq(self, other)\n";
        if d.frozen {
            src += "def __hash__(self): return __data_hash(self)\n";
        }
    }
    if d.order {
        for (n, op) in [("lt", "<"), ("le", "<="), ("gt", ">"), ("ge", ">=")] {
            src += &format!("def __{n}__(self, other): return __fields(self) {op} __fields(other)\n");
        }
    }
    add(c, methods(&src, sp));
}

/// Methods that @total_ordering derives from __eq__ and the one of the four that the class has, with the same calls as in Python.
pub fn finish_order(c: &mut ClassDef) {
    let Some(root) = ["lt", "le", "gt", "ge"].into_iter().find(|n| c.methods.iter().any(|m| m.name == format!("__{n}__"))) else { return };
    let src: &[(&str, &str)] = match root {
        "lt" => &[("gt", "not self < other and self != other"), ("le", "self < other or self == other"), ("ge", "not self < other")],
        "le" => &[("ge", "not self <= other or self == other"), ("lt", "self <= other and self != other"), ("gt", "not self <= other")],
        "gt" => &[("lt", "not self > other and self != other"), ("ge", "self > other or self == other"), ("le", "not self > other")],
        _ => &[("le", "not self >= other or self == other"), ("gt", "self >= other and self != other"), ("lt", "not self >= other")],
    };
    let src: String = src.iter().map(|(n, e)| format!("def __{n}__(self, other): return {e}\n")).collect();
    add(c, methods(&src, c.span));
}

/// Python evaluates `n = START * 2` in a class body once, when it makes the class. A field with a default value evaluates it for every object, which is the same as long
/// as nothing in it can change. Otherwise a variable of the module keeps the value. (What is no field but belongs to the class, see check/attrs.rs, is kept once anyway.)
/// A field with a type gets its value anew for every object in Cypra; only in a program of Python (`python`) it does not.
pub fn once_defaults(stmts: Vec<Stmt>, python: bool) -> Vec<Stmt> {
    use crate::check::syntax;
    use std::collections::{HashMap, HashSet};
    fn needs(e: &Expr, vars: &HashMap<String, u32>) -> bool {
        match &e.kind {
            EK::Name(n) => vars.get(n).is_some_and(|k| *k > 1),
            EK::Attr(..) | EK::Index(..) => {
                let mut root = e;
                while let EK::Attr(b, _) | EK::Index(b, _) = &root.kind {
                    root = b;
                }
                matches!(&root.kind, EK::Name(n) if vars.contains_key(n))
            }
            EK::Call(f, a) => !matches!(dotted(f).as_deref(), Some("float" | "int" | "str" | "bool")) || a.iter().any(|x| needs(&x.value, vars)),
            EK::Un(_, a) | EK::Paren(a) => needs(a, vars),
            EK::Bin(_, a, b) => needs(a, vars) || needs(b, vars),
            EK::Tuple(v) => v.iter().any(|x| needs(x, vars)),
            _ => false,
        }
    }
    if !stmts.iter().any(|s| matches!(&s.kind, SK::Class(_))) {
        return stmts;
    }
    let mut vars: HashMap<String, u32> = HashMap::new();
    syntax::bindings(&stmts, &mut |n| *vars.entry(n.to_string()).or_default() += 1);
    syntax::globals_of_functions(&stmts, &mut |n| *vars.entry(n.to_string()).or_default() += 2);
    for s in &stmts {
        if let SK::Def(f) = &s.kind {
            vars.remove(&f.name);
        }
    }
    // attributes that something assigns to an object
    let mut set: HashSet<String> = HashSet::new();
    fn all(b: &[Stmt], set: &mut HashSet<String>) {
        syntax::changed(b, set);
        for s in b {
            match &s.kind {
                SK::Def(f) | SK::Test(_, f) => all(f.body.as_deref().unwrap_or(&[]), set),
                SK::Class(c) => c.methods.iter().for_each(|m| all(m.body.as_deref().unwrap_or(&[]), set)),
                _ => {
                    let mut subs: Vec<&[Stmt]> = vec![];
                    syntax::each_part(s, &mut |_| {}, &mut |b| subs.push(b));
                    subs.into_iter().for_each(|b| all(b, set));
                }
            }
        }
    }
    all(&stmts, &mut set);
    let mut out = vec![];
    for mut s in stmts {
        let SK::Class(c) = &mut s.kind else {
            out.push(s);
            continue;
        };
        let (mut before, mut behind) = (vec![], vec![]);
        if c.tparams.is_empty() && (c.kind == ClassKind::Class || c.data.is_some() || c.named) {
            let mut new = (**c).clone();
            for f in new.fields.iter_mut().filter(|f| !f.shared && !f.opts.each) {
                let assigned = set.contains(&format!(".{}", f.name));
                let Some(d) = f.default.as_mut().filter(|d| if f.typed { python } else { assigned || crate::check::attrs::constant(d) }).filter(|d| needs(d, &vars)) else { continue };
                let once = name(&format!("{}${}", c.name, f.name), d.span);
                let first = if syntax::uses_name(d, &c.name) { &mut behind } else { &mut before };
                let value = std::mem::replace(d, once.clone());
                first.push(st(match &f.ty {
                    Some(t) => SK::AnnAssign(once, t.clone(), Some(value)),
                    None => SK::Assign(vec![once], value),
                }, f.span));
            }
            if before.len() + behind.len() > 0 {
                *c = Rc::new(new);
            }
        }
        out.extend(before);
        out.push(s);
        out.extend(behind);
    }
    out
}

/// A named tuple: a struct with the fields in order.
pub fn finish_named(c: &mut ClassDef) {
    let sp = c.span;
    c.named = true;
    c.kind = ClassKind::Struct;
    let mut src = String::new();
    for (n, op) in [("lt", "<"), ("le", "<="), ("gt", ">"), ("ge", ">=")] {
        src += &format!("def __{n}__(self, other): return __fields(self) {op} __fields(other)\n");
    }
    add(c, methods(&src, sp));
}

/// `Point = namedtuple("Point", "x y")`: the class it makes.
pub fn namedtuple(target: &Expr, value: &Expr) -> Res<Option<ClassDef>> {
    let (EK::Name(me), EK::Call(f, args)) = (&target.kind, &value.kind) else { return Ok(None) };
    let typed = match dotted(f).as_deref() {
        Some("namedtuple" | "collections.namedtuple") => false,
        Some("NamedTuple" | "typing.NamedTuple") => true,
        _ => return Ok(None),
    };
    let (Some(first), Some(list)) = (args.first(), args.get(1)) else { return Ok(None) };
    let title = match &first.value.kind {
        EK::Str(s) => s.clone(),
        _ => me.clone(),
    };
    let _ = title;
    let mut fields: Vec<Field> = vec![];
    let sp = value.span;
    let field = |n: &str, ty: Option<TypeExpr>, span: Span| Field { name: n.to_string(), ty, default: None, span, opts: FieldOpts::default(), shared: false, typed: true };
    match &list.value.kind {
        EK::Str(s) => fields.extend(s.replace(',', " ").split_whitespace().map(|n| field(n, None, sp))),
        EK::List(v) | EK::Tuple(v) => {
            for x in v {
                match &x.kind {
                    EK::Str(n) if !typed => fields.push(field(n, None, x.span)),
                    EK::Tuple(p) if typed && p.len() == 2 => {
                        let EK::Str(n) = &p[0].kind else { return err(x.span, "expected a field name") };
                        fields.push(field(n, crate::parser::expr_to_type(&p[1]), x.span));
                    }
                    _ => return err(x.span, "the field names of a named tuple must be literals"),
                }
            }
        }
        _ => return err(list.value.span, "the field names of a named tuple must be literals"),
    }
    if let Some(d) = args.iter().find(|a| a.name.as_deref() == Some("defaults")) {
        let (EK::List(v) | EK::Tuple(v)) = &d.value.kind else { return err(d.value.span, "the defaults of a named tuple must be a list") };
        let from = fields.len().saturating_sub(v.len());
        for (f, x) in fields[from..].iter_mut().zip(v) {
            f.default = Some(x.clone());
        }
    }
    let mut c = ClassDef::empty(me.clone(), ClassKind::Struct, target.span);
    c.fields = fields;
    finish_named(&mut c);
    Ok(Some(c))
}

/// `field(default_factory=list, repr=False)` of the module dataclasses.
pub fn data_field(f: &mut Field) {
    let Some(Expr { kind: EK::Call(g, args), span }) = &f.default else { return };
    if !matches!(dotted(g).as_deref(), Some("field" | "dataclasses.field")) {
        return;
    }
    let mut default = None;
    let mut opts = FieldOpts::default();
    for a in args {
        let no = matches!(a.value.kind, EK::Bool(false));
        match a.name.as_deref() {
            Some("default") => default = Some(a.value.clone()),
            Some("default_factory") => {
                opts.each = true;
                default = Some(match &a.value.kind {
                    EK::Lambda(l) if l.params.is_empty() => match &l.body.as_deref() {
                        Some([Stmt { kind: SK::Return(Some(x)), .. }]) => x.clone(),
                        _ => continue,
                    },
                    _ => ex(EK::Call(Box::new(a.value.clone()), vec![]), a.value.span),
                })
            }
            Some("init") => opts.init = !no,
            Some("repr") => opts.repr = !no,
            Some("compare") => opts.compare = !no,
            Some("kw_only") => opts.by_name = !no,
            _ => {}
        }
    }
    let _ = span;
    f.default = default;
    f.opts = opts;
}

/// Names of the class body that a default value mentions: `SIZE = WIDTH * 2`.
pub fn class_scope(e: &mut Expr, c: &ClassDef) {
    if let EK::Name(n) = &e.kind {
        if c.fields.iter().any(|f| f.name == *n && f.default.is_some()) {
            e.kind = EK::Attr(Box::new(name(&c.name, e.span)), n.clone());
        }
        return;
    }
    if matches!(e.kind, EK::Lambda(_) | EK::Comp { .. }) {
        return;
    }
    crate::check::syntax::each_expr_mut(e, &mut |x| class_scope(x, c));
}
