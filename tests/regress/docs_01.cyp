# key=X.get (also in max, min, list.sort) looks up a variable called 'd' instead of X.
# EXPECTED: ['b', 'a'] b          (order by the values of ages, as Python prints)
# ACTUAL:   ['a', 'b'] a          the unrelated dict 'd' is used silently; without a variable 'd' the program is rejected:
#           prelude.cyp:1:12: error: 'd' is not defined
d = {"a": 1, "b": 2}
ages = {"a": 30, "b": 25}
print(sorted(ages, key=ages.get), min(ages, key=ages.get))
