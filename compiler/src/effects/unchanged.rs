//! A web server keeps what the handlers have done to their data with the client for whom they did it (std/http.cyp). Is there anything to keep? When no
//! handler can change that data, the server need not look through it after every request. It asks with `cys_handlers_only_read`, and the answer is worked out
//! here and written in its place. The proof is strict: whatever is not known to only read counts as a change.
//!
//! The other question, `cys_handlers_lose`, is for the one who wrote the program. Every connection has its own copy of what the handlers captured, so that what a
//! handler puts into a list from outside of it is seen by nobody else, and gone when the connection ends. The answer is a text that names the first such place, or
//! an empty one; the server shows it when it starts. It is found in the way in which data races are found.
use super::*;

const QUESTION: &str = "cys_handlers_only_read";
const LOST: &str = "cys_handlers_lose";

/// Operations of the runtime that change none of their operands and store no reference to one. In a proof, every other one counts as changing all of them.
pub(super) fn reads(n: &str) -> bool {
    n.starts_with("str.") || n.starts_with("in.") || n.starts_with("int.") || n.starts_with("float.") || n.starts_with("chan.") || n.starts_with("bytes.decode") || matches!(n,
        "abs" | "bin" | "chr" | "clone" | "dict.copy" | "dict.get" | "dict.get_or" | "dict.items" | "dict.keys" | "dict.merge" | "dict.value" | "dict.values" | "eprint" | "field.has" | "flush" | "hash"
            | "hex" | "id" | "input" | "item.size" | "len" | "list.copy" | "list.count" | "list.index" | "local.checked" | "max2" | "min2" | "never" | "nullptr" | "oct" | "open" | "ord"
            | "powmod" | "prefetch" | "print" | "raise" | "repeat" | "repr" | "round" | "round.n" | "same.object" | "same.type" | "set.copy" | "set.difference" | "set.intersection"
            | "set.isdisjoint" | "set.issubset" | "set.issuperset" | "set.symmetric_difference" | "set.union" | "str" | "task.done" | "task.join" | "typename" | "unpack.check" | "unset" | "zero")
}

/// The types of function values that values of these types may lead to
fn function_types(f: &mut Fx, roots: &[Ty]) -> Vec<Ty> {
    let (mut seen, mut todo, mut out) = (BTreeSet::new(), roots.to_vec(), vec![]);
    while let Some(x) = todo.pop() {
        let x = f.c.t.sh(x);
        if !seen.insert(x) {
            continue;
        }
        match f.c.t.k(x).clone() {
            TyK::Fn(..) => out.push(x),
            TyK::Item(i) => todo.extend(f.c.items[i as usize].captures.iter().map(|c| c.ty)),
            TyK::Adt(..) => {
                // an object of a class may be one of a class that derives from it
                let mut classes = vec![x];
                for k in 0..f.c.class_insts.len() {
                    let other = f.c.class_insts[k].ty;
                    if other != x && f.c.is_sub(other, x).unwrap_or(false) {
                        classes.push(other);
                    }
                }
                for y in classes {
                    let Ok(ci) = f.c.class_inst(y) else { continue };
                    todo.extend(f.c.class_insts[ci].fields.iter().map(|x| x.ty));
                    todo.extend(f.c.class_insts[ci].variants.iter().flat_map(|v| v.1.iter().map(|x| x.1)));
                }
                todo.extend(f.c.t.children(x));
            }
            _ => todo.extend(f.c.t.children(x)),
        }
    }
    out
}

/// Methods of the program that the library itself runs for a request, on objects that may be old: those that show an object (the message of an exception),
/// and all of a class that derives from an answer or from its headers. `bases`: the types of the answer and of the headers.
fn called_by_the_library(f: &mut Fx, bases: &[Ty]) -> Vec<InstId> {
    let mut out = vec![];
    for i in 0..f.c.insts.len() {
        let Some(own) = f.c.insts[i].self_ty else { continue };
        let own = f.c.t.sh(own);
        let Some((d, _)) = f.c.adt(own) else { continue };
        if f.c.modules[f.c.classes[d as usize].module].is_std {
            continue;
        }
        let name = f.c.insts[i].def.name.clone();
        let shows = matches!(name.as_str(), "__str__" | "__repr__" | "__format__" | "message");
        if shows || name != "__init__" && bases.iter().any(|b| f.c.is_sub(own, *b).unwrap_or(true)) {
            out.push(i as InstId);
        }
    }
    out
}

/// Can one of the function values of these types, or one of `others`, or one that runs because of them, change something that was there before the call?
/// Which one, and where. `others` are methods that the library calls: their object may be old as well.
fn changer(f: &mut Fx, types: &[Ty], others: &[InstId], values: &HashMap<Ty, Vec<InstId>>) -> Option<(InstId, Option<Span>)> {
    let is_value: HashSet<InstId> = values.values().flatten().copied().collect();
    let mut todo: Vec<InstId> = types.iter().filter_map(|t| values.get(t)).flatten().copied().chain(others.iter().copied()).collect();
    let mut seen: HashSet<InstId> = HashSet::new();
    while let Some(i) = todo.pop() {
        if !seen.insert(i) {
            continue;
        }
        todo.extend(f.callees(i));
        // What a function does that is called by name counts for whoever calls it; a function value, or what the library calls, answers for itself.
        if !is_value.contains(&i) && !others.contains(&i) {
            continue;
        }
        let s = f.summary(i);
        // a method that is used as a value, or that the library calls: its object was there before
        let bound = f.c.insts[i as usize].item.is_none() && f.c.insts[i as usize].self_ty.is_some();
        let old = SHARED | ENV | if bound { own_bit(0) | reach_bit(0) } else { 0 };
        if (s.all() | s.keeps) & old != 0 || s.python.is_some() {
            return Some((i, s.site.or(s.python)));
        }
    }
    None
}

/// The places where the program asks the question `name` of the library
fn asked(f: &Fx, name: &str) -> HashSet<u32> {
    (0..f.c.externs.len() as u32)
        .filter(|x| {
            let def = &f.c.externs[*x as usize].def;
            def.name == name && f.c.modules.iter().any(|m| m.is_std && m.file == def.span.file)
        })
        .collect()
}

fn write_answer(f: &mut Fx, questions: &HashSet<u32>, text: TX) {
    for i in 0..f.c.insts.len() {
        crate::check::constants::each_block(&mut f.c.insts[i].body.stmts, &mut |e| {
            if let TX::CallExtern(x, _) = &e.k {
                if questions.contains(x) {
                    e.k = text.clone();
                }
            }
        });
    }
}

/// What the server says about the first handler, in the order of the program, that changes captured data: "" when none does.
fn what_is_lost(f: &mut Fx, questions: &HashSet<u32>, values: &HashMap<Ty, Vec<InstId>>) -> String {
    let roots: Vec<Ty> = questions.iter().flat_map(|x| f.c.externs[*x as usize].params.clone()).collect();
    let mut places: Vec<(Span, String)> = vec![];
    let mut todo: Vec<InstId> = function_types(f, &roots).iter().filter_map(|t| values.get(t)).flatten().copied().collect();
    let mut seen: HashSet<InstId> = HashSet::new();
    while let Some(i) = todo.pop() {
        if !seen.insert(i) {
            continue;
        }
        let s = f.summary(i);
        // a method: its object was there before
        let bound = f.c.insts[i as usize].item.is_none() && f.c.insts[i as usize].self_ty.is_some();
        let old = s.all() & (ENV | if bound { own_bit(0) | reach_bit(0) } else { 0 }) != 0;
        // the library has its own function around that of the program; what a handler itself calls has the data of this one request
        if f.c.modules[f.c.insts[i as usize].module as usize].is_std {
            todo.extend(s.fn_calls.iter().filter_map(|t| values.get(&f.c.t.sh(t.0))).flatten());
            if old {
                todo.extend(f.callees(i));
            }
            continue;
        }
        if !old {
            continue;
        }
        let names: Vec<String> = match f.c.insts[i as usize].item {
            Some(x) => f.c.items[x as usize].captures.iter().filter(|c| c.known.is_none() && (c.cell || matches!(f.c.t.k(f.c.t.sh(c.ty)), TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::Adt(..)))).map(|c| format!("'{}'", c.name)).collect(),
            None => vec![],
        };
        let what = if names.len() == 1 { names[0].clone() } else { "data from outside of it".to_string() };
        places.push((s.site.unwrap_or(f.c.insts[i as usize].def.span), what));
    }
    places.sort_by_key(|x| (x.0.file, x.0.line, x.0.col));
    places.first().map_or(String::new(), |(at, what)| format!("{}:{}: note: this handler of the web server changes {what}. Every connection has its own copy, so the others do not see the change, and it is \
        gone when the connection ends\nhint: keep the data in a file or a database, or in a task that owns it and is asked through a Channel", crate::diag::source_path(at.file), at.line))
}

/// Writes the answer in the place of every question. `values`: the functions that are used as values, by type.
pub(super) fn answer(f: &mut Fx, values: &[(Ty, InstId)]) {
    let (questions, lost) = (asked(f, QUESTION), asked(f, LOST));
    if questions.is_empty() && lost.is_empty() {
        return;
    }
    let mut by_type: HashMap<Ty, Vec<InstId>> = HashMap::new();
    for (t, i) in values {
        by_type.entry(*t).or_default().push(*i);
    }
    if !lost.is_empty() {
        let text = what_is_lost(f, &lost, &by_type);
        write_answer(f, &lost, TX::Str(text));
    }
    if questions.is_empty() {
        return;
    }
    let roots: Vec<Ty> = questions.iter().flat_map(|x| f.c.externs[*x as usize].params.clone()).collect();
    // from here on every summary is made the strict way
    (f.strict, f.values) = (true, Some(by_type.clone()));
    f.sums.clear();
    // the third and the fourth parameter name the classes of an answer and of its headers
    let bases: Vec<Ty> = questions.iter().flat_map(|x| f.c.externs[*x as usize].params.iter().skip(2).copied().collect::<Vec<_>>()).collect();
    let bases: Vec<Ty> = bases.into_iter().map(|t| match f.c.t.k(f.c.t.sh(t)) {
        TyK::Opt(x) => f.c.t.sh(*x),
        _ => f.c.t.sh(t),
    }).collect();
    let types = function_types(f, &roots);
    let others = called_by_the_library(f, &bases);
    let found = changer(f, &types, &others, &by_type);
    if let Some((i, site)) = found {
        let at = site.unwrap_or(f.c.insts[i as usize].def.span);
        f.c.remarks.push((at, "the web server looks through the data of the handlers after every request: what happens here may change it".to_string()));
    }
    write_answer(f, &questions, TX::Bool(found.is_none()));
}
