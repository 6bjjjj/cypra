# BAD MESSAGE (development build of 13:10; build/bin still says "function dict has no method 'fromkeys'"):
# expected: dict.fromkeys() is not supported; hint: {k: 0 for k in xs}
# actual:   error: list[str] has no method 'fromkeys'   (Type.method(x) is now read as x.method())
print(dict.fromkeys(["a"], 0))
