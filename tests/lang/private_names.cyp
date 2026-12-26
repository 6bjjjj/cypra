# A program may use the names that the library has for itself, also those of functions that the compiler calls for it.
def _byte(x: int) -> str: return f"mine {x}"
def _percent(a: int, b: int) -> int: return a * b // 100
def _sum_or_zero(v: list[int]) -> int: return -1
class complex_: pass
print(_byte(7), _percent(50, 8), _sum_or_zero([1, 2]))
print("%d%%" % 5, sum([1, 2, 3]), "a\nb".splitlines(), format(3.14159, ".2f"))
b = [u8(1)]
b[0] = 7
print(b)
