//! Loops for the processor that the program runs on.
//!
//! A program file has to run on every x86-64, and for the oldest of them the C compiler knows vectors of 16 bytes, no way to round or to
//! count bits in one instruction, and no multiplication of four numbers. So `cypra build` writes a function whose loops gain from more than
//! that twice: `fn7_b` for every processor and `fn7_w` for those with AVX2 and what came with it. The function `fn7` that everybody calls is
//! a test of a number that the runtime has found out when the program started (runtime/cpu.h).
//! Functions with lanes (masks.rs) have a third version, `fn7_z`, for processors with AVX-512: vectors stay at 32 bytes, but there are twice as many
//! registers for them, and masks cost less. Measured on Zen 5: 1.67 times as fast as with AVX2 (vectors of 64 bytes: 1.86; older processors
//! work at a lower clock with those). Other loops gained nothing.
//! `cypra run` compiles for the processor that it runs on: there is one version of these functions, the one that this processor can use.
//!
//! All other functions stay as they are. They would not gain, and code for single numbers may even lose: gcc 13 copies them with instructions
//! that wait for the old contents of the register, when it may use AVX.
//!
//! Which functions? Those with a loop full of `a & ~b` and turned words, as in hashes: the oldest processors need two or three instructions for each of
//! them, newer ones a single one, which also leaves both numbers where they were. Those with an innermost loop over elements of lists that has no checks left (measured: the C compiler makes vectors of two
//! thirds of these loops, and of hardly any with a check that can fail), and those with a loop that rounds numbers or counts bits. Then those that
//! call such a small function in a loop, so that the test is outside of that loop and the C compiler can still put one into the other.
//!
//! Some instructions belong to no level: those for SHA and the product without carries. The module bits has a function for each, which is right on every
//! processor, because it asks `cyb_has_...()` first and otherwise computes the same with ordinary instructions. A function of the program that uses
//! such a function gets a version `fn7_x`, for processors that have what it needs. There the answer to the question is 1, the C compiler puts the
//! instruction in its place, and the other way disappears. So no program can meet an instruction that its processor does not know.
//! All of this works on the finished C code, like units.rs, which comes after it.
use super::units::{arguments, declarations, declared, quoted, words, Parts};
use super::*;

/// Does this processor have what the third version needs?
fn newest() -> bool {
    #[cfg(target_arch = "x86_64")]
    return !std::env::var("CYPRA_CPU").is_ok_and(|v| matches!(v.as_str(), "basic" | "v1" | "v2" | "v3")) && is_x86_feature_detected!("avx512f") && is_x86_feature_detected!("avx512bw")
        && is_x86_feature_detected!("avx512cd") && is_x86_feature_detected!("avx512dq") && is_x86_feature_detected!("avx512vl");
    #[cfg(not(target_arch = "x86_64"))]
    false
}

/// What the program knows of processors that are newer than the first x86-64
#[derive(Clone, Copy, Default, PartialEq)]
pub enum Wide {
    /// Nothing. Headers may still choose while the program runs, see CY_LEVELS in cypra.h.
    #[default]
    No,
    /// It runs at once, on this processor, and that has AVX2.
    Here,
    /// It runs everywhere and chooses when it starts.
    Both,
    /// Nobody runs it: `cypra check --explain` asks what would become of the loops.
    Explain,
}
impl Wide {
    pub fn both() -> Wide { if cfg!(target_arch = "x86_64") { Wide::Both } else { Wide::No } }
    /// For a program that starts on this machine now. The variable CYPRA_CPU lowers the level, as in runtime/cpu.h.
    pub fn here() -> Wide {
        #[cfg(target_arch = "x86_64")]
        if !std::env::var("CYPRA_CPU").is_ok_and(|v| matches!(v.as_str(), "basic" | "v1" | "v2"))
            && is_x86_feature_detected!("avx2") && is_x86_feature_detected!("bmi1") && is_x86_feature_detected!("bmi2")
            && is_x86_feature_detected!("lzcnt") && is_x86_feature_detected!("popcnt") && is_x86_feature_detected!("f16c")
        {
            return Wide::Here;
        }
        Wide::No
    }
}

/// Instructions without a level: the question in runtime/bits.h, the bit in cy_special (runtime/cypra.h), what the C compiler calls them
const SPECIAL: [(&str, u32, &str); 2] = [("cyb_has_sha", 1, "sha,sse4.1,ssse3"), ("cyb_has_clmul", 2, "pclmul,sse4.1,ssse3")];
/// Those that this processor has. CYPRA_CPU as in runtime/cpu.h: a level alone leaves them out.
fn special_here() -> u32 {
    #[cfg(target_arch = "x86_64")]
    {
        let most = std::env::var("CYPRA_CPU").unwrap_or_default();
        let known = matches!(most.split('+').next(), Some("basic" | "v1" | "v2" | "v3" | "v4"));
        let may = |name: &str| !known || most.contains(name);
        let sse = is_x86_feature_detected!("ssse3") && is_x86_feature_detected!("sse4.1");
        return u32::from(sse && is_x86_feature_detected!("sha") && may("+sha")) | u32::from(sse && is_x86_feature_detected!("pclmulqdq") && may("+clmul")) << 1;
    }
    #[allow(unreachable_code)]
    0
}
/// A function for processors that have `needs`, and also level 3 when `wide`
fn special_target(needs: u32, wide: bool) -> String {
    let names: Vec<&str> = SPECIAL.iter().filter(|s| needs & s.1 != 0).map(|s| s.2).chain(wide.then_some("avx2,bmi,bmi2,lzcnt,popcnt,f16c")).collect();
    format!("__attribute__((target(\"{}\"))) ", names.join(","))
}

/// Stands in front of ways that only pay with vectors of 32 bytes (blocks.rs). It is 0, except in the versions that have them.
const ONLY_WIDE: &str = "BG_WIDE_VECTORS";
fn at_level(text: &str, level: &str) -> String { super::units::replaced(text, |w| (w == ONLY_WIDE).then_some(level)) }
/// What follows the name of a function in its versions: for every processor, for those with AVX2, for those with special instructions, and for those
/// with AVX-512, which only functions with lanes have
pub const VERSIONS: [&str; 4] = ["_b", "_w", "_x", "_z"];
const CHOICE: [&str; 3] = ["return cy_cpu >= 3 ? ", "return cy_cpu >= 4 ? ", "return (cy_special & "];
/// Is it a function that only calls one of its versions?
pub fn chooses(text: &str) -> bool { text.ends_with("; }") && CHOICE.iter().any(|c| text.contains(c)) }
/// Bigger functions (counted in identifiers) stay as they are: main programs that do everything in one function.
const LARGEST: usize = 6000;
/// The C compiler puts functions up to this size into the loops that call them, and bigger ones when the program says @inline,
const SMALL: usize = 150;
const SMALL_INLINE: usize = 600;
/// and one of this size may do nothing but pass its arguments on.
const GLUE: usize = 100;

/// So many `~`, `<<` and operations on blocks of sixteen bytes (runtime/bits.h) in a round of a loop are worth a version for processors that have
/// `a & ~b`, and a word turned by some bits into another register, as one instruction, and whose instructions for vectors leave their operands alone.
const MIXES: usize = 8;
const BLOCKS: [&str; 17] = ["low8", "high8", "sum8", "add16", "xor", "and", "or", "add32", "add64", "shift", "turn", "next", "swap32", "swap64", "swap128", "sha", "clmul"];

/// What a call means for the loop around it
#[derive(Clone, Copy, PartialEq)]
enum Call {
    /// A few instructions that work on vectors, too
    Plain,
    /// One instruction for newer processors, and a call or a long sequence for the oldest
    Better,
    /// May raise an error: the loop has an exit in the middle, and the C compiler does not make vectors of it.
    Check,
    Heavy,
}

/// `at`: where the parenthesis opens
fn call(name: &str, text: &str, at: usize) -> Call {
    const PLAIN: &[&str] = &[
        "sqrt", "sqrtf", "fabs", "fabsf", "copysign", "copysignf", "fmin", "fmax", "fminf", "fmaxf", "memcpy", "_Pragma", "if", "for", "while", "switch", "return", "sizeof", "offsetof", "typeof", "__typeof__",
        // conversions that cannot fail where the C compiler knows the range, which it mostly does
        "CY_CONV", "BG_SHLK", "CY_LEN", "CY_LIKELY", "CY_UNLIKELY", "CY_SMALL2", "bg_bits64", "bg_bits32", "bg_float64", "bg_float32", "bg_mod_once", "bg_mod_near", "bg_slow_way", "bg_pick32", "bg_pick64",
        // lanes, see masks.rs
        "BG_EACH", "BG_MASK_N", "BG_MASK_F", "BG_MASK_I", "BG_MASK_U", "BG_MASK_PICK", "BG_MASK_ALL_F", "BG_MASK_ALL_I", "BG_MASK_I2F", "BG_MASK_SQRT", "BG_MASK_SAR", "BG_MASK_1", "BG_MASK_2",
        "BG_MASK_MULU", "BG_IN_RANGE", "bg_pace", "bg_pace_note", "bg_ticks", "bg_mod31", "bg_div31", "bg_mod31_", "bg_div31_", "bg_modn", "bg_divn", "bg_no_row", "bg_rows_apart", "bg_least", "bg_low", "bg_far", "bg_beside", "bg_turns",
    ];
    const BETTER: &[&str] = &["BG_MASK_ANY", "bg_pack", "cy_popcount", "floor", "floorf", "ceil", "ceilf", "trunc", "truncf", "rint", "rintf", "nearbyint"];
    // which argument has to be a number that is not 0, so that nothing is left to test
    const DIVIDES: &[(&str, usize)] = &[("cy_floordiv", 1), ("cy_mod", 1), ("cy_udiv", 1), ("cy_umod", 1), ("cy_fdiv", 1), ("cy_idiv", 1), ("cy_truediv", 1), ("bg_mod_pos", 1), ("bg_div_pos", 1), ("bg_shift", 0)];
    const CHECKS: &[&str] = &["cy_f2i", "cy_shr", "bg_shl", "bg_iabs", "bg_range_len", "bg_m_sqrt", "bg_f2i", "bg_div_by", "bg_mod_by", "bg_udiv_by", "bg_umod_by", "BG_SURE", "BG_HOLD", "BG_KEEP", "bg_froot", "bg_sure_index", "bg_wrong_list", "cy_throw"];
    const BUILTIN: &[&str] = &["sqrt", "fabs", "copysign", "fmin", "fmax", "ctz", "clz", "bswap", "expect", "unreachable", "memcpy", "constant_p", "isinf", "isnan"];
    if let Some(d) = DIVIDES.iter().find(|d| d.0 == name) {
        let digits = arguments(text, at).get(d.1).is_some_and(|a| a.starts_with(|c: char| ('1'..='9').contains(&c)) || a.starts_with("0."));
        return if digits { Call::Plain } else { Call::Check };
    }
    if let Some(b) = name.strip_prefix("__builtin_") {
        return if b.starts_with("popcount") || BETTER.contains(&b) { Call::Better } else if BUILTIN.iter().any(|x| b.starts_with(x)) { Call::Plain } else if b.ends_with("_overflow") { Call::Check } else { Call::Heavy };
    }
    match name {
        _ if PLAIN.contains(&name) || name.starts_with("cyb_") && name != "cyb_append" => Call::Plain,
        _ if BETTER.contains(&name) || name == EXTREME || name == UNDER => Call::Better,
        "CY_ADD" | "CY_SUB" | "CY_MUL" | "CY_ADDT" | "CY_SUBT" | "CY_MULT" | "BG_QADD" | "BG_QSUB" | "BG_QMUL" | "bg_quiet_f2i" => Call::Check,
        _ if CHECKS.contains(&name) || ["cy_fail_", "cy_index", "cy_raise"].iter().any(|p| name.starts_with(p)) => Call::Check,
        _ if name.strip_prefix("raise").is_some_and(|n| n.bytes().all(|c| c.is_ascii_digit())) => Call::Check,
        _ => Call::Heavy,
    }
}

/// Is it a call that neither raises nor changes anything? (for apart.rs)
pub fn harmless(name: &str, text: &str, at: usize) -> bool { name != EXTREME && name != UNDER && matches!(call(name, text, at), Call::Plain | Call::Better) }

/// What is in a loop or in a function
#[derive(Clone, Default)]
struct Work {
    heavy: bool,
    checks: bool,
    better: bool,
    /// Reads or writes elements of lists
    elements: bool,
    /// Functions of the program that it calls
    calls: Vec<usize>,
    /// The first call that keeps the C compiler from using vectors
    obstacle: Option<String>,
    /// Special instructions that it asks for
    needs: u32,
    /// How often it writes `~` or `<<`
    mixes: usize,
}
impl Work {
    fn count(&mut self, c: Call, name: &str) {
        if matches!(c, Call::Check | Call::Heavy) && self.obstacle.is_none() {
            self.obstacle = Some(name.to_string());
        }
        match c {
            Call::Plain => {}
            Call::Better => self.better = true,
            Call::Check => self.checks = true,
            Call::Heavy => self.heavy = true,
        }
    }
}

struct Func<'a> {
    name: &'a str,
    text: &'a str,
    /// Place of the text in the whole
    at: usize,
    words: Vec<(u32, u32)>,
    all: Work,
    /// Functions that it calls in a loop
    often: Vec<usize>,
    /// What is in each loop, without the loops inside of it; is it an innermost one?
    loops: Vec<(Work, bool)>,
    /// Where each loop begins and ends
    begins: Vec<usize>,
    ends: Vec<usize>,
    /// Can there be two of it?
    fixed: bool,
}

/// Where the statement ends that begins at `i`
fn statement_end(b: &[u8], mut i: usize) -> usize {
    let mut depth = 0;
    while i < b.len() {
        if let Some(j) = quoted(b, i) {
            i = j;
            continue;
        }
        match b[i] {
            b'(' | b'{' | b'[' => depth += 1,
            b')' | b'}' | b']' => {
                depth -= 1;
                if depth == 0 && b[i] == b'}' || depth < 0 {
                    return i + 1;
                }
            }
            b';' if depth == 0 => return i + 1,
            _ => {}
        }
        i += 1;
    }
    i
}
fn closing(b: &[u8], mut i: usize) -> usize {
    let mut depth = 0;
    while i < b.len() {
        if let Some(j) = quoted(b, i) {
            i = j;
            continue;
        }
        match b[i] {
            b'(' => depth += 1,
            b')' => {
                depth -= 1;
                if depth == 0 {
                    return i;
                }
            }
            _ => {}
        }
        i += 1;
    }
    i
}

fn look<'a>(text: &'a str, at: usize, index: &HashMap<&'a str, usize>) -> Func<'a> {
    let (words, b) = (words(text), text.as_bytes());
    let body = text.find('{').unwrap_or(text.len());
    // a generator jumps to addresses of its labels, and a loop for the graphics card keeps what it has learnt
    let fixed = !text.starts_with("static ") || words.len() > LARGEST || text[..body].contains("noreturn") || text[..body].contains("CY_NORET") || text.contains("&&Y") || text.contains("CygLists");
    let mut f = Func { name: declared(text), text, at, words, all: Work::default(), often: vec![], loops: vec![], begins: vec![], ends: vec![], fixed };
    if f.words.len() > LARGEST {
        f.all.heavy = true;
        return f; // looking at every loop would take long
    }
    let word = |w: &(u32, u32)| &text[w.0 as usize..w.1 as usize];
    // head and body of each loop, in the order in which they begin
    let mut ranges: Vec<(usize, usize)> = vec![];
    for w in f.words.iter().filter(|w| w.0 as usize > body && matches!(word(w), "for" | "while")) {
        ranges.push((w.0 as usize, statement_end(b, closing(b, w.1 as usize) + 1)));
    }
    let mut inner: Vec<Work> = vec![Work::default(); ranges.len()];
    let mut open: Vec<usize> = vec![];
    let mut next = 0;
    for w in f.words.iter().filter(|w| w.0 as usize > body) {
        let (from, to) = (w.0 as usize, w.1 as usize);
        open.retain(|r| from < ranges[*r].1);
        if ranges.get(next).is_some_and(|r| r.0 == from) {
            open.push(next);
            next += 1;
        }
        let (name, mut into) = (word(w), vec![&mut f.all]);
        into.extend(open.last().map(|r| &mut inner[*r]));
        match b[to..].iter().find(|c| !c.is_ascii_whitespace()) {
            Some(b'(') => match index.get(name) {
                Some(c) => {
                    into.into_iter().for_each(|x| x.calls.push(*c));
                    if !open.is_empty() {
                        f.often.push(*c);
                    }
                }
                None => {
                    let kind = call(name, text, to);
                    let needs = SPECIAL.iter().find(|s| s.0 == name).map_or(0, |s| s.1);
                    let block = name.strip_prefix("cyb_").is_some_and(|n| BLOCKS.iter().any(|b| n.starts_with(b)));
                    into.into_iter().for_each(|x| {
                        x.count(kind, name);
                        x.needs |= needs;
                        x.mixes += usize::from(block);
                    });
                }
            },
            Some(b'[') if !matches!(name, "LOC" | "cy_types" | "cy_ascii") => into.into_iter().for_each(|x| x.elements = true),
            _ => {}
        }
    }
    let mut i = body;
    while i < b.len() {
        if let Some(j) = quoted(b, i) {
            i = j;
            continue;
        }
        if b[i] == b'~' || b[i] == b'<' && b.get(i + 1) == Some(&b'<') {
            f.all.mixes += 1;
            if let Some(r) = (0..ranges.len()).rev().find(|r| ranges[*r].0 < i && i < ranges[*r].1) {
                inner[r].mixes += 1;
            }
            i += 1; // (the second `<`)
        }
        i += 1;
    }
    (f.begins, f.ends) = ranges.iter().copied().unzip();
    f.loops = inner.into_iter().enumerate().map(|(i, w)| (w, ranges.get(i + 1).is_none_or(|n| n.0 >= ranges[i].1))).collect();
    f
}

/// Is it small enough for the C compiler to put it in the place of its calls?
fn is_short(f: &Func) -> bool { f.words.len() <= if f.text.starts_with("static inline ") { SMALL_INLINE } else { SMALL } }
/// ... so that nothing but its instructions is left in the loop that calls it?
fn disappears(f: &Func) -> bool { f.loops.is_empty() && is_short(f) }
/// What is in functions that disappear in the loops that call them; None: it does not disappear.
fn small_ones(funcs: &[Func]) -> Vec<Option<Work>> {
    let mut small: Vec<Option<Work>> = funcs.iter().map(|f| (!f.all.heavy && disappears(f)).then(|| f.all.clone())).collect();
    loop {
        let mut changed = false;
        for i in 0..funcs.len() {
            let Some(mut w) = small[i].clone() else { continue };
            let before = (w.checks, w.better, w.mixes);
            w.mixes = funcs[i].all.mixes;
            let mut gone = false;
            for c in &funcs[i].all.calls {
                match &small[*c] {
                    Some(x) => {
                        w.checks |= x.checks;
                        w.better |= x.better;
                        w.mixes = (w.mixes + x.mixes).min(MIXES);
                    }
                    None => gone = true,
                }
            }
            if gone || before != (w.checks, w.better, w.mixes) {
                changed = true;
                small[i] = (!gone).then_some(w);
            }
        }
        if !changed {
            return small;
        }
    }
}

/// Can the C compiler work on several elements at once?
fn vectors(l: &Work, small: &[Option<Work>]) -> bool {
    l.elements && !l.heavy && !l.checks && l.calls.iter().all(|c| small[*c].as_ref().is_some_and(|c| !c.checks))
}

/// Stands only in loops of masks.rs
const LANES: &str = "BG_MASK_ANY";
/// ... and of filters in blocks.rs
const PACKS: &str = "bg_pack(";
/// The loops of largest.rs
const EXTREME: &str = "bg_extreme";
/// ... and of under.rs
const UNDER: &str = "bg_under";
/// For `cypra check --explain`: which innermost loops of the program can use vectors, and what keeps the others from it.
/// One loop of the source may have several forms in the C code, with and without tests: the best one counts.
fn explain(funcs: &[Func], small: &[Option<Work>], marks: &Marks) -> Vec<(Span, String)> {
    let mut found: BTreeMap<(u32, u32, u32), (Span, Option<String>)> = BTreeMap::new();
    let better = |l: &Work| l.better || l.calls.iter().any(|c| small[*c].as_ref().is_some_and(|c| c.better));
    for f in funcs {
        let Some((_, places)) = marks.get(f.name) else { continue };
        for (((l, innermost), from), end) in f.loops.iter().zip(&f.begins).zip(&f.ends) {
            // the comment of the statement in front; those inside of loops that are over by then belong to other statements
            let over = |i: usize| f.ends.iter().zip(&f.begins).any(|(end, begin)| *begin < i && i < *end && end <= from);
            let mut at = *from;
            let number = loop {
                match f.text[..at].rfind("\n//@") {
                    Some(i) if over(i) => at = i,
                    i => break i.and_then(|i| f.text[i + 4..].lines().next()?.parse::<usize>().ok()),
                }
            };
            let Some(place) = number.and_then(|n| places.get(n)).filter(|_| *innermost && l.elements) else { continue };
            let why = if f.text[*from..*end].contains(LANES) {
                Some(LANES.to_string())
            } else if vectors(l, small) {
                None
            } else if let Some(c) = l.calls.iter().find(|c| small[**c].is_none()) {
                let name = funcs[*c].text.lines().next().and_then(|t| t.split_once("// ")).map_or("a function", |x| x.1);
                Some(format!("every round calls {name}"))
            } else if better(l) {
                Some("the C compiler has no vectors for it; but newer processors round and count bits in one instruction, and get a version for that".into())
            } else {
                let name = l.obstacle.clone().or_else(|| l.calls.iter().find_map(|c| small[*c].as_ref()?.obstacle.clone())).unwrap_or_default();
                Some(match name.as_str() {
                    n if n.starts_with("cy_index") || matches!(n, "cy_fail_index" | "bg_sure_index" | "bg_wrong_list") => "every round tests an index".into(),
                    "CY_ADD" | "CY_SUB" | "CY_MUL" | "CY_ADDT" | "CY_SUBT" | "CY_MULT" | "BG_SURE" | "bg_iabs" => "every round tests whether a number got too large".into(),
                    "cy_f2i" | "bg_f2i" => "every round tests whether a float fits into an int".into(),
                    "cy_floordiv" | "cy_mod" | "cy_udiv" | "cy_umod" | "cy_fdiv" | "cy_idiv" | "cy_truediv" | "bg_div_by" | "bg_mod_by" | "bg_udiv_by" | "bg_umod_by" | "bg_mod_pos" | "bg_div_pos" => "every round divides by a variable".into(),
                    "bg_shift" | "cy_shr" | "bg_shl" => "every round tests the count of a shift".into(),
                    n if call(n, "()", 0) == Call::Heavy => "every round calls a function of the library".into(),
                    _ => "every round contains a test that may raise an error".into(),
                })
            };
            let key = (place.file, place.line, place.col);
            match found.get(&key) {
                Some((_, Some(w))) if w == LANES => {}
                Some((_, None)) if why.as_deref() != Some(LANES) => {}
                Some(_) if why.is_some() && why.as_deref() != Some(LANES) => {}
                _ => { found.insert(key, (*place, why)); }
            }
        }
    }
    found.into_values().map(|(place, why)| (place, match why {
        None => "loop: no test is left inside. Several elements are computed at once (16 bytes, or 32 with AVX2), unless a round needs the result of the one before".to_string(),
        Some(why) if why == LANES => "loop: several rounds run side by side, although each may need another number of steps. The program measures whether that is faster".to_string(),
        Some(why) => format!("loop: one element after the other, because {why}"),
    })).collect()
}

/// Does this function, which runs in a loop or has one, work with many single floats? The instructions of newer processors write a result to a
/// third register instead of over one of the numbers, which saves a copy in every other operation: 15 % of all instructions of a ray tracer.
/// Not one with a loop that only calculates: there gcc 13 copies numbers with instructions that wait for the old contents of the register, and a
/// loop in which each round needs the one before lost 15 %.
fn floats(f: &Func) -> bool {
    f.loops.iter().all(|(l, innermost)| !innermost || !l.calls.is_empty()) && f.words.iter().filter(|w| matches!(&f.text[w.0 as usize..w.1 as usize], "f64" | "f32")).count() >= 8
}

/// The functions that gain; `single`: also those that work with single floats
fn gaining(funcs: &[Func], small: &[Option<Work>], single: bool) -> Vec<bool> {
    let gains = |(l, innermost): &(Work, bool)| {
        let mixes = l.mixes + l.calls.iter().filter_map(|c| small[*c].as_ref()).map(|c| c.mixes).sum::<usize>();
        *innermost && vectors(l, small) || l.better || mixes >= MIXES || l.calls.iter().any(|c| small[*c].as_ref().is_some_and(|c| c.better))
    };
    let mut two: Vec<bool> = funcs.iter().map(|f| !f.fixed && f.loops.iter().any(&gains)).collect();
    // called in a loop, or by somebody who is
    let mut hot = vec![false; funcs.len()];
    let mut todo: Vec<usize> = funcs.iter().flat_map(|f| &f.often).copied().collect();
    while let Some(i) = todo.pop() {
        if !std::mem::replace(&mut hot[i], true) {
            todo.extend(&funcs[i].all.calls);
        }
    }
    (0..funcs.len()).filter(|i| single && !funcs[*i].fixed && (hot[*i] || !funcs[*i].loops.is_empty()) && floats(&funcs[*i])).for_each(|i| two[i] = true);
    // The test which version to call belongs outside of the loops that call small functions again and again
    loop {
        let more: Vec<usize> = (0..funcs.len()).filter(|i| {
            let f = &funcs[*i];
            let short = |c: &usize| two[*c] && is_short(&funcs[*c]);
            !two[*i] && !f.fixed && (f.often.iter().any(short) || hot[*i] && f.words.len() <= GLUE && f.all.calls.iter().any(short))
        }).collect();
        if more.is_empty() {
            return two;
        }
        more.into_iter().for_each(|i| two[i] = true);
    }
}

/// What each function needs for a version with special instructions; 0: it gets none. A small function without loops disappears in those that call it,
/// so they need the same, up to one that is big enough to choose once for all it does.
fn special_needs(funcs: &[Func]) -> Vec<u32> {
    let mut needs: Vec<u32> = funcs.iter().map(|f| if f.fixed { 0 } else { f.all.needs }).collect();
    loop {
        let mut changed = false;
        for (i, f) in funcs.iter().enumerate().filter(|(_, f)| !f.fixed) {
            let all = f.all.calls.iter().filter(|c| disappears(&funcs[**c])).fold(needs[i], |n, c| n | needs[*c]);
            changed |= std::mem::replace(&mut needs[i], all) != all;
        }
        if !changed {
            return needs;
        }
    }
}

/// `static inline ` stays in front: units.rs takes it away from functions that other files call.
fn start(text: &str) -> &'static str { if text.starts_with("static inline ") { "static inline " } else { "static " } }

/// Marks the functions that gain, or writes them twice. `marks`: the places of the statements belong to the two versions then.
pub fn choose(parts: &mut Parts, marks: &mut Marks, mode: Wide, remarks: &mut Vec<(Span, String)>) {
    let code = std::mem::take(&mut parts.funcs);
    let texts: Vec<&str> = declarations(&code).into_iter().filter(|t| t.ends_with('}') && !t.contains("\n#")).collect();
    let index: HashMap<&str, usize> = texts.iter().enumerate().map(|(i, t)| (declared(t), i)).collect();
    let funcs: Vec<Func> = texts.iter().map(|t| look(t, t.as_ptr() as usize - code.as_ptr() as usize, &index)).collect();
    let small = small_ones(&funcs);
    let two = gaining(&funcs, &small, true);
    let mut vectors = gaining(&funcs, &small, false);
    // these have vectors of their own, whatever the C compiler makes of the loops
    (0..funcs.len()).filter(|i| two[*i] && (funcs[*i].text.contains(LANES) || funcs[*i].text.contains(PACKS))).for_each(|i| vectors[i] = true);
    let mark = |i: usize| if vectors[i] { "CY_V3 " } else { "CY_V3 CY_16 " };
    let needs = special_needs(&funcs);
    if mode == Wide::Explain {
        remarks.extend(explain(&funcs, &small, marks));
    }
    let three: Vec<bool> = funcs.iter().zip(&two).map(|(f, t)| *t && f.text.contains(LANES)).collect();
    if mode == Wide::Here {
        let newest = newest();
        // the declaration has to say it, too
        let has = special_here();
        for text in [&code, &std::mem::take(&mut parts.protos)] {
            let mut out = String::with_capacity(text.len() + 1000);
            let mut from = 0;
            for t in declarations(text).into_iter().filter(|t| t.starts_with("static ")) {
                let Some(i) = index.get(declared(t)).copied().filter(|i| two[*i] || needs[*i] != 0) else { continue };
                let at = t.as_ptr() as usize - text.as_ptr() as usize;
                let narrow = if two[i] && !vectors[i] { "CY_16 " } else { "" };
                // special instructions and AVX-512 do not come together here: the first are rare, and lanes work with AVX2, too
                let lanes = newest && three[i] && needs[i] & has == 0;
                let mark = if lanes { "CY_V4 ".to_string() } else if needs[i] & has != 0 { special_target(needs[i] & has, two[i]) + narrow } else if two[i] { mark(i).to_string() } else { String::new() };
                let mut body = t[start(t).len()..].to_string();
                if two[i] {
                    body = at_level(&body, if lanes { "2" } else { "1" });
                }
                write!(out, "{}{}{mark}{}", &text[from..at], start(t), answered(&body, needs[i], has)).unwrap();
                from = at + t.len();
            }
            out += &text[from..];
            if parts.funcs.is_empty() { parts.funcs = out } else { parts.protos = out }
        }
        return;
    }
    let mut out = String::with_capacity(code.len() * 3 / 2);
    let mut from = 0;
    for (i, f) in funcs.iter().enumerate().filter(|x| two[x.0] || needs[x.0] != 0) {
        out += &code[from..f.at];
        from = f.at + f.text.len();
        let body = f.text.find('{').unwrap();
        let head = f.text[..body].trim_end();
        let name = head.find(f.name).unwrap(); // the first word of this name: a declaration has it once
        let open = name + f.name.len();
        // the versions without special instructions run where one of them is missing: with a single one, that is the answer to the question
        let none = if needs[i].count_ones() == 1 { needs[i] } else { 0 };
        // The direct calls of a version lead to the one of the other function that would be chosen, when that is known here. An address of a function
        // is always that of the one with the test
        let same = |c: usize, to: &str| match to {
            "_x" => (needs[c] != 0 && needs[c] & !needs[i] == 0).then_some(VERSIONS[2]),
            _ if needs[c] & !none != 0 || two[c] && !two[i] => None, // (without a version for level 3 this one does not know the level)
            "_z" if three[c] => Some(VERSIONS[3]),
            "_w" | "_z" if two[c] => Some(VERSIONS[1]),
            _ => (two[c] || needs[c] != 0).then_some(VERSIONS[0]),
        };
        let version = |to: &str, target: &str| -> String {
            let mut o = String::from(start(f.text));
            let mut at = o.len();
            o += target;
            for w in &f.words {
                let (a, b) = (w.0 as usize, w.1 as usize);
                let call = a > body && f.text[b..].starts_with('(');
                let to = if a == name { Some(to) } else { index.get(&f.text[a..b]).filter(|_| call).and_then(|c| same(*c, to)) };
                if let Some(to) = to {
                    o += &f.text[at..b];
                    o += to;
                    at = b;
                }
            }
            o + &f.text[at..]
        };
        let mut versions = vec![(VERSIONS[0], answered(&version(VERSIONS[0], ""), none, 0))];
        if two[i] {
            versions.push((VERSIONS[1], answered(&at_level(&version(VERSIONS[1], mark(i)), "1"), none, 0)));
        }
        if three[i] {
            versions.push((VERSIONS[3], answered(&at_level(&version(VERSIONS[3], "CY_V4 "), "2"), none, 0)));
        }
        if needs[i] != 0 {
            versions.push((VERSIONS[2], answered(&version(VERSIONS[2], &special_target(needs[i], false)), needs[i], needs[i])));
        }
        for (_, v) in &versions {
            writeln!(parts.protos, "{};", v[..v.find('{').unwrap()].trim_end()).unwrap();
        }
        let names: Vec<&str> = arguments(f.text, open).into_iter().filter(|a| *a != "void" && !a.is_empty()).map(|a| a.rsplit([' ', '*']).next().unwrap()).collect();
        let args = names.join(", ");
        let sig = head[start(head).len()..].replace("__attribute__((noinline)) ", "").replace("BG_TRIES ", "");
        for (_, v) in &versions {
            writeln!(out, "{v}").unwrap();
        }
        // the best one comes first; the rest of the line is what follows "return"
        let (n, plain) = (f.name, format!("{0}{1}({args})", f.name, VERSIONS[0]));
        let plain = if two[i] { format!("cy_cpu >= 3 ? {n}{}({args}) : {plain}", VERSIONS[1]) } else { plain };
        let plain = if three[i] { format!("cy_cpu >= 4 ? {n}{}({args}) : {plain}", VERSIONS[3]) } else { plain };
        let all = if needs[i] != 0 { format!("(cy_special & {0}) == {0} ? {n}{1}({args}) : {plain}", needs[i], VERSIONS[2]) } else { plain };
        writeln!(out, "static inline {sig} {{ return {all}; }}").unwrap();
        if let Some(m) = marks.remove(f.name) {
            versions.iter().for_each(|(v, _)| { marks.insert(format!("{}{v}", f.name), m.clone()); });
        }
    }
    out += &code[from..];
    parts.funcs = out;
}
/// Writes the answer in the place of the questions for the special instructions in `asked`
fn answered(text: &str, asked: u32, has: u32) -> String {
    let mut o = text.to_string();
    for (word, bit, _) in SPECIAL.iter().filter(|s| s.1 & asked != 0) {
        o = o.replace(&format!("{word}()"), if bit & has != 0 { "1" } else { "0" });
    }
    o
}

pub const FORCED: &str = "__attribute__((always_inline)) ";
/// @inline is a promise: such functions are part of the ones that call them, whatever else is in the program. For the C compiler `inline` is only a hint,
/// which it forgets in a big function or a big file: a round of SHA-512 took 1199 cycles for a block instead of 535, because of other functions next to it.
/// What it could not do, or what would make the program large, stays a hint: loops, `try`, functions that call themselves, versions for newer
/// processors (they may only go into functions for the same ones; they are short), and functions that grow beyond INLINE_ALL with all that they call.
pub fn keep_promises(parts: &mut Parts) {
    const INLINE_ALL: usize = 2500;
    let code = std::mem::take(&mut parts.funcs);
    let texts: Vec<&str> = declarations(&code).into_iter().filter(|t| t.starts_with("static inline ") && t.ends_with('}') && !t.contains("\n#")).collect();
    let index: HashMap<&str, usize> = texts.iter().enumerate().map(|(i, t)| (declared(t), i)).collect();
    let mut calls: Vec<Vec<usize>> = vec![];
    // the size of each one alone, and then with everything that is forced into it; None: it stays a hint
    let mut size: Vec<Option<usize>> = vec![];
    for t in &texts {
        let (w, b) = (words(t), t.find('{').unwrap_or(0));
        let name = |w: &(u32, u32)| &t[w.0 as usize..w.1 as usize];
        let no = t.starts_with("static inline CY_V3") || t.starts_with("static inline __attribute__") || w.iter().any(|w| matches!(name(w), "for" | "while" | "goto" | "CY_TRY" | "setjmp" | "__builtin_setjmp"));
        calls.push(w.iter().filter(|w| w.0 as usize > b).filter_map(|w| index.get(name(w)).copied()).collect());
        size.push((!no && w.len() <= SMALL_INLINE).then_some(w.len()));
    }
    let own = size.clone();
    // after as many rounds as there are functions in the longest chain nothing changes any more, unless one calls itself: that one grows beyond the limit
    loop {
        let mut changed = false;
        for i in 0..texts.len() {
            let Some(old) = size[i] else { continue };
            let all = own[i].unwrap() + calls[i].iter().filter_map(|c| size[*c]).sum::<usize>();
            let new = (all <= INLINE_ALL && !calls[i].contains(&i)).then_some(all);
            changed |= new != Some(old);
            size[i] = new;
        }
        if !changed {
            break;
        }
    }
    let mut out = String::with_capacity(code.len() + 100 * texts.len());
    let mut from = 0;
    for (t, _) in texts.iter().zip(&size).filter(|x| x.1.is_some()) {
        let at = t.as_ptr() as usize - code.as_ptr() as usize + "static inline ".len();
        out += &code[from..at];
        out += FORCED;
        from = at;
    }
    out += &code[from..];
    parts.funcs = out;
}
