import sys
class M:
    n: int
    def __getitem__(self, k):
        if isinstance(k, EllipsisType): return "all"
        if isinstance(k, tuple):
            if isinstance(k[0], EllipsisType): return f"rest {k[1]}"
        return "other"
m = M(1)
print(m[...], m[..., 1], m[2], ..., Ellipsis)
def g(s: tuple[()]) -> int: return 5
print(g(()), isinstance((), tuple[()]), isinstance((1,), tuple[()]))
def todo(x): ...
def later(x: int):
    ...
todo(1); later(2)
print("ready", flush=True)
print("a", "b", file=sys.stderr, flush=True)
print(1, 2, flush=len("a") > 1)
class E: ...
print(isinstance(E(), E))
