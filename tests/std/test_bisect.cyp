from bisect import bisect, bisect_left, bisect_right, insort, insort_left, insort_right

test "positions":
    xs = [1, 3, 3, 3, 7]
    assert [bisect_left(xs, v) for v in range(9)] == [0, 0, 1, 1, 4, 4, 4, 4, 5]
    assert [bisect_right(xs, v) for v in range(9)] == [0, 1, 1, 4, 4, 4, 4, 5, 5]
    assert bisect(xs, 3) == 4 and bisect_left(xs, 3, 2) == 2 and bisect_left(xs, 9, 0, 3) == 3 and bisect_right(xs, 3, lo=0, hi=2) == 2
    assert bisect_left(xs, 2.5) == 1 and bisect_left(["a", "c"], "b") == 1 and bisect_left([0][:0], 5) == 0
    try: bisect_left(xs, 1, -1)
    except ValueError as e: assert str(e) == "lo must be non-negative"
    else: assert False

test "key":
    words = ["fig", "pear", "plum", "banana"]
    assert bisect_left(words, 4, key=len) == 1 and bisect_right(words, 4, key=len) == 3 and bisect(words, 5, key=lambda w: len(w)) == 3
    down = [9, 7, 4, 1]
    assert bisect_left(down, -4, key=lambda x: -x) == 2
    insort(words, "kiwi", key=len)
    insort_left(words, "lime", key=len)
    assert words == ["fig", "lime", "pear", "plum", "kiwi", "banana"]

test "insort":
    xs: list[int] = []
    for i in range(200): insort(xs, (i * 37) % 101)
    assert xs == sorted(xs) and len(xs) == 200
    ys = [(1, "a"), (2, "b"), (2, "d")]
    insort_right(ys, (2, "c"))
    insort_left(ys, (0, "z"))
    assert ys == [(0, "z"), (1, "a"), (2, "b"), (2, "c"), (2, "d")]
