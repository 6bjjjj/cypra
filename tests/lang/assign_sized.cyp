# Several values at once for places with numbers of a fixed size
xs: list[u8] = [0, 0]
ys: list[i16] = [0, 0]
xs[0], ys[1] = 2, -1
class P:
    a: u16 = 1
    b: f32 = 0.5
p = P()
p.a, p.b = 65535, 2.5
print(xs, ys, p.a, p.b)
xs[0], xs[1] = xs[1], xs[0]
i, xs[i] = 1, 9
print(xs, i)
