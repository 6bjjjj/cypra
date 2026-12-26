# Sums of products over chosen dimensions: einsum(), tensordot() and relatives. The operands are described by lists of labels, one per
# dimension; two operands at a time are brought into the form (common, own, summed) x (common, summed, own) and multiplied as matrices.

from _np_core import *
from _np_kernel import *
from _np_matrix import matrix_product

struct _Term[T]:
    d: list[T]
    o: int
    size: list[int]
    step: list[int]
    labels: list[int]

_DOTS = 1000                    # labels from here on stand for "...", the last dimension of it is _DOTS

def _terms(xs, z):
    # the operands with elements of one type; a tuple when their types differ
    if isinstance(xs, vartuple): return [_term(x, z) for x in xs]
    elif isinstance(xs, tuple):
        first = [_term(xs[0], z)]
        rest = xs[1:]
        if isinstance(rest, ((),)): return first
        else: return first + _terms(rest, z)
    else: return [_term(x, z) for x in xs]
def _term(x, z):
    a = as_type(z, asarray(x))
    return _Term(a._d, a._o, ints(a.shape), ints(a._s), [0][:0])
def _type_of(xs):
    if isinstance(xs, tuple) and not isinstance(xs, vartuple):
        a = asarray(xs[0])
        rest = xs[1:]
        if isinstance(rest, ((),)): return _summed(zero_of(a._d))
        else: return _summed(common(zero_of(a._d), _type_of(rest)))
    else:
        a = asarray(xs[0])
        return _summed(zero_of(a._d))
def _summed(z):
    if isinstance(z, bool): return 0
    else: return z

def _read_labels(text: str, ndim: int, number: int) -> list[int]:
    dots = text.find("...")
    letters = text.replace("...", "", 1)
    for c in letters:
        if not c.isalpha(): raise ValueError(f"invalid subscript '{c}' in einstein sum subscripts string, subscripts must be letters")
    extra = ndim - len(letters)
    if extra < 0: raise ValueError(f"einstein sum subscripts string contains too many subscripts for operand {number}")
    if extra > 0 and dots < 0: raise ValueError("operand has more dimensions than subscripts given in einstein sum, but no '...' ellipsis provided to broadcast the extra dimensions.")
    out = [ord(c) for c in (letters[:dots] if dots >= 0 else letters)]
    if dots >= 0:
        for k in range(extra): out.append(_DOTS + extra - 1 - k)
        out.extend([ord(c) for c in letters[dots:]])
    return out

# A label that occurs twice in one operand means its diagonal.
def _diagonals(t):
    labels: list[int] = []
    size: list[int] = []
    step: list[int] = []
    for i, l in enumerate(t.labels):
        if l in labels:
            k = labels.index(l)
            if size[k] != t.size[i]: raise ValueError(f"dimensions in single operand for collapsing index '{chr(l)}' don't match ({size[k]} != {t.size[i]})")
            step[k] += t.step[i]
        else:
            labels.append(l)
            size.append(t.size[i])
            step.append(t.step[i])
    return _Term(t.d, t.o, size, step, labels)

# The elements of t in the order of the labels, without gaps; labels that t does not have are not mentioned
def _packed(t, order: list[int]):
    size = [t.size[t.labels.index(l)] for l in order]
    step = [t.step[t.labels.index(l)] for l in order]
    n = 1
    for k in size: n *= k
    out = new(n, zero_of(t.d))
    if n > 0: _pack(out, 0, t.d, t.o, size, step, 0)
    return out
def _pack(out, o: int, x, p: int, size: list[int], step: list[int], k: int) -> int:
    if k == len(size):
        out[o] = x[p]
        return o + 1
    n, s = size[k], step[k]
    if k == len(size) - 1:
        copy_row(out, o, 1, x, p, s, n)
        return o + n
    for i in range(n): o = _pack(out, o, x, p + i * s, size, step, k + 1)
    return o
def _total(size: dict[int, int], labels: list[int]) -> int:
    n = 1
    for l in labels: n *= size[l]
    return n
def _plain(d, labels: list[int], size: dict[int, int]):
    # a term for elements that lie one after another
    n = [size[l] for l in labels]
    step = [1] * len(n)
    for k in range(len(n) - 2, -1, -1): step[k] = step[k + 1] * n[k + 1]
    return _Term(d, 0, n, step, labels)

# Sums over the labels of t that are not in `keep`
def _sum_out(t, keep: list[int], size: dict[int, int]):
    gone = [l for l in t.labels if l not in keep]
    if not gone: return t
    kept = [l for l in t.labels if l in keep]
    x = _packed(t, kept + gone)
    z = zero_of(t.d)
    n = _total(size, kept)
    m = _total(size, gone)
    out = new(n, z)
    for i in range(n): out[i] = sum_row(z, x, i * m, 1, m)
    return _plain(out, kept, size)

# The product of two operands, summed over what is not in `keep`
def _product(a0, b0, keep: list[int], size: dict[int, int]):
    a = _sum_out(a0, keep + b0.labels, size)
    b = _sum_out(b0, keep + a0.labels, size)
    both = [l for l in a.labels if l in b.labels and l in keep]
    gone = [l for l in a.labels if l in b.labels and l not in keep]
    own_a = [l for l in a.labels if l not in b.labels]
    own_b = [l for l in b.labels if l not in a.labels]
    z = zero_of(a.d)
    x = _packed(a, both + own_a + gone)
    y = _packed(b, both + gone + own_b)
    c, n, m, k = _total(size, both), _total(size, own_a), _total(size, own_b), _total(size, gone)
    out = new(c * n * m, z)
    if n == 1 and m == 1 and k == 1:
        for i in range(c): out[i] = apply(Mul(), z, x[i], y[i])
    elif k == 1 and n * m > 0:
        # an outer product for every common index
        for i in range(c):
            for p in range(n):
                v = x[i * n + p]
                o = (i * n + p) * m
                for q in range(m): out[o + q] = apply(Mul(), z, v, y[i * m + q])
    elif k > 0:
        for i in range(c):
            if n == 1 and m == 1: out[i] = dot_row(z, x, i * k, 1, y, i * k, 1, k)
            else: matrix_product(z, out, i * n * m, m, x, i * n * k, k, 1, y, i * k * m, m, 1, n, k, m)
    return _plain(out, both + own_a + own_b, size)

def _contract(terms, result: list[int], proto):
    size: dict[int, int] = {}
    for t in terms:
        for l, n in zip(t.labels, t.size):
            old = size.get(l, 1)
            if old != n and old != 1 and n != 1: raise ValueError(f"operands could not be broadcast together: the dimension {repr(chr(l)) if l < _DOTS else 'of ...'} has the sizes {old} and {n}")
            size[l] = max(old, n) if n != 0 and old != 0 else 0
    for l in result:
        if l not in size: raise ValueError(f"einstein sum subscripts string included output subscript '{chr(l)}' which never appeared in an input")
    for i in range(len(terms)):
        t = _diagonals(terms[i])
        # a dimension of size 1 is repeated
        for k in range(len(t.labels)):
            if t.size[k] == 1 and size[t.labels[k]] != 1:
                t.size[k] = size[t.labels[k]]
                t.step[k] = 0
        terms[i] = t
    cur = terms[0]
    for i in range(1, len(terms)):
        keep = result[:]
        for t in terms[i + 1:]: keep.extend(t.labels)
        cur = _product(cur, terms[i], keep, size)
    cur = _sum_out(cur, result, size)
    d = _packed(cur, result)
    if isinstance(proto, ((),)): return d[0]
    else: return fresh(d, as_tuple([size[l] for l in result], proto, 0))
def as_tuple(xs: list[int], proto, k: int):
    if isinstance(proto, ((),)): return ()
    else: return (xs[k],) + as_tuple(xs, proto[1:], k + 1)

# np.einsum("ij,jk->ik", a, b). The subscripts have to be a literal text, because they decide the number of dimensions of the result.
def einsum(subscripts: Literal, *operands, out=None, optimize=None):
    _count(*operands)
    if not __known(subscripts) or not isinstance(subscripts, str): __error("the subscripts of einsum() have to be a literal text in the call, because they decide the number of dimensions of the result")
    elif " " in subscripts: return into(_einsum(subscripts.replace(" ", ""), operands), out)
    else: return into(_einsum(subscripts, operands), out)
def _count(*xs) -> int: return len(xs)
def _einsum(s: Literal, operands):
    if "->" in s: return _einsum_to(s[:s.find("->")], s[s.find("->") + 2:], operands)
    elif "..." in s: return _einsum_to(s, "..." + __once(s.replace("...", "")), operands)
    else: return _einsum_to(s, __once(s), operands)
def _einsum_to(inputs: Literal, output: Literal, operands):
    parts = inputs.split(",")
    terms = _terms(operands, _type_of(operands))
    if len(parts) > len(terms): raise ValueError("more operands provided to einstein sum function than specified in the subscripts string" if len(parts) < len(terms) else "fewer operands provided to einstein sum function than specified in the subscripts string")
    if len(parts) < len(terms): raise ValueError("more operands provided to einstein sum function than specified in the subscripts string")
    most = 0
    for i, t in enumerate(terms):
        t.labels = _read_labels(parts[i], len(t.size), i)
        most = max(most, sum([1 for l in t.labels if l >= _DOTS]))
        terms[i] = t
    letters = output.replace("...", "")
    for c in letters:
        if letters.count(c) > 1: raise ValueError(f"einstein sum subscripts string includes output subscript '{c}' multiple times")
    if "..." in output:
        dots = output.find("...")
        result = [ord(c) for c in output[:dots]] + [_DOTS + most - 1 - k for k in range(most)] + [ord(c) for c in output[dots + 3:]]
        return _contract(terms, result, _letters_shape(len(output.replace("...", ""))) + _dots_shape(inputs, operands))
    else: return _contract(terms, [ord(c) for c in output], _letters_shape(len(output)))
def _letters_shape(n: Literal):
    if n == 0: return ()
    else: return (0,) + _letters_shape(n - 1)
# As many dimensions as "..." stands for in the first operand that has it
def _dots_shape(inputs: Literal, operands):
    if "," in inputs:
        if "..." in inputs[:inputs.find(",")]: return _without_letters(_shape_of_operand(operands, 0), len(inputs[:inputs.find(",")].replace("...", "")))
        else: return _dots_shape(inputs[inputs.find(",") + 1:], _others(operands))
    else: return _without_letters(_shape_of_operand(operands, 0), len(inputs.replace("...", "")))
def _shape_of_operand(xs, k: Literal): return asarray(xs[k]).shape
def _others(xs): return xs[1:]
def _without_letters(s, n: Literal):
    if n == 0: return s
    else: return _without_letters(s[1:], n - 1)

# Sums of products over the axes that are given for a and for b: a number of axes, or a pair of axes or of lists of them
def tensordot(a, b, axes: Literal = 2):
    x, y = asarray(a), asarray(b)
    if not __known(axes): __error("write the axes of tensordot() as numbers in the call, because they decide the number of dimensions of the result")
    elif isinstance(axes, int):
        n = axes
        return _tensordot(x, y, [x.ndim - n + i for i in range(n)], list(range(n)), axes)
    elif isinstance(axes[0], int): return _tensordot(x, y, [axis_of(axes[0], x.ndim)], [axis_of(axes[1], y.ndim)], 1)
    else: return _tensordot(x, y, [axis_of(k, x.ndim) for k in axes[0]], [axis_of(k, y.ndim) for k in axes[1]], len(axes[0]))
def _tensordot(a, b, at_a: list[int], at_b: list[int], n: Literal):
    if len(at_a) != len(at_b): raise ValueError("shape-mismatch for sum")
    z = common(zero_of(a._d), zero_of(b._d))
    s, t = _term(a, z), _term(b, z)
    for i, j in zip(at_a, at_b):
        if s.size[i] != t.size[j]: raise ValueError("shape-mismatch for sum")
    s.labels = list(range(len(s.size)))
    t.labels = [at_a[at_b.index(k)] if k in at_b else 100 + k for k in range(len(t.size))]
    result = [l for l in s.labels if l not in at_a] + [l for l in t.labels if l >= 100]
    return _contract([s, t], result, _without_letters(a.shape, n) + _without_letters(b.shape, n))

# Products of the last dimension of both, of matrices with vectors and of vectors with matrices, for any dimensions in front
def vecdot(x1, x2, axis: int = -1): return reduce(Sum(), binary(Mul(), conj(x1), asarray(x2)), axis)
def matvec(x1, x2):
    a, b = asarray(x1), asarray(x2)
    return squeeze(matmul(a, b.reshape(b.shape + (1,))), -1)
def vecmat(x1, x2):
    a, b = asarray(conj(x1)), asarray(x2)
    r = matmul(expand_dims(a, a.ndim - 1), b)
    return squeeze(r, -2)
