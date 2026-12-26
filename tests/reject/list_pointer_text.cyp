# error: expected ptr for parameter 'p' of f() but got list[Named]
extern def f(p: ptr) -> i32
struct Named:
    name: str
    n: int
print(f([Named("a", 1)]))
