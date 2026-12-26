# csv.records() gives the same fields as csv.reader(), also for records that only the careful reader understands
import csv, random

def refused(rows) -> bool:
    try:
        for r in rows: pass
        return False
    except csv.Error: return True

def check(text: str, delimiter: str = ",", quotechar: str = "\"", skip: bool = False, quoting: int = csv.QUOTE_MINIMAL) -> int:
    rows = list(csv.reader(text, delimiter=delimiter, quotechar=quotechar, skipinitialspace=skip, quoting=quoting))
    got = [r.fields() for r in csv.records(text, delimiter=delimiter, quotechar=quotechar, skipinitialspace=skip, quoting=quoting)]
    assert got == rows, f"{text!r}: {got} instead of {rows}"
    return len(got)

random.seed(7)
count = 0
for part in ["ab,\"\n", "a,\"\n\r", "xé,\"\n ", "a;'\n,", "\",\n", "1.5,\"\r\n"]:
    for i in range(1500):
        text = "".join([random.choice(part) for _ in range(random.randrange(24))])
        try: count += check(text)
        except csv.Error: assert refused(csv.reader(text)) and refused(csv.records(text)), repr(text)
        count += check(text.replace("\r", ""), ";", "'") + check(text.replace("\r", ""), skip=True) + check(text.replace("\r", ""), quoting=csv.QUOTE_NONE)
print(count > 10000)

for r in csv.records("name,\"a \"\"b\"\"\",é\r\n\r\n1,2\n\"x\ny\",\"\",z"):
    print(len(r), [x.replace("\n", "|") for x in r], r[-1] if len(r) else "empty")
long = "\n".join([f"{i},\"long text, number \"\"{i}\"\" and more of it\",{i / 7}" for i in range(3000)])
total = 0.0
kept: list[str] = []
for r in csv.records(long):
    total += float(r[2])
    if int(r[0]) % 1000 == 0: kept.append(r[1])
print(round(total, 6), kept)
for r in csv.records(",".join([str(i) for i in range(100)])): print(len(r), r[99], sum(int(x) for x in r))
for r in csv.records("a,b"):
    try: print(r[2])
    except IndexError as e: print("IndexError:", e)
print([r.fields() for r in csv.records("")], [r.fields() for r in csv.records("\n\na")])
