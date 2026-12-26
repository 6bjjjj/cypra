import sys

test "constants":
    assert len(sys.argv) >= 1 and sys.platform in ["win32", "linux", "darwin"] and sys.byteorder == "little" and "Cypra" in sys.version
    assert sys.maxsize == 9223372036854775807

test "streams":
    sys.stdout.write("")
    sys.stdout.writelines(["", ""])
    sys.stdout.flush()
    sys.stderr.write("")
    sys.stderr.writelines([])
    sys.stderr.flush()

# exit() has the type Never, so the check below narrows `v`. (Not called: it would end the tests.)
def value(v: int?) -> int:
    if v is None: sys.exit("no value")
    return v
def quit_with(code: int) -> int: sys.exit(code)
test "exit":
    assert value(3) == 3
