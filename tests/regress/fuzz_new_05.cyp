# rejects-valid: three un-annotated functions meet in a nested conditional expression (two are accepted)
# expected: prints -10 10 50
# happens:  error: both branches of this conditional expression must have the same type, not function neg and fn(?) -> ?
def neg(x): return -x
def ident(x): return x
def j2(k: int):
    f = neg if k == 0 else ident if k == 1 else (lambda x: x * k)
    return f(10)
print(j2(0), j2(1), j2(5))
