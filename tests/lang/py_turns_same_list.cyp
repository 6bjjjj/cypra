# Numbers that take turns, state[i % 8], where the loop walks over the same list, over a part of it, or over another one (cgen/turns.rs reads eight
# elements at once only when the lists are different ones)
def mix(state, data):
    for i, x in enumerate(data):
        h = state[i % 8]
        h = (h * 33 + x) % 1000003
        state[i % 8] = h
    return state

def fold(state, data):
    for i, x in enumerate(data): state[i & 3] = state[i & 3] * 5 % 65521 + x
    return state

def two(state, a, b):
    for i, (x, y) in enumerate(zip(a, b)):
        state[i % 8] = (state[i % 8] ^ x) + (y & 1023)
    return state

s = list(range(1, 9))
print(mix(s, s))
print(mix(s, s[:]))
long = list(range(40))
print(mix(long, long))
print(fold(long, long), long[:9])
print(mix([7] * 8, long), mix([7] * 8, long[3:20]), mix([1] * 8, []))
print(two([0] * 8, long, long), two(long, long, [3] * 40)[:10], two(long, [9] * 40, long)[:10])
rows = [[k * j % 251 for j in range(50)] for k in range(4)]
for r in rows: print(sum(mix(rows[0], r)), end=" ")
print()
for r in rows: print(sum(fold(r, rows[1])), end=" ")
print()
