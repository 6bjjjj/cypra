//! Statements.
use super::*;
use crate::ast::BinOp;

/// Marks the end of what a generator does when it is made
pub const BEGIN: &str = "/* begun */ ";

/// Visits nested statement lists and expressions of a statement.
pub fn walk(s: &TS, fe: &mut dyn FnMut(&TE), fs: &mut dyn FnMut(&[TS])) {
    match &s.k {
        SX::Expr(e) | SX::Return(Some(e)) | SX::Raise(Some(e)) | SX::Yield(e) => fe(e),
        SX::Set(a, b) | SX::Aug(a, _, b) => {
            fe(a);
            fe(b);
        }
        SX::If(c, a, b) | SX::While(c, a, b) => {
            fe(c);
            fs(a);
            fs(b);
        }
        SX::For(src, a, b) => {
            src.iter().for_each(|s| s.e.iter().for_each(&mut *fe));
            fs(a);
            fs(b);
        }
        SX::ParFor { lo, hi, body, .. } => {
            fe(lo);
            fe(hi);
            fs(body);
        }
        SX::Arms(v) => {
            for a in v {
                fe(&a.cond);
                fs(&a.binds);
                if let Some(g) = &a.guard {
                    fe(g);
                }
                fs(&a.body);
            }
        }
        SX::Try { body, handlers, orelse, finally } => {
            fs(body);
            handlers.iter().for_each(|h| fs(&h.body));
            fs(orelse);
            fs(finally);
        }
        SX::Block(b) => fs(b),
        _ => {}
    }
}
pub fn walk_expr(e: &TE, f: &mut dyn FnMut(&TE), fs: &mut dyn FnMut(&[TS])) {
    match &e.k {
        TX::EnvGet(a, ..) | TX::Num(a) | TX::Some(a) | TX::Unwrap(a, _) | TX::IsNone(a) | TX::Cast(a, _) | TX::ItemFn(a, _) | TX::ItemFnLater(a, _) | TX::Inv(a) | TX::Not(a) | TX::Truthy(a)
        | TX::VariantIs(a, _) | TX::VariantField(a, ..) | TX::Field(a, ..) | TX::TupleGet(a, _) | TX::Walrus(_, a) | TX::WalrusGlobal(_, a) | TX::Spawn(a)
        | TX::IsInst(a, _) | TX::Neg(a) => f(a),
        TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) | TX::Index(a, b) => {
            f(a);
            f(b);
        }
        TX::Cond(a, b, c) => {
            f(a);
            f(b);
            f(c);
        }
        TX::List(v) | TX::Tuple(v) | TX::Set(v) | TX::Call(_, v) | TX::CallVirt(_, v) | TX::CallExtern(_, v) | TX::Variant(_, v) | TX::Op(_, v)
        | TX::MakeItem(_, v) => v.iter().for_each(f),
        TX::New(_, v, d) => {
            v.iter().for_each(&mut *f);
            d.iter().for_each(|x| f(&x.1));
        }
        TX::Dict(v) => v.iter().for_each(|(a, b)| {
            f(a);
            f(b);
        }),
        TX::Block(s, r) => {
            fs(s);
            f(r);
        }
        TX::CallItem(_, a, v) | TX::CallFn(a, v) => {
            f(a);
            v.iter().for_each(f);
        }
        TX::Slice(a, p) => {
            f(a);
            p.iter().flatten().for_each(|x| f(x));
        }
        TX::FStr(p) => {
            for x in p {
                if let FP::Val(v, _, s) = x {
                    f(v);
                    if let Some(s) = s {
                        f(s);
                    }
                }
            }
        }
        _ => {}
    }
}

/// An expression and every one in it, at any depth.
pub fn deep_expr(e: &TE, f: &mut dyn FnMut(&TE)) {
    f(e);
    match &e.k {
        TX::Block(b, r) => {
            deep(b, f, &mut |_| {});
            deep_expr(r, f);
        }
        _ => walk_expr(e, &mut |x| deep_expr(x, f), &mut |_| {}),
    }
}
/// Every statement and expression, at any depth.
pub fn deep(b: &[TS], fe: &mut dyn FnMut(&TE), fs: &mut dyn FnMut(&TS)) {
    fn ex(e: &TE, fe: &mut dyn FnMut(&TE), fs: &mut dyn FnMut(&TS)) {
        fe(e);
        match &e.k {
            TX::Block(b, r) => {
                deep(b, fe, fs);
                ex(r, fe, fs);
            }
            _ => walk_expr(e, &mut |x| ex(x, fe, fs), &mut |_| {}),
        }
    }
    for s in b {
        fs(s);
        let mut es: Vec<*const TE> = vec![];
        let mut subs: Vec<*const [TS]> = vec![];
        walk(s, &mut |e| es.push(e), &mut |b| subs.push(b));
        for e in es {
            ex(unsafe { &*e }, fe, fs);
        }
        for b in subs {
            deep(unsafe { &*b }, fe, fs);
        }
    }
}

/// An expression and everything in it, at any depth
pub fn each_expr(e: &TE, f: &mut dyn FnMut(&TE)) {
    f(e);
    match &e.k {
        TX::Block(b, r) => {
            each_expr(r, f);
            deep(b, f, &mut |_| {});
        }
        _ => walk_expr(e, &mut |x| each_expr(x, f), &mut |_| {}),
    }
}

pub fn has_try(b: &[TS]) -> bool {
    let mut r = false;
    deep(b, &mut |_| {}, &mut |s| r |= matches!(s.k, SX::Try { .. }));
    r
}

/// Locals assigned inside some `try`: they must stay in memory to survive a longjmp.
pub fn try_locals(b: &[TS]) -> HashSet<LocalId> {
    let mut out = HashSet::new();
    let mut tries: Vec<*const TS> = vec![];
    deep(b, &mut |_| {}, &mut |s| {
        if matches!(s.k, SX::Try { .. }) {
            tries.push(s);
        }
    });
    for t in tries {
        let cell = std::cell::RefCell::new(&mut out);
        deep(
            std::slice::from_ref(unsafe { &*t }),
            &mut |e| {
                fn root(e: &TE) -> Option<LocalId> {
                    match &e.k {
                        TX::Local(l) => Some(*l),
                        TX::Field(b, ..) | TX::Unwrap(b, _) => root(b),
                        _ => None,
                    }
                }
                match &e.k {
                    TX::Walrus(l, _) => {
                        cell.borrow_mut().insert(*l);
                    }
                    TX::Op("name.del", v) => cell.borrow_mut().extend(root(&v[0])),
                    // a struct method receives the address of its receiver
                    TX::Call(_, a) if !a.is_empty() => {
                        if let Some(l) = root(&a[0]) {
                            cell.borrow_mut().insert(l);
                        }
                    }
                    _ => {}
                }
            },
            &mut |s| {
                fn root(e: &TE) -> Option<LocalId> {
                    match &e.k {
                        TX::Local(l) => Some(*l),
                        TX::Field(b, ..) | TX::Unwrap(b, _) => root(b),
                        _ => None,
                    }
                }
                match &s.k {
                    SX::Set(p, _) | SX::Aug(p, ..) => {
                        if let Some(l) = root(p) {
                            cell.borrow_mut().insert(l);
                        }
                    }
                    SX::For(src, ..) => src.iter().for_each(|s| cell.borrow_mut().extend(s.vars.iter().filter(|v| **v != u32::MAX))),
                    SX::Try { handlers, .. } => cell.borrow_mut().extend(handlers.iter().filter_map(|h| h.var)),
                    SX::ParFor { reductions, .. } => cell.borrow_mut().extend(reductions.iter().map(|r| r.0)),
                    _ => {}
                }
            },
        );
    }
    out
}

/// Records value ranges of loop variables that nothing else writes, so that bounds and overflow checks can go.
pub fn range_facts(locals: &mut [Local], params: &[LocalId], b: &[TS]) {
    let mut writes = vec![0u32; locals.len()];
    params.iter().for_each(|p| writes[*p as usize] += 1);
    let mut headers: Vec<(LocalId, bool, u32)> = vec![];
    {
        let w = std::cell::RefCell::new(&mut writes);
        deep(
            b,
            &mut |e| {
                if let TX::Walrus(l, _) = e.k {
                    w.borrow_mut()[l as usize] += 1;
                }
            },
            &mut |s| match &s.k {
                SX::Set(p, _) | SX::Aug(p, ..) => {
                    if let TX::Local(l) = p.k {
                        w.borrow_mut()[l as usize] += 1;
                    }
                }
                SX::For(src, ..) => {
                    for s in src {
                        for (i, v) in s.vars.iter().enumerate() {
                            if *v == u32::MAX {
                                continue;
                            }
                            match s.kind {
                                Src::Count => headers.push((*v, const_nonneg(&s.e[0]), 61)),
                                Src::Range | Src::RevRange if i == 0 => {
                                    let up = matches!(&s.e[2].k, TX::Int(x) if *x > 0);
                                    let bits = const_bits(&s.e[0]).max(const_bits(&s.e[1])).min(61);
                                    headers.push((*v, up && const_nonneg(&s.e[0]), bits));
                                }
                                _ => w.borrow_mut()[*v as usize] += 1,
                            }
                        }
                    }
                }
                SX::ParFor { var, lo, hi, .. } => headers.push((*var, const_nonneg(lo), const_bits(lo).max(const_bits(hi)).min(61))),
                _ => {}
            },
        );
    }
    for (i, l) in locals.iter_mut().enumerate() {
        l.bits = 64;
        l.nonneg = false;
        if writes[i] == 0 && l.store == Store::Plain {
            let hs: Vec<_> = headers.iter().filter(|h| h.0 as usize == i).collect();
            if !hs.is_empty() {
                l.nonneg = hs.iter().all(|h| h.1);
                l.bits = hs.iter().map(|h| h.2).max().unwrap();
            }
        }
    }
    if !switches::off("counts") {
        for (l, bits, nonneg) in counts::counts(b, &writes) {
            let x = &mut locals[l as usize];
            if x.store == Store::Plain && headers.iter().all(|h| h.0 != l) {
                (x.bits, x.nonneg) = (bits, nonneg);
            }
        }
    }
}
fn const_nonneg(e: &TE) -> bool {
    match &e.k {
        TX::Int(v) => *v >= 0,
        TX::Op("len", _) => true,
        TX::Bin(BinOp::Add | BinOp::Mul, a, b) => const_nonneg(a) && const_nonneg(b),
        _ => false,
    }
}
fn const_bits(e: &TE) -> u32 {
    match &e.k {
        TX::Int(v) => 128 - v.unsigned_abs().leading_zeros(),
        TX::Op("len", _) => 47,
        _ => 64,
    }
}

/// The C variables that count the rounds of a loop: first value, limit, step (if it is not in the program text)
pub struct Counter {
    pub lo: String,
    pub hi: String,
    pub step: String,
    /// The limit stays the same during the loop.
    pub still: bool,
}

impl Gen<'_> {
    pub fn block(&mut self, o: &mut String, b: &[TS]) {
        self.find_counted(b);
        // only in loops, and not where other code reads and writes them: blocks, functions for the graphics card, generators
        if self.f.loops.is_empty() || self.f.loose.is_some() || self.f.card || self.f.gen || self.c.uses_threads || switches::off("early") {
            b.iter().for_each(|s| self.stmt(o, s));
        } else {
            self.block_in_order(o, b);
        }
    }

    pub fn stmt(&mut self, o: &mut String, s: &TS) {
        if let Some(run) = self.f.runs.remove(&(s as *const TS)) {
            self.stmt(o, s);
            writeln!(o, "{run}").unwrap();
            return;
        }
        if self.opt.trace && s.sp.line > 0 {
            let loc = self.loc(s.sp);
            writeln!(o, "fr_.at = {loc};").unwrap();
        }
        if let Some(m) = self.f.marks.as_mut().filter(|_| s.sp.line > 0) {
            writeln!(o, "//@{}", m.len()).unwrap();
            m.push(s.sp);
        }
        if self.f.card && !matches!(s.k, SX::While(..)) && self.looks_in(s, false) {
            o.push_str("cyg_flush(&card_);\n");
        }
        if self.f.loose.is_some() && self.chained(o, s) {
            return;
        }
        match &s.k {
            SX::Expr(TE { k: TX::Op("iter.pass", v), .. }) => self.f.pass = Some((self.ex(&v[0]), v.get(1).map_or(String::new(), |x| self.ex(x) + "; "))),
            // the place where a new generator waits: its handlers are there already
            SX::Expr(TE { k: TX::Op("iter.begin", _), .. }) => {
                self.f.yields += 1;
                self.f.begin = self.f.yields;
                self.resume(o, self.f.begin);
            }
            SX::Expr(e) => {
                if self.join_append(o, s) {
                    return;
                }
                let x = self.ex(e);
                if x != "((void)0)" {
                    writeln!(o, "{x};").unwrap();
                }
            }
            SX::Set(..) | SX::Aug(..) if self.lane_count(s).is_some() => o.push_str(&self.lane_count(s).expect("just asked")),
            SX::Set(p, v) => {
                let outer = std::mem::replace(&mut self.storing, p);
                if !self.count_pair(o, s) {
                    self.set(o, p, v);
                }
                self.storing = outer;
                self.nest_keeps(o, p);
                self.track(o, p);
            }
            SX::Aug(p, op, v) => {
                self.aug(o, p, *op, v);
                self.track(o, p);
            }
            SX::If(c, a, b) => {
                if let Some(x) = self.loose_filter(c, a, b) {
                    o.push_str(&x);
                    return;
                }
                let how = self.choice(c, a, b);
                let c = self.ex(c);
                if let ([TS { k: SX::Raise(Some(r)), sp }], true) = (&a[..], b.is_empty()) {
                    if let Some(call) = self.cold_raise(r, *sp) {
                        writeln!(o, "if (CY_UNLIKELY({c})) {call};").unwrap();
                        return;
                    }
                }
                let (mut x, mut y) = (String::new(), String::new());
                self.block(&mut x, a);
                self.block(&mut y, b);
                if let Some(both) = how.and_then(|h| self.without_jump(&h, &c, &x, &y)) {
                    o.push_str(&both);
                    return;
                }
                writeln!(o, "if ({c}) {{").unwrap();
                o.push_str(&x);
                if !b.is_empty() {
                    o.push_str("} else {\n");
                    o.push_str(&y);
                }
                o.push_str("}\n");
            }
            SX::While(c, b, _) if self.first_checked(o, s, c, b) => {}
            SX::While(c, b, e) => {
                let looks = self.f.card && self.looks_in(s, false);
                let before = o.len();
                let end = self.search_while(o, c, b, !e.is_empty());
                let end = end.map_or(String::new(), |e| format!("{e}:;\n"));
                if o.len() == before {
                    self.find_skips(c, b); // where search.rs has looked ahead already there is nothing left to skip
                }
                let held = self.hold_lists(o, s);
                let steady = self.find_inverses(o, Some(c), &[], b);
                if !self.fast_while(o, c, b, e) {
                    let mut setup = String::new();
                    let (ahead, c) = (self.look_ahead_while(&mut setup, c, b), self.ex(c));
                    let c = if looks { format!("({{ cyg_flush(&card_); {c}; }})") } else { c };
                    let (open, close) = if setup.is_empty() { ("", "") } else { ("{\n", "}\n") };
                    *o += &(open.to_string() + &setup);
                    self.loop_with(o, &format!("while ({c})"), &ahead, b, e);
                    o.push_str(close);
                }
                self.end_inverses(o, steady);
                self.let_go(o, held);
                o.push_str(&end);
            }
            SX::For(src, b, e) => {
                let held = self.hold_lists(o, s);
                self.for_stmt(o, src, b, e);
                self.let_go(o, held);
            }
            SX::Arms(arms) => {
                let end = format!("M{}", self.id());
                for a in arms {
                    let c = self.ex(&a.cond);
                    writeln!(o, "if ({c}) {{").unwrap();
                    self.block(o, &a.binds);
                    match &a.guard {
                        Some(g) => {
                            let g = self.ex(g);
                            writeln!(o, "if ({g}) {{").unwrap();
                            self.block(o, &a.body);
                            writeln!(o, "goto {end}; }}").unwrap();
                        }
                        None => {
                            self.block(o, &a.body);
                            writeln!(o, "goto {end};").unwrap();
                        }
                    }
                    o.push_str("}\n");
                }
                writeln!(o, "{end}:;").unwrap();
            }
            SX::Return(v) => self.ret(o, v.as_ref()),
            SX::Break | SX::Continue => {
                let brk = matches!(s.k, SX::Break);
                let l = self.f.loops.last().expect("inside a loop");
                let (depth, label) = (l.cleanups, l.brk.clone());
                self.unwind(o, depth);
                match (brk, label) {
                    (true, Some(l)) => writeln!(o, "goto {l};").unwrap(),
                    (true, None) => o.push_str("break;\n"),
                    _ => o.push_str("continue;\n"),
                }
            }
            SX::Raise(v) => match v {
                Some(v) => {
                    let loc = self.loc(s.sp);
                    let x = self.ex(v);
                    writeln!(o, "cy_throw((CyExc*){x}, {loc});").unwrap();
                }
                None => {
                    let e = self.f.excs.last().cloned().expect("inside except");
                    writeln!(o, "cy_throw({e}, 0);").unwrap();
                }
            },
            SX::Try { body, handlers, orelse, finally } => self.try_stmt(o, body, handlers, orelse, finally),
            SX::Yield(v) => {
                self.f.yields += 1;
                let n = self.f.yields;
                let begins = matches!(v.k, TX::Op("generator.begin", _));
                let x = if begins { String::new() } else { self.ex(v) };
                // handlers live on the C stack: take them down while suspended and set them up again afterwards
                let hs: Vec<String> = self.f.cleanups.iter().filter_map(|c| c.handler.clone()).collect();
                if begins {
                    o.push_str(BEGIN);
                } else {
                    writeln!(o, "*out = {x};").unwrap();
                }
                for h in hs.iter().rev() {
                    writeln!(o, "CY_POP({h});").unwrap();
                }
                writeln!(o, "g->state = {n}; return true;").unwrap();
                self.resume(o, n);
            }
            SX::Block(b) => self.block(o, b),
            SX::ParFor { gpu: Some(k), .. } => self.card_loop(o, s, *k),
            SX::ParFor { .. } => self.par_for(o, s, None),
        }
    }

    /// The place where a generator goes on after its `yield` number n
    fn resume(&mut self, o: &mut String, n: u32) {
        writeln!(o, "Y{n}:;").unwrap();
        for h in self.f.cleanups.iter().filter_map(|c| c.handler.as_ref()) {
            writeln!(o, "if (!CY_TRY({h})) goto H{h};").unwrap();
        }
        let pass = self.f.pass.take();
        if self.c.throws_into {
            // `yield from it` hands an exception on: it is raised where `it` waits, and what `it` does with it is its next value or its end
            let what = match pass {
                Some((it, close)) => format!("{{ CyExc* x_ = g->thrown; g->thrown = 0; const bool ends_ = {}; if (ends_ && !{it}->plain) {{ {close}}} if (ends_ || {it}->plain) bg_iter_raise(&x_); {it}->thrown = x_; }}", self.closes("x_")),
                None => "bg_iter_raise(&g->thrown);".into(),
            };
            writeln!(o, "if (CY_UNLIKELY(g->thrown != 0)) {what}").unwrap();
        }
    }

    /// Moves building and throwing an exception from local variables into a cold function of its own.
    fn cold_raise(&mut self, r: &TE, sp: Span) -> Option<String> {
        let TX::New(None, args, _) = &r.k else { return None };
        // the tests of `verified` may name lists on the stack of this function
        if self.f.gen || self.sites.check {
            return None;
        }
        let mut locals: Vec<LocalId> = vec![];
        let mut ok = true;
        fn scan(g: &Gen, e: &TE, locals: &mut Vec<LocalId>, ok: &mut bool) {
            match &e.k {
                TX::Local(l) if g.f.locals[*l as usize].store == Store::Plain && !(*l == 0 && g.f.self_ptr) && g.own_list(e).is_none() => {
                    if !locals.contains(l) {
                        locals.push(*l);
                    }
                }
                TX::Str(_) | TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::Op("nullptr", _) => {}
                TX::FStr(_) | TX::Neg(_) | TX::Num(_) | TX::Op("str" | "repr" | "len", _) => walk_expr(e, &mut |x| scan(g, x, locals, ok), &mut |_| {}),
                _ => *ok = false,
            }
        }
        args.iter().for_each(|a| scan(self, a, &mut locals, &mut ok));
        if !ok || locals.len() > 6 {
            return None;
        }
        let ps: Vec<String> = locals.iter().map(|l| { let t = self.f.locals[*l as usize].ty; format!("{} v{l}", self.cty(t)) }).collect();
        let (x, loc) = (self.ex(r), self.loc(sp));
        // functions that differ only in names, the place and the first text are shared: gcc needs 10 ms for each
        let (both, text) = canonical(&format!("{}\u{1}{{ cy_throw((CyExc*){x}, loc_); }}", ps.join(", ")));
        let (ps, body) = both.split_once('\u{1}').unwrap();
        let mut ps = ps.to_string();
        let mut call: Vec<String> = locals.iter().map(|l| format!("v{l}")).collect();
        if let Some((param, arg)) = text {
            ps += if ps.is_empty() { "" } else { ", " };
            ps += param;
            call.push(arg);
        }
        ps += if ps.is_empty() { "const CyLoc* loc_" } else { ", const CyLoc* loc_" };
        call.push(loc);
        let key = format!("({ps}) {body}");
        let n = match self.raises.get(&key) {
            Some(n) => *n,
            None => {
                let n = self.raises.len() as u32;
                writeln!(self.protos, "static CY_COLD CY_NORET void raise{n}({ps});").unwrap();
                writeln!(self.funcs, "static CY_COLD CY_NORET void raise{n}{key}").unwrap();
                self.raises.insert(key, n);
                n
            }
        };
        Some(format!("raise{n}({})", call.join(", ")))
    }

    fn set(&mut self, o: &mut String, p: &TE, v: &TE) {
        if let TX::Local(l) = p.k {
            if let Some(x) = self.set_generator(l, v) {
                return o.push_str(&x);
            }
        }
        if let TX::Field(b, k, _) = &p.k {
            if let Some(n) = self.field_inside(b.ty, *k) {
                return self.build_inside(o, p, v, n);
            }
            if self.field_header(b.ty, *k) {
                // the value first, then the object, as in Python
                let x = if self.empty_header(b.ty, *k, v) { String::new() } else { self.ex(v) };
                let f = self.place(p);
                let s = self.header_replace(b.ty, *k, &f, &x);
                writeln!(o, "{s}").unwrap();
                return;
            }
        }
        match self.own_list(p) {
            Some(room) => self.set_own(o, p, room, v),
            None => if !self.set_lone(o, p, v) { self.set_plain(o, p, v) },
        }
        if let TX::Local(l) = p.k {
            let m = self.mark(l);
            if !m.is_empty() {
                writeln!(o, "{m}").unwrap();
            }
        }
    }
    /// `p = v`: must the value be known before the place is looked for? Python has this order, and C none: it shows when the place calls something that
    /// changes what the value reads (`pool.new().n = pool.count`), and when both raise.
    fn value_first(&self, p: &TE, v: &TE) -> bool {
        let (mut place, mut raises, mut root) = (0, false, p);
        walk_expr(p, &mut |x| (place, raises) = (place.max(self.eff(x)), raises || self.may_raise(x)), &mut |_| {});
        while let TX::Field(b, ..) | TX::Unwrap(b, false) | TX::TupleGet(b, _) = &root.k {
            root = b;
        }
        if let TX::Index(l, i) = &root.k {
            raises &= self.may_raise(l) || self.may_raise(i) || !(self.nest_has(i) || self.is_sure(root));
        }
        match self.eff(v) {
            0 => place == 2 && exprs::has_walrus(p),
            1 => place == 2 || raises && self.may_raise(v),
            _ => true,
        }
    }
    pub(super) fn set_plain(&mut self, o: &mut String, p: &TE, v: &TE) {
        if let TX::Field(b, k, _) = &p.k {
            if let Some(n) = self.field_inside(b.ty, *k) {
                return self.build_inside(o, p, v, n);
            }
        }
        if matches!(self.k(p.ty), TyK::Unit | TyK::Never) {
            let x = self.ex(v);
            writeln!(o, "{x};").unwrap();
            return;
        }
        if self.late_set(o, p, v) {
            return;
        }
        if self.set_congruent(o, p, v) {
            return;
        }
        if let TX::Global { id, .. } = p.k {
            if self.c.globals[id as usize].needs_flag {
                let x = self.ex(v);
                writeln!(o, "g{id} = {x}; set_g{id} = true;").unwrap();
                return;
            }
        }
        if let TX::Index(b, i) = &p.k {
            match self.k(b.ty) {
                TyK::Dict(k, val) => {
                    if self.count_up(o, p, v, None) {
                        return;
                    }
                    // Python order: value first, then container and key
                    let (vt, kt, bt) = (self.cty(val), self.cty(k), self.cty(b.ty));
                    let n = self.tname(b.ty);
                    let (x, bx, ix) = (self.ex(v), self.ex(b), self.ex(i));
                    // d[(n := 1)] = n stores the old n
                    if self.eff(v) == 0 && !exprs::has_walrus(b) && !exprs::has_walrus(i) {
                        writeln!(o, "{{ {bt} d_ = {bx}; {kt} k_ = {ix}; {n}_set(d_, k_, {x}); }}").unwrap();
                    } else {
                        let t = self.tmp();
                        writeln!(o, "{{ {vt} {t} = {x}; {bt} d{t} = {bx}; {kt} k{t} = {ix}; {n}_set(d{t}, k{t}, {t}); }}").unwrap();
                    }
                    return;
                }
                TyK::List(t) => {
                    let ct = self.cty(t);
                    let x = self.ex(v);
                    let pl = self.place(p);
                    if self.eff(v) == 0 && !exprs::has_walrus(b) && !exprs::has_walrus(i) {
                        writeln!(o, "{pl} = {x};").unwrap();
                    } else {
                        let t = self.tmp();
                        writeln!(o, "{{ {ct} {t} = {x}; {pl} = {t}; }}").unwrap();
                    }
                    return;
                }
                _ => {}
            }
        }
        let room = if let TX::Local(l) = p.k { self.room_for(l, v) } else { None };
        let x = room.or_else(|| self.appended(p, v)).unwrap_or_else(|| self.ex(v));
        let pl = self.place(p);
        if matches!(p.k, TX::Local(_) | TX::Global { .. }) || !self.value_first(p, v) {
            writeln!(o, "{pl} = {x};").unwrap();
        } else {
            let t = self.tmp();
            let ct = self.cty(p.ty);
            writeln!(o, "{{ {ct} {t} = {x}; {pl} = {t}; }}").unwrap();
        }
    }

    /// `d[k] = d.get(k, x) op y` looks the key up once. The new value also goes to `other`.
    fn count_up(&mut self, o: &mut String, p: &TE, v: &TE, other: Option<&TE>) -> bool {
        let Some((d, k, op, l, r, a)) = self.count_parts(p, v) else { return false };
        let (n, vt, find) = (self.tname(d.ty), self.cty(p.ty), self.finder(k));
        let (dx, kx, x, y) = (self.ex(d), self.ex(k), self.ex(a), self.ex(r));
        let t = self.tmp();
        let also = other.map(|n| format!(" {} = *{t};", self.place(n))).unwrap_or_default();
        let hit = self.bin_text(op, v.ty, &format!("(*{t})"), l.ty, None, &y, r.ty, Some(r), v.sp);
        let miss = self.bin_text(op, v.ty, &x, l.ty, Some(a), &y, r.ty, Some(r), v.sp);
        if find == "find" && self.starts_quietly(k, op, a, r) {
            writeln!(o, "{{ bool n{t}; {vt}* {t} = {n}_slot({dx}, {kx}, &n{t}); if (n{t}) *{t} = {miss}; else *{t} = {hit};{also} }}").unwrap();
        } else {
            writeln!(o, "{{ {vt}* {t} = {n}_{find}({dx}, {kx}); if ({t}) *{t} = {hit}; else {n}_set({dx}, {kx}, {miss}); }}").unwrap();
        }
        true
    }
    /// The key may get its place in the table before the first value for it is known: `a op r` cannot fail and does not look at the table, and neither do the
    /// methods of the key.
    fn starts_quietly(&self, k: &TE, op: BinOp, a: &TE, r: &TE) -> bool {
        use super::exprs::const_val;
        if switches::off("once") || !matches!(self.k(k.ty), TyK::Int(_) | TyK::Bool | TyK::Str) {
            return false;
        }
        match (op, const_val(a), const_val(r)) {
            (BinOp::Add, Some(x), Some(y)) => (0..100).contains(&x) && (0..=100).contains(&(x + y)),
            (BinOp::Add, Some(0), None) => matches!(r.k, TX::Local(_)) && matches!(self.k(r.ty), TyK::Int(_)) && self.c.t.sh(r.ty) == self.c.t.sh(a.ty),
            _ => false,
        }
    }
    /// `n = d.get(k, x) op y`, followed by `d[k] = n`, for variables d, k and n: one look-up, too. The second statement then has nothing left to do.
    fn counted_twice(&self, s: &TS, next: &TS) -> bool {
        let (SX::Set(n, v), SX::Set(p, w)) = (&s.k, &next.k) else { return false };
        let (TX::Local(l), TX::Local(m), TX::Index(d, k)) = (&n.k, &w.k, &p.k) else { return false };
        let (TX::Local(dl), TX::Local(kl)) = (&d.k, &k.k) else { return false };
        let x = &self.f.locals[*l as usize];
        let plain = x.store == Store::Plain && !x.flag && !self.f.esc.contains(l) && !self.by_ref.contains(&(self.f.inst, *l));
        if l != m || dl == l || kl == l || !plain || self.opt.trace || self.f.loose.is_some() || self.c.t.sh(n.ty) != self.c.t.sh(p.ty) || !matches!(self.k(d.ty), TyK::Dict(..)) {
            return false;
        }
        self.count_parts(p, v).is_some_and(|(_, k, op, _, r, a)| self.finder(k) == "find" && self.starts_quietly(k, op, a, r))
    }
    /// Finds the pairs of such statements in a block, before their code is made.
    fn find_counted(&mut self, b: &[TS]) {
        for w in b.windows(2) {
            if self.counted_twice(&w[0], &w[1]) {
                self.f.counted.insert(&w[0], true);
                self.f.counted.insert(&w[1], false);
            }
        }
    }
    /// Code for the first statement of such a pair, none for the second one
    fn count_pair(&mut self, o: &mut String, s: &TS) -> bool {
        let Some(first) = self.f.counted.get(&(s as *const TS)) else { return false };
        if *first {
            let SX::Set(n, v) = &s.k else { unreachable!("a pair") };
            let TX::Bin(_, l, _) = &v.k else { unreachable!("a pair") };
            let TX::Op(_, a) = &l.k else { unreachable!("a pair") };
            let p = TE { k: TX::Index(Box::new(a[0].clone()), Box::new(a[1].clone())), ty: n.ty, sp: s.sp };
            let done = self.count_up(o, &p, v, Some(n));
            debug_assert!(done, "a pair");
        }
        true
    }
    /// The parts of such a statement: d, k, op, the call of get(), y and x
    #[allow(clippy::type_complexity)]
    pub(super) fn count_parts<'t>(&self, p: &'t TE, v: &'t TE) -> Option<(&'t TE, &'t TE, BinOp, &'t TE, &'t TE, &'t TE)> {
        fn key(e: &TE) -> Option<String> {
            Some(match &e.k {
                TX::Local(l) => format!("v{l}"),
                TX::Global { id, checked: false } => format!("g{id}"),
                TX::Str(s) => format!("{s:?}"),
                TX::Int(v) => format!("{v}"),
                // counts[token.text], self.counts[word]
                TX::Field(b, i, _) => format!("{}.{i}", key(b)?),
                TX::TupleGet(b, i) => format!("{}:{i}", key(b)?),
                // counts[text[i:i + k]]
                TX::Slice(b, [Some(i), Some(j), None]) if matches!((&b.k, &i.k), (TX::Local(_), TX::Local(_))) => format!("{}[{}:{}]", key(b)?, key(i)?, match &j.k {
                    TX::Bin(BinOp::Add, x, y) if matches!((&x.k, &y.k), (TX::Local(_) | TX::Int(_), TX::Local(_) | TX::Int(_))) => format!("{}+{}", key(x)?, key(y)?),
                    TX::Local(_) => key(j)?,
                    _ => return None,
                }),
                _ => return None,
            })
        }
        let (TX::Index(d, k), TX::Bin(op, l, r)) = (&p.k, &v.k) else { return None };
        let TX::Op("dict.get_or", a) = &l.k else { return None };
        let plain = |g: &Self, e: &TE| !matches!(e.k, TX::Field(..) | TX::TupleGet(..)) || g.harmless(e);
        let same = key(d).is_some() && key(k).is_some() && key(d) == key(&a[0]) && key(k) == key(&a[1]) && plain(self, d) && plain(self, k);
        if !same || self.eff(r) > 0 || self.eff(&a[2]) > 0 || self.c.t.sh(l.ty) != self.c.t.sh(p.ty) || self.c.t.sh(v.ty) != self.c.t.sh(p.ty) {
            return None;
        }
        // a slice of a list may meet methods of its elements
        if matches!(k.k, TX::Slice(..)) && self.finder(&a[1]) != "seek" {
            return None;
        }
        Some((d, &a[1], *op, l, r, &a[2]))
    }

    fn aug(&mut self, o: &mut String, p: &TE, op: BinOp, v: &TE) {
        let ct = self.cty(p.ty);
        let vt = self.cty(v.ty);
        let x = self.ex(v);
        let (r, q) = (self.tmp(), self.tmp());
        // a path that can be written twice: gcc knows which fields such a write does not touch, but not of a write through a pointer to a number
        if self.eff(v) < 2 && self.f.loose.is_none() && matches!(p.k, TX::Field(..)) {
            let path = self.place(p);
            if path.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '>' | '.')) {
                self.f.sure = self.aug_sure(p);
                let res = self.bin_text(op, p.ty, &te_raw(&path, p), p.ty, None, &r, v.ty, Some(v), p.sp);
                writeln!(o, "{{ {vt} {r} = {x}; {path} = {res}; }}").unwrap();
                return;
            }
        }
        let ptr = match &p.k {
            TX::Index(b, i) if matches!(self.k(b.ty), TyK::Dict(..)) => {
                let n = self.tname(b.ty);
                let (bx, ix) = (self.ex(b), self.ex(i));
                let loc = self.loc(p.sp);
                format!("({{ {ct}* e_ = {n}_{}({bx}, {ix}); if (CY_UNLIKELY(!e_)) {n}_get({bx}, {ix}, {loc}); e_; }})", self.finder(i))
            }
            _ => format!("&{}", self.place(p)),
        };
        let mut l = te_raw(&format!("(*{q})"), p);
        if self.f.loose.is_some() && self.k(p.ty) == TyK::Int(IntK::I64) && matches!(op, BinOp::Add | BinOp::Sub | BinOp::Mul) {
            l = self.loose_old(&l);
        }
        self.f.sure = self.aug_sure(p);
        let res = self.bin_text(op, p.ty, &l, p.ty, None, &r, v.ty, Some(v), p.sp);
        if self.eff(v) < 2 {
            if self.may_raise(v) {
                writeln!(o, "{{ {ct}* {q} = {ptr}; {vt} {r} = {x}; *{q} = {res}; }}").unwrap();
            } else {
                writeln!(o, "{{ {vt} {r} = {x}; {ct}* {q} = {ptr}; *{q} = {res}; }}").unwrap();
            }
        } else {
            // the operand runs arbitrary code: read the old value first, find the place again afterwards
            let old = self.tmp();
            let res = self.bin_text(op, p.ty, &old, p.ty, None, &r, v.ty, Some(v), p.sp);
            writeln!(o, "{{ {ct} {old} = *{ptr}; {vt} {r} = {x}; {ct} {q}v = {res}; *{ptr} = {q}v; }}").unwrap();
        }
    }

    /// Runs cleanups above `depth`, innermost first.
    fn unwind(&mut self, o: &mut String, depth: usize) {
        let mut taken = vec![];
        while self.f.cleanups.len() > depth {
            let c = self.f.cleanups.pop().unwrap();
            o.push_str(c.region.as_deref().unwrap_or(""));
            if let Some(h) = &c.handler {
                writeln!(o, "CY_POP({h});").unwrap();
            }
            if let Some(f) = &c.finally {
                let f = f.clone();
                let loops = std::mem::take(&mut self.f.loops);
                o.push_str("{\n");
                self.block(o, &f);
                o.push_str("}\n");
                self.f.loops = loops;
            }
            taken.push(c);
        }
        while let Some(c) = taken.pop() {
            self.f.cleanups.push(c);
        }
    }

    fn ret(&mut self, o: &mut String, v: Option<&TE>) {
        if self.f.gen {
            self.unwind(o, 0);
            o.push_str("goto YE;\n");
            return;
        }
        match v {
            None => {
                self.unwind(o, 0);
                o.push_str("return;\n");
            }
            Some(v) => {
                if matches!(self.f.sums, super::tails::Sums::Loop(_)) {
                    return self.ret_sum(o, v);
                }
                self.learn_room(o, v);
                let x = self.last_decode(v).unwrap_or_else(|| self.ex(v));
                if self.f.cleanups.is_empty() {
                    writeln!(o, "return {};", self.to_ret(v.ty, &x)).unwrap();
                } else {
                    let t = self.tmp();
                    let ct = self.cty(v.ty);
                    writeln!(o, "{{ {ct} {t} = {x}; CY_ESC({t});").unwrap();
                    self.unwind(o, 0);
                    writeln!(o, "return {}; }}", self.to_ret(v.ty, &t)).unwrap();
                }
            }
        }
    }

    /// `head { pre body }` with optional else block; `break` skips the else block.
    pub fn loop_with(&mut self, o: &mut String, head: &str, pre: &str, b: &[TS], e: &[TS]) {
        if e.is_empty() && self.largest_loop(o, head, pre, b) {
            return;
        }
        let under = self.rounds_under(o, head, pre, b).map(|(front, skip)| {
            o.push_str(&front);
            skip + pre
        });
        let pre = under.as_deref().unwrap_or(pre);
        let brk = if e.is_empty() { None } else { Some(format!("X{}", self.id())) };
        let other = self.f.leave.as_ref().filter(|l| l.0 == b.as_ptr() && brk.is_none()).map(|l| l.1.clone());
        self.rounds_with(o, head, pre, b, b, brk.clone().or(other));
        if let Some(l) = brk {
            self.block(o, e);
            writeln!(o, "{l}:;").unwrap();
        }
    }

    /// The loop itself. `b` are its statements, of which only `part` is written; `brk`: where a `break` goes
    pub fn rounds_with(&mut self, o: &mut String, head: &str, pre: &str, b: &[TS], part: &[TS], brk: Option<String>) {
        self.f.loops.push(LoopLabel { cleanups: self.f.cleanups.len(), brk });
        // a round without a head is a piece of text for turns.rs, which looks for calls in it
        let sweep = if head.is_empty() { None } else { self.sweep(b) };
        sweep.iter().for_each(|s| o.push_str(&s.0));
        writeln!(o, "{head} {{").unwrap();
        sweep.iter().for_each(|s| o.push_str(&s.1));
        o.push_str(pre);
        let drops = self.drop_own(b);
        let region = self.region(o, b.as_ptr() as usize, &drops);
        if region.is_some() {
            self.f.cleanups.push(Cleanup { handler: None, finally: None, region: region.clone() });
        }
        self.block(o, part);
        if let Some(leave) = region {
            self.f.cleanups.pop();
            o.push_str(&leave);
        }
        o.push_str("}\n");
        self.f.loops.pop();
    }

    pub fn for_stmt(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], e: &[TS]) {
        self.find_views(srcs, b);
        let steady = self.find_inverses(o, None, srcs, b);
        self.for_loop(o, srcs, b, e);
        self.end_inverses(o, steady);
    }
    pub(super) fn for_loop(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], e: &[TS]) {
        // variables whose use is checked at run time get their value here
        let marks: String = srcs.iter().flat_map(|s| s.vars.iter()).filter(|v| **v != u32::MAX).map(|v| self.mark(*v)).collect();
        if e.is_empty() && self.linear_rounds(o, srcs, b) { return; }
        let front = self.linear_front(srcs, b);
        if let ([s], true) = (srcs, e.is_empty() && marks.is_empty()) {
            if let Some(kernel) = self.row_product(s, b).or_else(|| self.many_sums(s, b)) {
                o.push_str(&kernel);
                self.f.rows += 1;
                self.for_loop(o, srcs, b, e);
                self.f.rows -= 1;
                o.push_str("}\n}\n");
                return;
            }
        }
        if front.is_none() && (self.shared_loop(o, srcs, b, e) || self.masked(o, srcs, b, e)) {
            return;
        }
        // lists that stay as they are while the loop walks over them
        let outer = self.f.still.len();
        let mut sets = HashSet::new();
        ranges::assigned(b, &mut |l| {
            sets.insert(l);
        });
        let sets = std::mem::replace(&mut self.f.loop_sets, sets);
        let runs = srcs.iter().any(|s| self.runs_code(s)) || self.busy_sources(srcs);
        for s in srcs {
            if let (Src::List, false, false) = (s.kind, self.f.gen, runs) {
                let stays = self.stays(&s.e[0], b);
                self.f.still.extend(stays.map(|gc| (s as *const LoopSrc, gc)));
            }
        }
        self.f.front = front;
        if self.f.front.is_some() || !(marks.is_empty() && (e.is_empty() && self.lane_loop(o, srcs, b) || e.is_empty() && self.sum_loop(o, srcs, b) || self.table_loop(o, srcs, b, e) || self.fast_nest(o, srcs, b, e))) {
            self.any_loop(o, srcs, b, e, &marks);
        }
        self.f.still.truncate(outer);
        self.f.loop_sets = sets;
    }
    /// A loop inside of the body of a parallel loop, 64 rounds side by side and the rest one by one, see apart.rs
    fn lane_loop(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS]) -> bool {
        let [s] = srcs else { return false };
        let (true, Some(v)) = (self.f.side, self.counting(s)) else { return false };
        // (whether two lists of lists share rows is asked by lanes_before alone)
        let Some(apart) = self.promised(v, b) else { return false };
        let after = self.used_outside(b, &apart.sets);
        let Some(lanes) = self.find_lanes(v, b, after, false) else { return false };
        let begin = o.len();
        o.push_str("{\n");
        let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
        let c = self.source(o, s, &mut conds, &mut pre, &mut steps).expect("the counter of a range");
        let Some(text) = self.write_lanes(v, &c.lo, &lanes) else {
            o.truncate(begin);
            return false;
        };
        let n = self.id();
        // the last round of the ordinary loop sets the variables as they are after it
        writeln!(o, "if (!c->serial_) {{ const i64 e{n} = {}{};\n{}}}", c.hi, if after { " - 1" } else { "" }, Self::lane_blocks(&text, &c.lo, &format!("e{n}"), lanes.side())).unwrap();
        if !self.wrapped_loop(o, srcs, &conds, &steps, &pre, b, &[]) { self.loop_with(o, &format!("for (; {}; {})", conds.join(" && "), steps.join(", ")), &pre, b, &[]); }
        o.push_str("}\n");
        true
    }
    pub fn any_loop(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], e: &[TS], marks: &str) {
        let front = self.f.front.take();
        if front.is_none() && marks.is_empty() && self.row_loops(o, srcs, b, e) {
            return;
        }
        o.push_str("{\n");
        let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
        let idle = if e.is_empty() && marks.is_empty() { self.idle_chars(srcs, b) } else { None };
        let mut counts = vec![];
        let outer = std::mem::take(&mut self.f.sizes_read);
        for (k, s) in srcs.iter().enumerate() {
            let from = pre.len();
            self.source(o, s, &mut conds, &mut pre, &mut steps);
            if srcs[k + 1..].iter().any(|s| self.runs_code(s)) { self.take_first(o, s, &mut conds, &mut pre, from); }
            if let (Some(_), Src::Count) = (idle, s.kind) {
                let v = s.vars.first().filter(|v| **v != u32::MAX).map(|v| self.var(*v));
                counts.extend(self.f.counter.take().map(|c| (c, v)));
            }
        }
        // zip(d, learn(d)): what was put into d before the first round is no change during the loop
        self.read_sizes(o, srcs, outer);
        if let Some(f) = front { self.linear_write(o, f, &conds, &pre); }
        self.presize(o, srcs, b, &conds);
        self.fill_few(o, srcs, b, &conds, &pre);
        let cond = if conds.is_empty() { "1".to_string() } else { conds.join(" && ") };
        let ahead = self.look_ahead(o, srcs, &conds, &pre, &steps, b);
        pre += marks;
        let before = o.len();
        self.search_for(o, srcs, &conds, &pre, &steps, b);
        // where search.rs has looked ahead already there is nothing left to skip
        if let (Some(class), Some(walk), true) = (idle, self.f.walk.take(), o.len() == before) {
            let s = srcs.iter().find(|s| s.kind == Src::Str).expect("the text");
            let ch = self.var(s.vars[0]);
            pre.insert_str(0, &self.idle_run(class, &ch, &walk, &counts));
        }
        let many = marks.is_empty() && self.remainder_sum(o, srcs, &conds, &steps, &pre, b, e);
        self.blocks(o, srcs, &conds, &pre, &steps, b);
        if marks.is_empty() { self.in_turns(o, srcs, &conds, &pre, &steps, b, e); }
        let head = format!("{}for (; {cond}; {})", self.unrolled(srcs, b), steps.join(", "));
        if marks.is_empty() { self.lanes_before(o, srcs, &conds, &pre, b, e); }
        pre += &ahead;
        if !(self.f.side && self.wrapped_loop(o, srcs, &conds, &steps, &pre, b, e)) { self.loop_with(o, &head, &pre, b, e); }
        o.push_str(if many { "}\n}\n" } else { "}\n" });
    }

    /// `d[k] = v` with variables only and texts as keys, as all of a body: runs no code of the program and changes nothing but d
    pub fn fills_dict<'a>(&self, b: &'a [TS]) -> Option<(&'a TE, &'a TE, &'a TE)> {
        let [TS { k: SX::Set(TE { k: TX::Index(d, key), .. }, val), .. }] = b else { return None };
        let (TX::Local(_), TX::Local(_), TX::Local(_), TyK::Dict(k, _)) = (&d.k, &key.k, &val.k, self.k(d.ty)) else { return None };
        (self.c.t.sh(k) == STR).then_some((&**d, &**key, val))
    }
    /// `for k, v in zip(names, values): d[k] = v` with nothing else in the loop, and so `dict(zip(names, values))`: a few texts are put into a
    /// new dict in one go (`fill` of textkey.h), and no round is left for the loop.
    fn fill_few(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], conds: &[String], pre: &str) {
        let ([p, q], Some((d, key, val)), [_, _]) = (srcs, self.fills_dict(b), conds) else { return };
        let (TX::Local(dict), TX::Local(key), TX::Local(val), TyK::Dict(kt, vt)) = (&d.k, &key.k, &val.k, self.k(d.ty)) else { return };
        if self.f.gen || self.f.card || self.f.side || key == val || dict == key || dict == val || p.kind != Src::List || q.kind != Src::List {
            return;
        }
        let is_list_of = |s: &LoopSrc, l: LocalId, t: Ty| s.vars == [l] && matches!(self.k(s.e[0].ty), TyK::List(x) if self.c.t.sh(x) == self.c.t.sh(t));
        if !(is_list_of(p, *key, kt) && is_list_of(q, *val, vt) || is_list_of(q, *key, kt) && is_list_of(p, *val, vt)) {
            return;
        }
        let (dv, kv, vv) = (self.var(*dict), self.var(*key), self.var(*val));
        // the element that the first round takes; data of constants may have another type
        let first = |v: &str| {
            let x = pre.lines().find_map(|l| l.strip_prefix(v)?.strip_prefix(" = ")?.strip_suffix(';'))?;
            let own = x.strip_prefix('d').is_some_and(|r| r.trim_start_matches(|c: char| c.is_ascii_digit()).starts_with('['));
            (x.ends_with(']') && (own || x.contains("->data["))).then(|| x.to_string())
        };
        let (Some(k), Some(v), true) = (first(&kv), first(&vv), pre.lines().count() == 2) else { return };
        let (Some((i, n)), Some((j, m))) = (conds[0].split_once(" < "), conds[1].split_once(" < ")) else { return };
        let (id, name, kc, vc) = (self.id(), self.tname(d.ty), self.cty(kt), self.cty(vt));
        writeln!(o, "{{ i64 few{id} = {n} - {i}; if ({m} - {j} < few{id}) few{id} = {m} - {j}; if (few{id} > 0 && few{id} <= CY_FEW) {{ {kc} const* names{id} = &{k}; {vc} const* vals{id} = &{v};").unwrap();
        writeln!(o, "if ({name}_fill({dv}, names{id}, vals{id}, few{id})) {{ {kv} = names{id}[few{id} - 1]; {vv} = vals{id}[few{id} - 1]; {i} += few{id}; {j} += few{id}; }} }} }}").unwrap();
    }

    /// `for x in range(n) or list: out.append(...)` with nothing else in the loop: a new list gets its final size at once.
    pub fn presize(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], conds: &[String]) {
        let ([s], [TS { k: SX::Expr(TE { k: TX::Op("list.append", a), .. }), .. }], [cond]) = (srcs, b, conds) else { return };
        // of a text the number of bytes is known, which are not fewer than its characters
        let step_one = matches!(s.kind, Src::List | Src::Str) || (s.kind == Src::Range && matches!(s.e.get(2).map(|e| &e.k), Some(TX::Int(1))));
        if let (true, TX::Local(l), Some((lo, hi))) = (step_one, &a[0].k, cond.split_once(" < ")) {
            if s.vars.contains(l) || self.is_joined(*l) {
                return; // for row in rows: row.append(x)
            }
            let (v, n, c) = (self.var(*l), self.tname(a[0].ty), format!("n{}", self.id()));
            let reserve = if self.fills_own(&a[0]) { "spare" } else { "reserve" };
            // as many as the list has that it is made from; a range may be longer than what the loop reaches before an exception ends it
            let room = if s.kind == Src::List { c.clone() } else { format!("({c} < (1 << 27) / (i64)sizeof(*{v}->data) ? {c} : (1 << 27) / (i64)sizeof(*{v}->data))") };
            writeln!(o, "{{ const i64 {c} = {hi} - {lo}; if ({c} > CY_CAP({v}) && CY_LEN({v}) == 0) {n}_{reserve}({v}, {room}); }}").unwrap();
            self.look_again(o, *l);
        }
    }

    /// `s.split()` or `s.split(",")` over all of s, in a function that keeps its variables on the stack: s and the separator (-1: white space)
    fn split_source<'a>(&self, e: &'a TE) -> Option<(&'a TE, i32)> {
        let TX::Op("str.split", v) = &e.k else { return None };
        let [s, sep, max] = &v[..] else { return None };
        if self.f.gen || self.f.card || switches::off("split") || super::exprs::const_val(max) != Some(-1) {
            return None;
        }
        let sep = if let TX::Some(x) = &sep.k { x } else { sep };
        match &sep.k {
            TX::None => Some((s, -1)),
            TX::Str(c) if c.len() == 1 && c.is_ascii() => Some((s, c.as_bytes()[0] as i32)),
            _ => None,
        }
    }
    /// Does the program run code of its own, or another thread, when this source of a loop gives its next value?
    pub fn runs_code(&self, s: &LoopSrc) -> bool { matches!(s.kind, Src::Iter | Src::Chan) || s.kind == Src::File && self.other_code }
    /// May an expression behind the first one in the head of a loop change what the first one has given, as in zip(xs, grow(xs))? Then length and place of a list are not known yet
    /// when the code for it is written.
    pub fn busy_sources(&self, srcs: &[LoopSrc]) -> bool { srcs.iter().flat_map(|s| &s.e).skip(1).any(|e| self.eff(e) >= 2) }
    /// `for x, y in zip(xs, numbers()):` takes x before the generator runs, which may change xs; and when the generator is at its end, x keeps the
    /// value of the round before. So the values that `source` has written behind `from` go into variables of their own as the last part of its condition.
    fn take_first(&mut self, o: &mut String, s: &LoopSrc, conds: &mut Vec<String>, pre: &mut String, from: usize) {
        if !matches!(s.kind, Src::List | Src::RevList | Src::DictKeys | Src::DictVals | Src::DictItems | Src::Set) { return; }
        let text = pre.split_off(from);
        let mut now = String::new();
        for line in text.lines() {
            let found = s.vars.iter().filter(|v| **v != u32::MAX).find_map(|v| {
                let x = line.strip_prefix(&self.var(*v))?.strip_prefix(" = ")?.strip_suffix(';')?;
                Some((*v, x.to_string()))
            });
            let Some((v, x)) = found else {
                writeln!(pre, "{line}").unwrap();
                continue;
            };
            let h = self.blank(o, self.f.locals[v as usize].ty);
            write!(now, "{h} = {x}; ").unwrap();
            writeln!(pre, "{} = {h};", self.var(v)).unwrap();
        }
        if !now.is_empty() { conds.push(format!("({{ {now}true; }})")); }
    }
    /// A hidden variable of this type without a value of the program
    fn blank(&mut self, o: &mut String, t: Ty) -> String {
        let ct = self.cty(t);
        if self.f.gen {
            let n = format!("h{}", self.id());
            self.f.frame.push((ct, n.clone(), Some(t)));
            format!("g->{n}")
        } else {
            let z = if self.zero(t) == "0" { "0" } else { "{0}" };
            self.hidden(o, &ct, Some(t), z)
        }
    }
    /// Writes what comes in front of a loop. Returns the names of its counter and limit, if it has some. See `source`, which adds what a shared
    /// loop needs.
    pub fn plain_source(&mut self, o: &mut String, s: &LoopSrc, conds: &mut Vec<String>, pre: &mut String, steps: &mut Vec<String>) -> Option<Counter> {
        let sp = s.e[0].sp;
        let var = |g: &mut Self, k: usize| -> Option<String> {
            let v = *s.vars.get(k)?;
            if v == u32::MAX { None } else { Some(g.var(v)) }
        };
        match s.kind {
            Src::Count => {
                let x = self.ex(&s.e[0]);
                let i = self.hidden(o, "i64", None, &x);
                if self.bits(&s.e[0]) > 61 {
                    let loc = self.loc(sp);
                    writeln!(o, "if (CY_UNLIKELY({i} > CY_RANGE_MAX || {i} < -CY_RANGE_MAX)) cy_fail_overflow({loc});").unwrap();
                }
                if let Some(v) = var(self, 0) {
                    writeln!(pre, "{v} = {i};").unwrap();
                }
                steps.push(format!("{i}++"));
                self.f.counter = Some(i.clone());
                return Some(Counter { lo: i, hi: String::new(), step: String::new(), still: true });
            }
            Src::Range | Src::RevRange => {
                let step = match &s.e[2].k {
                    TX::Int(v) => Some(*v as i64),
                    _ => None,
                };
                let (a, b, c) = (self.ex(&s.e[0]), self.ex(&s.e[1]), self.ex(&s.e[2]));
                let lo = self.hidden(o, "i64", None, &a);
                let hi = self.hidden(o, "i64", None, &b);
                let loc = self.loc(sp);
                if (self.bits(&s.e[0]) > 61 || self.bits(&s.e[1]) > 61) && !self.nest_knows(s) {
                    writeln!(o, "if (CY_UNLIKELY({hi} > CY_RANGE_MAX || {lo} < -CY_RANGE_MAX || {hi} < -CY_RANGE_MAX || {lo} > CY_RANGE_MAX)) cy_fail_overflow({loc});").unwrap();
                }
                if s.kind == Src::RevRange {
                    // normalise to a count down over the same values
                    let st = self.hidden(o, "i64", None, &c);
                    if step.is_none_or(|k| k == 0) {
                        writeln!(o, "if (CY_UNLIKELY({st} == 0)) cy_raise(CY_E_VALUE, {loc}, \"range() arg 3 must not be zero\");").unwrap();
                    }
                    let n = self.hidden(o, "i64", None, &format!("bg_range_len({lo}, {hi}, {st})"));
                    let i = self.hidden(o, "i64", None, &format!("{lo} + ({n} - 1) * {st}"));
                    conds.push(format!("{n} > 0"));
                    if let Some(v) = var(self, 0) {
                        writeln!(pre, "{v} = {i};").unwrap();
                    }
                    steps.push(format!("{i} -= {st}, {n}--"));
                    return Some(Counter { lo, hi, step: st, still: true });
                }
                let mut by = String::new();
                if let Some(v) = var(self, 0) {
                    writeln!(pre, "{v} = {lo};").unwrap();
                }
                match step {
                    Some(1) => {
                        conds.push(format!("{lo} < {hi}"));
                        steps.push(format!("{lo}++"));
                    }
                    // (a step that is known to be 0 goes the way of an unknown one, and raises)
                    Some(k) if k != 0 && k.unsigned_abs() < 1 << 61 => {
                        conds.push(format!("{lo} {} {hi}", if k > 0 { "<" } else { ">" }));
                        steps.push(format!("{lo} += {k}"));
                    }
                    _ => {
                        let st = self.hidden(o, "i64", None, &c);
                        writeln!(o, "if (CY_UNLIKELY({st} == 0)) cy_raise(CY_E_VALUE, {loc}, \"range() arg 3 must not be zero\");").unwrap();
                        writeln!(o, "if ({st} > CY_RANGE_MAX) {st} = CY_RANGE_MAX; if ({st} < -CY_RANGE_MAX) {st} = -CY_RANGE_MAX;").unwrap();
                        conds.push(format!("({st} > 0 ? {lo} < {hi} : {lo} > {hi})"));
                        steps.push(format!("{lo} += {st}"));
                        by = st;
                    }
                }
                return Some(Counter { lo, hi, step: by, still: true });
            }
            Src::List | Src::RevList => {
                if s.kind == Src::List {
                    if let Some((len, data)) = self.constant_source(o, &s.e[0]) {
                        let i = self.hidden(o, "i64", None, "0");
                        conds.push(format!("{i} < {len}"));
                        if let Some(v) = var(self, 0) {
                            writeln!(pre, "{v} = {data}[{i}];").unwrap();
                        }
                        steps.push(format!("{i}++"));
                        return None;
                    }
                    if let Some((text, c)) = self.split_source(&s.e[0]) {
                        // for word in text.split(): no list of all words
                        let x = self.ex(text);
                        let h = format!("sp{}", self.id());
                        writeln!(o, "CySplit {h}; cy_split_start(&{h}, {x}, {c});").unwrap();
                        conds.push(format!("({h}.k != {h}.n || cy_split_more(&{h}))"));
                        if let Some(v) = var(self, 0) {
                            writeln!(pre, "{v} = {h}.w[{h}.k];").unwrap();
                        }
                        steps.push(format!("{h}.k++"));
                        return None;
                    }
                }
                let x = var(self, 0);
                if self.view_source(o, s, x, conds, pre, steps) {
                    return None;
                }
                // for x in t with a tuple t: the checker takes it aside and makes a list of its parts
                let (first, items) = match &s.e[0].k {
                    TX::Block(b, r) if matches!(r.k, TX::List(_)) => (&b[..], &**r),
                    _ => (&[][..], &s.e[0]),
                };
                if let (Src::List, TX::List(v), TyK::List(t), false) = (s.kind, &items.k, self.k(items.ty), self.f.gen) {
                    // for x in (a, b, c): nobody else sees this list, so it stays on the stack
                    if (1..=64).contains(&v.len()) && !matches!(self.k(t), TyK::Unit | TyK::Never) && self.home_of(items).is_none() {
                        self.block(o, first);
                        let (ct, a) = (self.cty(t), format!("a{}", self.id()));
                        writeln!(o, "{ct} {a}[{}];", v.len()).unwrap();
                        for (i, x) in v.iter().enumerate() {
                            let x = self.ex(x);
                            writeln!(o, "{a}[{i}] = {x};").unwrap();
                        }
                        let i = self.hidden(o, "i64", None, "0");
                        conds.push(format!("{i} < {}LL", v.len()));
                        if let Some(v) = var(self, 0) {
                            writeln!(pre, "{v} = {a}[{i}];").unwrap();
                        }
                        steps.push(format!("{i}++"));
                        return None;
                    }
                }
                let x = self.ex(&s.e[0]);
                let ct = self.cty(s.e[0].ty);
                let l = self.hidden(o, &ct, Some(s.e[0].ty), &x);
                if s.kind == Src::List {
                    let i = self.hidden(o, "i64", None, "0");
                    let (mut len, mut data) = self.list_parts(&s.e[0], &l);
                    let still = self.f.still.iter().find(|x| std::ptr::eq(x.0, s)).map(|x| x.1);
                    if let (Some(gc), TyK::List(t)) = (still, self.k(s.e[0].ty)) {
                        // nothing in the loop changes the list: its length and address are read once
                        let (n, et) = (self.id(), self.cty(t));
                        let esc = if gc { format!(" CY_ESC({l});") } else { String::new() };
                        writeln!(o, "const i64 n{n} = {len}; {et}* const d{n} = {data};{esc}").unwrap();
                        (len, data) = (format!("n{n}"), format!("d{n}"));
                    }
                    conds.push(format!("{i} < {len}"));
                    if let Some(v) = var(self, 0) {
                        writeln!(pre, "{v} = {data}[{i}];").unwrap();
                    }
                    steps.push(format!("{i}++"));
                    return Some(Counter { lo: i, hi: len, step: String::new(), still: still.is_some() });
                } else {
                    let i = self.hidden(o, "i64", None, &format!("CY_LEN({l}) - 1"));
                    // the list may shrink while we walk it backwards; behind its end the loop is over, as in Python
                    conds.push(format!("(u64){i} < (u64)CY_LEN({l})"));
                    if let Some(v) = var(self, 0) {
                        writeln!(pre, "{v} = {l}->data[{i}];").unwrap();
                    }
                    steps.push(format!("{i}--"));
                }
            }
            Src::Str => {
                let x = self.ex(&s.e[0]);
                let l = self.hidden(o, "CyS", Some(STR), &x);
                let i = self.hidden(o, "i64", None, "0");
                let next = if self.f.gen {
                    conds.push(format!("{i} < cy_s_size({l})"));
                    format!("cy_str_next({l}, &{i})")
                } else {
                    // the address of the bytes: those of a short text are in this variable, which nobody changes
                    let d = self.hidden(o, "const char*", None, &format!("CY_S_DATA({l})"));
                    let n = self.hidden(o, "const i64", None, &format!("cy_s_size({l})"));
                    conds.push(format!("{i} < {n}"));
                    self.f.walk = Some((l.clone(), i.clone(), n));
                    format!("bg_str_next({l}, {d}, &{i})")
                };
                match var(self, 0) {
                    Some(v) => writeln!(pre, "{v} = {next};").unwrap(),
                    None => writeln!(pre, "{next};").unwrap(),
                }
            }
            Src::DictKeys | Src::DictVals | Src::DictItems | Src::Set => {
                let x = self.ex(&s.e[0]);
                let (ct, n) = (self.cty(s.e[0].ty), self.tname(s.e[0].ty));
                let d = self.hidden(o, &ct, Some(s.e[0].ty), &x);
                let i = self.hidden(o, "i64", None, "0");
                let c = self.hidden(o, "i64", None, &format!("{d}->h.flags"));
                self.f.sizes_read.push(format!("{c} = {d}->h.flags;\n"));
                let loc = self.loc(sp);
                let what = if s.kind == Src::Set { "\"Set changed size during iteration\"".into() } else {
                    let m = self.hidden(o, "i64", None, &format!("{d}->count"));
                    self.f.sizes_read.push(format!("{m} = {d}->count;\n"));
                    format!("{d}->count != {m} ? \"dictionary changed size during iteration\" : \"dictionary keys changed during iteration\"")
                };
                conds.push(format!("({{ if (CY_UNLIKELY({d}->h.flags != (u32){c})) cy_raise(CY_E_RUNTIME, {loc}, {what}); ({i} = {n}_next({d}, {i})) >= 0; }})"));
                let (a, b) = (var(self, 0), var(self, 1));
                match s.kind {
                    Src::DictVals => {
                        if let Some(v) = a {
                            writeln!(pre, "{v} = {d}->ents[{i}].val;").unwrap();
                        }
                    }
                    _ => {
                        if let Some(v) = a {
                            writeln!(pre, "{v} = {d}->ents[{i}].key;").unwrap();
                        }
                        if let (Some(v), Src::DictItems) = (b, s.kind) {
                            writeln!(pre, "{v} = {d}->ents[{i}].val;").unwrap();
                        }
                    }
                }
                steps.push(format!("{i}++"));
            }
            Src::Iter => {
                let direct = self.direct_generator(&s.e[0]);
                let (x, next) = direct.map_or_else(|| (self.ex(&s.e[0]), None), |(x, f)| (x, Some(f)));
                let TyK::Iter(t) = self.k(s.e[0].ty) else { unreachable!() };
                let ct = self.cty(s.e[0].ty);
                let it = self.hidden(o, &ct, Some(s.e[0].ty), &x);
                let y = self.blank(o, t);
                conds.push(next.map_or_else(|| self.next_of(t, &it, &y), |f| format!("{f}({it}, &{y})")));
                if let Some(v) = var(self, 0) {
                    writeln!(pre, "{v} = {y};").unwrap();
                }
            }
            Src::File => {
                let x = self.ex(&s.e[0]);
                let loc = self.loc(sp);
                let f = self.hidden(o, "CyFile*", Some(FILE), &x);
                let l = self.hidden(o, "CyS", Some(STR), "CY_S_NONE");
                conds.push(format!("cy_s_truth({l} = cy_file_readline({f}, {loc}))"));
                if let Some(v) = var(self, 0) {
                    writeln!(pre, "{v} = {l};").unwrap();
                }
            }
            Src::Chan => {
                let x = self.ex(&s.e[0]);
                let TyK::Chan(t) = self.k(s.e[0].ty) else { unreachable!() };
                let (bn, _) = self.boxed(t);
                let c = self.hidden(o, "CyChan*", Some(s.e[0].ty), &x);
                let b = self.hidden(o, "CyObj*", None, "0");
                conds.push(format!("({b} = cy_chan_recv({c}))"));
                if let Some(v) = var(self, 0) {
                    writeln!(pre, "{v} = (({bn}*){b})->v;").unwrap();
                }
            }
        }
        None
    }

    fn try_stmt(&mut self, o: &mut String, body: &[TS], handlers: &[THandler], orelse: &[TS], finally: &[TS]) {
        o.push_str("{\n");
        let hf = if finally.is_empty() { None } else { Some(format!("h{}", self.id())) };
        if let Some(h) = &hf {
            writeln!(o, "CyHandler {h};\nif (CY_TRY({h})) {{").unwrap();
            self.f.cleanups.push(Cleanup { handler: Some(h.clone()), finally: Some(finally.to_vec()), region: None });
        }
        if handlers.is_empty() {
            self.block(o, body);
        } else {
            let h = format!("h{}", self.id());
            writeln!(o, "CyHandler {h};").unwrap();
            let ok = self.hidden(o, "bool", None, "false");
            writeln!(o, "{ok} = false;\nif (CY_TRY({h})) {{").unwrap();
            self.f.cleanups.push(Cleanup { handler: Some(h.clone()), finally: None, region: None });
            self.block(o, body);
            self.f.cleanups.pop();
            writeln!(o, "CY_POP({h}); {ok} = true;\n}} else {{\n{}", if self.f.gen { format!("H{h}:;\n") } else { String::new() }).unwrap();
            let ev = self.exc_var(o, &h);
            self.f.excs.push(ev.clone());
            let mut closed = false;
            for x in handlers {
                let test = if x.types.is_empty() {
                    closed = true;
                    "1".to_string()
                } else {
                    x.types.iter().map(|t| {
                        let one = format!("cy_isinstance({ev}, {})", self.tid(*t));
                        let name = self.c.t.show(*t);
                        // Python's classes may have several bases: requests' InvalidURL is an OSError and a ValueError
                        if self.c.uses_python && name != "Exception" && name != "PythonError" && name != "SystemExit" && self.c.prelude_has(&name) {
                            format!("{one} || cy_py_caught({ev}, {})", c_str(&name))
                        } else {
                            one
                        }
                    }).collect::<Vec<_>>().join(" || ")
                };
                writeln!(o, "if ({test}) {{").unwrap();
                if let Some(v) = x.var {
                    let t = self.f.locals[v as usize].ty;
                    let ct = self.cty(t);
                    let vn = self.var(v);
                    writeln!(o, "{vn} = ({ct}){ev};").unwrap();
                }
                self.block(o, &x.body);
                o.push_str("} else ");
            }
            self.f.excs.pop();
            if closed { o.push_str("{}\n") } else { writeln!(o, "cy_throw({ev}, 0);").unwrap() }
            o.push_str("}\n");
            if !orelse.is_empty() {
                writeln!(o, "if ({ok}) {{").unwrap();
                self.block(o, orelse);
                o.push_str("}\n");
            }
        }
        if let Some(h) = &hf {
            self.f.cleanups.pop();
            writeln!(o, "CY_POP({h});\n}} else {{\n{}", if self.f.gen { format!("H{h}:;\n") } else { String::new() }).unwrap();
            let ev = self.exc_var(o, h);
            self.f.excs.push(ev.clone());
            self.block(o, finally);
            self.f.excs.pop();
            writeln!(o, "cy_throw({ev}, 0);\n}}").unwrap();
            self.block(o, finally);
        }
        o.push_str("}\n");
    }

    /// The caught exception, kept in memory (in the frame for generators) for the handler's body.
    fn exc_var(&mut self, o: &mut String, h: &str) -> String {
        if self.f.gen {
            return self.hidden(o, "CyExc*", Some(FILE), &format!("{h}.exc")); // FILE: some pointer
        }
        writeln!(o, "CyExc* e{h} = {h}.exc; CY_ESC(e{h});").unwrap();
        format!("e{h}")
    }

    /// Can a value of type `t` lead to an object of type `target` (a list)?
    fn may_hold(&self, t: Ty, target: Ty) -> bool {
        let mut seen = HashSet::new();
        let mut todo = vec![t];
        while let Some(x) = todo.pop() {
            let x = self.c.t.sh(x);
            if x == target {
                return true;
            }
            if !seen.insert(x) {
                continue;
            }
            match self.c.t.k(x) {
                TyK::Fn(..) | TyK::Iter(_) | TyK::Var(_) => return true,
                TyK::Item(i) => todo.extend(self.c.items[*i as usize].captures.iter().map(|c| c.ty)),
                TyK::Adt(..) => {
                    // the object may be of any subclass
                    for c in &self.c.class_insts {
                        let mut up = Some(c.ty);
                        while let Some(u) = up {
                            if self.c.t.sh(u) == x || c.traits.iter().any(|t| self.c.t.sh(*t) == x) {
                                todo.extend(c.fields.iter().map(|f| f.ty));
                                todo.extend(c.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1)));
                                break;
                            }
                            up = self.c.class_map.get(&self.c.t.sh(u)).and_then(|i| self.c.class_insts[*i].parent);
                        }
                    }
                }
                _ => todo.extend(self.c.t.children(x)),
            }
        }
        false
    }

    /// `way`: bounds that have been evaluated already, and whether the iterations must follow one another
    pub fn par_for(&mut self, o: &mut String, s: &TS, way: Option<card::Way>) {
        let SX::ParFor { var, lo, hi, body, first_inner, end_inner, captures, reductions, .. } = &s.k else { unreachable!() };
        self.pars += 1;
        let (n, m) = (self.pars, self.id());
        let mut ctx = String::from("i64 base; ");
        let mut init = String::new();
        let mut pro = String::new();
        if let Some(w) = &way {
            ctx.push_str("bool serial_; ");
            writeln!(init, "c{m}.serial_ = {};", w.serial).unwrap();
        }
        for l in captures {
            let t = self.f.locals[*l as usize].ty;
            let ct = self.cty(t);
            write!(ctx, "{ct} v{l}; ").unwrap();
            let v = self.var(*l);
            writeln!(init, "c{m}.v{l} = {v};").unwrap();
            writeln!(pro, "  {ct} v{l} = c->v{l};").unwrap();
            let parts = self.array_parts(*l);
            pro.push_str(&parts);
        }
        let identity = |g: &Self, op: BinOp, t: Ty| -> String {
            match (op, g.k(t)) {
                (BinOp::Min | BinOp::Max, TyK::Int(k)) => {
                    let (lo, hi) = k.range();
                    if op == BinOp::Min { format!("{hi}ULL") } else if lo < 0 { format!("({}LL - 1)", lo + 1) } else { "0".into() }
                }
                (BinOp::Min, _) => "INFINITY".into(),
                (BinOp::Max, _) => "-INFINITY".into(),
                (BinOp::Mul, _) | (BinOp::And, TyK::Bool) => "1".into(),
                (BinOp::And, _) => "-1".into(),
                _ => "0".into(),
            }
        };
        let mut fold = String::new();
        let mut epi = String::new();
        for (l, op) in reductions {
            let t = self.f.locals[*l as usize].ty;
            let ct = self.cty(t);
            write!(ctx, "{ct} r{l}[256]; ").unwrap();
            writeln!(pro, "  {ct} v{l} = {};", identity(self, *op, t)).unwrap();
            // these numbers lie on the stack of the thread that waits here, and its collector may look at that at the same moment (mark_conservative)
            writeln!(epi, "  __atomic_store(&c->r{l}[chunk], &v{l}, __ATOMIC_RELAXED);").unwrap();
            let v = self.var(*l);
            let e = self.bin_text(*op, t, &v, t, None, &format!("c{m}.r{l}[k_]"), t, None, s.sp);
            writeln!(fold, "  {v} = {e};").unwrap();
        }
        if let Some(it) = self.f.env {
            let (en, _) = self.env_type(it);
            ctx.push_str("void* env_; ");
            let e = if self.f.gen { "g->env" } else { "env_" };
            writeln!(init, "c{m}.env_ = {e};").unwrap();
            writeln!(pro, "  void* env_ = c->env_; {en}* env = env_; (void)env;").unwrap();
        }
        writeln!(self.fwd, "typedef struct PC{n} PC{n};").unwrap();
        writeln!(self.defs, "struct PC{n} {{ {ctx}}};").unwrap();
        // The body becomes its own function; locals keep their numbers.
        let saved = Fun { inst: self.f.inst, locals: self.f.locals.clone(), esc: self.f.esc.clone(), env: self.f.env, name: self.f.name.clone(), facts: self.f.facts.clone(), marks: self.f.marks.as_ref().map(|_| vec![]), tries: self.f.tries, ..Fun::default() };
        let outer = std::mem::replace(&mut self.f, saved);
        for l in captures.iter().chain(reductions.iter().map(|r| &r.0)) {
            self.f.locals[*l as usize].store = Store::Plain;
        }
        // A part of the loop is an ordinary loop from lo to hi: written as one, its checks can stand in front of it, and the C compiler makes
        // vectors of it. Only where that does not work out, every round makes its own checks.
        let mut code = String::new();
        // The loop of a @gpu function, with all elements proven to be there: its rounds have nothing to do with one another, unless the
        // program says so when it runs. Then many of them may go side by side, or those of a loop in it, see apart.rs.
        self.f.side = way.as_ref().is_some_and(|w| w.serial != "true") && !self.sure.is_empty();
        self.f.body_now = Some(&body[..]);
        let mut side = String::new();
        if self.f.side && reductions.is_empty() {
            if let Some((text, wide)) = self.find_lanes(*var, body, false, false).and_then(|l| Some((self.write_lanes(*var, "c->base + i_", &l)?, l.side()))) {
                side = format!("  if (!c->serial_) {{\n{}}}\n", Self::lane_blocks(&text, "i_", "hi", wide));
            }
        }
        let ends: Vec<TE> = ["lo", "hi"].iter().map(|name| {
            self.f.locals.push(Local { name: name.to_string(), ty: INT, store: Store::Plain, sp: s.sp, bits: 64, nonneg: false, writes: 1, flag: false });
            TE { k: TX::Local(self.f.locals.len() as LocalId - 1), ty: INT, sp: s.sp }
        }).collect();
        let limits = format!("  i64 v{} = c->base + lo;\n  i64 v{} = c->base + hi;\n", self.f.locals.len() - 2, self.f.locals.len() - 1);
        let part = LoopSrc { kind: Src::Range, e: ends.into_iter().chain([TE { k: TX::Int(1), ty: INT, sp: s.sp }]).collect(), vars: vec![*var] };
        let whole = side.is_empty() && !self.f.card && self.fast_nest(&mut code, &[part], body, &[]);
        if !whole {
            self.f.loops.push(LoopLabel { cleanups: 0, brk: None });
            self.block(&mut code, body);
        }
        let mut decl = String::new();
        // the variables of the loop, and those of small functions that were put into it
        let mut own: Vec<LocalId> = (*first_inner..*end_inner).collect();
        ranges::assigned(body, &mut |l| if self.from_small(l) && !own.contains(&l) { own.push(l) });
        for l in own {
            self.declare_local(&mut decl, l, false);
        }
        // written as an ordinary loop it has looked ahead already (fast_nest), and blocks with vectors do most of the rounds without it
        let ahead = if whole || !side.is_empty() { String::new() } else { self.look_ahead_parallel(&mut decl, *var, body) };
        let inner = std::mem::replace(&mut self.f, outer);
        decl += &inner.memory;
        if let Some(m) = inner.marks {
            self.marks.insert(format!("par{n}"), (inner.name.replace("$raw", ""), m));
        }
        writeln!(self.protos, "static void par{n}(void* c_, i64 lo, i64 hi, i64 chunk);").unwrap();
        let frame = if self.opt.trace { format!("  BG_FRAME({});\n", c_str(&self.f.name)) } else { String::new() };
        writeln!(
            self.funcs,
            "static void par{n}(void* c_, i64 lo, i64 hi, i64 chunk) {{\n  PC{n}* c = c_;\n{frame}{pro}{}{decl}{}{epi}}}",
            if whole { "" } else { "  i64 i_ = lo;\n" }, // the counter belongs to this function: what looks ahead and the blocks with vectors use it, too
            if whole { limits + &code } else { format!("{side}  for (; i_ < hi; i_++) {{\nv{var} = c->base + i_;\n{ahead}{code}}}\n") }
        )
        .unwrap();
        let (a, b) = match &way {
            Some(w) => (w.lo.clone(), w.hi.clone()),
            None => (self.ex(lo), self.ex(hi)),
        };
        let loc = self.loc(s.sp);
        // The checker allows writing `out[i]` only when the loop uses `out` in no other way; the same list under a
        // second name can only be recognised at run time.
        let mut written: Vec<LocalId> = vec![];
        deep(body, &mut |_| {}, &mut |s| {
            if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k {
                written.extend(list_of(p).filter(|l| captures.contains(l) && !written.contains(l)));
            }
        });
        // `out[i].move(1)`: a method that changes the struct in the element
        let mut called: Vec<(InstId, LocalId)> = vec![];
        deep(body, &mut |e| if let TX::Call(i, a) = &e.k { called.extend(a.first().and_then(list_of).map(|l| (*i, l))) }, &mut |_| {});
        for (i, l) in called {
            if captures.contains(&l) && !written.contains(&l) && crate::effects::order::changes_self(self.c, i, &mut HashSet::new()) {
                written.push(l);
            }
        }
        // The list may also be part of an object that the loop reads: row = grid[0], and the loop reads grid. Then the iterations run in
        // order on this thread, with the result of an ordinary loop.
        // Each test with the names of the list and of what it may be a part of
        let mut shared: Vec<(String, String, String)> = vec![]; // the last one begins with "part of " or "the same list as "
        for w in &written {
            let target = self.c.t.sh(self.f.locals[*w as usize].ty);
            if !matches!(self.k(target), TyK::List(_)) {
                continue;
            }
            let x = self.var(*w);
            // the results of `parallel [...]`: the compiler has made this list for them, and nobody else has it
            if self.f.locals[*w as usize].name.strip_prefix("$out").is_some_and(|n| n.bytes().all(|b| b.is_ascii_digit())) {
                continue;
            }
            let list = format!("'{}'", self.f.locals[*w as usize].name);
            let roots = self.loop_sees(captures, &written, body);
            for (v, t, name) in roots {
                if t != UNIT && !self.may_hold(t, target) {
                    continue;
                }
                let direct = match self.k(t) {
                    // the rows of a matrix: no row is part of another row
                    TyK::List(e) => self.c.t.sh(e) == target && matches!(self.k(target), TyK::List(r) if !self.may_hold(r, target)),
                    _ => false,
                };
                let part = if direct {
                    vec![format!("({{ bool h_ = false; for (i64 i_ = 0; i_ < CY_LEN({v}); i_++) h_ |= (const void*){v}->data[i_] == (const void*){x}; h_; }})")]
                } else if t == UNIT || self.is_ptr(t) {
                    vec![format!("cy_reaches({v}, {x})")]
                } else {
                    let ct = self.cty(t);
                    // a value with references inside, such as a tuple or a struct: every word that points to an object
                    vec![format!("({{ {ct} s_ = {v}; cy_words_reach(&s_, sizeof s_, {x}); }})")]
                };
                // two lists of one type are the same list or have nothing in common, unless their elements lead back to such a list; for two variables of the loop that is an error (below)
                let inner = match self.k(target) { TyK::List(e) => self.may_hold(e, target), _ => true };
                let name = format!("{}{name}", if t == target && !inner { "the same list as " } else { "part of " });
                shared.extend(part.into_iter().map(|p| (p, list.clone(), name.clone())));
            }
        }
        // The same for the arrays of the module gpu: the memory of one may be that of another one (`b = a`, `a.reshape(...)`), or belong to a part of something
        let mut cells: Vec<(LocalId, TE)> = vec![];
        deep(body, &mut |_| {}, &mut |s| {
            if let SX::Set(TE { k: TX::Index(_, at), .. }, _) | SX::Aug(TE { k: TX::Index(_, at), .. }, ..) = &s.k {
                if let TX::Op("gpu.touch", v) = &at.k {
                    if let TX::Field(a, ..) = &v[0].k {
                        if let TX::Local(l) = a.k {
                            if way.is_none() && captures.contains(&l) && !cells.iter().any(|c| c.0 == l) {
                                cells.push((l, v[0].clone()));
                            }
                        }
                    }
                }
            }
        });
        for k in 0..cells.len() {
            let (w, cell) = cells[k].clone();
            let (x, memory, array) = (self.ex(&cell), self.c.t.sh(cell.ty), self.c.adt(self.f.locals[w as usize].ty).map(|a| a.0));
            let list = format!("'{}'", self.f.locals[w as usize].name);
            let done: Vec<LocalId> = cells[..=k].iter().map(|c| c.0).collect();
            for (v, t, name) in self.loop_sees(captures, &done, body) {
                if t != UNIT && !self.may_hold(t, memory) {
                    continue;
                }
                let part = if t == UNIT || self.is_ptr(t) { format!("cy_reaches({v}, {x})") } else { format!("({{ {} s_ = {v}; cy_words_reach(&s_, sizeof s_, {x}); }})", self.cty(t)) };
                let how = if t != UNIT && self.c.adt(t).map(|a| a.0) == array { "in the same memory as " } else { "part of " };
                shared.push((part, list.clone(), format!("{how}{name}")));
            }
        }
        shared.sort();
        shared.dedup();
        // a negative place counts from the end: when the loop goes on beyond 0, two iterations may have the same element
        if !(written.is_empty() && cells.is_empty()) && !matches!(lo.k, TX::Int(v) if v >= 0) {
            shared.push((format!("(c{m}.base < 0 && e{m} > 0)"), String::new(), String::new()));
        }
        // (a loop of a @gpu function says nothing: which card there is, and whether its rounds may go side by side, is asked elsewhere)
        // nor does one of the library: nobody can change it from outside
        let quiet = way.is_some() || loc == "0" || self.c.modules[self.c.insts[self.f.inst as usize].module as usize].is_std;
        shared.extend(way.as_ref().map(|w| (w.serial.clone(), String::new(), String::new())));
        let run = if shared.is_empty() {
            format!("cy_parallel_for(n_, par{n}, &c{m})")
        } else if quiet {
            format!("if (CY_UNLIKELY({})) cy_parallel_here(n_, par{n}, &c{m}); else cy_parallel_for(n_, par{n}, &c{m})", shared.iter().map(|x| x.0.as_str()).collect::<Vec<_>>().join(" || "))
        } else {
            // which of the tests it was: the program says why the loop is not faster
            let why: String = shared.iter().enumerate().map(|(k, x)| format!("{} ? {} : ", x.0, k + 1)).collect();
            let say: String = shared.iter().enumerate().map(|(k, (_, list, holder))| {
                let (a, b) = if list.is_empty() { ("NULL".to_string(), "NULL".to_string()) } else { (c_str(list), c_str(holder)) };
                format!("why_ == {} ? cy_in_order(&said_, {loc}, n_, {a}, {b}) : ", k + 1)
            }).collect();
            let mut when: Vec<String> = vec![];
            // (the same list in two variables of the loop: an error, see below)
            let twin = |h: &str| captures.iter().any(|r| h.strip_prefix("the same list as '").and_then(|h| h.split('\'').next()) == Some(&self.f.locals[*r as usize].name));
            for (_, list, holder) in shared.iter().filter(|x| !twin(&x.2)) {
                let x = if list.is_empty() { "it goes from a negative number beyond 0".to_string() } else { format!("{list} is {}", holder.split(", which").next().unwrap_or(holder)) };
                if !when.contains(&x) { when.push(x); }
            }
            let text = format!("parallel loop: looks before it starts, and runs in order on one core when {}", when.join(", or when "));
            if !when.is_empty() && !self.explained.iter().any(|x| x.0 == s.sp && x.1 == text) {
                self.explained.push((s.sp, text));
            }
            format!("const int why_ = {why}0;\nif (CY_UNLIKELY(why_)) {{ static u8 said_; {say}(void)0; cy_parallel_here(n_, par{n}, &c{m}); }} else cy_parallel_for(n_, par{n}, &c{m})")
        };
        for (k, w) in written.iter().enumerate().filter(|_| way.is_none()) {
            for r in captures {
                let twin = r != w && !written[..k].contains(r) && self.c.t.sh(self.f.locals[*r as usize].ty) == self.c.t.sh(self.f.locals[*w as usize].ty);
                if twin {
                    let (x, y) = (self.var(*w), self.var(*r));
                    writeln!(o, "if (CY_UNLIKELY({x} == {y})) cy_raise(CY_E_RUNTIME, {loc}, \"this parallel loop writes a list that it also uses under another name\");").unwrap();
                }
            }
        }
        if way.is_none() && self.c.modules.iter().any(|m| m.is_std && m.name == "gpu") {
            // other threads cannot wait for the graphics card
            self.card_header();
            o.push_str("cyg_settle();\n");
        }
        writeln!(o, "{{ PC{n} c{m}; c{m}.base = {a}; i64 e{m} = {b};\nif (e{m} > CY_RANGE_MAX || c{m}.base < -CY_RANGE_MAX) cy_fail_overflow({loc});\nif (c{m}.base < e{m}) {{ i64 n_ = e{m} - c{m}.base;\n{init}{};", run).unwrap();
        if !fold.is_empty() {
            writeln!(o, "i64 m_ = cy_par_chunks(n_); for (i64 k_ = 0; k_ < m_; k_++) {{\n{fold}}}").unwrap();
        }
        o.push_str("}}\n");
    }

    /// All that the rounds of a parallel loop may look at, apart from some variables: the C text, the type, and how a message names it
    fn loop_sees(&mut self, captures: &[LocalId], skip: &[LocalId], body: &[TS]) -> Vec<(String, Ty, String)> {
        let mut roots: Vec<(String, Ty, String)> = captures.iter().filter(|r| !skip.contains(r)).map(|r| {
            let l = self.f.locals[*r as usize].clone();
            (self.var(*r), l.ty, if l.name.starts_with('$') || l.name.is_empty() { "what the loop goes through".to_string() } else { format!("'{}', which the loop uses, too", l.name) })
        }).collect();
        // global variables, also those that only a function reads which the loop calls
        let here = self.globals_here(body);
        roots.extend(self.globals_behind(body).into_iter().map(|g| {
            let n = &self.c.globals[g as usize].name;
            (format!("g{g}"), self.c.globals[g as usize].ty, if here.contains(&g) { format!("'{n}', which the loop uses, too") } else { format!("'{n}', which a function uses that the loop calls") })
        }));
        // the variables of the function around it that the loop itself uses are among the captures; only a function that calls itself gets all of them
        let whole = std::cell::Cell::new(false);
        deep(body, &mut |e| if matches!(e.k, TX::SelfItem | TX::EnvGet(..)) { whole.set(true) }, &mut |_| {});
        if self.f.env.is_some() && whole.get() {
            roots.push((if self.f.gen { "g->env".into() } else { "env_".to_string() }, UNIT, "a variable of the function around it".into()));
        }
        roots.sort();
        roots.dedup();
        roots
    }
}

/// The list whose element, or a part of it, this place is
fn list_of(e: &TE) -> Option<LocalId> {
    match &e.k {
        TX::Index(b, _) => if let TX::Local(l) = b.k { Some(l) } else { None },
        TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) => list_of(b),
        _ => None,
    }
}

/// Placeholder kept for readability at call sites: the text already is the operand.
fn te_raw(s: &str, _p: &TE) -> String {
    s.to_string()
}

/// The empty text in C: that an exception has no message is not worth a parameter
const NO_TEXT: &str = "CY_SS(0x0ull, 0x8000000000000000ull)";

/// Renames locals and temporaries of a piece of C in order of appearance and replaces the first text by parameters.
/// Returns the new code, the parameters and the arguments to pass for them.
fn canonical(code: &str) -> (String, Option<(&'static str, String)>) {
    let mut out = String::new();
    let mut names: HashMap<String, usize> = HashMap::new();
    let mut text = None;
    let b = code.as_bytes();
    let mut i = 0;
    while i < b.len() {
        let start = i;
        if b[i] == b'"' {
            i += 1;
            while b[i] != b'"' {
                i += if b[i] == b'\\' { 2 } else { 1 };
            }
            i += 1;
            let digits = code[i..].strip_prefix(", ").map(|r| r.bytes().take_while(|c| c.is_ascii_digit()).count()).unwrap_or(0);
            if text.is_none() && digits > 0 && out.contains("cy_sb_lit(") {
                let end = i + 2 + digits;
                text = Some(("const char* s_, i64 n_", code[start..end].to_string()));
                out += "s_, n_";
                i = end;
            } else {
                out += &code[start..i];
            }
        } else if b[i].is_ascii_alphabetic() || b[i] == b'_' {
            while i < b.len() && (b[i].is_ascii_alphanumeric() || b[i] == b'_') {
                i += 1;
            }
            let w = &code[start..i];
            let numbered = w.len() > 1 && w[1..].bytes().all(|c| c.is_ascii_digit());
            if numbered && matches!(b[start], b't' | b'v') {
                let n = names.len();
                let n = *names.entry(w.to_string()).or_insert(n);
                out.push(b[start] as char);
                out += &n.to_string();
            } else if (w == "CY_SS" || w == "CY_SL") && text.is_none() && !code[start..].starts_with(NO_TEXT) {
                i += code[i..].find(')').unwrap() + 1;
                out += "m_";
                text = Some(("CyS m_", code[start..i].to_string()));
            } else {
                out += w;
            }
        } else {
            let c = code[i..].chars().next().unwrap();
            out.push(c);
            i += c.len_utf8();
        }
    }
    (out, text)
}
