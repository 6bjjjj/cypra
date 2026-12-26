//! Lists that grow in a loop. Their address, length and room are kept in C variables while the loop runs, so that `out.append(x)` reads nothing
//! from memory; the length in the list itself is written every time, so whoever looks at the list, and every exception, finds it as it is.
//! That is right as long as nothing else in the loop makes the list longer or shorter, or gives it another place. `grows_alone` proves it.
//!
//! And lists that a function fills and returns: the place where the empty list is made remembers how long the last ones became (bg_learn in gen.h).
use super::*;

impl Gen<'_> {
    /// In front of a loop (a whole statement): the lists that only `l.append(x)` changes in it. Opens a block when there are some.
    pub fn hold_lists(&mut self, o: &mut String, s: &TS) -> usize {
        let before = self.f.handy.len();
        if self.f.gen || self.f.card || self.c.uses_threads || self.opt.trace {
            return before;
        }
        let (found, bad) = (std::cell::RefCell::new(vec![]), std::cell::Cell::new(false));
        stmts::deep(std::slice::from_ref(s), &mut |e| if let TX::Op("list.append", v) = &e.k {
            if let TX::Local(l) = v[0].k {
                let mut f = found.borrow_mut();
                if !f.iter().any(|x: &(LocalId, *const TE)| x.0 == l) {
                    f.push((l, &v[0] as *const TE));
                }
            }
        }, &mut |s| bad.set(bad.get() || matches!(s.k, SX::Try { .. } | SX::Yield(_) | SX::ParFor { .. })));
        let found = found.into_inner();
        if found.is_empty() || bad.get() {
            return before;
        }
        let mut set = HashSet::new();
        ranges::assigned(std::slice::from_ref(s), &mut |l| drop(set.insert(l)));
        for (l, list) in found {
            // SAFETY: it refers into `s`
            let list = unsafe { &*list };
            let x = &self.f.locals[l as usize];
            let plain = x.store == Store::Plain && !x.flag && matches!(self.c.t.k(x.ty), TyK::List(_)) && !(l == 0 && self.f.self_ptr) && !self.by_ref.contains(&(self.f.inst, l));
            if !plain || set.contains(&l) || self.f.esc.contains(&l) || self.is_joined(l) || self.fills_own(list) || self.handy(l).is_some() || !self.grows_alone(l, list, s) {
                continue;
            }
            let TyK::List(t) = self.k(list.ty) else { continue };
            let (v, ct, id) = (self.var(l), self.cty(t), self.id());
            if self.f.handy.len() == before {
                o.push_str("{\n");
            }
            writeln!(o, "{ct}* dh{id} = {v} ? {v}->data : 0; i64 nh{id} = {v} ? CY_LEN({v}) : 0, ch{id} = {v} ? CY_CAP({v}) : 0;").unwrap();
            self.f.handy.push((l, id));
        }
        before
    }
    pub fn let_go(&mut self, o: &mut String, before: usize) {
        if self.f.handy.len() > before {
            self.f.handy.truncate(before);
            o.push_str("}\n");
        }
    }
    pub fn handy(&self, l: LocalId) -> Option<u32> { self.f.handy.iter().find(|x| x.0 == l).map(|x| x.1) }

    /// `l.append(x)` of such a list
    pub fn handy_append(&mut self, v: &[TE]) -> Option<String> {
        let TX::Local(l) = v[0].k else { return None };
        let (h, n) = (self.handy(l)?, self.tname(v[0].ty));
        let (a, x) = (self.ex(&v[0]), self.ex(&v[1]));
        Some(format!("{n}_pushk({a}, &dh{h}, &nh{h}, &ch{h}, {x})"))
    }
    /// After code that has changed the list in another way
    pub fn look_again(&mut self, o: &mut String, l: LocalId) {
        if let Some(h) = self.handy(l) {
            let v = self.var(l);
            writeln!(o, "if ({v}) {{ dh{h} = {v}->data; nh{h} = CY_LEN({v}); ch{h} = CY_CAP({v}); }}").unwrap();
        }
    }

    /// `out = []` in a function that returns `out`: the C variable that knows how much room the last ones needed
    pub fn room_for(&mut self, l: LocalId, v: &TE) -> Option<String> {
        if !matches!(&v.k, TX::List(x) if x.is_empty()) || self.f.gen || !self.f.returned.contains(&l) && !self.f.made.contains(&l) {
            return None;
        }
        let k = match self.f.rooms.get(&l) {
            Some(k) => *k,
            None => {
                let k = self.id();
                self.f.memory += &format!("  static u32 room{k};\n");
                self.f.rooms.insert(l, k);
                k
            }
        };
        Some(format!("{}_new(__atomic_load_n(&room{k}, __ATOMIC_RELAXED))", self.tname(v.ty)))
    }
    /// In front of `return out`
    pub fn learn_room(&mut self, o: &mut String, v: &TE) {
        let TX::Local(l) = v.k else { return };
        if let Some(k) = self.f.rooms.get(&l).copied() {
            let x = self.var(l);
            writeln!(o, "if ({x}) bg_learn(&room{k}, CY_LEN({x}));").unwrap();
        }
    }
    /// The plain variables that a function returns by name
    pub fn find_returned(&mut self, b: &[TS]) {
        let r = std::cell::RefCell::new(HashSet::new());
        stmts::deep(b, &mut |_| {}, &mut |s| if let SX::Return(Some(TE { k: TX::Local(l), .. })) = &s.k { r.borrow_mut().insert(*l); });
        self.f.returned = r.into_inner();
        let f = &self.f;
        let keep = f.returned.iter().copied().filter(|l| f.locals[*l as usize].store == Store::Plain && matches!(self.c.t.k(f.locals[*l as usize].ty), TyK::List(_)) && !self.by_ref.contains(&(f.inst, *l))).collect();
        self.f.returned = keep;
    }
}
