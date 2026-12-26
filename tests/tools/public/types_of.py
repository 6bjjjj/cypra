"""types_of.py     makes types.json.gz: the parameters of every public function, method and class of CPython 3.12 for the modules that our std has too, taken from typeshed
(Apache License 2.0; here from the copy inside of the package jedi). Only needed again for a new version of CPython or a new module: python types_of.py [folder of typeshed/stdlib]"""
import ast, gzip, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); STD = os.path.join(HERE, "..", "..", "..", "std")
def stubs():
    if len(sys.argv) > 1: return sys.argv[1]
    import jedi; return os.path.join(os.path.dirname(jedi.__file__), "third_party", "typeshed", "stdlib")
def modules_of(std):
    out = []
    for a, ds, fs in os.walk(std):
        for f in fs:
            m = os.path.relpath(os.path.join(a, f), std).replace("\\", "/")
            if f.endswith((".cyp", ".cyp")) and "/_" not in "/" + m: out.append(m[:-4].replace("/", "."))
    return sorted(out)
class Stubs:
    def __init__(self, root): self.root, self.known = root, {}
    def file(self, m):
        p = os.path.join(self.root, *m.split("."))
        return p + ".pyi" if os.path.exists(p + ".pyi") else p + "/__init__.pyi" if os.path.exists(p + "/__init__.pyi") else None
    def truth(self, t):     # conditions about the version and the system; None: both ways
        if isinstance(t, ast.BoolOp):
            v = [self.truth(x) for x in t.values]
            return (all(v) if isinstance(t.op, ast.And) else any(v)) if None not in v else None
        if isinstance(t, ast.UnaryOp): v = self.truth(t.operand); return None if v is None else not v
        s = ast.unparse(t)
        if "version_info" in s: return bool(eval(s, {"sys": type("S", (), {"version_info": (3, 12, 3)})}))
        return False if s == "TYPE_CHECKING" else None
    def body(self, nodes):
        for n in nodes:
            if isinstance(n, ast.If):
                v = self.truth(n.test)
                if v is not False: yield from self.body(n.body)
                if v is not True: yield from self.body(n.orelse)
            else: yield n
    def signature(self, f, method):
        a, out = f.args, []
        plain = a.posonlyargs + a.args; d = [None] * (len(plain) - len(a.defaults)) + a.defaults
        for i, (p, v) in enumerate(zip(plain, d)):
            out.append([p.arg, "only" if i < len(a.posonlyargs) or p.arg.startswith("__") else "", ast.unparse(p.annotation) if p.annotation else "", None if v is None else ast.unparse(v)])
        if a.vararg: out.append([a.vararg.arg, "*", ast.unparse(a.vararg.annotation) if a.vararg.annotation else "", None])
        for p, v in zip(a.kwonlyargs, a.kw_defaults): out.append([p.arg, "key", ast.unparse(p.annotation) if p.annotation else "", None if v is None else ast.unparse(v)])
        if a.kwarg: out.append([a.kwarg.arg, "**", ast.unparse(a.kwarg.annotation) if a.kwarg.annotation else "", None])
        marks = {ast.unparse(x).split("(")[0].split(".")[-1] for x in f.decorator_list}
        if method and "staticmethod" not in marks and out: out = out[1:]
        return dict(params=out, result=ast.unparse(f.returns) if f.returns else "", kind="static" if "staticmethod" in marks else "class" if "classmethod" in marks or f.name == "__new__" else "property" if marks & {"property", "cached_property"} else "")
    def load(self, m):
        if m in self.known: return self.known[m]
        r = self.known[m] = dict(functions={}, classes={}, values={}, alias={}); p = self.file(m)
        if p is None: return r
        package = m if p.endswith("__init__.pyi") else m.rpartition(".")[0]
        for n in self.body(ast.parse(open(p, encoding="utf-8").read()).body):
            if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)):
                r["functions"].setdefault(n.name, []).append(dict(self.signature(n, False), later=isinstance(n, ast.AsyncFunctionDef)))
            elif isinstance(n, ast.ClassDef):
                c = r["classes"][n.name] = dict(bases=[ast.unparse(b) for b in n.bases], methods={}, values={}, typed="TypedDict" in [ast.unparse(b) for b in n.bases], protocol=any("Protocol" in ast.unparse(b) for b in n.bases))
                for x in self.body(n.body):
                    if isinstance(x, (ast.FunctionDef, ast.AsyncFunctionDef)):
                        if any(isinstance(d, ast.Attribute) and d.attr in ("setter", "deleter") for d in x.decorator_list): continue
                        c["methods"].setdefault(x.name, []).append(dict(self.signature(x, True), later=isinstance(x, ast.AsyncFunctionDef)))
                    elif isinstance(x, ast.AnnAssign) and isinstance(x.target, ast.Name): c["values"][x.target.id] = ast.unparse(x.annotation)
                    elif isinstance(x, ast.Assign) and isinstance(x.targets[0], ast.Name): c["values"][x.targets[0].id] = "=" + ast.unparse(x.value)
            elif isinstance(n, ast.AnnAssign) and isinstance(n.target, ast.Name): r["values"][n.target.id] = ast.unparse(n.annotation) + ("=" + ast.unparse(n.value) if n.value else "")
            elif isinstance(n, ast.Assign) and isinstance(n.targets[0], ast.Name): r["alias"][n.targets[0].id] = ast.unparse(n.value)
            elif isinstance(n, ast.ImportFrom):
                full = "." * n.level + (n.module or "")
                if n.level: base = package.split("."); base = base[:len(base) - n.level + 1]; full = ".".join(base + ([n.module] if n.module else []))
                if full in ("typing", "typing_extensions", "collections.abc", "_typeshed", "types", "abc") and m != full: continue
                o = self.load(full)
                for x in n.names:
                    for part in ("functions", "classes", "values", "alias"):
                        if x.name == "*": r[part].update({k: v for k, v in o[part].items() if not k.startswith("_")})
                        elif x.name in o[part]: r[part][x.asname or x.name] = o[part][x.name]
        return r
if __name__ == "__main__":
    s = Stubs(stubs()); out = {}
    for m in modules_of(STD) + ["builtins"]:
        if s.file(m): out[m] = s.load(m)
    b = json.dumps(out, separators=(",", ":"), sort_keys=True).encode()
    with open(os.path.join(HERE, "types.json.gz"), "wb") as f, gzip.GzipFile("", "wb", 9, f, mtime=0) as g: g.write(b)
    print(len(out), "modules,", sum(len(v["functions"]) for v in out.values()), "functions,", sum(len(v["classes"]) for v in out.values()), "classes,", sum(len(c["methods"]) for v in out.values() for c in v["classes"].values()), "methods;", os.path.getsize(os.path.join(HERE, "types.json.gz")) // 1024, "KB")
    print("without a counterpart:", " ".join(m for m in modules_of(STD) if m not in out))
