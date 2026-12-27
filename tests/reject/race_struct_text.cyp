# error: data race
struct P:
    n: int
    def __str__(self) -> str:
        self.n += 1
        return f"P{self.n}"
def main():
    p = P(0)
    total = 0
    parallel for i in range(1000): total += len(f"{p}")
    print(total, p.n)
main()
