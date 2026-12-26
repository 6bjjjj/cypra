# pos and endpos in every order, also behind the end of the text
import re
texts = ["", "ab", "a1b22", "h\u00e9 \u20ac x", "\n", "aaa\n"]
patterns = ["", "x*", "\\b", "$", "^", "a|", "\\w+", "(a)?", "(?=a)", "(?m)^", "."]
def span(m) -> str: return str(m.span()) if m else "None"
for s in texts:
    for p in patterns:
        c = re.compile(p)
        out = []
        for a in range(-1, len(s) + 3):
            for b in range(-1, len(s) + 3):
                # endpos in front of pos: match() of CPython finds an empty match there, against its own documentation
                right = min(max(a, 0), len(s)) <= min(max(b, 0), len(s))
                ms = [m.span() for m in c.finditer(s, a, b)]
                out.append(f"{a}:{b} {span(c.search(s, a, b))} {span(c.match(s, a, b)) if right else '-'} {span(c.fullmatch(s, a, b))} {len(ms)} {sum([x + y for x, y in ms])} {len(c.findall(s, a, b))}")
        print(p, "; ".join(out))
