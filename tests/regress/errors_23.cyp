# BAD MESSAGE: the hint for a format spec on an optional leads to a program that fails at run time.
# expected: hint: check 'if x is not None:' first, or use {x!:.2f}
# actual:   hint: convert it first with {str(x):...}  -> ValueError: Unknown format code 'f' for object of type 'str' 
x: float? = 1.5
print(f"{x:.2f}")
