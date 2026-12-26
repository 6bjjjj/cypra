# Two objects have the same large text and list after copy.copy(): when one of them gets new ones, the other one keeps them
import copy

N = 60000
def text(k: int) -> str: return chr(97 + k % 26) * (N + k)
def numbers(k: int) -> list[int]: return [k] * (N // 4 + k)
def total_seen(s: str) -> str: return f"{len(s)} {s[0]} {s.count(s[0])}"
def tally_seen(xs: list[int]) -> str:
    t = 0
    for x in xs: t += x
    return f"{len(xs)} {xs[0]} {t}"
def fill() -> int: return sum(len("#" * (N + 7 * i)) + len([-9] * (N // 4 + i)) for i in range(6))

class Twin:
    shown: str = ""
    row: list[int] = []
    def step(self, k: int):
        self.shown = text(k)
        self.row = numbers(k)
def twins():
    a = Twin()
    a.step(1)
    b = copy.copy(a)
    a.step(2)
    if fill() < 0: print("never")
    print(total_seen(b.shown), tally_seen(b.row), total_seen(a.shown), tally_seen(a.row))

twins()
