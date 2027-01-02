# A struct as a key is written as its text, whatever its fields are called, and u64 is sorted as a number
import json
struct Cell:
    value: int
struct Pair:
    first: int
print(json.dumps({Pair(3): 1}), json.dumps({Cell(3): 1}), json.dumps({Cell(3): 1}, sort_keys=True))
print(json.dumps({u64(10): 1, u64(9): 2}, sort_keys=True), json.dumps({10: 1, 9: 2}, sort_keys=True))
