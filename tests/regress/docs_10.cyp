# EXPECTED: null / [1, null]   (a literal None has no type yet, but the branch 'x is None' decides the call)
# ACTUAL:   json.cyp:183:18: error: cannot tell the type of this value yet, for of(None) and dumps(None)
#           (json.dumps(x) with x: int? works; json.cyp was fixed for that while this was being tested)
import json
print(json.dumps(None))
print(json.dumps([json.of(1), json.of(None)]))
