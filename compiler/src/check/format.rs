//! `"%5.2f" % x` and `"{:>8}".format(x)`. A literal format becomes an f-string while compiling; any other one is read at run time by
//! _percent and _format_text of the prelude.
use super::exprs::call_method;
use super::*;

/// One place of a format that takes a value.
struct Hole {
    /// Number, or name, of the argument, followed by attributes and keys.
    arg: Key,
    path: Vec<Key>,
    conv: u8,
    spec: Vec<Piece>,
}
#[derive(Clone, PartialEq)]
enum Key {
    Number(usize),
    Name(String),
}
enum Piece {
    Text(String),
    Hole(Hole),
}

impl Checker {
    /// `"..." % value`
    pub fn percent(&mut self, fx: &mut Fx, f: &str, b: &Expr, sp: Span) -> Res<TE> {
        let mut pre = vec![];
        let names = fx.names.clone();
        // the values in the order of the format, or a dict for %(name)s
        let mut args: Vec<Expr> = vec![];
        let by_name = has_names(f);
        let shown = !conversions(f).contains(['r', 'a']);
        if let (EK::Tuple(v), false) = (&b.kind, by_name) {
            for x in v {
                args.push(self.once(fx, x, shown, &mut pre)?);
            }
        } else if let (EK::Dict(items), true) = (&b.kind, by_name) {
            // values of different types: there is no dict
            for (k, x) in items {
                let EK::Str(_) = k.kind else { return err(k.span, "the names of a format are texts") };
                args.push(mk_expr(EK::Tuple(vec![k.clone(), self.once(fx, x, shown, &mut pre)?]), x.span));
            }
        } else {
            let v = self.value(fx, b, None)?;
            let ty = v.ty;
            if self.is_vartuple(ty).is_some() {
                // tuple(xs): how many values there are is known at run time only
                let text = te(TX::Str(f.into()), STR, sp);
                return self.percent_at_run_time(fx, text, b, sp);
            }
            let me = self.bind(fx, v, &mut pre)?;
            match self.t.k(ty).clone() {
                TyK::Tuple(items) if !by_name => {
                    for i in 0..items.len() {
                        args.push(mk_expr(EK::Index(Box::new(me.clone()), Box::new(mk_expr(EK::Int(i as u64), b.span))), b.span));
                    }
                }
                _ => args.push(me),
            }
        }
        let mut parts = vec![];
        let mut used = 0;
        let mut it = f.chars().peekable();
        let mut text = String::new();
        let next = |used: &mut usize| -> Res<Expr> {
            *used += 1;
            args.get(*used - 1).cloned().ok_or_else(|| Error::new(sp, "not enough arguments for format string"))
        };
        while let Some(c) = it.next() {
            if c != '%' {
                text.push(c);
                continue;
            }
            if it.peek() == Some(&'%') {
                it.next();
                text.push('%');
                continue;
            }
            let mut value = None;
            if it.peek() == Some(&'(') {
                it.next();
                let mut name = String::new();
                loop {
                    match it.next() {
                        Some(')') => break,
                        Some(c) => name.push(c),
                        None => return err(sp, "incomplete format key"),
                    }
                }
                value = Some(match &b.kind {
                    EK::Dict(_) => {
                        let hit = args.iter().find_map(|a| match &a.kind {
                            EK::Tuple(v) if matches!(&v[0].kind, EK::Str(s) if *s == name) => Some(v[1].clone()),
                            _ => None,
                        });
                        hit.ok_or_else(|| Error::new(sp, format!("the dict has no value for %({name})")))?
                    }
                    _ => mk_expr(EK::Index(Box::new(args[0].clone()), Box::new(mk_expr(EK::Str(name), sp))), sp),
                });
            }
            let (mut flags, mut spec) = (String::new(), vec![]);
            while let Some(c) = it.next_if(|c| "-+ 0#".contains(*c)) {
                flags.push(c);
            }
            let mut star = None; // the width that is an argument
            if it.next_if(|c| *c == '*').is_some() {
                star = Some(next(&mut used)?);
            }
            let mut digits = String::new();
            while let Some(c) = it.next_if(|c| c.is_ascii_digit()) {
                digits.push(c);
            }
            let wide = !digits.is_empty() || star.is_some();
            let width = digits;
            let mut precision = None;
            if it.next_if(|c| *c == '.').is_some() {
                if it.next_if(|c| *c == '*').is_some() {
                    precision = Some(next(&mut used)?);
                } else {
                    let mut digits = String::new();
                    while let Some(c) = it.next_if(|c| c.is_ascii_digit()) {
                        digits.push(c);
                    }
                    precision = Some(mk_expr(EK::Int(digits.parse().unwrap_or(0)), sp));
                }
            }
            while it.next_if(|c| "hlL".contains(*c)).is_some() {}
            let Some(kind) = it.next() else { return err(sp, "incomplete format") };
            let value = match value {
                Some(v) => v,
                None => next(&mut used)?,
            };
            let calls = |f: &str, v: Vec<Expr>| mk_expr(EK::Call(Box::new(name_expr(f, sp)), v.into_iter().map(|value| Arg { name: None, star: false, value }).collect()), sp);
            let call = |f: &str, v: Expr| calls(f, vec![v]);
            let words = |s: &str| mk_expr(EK::Str(s.into()), sp);
            if let (Some(p), 'd' | 'i' | 'u' | 'x' | 'X' | 'o') = (&precision, kind) {
                // at least so many digits: no format specification can say that
                let width = star.unwrap_or(mk_expr(EK::Int(width.parse().unwrap_or(0)), sp));
                let e = calls("!_whole_format", vec![call("$fmtint", value), words(&flags), width, p.clone(), words(&kind.to_string())]);
                if !text.is_empty() {
                    parts.push(FPart::Lit(std::mem::take(&mut text)));
                }
                parts.push(FPart::Expr { e, conv: 0, spec: vec![] });
                continue;
            }
            match precision {
                Some(_) if kind == 'c' => {}
                Some(Expr { kind: EK::Int(n), .. }) => spec.push(FPart::Lit(format!(".{n}"))),
                Some(p) => {
                    spec.push(FPart::Lit(".".into()));
                    spec.push(FPart::Expr { e: call("!_star_digits", p), conv: 0, spec: vec![] });
                }
                None => {}
            }
            let precise = !spec.is_empty();
            if !text.is_empty() {
                parts.push(FPart::Lit(std::mem::take(&mut text)));
            }
            let start = |number: bool, left: bool| {
                let mut h = String::new();
                if wide {
                    h.push_str(if left { "<" } else if number && flags.contains('0') { "" } else { ">" });
                }
                if number {
                    h.push_str(if flags.contains('+') { "+" } else if flags.contains(' ') { " " } else { "" });
                    h.push_str(if flags.contains('#') { "#" } else { "" });
                    h.push_str(if flags.contains('0') && !left && wide { "0" } else { "" });
                }
                h
            };
            let left = flags.contains('-');
            // the flags and the width; a negative one that is an argument means left
            let head = |number: bool| match &star {
                Some(n) => FPart::Expr { e: calls("!_star_width", vec![n.clone(), words(&start(number, true)), words(&start(number, left))]), conv: 0, spec: vec![] },
                None => FPart::Lit(start(number, left) + &width),
            };
            let (e, spec) = match kind {
                's' | 'r' | 'a' | 'c' => {
                    let f = match kind {
                        's' => "!str",
                        'c' => "$fmtchar",
                        'a' => "!ascii",
                        _ => "!repr",
                    };
                    if kind == 's' && !wide && !precise {
                        parts.push(FPart::Expr { e: value, conv: b's', spec: vec![] }); // str(x), also when x has a __format__
                        continue;
                    }
                    (call(f, value), if wide || precise { [head(false)].into_iter().chain(spec).collect() } else { vec![] })
                }
                'd' | 'i' | 'u' | 'x' | 'X' | 'o' => {
                    let last = if matches!(kind, 'i' | 'u') { 'd' } else { kind };
                    (call("$fmtint", value), [head(true)].into_iter().chain(spec).chain([FPart::Lit(last.to_string())]).collect())
                }
                'f' | 'F' | 'e' | 'E' | 'g' | 'G' => (call("$fmtfloat", value), [head(true)].into_iter().chain(spec).chain([FPart::Lit(kind.to_string())]).collect()),
                k => return err(sp, format!("unsupported format character '{k}'")),
            };
            let conv = if kind == 's' && spec.is_empty() { b's' } else { 0 }; // the text of the value, not its __format__
            parts.push(FPart::Expr { e, conv, spec });
        }
        if !text.is_empty() {
            parts.push(FPart::Lit(text));
        }
        if used < args.len() && !by_name {
            // a value with [] that is no tuple counts as a mapping, and nothing has to use a mapping
            let lone = !matches!(b.kind, EK::Tuple(_)) && args.len() == 1 && {
                let t = self.value(fx, &args[0], None)?.ty;
                self.is_mapping(t)?
            };
            if !lone {
                return err(sp, "not all arguments converted during string formatting");
            }
        }
        let r = self.expr(fx, &mk_expr(EK::FStr(parts), sp), None)?;
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    /// An expression that can be used several times: the value of `x` in a hidden variable. `shown`: only str() is applied to it.
    pub fn once(&mut self, fx: &mut Fx, x: &Expr, shown: bool, pre: &mut Vec<TS>) -> Res<Expr> {
        if matches!(x.kind, EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bool(_) | EK::None) {
            return Ok(x.clone());
        }
        if let EK::Cond(..) = x.kind {
            // only the text is needed when the branches have different types
            let saved = fx.flow.clone();
            let counter = self.counter;
            match self.value(fx, x, None) {
                Ok(v) => return self.bind(fx, v, pre),
                Err(e) if e.msg.contains("must have the same type") => {
                    fx.flow = saved;
                    self.counter = counter;
                    let v = self.value(fx, &super::exprs::text_of(x, "!str"), None)?;
                    return self.bind(fx, v, pre);
                }
                Err(e) => return Err(e),
            }
        }
        let text = if shown { self.logic_text(fx, x, "!str")? } else { None };
        let v = match text {
            Some(v) => v,
            None => self.value(fx, x, None)?,
        };
        let mut e = self.bind(fx, v, pre)?;
        e.span = x.span;
        Ok(e)
    }

    /// `text.format(...)`
    pub fn format_method(&mut self, fx: &mut Fx, recv: TE, args: &[Arg], sp: Span) -> Res<TE> {
        let mut pre = vec![];
        let names = fx.names.clone();
        let literal = if let TX::Str(s) = &recv.k { Some(s.clone()) } else { None };
        let fmt = if literal.is_some() { None } else { Some(self.bind(fx, recv, &mut pre)?) };
        let shown = literal.as_ref().is_some_and(|f| !f.contains("!r") && !f.contains("!a"));
        let (mut pos, mut named, mut lists): (Vec<Expr>, Vec<(String, Expr)>, Vec<(usize, Expr)>) = (vec![], vec![], vec![]);
        for a in args {
            if a.name.as_deref() == Some("**") {
                // the values of a dict, by name
                let v = self.value(fx, &a.value, None)?;
                let TyK::Dict(..) = self.t.k(v.ty) else { return err(a.value.span, "'**' needs a dict") };
                let d = self.bind(fx, v, &mut pre)?;
                named.push(("**".into(), d));
                continue;
            }
            if a.star {
                let v = self.value(fx, &a.value, None)?;
                let ty = v.ty;
                let me = self.bind(fx, v, &mut pre)?;
                match self.t.k(ty).clone() {
                    TyK::Tuple(items) => pos.extend((0..items.len()).map(|i| mk_expr(EK::Index(Box::new(me.clone()), Box::new(mk_expr(EK::Int(i as u64), sp))), sp))),
                    _ => lists.push((pos.len(), me)),
                }
                continue;
            }
            let v = self.once(fx, &a.value, shown, &mut pre)?;
            match &a.name {
                Some(n) => named.push((n.clone(), v)),
                None => pos.push(v),
            }
        }
        if let (Some(f), true) = (&literal, lists.is_empty()) {
            let mut auto = 0;
            let mut chars = f.chars().peekable();
            let pieces = pieces(&mut chars, &mut auto, 0).map_err(|m| Error::new(sp, m))?;
            let parts = fill(pieces, &pos, &named, sp)?;
            let r = self.expr(fx, &mk_expr(EK::FStr(parts), sp), None)?;
            fx.leave_names(names);
            return Ok(self.wrap_pre(pre, r));
        }
        // the format, or the number of arguments, is known only at run time
        let list = self.format_args(&pos, &lists, sp);
        let names_list = mk_expr(EK::List(named.iter().map(|n| mk_expr(EK::Str(n.0.clone()), sp)).collect()), sp);
        let values = self.format_args(&named.iter().map(|n| n.1.clone()).collect::<Vec<_>>(), &[], sp);
        let fmt = match (fmt, literal) {
            (Some(f), _) => f,
            (None, l) => mk_expr(EK::Str(l.unwrap()), sp),
        };
        let r = self.prelude_call(fx, "_format_text", vec![fmt, list, names_list, values], sp)?;
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    /// Has a value of this type [], and is it no tuple and no text? Python calls that a mapping when it formats with %. Of the classes of the library only those
    /// count that are mappings or arrays in Python, too: a deque has [], but is none.
    fn is_mapping(&mut self, t: Ty) -> Res<bool> {
        Ok(match self.t.k(t).clone() {
            TyK::List(_) | TyK::Dict(..) => true,
            TyK::Adt(d, _) if self.modules[self.classes[d as usize].module].is_std => {
                matches!(self.class_def(d).name.as_str(), "Counter" | "defaultdict" | "OrderedDict" | "ChainMap" | "ArrayType" | "ndarray")
            }
            TyK::Adt(..) => self.find_method(t, "__getitem__")?.is_some(),
            _ => false,
        })
    }
    /// Counter, OrderedDict and the like: a dict of the library whose names are texts
    fn is_dict_of_names(&mut self, t: Ty) -> bool {
        match self.t.k(t).clone() {
            TyK::Dict(k, _) => self.t.sh(k) == STR,
            TyK::Adt(d, a) => {
                self.modules[self.classes[d as usize].module].is_std && matches!(self.class_def(d).name.as_str(), "Counter" | "defaultdict" | "OrderedDict" | "ChainMap") && a.first().is_some_and(|k| self.t.sh(*k) == STR)
            }
            _ => false,
        }
    }

    /// `f % value` when `f` is not a literal.
    pub fn percent_at_run_time(&mut self, fx: &mut Fx, f: TE, b: &Expr, sp: Span) -> Res<TE> {
        let mut pre = vec![];
        let names = fx.names.clone();
        let f = self.bind(fx, f, &mut pre)?;
        let v = self.value(fx, b, None)?;
        let ty = v.ty;
        let me = self.bind(fx, v, &mut pre)?;
        let r = match self.t.k(ty).clone() {
            TyK::Tuple(items) => {
                let args: Vec<Expr> = (0..items.len()).map(|i| mk_expr(EK::Index(Box::new(me.clone()), Box::new(mk_expr(EK::Int(i as u64), sp))), sp)).collect();
                let list = self.format_args(&args, &[], sp);
                self.prelude_call(fx, "_percent", vec![f, list], sp)?
            }
            _ if self.is_json(ty) => {
                // only the running program knows whether it is a dict
                let vals = self.value(fx, &call_method(me.clone(), "_format_values", vec![]), None)?;
                let vals = self.bind(fx, vals, &mut pre)?;
                let list = self.format_args(&[me.clone()], &[(0, vals)], sp);
                let (keys, mapping) = (call_method(me.clone(), "_format_names", vec![]), call_method(me, "_format_mapping", vec![]));
                self.prelude_call(fx, "_percent", vec![f, list, keys, mapping], sp)?
            }
            _ if self.is_vartuple(ty).is_some() => {
                // as many values as it has when the program runs
                let list = self.format_args(&[], &[(0, me)], sp);
                self.prelude_call(fx, "_percent", vec![f, list], sp)?
            }
            _ if self.is_dict_of_names(ty) => {
                let keys = self.value(fx, &call_method(me.clone(), "keys", vec![]), None)?;
                let keys = self.bind(fx, keys, &mut pre)?;
                let vals = self.value(fx, &call_method(me.clone(), "values", vec![]), None)?;
                let vals = self.bind(fx, vals, &mut pre)?;
                // the values by name, and behind them the dict itself for a place without a name
                let list = self.format_args(&[me], &[(0, vals)], sp);
                self.prelude_call(fx, "_percent", vec![f, list, keys, mk_expr(EK::Int(2), sp)], sp)?
            }
            _ => {
                let list = self.format_args(&[me], &[], sp);
                // a dict whose keys are no texts has none of the names that a format can ask for
                let mapping = if matches!(self.t.k(ty), TyK::Dict(..)) { 2 } else { self.is_mapping(ty)? as u64 };
                self.prelude_call(fx, "_percent", vec![f, list, mk_expr(EK::List(vec![]), sp), mk_expr(EK::Int(mapping), sp)], sp)?
            }
        };
        fx.leave_names(names);
        Ok(self.wrap_pre(pre, r))
    }

    fn prelude_call(&mut self, fx: &mut Fx, f: &str, args: Vec<Expr>, sp: Span) -> Res<TE> {
        let call = mk_expr(EK::Call(Box::new(name_expr(&format!("!{f}"), sp)), args.into_iter().map(|value| Arg { name: None, star: false, value }).collect()), sp);
        self.expr(fx, &call, None)
    }

    /// `[_fmt(a), _fmt(b), *[_fmt(x) for x in list]]`
    fn format_args(&mut self, pos: &[Expr], lists: &[(usize, Expr)], sp: Span) -> Expr {
        let one = |x: Expr| mk_expr(EK::Call(Box::new(name_expr("$fmtarg", sp)), vec![Arg { name: None, star: false, value: x }]), sp);
        let mut out = vec![];
        for i in 0..=pos.len() {
            for (_, l) in lists.iter().filter(|l| l.0 == i) {
                let x = name_expr(&self.fresh("fa"), sp);
                let clause = CompFor { target: x.clone(), iter: l.clone(), ifs: vec![] };
                let comp = mk_expr(EK::Comp { kind: CompKind::List, elt: Box::new(one(x)), val: None, clauses: vec![clause], parallel: false }, sp);
                out.push(mk_expr(EK::Star(Box::new(comp)), sp));
            }
            if let Some(p) = pos.get(i) {
                out.push(one(p.clone()));
            }
        }
        if out.is_empty() {
            // a list of the right type
            return mk_expr(EK::Call(Box::new(name_expr("!_no_args", sp)), vec![]), sp);
        }
        mk_expr(EK::List(out), sp)
    }

    /// The hidden functions `$fmtint(x)`, `$fmtfloat(x)`, `$fmtchar(x)` and `$fmtarg(x)`.
    pub fn format_value(&mut self, fx: &mut Fx, n: &str, x: &Expr, sp: Span) -> Res<TE> {
        let v = self.value(fx, x, None)?;
        let v = if n == "$fmtarg" { v } else { self.bool_to_int(v) };
        if n == "$fmtarg" {
            if self.is_json(v.ty) {
                let (mut pre, names) = (vec![], fx.names.clone());
                let me = self.bind(fx, v, &mut pre)?;
                let mut args: Vec<Expr> = ["_format_kind", "_format_int", "_format_float"].iter().map(|m| call_method(me.clone(), m, vec![])).collect();
                args.push(super::exprs::text_of(&me, "!str"));
                args.push(super::exprs::text_of(&me, "!repr"));
                args.push(call_method(me, "_type_name", vec![]));
                let r = self.prelude_call(fx, "_fmt_value", args, sp)?;
                fx.leave_names(names);
                return Ok(self.wrap_pre(pre, r));
            }
            let Some(Sym::Func(d)) = self.modules[self.prelude].names.get("_fmt_arg").cloned() else { panic!("prelude lacks _fmt_arg") };
            return self.call_def(fx, &d, self.prelude, None, calls::te_args(vec![v]), None, sp);
        }
        if self.is_json(v.ty) {
            // "%d" % data["n"]: only the running program knows whether it is a number
            let m = match n {
                "$fmtint" => "_as_whole",
                "$fmtfloat" => "_as_real",
                _ => "_as_char",
            };
            return self.method_call_te(fx, v, m, vec![], sp);
        }
        if n == "$fmtchar" && self.t.sh(v.ty) == STR {
            return Ok(v);
        }
        if !self.t.is_num(v.ty) {
            let what = match n {
                "$fmtchar" => "%c requires an int or a character",
                _ => "this format needs a number",
            };
            return Err(Error::new(x.span, format!("{what}, not {}", self.t.show(v.ty))));
        }
        match n {
            "$fmtint" if self.t.is_float(v.ty) => Ok(te(TX::Num(bx(v)), INT, sp)),
            "$fmtfloat" if self.t.is_int(v.ty) => self.coerce(fx, v, FLOAT, "this format"),
            "$fmtchar" => {
                let v = self.coerce(fx, v, INT, "%c")?;
                Ok(te(TX::Op("chr", vec![v]), STR, sp))
            }
            _ => Ok(v),
        }
    }
}

/// Reads a format up to the end, or up to the closing brace of the hole it is the spec of.
fn pieces(it: &mut std::iter::Peekable<std::str::Chars>, auto: &mut usize, depth: u32) -> Result<Vec<Piece>, String> {
    let mut out = vec![];
    let mut text = String::new();
    loop {
        let Some(&c) = it.peek() else {
            if depth > 0 {
                return Err("expected '}' before end of string".into());
            }
            break;
        };
        if c == '}' && depth > 0 {
            break;
        }
        it.next();
        match c {
            '{' if it.peek() == Some(&'{') && depth == 0 => {
                it.next();
                text.push('{');
            }
            '}' if it.peek() == Some(&'}') => {
                it.next();
                text.push('}');
            }
            '}' => return Err("Single '}' encountered in format string".into()),
            '{' => {
                if !text.is_empty() {
                    out.push(Piece::Text(std::mem::take(&mut text)));
                }
                let word = |it: &mut std::iter::Peekable<std::str::Chars>, stop: &str| {
                    let mut w = String::new();
                    while let Some(c) = it.next_if(|c| !stop.contains(*c)) {
                        w.push(c);
                    }
                    w
                };
                let key = |w: String| match w.parse::<usize>() {
                    Ok(n) => Key::Number(n),
                    Err(_) => Key::Name(w),
                };
                let first = word(it, ".[!:}{");
                let arg = if first.is_empty() {
                    *auto += 1;
                    Key::Number(*auto - 1)
                } else {
                    key(first)
                };
                let mut path = vec![];
                loop {
                    match it.peek() {
                        Some('.') => {
                            it.next();
                            path.push(Key::Name(format!(".{}", word(it, ".[!:}{"))));
                        }
                        Some('[') => {
                            it.next();
                            path.push(key(word(it, "]")));
                            it.next();
                        }
                        _ => break,
                    }
                }
                let mut conv = 0;
                if it.next_if(|c| *c == '!').is_some() {
                    conv = it.next().unwrap_or('s') as u8;
                }
                let spec = if it.next_if(|c| *c == ':').is_some() { pieces(it, auto, depth + 1)? } else { vec![] };
                if it.next() != Some('}') {
                    return Err("expected '}' before end of string".into());
                }
                out.push(Piece::Hole(Hole { arg, path, conv, spec }));
            }
            c => text.push(c),
        }
    }
    if !text.is_empty() {
        out.push(Piece::Text(text));
    }
    Ok(out)
}

/// Does a format take values by name, as in `%(name)s`? In "%d%%(of all)" the parenthesis is text.
fn has_names(f: &str) -> bool {
    let mut it = f.chars();
    while let Some(c) = it.next() {
        if c == '%' && it.next() == Some('(') {
            return true;
        }
    }
    false
}

/// The letters behind the percent signs
fn conversions(f: &str) -> String {
    f.split('%').skip(1).filter_map(|p| {
        let p = if p.starts_with('(') { p.split_once(')')?.1 } else { p };
        p.trim_start_matches(|c: char| "-+ #.*hlL".contains(c) || c.is_ascii_digit()).chars().next()
    }).collect()
}

fn fill(pieces: Vec<Piece>, pos: &[Expr], named: &[(String, Expr)], sp: Span) -> Res<Vec<FPart>> {
    let mut out = vec![];
    for p in pieces {
        let h = match p {
            Piece::Text(t) => {
                out.push(FPart::Lit(t));
                continue;
            }
            Piece::Hole(h) => h,
        };
        let text = |s: &str| mk_expr(EK::Str(s.to_string()), sp);
        let mut e = match &h.arg {
            Key::Number(i) => pos.get(*i).cloned().ok_or_else(|| Error::new(sp, format!("Replacement index {i} out of range for positional args tuple")))?,
            Key::Name(n) => match (named.iter().find(|x| x.0 == *n), named.iter().find(|x| x.0 == "**")) {
                (Some(x), _) => x.1.clone(),
                (None, Some(d)) => mk_expr(EK::Index(Box::new(d.1.clone()), Box::new(text(n))), sp),
                _ => return err(sp, format!("format() has no argument '{n}'")),
            },
        };
        for k in &h.path {
            e = match k {
                Key::Number(i) => mk_expr(EK::Index(Box::new(e), Box::new(mk_expr(EK::Int(*i as u64), sp))), sp),
                Key::Name(n) => match n.strip_prefix('.') {
                    Some(a) => mk_expr(EK::Attr(Box::new(e), a.to_string()), sp),
                    None => mk_expr(EK::Index(Box::new(e), Box::new(text(n))), sp),
                },
            };
        }
        out.push(FPart::Expr { e, conv: h.conv, spec: fill(h.spec, pos, named, sp)? });
    }
    Ok(out)
}
