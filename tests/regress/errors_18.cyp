# ACCEPTS WRONG: 'int[]' is accepted and means 'int'; also str[int], bool[5], float[]. The error appears at the value.
# expected: 4:4: error: 'int' takes no type arguments (hint: write list[int])
# actual:   error: expected int for 'x' but got list[int]
x: int[] = [1, 2]
