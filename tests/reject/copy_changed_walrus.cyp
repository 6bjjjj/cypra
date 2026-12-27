# error: this would change a copy of a S
struct S:
    name: str
    def put(self, t: str): self.name = t
def main():
    (b := S("old")).put("new")
    print(b.name)
