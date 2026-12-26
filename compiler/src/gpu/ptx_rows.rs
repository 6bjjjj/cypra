//! The words of rows.rs that GLSL does not have: four neighbours in memory at once, and a barrier at which the threads ask each other something.
use super::*;

impl Gen {
    /// None: another function
    pub(super) fn of_rows(&mut self, n: &str, v: &[X]) -> Res<Option<V>> {
        if let Some((kind, view)) = n.split_once('_').filter(|x| matches!(x.0, "load4" | "load2" | "stream4" | "stream2")) {
            // load4_b1(place, whether, a, b, c, d): 0 where nobody needs them. The address is a multiple of 16, because every buffer begins at one (std/gpucuda.h) and `place`
            // is a multiple of 4; so numbers behind the end of the list may be read, but never memory that is not there
            let (k, s, t, size) = self.view(view).ok_or("a buffer")?;
            let a = self.address(&format!("%b_{k}"), size, &v[0])?;
            let on = self.ex(&v[1])?;
            let on = self.in_reg(&on);
            let zero = C::whole(0, t).text();
            let r: Vec<Name> = v[2..].iter().map(|_| self.reg(t)).collect();
            for x in &r { self.put(format_args!("mov.{} {x}, {zero}", t.b())); }
            let way = if kind.starts_with("stream") { "cs.nc" } else { "nc" };
            self.put(format_args!("@{on} ld.global.{way}.v{}.{s} {{{}}}, [{a}]", r.len(), list(&r)));
            for (x, r) in v[2..].iter().zip(r) {
                match x {
                    X::At(n, i) => self.store(n, i, V::r(t, r))?,
                    X::Var(n) => { let var = self.find(n)?.clone(); self.set(&var, V::r(t, r))? }
                    _ => return Err("a variable for a number".into()),
                }
            }
            return Ok(Some(V::c(C::I(0))));
        }
        Ok(Some(match n {
            "store4_" | "pick_" => {
                let X::Var(name) = &v[0] else { return Err("a shared list".into()) };
                let Var::Shared(t, name) = self.find(name)?.clone() else { return Err("a shared list".into()) };
                let at = self.ex(&v[1])?;
                let a = self.near(&name, t.size(), at)?;
                let on = self.ex(&v[2])?;
                let on = self.in_reg(&on);
                if n == "pick_" {
                    let (r, zero) = (self.reg(t), C::whole(0, t).text());
                    self.put(format_args!("mov.{} {r}, {zero}", t.b()));
                    self.put(format_args!("@{on} ld.shared.{} {r}, [{a}]", t.s()));
                    return Ok(Some(V::r(t, r)));
                }
                let mut r = vec![];
                for x in &v[3..] { let x = self.ex(x)?; let x = self.conv(x, t)?; r.push(self.in_reg(&x)); }
                self.put(format_args!("@{on} st.shared.v{}.{} [{a}], {{{}}}", r.len(), t.s(), list(&r)));
                V::c(C::I(0))
            }
            // a barrier, too
            "anyone_" => {
                let p = self.ex(&v[0])?;
                let (p, r) = (self.in_reg(&p), self.reg(B));
                self.put(format_args!("bar.red.or.pred {r}, 0, {p}"));
                V::r(B, r)
            }
            // a sum whose second number has been rounded already: with .rn NVIDIA's tool may not make one instruction of it and the product in front of it
            "plus_" => { let (a, b) = (self.ex(&v[0])?, self.ex(&v[1])?); let (a, b) = (self.conv(a, F)?, self.conv(b, F)?); self.op2("add.rn.f32", F, &a, &b) }
            _ => return Ok(None),
        }))
    }
}
