import copy
class Enemy:
    def __init__(self, name: str, hp: int):
        self.name = name
        self.hp = hp
KINDS = {"orc": Enemy("orc", 10), "elf": Enemy("elf", 6)}
def strength(k: str) -> int: return KINDS[k].hp * 2
def main():
    ts = [spawn strength(k) for k in ["orc", "elf"]]
    e = copy.copy(KINDS["orc"])
    e.hp -= 3
    print([t.join() for t in ts], e.hp, KINDS["orc"].hp)
main()
