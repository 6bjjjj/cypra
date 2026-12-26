# "..." % value with a format that is known at run time only: which values are mappings, names from every kind of dict, tuples whose length is known at run time, numbers
# that may be None or come out of JSON, digits of whole numbers
import collections, json
def bad(f):
    try: return repr(f())
    except Exception as e: return f"{type(e).__name__}: {e}"
def give(**kw): return "%(a)s" % kw, form % kw
plain, form, name, digits = "abc", "%(a)s", "%s", "%.3d|%5.3d|%-6.2d|%05.3d|%+.2d|%.4x|%#.3x"
xs = [3]
two = [1, "b"]
print(bad(lambda: plain % tuple(xs)), bad(lambda: plain % collections.deque([1, 2])), bad(lambda: plain % xs), bad(lambda: plain % collections.Counter("ab")))
print(bad(lambda: name % tuple(xs)), bad(lambda: "%d and %d" % tuple([1, 2])), bad(lambda: "%s" % tuple(two[:1])), bad(lambda: name % tuple([1, 2])))
print(bad(lambda: form % {"a": 1, "b": "x"}), bad(lambda: form % json.loads('{"a": 2.5, "c": [1]}')), bad(lambda: form % collections.Counter("abca")), bad(lambda: form % collections.defaultdict(int, {"a": 4})))
print(bad(lambda: form % collections.OrderedDict([("a", 7)])), give(a=1, b="x"), give(a=1))
print(bad(lambda: form % {"b": 1, "c": "x"}), bad(lambda: form % {1: 2}), bad(lambda: name % {1: 2}), bad(lambda: name % {"a": 1, "b": "x"}), bad(lambda: form % json.loads("[1]")))
sizes = {"a": 5}
data = json.loads('{"n": 7, "x": 2.5, "b": true, "s": "text", "z": null}')
whole, real = "%d", "%6.2f"
print(whole % (sizes.get("a"),), whole % sizes.get("a"), whole % data["n"], real % data["x"], real % data["n"], whole % data["b"], name % data["b"], name % data["z"], name % sizes.get("q"))
print(bad(lambda: whole % data["s"]), bad(lambda: whole % sizes.get("q")), bad(lambda: whole % data["z"]))
print("{}|{:>4}|{:.1f}".replace("|", " ").format(data["b"], data["n"], data["x"]), "{:d} {}".replace(" ", "/").format(sizes["a"], sizes.get("q")))
print(digits % (5, -5, 7, 5, 3, 255, 10))
