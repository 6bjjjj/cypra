//! Parameters annotated with the bare word `Literal`: the function is specialised for the value that a call writes down.
//!
//!     def total(a, keepdims: Literal = False):
//!         if keepdims: return ...         # may have another type than the other result
//!
//! total(a, keepdims=True) calls a copy of the function without that parameter, with True in its place. Expressions of literals are
//! calculated and branches that cannot be taken are removed, also in the calls of the copy: `f(names[1:])` hands on a literal again.
//! An argument that is not a literal makes it an ordinary parameter without annotation; `__known(x)` tells the two apart.
//!
//! A parameter annotated with `Items` takes a list display as a tuple, because the length of a tuple is part of its type and its
//! elements may have different types: zeros([2, n]), writerow(["a", 1]). A dict display becomes a tuple of pairs.
//!
//! `__note(key, a)` remembers the type of an array under a literal key, `__noted(key)` is that type as a literal text such as "float64:2"
//! (element type and number of dimensions), or "". `__npy(path)` is the same for a .npy file that exists while the program is compiled.
//! A parameter `kwargs: Keywords` of a function with `**kw` takes a dict display apart: its entries become the keywords.
//! A parameter `x: Expected` receives a _Type[T] when the caller of the function wants a T, else None.
use super::calls::{CallArg, AV};
use super::*;
use std::cell::RefCell;

thread_local! {
    static NOTES: RefCell<HashMap<String, String>> = RefCell::new(HashMap::new());
}

impl Checker {
    /// `x: Expected`: adds the type that the caller wants to the arguments.
    pub fn expected_arg<'a>(&mut self, fx: &mut Fx, def: &Rc<FuncDef>, args: Vec<CallArg<'a>>, want: Option<Ty>, sp: Span) -> Res<Vec<CallArg<'a>>> {
        let Some(p) = def.params.iter().find(|p| p.marked("Expected")) else { return Ok(args) };
        let mut args = args;
        let v = match want.filter(|w| self.adt(*w).is_some() && self.t.open_var(*w).is_none()) {
            Some(w) => {
                let c = self.prelude_class("_Type");
                self.construct(fx, c, Some(vec![w]), vec![], None, sp)?
            }
            None => te(TX::None, self.t.var(sp, "literal None"), sp),
        };
        if matches!(v.k, TX::None) {
            return Ok(args); // the default value of the parameter
        }
        args.push(CallArg { name: Some(p.name.clone()), star: false, v: AV::Te(v), sp });
        Ok(args)
    }

    /// `__note(key, a)`
    pub fn note(&mut self, fx: &mut Fx, args: &[Arg], sp: Span) -> Res<TE> {
        for pair in args.chunks(2) {
            let [k, a] = pair else { break };
            let v = self.value(fx, &a.value, None)?;
            let key = literal_of(&k.value);
            let key = key.as_ref().and_then(text_of);
            let array = self.adt(v.ty).filter(|(c, ts)| ts.len() == 2 && self.class_def(*c).name == "ndarray");
            if let (Some(key), None) = (key, &array) {
                // any other type by its name; that of a function is "function"
                let name = if self.t.has_item(v.ty) || matches!(self.t.k(v.ty), TyK::Fn(..)) { "function".to_string() } else {
                    let t = match self.t.k(v.ty) {
                        TyK::Opt(x) => *x,
                        _ => v.ty,
                    };
                    self.t.settle(t);
                    if self.is_json(t) { "value".into() } else { self.t.show(t) }
                };
                NOTES.with(|m| m.borrow_mut().insert(key.to_string(), name));
            }
            if let (Some(key), Some((_, ts))) = (key, array) {
                if let [t, s] = ts[..] {
                    let n = match self.t.k(self.t.sh(s)) {
                        TyK::Tuple(v) => v.len(),
                        _ => 0,
                    };
                    let name = match self.t.show(t).as_str() {
                        "int" => "int64".to_string(),
                        "float" => "float64".into(),
                        "f32" => "float32".into(),
                        t => t.replace('u', "uint").replace("uintint", "uint").replace("i8", "int8").replace("i16", "int16").replace("i32", "int32"),
                    };
                    NOTES.with(|m| m.borrow_mut().insert(key.to_string(), format!("{name}:{n}")));
                }
            }
        }
        Ok(te(TX::None, UNIT, sp))
    }

    /// argparse.REMAINDER, or REMAINDER after `from argparse import REMAINDER`: the literal that a module of the library gives the name
    fn library_constant(&self, module: ModId, e: &Expr) -> Option<Expr> {
        self.constant_of(module, e, false)
    }
    /// The literal that `e`, the name of a variable of a module, always is: nothing else is ever assigned to it.
    pub fn module_constant(&self, module: ModId, e: &Expr) -> Option<Expr> {
        self.constant_of(module, e, true)
    }
    /// The same without the variables whose type is written: `SIZE: int = 4096` is an int
    pub fn plain_constant(&self, module: ModId, e: &Expr) -> Option<Expr> {
        let EK::Name(n) = &e.kind else { return None };
        let typed = self.modules[module].stmts.iter().any(|s| matches!(&s.kind, SK::AnnAssign(Expr { kind: EK::Name(x), .. }, ..) if x == n));
        if typed { None } else { self.module_constant(module, e) }
    }
    fn constant_of(&self, module: ModId, e: &Expr, any: bool) -> Option<Expr> {
        let (mut m, mut n) = match &e.kind {
            EK::Name(n) => (module, n),
            EK::Attr(x, n) => match &x.kind {
                EK::Name(x) => match self.modules[module].names.get(x)? {
                    Sym::Module(m) => (*m, n),
                    _ => return None,
                },
                _ => return None,
            },
            _ => return None,
        };
        let g = loop {
            match self.modules[m].names.get(n)? {
                Sym::Global(g) => break *g,
                Sym::Import(from, name) => (m, n) = (*from, name),
                _ => return None,
            }
        };
        let g = &self.globals[g as usize];
        let m = &self.modules[g.module];
        if !m.is_std {
            let mut n = 0;
            syntax::bindings(&m.stmts, &mut |x| n += (x == g.name) as u32);
            if !any || n != 1 || syntax::declares_global(&m.stmts, &g.name) {
                return None;
            }
        }
        m.stmts.iter().find_map(|s| match &s.kind {
            SK::Assign(t, v) if matches!(&t[..], [Expr { kind: EK::Name(n), .. }] if *n == g.name) => literal_of(v),
            SK::AnnAssign(Expr { kind: EK::Name(n), .. }, _, Some(v)) if any && *n == g.name => literal_of(v),
            _ => None,
        })
    }

    /// The version of `def` for the literals among these arguments, and the other arguments.
    pub fn literal_def<'a>(&mut self, module: ModId, def: &Rc<FuncDef>, skip: usize, args: Vec<CallArg<'a>>) -> (Rc<FuncDef>, Vec<CallArg<'a>>) {
        if !def.params.iter().any(|p| p.special()) {
            return (def.clone(), args);
        }
        let mut args = args;
        if let Some(p) = def.params.iter().find(|p| p.marked("Keywords")) {
            // Thread(target=f, kwargs={"x": 1}): the names are known, they go to the ** parameter of the function
            if let Some(i) = args.iter().position(|a| a.name.as_deref() == Some(&p.name)) {
                if let AV::Ast(Expr { kind: EK::Dict(v), .. }) = &args[i].v {
                    if v.iter().all(|(k, _)| matches!(k.kind, EK::Str(_))) {
                        let sp = args[i].sp;
                        let named: Vec<CallArg> = v.iter().map(|(k, x)| {
                            let EK::Str(k) = &k.kind else { unreachable!() };
                            CallArg { name: Some(format!("$kw:{k}")), star: false, v: AV::Ast(x), sp }
                        }).collect();
                        args.splice(i..i + 1, named);
                    }
                }
            }
        }
        let mut assigned = vec![];
        syntax::bindings(def.body.as_deref().unwrap_or(&[]), &mut |n| assigned.push(n.to_string()));
        let star = def.params.iter().position(|p| p.star).unwrap_or(usize::MAX);
        let mut known: Vec<(usize, Expr)> = vec![];
        let mut used: Vec<usize> = vec![];
        for (k, p) in def.params.iter().enumerate().skip(skip) {
            if !p.items() && (!p.literal() || assigned.contains(&p.name)) {
                continue;
            }
            let place = args.iter().position(|a| a.name.as_deref() == Some(&p.name)).or_else(|| {
                let i = k - skip;
                (k < star && p.only != 2 && i < args.len() && args[..=i].iter().all(|a| a.name.is_none() && !a.star)).then_some(i)
            });
            if p.items() {
                if let Some(AV::Ast(e)) = place.map(|i| &args[i].v) {
                    if let Some(e) = as_tuple(e) {
                        args[place.unwrap()].v = AV::Ast(Box::leak(Box::new(e)));
                    }
                }
                continue;
            }
            let v = match place {
                Some(i) => match &args[i].v {
                    AV::Ast(e) => literal_of(e).or_else(|| self.library_constant(module, e)),
                    AV::Te(t) => from_checked(t),
                    AV::If(..) | AV::Rest(_) => None,
                },
                None if args.iter().any(|a| a.star) && k < star => None,
                None => p.default.as_ref().and_then(literal_of),
            };
            if let Some(v) = v {
                known.push((k, v));
                used.extend(place);
            }
        }
        let key = (def_key(def), known.iter().map(|(k, v)| format!("{k}={}", shown(v))).collect::<Vec<_>>().join(","));
        let args = args.into_iter().enumerate().filter(|(i, _)| !used.contains(i)).map(|x| x.1).collect();
        if let Some((_, d)) = self.literals.get(&key) {
            return (d.clone(), args);
        }
        let mut d = (**def).clone();
        for p in d.params.iter_mut().filter(|p| p.special()) {
            p.ty = None;
        }
        let mut k = 0;
        d.params.retain(|_| {
            k += 1;
            !known.iter().any(|x| x.0 == k - 1)
        });
        if let Some(b) = &mut d.body {
            for (k, v) in &known {
                let name = &def.params[*k].name;
                for s in b.iter_mut() {
                    spread::walk_mut(s, name, &mut |e| {
                        if matches!(&e.kind, EK::Name(n) if n == name) {
                            e.kind = v.kind.clone();
                        }
                    });
                }
            }
            fold_block(b);
        }
        let d = Rc::new(d);
        self.literals.insert(key, (def.clone(), d.clone()));
        (d, args)
    }
}

/// A short list display as a tuple, a dict display as a tuple of pairs, and those inside of it, too.
fn as_tuple(e: &Expr) -> Option<Expr> {
    let inner = |x: &Expr| as_tuple(x).unwrap_or_else(|| x.clone());
    match &e.kind {
        EK::Dict(v) if v.len() <= 64 && !v.iter().any(|(k, x)| matches!(k.kind, EK::Star(_)) || matches!(x.kind, EK::Star(_))) => {
            Some(mk_expr(EK::Tuple(v.iter().map(|(k, x)| mk_expr(EK::Tuple(vec![k.clone(), inner(x)]), k.span)).collect()), e.span))
        }
        EK::List(v) if v.len() <= 64 && !v.iter().any(|x| matches!(x.kind, EK::Star(_))) => {
            Some(mk_expr(EK::Tuple(v.iter().map(inner).collect()), e.span))
        }
        _ => None,
    }
}

/// The value of an expression that consists of literals.
fn literal_of(e: &Expr) -> Option<Expr> {
    let mut e = e.clone();
    fold(&mut e);
    is_literal(&e).then_some(e)
}
fn from_checked(t: &TE) -> Option<Expr> {
    let kind = match &t.k {
        TX::Int(v) => return Some(int(*v, t.sp)),
        TX::Str(s) => EK::Str(s.clone()),
        TX::Bool(b) => EK::Bool(*b),
        TX::None => EK::None,
        _ => return None,
    };
    Some(mk_expr(kind, t.sp))
}
fn is_literal(e: &Expr) -> bool {
    match &e.kind {
        EK::Str(_) | EK::Bool(_) | EK::None | EK::Float(_) => true,
        EK::Tuple(v) | EK::List(v) => v.iter().all(is_literal),
        EK::Un(UnOp::Neg, x) => matches!(x.kind, EK::Float(_)) || int_of(e).is_some(),
        _ => int_of(e).is_some(),
    }
}
fn shown(e: &Expr) -> String {
    match &e.kind {
        EK::Tuple(v) => format!("({})", v.iter().map(shown).collect::<Vec<_>>().join(";")),
        EK::List(v) => format!("[{}]", v.iter().map(shown).collect::<Vec<_>>().join(";")),
        EK::Un(_, x) => format!("-{}", shown(x)),
        k => format!("{k:?}"),
    }
}
fn int_of(e: &Expr) -> Option<i128> {
    match &e.kind {
        EK::Int(v) => Some(*v as i128),
        EK::Un(UnOp::Neg, x) => match &x.kind {
            EK::Int(v) => Some(-(*v as i128)),
            _ => None,
        },
        _ => None,
    }
}
fn int(v: i128, sp: Span) -> Expr {
    let e = mk_expr(EK::Int(v.unsigned_abs() as u64), sp);
    if v < 0 { mk_expr(EK::Un(UnOp::Neg, Box::new(e)), sp) } else { e }
}
fn text_of(e: &Expr) -> Option<&str> {
    match &e.kind {
        EK::Str(s) => Some(s),
        _ => None,
    }
}
fn truth(e: &Expr) -> Option<bool> {
    Some(match &e.kind {
        EK::Bool(b) => *b,
        EK::None => false,
        EK::Str(s) => !s.is_empty(),
        EK::Float(x) => *x != 0.0,
        EK::Tuple(v) | EK::List(v) if is_literal(e) => !v.is_empty(),
        _ => int_of(e)? != 0,
    })
}
fn equal(a: &Expr, b: &Expr) -> Option<bool> {
    Some(match (&a.kind, &b.kind) {
        (EK::Str(x), EK::Str(y)) => x == y,
        (EK::Bool(x), EK::Bool(y)) => x == y,
        (EK::None, EK::None) => true,
        (EK::Tuple(x), EK::Tuple(y)) if is_literal(a) && is_literal(b) => x.len() == y.len() && x.iter().zip(y).all(|(p, q)| equal(p, q) == Some(true)),
        _ if is_literal(a) && is_literal(b) => match (int_of(a), int_of(b)) {
            (Some(x), Some(y)) => x == y,
            (None, None) if matches!((&a.kind, &b.kind), (EK::Float(_), EK::Float(_))) => return None,
            _ => false,
        },
        _ => return None,
    })
}
fn compare(a: &Expr, op: CmpOp, b: &Expr) -> Option<bool> {
    let order = || match (int_of(a), int_of(b), text_of(a), text_of(b)) {
        (Some(x), Some(y), ..) => Some(x.cmp(&y)),
        (_, _, Some(x), Some(y)) => Some(x.cmp(y)),
        _ => None,
    };
    Some(match op {
        CmpOp::Eq => equal(a, b)?,
        CmpOp::Ne => !equal(a, b)?,
        CmpOp::Lt => order()?.is_lt(),
        CmpOp::Le => order()?.is_le(),
        CmpOp::Gt => order()?.is_gt(),
        CmpOp::Ge => order()?.is_ge(),
        CmpOp::Is | CmpOp::IsNot => {
            if !is_literal(a) || !matches!(b.kind, EK::None | EK::Bool(_)) {
                return None;
            }
            (equal(a, b) == Some(true)) == (op == CmpOp::Is)
        }
        CmpOp::In | CmpOp::NotIn => {
            let hit = match &b.kind {
                EK::Str(s) => s.contains(text_of(a)?),
                EK::Tuple(v) | EK::List(v) if is_literal(a) && v.iter().all(is_literal) => v.iter().any(|x| equal(a, x) == Some(true)),
                _ => return None,
            };
            hit == (op == CmpOp::In)
        }
    })
}
fn arithmetic(op: BinOp, a: &Expr, b: &Expr, sp: Span) -> Option<Expr> {
    if let (Some(x), Some(y)) = (text_of(a), text_of(b)) {
        return (op == BinOp::Add).then(|| mk_expr(EK::Str(format!("{x}{y}")), sp));
    }
    let (x, y) = (int_of(a)?, int_of(b)?);
    let r = match op {
        BinOp::Add => x + y,
        BinOp::Sub => x - y,
        BinOp::Mul => x.checked_mul(y)?,
        BinOp::FloorDiv if y != 0 => x.div_euclid(y) - if y < 0 && x.rem_euclid(y) != 0 { 1 } else { 0 },
        BinOp::Mod if y > 0 => x.rem_euclid(y),
        BinOp::And => x & y,
        BinOp::Or => x | y,
        _ => return None,
    };
    (r.unsigned_abs() <= i64::MAX as u128).then(|| int(r, sp))
}
/// The number of groups of a regular expression that capture something.
fn groups(p: &str) -> i128 {
    let c: Vec<char> = p.chars().collect();
    let (mut n, mut i, mut class) = (0, 0, false);
    while i < c.len() {
        match c[i] {
            '\\' => i += 1,
            '[' if !class => {
                class = true;
                // ']' right after the start is an ordinary character
                i += (c.get(i + 1) == Some(&'^')) as usize;
                i += (c.get(i + 1) == Some(&']')) as usize;
            }
            ']' => class = false,
            '(' if !class => n += (c.get(i + 1) != Some(&'?') || (c.get(i + 2) == Some(&'P') && c.get(i + 3) == Some(&'<'))) as i128,
            _ => {}
        }
        i += 1;
    }
    n
}
/// Element type and number of dimensions of the array in a .npy file.
fn array_file(path: &str) -> Option<String> {
    use std::io::Read;
    let mut b = vec![0u8; 512];
    let n = std::fs::File::open(path).ok()?.read(&mut b).ok()?;
    array_header(&b[..n])
}
/// Notes the types of the arrays in an .npz file that are not compressed.
fn arrays_in_zip(path: &str) -> Option<()> {
    let b = std::fs::read(path).ok()?;
    let num = |i: usize, n: usize| b.get(i..i + n).map(|x| x.iter().rev().fold(0usize, |a, v| a << 8 | *v as usize));
    let end = b.windows(4).rposition(|w| w == b"PK\x05\x06")?;
    let mut at = num(end + 16, 4)?;
    for _ in 0..num(end + 10, 2)? {
        let (method, name, extra, comment, local) = (num(at + 10, 2)?, num(at + 28, 2)?, num(at + 30, 2)?, num(at + 32, 2)?, num(at + 42, 4)?);
        let text = String::from_utf8_lossy(b.get(at + 46..at + 46 + name)?).to_string();
        let data = local + 30 + num(local + 26, 2)? + num(local + 28, 2)?;
        if let (0, Some(key), Some(ty)) = (method, text.strip_suffix(".npy"), array_header(&b[data.min(b.len())..(data + 512).min(b.len())])) {
            NOTES.with(|m| {
                m.borrow_mut().entry(format!("npz:{key}")).or_insert(ty);
            });
        }
        at += 46 + name + extra + comment;
    }
    Some(())
}
fn array_header(b: &[u8]) -> Option<String> {
    let n = b.len();
    if n < 12 || &b[..6] != b"\x93NUMPY" {
        return None;
    }
    let head = String::from_utf8_lossy(&b[10..n]).to_string();
    let part = |a: &str, z: char| head.split_once(a).and_then(|x| x.1.split_once(z)).map(|x| x.0.to_string());
    let code = part("'descr': '", '\'')?;
    let dims = part("'shape': (", ')')?.split(',').filter(|x| !x.trim().is_empty()).count();
    Some(format!("{}:{dims}", code.trim_start_matches(['<', '|', '=', '>'])))
}
fn slice(s: &str, a: Option<i128>, b: Option<i128>) -> String {
    let c: Vec<char> = s.chars().collect();
    let n = c.len() as i128;
    let at = |v: Option<i128>, other: i128| v.map_or(other, |v| if v < 0 { (v + n).max(0) } else { v.min(n) }) as usize;
    let (a, b) = (at(a, 0), at(b, n));
    if a < b { c[a..b].iter().collect() } else { String::new() }
}
fn call(f: &Expr, args: &[Arg], sp: Span) -> Option<Expr> {
    if args.iter().any(|a| a.star || a.name.is_some()) {
        return None;
    }
    let v: Vec<&Expr> = args.iter().map(|a| &a.value).collect();
    let kind = match (&f.kind, &v[..]) {
        (EK::Name(n), [x]) if n == "__known" => EK::Bool(is_literal(x)),
        (EK::Name(n), [x]) if n == "__noted" => EK::Str(NOTES.with(|m| m.borrow().get(text_of(x)?).cloned()).unwrap_or_default()),
        (EK::Name(n), [x]) if n == "__npy" => EK::Str(array_file(text_of(x)?).unwrap_or_default()),
        (EK::Name(n), [x]) if n == "__npz" => EK::Bool(arrays_in_zip(text_of(x)?).is_some()),
        (EK::Name(n), [x]) if n == "__groups" => return Some(int(groups(text_of(x)?), sp)),
        // the letters that occur once, sorted: the implicit result of einsum
        (EK::Name(n), [x]) if n == "__once" => {
            let s = text_of(x)?;
            let mut v: Vec<char> = s.chars().filter(|c| c.is_alphabetic() && s.matches(*c).count() == 1).collect();
            v.sort();
            EK::Str(v.into_iter().collect())
        }
        (EK::Name(n), [x]) if n == "len" => match &x.kind {
            EK::Str(s) => return Some(int(s.chars().count() as i128, sp)),
            EK::Tuple(t) | EK::List(t) if is_literal(x) => return Some(int(t.len() as i128, sp)),
            _ => return None,
        },
        (EK::Name(n), [x]) if n == "int" => match text_of(x) {
            Some(s) => return Some(int(s.parse().ok()?, sp)),
            None => return Some(int(int_of(x)?, sp)),
        },
        (EK::Name(n), [x]) if n == "str" => EK::Str(match text_of(x) {
            Some(s) => s.to_string(),
            None => int_of(x)?.to_string(),
        }),
        (EK::Name(n), [x]) if n == "ord" => return Some(int(text_of(x)?.chars().next()? as i128, sp)),
        (EK::Name(n), [x, t]) if n == "isinstance" && is_literal(x) => {
            let one = |t: &Expr| -> Option<bool> {
                let EK::Name(n) = &t.kind else { return None };
                Some(match n.as_str() {
                    "str" => matches!(x.kind, EK::Str(_)),
                    "bool" => matches!(x.kind, EK::Bool(_)),
                    "int" => int_of(x).is_some(),
                    "float" => matches!(&x.kind, EK::Float(_)) || matches!(&x.kind, EK::Un(_, y) if matches!(y.kind, EK::Float(_))),
                    "tuple" => matches!(x.kind, EK::Tuple(_)),
                    "list" => matches!(x.kind, EK::List(_)),
                    "dict" | "set" | "ndarray" => false,
                    _ => return None,
                })
            };
            EK::Bool(match &t.kind {
                EK::Tuple(v) => v.iter().map(one).collect::<Option<Vec<_>>>()?.into_iter().any(|x| x),
                _ => one(t)?,
            })
        }
        (EK::Attr(s, m), v) => {
            let s = text_of(s)?;
            let t = v.iter().map(|x| text_of(x)).collect::<Option<Vec<_>>>()?;
            match (m.as_str(), &t[..]) {
                ("startswith", [x]) => EK::Bool(s.starts_with(x)),
                ("endswith", [x]) => EK::Bool(s.ends_with(x)),
                ("isdigit", []) => EK::Bool(!s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())),
                ("count", [x]) if !x.is_empty() => return Some(int(s.matches(x).count() as i128, sp)),
                ("find", [x]) => return Some(int(s.find(x).map_or(-1, |i| s[..i].chars().count() as i128), sp)),
                ("lower", []) => EK::Str(s.to_lowercase()),
                ("strip", []) => EK::Str(s.trim().to_string()),
                ("replace", [x, y]) if !x.is_empty() => EK::Str(s.replace(x, y)),
                _ => return None,
            }
        }
        _ => return None,
    };
    Some(mk_expr(kind, sp))
}

/// Replaces every part of `e` that can be calculated by its value.
fn fold(e: &mut Expr) {
    let sp = e.span;
    match &mut e.kind {
        EK::List(v) | EK::Tuple(v) | EK::Set(v) => v.iter_mut().for_each(fold),
        EK::Dict(v) => v.iter_mut().for_each(|(a, b)| {
            fold(a);
            fold(b);
        }),
        EK::Comp { elt, val, clauses, .. } => {
            for c in clauses {
                fold(&mut c.iter);
                c.ifs.iter_mut().for_each(fold);
                c.ifs.retain(|x| truth(x) != Some(true));
            }
            fold(elt);
            val.iter_mut().for_each(|v| fold(v));
        }
        EK::Un(_, a) | EK::Not(a) | EK::Attr(a, _) | EK::SafeAttr(a, _) | EK::Star(a) | EK::Unwrap(a) | EK::Paren(a) | EK::Walrus(_, a) | EK::Spawn(a) => fold(a),
        EK::Bin(_, a, b) | EK::And(a, b) | EK::Or(a, b) | EK::Index(a, b) | EK::Coalesce(a, b) => {
            fold(a);
            fold(b);
        }
        EK::Slice(a, x, y, z) => {
            fold(a);
            [x, y, z].into_iter().flatten().for_each(|v| fold(v));
        }
        EK::Cmp(a, v) => {
            fold(a);
            v.iter_mut().for_each(|(_, x)| fold(x));
        }
        EK::Call(c, args) => {
            fold(c);
            args.iter_mut().for_each(|a| fold(&mut a.value));
            // getattr(x, "split")(",") is x.split(",")
            let method = match &c.kind {
                EK::Call(g, a) if matches!(&g.kind, EK::Name(n) if n == "getattr") => match &a[..] {
                    [x, Arg { value: Expr { kind: EK::Str(n), .. }, .. }] => Some(EK::Attr(Box::new(x.value.clone()), n.clone())),
                    _ => None,
                },
                _ => None,
            };
            if let Some(m) = method {
                c.kind = m;
            }
        }
        EK::Cond(c, a, b) => {
            fold(c);
            fold(a);
            fold(b);
        }
        EK::FStr(p) => fold_parts(p),
        EK::Lambda(d) => fold_def(d),
        _ => {}
    }
    let new = match &e.kind {
        EK::Paren(x) if is_literal(x) => Some((**x).clone()),
        EK::Not(x) => truth(x).map(|t| mk_expr(EK::Bool(!t), sp)),
        EK::And(a, b) => truth(a).map(|t| if t { (**b).clone() } else { (**a).clone() }),
        EK::Or(a, b) => truth(a).map(|t| if t { (**a).clone() } else { (**b).clone() }),
        EK::Coalesce(a, b) if is_literal(a) => Some(if matches!(a.kind, EK::None) { (**b).clone() } else { (**a).clone() }),
        EK::Cond(c, a, b) => truth(c).map(|t| if t { (**a).clone() } else { (**b).clone() }),
        EK::Bin(op, a, b) => arithmetic(*op, a, b, sp),
        EK::Un(UnOp::Neg, x) => int_of(x).filter(|v| *v <= 0).map(|v| int(-v, sp)),
        EK::Cmp(a, rest) => {
            let mut l: &Expr = a;
            let mut r = Some(true);
            for (op, x) in rest {
                match compare(l, *op, x) {
                    Some(true) => {}
                    Some(false) => {
                        r = r.map(|_| false);
                        break;
                    }
                    None => {
                        r = None;
                        break;
                    }
                }
                l = x;
            }
            r.map(|r| mk_expr(EK::Bool(r), sp))
        }
        EK::Index(a, i) => match (&a.kind, int_of(i)) {
            (EK::Str(s), Some(i)) => {
                let n = s.chars().count() as i128;
                let i = if i < 0 { i + n } else { i };
                (0..n).contains(&i).then(|| mk_expr(EK::Str(slice(s, Some(i), Some(i + 1))), sp))
            }
            (EK::Tuple(v) | EK::List(v), Some(i)) if is_literal(a) => usize::try_from(if i < 0 { i + v.len() as i128 } else { i }).ok().and_then(|i| v.get(i).cloned()),
            _ => None,
        },
        EK::Slice(a, x, y, None) => {
            let bound = |v: &Option<Box<Expr>>| match v {
                None => Some(None),
                Some(v) if matches!(v.kind, EK::None) => Some(None),
                Some(v) => int_of(v).map(Some),
            };
            match (&a.kind, bound(x), bound(y)) {
                (EK::Str(s), Some(x), Some(y)) => Some(mk_expr(EK::Str(slice(s, x, y)), sp)),
                _ => None,
            }
        }
        EK::Call(f, args) => call(f, args, sp),
        _ => None,
    };
    if let Some(x) = new {
        *e = x;
    }
}
fn fold_parts(p: &mut [FPart]) {
    for x in p {
        if let FPart::Expr { e, spec, .. } = x {
            fold(e);
            fold_parts(spec);
        }
    }
}
fn fold_def(d: &mut Rc<FuncDef>) {
    let mut n = (**d).clone();
    if let Some(b) = &mut n.body {
        fold_block(b);
    }
    n.params.iter_mut().flat_map(|p| &mut p.default).for_each(fold);
    *d = Rc::new(n);
}
fn fold_block(b: &mut Vec<Stmt>) {
    let mut i = 0;
    while i < b.len() {
        match &mut b[i].kind {
            SK::If(c, x, y) => {
                fold(c);
                if let Some(t) = truth(c) {
                    let live = std::mem::take(if t { x } else { y });
                    b.splice(i..i + 1, live);
                    continue;
                }
                fold_block(x);
                fold_block(y);
            }
            SK::Expr(e) | SK::Raise(Some(e)) | SK::Return(Some(e)) | SK::Yield(Some(e)) | SK::YieldFrom(e) => fold(e),
            SK::Assign(t, v) => {
                t.iter_mut().for_each(fold);
                fold(v);
            }
            SK::AnnAssign(t, _, v) => {
                fold(t);
                v.iter_mut().for_each(fold);
            }
            SK::AugAssign(t, _, v) => {
                fold(t);
                fold(v);
            }
            SK::While(c, x, y) => {
                fold(c);
                fold_block(x);
                fold_block(y);
            }
            SK::For { iter, body, orelse, .. } => {
                fold(iter);
                fold_block(body);
                // an empty block would become `pass`, and a parallel loop has no else
                if !orelse.is_empty() { fold_block(orelse); }
            }
            SK::Try { body, handlers, orelse, finally } => {
                fold_block(body);
                handlers.iter_mut().for_each(|h| fold_block(&mut h.body));
                fold_block(orelse);
                fold_block(finally);
            }
            SK::With(items, x) => {
                items.iter_mut().for_each(|(e, _)| fold(e));
                fold_block(x);
            }
            SK::Match(e, cases) => {
                fold(e);
                for c in cases {
                    c.guard.iter_mut().for_each(fold);
                    fold_block(&mut c.body);
                }
            }
            SK::Assert(c, m) => {
                fold(c);
                m.iter_mut().for_each(fold);
            }
            SK::Def(d) => fold_def(d),
            _ => {}
        }
        i += 1;
        if matches!(b[i - 1].kind, SK::Return(_) | SK::Raise(_)) {
            b.truncate(i); // what follows was for other values
        }
    }
    if b.is_empty() {
        b.push(Stmt { kind: SK::Pass, span: Span::default() });
    }
}
