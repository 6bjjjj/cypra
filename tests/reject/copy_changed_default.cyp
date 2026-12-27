# error: this would change a copy of a S
struct S:
    name: str
    def put(self, t: str): self.name = t
def main():
    d: dict[int, S] = {}
    d.setdefault(0, S("old")).put("new")
    print(d[0].name)
