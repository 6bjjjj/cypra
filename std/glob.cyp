# File names with wildcards, like Python's glob and fnmatch.
#
#     glob.glob("src/*.cyp")                      # * any text, ? one character, [a-z] and [!a-z] sets
#     glob.glob("src/**/*.cyp", recursive=True)   # ** any number of directories
#     glob.fnmatch("notes.txt", "*.txt")
#
# Differences from Python: fnmatch lives here as well; the results are sorted within every directory. As there, `**` follows links, and a link
# that leads nowhere is found, too.

import os.path as path

extern def cys_platform() -> str threadsafe
extern def cys_exists(path: str) -> bool threadsafe
extern def cys_isdir(path: str) -> bool threadsafe
extern def cys_listdir(path: str) -> list[str] threadsafe

_WIN = cys_platform() == "windows"
_SEPS = "\\/" if _WIN else "/"

def has_magic(pattern: str) -> bool: return any(c == "*" or c == "?" or c == "[" for c in pattern)
# The pattern that matches exactly this path.
def escape(name: str) -> str:
    drive, rest = path.splitdrive(name)
    return drive + "".join([f"[{c}]" if c == "*" or c == "?" or c == "[" else c for c in rest])

# Does the name match? Letter case is ignored on Windows, as the file system does.
def fnmatch(name: str, pattern: str) -> bool: return fnmatchcase(path.normcase(name), path.normcase(pattern))
def filter(names: list[str], pattern: str) -> list[str]: return [n for n in names if fnmatch(n, pattern)]

# Linear in practice and at worst len(name) * len(pattern): on a mismatch only the last * is tried again.
def fnmatchcase(name: str, pattern: str) -> bool:
    i = j = 0
    star = -1               # position after the last * in the pattern
    mark = 0                # where the text of that * ends
    while i < len(name):
        if j < len(pattern) and pattern[j] == "*":
            j += 1
            star, mark = j, i
            continue
        n = _one(name[i], pattern, j) if j < len(pattern) else 0
        if n > 0:
            i += 1
            j += n
        elif star >= 0:
            mark += 1
            i, j = mark, star
        else: return False
    while j < len(pattern) and pattern[j] == "*": j += 1
    return j == len(pattern)

# Length of the pattern element at j when it matches c, else 0.
def _one(c: str, pattern: str, j: int) -> int:
    if pattern[j] == "?": return 1
    if pattern[j] != "[": return 1 if pattern[j] == c else 0
    negate = pattern[j + 1:j + 2] == "!"
    start = j + 2 if negate else j + 1
    end = pattern.find("]", start + 1)                  # a ] right after the [ is an ordinary character
    if end < 0: return 1 if c == "[" else 0
    k = start
    hit = False
    while k < end:
        if k + 2 < end and pattern[k + 1] == "-":
            if pattern[k] <= c <= pattern[k + 2]: hit = True
            k += 3
        else:
            if pattern[k] == c: hit = True
            k += 1
    return end + 1 - j if hit != negate else 0

# All existing paths that match. Names starting with a dot need a pattern that starts with one, or include_hidden.
def glob(pattern: str, root_dir: str = "", recursive: bool = False, include_hidden: bool = False) -> list[str]:
    first = min([i for i in [pattern.find("*"), pattern.find("?"), pattern.find("[")] if i >= 0], default=-1)
    if first < 0:
        full = _real(root_dir, pattern)
        return [pattern] if pattern and (cys_isdir(full) if pattern[-1] in _SEPS else path.lexists(full)) else []
    base = path.dirname(pattern[:first])            # the part without wildcards is kept as it was written
    rest = pattern[len(base):].lstrip(_SEPS)
    out: list[str] = []
    if base == "" or cys_isdir(_real(root_dir, base)):
        _expand(base, (rest.replace("\\", "/") if _WIN else rest).split("/"), 0, root_dir, recursive, include_hidden, out)
    return out
def iglob(pattern: str, root_dir: str = "", recursive: bool = False, include_hidden: bool = False) -> Iterator[str]:
    for p in glob(pattern, root_dir, recursive, include_hidden): yield p

def _real(root: str, p: str) -> str: return path.join(root, p) if root else p if p else "."
def _names(dir: str) -> list[str]:
    try: return sorted(cys_listdir(dir))
    except OSError: return []

# `base` is a path that exists and matches parts[:i].
def _expand(base: str, parts: list[str], i: int, root: str, recursive: bool, hidden: bool, out: list[str]):
    while i < len(parts) - 1 and parts[i] == "": i += 1
    p = parts[i]
    last = i == len(parts) - 1
    if recursive and p == "**":
        if last:
            if base: out.append(path.join(base, "") if base[-1] not in _SEPS else base)
        else: _expand(base, parts, i + 1, root, recursive, hidden, out)
        for n in _names(_real(root, base)):
            if n.startswith(".") and not hidden: continue
            q = path.join(base, n) if base else n
            if cys_isdir(_real(root, q)): _expand_tree(q, parts, i, root, hidden, out)
            elif last: out.append(q)
        return
    if not has_magic(p):
        q = path.join(base, p) if base else p
        full = _real(root, q)
        if (last and q and (cys_isdir(full) if p == "" else path.lexists(full))) or (not last and cys_isdir(full)):
            if last: out.append(q)
            else: _expand(q, parts, i + 1, root, recursive, hidden, out)
        return
    for n in _names(_real(root, base)):
        if (n.startswith(".") and not hidden and not p.startswith(".")) or not fnmatch(n, p): continue
        q = path.join(base, n) if base else n
        if last: out.append(q)
        elif cys_isdir(_real(root, q)): _expand(q, parts, i + 1, root, recursive, hidden, out)

# The subdirectories below a **; like _expand with the same **, but without the trailing separator that marks the top.
def _expand_tree(base: str, parts: list[str], i: int, root: str, hidden: bool, out: list[str]):
    if i == len(parts) - 1:
        out.append(base)
    else: _expand(base, parts, i + 1, root, True, hidden, out)
    for n in _names(_real(root, base)):
        if n.startswith(".") and not hidden: continue
        q = path.join(base, n)
        if cys_isdir(_real(root, q)): _expand_tree(q, parts, i, root, hidden, out)
        elif i == len(parts) - 1: out.append(q)
