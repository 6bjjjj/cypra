//! Loops for the graphics card: the C code that hands them over, and the way out when that is not possible. The shaders are made in gpu/, std/gpu.h does
//! the work when the program runs.
use super::*;
use crate::ast::BinOp;
use crate::check::{bx, te};
use crate::gpu::kir::{Fault, Source, Stage, E, KT, KX};
use crate::gpu::{Poly, Program, Proof, Sym, HEAD};

/// How the ordinary loop has to run when the card does not do it
pub struct Way {
    pub lo: String,
    pub hi: String,
    /// C condition: one iteration after the other
    pub serial: String,
}

fn ctype(t: KT) -> &'static str {
    match t {
        KT::Bool => "bool",
        KT::F32 => "f32",
        KT::F64 => "f64",
        KT::Int(k) => k.c_name(),
    }
}

impl Gen<'_> {
    pub fn card_header(&mut self) {
        let h = Header::locate("gpu.h", "", true);
        if !self.headers.contains(&h) {
            self.headers.push(h);
        }
    }

    /// Does a loop of this function use lists, which are copied to the card and back?
    pub fn lends(&self, b: &[TS]) -> bool {
        let mut hit = false;
        stmts::deep(b, &mut |_| {}, &mut |s| if let SX::ParFor { gpu: Some(k), .. } = &s.k {
            hit |= self.c.kernels.get(*k as usize).is_some_and(|p| p.k.bufs.iter().any(|b| !b.array));
        });
        hit
    }

    /// The loop `s`, on the card if there is one
    pub fn card_loop(&mut self, o: &mut String, s: &TS, number: u32) {
        let SX::ParFor { lo, hi, .. } = &s.k else { unreachable!("a parallel loop") };
        self.card_header();
        self.card_program(number);
        let n = self.id();
        let (a, b, loc) = (self.ex(lo), self.ex(hi), self.loc(s.sp));
        writeln!(o, "{{ const i64 lo{n} = {a}, hi{n} = {b}; bool there{n} = false;\nif (hi{n} > CY_RANGE_MAX || lo{n} < -CY_RANGE_MAX) cy_fail_overflow({loc});\nif (lo{n} < hi{n}) {{").unwrap();
        let p: *const Program = &self.c.kernels[number as usize];
        // SAFETY: nothing below adds or removes a kernel; the generator only needs its own fields while it reads this one.
        let p = unsafe { &*p };
        let k = &p.k;
        // numbers and lists from outside
        for (i, w) in k.words.iter().enumerate() {
            let v = match &w.from {
                Source::Value(e) => self.ex(e),
                Source::Has(e) => {
                    let e = te(TX::IsNone(bx(e.clone())), BOOL, e.sp);
                    format!("!{}", self.ex(&e))
                }
                Source::Low => format!("lo{n}"),
                Source::High => format!("hi{n}"),
                Source::Text(_) => unreachable!("only drawing shaders have these"),
            };
            writeln!(o, "const {} w{i} = {v};", ctype(w.t)).unwrap();
        }
        for (i, b) in k.bufs.iter().enumerate() {
            let v = self.ex(&b.host);
            if b.array {
                let ci = self.c.class_inst(b.host.ty).expect("checked class");
                let m = self.c.class_insts[ci].fields.iter().position(|f| f.name == "_m").expect("the memory of an array") as u32;
                let ct = self.cty(b.host.ty);
                let cell = self.field_of(b.host.ty, m, &format!("a{n}_{i}"));
                writeln!(o, "{ct} a{n}_{i} = {v}; CygMem* m{i} = (CygMem*){cell}; const i64 len{i} = CY_LEN(&m{i}->list);").unwrap();
                // the indices are tested against the shape
                let sizes = crate::gpu::array_sizes(self.c, &b.host).iter().map(|e| format!("(__int128){}", self.ex(e))).collect::<Vec<_>>();
                writeln!(o, "if (CY_UNLIKELY({} != len{i})) cy_raise(CY_E_VALUE, {loc}, \"the shape of an array does not fit its size any more\");", sizes.join(" * ")).unwrap();
            } else {
                writeln!(o, "CyListU8* m{i} = (CyListU8*){v}; const i64 len{i} = m{i} ? CY_LEN(m{i}) : 0;").unwrap();
            }
        }
        // two names for one list, of which one is written: an iteration could meet another one through the other name
        for (i, a) in k.bufs.iter().enumerate() {
            for (j, b) in k.bufs.iter().enumerate() {
                // (an array may appear a second time with another shape)
                let alike = self.c.t.sh(a.host.ty) == self.c.t.sh(b.host.ty) || a.array && b.array;
                let twice = p.plan.writes[i] && i != j && !(p.plan.writes[j] && j < i) && alike;
                if twice && !k.opt.races {
                    writeln!(o, "if (CY_UNLIKELY((void*)m{i} == (void*)m{j}) && len{i}) cy_raise(CY_E_RUNTIME, {loc}, \"this parallel loop writes a list that it also uses under another name\");").unwrap();
                }
            }
        }
        // the size of every merged loop
        let mut guards = vec![];
        for (d, a) in k.axes.iter().enumerate().skip(1) {
            let (l, h) = (host_number(&a.lo, &mut guards), host_number(&a.hi, &mut guards));
            writeln!(o, "const i64 n{d} = {h} - {l};").unwrap();
        }
        writeln!(o, "const i64 n0 = hi{n} - lo{n};").unwrap();
        let sizes: Vec<String> = (0..3).map(|d| if d < k.axes.len() { format!("n{d}") } else { "1".into() }).collect();
        guards.extend(p.plan.apart.iter().map(|p| test(p)));
        guards.dedup();
        let apart = if guards.is_empty() { "true".into() } else { guards.join("\n && ") };
        writeln!(o, "const bool apart = {apart};").unwrap();
        let mut fast: Vec<String> = k.words.iter().enumerate().filter(|(_, w)| w.t == crate::gpu::kir::INT).map(|(i, _)| format!("w{i} == (i32)w{i}")).collect();
        fast.extend(p.plan.conds.iter().map(|p| test(p)));
        let total = HEAD + k.bufs.len() + k.words.iter().map(|w| if w.t.size() == 8 { 2 } else { 1 }).sum::<usize>();
        writeln!(o, "const bool fast{n} = {};", if fast.is_empty() { "true".into() } else { fast.join("\n && ") }).unwrap();
        let some: Vec<String> = (1..k.axes.len()).map(|d| format!("n{d} > 0")).collect();
        let long: Vec<String> = (0..k.axes.len()).map(|d| format!("n{d} < 0x7FFFFFF0")).collect();
        let mut long = long;
        if k.axes.len() > 1 {
            // the iterations of one row are counted with 32 bits
            long.push(format!("(__int128){} < 0x7FFF0000", (1..k.axes.len()).map(|d| format!("n{d}")).collect::<Vec<_>>().join(" * ")));
        }
        // what the choice between card and processor needs
        let bytes: Vec<String> = k.bufs.iter().enumerate().map(|(i, b)| if b.array { format!("m{i}->bytes") } else { format!("len{i} * {}", b.size) }).collect();
        let lists: Vec<String> = k.bufs.iter().zip(&bytes).filter(|(b, _)| !b.array).map(|(_, s)| s.clone()).collect();
        let mut away: Vec<String> = k.bufs.iter().enumerate().filter(|(_, b)| b.array).map(|(i, _)| format!("cyg_away(m{i}, {})", p.plan.writes[i])).collect();
        if self.f.card {
            away.push("card_.n > 0".into());
        }
        let or = |v: Vec<String>, sep: &str, none: &str| if v.is_empty() { none.to_string() } else { v.join(sep) };
        writeln!(o, "i64 big = 0; {}", bytes.iter().map(|b| format!("if ({b} > big) big = {b};")).collect::<Vec<_>>().join(" ")).unwrap();
        writeln!(o, "if (apart && {} && cyg_ready(&cyg_{number}, {}, big, {}, {})) {{\nu32 w[{total}]; CygCall c;", long.join(" && "), sizes.join(" * "), or(lists, " + ", "0"), or(away, " || ", "false")).unwrap();
        if !some.is_empty() {
            writeln!(o, "if (!({})) there{n} = true; else", some.join(" && ")).unwrap();
        }
        let lists = if self.f.card { "&card_" } else { "NULL" };
        writeln!(o, "if (cyg_begin(&c, &cyg_{number}, fast{n}, n{}, {lists}, w)) {{", k.axes.len() - 1).unwrap();
        let mut at = HEAD + k.bufs.len();
        for (i, w) in k.words.iter().enumerate() {
            let size = w.t.size();
            if size >= 4 {
                writeln!(o, "memcpy(&w[{at}], &w{i}, {size});").unwrap();
            } else {
                writeln!(o, "w[{at}] = (u32)(i32)w{i};").unwrap();
            }
            at += if size == 8 { 2 } else { 1 };
        }
        for (i, b) in k.bufs.iter().enumerate() {
            if b.array {
                writeln!(o, "cyg_array(&c, {i}, m{i}, {});", sizes.join(" * ")).unwrap();
            } else {
                let ct = self.cty(b.elem);
                writeln!(o, "_Static_assert(sizeof({ct}) == {}, \"layout\"); cyg_borrow(&c, {i}, m{i}, {}, {});", b.size, b.size, sizes.join(" * ")).unwrap();
            }
        }
        if let Some(x) = &p.steps {
            // several of its rounds may run together when both arrays have the size of the loop
            let number = |s: &crate::gpu::steps::Size| match s {
                crate::gpu::steps::Size::Word(w) => format!("(i64)w{w}"),
                crate::gpu::steps::Size::Num(v) => format!("{v}LL"),
            };
            let size = |a: usize| x.same.iter().find(|s| s.1 == a).map_or("0".into(), |s| number(&s.0));
            let same: Vec<String> = x.same.iter().map(|(s, a)| format!("{} == c.{}", number(s), ["rows", "cols"][*a])).collect();
            writeln!(o, "c.rows = {}; c.cols = {}; c.steps = {}n0 == c.rows && {};", size(0), size(1), if x.own { String::new() } else { format!("fast{n} && ") }, same.join(" && ")).unwrap();
        }
        if let Some(x) = &p.own {
            // many of its starts may be one when its own loops are short
            writeln!(o, "c.own = fast{n} && {} <= {};", rounds(x), x.short).unwrap();
        }
        writeln!(o, "cyg_run(&c, {});", sizes.join(", ")).unwrap();
        for (j, s) in k.sums.iter().enumerate() {
            self.fold(o, j, s, &loc);
        }
        writeln!(o, "there{n} = true; }} }}\nif (!there{n}) {{").unwrap();
        for (i, b) in k.bufs.iter().enumerate() {
            if b.array {
                writeln!(o, "cyg_host(m{i}, {});", p.plan.writes[i]).unwrap();
            }
        }
        if self.f.card {
            o.push_str("cyg_flush(&card_);\n");
        }
        self.calm = true;
        let serial = if k.opt.races || !p.plan.atomic.is_empty() { "true".to_string() } else { "!apart".into() };
        let way = |serial: &str| Some(Way { lo: format!("lo{n}"), hi: format!("hi{n}"), serial: serial.into() });
        let sure = sure_places(p);
        if !sure.is_empty() {
            // what has been proven for the card helps the processor as well: these elements need no test
            writeln!(o, "if (fast{n}) {{").unwrap();
            self.sure = sure;
            self.par_for(o, s, way(&serial));
            self.sure.clear();
            self.direct.clear();
            o.push_str("} else\n");
        }
        self.par_for(o, s, way(&serial));
        self.calm = false;
        o.push_str("} } }\n");
    }

    /// In front of a loop on the processor: memory and sizes of the arrays that it uses
    pub fn array_parts(&mut self, l: LocalId) -> String {
        let t = self.f.locals[l as usize].ty;
        let ndarray = matches!(self.k(t), TyK::Adt(d, _) if self.c.class_def(d).name == "ndarray" && {
            let m = &self.c.modules[self.c.classes[d as usize].module];
            m.is_std && m.name == "gpu"
        });
        if self.sure.is_empty() || !ndarray {
            return String::new();
        }
        let TyK::Adt(_, a) = self.k(t) else { return String::new() };
        let ct = self.cty(a[0]);
        let e = te(TX::Local(l), t, Span::default());
        let m = self.class_field(t, "_m");
        let cell = self.field_of(t, m, &format!("v{l}"));
        let mut out = format!("  {ct}* restrict d{l} = ({ct}*)((CygMem*){cell})->list.data;\n");
        for (d, x) in crate::gpu::array_sizes(self.c, &e).iter().enumerate().skip(1) {
            let x = self.ex(x);
            writeln!(out, "  const i64 s{l}_{d} = {x};").unwrap();
        }
        self.direct.insert(l);
        out
    }
    fn class_field(&mut self, t: Ty, name: &str) -> u32 {
        let ci = self.c.class_inst(t).expect("checked class");
        self.c.class_insts[ci].fields.iter().position(|f| f.name == name).expect("a field of an array") as u32
    }
    /// An element of an array that needs no test
    pub fn card_index(&mut self, e: &TE, i: &TE) -> Option<String> {
        if !self.sure.contains(&e.sp) {
            return None;
        }
        let TX::Op("gpu.look" | "gpu.touch", v) = &i.k else { return None };
        let TX::Call(_, a) = &v[1].k else { return None };
        let TX::Local(l) = a[0].k else { return None };
        if !self.direct.contains(&l) {
            return None;
        }
        let at = match &a[1].k {
            TX::Tuple(k) => {
                let mut s = String::new();
                for (d, x) in k.iter().enumerate() {
                    let x = self.ex(x);
                    s = if d == 0 { format!("({x})") } else { format!("({s} * s{l}_{d} + ({x}))") };
                }
                s
            }
            _ if self.c.t.is_int(a[1].ty) => self.ex(&a[1]),
            _ => return None,
        };
        Some(format!("d{l}[{at}]"))
    }

    /// Adds the results of all groups to the variable.
    fn fold(&mut self, o: &mut String, j: usize, s: &crate::gpu::kir::Sum, loc: &str) {
        let t = self.f.locals[s.local as usize].ty;
        let (v, ct) = (self.var(s.local), self.cty(t));
        let each = "for (i64 g_ = 0; g_ < c.groups; g_++)";
        let (first, next) = match (s.t, s.op) {
            (KT::Bool, op) => {
                let o1 = match op { BinOp::And => "&=", BinOp::Or => "|=", _ => "^=" };
                (format!("bool s_ = {};", op == BinOp::And), format!("s_ {o1} (cyg_int(&c, g_, {j}) & 1) != 0;"))
            }
            (KT::F32 | KT::F64, op) => {
                let get = if s.t == KT::F32 { "cyg_f32" } else { "cyg_f64" };
                match op {
                    BinOp::Add => ("f64 s_ = 0;".into(), format!("s_ += (f64){get}(&c, g_, {j});")),
                    BinOp::Mul => ("f64 s_ = 1;".into(), format!("s_ *= (f64){get}(&c, g_, {j});")),
                    BinOp::Min => ("f64 s_ = INFINITY;".into(), format!("{{ const f64 x_ = {get}(&c, g_, {j}); if (x_ < s_) s_ = x_; }}")),
                    _ => ("f64 s_ = -INFINITY;".into(), format!("{{ const f64 x_ = {get}(&c, g_, {j}); if (x_ > s_) s_ = x_; }}")),
                }
            }
            (KT::Int(k), op) => {
                let u = if k == IntK::U64 { "u64" } else { "i64" };
                let get = format!("({u})cyg_int(&c, g_, {j})");
                let (first, step) = match op {
                    BinOp::Add => ("0", format!("if (__builtin_add_overflow(s_, {get}, &s_)) cy_fail_overflow({loc});")),
                    BinOp::Mul => ("1", format!("if (__builtin_mul_overflow(s_, {get}, &s_)) cy_fail_overflow({loc});")),
                    BinOp::Min => (if k == IntK::U64 { "UINT64_MAX" } else { "INT64_MAX" }, format!("{{ const {u} x_ = {get}; if (x_ < s_) s_ = x_; }}")),
                    BinOp::Max => (if k == IntK::U64 { "0" } else { "INT64_MIN" }, format!("{{ const {u} x_ = {get}; if (x_ > s_) s_ = x_; }}")),
                    BinOp::And => ("-1", format!("s_ &= {get};")),
                    BinOp::Or => ("0", format!("s_ |= {get};")),
                    _ => ("0", format!("s_ ^= {get};")),
                };
                (format!("{u} s_ = {first};"), step)
            }
        };
        let new = match (s.t, s.op) {
            (KT::Int(k), BinOp::Add | BinOp::Mul) => {
                let f = if s.op == BinOp::Add { "add" } else { "mul" };
                let _ = k;
                format!("({{ {ct} r_; if (__builtin_{f}_overflow({v}, s_, &r_)) cy_fail_overflow({loc}); r_; }})")
            }
            (KT::F32, BinOp::Add) => format!("(f32)((f64){v} + s_)"),
            (KT::F32, BinOp::Mul) => format!("(f32)((f64){v} * s_)"),
            _ => self.bin_text(s.op, t, &v, t, None, &format!("({ct})s_"), t, None, Span::default()),
        };
        writeln!(o, "{{ {first} {each} {next} {v} = {new}; }}").unwrap();
    }

    /// The tables of a loop: texts of the shaders, places of mistakes
    fn card_program(&mut self, number: u32) {
        let p: *const Program = &self.c.kernels[number as usize];
        // SAFETY: as above
        let p = unsafe { &*p };
        let k = &p.k;
        let mut tables = String::new();
        for (v, sites) in [&p.fast.sites, &p.careful.sites, &p.ptx_sites[0], &p.ptx_sites[1]].into_iter().chain(p.blocks.iter().map(|b| &b.sites)).enumerate() {
            let mut rows = vec![];
            for (f, sp) in sites {
                let loc = self.loc(*sp);
                let simple = |kind: &str, text: &str| format!("{{ {kind}, {loc}, {}, 0, 0 }}", c_str(text));
                rows.push(match f {
                    Fault::Index => simple("CYG_INDEX", "list index out of range"),
                    Fault::Store => simple("CYG_INDEX", "list assignment index out of range"),
                    Fault::ZeroDivision(s) => simple("CY_E_ZERODIV", s),
                    Fault::Overflow => simple("CY_E_OVERFLOW", "integer overflow"),
                    Fault::Convert => simple("CY_E_OVERFLOW", "this float has no whole number of 32 bits (the limit for int(x) on the graphics card)"),
                    Fault::NoValue => simple("CY_E_NONE", "value is None"),
                    Fault::Shift => simple("CY_E_VALUE", "shift count out of range"),
                    Fault::Domain(t) => simple("CY_E_VALUE", t),
                    Fault::Unassigned(n) => simple("CY_E_UNBOUND", &format!("cannot access local variable '{n}' where it is not associated with a value")),
                    Fault::Rounds => simple("CY_E_RUNTIME", "an iteration did not come to an end on the graphics card: one second and 134217728 rounds of its loops are the most"),
                    Fault::Raise(t, text) => {
                        let (tid, ct) = (self.tid(*t), self.tname(*t));
                        format!("{{ CYG_RAISE, {loc}, {}, {tid}, sizeof({ct}) }}", c_str(text))
                    }
                });
            }
            if rows.is_empty() {
                rows.push("{ 0, 0, 0, 0, 0 }".into());
            }
            writeln!(tables, "static const CygSite cyg_sites_{number}_{v}[] = {{\n{}\n}};", rows.join(",\n")).unwrap();
            let Some(sh) = (match v { 0 => Some(&p.fast), 1 => Some(&p.careful), _ => p.blocks.get(v.wrapping_sub(4)) }) else { continue };
            // C compilers accept long texts in pieces
            let lines: Vec<String> = sh.text.lines().map(|l| c_str(&format!("{l}\n"))).collect();
            writeln!(tables, "static const char cyg_text_{number}_{v}[] =\n{};", lines.join("\n")).unwrap();
        }
        let shown: Vec<String> = p.ptx.iter().enumerate().map(|(i, t)| {
            let lines: Vec<String> = t.lines().map(|l| c_str(&format!("{}\n", l.trim_start()))).collect();
            writeln!(tables, "static const char cyg_ptx_{number}_{i}[] =\n{};", lines.join("\n")).unwrap();
            format!("cyg_ptx_{number}_{i}")
        }).collect();
        let steps = match &p.steps {
            Some(x) => {
                let mut rows = vec![];
                for (i, t) in x.texts.iter().enumerate() {
                    let lines: Vec<String> = t.ptx.lines().map(|l| c_str(&format!("{}\n", l.trim_start()))).collect();
                    writeln!(tables, "static const char cyg_steps_{number}_{i}[] =\n{};", lines.join("\n")).unwrap();
                    rows.push(format!("{{ cyg_steps_{number}_{i}, {}, {}, {}, {}, {}, 0 }}", t.rounds, t.cols, t.rows, t.threads, t.edge));
                }
                writeln!(tables, "static CygSteps cyg_steps_{number} = {{ .from = {}, .to = {}, .top = {}, .makes = {}, .texts = {}, .text = {{ {} }} }};", x.from, x.to, x.top, x.makes, rows.len(), rows.join(", ")).unwrap();
                format!("&cyg_steps_{number}")
            }
            None => "NULL".into(),
        };
        let own = match &p.own {
            Some(x) => {
                for (i, t) in x.texts.iter().chain(&x.varied).enumerate() {
                    let lines: Vec<String> = t.lines().map(|l| c_str(&format!("{}\n", l.trim_start()))).collect();
                    writeln!(tables, "static const char cyg_own_{number}_{i}[] =\n{};", lines.join("\n")).unwrap();
                }
                let n = x.texts.len();
                let names: Vec<String> = (0..4).map(|i| if i >= 2 && x.varied.is_empty() { "NULL".into() } else { format!("cyg_own_{number}_{}", i / 2 * n + (i % 2).min(n - 1)) }).collect();
                let (at, wide) = (x.columns.iter().map(|c| c.0.to_string()).collect::<Vec<_>>(), x.columns.iter().enumerate().fold(0, |n, (i, c)| n | (c.1 as u32) << i));
                writeln!(tables, "static CygOwn cyg_own_{number} = {{ .text = {{ {} }}, .lists = {}, .writes = {}u, .bytes = {}, .columns = {}, .wide = {wide}, .column = {{ {} }} }};", names.join(", "), k.bufs.len(), x.writes, x.bytes, at.len(), if at.is_empty() { "0".into() } else { at.join(", ") }).unwrap();
                format!("&cyg_own_{number}")
            }
            None => "NULL".into(),
        };
        let long: Vec<bool> = (0..k.bufs.len()).map(|b| p.fast.views.contains(&b)).collect();
        let flags: Vec<String> = (0..k.bufs.len()).map(|b| {
            let f = p.plan.reads[b] as u8 | (p.plan.writes[b] as u8) << 1 | (p.plan.covers[b] as u8) << 2 | (long[b] as u8) << 3;
            f.to_string()
        }).collect();
        let needs = |s: &crate::gpu::Shader| s.needs.long as u8 | (s.needs.double as u8) << 1 | (s.needs.long_atomic as u8) << 2;
        let words = k.words.iter().map(|w| if w.t.size() == 8 { 2 } else { 1 }).sum::<usize>();
        writeln!(tables, "static const u8 cyg_flags_{number}[] = {{ {} }};", if flags.is_empty() { "0".into() } else { flags.join(", ") }).unwrap();
        writeln!(tables, "static u32 cyg_peak_{number}[{}];", (k.bufs.len() + words).max(1)).unwrap();
        let mut heavy = false;
        crate::gpu::kir::walk(&k.body, &mut |s| heavy |= matches!(s, crate::gpu::kir::KS::While(..) | crate::gpu::kir::KS::For { .. }), &mut |_| {});
        let loc = self.loc(k.sp);
        writeln!(
            tables, "static CygProgram cyg_{number} = {{ .name = {}, .loc = {loc}, .text = {{ cyg_text_{number}_0, cyg_text_{number}_1 }}, .ptx = {{ {} }}, .ways = {}, .sites = {{ cyg_sites_{number}_0, cyg_sites_{number}_1, cyg_sites_{number}_2, cyg_sites_{number}_3{} }},{} .needs = {{ {}, {} }}, .gathers = {},\n  .bufs = {}, .views = {}, .axes = {}, .sums = {}, .flat = {}, .watch = {}, .heavy = {}, .words = {words}, .effort = {}, .flags = cyg_flags_{number}, .peak = cyg_peak_{number}, .steps = {steps}, .own = {own} }};",
            c_str(&k.name), shown.join(", "), p.ways, if p.blocks.is_empty() { String::new() } else { format!(", cyg_sites_{number}_4, cyg_sites_{number}_5") },
            if let [a, b] = &p.blocks[..] { format!(" .block = {{ cyg_text_{number}_4, cyg_text_{number}_5 }}, .room = {{ {}, {} }}, .asks = {{ {}, {} }},", a.room, b.room, needs(a), needs(b)) } else { String::new() }, needs(&p.fast), needs(&p.careful), p.fast.collects as u8, k.bufs.len(), long.iter().filter(|x| **x).count(), k.axes.len().max(1), k.sums.len(), p.fast.flat as u8, p.careful.text.contains("over(") as u8, heavy as u8, crate::gpu::effort(&k.body)
        ).unwrap();
        debug_assert!(k.stage == Stage::Loop);
        self.cards.push_str(&tables);
    }

    // ---------------------------------------------------------------- lists between the loops

    /// Can a value of this type lead to a list?
    fn may_lead(&self, t: Ty) -> bool {
        fn go(g: &Gen, t: Ty, seen: &mut HashSet<Ty>) -> bool {
            let t = g.c.t.sh(t);
            if !seen.insert(t) {
                return false;
            }
            match g.c.t.k(t) {
                TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::Iter(_) | TyK::Fn(..) | TyK::Item(_) | TyK::Task(_) | TyK::Chan(_) | TyK::Py => true,
                TyK::Adt(..) => match g.c.class_map.get(&t) {
                    Some(i) => {
                        let x = &g.c.class_insts[*i];
                        x.fields.iter().map(|f| f.ty).chain(x.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1))).any(|f| go(g, f, seen))
                    }
                    None => true,
                },
                _ => g.c.t.children(t).into_iter().any(|c| go(g, c, seen)),
            }
        }
        go(self, t, &mut HashSet::new())
    }
    /// Could evaluating this look at elements of a list that the card has changed?
    fn looks(&self, e: &TE) -> bool {
        let own = match &e.k {
            // while this thread waits the others may look at it
            _ if self.waits(e) => true,
            TX::Call(i, _) if self.other_code && self.call_changes(*i).unknown => true,
            TX::Index(b, _) | TX::Slice(b, _) => match &b.k {
                TX::Call(i, _) if self.is_card_method(*i) => false,
                _ => self.c.t.sh(b.ty) != STR,
            },
            TX::Call(i, a) => {
                let m = &self.c.modules[self.c.insts[*i as usize].module];
                !(m.is_std && a.iter().all(|x| !self.may_lead(x.ty)))
            }
            TX::New(Some(_), ..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallFn(..) | TX::Spawn(_) => true,
            TX::CallExtern(_, a) => a.iter().any(|x| self.may_lead(x.ty)),
            TX::Op("len" | "gpu.flush", _) => false,
            TX::Op("repeat" | "list.zeroed", v) => !matches!(&v[0].k, TX::List(_) | TX::Int(_) | TX::Local(_)) && self.may_lead(v[0].ty),
            TX::Op(_, a) => a.iter().any(|x| self.may_lead(x.ty)),
            TX::Cmp(_, a, _) => self.may_lead(a.ty),
            TX::FStr(p) => p.iter().any(|x| matches!(x, FP::Val(v, ..) if self.may_lead(v.ty))),
            _ => false,
        };
        let hit = std::cell::Cell::new(own);
        if !own {
            stmts::walk_expr(e, &mut |x| hit.set(hit.get() || self.looks(x)), &mut |b| hit.set(hit.get() || b.iter().any(|s| self.looks_in(s, true))));
        }
        hit.get()
    }
    fn is_card_method(&self, i: InstId) -> bool {
        let x = &self.c.insts[i as usize];
        let m = &self.c.modules[x.module];
        m.is_std && m.name == "gpu"
    }
    /// The same for a statement; `deep`: also for the statements inside of it
    pub fn looks_in(&self, s: &TS, deep: bool) -> bool {
        if matches!(s.k, SX::ParFor { gpu: Some(_), .. }) {
            return false; // it takes care of its lists itself
        }
        let hit = std::cell::Cell::new(matches!(&s.k, SX::For(src, ..) if src.iter().any(|x| matches!(x.kind, Src::List | Src::RevList) && !matches!(x.e[0].k, TX::List(_)) || x.kind == Src::Chan && self.other_code)));
        stmts::walk(s, &mut |e| hit.set(hit.get() || self.looks(e)), &mut |b| if deep {
            hit.set(hit.get() || b.iter().any(|s| self.looks_in(s, true)));
        });
        hit.get()
    }
}

/// The places in the program that use elements of arrays, and of which every index has been proven to be inside
fn sure_places(p: &Program) -> HashSet<Span> {
    let (mut good, mut bad) = (HashSet::new(), HashSet::new());
    let mut note = |b: usize, x: &std::rc::Rc<crate::gpu::kir::Place>| if p.k.bufs[b].array {
        let free = p.plan.free.get(&(std::rc::Rc::as_ptr(x) as usize)).is_some_and(|v| v.iter().all(|f| *f));
        if free { good.insert(x.sp) } else { bad.insert(x.sp) };
    };
    let mut found: Vec<(usize, std::rc::Rc<crate::gpu::kir::Place>)> = vec![];
    let reads = std::cell::RefCell::new(vec![]);
    crate::gpu::kir::walk(&p.k.body, &mut |s| {
        use crate::gpu::kir::KS;
        if let KS::Store(b, x, ..) | KS::Aug(b, x, ..) | KS::Fetch(_, b, x, ..) = s {
            found.push((*b, x.clone()));
        }
    }, &mut |e| if let KX::Load(b, x, _) = &e.k {
        reads.borrow_mut().push((*b, x.clone()));
    });
    found.extend(reads.into_inner());
    found.iter().for_each(|(b, x)| note(*b, x));
    good.difference(&bad).copied().collect()
}

/// A whole number that the processor calculates before the loop, in C. Divisors that must not be zero go into `guards`.
fn host_number(e: &E, guards: &mut Vec<String>) -> String {
    match &e.k {
        KX::Int(v) => if *v < 0 { format!("({v}LL)") } else { format!("{v}LL") },
        KX::Word(w) => format!("(i64)w{w}"),
        KX::Len(b) => format!("len{b}"),
        KX::Num(x) => host_number(x, guards),
        KX::Bin(op, a, b) => {
            let (x, y) = (host_number(a, guards), host_number(b, guards));
            match op {
                BinOp::FloorDiv => {
                    guards.push(format!("{y} != 0"));
                    format!("(i64)({y} ? __extension__ ({{ const i64 q_ = {x} / {y}; q_ - ({x} % {y} != 0 && (({x}) ^ ({y})) < 0); }}) : 0)")
                }
                _ => format!("(i64)((u64)({x}) {} (u64)({y}))", op.symbol()),
            }
        }
        KX::Fun(f, v) => {
            let (x, y) = (host_number(&v[0], guards), host_number(&v[1], guards));
            format!("({x} {} {y} ? {x} : {y})", if *f == "min" { "<" } else { ">" })
        }
        _ => unreachable!("only numbers from outside of the loop"),
    }
}
/// A sum of products with 128 bits
fn sum_text(p: &Poly) -> String {
    let name = |s: &Sym| match s {
        Sym::Word(w) => format!("(__int128)w{w}"),
        Sym::Len(b) => format!("(__int128)len{b}"),
        Sym::Quot(a, b) => format!("cyg_quot({}, {})", sum_text(a), sum_text(b)),
        _ => unreachable!("a number that the loop changes"),
    };
    let one = |(m, c): (&Vec<Sym>, &i128)| {
        let mut v: Vec<String> = m.iter().map(name).collect();
        if *c != 1 || v.is_empty() {
            v.push(format!("{c}LL"));
        }
        v.join(" * ")
    };
    if p.0.is_empty() { "0".into() } else { format!("({})", p.0.iter().map(one).collect::<Vec<_>>().join(" + ")) }
}
fn test(p: &Proof) -> String {
    let all = |v: &Vec<Poly>| {
        let mut v = v.clone();
        // the simple ones first: they protect the others
        v.sort_by_key(|p| p.0.len());
        format!("({})", v.iter().map(|x| format!("{} >= 0", sum_text(x))).collect::<Vec<_>>().join(" && "))
    };
    format!("({})", p.iter().map(all).collect::<Vec<_>>().join("\n || "))
}
/// How many rounds the loops of an iteration make together, in C
fn rounds(x: &crate::gpu::own::Own) -> String {
    use crate::gpu::own::Rounds;
    let mut none = vec![];
    let mut one = |r: &Rounds| match r {
        Rounds::Most(n) => format!("{n}.0"),
        Rounds::Between(a, b) => { let (a, b) = (host_number(a, &mut none), host_number(b, &mut none)); format!("({b} > {a} ? (f64)({b}) - (f64)({a}) : 0.0)") }
    };
    let paths: Vec<String> = x.loops.iter().map(|v| v.iter().map(&mut one).collect::<Vec<_>>().join(" * ")).collect();
    if paths.is_empty() { "0.0".into() } else { format!("({})", paths.join(" + ")) }
}
