//! Tokeniser: turns source text into tokens with INDENT/DEDENT/NEWLINE like Python.
use crate::diag::*;

#[derive(Clone, Debug, PartialEq)]
pub enum FPiece {
    Lit(String),
    /// Source text of the expression, its position, conversion (`r`, `s`, or 0) and format spec pieces.
    Expr { src: String, span: Span, debug: bool, conv: u8, spec: Vec<FPiece> },
}

#[derive(Clone, Debug, PartialEq)]
pub enum Tok {
    Name(String),
    Int(u64),
    Float(f64),
    /// 2.5j
    Imag(f64),
    Str(String),
    Bytes(Vec<u8>),
    FStr(Vec<FPiece>),
    /// Keywords and punctuation, all `'static` spellings.
    Op(&'static str),
    Newline,
    Indent,
    Dedent,
    Eof,
}

#[derive(Clone, Debug)]
pub struct Token {
    pub tok: Tok,
    pub span: Span,
}

const KEYWORDS: &[&str] = &[
    "and", "as", "assert", "break", "class", "continue", "def", "del", "elif", "else", "except", "False", "finally",
    "for", "from", "global", "if", "import", "in", "is", "lambda", "None", "nonlocal", "not", "or", "pass", "raise",
    "return", "True", "try", "while", "with", "yield",
];

// Longest first so that a simple prefix scan works.
const OPS: &[&str] = &[
    "**=", "//=", "<<=", ">>=", "+%=", "-%=", "*%=", "...", "**", "//", "<<", ">>", "+%", "-%", "*%", "+=", "-=", "*=",
    "/=", "%=", "&=", "|=", "^=", "==", "!=", "<=", ">=", "->", ":=", "??", "?.", "@=", "+", "-", "*", "/", "%", "&", "|",
    "^", "~", "<", ">", "=", "(", ")", "[", "]", "{", "}", ",", ":", ".", ";", "@", "?", "!",
];

pub struct Lexer<'a> {
    src: &'a [char],
    pos: usize,
    file: u32,
    line: u32,
    col: u32,
    out: Vec<Token>,
    /// Width and exact white space of the enclosing blocks.
    indents: Vec<(usize, String)>,
    depth: Vec<(char, Span)>,
    /// Comments with their line and whether they stand alone, kept for the formatter.
    pub comments: Vec<(u32, u32, String)>,
}

pub fn tokenize(file: u32, text: &str) -> Res<Vec<Token>> {
    let chars: Vec<char> = text.strip_prefix('\u{feff}').unwrap_or(text).chars().collect();
    let mut lx = Lexer::new(&chars, file, 1, 1);
    lx.run(true)?;
    Ok(lx.out)
}

/// Tokenise an expression embedded in an f-string.
pub fn tokenize_expr(text: &str, at: Span) -> Res<Vec<Token>> {
    let chars: Vec<char> = text.chars().collect();
    let mut lx = Lexer::new(&chars, at.file, at.line, at.col);
    lx.depth.push(('{', at));
    lx.run(false)?;
    Ok(lx.out)
}

impl<'a> Lexer<'a> {
    pub fn new(src: &'a [char], file: u32, line: u32, col: u32) -> Self {
        Lexer { src, pos: 0, file, line, col, out: vec![], indents: vec![(0, String::new())], depth: vec![], comments: vec![] }
    }
    fn peek(&self, n: usize) -> char {
        *self.src.get(self.pos + n).unwrap_or(&'\0')
    }
    fn at_end(&self) -> bool {
        self.pos >= self.src.len()
    }
    fn bump(&mut self) -> char {
        if self.at_end() {
            return '\0'; // callers notice the end through at_end()
        }
        let c = self.src[self.pos];
        self.pos += 1;
        if c == '\n' {
            self.line += 1;
            self.col = 1;
        } else {
            self.col += 1;
        }
        c
    }
    fn here(&self) -> Span {
        Span { file: self.file, line: self.line, col: self.col, len: 1 }
    }
    fn span_from(&self, s: Span) -> Span {
        Span { len: if self.line == s.line { (self.col - s.col).max(1) } else { 1 }, ..s }
    }
    fn push(&mut self, tok: Tok, start: Span) {
        let span = self.span_from(start);
        self.out.push(Token { tok, span });
    }

    fn run(&mut self, whole_file: bool) -> Res<()> {
        if whole_file {
            self.line_start()?;
        }
        loop {
            while matches!(self.peek(0), ' ' | '\t' | '\r' | '\u{c}') && !self.at_end() {
                self.bump();
            }
            if self.at_end() {
                break;
            }
            let c = self.peek(0);
            let start = self.here();
            if c == '#' {
                let mut text = String::new();
                while !self.at_end() && self.peek(0) != '\n' {
                    text.push(self.bump());
                }
                self.comments.push((start.line, start.col, text.trim_end().to_string()));
                continue;
            }
            if c == '\\' && (self.peek(1) == '\n' || (self.peek(1) == '\r' && self.peek(2) == '\n')) {
                while self.bump() != '\n' {}
                continue;
            }
            if c == '\n' {
                self.bump();
                if self.depth.is_empty() {
                    if !matches!(self.out.last().map(|t| &t.tok), None | Some(Tok::Newline | Tok::Indent | Tok::Dedent)) {
                        self.out.push(Token { tok: Tok::Newline, span: start });
                    }
                    self.line_start()?;
                }
                continue;
            }
            if c.is_ascii_digit() || (c == '.' && self.peek(1).is_ascii_digit()) {
                self.number()?;
                continue;
            }
            if c == '"' || c == '\'' {
                self.string("", start)?;
                continue;
            }
            if c == '_' || c.is_alphabetic() {
                let mut s = String::new();
                while self.peek(0) == '_' || self.peek(0).is_alphanumeric() || is_mark(self.peek(0)) {
                    s.push(self.bump());
                }
                if matches!(self.peek(0), '"' | '\'') && s.len() <= 2 {
                    let low = s.to_ascii_lowercase();
                    if matches!(low.as_str(), "r" | "f" | "b" | "rf" | "fr" | "rb" | "br") {
                        self.string(&low, start)?;
                        continue;
                    }
                }
                match KEYWORDS.iter().find(|k| **k == s) {
                    Some(k) => self.push(Tok::Op(k), start),
                    None => self.push(Tok::Name(s), start),
                }
                continue;
            }
            let op = OPS.iter().find(|op| op.chars().enumerate().all(|(i, oc)| self.peek(i) == oc));
            let Some(&op) = op else {
                let hint = match c {
                    '،' => Some("use the Latin comma ','"),
                    '؛' => Some("use the Latin semicolon ';'"),
                    '“' | '”' | '‘' | '’' => Some("use straight quotes"),
                    _ => None,
                };
                let e = Error::new(start, format!("unexpected character '{c}'"));
                return Err(match hint {
                    Some(h) => e.hint(h),
                    None => e,
                });
            };
            for _ in 0..op.len() {
                self.bump();
            }
            match op {
                "(" | "[" | "{" => self.depth.push((op.chars().next().unwrap(), start)),
                ")" | "]" | "}" => {
                    let want = match op {
                        ")" => '(',
                        "]" => '[',
                        _ => '{',
                    };
                    match self.depth.pop() {
                        Some((o, _)) if o == want => {}
                        Some((o, sp)) => {
                            return Err(Error::new(start, format!("'{op}' does not match '{o}'")).note("opened here", sp))
                        }
                        None => return err(start, format!("unmatched '{op}'")),
                    }
                }
                _ => {}
            }
            self.push(Tok::Op(op), start);
        }
        let end = self.here();
        if whole_file {
            if let Some((o, sp)) = self.depth.last() {
                return err(*sp, format!("'{o}' was never closed"));
            }
            if !matches!(self.out.last().map(|t| &t.tok), None | Some(Tok::Newline | Tok::Dedent)) {
                self.out.push(Token { tok: Tok::Newline, span: end });
            }
            for _ in 1..self.indents.len() {
                self.out.push(Token { tok: Tok::Dedent, span: end });
            }
        }
        self.out.push(Token { tok: Tok::Eof, span: end });
        Ok(())
    }

    /// Measures indentation at the beginning of a logical line and emits INDENT/DEDENT.
    fn line_start(&mut self) -> Res<()> {
        loop {
            let (mut width, mut spaces, mut tabs) = (0, false, false);
            let from = self.pos;
            while matches!(self.peek(0), ' ' | '\t' | '\u{c}') && !self.at_end() {
                if self.bump() == '\t' {
                    tabs = true;
                    width = (width / 8 + 1) * 8;
                } else {
                    spaces = true;
                    width += 1;
                }
            }
            if self.at_end() {
                return Ok(());
            }
            match self.peek(0) {
                '\n' => {
                    self.bump();
                    continue;
                }
                '\r' => {
                    self.bump();
                    continue;
                }
                '#' => {
                    let start = self.here();
                    let mut text = String::new();
                    while !self.at_end() && self.peek(0) != '\n' {
                        text.push(self.bump());
                    }
                    self.comments.push((start.line, start.col, text.trim_end().to_string()));
                    continue;
                }
                _ => {}
            }
            let here = self.here();
            if tabs && spaces {
                return Err(Error::new(here, "indentation mixes tabs and spaces").hint("use 4 spaces per level"));
            }
            let white: String = self.src[from..self.pos].iter().collect();
            let (cur, outer) = self.indents.last().unwrap().clone();
            let consistent = white.starts_with(&outer) || outer.starts_with(&white);
            if !consistent {
                return Err(Error::new(here, "indentation mixes tabs and spaces").hint("use 4 spaces per level everywhere"));
            }
            if width > cur {
                self.indents.push((width, white));
                self.out.push(Token { tok: Tok::Indent, span: here });
            } else if width < cur {
                while self.indents.last().unwrap().0 > width {
                    self.indents.pop();
                    self.out.push(Token { tok: Tok::Dedent, span: here });
                }
                if self.indents.last().unwrap().0 != width {
                    return err(here, "this line's indentation does not match any enclosing block");
                }
            }
            return Ok(());
        }
    }

    fn number(&mut self) -> Res<()> {
        let start = self.here();
        let radix = match (self.peek(0), self.peek(1).to_ascii_lowercase()) {
            ('0', 'x') => 16,
            ('0', 'b') => 2,
            ('0', 'o') => 8,
            _ => 10,
        };
        let mut s = String::new();
        if radix != 10 {
            self.bump();
            self.bump();
            while self.peek(0).is_ascii_alphanumeric() || self.peek(0) == '_' {
                let c = self.bump();
                if c != '_' {
                    s.push(c);
                }
            }
            let sp = self.span_from(start);
            if s.is_empty() || !s.chars().all(|c| c.is_digit(radix)) {
                return err(sp, "invalid number");
            }
            let v = u64::from_str_radix(&s, radix).map_err(|_| Error::new(sp, "integer literal does not fit in 64 bits"))?;
            self.push(Tok::Int(v), start);
            return Ok(());
        }
        let mut is_float = false;
        loop {
            let c = self.peek(0);
            if c.is_ascii_digit() {
                s.push(self.bump());
            } else if c == '_' && self.peek(1).is_ascii_digit() {
                self.bump();
            } else if c == '.' && !is_float && self.peek(1) != '.' && !(self.peek(1).is_alphabetic() && !matches!(self.peek(1), 'e' | 'E')) {
                is_float = true;
                s.push(self.bump());
            } else if matches!(c, 'e' | 'E')
                && (self.peek(1).is_ascii_digit() || (matches!(self.peek(1), '+' | '-') && self.peek(2).is_ascii_digit()))
            {
                is_float = true;
                s.push(self.bump());
                s.push(self.bump());
                while self.peek(0).is_ascii_digit() || (self.peek(0) == '_' && self.peek(1).is_ascii_digit()) {
                    let d = self.bump();
                    if d != '_' {
                        s.push(d);
                    }
                }
                break;
            } else {
                break;
            }
        }
        let sp = self.span_from(start);
        if matches!(self.peek(0), 'j' | 'J') && !(self.peek(1).is_alphanumeric() || self.peek(1) == '_') {
            self.bump();
            self.push(Tok::Imag(s.parse().map_err(|_| Error::new(sp, "invalid number"))?), start);
            return Ok(());
        }
        if self.peek(0).is_alphabetic() || self.peek(0) == '_' {
            return err(sp, format!("invalid number: unexpected '{}' after it", self.peek(0)));
        }
        if is_float {
            self.push(Tok::Float(s.parse().map_err(|_| Error::new(sp, "invalid number"))?), start);
        } else {
            if s.len() > 1 && s.starts_with('0') && s.chars().any(|c| c != '0') {
                return Err(Error::new(sp, "integer literals cannot start with 0").hint("write octal numbers as 0o17"));
            }
            let v: u64 = s.parse().map_err(|_| {
                Error::new(sp, "integer literal does not fit in 64 bits").hint("use BigInt from the bigint module")
            })?;
            self.push(Tok::Int(v), start);
        }
        Ok(())
    }

    fn escape(&mut self, out: &mut String, bytes: bool) -> Res<()> {
        let at = self.here();
        self.bump();
        if self.at_end() {
            return err(at, "unterminated string");
        }
        let c = self.bump();
        let hex = |lx: &mut Self, n: usize| -> Res<u32> {
            let mut v = 0;
            for _ in 0..n {
                let d = lx.peek(0).to_digit(16).ok_or_else(|| Error::new(at, format!("expected {n} hex digits in escape")))?;
                lx.bump();
                v = v * 16 + d;
            }
            Ok(v)
        };
        match c {
            'n' => out.push('\n'),
            't' => out.push('\t'),
            'r' => out.push('\r'),
            'a' => out.push('\x07'),
            'b' => out.push('\x08'),
            'f' => out.push('\x0c'),
            'v' => out.push('\x0b'),
            'e' => out.push('\x1b'),
            '\\' | '\'' | '"' => out.push(c),
            '\n' => {}
            '\r' if self.peek(0) == '\n' => {
                self.bump();
            }
            'x' => {
                let v = hex(self, 2)?;
                out.push(char::from_u32(v).unwrap());
            }
            'u' | 'U' if !bytes => {
                let v = hex(self, if c == 'u' { 4 } else { 8 })?;
                out.push(char::from_u32(v).ok_or_else(|| Error::new(at, "not a valid Unicode code point"))?);
            }
            // one to three octal digits, "\033[1m"
            '0'..='7' => {
                let mut v = c.to_digit(8).unwrap();
                for _ in 0..2 {
                    let Some(d) = self.peek(0).to_digit(8) else { break };
                    self.bump();
                    v = v * 8 + d;
                }
                if bytes && v > 255 {
                    return Err(Error::new(at, format!("'\\{v:o}' is no byte: the largest one is '\\377'")));
                }
                out.push(char::from_u32(v).unwrap());
            }
            _ => {
                return Err(Error::new(at, format!("unknown escape '\\{c}'")).hint("write '\\\\' for a backslash, or use r\"...\""))
            }
        }
        Ok(())
    }

    fn string(&mut self, prefix: &str, start: Span) -> Res<()> {
        let raw = prefix.contains('r');
        let fstr = prefix.contains('f');
        let bytes = prefix.contains('b');
        let q = self.bump();
        let triple = self.peek(0) == q && self.peek(1) == q;
        if triple {
            self.bump();
            self.bump();
        }
        if fstr {
            let pieces = self.fstring_body(q, triple, raw, start)?;
            self.push(Tok::FStr(pieces), start);
            return Ok(());
        }
        let mut s = String::new();
        loop {
            if self.at_end() || (!triple && self.peek(0) == '\n') {
                return err(start, "unterminated string");
            }
            let c = self.peek(0);
            if c == q && (!triple || (self.peek(1) == q && self.peek(2) == q)) {
                for _ in 0..if triple { 3 } else { 1 } {
                    self.bump();
                }
                break;
            }
            if c == '\\' {
                if raw {
                    s.push(self.bump());
                    if !self.at_end() {
                        s.push(self.bump());
                    }
                } else {
                    self.escape(&mut s, bytes)?;
                }
            } else if c == '\r' && self.peek(1) == '\n' {
                self.bump();
            } else {
                s.push(self.bump());
            }
        }
        if bytes {
            let mut b = vec![];
            for c in s.chars() {
                if c as u32 > 255 {
                    return err(start, "bytes literals can only contain characters up to \\xff");
                }
                b.push(c as u32 as u8);
            }
            self.push(Tok::Bytes(b), start);
        } else {
            self.push(Tok::Str(s), start);
        }
        Ok(())
    }

    fn fstring_body(&mut self, q: char, triple: bool, raw: bool, start: Span) -> Res<Vec<FPiece>> {
        let mut pieces = vec![];
        let mut lit = String::new();
        loop {
            if self.at_end() || (!triple && self.peek(0) == '\n') {
                return err(start, "unterminated f-string");
            }
            let c = self.peek(0);
            if c == q && (!triple || (self.peek(1) == q && self.peek(2) == q)) {
                for _ in 0..if triple { 3 } else { 1 } {
                    self.bump();
                }
                break;
            }
            match c {
                '{' if self.peek(1) == '{' => {
                    self.bump();
                    self.bump();
                    lit.push('{');
                }
                '}' if self.peek(1) == '}' => {
                    self.bump();
                    self.bump();
                    lit.push('}');
                }
                '}' => return Err(Error::new(self.here(), "single '}' in f-string").hint("write '}}' for a literal brace")),
                '{' => {
                    if !lit.is_empty() {
                        pieces.push(FPiece::Lit(std::mem::take(&mut lit)));
                    }
                    self.replacement(&mut pieces, q, triple, start)?;
                }
                '\\' if raw => lit.push(self.bump()),
                '\\' => self.escape(&mut lit, false)?,
                '\r' if self.peek(1) == '\n' => {
                    self.bump();
                }
                _ => lit.push(self.bump()),
            }
        }
        if !lit.is_empty() {
            pieces.push(FPiece::Lit(lit));
        }
        Ok(pieces)
    }

    /// `{expr[=][!r][:spec]}`; the opening brace is the current character.
    fn replacement(&mut self, pieces: &mut Vec<FPiece>, q: char, triple: bool, start: Span) -> Res<()> {
        let open = self.here();
        self.bump();
        let span = self.here();
        let mut src = String::new();
        let mut depth: Vec<char> = vec![];
        loop {
            if self.at_end() || (!triple && self.peek(0) == '\n') {
                return err(open, "'{' was never closed in this f-string");
            }
            let c = self.peek(0);
            if (c == '"' || c == '\'') && !(c == q && depth.is_empty() && !triple && !self.closes_inner(c)) {
                // nested string literal: copy it verbatim
                src.push(self.bump());
                while !self.at_end() && self.peek(0) != c {
                    if self.peek(0) == '\n' {
                        return err(start, "unterminated string inside f-string");
                    }
                    if self.peek(0) == '\\' {
                        src.push(self.bump());
                    }
                    src.push(self.bump());
                }
                if self.at_end() {
                    return err(start, "unterminated string inside f-string");
                }
                src.push(self.bump());
                continue;
            }
            if depth.is_empty() {
                if c == '}' || c == ':' {
                    break;
                }
                if c == '!' && self.peek(1) != '=' && matches!(self.peek(1), 'r' | 's' | 'a') && matches!(self.peek(2), '}' | ':') {
                    break;
                }
                if c == '=' && self.peek(1) != '=' && !src.ends_with(['=', '!', '<', '>', ':']) {
                    let mut k = 1;
                    while self.peek(k) == ' ' {
                        k += 1;
                    }
                    if matches!(self.peek(k), '}' | ':') || (self.peek(k) == '!' && self.peek(k + 1) != '=') {
                        break;
                    }
                }
            }
            match c {
                '(' | '[' | '{' => depth.push(c),
                ')' | ']' | '}' => {
                    depth.pop();
                }
                _ => {}
            }
            src.push(self.bump());
        }
        if src.trim().is_empty() {
            return err(open, "empty expression in f-string");
        }
        let mut debug = false;
        if self.peek(0) == '=' {
            debug = true;
            let mut text = src.clone();
            text.push(self.bump());
            while self.peek(0) == ' ' {
                text.push(self.bump());
            }
            pieces.push(FPiece::Lit(text));
        }
        let mut conv = 0;
        if self.peek(0) == '!' {
            self.bump();
            conv = self.bump() as u8;
        }
        let mut spec = vec![];
        if self.peek(0) == ':' {
            self.bump();
            let mut lit = String::new();
            loop {
                if self.at_end() || self.peek(0) == '\n' {
                    return err(open, "'{' was never closed in this f-string");
                }
                match self.peek(0) {
                    '}' => break,
                    '{' => {
                        if !lit.is_empty() {
                            spec.push(FPiece::Lit(std::mem::take(&mut lit)));
                        }
                        self.replacement(&mut spec, q, triple, start)?;
                    }
                    _ => lit.push(self.bump()),
                }
            }
            if !lit.is_empty() {
                spec.push(FPiece::Lit(lit));
            }
        }
        if self.at_end() || self.peek(0) != '}' {
            return err(open, "'{' was never closed in this f-string");
        }
        self.bump();
        pieces.push(FPiece::Expr { src, span, debug, conv, spec });
        Ok(())
    }

    /// Same-quote strings inside a replacement field are allowed when they close again before the line ends.
    fn closes_inner(&self, q: char) -> bool {
        let mut i = 1;
        while self.pos + i < self.src.len() && self.peek(i) != '\n' {
            if self.peek(i) == q {
                return true;
            }
            i += 1;
        }
        false
    }
}

/// Combining marks (Arabic diacritics and the like) continue an identifier.
fn is_mark(c: char) -> bool {
    matches!(c as u32, 0x300..=0x36f | 0x610..=0x61a | 0x64b..=0x65f | 0x670 | 0x6d6..=0x6dc | 0x93a..=0x94f | 0x200c..=0x200d)
}

pub fn lex_comments(file: u32, text: &str) -> Vec<(u32, u32, String)> {
    let chars: Vec<char> = text.strip_prefix('\u{feff}').unwrap_or(text).chars().collect();
    let mut lx = Lexer::new(&chars, file, 1, 1);
    let _ = lx.run(true);
    lx.comments
}
