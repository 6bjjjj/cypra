# BAD MESSAGE: an indented line without a block header, inside a block (or a tab line after space lines: tab = 8).
# expected: unexpected indentation (as at the top level); with tabs: "indentation mixes tabs and spaces"
# actual:   error: expected an expression but found indentation
def f():
    x = 1
	return x
print(f())
