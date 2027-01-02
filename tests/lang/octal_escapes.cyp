# One to three octal digits after a backslash, as in Python
def codes(s): return [ord(c) for c in s]


print(codes("\012"), len("\033[31mred\033[0m"), "\101\102" + "\60", codes("\0"), codes("\08"), codes("\1234"))
print(list(b"\377\0\7"), len(b"\0011"), f"\x41{1}\102", codes(r"\012"), codes("\\012"))
