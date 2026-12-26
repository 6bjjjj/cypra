# Expected: a class can define __format__(self, spec: str) -> str, used by f"{x:spec}"; BigInt needs it for f"{n:,}" and f"{n:x}".
# Happens: the spec is applied to str(x): ValueError: Cannot specify ',' with 's'.
struct Num:
    v: int
    def __str__(self) -> str: return str(self.v)
    def __format__(self, spec: str) -> str: return f"{self.v:,}"
print(f"{Num(1234567):,}")
