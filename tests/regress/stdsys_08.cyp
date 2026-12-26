# Expected: "05". Actual: a parameter whose default is None gets type T? even for calls that pass a T, so `?? default` stays optional
# ("unsupported operand types for '+': str? and str"). The generic spelling get[D](x: str?, default: D = None) works.
def get(x: str?, default=None): return x ?? default
print(get(None, "0") + "5")
