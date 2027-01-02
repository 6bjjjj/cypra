# null in a document is None, however it is asked for; keys and entries of dicts are compared without their order
import json

cfg = json.loads('{"port": null, "host": "a", "deep": {"x": null, "y": [null, 1]}, "zero": 0, "no": false, "empty": ""}')
for name in ["port", "host", "gone", "zero", "no", "empty"]:
    v = cfg.get(name)
    print(name, v is None, v is not None, cfg.get(name) is None, cfg.get(name) is not None, name in cfg)
    if v is not None: print("  has", v)
    else: print("  nothing")
port = cfg.get("port")
if port is None: port = 80
print(port, cfg["port"] is None, cfg["deep"]["x"] is None, cfg["deep"]["y"][0] is None, cfg["deep"]["y"][1] is None)
deep = cfg.get("deep")
if deep is not None and deep.get("x") is None: print("x is null", deep["y"])
print([k for k in cfg if cfg.get(k) is None], [k for k in ["port", "gone", "host"] if cfg.get(k) is not None])

def size(d, name):
    found = d.get(name)
    if found is None: return -1
    return len(found)
print(size(cfg, "host"), size(cfg, "port"), size(cfg, "gone"), size(cfg, "empty"))

a = {"x": 1, "y": 2, "z": 3}
b = {"z": 3, "y": 2, "x": 1}
c = {"z": 3, "y": 2, "x": 0}
print(a.keys() == b.keys(), a.keys() != b.keys(), a.items() == b.items(), a.items() == c.items(), a.items() != c.items(), a.keys() == c.keys(), a == b, a == c)
print({1: "a"}.keys() == {2: "a"}.keys(), a.keys() == {"x": 5}.keys(), {}.keys() == {}.keys())
