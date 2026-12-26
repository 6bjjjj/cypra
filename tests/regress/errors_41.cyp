# ACCEPTS WRONG: an assert on a tuple is always true (Python warns).
# expected: error: this assert is always true; hint: remove the parentheses.   actual: no message, the check never fails
assert (1 == 2, "one is not two")
print("passed")
