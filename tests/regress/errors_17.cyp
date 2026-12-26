# BAD MESSAGE: '!==' (JavaScript) gets the hint "use '==' to compare", the opposite of what was meant.
# expected: hint: use '!='.   Also '<>' (Python 2) has no hint.
x = 5
if x !== 5: print("ne")
