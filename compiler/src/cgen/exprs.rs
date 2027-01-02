//! Expressions. Every expression becomes one C expression; GNU statement expressions hold temporaries.
use super::*;
use crate::ast::{BinOp, CmpOp};

pub const MUTATORS: &[&str] = &[
    "name.del", "print", "eprint", "flush", "iter.throw", "iter.finish", "input", "raise", "open", "next", "next.opt", "never", "unpack.check", "par.store", "par.collect",
    "deep.copy", "list.append", "list.put", "str.pieces", "list.insert", "list.clear", "list.reverse", "list.reserve", "list.pop", "list.pop_at", "list.remove", "list.extend", "list.sort",
    "list.sort_by", "list.set_slice", "list.del", "list.del_slice", "dict.del", "dict.pop", "dict.pop_or", "dict.pop_opt", "dict.popitem", "dict.popfirst", "dict.move", "dict.setdefault",
    "dict.update", "dict.clear", "set.add", "set.remove", "set.discard", "set.pop", "set.clear", "set.update", "file.read", "file.readline",
    "file.readlines", "file.write", "file.read_bytes", "file.write_bytes", "file.flush", "file.close", "task.join", "chan.send", "chan.recv", "chan.try", "chan.len", "chan.close",
];

pub fn const_val(e: &TE) -> Option<i128> {
    match &e.k {
        TX::Int(v) => Some(*v),
        TX::Neg(x) => const_val(x).map(|v| -v),
        TX::Num(x) => const_val(x),
        _ => None,
    }
}

/// Functions of math.h whose arguments or results are checked, see gen.h.
/// Functions of math.h that raise in Python: where the result is not a number though the argument is one, or infinite though the argument is not.
/// The others (atan, tanh, asinh, cbrt, erf, erfc, fabs ...) have a finite result for every number.
const CHECKED_MATH: &[&str] = &["sqrt", "sin", "cos", "tan", "asin", "acos", "acosh", "atanh", "exp", "exp2", "expm1", "sinh", "cosh", "fmod", "log1p", "log2", "log10"];

/// Does an argument of a constructor call something that may make objects of its own?
pub fn makes_objects(e: &TE) -> bool {
    let mut r = false;
    stmts::each_expr(e, &mut |x| r |= matches!(x.k, TX::Call(..) | TX::CallVirt(..) | TX::CallItem(..) | TX::New(..)));
    r
}

impl Gen<'_> {
    /// 0: constant or untouched local; 1: reads memory or may raise; 2: has side effects.
    pub fn eff(&self, e: &TE) -> u8 {
        let own = match &e.k {
            TX::Local(l) => matches!(self.f.locals[*l as usize].store, Store::Cell | Store::EnvCell(_)) as u8,
            TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bool(_) | TX::None | TX::SelfItem => 0,
            TX::Num(_) | TX::Some(_) | TX::IsNone(_) | TX::Not(_) | TX::And(..) | TX::Or(..) | TX::Cond(..) | TX::Tuple(_) | TX::TupleGet(..)
            | TX::VariantIs(..) | TX::VariantField(..) | TX::IsInst(..) | TX::Truthy(_) | TX::Cast(_, false) | TX::Unwrap(_, false) => 0,
            TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallFn(..) | TX::Block(..) | TX::Walrus(..) | TX::WalrusGlobal(..)
            | TX::Spawn(_) => 2,
            // C math functions are pure; some may raise
            TX::CallExtern(i, _) if self.c.of_math(*i) => CHECKED_MATH.contains(&self.c.externs[*i as usize].def.name.as_str()) as u8,
            // functions of the module bits on numbers have no effect at all
            TX::CallExtern(i, _) => match self.c.bits_function(*i) {
                Some(n) if n.starts_with("cyb_load") => 1,
                Some(n) if !n.starts_with("cyb_store") && n != "cyb_append" => 0,
                _ => 2,
            },
            TX::New(i, ..) => if i.is_some() { 2 } else { 1 },
            TX::Variant(_, v) if v.is_empty() || !self.is_ptr(e.ty) => 0,
            TX::Op(n, _) if n.starts_with("py.") => 2,
            TX::Op(n, v) => if MUTATORS.contains(n) || (*n != "len" && v.iter().any(|x| self.user_code(x.ty))) { 2 } else { 1 },
            TX::FStr(p) => if p.iter().any(|x| matches!(x, FP::Val(v, ..) if self.user_code(v.ty))) { 2 } else { 1 },
            TX::Cmp(_, a, _) => if self.user_code(a.ty) { 2 } else { 1 },
            TX::Index(b, _) => if matches!(self.c.t.k(b.ty), TyK::Dict(..)) && self.user_code(b.ty) { 2 } else { 1 },
            TX::Set(_) | TX::Dict(_) => if self.user_code(e.ty) { 2 } else { 1 },
            _ => 1,
        };
        let mut m = own;
        if m < 2 {
            stmts::walk_expr(e, &mut |x| m = m.max(self.eff(x)), &mut |_| {});
        }
        m
    }

    pub fn may_raise(&self, e: &TE) -> bool {
        let own = match &e.k {
            TX::Local(_) | TX::SelfItem | TX::Field(..) | TX::Num(_) | TX::Some(_) | TX::IsNone(_) | TX::Not(_) | TX::And(..) | TX::Or(..) | TX::Cond(..)
            | TX::Tuple(_) | TX::TupleGet(..) | TX::Truthy(_) | TX::Cast(_, false) | TX::Unwrap(_, false) | TX::Op("len" | "list.copy" | "min2" | "max2" | "float.quotient", _) | TX::FStr(_) => false,
            TX::Global { checked, .. } => *checked,
            TX::Bin(op, a, _) => !(self.c.t.is_float(a.ty) && matches!(op, BinOp::Add | BinOp::Sub | BinOp::Mul)) && !matches!(op, BinOp::And | BinOp::Or | BinOp::Xor | BinOp::WAdd | BinOp::WSub | BinOp::WMul),
            TX::Cmp(..) => false,
            _ => self.eff(e) > 0,
        };
        let mut r = own;
        if !r {
            stmts::walk_expr(e, &mut |x| r = r || self.may_raise(x), &mut |_| {});
        }
        r
    }

    /// Can showing, comparing or hashing a value of this type run methods written in Cypra?
    pub fn user_code(&self, t: Ty) -> bool {
        fn go(g: &Gen, t: Ty, seen: &mut HashSet<Ty>) -> bool {
            let t = g.c.t.sh(t);
            if !seen.insert(t) {
                return false;
            }
            if g.c.is_py(t) {
                return true;
            }
            if let TyK::Adt(c, _) = g.c.t.k(t) {
                if g.c.class_def(*c).kind != ClassKind::Struct && g.c.class_def(*c).kind != ClassKind::Enum {
                    return true; // subclasses may define the methods
                }
                if g.c.class_def(*c).methods.iter().any(|m| m.name.starts_with("__") && m.name != "__init__") {
                    return true;
                }
                let Some(ci) = g.c.class_map.get(&t) else { return true };
                let x = &g.c.class_insts[*ci];
                return x.fields.iter().map(|f| f.ty).chain(x.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1))).any(|f| go(g, f, seen));
            }
            g.c.t.children(t).into_iter().any(|c| go(g, c, seen))
        }
        match self.c.t.k(t) {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str => false,
            _ => go(self, t, &mut HashSet::new()),
        }
    }

    /// Upper bound of log2 of the magnitude of an integer expression.
    pub fn bits(&self, e: &TE) -> u32 {
        let of_type = match self.c.t.k(e.ty) {
            TyK::Int(k) => k.bits(),
            TyK::Bool => 1,
            _ => 64,
        };
        if let Some(n) = self.loose_bits(e) {
            return n.min(of_type);
        }
        let r = match &e.k {
            TX::Int(v) => 128 - v.unsigned_abs().leading_zeros(),
            TX::Local(l) => self.f.locals[*l as usize].bits,
            TX::Num(x) if self.c.t.is_int(x.ty) || self.c.t.sh(x.ty) == BOOL => self.bits(x),
            TX::Num(x) if self.f.loose.is_some() && self.c.t.is_float(x.ty) => 31, // see loose_round
            TX::Op("len" | "list.count" | "str.count" | "str.find" | "str.index" | "list.index" | "str.rfind", _) => 47,
            TX::Op("ord", _) => 21,
            TX::Op("int.bit_count" | "int.bit_length", _) => 7,
            TX::Op("abs", v) => self.bits(&v[0]),
            TX::Op("min2" | "max2", v) => self.bits(&v[0]).max(self.bits(&v[1])),
            TX::Bin(op, a, b) => match op {
                BinOp::Add | BinOp::Sub => self.bits(a).max(self.bits(b)) + 1,
                BinOp::Mul => self.bits(a) + self.bits(b),
                BinOp::Mod => self.bits(b),
                BinOp::FloorDiv => self.bits(a),
                BinOp::Shr => self.bits(a),
                BinOp::And if self.nonneg(a) && self.nonneg(b) => self.bits(a).min(self.bits(b)),
                BinOp::And if self.nonneg(b) => self.bits(b),
                BinOp::And if self.nonneg(a) => self.bits(a),
                BinOp::Or => self.bits(a).max(self.bits(b)),
                // -7 ^ 1 is -8
                BinOp::Xor => self.bits(a).max(self.bits(b)) + !(self.nonneg(a) && self.nonneg(b)) as u32,
                BinOp::Pow if const_val(b) == Some(2) => 2 * self.bits(a),
                BinOp::Shl if const_val(b).is_some_and(|c| (0..64).contains(&c)) => self.bits(a) + const_val(b).unwrap() as u32,
                _ => 64,
            },
            TX::Cond(_, a, b) => self.bits(a).max(self.bits(b)),
            TX::Neg(x) => self.bits(x),
            _ => 64,
        };
        let known = self.span_of(e).map_or(64, |(lo, hi)| 128 - lo.unsigned_abs().max(hi.unsigned_abs()).leading_zeros());
        r.min(of_type).min(known)
    }
    pub fn nonneg(&self, e: &TE) -> bool {
        if matches!(self.c.t.k(e.ty), TyK::Int(k) if !k.signed()) || self.span_of(e).is_some_and(|x| x.0 >= 0) {
            return true;
        }
        match &e.k {
            TX::Int(v) => *v >= 0,
            TX::Local(l) => self.f.locals[*l as usize].nonneg,
            TX::Num(x) => self.c.t.sh(x.ty) == BOOL || (self.c.t.is_int(x.ty) && self.nonneg(x)),
            TX::Op("len" | "ord" | "list.count" | "str.count" | "abs" | "int.bit_count" | "int.bit_length", _) => true,
            TX::Bin(BinOp::Add | BinOp::Mul | BinOp::FloorDiv, a, b) => self.nonneg(a) && self.nonneg(b),
            TX::Bin(BinOp::Mod, _, b) => const_val(b).is_some_and(|v| v > 0),
            TX::Bin(BinOp::And, a, b) => self.nonneg(a) || self.nonneg(b),
            TX::Bin(BinOp::Shr | BinOp::Shl, a, _) => self.nonneg(a),
            TX::Bin(BinOp::Or | BinOp::Xor, a, b) => self.nonneg(a) && self.nonneg(b),
            TX::Cond(_, a, b) => self.nonneg(a) && self.nonneg(b),
            _ => false,
        }
    }

    /// Evaluates operands left to right (through temporaries only when the order is observable) and combines them.
    /// `s[lo:hi]` of a text: `f` gets the arguments text, lo, hi, which of them are given, place
    pub fn text_slice(&mut self, e: &TE, f: impl FnOnce(&str) -> String) -> Option<String> {
        let TX::Slice(b, p) = &e.k else { return None };
        if self.c.t.sh(b.ty) != STR || p[2].is_some() {
            return None;
        }
        let has = p[0].is_some() as u8 | (p[1].is_some() as u8) << 1;
        let zero = te(TX::Int(0), INT, e.sp);
        let loc = self.loc(e.sp);
        Some(self.seq(&[b, p[0].as_deref().unwrap_or(&zero), p[1].as_deref().unwrap_or(&zero)], |_, x| f(&format!("{}, {}, {}, {has}, {loc}", x[0], x[1], x[2]))))
    }
    pub fn seq(&mut self, v: &[&TE], f: impl FnOnce(&mut Self, &[String]) -> String) -> String {
        let effs: Vec<u8> = v.iter().map(|e| self.eff(e)).collect();
        let effects = effs.iter().filter(|e| **e == 2).count();
        // C evaluates arguments in any order: the first operand that fails must raise
        let ordered = effects == 0 && v.iter().zip(&effs).filter(|(e, k)| **k == 1 && self.may_raise(e)).count() > 1;
        let live = effs.iter().filter(|e| **e > 0).count();
        let walrus = effects > 0 && v.iter().any(|e| has_walrus(e));
        let xs: Vec<String> = v.iter().map(|e| self.ex(e)).collect();
        if (effects == 0 && !ordered) || (live <= 1 && !walrus) {
            return f(self, &xs);
        }
        let mut pre = String::new();
        let mut names = vec![];
        for ((x, e), k) in xs.into_iter().zip(v).zip(effs) {
            if k == 0 && !walrus || matches!(self.k(e.ty), TyK::Unit | TyK::Never) {
                names.push(x);
                continue;
            }
            let t = self.tmp();
            let ct = self.cty(e.ty);
            write!(pre, "{ct} {t} = {x}; ").unwrap();
            names.push(t);
        }
        let r = f(self, &names);
        format!("({{ {pre}{r}; }})")
    }
    /// Evaluates `x` now, for a use further down
    fn first(&mut self, o: &mut String, ct: &str, x: String) -> String {
        let t = self.tmp();
        write!(o, "{ct} {t} = {x}; ").unwrap();
        t
    }
    pub fn seq_all(&mut self, v: &[TE], f: impl FnOnce(&mut Self, &[String]) -> String) -> String {
        let r: Vec<&TE> = v.iter().collect();
        self.seq(&r, f)
    }

    /// `ptr->field` for class instances, through the struct of the class that declares the field.
    pub fn field_of(&mut self, class: Ty, i: u32, ptr: &str) -> String {
        let mut decl = class;
        loop {
            let ci = self.c.class_inst(decl).expect("checked class");
            let Some(p) = self.c.class_insts[ci].parent else { break };
            let pi = self.c.class_inst(p).expect("checked class");
            if (i as usize) >= self.c.class_insts[pi].fields.len() {
                break;
            }
            decl = p;
        }
        let ct = self.cty(decl);
        let f = if self.tname(decl) == self.tname(class) { format!("{ptr}->f{i}") } else { format!("(({ct}){ptr})->f{i}") };
        // the header of a list that lives inside of the object
        if self.field_inside(class, i).is_some() { format!("(&{f}.l)") } else if self.field_header(class, i) { format!("(&{f})") } else { f }
    }

    pub fn is_lvalue(&self, e: &TE) -> bool {
        match &e.k {
            TX::Local(_) => true,
            TX::Global { .. } | TX::Op("local.checked", _) => true,
            TX::Field(b, ..) => !self.is_struct(b.ty) || self.is_lvalue(b),
            TX::Index(b, _) => matches!(self.c.t.k(b.ty), TyK::List(_) | TyK::Dict(..)),
            TX::Unwrap(b, _) => !self.is_ptr(b.ty) && self.is_lvalue(b),
            TX::TupleGet(b, _) => self.is_lvalue(b),
            _ => false,
        }
    }

    /// Is this place an element of a list, or a part of one that lies inside of it?
    fn in_list(&self, e: &TE) -> bool {
        match &e.k {
            TX::Field(b, ..) => self.is_struct(b.ty) && self.in_list(b),
            TX::Unwrap(b, _) => !self.is_ptr(b.ty) && self.in_list(b),
            TX::TupleGet(b, _) => self.in_list(b),
            TX::Index(b, _) => matches!(self.c.t.k(b.ty), TyK::List(_)),
            _ => false,
        }
    }

    /// C lvalue of a place.
    pub fn place(&mut self, e: &TE) -> String {
        if self.is_narrow() && matches!(e.k, TX::Index(..) | TX::Field(..)) {
            return self.in_full(|g| g.place(e));
        }
        match &e.k {
            TX::Local(l) => self.var(*l),
            TX::Op("local.checked", _) => self.ex_value(e), // a place, also with CYPRA_LISTS=check
            TX::Global { id, checked: true } if self.is_struct(e.ty) => {
                let x = self.ex(e);
                format!("(*({{ {x}; &g{id}; }}))")
            }
            TX::Global { id, .. } => format!("g{id}"),
            TX::Field(b, i, _) if self.is_struct(b.ty) => {
                let x = if self.is_lvalue(b) { self.place(b) } else { self.ex(b) };
                format!("{x}.{}", self.member(b.ty, *i as usize))
            }
            TX::Field(b, i, _) => {
                self.cty(b.ty);
                let h = self.has_field(b.ty, *i);
                if h != super::late::Has::Always {
                    return self.late_place(e, h);
                }
                let x = self.ex(b);
                self.field_of(b.ty, *i, &x)
            }
            TX::Index(b, i) if matches!(self.k(b.ty), TyK::Dict(..)) => {
                let TyK::Dict(k, v) = self.k(b.ty) else { unreachable!() };
                let (dt, n, kc, vc, loc) = (self.cty(b.ty), self.tname(b.ty), self.cty(k), self.cty(v), self.loc(e.sp));
                let (x, ix) = (self.ex(b), self.ex(i));
                let t = self.tmp();
                format!("(*({{ {dt} d{t} = {x}; {kc} k{t} = {ix}; {vc}* {t} = {n}_find(d{t}, k{t}); if (CY_UNLIKELY(!{t})) {n}_get(d{t}, k{t}, {loc}); {t}; }}))")
            }
            TX::Index(b, i) => {
                if let Some((_, x)) = self.f.element.as_ref().filter(|x| x.0 == e as *const TE) {
                    return x.clone();
                }
                if let Some(x) = self.card_index(e, i) {
                    return x;
                }
                if let Some(x) = self.nest_index(e, i) {
                    return x;
                }
                if let Some(x) = self.fixed_index(e, b, i) {
                    return x;
                }
                let ct = self.cty(b.ty);
                let loc = self.loc(e.sp);
                let nn = self.index_check(e, i);
                let test = |ix: &str, l: &str| if nn.is_empty() { ix.to_string() } else { format!("{nn}({ix}, CY_LEN({l}), {loc})") };
                let (x, ix) = (self.ex(b), self.ex(i));
                if matches!(b.k, TX::Local(_)) && self.eff(b) == 0 && self.eff(i) < 2 {
                    return format!("{x}->data[{}]", test(&ix, &x));
                }
                let (l, k) = (self.tmp(), self.tmp());
                format!("(*({{ {ct} {l} = {x}; i64 {k} = {ix}; &{l}->data[{}]; }}))", test(&k, &l))
            }
            TX::TupleGet(b, i) if self.is_lvalue(b) => format!("{}.f{i}", self.place(b)),
            TX::Unwrap(b, false) => {
                let p = self.place(b);
                self.inner(b.ty, &p)
            }
            TX::Unwrap(b, true) => {
                let (ct, t, loc) = (self.cty(b.ty), self.tmp(), self.loc(e.sp));
                let p = self.place(b);
                let (has, v) = (self.there(b.ty, &format!("(*{t})")), self.inner(b.ty, &format!("(*{t})")));
                format!("(*({{ {ct}* {t} = &{p}; if (CY_UNLIKELY(!{has})) {}; &{v}; }}))", self.none_error(e.sp, &loc))
            }
            _ => self.ex(e),
        }
    }

    /// What happens when the value of an `Unwrap` is None
    fn none_error(&self, sp: Span, loc: &str) -> String {
        match self.c.nones.get(&sp) {
            Some((attr, text)) => format!("cy_raise({}, {loc}, \"%s\", {})", if *attr { "CY_E_ATTRIBUTE" } else { "CY_E_TYPE" }, c_str(text)),
            None => format!("cy_fail_none({loc})"),
        }
    }
    pub fn none(&mut self, t: Ty) -> String {
        if self.is_text(t) {
            "CY_S_NONE".into()
        } else if self.is_ptr(t) {
            let ct = self.cty(t);
            format!("(({ct})0)")
        } else {
            let ct = self.cty(t);
            format!("(({ct}){{0}})")
        }
    }
    pub fn some(&mut self, t: Ty, x: &str) -> String {
        if self.thin(t) {
            x.to_string()
        } else {
            let ct = self.cty(t);
            format!("(({ct}){{1, {x}}})")
        }
    }

    pub fn int_lit(&mut self, v: i128, t: Ty) -> String {
        match self.k(t) {
            TyK::F64 => format!("{v}.0"),
            TyK::F32 => format!("{v}.0f"),
            TyK::Int(IntK::I64) if v == i64::MIN as i128 => "INT64_MIN".into(),
            TyK::Int(IntK::I64) if v < 0 => format!("({v}LL)"),
            TyK::Int(IntK::I64) => format!("{v}LL"),
            TyK::Int(IntK::U64) => format!("{v}ULL"),
            TyK::Int(k) => format!("(({})({v}LL))", k.c_name()),
            _ => format!("{v}"),
        }
    }

    pub fn ex(&mut self, e: &TE) -> String {
        if let Some(n) = self.f.ready.get(&(e as *const TE)).cloned() {
            return if self.is_narrow() && self.c.t.sh(e.ty) == INT { format!("((i32){n})") } else { n };
        }
        if self.is_narrow() && matches!(e.k, TX::Index(..) | TX::Field(..) | TX::Global { .. } | TX::Op("len", _)) {
            let x = self.in_full(|g| g.ex(e));
            return if self.c.t.sh(e.ty) == INT { format!("((i32){x})") } else { x };
        }
        let x = match self.home_of(e) {
            Some((name, frame)) => {
                let n = self.home_len(e);
                self.build_home(e, &name, frame, n)
            }
            None => self.region_call(e).unwrap_or_else(|| self.ex_value(e)),
        };
        let x = self.collected(e, x);
        if self.sites.check {
            let x = self.verified_span(e, x);
            self.verified(e, x)
        } else {
            x
        }
    }
    pub fn ex_value(&mut self, e: &TE) -> String {
        match &e.k {
            TX::Int(v) if self.c.t.sh(e.ty) == INT && self.is_narrow() => format!("({v})"),
            TX::Int(v) => self.int_lit(*v, e.ty),
            TX::Float(v) => {
                let s = if v.is_infinite() { "INFINITY".to_string() } else { format!("{v:?}") };
                if self.c.t.sh(e.ty) == F32 { format!("((f32){s})") } else { s }
            }
            TX::Str(s) => self.str_lit(s),
            TX::Bytes(b) => {
                let l: String = b.iter().map(|x| format!("{x},")).collect();
                let t = self.tmp();
                self.cty(e.ty);
                format!("({{ static const u8 a{t}[] = {{ {l}0 }}; CyListU8* {t} = CyListU8_new({n}); CyListU8_append_raw({t}, a{t}, {n}); {t}; }})", n = b.len())
            }
            TX::Bool(b) => if *b { "true" } else { "false" }.into(),
            TX::None => if matches!(self.k(e.ty), TyK::Unit) { "((void)0)".into() } else { self.none(e.ty) },
            TX::Local(_) | TX::Global { .. } if matches!(self.k(e.ty), TyK::Unit | TyK::Never) => "((void)0)".into(), // never reached
            TX::Local(l) => self.var(*l),
            TX::Global { id, checked } => {
                let t = self.c.globals[*id as usize].ty;
                if *checked && (self.is_ptr(t) || self.is_text(t)) && !matches!(self.k(t), TyK::Opt(_)) {
                    let (ct, x, loc) = (self.cty(t), self.tmp(), self.loc(e.sp));
                    let (n, has) = (self.c.globals[*id as usize].name.clone(), self.there(t, &x));
                    return format!("({{ {ct} {x} = g{id}; if (CY_UNLIKELY(!{has})) cy_raise(CY_E_NAME, {loc}, \"name '%s' is not defined\", {}); {x}; }})", c_str(&n));
                }
                if *checked {
                    let (loc, n) = (self.loc(e.sp), self.c.globals[*id as usize].name.clone());
                    return format!("({{ if (CY_UNLIKELY(!set_g{id})) cy_raise(CY_E_NAME, {loc}, \"name '%s' is not defined\", {}); g{id}; }})", c_str(&n));
                }
                format!("g{id}")
            }
            TX::Num(x) if self.c.t.sh(e.ty) == FLOAT && self.c.t.sh(x.ty) == INT && matches!(x.k, TX::Bin(BinOp::Pow, ..)) && const_val(x).is_none() => {
                let TX::Bin(_, a, n) = &x.k else { unreachable!("a power") };
                let loc = self.loc(x.sp);
                self.seq(&[&**a, &**n], |_, v| format!("bg_ipow_float({}, {}, {loc})", v[0], v[1]))
            }
            TX::Num(x) => {
                if let Some(v) = if self.f.loose.is_some() { self.loose_round(e) } else { None } {
                    return v;
                }
                let v = self.ex(x);
                let fits = self.f.loose.as_ref().is_some_and(|l| l.fits.contains(&(e as *const TE)));
                if fits || self.is_sure(e) && !self.sites.check {
                    return format!("(({}){v})", self.cty(e.ty)); // the number fits
                }
                if let (true, TyK::Int(k), true) = (self.f.loose.is_some(), self.k(x.ty), self.c.t.is_float(e.ty)) {
                    return self.loose_float(&v, k, e.ty, x);
                }
                if self.c.t.sh(x.ty) == INT && self.c.t.is_float(e.ty) && self.fits_i32(x) {
                    return format!("(({})(i32){v})", self.cty(e.ty));
                }
                self.num(&v, x.ty, e.ty, e.sp)
            }
            TX::Some(x) => {
                let v = self.ex(x);
                self.some(e.ty, &v)
            }
            TX::Unwrap(x, true) if !self.is_ptr(x.ty) && self.is_lvalue(x) => {
                let _ = x;
                self.place(e)
            }
            TX::Unwrap(x, check) => {
                let v = self.ex(x);
                if !check {
                    return self.inner(x.ty, &v);
                }
                let (t, ct, loc) = (self.tmp(), self.cty(x.ty), self.loc(e.sp));
                format!("({{ {ct} {t} = {v}; if (CY_UNLIKELY(!{})) {}; {}; }})", self.there(x.ty, &t), self.none_error(e.sp, &loc), self.inner(x.ty, &t))
            }
            TX::IsNone(x) => {
                let v = self.ex(x);
                if self.is_ptr(x.ty) { format!("({v} == 0)") } else { format!("(!{})", self.there(x.ty, &v)) }
            }
            TX::Cast(x, check) => {
                let v = self.ex(x);
                if !self.is_ptr(e.ty) || !self.is_ptr(x.ty) {
                    // an enum that is a value: a value of another class is never one, so nobody gets here with it
                    return if self.c.t.sh(x.ty) == self.c.t.sh(e.ty) { v } else { format!("((void){v}, {})", self.none(e.ty)) };
                }
                let ct = self.cty(e.ty);
                if *check {
                    let (t, loc) = (self.tmp(), self.loc(e.sp));
                    let test = self.inst_test(&format!("((CyObj*){t})->tid"), e.ty);
                    let fail = match self.c.casts.get(&e.sp).cloned() {
                        Some(n) => format!("cy_fail_attr({}, {}, {loc})", self.class_name(x.ty, &t), c_str(&n)),
                        None => format!("cy_raise(CY_E_TYPE, {loc}, \"object is not a %s any more\", {})", c_str(&self.c.t.show(e.ty))),
                    };
                    return format!("({{ {ct} {t} = ({ct}){v}; if (CY_UNLIKELY(!({test}))) {fail}; {t}; }})");
                }
                format!("(({ct}){v})")
            }
            TX::ItemFn(x, i) => self.item_fn(x, *i),
            TX::ItemFnLater(..) => unreachable!("resolved by the checker"),
            TX::MakeItem(i, v) => self.make_item(*i, v),
            TX::SelfItem => if self.f.gen { "g->env".into() } else { "env_".into() },
            TX::EnvGet(x, i, k) => {
                let (n, _) = self.env_type(*i);
                format!("(({n}*){})->c{k}", self.ex(x))
            }
            TX::Bin(op, a, b) => {
                // string building: a + b + c allocates once
                if *op == BinOp::Add && self.c.t.sh(e.ty) == STR {
                    if let Some(t) = self.text_sum(e) {
                        return t;
                    }
                }
                // no list for the part of another one that is only copied
                if let (BinOp::Add, TyK::List(_), TX::Slice(from, [lo, hi, None])) = (*op, self.k(e.ty), &b.k) {
                    if self.c.t.sh(from.ty) == self.c.t.sh(e.ty) && !self.is_ready(b) {
                        self.cty(e.ty);
                        let (n, zero) = (self.tname(e.ty), te(TX::Int(0), INT, b.sp));
                        let has = lo.is_some() as u8 | (hi.is_some() as u8) << 1;
                        return self.seq(&[a, from, lo.as_deref().unwrap_or(&zero), hi.as_deref().unwrap_or(&zero)], |_, x| format!("{n}_concat_part({}, {}, {}, {}, {has})", x[0], x[1], x[2], x[3]));
                    }
                }
                let (t, sp, sure, wraps) = (e.ty, e.sp, self.is_sure(e), self.wraps(e));
                self.seq(&[a, b], |g, x| {
                    (g.f.sure, g.f.wraps) = (sure, wraps);
                    g.bin_text(*op, t, &x[0], a.ty, Some(a), &x[1], b.ty, Some(b), sp)
                })
            }
            TX::Cmp(op, a, b) => match self.divides(e) {
                Some(x) => x,
                None => self.cmp(*op, a, b, e.sp),
            },
            TX::Neg(x) => {
                let v = self.ex(x);
                match self.k(e.ty) {
                    TyK::Int(IntK::I64) if self.is_narrow() => format!("((i32)(0 - (u32){v}))"),
                    TyK::Int(IntK::I64) if self.f.loose.is_some() => format!("((i64)(0 - (u64){v}))"),
                    TyK::Int(k) => {
                        if self.bits(x) < k.bits() - 1 || self.is_sure(e) && !self.sites.check {
                            return format!("(-{v})");
                        }
                        let loc = self.loc(e.sp);
                        if k == IntK::I64 { format!("CY_SUB(0, {v}, {loc})") } else { format!("CY_SUBT({}, 0, {v}, {loc})", k.c_name()) }
                    }
                    _ => format!("(-{v})"),
                }
            }
            TX::Inv(x) => {
                let v = self.ex(x);
                let ct = self.cty(e.ty);
                format!("(({ct})~{v})")
            }
            TX::Not(x) => {
                // GCC does not vectorise `!` on a bool in memory
                if let TX::Index(b, _) = &x.k {
                    if matches!(self.k(b.ty), TyK::List(_)) && self.placed(x) && !self.sites.check {
                        return format!("(*(const u8*)&{} ^ 1)", self.place(x));
                    }
                }
                let v = self.ex(x);
                format!("(!{v})")
            }
            TX::And(a, b) | TX::Or(a, b) => {
                let (x, y) = (self.ex(a), self.ex(b));
                let o = if matches!(e.k, TX::And(..)) { "&&" } else { "||" };
                if self.f.middle.is_some() && self.both_sides(a, b, &y) { format!("((bool)({x}) {} (bool)({y}))", &o[1..]) } else { format!("({x} {o} {y})") }
            }
            TX::Truthy(x) => match self.divides(e) {
                Some(r) => r,
                None => self.truthy(x),
            },
            TX::Cond(c, a, b) => {
                let only = self.f.lane && self.c.t.is_float(e.ty) && self.only_calculates(a) && self.only_calculates(b);
                let (c, x, y) = (self.ex(c), self.ex(a), self.ex(b));
                if only && self.lane_text(&x) && self.lane_text(&y) && !x.contains("bad_") && !y.contains("bad_") {
                    return format!("bg_pick{}({c}, {x}, {y})", if self.cty(e.ty) == "f32" { 32 } else { 64 });
                }
                if matches!(self.k(e.ty), TyK::Unit) { format!("({{ if ({c}) {x}; else {y}; }})") } else { format!("({c} ? {x} : {y})") }
            }
            TX::Coalesce(a, b) => {
                let (x, y, t, ct) = (self.ex(a), self.ex(b), self.tmp(), self.cty(a.ty));
                let opt = matches!(self.k(e.ty), TyK::Opt(_));
                if self.thin(a.ty) || opt {
                    format!("({{ {ct} {t} = {x}; {} ? {t} : {y}; }})", self.there(a.ty, &t))
                } else {
                    format!("({{ {ct} {t} = {x}; {t}.has ? {t}.v : {y}; }})")
                }
            }
            TX::List(v) => self.list_lit(e.ty, v),
            TX::Tuple(v) => {
                let ct = self.cty(e.ty);
                if v.is_empty() {
                    return format!("(({ct}){{0}})");
                }
                self.seq_all(v, |_, x| format!("(({ct}){{{}}})", x.join(", ")))
            }
            TX::Set(v) => {
                let (n, t) = (self.tname(e.ty), self.tmp());
                self.cty(e.ty);
                let mut b = format!("({{ {n}* {t} = {n}_new({}); ", v.len());
                // a __hash__ or __eq__ of the program runs when all elements are there
                let late = v.len() > 1 && self.user_code(e.ty);
                let mut all = vec![];
                for x in v {
                    let (y, ct) = (self.ex(x), self.cty(x.ty));
                    all.push(if late { self.first(&mut b, &ct, y) } else { y });
                    if !late {
                        write!(b, "{n}_add({t}, {}); ", all.pop().unwrap()).unwrap();
                    }
                }
                all.iter().for_each(|x| write!(b, "{n}_add({t}, {x}); ").unwrap());
                b + &format!("{t}; }})")
            }
            TX::Dict(v) => {
                let (n, t) = (self.tname(e.ty), self.tmp());
                self.cty(e.ty);
                let mut b = format!("({{ {n}* {t} = {n}_new({}); ", v.len());
                // a long literal runs once: one shared copy of the insertion instead of hundreds
                let set = if v.len() > 6 { format!("{n}_put") } else { format!("{n}_set") };
                if let (TyK::Dict(kt, vt), true) = (self.k(e.ty), v.len() > 6 && !self.helpers.contains(&format!(" {set}("))) {
                    let (kt, vt) = (self.cty(kt), self.cty(vt));
                    writeln!(self.helpers, "static __attribute__((noinline)) void {set}({n}* d, {kt} k, {vt} v) {{ {n}_set(d, k, v); }}").unwrap();
                }
                let late = v.len() > 1 && matches!(self.k(e.ty), TyK::Dict(k, _) if self.user_code(k));
                let mut all = vec![];
                for (k, x) in v {
                    if late {
                        let (y, z, kt, vt) = (self.ex(k), self.ex(x), self.cty(k.ty), self.cty(x.ty));
                        all.push((self.first(&mut b, &kt, y), self.first(&mut b, &vt, z)));
                        continue;
                    }
                    let s = self.seq(&[k, x], |_, x| format!("{set}({t}, {}, {})", x[0], x[1]));
                    write!(b, "{s}; ").unwrap();
                }
                all.iter().for_each(|(k, x)| write!(b, "{set}({t}, {k}, {x}); ").unwrap());
                b + &format!("{t}; }})")
            }
            TX::Block(s, r) => {
                let mut o = String::from("({ ");
                let loops = std::mem::take(&mut self.f.loops);
                self.f.inner += 1;
                self.block(&mut o, s);
                self.f.inner -= 1;
                self.f.loops = loops;
                let x = self.ex(r);
                write!(o, "{x}; }})").unwrap();
                o
            }
            TX::Call(i, v) => {
                if let Some(c) = self.call_itself(*i, v) {
                    return c;
                }
                let c = self.call(*i, v);
                self.from_ret(self.c.insts[*i as usize].ret, c)
            }
            TX::CallItem(i, env, v) => {
                let f = self.func(*i);
                let bound = self.c.insts[*i as usize].item.is_none();
                let mut a: Vec<&TE> = vec![env];
                a.extend(v.iter());
                let TyK::Item(item) = self.k(env.ty) else { unreachable!() };
                let by_ptr = self.self_by_ptr(*i);
                self.seq(&a, |g, x| {
                    let mut x = x.to_vec();
                    if bound {
                        let (en, _) = g.env_type(item);
                        x[0] = format!("{}(({en}*){})->c0", if by_ptr { "&" } else { "" }, x[0]);
                    }
                    g.from_ret(g.c.insts[*i as usize].ret, format!("{f}({})", x.join(", ")))
                })
            }
            TX::CallVirt(v, a) => {
                let f = self.virt(*v);
                let (rc, ret) = { let r = &self.c.virts[*v as usize]; (r.recv, r.ret) };
                let rc = self.cty(rc);
                self.seq_all(a, |g, x| g.from_ret(ret, format!("{f}(({rc}){}{})", x[0], x[1..].iter().map(|s| format!(", {s}")).collect::<String>())))
            }
            TX::CallFn(f, v) => {
                let TyK::Fn(ps, r) = self.k(f.ty) else { unreachable!() };
                let rt = self.ret_type(r);
                let pt: String = ps.iter().map(|p| format!(", {}", self.cty(*p))).collect();
                let mut a: Vec<&TE> = vec![f];
                a.extend(v.iter());
                self.seq(&a, |g, x| {
                    let t = g.tmp();
                    let rest: String = x[1..].iter().map(|s| format!(", {s}")).collect();
                    g.from_ret(r, format!("({{ CyClosure* {t} = {}; (({rt} (*)(void*{pt})){t}->code)({t}->env{rest}); }})", x[0]))
                })
            }
            TX::CallExtern(i, v) => self.call_extern(*i, v, e.sp),
            TX::New(init, v, d) => self.new_object(e.ty, *init, v, d),
            TX::Variant(i, v) => self.enum_new(e.ty, *i, v),
            TX::VariantIs(x, i) => {
                let v = self.ex(x);
                self.enum_is(x.ty, &v, *i)
            }
            TX::VariantField(x, i, k) => {
                let v = self.ex(x);
                self.enum_field(x.ty, *i, *k, &v)
            }
            TX::Field(b, i, _) => {
                if let Some(x) = self.early_field(e) {
                    return x;
                }
                let p = self.place(e);
                if !self.is_struct(b.ty) {
                    return p; // checks late fields
                }
                let ci = self.c.class_inst(b.ty).expect("checked class");
                let f = self.c.class_insts[ci].fields[*i as usize].clone();
                if f.late && self.never_zero(f.ty) {
                    let (ct, x, loc, cls) = (self.cty(f.ty), self.tmp(), self.loc(e.sp), c_str(&self.c.class_def(self.c.adt(b.ty).unwrap().0).name.clone()));
                    return format!("({{ {ct} {x} = {p}; if (CY_UNLIKELY(!{})) cy_fail_attr({cls}, {}, {loc}); {x}; }})", self.there(f.ty, &x), c_str(&f.name));
                }
                p
            }
            TX::TupleGet(x, i) => format!("{}.f{i}", self.ex(x)),
            TX::Index(b, i) => match self.k(b.ty) {
                TyK::Str => {
                    let loc = self.loc(e.sp);
                    self.seq(&[b, i], |_, x| format!("cy_str_at({}, {}, {loc})", x[0], x[1]))
                }
                TyK::Dict(..) => {
                    let (n, loc) = (self.tname(b.ty), self.loc(e.sp));
                    self.cty(b.ty);
                    self.seq(&[b, i], |_, x| format!("{n}_get({}, {}, {loc})", x[0], x[1]))
                }
                _ => match self.literal_index(e, b, i) {
                    Some(x) => x,
                    None => self.place(e),
                },
            },
            TX::Slice(b, p) => {
                let has = p[0].is_some() as u8 | (p[1].is_some() as u8) << 1;
                let one = te(TX::Int(1), INT, e.sp);
                let zero = te(TX::Int(0), INT, e.sp);
                let v: Vec<&TE> = vec![b, p[0].as_deref().unwrap_or(&zero), p[1].as_deref().unwrap_or(&zero), p[2].as_deref().unwrap_or(&one)];
                let loc = self.loc(e.sp);
                let view = if self.f.keys.contains(&(e as *const TE)) { "view" } else { "slice" };
                let width = self.width_of(e);
                if let Some(x) = self.text_slice(e, |x| width.map_or_else(|| format!("bg_str_{view}({x})"), |w| format!("bg_str_piece({w}, {x})"))) {
                    return x;
                }
                let f = if self.c.t.sh(b.ty) == STR { "cy_str_slice".to_string() } else {
                    self.cty(b.ty);
                    format!("{}_slice", self.tname(b.ty))
                };
                self.seq(&v, |_, x| format!("{f}({}, {}, {}, {}, {has}, {loc})", x[0], x[1], x[2], x[3]))
            }
            TX::IsInst(x, t) => {
                let v = self.ex(x);
                if self.bare_class(x.ty) {
                    return format!("((void){v}, {})", self.c.is_sub(x.ty, *t).unwrap_or(false)); // no other class is related to this one
                }
                let n = self.tmp();
                let test = self.inst_test(&n, *t);
                format!("({{ u32 {n} = ((CyObj*){v})->tid; {test}; }})")
            }
            TX::FStr(p) => {
                let short = match &p[..] {
                    [FP::Val(v, _, None)] => self.front_num("", v),
                    [FP::Lit(l), FP::Val(v, _, None)] => self.front_num(l, v),
                    _ => None,
                };
                if let Some(t) = short {
                    return t;
                }
                self.built(&[e])
            }
            TX::Op(n, v) => self.op(e, n, v),
            // like every store: first the value, which may look at the variable itself, and only then the variable counts as set
            TX::Walrus(l, x) => {
                let (v, m, to) = (self.ex(x), self.mark(*l), self.var(*l));
                if m.is_empty() { format!("({to} = {v})") } else { format!("({{ {to} = {v}; {m}{to}; }})") }
            }
            TX::WalrusGlobal(g, x) if self.c.globals[*g as usize].needs_flag => format!("({{ g{g} = {}; set_g{g} = true; g{g}; }})", self.ex(x)),
            TX::WalrusGlobal(g, x) => format!("(g{g} = {})", self.ex(x)),
            TX::Spawn(c) => self.spawn(c),
        }
    }

    /// "w" + str(n), f"w{n}" and str(n): a short text and a whole number, put together in registers
    pub fn front_num(&mut self, front: &str, v: &TE) -> Option<String> {
        if !matches!(self.k(v.ty), TyK::Int(k) if k != IntK::U64) || front.len() > 7 || !front.is_ascii() {
            return None;
        }
        let word = front.bytes().rev().fold(0, |w, b| w << 8 | b as u64);
        let n = self.ex(v);
        Some(format!("cy_str_num({word}ull, {}, {n})", front.len()))
    }

    /// `str(x)` or `repr(x)` of a number or text: x, which can be written into another text directly
    pub fn shown<'a>(&self, e: &'a TE) -> Option<(&'a TE, bool)> {
        match &e.k {
            TX::Op(n @ ("str" | "repr"), v) if matches!(self.k(v[0].ty), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Str) => Some((&v[0], *n == "repr")),
            _ => None,
        }
    }

    /// Test that type id `t` belongs to class `ty` or a subclass that exists in this program.
    fn inst_test(&mut self, t: &str, ty: Ty) -> String {
        let mut ids = vec![];
        for i in 0..self.c.class_insts.len() {
            let u = self.c.class_insts[i].ty;
            if self.class_kind(u) == Some(ClassKind::Class) && self.c.is_sub(u, ty).unwrap_or(false) {
                ids.push(self.tid(u));
            }
        }
        ids.sort();
        ids.dedup();
        if ids.is_empty() {
            return "false".into();
        }
        format!("({})", ids.iter().map(|i| format!("{t} == {i}")).collect::<Vec<_>>().join(" || "))
    }

    fn list_lit(&mut self, ty: Ty, v: &[TE]) -> String {
        let TyK::List(et) = self.k(ty) else { unreachable!() };
        let (n, ct) = (self.tname(ty), self.cty(ty));
        let t = self.tmp();
        if v.is_empty() {
            return format!("{n}_new(0)");
        }
        let konst = v.len() >= 4 && v.iter().all(|x| matches!(x.k, TX::Int(_) | TX::Float(_) | TX::Bool(_)));
        if konst {
            let ec = self.cty(et);
            let items: Vec<String> = v.iter().map(|x| self.ex(x)).collect();
            return format!("({{ static const {ec} a{t}[] = {{ {} }}; {ct} {t} = {n}_new({}); {n}_append_raw({t}, a{t}, {}); {t}; }})", items.join(", "), v.len(), v.len());
        }
        let mut o = format!("({{ {ct} {t} = {n}_new({}); ", v.len());
        for (i, x) in v.iter().enumerate() {
            let e = self.ex(x);
            write!(o, "{t}->data[{i}] = {e}; CY_SET_LEN({t}, {}); ", i + 1).unwrap();
        }
        o + &format!("{t}; }})")
    }

    pub fn call(&mut self, inst: InstId, v: &[TE]) -> String {
        let f = self.func(inst);
        if self.self_by_ptr(inst) && !v.is_empty() {
            let me = &v[0];
            let ct = self.cty(me.ty);
            let mut assigns = false;
            v[1..].iter().for_each(|a| stmts::each_expr(a, &mut |e| assigns |= matches!(e.k, TX::Walrus(..) | TX::WalrusGlobal(..))));
            if self.is_lvalue(me) && (!self.was_class(me.ty) || (self.still(me) && !assigns)) {
                let rest: Vec<&TE> = v[1..].iter().collect();
                let heavy = rest.iter().any(|e| self.eff(e) == 2);
                // C evaluates arguments in any order, see `seq`
                let raising = rest.iter().filter(|e| self.may_raise(e)).count();
                let args: Vec<String> = rest.iter().map(|e| self.ex(e)).collect();
                // the element that it belongs to: rows[i] for rows[i].pos.move()
                let mut root = me;
                while let TX::Field(b, ..) | TX::Unwrap(b, _) | TX::TupleGet(b, _) = &root.k {
                    root = b;
                }
                let deep = !std::ptr::eq(root, me);
                if let (TX::Index(l, i), true) = (&root.k, self.in_list(me)) {
                    // The method may make the list grow: its element then lives in a new buffer and `self` must follow.
                    if self.element_moves(l, inst, &rest) {
                        let (lt, ct, loc) = (self.cty(l.ty), self.cty(root.ty), self.loc(root.sp));
                        let (lx, ix, t) = (self.ex(l), self.ex(i), self.tmp());
                        let mut pre = format!("{lt} l{t} = {lx}; i64 i{t} = cy_index({ix}, CY_LEN(l{t}), {loc}); ");
                        let mut a = String::new();
                        for (e, x) in rest.iter().zip(args) {
                            if self.eff(e) == 0 {
                                write!(a, ", {x}").unwrap();
                                continue;
                            }
                            let (p, c) = (self.tmp(), self.cty(e.ty));
                            write!(pre, "{c} {p} = {x}; ").unwrap();
                            write!(a, ", {p}").unwrap();
                        }
                        write!(pre, "if (CY_UNLIKELY(i{t} >= CY_LEN(l{t}))) cy_fail_index(i{t}, CY_LEN(l{t}), {loc}); {ct}* p{t} = &l{t}->data[i{t}]; void* d{t} = l{t}->data; ").unwrap();
                        let ret = self.c.insts[inst as usize].ret;
                        let back = format!("if (CY_UNLIKELY(l{t}->data != d{t}) && i{t} < CY_LEN(l{t})) l{t}->data[i{t}] = *p{t};");
                        let mut p = format!("p{t}");
                        if deep {
                            let old = self.f.element.replace((root as *const TE, format!("(*p{t})")));
                            p = format!("&{}", self.place(me));
                            self.f.element = old;
                        }
                        return if matches!(self.k(ret), TyK::Unit | TyK::Never) {
                            format!("({{ {pre}{f}({p}{a}); {back} }})")
                        } else {
                            let rc = self.ret_type(ret);
                            format!("({{ {pre}{rc} {t} = {f}({p}{a}); {back} {t}; }})")
                        };
                    }
                }
                let p = self.place(me);
                // the index is tested before the arguments are computed
                let inside = if let TX::Index(_, i) = &root.k { self.nest_has(i) || self.is_sure(root) } else { !self.may_raise(me) };
                if !heavy && raising <= inside as usize {
                    let a: String = args.iter().map(|x| format!(", {x}")).collect();
                    return format!("{f}(&{p}{a})");
                }
                let q = self.tmp();
                let mut pre = format!("{ct}* {q} = &{p}; ");
                let mut a = String::new();
                for (e, x) in rest.iter().zip(args) {
                    let (t, c) = (self.tmp(), self.cty(e.ty));
                    write!(pre, "{c} {t} = {x}; ").unwrap();
                    write!(a, ", {t}").unwrap();
                }
                return format!("({{ {pre}{f}({q}{a}); }})");
            }
            let rest: Vec<&TE> = v.iter().collect();
            return self.seq(&rest, |g, x| {
                let t = g.tmp();
                format!("({{ {ct} {t} = {}; {f}(&{t}{}); }})", x[0], x[1..].iter().map(|s| format!(", {s}")).collect::<String>())
            });
        }
        let refs = self.by_ref_args(inst, v);
        self.seq_all(v, |_, x| format!("{f}({})", x.iter().enumerate().map(|(k, x)| refs.get(&k).map_or(x.clone(), |r| r.replace('$', x))).collect::<Vec<_>>().join(", ")))
    }

    fn new_object(&mut self, ty: Ty, init: Option<InstId>, v: &[TE], defaults: &[(u32, TE)]) -> String {
        let (n, st) = (self.tname(ty), self.is_struct(ty));
        self.cty(ty);
        if st {
            return match init {
                None if v.is_empty() => format!("(({n}){{0}})"),
                None => {
                    // a class that became a struct has no room for fields that no object has, see values.rs
                    let v: Vec<TE> = v.iter().filter(|x| !matches!(x.k, TX::Op("unset", _))).cloned().collect();
                    self.seq_all(&v, |_, x| format!("(({n}){{{}}})", x.join(", ")))
                }
                Some(i) => {
                    let f = self.func(i);
                    let ds: Vec<(u32, String)> = defaults.iter().map(|(k, d)| (*k, self.ex(d))).collect();
                    self.seq_all(v, |g, x| {
                        let t = g.tmp();
                        let sets: String = ds.iter().map(|(k, d)| format!("{t}.f{k} = {d}; ")).collect();
                        format!("({{ {n} {t} = {{0}}; {sets}{f}(&{t}{}); {t}; }})", x.iter().map(|s| format!(", {s}")).collect::<String>())
                    })
                }
            };
        }
        let tid = self.tid(ty);
        let new = self.alloc_text(&n, (0, ty), tid);
        match init {
            None => {
                let empty: Vec<u32> = v.iter().enumerate().filter(|(k, x)| self.empty_header(ty, *k as u32, x)).map(|x| x.0 as u32).collect();
                // late fields stay unset; a zero that __post_init__ replaces does not count as a value
                let (at, v): (Vec<(u32, bool)>, Vec<TE>) =
                    v.iter().enumerate().filter(|x| !matches!(x.1.k, TX::Op("unset", _)) && !empty.contains(&(x.0 as u32))).map(|(k, x)| ((k as u32, !matches!(x.k, TX::Op("zero", _))), x.clone())).unzip();
                // Tree(build(l), build(r)): the memory of the parent first. Then the objects of a tree lie in the order in which they are visited.
                let early = v.iter().any(makes_objects);
                let t = self.tmp();
                let value = self.seq_all(&v, |g, x| {
                    let mut sets: String = x.iter().zip(&at).map(|(s, (k, set))| g.field_store(ty, *k, &t, s, *set)).collect();
                    empty.iter().for_each(|k| sets += &g.field_store(ty, *k, &t, "", true));
                    if early { format!("({{ {sets}{t}; }})") } else { format!("({{ {n}* {t} = {new}; {sets}{t}; }})") }
                });
                if early { format!("({{ {n}* const {t} = {new}; {value}; }})") } else { value }
            }
            Some(i) => {
                let f = self.func(i);
                let owner = self.c.insts[i as usize].self_ty.unwrap();
                let oc = self.cty(owner);
                let ds: Vec<(u32, String)> = defaults.iter().map(|(k, d)| (*k, if self.empty_header(ty, *k, d) { String::new() } else { self.ex(d) })).collect();
                let (early, t) = (v.iter().any(makes_objects), self.tmp());
                let value = self.seq_all(v, |g, x| {
                    let sets: String = ds.iter().map(|(k, d)| g.field_store(ty, *k, &t, d, true)).collect();
                    let new = if early { String::new() } else { format!("{n}* {t} = {new}; ") };
                    format!("({{ {new}{sets}{f}(({oc}){t}{}); {t}; }})", x.iter().map(|s| format!(", {s}")).collect::<String>())
                });
                if early { format!("({{ {n}* const {t} = {new}; {value}; }})") } else { value }
            }
        }
    }

    fn make_item(&mut self, i: u32, v: &[TE]) -> String {
        if v.is_empty() {
            return "((void*)&cy_unit_obj)".into();
        }
        let (n, tid) = self.env_type(i);
        let cells: Vec<bool> = self.c.items[i as usize].captures.iter().map(|c| c.cell).collect();
        let t = self.tmp();
        let mut o = format!("({{ {n}* {t} = cy_alloc(sizeof({n}), {tid}); ");
        for (k, (x, cell)) in v.iter().zip(cells).enumerate() {
            let e = match (&x.k, cell) {
                (TX::Local(l), true) => {
                    let g = if self.f.gen { "g->" } else { "" };
                    match self.f.locals[*l as usize].store {
                        Store::Cell => format!("{g}v{l}"),
                        Store::EnvCell(c) => format!("{}->c{c}", self.env_ref()),
                        _ => unreachable!("captured cell"),
                    }
                }
                _ => self.ex(x),
            };
            write!(o, "{t}->c{k} = {e}; ").unwrap();
        }
        o + &format!("(void*){t}; }})")
    }

    /// Function value from an item: thunks drop or unpack the environment.
    fn item_fn(&mut self, x: &TE, i: InstId) -> String {
        let TyK::Item(it) = self.k(x.ty) else { unreachable!() };
        let f = self.func(i);
        let (top, bound) = (self.c.items[it as usize].top_level, self.c.items[it as usize].bound.is_some());
        if !top && !bound {
            let e = self.ex(x);
            let t = self.tmp();
            return format!("({{ CyClosure* {t} = cy_alloc(sizeof(CyClosure), CY_T_CLOSURE); {t}->env = {e}; {t}->code = (void*){f}; {t}; }})");
        }
        let ci = self.canon(i);
        let name = format!("th{ci}_{it}");
        if self.helper_done.insert((90, Ty(ci * 100_003 + it))) {
            let (ret, ps) = (self.c.insts[i as usize].ret, self.c.insts[i as usize].params.clone());
            let rt = self.ret_type(ret);
            let pl: String = ps.iter().enumerate().map(|(k, p)| format!(", {} a{k}", self.cty(*p))).collect();
            let mut args: Vec<String> = (0..ps.len()).map(|k| format!("a{k}")).collect();
            if bound {
                let (en, _) = self.env_type(it);
                let owner = self.c.insts[i as usize].self_ty.unwrap();
                let me = if self.self_by_ptr(i) { format!("&(({en}*)e)->c0") } else { format!("({})(({en}*)e)->c0", self.cty(owner)) };
                args.insert(0, me);
            }
            let r = if matches!(self.k(ret), TyK::Unit | TyK::Never) { "" } else { "return " };
            writeln!(self.protos, "static {rt} {name}(void* e{pl});").unwrap();
            writeln!(self.funcs, "static {rt} {name}(void* e{pl}) {{ {r}{f}({}); }}", args.join(", ")).unwrap();
            if top {
                writeln!(self.protos, "static CyClosure K{name} = {{ {{ CY_T_CLOSURE, 0 }}, (void*){name}, 0 }};").unwrap();
            }
        }
        if top {
            // [pick("a"), other()]: the closure is known, and what gives the function is evaluated all the same
            if matches!(&x.k, TX::MakeItem(_, caps) if caps.is_empty()) || matches!(x.k, TX::Local(_) | TX::Global { checked: false, .. } | TX::SelfItem) {
                return format!("(&K{name})");
            }
            let e = self.ex(x);
            return format!("({{ (void)({e}); &K{name}; }})");
        }
        let e = self.ex(x);
        let t = self.tmp();
        format!("({{ CyClosure* {t} = cy_alloc(sizeof(CyClosure), CY_T_CLOSURE); {t}->env = {e}; {t}->code = (void*){name}; {t}; }})")
    }

    /// Declares this C function, or includes its header
    pub fn use_extern(&mut self, i: u32) {
        let (def, ps, ret) = {
            let x = &self.c.externs[i as usize];
            (x.def.clone(), x.params.clone(), x.ret)
        };
        if self.externs.insert(i) {
            let info = def.ext.as_ref().unwrap();
            match &info.header {
                Some(h) => {
                    let of_std = self.c.modules.iter().any(|m| m.is_std && m.file == def.span.file);
                    let h = Header::locate(h, &crate::diag::source_path(def.span.file), of_std);
                    let at = self.headers.iter().position(|x| *x == h).unwrap_or(self.headers.len());
                    if at == self.headers.len() {
                        self.headers.push(h);
                    }
                    self.header_of.insert(def.name.clone(), at);
                }
                None => {
                    let rt = self.ret_type(ret);
                    let pl: Vec<String> = ps.iter().map(|p| self.cty(*p)).collect();
                    let line = format!("extern {rt} {}({});\n", def.name, if pl.is_empty() { "void".into() } else { pl.join(", ") });
                    // the C compiler knows its own functions; Clang refuses to be told about them
                    if !def.name.starts_with("__builtin_") && !self.protos.contains(&line) {
                        self.protos.push_str(&line);
                    }
                }
            }
            if let Some(l) = &info.link {
                if !self.links.contains(l) {
                    self.links.push(l.clone());
                }
            }
        }
    }
    fn call_extern(&mut self, i: u32, v: &[TE], sp: Span) -> String {
        self.use_extern(i);
        let (def, ps, ret) = {
            let x = &self.c.externs[i as usize];
            (x.def.clone(), x.params.clone(), x.ret)
        };
        let n = def.name.clone();
        let math = def.ext.as_ref().is_some_and(|x| x.header.as_deref() == Some("math.h"));
        if math && CHECKED_MATH.contains(&n.as_str()) && !(n == "sqrt" && self.sites.on && self.unsigned(&v[0], &self.f.unsigned)) {
            if n == "sqrt" && self.f.loose.is_some() {
                let x = self.ex(&v[0]);
                return self.loose_sqrt(&x);
            }
            let loc = self.loc(sp);
            return self.seq_all(v, |_, x| format!("bg_m_{n}({}, {loc})", x.join(", ")));
        }
        // blocks travel as vectors: the header does not know the name of the struct
        let blocks: Vec<bool> = ps.iter().map(|p| self.is_block(*p)).collect();
        let made = self.is_block(ret).then(|| self.cty(ret));
        self.seq_all(v, |g, x| {
            let x: Vec<String> = x.iter().zip(&blocks).map(|(x, block)| if *block { format!("({x}).v") } else { x.clone() }).collect();
            let call = format!("{n}({})", x.join(", "));
            match made {
                Some(t) => format!("(({t}){{ .v = {call} }})"),
                None => g.from_ret(ret, call),
            }
        })
    }

    fn spawn(&mut self, c: &TE) -> String {
        let (inst, env, args) = match &c.k {
            TX::Call(i, a) => (*i, None, a),
            TX::CallItem(i, e, a) => (*i, Some(e), a),
            _ => unreachable!("spawn of a call"),
        };
        let inst = self.canon(inst);
        let mut vals: Vec<TE> = env.iter().map(|e| (***e).clone()).collect();
        vals.extend(args.iter().cloned());
        let tys: Vec<Ty> = vals.iter().map(|v| v.ty).collect();
        let tt = self.c.t.mk(TyK::Tuple(tys.clone()));
        let (bn, tid) = self.boxed(tt);
        let f = self.func(inst);
        let name = match self.tasks.get(&inst) {
            Some(n) => n.clone(),
            None => {
                let n = format!("task{inst}");
                let ret = self.c.insts[inst as usize].ret;
                let by_ptr = self.self_by_ptr(inst);
                let bound = env.is_some() && self.c.insts[inst as usize].item.is_none();
                let mut a: Vec<String> = (0..vals.len()).map(|k| format!("{}b->v.f{k}", if k == 0 && by_ptr { "&" } else { "" })).collect();
                if bound {
                    let TyK::Item(item) = self.k(vals[0].ty) else { unreachable!() };
                    let (en, _) = self.env_type(item);
                    a[0] = format!("{}(({en}*)b->v.f0)->c0", if by_ptr { "&" } else { "" });
                }
                let call = format!("{f}({})", a.join(", "));
                let body = if matches!(self.k(ret), TyK::Unit | TyK::Never) {
                    format!("{call}; return 0;")
                } else {
                    let (rn, rt) = self.boxed(ret);
                    let ct = self.cty(ret);
                    let call = self.from_ret(ret, call);
                    format!("{ct} r = {call}; {rn}* o = cy_alloc(sizeof({rn}), {rt}); o->v = r; return (CyObj*)o;")
                };
                writeln!(self.protos, "static CyObj* {n}(CyObj* a);").unwrap();
                writeln!(self.funcs, "static CyObj* {n}(CyObj* a) {{ {bn}* b = ({bn}*)a; (void)b; {body} }}").unwrap();
                self.tasks.insert(inst, n.clone());
                n
            }
        };
        let tc = self.cty(tt);
        let empty = vals.is_empty();
        self.seq_all(&vals, |g, x| {
            let t = g.tmp();
            let v = if empty { "0".to_string() } else { x.join(", ") };
            format!("({{ {bn}* {t} = cy_alloc(sizeof({bn}), {tid}); {t}->v = ({tc}){{{v}}}; cy_spawn({name}, (CyObj*){t}); }})")
        })
    }

    fn cmp(&mut self, op: CmpOp, a: &TE, b: &TE, sp: Span) -> String {
        // s[i] == "x" without creating a string
        if matches!(op, CmpOp::Eq | CmpOp::Ne) && self.c.t.sh(a.ty) == STR {
            let (s, l) = if matches!(b.k, TX::Str(_)) { (a, b) } else { (b, a) };
            if let TX::Str(lit) = &l.k {
                let r = match &s.k {
                    TX::Index(st, i) if lit.len() == 1 && self.c.t.sh(st.ty) == STR => {
                        let loc = self.loc(s.sp);
                        let c = lit.as_bytes()[0];
                        self.seq(&[st, i], |_, x| format!("bg_str_at_is({}, {}, {c}, {loc})", x[0], x[1]))
                    }
                    _ => {
                        let x = self.ex(s);
                        self.eq_lit(&x, lit)
                    }
                };
                return if op == CmpOp::Eq { r } else { format!("(!{r})") };
            }
        }
        if let (CmpOp::Eq | CmpOp::Ne, Some(r)) = (op, self.view_eq(a, b)) {
            return if op == CmpOp::Eq { r } else { format!("(!{r})") };
        }
        if matches!(op, CmpOp::Lt | CmpOp::Le | CmpOp::Gt | CmpOp::Ge) && self.c.t.sh(a.ty) == STR {
            if let Some(x) = self.cmp_char(op, a, b) {
                return x;
            }
        }
        let (ta, tb) = (a.ty, b.ty);
        let _ = sp;
        self.seq(&[a, b], |g, x| {
            if op == CmpOp::Is {
                return g.same_text(ta, &x[0], &x[1]);
            }
            if g.c.t.is_num(ta) && g.c.t.is_num(tb) {
                let (l, r) = if g.c.t.is_float(ta) != g.c.t.is_float(tb) || g.c.t.sh(ta) != g.c.t.sh(tb) {
                    match (g.k(ta), g.k(tb)) {
                        // only a u64 has values that an int has not
                        (TyK::Int(p), TyK::Int(q)) if p.signed() != q.signed() && (p == IntK::U64 || q == IntK::U64) => {
                            if g.nonneg(a) && g.nonneg(b) {
                                return format!("((u64){} {} (u64){})", x[0], op.symbol(), x[1]);
                            }
                            (format!("(__int128){}", x[0]), format!("(__int128){}", x[1]))
                        }
                        (TyK::Int(_), TyK::Int(_)) => (format!("(i64){}", x[0]), format!("(i64){}", x[1])),
                        (TyK::Int(_), _) if g.bits(a) > 53 => return format!("bg_cmp_if({}, {}, {})", x[0], x[1], cmp_code(op)),
                        (_, TyK::Int(_)) if g.bits(b) > 53 => return format!("bg_cmp_if({}, {}, {})", x[1], x[0], cmp_code(op.flip())),
                        _ => (format!("(f64){}", x[0]), format!("(f64){}", x[1])),
                    }
                } else {
                    (x[0].clone(), x[1].clone())
                };
                return format!("({l} {} {r})", op.symbol());
            }
            match op {
                CmpOp::Eq => g.eq_text(ta, &x[0], &x[1]),
                CmpOp::Ne => format!("(!{})", g.eq_text(ta, &x[0], &x[1])),
                CmpOp::Lt => g.less_text(ta, &x[0], &x[1]),
                CmpOp::Gt => g.less_text(ta, &x[1], &x[0]),
                CmpOp::Le => g.most_text(ta, &x[0], &x[1]),
                _ => g.most_text(ta, &x[1], &x[0]),
            }
        })
    }

    pub fn truthy(&mut self, x: &TE) -> String {
        if self.c.is_py(x.ty) {
            return self.py_truth(x);
        }
        if let Some(n) = self.fixed_len(x) {
            return format!("{}", n != 0);
        }
        let v = self.ex(x);
        match self.k(x.ty) {
            TyK::Bool => v,
            TyK::Int(_) | TyK::F64 | TyK::F32 => format!("({v} != 0)"),
            TyK::Str => format!("cy_s_truth({v})"),
            TyK::List(_) => format!("(CY_LEN({v}) != 0)"),
            TyK::Dict(..) | TyK::Set(_) => format!("({v}->count != 0)"),
            TyK::Tuple(t) => format!("((void){v}, {})", !t.is_empty()),
            TyK::Opt(t) => {
                let (n, ct) = (self.tmp(), self.cty(x.ty));
                let val = self.inner(x.ty, &n);
                let t2 = match self.k(t) {
                    TyK::Bool => val.clone(),
                    TyK::Int(_) | TyK::F64 | TyK::F32 => format!("{val} != 0"),
                    TyK::Str => format!("cy_s_truth({val})"),
                    TyK::List(_) => format!("CY_LEN({val}) != 0"),
                    TyK::Dict(..) | TyK::Set(_) => format!("{val}->count != 0"),
                    TyK::Py => format!("cy_py_truth({val}, 0)"),
                    _ => "true".into(),
                };
                format!("({{ {ct} {n} = {v}; {} && ({t2}); }})", self.there(x.ty, &n))
            }
            _ => format!("((void){v}, true)"),
        }
    }
}

fn cmp_code(op: CmpOp) -> u32 {
    match op {
        CmpOp::Eq => 0,
        CmpOp::Ne => 1,
        CmpOp::Lt => 2,
        CmpOp::Le => 3,
        CmpOp::Gt => 4,
        _ => 5,
    }
}

pub fn te(k: TX, ty: Ty, sp: Span) -> TE {
    TE { k, ty, sp }
}

pub(super) fn has_walrus(e: &TE) -> bool {
    if matches!(e.k, TX::Walrus(..) | TX::WalrusGlobal(..) | TX::Block(..)) {
        return true;
    }
    let mut r = false;
    stmts::walk_expr(e, &mut |x| r |= has_walrus(x), &mut |_| {});
    r
}
