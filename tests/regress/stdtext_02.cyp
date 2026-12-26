# Expected: prints True False. Comparing an element of a list[str] with a one-character literal.
# Happens: the generated C does not compile: bg_str_at_is() gets the CyListStr* instead of a string.
# (cgen/exprs.rs cmp(): the shortcut for s[i] == "x" must check that the indexed value is a str, not a list[str])
xs = ["ab", " "]
i = 1
print(xs[i] == " ", xs[0] == "a")
