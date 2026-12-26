# The methods of sets that change the set
a = {1, 2, 3, 4}
a.difference_update([2, 9])
print(sorted(a))
a.intersection_update({1, 3, 7})
print(sorted(a))
a.symmetric_difference_update([3, 8])
print(sorted(a))
a.difference_update(a)
print(a, len(a))
w = {"x", "y"}
w.difference_update("xz")
w.intersection_update(["y", "q"])
print(w)
b = {1, 2}
b.symmetric_difference_update(b)
b.intersection_update(b)
print(len(b))
