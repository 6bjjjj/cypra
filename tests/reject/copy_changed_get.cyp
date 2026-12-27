# error: this would change a copy of a S
struct S:
    name: str
    def put(self, t: str): self.name = t
def main():
    d = {0: S("old")}
    d.get(0)!.put("new")
    print(d[0].name)
