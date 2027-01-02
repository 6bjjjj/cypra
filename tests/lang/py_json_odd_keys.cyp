# Keys that are not texts, for objects of JSON: they are not there, and lists and dicts have no hash
import json

def ask(text: str, how: int, at: int):
    x = json.loads(text)
    k = json.loads('[3, "a", null, 1.5, true, [1], {"k": 1}, "b"]')[at]
    try:
        if how == 0: print("pop", x.pop(k))
        elif how == 1: print("pop", x.pop(k, 5))
        elif how == 2: print("get", x.get(k))
        elif how == 3: print("get", x.get(k, "none"))
        elif how == 4: print("in", k in x)
        elif how == 5:
            del x[k]
            print("del", x)
        else: print("item", x[k])
    except (KeyError, TypeError) as e: print(how, at, type(e).__name__, e)
for text in ["{}", '{"a": 1, "c": [2]}']:
    for how in range(7):
        for at in range(8): ask(text, how, at)

# the same with keys whose type is known
def known(text: str):
    x = json.loads(text)
    try: print(x[3])
    except KeyError as e: print("item", e)
    try: del x[3]
    except KeyError as e: print("del", e)
    try: x.pop(3)
    except KeyError as e: print("pop", e)
    try: x.pop("zz")
    except KeyError as e: print("pop", e)
    print(x.pop(3, 4), x.get(3), x.get(3, 9), 3 in x, 1.5 in x, x.get("a"), x.get("a", 7), "a" in x, x.pop("a", None), x)
known("{}")
known('{"a": {"b": 2}, "3": 1}')
# lists take numbers, as before
y = json.loads("[5, 6, 7, 8]")
i = json.loads("[1, 0]")
print(y[i[0]], y.pop(i[1]), y.pop(), y)
del y[i[1]]
print(y, 7 in y, i[0] in y)
