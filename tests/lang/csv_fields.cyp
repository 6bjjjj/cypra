# csv.reader takes the fields of an ASCII text out of the text itself and others out of its bytes: both forms, fields of every length at every place,
# also at the very end of the text, as a whole text and line by line
import csv, io, random

def quoted(s: str, always: bool) -> str:
    if always or "," in s or "\"" in s or "\n" in s or "\r" in s: return "\"" + s.replace("\"", "\"\"") + "\""
    return s

def check(rows: list[list[str]], end: str, last: bool, always: int) -> int:
    lines: list[str] = []
    for row in rows:
        if len(row) == 1 and row[0] == "": lines.append("\"\"")
        else: lines.append(",".join([quoted(s, always == 1 or always == 2 and random.randrange(3) == 0) for s in row]))
    text = end.join(lines) + (end if last or rows and not rows[-1] else "")
    a = [row for row in csv.reader(text)]
    b = list(csv.reader(io.StringIO(text, newline="")))
    if a != rows or b != rows:
        print("WRONG", repr(text), rows, a, b)
        return 1
    return 0

random.seed(5)
wrong = 0
for turn in range(6000):
    letters = ["abc,", "0123456789.-", "ab\"", "x\"\"\n,", "a\r\n", "aé€,", "é\"\n", "😀b,"][turn % 8]
    longest = [3, 9, 17, 40][turn // 8 % 4]
    rows = [["".join([random.choice(letters) for _ in range(random.randrange(longest))]) for _ in range(random.randrange(7))] for _ in range(1 + random.randrange(4))]
    wrong += check(rows, "\n" if turn % 3 else "\r\n", turn % 2 == 0, turn % 5 % 3)
print("wrong:", wrong)

# texts that go to the careful reader, and other delimiters and quotes
for number, text in enumerate(["a,\"b\"c,d\n1,2\n", "a,\"b", "\"a\"\"", "\"\"\"\",\"\"\"\"\"\"", ",\n,", "\n\n", "\"a\nb\",c\nd", "", ",", "\"", "x\"y,z\"\"\n", "\"a\" ,b\n"]):
    print(number, list(csv.reader(text)), list(csv.reader(io.StringIO(text))))
for text in ["a;'b;''c''';d\n", "é;'€;''';", "a\tb;c"]:
    print(list(csv.reader(text, delimiter=";", quotechar="'")), list(csv.reader(text, delimiter="\t", quoting=csv.QUOTE_NONE)), list(csv.reader(text, delimiter="\t", quotechar="", quoting=csv.QUOTE_NONE)))
try: print(list(csv.reader("a\rb,c\n")))
except csv.Error as e: print("csv.Error:", e)
# rows are lists of their own, and a field that is kept does not change
kept: list[str] = []
for row in csv.reader("".join([f"{i},\"long field number {i} with \"\"quotes\"\"\",{i * 0.5}\n" for i in range(1000)])):
    row.append("more")
    if int(row[0]) % 250 == 3: kept.append(row[1])
    assert len(row) == 4 and float(row[2]) == int(row[0]) * 0.5
print(kept)
