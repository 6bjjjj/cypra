# expected (Python): -1 3 1 1 3 True True True   -- actual: rejected, "find() takes at most 2 argument(s)"
# missing optional start/end arguments: find(sub, start, end), rfind/index/count(sub, start[, end]), startswith/endswith(p, start[, end])
print("abcabc".find("c", 0, 2), "abcabc".rfind("a", 1), "abcabc".rfind("b", 0, 4), "abcabc".count("a", 1), "abcabc".index("a", 1), "abc".startswith("b", 1), "abc".endswith("b", 0, 2), "a" in "abc")
