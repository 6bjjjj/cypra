//! A small JSON reader and writer for the language server.
use std::fmt::Write;

#[derive(Clone, Debug, PartialEq)]
pub enum Json {
    Null,
    Bool(bool),
    Num(f64),
    Str(String),
    Arr(Vec<Json>),
    /// Keys keep their order.
    Obj(Vec<(String, Json)>),
}

impl From<&str> for Json {
    fn from(s: &str) -> Json {
        Json::Str(s.to_string())
    }
}
impl From<String> for Json {
    fn from(s: String) -> Json {
        Json::Str(s)
    }
}
impl From<bool> for Json {
    fn from(b: bool) -> Json {
        Json::Bool(b)
    }
}
impl From<usize> for Json {
    fn from(n: usize) -> Json {
        Json::Num(n as f64)
    }
}
impl From<Vec<Json>> for Json {
    fn from(v: Vec<Json>) -> Json {
        Json::Arr(v)
    }
}
impl From<Option<Json>> for Json {
    fn from(v: Option<Json>) -> Json {
        v.unwrap_or(Json::Null)
    }
}

/// `obj! { "a": 1usize, "b": "text" }`
#[macro_export]
macro_rules! obj {
    ($($k:literal : $v:expr),* $(,)?) => {
        $crate::json::Json::Obj(vec![$(($k.to_string(), $crate::json::Json::from($v))),*])
    };
}

static NULL: Json = Json::Null;

impl Json {
    /// Member of an object, or null.
    pub fn get(&self, key: &str) -> &Json {
        match self {
            Json::Obj(v) => v.iter().find(|(k, _)| k == key).map_or(&NULL, |(_, x)| x),
            _ => &NULL,
        }
    }
    pub fn str(&self) -> Option<&str> {
        if let Json::Str(s) = self { Some(s) } else { None }
    }
    pub fn num(&self) -> Option<usize> {
        if let Json::Num(n) = self { Some(*n as usize) } else { None }
    }
    pub fn arr(&self) -> &[Json] {
        if let Json::Arr(v) = self { v } else { &[] }
    }

    pub fn parse(text: &str) -> Result<Json, String> {
        let mut p = Reader { s: text.as_bytes(), i: 0 };
        let v = p.value(0)?;
        p.space();
        if p.i < p.s.len() {
            return Err(p.fail("unexpected text after the value"));
        }
        Ok(v)
    }

    pub fn write(&self, out: &mut String) {
        match self {
            Json::Null => out.push_str("null"),
            Json::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
            Json::Num(n) if n.fract() == 0.0 && n.abs() < 9e15 => write!(out, "{}", *n as i64).unwrap(),
            Json::Num(n) if n.is_finite() => write!(out, "{n}").unwrap(),
            Json::Num(_) => out.push_str("null"),
            Json::Str(s) => write_str(s, out),
            Json::Arr(v) => {
                out.push('[');
                for (i, x) in v.iter().enumerate() {
                    if i > 0 {
                        out.push(',');
                    }
                    x.write(out);
                }
                out.push(']');
            }
            Json::Obj(v) => {
                out.push('{');
                for (i, (k, x)) in v.iter().enumerate() {
                    if i > 0 {
                        out.push(',');
                    }
                    write_str(k, out);
                    out.push(':');
                    x.write(out);
                }
                out.push('}');
            }
        }
    }
    pub fn text(&self) -> String {
        let mut s = String::new();
        self.write(&mut s);
        s
    }
}

fn write_str(s: &str, out: &mut String) {
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => write!(out, "\\u{:04x}", c as u32).unwrap(),
            c => out.push(c),
        }
    }
    out.push('"');
}

struct Reader<'a> {
    s: &'a [u8],
    i: usize,
}

impl Reader<'_> {
    fn fail(&self, what: &str) -> String {
        format!("{what} at byte {}", self.i)
    }
    fn space(&mut self) {
        while self.s.get(self.i).is_some_and(|c| matches!(c, b' ' | b'\n' | b'\r' | b'\t')) {
            self.i += 1;
        }
    }
    fn word(&mut self, w: &str, v: Json) -> Result<Json, String> {
        if self.s[self.i..].starts_with(w.as_bytes()) {
            self.i += w.len();
            return Ok(v);
        }
        Err(self.fail("unexpected character"))
    }
    fn value(&mut self, depth: u32) -> Result<Json, String> {
        if depth > 200 {
            return Err(self.fail("nested too deeply"));
        }
        self.space();
        match self.s.get(self.i) {
            None => Err(self.fail("unexpected end")),
            Some(b'n') => self.word("null", Json::Null),
            Some(b't') => self.word("true", Json::Bool(true)),
            Some(b'f') => self.word("false", Json::Bool(false)),
            Some(b'"') => Ok(Json::Str(self.string()?)),
            Some(b'[') => {
                self.i += 1;
                let mut v = vec![];
                loop {
                    self.space();
                    if v.is_empty() && self.s.get(self.i) == Some(&b']') {
                        break;
                    }
                    v.push(self.value(depth + 1)?);
                    self.space();
                    match self.s.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b']') => break,
                        _ => return Err(self.fail("expected ',' or ']'")),
                    }
                }
                self.i += 1;
                Ok(Json::Arr(v))
            }
            Some(b'{') => {
                self.i += 1;
                let mut v = vec![];
                loop {
                    self.space();
                    if v.is_empty() && self.s.get(self.i) == Some(&b'}') {
                        break;
                    }
                    if self.s.get(self.i) != Some(&b'"') {
                        return Err(self.fail("expected a key"));
                    }
                    let k = self.string()?;
                    self.space();
                    if self.s.get(self.i) != Some(&b':') {
                        return Err(self.fail("expected ':'"));
                    }
                    self.i += 1;
                    v.push((k, self.value(depth + 1)?));
                    self.space();
                    match self.s.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b'}') => break,
                        _ => return Err(self.fail("expected ',' or '}'")),
                    }
                }
                self.i += 1;
                Ok(Json::Obj(v))
            }
            Some(_) => {
                let start = self.i;
                while self.s.get(self.i).is_some_and(|c| matches!(c, b'0'..=b'9' | b'-' | b'+' | b'.' | b'e' | b'E')) {
                    self.i += 1;
                }
                std::str::from_utf8(&self.s[start..self.i]).ok().and_then(|t| t.parse().ok()).map(Json::Num).ok_or_else(|| self.fail("unexpected character"))
            }
        }
    }
    fn hex(&mut self) -> Result<u32, String> {
        let h = self.s.get(self.i..self.i + 4).and_then(|h| std::str::from_utf8(h).ok()).and_then(|h| u32::from_str_radix(h, 16).ok());
        self.i += 4;
        h.ok_or_else(|| self.fail("bad \\u escape"))
    }
    fn string(&mut self) -> Result<String, String> {
        self.i += 1;
        let mut out: Vec<u8> = vec![];
        loop {
            let c = *self.s.get(self.i).ok_or_else(|| self.fail("unterminated string"))?;
            self.i += 1;
            match c {
                b'"' => break,
                b'\\' => {
                    let e = *self.s.get(self.i).ok_or_else(|| self.fail("unterminated string"))?;
                    self.i += 1;
                    let ch = match e {
                        b'n' => '\n',
                        b't' => '\t',
                        b'r' => '\r',
                        b'b' => '\u{8}',
                        b'f' => '\u{c}',
                        b'u' => {
                            let mut v = self.hex()?;
                            if (0xd800..0xdc00).contains(&v) && self.s[self.i..].starts_with(b"\\u") {
                                let back = self.i;
                                self.i += 2;
                                let lo = self.hex()?;
                                if (0xdc00..0xe000).contains(&lo) {
                                    v = 0x10000 + ((v - 0xd800) << 10) + (lo - 0xdc00);
                                } else {
                                    self.i = back;
                                }
                            }
                            char::from_u32(v).unwrap_or('\u{fffd}')
                        }
                        b'"' | b'\\' | b'/' => e as char,
                        _ => return Err(self.fail("unknown escape")),
                    };
                    out.extend(ch.encode_utf8(&mut [0; 4]).as_bytes());
                }
                _ => out.push(c),
            }
        }
        String::from_utf8(out).map_err(|_| self.fail("invalid UTF-8"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trip() {
        let t = r#"{"a":[1,-2.5,true,null,"x\n\"é\u0627\ud83d\ude00"],"b":{},"c":[]}"#;
        let v = Json::parse(t).unwrap();
        assert_eq!(v.get("a").arr()[4].str(), Some("x\n\"éا😀"));
        assert_eq!(Json::parse(&v.text()).unwrap(), v);
        for bad in ["", "{", "[1,", "\"a", "{\"a\" 1}", "1 2", "nul", "\"\\ud8", "[1,]"] {
            assert!(Json::parse(bad).is_err(), "{bad}");
        }
    }
}
