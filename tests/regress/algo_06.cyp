# EXPECTED: error: 'undefined_name' is not defined
# HAPPENS:  the error is lost; the generated C code does not compile ("too many arguments to function 'fn..'; expected 0").
#           Any error inside helper() is lost like this when its caller first needs a second attempt because of an empty list
#           whose element type comes later. Cause: check_body() in compiler/src/check/mod.rs returns the error but leaves the
#           unfinished instance of helper in inst_map; the 'learn' attempt of the caller ignores the error and the next
#           attempt finds the instance and takes it as checked. bug_05 has the same cause.
struct Room:
    x: int
def walk(n):
    rooms = []
    for i in range(n):
        if not any(r.x == i for r in rooms):
            rooms.append(Room(i))
    helper(n)
def helper(d):
    print(undefined_name)
walk(3)
