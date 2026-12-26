# json.dumps of many short texts: the buffer is full at every distance from the end of a text, and what lies behind it stays as it is
import json
import hashlib

def digest(s: str) -> str: return hashlib.md5(s.encode()).hexdigest()

letters = "abcdefghijklmnopqrstuvwxyz"

def by_hand(xs: list[str], comma: str) -> str: return "[" + comma.join(['"' + x + '"' for x in xs]) + "]"

# a first text of every length moves the short ones over the places where the buffer grows
def fills() -> int:
    wrong = 0
    keep: list[list[int]] = []
    for lead in range(0, 270):
        for n in range(0, 9):
            xs = ["x" * lead] + [letters[:n]] * 40
            keep.append([lead, n, lead * n])
            if json.dumps(xs, separators=(",", ":")) != by_hand(xs, ","): wrong += 1
    for k in keep: wrong += k != [k[0], k[1], k[0] * k[1]]
    return wrong

def growing() -> int:
    wrong = 0
    others: list[str] = []
    for n in range(1, 7):
        for many in [30, 33, 60, 127, 128, 129, 500, 1000, 4000, 9000, 40000]:
            xs = [letters[:n]] * many
            others.append("a neighbour " + str(n) + " of " + str(many))
            if json.dumps(xs, separators=("", "")) != by_hand(xs, ""): wrong += 1
    print(digest("".join(others)))
    return wrong

def names():
    for many in [1, 10, 50, 200, 3000]:
        d = {str(k): str(k * 7) for k in range(many)}
        for sort in [False, True]:
            print(many, sort, digest(json.dumps(d, sort_keys=sort)), digest(json.dumps(d, sort_keys=sort, separators=("", ""))), digest(json.dumps(d, sort_keys=sort, indent=1)))

print(fills())
print(growing())
names()
