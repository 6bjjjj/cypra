# Small missing features met while writing ordinary text tools. The program below is fine; each line of the list is rejected on its own.
#   print(format(3.14159, ".2f"))                    'format' is not defined (needed in __format__ methods)
#   type(e).__name__ , self.__class__.__name__       no such attribute, and no hint that type(e) is already the name
#   {**a, "k": 1}                                    only a | {"k": 1} works
#   f(*pair)                                         "f() does not take a variable number of arguments" even for a tuple of known size
#   "a\tb".expandtabs(4), text.splitlines(True)      str methods that do not exist
#   "a.b".translate(str.maketrans(".", "_"))         the same
#   "ab1".isidentifier(), "Ab".istitle(), "x".isascii(), "a".isprintable()
#   d.update(c=3)                                    dict(c=3) works
#   s.update(["x"], ["y"])                           one argument only
#   ValueError("a", 3)                               one argument only, no e.args
#   @value.setter                                    "property setters are not supported"
#   Id.n += 1                                        class attributes cannot be changed through the class
#   open(path, newline="")                           the documented way to open a file for the csv module
#   open(path, "rb").read() is a str and open(path, "wb").write(b"..") is a type error; only read_bytes()/write_bytes() work, no hint
#   from pathlib import Path                         hint: "did you mean 'hashlib'?"
#   operator, contextlib, dataclasses, enum, typing, io, unicodedata, pathlib do not exist; for dataclasses, enum and typing a hint
#   should say that the language has it built in (class with fields, enum, T?)
print(f"{3.14159:.2f}")
