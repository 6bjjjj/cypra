# The result of a function may be the element of a list that nothing is ever put into (was tests/reject/unknown_result.cyp: it was refused)
def first(xs):
    for x in xs:
        return x
    raise ValueError("empty")
try: print(first([]))
except ValueError as e: print("ValueError", e)
print(first([3]), first("ab"))
