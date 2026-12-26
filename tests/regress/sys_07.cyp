# BAD MESSAGE: spawn with anything but a named call.
# expected: something like "'spawn' needs a call to a named function"
# happens:  error: 'spawn' is not defined      hint: did you mean '_span'?      (a private name of the prelude)
k = 5
t = spawn (lambda x: x * k)(3)
print(t.join())
