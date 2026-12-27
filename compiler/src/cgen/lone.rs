//! Large texts, and lists of numbers, whose memory goes back as soon as nobody needs them, and not only when the collector finds them. A program that puts a new
//! result into `self.text` in every round has the last one in memory otherwise, and several more until the next collection.
//!
//! A place is a field of a class, or a variable. It is *lone* when nobody else ever gets hold of what it has: the program only looks at it (its length,
//! an element, a comparison, the source of a loop) or gives it to a function that does no more. While somebody looks, nothing can store another value in the place.
//! So when the place gets another value, the old one is garbage, as long as nobody else knew it from the start. That is found out in two steps:
//!
//! * here: everything that was made for the new value cannot be reached afterwards but through the value itself (`Fresh` in effects/regions.rs);
//! * by the program: the memory of the new value is younger than the assignment. `f(s)` may give back `s` itself, which somebody else has. Only then the memory
//!   is noted as the place's own, and only such memory goes back (cy_replaced in gc.c).
//!
//! Whatever is not known here counts as somebody who keeps the value.
use super::*;
use std::rc::Rc;

/// What is known about the new value of a lone place
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum New {
    /// Nothing: somebody else may have it
    Any,
    /// What the program made since the assignment began belongs to the value alone
    Fresh,
}

/// How a value is used
#[derive(Clone)]
enum Use {
    Look,
    Keep,
    /// It becomes these parameters.
    To(Rc<Vec<(InstId, LocalId)>>),
}

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Place {
    Var(InstId, LocalId),
    /// Declaring class and number of the field
    Field(Ty, u32),
}

struct Put {
    place: Place,
    inst: InstId,
    value: *const TE,
    /// In a loop, or not for the first time
    again: bool,
}

#[derive(Default)]
struct Found {
    kept: HashSet<Place>,
    given: HashMap<Place, Vec<(InstId, LocalId)>>,
    puts: Vec<Put>,
}

struct Walk {
    inst: InstId,
    /// Nesting of loops
    loops: u32,
    /// Variables that the loops around walk over
    held: Vec<LocalId>,
    /// Inside of an expression: its other parts may be half done.
    inner: bool,
    /// In a loop whose rounds run on other threads
    apart: bool,
    /// Fields that the present statement reads
    reads: Vec<(Ty, u32)>,
}

/// Operations that only look at their operands: nothing remembers them, and the result does not share their memory.
const LOOKS: &[&str] = &[
    "len", "ord", "hash", "in.str", "in.list", "list.count", "list.index", "list.made", "prefetch", "print", "eprint", "same.object", "same.type", "type.below", "repr", "int.parse", "float.parse", "str.startswith", "str.endswith", "str.find",
    "str.rfind", "str.index", "str.count", "str.isdigit", "str.isalpha", "str.isalnum", "str.isspace", "str.isupper", "str.islower",
];
/// Operations that change the list that comes first, which stays the same object
const CHANGES: &[&str] = &[
    "list.append", "list.insert", "list.clear", "list.reserve", "list.pop", "list.pop_at", "list.remove", "list.extend", "list.set_slice", "list.del", "list.del_slice", "list.put", "list.reverse", "list.sort",
];

impl Gen<'_> {
    /// Finds the lone places and the assignments to them.
    pub(super) fn find_lone(&mut self, known: &[InstId]) {
        // Python can hold on to anything, and so can the memory of a graphics card
        if known.is_empty() || switches::off("lone") || self.c.uses_python || !self.cores.is_empty() || self.c.modules.iter().any(|m| m.is_std && m.name == "gpu") {
            return;
        }
        let mut out = Found::default();
        let mut all = true; // may fields be lone?
        // objects that C code gets, or knows anyway: it may read their fields
        let mut open: HashSet<u32> = HashSet::from([self.c.prelude_class("BaseException")]);
        for i in known {
            let x = &self.c.insts[*i as usize];
            let mut w = Walk { inst: *i, loops: 0, held: vec![], inner: false, apart: false, reads: vec![] };
            self.uses_block(&mut w, &x.body.stmts, &mut out);
            stmts::deep(&x.body.stmts, &mut |e| match &e.k {
                // copy.copy(): two objects have the same list
                TX::Op("clone", _) => all = false,
                TX::CallExtern(_, v) => {
                    let mut todo: Vec<Ty> = v.iter().map(|x| x.ty).collect();
                    while let Some(t) = todo.pop() {
                        open.extend(self.c.adt(t).map(|x| x.0));
                        todo.extend(self.c.t.children(t));
                    }
                }
                TX::Field(b, k, _) if self.c.moves_out(e.ty) && !self.is_struct(b.ty) && self.field_owner(b.ty, *k).is_none() => all = false,
                _ => {}
            }, &mut |_| {});
        }
        // places of a kind that can be lone; one that somebody keeps is not
        let mut able: HashSet<Place> = HashSet::new();
        for p in &out.puts {
            let can = !able.contains(&p.place) && match p.place {
                Place::Field(t, k) => all && self.class_kind(t) == Some(ClassKind::Class) && self.has_field(t, k) == late::Has::Always
                    && self.c.adt(t).is_some_and(|(c, _)| open.iter().all(|d| !self.c.derives(c, *d) && !self.c.derives(*d, c))),
                Place::Var(i, l) => {
                    let x = &self.c.insts[i as usize];
                    !x.is_gen && x.body.locals[l as usize].store == Store::Plain && !x.body.params.contains(&l)
                }
            };
            if can {
                able.insert(p.place);
            }
        }
        // what is given to a parameter that somebody keeps is kept
        loop {
            let more: Vec<Place> = out.given.iter().filter(|(p, v)| !out.kept.contains(p) && v.iter().any(|(i, l)| out.kept.contains(&Place::Var(*i, *l)))).map(|x| *x.0).collect();
            if more.is_empty() {
                break;
            }
            out.kept.extend(more);
        }
        let mut lone: Vec<(&Put, New)> = vec![];
        for p in &out.puts {
            if able.contains(&p.place) && !out.kept.contains(&p.place) {
                let at = (p.inst, p.value as usize);
                lone.push((p, if self.fresh.contains(&at) { New::Fresh } else { New::Any }));
            }
        }
        // a place that never gets anything of its own has nothing to give back, and neither has one that gets a value once
        let useful: HashSet<Place> = lone.iter().filter(|(p, n)| *n != New::Any && (p.again || matches!(p.place, Place::Field(..)))).map(|x| x.0.place).collect();
        let found: Vec<((InstId, usize), New)> = lone.into_iter().filter(|x| useful.contains(&x.0.place)).map(|(p, n)| ((p.inst, p.value as usize), n)).collect();
        self.lone.extend(found);
    }

    fn uses_block(&self, w: &mut Walk, b: &[TS], out: &mut Found) {
        for s in b {
            self.uses_stmt(w, s, out);
        }
    }
    fn uses_inner(&self, w: &mut Walk, b: &[TS], out: &mut Found) {
        let reads = std::mem::take(&mut w.reads);
        w.loops += 1; // whatever is in there may run again, or not at all
        self.uses_block(w, b, out);
        w.loops -= 1;
        w.reads = reads;
    }
    fn uses_stmt(&self, w: &mut Walk, s: &TS, out: &mut Found) {
        w.reads.clear();
        // the expressions of the statement itself, without the assignment, which comes last
        let mut own: Vec<*const TE> = vec![];
        stmts::walk(s, &mut |e| own.push(e), &mut |_| {});
        match &s.k {
            SX::Set(p, v) => {
                if let Some(place) = self.place_of(w, p) {
                    if let TX::Field(b, ..) = &p.k {
                        self.uses(w, b, &Use::Look, out);
                    }
                    if w.apart || w.inner || matches!(place, Place::Var(_, l) if w.held.contains(&l)) {
                        out.kept.insert(place);
                    }
                    let again = w.loops > 0 || out.puts.iter().any(|x| x.place == place);
                    out.puts.push(Put { place, inst: w.inst, value: v, again });
                } else {
                    self.uses_place(w, p, out);
                }
                self.uses(w, v, &Use::Keep, out);
            }
            SX::Aug(p, _, v) => {
                match self.place_of(w, p) {
                    // `xs += ys` keeps the list; a text gets longer where it is, or in new memory that is not noted
                    Some(place) => {
                        if let TX::Field(b, ..) = &p.k {
                            self.uses(w, b, &Use::Look, out);
                        }
                        if w.apart {
                            out.kept.insert(place);
                        }
                        if let Place::Field(t, k) = place {
                            w.reads.push((t, k));
                        }
                    }
                    None => self.uses_place(w, p, out),
                }
                self.uses(w, v, &Use::Keep, out);
            }
            SX::Expr(e) => self.uses(w, e, &Use::Look, out),
            SX::If(c, a, b) => {
                self.uses(w, c, &Use::Look, out);
                self.uses_inner(w, a, out);
                self.uses_inner(w, b, out);
            }
            SX::While(c, a, b) => {
                self.uses(w, c, &Use::Look, out);
                self.uses_inner(w, a, out);
                self.uses_inner(w, b, out);
            }
            SX::For(srcs, a, b) => {
                let depth = w.held.len();
                for x in srcs {
                    let looks = matches!(x.kind, Src::Range | Src::RevRange | Src::Count) || matches!(x.kind, Src::List | Src::RevList | Src::Str) && match &x.e[0].k {
                        TX::Op("str.encode", v) => matches!(v[0].k, TX::Local(_) | TX::Field(..)),
                        k => matches!(k, TX::Local(_) | TX::Field(..)),
                    };
                    for e in &x.e {
                        self.uses(w, e, if looks { &Use::Look } else { &Use::Keep }, out);
                        stmts::each_expr(e, &mut |e| if let TX::Local(l) = e.k { w.held.push(l) });
                    }
                    // a generator walks on after others have run
                    if self.c.insts[w.inst as usize].is_gen {
                        x.e.iter().for_each(|e| self.uses(w, e, &Use::Keep, out));
                    }
                }
                // the same place for every round of the loop: nothing in it may store there
                self.stored_meanwhile(w, &own, Some((srcs, a)), out);
                self.uses_inner(w, a, out);
                w.held.truncate(depth);
                self.uses_inner(w, b, out);
            }
            SX::ParFor { lo, hi, body, captures, .. } => {
                self.uses(w, lo, &Use::Look, out);
                self.uses(w, hi, &Use::Look, out);
                out.kept.extend(captures.iter().map(|l| Place::Var(w.inst, *l)));
                let apart = std::mem::replace(&mut w.apart, true);
                self.uses_inner(w, body, out);
                w.apart = apart;
            }
            SX::Arms(v) => {
                for a in v {
                    self.uses(w, &a.cond, &Use::Look, out);
                    self.uses_inner(w, &a.binds, out);
                    if let Some(g) = &a.guard {
                        self.uses(w, g, &Use::Look, out);
                    }
                    self.uses_inner(w, &a.body, out);
                }
            }
            SX::Try { body, handlers, orelse, finally } => {
                self.uses_inner(w, body, out);
                handlers.iter().for_each(|h| self.uses_inner(w, &h.body, out));
                self.uses_inner(w, orelse, out);
                self.uses_inner(w, finally, out);
            }
            SX::Block(b) => self.uses_inner(w, b, out),
            SX::Return(e) | SX::Raise(e) => e.iter().for_each(|e| {
                // the text may take the memory of the bytes over (last_decode in own.rs)
                if let TX::Op("bytes.decode", v) = &e.k {
                    self.uses(w, &v[0], &Use::Keep, out);
                }
                self.uses(w, e, &Use::Keep, out);
            }),
            SX::Yield(e) => self.uses(w, e, &Use::Keep, out),
            SX::Break | SX::Continue => {}
        }
        self.stored_meanwhile(w, &own, None, out);
    }

    /// While these expressions are worked out, or while the rounds of a loop run, can something store a new value in a field that is being looked at?
    fn stored_meanwhile(&self, w: &Walk, own: &[*const TE], rounds: Option<(&[LoopSrc], &[TS])>, out: &mut Found) {
        if w.reads.is_empty() {
            return;
        }
        let mut c = changes::Changes::default();
        // SAFETY: the pointers refer into the statement
        own.iter().for_each(|e| c.add(&self.expr_changes(unsafe { &**e })));
        if let Some((srcs, b)) = rounds {
            c.add(&self.total_changes(b));
            c.unknown |= srcs.iter().any(|s| self.runs_code(s)); // zip(self.items, numbers()): the generator runs between the rounds
        }
        out.kept.extend(w.reads.iter().filter(|f| c.unknown || c.fields.contains(f)).map(|f| Place::Field(f.0, f.1)));
    }

    fn place_of(&self, w: &Walk, p: &TE) -> Option<Place> {
        if !self.c.moves_out(p.ty) {
            return None;
        }
        match &p.k {
            TX::Local(l) => Some(Place::Var(w.inst, *l)),
            TX::Field(b, k, _) if !self.is_struct(b.ty) => self.field_owner(b.ty, *k).map(|t| Place::Field(t, *k)),
            _ => None,
        }
    }
    /// Any other place that something is stored in: `xs[i]` looks at xs, and a dict keeps the key.
    fn uses_place(&self, w: &mut Walk, p: &TE, out: &mut Found) {
        match &p.k {
            TX::Index(b, i) => {
                self.uses(w, b, &Use::Look, out);
                self.uses(w, i, &Use::Keep, out);
            }
            TX::Field(b, ..) => self.uses(w, b, &Use::Look, out),
            _ => self.uses(w, p, &Use::Keep, out),
        }
    }

    fn uses_note(&self, w: &Walk, p: Place, u: &Use, out: &mut Found) {
        match u {
            Use::Look if !w.apart => {}
            Use::To(v) if !w.apart => out.given.entry(p).or_default().extend(v.iter()),
            _ => drop(out.kept.insert(p)),
        }
    }
    /// Looks at an expression whose value is used like that.
    fn uses(&self, w: &mut Walk, e: &TE, u: &Use, out: &mut Found) {
        if let Some(p) = self.place_of(w, e) {
            self.uses_note(w, p, u, out);
            if let Place::Field(t, k) = p {
                w.reads.push((t, k));
            }
        }
        match &e.k {
            TX::Local(_) => {}
            TX::Field(b, ..) => self.uses(w, b, &Use::Look, out),
            // the value itself
            TX::Some(a) | TX::Unwrap(a, _) | TX::Cast(a, _) => self.uses(w, a, u, out),
            TX::Op("local.checked", v) => self.uses(w, &v[0], u, out),
            // the bytes may be those of the text itself, and a part of them, or a text made of them, may be so for ever (part_of_text and last_decode in own.rs)
            TX::Op("str.encode", v) => self.uses(w, &v[0], u, out),
            TX::Op("bytes.decode" | "bytes.decode_lossy", v) if matches!(v[0].k, TX::Local(_) | TX::Field(..)) => self.uses(w, &v[0], &Use::Look, out),
            TX::Cond(c, a, b) => {
                self.uses(w, c, &Use::Look, out);
                self.uses(w, a, u, out);
                self.uses(w, b, u, out);
            }
            TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) => {
                self.uses(w, a, u, out);
                self.uses(w, b, u, out);
            }
            TX::Block(b, r) => {
                self.uses_nested(w, b, out);
                self.uses(w, r, u, out);
            }
            // a character of a text is a short text, which needs no memory
            TX::Index(a, b) | TX::Cmp(_, a, b) => {
                self.uses(w, a, &Use::Look, out);
                self.uses(w, b, &Use::Look, out);
            }
            TX::Truthy(a) | TX::Not(a) | TX::IsNone(a) | TX::Num(a) | TX::Neg(a) | TX::Inv(a) => self.uses(w, a, &Use::Look, out),
            TX::Op(n, v) if LOOKS.contains(n) => v.iter().for_each(|x| self.uses(w, x, &Use::Look, out)),
            TX::Op(n, v) if CHANGES.contains(n) => v.iter().enumerate().for_each(|(k, x)| self.uses(w, x, if k == 0 { &Use::Look } else { &Use::Keep }, out)),
            TX::Call(i, v) => self.uses_args(w, &[*i], v, out),
            TX::CallVirt(f, v) => {
                let impls: Vec<InstId> = self.c.virts[*f as usize].impls.iter().map(|x| x.1).collect();
                self.uses_args(w, &impls, v, out);
            }
            TX::CallItem(i, env, v) => {
                self.uses(w, env, &Use::Keep, out);
                self.uses_args(w, &[*i], v, out);
            }
            // another thread, or one that takes turns with this one
            TX::Spawn(c) => {
                let apart = std::mem::replace(&mut w.apart, true);
                self.uses(w, c, &Use::Keep, out);
                w.apart = apart;
            }
            _ => {
                if let TX::Walrus(l, _) = &e.k {
                    out.kept.insert(Place::Var(w.inst, *l));
                }
                let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
                stmts::walk_expr(e, &mut |x| es.push(x), &mut |b| bs.push(b));
                // SAFETY: the pointers refer into `e`
                bs.into_iter().for_each(|b| self.uses_nested(w, unsafe { &*b }, out));
                es.into_iter().for_each(|x| self.uses(w, unsafe { &*x }, &Use::Keep, out));
            }
        }
    }
    /// Statements inside of an expression
    fn uses_nested(&self, w: &mut Walk, b: &[TS], out: &mut Found) {
        let inner = std::mem::replace(&mut w.inner, true);
        self.uses_inner(w, b, out);
        w.inner = inner;
    }
    /// Arguments of a call: the last ones belong to the declared parameters.
    fn uses_args(&self, w: &mut Walk, to: &[InstId], v: &[TE], out: &mut Found) {
        for (back, x) in v.iter().rev().enumerate() {
            let params: Option<Vec<(InstId, LocalId)>> = to.iter().map(|i| {
                let i = self.canon_of(*i);
                let f = &self.c.insts[i as usize];
                let l = *f.body.params.iter().rev().nth(back)?;
                (!f.is_gen && f.body.locals[l as usize].store == Store::Plain).then_some((i, l))
            }).collect();
            let u = params.map_or(Use::Keep, |v| Use::To(Rc::new(v)));
            self.uses(w, x, &u, out);
        }
    }

    // ---------------------------------------------------------------- code

    /// `p = v` for a lone place
    pub(super) fn set_lone(&mut self, o: &mut String, p: &TE, v: &TE) -> bool {
        let Some(new) = self.lone.get(&(self.f.inst, v as *const TE as usize)).copied() else { return false };
        let var = matches!(p.k, TX::Local(_));
        // in a region the variable still has the address of what went back with the last round
        if var && self.f.cleanups.iter().any(|c| c.region.is_some()) {
            return false;
        }
        let (s, old, ct) = (self.tmp(), self.tmp(), self.cty(p.ty));
        let since = match new {
            New::Any => "CY_SHARED",
            New::Fresh => &s,
        }.to_string();
        let replaced = if self.c.t.sh(p.ty) == STR { "bg_text_replaced".to_string() } else { format!("{}_replaced", self.tname(p.ty)) };
        if var {
            // nothing in the value can store something else in the variable
            let place = self.place(p);
            writeln!(o, "{{ const u64 {s} = cy_th.serial; {ct} {old} = {place};").unwrap();
            self.set_plain(o, p, v);
            writeln!(o, "{replaced}({old}, {place}, {since}); }}").unwrap();
        } else {
            // the value first: working it out may replace the old one, too
            let (x, at) = (self.tmp(), self.tmp());
            let value = self.ex(v);
            let place = self.place(p);
            writeln!(o, "{{ const u64 {s} = cy_th.serial; {ct} {x} = {value}; {ct}* const {at} = &{place}; {ct} {old} = *{at}; *{at} = {x}; {replaced}({old}, {x}, {since}); }}").unwrap();
        }
        true
    }
}
