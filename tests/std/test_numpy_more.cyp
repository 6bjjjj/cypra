# More tests of numpy: what random programs that ran in numpy and in Cypra had found (build/numpy_attack/fz.py makes them), and
# the functions of _np_extra.cyp. A file of its own, because the C compiler needs its time. The expected texts were printed by numpy 2.5.
import numpy as np

# Does x print like this? Shows both texts when not.
def shows(x, want: str) -> bool:
    got = str(x)
    if got != want: print(f"got:\n{got}\nwant:\n{want}")
    return got == want
def error_of(f) -> str:
    try: f()
    except (ValueError, IndexError, TypeError, OverflowError) as e: return e.message
    return "no error"

test "conversions between element types":
    x = np.array([1e10, 3e9, -3e9, 300, -1.5, np.nan, np.inf, 65537.5])
    u = np.array([200, 7, 0], dtype=np.uint8)
    i = np.array([1, 2, 3])
    z = np.array([1.5, -2.0]) * np.complex128(1.0, 2.0)
    assert shows(x.astype(np.uint8), "[  0   0   0  44 255   0   0   1]")
    assert shows(x.astype(np.int16), "[  0   0   0 300  -1   0   0   1]")
    assert shows(x.astype(np.int32), "[-2147483648 -2147483648 -2147483648         300          -1 -2147483648\n -2147483648       65537]")
    assert shows(x.astype(np.uint32), "[1410065408 3000000000 1294967296        300 4294967295          0\n          0      65537]")
    assert shows(x.astype(int), "[         10000000000           3000000000          -3000000000\n                  300                   -1 -9223372036854775808\n -9223372036854775808                65537]")
    assert shows(np.array([1e300, 1.5, np.nan]).astype(np.float32), "[inf 1.5 nan]")
    assert shows(np.array([300, -5, 2 ** 40 + 7]).astype(np.uint8), "[ 44 251   7]")
    assert shows(z.astype(float), "[ 1.5 -2. ]")
    assert shows(u // np.array([7, 0, 3], dtype=np.uint8), "[28  0  0]")
    assert shows(u < 300, "[ True  True  True]")
    assert shows(u == -1, "[False False False]")
    assert shows(u > -1, "[ True  True  True]")
    assert shows(u.sum(), "207")
    assert shows(np.array([0.1, 0.2], dtype=np.float32).tolist(), "[0.10000000149011612, 0.20000000298023224]")
    assert shows(np.reciprocal(np.array([1, 2, -4, -1, 0])), "[                   1                    0                    0\n                   -1 -9223372036854775808]")
    assert shows(np.rint(i), "[1. 2. 3.]")
    assert shows(np.fmod(np.array([-7, 7, 2 ** 62 + 1]), 3), "[-1  1  2]")
    assert shows(np.lcm(np.array([-4, 6]), 10), "[20 30]")
    assert shows(error_of(lambda: i.fill(np.nan)), 'cannot convert float NaN to integer')
    assert shows(error_of(lambda: str((u + 300))), 'Python integer 300 out of bounds for uint8')
    assert shows(error_of(lambda: str(np.uint8(-1))), 'Python integer -1 out of bounds for uint8')
    assert shows(error_of(lambda: str(np.negative(i > 1))), 'The numpy boolean negative, the `-` operator, is not supported, use the `~` operator or the logical_not function instead.')
    assert shows(error_of(lambda: str(np.sign(i > 1))), "ufunc 'sign' did not contain a loop with signature matching types <class 'numpy.dtypes.BoolDType'> -> None")

test "float32 and complex numbers":
    f = (np.arange(3000) % 17 - 8).astype(np.float32).reshape(50, 60) / 7
    z = np.array([1.0, -2.0, 0.5]) + np.array([0.5, 1.0, -3.0]) * np.complex128(0.0, 1.0)
    w = np.tile(z, 100)
    assert shows(f.sum(), "-5.1428666")
    assert shows(f.mean(), "-0.0017142888")
    assert shows(f.std(), "0.69991046")
    assert shows(f.var(axis=0)[:3], "[0.49959186 0.49917546 0.49792647]")
    assert shows(f[::2, ::3].sum(), "-5.1428576")
    assert shows(np.median(f, axis=1)[:3], "[-0.14285715  0.14285715 -0.14285715]")
    assert shows(np.quantile(f, 0.3), "-0.42857143")
    assert shows(np.nanmean(f, axis=0)[:3], "[ 2.3841857e-09 -2.8571414e-03 -5.7142889e-03]")
    assert shows(np.round(f[0, :4], 2), "[-1.14 -1.   -0.86 -0.71]")
    assert shows((f @ f.T).dtype, "float32")
    assert shows(z.max(), "(1+0.5j)")
    assert shows(np.sort(z), "[-2. +1.j   0.5-3.j   1. +0.5j]")
    assert shows(z[0] + z, "[ 2. +1.j  -1. +1.5j  1.5-2.5j]")
    assert shows(z[0] < z, "[False False False]")
    assert shows(z / z[1], "[-0.3-0.4j  1. -0.j  -0.8+1.1j]")
    assert shows(1 - z, "[0. -0.5j 3. -1.j  0.5+3.j ]")
    assert shows(w.sum(), "(-50-150j)")
    assert shows(w.mean(), "(-0.16666666666666669-0.5j)")
    assert shows(np.round(np.std(w), 10), "2.2110831936")
    assert shows(np.round(np.log(z), 6), "[0.111572+0.463648j 0.804719+2.677945j 1.112312-1.405648j]")
    assert shows(np.round(np.sin(z), 6), "[ 0.948865+0.281549j -1.403119-0.489056j  4.826694-8.791512j]")
    assert shows(np.round(np.arctan(z), 6), "[ 0.847576+0.238878j -1.178097+0.173287j  1.510484-0.335293j]")
    assert shows(np.round(np.arccosh(z), 6), "[0.732858+0.674889j 1.469352+2.634236j 1.830195-1.413792j]")
    assert shows(np.round(np.tanh(z), 6), "[ 0.842966+0.195577j -1.014794+0.033813j  0.46947 +0.111621j]")
    assert shows(np.isinf(z / 0), "[ True  True  True]")
    assert shows(np.round(z * 1.26, 1), "[ 1.3+0.6j -2.5+1.3j  0.6-3.8j]")
    assert shows(str(np.array(5) * z[0]), "(5+2.5j)")
    assert shows(error_of(lambda: str(np.floor(z))), "ufunc 'floor' not supported for the input types, and the inputs could not be safely coerced to any supported types according to the casting rule ''safe''")

test "numbers with nan and empty arrays":
    n = np.array([[np.nan, 1.0], [np.nan, 3.0]])
    e = np.zeros((0, 3))
    assert shows(np.nanmax(n), "3.0")
    assert shows(np.nanmax(n, axis=0), "[nan  3.]")
    assert shows(np.nanmin(n, axis=1), "[1. 3.]")
    assert shows(np.nanmax(np.array([np.nan])), "nan")
    assert shows(np.nansum(np.array([1, 2])), "3")
    assert shows(np.nansum(n, axis=0), "[0. 4.]")
    assert shows(np.nanmean(n, axis=0), "[nan  2.]")
    assert shows(np.nanstd(n, axis=0), "[nan  1.]")
    assert shows(np.nanvar(n), "1.0")
    assert shows(np.nanmedian(n, axis=1), "[1. 3.]")
    assert shows(np.nan_to_num(np.array([np.nan, np.inf, 1.0]), nan=-1.0, posinf=9.0), "[-1.  9.  1.]")
    assert shows(np.nan_to_num(np.array([1, 2])), "[1 2]")
    assert shows(np.signbit(np.nan), "False")
    assert shows(e.sum(axis=0), "[0. 0. 0.]")
    assert shows(e.sum(axis=1), "[]")
    assert shows(e.max(axis=1), "[]")
    assert shows(np.quantile(np.array([1.0, np.nan]), 0.5), "nan")
    assert shows(np.take(e, np.zeros(0, dtype=int), axis=1).shape, "(0, 0)")
    assert shows(error_of(lambda: str(e.max(axis=0))), 'zero-size array to reduction operation maximum which has no identity')
    assert shows(error_of(lambda: str(np.zeros((0, 0)).max(axis=0))), 'zero-size array to reduction operation maximum which has no identity')
    assert shows(error_of(lambda: str(np.zeros((0, 4, 0)).argmax(axis=0))), 'attempt to get argmax of an empty sequence')
    assert shows(error_of(lambda: str(np.nanargmax(n, axis=0))), 'All-NaN slice encountered')
    assert shows(error_of(lambda: str(np.nanmax(e))), 'zero-size array to reduction operation fmax which has no identity')
    assert shows(error_of(lambda: str(np.take(e, 0))), 'cannot do a non-empty take from an empty axes.')
    assert shows(error_of(lambda: str(np.histogram(n, 3))), 'autodetected range of [nan, nan] is not finite')
    assert shows(error_of(lambda: str(e.sum(axis=(0, 0)))), "duplicate value in 'axis'")

test "more shapes":
    a = np.arange(24).reshape(2, 3, 4)
    m = np.arange(6).reshape(2, 3)
    v = np.arange(4)
    assert shows(np.rot90(a).shape, "(3, 2, 4)")
    assert shows(np.rot90(a, -1)[0], "[[12 13 14 15]\n [ 0  1  2  3]]")
    assert shows(np.dot(a, np.arange(40).reshape(2, 4, 5)).shape, "(2, 3, 2, 5)")
    assert shows(np.dot(a, np.arange(40).reshape(2, 4, 5))[1, 2], "[[ 670  756  842  928 1014]\n [2390 2476 2562 2648 2734]]")
    assert shows(np.dot([1, 2, 3], a), "[[ 32  38  44  50]\n [104 110 116 122]]")
    assert shows(np.inner(a, m[:, :1] + np.arange(4)), "[[[ 14  32]\n  [ 38 104]\n  [ 62 176]]\n\n [[ 86 248]\n  [110 320]\n  [134 392]]]")
    assert shows(np.column_stack((m, [7, 8])), "[[0 1 2 7]\n [3 4 5 8]]")
    assert shows(np.vstack((m, [1.5, 2, 3])), "[[0.  1.  2. ]\n [3.  4.  5. ]\n [1.5 2.  3. ]]")
    assert shows(np.hstack((1, [2, 3], 4.5)), "[1.  2.  3.  4.5]")
    assert shows(np.diff(np.array([[True, False, True]])), "[[ True  True]]")
    assert shows(np.vander(np.arange(3), 0).shape, "(3, 0)")
    assert shows(np.reshape(a[::2, ::-1], (-1, 2))[0], "[8 9]")
    assert shows(a[:, [0, 1], None, 1:3][1].shape, "(2, 1, 2)")
    assert shows(a.T.strides, "(8, 32, 96)")
    assert shows(np.moveaxis(a, 0, -1).shape, "(3, 4, 2)")
    assert shows(np.swapaxes([[1, 2], [3, 4]], 0, 1), "[[1 3]\n [2 4]]")
    assert shows(np.cross(np.eye(3), [1, 2, 3]), "[[ 0. -3.  2.]\n [ 3.  0. -1.]\n [-2.  1.  0.]]")
    assert shows(np.cross([1, 2, 3], np.eye(3)), "[[ 0.  3. -2.]\n [-3.  0.  1.]\n [ 2. -1.  0.]]")
    assert shows(np.gradient(np.array([1.0, 4, 9, 16]), np.array([0, 1.0, 3, 4])), "[3.         2.83333333 5.5        7.        ]")
    assert shows(np.gradient(m * m)[0], "[[ 9. 15. 21.]\n [ 9. 15. 21.]]")
    assert shows(np.gradient(m * m, axis=1), "[[1. 2. 3.]\n [7. 8. 9.]]")
    assert shows(np.trapezoid(m, axis=0), "[1.5 2.5 3.5]")
    assert shows(np.trapezoid(m, [0, 1, 5]), "[ 6.5 21.5]")
    assert shows(np.correlate([1, 2], [1, 2, 3], "same"), "[8 5 2]")
    assert shows(np.correlate([1, 2, 3], [0, 1], "full"), "[1 2 3 0]")
    assert shows(np.polymul([0, 1, 2], [1, 3]), "[1 5 6]")
    assert shows(np.fft.fftshift(m, axes=1), "[[2 0 1]\n [5 3 4]]")
    assert shows(np.average(np.array([2 ** 40, 1]), weights=np.array([2 ** 40, 1])), "1099511627775.0")
    assert shows(np.array([-1.5, 2.5]) @ np.arange(6.0).reshape(2, 3), "[7.5 8.5 9.5]")
    assert shows(str(np.array(0.123456789012)), "0.123456789012")
    assert shows(repr(np.array(0.123456789012)), "array(0.12345679)")
    assert shows(error_of(lambda: str(np.moveaxis(m, 0, 5))), 'destination: axis 5 is out of bounds for array of dimension 2')
    assert shows(error_of(lambda: str(np.swapaxes(m, 2, 0))), 'axis1: axis 2 is out of bounds for array of dimension 2')
    assert shows(error_of(lambda: str(np.broadcast_to(m, (3, 3)))), 'operands could not be broadcast together with remapped shapes [original->remapped]: (2,3)  and requested shape (3,3)')
    assert shows(error_of(lambda: str(np.dot(m, m))), 'shapes (2,3) and (2,3) not aligned: 3 (dim 1) != 2 (dim 0)')
    assert shows(error_of(lambda: str(np.dot(v, v[1:]))), 'shapes (4,) and (3,) not aligned: 4 (dim 0) != 3 (dim 0)')
    assert shows(error_of(lambda: str(np.inner(m, v))), 'shapes (2,3) and (4,) not aligned: 3 (dim 1) != 4 (dim 0)')
    assert shows(error_of(lambda: str(np.ravel_multi_index((1, 5), (2, 3)))), 'invalid entry in coordinates array')
    assert shows(error_of(lambda: str(np.array_split(v, 2, axis=1))), 'tuple index out of range')
    assert shows(error_of(lambda: str(m[[0, 1], [0, 3]])), 'index 3 is out of bounds for axis 1 with size 3')
    assert shows(error_of(lambda: str(np.delete(m, 5, axis=1))), 'index 5 is out of bounds for axis 1 with size 3')
    assert shows(error_of(lambda: str(np.where(v > 1, m, 0))), 'operands could not be broadcast together with shapes (4,) (2,3) () ')
    assert shows(error_of(lambda: str(int(np.array([1])))), 'only 0-dimensional arrays can be converted to Python scalars')
    assert shows(error_of(lambda: str(np.apply_along_axis(np.sum, 0, np.zeros((2, 0))))), 'Cannot apply_along_axis when any iteration dimensions are 0')

test "views and copies":
    a = np.arange(12).reshape(3, 4)
    b = np.conj(a)
    b[0] = 99
    c = np.ravel(a[:, 1])
    c[:] = 99
    a.flat[::5] = -1
    a.T.flat[1] = 77
    d = a[1:, ::2]
    d *= 2
    e = np.arange(8)
    e[2:] += e[:-2]
    g = np.arange(9).reshape(3, 3)
    g += g.T
    s = np.arange(6.0).reshape(2, 3)
    t = np.asarray(s)
    t[1, 1] = np.nan
    assert shows(a, "[[ -1   1   2   3]\n [154  -1  12   7]\n [ 16   9  -2  11]]")
    assert shows(a.T.flat[1:4], "[154  16   1]")
    assert shows(e, "[ 0  1  2  4  6  8 10 12]")
    assert shows(g, "[[ 0  4  8]\n [ 4  8 12]\n [ 8 12 16]]")
    assert shows(s, "[[ 0.  1.  2.]\n [ 3. nan  5.]]")

test "padding and index helpers":
    m = np.arange(6).reshape(2, 3)
    v = np.array([1.5, -2.25, 0.0])
    b = np.array([[3, 1, 2], [9, 7, 8]])
    a = np.arange(9).reshape(3, 3)
    a[np.tril_indices(3)] = -1
    a[np.diag_indices(3)] += 10
    assert shows(np.pad(v, (1, 2)), "[ 0.    1.5  -2.25  0.    0.    0.  ]")
    assert shows(np.pad(v, 5, mode="reflect"), "[-2.25  1.5  -2.25  0.   -2.25  1.5  -2.25  0.   -2.25  1.5  -2.25  0.\n -2.25]")
    assert shows(np.pad(m, ((1, 0), (0, 2)), mode="wrap"), "[[3 4 5 3 4]\n [0 1 2 0 1]\n [3 4 5 3 4]]")
    assert shows(np.pad(m, 1, constant_values=9), "[[9 9 9 9 9]\n [9 0 1 2 9]\n [9 3 4 5 9]\n [9 9 9 9 9]]")
    assert shows(np.finfo(float).eps, "2.220446049250313e-16")
    assert shows(np.iinfo(np.int8).min, "-128")
    assert shows(np.take_along_axis(b, np.argsort(b, axis=1), axis=1), "[[1 2 3]\n [7 8 9]]")
    assert shows(a, "[[ 9  1  2]\n [-1  9  5]\n [-1 -1  9]]")
    assert shows(np.lexsort(([3, 1, 2, 1], [0, 1, 0, 1])), "[2 0 1 3]")
    assert shows(np.poly([1, 2, 3]), "[ 1. -6. 11. -6.]")
    assert shows(np.polydiv([1.0, -6, 11, -6], [1.0, -1])[0], "[ 1. -5.  6.]")
    assert shows(np.histogram2d([0.1, 0.5, 0.9, 1.0], [1.0, 2.0, 2.0, 3.0], bins=(2, 4))[0], "[[1. 0. 1. 0.]\n [0. 0. 1. 1.]]")
    assert shows(np.sum([1.7, 2.2], dtype=int), "3")
    assert shows(np.clip(v, a_min=-1, a_max=1), "[ 1. -1.  0.]")
    assert shows(np.isin(b, [1, 9], invert=True), "[[ True False  True]\n [False  True  True]]")
    assert shows(np.nanquantile(np.array([1.0, np.nan, 2.0, 4.0]), 0.5), "2.0")
    assert shows(np.divmod(np.array([7, -7]), 2)[1], "[1 1]")
    assert shows(np.full(shape=2, fill_value=3), "[3 3]")

# Checked with random programs against numpy (build/numpy_attack/fz.py); here only that equal seeds give equal numbers
test "binomial numbers above a mean of 30":
    rng = np.random.default_rng(7)
    k = rng.binomial(1000, 0.4, 20000)
    assert abs(k.mean() - 400) < 0.5 and abs(k.std() - 240 ** 0.5) < 0.4 and k.min() > 300 and k.max() < 500

test "matrices of any size and scale":
    rng = np.random.default_rng(3)
    for n, m in [(1, 1), (5, 3), (3, 5), (40, 40), (70, 33)]:
        for unit in [1.0, 1e-170, 1e160]:
            a = rng.normal(0.0, 1.0, (n, m)) * unit
            q, r = np.linalg.qr(a)
            u, s, vt = np.linalg.svd(a, full_matrices=False)
            assert np.abs(q @ r / unit - a / unit).max() < 1e-13 and np.abs((u * (s / unit)) @ vt - a / unit).max() < 1e-13
            assert np.abs(q.T @ q - np.eye(q.shape[1])).max() < 1e-13 and np.abs(u.T @ u - np.eye(u.shape[1])).max() < 1e-13
    for n in [1, 2, 7, 60]:
        a = rng.normal(0.0, 1.0, (n, n))
        h = a + a.T
        w, v = np.linalg.eigh(h)
        assert np.abs(h @ v - v * w).max() < 1e-12 and (np.diff(w) >= 0).all()
    assert (np.linalg.eig(np.zeros((3, 3)))[0] == 0).all()
    for n, d, m in [(2, 5000, 3), (300, 200, 7), (65, 193, 385), (40000, 4, 5)]:
        a = rng.integers(-9, 9, (n, d))
        b = rng.integers(-9, 9, (d, m))
        assert ((a * 1.0) @ (b * 1.0) == a @ b).all()

test "long lists are sorted on all cores":
    rng = np.random.default_rng(9)
    x = np.round(rng.random(100000), 3)
    k = np.argsort(x)
    y = x[k]
    assert (y[1:] >= y[:-1]).all() and (np.sort(x) == y).all()
    assert ((y[1:] > y[:-1]) | (k[1:] > k[:-1])).all()          # equal elements keep their order
    m = x.reshape(100, 1000)
    assert (np.sort(m, axis=1)[7] == np.sort(m[7])).all() and (np.sort(m, axis=0)[:, 3] == np.sort(m[:, 3])).all()
