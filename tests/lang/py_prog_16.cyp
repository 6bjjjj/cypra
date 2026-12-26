from datetime import date, datetime, timedelta
from typing import Dict, List, Optional, Tuple, Callable, Any, Union

class Account:
    """A bank account."""
    interest_rate = 0.02

    def __init__(self, owner: str, balance: float = 0.0) -> None:
        self.owner = owner
        self._balance = balance
        self.history: List[Tuple[str, float]] = []

    @property
    def balance(self) -> float:
        return self._balance

    @balance.setter
    def balance(self, value: float) -> None:
        if value < 0:
            raise ValueError("balance cannot be negative")
        self._balance = value

    def deposit(self, amount: float) -> None:
        if amount <= 0:
            raise ValueError("Deposit must be positive")
        self._balance += amount
        self.history.append(("deposit", amount))

    def withdraw(self, amount: float) -> None:
        if amount > self._balance:
            raise ValueError(f"Insufficient funds: balance {self._balance:.2f}, requested {amount:.2f}")
        self._balance -= amount
        self.history.append(("withdraw", amount))

    def __str__(self) -> str:
        return f"Account({self.owner}, {self._balance:.2f})"

class SavingsAccount(Account):
    def __init__(self, owner: str, balance: float = 0.0, rate: Optional[float] = None) -> None:
        super().__init__(owner, balance)
        self.rate = rate if rate is not None else self.interest_rate

    def add_interest(self) -> None:
        self.deposit(self._balance * self.rate)

class Bank:
    def __init__(self) -> None:
        self.accounts: Dict[str, Account] = {}

    def open(self, account: Account) -> Account:
        self.accounts[account.owner] = account
        return account

    def transfer(self, src: str, dst: str, amount: float) -> bool:
        a = self.accounts.get(src)
        b = self.accounts.get(dst)
        if a is None or b is None:
            print("no such account")
            return False
        try:
            a.withdraw(amount)
        except ValueError as e:
            print("transfer failed:", e)
            return False
        b.deposit(amount)
        return True

    def report(self) -> None:
        for name, acc in sorted(self.accounts.items()):
            print(f"{name:<8}{acc.balance:>12,.2f}")

bank = Bank()
bank.open(Account("ali", 1500))
s = bank.open(SavingsAccount("sara", 20000, 0.05))
print(bank.transfer("ali", "sara", 200.5), bank.transfer("ali", "sara", 99999), bank.transfer("x", "ali", 1))
if isinstance(s, SavingsAccount):
    s.add_interest()
bank.report()
print(s, s.history)
try:
    s.balance = -5
except ValueError as e:
    print(e)
s.balance = 10.0
print(s.balance, Account.__doc__)

def apply(f: Callable[[int], int], xs: List[int]) -> List[int]:
    return [f(x) for x in xs]
print(apply(lambda v: v * 3, [1, 2]))
def show(x: Union[int, str], extra: Any = None) -> str:
    if isinstance(x, int):
        return "int " + str(x + 1)
    return "str " + x.upper()
print(show(3), show("a"))
d = date(2024, 2, 28) + timedelta(days=2)
print(d, d.year, d.strftime("%d/%m/%Y"), d.weekday(), (date(2024, 3, 1) - date(2024, 1, 1)).days)
print(datetime(2024, 5, 17, 13, 45).strftime("%Y-%m-%d %H:%M"))
