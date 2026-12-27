# error: spawned code uses the global variable 'NAMES'
# the task shows an object, and its __str__ reads NAMES, which main() changes through another name
class Item:
    def __init__(self, k: int): self.k = k
    def __str__(self) -> str: return str(NAMES[self.k])
NAMES = [["a"], ["b"]]
def work(k: int) -> str: return f"<{Item(k)}>"
def main():
    t = spawn work(1)
    for n in NAMES: n.append("x")
    print(t.join())
main()
