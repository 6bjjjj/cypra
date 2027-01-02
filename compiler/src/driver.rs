//! Drives the C compiler and caches its results.
use crate::cgen;
pub use crate::cgen::Wide;
use crate::check::Checker;
use crate::diag::*;
use crate::loader::*;
use std::collections::{BTreeSet, HashSet};
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Clone, Default)]
pub struct Flags {
    pub debug: bool,
    pub native: bool,
    pub test: bool,
    pub fast: bool,
    pub verbose: bool,
    pub wide: Wide,
    /// The program file keeps its line tables: `cypra run` finds the calls that led to an error there.
    pub lines: bool,
    /// Loops run on all cores by themselves, see effects/cores.rs; and say which ones.
    pub cores: bool,
    pub explain: bool,
}

pub struct Compiled {
    pub code: String,
    pub units: Option<cgen::Units>,
    pub marks: cgen::Marks,
    pub links: Vec<String>,
    pub headers: Vec<Header>,
    pub threads: bool,
    pub python: bool,
}

pub fn uses_blas(code: &str) -> bool {
    crate::cgen::mentions(code, &["cy_gemm_", "cy_sums_", "cy_turn_"])
}

/// Does it call the kernel for many sums (runtime/dots.c), which needs no threads?
pub fn uses_dots(code: &str) -> bool {
    crate::cgen::mentions(code, &["cy_dots_"])
}

/// Does the code mention what cores.h defines? The parts of a loop may be there without the loop: a function that is written twice (for the graphics card, too) leaves them behind.
pub fn uses_cores(code: &str) -> bool {
    crate::cgen::mentions(code, &["cy_loop_share", "CyPart"])
}

/// Front end: source text to C.
pub fn compile(path: &str, text: String, flags: &Flags) -> Res<Compiled> {
    let mut c = check(path, text, flags.test)?;
    c.fold_constants();
    let wide = if aligned_moves() == Some(NO_AVX) { Wide::No } else { flags.wide };
    let mut clock = Clock::new();
    let out = cgen::generate(&mut c, cgen::Options { test: flags.test, trace: flags.debug, wide, cores: flags.cores });
    clock.step("C code");
    if flags.explain {
        // what `check --explain` prints, for the loops
        out.explained.iter().for_each(|(p, text)| eprintln!("{}:{}: {text}", crate::diag::source_path(p.file), p.line));
    }
    // big matrix products use all cores
    let (threads, python) = (c.uses_threads || uses_blas(&out.code) || uses_cores(&out.code), c.uses_python);
    Ok(Compiled { code: out.code, units: out.units, marks: out.marks, links: out.links, headers: out.headers, threads, python })
}

/// `cypra check --explain`: what the compiler makes of the classes and the loops of a program, and which loops can run on all cores
pub fn explain(c: &mut Checker) -> Vec<(Span, String)> {
    let mut remarks = std::mem::take(&mut c.remarks);
    c.fold_constants();
    c.explains = true;
    let out = cgen::generate(c, cgen::Options { test: true, trace: false, wide: Wide::Explain, cores: true });
    let (stays, mut loops): (Vec<_>, Vec<_>) = c.remarks.drain(..).partition(|x| x.1.starts_with(cgen::STAYS));
    for (at, text) in stays {
        // one line for each loop. Where several elements are computed at once in the usual case, there is nothing to add
        match loops.iter_mut().find(|x: &&mut (Span, String)| (x.0.file, x.0.line) == (at.file, at.line)) {
            Some(x) if x.1.contains("one element after the other") => x.1 += &format!(". The tests stay: {}", &text[cgen::STAYS.len()..]),
            Some(_) => {}
            None => loops.push((at, text)),
        }
    }
    remarks.append(&mut loops);
    remarks.extend(out.explained);
    remarks.sort_by_key(|x| (x.0.file, x.0.line, x.0.col));
    remarks
}

pub fn check(path: &str, text: String, test: bool) -> Res<Checker> {
    let (c, e) = check_again(path, text, test, false);
    match e {
        Some(e) => Err(e),
        None => Ok(c),
    }
}

/// With CYPRA_TIMES=1 the compiler says how long its steps take.
pub struct Clock(Option<std::time::Instant>);
impl Clock {
    pub fn new() -> Clock { Clock(std::env::var_os("CYPRA_TIMES").map(|_| std::time::Instant::now())) }
    pub fn step(&mut self, what: &str) {
        if let Some(t) = &mut self.0 {
            eprintln!("{:8.0} ms  {what}", t.elapsed().as_secs_f64() * 1000.0);
            *t = std::time::Instant::now();
        }
    }
}

/// Checks the program until the types of variables without annotations stay the same, see check/widen.rs.
fn check_again(path: &str, text: String, test: bool, editor: bool) -> (Checker, Option<Error>) {
    let mut hints = std::collections::HashMap::new();
    let mut left = 200; // (a .py file may have many annotations that are not true)
    let mut clock = Clock::new();
    // what was learnt from wrong guesses (check/guesses.rs) counts only when the program is right with it
    let (mut trial, mut before, mut banned) = (vec![], std::collections::HashMap::new(), HashSet::new());
    let (mut loose, mut tried) = (HashSet::new(), HashSet::new());
    loop {
        let mut c = Checker::new();
        (c.banned, c.loose, c.tried) = (std::mem::take(&mut banned), std::mem::take(&mut loose), std::mem::take(&mut tried));
        c.testing = test;
        c.hints = std::mem::take(&mut hints);
        c.give_types();
        let r = (|| {
            let entry = Loader::new().load_program(&mut c, path, text.clone())?;
            c.stored_early();
            for m in c.order.clone() {
                c.check_module(m, m == entry && !test)?;
            }
            c.finish(test || editor)
        })();
        let early = c.wrong_guesses().and(c.asked_too_early());
        let late = left == 1 && c.news.keys().any(|s| matches!(s, crate::check::widen::Spot::Open(_)));
        let r = r.and(early).and(if late { Err(Error::new(Span::default(), "the types of this program depend on each other in a circle").hint("say what empty lists hold: xs: list[int] = []")) } else { Ok(()) });
        left -= 1;
        clock.step("types");
        (banned, loose, tried) = (std::mem::take(&mut c.banned), std::mem::take(&mut c.loose), std::mem::take(&mut c.tried));
        if c.news.is_empty() && r.is_err() && !trial.is_empty() && left > 0 {
            banned.extend(trial.drain(..));
            hints = std::mem::take(&mut before);
            continue;
        }
        if c.news.is_empty() || left == 0 {
            if r.is_ok() {
                crate::check::stops::find(&mut c);
            }
            // an editor shows the classes as they are written
            if r.is_ok() && !editor {
                crate::values::find(&mut c);
                clock.step("small classes");
            }
            let r = r.and_then(|_| crate::effects::check(&mut c)).and_then(|_| crate::gpu::check(&mut c)).and_then(|_| check_library(&c));
            clock.step("effects");
            return (c, r.err());
        }
        hints = std::mem::take(&mut c.hints);
        if !c.trial.is_empty() && trial.is_empty() {
            before = hints.clone();
            before.extend(c.news.iter().filter(|(s, _)| !c.trial.contains(s)).map(|(s, k)| (s.clone(), k.clone())));
        }
        trial.append(&mut c.trial);
        hints.extend(c.news.drain());
    }
}

/// The library in the folder `CYPRA_STD` may be newer than the compiler. Then it calls functions that the runtime does not have.
fn check_library(c: &Checker) -> Res<()> {
    let Some(dir) = std::env::var_os("CYPRA_STD") else { return Ok(()) };
    let mut known: HashSet<Vec<u8>> = HashSet::new();
    let mut read = |t: &str| known.extend(t.as_bytes().split(|c| !c.is_ascii_alphanumeric() && *c != b'_').filter(|w| w.starts_with(b"cy")).map(|w| w.to_vec()));
    let of_std: HashSet<u32> = c.modules.iter().filter(|m| m.is_std).map(|m| m.file).collect();
    let used: Vec<_> = c.externs.iter().map(|x| &x.def).filter(|d| of_std.contains(&d.span.file) && d.name.starts_with("cy") && d.ext.as_ref().is_some_and(|i| i.link.is_none())).collect();
    if used.is_empty() {
        return Ok(());
    }
    RUNTIME.iter().for_each(|(_, t)| read(t));
    let headers: BTreeSet<&String> = used.iter().filter_map(|d| d.ext.as_ref()?.header.as_ref()).collect();
    headers.into_iter().filter_map(|h| std_header(h)).for_each(|t| read(&t));
    match used.into_iter().find(|d| !known.contains(d.name.as_bytes())) {
        Some(d) => Err(Error::new(d.span, format!("the library in {} does not fit this compiler: the runtime of cypra {} has no '{}'", dir.to_string_lossy().replace('\\', "/"), env!("CARGO_PKG_VERSION"), d.name))
            .hint("install the compiler that belongs to it, or unset CYPRA_STD to use the library that this compiler contains")),
        None => Ok(()),
    }
}

/// Like `check`, but also covers `test` blocks and keeps what was learnt before the first error: the editor support
/// reads types from an incomplete program.
pub fn check_partial(path: &str, text: String) -> (Checker, Option<Error>) {
    check_again(path, text, false, true)
}

pub fn hash(parts: &[&str]) -> String {
    let (mut a, mut b) = (0xcbf29ce484222325u64, 0x9E3779B97F4A7C15u64);
    for p in parts {
        for x in p.bytes().chain([0xff]) {
            a = (a ^ x as u64).wrapping_mul(0x100000001b3);
            b = (b.rotate_left(5) ^ x as u64).wrapping_mul(0xD6E8FEB86659FD93);
        }
    }
    format!("{a:016x}{b:016x}")
}

pub fn cache_dir() -> PathBuf {
    if let Some(d) = std::env::var_os("CYPRA_CACHE") {
        return plain_path(d.into());
    }
    let home = std::env::var_os("USERPROFILE").or_else(|| std::env::var_os("HOME")).map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    plain_path(home.join(".cypra").join("cache"))
}

/// A name of this folder that GCC for Windows can use. Its assembler and linker open only names in the ANSI code page: a home called علي stops them on most computers.
/// Windows keeps a second, short name for most folders, which is ASCII. Where there is none, the name stays as it is.
#[cfg(windows)]
pub fn plain_path(p: PathBuf) -> PathBuf {
    use std::os::windows::ffi::{OsStrExt, OsStringExt};
    extern "system" {
        fn GetShortPathNameW(long: *const u16, short: *mut u16, size: u32) -> u32;
    }
    if p.to_str().is_some_and(str::is_ascii) {
        return p;
    }
    let Some(there) = p.ancestors().find(|a| a.exists()) else { return p }; // the last folders are perhaps made later
    let long: Vec<u16> = there.as_os_str().encode_wide().chain([0]).collect();
    let mut short = vec![0u16; 2048];
    // SAFETY: the name ends with 0, and the system writes at most as many characters as the buffer has
    let n = unsafe { GetShortPathNameW(long.as_ptr(), short.as_mut_ptr(), short.len() as u32) } as usize;
    if n == 0 || n >= short.len() {
        return p;
    }
    let s = PathBuf::from(std::ffi::OsString::from_wide(&short[..n]));
    match p.strip_prefix(there) {
        Ok(rest) if !rest.as_os_str().is_empty() => s.join(rest),
        _ => s,
    }
}
#[cfg(not(windows))]
pub fn plain_path(p: PathBuf) -> PathBuf {
    p
}
/// GCC keeps its own files in the temporary folder, which lies in the home, too.
pub fn plain_temporary_folder() {
    for name in ["TMP", "TEMP"].into_iter().filter(|_| cfg!(windows)) {
        if let Some(d) = std::env::var_os(name).filter(|d| !d.to_str().is_some_and(str::is_ascii)) {
            std::env::set_var(name, plain_path(d.into()));
        }
    }
}

/// The C compiler and its version; asked once per process because starting it is slow on some systems.
pub fn find_cc() -> Result<(String, String), String> {
    static CC: std::sync::OnceLock<(String, String)> = std::sync::OnceLock::new();
    if let Some(c) = CC.get() {
        return Ok(c.clone());
    }
    let c = probe_cc()?;
    Ok(CC.get_or_init(|| c).clone())
}

fn probe_cc() -> Result<(String, String), String> {
    let list = match std::env::var("CYPRA_CC") {
        Ok(c) => vec![c],
        Err(_) => vec!["gcc".into(), "cc".into(), "clang".into()],
    };
    let mut clang = None; // GCC comes first where both are there; on a Mac, for example, `gcc` is Clang
    for c in &list {
        if let Ok(o) = Command::new(c).arg("--version").output() {
            if o.status.success() {
                let v = String::from_utf8_lossy(&o.stdout).lines().next().unwrap_or("").to_string();
                if v.contains("clang") {
                    clang.get_or_insert((c.clone(), v));
                    continue;
                }
                return Ok((c.clone(), v));
            }
        }
    }
    if let Some(c) = clang { return Ok(c); }
    let why = format!("no C compiler found (tried {})", list.join(", "));
    Err(format!(
        "{why}.\nCypra uses GCC to produce machine code. Install it:\n  Windows:  winget install BrechtSanders.WinLibs.POSIX.UCRT\n  Debian:   sudo apt install gcc\n  macOS:    brew install gcc (untested)\nor set CYPRA_CC to its path."
    ))
}

/// A header that an extern function names.
#[derive(Clone, PartialEq)]
pub struct Header {
    /// As it is included. Those of the standard library are unpacked into a folder `std`: a program may have one of the same name.
    pub name: String,
    /// Folder of the module that names it; None for a header of the standard library or of the runtime.
    dir: Option<PathBuf>,
}

/// A header of the standard library: from the folder `CYPRA_STD` or the built-in copy, like the modules.
fn std_header(name: &str) -> Option<String> {
    let own = std::env::var_os("CYPRA_STD").and_then(|d| std::fs::read_to_string(Path::new(&d).join(name)).ok());
    own.or_else(|| STD_HEADERS.iter().find(|(n, _)| *n == name).map(|(_, t)| t.to_string()))
}

impl Header {
    pub fn locate(name: &str, module: &str, of_std: bool) -> Header {
        if of_std {
            return Header { name: if std_header(name).is_some() { format!("std/{name}") } else { name.into() }, dir: None };
        }
        let dir = Path::new(module).parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new(".")).to_path_buf();
        let mut name = name.to_string();
        if RUNTIME.iter().any(|(n, _)| *n == name) && dir.join(&name).is_file() {
            // the runtime's list.h is searched first
            if let Ok(p) = std::path::absolute(dir.join(&name)) {
                name = p.to_string_lossy().replace('\\', "/");
            }
        }
        Header { name, dir: Some(dir) }
    }
    pub fn line(&self) -> String {
        if self.name.starts_with('<') { format!("#include {}\n", self.name) } else { format!("#include \"{}\"\n", self.name) }
    }
    /// The headers with variables of their own among itself and those that it includes: one file of a divided program has to contain everything that uses
    /// such a one, or each file would get its own variables. (Headers of the standard library declare theirs with CY_ONE.)
    pub fn keeps_state(&self) -> Vec<String> {
        if self.of_program() {
            let (mut todo, mut seen, mut found) = (vec![self.dir.as_ref().unwrap().join(&self.name)], vec![], vec![]);
            while let Some(p) = todo.pop() {
                let p = std::path::absolute(&p).unwrap_or(p);
                if seen.contains(&p) {
                    continue;
                }
                // (a name that lies nowhere here belongs to the runtime or to the system)
                if let Ok(t) = std::fs::read(&p) {
                    let t = String::from_utf8_lossy(&t);
                    if has_variables(&t) || defines_more(&t) {
                        found.push(p.to_string_lossy().to_string());
                    }
                    todo.extend(included(&t).iter().map(|i| p.parent().unwrap_or(Path::new("")).join(i)));
                }
                seen.push(p);
            }
            return found;
        }
        let Some(n) = self.name.strip_prefix("std/") else { return vec![] };
        let (mut todo, mut seen, mut found) = (vec![n.to_string()], vec![], vec![]);
        while let Some(n) = todo.pop() {
            if let (false, Some(t)) = (seen.contains(&n), std_header(&n)) {
                if has_variables(&t) {
                    found.push(n.clone());
                }
                todo.extend(included(&t).iter().map(|i| beside(&n, i)));
            }
            seen.push(n);
        }
        found
    }
    /// Does it belong to the program itself?
    pub fn of_program(&self) -> bool {
        self.dir.is_some() && !self.name.starts_with('<')
    }
}

/// The names in `#include "..."` of a header
fn included(text: &str) -> Vec<String> {
    let lines = text.lines().filter_map(|l| l.trim_start().strip_prefix('#')?.trim_start().strip_prefix("include")?.trim_start().strip_prefix('"'));
    lines.filter_map(|l| Some(l.split_once('"')?.0.to_string())).collect()
}
/// `inner` as the header `name` finds it
fn beside(name: &str, inner: &str) -> String {
    Path::new(name).parent().unwrap_or(Path::new("")).join(inner).to_string_lossy().replace('\\', "/")
}

/// Does a header define something that a program may contain only once: a function or a variable that is not static? In doubt yes.
fn defines_more(text: &str) -> bool {
    let code = plain_code(text);
    let (mut depth, mut start) = (0, 0);
    for (i, c) in code.char_indices() {
        match c {
            '{' | '(' | '[' => depth += 1,
            '}' | ')' | ']' => depth -= 1,
            _ => {}
        }
        if depth != 0 || !matches!(c, ';' | '}') {
            continue;
        }
        let part = code[start..i + 1].trim();
        let head = part.split('{').next().unwrap_or("").trim();
        let mut words = head.split(|c: char| !(c.is_ascii_alphanumeric() || c == '_')).filter(|w| !w.is_empty());
        let first = words.next().unwrap_or("");
        let body = c == '}' && head.ends_with(')');
        if c == '}' && !body {
            continue; // the fields of a struct or the values of a table: the part goes on up to its `;`
        }
        start = i + 1;
        let harmless = part == ";" || first == "static" || words.any(|w| w == "static") || matches!(first, "typedef" | "_Static_assert") || !body && !part.rsplit('}').next().unwrap_or("").contains('=') && (first == "extern"
            // a function without its body, and `struct x { ... };`
            || !part.contains('{') && part.contains('(') || matches!(first, "struct" | "union" | "enum") && (part[..part.len() - 1].trim_end().ends_with('}') || !part.contains('{') && part.split_whitespace().count() == 2));
        if !harmless {
            return true;
        }
    }
    depth != 0 || !code[start..].trim().is_empty()
}

/// Does C code define a static variable that can change, also inside of a function? In doubt yes.
fn has_variables(text: &str) -> bool {
    let code = plain_code(text);
    let part = |c: char| c.is_ascii_alphanumeric() || c == '_';
    ["static", "_Thread_local", "__thread"].iter().any(|word| code.match_indices(word).any(|(at, _)| {
        let rest = &code[at + word.len()..];
        if code[..at].ends_with(part) || rest.starts_with(part) {
            return false;
        }
        // up to the parameters of a function, the value or the end of a variable, or the fields of a struct
        let mut rest = rest.to_string();
        while let Some(a) = ["__attribute__", "_Alignas"].iter().find_map(|w| rest.find(w)) {
            let (mut depth, mut end) = (0, rest.len());
            for (k, c) in rest[a..].char_indices() {
                depth += (c == '(') as i32 - (c == ')') as i32;
                if c == ')' && depth == 0 {
                    end = a + k + 1;
                    break;
                }
            }
            rest.replace_range(a..end, " ");
        }
        let Some(n) = rest.find(['(', ';', '=', '{']) else { return false };
        let (head, next) = (&rest[..n], rest[n + 1..].trim_start());
        if rest[n..].starts_with('(') && !next.starts_with('*') {
            return false;
        }
        // const T x, T* const x, but not const T* x
        let last = head.rsplit('*').next().unwrap_or("");
        !last.split(|c| !part(c)).any(|w| w == "const")
    }))
}

/// C code without comments, texts and lines for the preprocessor
fn plain_code(text: &str) -> String {
    let b = text.as_bytes();
    let (mut code, mut i, mut first) = (String::new(), 0, true);
    while i < b.len() {
        let end = |from: usize, what: &str| text[from..].find(what).map_or(b.len(), |n| from + n + what.len());
        match b[i] {
            b'/' if b.get(i + 1) == Some(&b'*') => i = end(i + 2, "*/"),
            b'/' if b.get(i + 1) == Some(&b'/') => i = end(i, "\n") - 1,
            b'#' if first => loop {
                i = end(i, "\n");
                if i >= b.len() || !text[..i].trim_end_matches(['\n', '\r']).ends_with('\\') {
                    break;
                }
            },
            q @ (b'"' | b'\'') => {
                i += 1;
                while i < b.len() && b[i] != q {
                    i += if b[i] == b'\\' { 2 } else { 1 };
                }
                (i, first) = (i + 1, false);
                code.push('0');
            }
            c => {
                first = c == b'\n' || (first && c.is_ascii_whitespace());
                code.push(c as char);
                i += 1;
            }
        }
        i = i.max(1);
    }
    code
}
#[test]
fn variables_of_headers() {
    for t in ["static int n;", "static struct {\n  int a;\n} s;", "static inline int f(void) { static int calls = 0; return ++calls; }", "static const char* p = 0;", "static void (*hook)(int);",
        "_Thread_local int depth;", "/* x */ static __attribute__((aligned(32))) float v[8];", "#define A \\\n  1\nstatic char text[4];"] {
        assert!(has_variables(t), "{t}");
    }
    for t in ["static inline int f(int x) { return x; }", "static const float T[2] = {1, 2};", "static const char* const names[] = { \"static int n;\" };", "/* static int n; */", "#define N static int n;\nint f(void);",
        "static __attribute__((noinline)) void g(void);", "extern int no_static_here;", "static const struct { int a; } K = {1};", "// static int n;\nstatic unsigned* f(int a);"] {
        assert!(!has_variables(t), "{t}");
    }
}

#[test]
fn definitions_of_headers() {
    for t in ["int n;", "int n = 5;", "int f(int x) { return x; }", "struct A { int x; } a;", "const int T[2] = { 1, 2 };", "DECLARE(x)", "void g(void) { }\nstatic int a;"] {
        assert!(defines_more(t), "{t}");
    }
    for t in ["static inline int f(int x) { return x; }", "int f(int x);", "extern int n;", "typedef struct { int a; } A;", "struct A { int x; };", "struct A;", "enum { X, Y = 2 };", "__declspec(dllimport) void* __stdcall g(void);",
        "static const int T[2] = { 1, 2 };\n#define A 3\n/* int n; */", "static __attribute__((noinline)) void f(void) { int a[3] = { 1 }; (void)a; }", ""] {
        assert!(!defines_more(t), "{t}");
    }
}

/// The headers a program includes, also through other headers, except those of the runtime and the system: name and text.
/// First the ones of the standard library, then the ones that lie next to the program.
fn header_texts(c: &Compiled, src_dir: &Path) -> [Vec<(String, String)>; 2] {
    let mut found = [vec![], vec![]];
    let (mut of_std, mut own): (Vec<String>, Vec<Vec<PathBuf>>) = (vec![], vec![]);
    for h in &c.headers {
        match (&h.dir, h.name.strip_prefix("std/")) {
            (Some(d), _) => own.push(vec![d.join(&h.name), src_dir.join(&h.name)]),
            (None, Some(n)) => of_std.push(n.to_string()),
            _ => {}
        }
    }
    while let Some(n) = of_std.pop() {
        if found[0].iter().any(|(x, _)| *x == n) {
            continue;
        }
        if let Some(t) = std_header(&n) {
            of_std.extend(included(&t).iter().map(|i| beside(&n, i)));
            found[0].push((n, t));
        }
    }
    while let Some(places) = own.pop() {
        let Some((p, t)) = places.iter().find_map(|p| Some((p.to_string_lossy().to_string(), String::from_utf8_lossy(&std::fs::read(p).ok()?).to_string()))) else { continue };
        if found[1].iter().any(|(x, _)| *x == p) {
            continue;
        }
        own.extend(included(&t).iter().map(|i| vec![PathBuf::from(beside(&p, i)), src_dir.join(i)]));
        found[1].push((p, t));
    }
    found.iter_mut().for_each(|v| v.sort());
    found
}

fn write_if_new(p: &Path, text: &str) -> std::io::Result<()> {
    if std::fs::read_to_string(p).is_ok_and(|t| t == text) {
        return Ok(());
    }
    let tmp = p.with_extension(format!("tmp{}", std::process::id()));
    std::fs::write(&tmp, text)?;
    std::fs::rename(&tmp, p).or_else(|e| {
        // Windows replaces no file that is open: another `cypra` has written it in the meantime, and its C compiler reads it
        let _ = std::fs::remove_file(&tmp);
        if std::fs::read_to_string(p).is_ok_and(|t| t == text) { Ok(()) } else { Err(e) }
    })
}

/// Is the C compiler Clang? It has other names for some options, and other faults.
fn is_clang() -> bool { find_cc().is_ok_and(|(_, v)| v.contains("clang")) }

fn opt_flags(f: &Flags) -> Vec<&'static str> {
    let mut v = vec!["-std=gnu17", "-w", "-fno-math-errno", "-ffp-contract=off"];
    let gcc = !is_clang();
    // gcc 16.2 miscompiles functions merged by this pass when it then specialises them (build a 40-line C file to see it)
    if gcc { v.push("-fno-ipa-icf"); }
    // It exchanges loops only around code that would become vectors without it: found in none of 64 programs, but it made a loop over pixels 4 times slower.
    if gcc { v.push("-fno-loop-interchange"); }
    // and this one loses values of a parameter that two callers pass on through `if (n < 0) n = 0`: loops up to n end too early (-O2 is enough,
    // see tests/lang/py_clamped.cyp)
    if gcc { v.push("-fno-ipa-bit-cp"); }
    // The same instructions can take half as long again only because they begin at another address, which changes with every edit anywhere in a program:
    // measured with draw.line, 4380 and 6543 ns.
    v.extend(["-falign-functions=64", "-falign-loops=32"]);
    // From version 14 on gcc refuses pointers of different types, such as two that differ only in where a `const` stands. That is a fault of ours, but no
    // reason to refuse a program. The tests ask every version of gcc for the refusal.
    if !gcc || std::env::var_os("CYPRA_STRICT").is_none() { v.push("-Wno-incompatible-pointer-types"); } else {
        v.retain(|o| *o != "-w");
        v.extend(["-Werror=incompatible-pointer-types", "-Werror=int-conversion", "-Werror=implicit-function-declaration"]);
    }
    if f.debug {
        v.extend(["-O0", "-g"]);
    } else if f.fast {
        v.push("-O1");
    } else {
        v.push("-O3");
    }
    match (f.native, aligned_moves()) {
        (true, moves) => {
            v.push("-march=native");
            // gcc guesses the name of the processor from its abilities and chooses instructions by the habits of that one. Virtual machines hide
            // some abilities: a Zen server became a "bdver4" of 2015, for which gcc writes vectors of 16 bytes, and loops took up to 3 times as long.
            if cfg!(target_arch = "x86_64") {
                v.push("-mtune=generic");
            }
            v.extend(moves);
        }
        (_, Some(NO_AVX)) => v.push("-DCY_NO_WIDE"),
        (_, moves) => v.extend(moves), // a program has functions for newer processors, see cgen/wide.rs
    }
    v
}

/// gcc for Windows reaches every variable of another file through a pointer to it, because it might be in a DLL. In our own code none is.
fn direct_data(c: &Compiled) -> Option<&'static str> {
    let ours = !c.headers.iter().any(|h| h.of_program());
    (cfg!(all(windows, target_arch = "x86_64")) && ours).then_some("-mcmodel=small")
}

/// gcc for Windows does not align the stack for vectors of 32 and 64 bytes, but saves them there with instructions that need it
/// (gcc bug 54412), so that `--native` programs crash. The assembler can use the unaligned forms, which are just as fast; one that
/// is too old for that (binutils before 2.38) leaves only vectors of 16 bytes. The answer is kept in the cache per compiler.
const NO_AVX: &str = "-mno-avx";
fn aligned_moves() -> Option<&'static str> {
    const MOVES: &str = "-Wa,-muse-unaligned-vector-move";
    static ANSWER: std::sync::OnceLock<Option<&'static str>> = std::sync::OnceLock::new();
    *ANSWER.get_or_init(|| {
        let (cc, ver) = find_cc().ok()?;
        if !cfg!(windows) || ver.contains("clang") {
            return None;
        }
        let dir = cache_dir();
        let note = dir.join(format!("unaligned-{}", &hash(&[&cc, &ver])[..16]));
        let known = std::fs::read_to_string(&note).ok().filter(|t| t == "yes" || t == "no");
        let yes = match known {
            Some(t) => t == "yes",
            None => {
                let _ = std::fs::create_dir_all(&dir);
                let stem = dir.join(format!("probe-{}", std::process::id()));
                let (c, o) = (stem.with_extension("c"), stem.with_extension("o"));
                let ok = std::fs::write(&c, "int cypra_probe;\n").is_ok()
                    && Command::new(&cc).args([MOVES, "-c"]).arg(&c).arg("-o").arg(&o).output().is_ok_and(|r| r.status.success());
                let _ = std::fs::remove_file(&c);
                let _ = std::fs::remove_file(&o);
                let _ = std::fs::write(&note, if ok { "yes" } else { "no" });
                ok
            }
        };
        Some(if yes { MOVES } else { NO_AVX })
    })
}

/// Unpacks and compiles the runtime once per compiler version and flag set.
fn runtime(cc: &str, ver: &str, f: &Flags, threads: bool, python: bool, tls: bool, blas: bool, dots: bool, fibers: bool) -> Result<(PathBuf, Vec<PathBuf>), String> {
    let all: String = RUNTIME.iter().map(|(n, t)| format!("{n}\n{t}")).collect();
    let dir = cache_dir().join(format!("rt-{}", &hash(&[&all])[..16]));
    std::fs::create_dir_all(&dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
    for (n, t) in RUNTIME {
        write_if_new(&dir.join(n), t).map_err(|e| format!("cannot write {n}: {e}"))?;
    }
    let rf = Flags { debug: false, fast: false, test: false, ..f.clone() };
    let mut opts: Vec<&str> = opt_flags(&rf).into_iter().map(|o| if o == "-O3" { "-O2" } else { o }).collect();
    if threads {
        opts.push("-DCY_MT");
    }
    let tag = hash(&[cc, ver, &opts.join(" ")])[..12].to_string();
    let mut objs = vec![];
    let mut jobs = vec![];
    for (n, _) in RUNTIME.iter().filter(|(n, _)| n.ends_with(".c") && (threads || *n != "thread.c") && (python || *n != "pybridge.c") && (tls || *n != "tls.c") && (blas || *n != "blas.c") && (dots || *n != "dots.c") && (fibers || *n != "fiber.c")) {
        let o = dir.join(format!("{}-{tag}.o", n.trim_end_matches(".c")));
        if !o.is_file() {
            if jobs.is_empty() {
                eprintln!("cypra: preparing the runtime (first run only)...");
            }
            let tmp = dir.join(format!("{}-{tag}-{}.o", n.trim_end_matches(".c"), std::process::id()));
            let mut own = vec![];
            if *n == "blas.c" || *n == "dots.c" {
                // it uses wide vectors whatever the program is compiled for
                match aligned_moves() {
                    Some(NO_AVX) => own.push("-DCY_NO_WIDE"),
                    Some(o) => own.push(o),
                    None => {}
                }
                own.push("-O3");
            } else {
                // pairs of words are read as one vector where they were written one by one, which stops the processor (see CyR in text.h)
                own.push("-fno-tree-slp-vectorize");
            }
            let ch = Command::new(cc).args(&opts).args(&own).arg("-c").arg(dir.join(n)).arg("-o").arg(&tmp).stderr(std::process::Stdio::piped()).spawn();
            jobs.push((ch.map_err(|e| format!("cannot run {cc}: {e}"))?, tmp, o.clone()));
        }
        objs.push(o);
    }
    for (ch, tmp, o) in jobs {
        let r = ch.wait_with_output().map_err(|e| e.to_string())?;
        if !r.status.success() {
            return Err(format!("the C compiler failed on the Cypra runtime:\n{}", String::from_utf8_lossy(&r.stderr)));
        }
        if std::fs::rename(&tmp, &o).is_err() && !o.is_file() {
            return Err(format!("cannot write {}", o.display()));
        }
    }
    Ok((dir, objs))
}

/// Finds the C compiler and compiles the runtime ahead of the first program.
pub fn warm_up(f: &Flags) {
    if let Ok((cc, ver)) = find_cc() {
        let _ = runtime(&cc, &ver, f, false, false, false, false, false, false);
    }
}

/// The same for all parts that need nothing but the C compiler, with and without threads: for whoever installs Cypra for others, as in an image of a container.
pub fn prepare(f: &Flags) -> Result<(), String> {
    let (cc, ver) = find_cc()?;
    [false, true].into_iter().try_for_each(|threads| runtime(&cc, &ver, f, threads, false, false, true, true, true).map(|_| ()))
}

fn header_text(c: &Compiled, src_dir: &Path) -> String {
    header_texts(c, src_dir).concat().into_iter().map(|(n, t)| format!("{n}\n{t}")).collect()
}

/// Options that let the C compiler find the headers of a program. Those of the standard library are unpacked for it.
fn include_options(c: &Compiled, src_dir: &Path) -> Result<Vec<std::ffi::OsString>, String> {
    let [of_std, _] = header_texts(c, src_dir);
    let mut dirs = vec![];
    if !of_std.is_empty() {
        let all: String = of_std.iter().map(|(n, t)| format!("{n}\n{t}")).collect();
        let dir = cache_dir().join(format!("std-{}", &hash(&[&all])[..16]));
        for (n, t) in &of_std {
            let p = dir.join("std").join(n);
            std::fs::create_dir_all(p.parent().unwrap()).and_then(|_| write_if_new(&p, t)).map_err(|e| format!("cannot write {}: {e}", p.display()))?;
        }
        dirs.push(dir);
    }
    dirs.extend(c.headers.iter().filter_map(|h| h.dir.clone()));
    dirs.push(src_dir.to_path_buf());
    dirs.dedup();
    Ok(dirs.into_iter().flat_map(|d| ["-I".into(), d.into_os_string()]).collect())
}

/// Size and time of the libraries that lie next to the program: a changed one means a new program.
fn library_stamps(c: &Compiled, src_dir: &Path) -> String {
    let files = c.links.iter().flat_map(|l| [format!("lib{l}.a"), format!("lib{l}.dll.a"), format!("{l}.lib"), format!("{l}.dll"), format!("lib{l}.so"), format!("lib{l}.dylib")]);
    files.filter_map(|f| {
        let m = std::fs::metadata(src_dir.join(&f)).ok()?;
        Some(format!("{f} {} {:?}\n", m.len(), m.modified().ok()))
    }).collect()
}

/// A folder that belongs to this build alone, and goes with it. THE RULE: a build links only files that lie here. In the cache other programs make room when it is
/// full, also while this one is being built, so what comes from there first gets a second name here.
struct OwnFolder(PathBuf);
impl OwnFolder {
    fn new() -> Result<OwnFolder, String> {
        static COUNT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
        let all = cache_dir().join("now");
        // builds that were killed leave theirs behind
        let old = |e: &std::fs::DirEntry| e.metadata().and_then(|m| m.modified()).is_ok_and(|t| t.elapsed().is_ok_and(|d| d.as_secs() > 24 * 3600));
        std::fs::read_dir(&all).into_iter().flatten().flatten().filter(old).for_each(|e| _ = std::fs::remove_dir_all(e.path()));
        let dir = all.join(format!("{}-{}", std::process::id(), COUNT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
        Ok(OwnFolder(dir))
    }
}
impl Drop for OwnFolder {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}
/// A second name for a file, or a copy where the disk knows no such thing. False when it is not there (any more).
fn second_name(from: &Path, to: &Path) -> bool {
    std::fs::hard_link(from, to).is_ok() || std::fs::copy(from, to).is_ok()
}

/// Compiles the files of a big program, several at a time. The cache keeps the results: after a change in the program only the files with
/// changed functions are compiled again.
fn compile_units(c: &Compiled, u: &cgen::Units, cc: &str, ver: &str, f: &Flags, include: &[std::ffi::OsString], headers: &str) -> Result<(OwnFolder, Vec<PathBuf>), String> {
    let dir = cache_dir().join("obj");
    std::fs::create_dir_all(&dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
    let own = OwnFolder::new()?;
    let ours: String = RUNTIME.iter().filter(|(n, _)| n.ends_with(".h")).map(|(n, t)| format!("{n}\n{t}")).collect();
    let same = hash(&[cc, ver, headers, &ours]);
    // the tables contain no code
    let jobs: Vec<(&str, Vec<&str>)> = std::iter::once((&u.tables[..], opt_flags(f).into_iter().filter(|o| *o != "-O3").collect()))
        .chain(u.files.iter().map(|t| (&t.text[..], opt_flags(f).into_iter().chain(direct_data(c)).chain(t.own.as_ref().map(|_| "-g1")).collect()))).collect();
    // The files with the most code come first: a big one that begins last keeps the others waiting. The objects keep their places, so the program stays the same.
    let mut order: Vec<usize> = (0..jobs.len()).collect();
    order.sort_by_key(|i| (std::cmp::Reverse(if *i == 0 { 0 } else { jobs[*i].0.len() }), *i));
    let next = std::sync::atomic::AtomicUsize::new(0);
    let fresh = std::sync::atomic::AtomicBool::new(false);
    let done: Vec<std::sync::Mutex<Result<PathBuf, String>>> = jobs.iter().map(|_| std::sync::Mutex::new(Err(String::new()))).collect();
    let work = || loop {
        let Some(i) = order.get(next.fetch_add(1, std::sync::atomic::Ordering::Relaxed)).copied() else { return };
        let (text, opts) = &jobs[i];
        let key = &hash(&[&same, &opts.join(" "), text])[..24];
        let (obj, mine) = (dir.join(format!("{key}.o")), own.0.join(format!("{i}.o")));
        let r = if second_name(&obj, &mine) {
            // the oldest files are dropped first
            let _ = std::fs::File::options().append(true).open(&obj).and_then(|o| o.set_modified(std::time::SystemTime::now()));
            Ok(mine)
        } else {
            // a debugger shows the C code
            let src = if f.debug || f.verbose { dir.join(format!("{key}.c")) } else { own.0.join(format!("{i}.c")) };
            fresh.store(true, std::sync::atomic::Ordering::Relaxed);
            let run = || -> Result<PathBuf, String> {
                write_if_new(&src, text).map_err(|e| format!("cannot write {}: {e}", src.display()))?;
                let mut cmd = Command::new(cc);
                cmd.args(opts).args(include).arg("-c").arg(&src).arg("-o").arg(&mine);
                if f.verbose {
                    eprintln!("{cmd:?}");
                }
                let r = cmd.output().map_err(|e| format!("cannot run {cc}: {e}"))?;
                if !r.status.success() {
                    return Err(format!("{}: {}", src.display(), String::from_utf8_lossy(&r.stderr)));
                }
                // for the next builds; this one does not need it there
                if std::fs::hard_link(&mine, &obj).is_err() && !obj.is_file() {
                    let part = dir.join(format!("{key}-{}-{i}.part", std::process::id()));
                    let _ = std::fs::copy(&mine, &part).and_then(|_| std::fs::rename(&part, &obj));
                }
                Ok(mine.clone())
            };
            let r = run();
            if r.is_err() {
                next.store(jobs.len(), std::sync::atomic::Ordering::Relaxed); // the others would be of no use
            }
            r
        };
        *done[i].lock().unwrap() = r;
    };
    let most = std::thread::available_parallelism().map_or(4, |n| n.get()).min(16).min(jobs.len());
    std::thread::scope(|s| (0..most).for_each(|_| { s.spawn(work); }));
    if fresh.load(std::sync::atomic::Ordering::Relaxed) {
        prune(&dir, 2000, 0);
    }
    let done: Vec<Result<PathBuf, String>> = done.into_iter().map(|d| d.into_inner().unwrap()).collect();
    if let Some(e) = done.iter().filter_map(|d| d.as_ref().err()).find(|e| !e.is_empty()) {
        return Err(e.clone());
    }
    Ok((own, done.into_iter().collect::<Result<_, _>>()?))
}

/// Back end: C to an executable at `out`.
pub fn link(c: &Compiled, f: &Flags, out: &Path, c_file: &Path, src_dir: &Path) -> Result<(), String> {
    if let Some(u) = &c.units {
        match link_from(c, Some(u), f, out, c_file, src_dir) {
            // tests set CYPRA_UNITS to see such an error
            Err(e) if std::env::var_os("CYPRA_UNITS").is_none() => {
                if f.verbose {
                    eprintln!("in one piece, because: {e}");
                }
            }
            r => return r,
        }
    }
    link_from(c, None, f, out, c_file, src_dir)
}

/// Can the program contain the C library? The system then has no libraries to find, map and connect before `main`, which was more than a third of the
/// time that a small program takes. Not when the program loads libraries while it runs (the C library does so to look up names of the net),
/// and only with glibc 2.34 or newer, where threads are a part of it. Many systems do not have the files for that: the answer is kept in the cache.
/// Not when it shares loops between the cores either: a loop that ends early tears threads out of the code of the program, but never out of the C library,
/// where they may hold the lock of malloc (in_program() in runtime/gc.c). Both have to be apart for that.
fn contains_libc(c: &Compiled, f: &Flags, src_dir: &Path) -> bool {
    // the last ones: a program may declare functions of the C library itself, and these load libraries, too
    const LOADS: [&str; 13] = ["dlopen", "dlsym", "cys_tls_", "cys_tcp_", "cys_udp_", "cys_resolve", "getaddrinfo", "getnameinfo", "gethostby", "getserv", "getpw", "getgr", "iconv"];
    if !cfg!(target_os = "linux") || f.debug || f.lines || c.python || uses_cores(&c.code) || !c.links.is_empty() || c.headers.iter().any(|h| h.of_program()) {
        return false;
    }
    let headers = header_text(c, src_dir);
    if LOADS.iter().any(|x| c.code.contains(x) || headers.contains(x)) {
        return false;
    }
    let Ok((cc, ver)) = find_cc() else { return false };
    let dir = cache_dir();
    let note = dir.join(format!("contained-{}", &hash(&[&cc, &ver])[..16]));
    match std::fs::read_to_string(&note) {
        Ok(t) if t == "yes" || t == "no" => return t == "yes",
        _ => {}
    }
    const PROBE: &str = "#include <math.h>\n#include <stdio.h>\n#if !__GLIBC_PREREQ(2, 34)\n#error too old\n#endif\nint main(int n, char** v) { return printf(\"%f\", sin(n)) < 0; }\n";
    let _ = std::fs::create_dir_all(&dir);
    let stem = dir.join(format!("contained-{}", std::process::id()));
    let (code, exe) = (stem.with_extension("c"), stem.with_extension("out"));
    let ok = std::fs::write(&code, PROBE).is_ok()
        && Command::new(&cc).arg(&code).args([CONTAINED, "-o"]).arg(&exe).arg("-lm").output().is_ok_and(|r| r.status.success())
        && Command::new(&exe).output().is_ok_and(|r| r.status.success());
    let _ = std::fs::remove_file(&code);
    let _ = std::fs::remove_file(&exe);
    let _ = std::fs::write(&note, if ok { "yes" } else { "no" });
    ok
}
const CONTAINED: &str = "-static-pie";

fn link_from(c: &Compiled, units: Option<&cgen::Units>, f: &Flags, out: &Path, c_file: &Path, src_dir: &Path) -> Result<(), String> {
    let (cc, ver) = find_cc()?;
    let (rt, objs) = runtime(&cc, &ver, f, c.threads, c.python, c.code.contains("cys_tls_"), uses_blas(&c.code), uses_dots(&c.code), c.code.contains("cys_fiber_"))?;
    let mut include = vec!["-I".into(), rt.into_os_string()];
    include.extend(include_options(c, src_dir)?);
    // GNU ld on Windows cannot open file names outside the ANSI code page
    let direct = out.to_str().is_some_and(|s| s.is_ascii());
    let staged = c_file.with_extension(if cfg!(windows) { "out.exe" } else { "out" });
    let target = if direct { out } else { &staged };
    let mut cmd = Command::new(&cc);
    cmd.args(opt_flags(f));
    let mut _own = None; // goes when the program is linked
    match units {
        Some(u) => {
            let (own, objects) = compile_units(c, u, &cc, &ver, f, &include, &header_text(c, src_dir))?;
            _own = Some(own);
            cmd.args(objects)
        }
        None => {
            std::fs::write(c_file, &c.code).map_err(|e| format!("cannot write {}: {e}", c_file.display()))?;
            cmd.args(&include).args(f.lines.then_some("-g1")).arg(c_file)
        }
    };
    cmd.args(&objs).arg("-o").arg(target);
    if cfg!(windows) {
        cmd.args(["-Wl,--stack,268435456", "-static-libgcc"]);
        if c.threads {
            cmd.arg("-static");
        }
    } else {
        cmd.args(["-lpthread", "-ldl"]);
    }
    cmd.arg("-lm");
    if !f.debug && !f.lines {
        cmd.arg("-s");
    }
    if !c.links.is_empty() {
        cmd.arg("-L").arg(if src_dir.as_os_str().is_empty() { Path::new(".") } else { src_dir }); // libraries next to the program
    }
    if cfg!(windows) && c.threads && !c.links.is_empty() {
        cmd.arg("-Wl,-Bdynamic"); // -static above is for the libraries of GCC; those of the program may be DLLs
    }
    // modules of the library that have a part for Windows name its libraries, too
    let windows_only = |l: &str| matches!(l, "ole32" | "user32" | "gdi32" | "opengl32" | "winmm" | "shell32" | "dwmapi" | "imm32" | "usp10" | "avrt");
    for l in c.links.iter().filter(|l| cfg!(windows) || !windows_only(l)) {
        cmd.arg(format!("-l{l}"));
    }
    if cfg!(windows) && c.threads && !c.links.is_empty() {
        cmd.arg("-Wl,-Bstatic");
    }
    let contained = contains_libc(c, f, src_dir);
    let mut whole = Command::new(&cc);
    whole.args(cmd.get_args()).arg(CONTAINED);
    if f.verbose {
        eprintln!("{:?}", if contained { &whole } else { &cmd });
    }
    let whole = contained.then(|| whole.output().ok()).flatten().filter(|r| r.status.success());
    let r = whole.map_or_else(|| cmd.output(), Ok).map_err(|e| format!("cannot run {cc}: {e}"))?;
    if !r.status.success() {
        let text = String::from_utf8_lossy(&r.stderr);
        let short: Vec<&str> = text.lines().take(40).collect();
        if short.iter().all(|l| l.trim().is_empty()) {
            let how = r.status.code().map_or("a signal".to_string(), |c| format!("status {c}"));
            return Err(format!("the C compiler was stopped before it finished ({how}): by a time limit, for lack of memory, or by hand"));
        }
        return Err(format!("the C compiler rejected the generated code; this is a bug in Cypra (kept in {}):\n{}", c_file.display(), short.join("\n")));
    }
    if !direct {
        std::fs::copy(&staged, out).map_err(|e| format!("cannot write {}: {e}", out.display()))?;
        let _ = std::fs::remove_file(&staged);
    }
    Ok(())
}

/// Builds into the cache (or reuses it) and returns the executable, and the code it was made from.
pub fn build_cached(path: &str, text: String, f: &Flags) -> Result<(PathBuf, Compiled), String> {
    let color = use_color();
    let c = compile(path, text, f).map_err(|e| render(&e, color))?;
    let (cc, ver) = find_cc()?;
    let rt: String = RUNTIME.iter().map(|(n, t)| format!("{n}\n{t}")).collect();
    let src = Path::new(path).parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."));
    let code = c.units.as_ref().map(|u| u.files.iter().map(|f| &f.text[..]).chain([&u.tables[..]]).collect::<String>());
    let key = hash(&[code.as_ref().unwrap_or(&c.code), &rt, &cc, &ver, &opt_flags(f).join(" "), if contains_libc(&c, f, src) { CONTAINED } else { "" }, &c.links.join(" "), &header_text(&c, src), &library_stamps(&c, src)]);
    let dir = cache_dir().join("bin");
    std::fs::create_dir_all(&dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
    let stem: String = Path::new(path).file_stem().map(|s| s.to_string_lossy().chars().filter(|c| c.is_ascii_alphanumeric() || *c == '_').collect()).unwrap_or_default();
    let exe = dir.join(format!("{stem}-{}{}", &key[..20], std::env::consts::EXE_SUFFIX));
    if exe.is_file() {
        used_now(&exe);
        return Ok((exe, c));
    }
    prune(&dir, 200, 600);
    let tmp = dir.join(format!("{stem}-{}-{}{}", &key[..20], std::process::id(), std::env::consts::EXE_SUFFIX));
    let cf = tmp.with_extension("c");
    link(&c, f, &tmp, &cf, src)?;
    if !f.debug {
        let _ = std::fs::remove_file(&cf);
    }
    if std::fs::rename(&tmp, &exe).is_err() {
        return Ok((if exe.is_file() { exe } else { tmp }, c));
    }
    Ok((exe, c))
}

/// Makes this file of the cache the newest one. Not by opening it for writing: the system starts no program that is open so.
fn used_now(p: &Path) {
    let mut how = std::fs::File::options();
    #[cfg(windows)]
    std::os::windows::fs::OpenOptionsExt::access_mode(&mut how, 0x100); // FILE_WRITE_ATTRIBUTES
    #[cfg(not(windows))]
    how.read(true);
    let _ = how.open(p).and_then(|o| o.set_modified(std::time::SystemTime::now()));
}

/// Keeps a folder of the cache small: drops the oldest files when there are more than `most`, but none that was used in the last `seconds`: somebody may be about to start it.
fn prune(dir: &Path, most: usize, seconds: u64) {
    let Ok(rd) = std::fs::read_dir(dir) else { return };
    let mut v: Vec<_> = rd.flatten().filter_map(|e| Some((e.metadata().ok()?.modified().ok()?, e.path()))).collect();
    if v.len() > most {
        v.sort();
        for (_, p) in v.iter().take(v.len() - most * 3 / 4).filter(|x| seconds == 0 || x.0.elapsed().is_ok_and(|d| d.as_secs() > seconds)) {
            let _ = std::fs::remove_file(p);
        }
    }
}
