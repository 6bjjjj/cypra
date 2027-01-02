//! Whole-program type inference and checking. Every function is checked once per combination of argument types.
pub mod attrs;
mod builtins;
mod calls;
mod classes;
mod closing;
pub mod early;
mod exprs;
mod fuse_card;
mod finish;
mod guesses;
mod format;
pub mod keywords;
mod late;
mod literal;
mod maybe;
mod products;
mod python;
pub mod special;
mod spread;
pub mod constants;
mod copies;
mod stmts;
pub mod stops;
pub mod syntax;
mod typed;
mod fuse;
pub mod widen;
pub use exprs::closest;

use crate::ast::*;
use crate::diag::*;
use crate::tast::*;
use crate::types::*;
use std::collections::{BTreeSet, HashMap, HashSet};
use std::rc::Rc;

pub type ModId = usize;
use crate::types::EMPTY_ARGUMENT;

#[derive(Clone)]
pub enum Sym {
    Func(Rc<FuncDef>),
    Class(u32),
    Alias(u32),
    Module(ModId),
    Import(ModId, String),
    Global(u32),
}

pub struct Module {
    pub name: String,
    pub file: u32,
    pub stmts: Rc<Vec<Stmt>>,
    pub names: HashMap<String, Sym>,
    pub is_std: bool,
    /// Names of Python objects this module imports.
    pub py_names: HashSet<String>,
    /// Names assigned at the top level.
    pub bound: HashSet<String>,
    /// Variables of the module that one of its functions deletes: whoever reads them asks whether they are there
    pub gone: HashSet<String>,
}

pub struct Global {
    pub name: String,
    pub module: ModId,
    pub ty: Ty,
    pub span: Span,
    /// Definitely assigned at the current point of its module's top-level code.
    pub ready: bool,
    pub used_in_fn: bool,
    pub writes: u32,
    /// Some read has to verify that the global was assigned.
    pub needs_flag: bool,
    /// Its type is written in the program.
    pub fixed: bool,
    /// Number of variables of this name before it in the module.
    pub nth: u32,
}

pub struct ClassEntry {
    pub def: Rc<ClassDef>,
    pub module: ModId,
}

#[derive(Clone)]
pub struct FieldInfo {
    pub name: String,
    pub ty: Ty,
    pub default: Option<Expr>,
    pub module: ModId,
    /// May be read before `__init__` stored it: loads are checked.
    pub late: bool,
    pub span: Span,
    pub declared: bool,
    /// Its type is written in the program.
    pub fixed: bool,
    pub opts: FieldOpts,
}

pub struct ClassInst {
    pub ty: Ty,
    pub def: u32,
    pub parent: Option<Ty>,
    pub traits: Vec<Ty>,
    pub fields: Vec<FieldInfo>,
    pub variants: Vec<(String, Vec<(String, Ty)>)>,
    pub init_checked: bool,
    /// `__init__` lets other code see the object before subclasses have set their fields.
    pub init_escapes: bool,
    /// Known to all virtual calls (false while type arguments are still open).
    pub linked: bool,
}

#[derive(Clone)]
pub struct Capture {
    pub name: String,
    pub ty: Ty,
    pub cell: bool,
    /// The literal that this variable stands for in this version of the function.
    pub known: Option<TX>,
    /// The parameter of the enclosing function that it is.
    pub param: Option<widen::Spot>,
    /// It may have no value when the function runs: the cell knows.
    pub unsure: bool,
}
impl Capture {
    pub fn new(name: String, ty: Ty, cell: bool) -> Capture {
        Capture { name, ty, cell, known: None, param: None, unsure: false }
    }
}

pub struct Item {
    pub def: Rc<FuncDef>,
    pub module: ModId,
    pub captures: Vec<Capture>,
    pub tparams: HashMap<String, Ty>,
    /// `obj.method` used as a value: the receiver is captured.
    pub bound: Option<Ty>,
    pub top_level: bool,
    /// A class (`$class3`) or builtin used as a value: calling it is calling this name.
    pub callee: Option<String>,
}

pub struct Inst {
    pub def: Rc<FuncDef>,
    pub module: ModId,
    pub self_ty: Option<Ty>,
    pub item: Option<u32>,
    pub tparams: HashMap<String, Ty>,
    /// Without self/env.
    pub params: Vec<Ty>,
    pub ret: Ty,
    pub done: bool,
    pub body: Body,
    pub is_gen: bool,
    pub name: String,
    /// The return type was used by a recursive call before it was final.
    pub ret_used: bool,
    /// The call for which it was made, and the instance that contains the call.
    pub from: Option<(Span, Option<InstId>)>,
    /// It always raises.
    pub raises: bool,
    /// Parameters whose value is a literal in this version.
    pub known: Vec<Option<TX>>,
    /// Questions about types that were not known yet, see early.rs
    pub asked: Vec<early::Asked>,
    /// Such a question was answered for a type that no value has: other instances of the function must not use this body.
    pub blind: bool,
    /// Its types as they were known when it was made, `list[?]`: blind instances share their body with those that knew as little.
    pub seen_as: String,
}

pub struct Virt {
    pub recv: Ty,
    pub method: String,
    pub params: Vec<Ty>,
    /// Which parameters of the method the calls pass; every version uses its own defaults for the other ones.
    pub given: Vec<usize>,
    pub ret: Ty,
    pub impls: Vec<(Ty, InstId)>,
    pub span: Span,
}

#[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Debug)]
pub enum Var {
    L(LocalId),
    G(u32),
    /// Field of `self` during `__init__`.
    F(u32),
}

#[derive(Clone, Default)]
pub struct Flow {
    pub dead: bool,
    pub assigned: BTreeSet<Var>,
    pub narrow: HashMap<String, Ty>,
    /// Assigned unless the flag (a local variable) is true.
    pub maybe: HashMap<Var, String>,
}
impl Flow {
    pub fn merge(a: Flow, b: Flow) -> Flow {
        if a.dead {
            return b;
        }
        if b.dead {
            return a;
        }
        Flow {
            dead: false,
            assigned: a.assigned.intersection(&b.assigned).copied().collect(),
            maybe: a.maybe.iter().filter(|(k, v)| b.maybe.get(k) == Some(v) && !a.assigned.contains(k) && !b.assigned.contains(k)).map(|(k, v)| (*k, v.clone())).collect(),
            narrow: a.narrow.into_iter().filter(|(k, v)| b.narrow.get(k) == Some(v)).collect(),
        }
    }
}

pub type Facts = Vec<(String, Ty)>;

pub struct LoopCx {
    pub breaks: Vec<Flow>,
    pub conts: Vec<Flow>,
    pub par: bool,
    /// The block of the loop's body.
    pub path: Vec<(u32, u32)>,
}

pub struct ParCx {
    pub base: LocalId,
    pub captures: BTreeSet<LocalId>,
    pub reductions: Vec<(LocalId, BinOp)>,
    /// A loop for the graphics card
    pub card: bool,
}

/// State of one function body being checked.
pub struct Fx {
    pub inst: InstId,
    pub module: ModId,
    pub self_ty: Option<Ty>,
    pub tparams: HashMap<String, Ty>,
    pub locals: Vec<Local>,
    pub names: HashMap<String, LocalId>,
    /// Where each local was declared, see `path`.
    pub decl_path: HashMap<LocalId, Vec<(u32, u32)>>,
    /// The nested blocks around the current statement as (statement number, which of its blocks).
    pub path: Vec<(u32, u32)>,
    /// Statements being checked: their number and how many of their blocks were entered.
    pub open: Vec<(u32, u32)>,
    pub next_stmt: u32,
    pub flow: Flow,
    pub loops: Vec<LoopCx>,
    pub is_module: bool,
    pub globals: HashSet<String>,
    pub cells: HashSet<String>,
    /// Those of them that a loop both assigns and captures.
    pub looped: HashSet<String>,
    /// Names that some loop assigns.
    pub loop_names: HashSet<String>,
    /// Cells that a closure has captured so far.
    pub captured: HashSet<LocalId>,
    /// Variables of the function around it that may have no value, see Capture
    pub unsure: HashSet<LocalId>,
    /// Names that a nested function assigns, and those that this function deletes somewhere
    pub rebound: HashSet<String>,
    pub deletes: HashSet<String>,
    /// Variables of the program that an expression has made, with := or by reading them in an earlier round
    pub stays: HashSet<LocalId>,
    /// Names of structs changed in place while a closure captures them.
    pub touched: HashSet<String>,
    /// Names assigned somewhere in this function.
    pub bound: HashSet<String>,
    /// The rest of the block is dead because of a test decided at compile time.
    pub static_dead: bool,
    /// Trial run that skips over unknown types in order to learn the types of variables.
    pub learn: bool,
    /// Locals whose type had an unknown part when they were declared.
    pub open_decl: HashSet<LocalId>,
    pub open_globals: HashSet<u32>,
    /// Names that stand for variables of different types on different paths.
    pub split: HashSet<String>,
    /// The next assignment starts a new variable.
    pub force_new: bool,
    /// The names of the exception and of the flag of a `with` whose object may swallow exceptions.
    pub py_guard: Option<(String, String)>,
    /// Nested functions that use a name which gets its value further down, with the block they are in: they are made when it has one.
    pub later: Vec<(Rc<FuncDef>, Vec<(u32, u32)>)>,
    /// Loops over values of different types around the current statement.
    pub uneven: u32,
    /// Variables that are a literal in this version of the function.
    pub known: HashMap<LocalId, TX>,
    /// Un-annotated parameters that received their default None in this instance.
    pub none_params: HashSet<LocalId>,
    pub deleted: HashMap<Var, Span>,
    /// Variables whose name an `except E as e` has taken, or that a `del` in a `try` may have deleted: whether they have a value is checked at run time
    pub ended: HashSet<Var>,
    /// Names that some `:=` of this function sets
    pub walrus: HashSet<String>,
    /// Variables that a loop assigns: when they are read where they may be missing (after a loop that did not run), that is checked at run time.
    pub in_loops: HashSet<Var>,
    /// Type to use for the n-th declaration of a name, learnt from an earlier failed attempt.
    pub overrides: HashMap<(String, u32), Ty>,
    pub decl_count: HashMap<String, u32>,
    pub decl_of: HashMap<LocalId, (String, u32)>,
    /// Variables of a loop on the graphics card that started as a plain number such as 0.0, and the variable that the number came through (see widen.rs, narrow)
    pub weak: HashMap<LocalId, Option<LocalId>>,
    /// This parallel loop is known to be a product of matrices: the check of the loop itself goes on (products.rs)
    pub product: bool,
    pub restart: bool,
    pub ret: Ty,
    pub yields: Option<Ty>,
    pub par: Option<ParCx>,
    /// Number of return statements.
    pub returns: u32,
    /// One of them returns the result of a call that has none
    pub nothing: bool,
    pub try_depth: u32,
    pub in_finally: bool,
    pub in_except: bool,
    /// Set while checking `__init__`: the class whose fields are being initialised.
    pub init_of: Option<Ty>,
    pub self_escaped: bool,
    pub annotated: HashSet<LocalId>,
    pub annotated_globals: HashSet<u32>,
    /// Block and declaration number of globals created by this module initialiser.
    pub global_decl: HashMap<u32, (Vec<(u32, u32)>, u32)>,
}

/// A function used as a value before the types of its parameters are known.
pub struct Deferred {
    pub item: u32,
    pub ty: Ty,
    pub sp: Span,
    pub inst: Option<InstId>,
}

pub struct ExternFn {
    pub def: Rc<FuncDef>,
    pub params: Vec<Ty>,
    pub ret: Ty,
}

pub struct Checker {
    pub t: Types,
    pub modules: Vec<Module>,
    pub order: Vec<ModId>,
    pub prelude: ModId,
    pub aliases: Vec<(ModId, String, Vec<String>, TypeExpr)>,
    pub globals: Vec<Global>,
    pub classes: Vec<ClassEntry>,
    pub class_insts: Vec<ClassInst>,
    /// Methods of structs that are being asked whether they give back a part of the struct (copies.rs)
    handing: Vec<(Ty, String)>,
    pub class_map: HashMap<Ty, usize>,
    pub items: Vec<Item>,
    pub item_map: HashMap<usize, u32>,
    pub insts: Vec<Inst>,
    pub inst_map: HashMap<InstKey, InstId>,
    /// Questions about types that were not known yet, outside of functions: see early.rs
    pub asked: Vec<early::Asked>,
    /// See guesses.rs: values that do not agree with a guess; what this check has learnt from them; what did not help
    pub hits: Vec<(u32, Ty)>,
    pub trial: Vec<widen::Spot>,
    pub banned: HashSet<widen::Spot>,
    /// Types from an earlier check that were guesses; what a stored value has corrected once
    pub loose: HashSet<widen::Spot>,
    pub tried: HashSet<widen::Spot>,
    pub loosely: bool,
    pub virts: Vec<Virt>,
    /// Virtual calls whose receiver had an open type when the class was offered to them, see `offer_again`
    pub undecided: Vec<(u32, Ty)>,
    pub virt_map: HashMap<(Ty, String, Vec<Ty>, Vec<usize>), u32>,
    pub externs: Vec<ExternFn>,
    pub extern_map: HashMap<usize, u32>,
    /// Module initialisers in execution order.
    pub inits: Vec<InstId>,
    pub tests: Vec<(String, InstId)>,
    pub pending_tests: Vec<(String, Rc<FuncDef>, ModId)>,
    /// (kind, type, where): types that need generated repr/eq/hash/less-than support.
    pub needs: Vec<(Need, Ty, Span, Option<InstId>)>,
    /// The instances whose bodies are being checked, the innermost last.
    pub checking: Vec<InstId>,
    pub need_done: HashMap<(Need, Ty), ()>,
    /// User methods used by generated support code, by (class, dunder).
    pub dunders: HashMap<(Ty, &'static str), InstId>,
    /// Structs of which some place in the program changes a part, found by values.rs
    pub changed_structs: HashSet<u32>,
    /// Structs that the programmer wrote as classes, see values.rs: nobody may notice that they are copied
    pub was_class: HashSet<u32>,
    /// For `--explain`: what the compiler made of the program, with the place that it is about
    pub remarks: Vec<(Span, String)>,
    /// Tests for None that the compiler added (see maybe.rs): is it an AttributeError, and its text
    pub nones: HashMap<Span, (bool, String)>,
    pub explains: bool,
    pub uses_threads: bool,
    /// The program uses Python objects.
    pub uses_python: bool,
    /// The last `and` or `or` gives a bool, or None, where Python gives the left side itself (see logic_text).
    pub lossy: bool,
    /// Versions of functions with *args and **kwargs; the original definition is kept so that its address stays unique.
    pub spreads: HashMap<spread::SpreadKey, (Rc<FuncDef>, Rc<FuncDef>)>,
    /// Names of attributes that some __init__ stores before it calls the one of its parent, see stored_early
    pub born: HashSet<String>,
    /// Versions of functions with `Literal` parameters, by definition and values.
    pub literals: HashMap<(usize, String), (Rc<FuncDef>, Rc<FuncDef>)>,
    pub counter: u32,
    pub depth: u32,
    pub default_depth: u32,
    /// Fields read before they are set whose type was unknown then: (type, name, where).
    pub deferred: Vec<Deferred>,
    /// Methods that change the place which they would return, by their owner and what happens: see copies.rs
    pub into: HashMap<(Ty, String), classes::Method>,
    /// The function around a function that is written in another one
    pub nested: HashMap<Span, String>,
    /// Generators that StopIteration may reach, see stops.rs
    pub stops: HashSet<InstId>,
    /// Names of properties that have a setter.
    pub setters: HashSet<String>,
    /// Names of all properties
    pub properties: Option<Rc<HashSet<String>>>,
    pub testing: bool,
    /// Inside the index of a Python object.
    pub py_slices: bool,
    /// The type inside of a literal None that recursive calls pass on.
    pub none_var: Option<Ty>,
    /// Types of un-annotated __init__ parameters, by class type: found out by the first construction.
    pub init_types: HashMap<(Ty, usize), Vec<Ty>>,
    /// Subclasses mentioned by default values, to be completed later.
    pub late_classes: Vec<Ty>,
    /// Parallel loops at module level: loop, private copy, global variable.
    pub par_globals: Vec<(Span, LocalId, u32)>,
    /// Is there a file math.h beside one of the modules of the program? Asked for once, see `of_math`.
    pub own_math: std::cell::OnceCell<bool>,
    /// Inside a module-level assignment.
    pub postpone: bool,
    /// Specialisations of each function that are being checked right now.
    pub nesting: HashMap<usize, u32>,
    /// How often a function was checked a second time to learn the types of its variables, and nothing was learnt. Functions that hand an unknown
    /// value on do that at every level, so each level would double the work: after some attempts in vain a function gets no more.
    pub vain: HashMap<usize, u32>,
    pub late_checks: Vec<(Ty, String, Span)>,
    pub spawned: Vec<(InstId, Span)>,
    /// Element types of channels.
    pub channels: Vec<(Ty, Span)>,
    pub par_calls: Vec<(InstId, Span)>,
    /// Types of variables without annotations that earlier checks of this program found, and those that this one found: see widen.rs.
    pub hints: HashMap<widen::Spot, widen::Kept>,
    /// Annotations of parameters that were taken away because one call contradicts them, by module, line and column
    pub untrue: HashMap<(ModId, u32, u32), TypeExpr>,
    pub news: HashMap<widen::Spot, widen::Kept>,
    /// The same for local variables of the function being checked.
    pub retyped: Vec<((String, u32), Ty)>,
    /// Methods without some of their parameters, which get their default values in the body.
    pub trimmed: HashMap<(usize, Vec<usize>), (Rc<FuncDef>, Rc<FuncDef>)>,
    /// Classes that no code seems to create and whose versions of a method are empty: such a method only announces those of the subclasses.
    pub empty_versions: HashSet<u32>,
    pub created: HashSet<u32>,
    /// Attributes stored with their class, and the global variables that hold them: see attrs.rs.
    pub class_var_set: Option<Rc<HashSet<(u32, String)>>>,
    pub class_globals: HashMap<(u32, String), u32>,
    /// Some generator may be resumed with an exception, and this may be another one than the GeneratorExit that ends it.
    pub throws_into: bool,
    pub throws_any: bool,
    /// The next generator expression stands for map(), zip() or the like.
    pub iterator: bool,
    /// Names that functions assign in their body.
    pub rebound: HashMap<usize, (Rc<FuncDef>, HashSet<String>)>,
    /// For the next call of `instantiate`: see `Inst::known`.
    pub literal_args: Vec<Option<TX>>,
    /// The classes that name a class as a base, by class, and the hidden methods written so far: see special.rs
    pub kids_of: std::cell::RefCell<Option<Rc<Vec<Vec<u32>>>>>,
    pub lines: HashMap<String, Rc<FuncDef>>,
    /// Objects that were known to be of a class when the program looked, but may be of another one now: the attribute that is asked for at this place
    pub casts: HashMap<Span, String>,
    /// The functions that typed.rs has written, by name
    pub json_defs: HashMap<String, Rc<FuncDef>>,
    /// The functions that fuse.rs has written, by the form of the expression, and the module that they belong to (None: no numpy, or turned off)
    pub fuse_defs: HashMap<String, Rc<FuncDef>>,
    pub fuse_module: Option<ModId>,
    pub late: late::Late,
    /// Loops translated for the graphics card
    /// `parallel for` inside of another one
    pub inner_parallel: HashSet<Span>,
    pub kernels: Vec<crate::gpu::Program>,
    /// Texts of `@vertex` and `@fragment` functions
    pub shaders: HashMap<InstId, String>,
}

#[derive(PartialEq, Eq, Hash, Clone)]
pub struct InstKey {
    pub def: usize,
    pub self_ty: Option<Ty>,
    pub item: Option<u32>,
    pub params: Vec<Ty>,
    pub tparams: Vec<Ty>,
    pub known: Vec<Option<String>>,
}

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum Need {
    Show,
    Eq,
    Hash,
    Less,
    /// Conversion to and from Python objects.
    ToPy,
    FromPy,
    /// The methods __deepcopy__ of all classes of the program
    Copy,
}

pub fn te(k: TX, ty: Ty, sp: Span) -> TE {
    TE { k, ty, sp }
}
pub fn bx(e: TE) -> Box<TE> {
    Box::new(e)
}
/// Name of the generator that stands for a map(), zip() ... that is a value
pub const ITERATOR: &str = "<iterator>";
/// See `Checker::vain`
const MOST_IN_VAIN: u32 = 16;
pub fn def_key(d: &Rc<FuncDef>) -> usize {
    Rc::as_ptr(d) as usize
}
impl Checker {
    /// May several threads call this C function at the same time? Its declaration says so, and for the functions of math.h on numbers the C standard.
    pub fn for_threads(&self, i: u32) -> bool {
        self.externs[i as usize].def.ext.as_ref().is_some_and(|x| x.threadsafe) || self.of_math(i) && !self.writes_sign(i)
    }
    /// A function of the system's header of mathematical functions that gets and gives numbers: nothing but its result comes out. (modf() and frexp() write through an address, and a
    /// file math.h of the program is a header like any other; the library always means the system's.)
    pub fn of_math(&self, i: u32) -> bool {
        let e = &self.externs[i as usize];
        let number = |t: &Ty| matches!(self.t.k(*t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool);
        e.def.ext.as_ref().is_some_and(|x| x.header.as_deref() == Some("math.h")) && number(&e.ret) && e.params.iter().all(number)
            && (!*self.own_math.get_or_init(|| self.modules.iter().any(|m| !m.is_std && std::path::Path::new(&crate::diag::source_path(m.file)).with_file_name("math.h").is_file()))
                || self.modules.iter().any(|m| m.is_std && m.file == e.def.span.file))
    }
    /// lgamma() and its old name gamma() write the sign into a variable that all threads have in common.
    pub fn writes_sign(&self, i: u32) -> bool {
        matches!(self.externs[i as usize].def.name.trim_start_matches("__builtin_").trim_end_matches(['f', 'l']), "lgamma" | "gamma")
    }
    /// Does this C function write into the list that is its argument `k`? Without a written promise yes.
    pub fn c_changes(&self, i: u32, k: usize) -> bool {
        let d = &self.externs[i as usize].def;
        d.ext.as_ref().is_none_or(|x| !x.threadsafe || d.params.get(k).is_none_or(|p| x.changes.contains(&p.name)))
    }
    /// The name of an extern function of runtime/bits.h: the compiler knows what these do with their lists.
    pub fn bits_function(&self, i: u32) -> Option<&str> {
        let d = &self.externs[i as usize].def;
        (d.ext.as_ref()?.header.as_deref() == Some("bits.h") && d.name.starts_with("cyb_")).then_some(d.name.as_str())
    }
}

pub fn is_builtin(n: &str) -> bool {
    builtins::NAMES.contains(&n)
}
/// Name of a built-in function inside generated code: `!len` always means the built-in.
pub fn plain_name(n: &str) -> &str {
    n.strip_prefix('!').unwrap_or(n)
}
pub fn mk_expr(kind: EK, span: Span) -> Expr {
    Expr { kind, span }
}
pub fn name_expr(n: &str, span: Span) -> Expr {
    mk_expr(EK::Name(n.to_string()), span)
}

/// The numbers of a set in their order: that of a HashSet is another one in every run.
fn sorted(s: &HashSet<u32>) -> Vec<u32> {
    let mut v: Vec<u32> = s.iter().copied().collect();
    v.sort_unstable();
    v
}

impl Fx {
    /// The number of a declaration: 0 for a parameter, otherwise from its place, so that it stays the same when other declarations come and go.
    pub fn number(&mut self, name: &str, sp: Span) -> u32 {
        let param = self.path.is_empty();
        let c = self.decl_count.entry(if param { name.to_string() } else { format!("{name}@{}:{}", sp.line, sp.col) }).or_insert(0);
        *c += 1;
        if param { *c - 1 } else { (sp.line << 12 ^ sp.col).wrapping_mul(8).wrapping_add(*c) }
    }
    pub fn enter(&mut self) {
        let next = match self.open.last_mut() {
            Some(s) => {
                s.1 += 1;
                (s.0, s.1)
            }
            None => (0, 0),
        };
        self.path.push(next);
    }
    pub fn leave(&mut self) {
        self.path.pop();
    }
    /// Behind an expression: what the compiler has declared in it is forgotten, variables of the program stay.
    pub fn leave_names(&mut self, names: HashMap<String, LocalId>) {
        for (n, l) in std::mem::replace(&mut self.names, names) {
            if self.stays.contains(&l) {
                self.names.entry(n).or_insert(l);
            }
        }
    }
    /// Does no closure see the variable so far? Then a value of another type may start a new variable with its name.
    pub fn is_private(&self, l: LocalId) -> bool {
        let x = &self.locals[l as usize];
        x.store == Store::Plain || (x.store == Store::Cell && !self.captured.contains(&l) && !self.looped.contains(&x.name) && self.cells.contains(&x.name))
    }
    /// Local variable `l` is assigned here. When the block that declared it is finished, it belongs to the current block from now on:
    /// what follows inside of this block has to agree with it.
    pub fn move_in(&mut self, l: LocalId) {
        if self.decl_path.get(&l).is_some_and(|d| !d.is_empty() && *d != self.path && self.may_shadow(d)) {
            self.decl_path.insert(l, self.path.clone());
        }
    }
    /// Can code at the current position start a new variable with the name of one declared at `decl`?
    /// Yes when the old one was declared earlier in the same or in a finished block; no when it belongs to an enclosing
    /// block (a loop may come back to it) or to another branch of the same statement (both must agree).
    pub fn may_shadow(&self, decl: &[(u32, u32)]) -> bool {
        let n = decl.iter().zip(&self.path).take_while(|(a, b)| a == b).count();
        if decl.is_empty() {
            return self.path.len() <= 1; // a parameter
        }
        if n == decl.len() {
            return n == self.path.len();
        }
        n == self.path.len() || decl[n].0 != self.path[n].0
    }
}

impl Checker {
    pub fn new() -> Checker {
        Checker {
            t: Types::new(), modules: vec![], order: vec![], prelude: 0, aliases: vec![], globals: vec![], classes: vec![],
            class_insts: vec![], handing: vec![], class_map: HashMap::new(), items: vec![], item_map: HashMap::new(), insts: vec![],
            inst_map: HashMap::new(), asked: vec![], hits: vec![], trial: vec![], banned: HashSet::new(), loose: HashSet::new(), tried: HashSet::new(), loosely: false, virts: vec![], undecided: vec![], virt_map: HashMap::new(), externs: vec![], extern_map: HashMap::new(),
            inits: vec![], tests: vec![], pending_tests: vec![], needs: vec![], checking: vec![], need_done: HashMap::new(), dunders: HashMap::new(), changed_structs: HashSet::new(),
            was_class: HashSet::new(), remarks: vec![], nones: HashMap::new(), uses_threads: false, uses_python: false, spreads: HashMap::new(), born: HashSet::new(), literals: HashMap::new(), counter: 0,
            depth: 0, default_depth: 0, late_checks: vec![], nesting: HashMap::new(), vain: HashMap::new(), deferred: vec![], setters: HashSet::new(), properties: None, testing: false,
            py_slices: false, none_var: None, init_types: HashMap::new(), late_classes: vec![], par_globals: vec![], own_math: Default::default(), postpone: false, spawned: vec![], channels: vec![], par_calls: vec![],
            hints: HashMap::new(), untrue: HashMap::new(), news: HashMap::new(), retyped: vec![], trimmed: HashMap::new(), empty_versions: HashSet::new(), created: HashSet::new(),
            class_var_set: None, class_globals: HashMap::new(), throws_into: false, rebound: HashMap::new(), literal_args: vec![], kids_of: Default::default(), lines: HashMap::new(),
            casts: HashMap::new(), json_defs: HashMap::new(), fuse_defs: HashMap::new(), fuse_module: None, lossy: false, throws_any: false, iterator: false,
            late: late::Late::default(), inner_parallel: HashSet::new(), kernels: vec![], shaders: HashMap::new(), explains: false, into: HashMap::new(), nested: HashMap::new(), stops: HashSet::new(),
        }
    }

    pub fn fresh(&mut self, base: &str) -> String {
        self.counter += 1;
        format!("${base}{}", self.counter)
    }

    // ---------------------------------------------------------------- modules

    /// Registers a parsed module and hoists its functions, classes and aliases.
    pub fn add_module(&mut self, name: String, file: u32, stmts: Vec<Stmt>, is_std: bool) -> Res<ModId> {
        let id = self.modules.len();
        let stmts = if is_std { stmts } else { crate::sugar::once_defaults(stmts, crate::diag::source_path(file).ends_with(".py")) };
        let mut names: HashMap<String, Sym> = HashMap::new();
        let mut spans: HashMap<String, Span> = HashMap::new();
        for s in &stmts {
            let (n, sym) = match &s.kind {
                SK::Def(f) => (f.name.clone(), Sym::Func(f.clone())),
                SK::Class(c) => {
                    self.setters.extend(c.methods.iter().filter_map(|m| m.name.strip_suffix(".setter").map(|n| n.to_string())));
                    self.classes.push(ClassEntry { def: c.clone(), module: id });
                    self.t.adt_names.push(c.name.clone());
                    (c.name.clone(), Sym::Class(self.classes.len() as u32 - 1))
                }
                SK::TypeAlias(n, tp, t) => {
                    self.aliases.push((id, n.clone(), tp.clone(), t.clone()));
                    (n.clone(), Sym::Alias(self.aliases.len() as u32 - 1))
                }
                _ => continue,
            };
            if let Some(old) = spans.get(&n) {
                return Err(Error::new(s.span, format!("'{n}' is defined twice in this module")).note("first defined here", *old));
            }
            spans.insert(n.clone(), s.span);
            names.insert(n, sym);
        }
        let py_names = Checker::py_names(&stmts);
        let mut bound = HashSet::new();
        syntax::bindings(&stmts, &mut |n| {
            bound.insert(n.to_string());
        });
        syntax::globals_of_functions(&stmts, &mut |n| {
            bound.insert(n.to_string());
        });
        if is_std && name == "_np_fuse" && !std::env::var_os("CYPRA_FUSE").is_some_and(|v| v == "off") {
            self.fuse_module = Some(self.modules.len());
        }
        let mut gone = HashSet::new();
        syntax::globals_deleted(&stmts, &mut gone);
        self.modules.push(Module { name, file, stmts: Rc::new(stmts), names, is_std, py_names, bound, gone });
        Ok(id)
    }

    /// May a program use this name of the prelude? Names with an underscore and the functions of the runtime are for the library.
    pub fn is_public(&self, n: &str) -> bool {
        let inner = n.starts_with('_') && !(n.starts_with("__") && n.ends_with("__"));
        !inner && !matches!(self.modules[self.prelude].names.get(n), Some(Sym::Func(f)) if f.ext.is_some())
    }
    /// Looks a name up in a module, following imports, then in the prelude.
    pub fn lookup(&self, module: ModId, name: &str) -> Option<Sym> {
        if let Some(n) = name.strip_prefix('!') {
            return self.modules[self.prelude].names.get(n).cloned();
        }
        if let Some(n) = name.strip_prefix("$json.") {
            let m = self.modules.iter().position(|m| m.is_std && m.name == "json")?;
            return self.modules[m].names.get(n).cloned();
        }
        let mut m = module;
        let mut n = name.to_string();
        for _ in 0..50 {
            match self.modules[m].names.get(&n) {
                Some(Sym::Import(m2, n2)) => {
                    m = *m2;
                    n = n2.clone();
                }
                Some(s) => return Some(s.clone()),
                None if m == module && module != self.prelude => {
                    let s = self.modules[self.prelude].names.get(&n)?;
                    return (self.modules[module].is_std || self.is_public(&n)).then(|| s.clone());
                }
                None => return None,
            }
        }
        None
    }

    // ---------------------------------------------------------------- types

    pub fn resolve_type(&mut self, te: &TypeExpr, module: ModId, tp: &HashMap<String, Ty>) -> Res<Ty> {
        let sp = te.span;
        if let TK::Name(n, a) = &te.kind {
            if n == "!vartuple" {
                let t = self.resolve_type(&a[0], module, tp)?;
                return Ok(self.vartuple(t));
            }
            if let Some(n) = n.strip_prefix('!') {
                let plain = TypeExpr { kind: TK::Name(n.to_string(), a.clone()), span: sp };
                return self.resolve_type(&plain, self.prelude, &HashMap::new());
            }
        }
        Ok(match &te.kind {
            TK::Opt(t) => {
                let t = self.resolve_type(t, module, tp)?;
                if t == UNIT {
                    return err(sp, "None cannot be optional");
                }
                self.t.opt(t)
            }
            TK::Tuple(v) => {
                let v = v.iter().map(|x| self.resolve_type(x, module, tp)).collect::<Res<Vec<_>>>()?;
                self.t.mk(TyK::Tuple(v))
            }
            TK::Fn(v, r) => {
                let v = v.iter().map(|x| self.resolve_type(x, module, tp)).collect::<Res<Vec<_>>>()?;
                let r = self.resolve_type(r, module, tp)?;
                self.t.mk(TyK::Fn(v, r))
            }
            TK::Name(n, args) => {
                if let Some(t) = tp.get(n) {
                    return if args.is_empty() { Ok(*t) } else { err(sp, format!("type parameter '{n}' takes no arguments")) };
                }
                let user = self.lookup_dotted(module, n);
                if let Some(sym) = user {
                    let a = args.iter().map(|x| self.resolve_type(x, module, tp)).collect::<Res<Vec<_>>>()?;
                    match sym {
                        Sym::Class(c) => {
                            let want = self.classes[c as usize].def.tparams.len();
                            if a.len() != want {
                                return Err(Error::new(sp, format!("'{n}' takes {want} type argument(s) but {} given", a.len()))
                                    .hint(format!("write {n}[{}]", self.classes[c as usize].def.tparams.join(", "))));
                            }
                            return Ok(self.t.mk(TyK::Adt(c, a)));
                        }
                        Sym::Alias(i) => {
                            let (m, _, params, body) = self.aliases[i as usize].clone();
                            if a.len() != params.len() {
                                return err(sp, format!("'{n}' takes {} type argument(s) but {} given", params.len(), a.len()));
                            }
                            self.depth += 1;
                            if self.depth > 100 {
                                self.depth = 0;
                                return err(sp, format!("type alias '{n}' refers to itself"));
                            }
                            let env = params.into_iter().zip(a).collect();
                            let r = self.resolve_type(&body, m, &env);
                            self.depth = self.depth.saturating_sub(1);
                            return r;
                        }
                        _ => return err(sp, format!("'{n}' is not a type")),
                    }
                }
                let mut a = args.iter().map(|x| self.resolve_type(x, module, tp)).collect::<Res<Vec<_>>>()?;
                let simple = matches!(n.as_str(), "int" | "float" | "f64" | "f32" | "bool" | "str" | "bytes" | "ptr" | "cstr" | "File") || IntK::ALL.iter().any(|k| k.name() == n);
                if simple && !a.is_empty() {
                    return Err(Error::new(sp, format!("'{n}' takes no type arguments")).hint(format!("a list of them is list[{n}]")));
                }
                let arity = |k: usize| -> Res<()> {
                    if a.len() == k {
                        Ok(())
                    } else {
                        let ex = match n.as_str() {
                            "dict" | "Dict" => "dict[str, int]",
                            "Task" => "Task[int]",
                            "Channel" => "Channel[int]",
                            _ => "list[int]",
                        };
                        Err(Error::new(sp, format!("'{n}' takes {k} type argument(s) but {} given", a.len())).hint(format!("for example {ex}")))
                    }
                };
                let k = match n.as_str() {
                    "int" | "i64" => return arity(0).map(|_| INT),
                    "float" | "f64" => return arity(0).map(|_| FLOAT),
                    "f32" => TyK::F32,
                    "bool" => TyK::Bool,
                    "str" => TyK::Str,
                    "None" => TyK::Unit,
                    "Never" | "NoReturn" => TyK::Never,
                    "ptr" => TyK::Ptr,
                    "cstr" => TyK::CStr,
                    "File" => TyK::File,
                    "Py" => {
                        self.uses_python = true;
                        TyK::Py
                    }
                    "bytes" | "bytearray" => return Ok(self.t.list(U8)),
                    "$union" if a.is_empty() => return Ok(FLOAT),
                    "$union" => return Err(Error::new(sp, "union types are only supported with None").hint("use an enum with one variant per type, or a common base class")),
                    "list" | "List" | "Sequence" | "Collection" | "MutableSequence" => {
                        arity(1)?;
                        TyK::List(a[0])
                    }
                    "set" | "Set" | "AbstractSet" => {
                        arity(1)?;
                        TyK::Set(a[0])
                    }
                    "Iterator" | "Iterable" | "Generator" => {
                        if n == "Generator" && a.len() == 3 {
                            return Ok(self.t.mk(TyK::Iter(a[0])));
                        }
                        arity(1)?;
                        TyK::Iter(a[0])
                    }
                    "Task" => {
                        arity(1)?;
                        TyK::Task(a[0])
                    }
                    "Channel" => {
                        arity(1)?;
                        TyK::Chan(a[0])
                    }
                    "dict" | "Dict" | "Mapping" | "MutableMapping" => {
                        arity(2)?;
                        TyK::Dict(a[0], a[1])
                    }
                    "tuple" | "Tuple" => TyK::Tuple(std::mem::take(&mut a)),
                    "Optional" => {
                        arity(1)?;
                        return Ok(self.t.opt(a[0]));
                    }
                    _ => {
                        if let Some(k) = IntK::ALL.iter().find(|k| k.name() == n) {
                            TyK::Int(*k)
                        } else {
                            // np.ndarray, or a class imported from Python
                            if self.modules[module].py_names.contains(n.split('.').next().unwrap()) {
                                return Ok(PY);
                            }
                            if let Some((e, v)) = n.rsplit_once('.') {
                                if let Some(Sym::Class(c)) = self.lookup_dotted(module, e) {
                                    if self.class_def(c).variants.iter().any(|x| x.name == v) {
                                        return Err(Error::new(sp, format!("'{n}' is a variant of the enum {e}, not a type")).hint(format!("test for it with match: case {n}: ... case _: ...")));
                                    }
                                }
                            }
                            let hint = match n.as_str() {
                                "string" | "String" => Some("the string type is 'str'"),
                                "double" => Some("use 'float' (64-bit)"),
                                "long" | "Int" => Some("use 'int' (64-bit)"),
                                "char" => Some("a character is a one-character 'str'"),
                                "any" | "Any" | "object" => Some("leave the annotation out: Cypra infers the type"),
                                _ => None,
                            };
                            let e = Error::new(sp, format!("unknown type '{n}'"));
                            return Err(match hint {
                                Some(h) => e.hint(h),
                                None => e,
                            });
                        }
                    }
                };
                self.t.mk(k)
            }
        })
    }

    /// `tuple[T, ...]`
    pub fn vartuple(&mut self, t: Ty) -> Ty {
        let c = self.prelude_class("vartuple");
        self.t.mk(TyK::Adt(c, vec![t]))
    }
    /// The element type of `tuple[T, ...]`.
    pub fn is_vartuple(&self, t: Ty) -> Option<Ty> {
        match self.t.k(t) {
            TyK::Adt(c, a) if self.class_def(*c).name == "vartuple" && *c == self.prelude_class("vartuple") => Some(a[0]),
            _ => None,
        }
    }
    /// The list inside of a `tuple[T, ...]`.
    pub fn vartuple_list(&mut self, v: TE) -> Res<TE> {
        let t = self.is_vartuple(v.ty).expect("a tuple");
        self.class_inst(v.ty)?;
        let (lt, sp) = (self.t.list(t), v.sp);
        Ok(te(TX::Field(bx(v), 0, false), lt, sp))
    }
    /// A `tuple[T, ...]` from a list that nobody else has.
    pub fn new_vartuple(&mut self, l: TE) -> Res<TE> {
        let t = self.element_of(&l)?;
        let (ty, sp) = (self.vartuple(t), l.sp);
        self.class_inst(ty)?;
        Ok(te(TX::New(None, vec![l], vec![]), ty, sp))
    }

    /// Resolves `a.b.Name` through imported modules.
    pub fn lookup_dotted(&self, module: ModId, n: &str) -> Option<Sym> {
        let mut parts = n.split('.');
        let mut s = self.lookup(module, parts.next()?)?;
        for p in parts {
            match s {
                Sym::Module(m) => s = self.lookup(m, p)?,
                // a class defined inside of another one
                Sym::Class(c) => s = self.modules[self.classes[c as usize].module].names.get(&format!("{}.{p}", self.class_def(c).name))?.clone(),
                _ => return None,
            }
        }
        Some(s)
    }

    /// An argument for a parameter without annotation whose type is not known completely: f([])
    pub fn tell_empty(&mut self, v: &TE, a: &Expr, module: ModId, param: Span) {
        if self.t.open_var(v.ty).is_none() {
            return;
        }
        if let Some(h) = self.untrue.get(&(module, param.line, param.col)).cloned() {
            if let Ok(ty) = self.resolve_type(&h, module, &HashMap::new()) {
                if self.t.can_unify(v.ty, ty) {
                    self.t.unify(v.ty, ty);
                }
            }
        }
        let empty = match &a.kind {
            EK::List(x) => x.is_empty(),
            EK::Dict(x) => x.is_empty(),
            EK::Call(f, x) => x.is_empty() && matches!(&f.kind, EK::Name(n) if matches!(plain_name(n), "list" | "dict" | "set")),
            _ => false,
        };
        if empty {
            let mut open = vec![];
            self.t.open_vars(v.ty, &mut open);
            open.into_iter().for_each(|x| self.t.vars[x as usize].what = EMPTY_ARGUMENT);
        }
    }

    /// The fields of objects whose type is not complete yet
    fn unknown_fields(&self) -> Vec<(usize, usize)> {
        let all = self.class_insts.iter().enumerate();
        all.flat_map(|(c, x)| x.fields.iter().enumerate().filter(|(_, f)| self.t.open_var(f.ty).is_some()).map(move |(k, _)| (c, k))).collect()
    }
    fn became_known(&self, unknown: &[(usize, usize)]) -> bool {
        unknown.iter().any(|(c, k)| self.class_insts[*c].fields.get(*k).is_some_and(|f| self.t.open_var(f.ty).is_none()))
    }

    /// The type of the elements of a value that has to be a list by now. Its type may still be unknown: an element of `self.d = {}` in a method
    /// that is checked before anything is stored there. Then this is checked again later.
    pub fn element_of(&self, v: &TE) -> Res<Ty> {
        match self.t.k(v.ty) {
            TyK::List(t) => Ok(*t),
            _ if self.t.open_var(v.ty).is_some() || matches!(self.t.k(v.ty), TyK::Never) => Err(self.no_infer(v.ty, v.sp, "this value")),
            _ => Err(Error::new(v.sp, format!("expected a list here but got {}", self.t.show(v.ty)))),
        }
    }

    pub fn no_infer(&self, t: Ty, sp: Span, what: &str) -> Error {
        let v = self.t.open_var(t);
        let mut e = Error::new(sp, format!("cannot tell the type of {what} yet"));
        e.infer = true;
        match v {
            Some(v) if self.t.vars[v as usize].span != sp => {
                let vi = &self.t.vars[v as usize];
                e.hint("add a type annotation, e.g. 'xs: list[int] = []'").note(format!("the {} here is still unknown", vi.what), vi.span)
            }
            _ => e.hint("add a type annotation"),
        }
    }

    // ---------------------------------------------------------------- instances

    /// Is a specialisation of `def` for an unknown optional being checked right now?
    fn in_progress(&self, def: &Rc<FuncDef>, _p: Ty) -> bool {
        self.nesting.get(&def_key(def)).copied().unwrap_or(0) > 0
    }
    fn none_type(&mut self) -> Ty {
        let t = match self.none_var {
            Some(t) if self.t.is_var(t) => t,
            _ => self.t.var(Span::default(), "literal None"),
        };
        self.none_var = Some(t);
        self.t.opt(t)
    }

    /// The result of a function without an annotation before its body was checked: None when it returns nothing, `T?` when some ways return a value
    /// and others none.
    fn open_result(&mut self, def: &FuncDef) -> Ty {
        let Some(body) = &def.body else { return UNIT };
        match syntax::return_shape(body) {
            (false, _) => UNIT,
            (true, none) if none || syntax::falls_off(body) => {
                // T stays open when the values are the results of calls that return nothing, or of the function itself: see fin()
                let v = self.t.var(def.span, "optional result");
                self.t.opt(v)
            }
            _ => self.t.var(def.span, "return value"),
        }
    }

    /// Returns the function instance for these argument types, checking its body first if it is new.
    #[allow(clippy::too_many_arguments)]
    pub fn instantiate(
        &mut self, fx: Option<&Fx>, def: &Rc<FuncDef>, module: ModId, self_ty: Option<Ty>, item: Option<u32>, params: Vec<Ty>,
        tparams: HashMap<String, Ty>, at: Span,
    ) -> Res<InstId> {
        let known = self.literal_args.clone();
        let r = self.instantiate_once(fx, def, module, self_ty, item, params.clone(), tparams.clone(), at);
        let Err(e) = r else { return r };
        // f([]): nobody but the function sees this list. When the function does not tell what its elements are, there will never be one, and any
        // type is as good as another.
        let mut open = vec![];
        params.iter().for_each(|p| self.t.open_vars(*p, &mut open));
        open.retain(|v| self.t.vars[*v as usize].what == EMPTY_ARGUMENT);
        if open.is_empty() {
            return Err(e);
        }
        // (`[x.upper() for x in xs]` takes no int, `for a, b in xs` neither)
        let ints = self.t.list(INT);
        let pair = self.t.mk(TyK::Tuple(vec![INT, INT]));
        for t in [INT, STR, ints, pair] {
            open.iter().for_each(|v| (self.t.vars[*v as usize].bound, self.t.vars[*v as usize].guess) = (Some(t), true));
            self.literal_args = known.clone();
            let r = self.instantiate_once(fx, def, module, self_ty, item, params.clone(), tparams.clone(), at);
            if r.is_ok() || !self.news.is_empty() {
                return r;
            }
        }
        Err(e)
    }

    #[allow(clippy::too_many_arguments)]
    fn instantiate_once(
        &mut self, fx: Option<&Fx>, def: &Rc<FuncDef>, module: ModId, self_ty: Option<Ty>, item: Option<u32>, params: Vec<Ty>,
        tparams: HashMap<String, Ty>, at: Span,
    ) -> Res<InstId> {
        let known = std::mem::take(&mut self.literal_args);
        let params: Vec<Ty> = params.into_iter().map(|p| self.t.settle(p)).collect();
        // a parameter that is the literal None has one type, so that a recursive function finds itself
        let params: Vec<Ty> = params.into_iter().map(|p| match *self.t.k(p) {
            TyK::Opt(x) if matches!(self.t.k(self.t.sh(x)), TyK::Var(v) if matches!(self.t.vars[*v as usize].what, "literal None" | "optional value")) && self.in_progress(def, p) => self.none_type(),
            _ => p,
        }).collect();
        let mut tps: Vec<(String, Ty)> = tparams.into_iter().collect();
        tps.sort();
        let tps: Vec<(String, Ty)> = tps.into_iter().map(|(n, t)| (n, self.t.settle(t))).collect();
        let self_ty = self_ty.map(|s| self.t.settle(s));
        let key = InstKey { def: def_key(def), self_ty, item, params: params.clone(), tparams: tps.iter().map(|x| x.1).collect(), known: known.iter().map(|k| k.as_ref().map(|k| format!("{k:?}"))).collect() };
        if let Some(&i) = self.inst_map.get(&key) {
            if !self.insts[i as usize].done {
                self.insts[i as usize].ret_used = true;
            }
            return Ok(i);
        }
        // A recursion with a value of unknown type, f([], 0, 0): what this version has learnt so far (its result is an element of the list) changed
        // the name of the type, not the type. It is still the same version.
        if params.iter().any(|p| self.t.open_var(*p).is_some()) {
            for i in self.checking.clone().into_iter().rev() {
                let x = &self.insts[i as usize];
                let same = def_key(&x.def) == key.def && x.self_ty.is_some() == self_ty.is_some() && x.item == item && x.params.len() == params.len()
                    && x.known.len() == known.len() && x.known.iter().zip(&known).all(|(a, b)| format!("{a:?}") == format!("{b:?}"));
                if !same {
                    continue;
                }
                let (old, me) = (x.params.clone(), x.self_ty);
                if old.into_iter().chain(me).zip(params.iter().copied().chain(self_ty)).all(|(a, b)| self.t.resolve(a) == self.t.resolve(b)) {
                    self.insts[i as usize].ret_used = true;
                    return Ok(i);
                }
            }
        }
        if let Some(fx) = fx {
            self.sync_globals(fx);
        }
        let nested = self.nesting.get(&key.def).copied().unwrap_or(0);
        if self.depth > 400 || nested > 20 {
            return Err(Error::new(at, format!("endless specialisation of '{}'", def.name)).hint("annotate its parameter types"));
        }
        let mut tp: HashMap<String, Ty> = tps.into_iter().collect();
        if let Some(it) = item {
            for (k, v) in &self.items[it as usize].tparams {
                tp.entry(k.clone()).or_insert(*v);
            }
        }
        if let Some(s) = self_ty {
            if let TyK::Adt(c, args) = self.t.k(s).clone() {
                for (n, a) in self.classes[c as usize].def.tparams.clone().into_iter().zip(args) {
                    tp.entry(n).or_insert(a);
                }
            }
        }
        let ret = match &def.ret {
            Some(r) => self.resolve_type(r, module, &tp)?,
            None if def.name == "__init__" => UNIT,
            None if def.is_gen => {
                let v = self.t.var(def.span, "yielded value");
                self.t.mk(TyK::Iter(v))
            }
            None => self.open_result(def),
        };
        let name = match self_ty {
            Some(s) => format!("{}.{}", self.t.show(s), special::shown(&def.name)),
            None => def.name.clone(),
        };
        let id = self.insts.len() as InstId;
        self.insts.push(Inst {
            def: def.clone(), module, self_ty, item, tparams: tp, params, ret, done: false, body: Body::default(), is_gen: def.is_gen,
            name, ret_used: false, from: Some((at, self.checking.last().copied())), raises: false, known, asked: vec![], blind: false, seen_as: String::new(),
        });
        if self.insts[id as usize].def.ret.is_none() && !self.hints.is_empty() {
            let s = self.result_spot(id);
            if let Some(t) = self.hint_of(&s) {
                self.insts[id as usize].ret = t;
            }
        }
        self.inst_map.insert(key.clone(), id);
        *self.nesting.entry(def_key(def)).or_insert(0) += 1;
        self.depth += 1;
        self.checking.push(id);
        let outer_place = self.t.place;
        self.insts[id as usize].seen_as = self.insts[id as usize].params.iter().chain(&self.insts[id as usize].self_ty).map(|p| self.t.show(*p)).collect::<Vec<_>>().join(", ");
        let home = self.home(id);
        let r = self.check_body(id, home);
        self.t.place = outer_place;
        self.checking.pop();
        *self.nesting.get_mut(&def_key(def)).unwrap() -= 1;
        self.depth -= 1;
        self.insts[id as usize].done = true;
        if r.is_err() {
            self.inst_map.remove(&key);
            self.insts[id as usize].asked.clear();
        }
        let unknown = self.insts[id as usize].params.clone().into_iter().any(|p| self.t.open_var(p).is_some());
        r.map_err(|e| {
            let e = if unknown { Error { infer: true, ..e } } else { e };
            self.call_note(e, id, at)
        })?;
        Ok(id)
    }

    /// Points at the call that caused a specialisation when the function is a template.
    fn call_note(&mut self, e: Error, id: InstId, at: Span) -> Error {
        if e.refused {
            let inside = at == Span::default() || self.modules.iter().any(|m| m.is_std && m.file == at.file);
            return if inside { e } else { Error { span: at, refused: false, ..e } };
        }
        let def = self.insts[id as usize].def.clone();
        let generic = def.params.iter().any(|p| !p.typed()) || !def.tparams.is_empty();
        // four calls inside of the library say enough, but the one in the program itself is always shown: it is the line that somebody can change
        let inside = self.modules.iter().any(|m| m.is_std && m.file == at.file);
        if !generic || def.is_lambda || e.notes.len() >= if inside { 4 } else { 8 } || at == Span::default() || at == e.span {
            return e;
        }
        let args = self.insts[id as usize].params.clone().iter().map(|p| self.t.show(*p)).collect::<Vec<_>>().join(", ");
        e.note(format!("while checking {}({args}) for this call", special::shown(&def.name)), at)
    }

    /// The same for an error that is found only when all bodies have been checked: every call on the way to the instance.
    pub fn trail(&mut self, mut e: Error, mut inst: Option<InstId>) -> Error {
        while let Some(i) = inst {
            let Some((at, caller)) = self.insts[i as usize].from else { break };
            e = self.call_note(e, i, at);
            inst = caller;
        }
        e
    }

    /// Records which globals of the running module initialiser are assigned, so functions may rely on them.
    pub fn sync_globals(&mut self, fx: &Fx) {
        if fx.is_module {
            for (i, g) in self.globals.iter_mut().enumerate() {
                if g.module == fx.module {
                    g.ready = fx.flow.assigned.contains(&Var::G(i as u32)) && !fx.deletes.contains(&g.name);
                }
            }
        }
    }

    pub fn new_fx(&mut self, id: InstId) -> Fx {
        let i = &self.insts[id as usize];
        Fx {
            inst: id, module: i.module, self_ty: i.self_ty, tparams: i.tparams.clone(), locals: vec![], names: HashMap::new(),
            decl_path: HashMap::new(), path: vec![], open: vec![], next_stmt: 1, flow: Flow::default(), loops: vec![], is_module: false,
            weak: HashMap::new(), product: false, globals: HashSet::new(), cells: HashSet::new(), looped: HashSet::new(), loop_names: HashSet::new(), captured: HashSet::new(), unsure: HashSet::new(), rebound: HashSet::new(), deletes: HashSet::new(), stays: HashSet::new(), touched: HashSet::new(), bound: HashSet::new(), static_dead: false, learn: false, open_decl: HashSet::new(), open_globals: HashSet::new(), split: HashSet::new(), force_new: false, py_guard: None, later: vec![], uneven: 0, known: HashMap::new(), none_params: HashSet::new(), deleted: HashMap::new(), ended: HashSet::new(), walrus: HashSet::new(), in_loops: HashSet::new(), overrides: HashMap::new(), decl_count: HashMap::new(), decl_of: HashMap::new(),
            restart: false, ret: i.ret, yields: None, par: None, returns: 0, nothing: false, try_depth: 0, in_finally: false, in_except: false, init_of: None,
            self_escaped: false, annotated: HashSet::new(), annotated_globals: HashSet::new(), global_decl: HashMap::new(),
        }
    }

    fn check_body(&mut self, id: InstId, home: u64) -> Res<()> {
        let def = self.insts[id as usize].def.clone();
        let Some(body) = &def.body else { return Ok(()) };
        let mut overrides: HashMap<(String, u32), Ty> = HashMap::new();
        let (mut learn, mut taught, mut unknown) = (false, None::<Error>, vec![]);
        // hidden names are numbered per function so that every attempt uses the same ones
        let outer_counter = std::mem::replace(&mut self.counter, 0);
        let outer_retyped = std::mem::take(&mut self.retyped);
        for _ in 0..40 {
            self.counter = 0;
            self.retyped.clear();
            self.enter_place(home);
            self.insts[id as usize].asked.clear();
            let mut fx = self.new_fx(id);
            fx.learn = learn;
            fx.overrides = std::mem::take(&mut overrides);
            let shared = syntax::cell_names(body);
            (fx.cells, fx.looped, fx.loop_names, fx.rebound) = (shared.names, shared.looped, shared.in_loops, shared.rebound);
            syntax::deletes(body, &mut |n| _ = fx.deletes.insert(n.to_string()));
            syntax::walruses_in(body, &mut |n| _ = fx.walrus.insert(n.to_string()));
            fx.cells.extend(fx.overrides.keys().filter_map(|k| k.0.strip_prefix("<cell>")).map(str::to_string));
            fx.globals = syntax::global_names(body);
            fx.touched = syntax::touched_names(body);
            let outer = syntax::nonlocal_names(body);
            syntax::bindings(body, &mut |n| {
                if !fx.globals.contains(n) && !outer.contains(n) {
                    fx.bound.insert(n.to_string());
                }
            });
            let mut params = vec![];
            if let Some(it) = self.insts[id as usize].item {
                self.enter_item(&mut fx, it);
            }
            let ptys = self.insts[id as usize].params.clone();
            let is_static = def.has_decorator("staticmethod");
            let has_self = fx.self_ty.is_some() && !is_static && self.insts[id as usize].item.is_none_or(|i| self.items[i as usize].bound.is_some());
            let names: Vec<(String, Span)> = def.params.iter().map(|p| (p.name.clone(), p.span)).collect();
            let mut tys = vec![];
            if has_self {
                tys.push(fx.self_ty.unwrap());
            }
            tys.extend(ptys);
            let mut widened = vec![];
            for (k, ((n, sp), ty)) in names.iter().zip(&tys).enumerate() {
                if let (true, TyK::List(_)) = (def.params[k].star && def.params[k].only != 3, self.t.k(*ty).clone()) {
                    // *args is a tuple
                    let p = self.declare(&mut fx, &format!("$p{k}"), *ty, *sp);
                    fx.flow.assigned.insert(Var::L(p));
                    params.push(p);
                    let v = self.new_vartuple(self.local(&fx, p, *sp))?;
                    let l = self.declare(&mut fx, n, v.ty, *sp);
                    fx.flow.assigned.insert(Var::L(l));
                    widened.push(TS { k: SX::Set(self.local(&fx, l, *sp), v), sp: *sp });
                    continue;
                }
                if let Some(o) = fx.overrides.get(&(n.clone(), 0)).copied() {
                    if self.t.resolve(o) != self.t.resolve(*ty) {
                        // the body also stores another type in this parameter: copy it into a wider variable
                        let p = self.declare(&mut fx, &format!("$p{k}"), *ty, *sp);
                        fx.flow.assigned.insert(Var::L(p));
                        params.push(p);
                        let l = self.declare(&mut fx, n, o, *sp);
                        fx.flow.assigned.insert(Var::L(l));
                        let v = self.local(&fx, p, *sp);
                        let v = self.coerce(&fx, v, o, "this parameter")?;
                        widened.push(TS { k: SX::Set(self.local(&fx, l, *sp), v), sp: *sp });
                        continue;
                    }
                }
                let l = self.declare(&mut fx, n, *ty, *sp);
                fx.flow.assigned.insert(Var::L(l));
                params.push(l);
                let me = has_self as usize;
                if let (true, Some(Some(x))) = (k >= me, self.insts[id as usize].known.get(k.wrapping_sub(me))) {
                    if !fx.bound.contains(n) {
                        fx.known.insert(l, x.clone());
                    }
                }
                let p = &def.params[k];
                let literal = matches!(self.t.k(*ty), TyK::Opt(x) if matches!(self.t.k(self.t.sh(*x)), TyK::Var(v) if self.t.vars[*v as usize].what == "literal None"));
                if p.ty.is_none() && (literal || matches!(p.default, Some(Expr { kind: EK::None, .. })) && matches!(self.t.k(*ty), TyK::Opt(x) if self.t.is_var(*x))) {
                    fx.none_params.insert(l);
                }
            }
            if def.is_gen {
                fx.yields = match self.t.k(fx.ret).clone() {
                    TyK::Iter(t) => Some(t),
                    _ => return Err(Error::new(def.span, "a function with 'yield' must return Iterator[T]")),
                };
            }
            if def.name == "__init__" && has_self {
                fx.init_of = fx.self_ty;
            }
            let r = self.init_defaults(&mut fx, has_self).and_then(|pre| {
                let mut b = self.block(&mut fx, body)?;
                b.splice(0..0, widened.into_iter().chain(pre));
                Ok(b)
            });
            if !self.retyped.is_empty() {
                fx.overrides.extend(self.retyped.drain(..));
                fx.restart = true;
                learn = false;
            }
            if learn {
                // keep what this trial found out about variables that started as None or empty
                learn = false;
                let mut news = false;
                overrides = fx.overrides.clone();
                // in the order of the program: settling a type gives it its number, and the C code follows the numbers
                for l in &sorted(&fx.open_decl) {
                    let t = self.t.settle(fx.locals[*l as usize].ty);
                    if self.t.has_item(t) {
                        continue; // every attempt creates its own function items
                    }
                    if let (None, Some(d)) = (self.t.open_var(t), fx.decl_of.get(l)) {
                        news |= overrides.insert(d.clone(), t) != Some(t);
                    }
                }
                overrides.remove(&("<return>".to_string(), 0));
                // `self.near[a] = [b]` further down has told what `self.near = {}` in __init__ holds
                news |= self.became_known(&unknown);
                if !news {
                    *self.vain.entry(def_key(&def)).or_insert(0) += 1;
                    self.counter = outer_counter;
                    self.retyped = outer_retyped;
                    return Err(taught.unwrap());
                }
                continue;
            }
            if let (Err(e), false, None) = (&r, fx.restart, &taught) {
                if e.infer && self.vain.get(&def_key(&def)).is_none_or(|n| *n < MOST_IN_VAIN) {
                    taught = Some(e.clone());
                    learn = true;
                    unknown = self.unknown_fields();
                    overrides = fx.overrides;
                    continue;
                }
            }
            if fx.restart {
                if std::env::var_os("CYPRA_TRACE").is_some() {
                    eprintln!("restart {} {:?}", def.name, fx.overrides);
                }
                overrides = fx.overrides;
                if let Some(t) = overrides.remove(&("<return>".to_string(), 0)) {
                    self.insts[id as usize].ret = t;
                }
                continue;
            }
            let mut stmts = match r {
                Ok(b) => b,
                Err(e) => {
                    self.retyped = outer_retyped;
                    return Err(e);
                }
            };
            let ret = self.t.sh(fx.ret);
            if fx.nothing && def.ret.is_none() && !self.insts[id as usize].ret_used && matches!(self.t.k(ret), TyK::Opt(x) if self.t.is_var(*x)) {
                // it looked as if it returned a value on some ways, but all of them return nothing
                self.insts[id as usize].ret = UNIT;
                overrides = fx.overrides;
                continue;
            }
            if !fx.flow.dead && !def.is_gen {
                match self.t.k(ret) {
                    TyK::Unit | TyK::Never => {}
                    TyK::Opt(_) => {
                        let v = te(TX::None, ret, def.span);
                        stmts.push(TS { k: SX::Return(Some(v)), sp: def.span });
                    }
                    TyK::Var(_) if self.t.is_var(ret) => {
                        self.t.unify(ret, UNIT);
                    }
                    _ if def.ret.is_none() && !self.insts[id as usize].ret_used => {
                        // as in Python the result is None then
                        let t = self.t.settle(ret);
                        self.insts[id as usize].ret = self.t.opt(t);
                        overrides = fx.overrides;
                        continue;
                    }
                    _ => {
                        self.retyped = outer_retyped;
                        if def.ret.is_some() && self.loosen(fx.module, def.span)? {
                            return err(def.span, "restart");
                        }
                        return Err(Error::new(def.span, format!("'{}' can reach its end without returning a value", def.name))
                            .hint(format!("every path must return {} (or raise)", self.t.show(ret))));
                    }
                }
            } else if self.t.is_var(ret) && !def.is_gen && !self.checking.iter().any(|i| *i != id && self.t.sh(self.insts[*i as usize].ret) == ret) {
                // (a function that calls this one may still find out what both of them return)
                if fx.returns > 0 {
                    // it returns an attribute that nothing has stored yet: no recursion, but no type either
                    let r = self.t.sh(ret);
                    let late = self.class_insts.iter().flat_map(|c| c.fields.iter()).find(|f| f.late && self.t.sh(f.ty) == r);
                    if let Some(f) = late {
                        self.retyped = outer_retyped;
                        return Err(Error::new(def.span, format!("cannot tell the type of attribute '{}' yet: '{}' returns it, but no code that stores it was checked before", f.name, def.name))
                            .hint(format!("set it in __init__, or declare it in the class body, e.g. '{}: int = 0'", f.name)));
                    }
                    if self.insts[id as usize].ret_used {
                        self.retyped = outer_retyped;
                        return Err(Error::new(def.span, format!("'{}' never returns: its recursion has no end", def.name)));
                    }
                    // no call of itself: the result is a value of unknown type, such as an element of a container that is empty so far (`Queue().get(False)`).
                    // Its type is as open as that of the container: what is put into it later decides, and when nothing ever is, the end of the check does.
                } else {
                    self.t.unify(ret, NEVER);
                }
            }
            self.card_arrays(&fx, &mut stmts)?;
            // `def fail(msg): raise ...` without an annotation
            let method = self.insts[id as usize].self_ty.and_then(|t| self.adt(t)).is_some_and(|(c, _)| self.is_virtual(c, &def.name) || def.name.starts_with("__"));
            self.insts[id as usize].raises = fx.flow.dead && !def.is_gen && fx.returns == 0;
            if fx.flow.dead && ret == UNIT && def.ret.is_none() && !def.is_gen && !method && fx.returns == 0 {
                self.insts[id as usize].ret = NEVER;
            }
            if fx.init_of.is_some() {
                self.finish_init(&mut fx, &def)?;
            }
            self.fuse_arrays(&fx, &mut stmts)?;
            self.insts[id as usize].body = Body { locals: fx.locals, params, stmts };
            self.counter = outer_counter;
            self.retyped = outer_retyped;
            return Ok(());
        }
        self.counter = outer_counter;
        self.retyped = outer_retyped;
        err(def.span, format!("cannot settle the variable types of '{}'; add annotations", def.name))
    }

    /// Subclasses of `ty` that give field `name` another default, base classes first.
    fn changed_defaults(&self, ty: Ty, name: &str) -> Vec<(u32, Expr, ModId)> {
        let Some((root, _)) = self.adt(ty) else { return vec![] };
        let mut out: Vec<(usize, u32, Expr, ModId)> = vec![];
        for k in 0..self.classes.len() as u32 {
            let e = &self.classes[k as usize];
            if k == root || !e.def.tparams.is_empty() {
                continue;
            }
            let Some(d) = e.def.fields.iter().find(|f| f.name == name).and_then(|f| f.default.clone()) else { continue };
            // distance to `root` along the first bases
            let (mut at, mut depth) = (k, 0);
            while at != root && depth < 100 {
                let c = &self.classes[at as usize];
                let base = c.def.bases.iter().find_map(|b| match &b.kind {
                    TK::Name(n, _) => match self.lookup_dotted(c.module, n) {
                        Some(Sym::Class(x)) if self.class_def(x).kind == ClassKind::Class => Some(x),
                        _ => None,
                    },
                    _ => None,
                });
                match base {
                    Some(b) => at = b,
                    None => break,
                }
                depth += 1;
            }
            if at == root {
                out.push((depth, k, d, e.module));
            }
        }
        out.sort_by_key(|x| x.0);
        out.into_iter().map(|x| (x.1, x.2, x.3)).collect()
    }

    /// `def __init__(self, size): self.size = size; super().__init__()` with `size = 3` in the class above: its __init__ must not give the object the 3 again. Fields
    /// with such a name get their default when the object is made, and not at the beginning of the __init__ of their class.
    pub fn stored_early(&mut self) {
        /// Does it call an __init__ of a class above?
        fn goes_up(s: &Stmt) -> bool {
            fn ex(e: &Expr) -> bool {
                let mut r = matches!(&e.kind, EK::Call(f, _) if matches!(&f.kind, EK::Attr(_, n) if n.starts_with("__init__")));
                syntax::each_expr(e, &mut |x| r |= ex(x));
                r
            }
            let hit = std::cell::Cell::new(false);
            syntax::each_part(s, &mut |e| if ex(e) { hit.set(true) }, &mut |b| if b.iter().any(goes_up) { hit.set(true) });
            hit.get()
        }
        /// The attributes that it stores in the object, and whether it calls a method of it or gives it to somebody
        fn stored(b: &[Stmt], me: &str) -> (Vec<String>, bool) {
            let own = |e: &Expr| matches!(&e.kind, EK::Name(n) if n == me);
            fn target(t: &Expr, me: &str, names: &mut Vec<String>) {
                match &t.kind {
                    EK::Attr(b, n) if matches!(&b.kind, EK::Name(x) if x == me) => names.push(n.clone()),
                    EK::Tuple(v) | EK::List(v) => v.iter().for_each(|x| target(x, me, names)),
                    EK::Star(x) | EK::Paren(x) => target(x, me, names),
                    _ => {}
                }
            }
            fn open(e: &Expr, own: &dyn Fn(&Expr) -> bool) -> bool {
                match &e.kind {
                    EK::Attr(b, _) if own(b) => false,
                    EK::Call(f, a) => {
                        let up = matches!(&f.kind, EK::Attr(_, n) if n.starts_with("__init__"));
                        !up && matches!(&f.kind, EK::Attr(b, _) if own(b)) || open(f, own) || a.iter().any(|a| !(up && own(&a.value)) && open(&a.value, own))
                    }
                    _ if own(e) => true,
                    _ => {
                        let mut r = false;
                        syntax::each_expr(e, &mut |x| r |= open(x, own));
                        r
                    }
                }
            }
            let (mut names, mut out) = (vec![], false);
            for s in b {
                match &s.kind {
                    SK::Assign(t, _) => t.iter().for_each(|t| target(t, me, &mut names)),
                    SK::AugAssign(t, ..) | SK::AnnAssign(t, ..) | SK::For { target: t, .. } => target(t, me, &mut names),
                    SK::With(items, _) => items.iter().filter_map(|i| i.1.as_ref()).for_each(|t| target(t, me, &mut names)),
                    _ => {}
                }
                let parts = std::cell::RefCell::new((vec![], false));
                syntax::each_part(s, &mut |e| if open(e, &own) { parts.borrow_mut().1 = true }, &mut |b| {
                    let (n, o) = stored(b, me);
                    let mut p = parts.borrow_mut();
                    p.0.extend(n);
                    p.1 |= o;
                });
                let (n, o) = parts.into_inner();
                names.extend(n);
                out |= o;
            }
            (names, out)
        }
        let mut born = HashSet::new();
        for c in 0..self.classes.len() {
            if self.modules[self.classes[c].module].is_std { continue }
            let def = self.classes[c].def.clone();
            let Some(m) = def.methods.iter().find(|m| m.name == "__init__") else { continue };
            let (Some(b), Some(me)) = (&m.body, m.params.first()) else { continue };
            let Some(at) = b.iter().position(goes_up) else { continue };
            let (names, open) = stored(&b[..=at], &me.name);
            born.extend(names);
            if open {
                for k in self.classes.iter().filter(|k| !self.modules[k.module].is_std) {
                    for m in &k.def.methods {
                        if let (Some(b), Some(me)) = (&m.body, m.params.first()) { born.extend(stored(b, &me.name).0) }
                    }
                }
            }
        }
        self.born = born;
    }
    pub fn at_birth(&self, f: &FieldInfo) -> bool { f.default.is_some() && self.born.contains(&f.name) && !self.modules[f.module].is_std }

    /// Fields with a default get it before the body of `__init__` runs.
    fn init_defaults(&mut self, fx: &mut Fx, has_self: bool) -> Res<Vec<TS>> {
        let (Some(ty), true) = (fx.init_of, has_self) else { return Ok(vec![]) };
        let ci = self.class_inst(ty)?;
        let first = match self.class_insts[ci].parent {
            Some(p) => match self.find_init(p)? {
                Some((o, ..)) => {
                    let oi = self.class_inst(o)?;
                    self.class_insts[oi].fields.len()
                }
                None => 0,
            },
            None => 0,
        };
        let env = self.class_env(ty);
        let mut out = vec![];
        for i in first..self.class_insts[ci].fields.len() {
            let f = self.class_insts[ci].fields[i].clone();
            if self.at_birth(&f) {
                fx.flow.assigned.insert(Var::F(i as u32));
                continue;
            }
            if let Some(d) = &f.default {
                let mut v = self.default_value(fx, d, f.module, &env, Some(f.ty), &format!("field '{}'", f.name))?;
                for (k, d, m) in self.changed_defaults(ty, &f.name) {
                    // a subclass that inherits this __init__ may have a default of its own
                    let sub = self.t.mk(TyK::Adt(k, vec![]));
                    self.late_classes.push(sub);
                    let own = self.default_value(fx, &d, m, &HashMap::new(), Some(f.ty), &format!("field '{}'", f.name))?;
                    let test = te(TX::IsInst(bx(self.local(fx, 0, f.span)), sub), BOOL, f.span);
                    v = te(TX::Cond(bx(test), bx(own), bx(v)), f.ty, f.span);
                }
                let place = te(TX::Field(bx(self.local(fx, 0, f.span)), i as u32, false), f.ty, f.span);
                out.push(TS { k: SX::Set(place, v), sp: f.span });
                fx.flow.assigned.insert(Var::F(i as u32));
            }
        }
        Ok(out)
    }

    /// Makes captured variables visible inside a nested function.
    fn enter_item(&mut self, fx: &mut Fx, it: u32) {
        let caps = self.items[it as usize].captures.clone();
        for (i, Capture { name: n, ty, cell, known, unsure, .. }) in caps.into_iter().enumerate() {
            let l = fx.locals.len() as LocalId;
            if let Some(k) = known {
                fx.known.insert(l, k);
            }
            let store = if cell { Store::EnvCell(i as u32) } else { Store::Env(i as u32) };
            fx.locals.push(Local { name: n.clone(), ty, store, sp: Span::default(), bits: 64, nonneg: false, writes: 0, flag: unsure });
            fx.names.insert(n, l);
            fx.decl_path.insert(l, vec![]);
            if unsure {
                fx.unsure.insert(l);
            } else {
                fx.flow.assigned.insert(Var::L(l));
            }
        }
    }

    pub fn declare(&mut self, fx: &mut Fx, name: &str, ty: Ty, sp: Span) -> LocalId {
        let nth = fx.number(name, sp);
        let l = fx.locals.len() as LocalId;
        // a struct, also one that lies in a tuple
        fn is_struct_(c: &Checker, t: Ty) -> bool {
            c.kind_of(t) == Some(ClassKind::Struct) || match c.t.k(t) {
                TyK::Opt(x) => is_struct_(c, *x),
                TyK::Tuple(v) => v.iter().any(|x| is_struct_(c, *x)),
                _ => false,
            }
        }
        let is_struct = |t: Ty| is_struct_(self, t);
        let store = if fx.cells.contains(name) || (fx.touched.contains(name) && is_struct(ty)) { Store::Cell } else { Store::Plain };
        let ty = match fx.overrides.get(&(name.to_string(), nth)) {
            Some(t) => *t,
            None => ty,
        };
        fx.locals.push(Local { name: name.to_string(), ty, store, sp, bits: 64, nonneg: false, writes: 0, flag: false });
        if self.t.open_var(ty).is_some() {
            fx.open_decl.insert(l);
        }
        fx.names.insert(name.to_string(), l);
        fx.decl_path.insert(l, fx.path.clone());
        fx.decl_of.insert(l, (name.to_string(), nth));
        l
    }
    /// A compiler-made local that user code cannot name.
    pub fn temp(&mut self, fx: &mut Fx, ty: Ty, sp: Span) -> LocalId {
        let n = self.fresh("t");
        let l = self.declare(fx, &n, ty, sp);
        fx.flow.assigned.insert(Var::L(l));
        l
    }
    /// Evaluates to the same value no matter what runs in between.
    pub fn settled(&self, fx: &Fx, e: &TE) -> bool {
        match &e.k {
            // (`f(b=x, a=(x := 5))` passes the old x)
            TX::Local(l) => matches!(fx.locals[*l as usize].store, Store::Plain | Store::Env(_)) && !fx.walrus.contains(&fx.locals[*l as usize].name),
            TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bool(_) | TX::None => true,
            TX::Neg(x) | TX::Num(x) => self.settled(fx, x),
            _ => false,
        }
    }
    pub fn local(&self, fx: &Fx, l: LocalId, sp: Span) -> TE {
        te(TX::Local(l), fx.locals[l as usize].ty, sp)
    }

    // ---------------------------------------------------------------- module initialisers

    pub fn check_module(&mut self, m: ModId, entry: bool) -> Res<()> {
        let stmts = self.modules[m].stmts.clone();
        let span = Span { file: self.modules[m].file, line: 1, col: 1, len: 1 };
        let mut overrides = HashMap::new();
        let (mut learn, mut taught, first_counter, mut unknown) = (false, None::<Error>, self.counter, vec![]);
        // (a Python program that does not call its main() does not want it to run)
        let asked_before = self.asked.len();
        let calls_main = entry && !crate::diag::source_path(self.modules[m].file).ends_with(".py") && matches!(self.modules[m].names.get("main"), Some(Sym::Func(f)) if f.params.is_empty())
            && !stmts.iter().any(|s| syntax::mentions_call(s, "main"));
        for _ in 0..40 {
            self.asked.truncate(asked_before);
            self.enter_place(m as u64 + 1);
            let def = Rc::new(FuncDef {
                name: format!("<module {}>", self.modules[m].name), tparams: vec![], params: vec![], ret: None, body: None, decorators: vec![],
                is_gen: false, is_lambda: false, ext: None, span,
            });
            let id = self.insts.len() as InstId;
            self.insts.push(Inst {
                def, module: m, self_ty: None, item: None, tparams: HashMap::new(), params: vec![], ret: UNIT, done: true, body: Body::default(),
                is_gen: false, name: if entry { "<main>".into() } else { format!("<module {}>", self.modules[m].name) }, ret_used: false, from: None, raises: false, known: vec![], asked: vec![], blind: false, seen_as: String::new(),
            });
            let mut fx = self.new_fx(id);
            fx.is_module = true;
            fx.cells = syntax::comp_cells(&stmts);
            syntax::walruses_in(&stmts, &mut |n| _ = fx.walrus.insert(n.to_string()));
            syntax::deletes(&stmts, &mut |n| _ = fx.deletes.insert(n.to_string()));
            fx.overrides = std::mem::take(&mut overrides);
            fx.learn = learn;
            self.counter = first_counter;
            let (first_global, first_virt) = (self.globals.len(), self.virts.len());
            self.retyped.clear();
            let mut r = self.block(&mut fx, &stmts);
            let mut again = false;
            if !self.retyped.is_empty() {
                fx.overrides.extend(self.retyped.drain(..));
                fx.restart = true;
                learn = false;
            }
            if learn {
                learn = false;
                for (g, (_, nth)) in sorted(&fx.open_globals).iter().filter_map(|g| fx.global_decl.get_key_value(g)) {
                    let t = self.t.settle(self.globals[*g as usize].ty);
                    if self.t.open_var(t).is_none() && !self.t.has_item(t) {
                        let key = (self.globals[*g as usize].name.clone(), *nth);
                        again |= fx.overrides.insert(key, t) != Some(t);
                    }
                }
                // in the order of the program: settling a type gives it its number, and the C code follows the numbers
                for l in &sorted(&fx.open_decl) {
                    let t = self.t.settle(fx.locals[*l as usize].ty);
                    if let (None, Some(d)) = (self.t.open_var(t), fx.decl_of.get(l)) {
                        fx.overrides.insert(d.clone(), t);
                    }
                }
                again |= self.became_known(&unknown);
                if !again {
                    return Err(taught.unwrap());
                }
            } else if let (Err(e), false, None) = (&r, fx.restart, &taught) {
                if e.infer {
                    taught = Some(e.clone());
                    learn = true;
                    unknown = self.unknown_fields();
                    again = true;
                }
            }
            if fx.restart || again {
                let used = fx.restart && !again && self.globals[first_global..].iter().any(|g| g.used_in_fn && fx.overrides.keys().any(|k| k.0 == g.name));
                let mut told = false;
                let mut found: Vec<((String, u32), Ty)> = fx.overrides.clone().into_iter().collect();
                found.sort();
                for ((n, nth), t) in found {
                    if used && self.globals[first_global..].iter().any(|g| g.name == n && g.nth == nth && !g.fixed) {
                        // functions already saw the old type: check the whole program again
                        told |= self.note_type(widen::Spot::Global(m, n, nth), t)?;
                    }
                }
                if told {
                    return err(span, "restart");
                }
                if used {
                    // Functions already saw the old type of some global: ask for an annotation instead of guessing.
                    let ((n, _), t) = fx.overrides.iter().min().map(|(k, v)| (k.clone(), *v)).unwrap();
                    let ty = self.t.show(t);
                    let sp = self.globals.iter().rev().find(|g| g.name == n && g.module == m).map(|g| g.span).unwrap_or(span);
                    return Err(Error::new(sp, format!("global '{n}' is assigned values of different types"))
                        .hint(format!("annotate it where it is first assigned: '{n}: {ty} = ...'")));
                }
                overrides = fx.overrides;
                self.modules[m].names.retain(|_, s| !matches!(s, Sym::Global(_)));
                self.insts.truncate(id as usize + 1);
                self.forget(id + 1, first_virt);
                self.pending_tests.retain(|t| t.2 != m);
                continue;
            }
            if let Ok(s) = &mut r {
                self.card_arrays(&fx, s)?;
            }
            if let Ok(s) = &mut r {
                if calls_main {
                    let call = mk_expr(EK::Call(Box::new(name_expr("main", span)), vec![]), span);
                    let e = self.expr(&mut fx, &call, None)?;
                    s.push(TS { k: SX::Expr(e), sp: span });
                }
            }
            let mut stmts = r?;
            self.fuse_arrays(&fx, &mut stmts)?;
            self.sync_globals(&fx);
            self.insts[id as usize].body = Body { locals: fx.locals, params: vec![], stmts };
            self.inits.push(id);
            return Ok(());
        }
        err(span, "cannot settle the types of this module's variables; add annotations")
    }
}
