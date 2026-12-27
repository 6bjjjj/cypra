# numpy-like: settings as a struct in a global variable, with a table that a task reads; the score counts up
NAMES = ["bob", "eve"]
struct Score:
    names: list[str]
    points: int = 0
SCORE = Score(NAMES)
def work(k: int) -> int: return len(NAMES[k])
def main():
    ts = [spawn work(k) for k in range(2)]
    SCORE.points += 5
    print([t.join() for t in ts], SCORE.points, SCORE.names)
main()
