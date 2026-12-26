# BAD MESSAGE: a missing ':' after a def header is reported on the next line.
# expected: 4:9: error: expected ':' (hint: a block header ends with ':'), like for 'if'/'while'/'class'
# actual:   error: unexpected indentation, at the body
def f(x)
    return x
print(f(1))
