# Lists of one function in programs with threads and parallel loops: on the stack of their thread, given to others as copies
def digits(n: int) -> str:
    text: list[u8] = []
    while n > 0:
        text.append(u8(48 + n % 10))
        n //= 10
    text.reverse()
    return text.decode()

def total(xs: list[int]) -> int:
    t = 0
    for x in xs: t = t * 3 % 1000003 + x
    return t
def grown(xs: list[int], n: int) -> int:
    for i in range(n): xs.append(i)
    return total(xs)

def worker(n: int) -> int:
    t = 0
    for r in range(n):
        xs: list[int] = []
        for i in range(r % 50): xs.append(i * r)
        names = [digits(i + r * 1000) for i in range(r % 7) if i != 3]
        t = (t * 7 + total(xs) + sum(len(s) for s in names)) % 1000003
    return t

def main():
    # the thread gets a copy: what happens to the list afterwards is not seen there
    xs = [1, 2, 3]
    t = spawn grown(xs, 100)
    xs.append(50)
    xs[0] = 9
    print(t.join(), xs, grown(xs, 100) == total(xs), len(xs))
    print([t.join() for t in [spawn worker(300 + i) for i in range(6)]], worker(300))

    # parallel loops read a list of the function around them, and have lists of their own
    data: list[int] = []
    for i in range(500): data.append(i * i % 97)
    out = [0] * 200
    parallel for i in range(200):
        mine: list[int] = []
        for k in range(i % 40): mine.append(data[(i + k) % 500])
        mine += data[i:i + 3]
        out[i] = total(mine)
    print(total(out), out[:5])
    texts = parallel [digits(i * 7919 + 1) for i in range(300)]
    print(texts[7], len("".join(texts)))

    ch = Channel[list[int]](3)
    def feed():
        for r in range(5):
            row: list[int] = []
            for i in range(r * 10): row.append(i + r)
            ch.send(row)
            row.append(-1)
        ch.close()
    f = spawn feed()
    n = 0
    for row in ch:
        row.append(1)
        n += total(row)
    f.join()
    print(n)
main()
later: list[int] = []
for r in range(30):
    later = []
    for i in range(r): later.append(i ^ r)
t = spawn total(later)
later.append(4)
print(t.join(), total(later[:-1]), len(later))
