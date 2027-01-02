# A document that the program writes itself may begin with numbers as keys. They are texts in the document, so a question with a number has no answer there: it is an error, and
# never "not there". Python takes 1, 1.0 and True for the same key. What is really missing is missing, as in Python.
import json
doc = {"limits": {1: "low", 2: 20, 0: "none", 2.5: "half"}, "name": "t"}
limits = doc["limits"]
def ask(what: str, f: fn() -> str):
    try: print(what, f())
    except TypeError as e: print(what, "TypeError", e)
    except KeyError as e: print(what, "KeyError", e)
ask("get 1", lambda: str(limits.get(1)))
ask("get 1.0", lambda: str(limits.get(1.0)))
ask("get True", lambda: str(limits.get(True)))
ask("get False", lambda: str(limits.get(False, "no")))
ask("get -0.0", lambda: str(limits.get(-0.0)))
ask("get 2.5", lambda: str(limits.get(2.5)))
ask("2.0 in", lambda: str(2.0 in limits))
ask("[2]", lambda: str(limits[2]))
ask("pop 2", lambda: str(limits.pop(2)))
ask("get 7", lambda: str(limits.get(7)))
ask("get 7 no", lambda: str(limits.get(7, "no")))
ask("7 in", lambda: str(7 in limits))
ask("[7]", lambda: str(limits[7]))
ask("pop 7", lambda: str(limits.pop(7)))
ask("text", lambda: str(limits.get("1")) + str(limits["2"]) + str("0" in limits) + str(limits.pop("2.5")))
# a number out of a document
for level in json.loads("[1, 2, 7]"): ask("of a document", lambda: str(limits.get(level, "no limit")))
big = json.loads('{"100000000000000000000": 1, "9007199254740993": 2}')
ask("big", lambda: str(big.get(9007199254740993)))
ask("big missing", lambda: str(big.get(9007199254740992)))
print(len(limits), limits)
