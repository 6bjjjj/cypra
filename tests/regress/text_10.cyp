# expected: prints 1 2 9     (isinstance(P(9), Counter) is simply False)
# happens:  "'Counter' takes 1 type argument(s) but 0 given": isinstance(x, Counter) with a bare generic class works for an x that is a
#           list or a Counter, but not for an x of another class (nor when Counter stands in a tuple: isinstance(x, (Counter, deque)))
#           Because of it json.dumps() cannot accept a Counter or defaultdict as Python's does.
from collections import Counter
class P:
    n: int
def size(x):
    if isinstance(x, Counter): return len(x)
    elif isinstance(x, list): return 1
    else: return x.n
print(size([5]), size(Counter(["a", "b"])), size(P(9)))
