# isinstance() in a template: when x is 'int?', the branch for a type that can never match is still compiled, with x as int.
# EXPECTED: int 4 / none     (with x: int instead of int? the branch is skipped and the program works)
# ACTUAL:   line 6: error: unsupported operand types for '+': str and int
def show(x) -> str:
    if isinstance(x, str):
        return "str" + x
    elif isinstance(x, int): return f"int {x + 1}"
    return "none"
a: int? = 3
print(show(a))
a = None
print(show(a))
