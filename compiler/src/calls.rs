//! The calls that led to an uncaught error, for programs that `cypra run` starts.
//!
//! The failing program hands over the addresses of the calls (see runtime/gc.c). The line tables in its file lead from there to lines of the
//! C code, and comments like //@3 in the C code to the statements of the source. All this costs the program nothing.
use crate::cgen::{declared, Marks};
use crate::diag::{source_path, Span};
use crate::driver::Compiled;
use std::path::Path;
use std::process::Command;

/// Name of a program in one piece in its line table
pub const WHOLE: &str = "@program";
/// How often addr2line is asked when its answer contradicts itself
const ASKED: usize = 5;
/// Calls that are shown at each end of a long list
const SHOWN: usize = 10;

/// The function that is defined from this line of the C code on. All other lines start at the margin, too.
fn defines(line: &str) -> Option<&str> {
    if !line.contains('{') || line.starts_with(['#', '/', '}', '{', '(']) {
        return None;
    }
    let name = declared(line);
    let at = name.as_ptr() as usize - line.as_ptr() as usize;
    let (before, after) = (line[..at].trim(), line[at + name.len()..].trim_start());
    let result = before.starts_with("static ") || !(before.is_empty() || before.starts_with("return") || before.contains(['=', '(', ')', '}', ';']));
    (after.starts_with('(') && result && !matches!(name, "if" | "for" | "while" | "switch")).then_some(name)
}

/// The function of the C code that line `n` (from 1 on) lies in.
fn function_at(text: &str, n: usize) -> Option<&str> {
    let lines: Vec<&str> = text.lines().skip(1).take(n).collect();
    lines.into_iter().rev().find_map(defines)
}

/// The function of the source and the statement that line `n` (from 1 on) of the C code belongs to; None for the library.
fn place(text: &str, n: usize, marks: &Marks) -> Option<(String, Span)> {
    let lines: Vec<&str> = text.lines().skip(1).take(n).collect(); // the first one is #line
    let mut at = None;
    for l in lines.iter().rev() {
        if let Some(k) = l.strip_prefix("//@") {
            at = at.or(k.parse::<usize>().ok());
        } else if let Some(f) = defines(l) {
            let (name, spans) = marks.get(f)?;
            return Some((name.clone(), *spans.get(at?)?));
        }
    }
    None
}

/// Address that the program file was linked for (Windows); elsewhere addresses count from 0.
fn image_base(exe: &Path) -> u64 {
    let read = || -> Option<u64> {
        use std::io::Read;
        let mut b = vec![0; 4096];
        let n = std::fs::File::open(exe).ok()?.read(&mut b).ok()?;
        let at = u32::from_le_bytes(b.get(0x3c..0x40)?.try_into().ok()?) as usize;
        let field = b.get(..n)?.get(at + 48..at + 56)?;
        (b[..2] == *b"MZ").then(|| u64::from_le_bytes(field.try_into().unwrap()))
    };
    read().unwrap_or(0)
}

/// Text to show behind the error message; `list` is what the program wrote.
pub fn text(exe: &Path, list: &str, c: &Compiled, cc: &str) -> Option<String> {
    let mut lines = list.lines().peekable();
    let failed = lines.next_if(|l| l.starts_with("at ")).and_then(|l| l[3..].split_once(' ')).map(|(n, f)| (n.parse().unwrap_or(0), f.to_string()));
    let base = image_base(exe);
    // the address of the call itself, not of what follows it
    let calls: Vec<String> = lines.filter_map(|l| Some(format!("{:#x}", u64::from_str_radix(l, 16).ok()?.checked_add(base)?.checked_sub(1)?))).collect();
    let tool = Path::new(cc).with_file_name("addr2line");
    let code = |file: &str| match &c.units {
        _ if file == WHOLE => Some((&c.code, &c.marks)),
        Some(u) => u.files.iter().find(|f| f.own.as_deref() == Some(file)).map(|f| (&f.text, &u.marks)),
        None => None,
    };
    // GNU addr2line for Windows sometimes leaves out functions that were inlined (about one answer of twenty, to the same question about the
    // same file). Such an answer names another function than the one that its line lies in: then it is asked again.
    let mut found: Vec<(String, u32, String)> = vec![];
    for _ in 0..ASKED {
        let out = Command::new(&tool).args(["-a", "-f", "-i", "-e"]).arg(exe).args(&calls).output().ok()?;
        let out = String::from_utf8_lossy(&out.stdout).to_string();
        // for each address: the address, then name and place of the function and of those it was inlined into
        let (mut now, mut whole) = (vec![], true);
        let mut out = out.lines();
        while let Some(l) = out.next() {
            if l.starts_with("0x") {
                continue;
            }
            let Some((file, n)) = out.next().and_then(|p| p.rsplit_once(':')) else { break };
            let (file, n) = (file.rsplit(['/', '\\']).next().unwrap_or(""), n.split(' ').next().and_then(|n| n.parse::<usize>().ok()).unwrap_or(0));
            if let Some((text, marks)) = code(file) {
                whole &= function_at(text, n).is_none_or(|f| f == l.split('.').next().unwrap_or(l)); // fn2.part.0 is a piece of fn2
                now.extend(place(text, n, marks).map(|(name, sp)| (source_path(sp.file), sp.line, name)));
            }
        }
        if whole || now.len() > found.len() {
            found = now;
        }
        if whole {
            break;
        }
    }
    if found.first().is_some_and(|f| failed == Some((f.1, f.0.clone()))) {
        found.remove(0); // the message itself shows this place
    }
    let mut s = String::new();
    let mut i = 0;
    while i < found.len() {
        if found.len() > 2 * SHOWN + 1 && i == SHOWN {
            s += &format!("... {} more calls\n", found.len() - 2 * SHOWN);
            i = found.len() - SHOWN;
        }
        let (file, line, name) = &found[i];
        s += &format!("called from {name} ({file}:{line})\n");
        i += 1;
    }
    Some(s)
}
