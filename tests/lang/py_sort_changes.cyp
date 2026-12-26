from __future__ import annotations
# Comparisons that change the list which is being sorted
class P:
    def __init__(self, v: int, what: int):
        self.v = v
        self.what = what
    def __lt__(self, o: P) -> bool:
        global count
        count += 1
        if count == 40:
            if self.what == 1: shared.append(P(-1, 0))
            elif self.what == 4:
                for i in range(1000): shared.append(P(i, 0))
        return self.v < o.v
count = 0
shared: list[P] = []

def attempt(what: int, by_key: bool) -> str:
    global count
    count = 0
    shared.clear()
    for i in range(50): shared.append(P(i * 37 % 50, what))
    try:
        if by_key: shared.sort(key=lambda p: p)
        else: shared.sort()
    except ValueError as e: return str(e)
    return f"{[p.v for p in shared][:5]} {len(shared)}"

def main():
    for by_key in (False, True):
        for what in (0, 1, 4): print(by_key, what, attempt(what, by_key))
main()
