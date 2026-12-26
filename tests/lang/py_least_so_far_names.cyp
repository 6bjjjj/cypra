# cgen/under.rs: the names of its C variables must not be those of types (u8, u16, u32, u64), whatever number the generator has reached in a function. Every
# function has one text more in front of its loop than the function before it.
def f0(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f1(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f2(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f3(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f4(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f5(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f6(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f7(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f8(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    s = f"{k} {xs[7]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f9(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    s = f"{k} {xs[7]}"
    out.append(len(s))
    s = f"{k} {xs[8]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f10(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    s = f"{k} {xs[7]}"
    out.append(len(s))
    s = f"{k} {xs[8]}"
    out.append(len(s))
    s = f"{k} {xs[9]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f11(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    s = f"{k} {xs[7]}"
    out.append(len(s))
    s = f"{k} {xs[8]}"
    out.append(len(s))
    s = f"{k} {xs[9]}"
    out.append(len(s))
    s = f"{k} {xs[10]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f12(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f13(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f14(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f15(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f16(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f17(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f18(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f19(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f20(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    s = f"{k} {xs[7]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f21(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    s = f"{k} {xs[7]}"
    out.append(len(s))
    s = f"{k} {xs[8]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f22(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    s = f"{k} {xs[7]}"
    out.append(len(s))
    s = f"{k} {xs[8]}"
    out.append(len(s))
    s = f"{k} {xs[9]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
def f23(k: int) -> list[int]:
    xs = [0] * 120
    for i in range(120): xs[i] = (i * 37 + k) % 101 + 5
    out: list[int] = []
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    for q in range(k): out.append(q)
    s = f"{k} {xs[0]}"
    out.append(len(s))
    s = f"{k} {xs[1]}"
    out.append(len(s))
    s = f"{k} {xs[2]}"
    out.append(len(s))
    s = f"{k} {xs[3]}"
    out.append(len(s))
    s = f"{k} {xs[4]}"
    out.append(len(s))
    s = f"{k} {xs[5]}"
    out.append(len(s))
    s = f"{k} {xs[6]}"
    out.append(len(s))
    s = f"{k} {xs[7]}"
    out.append(len(s))
    s = f"{k} {xs[8]}"
    out.append(len(s))
    s = f"{k} {xs[9]}"
    out.append(len(s))
    s = f"{k} {xs[10]}"
    out.append(len(s))
    low, at = 1000, 0
    for i, x in enumerate(xs):
        if x < low:
            low, at = x, i
            if x == 5: break
    return out + [low, at]
for k in range(5): print(f0(k), f1(k), f2(k), f3(k), f4(k), f5(k), f6(k), f7(k), f8(k), f9(k), f10(k), f11(k), f12(k), f13(k), f14(k), f15(k), f16(k), f17(k), f18(k), f19(k), f20(k), f21(k), f22(k), f23(k))
