# A step of 0 raises, whether the compiler knows it or not, wherever the range stands
from itertools import chain
z = 0
y = [0]
def t(name: str, f) -> None:
    try: print(name, f())
    except ValueError as e: print(name, type(e).__name__, e)
def loop(s: int) -> int:
    n = 0
    for i in range(1, 5, s): n += i
    return n
def known() -> int: # (range(1, 5, 0) itself is refused by the compiler)
    n = 0
    for i in range(1, 5, 0 * z): n += i
    return n
def back() -> int:
    n = 0
    for i in reversed(range(1, 5, z)): n += i
    return n
def unused() -> str:
    x = range(1, 5, z)
    return "no exception"
def stands() -> str:
    range(5, 1, z)
    return "no exception"
def made(s: int): yield from range(1, 5, s)
t("loop", lambda: loop(z)); t("loop y", lambda: loop(y[0])); t("known", known); t("back", back); t("unused", unused); t("stands", stands)
t("list", lambda: list(range(1, 5, z))); t("list y", lambda: list(range(1, 5, y[0]))); t("len", lambda: len(range(1, 5, z))); t("sum", lambda: sum(range(1, 5, z)))
t("comp", lambda: [i * 2 for i in range(1, 5, 0 * z)]); t("set", lambda: {i for i in range(1, 5, y[0])}); t("gen", lambda: sum(i for i in range(1, 5, z))); t("yield", lambda: list(made(0)))
t("in", lambda: 3 in range(1, 5, z)); t("zip", lambda: list(zip(range(1, 5, z), [1, 2]))); t("chain", lambda: list(chain(range(1, 5, z), [1]))); t("fine", lambda: list(range(5, 1, -2)))
