# Shifts by the variable of a short loop, and by counters whose range the compiler can work out (cgen/few.rs shifts_by, cgen/ops.rs): the same bits, and
# the same errors where the amount is not allowed.
def bits_of(data):
    out = []
    for byte in data:
        for k in reversed(range(8)): out.append(byte >> k & 1)
    return out

def bytes_of(bits):
    out, byte, place = [], 0, 0
    for b in bits:
        if b: byte |= 1 << (7 - place)
        place += 1
        if place == 8:
            out.append(byte)
            byte = place = 0
    if place > 0: out.append(byte)
    return out

def early(data, most):              # leaves the short loop in the middle, goes on, and has an else
    seen, ends = 0, 0
    for x in data:
        for k in range(8):
            if seen >= most: break
            seen += 1
            if x >> k & 1 == 0: continue
            ends = (ends * 3 + k) % 1000003
        else: ends += 1
    return seen, ends, k

def steps(x):
    r = []
    for k in range(0, 16, 2): r.append(x >> k)
    for k in range(8): r.append(x << k)
    for k in reversed(range(1, 8, 3)): r.append(1 << k)
    for k in range(5, 5): r.append(k)
    return r

def changed(x):                     # the variable gets another value in the round
    r = []
    for k in range(6):
        k = k * 11
        r.append(x >> k)
    return r

def error(f, x, k):
    try: return str(f(x, k))
    except (ValueError, OverflowError) as e: return type(e).__name__

def left(x, k): return x << k
def right(x, k): return x >> k
def down_to(x, start):              # the amount becomes negative
    r = 0
    for k in range(start, start - 6, -1): r += x >> k
    return r
def ring(rounds, size, first):      # a counter that starts outside of its ring never comes back
    place, r = first, 0
    for i in range(rounds):
        r = (r * 7 + (1 << (size - 1 - place if place < size else 0))) % 1000003
        place += 1
        if place == size: place = 0
    return r, place

data = [i * 37 % 256 for i in range(300)]
b = bits_of(data)
print(len(b), sum(b), b[:24], bytes_of(b) == data, bytes_of(b[:21]))
print(early(data, 2000), early(data, 0), early([], 5) if False else 0)
print(steps(12345), steps(-12345), steps(0))
print(changed(2 ** 40 + 12345), changed(-5))
print([error(left, 3, k) for k in (0, 1, 40)], error(left, 1, -1), error(right, 1, -1), error(right, -9, 70), error(right, 9, 64))
print(error(down_to, 1000, 9), error(down_to, 1000, 4), error(down_to, 1000, 5))
print(ring(100, 8, 0), ring(100, 8, 3), ring(50, 8, 9), ring(100, 5, 0))
