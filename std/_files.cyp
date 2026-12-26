# Whole files, for modules that have a function open() of their own. `path` is a str or anything that becomes a path with str().

def read_all(path) -> list[u8]:
    with open(str(path), "rb") as f: return f.read()
def write_all(path, data: list[u8], mode: str = "wb"):
    f = open(str(path), mode)
    f.write_bytes(data)
    f.close()
