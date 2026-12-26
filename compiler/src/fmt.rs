//! `cypra fmt`: an opinionated, token-based formatter.
//!
//! It only ever changes white space. Line breaks chosen by the author stay (long lines are left alone), the text of
//! every token and comment is copied from the source, and the result is accepted only if it has the same tokens, the
//! same comments and the same syntax tree as the original and formats to itself.
use crate::diag::*;
use crate::lexer::{lex_comments, tokenize, Tok};
use std::path::{Path, PathBuf};

const STEP: usize = 4;
const MAX_BLANK: usize = 2;

/// A token or comment with its exact source text. `end` is the line on which it ends.
struct Item {
    tok: Option<Tok>,
    text: String,
    line: usize,
    col: usize,
    end: usize,
    /// White space (or a line break) stood before it in the source.
    gap: bool,
}

impl Item {
    fn op(&self, o: &str) -> bool {
        matches!(&self.tok, Some(Tok::Op(x)) if *x == o)
    }
    fn name(&self, n: &str) -> bool {
        matches!(&self.tok, Some(Tok::Name(x)) if x == n)
    }
    fn is_comment(&self) -> bool {
        self.tok.is_none()
    }
    /// `and`, `if`, `return`, ... but not the constants True, False and None.
    fn is_word(&self) -> bool {
        matches!(&self.tok, Some(Tok::Op(x)) if x.as_bytes()[0].is_ascii_alphabetic() && !matches!(*x, "True" | "False" | "None"))
    }
    fn opens(&self) -> bool {
        self.op("(") || self.op("[") || self.op("{")
    }
    fn closes(&self) -> bool {
        self.op(")") || self.op("]") || self.op("}")
    }
    /// Can this token end an operand, so that a following `-` or `*` is a binary operator?
    fn ends_operand(&self) -> bool {
        match &self.tok {
            Some(Tok::Op(o)) => matches!(*o, ")" | "]" | "}" | "!" | "?" | "..." | "True" | "False" | "None"),
            Some(Tok::Newline | Tok::Indent | Tok::Dedent | Tok::Eof) | None => false,
            _ => true,
        }
    }
}

/// Splits the source into items; the texts are slices of the source.
fn items(text: &str, file: u32) -> Res<Vec<Item>> {
    let toks = tokenize(file, text)?;
    let comments = lex_comments(file, text);
    let src: Vec<char> = text.strip_prefix('\u{feff}').unwrap_or(text).chars().collect();
    let mut starts = vec![0];
    starts.extend(src.iter().enumerate().filter(|(_, c)| **c == '\n').map(|(i, _)| i + 1));
    let at = |line: u32, col: u32| (starts.get(line as usize - 1).copied().unwrap_or(src.len()) + col as usize - 1).min(src.len());
    // (position, token or comment)
    let mut all: Vec<(usize, u32, u32, u32, Option<Tok>, String)> = vec![];
    let mut c = comments.into_iter().peekable();
    for t in toks {
        while c.peek().is_some_and(|k| (k.0, k.1) < (t.span.line, t.span.col)) {
            let (l, col, s) = c.next().unwrap();
            all.push((at(l, col), l, col, 0, None, s));
        }
        all.push((at(t.span.line, t.span.col), t.span.line, t.span.col, t.span.len, Some(t.tok), String::new()));
    }
    for (l, col, s) in c {
        all.push((at(l, col), l, col, 0, None, s));
    }
    let next: Vec<usize> = (0..all.len()).map(|i| all.get(i + 1).map(|x| x.0).unwrap_or(src.len())).collect();
    let mut out: Vec<Item> = vec![];
    for ((pos, line, col, len, tok, comment), next) in all.into_iter().zip(next) {
        let text: String = match &tok {
            None => comment,
            Some(Tok::Newline | Tok::Indent | Tok::Dedent | Tok::Eof) => String::new(),
            // Strings may span lines: everything up to the next item except white space and line continuations.
            Some(Tok::Str(_) | Tok::FStr(_) | Tok::Bytes(_)) => {
                let s: String = src[pos..next.max(pos)].iter().collect();
                s.trim_end_matches(|c: char| c.is_whitespace() || c == '\\').to_string()
            }
            _ => src[pos..(pos + len as usize).min(src.len())].iter().collect(),
        };
        let end = line as usize + text.matches('\n').count();
        let gap = pos == 0 || src.get(pos - 1).is_some_and(|c| c.is_whitespace());
        out.push(Item { tok, text, line: line as usize, col: col as usize, end, gap });
    }
    Ok(out)
}

/// An open bracket (or the statement itself, at the bottom of the stack).
struct Frame {
    open: char,
    /// Column of the first token after the bracket, before and after formatting, when it stands on the same line.
    /// Lines that were aligned with it stay aligned; others are indented by one step.
    align: Option<(usize, usize)>,
    /// Indentation of the line that holds the bracket.
    indent: usize,
    /// Lambdas whose ':' is still to come.
    lambdas: u32,
    /// `name: type` seen since the last comma, so '=' gets spaces.
    annotated: bool,
    /// `[T: Bound]` after a definition's name rather than an index.
    tparams: bool,
    /// The last ':' ended a lambda's parameter list.
    lambda_colon: bool,
}

/// One line of output (a string literal inside may add more).
#[derive(Default)]
struct Line {
    blank: usize,
    indent: usize,
    code: String,
    comment: Option<Comment>,
    /// Column of the first token in the source.
    from: usize,
    /// A comment line that continues the trailing comment above it.
    cont: bool,
}

/// A comment after code.
struct Comment {
    text: String,
    /// Column in the source.
    col: usize,
    /// The author left more than two spaces before it, probably to align it with something.
    placed: bool,
}

#[derive(Default)]
struct Out {
    lines: Vec<Line>,
}

impl Out {
    fn width(l: &Line) -> usize {
        match l.code.rsplit_once('\n') {
            Some((_, tail)) => tail.chars().count(),
            None => l.indent + l.code.chars().count(),
        }
    }
    fn cur(&mut self) -> &mut Line {
        self.lines.last_mut().expect("a line was started")
    }
    fn start(&mut self, blank: usize, indent: usize, first: &Item) {
        let blank = if self.lines.is_empty() { 0 } else { blank.min(MAX_BLANK) };
        self.lines.push(Line { blank, indent, from: first.col, ..Line::default() });
    }
    /// A comment behind the item `p`.
    fn trail(&mut self, p: &Item, c: &Item) {
        let end = match p.text.rsplit_once('\n') {
            Some((_, tail)) => tail.chars().count() + 1,
            None => p.col + p.text.chars().count(),
        };
        self.cur().comment = Some(Comment { text: c.text.clone(), col: c.col, placed: c.line == p.end && c.col > end + 2 });
    }
    /// A comment on a line of its own.
    fn comment(&mut self, blank: usize, indent: usize, c: &Item) {
        let cont = blank == 0 && self.lines.last().is_some_and(|l| l.comment.as_ref().is_some_and(|k| k.col == c.col));
        self.start(blank, indent, c);
        let l = self.cur();
        if cont {
            l.cont = true;
            l.comment = Some(Comment { text: c.text.clone(), col: c.col, placed: true });
        } else {
            l.code = c.text.clone();
        }
    }

    fn finish(mut self) -> String {
        // Trailing comments start two spaces after the code. Those the author placed further right, or in one column on
        // neighbouring lines, keep their column if there is room.
        let mut i = 0;
        let mut cols = vec![0; self.lines.len()];
        while i < self.lines.len() {
            let Some(Comment { col, .. }) = self.lines[i].comment else {
                i += 1;
                continue;
            };
            let mut j = i + 1;
            while j < self.lines.len() && self.lines[j].blank == 0 && self.lines[j].comment.as_ref().is_some_and(|c| c.col == col) {
                j += 1;
            }
            let g = &self.lines[i..j];
            let mut w = g.iter().filter(|l| !l.cont).map(Out::width).max().unwrap_or(0) + 2;
            if j > i + 1 || g[0].comment.as_ref().is_some_and(|c| c.placed) {
                w = w.max((col - 1 + g[0].indent + 1).saturating_sub(g[0].from));
            }
            cols[i..j].fill(w);
            i = j;
        }
        let mut s = String::new();
        for (l, col) in self.lines.iter_mut().zip(cols) {
            s.extend(std::iter::repeat_n('\n', l.blank));
            if let Some(Comment { text: c, .. }) = l.comment.take() {
                let w = if l.cont { 0 } else { Out::width(l) };
                if !l.cont {
                    s.extend(std::iter::repeat_n(' ', l.indent));
                }
                s.push_str(&l.code);
                s.extend(std::iter::repeat_n(' ', col - w));
                s.push_str(&c);
            } else {
                s.extend(std::iter::repeat_n(' ', l.indent));
                s.push_str(&l.code);
            }
            s.push('\n');
        }
        s
    }
}

/// The white space between two neighbouring tokens of a line.
fn space_between(p: &Item, prev_unary: bool, t: &Item, f: &Frame, soft: bool) -> bool {
    if t.is_comment() {
        return true;
    }
    if p.opens() || t.closes() {
        return false;
    }
    if t.op(",") || t.op(";") {
        return false;
    }
    if p.op(",") || p.op(";") {
        return true;
    }
    if prev_unary {
        // `- x` becomes `-x`, but `-` before a word keeps them apart
        return t.is_word();
    }
    let in_slice = f.open == '[' && f.lambdas == 0 && !f.tparams;
    if t.op(":") {
        return false;
    }
    if p.op(":") {
        return !in_slice || f.lambda_colon;
    }
    if t.op(".") || t.op("?.") {
        // `from . import x`, and `1 .bit_length()` where the space separates the number from the dot
        return p.op("from") || (matches!(p.tok, Some(Tok::Int(_))) && t.gap && t.op("."));
    }
    if p.op(".") || p.op("?.") {
        // `t . 0`: without the space '.0' would be a number
        return t.op("import") || (matches!(t.tok, Some(Tok::Int(_))) && t.gap);
    }
    if t.op("!") || t.op("?") {
        return false;
    }
    if t.op("=") || p.op("=") {
        let tight = f.lambdas > 0 || (f.open != '\0' && !f.annotated);
        return !tight;
    }
    if p.is_word() || soft {
        return true;
    }
    if t.op("(") || t.op("[") {
        if p.name("parallel") && t.op("[") {
            return t.gap; // `parallel [f(x) for x in xs]` is not an index
        }
        // call, index or parameter list
        return !p.ends_operand();
    }
    true
}

const UNARY: &[&str] = &["-", "+", "~", "*", "**", "@", "!"];

fn layout(items: &[Item]) -> String {
    let mut out = Out::default();
    // Original indentation of the open blocks, the module's first.
    let mut widths: Vec<usize> = vec![0];
    let mut before = widths.clone();
    let mut last_end = 0;
    let mut i = 0;
    // For every open block: is it the body of a `match`, whose lines start with `case`?
    let mut match_block = vec![false];
    let mut next_is_match = false;
    let blank = |line: usize, last: usize| line.saturating_sub(last + 1);
    while i < items.len() {
        // Comments on their own lines, then changes of indentation, then a logical line.
        let first = i;
        while i < items.len() && items[i].is_comment() {
            i += 1;
        }
        let comments = &items[first..i];
        while i < items.len() && matches!(items[i].tok, Some(Tok::Indent | Tok::Dedent | Tok::Newline)) {
            match items[i].tok {
                Some(Tok::Indent) => {
                    widths.push(items[i].col - 1);
                    match_block.push(std::mem::take(&mut next_is_match));
                }
                Some(Tok::Dedent) => {
                    widths.pop();
                    match_block.pop();
                }
                _ => {}
            }
            i += 1;
        }
        let level = widths.len() - 1;
        for c in comments {
            // The deepest block the comment is indented for, among those that end here.
            let l = if level + 1 > before.len() { level } else { (level..before.len()).rev().find(|l| before[*l] < c.col).unwrap_or(level) };
            out.comment(blank(c.line, last_end), l * STEP, c);
            last_end = c.end;
        }
        if i >= items.len() || matches!(items[i].tok, Some(Tok::Eof)) {
            break;
        }
        if items[i].is_comment() {
            continue;
        }
        let start = i;
        while i < items.len() && !matches!(items[i].tok, Some(Tok::Newline | Tok::Eof)) {
            i += 1;
        }
        let line = &items[start..i];
        let opens_case = matches!(items.get(i + 1).and_then(|t| t.tok.as_ref()), Some(Tok::Indent)) && items.get(i + 2).is_some_and(|t| t.name("case"));
        let soft = (line[0].name("match") && opens_case) || (line[0].name("case") && *match_block.last().unwrap());
        next_is_match = line[0].name("match") && opens_case;
        logical_line(&mut out, line, level * STEP, blank(line[0].line, last_end), soft);
        last_end = line.last().unwrap().end;
        before = widths.clone();
        if matches!(items.get(i).and_then(|t| t.tok.as_ref()), Some(Tok::Newline)) {
            i += 1;
        }
    }
    out.finish()
}

fn logical_line(out: &mut Out, line: &[Item], indent: usize, blank: usize, soft_first: bool) {
    out.start(blank, indent, &line[0]);
    let bottom = |l| Frame { open: '\0', align: None, indent: l, lambdas: 0, annotated: false, tparams: false, lambda_colon: false };
    let mut frames = vec![bottom(indent)];
    let mut unary = false;
    let is_def = |k: &Item| k.op("def") || k.op("class") || ["struct", "trait", "enum", "type"].iter().any(|n| k.name(n));
    for (k, t) in line.iter().enumerate() {
        let p = if k > 0 { Some(&line[k - 1]) } else { None };
        let broken = p.is_some_and(|p| t.line > p.end);
        if t.closes() && frames.len() > 1 {
            let f = frames.pop().unwrap();
            if broken {
                out.start(blank_inside(p.unwrap(), t), f.indent, t);
            }
            out.cur().code.push_str(&t.text);
            unary = false;
            continue;
        }
        if broken {
            let (p, f) = (p.unwrap(), frames.last().unwrap());
            if f.open == '\0' {
                if t.is_comment() {
                    // the line continuation before it joined nothing
                    out.trail(p, t);
                    continue;
                }
                if !p.is_comment() {
                    out.cur().code.push_str(" \\");
                }
                out.start(0, indent + STEP, t);
            } else {
                let ind = f.align.filter(|a| a.0 == t.col).map_or(f.indent + STEP, |a| a.1);
                if t.is_comment() {
                    out.comment(blank_inside(p, t), ind, t);
                    continue;
                }
                out.start(blank_inside(p, t), ind, t);
            }
        } else if t.is_comment() {
            if let Some(p) = p {
                out.trail(p, t);
            }
            continue;
        } else if let Some(p) = p {
            let f = frames.last().unwrap();
            if space_between(p, unary, t, f, soft_first && k == 1) {
                out.cur().code.push(' ');
            }
        }
        let operand = p.is_some_and(|p| p.ends_operand()) && !(soft_first && k == 1);
        unary = match &t.tok {
            Some(Tok::Op(o)) => UNARY.contains(o) && !operand && *o != "!",
            _ => false,
        };
        out.cur().code.push_str(&t.text);
        let f = frames.last_mut().unwrap();
        match &t.tok {
            Some(Tok::Op("lambda")) => f.lambdas += 1,
            Some(Tok::Op(":")) if f.lambdas > 0 => {
                f.lambdas -= 1;
                f.lambda_colon = true;
            }
            Some(Tok::Op(":")) => {
                f.annotated = true;
                f.lambda_colon = false;
            }
            Some(Tok::Op(",")) if f.lambdas == 0 => f.annotated = false,
            _ => {}
        }
        if t.opens() {
            let next = line.get(k + 1).filter(|n| !n.is_comment() && n.line == t.end);
            let l = out.cur();
            let here = l.indent;
            let align = next.map(|n| (n.col, Out::width(l)));
            let tparams = k >= 2 && matches!(line[k - 1].tok, Some(Tok::Name(_))) && is_def(&line[k - 2]);
            frames.push(Frame { open: t.text.chars().next().unwrap(), align, indent: here, lambdas: 0, annotated: false, tparams, lambda_colon: false });
        }
    }
}

/// Blank lines between two items inside brackets.
fn blank_inside(p: &Item, t: &Item) -> usize {
    t.line.saturating_sub(p.end + 1)
}

/// Text of every token, comment and block boundary, to compare two versions of a file.
fn fingerprint(v: &[Item]) -> Vec<(u8, &str)> {
    v.iter()
        .map(|i| match &i.tok {
            None => (0, i.text.as_str()),
            Some(Tok::Newline) => (1, ""),
            Some(Tok::Indent) => (2, ""),
            Some(Tok::Dedent) => (3, ""),
            Some(Tok::Eof) => (4, ""),
            _ => (5, i.text.as_str()),
        })
        .collect()
}

/// The syntax tree as text without positions.
fn tree(text: &str, file: u32) -> Res<String> {
    let s = format!("{:?}", crate::parser::parse_file(file, text)?);
    let mut out = String::with_capacity(s.len() / 2);
    let mut rest = s.as_str();
    while let Some(i) = rest.find("Span {") {
        out.push_str(&rest[..i]);
        rest = &rest[i..];
        rest = &rest[rest.find('}').map_or(rest.len(), |j| j + 1)..];
    }
    out.push_str(rest);
    Ok(out)
}

/// Formats a file. Errors are syntax errors of the source, or a note that the formatter could not prove its result
/// equivalent (the caller must then leave the file alone).
pub fn format_text(text: &str, file: u32) -> Res<String> {
    let old = items(text, file)?;
    let tree_old = tree(text, file)?;
    let crlf = text.find('\n').is_some_and(|i| i > 0 && text.as_bytes()[i - 1] == b'\r');
    let bom = text.starts_with('\u{feff}');
    let new = layout(&old);
    let start = Span { file, line: 1, col: 1, len: 1 };
    let unsafe_result = |why: &str| {
        Error::new(start, format!("the formatter cannot format this file safely ({why}); it was left unchanged")).hint("this is a bug in 'cypra fmt'")
    };
    let again = items(&new, file).map_err(|e| unsafe_result(&e.msg))?;
    if let Some((a, b)) = fingerprint(&old).iter().zip(&fingerprint(&again)).find(|(a, b)| !same_piece(a, b)) {
        return Err(unsafe_result(&format!("{:?} would become {:?}", a.1, b.1)));
    }
    if old.len() != again.len() || !tree(&new, file).is_ok_and(|t| t == tree_old) {
        return Err(unsafe_result("the result would mean something else"));
    }
    if layout(&again) != new {
        return Err(unsafe_result("the result is not stable"));
    }
    let new = if crlf { new.replace("\r\n", "\n").replace('\n', "\r\n") } else { new };
    Ok(if bom { format!("\u{feff}{new}") } else { new })
}

/// Line endings inside multi-line strings and comments do not count.
fn same_piece(a: &(u8, &str), b: &(u8, &str)) -> bool {
    a.0 == b.0 && (a.1 == b.1 || a.1.replace("\r\n", "\n") == b.1.replace("\r\n", "\n"))
}

fn collect(p: &Path, out: &mut Vec<PathBuf>) -> std::io::Result<()> {
    if !p.is_dir() {
        out.push(p.to_path_buf());
        return Ok(());
    }
    let mut v: Vec<PathBuf> = std::fs::read_dir(p)?.flatten().map(|e| e.path()).collect();
    v.sort();
    for x in v {
        let hidden = x.file_name().is_some_and(|n| n.to_string_lossy().starts_with('.'));
        if x.is_dir() && !hidden {
            collect(&x, out)?;
        } else if x.extension().is_some_and(|e| e == "cyp") {
            out.push(x);
        }
    }
    Ok(())
}

pub const USAGE: &str = "usage: cypra fmt [--check] path...
  Formats .cyp files in place; folders are searched for them; '-' formats standard input.
  --check   change nothing, list the files that are not formatted and exit with status 1";

pub fn main(args: &[String]) -> i32 {
    let mut check = false;
    let mut paths = vec![];
    for a in args {
        match a.as_str() {
            "--check" => check = true,
            "-h" | "--help" => {
                println!("{USAGE}");
                return 0;
            }
            _ if a.starts_with('-') && a != "-" => {
                eprintln!("cypra fmt: unknown option '{a}'\n{USAGE}");
                return 2;
            }
            _ => paths.push(a.clone()),
        }
    }
    if paths.is_empty() {
        eprintln!("{USAGE}");
        return 2;
    }
    let mut files = vec![];
    for p in &paths {
        if let Err(e) = collect(Path::new(p), &mut files) {
            eprintln!("cypra fmt: cannot read {p}: {e}");
            return 2;
        }
    }
    let (mut changed, mut failed) = (0, 0);
    for f in &files {
        let shown = f.display().to_string().replace('\\', "/");
        let text = if shown == "-" {
            let mut s = String::new();
            std::io::Read::read_to_string(&mut std::io::stdin(), &mut s).map(|_| s)
        } else {
            std::fs::read_to_string(f)
        };
        let text = match text {
            Ok(t) => t,
            Err(e) => {
                eprintln!("cypra fmt: cannot read {shown}: {e}");
                failed += 1;
                continue;
            }
        };
        let id = add_source(shown.clone(), text.clone());
        let new = match format_text(&text, id) {
            Ok(n) => n,
            Err(e) => {
                eprintln!("{}", render(&e, use_color()).trim_end());
                failed += 1;
                continue;
            }
        };
        if new != text {
            changed += 1;
        }
        if check {
            if new != text {
                println!("would reformat {shown}");
            }
        } else if shown == "-" {
            print!("{new}");
        } else if new != text {
            // Write next to the file first, so that a full disk cannot destroy it.
            let tmp = f.with_extension(format!("cyp.tmp{}", std::process::id()));
            if let Err(e) = std::fs::write(&tmp, &new).and_then(|_| std::fs::rename(&tmp, f)) {
                let _ = std::fs::remove_file(&tmp);
                eprintln!("cypra fmt: cannot write {shown}: {e}");
                failed += 1;
                continue;
            }
            println!("formatted {shown}");
        }
    }
    if failed > 0 {
        2
    } else {
        (check && changed > 0) as i32
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn f(s: &str) -> String {
        let id = add_source("t.cyp".into(), s.into());
        format_text(s, id).unwrap_or_else(|e| panic!("{}", render(&e, false)))
    }

    #[test]
    fn spacing() {
        for (a, b) in [
            ("x=1+2*3", "x = 1 + 2 * 3"),
            ("x = - 1", "x = -1"),
            ("x = a- -b", "x = a - -b"),
            ("x=a**-b", "x = a ** -b"),
            ("print( x,y ,z )", "print(x, y, z)"),
            ("f (x) [ 0 ]", "f(x)[0]"),
            ("f(a = 1,b= - 2)", "f(a=1, b=-2)"),
            ("xs[ 1 : 2 ]", "xs[1:2]"),
            ("xs[ :: - 1 ]", "xs[::-1]"),
            ("d={ 'a' :1, 'b':  [ 1,2 ] }", "d = {'a': 1, 'b': [1, 2]}"),
            ("def f( a:int=1,b=2,* c)->int:return a", "def f(a: int = 1, b=2, *c) -> int: return a"),
            ("g=lambda x,y = 2:x+y", "g = lambda x, y=2: x + y"),
            ("xs[lambda :0]", "xs[lambda: 0]"),
            ("a , * b=xs", "a, *b = xs"),
            ("x=y ?? 0", "x = y ?? 0"),
            ("x = y ! . z ?. w", "x = y!.z?.w"),
            ("n : Node ? = None", "n: Node? = None"),
            ("x = a if b else(c)", "x = a if b else (c)"),
            ("return_ = not(a)", "return_ = not (a)"),
            ("x+=1;y -=2", "x += 1; y -= 2"),
            ("if(n:=len(xs))>2:pass", "if (n := len(xs)) > 2: pass"),
            ("xs = parallel [f(x) for x in ys]", "xs = parallel [f(x) for x in ys]"),
            ("x = parallel[0]", "x = parallel[0]"),
            ("from .m import(a,b)", "from .m import (a, b)"),
            ("x = a +% b*%c", "x = a +% b *% c"),
            ("@ inline\ndef f():pass", "@inline\ndef f(): pass"),
            ("x = a @ b", "x = a @ b"),
            ("print(not x,- y,~ z)", "print(not x, -y, ~z)"),
            ("def f[T:Ord](x:T)->T?:return x", "def f[T: Ord](x: T) -> T?: return x"),
            ("t = (1 , )", "t = (1,)"),
            ("print('a'  'b'\"c\")", "print('a' 'b' \"c\")"),
            ("x = f'{a  +  b}'", "x = f'{a  +  b}'"),
            ("عدد=5+ - س", "عدد = 5 + -س"),
            ("f(* xs)", "f(*xs)"),
            ("x = t . 0", "x = t. 0"),
            ("def f(self,o)->fn(int)->int:...", "def f(self, o) -> fn(int) -> int: ..."),
        ] {
            assert_eq!(f(a), format!("{b}\n"), "for {a:?}");
        }
    }

    #[test]
    fn blocks() {
        let s = "\n\ndef f(x):\n  # first\n  if x:\n        return 1 # one\n  # after if\n  return 2\n# about g\n\n\n\n\n\ndef g():\n\tpass\n\t# end of g\n\n";
        let want = "def f(x):\n    # first\n    if x:\n        return 1  # one\n    # after if\n    return 2\n# about g\n\n\ndef g():\n    pass\n    # end of g\n";
        assert_eq!(f(s), want);
        assert_eq!(f(want), want);
        assert_eq!(f("match (x,y):\n  case (0,_):pass\n  case -1:pass\n  case _:pass"), "match (x, y):\n    case (0, _): pass\n    case -1: pass\n    case _: pass\n");
        assert_eq!(f(""), "");
        assert_eq!(f("# only\n\n"), "# only\n");
    }

    #[test]
    fn continuation() {
        assert_eq!(f("x = foo(a,\n  b,\n)\n"), "x = foo(a,\n    b,\n)\n");
        assert_eq!(f("x=foo(a,\n      b,\n   c)\n"), "x = foo(a,\n        b,\n    c)\n");
        assert_eq!(f("x = foo(\n  a, # one\n     # two\n  [\n1,\n  2]\n  )\n"), "x = foo(\n    a,  # one\n        # two\n    [\n        1,\n        2]\n)\n");
        assert_eq!(f("x = a + \\\n b\n"), "x = a + \\\n    b\n");
        assert_eq!(f("x = 1    # a\nyy = 22  # b\nz = 3 # c\n"), "x = 1    # a\nyy = 22  # b\nz = 3  # c\n");
        assert_eq!(f("if x:\n  y=1     # a\n  zzz=22  # b\n  w   =   3 # c\n"), "if x:\n    y = 1     # a\n    zzz = 22  # b\n    w = 3  # c\n");
        assert_eq!(f("x = 1          # far\n"), "x = 1          # far\n");
        assert_eq!(f("s = \"\"\"a  \n   b\"\"\"  +  c\n"), "s = \"\"\"a  \n   b\"\"\" + c\n");
        assert_eq!(f("x = 1\r\nif x:\r\n  y=2\r\n"), "x = 1\r\nif x:\r\n    y = 2\r\n");
    }
}
