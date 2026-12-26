# Text constants, capwords(), simple $-templates and Formatter. The everyday string operations are methods of str.
#
#     import string
#     print("x" in string.ascii_letters, string.capwords("hello big world"))
#     print(string.Template("Dear $name, you owe ${sum} coins").substitute(name="Ali", sum=5))
#
# The values of a template come from keywords, from a dict, or from both. A subclass cannot change the pattern of Template or
# the methods of Formatter.

ascii_lowercase = "abcdefghijklmnopqrstuvwxyz"
ascii_uppercase = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
ascii_letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
digits = "0123456789"
hexdigits = "0123456789abcdefABCDEF"
octdigits = "01234567"
punctuation = "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
whitespace = " \t\n\r\x0b\x0c"
printable = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~ \t\n\r\x0b\x0c"

# Capitalises every word. Without `sep`, runs of white space become one space.
def capwords(s: str, sep: str? = None) -> str:
    return (sep ?? " ").join(w.capitalize() for w in s.split(sep))

def _add(d: dict[str, str], pairs):
    if isinstance(pairs, ((),)): pass
    else:
        d[pairs[0][0]] = str(pairs[0][1])
        _add(d, pairs[1:])

# "...".format() as an object
class Formatter:
    def format(self, format_string: str, *args, **kwargs) -> str: return format_string.format(*args, **kwargs)

# A text with places to fill in: $name or ${name}; $$ stands for one dollar sign.
class Template:
    template: str

    # Replaces every place by its value: KeyError when one is missing, ValueError for a stray "$"
    def substitute(self, mapping=None, **kws) -> str:
        texts: dict[str, str] = {}
        if mapping is not None:
            for k, v in mapping.items(): texts[k] = str(v)
        _add(texts, __pairs(kws))
        out = ""
        for text, name, _ in self._parts(True):
            out += text
            if name:
                if name not in texts: raise KeyError(name)
                out += texts[name]
        return out
    # The same, but what cannot be replaced is left as it is
    def safe_substitute(self, mapping=None, **kws) -> str:
        texts: dict[str, str] = {}
        if mapping is not None:
            for k, v in mapping.items(): texts[k] = str(v)
        _add(texts, __pairs(kws))
        out = ""
        for text, name, raw in self._parts(False):
            out += text
            if name: out += texts.get(name, raw)
        return out
    # The names in the order they come up
    def get_identifiers(self) -> list[str]:
        out: list[str] = []
        for _, name, _ in self._parts(False):
            if name and name not in out: out.append(name)
        return out
    def is_valid(self) -> bool:
        try:
            for _ in self._parts(True): pass
        except ValueError: return False
        return True

    # (text, name after it or "", the place as written)
    def _parts(self, strict: bool) -> Iterator[(str, str, str)]:
        s = self.template
        n = len(s)
        at = 0
        while True:
            i = s.find("$", at)
            if i < 0: break
            text = s[at:i]
            brace = i + 1 < n and s[i + 1] == "{"
            a = i + 2 if brace else i + 1
            b = a
            while b < n and (s[b] in ascii_letters or s[b] == "_" or b > a and s[b] in digits): b += 1
            if i + 1 < n and s[i + 1] == "$":
                yield (text + "$", "", "")
                at = i + 2
            elif b > a and (not brace or b < n and s[b] == "}"):
                at = b + 1 if brace else b
                yield (text, s[a:b], s[i:at])
            else:
                if strict:
                    line = s[:i].count("\n") + 1
                    raise ValueError(f"Invalid placeholder in string: line {line}, col {i - s[:i].rfind("\n")}")
                yield (text + "$", "", "")
                at = i + 1
        yield (s[at:], "", "")
