# Expected: "True False". Actual: C compile error: comparing an element of a dict[str, str] with a one-character literal
# uses the string-index shortcut bg_str_at_is on the dict.
d = {"n": "0"}
print(d["n"] == "0", d["n"] == "1")
