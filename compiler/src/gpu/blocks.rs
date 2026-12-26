//! Loops whose threads share memory (team.rs) as a text for OpenGL, so for the cards of AMD and Intel and for NVIDIA's cards without CUDA.
//!
//! The generator writes the same statements as for ptx.rs. What differs is said here:
//! * `barrier()` in GLSL makes threads wait, but does not promise that they see what the others have written before: `meet_()` does both.
//! * A thread must never leave a block alone, because the others would wait for it for ever, and with them the screen. So the question whether the start was
//!   given up, which every thread of an ordinary loop asks for itself, is asked by one thread for all.
//! * Sums over a block are added up in the order of ptx.rs: 32 neighbours in halves (16, 8, 4, 2, 1 threads apart), then the eight results one after the
//!   other. So all cards give the same floats.
//! * OpenGL promises 32 KB of memory for a block (and 1024 threads). How much a text needs is written into the program; std/gpu.h asks the card, and one that
//!   has less gets the ordinary text.
//!
//! Blocks that collect what they add to a list (`find_collects` in glsl.rs) are in the ordinary text: NEAR says whether they do on this card.
//!
//! No such text, but the ordinary one:
//! * where threads could read different numbers for a condition that all of them have to follow (gpu:races),
//! * sums of floats into a list of the block that several rounds may change at once: GLSL has no such operation for floats.
use super::kir::*;
use super::team::Team;

/// Can this loop have such a text?
pub fn possible(k: &Kernel, t: &Team) -> bool {
    !k.opt.races && t.loops.values().all(|l| l.atomics.iter().all(|r| matches!(k.regs[*r].t, KT::Int(q) if q.bits() == 32)))
}

const MEET: &str = "void meet_() { memoryBarrierShared(); memoryBarrierBuffer(); barrier(); }\n";

/// The finished text; `both`: numbers of the buffers that the loop reads and writes
pub fn finish(text: &str, both: &[usize]) -> String {
    // `float list_7[104];` among the variables of an iteration
    let own: Vec<String> = text.split_once("void it_(").map_or("", |x| x.1).lines().filter_map(|l| {
        let (t, name) = l.strip_suffix("];")?.split_once(' ')?;
        let (name, n) = name.split_once('[')?;
        (n.parse::<u32>().is_ok() && words(t).count() == 1).then(|| name.to_string())
    }).collect();
    let mut room = 12000;
    let mut o = write_out(&text.lines().collect::<Vec<_>>(), &own, &mut room).join("\n") + "\n";
    o = o.replace("barrier();", "meet_();");
    o = o.replace("if (err_[3] == w_[10]) return;", "if (gl_LocalInvocationIndex == 0u) stop_ = err_[3] == w_[10] ? 1 : 0;\nmeet_();\nif (stop_ != 0) return;");
    for b in both { o = o.replace(&format!(" buffer B{b} {{"), &format!(" coherent buffer B{b} {{")); }
    let mut more = String::from(MEET);
    if o.contains("stop_") { more.push_str("shared int stop_;\n"); }
    let sums: Vec<(&str, &str)> = [("groupAdd", "x + y"), ("groupMin", "min(x, y)"), ("groupMax", "max(x, y)")].into_iter().filter(|f| o.contains(&format!("{}(", f.0))).collect();
    if !sums.is_empty() { more.push_str("shared float wave_[GROUP];\n"); }
    for (name, two) in sums {
        more.push_str(&format!(
            "float {name}(float x) {{\nuint i = gl_LocalInvocationIndex;\nfor (uint far = 16u; far > 0u; far >>= 1) {{ wave_[i] = x; meet_(); float y = wave_[i ^ far]; x = {two}; meet_(); }}\n\
             wave_[i] = x; meet_();\nx = wave_[0];\nfor (uint k = 32u; k < uint(GROUP); k += 32u) {{ float y = wave_[k]; x = {two}; }}\nmeet_();\nreturn x; }}\n"
        ));
    }
    // behind the variables that every text has
    let at = o.find("uint e_ = 0xFFFFFFFFu;").and_then(|a| o[a..].find('\n').map(|n| a + n + 1)).expect("the variables of the frame");
    o.insert_str(at, &more);
    o
}

/// Loops with a known number of rounds whose variable is the index of a list of the thread itself (`own`) are written out. Such a list is in registers only when
/// every index is known: one that moves is enough, and all of it goes to slow memory. ptx.rs writes out all short loops; here the others stay, because the
/// drivers take long for long texts.
fn write_out(lines: &[&str], own: &[String], room: &mut usize) -> Vec<String> {
    let mut o: Vec<String> = vec![];
    let mut i = 0;
    while i < lines.len() {
        let Some((n, from, to, copy)) = rounds(lines[i]) else {
            o.push(lines[i].to_string());
            i += 1;
            continue;
        };
        // the line that closes it
        let (mut depth, mut end) = (0i32, i);
        loop {
            depth += lines[end].matches('{').count() as i32 - lines[end].matches('}').count() as i32;
            if depth <= 0 || end + 1 == lines.len() { break; }
            end += 1;
        }
        let body = write_out(&lines[i + 1..end], own, room);
        let var = copy.split(' ').nth(1).unwrap_or("");
        let needed = body.iter().any(|l| own.iter().any(|name| indices(l, name).any(|x| words(x).any(|w| w == var))));
        let (times, size) = ((to - from).max(0) as usize, body.len() + 2);
        let whole = lines[end].trim() == "}" && depth == 0 && !body.iter().any(|l| l.contains("break;") || l.contains("continue;"));
        if whole && needed && times <= 256 && times * size <= *room {
            *room -= times * size;
            for k in from..to {
                o.push(format!("{{ const int i{n} = {k}; {copy}"));
                o.extend(body.iter().cloned());
                o.push("}".into());
            }
        } else {
            o.push(lines[i].to_string());
            o.extend(body);
            o.push(lines[end].to_string());
        }
        i = end + 1;
    }
    o
}
/// What stands between the brackets behind this name
fn indices<'a>(l: &'a str, name: &'a str) -> impl Iterator<Item = &'a str> {
    l.match_indices(name).filter_map(move |(at, _)| {
        let rest = l[at + name.len()..].strip_prefix('[')?;
        let mut depth = 1;
        let end = rest.char_indices().find(|(_, c)| { depth += match c { '[' => 1, ']' => -1, _ => 0 }; depth == 0 })?.0;
        Some(&rest[..end])
    })
}
fn words(x: &str) -> impl Iterator<Item = &str> { x.split(|c: char| !c.is_ascii_alphanumeric() && c != '_') }

/// `for (int i7 = 0, h7 = 8; i7 < h7; i7 += 1) { int r12 = i7;`: the number of the loop, its bounds, and what the first line does besides
fn rounds(l: &str) -> Option<(u32, i32, i32, &str)> {
    let (head, copy) = l.strip_prefix("for (int i")?.split_once(") { ")?;
    let (n, rest) = head.split_once(" = ")?;
    let n: u32 = n.parse().ok()?;
    let (from, rest) = rest.split_once(&format!(", h{n} = "))?;
    let to = rest.strip_suffix(&format!("; i{n} < h{n}; i{n} += 1"))?;
    Some((n, from.parse().ok()?, to.parse().ok()?, copy))
}

/// Bytes of memory of the block that the text declares
pub fn room(text: &str) -> u32 {
    let mut sum = 0;
    for l in text.split("shared ").skip(1) {
        let Some(l) = l.split(';').next() else { continue };
        let mut w = l.splitn(2, ' ');
        let (Some(t), Some(name)) = (w.next(), w.next()) else { continue };
        let size = match t { "int" | "uint" | "float" | "bool" => 4, "int64_t" | "uint64_t" | "double" => 8, _ => continue };
        let n = name.split_once('[').map_or(1, |(_, n)| n.trim_end_matches(']').parse().unwrap_or(super::ptx::GROUP));
        sum += size * n;
    }
    sum
}
