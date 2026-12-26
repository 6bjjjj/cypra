# EXPECTED: prints 120 (as Python does): fact() runs only after TABLE exists
# HAPPENS:  error: 'TABLE' is not defined, inside fact(). With only one function in the table it works; with two or more, or
#           with an annotation on TABLE, the functions are checked while the initializer is read, before TABLE is declared.
#           Dispatch tables whose functions use the table again are the normal way to write interpreters and visitors.
def fact(n: int) -> int:
    return 1 if n == 0 else n * TABLE["fact"](n - 1)
def double(n: int) -> int:
    return 2 * n
TABLE = {"fact": fact, "double": double}
print(TABLE["fact"](5))
