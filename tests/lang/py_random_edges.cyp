# Edge cases of random: shuffling lists with no or one element draws nothing, so the sequence stays the same (compared with Python).
import random
r = random.Random(5)
empty: list[int] = []
r.shuffle(empty)
one = ["a"]
r.shuffle(one)
two = [1, 2]
r.shuffle(two)
print(empty, one, two, r.random())
random.seed(9)
nothing: list[str] = []
random.shuffle(nothing)
print(nothing, random.random(), random.sample(range(10), 0), random.choices([1, 2], k=0), random.random())
words = ["x", "y", "z", "w"]
for _ in range(3):
    random.shuffle(words)
    print(words)
