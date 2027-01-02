//! Divides the C code of a big program into files that the C compiler works on at the same time and that the cache keeps one by one.
//!
//! The text of a file follows from the functions in it alone: what is numbered through the whole program (functions, types, texts, places
//! in the source) gets a name that is made from what it is. So a change in one function leaves most files as they were, and a library
//! function that two programs use in the same way may be compiled once.
//! All of this works on the finished C code. A name that it does not know stays as it is, which costs a file in the cache, no more.
use super::*;
use crate::check::ModId;
use std::collections::BTreeSet;
use std::rc::Rc;

/// Sizes count the identifiers in the code; gcc -O3 needs 0.1 to 0.2 ms for each.
struct Limits {
    /// Smaller programs stay in one piece.
    least: usize,
    /// Size of a file
    file: usize,
    /// What is called from one place only stays with its caller up to this size, together with what only it calls.
    part: usize,
    /// Functions up to this size are copied into every file that calls them, so that they can still be inlined.
    copy: usize,
    /// The same for functions without a loop, whose calls cost more in comparison with their work.
    copy_plain: usize,
}
const LIMITS: Limits = Limits { least: 7000, file: 4500, part: 3000, copy: 120, copy_plain: 400 };
/// For tests, with CYPRA_UNITS=2: as many files as possible
const TINY: Limits = Limits { least: 0, file: 200, part: 150, copy: 20, copy_plain: 40 };

pub struct File {
    pub text: String,
    /// Its name in the line tables, when it contains functions of the program itself
    pub own: Option<String>,
}
pub struct Units {
    pub files: Vec<File>,
    pub marks: Marks,
    /// The file with the tables of the program: types, places in the source, texts, global variables. It has no loops.
    pub tables: String,
}

/// The pieces of the generated program, in this order.
#[derive(Default)]
pub struct Parts {
    pub head: String,
    pub fwd: String,
    pub defs: String,
    pub data: String,
    pub globals: String,
    pub protos: String,
    pub containers: String,
    pub helpers: String,
    pub funcs: String,
    /// `cy_globals`, `cy_exc_tid` ...: everything that belongs to the tables only, except types and places.
    pub tables: String,
}

/// Tables of places in the source. Each name of a file or a function is written once: there are thousands of places.
#[derive(Default)]
pub struct Places {
    names: HashMap<String, usize>,
    pub texts: String,
    pub tables: String,
}
impl Places {
    pub fn table(&mut self, name: &str, g: &Gen, which: &[usize]) {
        writeln!(self.tables, "{name}[] = {{").unwrap();
        for i in which {
            let (s, f) = &g.locs[*i];
            let (file, func) = (self.name(&crate::diag::source_path(s.file)), self.name(f));
            writeln!(self.tables, "{{N{file},N{func},{},{}}},", s.line, s.col).unwrap();
        }
        self.tables += if which.is_empty() { "{0}};\n" } else { "};\n" };
    }
    fn name(&mut self, s: &str) -> usize {
        let n = self.names.len();
        if let Some(i) = self.names.get(s) {
            return *i;
        }
        writeln!(self.texts, "static const char N{n}[] = {};", c_str(s)).unwrap();
        self.names.insert(s.to_string(), n);
        n
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Kind {
    Func,
    /// Declaration of a function of the runtime or of a library
    Extern,
    Data,
    Type,
    /// The functions of a list, dict or set type: the template with its parameters
    Block,
}

struct Item<'a> {
    kind: Kind,
    name: &'a str,
    text: &'a str,
    words: Vec<(u32, u32)>,
    proto: &'a str,
    refs: Vec<usize>,
}

/// If a text or a comment starts at `i`: the place behind it.
pub fn quoted(b: &[u8], i: usize) -> Option<usize> {
    let q = b[i];
    if q == b'"' || q == b'\'' {
        let mut j = i + 1;
        while j < b.len() && b[j] != q {
            j += if b[j] == b'\\' { 2 } else { 1 };
        }
        return Some(j + 1);
    }
    if q == b'/' && b.get(i + 1) == Some(&b'/') {
        return Some(b[i..].iter().position(|c| *c == b'\n').map_or(b.len(), |n| i + n));
    }
    None
}

/// Top-level declarations and definitions.
pub fn declarations(text: &str) -> Vec<&str> {
    let b = text.as_bytes();
    let (mut out, mut i) = (vec![], 0);
    while i < b.len() {
        if b[i].is_ascii_whitespace() {
            i += 1;
            continue;
        }
        let (start, mut depth, mut value, mut body) = (i, 0, false, false);
        while i < b.len() {
            if let Some(j) = quoted(b, i) {
                i = j;
                continue;
            }
            match b[i] {
                b'(' | b'{' | b'[' => {
                    // the body of a function follows its parameters
                    body |= depth == 0 && b[i] == b'{' && !value && text[start..i].trim_end().ends_with(')');
                    depth += 1;
                }
                b')' | b'}' | b']' => depth -= 1,
                b'=' if depth == 0 => value = true,
                _ => {}
            }
            i += 1;
            if depth == 0 && (b[i - 1] == b';' || (b[i - 1] == b'}' && body)) {
                break;
            }
        }
        out.push(&text[start..i.min(b.len())]);
    }
    out
}

/// The text with other words in the place of some identifiers. Texts and comments stay: what stands there belongs to the program.
pub fn replaced<'a>(text: &str, new: impl Fn(&str) -> Option<&'a str>) -> String {
    let (mut out, mut from) = (String::with_capacity(text.len()), 0);
    for (a, b) in words(text) {
        if let Some(w) = new(&text[a as usize..b as usize]) {
            out += &text[from..a as usize];
            out += w;
            from = b as usize;
        }
    }
    out + &text[from..]
}
/// Places of all identifiers outside of texts and comments.
pub fn words(text: &str) -> Vec<(u32, u32)> {
    let b = text.as_bytes();
    let (mut out, mut i) = (vec![], 0);
    let part = |c: u8| c.is_ascii_alphanumeric() || c == b'_';
    while i < b.len() {
        if let Some(j) = quoted(b, i) {
            i = j;
        } else if part(b[i]) {
            let start = i;
            while i < b.len() && part(b[i]) {
                i += 1;
            }
            if !b[start].is_ascii_digit() {
                out.push((start as u32, i as u32));
            }
        } else {
            i += 1;
        }
    }
    out
}

/// The arguments of the call, or the parameters of the function, whose parenthesis opens at `at`.
pub fn arguments(text: &str, at: usize) -> Vec<&str> {
    let b = text.as_bytes();
    let (mut out, mut depth, mut i, mut start) = (vec![], 0, at, at + 1);
    while i < b.len() {
        if let Some(j) = quoted(b, i) {
            i = j;
            continue;
        }
        match b[i] {
            b'(' | b'{' | b'[' => depth += 1,
            b')' | b'}' | b']' => depth -= 1,
            _ => {}
        }
        if depth == 0 || (depth == 1 && b[i] == b',') {
            out.push(text[start..i].trim());
            start = i + 1;
        }
        if depth == 0 {
            break;
        }
        i += 1;
    }
    out
}

/// Is there an identifier that begins with one of these? Not in texts and comments, where names of the program stand, too.
pub fn mentions(code: &str, starts: &[&str]) -> bool {
    starts.iter().any(|s| code.contains(s)) && words(code).iter().any(|w| starts.iter().any(|s| code[w.0 as usize..w.1 as usize].starts_with(s)))
}

/// The name that a declaration declares.
pub fn declared(text: &str) -> &str {
    let b = text.as_bytes();
    let ws = words(text);
    let word = |w: &(u32, u32)| &text[w.0 as usize..w.1 as usize];
    if text.starts_with("struct ") || text.starts_with("typedef struct ") {
        return word(&ws[if b[0] == b't' { 2 } else { 1 }]);
    }
    let mut depth = 0;
    let mut at = 0;
    for w in &ws {
        for c in &b[at..w.0 as usize] {
            match c {
                b'(' => depth += 1,
                b')' => depth -= 1,
                _ => {}
            }
        }
        at = w.1 as usize;
        let next = b[at..].iter().find(|c| !c.is_ascii_whitespace());
        if depth == 0 && matches!(next, Some(b'(' | b'=' | b'[' | b';')) && word(w) != "__attribute__" {
            return word(w);
        }
    }
    &text[..0]
}

/// Short text for a hash, which can be part of a name.
pub fn short(text: &str) -> String {
    let mut n = u64::from_str_radix(&crate::driver::hash(&[text])[..16], 16).unwrap();
    let mut s = String::new();
    while n > 0 && s.len() < 12 {
        s.push(char::from_digit((n % 36) as u32, 36).unwrap());
        n /= 36;
    }
    s
}

/// Names that say what something is, the same in every program.
struct Names<'a> {
    c: &'a Checker,
    types: HashMap<Ty, Rc<str>>,
    /// Functions of the same name in one module are counted.
    defs: HashMap<usize, String>,
    done: HashMap<String, String>,
    taken: HashSet<String>,
    /// Name of a parallel loop's function: its place in the function that contains the loop.
    pars: HashMap<String, (String, usize)>,
    /// Texts of the program and functions that raise, by name: what they are.
    content: HashMap<String, String>,
    /// The numbers of the types without object headers
    bares: Vec<u32>,
}

impl Names<'_> {
    fn new(c: &Checker, bares: Vec<u32>) -> Names<'_> {
        let mut all: BTreeMap<(ModId, &str), Vec<(Span, usize)>> = BTreeMap::new();
        for (m, d) in c.insts.iter().map(|i| (i.module, &i.def)).chain(c.items.iter().map(|i| (i.module, &i.def))) {
            let v = all.entry((m, &d.name)).or_default();
            if !v.iter().any(|x| x.1 == Rc::as_ptr(d) as usize) {
                v.push((d.span, Rc::as_ptr(d) as usize));
            }
        }
        let mut defs = HashMap::new();
        for ((m, n), mut v) in all {
            v.sort_by_key(|x| (x.0.line, x.0.col));
            for (k, (_, d)) in v.into_iter().enumerate() {
                defs.insert(d, format!("{}.{n}/{k}", c.modules[m].name));
            }
        }
        Names { c, types: HashMap::new(), defs, done: HashMap::new(), taken: HashSet::new(), pars: HashMap::new(), content: HashMap::new(), bares }
    }

    fn ty(&mut self, t: Ty) -> Rc<str> {
        let t = self.c.t.sh(t);
        if let Some(s) = self.types.get(&t) {
            return s.clone();
        }
        self.types.insert(t, "...".into()); // a type that contains itself
        let list = |me: &mut Self, v: &[Ty]| v.iter().map(|x| me.ty(*x).to_string()).collect::<Vec<_>>().join(", ");
        let s: Rc<str> = match self.c.t.k(t).clone() {
            TyK::Adt(d, v) => format!("{}.{}[{}]", self.c.modules[self.c.classes[d as usize].module].name, self.c.classes[d as usize].def.name, list(self, &v)),
            TyK::Item(i) => self.item(i),
            k => {
                let children = self.c.t.children(t);
                if children.is_empty() { self.c.t.show(t) } else { format!("{:?}({})", std::mem::discriminant(&k), list(self, &children)) }
            }
        }.into();
        self.types.insert(t, s.clone());
        s
    }
    fn item(&mut self, i: u32) -> String {
        let x = &self.c.items[i as usize];
        let mut s = format!("item {}", self.defs[&(Rc::as_ptr(&x.def) as usize)]);
        for c in &x.captures {
            write!(s, " {}{}", if c.cell { "&" } else { "" }, self.ty(c.ty)).unwrap();
        }
        s + &self.args(&x.tparams)
    }
    fn args(&mut self, tparams: &HashMap<String, Ty>) -> String {
        let mut v: Vec<(&String, Ty)> = tparams.iter().map(|(n, t)| (n, *t)).collect();
        v.sort();
        v.into_iter().map(|(n, t)| format!(" {n}={}", self.ty(t))).collect()
    }
    fn inst(&mut self, i: InstId) -> String {
        let x = &self.c.insts[i as usize];
        let mut s = format!("{} {}", self.defs[&(Rc::as_ptr(&x.def) as usize)], x.name);
        for t in x.self_ty.iter().chain(&x.params) {
            write!(s, " {}", self.ty(*t)).unwrap();
        }
        if let Some(it) = x.item {
            s += &self.item(it);
        }
        s + &self.args(&x.tparams)
    }

    /// The new name for a name of the generator.
    fn of(&mut self, name: &str) -> String {
        if let Some(n) = self.done.get(name) {
            return n.clone();
        }
        let (kind, what, rest) = self.what(name).unwrap_or_default();
        let mut new = if kind.is_empty() { name.to_string() } else { format!("{kind}{}{rest}", short(&what)) };
        while !self.taken.insert(new.clone()) {
            new += "x"; // two things that cannot be told apart by their description
        }
        self.done.insert(name.to_string(), new.clone());
        new
    }
    fn what(&mut self, name: &str) -> Option<(String, String, String)> {
        let letters = name.bytes().take_while(|c| c.is_ascii_alphabetic() || *c == b'_').count();
        let (kind, tail) = name.split_at(letters);
        let digits = tail.bytes().take_while(|c| c.is_ascii_digit()).count();
        let (number, rest) = tail.split_at(digits);
        if let Some(s) = self.content.get(name) {
            let kind = if name.starts_with("KT") { "KT" } else { kind };
            return Some((kind.into(), s.clone(), String::new()));
        }
        if matches!(kind, "par" | "part" | "PC" | "PD" | "PS") {
            let (owner, k) = self.pars.get(&format!("par{number}")).or_else(|| self.pars.get(&format!("part{number}")))?.clone();
            return Some((kind.into(), format!("{} {k}", self.of(&owner)), rest.into()));
        }
        let n: u32 = number.parse().ok()?;
        let what = match kind {
            "fn" | "task" | "G" => {
                self.c.insts.get(n as usize)?;
                self.inst(n)
            }
            "th" | "Kth" => {
                let it: u32 = rest.strip_prefix('_')?.parse().ok()?;
                return Some((kind.into(), format!("{} {}", self.inst(n), self.item(it)), String::new()));
            }
            "V" => self.item(n),
            "virt" => {
                let v = self.c.virts.get(n as usize)?;
                let mut s = format!("{} {}", self.ty(v.recv), v.method);
                for p in &v.params {
                    write!(s, " {}", self.ty(*p)).unwrap();
                }
                s
            }
            "g" | "set_g" => {
                let g = self.c.globals.get(n as usize)?;
                format!("{}.{}", self.c.modules[g.module].name, g.name)
            }
            "SK" => {
                let k: u32 = rest.strip_prefix('_')?.parse().ok()?;
                return Some((kind.into(), format!("{} {}", self.ty(Ty(n)), self.ty(Ty(k))), String::new()));
            }
            "sr" | "ss" | "eq" | "less" | "hs" | "same" | "below" | "topy" | "ofpy" | "py" | "L" | "D" | "Z" | "T" | "O" | "I" | "C" | "B" | "UC" => self.ty(Ty(n)).to_string(),
            _ => return None,
        };
        Some((kind.into(), what, rest.into()))
    }
}

/// What one file takes from the rest of the program, in the order in which its functions mention it.
#[derive(Default)]
struct Needs {
    seen: HashSet<usize>,
    funcs: Vec<usize>,
    blocks: Vec<usize>,
    data: Vec<usize>,
    types: Vec<usize>,
    externs: Vec<usize>,
    /// Functions of other files
    foreign: Vec<usize>,
}

/// A table that `constant_data` has written
fn constant(x: &Item) -> bool { matches!(x.kind, Kind::Data) && x.name.starts_with("KT") }

struct Program<'a> {
    items: Vec<Item<'a>>,
    /// Functions, data and types by name
    index: HashMap<&'a str, usize>,
    blocks: HashMap<&'a str, usize>,
}

impl<'a> Program<'a> {
    fn read(p: &'a Parts) -> Program<'a> {
        let mut g = Program { items: vec![], index: HashMap::new(), blocks: HashMap::new() };
        for t in declarations(&p.fwd) {
            g.add(Kind::Type, declared(t), "", t);
        }
        for t in declarations(&p.defs) {
            let n = declared(t);
            match g.index.get(n) {
                Some(i) => g.items[*i].text = t,
                None => g.add(Kind::Type, n, t, ""),
            }
        }
        for t in [&p.data, &p.globals].into_iter().flat_map(|t| declarations(t)) {
            g.add(Kind::Data, declared(t), t, "");
        }
        for t in declarations(&p.protos) {
            if t.contains('=') { g.add(Kind::Data, declared(t), t, "") } else { g.add(Kind::Extern, declared(t), "", t) }
        }
        for t in [&p.helpers, &p.funcs].into_iter().flat_map(|t| declarations(t)) {
            let n = declared(t);
            match g.index.get(n) {
                Some(i) => {
                    g.items[*i].kind = Kind::Func;
                    g.items[*i].text = t;
                }
                None => g.add(Kind::Func, n, t, ""),
            }
        }
        let mut rest = &p.containers[..];
        while let Some(end) = rest.find("#include") {
            let end = rest[end..].find('\n').map_or(rest.len(), |n| end + n + 1);
            let text = &rest[..end];
            let name = text.split_whitespace().nth(2).unwrap_or("");
            g.blocks.insert(name, g.items.len());
            g.items.push(Item { kind: Kind::Block, name, text, words: vec![], proto: "", refs: vec![] });
            rest = &rest[end..];
        }
        for i in 0..g.items.len() {
            let text = if g.items[i].text.is_empty() { g.items[i].proto } else { g.items[i].text };
            let ws = words(text);
            let mut refs = vec![];
            let mut seen = HashSet::new();
            for w in &ws {
                for r in g.find(&text[w.0 as usize..w.1 as usize]) {
                    if r != i && seen.insert(r) {
                        refs.push(r);
                    }
                }
            }
            g.items[i].text = text;
            g.items[i].words = ws;
            g.items[i].refs = refs;
        }
        g
    }
    fn add(&mut self, kind: Kind, name: &'a str, text: &'a str, proto: &'a str) {
        self.index.insert(name, self.items.len());
        self.items.push(Item { kind, name, text, words: vec![], proto, refs: vec![] });
    }
    /// L12 in L12_push, SK3_4 in SK3_4_sort
    fn block(&self, w: &str) -> Option<(usize, usize)> {
        let mut at = 0;
        for _ in 0..2 {
            at += w[at..].find('_')?;
            if let Some(b) = self.blocks.get(&w[..at]) {
                return Some((*b, at));
            }
            at += 1;
        }
        None
    }
    fn find(&self, w: &str) -> Vec<usize> {
        match self.index.get(w) {
            Some(i) => vec![*i],
            None => self.block(w).into_iter().flat_map(|(b, at)| self.index.get(&w[..at]).copied().into_iter().chain([b])).collect(),
        }
    }
    /// The functions that function `i` calls, also through the functions of its containers.
    fn calls(&self, i: usize) -> Vec<usize> {
        let (mut out, mut seen) = (vec![], HashSet::from([i]));
        let mut todo: Vec<usize> = self.items[i].refs.iter().rev().copied().collect();
        while let Some(x) = todo.pop() {
            if !seen.insert(x) {
                continue;
            }
            match self.items[x].kind {
                Kind::Func => out.push(x),
                Kind::Block => todo.extend(self.items[x].refs.iter().rev()),
                _ => {}
            }
        }
        out
    }
    /// Types of the parameters and of the result of function `i`
    fn signature_types(&self, i: usize) -> Vec<usize> {
        let t = &self.items[i];
        let end = t.text.find('{').unwrap();
        let head = t.words.iter().take_while(|w| w.1 as usize <= end).filter_map(|w| self.index.get(&t.text[w.0 as usize..w.1 as usize]));
        head.copied().filter(|r| self.items[*r].kind == Kind::Type).collect()
    }
    /// Calls in function `i`, each with the number of loops around it.
    fn sites(&self, i: usize) -> Vec<(usize, u32)> {
        let t = &self.items[i];
        let b = t.text.as_bytes();
        // parentheses open, at which level each brace was opened, and whether it is the body of a loop
        let (mut out, mut open, mut braces, mut heads, mut depth, mut at) = (vec![], 0, vec![], vec![], 0, 0);
        for (x, y) in t.words.iter().map(|w| (w.0 as usize, w.1 as usize)).chain([(b.len(), b.len())]) {
            while at < x {
                if let Some(j) = quoted(b, at) {
                    at = j;
                    continue;
                }
                match b[at] {
                    b'(' => open += 1,
                    b')' => open -= 1,
                    b'{' => {
                        let body = heads.last() == Some(&open);
                        if body {
                            heads.pop();
                            depth += 1;
                        }
                        braces.push(body);
                    }
                    b'}' if braces.pop() == Some(true) => depth -= 1,
                    _ => {}
                }
                at += 1;
            }
            at = y;
            match &t.text[x..y] {
                "for" | "while" => heads.push(open),
                w => out.extend(self.index.get(w).filter(|f| **f != i && self.items[**f].kind == Kind::Func).map(|f| (*f, depth))),
            }
        }
        out
    }
    fn size(&self, i: usize) -> usize {
        self.items[i].words.len()
    }
}

/// Text with new names; `place` gives the new number of a place in the source.
fn renamed(p: &Program, names: &mut Names, text: &str, ws: &[(u32, u32)], ids: &[u32], place: &mut dyn FnMut(usize) -> usize) -> String {
    let mut o = String::with_capacity(text.len() + 100);
    let mut at = 0;
    for (a, b) in ws {
        let (a, b) = (*a as usize, *b as usize);
        let w = &text[a..b];
        let new = if p.index.contains_key(w) || p.blocks.contains_key(w) {
            names.of(w)
        } else if let Some((_, n)) = p.block(w) {
            names.of(&w[..n]) + &w[n..]
        } else if w == "LOC" && text[b..].starts_with('[') {
            let end = b + text[b..].find(']').unwrap();
            o.push_str(&text[at..b + 1]);
            write!(o, "{}", place(text[b + 1..end].parse().unwrap())).unwrap();
            at = end;
            continue;
        } else if let Some(n) = w.strip_prefix('Q').and_then(|n| n.parse::<usize>().ok()) {
            ids.get(n).map_or(w.to_string(), |n| n.to_string())
        } else if let Some(n) = w.strip_prefix('W').and_then(|n| n.parse::<usize>().ok()) {
            names.bares.get(n).map_or(w.to_string(), |n| n.to_string())
        } else {
            continue;
        };
        o.push_str(&text[at..a]);
        o.push_str(&new);
        at = b;
    }
    o.push_str(&text[at..]);
    o
}

/// Visible to the other files.
fn public(text: &str) -> &str {
    let t = text.strip_prefix("static ").unwrap_or(text);
    let t = t.strip_prefix("inline ").unwrap_or(t);
    t.strip_prefix(wide::FORCED).unwrap_or(t) // the other files cannot see its body
}

/// Numbers for the types of the program: a number depends on the type, hardly on the other types. The variants of an enum follow one
/// another, so that `match` can use a jump table. Returns them by the number that the generator used, and the size of the table.
fn type_numbers(rows: &[String], names: &mut Names) -> (Vec<u32>, u32) {
    let mut parts: BTreeMap<String, Vec<(u32, usize)>> = BTreeMap::new();
    for (i, r) in rows.iter().enumerate() {
        // { "name", kind, sizeof(C12_3) ...: variant 3
        let what = r.split_once("sizeof(").and_then(|x| x.1.split_once(')')).map_or("", |x| x.0);
        let show = r.split_once(", CY_").map_or("", |x| x.0);
        let variant = what.strip_prefix('C').and_then(|w| w.split_once('_')).and_then(|(t, v)| Some((t, v.parse::<u32>().ok()?)));
        match variant {
            Some((t, v)) => parts.entry(names.of(&format!("C{t}"))).or_default().push((v, i)),
            None => {
                let base = what.trim_end_matches(['*', ' ']);
                let mut key = format!("{} {show}", if base.starts_with(|c: char| c.is_ascii_uppercase()) { names.of(base) } else { base.to_string() });
                while parts.contains_key(&key) {
                    key += "x";
                }
                parts.insert(key, vec![(0, i)]);
            }
        }
    }
    let total: u32 = parts.values().map(|v| v.iter().map(|x| x.0).max().unwrap() + 1).sum();
    let room = (total * 4).next_power_of_two().max(256);
    let mut used = vec![false; room as usize + 1];
    let mut ids: Vec<u32> = (0..16 + rows.len() as u32).collect();
    // the long ones first: then there is always a gap for the next one
    let mut parts: Vec<(u32, String, Vec<(u32, usize)>)> = parts.into_iter().map(|(k, v)| (v.iter().map(|x| x.0).max().unwrap() + 1, k, v)).collect();
    parts.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(&b.1)));
    for (n, key, v) in parts {
        let mut at = (u64::from_str_radix(&crate::driver::hash(&[&key])[..15], 16).unwrap() % room as u64) as u32;
        while at + n > room || used[at as usize..(at + n) as usize].iter().any(|x| *x) {
            at = if at + n >= room { 0 } else { at + 1 };
        }
        used[at as usize..(at + n) as usize].fill(true);
        for (k, i) in v {
            ids[16 + i] = 16 + at + k;
        }
    }
    (ids, 16 + room)
}

/// Dominators of the graph from `next`, whose node 0 leads to all others: node by node the last one that every way passes.
fn dominators(next: &[Vec<usize>]) -> (Vec<usize>, Vec<usize>) {
    let n = next.len();
    let (mut order, mut seen, mut stack) = (vec![], vec![false; n], vec![(0, 0)]);
    seen[0] = true;
    while let Some((x, k)) = stack.pop() {
        match next[x].get(k) {
            Some(y) => {
                stack.push((x, k + 1));
                if !seen[*y] {
                    seen[*y] = true;
                    stack.push((*y, 0));
                }
            }
            None => order.push(x),
        }
    }
    order.reverse();
    let mut rank = vec![usize::MAX; n];
    order.iter().enumerate().for_each(|(i, x)| rank[*x] = i);
    let mut before: Vec<Vec<usize>> = vec![vec![]; n];
    order.iter().for_each(|x| next[*x].iter().for_each(|y| before[*y].push(*x)));
    let mut dom = vec![usize::MAX; n];
    dom[0] = 0;
    loop {
        let mut changed = false;
        for x in &order[1..] {
            let mut new = usize::MAX;
            for p in before[*x].iter().filter(|p| dom[**p] != usize::MAX) {
                if new == usize::MAX {
                    new = *p;
                    continue;
                }
                let mut a = *p;
                while a != new {
                    while rank[a] > rank[new] {
                        a = dom[a];
                    }
                    while rank[new] > rank[a] {
                        new = dom[new];
                    }
                }
            }
            changed |= dom[*x] != new;
            dom[*x] = new;
        }
        if !changed {
            return (dom, order);
        }
    }
}

/// None when the program is small, or contains something that is not understood here. For tests, CYPRA_UNITS=0 keeps every program in one
/// piece and 2 divides small programs as well.
pub fn split(g: &Gen, parts: &Parts) -> Option<Units> {
    if !g.cards.is_empty() || g.headers.iter().any(|h| h.name == "std/gpu.h") {
        return None; // the code for the graphics card and its tables stay together
    }
    let max = match std::env::var("CYPRA_UNITS").as_deref() {
        Ok("0") => return None,
        Ok("2") => TINY,
        _ => LIMITS,
    };
    if parts.funcs.len() + parts.helpers.len() < 5 * max.least || [&parts.data, &parts.protos, &parts.helpers, &parts.funcs].iter().any(|t| t.starts_with('#') || t.contains("\n#")) {
        return None; // lines for the preprocessor belong to what follows them
    }
    let p = Program::read(parts);
    let funcs: Vec<usize> = (0..p.items.len()).filter(|i| p.items[*i].kind == Kind::Func).collect();
    if funcs.iter().map(|f| p.size(*f)).sum::<usize>() < max.least {
        return None;
    }
    let mut names = Names::new(g.c, g.bare_numbers());
    for t in &p.items {
        if t.kind == Kind::Data && (t.name.starts_with('S') || t.name.starts_with("PN")) {
            names.content.insert(t.name.to_string(), t.text.split_once('=').map_or("", |x| x.1).to_string());
        }
    }
    for f in &funcs {
        let mut k = 0;
        for r in &p.items[*f].refs {
            if p.items[*r].kind == Kind::Func && p.items[*r].name.starts_with("par") && !names.pars.contains_key(p.items[*r].name) {
                names.pars.insert(p.items[*r].name.to_string(), (p.items[*f].name.to_string(), k));
                k += 1;
            }
        }
    }
    let (ids, room) = type_numbers(&g.rows, &mut names);
    for f in &funcs {
        let t = &p.items[*f];
        if t.name.starts_with("raise") {
            let at = t.text.find(t.name).unwrap() + t.name.len();
            let first = t.words.partition_point(|w| (w.0 as usize) < at);
            let ws: Vec<(u32, u32)> = t.words[first..].iter().map(|w| (w.0 - at as u32, w.1 - at as u32)).collect();
            let text = renamed(&p, &mut names, &t.text[at..], &ws, &ids, &mut |n| n);
            names.content.insert(t.name.to_string(), text);
        }
    }

    // constant tables, first those that others point to
    let mut tables: Vec<usize> = (0..p.items.len()).filter(|i| constant(&p.items[*i])).collect();
    while !tables.is_empty() {
        let (now, later): (Vec<usize>, Vec<usize>) = tables.iter().partition(|i| !p.items[**i].refs.iter().any(|r| r != *i && tables.contains(r)));
        for i in if now.is_empty() { &later } else { &now } {
            let t = &p.items[*i];
            let (first, at) = t.words.iter().enumerate().find(|(_, w)| &t.text[w.0 as usize..w.1 as usize] == t.name).map(|(k, w)| (k + 1, w.1 as usize)).unwrap();
            let before = renamed(&p, &mut names, &t.text[..at - t.name.len()], &t.words[..first - 1], &ids, &mut |n| n);
            let ws: Vec<(u32, u32)> = t.words[first..].iter().map(|w| (w.0 - at as u32, w.1 - at as u32)).collect();
            let text = before + &renamed(&p, &mut names, &t.text[at..], &ws, &ids, &mut |n| n);
            names.content.insert(t.name.to_string(), text);
        }
        tables = if now.is_empty() { vec![] } else { later };
    }

    // ---------------------------------------------------------------- which functions stay together
    let calls: HashMap<usize, Vec<usize>> = funcs.iter().map(|f| (*f, p.calls(*f))).collect();
    let mut callers: HashMap<usize, usize> = HashMap::new();
    calls.values().flatten().for_each(|f| *callers.entry(*f).or_default() += 1);
    // functions that the tables or the runtime refer to
    let mut roots: HashSet<usize> = funcs.iter().copied().filter(|f| !p.items[*f].text.starts_with("static ")).collect();
    for d in p.items.iter().filter(|t| t.kind == Kind::Data) {
        roots.extend(d.refs.iter().filter(|r| p.items[**r].kind == Kind::Func));
    }
    // relink() and the like are only mentioned by the row of their type
    for r in &g.rows {
        roots.extend(words(r).iter().filter_map(|w| p.index.get(&r[w.0 as usize..w.1 as usize])).filter(|f| p.items[**f].kind == Kind::Func));
    }
    if g.opt.trace {
        roots.extend(&funcs); // the table of functions for call stacks
    }
    // headers may have variables of their own, or include the same third one that has: one file contains everything that uses them
    let keeps: Vec<Vec<String>> = g.headers.iter().map(|h| h.keeps_state()).collect();
    let mut kept: Vec<&String> = keeps.iter().flatten().collect();
    kept.sort();
    kept.dedup();
    let headers = |i: usize| -> Vec<usize> {
        let used: BTreeSet<usize> = p.items[i].words.iter().filter_map(|w| g.header_of.get(&p.items[i].text[w.0 as usize..w.1 as usize])).copied().collect();
        used.iter().flat_map(|h| &keeps[*h]).map(|n| kept.binary_search(&n).unwrap()).collect()
    };
    let small: Vec<usize> = funcs.iter().copied().filter(|f| {
        let t = &p.items[*f];
        let most = if t.text.starts_with("static inline ") { max.part } else if t.words.iter().any(|w| matches!(&t.text[w.0 as usize..w.1 as usize], "for" | "while")) { max.copy } else { max.copy_plain };
        !roots.contains(f) && p.size(*f) <= most && headers(*f).is_empty()
    }).collect();
    // What the program wants inlined goes along with a single caller, too: otherwise it could come into another file, when its caller is big
    let inline = |f: &usize| p.items[*f].text.starts_with("static inline ");
    let mut copies: HashSet<usize> = small.iter().copied().filter(|f| callers.get(f).is_some_and(|n| *n > 1 || inline(f))).collect();
    loop {
        // what a copied function calls is needed wherever that is needed
        let called: HashSet<usize> = copies.iter().flat_map(|f| &calls[f]).copied().collect();
        let more: Vec<usize> = small.iter().copied().filter(|f| called.contains(f) && !copies.contains(f)).collect();
        if more.is_empty() {
            break;
        }
        copies.extend(more);
    }
    // nodes: 0 calls the roots; copies belong to their callers
    let nodes: Vec<usize> = std::iter::once(usize::MAX).chain(funcs.iter().copied().filter(|f| !copies.contains(f))).collect();
    let node: HashMap<usize, usize> = nodes.iter().enumerate().skip(1).map(|(i, f)| (*f, i)).collect();
    let mut next: Vec<Vec<usize>> = nodes[1..].iter().map(|f| {
        let (mut out, mut seen) = (vec![], HashSet::new());
        let mut todo: Vec<usize> = calls[f].iter().rev().copied().collect();
        while let Some(x) = todo.pop() {
            if seen.insert(x) {
                if copies.contains(&x) { todo.extend(calls[&x].iter().rev()) } else { out.push(node[&x]) }
            }
        }
        out
    }).collect();
    next.insert(0, (1..nodes.len()).filter(|n| roots.contains(&nodes[*n]) || !callers.contains_key(&nodes[*n])).collect());
    let mut reached = vec![false; nodes.len()];
    let reach = |from: usize, reached: &mut Vec<bool>, next: &[Vec<usize>]| {
        let mut todo = vec![from];
        while let Some(x) = todo.pop() {
            if !std::mem::replace(&mut reached[x], true) {
                todo.extend(&next[x]);
            }
        }
    };
    reach(0, &mut reached, &next);
    for n in 1..nodes.len() {
        if !reached[n] {
            next[0].push(n); // functions that only call each other
            reach(n, &mut reached, &next);
        }
    }
    // where a function comes from: does it belong to the program itself, module, line, column
    let place = |n: usize| {
        let name = p.items[nodes[n]].name;
        let digits = name.trim_start_matches(|c: char| c.is_ascii_alphabetic());
        let inst = digits.split('_').next().and_then(|x| x.parse::<usize>().ok()).filter(|_| ["fn", "th", "task"].contains(&&name[..name.len() - digits.len()]));
        let m = inst.and_then(|i| g.c.insts.get(i)).map(|i| (!g.c.modules[i.module].is_std, g.c.modules[i.module].name.clone(), i.def.span.line, i.def.span.col));
        m.unwrap_or((name == "cy_user_main", "~".into(), 0, 0))
    };
    let sites: HashMap<usize, Vec<(usize, u32)>> = funcs.iter().map(|f| (*f, p.sites(*f))).collect();
    let (dom, order) = dominators(&next);
    let mut below: Vec<Vec<usize>> = vec![vec![]; nodes.len()];
    order[1..].iter().for_each(|n| below[dom[*n]].push(*n));
    let mut total = vec![0; nodes.len()];
    let mut alone: HashSet<usize> = below[0].iter().copied().collect();
    // functions that have to be in the same file because of a header take little with them
    let bound: Vec<bool> = nodes.iter().map(|f| *f != usize::MAX && !headers(*f).is_empty()).collect();
    for n in order[1..].iter().rev() {
        let mut sum = p.size(nodes[*n]);
        let own = place(*n).0;
        below[*n].sort_by_key(|k| (total[*k], *k));
        for k in &below[*n] {
            // The program itself is changed most often, so its files contain little of the library: what it calls in loops.
            let border = own && !place(*k).0;
            let often = !border || sites[&nodes[*n]].iter().any(|(f, depth)| *depth > 0 && (*f == nodes[*k] || copies.contains(f)));
            if bound[*k] && !bound[*n] || bound[*n] && !bound[*k] && total[*k] > max.copy_plain || total[*k] > (if often { max.copy_plain } else { max.copy }) && (border || sum + total[*k] > max.part) || sum + total[*k] > 2 * max.part {
                alone.insert(*k);
            } else {
                sum += total[*k];
            }
        }
        total[*n] = sum;
    }
    let mut group = vec![0; nodes.len()];
    order[1..].iter().for_each(|n| group[*n] = if alone.contains(n) { *n } else { group[dom[*n]] });
    // groups that share a header of the program, or a number that both change, go into the same file
    let mut same: HashMap<usize, usize> = HashMap::new();
    let top = |same: &HashMap<usize, usize>, mut x: usize| {
        while let Some(y) = same.get(&x) {
            x = *y;
        }
        x
    };
    let mut weight: HashMap<usize, usize> = HashMap::new();
    (1..nodes.len()).for_each(|n| *weight.entry(group[n]).or_default() += p.size(nodes[n]));
    let mut first: HashMap<usize, usize> = HashMap::new();
    for n in 1..nodes.len() {
        let numbers = p.items[nodes[n]].refs.iter().filter(|r| {
            let id = p.items[**r].name.strip_prefix("g").and_then(|n| n.parse::<usize>().ok()).filter(|_| p.items[**r].kind == Kind::Data);
            id.is_some_and(|id| g.c.globals[id].writes > 1 && matches!(g.c.t.k(g.c.globals[id].ty), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool))
        });
        for (key, must) in numbers.map(|r| (*r, false)).chain(headers(nodes[n]).into_iter().map(|h| (usize::MAX - h, true))) {
            let (a, b) = (top(&same, *first.entry(key).or_insert(group[n])), top(&same, group[n]));
            if a != b && (must || weight[&a] + weight[&b] <= 2 * max.file) {
                same.insert(b, a);
                *weight.get_mut(&a).unwrap() += weight[&b];
            }
        }
    }

    // ---------------------------------------------------------------- files, in an order that does not depend on the size of the program
    // Groups that call each other often go into the same file, where the C compiler can fit one to the other.
    let mut heat: BTreeMap<(usize, usize), u64> = BTreeMap::new();
    for n in 1..nodes.len() {
        let me = top(&same, group[n]);
        let mut seen = HashSet::new();
        let mut todo: Vec<(usize, u32)> = sites[&nodes[n]].iter().map(|(x, d)| (*x, (*d).min(6))).collect();
        while let Some((f, depth)) = todo.pop() {
            if !copies.contains(&f) {
                let other = top(&same, group[node[&f]]);
                if other != me {
                    *heat.entry((me.min(other), me.max(other))).or_default() += 8u64.pow(depth);
                }
            } else if seen.insert((f, depth)) {
                todo.extend(sites[&f].iter().map(|(x, d)| (*x, (depth + d).min(6))));
            }
        }
    }
    let mut pairs: Vec<(u64, String, String, usize, usize)> = heat.into_iter().map(|((a, b), h)| (h, names.of(p.items[nodes[a]].name), names.of(p.items[nodes[b]].name), a, b)).collect();
    pairs.sort_by(|x, y| y.0.cmp(&x.0).then((&x.1, &x.2).cmp(&(&y.1, &y.2))));
    for (_, _, _, a, b) in pairs {
        let (a, b) = (top(&same, a), top(&same, b));
        if a != b && weight[&a] + weight[&b] <= max.file * 3 / 2 && place(a).0 == place(b).0 {
            same.insert(b, a);
            *weight.get_mut(&a).unwrap() += weight[&b];
        }
    }
    let mut members: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
    (1..nodes.len()).for_each(|n| members.entry(top(&same, group[n])).or_default().push(n));
    let mut sorted: Vec<((bool, String, u32, u32), String, usize)> = members.iter().map(|(t, v)| {
        let first = v.iter().filter(|n| group[**n] == **n).map(|n| (place(*n), names.of(p.items[nodes[*n]].name))).min().unwrap();
        (first.0, first.1, *t)
    }).collect();
    sorted.sort();
    let mut files: Vec<Vec<usize>> = vec![];
    let (mut size, mut full, mut own) = (0, true, false);
    for ((of_program, ..), name, n) in &sorted {
        // what the user changes most often is kept apart from the library
        if full || size + weight[n] / 2 > max.file * 3 / 2 || *of_program != own {
            files.push(vec![]);
            size = 0;
        }
        own = *of_program;
        files.last_mut().unwrap().push(*n);
        size += weight[n];
        // a file ends after functions with certain names, so that the files behind it stay the same when it changes
        full = size > max.file / 2 && name.bytes().map(|c| c as u32).sum::<u32>() % 5 == 0;
    }
    let mut file_of: HashMap<usize, usize> = HashMap::new();
    for (i, f) in files.iter().enumerate() {
        for n in f.iter().flat_map(|n| &members[n]) {
            file_of.insert(nodes[*n], i);
        }
    }

    // ---------------------------------------------------------------- what every file needs
    let mut needs: Vec<Needs> = files.iter().enumerate().map(|(i, f)| {
        let mut n = Needs::default();
        let mut todo: Vec<usize> = f.iter().rev().map(|n| nodes[*n]).collect();
        loop {
            while let Some(x) = todo.pop() {
                let t = &p.items[x];
                if t.kind == Kind::Func && !copies.contains(&x) && file_of[&x] != i {
                    if !n.foreign.contains(&x) {
                        n.foreign.push(x);
                        todo.extend(p.signature_types(x));
                    }
                    continue;
                }
                if !n.seen.insert(x) {
                    continue;
                }
                match t.kind {
                    Kind::Func => n.funcs.push(x),
                    Kind::Block => n.blocks.push(x),
                    Kind::Data => n.data.push(x),
                    Kind::Type => n.types.push(x),
                    Kind::Extern => n.externs.push(x),
                }
                todo.extend(t.refs.iter().rev().filter(|r| t.kind != Kind::Data || constant(t) || p.items[**r].kind == Kind::Type));
            }
            // members that nothing in the file calls
            match f.iter().flat_map(|k| &members[k]).map(|k| nodes[*k]).filter(|k| !n.seen.contains(k)).min_by_key(|k| (place(node[k]), names.of(p.items[*k].name))) {
                Some(x) => todo.push(x),
                None => return n,
            }
        }
    }).collect();
    let mut users: HashMap<usize, usize> = HashMap::new();
    let mut shared: HashSet<usize> = roots.clone();
    for n in &mut needs {
        // tables come after what they refer to
        n.data.sort_by_key(|d| if !constant(&p.items[*d]) { 0 } else { 1 + p.items[*d].refs.iter().any(|r| constant(&p.items[*r])) as u32 });
        n.data.iter().for_each(|d| *users.entry(*d).or_default() += 1);
        shared.extend(&n.foreign);
    }
    let table_words = words(&parts.tables);
    let in_tables: HashSet<&str> = table_words.iter().map(|w| &parts.tables[w.0 as usize..w.1 as usize]).collect();
    // a variable that only one file uses stays there: the C compiler then knows that nothing else changes it
    // and every file has its own copy of the constant tables that it uses, so that the compiler sees what is in them
    let private = |d: usize| constant(&p.items[d]) || p.items[d].proto.is_empty() && !p.items[d].text.contains('=') && users.get(&d) == Some(&1) && !in_tables.contains(p.items[d].name);

    // The C compiler specialises a function when all calls pass the same number. It sees only the calls in the same file, so the functions
    // that others call are told what they get.
    let constant = |a: &str| matches!(a, "true" | "false") || {
        let a = a.strip_prefix("(-").and_then(|a| a.strip_suffix(')')).unwrap_or(a);
        !a.is_empty() && a.trim_end_matches(['U', 'L']).bytes().all(|c| c.is_ascii_digit())
    };
    let mut passed: HashMap<usize, Vec<Option<&str>>> = HashMap::new();
    // What a function gets that only chooses between two versions (wide.rs), both of them get.
    for t in p.items.iter().filter(|t| matches!(t.kind, Kind::Func | Kind::Block) && !wide::chooses(t.text)) {
        let body = if t.kind == Kind::Func { t.text.find('{').unwrap() } else { 0 };
        for (a, b) in t.words.iter().map(|w| (w.0 as usize, w.1 as usize)).filter(|w| w.0 >= body) {
            let name = &t.text[a..b];
            let Some(first) = p.index.get(name) else { continue };
            let two = if wide::chooses(p.items[*first].text) { wide::VERSIONS.iter().filter_map(|v| p.index.get(&format!("{name}{v}")[..]).copied()).collect() } else { vec![] };
            let called: Vec<usize> = std::iter::once(*first).chain(two).filter(|f| shared.contains(f)).collect();
            if called.is_empty() {
                continue;
            }
            let args: Vec<Option<&str>> = if t.kind == Kind::Func && t.text[b..].starts_with('(') {
                arguments(t.text, b).into_iter().map(|a| Some(a).filter(|a| constant(a))).collect()
            } else {
                vec![]
            };
            for f in called {
                let known = passed.entry(f).or_insert_with(|| args.clone());
                known.truncate(args.len());
                known.iter_mut().zip(&args).for_each(|(k, a)| if k != a { *k = None });
            }
        }
    }
    let facts = |f: usize| -> String {
        let t = &p.items[f];
        let Some(known) = passed.get(&f).filter(|_| !roots.contains(&f)) else { return String::new() };
        let open = t.words.iter().find(|w| &t.text[w.0 as usize..w.1 as usize] == t.name).unwrap().1 as usize;
        let names = arguments(t.text, open).into_iter().map(|a| a.rsplit([' ', '*']).next().unwrap());
        known.iter().zip(names).filter_map(|(k, n)| Some(format!("if ({n} != {}) __builtin_unreachable();\n", (*k)?))).collect()
    };

    // ---------------------------------------------------------------- the text
    const HIDE: &str = "#ifndef _WIN32\n#pragma GCC visibility push(hidden)\n#endif\n";
    let types = |o: &mut String, names: &mut Names, wanted: &[usize]| {
        // everything that is part of a value comes first; a pointer needs the name only
        let (mut done, mut sorted): (HashSet<usize>, Vec<usize>) = (HashSet::new(), vec![]);
        fn visit(p: &Program, x: usize, done: &mut HashSet<usize>, sorted: &mut Vec<usize>) {
            if !done.insert(x) {
                return;
            }
            let t = &p.items[x];
            for (a, b) in &t.words {
                if !t.text[*b as usize..].trim_start().starts_with('*') {
                    if let Some(y) = p.index.get(&t.text[*a as usize..*b as usize]).filter(|y| p.items[**y].kind == Kind::Type) {
                        visit(p, *y, done, sorted);
                    }
                }
            }
            sorted.push(x);
        }
        let mut all: Vec<usize> = vec![];
        let mut seen = HashSet::new();
        let mut todo: Vec<usize> = wanted.iter().rev().copied().collect();
        while let Some(x) = todo.pop() {
            if seen.insert(x) {
                all.push(x);
                todo.extend(p.items[x].refs.iter().rev().filter(|r| p.items[**r].kind == Kind::Type));
            }
        }
        for x in &all {
            if !p.items[*x].proto.is_empty() {
                let n = names.of(p.items[*x].name);
                writeln!(o, "typedef struct {n} {n};").unwrap();
            }
            visit(&p, *x, &mut done, &mut sorted);
        }
        for x in sorted {
            if p.items[x].text != p.items[x].proto {
                o.push_str(&renamed(&p, names, p.items[x].text, &p.items[x].words, &ids, &mut |n| n));
                o.push('\n');
            }
        }
    };
    let declare = |o: &mut String, names: &mut Names, d: usize| {
        let t = p.items[d].text;
        let end = t.find(['=', ';']).unwrap();
        let ws: Vec<(u32, u32)> = p.items[d].words.iter().copied().filter(|w| w.1 as usize <= end).collect();
        writeln!(o, "extern {};", renamed(&p, names, public(t[..end].trim_end()), &shift(&ws, t.len() - public(t).len()), &ids, &mut |n| n)).unwrap();
    };
    let mut out = vec![];
    let mut places = Places::default();
    for n in &needs {
        let mut o = String::new();
        types(&mut o, &mut names, &n.types);
        for x in &n.externs {
            o.push_str(&renamed(&p, &mut names, p.items[*x].text, &p.items[*x].words, &ids, &mut |n| n));
            o.push('\n');
        }
        o += HIDE;
        o += "extern const CyLoc LOC[];\n";
        for d in &n.data {
            if private(*d) {
                o.push_str(&renamed(&p, &mut names, p.items[*d].text, &p.items[*d].words, &ids, &mut |n| n));
                o.push('\n');
            } else {
                declare(&mut o, &mut names, *d);
            }
        }
        for f in n.funcs.iter().chain(&n.foreign) {
            let t = &p.items[*f];
            let end = t.text.find('{').unwrap();
            let head = t.text[..end].trim_end();
            let (text, cut) = if shared.contains(f) && !copies.contains(f) { (public(head), head.len() - public(head).len()) } else { (head, 0) };
            let ws: Vec<(u32, u32)> = t.words.iter().copied().take_while(|w| w.1 as usize <= end).collect();
            writeln!(o, "{};", renamed(&p, &mut names, text, &shift(&ws, cut), &ids, &mut |n| n)).unwrap();
        }
        for b in &n.blocks {
            o.push_str(&renamed(&p, &mut names, p.items[*b].text, &p.items[*b].words, &ids, &mut |n| n));
        }
        let mut seen_places: Vec<usize> = vec![];
        let mut numbers: HashMap<usize, usize> = HashMap::new();
        for f in &n.funcs {
            let t = &p.items[*f];
            let open = shared.contains(f) && !copies.contains(f);
            let text = if open { public(t.text) } else { t.text };
            let mut body = renamed(&p, &mut names, text, &shift(&t.words, t.text.len() - text.len()), &ids, &mut |n| *numbers.entry(n).or_insert_with(|| {
                seen_places.push(n);
                seen_places.len() - 1
            }));
            if open {
                // behind the line with the name
                let at = body.find('{').unwrap();
                body.insert_str(at + body[at..].find('\n').map_or(1, |n| n + 1), &facts(*f));
            }
            o.push_str(&body);
            o.push('\n');
        }
        let used: BTreeSet<usize> = n.funcs.iter().flat_map(|f| p.items[*f].words.iter().filter_map(|w| g.header_of.get(&p.items[*f].text[w.0 as usize..w.1 as usize]))).copied().collect();
        let table = format!("LOC{}", short(&o));
        let own = n.funcs.iter().any(|f| g.marks.contains_key(p.items[*f].name)).then(|| table.clone());
        let define = if o.contains("BG_BARE") { g.bare_define() } else { String::new() };
        let mut text = own.as_ref().map_or(String::new(), |n| format!("#line 1 \"{n}\"\n")) + &define + &parts.head;
        used.iter().for_each(|h| text += &g.headers[*h].line());
        writeln!(text, "#define LOC {table}").unwrap();
        text += &o;
        out.push(File { text, own });
        places.table(&format!("const CyLoc {table}"), g, &seen_places);
    }

    // ---------------------------------------------------------------- the tables
    let mut t = parts.head.clone();
    t += HIDE;
    let mut wanted: Vec<usize> = vec![];
    let row_words: Vec<Vec<(u32, u32)>> = g.rows.iter().map(|r| words(r)).collect();
    let mentioned = |o: &mut Vec<usize>, text: &str, ws: &[(u32, u32)]| {
        o.extend(ws.iter().flat_map(|w| p.find(&text[w.0 as usize..w.1 as usize])));
    };
    g.rows.iter().zip(&row_words).for_each(|(r, w)| mentioned(&mut wanted, r, w));
    mentioned(&mut wanted, &parts.tables, &table_words);
    let data: Vec<usize> = (0..p.items.len()).filter(|i| p.items[*i].kind == Kind::Data && !private(*i)).collect();
    data.iter().for_each(|d| wanted.extend(&p.items[*d].refs));
    let kinds: Vec<usize> = wanted.iter().flat_map(|i| match p.items[*i].kind {
        Kind::Type => vec![*i],
        Kind::Func => p.signature_types(*i),
        _ => vec![],
    }).collect();
    types(&mut t, &mut names, &kinds);
    let mut seen = HashSet::new();
    for f in wanted.iter().filter(|i| p.items[**i].kind == Kind::Func && seen.insert(**i)) {
        let x = &p.items[*f];
        let end = x.text.find('{').unwrap();
        let head = x.text[..end].trim_end();
        let ws: Vec<(u32, u32)> = x.words.iter().copied().take_while(|w| w.1 as usize <= end).collect();
        writeln!(t, "{};", renamed(&p, &mut names, public(head), &shift(&ws, head.len() - public(head).len()), &ids, &mut |n| n)).unwrap();
    }
    for d in &data {
        let x = &p.items[*d];
        // rows of the type table point to these; nobody else does
        let text = if x.name.starts_with("PQ") { x.text } else { public(x.text) };
        t.push_str(&renamed(&p, &mut names, text, &shift(&x.words, x.text.len() - text.len()), &ids, &mut |n| n));
        t.push('\n');
    }
    t += &places.texts;
    t += &places.tables;
    writeln!(t, "const CyType cy_types[{room}] = {{ CY_BUILTIN_TYPES,").unwrap();
    for (i, (r, w)) in g.rows.iter().zip(&row_words).enumerate() {
        writeln!(t, "[{}] = {},", ids[16 + i], renamed(&p, &mut names, r, w, &ids, &mut |n| n)).unwrap();
    }
    write!(t, "}};\nconst u32 cy_type_count = {room};\n").unwrap();
    t += &renamed(&p, &mut names, &parts.tables, &table_words, &ids, &mut |n| n);
    let marks = g.marks.iter().map(|(n, m)| (names.of(n), m.clone())).collect();
    Some(Units { files: out, tables: t, marks })
}

/// Places of words after the first `n` bytes of their text were cut off.
fn shift(ws: &[(u32, u32)], n: usize) -> Vec<(u32, u32)> {
    ws.iter().filter(|w| w.0 as usize >= n).map(|w| (w.0 - n as u32, w.1 - n as u32)).collect()
}
