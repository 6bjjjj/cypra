# expected: prints X Y Z
# happens:  "this value may be None, so '.upper()' is not safe" is reported in the FIRST loop, although nothing there can be None. The walrus
#           below widens the variable of the finished loop to str?; the message does not mention that line. Only inside of a function: at
#           module level the same text compiles. `spec = d.get("b")` instead of the walrus fails too, but s = "a" ... s = d.get("b")
#           without the loop is fine (a new variable, as SPEC section 4 says).
def f():
    d = {"b": "z"}
    for spec in ["x", "y"]:
        print(spec.upper())
    if spec := d.get("b"):
        print(spec.upper())
f()
