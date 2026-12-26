# Sales records grouped by key into dicts of lists (defaultdict(list), dict.setdefault, tuple keys), then every group
# aggregated: totals, means, medians, distinct counts and the best and worst groups.
from collections import defaultdict
from dataclasses import dataclass

CITIES = ["Baghdad", "Basra", "Mosul", "Erbil", "Najaf", "Karbala", "Kirkuk", "Sulaymaniyah",
          "Nasiriyah", "Amarah", "Ramadi", "Fallujah", "Hillah", "Kut", "Duhok", "Samarra"]
PRODUCTS = ["tea", "rice", "dates", "bread", "lamb", "chicken", "sugar", "flour",
            "oil", "beans", "lentils", "tomatoes", "onions", "yogurt", "cheese", "honey"]


class Random:
    """Park and Miller's minimal standard generator: the same numbers in every language."""

    def __init__(self, seed):
        self.state = seed

    def below(self, n):
        self.state = self.state * 48271 % 2147483647
        return self.state % n


@dataclass
class Sale:
    customer: str
    city: str
    product: str
    quantity: int
    cents: int


def make_sales(n, seed):
    rng = Random(seed)
    customers = [f"customer{i:05d}" for i in range(50_000)]
    sales = []
    for _ in range(n):
        customer = customers[rng.below(len(customers))]
        city = CITIES[rng.below(len(CITIES))]
        product = PRODUCTS[rng.below(len(PRODUCTS))]
        quantity = 1 + rng.below(12)
        cents = 25 + rng.below(4000)
        sales.append(Sale(customer, city, product, quantity, cents))
    return sales


def median(values):
    ordered = sorted(values)
    return ordered[len(ordered) // 2]


def main():
    sales = make_sales(3_000_000, 7)

    by_customer = defaultdict(list)
    for sale in sales:
        by_customer[sale.customer].append(sale)

    by_city = {}
    for sale in sales:
        by_city.setdefault(sale.city, []).append(sale.quantity * sale.cents)

    by_pair = defaultdict(list)
    for sale in sales:
        by_pair[(sale.city, sale.product)].append(sale.quantity)

    spent = {name: sum(s.quantity * s.cents for s in group) for name, group in by_customer.items()}
    ranking = sorted(spent.items(), key=lambda item: (-item[1], item[0]))
    for name, total in ranking[:5]:
        group = by_customer[name]
        bought = defaultdict(int)
        for s in group:
            bought[s.product] += s.quantity
        favourite = min(bought.items(), key=lambda item: (-item[1], item[0]))[0]
        cities = {s.city for s in group}
        print(f"{name}: {len(group)} purchases, {total / 100:.2f} spent, {len(cities)} cities, favourite {favourite}")
    sizes = [len(group) for group in by_customer.values()]
    complete = sum(1 for group in by_customer.values() if len({s.product for s in group}) == len(PRODUCTS))
    print(f"customers={len(by_customer)} smallest={min(sizes)} largest={max(sizes)} bought_everything={complete}")

    for city in sorted(by_city):
        amounts = by_city[city]
        total = sum(amounts)
        print(f"{city:<13}{len(amounts):>8}{total / 100:>14.2f}{total / len(amounts) / 100:>9.2f}{median(amounts) / 100:>9.2f}{max(amounts) / 100:>9.2f}")

    totals = {pair: sum(quantities) for pair, quantities in by_pair.items()}
    best = sorted(totals.items(), key=lambda item: (-item[1], item[0]))[:3]
    worst = sorted(totals.items(), key=lambda item: (item[1], item[0]))[:3]
    print("best:", ", ".join(f"{city}/{product}={q}" for (city, product), q in best))
    print("worst:", ", ".join(f"{city}/{product}={q}" for (city, product), q in worst))


if __name__ == "__main__":
    main()
