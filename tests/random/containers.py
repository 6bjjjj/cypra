"""Lists, dictionaries, sets, tuples, deque, heapq, bisect, Counter, defaultdict, OrderedDict: nested, changed while they are looped over, sorted with keys and equal keys."""
from engine import Gen, number
HEAD = """from collections import deque, Counter, defaultdict, OrderedDict
import heapq, bisect
def table(d) -> str: return " ".join([f"{k}:{v}" for k, v in d.items()])
"""
def small(g): return str(g.r.choice([0, 1, 2, 3, 4, 5, 7, 8, 9, 16, 17, -1, -2, -3, -7, 50]))
def cut(g):
    f = lambda: "" if g.chance(.35) else small(g)
    return f"[{f()}:{f()}]" if g.chance(.7) else f"[{f()}:{f()}:{g.r.choice([1, 2, 3, -1, -2])}]"
RULES = {
    "small0": [small], "cut": [cut], "cut0": [cut], "text0": ['"a"', '"b"', '"key"', '"é"', '""', '"a longer key than the others"', "str(n)", 'f"k{n % 7}"', 's'],
    "int0": [small, number(0, 60)], "bool0": ["True", "False"], "ints0": ["[1, 2, 3]", "[5, 1, 5, 3]", "[0]"], "strs0": ['["b", "a", "b"]', '["one", "two"]'], "pairs0": ['[(2, "b"), (1, "z"), (2, "a")]'], "rows0": ["[[1, 2], [3]]", "[[0]]"], "dint0": ['{"a": 1, "b": 2}', '{"key": 5}'], "dlist0": ["{1: [1], 2: []}"], "set0": ["{1, 2, 3}", "{5, 3}"], "sset0": ['{"a", "b"}'], "deq0": ["deque([1, 2, 3])"],
    "int": ["(<int> + <int>)", "(<int> * <small0>)", "(<int> - <int>)", "(<int> % 17)", "(<int> // 3)", "len(<ints>)", "sum(<ints>)", "<ints>.count(<int>)", "<ints>[<int> % 4]", "<ints>[<small0>]", "<ints>.index(<int>)", "max(<ints>)", "min(<ints>)", "len(<dint>)", "<dint>[<text0>]", "<dint>.get(<text0>, <int>)", "len(<dlist>)", "len(<set>)", "len(<rows>)", "<rows>[<small0>][<small0>]", "sum([len(q) for q in <rows>])",
            "bisect.bisect_left(sorted(<ints>), <int>)", "bisect.bisect_right(sorted(<ints>), <int>)", "max(<dint>.values())", "min(<pairs>)[0]", "<pairs>[<small0>][0]", "sum(<set>)", "len(<deq>)", "<deq>[<small0>]", "(<int> if <bool> else <int>)", "Counter(<ints>)[<int>]", "abs(<int>)", "max(<ints>, default=-1)", "sum([a * b for a, b in zip(<ints>, <ints>)])", "ord(max(<strs>)[:1] or \"-\")"],
    "bool": ["<int> in <ints>", "<int> not in <set>", "<text0> in <dint>", "<ints> == <ints>", "<ints> < <ints>", "<rows> <= <rows>", "<pairs> > <pairs>", "<set> == <set>", "<set> <= <set>", "<set>.isdisjoint(<set>)", "<set>.issubset(<set>)", "<dint> == <dint>", "<int> < <int>", "any([x > 3 for x in <ints>])", "all([x > 0 for x in <ints>])", "bool(<ints>)", "not <dint>", "(<int>, <text0>) in <pairs>", "(<int>, <text0>) < (<int>, <text0>)", "<deq> == <deq>", "<int> in <dlist>", "<rows> == <rows>"],
    "ints": ["<ints><cut>", "(<ints> + <ints>)", "sorted(<ints>)", "sorted(<ints>, reverse=True)", "sorted(<ints>, key=lambda q: (q % 3, -q))", "[x * 2 for x in <ints>]", "[x for x in <ints> if x % 2 == 0]", "list(reversed(<ints>))", "(<ints> * 2)", "[<int>, <int>]", "([<int>] * 3)", "list(range(<small0>))", "list(<set>)[:0]", "sorted(<set>)", "list(<dint>.values())", "[a for a, b in <pairs>]", "[*(<ints>), <int>, *(<ints>)]", "[x for q in <rows> for x in q]", "list(<deq>)", "heapq.nsmallest(3, <ints>)", "heapq.nlargest(2, <ints>)", "list(<dlist>.keys())", "<dlist>.get(<int>, [7])",
             "[x for x, k in Counter(<ints>).most_common(3)]", "list(dict.fromkeys(<ints>))", "list(map(lambda q: q + 1, <ints>))", "list(filter(lambda q: q > 1, <ints>))", "sorted(<ints>, key=lambda q: -q)", "[i for i, x in enumerate(<ints>) if x > 1]", "sorted(<ints>, key=abs)"],
    "strs": ["sorted(<strs>)", "sorted(<strs>, key=len)", "[<text0>, <text0>]", "<strs><cut>", "list(<dint>.keys())", "[b for a, b in <pairs>]", "sorted(<sset>)", "[str(x) for x in <ints>]", "(<strs> + <strs>)", "sorted(<strs>, key=lambda q: (len(q), q), reverse=True)", "[k for k, x in <dint>.items() if x > 1]", "sorted(<dint>, key=<dint>.get)" if False else "sorted(<strs>, reverse=True)", "list(set(<strs>))[:0]", "[k for k, x in sorted(<dint>.items(), key=lambda q: (-q[1], q[0]))]"],
    "pairs": ["sorted(<pairs>)", "sorted(<pairs>, key=lambda q: q[0])", "sorted(<pairs>, key=lambda q: q[1], reverse=True)", "[(<int>, <text0>)]", "<pairs><cut>", "(<pairs> + <pairs>)", "list(zip(<ints>, <strs>))", "[(x, k) for k, x in <dint>.items()]", "[(i, q) for i, q in enumerate(<strs>)]", "[(b, a) for a, b in zip(<strs>, <ints>)]", "[(x, k) for k, x in Counter(<strs>).most_common()]", "[(len(k), k) for k in <strs>]"],
    "rows": ["[<ints>, <ints>]", "sorted(<rows>)", "<rows><cut>", "[q[::-1] for q in <rows>]", "[[x for x in q if x != <int>] for q in <rows>]", "[list(q) for q in zip(<ints>, <ints>)]", "(<rows> + <rows>)", "sorted(<rows>, key=len)", "([<ints>] * 2)", "list(<dlist>.values())", "[[0] * 2 for i in range(3)]"],
    "dint": ["{<text0>: <int>, <text0>: <int>}", "{k: x + 1 for k, x in <dint>.items()}", "{k: i for i, k in enumerate(<strs>)}", "dict(<dint>)", "<dint>.copy()", "{**<dint>, <text0>: <int>}", "(<dint> | <dint>)", "dict(zip(<strs>, <ints>))", "dict(Counter(<strs>))", "{k: x for k, x in sorted(<dint>.items())}", "{b: a for a, b in <pairs>}"],
    "dlist": ["{<int>: <ints>}", "{x: [x, x + 1] for x in <ints>}", "{k: q[:2] for k, q in <dlist>.items()}", "{len(k): <ints> for k in <strs>}", "{**<dlist>, <int>: [<int>]}"],
    "set": ["set(<ints>)", "{<int>, <int>}", "(<set> | <set>)", "(<set> & <set>)", "(<set> - <set>)", "(<set> ^ <set>)", "{x % 5 for x in <ints>}", "<set>.union(<ints>)", "<set>.intersection(<set>)", "<set>.difference(<set>)", "set(<dlist>)", "<set>.symmetric_difference(<set>)"],
    "sset": ["set(<strs>)", "{k for k in <dint>}", "(<sset> | <sset>)", "(<sset> - <sset>)", "{q[:1] for q in <strs>}"],
    "deq": ["deque(<ints>)", "deque(<ints>, maxlen=3)", "deque([x + 1 for x in <deq>])"],
}
SHOW = {"xs": "xs", "ys": "ys", "ws": "ws", "ps": "ps", "rs": "rs", "d": "d", "g": "table(g)", "q": "sorted(q)", "z": "sorted(z)", "dq": "list(dq)", "n": "n", "h": "h", "dd": "sorted(dd.items())", "ct": "sorted(ct.items())", "od": "list(od.items())"}
CHANGES = ["xs.append(<int>)", "xs.extend(<ints>)", "xs.insert(<small0>, <int>)", "n = xs.pop()", "n = xs.pop(<small0>)", "xs.remove(<int>)", "xs.sort()", "xs.sort(reverse=True)", "xs.sort(key=lambda q: q % 4)", "xs.reverse()", "xs.clear()", "xs[<small0>] = <int>", "xs<cut2> = <ints>", "del xs[<small0>]", "del xs<cut>", "xs[<small0>] += <int>", "xs += <ints>", "xs *= 2", "ys = xs", "ys = xs[:]", "ys = xs.copy()", "xs = ys + xs",
    "ws.append(<text0>)", "ws.sort(key=len)", "ws.insert(0, <text0>)", "ws += <strs>", "ps.append((<int>, <text0>))", "ps.sort()", "ps.sort(key=lambda q: q[1])", "ps.sort(key=lambda q: q[0], reverse=True)", "ps = ps[::-1]",
    "rs.append(<ints>)", "rs[<small0>].append(<int>)", "rs[<small0>] = <ints>", "rs[0], rs[-1] = rs[-1], rs[0]", "rs.append(xs)", "rs[<small0>][<small0>] = <int>", "rs.sort(key=len)",
    "d[<text0>] = <int>", "d[<text0>] += 1", "d[<text0>] = d.get(<text0>, 0) + 1", "del d[<text0>]", "n = d.pop(<text0>, <int>)", "n = d.pop(<text0>)", "d.update(<dint>)", "n = d.setdefault(<text0>, <int>)", "d.clear()", "d |= <dint>", "d = dict(sorted(d.items()))", "k0, n = d.popitem()",
    "g[<int>] = <ints>", "g.setdefault(<int>, []).append(<int>)", "g[<int>].append(<int>)", "g[<int>] = xs", "g.pop(<int>, None)",
    "q.add(<int>)", "q.discard(<int>)", "q.remove(<int>)", "q |= <set>", "q &= <set>", "q -= <set>", "q.update(<ints>)", "z.add(<text0>)", "q ^= <set>",
    "dq.append(<int>)", "dq.appendleft(<int>)", "n = dq.pop()", "n = dq.popleft()", "dq.rotate(<small0>)", "dq.extend(<ints>)", "dq.extendleft(<ints>)", "dq[<small0>] = <int>", "dq.reverse()", "dq.remove(<int>)",
    "heapq.heapify(h)", "heapq.heappush(h, <int>)", "n = heapq.heappop(h)", "n = heapq.heappushpop(h, <int>)", "n = heapq.heapreplace(h, <int>)", "bisect.insort(xs, <int>)",
    "dd[<text0>].append(<int>)", "dd[<text0>] = <ints>", "n = len(dd[<text0>])", "ct[<text0>] += <int>", "ct.update(<strs>)", "n = ct[<text0>]", "ct.subtract(<strs>)", "od[<text0>] = <int>", "od.move_to_end(<text0>)", "k0, n = od.popitem(last=False)", "od.move_to_end(<text0>, last=False)"]
RULES["cut20"] = [lambda g: f"[{g.r.choice(['', '0', '1', '2', '-1'])}:{g.r.choice(['', '1', '2', '3', '-1'])}]"]; RULES["cut2"] = RULES["cut20"]
def program(seed):
    g = Gen(seed, RULES); g.w(HEAD)
    for c in range(7):
        g.safe = c % 2 == 1; g.w(f"def case{c}(n: int, s: str):"); g.ind = 1
        g.v = {"int": ["n"], "ints": ["xs", "ys"], "strs": ["ws"], "pairs": ["ps"], "rows": ["rs"], "dint": ["d"], "dlist": ["g"], "set": ["q"], "sset": ["z"], "deq": ["dq"]}
        g.w('k0, ys, ws, ps, rs, h = "", [3, 1, 2], ["b", "a"], [(1, "x")], [[1], [2, 3]], [4, 9, 6]'); g.w('xs = [n, 2, n + 1]'); g.w('d, g, q, z, dq = {"a": n}, {1: [n]}, {n, 1}, {s}, deque([n, 5])'); g.w("dd: defaultdict[str, list[int]] = defaultdict(list)"); g.w('ct, od = Counter(["a", "b", "a"]), OrderedDict([("a", 1), ("key", 2)])')
        def change(d):
            t = g.r.choice(CHANGES); s = engine_fill(g, t); g.do(s); v = s.replace("heapq.", "").replace("bisect.insort(", "").replace("heapify(", "").replace("heappush(", "")
            names = [x for x in SHOW if (" " + s.replace("(", " ").replace("[", " ").replace(".", " ").replace(",", " ") + " ").find(f" {x} ") >= 0]
            g.note(*[SHOW[x] for x in (names or ["n"])[:4]])
        def block(d, k=None):
            for _ in range(k or g.r.randrange(2, 7)): stmt(d)
        start = len(g.out)
        def stmt(d):
            if len(g.out) - start > 70: d = 9
            k = g.r.randrange(24)
            if k <= 9: change(d)
            elif k == 10: g.do(f"xs = ({g.e('ints')})[:20]"); g.note("xs")
            elif k == 11: g.do(f"n = ({g.e('int')}) % 1009"); g.note("n")
            elif k == 12: g.do(f"d = {g.e('dint')}"); g.note("d")
            elif k == 13: g.do(f"rs = [q[:6] for q in ({g.e('rows')})[:6]]"); g.note("rs")
            elif k == 14: g.do(f"q = {g.e('set')}"); g.note("sorted(q)")
            elif k == 15 and d < 3: g.w(f"if {g.e('bool')}:"); g.ind += 1; block(d + 1); g.ind -= 1
            elif k == 16 and d < 3: # changed while it is looped over
                v, body = g.r.choice([("xs", ["xs.append(it + 1)", "xs.remove(it)", "xs.pop()", "xs.insert(0, it)", "del xs[0]", "xs[0] = it", "xs = [it]"]), ("dq", ["dq.append(it)", "dq.popleft()"]), ("d", ["d[str(it)] = 1", "del d[it]", "d[it] = 5"]), ("q", ["q.add(77)", "q.discard(n)", "q.add(n)"]), ("rs", ["rs.append([1])", "rs[0].append(9)", "rs.pop()"])])
                i = g.new("i"); g.w(f"{i} = 0"); g.w("try:"); g.w(f"    for it in {v}:"); g.w(f"        {i} += 1"); g.w(f"        if {i} > {g.r.choice([1, 2, 3])}: {g.r.choice(['break', 'continue', 'pass'])}"); g.w(f"        if {i} < {g.r.choice([3, 5, 9])}: {g.r.choice(body)}"); g.ind += 2; g.note(i) if v == "q" else g.note(i, "it"); g.ind -= 2
                g.w("except (RuntimeError, IndexError, ValueError, KeyError) as e:"); g.ind += 1; g.note("type(e).__name__", i); g.ind -= 1; g.note(SHOW[v])
            elif k == 17 and d < 3: g.w("try:"); g.ind += 1; block(d + 1); g.ind -= 1; g.w("except (ValueError, IndexError, KeyError) as e:"); g.ind += 1; g.note("type(e).__name__"); g.ind -= 1
            elif k == 18 and d < 3:
                i, t = g.new("i"), g.r.choice(["ints", "range"]); g.w(f"for {i} in {g.e('ints', 2)}{'[:5]' if t == 'ints' else '[:3]'}:"); g.ind += 1; g.v["int"].append(i); block(d + 1); g.v["int"].remove(i); g.ind -= 1; g.w("xs, h, rs, ws = xs[:20], h[:20], [q[:9] for q in rs[:9]], ws[:20]")
            elif k == 19 and d < 3:
                i, j = g.new("k"), g.new("x"); g.w(f"for {i}, {j} in list(({g.e('dint', 2)}).items())[:4]:"); g.ind += 1; g.v["int"].append(j); block(d + 1, 2); g.v["int"].remove(j); g.ind -= 1; g.w("xs, h, rs, ws = xs[:20], h[:20], [q[:9] for q in rs[:9]], ws[:20]")
            else: t = g.r.choice(["int", "ints", "strs", "pairs", "rows", "dint", "dlist", "bool", "set", "sset"]); x = g.e(t); x = f"sorted({x})" if t in ("set", "sset") else x; g.do(f'print("#{c}.{len(g.out)}", {x})') if g.safe else g.note(x)
        block(1, g.r.randrange(4, 9)); g.note("xs, ys, ws, ps, rs, d, table(g), sorted(q), sorted(z), list(dq), h, sorted(dd.items()), sorted(ct.items()), list(od.items())"); g.ind = 0
        for args in (f"{g.r.randrange(20)}, 'a'", f"{g.r.randrange(-3, 4)}, 'key'"):
            g.w(f"try: case{c}({args})"); g.w(f'except Exception as e: print("#end{c}", type(e).__name__)')
    return g.text()
def engine_fill(g, t):
    from engine import PLACE
    return PLACE.sub(lambda m: g.e(m[1], 1), t)
