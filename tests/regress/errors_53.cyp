# BAD MESSAGE: 'self' forgotten when the method has other parameters. The first parameter silently becomes self, whatever its annotation says.
# expected: 6:18: error: method 'move' needs a 'self' parameter (as when there are no parameters)
# actual:   at the call: move() takes 0 argument(s) but 1 given
class P:
    x: int = 0
    def move(dx: int) -> int: return dx
print(P().move(5))
