# numpy written in Cypra. This file is also a Python program: with Python and numpy it prints the same.
import numpy as np

print("arrays")
a = np.arange(12).reshape(3, 4)
print(a)
print(a[1], a[:, 1], a[1:, ::2], a.T.shape, sep="\n")
print("even numbers:", a[a % 2 == 0], "column means:", a.mean(axis=0))
print(a / a.sum(axis=1, keepdims=True))

# views share their memory
b = a[1]
b[:] = 0
a[:, 3] += 100
print(a)

print("a fitted line")
rng = np.random.default_rng(42)
x = np.linspace(0, 10, 50)
y = 3 * x + 2 + rng.normal(scale=0.5, size=50)
design = np.column_stack((x, np.ones(50)))
coef, residual, rank, sv = np.linalg.lstsq(design, y)
print(np.round(coef, 3), rank)

print("equations")
m = np.array([[4.0, 1.0, 0.0], [1.0, 3.0, 1.0], [0.0, 1.0, 2.0]])
v = np.array([1.0, 2.0, 3.0])
s = np.linalg.solve(m, v)
print(s, np.allclose(m @ s, v), round(np.linalg.det(m), 6))
values, vectors = np.linalg.eigh(m)
print(values, np.allclose(m @ vectors, vectors * values))

print("frequencies")
t = np.arange(256) / 256
signal = np.sin(2 * np.pi * 10 * t) + 0.5 * np.sin(2 * np.pi * 40 * t)
power = np.abs(np.fft.rfft(signal)) ** 2
print(np.argsort(power)[::-1][:2], np.fft.rfftfreq(256, 1 / 256)[10])

# a small neural network that learns XOR
class Net:
    w1: np.ndarray[float, (int, int)]
    w2: np.ndarray[float, (int, int)]
    b1: np.ndarray[float, (int,)]
    b2: np.ndarray[float, (int,)]
    def __init__(self, hidden: int, seed: int):
        r = np.random.default_rng(seed)
        self.w1 = r.normal(size=(2, hidden))
        self.w2 = r.normal(size=(hidden, 1))
        self.b1 = np.zeros(hidden)
        self.b2 = np.zeros(1)
    def forward(self, x: np.ndarray[float, (int, int)]) -> (np.ndarray[float, (int, int)], np.ndarray[float, (int, int)]):
        h = np.tanh(x @ self.w1 + self.b1)
        return (h, 1 / (1 + np.exp(-(h @ self.w2 + self.b2))))
    def train(self, x: np.ndarray[float, (int, int)], y: np.ndarray[float, (int, int)], rate: float) -> float:
        h, out = self.forward(x)
        d2 = out - y
        d1 = (d2 @ self.w2.T) * (1 - h ** 2)
        self.w2 -= rate * (h.T @ d2)
        self.b2 -= rate * d2.sum(axis=0)
        self.w1 -= rate * (x.T @ d1)
        self.b1 -= rate * d1.sum(axis=0)
        return -np.mean(y * np.log(out) + (1 - y) * np.log(1 - out))

print("a neural network")
inputs = np.array([[0.0, 0.0], [0.0, 1.0], [1.0, 0.0], [1.0, 1.0]])
target = np.array([[0.0], [1.0], [1.0], [0.0]])
net = Net(8, 1)
for step in range(2001):
    loss = net.train(inputs, target, 0.5)
    if step % 500 == 0: print(step, round(loss, 5))
print(net.forward(inputs)[1].round().ravel())
