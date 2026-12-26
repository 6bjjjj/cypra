// lexer: tokenises a generated source text (input.src) of a small language and counts the tokens by kind (safe Rust).
// Identifiers, keywords, integers (decimal or 0x hex), floats, strings with backslash escapes, operators of one or two
// characters; comments run from '#' to the end of the line and are counted but not kept. Then it adds up the values of
// the integer and float literals, the lengths of the decoded strings, and counts every operator.
use std::collections::BTreeMap;
use std::fs;

#[allow(dead_code)] // the text of identifiers and keywords is not read by this program
enum TokenKind<'a> {
    Ident(&'a str),
    Keyword(&'a str),
    Int(&'a str),
    Float(&'a str),
    Str(String),
    Op(&'a str),
}

struct Token<'a> {
    kind: TokenKind<'a>,
    #[allow(dead_code)]
    line: u32,
}

struct Lexed<'a> {
    tokens: Vec<Token<'a>>,
    comments: u32,
    lines: u32,
}

fn is_keyword(word: &str) -> bool {
    matches!(
        word,
        "fn" | "let" | "if" | "else" | "while" | "for" | "in" | "return" | "true" | "false" | "null" | "and" | "or" | "not"
            | "break" | "continue" | "struct"
    )
}

fn is_operator(op: &str) -> bool {
    matches!(
        op,
        "==" | "!=" | "<=" | ">=" | "&&" | "||" | "->" | "+=" | "-=" | "*=" | "/=" | "::" | "+" | "-" | "*" | "/" | "%" | "<"
            | ">" | "=" | "!" | "&" | "|" | "^" | "~" | "(" | ")" | "{" | "}" | "[" | "]" | "," | ";" | "." | ":"
    )
}

fn unescape(c: char) -> char {
    match c {
        'n' => '\n',
        't' => '\t',
        other => other, // \" \\ and unknown escapes stand for the character itself
    }
}

fn tokenize(src: &str) -> Result<Lexed<'_>, String> {
    let bytes = src.as_bytes();
    let n = bytes.len();
    let mut tokens = Vec::new();
    let mut comments = 0;
    let mut line = 1;
    let mut i = 0;
    while i < n {
        let c = bytes[i];
        match c {
            b'\n' => {
                line += 1;
                i += 1;
            }
            b' ' | b'\t' | b'\r' => i += 1,
            b'#' => {
                i = src[i..].find('\n').map_or(n, |k| i + k);
                comments += 1;
            }
            b'a'..=b'z' | b'A'..=b'Z' | b'_' => {
                let start = i;
                i += 1;
                while i < n && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_') {
                    i += 1;
                }
                let word = &src[start..i];
                let kind = if is_keyword(word) { TokenKind::Keyword(word) } else { TokenKind::Ident(word) };
                tokens.push(Token { kind, line });
            }
            b'0'..=b'9' => {
                let start = i;
                if src[i..].starts_with("0x") {
                    i += 2;
                    while i < n && bytes[i].is_ascii_hexdigit() {
                        i += 1;
                    }
                    tokens.push(Token { kind: TokenKind::Int(&src[start..i]), line });
                } else {
                    while i < n && bytes[i].is_ascii_digit() {
                        i += 1;
                    }
                    if i + 1 < n && bytes[i] == b'.' && bytes[i + 1].is_ascii_digit() {
                        i += 1;
                        while i < n && bytes[i].is_ascii_digit() {
                            i += 1;
                        }
                        tokens.push(Token { kind: TokenKind::Float(&src[start..i]), line });
                    } else {
                        tokens.push(Token { kind: TokenKind::Int(&src[start..i]), line });
                    }
                }
            }
            b'"' => {
                i += 1;
                let mut start = i;
                let mut value = String::new();
                loop {
                    if i >= n || bytes[i] == b'\n' {
                        return Err(format!("line {}: unterminated string", line));
                    }
                    match bytes[i] {
                        b'"' => break,
                        b'\\' => {
                            value.push_str(&src[start..i]);
                            let escaped = src[i + 1..].chars().next().unwrap_or('\\');
                            value.push(unescape(escaped));
                            i += 1 + escaped.len_utf8();
                            start = i;
                        }
                        _ => i += 1,
                    }
                }
                value.push_str(&src[start..i]);
                i += 1;
                tokens.push(Token { kind: TokenKind::Str(value), line });
            }
            _ => {
                if i + 2 <= n && src.is_char_boundary(i + 2) && is_operator(&src[i..i + 2]) {
                    tokens.push(Token { kind: TokenKind::Op(&src[i..i + 2]), line });
                    i += 2;
                } else if c.is_ascii() && is_operator(&src[i..i + 1]) {
                    tokens.push(Token { kind: TokenKind::Op(&src[i..i + 1]), line });
                    i += 1;
                } else {
                    let ch = src[i..].chars().next().unwrap_or('?');
                    return Err(format!("line {}: unexpected character '{}'", line, ch));
                }
            }
        }
    }
    Ok(Lexed { tokens, comments, lines: line })
}

fn parse_int(text: &str) -> Result<i64, String> {
    let parsed = match text.strip_prefix("0x") {
        Some(digits) => i64::from_str_radix(digits, 16),
        None => text.parse::<i64>(),
    };
    parsed.map_err(|e| format!("bad integer {}: {}", text, e))
}

fn main() -> Result<(), String> {
    let src = fs::read_to_string("input.src").map_err(|e| format!("cannot read input.src: {}", e))?;
    let lexed = tokenize(&src)?;
    let kinds = ["ident", "keyword", "int", "float", "string", "op"];
    let mut counts = [0u64; 6];
    let mut operators: BTreeMap<&str, u64> = BTreeMap::new();
    let mut int_sum: i64 = 0;
    let mut float_sum = 0.0;
    let mut string_chars = 0;
    for token in &lexed.tokens {
        match &token.kind {
            TokenKind::Ident(_) => counts[0] += 1,
            TokenKind::Keyword(_) => counts[1] += 1,
            TokenKind::Int(text) => {
                counts[2] += 1;
                int_sum += parse_int(text)?;
            }
            TokenKind::Float(text) => {
                counts[3] += 1;
                float_sum += text.parse::<f64>().map_err(|e| format!("bad float {}: {}", text, e))?;
            }
            TokenKind::Str(value) => {
                counts[4] += 1;
                string_chars += value.len();
            }
            TokenKind::Op(text) => {
                counts[5] += 1;
                *operators.entry(text).or_insert(0) += 1;
            }
        }
    }
    println!("{} chars, {} lines, {} tokens, {} comments", src.len(), lexed.lines, lexed.tokens.len(), lexed.comments);
    for (kind, count) in kinds.iter().zip(counts.iter()) {
        println!("{:8} {}", kind, count);
    }
    println!("int sum {}, float sum {:.3}, string chars {}", int_sum, float_sum, string_chars);
    for (op, count) in &operators {
        println!("op {:3} {}", op, count);
    }
    Ok(())
}
