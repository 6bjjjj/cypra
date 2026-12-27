# a struct with the position and the level it stands on: only the numbers of the struct change
LEVEL = ["#####", "#...#", "#####"]
WALL = [[c == "#" for c in r] for r in LEVEL]
struct Walker:
    x: int
    y: int
    wall: list[list[bool]]
    def step(self, dx: int):
        if not self.wall[self.y][self.x + dx]: self.x += dx
HERO = Walker(1, 1, WALL)
def free(y: int) -> int: return sum(1 for w in WALL[y] if not w)
def main():
    ts = [spawn free(y) for y in range(3)]
    HERO.step(1)
    HERO.step(1)
    HERO.step(1)
    print([t.join() for t in ts], HERO.x)
main()
