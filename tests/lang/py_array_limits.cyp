# array.array: the smallest and largest number of every code, also of 64 bits
from array import array

def limits(a, low: int, high: int):
    a.append(low)
    a.append(high)
    a.append(0)
    a[1] = high
    a.insert(1, low)
    a.extend([low, high])
    print(a.typecode, a.itemsize, len(a), a[0], a[2], a.pop(), a.pop(0), a.tolist())
    for bad in [low - 1 if low > -9223372036854775807 else 0, high + 1 if high < 9223372036854775807 else 0]:
        if bad == 0: continue
        try: a.append(bad)
        except OverflowError: print("OverflowError")
limits(array("b"), -128, 127)
limits(array("h"), -32768, 32767)
limits(array("i"), -2147483648, 2147483647)
limits(array("q"), -9223372036854775807 - 1, 9223372036854775807)
limits(array("B"), 0, 255)
limits(array("H"), 0, 65535)
limits(array("I"), 0, 4294967295)
limits(array("Q"), 0, 9223372036854775807)
q = array("q", [5, -6, 7])
for i in range(1000): q.append(i * -4611686018427387 % 4611686018427387904 - i)
print(len(q), q[-1], sum(q[:5]), q.count(7), q.index(-6), q[1:3].tolist())
