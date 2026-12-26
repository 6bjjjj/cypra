# EXPECTED: compile error
# ACTUAL:   access violation: 'break' inside try keeps the narrowing although finally assigns None
class N:
    v: int
def main():
    x: N? = None
    while True:
        try:
            x = N(1)
            break
        finally:
            x = None
    print(x.v)
