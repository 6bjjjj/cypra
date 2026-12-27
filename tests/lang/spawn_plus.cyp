# word lists: a list of its own is made with +
STOP = ["the", "a", "of"]
def count(text: str) -> int: return sum(1 for w in text.split() if w not in STOP)
def main():
    ts = [spawn count(t) for t in ["the cat", "a dog of war"]]
    words = STOP + ["an"]
    words.sort()
    words.append("and")
    print([t.join() for t in ts], words, STOP)
main()
