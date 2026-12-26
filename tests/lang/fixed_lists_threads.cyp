# objects with lists inside of them travel between threads
class Game:
    def __init__(self, k: int) -> None:
        self.board: list[int] = [k] * 64
        self.steps: list[int] = [1, -1, 8, -8]
        self.shared: list[int] = [k, k]
        self.pair = (self.shared, k)
        self.name = f"game {k}"
    def play(self, n: int) -> int:
        t = 0
        for i in range(n):
            for d in self.steps:
                j = (i * 7 + d) % 64
                self.board[j] = (self.board[j] * 31 + i) % 1009
                t += self.board[j]
        return t
def work(g: Game, n: int) -> Game:
    g.name += f" played {g.play(n)}"
    g.board[0] = n
    g.pair[0][1] = n
    return g
def feed(c: Channel[Game]):
    for i in range(5): c.send(Game(i))
    c.close()
gs = [Game(i) for i in range(4)]
tasks = [spawn work(g, 100 + g.board[0]) for g in gs]
for g, t in zip(gs, tasks):
    r = t.join()
    print(r.name, r.board[:4], g.board[:4], r.shared is r.pair[0], r.shared, g.shared, r.steps, len(r.board))
    r.board[1] = -5
    print(r.board[1], r.play(3), g.play(3))
c = Channel[Game](2)
t = spawn feed(c)
for g in c: print(g.name, g.board[63], g.pair, g.play(10))
t.join()
def lists(xs: list[int]) -> int:
    xs[0] = 100
    return sum(xs)
g = Game(3)
u = spawn lists(g.board)
print(u.join(), g.board[0])
