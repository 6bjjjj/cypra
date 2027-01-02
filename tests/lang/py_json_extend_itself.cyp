# A list of json that is put behind itself: v.extend(v) and v += v go over the list while it grows
import json
v = json.loads("[1, 2]")
v.extend(v)
print(v)
v += v
print(v)
