//! Regions in the generated code: memory that a round of a loop, or a call, used is given back when it ends. effects/regions.rs finds the
//! places, gc.c does the work. Every place measures whether that pays (CySite) and does without for a while when it does not.
//!
//! What the generated code itself remembers must obey the same rules as the program: no memory of the heap that was allocated in a region may be
//! used after it. Whoever keeps a buffer in a C variable from one round to the next has to let go of it in the code that leaves the region.
use super::*;

impl Gen<'_> {
    pub fn find_regions(&mut self) {
        let known = self.known_insts();
        let found = crate::effects::regions::find(self.c, &known);
        (self.regions, self.sweeps, self.fresh, self.changed) = (found.regions, found.sweeps, found.fresh, found.changed);
        self.find_lone(&known);
    }

    /// Opens the region of a loop body or call when it has one. `at` is the address of the first statement or of the call. The result is the
    /// code that leaves the region; `drops` makes C variables forget memory that belongs to it.
    pub fn region(&mut self, o: &mut String, at: usize, drops: &str) -> Option<String> {
        let classes = self.regions.get(&(self.f.inst, at))?.classes.clone();
        let r = self.id();
        let args = match classes {
            Some(v) => {
                let v: Vec<String> = v.into_iter().map(|t| {
                    self.cty(t);
                    match self.bare((0, t)) {
                        Some(k) => format!("CY_NCLASSES + W{k}"),
                        None => format!("CY_SIZE_CLASS(sizeof({}))", self.tname(t)),
                    }
                }).collect();
                write!(o, "static const u8 k{r}[] = {{ {} }}; CY_REGION(r{r}, {}); ", v.join(", "), v.len()).unwrap();
                format!("&r{r}.r, k{r}, {}", v.len())
            }
            None => {
                write!(o, "CY_REGION(r{r}, CY_NCLASSES + BG_BARE); ").unwrap();
                format!("&r{r}.r, NULL, CY_NCLASSES + BG_BARE")
            }
        };
        writeln!(o, "static CySite s{r}; const bool in{r} = cy_region_wanted(&s{r}); if (in{r}) {{ if (cy_region_used(&s{r})) cy_region_ready(); cy_region_enter({args}, &s{r}); }}").unwrap();
        Some(format!("if (in{r}) {{ {drops}cy_region_leave({args}, &s{r}); }}\n"))
    }

    /// For a loop whose rounds make nodes: what stands in front of the loop, and at the beginning of each round
    pub fn sweep(&mut self, b: &[TS]) -> Option<(String, String)> {
        if !self.sweeps.contains(&(self.f.inst, b.as_ptr() as usize)) {
            return None;
        }
        let n = self.id();
        Some((format!("u32 gc{n} = cy_th.collections;\n"), format!("if (CY_UNLIKELY(cy_th.collections != gc{n})) {{ gc{n} = cy_th.collections; cy_sweep_stack(); }}\n")))
    }

    /// Does the memory that a round of the loop with this body allocates go back at its end?
    pub fn has_region(&self, b: &[TS]) -> bool {
        self.regions.contains_key(&(self.f.inst, b.as_ptr() as usize))
    }

    pub fn region_call(&mut self, e: &TE) -> Option<String> {
        if self.regions.is_empty() || !matches!(e.k, TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..)) {
            return None;
        }
        let mut o = String::from("({ ");
        // lists of this function that the arguments fill, `f(sorted([...])[-1])`, have grown in memory of the region
        let drops = if self.f.own.is_empty() { String::new() } else { self.drop_own(&[TS { k: SX::Expr(e.clone()), sp: e.sp }]) };
        let mut leave = self.region(&mut o, e as *const TE as usize, &drops)?;
        let x = self.ex_value(e);
        if matches!(self.k(e.ty), TyK::Unit | TyK::Never) {
            write!(o, "{x}; {leave}}})").unwrap();
        } else {
            let (t, ct) = (self.tmp(), self.cty(e.ty));
            if self.c.moves_out(e.ty) {
                let how = if self.c.t.sh(e.ty) == STR { "text" } else { "list" };
                leave = leave.replace("cy_region_leave(", &format!("cy_region_leave_{how}(&{t}, "));
            }
            write!(o, "{ct} {t} = {x}; {leave}{t}; }})").unwrap();
        }
        Some(o)
    }
}
