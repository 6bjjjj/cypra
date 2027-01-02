//! What is the type of the elements of `xs = []`? A value that is stored there tells it: `xs.append(3)`. A use further up, `if x > 0.5` or `best = x` with an x of
//! `for x in xs`, makes the checker guess, because it needs some type to go on. When a stored value is of another type than the guess, the guess was wrong: 3 must not
//! become 3.0. Then the program is checked again and the variable has the type of the value from the beginning (Spot::Open). When that leads to an error, the guess stays.
use super::widen::Spot;
use super::*;

/// What a value meets where it is stored
pub struct Store {
    open: Vec<u32>,
    soft: Vec<(u32, Ty)>,
}

impl Checker {
    /// A value of type `from` is about to be stored where values of type `to` are.
    pub fn before_store(&mut self, from: Ty, to: Ty) -> Store {
        let (mut open, mut soft) = (vec![], vec![]);
        if !self.loosely && self.t.sh(from) != NEVER {
            self.t.guessed(to, from, &mut open, &mut soft);
            soft.iter_mut().for_each(|x| x.1 = self.t.as_ints(x.1));
        }
        Store { open, soft }
    }
    /// It was stored, or did not fit.
    pub fn after_store(&mut self, s: Store, fits: bool) {
        if std::env::var_os("CY_DBG").is_some() && (!s.open.is_empty() || !s.soft.is_empty()) { eprintln!("DBG store open {:?} soft {:?} fits {fits}", s.open, s.soft.iter().map(|x| (x.0, self.t.show(x.1), self.t.vars[x.0 as usize].bound.map(|b| self.t.show(b)))).collect::<Vec<_>>()); }
        if fits {
            for v in s.open {
                self.t.vars[v as usize].soft = false;
            }
        }
        for (v, from) in s.soft {
            let var = self.t.mk(TyK::Var(v));
            let (from, to) = (self.t.as_ints(from), self.t.as_ints(var));
            if from == to {
                self.t.vars[v as usize].soft = false;
            } else if self.t.open_var(from).is_none() && if fits { self.numbers_differ(from, to) } else { self.may_tell(from) && self.may_tell(to) } {
                self.hits.push((v, from));
            }
        }
    }

    /// Are these types the same but for int, bool and float?
    fn numbers_differ(&self, a: Ty, b: Ty) -> bool {
        let (a, b) = (self.t.sh(a), self.t.sh(b));
        if a == b {
            return true;
        }
        match (self.t.k(a), self.t.k(b)) {
            (TyK::Int(IntK::I64) | TyK::Bool, TyK::F64) | (TyK::Bool, TyK::Int(IntK::I64)) => true,
            (TyK::List(_), TyK::List(_)) | (TyK::Dict(..), TyK::Dict(..)) | (TyK::Set(_), TyK::Set(_)) | (TyK::Tuple(_), TyK::Tuple(_)) => {
                let (x, y) = (self.t.children(a), self.t.children(b));
                x.len() == y.len() && x.into_iter().zip(y).all(|(x, y)| self.numbers_differ(x, y))
            }
            _ => false,
        }
    }
    fn may_tell(&self, t: Ty) -> bool {
        !self.is_json(t) && matches!(self.t.k(t), TyK::Int(IntK::I64) | TyK::Bool | TyK::F64 | TyK::Str | TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::Tuple(_) | TyK::Adt(..))
    }

    /// At the end of a check: the guesses that a stored value contradicts.
    pub fn wrong_guesses(&mut self) -> Res<()> {
        for (v, t) in std::mem::take(&mut self.hits) {
            let x = &self.t.vars[v as usize];
            // (a value of the guessed type may have come later, or be this one after it was converted: whether both fit shows in the next check)
            if x.guess || x.bound.is_none() {
                continue;
            }
            let spot = Spot::Open(self.open_key(v));
            if self.banned.contains(&spot) || self.tried.contains(&spot) || self.hints.contains_key(&spot) && !self.loose.contains(&spot) {
                continue;
            }
            if self.note_type(spot.clone(), t)? {
                if std::env::var_os("CYPRA_TIMES").is_some() {
                    eprintln!("             wrong guess: {}:{} is {}", self.t.vars[v as usize].span.line, self.t.vars[v as usize].span.col, self.t.show(t));
                }
                self.tried.insert(spot.clone());
                self.loose.remove(&spot);
                self.trial.push(spot);
            }
        }
        Ok(())
    }
}
