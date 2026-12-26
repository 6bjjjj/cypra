import numpy as np
a = np.arange(24).reshape(2, 3, 4)
print(a[..., 0], a[0, ...], a[..., 1:3].shape, a[1, ..., 2], a[...].shape)
a[..., 0] = -1
print(a)
b = np.zeros((3, 3))
b[...] = 5
b[1, ...] = 7
print(b)
rgb = np.arange(48).reshape(4, 4, 3)
print(rgb[..., :2].shape, rgb[..., ::-1][0, 0], np.dot(rgb[..., :3], [0.25, 0.5, 0.125]))
x = np.linspace(0, 1, 5)
print(x[..., None].shape, x[None, ...].shape, x[..., np.newaxis] * np.array([1, 2]))
print(a[..., [0, 2]].shape, a[..., a[0, 0] > 1].shape)
m = np.array([[1, 2], [3, 4]])
print(m[..., ::-1], m[::-1, ...])
gray = rgb[..., 0] * 0.5 + rgb[..., 1] * 0.25 + rgb[..., 2] * 0.25
print(gray)
# indexes of small integer types
k = np.array([2, 0, 1], dtype=np.uint8)
v = np.array([10.0, 20.0, 30.0])
t = np.arange(9).reshape(3, 3)
print(v[k], t[range(3), k], t[k].shape)
t[range(3), k] -= 1
print(t)
