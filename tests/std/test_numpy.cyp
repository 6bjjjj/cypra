# The expected texts were printed by numpy 2.5 (see also tests at the end that only this library has).
import os
import numpy as np
import numpy.linalg as la
from numpy.linalg import norm
from numpy import testing

class Box:
    w: np.ndarray[float, (int, int)]

# Does x print like this? Shows both texts when not.
def shows(x, want: str) -> bool:
    got = str(x)
    if got != want: print(f"got:\n{got}\nwant:\n{want}")
    return got == want
def error_of(f) -> str:
    try: f()
    except (ValueError, IndexError, TypeError, OverflowError) as e: return e.message
    return "no error"

test "creation":
    b = np.arange(6)
    c = b.reshape(2, 3)
    c[0, 0] = 100
    x, y = np.meshgrid([1, 2, 3], [10, 20])
    assert shows(np.array([1.5, 2, 3]), "[1.5 2.  3. ]")
    assert shows(np.array([[1, 2], [3, 4]]), "[[1 2]\n [3 4]]")
    assert shows(np.array([(1, 2), (3, 4)]), "[[1 2]\n [3 4]]")
    assert shows(np.array([[[1, 2], [3, 4]], [[5, 6], [7, 8]]]).shape, "(2, 2, 2)")
    assert shows(np.zeros((2, 3)), "[[0. 0. 0.]\n [0. 0. 0.]]")
    assert shows(np.full((2, 3), 7), "[[7 7 7]\n [7 7 7]]")
    assert shows(np.zeros(3, dtype=int), "[0 0 0]")
    assert shows(np.ones(3, dtype=bool), "[ True  True  True]")
    assert shows(np.arange(10, 0, -3), "[10  7  4  1]")
    assert shows(np.arange(0, 1, 0.25), "[0.   0.25 0.5  0.75]")
    assert shows(np.arange(5.0), "[0. 1. 2. 3. 4.]")
    assert shows(np.linspace(0, 1, 5), "[0.   0.25 0.5  0.75 1.  ]")
    assert shows(np.linspace(0, 1, 4, endpoint=False), "[0.   0.25 0.5  0.75]")
    assert shows(np.eye(2, 3, 1), "[[0. 1. 0.]\n [0. 0. 1.]]")
    assert shows(np.zeros_like(c), "[[0 0 0]\n [0 0 0]]")
    assert shows(np.full_like(c, 9), "[[9 9 9]\n [9 9 9]]")
    assert shows(b, "[100   1   2   3   4   5]")
    assert shows(np.diag(np.array([1, 2])), "[[1 0]\n [0 2]]")
    assert shows(np.tril(np.ones((3, 3))), "[[1. 0. 0.]\n [1. 1. 0.]\n [1. 1. 1.]]")
    assert shows(y, "[[10 10 10]\n [20 20 20]]")
    assert shows(np.geomspace(1, 1000, 4), "[   1.   10.  100. 1000.]")
    assert shows(np.fromfunction(lambda i, j: i + j, (2, 3)), "[[0. 1. 2.]\n [1. 2. 3.]]")
    assert shows(np.array([1.7, -2.7]).astype(int), "[ 1 -2]")
    assert shows(np.array([1.5, 2], dtype=np.float32) * 2, "[3. 4.]")
    assert shows(np.array([200, 100], dtype=np.uint8) + np.array([100, 100], dtype=np.uint8), "[ 44 200]")
    assert shows((c.ndim, c.size, c.strides, len(c), str(c.dtype), c.dtype == int), "(2, 6, (24, 8), 2, 'int64', True)")

test "printing":
    a = np.arange(24).reshape(2, 3, 4)
    assert shows(a, "[[[ 0  1  2  3]\n  [ 4  5  6  7]\n  [ 8  9 10 11]]\n\n [[12 13 14 15]\n  [16 17 18 19]\n  [20 21 22 23]]]")
    assert shows(repr(a), "array([[[ 0,  1,  2,  3],\n        [ 4,  5,  6,  7],\n        [ 8,  9, 10, 11]],\n\n       [[12, 13, 14, 15],\n        [16, 17, 18, 19],\n        [20, 21, 22, 23]]])")
    assert shows(np.array([1.0, 2.5, -3.25, 1e-3]), "[ 1.00e+00  2.50e+00 -3.25e+00  1.00e-03]")
    assert shows(np.array([1e-10, 1.0, np.nan, np.inf]), "[1.e-10 1.e+00    nan    inf]")
    assert shows(np.array([[1.5, np.nan], [-np.inf, 1e10]]), "[[1.5e+00     nan]\n [   -inf 1.0e+10]]")
    assert shows(np.arange(20) / 3, "[0.         0.33333333 0.66666667 1.         1.33333333 1.66666667\n 2.         2.33333333 2.66666667 3.         3.33333333 3.66666667\n 4.         4.33333333 4.66666667 5.         5.33333333 5.66666667\n 6.         6.33333333]")
    assert shows(np.array([0.1, 0.25, 100.0]), "[  0.1    0.25 100.  ]")
    assert shows(np.array([123456789.0, 1.0]), "[1.23456789e+08 1.00000000e+00]")
    assert shows(np.array([[True, False], [False, True]]), "[[ True False]\n [False  True]]")
    assert shows(np.arange(2000), "[   0    1    2 ... 1997 1998 1999]")
    assert shows(repr(np.arange(3000.0).reshape(3, 1000)), "array([[0.000e+00, 1.000e+00, 2.000e+00, ..., 9.970e+02, 9.980e+02,\n        9.990e+02],\n       [1.000e+03, 1.001e+03, 1.002e+03, ..., 1.997e+03, 1.998e+03,\n        1.999e+03],\n       [2.000e+03, 2.001e+03, 2.002e+03, ..., 2.997e+03, 2.998e+03,\n        2.999e+03]], shape=(3, 1000))")
    assert shows(repr(np.zeros((0, 3))), "array([], shape=(0, 3), dtype=float64)")
    assert shows(repr(np.zeros(0)), "array([], dtype=float64)")
    assert shows(repr(np.array([1, 2], dtype=np.uint8)), "array([1, 2], dtype=uint8)")
    assert shows(np.zeros(3) - 0.0, "[0. 0. 0.]")
    assert shows(np.array([1e-300, 1e300]), "[1.e-300 1.e+300]")
    assert shows(np.array2string(np.array([1, 2]), separator=", "), "[1, 2]")

test "shapes":
    a = np.arange(24).reshape(2, 3, 4)
    c = np.arange(6).reshape((2, 3))
    assert shows(c.reshape(-1), "[0 1 2 3 4 5]")
    assert shows(c.reshape(3, -1), "[[0 1]\n [2 3]\n [4 5]]")
    assert shows(c.T, "[[0 3]\n [1 4]\n [2 5]]")
    assert shows(c.T.ravel(), "[0 3 1 4 2 5]")
    assert shows(c.T.flatten(), "[0 3 1 4 2 5]")
    assert shows(c.tolist(), "[[0, 1, 2], [3, 4, 5]]")
    assert shows(a.transpose((2, 0, 1))[1], "[[ 1  5  9]\n [13 17 21]]")
    assert shows(a.swapaxes(0, 2).shape, "(4, 3, 2)")
    assert shows(np.transpose(a, (1, 0, 2)).shape, "(3, 2, 4)")
    assert shows(np.moveaxis(a, 0, 2).shape, "(3, 4, 2)")
    assert shows(np.expand_dims(c, 1).shape, "(2, 1, 3)")
    assert shows(np.squeeze(np.zeros((1, 3)), axis=0).shape, "(3,)")
    assert shows(np.broadcast_to(np.array([1, 2, 3]), (2, 3)), "[[1 2 3]\n [1 2 3]]")
    assert shows(c[None].shape, "(1, 2, 3)")
    assert shows(c[:, None, :].shape, "(2, 1, 3)")
    assert shows(c[1, np.newaxis].shape, "(1, 3)")
    assert shows(c.item(1, 1), "4")

test "indexing":
    m = np.arange(12).reshape(3, 4)
    a = np.arange(24).reshape(2, 3, 4)
    b = np.arange(10) * 1.5
    i = np.array([0, 2, 1, 1])
    assert shows((b[0], b[-1], m[1, 2], m[-1, -1], a[1, 2, 3]), "(0.0, 13.5, 6, 11, 23)")
    assert shows(b[2:5], "[3.  4.5 6. ]")
    assert shows(b[::-1], "[13.5 12.  10.5  9.   7.5  6.   4.5  3.   1.5  0. ]")
    assert shows(b[5:1:-2], "[7.5 4.5]")
    assert shows(b[20:], "[]")
    assert shows(m[1], "[4 5 6 7]")
    assert shows(m[1:, 2], "[ 6 10]")
    assert shows(m[:, ::-1], "[[ 3  2  1  0]\n [ 7  6  5  4]\n [11 10  9  8]]")
    assert shows(m[::2, 1:3], "[[ 1  2]\n [ 9 10]]")
    assert shows(a[0, :, 1], "[1 5 9]")
    assert shows(a[1, ::-1, ::2], "[[20 22]\n [16 18]\n [12 14]]")
    assert shows(b[b > 5], "[ 6.   7.5  9.  10.5 12.  13.5]")
    assert shows(b[(b > 2) & (b < 9)], "[3.  4.5 6.  7.5]")
    assert shows(m[m % 2 == 0], "[ 0  2  4  6  8 10]")
    assert shows(m[np.array([True, False, True])], "[[ 0  1  2  3]\n [ 8  9 10 11]]")
    assert shows(m[:, np.array([True, False, True, False])], "[[ 0  2]\n [ 4  6]\n [ 8 10]]")
    assert shows(b[i], "[0.  3.  1.5 1.5]")
    assert shows(b[[1, -1]], "[ 1.5 13.5]")
    assert shows(b[np.array([[0, 1], [2, 3]])], "[[0.  1.5]\n [3.  4.5]]")
    assert shows(m[i], "[[ 0  1  2  3]\n [ 8  9 10 11]\n [ 4  5  6  7]\n [ 4  5  6  7]]")
    assert shows(m[:, [3, 0]], "[[ 3  0]\n [ 7  4]\n [11  8]]")
    assert shows(m[[0, 1, 2], [3, 2, 1]], "[3 6 9]")
    assert shows(a[:, [0, 2], 1], "[[ 1  9]\n [13 21]]")
    assert shows(a[[0, 1], :, [1, 2]], "[[ 1  5  9]\n [14 18 22]]")
    assert shows(a[1, :, [0, 3]], "[[12 16 20]\n [15 19 23]]")
    assert shows(m[np.ix_([0, 2], [1, 3])], "[[ 1  3]\n [ 9 11]]")
    assert shows(np.take(m, [0, 2], axis=1), "[[ 0  2]\n [ 4  6]\n [ 8 10]]")
    assert shows(np.nonzero(m > 8), "(array([2, 2, 2]), array([1, 2, 3]))")
    assert shows(np.argwhere(m > 8), "[[2 1]\n [2 2]\n [2 3]]")
    assert shows(np.where(b > 5, b, 0), "[ 0.   0.   0.   0.   6.   7.5  9.  10.5 12.  13.5]")
    assert shows(np.where(m > 5, m, m * 1.5), "[[ 0.   1.5  3.   4.5]\n [ 6.   7.5  6.   7. ]\n [ 8.   9.  10.  11. ]]")
    assert shows((5 in m, 50 in m, [x for x in b[:3]], [row.sum() for row in m]), "(True, False, [0.0, 1.5, 3.0], [6, 22, 38])")

test "assignment":
    m = np.arange(12).reshape(3, 4)
    c = m.copy()
    c[0] = 0
    c[1, 1] = 50
    c[2, 1:3] = np.array([7, 8])
    c[:, 3] += 100
    d = m * 1.5
    d[2:] = d[:1]
    d[:, 0] = [1, 2, 3]
    e = m.copy()
    e[e > 5] = 0
    e[e[:, 1] > 4] = -1
    f = np.arange(10) * 1.5
    f[f > 5] *= 10
    f[[1, 2]] = [40, 50]
    g = np.zeros(5)
    w = g[1:4]
    w[0] = 1
    w += 1
    h = m.copy()
    h[[0, 1], [0, 1]] = -5
    h[:, [2, 3]] = np.array([[20, 30], [21, 31], [22, 32]])
    h[[0, 2]] = h[[2, 0]]
    k = np.arange(5)
    k[1:] = k[:-1]
    p = np.arange(3) * 1.0
    p /= 4
    p -= 1
    p **= 2
    q = m * 1.0
    q += q[0]
    q.T[0] += 5
    r = np.arange(12.0).reshape(3, 4)
    r += r[:1]
    r += r[:, 1:2]
    r -= r[::-1]
    assert shows(c, "[[  0   0   0 100]\n [  4  50   6 107]\n [  8   7   8 111]]")
    assert shows(d, "[[ 1.   1.5  3.   4.5]\n [ 2.   7.5  9.  10.5]\n [ 3.   1.5  3.   4.5]]")
    assert shows(e, "[[ 0  1  2  3]\n [-1 -1 -1 -1]\n [ 0  0  0  0]]")
    assert shows(f, "[  0.   40.   50.    4.5  60.   75.   90.  105.  120.  135. ]")
    assert shows(g, "[0. 2. 1. 1. 0.]")
    assert shows(h, "[[ 8  9 22 32]\n [ 4 -5 21 31]\n [-5  1 20 30]]")
    assert shows(k, "[0 0 1 2 3]")
    assert shows(p, "[1.     0.5625 0.25  ]")
    assert shows(q, "[[ 5.  2.  4.  6.]\n [ 9.  6.  8. 10.]\n [13. 10. 12. 14.]]")
    assert shows(r, "[[-16. -16. -16. -16.]\n [  0.   0.   0.   0.]\n [ 16.  16.  16.  16.]]")

test "arithmetic":
    a = np.arange(1, 7).reshape(2, 3)
    x = np.array([1.5, -2.25, 0.0, 3.0])
    y = np.array([2.0, 0.0, 0.0, -1.0])
    k = np.array([7, -7, 5, 0])
    n = np.array([3, 2, -3, 4])
    z = np.array([0, 0, 1, 0])
    p = np.array([True, True, False, False])
    q = np.array([True, False, True, False])
    assert shows(a + a, "[[ 2  4  6]\n [ 8 10 12]]")
    assert shows(10 - a, "[[9 8 7]\n [6 5 4]]")
    assert shows(a * 2.5, "[[ 2.5  5.   7.5]\n [10.  12.5 15. ]]")
    assert shows(a / 2, "[[0.5 1.  1.5]\n [2.  2.5 3. ]]")
    assert shows(a % 4, "[[1 2 3]\n [0 1 2]]")
    assert shows(-a, "[[-1 -2 -3]\n [-4 -5 -6]]")
    assert shows(a * a[:, :1], "[[ 1  2  3]\n [16 20 24]]")
    assert shows(a + np.array([10, 20, 30]), "[[11 22 33]\n [14 25 36]]")
    assert shows(a[:, None] * np.arange(2)[:, None], "[[[0 0 0]\n  [1 2 3]]\n\n [[0 0 0]\n  [4 5 6]]]")
    assert shows(x / y, "[ 0.75  -inf   nan -3.  ]")
    assert shows(x // y, "[  0. -inf  nan  -3.]")
    assert shows(x % y, "[ 1.5  nan  nan -0. ]")
    assert shows(x ** 2, "[2.25   5.0625 0.     9.    ]")
    assert shows(x ** 0.5, "[1.22474487        nan 0.         1.73205081]")
    assert shows(2 ** x, "[2.82842712 0.2102241  1.         8.        ]")
    assert shows(x + k, "[ 8.5  -9.25  5.    3.  ]")
    assert shows(k // n, "[ 2 -4 -2  0]")
    assert shows(k % n, "[ 1  1 -1  0]")
    assert shows(k // z, "[0 0 5 0]")
    assert shows(k % z, "[0 0 0 0]")
    assert shows(k / z, "[ inf -inf   5.  nan]")
    assert shows(n ** 3, "[ 27   8 -27  64]")
    assert shows(2 ** np.arange(5), "[ 1  2  4  8 16]")
    assert shows(7.5 // n, "[ 2.  3. -3.  1.]")
    assert shows(x > y, "[False False False  True]")
    assert shows(0.5 < x, "[ True False False  True]")
    assert shows(k == n, "[False False False False]")
    assert shows(k != 5, "[ True  True False  True]")
    assert shows(p & q, "[ True False False False]")
    assert shows(p | q, "[ True  True  True False]")
    assert shows(p ^ q, "[False  True  True False]")
    assert shows(~p, "[False False  True  True]")
    assert shows(p + q, "[ True  True  True False]")
    assert shows(k & 3, "[3 1 1 0]")
    assert shows(~k, "[-8  6 -6 -1]")
    assert shows(k << 2, "[ 28 -28  20   0]")
    assert shows(k >> 1, "[ 3 -4  2  0]")
    assert shows(np.array([9223372036854775807, 1]) + 1, "[-9223372036854775808                    2]")
    assert shows(np.array([1e200]) * 1e200, "[inf]")
    assert shows(np.array(2.5) * 2, "5.0")

test "functions of elements":
    v = np.array([0.0, 0.5, 1.0, 2.0])
    w = np.array([-2.7, -2.5, -0.5, 0.0, 0.5, 1.5, 2.5])
    k = np.array([7, -7, 5, 0])
    assert shows(np.sqrt(v), "[0.         0.70710678 1.         1.41421356]")
    assert shows(np.exp(v), "[1.         1.64872127 2.71828183 7.3890561 ]")
    assert shows(np.log(v), "[       -inf -0.69314718  0.          0.69314718]")
    assert shows(np.log1p(v), "[0.         0.40546511 0.69314718 1.09861229]")
    assert shows(np.sin(v), "[0.         0.47942554 0.84147098 0.90929743]")
    assert shows(np.arctan2(v, 2.0), "[0.         0.24497866 0.46364761 0.78539816]")
    assert shows(np.tanh(v), "[0.         0.46211716 0.76159416 0.96402758]")
    assert shows(np.hypot(v, 1.0), "[1.         1.11803399 1.41421356 2.23606798]")
    assert shows(np.floor(w), "[-3. -3. -1.  0.  0.  1.  2.]")
    assert shows(np.rint(w), "[-3. -2. -0.  0.  0.  2.  2.]")
    assert shows(np.round(w), "[-3. -2. -0.  0.  0.  2.  2.]")
    assert shows(np.sign(w), "[-1. -1. -1.  0.  1.  1.  1.]")
    assert shows(np.abs(w), "[2.7 2.5 0.5 0.  0.5 1.5 2.5]")
    assert shows(np.round(np.array([1.2345, 2.675, -1.005]), 2), "[ 1.23  2.68 -1.  ]")
    assert shows(np.isnan(np.array([1.0, np.nan])), "[False  True]")
    assert shows(np.clip(w, -1, 1), "[-1.  -1.  -0.5  0.   0.5  1.   1. ]")
    assert shows(np.clip(k, 0, None), "[7 0 5 0]")
    assert shows(np.maximum(w, 0), "[0.  0.  0.  0.  0.5 1.5 2.5]")
    assert shows(np.minimum(k, np.array([1, 2, 3, 4])), "[ 1 -7  3  0]")
    assert shows(np.maximum(v, np.nan), "[nan nan nan nan]")
    assert shows(np.fmax(v, np.nan), "[0.  0.5 1.  2. ]")
    assert shows(np.gcd(k, 21), "[ 7  7  1 21]")
    assert shows(np.logical_and(v, 1), "[False  True  True  True]")
    assert shows((np.sqrt(4), np.abs(-3), np.maximum(3, 5), np.floor(2.7)), "(2.0, 3, 5, 2.0)")
    assert shows(np.sqrt([1, 4]), "[1. 2.]")
    assert shows(np.sqrt(np.arange(6).reshape(2, 3)[:, ::2]), "[[0.         1.41421356]\n [1.73205081 2.23606798]]")
    assert shows(np.vectorize(lambda x: x * x + 1)(k), "[50 50 26  1]")

test "reductions":
    x = (np.arange(1000) * 7919 % 1009 - 504) / 53
    m = x[:60].reshape(5, 12)
    t = x[:60].reshape(3, 4, 5)
    k = np.arange(24).reshape(4, 6) * 7 % 11
    b = k > 5
    assert shows((x.sum(), x.mean(), x.std(), x.var(), x.min(), x.max(), x.argmin(), x.argmax(), x.std(ddof=1)), "(12.792452830188692, 0.012792452830188691, 5.497340964272207, 30.220757677465286, -9.50943396226415, 9.50943396226415, 0, 765, 5.500091697976629)")
    assert shows((np.sum(x[:7]), np.prod(x[1:9]), m[:, ::2].sum(), m.T.sum(), k.sum(), k.mean(), k.std(), b.sum(), b.mean()), "(-12.962264150943396, -76393.34315342977, -17.283018867924525, -6.943396226415091, 117, 4.875, 3.2185982973959333, 11, 0.4583333333333333)")
    assert shows(m.sum(axis=0), "[-13.20754717  -8.60377358  -4.           0.60377358   5.20754717\n   9.81132075  -4.62264151  -0.01886792   4.58490566   9.18867925\n  -5.24528302  -0.64150943]")
    assert shows(m.sum(axis=1), "[-0.03773585  3.09433962  6.22641509 -9.67924528 -6.54716981]")
    assert shows(m.T.sum(axis=1), "[-13.20754717  -8.60377358  -4.           0.60377358   5.20754717\n   9.81132075  -4.62264151  -0.01886792   4.58490566   9.18867925\n  -5.24528302  -0.64150943]")
    assert shows(m.mean(axis=1, keepdims=True), "[[-0.00314465]\n [ 0.25786164]\n [ 0.51886792]\n [-0.80660377]\n [-0.54559748]]")
    assert shows(m.sum(keepdims=True), "[[-6.94339623]]")
    assert shows(m.std(0), "[4.85635601 5.41054177 5.66734917 5.66734917 5.41054177 4.85635601\n 4.85635601 5.41054177 5.66734917 5.66734917 5.66734917 5.41054177]")
    assert shows(m.max(0), "[4.22641509 6.64150943 7.18867925 7.73584906 8.28301887 8.83018868\n 5.94339623 8.35849057 8.90566038 9.45283019 6.56603774 7.11320755]")
    assert shows(t.sum(axis=(0, 2)), "[ 27.94339623   1.81132075  -5.28301887 -31.41509434]")
    assert shows(t.max(axis=1), "[[4.30188679 6.64150943 8.35849057 5.47169811 7.18867925]\n [8.90566038 6.01886792 7.73584906 9.45283019 6.56603774]\n [8.28301887 5.39622642 7.11320755 8.83018868 5.94339623]]")
    assert shows(t.argmin(axis=2), "[[0 1 3 4]\n [4 1 2 4]\n [4 1 2 4]]")
    assert shows(k.prod(1), "[    0     0 22680     0]")
    assert shows(k.min(1), "[0 0 2 0]")
    assert shows(k.argmax(1), "[3 0 2 2]")
    assert shows(b.any(0), "[ True  True  True  True  True  True]")
    assert shows(b.all(axis=1), "[False False False False]")
    assert shows(k.cumsum(1), "[[ 0  7 10 20 26 28]\n [ 9 14 15 23 27 27]\n [ 7 10 20 26 28 37]\n [ 5  6 14 18 18 25]]")
    assert shows(np.cumsum(k[:2]), "[ 0  7 10 20 26 28 37 42 43 51 55 55]")
    assert shows(np.cumprod(k[:, 1:3], axis=0), "[[  7   3]\n [ 35   3]\n [105  30]\n [105 240]]")
    assert shows((x[:900].reshape(9, 100)[::2].sum(), x.reshape(20, 50)[:, ::3].sum(), x[::-1].sum(), x.reshape(10, 10, 10)[::2, :, ::2].sum(), x.reshape(20, 50)[:, ::2].T.std()), "(-14.886792452830196, 13.830188679245275, 12.792452830188685, -55.90566037735849, 5.502140216748037)")
    assert shows((np.array([1.0, np.nan]).max(), np.nanmax(np.array([1.0, np.nan])), np.nanmean(np.array([1.0, np.nan, 2.0])), np.sum([1, 2, 3]), np.mean([[1, 2], [3, 4]])), "(nan, 1.0, 1.5, 6, 2.5)")
    assert shows((np.median(x), np.median([3, 1, 2]), np.percentile(x, 25), np.quantile(x, 0.33)), "(0.02830188679245283, 2.0, -4.7405660377358485, -3.21377358490566)")
    assert shows(np.median(m, axis=1), "[ 0.28301887  0.83018868  0.51886792 -1.23584906 -0.68867925]")
    assert shows(np.percentile(m, [25, 75], axis=1), "[[-3.61792453 -4.78773585 -4.24056604 -5.27358491 -4.72641509]\n [ 4.18396226  4.73113208  5.27830189  3.23113208  3.3490566 ]]")
    assert shows(np.average(m, axis=0, weights=np.arange(5) + 1.0), "[-0.35220126 -1.96981132 -2.31823899 -1.39748428  0.79245283  4.25157233\n  1.36477987 -0.25283019 -0.60125786  0.31949686 -2.5672956  -0.37735849]")
    assert shows(np.ptp(k, axis=0), "[9 6 9 6 6 9]")
    assert shows(np.cov(m[:2, :6]), "[[34.61540287  6.04682568]\n [ 6.04682568 37.8841462 ]]")
    assert shows(np.corrcoef(m[:2, :6]), "[[1.         0.16697982]\n [0.16697982 1.        ]]")
    assert shows(np.histogram(x, bins=4), "(array([249, 249, 251, 251]), array([-9.50943396, -4.75471698,  0.        ,  4.75471698,  9.50943396]))")
    assert shows(np.histogram(np.array([1, 2, 1]), bins=[0, 1, 2, 3]), "(array([0, 2, 1]), array([0, 1, 2, 3]))")
    assert shows(np.bincount(np.array([0, 1, 1, 3])), "[1 2 0 1]")
    assert shows(np.digitize(np.array([0.2, 6.4, 3.0]), np.array([0.0, 1.0, 2.5, 4.0, 10.0])), "[1 4 3]")
    assert shows(np.count_nonzero(k > 3, axis=0), "[3 2 2 4 2 2]")

test "sorting and sets":
    y = np.sin(np.arange(12)) * 10
    k = np.arange(12).reshape(3, 4) * 7 % 11
    u = np.array([3, 1, 2, 3, 1, 7])
    s = np.array([1, 3, 5, 7])
    z = k.copy()
    z.sort(axis=0)
    values, counts = np.unique(u, return_counts=True)
    assert shows(np.sort(y), "[-9.99990207 -9.58924275 -7.56802495 -5.44021111 -2.79415498  0.\n  1.41120008  4.12118485  6.56986599  8.41470985  9.09297427  9.89358247]")
    assert shows(np.argsort(y), "[11  5  4 10  6  0  3  9  7  1  2  8]")
    assert shows(np.sort(k), "[[ 0  3  7 10]\n [ 2  5  6  9]\n [ 0  1  4  8]]")
    assert shows(z, "[[ 0  2  3  0]\n [ 1  7  4  5]\n [ 6  8  9 10]]")
    assert shows(np.sort(np.array([3.0, np.nan, 1.0])), "[ 1.  3. nan]")
    assert shows(np.unique(u), "[1 2 3 7]")
    assert shows((values, counts, values[counts.argmax()]), "(array([1, 2, 3, 7]), array([2, 1, 2, 1]), 1)")
    assert shows(np.unique(u, return_index=True, return_inverse=True), "(array([1, 2, 3, 7]), array([1, 2, 0, 5]), array([2, 0, 1, 2, 0, 3]))")
    assert shows((np.searchsorted(s, 4), np.searchsorted(s, 5, side="right")), "(2, 3)")
    assert shows(np.searchsorted(s, [0, 5, 9]), "[0 2 4]")
    assert shows(np.isin(u, [1, 7]), "[False  True False False  True  True]")
    assert shows(np.intersect1d(u, s), "[1 3 7]")
    assert shows(np.union1d(u, s), "[1 2 3 5 7]")
    assert shows(np.setdiff1d(u, s), "[2]")

test "joining and splitting":
    p = np.array([1, 2, 3])
    q = np.array([4, 5, 6])
    k = np.arange(8).reshape(2, 4)
    assert shows(np.concatenate((p, q)), "[1 2 3 4 5 6]")
    assert shows(np.concatenate((p, q * 1.5)), "[1.  2.  3.  6.  7.5 9. ]")
    assert shows(np.concatenate((k, k), axis=1), "[[0 1 2 3 0 1 2 3]\n [4 5 6 7 4 5 6 7]]")
    assert shows(np.stack((p, q), axis=1), "[[1 4]\n [2 5]\n [3 6]]")
    assert shows(np.vstack((p, q)), "[[1 2 3]\n [4 5 6]]")
    assert shows(np.hstack((k, k[:, :1])), "[[0 1 2 3 0]\n [4 5 6 7 4]]")
    assert shows(np.column_stack((p, q)), "[[1 4]\n [2 5]\n [3 6]]")
    assert shows(np.split(np.arange(9), 3), "[array([0, 1, 2]), array([3, 4, 5]), array([6, 7, 8])]")
    assert shows(np.array_split(np.arange(8), 3), "[array([0, 1, 2]), array([3, 4, 5]), array([6, 7])]")
    assert shows(np.tile(p, (2, 2)), "[[1 2 3 1 2 3]\n [1 2 3 1 2 3]]")
    assert shows(np.repeat(k, 2, axis=1), "[[0 0 1 1 2 2 3 3]\n [4 4 5 5 6 6 7 7]]")
    assert shows(np.flip(k), "[[7 6 5 4]\n [3 2 1 0]]")
    assert shows(np.rot90(k), "[[3 7]\n [2 6]\n [1 5]\n [0 4]]")
    assert shows(np.roll(k, 1, axis=1), "[[3 0 1 2]\n [7 4 5 6]]")
    assert shows(np.roll(k, -2), "[[2 3 4 5]\n [6 7 0 1]]")
    assert shows(np.append(p, [4, 5]), "[1 2 3 4 5]")
    assert shows(np.delete(k, [0, 2], axis=1), "[[1 3]\n [5 7]]")
    assert shows(np.insert(p, 1, 99), "[ 1 99  2  3]")

test "more helpers":
    a = np.arange(12).reshape(3, 4)
    b = np.zeros((3, 3))
    np.fill_diagonal(b, 5)
    x = np.arange(6.0)
    y = np.array([0.0, 0.8, 0.9, 0.1, -0.8, -1.0])
    assert shows(np.unravel_index(a.argmax(), a.shape), "(2, 3)")
    assert shows(np.ravel_multi_index((1, 2), (3, 4)), "6")
    assert shows([k for k in np.ndindex((2, 2))], "[(0, 0), (0, 1), (1, 0), (1, 1)]")
    assert shows([(k, v) for k, v in np.ndenumerate(a[:1, :2])], "[((0, 0), 0), ((0, 1), 1)]")
    assert shows(b, "[[5. 0. 0.]\n [0. 5. 0.]\n [0. 0. 5.]]")
    assert shows(np.round(np.polyfit(x, y, 3), 8), "[ 0.08703704 -0.81349206  1.69312169 -0.03968254]")
    assert shows(np.vander([1, 2, 3], 3), "[[1 1 1]\n [4 2 1]\n [9 3 1]]")
    assert shows(np.hanning(5), "[0.  0.5 1.  0.5 0. ]")
    assert shows(np.array([1, 0]).astype(np.bool_), "[ True False]")

test "products and calculus":
    p = np.array([1, 2, 3])
    q = np.array([4, 5, 6])
    k = np.arange(6).reshape(2, 3)
    a = np.arange(1600).reshape(40, 40) % 7 - 3.0
    assert shows((p @ q, np.dot(p, q), np.inner(p, q), np.trace(k), (a @ a).sum(), (a @ a)[3, 5], (a[::2, 1:] @ a[1:, ::3])[2, 7]), "(32, 32, 32, 4, 28.0, 36.0, -74.0)")
    assert shows(k @ k.T, "[[ 5 14]\n [14 50]]")
    assert shows(k @ p, "[ 8 26]")
    assert shows(np.ones((3, 2)).T @ p, "[6. 6.]")
    assert shows(np.outer(p, q), "[[ 4  5  6]\n [ 8 10 12]\n [12 15 18]]")
    assert shows(np.cross(p, q), "[-3  6 -3]")
    assert shows(np.kron(p, q), "[ 4  5  6  8 10 12 12 15 18]")
    assert shows(np.matmul(k[None], k.T[None]), "[[[ 5 14]\n  [14 50]]]")
    assert shows(np.diff(p * p), "[3 5]")
    assert shows(np.diff(k, axis=0), "[[3 3 3]]")
    assert shows(np.gradient(np.array([1.0, 2.0, 4.0, 7.0])), "[1.  1.5 2.5 3. ]")
    assert shows(np.trapezoid([1, 2, 3], x=[4, 6, 8]), "8.0")
    assert shows(np.interp([0, 1, 1.5, 2.72, 3.14], [1, 2, 3], [3, 2, 0]), "[3.   3.   2.5  0.56 0.  ]")
    assert shows(np.convolve(p, [0, 1, 0.5], "same"), "[1.  2.5 4. ]")
    assert shows(np.polyval([3, 0, 1], np.array([1, 2])), "[ 4 13]")
    assert shows(np.polyint([6, 2]), "[3. 2. 0.]")

test "linear algebra":
    a = np.array([[4.0, 1.0, 2.0], [1.0, 3.0, 0.0], [2.0, 0.0, 5.0]])
    c = np.array([[1.0, 2.0], [3.0, 4.0], [5.0, 7.0]])
    big = np.sin(np.arange(14400.0) ** 1.5).reshape(120, 120)
    rhs = np.cos(np.arange(120.0))
    q, r = np.linalg.qr(big)
    w, v = np.linalg.eigh(big + big.T)
    u, s, vt = np.linalg.svd(big)
    l = np.linalg.cholesky(big @ big.T + np.eye(120))
    e, z = np.linalg.eig(big)
    x, residual, rank, sv = np.linalg.lstsq(c, np.array([1.0, 2.0, 4.0]), rcond=None)
    assert shows(np.round(np.linalg.solve(a, np.array([1.0, 2.0, 3.0])), 8), "[-0.30232558  0.76744186  0.72093023]")
    assert shows(np.round(np.linalg.inv(a), 8), "[[ 0.34883721 -0.11627907 -0.13953488]\n [-0.11627907  0.37209302  0.04651163]\n [-0.13953488  0.04651163  0.25581395]]")
    assert shows(np.round(np.linalg.eigvalsh(a), 8), "[1.85489731 3.4760236  6.66907909]")
    assert shows(np.round(np.linalg.cholesky(a), 8), "[[ 2.          0.          0.        ]\n [ 0.5         1.6583124   0.        ]\n [ 1.         -0.30151134  1.97714211]]")
    assert shows(np.round(np.linalg.svd(c)[1], 8), "[10.19142826  0.36713769]")
    assert shows(np.round(np.linalg.qr(c)[1], 8), "[[-5.91607978 -8.2825117 ]\n [ 0.          0.63245553]]")
    assert shows(np.round(np.linalg.pinv(c), 8) + 0.0, "[[-2.07142857  0.78571429  0.14285714]\n [ 1.5        -0.5         0.        ]]")
    assert shows((np.round(x, 8), np.round(residual, 8), rank, np.round(sv, 6)), "(array([0.07142857, 0.5       ]), array([0.07142857]), 2, array([10.191428,  0.367138]))")
    assert shows((round(np.linalg.det(a), 8), np.linalg.matrix_rank(np.array([[1.0, 2], [2, 4]])), np.linalg.norm(np.array([3.0, 4.0])), np.linalg.norm(a, 1), np.linalg.norm(a, np.inf)), "(43.0, 1, 5.0, 7.0, 7.0)")
    assert shows(np.linalg.matrix_power(np.array([[1, 1], [1, 0]]), 10), "[[89 55]\n [55 34]]")
    assert shows(np.allclose(big @ np.linalg.solve(big, rhs), rhs), "True")
    assert shows(np.allclose(np.linalg.inv(big) @ big, np.eye(120)), "True")
    assert shows((np.allclose(q @ r, big), np.allclose(q.T @ q, np.eye(120))), "(True, True)")
    assert shows(np.allclose((big + big.T) @ v, v * w), "True")
    assert shows((np.allclose((u * s) @ vt, big), np.allclose(vt @ vt.T, np.eye(120)), round(s[0], 6)), "(True, True, 14.630027)")
    assert shows(np.allclose(l @ l.T, big @ big.T + np.eye(120)), "True")
    assert shows((np.abs(big.astype(np.complex128) @ z - z * e).max() < 1e-10, round(np.abs(e).max(), 6)), "(True, 8.387494)")

test "random numbers":
    rng = np.random.default_rng(42)
    a = np.arange(8)
    np.random.seed(42)
    b = np.arange(6)
    np.random.shuffle(b)
    assert shows(rng.random(3), "[0.77395605 0.43887844 0.85859792]")
    assert shows(rng.integers(0, 100, (2, 3)), "[[ 8 69 20]\n [ 9 52 97]]")
    assert shows(rng.normal(10, 2, 4), "[10.25568081  9.36751482  9.96639768  8.29391214]")
    assert shows(rng.uniform(-1, 1, 3), "[-0.25840395  0.85352998  0.28773024]")
    assert shows(rng.exponential(2.0, 3), "[0.77378965 2.46317133 0.30754651]")
    assert shows(rng.permutation(10), "[6 9 1 5 4 0 8 7 3 2]")
    assert shows(rng.choice([10, 20, 30], 5), "[30 20 10 30 20]")
    assert shows(rng.choice(10, 5, replace=False), "[6 5 8 1 4]")
    assert shows(rng.choice(3, 6, p=[0.1, 0.2, 0.7]), "[1 2 2 2 2 2]")
    assert shows(rng.poisson(3.0, 8), "[2 3 5 2 1 6 2 5]")
    assert shows((rng.random(), rng.integers(5), rng.normal(size=1000).sum()), "(0.030817834567939406, 1, -32.45145675178417)")
    assert shows(b, "[0 1 5 2 4 3]")
    assert shows(np.random.rand(3), "[0.59865848 0.15601864 0.15599452]")
    assert shows(np.random.randn(2, 2), "[[ 1.57921282  0.76743473]\n [-0.46947439  0.54256004]]")
    assert shows(np.random.randint(1, 7, 10), "[4 5 1 4 2 6 5 4 1 1]")
    assert shows(np.random.choice(5, 3, replace=False), "[0 1 3]")

test "fourier transforms":
    x = np.sin(np.arange(8.0) ** 2)
    long = np.sin(np.arange(1009.0) ** 2)
    def text(z): return str(np.round(z.real, 7) + 0.0) + str(np.round(z.imag, 7) + 0.0)
    assert shows(text(np.fft.fft(x)), "[-1.8689996  0.0106832  1.460678   0.5651234 -2.2039697  0.5651234\n  1.460678   0.0106832][ 0.        -1.8893898 -1.2507534 -1.419437   0.         1.419437\n  1.2507534  1.8893898]")
    assert shows(text(np.fft.ifft(x)), "[-0.2336249  0.0013354  0.1825848  0.0706404 -0.2754962  0.0706404\n  0.1825848  0.0013354][ 0.         0.2361737  0.1563442  0.1774296  0.        -0.1774296\n -0.1563442 -0.2361737]")
    assert shows(text(np.fft.rfft(x[:7])), "[-0.9152469 -0.007774   0.9119938 -0.4465964][ 0.        -1.1282261 -1.5109264 -1.9661033]")
    assert shows(text(np.fft.fft(x, 11)), "[-1.8689996  2.2265599 -0.3192376  0.4691946  0.6277335 -2.0697505\n -2.0697505  0.6277335  0.4691946 -0.3192376  2.2265599][ 0.        -0.9197895  1.0463447 -1.6807428 -1.0136778 -1.202688\n  1.202688   1.0136778  1.6807428 -1.0463447  0.9197895]")
    assert shows(text(np.fft.fft2(x.reshape(2, 4))), "[[-1.8689996  1.460678  -2.2039697  1.460678 ]\n [ 2.8625735  0.052927  -1.8168142  0.052927 ]][[ 0.        -1.2507534  0.         1.2507534]\n [ 0.         0.3920484  0.        -0.3920484]]")
    assert shows((np.allclose(np.fft.ifft(np.fft.fft(long)).real, long), np.allclose(np.fft.irfft(np.fft.rfft(long), 1009), long)), "(True, True)")
    assert shows(np.fft.fftfreq(5, 0.1), "[ 0.  2.  4. -4. -2.]")
    assert shows(np.fft.fftshift(np.arange(5)), "[3 4 0 1 2]")
    assert shows(np.fft.fft(np.array([1.0, 2.0, 4.0, 8.0])), "[15.+0.j -3.+6.j -5.+0.j -3.-6.j]")
    assert shows(np.abs(np.fft.fft(np.array([1.0, 2.0, 4.0, 8.0]))), "[15.          6.70820393  5.          6.70820393]")

test "errors":
    assert error_of(lambda: np.arange(6).reshape(4, 2)) == "cannot reshape array of size 6 into shape (4,2)"
    assert error_of(lambda: np.array([1, 2, 3]) + np.array([1, 2])) == "operands could not be broadcast together with shapes (3,) (2,) "
    assert error_of(lambda: np.zeros((2, 3)) * np.zeros((3, 2))) == "operands could not be broadcast together with shapes (2,3) (3,2) "
    assert error_of(lambda: np.arange(6)[10]) == "index 10 is out of bounds for axis 0 with size 6"
    assert error_of(lambda: np.zeros((2, 3))[0, 5]) == "index 5 is out of bounds for axis 1 with size 3"
    assert error_of(lambda: np.zeros((2, 3)) @ np.zeros((2, 3))) == "matmul: Input operand 1 has a mismatch in its core dimension 0, with gufunc signature (n?,k),(k,m?)->(n?,m?) (size 2 is different from 3)"
    assert error_of(lambda: np.zeros((2, 3)).sum(axis=2)) == "axis 2 is out of bounds for array of dimension 2"
    assert error_of(lambda: bool(np.arange(3) > 1)) == "The truth value of an array with more than one element is ambiguous. Use a.any() or a.all()"
    assert error_of(lambda: np.zeros(0).max()) == "zero-size array to reduction operation maximum which has no identity"
    assert error_of(lambda: np.linalg.inv(np.zeros((2, 2)))) == "Singular matrix"
    assert error_of(lambda: np.array([2]) ** -1) == "Integers to negative integer powers are not allowed."
    assert error_of(lambda: np.arange(5)[np.array([7])]) == "index 7 is out of bounds for axis 0 with size 5"
    assert error_of(lambda: np.zeros(3)[np.array([True, False])]) == "boolean index did not match indexed array along axis 0; size of axis is 3 but size of corresponding boolean axis is 2"
    assert error_of(lambda: np.concatenate((np.zeros((2, 3)), np.zeros((3, 2))))) == "all the input array dimensions except for the concatenation axis must match exactly, but along dimension 1, the array at index 0 has size 3 and the array at index 1 has size 2"
    assert error_of(lambda: np.linalg.cholesky(np.array([[1.0, 2], [2, 1]]))) == "Matrix is not positive definite"

test "text files":
    path = "test_numpy.tmp"
    a = np.array([[1.5, 2.0], [-3.25, 4e10]])
    np.savetxt(path, a, fmt="%.4g", delimiter=",", header="x,y")
    with open(path) as f: assert f.read() == "# x,y\n1.5,2\n-3.25,4e+10\n"
    assert np.array_equal(np.loadtxt(path, delimiter=","), a)
    np.savetxt(path, np.arange(3), fmt="%d")
    assert np.loadtxt(path).ravel().tolist() == [0.0, 1.0, 2.0]
    os.remove(path)

test "views, functions and fields":
    a = np.zeros(6)
    b = a.reshape(2, 3)
    b[1] = 5
    c = b.T
    c[0, 0] = 1
    assert a.tolist() == [1.0, 0.0, 0.0, 5.0, 5.0, 5.0]
    def bump(x):
        x += 1
        return x
    d = bump(a)
    d[0] = 9
    assert a[0] == 9.0
    box = Box(np.ones((2, 2)))
    box.w -= 0.5
    box.w[0, 1] = 3
    box.w[box.w < 1] *= 4
    assert box.w.tolist() == [[2.0, 3.0], [2.0, 2.0]]
    layers = [np.ones(2), np.zeros(3)]
    layers[0] += 1
    assert [x.sum() for x in layers] == [4.0, 0.0]

test "large arrays use all cores":
    n = 300000
    x = np.arange(n) % 1000 * 0.5
    y = np.ones(n)
    z = (x * 2 + y) / 2 - x
    assert z.min() == 0.5 and z.max() == 0.5 and (x > 100).sum() == 239700 and x.argmax() == 999
    assert np.sort(x)[[0, 299, 300, n - 1]].tolist() == [0.0, 0.0, 0.5, 499.5] and np.sort(np.arange(n)[::-1])[5] == 5
    assert np.sqrt(x * x).sum() == x.sum() == 74925000.0 and x @ y == 74925000.0 and np.where(x > 1, x, 0.0).sum() == 74925000.0 - 450.0
    m = np.ones((300, 200))
    assert (m @ m.T).sum() == 200.0 * 90000 and (m.T @ m)[7, 9] == 300.0

test "in parallel code":
    def work(m: np.ndarray[float, (int, int)], i: int) -> float:
        c = m.copy()
        c[c > 5] = i
        return (c @ c.T).sum() + np.sort(m, axis=0)[0].sum() + np.random.default_rng(i).normal() + np.linalg.norm(m[:, ::2] * i)
    m = np.arange(12.0).reshape(3, 4)
    one = [work(m, i) for i in range(5)]
    assert (parallel [work(m, i) for i in range(5)]) == one
    out = [0.0] * 5
    parallel for i in range(5): out[i] = work(m, i)
    assert out == one
    t = spawn work(m, 3)
    assert t.join() == one[3]

def error_of_assert(f) -> str:
    try: f()
    except AssertionError: return "failed"
    return "no error"
test "submodules":
    assert la.det(np.array([[1.0, 2.0], [3.0, 5.0]])) - -1.0 < 1e-12 and norm(np.array([3.0, 4.0])) == 5.0
    testing.assert_allclose(np.array([1.0]), np.array([1.0 + 1e-9]))
    assert error_of_assert(lambda: testing.assert_array_equal(np.ones(2), np.zeros(2))) == "failed"
