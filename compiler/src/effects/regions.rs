//! Garbage that need not wait for the collector. When nothing that one round of a loop allocates can be reached after the round, the generated
//! code notes where the allocator is at its start and goes back there at its end (a *region*, see gc.c). The next round uses the same memory,
//! which is still in the cache, and the collector has nothing to do. The same goes for a call whose result is a number, a text or a new list of
//! numbers: a text or list moves out of the region before it ends (gc.c, cy_region_leave_text and cy_region_leave_list).
//!
//! Who calls a method of a class that others derive from does not know which one will run, and what one of them keeps counts for all. So each of
//! these methods gets a region of its own, around its whole body, when nothing that it makes can be reached after it.
//!
//! Something new stays reachable when a reference to it, or a bigger buffer, is stored in an object that is older, or in a variable that is
//! used outside of the region. `Summary::keeps` tells for every function in whose objects it may do that; the rules for variables are here. An
//! exception may carry new objects out of a region: then the region is not left, and its memory waits for the collector.
use super::*;

/// The objects that are made in a region
pub struct Region {
    /// Their classes when there are no others; None: also texts, lists and others whose size only shows at run time
    pub classes: Option<Vec<Ty>>,
}
/// By function and address of the first statement of a loop's body or of the function's own, or of a call
pub type Regions = HashMap<(InstId, usize), Region>;
/// Function and address of values `v` of assignments `p = v` that make a text or a list of numbers: whatever was made for it cannot be reached
/// afterwards but through the value itself (cgen/lone.rs). A text may still be an older one.
pub type Fresh = HashSet<(InstId, usize)>;

/// Operations of the runtime that store no reference in their operands. Whatever is not in this list may do so.
pub(super) fn only_reads(n: &str) -> bool {
    n.starts_with("str.") || n.starts_with("in.") || n.starts_with("int.") || n.starts_with("float.") || matches!(n,
        "abs" | "bin" | "bytes.decode" | "bytes.decode_lossy" | "chan.len" | "chr" | "cstr" | "dict.copy" | "dict.entry" | "dict.get" | "dict.get_or" | "dict.items" | "dict.keys" | "dict.merge"
            | "dict.value" | "dict.values" | "eprint" | "field.has" | "flush" | "fuse.failed" | "hash" | "hex" | "id" | "len" | "list.copy" | "list.count" | "list.index" | "list.made" | "list.ptr" | "list.zeroed" | "list.unset"
            | "local.checked" | "local.mark" | "name.del" | "max2" | "min2" | "never" | "nullptr" | "oct" | "ord" | "powmod" | "prefetch" | "print" | "raise" | "repeat" | "repr" | "round"
            | "round.n" | "same.type" | "type.below" | "hash.id" | "same.object" | "set.copy" | "set.difference" | "set.intersection" | "set.isdisjoint" | "set.issubset" | "set.issuperset"
            | "set.symmetric_difference" | "set.union" | "str" | "typename" | "unpack.check" | "unset" | "zero")
}

/// How much is allocated: a rough number of objects, and their classes
#[derive(Clone, Default)]
struct Made {
    n: u32,
    classes: BTreeSet<Ty>,
    /// Enums whose values lie in objects
    enums: BTreeSet<Ty>,
    others: bool,
}
const MANY: u32 = 1000;
/// Taken for the rounds of a loop, and for the calls that a function makes to itself
const ROUNDS: u32 = 8;
/// What makes fewer objects gets no region: a round of a loop, a call in a loop, a call elsewhere. The program then finds out how large they are.
const WORTH: [u32; 3] = [3, 8, 64];

struct Place<'a> {
    inst: InstId,
    /// The variables: those of the function, then, for the code of a module, its global variables that no function uses
    vars: Vec<Local>,
    params: Vec<LocalId>,
    /// How often the function mentions each variable
    uses: Vec<u32>,
    loops: u32,
    module: bool,
    chains: &'a HashSet<Ty>,
    out: &'a mut Regions,
    sweeps: &'a mut Sweeps,
    fresh: &'a mut Fresh,
}

/// Loops, named as in `Regions`, whose rounds make nodes. An old address that was left in a part of the stack that is in use again, but not written again, makes
/// the collector keep an object for as long as the loop runs. For most objects that is no matter. A node can lead to all nodes that were made after it: the ones
/// that a list or a cache has long forgotten would all stay. So these loops clear the dead part of the stack after each collection, see cy_sweep_stack().
pub type Sweeps = HashSet<(InstId, usize)>;

/// The nodes of lists, trees and graphs: types whose objects can lead to others of the same type
fn chains(c: &mut Checker) -> HashSet<Ty> {
    let all: Vec<Ty> = (0..c.class_insts.len()).map(|i| c.t.sh(c.class_insts[i].ty)).collect::<BTreeSet<_>>().into_iter().collect();
    let heirs: Vec<Ty> = all.iter().copied().filter(|t| c.class_inst(*t).is_ok_and(|i| c.class_insts[i].parent.is_some() || !c.class_insts[i].traits.is_empty())).collect();
    let mut next: HashMap<Ty, Vec<Ty>> = HashMap::new();
    for t in &all {
        let Ok(ci) = c.class_inst(*t) else { continue };
        let mut todo: Vec<Ty> = c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
        todo.extend(c.class_insts[ci].variants.iter().flat_map(|v| v.1.iter().map(|f| f.1)));
        let (mut seen, mut to) = (HashSet::new(), vec![]);
        while let Some(x) = todo.pop() {
            let x = c.t.sh(x);
            if !seen.insert(x) {
                continue;
            }
            if c.adt(x).is_none() {
                todo.extend(c.t.children(x));
                continue;
            }
            to.push(x);
            to.extend(heirs.iter().copied().filter(|h| *h != x && c.is_sub(*h, x).unwrap_or(true)));
        }
        next.insert(*t, to);
    }
    all.into_iter().filter(|t| {
        let (mut seen, mut todo) = (HashSet::new(), next.get(t).cloned().unwrap_or_default());
        while let Some(x) = todo.pop() {
            if x == *t {
                return true;
            }
            if seen.insert(x) {
                todo.extend(next.get(&x).into_iter().flatten());
            }
        }
        false
    }).collect()
}

pub struct Found {
    pub regions: Regions,
    pub sweeps: Sweeps,
    pub fresh: Fresh,
    /// For every function the types of the objects that it may change (`Summary::mutates`)
    pub changed: HashMap<InstId, Vec<Option<Ty>>>,
}
pub fn find(c: &mut Checker, known: &[InstId]) -> Found {
    let chains = chains(c);
    let mut values: HashMap<Ty, Vec<InstId>> = HashMap::new();
    for x in &c.insts {
        walk::deep(&x.body.stmts, &mut |e| if let TX::ItemFn(_, i) = &e.k {
            let v = values.entry(c.t.sh(e.ty)).or_default();
            if !v.contains(i) {
                v.push(*i);
            }
        }, &mut |_| {});
    }
    let mut f = Fx { c, sums: HashMap::new(), active: HashMap::new(), open: vec![], hidden: HashMap::new(), inside: HashMap::new(), frozen: HashSet::new(), links: HashMap::new(), touched: HashSet::new(), in_place: HashSet::new(), while_running: HashMap::new(), library: false, as_locals: HashMap::new(), apart: false, strict: false, values: Some(values) };
    // every function that may run, callees first
    let (mut all, mut seen, mut calls): (Vec<InstId>, HashSet<InstId>, HashMap<InstId, Vec<InstId>>) = Default::default();
    for i in known {
        let mut todo = vec![(*i, false)];
        while let Some((i, done)) = todo.pop() {
            if done {
                all.push(i);
            } else if seen.insert(i) {
                todo.push((i, true));
                let v = f.callees(i);
                todo.extend(v.iter().map(|j| (*j, false)));
                calls.insert(i, v);
            }
        }
    }
    let mut callers: HashMap<InstId, Vec<InstId>> = HashMap::new();
    calls.iter().for_each(|(i, v)| v.iter().for_each(|j| callers.entry(*j).or_default().push(*i)));
    for i in &all {
        f.summary(*i);
    }
    // Functions that may call themselves get no regions: their frames would become larger, and the stack is finite.
    let mut cyclic: HashSet<InstId> = all.iter().copied().collect();
    loop {
        let within = |v: Option<&Vec<InstId>>| v.is_some_and(|v| v.iter().any(|j| cyclic.contains(j)));
        let out: Vec<InstId> = cyclic.iter().copied().filter(|i| !within(calls.get(i)) || !within(callers.get(i))).collect();
        if out.is_empty() {
            break;
        }
        out.iter().for_each(|i| { cyclic.remove(i); });
    }
    let mut made: HashMap<InstId, Made> = HashMap::new();
    for _ in 0..3 {
        for i in &all {
            let body = std::mem::take(&mut f.c.insts[*i as usize].body);
            let mut m = Made::default();
            f.weigh(&made, &body.stmts, if cyclic.contains(i) { ROUNDS } else { 1 }, &mut m);
            f.c.insts[*i as usize].body = body;
            made.insert(*i, m);
        }
    }
    let (mut out, mut sweeps, mut fresh) = (Regions::new(), Sweeps::new(), Fresh::new());
    let virtuals: HashSet<InstId> = f.c.virts.iter().filter(|v| v.impls.len() > 1).flat_map(|v| v.impls.iter().map(|x| x.1)).collect();
    for i in known {
        let x = &mut f.c.insts[*i as usize];
        if x.is_gen || cyclic.contains(i) || x.name == "<default>" {
            continue;
        }
        let (body, module, id) = (std::mem::take(&mut x.body), x.name.starts_with("<main") || x.name.starts_with("<module"), x.module);
        let mut vars = body.locals.clone();
        if module {
            for (g, x) in f.c.globals.iter().enumerate().filter(|(_, x)| x.module == id && !x.used_in_fn) {
                f.as_locals.insert(g as u32, vars.len() as LocalId);
                vars.push(Local { name: x.name.clone(), ty: x.ty, store: Store::Plain, sp: x.span, bits: 64, nonneg: false, writes: x.writes, flag: false });
            }
        }
        let mut uses = vec![0; vars.len()];
        f.count_uses(&body.stmts, &mut uses);
        let mut p = Place { inst: *i, vars, params: body.params.clone(), uses, loops: 0, module, chains: &chains, out: &mut out, sweeps: &mut sweeps, fresh: &mut fresh };
        let whole = virtuals.contains(i) && !body.stmts.is_empty() && made.get(i).is_some_and(|m| m.n >= WORTH[1]) && f.closed(&p, &body.stmts);
        if whole {
            p.out.insert((*i, body.stmts.as_ptr() as usize), region(made[i].clone()));
        }
        f.place(&made, &mut p, &body.stmts, whole);
        f.as_locals.clear();
        f.c.insts[*i as usize].body = body;
    }
    let changed = f.sums.iter().map(|(i, s)| (*i, s.mutates.keys().copied().collect())).collect();
    Found { regions: out, sweeps, fresh, changed }
}


/// Finds variables that a round may read before it assigns them: they may still have the value of the round before.
struct Order<'a> {
    vars: &'a HashSet<LocalId>,
    globals: &'a HashMap<u32, LocalId>,
    late: HashSet<LocalId>,
}
type Set = HashSet<LocalId>;
impl Order<'_> {
    fn var(&self, e: &TE) -> Option<LocalId> {
        match &e.k {
            TX::Local(l) => Some(*l),
            TX::Global { id, .. } => self.globals.get(id).copied(),
            _ => None,
        }
    }
    fn expr(&mut self, e: &TE, set: &mut Set) {
        match &e.k {
            TX::Local(_) | TX::Global { .. } => self.late.extend(self.var(e).filter(|l| self.vars.contains(l) && !set.contains(l))),
            TX::Walrus(l, v) => {
                self.expr(v, set);
                set.insert(*l);
            }
            TX::WalrusGlobal(id, v) => {
                self.expr(v, set);
                set.extend(self.globals.get(id));
            }
            TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) => {
                self.expr(a, set);
                self.expr(b, &mut set.clone());
            }
            TX::Cond(c, a, b) => {
                self.expr(c, set);
                self.expr(a, &mut set.clone());
                self.expr(b, &mut set.clone());
            }
            TX::Block(b, r) => {
                self.block(b, set);
                self.expr(r, set);
            }
            _ => {
                let mut kids: Vec<*const TE> = vec![];
                walk::walk_expr(e, &mut |x| kids.push(x), &mut |_| {});
                // SAFETY: the pointers refer into `e`.
                kids.into_iter().for_each(|k| self.expr(unsafe { &*k }, set));
            }
        }
    }
    /// True when control does not reach the end
    fn block(&mut self, b: &[TS], set: &mut Set) -> bool {
        b.iter().any(|s| self.stmt(s, set))
    }
    fn stmt(&mut self, s: &TS, set: &mut Set) -> bool {
        match &s.k {
            SX::Expr(e) | SX::Yield(e) => self.expr(e, set),
            SX::Set(p, v) => {
                self.expr(v, set);
                if let Some(l) = self.var(p) { set.insert(l); } else { self.expr(p, set) }
            }
            SX::Aug(p, _, v) => {
                self.expr(p, set);
                self.expr(v, set);
            }
            SX::If(c, a, b) => {
                self.expr(c, set);
                return self.merge(&[a, b], set);
            }
            SX::While(c, a, b) => {
                self.expr(c, set);
                self.block(a, &mut set.clone());
                self.block(b, &mut set.clone());
            }
            SX::For(src, a, b) => {
                src.iter().for_each(|s| s.e.iter().for_each(|e| self.expr(e, set)));
                let mut inner = set.clone();
                inner.extend(src.iter().flat_map(|s| s.vars.iter().copied()));
                self.block(a, &mut inner);
                self.block(b, &mut set.clone());
            }
            SX::Arms(v) => {
                for a in v {
                    self.expr(&a.cond, set);
                    let mut x = set.clone();
                    self.block(&a.binds, &mut x);
                    a.guard.iter().for_each(|g| self.expr(g, &mut x));
                    self.block(&a.body, &mut x);
                }
            }
            SX::Try { body, handlers, orelse, finally } => {
                let mut done = set.clone();
                let mut ends = vec![];
                if !self.block(body, &mut done) && !self.block(orelse, &mut done) {
                    ends.push(done);
                }
                for h in handlers {
                    let mut x = set.clone();
                    x.extend(h.var);
                    if !self.block(&h.body, &mut x) {
                        ends.push(x);
                    }
                }
                self.block(finally, &mut set.clone());
                let Some(first) = ends.pop() else { return true };
                *set = first.into_iter().filter(|l| ends.iter().all(|e| e.contains(l))).collect();
                return self.block(finally, set);
            }
            SX::ParFor { .. } => self.late.extend(self.vars.iter().copied()),
            SX::Return(e) | SX::Raise(e) => {
                e.iter().for_each(|e| self.expr(e, set));
                return true;
            }
            SX::Break | SX::Continue => return true,
            SX::Block(b) => return self.block(b, set),
        }
        false
    }
    /// One of these blocks runs.
    fn merge(&mut self, v: &[&Vec<TS>], set: &mut Set) -> bool {
        let mut ends = vec![];
        for b in v {
            let mut x = set.clone();
            if !self.block(b, &mut x) {
                ends.push(x);
            }
        }
        let Some(first) = ends.pop() else { return true };
        *set = first.into_iter().filter(|l| ends.iter().all(|e| e.contains(l))).collect();
        false
    }
}

impl Checker {
    /// Texts and lists of numbers: such a result of a call can move out of a region
    pub fn moves_out(&self, t: Ty) -> bool {
        match self.t.k(t) {
            TyK::List(x) => matches!(self.t.k(*x), TyK::Int(..) | TyK::F64 | TyK::F32 | TyK::Bool),
            _ => self.t.sh(t) == STR,
        }
    }
}

impl Fx<'_> {
    /// Counts every mention of a variable, also those that are no expressions.
    fn count_uses(&self, b: &[TS], uses: &mut [u32]) {
        let cell = std::cell::RefCell::new(uses);
        let add = |l: LocalId| {
            if let Some(n) = cell.borrow_mut().get_mut(l as usize) {
                *n += 1;
            }
        };
        walk::deep(
            b,
            &mut |e| match &e.k {
                TX::Local(l) | TX::Walrus(l, _) => add(*l),
                TX::Global { id, .. } | TX::WalrusGlobal(id, _) => self.as_locals.get(id).into_iter().for_each(|l| add(*l)),
                _ => {}
            },
            &mut |s| match &s.k {
                SX::For(src, ..) => src.iter().for_each(|s| s.vars.iter().for_each(|v| add(*v))),
                SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(add),
                SX::ParFor { var, captures, reductions, .. } => {
                    add(*var);
                    captures.iter().for_each(|l| add(*l));
                    reductions.iter().for_each(|r| add(r.0));
                }
                _ => {}
            },
        );
    }

    /// Is this C function one of those that our own headers define, which write numbers into lists and never give one a bigger buffer?
    pub(super) fn is_kernel(&self, i: u32) -> bool {
        let def = &self.c.externs[i as usize].def;
        if def.name == "cyb_append" {
            return false;
        }
        def.ext.as_ref().is_some_and(|x| matches!(x.header.as_deref(), Some("simd.h" | "bits.h" | "math.h" | "b64.h")) || x.header.as_deref() == Some("re.h") && matches!(def.name.as_str(), "cyr_id" | "cyr_matches" | "cyr_pages" | "cyr_define") || x.header.as_deref() == Some("html.h") && def.name == "cyh_escape") && self.c.modules.iter().any(|m| m.is_std && m.file == def.span.file)
    }

    fn refs(&mut self, t: Ty) -> bool {
        // the bytes of a C string may be a copy that was made in the region
        matches!(self.c.t.k(t), TyK::CStr) || self.c.has_refs(t).unwrap_or(true)
    }

    // ---------------------------------------------------------------- what stores a reference

    /// `p = v`, or `p op= x` (None)
    pub(super) fn keep(&mut self, cx: &mut Cx, p: &TE, v: Option<&TE>) {
        let grows = matches!(&p.k, TX::Index(b, _) if matches!(self.c.t.k(b.ty), TyK::Dict(..)));
        if grows || (self.refs(p.ty) && !v.is_some_and(|v| self.old(cx, v))) {
            self.keep_at(cx, p);
        }
    }

    /// Inside of a region: does `e` lead to nothing that was made there? What is stored in older objects is as old as they are, or the region
    /// is refused.
    fn old(&self, cx: &Cx, e: &TE) -> bool {
        let Some(own) = &cx.own_vars else { return false };
        match &e.k {
            TX::None | TX::Str(_) => true,
            TX::Global { id, .. } => self.as_locals.get(id).is_none_or(|l| !own.contains(l)),
            TX::Local(l) => !own.contains(l),
            TX::Field(b, ..) | TX::TupleGet(b, _) | TX::VariantField(b, ..) | TX::Some(b) | TX::Unwrap(b, _) | TX::Cast(b, _) => self.old(cx, b),
            TX::Index(b, _) => self.c.t.sh(b.ty) != STR && self.old(cx, b),
            TX::Op("local.checked", a) => self.old(cx, &a[0]),
            TX::Cond(_, a, b) | TX::Coalesce(a, b) => self.old(cx, a) && self.old(cx, b),
            _ => false,
        }
    }

    /// Something new is stored in the place `p`.
    pub(super) fn keep_at(&mut self, cx: &mut Cx, p: &TE) {
        match &p.k {
            TX::Local(l) => {
                if cx.self_ptr && *l == 0 {
                    cx.sum.keeps |= own_bit(0);
                }
                self.keep_var(cx, *l);
            }
            TX::Global { id, .. } => match self.as_locals.get(id) {
                Some(l) => self.keep_var(cx, *l),
                None => cx.sum.keeps |= SHARED,
            },
            TX::Unwrap(b, _) | TX::Cast(b, _) | TX::TupleGet(b, _) | TX::Some(b) | TX::Num(b) => self.keep_at(cx, b),
            // the fields of a variant may lie in the value or in an object of its own: both
            TX::VariantField(b, ..) => {
                cx.sum.keeps |= self.expr(cx, b).own;
                self.keep_at(cx, b);
            }
            TX::Walrus(l, _) => self.keep_var(cx, *l),
            TX::Block(_, r) => self.keep_at(cx, r),
            TX::Cond(_, a, b) | TX::Coalesce(a, b) => {
                self.keep_at(cx, a);
                self.keep_at(cx, b);
            }
            TX::EnvGet(..) | TX::SelfItem => cx.sum.keeps |= ENV,
            TX::Op("local.checked", a) => self.keep_at(cx, &a[0]),
            TX::Field(b, ..) | TX::Index(b, _) if self.is_struct(b.ty) => self.keep_at(cx, b),
            TX::Field(b, ..) | TX::Index(b, _) => cx.sum.keeps |= self.expr(cx, b).own,
            // what a call, a constructor or an operation returns is a value of its own; anything else may be old
            TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallExtern(..) | TX::CallFn(..) | TX::New(..) | TX::Tuple(..) | TX::List(..) | TX::Set(..) | TX::Dict(..) | TX::Variant(..)
            | TX::MakeItem(..) | TX::Bin(..) | TX::Neg(..) | TX::Inv(..) | TX::Slice(..) | TX::Int(..) | TX::Float(..) | TX::Str(..) | TX::Bytes(..) | TX::Bool(..) | TX::None | TX::FStr(..) | TX::Op(..) => {}
            _ => cx.sum.keeps |= SHARED,
        }
    }
    pub(super) fn keep_var(&mut self, cx: &mut Cx, l: LocalId) {
        if matches!(cx.stores[l as usize], Store::Env(_) | Store::EnvCell(_)) {
            cx.sum.keeps |= ENV;
        }
        if cx.own_vars.as_ref().is_some_and(|own| !own.contains(&l)) && self.refs(cx.types[l as usize]) {
            cx.sum.keeps |= SHARED;
        }
    }

    /// The variables of a loop get what comes out of its source; the state of a running generator is an object.
    pub(super) fn keep_source(&mut self, cx: &mut Cx, x: &LoopSrc) {
        match x.kind {
            Src::Iter | Src::File => for e in &x.e {
                cx.sum.keeps |= self.expr(cx, e).own;
            },
            Src::Chan => cx.sum.keeps |= SHARED,
            _ => {}
        }
        if !x.e.iter().all(|e| self.old(cx, e)) {
            x.vars.iter().filter(|v| **v != u32::MAX).for_each(|v| self.keep_var(cx, *v));
        }
    }
    pub(super) fn keep_result(&mut self, cx: &mut Cx, e: &TE, yields: bool) {
        if cx.own_vars.is_some() && (yields || (self.refs(e.ty) && !self.old(cx, e))) {
            cx.sum.keeps |= SHARED;
        }
    }
    /// A closure shares these variables: whatever it stores there, or whoever calls it, the variable outside gets it.
    pub(super) fn keep_cells(&mut self, cx: &mut Cx, v: &[TE]) {
        for x in v {
            match &x.k {
                TX::Local(l) if matches!(cx.stores[*l as usize], Store::EnvCell(_)) => cx.sum.keeps |= ENV,
                TX::Local(l) if cx.stores[*l as usize] == Store::Cell && cx.own_vars.is_some() => cx.sum.keeps |= SHARED,
                _ => {}
            }
        }
    }

    // ---------------------------------------------------------------- where regions go

    fn place(&mut self, made: &HashMap<InstId, Made>, p: &mut Place, b: &[TS], covered: bool) {
        for s in b {
            match &s.k {
                SX::For(_, inner, other) | SX::While(_, inner, other) => {
                    let mut m = Made::default();
                    self.weigh(made, inner, 1, &mut m);
                    if m.classes.iter().chain(&m.enums).any(|t| p.chains.contains(t)) {
                        p.sweeps.insert((p.inst, inner.as_ptr() as usize));
                    }
                    let here = m.n >= WORTH[0] && self.closed(p, inner);
                    if here {
                        p.out.insert((p.inst, inner.as_ptr() as usize), region(m));
                    }
                    walk::walk(s, &mut |e| self.place_expr(made, p, e, covered), &mut |_| {});
                    p.loops += 1;
                    self.place(made, p, inner, here);
                    p.loops -= 1;
                    self.place(made, p, other, covered);
                }
                SX::ParFor { .. } => {} // runs on other threads
                // the program ends soon after main()
                SX::Expr(TE { k: TX::Call(_, a), ty, .. }) if p.module && *ty == UNIT => a.iter().for_each(|e| self.place_expr(made, p, e, covered)),
                _ => {
                    if let SX::Set(TE { k: TX::Local(_) | TX::Field(..), .. }, v) = &s.k {
                        let plain = matches!(&v.k, TX::Local(_) | TX::Global { .. } | TX::Field(..) | TX::Str(_)) || matches!(&v.k, TX::List(x) if x.len() < 64);
                        if self.c.moves_out(v.ty) && !plain && self.closed(p, &[TS { k: SX::Expr(v.clone()), sp: v.sp }]) {
                            p.fresh.insert((p.inst, v as *const TE as usize));
                        }
                    }
                    let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
                    walk::walk(s, &mut |e| es.push(e), &mut |b| bs.push(b));
                    // SAFETY: the pointers refer into `s`, which outlives this loop.
                    es.into_iter().for_each(|e| self.place_expr(made, p, unsafe { &*e }, covered));
                    bs.into_iter().for_each(|b| self.place(made, p, unsafe { &*b }, covered));
                }
            }
        }
    }
    fn place_expr(&mut self, made: &HashMap<InstId, Made>, p: &mut Place, e: &TE, covered: bool) {
        let moves = self.c.moves_out(e.ty);
        if !covered && matches!(e.k, TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..)) && (moves || !self.refs(e.ty)) {
            let mut m = Made::default();
            self.weigh_expr(made, e, 1, &mut m);
            if m.n >= WORTH[if p.loops > 0 || moves { 1 } else { 2 }] && self.closed(p, &[TS { k: SX::Expr(e.clone()), sp: e.sp }]) {
                p.out.insert((p.inst, e as *const TE as usize), region(m));
                return;
            }
        }
        let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
        walk::walk_expr(e, &mut |x| es.push(x), &mut |b| bs.push(b));
        // SAFETY: the pointers refer into `e`, which outlives this loop.
        bs.into_iter().for_each(|b| self.place(made, p, unsafe { &*b }, covered));
        es.into_iter().for_each(|x| self.place_expr(made, p, unsafe { &*x }, covered));
    }

    /// Can nothing that is allocated in these statements be reached after them?
    fn closed(&mut self, p: &Place, b: &[TS]) -> bool {
        let locals = &p.vars;
        let mut inside = vec![0; locals.len()];
        self.count_uses(b, &mut inside);
        let mut own: Set = (0..locals.len()).filter(|l| inside[*l] > 0 && inside[*l] == p.uses[*l] && locals[*l].store == Store::Plain).map(|l| l as LocalId).collect();
        p.params.iter().for_each(|l| { own.remove(l); });
        let mut order = Order { vars: &own, globals: &self.as_locals, late: Set::new() };
        order.block(b, &mut Set::new());
        let late = order.late;
        own.retain(|l| !late.contains(l));
        let mut cx = Cx::new(locals);
        cx.self_ptr = self.self_by_ptr(p.inst);
        for (l, x) in locals.iter().enumerate() {
            if !own.contains(&(l as LocalId)) && self.mutable(x.ty) {
                cx.add(l as LocalId, Origin { own: SHARED, reach: SHARED });
            }
        }
        cx.own_vars = Some(own);
        self.fixpoint(&mut cx, b, None);
        // a list that moves out has to be a new one: somebody else may have a reference to an older one
        if let [TS { k: SX::Expr(e), .. }] = b {
            if self.c.moves_out(e.ty) && self.c.t.sh(e.ty) != STR && self.expr(&mut cx, e).own != 0 {
                return false;
            }
        }
        cx.sum.keeps == 0
    }

    fn weigh(&mut self, made: &HashMap<InstId, Made>, b: &[TS], times: u32, m: &mut Made) {
        for s in b {
            let again = (times * ROUNDS).min(MANY);
            let (head, inner) = match s.k {
                SX::Raise(_) => continue,
                SX::For(..) => (times, again),
                SX::While(..) => (again, again),
                _ => (times, times),
            };
            let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
            walk::walk(s, &mut |e| es.push(e), &mut |b| bs.push(b));
            if matches!(&s.k, SX::Set(TE { k: TX::Index(d, _), .. }, _) | SX::Aug(TE { k: TX::Index(d, _), .. }, ..) if matches!(self.c.t.k(d.ty), TyK::Dict(..))) {
                // a dict that grows
                m.n = (m.n + times).min(MANY);
                m.others = true;
            }
            if let SX::For(srcs, ..) = &s.k {
                // `for x in (a, b, c)`: the numbers or references stand on the stack (cgen/stmts.rs), so only what makes them counts
                for e in srcs.iter().filter(|x| x.kind == Src::List).map(|x| &x.e[0]) {
                    let (first, items) = match &e.k {
                        TX::Block(b, r) => (&b[..], &**r),
                        _ => (&[][..], e),
                    };
                    if let TX::List(v) = &items.k {
                        if (1..=64).contains(&v.len()) {
                            es.retain(|x| !std::ptr::eq(*x, e));
                            es.extend(v.iter().map(|x| x as *const TE));
                            self.weigh(made, first, head, m);
                        }
                    }
                }
            }
            // SAFETY: the pointers refer into `s`, which outlives this loop.
            es.into_iter().for_each(|e| self.weigh_expr(made, unsafe { &*e }, head, m));
            bs.into_iter().for_each(|b| self.weigh(made, unsafe { &*b }, inner, m));
        }
    }
    fn weigh_expr(&mut self, made: &HashMap<InstId, Made>, e: &TE, times: u32, m: &mut Made) {
        let mut callees: Vec<InstId> = vec![];
        let (mut one, mut class, mut objects) = (false, None, 1);
        match &e.k {
            TX::Op("raise" | "never", _) => return,
            TX::Call(i, _) | TX::CallItem(i, ..) => callees.push(*i),
            TX::CallVirt(v, _) => callees.extend(self.c.virts[*v as usize].impls.iter().map(|x| x.1)),
            TX::New(init, ..) => {
                callees.extend(init);
                if !self.is_struct(e.ty) {
                    class = Some(self.c.t.sh(e.ty));
                }
            }
            TX::Variant(_, v) | TX::MakeItem(_, v) => {
                one = !v.is_empty();
                if one && matches!(e.k, TX::Variant(..)) {
                    m.enums.insert(self.c.t.sh(e.ty));
                }
            }
            TX::List(_) | TX::Set(_) | TX::Dict(_) | TX::Bytes(_) | TX::Slice(..) | TX::FStr(_) => one = true,
            TX::Bin(..) | TX::CallExtern(..) | TX::CallFn(..) => one = self.refs(e.ty),
            TX::Op("list.append" | "list.put" | "str.pieces" | "list.extend" | "set.add", _) => one = true,
            TX::Op(n, _) => {
                one = !TAKES_ELEMENT.contains(n) && self.refs(e.ty);
                objects = if self.c.t.sh(e.ty) == STR { 1 } else { 4 }; // str.split(), sorted copies ...
            }
            _ => {}
        }
        if one || class.is_some() {
            m.n = (m.n + times * objects).min(MANY);
            m.others |= one;
            m.classes.extend(class);
        }
        for i in callees {
            if let Some(x) = made.get(&i) {
                m.n = (m.n + x.n.saturating_mul(times)).min(MANY);
                m.others |= x.others;
                m.classes.extend(&x.classes);
                m.enums.extend(&x.enums);
            }
        }
        let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
        walk::walk_expr(e, &mut |x| es.push(x), &mut |b| bs.push(b));
        // SAFETY: the pointers refer into `e`, which outlives this loop.
        bs.into_iter().for_each(|b| self.weigh(made, unsafe { &*b }, times, m));
        es.into_iter().for_each(|x| self.weigh_expr(made, unsafe { &*x }, times, m));
    }
}

fn region(m: Made) -> Region {
    let few = !m.others && (1..=6).contains(&m.classes.len());
    Region { classes: few.then(|| m.classes.into_iter().collect()) }
}
