# csv.reader cuts the fields of a long ASCII text out of the text itself: texts and fields that grow in place meanwhile, lines that change while
# they are read, readers that take turns, lines around the length at which it begins, and an ASCII text that does not know that it is one
import csv, io

def aliases():
    text = "start of a text"
    for i in range(400): text += f",\"field {i} with \"\"many\"\" words {'w' * (i % 40)}\",plain field number {i}" + ("\n" if i % 5 == 4 else "")
    copy = "".join(list(text))
    rows: list[list[str]] = []
    n = 0
    for row in csv.reader(text):
        n += 1
        rows.append(row)
        text += f"tail {n}"                    # the reader has the text of the start
        row[0] += " and more"
        row[-1] += "!" * n
        for i in range(len(row)): row[i] += "+"
    print(len(rows), text[:len(copy)] == copy, text[len(copy):len(copy) + 30], rows[0][0], rows[-1][-1], rows[7])
    whole_ = ""
    for i in range(50): whole_ += "abcdefghij"
    a = [r for r in csv.reader(whole_)][0]
    b = [r for r in csv.reader(whole_)][0]
    a[0] += "AAAA"
    b[0] += "BBBB"
    whole_ += "CCCC"
    print(a[0][-8:], b[0][-8:], whole_[-8:], len(a[0]), len(b[0]), len(whole_))
    q = ""
    for i in range(20): q += "\"abcdefghijklmnopqrstuv\"\"\"\"xyz\","
    c = next(csv.reader(q))
    c[0] += "1"; c[1] += "2"
    print(c[0], c[1], c[2], len(c), q[:30])

# lines that change while they are read, readers that take turns, one that reads itself

def changing():
    lines = ["a,b\n", "c,\"d\n", "e\",f\n"]
    n = 0
    for row in csv.reader(lines):
        n += 1
        if n < 6: lines.append(f"new,{n},\"é{n}\"\"\"\n")
        if n == 2: lines[4] = "\"changed,\"\"line\"\"\",long enough to lie outside\n"
        print(row)
    text = "1,2\n3,\"4\"\"\"\n5,é\n"
    for x, y in zip(csv.reader(text), csv.reader(text + "7,8\n")): print(x, y)
    r = csv.reader("a,b\nc,d\ne,f\ng,\"h")
    for x in r:
        for y in r:
            print(x, y)
            break
    print(next(r, ["end"]))
    inner = "x,\"y,\"\"z\"\"\"\nw,\"1,2\"\n"
    outer = "\"" + inner.replace("\"", "\"\"") + "\",end\n"
    for x in csv.reader(outer):
        for y in csv.reader(x[0]):
            for z in csv.reader(y[1]): print(x[1], y, z)

def lengths():
    bad = 0
    for n in list(range(0, 40)) + list(range(180, 220)) + [1000, 70000]:
        for letter in ["x", "é", "\"\"", ","]:
            for tail in ["", "\n", "\r\n"]:
                line = "1.5,\"" + letter * (n // len(letter.encode())) + "\",end" + tail
                want = [["1.5", (letter * (n // len(letter.encode()))).replace("\"\"", "\""), "end"]]
                rows = [row for row in csv.reader([line])]
                bad += rows != want
                bad += [row for row in csv.reader(line)] != want
                bad += [row for row in csv.reader(io.StringIO(line, newline=""))] != want
                bad += [row for row in csv.reader([line, line])] != want + want
    print("wrong lengths:", bad)

def not_counted():
    rest = "".join([f"{i},\"name \"\"{i}\"\"\",{i * 0.5}\n" for i in range(9000)])
    big = "é" * 100000 + rest + "é" * 100000
    part = big[100000:-100000]          # ASCII behind and in front of others: its characters were not counted
    n = 0
    s = 0.0
    for row in csv.reader(part):
        assert row[1] == f"name \"{row[0]}\"" and int(row[0]) == n
        n += 1
        s += float(row[2])
    print(part == rest, n, s)

aliases()
changing()
lengths()
not_counted()
