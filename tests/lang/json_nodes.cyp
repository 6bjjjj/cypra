# json.parse() gives nodes of a flat document, json.loads() a tree of values: both have to say the same
import json
numbers = ["0", "-0", "-0.0", "0.0", "7", "-12", "9999.9999999999999999", "23456.789000000000669", "-1.5", "0.1", "123456789012345", "1234567890123456", "12345678.12345678", "1e5", "1.25E-3", "-0e1",
    "99999999.99999999", "0.00000000000000000001", "1234567.123456789", "3.141592653589793238", "17976931348623157e292", "100000000", "12345678.9", "0.123456789012345678901234567890"]
wrong = 0
for n in numbers:
    a, b = json.parse(n).as_float(), json.loads(n).as_float()
    if str(a) != str(b) or str(json.parse(f"[{n}, 1]")[0].as_float()) != str(b) or str(json.parse(n).value()) != str(json.loads(n)):
        wrong += 1
        print(n, a, b)
print("numbers", wrong)

text = '{"a":"b", "long name here":"c", "q\\"":1, "":[], "abcdefg":2, "abcdefgh":3, "a:":4}'
d, v = json.parse(text), json.loads(text)
for key in ["a", 'a":', 'a":"b', "long name here", 'long name here":', 'q"', 'q\\"', "", '"', "abcdefg", "abcdefgh", "abcdef", "a:", "b", "abcdefghi"]:
    if (key in d) != (key in v): print("differs", key, key in d, key in v)
    elif key in d and str(d[key].value()) != str(v[key]): print("another value", key)
try: print(d['a":'].as_str())
except KeyError as e: print("KeyError", e)

kinds = '{"a":0, "b":1, "c":null, "d":true, "e":false, "f":"", "g":"x", "h":[], "i":[0], "j":{}, "k":{"z":0}, "l":0.0, "m":-0.5, "n":NaN, "o":"\\u0000"}'
d, v = json.parse(kinds), json.loads(kinds)
print(all((True if d[k] else False) == (True if v[k] else False) for k in "abcdefghijklmno"), "".join(k for k in "abcdefghijklmno" if d[k]))
print(all(str(x.value()) == str(v[k]) for k, x in d.items()), str(d) == str(v), str(d["k"]), str(d["i"][0].value()))

rows = json.parse("[" + ", ".join(f'{{"n": {k}, "s": "t{k}", "v": [{k}, {k + 1}.5]}}' for k in range(200)) + "]")
print(sum(parallel [rows[k]["n"].as_int() * 2 + int(rows[k]["v"][1].as_float()) for k in range(200)]))
print((parallel [str(rows[k].value()) for k in range(200)])[199])
try: rows[3]["s"].as_int()
except TypeError as e: print(e)
