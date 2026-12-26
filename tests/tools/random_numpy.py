"""random_numpy.py CYPRA FROM TO [N] [-j JOBS] [-g GROUP,..]     random calls of numpy: creation, indexing, operators, functions, reductions, types, printing, shapes,
searching, linalg, fft; Cypra against CPython with NumPy. Statements that Cypra refuses are taken out one by one and listed; values have to be equal, those
marked ~ (linalg, fft, sin, ...) within rounding."""
import math, os, random, re, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor
import numpy as np
np.seterr(all="ignore"); import warnings; warnings.filterwarnings("ignore")
W = tempfile.mkdtemp(prefix="random_numpy")
CYPRA = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else ""
HEAD = '''import numpy as np
np.seterr(all="ignore")
def show(n: str, r):
    b = np.asarray(r)
    if str(b.dtype) == "complex128": print(n, b.shape, b.dtype, np.asarray(np.real(b)).ravel().tolist(), np.asarray(np.imag(b)).ravel().tolist())
    else: print(n, b.shape, b.dtype, b.ravel().tolist())
def text(n: str, r): print(n, "<" + str(r).replace("\\n", "|") + ">")
a = np.array([[0.5, -1.25, 3.0, 2.75], [1e-3, 7.5, -0.0, 4.125], [100.0, -33.3, 0.1, 2.5]])
b = np.array([2.0, -0.5, 1.5, 3.25])
c = np.array([[1.5], [-2.0], [0.25]])
d = np.arange(24.0).reshape(2, 3, 4) / 7.0 - 1.5
e = np.array([[0.1, 0.2, 0.3, 0.4], [1.5, -2.5, 3.5, 0.0], [10.0, 20.5, -7.25, 1.0]], dtype=np.float32)
f = (np.arange(12.0) * 7.0 % 5.0 - 1.7).reshape(4, 3).T
g = d.transpose(2, 0, 1)
n = np.array([1.0, np.nan, -2.0, np.inf, 0.0, -np.inf, 3.5])
i = np.array([[3, -1, 4, 1], [-5, 9, 2, -6], [5, 3, -5, 8]])
j = np.arange(24).reshape(2, 3, 4) * 5 % 7 - 2
p = np.array([1, 0, 2, 3, 1, 2])
q = np.array([[2, 0, 1], [1, 1, 0]])
u = np.array([[200, 100, 3, 0], [255, 1, 2, 77], [5, 6, 128, 9]], dtype=np.uint8)
s = np.array([[-128, 127, 3, 0], [5, -1, 2, 77], [5, 6, -100, 9]], dtype=np.int8)
h = np.array([[300, -7, 3, 0], [32767, 1, 2, 77], [5, 6, -32768, 9]], dtype=np.int16)
w = np.array([[2, -3, 5, 7], [1000000, 1, 2, 77], [5, 6, -2000000000, 9]], dtype=np.int32)
k = np.array([[True, False, True, True], [False, False, True, False], [True, True, False, True]])
v = np.array([True, False, True, True])
z = np.array([[np.complex128(1.0, 2.0), np.complex128(0.0, -0.5), np.complex128(3.0, 0.0), np.complex128(1.0, -1.0)], [np.complex128(0.0, 0.0), np.complex128(2.5, 1.0), np.complex128(-1.0, 0.5), np.complex128(0.0, 2.0)], [np.complex128(1.0, 1.0), np.complex128(4.0, -3.0), np.complex128(0.5, 0.0), np.complex128(-2.0, 0.0)]])
x = np.array([5.0, 3.0, 8.0, 1.0, 9.0, 2.0, 7.0])
y = np.array([4, 1, 3, 1, 5, 9, 2, 6, 5, 3])
o = np.zeros((0, 4))
r = np.array([[2.0, 1.0, 0.5], [1.0, 3.0, -1.0], [0.5, -1.0, 4.0]])
t = np.arange(1, 3001) * 0.37 % 11.0 - 4.0
'''
NAMES = "abcdefgnijpquswhkvzxyort"
env = {}; exec(HEAD, env)
FLOAT = "abcdefgnxrt"; INT = "ijpqushwy"; SMALL = "ushwe"; BOOL = "kv"
def dim(m): return env[m].ndim
class G:
    def __init__(self, seed): self.r = random.Random(seed)
    def arr(self, among=NAMES):
        m = self.r.choice(among); R = self.r.random()
        if m == "t" and self.r.random() < .7: m = "a"
        if R < .72: return m
        if dim(m) >= 2: return self.r.choice([f"{m}.T", f"{m}[::-1]", f"{m}[:, ::2]", f"{m}[1:]", f"{m}[0]", f"{m}[:, 1]", f"{m}[:, ::-1]"])
        return self.r.choice([f"{m}[::-1]", f"{m}[::2]", f"{m}[1:]", f"{m}[:-1]"])
    def axis(self, m, none=True):
        n = np.ndim(eval(m, env)); c = [str(q) for q in range(-n, n)] + (["None"] if none else [])
        if n >= 3 and self.r.random() < .3 and none: return self.r.choice(["(0, 1)", "(1, 2)", "(0, 2)", "(-1, 0)"])
        return self.r.choice(c or ["None"])
    def num(self): return self.r.choice(["2", "3", "-1", "0", "7", "0.5", "-2.5", "1e10", "0.1", "1", "True", "3.0"])
    def idx(self, m):
        x = eval(m, env); out = []
        for n in x.shape:
            how = self.r.random(); lo, hi = (self.r.randint(-n - 1, n + 1) for _ in "ab")
            if how < .2 and n: out.append(str(self.r.randint(-n, n - 1)))
            elif how < .75: out.append(f"{self.r.choice(['', lo])}:{self.r.choice(['', hi])}" + self.r.choice(["", "", "::"[:1] + str(self.r.choice([1, 2, -1, -2, 3]))]))
            elif how < .88 and n: out.append("[" + ", ".join(str(self.r.randint(-n, n - 1)) for _ in range(self.r.randint(1, 4))) + "]")
            else: out.append(":")
        if self.r.random() < .3: out = out[:self.r.randint(1, len(out))]
        if self.r.random() < .12: out.insert(self.r.randint(0, len(out)), "None")
        if self.r.random() < .1: out = ["..."] + out[-1:]
        return ", ".join(out)
UN = "abs negative positive sign square floor ceil trunc rint fix isnan isinf isfinite signbit logical_not reciprocal conjugate spacing".split()
UNA = "sqrt cbrt exp exp2 expm1 log log2 log10 log1p sin cos tan arcsin arccos arctan sinh cosh tanh arcsinh arccosh arctanh degrees radians deg2rad rad2deg sinc angle".split()
BI = "add subtract multiply divide true_divide floor_divide remainder mod fmod maximum minimum fmax fmin greater greater_equal less less_equal equal not_equal logical_and logical_or logical_xor copysign heaviside nextafter".split()
BIA = "power float_power arctan2 hypot logaddexp logaddexp2".split(); BII = "bitwise_and bitwise_or bitwise_xor left_shift right_shift gcd lcm".split()
RED = "sum prod mean min max any all std var argmin argmax ptp median nansum nanmean nanmax nanmin count_nonzero average amax amin nanstd nanvar nanprod nanmedian".split()
TYPES = "np.float64 np.float32 np.int64 np.int32 np.int16 np.int8 np.uint8 bool float int np.uint16 np.uint32 np.complex128".split()
def expression(g):
    r = g.r; how = r.choice(GROUPS); A = g.arr; ap = ""
    if how == "unary": m = r.choice(UN + UNA); ap = "~" if m in UNA else ""; e = f"np.{m}({A(FLOAT + INT + BOOL + 'z' if r.random() < .8 else 'e')})"
    elif how == "binary":
        m = r.choice(BI + BIA + BII); ap = "~" if m in BIA else ""; s = INT + BOOL if m in BII else NAMES
        e = f"np.{m}({A(s)}, {r.choice([A(s), A(s), g.num()])})"
    elif how == "ops":
        op = r.choice(["+", "-", "*", "/", "//", "%", "**", "<", ">=", "==", "!=", "&", "|", "^", "<<", ">>"]); s = INT + BOOL if op in ("&", "|", "^", "<<", ">>") else NAMES
        ap = "~" if op == "**" else ""; x, y = A(s), r.choice([A(s), A(s), g.num()]); e = f"{x} {op} {y}" if r.random() < .7 else f"{y} {op} {x}"
        if r.random() < .25: e = f"({e}) {r.choice('+-*')} {A(s)}"
    elif how == "reduce":
        m = r.choice(RED); x = A(NAMES if m not in ("median", "nanmedian", "ptp") else FLOAT + INT); ax = g.axis(x); kw = ", keepdims=True" if r.random() < .35 and m not in ("average",) else ""
        e = f"np.{m}({x}, axis={ax}{kw})" if r.random() < .6 or m in ("median", "ptp", "count_nonzero", "average") or m.startswith("nan") or m[0:2] == "am" else f"{x}.{m}(axis={ax}{kw})"
        if m in ("std", "var") and r.random() < .3: e = e[:-1] + ", ddof=1)"
    elif how == "running": m = r.choice(["cumsum", "cumprod", "diff", "sort", "argsort", "nancumsum", "flip", "gradient", "ediff1d"]); x = A(NAMES); ax = g.axis(x, m in ("cumsum", "cumprod", "flip")); e = f"np.{m}({x}, axis={ax})" if m != "ediff1d" else f"np.ediff1d({x})"
    elif how == "index": x = A(NAMES); e = f"{x}[{g.idx(x)}]" if r.random() < .85 else r.choice([f"a[a > {g.num()}]", f"d[d < {g.num()}]", "a[k]", "a[:, v]", "i[i % 2 == 0]", "z[k]", "u[u > 5]", "a[k & (a > 0)]", "b[v]", "a[[0, 2], [1, 3]]", "d[1, [0, 2]]", "a[p[:3]]", "b[q]", "a[q]", "a[q, q]", "np.take(b, q)", "d[:, [0, 1], [2, 3]]", "a[np.ix_([0, 2], [1, 3])]"])
    elif how == "assign":
        x = r.choice("abcdefgiuhswx"); val = r.choice([g.num(), g.num(), A("abcdefgijkuhsw"), f"{x} {r.choice('+-*')} 1"]); op = r.choice(["=", "=", "+=", "*=", "-="])
        key = g.idx(x) if r.random() < .75 else r.choice([f"{x} > 1", "k", "..."]); return (f"T{{0}} = np.array({x})", f"T{{0}}[{key}] {op} {val}", "T{0}", "")
    elif how == "types": e = r.choice([f"{A()}.astype({r.choice(TYPES)})", f"np.array({r.choice(['[1, 2, 3]', '[1.5, 2, -3]', '[[1, 2], [3, 4]]', '[True, False]', '[300, -1, 70000]'])}, dtype={r.choice(TYPES[:9])})", f"{A(SMALL)} {r.choice('+-*')} {A(SMALL + 'ai')}", f"{A(SMALL)} {r.choice(['+', '-', '*', '//', '%', '/'])} {r.choice(['1', '2', '3', '0.5', '100'])}", f"{A(SMALL)}.{r.choice(['sum', 'mean', 'prod', 'max', 'cumsum', 'std'])}()", f"np.asarray({A()}, dtype={r.choice(TYPES[:9])})"])
    elif how == "print":
        x = A(NAMES); y = r.choice([x, x, f"{x} * 1e6", f"{x} / 3.0", f"{x} * 1e-5", f"{x} + 1e9", f"{x} * 1e20", f"{x} > 1", "np.zeros((2, 3))", "np.arange(5) * 1.0", "np.arange(1200)", "np.arange(2000).reshape(40, 50)", "np.linspace(0, 1, 7)", "np.eye(3)", "np.array([1.0, 1e10])", "np.array([1e-10, 1.0])", "np.array([123456789.123, 0.1])", "np.array([[[1.5]]])", "np.array(2.5)", "np.zeros((2, 0))", "t.reshape(30, 100)", "np.array([1e16, 1.0])", "np.array([0.1 + 0.2, 1.0])"])
        z = r.choice([y, y, f"repr({y})", f"np.array2string({y}, precision={r.randint(0, 6)})", f"np.array2string({y}, separator=', ')", f"np.array_repr({y})", f"np.round({y}, {r.randint(0, 3)})", f"np.array2string({y}, max_line_width={r.randint(20, 60)})", f"np.array2string({y}, precision=3, suppress_small=True)", f"np.array_str({y})"]); return (None, None, z, "P")
    elif how == "make": e = r.choice([f"np.arange({r.randint(-5, 9)}, {r.randint(-5, 19)}, {r.choice(['1', '2', '-1', '3'])})", f"np.arange({r.choice(['0.0', '0.5', '-1.0'])}, {r.choice(['3.0', '2.2', '1'])}, {r.choice(['0.1', '0.3', '0.25', '1.0'])})", f"np.linspace({r.choice(['0', '-1.5', '2'])}, {r.choice(['1', '10', '-3.3'])}, {r.randint(1, 12)}{r.choice(['', ', endpoint=False'])})", f"np.full(({r.randint(0, 3)}, {r.randint(1, 3)}), {g.num()})", f"np.eye({r.randint(1, 4)}, {r.randint(1, 4)}, {r.randint(-2, 2)})", f"np.identity({r.randint(1, 4)})", f"np.diag({r.choice(['a', 'b', 'r', 'i', 'x'])}{r.choice(['', ', 1', ', -1'])})", f"np.tri({r.randint(1, 4)}, {r.randint(1, 4)}, {r.randint(-1, 1)})", f"np.{r.choice(['zeros_like', 'ones_like', 'empty_like'])}({A()}) * 0", f"np.full_like({A()}, 2)", f"np.vander(b, {r.randint(1, 4)})", f"np.meshgrid(b, x)[{r.randint(0, 1)}]", f"np.indices((2, 3))[{r.randint(0, 1)}]", f"np.fromfunction(lambda i, j: i * 2 + j, (2, {r.randint(1, 4)}))", f"np.repeat({r.choice('abi')}, {r.randint(0, 3)}, axis=0)", f"np.tile({r.choice('abi')}, {r.choice(['2', '(2, 1)', '(1, 2)', '(2, 2)'])})", f"np.ones(({r.randint(1, 3)}, 2), dtype={r.choice(TYPES)})", "np.array([[1, 2.5], [3, 4]])", "np.logspace(0, 3, 4)~", "np.geomspace(1, 1000, 4)~"]); ap = "~" if e.endswith("~") else ""; e = e.rstrip("~")
    elif how == "shape": x = A(NAMES); n = np.ndim(eval(x, env)); e = r.choice([f"{x}.reshape(-1)", f"{x}.reshape(({r.choice(['-1, 2', '2, -1', '3, -1', '-1, 1', '1, -1', '4, 3', '2, 2, 3'])}))", f"{x}.ravel()", f"{x}.flatten()", f"np.transpose({x})", f"np.swapaxes({x}, 0, -1)", f"np.moveaxis({x}, 0, -1)", f"np.expand_dims({x}, {r.randint(0, n)})", f"np.squeeze(c, axis=1)", f"np.concatenate([{x}, {x}], axis={r.randrange(-n, n) if n else 0})", f"np.stack([{x}, {x}], axis={r.randint(0, n)})", f"np.vstack([{x}, {x}])", f"np.hstack([{x}, {x}])", f"np.dstack([{x}, {x}])", f"np.column_stack([{x}, {x}])", f"np.roll({x}, {r.randint(-3, 5)}, axis={g.axis(x)})", f"np.rot90({x}, {r.randint(-1, 3)})", f"np.flipud({x})", f"np.fliplr({x})", f"np.split({x}, {r.choice([1, 2, 3])}, axis={r.randrange(-n, n) if n else 0})[-1]", f"np.array_split({x}, 3)[1]", f"np.pad({x}, {r.choice(['1', '2', '(1, 0)'])}{r.choice(['', ', mode=' + chr(34) + 'edge' + chr(34), ', constant_values=3', ', mode=' + chr(34) + 'reflect' + chr(34)])})", f"np.append({x}, {x})", f"np.insert(b, {r.randint(0, 4)}, 9.0)", f"np.delete({x}, {r.randint(0, 2)}, axis={r.randrange(0, n) if n else 0})", f"np.broadcast_to(b, (3, 4))", f"np.tril({x})", f"np.triu({x}, 1)", f"np.trace({x})", f"np.diagonal({x})", f"np.repeat({x}, 2)", f"np.atleast_2d({x})", f"np.resize({x}, (3, 5))"])
    elif how == "search": x = A(FLOAT + INT); l = r.choice(["x", "y", "b", "n", "t"]); e = r.choice([f"np.where({x} > {g.num()}, {x}, {g.num()})", f"np.where({x} > 1)[0]", f"np.nonzero({x})[-1]", f"np.argwhere({x} > 1)", f"np.unique({x})", f"np.unique(y, return_counts=True)[1]", f"np.unique(y, return_index=True)[1]", f"np.unique(y, return_inverse=True)[1]", f"np.searchsorted(np.sort({l}), {r.choice(['2.5', '3', 'b', '[1, 5]'])}{r.choice(['', ', side=' + chr(34) + 'right' + chr(34)])})", f"np.flatnonzero({x})", f"np.clip({x}, {r.choice(['-1', '0', '0.5'])}, {r.choice(['1', '2', '3.5'])})", f"np.isin({x}, [1, 2, 3])", f"np.bincount(p{r.choice(['', ', minlength=6', ', weights=x[:6]'])})", f"np.digitize(x, np.sort(b))", f"np.histogram({l}, bins={r.randint(1, 5)})[{r.randint(0, 1)}]", f"np.interp(b, np.sort(x), x)", f"np.percentile({x}, {r.choice(['50', '10', '33.3', '[25, 75]'])})", f"np.quantile({x}, {r.choice(['0.5', '0.9', '[0.1, 0.5]'])}, axis=0)", f"np.partition(x, 3)[3]", f"np.argpartition(x, 2)[2]", f"np.lexsort((y, y[::-1]))", f"np.intersect1d(p, y)", f"np.union1d(p, y)", f"np.setdiff1d(y, p)", f"np.setxor1d(p, y)", f"np.isclose({x}, 1.0)", f"np.allclose({x}, {x})", f"np.array_equal({x}, {x})", f"np.nan_to_num({x})", f"np.round({x}, {r.randint(-2, 3)})", f"np.select([{x} > 1, {x} < 0], [{x}, -{x}], 7)", f"np.extract(k, a)", f"np.count_nonzero({x})", f"np.trapezoid({l})", f"np.convolve(x, b{r.choice(['', ', mode=' + chr(34) + 'same' + chr(34), ', mode=' + chr(34) + 'valid' + chr(34)])})", f"np.correlate(x, b)", f"np.cov(a)", f"np.corrcoef(a)", f"np.polyval([1.0, -2.0, 3.0], {x})", f"np.cross(r, r[::-1])", f"np.ptp({x})"]); ap = "~" if re.search("percent|quant|convol|correl|cov|corrc|interp|trapez|polyval|cross|histogram", e) else ""
    elif how == "linalg": ap = "~"; e = r.choice(["a @ a.T", "a.T @ a", "a @ b", "b @ b", "d @ b", "d @ d.transpose(0, 2, 1)", "i @ i.T", "np.dot(a, b)", "np.dot(i, i.T)", "np.inner(a, a)", "np.outer(b, x)", "np.vdot(b, b)", "np.matmul(e, e.T)", "np.linalg.inv(r)", "np.linalg.det(r)", "np.linalg.solve(r, r[0])", "np.linalg.solve(r, r.T)", "np.linalg.norm(a)", f"np.linalg.norm(a, axis={g.r.randint(0, 1)})", f"np.linalg.norm(b, {g.r.choice(['1', '2', '3', 'np.inf', '0'])})", "np.linalg.eigvalsh(r)", "np.linalg.svd(a)[1]", "np.linalg.matrix_rank(a)", "np.linalg.matrix_power(r, 3)", "np.linalg.cholesky(r)", "np.linalg.pinv(a)", "np.linalg.lstsq(a, c[:, 0])[0]", "np.abs(np.linalg.qr(r)[1])", "np.linalg.slogdet(r)[1]", "np.einsum('ij,j->i', a, b)", "np.einsum('ij,kj->ik', a, a)", "np.einsum('ijk->kj', d)", "np.tensordot(d, b, axes=1)", "np.kron(r, r[:2, :2])", "np.trace(r)", "np.linalg.cond(r)", "np.linalg.eigvals(r).real.max()", "z @ z.T", "np.linalg.inv(r + np.complex128(0.0, 1.0))"])
    elif how == "fft": ap = "~"; m = r.choice(["fft", "ifft", "rfft", "fft2", "ihfft", "fftshift", "fftn"]); x = A("abdxzti" if m not in ("rfft", "ihfft") else "abdxi"); e = r.choice([f"np.fft.{m}({x})", f"np.fft.irfft(np.fft.rfft({A('abdx')}))", f"np.fft.fftfreq({r.randint(1, 9)}, 0.1)", f"np.fft.rfftfreq({r.randint(1, 9)})"])
    else: raise SystemExit("unknown group " + how)
    return (None, None, e, ap)
ALL = ["unary", "binary", "ops", "ops", "reduce", "reduce", "running", "index", "index", "assign", "types", "print", "make", "shape", "search", "linalg", "fft"]; GROUPS = ALL
def program(seed, n):
    g = G(seed); out = []; tries = 0
    while len(out) < n and tries < 40 * n:
        tries += 1
        try:
            first, change, e, ap = expression(g); q = len(out); loc = dict(env)
            if first: first, change = first.format(q), change.format(q); e = e.format(q); exec(first, loc); exec(change, loc)
            v = eval(e, loc)
            if ap != "P" and (isinstance(v, (list, tuple, dict, str)) or v is None): continue
            if ap != "P" and np.asarray(v).dtype in (object, np.float16, np.complex64): continue
            if ap != "P" and np.asarray(v).size > 4000: continue
        except Exception: continue
        f = "text" if ap == "P" else "show"; body = f'{f}("{q}{ap if ap == "~" else ""}", {e})'
        out.append((f"{first}\ntry:\n    {change}\n    {body}" if first else f"try: {body}") + f'\nexcept Exception as err: print("{q}", type(err).__name__, err)')
    return out
num = re.compile(r"[-+]?(?:\d+\.?\d*(?:e[-+]?\d+)?|nan|inf)j?")
def alike(x, y):
    x, y = (l.replace("(", " ").replace(")", " ") for l in (x, y)); p, q = num.findall(x), num.findall(y)
    if len(p) != len(q) or num.sub("#", x) != num.sub("#", y): return False
    tol = 3e-5 if "float32" in x or "complex64" in x else 2e-11; big = max([1.0] + [abs(float(v.strip("j"))) for v in p if "nan" not in v and "inf" not in v])
    for u, v in zip(p, q):
        s, w = float(u.strip("j")), float(v.strip("j"))
        if not (s == w or s != s and w != w or abs(s - w) <= tol * max(abs(s), 1e-3 * big, 1e-6)): return False
    return True
def run(seed, n):
    st = program(seed, n); refused = []; b = f"{W}/n{seed}"; e2 = dict(os.environ, CYPRA_THREADS="2")
    for _ in range(60):
        src = HEAD; at = []
        for s in st: at.append(src.count("\n") + 1); src += s + "\n"
        open(b + ".cyp", "w", newline="\n").write(src)
        c = subprocess.run([CYPRA, "check", b + ".cyp"], capture_output=True, text=True, errors="replace", env=e2, timeout=300); log = c.stdout + c.stderr
        if c.returncode == 0: break
        m = re.findall(rf"n{seed}\.cyp:(\d+):", log)
        if not m: return seed, len(st), [("no place of the program in the message", log[:300] + " ... " + log[-900:])], refused, 0
        k = max(q for q in range(len(at)) if at[q] <= int(m[-1])) if int(m[-1]) >= at[0] else None
        if k is None: return seed, len(st), [("HEAD", log[:600])], refused, 0
        msg = [l for l in log.splitlines() if "error" in l][:1]; refused.append((st[k], (msg or [log[:200]])[0][-230:])); del st[k]
    c = subprocess.run([CYPRA, "build", b + ".cyp", "-o", b + ".exe"], capture_output=True, text=True, errors="replace", env=e2, timeout=600)
    if c.returncode: return seed, len(st), [("BUILD", (c.stdout + c.stderr)[:700])], refused, 0
    w = subprocess.run([sys.executable, "-W", "ignore", b + ".cyp"], capture_output=True, text=True); g = subprocess.run([b + ".exe"], capture_output=True, text=True, errors="replace", env=e2, timeout=120)
    p, q = w.stdout.splitlines(), g.stdout.splitlines(); bad = []; close = 0
    for i in range(len(st)):
        x, y = p[i] if i < len(p) else "<end>", q[i] if i < len(q) else "<end> " + g.stderr[-300:]
        if x == y or x.replace(" () uint64 ", " () int64 ") == y: continue
        if x.split(" ")[0].endswith("~") and alike(x, y): close += 1; continue
        bad.append((st[i], x, y))
    if not bad:
        for ext in (".exe", ".cyp"):
            try: os.remove(b + ext)
            except OSError: pass
    return seed, len(st), bad, refused, close
def main():
    global GROUPS
    v = sys.argv[2:]; J = 1
    if "-j" in v: k = v.index("-j"); J = int(v[k + 1]); del v[k:k + 2]
    if "-g" in v: k = v.index("-g"); GROUPS = v[k + 1].split(","); del v[k:k + 2]
    lo, hi = int(v[0]), int(v[1]); n = int(v[2]) if len(v) > 2 else 40; total = wrong = near = 0; ref = {}; t0 = time.time()
    with ThreadPoolExecutor(J) as ex:
        for seed, m, bad, refused, close in ex.map(lambda s: run(s, n), range(lo, hi)):
            total += m; wrong += len(bad); near += close
            for s, *rest in bad:
                print(f"--- seed {seed}: " + re.sub(r"\nexcept .*", "", s).replace("\n", " ; ")[:260])
                for l, x in zip(("numpy", "cypra "), rest): print(f"    {l} {x[:330]}")
            for s, m2 in refused: ref.setdefault(re.sub(r"\d+", "9", re.sub(r"^.*?error: ", "", m2)), []).append(re.sub(r"\nexcept .*", "", s).replace("\n", " ; "))
            sys.stdout.flush()
    print(f"==== statements {total}, different {wrong}, equal within rounding {near}, refused {sum(map(len, ref.values()))}, {time.time() - t0:.0f} s")
    for m, l in sorted(ref.items(), key=lambda x: -len(x[1]))[:int(os.environ.get("REFUSED", "60"))]: print(f"REFUSED {len(l)}x {m[:200]}\n      {l[0][:200]}")
    return wrong > 0
if __name__ == "__main__":
    try: bad = main()
    finally: import shutil; shutil.rmtree(W, ignore_errors=True)
    sys.exit(bad)
