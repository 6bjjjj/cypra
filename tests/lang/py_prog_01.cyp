from dataclasses import dataclass, field
from typing import List, Dict, Optional

@dataclass
class Item:
    name: str
    price: float
    qty: int = 1

    def total(self) -> float:
        return self.price * self.qty

@dataclass
class Order:
    id: int
    customer: str
    items: List[Item] = field(default_factory=list)
    notes: Dict[str, str] = field(default_factory=dict)

    def add(self, name, price, qty=1):
        self.items.append(Item(name, price, qty))
        return self

    @property
    def total(self):
        return sum(i.total() for i in self.items)

orders = [
    Order(1, "Ali").add("pen", 1.5, 10).add("book", 12.25),
    Order(2, "Sara").add("lamp", 45.0),
    Order(3, "Omar"),
]
orders[0].notes["gift"] = "yes"
for o in orders:
    print(f"{o.id:>3} {o.customer:<10}|{o.total:>10.2f}")
print(orders[0])
best = max(orders, key=lambda o: o.total)
print(best.customer, best.total)
by_name = {o.customer: o for o in orders}
print(sorted(by_name))
print(by_name["Ali"].items[1])
print(Item("a", 1.0) == Item("a", 1.0), Item("a", 1.0) == Item("b", 1.0))
print([i for o in orders for i in o.items if i.price > 5])
