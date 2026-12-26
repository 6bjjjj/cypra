# list[u8] and other lists that only one function knows: filled piece by piece, read in between, decoded, joined
import sys

def word(n: int, start: int) -> str:
    letters: list[u8] = bytearray()
    for i in range(n):
        letters.append(u8(97 + (start + i * 7) % 26))
    return letters.decode()

# the elements outgrow the memory on the stack, and the variable is used again in every round
def lines(count: int) -> list[str]:
    out: list[str] = []
    line: list[u8] = bytearray()
    for i in range(count):
        line = bytearray()
        for k in range(i % 5 * 60):
            line.append(u8(48 + (i + k) % 10))
        line += b"|"
        line += str(i * i - 40).encode()
        line += b" / "
        line += b""
        line.extend(b"12")
        out.append(line.decode())
    print(len(line), line[-3:].decode())
    return out

def growth(n: int):
    xs: list[int] = []
    for i in range(n):
        xs.append(i * 3)
        if i % 100 == 99:
            xs.pop()
            xs.insert(5, -i)
            del xs[7]
        if i % 1000 == 999:
            xs = xs[len(xs) // 2:]
    print(len(xs), sum(xs), xs[:8], xs[-3:])
    xs.sort()
    xs.reverse()
    print(xs[:5], min(xs), xs.count(-99), 30 in xs)

# the new value is made from the old one
def from_itself():
    v = [1, 2, 3]
    v = [v[2], v[0], len(v)]
    print(v)
    v = v + [9]
    print(v)
    v = v[1:]
    print(v)
    v = [x * 2 for x in v if x > 0]
    print(v)
    v = [x + 1 for x in v]
    print(v)
    v = v * 3
    print(v)
    v += v
    print(v, len(v))
    v += v[2:4]
    v += [v[0], v[-1]]
    print(v[-5:])
    v = list(v)
    v.extend(v[:3])
    print(len(v), v[-4:])

def objects():
    names: list[str] = []
    for r in range(3):
        names = []
        for i in range(r * 20 + 2):
            names.append("n" + str(i))
        print(",".join(names)[-20:], len(names))
        while names:
            last = names.pop()
            if last.endswith("1"): break
        names += [last, "x"]
        print(names[-2:], len(names))
    pairs: list[tuple[int, str]] = []
    for i in range(40): pairs.append((i % 7, str(i)))
    pairs.sort()
    print(pairs[:4], pairs[-1])
    nested: list[list[int]] = []
    for i in range(20):
        row = [i] * (i % 4)
        row.append(-i)
        nested.append(row)
    print(nested[3], nested[18], len(nested))

def look(data: bytes) -> int:
    h = 7
    for b in data: h = (h * 31 + int(b)) % 1000003
    return h
def fill(out: list[u8], n: int):
    for i in range(n): out.append(u8(65 + i % 26))
def swap(a: list[u8]):
    a[0], a[-1] = a[-1], a[0]

# other functions look at the list and change it
def passed(n: int) -> str:
    buf: list[u8] = bytearray(b"<>")
    fill(buf, n)
    swap(buf)
    x = look(buf)
    fill(buf, 3)
    buf.reverse()
    return buf.decode() + str(x) + str(look(buf[2:5])) + str(look(b"abc"))

class Bad(Exception): pass

# an exception in the middle: the list is as it was when it happened
def failing(limit: int) -> int:
    seen: list[int] = []
    text: list[u8] = bytearray()
    for i in range(300):
        try:
            seen.append(i)
            text += str(i).encode()
            if i % limit == limit - 1: raise Bad("x")
            seen.append(-i)
        except Bad:
            text += b"!"
            seen.append(1000)
        finally:
            text.append(46)
    print(len(seen), sum(seen), len(text), text[:24].decode(), text[-9:].decode())
    try:
        seen = []
        for i in range(50):
            seen.append(10 // (20 - i))
    except ZeroDivisionError:
        print("division", len(seen), seen[-1])
    return len(seen)

def parts(data: bytes):
    print(data[2:5] == b"cde", data[:3] == b"abd", b"xyz" == data[-3:], data[1:1] == b"", data[2:4].decode(), data[-4:].decode(), data[5:2].decode() == "")
    out: list[u8] = bytearray()
    out += data[3:6]
    out += data
    out += out[1:3]
    out.extend([33, 34, 35])
    print(out.decode(), len(out), out != data, out[:3] != data[:3])

def recursive(n: int, path: str) -> int:
    here: list[int] = []
    for i in range(n): here.append(i + len(path))
    total = sum(here)
    for i in here[:2]:
        if n > 0: total += recursive(n - 1, path + str(i % 10))
    return total + len(here)

def early(xs: list[int]) -> list[int]:
    found: list[int] = []
    for x in xs:
        if x < 0: return [len(found)] + found
        found = [x] + found
        if len(found) > 5: found = []
    return found

def constants():
    total = 0
    for i in range(5):
        table = [3, 1, 4, 1, 5, 9, 2, 6]
        table[i] += i
        table.append(i)
        zero = [0] * (i * 30)
        zero.append(1)
        big = [i] * 200
        total += sum(table) + len(zero) + sum(zero) + sum(big)
    print(total)

for i in range(4): print(word(i * 9, i), end=" ")
print()
ls = lines(23)
print(ls[0], ls[4][-20:], ls[-1], sum(len(s) for s in ls))
growth(5000)
from_itself()
objects()
print(passed(0), passed(5), passed(100)[-30:], passed(300)[:10])
print(failing(7), failing(299))
parts(b"abcdefgxyz")
print(recursive(7, ""))
print(early([1, 2, 3]), early([1, 2, -1, 5]), early(list(range(10))), early([]))
constants()
