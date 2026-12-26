A, B = 7, 2
C = A * B + 1
D = -7 // 2
E = 7 // -2
F = 2 ** 10
G = 1.5 * 2.0
H = A / B
BIG = 9223372036854775807
if A > 3: K = 5
else: K = 6
n = 0
for i in range(3): n += i
m = 1
def bump():
    global m
    m = 9
bump()
(w := 4)
w2 = w + 1
def show(): return (A, B, C, D, E, F, G, H, BIG, K, n, m, w, w2)
print(show())
parallel for i in range(10): m += i
print(m)
