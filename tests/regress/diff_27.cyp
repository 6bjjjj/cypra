# expected (Python): h ['e', 'l', 'l', 'o']   -- actual: h ello
# the starred target of a string is a str instead of a list
a, *b = "hello"
print(a, b)
