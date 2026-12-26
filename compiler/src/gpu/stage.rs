//! `@vertex` and `@fragment` functions: what goes in and comes out, and the names that the program sees from outside.
//!
//!     struct Vertex: ...                         each field an attribute with the name of the field
//!     @vertex
//!     def scene(v: Vertex, camera: mat4) -> Varying       the other parameters are uniforms with the name of the parameter
//!     @fragment
//!     def lit(v: Varying, sun: vec3) -> vec4
//!
//! The fields of Varying go from the vertices to the pixels; `position` is the place on the screen.
use super::kir::*;
use super::lower::{Host, Loc, Lower, Val};
use crate::ast::ClassKind;
use crate::check::te;
use crate::diag::{err, Error, Res, Span};
use crate::tast::*;
use crate::types::{IntK, Ty, TyK, UNIT};
use std::rc::Rc;

/// A type of the shading language
#[derive(Clone, Debug, PartialEq)]
pub enum Nat {
    One(KT),
    Vec(KT, usize),
    /// Columns, rows
    Mat(usize, usize),
    Struct(String, Vec<(String, Nat)>),
}
impl Nat {
    fn scalar(t: KT, inside: bool) -> &'static str {
        match t {
            KT::Bool => if inside { "uint" } else { "bool" },
            KT::F32 | KT::F64 => "float",
            KT::Int(k) if k.signed() => "int",
            KT::Int(_) => "uint",
        }
    }
    /// Its name; `inside`: for what goes from one shader to the next, where there are no truth values
    pub fn name(&self, inside: bool) -> String {
        match self {
            Nat::One(t) => Nat::scalar(*t, inside).into(),
            Nat::Vec(t, n) => format!("{}vec{n}", match Nat::scalar(*t, inside) { "int" => "i", "uint" => "u", "bool" => "b", _ => "" }),
            Nat::Mat(c, r) => if c == r { format!("mat{c}") } else { format!("mat{c}x{r}") },
            Nat::Struct(n, _) => n.clone(),
        }
    }
    /// The numbers in it, in the order of the fields, with the text that stands for each
    fn numbers(&self, at: &str, inside: bool, out: &mut Vec<(String, KT)>) {
        let one = |s: String, t: KT| match t {
            KT::Bool if inside => format!("({s} != 0u)"),
            KT::Int(k) if !k.signed() && k.bits() < 32 => format!("int({s})"),
            _ => s,
        };
        match self {
            Nat::One(t) => out.push((one(at.to_string(), *t), *t)),
            Nat::Vec(t, n) => (0..*n).for_each(|i| out.push((one(format!("{at}.{}", &"xyzw"[i..i + 1]), *t), *t))),
            Nat::Mat(c, r) => (0..*c).for_each(|i| Nat::Vec(KT::F32, *r).numbers(&format!("{at}[{i}]"), inside, out)),
            Nat::Struct(_, v) => v.iter().for_each(|(n, x)| x.numbers(&format!("{at}.{n}"), inside, out)),
        }
    }
    fn whole(&self) -> bool {
        match self {
            Nat::One(t) | Nat::Vec(t, _) => !t.is_float(),
            Nat::Mat(..) => false,
            Nat::Struct(_, v) => v.iter().any(|x| x.1.whole()),
        }
    }
    fn long(&self) -> bool {
        match self {
            Nat::One(t) | Nat::Vec(t, _) => *t == KT::Int(IntK::U64),
            Nat::Mat(..) => false,
            Nat::Struct(_, v) => v.iter().any(|x| x.1.long()),
        }
    }
}

/// Words that the shading language keeps for itself, and functions that the texts use
const TAKEN: &[&str] = &[
    "active", "attribute", "binding", "bool", "break", "buffer", "case", "cast", "centroid", "class", "coherent", "common", "const", "continue", "default", "discard", "do", "double", "else", "enum", "extern",
    "external", "false", "filter", "fixed", "flat", "float", "for", "goto", "half", "highp", "if", "in", "inline", "inout", "input", "int", "interface", "invariant", "layout", "long", "lowp", "mediump",
    "namespace", "noinline", "noperspective", "out", "output", "packed", "partition", "patch", "precise", "precision", "public", "readonly", "resource", "restrict", "return", "sample", "shared", "short", "sizeof",
    "smooth", "static", "struct", "subroutine", "superp", "switch", "template", "this", "true", "typedef", "uint", "uniform", "union", "unsigned", "using", "varying", "void", "volatile", "while", "writeonly",
    "texture", "textureLod", "texelFetch", "textureSize", "main", "abs", "min", "max", "clamp", "mix", "floor", "ceil", "sqrt", "sin", "cos", "tan", "exp", "log", "pow", "round", "trunc", "fract", "step", "sign",
];

impl Lower<'_> {
    /// How a value looks in the shading language; None when it cannot go there
    pub fn natural(&mut self, t: Ty) -> Res<Option<Nat>> {
        let one = |k: KT| Ok(Some(Nat::One(k)));
        let fields: Vec<(String, Ty)> = match self.c.t.k(t).clone() {
            TyK::Int(k) => return one(KT::Int(k)),
            TyK::F32 => return one(KT::F32),
            TyK::F64 => return one(KT::F64),
            TyK::Bool => return one(KT::Bool),
            TyK::Tuple(v) => v.into_iter().map(|t| (String::new(), t)).collect(),
            TyK::Adt(d, _) => match self.c.class_def(d).kind {
                ClassKind::Struct => {
                    let i = self.c.class_inst(t)?;
                    self.c.class_insts[i].fields.iter().map(|f| (f.name.clone(), f.ty)).collect()
                }
                ClassKind::Enum if self.c.class_def(d).variants.iter().all(|v| v.fields.is_empty()) => return one(I32),
                _ => return Ok(None),
            },
            _ => return Ok(None),
        };
        let mut parts = vec![];
        for (n, t) in &fields {
            let Some(x) = self.natural(*t)? else { return Ok(None) };
            parts.push((n.clone(), x));
        }
        let (n, names) = (parts.len(), parts.iter().map(|p| p.0.as_str()).collect::<Vec<_>>().join(""));
        let tuple = matches!(self.c.t.k(t), TyK::Tuple(_));
        if (2..=4).contains(&n) {
            match &parts[0].1 {
                Nat::One(k) if parts.iter().all(|p| p.1 == Nat::One(*k)) && (tuple || "xyzw".starts_with(&names) || "rgba".starts_with(&names)) => return Ok(Some(Nat::Vec(*k, n))),
                Nat::Vec(KT::F32, r) if parts.iter().all(|p| p.1 == Nat::Vec(KT::F32, *r)) && "c0c1c2c3".starts_with(&names) => return Ok(Some(Nat::Mat(n, *r))),
                _ => {}
            }
        }
        if tuple {
            return Ok(None);
        }
        Ok(Some(Nat::Struct(self.c.t.show(t).chars().map(|c| if c.is_ascii_alphanumeric() { c } else { '_' }).collect::<String>().trim_matches('_').to_string(), parts)))
    }

    fn part_of(&mut self, t: Ty, what: &str, sp: Span) -> Res<Nat> {
        let shown = self.c.t.show(t);
        match self.natural(t)? {
            Some(n) if n.long() => Err(Error::new(sp, format!("{what} contains a u64, which shaders do not take")).hint("declare it as u32")),
            Some(n) => Ok(n),
            None => Err(Error::new(sp, format!("{what} cannot have the type {shown}")).hint("numbers, vectors and matrices of glm, and structs of them can; lists of them can be parameters, too")),
        }
    }
    fn free_name(&self, n: &str, sp: Span) -> Res<()> {
        // (x_1_ is how the texts call their variables)
        if TAKEN.contains(&n) || n.starts_with("gl_") || n.contains("__") || n.trim_end_matches('_').ends_with(|c: char| c.is_ascii_digit()) && n.ends_with('_') || !n.is_ascii() {
            return Err(Error::new(sp, format!("'{n}' cannot be the name of an attribute or a uniform: the shading language uses it itself")).hint("choose another name"));
        }
        Ok(())
    }
    /// A value whose numbers are texts of the shading language
    fn given(&mut self, n: &Nat, at: &str, inside: bool, t: Ty, sp: Span) -> Res<Val> {
        let mut v = vec![];
        n.numbers(at, inside, &mut v);
        let mut v = v.into_iter();
        self.dress(t, &mut v, sp)
    }
    /// The numbers in the shape of a type
    pub fn dress(&mut self, t: Ty, v: &mut dyn Iterator<Item = (String, KT)>, sp: Span) -> Res<Val> {
        if let Some(parts) = self.parts_of(t)? {
            return Ok(Val::Parts(parts.into_iter().map(|t| self.dress(t, v, sp)).collect::<Res<_>>()?));
        }
        let (s, k) = v.next().expect("a number for every field");
        Ok(Val::Num(self.word(s.clone(), Source::Text(s.clone()), k, &s, sp)))
    }
    pub fn numbers_of(v: &Val, out: &mut Vec<E>) {
        match v {
            Val::Num(e) => out.push(e.clone()),
            Val::Parts(p) => p.iter().for_each(|x| Lower::numbers_of(x, out)),
            _ => {}
        }
    }

    pub fn vertex_layout(&mut self, t: Ty, sp: Span) -> Res<(String, String)> {
        let shown = self.c.t.show(t);
        let (Some(fields), Some((size, ..))) = (self.fields_of(t)?, self.layout(t)?) else {
            return Err(Error::new(sp, format!("the vertices must be structs of numbers, vectors and matrices, not {shown}")));
        };
        let (mut out, mut names, mut at) = (vec![], vec![], 0);
        for (name, ft) in fields {
            let Some((bytes, align, leaves)) = self.layout(ft)? else { return err(sp, format!("the field '{name}' of {shown} cannot be an attribute")) };
            let start = (at + align - 1) / align * align;
            if start > at {
                out.push(format!("{}x1", start - at));
            }
            let kind = leaves[0].t;
            if leaves.iter().enumerate().any(|(i, l)| l.t != kind || l.at != i as u32 * kind.size()) {
                return err(sp, format!("the field '{name}' of {shown} must be a number, a vector or a matrix"));
            }
            let letter = match kind { KT::F32 | KT::F64 => "f", KT::Int(k) if k.signed() => "i", _ => "u" };
            if matches!(kind, KT::Int(k) if k.bits() == 64) {
                return Err(Error::new(sp, format!("the field '{name}' of {shown} has 64 bits, which a vertex cannot have")).hint("declare it as i32 or u32"));
            }
            out.push(format!("{}{letter}{}", leaves.len(), kind.size()));
            names.push(name);
            at = start + bytes;
        }
        if size > at {
            out.push(format!("{}x1", size - at));
        }
        Ok((out.join(" "), names.join(" ")))
    }

    /// Translates a whole function
    pub fn whole(mut self, inst: InstId) -> Res<Kernel> {
        let stage = self.k.stage;
        let (def, ret) = (self.c.insts[inst as usize].def.clone(), self.c.insts[inst as usize].ret);
        let locals: Vec<Ty> = {
            let b = &self.c.insts[inst as usize].body;
            b.params.iter().map(|l| b.locals[*l as usize].ty).collect()
        };
        let word = if stage == Stage::Vertex { "@vertex" } else { "@fragment" };
        let sp = def.span;
        let mut args = vec![];
        let mut names: Vec<String> = vec![]; // of attributes and uniforms
        for (i, (p, t)) in def.params.iter().zip(locals).enumerate() {
            let host = |key: String| Loc::Val(Val::Host(Rc::new(Host { e: te(TX::Local(i as u32), t, p.span), key })));
            let list = matches!(self.c.t.k(t), TyK::List(_)) || self.is_array(t);
            // what comes from the vertex buffer, or from the vertices of the triangle; not the parameters after a '*'
            if i == 0 && p.only != 2 && !list && self.texture_kind(t).is_none() {
                if let Some(fields) = self.fields_of(t)? {
                    let mut parts = vec![];
                    for (name, ft) in fields {
                        let n = self.part_of(ft, &format!("the field '{name}' of the first parameter"), p.span)?;
                        if let Nat::Struct(..) = n {
                            return err(p.span, format!("the field '{name}' of the first parameter must be a number, a vector or a matrix"));
                        }
                        let text = match (stage, name.as_str()) {
                            (Stage::Fragment, "position") => "gl_FragCoord".to_string(),
                            (Stage::Fragment, _) => {
                                self.k.decl.push(format!("{}in {} v_{name};", if n.whole() { "flat " } else { "" }, n.name(true)));
                                format!("v_{name}")
                            }
                            _ => {
                                self.free_name(&name, p.span)?;
                                self.k.decl.push(format!("in {} {name};", n.name(true)));
                                names.push(name.clone());
                                name.clone()
                            }
                        };
                        parts.push(self.given(&n, &text, true, ft, p.span)?);
                    }
                    args.push(Loc::Val(Val::Parts(parts)));
                    continue;
                }
                if stage == Stage::Vertex {
                    // a single attribute
                    self.free_name(&p.name, p.span)?;
                    let n = self.part_of(t, "the first parameter", p.span)?;
                    self.k.decl.push(format!("in {} {};", n.name(true), p.name));
                    names.push(p.name.clone());
                    args.push(Loc::Val(self.given(&n, &p.name, true, t, p.span)?));
                    continue;
                }
            }
            if !list {
                self.free_name(&p.name, p.span)?;
            }
            if names.contains(&p.name) {
                return err(p.span, format!("'{}' is a field of the vertex and a parameter: one of them needs another name", p.name));
            }
            names.push(p.name.clone());
            if list {
                if self.is_array(t) && !matches!(self.c.t.k(t), TyK::Adt(_, a) if matches!(self.c.t.k(a[1]), TyK::Tuple(v) if v.len() == 1)) {
                    return Err(Error::new(p.span, "a shader takes arrays with one dimension").hint("hand over the width, and use the index y * width + x"));
                }
                args.push(host(format!("u{}", p.name)));
                continue;
            }
            if let Some(kind) = self.texture_kind(t) {
                self.k.decl.push(format!("uniform {kind} {};", p.name));
                self.k.textures.push(p.name.clone());
                args.push(host(format!("t{}", self.k.textures.len() - 1)));
                continue;
            }
            let n = self.part_of(t, &format!("the parameter '{}' of a shader", p.name), p.span)?;
            self.declare(&n);
            self.k.decl.push(format!("uniform {} {};", n.name(false), p.name));
            args.push(Loc::Val(self.given(&n, &p.name, false, t, p.span)?));
        }
        let (v, _) = self.inline(inst, args, vec![], sp)?;
        self.leave(v, ret, word, sp)?;
        self.finish();
        Ok(self.k)
    }
    /// The definition of a struct, after those that it contains
    fn declare(&mut self, n: &Nat) {
        let Nat::Struct(name, fields) = n else { return };
        fields.iter().for_each(|f| self.declare(&f.1));
        let text = format!("struct {name} {{ {} }};", fields.iter().map(|(f, n)| format!("{} {f};", n.name(false))).collect::<Vec<_>>().join(" "));
        if !self.k.decl.contains(&text) {
            self.k.decl.push(text);
        }
    }

    /// The result of the function goes to the next stage, or into the picture.
    fn leave(&mut self, v: Val, ret: Ty, word: &str, sp: Span) -> Res<()> {
        let vertex = self.k.stage == Stage::Vertex;
        let fields = self.fields_of(ret)?;
        let v = self.keep(v);
        let put = |c: &mut Self, name: String, n: &Nat, v: &Val| {
            let mut e = vec![];
            Lower::numbers_of(v, &mut e);
            // truth values become numbers
            let e: Vec<E> = e.into_iter().map(|x| if x.t == KT::Bool { super::lower::num(U32, x, sp) } else { x }).collect();
            c.push(KS::Out(name, n.name(true), e));
        };
        let Some(fields) = fields else {
            if vertex || self.c.t.sh(ret) == UNIT {
                if !vertex {
                    return Err(Error::new(sp, "a @fragment function returns the color of the pixel").hint("-> vec4: red, green, blue and alpha from 0 to 1"));
                }
                return Err(Error::new(sp, "a @vertex function returns a struct whose field 'position' is a vec4: the place on the screen").hint("struct Varying:\n      position: vec4\n      color: vec3"));
            }
            let n = self.part_of(ret, "the result of a @fragment function", sp)?;
            self.k.decl.push(format!("layout(location = 0) out {} f_color;", n.name(true)));
            put(self, "f_color".into(), &n, &v);
            return Ok(());
        };
        let Val::Parts(parts) = v else { return err(sp, format!("this {word} function must return a new struct")) };
        let (mut place, mut slot) = (false, 0);
        for ((name, t), v) in fields.into_iter().zip(parts) {
            let n = self.part_of(t, &format!("the field '{name}' of the result"), sp)?;
            if matches!(n, Nat::Struct(..)) {
                return err(sp, format!("the field '{name}' of the result must be a number, a vector or a matrix"));
            }
            match (vertex, name.as_str()) {
                (true, "position") => {
                    if n != Nat::Vec(KT::F32, 4) {
                        return Err(Error::new(sp, "the field 'position' of the result must be a vec4").hint("camera * vec4(p, 1)"));
                    }
                    place = true;
                    put(self, "gl_Position".into(), &n, &v);
                }
                (true, "point_size") => put(self, "gl_PointSize".into(), &n, &v),
                (true, _) => {
                    self.k.decl.push(format!("{}out {} v_{name};", if n.whole() { "flat " } else { "" }, n.name(true)));
                    put(self, format!("v_{name}"), &n, &v);
                }
                (_, "depth") => put(self, "gl_FragDepth".into(), &n, &v),
                _ => {
                    self.k.decl.push(format!("layout(location = {slot}) out {} f_{name};", n.name(true)));
                    slot += 1;
                    put(self, format!("f_{name}"), &n, &v);
                }
            }
        }
        if vertex && !place {
            return Err(Error::new(sp, "the result of a @vertex function needs the field 'position', a vec4: the place on the screen"));
        }
        Ok(())
    }

    /// Names and types of the fields of a struct that is not a vector
    fn fields_of(&mut self, t: Ty) -> Res<Option<Vec<(String, Ty)>>> {
        if !matches!(self.natural(t)?, Some(Nat::Struct(..))) {
            return Ok(None);
        }
        let i = self.c.class_inst(t)?;
        Ok(Some(self.c.class_insts[i].fields.iter().map(|f| (f.name.clone(), f.ty)).collect()))
    }
}

/// Does the result of a @vertex function fit the @fragment function? Both are given by their declarations.
pub fn fits(v: &Kernel, f: &Kernel) -> Res<()> {
    let split = |d: &str| d.trim_end_matches(';').rsplit_once(' ').map(|(t, n)| (t.to_string(), n.to_string())).unwrap_or_default();
    let shown = |t: &str| t.trim_start_matches("flat ").trim_start_matches("in ").trim_start_matches("out ").trim_start_matches("uniform ").to_string();
    for d in &f.decl {
        let (t, n) = split(d);
        if let Some(want) = t.strip_prefix("in ").or(t.strip_prefix("flat in ")) {
            let have = v.decl.iter().map(|d| split(d)).find(|x| x.1 == n && (x.0.starts_with("out ") || x.0.starts_with("flat out ")));
            let field = n.trim_start_matches("v_");
            match have {
                None => return Err(Error::new(f.sp, format!("'{}' reads the field '{field}', which '{}' does not hand on", f.name, v.name)).note("the @vertex function is here", v.sp)),
                Some((h, _)) if shown(&h) != want => {
                    return Err(Error::new(f.sp, format!("the field '{field}' is a {want} for '{}', but '{}' makes a {}", f.name, v.name, shown(&h))).note("the @vertex function is here", v.sp));
                }
                _ => {}
            }
        } else if t.starts_with("uniform ") {
            if let Some((h, _)) = v.decl.iter().map(|d| split(d)).find(|x| x.1 == n && x.0.starts_with("uniform ") && x.0 != t) {
                return Err(Error::new(f.sp, format!("the parameter '{n}' is a {} for '{}' and a {} for '{}'", shown(&t), f.name, shown(&h), v.name)).hint("both functions of a program share their uniforms: use another name"));
            }
        }
    }
    Ok(())
}
