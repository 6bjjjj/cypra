# expected: prints stderr 3 x   (or a compile error that says that __init__ can have one parameter type only)
# happens:  the generated C is rejected: "incompatible type for argument 2 of 'fn1'". An un-annotated __init__ parameter (allowed when all
#           fields are declared) is specialised for the first call only; calls with another type use the same C function
class Handler:
    name: str
    def __init__(self, stream="stderr"): self.name = str(stream)
print(Handler().name, Handler(3).name, Handler("x").name)
