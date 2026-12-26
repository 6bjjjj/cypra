//! `cypra repl`: an interactive session.
//!
//! Cypra has no interpreter. The session keeps the source it has accepted; every new input is compiled together with it
//! and the program runs from the start. The program prints a marker between the old and the new part and the session
//! shows only what comes after it. Consequences, also described by `:help`:
//! * earlier statements run again: files are written again, times and random numbers change, slow statements stay slow;
//! * answers to `input()` are remembered and given again;
//! * plain expressions without side effects are not kept, and definitions and constants do not start a program at all.
use crate::ast::*;
use crate::diag::*;
use crate::driver::{self, Flags};
use crate::lexer::{tokenize, Tok};
use crate::lsp::index::token_index;
use crate::tast::SX;
use std::collections::HashSet;
use std::io::{BufRead, IsTerminal, Read, Write};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::channel;
use std::time::{Duration, Instant};

/// Name of the session in error messages of the compiler and of running programs; never shown.
const FILE: &str = "<session>.cyp";
/// Stands for `input` in the program: same length, so that columns stay right.
const ASK: &str = "inp__";

const HELP: &str = "Type statements or expressions; the value of an expression is shown. A block ends with an empty line.
  :type EXPR    show the type of an expression
  :list         show the source kept so far
  :undo         forget the last input that was kept
  :reset        forget everything
  :load FILE    read statements from a file
  :save FILE    write the source kept so far to a file
  :quit         leave (also exit(), or the end-of-file key)
Every input is compiled together with the kept source, and that program runs from the start; only new output is
shown. So earlier statements are repeated: they write files again, read the clock again and take their time again.
Answers to input() are remembered. An input that fails is forgotten completely. A new definition of a function or
class also counts for the earlier statements. What an imported file prints by itself is not shown.";

/// A piece of the kept source: one top-level statement, or several on the same line.
#[derive(Clone)]
struct Chunk {
    text: String,
    /// The input it came from and the line where it started there.
    input: usize,
    line: u32,
    /// Function, class or type that it defines; a new definition replaces the old one.
    defines: Vec<String>,
}

#[derive(Default)]
struct Session {
    chunks: Vec<Chunk>,
    /// Earlier states, for `:undo`.
    past: Vec<(Vec<Chunk>, usize)>,
    /// Lines given to `input()` by the kept statements.
    answers: Vec<String>,
    /// Everything typed, by number, for error messages.
    inputs: Vec<String>,
    dir: PathBuf,
    runs: u32,
    /// The program has become slow to run: optimise it, although compiling takes longer then.
    heavy: bool,
    tty: bool,
    /// Prepares the C compiler while the user types the first line.
    warm: Option<std::thread::JoinHandle<()>>,
    /// A line that was read but belongs to the next input.
    pushed: Option<String>,
}

enum Outcome {
    /// Finished normally; the answers it read.
    Done(Vec<String>),
    Failed,
    Exit(i32),
}

static INTERRUPTED: AtomicBool = AtomicBool::new(false);

/// Ctrl-C stops the running program, which shares the console, but not the session.
fn prepare_console() {
    #[cfg(windows)]
    {
        extern "system" {
            fn SetConsoleCtrlHandler(h: Option<extern "system" fn(u32) -> i32>, add: i32) -> i32;
        }
        extern "system" fn handler(kind: u32) -> i32 {
            INTERRUPTED.store(true, Ordering::SeqCst);
            (kind == 0) as i32
        }
        unsafe { SetConsoleCtrlHandler(Some(handler), 1) };
        // Consoles outside Windows Terminal print colour codes literally until asked not to.
        extern "system" {
            fn GetStdHandle(which: u32) -> isize;
            fn GetConsoleMode(h: isize, mode: *mut u32) -> i32;
            fn SetConsoleMode(h: isize, mode: u32) -> i32;
        }
        unsafe {
            let (h, mut mode) = (GetStdHandle(-12i32 as u32), 0);
            if GetConsoleMode(h, &mut mode) != 0 {
                SetConsoleMode(h, mode | 4);
            }
        }
    }
    #[cfg(unix)]
    {
        extern "C" {
            fn signal(sig: i32, h: extern "C" fn(i32)) -> usize;
        }
        extern "C" fn handler(_: i32) {
            INTERRUPTED.store(true, Ordering::SeqCst);
        }
        unsafe { signal(2, handler) };
    }
}

pub fn main(args: &[String]) -> i32 {
    if !args.is_empty() {
        println!("usage: cypra repl\n\n{HELP}");
        return !matches!(args[0].as_str(), "-h" | "--help") as i32;
    }
    let dir = std::env::temp_dir().join(format!("cypra-repl-{}", std::process::id()));
    if let Err(e) = std::fs::create_dir_all(&dir) {
        eprintln!("cypra repl: cannot create {}: {e}", dir.display());
        return 1;
    }
    let mut s = Session { dir: dir.clone(), tty: std::io::stdin().is_terminal(), ..Session::default() };
    prepare_console();
    if s.tty {
        println!("Cypra {} (:help for help, :quit to leave)", env!("CARGO_PKG_VERSION"));
    }
    s.warm = Some(std::thread::spawn(|| driver::warm_up(&flags())));
    let code = loop {
        let Some(text) = s.read() else { break 0 };
        INTERRUPTED.store(false, Ordering::SeqCst);
        if let Some(c) = s.input(&text) {
            break c;
        }
        let _ = std::io::stdout().flush();
    };
    let _ = std::fs::remove_dir_all(&dir);
    code
}

fn flags() -> Flags {
    Flags { fast: true, ..Flags::default() }
}

/// What more an input needs.
enum Need {
    Nothing,
    /// An open bracket, string or line continuation.
    Line,
    /// The body of a block: ends with an empty line.
    Block,
}

fn need(text: &str) -> Need {
    if text.trim_end_matches(['\n', '\r']).ends_with('\\') {
        return Need::Line;
    }
    let toks = match tokenize(0, text) {
        Ok(t) => t,
        Err(e) if e.msg.contains("never closed") && !e.msg.contains("f-string") => return Need::Line,
        Err(e) if e.msg.starts_with("unterminated") => {
            let at: String = text.lines().nth(e.span.line as usize - 1).unwrap_or("").chars().skip(e.span.col as usize - 1).take(5).collect();
            let at = at.trim_start_matches(|c: char| c.is_alphabetic());
            return if at.starts_with("\"\"\"") || at.starts_with("'''") { Need::Line } else { Need::Nothing };
        }
        Err(_) => return Need::Nothing,
    };
    // `try: x` and decorators need more lines, a header without body too
    let first = |i: usize| i == 0 || matches!(toks[i - 1].tok, Tok::Newline | Tok::Indent | Tok::Dedent);
    let open = toks.iter().enumerate().any(|(i, t)| match t.tok {
        Tok::Indent => true,
        Tok::Op(":") => matches!(toks.get(i + 1).map(|n| &n.tok), Some(Tok::Newline)),
        Tok::Op("@" | "try") => first(i),
        _ => false,
    });
    if open { Need::Block } else { Need::Nothing }
}

impl Session {
    fn line(&mut self, prompt: &str) -> Option<String> {
        if let Some(l) = self.pushed.take() {
            return Some(l);
        }
        if self.tty {
            print!("{prompt}");
            let _ = std::io::stdout().flush();
        }
        let mut b = vec![];
        if std::io::stdin().lock().read_until(b'\n', &mut b).unwrap_or(0) == 0 {
            if self.tty {
                println!();
            }
            return None;
        }
        Some(String::from_utf8_lossy(&b).trim_end_matches(['\n', '\r']).to_string())
    }

    /// Reads one complete input. None at the end of the input stream.
    fn read(&mut self) -> Option<String> {
        let mut text = self.line(">>> ")?;
        if text.trim_start().starts_with(':') {
            return Some(text);
        }
        loop {
            let need = need(&text);
            if matches!(need, Need::Nothing) {
                return Some(text);
            }
            let Some(l) = self.line("... ") else { return Some(text) };
            if matches!(need, Need::Block) {
                if self.tty && l.trim().is_empty() {
                    return Some(text);
                }
                // From a pipe or a file, blocks may contain empty lines: the next line that is not indented ends them.
                let clause = ["else", "elif", "except", "finally"].iter().any(|k| l.starts_with(k));
                let header = text.lines().next_back().is_some_and(|p| p.starts_with('@'));
                if !self.tty && !l.is_empty() && !l.starts_with([' ', '\t', '#']) && !clause && !header {
                    self.pushed = Some(l);
                    return Some(text);
                }
            }
            text.push('\n');
            text.push_str(&l);
        }
    }

    /// Handles one input; Some(code) ends the session.
    fn input(&mut self, text: &str) -> Option<i32> {
        let t = text.trim();
        if t.is_empty() {
            return None;
        }
        if matches!(t, "exit" | "quit" | "exit()" | "quit()" | ":quit" | ":q" | ":exit") {
            return Some(0);
        }
        if let Some(c) = t.strip_prefix(':') {
            let (cmd, arg) = c.split_once(char::is_whitespace).unwrap_or((c, ""));
            self.command(cmd, arg.trim());
            return None;
        }
        self.guarded(text)
    }

    /// A crash of the compiler costs only this input: the session changes at the very end of a successful one.
    fn guarded(&mut self, text: &str) -> Option<i32> {
        match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| self.evaluate(text))) {
            Ok(r) => r,
            Err(_) => {
                eprintln!("internal error: the compiler crashed; this input was ignored");
                None
            }
        }
    }

    fn command(&mut self, cmd: &str, arg: &str) {
        match cmd {
            "help" | "h" | "?" => println!("{HELP}"),
            "list" | "l" => print!("{}", self.source()),
            "undo" => match self.past.pop() {
                Some((c, n)) => {
                    self.chunks = c;
                    self.answers.truncate(n);
                }
                None => println!("nothing to undo"),
            },
            "reset" => {
                self.past.clear();
                self.chunks.clear();
                self.answers.clear();
            }
            "save" if !arg.is_empty() => match std::fs::write(arg, self.source()) {
                Ok(()) => println!("saved {arg}"),
                Err(e) => eprintln!("cannot write {arg}: {e}"),
            },
            "load" if !arg.is_empty() => match std::fs::read_to_string(arg) {
                Ok(t) => {
                    self.guarded(t.strip_prefix('\u{feff}').unwrap_or(&t));
                }
                Err(e) => eprintln!("cannot read {arg}: {e}"),
            },
            "type" | "t" if !arg.is_empty() => self.show_type(arg),
            "save" | "load" | "type" | "t" => println!(":{cmd} needs an argument"),
            _ => println!("unknown command :{cmd}; :help lists the commands"),
        }
    }

    fn source(&self) -> String {
        self.chunks.iter().map(|c| format!("{}\n", c.text)).collect()
    }

    fn show_type(&mut self, e: &str) {
        self.inputs.push(e.to_string());
        let new = Chunk { text: e.to_string(), input: self.inputs.len() - 1, line: 1, defines: vec![] };
        let (src, map) = compose(&self.chunks, &[new], None);
        match crate::lsp::index::describe(FILE, &self.source(), e) {
            Some(d) => println!("{d}"),
            None => match last_type(&src) {
                Ok(Some(t)) => println!("{t}"),
                Ok(None) => println!("None"),
                Err(e) => self.report(&e, &map),
            },
        }
        self.inputs.pop();
    }

    // ---------------------------------------------------------------------------------------- running

    fn evaluate(&mut self, text: &str) -> Option<i32> {
        self.inputs.push(text.to_string());
        let input = self.inputs.len() - 1;
        let label = format!("<input {}>", input + 1);
        let id = add_source(label, text.to_string());
        let stmts = match crate::parser::parse_file(id, text) {
            Ok(s) => s,
            Err(e) => {
                eprint!("{}", render(&e, use_color()));
                return None;
            }
        };
        let Some(last) = stmts.last() else { return None };
        let new = chunks(text, &stmts, input);
        let defined: HashSet<&String> = new.iter().flat_map(|c| &c.defines).collect();
        let kept: Vec<Chunk> = self.chunks.iter().filter(|c| !c.defines.iter().any(|d| defined.contains(d))).cloned().collect();

        // The value of a final expression is printed, unless there is none.
        let (src, map) = compose(&kept, &new, None);
        let echo = match &last.kind {
            SK::Expr(Expr { kind: EK::Str(_), .. }) => true,
            SK::Expr(e) => {
                if let EK::Name(n) = &e.kind {
                    if let Some(d) = crate::lsp::index::describe(FILE, &self.source(), n) {
                        println!("{d}");
                        return None;
                    }
                }
                match last_type(&src) {
                    Ok(t) => t.is_some(),
                    Err(e) => {
                        self.report(&e, &map);
                        return None;
                    }
                }
            }
            _ => false,
        };
        let own: HashSet<String> = kept.iter().chain(&new).flat_map(|c| c.defines.iter().cloned()).collect();
        let quiet = stmts.iter().all(|s| harmless(s, &own));
        if quiet {
            // Nothing to see and nothing that could fail: checking is enough.
            if let Err(e) = driver::check(FILE, src, false) {
                self.report(&e, &map);
                return None;
            }
            self.keep(kept, new, vec![]);
            return None;
        }
        let mark = format!("\u{2}{:x}\u{3}", std::process::id() as u64 * 1_000_003 + self.runs as u64);
        let (src, map) = compose(&kept, &new, Some((&mark, echo)));
        let pure = stmts.iter().all(|s| matches!(&s.kind, SK::Expr(e) if pure(e, &own)));
        let c = match driver::compile(FILE, src, &flags()) {
            Ok(c) => c,
            Err(e) => {
                self.report(&e, &map);
                return None;
            }
        };
        self.runs += 1;
        if let Some(w) = self.warm.take() {
            let _ = w.join();
        }
        let exe = self.dir.join(format!("r{}{}", self.runs, std::env::consts::EXE_SUFFIX));
        let link = if self.heavy { flags() } else { Flags { debug: true, ..Flags::default() } };
        if let Err(e) = driver::link(&c, &link, &exe, &self.dir.join("r.c"), &PathBuf::from(".")) {
            eprintln!("{e}");
            return None;
        }
        let began = Instant::now();
        let out = self.run(&exe, &mark, &map);
        self.heavy |= began.elapsed() > Duration::from_millis(1500) && !matches!(&out, Outcome::Done(a) if !a.is_empty());
        let _ = std::fs::remove_file(&exe);
        match out {
            Outcome::Done(a) => {
                if !pure {
                    self.keep(kept, new, a);
                }
                None
            }
            Outcome::Failed => None,
            Outcome::Exit(c) => Some(c),
        }
    }

    fn keep(&mut self, mut kept: Vec<Chunk>, new: Vec<Chunk>, answers: Vec<String>) {
        kept.extend(new);
        self.past.push((std::mem::replace(&mut self.chunks, kept), self.answers.len()));
        self.answers.extend(answers);
    }

    /// Runs the program and shows its output from the first marker on; `mark` appears again at the regular end.
    fn run(&mut self, exe: &std::path::Path, mark: &str, map: &[Line]) -> Outcome {
        let mut p = match Command::new(exe).env("CYPRA_REPL", "1").stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped()).spawn() {
            Ok(p) => p,
            Err(e) => {
                eprintln!("cannot run the program: {e}");
                return Outcome::Failed;
            }
        };
        let (tx, rx) = channel::<(bool, Vec<u8>)>();
        let pump = |mut r: Box<dyn Read + Send>, err: bool| {
            let tx = tx.clone();
            std::thread::spawn(move || {
                let mut b = vec![0; 1 << 16];
                while let Ok(n) = r.read(&mut b) {
                    if n == 0 || tx.send((err, b[..n].to_vec())).is_err() {
                        break;
                    }
                }
            })
        };
        let threads = [pump(Box::new(p.stdout.take().unwrap()), false), pump(Box::new(p.stderr.take().unwrap()), true)];
        drop(tx);
        let mut stdin = p.stdin.take();
        let (mut out, mut err): (Vec<u8>, Vec<u8>) = (vec![], vec![]);
        // 0: replaying earlier statements, 1: the new part, 2: finished
        let mut phase = 0;
        let mut asked = 0;
        let mut answers = vec![];
        let ask = format!("{mark}?").into_bytes();
        let mark = mark.as_bytes();
        let mut newline = true;
        for (is_err, bytes) in rx {
            if is_err {
                err.extend(bytes);
                continue;
            }
            out.extend(bytes);
            loop {
                let Some(i) = find(&out, mark) else {
                    // keep what may be the beginning of a marker or of a character
                    let keep = (1..mark.len().min(out.len() + 1)).rev().find(|n| out.ends_with(&mark[..*n])).unwrap_or(0);
                    let text: Vec<u8> = out.drain(..out.len() - keep).collect();
                    if phase == 1 {
                        out.splice(0..0, show(&text, &mut newline));
                    }
                    break;
                };
                if out[i..].starts_with(&ask) {
                    let Some(end) = find(&out[i + ask.len()..], b"\x03") else { break };
                    let before: Vec<u8> = out.drain(..i + ask.len()).collect();
                    let prompt: Vec<u8> = out.drain(..=end).collect();
                    let reply = if phase == 0 {
                        asked += 1;
                        self.answers.get(asked - 1).cloned()
                    } else {
                        show(&before[..i], &mut newline);
                        show(&prompt[..end], &mut newline);
                        let l = self.live_answer();
                        answers.extend(l.clone());
                        newline = true;
                        l
                    };
                    match (reply, &mut stdin) {
                        (Some(l), Some(w)) => {
                            let _ = writeln!(w, "{l}").and_then(|_| w.flush());
                        }
                        _ => stdin = None,
                    }
                    continue;
                }
                let text: Vec<u8> = out.drain(..i + mark.len()).collect();
                if phase == 1 {
                    show(&text[..i], &mut newline);
                }
                phase += 1;
            }
        }
        for t in threads {
            let _ = t.join();
        }
        if phase == 1 {
            show(&out, &mut newline);
        }
        drop(stdin);
        let code = p.wait().ok().and_then(|s| s.code()).unwrap_or(1);
        if !newline {
            println!();
        }
        let _ = std::io::stdout().flush();
        // Only what the new part wrote to standard error is news.
        let news = match find(&err, mark) {
            Some(i) => &err[i + mark.len()..],
            None => &err[..],
        };
        let news = self.locate(&String::from_utf8_lossy(news), map);
        eprint!("{news}");
        if phase >= 2 {
            return Outcome::Done(answers);
        }
        if INTERRUPTED.swap(false, Ordering::SeqCst) {
            eprintln!("interrupted");
            return Outcome::Failed;
        }
        if phase == 0 {
            eprintln!("an earlier statement failed when it was run again; :undo or :reset may help");
            return Outcome::Failed;
        }
        if code == 1 && news.contains(": ") {
            return Outcome::Failed; // an exception that nobody caught
        }
        if (0..256).contains(&code) {
            return Outcome::Exit(code);
        }
        eprintln!("the program ended with status {code:#x}");
        Outcome::Failed
    }

    fn live_answer(&mut self) -> Option<String> {
        if let Some(l) = self.pushed.take() {
            return Some(l);
        }
        let mut b = vec![];
        match std::io::stdin().lock().read_until(b'\n', &mut b) {
            Ok(n) if n > 0 => Some(String::from_utf8_lossy(&b).trim_end_matches(['\n', '\r']).to_string()),
            _ => None,
        }
    }

    // ---------------------------------------------------------------------------------------- errors

    /// Shows a compile error at the place where the user typed the code.
    fn report(&self, e: &Error, map: &[Line]) {
        let mut e = e.clone();
        let mut ids = std::collections::HashMap::new();
        let mut fix = |s: &mut Span| {
            if source_path(s.file) != FILE {
                return;
            }
            if let Some(Some((input, line))) = map.get(s.line as usize - 1) {
                let id = *ids.entry(*input).or_insert_with(|| add_source(format!("<input {}>", input + 1), self.inputs[*input].clone()));
                *s = Span { file: id, line: *line, ..*s };
            }
        };
        fix(&mut e.span);
        e.notes.iter_mut().for_each(|n| fix(&mut n.1));
        eprint!("{}", render(&e, use_color()));
    }

    /// Replaces positions in the program by positions in the inputs.
    fn locate(&self, text: &str, map: &[Line]) -> String {
        let mut out = String::new();
        let mut rest = text;
        while let Some(i) = rest.find(FILE) {
            out.push_str(&rest[..i]);
            rest = &rest[i + FILE.len()..];
            let digits: String = rest.strip_prefix(':').unwrap_or("").chars().take_while(|c| c.is_ascii_digit()).collect();
            match digits.parse::<usize>().ok().and_then(|n| map.get(n.wrapping_sub(1))).copied().flatten() {
                Some((input, line)) => {
                    out.push_str(&format!("<input {}>:{line}", input + 1));
                    rest = &rest[1 + digits.len()..];
                    // `:col:` at the end of a line: show the code there
                    let col = rest.strip_prefix(':').and_then(|r| r.split_once(":\n")).and_then(|(c, tail)| Some((c.parse::<usize>().ok()?, tail)));
                    if let (Some((c, tail)), Some(l)) = (col, self.inputs[input].lines().nth(line as usize - 1)) {
                        let lead = l.chars().take_while(|c| c.is_whitespace()).count();
                        out.push_str(&format!(":{c}:\n    {}\n{}^\n", l.trim(), " ".repeat((4 + c).saturating_sub(1 + lead))));
                        rest = tail;
                    }
                }
                None => out.push_str("<session>"),
            }
        }
        out.push_str(rest);
        out
    }
}

fn find(s: &[u8], what: &[u8]) -> Option<usize> {
    s.windows(what.len()).position(|w| w == what)
}

/// Writes text to standard output; returns the bytes of a character that is not complete yet.
fn show(b: &[u8], newline: &mut bool) -> Vec<u8> {
    let cut = match std::str::from_utf8(b) {
        Err(e) if e.error_len().is_none() => e.valid_up_to(),
        _ => b.len(),
    };
    if cut > 0 {
        *newline = b[cut - 1] == b'\n';
        print!("{}", String::from_utf8_lossy(&b[..cut]));
        let _ = std::io::stdout().flush();
    }
    b[cut..].to_vec()
}

/// Where a line of the program was typed: input and line in it.
type Line = Option<(usize, u32)>;

/// Splits an input into one piece per top-level statement.
fn chunks(text: &str, stmts: &[Stmt], input: usize) -> Vec<Chunk> {
    let lines: Vec<&str> = text.lines().collect();
    let mut starts: Vec<u32> = vec![];
    let mut out: Vec<Chunk> = vec![];
    for s in stmts {
        let names = match &s.kind {
            SK::Def(f) => vec![f.name.clone()],
            SK::Class(c) => vec![c.name.clone()],
            SK::TypeAlias(n, ..) => vec![n.clone()],
            _ => vec![],
        };
        if starts.last() == Some(&s.span.line) {
            out.last_mut().unwrap().defines.extend(names);
            continue;
        }
        starts.push(s.span.line);
        out.push(Chunk { text: String::new(), input, line: s.span.line, defines: names });
    }
    for (i, c) in out.iter_mut().enumerate() {
        let end = starts.get(i + 1).map_or(lines.len(), |n| *n as usize - 1);
        c.text = lines[c.line as usize - 1..end].join("\n").trim_end().to_string();
    }
    out
}

/// The whole program and the origin of its lines. With a marker it announces the new part and its end, asks the
/// session for input, and shows the value of the last expression.
fn compose(old: &[Chunk], new: &[Chunk], mark: Option<(&str, bool)>) -> (String, Vec<Line>) {
    let mut src = String::new();
    let mut map: Vec<Line> = vec![];
    let mut add = |t: &str, from: Option<&Chunk>| {
        for (i, l) in t.split('\n').enumerate() {
            src.push_str(l);
            src.push('\n');
            map.push(from.map(|c| (c.input, c.line + i as u32)));
        }
    };
    let defines = |n: &str| old.iter().chain(new).any(|c| c.defines.iter().any(|d| d == n));
    if defines("main") {
        // a call, even a dead one, keeps the compiler from running main() by itself
        add("if False: main()", None);
    }
    let texts: Vec<(&Chunk, String)> = old.iter().chain(new).map(|c| (c, c.text.clone())).collect();
    let mut uses_input = false;
    let texts: Vec<(&Chunk, String)> = texts
        .into_iter()
        .map(|(c, t)| match rename_input(&t).filter(|_| mark.is_some() && !defines("input")) {
            Some(n) => {
                uses_input = true;
                (c, n)
            }
            None => (c, t),
        })
        .collect();
    let quote = |m: &str| m.chars().map(|c| if (c as u32) < 32 { format!("\\x{:02x}", c as u32) } else { c.to_string() }).collect::<String>();
    if let (Some((m, _)), true) = (mark, uses_input) {
        let m = quote(m);
        add(&format!("def {ASK}(prompt: str = \"\") -> str:\n    print(\"{m}?\" + prompt + \"\\x03\", end=\"\")\n    return input()"), None);
    }
    let split = old.len();
    let count = texts.len();
    for (i, (c, t)) in texts.iter().enumerate() {
        if let (Some((m, _)), true) = (mark, i == split) {
            let m = quote(m);
            add(&format!("print(\"{m}\", end=\"\")\neprint(\"{m}\", end=\"\")"), None);
        }
        if i + 1 == count && mark.is_some_and(|m| m.1) {
            // The expression keeps its own lines, so that positions in errors stay right.
            let (head, tail) = last_expression(t);
            if let Some(h) = &head {
                add(h, Some(c));
            }
            let from = Chunk { line: c.line + head.map_or(0, |h| h.split('\n').count() as u32), ..(*c).clone() };
            add("print(repr(", None);
            add(&tail, Some(&from));
            add("))", None);
        } else {
            add(t, Some(c));
        }
    }
    if let Some((m, _)) = mark {
        add(&format!("print(\"{}\", end=\"\")", quote(m)), None);
    }
    (src, map)
}

/// Separates the last expression of `a = 1; a + 1` from what comes before it on the same line.
fn last_expression(t: &str) -> (Option<String>, String) {
    let toks = tokenize(0, t).unwrap_or_default();
    let mut depth = 0;
    let mut cut = None;
    for (i, k) in toks.iter().enumerate() {
        match k.tok {
            Tok::Op("(" | "[" | "{") => depth += 1,
            Tok::Op(")" | "]" | "}") => depth -= 1,
            Tok::Op(";") if depth == 0 && !matches!(toks.get(i + 1).map(|n| &n.tok), Some(Tok::Newline | Tok::Eof)) => cut = Some(k.span),
            _ => {}
        }
    }
    let strip = |s: &str| {
        // a trailing ';' would end up inside the brackets
        let end = toks.iter().rev().find(|k| !matches!(k.tok, Tok::Newline | Tok::Eof));
        if end.is_some_and(|k| matches!(k.tok, Tok::Op(";"))) { s.trim_end().trim_end_matches(';').to_string() } else { s.to_string() }
    };
    let Some(c) = cut else { return (None, strip(t)) };
    let lines: Vec<&str> = t.split('\n').collect();
    let l = c.line as usize - 1;
    let at = lines[l].char_indices().nth(c.col as usize - 1).map_or(lines[l].len(), |x| x.0);
    let mut head: Vec<&str> = lines[..l].to_vec();
    head.push(&lines[l][..at]);
    // spaces instead of the first part keep the columns
    let mut tail = " ".repeat(lines[l][..=at].chars().count());
    tail.push_str(&lines[l][at + 1..]);
    lines[l + 1..].iter().for_each(|x| {
        tail.push('\n');
        tail.push_str(x);
    });
    (Some(head.join("\n")), strip(&tail))
}

/// The text with calls of the builtin `input` going through the session; None when there are none.
fn rename_input(t: &str) -> Option<String> {
    let toks = token_index(0, t);
    let mut lines: Vec<Vec<char>> = t.split('\n').map(|l| l.chars().collect()).collect();
    let mut any = false;
    for (i, k) in toks.iter().enumerate() {
        let text = |j: usize| toks.get(j).map_or("", |t| t.text.as_str());
        if k.name && k.text == "input" && text(i + 1) == "(" && (i == 0 || !matches!(text(i - 1), "." | "?." | "def")) {
            let l = lines.get_mut(k.line as usize - 1)?;
            let c = k.col as usize - 1;
            l.splice(c..c + 5, ASK.chars());
            any = true;
        }
    }
    if any { Some(lines.into_iter().map(|l| l.into_iter().collect::<String>()).collect::<Vec<_>>().join("\n")) } else { None }
}

/// Type of the final expression of a program; None when it has no value.
fn last_type(src: &str) -> Res<Option<String>> {
    let c = driver::check(FILE, src.to_string(), false)?;
    let main = c.inits.last().map(|i| &c.insts[*i as usize].body.stmts);
    Ok(match main.and_then(|b| b.last()).map(|s| &s.k) {
        Some(SX::Expr(e)) => {
            let t = c.t.show(e.ty);
            if matches!(c.t.k(e.ty), crate::types::TyK::Unit | crate::types::TyK::Never) { None } else { Some(t) }
        }
        _ => None,
    })
}

/// Built-in functions without side effects.
const PURE: &[&str] = &[
    "len", "range", "enumerate", "zip", "reversed", "sorted", "sum", "min", "max", "any", "all", "abs", "round", "divmod", "pow", "ord", "chr", "hex",
    "bin", "oct", "repr", "str", "int", "float", "bool", "list", "dict", "set", "isinstance", "callable", "hash", "type", "f32", "f64", "i8", "i16", "i32", "i64",
    "u8", "u16", "u32", "u64", "print", "eprint",
];

/// Can this expression be forgotten after it was shown? Calls of user functions may change variables.
fn pure(e: &Expr, own: &HashSet<String>) -> bool {
    let ok = match &e.kind {
        EK::Walrus(..) | EK::Spawn(_) | EK::Lambda(_) => false,
        EK::Call(f, _) => matches!(&f.kind, EK::Name(n) if PURE.contains(&n.as_str()) && !own.contains(n)),
        // operators and attributes of user classes could do anything, but nobody expects them to
        _ => true,
    };
    let mut all = ok;
    crate::check::syntax::each_expr(e, &mut |x| all = all && pure(x, own));
    all
}

/// A statement that prints nothing and cannot fail when it runs.
fn harmless(s: &Stmt, own: &HashSet<String>) -> bool {
    fn constant(e: &Expr) -> bool {
        let ok = matches!(
            &e.kind,
            EK::Int(_) | EK::Float(_) | EK::Str(_) | EK::Bool(_) | EK::None | EK::Bytes(_) | EK::List(_) | EK::Tuple(_) | EK::Set(_) | EK::Dict(_) | EK::Un(UnOp::Neg, _)
        );
        let mut all = ok && !matches!(&e.kind, EK::Un(_, x) if !matches!(x.kind, EK::Int(_) | EK::Float(_)));
        crate::check::syntax::each_expr(e, &mut |x| all = all && constant(x));
        all
    }
    let std = |m: &str| crate::loader::std_modules().iter().any(|s| s == m) && !std::path::Path::new(&format!("{}.cyp", m.replace('.', "/"))).exists();
    match &s.kind {
        SK::Def(_) | SK::Class(_) | SK::TypeAlias(..) | SK::Test(..) | SK::Pass => true,
        SK::Import(v) => v.iter().all(|(m, _)| std(m)),
        SK::FromImport(m, _) => std(m),
        SK::Assign(ts, v) => ts.iter().all(|t| matches!(&t.kind, EK::Name(n) if !own.contains(n))) && constant(v),
        SK::AnnAssign(Expr { kind: EK::Name(_), .. }, _, v) => v.as_ref().is_none_or(constant),
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn complete_inputs() {
        let kind = |t: &str| match need(t) {
            Need::Nothing => 0,
            Need::Line => 1,
            Need::Block => 2,
        };
        for (t, k) in [
            ("x = 1", 0), ("f(", 1), ("x = [1,\n2", 1), ("x = [1,\n2]", 0), ("def f():", 2), ("def f():\n    pass", 2), ("if x: print(1)", 0),
            ("s = \"\"\"a", 1), ("s = \"a", 0), ("x = 1 + \\", 1), ("@inline", 2), ("f\"{", 0), ("d = {1: 2}", 0), ("try: f()", 2), (")", 0),
        ] {
            assert_eq!(kind(t), k, "{t:?}");
        }
    }

    #[test]
    fn programs() {
        let c = |t: &str| Chunk { text: t.into(), input: 0, line: 1, defines: vec![] };
        let (s, m) = compose(&[c("x = 1")], &[c("a = 2; a + \\\n x")], Some(("\u{2}M\u{3}", true)));
        assert_eq!(
            s,
            "x = 1\nprint(\"\\x02M\\x03\", end=\"\")\neprint(\"\\x02M\\x03\", end=\"\")\na = 2\nprint(repr(\n       a + \\\n x\n))\nprint(\"\\x02M\\x03\", end=\"\")\n"
        );
        assert_eq!(m.len(), s.lines().count());
        assert_eq!(rename_input("a = input(\"input\")\nb = f\"{input()} input(\"").unwrap(), "a = inp__(\"input\")\nb = f\"{inp__()} input(\"");
        assert!(rename_input("x.input(1)").is_none());
    }
}
