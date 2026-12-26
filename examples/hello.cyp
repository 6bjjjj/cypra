# The first program. Run it with: cypra run examples/hello.cyp
def greet(name, times=1):
    for i in range(times):
        print(f"{i + 1}. Hello, {name}!")


greet("world")
greet("Zürich", times=2)
