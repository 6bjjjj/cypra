LEVEL = [[1, 1, 1], [1, 0, 1]]
struct Camera:
    x: int
    y: int
    level: list[list[int]]
    def move(self, dx: int): self.x += dx
CAM = Camera(0, 0, LEVEL)
def count(k: int) -> int: return sum(sum(r) for r in LEVEL) + k
def main():
    ts = [spawn count(k) for k in range(2)]
    CAM.move(3)
    CAM.y += 1
    print([t.join() for t in ts], CAM.x, CAM.y, CAM.level[0][0])
main()
