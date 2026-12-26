# A variable that is annotated in more than one place is one variable
def branches(a: int) -> int:
    if a == 0: out = [1, 2]
    elif a == 1:
        out: list[int] = []
        out.append(5)
    else:
        out: list[int] = [a] * a
    return len(out)

def again(n: int) -> list[int]:
    total: int = 1
    for i in range(n):
        if i % 2:
            last: int = i
            total: int = total * 2 + last
        else: last: int = -i
    f = lambda: total + last
    total: int = total + 100
    return [total, last, f()]

def tries(s: str) -> str:
    try:
        r: str = str(int(s) + 1)
    except ValueError:
        r: str = "no number"
    finally:
        done: bool = True
    done: bool
    return r + str(done)

for a in range(4): print(branches(a), again(a + 1))
print(tries("41"), tries("x"))
if len("ab") == 2:
    where: str = "here"
else:
    where: str = "there"
print(where)
for k in range(3):
    if k == 1: row: list[int] = [k]
    else: row: list[int] = [k, k]
    print(row, len(row))
def reader() -> str: return where + str(row)
where: str = "last"
print(reader())
