//! `cypra lsp`: a language server on standard input and output.
//!
//! Two processes: the one the editor started passes messages on to a worker (`cypra lsp --worker`) that does all the work.
//! Endless recursion of the checker on half-written code kills a process and cannot be caught; when that happens the
//! first process answers what is open, starts a new worker and gives it the documents again.
//! In the worker every analysis has its own thread: the table of sources is thread-local, so its memory goes away with
//! the thread, and ordinary panics stay there.
mod docs;
pub mod index;

use crate::json::Json;
use crate::obj;
use index::*;
use std::collections::HashMap;
use std::io::{BufRead, Write};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{channel, RecvTimeoutError};
use std::sync::Arc;
use std::time::{Duration, Instant};

const DEBOUNCE: Duration = Duration::from_millis(180);
const LIMIT: Duration = Duration::from_secs(10);

/// Runs `f` on a fresh thread; None when it crashed or took too long.
fn isolated<T: Send + 'static>(f: impl FnOnce() -> T + Send + 'static) -> Option<T> {
    let (tx, rx) = channel();
    let t = std::thread::Builder::new().stack_size(256 << 20).spawn(move || {
        let _ = tx.send(f());
    });
    t.ok()?;
    rx.recv_timeout(LIMIT).ok()
}

struct Doc {
    path: String,
    text: String,
    version: Json,
    /// Lines of `text`, to convert between code points and UTF-16.
    lines: Vec<String>,
    /// Matches `text`.
    now: Option<Arc<Analysis>>,
    /// The last one whose file could be parsed at all.
    good: Option<Arc<Analysis>>,
    due: Option<Instant>,
}

fn split(text: &str) -> Vec<String> {
    text.split('\n').map(|l| l.trim_end_matches('\r').to_string()).collect()
}

impl Doc {
    /// From the `textDocument` of a didOpen message.
    fn open(uri: &str, d: &Json) -> Doc {
        let mut doc = Doc { path: uri_to_path(uri), text: String::new(), version: Json::Null, lines: vec![], now: None, good: None, due: None };
        doc.set(d.get("text").str().unwrap_or("").to_string());
        doc.version = d.get("version").clone();
        doc
    }
    /// Applies the parameters of a didChange message.
    fn change(&mut self, p: &Json) {
        for c in p.get("contentChanges").arr() {
            let t = c.get("text").str().unwrap_or("").to_string();
            let text = match c.get("range") {
                Json::Null => t,
                r => replace(self, r, &t),
            };
            self.set(text);
        }
        self.version = p.get("textDocument").get("version").clone();
    }
    /// A didOpen message with the current text.
    fn reopen(&self, uri: &str) -> Json {
        let d = obj! { "uri": uri, "languageId": "cypra", "version": self.version.clone(), "text": self.text.as_str() };
        obj! { "jsonrpc": "2.0", "method": "textDocument/didOpen", "params": obj! { "textDocument": d } }
    }
    fn set(&mut self, text: String) {
        // The compiler ignores a byte order mark and so do its columns.
        self.lines = split(text.strip_prefix('\u{feff}').unwrap_or(&text));
        self.text = text;
        self.now = None;
        self.due = Some(Instant::now() + DEBOUNCE);
    }
    /// 1-based line and column in code points of a protocol position.
    fn pos(&self, p: &Json) -> (u32, u32) {
        let line = p.get("line").num().unwrap_or(0);
        let want = p.get("character").num().unwrap_or(0);
        let (mut units, mut col) = (0, 1);
        for c in self.lines.get(line).map_or("", |l| l.as_str()).chars() {
            if units >= want {
                break;
            }
            units += c.len_utf16();
            col += 1;
        }
        (line as u32 + 1, col)
    }
    fn range(&self, line: u32, col: u32, len: u32) -> Json {
        range_in(self.lines.get(line as usize - 1).map_or("", |l| l), line, col, len)
    }
}

fn range_in(text: &str, line: u32, col: u32, len: u32) -> Json {
    let units = |n: u32| text.chars().take(n as usize).map(|c| c.len_utf16()).sum::<usize>();
    let (a, b) = (units(col.saturating_sub(1)), units(col.saturating_sub(1) + len));
    let l = line.saturating_sub(1) as usize;
    obj! { "start": obj! { "line": l, "character": a }, "end": obj! { "line": l, "character": b.max(a) } }
}

/// `file:///c%3A/dir/x.cyp` to `c:/dir/x.cyp`.
fn uri_to_path(uri: &str) -> String {
    let Some(rest) = uri.strip_prefix("file://") else { return uri.to_string() };
    let mut out = vec![];
    let b = rest.as_bytes();
    let mut i = 0;
    while i < b.len() {
        let hex = |k: usize| b.get(k).and_then(|c| (*c as char).to_digit(16));
        if let (b'%', Some(h), Some(l)) = (b[i], hex(i + 1), hex(i + 2)) {
            out.push((h * 16 + l) as u8);
            i += 3;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    let s = String::from_utf8_lossy(&out).to_string();
    match s.strip_prefix('/') {
        Some(d) if d.as_bytes().get(1) == Some(&b':') => d.to_string(),
        None => format!("//{s}"), // a share: file://server/dir
        _ => s,
    }
}

fn path_to_uri(p: &str) -> String {
    let full = if Path::new(p).is_absolute() { PathBuf::from(p) } else { std::env::current_dir().unwrap_or_default().join(p) };
    let s = full.to_string_lossy().replace('\\', "/");
    let s = s.strip_prefix("//?/").unwrap_or(&s);
    let mut out = String::from(if let Some(share) = s.strip_prefix("//") {
        return format!("file://{}", encode(share));
    } else if s.starts_with('/') {
        "file://"
    } else {
        "file:///"
    });
    out.push_str(&encode(s));
    out
}
fn encode(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'/' | b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

/// The embedded standard library has no files; go-to-definition writes a copy into the cache folder.
fn real_path(p: &str) -> Option<String> {
    let Some(rel) = p.strip_prefix("<std>/") else { return Some(p.to_string()) };
    let text = crate::loader::STD.iter().find(|(n, _)| *n == rel)?.1;
    let f = crate::driver::cache_dir().join("std-source").join(rel);
    if !std::fs::read_to_string(&f).is_ok_and(|t| t == text) {
        std::fs::create_dir_all(f.parent()?).ok()?;
        std::fs::write(&f, text).ok()?;
    }
    Some(f.to_string_lossy().replace('\\', "/"))
}

#[derive(Default)]
struct Server {
    docs: HashMap<String, Doc>,
    stopping: bool,
}

fn send(v: Json) {
    write_message(&mut std::io::stdout().lock(), &v);
}
fn write_message(o: &mut impl Write, v: &Json) {
    let t = v.text();
    let _ = write!(o, "Content-Length: {}\r\n\r\n{t}", t.len()).and_then(|_| o.flush());
}

/// One message; Ok(None) at the end of the input.
fn read_message(r: &mut impl BufRead) -> std::io::Result<Option<Result<Json, String>>> {
    let mut len = None;
    loop {
        let mut l = vec![];
        if r.read_until(b'\n', &mut l)? == 0 {
            return Ok(None);
        }
        let l = String::from_utf8_lossy(&l).trim().to_string();
        if l.is_empty() {
            if len.is_some() {
                break;
            }
            continue;
        }
        if let Some((k, v)) = l.split_once(':') {
            if k.eq_ignore_ascii_case("content-length") {
                len = v.trim().parse::<usize>().ok().filter(|n| *n < 1 << 30);
            }
        }
    }
    let mut b = vec![0; len.unwrap()];
    r.read_exact(&mut b)?;
    Ok(Some(String::from_utf8(b).map_err(|_| "invalid UTF-8".to_string()).and_then(|t| Json::parse(&t))))
}

pub fn main(args: &[String]) -> i32 {
    match args {
        [] => supervise(),
        [a] if a == "--worker" => work(),
        // some editors add this one by themselves
        [a] if a == "--stdio" => supervise(),
        _ => {
            eprintln!("usage: cypra lsp\n  A language server; editors start it and talk to it on standard input and output.");
            2
        }
    }
}

/// What the first process knows about an open document.
struct Held {
    doc: Doc,
    /// The worker died on this text: it gets the document again after the next change.
    poison: bool,
}

struct Worker {
    process: std::process::Child,
    stdin: std::process::ChildStdin,
    generation: u32,
}

enum Event {
    Editor(Result<Json, String>),
    EditorGone,
    Worker(u32, Json),
    WorkerGone(u32),
}

fn start_worker(generation: u32, tx: &std::sync::mpsc::Sender<Event>) -> std::io::Result<Worker> {
    use std::process::{Command, Stdio};
    let mut p = Command::new(std::env::current_exe()?).args(["lsp", "--worker"]).stdin(Stdio::piped()).stdout(Stdio::piped()).spawn()?;
    let (stdin, stdout) = (p.stdin.take().unwrap(), p.stdout.take().unwrap());
    let tx = tx.clone();
    std::thread::spawn(move || {
        let mut r = std::io::BufReader::new(stdout);
        while let Ok(Some(m)) = read_message(&mut r) {
            if let Ok(m) = m {
                if tx.send(Event::Worker(generation, m)).is_err() {
                    return;
                }
            }
        }
        let _ = tx.send(Event::WorkerGone(generation));
    });
    Ok(Worker { process: p, stdin, generation })
}

fn supervise() -> i32 {
    let (tx, rx) = channel();
    let mut w = match start_worker(0, &tx) {
        Ok(w) => w,
        Err(e) => {
            eprintln!("cypra lsp: cannot start: {e}");
            return 1;
        }
    };
    let input = tx.clone();
    std::thread::spawn(move || {
        let mut r = std::io::BufReader::new(std::io::stdin());
        while let Ok(Some(m)) = read_message(&mut r) {
            if input.send(Event::Editor(m)).is_err() {
                return;
            }
        }
        let _ = input.send(Event::EditorGone);
    });
    let mut docs: HashMap<String, Held> = HashMap::new();
    let mut pending: Vec<(Json, Instant)> = vec![];
    let mut hello = Json::Null; // the editor's `initialize`, for new workers
    let mut last = String::new(); // document of the last message
    let mut stopping = false;
    let answer = |id: &Json| send(obj! { "jsonrpc": "2.0", "id": id.clone(), "result": Json::Null });
    loop {
        let wait = pending.first().map_or(Duration::from_secs(3600), |p| (p.1 + LIMIT * 2).saturating_duration_since(Instant::now()));
        match rx.recv_timeout(wait) {
            Err(RecvTimeoutError::Timeout) => {
                if !pending.is_empty() {
                    let _ = w.process.kill(); // hangs; its end arrives as an event
                    pending[0].1 = Instant::now();
                }
            }
            Err(RecvTimeoutError::Disconnected) | Ok(Event::EditorGone) => {
                let _ = w.process.kill();
                let _ = w.process.wait();
                return !stopping as i32;
            }
            Ok(Event::Editor(Err(e))) => send(obj! { "jsonrpc": "2.0", "id": Json::Null, "error": obj! { "code": Json::Num(-32700.0), "message": e } }),
            Ok(Event::Editor(Ok(m))) => {
                let method = m.get("method").str().unwrap_or("").to_string();
                let uri = m.get("params").get("textDocument").get("uri").str().unwrap_or("").to_string();
                let id = m.get("id").clone();
                match method.as_str() {
                    "exit" => {
                        write_message(&mut w.stdin, &m);
                        let _ = w.process.wait();
                        return !stopping as i32;
                    }
                    "initialize" => hello = m.clone(),
                    "shutdown" => stopping = true,
                    "textDocument/didOpen" => {
                        docs.insert(uri.clone(), Held { doc: Doc::open(&uri, m.get("params").get("textDocument")), poison: false });
                    }
                    "textDocument/didClose" => {
                        docs.remove(&uri);
                    }
                    "textDocument/didChange" => {
                        if let Some(h) = docs.get_mut(&uri) {
                            h.doc.change(m.get("params"));
                            if std::mem::take(&mut h.poison) {
                                last = uri;
                                write_message(&mut w.stdin, &h.doc.reopen(&last));
                                continue;
                            }
                        }
                    }
                    _ if docs.get(&uri).is_some_and(|h| h.poison) => {
                        if id != Json::Null {
                            answer(&id);
                        }
                        continue;
                    }
                    _ => {}
                }
                if !uri.is_empty() {
                    last = uri;
                }
                if id != Json::Null && !method.is_empty() {
                    pending.push((id, Instant::now()));
                }
                write_message(&mut w.stdin, &m);
            }
            Ok(Event::Worker(g, m)) => {
                if g != w.generation || m.get("id").str() == Some("again") {
                    continue;
                }
                pending.retain(|p| p.0 != *m.get("id") || *m.get("id") == Json::Null);
                send(m);
            }
            Ok(Event::WorkerGone(g)) if g == w.generation => {
                let _ = w.process.wait();
                if hello == Json::Null || stopping {
                    return !stopping as i32;
                }
                eprintln!("cypra lsp: the compiler crashed on {last}; starting again");
                for (id, _) in pending.drain(..) {
                    answer(&id);
                }
                w = match start_worker(g + 1, &tx) {
                    Ok(w) => w,
                    Err(e) => {
                        eprintln!("cypra lsp: cannot start again: {e}");
                        return 1;
                    }
                };
                write_message(&mut w.stdin, &obj! { "jsonrpc": "2.0", "id": "again", "method": "initialize", "params": hello.get("params").clone() });
                for (u, h) in &mut docs {
                    if *u == last {
                        h.poison = true;
                        let note = "the compiler crashed on this version of the file (please report it); it is checked again after the next change";
                        let d = obj! { "range": h.doc.range(1, 1, 1), "severity": 2usize, "source": "cypra", "message": note };
                        send(obj! { "jsonrpc": "2.0", "method": "textDocument/publishDiagnostics", "params": obj! { "uri": u.as_str(), "version": h.doc.version.clone(), "diagnostics": vec![d] } });
                    } else {
                        write_message(&mut w.stdin, &h.doc.reopen(u));
                    }
                }
            }
            Ok(Event::WorkerGone(_)) => {}
        }
    }
}

fn work() -> i32 {
    // A crash of the checker is reported in one line on standard error, which editors show in a log.
    std::panic::set_hook(Box::new(|p| eprintln!("cypra lsp: internal error while analysing: {p}")));
    let (tx, rx) = channel();
    std::thread::spawn(move || {
        let mut r = std::io::BufReader::new(std::io::stdin());
        while let Ok(Some(m)) = read_message(&mut r) {
            if tx.send(m).is_err() {
                break;
            }
        }
    });
    let mut s = Server::default();
    loop {
        let due = s.docs.values().filter_map(|d| d.due).min();
        let m = match due {
            None => rx.recv().map_err(|_| RecvTimeoutError::Disconnected),
            Some(t) => rx.recv_timeout(t.saturating_duration_since(Instant::now())),
        };
        match m {
            Ok(Ok(m)) => {
                if m.get("method").str() == Some("exit") {
                    return !s.stopping as i32;
                }
                s.handle(&m);
            }
            Ok(Err(e)) => send(obj! { "jsonrpc": "2.0", "id": Json::Null, "error": obj! { "code": Json::Num(-32700.0), "message": e } }),
            Err(RecvTimeoutError::Timeout) => {
                let now = Instant::now();
                let late: Vec<String> = s.docs.iter().filter(|(_, d)| d.due.is_some_and(|t| t <= now)).map(|(u, _)| u.clone()).collect();
                late.iter().for_each(|u| {
                    s.fresh(u);
                });
            }
            Err(RecvTimeoutError::Disconnected) => return !s.stopping as i32,
        }
    }
}

impl Server {
    fn handle(&mut self, m: &Json) {
        let Some(method) = m.get("method").str() else { return }; // a response: nothing was asked
        let p = m.get("params");
        let id = m.get("id");
        if *id == Json::Null {
            self.notify(method, p);
            return;
        }
        let r = self.request(method, p);
        send(match r {
            Some(r) => obj! { "jsonrpc": "2.0", "id": id.clone(), "result": r },
            None => obj! { "jsonrpc": "2.0", "id": id.clone(), "error": obj! { "code": Json::Num(-32601.0), "message": format!("cypra lsp does not support {method}") } },
        });
    }

    fn notify(&mut self, method: &str, p: &Json) {
        let d = p.get("textDocument");
        let uri = d.get("uri").str().unwrap_or("").to_string();
        match method {
            "textDocument/didOpen" => {
                self.docs.insert(uri.clone(), Doc::open(&uri, d));
                self.fresh(&uri);
            }
            "textDocument/didChange" => {
                if let Some(doc) = self.docs.get_mut(&uri) {
                    doc.change(p);
                }
            }
            "textDocument/didSave" => {
                // Other files may have changed too: imports are read from disk.
                let all: Vec<String> = self.docs.keys().cloned().collect();
                for u in all {
                    if let Some(doc) = self.docs.get_mut(&u) {
                        doc.now = None;
                        doc.due = Some(Instant::now());
                    }
                }
                self.fresh(&uri);
            }
            "textDocument/didClose" => {
                self.docs.remove(&uri);
                send(obj! { "jsonrpc": "2.0", "method": "textDocument/publishDiagnostics", "params": obj! { "uri": uri, "diagnostics": Json::Arr(vec![]) } });
            }
            _ => {}
        }
    }

    /// The analysis of the current text; publishes diagnostics when it is new.
    fn fresh(&mut self, uri: &str) -> Option<Arc<Analysis>> {
        let doc = self.docs.get_mut(uri)?;
        doc.due = None;
        if let Some(a) = &doc.now {
            return Some(a.clone());
        }
        let (path, text) = (doc.path.clone(), doc.text.clone());
        let a = match isolated(move || analyse(&path, &text)) {
            Some(a) => a,
            None => Analysis {
                text: doc.text.clone(),
                diags: vec![Diag { line: 1, col: 1, len: 1, msg: "internal error: Cypra could not analyse this file (please report it)".into(), notes: vec![] }],
                ..Analysis::default()
            },
        };
        let a = Arc::new(a);
        if !a.marks.is_empty() || doc.good.is_none() {
            doc.good = Some(a.clone());
        }
        doc.now = Some(a.clone());
        let doc = &self.docs[uri];
        let list: Vec<Json> = a.diags.iter().map(|d| self.diagnostic(doc, d)).collect();
        let mut params = vec![("uri".to_string(), Json::from(uri)), ("diagnostics".to_string(), Json::Arr(list))];
        if doc.version != Json::Null {
            params.push(("version".into(), doc.version.clone()));
        }
        send(obj! { "jsonrpc": "2.0", "method": "textDocument/publishDiagnostics", "params": Json::Obj(params) });
        Some(a)
    }

    fn diagnostic(&self, doc: &Doc, d: &Diag) -> Json {
        let related: Vec<Json> = d.notes.iter().filter_map(|(m, l)| Some(obj! { "location": self.location(l)?, "message": m.as_str() })).collect();
        obj! {
            "range": doc.range(d.line, d.col, d.len.max(1)), "severity": 1usize, "source": "cypra", "message": d.msg.as_str(),
            "relatedInformation": related,
        }
    }

    fn location(&self, l: &Loc) -> Option<Json> {
        let path = real_path(&l.path)?;
        // Prefer the editor's version of a file.
        let same = |a: &str| a.replace('\\', "/").eq_ignore_ascii_case(&path);
        if let Some((u, d)) = self.docs.iter().find(|(_, d)| same(&d.path)) {
            return Some(obj! { "uri": u.as_str(), "range": d.range(l.line, l.col, l.len) });
        }
        let text = std::fs::read_to_string(&path).ok()?;
        let line = text.strip_prefix('\u{feff}').unwrap_or(&text).lines().nth(l.line as usize - 1).unwrap_or("").to_string();
        Some(obj! { "uri": path_to_uri(&path), "range": range_in(&line, l.line, l.col, l.len) })
    }

    /// The marked name under the cursor. While the file cannot be parsed, unchanged lines use the last good analysis.
    fn mark(&mut self, p: &Json) -> Option<(String, Arc<Analysis>, Mark)> {
        let uri = p.get("textDocument").get("uri").str()?.to_string();
        let a = self.fresh(&uri)?;
        let doc = &self.docs[&uri];
        let (line, col) = doc.pos(p.get("position"));
        let hit = |a: &Analysis, line: u32| {
            let v = a.marks.iter().filter(|m| m.line == line && m.col <= col && col <= m.col + m.len);
            // at the border of two names prefer the one that starts here
            v.max_by_key(|m| m.col).cloned()
        };
        if !a.marks.is_empty() {
            return hit(&a, line).map(|m| (uri, a.clone(), m));
        }
        let old = doc.good.clone()?;
        let was = split(&old.text);
        let text = doc.lines.get(line as usize - 1)?;
        let shift = doc.lines.len() as i64 - was.len() as i64;
        for l in [line as i64, line as i64 - shift] {
            if l > 0 && was.get(l as usize - 1) == Some(text) {
                if let Some(mut m) = hit(&old, l as u32) {
                    m.line = line;
                    return Some((uri, old, m));
                }
            }
        }
        None
    }

    fn request(&mut self, method: &str, p: &Json) -> Option<Json> {
        let uri = p.get("textDocument").get("uri").str().unwrap_or("").to_string();
        Some(match method {
            "initialize" => {
                obj! {
                    "capabilities": obj! {
                        "textDocumentSync": obj! { "openClose": true, "change": 2usize, "save": true },
                        "hoverProvider": true,
                        "definitionProvider": true,
                        "referencesProvider": true,
                        "documentHighlightProvider": true,
                        "documentSymbolProvider": true,
                        "documentFormattingProvider": true,
                        "inlayHintProvider": true,
                        "completionProvider": obj! { "triggerCharacters": vec![Json::from(".")] },
                        "signatureHelpProvider": obj! { "triggerCharacters": vec![Json::from("("), Json::from(",")] },
                    },
                    "serverInfo": obj! { "name": "cypra", "version": env!("CARGO_PKG_VERSION") },
                }
            }
            "shutdown" => {
                self.stopping = true;
                Json::Null
            }
            "textDocument/hover" => self
                .mark(p)
                .map(|(uri, _, m)| obj! { "contents": obj! { "kind": "markdown", "value": &*m.hover }, "range": self.docs[&uri].range(m.line, m.col, m.len) })
                .into(),
            "textDocument/definition" => self.mark(p).and_then(|(_, _, m)| self.location(&m.def?)).into(),
            "textDocument/references" | "textDocument/documentHighlight" => {
                let Some((uri, a, m)) = self.mark(p) else { return Some(Json::Arr(vec![])) };
                let Some(def) = &m.def else { return Some(Json::Arr(vec![])) };
                let doc = &self.docs[&uri];
                let same = a.marks.iter().filter(|x| x.def.as_ref() == Some(def)).map(|x| doc.range(x.line, x.col, x.len));
                Json::Arr(if method.ends_with("references") { same.map(|r| obj! { "uri": uri.as_str(), "range": r }).collect() } else { same.map(|r| obj! { "range": r }).collect() })
            }
            "textDocument/documentSymbol" => {
                let a = self.fresh(&uri);
                let Some(doc) = self.docs.get(&uri) else { return Some(Json::Null) };
                let a = a.filter(|a| !a.symbols.is_empty()).or(doc.good.clone());
                Json::Arr(a.iter().flat_map(|a| &a.symbols).map(|s| symbol(doc, s)).collect())
            }
            "textDocument/inlayHint" => {
                let a = self.fresh(&uri);
                let Some(doc) = self.docs.get(&uri) else { return Some(Json::Null) };
                let (from, to) = (p.get("range").get("start").get("line").num().unwrap_or(0), p.get("range").get("end").get("line").num().unwrap_or(usize::MAX));
                let hints = a.iter().flat_map(|a| &a.marks).filter(|m| (from..=to).contains(&(m.line as usize - 1))).filter_map(|m| {
                    let t = m.inlay.as_ref()?;
                    Some(obj! { "position": doc.range(m.line, m.col, m.len).get("end").clone(), "label": format!(": {t}"), "kind": 1usize })
                });
                Json::Arr(hints.collect())
            }
            "textDocument/completion" => self.completion(&uri, p),
            "textDocument/signatureHelp" => self.signature(&uri, p).into(),
            "textDocument/formatting" => self.format(&uri).into(),
            _ => return None,
        })
    }

    fn format(&mut self, uri: &str) -> Option<Json> {
        let doc = self.docs.get(uri)?;
        let (text, path) = (doc.text.clone(), doc.path.clone());
        let new = isolated(move || {
            let id = crate::diag::add_source(path, text.clone());
            crate::fmt::format_text(&text, id).ok()
        })??;
        if new == doc.text {
            return Some(Json::Arr(vec![]));
        }
        // Replace only the lines in the middle that differ, so that the cursor stays where it is.
        let (old, new): (Vec<&str>, Vec<&str>) = (doc.text.split('\n').collect(), new.split('\n').collect());
        let head = old.iter().zip(&new).take_while(|(a, b)| a == b).count();
        let tail = old[head..].iter().rev().zip(new[head..].iter().rev()).take_while(|(a, b)| a == b).count();
        let (oe, ne) = (old.len() - tail, new.len() - tail);
        let at = |l: usize, c: usize| obj! { "line": l, "character": c };
        let mut text = new[head..ne].join("\n");
        let end = if oe < old.len() {
            if ne > head {
                text.push('\n');
            }
            at(oe, 0)
        } else {
            at(oe - 1, old[oe - 1].chars().map(char::len_utf16).sum())
        };
        let mut start = at(head, 0);
        if head == old.len() || (oe == old.len() && ne == head && head > 0) {
            // lines were added or removed at the very end
            let l = head - 1;
            start = at(l, old[l].chars().map(char::len_utf16).sum());
            if ne > head {
                text.insert(0, '\n');
            }
        }
        Some(Json::Arr(vec![obj! { "range": obj! { "start": start, "end": end }, "newText": text }]))
    }

    fn completion(&mut self, uri: &str, p: &Json) -> Json {
        let Some(doc) = self.docs.get(uri) else { return Json::Null };
        let (line, col) = doc.pos(p.get("position"));
        let chars: Vec<char> = doc.lines.get(line as usize - 1).map_or("", |l| l).chars().collect();
        let at = (col as usize - 1).min(chars.len());
        let head: String = chars[..at].iter().collect();
        if in_text(&chars[..at]) {
            return Json::Arr(vec![]);
        }
        let (path, text) = (doc.path.clone(), doc.text.strip_prefix('\u{feff}').unwrap_or(&doc.text).to_string());
        let mut w = at;
        while w > 0 && (chars[w - 1].is_alphanumeric() || chars[w - 1] == '_') {
            w -= 1;
        }
        let trimmed = head.trim_start();
        let words: Vec<&str> = trimmed.split_whitespace().collect();
        let items = if let ("from", Some(i)) = (words.first().copied().unwrap_or(""), words.iter().position(|w| *w == "import")) {
            if i != 2 { vec![] } else { let m = words[1].to_string(); isolated(move || exports(&path, &m)).unwrap_or_default() }
        } else if matches!(words.first(), Some(&("import" | "from"))) && trimmed.contains(' ') {
            modules(Path::new(&path), &chars[..at].iter().collect::<String>())
        } else if w > 0 && chars[w - 1] == '.' && !(w > 1 && chars[w - 2] == '.') {
            isolated(move || members_at(&path, &text, line, w - if w > 1 && chars[w - 2] == '?' { 2 } else { 1 })).unwrap_or_default()
        } else if w > 0 && chars[w - 1].is_ascii_digit() || ["def", "class", "struct", "enum", "trait"].iter().any(|k| words.len() <= 2 && words.first() == Some(k)) {
            vec![]
        } else {
            self.names_at(uri, line)
        };
        let items = items.into_iter().map(|c| {
            let mut v = vec![("label".to_string(), Json::from(c.label)), ("kind".into(), Json::from(c.kind))];
            if !c.detail.is_empty() {
                v.push(("detail".into(), c.detail.into()));
            }
            if !c.doc.is_empty() {
                v.push(("documentation".into(), obj! { "kind": "markdown", "value": c.doc }));
            }
            Json::Obj(v)
        });
        obj! { "isIncomplete": false, "items": Json::Arr(items.collect()) }
    }

    /// Everything that can be named on a line: locals (inner functions first), module names, builtins, keywords.
    fn names_at(&mut self, uri: &str, line: u32) -> Vec<Comp> {
        let a = self.fresh(uri).filter(|a| !a.names.is_empty()).or_else(|| self.docs.get(uri)?.good.clone());
        let indent = self.docs.get(uri).and_then(|d| d.lines.get(line as usize - 1)).map_or(0, |l| l.chars().take_while(|c| c.is_whitespace()).count() as u32);
        let mut out: Vec<Comp> = vec![];
        let mut seen = std::collections::HashSet::new();
        let mut add = |c: Comp| {
            if seen.insert(c.label.clone()) {
                out.push(c);
            }
        };
        if let Some(a) = &a {
            let mut inside: Vec<_> = a.scopes.iter().filter(|s| s.start <= line && (line <= s.end || (line <= s.reach && indent > s.indent))).collect();
            inside.sort_by_key(|s| s.end - s.start);
            inside.into_iter().flat_map(|s| &s.names).chain(&a.names).cloned().for_each(&mut add);
        }
        docs::FUNCS.iter().for_each(|f| add(Comp { label: f.0.into(), kind: 3, detail: f.1.into(), doc: f.2.into() }));
        docs::TYPES.iter().for_each(|f| add(Comp { label: f.0.into(), kind: 7, detail: f.1.into(), doc: f.2.into() }));
        docs::KEYWORDS.iter().for_each(|k| add(Comp { label: k.to_string(), kind: 14, detail: String::new(), doc: String::new() }));
        out
    }

    /// The function whose argument list the cursor is in, and which argument.
    fn signature(&mut self, uri: &str, p: &Json) -> Option<Json> {
        let doc = self.docs.get(uri)?;
        let (line, col) = doc.pos(p.get("position"));
        let l: Vec<char> = doc.lines.get(line as usize - 1)?.chars().collect();
        let mut stack: Vec<(usize, usize)> = vec![]; // position of the bracket, commas since
        let mut quote = None;
        let end = (col as usize - 1).min(l.len());
        let mut i = 0;
        while i < end {
            match (quote, l[i]) {
                (Some(_), '\\') => i += 1,
                (Some(q), c) if c == q => quote = None,
                (Some(_), _) => {}
                (None, '#') => return None,
                (None, c @ ('"' | '\'')) => quote = Some(c),
                (None, '(' | '[' | '{') => stack.push((i, 0)),
                (None, ')' | ']' | '}') => {
                    stack.pop();
                }
                (None, ',') => stack.iter_mut().last().into_iter().for_each(|s| s.1 += 1),
                _ => {}
            }
            i += 1;
        }
        let (open, arg) = *stack.iter().rev().find(|s| l[s.0] == '(' && s.0 > 0 && (l[s.0 - 1].is_alphanumeric() || l[s.0 - 1] == '_'))?;
        let mut w = open;
        while w > 0 && (l[w - 1].is_alphanumeric() || l[w - 1] == '_') {
            w -= 1;
        }
        let name: String = l[w..open].iter().collect();
        let before: String = l[..w].iter().collect();
        if ["def", "class", "struct", "enum", "trait"].iter().any(|k| before.trim_end().ends_with(k)) {
            return None;
        }
        let list = if w > 0 && l[w - 1] == '.' {
            let (path, text) = (doc.path.clone(), doc.text.strip_prefix('\u{feff}').unwrap_or(&doc.text).to_string());
            isolated(move || members_at(&path, &text, line, w - if w > 1 && l[w - 2] == '?' { 2 } else { 1 }))?
        } else {
            self.names_at(uri, line)
        };
        let c = list.into_iter().find(|c| c.label == name && c.detail.contains('('))?;
        let sig = c.detail;
        let params = parameters(&sig);
        let active = match params.iter().position(|p| sig[p.0..p.1].starts_with('*')) {
            Some(s) => arg.min(s),
            None => arg,
        };
        let units = |b: usize| sig[..b].chars().map(char::len_utf16).sum::<usize>();
        let ps: Vec<Json> = params.iter().map(|p| obj! { "label": vec![Json::from(units(p.0)), Json::from(units(p.1))] }).collect();
        Some(obj! {
            "signatures": vec![obj! { "label": sig.as_str(), "documentation": obj! { "kind": "markdown", "value": c.doc }, "parameters": ps }],
            "activeSignature": 0usize, "activeParameter": active,
        })
    }
}

/// Byte ranges of the parameters in `name(a: int, b: dict[K, V])`.
fn parameters(sig: &str) -> Vec<(usize, usize)> {
    let mut out = vec![];
    let Some(open) = sig.find('(') else { return out };
    let (mut depth, mut start) = (0, open + 1);
    for (i, c) in sig.char_indices().skip_while(|(i, _)| *i <= open) {
        match c {
            '(' | '[' | '{' => depth += 1,
            ')' | ']' | '}' if depth > 0 => depth -= 1,
            ',' | ')' if depth == 0 => {
                let t = &sig[start..i];
                let lead = t.len() - t.trim_start().len();
                if !t.trim().is_empty() {
                    out.push((start + lead, i));
                }
                start = i + 1;
                if c == ')' {
                    break;
                }
            }
            _ => {}
        }
    }
    out
}

fn symbol(doc: &Doc, s: &Symbol) -> Json {
    let name = doc.range(s.line, s.col, s.len);
    let last = doc.lines.get(s.end as usize - 1).map_or(0, |l| l.chars().count() as u32);
    let end = doc.range(s.end, 1, last).get("end").clone();
    let end = if s.end <= s.line && last < s.col + s.len { name.get("end").clone() } else { end };
    obj! {
        "name": s.name.as_str(), "detail": s.detail.as_str(), "kind": s.kind,
        "range": obj! { "start": obj! { "line": s.line as usize - 1, "character": 0usize }, "end": end },
        "selectionRange": name,
        "children": s.children.iter().map(|c| symbol(doc, c)).collect::<Vec<_>>(),
    }
}

/// Applies an incremental change.
fn replace(doc: &Doc, range: &Json, new: &str) -> String {
    let offset = |p: &Json| {
        let line = p.get("line").num().unwrap_or(0);
        let want = p.get("character").num().unwrap_or(0);
        let mut start = 0;
        for _ in 0..line {
            match doc.text[start..].find('\n') {
                Some(i) => start += i + 1,
                None => return doc.text.len(),
            }
        }
        let mut units = 0;
        for (i, c) in doc.text[start..].char_indices() {
            if units >= want || c == '\n' {
                return start + i;
            }
            units += c.len_utf16();
        }
        doc.text.len()
    };
    let (a, b) = (offset(range.get("start")), offset(range.get("end")));
    format!("{}{new}{}", &doc.text[..a.min(b)], &doc.text[b.max(a)..])
}

/// Is the end of this piece of a line inside a string or comment (but not in a replacement field of an f-string)?
fn in_text(l: &[char]) -> bool {
    let mut quote: Option<(char, bool)> = None;
    let mut fields = 0;
    let mut i = 0;
    while i < l.len() {
        let c = l[i];
        match quote {
            Some((_, true)) if c == '{' => fields += 1,
            Some((_, true)) if c == '}' && fields > 0 => fields -= 1,
            Some((_, _)) if c == '\\' => i += 1,
            Some((q, _)) if c == q && fields == 0 => quote = None,
            Some(_) => {}
            None if c == '#' => return true,
            None if c == '"' || c == '\'' => quote = Some((c, i > 0 && matches!(l[i - 1], 'f' | 'F') || i > 1 && matches!(l[i - 2], 'f' | 'F') && matches!(l[i - 1], 'r' | 'R'))),
            None => {}
        }
        i += 1;
    }
    quote.is_some() && fields == 0
}

/// Modules that can be imported from this file; `head` is the import statement so far.
fn modules(path: &Path, head: &str) -> Vec<Comp> {
    let word = head.rsplit([' ', ',']).next().unwrap_or("");
    let prefix = word.rsplit_once('.').map(|(p, _)| p.to_string());
    let module = |n: String, d: &str| Comp { label: n, kind: 9, detail: d.to_string(), doc: String::new() };
    let mut out: Vec<Comp> = vec![];
    let mut dir = path.parent().map(Path::to_path_buf).unwrap_or_default();
    if let Some(p) = &prefix {
        dir = p.split('.').fold(dir, |d, s| d.join(s));
    }
    let own = path.file_stem().map(|s| s.to_string_lossy().to_string()).unwrap_or_default();
    let mut names: Vec<(String, bool)> = std::fs::read_dir(&dir).into_iter().flatten().flatten().map(|e| (e.file_name().to_string_lossy().to_string(), e.path().is_dir())).collect();
    names.sort();
    for (n, is_dir) in names {
        if let Some(s) = n.strip_suffix(".cyp").filter(|s| *s != own || prefix.is_some()) {
            out.push(module(s.to_string(), "file"));
        } else if is_dir && !n.starts_with('.') && std::fs::read_dir(dir.join(&n)).into_iter().flatten().flatten().any(|e| e.path().extension().is_some_and(|x| x == "cyp")) {
            out.push(module(n, "folder"));
        }
    }
    for m in crate::loader::std_modules() {
        let shown = match &prefix {
            Some(p) => m.strip_prefix(&format!("{p}.")).map(|s| s.split('.').next().unwrap().to_string()),
            None => Some(m.split('.').next().unwrap().to_string()),
        };
        if let Some(n) = shown.filter(|n| !out.iter().any(|o| o.label == *n)) {
            out.push(module(n, "standard library"));
        }
    }
    out
}
