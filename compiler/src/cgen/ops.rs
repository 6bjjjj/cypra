//! Arithmetic and built-in operations.
use super::exprs::const_val;
use super::*;
use crate::ast::BinOp;

impl Gen<'_> {
    /// Number conversion; narrowing is checked.
    pub fn num(&mut self, v: &str, from: Ty, to: Ty, sp: Span) -> String {
        let (mut f, t) = (self.k(from), self.k(to));
        if self.is_narrow() {
            // whole numbers are known to fit
            match (&f, &t) {
                (TyK::Int(_) | TyK::Bool, TyK::Int(IntK::I64)) => return format!("((i32){v})"),
                (TyK::Int(IntK::I64), _) => f = TyK::Int(IntK::I32),
                _ => {}
            }
        }
        if f == t {
            return v.to_string();
        }
        match (f, t) {
            (TyK::Bool, TyK::Int(k)) => format!("(({}){v})", k.c_name()),
            (TyK::Int(a), TyK::Int(b)) => {
                if a.fits_in(b) {
                    format!("(({}){v})", b.c_name())
                } else if self.f.loose.is_some() {
                    self.loose_conv(v, a, b)
                } else {
                    let loc = self.loc(sp);
                    format!("CY_CONV({}, {v}, {loc})", b.c_name())
                }
            }
            (TyK::F64 | TyK::F32, TyK::Int(k)) => {
                let (loc, f2i) = (self.loc(sp), if self.k(from) == TyK::F32 { "bg_f2i_" } else { "bg_f2i" });
                if k == IntK::I64 && self.f.quiet {
                    format!("bg_quiet_f2i({v})")
                } else if k == IntK::I64 {
                    format!("{f2i}({v}, {loc})")
                } else if k == IntK::U64 {
                    format!("bg_f2u({v}, {loc})")
                } else {
                    format!("CY_CONV({}, {f2i}({v}, {loc}), {loc})", k.c_name())
                }
            }
            (_, TyK::F32) => format!("((f32){v})"),
            (_, TyK::F64) => format!("((f64){v})"),
            _ => v.to_string(),
        }
    }

    /// An integer as an operand of type `to`: processors convert many i32 to floats at once, but not i64.
    fn operand(&mut self, v: &str, from: Ty, to: Ty, e: Option<&TE>, sp: Span) -> String {
        if let (true, TyK::Int(k), Some(e), true) = (self.f.loose.is_some(), self.k(from), e, self.c.t.is_float(to)) {
            return self.loose_float(v, k, to, e);
        }
        let small = self.c.t.sh(from) == INT && self.c.t.is_float(to) && e.is_some_and(|e| self.fits_i32(e));
        self.num(&if small { format!("(i32){v}") } else { v.to_string() }, from, to, sp)
    }
    pub fn fits_i32(&self, e: &TE) -> bool {
        self.span_of(e).is_some_and(|(lo, hi)| lo >= i32::MIN as i128 && hi <= i32::MAX as i128)
    }

    /// `l op r` for builtin operand types; operands are given as C text plus optional trees for range facts.
    #[allow(clippy::too_many_arguments)]
    pub fn bin_text(&mut self, op: BinOp, ty: Ty, l: &str, lt: Ty, le: Option<&TE>, r: &str, rt: Ty, re: Option<&TE>, sp: Span) -> String {
        use BinOp::*;
        let k = self.k(ty);
        let (sure, wraps) = (std::mem::take(&mut self.f.sure), std::mem::take(&mut self.f.wraps));
        match &k {
            // a += b: the text will be extended again
            TyK::Str => return format!("bg_str_{}({l}, {r})", if le.is_none() { "append" } else { "concat" }),
            TyK::List(_) => {
                self.cty(ty);
                return format!("{}_concat({l}, {r})", self.tname(ty));
            }
            TyK::Bool => {
                let o = match op {
                    And => "&",
                    Or => "|",
                    _ => "^",
                };
                return format!("((bool)({l} {o} {r}))");
            }
            _ => {}
        }
        let (a, b) = if op == Shl || op == Shr {
            (l.to_string(), self.num(r, rt, INT, sp))
        } else if op == Pow && k == TyK::F64 {
            (self.num(l, lt, FLOAT, sp), self.num(r, rt, FLOAT, sp))
        } else {
            (self.operand(l, lt, ty, le, sp), self.operand(r, rt, ty, re, sp))
        };
        if let Min | Max = op {
            let (ct, x, y) = (self.cty(ty), self.tmp(), self.tmp());
            return format!("({{ {ct} {x} = {a}, {y} = {b}; {y} {} {x} ? {y} : {x}; }})", if op == Min { "<" } else { ">" });
        }
        let loc = self.loc(sp);
        if let (Div, TyK::F64, Some(x), Some(y)) = (op, &k, le, re) {
            let wide = |g: &Self, t: Ty, e: &TE| matches!(g.k(t), TyK::Int(IntK::I64)) && const_val(e).is_none_or(|v| v.unsigned_abs() > 1 << 53) && g.bits(e) > 53;
            if matches!((self.k(lt), self.k(rt)), (TyK::Int(IntK::I64), TyK::Int(IntK::I64))) && (wide(self, lt, x) || wide(self, rt, y)) {
                return format!("cy_truediv({l}, {r}, {loc})");
            }
        }
        if let TyK::F64 | TyK::F32 = k {
            let c = re.and_then(const_val).map(|v| v as f64).or(match re.map(|e| &e.k) {
                Some(TX::Float(f)) => Some(*f),
                _ => None,
            });
            let f32_ = k == TyK::F32;
            let wrap = |s: String| if f32_ { format!("((f32){s})") } else { s };
            return match op {
                Add => format!("({a} + {b})"),
                Sub => format!("({a} - {b})"),
                Mul => format!("({a} * {b})"),
                Div if c.is_some_and(|c| c != 0.0) => format!("({a} / {b})"),
                Div if self.f.lane => {
                    let (t, ct) = (self.tmp(), if f32_ { "f32" } else { "f64" });
                    format!("({{ const {ct} {t} = {b}; bad_ |= {t} == 0; {a} / {t}; }})")
                }
                Div if self.f.loose.is_some() => self.loose_div(&a, &b, if f32_ { "f32" } else { "f64" }),
                Div => {
                    let whole = [lt, rt].iter().all(|t| self.c.t.is_int(*t) || self.c.t.sh(*t) == BOOL);
                    wrap(format!("{}({a}, {b}, {loc})", if whole { "cy_idiv" } else { "cy_fdiv" })) // (only the text of the exception differs)
                }
                FloorDiv => wrap(format!("cy_ffloordiv({a}, {b}, {loc})")),
                Mod => wrap(format!("cy_fmod({a}, {b}, {loc})")),
                // f32 has no counterpart in Python: it follows the processor
                Pow if c == Some(2.0) && f32_ => {
                    let t = self.tmp();
                    format!("({{ f32 {t} = {a}; {t} * {t}; }})")
                }
                Pow if c == Some(2.0) && self.f.loose.is_some() => self.loose_square(&a),
                Pow if c == Some(2.0) => format!("bg_square({a}, {loc})"),
                Pow if c == Some(0.5) => {
                    let sure = self.sites.on && le.is_some_and(|x| self.unsigned(x, &self.f.unsigned));
                    wrap(match self.f.loose.is_some() {
                        _ if sure && le.is_some_and(|x| self.never_minus_zero(x, &self.f.unsigned, &self.f.plain)) => format!("sqrt({a})"),
                        _ if sure => format!("sqrt({a} + 0.0)"),
                        true => self.loose_sqrt(&format!("({a} + 0.0)")),
                        false => format!("bg_froot({a}, {loc})"),
                    })
                }
                Pow if f32_ && c.is_some_and(|c| c > 0.0 && c.fract() == 0.0) => wrap(format!("pow({a}, {b})")),
                Pow if c.is_some_and(|c| c > 0.0 && c.fract() == 0.0) => {
                    let t = self.tmp();
                    format!("({{ const f64 {t} = {a}; bg_powered(pow({t}, {b}), {t}, {b}, {loc}); }})")
                }
                Pow if f32_ => format!("((f32)bg_fpow_f32({a}, {b}, {loc}))"),
                Pow => format!("bg_fpow({a}, {b}, {loc})"),
                _ => unreachable!("float operator"),
            };
        }
        let TyK::Int(ik) = k else { unreachable!("operator {:?} on {}", op, self.c.t.show(ty)) };
        let small = ik == IntK::I64 && self.is_narrow() && !matches!(op, FloorDiv | Mod);
        let ik = if small { IntK::I32 } else { ik };
        let ct = ik.c_name();
        let max = if ik.signed() { ik.bits() - 1 } else { ik.bits() };
        let bl = le.map(|e| self.bits(e)).unwrap_or(64);
        let br = re.map(|e| self.bits(e)).unwrap_or(64);
        let (nl, nr) = (le.is_some_and(|e| self.nonneg(e)), re.is_some_and(|e| self.nonneg(e)));
        let cr = re.and_then(const_val);
        if self.f.loose.is_some() && ik != IntK::I64 {
            let fits = sure || small || match op {
                Add => bl.max(br) + 1 <= max,
                Sub => bl.max(br) + 1 <= max && ik.signed(),
                Mul => bl + br <= max,
                _ => false,
            };
            // two short factors: one instruction for two such products and their sum
            if small && op == Mul && bl <= 15 && br <= 15 {
                return format!("((i32)(i16){a} * (i32)(i16){b})");
            }
            if let Some(x) = self.loose_sized(op, ik, &a, &b, fits) {
                return x;
            }
        }
        let checked = |m: &str| if self.f.quiet { format!("BG_Q{m}({a}, {b})") } else if ik == IntK::I64 { format!("CY_{m}({a}, {b}, {loc})") } else { format!("CY_{m}T({ct}, {a}, {b}, {loc})") };
        if self.f.loose.is_some() && ik == IntK::I64 {
            // `blocks` has made sure that the result fits
            match op {
                Add | Sub | Mul => return format!("((i64)((u64){a} {} (u64){b}))", op.symbol()),
                Pow if cr == Some(2) => {
                    let t = self.tmp();
                    return format!("({{ const u64 {t} = (u64){a}; (i64)({t} * {t}); }})");
                }
                Shl => return format!("((i64)((u64){a} << {b}))"),
                _ => {}
            }
        }
        if sure && self.sites.check && matches!(op, Add | Sub | Mul) {
            return format!("BG_SURE({}, {ct}, {a}, {b}, {loc})", ["add", "sub", "mul"][(op != Add) as usize + (op == Mul) as usize]);
        }
        match op {
            Add | Sub | Mul if sure => format!("(({ct})({a} {} {b}))", op.symbol()),
            Add if bl.max(br) + 1 <= max => format!("(({ct})({a} + {b}))"),
            Sub if bl.max(br) + 1 <= max && ik.signed() => format!("(({ct})({a} - {b}))"),
            Mul if bl + br <= max => format!("(({ct})({a} * {b}))"),
            Add => checked("ADD"),
            Sub => checked("SUB"),
            Mul => checked("MUL"),
            WAdd | WSub | WMul => {
                let o = match op {
                    WAdd => "+",
                    WSub => "-",
                    _ => "*",
                };
                // in 32 bits when they are enough: gcc takes a product in 64 bits for one that needs them, and makes no vectors of it
                let w = if ik.bits() <= 32 { "u32" } else { "u64" };
                format!("(({ct})(({w}){a} {o} ({w}){b}))")
            }
            FloorDiv | Mod => {
                if let (Mod, IntK::I64, Some(x), Some(w)) = (op, ik, le, re) {
                    if let Some(t) = self.in_the_middle(x, w) { return t; }
                }
                let o = if op == Mod { "%" } else { "/" };
                if let (Some(c), IntK::I64) = (cr.filter(|c| *c > 0 && c & (c - 1) == 0), ik) {
                    // rounds down and gives a rest that is not negative, for all numbers
                    return if op == Mod { format!("((i64)({a} & {}LL))", c - 1) } else { format!("((i64)({a} >> {}))", c.trailing_zeros()) };
                }
                if self.is_narrow() && !nl && bl <= 31 && cr.is_some_and(|c| (1..1 << 31).contains(&c)) {
                    return format!("bg_{}n({a}, {b})", if op == Mod { "mod" } else { "div" });
                }
                // a number that may be negative; the C compiler has a form for the others, see below
                if let (Some((m, s)), IntK::I64, true, false) = (cr.and_then(masks::small_divisor), ik, !nl && bl <= 29, self.sites.check) {
                    let c = cr.unwrap();
                    return format!("bg_{}31{}({a}, {c}, {}, {m}u, {s})", if op == Mod { "mod" } else { "div" }, if self.f.loose.is_some() { "" } else { "_" }, ((1i128 << 29) + c - 1) / c);
                }
                if cr.is_some_and(|c| c > 0) && (nl || !ik.signed()) {
                    // in 32 bits when they are enough: the C compiler can make vectors of that
                    return if ik == IntK::I64 && bl <= 32 && br <= 32 { format!("((i64)((u32){a} {o} (u32){b}))") } else { format!("(({ct})({a} {o} {b}))") };
                }
                if ik == IntK::I64 && re.and_then(|e| self.span_of(e)).is_some_and(|x| x.0 > 0) {
                    // the divisor is positive, and perhaps so close that no division is needed
                    let f = match (op, wraps, nl) {
                        (Mod, 2, _) if !self.sites.check => return a,
                        (Mod, 1.., true) => "bg_mod_once",
                        (Mod, 1.., false) => "bg_mod_near",
                        // the same divisor in every round: a product instead of the division
                        _ if re.is_some_and(|e| self.inverse(e).is_some()) => {
                            let q = self.inverse(re.unwrap()).unwrap();
                            return format!("bg_{}({a}, {b}, {q}, {loc})", if op == Mod { "mod_by" } else { "div_by" });
                        }
                        (_, _, true) if bl <= 32 && br <= 32 => return format!("((i64)((u32){a} {o} (u32){b}))"),
                        (Mod, _, true) => "bg_mod_any",
                        (_, _, true) => "bg_div_any",
                        (Mod, ..) => "bg_mod_pos",
                        _ => "bg_div_pos",
                    };
                    return format!("{f}({a}, {b})");
                }
                if let (None, Some(q)) = (cr, re.and_then(|e| self.inverse(e))) {
                    let f = if op == Mod { "mod_by" } else { "div_by" };
                    return match (ik.signed(), ik == IntK::I64) {
                        (false, _) => format!("(({ct})bg_u{f}({a}, {b}, {q}, {loc}))"),
                        (_, true) => format!("bg_{f}({a}, {b}, {q}, {loc})"),
                        _ => format!("CY_CONV({ct}, bg_{f}({a}, {b}, {q}, {loc}), {loc})"),
                    };
                }
                if !ik.signed() {
                    return format!("(({ct})cy_{}({a}, {b}, {loc}))", if op == Mod { "umod" } else { "udiv" });
                }
                let f = if op == Mod { "cy_mod" } else { "cy_floordiv" };
                if ik == IntK::I64 { format!("{f}({a}, {b}, {loc})") } else { format!("CY_CONV({ct}, {f}({a}, {b}, {loc}), {loc})") }
            }
            Pow => {
                let _ = nr;
                match cr {
                    Some(2) => {
                        let t = self.tmp();
                        if bl * 2 <= max || sure { format!("({{ i64 {t} = {a}; {t} * {t}; }})") } else { format!("({{ i64 {t} = {a}; CY_MUL({t}, {t}, {loc}); }})") }
                    }
                    _ if ik == IntK::I64 => format!("cy_ipow({a}, {b}, {loc})"),
                    _ => format!("CY_CONV({ct}, cy_ipow({a}, {b}, {loc}), {loc})"),
                }
            }
            And => format!("(({ct})({a} & {b}))"),
            Or => format!("(({ct})({a} | {b}))"),
            Xor => format!("(({ct})({a} ^ {b}))"),
            Shl if ik == IntK::I64 && cr.is_some_and(|c| (0..63).contains(&c) && (sure || bl as i128 + c <= 63)) => format!("((i64)((u64){a} << {b}))"),
            Shl if ik == IntK::I64 && cr == Some(0) => format!("((i64){a})"),
            Shl if ik == IntK::I64 && cr.is_some_and(|c| (1..63).contains(&c)) => format!("BG_SHLK({a}, {b}, {loc})"),
            Shl if ik == IntK::I64 => format!("bg_shl({a}, {b}, {loc})"),
            Shl if cr.is_some_and(|c| (0..ik.bits() as i128).contains(&c)) => format!("(({ct})(({}){a} << {b}))", if ik.bits() <= 32 { "u32" } else { "u64" }),
            Shl => format!("(({ct})((u64){a} << bg_shift({b}, {}, {loc})))", ik.bits()),
            Shr if cr.is_some_and(|c| (0..ik.bits() as i128).contains(&c)) => format!("(({ct})({a} >> {b}))"),
            Shr if ik == IntK::I64 => format!("cy_shr({a}, {b}, {loc})"),
            Shr => format!("(({ct})({a} >> bg_shift({b}, {}, {loc})))", ik.bits()),
            Div | MatMul | Min | Max => unreachable!("integer operator"),
        }
    }

    pub fn op(&mut self, e: &TE, n: &str, v: &[TE]) -> String {
        if n.starts_with("py.") {
            return self.py_op(e, n, v);
        }
        if let Some(x) = self.pieces_op(n, v) {
            return x;
        }
        if n == "list.append" {
            if let Some(x) = self.loose_append(v) {
                return x;
            }
            if let Some(x) = self.handy_append(v) {
                return x;
            }
        }
        if n.starts_with("in.") {
            if let Some(x) = self.in_literal(&v[0], &v[1]) {
                return x;
            }
        }
        match n {
            "field.has" | "field.del" => return self.late_op(n, &v[0]),
            // a late field that a constructor leaves out
            "unset" => return format!("(({}){{0}})", self.cty(e.ty)),
            "fuse.failed" => return "({ bool b_ = bg_failed; bg_failed = false; b_; })".into(),
            "cores.end" => return "cy_loop_end()".into(),
            "cores.done" => return format!("{} = true", self.f.done),
            _ => {}
        }
        let loc = self.loc(e.sp);
        let t0 = v.first().map(|x| x.ty).unwrap_or(UNIT);
        let elem = match self.k(t0) {
            TyK::List(x) | TyK::Set(x) | TyK::Chan(x) | TyK::Task(x) | TyK::Iter(x) => x,
            _ => UNIT,
        };
        // container prefix, e.g. L12
        let c = match self.k(t0) {
            TyK::List(_) | TyK::Dict(..) | TyK::Set(_) => {
                self.cty(t0);
                self.tname(t0)
            }
            _ => String::new(),
        };
        if let Some(x) = self.view_op(n, v, &loc) {
            return x;
        }
        // plain mapping to a runtime function with all arguments, optionally followed by the location
        let simple = |f: &str, with_loc: bool| -> Option<(String, bool)> { Some((f.to_string(), with_loc)) };
        if let Some(x) = self.quick_call(n, v) {
            return x;
        }
        if let ("cstr", Some(TX::Str(s))) = (n, v.first().map(|x| &x.k)) {
            if !s.contains('\0') {
                return format!("((const char*){})", c_str(s)); // C code may keep the address, and that of a copy would not stay valid
            }
        }
        // xs.insert(i, xs.pop(k)): the element moves inside of the list
        if let ("list.insert", TX::Op("list.pop_at" | "list.pop", p)) = (n, v.last().map_or(&TX::Int(0), |x| &x.k)) {
            if matches!((&v[0].k, &p[0].k), (TX::Local(a), TX::Local(b)) if a == b) {
                let last = super::exprs::te(TX::Int(-1), INT, v[2].sp);
                return self.seq(&[&v[0], &v[1], p.get(1).unwrap_or(&last)], |_, x| format!("{c}_carry({}, {}, {}, {loc})", x[0], x[1], x[2]));
            }
        }
        let direct = match n {
            "input" => simple("cy_input", true),
            "open" => simple("cy_open", true),
            "int.parse" => simple("cy_parse_int", true),
            "float.parse" => simple("cy_parse_float", true),
            "chr" => simple("cy_chr", true),
            "round" => simple("cy_round_i", true),
            "round.n" => simple("cy_round_n", false),
            "powmod" => simple("bg_powmod", true),
            "str.upper" => simple("cy_str_upper", false),
            "str.lower" => simple("cy_str_lower", false),
            "str.title" => simple("cy_str_title", false),
            "str.capitalize" => simple("cy_str_capitalize", false),
            "str.splitlines" => simple("cy_str_splitlines", false),
            "str.encode" if self.is_built(&v[0]) => return self.built_as(&[&v[0]], "cy_sb_encode"),
            "str.encode" => simple("cy_str_encode", false),
            "str.split" => {
                Some(("cy_str_split".to_string(), true))
            }
            "str.replace" => simple("cy_str_replace", false),
            "str.find" => simple("cy_str_find", false),
            "str.rfind" => simple("cy_str_rfind", false),
            "str.index" => simple("cy_str_index", true),
            "str.count" => simple("cy_str_count", false),
            "str.zfill" => simple("cy_str_zfill", false),
            "str.removeprefix" => simple("cy_str_removeprefix", false),
            "str.removesuffix" => simple("cy_str_removesuffix", false),
            "str.startswith" if !matches!(v[1].k, TX::Str(_)) => simple("bg_str_startswith", false),
            "str.endswith" => simple("cy_str_endswith", false),
            "str.join" if self.is_built(e) => return self.built(&[e]),
            "str.join" => simple("cy_str_join", false),
            "bytes.decode" => simple("cy_bytes_decode", true),
            "bytes.decode_lossy" => simple("cy_bytes_decode_lossy", false),
            "str.cstr" => simple("cy_str_z", false),
            "cstr" => simple("cy_cstr", false),
            "file.read" => simple("cy_file_read", true),
            "file.readline" => simple("cy_file_readline", true),
            "file.readlines" => simple("cy_file_readlines", true),
            "file.write" => simple("cy_file_write", true),
            "file.read_bytes" => simple("cy_file_read_bytes", true),
            "file.write_bytes" => simple("cy_file_write_bytes", true),
            "file.flush" => simple("cy_file_flush", true),
            "file.close" => simple("cy_file_close", false),
            "task.done" => simple("cy_task_done", false),
            "chan.new" => simple("cy_chan_new", true),
            "chan.close" => simple("cy_chan_close", false),
            "chan.len" => simple("cy_chan_len", false),
            "list.append" => simple(&format!("{c}_push"), false),
            "list.insert" => simple(&format!("{c}_insert"), false),
            "list.clear" => simple(&format!("{c}_clear"), false),
            "list.reverse" => simple(&format!("{c}_reverse"), false),
            "list.copy" => simple(&format!("{c}_copy"), false),
            "list.pop" => simple(&format!("{c}_pop"), true),
            "list.pop_at" => simple(&format!("{c}_pop_at"), true),
            "list.extend" => simple(&format!("{c}_extend"), false),
            "list.del" => simple(&format!("{c}_del_at"), true),
            "dict.get_or" | "dict.pop_or" | "dict.setdefault" => None,
            "dict.pop" => simple(&format!("{c}_pop"), true),
            "dict.move" => simple(&format!("{c}_move"), true),
            "dict.entry" => simple(&format!("{c}_entry"), false),
            "dict.value" => simple(&format!("{c}_value"), true),
            "dict.update" => simple(&format!("{c}_update"), false),
            "dict.clear" => simple(&format!("{c}_clear"), false),
            "dict.copy" => simple(&format!("{c}_copy"), false),
            "set.add" => simple(&format!("(void){c}_add"), false),
            "set.discard" => simple(&format!("(void){c}_del"), false),
            "set.remove" => simple(&format!("{c}_remove"), true),
            "set.pop" => simple(&format!("{c}_pop"), true),
            "set.clear" => simple(&format!("{c}_clear"), false),
            "set.copy" => simple(&format!("{c}_copy"), false),
            "set.union" => simple(&format!("{c}_union"), false),
            "set.intersection" => simple(&format!("{c}_inter"), false),
            "set.difference" => simple(&format!("{c}_diff"), false),
            "set.symmetric_difference" => simple(&format!("{c}_symdiff"), false),
            "set.issubset" => simple(&format!("{c}_subset"), false),
            "set.update" => simple(&format!("{c}_update"), false),
            _ => None,
        };
        if let Some((f, with_loc)) = direct {
            let l = if with_loc { format!("{}{loc}", if v.is_empty() { "" } else { ", " }) } else { String::new() };
            return self.seq_all(v, |_, x| format!("{f}({}{l})", x.join(", ")));
        }
        match n {
            "nullptr" => "((void*)0)".into(),
            "flush" => "cy_out_flush()".into(),
            "global.set" => {
                let TX::Global { id, .. } = v[0].k else { unreachable!() };
                format!("set_g{id}")
            }
            "same.object" => {
                // Only where == could go round in a circle. With the others it would show with nan whether small classes are values (values.rs).
                if self.is_struct(t0) || !self.leads_back(t0) {
                    return self.seq_all(v, |_, x| format!("((void){}, (void){}, false)", x[0], x[1]));
                }
                self.seq_all(v, |_, x| format!("((const void*){} == (const void*){})", x[0], x[1]))
            }
            "same.type" => {
                if self.is_struct(t0) || self.bare_class(t0) {
                    return self.seq_all(v, |_, x| format!("((void){}, (void){}, true)", x[0], x[1]));
                }
                self.seq_all(v, |_, x| format!("(((CyObj*){})->tid == ((CyObj*){})->tid)", x[0], x[1]))
            }
            // is the class of the first object below that of the second one, and is it asked first? See check/special.rs
            "type.below" => {
                let TX::Str(m) = &v[2].k else { unreachable!() };
                if self.bare_class(t0) || self.bare_class(v[1].ty) {
                    return self.seq_all(&v[..2], |_, x| format!("((void){}, (void){}, false)", x[0], x[1]));
                }
                let f = self.below_fn(v[1].ty, m);
                self.seq_all(&v[..2], |_, x| format!("{f}(((CyObj*){})->tid, ((CyObj*){})->tid)", x[0], x[1]))
            }
            "hash.id" => {
                let x = self.ex(&v[0]);
                if self.bare_class(t0) { format!("((i64)cy_mix((u64)(uintptr_t){x}))") } else { format!("((i64)cy_hash_id({x}))") }
            }
            "zero" => {
                let (ct, z) = (self.cty(e.ty), self.zero(e.ty));
                if z == "0" { format!("(({ct})0)") } else { format!("(({ct}){{0}})") }
            }
            "local.mark" => {
                let TX::Local(l) = v[0].k else { unreachable!() };
                self.mark(l).trim_end_matches("; ").to_string()
            }
            // `del x`: whoever looks at it from now on finds it without a value. The second argument asks whether it has one, where that is not certain.
            "name.del" => {
                let ask = v.get(1).map(|x| format!("(void)({}); ", self.ex(x))).unwrap_or_default();
                let flag = match v[0].k {
                    TX::Local(l) => self.mark(l).replace("true", "false"),
                    TX::Global { id, .. } if self.c.globals[id as usize].needs_flag => {
                        // whoever reads a reference looks at itself, see ex_value
                        let t = self.c.globals[id as usize].ty;
                        let gone = if (self.is_ptr(t) || self.is_text(t)) && !matches!(self.k(t), TyK::Opt(_)) { format!("g{id} = {}; ", self.none(t)) } else { String::new() };
                        format!("set_g{id} = false; {gone}")
                    }
                    _ => String::new(),
                };
                format!("({{ {ask}{flag}(void)0; }})")
            }
            "local.checked" => {
                let TX::Local(l) = v[0].k else { unreachable!() };
                let (x, flag, name) = (self.place(&v[0]), self.set_flag(l), self.f.locals[l as usize].name.clone());
                let (kind, text) = match self.f.locals[l as usize].store {
                    Store::EnvCell(_) => ("CY_E_NAME", "cannot access free variable '%s' where it is not associated with a value in enclosing scope"),
                    _ => ("CY_E_UNBOUND", "cannot access local variable '%s' where it is not associated with a value"),
                };
                // *(&x): what is done to a struct is done to the variable
                format!("(*({{ if (CY_UNLIKELY(!{flag})) cy_raise({kind}, {loc}, \"{text}\", {}); &{x}; }}))", c_str(&name))
            }
            "list.ptr" => {
                let x = self.ex(&v[0]);
                format!("((void*){x}->data)")
            }
            "raise" => {
                let x = self.ex(&v[0]);
                format!("cy_throw((CyExc*){x}, {loc})")
            }
            "never" => {
                let x = self.ex(&v[0]);
                if matches!(self.k(e.ty), TyK::Unit | TyK::Never) {
                    return format!("({{ {x}; __builtin_unreachable(); }})");
                }
                let (ct, t) = (self.cty(e.ty), self.tmp());
                format!("({{ {x}; __builtin_unreachable(); {ct} {t} = {}; {t}; }})", self.zero(e.ty))
            }
            "print" | "eprint" => {
                let s = self.tmp();
                let mut o = format!("({{ CySB {s}; cy_sb_init(&{s}); ");
                let sep = self.ex(&v[0]);
                let out = if n == "print" { "cy_out" } else { "bg_err" };
                // all arguments are evaluated before anything is shown, as in Python; showing one may run a __repr__ that changes what another one reads
                let shows = v[2..].iter().any(|x| self.user_code(x.ty)) && v[2..].iter().any(|x| self.eff(x) > 0);
                let late = (shows || v[2..].iter().any(|x| self.eff(x) == 2)) && v.len() > 3;
                let mut vals = vec![];
                for x in &v[2..] {
                    if !late && self.is_built(x) {
                        vals.push(String::new()); // written directly
                        continue;
                    }
                    let y = self.ex(x);
                    if late && !matches!(self.k(x.ty), TyK::Unit | TyK::Never) {
                        let (t, ct) = (self.tmp(), self.cty(x.ty));
                        write!(o, "{ct} {t} = {y}; ").unwrap();
                        vals.push(t);
                    } else {
                        vals.push(y);
                    }
                }
                for (i, x) in v[2..].iter().enumerate() {
                    if i > 0 {
                        match &v[0].k {
                            TX::Str(l) if l.is_empty() => {}
                            TX::Str(l) => write!(o, "cy_sb_lit(&{s}, {}, {}); ", c_str(l), l.len()).unwrap(),
                            _ => write!(o, "cy_sb_str(&{s}, {sep}); ").unwrap(),
                        }
                    }
                    if self.user_code(x.ty) {
                        // a __str__ that prints, or raises, does so behind what is shown already
                        write!(o, "{out}({s}.p, {s}.len); {s}.len = 0; ").unwrap();
                    }
                    if vals[i].is_empty() {
                        let was = std::mem::replace(&mut self.f.printing, true);
                        self.piece(&mut o, &format!("&{s}"), x);
                        self.f.printing = was;
                        continue;
                    }
                    let t = self.show(x.ty, &format!("&{s}"), &vals[i], false);
                    write!(o, "{t} ").unwrap();
                }
                match &v[1].k {
                    TX::Str(l) if l.is_empty() => {}
                    TX::Str(l) => write!(o, "cy_sb_lit(&{s}, {}, {}); ", c_str(l), l.len()).unwrap(),
                    _ => {
                        let end = self.ex(&v[1]);
                        write!(o, "cy_sb_str(&{s}, {end}); ").unwrap()
                    }
                }
                o + &format!("{out}({s}.p, {s}.len); }})")
            }
            "str" | "repr" => {
                if let Some(t) = self.front_num("", &v[0]) {
                    return t;
                }
                let (x, s) = (self.ex(&v[0]), self.tmp());
                let t = self.show(t0, &format!("&{s}"), &x, n == "repr");
                format!("({{ CySB {s}; cy_sb_init(&{s}); {t} cy_sb_finish(&{s}); }})")
            }
            "gpu.list" => {
                let ct = self.cty(e.ty);
                let x = self.ex(&v[0]);
                format!("(({ct})&((CygMem*){x})->list)")
            }
            // the number of an element of an array on the card, when the card has finished with it: for reading, or also for writing
            "gpu.look" | "gpu.touch" => {
                let at = self.ex(&v[1]);
                if self.calm {
                    return at; // the loop has waited before it began
                }
                let m = self.ex(&v[0]);
                format!("({{ const i64 k_ = {at}; cyg_{}({m}); k_; }})", &n[4..])
            }
            "gpu.glsl" => {
                let TX::Int(i) = v[0].k else { unreachable!("an instance") };
                let text = self.c.shaders.get(&(i as InstId)).cloned().unwrap_or_default();
                self.ex(&crate::check::te(TX::Str(text), STR, e.sp))
            }
            "gpu.fits" => "((void)0)".into(),
            "gpu.flush" => if self.f.card { "cyg_flush(&card_)".into() } else { "((void)0)".into() },
            "item.size" => format!("((i64)sizeof({}))", self.cty(elem)),
            "prefetch" => {
                let ct = self.cty(t0);
                let (xs, i, t) = (self.ex(&v[0]), self.ex(&v[1]), self.tmp());
                // any address may be asked for, also one outside of the list
                format!("({{ {ct} {t} = {xs}; __builtin_prefetch((const void*)((uintptr_t){t}->data + (uintptr_t)({i}) * sizeof(*{t}->data))); }})")
            }
            "list.made" => self.note_room(&v[0]),
            "len" => {
                if let Some(n) = self.fixed_len(&v[0]) {
                    return format!("{n}LL");
                }
                let x = self.ex(&v[0]);
                match self.k(t0) {
                    TyK::Str => format!("cy_str_len({x})"),
                    TyK::List(_) => format!("CY_LEN({x})"),
                    _ => format!("{x}->count"),
                }
            }
            "ord" => {
                if let TX::Index(s, i) = &v[0].k {
                    if self.c.t.sh(s.ty) == STR {
                        return self.seq(&[s, i], |_, x| format!("bg_ord_at({}, {}, {loc})", x[0], x[1]));
                    }
                }
                if let TX::Str(s) = &v[0].k {
                    if s.chars().count() == 1 {
                        return format!("{}LL", s.chars().next().unwrap() as u32);
                    }
                }
                let x = self.ex(&v[0]);
                format!("bg_ord({x}, {loc})")
            }
            "hex" | "oct" | "bin" => {
                let x = self.ex(&v[0]);
                format!("cy_int_base({x}, {})", match n { "hex" => 16, "oct" => 8, _ => 2 })
            }
            "abs" => {
                let x = self.ex(&v[0]);
                match self.k(e.ty) {
                    TyK::F64 => format!("fabs({x})"),
                    TyK::F32 => format!("fabsf({x})"),
                    TyK::Int(_) if self.nonneg(&v[0]) => x,
                    TyK::Int(k) if k != IntK::I64 => format!("CY_CONV({}, bg_iabs({x}, {loc}), {loc})", k.c_name()),
                    _ if self.is_narrow() => {
                        let t = self.tmp();
                        format!("({{ const i32 {t} = {x}; {t} < 0 ? (i32)(0 - (u32){t}) : {t}; }})")
                    }
                    _ if self.f.loose.is_some() => {
                        let t = self.tmp();
                        format!("({{ const i64 {t} = {x}; {t} < 0 ? (i64)(0 - (u64){t}) : {t}; }})")
                    }
                    _ if self.is_sure(e) || self.bits(&v[0]) < 63 => {
                        let t = self.tmp();
                        format!("({{ const i64 {t} = {x}; {t} < 0 ? -{t} : {t}; }})")
                    }
                    _ => format!("bg_iabs({x}, {loc})"),
                }
            }
            "float.quotient" => self.seq_all(v, |_, x| format!("({} / {})", x[0], x[1])),
            "min2" | "max2" if self.nest_order(e).is_some() => {
                // in the order that fills.rs has chosen; nothing in it can fail
                let (ct, o) = (self.cty(e.ty), if n == "min2" { "<" } else { ">" });
                // SAFETY: nodes of the function body
                let all: Vec<String> = self.nest_order(e).unwrap().into_iter().map(|x| self.ex(unsafe { &*x })).collect();
                all.into_iter().reduce(|x, y| {
                    let (a, b) = (self.tmp(), self.tmp());
                    format!("({{ const {ct} {a} = {x}, {b} = {y}; {b} {o} {a} ? {b} : {a}; }})")
                }).unwrap()
            }
            "min2" | "max2" if self.stays_at_end(n, v).is_some() => {
                // min(a + b, 255) of two bytes: processors have it for whole vectors of bytes
                let (x, y, k) = self.stays_at_end(n, v).unwrap();
                let (ct, c, a, b, r) = (self.cty(e.ty), k.c_name(), self.tmp(), self.tmp(), self.tmp());
                let min = n == "min2";
                self.seq(&[x, y], |_, x| {
                    let last = if min { format!("{r} = ({c})~{b}; ({ct})({c})({b} + ({a} < {r} ? {a} : {r}));") } else { format!("{r} = {a} < {b} ? {a} : {b}; ({ct})({c})({a} - {r});") };
                    format!("({{ const {c} {a} = {}, {b} = {}, {last} }})", x[0], x[1])
                })
            }
            "min2" | "max2" => {
                let ct = self.cty(e.ty);
                let o = if n == "min2" { "<" } else { ">" };
                self.seq_all(v, |g, x| {
                    let (a, b) = (g.tmp(), g.tmp());
                    format!("({{ {ct} {a} = {}, {b} = {}; {b} {o} {a} ? {b} : {a}; }})", x[0], x[1])
                })
            }
            "int.bit_length" if self.k(t0) == TyK::Int(IntK::U64) => format!("({{ u64 v_ = {}; v_ == 0 ? 0 : 64 - (i64)__builtin_clzll(v_); }})", self.ex(&v[0])),
            "int.bit_count" if self.k(t0) == TyK::Int(IntK::U64) => format!("cy_popcount({})", self.ex(&v[0])),
            "int.bit_length" => format!("({{ i64 v_ = {}; v_ == 0 ? 0 : 64 - (i64)__builtin_clzll(v_ < 0 ? -(u64)v_ : (u64)v_); }})", self.ex(&v[0])),
            "int.bit_count" => format!("({{ i64 v_ = {}; cy_popcount(v_ < 0 ? -(u64)v_ : (u64)v_); }})", self.ex(&v[0])),
            "float.is_integer" => format!("({{ f64 v_ = {}; isfinite(v_) && floor(v_) == v_; }})", self.ex(&v[0])),
            "hash" => {
                let x = self.ex(&v[0]);
                format!("((i64)({} >> 1))", self.hash_text(t0, &x))
            }
            "id" if self.value_enum(t0) => {
                let (x, t, ct) = (self.ex(&v[0]), self.tmp(), self.cty(t0));
                format!("({{ {ct} {t} = {x}; (i64)({} >> 1); }})", self.value_key(t0, &t))
            }
            "id" if self.is_text(t0) => format!("bg_text_id({})", self.ex(&v[0])),
            "id" => format!("((i64)(intptr_t){})", self.ex(&v[0])),
            "clone" => {
                let (x, ct) = (self.ex(&v[0]), self.cty(t0));
                if self.bare_class(t0) {
                    let (a, b, n) = (self.tmp(), self.tmp(), self.tname(t0));
                    let tid = self.tid(t0);
                    let new = self.alloc_text(&n, (0, t0), tid);
                    return format!("({{ {ct} {a} = {x}; {ct} {b} = {new}; *{b} = *{a}; {b}; }})");
                }
                format!("(({ct})(void*)cy_clone((const CyObj*){x}))")
            }
            "typename" => {
                if matches!(self.class_kind(t0), Some(ClassKind::Class | ClassKind::Trait)) {
                    let x = self.ex(&v[0]);
                    return format!("({{ {} t_ = {x}; cy_str_z({}); }})", self.cty(t0), self.class_name(t0, "t_"));
                }
                if let TyK::Opt(inner) = self.k(t0) {
                    // the type of the value, or NoneType
                    let (x, a, ct) = (self.ex(&v[0]), self.tmp(), self.cty(t0));
                    let none = self.str_lit("NoneType");
                    let object = matches!(self.class_kind(inner), Some(ClassKind::Class | ClassKind::Trait));
                    let name = if object { format!("cy_str_z({})", self.class_name(inner, &a)) } else {
                        let s = self.c.t.show(inner).replace("list[u8]", "bytes");
                        self.str_lit(&s)
                    };
                    let test = self.there(t0, &a);
                    return format!("({{ {ct} {a} = {x}; {test} ? {name} : {none}; }})");
                }
                let s = self.c.t.show(t0).replace("list[u8]", "bytes");
                self.str_lit(&s)
            }
            "next" => {
                let (y, ct) = (self.cty(elem), self.cty(t0));
                let (x, a, b) = (self.ex(&v[0]), self.tmp(), self.tmp());
                format!("({{ {ct} {a} = {x}; {y} {b}; if (!{a}->next({a}, &{b})) cy_raise_more(CY_E_STOPITER, {loc}, \"\", \"iterator is exhausted\"); {b}; }})")
            }
            // an element of a generator expression that is written out as a loop: a generator at work, see check/stops.rs
            "generator.part" => {
                let (x, a, ct) = (self.ex(&v[0]), self.tmp(), self.cty(t0));
                format!("({{ cy_th.gens++; {ct} {a} = {x}; cy_th.gens--; {a}; }})")
            }
            "iter.suspended" => {
                let (x, a, ct) = (self.ex(&v[0]), self.tmp(), self.cty(t0));
                format!("({{ {ct} {a} = {x}; {a}->state != 0 && {a}->state != {a}->end; }})")
            }
            "iter.finish" => {
                let (x, a, ct) = (self.ex(&v[0]), self.tmp(), self.cty(t0));
                format!("({{ {ct} {a} = {x}; {a}->state = {a}->end; }})")
            }
            "iter.throw" => {
                let (y, ct, oc) = (self.cty(elem), self.cty(t0), self.cty(e.ty));
                let none = self.none(e.ty);
                self.seq_all(v, |g, x| {
                    let (a, b) = (g.tmp(), g.tmp());
                    let s = g.some(e.ty, &b);
                    format!("({{ {ct} {a} = {}; {y} {b}; {a}->thrown = (CyExc*){}; {oc} r{a} = {a}->next({a}, &{b}) ? {s} : {none}; r{a}; }})", x[0], x[1])
                })
            }
            "next.opt" => {
                let (y, ct, oc) = (self.cty(elem), self.cty(t0), self.cty(e.ty));
                let (x, a, b) = (self.ex(&v[0]), self.tmp(), self.tmp());
                let (s, z) = (self.some(e.ty, &b), self.none(e.ty));
                format!("({{ {ct} {a} = {x}; {y} {b}; {oc} r{a} = {a}->next({a}, &{b}) ? {s} : {z}; r{a}; }})")
            }
            "repeat" => {
                if self.c.t.sh(t0) == STR {
                    return self.seq_all(v, |_, x| format!("cy_str_repeat({}, {}, {loc})", x[0], x[1]));
                }
                // [x] * n fills directly
                if let TX::List(items) = &v[0].k {
                    if items.len() == 1 {
                        return self.seq(&[&items[0], &v[1]], |_, x| format!("{c}_filled({}, {}, {loc})", x[0], x[1]));
                    }
                }
                self.seq_all(v, |_, x| format!("{c}_repeat({}, {}, {loc})", x[0], x[1]))
            }
            "list.zeroed" => {
                let TyK::List(et) = self.k(e.ty) else { unreachable!() };
                self.cty(e.ty);
                let n = self.tname(e.ty);
                let ct = self.cty(et);
                let x = self.ex(&v[0]);
                let z = if self.zero(et) == "0" { "0".to_string() } else { format!("(({ct}){{0}})") };
                format!("{n}_filled({z}, {x}, {loc})")
            }
            "list.unset" => {
                self.cty(e.ty);
                let (n, x) = (self.tname(e.ty), self.ex(&v[0]));
                format!("{n}_unset({x}, {loc})")
            }
            "par.slots" => {
                // Holds one parcel pointer per element until par.collect turns them into values.
                let (ct, n) = (self.cty(e.ty), self.tname(e.ty));
                let x = self.ex(&v[0]);
                let t = self.tmp();
                format!("({{ i64 n{t} = {x}; {ct} {t} = {n}_new(n{t}); memset((void*){t}->data, 0, (size_t)n{t} * sizeof *{t}->data); CY_SET_LEN({t}, n{t}); {t}; }})")
            }
            "par.store" => {
                let (bn, tid) = self.boxed(elem);
                let ct = self.cty(elem);
                self.seq_all(v, |g, x| {
                    let t = g.tmp();
                    format!("({{ {ct} v{t} = {}; {bn}* {t} = cy_alloc(sizeof({bn}), {tid}); {t}->v = v{t}; cy_put_parcel((void*)&{}->data[{}], cy_pack((CyObj*){t})); }})", x[2], x[0], x[1])
                })
            }
            "par.collect" => {
                let (bn, _) = self.boxed(elem);
                let (ct, ec) = (self.cty(e.ty), self.cty(elem));
                let (x, t) = (self.ex(&v[0]), self.tmp());
                format!(
                    "({{ {ct} {t} = {x}; for (i64 i_ = 0; i_ < CY_LEN({t}); i_++) {{ CyParcel* p_; memcpy(&p_, (void*)&{t}->data[i_], sizeof p_); memset((void*)&{t}->data[i_], 0, sizeof({ec})); {t}->data[i_] = (({bn}*)cy_unpack(p_))->v; }} {t}; }})"
                )
            }
            "unpack.check" => {
                let x = self.ex(&v[0]);
                let (k, exact) = (self.ex(&v[1]), matches!(v[2].k, TX::Bool(true)));
                let len = if self.c.t.sh(t0) == STR { format!("cy_str_len({x})") } else { format!("CY_LEN({x})") };
                let least = if exact { "" } else { "at least " };
                let names = const_val(&v[1]).expect("the number of names");
                let many = if exact { format!("if (CY_UNLIKELY(n_ > {k})) cy_raise_more(CY_E_VALUE, {loc}, \"too many values to unpack (expected {names})\", \"got %lld\", (long long)n_); ") } else { String::new() };
                format!("({{ i64 n_ = {len}; if (CY_UNLIKELY(n_ < {k})) cy_raise(CY_E_VALUE, {loc}, \"not enough values to unpack (expected {least}%lld, got %lld)\", (long long){k}, (long long)n_); {many}}})")
            }
            // ------------------------------------------------ strings
            "str.ljust" | "str.rjust" | "str.center" => {
                let m = match n { "str.ljust" => 0, "str.rjust" => 1, _ => 2 };
                self.seq_all(v, |_, x| format!("cy_str_pad({}, {}, {}, {m}, {loc})", x[0], x[1], x[2]))
            }
            "str.isdigit" | "str.isalpha" | "str.isalnum" | "str.isspace" | "str.isupper" | "str.islower" => {
                let w = match n { "str.isdigit" => 0, "str.isalpha" => 1, "str.isalnum" => 2, "str.isspace" => 3, "str.isupper" => 4, _ => 5 };
                if let TX::Index(s, i) = &v[0].k {
                    // s[i].isdigit(): the character needs no text
                    if self.c.t.sh(s.ty) == STR {
                        return self.seq(&[s, i], |_, x| format!("bg_code_is(bg_ord_at({}, {}, {loc}), {w}, {loc})", x[0], x[1]));
                    }
                }
                format!("bg_text_is({}, {w})", self.ex(&v[0]))
            }
            "str.startswith" => {
                let TX::Str(l) = &v[1].k else { unreachable!() };
                let (x, l) = (self.ex(&v[0]), l.clone());
                self.starts_lit(&x, &l).unwrap_or_else(|| format!("cy_str_startswith({x}, {})", self.str_lit(&l)))
            }
            "in.str" if self.one_char(&v[0]).is_some() => format!("bg_str_has({}, {})", self.ex(&v[1]), self.one_char(&v[0]).unwrap()),
            "in.str" => match &v[1].k {
                TX::Str(l) if l.is_ascii() => {
                    let x = self.ex(&v[0]);
                    self.in_lit(&x, l)
                }
                _ => self.seq_all(v, |_, x| format!("cy_str_contains({}, {})", x[1], x[0])),
            },
            // ------------------------------------------------ lists
            "in.list" => {
                self.lists.get_mut(&self.c.t.sh(v[1].ty)).map(|f| f.0 = true);
                let lt = self.c.t.sh(v[1].ty);
                self.cty(lt);
                self.lists.entry(lt).or_insert((false, false)).0 = true;
                let n = self.tname(lt);
                self.seq_all(v, |_, x| format!("({n}_find({}, {}, 0) >= 0)", x[1], x[0]))
            }
            "in.set" | "in.dict" => {
                self.cty(v[1].ty);
                let n = self.tname(v[1].ty);
                self.seq_all(v, |_, x| format!("{n}_has({}, {})", x[1], x[0]))
            }
            "list.reserve" => self.seq_all(v, |_, x| format!("{c}_reserve({}, {})", x[0], x[1])),
            "list.remove" | "list.count" | "list.index" => {
                let lt = self.c.t.sh(t0);
                self.lists.entry(lt).or_insert((false, false)).0 = true;
                match n {
                    "list.remove" => self.seq_all(v, |_, x| format!("{c}_remove({}, {}, {loc})", x[0], x[1])),
                    "list.count" => self.seq_all(v, |_, x| format!("{c}_count({}, {})", x[0], x[1])),
                    _ => {
                        let f = self.not_in_list(elem);
                        let ct = self.cty(elem);
                        self.seq_all(v, |g, x| {
                            let (t, y) = (g.tmp(), g.tmp());
                            format!("({{ {ct} {y} = {}; i64 {t} = {c}_find({}, {y}, {}); if (CY_UNLIKELY({t} < 0)) {f}({y}, {loc}); {t}; }})", x[1], x[0], x[2])
                        })
                    }
                }
            }
            "list.sort" => {
                let lt = self.c.t.sh(t0);
                self.lists.entry(lt).or_insert((false, false)).1 = true;
                self.seq_all(v, |_, x| format!("{c}_sort({}, {})", x[0], x[1]))
            }
            "list.sort_by" => {
                let TyK::List(kt) = self.k(v[1].ty) else { unreachable!() };
                self.cty(v[1].ty);
                let (et, kt) = (self.c.t.sh(elem), self.c.t.sh(kt));
                self.sortkeys.insert((et, kt), ());
                let ct = self.cty(t0);
                let kc = self.cty(v[1].ty);
                self.seq_all(v, |g, x| {
                    let (a, b) = (g.tmp(), g.tmp());
                    format!("({{ {ct} {a} = {}; {kc} {b} = {}; BG_SORT_BY(SK{}_{}_sort, {a}, {b}, {}, {loc}); }})", x[0], x[1], et.0, kt.0, x[2])
                })
            }
            "list.set_slice" if matches!((&v[3].k, &v[5].k), (TX::Int(1), TX::Slice(..))) && !self.is_ready(&v[5]) => {
                let TX::Slice(from, p) = &v[5].k else { unreachable!() };
                let (zero, one) = (super::exprs::te(TX::Int(0), INT, e.sp), super::exprs::te(TX::Int(1), INT, e.sp));
                let had = p[0].is_some() as u8 | (p[1].is_some() as u8) << 1;
                // in the order in which Python looks at them: first the right side
                let turned = matches!((&from.k, &v[0].k, &p[2]), (TX::Local(a), TX::Local(b), Some(step)) if a == b && matches!(step.k, TX::Int(-1)));
                let all: Vec<&TE> = vec![from, p[0].as_deref().unwrap_or(&zero), p[1].as_deref().unwrap_or(&zero), p[2].as_deref().unwrap_or(&one), &v[0], &v[1], &v[2], &v[4]];
                if turned {
                    return self.seq(&all, |_, x| format!("{c}_turn_part({}, {}, {}, {}, {}, {}, {had}, {loc})", x[4], x[5], x[6], x[7], x[1], x[2]));
                }
                self.seq(&all, |_, x| format!("{c}_set_part({}, {}, {}, {}, {}, {}, {}, {}, {had}, {loc})", x[4], x[5], x[6], x[7], x[0], x[1], x[2], x[3]))
            }
            "list.set_slice" => self.seq_all(v, |_, x| format!("{c}_set_slice({}, {}, {}, {}, {}, {}, {loc})", x[0], x[1], x[2], x[3], x[4], x[5])),
            "list.del_slice" => self.seq_all(v, |_, x| format!("{c}_del_slice({}, {}, {}, {}, {}, {loc})", x[0], x[1], x[2], x[3], x[4])),
            // ------------------------------------------------ dicts and sets
            "dict.del" => {
                let TyK::Dict(k, _) = self.k(t0) else { unreachable!() };
                let kc = self.cty(k);
                self.seq_all(v, |g, x| {
                    let t = g.tmp();
                    format!("({{ {c}* d{t} = {}; {kc} {t} = {}; if (!{c}_del(d{t}, {t})) {c}_get(d{t}, {t}, {loc}); }})", x[0], x[1])
                })
            }
            "dict.get" => {
                let TyK::Dict(_, val) = self.k(t0) else { unreachable!() };
                let vc = self.cty(val);
                self.seq_all(v, |g, x| {
                    let t = g.tmp();
                    let y = if matches!(g.k(val), TyK::Opt(_)) { format!("*{t}") } else { g.some(e.ty, &format!("*{t}")) };
                    let z = g.none(e.ty);
                    format!("({{ {vc}* {t} = {c}_find({}, {}); {t} ? {y} : {z}; }})", x[0], x[1])
                })
            }
            "dict.get_or" => {
                let vc = self.cty(e.ty);
                let TyK::Dict(kt, _) = self.k(t0) else { unreachable!() };
                let lazy = self.eff(&v[2]) == 0;
                self.seq_all(v, |g, x| {
                    let t = g.tmp();
                    if lazy {
                        format!("({{ {vc}* {t} = {c}_find({}, {}); {t} ? *{t} : {}; }})", x[0], x[1], x[2])
                    } else {
                        let kc = g.cty(kt);
                        format!("({{ {c}* d{t} = {}; {kc} k{t} = {}; {vc} v{t} = {}; {vc}* {t} = {c}_find(d{t}, k{t}); {t} ? *{t} : v{t}; }})", x[0], x[1], x[2])
                    }
                })
            }
            "dict.pop_or" => {
                let (vc, TyK::Dict(k, _)) = (self.cty(e.ty), self.k(t0)) else { unreachable!() };
                let kc = self.cty(k);
                self.seq_all(v, |g, x| {
                    let t = g.tmp();
                    format!("({{ {c}* d{t} = {}; {kc} k{t} = {}; {vc} r{t} = {}; {vc}* {t} = {c}_find(d{t}, k{t}); if ({t}) r{t} = *{t}; if ({t}) {c}_del(d{t}, k{t}); r{t}; }})", x[0], x[1], x[2])
                })
            }
            "dict.pop_opt" => {
                let TyK::Dict(k, val) = self.k(t0) else { unreachable!() };
                let (vc, kc, oc) = (self.cty(val), self.cty(k), self.cty(e.ty));
                self.seq_all(v, |g, x| {
                    let t = g.tmp();
                    let y = if matches!(g.k(val), TyK::Opt(_)) { format!("*{t}") } else { g.some(e.ty, &format!("*{t}")) };
                    let z = g.none(e.ty);
                    format!("({{ {c}* d{t} = {}; {kc} k{t} = {}; {vc}* {t} = {c}_find(d{t}, k{t}); {oc} r{t} = {t} ? {y} : {z}; if ({t}) {c}_del(d{t}, k{t}); r{t}; }})", x[0], x[1])
                })
            }
            "dict.setdefault" => {
                let vc = self.cty(e.ty);
                self.seq_all(v, |g, x| {
                    let t = g.tmp();
                    format!("({{ {vc} v{t} = {}; bool n{t}; {vc}* {t} = {c}_slot({}, {}, &n{t}); if (n{t}) *{t} = v{t}; *{t}; }})", x[2], x[0], x[1])
                })
            }
            "dict.keys" | "dict.values" | "dict.items" => {
                let (lt, ln) = (self.cty(e.ty), self.tname(e.ty));
                let TyK::List(et) = self.k(e.ty) else { unreachable!() };
                let ec = self.cty(et);
                let (x, t) = (self.ex(&v[0]), self.tmp());
                let item = match n {
                    "dict.keys" => format!("d{t}->ents[i_].key"),
                    "dict.values" => format!("d{t}->ents[i_].val"),
                    _ => format!("(({ec}){{d{t}->ents[i_].key, d{t}->ents[i_].val}})"),
                };
                format!("({{ {c}* d{t} = {x}; {lt} {t} = {ln}_new(d{t}->count); for (i64 i_ = 0; (i_ = {c}_next(d{t}, i_)) >= 0; i_++) {ln}_push({t}, {item}); {t}; }})")
            }
            "dict.popitem" | "dict.popfirst" => {
                let (ct, x, t) = (self.cty(e.ty), self.ex(&v[0]), self.tmp());
                format!("({{ {c}E {t}; if (!{c}_{}({x}, &{t})) cy_raise(CY_E_KEY, {loc}, \"'popitem(): dictionary is empty'\"); ({ct}){{{t}.key, {t}.val}}; }})", &n[5..])
            }
            "dict.merge" => self.seq_all(v, |g, x| {
                let t = g.tmp();
                format!("({{ {c}* {t} = {c}_copy({}); {c}_update({t}, {}); {t}; }})", x[0], x[1])
            }),
            "set.issuperset" => self.seq_all(v, |_, x| format!("{c}_subset({}, {})", x[1], x[0])),
            "set.isdisjoint" => self.seq_all(v, |_, x| format!("({c}_inter({}, {})->count == 0)", x[0], x[1])),
            // ------------------------------------------------ threads
            "task.join" => {
                let x = self.ex(&v[0]);
                if matches!(self.k(e.ty), TyK::Unit | TyK::Never) {
                    return format!("((void)cy_task_join({x}, {loc}))");
                }
                let (bn, _) = self.boxed(e.ty);
                format!("(({bn}*)cy_task_join({x}, {loc}))->v")
            }
            "deep.copy" => {
                let (bn, tid) = self.boxed(t0);
                let (x, ct, own) = (self.ex(&v[0]), self.cty(t0), self.own_copy());
                let t = self.tmp();
                format!("({{ {ct} v{t} = {x}; {bn}* {t} = cy_alloc(sizeof({bn}), {tid}); {t}->v = v{t}; (({bn}*)cy_deep_copy((CyObj*){t}, {own}))->v; }})")
            }
            "chan.send" => {
                let (bn, tid) = self.boxed(elem);
                let ct = self.cty(elem);
                self.seq_all(v, |g, x| {
                    let t = g.tmp();
                    format!("({{ {ct} v{t} = {}; {bn}* {t} = cy_alloc(sizeof({bn}), {tid}); {t}->v = v{t}; cy_chan_send({}, (CyObj*){t}, {loc}); }})", x[1], x[0])
                })
            }
            "chan.recv" | "chan.try" => {
                let (bn, _) = self.boxed(elem);
                let (x, t) = (self.ex(&v[0]), self.tmp());
                let val = format!("(({bn}*){t})->v");
                let y = if matches!(self.k(elem), TyK::Opt(_)) { val } else { self.some(e.ty, &val) };
                let z = self.none(e.ty);
                format!("({{ CyObj* {t} = cy_chan_{}({x}); {t} ? {y} : {z}; }})", &n[5..])
            }
            _ => unreachable!("operation {n}"),
        }
    }

    /// The usual specifications of numbers: an own call for each, so that nobody has to read them while the program runs
    fn plain_spec(&mut self, sb: &str, t: Ty, y: &str, spec: &str, loc: &str) -> Option<String> {
        let digits = |s: &str| s.len() - s.trim_start_matches(|c: char| c.is_ascii_digit()).len();
        let zero = spec.starts_with('0');
        let (width, rest) = spec[zero as usize..].split_at(digits(&spec[zero as usize..]));
        let width: u32 = if width.is_empty() { 0 } else { width.parse().ok().filter(|w| *w <= 99)? };
        let k = self.tmp();
        match self.k(t) {
            TyK::Int(kind) => {
                let how = match rest { "" | "d" => 0, "x" => 1, "X" => 2, _ => return None } + if zero { 4 } else { 0 };
                Some(if kind.signed() {
                    format!("{{ const i64 {k} = {y}; cy_sb_pad({sb}, {k} < 0 ? 0 - (u64){k} : (u64){k}, {k} < 0, {width}, {how}); }} ")
                } else {
                    format!("cy_sb_pad({sb}, {y}, false, {width}, {how}); ")
                })
            }
            TyK::F64 | TyK::F32 if !zero => {
                let prec: u32 = rest.strip_prefix('.')?.strip_suffix('f').filter(|p| (1..=2).contains(&p.len()) && digits(p) == p.len())?.parse().ok().filter(|p| *p <= 19)?;
                Some(format!("cy_sb_fixed({sb}, {y}, {width}, {prec}, {loc}); "))
            }
            _ => None,
        }
    }

    /// Appends the value `y` of `v` to the string builder `sb` as the format specification says
    pub fn fmt_spec(&mut self, o: &mut String, sb: &str, v: &TE, y: &str, repr: bool, spec: &TE) {
        let loc = self.loc(v.sp);
        if let (TX::FStr(p), false) = (&spec.k, repr) {
            if let Some(call) = if let [FP::Lit(l)] = &p[..] { self.plain_spec(sb, v.ty, y, l, &loc) } else { None } {
                return o.push_str(&call);
            }
        }
        let sp = self.ex(spec);
        let sp = match &spec.k {
            // constant spec: use a static string
            TX::FStr(p) if p.iter().all(|x| matches!(x, FP::Lit(_))) => {
                let l: String = p.iter().map(|x| if let FP::Lit(l) = x { l.as_str() } else { "" }).collect();
                self.str_lit(&l)
            }
            _ => sp,
        };
        let k = self.k(v.ty);
        let mut y = y.to_string();
        if self.eff(spec) == 2 && !matches!(k, TyK::Unit | TyK::Never) {
            // the value is evaluated before a computed format spec
            let (t, ct) = (self.tmp(), self.cty(v.ty));
            write!(o, "{ct} {t} = {y}; ").unwrap();
            y = t;
        }
        let y = y.as_str();
        let r = self.tmp();
        let line = match k {
            _ if repr => {
                let t = self.show(v.ty, &format!("&{r}"), y, true);
                format!("{{ CySB {r}; cy_sb_init(&{r}); {t} cy_fmt_str({sb}, cy_sb_finish(&{r}), {sp}, {loc}); }} ")
            }
            TyK::Py => format!("cy_sb_str({sb}, cy_py_format({y}, {sp}, {loc})); "),
            TyK::Int(IntK::U64) => format!("cy_fmt_u64({sb}, {y}, {sp}, {loc}); "),
            TyK::Int(_) if matches!(&v.k, TX::Num(x) if self.c.t.sh(x.ty) == BOOL) => format!("cy_fmt_bool({sb}, {y}, {sp}, {loc}); "),
            TyK::Int(_) => format!("cy_fmt_i64({sb}, {y}, {sp}, {loc}); "),
            TyK::F64 | TyK::F32 => format!("cy_fmt_f64({sb}, {y}, {sp}, {loc}); "),
            TyK::Str => format!("cy_fmt_str({sb}, {y}, {sp}, {loc}); "),
            _ => {
                let t = self.show(v.ty, &format!("&{r}"), y, false);
                format!("{{ CySB {r}; cy_sb_init(&{r}); {t} cy_fmt_str({sb}, cy_sb_finish(&{r}), {sp}, {loc}); }} ")
            }
        };
        o.push_str(&line);
    }
}
