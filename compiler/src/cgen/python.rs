//! C code for operations on Python objects (see runtime/pybridge.h).
use super::*;
use std::fmt::Write;

/// Does this expression create a new box that nothing else refers to?
fn fresh(e: &TE) -> bool {
    matches!(&e.k, TX::Op(n, _) if n.starts_with("py."))
}
fn text(e: &TE) -> &str {
    let TX::Str(s) = &e.k else { unreachable!("name in a Python operation") };
    s
}

impl Gen<'_> {
    /// Static object for an attribute or keyword name.
    fn py_name(&mut self, s: &str) -> String {
        let n = self.py_names.len();
        if let Some(i) = self.py_names.get(s) {
            return format!("&PN{i}");
        }
        self.py_names.insert(s.to_string(), n);
        writeln!(self.data, "static CyPyName PN{n} = {{ {}, 0 }};", c_str(s)).unwrap();
        format!("&PN{n}")
    }

    /// Evaluates Python operands in order, runs `f` on them and releases those that were created just for it.
    fn py_with(&mut self, ops: &[&TE], ty: Ty, f: impl FnOnce(&mut Self, &[String]) -> String) -> String {
        let ct = self.cty(ty);
        let void = matches!(self.k(ty), TyK::Unit);
        self.seq(ops, |g, x| {
            let mut s = String::from("({ ");
            let mut names = vec![];
            for v in x {
                let n = g.tmp();
                write!(s, "CyPy* {n} = {v}; ").unwrap();
                names.push(n);
            }
            let r = g.tmp();
            let c = f(g, &names);
            if void { write!(s, "{c}; ").unwrap() } else { write!(s, "{ct} {r} = {c}; ").unwrap() }
            for (n, e) in names.iter().zip(ops) {
                if fresh(e) { write!(s, "cy_py_drop({n}); ").unwrap() } else { write!(s, "BG_KEEP({n}); ").unwrap() }
            }
            if void { s + "})" } else { s + &format!("{r}; }})") }
        })
    }

    pub fn py_op(&mut self, e: &TE, n: &str, v: &[TE]) -> String {
        let loc = self.loc(e.sp);
        match n {
            "py.import" => format!("cy_py_import({}, {loc})", c_str(text(&v[0]))),
            "py.none" => format!("cy_py_box(cy_py_none(), {loc})"),
            "py.from" => {
                let x = self.ex(&v[0]);
                if let TyK::Fn(ps, _) = self.k(v[0].ty) {
                    let name = match &v[0].k {
                        TX::ItemFn(_, i) => self.c.insts[*i as usize].def.name.clone(),
                        _ => "function".into(),
                    };
                    let t = self.py_thunk(v[0].ty);
                    return format!("cy_py_box(cy_py_from_fn({x}, {t}, {}, {}, {loc}), {loc})", ps.len(), c_str(&name));
                }
                let r = self.py_ref(v[0].ty, &x);
                format!("cy_py_box({r}, {loc})")
            }
            "py.to" => self.py_with(&[&v[0]], e.ty, |g, x| g.py_value(e.ty, &format!("{}->o", x[0]), &loc)),
            "py.method" | "py.call" => {
                let method = n == "py.method";
                let at = 1 + method as usize;
                let TX::Int(npos) = v[at].k else { unreachable!() };
                let (mut ops, mut kws) = (vec![&v[0]], vec![]);
                let rest = &v[at + 1..];
                ops.extend(&rest[..npos as usize]);
                for p in rest[npos as usize..].chunks(2) {
                    kws.push(self.py_name(text(&p[0])));
                    ops.push(&p[1]);
                }
                let name = if method { format!("{}, ", self.py_name(text(&v[1]))) } else { String::new() };
                let f = if method { "cy_py_method" } else { "cy_py_call" };
                self.py_with(&ops, PY, |_, x| {
                    let args = if x.len() > 1 { format!("(CyPy* const[]){{ {} }}", x[1..].join(", ")) } else { "0".into() };
                    let names = if kws.is_empty() { "0".into() } else { format!("(CyPyName* const[]){{ {} }}", kws.join(", ")) };
                    format!("{f}({}, {name}{args}, {npos}, {names}, {}, {loc})", x[0], kws.len())
                })
            }
            "py.builtin" => {
                let name = self.py_name(text(&v[0]));
                let ops: Vec<&TE> = v[1..].iter().collect();
                self.py_with(&ops, PY, |_, x| format!("cy_py_builtin({name}, (CyPy* const[]){{ {} }}, {}, {loc})", x.join(", "), x.len()))
            }
            "py.attr" => {
                let name = self.py_name(text(&v[1]));
                self.py_with(&[&v[0]], PY, |_, x| format!("cy_py_attr({}, {name}, {loc})", x[0]))
            }
            "py.exception" => {
                let x = self.ex(&v[0]);
                format!("cy_py_exception((CyExc*)({x}), {loc})")
            }
            "py.raise" => {
                let x = self.ex(&v[0]);
                format!("cy_py_raise({x}, {loc})")
            }
            "py.set_attr" => {
                let name = self.py_name(text(&v[2]));
                self.py_with(&[&v[0], &v[1]], UNIT, |_, x| format!("cy_py_set_attr({}, {name}, {}, {loc})", x[1], x[0]))
            }
            "py.set_index" => self.py_with(&[&v[0], &v[1], &v[2]], UNIT, |_, x| format!("cy_py_set_index({}, {}, {}, {loc})", x[1], x[2], x[0])),
            "py.bin" => {
                let TX::Bool(inplace) = v[1].k else { unreachable!() };
                self.py_with(&[&v[2], &v[3]], PY, |_, x| format!("cy_py_binary(CY_PY_{}, {inplace}, {}, {}, {loc})", text(&v[0]), x[0], x[1]))
            }
            "py.un" => self.py_with(&[&v[1]], PY, |_, x| format!("cy_py_unary(CY_PY_{}, {}, {loc})", text(&v[0]), x[0])),
            "py.cmp" => self.py_with(&[&v[1], &v[2]], PY, |_, x| format!("cy_py_compare(CY_PY_{}, {}, {}, {loc})", text(&v[0]), x[0], x[1])),
            // the element is evaluated before the container
            "py.contains" => self.py_with(&[&v[0], &v[1]], BOOL, |_, x| format!("cy_py_contains({}, {}, {loc})", x[1], x[0])),
            "py.isinst" => self.py_with(&[&v[1]], BOOL, |_, x| format!("cy_py_isinstance({}, CY_PY_IS_{})", x[0], text(&v[0]))),
            _ => {
                let (f, with_loc) = match n {
                    "py.apply" => ("cy_py_apply", true),
                    "py.index" => ("cy_py_index", true),
                    "py.del_index" => ("cy_py_del_index", true),
                    "py.slice" => ("cy_py_slice", true),
                    "py.is" => ("cy_py_is", false),
                    "py.is_none" => ("cy_py_is_none", false),
                    "py.len" => ("cy_py_len", true),
                    "py.iter" => ("cy_py_iter", true),
                    "py.next" => ("cy_py_next", true),
                    "py.type_name" => ("cy_py_type_name", false),
                    "py.isinst_of" => ("cy_py_isinstance_of", true),
                    "py.int" => ("cy_py_int", true),
                    "py.float" => ("cy_py_float", true),
                    _ => unreachable!("Python operation {n}"),
                };
                let ops: Vec<&TE> = v.iter().collect();
                self.py_with(&ops, e.ty, |_, x| format!("{f}({}{})", x.join(", "), if with_loc { format!(", {loc}") } else { String::new() }))
            }
        }
    }

    pub fn py_truth(&mut self, x: &TE) -> String {
        let loc = self.loc(x.sp);
        self.py_with(&[x], BOOL, |_, x| format!("cy_py_truth({}, {loc})", x[0]))
    }

    /// Cypra value to a new reference.
    pub fn py_ref(&mut self, t: Ty, v: &str) -> String {
        match self.k(t) {
            TyK::Int(IntK::U64) => format!("cy_py_from_uint({v})"),
            TyK::Int(_) => format!("cy_py_from_int({v})"),
            TyK::F64 | TyK::F32 => format!("cy_py_from_float({v})"),
            TyK::Bool => format!("cy_py_from_bool({v})"),
            TyK::Str => format!("cy_py_from_str({v})"),
            TyK::Py => format!("bg_py_ref({v})"),
            TyK::Unit => format!("({{ {v}; cy_py_none(); }})"),
            _ => format!("{}({v})", self.py_ref_fn(t)),
        }
    }

    fn py_ref_fn(&mut self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        let n = format!("topy{}", t.0);
        if !self.helper_done.insert((6, t)) {
            return n;
        }
        let ct = self.cty(t);
        writeln!(self.protos, "static void* {n}({ct} v);").unwrap();
        let body = match self.k(t) {
            TyK::List(x) => match self.k(x) {
                TyK::F64 => "return cy_py_list_f64(v->data, CY_LEN(v));".to_string(),
                TyK::Int(IntK::I64) => "return cy_py_list_i64(v->data, CY_LEN(v));".to_string(),
                TyK::Int(IntK::U8) => "return cy_py_from_bytes(v);".to_string(),
                _ => {
                    let e = self.py_ref(x, "v->data[i]");
                    format!("const i64 n = CY_LEN(v); void* r = cy_py_new_list(n); for (i64 i = 0; i < n; i++) cy_py_list_put(r, i, {e}); return r;")
                }
            },
            TyK::Tuple(ts) => {
                let mut s = format!("void* r = cy_py_new_tuple({}); ", ts.len());
                for (i, x) in ts.iter().enumerate() {
                    let e = self.py_ref(*x, &format!("v.f{i}"));
                    write!(s, "cy_py_tuple_put(r, {i}, {e}); ").unwrap();
                }
                s + "return r;"
            }
            TyK::Dict(k, x) => {
                let (d, a, b) = (self.tname(t), self.py_ref(k, "v->ents[i].key"), self.py_ref(x, "v->ents[i].val"));
                format!("void* r = cy_py_new_dict(); for (i64 i = 0; (i = {d}_next(v, i)) >= 0; i++) {{ void* k = {a}; cy_py_dict_put(r, k, {b}); }} return r;")
            }
            TyK::Set(x) => {
                let (d, a) = (self.tname(t), self.py_ref(x, "v->ents[i].key"));
                format!("void* r = cy_py_new_set(); for (i64 i = 0; (i = {d}_next(v, i)) >= 0; i++) cy_py_set_put(r, {a}); return r;")
            }
            TyK::Opt(x) => {
                let (test, val) = (self.there(t, "v"), self.inner(t, "v"));
                let e = self.py_ref(x, &val);
                format!("return {test} ? {e} : cy_py_none();")
            }
            _ => unreachable!("the checker rejects this conversion"),
        };
        writeln!(self.helpers, "static void* {n}({ct} v) {{ {body} }}").unwrap();
        n
    }

    /// Borrowed reference to a Cypra value of type `t`.
    pub fn py_value(&mut self, t: Ty, o: &str, loc: &str) -> String {
        match self.k(t) {
            TyK::Int(IntK::I64) => format!("cy_py_to_int({o}, {loc})"),
            TyK::Int(IntK::U64) => format!("cy_py_to_uint({o}, {loc})"),
            TyK::Int(k) => {
                let (n, c) = (self.tmp(), k.c_name());
                format!("({{ i64 {n} = cy_py_to_int({o}, {loc}); if (CY_UNLIKELY({n} != ({c}){n})) cy_fail_overflow({loc}); ({c}){n}; }})")
            }
            TyK::F64 => format!("cy_py_to_float({o}, {loc})"),
            TyK::F32 => format!("((f32)cy_py_to_float({o}, {loc}))"),
            TyK::Bool => format!("cy_py_to_bool({o}, {loc})"),
            TyK::Str => format!("cy_py_to_str({o}, {loc})"),
            TyK::Py => format!("cy_py_wrap({o})"),
            TyK::Unit => format!("((void){o})"),
            TyK::List(x) if self.c.t.sh(x) == U8 => format!("cy_py_to_bytes({o}, {loc})"),
            _ => format!("{}({o}, {loc})", self.py_value_fn(t)),
        }
    }

    fn py_value_fn(&mut self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        let n = format!("ofpy{}", t.0);
        if !self.helper_done.insert((7, t)) {
            return n;
        }
        let (ct, c, shown) = (self.cty(t), self.tname(t), c_str(&self.c.t.show(t)));
        writeln!(self.protos, "static {ct} {n}(void* o, const CyLoc* loc);").unwrap();
        let body = match self.k(t) {
            TyK::List(x) => {
                let fast = match self.k(x) {
                    TyK::F64 => "f64",
                    TyK::Int(IntK::I64) => "i64",
                    _ => "",
                };
                let mut s = String::new();
                if !fast.is_empty() {
                    write!(s, "i64 m = 0; if (cy_py_copy_{fast}(o, 0, &m, loc)) {{ {c}* r = {c}_new(m); if (m) cy_py_copy_{fast}(o, r->data, &m, loc); CY_SET_LEN(r, m); return r; }} ").unwrap();
                }
                let e = self.py_value(x, "cy_py_item(e, i)", "loc");
                s + &format!("CyPy* e = cy_py_elements(o, -1, {shown}, loc); const i64 n = cy_py_count(e); {c}* r = {c}_new(n); for (i64 i = 0; i < n; i++) {c}_push(r, {e}); cy_py_drop(e); return r;")
            }
            TyK::Tuple(ts) => {
                let mut s = format!("CyPy* e = cy_py_elements(o, {}, {shown}, loc); {ct} r = {{0}}; ", ts.len());
                for (i, x) in ts.iter().enumerate() {
                    let e = self.py_value(*x, &format!("cy_py_item(e, {i})"), "loc");
                    write!(s, "r.f{i} = {e}; ").unwrap();
                }
                s + "cy_py_drop(e); return r;"
            }
            TyK::Set(x) => {
                let e = self.py_value(x, "cy_py_item(e, i)", "loc");
                format!("CyPy* e = cy_py_elements(o, -1, {shown}, loc); const i64 n = cy_py_count(e); {c}* r = {c}_new(n); for (i64 i = 0; i < n; i++) (void){c}_add(r, {e}); cy_py_drop(e); return r;")
            }
            TyK::Dict(k, x) => {
                let (kt, a, b) = (self.cty(k), self.py_value(k, "cy_py_item(e, i)", "loc"), self.py_value(x, "cy_py_item(e, i + 1)", "loc"));
                format!("CyPy* e = cy_py_pairs(o, loc); const i64 n = cy_py_count(e); {c}* r = {c}_new(n / 2); for (i64 i = 0; i < n; i += 2) {{ {kt} k = {a}; {c}_set(r, k, {b}); }} cy_py_drop(e); return r;")
            }
            TyK::Opt(x) => {
                let e = self.py_value(x, "o", "loc");
                if self.thin(t) {
                    format!("CyPy b = {{ {{ 0, 0 }}, o }}; return cy_py_is_none(&b) ? {} : {e};", self.none(t))
                } else {
                    format!("CyPy b = {{ {{ 0, 0 }}, o }}; {ct} r = {{0}}; if (!cy_py_is_none(&b)) {{ r.v = {e}; r.has = true; }} return r;")
                }
            }
            _ => unreachable!("the checker rejects this conversion"),
        };
        writeln!(self.helpers, "static {ct} {n}(void* o, const CyLoc* loc) {{ {body} }}").unwrap();
        n
    }

    /// Entry point for Python into Cypra functions of type `t`.
    fn py_thunk(&mut self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        let n = format!("py{}", t.0);
        if !self.helper_done.insert((8, t)) {
            return n;
        }
        let TyK::Fn(ps, r) = self.k(t) else { unreachable!() };
        let (rt, rr) = (self.cty(r), self.ret_type(r));
        let mut s = String::from("CyClosure* c = closure; (void)a; (void)loc; ");
        let (mut tys, mut xs) = (vec!["void*".to_string()], vec!["c->env".to_string()]);
        for (i, p) in ps.iter().enumerate() {
            let (ct, x) = (self.cty(*p), self.py_value(*p, &format!("a[{i}]"), "loc"));
            write!(s, "{ct} p{i} = {x}; ").unwrap();
            tys.push(ct);
            xs.push(format!("p{i}"));
        }
        let call = self.from_ret(r, format!("(({rr} (*)({}))c->code)({})", tys.join(", "), xs.join(", ")));
        if matches!(self.k(r), TyK::Unit | TyK::Never) {
            write!(s, "{call}; return cy_py_none();").unwrap();
        } else {
            let x = self.py_ref(r, "r");
            write!(s, "{rt} r = {call}; return {x};").unwrap();
        }
        writeln!(self.protos, "static void* {n}(void* closure, void* const* a, const CyLoc* loc);").unwrap();
        writeln!(self.helpers, "static void* {n}(void* closure, void* const* a, const CyLoc* loc) {{ {s} }}").unwrap();
        n
    }
}
