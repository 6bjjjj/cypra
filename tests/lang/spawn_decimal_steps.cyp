from decimal import Decimal
RATES = {"eur": Decimal("1.10"), "gbp": Decimal("1.27")}
STEPS = [Decimal("0.1"), Decimal("0.2")]
BOOK: list[Decimal] = []
def work(k: int) -> Decimal: return RATES["eur"] * k + sum(STEPS, Decimal(0))
def main():
    ts = [spawn work(k) for k in range(3)]
    BOOK.append(Decimal("5"))
    BOOK[0] += Decimal("1")
    print([str(t.join()) for t in ts], BOOK)
main()
