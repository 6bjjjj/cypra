# null of a document, and a value that is missing, are None in every comparison, and not only behind `is`
import json

cfg = json.loads('{"port": null, "host": "a", "n": 3}')
def ask(v):
    print(v is None, v == None, None == v, None is v, None is not v, None != v, v != None, end=" | ")
    print(v in (None, ""), v in [None], None in [v], None in (v, 1), [v].count(None), v not in (None, "a"), None not in [v])
for name in ["port", "host", "gone", "n"]:
    ask(cfg.get(name))
ask(cfg["port"])
ask(cfg["n"])
v = cfg.get("port")
w = cfg.get("gone")
print(v == w, w == v, v != w, v == cfg["port"], w == cfg["port"], v == cfg.get("host"), cfg.get("n") == cfg["n"], cfg.get("n") == 3, w == 3, w != 3)
print([cfg.get(k) for k in ["port", "gone"]].count(None), [cfg.get("gone"), cfg["n"]].index(3), None in [cfg.get("n"), cfg.get("host")])

# each side is asked for once, from left to right
asked = []
def get(name):
    asked.append(name)
    return cfg.get(name)
print(get("port") == get("gone"), None == get("n"), get("host") in (None, get("host")), asked)

# the text of a value that may be missing
import datetime
from decimal import Decimal
days: dict[str, datetime.date] = {"a": datetime.date(2026, 1, 2)}
prices: dict[str, Decimal] = {"a": Decimal("1.50")}
for name in ["a", "b"]: print(f"{days.get(name)} {prices.get(name)} {cfg.get(name)}", "{}".format(days.get(name)), "%s" % prices.get(name))
print(f"host: {cfg.get('host')}, port: {cfg.get('port')}, gone: {cfg.get('gone')}, n: {cfg.get('n')}, {cfg['n']}, {cfg['port']}")

# also inside of lists, tuples and dicts
v, gone = cfg.get("port"), cfg.get("gone")
print([v, cfg["n"]] == [None, 3], (v, 1) == (None, 1), {"a": v} == {"a": None}, [v] == [gone], [v, cfg["n"]].index(None), [cfg["n"], v].index(None), [v] != [None])
print(v is gone, gone is v, v is not gone, gone is cfg["port"], v is cfg.get("port"))
