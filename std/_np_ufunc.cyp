# np.add, np.exp and so on for numpy.cyp: objects that are called like functions of elements and have the methods of numpy's
# ufuncs. np.add.reduce(a), np.multiply.accumulate(a), np.add.at(a, places, b), np.maximum.outer(x, y), np.exp(x, out=y),
# np.divide(a, b, out=np.zeros(3), where=b != 0). Without `out`, elements that `where` leaves out are 0.

from _np_core import *
from _np_kernel import *
from _np_more import stack

def _name(op) -> str:
    # Shl is numpy's left_shift, IsNan is isnan
    names = {"Add": "add", "Sub": "subtract", "Mul": "multiply", "Div": "divide", "FloorDiv": "floor_divide", "Mod": "remainder", "Fmod": "fmod", "Pow": "power", "Max": "maximum", "Min": "minimum",
             "Atan2": "arctan2", "And": "bitwise_and", "Or": "bitwise_or", "Xor": "bitwise_xor", "Shl": "left_shift", "Shr": "right_shift", "Lt": "less", "Le": "less_equal", "Gt": "greater", "Ge": "greater_equal",
             "Eq": "equal", "Ne": "not_equal", "LogicalAnd": "logical_and", "LogicalOr": "logical_or", "LogicalXor": "logical_xor", "LogicalNot": "logical_not", "Neg": "negative", "Abs": "absolute",
             "Asin": "arcsin", "Acos": "arccos", "Atan": "arctan", "Asinh": "arcsinh", "Acosh": "arccosh", "Atanh": "arctanh"}
    return names.get(type(op), type(op).lower())
# The result of a call with its options
def _out(op, r, out=None, mask=None):
    if out is None:
        if mask is None: return r
        else:
            x = asarray(r)
            return where(broadcast_to(as_type(False, asarray(mask)), broadcast(asarray(mask).shape, x.shape)), x, zero_of(x._d))
    else: return into(r, out, _name(op), mask)
def _typed(x, dtype: Literal = None):
    if dtype is None: return x
    elif isinstance(x, (ndarray, list, tuple)): return asarray(x).astype(dtype)
    else: return cast(zero_by(dtype), x)

# Functions of one value
struct Unary[Op]:
    _op: Op
    def __call__(self, x, out=None, where=None, dtype: Literal = None): return _out(self._op, unary(self._op, _typed(x, dtype)), out, where)
    # a[indices] = f(a[indices]), once for every time that a place is mentioned
    def at(self, a, indices):
        op = self._op
        z = zero_of(a._d)
        alike = same(z, result1(op, operand1(op, z)))
        if not isinstance(alike, Yes): __error("the results do not fit into the elements of the array")
        else:
            for p in _targets(a, indices)[0]: a._d[p] = apply1(op, z, a._d[p])
    @property
    def nin(self) -> int: return 1
    @property
    def nout(self) -> int: return 1
    @property
    def __name__(self) -> str: return _name(self._op)
    def __repr__(self) -> str: return f"<ufunc '{_name(self._op)}'>"

# Functions of two values
struct Binary[Op]:
    _op: Op
    def __call__(self, a, b, out=None, where=None, dtype: Literal = None):
        op = self._op
        if isinstance(op, Pow): return _out(op, to_power(_typed(a, dtype), _typed(b, dtype)), out, where)
        else: return _out(op, binary(op, _typed(a, dtype), _typed(b, dtype)), out, where)
    # The elements along an axis, axis=0 unless another one or None for all is given, combined into one
    def reduce(self, a, axis=0, dtype: Literal = None, out=None, keepdims: Literal = False, initial=None, where=None):
        op = self._op
        if isinstance(op, Add): return total(Sum(), a, axis, dtype, out, keepdims, initial, where)
        elif isinstance(op, Mul): return total(Prod(), a, axis, dtype, out, keepdims, initial, where)
        elif isinstance(op, (Max, Min, LogicalOr, LogicalAnd)): return total(op, a, axis, dtype, out, keepdims, initial, where)
        elif where is not None: __error("where= works with the methods reduce of add, multiply, maximum, minimum, logical_or and logical_and")
        else:
            x = converted(asarray(a), dtype)
            r = hold(_folded(op, x, axis), x, axis, keepdims)
            if initial is None: return into(r, out)
            else: return into(binary(op, initial, r), out)
    # What reduce has got after each element
    def accumulate(self, a, axis: int = 0, dtype: Literal = None, out=None): return into(accumulate(self._op, converted(asarray(a), dtype), axis), out)
    # f(x, y) for every pair of elements
    def outer(self, a, b):
        x, y = asarray(a), asarray(b)
        s = x.shape
        t = y.shape
        return binary(self._op, x.reshape(s + ones_like_shape(t)), y)
    # a[indices] = f(a[indices], b); a place that is mentioned several times is changed several times, unlike with a[indices] += b
    def at(self, a, indices, b):
        op = self._op
        z = zero_of(a._d)
        at, shape = _targets(a, indices)
        v = asarray(b)
        zv = zero_of(v._d)
        c = operand(op, common_weak(z, b)) if isinstance(b, (int, float, bool)) else operand(op, common(z, zv))
        alike = same(z, c)
        if not isinstance(alike, Yes): raise UFuncTypeError(f"Cannot cast ufunc '{_name(op)}' output from dtype('{dtype_name(c)}') to dtype('{dtype_name(z)}') with casting rule 'same_kind'")
        else:
            w = as_type(z, v)
            d = a._d
            if v.size == 1 and v.ndim == 0:
                y = w._d[w._o]
                for p in at: d[p] = apply(op, z, d[p], y)
            else:
                values = flat_copy(broadcast_to(w, shape))
                for i in range(len(at)): d[at[i]] = apply(op, z, d[at[i]], values[i])
    # reduce for the pieces that begin at `indices`
    def reduceat(self, a, indices, axis: int = 0):
        x = asarray(a)
        starts = flat_copy(as_type(0, asarray(indices)))
        n = pick(x.shape, axis_of(axis, x.ndim))
        parts = []
        for i in range(len(starts)):
            s = starts[i]
            if s < 0 or s >= n: raise IndexError(f"index {s} out-of-bounds in {_name(self._op)}.reduceat [0, {n})")
            e = starts[i + 1] if i + 1 < len(starts) else n
            parts.append(self.reduce(asarray(take(x, list(range(s, max(e, s + 1))), axis)), axis))
        return asarray(stack(parts, axis_of(axis, x.ndim)))
    @property
    def nin(self) -> int: return 2
    @property
    def nout(self) -> int: return 1
    @property
    def __name__(self) -> str: return _name(self._op)
    def __repr__(self) -> str: return f"<ufunc '{_name(self._op)}'>"

def ones_like_shape(s):
    if isinstance(s, ((),)): return ()
    else: return (1,) + ones_like_shape(s[1:])

# op applied from the first to the last element along an axis, for operations without a loop of their own
def _folded(op, a, axis=None):
    if axis is None: return _folded(op, ravel(a), 0)
    elif isinstance(axis, tuple): __error("this operation is reduced over one axis at a time")
    else:
        k = axis_of(axis, a.ndim)
        s = a.shape
        c = operand(op, zero_of(a._d))
        alike = same(c, result(op, c))
        if not isinstance(alike, Yes): __error("the results of this operation cannot be operands again, so it has no reduce()")
        else:
            x = as_type(c, a)
            n, d = pick(s, k), pick(x._s, k)
            if n == 0: raise ValueError(f"zero-size array to reduction operation {_name(op)} which has no identity")
            if isinstance(s, tuple[int]):
                v = x._d[x._o]
                for i in range(1, n): v = apply(op, c, v, x._d[x._o + i * d])
                return v
            else:
                shape = drop(s, k)
                t = drop(x._s, k)
                so = steps(shape)
                out = new(count(shape), c)
                copy_all(c, out, 0, so, x._d, x._o, t, shape)
                for i in range(1, n): pair_all(op, c, out, 0, so, out, 0, so, x._d, x._o + i * d, t, shape)
                return ndarray(out, 0, shape, so)

# The places in the list of a that a[k] stands for, and the shape of a[k]
def _targets(a, k):
    if isinstance(k, tuple): return targets(a, k)
    else: return targets(a, (k,))
