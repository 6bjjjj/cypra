# Tasks and parallel loops share compiled patterns and big numbers: nobody changes them
import re
from bigint import BigInt
from decimal import Decimal
WORD = re.compile(r"\w+")
BIG = BigInt(10) ** 30
RATE = Decimal("1.10")
def count(text: str) -> int: return len(WORD.findall(text))
def grown(i: int) -> str: return f"{BIG + i} {str(BIG)[:2]} {RATE * i} {BigInt(3) ** (i + 100) % BigInt(1000003)}"
def main():
    t = [spawn count("one two three"), spawn count("four five")]
    print([x.join() for x in t])
    print(spawned(3))
    found = [0] * 6
    parallel for i in range(6): found[i] = len(WORD.findall("a b " * i))
    print(found)
    print(parallel [grown(i) for i in range(3)] == [grown(i) for i in range(3)], grown(2))
def spawned(i: int) -> str:
    t = spawn grown(i)
    return t.join()
main()
