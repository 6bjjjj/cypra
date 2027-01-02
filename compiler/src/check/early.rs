//! Questions about a type that is not known yet. `isinstance(x, int)`, and `hasattr(x, "name")` as well, is decided while compiling, but the x of `for x in xs` may have no type at that
//! moment: `xs = []` gets its first element further down. The answer is "no" then, and it is written down. When the type turns out to be one with
//! another answer, the program is checked again, and this time the variable has its type from the beginning (Spot::Open).
use super::widen::Spot;
use super::*;
use crate::types::OpenKey;
use std::hash::{Hash, Hasher};

#[derive(Clone, Debug)]
pub enum Question {
    /// Is it this type? In the code of a program, and not of the library, a bool is an int.
    Is(Ty, bool),
    /// Is it a list, dict, set or tuple?
    Container(String),
    /// Is it an object of this generic class?
    Class,
    /// Does it have an attribute of this name?
    Attribute(String),
    /// Is it the same type as this one?
    Same(Ty),
    /// Is there any value of it, and not only None?
    Filled,
}

#[derive(Clone, Debug)]
pub struct Asked {
    ty: Ty,
    open: Vec<u32>,
    what: Question,
    sp: Span,
}

fn hash(x: impl Hash) -> u64 {
    let mut h = std::collections::hash_map::DefaultHasher::new();
    x.hash(&mut h);
    h.finish()
}

impl Checker {
    /// The place where instance `id` is made: its function, its types, and the call with the place of that.
    pub fn home(&self, id: InstId) -> u64 {
        let x = &self.insts[id as usize];
        hash((self.t.places[self.t.place as usize], x.from.map(|f| (f.0.line, f.0.col)), x.module, x.def.span.line, x.def.span.col, &x.name, &x.seen_as))
    }
    /// The body of an instance, or a module, is checked from its beginning.
    pub fn enter_place(&mut self, home: u64) {
        self.t.places.push(home);
        self.t.place = self.t.places.len() as u32 - 1;
    }

    /// A question about `ty` has the answer "no": writes it down if the type is not known completely.
    pub fn ask(&mut self, ty: Ty, what: Question, sp: Span) {
        let mut open = vec![];
        self.t.open_vars(ty, &mut open);
        open.retain(|v| !self.t.vars[*v as usize].int_lit);
        if open.is_empty() {
            return;
        }
        let a = Asked { ty, open, what, sp };
        match self.checking.last() {
            Some(i) => self.insts[*i as usize].asked.push(a),
            None => self.asked.push(a),
        }
    }

    /// Two types about which nothing is known, the x of `for x in xs` and that of `for x in ys` further down: they are two variables, unless the types turn out to be the same.
    pub fn ask_same(&mut self, a: Ty, b: Ty, sp: Span) -> bool {
        let (a, b) = (self.t.sh(a), self.t.sh(b));
        if a == b || !self.t.is_var(a) || !self.t.is_var(b) || self.t.is_int_lit(a) || self.t.is_int_lit(b) {
            return false;
        }
        self.ask(a, Question::Same(b), sp);
        self.ask(b, Question::Same(a), sp);
        true
    }

    /// The same for an attribute, which a list has whatever its elements are.
    pub fn ask_attribute(&mut self, ty: Ty, name: &str, sp: Span) {
        let core = match *self.t.k(ty) { TyK::Opt(u) => u, _ => ty };
        if self.t.is_var(core) {
            self.ask(ty, Question::Attribute(name.to_string()), sp);
        }
    }

    /// Did the program say what this variable is? Otherwise there is no value of its type.
    fn told(&self, v: u32) -> bool {
        let mut at = v;
        loop {
            let x = &self.t.vars[at as usize];
            match x.bound {
                Some(t) if !x.guess => match self.t.top(t) {
                    TyK::Var(next) => at = *next,
                    _ => return true,
                },
                _ => return false,
            }
        }
    }

    /// The question had the answer "no". Would it have another one now?
    fn other_answer(&self, t: Ty, what: &Question) -> bool {
        if self.is_py(t) || self.is_json(t) {
            return true;
        }
        match (what, self.t.k(t)) {
            (Question::Same(o), _) => self.t.show(t) == self.t.show(*o),
            (_, TyK::Opt(u)) => self.other_answer(*u, what),
            (Question::Container(n), k) => {
                matches!((n.as_str(), k), ("list", TyK::List(_)) | ("dict", TyK::Dict(..)) | ("set", TyK::Set(_)) | ("tuple", TyK::Tuple(_))) || n == "tuple" && (self.is_vartuple(t).is_some() || self.is_named(t))
            }
            (Question::Is(b, in_program), _) => {
                let same = |a: Ty, b: Ty| self.t.show(a) == self.t.show(b);
                same(t, *b) || *in_program && self.t.sh(t) == BOOL && self.t.sh(*b) == INT || self.adt(t).is_some() && self.adt(*b).is_some()
            }
            (Question::Class, _) => self.adt(t).is_some(),
            (Question::Filled, _) => self.t.sh(t) != PTR,
            (Question::Attribute(n), TyK::Item(_) | TyK::Fn(..)) => n.starts_with("__"),
            // (what a type has is a longer question: the next check answers it)
            (Question::Attribute(_), _) => true,
        }
    }

    pub fn open_key(&self, v: u32) -> OpenKey {
        let x = &self.t.vars[v as usize];
        let before = self.t.vars[..v as usize].iter().filter(|y| y.place == x.place && y.span.line == x.span.line && y.span.col == x.span.col && !y.int_lit).count();
        (self.t.places[x.place as usize], x.span.line, x.span.col, before as u32)
    }

    /// At the end of a check: the answers that were given too early.
    pub fn asked_too_early(&mut self) -> Res<()> {
        let mut wrong = Ok(());
        for i in 0..=self.insts.len() {
            let asked = std::mem::take(if i < self.insts.len() { &mut self.insts[i].asked } else { &mut self.asked });
            for a in asked {
                let told: Vec<u32> = a.open.iter().copied().filter(|v| self.told(*v)).collect();
                if told.len() < a.open.len() && i < self.insts.len() {
                    self.insts[i].blind = true;
                }
                let t = self.t.resolve(a.ty);
                if told.is_empty() || !self.other_answer(t, &a.what) {
                    continue;
                }
                let mut again = false;
                for v in told {
                    let (spot, var) = (Spot::Open(self.open_key(v)), self.t.mk(TyK::Var(v)));
                    if self.trial.contains(&spot) {
                        again = true; // a stored value has told it
                        continue;
                    }
                    let known = self.t.resolve(var);
                    let other = self.news.get(&spot).cloned().map(|k| self.unkeep(&k)).is_some_and(|k| self.t.resolve(k) != known);
                    if !other && self.note_type(spot.clone(), known)? {
                        again = true;
                        if self.t.vars[v as usize].soft {
                            self.loose.insert(spot);
                        }
                    }
                }
                if again && std::env::var_os("CYPRA_TIMES").is_some() {
                    eprintln!("             asked too early: {}:{}:{} about {}, {:?}", crate::diag::source_path(a.sp.file), a.sp.line, a.sp.col, self.t.show(t), a.what);
                }
                if !again && wrong.is_ok() {
                    wrong = Err(Error::new(a.sp, format!("this question about a value of type {} is asked before its type is known", self.t.show(t)))
                        .hint("say what the variable holds where it is made: xs: list[int] = []"));
                }
            }
        }
        wrong
    }

    /// Gives the type variables what an earlier check found out.
    pub fn give_types(&mut self) {
        let mut found: Vec<_> = self.hints.iter().filter_map(|(s, k)| if let Spot::Open(key) = s { Some((*key, k.clone())) } else { None }).collect();
        found.sort_by_key(|x| x.0); // the order of a hash table would give the types other numbers each time, and the C code, too
        self.t.banned = self.banned.iter().filter_map(|s| if let Spot::Open(key) = s { Some(*key) } else { None }).collect();
        self.t.loose = self.loose.iter().filter_map(|s| if let Spot::Open(key) = s { Some(*key) } else { None }).collect();
        for (key, k) in found {
            let t = self.unkeep(&k);
            self.t.given.insert(key, t);
        }
    }
}
