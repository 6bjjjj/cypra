from itertools import *

def err(f) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "nothing raised"

test "count, cycle, repeat, islice":
    assert list(islice(count(10, 5), 3)) == [10, 15, 20] and list(islice(count(0.5), 2)) == [0.5, 1.5] and list(islice(count(3, -1), 5)) == [3, 2, 1, 0, -1]
    assert list(islice(cycle("ab"), 5)) == ["a", "b", "a", "b", "a"] and list(cycle([0][:0])) == []
    assert list(repeat("x", 3)) == ["x", "x", "x"] and list(repeat(1, 0)) == [] and list(islice(repeat(7), 2)) == [7, 7]
    assert list(islice("abcdefg", 1, 6, 2)) == ["b", "d", "f"] and list(islice([1, 2, 3], 1, None)) == [2, 3] and list(islice([1, 2], 0)) == [] and list(islice([1, 2, 3], 5, 9)) == []
    assert err(lambda: list(islice([1], -1))).startswith("ValueError") and err(lambda: list(islice([1], 0, 5, 0))).startswith("ValueError: Step")
    it = iter([1, 2, 3, 4, 5, 6])
    assert list(islice(it, 2)) == [1, 2] and next(it) == 3 and list(islice(it, 0, 3, 5)) == [4] and list(it) == []

test "chain and zip_longest":
    assert list(chain([1, 2], range(3), {9})) == [1, 2, 0, 1, 2, 9] and list(chain("ab")) == ["a", "b"]
    assert list(chain([1], [2], [3], [4], [5], [6], [7], [8])) == list(range(1, 9))
    assert list(chain(*[[i] for i in range(12)])) == list(range(12)) and list(chain(*["ab", "c"])) == ["a", "b", "c"] and list(chain([[1]], [[2]])) == [[1], [2]]
    assert list(chain_from_iterable([[1], [], [2, 3]])) == [1, 2, 3] and list(chain_from_iterable(["ab", "c"])) == ["a", "b", "c"]
    assert list(zip_longest([1, 2, 3], [4])) == [(1, 4), (2, None), (3, None)] and list(zip_longest("a", [1, 2])) == [("a", 1), (None, 2)]
    assert list(zip_longest([1, 2], [5], fillvalue=0)) == [(1, 5), (2, 0)] and list(zip_longest([1], [5, 6], fillvalue=0)) == [(1, 5), (0, 6)]
    holes: list[int?] = [None, 1, None]
    assert list(zip_longest(holes, holes)) == [(None, None), (1, 1), (None, None)]

test "selecting":
    assert list(takewhile(lambda x: x < 3, count())) == [0, 1, 2] and list(dropwhile(lambda x: x < 3, [1, 4, 2])) == [4, 2]
    assert list(filterfalse(lambda x: x % 2, range(6))) == [0, 2, 4] and list(compress("abcd", [1, 0, 1, 0])) == ["a", "c"]

test "accumulate, groupby, pairwise, batched, starmap":
    assert list(accumulate([1, 2, 3, 4])) == [1, 3, 6, 10] and list(accumulate([3, 1, 4], lambda a, b: max(a, b))) == [3, 3, 4]
    assert list(accumulate("ab", initial="z")) == ["z", "za", "zab"] and list(accumulate([1, 2], lambda a, x: a * x, initial=10)) == [10, 10, 20]
    assert list(accumulate([0][:0])) == [] and list(accumulate([0][:0], initial=5)) == [5]
    assert list(groupby("aabbbca")) == [("a", ["a", "a"]), ("b", ["b", "b", "b"]), ("c", ["c"]), ("a", ["a"])]
    assert list(groupby([1, 3, 4, 6, 7], key=lambda x: x % 2)) == [(1, [1, 3]), (0, [4, 6]), (1, [7])] and list(groupby([0][:0])) == []
    holes: list[int?] = [None, None, 1, None]
    assert [(k, len(g)) for k, g in groupby(holes)] == [(None, 2), (1, 1), (None, 1)] and len(list(pairwise(holes))) == 3
    assert list(pairwise([1, 2, 3])) == [(1, 2), (2, 3)] and list(pairwise([1])) == []
    assert ["".join(b) for b in batched("abcdefg", 3)] == ["abc", "def", "g"] and list(batched([0][:0], 2)) == [] and err(lambda: list(batched([1], 0))) == "ValueError: n must be at least one"
    assert list(starmap(lambda a, b: a * b, [(1, 2), (3, 4)])) == [2, 12]

test "product":
    assert list(product([1, 2], "ab")) == [(1, "a"), (1, "b"), (2, "a"), (2, "b")] and list(product([7])) == [(7,)]
    assert list(product([1], "a", [2.5])) == [(1, "a", 2.5)] and list(product([1], [2], [3], [4, 5])) == [(1, 2, 3, 4), (1, 2, 3, 5)]
    assert list(product([1, 2], [0][:0])) == [] and list(product(*[[1, 2], [0][:0]])) == []
    assert list(product([0, 1], repeat=2)) == [[0, 0], [0, 1], [1, 0], [1, 1]] and list(product([0, 1], repeat=0)) == [[]]
    inputs = [[1, 2], [3], [4, 5]]
    assert list(product(*inputs)) == [[1, 3, 4], [1, 3, 5], [2, 3, 4], [2, 3, 5]] and list(product(*[[1, 2], [3], [4, 5]])) == [(1, 3, 4), (1, 3, 5), (2, 3, 4), (2, 3, 5)] and len(list(product("abc", repeat=5))) == 243
    assert list(product(*["ab", "c"], repeat=2)) == [["a", "c", "a", "c"], ["a", "c", "b", "c"], ["b", "c", "a", "c"], ["b", "c", "b", "c"]] and len(list(product(*[range(2)] * 9))) == 512

test "permutations and combinations":
    assert list(permutations([1, 2, 3])) == [(1, 2, 3), (1, 3, 2), (2, 1, 3), (2, 3, 1), (3, 1, 2), (3, 2, 1)]
    assert ["".join(p) for p in permutations("abcd", 2)] == ["ab", "ac", "ad", "ba", "bc", "bd", "ca", "cb", "cd", "da", "db", "dc"]
    assert list(permutations([1, 2], 3)) == [] and list(permutations([1, 2], 0)) == [()] and len(list(permutations(range(7)))) == 5040
    assert ["".join(c) for c in combinations("abcd", 2)] == ["ab", "ac", "ad", "bc", "bd", "cd"] and list(combinations([1], 2)) == [] and list(combinations([1], 0)) == [()]
    assert ["".join(c) for c in combinations_with_replacement("abc", 2)] == ["aa", "ab", "ac", "bb", "bc", "cc"]
    assert list(combinations_with_replacement([0][:0], 1)) == [] and list(combinations_with_replacement([0][:0], 0)) == [()]
    assert err(lambda: list(combinations([1], -1))) == "ValueError: r must be non-negative" and err(lambda: list(permutations([1], -1))) == "ValueError: r must be non-negative"
    pairs = 0
    for a, b in combinations([1, 2, 3, 4], 2): pairs += a * b
    assert pairs == 35
    # checksums of longer runs, computed with Python
    h = 0
    for p in permutations(range(7), 4):
        for x in p: h = (h * 31 + x) % 1000003
    for p in combinations(range(12), 5):
        for x in p: h = (h * 31 + x) % 1000003
    for p in combinations_with_replacement(range(7), 4):
        for x in p: h = (h * 31 + x) % 1000003
    assert h == 46013

test "tee":
    a, b = tee(x * x for x in range(4))
    assert next(a) == 0 and next(a) == 1 and list(b) == [0, 1, 4, 9] and list(a) == [4, 9] and list(b) == []
    assert [list(c) for c in tee("xy", 3)] == [["x", "y"]] * 3 and len(tee([1], 0)) == 0
