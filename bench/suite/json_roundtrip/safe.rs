// json_roundtrip: a hand-written JSON parser and printer (safe Rust, standard library only).
// Reads input.json, then ROUNDS times: parse it, count the values and add up the numbers, print the document again
// compactly, parse that text and print it once more. Both compact texts must be equal. The printer escapes like Python's
// json.dumps(ensure_ascii=True), so the compact text is pure ASCII.
use std::collections::BTreeMap;
use std::fmt::Write;
use std::fs;

const ROUNDS: usize = 3;

enum Json {
    Null,
    Bool(bool),
    Int(i64),
    Float(f64),
    Str(String),
    Arr(Vec<Json>),
    Obj(BTreeMap<String, Json>),
}

struct Parser<'a> {
    text: &'a str,
    bytes: &'a [u8],
    pos: usize,
}

type Result<T> = std::result::Result<T, String>;

impl<'a> Parser<'a> {
    fn new(text: &'a str) -> Self {
        Parser { text, bytes: text.as_bytes(), pos: 0 }
    }

    fn fail<T>(&self, what: &str) -> Result<T> {
        Err(format!("{} at position {}", what, self.pos))
    }

    fn peek(&self) -> Option<u8> {
        self.bytes.get(self.pos).copied()
    }

    fn parse(mut self) -> Result<Json> {
        let value = self.value()?;
        self.skip_whitespace();
        if self.pos != self.bytes.len() {
            return self.fail("extra data");
        }
        Ok(value)
    }

    fn skip_whitespace(&mut self) {
        while let Some(b' ' | b'\t' | b'\n' | b'\r') = self.peek() {
            self.pos += 1;
        }
    }

    fn value(&mut self) -> Result<Json> {
        self.skip_whitespace();
        match self.peek() {
            Some(b'{') => self.object(),
            Some(b'[') => self.array(),
            Some(b'"') => Ok(Json::Str(self.string()?)),
            Some(b't') => self.literal("true", Json::Bool(true)),
            Some(b'f') => self.literal("false", Json::Bool(false)),
            Some(b'n') => self.literal("null", Json::Null),
            Some(_) => self.number(),
            None => self.fail("unexpected end"),
        }
    }

    fn literal(&mut self, word: &str, value: Json) -> Result<Json> {
        if !self.text[self.pos..].starts_with(word) {
            return self.fail(&format!("expected {}", word));
        }
        self.pos += word.len();
        Ok(value)
    }

    fn object(&mut self) -> Result<Json> {
        self.pos += 1;
        let mut fields = BTreeMap::new();
        self.skip_whitespace();
        if self.peek() == Some(b'}') {
            self.pos += 1;
            return Ok(Json::Obj(fields));
        }
        loop {
            self.skip_whitespace();
            if self.peek() != Some(b'"') {
                return self.fail("expected a key");
            }
            let key = self.string()?;
            self.skip_whitespace();
            if self.peek() != Some(b':') {
                return self.fail("expected ':'");
            }
            self.pos += 1;
            let value = self.value()?;
            fields.insert(key, value);
            self.skip_whitespace();
            let c = self.peek();
            self.pos += 1;
            match c {
                Some(b'}') => return Ok(Json::Obj(fields)),
                Some(b',') => {}
                _ => return self.fail("expected ',' or '}'"),
            }
        }
    }

    fn array(&mut self) -> Result<Json> {
        self.pos += 1;
        let mut items = Vec::new();
        self.skip_whitespace();
        if self.peek() == Some(b']') {
            self.pos += 1;
            return Ok(Json::Arr(items));
        }
        loop {
            items.push(self.value()?);
            self.skip_whitespace();
            let c = self.peek();
            self.pos += 1;
            match c {
                Some(b']') => return Ok(Json::Arr(items)),
                Some(b',') => {}
                _ => return self.fail("expected ',' or ']'"),
            }
        }
    }

    fn string(&mut self) -> Result<String> {
        self.pos += 1;
        let mut result = String::new();
        let mut start = self.pos;
        loop {
            match self.peek() {
                None => return self.fail("unterminated string"),
                Some(b'"') => break,
                Some(b'\\') => {
                    result.push_str(&self.text[start..self.pos]);
                    let c = self.escape()?;
                    result.push(c);
                    start = self.pos;
                }
                Some(c) if c < 0x20 => return self.fail("control character in string"),
                Some(_) => self.pos += 1,
            }
        }
        result.push_str(&self.text[start..self.pos]);
        self.pos += 1;
        Ok(result)
    }

    fn hex4(&self, at: usize) -> Result<u32> {
        match self.text.get(at..at + 4).map(|digits| u32::from_str_radix(digits, 16)) {
            Some(Ok(code)) => Ok(code),
            _ => self.fail("bad \\u escape"),
        }
    }

    fn escape(&mut self) -> Result<char> {
        let c = match self.bytes.get(self.pos + 1) {
            Some(&c) => c,
            None => return self.fail("unterminated string"),
        };
        self.pos += 2;
        let simple = match c {
            b'"' => '"',
            b'\\' => '\\',
            b'/' => '/',
            b'b' => '\u{8}',
            b'f' => '\u{c}',
            b'n' => '\n',
            b'r' => '\r',
            b't' => '\t',
            b'u' => '\0',
            _ => return self.fail("bad escape"),
        };
        if c != b'u' {
            return Ok(simple);
        }
        let mut code = self.hex4(self.pos)?;
        self.pos += 4;
        if (0xD800..0xDC00).contains(&code) && self.text[self.pos..].starts_with("\\u") {
            let low = self.hex4(self.pos + 2)?;
            if (0xDC00..0xE000).contains(&low) {
                code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
                self.pos += 6;
            }
        }
        match char::from_u32(code) {
            Some(c) => Ok(c),
            None => self.fail("lone surrogate"),
        }
    }

    fn digits(&mut self) -> Result<()> {
        let start = self.pos;
        while let Some(b'0'..=b'9') = self.peek() {
            self.pos += 1;
        }
        if self.pos == start {
            return self.fail("expected a digit");
        }
        Ok(())
    }

    fn number(&mut self) -> Result<Json> {
        let start = self.pos;
        if self.peek() == Some(b'-') {
            self.pos += 1;
        }
        self.digits()?;
        let mut is_float = false;
        if self.peek() == Some(b'.') {
            is_float = true;
            self.pos += 1;
            self.digits()?;
        }
        if let Some(b'e' | b'E') = self.peek() {
            is_float = true;
            self.pos += 1;
            if let Some(b'+' | b'-') = self.peek() {
                self.pos += 1;
            }
            self.digits()?;
        }
        let lexeme = &self.text[start..self.pos];
        if is_float {
            match lexeme.parse::<f64>() {
                Ok(x) => Ok(Json::Float(x)),
                Err(_) => self.fail("bad number"),
            }
        } else {
            match lexeme.parse::<i64>() {
                Ok(n) => Ok(Json::Int(n)),
                Err(_) => self.fail("bad number"),
            }
        }
    }
}

fn push_escaped(out: &mut String, c: char) {
    match c {
        '"' => out.push_str("\\\""),
        '\\' => out.push_str("\\\\"),
        '\n' => out.push_str("\\n"),
        '\r' => out.push_str("\\r"),
        '\t' => out.push_str("\\t"),
        '\u{8}' => out.push_str("\\b"),
        '\u{c}' => out.push_str("\\f"),
        _ => {
            let code = c as u32;
            if code < 0x10000 {
                write!(out, "\\u{:04x}", code).unwrap();
            } else {
                let code = code - 0x10000;
                write!(out, "\\u{:04x}\\u{:04x}", 0xD800 + (code >> 10), 0xDC00 + (code & 0x3FF)).unwrap();
            }
        }
    }
}

fn dump_string(s: &str, out: &mut String) {
    out.push('"');
    let mut start = 0;
    for (i, c) in s.char_indices() {
        if c < ' ' || c > '~' || c == '"' || c == '\\' {
            out.push_str(&s[start..i]);
            push_escaped(out, c);
            start = i + c.len_utf8();
        }
    }
    out.push_str(&s[start..]);
    out.push('"');
}

fn dump(value: &Json, out: &mut String) {
    match value {
        Json::Null => out.push_str("null"),
        Json::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
        Json::Int(n) => write!(out, "{}", n).unwrap(),
        Json::Float(x) => write!(out, "{}", x).unwrap(),
        Json::Str(s) => dump_string(s, out),
        Json::Arr(items) => {
            out.push('[');
            for (i, item) in items.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                dump(item, out);
            }
            out.push(']');
        }
        Json::Obj(fields) => {
            out.push('{');
            for (i, (key, item)) in fields.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                dump_string(key, out);
                out.push(':');
                dump(item, out);
            }
            out.push('}');
        }
    }
}

fn to_json(value: &Json) -> String {
    let mut out = String::new();
    dump(value, &mut out);
    out
}

#[derive(Default)]
struct Stats {
    objects: u64,
    arrays: u64,
    strings: u64,
    numbers: u64,
    bools: u64,
    nulls: u64,
    total: f64,
}

fn walk(value: &Json, stats: &mut Stats) {
    match value {
        Json::Null => stats.nulls += 1,
        Json::Bool(_) => stats.bools += 1,
        Json::Int(n) => {
            stats.numbers += 1;
            stats.total += *n as f64;
        }
        Json::Float(x) => {
            stats.numbers += 1;
            stats.total += x;
        }
        Json::Str(_) => stats.strings += 1,
        Json::Arr(items) => {
            stats.arrays += 1;
            for item in items {
                walk(item, stats);
            }
        }
        Json::Obj(fields) => {
            stats.objects += 1;
            for item in fields.values() {
                walk(item, stats);
            }
        }
    }
}

fn main() -> std::result::Result<(), String> {
    let text = fs::read_to_string("input.json").map_err(|e| format!("cannot read input.json: {}", e))?;
    let mut total_length = 0;
    let mut stats = Stats::default();
    let mut compact = String::new();
    for _ in 0..ROUNDS {
        let doc = Parser::new(&text).parse()?;
        stats = Stats::default();
        walk(&doc, &mut stats);
        compact = to_json(&doc);
        let again = to_json(&Parser::new(&compact).parse()?);
        if again != compact {
            return Err("the second round trip changed the document".to_string());
        }
        total_length += compact.len();
    }
    let values = stats.objects + stats.arrays + stats.strings + stats.numbers + stats.bools + stats.nulls;
    println!("input {} chars, {} rounds", text.len(), ROUNDS);
    println!(
        "values {}: objects {}, arrays {}, strings {}, numbers {}, bools {}, nulls {}",
        values, stats.objects, stats.arrays, stats.strings, stats.numbers, stats.bools, stats.nulls
    );
    println!("sum of numbers {:.3}", stats.total);
    println!("compact length {}, all rounds {}", compact.len(), total_length);
    println!("head {}", &compact[..72.min(compact.len())]);
    println!("tail {}", &compact[compact.len() - 72.min(compact.len())..]);
    Ok(())
}
