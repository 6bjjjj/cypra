# the program never wrote that the value may be None: it is tested when it is used, as in Python
d = {"a": 1}
print(d.get("a") + 1)
try: print(d.get("b") + 1)
except TypeError as e: print("TypeError:", e)

