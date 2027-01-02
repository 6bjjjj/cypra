# Names available in every Cypra program without an import.

class BaseException:
    message: str = ""                                    # the same text as in CPython
    _loc: ptr
    _detail: str = field(default="", init=False)         # only the report of an exception that nobody catches says it: "index 5, length 3"
    def __str__(self) -> str: return self.message
    def __repr__(self) -> str: return f"{type(self)}({self.message!r})" if self.message else f"{type(self)}()"
    @property
    def args(self) -> tuple[str, ...]: return (self.message,) if self.message else ()
class Exception(BaseException): pass

class ValueError(Exception): pass
class LookupError(Exception): pass
class IndexError(LookupError): pass
class KeyError(LookupError):    # the message is the key as repr() shows it
    def __str__(self) -> str: return self.message if type(self) == "KeyError" else repr(self.message)
    def __repr__(self) -> str: return f"KeyError({self.message})" if type(self) == "KeyError" else f"{type(self)}({self.message!r})"
class TypeError(Exception): pass
class ArithmeticError(Exception): pass
class ZeroDivisionError(ArithmeticError): pass
class OverflowError(ArithmeticError): pass
class NoneError(Exception): pass
# "[Errno 2] No such file or directory: 'x.txt'"; the parts are None for an error that a program made with another text
class OSError(Exception):
    @property
    def errno(self) -> int?:
        m = self.message
        i = m.find("]")
        return int(m[7:i]) if m.startswith("[Errno ") and i > 7 and m[7:i].isdigit() else None
    @property
    def strerror(self) -> str?:
        if self.errno is None: return None
        i = _names_at(self.message)
        return (self.message[:i] if i > 0 else self.message).partition("] ")[2]
    @property
    def filename(self) -> str?: return _name_in(self.message, 0) if self.errno is not None else None
    # The second one of rename() and link()
    @property
    def filename2(self) -> str?: return _name_in(self.message, 1) if self.errno is not None else None
# The names stand behind the message as repr() shows them: "...: 'a' -> 'b'"
def _names_at(m: str) -> int:
    i = m.find(": ")
    while i > 0 and m[i + 2:i + 3] != "'" and m[i + 2:i + 3] != '"': i = m.find(": ", i + 1)
    return i
def _name_in(m: str, which: int) -> str?:
    i = _names_at(m) + 2
    n = 0
    while i > 1 and i < len(m):
        q = m[i]
        i += 1
        out: list[str] = []
        while i < len(m) and m[i] != q:
            if m[i] != "\\":
                out.append(m[i])
                i += 1
                continue
            c = m[i + 1:i + 2]
            size = 2 if c == "x" else 4 if c == "u" else 8 if c == "U" else 0
            out.append(chr(int(m[i + 2:i + 2 + size], 16)) if size else "\n" if c == "n" else "\t" if c == "t" else "\r" if c == "r" else c)
            i += 2 + size
        if n == which: return "".join(out)
        n += 1
        if m[i + 1:i + 5] != " -> ": return None
        i += 5
    return None
class FileNotFoundError(OSError): pass
class FileExistsError(OSError): pass
class Warning(Exception): pass
class UserWarning(Warning): pass
class DeprecationWarning(Warning): pass
class PendingDeprecationWarning(Warning): pass
class RuntimeWarning(Warning): pass
class SyntaxWarning(Warning): pass
class FutureWarning(Warning): pass
class ImportWarning(Warning): pass
class ResourceWarning(Warning): pass
class NotADirectoryError(OSError): pass
class IsADirectoryError(OSError): pass
class PermissionError(OSError): pass
class BlockingIOError(OSError): pass
class InterruptedError(OSError): pass
class ConnectionError(OSError): pass
class ConnectionRefusedError(ConnectionError): pass
class ConnectionResetError(ConnectionError): pass
class ConnectionAbortedError(ConnectionError): pass
class BrokenPipeError(ConnectionError): pass
class TimeoutError(OSError): pass
type _TimeoutError = TimeoutError           # for modules that offer it under their own name, too
class AttributeError(Exception): pass
class FrozenInstanceError(AttributeError): pass
class NameError(Exception): pass
class UnboundLocalError(NameError): pass
class RuntimeError(Exception): pass
class NotImplementedError(RuntimeError): pass
class AssertionError(Exception): pass
class MemoryError(Exception): pass
class EOFError(Exception): pass
class StopIteration(Exception): pass

# Raised by exit() and sys.exit(). 'except Exception' does not catch it, 'finally' blocks run. When nobody catches it, the program ends with _status,
# and prints the text of anything that is no number.
struct _NoCode: pass
class SystemExit(BaseException):
    _status: int = 0            # the runtime reads these two: cy_uncaught() in gc.c
    _kind: int = 0              # what was given: 0 None, 1 an int, 2 a bool, 3 a text, 4 a float, 5 something else
    def __init__(self, code=_NoCode()):
        if code is None: self.message = "None"
        elif isinstance(code, _NoCode): pass
        elif hasattr(code, "_exit_parts"): self.message, self._status, self._kind = code._exit_parts()      # a json.Value, such as the code of another SystemExit
        else:
            self.message = str(code)
            self._status = 1
            if isinstance(code, bool): self._status, self._kind = int(code), 2
            elif isinstance(code, (int, i8, i16, i32, u8, u16, u32)): self._status, self._kind = int(code), 1
            elif isinstance(code, str): self._kind = 3
            else: self._kind = 4 if isinstance(code, float) else 5
    # What was given to exit(): only the running program knows whether it is a number, a text or None
    @property
    def code(self): return __exit_code(self._kind, self._status, self.message)
    def __repr__(self) -> str: return f"{type(self)}({repr(self.message) if self._kind == 3 else self.message})"
class KeyboardInterrupt(BaseException): pass
# Raised at the 'yield' of a generator that is closed before its end.
class GeneratorExit(BaseException): pass

# An exception of Python that is not one of the above: kind is its class, traceback its call stack in Python.
class PythonError(Exception):
    kind: str = ""
    traceback: str = ""

# The type of the literal ..., which an index may contain: a[..., 0]
struct EllipsisType:
    def __repr__(self) -> str: return "Ellipsis"
Ellipsis = EllipsisType()

# The elements of a Python iterable
def _py_elements(o):
    it = __py_iter(o)
    while True:
        x = __py_next(it)
        if x is None: return
        yield x

# x[start:stop:step] on an object with __getitem__; a part that is left out is None
struct _NoStop:
    left_out: bool = True
struct slice:
    start: int?
    stop: int?
    step: int?
    # slice(stop), slice(start, stop) and slice(start, stop, step)
    def __init__(self, start: int?, stop=_NoStop(), step: int? = None):
        if isinstance(stop, _NoStop):
            self.start = None
            self.stop = start
        else:
            self.start = start
            self.stop = stop
        self.step = step
    def __repr__(self) -> str: return f"slice({self.start}, {self.stop}, {self.step})"
    # As in Python: start, stop and step for a sequence of n elements, for range()
    def indices(self, n: int) -> (int, int, int):
        if n < 0: raise ValueError("length should not be negative")
        a, b, step = self._ends(n)
        return (a, b, step)
    # start, step and number of elements for a sequence of n elements
    def _places(self, n: int) -> (int, int, int):
        a, b, step = self._ends(n)
        count = (b - a + step - 1) // step if step > 0 else (a - b - step - 1) // -step
        return (a, step, max(count, 0))
    def _ends(self, n: int) -> (int, int, int):
        step = self.step ?? 1
        if step == 0: raise ValueError("slice step cannot be zero")
        low = 0 if step > 0 else -1
        high = n if step > 0 else n - 1
        a = self.start ?? (low if step > 0 else high)
        b = self.stop ?? (high if step > 0 else low)
        if self.start is not None:
            if a < 0: a += n
            a = min(max(a, low), high)
        if self.stop is not None:
            if b < 0: b += n
            b = min(max(b, low), high)
        return (a, b, step)

# The same when one of the parts is a float: np.mgrid[0:1:0.25]
struct float_slice:
    start: float?
    stop: float? = None
    step: float? = None

# The type that a caller wants, for library functions with a parameter `x: Expected`
struct _Type[T]:
    value: T? = None

# it.close(): runs the 'finally' blocks of a generator
def _iter_close(it):
    if __iter_suspended(it):
        try:
            if __iter_throw(it, GeneratorExit()) is not None: raise RuntimeError("generator ignored GeneratorExit")
        except (GeneratorExit, StopIteration): pass
    else: __iter_finish(it)
# The same for a generator that nobody holds any more, see check/closing.rs: as in Python, what its 'finally' blocks raise is only reported
def _iter_drop(it):
    if __iter_suspended(it):
        try:
            if __iter_throw(it, GeneratorExit()) is not None: raise RuntimeError("generator ignored GeneratorExit")
        except (GeneratorExit, StopIteration): pass
        except BaseException as e: eprint(f"Exception ignored in: <generator object>\n{type(e)}: {e}")
# it.throw(e): the next value of the generator after e was raised where it waits
def _iter_throw(it, e):
    r = __iter_throw(it, e)
    if r is None: raise StopIteration()
    return r

# iter(list)
def _iter(xs):
    for x in xs:
        yield x

# iter(dict) and iter(set): what is put in or taken out from now on is an error at the next element
def _iter_dict(d):
    n = len(d)
    __begin()
    if len(d) != n: raise RuntimeError("dictionary changed size during iteration")
    for k in d:
        yield k
def _iter_values(d):
    n = len(d)
    __begin()
    if len(d) != n: raise RuntimeError("dictionary changed size during iteration")
    for v in d.values():
        yield v
def _iter_items(d):
    n = len(d)
    __begin()
    if len(d) != n: raise RuntimeError("dictionary changed size during iteration")
    for k, v in d.items():
        yield (k, v)

def _iter_set(s):
    n = len(s)
    __begin()
    if len(s) != n: raise RuntimeError("Set changed size during iteration")
    for x in s:
        yield x

# Adapts an object with __next__ (which raises StopIteration at the end) to a loop source.
def _drive(it):
    while True:
        try:
            v = it.__next__()
        except StopIteration:
            return
        yield v

# The place in a tuple of n elements
# The number n as a byte, for `n in data`
@inline
def _byte(n: int) -> u8:
    if n < 0 or n > 255: raise ValueError("byte must be in range(0, 256)")
    return u8(n)
@inline
def _byte_of_bytes(n: int) -> u8:
    if n < 0 or n > 255: raise ValueError("bytes must be in range(0, 256)")
    return u8(n)
def _tuple_at(i: int, n: int) -> int:
    k = i + n if i < 0 else i
    if k < 0 or k >= n: raise IndexError("tuple index out of range")
    return k
def _unhashable(why: str) -> int: raise TypeError(why)
def _several[T](xs: list[T], f: str) -> list[T]:
    """The arguments of max(*xs)"""
    if len(xs) == 0: raise TypeError(f"{f} expected at least 1 argument, got 0")
    if len(xs) == 1: raise TypeError(f"{f}(*xs) needs at least two elements: with one, pass the element itself")
    return xs
def _star_check(n: int, need: int, most: int, f: str, missing: str, dup: str, first: int, least: int, fixed: int, only: int):
    """f(1, *xs): is a list of n elements right for the parameters?"""
    if n < need or n > most: _star_wrong(n, need, most, f, missing, dup, first, least, fixed, only)
def _star_wrong(n: int, need: int, most: int, f: str, missing: str, dup: str, first: int, least: int, fixed: int, only: int):
    if n > most:
        for x in dup.split(","):
            name, _, place = x.partition("=")
            if name and int(place) < first + n: raise TypeError(f"{f}() got multiple values for argument '{name}'")
        takes = str(fixed) if least == fixed else f"from {least} to {fixed}"
        given = first + n
        by_name = f" positional argument{'' if given == 1 else 's'} (and {only} keyword-only argument{'' if only == 1 else 's'})" if only else ""
        raise TypeError(f"{f}() takes {takes} positional argument{'' if fixed == 1 and least == fixed else 's'} but {given}{by_name} {'was' if given == 1 and not only else 'were'} given")
    names = [f"'{x}'" for x in missing.split(",")[n:]]
    k = len(names)
    text = names[0] if k == 1 else f"{names[0]} and {names[1]}" if k == 2 else ", ".join(names[:-1]) + f", and {names[-1]}"
    raise TypeError(f"{f}() missing {k} required positional argument{'' if k == 1 else 's'}: {text}")
# f(**kw) when names came into kw that nobody knew while compiling
def _only_names(kw, names: str, f: str) -> bool:
    for k in kw:
        if k not in names.split(","): raise TypeError(f"{f}() got an unexpected keyword argument '{k}'")
    return True
def _not_in_tuple() -> int: raise ValueError("tuple.index(x): x not in tuple")
def _span(n: int, start: int, end: int) -> (int, int):
    a = max(start + n, 0) if start < 0 else start
    b = max(end + n, 0) if end < 0 else min(end, n)
    return (a, b)
def _str_find(s: str, sub: str, start: int = 0, end: int = 9223372036854775807) -> int:
    a, b = _span(len(s), start, end)
    if a > b: return -1
    r = s[a:b].find(sub)
    return r if r < 0 else r + a
def _str_rfind(s: str, sub: str, start: int = 0, end: int = 9223372036854775807) -> int:
    a, b = _span(len(s), start, end)
    if a > b: return -1
    r = s[a:b].rfind(sub)
    return r if r < 0 else r + a
def _str_index(s: str, sub: str, start: int = 0, end: int = 9223372036854775807) -> int:
    r = _str_find(s, sub, start, end)
    if r < 0: raise ValueError("substring not found")
    return r
def _str_rindex(s: str, sub: str, start: int = 0, end: int = 9223372036854775807) -> int:
    r = _str_rfind(s, sub, start, end)
    if r < 0: raise ValueError("substring not found")
    return r
def _str_count(s: str, sub: str, start: int = 0, end: int = 9223372036854775807) -> int:
    a, b = _span(len(s), start, end)
    return s[a:b].count(sub) if a <= b else 0
def _str_startswith(s: str, prefix: str, start: int = 0, end: int = 9223372036854775807) -> bool:
    a, b = _span(len(s), start, end)
    c = a + len(prefix)          # not s[a:b].startswith(prefix): the rest of a long text may have to be copied
    return c <= b and s[a:c] == prefix
def _str_endswith(s: str, suffix: str, start: int = 0, end: int = 9223372036854775807) -> bool:
    a, b = _span(len(s), start, end)
    c = b - len(suffix)
    return a <= c and s[c:b] == suffix

def _str_partition(s: str, sep: str) -> (str, str, str):
    if not sep: raise ValueError("empty separator")
    i = s.find(sep)
    if i < 0:
        return (s, "", "")
    return (s[:i], sep, s[i + len(sep):])

def _str_rpartition(s: str, sep: str) -> (str, str, str):
    if not sep: raise ValueError("empty separator")
    i = s.rfind(sep)
    if i < 0:
        return ("", "", s)
    return (s[:i], sep, s[i + len(sep):])

# Can two places of this text overlap, as those of "aa" in "aaa"? Then it matters from which end somebody looks for them.
def _overlaps(sep: str) -> bool:
    n = len(sep)
    return any(sep[k:] == sep[:n - k] for k in range(1, n))
def _str_rsplit(s: str, sep: str? = None, maxsplit: int = -1) -> list[str]:
    if maxsplit < 0:
        if sep is None or not _overlaps(sep): return s.split(sep)
        maxsplit = len(s)
    out: list[str] = []
    if sep is not None:
        if sep == "":
            raise ValueError("empty separator")
        while len(out) < maxsplit:
            i = s.rfind(sep)
            if i < 0: break
            out.append(s[i + len(sep):])
            s = s[:i]
        out.append(s)
    else:
        s = s.rstrip()
        while s and len(out) < maxsplit:
            i = len(s)
            while i > 0 and not s[i - 1].isspace(): i -= 1
            out.append(s[i:])
            s = s[:i].rstrip()
        if s: out.append(s)
    out.reverse()
    return out

# Letters with a title case of their own (U+01C5) are neither upper nor lower case and stay; a capital sigma at the end of a word becomes the small one for that place
def _str_swapcase(s: str) -> str:
    if "\u03a3" not in s: return "".join([c.lower() if c.isupper() else c.upper() if c.islower() else c for c in s])
    out: list[str] = []
    for i, c in enumerate(s):
        if c == "\u03a3": out.append("\u03c2" if s[:i + 1].lower()[-1] == "\u03c2" and ("A" + s[i:]).lower()[1] == "\u03c2" else "\u03c3")
        else: out.append(c.lower() if c.isupper() else c.upper() if c.islower() else c)
    return "".join(out)

def _str_expandtabs(s: str, tabsize: int = 8) -> str:
    out: list[str] = []
    col = 0
    for c in s:
        if c == "\t":
            n = tabsize - col % tabsize if tabsize > 0 else 0
            out.append(" " * n)
            col += n
        else:
            out.append(c)
            col = 0 if c == "\n" or c == "\r" else col + 1
    return "".join(out)
# Folding is that of Unicode: small letters of the capital ones. The exceptions: Cherokee, whose capital letters are the older ones, the i without a dot, and a capital ß.
def _str_casefold(s: str) -> str:
    small = s.lower()
    if len(small.encode()) == len(small): return small
    out = ""
    for c in s:
        if c < "\x80": out += c.lower()
        elif "\u13a0" <= c and c <= "\u13fd" or "\uab70" <= c and c <= "\uabbf": out += c.upper()
        elif c == "\u0131": out += c
        elif c == "\u1e9e": out += "ss"
        else: out += c.upper().lower()
    return out
# ascii(x): the characters of repr(x) that are not ASCII become \x, \u or \U
def _ascii(s: str) -> str:
    if len(s.encode()) == len(s): return s
    out = ""
    for c in s:
        n = ord(c)
        if n < 128: out += c
        elif n < 256: out += "\\x" + hex(n)[2:]
        elif n < 65536: out += "\\u" + hex(n)[2:].rjust(4, "0")
        else: out += "\\U" + hex(n)[2:].rjust(8, "0")
    return out
# Where the first character of a name is not just a letter, and the others not just letters and digits: ranges of characters for which the answer is the other one
def _first_of_name() -> str: return ("\u037a\u037a\u0e33\u0e33\u0eb3\u0eb3\u16ee\u16f0\u1885\u1886\u2118\u2118\u212e\u212e\u2160\u2182\u2185\u2188\u2e2f\u2e2f\u3007\u3007\u3021\u3029\u3038\u303a\ua6e6\ua6ef"
    "\ufc5e\ufc63\ufdfa\ufdfb\ufe70\ufe70\ufe72\ufe72\ufe74\ufe74\ufe76\ufe76\ufe78\ufe78\ufe7a\ufe7a\ufe7c\ufe7c\ufe7e\ufe7e\uff9e\uff9f\U00010140\U00010174"
    "\U00010341\U00010341\U0001034a\U0001034a\U000103d1\U000103d5\U00012400\U0001246e")
def _rest_of_name() -> str: return ("\u00b2\u00b3\u00b7\u00b7\u00b9\u00b9\u00bc\u00be\u0300\u036f\u037a\u037a\u0387\u0387\u0483\u0487\u0591\u05bd\u05bf\u05bf\u05c1\u05c2\u05c4\u05c5\u05c7\u05c7\u0610\u061a"
    "\u064b\u065f\u0670\u0670\u06d6\u06dc\u06df\u06e4\u06e7\u06e8\u06ea\u06ed\u0711\u0711\u0730\u074a\u07a6\u07b0\u07eb\u07f3\u07fd\u07fd\u0816\u0819\u081b\u0823\u0825\u0827"
    "\u0829\u082d\u0859\u085b\u0898\u089f\u08ca\u08e1\u08e3\u0903\u093a\u093c\u093e\u094f\u0951\u0957\u0962\u0963\u0981\u0983\u09bc\u09bc\u09be\u09c4\u09c7\u09c8\u09cb\u09cd"
    "\u09d7\u09d7\u09e2\u09e3\u09f4\u09f9\u09fe\u09fe\u0a01\u0a03\u0a3c\u0a3c\u0a3e\u0a42\u0a47\u0a48\u0a4b\u0a4d\u0a51\u0a51\u0a70\u0a71\u0a75\u0a75\u0a81\u0a83\u0abc\u0abc"
    "\u0abe\u0ac5\u0ac7\u0ac9\u0acb\u0acd\u0ae2\u0ae3\u0afa\u0aff\u0b01\u0b03\u0b3c\u0b3c\u0b3e\u0b44\u0b47\u0b48\u0b4b\u0b4d\u0b55\u0b57\u0b62\u0b63\u0b72\u0b77\u0b82\u0b82"
    "\u0bbe\u0bc2\u0bc6\u0bc8\u0bca\u0bcd\u0bd7\u0bd7\u0bf0\u0bf2\u0c00\u0c04\u0c3c\u0c3c\u0c3e\u0c44\u0c46\u0c48\u0c4a\u0c4d\u0c55\u0c56\u0c62\u0c63\u0c78\u0c7e\u0c81\u0c83"
    "\u0cbc\u0cbc\u0cbe\u0cc4\u0cc6\u0cc8\u0cca\u0ccd\u0cd5\u0cd6\u0ce2\u0ce3\u0cf3\u0cf3\u0d00\u0d03\u0d3b\u0d3c\u0d3e\u0d44\u0d46\u0d48\u0d4a\u0d4d\u0d57\u0d5e\u0d62\u0d63"
    "\u0d70\u0d78\u0d81\u0d83\u0dca\u0dca\u0dcf\u0dd4\u0dd6\u0dd6\u0dd8\u0ddf\u0df2\u0df3\u0e31\u0e31\u0e34\u0e3a\u0e47\u0e4e\u0eb1\u0eb1\u0eb4\u0ebc\u0ec8\u0ece\u0f18\u0f19"
    "\u0f2a\u0f33\u0f35\u0f35\u0f37\u0f37\u0f39\u0f39\u0f3e\u0f3f\u0f71\u0f84\u0f86\u0f87\u0f8d\u0f97\u0f99\u0fbc\u0fc6\u0fc6\u102b\u103e\u1056\u1059\u105e\u1060\u1062\u1064"
    "\u1067\u106d\u1071\u1074\u1082\u108d\u108f\u108f\u109a\u109d\u135d\u135f\u1372\u137c\u1712\u1715\u1732\u1734\u1752\u1753\u1772\u1773\u17b4\u17d3\u17dd\u17dd\u17f0\u17f9"
    "\u180b\u180d\u180f\u180f\u1885\u1886\u18a9\u18a9\u1920\u192b\u1930\u193b\u1a17\u1a1b\u1a55\u1a5e\u1a60\u1a7c\u1a7f\u1a7f\u1ab0\u1abd\u1abf\u1ace\u1b00\u1b04\u1b34\u1b44"
    "\u1b6b\u1b73\u1b80\u1b82\u1ba1\u1bad\u1be6\u1bf3\u1c24\u1c37\u1cd0\u1cd2\u1cd4\u1ce8\u1ced\u1ced\u1cf4\u1cf4\u1cf7\u1cf9\u1dc0\u1dff\u203f\u2040\u2054\u2054\u2070\u2070"
    "\u2074\u2079\u2080\u2089\u20d0\u20dc\u20e1\u20e1\u20e5\u20f0\u2118\u2118\u212e\u212e\u2150\u215f\u2189\u2189\u2460\u249b\u24ea\u24ff\u2776\u2793\u2cef\u2cf1\u2cfd\u2cfd"
    "\u2d7f\u2d7f\u2de0\u2dff\u2e2f\u2e2f\u302a\u302f\u3099\u309a\u3192\u3195\u3220\u3229\u3248\u324f\u3251\u325f\u3280\u3289\u32b1\u32bf\ua66f\ua66f\ua674\ua67d\ua69e\ua69f"
    "\ua6f0\ua6f1\ua802\ua802\ua806\ua806\ua80b\ua80b\ua823\ua827\ua82c\ua82c\ua830\ua835\ua880\ua881\ua8b4\ua8c5\ua8e0\ua8f1\ua8ff\ua8ff\ua926\ua92d\ua947\ua953\ua980\ua983"
    "\ua9b3\ua9c0\ua9e5\ua9e5\uaa29\uaa36\uaa43\uaa43\uaa4c\uaa4d\uaa7b\uaa7d\uaab0\uaab0\uaab2\uaab4\uaab7\uaab8\uaabe\uaabf\uaac1\uaac1\uaaeb\uaaef\uaaf5\uaaf6\uabe3\uabea"
    "\uabec\uabed\ufb1e\ufb1e\ufc5e\ufc63\ufdfa\ufdfb\ufe00\ufe0f\ufe20\ufe2f\ufe33\ufe34\ufe4d\ufe4f\ufe70\ufe70\ufe72\ufe72\ufe74\ufe74\ufe76\ufe76\ufe78\ufe78\ufe7a\ufe7a"
    "\ufe7c\ufe7c\ufe7e\ufe7e\uff3f\uff3f\U00010107\U00010133\U00010175\U00010178\U0001018a\U0001018b\U000101fd\U000101fd\U000102e0\U000102fb\U00010320\U00010323"
    "\U00010376\U0001037a\U00010858\U0001085f\U00010879\U0001087f\U000108a7\U000108af\U000108fb\U000108ff\U00010916\U0001091b\U000109bc\U000109bd\U000109c0\U000109cf"
    "\U000109d2\U000109ff\U00010a01\U00010a03\U00010a05\U00010a06\U00010a0c\U00010a0f\U00010a38\U00010a3a\U00010a3f\U00010a48\U00010a7d\U00010a7e\U00010a9d\U00010a9f"
    "\U00010ae5\U00010ae6\U00010aeb\U00010aef\U00010b58\U00010b5f\U00010b78\U00010b7f\U00010ba9\U00010baf\U00010cfa\U00010cff\U00010d24\U00010d27\U00010e60\U00010e7e"
    "\U00010eab\U00010eac\U00010efd\U00010eff\U00010f1d\U00010f26\U00010f46\U00010f54\U00010f82\U00010f85\U00010fc5\U00010fcb\U00011000\U00011002\U00011038\U00011046"
    "\U00011052\U00011065\U00011070\U00011070\U00011073\U00011074\U0001107f\U00011082\U000110b0\U000110ba\U000110c2\U000110c2\U00011100\U00011102\U00011127\U00011134"
    "\U00011145\U00011146\U00011173\U00011173\U00011180\U00011182\U000111b3\U000111c0\U000111c9\U000111cc\U000111ce\U000111cf\U000111e1\U000111f4\U0001122c\U00011237"
    "\U0001123e\U0001123e\U00011241\U00011241\U000112df\U000112ea\U00011300\U00011303\U0001133b\U0001133c\U0001133e\U00011344\U00011347\U00011348\U0001134b\U0001134d"
    "\U00011357\U00011357\U00011362\U00011363\U00011366\U0001136c\U00011370\U00011374\U00011435\U00011446\U0001145e\U0001145e\U000114b0\U000114c3\U000115af\U000115b5"
    "\U000115b8\U000115c0\U000115dc\U000115dd\U00011630\U00011640\U000116ab\U000116b7\U0001171d\U0001172b\U0001173a\U0001173b\U0001182c\U0001183a\U000118ea\U000118f2"
    "\U00011930\U00011935\U00011937\U00011938\U0001193b\U0001193e\U00011940\U00011940\U00011942\U00011943\U000119d1\U000119d7\U000119da\U000119e0\U000119e4\U000119e4"
    "\U00011a01\U00011a0a\U00011a33\U00011a39\U00011a3b\U00011a3e\U00011a47\U00011a47\U00011a51\U00011a5b\U00011a8a\U00011a99\U00011c2f\U00011c36\U00011c38\U00011c3f"
    "\U00011c5a\U00011c6c\U00011c92\U00011ca7\U00011ca9\U00011cb6\U00011d31\U00011d36\U00011d3a\U00011d3a\U00011d3c\U00011d3d\U00011d3f\U00011d45\U00011d47\U00011d47"
    "\U00011d8a\U00011d8e\U00011d90\U00011d91\U00011d93\U00011d97\U00011ef3\U00011ef6\U00011f00\U00011f01\U00011f03\U00011f03\U00011f34\U00011f3a\U00011f3e\U00011f42"
    "\U00011fc0\U00011fd4\U00013440\U00013440\U00013447\U00013455\U00016af0\U00016af4\U00016b30\U00016b36\U00016b5b\U00016b61\U00016e80\U00016e96\U00016f4f\U00016f4f"
    "\U00016f51\U00016f87\U00016f8f\U00016f92\U00016fe4\U00016fe4\U00016ff0\U00016ff1\U0001bc9d\U0001bc9e\U0001cf00\U0001cf2d\U0001cf30\U0001cf46\U0001d165\U0001d169"
    "\U0001d16d\U0001d172\U0001d17b\U0001d182\U0001d185\U0001d18b\U0001d1aa\U0001d1ad\U0001d242\U0001d244\U0001d2c0\U0001d2d3\U0001d2e0\U0001d2f3\U0001d360\U0001d378"
    "\U0001da00\U0001da36\U0001da3b\U0001da6c\U0001da75\U0001da75\U0001da84\U0001da84\U0001da9b\U0001da9f\U0001daa1\U0001daaf\U0001e000\U0001e006\U0001e008\U0001e018"
    "\U0001e01b\U0001e021\U0001e023\U0001e024\U0001e026\U0001e02a\U0001e08f\U0001e08f\U0001e130\U0001e136\U0001e2ae\U0001e2ae\U0001e2ec\U0001e2ef\U0001e4ec\U0001e4ef"
    "\U0001e8c7\U0001e8d6\U0001e944\U0001e94a\U0001ec71\U0001ecab\U0001ecad\U0001ecaf\U0001ecb1\U0001ecb4\U0001ed01\U0001ed2d\U0001ed2f\U0001ed3d\U0001f100\U0001f10c"
    "\U000e0100\U000e01ef")
def _str_isidentifier(s: str) -> bool:
    if not s: return False
    first = True
    for c in s:
        if c < "\x80":
            if not (c == "_" or c.isalpha() or not first and c.isdigit()): return False
        elif first:
            if c.isalpha() == _in_ranges(c, _first_of_name()): return False
        elif c.isalnum() == _in_ranges(c, _rest_of_name()): return False
        first = False
    return True
def _str_isascii(s: str) -> bool:
    for c in s:
        if ord(c) > 127: return False
    return True
def _str_istitle(s: str) -> bool:
    cased = False
    inside = False
    for c in s:
        if c.isupper() or c >= "\u01c5" and c in "\u01c5\u01c8\u01cb\u01f2\u1f88\u1f89\u1f8a\u1f8b\u1f8c\u1f8d\u1f8e\u1f8f\u1f98\u1f99\u1f9a\u1f9b\u1f9c\u1f9d\u1f9e\u1f9f\u1fa8\u1fa9\u1faa\u1fab\u1fac\u1fad\u1fae\u1faf\u1fbc\u1fcc\u1ffc":
            if inside: return False
            inside = True
            cased = True
        elif c.islower():
            if not inside: return False
            cased = True
        else: inside = False
    return cased
def _str_isprintable(s: str) -> bool:
    for c in s:
        if repr(c)[1] == "\\" and c != "\\": return False
    return True
def _str_splitlines(s: str, keepends: bool = False) -> list[str]:
    if not keepends: return s.splitlines()
    out: list[str] = []
    at = 0
    for line in s.splitlines():
        end = at + len(line)
        stop = min(end + (2 if s[end:end + 2] == "\r\n" else 1), len(s))
        out.append(s[at:stop])
        at = stop
    return out

def _next_line(f: File) -> str:
    line = f.readline()
    if not line: raise StopIteration()
    return line
def _file_writelines(f: File, lines: list[str]):
    for line in lines:
        f.write(line)

# next(x, default) for an object with __next__
def _next_or(it, default):
    try: return it.__next__()
    except StopIteration: return default

# The arguments of "...".format() and "..." % (...) when the format is known only at run time. A text has the name of its type for the message of %d.
enum _FormatArg:
    Whole(n: int)
    Truth(b: bool)
    Real(x: float)
    Text(s: str, r: str, t: str)
# What any value is there: numbers stay numbers, also those that may be None
def _fmt_arg(x) -> _FormatArg:
    if x is None: return _FormatArg.Text("None", "None", "NoneType")
    else: return _fmt_some(x)
def _fmt_some(x) -> _FormatArg:
    if isinstance(x, bool): return _FormatArg.Truth(x)
    elif isinstance(x, (int, i8, i16, i32, u8, u16, u32)): return _FormatArg.Whole(int(x))
    elif isinstance(x, u64): return _FormatArg.Whole(int(x)) if x < u64(1) << 63 else _FormatArg.Text(str(x), str(x), "u64")
    elif isinstance(x, (float, f32)): return _FormatArg.Real(float(x))
    else: return _FormatArg.Text(str(x), repr(x), str(type(x)))
# The same for a json.Value, which tells what it holds: 0 a text or anything else, 1 a bool, 2 an int, 3 a float
def _fmt_value(kind: int, n: int, x: float, s: str, r: str, t: str) -> _FormatArg:
    return _FormatArg.Truth(n != 0) if kind == 1 else _FormatArg.Whole(n) if kind == 2 else _FormatArg.Real(x) if kind == 3 else _FormatArg.Text(s, r, t)
def _no_args() -> list[_FormatArg]: return []
def _fmt_one(a: _FormatArg, conv: str, spec: str) -> str:
    match a:
        case Whole(n): return f"{n:{spec}}" if not conv else f"{str(n):{spec}}"
        case Truth(b): return _format_bool(b, spec) if not conv else f"{str(b):{spec}}"
        case Real(x): return f"{x:{spec}}" if not conv else f"{str(x):{spec}}"
        case Text(s, r, _): return f"{r if conv == 'r' else _ascii(r) if conv == 'a' else s:{spec}}"
def _format_text(f: str, args: list[_FormatArg], names: list[str], values: list[_FormatArg]) -> str:
    out: list[str] = []
    auto = 0
    i = 0
    while i < len(f):
        c = f[i]
        i += 1
        if c == "}":
            if f[i:i + 1] != "}": raise ValueError("Single '}' encountered in format string")
            i += 1
        elif c == "{":
            if f[i:i + 1] == "{": i += 1
            else:
                # {key!conv:spec}, the spec may contain {} again
                depth = 1
                start = i
                while i < len(f) and depth > 0:
                    if f[i] == "{": depth += 1
                    if f[i] == "}": depth -= 1
                    i += 1
                if depth > 0: raise ValueError("expected '}' before end of string")
                key, _, spec = f[start:i - 1].partition(":")
                key, _, conv = key.partition("!")
                if key == "":
                    key = str(auto)
                    auto += 1
                if "{" in spec:
                    if "{}" in spec:
                        spec = spec.replace("{}", "{" + str(auto) + "}", 1)
                        auto += 1
                    spec = _format_text(spec, args, names, values)
                if key.isdigit():
                    if int(key) >= len(args): raise IndexError(f"Replacement index {key} out of range for positional args tuple")
                    out.append(_fmt_one(args[int(key)], conv, spec))
                else:
                    if key not in names: raise KeyError(key)
                    out.append(_fmt_one(values[names.index(key)], conv, spec))
                continue
        out.append(c)
    return "".join(out)
# mapping: 1 when the value on the right has [] and is no tuple, so nothing has to use it, as in Python: "a" % {"b": 1}; 2 when it is a dict
def _percent(f: str, args: list[_FormatArg], names: list[str] = [], mapping: int = 0) -> str:
    out: list[str] = []
    named = False                                       # behind %(a)s nothing without a name can follow
    used = len(names)                                   # behind the values that have names
    i = 0
    while True:
        at = i
        while at < len(f) and f[at] != "%": at += 1
        if at > i: out.append(f[i:at])
        if at == len(f): break
        i = at + 1
        if f[i:i + 1] == "%":
            out.append("%")
            i += 1
            continue
        name = ""
        if f[i:i + 1] == "(":
            end = f.find(")", i)
            if end < 0: raise ValueError("incomplete format key")
            name = f[i + 1:end]
            i = end + 1
            if mapping < 2: raise TypeError("list indices must be integers or slices, not str" if mapping else "format requires a mapping")
            if name not in names: raise KeyError(name)
            named = True
        start = i
        while i < len(f) and f[i] in "-+ 0#": i += 1
        flags = f[start:i]
        easy = flags == "" or len(flags) == 1 and flags != "-"      # what stands there is a format specification as it is
        wide, digits = -1, -1
        if f[i:i + 1] == "*":
            easy = False
            wide = _star_arg(args, used, named)
            used += 1
            i += 1
            if wide < 0: flags, wide = flags + "-", -wide
        else:
            while i < len(f) and "0" <= f[i] <= "9":
                wide = max(wide, 0) * 10 + ord(f[i]) - 48
                i += 1
        if f[i:i + 1] == ".":
            i += 1
            if f[i:i + 1] == "*":
                easy = False
                digits = max(_star_arg(args, used, named), 0)
                used += 1
                i += 1
            else:
                while i < len(f) and "0" <= f[i] <= "9":
                    digits = max(digits, 0) * 10 + ord(f[i]) - 48
                    i += 1
                if digits < 0: easy, digits = False, 0
        spec = f[start:i] if easy else ""
        while i < len(f) and f[i] in "hlL": i += 1
        if i >= len(f): raise ValueError("incomplete format")
        kind = f[i]
        i += 1
        if name: a = args[names.index(name)]
        else:
            a = _next_arg(args, used, named)
            used += 1
        if kind in "sra":
            text = _fmt_one(a, "" if kind == "s" else kind, "")
            if digits >= 0: text = text[:digits]
            out.append(text if wide < 0 else _padded("", text, flags, wide, False))
            continue
        match a:                                        # True is text for %s and %r only
            case Truth(b): a = _FormatArg.Whole(1 if b else 0)
            case _: pass
        if kind not in "diuxXoceEfFgG": raise ValueError(f"unsupported format character '{kind}' ({hex(ord(kind))}) at index {i - 1}")
        match a:
            case Whole(n):
                if kind == "c": out.append(_padded("", chr(n), flags, wide, False))
                elif kind in "eEfFgG": out.append(f"{float(n):{(spec if easy else _spec_of(flags, wide, digits)) + kind}}")
                elif digits >= 0: out.append(_whole_digits(n, flags, wide, digits, kind))
                else: out.append(f"{n:{(spec if easy else _spec_of(flags, wide, -1)) + ('d' if kind in 'iu' else kind)}}")
            case Truth(_): pass
            case Real(x):
                if kind in "eEfFgG": out.append(f"{x:{(spec if easy else _spec_of(flags, wide, digits)) + kind}}")
                elif kind in "diu": out.append(_whole_digits(int(x), flags, wide, digits, kind))
                else: raise TypeError(f"%{kind} format: an integer is required, not float" if kind != "c" else "%c requires int or char")
            case Text(s, _, t):
                if kind != "c": raise TypeError(f"%{kind} format: {'an integer' if kind in 'xXo' else 'a real number'} is required, not {t}" if kind not in "eEfFgG" else f"must be real number, not {t}")
                if t != "str" or len(s) != 1: raise TypeError("%c requires int or char")
                out.append(_padded("", s, flags, wide, False))
    if used < len(args) and mapping == 0: raise TypeError("not all arguments converted during string formatting")
    return "".join(out)
def _next_arg(args: list[_FormatArg], used: int, named: bool) -> _FormatArg:
    if named or used >= len(args): raise TypeError("not enough arguments for format string")
    return args[used]
# The width or the precision for a * in the format
def _star_arg(args: list[_FormatArg], used: int, named: bool) -> int:
    match _next_arg(args, used, named):
        case Whole(n): return n
        case Truth(b): return 1 if b else 0
        case _: raise TypeError("* wants int")
def _padded(sign: str, s: str, flags: str, wide: int, number: bool) -> str:
    if "-" in flags: return (sign + s).ljust(wide)
    if number and "0" in flags: return sign + s.rjust(wide - len(sign), "0")
    return (sign + s).rjust(wide)
# "%8.3d": at least three digits. A width or a precision of -1 is none.
def _whole_digits(n: int, flags: str, wide: int, digits: int, kind: str) -> str:
    s = f"{n:x}" if kind == "x" else f"{n:X}" if kind == "X" else f"{n:o}" if kind == "o" else str(n)
    sign = "-" if n < 0 else "+" if "+" in flags else " " if " " in flags else ""
    if n < 0: s = s[1:]
    if "#" in flags and kind in "xXo": sign += "0" + kind
    return _padded(sign, s.rjust(digits, "0"), flags, wide, True)
# The same flags, width and precision in a format specification
def _spec_of(flags: str, wide: int, digits: int) -> str:
    left = "-" in flags
    head = ("<" if left and wide >= 0 else "") + ("+" if "+" in flags else " " if " " in flags else "") + ("#" if "#" in flags else "")
    if wide >= 0: head += ("0" if "0" in flags and not left else "") + str(wide)
    return head + f".{digits}" if digits >= 0 else head
# "%*d" % (n, x): the head of the format specification and the width; a negative one means left. "%.*f": a negative precision is none at all.
def _star_width(n: int, left: str, right: str) -> str: return left + str(-n) if n < 0 else right + str(n)
def _star_digits(n: int) -> str: return str(max(n, 0))
def _whole_format(n: int, flags: str, wide: int, digits: int, kind: str) -> str:
    return _whole_digits(n, flags + "-", -wide, digits, kind) if wide < 0 else _whole_digits(n, flags, wide, digits, kind)

# round(int, digits): half to even, like Python
def _round_int(v: int, digits: int) -> int:
    if digits >= 0: return v
    if digits < -19: return 0
    if digits == -19:
        if v > 5000000000000000000 or v < -5000000000000000000: raise OverflowError("integer overflow")
        return 0
    unit = 10 ** -digits
    # towards zero first: this product cannot overflow
    q = v // unit if v >= 0 or v % unit == 0 else v // unit + 1
    rest = abs(v - q * unit)
    if rest * 2 > unit or (rest * 2 == unit and q % 2 != 0): q += 1 if v > 0 else -1
    return q * unit

# A set that cannot change, so that it can be a key of a dict or an element of a set.
class frozenset[T]:
    _s: set[T]
    def __contains__(self, x: T) -> bool: return x in self._s
    def __len__(self) -> int: return len(self._s)
    def __iter__(self) -> Iterator[T]:
        for x in self._s: yield x
    def __bool__(self) -> bool: return len(self._s) > 0
    def __eq__(self, o: frozenset[T]) -> bool: return self._s == o._s
    def __hash__(self) -> int:
        h = 1927868237 * (len(self._s) + 1)
        for x in self._s: h ^= hash(x) *% 3644798167 ^ 89869747
        return h
    def __or__(self, o: frozenset[T]) -> frozenset[T]: return _frozen(self._s | o._s)
    def __and__(self, o: frozenset[T]) -> frozenset[T]: return _frozen(self._s & o._s)
    def __sub__(self, o: frozenset[T]) -> frozenset[T]: return _frozen(self._s - o._s)
    def __xor__(self, o: frozenset[T]) -> frozenset[T]: return _frozen(self._s ^ o._s)
    def __le__(self, o: frozenset[T]) -> bool: return self._s <= o._s
    def __lt__(self, o: frozenset[T]) -> bool: return self._s < o._s
    def __ge__(self, o: frozenset[T]) -> bool: return o._s <= self._s
    def __gt__(self, o: frozenset[T]) -> bool: return o._s < self._s
    def union(self, o) -> frozenset[T]: return _frozen(self._s | set(o))
    def intersection(self, o) -> frozenset[T]: return _frozen(self._s & set(o))
    def difference(self, o) -> frozenset[T]: return _frozen(self._s - set(o))
    def issubset(self, o) -> bool: return self._s <= set(o)
    def issuperset(self, o) -> bool: return set(o) <= self._s
    def isdisjoint(self, o) -> bool: return not self._s & set(o)
    def copy(self) -> frozenset[T]: return self
    def __repr__(self) -> str: return f"frozenset({self._s!r})" if self._s else "frozenset()"
def _frozen[T](s: set[T]) -> frozenset[T]:
    return frozenset[T](s)

# A tuple whose size is known only when the program runs: tuple(xs), tuple[int, ...]
struct vartuple[T]:
    _v: list[T]
    def __len__(self) -> int: return len(self._v)
    def __bool__(self) -> bool: return len(self._v) > 0
    def __iter__(self) -> Iterator[T]:
        for x in self._v: yield x
    def __contains__(self, x: T) -> bool: return x in self._v
    def __getitem__(self, i):
        if isinstance(i, slice):
            a, step, n = i._places(len(self._v))
            return vartuple[T]([self._v[a + k * step] for k in range(n)])
        else: return self._v[i]
    def __eq__(self, o: vartuple[T]) -> bool: return self._v == o._v
    def __lt__(self, o: vartuple[T]) -> bool: return self._v < o._v
    def __le__(self, o: vartuple[T]) -> bool: return self._v <= o._v
    def __gt__(self, o: vartuple[T]) -> bool: return self._v > o._v
    def __ge__(self, o: vartuple[T]) -> bool: return self._v >= o._v
    def __hash__(self) -> int:
        h = 2870177450012600261
        for x in self._v: h = (h +% hash(x) *% 5030930201920786804) *% 6103515625 ^ 97531
        return h
    def __add__(self, o: vartuple[T]) -> vartuple[T]: return vartuple[T](self._v + o._v)
    def __radd__(self, o: vartuple[T]) -> vartuple[T]: return vartuple[T](o._v + self._v)
    def __mul__(self, n: int) -> vartuple[T]: return vartuple[T](self._v * n)
    def __rmul__(self, n: int) -> vartuple[T]: return vartuple[T](self._v * n)
    def index(self, x: T, start: int = 0) -> int: return self._v.index(x, start)
    def count(self, x: T) -> int: return self._v.count(x)
    def __repr__(self) -> str:
        if len(self._v) == 1: return f"({self._v[0]!r},)"
        return "(" + ", ".join(repr(x) for x in self._v) + ")"

# ---------------------------------------------------------------- files

extern def cys_platform() -> str threadsafe
extern def cys_file_tell(f: File) -> int threadsafe
extern def cys_file_seek(f: File, offset: int, whence: int) -> int threadsafe changes f
extern def cys_file_truncate(f: File, size: int) -> int threadsafe changes f
extern def cys_file_line(f: File) -> list[u8] threadsafe changes f
extern def cys_file_name(f: File) -> str threadsafe
extern def cys_file_mode(f: File) -> str threadsafe
extern def cys_file_can(f: File, write: bool) -> bool threadsafe
extern def cys_file_closed(f: File) -> bool threadsafe
extern def cys_file_isatty(f: File) -> bool threadsafe

# The methods and attributes that files have besides those of the compiler: f.seek(0) is _file_seek(f, 0). Positions count bytes.
def _file_seek(f: File, offset: int, whence: int = 0) -> int: return cys_file_seek(f, offset, whence)
def _file_tell(f: File) -> int: return cys_file_tell(f)
def _file_truncate(f: File, size: int? = None) -> int: return cys_file_truncate(f, size ?? -1)
def _file_readable(f: File) -> bool: return cys_file_can(f, False)
def _file_writable(f: File) -> bool: return cys_file_can(f, True)
def _file_seekable(f: File) -> bool: return not cys_file_isatty(f)
def _file_isatty(f: File) -> bool: return cys_file_isatty(f)
def _file_attr_name(f: File) -> str: return cys_file_name(f)
def _file_attr_mode(f: File) -> str: return cys_file_mode(f)
def _file_attr_closed(f: File) -> bool: return cys_file_closed(f)
def _file_attr_encoding(f: File) -> str: return "utf-8"

# What open(path, "rb") and the other modes with "b" return: the contents and the lines are bytes.
class BinaryFile:
    _f: File
    def read(self, n: int = -1) -> list[u8]: return self._f.read_bytes(n)
    def read_bytes(self, n: int = -1) -> list[u8]: return self._f.read_bytes(n)
    def read1(self, n: int = -1) -> list[u8]: return self._f.read_bytes(n)
    def readinto(self, b: list[u8]) -> int:
        d = self._f.read_bytes(len(b))
        for i in range(len(d)): b[i] = d[i]
        return len(d)
    def readline(self) -> list[u8]: return cys_file_line(self._f)
    def readlines(self) -> list[list[u8]]: return list(self)
    def write(self, data: list[u8]) -> int:
        self._f.write_bytes(data)
        return len(data)
    def write_bytes(self, data: list[u8]): self._f.write_bytes(data)
    def writelines(self, lines: list[list[u8]]):
        for line in lines: self._f.write_bytes(line)
    def seek(self, offset: int, whence: int = 0) -> int: return cys_file_seek(self._f, offset, whence)
    def tell(self) -> int: return cys_file_tell(self._f)
    def truncate(self, size: int? = None) -> int: return cys_file_truncate(self._f, size ?? -1)
    def flush(self): self._f.flush()
    def close(self): self._f.close()
    def readable(self) -> bool: return cys_file_can(self._f, False)
    def writable(self) -> bool: return cys_file_can(self._f, True)
    def seekable(self) -> bool: return not cys_file_isatty(self._f)
    @property
    def name(self) -> str: return cys_file_name(self._f)
    @property
    def mode(self) -> str: return cys_file_mode(self._f)
    @property
    def closed(self) -> bool: return cys_file_closed(self._f)
    def __iter__(self) -> Iterator[list[u8]]:
        while True:
            line = self.readline()
            if not line: return
            yield line
    def __enter__(self) -> BinaryFile: return self
    def __exit__(self): self.close()

# Where the line of `t` that begins at `at` ends, for the argument newline of open() and io.StringIO: "" and None take each of \n, \r and \r\n
def _line_end(t: str, at: int, newline: str?) -> int:
    if newline:
        i = t.find(newline, at)
        return i + len(newline) if i >= 0 else len(t)
    i = t.find("\n", at)
    end = i + 1 if i >= 0 else len(t)
    k = t.find("\r", at, end)
    return end if k < 0 else k + 2 if t[k + 1:k + 2] == "\n" else k + 1
def _any_newlines(t: str) -> str: return t.replace("\r\n", "\n").replace("\r", "\n") if "\r" in t else t

# The options of open() as a number for the runtime: 2 refuses broken UTF-8, 4 leaves it out; 8 times the place of `newline` in the list
def _open_how(encoding: str, errors: str, newline: str) -> int:
    if encoding.lower().replace("_", "-") not in ["utf-8", "utf8", "u8", "cp65001"]: raise LookupError(f"open() has to know the encoding {encoding!r} while compiling: write it as a literal text")
    ends = ["none", "", "\n", "\r", "\r\n"]
    if newline not in ends: raise ValueError(f"illegal newline value: {newline}")
    how = 8 * ends.index(newline)
    if errors == "strict": return how + 2
    if errors == "ignore": return how + 4
    if errors == "replace": return how
    raise LookupError(f"open() does not support errors={errors!r}")
def _open_encoded(path: str, mode: str, encoding: str, errors: str, newline: str) -> EncodedFile:
    if newline not in ["none", "", "\n", "\r", "\r\n"]: raise ValueError(f"illegal newline value: {newline}")
    return EncodedFile(BinaryFile(open(path, mode.replace("t", "") + "b")), encoding, errors, None if newline == "none" else newline)
# open(path, encoding="latin-1"): a text file in another encoding than UTF-8. It is read as a whole when the first text is wanted.
class EncodedFile:
    _f: BinaryFile
    encoding: str
    errors: str
    _newline: str?
    _text: str = ""
    _pos: int = -1          # in _text; -1: nothing is read ahead, the file itself knows the position
    _base: int = 0          # where _text begins in the file
    _raw: str = ""          # _text before the ends of its lines were changed
    def _load(self):
        if self._pos < 0:
            self._base = self._f.tell() if self._f.seekable() else 0
            t = _bytes_decode(self._f.read(), self.encoding, self.errors)
            self._raw = t
            self._text = _any_newlines(t) if self._newline is None else t
            self._pos = 0
    def _to(self, end: int) -> str:
        a = self._pos
        self._pos = min(end, len(self._text))
        return self._text[a:self._pos]
    def read(self, n: int = -1) -> str:
        self._load()
        return self._to(len(self._text) if n < 0 else self._pos + n)
    def readline(self) -> str:
        self._load()
        return self._to(_line_end(self._text, self._pos, self._newline))
    def readlines(self) -> list[str]: return list(self)
    def write(self, text: str) -> int:
        if self._pos >= 0: self.seek(self.tell())
        end = self._newline ?? ("\r\n" if cys_platform() == "windows" else "\n")
        self._f.write(_str_encode_as(text if end == "" or end == "\n" else text.replace("\n", end), self.encoding, self.errors))
        return len(text)
    def writelines(self, lines: list[str]):
        for s in lines: self.write(s)
    # Positions count bytes
    def tell(self) -> int:
        if self._pos < 0: return self._f.tell()
        n = self._pos
        if len(self._raw) != len(self._text):
            n = 0
            for _ in range(self._pos): n += 2 if self._raw[n:n + 2] == "\r\n" else 1
        return self._base + len(_str_encode_as(self._raw[:n], self.encoding, self.errors)) if n else self._base
    def seek(self, offset: int, whence: int = 0) -> int:
        if whence != 0 and offset != 0: raise OSError("can't do nonzero cur-relative seeks" if whence == 1 else "can't do nonzero end-relative seeks")
        if whence == 1: return self.tell()
        if offset != 0 and self.encoding.replace("_", "-") in ["utf-16", "utf-32", "utf-8-sig"]: raise OSError(f"a file in {self.encoding} can only go back to its beginning: its first bytes say how it is to be read")
        self._pos = -1
        return self._f.seek(offset, whence)
    def truncate(self, size: int? = None) -> int:
        if self._pos >= 0: self.seek(self.tell())
        return self._f.truncate(size)
    def readable(self) -> bool: return self._f.readable()
    def writable(self) -> bool: return self._f.writable()
    def seekable(self) -> bool: return self._f.seekable()
    def flush(self): self._f.flush()
    def close(self): self._f.close()
    @property
    def name(self) -> str: return self._f.name
    @property
    def mode(self) -> str: return self._f.mode.replace("b", "")
    @property
    def closed(self) -> bool: return self._f.closed
    def __iter__(self) -> Iterator[str]:
        while True:
            line = self.readline()
            if not line: return
            yield line
    def __enter__(self) -> EncodedFile: return self
    def __exit__(self): self.close()

# __file__: the source, or where it would be next to the program when it was copied to another machine together with its files
extern def cys_isfile(path: str) -> bool threadsafe
extern def cys_exe_path() -> str threadsafe
def _source_file(path: str, near: str) -> str:
    if cys_isfile(path): return path
    exe = cys_exe_path()
    cut = max(exe.rfind("/"), exe.rfind("\\"))
    return exe[:cut + 1] + near if cut >= 0 else path

# type(x).__name__: list, not list[int]
def _bare_name(s: str) -> str:
    i = s.find("[")
    return s[:i] if i > 0 else s

# sum() of objects; x is None when there were none
def _sum_or_zero[T](x: T?) -> T: return T(0) if x is None else x
def _sum_or_error[T](x: T?) -> T:
    if x is None: raise ValueError("sum() of no values would be the int 0, which is of another type than the values: give a start value")
    return x

# ---------------------------------------------------------------- methods of numbers

def _num_as_integer_ratio(x) -> (int, int):
    if isinstance(x, float):
        if x - x != 0.0: raise OverflowError("cannot convert Infinity to integer ratio") if x == x else ValueError("cannot convert NaN to integer ratio")
        d = 1
        while x != float(int(x)) if abs(x) < 9e18 else False:
            x *= 2.0
            d *= 2
        return (int(x), d)
    else: return (int(x), 1)
def _num_conjugate(x): return x
# A bool with a format spec is a number, but with an empty one, which may only be known while the program runs, it is the text True or False
def _format_bool(v: bool, spec: str) -> str: return f"{int(v):{spec}}" if spec else str(v)
# Classes without a __format__ take no specification
def _format_object(x, spec: str) -> str:
    if spec: raise TypeError(f"unsupported format string passed to {'tuple' if isinstance(x, vartuple) else _bare_name(str(type(x)))}.__format__")
    return str(x)
def _num_to_bytes(x: int, length: int = 1, byteorder: str = "big", signed: bool = False) -> list[u8]:
    if x < 0 and not signed: raise OverflowError("can't convert negative int to unsigned")
    if length < 8 and (x >= 1 << length * 8 - (1 if signed else 0) or x < -(1 << max(length * 8 - 1, 0))): raise OverflowError("int too big to convert")
    out = [u8(x >> min(8 * k, 63) & 255) for k in range(length)]
    if byteorder == "big": out.reverse()
    elif byteorder != "little": raise ValueError("byteorder must be either 'little' or 'big'")
    return out
def _bytes_from_bytes(b: list[u8], byteorder: str = "big", signed: bool = False) -> int:
    if byteorder != "big" and byteorder != "little": raise ValueError("byteorder must be either 'little' or 'big'")
    n = len(b)
    r = 0
    neg = signed and n > 0 and b[0 if byteorder == "big" else n - 1] > 127
    for k in range(n):
        v = int(b[k if byteorder == "big" else n - 1 - k])
        if n - k > 8 or n - k == 8 and v > 127 and not neg:
            if v != (255 if neg else 0): raise OverflowError("the number does not fit in 64 bits: use bigint.BigInt.from_bytes()")
            continue
        r = r << 8 | (v ^ 255 if neg else v)
    return ~r if neg else r
# What the elements of numpy arrays have in addition
def _num_item(x): return x
def _num_tolist(x): return x
def _num_copy(x): return x
def _num_astype(x, dtype): return dtype(x)
extern "math.h" def __builtin_pow(x: float, y: float) -> float
def _num_round(x, decimals: int = 0):
    if isinstance(x, (float, f32)):
        unit = __builtin_pow(10.0, float(abs(decimals)))      # inf when there are more than 308
        return _rint(x * unit) / unit if decimals >= 0 else _rint(x / unit) * unit
    else: return x if decimals >= 0 else round(x, decimals)
def _rint(x: float) -> float: return float(round(x)) if abs(x) < 4503599627370496.0 else x
def _num_sum(x): return x
def _num_mean(x): return float(x)
def _num_max(x): return x
def _num_min(x): return x
def _attr_real(x): return x
def _attr_imag(x):
    if isinstance(x, float): return 0.0
    else: return 0
def _attr_numerator(x): return x
def _attr_denominator(x) -> int: return 1
def _attr_shape(x): return ()
def _attr_ndim(x) -> int: return 0
def _attr_size(x) -> int: return 1

# ---------------------------------------------------------------- methods of bytes

def _bytes_at(b: list[u8], sub: list[u8], i: int) -> bool:
    if i < 0 or i + len(sub) > len(b): return False
    for k in range(len(sub)):
        if b[i + k] != sub[k]: return False
    return True
def _bytes_find(b: list[u8], sub, start: int = 0, end: int = 9223372036854775807) -> int:
    lo, hi = _span(len(b), start, end)
    if isinstance(sub, list[u8]):
        n = len(sub)
        if lo > hi: return -1
        if n == 0: return lo
        first = sub[0]
        for i in range(lo, hi - n + 1):
            if b[i] == first and (n == 1 or _bytes_at(b, sub, i)): return i
        return -1
    else:
        for i in range(lo, hi):
            if b[i] == sub: return i
        return -1
def _bytes_in(sub: list[u8], b: list[u8]) -> bool: return _bytes_find(b, sub) >= 0
def _bytes_rfind(b: list[u8], sub: list[u8], start: int = 0, end: int = 9223372036854775807) -> int:
    lo, hi = _span(len(b), start, end)
    i = hi - len(sub)
    while i >= lo:
        if _bytes_at(b, sub, i): return i
        i -= 1
    return -1
def _bytes_index(b: list[u8], sub, start: int = 0, end: int = 9223372036854775807) -> int:
    i = _bytes_find(b, sub, start, end)
    if i < 0: raise ValueError("subsection not found")
    return i
def _bytes_rindex(b: list[u8], sub: list[u8], start: int = 0, end: int = 9223372036854775807) -> int:
    i = _bytes_rfind(b, sub, start, end)
    if i < 0: raise ValueError("subsection not found")
    return i
def _bytes_count(b: list[u8], sub, start: int = 0, end: int = 9223372036854775807) -> int:
    lo, hi = _span(len(b), start, end)
    if isinstance(sub, list[u8]):
        if not sub: return max(hi - lo + 1, 0)
        n = 0
        while True:
            i = _bytes_find(b, sub, lo, hi)
            if i < 0: return n
            n += 1
            lo = i + len(sub)
    else: return sum([1 for i in range(lo, hi) if b[i] == sub])
def _bytes_startswith(b: list[u8], prefix, start: int = 0, end: int = 9223372036854775807) -> bool:
    lo, hi = _span(len(b), start, end)
    if isinstance(prefix, tuple): return any(_bytes_startswith(b, p, start, end) for p in prefix)
    else: return lo + len(prefix) <= hi and _bytes_at(b, prefix, lo)
def _bytes_endswith(b: list[u8], suffix, start: int = 0, end: int = 9223372036854775807) -> bool:
    lo, hi = _span(len(b), start, end)
    if isinstance(suffix, tuple): return any(_bytes_endswith(b, p, start, end) for p in suffix)
    else: return hi - len(suffix) >= lo and _bytes_at(b, suffix, hi - len(suffix))
def _bytes_replace(b: list[u8], old: list[u8], new: list[u8], count: int = -1) -> list[u8]:
    out: list[u8] = []
    at = 0
    if not old:
        for i, x in enumerate(b):
            if count < 0 or i < count: out.extend(new)
            out.append(x)
        if count < 0 or len(b) < count: out.extend(new)
        return out
    while count != 0:
        i = _bytes_find(b, old, at)
        if i < 0: break
        out.extend(b[at:i])
        out.extend(new)
        at = i + len(old)
        count -= 1
    out.extend(b[at:])
    return out
def _is_space(c: u8) -> bool: return c == 32 or 9 <= c <= 13
def _bytes_split(b: list[u8], sep: list[u8]? = None, maxsplit: int = -1) -> list[list[u8]]:
    out: list[list[u8]] = []
    at = 0
    if sep is None:
        while at < len(b):
            while at < len(b) and _is_space(b[at]): at += 1
            if at == len(b): break
            i = at
            if maxsplit >= 0 and len(out) >= maxsplit:
                i = len(b)
                while i > at and _is_space(b[i - 1]): i -= 1
            else:
                while i < len(b) and not _is_space(b[i]): i += 1
            out.append(b[at:i])
            at = i
        return out
    if not sep: raise ValueError("empty separator")
    while maxsplit < 0 or len(out) < maxsplit:
        i = _bytes_find(b, sep, at)
        if i < 0: break
        out.append(b[at:i])
        at = i + len(sep)
    out.append(b[at:])
    return out
def _bytes_rsplit(b: list[u8], sep: list[u8]? = None, maxsplit: int = -1) -> list[list[u8]]:
    if maxsplit < 0:
        if sep is None: return _bytes_split(b)
        maxsplit = len(b)                   # not split(): places of the separator may overlap
    out: list[list[u8]] = []
    end = len(b)
    if sep is None:                         # at runs of white space, which also disappears at both ends
        while True:
            while end > 0 and _is_space(b[end - 1]): end -= 1
            if end == 0: break
            if len(out) == maxsplit:
                out.append(b[:end])
                break
            i = end
            while i > 0 and not _is_space(b[i - 1]): i -= 1
            out.append(b[i:end])
            end = i
        out.reverse()
        return out
    while len(out) < maxsplit:
        i = _bytes_rfind(b, sep, 0, end)
        if i < 0: break
        out.append(b[i + len(sep):end])
        end = i
    out.append(b[:end])
    out.reverse()
    return out
def _bytes_splitlines(b: list[u8], keepends: bool = False) -> list[list[u8]]:
    out: list[list[u8]] = []
    at = 0
    i = 0
    while i < len(b):
        if b[i] == 10 or b[i] == 13:
            end = i + (2 if b[i] == 13 and i + 1 < len(b) and b[i + 1] == 10 else 1)
            out.append(b[at:end if keepends else i])
            at = end
            i = end
        else: i += 1
    if at < len(b): out.append(b[at:])
    return out
def _bytes_partition(b: list[u8], sep: list[u8]) -> (list[u8], list[u8], list[u8]):
    if len(sep) == 0: raise ValueError("empty separator")
    i = _bytes_find(b, sep)
    if i < 0: return (b[:], [], [])
    return (b[:i], sep, b[i + len(sep):])
def _bytes_rpartition(b: list[u8], sep: list[u8]) -> (list[u8], list[u8], list[u8]):
    if len(sep) == 0: raise ValueError("empty separator")
    i = _bytes_rfind(b, sep)
    if i < 0: return ([], [], b[:])
    return (b[:i], sep, b[i + len(sep):])
def _bytes_lstrip(b: list[u8], chars: list[u8]? = None) -> list[u8]:
    i = 0
    while i < len(b) and (_is_space(b[i]) if chars is None else b[i] in chars): i += 1
    return b[i:]
def _bytes_rstrip(b: list[u8], chars: list[u8]? = None) -> list[u8]:
    i = len(b)
    while i > 0 and (_is_space(b[i - 1]) if chars is None else b[i - 1] in chars): i -= 1
    return b[:i]
def _bytes_strip(b: list[u8], chars: list[u8]? = None) -> list[u8]: return _bytes_lstrip(_bytes_rstrip(b, chars), chars)
def _bytes_removeprefix(b: list[u8], prefix: list[u8]) -> list[u8]: return b[len(prefix):] if _bytes_startswith(b, prefix) else b[:]
def _bytes_removesuffix(b: list[u8], suffix: list[u8]) -> list[u8]: return b[:len(b) - len(suffix)] if _bytes_endswith(b, suffix) else b[:]
def _bytes_upper(b: list[u8]) -> list[u8]: return [c - 32 if 97 <= c <= 122 else c for c in b]
def _bytes_lower(b: list[u8]) -> list[u8]: return [c + 32 if 65 <= c <= 90 else c for c in b]
def _bytes_isdigit(b: list[u8]) -> bool: return len(b) > 0 and all(48 <= c <= 57 for c in b)
def _bytes_isalpha(b: list[u8]) -> bool: return len(b) > 0 and all(65 <= c <= 90 or 97 <= c <= 122 for c in b)
def _bytes_isalnum(b: list[u8]) -> bool: return len(b) > 0 and all(48 <= c <= 57 or 65 <= c <= 90 or 97 <= c <= 122 for c in b)
def _bytes_isspace(b: list[u8]) -> bool: return len(b) > 0 and all(_is_space(c) for c in b)
def _bytes_isascii(b: list[u8]) -> bool: return all(c < 128 for c in b)
def _bytes_ljust(b: list[u8], width: int, fill: list[u8] = b" ") -> list[u8]: return b + fill * max(width - len(b), 0)
def _bytes_rjust(b: list[u8], width: int, fill: list[u8] = b" ") -> list[u8]: return fill * max(width - len(b), 0) + b
def _bytes_maketrans(a: list[u8], b: list[u8]) -> list[u8]:
    if len(a) != len(b): raise ValueError("maketrans arguments must have same length")
    t = [u8(i) for i in range(256)]
    for x, y in zip(a, b): t[int(x)] = y
    return t
# Without a table (None) only what `delete` holds goes away
def _bytes_translate(b: list[u8], table: list[u8]?, delete: list[u8] = b"") -> list[u8]:
    if table is None: return [c for c in b if c not in delete]
    if len(table) != 256: raise ValueError("translation table must be 256 characters long")
    return [table[int(c)] for c in b if c not in delete]
@inline
def _hex_digit(x: u8) -> u8: return x + (48 if x < 10 else 87)
def _separator(sep) -> str:
    if isinstance(sep, str): return sep
    else: return sep.decode("latin-1")
# With `sep` between groups of so many bytes, which are counted from the end; from the beginning when the number is negative
def _bytes_hex(b: list[u8], sep = "\0none", bytes_per_sep: int = 1) -> str:
    if not -0x80000000 <= bytes_per_sep < 0x80000000: raise OverflowError("Python int too large to convert to C int")
    n, between = len(b), _separator(sep)
    if between != "\0none":
        if len(between) != 1: raise ValueError("sep must be length 1.")
        if ord(between) > 127: raise ValueError("sep must be ASCII.")
        if bytes_per_sep != 0 and abs(bytes_per_sep) < n: return _hex_groups(b, u8(ord(between)), bytes_per_sep)
    out = [u8(0)] * (2 * n)
    for i in range(n):
        out[2 * i] = _hex_digit(b[i] >> 4)
        out[2 * i + 1] = _hex_digit(b[i] & 15)
    return out.decode()
def _hex_groups(b: list[u8], sep: u8, group: int) -> str:
    out: list[u8] = []
    out.reserve(3 * len(b))
    left = group if group < 0 else -((len(b) - 1) % group + 1)      # so many bytes until the next one, as a negative number
    for c in b:
        if left == 0:
            out.append(sep)
            left = -abs(group)
        out.append(_hex_digit(c >> 4))
        out.append(_hex_digit(c & 15))
        left += 1
    return out.decode()
# float.fromhex("-0x1.8p+1"), rounded once to the nearest float, half to even. As in Python a number that is too large is reported before
# something that stands behind the number.
def _float_fromhex(text: str) -> float:
    bad = "invalid hexadecimal floating-point string"
    s = text.strip(" \t\n\r\f\v").lower()
    neg = s.startswith("-")
    if neg or s.startswith("+"): s = s[1:]
    if s in ("inf", "infinity"): return -1e999 if neg else 1e999
    if s == "nan": return 1e999 - 1e999
    n = len(s)
    i = 2 if s.startswith("0x") else 0
    m, e, digits, dot = 0, 0, 0, False      # the value is m * 2**e
    while i < n:
        d = "0123456789abcdef".find(s[i])
        if d >= 0:
            digits += 1
            if m < 1 << 56: m = m * 16 + d  # 60 bits, and a mark in the last one for everything that follows
            else:
                m |= int(d != 0)
                e += 4
            if dot: e -= 4
        elif s[i] == "." and not dot: dot = True
        else: break
        i += 1
    if digits == 0: raise ValueError(bad)
    if i < n and s[i] == "p":
        i += 1
        less = i < n and s[i] == "-"
        if less or i < n and s[i] == "+": i += 1
        first, k = i, 0
        while i < n and "0" <= s[i] <= "9":
            if k < 1000000000: k = k * 10 + ord(s[i]) - 48
            i += 1
        if i == first: raise ValueError(bad)
        e += -k if less else k
    r = 0.0
    if m != 0:
        top = e + m.bit_length()            # below 2**top
        if top > 1024: raise OverflowError("hexadecimal value too large to represent as a float")
        drop = m.bit_length() - (53 if top > -1022 else 53 - (-1021 - top))     # numbers close to 0 have fewer bits
        if drop > m.bit_length() + 1: m = 0
        elif drop > 0:
            half = 1 << drop - 1
            left = m & 2 * half - 1
            m >>= drop
            e += drop
            if left > half or (left == half and m & 1 == 1): m += 1
            if m.bit_length() + e > 1024: raise OverflowError("hexadecimal value too large to represent as a float")
        r = __builtin_scalbn(float(m), i32(max(e, -2000)))
    if i < n: raise ValueError(bad)
    return -r if neg else r
# bytes.fromhex("61 62"): spaces may stand between two bytes
def _not_hex(i: int) -> Never: raise ValueError(f"non-hexadecimal number found in fromhex() arg at position {i}")
@inline
def _hex_value(c: u8) -> int: return int(c) - 48 if 48 <= c <= 57 else int(c) - 87 if 97 <= c <= 102 else int(c) - 55 if 65 <= c <= 70 else -1
def _str_fromhex(s: str) -> list[u8]:
    b = s.encode()
    for i in range(len(b)):
        if b[i] > 127: _not_hex(i)          # (comes before all others, as in Python)
    out: list[u8] = []
    out.reserve(len(b) >> 1)
    i = 0
    while i < len(b):
        c = b[i]
        if c == 32 or 9 <= c <= 13:
            i += 1
            continue
        high, low = _hex_value(c), _hex_value(b[i + 1]) if i + 1 < len(b) else -1
        if high < 0: _not_hex(i)
        if low < 0: _not_hex(i + 1)
        out.append(u8(high * 16 + low))
        i += 2
    return out

# repr() with escapes for everything that is not ASCII
def ascii(x) -> str:
    r = repr(x)
    if r.isascii(): return r
    out: list[str] = []
    for c in r:
        n = ord(c)
        out.append(c if n < 128 else f"\\x{n:02x}" if n < 256 else f"\\u{n:04x}" if n < 65536 else f"\\U{n:08x}")
    return "".join(out)

# ---------------------------------------------------------------- encodings

class UnicodeError(ValueError): pass
class UnicodeDecodeError(UnicodeError): pass
class UnicodeEncodeError(UnicodeError): pass

def _codec(name: str) -> str:
    n = name.lower().replace("_", "-")
    if n in ["utf-8", "utf8", "u8", "cp65001"]: return "utf-8"
    if n in ["latin-1", "latin1", "iso-8859-1", "iso8859-1", "l1"]: return "latin-1"
    if n in ["ascii", "us-ascii", "646"]: return "ascii"
    if n in ["cp1252", "windows-1252", "1252"]: return "cp1252"
    if n in ["utf-16", "utf16", "utf-16-le", "utf-16-be", "utf-16le", "utf-16be", "utf-32", "utf-32-le", "utf-32-be", "utf-8-sig"]: return n.replace("utf16", "utf-16").replace("16le", "16-le").replace("16be", "16-be")
    raise LookupError(f"unknown encoding: {name}")
_CP1252 = "€\x81‚ƒ„…†‡ˆ‰Š‹Œ\x8dŽ\x8f\x90‘’“”•–—˜™š›œ\x9džŸ"
def _bad_bytes(b: list[u8], out: list[str], errors: str, codec: str, i: int, n: int, why: str):
    # what stands for the n bytes at i that mean nothing
    if errors == "strict":
        where = f"byte 0x{int(b[i]):02x} in position {i}" if n == 1 else f"bytes in position {i}-{i + n - 1}"
        raise UnicodeDecodeError(f"'{codec}' codec can't decode {where}: {why}")
    if errors == "replace": out.append("\ufffd")
    elif errors == "backslashreplace" or errors == "surrogateescape": out.append("".join([f"\\x{int(c):02x}" for c in b[i:i + n]]))
    elif errors != "ignore": raise LookupError(f"unknown error handler name '{errors}'")
def _bytes_decode(b: list[u8], encoding: str = "utf-8", errors: str = "strict") -> str:
    c = _codec(encoding)
    if c == "utf-8-sig":
        if b[:3] == b"\xef\xbb\xbf": return _bytes_decode(b[3:], "utf-8", errors)
        c = "utf-8"
    out: list[str] = []
    n = len(b)
    i = 0
    if c == "utf-8":
        if errors == "strict":
            try: return b.decode()
            except ValueError: pass
        start = 0
        while i < n:
            x = int(b[i])
            if x < 128:
                i += 1
                continue
            need = 1 if 0xC2 <= x < 0xE0 else 2 if 0xE0 <= x < 0xF0 else 3 if 0xF0 <= x < 0xF5 else 0
            have = 0
            while have < need and i + have + 1 < n:
                y = int(b[i + have + 1])
                low = 0xA0 if have == 0 and x == 0xE0 else 0x90 if have == 0 and x == 0xF0 else 0x80
                high = 0x9F if have == 0 and x == 0xED else 0x8F if have == 0 and x == 0xF4 else 0xBF
                if y < low or y > high: break
                have += 1
            if need > 0 and have == need:
                i += need + 1
                continue
            if start < i: out.append(b[start:i].decode())
            _bad_bytes(b, out, errors, "utf-8", i, have + 1, "invalid start byte" if need == 0 else "unexpected end of data" if i + have + 1 >= n else "invalid continuation byte")
            i += have + 1
            start = i
        out.append(b[start:].decode())
    elif c == "latin-1": return "".join([chr(int(x)) for x in b])
    elif c == "ascii":
        for i, x in enumerate(b):
            if x < 128: out.append(chr(int(x)))
            else: _bad_bytes(b, out, errors, "ascii", i, 1, "ordinal not in range(128)")
    elif c == "cp1252":
        for i, x in enumerate(b):
            if x < 128 or x >= 160: out.append(chr(int(x)))
            elif x in [0x81, 0x8d, 0x8f, 0x90, 0x9d]: _bad_bytes(b, out, errors, "charmap", i, 1, "character maps to <undefined>")
            else: out.append(_CP1252[int(x) - 128])
    else:
        # utf-16 and utf-32; without -le or -be a mark at the start tells the order
        w = 2 if "16" in c else 4
        big = c.endswith("-be")
        if not c.endswith("-le") and not big:
            if w == 2 and b[:2] == b"\xff\xfe" or w == 4 and b[:4] == b"\xff\xfe\x00\x00": i = w
            elif w == 2 and b[:2] == b"\xfe\xff" or w == 4 and b[:4] == b"\x00\x00\xfe\xff":
                i = w
                big = True
        while i < n:
            if i + w > n:
                _bad_bytes(b, out, errors, c, i, n - i, "truncated data")
                break
            v = _bytes_from_bytes(b[i:i + w], "big" if big else "little")
            size = w
            if w == 2 and 0xD800 <= v < 0xE000:
                v2 = _bytes_from_bytes(b[i + 2:i + 4], "big" if big else "little") if i + 4 <= n else 0
                if v < 0xDC00 and 0xDC00 <= v2 < 0xE000:
                    v = 0x10000 + (v - 0xD800 << 10) + v2 - 0xDC00
                    size = 4
                else:
                    _bad_bytes(b, out, errors, c, i, 2, "illegal encoding")
                    i += 2
                    continue
            if v > 0x10FFFF or 0xD800 <= v < 0xE000: _bad_bytes(b, out, errors, c, i, size, "code point not in range(0x110000)")
            else: out.append(chr(v))
            i += size
    return "".join(out)
def _str_encode_as(s: str, encoding: str = "utf-8", errors: str = "strict") -> list[u8]:
    c = _codec(encoding)
    if c == "utf-8": return s.encode()
    if c == "utf-8-sig": return b"\xef\xbb\xbf" + s.encode()
    out: list[u8] = []
    if c.startswith("utf-"):
        w = 2 if "16" in c else 4
        order = "big" if c.endswith("-be") else "little"
        if not c.endswith("-be") and not c.endswith("-le"): out.extend(_num_to_bytes(0xFEFF, w, order))
        for ch in s:
            v = ord(ch)
            if w == 2 and v > 0xFFFF:
                v -= 0x10000
                out.extend(_num_to_bytes(0xD800 + (v >> 10), 2, order))
                out.extend(_num_to_bytes(0xDC00 + (v & 1023), 2, order))
            else: out.extend(_num_to_bytes(v, w, order))
        return out
    limit = 128 if c == "ascii" else 256
    for i, ch in enumerate(s):
        v = ord(ch)
        k = _CP1252.find(ch) if c == "cp1252" and v > 127 else -1
        if k >= 0: out.append(u8(128 + k))
        elif v < limit and not (c == "cp1252" and 128 <= v < 160): out.append(u8(v))
        elif errors == "ignore": pass
        elif errors == "replace": out.append(63)
        elif errors == "xmlcharrefreplace": out.extend(f"&#{v};".encode())
        elif errors == "backslashreplace": out.extend((f"\\x{v:02x}" if v < 256 else f"\\u{v:04x}" if v < 65536 else f"\\U{v:08x}").encode())
        elif errors == "namereplace" or errors != "strict": raise LookupError(f"unknown error handler name '{errors}'")
        else: raise UnicodeEncodeError(f"'{'charmap' if c == 'cp1252' else c}' codec can't encode character '\\{f'x{v:02x}' if v < 256 else f'u{v:04x}' if v < 65536 else f'U{v:08x}'}' in position {i}: {'character maps to <undefined>' if c == 'cp1252' else f'ordinal not in range({limit})'}")
    return out

# ---------------------------------------------------------------- more methods of str

# str.maketrans("abc", "xyz", "deleted") and str.maketrans({"a": "b"}); the keys are characters
def _str_maketrans(x: str, y: str, z=_NoStop()):
    a, b = list(x), list(y)
    if len(a) != len(b): raise ValueError("the first two maketrans arguments must have equal length")
    if isinstance(z, _NoStop): return {ord(c): ord(b[i]) for i, c in enumerate(a)}
    else:
        table: dict[int, int?] = {}
        for i, c in enumerate(a): table[ord(c)] = ord(b[i])
        for c in z: table[ord(c)] = None
        return table
def _dict_maketrans(d): return {_code_of(k): v for k, v in d.items()}
def _code_of(k) -> int:
    if isinstance(k, str):
        if len(k) != 1: raise ValueError("string keys in translate table must be of length 1")
        return ord(k)
    else: return k
def _text_of(v) -> str:
    if v is None: return ""
    elif isinstance(v, int): return chr(v)
    else: return str(v)
def _str_translate(s: str, table: Items) -> str:
    if isinstance(table, tuple): return _str_translate(s, _pairs_table(table))
    else: return "".join([_text_of(table[ord(c)]) if ord(c) in table else c for c in s])
def _pairs_table(pairs) -> dict[int, str]:
    if isinstance(pairs, ((),)): return {}
    else:
        d = _pairs_table(pairs[1:])
        # translate() asks for numbers: a key that is a text is never found; of two equal keys the last one counts
        if not isinstance(pairs[0][0], str):
            if pairs[0][0] not in d: d[pairs[0][0]] = _text_of(pairs[0][1])
        return d
# Unicode 15: the zeros of all rows of ten digits, and the first and last characters of the ranges of characters that stand for a number
def _zeros() -> str: return ("0\u0660\u06f0\u07c0\u0966\u09e6\u0a66\u0ae6\u0b66\u0be6\u0c66\u0ce6\u0d66\u0de6\u0e50\u0ed0\u0f20\u1040\u1090\u17e0\u1810\u1946\u19d0\u1a80\u1a90\u1b50\u1bb0\u1c40\u1c50"
    "\ua620\ua8d0\ua900\ua9d0\ua9f0\uaa50\uabf0\uff10\U000104a0\U00010d30\U00011066\U000110f0\U00011136\U000111d0\U000112f0\U00011450\U000114d0\U00011650\U000116c0\U00011730"
    "\U000118e0\U00011950\U00011c50\U00011d50\U00011da0\U00011f50\U00016a60\U00016ac0\U00016b50\U0001d7ce\U0001d7d8\U0001d7e2\U0001d7ec\U0001d7f6\U0001e140\U0001e2f0\U0001e4f0"
    "\U0001e950\U0001fbf0")
def _numbers() -> str: return ("09\u00b2\u00b3\u00b9\u00b9\u00bc\u00be\u0660\u0669\u06f0\u06f9\u07c0\u07c9\u0966\u096f\u09e6\u09ef\u09f4\u09f9\u0a66\u0a6f\u0ae6\u0aef\u0b66\u0b6f\u0b72\u0b77\u0be6\u0bf2"
    "\u0c66\u0c6f\u0c78\u0c7e\u0ce6\u0cef\u0d58\u0d5e\u0d66\u0d78\u0de6\u0def\u0e50\u0e59\u0ed0\u0ed9\u0f20\u0f33\u1040\u1049\u1090\u1099\u1369\u137c\u16ee\u16f0\u17e0\u17e9"
    "\u17f0\u17f9\u1810\u1819\u1946\u194f\u19d0\u19da\u1a80\u1a89\u1a90\u1a99\u1b50\u1b59\u1bb0\u1bb9\u1c40\u1c49\u1c50\u1c59\u2070\u2070\u2074\u2079\u2080\u2089\u2150\u2182"
    "\u2185\u2189\u2460\u249b\u24ea\u24ff\u2776\u2793\u2cfd\u2cfd\u3007\u3007\u3021\u3029\u3038\u303a\u3192\u3195\u3220\u3229\u3248\u324f\u3251\u325f\u3280\u3289\u32b1\u32bf"
    "\u3405\u3405\u3483\u3483\u382a\u382a\u3b4d\u3b4d\u4e00\u4e00\u4e03\u4e03\u4e07\u4e07\u4e09\u4e09\u4e5d\u4e5d\u4e8c\u4e8c\u4e94\u4e94\u4e96\u4e96\u4ebf\u4ec0\u4edf\u4edf"
    "\u4ee8\u4ee8\u4f0d\u4f0d\u4f70\u4f70\u5104\u5104\u5146\u5146\u5169\u5169\u516b\u516b\u516d\u516d\u5341\u5341\u5343\u5345\u534c\u534c\u53c1\u53c4\u56db\u56db\u58f1\u58f1"
    "\u58f9\u58f9\u5e7a\u5e7a\u5efe\u5eff\u5f0c\u5f0e\u5f10\u5f10\u62fe\u62fe\u634c\u634c\u67d2\u67d2\u6f06\u6f06\u7396\u7396\u767e\u767e\u8086\u8086\u842c\u842c\u8cae\u8cae"
    "\u8cb3\u8cb3\u8d30\u8d30\u9621\u9621\u9646\u9646\u964c\u964c\u9678\u9678\u96f6\u96f6\ua620\ua629\ua6e6\ua6ef\ua830\ua835\ua8d0\ua8d9\ua900\ua909\ua9d0\ua9d9\ua9f0\ua9f9"
    "\uaa50\uaa59\uabf0\uabf9\uf96b\uf96b\uf973\uf973\uf978\uf978\uf9b2\uf9b2\uf9d1\uf9d1\uf9d3\uf9d3\uf9fd\uf9fd\uff10\uff19\U00010107\U00010133\U00010140\U00010178"
    "\U0001018a\U0001018b\U000102e1\U000102fb\U00010320\U00010323\U00010341\U00010341\U0001034a\U0001034a\U000103d1\U000103d5\U000104a0\U000104a9\U00010858\U0001085f"
    "\U00010879\U0001087f\U000108a7\U000108af\U000108fb\U000108ff\U00010916\U0001091b\U000109bc\U000109bd\U000109c0\U000109cf\U000109d2\U000109ff\U00010a40\U00010a48"
    "\U00010a7d\U00010a7e\U00010a9d\U00010a9f\U00010aeb\U00010aef\U00010b58\U00010b5f\U00010b78\U00010b7f\U00010ba9\U00010baf\U00010cfa\U00010cff\U00010d30\U00010d39"
    "\U00010e60\U00010e7e\U00010f1d\U00010f26\U00010f51\U00010f54\U00010fc5\U00010fcb\U00011052\U0001106f\U000110f0\U000110f9\U00011136\U0001113f\U000111d0\U000111d9"
    "\U000111e1\U000111f4\U000112f0\U000112f9\U00011450\U00011459\U000114d0\U000114d9\U00011650\U00011659\U000116c0\U000116c9\U00011730\U0001173b\U000118e0\U000118f2"
    "\U00011950\U00011959\U00011c50\U00011c6c\U00011d50\U00011d59\U00011da0\U00011da9\U00011f50\U00011f59\U00011fc0\U00011fd4\U00012400\U0001246e\U00016a60\U00016a69"
    "\U00016ac0\U00016ac9\U00016b50\U00016b59\U00016b5b\U00016b61\U00016e80\U00016e96\U0001d2c0\U0001d2d3\U0001d2e0\U0001d2f3\U0001d360\U0001d378\U0001d7ce\U0001d7ff"
    "\U0001e140\U0001e149\U0001e2f0\U0001e2f9\U0001e4f0\U0001e4f9\U0001e8c7\U0001e8cf\U0001e950\U0001e959\U0001ec71\U0001ecab\U0001ecad\U0001ecaf\U0001ecb1\U0001ecb4"
    "\U0001ed01\U0001ed2d\U0001ed2f\U0001ed3d\U0001f100\U0001f10c\U0001fbf0\U0001fbf9\U00020001\U00020001\U00020064\U00020064\U000200e2\U000200e2\U00020121\U00020121"
    "\U0002092a\U0002092a\U00020983\U00020983\U0002098c\U0002098c\U0002099c\U0002099c\U00020aea\U00020aea\U00020afd\U00020afd\U00020b19\U00020b19\U00022390\U00022390"
    "\U00022998\U00022998\U00023b1b\U00023b1b\U0002626d\U0002626d\U0002f890\U0002f890")
def _str_isnumeric(s: str) -> bool:
    if not s: return False
    for c in s:
        if c < "\x80":
            if c < "0" or c > "9": return False
        elif not _in_ranges(c, _numbers()): return False
    return True
def _in_ranges(c: str, table: str) -> bool:
    a, b = 0, len(table) // 2
    while a < b:
        m = (a + b) // 2
        if table[2 * m + 1] < c: a = m + 1
        else: b = m
    return 2 * a < len(table) and table[2 * a] <= c
def _str_isdecimal(s: str) -> bool:
    if not s: return False
    for c in s:
        if c < "\x80":
            if c < "0" or c > "9": return False
        else:
            n = ord(c)
            if not c.isdigit() or not any(0 <= n - ord(z) <= 9 for z in _zeros()): return False
    return True

# ---------------------------------------------------------------- async def

# What an `async def` function returns: `await` runs it. T is the type of its result.
class Coroutine[T]:
    _f: fn() -> T
    _used: bool = False
    def _await(self) -> T:
        self._start()
        f = self._f
        return f()
    def _start(self):
        if self._used: raise RuntimeError("cannot reuse already awaited coroutine")
        self._used = True
    def close(self): self._used = True
    def __repr__(self) -> str: return "<coroutine object>"
# The same without a result
class _Procedure:
    _f: fn() -> None
    _used: bool = False
    def _await(self):
        self._start()
        f = self._f
        f()
    def _start(self):
        if self._used: raise RuntimeError("cannot reuse already awaited coroutine")
        self._used = True
    def close(self): self._used = True
    def __repr__(self) -> str: return "<coroutine object>"
def _coroutine(f):
    if __gives_value(f()): return Coroutine(f)
    else: return _Procedure(f)
type StopAsyncIteration = StopIteration

# ---------------------------------------------------------------- complex numbers

extern def __builtin_hypot(x: float, y: float) -> float threadsafe
extern def __builtin_scalbn(x: float, n: i32) -> float threadsafe
extern def __builtin_fabs(x: float) -> float threadsafe
extern def __builtin_copysign(x: float, y: float) -> float threadsafe
extern def __builtin_isfinite(x: float) -> i32 threadsafe
extern def __builtin_floor(x: float) -> float threadsafe
extern def __builtin_exp(x: float) -> float threadsafe
extern def __builtin_log(x: float) -> float threadsafe
extern def __builtin_sin(x: float) -> float threadsafe
extern def __builtin_cos(x: float) -> float threadsafe
extern def __builtin_atan2(y: float, x: float) -> float threadsafe

# Complex numbers calculate as in CPython (complexobject.c), to the last bit. An int or float next to one becomes one first.
struct complex:
    real: float
    imag: float
    def __init__(self, real=0.0, imag=None):
        if isinstance(real, str):
            z = _complex_text(real)
            self.real = z.real
            self.imag = z.imag
        elif isinstance(real, complex):
            if isinstance(imag, complex):
                self.real = real.real - imag.imag
                self.imag = imag.real + real.imag
            else:
                self.real = real.real
                if imag is None: self.imag = real.imag
                else: self.imag = float(imag) + real.imag
        elif isinstance(imag, complex):
            self.real = float(real) - imag.imag
            self.imag = imag.real
        else:
            self.real = float(real)
            if imag is None: self.imag = 0.0
            else: self.imag = float(imag)
    # with anything but a number: the operator of the other operand
    def __add__(self, o):
        if isinstance(o, (complex, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _complex_plus(self, _as_complex(o))
        else: return o.__radd__(self)
    def __sub__(self, o):
        if isinstance(o, (complex, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _complex_minus(self, _as_complex(o))
        else: return o.__rsub__(self)
    def __mul__(self, o):
        if isinstance(o, (complex, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _complex_times(self, _as_complex(o))
        else: return o.__rmul__(self)
    def __truediv__(self, o):
        if isinstance(o, (complex, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _complex_over(self, _as_complex(o))
        else: return o.__rtruediv__(self)
    def __pow__(self, o):
        if isinstance(o, (complex, float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return _complex_power(self, _as_complex(o))
        else: return o.__rpow__(self)
    def __radd__(self, o) -> complex: return _complex_plus(_as_complex(o), self)
    def __rsub__(self, o) -> complex: return _complex_minus(_as_complex(o), self)
    def __rmul__(self, o) -> complex: return _complex_times(_as_complex(o), self)
    def __rtruediv__(self, o) -> complex: return _complex_over(_as_complex(o), self)
    def __rpow__(self, o) -> complex: return _complex_power(_as_complex(o), self)
    def __neg__(self) -> complex: return complex(-self.real, -self.imag)
    def __pos__(self) -> complex: return self
    def __bool__(self) -> bool: return self.real != 0.0 or self.imag != 0.0
    def __abs__(self) -> float:
        r = __builtin_hypot(self.real, self.imag)
        if __builtin_isfinite(r) == 0 and __builtin_isfinite(self.real) != 0 and __builtin_isfinite(self.imag) != 0: raise OverflowError("absolute value too large")
        return r
    def __eq__(self, o):
        if isinstance(o, complex): return self.real == o.real and self.imag == o.imag
        elif isinstance(o, (float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return self.real == o and self.imag == 0.0
        else: return o.__eq__(self)
    def __ne__(self, o):
        if isinstance(o, complex): return self.real != o.real or self.imag != o.imag
        elif isinstance(o, (float, int, bool, f32, u8, i8, u16, i16, u32, i32, u64)): return self.real != o or self.imag != 0.0
        else: return o.__ne__(self)
    def __hash__(self) -> int: return hash((self.real, self.imag)) if self.imag != 0.0 else hash(self.real)
    def __complex__(self) -> complex: return self
    def conjugate(self) -> complex: return complex(self.real, -self.imag)
    def __repr__(self) -> str:
        if self.real == 0.0 and __builtin_copysign(1.0, self.real) > 0.0: return f"{_complex_part(self.imag)}j"
        im = _complex_part(self.imag)
        return f"({_complex_part(self.real)}{'' if im[0] == '-' else '+'}{im}j)"
    def __format__(self, spec: str) -> str: return _complex_format(self, spec)

def _as_complex(x) -> complex:
    if isinstance(x, complex): return x
    else: return complex(float(x), 0.0)
def _complex_part(x: float) -> str: # repr() without ".0"
    s = str(x)
    return s[:-2] if s.endswith(".0") else s
def _complex_plus(a: complex, b: complex) -> complex: return complex(a.real + b.real, a.imag + b.imag)
def _complex_minus(a: complex, b: complex) -> complex: return complex(a.real - b.real, a.imag - b.imag)
def _complex_times(a: complex, b: complex) -> complex: return complex(a.real * b.real - a.imag * b.imag, a.real * b.imag + a.imag * b.real)
def _complex_over(a: complex, b: complex) -> complex:
    # Smith's method: divides by the larger part first, so that nothing overflows on the way
    if __builtin_fabs(b.real) >= __builtin_fabs(b.imag):
        if b.real == 0.0: raise ZeroDivisionError("complex division by zero")
        ratio = b.imag / b.real
        d = b.real + b.imag * ratio
        return complex((a.real + a.imag * ratio) / d, (a.imag - a.real * ratio) / d)
    elif __builtin_fabs(b.imag) >= __builtin_fabs(b.real):
        ratio = b.real / b.imag
        d = b.real * ratio + b.imag
        return complex((a.real * ratio + a.imag) / d, (a.imag * ratio - a.real) / d)
    return complex(1e999 - 1e999, 1e999 - 1e999) # one of the parts is nan
def _complex_power(a: complex, b: complex) -> complex:
    r = complex(1.0, 0.0)
    if b.imag == 0.0 and b.real == __builtin_floor(b.real) and __builtin_fabs(b.real) <= 100.0:
        # a small whole exponent: squares and products
        n = int(__builtin_fabs(b.real))
        p, mask = a, 1
        while n >= mask:
            if n & mask: r = _complex_times(r, p)
            mask <<= 1
            p = _complex_times(p, p)
        if b.real <= 0.0:
            if r.real == 0.0 and r.imag == 0.0: raise ZeroDivisionError("0.0 to a negative or complex power")
            r = _complex_over(complex(1.0, 0.0), r)
    elif b.real == 0.0 and b.imag == 0.0: pass
    elif a.real == 0.0 and a.imag == 0.0:
        if b.imag != 0.0 or b.real < 0.0: raise ZeroDivisionError("0.0 to a negative or complex power")
        r = complex(0.0, 0.0)
    else:
        size, at = __builtin_hypot(a.real, a.imag), __builtin_atan2(a.imag, a.real)
        length, phase = __builtin_pow(size, b.real), at * b.real
        if b.imag != 0.0:
            length *= __builtin_exp(-at * b.imag)
            phase += b.imag * __builtin_log(size)
        if __builtin_fabs(phase) == 1e999: raise ZeroDivisionError("0.0 to a negative or complex power") # what CPython says when cos() has no answer
        r = complex(length * __builtin_cos(phase), length * __builtin_sin(phase))
    if __builtin_fabs(r.real) == 1e999 or __builtin_fabs(r.imag) == 1e999: raise OverflowError("complex exponentiation")
    return r
def _complex_text(text: str) -> complex: # complex("1+2j")
    bad = "complex() arg is a malformed string"
    s = text.strip()
    if s.startswith("("):
        if not s.endswith(")"): raise ValueError(bad)
        s = s[1:-1].strip()
    for i in range(len(s)):
        if s[i] == "_" and not (0 < i < len(s) - 1 and s[i - 1].isdigit() and s[i + 1].isdigit()): raise ValueError(f"could not convert string to complex: {text!r}")
    # the end of the number that starts at i: a sign, digits with a point, inf or nan, an exponent
    def end(i: int) -> int:
        if i < len(s) and s[i] in "+-": i += 1
        for word in ("infinity", "inf", "nan"):
            if s[i:i + len(word)].lower() == word: return i + len(word)
        first = i
        while i < len(s) and (s[i].isdigit() or s[i] in "._"): i += 1
        if i > first and i < len(s) and s[i] in "eE":
            j = i + 2 if i + 1 < len(s) and s[i + 1] in "+-" else i + 1
            if j < len(s) and s[j].isdigit():
                while j < len(s) and (s[j].isdigit() or s[j] == "_"): j += 1
                i = j
        return i
    def number(part: str) -> float: # "+" and "" in front of the j mean 1
        if part in ("", "+"): return 1.0
        if part == "-": return -1.0
        try: return float(part)
        except ValueError: raise ValueError(bad)
    n = end(0)
    if n == len(s) and n > 0 and s not in ("+", "-"): return complex(number(s), 0.0)
    if n == len(s) - 1 and s[n] in "jJ": return complex(0.0, number(s[:n]))
    if n == 0 or n >= len(s) or s[n] not in "+-" or s[:n] in ("+", "-"): raise ValueError(bad)
    m = end(n)
    if m != len(s) - 1 or s[m] not in "jJ": raise ValueError(bad)
    return complex(number(s[:n]), number(s[n:m]))
def _complex_format(z: complex, spec: str) -> str: # f"{z:>12.3f}": [[fill]align][sign][#][width][,][.precision][type]
    if spec == "": return repr(z)
    i, fill, align = 0, " ", ">"
    if len(spec) > 1 and spec[1] in "<>=^": fill, align, i = spec[0], spec[1], 2
    elif spec[0] in "<>=^": align, i = spec[0], 1
    if align == "=": raise ValueError("'=' alignment flag is not allowed in complex format specifier")
    sign, form = "", ""
    if i < len(spec) and spec[i] in "+- ":
        sign = spec[i]
        i += 1
    if i < len(spec) and spec[i] == "#":
        form = "#"
        i += 1
    if i < len(spec) and spec[i] == "0": raise ValueError("Zero padding is not allowed in complex format specifier")
    width = 0
    while i < len(spec) and spec[i].isdigit():
        width = width * 10 + int(spec[i])
        i += 1
    if i < len(spec) and spec[i] in ",_":
        form += spec[i]
        i += 1
    exact = i < len(spec) and spec[i] == "."
    while i < len(spec) and (spec[i] == "." or spec[i].isdigit()):
        form += spec[i]
        i += 1
    kind = spec[i:]
    if kind not in ("", "e", "E", "f", "F", "g", "G", "n"): raise ValueError(f"Unknown format code '{kind}' for object of type 'complex'")
    def part(x: float, sign: str) -> str:
        if kind == "" and not exact: return (sign if sign not in ("", "-") and _complex_part(x)[0] != "-" else "") + _complex_part(x)
        return f"{x:{sign + form + (kind or 'g')}}"
    im = part(z.imag, "+") + "j"
    if kind != "": s = part(z.real, sign) + im
    elif z.real == 0.0 and __builtin_copysign(1.0, z.real) > 0.0: s = part(z.imag, sign) + "j"
    else: s = f"({part(z.real, sign)}{im})"
    gap = max(width - len(s), 0)
    left = gap if align == ">" else gap // 2 if align == "^" else 0
    return fill * left + s + fill * (gap - left)

# xs.index(x) for lists of objects, or of what has objects in it
def _list_index(xs, x, start: int = 0, end: int = 9223372036854775807) -> int:
    n = len(xs)
    k = max(start + n, 0) if start < 0 else start
    while k < min(n, end + n if end < 0 else end):
        if xs[k] == x: return k
        k += 1
        n = len(xs)
    raise ValueError(f"{x!r} is not in list")

def _set_difference_update(s, other):
    if isinstance(other, set) and len(other) == len(s) and other == s: s.clear() # (also s.difference_update(s))
    else:
        for x in other: s.discard(x)
def _set_intersection_update(s, other):
    keep = s.intersection(other)
    for x in [x for x in s if x not in keep]: s.discard(x)
def _set_symmetric_difference_update(s, other):
    new = s.symmetric_difference(other)
    s.clear()
    s.update(new)

# type(x) in a .py file
struct _TypeOf:
    _full: str
    def __str__(self) -> str: return f"<class '{self._full}'>"
    def __repr__(self) -> str: return f"<class '{self._full}'>"
    @property
    def __name__(self) -> str: return self._full.rpartition(".")[2]
    def __eq__(self, o) -> bool:
        if isinstance(o, _TypeOf): return self._full == o._full
        elif isinstance(o, str): return self._full.rpartition(".")[2] == o
        else: return False
    def __hash__(self) -> int: return hash(self._full)
