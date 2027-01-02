//! C code generation from the typed tree.
mod abreast;
mod after;
mod ahead;
mod blocks;
mod changes;
mod choose;
mod card;
mod congruent;
mod linear;
mod tables;
mod depend;
mod counts;
mod cores;
mod early;
mod divides;
mod dots;
mod enums;
mod exprs;
mod few;
mod fills;
mod fuse;
mod inline;
mod gens;
mod handy;
mod inside;
mod keys;
mod lanes;
mod largest;
mod under;
mod apart;
mod edges;
mod late;
mod lone;
mod narrow;
mod makers;
pub mod masks;
mod nest;
mod ops;
mod order;
mod own;
mod pairs;
mod parts;
mod pieces;
mod python;
mod quiet;
mod ranges;
mod regions;
mod remainders;
mod rows;
mod search;
mod signs;
mod skip;
mod sites;
mod special;
mod steady;
pub mod stmts;
mod sums;
mod switches;
mod tails;
mod support;
mod text;
mod texts;
mod toplevel;
mod spans;
mod tuples;
mod turns;
mod why;
pub use why::STAYS;
mod tight;
mod units;
mod wide;

/// Generic traversal of the typed tree.
pub mod walk {
    pub use super::stmts::{deep, deep_expr, each_expr, walk, walk_expr};
}

use crate::ast::ClassKind;
use crate::check::Checker;
use crate::diag::Span;
use crate::tast::*;
use crate::types::*;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fmt::Write;
use switches::off;
pub use units::{declared, mentions, Units};
pub use wide::Wide;

use crate::driver::Header;

/// Number of a type in the table of the running program: known at once for the built-in types, otherwise the constant `Q17`.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Tid(pub u32);
impl std::fmt::Display for Tid {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        write!(f, "{}{}", if self.0 < 16 { "" } else { "Q" }, self.0)
    }
}

pub struct Options {
    pub test: bool,
    pub trace: bool,
    pub wide: Wide,
    /// Loops run on all cores by themselves.
    pub cores: bool,
}

/// Cleanup to run when control leaves a `try` early.
pub struct Cleanup {
    pub handler: Option<String>,
    pub finally: Option<Vec<TS>>,
    /// The code that leaves a region
    pub region: Option<String>,
}

pub struct LoopLabel {
    pub cleanups: usize,
    /// Label to jump to instead of `break` (when a loop has an else block).
    pub brk: Option<String>,
}

/// State of the C function being written.
#[derive(Default)]
pub struct Fun {
    pub inst: InstId,
    /// Which version of a function that adds up by calling itself is written, see tails.rs
    pub sums: tails::Sums,
    /// An element of a list whose address is in a C variable: its place, and how it is written
    pub element: Option<(*const TE, String)>,
    pub locals: Vec<Local>,
    pub gen: bool,
    pub self_ptr: bool,
    pub env: Option<u32>,
    pub cleanups: Vec<Cleanup>,
    pub loops: Vec<LoopLabel>,
    pub excs: Vec<String>,
    /// Generator frame fields: (C type, name, pointer?)
    pub frame: Vec<(String, String, Option<Ty>)>,
    pub yields: u32,
    /// Globals of the running module initialiser that nobody else uses.
    pub own_globals: HashSet<u32>,
    pub esc: HashSet<LocalId>,
    /// See `Gen::quiet`
    pub quiet: bool,
    /// Places of the statements, which the comments //@0, //@1 ... in the code refer to; None in the library.
    pub marks: Option<Vec<Span>>,
    pub name: String,
    /// Variables that the innermost loop sets, besides its counters
    pub loop_sets: HashSet<LocalId>,
    /// Lists that keep length and address while a loop walks over them; true: the garbage collector may run
    pub still: Vec<(*const LoopSrc, bool)>,
    /// Lists whose address, length and room are in C variables with this number, see handy.rs
    pub handy: Vec<(LocalId, u32)>,
    /// Fields whose value is in a C variable, see early.rs
    pub early: Vec<early::Early>,
    /// What follows a statement `i += 1` of a loop that skips characters, see skip.rs
    pub runs: HashMap<*const TS, String>,
    /// The C variables of the text that the last loop source walks over: text, offset, size; and of the last counter
    pub walk: Option<(String, String, String)>,
    pub counter: Option<String>,
    /// What the loop that is written now has read of its dictionaries before its first round, to be read again when the head of the loop has changed them
    pub sizes_read: Vec<String>,
    /// What goes in front of the loop that is written next, see linear.rs
    pub front: Option<linear::Front>,
    /// Lists that the function returns, and the numbers of the variables that know how long they become
    pub returned: HashSet<LocalId>,
    pub rooms: HashMap<LocalId, u32>,
    /// Lists that other functions fill, see makers.rs
    pub made: HashSet<LocalId>,
    /// Above 0: in a loop of few.rs that is not unrolled, and inside of an expression
    pub rolled: u32,
    pub inner: u32,
    /// Enclosing loop nests whose bounds checks were hoisted
    pub nests: Vec<nest::Nest>,
    /// Declarations of lists that live on the stack
    pub memory: String,
    /// Variables whose generator only one loop uses, see gens.rs
    pub generators: HashMap<LocalId, InstId>,
    /// The iterator to which the next `yield` hands on what is thrown into this generator, and the call that closes it
    pub pass: Option<(String, String)>,
    /// The state of a new generator
    pub begin: u32,
    /// Some of its loops lend lists to the graphics card: the C variable `card_` knows which
    pub card: bool,
    /// Lists that only this function knows, and their room on the stack; is there a `try` in it?
    pub own: HashMap<own::Var, i64>,
    pub tries: bool,
    /// Variables of comprehensions that fill one of them
    pub filled: HashSet<LocalId>,
    /// Writing the arguments of `print`
    pub printing: bool,
    /// Lists whose elements go into a buffer instead
    pub joins: HashMap<LocalId, texts::Join>,
    /// Above 0 inside of loops for which `row_product` or `many_sums` has already found a kernel
    pub rows: u32,
    /// Float variables that are never negative
    pub unsigned: HashSet<LocalId>,
    /// Those of them that are never -0.0 either
    pub plain: HashSet<LocalId>,
    /// While statements for 64 elements side by side are written, see apart.rs
    pub lane: bool,
    /// What counts in there, and the C variable that has the count of the block
    pub counting: HashMap<LocalId, String>,
    /// The rounds of the loops in here are apart from one another when `c->serial_` is not set: the body of a loop of a @gpu function
    pub side: bool,
    /// The statements of the function or of the parallel loop that is written
    pub body_now: Option<*const [TS]>,
    /// While the middle of a loop is written that wraps around at the edge of a grid, see edges.rs
    pub middle: Option<edges::Middle>,
    /// While a loop without overflow checks is written
    pub loose: Option<blocks::Loose>,
    /// What is known about the integers in it
    pub facts: std::rc::Rc<ranges::Facts>,
    /// For `bin_text`: the operation cannot overflow, and see `Gen::wraps`
    pub sure: bool,
    pub wraps: u8,
    /// Parts of lists that a loop walks over without a copy, and divisors with a known reciprocal, see steady.rs
    pub views: HashSet<*const TE>,
    /// Slices of texts that only a table looks at, see keys.rs
    pub keys: HashSet<*const TE>,
    /// Pairs of statements that need one look-up in a table, see counted_twice(): true for the first one
    pub counted: HashMap<*const TS, bool>,
    pub inverses: Vec<steady::Inverse>,
    /// The function does some rounds of a shared loop, see cores.rs; or its loops stay on one core: they belong to the ordered part of one, or are the rare version of a loop.
    pub crew: bool,
    pub alone: bool,
    /// Nobody wants the code of the loop, only whether a matrix kernel does its work
    pub asks: bool,
    /// Shared loops around the current place, and variables that tell whether loops inside of them have to stay on one core
    pub hooks: Vec<cores::Hook>,
    pub holds: Vec<String>,
    /// The C variable that tells that such a loop was not left by `break`
    pub done: String,
    /// Expressions that have been evaluated already, with the C variable or text of their value (cores.rs, masks.rs)
    pub ready: HashMap<*const TE, String>,
    /// One of them was not used
    pub missed: Option<Span>,
    /// Sums whose largest and smallest value are of interest
    pub tracked: HashSet<String>,
    /// Sums that only cover some rounds: what `facts` knows about them holds for the whole loop
    pub partial: HashSet<own::Var>,
    /// The loops at hand are a version that hardly ever runs: no memory is fetched ahead of time (ahead.rs)
    pub no_ahead: bool,
    /// The body of the function, for masks.rs, and the loops that it is at work on or has given up, by the address of their statements
    pub whole: Option<*const [TS]>,
    pub laned: Vec<*const TS>,
    /// Variables that have another name
    pub names: HashMap<LocalId, String>,
    /// Where a `break` of the loop with these statements goes
    pub leave: Option<(*const TS, String)>,
}

pub struct Gen<'a> {
    pub c: &'a mut Checker,
    pub opt: Options,
    pub fwd: String,
    pub defs: String,
    pub protos: String,
    pub data: String,
    pub funcs: String,
    pub helpers: String,
    /// Counts names within the current function
    pub n: u32,
    pub pars: u32,
    pub locs: Vec<(Span, String)>,
    pub loc_map: HashMap<(Span, u32), usize>,
    pub strs: HashMap<String, usize>,
    /// Type table rows after the builtin ones.
    pub rows: Vec<String>,
    pub tids: HashMap<(u32, Ty), Tid>,
    /// Shared functions that build and throw an exception: signature and body, number.
    pub raises: HashMap<String, u32>,
    pub defined: HashSet<Ty>,
    pub boxes: HashSet<Ty>,
    pub envs: HashSet<u32>,
    pub canon: HashMap<InstId, InstId>,
    pub canon_key: HashMap<String, InstId>,
    /// Instances that share their C function only with others that knew as little about their types, see stay_apart()
    pub apart: HashSet<InstId>,
    pub queue: Vec<InstId>,
    pub queued: HashSet<InstId>,
    pub virts_done: HashMap<u32, String>,
    pub virt_queue: Vec<u32>,
    pub helper_done: HashSet<(u8, Ty)>,
    /// The tests of support.rs whether a class is below another one
    pub below_done: HashSet<String>,
    /// Attribute and keyword names used on Python objects.
    pub py_names: HashMap<String, usize>,
    pub lists: BTreeMap<Ty, (bool, bool)>,
    pub dicts: BTreeMap<Ty, bool>,
    pub sets: BTreeMap<Ty, ()>,
    pub sortkeys: BTreeMap<(Ty, Ty), ()>,
    pub externs: HashSet<u32>,
    pub headers: Vec<Header>,
    /// Which of the headers declares an extern function
    pub header_of: HashMap<String, usize>,
    pub links: Vec<String>,
    pub singles: HashSet<(Ty, u32)>,
    pub f: Fun,
    /// Lists of texts that are a CySB on the stack, and whether their pieces are counted, see pieces.rs
    pub pieces: HashMap<(InstId, LocalId), bool>,
    /// Sets of texts that never change, see tight.rs
    pub fixed_sets: HashMap<tight::Fixed, Vec<TE>>,
    /// The place `xs[i]` that is being assigned to: only for the text of the exception
    pub storing: *const TE,
    /// What fills.rs has found out about the loop that is written next
    filling: Option<fills::Fill>,
    /// Places of statements by C function, with the name of the function in the source
    pub marks: Marks,
    pub func_table: Vec<(InstId, String, Span)>,
    pub tasks: HashMap<InstId, String>,
    /// Which lists an expression may stand for
    pub sites: sites::Sites,
    /// Functions that note a failure instead of raising an error, see `fuse`
    pub quiet: HashSet<InstId>,
    pub why: why::Why,
    /// Large structs that such functions get as an address: nothing can change them meanwhile
    pub by_ref: HashSet<(InstId, LocalId)>,
    /// C types of lists with their elements that are defined already
    pub arrays: HashSet<String>,
    /// Variables of modules that became local ones, see toplevel.rs
    moved: HashSet<u32>,
    pub regions: crate::effects::regions::Regions,
    pub sweeps: crate::effects::regions::Sweeps,
    pub fresh: crate::effects::regions::Fresh,
    /// Assignments to places whose texts and lists nobody else ever has, by function and address of the value, see lone.rs
    pub lone: HashMap<(InstId, usize), lone::New>,
    /// Functions that the C compiler shall put into their callers, see find_lean
    lean: HashSet<InstId>,
    /// How each enum is stored
    pub reprs: HashMap<Ty, enums::Repr>,
    /// The types whose objects have no header, counted, and None for the others; keys as in `tids`. The number of type 3 in the running program
    /// is the constant `W3`, see `bare_numbers`.
    pub bares: HashMap<(u32, Ty), Option<u32>>,
    /// Types that the program passes to hash(), with all their parts
    pub hashed: HashSet<Ty>,
    /// Types of the objects that a function, and what it calls, may change; None: any
    /// Other code of the program may run while it waits, see `waits` in changes.rs.
    pub other_code: bool,
    pub changed: HashMap<InstId, Vec<Option<Ty>>>,
    /// Tables of the loops for the graphics card
    pub cards: String,
    /// Inside of a loop that has waited for all arrays it uses
    pub calm: bool,
    /// Which functions and global variables each function names, see `note_behind`
    pub behind: HashMap<InstId, depend::Behind>,
    /// ... places whose indices are known to be fine, and variables whose arrays have their memory in a variable `d` and sizes in `s`
    pub sure: HashSet<Span>,
    pub direct: HashSet<LocalId>,
    /// Does the program compute hashes of texts? Then a random number is chosen before it starts.
    pub hashes_text: bool,
    /// What each function changes by itself, and with everything that it calls
    pub own_changes: Vec<changes::Changes>,
    /// Functions that only calculate with numbers and cannot raise, and those that also fill in the value that they make, see apart.rs
    pub soft: Vec<bool>,
    pub fills: Vec<bool>,
    /// Those of them that are small: they are always put into the place of their call, see keep_promises in wide.rs
    pub tiny: Vec<bool>,
    /// Functions that only give the list behind a gpu array
    pub list_views: Vec<bool>,
    pub all_changes: std::cell::RefCell<HashMap<InstId, std::rc::Rc<changes::Changes>>>,
    /// Classes, traits and enums whose values can lead to a file, see `owns`
    pub owners: Option<HashSet<Ty>>,
    /// Work that is left for ranges.rs, and what it knows about functions
    pub patience: u32,
    pub calls: ranges::Calls,
    /// Places in the program text that belong to functions which were put into others, see inline.rs
    pub origin: HashMap<Span, Vec<InstId>>,
    /// Loops that run on all cores by themselves, by the address of their sources
    pub cores: HashMap<*const LoopSrc, std::rc::Rc<crate::effects::cores::Plan>>,
    /// Types whose objects such loops copy from one thread to another: every reference to one is the address of its header
    pub carried: HashSet<Ty>,
    /// Expressions that the free part of such a loop evaluates for the ordered one
    pub handed: HashSet<*const TE>,
    explained: Vec<(Span, String)>,
}

pub type Marks = HashMap<String, (String, Vec<Span>)>;

pub struct Output {
    pub marks: Marks,
    pub code: String,
    /// The same program in several files, when it is big
    pub units: Option<Units>,
    pub links: Vec<String>,
    pub headers: Vec<Header>,
    /// What `--explain` says
    pub explained: Vec<(Span, String)>,
}

pub fn generate(c: &mut Checker, opt: Options) -> Output {
    let mut g = Gen {
        c, opt, fwd: String::new(), defs: String::new(), protos: String::new(), data: String::new(), funcs: String::new(), helpers: String::new(),
        n: 0, pars: 0, locs: vec![], loc_map: HashMap::new(), strs: HashMap::new(), rows: vec![], tids: HashMap::new(), raises: HashMap::new(), defined: HashSet::new(),
        boxes: HashSet::new(), envs: HashSet::new(), canon: HashMap::new(), canon_key: HashMap::new(), apart: HashSet::new(), queue: vec![], queued: HashSet::new(),
        virts_done: HashMap::new(), virt_queue: vec![], helper_done: HashSet::new(), below_done: HashSet::new(), py_names: HashMap::new(), lists: BTreeMap::new(), dicts: BTreeMap::new(), sets: BTreeMap::new(),
        sortkeys: BTreeMap::new(), externs: HashSet::new(), headers: vec![], header_of: HashMap::new(), links: vec![], singles: HashSet::new(), f: Fun::default(), storing: std::ptr::null(), filling: None, marks: HashMap::new(), func_table: vec![],
        tasks: HashMap::new(), behind: HashMap::new(), sites: Default::default(), quiet: HashSet::new(), why: Default::default(), by_ref: HashSet::new(), arrays: HashSet::new(), soft: vec![], fills: vec![], tiny: vec![], list_views: vec![], moved: HashSet::new(), regions: Default::default(), sweeps: Default::default(), fresh: Default::default(), lone: HashMap::new(), changed: HashMap::new(), cards: String::new(), calm: false, sure: HashSet::new(), direct: HashSet::new(), own_changes: vec![], all_changes: Default::default(), owners: None, patience: ranges::patience(), calls: Default::default(), origin: HashMap::new(), lean: HashSet::new(),
        reprs: HashMap::new(), bares: HashMap::new(), hashed: HashSet::new(), hashes_text: false, fixed_sets: HashMap::new(), pieces: HashMap::new(),
        other_code: false,
        cores: HashMap::new(), carried: HashSet::new(), handed: HashSet::new(), explained: vec![],
    };
    g.stay_apart();
    g.other_code = g.c.externs.iter().any(|x| matches!(x.def.name.as_str(), "cys_fiber_switch" | "cys_signal_function"));
    if !off("tuples") {
        g.split_pairs();
    }
    if !off("simple") {
        g.simplify_lists();
    }
    if !off("copies") {
        g.special_copies();
    }
    if !off("makers") {
        g.open_makers();
    }
    if !why::plain_loops() && !off("tuples") {
        g.split_tuples();
    }
    if !off("inline") {
        g.inline_small();
        g.open_texts();
    }
    if !off("top") {
        g.module_locals();
    }
    if !off("tuples") {
        g.split_pairs(); // those of functions that were put into their callers, and variables of modules
    }
    if !why::plain_loops() && !off("spans") {
        g.keep_ranges();
    }
    g.find_reprs();
    g.find_sites();
    if !off("fuse") && g.fuse_passes() {
        g.find_sites();
    }
    // before the loops for all cores are planned; not with --cores: the ordered part of such a loop appends to lists, and a buffer on the stack of
    // one thread is nothing for another one
    if !off("pieces") && !g.opt.cores && g.text_pieces() {
        g.find_sites();
    }
    if g.find_cores() {
        g.find_reprs();
        g.find_sites();
    }
    if !off("tables") {
        g.find_fixed_sets();
    }
    g.find_changes();
    g.find_calls();
    g.find_lean();
    g.find_regions(); // last: it knows loops and calls by their address
    g.program()
}

impl Gen<'_> {
    pub fn id(&mut self) -> u32 {
        self.n += 1;
        self.n
    }
    pub fn tmp(&mut self) -> String {
        format!("t{}", self.id())
    }
    pub fn k(&self, t: Ty) -> TyK {
        self.c.t.k(t).clone()
    }

    // ---------------------------------------------------------------- whole program

    fn program(&mut self) -> Output {
        self.late_tables();
        self.note_behind();
        let inits = self.c.inits.clone();
        let mut main = String::new();
        for i in inits {
            let n = self.func(i);
            writeln!(main, "  {n}();").unwrap();
        }
        if self.opt.test {
            main.push_str("  i64 failed = 0, total = 0;\n");
            for (name, i) in self.c.tests.clone() {
                let n = self.func(i);
                let s = self.str_lit(&name);
                writeln!(main, "  failed += !bg_test({s}, (void (*)(void)){n}); total++;").unwrap();
            }
            main.push_str("  bg_test_report(total, failed);\n");
        }
        main.push_str("}\n");
        loop {
            if let Some(i) = self.queue.pop() {
                self.function(i);
            } else if let Some(v) = self.virt_queue.pop() {
                self.dispatcher(v);
            } else {
                break;
            }
        }
        let ex = self.exception_tids();
        // Container code: instantiating one may ask for helpers of another type.
        let mut containers = String::new();
        let (mut l0, mut d0, mut s0, mut k0) = (HashMap::new(), HashMap::new(), HashSet::new(), HashSet::new());
        loop {
            let mut changed = false;
            for (t, f) in self.lists.clone() {
                if l0.get(&t) != Some(&f) {
                    l0.insert(t, f);
                    changed = true;
                    self.list_deps(t, f);
                }
            }
            for (t, f) in self.dicts.clone() {
                if d0.get(&t) != Some(&f) {
                    d0.insert(t, f);
                    changed = true;
                    self.dict_deps(t, f);
                }
            }
            for t in self.sets.clone().into_keys() {
                if s0.insert(t) {
                    changed = true;
                    self.set_deps(t);
                }
            }
            for t in self.sortkeys.clone().into_keys() {
                if k0.insert(t) {
                    changed = true;
                    self.less_fn(t.1);
                }
            }
            while let Some(i) = self.queue.pop() {
                changed = true;
                self.function(i);
            }
            while let Some(v) = self.virt_queue.pop() {
                changed = true;
                self.dispatcher(v);
            }
            if !changed {
                break;
            }
        }
        for (t, f) in self.lists.clone() {
            self.list_inst(&mut containers, t, f);
        }
        for (t, f) in self.dicts.clone() {
            self.dict_inst(&mut containers, t, f);
        }
        for t in self.sets.clone().into_keys() {
            self.set_inst(&mut containers, t);
        }
        for (t, k) in self.sortkeys.clone().into_keys() {
            self.sortkey_inst(&mut containers, t, k);
        }
        let mut globals = String::new();
        let mut roots = vec![];
        for i in 0..self.c.globals.len() {
            if self.moved.contains(&(i as u32)) {
                continue;
            }
            let (t, used) = (self.c.globals[i].ty, self.c.globals[i].used_in_fn);
            if !used || self.c.t.open_var(t).is_some() || matches!(self.k(t), TyK::Unit | TyK::Never) {
                continue;
            }
            let ct = self.cty(t);
            writeln!(globals, "static {ct} g{i};").unwrap();
            if self.c.globals[i].needs_flag {
                writeln!(globals, "static bool set_g{i};").unwrap();
            }
            for p in self.ptr_paths(t, &format!("g{i}")) {
                roots.push(match p.strip_suffix(text::MARK) {
                    Some(p) => format!("(void**)((char*)&{p} + 1)"),
                    None => format!("(void**)&{p}"),
                });
            }
        }
        if self.c.uses_python {
            roots.push("(void**)&cy_py_keep".into());
        }
        self.funcs += &format!("void cy_user_main(void) {{\n{}{main}", if self.hashes_text { "  cy_text_seeds();\n" } else { "" });
        let mut tables = String::new();
        writeln!(tables, "void** const cy_globals[] = {{ {} }};\nconst u32 cy_global_count = {};", if roots.is_empty() { "0".into() } else { roots.join(", ") }, roots.len()).unwrap();
        tables += &ex;
        if self.opt.trace {
            tables.push_str("const CyFuncInfo cy_funcs[] = {\n");
            for (i, n, s) in &self.func_table {
                writeln!(tables, "{{(const void*)fn{i}, {}, {}, {}}},", c_str(n), c_str(&crate::diag::source_path(s.file)), s.line).unwrap();
            }
            writeln!(tables, "{{0,0,0,0}}}};\nconst u32 cy_func_count = {};", self.func_table.len()).unwrap();
        } else {
            tables.push_str("const CyFuncInfo cy_funcs[] = {{0,0,0,0}};\nconst u32 cy_func_count = 0;\n");
        }
        let mut parts = units::Parts { globals, containers, tables, ..Default::default() };
        let shared = crate::driver::uses_cores(&self.funcs);
        if self.c.uses_threads || crate::driver::uses_blas(&self.funcs) || shared {
            parts.head.push_str("#define CY_MT 1\n");
        }
        // whoever draws needs OpenGL for the loops, too, so that both work on the same arrays (std/gpucuda.h)
        if self.c.modules.iter().any(|m| m.is_std && m.name == "moderngl") {
            parts.head.push_str("#define CYG_DRAWS_TOO 1\n");
        }
        if self.c.uses_python {
            parts.head.push_str("#include \"pybridge.h\"\n");
        }
        parts.head.push_str("#include \"cypra.h\"\n#include \"gen.h\"\n");
        if shared {
            parts.head.push_str("#include \"cores.h\"\n");
        }
        if self.opt.test {
            parts.helpers = include_str!("test_support.c").to_string();
        }
        for (to, from) in [
            (&mut parts.fwd, &mut self.fwd), (&mut parts.defs, &mut self.defs), (&mut parts.data, &mut self.data), (&mut parts.protos, &mut self.protos),
            (&mut parts.helpers, &mut self.helpers), (&mut parts.funcs, &mut self.funcs),
        ] {
            to.push_str(&std::mem::take(from));
        }
        parts.data += &self.cards;
        if self.opt.wide != Wide::No {
            parts.head = format!("#define CY_VERSIONS 1 /* there are functions for newer processors */\n{}", parts.head);
            wide::choose(&mut parts, &mut self.marks, self.opt.wide, &mut self.c.remarks);
        }
        if !self.opt.trace {
            wide::keep_promises(&mut parts);
        }
        let units = units::split(self, &parts);
        Output { explained: std::mem::take(&mut self.explained), code: self.whole(&parts), units, marks: std::mem::take(&mut self.marks), links: std::mem::take(&mut self.links), headers: std::mem::take(&mut self.headers) }
    }

    /// The program in one piece.
    fn whole(&self, p: &units::Parts) -> String {
        let mut o = format!("#line 1 \"{}\"\n{}{}", crate::calls::WHOLE, self.bare_define(), p.head);
        self.headers.iter().for_each(|h| o += &h.line());
        let names: Vec<String> = (0..self.rows.len()).map(|i| format!("Q{} = {}", 16 + i, 16 + i)).collect();
        writeln!(o, "enum {{ {} }};", if names.is_empty() { "Q16 = 16".into() } else { names.join(", ") }).unwrap();
        let bares: Vec<String> = self.bare_numbers().iter().enumerate().map(|(i, k)| format!("W{i} = {k}")).collect();
        if !bares.is_empty() {
            writeln!(o, "enum {{ {} }};", bares.join(", ")).unwrap();
        }
        o += &p.fwd;
        o += &p.defs;
        let mut places = units::Places::default();
        places.table("static const CyLoc LOC", self, &(0..self.locs.len()).collect::<Vec<_>>());
        o += &places.texts;
        o += &places.tables;
        for part in [&p.data, &p.globals, &p.protos, &p.containers, &p.helpers, &p.funcs] {
            o += part;
        }
        writeln!(o, "const CyType cy_types[] = {{ CY_BUILTIN_TYPES,\n{}\n}};\nconst u32 cy_type_count = {};", self.rows.join(",\n"), 16 + self.rows.len()).unwrap();
        o + &p.tables
    }

    fn exception_tids(&mut self) -> String {
        let mut v = vec![];
        for n in crate::check::special::RUNTIME_ERRORS {
            let c = self.c.prelude_class(n);
            let t = self.c.t.mk(TyK::Adt(c, vec![]));
            v.push(self.tid(t).to_string());
        }
        let mut s = format!("const u32 cy_exc_tid[CY_E_COUNT] = {{ {} }};\n", v.join(", "));
        if self.c.uses_python {
            let c = self.c.prelude_class("PythonError");
            let t = self.c.t.mk(TyK::Adt(c, vec![]));
            writeln!(s, "const u32 cy_py_error_tid = {};", self.tid(t)).unwrap();
        }
        s
    }

    // ---------------------------------------------------------------- small tables

    pub fn loc(&mut self, sp: Span) -> String {
        if sp.line == 0 {
            return "0".into(); // a line that check/special.rs has written: there is no place to show
        }
        // the function whose text this is; of a generic one the version that is being written, or the first
        let owner = self.origin.get(&sp).filter(|v| !v.contains(&self.f.inst)).map_or(self.f.inst, |v| v[0]);
        let key = (sp, owner);
        let i = match self.loc_map.get(&key) {
            Some(i) => *i,
            None => {
                let f = self.c.insts.get(owner as usize).map(|i| i.name.replace("$raw", "")).unwrap_or_default();
                self.locs.push((sp, f));
                self.loc_map.insert(key, self.locs.len() - 1);
                self.locs.len() - 1
            }
        };
        format!("&LOC[{i}]")
    }

    // ---------------------------------------------------------------- types

    pub fn class_kind(&self, t: Ty) -> Option<ClassKind> {
        self.c.kind_of(t)
    }
    pub fn plain_enum(&self, t: Ty) -> bool {
        match self.c.adt(t) {
            Some((c, _)) => {
                let d = self.c.class_def(c);
                d.kind == ClassKind::Enum && d.variants.iter().all(|v| v.fields.is_empty())
            }
            None => false,
        }
    }
    /// Values represented by one machine pointer that is never NULL.
    pub fn is_ptr(&self, t: Ty) -> bool {
        match self.c.t.k(t) {
            TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::File | TyK::Fn(..) | TyK::Iter(_) | TyK::Task(_) | TyK::Chan(_) | TyK::Item(_) | TyK::Py
            | TyK::Ptr | TyK::CStr => true,
            TyK::Adt(..) => self.class_kind(t) != Some(ClassKind::Struct) && !self.plain_enum(t) && !self.value_enum(t),
            TyK::Opt(x) => self.is_ptr(*x),
            _ => false,
        }
    }
    pub fn is_struct(&self, t: Ty) -> bool {
        self.class_kind(t) == Some(ClassKind::Struct)
    }

    /// The struct Block of the module bits: sixteen bytes that the C compiler keeps in a register for vectors
    pub fn is_block(&self, t: Ty) -> bool {
        self.is_struct(t) && self.c.adt(t).is_some_and(|(c, _)| {
            let c = &self.c.classes[c as usize];
            c.def.name == "Block" && self.c.modules[c.module].is_std && self.c.modules[c.module].name == "bits"
        })
    }

    /// What follows the dot behind a value of a struct, for its field `i`
    pub fn member(&self, t: Ty, i: usize) -> String { if self.is_block(t) { format!("v[{i}]") } else { format!("f{i}") } }

    pub fn cty(&mut self, t: Ty) -> String {
        match self.k(t) {
            TyK::Int(IntK::I64) if self.is_narrow() => "i32".into(),
            TyK::Int(k) => k.c_name().into(),
            TyK::F64 => "f64".into(),
            TyK::F32 => "f32".into(),
            TyK::Bool => "bool".into(),
            TyK::Str => "CyS".into(),
            TyK::Unit | TyK::Never => "void".into(),
            TyK::Ptr => "void*".into(),
            TyK::CStr => "const char*".into(),
            TyK::File => "CyFile*".into(),
            TyK::Py => "CyPy*".into(),
            TyK::Fn(..) => "CyClosure*".into(),
            TyK::Item(_) => "void*".into(),
            TyK::Task(_) => "CyTask*".into(),
            TyK::Chan(_) => "CyChan*".into(),
            TyK::Opt(x) if self.same_as_opt(x) => self.cty(x),
            TyK::Adt(..) if self.plain_enum(t) => "i32".into(),
            TyK::Adt(..) if matches!(self.class_kind(t), Some(ClassKind::Trait | ClassKind::Enum)) && !self.value_enum(t) => {
                self.define(t);
                if self.class_kind(t) == Some(ClassKind::Enum) && matches!(self.repr(t), enums::Repr::Tagged) { "CyEnum*".into() } else { "CyObj*".into() }
            }
            TyK::Var(_) => "void*".into(),
            _ => {
                self.define(t);
                let n = self.tname(t);
                if self.is_ptr(t) { format!("{n}*") } else { n }
            }
        }
    }

    /// Name of the struct behind a type.
    pub fn tname(&self, t: Ty) -> String {
        let t = self.c.t.sh(t);
        match self.c.t.k(t) {
            TyK::List(x) if self.c.t.sh(*x) == STR => "CyListStr".into(),
            TyK::List(x) if self.c.t.sh(*x) == U8 => "CyListU8".into(),
            TyK::List(_) => format!("L{}", t.0),
            TyK::Dict(..) => format!("D{}", t.0),
            TyK::Set(_) => format!("Z{}", t.0),
            TyK::Tuple(_) => format!("T{}", t.0),
            TyK::Opt(_) => format!("O{}", t.0),
            TyK::Iter(_) => format!("I{}", t.0),
            _ => format!("C{}", t.0),
        }
    }

    /// Emits the C definition of a type; by-value members first.
    pub fn define(&mut self, t: Ty) {
        let t = self.c.t.sh(t);
        if !self.defined.insert(t) {
            return;
        }
        let n = self.tname(t);
        let mut body = String::new();
        match self.k(t) {
            TyK::List(x) => {
                self.lists.entry(t).or_insert((false, false));
                if n.starts_with("Cy") {
                    return;
                }
                writeln!(self.fwd, "typedef struct {n} {n};").unwrap();
                let mut e = x;
                while let TyK::Opt(y) = self.k(e) {
                    if !self.same_as_opt(y) {
                        break;
                    }
                    e = y;
                }
                if matches!(self.k(e), TyK::List(_)) || (matches!(self.k(e), TyK::Adt(..)) && self.class_kind(e) == Some(ClassKind::Class)) {
                    // the struct first: such an object may have a list like this one inside of it, header and all
                    writeln!(self.defs, "struct {n} {{ CY_LIST_FIELDS({}*) }};", self.tname(e)).unwrap();
                    self.cty(x);
                    return;
                }
                let ct = self.cty(x);
                write!(body, "CY_LIST_FIELDS({ct})").unwrap();
            }
            TyK::Dict(k, v) => {
                self.dicts.entry(t).or_insert(false);
                writeln!(self.fwd, "typedef struct {n} {n};\ntypedef struct {n}E {n}E;").unwrap();
                let (ck, cv) = (self.cty(k), self.cty(v));
                self.need_def(k);
                self.need_def(v);
                writeln!(self.defs, "struct {n}E CY_DICT_ENTRY({ck}, {cv});").unwrap();
                write!(body, "CY_DICT_FIELDS({n}E)").unwrap();
            }
            TyK::Set(k) => {
                self.sets.insert(t, ());
                writeln!(self.fwd, "typedef struct {n} {n};\ntypedef struct {n}E {n}E;").unwrap();
                let ck = self.cty(k);
                self.need_def(k);
                writeln!(self.defs, "struct {n}E CY_SET_ENTRY({ck});").unwrap();
                write!(body, "CY_DICT_FIELDS({n}E)").unwrap();
            }
            TyK::Tuple(v) => {
                writeln!(self.fwd, "typedef struct {n} {n};").unwrap();
                for (i, x) in v.iter().enumerate() {
                    let ct = self.cty(*x);
                    self.need_def(*x);
                    write!(body, "{ct} f{i}; ").unwrap();
                }
                if v.is_empty() {
                    body.push_str("char empty;");
                }
            }
            TyK::Opt(x) => {
                writeln!(self.fwd, "typedef struct {n} {n};").unwrap();
                let ct = self.cty(x);
                self.need_def(x);
                write!(body, "bool has; {ct} v;").unwrap();
            }
            TyK::Iter(x) => {
                writeln!(self.fwd, "typedef struct {n} {n};").unwrap();
                let ct = self.cty(x);
                write!(body, "CyObj h; bool (*next)(void*, {ct}*); CyExc* thrown; i32 state, end : 31; u32 plain : 1;").unwrap();
            }
            TyK::Adt(..) => {
                let ci = self.c.class_inst(t).expect("checked class");
                match self.class_kind(t).unwrap() {
                    ClassKind::Trait => return,
                    ClassKind::Enum if self.value_enum(t) => {
                        writeln!(self.fwd, "typedef struct {n} {n};").unwrap();
                        body = self.value_members(t);
                    }
                    ClassKind::Enum => {
                        let vars = self.c.class_insts[ci].variants.clone();
                        for (i, (_, fs)) in vars.iter().enumerate() {
                            writeln!(self.fwd, "typedef struct {n}_{i} {n}_{i};").unwrap();
                            let bare = self.bare((10 + i as u32, t)).is_some();
                            let mut b = String::from(if fs.is_empty() { "CyObj h; " } else if bare { "" } else { "u32 tid_; " });
                            for j in self.payload_order(t, i as u32) {
                                let ct = self.cty(fs[j].1);
                                self.need_def(fs[j].1);
                                write!(b, "{ct} f{j}; ").unwrap();
                            }
                            writeln!(self.defs, "struct {n}_{i} {{ {b}}};").unwrap();
                        }
                        return;
                    }
                    k => {
                        writeln!(self.fwd, "typedef struct {n} {n};").unwrap();
                        if self.is_block(t) {
                            // nothing but the vector: with a name for its halves next to it the C compiler passes it like two numbers, and keeps it in memory
                            writeln!(self.defs, "struct {n} {{ CyV16 v; }};").unwrap();
                            return;
                        }
                        if k == ClassKind::Class && self.bare((0, t)).is_none() {
                            body.push_str("CyObj h; ");
                        }
                        let fields = self.c.class_insts[ci].fields.clone();
                        for i in self.field_order(t) {
                            let f = &fields[i];
                            let ct = match self.field_inside(t, i as u32) {
                                Some(n) => self.array_type(f.ty, n),
                                None if self.field_header(t, i as u32) => {
                                    self.cty(f.ty);
                                    self.tname(f.ty)
                                }
                                None => self.cty(f.ty),
                            };
                            self.need_def(f.ty);
                            let m = if k == ClassKind::Class { self.field_members(t, i as u32, &ct) } else { format!("{ct} f{i}; ") };
                            body.push_str(&m);
                        }
                        if fields.is_empty() && k == ClassKind::Struct {
                            body.push_str("char empty;");
                        }
                    }
                }
            }
            _ => return,
        }
        writeln!(self.defs, "struct {n} {{ {body} }};").unwrap();
    }
    fn need_def(&mut self, t: Ty) {
        if !self.is_ptr(t) {
            self.cty(t);
        }
    }

    /// C paths of all GC pointers inside a value of type `t` stored at `at`; that of a text ends with text::MARK.
    pub fn ptr_paths(&mut self, t: Ty, at: &str) -> Vec<String> {
        match self.k(t) {
            TyK::Ptr | TyK::CStr | TyK::Var(_) => vec![],
            TyK::Opt(x) if !self.same_as_opt(x) => self.ptr_paths(x, &format!("{at}.v")),
            TyK::Opt(x) => self.ptr_paths(x, at),
            _ if self.is_ptr(t) => vec![at.to_string()],
            TyK::Str => vec![format!("{at}{}", text::MARK)],
            TyK::Tuple(v) => v.into_iter().enumerate().flat_map(|(i, x)| self.ptr_paths(x, &format!("{at}.f{i}"))).collect(),
            TyK::Adt(..) if self.is_struct(t) => {
                let ci = self.c.class_inst(t).expect("checked class");
                let fs: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                fs.into_iter().enumerate().flat_map(|(i, x)| self.ptr_paths(x, &format!("{at}.f{i}"))).collect()
            }
            _ => self.value_ptrs(t, at),
        }
    }

    pub fn row(&mut self, name: &str, kind: &str, size: &str, ptrs: Vec<String>, parent: Tid) -> Tid {
        let tid = Tid(16 + self.rows.len() as u32);
        let p = if ptrs.is_empty() { "0".to_string() } else {
            writeln!(self.data, "static const u32 P{tid}[] = {{ {} }};", ptrs.join(", ")).unwrap();
            format!("P{tid}")
        };
        self.rows.push(format!("{{ {}, {kind}, {size}, {}, {p}, {parent}, 0, 0 }}", c_str(name), ptrs.len()));
        tid
    }
    /// Offsets of pointers in struct `s` given member paths.
    pub fn offs(&self, s: &str, paths: Vec<String>) -> Vec<String> {
        paths.into_iter().map(|p| match p.trim_start_matches('.').strip_suffix(text::MARK) {
            Some(p) => format!("offsetof({s}, {p}) + 1"),
            None => format!("offsetof({s}, {})", p.trim_start_matches('.')),
        }).collect()
    }

    /// Runtime type id of an object type (class instance, list, dict, set).
    pub fn tid(&mut self, t: Ty) -> Tid {
        let t = self.c.t.sh(t);
        if let TyK::List(x) = self.k(t) {
            if self.c.t.sh(x) == STR {
                return Tid(7);
            }
            if self.c.t.sh(x) == U8 {
                return Tid(9);
            }
        }
        if let Some(i) = self.tids.get(&(0, t)) {
            return *i;
        }
        self.cty(t);
        let n = self.tname(t);
        let show = self.c.t.show(t);
        let r = match self.k(t) {
            TyK::List(_) => self.row(&show, "CY_RECORD", &format!("sizeof({n})"), vec![format!("offsetof({n}, data)")], Tid(0)),
            TyK::Dict(..) | TyK::Set(_) => self.row(&show, "CY_RECORD", &format!("sizeof({n})"), vec![format!("offsetof({n}, ents)"), format!("offsetof({n}, index)")], Tid(0)),
            TyK::Adt(..) => {
                let ci = self.c.class_inst(t).expect("checked class");
                let parent = match self.c.class_insts[ci].parent {
                    Some(p) => self.tid(p),
                    None => Tid(0),
                };
                let fs: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                // a field that nobody sets is not there, and a list inside of the object has no memory of its own
                let fs: Vec<(usize, Ty)> = fs.into_iter().enumerate().filter(|(i, _)| self.has_field(t, *i as u32) != late::Has::Never && self.field_inside(t, *i as u32).is_none()).collect();
                let paths: Vec<String> = fs.into_iter().flat_map(|(i, x)| if self.field_header(t, i as u32) { vec![format!(".f{i}.data")] } else { self.ptr_paths(x, &format!(".f{i}")) }).collect();
                let p = self.offs(&n, paths);
                let r = self.row(&show, if p.is_empty() { "CY_LEAF" } else { "CY_RECORD" }, &format!("sizeof({n})"), p, parent);
                if self.packs() {
                    self.relink(t, r);
                }
                r
            }
            _ => unreachable!("no type id for {show}"),
        };
        self.tids.insert((0, t), r);
        r
    }
    /// Type id of the element buffer of a list, dict or set.
    pub fn buf_tid(&mut self, t: Ty) -> Tid {
        let t = self.c.t.sh(t);
        if let TyK::List(x) = self.k(t) {
            if self.c.t.sh(x) == STR {
                return Tid(8);
            }
            if self.c.t.sh(x) == U8 {
                return Tid(10);
            }
        }
        if let Some(i) = self.tids.get(&(1, t)) {
            return *i;
        }
        self.cty(t);
        let n = self.tname(t);
        let show = format!("buffer of {}", self.c.t.show(t));
        let r = match self.k(t) {
            TyK::List(x) => self.array_row(&show, x),
            TyK::Dict(k, v) => {
                let mut p = self.ptr_paths(k, ".key");
                p.extend(self.ptr_paths(v, ".val"));
                let p = self.offs(&format!("{n}E"), p);
                self.row(&show, if p.is_empty() { "CY_LEAF" } else { "CY_ARRAY" }, &format!("sizeof({n}E)"), p, Tid(0))
            }
            TyK::Set(k) => {
                let p = self.ptr_paths(k, ".key");
                let p = self.offs(&format!("{n}E"), p);
                self.row(&show, if p.is_empty() { "CY_LEAF" } else { "CY_ARRAY" }, &format!("sizeof({n}E)"), p, Tid(0))
            }
            _ => unreachable!(),
        };
        self.tids.insert((1, t), r);
        r
    }
    fn array_row(&mut self, show: &str, x: Ty) -> Tid {
        let ct = self.cty(x);
        let p = if self.is_ptr(x) || self.is_text(x) {
            if self.ptr_paths(x, "x").is_empty() { vec![] } else { vec![if self.is_text(x) { "1" } else { "0" }.to_string()] }
        } else {
            let p = self.ptr_paths(x, "");
            self.offs(&ct, p)
        };
        self.row(show, if p.is_empty() { "CY_LEAF" } else { "CY_ARRAY" }, &format!("sizeof({ct})"), p, Tid(0))
    }
    pub fn has_ptrs(&mut self, t: Ty) -> bool {
        !self.ptr_paths(t, "x").is_empty()
    }
    /// Type id of enum variant `v`.
    pub fn variant_tid(&mut self, t: Ty, v: u32) -> Tid {
        let t = self.c.t.sh(t);
        let key = (10 + v, t);
        if let Some(i) = self.tids.get(&key) {
            return *i;
        }
        self.cty(t);
        let ci = self.c.class_inst(t).expect("checked class");
        let n = format!("{}_{v}", self.tname(t));
        let (name, fs) = self.c.class_insts[ci].variants[v as usize].clone();
        let paths: Vec<String> = fs.iter().enumerate().flat_map(|(i, x)| self.ptr_paths(x.1, &format!(".f{i}"))).collect();
        let p = self.offs(&n, paths);
        let r = self.row(&name, if p.is_empty() { "CY_LEAF" } else { "CY_RECORD" }, &format!("sizeof({n})"), p, Tid(0));
        self.tids.insert(key, r);
        r
    }

    /// `struct { CyObj h; T v; }`: variable cells, task arguments and results. Returns (C name, type id).
    pub fn boxed(&mut self, t: Ty) -> (String, Tid) {
        let t = self.c.t.sh(t);
        let n = format!("B{}", t.0);
        if self.boxes.insert(t) {
            let ct = self.cty(t);
            writeln!(self.fwd, "typedef struct {n} {n};").unwrap();
            writeln!(self.defs, "struct {n} {{ CyObj h; {ct} v; }};").unwrap();
            let p = self.ptr_paths(t, ".v");
            let p = self.offs(&n, p);
            let show = format!("box of {}", self.c.t.show(t));
            let r = self.row(&show, if p.is_empty() { "CY_LEAF" } else { "CY_RECORD" }, &format!("sizeof({n})"), p, Tid(0));
            self.tids.insert((2, t), r);
        }
        (n, self.tids[&(2, t)])
    }

    /// Environment struct of a closure item. Returns its C name and type id.
    pub fn env_type(&mut self, item: u32) -> (String, Tid) {
        let n = format!("V{item}");
        let key = (3, Ty(item));
        if self.envs.insert(item) {
            let caps: Vec<(Ty, bool)> = self.c.items[item as usize].captures.iter().map(|c| (c.ty, c.cell)).collect();
            let mut b = String::from("CyObj h; ");
            let mut p = vec![];
            for (i, (t, cell)) in caps.into_iter().enumerate() {
                if cell {
                    let (bn, _) = self.boxed(t);
                    write!(b, "{bn}* c{i}; ").unwrap();
                    p.push(format!(".c{i}"));
                } else {
                    let ct = self.cty(t);
                    write!(b, "{ct} c{i}; ").unwrap();
                    p.extend(self.ptr_paths(t, &format!(".c{i}")));
                }
            }
            writeln!(self.fwd, "typedef struct {n} {n};").unwrap();
            writeln!(self.defs, "struct {n} {{ {b}}};").unwrap();
            let p = self.offs(&n, p);
            let r = self.row("closure", if p.is_empty() { "CY_LEAF" } else { "CY_RECORD" }, &format!("sizeof({n})"), p, Tid(0));
            self.tids.insert(key, r);
        }
        (n, self.tids[&key])
    }

    // ---------------------------------------------------------------- functions

    /// An instance that asked for the type of values which do not exist (check/early.rs) has another body than one for values that do. Neither it nor
    /// one that calls it may be the function that others use, except for those that knew the same.
    fn stay_apart(&mut self) {
        let mut todo: Vec<InstId> = (0..self.c.insts.len() as u32).filter(|i| self.c.insts[*i as usize].blind).collect();
        if todo.is_empty() {
            return;
        }
        let mut callers: HashMap<InstId, Vec<InstId>> = HashMap::new();
        for i in 0..self.c.insts.len() {
            stmts::deep(&self.c.insts[i].body.stmts, &mut |e| match &e.k {
                TX::Call(f, _) | TX::CallItem(f, ..) | TX::New(Some(f), ..) | TX::ItemFn(_, f) => callers.entry(*f).or_default().push(i as InstId),
                TX::CallVirt(v, _) => self.c.virts[*v as usize].impls.iter().for_each(|x| callers.entry(x.1).or_default().push(i as InstId)),
                _ => {}
            }, &mut |_| {});
        }
        while let Some(i) = todo.pop() {
            if self.apart.insert(i) {
                todo.extend(callers.get(&i).into_iter().flatten());
            }
        }
    }

    /// Instances whose types became equal after inference share one C function.
    pub fn canon(&mut self, i: InstId) -> InstId {
        if let Some(c) = self.canon.get(&i) {
            return *c;
        }
        let x = &self.c.insts[i as usize];
        let mut tp: Vec<(&String, Ty)> = x.tparams.iter().map(|(n, t)| (n, *t)).collect();
        tp.sort();
        let tp: Vec<String> = tp.into_iter().map(|(n, t)| (n.clone(), t)).collect::<Vec<_>>().into_iter().map(|(n, t)| format!("{n}={}", self.c.t.resolve(t).0)).collect();
        let x = &self.c.insts[i as usize];
        let ps: Vec<u32> = x.params.iter().map(|p| self.c.t.sh(*p).0).collect();
        let me = x.self_ty.map(|s| self.c.t.sh(s).0);
        let key = format!("{:?}|{me:?}|{:?}|{ps:?}|{tp:?}|{:?}|{}", std::rc::Rc::as_ptr(&x.def), x.item, x.known, if x.name.starts_with('<') { i } else { 0 });
        let key = if self.apart.contains(&i) || x.blind { format!("{key}|{}", x.seen_as) } else { key };
        let c = *self.canon_key.entry(key).or_insert(i);
        self.canon.insert(i, c);
        c
    }

    /// C name of an instance; queues its body for emission.
    pub fn func(&mut self, i: InstId) -> String {
        let i = self.canon(i);
        if self.queued.insert(i) {
            self.assert_known(i);
            self.queue.push(i);
            let sig = self.signature(i, &format!("fn{i}"));
            writeln!(self.protos, "static {sig};").unwrap();
        }
        format!("fn{i}")
    }

    pub fn signature(&mut self, i: InstId, name: &str) -> String {
        let x = &self.c.insts[i as usize];
        let (ret, item, self_ty, params, locals) = (x.ret, x.item, x.self_ty, x.body.params.clone(), x.body.locals.clone());
        let mut ps = vec![];
        if item.is_some() {
            ps.push("void* env_".to_string());
        }
        for (k, l) in params.iter().enumerate() {
            let t = locals[*l as usize].ty;
            let ct = self.cty(t);
            let by_ptr = k == 0 && item.is_none() && self_ty == Some(self.c.t.sh(t)) && self.is_struct(t) && locals[*l as usize].name == self.c.insts[i as usize].def.params[0].name
                && !self.c.insts[i as usize].def.has_decorator("staticmethod");
            ps.push(if by_ptr || self.by_ref.contains(&(i, *l)) { format!("{ct}* p{l}") } else { format!("{ct} p{l}") });
        }
        let ct = self.ret_type(ret);
        let nr = if self.k(ret) == TyK::Never { "__attribute__((noreturn)) " } else { "" };
        let def = &self.c.insts[i as usize].def;
        let inl = if def.has_decorator("noinline") { "__attribute__((noinline)) " } else if def.has_decorator("inline") || self.lean.contains(&i) || self.tiny.get(i as usize) == Some(&true) { "inline " } else { "" };
        format!("{nr}{inl}{ct} {name}({})", if ps.is_empty() { "void".into() } else { ps.join(", ") })
    }

    /// Small functions without loops that take or return structs or tuples of numbers. Called, they pass these through memory: written in pieces of 16 bytes and read in
    /// pieces of 32, which makes the processor wait. `inline` tells the C compiler to look at larger functions than usual, as it does for
    /// methods in the class of a C++ program.
    pub fn find_lean(&mut self) {
        const NODES: usize = 150;
        for i in 0..self.c.insts.len() as InstId {
            let x = &self.c.insts[i as usize];
            // not those with lists or texts, such as the arrays of numpy: their functions do much more than pass numbers on
            let parts = |t: Ty| (self.is_struct(t) || matches!(self.c.t.k(t), TyK::Tuple(v) if v.len() > 1)) && self.only_numbers(t);
            if x.is_gen || !(parts(x.ret) || x.body.params.iter().any(|p| parts(x.body.locals[*p as usize].ty))) {
                continue;
            }
            let (mut n, mut loops) = (0, false);
            stmts::deep(&x.body.stmts, &mut |_| n += 1, &mut |s| loops |= matches!(s.k, SX::For(..) | SX::While(..) | SX::ParFor { .. } | SX::Try { .. }));
            if n <= NODES && !loops {
                self.lean.insert(i);
            }
        }
    }

    /// Is it a number, or a struct or tuple that has nothing but numbers in it?
    fn only_numbers(&self, t: Ty) -> bool {
        match self.c.t.k(t) {
            TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool => true,
            TyK::Tuple(v) => v.iter().all(|t| self.only_numbers(*t)),
            _ if self.is_struct(t) => self.c.class_map.get(&self.c.t.sh(t)).is_some_and(|ci| self.c.class_insts[*ci].fields.iter().all(|f| self.only_numbers(f.ty))),
            _ => false,
        }
    }

    /// Whether instance `i` takes a struct `self` by address.
    pub fn self_by_ptr(&self, i: InstId) -> bool {
        let x = &self.c.insts[i as usize];
        x.item.is_none() && x.self_ty.is_some_and(|s| self.is_struct(s)) && !x.def.has_decorator("staticmethod")
    }
    /// Is this a class that became a struct (values.rs)? Its objects never change, but the place where one is may get another one while a method
    /// of it runs: `xs[0].f()` where f() assigns to xs[0], or clears xs. Python goes on with the old object. So a method gets the address of a
    /// place only when no other code reaches that place, see `still`, and otherwise the address of a copy.
    pub fn was_class(&self, t: Ty) -> bool {
        self.c.adt(t).is_some_and(|a| self.c.was_class.contains(&a.0))
    }
    /// Does nothing else assign to the place `e` while a function runs that the current one calls? True for variables that no other function
    /// knows, for parts of them that are not behind a pointer, and for `self`, whose place the caller has chosen in the same way.
    pub fn still(&self, e: &TE) -> bool {
        match &e.k {
            TX::Local(l) => self.f.locals[*l as usize].store == Store::Plain && !self.by_ref.contains(&(self.f.inst, *l)),
            TX::Field(b, ..) => self.is_struct(b.ty) && self.still(b),
            TX::TupleGet(b, _) => self.still(b),
            TX::Unwrap(b, _) => !self.is_ptr(b.ty) && self.still(b),
            _ => false,
        }
    }
    /// Can a value of this type lead to a file, or to a class of the library that owns a socket, a process, a buffer of the graphics card ...? The
    /// collector closes these when nothing refers to them any more. In Python a variable refers to its value until the function ends, also when it
    /// is not used again, so such variables stay in memory where the collector finds them. This also keeps `self` during a method that only took
    /// the number of the thing out of it.
    pub fn owns(&mut self, t: Ty) -> bool {
        if self.owners.is_none() {
            self.owners = Some(self.find_owners());
        }
        self.leads_to_file(t, self.owners.as_ref().unwrap())
    }
    /// Classes and enums are looked up in `owners`, so this comes to an end.
    fn leads_to_file(&self, t: Ty, owners: &HashSet<Ty>) -> bool {
        match self.c.t.k(t) {
            TyK::File => true,
            TyK::Adt(..) => owners.contains(&self.c.t.sh(t)),
            TyK::Item(i) => self.c.items[*i as usize].captures.iter().any(|c| self.leads_to_file(c.ty, owners)),
            _ => self.c.t.children(t).into_iter().any(|x| self.leads_to_file(x, owners)),
        }
    }
    fn find_owners(&mut self) -> HashSet<Ty> {
        let traits: Vec<Ty> = self.c.class_insts.iter().map(|x| x.ty).filter(|t| self.c.kind_of(*t) == Some(ClassKind::Trait)).collect();
        let mut owners = HashSet::new();
        loop {
            let before = owners.len();
            for x in &self.c.class_insts {
                if x.fields.iter().map(|f| f.ty).chain(x.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1))).any(|f| self.leads_to_file(f, &owners)) {
                    owners.insert(self.c.t.sh(x.ty));
                }
                // a variable with the type of the base class may hold such an object, too
                if let (true, Some(p)) = (owners.contains(&self.c.t.sh(x.ty)), x.parent) {
                    owners.insert(self.c.t.sh(p));
                }
            }
            for t in &traits {
                if !owners.contains(&self.c.t.sh(*t)) && owners.clone().into_iter().any(|u| self.c.is_sub(u, *t).unwrap_or(false)) {
                    owners.insert(self.c.t.sh(*t));
                }
            }
            if owners.len() == before {
                return owners;
            }
        }
    }
    fn function(&mut self, i: InstId) {
        let Some((b, sums)) = self.adds_itself(i) else { return self.function_as(i, tails::Sums::No) };
        let whole = std::mem::replace(&mut self.c.insts[i as usize].body.stmts, b);
        self.function_as(i, sums);
        std::mem::forget(std::mem::replace(&mut self.c.insts[i as usize].body.stmts, whole)); // tables know statements by their address: no other may get one again
        self.func_table.pop();
        self.function_as(i, tails::Sums::All);
        self.sum_door(i);
    }
    fn function_as(&mut self, i: InstId, sums: tails::Sums) {
        let x = &mut self.c.insts[i as usize];
        let body = std::mem::take(&mut x.body);
        let (item, is_gen, is_init, name, sp) = (x.item, x.is_gen, x.name.starts_with("<main") || x.name.starts_with("<module"), x.name.clone(), x.def.span);
        let module = x.module;
        let by_ptr = self.self_by_ptr(i);
        let mut f = Fun { inst: i, locals: body.locals.clone(), gen: is_gen, self_ptr: by_ptr && !is_gen, env: item, quiet: self.quiet.contains(&i), sums, ..Fun::default() };
        f.body_now = Some(&body.stmts[..]);
        f.esc = stmts::try_locals(&body.stmts);
        f.tries = stmts::has_try(&body.stmts);
        f.keys = self.find_keys(&body);
        if !is_gen {
            for (l, x) in body.locals.iter().enumerate() {
                if matches!(x.store, Store::Plain | Store::Cell) && self.owns(x.ty) {
                    f.esc.insert(l as LocalId);
                }
            }
        }
        f.own = self.sites.own.iter().filter(|(k, _)| k.0 == i).map(|(k, r)| (k.1, *r)).collect();
        f.made = self.made_in(&body.stmts);
        if is_init {
            for (g, x) in self.c.globals.iter().enumerate() {
                if x.module == module && !x.used_in_fn {
                    f.own_globals.insert(g as u32);
                }
            }
        }
        f.name = name.clone();
        f.marks = (!self.opt.trace && !self.c.modules[module].is_std).then(Vec::new);
        stmts::range_facts(&mut f.locals, &body.params, &body.stmts);
        f.card = self.lends(&body.stmts);
        let (saved, count) = (std::mem::replace(&mut self.f, f), std::mem::take(&mut self.n));
        self.find_ranges(&body);
        (self.f.unsigned, self.f.plain) = if self.sites.on { self.unsigned_locals(&body) } else { Default::default() };
        self.find_generators(&body);
        self.find_returned(&body.stmts);
        self.find_rooms();
        // the signature needs the parameter list
        self.c.insts[i as usize].body = Body { locals: body.locals.clone(), params: body.params.clone(), stmts: vec![] };
        let sig = self.signature(i, &format!("fn{i}{}", sums.suffix()));
        if sums != tails::Sums::No {
            writeln!(self.protos, "static {}{sig};", if sums == tails::Sums::All { "CY_COLD " } else { "" }).unwrap();
        }
        let mut code = String::new();
        self.f.whole = Some(&body.stmts[..]);
        // what the lists that only this function knows have in the region goes with it, before they end themselves
        let drops = if self.f.own.is_empty() || !self.regions.contains_key(&(self.f.inst, body.stmts.as_ptr() as usize)) { String::new() } else { self.drop_own(&body.stmts) };
        let region = if is_gen || body.stmts.is_empty() { None } else { self.region(&mut code, body.stmts.as_ptr() as usize, &drops) };
        if region.is_some() {
            self.f.cleanups.push(Cleanup { handler: None, finally: None, region: region.clone() });
        }
        self.block(&mut code, &body.stmts);
        if let Some(leave) = region {
            self.f.cleanups.pop();
            code.push_str(&leave);
        }
        let mut o = String::new();
        if is_gen {
            self.generator(&mut o, i, &sig, &body, code);
        } else {
            // units.rs looks for `static inline ` in front
            let (inline, sig) = sig.strip_prefix("inline ").map_or(("", &sig[..]), |s| ("inline ", s));
            writeln!(o, "static {inline}{}{sig} {{ // {}", tries(&code), name.replace('\n', " ")).unwrap();
            if self.opt.trace {
                writeln!(o, "  BG_FRAME({});", c_str(&name)).unwrap();
            }
            if matches!(sums, tails::Sums::Loop(_)) {
                o.push_str(&self.sum_head());
            }
            if let (Some(it), true) = (item, self.uses_env(&body)) {
                let (en, _) = self.env_type(it);
                writeln!(o, "  {en}* env = env_; (void)env;").unwrap();
            }
            for l in 0..body.locals.len() as LocalId {
                let is_param = body.params.contains(&l);
                self.declare_local(&mut o, l, is_param);
            }
            let own: Vec<u32> = {
                let mut v: Vec<u32> = self.f.own_globals.iter().copied().collect();
                v.sort();
                v
            };
            for g in own {
                let t = self.c.globals[g as usize].ty;
                if self.c.t.open_var(t).is_some() || matches!(self.k(t), TyK::Unit | TyK::Never) {
                    continue;
                }
                if let Some(room) = self.f.own.get(&(true, g)).copied() {
                    self.declare_own(&mut o, (true, g), t, room);
                    continue;
                }
                let ct = self.cty(t);
                writeln!(o, "  {ct} g{g} = {};", self.zero(t)).unwrap();
                let flag = self.c.globals[g as usize].needs_flag;
                if flag {
                    writeln!(o, "  bool set_g{g} = false;").unwrap();
                }
                if stmts::has_try(&body.stmts) || self.owns(t) {
                    writeln!(o, "  CY_ESC(g{g});{}", if flag { format!(" CY_ESC(set_g{g});") } else { String::new() }).unwrap();
                }
            }
            o.push_str(&self.f.memory);
            if self.f.card {
                o.push_str("  CygLists card_ = { 0 }; CY_ESC(card_);\n");
            }
            o.push_str(&code);
            o.push_str("}\n");
        }
        if !matches!(sums, tails::Sums::Loop(_)) {
            self.assert_homes(i);
            self.forget_homes(i);
        }
        self.funcs.push_str(&o);
        if let Some(m) = self.f.marks.take() {
            self.marks.insert(format!("fn{i}{}", if is_gen { "_next" } else { sums.suffix() }), (name.replace("$raw", ""), m));
        }
        (self.f, self.n) = (saved, count);
        self.func_table.push((i, name, sp));
        // Loops that call it look into it, see ahead.rs. And several tables know expressions and statements by their address: no other may get one again.
        self.c.insts[i as usize].body.stmts = body.stmts;
    }

    fn uses_env(&self, _b: &Body) -> bool {
        true
    }

    pub fn zero(&self, t: Ty) -> &'static str {
        match self.c.t.k(t) {
            TyK::Int(_) | TyK::Bool | TyK::F64 | TyK::F32 => "0",
            _ if self.is_ptr(t) || self.plain_enum(t) => "0",
            _ => "{0}",
        }
    }

    pub fn declare_local(&mut self, o: &mut String, l: LocalId, is_param: bool) {
        let x = self.f.locals[l as usize].clone();
        if matches!(x.store, Store::Env(_) | Store::EnvCell(_)) || matches!(self.k(x.ty), TyK::Unit | TyK::Never) {
            return;
        }
        let ct = self.cty(x.ty);
        self.declare_pieces(o, l);
        if let Some(room) = self.f.own.get(&(false, l)).copied() {
            self.declare_own(o, (false, l), x.ty, room);
        } else if x.store == Store::Cell {
            let (bn, tid) = self.boxed(x.ty);
            writeln!(o, "  {bn}* v{l} = cy_alloc(sizeof({bn}), {tid});").unwrap();
            if is_param {
                writeln!(o, "  v{l}->v = p{l};{}", if x.flag { format!(" v{l}->h.flags = 1;") } else { String::new() }).unwrap();
            }
        } else if is_param {
            if l == 0 && self.f.self_ptr || self.by_ref.contains(&(self.f.inst, l)) {
                writeln!(o, "  {ct}* v{l} = p{l};").unwrap();
            } else if self.is_text(x.ty) {
                // word by word: a copy of the whole is one vector for GCC, for which it stores the two registers and reads them back together. The
                // processor cannot do that without waiting until both are in the cache, which takes longer than most of these functions.
                writeln!(o, "  {ct} v{l} = {{p{l}.a, p{l}.b}};").unwrap();
            } else {
                writeln!(o, "  {ct} v{l} = p{l};").unwrap();
            }
        } else {
            writeln!(o, "  {ct} v{l} = {};", self.zero(x.ty)).unwrap();
        }
        if self.f.esc.contains(&l) && !self.f.own.contains_key(&(false, l)) {
            writeln!(o, "  CY_ESC(v{l});").unwrap();
        }
        if x.flag && x.store == Store::Plain {
            writeln!(o, "  bool set_v{l} = {is_param};{}", if self.f.esc.contains(&l) { format!(" CY_ESC(set_v{l});") } else { String::new() }).unwrap();
        }
    }
    /// Where it is noted whether this variable has a value: next to it, or, when it is shared with nested functions, in the header of its cell, which has a word to spare.
    pub fn set_flag(&mut self, l: LocalId) -> String {
        let g = if self.f.gen { "g->" } else { "" };
        match self.f.locals[l as usize].store {
            Store::Cell => format!("{g}v{l}->h.flags"),
            Store::EnvCell(i) => format!("{}->c{i}->h.flags", self.env_ref()),
            _ => format!("{g}set_v{l}"),
        }
    }
    /// `set_v3 = true; ` for a variable whose reads may have to know whether it was assigned.
    pub fn mark(&mut self, l: LocalId) -> String {
        if self.f.locals[l as usize].flag { format!("{} = true; ", self.set_flag(l)) } else { String::new() }
    }

    /// C lvalue of a local variable.
    pub fn var(&mut self, l: LocalId) -> String {
        if let Some(n) = self.f.names.get(&l) {
            return n.clone();
        }
        let g = if self.f.gen { "g->" } else { "" };
        match self.f.locals[l as usize].store {
            Store::Plain if l == 0 && self.f.self_ptr => "(*v0)".into(),
            Store::Plain if self.by_ref.contains(&(self.f.inst, l)) => format!("(*v{l})"),
            Store::Plain => self.narrow_var(l).unwrap_or_else(|| format!("{g}v{l}")),
            Store::Cell => format!("{g}v{l}->v"),
            Store::Env(i) => format!("{}->c{i}", self.env_ref()),
            Store::EnvCell(i) => format!("{}->c{i}->v", self.env_ref()),
        }
    }
    pub fn env_ref(&mut self) -> String {
        if self.f.gen {
            let (n, _) = self.env_type(self.f.env.unwrap());
            format!("(({n}*)g->env)")
        } else {
            "env".into()
        }
    }

    /// A hidden C variable that lives across statements (in the frame for generators).
    pub fn hidden(&mut self, o: &mut String, ct: &str, ty: Option<Ty>, init: &str) -> String {
        let n = format!("h{}", self.id());
        if self.f.gen {
            self.f.frame.push((ct.to_string(), n.clone(), ty));
            writeln!(o, "g->{n} = {init};").unwrap();
            format!("g->{n}")
        } else {
            writeln!(o, "{ct} {n} = {init};").unwrap();
            n
        }
    }

    fn generator(&mut self, o: &mut String, i: InstId, sig: &str, body: &Body, mut code: String) {
        let ret = self.c.insts[i as usize].ret;
        let TyK::Iter(yt) = self.k(ret) else { unreachable!() };
        let (yc, n) = (self.cty(yt), format!("G{i}"));
        let it = self.cty(ret);
        let mut b = format!("CyObj h; bool (*next)(void*, {yc}*); CyExc* thrown; i32 state, end : 31; u32 plain : 1; void* env; ");
        let mut p = vec![".env".to_string()];
        for l in 0..body.locals.len() {
            let x = self.f.locals[l].clone();
            if matches!(x.store, Store::Env(_) | Store::EnvCell(_)) || matches!(self.k(x.ty), TyK::Unit | TyK::Never) {
                continue;
            }
            if x.store == Store::Cell {
                let (bn, _) = self.boxed(x.ty);
                write!(b, "{bn}* v{l}; ").unwrap();
                p.push(format!(".v{l}"));
            } else {
                let ct = self.cty(x.ty);
                write!(b, "{ct} v{l}; ").unwrap();
                p.extend(self.ptr_paths(x.ty, &format!(".v{l}")));
            }
            if x.flag && x.store == Store::Plain {
                write!(b, "bool set_v{l}; ").unwrap();
            }
        }
        for (ct, name, ty) in std::mem::take(&mut self.f.frame) {
            write!(b, "{ct} {name}; ").unwrap();
            if let Some(t) = ty {
                p.extend(self.ptr_paths(t, &format!(".{name}")));
            }
        }
        writeln!(self.defs, "typedef struct {n} {{ {b}}} {n};").unwrap();
        let p = self.offs(&n, p);
        let tid = self.row("generator", "CY_RECORD", &format!("sizeof({n})"), p, Tid(0));
        // What a generator of the library prepares, up to __begin(), runs when it is made (fn_begin), or in front of its first element when a loop asks for that at once.
        let first = match begins(&body.stmts) {
            Begins::No => None,
            Begins::Inside => Some((format!("{yc} none_; fn{i}_next(g, &none_);"), 0)),
            Begins::Outside => {
                let (first, rest) = code.split_once(stmts::BEGIN).expect("the end of the beginning");
                let (pause, rest) = rest.split_once('\n').expect("the line of the pause");
                let label = pause.strip_prefix("g->state = ").and_then(|x| x.strip_suffix("; return true;")).and_then(|n| n.parse::<u32>().ok()).expect("its label");
                let r = (first.to_string() + if first.contains("goto YE") { "if (0) { YE: g->state = g->end; return; }" } else { "" }, label);
                code = format!("{first}{rest}"); // `rest` begins with the label
                Some(r)
            }
        };
        // a function with a table of its labels could not be inlined
        let labels: String = (1..=self.f.yields).map(|k| format!("case {k}: goto Y{k}; ")).collect();
        let (params, args) = {
            let (head, close) = (format!("fn{i}("), sig.rfind(')').expect("parameters"));
            let open = sig.find(&head).expect("name of the function") + head.len();
            let v: Vec<&str> = sig[open..close].split(", ").filter(|p| *p != "void").collect();
            let names: Vec<&str> = v.iter().map(|p| p.rsplit([' ', '*']).next().unwrap()).collect();
            (v.iter().map(|p| format!(", {p}")).collect::<String>(), names.iter().map(|p| format!(", {p}")).collect::<String>())
        };
        let at = format!("static inline {it} fn{i}_at({n}* g{params})");
        writeln!(self.protos, "static inline bool fn{i}_next(void* g_, {yc}* out);\n{at};").unwrap();
        let counted = self.c.stops.contains(&i);
        let run = if counted { "run" } else { "next" };
        writeln!(o, "static inline {}bool fn{i}_{run}(void* g_, {yc}* out) {{\n  {n}* g = g_;\n  i32 at_ = g->state; g->state = {};\n  {}{}switch (at_) {{ case 0: break; {labels}default: goto YE; }}", tries(&code), self.f.yields + 1, if self.c.throws_into { "if (CY_UNLIKELY(g->thrown != 0) && (at_ == 0 || at_ == g->end)) bg_iter_raise(&g->thrown);\n  " } else { "" }, if self.opt.trace { format!("BG_FRAME({}); ", c_str(&self.f.name)) } else { String::new() }).unwrap();
        o.push_str(&code);
        writeln!(o, "  YE: g->state = {}; return false;\n}}", self.f.yields + 1).unwrap();
        if counted {
            writeln!(o, "static inline bool fn{i}_next(void* g_, {yc}* out) {{ cy_th.gens++; const bool r_ = fn{i}_run(g_, out); cy_th.gens--; return r_; }}").unwrap();
        }
        writeln!(o, "{at} {{ // the new generator, in memory that is zero\n  (({it})g)->next = fn{i}_next; g->end = {};{}", self.f.yields + 1, if self.f.begin > 0 { format!(" g->state = {};", self.f.begin) } else { String::new() }).unwrap();
        if self.c.throws_into && self.is_plain(i) {
            writeln!(o, "  g->plain = 1;").unwrap();
        }
        if self.f.env.is_some() {
            writeln!(o, "  g->env = env_;").unwrap();
        }
        for (l, x) in self.f.locals.clone().iter().enumerate() {
            let is_param = body.params.contains(&(l as u32));
            if x.store == Store::Cell {
                let (bn, bt) = self.boxed(x.ty);
                writeln!(o, "  g->v{l} = cy_alloc(sizeof({bn}), {bt});").unwrap();
                if is_param {
                    writeln!(o, "  g->v{l}->v = p{l};").unwrap();
                }
            } else if is_param {
                let star = if l == 0 && self.self_by_ptr(i) { "*" } else { "" };
                writeln!(o, "  g->v{l} = {star}p{l};").unwrap();
            }
        }
        writeln!(o, "  return ({it})g;\n}}").unwrap();
        let Some((first, label)) = first else {
            writeln!(o, "static {sig} {{ return fn{i}_at(cy_alloc(sizeof({n}), {tid}){args}); }}").unwrap();
            return;
        };
        writeln!(self.protos, "static void fn{i}_begin({n}* g);").unwrap();
        writeln!(o, "static {}void fn{i}_begin({n}* g) {{\n{first}{}}}", tries(&first), if label > 0 { format!("  g->state = {label};\n") } else { String::new() }).unwrap();
        writeln!(o, "static {sig} {{ {n}* const g_ = cy_alloc(sizeof({n}), {tid}); {it} const r_ = fn{i}_at(g_{args}); fn{i}_begin(g_); return r_; }}").unwrap();
    }

    /// The value `x` of type `from` as a value of the wider type `to`.
    fn adapt(&mut self, from: Ty, to: Ty, x: &str) -> String {
        if self.c.t.sh(from) == self.c.t.sh(to) {
            return x.to_string();
        }
        match (self.k(from), self.k(to)) {
            (TyK::Opt(a), TyK::Opt(b)) if !self.is_ptr(from) || !self.is_ptr(to) => {
                let (t, cf, none) = (self.tmp(), self.cty(from), self.none(to));
                let (test, v) = (self.there(from, &t), self.inner(from, &t));
                let y = self.adapt(a, b, &v);
                let y = self.some(to, &y);
                format!("({{ {cf} {t} = {x}; {test} ? {y} : {none}; }})")
            }
            (_, TyK::Opt(b)) if !matches!(self.k(from), TyK::Opt(_)) => {
                let y = self.adapt(from, b, x);
                self.some(to, &y)
            }
            _ => format!("(({}){x})", self.cty(to)),
        }
    }

    /// Function that picks the implementation of a virtual method by the object's type id.
    pub fn virt(&mut self, v: u32) -> String {
        if let Some(n) = self.virts_done.get(&v) {
            return n.clone();
        }
        let n = format!("virt{v}");
        self.virts_done.insert(v, n.clone());
        let sig = self.virt_sig(v);
        writeln!(self.protos, "static {sig};").unwrap();
        self.virt_queue.push(v);
        n
    }
    fn virt_sig(&mut self, v: u32) -> String {
        let (recv, ps, ret) = {
            let x = &self.c.virts[v as usize];
            (x.recv, x.params.clone(), x.ret)
        };
        let mut a = vec![format!("{} o", self.cty(recv))];
        for (i, p) in ps.iter().enumerate() {
            a.push(format!("{} a{i}", self.cty(*p)));
        }
        format!("{} virt{v}({})", self.ret_type(ret), a.join(", "))
    }
    fn dispatcher(&mut self, v: u32) {
        let sig = self.virt_sig(v);
        let (impls, ret, n) = {
            let x = &self.c.virts[v as usize];
            (x.impls.clone(), x.ret, x.params.len())
        };
        // objects without a header: there is one class only
        let recv = self.c.virts[v as usize].recv;
        let bare = self.bare_class(recv);
        let mut o = format!("static {sig} {{\n  switch ({}) {{\n", if bare { "0" } else { "((CyObj*)o)->tid" });
        let args: String = (0..n).map(|i| format!(", a{i}")).collect();
        let unit = matches!(self.k(ret), TyK::Unit | TyK::Never);
        let rc = self.cty(ret);
        let mut seen = HashSet::new();
        for (t, i) in impls {
            if bare && self.c.t.resolve(t) != self.c.t.resolve(recv) {
                continue;
            }
            let tid = self.tid(t);
            if !seen.insert(tid) {
                continue; // Queue[(int, str)] was met twice, once before the 1 in (1, "a") was known to be an int
            }
            let tid = if bare { "0".to_string() } else { tid.to_string() };
            let owner = self.c.insts[i as usize].self_ty.unwrap();
            let oc = self.cty(owner);
            let f = self.func(i);
            let ir = self.c.insts[i as usize].ret;
            let never = self.k(ir) == TyK::Never || self.c.insts[i as usize].raises;
            if unit || never {
                writeln!(o, "    case {tid}: {f}(({oc})o{args}); {}", if never { "__builtin_unreachable();" } else { "return;" }).unwrap();
            } else if self.k(ir) == TyK::Unit {
                let none = self.none(ret);
                writeln!(o, "    case {tid}: {f}(({oc})o{args}); return {};", self.to_ret(ret, &none)).unwrap();
            } else {
                let x = self.from_ret(ir, format!("{f}(({oc})o{args})"));
                let x = self.adapt(ir, ret, &x);
                writeln!(o, "    case {tid}: return {};", self.to_ret(ret, &x)).unwrap();
            }
        }
        let _ = rc;
        o.push_str("  }\n  __builtin_unreachable();\n}\n");
        self.funcs.push_str(&o);
    }
}

/// The attribute of a C function whose code sets up handlers (see BG_TRIES in gen.h)
#[derive(PartialEq)]
pub enum Begins { No, Outside, Inside }
/// Has a generator with this body a __begin(), and is that a statement of its own or inside of another one?
pub fn begins(body: &[TS]) -> Begins {
    let begin = |s: &TS| matches!(&s.k, SX::Yield(TE { k: TX::Op("generator.begin", _), .. }));
    let any = std::cell::Cell::new(0);
    stmts::deep(body, &mut |_| {}, &mut |s| any.set(any.get() + begin(s) as u32));
    if any.get() == 0 { Begins::No } else if any.get() == 1 && body.iter().any(begin) { Begins::Outside } else { Begins::Inside }
}
fn tries(code: &str) -> &'static str {
    if code.contains("CY_TRY(") { "BG_TRIES " } else { "" }
}

/// C string literal for arbitrary bytes.
pub fn c_str(s: &str) -> String {
    let mut o = String::with_capacity(s.len() + 2);
    o.push('"');
    for b in s.bytes() {
        match b {
            b'"' => o.push_str("\\\""),
            b'\\' => o.push_str("\\\\"),
            b'\n' => o.push_str("\\n"),
            b'?' => o.push_str("\\?"),
            32..=126 => o.push(b as char),
            _ => write!(o, "\\{b:03o}").unwrap(),
        }
    }
    o.push('"');
    o
}
