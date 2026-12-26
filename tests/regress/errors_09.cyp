# CRASH: Rust panic (lexer.rs:86, index out of bounds in bump) when the file ends inside a string in an f-string replacement field.
# expected: error: '{' was never closed / unterminated string inside f-string.   actual: "thread '<unnamed>' panicked", exit 101
# The file must end right after the backslash (no newline). A second way: the file ends with   print(f"{x=!
x = 1
print(f"{'\