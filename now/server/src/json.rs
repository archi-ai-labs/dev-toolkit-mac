//! A small JSON value that round-trips: objects keep their key order and numbers keep their text, so a body
//! passed on with one field changed, or `ai.json` rewritten, keeps everything the user wrote.
//! Output matches `JSON.stringify` (compact) and `JSON.stringify(v, null, 2)` (pretty).

use std::fmt::Write as _;
use std::ops::Range;

#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Null,
    Bool(bool),
    Num(String),
    Str(String),
    Arr(Vec<Value>),
    Obj(Vec<(String, Value)>),
}

const MAX_DEPTH: usize = 128;

impl Value {
    pub fn obj() -> Value {
        Value::Obj(Vec::new())
    }
    pub fn str(s: impl Into<String>) -> Value {
        Value::Str(s.into())
    }
    pub fn int(n: i64) -> Value {
        Value::Num(n.to_string())
    }
    pub fn strs<S: AsRef<str>>(items: &[S]) -> Value {
        Value::Arr(items.iter().map(|s| Value::str(s.as_ref())).collect())
    }

    pub fn get(&self, key: &str) -> Option<&Value> {
        match self {
            Value::Obj(m) => m.iter().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }
    pub fn get_mut(&mut self, key: &str) -> Option<&mut Value> {
        match self {
            Value::Obj(m) => m.iter_mut().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }
    /// `o[key] = v`: replaces in place, or appends as JS does for a new key.
    pub fn set(&mut self, key: &str, v: Value) {
        if let Value::Obj(m) = self {
            match m.iter_mut().find(|(k, _)| k == key) {
                Some(slot) => slot.1 = v,
                None => m.push((key.to_string(), v)),
            }
        }
    }
    /// Builder form of `set`.
    pub fn with(mut self, key: &str, v: Value) -> Value {
        self.set(key, v);
        self
    }
    pub fn remove(&mut self, key: &str) {
        if let Value::Obj(m) = self {
            m.retain(|(k, _)| k != key);
        }
    }
    pub fn has(&self, key: &str) -> bool {
        self.get(key).is_some()
    }

    pub fn as_str(&self) -> Option<&str> {
        match self {
            Value::Str(s) => Some(s),
            _ => None,
        }
    }
    pub fn as_arr(&self) -> Option<&Vec<Value>> {
        match self {
            Value::Arr(a) => Some(a),
            _ => None,
        }
    }
    pub fn is_obj(&self) -> bool {
        matches!(self, Value::Obj(_))
    }
    /// `x === true` / `x === false`.
    pub fn is_true(&self) -> bool {
        matches!(self, Value::Bool(true))
    }
    pub fn is_false(&self) -> bool {
        matches!(self, Value::Bool(false))
    }
    /// JS truthiness.
    pub fn truthy(&self) -> bool {
        match self {
            Value::Null => false,
            Value::Bool(b) => *b,
            Value::Num(n) => n.parse::<f64>().map(|f| f != 0.0 && !f.is_nan()).unwrap_or(true),
            Value::Str(s) => !s.is_empty(),
            Value::Arr(_) | Value::Obj(_) => true,
        }
    }
    /// `Number(x)` for the kinds JSON has.
    pub fn number(&self) -> f64 {
        match self {
            Value::Null => 0.0,
            Value::Bool(b) => f64::from(u8::from(*b)),
            Value::Num(n) => n.parse().unwrap_or(f64::NAN),
            Value::Str(s) => {
                let t = s.trim();
                if t.is_empty() { 0.0 } else { t.parse().unwrap_or(f64::NAN) }
            }
            Value::Arr(_) | Value::Obj(_) => f64::NAN,
        }
    }

    pub fn to_json(&self) -> String {
        let mut out = String::new();
        write_compact(self, &mut out);
        out
    }
    /// `JSON.stringify(v, null, 2)`.
    pub fn to_pretty(&self) -> String {
        let mut out = String::new();
        write_pretty(self, &mut out, 0);
        out
    }
}

/// A JS number as JSON.stringify writes it, for numbers computed here.
pub fn num(f: f64) -> Value {
    if f.is_finite() && f.fract() == 0.0 && f.abs() < 1e21 {
        Value::Num(format!("{}", f as i64))
    } else if f.is_finite() {
        Value::Num(format!("{f}"))
    } else {
        Value::Null
    }
}

pub fn parse(text: &str) -> Result<Value, String> {
    let mut p = Parser { s: text.as_bytes(), i: 0 };
    p.ws();
    let v = p.value(0)?;
    p.ws();
    if p.i != p.s.len() {
        return Err(p.err("Unexpected non-whitespace character after JSON"));
    }
    Ok(v)
}

/// The fields of a JSON object and where each value lies in `text`, repeated keys included. The whole text is checked
/// and nothing is copied: a body of many megabytes can be passed on with one field changed. `None` in the place of
/// the list: valid JSON, but not an object.
pub fn fields(text: &str) -> Result<Option<Vec<(String, Range<usize>)>>, String> {
    let mut p = Parser { s: text.as_bytes(), i: 0 };
    let mut out = Vec::new();
    p.ws();
    let is_obj = p.s.get(p.i) == Some(&b'{');
    p.skip(0, Some(&mut out))?;
    p.ws();
    if p.i != p.s.len() {
        return Err(p.err("Unexpected non-whitespace character after JSON"));
    }
    Ok(is_obj.then_some(out))
}

struct Parser<'a> {
    s: &'a [u8],
    i: usize,
}

impl Parser<'_> {
    fn err(&self, what: &str) -> String {
        format!("{what} at position {}", self.i)
    }
    fn ws(&mut self) {
        while matches!(self.s.get(self.i), Some(b' ' | b'\t' | b'\n' | b'\r')) {
            self.i += 1;
        }
    }
    fn eat(&mut self, lit: &str) -> Result<(), String> {
        if self.s[self.i..].starts_with(lit.as_bytes()) {
            self.i += lit.len();
            Ok(())
        } else {
            Err(self.err("Unexpected token"))
        }
    }
    fn value(&mut self, depth: usize) -> Result<Value, String> {
        if depth > MAX_DEPTH {
            return Err(self.err("Too deeply nested"));
        }
        match self.s.get(self.i) {
            None => Err(self.err("Unexpected end of JSON input")),
            Some(b'n') => self.eat("null").map(|_| Value::Null),
            Some(b't') => self.eat("true").map(|_| Value::Bool(true)),
            Some(b'f') => self.eat("false").map(|_| Value::Bool(false)),
            Some(b'"') => self.string().map(Value::Str),
            Some(b'[') => {
                self.i += 1;
                let mut items = Vec::new();
                self.ws();
                if self.s.get(self.i) == Some(&b']') {
                    self.i += 1;
                    return Ok(Value::Arr(items));
                }
                loop {
                    self.ws();
                    items.push(self.value(depth + 1)?);
                    self.ws();
                    match self.s.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b']') => {
                            self.i += 1;
                            return Ok(Value::Arr(items));
                        }
                        _ => return Err(self.err("Expected ',' or ']'")),
                    }
                }
            }
            Some(b'{') => {
                self.i += 1;
                let mut obj = Value::obj();
                self.ws();
                if self.s.get(self.i) == Some(&b'}') {
                    self.i += 1;
                    return Ok(obj);
                }
                loop {
                    self.ws();
                    if self.s.get(self.i) != Some(&b'"') {
                        return Err(self.err("Expected property name"));
                    }
                    let k = self.string()?;
                    self.ws();
                    if self.s.get(self.i) != Some(&b':') {
                        return Err(self.err("Expected ':'"));
                    }
                    self.i += 1;
                    self.ws();
                    let v = self.value(depth + 1)?;
                    obj.set(&k, v); // a repeated key keeps its first place and its last value, as in JS
                    self.ws();
                    match self.s.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b'}') => {
                            self.i += 1;
                            return Ok(obj);
                        }
                        _ => return Err(self.err("Expected ',' or '}'")),
                    }
                }
            }
            Some(b'-' | b'0'..=b'9') => self.number(),
            Some(_) => Err(self.err("Unexpected token")),
        }
    }
    /// Steps over one value, with the same checks as `value`. `top`: note where this object's own fields are.
    fn skip(&mut self, depth: usize, mut top: Option<&mut Vec<(String, Range<usize>)>>) -> Result<(), String> {
        if depth > MAX_DEPTH {
            return Err(self.err("Too deeply nested"));
        }
        let open = match self.s.get(self.i) {
            Some(b'"') => return self.skip_string(),
            Some(c @ (b'[' | b'{')) => *c,
            _ => return self.value(depth).map(|_| ()),
        };
        let close = if open == b'[' { b']' } else { b'}' };
        self.i += 1;
        self.ws();
        if self.s.get(self.i) == Some(&close) {
            self.i += 1;
            return Ok(());
        }
        loop {
            self.ws();
            let mut key = None;
            if open == b'{' {
                if self.s.get(self.i) != Some(&b'"') {
                    return Err(self.err("Expected property name"));
                }
                if top.is_some() {
                    key = Some(self.string()?);
                } else {
                    self.skip_string()?;
                }
                self.ws();
                if self.s.get(self.i) != Some(&b':') {
                    return Err(self.err("Expected ':'"));
                }
                self.i += 1;
                self.ws();
            }
            let start = self.i;
            self.skip(depth + 1, None)?;
            if let (Some(list), Some(k)) = (top.as_deref_mut(), key) {
                list.push((k, start..self.i));
            }
            self.ws();
            match self.s.get(self.i) {
                Some(b',') => self.i += 1,
                Some(c) if *c == close => {
                    self.i += 1;
                    return Ok(());
                }
                _ => return Err(self.err("Expected ',' or the end")),
            }
        }
    }
    fn skip_string(&mut self) -> Result<(), String> {
        self.i += 1; // opening quote
        loop {
            match self.s.get(self.i) {
                None => return Err(self.err("Unterminated string in JSON")),
                Some(b'"') => {
                    self.i += 1;
                    return Ok(());
                }
                Some(b'\\') => {
                    self.i += 1;
                    match self.s.get(self.i) {
                        Some(b'"' | b'\\' | b'/' | b'b' | b'f' | b'n' | b'r' | b't') => self.i += 1,
                        Some(b'u') => {
                            self.i += 1;
                            self.hex4()?;
                        }
                        _ => return Err(self.err("Bad escaped character")),
                    }
                }
                Some(&b) if b < 0x20 => return Err(self.err("Bad control character in string literal")),
                Some(_) => self.i += 1,
            }
        }
    }
    fn number(&mut self) -> Result<Value, String> {
        let start = self.i;
        let digits = |p: &mut Self| {
            let s = p.i;
            while matches!(p.s.get(p.i), Some(b'0'..=b'9')) {
                p.i += 1;
            }
            p.i > s
        };
        if self.s.get(self.i) == Some(&b'-') {
            self.i += 1;
        }
        if self.s.get(self.i) == Some(&b'0') {
            self.i += 1;
        } else if !digits(self) {
            return Err(self.err("No number after minus sign"));
        }
        if self.s.get(self.i) == Some(&b'.') {
            self.i += 1;
            if !digits(self) {
                return Err(self.err("Unterminated fractional number"));
            }
        }
        if matches!(self.s.get(self.i), Some(b'e' | b'E')) {
            self.i += 1;
            if matches!(self.s.get(self.i), Some(b'+' | b'-')) {
                self.i += 1;
            }
            if !digits(self) {
                return Err(self.err("Exponent part is missing a number"));
            }
        }
        Ok(Value::Num(String::from_utf8_lossy(&self.s[start..self.i]).into_owned()))
    }
    fn hex4(&mut self) -> Result<u32, String> {
        let h = self.s.get(self.i..self.i + 4).and_then(|b| std::str::from_utf8(b).ok()).ok_or_else(|| self.err("Bad Unicode escape"))?;
        let v = u32::from_str_radix(h, 16).map_err(|_| self.err("Bad Unicode escape"))?;
        self.i += 4;
        Ok(v)
    }
    fn string(&mut self) -> Result<String, String> {
        self.i += 1; // opening quote
        let mut out = Vec::new();
        loop {
            match self.s.get(self.i) {
                None => return Err(self.err("Unterminated string in JSON")),
                Some(b'"') => {
                    self.i += 1;
                    return String::from_utf8(out).map_err(|_| self.err("Invalid UTF-8"));
                }
                Some(b'\\') => {
                    self.i += 1;
                    let c = *self.s.get(self.i).ok_or_else(|| self.err("Bad escaped character"))?;
                    self.i += 1;
                    let ch = match c {
                        b'"' => '"',
                        b'\\' => '\\',
                        b'/' => '/',
                        b'b' => '\u{8}',
                        b'f' => '\u{c}',
                        b'n' => '\n',
                        b'r' => '\r',
                        b't' => '\t',
                        b'u' => {
                            let hi = self.hex4()?;
                            let code = if (0xD800..0xDC00).contains(&hi) && self.s[self.i..].starts_with(b"\\u") {
                                let save = self.i;
                                self.i += 2;
                                let lo = self.hex4()?;
                                if (0xDC00..0xE000).contains(&lo) {
                                    0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00)
                                } else {
                                    self.i = save;
                                    0xFFFD
                                }
                            } else {
                                hi
                            };
                            char::from_u32(code).unwrap_or('\u{FFFD}') // lone surrogates cannot live in a Rust string
                        }
                        _ => return Err(self.err("Bad escaped character")),
                    };
                    let mut buf = [0u8; 4];
                    out.extend_from_slice(ch.encode_utf8(&mut buf).as_bytes());
                }
                Some(&b) if b < 0x20 => return Err(self.err("Bad control character in string literal")),
                Some(&b) => {
                    out.push(b);
                    self.i += 1;
                }
            }
        }
    }
}

pub fn quote(s: &str, out: &mut String) {
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\u{8}' => out.push_str("\\b"),
            '\u{c}' => out.push_str("\\f"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
}

fn write_compact(v: &Value, out: &mut String) {
    match v {
        Value::Null => out.push_str("null"),
        Value::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
        Value::Num(n) => out.push_str(n),
        Value::Str(s) => quote(s, out),
        Value::Arr(a) => {
            out.push('[');
            for (i, x) in a.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                write_compact(x, out);
            }
            out.push(']');
        }
        Value::Obj(m) => {
            out.push('{');
            for (i, (k, x)) in m.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                quote(k, out);
                out.push(':');
                write_compact(x, out);
            }
            out.push('}');
        }
    }
}

fn write_pretty(v: &Value, out: &mut String, level: usize) {
    let pad = |out: &mut String, n: usize| out.extend(std::iter::repeat(' ').take(n * 2));
    match v {
        Value::Arr(a) if !a.is_empty() => {
            out.push_str("[\n");
            for (i, x) in a.iter().enumerate() {
                pad(out, level + 1);
                write_pretty(x, out, level + 1);
                out.push_str(if i + 1 < a.len() { ",\n" } else { "\n" });
            }
            pad(out, level);
            out.push(']');
        }
        Value::Obj(m) if !m.is_empty() => {
            out.push_str("{\n");
            for (i, (k, x)) in m.iter().enumerate() {
                pad(out, level + 1);
                quote(k, out);
                out.push_str(": ");
                write_pretty(x, out, level + 1);
                out.push_str(if i + 1 < m.len() { ",\n" } else { "\n" });
            }
            pad(out, level);
            out.push('}');
        }
        other => write_compact(other, out),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fields_of_an_object_without_copying() {
        let text = r#" {"model" : "a\"b", "n":[1,{"model":"in"}], "m\u006fdel":"c","x":-1.5e3 } "#;
        let f = fields(text).unwrap().unwrap();
        let at: Vec<_> = f.iter().map(|(k, r)| (k.as_str(), &text[r.clone()])).collect();
        assert_eq!(at, [("model", r#""a\"b""#), ("n", r#"[1,{"model":"in"}]"#), ("model", r#""c""#), ("x", "-1.5e3")]);
        assert_eq!(fields("[1]").unwrap(), None);
        assert_eq!(fields("{}").unwrap().unwrap(), []);
        let deep = "[".repeat(200) + &"]".repeat(200);
        for bad in ["", "{", r#"{"a"}"#, r#"{"a":1,}"#, r#"{"a":"\x"}"#, r#"{"a":1} b"#, r#"{"a":[1 2]}"#, "{\"a\":\"\n\"}", &deep] {
            assert!(fields(bad).is_err() && parse(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn round_trip_keeps_order_and_numbers() {
        let text = r#"{"z":1,"a":[1.50,-0,2e3,{"k":null}],"s":"tiếng \"Việt\"\n😀","t":true,"e":{},"l":[]}"#;
        let v = parse(text).unwrap();
        assert_eq!(v.to_json(), text);
    }

    #[test]
    fn escapes_and_surrogates() {
        let v = parse(r#""\u0041\ud83d\ude00\/\b\u0001""#).unwrap();
        assert_eq!(v.as_str(), Some("A😀/\u{8}\u{1}"));
        assert_eq!(v.to_json(), "\"A😀/\\b\\u0001\"");
    }

    #[test]
    fn repeated_key_keeps_first_place_last_value() {
        assert_eq!(parse(r#"{"a":1,"b":2,"a":3}"#).unwrap().to_json(), r#"{"a":3,"b":2}"#);
    }

    #[test]
    fn rejects_bad_json() {
        for bad in ["", "{", "[1,]", "{\"a\" 1}", "01x", "\"a", "tru", "1 2", "{\"a\":1,}", "\"\u{1}\""] {
            assert!(parse(bad).is_err(), "{bad:?}");
        }
        let deep = "[".repeat(200) + &"]".repeat(200);
        assert!(parse(&deep).is_err());
    }

    #[test]
    fn pretty_matches_js() {
        let v = parse(r#"{"providers":[{"id":"x","models":[],"o":{}}],"n":1}"#).unwrap();
        assert_eq!(
            v.to_pretty(),
            "{\n  \"providers\": [\n    {\n      \"id\": \"x\",\n      \"models\": [],\n      \"o\": {}\n    }\n  ],\n  \"n\": 1\n}"
        );
    }

    #[test]
    fn numbers_and_truthiness() {
        assert_eq!(num(4000.0).to_json(), "4000");
        assert_eq!(num(1.5).to_json(), "1.5");
        assert_eq!(Value::str(" ").number(), 0.0);
        assert!(Value::str("abc").number().is_nan());
        assert!(!Value::Num("0".into()).truthy() && Value::Num("0.1".into()).truthy() && !Value::str("").truthy());
    }
}
