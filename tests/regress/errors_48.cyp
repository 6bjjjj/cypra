# ACCEPTS WRONG: surplus or unknown arguments of some built-ins are ignored without a message.
# expected: error: round() takes at most 2 arguments (4 given), int() ..., exit() has no parameter 'foo', encode() takes ... , enumerate() does not accept '*'
# actual:   compiles and runs; prints 1, then 7 7 7, [97, 98], [(0, 5), (1, 6)]
xs = [5, 6]
print(round(1, 2, 3, 4))
print(int("7", 10, 3, 4), u8(7, 1, 2, 3), i32(7, "x"))
print("ab".encode(1, xs, 3))
print(list(enumerate(*xs)))
exit(foo=1)
