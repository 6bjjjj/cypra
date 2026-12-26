//! Reading JSON directly into the type that the program asks for: `points: list[Point] = json.loads(text)`. The module json has the functions for
//! texts, numbers and lists; for a class, a struct or a tuple a function is written here, in Cypra, that reads one field after the other:
//!
//!     def _json_read_Point[T](like: list[T], p: _Parser) -> T:
//!         a0 = None
//!         p.open(123, "an object for Point")
//!         while p.member():
//!             if p.named("x"): a0 = __json_read(__json_part(like, 0), p)
//!             else: p.drop()
//!         if a0 is None: raise p.fail("Missing 'x' of Point", p.i)
//!         return __json_new(like, x=a0)
//!
//! `like` is a list that is never looked at: it carries the type T into templates. The same way back: json.dumps(point).
use super::calls::te_args;
use super::*;
use crate::parser::Parser;

pub const NAMES: [&str; 4] = ["__json_read", "__json_part", "__json_new", "__json_put"];

impl Checker {
    /// The type that `json.loads` is asked for, by `json.loads[T](x)` or by the place that takes the result.
    pub fn json_target(&mut self, module: ModId, def: &Rc<FuncDef>, targs: &Option<Vec<Ty>>, want: Option<Ty>) -> Option<Ty> {
        if !(self.modules[module].is_std && self.modules[module].name == "json" && matches!(def.name.as_str(), "loads" | "load")) {
            return None;
        }
        if let Some([t]) = targs.as_deref() {
            return Some(*t).filter(|t| !self.is_json(*t));
        }
        let t = self.t.resolve(want?);
        let inner = match self.t.k(t) {
            TyK::Opt(x) => *x,
            _ => t,
        };
        let ok = match self.t.k(inner) {
            TyK::List(_) | TyK::Dict(..) | TyK::Set(_) | TyK::Tuple(_) => true,
            TyK::Adt(..) => !self.is_json(inner),
            _ => false, // a text or number becomes one afterwards
        };
        (ok && self.t.open_var(t).is_none()).then_some(t)
    }
    /// `json.loads(args)` with the result type `t`
    pub fn json_loads(&mut self, fx: &mut Fx, module: ModId, load: bool, t: Ty, args: &[Arg], sp: Span) -> Res<TE> {
        let [Arg { name: None, star: false, value }] = args else { return err(sp, "json.loads() into a type takes one argument, the text") };
        let v = self.value(fx, value, None)?;
        let like = self.like(t, sp);
        self.json_helper(fx, module, if load { "_load_as" } else { "_loads_as" }, vec![like, v], sp)
    }
    /// An empty list as a carrier of its type
    fn like(&mut self, t: Ty, sp: Span) -> TE {
        let l = self.t.list(t);
        te(TX::Op("zero", vec![]), l, sp)
    }
    fn json_helper(&mut self, fx: &mut Fx, module: ModId, name: &str, args: Vec<TE>, sp: Span) -> Res<TE> {
        let Some(Sym::Func(def)) = self.modules[module].names.get(name).cloned() else { return err(sp, format!("the module json has no {name}()")) };
        self.call_def(fx, &def, module, None, te_args(args), None, sp)
    }
    fn json_def(&mut self, name: String, src: impl FnOnce(&str) -> String, module: ModId, sp: Span) -> Res<Rc<FuncDef>> {
        if let Some(d) = self.json_defs.get(&name) {
            return Ok(d.clone());
        }
        // inside of the module json, so that its names are known; errors in the types of the program show the call
        let at = Span { file: self.modules[module].file, line: 1, col: 1, ..sp };
        let text = src(&name);
        let Some(SK::Def(d)) = Parser::at_place(&text, at)?.into_iter().next().map(|s| s.kind) else { unreachable!() };
        self.json_defs.insert(name, d.clone());
        Ok(d)
    }

    pub fn json_builtin(&mut self, fx: &mut Fx, n: &str, args: &[Arg], sp: Span) -> Res<TE> {
        let module = fx.module;
        if n == "__json_put" {
            let w = self.value(fx, &args[0].value, None)?;
            let x = self.value(fx, &args[1].value, None)?;
            let depth = self.value(fx, &args[2].value, Some(INT))?;
            return self.json_put(fx, module, w, x, depth, sp);
        }
        let l = self.value(fx, &args[0].value, None)?;
        self.t.settle(l.ty);
        let TyK::List(t) = *self.t.k(l.ty) else { return err(sp, format!("{n}() needs a list")) };
        let t = self.t.resolve(t);
        match n {
            // the type of field or element number k
            "__json_part" => {
                let EK::Int(k) = args[1].value.kind else { return err(sp, "__json_part() needs a number") };
                let part = match self.t.k(t).clone() {
                    TyK::Tuple(v) => v[k as usize],
                    _ => {
                        let ci = self.class_inst(t)?;
                        let f = self.class_insts[ci].fields[k as usize].clone();
                        self.t.settle(f.ty);
                        if self.t.open_var(f.ty).is_some() {
                            return Err(Error::new(f.span, format!("the type of '{}' is not known, so that JSON cannot be read into it", f.name)).hint("write it: name: type"));
                        }
                        f.ty
                    }
                };
                Ok(self.like(part, sp))
            }
            "__json_new" => {
                let (c, targs) = self.adt(t).unwrap();
                self.construct(fx, c, Some(targs), calls::ast_args(&args[1..]), None, sp)
            }
            _ => {
                let p = self.value(fx, &args[1].value, None)?;
                self.json_read(fx, module, t, l, p, sp)
            }
        }
    }

    fn json_read(&mut self, fx: &mut Fx, module: ModId, t: Ty, l: TE, p: TE, sp: Span) -> Res<TE> {
        let simple = match self.t.k(t).clone() {
            TyK::Str => "a_str",
            TyK::Int(IntK::I64) => "an_int",
            TyK::Int(k) => {
                let (lo, hi) = k.range();
                let bounds = [lo, hi.min(i64::MAX as i128)].map(|n| te(TX::Int(n), INT, sp)).to_vec();
                let v = self.method_call_te(fx, p, "an_int_in", bounds, sp)?;
                return Ok(te(TX::Num(bx(v)), t, sp));
            }
            TyK::F64 | TyK::F32 => "a_float",
            TyK::Bool => "a_bool",
            TyK::Adt(..) if self.is_json(t) => "a_value",
            TyK::Opt(x) => {
                let x = self.like(x, sp);
                return self.json_helper(fx, module, "_read_opt", vec![x, p], sp);
            }
            TyK::List(x) | TyK::Set(x) => {
                let name = if matches!(self.t.k(t), TyK::Set(_)) { "_read_set" } else { "_read_list" };
                let x = self.like(x, sp);
                return self.json_helper(fx, module, name, vec![x, p], sp);
            }
            TyK::Dict(k, v) => {
                if !matches!(self.t.k(k), TyK::Str | TyK::Int(IntK::I64)) {
                    return Err(Error::new(sp, format!("JSON cannot be read into {}", self.t.show(t))).hint("the names in a JSON object are texts: the keys have to be str or int"));
                }
                let (k, v) = (self.like(k, sp), self.like(v, sp));
                return self.json_helper(fx, module, "_read_dict", vec![k, v, p], sp);
            }
            TyK::Tuple(items) => {
                let n = items.len();
                let def = self.json_def(format!("_json_read_tuple{n}"), |name| {
                    let mut s = format!("def {name}[T](like: list[T], p: _Parser) -> T:\n    p.open(91, \"a list of {n} elements\")\n");
                    for k in 0..n {
                        s += &format!("    if not p.more({k}): raise p.fail(\"Expecting a list of {n} elements\", p.i)\n    a{k} = __json_read(__json_part(like, {k}), p)\n");
                    }
                    s + &format!("    if p.more({n}): raise p.fail(\"Expecting a list of {n} elements\", p.i)\n    return ({})\n", (0..n).map(|k| format!("a{k},")).collect::<String>())
                }, module, sp)?;
                return self.call_def(fx, &def, module, None, te_args(vec![l, p]), None, sp);
            }
            TyK::Adt(..) if self.is_vartuple(t).is_some() => {
                let x = self.is_vartuple(t).unwrap();
                let x = self.like(x, sp);
                return self.json_helper(fx, module, "_read_vartuple", vec![x, p], sp);
            }
            TyK::Adt(..) if matches!(self.kind_of(t), Some(ClassKind::Class | ClassKind::Struct)) => {
                let def = self.json_class_def(module, t, sp)?;
                return self.call_def(fx, &def, module, None, te_args(vec![l, p]), None, sp);
            }
            _ => return Err(Error::new(sp, format!("JSON cannot be read into {}", self.t.show(t))).hint("read a json.Value and make it from that")),
        };
        let v = self.method_call_te(fx, p, simple, vec![], sp)?;
        Ok(if self.t.sh(v.ty) == t { v } else { te(TX::Num(bx(v)), t, sp) })
    }

    /// The fields that JSON has something to do with: name, number, optional, has a default
    fn json_fields(&mut self, t: Ty) -> Res<Vec<(String, usize, bool, bool)>> {
        let ci = self.class_inst(t)?;
        let mut out = vec![];
        for i in 0..self.class_insts[ci].fields.len() {
            let f = self.class_insts[ci].fields[i].clone();
            if self.data_field(ci, i) && !f.name.starts_with("_have_") && f.opts.init {
                let ty = self.t.resolve(f.ty);
                out.push((f.name, i, matches!(self.t.k(ty), TyK::Opt(_)), f.default.is_some()));
            }
        }
        Ok(out)
    }
    fn json_class_def(&mut self, module: ModId, t: Ty, sp: Span) -> Res<Rc<FuncDef>> {
        let (c, _) = self.adt(t).unwrap();
        let name = self.class_def(c).name.clone();
        if self.has_own_init(c) {
            return Err(Error::new(sp, format!("JSON cannot be read into {name}: the class has an __init__ of its own")).hint("read a class without one, or a json.Value"));
        }
        let fields = self.json_fields(t)?;
        let def = self.class_def(c).clone();
        let fixed = def.named || def.data.is_some_and(|d| d.frozen);
        let known = format!("_json_read_{c}");
        self.json_def(known, |fname| {
            let q = |s: &str| format!("{s:?}");
            let mut s = format!("def {fname}[T](like: list[T], p: _Parser) -> T:\n");
            for (k, _) in fields.iter().enumerate() {
                s += &format!("    a{k} = None\n    h{k} = False\n");
            }
            s += &format!("    p.open(123, {})\n    while p.member():\n", q(&format!("an object for {name}")));
            for (k, (f, i, ..)) in fields.iter().enumerate() {
                s += &format!("        {}if p.named({}):\n            a{k} = __json_read(__json_part(like, {i}), p)\n            h{k} = True\n", if k > 0 { "el" } else { "" }, q(f));
            }
            s += if fields.is_empty() { "        p.drop()\n" } else { "        else: p.drop()\n" };
            for (k, (f, _, _, default)) in fields.iter().enumerate() {
                if !default {
                    s += &format!("    if not h{k}: raise p.fail({}, p.i)\n", q(&format!("Missing '{f}' of {name}")));
                }
            }
            let value = |k: usize| if fields[k].2 { format!("a{k}") } else { format!("a{k}!") };
            let need: String = fields.iter().enumerate().filter(|(_, f)| !f.3).map(|(k, f)| format!(", {}={}", f.0, value(k))).collect();
            s += &format!("    o = __json_new(like{need})\n");
            for (k, (f, _, _, default)) in fields.iter().enumerate() {
                if *default {
                    s += &if fixed { format!("    if h{k}: o = __replace(o, {f}={})\n", value(k)) } else { format!("    if h{k}: o.{f} = {}\n", value(k)) };
                }
            }
            s + "    return o\n"
        }, module, sp)
    }

    fn json_put(&mut self, fx: &mut Fx, module: ModId, w: TE, x: TE, depth: TE, sp: Span) -> Res<TE> {
        let t = self.t.resolve(x.ty);
        if !matches!(self.kind_of(t), Some(ClassKind::Class | ClassKind::Struct)) {
            return Err(Error::new(sp, format!("{} cannot be written as JSON", self.t.show(t))).hint("give it a method to_json(self) -> json.Value"));
        }
        let (c, _) = self.adt(t).unwrap();
        let fields = self.json_fields(t)?;
        let def = self.json_def(format!("_json_write_{c}"), |fname| {
            let mut s = format!("def {fname}(w: _Writer, x, depth: int) -> None:\n    w.out.append(123)\n");
            for (k, (f, ..)) in fields.iter().enumerate() {
                s += &format!("    w.key({f:?}, {k}, depth)\n    _put(w, x.{f}, depth + 1)\n");
            }
            s + &format!("    w.close(125, {}, depth)\n", fields.len())
        }, module, sp)?;
        self.call_def(fx, &def, module, None, te_args(vec![w, x, depth]), None, sp)
    }
}
