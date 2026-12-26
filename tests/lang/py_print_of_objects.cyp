# print() shows one value after the other: what a __str__ prints itself stands behind the values before it, and an exception in it comes after them
class Door:
    def __init__(self, name: str) -> None:
        self.name = name
        self.asked = 0
    def __str__(self) -> str:
        self.asked += 1
        print("<asked", self.asked, end="> ")
        if self.asked > 3 and self.name == "red":
            raise ValueError(self.name)
        return self.name
    def __repr__(self) -> str:
        print("<shown", end="> ")
        return f"Door({self.name})"

def count(d: Door) -> int:
    d.asked += 1
    return d.asked

def main() -> None:
    d = Door("red")
    print("one", d, "two", d, sep=" | ")
    print(count(d), [d, d], d.asked)
    try:
        print("before", 1.5, d, "never")
    except ValueError as e:
        print()
        print("ValueError", e)
    e = Door("blue")
    print(e, count(e), e, end=".\n")
    print(f"{e}", 7)
    print({"k": e}, (1, e))
main()
