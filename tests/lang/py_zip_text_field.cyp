# A generator beside a text in zip() gives the field other texts: the loop goes on with the old one
from typing import Iterator

class Page:
    def __init__(self) -> None:
        self.text = "a" * 40000
    def turn(self, k: int) -> None:
        self.text = chr(98 + k) * 40000

def turns(p: Page) -> Iterator[int]:
    for k in range(8):
        p.turn(k)
        yield k

def main() -> None:
    p = Page()
    g = turns(p)
    seen = ""
    for c, k in zip(p.text, g):
        seen += c + str(k) + " "
    print(seen)
    print(len(p.text), p.text[0], p.text[39999])

main()
