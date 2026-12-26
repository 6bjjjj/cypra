# EXPECTED: [1|] [1|x]     (Python calls __format__ with an empty spec)
# ACTUAL:   N(v=1) [1|x]   without a spec, __format__ is not called
class N:
    v: int
    def __format__(self, spec: str) -> str: return f"[{self.v}|{spec}]"
a = N(1)
print(f"{a}", f"{a:x}")
