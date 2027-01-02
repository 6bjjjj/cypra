//! Finds, parses and links modules.
use crate::ast::*;
use crate::check::{Checker, ModId, Sym};
use crate::diag::*;
use crate::parser;
use std::collections::HashMap;
use std::path::{Path, PathBuf};

include!(concat!(env!("OUT_DIR"), "/embedded.rs"));

pub struct Loader {
    loaded: HashMap<String, ModId>,
    loading: Vec<String>,
    /// Folder of the entry file: modules in sub-folders can import from there too.
    root: PathBuf,
    /// The module json, when the program needs it without an import.
    json: Option<ModId>,
}

fn norm(p: &Path) -> String {
    p.to_string_lossy().replace('\\', "/")
}

/// Standard library source by module name; `CYPRA_STD` points to a directory that overrides the built-in copy.
fn std_source(name: &str) -> Option<(String, String)> {
    let rel = format!("{}.cyp", name.replace('.', "/"));
    if let Some(d) = std::env::var_os("CYPRA_STD") {
        let p = Path::new(&d).join(&rel);
        if let Ok(t) = std::fs::read_to_string(&p) {
            return Some((norm(&p), t));
        }
    }
    STD.iter().find(|(n, _)| *n == rel).map(|(n, t)| (format!("<std>/{n}"), t.to_string()))
}

/// Names of the standard modules, for suggestions.
pub fn std_modules() -> Vec<String> {
    STD.iter().map(|(n, _)| n.trim_end_matches(".cyp").replace('/', ".")).filter(|n| n != "prelude" && !n.starts_with('_')).collect()
}

impl Loader {
    pub fn new() -> Loader {
        Loader { loaded: HashMap::new(), loading: vec![], root: PathBuf::new(), json: None }
    }

    pub fn load_program(&mut self, c: &mut Checker, path: &str, text: String) -> Res<ModId> {
        let (p, t) = std_source("prelude").expect("prelude is embedded");
        let f = add_source(p, t.clone());
        c.prelude = c.add_module("prelude".into(), f, parser::parse_file(f, &t)?, true)?;
        c.order.push(c.prelude);
        let shown = norm(Path::new(path));
        let f = add_source(shown, text.clone());
        let dir = Path::new(path).parent().unwrap_or(Path::new("")).to_path_buf();
        self.root = dir.clone();
        if c.wants_json() {
            self.json = Some(self.module(c, "json", &dir, true, Span::default(), "")?);
        }
        self.add(c, "__main__".into(), f, &text, dir, false)
    }

    fn add(&mut self, c: &mut Checker, name: String, file: u32, text: &str, dir: PathBuf, is_std: bool) -> Res<ModId> {
        let mut stmts = parser::parse_file(file, text)?;
        let me = source_path(file);
        let lifted = crate::hoist::lift(&mut stmts, &|m| (annotations_only(m) && !dir.join(format!("{m}.cyp")).is_file()) || self.locate(m, &dir, is_std).1 || std_source(m).is_some());
        for s in &lifted {
            // (the links are made below)
            for m in match &s.kind { SK::Import(v) => v.iter().map(|x| x.0.clone()).collect(), SK::FromImport(m, _) => vec![m.clone()], _ => vec![] } {
                if annotations_only(&m) && !dir.join(format!("{m}.cyp")).is_file() {
                    continue;
                }
                let id = self.module(c, &m, &dir, is_std, s.span, &me)?;
                if !c.modules[id].is_std && !crate::hoist::is_quiet(&c.modules[id].stmts) {
                    return Err(Error::new(s.span, "imports must be at the top level of the module").hint(format!("module '{m}' runs code when it is loaded, and Cypra loads all modules before the program starts: move the import to the top of the file")));
                }
            }
        }
        stmts.splice(0..0, lifted);
        let mut links: Vec<(String, Sym, Span)> = vec![];
        for s in &stmts {
            match &s.kind {
                SK::Import(v) => {
                    for (m, alias) in v {
                        if annotations_only(m) && !dir.join(format!("{m}.cyp")).is_file() {
                            continue;
                        }
                        let id = self.module(c, m, &dir, is_std, s.span, &me)?;
                        links.push((alias.clone().unwrap_or_else(|| m.clone()), Sym::Module(id), s.span));
                    }
                }
                SK::FromImport(m, names) => {
                    if annotations_only(m) && !dir.join(format!("{m}.cyp")).is_file() {
                        continue; // list, Optional, dataclass ... are part of the language
                    }
                    let folder = m.replace('.', "/");
                    let is_folder = |d: &Path| d.join(&folder).is_dir() && !d.join(format!("{folder}.cyp")).is_file();
                    if !is_std && (is_folder(&dir) || is_folder(&self.root)) {
                        // a folder without a module of its own: every name is a module inside it
                        for (n, alias) in names {
                            let id = self.module(c, &format!("{m}.{n}"), &dir, is_std, s.span, &me)?;
                            links.push((alias.clone().unwrap_or_else(|| n.clone()), Sym::Module(id), s.span));
                        }
                        continue;
                    }
                    let id = self.module(c, m, &dir, is_std, s.span, &me)?;
                    for (n, alias) in names {
                        if n == "*" {
                            for k in exported(c, id) {
                                links.push((k.clone(), Sym::Import(id, k), s.span));
                            }
                            continue;
                        }
                        let sym = if exported(c, id).contains(n) {
                            Sym::Import(id, n.clone())
                        } else if let Ok(sub) = self.module(c, &format!("{m}.{n}"), &dir, is_std, s.span, &me) {
                            Sym::Module(sub)
                        } else {
                            let e = Error::new(s.span, format!("module '{m}' has no '{n}'"));
                            return Err(match crate::check::closest(n, &exported(c, id)) {
                                Some(c) => e.hint(format!("did you mean '{c}'?")),
                                None => e,
                            });
                        };
                        links.push((alias.clone().unwrap_or_else(|| n.clone()), sym, s.span));
                    }
                }
                _ => {}
            }
        }
        if !is_std {
            let own = crate::bare::classes(&stmts);
            let member = |m: ModId, n: &str| {
                let (mut m, mut n) = (m, n);
                loop {
                    match c.modules[m].names.get(n) {
                        Some(Sym::Class(k)) => break !c.class_def(*k).tparams.is_empty(),
                        Some(Sym::Import(id, k)) => (m, n) = (*id, k), // numpy has it from another module
                        _ => break false,
                    }
                }
            };
            let generic = |n: &str| match n.rsplit_once('.') {
                Some((m, n)) => links.iter().any(|(l, s, _)| l == m && matches!(s, Sym::Module(id) if member(*id, n))),
                None => match own.iter().find(|x| x.0 == n) {
                    Some((_, g)) => *g,
                    None => links.iter().any(|(l, s, _)| l == n && matches!(s, Sym::Import(id, k) if member(*id, k))),
                },
            };
            let next = c.modules.len(); // the module that is added now
            // (what an untrue annotation of a parameter says is still good for an empty list that is passed there)
            let kept = std::cell::RefCell::new(vec![]);
            let untrue = |at: crate::diag::Span, ty: Option<&crate::ast::TypeExpr>| {
                let yes = c.hints.contains_key(&crate::check::widen::Spot::Untrue(next, at.line, at.col));
                if let (true, Some(t)) = (yes, ty) {
                    kept.borrow_mut().push(((next, at.line, at.col), t.clone()));
                }
                yes
            };
            crate::bare::drop_bare(&mut stmts, &generic, &untrue);
            c.untrue.extend(kept.into_inner());
        }
        let id = c.add_module(name, file, stmts, is_std)?;
        if let (Some(j), false) = (self.json, is_std) {
            c.modules[id].names.insert("$json".into(), Sym::Module(j));
        }
        for (n, sym, sp) in links {
            if matches!(c.modules[id].names.get(&n), Some(Sym::Func(_) | Sym::Class(_) | Sym::Alias(_))) {
                return err(sp, format!("'{n}' is imported but also defined in this module"));
            }
            c.modules[id].names.insert(n, sym);
        }
        c.order.push(id);
        Ok(id)
    }

    /// The file that a module of the program would be in, and whether it is there.
    fn locate(&self, name: &str, dir: &Path, from_std: bool) -> (PathBuf, bool) {
        let rel = format!("{}.cyp", name.replace('.', "/"));
        let mut local = dir.join(&rel);
        // shop/__init__.cyp is the module shop
        let inner = format!("{}/__init__.cyp", name.replace('.', "/"));
        let mut places = vec![dir.to_path_buf(), self.root.clone()];
        if !from_std {
            // a file inside of a package may be started on its own: look in the folders above it
            let start = std::fs::canonicalize(if self.root.as_os_str().is_empty() { Path::new(".") } else { &self.root }).unwrap_or_default();
            if name.contains('.') || !std_modules().iter().any(|m| m == name) {
                // (for a module that the library has, too, such as web.app, only the package that the program itself is in)
                let (first, known) = (name.split('.').next().unwrap_or(name), std_source(name).is_some());
                places.extend(start.ancestors().skip(1).take(4).filter(|p| !known || start.starts_with(p.join(first))).map(|p| p.to_path_buf()));
            }
        }
        // a program of several files may keep its Python names
        let python = |s: &str| format!("{}.py", s.trim_end_matches(".cyp"));
        if let Some(p) = places.iter().flat_map(|p| [p.join(&rel), p.join(&inner), p.join(python(&rel)), p.join(python(&inner))]).find(|p| p.is_file()) {
            local = p;
        }
        let there = !from_std && local.is_file();
        (local, there)
    }
    fn module(&mut self, c: &mut Checker, name: &str, dir: &Path, from_std: bool, sp: Span, me: &str) -> Res<ModId> {
        let (local, _) = self.locate(name, dir, from_std);
        let (key, path, text, is_std) = if !from_std && local.is_file() && norm(&local) != me {
            // (a file named like a standard module still reaches that module)
            let t = std::fs::read_to_string(&local).map_err(|e| Error::new(sp, format!("cannot read {}: {e}", norm(&local))))?;
            (norm(&local), norm(&local), t, false)
        } else if let Some((p, t)) = std_source(name) {
            (format!("std:{name}"), p, t, true)
        } else {
            let e = Error::new(sp, format!("module '{name}' not found")).hint(format!("looked for {} and in the standard library", norm(&local)));
            return Err(match crate::check::closest(name, &std_modules()) {
                Some(c) => Error { hint: Some(format!("did you mean '{c}'?")), ..e },
                None => e,
            });
        };
        if let Some(i) = self.loaded.get(&key) {
            return Ok(*i);
        }
        if self.loading.contains(&key) {
            return Err(Error::new(sp, format!("modules import each other in a circle through '{name}'")).hint("move the shared code into a third module"));
        }
        self.loading.push(key.clone());
        let f = add_source(path.clone(), text.clone());
        let d = Path::new(&path).parent().unwrap_or(Path::new("")).to_path_buf();
        let id = self.add(c, name.to_string(), f, &text, d, is_std)?;
        self.loading.pop();
        self.loaded.insert(key, id);
        Ok(id)
    }
}

/// Names other modules may import: definitions, top-level variables and re-exports.
fn exported(c: &Checker, m: ModId) -> Vec<String> {
    let mut v: Vec<String> = c.modules[m].names.keys().filter(|n| !n.contains('.')).cloned().collect();
    crate::check::syntax::bindings(&c.modules[m].stmts, &mut |n| v.push(n.to_string()));
    v.retain(|n| !n.starts_with('_'));
    v.sort();
    v.dedup();
    v
}

fn annotations_only(m: &str) -> bool {
    matches!(m, "typing" | "__future__" | "abc" | "collections.abc" | "typing_extensions" | "enum" | "numpy.typing")
}
