# Lists that only one place of the program knows give their memory back or take over that of others (cgen/own.rs, sites/headers.rs, regions.rs). Each part is a
# program that had printed something else: a text that took the bytes of a list, a list in the arguments of a call, a place that is computed, a second name,
# a list that is cut while a loop goes over a part of it, a generator whose end replaces the list.

# decode_last
# A function fills a large bytearray and returns it as text
def letters_decode_last(n: int) -> str:
    b = bytearray()
    for i in range(n): b.append(97 + i % 26)
    return b.decode()

def main_decode_last():
    kept = [letters_decode_last(100000) for k in range(4)]
    other = [[k] * 100000 for k in range(4)]
    print([s[:5] == "abcde" for s in kept], [sum(x) for x in other])
main_decode_last()

# hex_twice
def make_hex_twice(n, k):
    b_hex_twice = bytearray(n)
    for i in range(n): b_hex_twice[i] = (i * k) % 251
    return b_hex_twice.hex()
a_hex_twice = make_hex_twice(20000, 3)
b_hex_twice = make_hex_twice(20000, 5)
print(a_hex_twice == make_hex_twice(20000, 3), a_hex_twice[:8], b_hex_twice[:8])

# own_list_in_argument
# The argument of a call is a sorted list that only this expression knows. It grows inside the region of the call.
def label_own_list_in_argument(n: int, most: int) -> str:
    t = [str(i) * 5 for i in range(300)]
    return t[n] + " " + str(most)

def main_own_list_in_argument():
    kept: list[list[int]] = []
    names: list[str] = []
    for k in range(5):
        names.append(label_own_list_in_argument(k, sorted([(i * k) % 13 for i in range(200)])[-1]))
        kept.append([7] * 200)
    print([sum(row) for row in kept], names[-1])
main_own_list_in_argument()

# own_list_in_argument_number
# The same with a call whose result is a number
def weight_own_list_in_argument_number(n: int, most: int) -> int:
    t = [str(i) * 5 for i in range(300)]
    return len(t[n]) + most

def main_own_list_in_argument_number():
    kept: list[list[int]] = []
    s = 0
    for k in range(5):
        s += weight_own_list_in_argument_number(k, sorted([(i * k) % 13 for i in range(200)])[-1])
        kept.append([7] * 200)
    print([sum(row) for row in kept], s)
main_own_list_in_argument_number()

# place_twice
class A_place_twice:
    def __init__(self): self.items = [1]
class Pool_place_twice:
    def __init__(self):
        self.all = [A_place_twice(), A_place_twice(), A_place_twice(), A_place_twice()]
        self.n = 0
    def get(self):
        self.n += 1
        return self.all[self.n]
p_place_twice = Pool_place_twice()
p_place_twice.get().items = [7, 8]
print(p_place_twice.n, [len(a.items) for a in p_place_twice.all])

# walrus
class A_walrus:
    def __init__(self): self.items = [0]
    def fill(self):
        self.items = (tmp := [1, 2, 3])
        tmp.append(4)
a_walrus = A_walrus()
a_walrus.fill()
print(a_walrus.items)

# part_cut
def f_part_cut(n):
    xs = [i for i in range(n)]
    s = 0
    for x in xs[1:]:
        s = s * 10 + x
        if x == 3: xs = xs[2:]
    return s
def g_part_cut(n):
    xs = [i for i in range(n)]
    s = 0
    for x in xs[1:]:
        s += x
        if x == 3: xs = []
    return s
print(f_part_cut(9), g_part_cut(100000), sum(range(1, 100000)))

# gen_close
class Q_gen_close:
    def __init__(self): self.xs = [1, 2, 3, 4]
q_gen_close = Q_gen_close()
def gen_gen_close():
    try: yield 1
    finally: q_gen_close.xs = [50, 60, 70, 80]
def go_gen_close():
    g = gen_gen_close()
    next(g)
    for x in q_gen_close.xs:
        print(x)
        if x == 2: g.close()
go_gen_close()
