//! Untyped syntax tree. Function and class definitions are shared (`Rc`) because one definition can be
//! type-checked many times, once per instantiation.
use crate::diag::Span;
use std::rc::Rc;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum BinOp {
    Add, Sub, Mul, Div, FloorDiv, Mod, Pow, WAdd, WSub, WMul, And, Or, Xor, Shl, Shr, MatMul,
    /// `x = min(x, y)` where parallel loops collect results; no source text has them as operators
    Min, Max,
}
impl BinOp {
    pub fn symbol(self) -> &'static str {
        use BinOp::*;
        match self {
            Add => "+", Sub => "-", Mul => "*", Div => "/", FloorDiv => "//", Mod => "%", Pow => "**", WAdd => "+%",
            WSub => "-%", WMul => "*%", And => "&", Or => "|", Xor => "^", Shl => "<<", Shr => ">>", MatMul => "@",
            Min => "min", Max => "max",
        }
    }
    /// The dunder name without underscores, e.g. `add` for `__add__`.
    pub fn dunder(self) -> &'static str {
        use BinOp::*;
        match self {
            Add => "add", Sub => "sub", Mul => "mul", Div => "truediv", FloorDiv => "floordiv", Mod => "mod", Pow => "pow",
            WAdd => "wadd", WSub => "wsub", WMul => "wmul", And => "and", Or => "or", Xor => "xor", Shl => "lshift",
            Shr => "rshift", MatMul => "matmul", Min => "min", Max => "max",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum CmpOp { Eq, Ne, Lt, Le, Gt, Ge, In, NotIn, Is, IsNot }
impl CmpOp {
    /// The operator with swapped operands: a < b is b > a.
    pub fn flip(self) -> CmpOp {
        match self {
            CmpOp::Lt => CmpOp::Gt,
            CmpOp::Le => CmpOp::Ge,
            CmpOp::Gt => CmpOp::Lt,
            CmpOp::Ge => CmpOp::Le,
            x => x,
        }
    }
    pub fn symbol(self) -> &'static str {
        use CmpOp::*;
        match self {
            Eq => "==", Ne => "!=", Lt => "<", Le => "<=", Gt => ">", Ge => ">=", In => "in", NotIn => "not in", Is => "is",
            IsNot => "is not",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UnOp { Neg, Pos, Inv }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CompKind { List, Set, Dict, Gen }

#[derive(Clone, Debug)]
pub struct CompFor {
    pub target: Expr,
    pub iter: Expr,
    pub ifs: Vec<Expr>,
}

#[derive(Clone, Debug)]
pub enum FPart {
    Lit(String),
    Expr { e: Expr, conv: u8, spec: Vec<FPart> },
}

#[derive(Clone, Debug)]
pub struct Arg {
    pub name: Option<String>,
    pub star: bool,
    pub value: Expr,
}

#[derive(Clone, Debug)]
pub struct Expr {
    pub kind: EK,
    pub span: Span,
}

#[derive(Clone, Debug)]
pub enum EK {
    Int(u64),
    Float(f64),
    Str(String),
    Bytes(Vec<u8>),
    FStr(Vec<FPart>),
    Bool(bool),
    None,
    Name(String),
    List(Vec<Expr>),
    Tuple(Vec<Expr>),
    Set(Vec<Expr>),
    Dict(Vec<(Expr, Expr)>),
    Comp { kind: CompKind, elt: Box<Expr>, val: Option<Box<Expr>>, clauses: Vec<CompFor>, parallel: bool },
    Un(UnOp, Box<Expr>),
    Not(Box<Expr>),
    Bin(BinOp, Box<Expr>, Box<Expr>),
    And(Box<Expr>, Box<Expr>),
    Or(Box<Expr>, Box<Expr>),
    Cmp(Box<Expr>, Vec<(CmpOp, Expr)>),
    Call(Box<Expr>, Vec<Arg>),
    Attr(Box<Expr>, String),
    /// `x?.name`
    SafeAttr(Box<Expr>, String),
    Index(Box<Expr>, Box<Expr>),
    Slice(Box<Expr>, Option<Box<Expr>>, Option<Box<Expr>>, Option<Box<Expr>>),
    Cond(Box<Expr>, Box<Expr>, Box<Expr>),
    Lambda(Rc<FuncDef>),
    Unwrap(Box<Expr>),
    Coalesce(Box<Expr>, Box<Expr>),
    Walrus(String, Box<Expr>),
    Spawn(Box<Expr>),
    Star(Box<Expr>),
    /// A parenthesised tuple inside `[...]`: one type argument or key, not several.
    Paren(Box<Expr>),
    /// A type written where an expression is expected, e.g. `Stack[int?]()`.
    Type(Box<TypeExpr>),
}

#[derive(Clone, Debug)]
pub struct TypeExpr {
    pub kind: TK,
    pub span: Span,
}
#[derive(Clone, Debug)]
pub enum TK {
    /// Possibly dotted name with type arguments.
    Name(String, Vec<TypeExpr>),
    Opt(Box<TypeExpr>),
    Fn(Vec<TypeExpr>, Box<TypeExpr>),
    Tuple(Vec<TypeExpr>),
}

#[derive(Clone, Debug)]
pub struct Param {
    pub name: String,
    pub ty: Option<TypeExpr>,
    pub default: Option<Expr>,
    pub star: bool,
    pub span: Span,
    /// 1: by position only (before '/'), 2: by name only (after '*'), 3: **kwargs (`star` is set, too)
    pub only: u8,
}
impl Param {
    pub fn marked(&self, word: &str) -> bool {
        matches!(&self.ty, Some(TypeExpr { kind: TK::Name(n, a), .. }) if n == word && a.is_empty())
    }
    /// `x: Literal` and `x: Items`: see check/literal.rs.
    pub fn literal(&self) -> bool {
        self.marked("Literal")
    }
    pub fn items(&self) -> bool {
        self.marked("Items")
    }
    /// One of these words instead of a type
    pub fn special(&self) -> bool {
        self.literal() || self.items() || self.marked("Expected") || self.marked("Keywords")
    }
    pub fn typed(&self) -> bool {
        self.ty.is_some() && !self.special()
    }
}

#[derive(Clone, Debug, Default)]
pub struct ExternInfo {
    pub header: Option<String>,
    pub link: Option<String>,
    /// Several threads may call it at the same time: what it keeps on the side of C is constant, or it puts the threads in order itself.
    pub threadsafe: bool,
    /// The parameters whose lists it writes into
    pub changes: Vec<String>,
    /// The functions that it is given are called when the main program has ended, and not before.
    pub at_exit: bool,
}

#[derive(Clone, Debug)]
pub struct FuncDef {
    pub name: String,
    pub tparams: Vec<String>,
    pub params: Vec<Param>,
    pub ret: Option<TypeExpr>,
    pub body: Option<Vec<Stmt>>,
    pub decorators: Vec<(String, Span)>,
    pub is_gen: bool,
    pub is_lambda: bool,
    pub ext: Option<ExternInfo>,
    pub span: Span,
}
impl FuncDef {
    pub fn has_decorator(&self, d: &str) -> bool {
        self.decorators.iter().any(|(n, _)| n == d)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ClassKind { Class, Struct, Trait, Enum }

/// What `field(...)` of a @dataclass says about a field.
#[derive(Clone, Copy, Debug)]
pub struct FieldOpts {
    /// A parameter of the constructor.
    pub init: bool,
    pub repr: bool,
    pub compare: bool,
    pub by_name: bool,
    /// The default value is made for each object: field(default_factory=...).
    pub each: bool,
}
impl Default for FieldOpts {
    fn default() -> FieldOpts {
        FieldOpts { init: true, repr: true, compare: true, by_name: false, each: false }
    }
}
/// The arguments of @dataclass.
#[derive(Clone, Copy, Debug)]
pub struct DataOpts {
    pub eq: bool,
    pub order: bool,
    pub frozen: bool,
    pub repr: bool,
    pub by_name: bool,
}

#[derive(Clone, Debug)]
pub struct Field {
    pub name: String,
    pub ty: Option<TypeExpr>,
    pub default: Option<Expr>,
    pub span: Span,
    pub opts: FieldOpts,
    /// ClassVar[T]: belongs to the class.
    pub shared: bool,
    /// Has an annotation, though perhaps one without a type, such as `list`.
    pub typed: bool,
}
#[derive(Clone, Debug)]
pub struct Variant {
    pub name: String,
    pub fields: Vec<(String, TypeExpr)>,
    pub span: Span,
}
#[derive(Clone, Debug)]
pub struct ClassDef {
    pub name: String,
    pub kind: ClassKind,
    pub tparams: Vec<String>,
    pub bases: Vec<TypeExpr>,
    pub fields: Vec<Field>,
    pub methods: Vec<Rc<FuncDef>>,
    pub variants: Vec<Variant>,
    pub span: Span,
    pub data: Option<DataOpts>,
    /// Made by namedtuple.
    pub named: bool,
    /// Values of the members of `class Color(Enum)`.
    pub values: Vec<Expr>,
    pub doc: Option<String>,
}
impl ClassDef {
    pub fn empty(name: String, kind: ClassKind, span: Span) -> ClassDef {
        ClassDef { name, kind, tparams: vec![], bases: vec![], fields: vec![], methods: vec![], variants: vec![], span, data: None, named: false, values: vec![], doc: None }
    }
}

#[derive(Clone, Debug)]
pub struct Pat {
    pub kind: PK,
    pub span: Span,
}
#[derive(Clone, Debug)]
pub enum PK {
    Wild,
    /// A capture, or a payload-less enum variant when the subject type has one of that name.
    Name(String),
    Lit(Expr),
    /// `Path.Name(args)`, `Name(args)` or a dotted constant (parens = false).
    Ctor { path: String, args: Vec<(Option<String>, Pat)>, parens: bool },
    Tuple(Vec<Pat>),
    /// `[a, b, *rest]`: patterns and the index and optional name of the star.
    List(Vec<Pat>, Option<(usize, Option<String>)>),
    Or(Vec<Pat>),
    As(Box<Pat>, String),
}
#[derive(Clone, Debug)]
pub struct Case {
    pub pat: Pat,
    pub guard: Option<Expr>,
    pub body: Vec<Stmt>,
}
#[derive(Clone, Debug)]
/// `py`: the caught exception is given to the body as a Python object, whatever it is.
pub struct Handler {
    pub py: bool,
    pub types: Vec<TypeExpr>,
    pub name: Option<String>,
    pub body: Vec<Stmt>,
    pub span: Span,
}

#[derive(Clone, Debug)]
pub struct Stmt {
    pub kind: SK,
    pub span: Span,
}
#[derive(Clone, Debug)]
pub enum SK {
    Expr(Expr),
    Assign(Vec<Expr>, Expr),
    AnnAssign(Expr, TypeExpr, Option<Expr>),
    AugAssign(Expr, BinOp, Expr),
    If(Expr, Vec<Stmt>, Vec<Stmt>),
    While(Expr, Vec<Stmt>, Vec<Stmt>),
    For { target: Expr, iter: Expr, body: Vec<Stmt>, orelse: Vec<Stmt>, parallel: bool },
    Break,
    Continue,
    Return(Option<Expr>),
    Pass,
    Raise(Option<Expr>),
    Try { body: Vec<Stmt>, handlers: Vec<Handler>, orelse: Vec<Stmt>, finally: Vec<Stmt> },
    With(Vec<(Expr, Option<Expr>)>, Vec<Stmt>),
    Match(Expr, Vec<Case>),
    Assert(Expr, Option<Expr>),
    Del(Vec<Expr>),
    Global(Vec<String>),
    Nonlocal(Vec<String>),
    Yield(Option<Expr>),
    YieldFrom(Expr),
    Def(Rc<FuncDef>),
    Class(Rc<ClassDef>),
    TypeAlias(String, Vec<String>, TypeExpr),
    Import(Vec<(String, Option<String>)>),
    FromImport(String, Vec<(String, Option<String>)>),
    Test(String, Rc<FuncDef>),
}
