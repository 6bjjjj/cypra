# BAD MESSAGE: two structs that contain each other.
# expected: struct 'A' contains itself through B.a; hint: make it a class, or store it in a list
# actual:   error: class 'A' inherits from itself or expands endlessly
struct A:
    b: B?
struct B:
    a: A?
print(A(None))
