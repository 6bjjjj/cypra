# json.dumps(sort_keys=True) sorts the keys themselves, not their texts; and how numbers and bools look as keys
import json

print(json.dumps({10: "a", 9: "b", 100: "c", -1: "d"}, sort_keys=True))
print(json.dumps({"m": {2: 1, 10: 2, 1: 3}, "k": {5: 0}}, sort_keys=True))
print(json.dumps({10.5: "a", 9.25: "b", 1e20: "c"}, sort_keys=True))
print(json.dumps([{k: k * k for k in range(12, 7, -1)}], sort_keys=True, indent=1))
print(json.dumps({10: 1, 9: 2}), json.dumps({True: 1, False: 0}, sort_keys=True))
print(json.dumps({float("inf"): 1, float("-inf"): 2, 0.5: 3}))
print(json.dumps({float("nan"): 1}))
try: print(json.dumps({(1, 2): 3}))
except TypeError as e: print("TypeError", e)
