//! What may change when a function is called: elements and lengths of lists, fields and global variables. The checks of a loop can move in front
//! of it when nothing in the loop changes the lists that it reads (nest.rs), and what is known about the length of a list holds until something
//! may change it (ranges.rs).
//!
//! Lists are told apart by their type, fields by the class that declares them and their place in it. Whatever is not listed here counts as
//! unknown, which means that anything may change.
use super::sites::{LOOKS, MAKES, RESIZES, WRITES};
use super::*;
use crate::ast::BinOp;
use std::rc::Rc;

/// Tree nodes of a function that is always put into the place of its call
const TINY: usize = 160;

#[derive(Default, Clone)]
pub struct Changes {
    /// Generators, function values, other threads, methods that are called for comparing or showing objects, C code that gets addresses
    pub unknown: bool,
    /// The garbage collector may run
    pub allocates: bool,
    /// List types with elements that are replaced, and those with lists that get longer or shorter
    pub elems: HashSet<Ty>,
    pub sizes: HashSet<Ty>,
    pub fields: HashSet<(Ty, u32)>,
    pub globals: HashSet<u32>,
    calls: Vec<InstId>,
}

impl Changes {
    /// Anything may happen.
    pub fn all() -> Changes {
        Changes { unknown: true, allocates: true, ..Changes::default() }
    }
    pub fn add(&mut self, c: &Changes) {
        self.unknown |= c.unknown;
        self.allocates |= c.allocates;
        self.elems.extend(&c.elems);
        self.sizes.extend(&c.sizes);
        self.fields.extend(&c.fields);
        self.globals.extend(&c.globals);
    }
}

/// Operations that neither change anything that is listed above nor allocate
const QUIET: &[&str] = &[
    "len", "prefetch", "list.made", "ord", "abs", "round", "round.n", "min2", "max2", "hash", "in.str", "in.list", "in.set", "in.dict", "list.count", "list.index", "unpack.check", "nullptr", "powmod",
    "int.bit_length", "int.bit_count", "float.is_integer", "float.quotient", "local.mark", "local.checked", "same.type", "type.below", "hash.id", "same.object", "field.has", "never",
    "fuse.failed", "item.size", "gpu.glsl", "gpu.fits",
];
/// Operations that make something new, or change dictionaries, sets, files and the like
const NEW: &[&str] = &["repeat", "list.zeroed", "list.unset", "list.copy", "dict.get", "dict.get_or", "dict.pop", "dict.pop_or", "dict.pop_opt", "dict.setdefault", "dict.values", "dict.items", "dict.popitem", "dict.update", "dict.merge",
    "dict.popfirst", "dict.move", "dict.entry", "dict.value", "clone"];

impl Gen<'_> {
    /// Looks at every function while the bodies are still there: writing the code of a function takes its body away.
    pub fn find_changes(&mut self) {
        self.soft = (0..self.c.insts.len()).map(|i| self.is_soft(i, false, 0)).collect();
        self.fills = (0..self.c.insts.len()).map(|i| self.is_soft(i, true, 0)).collect();
        self.tiny = (0..self.c.insts.len()).map(|i| {
            let n = std::cell::Cell::new(0);
            if self.soft[i] || self.fills[i] { super::stmts::deep(&self.c.insts[i].body.stmts, &mut |_| n.set(n.get() + 1), &mut |_| n.set(n.get() + 1)) }
            (1..=TINY).contains(&n.get())
        }).collect();
        self.list_views = (0..self.c.insts.len()).map(|i| self.is_view(i)).collect();
        self.own_changes = (0..self.c.insts.len()).map(|i| {
            let x = &self.c.insts[i];
            // a call of a generator only makes the object
            if x.is_gen { Changes { allocates: true, ..Changes::default() } } else { self.changes_of(&x.body.stmts) }
        }).collect();
    }

    /// THE RULE for everything that keeps a value, an address or a test across a piece of code: while a program waits, its other threads run (those of the modules
    /// threading, asyncio, queue ..., which take turns), and so do its functions for signals. What they can reach may be another thing afterwards, so whatever may
    /// wait may change anything. Which C function waits is not asked: all of them count, except those of math and bits, which are known. This is the only place
    /// that decides it; whoever judges calls by himself (sites/headers.rs) asks here, too.
    pub fn waits(&self, e: &TE) -> bool {
        self.other_code && match &e.k {
            TX::CallExtern(i, _) => self.math_name(*i).is_none() && self.c.bits_function(*i).is_none(),
            TX::Op(n, _) => ["file.", "task.", "chan."].iter().any(|x| n.starts_with(x)) || matches!(*n, "input" | "open" | "print" | "eprint" | "flush"),
            _ => false,
        }
    }
    /// What a call of `i` may change, with everything that it calls
    pub fn call_changes(&self, i: InstId) -> Rc<Changes> {
        if let Some(c) = self.all_changes.borrow().get(&i) {
            return c.clone();
        }
        let (mut all, mut seen, mut todo) = (Changes::default(), HashSet::from([i]), vec![i]);
        while let Some(x) = todo.pop() {
            let Some(own) = self.own_changes.get(x as usize) else {
                all.unknown = true; // made after the bodies were looked at
                break;
            };
            all.add(own);
            if all.unknown || seen.len() > 2000 {
                all.unknown = true;
                break;
            }
            todo.extend(own.calls.iter().copied().filter(|c| seen.insert(*c)));
        }
        let all = Rc::new(all);
        self.all_changes.borrow_mut().insert(i, all.clone());
        all
    }
    /// Adds what the functions change that are called there.
    pub fn add_calls(&self, c: &mut Changes) {
        for i in std::mem::take(&mut c.calls) {
            c.add(&self.call_changes(i));
        }
    }
    /// What these statements may change, with everything that they call
    pub fn total_changes(&self, b: &[TS]) -> Changes {
        let mut all = self.changes_of(b);
        self.add_calls(&mut all);
        all
    }
    /// The same for whoever knows only lists that are there already: those that a called function makes for itself do not count (effects/regions.rs tells what it may change besides).
    pub fn outside_changes(&self, b: &[TS]) -> Changes {
        let mut all = self.changes_of(b);
        for i in std::mem::take(&mut all.calls) {
            let mut c = (*self.call_changes(i)).clone();
            // UNIT stands for a global variable or what hangs on one
            if let Some(v) = self.changed.get(&i).filter(|v| v.iter().all(|t| t.is_some_and(|t| t != UNIT))) {
                let outside: HashSet<Ty> = v.iter().flatten().map(|t| self.c.t.sh(*t)).collect();
                c.sizes.retain(|t| outside.contains(t));
                c.elems.retain(|t| outside.contains(t));
            }
            all.add(&c);
        }
        all
    }
    /// While a loop with these statements walks over `list`, does it keep its elements where they are? Then: may the collector run?
    pub fn stays(&self, list: &TE, b: &[TS]) -> Option<bool> { self.stays_but(list, b, &|_, _| false) }
    /// Do these statements change length and place of the list in the variable `l` only by `l.append(x)`?
    pub fn grows_alone(&self, l: LocalId, list: &TE, s: &TS) -> bool {
        self.stays_but(list, std::slice::from_ref(s), &|n, v| n == "list.append" && matches!(v[0].k, TX::Local(m) if m == l)).is_some()
    }
    fn stays_but(&self, list: &TE, b: &[TS], known: &dyn Fn(&str, &[TE]) -> bool) -> Option<bool> {
        let c = std::cell::RefCell::new(Changes::default());
        let hit = std::cell::Cell::new(false);
        stmts::deep(b, &mut |e| match &e.k {
            TX::Op(n, v) if RESIZES.contains(n) => {
                c.borrow_mut().allocates = true;
                c.borrow_mut().unknown |= self.compares(n, v);
                hit.set(hit.get() || !known(n, v) && self.may_be_same(&v[0], list));
            }
            _ => self.expr_change(&mut c.borrow_mut(), e),
        }, &mut |s| self.stmt_change(&mut c.borrow_mut(), s));
        let mut c = c.into_inner();
        self.add_calls(&mut c);
        (!hit.get() && !c.unknown && !c.sizes.contains(&self.c.t.sh(list.ty))).then_some(c.allocates)
    }
    /// Does this operation, which changes a list, call methods of the program: __eq__ in xs.remove(x), __lt__ in xs.sort()?
    pub(super) fn compares(&self, n: &str, v: &[TE]) -> bool { matches!(n, "list.remove" | "list.sort" | "list.sort_by") && v.iter().any(|x| self.user_code(x.ty) || matches!(self.c.t.k(x.ty), TyK::Fn(..) | TyK::Item(_))) }
    /// A method of an element of `list` gets its address. Can the element move before the method ends, because its list gets longer?
    pub fn element_moves(&self, list: &TE, method: InstId, args: &[&TE]) -> bool {
        let t = self.c.t.sh(list.ty);
        let hit = |c: &Changes| c.unknown || c.sizes.contains(&t);
        hit(&self.call_changes(self.canon_of(method))) || args.iter().any(|e| hit(&self.expr_changes(e)))
    }
    /// The lists whose elements or length these statements change themselves, and the types of those that the functions change which they call;
    /// None: nobody knows
    pub fn changed_lists<'e>(&self, b: &'e [TS]) -> Option<(Vec<&'e TE>, Changes)> {
        let c = std::cell::RefCell::new(Changes::default());
        let lists = std::cell::RefCell::new(Vec::<*const TE>::new());
        stmts::deep(b, &mut |e| match &e.k {
            TX::Op(n, v) if RESIZES.contains(n) || WRITES.contains(n) && *n != "list.ptr" => {
                c.borrow_mut().unknown |= self.compares(n, v);
                lists.borrow_mut().push(&v[0]);
            }
            _ => self.expr_change(&mut c.borrow_mut(), e),
        }, &mut |s| match &s.k {
            SX::Set(TE { k: TX::Index(l, _), .. }, _) | SX::Aug(TE { k: TX::Index(l, _), .. }, ..) if matches!(self.c.t.k(l.ty), TyK::List(_)) => lists.borrow_mut().push(&**l),
            _ => self.stmt_change(&mut c.borrow_mut(), s),
        });
        let mut c = c.into_inner();
        self.add_calls(&mut c);
        // SAFETY: they are parts of `b`
        (!c.unknown).then(|| (lists.into_inner().into_iter().map(|e| unsafe { &*e }).collect(), c))
    }
    pub fn expr_changes(&self, e: &TE) -> Changes {
        let mut all = Changes::default();
        stmts::each_expr(e, &mut |x| self.expr_change(&mut all, x));
        // statements inside of the expression, such as those of a comprehension
        stmts::each_expr(e, &mut |x| if let TX::Block(b, _) = &x.k { b.iter().for_each(|s| self.deep_change(&mut all, s)) });
        self.add_calls(&mut all);
        all
    }
    /// What the operation at the top of an expression may change, without its operands
    pub fn node_changes(&self, e: &TE) -> Changes {
        let mut all = Changes::default();
        self.expr_change(&mut all, e);
        self.add_calls(&mut all);
        all
    }
    fn deep_change(&self, c: &mut Changes, s: &TS) {
        stmts::deep(std::slice::from_ref(s), &mut |_| {}, &mut |s| self.stmt_change(c, s));
    }

    fn changes_of(&self, b: &[TS]) -> Changes {
        let c = std::cell::RefCell::new(Changes::default());
        stmts::deep(b, &mut |e| self.expr_change(&mut c.borrow_mut(), e), &mut |s| self.stmt_change(&mut c.borrow_mut(), s));
        c.into_inner()
    }

    pub fn stmt_change(&self, c: &mut Changes, s: &TS) {
        match &s.k {
            SX::Set(p, _) | SX::Aug(p, ..) => self.place_change(c, p),
            SX::For(srcs, ..) => {
                c.unknown |= srcs.iter().any(|s| matches!(s.kind, Src::Iter | Src::Chan));
                c.allocates |= srcs.iter().any(|s| matches!(s.kind, Src::Str | Src::File));
            }
            // whoever asked for the value runs now, and may have been given a list
            SX::Yield(_) => (c.unknown, c.allocates) = (true, true),
            SX::ParFor { .. } => c.unknown = true,
            SX::Raise(_) => c.allocates = true,
            SX::Expr(_) | SX::If(..) | SX::While(..) | SX::Arms(_) | SX::Return(_) | SX::Break | SX::Continue | SX::Try { .. } | SX::Block(_) => {}
        }
    }
    /// Something is stored in this place, or a method gets its address.
    fn place_change(&self, c: &mut Changes, p: &TE) {
        match &p.k {
            TX::Local(_) => {}
            TX::Global { id, .. } => {
                c.globals.insert(*id);
            }
            TX::Field(b, ..) if self.is_struct(b.ty) => self.place_change(c, b),
            TX::Field(b, k, _) => match self.field_owner(b.ty, *k) {
                Some(t) => {
                    c.fields.insert((t, *k));
                }
                None => c.unknown = true,
            },
            TX::Unwrap(b, _) => self.place_change(c, b),
            TX::Op("local.checked", v) => self.place_change(c, &v[0]),
            TX::Index(b, _) => match self.c.t.k(b.ty) {
                TyK::List(_) => {
                    c.elems.insert(self.c.t.sh(b.ty));
                }
                TyK::Dict(..) => {
                    c.allocates = true;
                    c.unknown |= self.user_code(b.ty);
                }
                _ => c.unknown = true,
            },
            _ => c.unknown = true,
        }
    }

    pub fn expr_change(&self, c: &mut Changes, e: &TE) {
        if self.waits(e) {
            (c.unknown, c.allocates) = (true, true);
        }
        match &e.k {
            TX::Call(i, v) => {
                c.calls.push(self.canon_of(*i));
                if self.self_by_ptr(*i) && v.first().is_some_and(|x| self.is_lvalue(x)) {
                    self.place_change(c, &v[0]);
                }
            }
            TX::CallItem(i, ..) => c.calls.push(self.canon_of(*i)),
            TX::CallVirt(v, _) => c.calls.extend(self.c.virts[*v as usize].impls.iter().map(|x| self.canon_of(x.1))),
            TX::CallFn(..) | TX::Spawn(_) => c.unknown = true,
            // functions of the module bits
            TX::CallExtern(i, v) if self.c.bits_function(*i).is_some() => {
                let (n, list) = (self.c.bits_function(*i).unwrap_or_default(), v.first().map(|x| self.c.t.sh(x.ty)));
                if n.starts_with("cyb_store") || n == "cyb_append" {
                    c.elems.extend(list);
                }
                if n == "cyb_append" {
                    c.allocates = true;
                    c.sizes.extend(list);
                }
            }
            TX::CallExtern(i, _) => {
                let x = &self.c.externs[*i as usize];
                c.unknown |= self.math_name(*i).is_none() && x.params.iter().chain([&x.ret]).any(|t| !matches!(self.c.t.k(*t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool | TyK::Unit));
            }
            TX::New(init, ..) => {
                c.allocates |= !self.is_struct(e.ty);
                c.calls.extend(init.iter().map(|i| self.canon_of(*i)));
            }
            // the same condition as in `eff`: an enum that is a value, or a case without values, needs no memory
            TX::Variant(_, v) => c.allocates |= !v.is_empty() && self.is_ptr(e.ty),
            TX::List(_) | TX::Set(_) | TX::Dict(_) | TX::MakeItem(..) | TX::ItemFn(..) | TX::Slice(..) | TX::Bytes(_) => {
                c.allocates = true;
                c.unknown |= matches!(e.k, TX::Set(_) | TX::Dict(_)) && self.user_code(e.ty);
            }
            TX::FStr(p) => {
                c.allocates = true;
                c.unknown |= p.iter().any(|x| matches!(x, FP::Val(v, ..) if self.user_code(v.ty)));
            }
            TX::Cmp(_, a, _) => c.unknown |= self.user_code(a.ty),
            TX::Index(b, _) => {
                c.allocates |= self.c.t.sh(b.ty) == STR;
                c.unknown |= matches!(self.c.t.k(b.ty), TyK::Dict(..)) && self.user_code(b.ty);
            }
            TX::Bin(op, a, _) => c.allocates |= !self.c.t.is_num(a.ty) && !matches!(op, BinOp::And | BinOp::Or | BinOp::Xor) || matches!(self.c.t.k(a.ty), TyK::Set(_)),
            TX::Op("name.del", v) => if let TX::Global { id, .. } = v[0].k {
                c.globals.insert(id);
            },
            TX::WalrusGlobal(g, _) => {
                c.globals.insert(*g);
            }
            // the graphics card may have written into lists, and other threads wait for it
            TX::Op(n, _) if n.starts_with("gpu.") && !QUIET.contains(n) => (c.unknown, c.allocates) = (true, true),
            TX::Op(n, v) => {
                let own = v.iter().any(|x| self.user_code(x.ty));
                // it may call a function that it gets
                c.unknown |= v.iter().any(|x| matches!(self.c.t.k(x.ty), TyK::Fn(..) | TyK::Item(_)));
                let first = v.first().map(|x| self.c.t.sh(x.ty));
                c.unknown |= own && !matches!(*n, "len" | "local.mark" | "local.checked" | "nullptr" | "list.append" | "list.pop" | "list.reserve" | "list.clear" | "list.reverse" | "list.zeroed" | "list.copy" | "repeat");
                if RESIZES.contains(n) {
                    c.allocates = true;
                    c.sizes.extend(first);
                    c.elems.extend(first);
                } else if WRITES.contains(n) && *n != "list.ptr" {
                    c.allocates = true;
                    c.elems.extend(first);
                } else if MAKES.contains(n) || n.starts_with("str.") || NEW.contains(n) {
                    c.allocates = true;
                } else if !QUIET.contains(n) {
                    c.allocates = true;
                    c.unknown |= !LOOKS.contains(n) || matches!(*n, "iter.suspended" | "iter.finish" | "chan.close" | "chan.new" | "task.done" | "global.set" | "field.del");
                }
            }
            // Without a `_`: whoever adds a node to the tree has to think about what it changes.
            TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bool(_) | TX::None | TX::Local(_) | TX::Global { .. } | TX::Num(_) | TX::Some(_) | TX::Unwrap(..) | TX::IsNone(_) | TX::Cast(..) | TX::ItemFnLater(..)
            | TX::SelfItem | TX::EnvGet(..) | TX::Neg(_) | TX::Inv(_) | TX::Not(_) | TX::And(..) | TX::Or(..) | TX::Truthy(_) | TX::Cond(..) | TX::Coalesce(..) | TX::Tuple(_) | TX::Block(..)
            | TX::VariantIs(..) | TX::VariantField(..) | TX::Field(..) | TX::TupleGet(..) | TX::IsInst(..) | TX::Walrus(..) => {}
        }
    }
}
