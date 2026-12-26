import json, sys
def low(s: str) -> str: return "'" + "".join([c if 32 <= ord(c) < 127 else f"<{ord(c)}>" for c in s]) + "'"
def one(s: str, f: list[str]) -> str:
    v = json.loads(s)
    a, k, nan = f[2] == "1", f[3] == "1", f[4] == "1"
    p = f[5].split("|") if "|" in f[5] else [",", ":"]
    out = json.dumps(v) if not f[5] else json.dumps(v, separators=(p[0], p[1]))
    if f[1] in ["", "t", "--"]: more = json.dumps(v, sort_keys=k, ensure_ascii=a, allow_nan=nan)
    elif f[5]: more = json.dumps(v, indent=int(f[1]), sort_keys=k, ensure_ascii=a, allow_nan=nan, separators=(p[0], p[1]))
    else: more = json.dumps(v, indent=int(f[1]), sort_keys=k, ensure_ascii=a, allow_nan=nan)
    return low(out) + low(more) + str(json.loads(out) == v or "NaN" in out)
for line in open(sys.argv[1]):
    f = line.rstrip("\n").split("\t")
    try: r = one(bytes.fromhex(f[0]).decode("utf-8"), f)
    except json.JSONDecodeError as e: r = f"{e.msg} {e.pos} {e.lineno} {e.colno}"
    except ValueError as e: r = f"ValueError {e}"
    print(r)
