//! Generated helpers: showing, comparing and hashing values, and container instantiation.
use super::*;

impl Gen<'_> {
    /// Statement that appends a value's text to a string builder.
    pub fn show(&mut self, t: Ty, sb: &str, v: &str, repr: bool) -> String {
        match self.k(t) {
            TyK::Int(IntK::U64) => format!("cy_sb_u64({sb}, {v});"),
            TyK::Int(_) if self.f.printing => format!("cy_sb_i64({sb}, {v});"),
            TyK::Int(_) => format!("cy_sb_num({sb}, {v});"),
            TyK::F64 => format!("cy_sb_f64({sb}, {v});"),
            TyK::F32 => format!("cy_sb_f32({sb}, {v});"),
            TyK::Bool => format!("cy_sb_bool({sb}, {v});"),
            TyK::Py => format!("cy_sb_str({sb}, cy_py_{}({v}, 0));", if repr { "repr" } else { "str" }),
            TyK::Str if repr => format!("cy_sb_repr({sb}, {v});"),
            TyK::Str => format!("cy_sb_str({sb}, {v});"),
            TyK::CStr => format!("cy_sb_str({sb}, cy_str_z({v}));"),
            TyK::Unit | TyK::Never => format!("{{ {v}; cy_sb_lit({sb}, \"None\", 4); }}"),
            // bytes
            TyK::List(x) if self.c.t.sh(x) == U8 => format!("cy_sb_bytes({sb}, (CyListU8*){v});"),
            _ => {
                let f = self.show_fn(t, repr);
                format!("{f}({sb}, {v});")
            }
        }
    }

    fn show_fn(&mut self, t: Ty, repr: bool) -> String {
        let t = self.c.t.sh(t);
        // only classes distinguish str from repr
        let repr = repr || !matches!(self.k(t), TyK::Adt(..) | TyK::Opt(_));
        let n = format!("{}{}", if repr { "sr" } else { "ss" }, t.0);
        if !self.helper_done.insert((if repr { 1 } else { 2 }, t)) {
            return n;
        }
        let ct = self.cty(t);
        writeln!(self.protos, "static void {n}(CySB* sb, {ct} v);").unwrap();
        let mut b = String::new();
        let lit = |s: &str| format!("cy_sb_lit(sb, {}, {});", c_str(s), s.len());
        match self.k(t) {
            TyK::Opt(x) => {
                let (test, val) = (self.there(t, "v"), self.inner(t, "v"));
                let s = self.show(x, "sb", &val, repr);
                writeln!(b, "  if ({test}) {{ {s} }} else {}", lit("None")).unwrap();
            }
            TyK::Tuple(items) => {
                writeln!(b, "  {}", lit("(")).unwrap();
                for (i, x) in items.iter().enumerate() {
                    if i > 0 {
                        writeln!(b, "  {}", lit(", ")).unwrap();
                    }
                    let s = self.show(*x, "sb", &format!("v.f{i}"), true);
                    writeln!(b, "  {s}").unwrap();
                }
                writeln!(b, "  {}", lit(if items.len() == 1 { ",)" } else { ")" })).unwrap();
            }
            TyK::List(x) if self.k(x) == TyK::Int(IntK::U8) => writeln!(b, "  cy_sb_bytes(sb, v);").unwrap(),
            TyK::List(x) => {
                let s = self.show(x, "sb", "v->data[i]", true);
                writeln!(b, "  if (!bg_show_enter(v)) {{ {} return; }}\n  {}\n  for (i64 i = 0; i < CY_LEN(v); i++) {{ if (i) {} {s} }}\n  {}\n  bg_depth--;", lit("[...]"), lit("["), lit(", "), lit("]")).unwrap();
            }
            TyK::Set(x) => {
                let (c, s) = (self.tname(t), self.show(x, "sb", "v->ents[i].key", true));
                writeln!(b, "  if (!v->count) {{ {} return; }}\n  bool c = false;\n  {}\n  for (i64 i = 0; (i = {c}_next(v, i)) >= 0; i++) {{ if (c) {} c = true; {s} }}\n  {}", lit("set()"), lit("{"), lit(", "), lit("}")).unwrap();
            }
            TyK::Dict(k, x) => {
                let c = self.tname(t);
                let (s, r) = (self.show(k, "sb", "v->ents[i].key", true), self.show(x, "sb", "v->ents[i].val", true));
                writeln!(b, "  if (!bg_show_enter(v)) {{ {} return; }}\n  bool c = false;\n  {}\n  for (i64 i = 0; (i = {c}_next(v, i)) >= 0; i++) {{ if (c) {} c = true; {s} {} {r} }}\n  {}\n  bg_depth--;", lit("{...}"), lit("{"), lit(", "), lit(": "), lit("}")).unwrap();
            }
            TyK::Adt(c, _) => self.show_adt(&mut b, t, c, repr),
            k => {
                let what = match k {
                    TyK::File => "<file>",
                    TyK::Fn(..) | TyK::Item(_) => "<function>",
                    TyK::Iter(_) => "<iterator>",
                    TyK::Task(_) => "<task>",
                    TyK::Chan(_) => "<channel>",
                    _ => "<pointer>",
                };
                writeln!(b, "  (void)v; {}", lit(what)).unwrap();
            }
        }
        writeln!(self.helpers, "static void {n}(CySB* sb, {ct} v) {{\n{b}}}").unwrap();
        n
    }

    fn show_adt(&mut self, b: &mut String, t: Ty, c: u32, repr: bool) {
        let def = self.c.class_def(c).clone();
        let ci = self.c.class_inst(t).expect("checked class");
        if matches!(def.kind, ClassKind::Class | ClassKind::Trait) {
            // the object may be of a subclass
            let mut cases = String::new();
            let mut seen = HashSet::new();
            for i in 0..self.c.class_insts.len() {
                let u = self.c.class_insts[i].ty;
                if u == t || self.class_kind(u) != Some(ClassKind::Class) || !self.c.is_sub(u, t).unwrap_or(false) {
                    continue;
                }
                if !seen.insert(self.tid(u)) {
                    continue;
                }
                let (tid, f, uc) = (self.tid(u), self.show_fn(u, repr), self.cty(u));
                writeln!(cases, "    case {tid}: {f}(sb, ({uc})v); return;").unwrap();
            }
            if !cases.is_empty() {
                writeln!(b, "  switch (((CyObj*)v)->tid) {{\n{cases}    default: break;\n  }}").unwrap();
            }
            if def.kind == ClassKind::Trait {
                return;
            }
        }
        let names: &[&str] = if repr { &["__repr__"] } else { &["__str__", "__repr__"] };
        for m in names {
            if let Some(i) = self.c.dunders.iter().find(|((x, n), _)| *x == t && n == m).map(|(_, i)| *i) {
                let f = self.func(i);
                let me = self.self_arg(i, "v");
                writeln!(b, "  cy_sb_str(sb, cy_s({f}({me})));").unwrap();
                return;
            }
        }
        let lit = |s: &str| format!("cy_sb_lit(sb, {}, {});", c_str(s), s.len());
        if def.kind == ClassKind::Enum {
            let vars = self.c.class_insts[ci].variants.clone();
            let me = if self.value_enum(t) { format!("(const void*)(uintptr_t){}", self.value_key(t, "v")) } else { "v".into() };
            writeln!(b, "  switch ({}) {{", self.enum_tag(t, "v")).unwrap();
            for (i, (name, fs)) in vars.iter().enumerate() {
                write!(b, "    case {}: {{ {} ", self.enum_case(t, i as u32), lit(&format!("{}.{name}", def.name))).unwrap();
                if !fs.is_empty() {
                    write!(b, "if (!bg_show_enter({me})) {{ {} return; }} {} ", lit("(...)"), lit("(")).unwrap();
                    for (j, (_, ft)) in fs.iter().enumerate() {
                        if j > 0 {
                            write!(b, "{} ", lit(", ")).unwrap();
                        }
                        let x = self.enum_field(t, i as u32, j as u32, "v");
                        let s = self.show(*ft, "sb", &x, true);
                        write!(b, "{s} ").unwrap();
                    }
                    write!(b, "{} bg_depth--; ", lit(")")).unwrap();
                }
                writeln!(b, "break; }}").unwrap();
            }
            b.push_str("  }\n");
            return;
        }
        let fields = self.c.class_insts[ci].fields.clone();
        let (dot, name) = (if def.kind == ClassKind::Struct { "." } else { "->" }, self.c.t.show(t));
        let me = if def.kind == ClassKind::Struct { "&v" } else { "v" };
        writeln!(b, "  if (!bg_show_enter({me})) {{ {} return; }}\n  {}", lit(&if def.data.is_some() { "...".into() } else { format!("{name}(...)") }), lit(&format!("{name}("))).unwrap();
        let mut first = true;
        // the late fields that an object has
        let has: Vec<super::late::Has> = (0..fields.len()).map(|i| if def.kind == ClassKind::Struct { super::late::Has::Always } else { self.has_field(t, i as u32) }).collect();
        if has.iter().any(|h| *h != super::late::Has::Always) {
            b.push_str("  bool sep = false;\n");
            for (i, f) in fields.iter().enumerate() {
                if f.ty == PTR || !f.opts.repr || (f.name.starts_with('_') && def.data.is_none() && !def.named) || has[i] == super::late::Has::Never {
                    continue;
                }
                // a dataclass shows its fields only, as in Python, not the attributes that objects get later
                if def.data.is_some() && !self.c.data_field(ci, i) {
                    continue;
                }
                let v = self.field_of(t, i as u32, "v");
                let s = self.show(f.ty, "sb", &v, true);
                let test = self.has_text(t, i as u32, "v");
                writeln!(b, "  if ({test}) {{ if (sep) {} {} {s} sep = true; }}", lit(", "), lit(&format!("{}=", f.name))).unwrap();
            }
            writeln!(b, "  {}\n  bg_depth--;", lit(")")).unwrap();
            return;
        }
        for (i, f) in fields.iter().enumerate() {
            if f.ty == PTR || !f.opts.repr || (f.name.starts_with('_') && def.data.is_none() && !def.named) {
                continue;
            }
            writeln!(b, "  {}", lit(&format!("{}{}=", if first { "" } else { ", " }, f.name))).unwrap();
            first = false;
            let v = if def.kind == ClassKind::Struct { format!("v{dot}{}", self.member(t, i)) } else { self.field_of(t, i as u32, "v") };
            let s = self.show(f.ty, "sb", &v, true);
            if f.late && self.never_zero(f.ty) {
                writeln!(b, "  if (!{}) {} else {{ {s} }}", self.there(f.ty, &v), lit("<unset>")).unwrap();
            } else {
                writeln!(b, "  {s}").unwrap();
            }
        }
        writeln!(b, "  {}\n  bg_depth--;", lit(")")).unwrap();
    }

    /// The function that raises "7 is not in list" for a value of type `t`
    pub fn not_in_list(&mut self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        let n = format!("ni{}", t.0);
        if self.helper_done.insert((9, t)) {
            let (ct, show) = (self.cty(t), self.show(t, "out", "x", true));
            writeln!(self.protos, "static CY_COLD CY_NORET void {n}({ct} x, const CyLoc* loc);").unwrap();
            writeln!(self.helpers, "static CY_COLD CY_NORET void {n}({ct} x, const CyLoc* loc) {{ CySB sb, *out = &sb; cy_sb_init(out); {show}; cy_raise(CY_E_VALUE, loc, \"%.*s is not in list\", (int)(sb.len < 100000 ? sb.len : 100000), sb.p); }}").unwrap();
        }
        n
    }

    /// Can an object of this class lead back to itself, through its fields and what they hold?
    pub fn leads_back(&self, t: Ty) -> bool {
        let me = self.c.t.sh(t);
        let (mut seen, mut todo, mut first) = (HashSet::new(), vec![me], true);
        while let Some(x) = todo.pop() {
            let x = self.c.t.sh(x);
            if x == me && !std::mem::take(&mut first) {
                return true;
            }
            if x != me && !seen.insert(x) {
                continue;
            }
            match self.c.class_map.get(&x) {
                Some(i) => {
                    let c = &self.c.class_insts[*i];
                    todo.extend(c.fields.iter().map(|f| f.ty).chain(c.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1))));
                }
                None => todo.extend(self.c.t.children(x)),
            }
        }
        false
    }

    fn self_arg(&mut self, i: InstId, v: &str) -> String {
        if self.self_by_ptr(i) {
            return format!("&{v}"); // a parameter of the helper function: a copy, whose place nobody else knows (see `was_class`)
        }
        let owner = self.c.insts[i as usize].self_ty.unwrap();
        format!("({}){v}", self.cty(owner))
    }

    fn dunder(&self, t: Ty, m: &'static str) -> Option<InstId> {
        self.c.dunders.get(&(self.c.t.sh(t), m)).copied()
    }
    /// The body of a helper: what special method `i` gives for `a` and perhaps `b`, inside of `form`. A method that always raises gives nothing.
    fn ask(&mut self, i: InstId, a: &str, b: Option<&str>, form: &str) -> String {
        let (f, me) = (self.func(i), self.self_arg(i, a));
        let arg = match b {
            Some(b) => {
                let pt = self.c.insts[i as usize].params[0];
                if self.is_ptr(pt) { format!(", ({}){b}", self.cty(pt)) } else { format!(", {b}") }
            }
            None => String::new(),
        };
        if self.c.insts[i as usize].raises { format!("{f}({me}{arg}); __builtin_unreachable();") } else { format!("return {};", form.replace('@', &format!("{f}({me}{arg})"))) }
    }
    /// The classes `y` below each class `x` of the type `t` whose objects are asked before those of `x` when both meet in the operator with the method `m`
    /// of the right side: with a comparison those that have it, with other operators those that have their own version of it.
    pub fn below_fn(&mut self, t: Ty, m: &str) -> String {
        let t = self.c.t.sh(t);
        let n = format!("below{}{}", t.0, m.trim_matches('_'));
        if !self.below_done.insert(n.clone()) {
            return n;
        }
        let all: Vec<Ty> = (0..self.c.class_insts.len()).map(|i| self.c.class_insts[i].ty).filter(|u| self.c.t.open_var(*u).is_none() && self.class_kind(*u) == Some(ClassKind::Class)).collect();
        let family: Vec<Ty> = all.into_iter().filter(|u| self.c.is_below(*u, t).unwrap_or(false)).collect();
        let version = |g: &mut Self, u: Ty| -> Option<usize> {
            let names: &[&str] = if m == "__ne__" { &["__ne__", "__eq__"] } else { std::slice::from_ref(&m) };
            names.iter().find_map(|n| g.c.find_method(u, n).ok().flatten()).map(|m| crate::check::def_key(&m.def))
        };
        let compares = matches!(m, "__eq__" | "__ne__" | "__lt__" | "__le__" | "__gt__" | "__ge__");
        let (mut cases, mut seen) = (String::new(), HashSet::new());
        for x in &family {
            let (tid, own) = (self.tid(*x), version(self, *x));
            if !seen.insert(tid) {
                continue;
            }
            let mut ids = vec![];
            for y in &family {
                if x != y && self.c.is_below(*y, *x).unwrap_or(false) {
                    let v = version(self, *y);
                    if v.is_some() && (compares || v != own) {
                        ids.push(self.tid(*y));
                    }
                }
            }
            ids.sort();
            ids.dedup();
            if !ids.is_empty() {
                let test: Vec<String> = ids.iter().map(|i| format!("b == {i}")).collect();
                writeln!(cases, "    case {tid}: return {};", test.join(" || ")).unwrap();
            }
        }
        writeln!(self.protos, "static inline bool {n}(u32 b, u32 a);").unwrap();
        writeln!(self.helpers, "static inline bool {n}(u32 b, u32 a) {{\n  if (a == b) return false;\n  switch (a) {{\n{cases}    default: return false;\n  }}\n}}").unwrap();
        n
    }

    pub fn eq_text(&mut self, t: Ty, a: &str, b: &str) -> String {
        match self.k(t) {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Ptr => format!("({a} == {b})"),
            TyK::Str => format!("cy_str_eq({a}, {b})"),
            TyK::Py => format!("cy_py_test(CY_PY_EQ, {a}, {b}, 0)"),
            TyK::Never => format!("(({a}), ({b}), false)"),
            TyK::Adt(..) if self.plain_enum(t) => format!("({a} == {b})"),
            TyK::Adt(..) if self.class_kind(t) != Some(ClassKind::Struct) && self.class_kind(t) != Some(ClassKind::Enum) && self.dunder(t, "__eq__").is_none() => format!("((void*){a} == (void*){b})"),
            _ => {
                let f = self.eq_fn(t);
                format!("{f}({a}, {b})")
            }
        }
    }

    /// The C function that calls the __deepcopy__ of an object, if its class has one
    pub fn own_copy(&mut self) -> &'static str {
        if self.helper_done.insert((13, STR)) {
            writeln!(self.protos, "static CyObj* own_copy(CyObj* o);").unwrap();
            let mut all: Vec<(Ty, InstId)> = self.c.dunders.iter().filter(|((t, n), _)| *n == "__deepcopy__" && self.is_ptr(*t)).map(|((t, _), i)| (*t, *i)).collect();
            all.sort();
            let mut b = String::new();
            for (t, i) in all {
                let (f, me, tid) = (self.func(i), self.self_arg(i, "o"), self.tid(t));
                let memo = self.c.insts[i as usize].params[0];
                let empty = exprs::te(TX::Str(String::new()), STR, Span::default());
                let memo = self.ex(&exprs::te(TX::Dict(vec![(empty.clone(), empty)]), memo, Span::default()));
                write!(b, "if (o->tid == {tid}) return (CyObj*){f}({me}, {memo}); ").unwrap();
            }
            writeln!(self.helpers, "static CyObj* own_copy(CyObj* o) {{ {b}return 0; }}").unwrap();
        }
        "own_copy"
    }
    /// `a is b`: the same object. A struct has no identity of its own: the same parts, objects in it by identity.
    pub fn same_text(&mut self, t: Ty, a: &str, b: &str) -> String {
        if self.is_ptr(t) {
            return format!("((void*){a} == (void*){b})");
        }
        if self.is_text(t) {
            return format!("bg_same_text({a}, {b})");
        }
        match self.k(t) {
            TyK::Opt(x) if self.thin(t) => self.same_text(x, a, b),
            TyK::Opt(_) | TyK::Tuple(_) => format!("{}({a}, {b})", self.same_fn(t)),
            TyK::Adt(..) if self.is_struct(t) || self.value_enum(t) => format!("{}({a}, {b})", self.same_fn(t)),
            _ => self.eq_text(t, a, b),
        }
    }

    fn same_fn(&mut self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        let n = format!("same{}", t.0);
        if !self.helper_done.insert((11, t)) {
            return n;
        }
        let ct = self.cty(t);
        writeln!(self.protos, "static bool {n}({ct} a, {ct} b);").unwrap();
        if self.value_enum(t) {
            writeln!(self.funcs, "static bool {n}({ct} a, {ct} b) {{ return {}; }}", self.value_same(t, "a", "b")).unwrap();
            return n;
        }
        let parts: Vec<(Ty, String)> = match self.k(t) {
            TyK::Opt(x) => vec![(x, "v".into())],
            TyK::Tuple(v) => v.iter().enumerate().map(|(i, x)| (*x, format!("f{i}"))).collect(),
            _ => {
                let ci = self.c.class_inst(t).expect("checked class");
                self.c.class_insts[ci].fields.iter().enumerate().map(|(i, f)| (f.ty, self.member(t, i))).collect()
            }
        };
        let mut all: Vec<String> = parts.iter().map(|(x, f)| {
            let e = self.same_text(*x, &format!("a.{f}"), &format!("b.{f}"));
            // nan is the same nan
            if self.c.t.is_float(*x) { format!("({e} || (a.{f} != a.{f} && b.{f} != b.{f}))") } else { e }
        }).collect();
        if all.is_empty() {
            all.push("true".into());
        }
        let test = if matches!(self.k(t), TyK::Opt(_)) { format!("a.has == b.has && (!a.has || {})", all[0]) } else { all.join(" && ") };
        writeln!(self.funcs, "static bool {n}({ct} a, {ct} b) {{ return {test}; }}").unwrap();
        n
    }

    pub fn eq_fn(&mut self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        let n = format!("eq{}", t.0);
        if !self.helper_done.insert((3, t)) {
            return n;
        }
        let ct = self.cty(t);
        writeln!(self.protos, "static bool {n}({ct} a, {ct} b);").unwrap();
        let body = match self.k(t) {
            TyK::Opt(x) => {
                let e = self.eq_text(x, &self.inner(t, "a"), &self.inner(t, "b"));
                let (p, q) = (self.there(t, "a"), self.there(t, "b"));
                match self.dunder(x, "$none") {
                    // None == x asks x
                    Some(i) => {
                        let (x, y) = (self.inner(t, "a"), self.inner(t, "b"));
                        format!("if (!{p} && !{q}) return true; if (!{q}) {{ {} }} if (!{p}) {{ {} }} return {e};", self.ask(i, &x, None, "@"), self.ask(i, &y, None, "@"))
                    }
                    None => format!("if (!{p} || !{q}) return {p} == {q}; return {e};"),
                }
            }
            TyK::Tuple(v) => {
                let e: Vec<String> = v.iter().enumerate().map(|(i, x)| self.eq_text(*x, &format!("a.f{i}"), &format!("b.f{i}"))).collect();
                format!("return {};", if e.is_empty() { "true".into() } else { e.join(" && ") })
            }
            TyK::List(_) => {
                self.lists.entry(t).or_insert((false, false)).0 = true;
                format!("return {}_eq(a, b);", self.tname(t))
            }
            TyK::Set(_) => format!("return {}_eq(a, b);", self.tname(t)),
            TyK::Dict(..) => {
                self.dicts.insert(t, true);
                format!("return {}_eq(a, b);", self.tname(t))
            }
            TyK::Adt(..) => {
                if let Some(i) = self.dunder(t, "__eq__") {
                    self.ask(i, "a", Some("b"), "@")
                } else {
                    let ci = self.c.class_inst(t).expect("checked class");
                    if self.class_kind(t) == Some(ClassKind::Struct) {
                        let fs = self.c.class_insts[ci].fields.clone();
                        let e: Vec<String> = fs.iter().enumerate().map(|(i, f)| self.eq_text(f.ty, &format!("a.{}", self.member(t, i)), &format!("b.{}", self.member(t, i)))).collect();
                        format!("return {};", if e.is_empty() { "true".into() } else { e.join(" && ") })
                    } else if self.only_whole_numbers(t) {
                        format!("return {};", self.value_same(t, "a", "b"))
                    } else if self.class_kind(t) == Some(ClassKind::Enum) {
                        let vars = self.c.class_insts[ci].variants.clone();
                        let (p, q) = (self.enum_tag(t, "a"), self.enum_tag(t, "b"));
                        let mut s = format!("{}if ({p} != {q}) return false; switch ({p}) {{", if self.is_ptr(t) { "if (a == b) return true; " } else { "" });
                        for (i, (_, fs)) in vars.iter().enumerate() {
                            if fs.is_empty() {
                                continue;
                            }
                            let i = i as u32;
                            let e: Vec<String> = fs.iter().enumerate().map(|(j, (_, ft))| {
                                let (x, y) = (self.enum_field(t, i, j as u32, "a"), self.enum_field(t, i, j as u32, "b"));
                                self.eq_text(*ft, &x, &y)
                            }).collect();
                            write!(s, " case {}: return {};", self.enum_case(t, i), e.join(" && ")).unwrap();
                        }
                        s + " } return true;"
                    } else {
                        "return a == b;".into()
                    }
                }
            }
            _ => "return a == b;".into(),
        };
        writeln!(self.helpers, "static bool {n}({ct} a, {ct} b) {{ {body} }}").unwrap();
        n
    }

    pub fn less_text(&mut self, t: Ty, a: &str, b: &str) -> String {
        match self.k(t) {
            TyK::Never => format!("(({a}), ({b}), false)"), // behind something that always raises
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool => format!("({a} < {b})"),
            TyK::Str => format!("cy_str_lt({a}, {b})"),
            TyK::Py => format!("cy_py_test(CY_PY_LT, {a}, {b}, 0)"),
            _ => {
                let f = self.less_fn(t);
                format!("{f}({a}, {b})")
            }
        }
    }

    pub fn less_fn(&mut self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        let n = format!("less{}", t.0); // not lt: the generator names variables l + t12
        if matches!(self.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str) || !self.helper_done.insert((4, t)) {
            return n;
        }
        let ct = self.cty(t);
        writeln!(self.protos, "static bool {n}({ct} a, {ct} b);").unwrap();
        let body = match self.k(t) {
            // plain numbers: no branches, so that sorting does not mispredict
            TyK::Tuple(v) if !v.is_empty() && v.iter().all(|x| matches!(self.k(*x), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool)) => {
                let last = v.len() - 1;
                let s = (0..last).rev().fold(format!("(a.f{last} < b.f{last})"), |acc, i| format!("((a.f{i} < b.f{i}) | ((a.f{i} == b.f{i}) & {acc}))"));
                format!("return {s};")
            }
            TyK::Tuple(v) => {
                let mut s = String::new();
                for (i, x) in v.iter().enumerate() {
                    let (p, q) = (format!("a.f{i}"), format!("b.f{i}"));
                    if i + 1 == v.len() {
                        write!(s, "return {};", self.less_text(*x, &p, &q)).unwrap();
                    } else {
                        let e = self.eq_text(*x, &p, &q);
                        let l = self.less_text(*x, &p, &q);
                        write!(s, "if (!{e}) return {l}; ").unwrap();
                    }
                }
                if v.is_empty() { "return false;".into() } else { s }
            }
            TyK::List(x) => {
                let (c, e, l) = (self.cty(x), self.eq_text(x, "x", "y"), self.less_text(x, "x", "y"));
                format!("for (i64 i = 0; i < CY_LEN(a) && i < CY_LEN(b); i++) {{ {c} x = a->data[i]; {c} y = b->data[i]; if (!{e}) return {l}; }} return CY_LEN(a) < CY_LEN(b);")
            }
            TyK::Adt(..) => match self.dunder(t, "__lt__") {
                Some(i) => self.ask(i, "a", Some("b"), "@"),
                None => self.no_order(t),
            },
            _ => self.no_order(t),
        };
        writeln!(self.helpers, "static bool {n}({ct} a, {ct} b) {{ {body} }}").unwrap();
        n
    }
    /// `a <= b`: the first parts that are not equal decide. That is `not b < a`, except for floats: nan is neither.
    pub fn most_text(&mut self, t: Ty, a: &str, b: &str) -> String {
        if self.c.t.is_float(t) {
            return format!("({a} <= {b})");
        }
        if !self.has_floats(t) {
            return format!("(!{})", self.less_text(t, b, a));
        }
        let t = self.c.t.sh(t);
        let n = format!("most{}", t.0);
        if self.helper_done.insert((12, t)) {
            let ct = self.cty(t);
            writeln!(self.protos, "static bool {n}({ct} a, {ct} b);").unwrap();
            let body = match self.k(t) {
                TyK::List(x) => {
                    let (c, e, l) = (self.cty(x), self.eq_text(x, "x", "y"), self.most_text(x, "x", "y"));
                    format!("for (i64 i = 0; i < CY_LEN(a) && i < CY_LEN(b); i++) {{ {c} x = a->data[i]; {c} y = b->data[i]; if (!{e}) return {l}; }} return CY_LEN(a) <= CY_LEN(b);")
                }
                TyK::Tuple(v) => v.iter().enumerate().map(|(i, x)| {
                    let (p, q) = (format!("a.f{i}"), format!("b.f{i}"));
                    format!("if (!{}) return {}; ", self.eq_text(*x, &p, &q), self.most_text(*x, &p, &q))
                }).collect::<String>() + "return true;",
                _ => unreachable!("a tuple or a list"),
            };
            writeln!(self.helpers, "static bool {n}({ct} a, {ct} b) {{ {body} }}").unwrap();
        }
        format!("{n}({a}, {b})")
    }
    /// A tuple or a list with floats in it
    fn has_floats(&self, t: Ty) -> bool {
        match self.k(t) {
            TyK::List(x) => self.c.t.is_float(x) || self.has_floats(x),
            TyK::Tuple(v) => v.iter().any(|x| self.c.t.is_float(*x) || self.has_floats(*x)),
            _ => false,
        }
    }
    fn no_order(&self, t: Ty) -> String {
        format!("(void)a; (void)b; cy_raise(CY_E_TYPE, 0, \"%s values have no order, and the parts before them are equal\", {});", c_str(&self.c.t.show(t)))
    }

    pub fn hash_text(&mut self, t: Ty, v: &str) -> String {
        match self.k(t) {
            TyK::Int(_) | TyK::Bool => format!("cy_hash_i64((i64){v})"),
            TyK::F64 | TyK::F32 => format!("cy_hash_f64({v})"),
            TyK::Str => {
                self.hashes_text = true;
                format!("cy_str_hash({v})")
            }
            TyK::Py => format!("cy_py_hash({v}, 0)"),
            _ if self.plain_enum(t) => format!("cy_hash_i64({v})"),
            _ => {
                let f = self.hash_fn(t);
                format!("{f}({v})")
            }
        }
    }

    fn hash_fn(&mut self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        let n = format!("hs{}", t.0);
        if !self.helper_done.insert((5, t)) {
            return n;
        }
        let ct = self.cty(t);
        writeln!(self.protos, "static u64 {n}({ct} v);").unwrap();
        let fold = |g: &mut Self, fs: Vec<(Ty, String)>| {
            let mut s = String::from("u64 h = 0x9E3779B97F4A7C15ull; ");
            for (t, v) in fs {
                write!(s, "h = cy_hash_combine(h, {}); ", g.hash_text(t, &v)).unwrap();
            }
            s + "return h;"
        };
        let body = match self.k(t) {
            TyK::Opt(x) => {
                let (test, val) = (self.there(t, "v"), self.inner(t, "v"));
                let h = self.hash_text(x, &val);
                format!("return {test} ? {h} : 0x5bd1e995;")
            }
            TyK::Tuple(v) => fold(self, v.into_iter().enumerate().map(|(i, x)| (x, format!("v.f{i}"))).collect()),
            TyK::Adt(..) => {
                if let Some(i) = self.dunder(t, "__hash__") {
                    self.ask(i, "v", None, "cy_hash_i64(@)")
                } else {
                    let ci = self.c.class_inst(t).expect("checked class");
                    match self.class_kind(t) {
                        Some(ClassKind::Struct) => {
                            let fs = self.c.class_insts[ci].fields.iter().enumerate().map(|(i, f)| (f.ty, format!("v.{}", self.member(t, i)))).collect();
                            fold(self, fs)
                        }
                        Some(ClassKind::Enum) => {
                            let vars = self.c.class_insts[ci].variants.clone();
                            let mut s = format!("u64 h = 0; switch ({}) {{", self.enum_tag(t, "v"));
                            for (i, (_, fs)) in vars.iter().enumerate() {
                                write!(s, " case {}: {{ h = {}; ", self.enum_case(t, i as u32), i + 1).unwrap();
                                for (j, (_, ft)) in fs.iter().enumerate() {
                                    let x = self.enum_field(t, i as u32, j as u32, "v");
                                    let h = self.hash_text(*ft, &x);
                                    write!(s, "h = cy_hash_combine(h, {h}); ").unwrap();
                                }
                                s.push_str("break; }");
                            }
                            s + " } return cy_mix(h);"
                        }
                        _ if self.bare_class(t) => "return cy_mix((u64)(uintptr_t)v);".into(),
                        _ => "return cy_hash_id(v);".into(),
                    }
                }
            }
            _ => "return cy_mix((u64)(uintptr_t)v);".into(),
        };
        writeln!(self.helpers, "static u64 {n}({ct} v) {{ {body} }}").unwrap();
        n
    }

    // ---------------------------------------------------------------- container instantiation

    pub fn list_deps(&mut self, t: Ty, f: (bool, bool)) {
        let TyK::List(x) = self.k(t) else { return };
        if f.0 {
            self.eq_text(x, "a", "b");
        }
        if f.1 {
            self.less_text(x, "a", "b");
        }
    }
    pub fn list_inst(&mut self, o: &mut String, t: Ty, f: (bool, bool)) {
        let TyK::List(x) = self.k(t) else { return };
        let (n, ct, a, b) = (self.tname(t), self.cty(x), self.tid(t), self.buf_tid(t));
        writeln!(o, "#define L {n}\n#define T {ct}\n#define L_TID {a}\n#define B_TID {b}\n#define L_HASPTR {}", self.has_ptrs(x) as u8).unwrap();
        if f.0 {
            writeln!(o, "#define L_EQ(a, b) {}", self.eq_text(x, "a", "b")).unwrap();
        }
        if f.1 {
            writeln!(o, "#define L_LT(a, b) {}", self.less_text(x, "a", "b")).unwrap();
            o.push_str(&self.sort_codes(x));
        }
        o.push_str("#include \"list.h\"\n");
    }
    pub fn dict_deps(&mut self, t: Ty, f: bool) {
        let TyK::Dict(k, v) = self.k(t) else { return };
        self.eq_text(k, "a", "b");
        self.hash_text(k, "k");
        self.show(k, "sb", "k", true);
        if f {
            self.eq_text(v, "a", "b");
        }
    }
    pub fn dict_inst(&mut self, o: &mut String, t: Ty, f: bool) {
        let TyK::Dict(k, v) = self.k(t) else { return };
        let (n, kc, vc, a, b) = (self.tname(t), self.cty(k), self.cty(v), self.tid(t), self.buf_tid(t));
        writeln!(o, "#define D {n}\n#define E {n}E\n#define K {kc}\n#define V {vc}\n#define D_TID {a}\n#define E_TID {b}").unwrap();
        writeln!(o, "#define K_HASH(k) {}\n#define K_EQ(a, b) {}\n#define K_REPR(sb, k) {}", self.key_hash(k), self.eq_text(k, "a", "b"), self.show(k, "sb", "k", true)).unwrap();
        if f {
            writeln!(o, "#define V_EQ(a, b) {}", self.eq_text(v, "a", "b")).unwrap();
        }
        o.push_str("#include \"dict.h\"\n");
    }
    pub fn set_deps(&mut self, t: Ty) {
        let TyK::Set(k) = self.k(t) else { return };
        self.eq_text(k, "a", "b");
        self.hash_text(k, "k");
        self.show(k, "sb", "k", true);
    }
    pub fn set_inst(&mut self, o: &mut String, t: Ty) {
        let TyK::Set(k) = self.k(t) else { return };
        let (n, kc, a, b) = (self.tname(t), self.cty(k), self.tid(t), self.buf_tid(t));
        writeln!(o, "#define S {n}\n#define E {n}E\n#define K {kc}\n#define S_TID {a}\n#define E_TID {b}").unwrap();
        writeln!(o, "#define K_HASH(k) {}\n#define K_EQ(a, b) {}\n#define K_REPR(sb, k) {}\n#include \"set.h\"", self.key_hash(k), self.eq_text(k, "a", "b"), self.show(k, "sb", "k", true)).unwrap();
    }
    pub fn sortkey_inst(&mut self, o: &mut String, t: Ty, k: Ty) {
        let (n, tc, kc) = (format!("SK{}_{}", t.0, k.0), self.cty(t), self.cty(k));
        let pair = self.c.t.mk(TyK::Tuple(vec![k, t]));
        let lt = self.c.t.list(pair);
        // the sort buffer has the same layout as a list of (key, value) tuples
        let tid = self.sort_tid(lt, pair);
        let hp = self.has_ptrs(pair) as u8;
        writeln!(o, "#define S {n}\n#define T {tc}\n#define K {kc}\n#define SK_HASPTR {hp}\n#define SK_TID {tid}\n#define K_LT(a, b) {}\n{}#include \"sortkey.h\"", self.less_text(k, "a", "b"), self.sort_codes(k)).unwrap();
    }
    /// The macros of runtime/sortcode.h for keys that are texts or tuples of numbers and texts; empty for all others
    fn sort_codes(&self, k: Ty) -> String {
        fn parts(g: &Gen, t: Ty, at: String, out: &mut Vec<(String, Option<&'static str>)>) -> bool {
            match g.k(t) {
                TyK::Str => out.push((at, None)),
                TyK::Int(k) if k.bits() <= 64 => out.push((at, Some(k.c_name()))),
                TyK::F64 => out.push((at, Some("f64"))),
                TyK::F32 => out.push((at, Some("f32"))),
                TyK::Bool => out.push((at, Some("bool"))),
                TyK::Tuple(v) => return v.iter().enumerate().all(|(i, x)| parts(g, *x, format!("{at}.f{i}"), out)),
                _ => return false,
            }
            true
        }
        let mut v = vec![];
        if !matches!(self.k(k), TyK::Str | TyK::Tuple(_)) || !parts(self, k, "(k)".into(), &mut v) || v.is_empty() || v.len() > 6 {
            return String::new();
        }
        let (mut code, mut texts, mut at) = (vec![], vec![], 0);
        for (x, number) in v {
            if let Some(n) = number {
                code.push(format!("(w)[{at}] = cy_radix_{n}(&{x})"));
                at += 1;
            } else {
                code.push(format!("cy_text_code({x}, (skip)[{}], (w) + {at})", texts.len()));
                texts.push((x, at));
                at += 2;
            }
        }
        let text = texts.iter().enumerate().rev().fold("CY_S_EMPTY".to_string(), |r, (f, (x, _))| format!("(f) == {f} ? {x} : {r}"));
        let places = texts.iter().enumerate().rev().fold("0".to_string(), |r, (f, (_, at))| format!("(f) == {f} ? {at} : {r}"));
        format!("#define K_WORDS {at}\n#define K_TEXTS {}\n#define K_TEXT(k, f) ({text})\n#define K_TEXT_AT(f) ({places})\n#define K_CODE(k, w, skip) ({})\n", texts.len(), code.join(", "))
    }
    fn sort_tid(&mut self, lt: Ty, pair: Ty) -> Tid {
        if let Some(i) = self.tids.get(&(4, lt)) {
            return *i;
        }
        let ct = self.cty(pair);
        let p = self.ptr_paths(pair, "");
        let p = self.offs(&ct, p);
        let r = self.row("sort buffer", if p.is_empty() { "CY_LEAF" } else { "CY_ARRAY" }, &format!("sizeof({ct})"), p, Tid(0));
        self.tids.insert((4, lt), r);
        r
    }
}
