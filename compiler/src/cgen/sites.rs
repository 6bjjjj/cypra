//! Which list objects can an expression stand for? Every place in the program that creates a list is a *site*. A list that is stored somewhere
//! may come out wherever that place is read, so the sites flow along assignments, parameters, results, fields and elements until nothing
//! changes any more (an inclusion-based points-to analysis of the whole program). Two facts follow for the generated code:
//!
//! * a list that no operation makes longer or shorter, under whatever name, keeps the length it was created with;
//! * such a list that is stored in a field by the constructor, and only there, can live inside of the object, like an array in C; one that
//!   a global variable gets once can live in static memory, and one that only its function knows can live on the stack.
//!
//! Tuples, structs, dicts, iterators, function values and so on are described by one node per type and component, fields by one node per class
//! that declares them, the elements of lists of lists by one node per site. Whatever the analysis does not know flows to `LOST`: such lists
//! may change in every way. A forgotten case would make programs wrong, so the default of every `match` here is the careful answer.
use super::exprs::const_val;
use super::*;
use crate::ast::BinOp;
use crate::effects::order::Var;
use std::rc::Rc;

mod headers;
use headers::{Origin, Put, When};

type Node = u32;
type SiteId = u32;

/// Node of everything that unknown code may see or produce, and the one site that stands for lists of unknown origin.
const LOST: Node = 0;
const ANY: SiteId = 0;

/// Larger lists stay on their own.
const MAX_INSIDE: i64 = 1 << 18;
/// Whoever keeps a list that is inside of an object keeps the whole object. When something else than an ordinary variable may hold the list, all
/// lists inside of the object must be small, in bytes together, and the object must not lead to others.
const MAX_KEPT: i64 = 1 << 10;
/// Bytes of the elements of a list on the stack
const MAX_FRAME: i64 = 1 << 10;
/// Up to this many bytes a list that a function makes once is on the stack, too, and not in static memory: eight floats
const FEW_BYTES: i64 = 64;
/// Bytes of all lists in static memory together: it is never given back
const MAX_STATIC: i64 = 1 << 21;

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Key {
    Local(InstId, LocalId),
    Global(u32),
    /// Field k of the class or struct that declares it
    Field(Ty, u32),
    /// Component k of a tuple, dict, enum variant, function type, ...
    Part(Ty, u32),
    /// Captured variable k of a nested function
    Env(u32, u32),
    Ret(InstId),
}
/// Component number of the result of a function type
const RESULT: u32 = u32::MAX;

#[derive(Clone, Copy)]
enum Len {
    Unknown,
    Known(i64),
    /// As long as the lists of this node, times a number
    Like(Node, i64),
    Sum(Node, Node),
}

struct Site {
    len: Len,
    /// What the elements may be, when they are lists
    items: Node,
    /// The elements themselves, when all of them are in the program text
    text: Text,
    resized: bool,
    /// Some elements may be replaced
    written: bool,
    /// The final length, when it can never change
    fixed: Option<i64>,
    /// Has the elements of the list that `len` refers to
    copy: bool,
    home: Home,
}
/// Where the list is: anywhere but on the heap its elements follow its header.
#[derive(Clone, Copy, PartialEq)]
enum Home {
    Heap,
    Object,
    Static,
    Frame,
}

#[derive(Clone)]
enum Text {
    None,
    /// Constants
    Items(Rc<Vec<TE>>),
    /// Lists, each one the only one that this node can be
    Lists(Rc<Vec<Option<Node>>>),
}
/// Larger tables are not worth a second copy.
const MAX_TEXT: usize = 1 << 12;

#[derive(Default)]
struct Flow {
    has: HashSet<SiteId>,
    /// Sites that the successors have not seen yet
    fresh: Vec<SiteId>,
    to: Vec<Node>,
    /// The elements of these lists flow to ..., and get what is in ...
    loads: Vec<Node>,
    stores: Vec<Node>,
    waiting: bool,
}

/// An assignment to a field
struct Stored {
    inst: InstId,
    /// At the top level of an `__init__` that belongs to the declaring class, through its own `self`
    proper: bool,
    site: Option<SiteId>,
}

/// `x = [...]` for a variable: the new list may live on the stack or in static memory
struct Fresh {
    value: *const TE,
    site: SiteId,
    ty: Ty,
    inst: InstId,
    /// Not in a loop, and not in a part of the program that is emitted more than once
    once: bool,
    /// Lists that a loop around it walks over
    walked: Vec<Node>,
    /// A copy or the result of an operation, of interest for `settle_own` only
    result: bool,
}

#[derive(Default)]
pub struct Sites {
    pub on: bool,
    /// The program verifies all facts itself, see `verified`
    pub check: bool,
    sites: Vec<Site>,
    flows: Vec<Flow>,
    names: HashMap<Key, Node>,
    edges: HashSet<(Node, Node)>,
    work: Vec<Node>,
    /// Nodes whose lists get longer or shorter somewhere, and those with elements that are replaced
    resized: HashSet<Node>,
    written: HashSet<Node>,
    /// Nodes that stand for one new list
    made: HashMap<Node, SiteId>,
    stored: HashMap<(Ty, u32), Vec<Stored>>,
    /// Constructors that run in another way than as part of creating an object
    unusual: HashSet<InstId>,
    /// `super().__init__(...)` at the top level of a constructor: (caller, called constructor)
    supers: Vec<(InstId, InstId)>,
    fresh: Vec<Fresh>,
    /// How often each function is mentioned, and the calls (caller, called) that run at most once for each run of the caller
    mentions: HashMap<InstId, u32>,
    single_calls: Vec<(InstId, InstId)>,
    /// Values that make a list which lives in static memory or on the stack
    homes: HashMap<*const TE, (SiteId, InstId)>,
    /// Those that were emitted
    built: HashSet<SiteId>,
    /// Variables whose list only their function knows, and for how many elements it has room on the stack
    pub own: HashMap<(InstId, own::Var), i64>,
    /// The program has parallel loops
    parallel: bool,
    /// What spawned functions get
    packed: HashSet<Node>,
    /// Lists that live inside of objects: declaring class and field -> number of elements
    pub inside: HashMap<(Ty, u32), i64>,
    /// How fields get their lists, and those whose list has its header inside of the object
    puts: HashMap<(Ty, u32), Vec<Put>>,
    headers: HashSet<(Ty, u32)>,
    /// Those of them that get new lists later on and whose lists nobody else ever has
    lone: HashSet<(Ty, u32)>,
    /// Where the objects come from that are put into lists of this element type, and those that functions return
    elems: HashMap<Ty, Origin>,
    results: HashMap<InstId, Origin>,
    /// Functions that were looked at, or will be
    known: HashSet<InstId>,
    todo: Vec<InstId>,
    lost_types: HashSet<Ty>,
}

/// What is known about the value of a list expression
#[derive(Clone, Copy, Default, PartialEq)]
pub struct ListFacts {
    pub len: Option<i64>,
    /// The elements follow the header of the list in memory
    pub inside: bool,
    /// The list lives in the object that is at hand
    pub object: bool,
}

struct Walk<'a> {
    inst: InstId,
    body: &'a Body,
    item: Option<u32>,
    /// Statement of the function itself, not of a loop, `if` or `try` in it
    top: bool,
    own_init: Option<Ty>,
    /// Inside of a loop, or of a `try` whose parts are emitted several times
    again: bool,
    /// Lists that the loops around the current statement walk over
    walked: Vec<Node>,
    /// Variables with a new object that nothing else knows, and the fields of it that were read
    young: Vec<(LocalId, HashSet<u32>)>,
    /// The value of the current assignment is a list that was made for it.
    fresh: bool,
    /// Calls of append that were looked at together with their statement
    seen: HashSet<*const TE>,
}

impl Sites {
    fn node(&mut self) -> Node {
        self.flows.push(Flow::default());
        self.flows.len() as u32 - 1
    }
    fn at(&mut self, k: Key) -> Node {
        if let Some(n) = self.names.get(&k) {
            return *n;
        }
        let n = self.node();
        self.names.insert(k, n);
        n
    }
    fn put(&mut self, n: Node, s: SiteId) {
        let f = &mut self.flows[n as usize];
        if f.has.insert(s) {
            f.fresh.push(s);
            if !std::mem::replace(&mut f.waiting, true) {
                self.work.push(n);
            }
        }
    }
    fn edge(&mut self, from: Node, to: Node) {
        if from == to || !self.edges.insert((from, to)) {
            return;
        }
        self.flows[from as usize].to.push(to);
        for s in self.flows[from as usize].has.iter().copied().collect::<Vec<_>>() {
            self.put(to, s);
        }
    }
    fn load(&mut self, list: Node, to: Node) {
        self.flows[list as usize].loads.push(to);
        for s in self.flows[list as usize].has.iter().copied().collect::<Vec<_>>() {
            let items = self.sites[s as usize].items;
            self.edge(items, to);
        }
    }
    fn store(&mut self, list: Node, from: Node) {
        self.flows[list as usize].stores.push(from);
        for s in self.flows[list as usize].has.iter().copied().collect::<Vec<_>>() {
            let items = self.sites[s as usize].items;
            self.edge(from, items);
        }
    }
    /// A new list: node and site
    fn make(&mut self, len: Len) -> Node {
        let items = self.node();
        self.sites.push(Site { len, items, text: Text::None, resized: false, written: false, fixed: None, copy: false, home: Home::Heap });
        let (n, s) = (self.node(), self.sites.len() as u32 - 1);
        self.put(n, s);
        self.made.insert(n, s);
        n
    }
    fn solve(&mut self) {
        while let Some(n) = self.work.pop() {
            let f = &mut self.flows[n as usize];
            f.waiting = false;
            let fresh = std::mem::take(&mut f.fresh);
            let (to, loads, stores) = (f.to.clone(), f.loads.clone(), f.stores.clone());
            for s in fresh {
                for t in &to {
                    self.put(*t, s);
                }
                let items = self.sites[s as usize].items;
                for t in &loads {
                    self.edge(items, *t);
                }
                for t in &stores {
                    self.edge(*t, items);
                }
            }
        }
    }
    /// The only list that a node can be, when its elements never change
    fn single(&self, n: Node) -> Option<SiteId> {
        let has = &self.flows[n as usize].has;
        let s = has.iter().next().filter(|_| has.len() == 1)?;
        let x = &self.sites[*s as usize];
        (!x.resized && !x.written && x.fixed.is_some()).then_some(*s)
    }
    /// The length that all lists of a node have in common
    fn length(&self, n: Node) -> Option<i64> {
        self.common(self.flows[n as usize].has.iter().copied())
    }
    fn common(&self, sites: impl Iterator<Item = SiteId>) -> Option<i64> {
        let mut r = None;
        for s in sites {
            let l = self.sites[s as usize].fixed?;
            if r.is_some_and(|r| r != l) {
                return None;
            }
            r = Some(l);
        }
        r
    }
    fn lengths(&mut self) {
        for n in self.resized.clone() {
            for s in self.flows[n as usize].has.clone() {
                self.sites[s as usize].resized = true;
            }
        }
        for n in self.written.clone() {
            for s in self.flows[n as usize].has.clone() {
                self.sites[s as usize].written = true;
            }
        }
        for s in self.flows[LOST as usize].has.clone() {
            self.sites[s as usize].resized = true;
            self.sites[s as usize].written = true;
        }
        // Lengths that follow from other lengths. A length is only added when all it depends on are final, so that cycles stay unknown.
        loop {
            let mut changed = false;
            for i in 0..self.sites.len() {
                if self.sites[i].fixed.is_some() || self.sites[i].resized {
                    continue;
                }
                let l = match self.sites[i].len {
                    Len::Unknown => None,
                    Len::Known(n) => Some(n),
                    Len::Like(n, k) => self.length(n).and_then(|l| l.checked_mul(k.max(0))),
                    Len::Sum(a, b) => self.length(a).zip(self.length(b)).and_then(|(a, b)| a.checked_add(b)),
                };
                if l.is_some() {
                    self.sites[i].fixed = l;
                    changed = true;
                    // the text of copies and sums is made of other texts
                    let items = |n: Node| self.single(n).and_then(|s| if let Text::Items(v) = &self.sites[s as usize].text { Some(v.clone()) } else { None });
                    let both = match self.sites[i].len {
                        Len::Like(n, 1) if self.sites[i].copy => items(n).map(|v| v.to_vec()),
                        Len::Sum(a, b) => items(a).zip(items(b)).map(|(a, b)| a.iter().chain(b.iter()).cloned().collect()),
                        _ => None,
                    };
                    if let Some(v) = both.filter(|v: &Vec<TE>| v.len() <= MAX_TEXT) {
                        self.sites[i].text = Text::Items(Rc::new(v));
                    }
                }
            }
            if !changed {
                break;
            }
        }
    }
}

/// Operations that look at lists without changing or keeping them
pub const LOOKS: &[&str] = &[
    "len", "prefetch", "list.made", "item.size", "gpu.flush", "gpu.look", "gpu.touch", "gpu.glsl", "gpu.fits", "ord", "hex", "oct", "bin", "abs", "round", "round.n", "powmod", "chr", "hash", "id", "typename", "print", "eprint", "str", "repr", "input", "open",
    "in.str", "in.list", "in.set", "in.dict", "list.count", "list.index", "unpack.check", "nullptr", "raise", "never", "cstr", "int.parse", "float.parse",
    "int.bit_length", "int.bit_count", "float.is_integer", "bytes.decode", "str.join", "file.write_bytes", "file.write", "file.read", "file.readline", "file.flush",
    "file.close", "task.done", "chan.close", "chan.len", "chan.new", "dict.del", "dict.clear", "dict.copy",
    "set.add", "set.remove", "set.discard", "set.pop", "set.clear", "set.copy", "set.union", "set.intersection", "set.difference",
    "set.symmetric_difference", "set.issubset", "set.issuperset", "set.isdisjoint", "set.update",
    "flush", "global.set", "same.type", "type.below", "hash.id", "same.object", "local.mark", "name.del", "field.has", "field.del", "bytes.decode_lossy", "iter.suspended", "iter.finish", "iter.pass", "iter.begin",
];
/// Operations that change the number of elements, or move them to another place
pub const RESIZES: &[&str] = &[
    "list.append", "list.insert", "list.clear", "list.reserve", "list.pop", "list.pop_at", "list.remove", "list.extend", "list.set_slice", "list.del", "list.del_slice", "list.put",
];
/// Operations that replace elements; what C code does with the address of the elements is not known
pub const WRITES: &[&str] = &["list.reverse", "list.sort", "list.sort_by", "list.ptr"];
/// Operations that make a new list whose elements are not lists
pub const MAKES: &[&str] = &["str.split", "str.splitlines", "str.encode", "file.readlines", "file.read_bytes", "dict.keys"];

impl Gen<'_> {
    /// Runs the analysis; afterwards `list_facts` answers questions about expressions. For tests of the compiler, the environment variable
    /// CYPRA_LISTS switches it `off`, with all that builds on it (ranges.rs, inline.rs, toplevel.rs, blocks.rs), or makes the program `check`
    /// everything that was found out: it ends with exit code 97 at the first wrong fact.
    pub fn find_sites(&mut self) {
        let mode = std::env::var("CYPRA_LISTS").unwrap_or_default();
        // objects of the embedded Python can hold on to anything
        if self.c.uses_python || mode == "off" {
            return;
        }
        self.late_tables();
        let mut s = Sites { on: true, check: mode == "check", ..Sites::default() };
        let (lost, items) = (s.node(), s.node());
        s.sites.push(Site { len: Len::Unknown, items, text: Text::None, resized: true, written: true, fixed: None, copy: false, home: Home::Heap });
        s.put(lost, ANY);
        s.put(items, ANY);
        // unknown code may take lists out of lists and put others in
        s.flows[lost as usize].loads.push(lost);
        s.flows[lost as usize].stores.push(lost);
        self.sites = s;
        // every function that the program can reach, starting from its modules, its tests and the methods that generated code calls
        let mut roots: Vec<InstId> = self.c.inits.iter().copied().chain(self.c.tests.iter().map(|t| t.1)).chain(self.c.dunders.values().copied()).collect();
        roots.sort(); // the order gives the lists their numbers, and the same program must always become the same C code
        for i in roots {
            let i = self.canon(i);
            self.reach(i);
        }
        while let Some(i) = self.sites.todo.pop() {
            let body = std::mem::take(&mut self.c.insts[i as usize].body);
            let x = &self.c.insts[i as usize];
            let own_init = x.self_ty.filter(|_| x.def.name == "__init__" && x.item.is_none() && !x.is_gen);
            let mut w = Walk { inst: i, body: &body, item: x.item, top: true, own_init: own_init.map(|t| self.c.t.sh(t)), again: false, walked: vec![], young: vec![], fresh: false, seen: HashSet::new() };
            self.flow_block(&mut w, &body.stmts);
            self.c.insts[i as usize].body = body;
        }
        let mut s = std::mem::take(&mut self.sites);
        s.solve();
        s.lengths();
        self.sites = s;
        self.note_handed();
        let shared = self.shared_sites();
        self.settle_inside(&shared);
        self.settle_headers(&shared);
        self.settle_fresh();
        self.settle_own();
        // the graph is not needed any more
        self.sites.edges = HashSet::new();
        self.sites.flows.iter_mut().for_each(|f| (f.to, f.loads, f.stores) = (vec![], vec![], vec![]));
    }

    /// Every function that the program can reach; none when Python code takes part
    pub fn known_insts(&self) -> Vec<InstId> {
        let mut v: Vec<InstId> = self.sites.known.iter().copied().collect();
        v.sort();
        v
    }
    /// Was this function part of the analysis? Everything that is emitted has to be.
    pub fn assert_known(&self, i: InstId) {
        assert!(!self.sites.on || self.sites.known.contains(&i), "function {} was not analysed", self.c.insts[i as usize].name);
    }

    /// Lists that something else than a variable, a result or their field may hold
    fn shared_sites(&self) -> HashSet<SiteId> {
        let mut shared: HashSet<SiteId> = HashSet::new();
        let mut fields: HashMap<SiteId, u32> = HashMap::new();
        for (k, n) in &self.sites.names {
            let has = &self.sites.flows[*n as usize].has;
            match k {
                // the variables of a generator live as long as the generator
                Key::Local(i, _) if !self.c.insts[*i as usize].is_gen => {}
                Key::Ret(_) => {}
                Key::Field(..) => has.iter().for_each(|s| *fields.entry(*s).or_default() += 1),
                _ => shared.extend(has),
            }
        }
        for n in self.sites.packed.iter().copied().chain(self.sites.sites.iter().map(|s| s.items)) {
            shared.extend(&self.sites.flows[n as usize].has);
        }
        shared.extend(fields.into_iter().filter(|f| f.1 > 1).map(|f| f.0));
        shared
    }
    /// The types of all values that parallel loops can reach, by name: what stands in their bodies and in the functions that these call, with everything
    /// that such values contain. A list of one of these types may be shared by its address, or travel to another thread, so it stays an object of its own.
    /// None: an object of a class can be reached there, which may lead to anything, or it is not known what is called.
    pub(super) fn parallel_types(&mut self) -> Option<HashSet<String>> {
        if !self.c.uses_threads || !self.sites.parallel {
            return Some(HashSet::new());
        }
        let (types, todo, unknown) = (std::cell::RefCell::new(Vec::<Ty>::new()), std::cell::RefCell::new(Vec::<InstId>::new()), std::cell::Cell::new(false));
        let look = |b: &[TS]| stmts::deep(b, &mut |e| {
            types.borrow_mut().push(e.ty);
            match &e.k {
                TX::Call(f, _) | TX::CallItem(f, ..) | TX::New(Some(f), ..) | TX::ItemFn(_, f) => todo.borrow_mut().push(self.canon_of(*f)),
                TX::CallVirt(..) | TX::CallFn(..) | TX::ItemFnLater(..) | TX::Op("next" | "next.opt", _) => unknown.set(true),
                _ => {}
            }
        }, &mut |s| if let SX::For(v, ..) = &s.k {
            unknown.set(unknown.get() || v.iter().any(|s| s.kind == Src::Iter));
        });
        for i in &self.sites.known {
            let f = &self.c.insts[*i as usize].body;
            stmts::deep(&f.stmts, &mut |_| {}, &mut |s| if let SX::ParFor { body, captures, .. } = &s.k {
                types.borrow_mut().extend(captures.iter().map(|l| f.locals[*l as usize].ty));
                look(body);
            });
        }
        let mut seen: HashSet<InstId> = HashSet::new();
        loop {
            let Some(i) = todo.borrow_mut().pop() else { break };
            if seen.insert(i) {
                let f = &self.c.insts[i as usize].body;
                types.borrow_mut().extend(f.locals.iter().map(|l| l.ty));
                look(&f.stmts);
            }
        }
        let mut names: HashSet<String> = HashSet::new();
        let mut types = types.into_inner();
        while let Some(t) = types.pop() {
            if unknown.get() || self.c.t.open_var(t).is_some() {
                return None;
            }
            if !names.insert(self.c.t.show(t)) {
                continue;
            }
            match self.k(t) {
                TyK::List(x) | TyK::Set(x) | TyK::Opt(x) => types.push(x),
                TyK::Dict(a, b) => types.extend([a, b]),
                TyK::Tuple(v) => types.extend(v),
                TyK::Fn(..) | TyK::Iter(_) | TyK::Task(_) | TyK::Chan(_) | TyK::Py => return None,
                TyK::Adt(..) => {
                    if !matches!(self.class_kind(t), Some(ClassKind::Struct | ClassKind::Enum)) {
                        return None;
                    }
                    let ci = self.c.class_inst(t).ok()?;
                    let x = &self.c.class_insts[ci];
                    types.extend(x.fields.iter().map(|f| f.ty).chain(x.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1))));
                }
                _ => {}
            }
        }
        Some(names)
    }
    /// Chooses the fields whose list becomes a part of the object.
    fn settle_inside(&mut self, shared: &HashSet<SiteId>) {
        // parallel loops look for lists that they share by address
        let Some(shares) = self.parallel_types() else { return };
        // a constructor that is called by one that is unusual, or together with others, is unusual
        let supers = std::mem::take(&mut self.sites.supers);
        for (k, a) in supers.iter().enumerate() {
            if supers[..k].iter().any(|b| b.0 == a.0) {
                self.sites.unusual.insert(a.0);
            }
        }
        while let Some(x) = supers.iter().find(|x| self.sites.unusual.contains(&x.0) && !self.sites.unusual.contains(&x.1)) {
            self.sites.unusual.insert(x.1);
        }
        let stored = std::mem::take(&mut self.sites.stored);
        // declaring class and field -> number of elements, their bytes, may something else hold it?
        let mut found: HashMap<(Ty, u32), (i64, i64, bool)> = HashMap::new();
        for ((ty, k), stores) in &stored {
            let Ok(ci) = self.c.class_inst(*ty) else { continue };
            let f = self.c.class_insts[ci].fields[*k as usize].clone();
            if self.class_kind(*ty) != Some(ClassKind::Class) || self.has_field(*ty, *k) != late::Has::Always || shares.contains(&self.c.t.show(f.ty)) {
                continue;
            }
            let TyK::List(et) = self.k(f.ty) else { continue };
            if self.has_ptrs(et) {
                continue;
            }
            let mut insts = HashSet::new();
            let good = stores.iter().all(|s| s.proper && s.site.is_some() && insts.insert(s.inst) && !self.sites.unusual.contains(&s.inst));
            let Some(n) = self.sites.common(stores.iter().filter_map(|s| s.site)) else { continue };
            let kept = stores.iter().any(|s| s.site.is_some_and(|s| shared.contains(&s)));
            // threads get copies of objects, where only pointers to the start of an object can be followed
            if good && n > 0 && n <= MAX_INSIDE && !(kept && self.packs()) {
                found.insert((*ty, *k), (n, n * self.bytes_of(et), kept));
            }
        }
        for c in 0..self.c.class_insts.len() {
            let t = self.c.t.sh(self.c.class_insts[c].ty);
            let types: Vec<Ty> = self.c.class_insts[c].fields.iter().map(|f| f.ty).collect();
            let mine: Vec<Option<(Ty, u32)>> = (0..types.len() as u32).map(|k| self.field_owner(t, k).map(|o| (o, k)).filter(|x| found.contains_key(x))).collect();
            let bytes: i64 = mine.iter().flatten().map(|x| found[x].1).sum();
            let leads = types.into_iter().zip(&mine).any(|(t, x)| x.is_none() && self.has_ptrs(t));
            if leads || bytes > MAX_KEPT {
                mine.iter().flatten().for_each(|x| if found.get(x).is_some_and(|f| f.2) { found.remove(x); });
            }
        }
        for (x, (n, ..)) in found {
            for s in &stored[&x] {
                self.sites.sites[s.site.unwrap() as usize].home = Home::Object;
            }
            self.sites.inside.insert(x, n);
        }
    }

    /// Chooses the variables whose new list lives in static memory or on the stack.
    fn settle_fresh(&mut self) {
        // With threads: what another thread gets, and what the body of a parallel loop uses, stays an ordinary object.
        let threads = self.c.uses_threads;
        let packed: HashSet<SiteId> = self.sites.packed.iter().flat_map(|n| self.sites.flows[*n as usize].has.iter().copied()).collect();
        let in_loops = std::cell::RefCell::new(HashSet::new());
        for i in self.sites.known.iter().filter(|_| threads) {
            stmts::deep(&self.c.insts[*i as usize].body.stmts, &mut |_| {}, &mut |s| if let SX::ParFor { body, captures, .. } = &s.k {
                stmts::deep(body, &mut |e| { own::var_of(e).map(|v| in_loops.borrow_mut().insert((*i, v))); }, &mut |_| {});
                in_loops.borrow_mut().extend(captures.iter().map(|l| (*i, (false, *l))));
            });
        }
        let in_loops = in_loops.into_inner();
        let (kept, holders) = self.holders(false);
        let (fresh, results): (Vec<Fresh>, Vec<Fresh>) = std::mem::take(&mut self.sites.fresh).into_iter().partition(|f| !f.result);
        // functions that run at most once: the code of the modules, and what is only called from there, like main()
        let mut once: HashSet<InstId> = self.c.inits.clone().into_iter().map(|i| self.canon(i)).collect();
        let hidden: HashSet<InstId> = self.c.dunders.values().copied().chain(self.c.tests.iter().map(|t| t.1)).map(|i| self.canon_of(i)).collect();
        while let Some((_, i)) = self.sites.single_calls.iter().find(|(a, b)| once.contains(a) && !once.contains(b) && self.sites.mentions[b] == 1 && !hidden.contains(b)) {
            once.insert(*i);
        }
        let mut frames: HashMap<InstId, bool> = HashMap::new();
        let mut room = MAX_STATIC;
        for f in &fresh {
            let x = &self.sites.sites[f.site as usize];
            let (Some(n), Home::Heap, TyK::List(et)) = (x.fixed, x.home, self.k(f.ty)) else { continue };
            if n == 0 || n > MAX_INSIDE {
                continue;
            }
            // the collector does not look for pointers in static memory
            let bytes = n * self.c_size(et).0;
            if threads && (packed.contains(&f.site) || holders.get(&f.site).is_none_or(|v| v.iter().any(|h| in_loops.contains(h)))) {
                continue;
            }
            let nobody_else = !kept.contains(&f.site) && !f.walked.iter().any(|n| self.sites.flows[*n as usize].has.contains(&f.site));
            let mine = holders.get(&f.site).map(|v| v.iter().filter(|h| h.0 == f.inst).count()) == Some(1);
            // other functions may only have it in ordinary variables, which end before this function does
            let ends_here = bytes <= MAX_FRAME && nobody_else && mine && holders[&f.site].iter().all(|v| self.is_ordinary(v));
            // a few numbers are better on the stack: there the C compiler keeps them in registers, while it has to write every change of static memory
            let few = bytes <= FEW_BYTES && ends_here && *frames.entry(f.inst).or_insert_with(|| self.may_have_arrays(f.inst));
            if !few && !threads && f.once && bytes <= room && once.contains(&f.inst) && !self.c.insts[f.inst as usize].is_gen && !self.has_ptrs(et) {
                room -= bytes;
                self.sites.sites[f.site as usize].home = Home::Static;
                self.sites.homes.insert(f.value, (f.site, f.inst));
                continue;
            }
            if ends_here && *frames.entry(f.inst).or_insert_with(|| self.may_have_arrays(f.inst)) {
                self.sites.sites[f.site as usize].home = Home::Frame;
                self.sites.homes.insert(f.value, (f.site, f.inst));
            }
        }
        self.sites.fresh = fresh.into_iter().chain(results).collect();
    }
    /// The lists that something else than ordinary variables may hold, and the variables of the others: those of functions, and if `globals`
    /// those of modules that no function uses, which are variables of the function that runs the module.
    fn holders(&self, globals: bool) -> (HashSet<SiteId>, HashMap<SiteId, Vec<(InstId, own::Var)>>) {
        let mut kept: HashSet<SiteId> = HashSet::new();
        let mut holders: HashMap<SiteId, Vec<(InstId, own::Var)>> = HashMap::new();
        for (k, n) in &self.sites.names {
            let has = &self.sites.flows[*n as usize].has;
            match self.own_var(*k).filter(|v| globals || !v.1.0) {
                Some(v) => has.iter().for_each(|s| holders.entry(*s).or_default().push(v)),
                None => kept.extend(has),
            }
        }
        for s in 0..self.sites.sites.len() {
            let items = self.sites.sites[s].items;
            kept.extend(&self.sites.flows[items as usize].has);
        }
        kept.extend(&self.sites.flows[LOST as usize].has);
        // what a round of a shared loop hands over leaves its function
        if !self.cores.is_empty() {
            kept.extend(self.sites.packed.iter().flat_map(|n| &self.sites.flows[*n as usize].has));
        }
        (kept, holders)
    }

    fn own_var(&self, k: Key) -> Option<(InstId, own::Var)> {
        match k {
            Key::Local(i, l) => Some((i, (false, l))),
            Key::Global(g) if self.private_global(g) => {
                let m = self.c.globals[g as usize].module;
                let mut runs = self.c.inits.iter().filter(|i| self.c.insts[**i as usize].module == m);
                runs.next().filter(|_| runs.next().is_none()).map(|i| (self.canon_of(*i), (true, g)))
            }
            _ => None,
        }
    }
    /// A variable of a module that lives in the C function that runs the module, and is there from the start
    pub fn private_global(&self, g: u32) -> bool {
        !self.c.globals[g as usize].used_in_fn && !self.c.globals[g as usize].needs_flag
    }
    /// Does this variable of a function end with it?
    fn is_ordinary(&self, (i, (global, l)): &(InstId, own::Var)) -> bool {
        let x = &self.c.insts[*i as usize];
        !global && !x.is_gen && x.body.locals[*l as usize].store == Store::Plain
    }

    /// Chooses the variables whose list only their function knows (own.rs): all lists that such a variable can be are made by assignments to
    /// it, no other variable of the function holds them, and other functions have them in ordinary variables, which end before this one does.
    fn settle_own(&mut self) {
        let (kept, holders) = self.holders(true);
        let fresh = std::mem::take(&mut self.sites.fresh);
        if fresh.is_empty() {
            return;
        }
        let made: HashMap<SiteId, &Fresh> = fresh.iter().map(|f| (f.site, f)).collect();
        // what other threads get
        let packed: HashSet<SiteId> = self.sites.packed.iter().flat_map(|n| self.sites.flows[*n as usize].has.iter().copied()).collect();
        let others = self.other_vars(&fresh.iter().map(|f| f.value).collect());
        let mut own: Vec<(InstId, own::Var, Ty, i64)> = vec![];
        let mut views = HashSet::new();
        for (k, n) in &self.sites.names {
            let (Some(me), has) = (self.own_var(*k), &self.sites.flows[*n as usize].has) else { continue };
            let (i, (global, l)) = me;
            let x = &self.c.insts[i as usize];
            let t = if global { self.c.globals[l as usize].ty } else { x.body.locals[l as usize].ty };
            let TyK::List(et) = self.c.t.k(t) else { continue };
            let plain = global || !x.is_gen && !x.body.params.contains(&l) && x.body.locals[l as usize].store == Store::Plain;
            if !plain || has.is_empty() || others.contains(&me) || matches!(self.c.t.k(*et), TyK::Unit | TyK::Never) {
                continue;
            }
            let good = has.iter().all(|s| made.get(s).is_some_and(|f| {
                f.inst == i && self.sites.sites[*s as usize].home == Home::Heap && !kept.contains(s) && !packed.contains(s)
                    && holders[s].iter().all(|v| *v == me || v.0 != i && self.is_ordinary(v))
                    && !f.walked.iter().any(|n| self.sites.flows[*n as usize].has.contains(s))
            }));
            if good {
                // a list that is written out has room for its elements
                // SAFETY: the function bodies stay where they are, see `written`
                let encoded = |s: &SiteId| matches!(unsafe { &*made[s].value }.k, TX::Op("str.encode", _));
                if has.iter().all(|s| encoded(s) && !self.sites.sites[*s as usize].resized && !self.sites.sites[*s as usize].written) {
                    views.insert((i, me.1));
                }
                let known = has.iter().filter_map(|s| match (&self.sites.sites[*s as usize].len, made[s].result) {
                    (Len::Known(n), false) => Some(*n),
                    _ => None,
                });
                own.push((i, me.1, *et, known.max().unwrap_or(0)));
            }
        }
        let mut again: HashMap<InstId, bool> = HashMap::new();
        let hidden = if own.is_empty() { HashSet::new() } else { self.behind_operators() };
        for (i, v, et, known) in own {
            let room = if *again.entry(i).or_insert_with(|| self.may_run_again(i)) { self.deep_room(et) } else { self.own_room(et, known, hidden.contains(&self.canon_of(i))) };
            let room = if views.contains(&(i, v)) { own::VIEW } else { room };
            self.sites.own.insert((i, v), room);
        }
    }
    /// Variables that get their value in another way than by an assignment of one of these new lists, and those that parallel loops use
    fn other_vars(&self, new: &HashSet<*const TE>) -> HashSet<(InstId, own::Var)> {
        let out = std::cell::RefCell::new(HashSet::new());
        for i in &self.sites.known {
            let add = |v: own::Var| { out.borrow_mut().insert((*i, v)); };
            stmts::deep(&self.c.insts[*i as usize].body.stmts, &mut |e| match e.k {
                TX::Walrus(l, _) => add((false, l)),
                TX::WalrusGlobal(g, _) => add((true, g)),
                _ => {}
            }, &mut |s| match &s.k {
                SX::Set(p, v) if !new.contains(&(v as *const TE)) => { own::var_of(p).map(add); }
                SX::Aug(p, ..) => { own::var_of(p).map(add); }
                SX::For(srcs, ..) => srcs.iter().flat_map(|s| &s.vars).for_each(|l| add((false, *l))),
                SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|l| add((false, l))),
                SX::ParFor { body, .. } => stmts::deep(body, &mut |e| { own::var_of(e).map(add); }, &mut |_| {}),
                _ => {}
            });
        }
        out.into_inner()
    }
    /// Lists on the stack need a function that does not call itself, and that no exception comes back to.
    fn may_have_arrays(&self, i: InstId) -> bool {
        !self.c.insts[i as usize].is_gen && !stmts::has_try(&self.c.insts[i as usize].body.stmts) && !self.may_run_again(i)
    }
    /// Can function `i` be called before a call of it has ended?
    pub(super) fn may_run_again(&self, i: InstId) -> bool {
        let mut seen: HashSet<InstId> = HashSet::new();
        let mut todo = vec![i];
        while let Some(x) = todo.pop() {
            let unknown = self.calls_from(x, &mut todo);
            todo.retain(|x| seen.insert(*x));
            if unknown || seen.contains(&i) || seen.len() > 500 {
                return true;
            }
        }
        false
    }
    /// Adds the functions that function `x` names in its calls; true: it may call others, too
    fn calls_from(&self, x: InstId, todo: &mut Vec<InstId>) -> bool {
        let unknown = std::cell::Cell::new(false);
        stmts::deep(&self.c.insts[x as usize].body.stmts, &mut |e| match &e.k {
            TX::Call(f, _) | TX::CallItem(f, ..) | TX::New(Some(f), ..) => todo.push(self.canon_of(*f)),
            TX::CallVirt(v, _) => todo.extend(self.c.virts[*v as usize].impls.iter().map(|x| self.canon_of(x.1))),
            TX::CallFn(..) | TX::Op("next" | "next.opt", _) => unknown.set(true),
            _ => {}
        }, &mut |s| if let SX::For(v, ..) = &s.k {
            unknown.set(unknown.get() || v.iter().any(|s| s.kind == Src::Iter));
        });
        unknown.get()
    }
    /// The functions that generated code calls, and all that they call: `a.kids == b.kids` calls __eq__ of the elements, sorted(xs, key=f) calls f.
    /// `may_run_again` does not see such calls, so that these functions may call themselves without its knowledge.
    fn behind_operators(&self) -> HashSet<InstId> {
        let mut todo: Vec<InstId> = self.c.dunders.values().map(|i| self.canon_of(*i)).collect();
        for i in &self.sites.known {
            stmts::deep(&self.c.insts[*i as usize].body.stmts, &mut |e| if let TX::Op(_, v) = &e.k {
                todo.extend(v.iter().filter_map(|x| if let TX::ItemFn(_, f) = &x.k { Some(self.canon_of(*f)) } else { None }));
            }, &mut |_| {});
        }
        let mut seen: HashSet<InstId> = HashSet::new();
        while let Some(x) = todo.pop() {
            if seen.insert(x) {
                self.calls_from(x, &mut todo);
            }
        }
        seen
    }
    pub fn canon_of(&self, i: InstId) -> InstId {
        self.canon.get(&i).copied().unwrap_or(i)
    }
    /// The C name of the memory for the list that `v` makes, and whether it is on the stack; None: on the heap
    pub fn home_of(&mut self, v: &TE) -> Option<(String, bool)> {
        if self.sites.homes.is_empty() {
            return None;
        }
        let (s, _) = *self.sites.homes.get(&(v as *const TE))?;
        self.sites.built.insert(s);
        let frame = self.sites.sites[s as usize].home == Home::Frame;
        Some((format!("{}{s}", if frame { "mem" } else { "MEM" }), frame))
    }
    pub fn home_len(&self, v: &TE) -> i64 {
        self.sites.sites[self.sites.homes[&(v as *const TE)].0 as usize].fixed.expect("fixed length")
    }
    /// All code that uses these lists relies on their place in memory.
    pub fn assert_homes(&self, i: InstId) {
        assert!(self.sites.homes.values().all(|(s, f)| *f != i || self.sites.built.contains(s)), "a list of {} is not where it should be", self.c.insts[i as usize].name);
    }
    /// The code of a function was dropped: from now on its addresses may be those of other expressions, such as the copy of a loop's body.
    pub fn forget_homes(&mut self, i: InstId) {
        self.sites.homes.retain(|_, (_, f)| *f != i);
    }

    // ---------------------------------------------------------------- questions of the code generator

    /// All functions that the program can reach
    pub fn reached(&self) -> Vec<InstId> {
        let mut v: Vec<InstId> = self.sites.known.iter().map(|i| self.canon_of(*i)).collect();
        v.sort();
        v.dedup();
        v
    }

    /// Nodes whose lists a simple expression may stand for; None: not a simple expression.
    pub(super) fn sites_of(&self, e: &TE) -> Option<Vec<SiteId>> {
        let node = |k: Key| self.sites.names.get(&k).map(|n| self.sites.flows[*n as usize].has.iter().copied().collect());
        match &e.k {
            TX::Local(l) => {
                let item = self.c.insts[self.f.inst as usize].item;
                node(match self.f.locals[*l as usize].store {
                    Store::Env(k) | Store::EnvCell(k) => Key::Env(item?, k),
                    _ => Key::Local(self.f.inst, *l),
                })
            }
            TX::Global { id, .. } => node(Key::Global(*id)),
            TX::Field(b, k, _) => node(Key::Field(self.field_owner(b.ty, *k)?, *k)),
            TX::TupleGet(b, k) => node(Key::Part(self.c.t.sh(b.ty), *k)),
            TX::Cast(b, _) | TX::Unwrap(b, _) | TX::Some(b) => self.sites_of(b),
            TX::Op("local.checked", v) => self.sites_of(&v[0]),
            TX::Index(b, _) => match self.c.t.k(b.ty) {
                TyK::List(_) => {
                    let mut out: Vec<SiteId> = vec![];
                    for s in self.sites_of(b)? {
                        out.extend(self.sites.flows[self.sites.sites[s as usize].items as usize].has.iter());
                    }
                    out.sort();
                    out.dedup();
                    Some(out)
                }
                TyK::Dict(..) => node(Key::Part(self.c.t.sh(b.ty), 1)),
                _ => None,
            },
            _ => None,
        }
    }
    /// May this list be one whose memory is used again for the next list that the same place in the program makes?
    pub fn may_be_placed(&self, e: &TE) -> bool {
        if !self.sites.on {
            return false;
        }
        let used = |s: &Site| s.home != Home::Heap;
        match self.sites_of(e) {
            Some(v) => v.iter().any(|s| used(&self.sites.sites[*s as usize])),
            None => self.sites.sites.iter().any(used),
        }
    }
    pub fn list_facts(&self, e: &TE) -> ListFacts {
        if !self.sites.on || !matches!(self.c.t.k(e.ty), TyK::List(_)) {
            return ListFacts::default();
        }
        let Some(v) = self.sites_of(e) else { return ListFacts::default() };
        let len = self.sites.common(v.iter().copied());
        let home = |h: &dyn Fn(Home) -> bool| len.is_some() && v.iter().all(|s| h(self.sites.sites[*s as usize].home));
        ListFacts { len, inside: home(&|h| h != Home::Heap), object: home(&|h| h == Home::Object) }
    }
    /// The constants that are the elements of list `e`, whichever object it is: name of a C array and their number
    pub fn constant_list(&mut self, e: &TE) -> Option<(String, i64)> {
        let s = self.single_site(e)?;
        self.constant_site(s, e.ty)
    }
    fn single_site(&self, e: &TE) -> Option<SiteId> {
        if !self.sites.on || !matches!(self.c.t.k(e.ty), TyK::List(_)) {
            return None;
        }
        let v = self.sites_of(e)?;
        let x = v.first().map(|s| &self.sites.sites[*s as usize]).filter(|_| v.len() == 1)?;
        (!x.resized && !x.written && x.fixed.is_some()).then_some(v[0])
    }
    /// These constants themselves
    pub fn constant_items(&self, e: &TE) -> Option<Rc<Vec<TE>>> {
        let s = self.single_site(e)?;
        if let Text::Items(v) = &self.sites.sites[s as usize].text { Some(v.clone()) } else { None }
    }
    fn constant_site(&mut self, s: SiteId, list: Ty) -> Option<(String, i64)> {
        let Text::Items(v) = self.sites.sites[s as usize].text.clone() else { return None };
        Some((self.constant_array(list, &v), v.len() as i64))
    }
    /// A list of such lists: name of a C array of `{ T const* p; i64 n; }` and its length
    pub fn constant_lists(&mut self, e: &TE) -> Option<(String, i64)> {
        let rows = self.row_tables(e)?;
        let n = rows.len() as i64;
        let rows: Vec<String> = rows.into_iter().map(|(k, n)| format!("{{ {k}, {n} }}")).collect();
        Some((self.constant_data("const BgRow", &rows.join(", ")), n))
    }
    /// The same table: the C array of each list in it, and its length
    pub fn row_tables(&mut self, e: &TE) -> Option<Vec<(String, i64)>> {
        let s = self.single_site(e)?;
        let (Text::Lists(v), TyK::List(inner)) = (self.sites.sites[s as usize].text.clone(), self.k(e.ty)) else { return None };
        let parts: Vec<SiteId> = v.iter().map(|n| self.sites.single(n.unwrap())).collect::<Option<_>>()?;
        if !parts.iter().all(|p| matches!(self.sites.sites[*p as usize].text, Text::Items(_))) {
            return None;
        }
        Some(parts.into_iter().map(|p| self.constant_site(p, inner).unwrap()).collect())
    }

    /// `ways[kind]` for a table `ways` of lists of constant integers: the length of the longest one, and the smallest and the largest number
    pub fn constant_rows(&self, e: &TE) -> Option<(usize, i128, i128)> {
        let TX::Index(b, _) = &e.k else { return None };
        let s = self.single_site(b)?;
        let Text::Lists(v) = &self.sites.sites[s as usize].text else { return None };
        let (mut most, mut lo, mut hi) = (0, i128::MAX, i128::MIN);
        for n in v.iter() {
            let Text::Items(items) = &self.sites.sites[self.sites.single((*n)?)? as usize].text else { return None };
            most = most.max(items.len());
            for x in items.iter() {
                let x = const_val(x)?;
                (lo, hi) = (lo.min(x), hi.max(x));
            }
        }
        (lo <= hi).then_some((most, lo, hi))
    }

    /// The C variable that is the list `e`, whenever `e` can only be one that has a name
    pub fn named_list(&self, e: &TE) -> Option<String> {
        let v = self.sites_of(e)?;
        let s = *v.first().filter(|_| v.len() == 1)?;
        match self.sites.sites[s as usize].home {
            Home::Static => Some(format!("MEM{s}")),
            // the rounds of a shared loop see those from outside by their address only
            Home::Frame if self.sites.homes.values().any(|h| *h == (s, self.f.inst)) && (!self.f.crew || self.f.memory.contains(&format!(" mem{s};"))) => Some(format!("mem{s}")),
            _ => None,
        }
    }

    /// The class that declares field `k` of a class or struct; None for types without fields.
    pub fn field_owner(&self, t: Ty, k: u32) -> Option<Ty> {
        let mut t = self.c.t.sh(t);
        loop {
            let ci = *self.c.class_map.get(&t)?;
            let Some(p) = self.c.class_insts[ci].parent else { return Some(t) };
            let p = self.c.t.sh(p);
            if k as usize >= self.c.class_insts[*self.c.class_map.get(&p)?].fields.len() {
                return Some(t);
            }
            t = p;
        }
    }
    /// Number of elements of a list that lives inside of its object
    pub fn field_inside(&self, class: Ty, k: u32) -> Option<i64> {
        if self.sites.inside.is_empty() {
            return None;
        }
        self.sites.inside.get(&(self.field_owner(class, k)?, k)).copied()
    }

    // ---------------------------------------------------------------- the flow of lists through the program

    fn is_list(&self, t: Ty) -> bool {
        match self.c.t.k(t) {
            TyK::List(_) => true,
            TyK::Opt(x) => matches!(self.c.t.k(*x), TyK::List(_)),
            _ => false,
        }
    }
    fn part(&mut self, t: Ty, k: u32) -> Node {
        let t = self.c.t.sh(t);
        self.sites.at(Key::Part(t, k))
    }
    /// Value `v` of a list type goes to a node.
    fn pass(&mut self, v: Option<Node>, to: Node) {
        if let Some(v) = v {
            self.sites.edge(v, to);
        }
    }
    fn lose(&mut self, v: Option<Node>) {
        self.pass(v, LOST);
    }
    fn union(&mut self, v: &[Option<Node>]) -> Option<Node> {
        let mut some: Vec<Node> = v.iter().flatten().copied().collect();
        some.dedup();
        if some.len() < 2 {
            return some.pop();
        }
        let n = self.sites.node();
        some.into_iter().for_each(|x| self.sites.edge(x, n));
        Some(n)
    }
    fn local(&mut self, w: &Walk, l: LocalId) -> Node {
        let k = match (w.body.locals[l as usize].store, w.item) {
            (Store::Env(k) | Store::EnvCell(k), Some(i)) => Key::Env(i, k),
            _ => Key::Local(w.inst, l),
        };
        self.sites.at(k)
    }

    fn flow_block(&mut self, w: &mut Walk, b: &[TS]) {
        for s in b {
            self.flow_stmt(w, s);
        }
    }
    fn flow_inner(&mut self, w: &mut Walk, b: &[TS]) {
        let (top, young) = (std::mem::replace(&mut w.top, false), w.young.clone());
        self.flow_block(w, b);
        w.top = top;
        // what was made in there may not have been made at all, or in an earlier round
        w.young.retain(|y| young.iter().any(|x| x.0 == y.0));
    }

    fn flow_stmt(&mut self, w: &mut Walk, s: &TS) {
        self.moved(w, s);
        self.grow_up(w, s);
        match &s.k {
            SX::Expr(e) => {
                // super().__init__(...) as a statement of the constructor of a subclass
                if let (TX::Call(i, args), true, Some(me)) = (&e.k, w.top, w.own_init) {
                    let i = self.canon(*i);
                    let x = &self.c.insts[i as usize];
                    let base = x.self_ty.map(|t| self.c.t.sh(t));
                    if x.def.name == "__init__" && base.is_some_and(|b| b != me) && args.first().is_some_and(self_of) {
                        self.sites.supers.push((w.inst, i));
                        self.mention(i);
                        let vals: Vec<Option<Node>> = args.iter().map(|a| self.flow(w, a)).collect();
                        return self.arguments_of(w, i, &vals);
                    }
                }
                self.flow(w, e);
            }
            SX::Raise(Some(e)) => {
                let v = self.flow(w, e);
                self.lose(v);
            }
            SX::Set(p, v) => {
                let n = self.flow(w, v);
                // the list is made right here, so that no other name for it exists yet
                let new = match &v.k {
                    TX::List(_) | TX::Op("repeat" | "list.zeroed" | "list.unset" | "list.copy", _) | TX::Bin(..) => true,
                    TX::Block(b, r) => self.is_counted(w, b, r),
                    _ => false,
                };
                let list = matches!(self.c.t.k(p.ty), TyK::List(_));
                let result = !new && (matches!(v.k, TX::Bytes(_) | TX::Slice(..)) || matches!(v.k, TX::Op(n, _) if MAKES.contains(&n) || matches!(n, "dict.values" | "dict.items")));
                if let (true, true, Some(site)) = (new || result, list, n.and_then(|n| self.sites.made.get(&n).copied())) {
                    if matches!(p.k, TX::Local(_) | TX::Global { .. }) {
                        self.sites.fresh.push(Fresh { value: v, site, ty: p.ty, inst: w.inst, once: !w.again, walked: w.walked.clone(), result });
                    }
                }
                w.fresh = self.made_here(w, v, n);
                self.assign(w, p, n, new);
                w.fresh = false;
                self.born(w, p, v);
            }
            SX::Aug(p, _, v) => {
                let n = self.flow(w, v);
                self.lose(n);
                let lists = self.is_list(p.ty);
                self.assign(w, p, lists.then_some(LOST), false);
            }
            SX::If(c, a, b) => {
                self.flow(w, c);
                self.flow_inner(w, a);
                self.flow_inner(w, b);
            }
            SX::While(c, a, b) => {
                let again = std::mem::replace(&mut w.again, true);
                self.flow(w, c);
                self.flow_inner(w, a);
                w.again = again;
                self.flow_inner(w, b);
            }
            SX::For(srcs, a, b) => {
                let depth = w.walked.len();
                for s in srcs {
                    let v = self.source_flow(w, s);
                    w.walked.extend(v.into_iter().flatten());
                }
                let again = std::mem::replace(&mut w.again, true);
                self.flow_inner(w, a);
                w.again = again;
                w.walked.truncate(depth);
                self.flow_inner(w, b);
            }
            SX::ParFor { lo, hi, body, .. } => {
                self.sites.parallel = true;
                self.flow(w, lo);
                self.flow(w, hi);
                let again = std::mem::replace(&mut w.again, true);
                self.flow_inner(w, body);
                w.again = again;
            }
            SX::Arms(v) => {
                for a in v {
                    self.flow(w, &a.cond);
                    self.flow_inner(w, &a.binds);
                    if let Some(g) = &a.guard {
                        self.flow(w, g);
                    }
                    self.flow_inner(w, &a.body);
                }
            }
            SX::Return(Some(e)) => {
                if let Some(v) = self.flow(w, e) {
                    let r = self.sites.at(Key::Ret(w.inst));
                    self.sites.edge(v, r);
                }
            }
            SX::Yield(e) => {
                if let Some(v) = self.flow(w, e) {
                    let r = self.part(self.c.insts[w.inst as usize].ret, 0);
                    self.sites.edge(v, r);
                }
            }
            SX::Try { body, handlers, orelse, finally } => {
                let again = std::mem::replace(&mut w.again, true);
                self.flow_inner(w, body);
                handlers.iter().for_each(|h| self.flow_inner(w, &h.body));
                self.flow_inner(w, orelse);
                self.flow_inner(w, finally);
                w.again = again;
            }
            SX::Block(b) => self.flow_block(w, b),
            SX::Return(None) | SX::Raise(None) | SX::Break | SX::Continue => {}
        }
    }

    fn source_flow(&mut self, w: &mut Walk, s: &LoopSrc) -> Vec<Option<Node>> {
        let v: Vec<Option<Node>> = s.e.iter().map(|e| self.flow(w, e)).collect();
        for (k, l) in s.vars.iter().enumerate() {
            if *l == u32::MAX || !self.is_list(w.body.locals[*l as usize].ty) {
                continue;
            }
            let to = self.local(w, *l);
            let t = s.e[0].ty;
            match (s.kind, k) {
                (Src::List | Src::RevList, 0) => self.sites.load(v[0].unwrap_or(LOST), to),
                (Src::DictVals, 0) | (Src::DictItems, 1) => {
                    let p = self.part(t, 1);
                    self.sites.edge(p, to);
                }
                (Src::Iter | Src::Chan, 0) => {
                    let p = self.part(t, 0);
                    self.sites.edge(p, to);
                }
                _ => self.sites.edge(LOST, to),
            }
        }
        v
    }

    fn assign(&mut self, w: &mut Walk, p: &TE, v: Option<Node>, new: bool) {
        let v = if self.is_list(p.ty) { Some(v.unwrap_or(LOST)) } else { None };
        match &p.k {
            TX::Local(l) => {
                if v.is_some() {
                    let n = self.local(w, *l);
                    self.pass(v, n);
                }
            }
            TX::Global { id, .. } => {
                if v.is_some() {
                    let n = self.sites.at(Key::Global(*id));
                    self.pass(v, n);
                }
            }
            TX::Field(b, k, _) => {
                self.flow(w, b);
                if v.is_none() {
                    return;
                }
                match self.field_owner(b.ty, *k) {
                    Some(t) => {
                        let n = self.sites.at(Key::Field(t, *k));
                        self.pass(v, n);
                        let site = v.filter(|_| new).and_then(|v| self.sites.made.get(&v).copied());
                        let proper = w.top && w.own_init == Some(t) && self_of(b);
                        self.sites.stored.entry((t, *k)).or_default().push(Stored { inst: w.inst, proper, site });
                        let young = matches!(b.k, TX::Local(l) if w.young.iter().any(|y| y.0 == l && !y.1.contains(k)));
                        self.put(t, *k, p, if proper { When::Constructor(w.inst) } else if young { When::Young } else { When::Later }, w.fresh);
                    }
                    None => self.lose(v),
                }
            }
            TX::Index(b, i) => {
                let l = self.flow(w, b);
                self.flow(w, i);
                if l.is_some() {
                    self.sites.written.insert(l.unwrap());
                }
                if let TyK::List(t) = self.k(b.ty) {
                    self.sites.elems.entry(self.c.t.sh(t)).or_default().bad = true; // could be done with more care
                }
                if v.is_some() {
                    match self.k(b.ty) {
                        TyK::List(_) => self.sites.store(l.unwrap_or(LOST), v.unwrap()),
                        TyK::Dict(..) => {
                            let n = self.part(b.ty, 1);
                            self.pass(v, n);
                        }
                        _ => self.lose(v),
                    }
                }
            }
            TX::Unwrap(b, _) | TX::Cast(b, _) if self.is_list(b.ty) || v.is_none() => self.assign(w, b, v, false),
            _ => {
                self.flow(w, p);
                self.lose(v);
            }
        }
    }

    /// Arguments of a call; the last ones belong to the declared parameters.
    fn arguments(&mut self, i: InstId, v: &[Option<Node>]) {
        let ps = self.c.insts[i as usize].body.params.clone();
        for (l, v) in ps.iter().rev().zip(v.iter().rev()) {
            if v.is_some() {
                let n = self.sites.at(Key::Local(i, *l));
                self.pass(*v, n);
            }
        }
        for v in v.iter().take(v.len().saturating_sub(ps.len())) {
            self.lose(*v);
        }
    }

    fn call_flow(&mut self, w: &mut Walk, i: InstId, args: &[TE], ty: Ty) -> Option<Node> {
        let i = self.canon(i);
        if self.c.insts[i as usize].def.name == "__init__" {
            self.sites.unusual.insert(i);
        }
        self.mention(i);
        if !w.again {
            self.sites.single_calls.push((w.inst, i));
        }
        let v: Vec<Option<Node>> = args.iter().map(|a| self.flow(w, a)).collect();
        self.arguments_of(w, i, &v);
        self.is_list(ty).then(|| self.sites.at(Key::Ret(i)))
    }
    fn mention(&mut self, i: InstId) {
        *self.sites.mentions.entry(i).or_default() += 1;
        self.reach(i);
    }
    fn reach(&mut self, i: InstId) {
        if self.sites.known.insert(i) {
            self.sites.todo.push(i);
        }
    }
    /// A function may call itself: then its parameters are in the body that is being looked at.
    fn arguments_of(&mut self, w: &Walk, i: InstId, v: &[Option<Node>]) {
        if i != w.inst {
            return self.arguments(i, v);
        }
        for (l, v) in w.body.params.iter().rev().zip(v.iter().rev()) {
            if v.is_some() {
                let n = self.sites.at(Key::Local(i, *l));
                self.pass(*v, n);
            }
        }
    }

    /// Follows the lists in an expression. The result is the node of its value when that is a list.
    fn flow(&mut self, w: &mut Walk, e: &TE) -> Option<Node> {
        let list = self.is_list(e.ty);
        self.passed_on(w, e);
        let r = self.flow_value(w, e);
        // nothing known about a list: it can be any
        let n = if list { Some(r.unwrap_or(LOST)) } else { None };
        if let (Some(n), true) = (n, self.handed.contains(&(e as *const TE))) {
            self.sites.packed.insert(n);
        }
        n
    }
    /// Variables whose lists are copied to another thread by a loop that runs on all cores
    fn note_handed(&mut self) {
        let mut all = vec![];
        for p in self.cores.values() {
            let i = self.canon_of(p.inst);
            cores::handed_over(&p.steps, &mut |v| all.push(match v {
                Var::L(l) => Key::Local(i, l),
                Var::G(g) => Key::Global(g),
            }));
        }
        let nodes: Vec<Node> = all.iter().filter_map(|k| self.sites.names.get(k).copied()).collect();
        self.sites.packed.extend(nodes);
    }

    fn flow_value(&mut self, w: &mut Walk, e: &TE) -> Option<Node> {
        let list = self.is_list(e.ty);
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bool(_) | TX::SelfItem => None,
            TX::Bytes(b) => {
                let n = self.sites.make(Len::Known(b.len() as i64));
                if b.len() <= MAX_TEXT {
                    let v = b.iter().map(|x| TE { k: TX::Int(*x as i128), ty: U8, sp: e.sp }).collect();
                    let site = self.sites.made[&n] as usize;
                    self.sites.sites[site].text = Text::Items(Rc::new(v));
                }
                Some(n)
            }
            TX::None => list.then(|| self.sites.node()),
            TX::Local(l) => list.then(|| self.local(w, *l)),
            TX::Global { id, .. } => list.then(|| self.sites.at(Key::Global(*id))),
            TX::Num(a) | TX::IsNone(a) | TX::Neg(a) | TX::Inv(a) | TX::Not(a) | TX::Truthy(a) | TX::VariantIs(a, _) | TX::IsInst(a, _) => {
                self.flow(w, a);
                None
            }
            TX::Some(a) | TX::Unwrap(a, _) => self.flow(w, a),
            TX::Cast(a, _) => {
                let v = self.flow(w, a);
                // fields belong to the class that declares them, whatever the type of the reference is; other types have their own nodes
                if self.c.adt(a.ty).is_none() || self.c.adt(e.ty).is_none() {
                    self.lose(v);
                    self.lose_parts(a.ty);
                    self.lose_parts(e.ty);
                }
                v
            }
            TX::ItemFn(x, i) => {
                self.flow(w, x);
                let i = self.canon(*i);
                self.mention(i);
                if self.c.insts[i as usize].def.name == "__init__" {
                    self.sites.unusual.insert(i);
                }
                let (n, ps) = (self.c.insts[i as usize].params.len(), if i == w.inst { w.body.params.clone() } else { self.c.insts[i as usize].body.params.clone() });
                for (k, l) in ps[ps.len().saturating_sub(n)..].iter().enumerate() {
                    if self.is_list(self.c.insts[i as usize].params[k]) {
                        let (from, to) = (self.part(e.ty, k as u32), self.sites.at(Key::Local(i, *l)));
                        self.sites.edge(from, to);
                    }
                }
                if self.is_list(self.c.insts[i as usize].ret) {
                    let (from, to) = (self.sites.at(Key::Ret(i)), self.part(e.ty, RESULT));
                    self.sites.edge(from, to);
                }
                None
            }
            TX::ItemFnLater(a, _) => {
                self.flow(w, a);
                None
            }
            TX::MakeItem(i, v) => {
                for (k, x) in v.iter().enumerate() {
                    let n = self.flow(w, x);
                    if n.is_some() {
                        let to = self.sites.at(Key::Env(*i, k as u32));
                        self.pass(n, to);
                        // a shared variable: what the nested function assigns is seen outside
                        if self.c.items[*i as usize].captures[k].cell {
                            self.sites.edge(to, n.unwrap());
                        }
                    }
                }
                None
            }
            TX::EnvGet(x, i, k) => {
                self.flow(w, x);
                list.then(|| self.sites.at(Key::Env(*i, *k)))
            }
            TX::Bin(op, a, b) => {
                let (x, y) = (self.flow(w, a), self.flow(w, b));
                if !list {
                    return None;
                }
                let (true, Some(x), Some(y)) = (*op == BinOp::Add, x, y) else {
                    self.lose(x);
                    self.lose(y);
                    return None;
                };
                let n = self.sites.make(Len::Sum(x, y));
                self.copy_items(x, n);
                self.copy_items(y, n);
                Some(n)
            }
            TX::Cmp(_, a, b) => {
                self.flow(w, a);
                self.flow(w, b);
                None
            }
            TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) => {
                let v = [self.flow(w, a), self.flow(w, b)];
                if list { self.union(&v) } else { None }
            }
            TX::Cond(c, a, b) => {
                self.flow(w, c);
                let v = [self.flow(w, a), self.flow(w, b)];
                if list { self.union(&v) } else { None }
            }
            TX::List(v) => {
                let items: Vec<Option<Node>> = v.iter().map(|x| self.flow(w, x)).collect();
                let n = self.sites.make(Len::Known(v.len() as i64));
                self.set_items(n, &items);
                let site = self.sites.made[&n] as usize;
                if v.len() <= MAX_TEXT && v.iter().all(|x| self.is_constant(x)) {
                    self.sites.sites[site].text = Text::Items(Rc::new(v.clone()));
                } else if v.len() <= MAX_TEXT && items.iter().all(|x| x.is_some()) {
                    self.sites.sites[site].text = Text::Lists(Rc::new(items));
                }
                Some(n)
            }
            TX::Tuple(v) => {
                for (k, x) in v.iter().enumerate() {
                    if let Some(n) = self.flow(w, x) {
                        let to = self.part(e.ty, k as u32);
                        self.sites.edge(n, to);
                    }
                }
                None
            }
            TX::Set(v) => {
                for x in v {
                    let n = self.flow(w, x);
                    self.lose(n);
                }
                None
            }
            TX::Dict(v) => {
                for (k, x) in v {
                    let (k, x) = (self.flow(w, k), self.flow(w, x));
                    self.lose(k);
                    if x.is_some() {
                        let to = self.part(e.ty, 1);
                        self.pass(x, to);
                    }
                }
                None
            }
            TX::Block(s, r) => {
                if let Some(n) = self.counted(w, s, r) {
                    return Some(n);
                }
                self.flow_inner(w, s);
                self.flow(w, r)
            }
            TX::Call(i, v) => self.call_flow(w, *i, v, e.ty),
            TX::CallItem(i, env, v) => {
                self.flow(w, env);
                self.call_flow(w, *i, v, e.ty)
            }
            TX::CallVirt(f, v) => {
                let args: Vec<Option<Node>> = v.iter().map(|a| self.flow(w, a)).collect();
                let n = list.then(|| self.sites.node());
                for (_, i) in self.c.virts[*f as usize].impls.clone() {
                    let i = self.canon(i);
                    self.mention(i);
                    self.arguments_of(w, i, &args);
                    if let Some(n) = n {
                        let r = self.sites.at(Key::Ret(i));
                        self.sites.edge(r, n);
                    }
                }
                n
            }
            TX::CallFn(f, v) => {
                self.flow(w, f);
                for (k, a) in v.iter().enumerate() {
                    if let Some(n) = self.flow(w, a) {
                        let to = self.part(f.ty, k as u32);
                        self.sites.edge(n, to);
                    }
                }
                list.then(|| self.part(f.ty, RESULT))
            }
            TX::CallExtern(i, v) => {
                let own = self.c.bits_function(*i).map(str::to_string);
                for (k, a) in v.iter().enumerate() {
                    let n = self.flow(w, a);
                    match own.as_deref() {
                        Some(f) if k == 0 && f.starts_with("cyb_store") => drop(self.sites.written.insert(n.unwrap_or(LOST))),
                        Some("cyb_append") if k == 0 => drop(self.sites.resized.insert(n.unwrap_or(LOST))),
                        Some(_) => {}
                        None => self.lose(n),
                    }
                }
                None
            }
            TX::New(init, v, defaults) => {
                let args: Vec<Option<Node>> = v.iter().map(|a| self.flow(w, a)).collect();
                match init {
                    Some(i) => {
                        let i = self.canon(*i);
                        self.mention(i);
                        self.arguments_of(w, i, &args);
                    }
                    None => args.into_iter().enumerate().for_each(|(k, n)| {
                        self.put_first(w, e.ty, k as u32, &v[k], n);
                        self.initial(e.ty, k as u32, n)
                    }),
                }
                for (k, d) in defaults {
                    let n = self.flow(w, d);
                    self.put_first(w, e.ty, *k, d, n);
                    self.initial(e.ty, *k, n);
                }
                None
            }
            TX::Variant(i, v) => {
                for (k, x) in v.iter().enumerate() {
                    if let Some(n) = self.flow(w, x) {
                        let to = self.part(e.ty, i * 1000 + k as u32);
                        self.sites.edge(n, to);
                    }
                }
                None
            }
            TX::VariantField(x, i, k) => {
                self.flow(w, x);
                list.then(|| self.part(x.ty, i * 1000 + k))
            }
            TX::Field(b, k, _) => {
                self.flow(w, b);
                if !list {
                    return None;
                }
                self.field_owner(b.ty, *k).map(|t| self.sites.at(Key::Field(t, *k)))
            }
            TX::TupleGet(x, k) => {
                self.flow(w, x);
                list.then(|| self.part(x.ty, *k))
            }
            TX::Index(b, i) => {
                let l = self.flow(w, b);
                self.flow(w, i);
                if !list {
                    return None;
                }
                match self.k(b.ty) {
                    TyK::List(_) => {
                        let n = self.sites.node();
                        self.sites.load(l.unwrap_or(LOST), n);
                        Some(n)
                    }
                    TyK::Dict(..) => Some(self.part(b.ty, 1)),
                    _ => None,
                }
            }
            TX::Slice(b, p) => {
                let l = self.flow(w, b);
                p.iter().flatten().for_each(|x| {
                    self.flow(w, x);
                });
                if !list {
                    return None;
                }
                let n = self.sites.make(Len::Unknown);
                self.copy_items(l.unwrap_or(LOST), n);
                Some(n)
            }
            TX::FStr(p) => {
                for x in p {
                    if let FP::Val(v, _, s) = x {
                        self.flow(w, v);
                        if let Some(s) = s {
                            self.flow(w, s);
                        }
                    }
                }
                None
            }
            TX::Op(n, v) => self.op_flow(w, e, n, v),
            TX::Walrus(l, x) => {
                let v = self.flow(w, x);
                if v.is_some() {
                    let n = self.local(w, *l);
                    self.pass(v, n);
                }
                v
            }
            TX::WalrusGlobal(g, x) => {
                let v = self.flow(w, x);
                if v.is_some() {
                    let n = self.sites.at(Key::Global(*g));
                    self.pass(v, n);
                }
                v
            }
            TX::Spawn(c) => {
                // the new thread gets copies
                if let TX::Call(_, v) | TX::CallItem(_, _, v) = &c.k {
                    for a in v {
                        if let Some(n) = self.flow(w, a) {
                            self.sites.packed.insert(n);
                        }
                    }
                }
                if let Some(n) = self.flow(w, c) {
                    let to = self.part(e.ty, 0);
                    self.sites.edge(n, to);
                }
                None
            }
        }
    }

    /// A field gets its first value without a constructor written in Cypra.
    fn initial(&mut self, class: Ty, k: u32, v: Option<Node>) {
        if v.is_none() {
            return;
        }
        match self.field_owner(class, k) {
            Some(t) => {
                let n = self.sites.at(Key::Field(t, k));
                self.pass(v, n);
                self.sites.stored.entry((t, k)).or_default().push(Stored { inst: 0, proper: false, site: None });
            }
            None => self.lose(v),
        }
    }
    fn set_items(&mut self, list: Node, v: &[Option<Node>]) {
        let items = self.sites.sites[self.sites.made[&list] as usize].items;
        v.iter().for_each(|x| self.pass(*x, items));
    }
    /// The elements of the lists in `from` are elements of the new list `to`, too.
    fn copy_items(&mut self, from: Node, to: Node) {
        let items = self.sites.sites[self.sites.made[&to] as usize].items;
        self.sites.load(from, items);
    }

    /// `[f(x) for x in list]` without a condition: its loop, and the expression that is evaluated for each element
    fn counted_parts<'b>(&self, w: &Walk, b: &'b [TS], r: &TE) -> Option<(LocalId, &'b LoopSrc, &'b TE)> {
        let ([TS { k: SX::Set(c0, first), .. }, TS { k: SX::For(srcs, body, orelse), .. }], TX::Local(c)) = (b, &r.k) else { return None };
        let ([s], [TS { k: SX::Expr(TE { k: TX::Op("list.append", a), .. }), .. }], true) = (&srcs[..], &body[..], orelse.is_empty()) else { return None };
        let same = |e: &TE| matches!(e.k, TX::Local(l) if l == *c);
        if !same(c0) || !same(&a[0]) || !matches!(&first.k, TX::List(v) if v.is_empty()) || w.body.locals[*c as usize].store != Store::Plain || w.body.params.contains(c) {
            return None;
        }
        // nothing else in it may see the list while it grows
        let mut seen = false;
        stmts::each_expr(&a[1], &mut |e| seen |= same(e));
        s.e.iter().for_each(|x| stmts::each_expr(x, &mut |e| seen |= same(e)));
        (!seen).then_some((*c, s, &a[1]))
    }
    fn is_counted(&self, w: &Walk, b: &[TS], r: &TE) -> bool {
        self.counted_parts(w, b, r).is_some()
    }

    /// Such a list is as long as the one it is made from. It grows while it is built, but nobody else can see that.
    fn counted(&mut self, w: &mut Walk, b: &[TS], r: &TE) -> Option<Node> {
        let (c, s, elt) = self.counted_parts(w, b, r)?;
        let from = self.source_flow(w, s);
        let len = match s.kind {
            // the length is only used when no operation can change it, not even one in the loop
            Src::List => Len::Like(from[0].unwrap_or(LOST), 1),
            Src::Range if matches!(s.e[2].k, TX::Int(1)) => match (self.constant(&s.e[0]), self.constant(&s.e[1])) {
                (Some(a), Some(b)) => Len::Known((b - a).max(0)),
                _ => Len::Unknown,
            },
            _ => Len::Unknown,
        };
        // it runs once for each element
        let depth = w.walked.len();
        w.walked.extend(from.into_iter().flatten());
        let again = std::mem::replace(&mut w.again, true);
        let v = self.flow(w, elt);
        w.again = again;
        w.walked.truncate(depth);
        let n = self.sites.make(len);
        self.set_items(n, &[v]);
        // inside of the comprehension the variable stands for a list that grows
        let var = self.local(w, c);
        let inner = self.sites.make(Len::Unknown);
        self.set_items(inner, &[v]);
        self.sites.edge(inner, var);
        self.sites.resized.insert(inner);
        Some(n)
    }

    /// The value of a constant expression of type int, when it is small enough to be the length of something
    pub fn constant(&self, e: &TE) -> Option<i64> {
        fn go(e: &TE) -> Option<i128> {
            if let Some(v) = const_val(e) {
                return Some(v);
            }
            let TX::Bin(op, a, b) = &e.k else { return None };
            let (a, b) = (go(a)?, go(b)?);
            if a.abs() > 1 << 40 || b.abs() > 1 << 40 {
                return None;
            }
            Some(match op {
                BinOp::Add => a + b,
                BinOp::Sub => a - b,
                BinOp::Mul => a * b,
                BinOp::Shl if (0..40).contains(&b) => a << b,
                _ => return None,
            })
        }
        if self.k(e.ty) != TyK::Int(IntK::I64) {
            return None;
        }
        go(e).filter(|v| v.abs() < 1 << 40).map(|v| v as i64)
    }

    fn op_flow(&mut self, w: &mut Walk, e: &TE, n: &str, v: &[TE]) -> Option<Node> {
        let list = self.is_list(e.ty);
        let a: Vec<Option<Node>> = v.iter().map(|x| self.flow(w, x)).collect();
        let t0 = v.first().map(|x| x.ty).unwrap_or(UNIT);
        if RESIZES.contains(&n) {
            let l = a[0].unwrap_or(LOST);
            self.sites.resized.insert(l);
            match n {
                "list.append" | "list.insert" => {
                    if let Some(x) = a[v.len() - 1] {
                        self.sites.store(l, x);
                    }
                }
                "list.extend" | "list.set_slice" => {
                    // the elements of the last argument become elements of the list
                    let items = self.sites.node();
                    self.sites.load(a[v.len() - 1].unwrap_or(LOST), items);
                    self.sites.store(l, items);
                }
                "list.pop" | "list.pop_at" if list => {
                    let r = self.sites.node();
                    self.sites.load(l, r);
                    return Some(r);
                }
                _ => {}
            }
            return None;
        }
        if MAKES.contains(&n) || n.starts_with("str.") {
            return list.then(|| self.sites.make(Len::Unknown));
        }
        if WRITES.contains(&n) {
            self.sites.written.insert(a[0].unwrap_or(LOST));
            return None;
        }
        if LOOKS.contains(&n) {
            // these never return a list, except for the last one of "or raise"
            return None;
        }
        match n {
            "dict.update" | "dict.merge" if self.c.t.sh(v[0].ty) != self.c.t.sh(v[1].ty) => {
                v.iter().for_each(|x| self.lose_parts(x.ty));
                None
            }
            "dict.update" | "dict.merge" | "dict.move" | "dict.entry" => None,
            "dict.value" => if list { Some(self.part(t0, 1)) } else { None },
            "min2" | "max2" => if list { self.union(&a) } else { None },
            "repeat" if list => {
                let from = a[0].unwrap_or(LOST);
                let n = match self.constant(&v[1]) {
                    Some(k) => self.sites.make(Len::Like(from, k)),
                    None => self.sites.make(Len::Unknown),
                };
                self.copy_items(from, n);
                Some(n)
            }
            "repeat" => None,
            "list.zeroed" | "list.unset" => {
                let len = self.constant(&v[0]).map_or(Len::Unknown, |n| Len::Known(n.max(0)));
                Some(self.sites.make(len))
            }
            "list.copy" => {
                let from = a[0].unwrap_or(LOST);
                let n = self.sites.make(Len::Like(from, 1));
                let site = self.sites.made[&n] as usize;
                self.sites.sites[site].copy = true;
                self.copy_items(from, n);
                Some(n)
            }
            "dict.get" | "dict.get_or" | "dict.pop" | "dict.pop_or" | "dict.pop_opt" | "dict.setdefault" => {
                let p = self.part(t0, 1);
                if n == "dict.setdefault" {
                    self.pass(a[2], p);
                }
                if list { self.union(&[Some(p), a.get(2).copied().flatten()]) } else { None }
            }
            "dict.values" => {
                let n = self.sites.make(Len::Unknown);
                if let TyK::Dict(_, x) = self.k(t0) {
                    if self.is_list(x) {
                        let p = self.part(t0, 1);
                        self.set_items(n, &[Some(p)]);
                    }
                }
                Some(n)
            }
            "dict.items" | "dict.popitem" | "dict.popfirst" => {
                let pair = if n == "dict.items" { if let TyK::List(x) = self.k(e.ty) { x } else { e.ty } } else { e.ty };
                if let TyK::Dict(_, x) = self.k(t0) {
                    if self.is_list(x) {
                        let (from, to) = (self.part(t0, 1), self.part(pair, 1));
                        self.sites.edge(from, to);
                    }
                }
                list.then(|| self.sites.make(Len::Unknown))
            }
            "next" | "next.opt" | "iter.throw" | "task.join" | "chan.recv" | "chan.try" => list.then(|| self.part(t0, 0)),
            // a variable whose use is checked at run time
            "local.checked" => a[0],
            // no list yet: a field that gets its value later
            "unset" | "zero" => list.then(|| self.sites.node()),
            "chan.send" => {
                if a[1].is_some() {
                    let p = self.part(t0, 0);
                    self.pass(a[1], p);
                }
                None
            }
            "par.slots" => Some(self.sites.make(Len::Unknown)),
            "par.store" => {
                self.sites.written.insert(a[0].unwrap_or(LOST));
                if let Some(x) = a[2] {
                    self.sites.store(a[0].unwrap_or(LOST), x);
                }
                None
            }
            "par.collect" => a[0],
            "deep.copy" => {
                self.lose(a[0]);
                self.lose_parts(t0);
                list.then_some(LOST)
            }
            "gpu.list" => Some(LOST),
            _ => {
                // an operation that this analysis has never heard of
                a.into_iter().for_each(|x| self.lose(x));
                for x in v {
                    self.lose_parts(x.ty);
                }
                self.lose_parts(e.ty);
                None
            }
        }
    }

    /// Everything that a value of this type may lead to is lost.
    fn lose_parts(&mut self, t: Ty) {
        let mut todo = vec![t];
        while let Some(t) = todo.pop() {
            let t = self.c.t.sh(t);
            if !self.sites.lost_types.insert(t) {
                continue;
            }
            let mut parts: Vec<(Key, Ty)> = vec![];
            match self.k(t) {
                TyK::Tuple(v) => parts.extend(v.iter().enumerate().map(|(k, x)| (Key::Part(t, k as u32), *x))),
                TyK::Dict(k, v) => parts.extend([(Key::Part(t, 0), k), (Key::Part(t, 1), v)]),
                TyK::Iter(x) | TyK::Task(x) | TyK::Chan(x) => parts.push((Key::Part(t, 0), x)),
                TyK::Fn(v, r) => {
                    parts.extend(v.iter().enumerate().map(|(k, x)| (Key::Part(t, k as u32), *x)));
                    parts.push((Key::Part(t, RESULT), r));
                }
                TyK::Item(i) => parts.extend(self.c.items[i as usize].captures.iter().enumerate().map(|(k, c)| (Key::Env(i, k as u32), c.ty))),
                TyK::Adt(..) => {
                    // the object may be of any subclass
                    for x in 0..self.c.class_insts.len() {
                        let u = self.c.t.sh(self.c.class_insts[x].ty);
                        if u != t && !self.c.is_sub(u, t).unwrap_or(true) {
                            continue;
                        }
                        let x = &self.c.class_insts[x];
                        let fields: Vec<Ty> = x.fields.iter().map(|f| f.ty).collect();
                        for (i, v) in x.variants.iter().enumerate() {
                            parts.extend(v.1.iter().enumerate().map(|(k, f)| (Key::Part(u, i as u32 * 1000 + k as u32), f.1)));
                        }
                        for (k, f) in fields.into_iter().enumerate() {
                            if let Some(o) = self.field_owner(u, k as u32) {
                                parts.push((Key::Field(o, k as u32), f));
                            }
                        }
                    }
                }
                TyK::List(x) => {
                    self.sites.elems.entry(self.c.t.sh(x)).or_default().bad = true;
                    todo.push(x);
                }
                _ => todo.extend(self.c.t.children(t)),
            }
            for (k, x) in parts {
                if self.is_list(x) {
                    let n = self.sites.at(k);
                    self.sites.edge(n, LOST);
                    self.sites.edge(LOST, n);
                    if let Key::Field(t, k) = k {
                        self.sites.puts.entry((t, k)).or_default().push(Put::UNKNOWN);
                        self.sites.stored.entry((t, k)).or_default().push(Stored { inst: 0, proper: false, site: None });
                    }
                }
                todo.push(x);
            }
        }
    }
}

/// Is this the `self` of a method?
fn self_of(e: &TE) -> bool {
    match &e.k {
        TX::Local(0) => true,
        TX::Cast(x, false) => self_of(x),
        _ => false,
    }
}
