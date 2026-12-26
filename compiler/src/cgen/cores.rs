//! Code for the loops that run on all cores by themselves (effects/cores.rs finds them, runtime/cores.h explains the protocol).
//!
//! Such a loop is emitted twice. `part12()` is a function of its own that does the free part of some rounds, on any thread. The ordinary loop stays what it is, but
//! runs in windows: a few rounds, then a question behind the loop, more rounds, and so on. That way nothing is added to the loop itself. The question is
//! whether sharing the rounds that are left pays, now that the time of the first ones is known; loops with short rounds are asked about in front of the first one.
//! After the rounds have been shared out, the ordinary loop goes on with those that are left: none, the last one, or all from the first one on that failed.
use super::exprs::te;
use super::stmts::Counter;
use super::*;
use crate::ast::BinOp;
use crate::effects::cores::*;
use crate::effects::order::Var;
use std::rc::Rc;

/// The loop whose sources are being emitted
#[derive(Clone)]
pub struct Hook {
    first: *const LoopSrc,
    count: usize,
    id: String,
    mode: Mode,
    /// Rounds may take long: look whether they are still needed.
    slow: bool,
}
#[derive(Clone, Copy, PartialEq)]
enum Mode {
    /// Inside of part12(): only some of the rounds
    Part,
    /// The ordinary loop: the rounds from f12 on, and up to e12 when it runs in windows
    Window,
    Rest,
}

/// What `part12()` and the code that shares its rounds out have in common
#[derive(Default)]
struct Shape {
    /// Number of the C function part12() and its structures PC12, PD12 and PS12 within the program. Only their names have it: the code of a function must not
    /// change when another function gets one more loop, because then its file would have to be compiled again.
    part: u32,
    /// Fields of the context and code that fills them
    ctx: String,
    fill: String,
    /// Fields for the results of a part, and for those of each round
    head: String,
    each: String,
    /// Offsets of parcels in the results of a round
    refs: Vec<String>,
    /// Sums that need the largest and smallest value on the way
    tracked: Vec<bool>,
    most: u64,
    keep: bool,
    slots: u32,
    /// Where the copies are that several ordered statements share
    shared: HashMap<Var, String>,
}
/// Goes through the results of a round in the order in which they were added to it
#[derive(Default)]
struct Slots {
    n: u32,
    shared: HashMap<Var, String>,
}
impl Slots {
    fn next(&mut self) -> String {
        self.n += 1;
        format!("r_->x{}", self.n - 1)
    }
}

/// Weight of all rounds together below which nobody shares a loop
pub const TOO_SHORT: i128 = 5000;
/// Has the copy of a variable been made in this round, or been taken?
fn flags(p: &Plan) -> String {
    (0..p.shared.len()).map(|k| format!("bool got{k}_ = false;\n")).collect()
}
/// The statements of the free part
fn free_of<'t>(v: &[Step], out: &mut Vec<&'t [TS]>) {
    for x in v {
        match x {
            // SAFETY: the pointers refer into the body of the function that is being emitted
            Step::Free(s) => out.push(std::slice::from_ref(unsafe { &**s })),
            Step::If { yes, no, .. } => {
                free_of(yes, out);
                free_of(no, out);
            }
            _ => {}
        }
    }
}
/// Variables that the free part hands over
pub fn handed_over(v: &[Step], f: &mut dyn FnMut(Var)) {
    for x in v {
        match x {
            Step::Ordered { vars, .. } => vars.iter().for_each(|v| f(v.0)),
            Step::If { yes, no, .. } => {
                handed_over(yes, f);
                handed_over(no, f);
            }
            _ => {}
        }
    }
}
fn parts_of(v: &[Step], out: &mut HashSet<*const TE>) {
    for x in v {
        match x {
            Step::Ordered { parts, .. } => out.extend(parts.iter().map(|p| p.0)),
            Step::If { yes, no, .. } => {
                parts_of(yes, out);
                parts_of(no, out);
            }
            _ => {}
        }
    }
}

impl Gen<'_> {
    /// Finds the loops for all cores, when all passes that rewrite the program are done. Returns whether they copy objects from one thread to another:
    /// then these are stored in another way, and what is known about lists has to be found out anew.
    pub fn find_cores(&mut self) -> bool {
        if !self.opt.cores {
            return false;
        }
        // the text of a type would show how it was stored before
        assert!(self.defs.is_empty(), "types are written after the last pass");
        let (known, notes) = (self.reached(), self.quiet.clone());
        let found = crate::effects::cores::find(self.c, self.opt.test, &known, &notes);
        for l in &found.lines {
            self.explained.push((l.sp, format!("{}{}", if l.all { "" } else { "one core: " }, l.text)));
        }
        if self.opt.trace {
            return false; // call stacks show one round after the other
        }
        self.cores = found.plans.into_iter().map(|(k, p)| (k, Rc::new(p))).collect();
        self.cores.values().for_each(|p| parts_of(&p.steps, &mut self.handed));
        // texts and numbers are stored in one way only
        self.carried = found.moved.into_iter().filter(|t| matches!(self.c.t.k(*t), TyK::Adt(..) | TyK::List(_) | TyK::Dict(..) | TyK::Set(_))).map(|t| self.c.t.sh(t)).collect();
        for t in self.carried.clone() {
            let t = self.c.t.resolve(t);
            self.carried.insert(self.c.t.sh(t));
        }
        if self.carried.is_empty() {
            return false;
        }
        self.reprs.clear();
        self.bares.clear();
        true
    }
    /// Has another core worked out the value of `e`? Then its parts must not be looked at.
    pub fn is_ready(&self, e: &TE) -> bool { !self.f.ready.is_empty() && self.f.ready.contains_key(&(e as *const TE)) }
    /// The variable of a list that is never made, because its texts go into a buffer
    fn joined(&self, g: &Grow) -> Option<LocalId> {
        match g.list.k {
            TX::Local(l) if self.is_joined(l) => Some(l),
            _ => None,
        }
    }
    /// Do its elements go to their places in the final list at once?
    fn direct(&self, g: &Grow) -> bool {
        g.one && g.carry == Carry::Plain && self.joined(g).is_none()
    }
    /// Do copies of objects travel between threads?
    pub fn packs(&self) -> bool {
        self.c.uses_threads || !self.carried.is_empty()
    }
    /// Is this a loop that only does some of its rounds at a time?
    pub fn some_rounds(&self, s: &LoopSrc) -> bool {
        self.f.hooks.iter().any(|h| h.first == s as *const LoopSrc)
    }
    /// The mark of such a loop, while a piece of it is written that has its own limits, see masks.rs
    pub fn take_hook(&mut self, s: &LoopSrc) -> Option<(usize, Hook)> {
        let at = self.f.hooks.iter().position(|h| h.first == s as *const LoopSrc)?;
        Some((at, self.f.hooks.remove(at)))
    }
    /// After a sum has got a new value
    pub fn track(&mut self, o: &mut String, p: &TE) {
        let n = match &p.k {
            _ if self.f.tracked.is_empty() => return,
            TX::Local(l) => format!("v{l}"),
            TX::Global { id, .. } => format!("g{id}"),
            _ => return,
        };
        if self.f.tracked.contains(&n) {
            writeln!(o, "if ({n} > hi_{n}) hi_{n} = {n}; if ({n} < lo_{n}) lo_{n} = {n};").unwrap();
        }
    }

    /// Emits a loop that can run on all cores; false when it is another one.
    pub fn shared_loop(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], e: &[TS]) -> bool {
        let key = srcs.as_ptr();
        if self.f.crew || self.f.alone || self.f.gen || self.f.card || self.f.loose.is_some() || self.f.hooks.iter().any(|h| h.first == key) || self.f.laned.contains(&b.as_ptr()) {
            return false;
        }
        let Some(plan) = self.cores.get(&key).cloned() else { return false };
        // a matrix kernel is much faster than the loop, and uses all cores by itself
        if e.is_empty() && self.has_kernel(srcs, b) {
            return false;
        }
        if self.most_rounds(srcs).is_some_and(|n| n < 2 || n.saturating_mul(plan.weight as i128) < TOO_SHORT) {
            self.alone_because(plan.sp, "it is too short");
            return false;
        }
        // Of what the sources say Python asks once. Here it is asked for again and again: it must neither do anything nor change during the loop.
        let settled = self.settled(srcs, b);
        // the address of a list that only this function knows must not get into another variable
        if srcs.iter().flat_map(|s| &s.e).any(|x| self.own_list(x).is_some() && !settled.contains(&(x as *const TE))) {
            self.alone_because(plan.sp, "it changes the list that it walks over");
            return false;
        }
        // names of variables: numbers alone would be those of other temporaries
        let id = &format!("c{}", self.id());
        let head = o.len();
        let mut own = srcs.to_vec();
        // a part of a list that is walked over without a copy, see steady.rs
        let view = |g: &Self, x: &TE| g.f.views.contains(&(x as *const TE));
        let again = |g: &Self, x: &TE| match &x.k {
            TX::Slice(b, p) if view(g, x) => std::iter::once(b).chain(p.iter().flatten()).all(|x| g.repeatable(x) && settled.contains(&(&**x as *const TE))),
            _ => g.repeatable(x) && settled.contains(&(x as *const TE)),
        };
        let simple = srcs.iter().all(|s| s.e.iter().all(|x| again(self, x)));
        let mut extra = vec![];
        if !simple {
            for (s, old) in own.iter_mut().zip(srcs) {
                for (k, x) in old.e.iter().enumerate() {
                    if s.kind == Src::Range && k == 2 {
                        continue;
                    }
                    if let (TX::Slice(b, p), true) = (&x.k, view(self, x)) {
                        let b = Box::new(self.evaluated(o, b, &mut extra));
                        let p = p.each_ref().map(|x| x.as_ref().map(|x| Box::new(self.evaluated(o, x, &mut extra))));
                        s.e[k] = te(TX::Slice(b, p), x.ty, x.sp);
                    } else {
                        s.e[k] = self.evaluated(o, x, &mut extra);
                    }
                }
            }
            // what was a view of a list is one of the variable that has the list now
            let same = own.iter().zip(srcs).flat_map(|(s, old)| s.e.iter().zip(&old.e)).filter(|x| view(self, x.1)).map(|x| x.0 as *const TE).collect::<Vec<_>>();
            self.f.views.extend(same);
        }
        let done = self.share_out(o, head, id, &plan, if simple { srcs } else { &own[..] }, b, e, &extra);
        // these expressions end here, and others may get their addresses
        for e in own.iter().flat_map(|s| &s.e) {
            self.f.views.remove(&(e as *const TE));
        }
        if !done {
            self.cores.remove(&key);
        }
        done
    }
    /// ... with sources that can be evaluated again. `head`: where the code of the loop begins in `o`
    #[allow(clippy::too_many_arguments)]
    fn share_out(&mut self, o: &mut String, head: usize, id: &str, plan: &Rc<Plan>, srcs: &[LoopSrc], b: &[TS], e: &[TS], extra: &[Var]) -> bool {
        self.pars += 1;
        let nr = self.pars;
        let mut shape = Shape { part: nr, ..Shape::default() };
        self.some_part(id, plan, srcs, b, extra, &mut shape);
        let front = plan.steady && plan.steps.is_empty();
        // where the counters start, and how many rounds there are
        let steps = self.starts(o, id, srcs);
        let share = self.share(id, plan, srcs, &steps, &shape, front);
        if let Some(sp) = self.f.missed.take() {
            assert!(std::env::var("CYPRA_CORES").as_deref() != Ok("check"), "{}:{}: a value that another core has worked out is not used", sp.line, sp.col);
            // the loop stays as it is; nobody calls the part that has been written
            o.truncate(head);
            self.alone_because(plan.sp, "a value in it cannot be handed over");
            return false;
        }
        let least = (60_000 / plan.weight.max(1)).clamp(16, 1 << 20);
        let flags = [(plan.fatal && plan.steps.is_empty(), "CY_LOOP_ENDS"), (plan.steady && !plan.stream, "CY_LOOP_HELP"), (plan.stream, "CY_LOOP_STREAM"), (plan.places.is_empty() || shape.keep, "CY_LOOP_STOPS")].iter().filter(|f| f.0).map(|f| f.1).collect::<Vec<_>>().join(" | ");
        let mut record = String::from("{\n");
        let refs = if shape.refs.is_empty() { "0".to_string() } else {
            writeln!(record, "static const u32 refs{id}[] = {{ {} }};", shape.refs.join(", ")).unwrap();
            format!("refs{id}")
        };
        let lists: Vec<&Grow> = plan.grows.iter().filter(|g| !self.direct(g)).collect();
        let copied = lists.iter().enumerate().fold(0u32, |a, (k, g)| a | ((g.carry == Carry::Copy && self.joined(g).is_none()) as u32) << k);
        writeln!(
            record,
            "static CyLoop loop{id} = {{ .run = part{nr}, .ctx = sizeof(PC{nr}), .head = sizeof(PD{nr}), .each = {}, .flags = {}, .grown = {}, .copied = {copied}, .refs = {refs}, .nrefs = {}, .most = {}, .least = {least} }};",
            if shape.each.is_empty() { "0".to_string() } else { format!("sizeof(PS{nr})") }, if flags.is_empty() { "0" } else { &flags }, lists.len(), shape.refs.len(), shape.most
        )
        .unwrap();
        o.insert_str(head, &record);
        let hold = self.f.holds.last().cloned();
        self.f.hooks.push(Hook { first: srcs.as_ptr(), count: srcs.len(), id: id.into(), mode: if front { Mode::Rest } else { Mode::Window }, slow: false });
        if front {
            let hold = hold.map(|h| format!(" && !{h}")).unwrap_or_default();
            writeln!(o, "i64 f{id} = 0;\nif (CY_UNLIKELY(n{id} >= __atomic_load_n(&loop{id}.least, __ATOMIC_RELAXED)){hold}) {share}").unwrap();
            self.for_stmt(o, srcs, b, e);
        } else {
            let ask = format!("__atomic_load_n(&loop{id}.ask, __ATOMIC_RELAXED)");
            let ask = hold.map(|h| format!("({h} ? INT64_MAX : {ask})")).unwrap_or(ask);
            writeln!(o, "CyWatch w{id} = {{0}}; i64 f{id} = 0, u{id} = {ask}, e{id};\nA{id}: e{id} = u{id} < n{id} ? u{id} : n{id};").unwrap();
            let more = format!(
                "f{id} = e{id};\nif (CY_UNLIKELY(f{id} < n{id})) {{\nconst i64 m{id} = cy_loop_ask(&loop{id}, &w{id}, n{id} - f{id});\nu{id} = m{id} > 0 ? f{id} + m{id} : INT64_MAX;\nif (!m{id}) {share}goto A{id};\n}}\n"
            );
            self.f.holds.push(format!("w{id}.hold"));
            if plan.leaves {
                // `break` skips the question like an else block. The loop may be written in two versions, the question only once.
                let done = TS { sp: plan.sp, k: SX::Expr(te(TX::Op("cores.done", vec![]), UNIT, plan.sp)) };
                writeln!(o, "bool q{id} = false;").unwrap();
                let old = std::mem::replace(&mut self.f.done, format!("q{id}"));
                self.for_stmt(o, srcs, b, &[done]);
                self.f.done = old;
                writeln!(o, "if (q{id}) {{\nq{id} = false;\n{more}").unwrap();
                self.block(o, e);
                o.push_str("}\n");
            } else {
                self.for_stmt(o, srcs, b, &[]);
                o.push_str(&more);
                self.block(o, e);
            }
            self.f.holds.pop();
        }
        self.f.hooks.pop();
        if plan.leaves {
            writeln!(o, "X{id}:;").unwrap();
        }
        o.push_str("}\n");
        true
    }

    /// No run of the loop has more rounds than this, as far as the compiler knows.
    fn most_rounds(&mut self, srcs: &[LoopSrc]) -> Option<i128> {
        srcs.iter().filter_map(|s| match (s.kind, &s.e[..]) {
            (Src::Range, [a, b, TE { k: TX::Int(by), .. }]) => {
                let of = |g: &Self, e: &TE| if let TX::Int(v) = e.k { Some((v, v)) } else { g.span_of(e).map(|x| (x.0 as i128, x.1 as i128)) };
                let (a, b) = (of(self, a)?, of(self, b)?);
                let way = if *by > 0 { b.1 - a.0 } else { a.1 - b.0 };
                Some((way.max(0) + by.abs() - 1) / by.abs())
            }
            (Src::List, [e]) => self.fixed_len(e).map(|n| n as i128),
            _ => None,
        }).min()
    }
    /// Corrects what `--explain` says: only the generated code showed that this loop stays on one core.
    fn alone_because(&mut self, at: Span, why: &str) {
        self.explained.iter_mut().filter(|x| x.0 == at).for_each(|x| x.1 = format!("one core: {why}"));
    }
    /// Puts the value of `x` into a new variable.
    fn evaluated(&mut self, o: &mut String, x: &TE, extra: &mut Vec<Var>) -> TE {
        // first the value: a loop in it may need new variables, too
        let (v, ct) = (self.ex(x), self.cty(x.ty));
        let l = self.f.locals.len() as LocalId;
        let (bits, nonneg) = if self.c.t.is_int(x.ty) { (self.bits(x), self.nonneg(x)) } else { (64, false) };
        self.f.locals.push(Local { name: String::new(), ty: x.ty, store: Store::Plain, sp: x.sp, bits, nonneg, writes: 1, flag: false });
        writeln!(o, "{ct} v{l} = {v};").unwrap();
        extra.push(Var::L(l));
        te(TX::Local(l), x.ty, x.sp)
    }

    /// n12: the number of rounds; s12_0 ...: the first values of the counters. Returns their steps.
    fn starts(&mut self, o: &mut String, id: &str, srcs: &[LoopSrc]) -> Vec<i64> {
        let (mut code, mut left, mut by, mut set) = (String::new(), vec![], vec![], String::new());
        for (k, s) in srcs.iter().enumerate() {
            let (mut conds, mut steps) = (vec![], vec![]);
            self.plain_source(&mut code, s, &mut conds, &mut String::new(), &mut steps);
            let (c, step) = counter(&steps[0]);
            left.extend(conds.first().map(|x| match x.split_once(if step > 0 { " < " } else { " > " }).expect("a loop that counts") {
                (a, b) if step == 1 => format!("({b} - {a})"),
                (a, b) => format!("bg_range_len({a}, {b}, {step}LL)"),
            }));
            write!(set, "s{id}_{k} = {c}; ").unwrap();
            by.push(step);
        }
        let names: String = (0..srcs.len()).map(|k| format!(", s{id}_{k}")).collect();
        let n = left.iter().skip(1).fold(left[0].clone(), |a, b| format!("({{ const i64 a_ = {a}, b_ = {b}; a_ < b_ ? a_ : b_; }})"));
        writeln!(o, "i64 n{id}{names};\n{{\n{code}n{id} = {n}; {set}\n}}").unwrap();
        by
    }

    /// Can it be evaluated again without an effect and at no cost?
    fn repeatable(&self, e: &TE) -> bool {
        match &e.k {
            TX::Int(_) | TX::Local(_) | TX::Global { .. } => true,
            TX::Num(x) | TX::Neg(x) | TX::Cast(x, _) | TX::Unwrap(x, false) | TX::Field(x, ..) | TX::TupleGet(x, _) => self.repeatable(x),
            TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::FloorDiv | BinOp::Mod | BinOp::Shl | BinOp::Shr, a, b) => self.c.t.is_int(e.ty) && self.repeatable(a) && self.repeatable(b),
            TX::Op("len", v) => self.repeatable(&v[0]),
            TX::List(v) => !v.is_empty() && v.iter().all(|x| self.is_constant(x)),
            _ => false,
        }
    }

    /// All sources of a loop. When the expression of one of them changes what an earlier one has given, as in `zip(d, learn(d))`, the sizes of the dictionaries are read behind all of them.
    pub fn sources(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &mut Vec<String>, pre: &mut String, steps: &mut Vec<String>) -> Vec<Option<Counter>> {
        let outer = std::mem::take(&mut self.f.sizes_read);
        let counters = srcs.iter().map(|s| self.source(o, s, conds, pre, steps)).collect();
        self.read_sizes(o, srcs, outer);
        counters
    }
    pub fn read_sizes(&mut self, o: &mut String, srcs: &[LoopSrc], outer: Vec<String>) {
        let sizes = std::mem::replace(&mut self.f.sizes_read, outer);
        if self.busy_sources(srcs) { sizes.iter().for_each(|x| o.push_str(x)); }
    }
    /// One source of a loop, with what a shared loop adds to it
    pub fn source(&mut self, o: &mut String, s: &LoopSrc, conds: &mut Vec<String>, pre: &mut String, steps: &mut Vec<String>) -> Option<Counter> {
        let known = conds.len();
        let mut all = self.plain_source(o, s, conds, pre, steps);
        let Some(h) = self.f.hooks.last() else { return all };
        let k = (s as *const LoopSrc as usize).wrapping_sub(h.first as usize) / std::mem::size_of::<LoopSrc>();
        if k >= h.count || (s as *const LoopSrc as usize) < h.first as usize {
            return all;
        }
        let (id, mode, slow) = (h.id.clone(), h.mode, h.slow);
        let (c, by) = counter(steps.last().expect("a source has a counter"));
        let (from, to) = match mode {
            Mode::Part => (format!("c->s{k} + p_->lo * {by}LL"), Some(format!("c->s{k} + p_->hi * {by}LL"))),
            Mode::Window => (format!("s{id}_{k} + f{id} * {by}LL"), Some(format!("s{id}_{k} + e{id} * {by}LL"))),
            Mode::Rest => (format!("s{id}_{k} + f{id} * {by}LL"), None),
        };
        // The C compiler knows the limits of the whole loop, often numbers, and leaves out tests because of that: it must not forget them. The lower one
        // helps only when it is repeated in the loop.
        let (less, more) = if by > 0 { ("<", ">") } else { (">", "<") };
        writeln!(o, "const i64 b{id}_{k} = {c}; {c} = {from};").unwrap();
        if let (Some(to), true) = (to, conds.len() > known) {
            let limit = conds.last().unwrap().split_once(&format!(" {less} ")).expect("a loop that counts").1.to_string();
            writeln!(o, "const i64 z{id}_{k} = {to};").unwrap();
            if by.abs() == 1 {
                writeln!(o, "if (z{id}_{k} {more} {limit}) __builtin_unreachable();").unwrap(); // larger steps may jump over the limit
            }
            *conds.last_mut().unwrap() = format!("{c} {less} z{id}_{k}");
        }
        if s.kind != Src::Range || matches!(s.e[0].k, TX::Int(_)) {
            pre.insert_str(0, &format!("if ({c} {less} b{id}_{k}) __builtin_unreachable();\n"));
        }
        if k == 0 && slow {
            pre.insert_str(0, "if (CY_STOPPED(p_)) break;\n");
        }
        // tests in front of the loop look at all of its rounds
        if let (Some(x), Src::Count) = (&mut all, s.kind) {
            x.lo = format!("b{id}_{k}");
        }
        all
    }

    fn global_type(&self, g: u32) -> Ty {
        self.c.globals[g as usize].ty
    }
    fn var_type(&self, v: Var) -> Ty {
        match v {
            Var::L(l) => self.f.locals[l as usize].ty,
            Var::G(g) => self.global_type(g),
        }
    }
    fn var_text(&mut self, v: Var) -> String {
        match v {
            Var::L(l) => self.var(l),
            Var::G(g) => format!("g{g}"),
        }
    }
    fn no_value(&self, t: Ty) -> bool {
        matches!(self.k(t), TyK::Unit | TyK::Never) || self.c.t.open_var(t).is_some()
    }

    // ---------------------------------------------------------------- the free part of some rounds

    fn some_part(&mut self, id: &str, plan: &Rc<Plan>, srcs: &[LoopSrc], b: &[TS], extra: &[Var], shape: &mut Shape) {
        let nr = shape.part;
        let mut pro = String::new();
        let base = |g: &Grow| match &g.list.k {
            TX::Local(l) => Some(Var::L(*l)),
            TX::Global { id, .. } => Some(Var::G(*id)),
            _ => None,
        };
        let grown: Vec<Var> = plan.grows.iter().filter_map(base).collect();
        let own_var = |v: Var| match v {
            Var::L(l) => (false, l),
            Var::G(g) => (true, g),
        };
        for v in plan.uses.iter().chain(extra) {
            let t = self.var_type(*v);
            if grown.contains(v) || self.no_value(t) {
                continue;
            }
            let ct = self.cty(t);
            match v {
                Var::L(l) => {
                    let x = self.f.locals[*l as usize].clone();
                    let (ct, now) = match x.store {
                        Store::Plain => (ct, self.var(*l)),
                        // the cell itself: a nested function may be made that shares it
                        Store::Cell => (format!("{}*", self.boxed(t).0), format!("v{l}")),
                        Store::Env(_) | Store::EnvCell(_) => continue,
                    };
                    write!(shape.ctx, "{ct} v{l}; ").unwrap();
                    if self.f.own.contains_key(&own_var(*v)) {
                        // The header is in registers, and nobody may get its address. Nothing changes while others look at a copy.
                        writeln!(shape.fill, "{} o{id}_v{l} = *v{l}; c{id}.v{l} = &o{id}_v{l};", self.tname(t)).unwrap();
                    } else {
                        writeln!(shape.fill, "c{id}.v{l} = {now};").unwrap();
                    }
                    if self.by_ref.contains(&(self.f.inst, *l)) {
                        writeln!(pro, "  {ct}* v{l} = ({ct}*)&c->v{l};").unwrap();
                    } else {
                        writeln!(pro, "  {ct} v{l} = c->v{l};").unwrap();
                    }
                    if x.flag {
                        write!(shape.ctx, "bool set_v{l}; ").unwrap();
                        writeln!(shape.fill, "c{id}.set_v{l} = set_v{l};").unwrap();
                        writeln!(pro, "  bool set_v{l} = c->set_v{l};").unwrap();
                    }
                }
                Var::G(g) if self.f.own_globals.contains(g) => {
                    write!(shape.ctx, "{ct} g{g}; ").unwrap();
                    if self.f.own.contains_key(&own_var(*v)) {
                        writeln!(shape.fill, "{} o{id}_g{g} = *g{g}; c{id}.g{g} = &o{id}_g{g};", self.tname(t)).unwrap();
                    } else {
                        writeln!(shape.fill, "c{id}.g{g} = g{g};").unwrap();
                    }
                    writeln!(pro, "  {ct} g{g} = c->g{g};").unwrap();
                    if self.c.globals[*g as usize].needs_flag {
                        write!(shape.ctx, "bool set_g{g}; ").unwrap();
                        writeln!(shape.fill, "c{id}.set_g{g} = set_g{g};").unwrap();
                        writeln!(pro, "  bool set_g{g} = c->set_g{g};").unwrap();
                    }
                }
                Var::G(_) => {}
            }
        }
        if let Some(it) = self.f.env {
            let (en, _) = self.env_type(it);
            shape.ctx.push_str("void* env_; ");
            writeln!(shape.fill, "c{id}.env_ = env_;").unwrap();
            writeln!(pro, "  void* env_ = c->env_; {en}* env = env_; (void)env;").unwrap();
        }
        for k in 0..srcs.len() {
            write!(shape.ctx, "i64 s{k}; ").unwrap();
            writeln!(shape.fill, "c{id}.s{k} = @{k}@;").unwrap();
        }

        // Sums start from nothing. Their largest and smallest value on the way tell later whether the ordinary loop would have left the range of the type.
        let small = self.small_sums(b);
        shape.most = 0;
        let (mut tracked, mut partial) = (HashSet::new(), HashSet::new());
        let jumps = |g: &Self, v: Var| match v {
            Var::L(l) => g.f.esc.contains(&l),
            Var::G(_) => g.f.tries,
        };
        let mut epi = String::new();
        for s in &plan.sums {
            let (n, ct) = (self.var_text(s.var), self.cty(s.ty));
            let rounds = small.iter().find(|x| Var::L(x.0) == s.var).map(|x| 62 - x.1);
            let track = s.op == BinOp::Add && !(self.c.t.sh(s.ty) == INT && (s.bits <= 22 || rounds.is_some()));
            shape.tracked.push(track);
            if let (Some(r), true) = (rounds, s.op == BinOp::Add) {
                let r = 1u64 << r.min(31);
                shape.most = if shape.most == 0 { r } else { shape.most.min(r) };
            }
            let name = field_name(s.var);
            partial.insert(own_var(s.var));
            write!(shape.head, "{ct} {name}; ").unwrap();
            let first = match s.op {
                BinOp::Mul | BinOp::WMul => "1",
                BinOp::And if self.c.t.sh(s.ty) == BOOL => "1",
                BinOp::And => "-1",
                _ => "0",
            };
            // a round may jump out of a `try`: its additions must be in memory by then, see CY_ESC
            let esc = |n: &str| if jumps(self, s.var) { format!(" CY_ESC({n});") } else { String::new() };
            writeln!(pro, "  {ct} {name} = {first};{}", esc(&name)).unwrap();
            writeln!(epi, "  q_->{name} = {name};").unwrap();
            if track {
                write!(shape.head, "{ct} hi_{name}, lo_{name}; ").unwrap();
                writeln!(pro, "  {ct} hi_{name} = 0, lo_{name} = 0;{}{}", esc(&format!("hi_{name}")), esc(&format!("lo_{name}"))).unwrap();
                writeln!(epi, "  q_->hi_{name} = hi_{name}; q_->lo_{name} = lo_{name};").unwrap();
                tracked.insert(n);
            }
        }
        // lists that grow: a new one for each part
        let (mut ready, mut lists) = (HashMap::new(), String::new());
        let mut count = 0;
        let mut joins = HashMap::new();
        for (k, g) in plan.grows.iter().enumerate() {
            if let Some(l) = self.joined(g) {
                // a list that is never made: these rounds write their texts into a buffer of their own
                let (j, sep) = self.joined_apart(l, &format!("&sb{k}_"), &format!("more{k}_"));
                if let Some(s) = sep {
                    write!(shape.ctx, "CyS sep{k}_; ").unwrap();
                    writeln!(shape.fill, "c{id}.sep{k}_ = {s};").unwrap();
                    writeln!(pro, "  const CyS sep{k}_ = c->sep{k}_; (void)sep{k}_;").unwrap();
                }
                joins.insert(l, j);
                writeln!(pro, "  CySB sb{k}_; cy_sb_init(&sb{k}_); bool more{k}_ = false; (void)more{k}_;").unwrap();
                write!(lists, "CyGrown l{count}; ").unwrap();
                writeln!(epi, "  cy_part_list(p_, {count}, sb{k}_.p, sb{k}_.len, 1); q_->more{k}_ = more{k}_;").unwrap();
                write!(shape.head, "bool more{k}_; ").unwrap();
                count += 1;
                continue;
            }
            let (ct, tn) = (self.cty(g.list.ty), self.tname(g.list.ty));
            let TyK::List(et) = self.k(g.list.ty) else { unreachable!("a list that grows") };
            let ec = self.cty(et);
            let name = match base(g) {
                Some(v) => field_name(v),
                None => {
                    g.at.iter().for_each(|x| drop(ready.insert(*x, format!("l_{k}"))));
                    format!("l_{k}")
                }
            };
            writeln!(pro, "  {ct} {name} = {tn}_new(0);").unwrap();
            if self.direct(g) {
                // every round appends one element: it goes to its place at once
                write!(shape.ctx, "{ec}* at{k}; ").unwrap();
                writeln!(epi, "  memcpy((void*)(c->at{k} + p_->lo), {name}->data, (size_t)CY_LEN({name}) * sizeof({ec}));").unwrap();
                continue;
            }
            write!(lists, "CyGrown l{count}; ").unwrap();
            if g.carry == Carry::Copy {
                writeln!(epi, "  cy_part_parcel(p_, {count}, (const CyObj*){name}, CY_LEN({name}));").unwrap();
            } else {
                writeln!(epi, "  cy_part_list(p_, {count}, {name}->data, CY_LEN({name}), sizeof({ec}));").unwrap();
            }
            count += 1;
        }
        shape.head = format!("{lists}{}", shape.head);

        // Places that these rounds change: when somebody may catch an exception, or when the rounds cannot be done a second time, they are saved.
        let again = plan.places.iter().any(|p| p.reads) && (plan.hungry || !plan.steps.is_empty() || !plan.sums.is_empty());
        shape.keep = !plan.places.is_empty() && (!plan.fatal || again);
        for k in 0..plan.places.len() {
            write!(shape.ctx, "CyPlaces p{k}; ").unwrap();
            writeln!(shape.fill, "c{id}.p{k} = p{id}_{k};").unwrap();
        }
        let mut keep = String::new();
        if shape.keep {
            for (k, p) in plan.places.iter().enumerate() {
                let TyK::List(et) = self.k(p.list.ty) else { unreachable!("a list with places") };
                let (lt, ec) = (self.cty(p.list.ty), self.cty(et));
                write!(shape.ctx, "{lt} k{k}; ").unwrap();
                writeln!(shape.fill, "c{id}.k{k} = @K{k}@;").unwrap();
                // as part12() sees it, which cannot reach the variables of this function
                let here = (std::mem::replace(&mut self.f.crew, true), std::mem::take(&mut self.f.memory));
                let (_, data) = self.list_parts(&p.list, &format!("c->k{k}"));
                (self.f.crew, self.f.memory) = here;
                write!(keep, "  {{ const i64 a_ = cy_first(&c->p{k}, p_->lo, p_->hi), b_ = cy_last(&c->p{k}, p_->lo, p_->hi);\n").unwrap();
                match p.kind {
                    Kind::Elements => writeln!(keep, "  cy_keep(p_, (void*)({data} + a_), (size_t)(b_ - a_ + 1) * sizeof({ec})); }}").unwrap(),
                    Kind::Rows => writeln!(keep, "  for (i64 i_ = a_; i_ <= b_; i_++) cy_keep(p_, (void*){data}[i_]->data, (size_t)CY_LEN({data}[i_]) * sizeof(*{data}[i_]->data)); }}").unwrap(),
                    Kind::Objects => {
                        let size = if self.bare_class(et) { format!("sizeof(*{data}[i_])") } else { format!("cy_types[((const CyObj*){data}[i_])->tid].size") };
                        writeln!(keep, "  for (i64 i_ = a_; i_ <= b_; i_++) cy_keep(p_, (void*){data}[i_], {size}); }}").unwrap()
                    }
                }
            }
        }

        // the body, as a function with variables of its own
        let mut own = String::new();
        let hook = Hook { first: srcs.as_ptr(), count: srcs.len(), id: id.into(), mode: Mode::Part, slow: !plan.steady && plan.steps.is_empty() };
        let mine: HashSet<own::Var> = plan.own.iter().map(|v| own_var(*v)).collect();
        let mut locals = self.f.locals.clone();
        for (_, l) in partial.iter().filter(|v| !v.0) {
            (locals[*l as usize].bits, locals[*l as usize].nonneg) = (64, false);
        }
        let f = Fun {
            inst: self.f.inst, locals, esc: self.f.esc.clone(), env: self.f.env, own_globals: self.f.own_globals.clone(), name: self.f.name.clone(), crew: true, hooks: vec![hook],
            facts: self.f.facts.clone(), unsigned: self.f.unsigned.clone(), generators: self.f.generators.clone(), tries: self.f.tries, marks: self.f.marks.as_ref().map(|_| vec![]),
            own: self.f.own.iter().filter(|x| mine.contains(x.0)).map(|x| (*x.0, *x.1)).collect(), joins, partial, ready, tracked, whole: self.f.whole, laned: self.f.laned.clone(), names: self.f.names.clone(), ..Fun::default()
        };
        let outer = std::mem::replace(&mut self.f, f);
        let head = srcs.iter().flat_map(|s| &s.vars).filter(|v| **v != u32::MAX).map(|v| Var::L(*v));
        let mut declared = HashSet::new();
        for v in head.chain(plan.own.iter().copied()) {
            if !declared.insert(v) {
                continue;
            }
            match v {
                Var::L(l) => {
                    if let Store::Plain = self.f.locals[l as usize].store {
                        self.declare_local(&mut own, l, false);
                    }
                }
                Var::G(g) => {
                    let t = self.global_type(g);
                    if let Some(room) = self.f.own.get(&(true, g)).copied() {
                        self.declare_own(&mut own, (true, g), t, room);
                    } else if !self.no_value(t) {
                        let esc = |n: &str| if self.f.tries { format!(" CY_ESC({n}g{g});") } else { String::new() };
                        let (e, set) = (esc(""), esc("set_"));
                        writeln!(own, "  {} g{g} = {};{e}", self.cty(t), self.zero(t)).unwrap();
                        if self.c.globals[g as usize].needs_flag {
                            writeln!(own, "  bool set_g{g} = false;{set}").unwrap();
                        }
                    }
                }
            }
        }
        let mut code = String::new();
        if plan.steps.is_empty() {
            self.for_stmt(&mut code, srcs, b, &[]);
        } else {
            code.push_str("{\n");
            let mut free = vec![];
            free_of(&plan.steps, &mut free);
            self.find_views(srcs, b);
            let steady = self.inverses_in(&mut code, None, srcs, b, &free);
            let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
            self.sources(&mut code, srcs, &mut conds, &mut pre, &mut steps);
            let marks: String = srcs.iter().flat_map(|s| &s.vars).filter(|v| **v != u32::MAX).map(|v| self.mark(*v)).collect();
            self.f.loops.push(LoopLabel { cleanups: 0, brk: None });
            writeln!(code, "PS{nr}* r_ = (PS{nr}*)(void*)(p_->data + sizeof(PD{nr}));\nfor (; {}; {}, r_++, CY_ROUND_DONE(p_)) {{\nif (CY_STOPPED(p_)) break;\n{pre}{marks}{}", conds.join(" && "), steps.join(", "), flags(plan)).unwrap();
            self.free_steps(&mut code, &plan.steps, &plan.shared, shape);
            code.push_str("}\n");
            self.end_inverses(&mut code, steady);
            code.push_str("}\n");
            self.f.loops.pop();
        }
        let part = std::mem::replace(&mut self.f, outer);
        if let Some(m) = part.marks {
            self.marks.insert(format!("part{nr}"), (part.name.replace("$raw", ""), m));
        }
        writeln!(self.protos, "static void part{nr}(void* c_, CyPart* p_);").unwrap();
        writeln!(self.funcs, "static {}void part{nr}(void* c_, CyPart* p_) {{\n  const PC{nr}* c = c_; PD{nr}* q_ = (PD{nr}*)(void*)p_->data; (void)c; (void)q_;\n{pro}{own}{}{keep}{code}{epi}}}", tries(&code), part.memory).unwrap();
        // the context comes later: places and lists are still to be added
    }

    /// The free part of a round, which leaves its results in *r_
    fn free_steps(&mut self, o: &mut String, steps: &[Step], shared: &[Var], shape: &mut Shape) {
        for x in steps {
            // SAFETY: the pointers refer into the body of the function that is being emitted
            unsafe {
                match x {
                    Step::Free(s) => self.stmt(o, &**s),
                    Step::Next => o.push_str("continue;\n"),
                    Step::If { c, yes, no } => {
                        let (n, c) = (self.slot(shape, "bool", false), self.ex(&**c));
                        writeln!(o, "if ((r_->{n} = {c})) {{").unwrap();
                        self.free_steps(o, yes, shared, shape);
                        o.push_str("} else {\n");
                        self.free_steps(o, no, shared, shape);
                        o.push_str("}\n");
                    }
                    Step::Ordered { s, parts, vars } => {
                        for (v, how) in vars {
                            let (t, x) = (self.var_type(*v), self.var_text(*v));
                            if let Some(k) = shared.iter().position(|s| s == v) {
                                let n = match shape.shared.get(v) {
                                    Some(n) => n.clone(),
                                    None => self.slot(shape, "CyParcel*", true),
                                };
                                writeln!(o, "if (!got{k}_) {{\ngot{k}_ = true;").unwrap();
                                self.pack(o, t, &n, &x);
                                o.push_str("}\n");
                                shape.shared.insert(*v, n);
                                continue;
                            }
                            self.hand_over(o, shape, t, *how, &x);
                        }
                        for (e, how) in parts {
                            let x = self.ex(&**e);
                            self.hand_over(o, shape, (**e).ty, *how, &x);
                        }
                        if matches!((**s).k, SX::Break | SX::Return(_)) {
                            o.push_str("continue;\n"); // nothing of this round is left
                        }
                    }
                }
            }
        }
    }
    fn slot(&mut self, shape: &mut Shape, ct: &str, parcel: bool) -> String {
        let x = format!("x{}", shape.slots);
        shape.slots += 1;
        write!(shape.each, "{ct} {x}; ").unwrap();
        if parcel {
            shape.refs.push(format!("offsetof(PS{}, {x})", shape.part));
        }
        x
    }
    fn hand_over(&mut self, o: &mut String, shape: &mut Shape, t: Ty, how: Carry, x: &str) {
        if self.no_value(t) {
            shape.slots += 1;
            return;
        }
        let ct = self.cty(t);
        match how {
            Carry::Plain => writeln!(o, "r_->{} = {x};", self.slot(shape, &ct, false)).unwrap(),
            Carry::Copy => {
                let n = self.slot(shape, "CyParcel*", true);
                self.pack(o, t, &n, x);
            }
        }
    }
    fn pack(&mut self, o: &mut String, t: Ty, n: &str, x: &str) {
        if self.is_ptr(t) {
            writeln!(o, "r_->{n} = cy_pack((const CyObj*){x});").unwrap();
        } else {
            let (ct, (bn, tid)) = (self.cty(t), self.boxed(t));
            writeln!(o, "{{ {ct} x_ = {x}; {bn}* b_ = cy_alloc(sizeof({bn}), {tid}); b_->v = x_; r_->{n} = cy_pack((const CyObj*)b_); }}").unwrap();
        }
    }

    /// The ordered part of a round, on the thread of the program, with the results in *r_
    fn ordered_steps(&mut self, o: &mut String, steps: &[Step], shared: &[Var], slot: &mut Slots) {
        for x in steps {
            // SAFETY: as above
            unsafe {
                match x {
                    Step::Free(_) => {}
                    Step::Next => o.push_str("continue;\n"),
                    Step::If { yes, no, .. } => {
                        writeln!(o, "if ({}) {{", slot.next()).unwrap();
                        self.ordered_steps(o, yes, shared, slot);
                        o.push_str("} else {\n");
                        self.ordered_steps(o, no, shared, slot);
                        o.push_str("}\n");
                    }
                    Step::Ordered { s, parts, vars } => {
                        o.push_str("{\n");
                        for (v, how) in vars {
                            let (t, k) = (self.var_type(*v), shared.iter().position(|s| s == v));
                            let n = match slot.shared.get(v) {
                                Some(n) => n.clone(),
                                None => slot.next(),
                            };
                            if let Some(k) = k {
                                slot.shared.insert(*v, n.clone());
                                writeln!(o, "if (!got{k}_) {{\ngot{k}_ = true;").unwrap();
                            }
                            if self.no_value(t) {
                                continue;
                            }
                            let (name, x) = (self.var_text(*v), self.take_over(t, *how, &n));
                            writeln!(o, "{name} = {x};").unwrap();
                            match v {
                                Var::L(l) => {
                                    let m = self.mark(*l);
                                    o.push_str(&m);
                                }
                                Var::G(g) if self.c.globals[*g as usize].needs_flag => writeln!(o, "set_g{g} = true;").unwrap(),
                                _ => {}
                            }
                            if k.is_some() {
                                o.push_str("}\n");
                            }
                        }
                        for (e, how) in parts {
                            let (t, n) = ((**e).ty, slot.next());
                            let (tmp, ct, x) = (self.tmp(), self.cty(t), self.take_over(t, *how, &n));
                            writeln!(o, "{ct} {tmp} = {x};").unwrap();
                            self.f.ready.insert(*e, tmp);
                        }
                        let from = o.len();
                        self.stmt(o, &**s);
                        for (e, _) in parts {
                            let tmp = self.f.ready.remove(e).expect("a value that was handed over");
                            // Who looks into an expression instead of asking for its value works it out again, from the variables of another round.
                            if (!mentions(&o[from..], &tmp) || drops_all()) && !self.no_value((**e).ty) {
                                self.f.missed.get_or_insert((**e).sp);
                            }
                        }
                        o.push_str("}\n");
                    }
                }
            }
        }
    }
    fn take_over(&mut self, t: Ty, how: Carry, slot: &str) -> String {
        let ct = self.cty(t);
        match how {
            Carry::Plain => slot.to_string(),
            Carry::Copy if self.is_ptr(t) => format!("({{ CyParcel* y_ = {slot}; {slot} = 0; ({ct})(void*)cy_unpack(y_); }})"),
            Carry::Copy => {
                let (bn, _) = self.boxed(t);
                format!("({{ CyParcel* y_ = {slot}; {slot} = 0; (({bn}*)(void*)cy_unpack(y_))->v; }})")
            }
        }
    }

    // ---------------------------------------------------------------- sharing the rounds out

    fn share(&mut self, id: &str, plan: &Rc<Plan>, srcs: &[LoopSrc], by: &[i64], shape: &Shape, front: bool) -> String {
        let nr = shape.part;
        let mut o = format!("{{\nconst i64 r{id} = n{id} - f{id}{};\nbool ok{id} = r{id} > 1;\n", if plan.last { " - 1" } else { "" });
        let mut ctx = shape.ctx.clone();
        let mut fill = shape.fill.clone();
        self.tests(&mut o, id, plan, srcs, &mut fill);
        // lists that every round appends one element to get all their room now
        for (k, g) in plan.grows.iter().enumerate().filter(|g| self.direct(g.1)).collect::<Vec<_>>() {
            let (tn, l) = (self.tname(g.list.ty), self.ex(&g.list));
            let reserve = if self.fills_own(&g.list) { "spare" } else { "reserve" };
            writeln!(o, "if (ok{id} && r{id} > ((i64)1 << 36)) ok{id} = false;").unwrap();
            writeln!(fill, "{{ {tn}* l_ = {l}; {tn}_{reserve}(l_, CY_LEN(l_) + r{id}); c{id}.at{k} = l_->data + CY_LEN(l_); }}").unwrap();
        }
        let ns = if front { "0".to_string() } else { format!("w{id}.ns") };
        writeln!(o, "if (ok{id}) {{\nPC{nr} c{id};\n{fill}if (cy_loop_share(&loop{id}, &c{id}, r{id}, {ns})) {{\nfor (CyPart* p_; (p_ = cy_loop_part()); ) {{\nPD{nr}* q_ = (PD{nr}*)(void*)p_->data; (void)q_;").unwrap();
        // sums: all of them, or none when one might not fit
        let mut set = String::new();
        for (s, track) in plan.sums.iter().zip(&shape.tracked) {
            let (v, ct, n) = (self.var_text(s.var), self.cty(s.ty), field_name(s.var));
            let refuse = |o: &mut String, c: &str| writeln!(o, "if (CY_UNLIKELY({c})) {{ cy_loop_refuse(); break; }}").unwrap();
            match s.op {
                BinOp::Add if *track => {
                    writeln!(o, "{ct} n_{n}, y_{n};").unwrap();
                    refuse(&mut o, &format!("__builtin_add_overflow({v}, q_->hi_{n}, &y_{n}) || __builtin_add_overflow({v}, q_->lo_{n}, &y_{n}) || __builtin_add_overflow({v}, q_->{n}, &n_{n})"));
                }
                BinOp::Add => {
                    // the numbers are small: what a part adds stays within 2^62 at every moment
                    writeln!(o, "{ct} n_{n};").unwrap();
                    refuse(&mut o, &format!("{v} >= 1LL << 62 || {v} <= -(1LL << 62) || __builtin_add_overflow({v}, q_->{n}, &n_{n})"));
                }
                BinOp::Mul => {
                    writeln!(o, "{ct} n_{n};").unwrap();
                    let TyK::Int(k) = self.k(s.ty) else { unreachable!("a product of ints") };
                    let (lo, hi) = k.range();
                    let low = if lo < 0 { format!(" || n_{n} < {}LL", lo / 2) } else { String::new() };
                    refuse(&mut o, &format!("!q_->{n} || __builtin_mul_overflow({v}, q_->{n}, &n_{n}) || n_{n} > {}{}{low}", hi / 2, if k == IntK::U64 { "ULL" } else { "LL" }));
                }
                _ => {
                    let c = match s.op {
                        BinOp::WAdd => "+",
                        BinOp::WMul => "*",
                        BinOp::And => "&",
                        BinOp::Or => "|",
                        _ => "^",
                    };
                    let x = if matches!(s.op, BinOp::WAdd | BinOp::WMul) { format!("(u64){v} {c} (u64)q_->{n}") } else { format!("{v} {c} q_->{n}") };
                    writeln!(o, "const {ct} n_{n} = ({ct})({x});").unwrap();
                }
            }
            writeln!(set, "{v} = n_{n};").unwrap();
        }
        o.push_str(&set);
        let mut count = 0;
        for (k, g) in plan.grows.iter().enumerate().filter(|g| !self.direct(g.1)).collect::<Vec<_>>() {
            if let Some(l) = self.joined(g) {
                self.join_rest(&mut o, l, &format!("q_->more{k}_"), &format!("(const char*)q_->l{count}.data, q_->l{count}.n"));
                count += 1;
                continue;
            }
            let (tn, l) = (self.tname(g.list.ty), self.ex(&g.list));
            let add = if self.fills_own(&g.list) { "add_raw" } else { "append_raw" };
            if g.carry == Carry::Copy {
                writeln!(o, "if (q_->l{count}.n) {{ CyParcel* y_ = q_->l{count}.data; q_->l{count}.data = 0; {tn}* z_ = ({tn}*)(void*)cy_unpack(y_); {tn}_{add}({l}, z_->data, CY_LEN(z_)); BG_HOLD(z_); }}").unwrap();
            } else {
                writeln!(o, "{tn}_{add}({l}, q_->l{count}.data, q_->l{count}.n);").unwrap();
            }
            count += 1;
        }
        if !plan.steps.is_empty() {
            let more = if plan.stream { "cy_loop_round(p_, i_ - p_->lo)" } else { "i_ < p_->hi" };
            let views: Vec<_> = srcs.iter().map(|s| s.e.first().and_then(|e| self.view_parts(&mut o, e))).collect();
            writeln!(o, "PS{nr}* r_ = (PS{nr}*)(void*)(p_->data + sizeof(PD{nr}));\nfor (i64 i_ = p_->lo; {more}; i_++, r_++) {{").unwrap();
            for (k, s) in srcs.iter().enumerate() {
                let v = s.vars[0];
                if v == u32::MAX {
                    continue;
                }
                let name = self.var(v);
                let m = self.mark(v);
                match s.kind {
                    Src::Range => {
                        let TX::Int(by) = s.e[2].k else { unreachable!("a constant step") };
                        writeln!(o, "{m}{name} = @{k}@ + i_ * {by}LL;").unwrap();
                    }
                    Src::Count => writeln!(o, "{m}{name} = @{k}@ + i_;").unwrap(),
                    _ if views[k].is_some() => {
                        let (l, a, _) = views[k].as_ref().unwrap();
                        writeln!(o, "{m}{name} = {l}->data[{a} + @{k}@ + i_];").unwrap();
                    }
                    _ => {
                        let data = match self.constant_source(&mut String::new(), &s.e[0]) {
                            Some((_, d)) => d,
                            None => {
                                let x = self.ex(&s.e[0]);
                                self.list_parts(&s.e[0], &x).1
                            }
                        };
                        writeln!(o, "{m}{name} = {data}[@{k}@ + i_];").unwrap();
                    }
                }
            }
            o.push_str(&flags(plan));
            // `return` ends the sharing first; `break` does so at the label below
            let end = te(TX::Op("cores.end", vec![]), UNIT, plan.sp);
            self.f.cleanups.push(Cleanup { handler: None, finally: Some(vec![TS { sp: plan.sp, k: SX::Expr(end) }]), region: None });
            self.f.loops.push(LoopLabel { cleanups: self.f.cleanups.len(), brk: Some(format!("Y{id}")) });
            let quiet = std::mem::replace(&mut self.f.alone, true);
            self.ordered_steps(&mut o, &plan.steps, &plan.shared, &mut Slots::default());
            self.f.alone = quiet;
            self.f.loops.pop();
            self.f.cleanups.pop();
            o.push_str("}\n");
        }
        writeln!(o, "}}\nconst i64 d{id} = cy_loop_end();").unwrap();
        for g in plan.grows.iter().filter(|g| self.direct(g)).collect::<Vec<_>>() {
            let l = self.ex(&g.list);
            writeln!(o, "CY_SET_LEN({l}, CY_LEN({l}) + d{id});").unwrap();
        }
        writeln!(o, "f{id} += d{id};").unwrap();
        // Lists that the function has in variables (handy.rs) got more room above, also when nobody shares the loop in the end, and the elements of the parts.
        let mut again = String::new();
        for (l, _) in self.f.handy.clone() {
            self.look_again(&mut again, l);
        }
        if plan.leaves {
            writeln!(o, "if (0) {{ Y{id}: cy_loop_end(); {again}goto X{id}; }}").unwrap();
        }
        // the context keeps the objects alive that other threads read
        writeln!(o, "}}\n__asm__ volatile(\"\" : : \"m\"(c{id}));\n{again}}}\n}}").unwrap();

        writeln!(self.fwd, "typedef struct PC{nr} PC{nr};\ntypedef struct PD{nr} PD{nr};\ntypedef struct PS{nr} PS{nr};").unwrap();
        if ctx.is_empty() {
            ctx.push_str("char empty; ");
        }
        for (k, by) in by.iter().enumerate() {
            o = o.replace(&format!("@{k}@"), &format!("(s{id}_{k} + f{id} * {by}LL)"));
        }
        writeln!(self.defs, "struct PC{nr} {{ {ctx}}};\nstruct PD{nr} {{ {}}} __attribute__((aligned(16)));\nstruct PS{nr} {{ {}}};", shape.head, shape.each).unwrap();
        o
    }

    /// What has to hold when the rounds are shared out: the lists that the free part changes are not used under another name, and no place by two rounds.
    fn tests(&mut self, o: &mut String, id: &str, plan: &Rc<Plan>, srcs: &[LoopSrc], fill: &mut String) {
        let ok = format!("ok{id}");
        let list = |g: &mut Self, o: &mut String, e: &TE| -> (String, String, String) {
            let x = g.sure(o, e, srcs, &ok);
            let (n, d) = g.list_parts(e, &x);
            (format!("({ok} ? {n} : 0)"), format!("({ok} ? (void* const*){d} : 0)"), x)
        };
        for t in &plan.tests {
            // nobody else can have a list that only this function knows, or that is never made
            let known = |e: &TE| self.own_list(e).is_some() || matches!(e.k, TX::Local(l) if self.is_joined(l));
            if let Test::Apart(a, b) | Test::Absent(a, b) = t {
                if known(a) || matches!(t, Test::Apart(..)) && known(b) {
                    continue;
                }
            }
            match t {
                Test::Apart(a, b) => {
                    let (x, y) = (self.sure(o, a, srcs, &ok), self.sure(o, b, srcs, &ok));
                    writeln!(o, "if ((const void*){x} == (const void*){y}) {ok} = false;").unwrap();
                }
                Test::Absent(a, b) => {
                    let x = self.sure(o, a, srcs, &ok);
                    let (n, d, _) = list(self, o, b);
                    writeln!(o, "if ({ok} && !cy_absent({x}, {d}, {n})) {ok} = false;").unwrap();
                }
                Test::Disjoint(a, b) => {
                    let ((n, d, _), (m, e, _)) = (list(self, o, a), list(self, o, b));
                    writeln!(o, "if ({ok} && !cy_disjoint({d}, {n}, {e}, {m})) {ok} = false;").unwrap();
                }
            }
        }
        if plan.places.is_empty() {
            return;
        }
        writeln!(o, "if (r{id} >= CY_SPAN_MAX) {ok} = false;").unwrap();
        for k in 0..srcs.len() {
            writeln!(o, "if (!cy_small(@{k}@)) {ok} = false;").unwrap();
        }
        for (k, e) in plan.known.iter().enumerate() {
            let x = self.sure(o, e, srcs, &ok);
            writeln!(o, "i64 k{id}_{k} = {ok} ? (i64){x} : 0; if (!cy_small(k{id}_{k})) {{ k{id}_{k} = 0; {ok} = false; }}").unwrap();
        }
        let span = |p: &Poly| -> String {
            let mut s: Option<String> = None;
            for (m, v) in p {
                let mut x = format!("cy_at({v}LL)");
                for a in m {
                    let y = match a {
                        Atom::Round => format!("(CySpan){{ 0, r{id} - 1 }}"),
                        Atom::Start(k) => format!("cy_at({ok} ? @{k}@ : 0)"),
                        Atom::Inner(k) => format!("i{id}_{k}"),
                        Atom::Known(k) => format!("cy_at(k{id}_{k})"),
                    };
                    x = format!("cy_times({x}, {y})");
                }
                s = Some(match s {
                    Some(s) => format!("cy_plus({s}, {x})"),
                    None => x,
                });
            }
            s.unwrap_or("cy_at(0)".into())
        };
        let mut lists = vec![];
        for (k, p) in plan.places.iter().enumerate() {
            let l = list(self, o, &p.list);
            let text = if self.own_list(&p.list).is_some() { format!("&o{id}_{}", l.2) } else { l.2.clone() };
            *fill = fill.replace(&format!("@K{k}@"), &text);
            lists.push(l);
            writeln!(o, "CyPlaces p{id}_{k} = {{0}};").unwrap();
        }
        writeln!(o, "if ({ok}) {{").unwrap();
        for (k, n) in plan.inner.iter().enumerate() {
            writeln!(o, "const CySpan i{id}_{k} = cy_counter({}, &{ok});", span(n)).unwrap();
        }
        for (k, (p, (n, d, _))) in plan.places.iter().zip(lists).enumerate() {
            let rest = p.rest.iter().skip(1).fold(span(&p.rest[0]), |a, r| format!("cy_union({a}, {})", span(r)));
            writeln!(o, "if ({ok} && !cy_places(&p{id}_{k}, {}, {rest}, r{id}, {n})) {ok} = false;", span(&p.stride)).unwrap();
            for f in &p.far {
                writeln!(o, "if ({ok} && !cy_outside(&p{id}_{k}, r{id}, {})) {ok} = false;", span(f)).unwrap();
            }
            if p.kind != Kind::Elements {
                // also the ones that are only read must be other objects than those that change
                let all = if p.far.is_empty() { format!("{d} + cy_first(&p{id}_{k}, 0, r{id}), cy_last(&p{id}_{k}, 0, r{id}) - cy_first(&p{id}_{k}, 0, r{id}) + 1") } else { format!("{d}, {n}") };
                writeln!(o, "if ({ok} && !cy_different({all})) {ok} = false;").unwrap();
            }
        }
        o.push_str("}\n");
    }

    /// The value of an expression in front of the loop, whose body may never have got to it: clears `ok` when it has none.
    fn sure(&mut self, o: &mut String, e: &TE, srcs: &[LoopSrc], ok: &str) -> String {
        let (ct, n) = (self.cty(e.ty), format!("use{}", self.id())); // not "u": u8, u16, u32 and u64 are types
        let zero = if self.zero(e.ty) == "0" { "0" } else { "{0}" };
        match &e.k {
            TX::Op("cores.source", v) => {
                let TX::Int(k) = v[0].k else { unreachable!("number of a source") };
                return self.sure(o, &srcs[k as usize].e[0], srcs, ok);
            }
            TX::Int(_) => return self.ex(e),
            // its address must not get anywhere, not even into another variable
            _ if self.own_list(e).is_some() => return self.ex(e),
            TX::Local(_) | TX::Global { .. } if !self.is_ptr(e.ty) => return self.ex(e),
            TX::Op("len", v) => {
                let l = self.sure(o, &v[0], srcs, ok);
                let len = match self.k(v[0].ty) {
                    TyK::List(_) => self.list_parts(&v[0], &l).0,
                    TyK::Str => format!("cy_str_len({l})"), // of a text that is no text: 0
                    _ => format!("{l}->count"),
                };
                writeln!(o, "const i64 {n} = {ok} ? {len} : 0;").unwrap();
                return n;
            }
            TX::Field(b, k, _) => {
                let x = self.sure(o, b, srcs, ok);
                let f = if self.is_struct(b.ty) { format!("{x}.f{k}") } else { self.field_of(b.ty, *k, &x) };
                writeln!(o, "{ct} {n} = {zero}; if ({ok}) {n} = {f};").unwrap();
            }
            TX::TupleGet(b, k) => {
                let x = self.sure(o, b, srcs, ok);
                writeln!(o, "{ct} {n} = {x}.f{k};").unwrap();
            }
            TX::Cast(b, _) => {
                let x = self.sure(o, b, srcs, ok);
                writeln!(o, "{ct} {n} = ({ct}){x};").unwrap();
            }
            TX::Index(b, i) => {
                let (l, i) = (self.sure(o, b, srcs, ok), self.sure(o, i, srcs, ok));
                let (len, data) = self.list_parts(b, &l);
                writeln!(o, "{ct} {n} = {zero}; if ({ok} && (u64){i} < (u64){len}) {n} = {data}[{i}]; else {ok} = false;").unwrap();
            }
            _ => {
                let x = self.ex(e);
                writeln!(o, "{ct} {n} = {x};").unwrap();
            }
        }
        if self.is_ptr(e.ty) {
            writeln!(o, "if (!{n}) {ok} = false;").unwrap();
        }
        n
    }
}

/// The limits that `source` repeats in a loop help the C compiler to leave out checks. In an innermost loop without checks they would keep newer versions of
/// gcc from using vector instructions.
pub fn without_limits(pre: &mut String) {
    if pre.contains("__builtin_unreachable") {
        *pre = pre.lines().filter(|l| !l.ends_with("__builtin_unreachable();")).map(|l| format!("{l}\n")).collect();
    }
}
/// Name and step of a counter, from the C code that moves it on
fn counter(step: &str) -> (String, i64) {
    match (step.strip_suffix("++"), step.split_once(" += ")) {
        (Some(c), _) => (c.to_string(), 1),
        (None, Some((c, n))) => (c.to_string(), n.parse().expect("the step is a number")),
        _ => unreachable!("a loop that counts"),
    }
}
/// For tests, CYPRA_CORES=drop: loops that hand over a value are written anew without the other cores, as if this value had not been used.
fn drops_all() -> bool {
    static SET: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *SET.get_or_init(|| std::env::var("CYPRA_CORES").is_ok_and(|v| v == "drop"))
}
/// Does the C code use this name?
fn mentions(code: &str, name: &str) -> bool {
    let word = |c: Option<char>| c.is_some_and(|c| c.is_ascii_alphanumeric() || c == '_');
    code.match_indices(name).any(|(i, _)| !word(code[..i].chars().next_back()) && !word(code[i + name.len()..].chars().next()))
}
fn field_name(v: Var) -> String {
    match v {
        Var::L(l) => format!("v{l}"),
        Var::G(g) => format!("g{g}"),
    }
}
