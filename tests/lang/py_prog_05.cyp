import functools

def log(func):
    @functools.wraps(func)
    def wrapper(*args, **kwargs):
        print(f"calling {func.__name__}")
        result = func(*args, **kwargs)
        print(f"{func.__name__} returned {result}")
        return result
    return wrapper

@log
def add(a, b):
    return a + b

@log
def greet(name, greeting="Hello"):
    return f"{greeting}, {name}!"

print(add(2, 3))
print(greet("Sara"))
print(greet("Ali", greeting="Hi"))

def repeat(times):
    def deco(func):
        def wrapper(*args):
            out = []
            for _ in range(times):
                out.append(func(*args))
            return out
        return wrapper
    return deco

@repeat(3)
def square(x):
    return x * x

print(square(4))

def memo(f):
    cache = {}
    def inner(n):
        if n not in cache:
            cache[n] = f(n)
        return cache[n]
    return inner

@memo
def fib(n):
    return n if n < 2 else fib(n - 1) + fib(n - 2)

print(fib(50))

def count_calls(f):
    def wrapper(*args):
        wrapper.calls += 1
        return f(*args)
    wrapper.calls = 0
    return wrapper

class Validator:
    def __init__(self, func):
        self.func = func
        self.count = 0
    def __call__(self, x):
        self.count += 1
        return self.func(x)

@Validator
def double(x):
    return 2 * x

print(double(4), double(5), double.count)
compose = lambda f, g: lambda x: f(g(x))
inc = lambda x: x + 1
print(compose(inc, inc)(3))
print(functools.reduce(lambda a, b: a * b, range(1, 6)))
part = functools.partial(add, 10)
print(part(5))
