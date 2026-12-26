# EXPECTED: Num(1) Num(2)
# ACTUAL:   access violation: the capture 'e' overwrites the subject before the next field is read
enum E:
    Num(v: int)
    Add(l: E, r: E)
def main():
    e = E.Add(E.Num(1), E.Num(2))
    match e:
        case Add(e, r): print(e, r)
        case _: pass
