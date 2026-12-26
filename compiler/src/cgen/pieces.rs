//! Texts that are put together in a list: `out = []`, `out.append(x)` here and in the functions that get the list, `"".join(out)` at the end.
//! When the program does nothing else with a list, and joins it with the same fixed text everywhere, nobody ever sees its elements: then the
//! list holds the bytes of the result, and every piece is written behind the last one when it is appended. No object is made for a piece, and
//! nothing has to be collected or copied together later.
//!
//! The lists are followed through local variables, module variables, parameters and results. Any other use of one of these (a field, an index,
//! len(), a test, a loop over it, an argument of a function value or of a method that is chosen at run time, ...) keeps all lists that it may
//! hold as they are: everything that is not known here counts as such a use. The program is rewritten before the other analyses look at it:
//! * `[]` becomes `str.pieces(variable or -1)`; `out.append(x)` becomes `list.put(out, x, between)`; `between.join(out)` becomes
//!   `str.joined(out, bytes of between)`. Every piece is followed by the text between two pieces; the last one is cut off.
//! * A list that only one variable of one function knows is a CySB on the stack. Not in a function with `try` (half of an f-string would be in the
//!   buffer when the other half raises) and not in one that may call itself (the buffer is large). Next to it a variable may count the pieces, for
//!   `if out:` and `len(out)`; other lists that somebody counts stay lists.
use super::exprs::te;
use super::*;
use crate::check::constants::each_block;

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Holder {
    Local(InstId, LocalId),
    Global(u32),
    Ret(InstId),
}

#[derive(Clone, Default)]
struct Facts {
    /// Used in another way
    other: bool,
    /// How many places make such a list, and how many variables, parameters and results hold it
    made: u32,
    holders: u32,
    /// Some code asks how many pieces there are
    counted: bool,
    /// What the lists are joined with
    between: Option<String>,
}

/// Holders that may stand for the same list have the same facts.
#[derive(Default)]
struct Lists {
    of: HashMap<Holder, usize>,
    up: Vec<usize>,
    facts: Vec<Facts>,
}
impl Lists {
    fn at(&mut self, h: Holder) -> usize {
        let new = self.up.len();
        let mut k = *self.of.entry(h).or_insert(new);
        if k == new {
            self.up.push(new);
            self.facts.push(Facts { holders: 1, ..Facts::default() });
        }
        while self.up[k] != k {
            k = self.up[k];
        }
        k
    }
    fn facts(&mut self, h: Holder) -> &mut Facts {
        let k = self.at(h);
        &mut self.facts[k]
    }
    fn unite(&mut self, a: Holder, b: Holder) {
        let (a, b) = (self.at(a), self.at(b));
        if a == b {
            return;
        }
        let from = std::mem::take(&mut self.facts[b]);
        self.up[b] = a;
        let to = &mut self.facts[a];
        to.other |= from.other || matches!((&to.between, &from.between), (Some(x), Some(y)) if x != y);
        to.counted |= from.counted;
        to.made += from.made;
        to.holders += from.holders;
        to.between = to.between.take().or(from.between);
    }
}

/// The places that change when the list becomes a text
enum Place {
    Make,
    Put,
    Join,
    Look,
}

struct Scan<'a, 'b> {
    g: &'a Gen<'b>,
    inst: InstId,
    lists: Lists,
    places: Vec<(*const TE, Place, Holder)>,
    /// Functions that something else than an ordinary call may call
    called_otherwise: HashSet<InstId>,
}

impl Scan<'_, '_> {
    fn texts(&self, t: Ty) -> bool {
        matches!(self.g.k(t), TyK::List(x) if self.g.c.t.sh(x) == STR)
    }
    fn plain(&self, i: InstId, l: LocalId) -> bool {
        self.g.c.insts[i as usize].body.locals[l as usize].store == Store::Plain
    }

    fn block(&mut self, b: &[TS]) {
        for s in b {
            match &s.k {
                SX::Set(p, v) if self.texts(p.ty) => match p.k {
                    TX::Local(l) => self.gets(Holder::Local(self.inst, l), v),
                    TX::Global { id, .. } => self.gets(Holder::Global(id), v),
                    _ => {
                        self.ex(p);
                        self.ex(v);
                    }
                },
                SX::Return(Some(v)) if self.texts(v.ty) => self.gets(Holder::Ret(self.inst), v),
                SX::ParFor { body, .. } => {
                    // several rounds at the same time: the order of the pieces must be that of the program
                    let hold = std::cell::RefCell::new(vec![]);
                    stmts::deep(body, &mut |e| if self.texts(e.ty) { hold.borrow_mut().push(e as *const TE) }, &mut |_| {});
                    for e in hold.into_inner() {
                        self.other_use(unsafe { &*e });
                    }
                    self.inside(s);
                }
                SX::For(srcs, ..) => {
                    for v in srcs.iter().flat_map(|s| &s.vars).filter(|v| **v != u32::MAX) {
                        self.lists.facts(Holder::Local(self.inst, *v)).other = true;
                    }
                    self.inside(s);
                }
                SX::Try { handlers, .. } => {
                    for v in handlers.iter().filter_map(|h| h.var) {
                        self.lists.facts(Holder::Local(self.inst, v)).other = true;
                    }
                    self.inside(s);
                }
                _ => self.inside(s),
            }
        }
    }
    fn inside(&mut self, s: &TS) {
        let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
        stmts::walk(s, &mut |e| es.push(e), &mut |b| bs.push(b));
        // SAFETY: both point into `s`, which nobody changes here
        es.into_iter().for_each(|e| self.ex(unsafe { &*e }));
        bs.into_iter().for_each(|b| self.block(unsafe { &*b }));
    }

    /// The variable or result that `e` stands for
    fn holder(&self, e: &TE) -> Option<Holder> {
        match &e.k {
            TX::Local(l) => Some(Holder::Local(self.inst, *l)),
            TX::Global { id, checked: false } => Some(Holder::Global(*id)),
            TX::Call(i, _) => Some(Holder::Ret(self.g.canon_of(*i))),
            _ => None,
        }
    }
    fn other_use(&mut self, e: &TE) {
        let h = match &e.k {
            TX::Global { id, .. } => Some(Holder::Global(*id)),
            _ => self.holder(e),
        };
        if let Some(h) = h {
            self.lists.facts(h).other = true;
        }
    }

    /// The value `v` goes to a holder.
    fn gets(&mut self, h: Holder, v: &TE) {
        match &v.k {
            TX::List(x) if x.is_empty() => {
                self.lists.facts(h).made += 1;
                self.places.push((v, Place::Make, h));
            }
            TX::Block(b, r) => {
                self.block(b);
                self.gets(h, r);
            }
            _ => match self.holder(v) {
                Some(from) => {
                    self.call(v);
                    self.lists.unite(h, from);
                }
                None => {
                    self.lists.facts(h).other = true;
                    self.ex(v);
                }
            },
        }
    }
    fn call(&mut self, e: &TE) {
        let TX::Call(i, args) = &e.k else { return };
        let i = self.g.canon_of(*i);
        let g = self.g;
        let body = &g.c.insts[i as usize].body;
        for (k, a) in args.iter().enumerate() {
            // the last arguments belong to the declared parameters
            let p = (k + body.params.len()).checked_sub(args.len()).map(|k| body.params[k]);
            match p {
                Some(p) if self.texts(a.ty) && self.texts(body.locals[p as usize].ty) => self.gets(Holder::Local(i, p), a),
                _ => self.ex(a),
            }
        }
    }

    fn look(&mut self, e: &TE, list: &TE) {
        let h = self.holder(list).expect("a variable");
        self.lists.facts(h).counted = true;
        self.places.push((e, Place::Look, h));
    }

    /// An expression whose value may be used in any way
    fn ex(&mut self, e: &TE) {
        match &e.k {
            TX::Op("list.append", v) if self.texts(v[0].ty) => match self.holder(&v[0]) {
                Some(h) => {
                    self.call(&v[0]);
                    self.places.push((e, Place::Put, h));
                    self.ex(&v[1]);
                }
                None => v.iter().for_each(|x| self.ex(x)),
            },
            TX::Op("str.join", v) => match (&v[0].k, self.holder(&v[1]), self.texts(v[1].ty)) {
                (TX::Str(s), Some(h), true) => {
                    self.call(&v[1]);
                    self.places.push((e, Place::Join, h));
                    let f = self.lists.facts(h);
                    f.other |= f.between.as_ref().is_some_and(|x| x != s);
                    f.between = Some(s.clone());
                }
                _ => v.iter().for_each(|x| self.ex(x)),
            },
            // a note of how long the list became (makers.rs); for lists of texts it does nothing
            TX::Op("list.made", v) if self.texts(v[0].ty) && matches!(v[0].k, TX::Local(_)) => {}
            TX::Truthy(x) if self.texts(x.ty) && matches!(x.k, TX::Local(_)) => self.look(e, x),
            TX::Op("len", v) if self.texts(v[0].ty) && matches!(v[0].k, TX::Local(_)) => self.look(e, &v[0]),
            TX::Block(b, r) => {
                self.block(b);
                self.ex(r);
            }
            TX::Walrus(l, v) => {
                self.lists.facts(Holder::Local(self.inst, *l)).other = true;
                self.ex(v);
            }
            TX::WalrusGlobal(g, v) => {
                self.lists.facts(Holder::Global(*g)).other = true;
                self.ex(v);
            }
            TX::Call(..) => {
                if self.texts(e.ty) {
                    self.other_use(e);
                }
                self.call(e);
            }
            TX::Local(_) | TX::Global { .. } => if self.texts(e.ty) {
                self.other_use(e);
            },
            _ => {
                match &e.k {
                    TX::ItemFn(_, i) | TX::CallItem(i, ..) | TX::New(Some(i), ..) => drop(self.called_otherwise.insert(self.g.canon_of(*i))),
                    // the thread gets the arguments in another way
                    TX::Spawn(c) => if let TX::Call(i, _) = c.k {
                        self.called_otherwise.insert(self.g.canon_of(i));
                    },
                    _ => {}
                }
                let (mut es, mut bs): (Vec<*const TE>, Vec<*const [TS]>) = (vec![], vec![]);
                stmts::walk_expr(e, &mut |x| es.push(x), &mut |b| bs.push(b));
                // SAFETY: both point into `e`, which nobody changes here
                es.into_iter().for_each(|x| self.ex(unsafe { &*x }));
                bs.into_iter().for_each(|b| self.block(unsafe { &*b }));
            }
        }
    }
}

impl Gen<'_> {
    /// Rewrites the program. Returns whether anything changed.
    pub fn text_pieces(&mut self) -> bool {
        if !self.sites.on || self.c.uses_python {
            return false;
        }
        let known = self.known_functions();
        let mut s = Scan { g: self, inst: 0, lists: Lists::default(), places: vec![], called_otherwise: HashSet::new() };
        for i in &known {
            s.inst = *i;
            s.block(&self.c.insts[*i as usize].body.stmts);
        }
        if !s.places.iter().any(|p| matches!(p.1, Place::Join)) {
            return false;
        }
        // whoever else may call a function hands ordinary lists to it, and gets one
        let roots = self.c.inits.iter().copied().chain(self.c.tests.iter().map(|t| t.1)).chain(self.c.dunders.values().copied());
        let virts = self.c.virts.iter().flat_map(|v| v.impls.iter().map(|x| x.1));
        s.called_otherwise.extend(roots.chain(virts).map(|i| self.canon_of(i)));
        let mut others = vec![];
        for (h, _) in s.lists.of.iter() {
            let other = match *h {
                Holder::Local(i, l) => {
                    let x = &self.c.insts[i as usize];
                    !s.plain(i, l) || x.is_gen || x.body.params.contains(&l) && (x.item.is_some() || s.called_otherwise.contains(&i))
                }
                Holder::Ret(i) => self.c.insts[i as usize].is_gen || self.c.insts[i as usize].item.is_some() || s.called_otherwise.contains(&i),
                Holder::Global(_) => self.c.uses_threads,
            };
            if other {
                others.push(*h);
            }
        }
        others.into_iter().for_each(|h| s.lists.facts(h).other = true);
        let (mut lists, places) = (s.lists, s.places);
        let mut to: HashMap<*const TE, (Place, i64, String)> = HashMap::new();
        let mut own = vec![];
        for (e, p, h) in places {
            let f = lists.facts(h).clone();
            let Some(between) = f.between.filter(|_| !f.other && f.made > 0) else { continue };
            let mut variable = -1;
            if let (Holder::Local(i, l), 1) = (h, f.holders) {
                let x = &self.c.insts[i as usize];
                if !x.body.params.contains(&l) && !stmts::has_try(&x.body.stmts) && !self.may_run_again(i) {
                    variable = l as i64;
                    own.push(((i, l), f.counted));
                }
            }
            if f.counted && variable < 0 {
                continue;
            }
            to.insert(e, (p, variable, between));
        }
        if to.is_empty() {
            return false;
        }
        self.pieces.extend(own);
        let int = |v: i64| te(TX::Int(v as i128), INT, Span::default());
        for i in known {
            let mut body = std::mem::take(&mut self.c.insts[i as usize].body);
            each_block(&mut body.stmts, &mut |e| {
                let Some((p, variable, between)) = to.remove(&(e as *const TE)) else { return };
                e.k = match (p, std::mem::replace(&mut e.k, TX::None)) {
                    (Place::Make, _) => TX::Op("str.pieces", vec![int(variable)]),
                    (Place::Put, TX::Op(_, mut v)) => {
                        v.push(te(TX::Str(between), STR, e.sp));
                        TX::Op("list.put", v)
                    }
                    (Place::Join, TX::Op(_, mut v)) => TX::Op("str.joined", vec![v.remove(1), int(between.len() as i64)]),
                    (Place::Look, TX::Truthy(x)) => TX::Op("str.pieces_any", vec![*x]),
                    (Place::Look, TX::Op(_, v)) => TX::Op("str.pieces_len", v),
                    (_, k) => k,
                };
            });
            self.c.insts[i as usize].body = body;
        }
        debug_assert!(to.is_empty());
        true
    }

    /// The buffer on the stack for the list `e`
    fn piece_buffer(&self, e: &TE) -> Option<String> {
        match e.k {
            TX::Local(l) if self.pieces.contains_key(&(self.f.inst, l)) => Some(format!("&pb{l}")),
            _ => None,
        }
    }
    /// The variable that counts the pieces of variable `l`, if there is one
    fn piece_count(&self, l: LocalId) -> Option<String> {
        self.pieces.get(&(self.f.inst, l)).filter(|counted| **counted).map(|_| format!("pn{l}"))
    }
    pub fn declare_pieces(&self, o: &mut String, l: LocalId) {
        if self.pieces.contains_key(&(self.f.inst, l)) {
            writeln!(o, "  CySB pb{l}; cy_sb_init(&pb{l});{}", self.piece_count(l).map(|n| format!(" i64 {n} = 0;")).unwrap_or_default()).unwrap();
        }
    }
    /// The operations in C
    pub fn pieces_op(&mut self, n: &str, v: &[TE]) -> Option<String> {
        Some(match n {
            "str.pieces" => match exprs::const_val(&v[0]) {
                Some(l) if l >= 0 => format!("({{ cy_sb_init(&pb{l}); {}(CyListStr*)0; }})", self.piece_count(l as LocalId).map(|n| format!("{n} = 0; ")).unwrap_or_default()),
                _ => "CyListStr_new(0)".to_string(),
            },
            "str.pieces_any" | "str.pieces_len" => {
                let TX::Local(l) = v[0].k else { unreachable!("a variable") };
                let count = self.piece_count(l).expect("its pieces are counted");
                if n == "str.pieces_len" { count } else { format!("({count} != 0)") }
            }
            "str.joined" => {
                let m = self.ex(&v[1]);
                match self.piece_buffer(&v[0]) {
                    Some(b) => format!("cy_sb_text({b}, {m})"),
                    None => format!("cy_pieces_text({}, {m})", self.ex(&v[0])),
                }
            }
            "list.put" => {
                let between = !matches!(&v[2].k, TX::Str(s) if s.is_empty());
                let mut o = String::from("({ ");
                if let Some(b) = self.piece_buffer(&v[0]) {
                    let mut again = false; // out.append("<" + "".join(out)): the parts of the new piece need the text as it is
                    stmts::each_expr(&v[1], &mut |x| again |= matches!((&x.k, &v[0].k), (TX::Local(a), TX::Local(b)) if a == b));
                    if again || !self.is_built(&v[1]) && !matches!(v[1].k, TX::Str(_) | TX::Slice(..)) {
                        let (x, t) = (self.ex(&v[1]), self.tmp());
                        write!(o, "const CyS {t} = {x}; cy_sb_add({b}, {t}); ").unwrap();
                    } else {
                        self.piece(&mut o, &b, &v[1]);
                    }
                    if between {
                        self.piece(&mut o, &b, &v[2]);
                    }
                    if let TX::Local(l) = v[0].k {
                        o += &self.piece_count(l).map(|n| format!("{n}++; ")).unwrap_or_default();
                    }
                    return Some(o + "})");
                }
                let (l, a) = (self.ex(&v[0]), self.tmp());
                write!(o, "CyListStr* const {a} = {l}; ").unwrap();
                if self.is_built(&v[1]) {
                    let s = self.tmp();
                    write!(o, "CySB {s}; cy_sb_init(&{s}); ").unwrap();
                    self.piece(&mut o, &format!("&{s}"), &v[1]);
                    if between {
                        self.piece(&mut o, &format!("&{s}"), &v[2]);
                    }
                    write!(o, "cy_pieces_add({a}, {s}.p, {s}.len); ").unwrap();
                } else {
                    match self.text_slice(&v[1], |x| format!("bg_pieces_slice({a}, {x})")) {
                        Some(x) => write!(o, "{x}; ").unwrap(),
                        None => {
                            let (x, t) = (self.ex(&v[1]), self.tmp());
                            write!(o, "const CyS {t} = {x}; cy_pieces_put({a}, {t}); ").unwrap();
                        }
                    }
                    if between {
                        let x = self.ex(&v[2]);
                        write!(o, "cy_pieces_put({a}, {x}); ").unwrap();
                    }
                }
                o + "})"
            }
            _ => return None,
        })
    }
}
