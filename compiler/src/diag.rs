//! Source files, spans and diagnostics.
use std::cell::RefCell;

/// A source position range. `file` indexes the global source table.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct Span {
    pub file: u32,
    pub line: u32,
    pub col: u32,
    pub len: u32,
}

#[derive(Clone, Debug)]
pub struct Error {
    pub msg: String,
    pub span: Span,
    pub hint: Option<String>,
    pub notes: Vec<(String, Span)>,
    /// The type was not known yet; seeing the rest of the function may help.
    pub infer: bool,
    /// A template of the library refuses its arguments: to be shown at the call in the program.
    pub refused: bool,
}
pub type Res<T> = Result<T, Error>;

impl Error {
    pub fn new(span: Span, msg: impl Into<String>) -> Error {
        Error { msg: msg.into(), span, hint: None, notes: vec![], infer: false, refused: false }
    }
    pub fn hint(mut self, h: impl Into<String>) -> Error {
        self.hint = Some(h.into());
        self
    }
    pub fn note(mut self, m: impl Into<String>, span: Span) -> Error {
        self.notes.push((m.into(), span));
        self
    }
}

pub fn err<T>(span: Span, msg: impl Into<String>) -> Res<T> {
    Err(Error::new(span, msg))
}

pub struct Source {
    pub path: String,
    pub text: String,
}

thread_local! {
    static SOURCES: RefCell<Vec<Source>> = const { RefCell::new(Vec::new()) };
}

pub fn add_source(path: String, text: String) -> u32 {
    SOURCES.with(|s| {
        let mut s = s.borrow_mut();
        s.push(Source { path, text });
        s.len() as u32 - 1
    })
}
pub fn source_path(file: u32) -> String {
    SOURCES.with(|s| s.borrow().get(file as usize).map(|x| x.path.clone()).unwrap_or_default())
}
pub fn source_line(file: u32, line: u32) -> Option<String> {
    SOURCES.with(|s| {
        s.borrow()
            .get(file as usize)
            .and_then(|x| x.text.lines().nth(line.saturating_sub(1) as usize).map(|l| l.to_string()))
    })
}
pub fn source_count() -> usize {
    SOURCES.with(|s| s.borrow().len())
}

pub fn use_color() -> bool {
    use std::io::IsTerminal;
    std::env::var_os("NO_COLOR").is_none() && std::io::stderr().is_terminal() && console_colors()
}

/// Older Windows consoles print colour codes literally unless they are switched on.
#[cfg(windows)]
fn console_colors() -> bool {
    extern "system" {
        fn GetStdHandle(which: u32) -> isize;
        fn GetConsoleMode(h: isize, mode: *mut u32) -> i32;
        fn SetConsoleMode(h: isize, mode: u32) -> i32;
    }
    const VIRTUAL_TERMINAL: u32 = 4;
    // SAFETY: plain system calls on this process's standard error handle.
    unsafe {
        let h = GetStdHandle(-12i32 as u32);
        let mut mode = 0;
        // a terminal that is not a console (Git Bash) understands the codes
        GetConsoleMode(h, &mut mode) == 0 || mode & VIRTUAL_TERMINAL != 0 || SetConsoleMode(h, mode | VIRTUAL_TERMINAL) != 0
    }
}
#[cfg(not(windows))]
fn console_colors() -> bool {
    true
}

fn show_line(out: &mut String, span: Span, color: bool, mark: &str) {
    let (red, dim, off) = if color { (mark, "\x1b[2m", "\x1b[0m") } else { ("", "", "") };
    if let Some(l) = source_line(span.file, span.line) {
        let num = span.line.to_string();
        let shown = l.replace('\t', " ");
        out.push_str(&format!("{dim} {num} | {off}{shown}\n"));
        let pad = " ".repeat(num.len() + 4 + span.col.saturating_sub(1) as usize);
        let max = (shown.chars().count() as u32 + 1).saturating_sub(span.col).max(1);
        out.push_str(&format!("{pad}{red}{}{off}\n", "^".repeat(span.len.clamp(1, max) as usize)));
    }
}

pub fn render(e: &Error, color: bool) -> String {
    // a decorated function f is called f$raw internally
    render_raw(e, color).replace("$raw", "")
}
fn render_raw(e: &Error, color: bool) -> String {
    let (red, bold, cyan, off) =
        if color { ("\x1b[1;31m", "\x1b[1m", "\x1b[36m", "\x1b[0m") } else { ("", "", "", "") };
    let mut out = format!(
        "{bold}{}:{}:{}:{off} {red}error:{off} {bold}{}{off}\n",
        source_path(e.span.file), e.span.line, e.span.col, e.msg
    );
    show_line(&mut out, e.span, color, red);
    if let Some(h) = &e.hint {
        out.push_str(&format!("  {cyan}hint:{off} {h}\n"));
    }
    for (m, s) in &e.notes {
        out.push_str(&format!("{}:{}:{}: {cyan}note:{off} {m}\n", source_path(s.file), s.line, s.col));
        show_line(&mut out, *s, color, cyan);
    }
    out
}
