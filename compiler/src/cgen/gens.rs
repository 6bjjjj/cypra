//! Loops over generators. `for x in evens(n)` made an object for the generator and called its code through a pointer for every element. When
//! the loop is the only one that knows the generator, its code is called directly, and what it remembers between two elements lives on the
//! stack of the loop: gcc can then put both into one another, and nothing of the generator is left but its work.
use super::stmts::deep;
use super::*;

impl Gen<'_> {
    /// The generator function that `e` calls
    fn generator_of(&mut self, e: &TE) -> Option<InstId> {
        let (TX::Call(i, _) | TX::CallItem(i, ..)) = &e.k else { return None };
        let i = self.canon(*i);
        self.c.insts[i as usize].is_gen.then_some(i)
    }

    /// Variables with a generator that is made in one place and used up by one loop, as in `it = f(x)`, `for y in it`
    pub fn find_generators(&mut self, body: &Body) {
        let iter = |l: &Local| l.store == Store::Plain && !l.flag && matches!(self.c.t.k(l.ty), TyK::Iter(_));
        let mut found: HashMap<LocalId, (i32, u32, Option<InstId>)> = (0..).zip(&body.locals).filter(|(i, l)| iter(l) && !body.params.contains(i)).map(|(i, _)| (i, (0, 0, None))).collect();
        if found.is_empty() {
            return;
        }
        let mut made: Vec<(LocalId, *const TE)> = vec![];
        let cell = std::cell::RefCell::new(&mut found);
        let ends = |i: InstId| self.c.insts[i as usize].module == self.c.prelude && matches!(self.c.insts[i as usize].name.as_str(), "_iter_drop" | "_iter_close");
        deep(&body.stmts, &mut |e| match &e.k {
            TX::Local(l) | TX::Walrus(l, _) => if let Some(x) = cell.borrow_mut().get_mut(l) {
                x.0 += 1;
            },
            // the end behind the loop does not count
            TX::Call(i, v) if ends(*i) => if let TX::Local(l) = &v[0].k {
                if let Some(x) = cell.borrow_mut().get_mut(l) {
                    x.0 -= 1;
                }
            },
            _ => {}
        }, &mut |s| match &s.k {
            // the loop itself mentions it once more
            SX::Expr(TE { k: TX::Op("iter.pass", v), .. }) => if let TX::Local(l) = &v[0].k {
                if let Some(x) = cell.borrow_mut().get_mut(l) {
                    x.0 -= 1;
                }
            },
            SX::Set(TE { k: TX::Local(l), .. }, v) => made.push((*l, v)),
            SX::For(srcs, ..) => for s in srcs {
                if let (Src::Iter, TX::Local(l)) = (s.kind, &s.e[0].k) {
                    if let Some(x) = cell.borrow_mut().get_mut(l) {
                        x.1 += 1;
                    }
                }
            },
            _ => {}
        });
        for (l, v) in made {
            // SAFETY: the pointer refers into `body`
            let i = self.generator_of(unsafe { &*v });
            if let Some(x) = found.get_mut(&l) {
                x.2 = i;
            }
        }
        // mentioned where it is made and by the loop, nowhere else
        self.f.generators = found.into_iter().filter_map(|(l, (all, loops, i))| i.filter(|_| all == 2 && loops == 1).map(|i| (l, i))).collect();
    }

    /// The new generator `e` as a C expression: on the stack of the function that runs, or on the heap when that is a generator itself
    /// `now`: a loop asks for its first element at once, so nobody can see whether what it prepares has run already.
    fn new_generator(&mut self, i: InstId, e: &TE, now: bool) -> String {
        let bound = matches!(&e.k, TX::CallItem(..)) && self.c.insts[i as usize].item.is_none();
        if self.f.gen || bound || self.self_by_ptr(i) {
            return self.ex(e);
        }
        self.func(i);
        let m = format!("gen{}", self.id());
        // an exception that is caught in this function may find it half used up
        let line = format!("  G{i} {m};{}\n", if self.f.tries { format!(" CY_ESC({m});") } else { String::new() });
        self.f.memory += &line;
        let args: Vec<&TE> = match &e.k {
            TX::Call(_, v) => v.iter().collect(),
            TX::CallItem(_, env, v) => std::iter::once(&**env).chain(v).collect(),
            _ => unreachable!("call of a generator"),
        };
        let x = self.seq(&args, |_, x| format!("fn{i}_at(&{m}{})", x.iter().map(|x| format!(", {x}")).collect::<String>()));
        let begins = begins(&self.c.insts[i as usize].body.stmts);
        if begins == Begins::No || now && begins == Begins::Outside {
            return format!("({{ {m} = (G{i}){{0}}; {x}; }})");
        }
        let (it, t) = (self.cty(e.ty), self.tmp());
        format!("({{ {m} = (G{i}){{0}}; {it} {t} = {x}; fn{i}_begin(&{m}); {t}; }})")
    }
    /// `it = f(x)` for such a variable
    pub fn set_generator(&mut self, l: LocalId, v: &TE) -> Option<String> {
        let i = *self.f.generators.get(&l)?;
        let (x, at) = (self.new_generator(i, v, false), self.var(l));
        Some(format!("{at} = {x};\n"))
    }
    /// `for ... in e`: the generator and the C function that gets its next element, when that is known
    pub fn direct_generator(&mut self, e: &TE) -> Option<(String, String)> {
        let (i, x) = match &e.k {
            TX::Local(l) => (*self.f.generators.get(l)?, self.ex(e)),
            _ => {
                let i = self.generator_of(e)?;
                (i, self.new_generator(i, e, true))
            }
        };
        Some((x, format!("fn{i}_next")))
    }
    /// Is this generator something else in Python, such as `iter(xs)`, `zip(a, b)` and the functions of itertools? Those have no close() and no throw(): `yield from`
    /// does not end them with the generator that waits in it.
    pub fn is_plain(&self, i: InstId) -> bool {
        let x = &self.c.insts[i as usize];
        let m = &self.c.modules[x.module];
        x.module == self.c.prelude || m.is_std && m.name == "itertools" || x.def.name == crate::check::ITERATOR
    }
    /// Is `x`, an exception that is thrown into a generator, the GeneratorExit that ends it?
    pub fn closes(&mut self, x: &str) -> String {
        let t = self.c.prelude_class("GeneratorExit");
        let t = self.c.t.mk(TyK::Adt(t, vec![]));
        if self.c.class_map.contains_key(&t) { format!("cy_isinstance({x}, {})", self.tid(t)) } else { "false".into() }
    }
    /// The condition that gets the next element (of type `t`) of the iterator `it` into `y`, when nobody knows which code that is. A generator that
    /// reads from an iterator is often one stage of a chain, as in `chain = without(chain, p)`, and then the stage before it runs the same code: that
    /// is asked first. Such a call goes nowhere unknown, and gcc puts several stages into one function.
    pub fn next_of(&mut self, t: Ty, it: &str, y: &str) -> String {
        let (call, i) = (format!("{it}->next({it}, &{y})"), self.f.inst);
        let same = self.f.gen && matches!(self.k(self.c.insts[i as usize].ret), TyK::Iter(own) if own == t);
        if same { format!("({it}->next == fn{i}_next ? fn{i}_next({it}, &{y}) : {call})") } else { call }
    }
}
