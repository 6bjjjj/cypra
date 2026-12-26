# expected (Python): |    1|+1|1|   -- actual: ValueError: Unknown format code 'd' for object of type 'str'; {b:5} prints "True "
# a bool with a format spec is formatted as an int in Python
b = True
print(f"|{b:5}|{b:+}|{b:d}|")
