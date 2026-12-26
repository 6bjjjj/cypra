# Arrays as text for numpy.cyp: the rules of numpy's arrayprint.py for float, int, bool and complex elements.
# An array is given as a list, the position of its first element, and lists with its shape and the distances of its elements.

from _np_kernel import complex128

# set by set_printoptions
precision = 8
threshold = 1000
edgeitems = 3
linewidth = 75
suppress = False
nanstr = "nan"
infstr = "inf"
def set_options(precision_, threshold_, edgeitems_, linewidth_, suppress_):
    global precision, threshold, edgeitems, linewidth, suppress
    precision = precision_
    threshold = threshold_
    edgeitems = edgeitems_
    linewidth = linewidth_
    suppress = suppress_

def options() -> (int, int, int, int, bool): return (precision, threshold, edgeitems, linewidth, suppress)
# with np.printoptions(precision=2): the options hold inside of the block
class printoptions:
    _old: (int, int, int, int, bool)
    def __init__(self, precision: int? = None, threshold: int? = None, edgeitems: int? = None, linewidth: int? = None, suppress: bool? = None):
        o = options()
        self._old = o
        set_options(precision ?? o[0], threshold ?? o[1], edgeitems ?? o[2], linewidth ?? o[3], suppress ?? o[4])
    def __enter__(self): pass
    def __exit__(self):
        o = self._old
        set_options(o[0], o[1], o[2], o[3], o[4])

# How the numbers of one array are written
struct Form:
    exp: bool = False       # 1.5e+10
    left: int = 0           # characters before and after the decimal point
    right: int = 0
    digits: int = 0         # exponential form: digits after the point, digits of the exponent
    exp_size: int = 0
    plus: bool = False
    # of the imaginary parts
    im_exp: bool = False
    im_left: int = 0
    im_right: int = 0
    im_digits: int = 0
    im_exp_size: int = 0

# A float with its shortest text; for f32 that text has fewer digits than the same number as a float
struct Number:
    x: float
    s: str
def number(x) -> Number: return Number(float(x), str(x))
# The digits after the point that numpy shows: the shortest ones that identify the number, or `digits` rounded ones
def _fraction(v: Number, digits: int) -> (str, str):
    x = v.x
    s = v.s
    if "e" in s:
        # numbers from 1e16 on are whole, small ones have too many digits
        s = f"{x:.0f}.0" if abs(x) >= 1.0 else f"{x:.{min(_places(s), 1100)}f}"
    whole, _, frac = s.partition(".")
    if len(frac) > digits: whole, _, frac = f"{x:.{digits}f}".partition(".")
    return (whole, frac.rstrip("0"))
# Digits after the point of a number like 1.25e-07 in positional form
def _places(s: str) -> int:
    m, _, e = s.partition("e")
    return len(m.partition(".")[2]) - int(e)
def _scientific(v: Number, digits: int) -> (str, str, str):
    m, _, e = v.s.partition("e")
    if e: frac = m.partition(".")[2]
    else:
        a, _, b = m.lstrip("-").partition(".")
        frac = (a + b).strip("0")[1:]
    if len(frac) <= digits: digits = len(frac)
    m, _, e = f"{v.x:.{digits}e}".partition("e")
    whole, _, frac = m.partition(".")
    return (whole, frac.rstrip("0"), e)

def float_form(xs: list[Number], most: float, plus: bool = False) -> Form:
    f = Form(plus=plus)
    good = [v for v in xs if v.x - v.x == 0.0]
    sizes = [abs(v.x) for v in good if v.x != 0.0]
    if sizes:
        high, low = max(sizes), min(sizes)
        f.exp = high >= most or (not suppress and (low < 0.0001 or high / low > 1000.0))
    if not good: f.right = 0
    elif f.exp:
        for v in good:
            whole, frac, e = _scientific(v, precision)
            if plus and whole[0] != "-": whole = "+" + whole
            f.left = max(f.left, len(whole))
            f.digits = max(f.digits, len(frac))
            f.exp_size = max(f.exp_size, len(e) - 1)
        f.right = f.exp_size + 2 + f.digits
    else:
        for v in good:
            whole, frac = _fraction(v, precision)
            if plus and whole[0] != "-": whole = "+" + whole
            f.left = max(f.left, len(whole))
            f.right = max(f.right, len(frac))
    if len(good) < len(xs):
        minus = plus or any([v.x < 0.0 and v.x - v.x != 0.0 for v in xs])
        f.left = max(f.left, max(len(nanstr), len(infstr) + (1 if minus else 0)) - f.right - 1)
    return f
def float_cell(f: Form, v: Number) -> str:
    x = v.x
    if x - x != 0.0:
        s = nanstr if x != x else infstr if x > 0.0 else "-" + infstr
        if f.plus and not x < 0.0: s = "+" + s
        return s.rjust(f.left + f.right + 1)
    if f.exp:
        m, _, e = f"{x:.{f.digits}e}".partition("e")
        whole, _, frac = m.partition(".")
        if f.plus and whole[0] != "-": whole = "+" + whole
        return f"{whole.rjust(f.left)}.{frac}e{e[0]}{e[1:].zfill(f.exp_size)}"
    whole, frac = _fraction(v, precision)
    if f.plus and whole[0] != "-": whole = "+" + whole
    return f"{whole.rjust(f.left)}.{frac.ljust(f.right)}"

def form(xs, scalar: bool) -> Form:
    if isinstance(xs, list[bool]): return Form(left=0 if scalar else 5)
    elif isinstance(xs, list[float]): return float_form([number(x) for x in xs], 1e8)
    elif isinstance(xs, list[f32]): return float_form([number(x) for x in xs], 1e6)
    elif isinstance(xs, list[complex128]):
        a = float_form([number(x.real) for x in xs], 1e8)
        b = float_form([number(x.imag) for x in xs], 1e8, True)
        return Form(a.exp, a.left, a.right, a.digits, a.exp_size, False, b.exp, b.left, b.right, b.digits, b.exp_size)
    else: return Form(left=max([len(str(x)) for x in xs], default=0))
def cell(f: Form, x) -> str:
    if isinstance(x, (float, f32)): return float_cell(f, number(x))
    elif isinstance(x, complex128):
        im = float_cell(Form(f.im_exp, f.im_left, f.im_right, f.im_digits, f.im_exp_size, True), number(x.imag))
        n = len(im.rstrip())
        return float_cell(f, number(x.real)) + im[:n] + "j" + im[n:]
    else: return str(x).rjust(f.left)

# The elements that are shown
def _shown(xs, p: int, shape: list[int], strides: list[int], axis: int, short: bool, out):
    if axis == len(shape):
        out.append(xs[p])
        return
    n = shape[axis]
    cut = short and n > 2 * edgeitems
    for i in range(n):
        if cut and i >= edgeitems and i < n - edgeitems: continue
        _shown(xs, p + i * strides[axis], shape, strides, axis + 1, short, out)

struct Writer:
    f: Form
    sep: str
    short: bool
    shape: list[int]
    strides: list[int]
    def write(self, xs, p: int, axis: int, indent: str, width: int) -> str:
        left = len(self.shape) - axis
        if left == 0: return cell(self.f, xs[p])
        n = self.shape[axis]
        step = self.strides[axis]
        cut = self.short and n > 2 * edgeitems
        order = [*range(edgeitems), -1, *range(n - edgeitems, n)] if cut else list(range(n))
        out: list[str] = []
        if left == 1:
            line = indent
            limit = width - max(len(self.sep.rstrip()), 1)
            for k, i in enumerate(order):
                word = "..." if i < 0 else cell(self.f, xs[p + i * step])
                if len(line) + len(word) > limit and len(line) > len(indent):
                    out.append(line.rstrip() + "\n")
                    line = indent
                line += word
                if k < len(order) - 1: line += self.sep
            out.append(line)
        else:
            between = self.sep.rstrip() + "\n" * (left - 1)
            for k, i in enumerate(order):
                if k: out.append(between)
                out.append(indent)
                out.append("..." if i < 0 else self.write(xs, p + i * step, axis + 1, indent + " ", width - 1))
        return "[" + "".join(out)[len(indent):] + "]"

def text(xs, p: int, shape: list[int], strides: list[int], sep: str, prefix: str, suffix: str) -> str:
    size = 1
    for n in shape: size *= n
    if size == 0: return "[]"
    short = size > threshold
    some = xs[:0]
    _shown(xs, p, shape, strides, 0, short, some)
    return Writer(form(some, not shape), sep, short, shape, strides).write(xs, p, 0, " " + " " * len(prefix), linewidth - len(suffix))
