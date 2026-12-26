# gcc 13 ended with "SSA corruption" in f3: a variable that lives across a setjmp (found by tests/tools/random_pieces.py, program 152)
W = ['ébdbaeaa', 'aacdebdbbéacéeea', 'cecdccbeédaaaaa', 'abddacdbeabbcéédéaéaccéeceébcé', 'eaccbédedcccaedabdébdbedébabdb', 'e', 'abecedae']
KEEP: list[list[str]] = []
def first(xs: list[str]) -> int: return len(xs)
def apply(f, xs: list[str]) -> int: return f(xs)
class Box:
    def __init__(self): self.out: list[str] = []
    def fill(self, out: list[str], n: int):
        out.append(W[n % len(W)])
        out.append("".join([str(q) for q in range(n % 5)]))
class More(Box):
    def fill(self, out: list[str], n: int): out.append('more')
def fill0(out: list[str], n: int):
    out.append(",".join([str(q) for q in range(n % 5)]))
    out.append('c, aa<, a,日,日é')
def fill1(out: list[str], n: int):
    if n % 4 == 0:
        try: out.append(W[n % len(W)][:2].upper() + f"{n}{10 // (n % 3)}")
        except ZeroDivisionError: out.append('Z')
        out.append(W[n % len(W)][:9].upper())
    if n > 0: fill1(out, n - 1)
    out.append(f"{n}:{n * 0.5} é")
def fill2(out: list[str], n: int):
    fill1(out, n)
    if n > 0: fill2(out, n - 1)
    out.append(chr(97 + n % 26))
def make0(n: int) -> list[str]:
    made = []
    for k05 in range(n % 6):
        fill0(made, n)
    for k02 in range(5):
        made.append(",".join([str(q) for q in range(k02 % 5)]))
        made.append(W[k02 % len(W)])
        if n % 3 == 0:
            made.append(chr(97 + n % 26))
        else: made.append(chr(97 + k02 % 26))
    return made
def f0(n: int) -> str:
    out = make0(n)
    try: out.append('<éb日 éébc é,日c' + f"{n}{10 // (n % 3)}")
    except ZeroDivisionError: out.append('Z')
    out.append(W[n % len(W)])
    def put(s: str): out.append(s)
    put(W[n % len(W)] + str(n))
    return ' and so on, and so on '.join(out)
def f1(n: int) -> str:
    out = []
    fill0(out, n)
    out.append('')
    return ' and so on, and so on '.join(out)
def f2(n: int) -> str:
    out = []
    same = out
    same.append("".join([str(q) for q in range(n % 5)]))
    for k18 in range(3):
        fill1(same, k18)
        if n % 4 == 0:
            same.append(',cc,<')
            if k18 % 2 == 0:
                if k18 % 4 == 0:
                    if n % 2 == 0:
                        fill2(same, k18)
                        same.append("--".join([str(q) for q in range(k18 % 5)]))
                if n % 3 == 0:
                    fill1(same, n)
            same.append(chr(97 + k18 % 26))
        else: same.append(f"{n}:{n * 0.5} long enough to need memory of its own")
        same.append('日c日, ')
    same.append(W[n % len(W)] + str(n))
    out.append('')
    fill0(out, n)
    return ' and so on, and so on '.join(out)
def f3(n: int) -> str:
    out = make0(n)
    for k04 in range(3):
        out.append('')
        for k10 in range(n % 6):
            out.append('')
            if k04 % 2 == 0:
                if n % 4 == 0:
                    out.append(W[k10 % len(W)][:3].upper())
                    if k10 % 2 == 0:
                        if k10 % 3 == 0:
                            if k10 % 3 == 0:
                                out.append(W[k10 % len(W)][:6].upper())
                                out.append('-' * (n % 19))
                            else: out.append(f"{k04}:{k04 * 0.5} ")
                            if k04 % 4 == 0:
                                fill2(out, k04)
                        else: out.append(str(k10))
                        if k10 % 2 == 0:
                            if n % 2 == 0:
                                fill1(out, k04)
                                if k04 % 3 == 0:
                                    if k04 % 4 == 0:
                                        if k10 % 2 == 0:
                                            out.append('  aé,')
                                        out.append('< 日éc bb bébé日 ')
                                    out.append(', ')
                                    out.append(str(k10))
                                if n % 2 == 0:
                                    if k04 % 3 == 0:
                                        fill2(out, n)
                                        if k04 % 3 == 0:
                                            if n % 3 == 0:
                                                out.append('é,éc日ccc,c é cc<日')
                                                if k10 % 4 == 0:
                                                    out.append(W[n % len(W)][:5].upper())
                                                    fill1(out, k04)
                                                    if k10 % 4 == 0:
                                                        out.append(W[k10 % len(W)][:3].upper())
                                                        out.append(W[k04 % len(W)])
                                                        fill0(out, k10)
                                            else: out.append(W[k10 % len(W)][:6].upper())
                                            if k10 % 2 == 0:
                                                out.append(",".join([str(q) for q in range(k10 % 5)]))
                                                try: out.append(f"{k10}:{k10 * 0.5} long enough to need memory of its own" + f"{n}{10 // (k04 % 3)}")
                                                except ZeroDivisionError: out.append('Z')
                                                fill1(out, k04)
                                            fill1(out, n)
                                        else: out.append(',éaacbaé,é,a,,é')
                                    else: out.append('')
                                    fill1(out, k10)
                                    if k10 % 2 == 0:
                                        out.append('')
                                        out.append('')
                                    else: out.append('')
                                else: out.append("--".join([str(q) for q in range(k04 % 5)]))
                            else: out.append('-' * (k10 % 19))
                            out.append(f"{k04}:{k04 * 0.5} ")
                        fill0(out, k04)
                    else: out.append(W[n % len(W)])
                fill1(out, n)
                out.append(str(n))
        out.append('é 日,,,日日日 日bbaé')
    if n % 4 == 0:
        out.append('ba<a<é b<éa日c<')
        out.append('-' * (n % 19))
    if n % 3 == 0:
        if n % 3 == 0:
            out.append(str(n))
            out.append('é' * (n % 19))
            fill0(out, n)
    else: out.append(chr(97 + n % 26))
    box = Box() if n % 2 else More()
    box.fill(out, n)
    return ' and so on, and so on '.join(out)
def f4(n: int) -> str:
    out = make0(n)
    try: out.append(W[n % len(W)] + f"{n}{10 // (n % 3)}")
    except ZeroDivisionError: out.append('Z')
    out.append('<日bcc<aaa日b<<é')
    out.append(W[n % len(W)])
    return ' and so on, and so on '.join(out)
def f5(n: int) -> str:
    out = []
    fill0(out, n)
    out.append("".join([str(q) for q in range(n % 5)]))
    for k08 in range(n % 6):
        try: out.append(str(k08) + f"{k08}{10 // (n % 3)}")
        except ZeroDivisionError: out.append('Z')
        fill2(out, n)
        out.append(' é<,é')
    def put(s: str): out.append(s)
    put(",".join([str(q) for q in range(n % 5)]))
    middle = ' and so on, and so on '.join(out)
    if n % 4 == 0:
        if n % 2 == 0:
            out.append('')
            fill2(out, n)
    else: out.append(',aééc')
    for k19 in range(5):
        fill0(out, n)
        out.append(str(k19))
    return middle + '|' + ' and so on, and so on '.join(out)
def f6(n: int) -> str:
    out = []
    for k03 in range(3):
        out.append(chr(97 + k03 % 26))
        out.append(str(n))
        fill2(out, n)
    fill0(out, n)
    fill1(out, n)
    KEEP.append(out)
    return ' and so on, and so on '.join(out)
page = []
def add(s: str): page.append(s)
for n in (0, 1, 2, 5, 8):
    try: s = f0(n); print(len(s), s[:50], s[-30:]); add(s[:20])
    except (ZeroDivisionError, IndexError) as e: print('raised', e)
for n in (0, 1, 2, 5, 6):
    try: s = f1(n); print(len(s), s[:50], s[-30:]); add(s[:20])
    except (ZeroDivisionError, IndexError) as e: print('raised', e)
for n in (0, 1, 2, 5, 7):
    try: s = f2(n); print(len(s), s[:50], s[-30:]); add(s[:20])
    except (ZeroDivisionError, IndexError) as e: print('raised', e)
for n in (0, 1, 2, 5, 12):
    try: s = f3(n); print(len(s), s[:50], s[-30:]); add(s[:20])
    except (ZeroDivisionError, IndexError) as e: print('raised', e)
for n in (0, 1, 2, 5, 7):
    try: s = f4(n); print(len(s), s[:50], s[-30:]); add(s[:20])
    except (ZeroDivisionError, IndexError) as e: print('raised', e)
for n in (0, 1, 2, 5, 12):
    try: s = f5(n); print(len(s), s[:50], s[-30:]); add(s[:20])
    except (ZeroDivisionError, IndexError) as e: print('raised', e)
for n in (0, 1, 2, 5, 10):
    try: s = f6(n); print(len(s), s[:50], s[-30:]); add(s[:20])
    except (ZeroDivisionError, IndexError) as e: print('raised', e)
text = ' and so on, and so on '.join(page)
print(len(text), text[-40:])
print(len(KEEP), [len(x) for x in KEEP[:9]])
