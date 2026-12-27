# error: spawned code uses the global variable 'NAMES'
# the task shows an object, and its __str__ reads NAMES, which gets its value while the task is running
class Item:
    def __init__(self, k: int): self.k = k
    def __str__(self) -> str: return NAMES[self.k]
def work(k: int) -> str: return f"<{Item(k)}>"
t = spawn work(1)
NAMES = ["a", "b"]
print(t.join())
