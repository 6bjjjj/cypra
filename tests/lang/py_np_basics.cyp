import numpy as np
a = np.array([1, 2, 3])
print(type(a).__name__, a.shape, a[0], a[1], a[2])
a[0] = 5
print(a)
b = np.array([[1, 2, 3], [4, 5, 6]])
print(b.shape, b[0, 0], b[0, 1], b[1, 0], b.ndim, b.size, b.dtype, len(b))
print(np.zeros((2, 2)), np.ones((1, 2)), np.full((2, 2), 7), np.eye(2))
np.random.seed(0)
print(np.random.random((2, 2)))
a = np.array([[1, 2, 3, 4], [5, 6, 7, 8], [9, 10, 11, 12]])
b = a[:2, 1:3]
b[0, 0] = 77
print(a[0, 1], a[1, :], a[1:2, :], a[:, 1], a[[0, 1, 2], [0, 1, 0]], np.array([a[0, 0], a[1, 1], a[2, 0]]))
idx = np.array([0, 2, 0])
a[np.arange(3), idx] += 10
print(a, a > 6, a[a > 6])
x = np.array([[1, 2], [3, 4]], dtype=np.float64)
y = np.array([[5, 6], [7, 8]], dtype=np.float64)
print(x + y, np.add(x, y), x - y, x * y, x / y, np.sqrt(x), x.dot(y), np.dot(x, y), x @ y)
print(np.sum(x), np.sum(x, axis=0), np.sum(x, axis=1), x.T)
x = np.array([[1, 2, 3], [4, 5, 6], [7, 8, 9], [10, 11, 12]])
v = np.array([1, 0, 1])
y = np.empty_like(x)
for i in range(4):
    y[i, :] = x[i, :] + v
print(y, np.tile(v, (4, 1)), x + v)
v = np.array([1, 2, 3])
w = np.array([4, 5])
print(np.reshape(v, (3, 1)) * w, (x.T + np.array([1, 2, 3, 4])).T, x * 2)
for row in x: print(row.sum(), end=" ")
print()
for i, j in np.ndindex(2, 2): print(i, j, x[i, j], end="; ")
print()
print(np.arange(10)[::-1], np.arange(10)[2:8:2], np.arange(5) ** 2, np.any(x > 11), np.all(x > 0), np.nonzero([1, 2, 0, 0, 4, 0]))
print(x.reshape(2, -1), x.flatten(), x.ravel()[:3], np.where(x > 5, x, 0), x.max(axis=0), x.argmax(), np.cumsum(v), np.sort([3, 1, 2]), np.argsort([3, 1, 2]))
print(np.concatenate((a[:1], x), axis=0) if a.shape[1] == x.shape[1] else "different", np.vstack((v, v)), np.hstack((v, w)), np.split(np.arange(9), 3), np.array_split(np.arange(7), 3))
print(np.isnan(np.array([1, np.nan])), np.nan == np.nan, 0.3 == 3 * 0.1, np.isclose(0.3, 3 * 0.1), np.allclose([1e10, 1e-7], [1.00001e10, 1e-8]))
print(np.linspace(0, 1, 11)[1:-1], np.pad(np.ones((3, 3)), pad_width=1, mode='constant', constant_values=0), np.diag(1 + np.arange(4), k=-1))
Z = np.zeros((8, 8), dtype=int)
Z[1::2, ::2] = 1
Z[::2, 1::2] = 1
print(Z, np.tile(np.array([[0, 1], [1, 0]]), (2, 2)))
Z = np.random.random((5, 5))
print(((Z - np.mean(Z)) / np.std(Z)).round(4)[0], np.intersect1d([1, 2, 3], [2, 3, 4]), np.unique([1, 1, 2]), np.bincount([0, 1, 1]), np.outer(v, v), np.cross([1, 0, 0], [0, 1, 0]))
print(np.array2string(np.array([1.5, 2.25]), precision=1, separator=", "), np.array([1e-10, 1]), np.array([1e10, 1]), np.array([[1.5, -2], [3, 4]]), np.array([True, False]), repr(np.array([1.0, 2])))
