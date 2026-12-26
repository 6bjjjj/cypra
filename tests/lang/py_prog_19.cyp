# text adventure state machine and inventory
import textwrap

class Room:
    def __init__(self, name, description):
        self.name = name
        self.description = description
        self.exits = {}
        self.items = []

    def connect(self, direction, other):
        opposite = {"north": "south", "south": "north", "east": "west", "west": "east"}
        self.exits[direction] = other
        other.exits[opposite[direction]] = self

class Player:
    def __init__(self, room):
        self.room = room
        self.bag = []
        self.moves = 0

    def go(self, direction):
        nxt = self.room.exits.get(direction)
        if nxt is None:
            return f"You can't go {direction}."
        self.room = nxt
        self.moves += 1
        return f"You are in the {nxt.name}."

    def take(self, item):
        if item in self.room.items:
            self.room.items.remove(item)
            self.bag.append(item)
            return f"Taken: {item}"
        return f"There is no {item} here."

hall = Room("hall", "A long hall with paintings.")
kitchen = Room("kitchen", "It smells of bread.")
garden = Room("garden", "Roses everywhere.")
hall.connect("north", kitchen)
kitchen.connect("east", garden)
kitchen.items.extend(["knife", "bread"])

p = Player(hall)
commands = ["go north", "take bread", "take gold", "go east", "go east", "look", "inventory", "dance", "quit"]
for line in commands:
    print(">", line)
    verb, _, arg = line.partition(" ")
    if verb == "go":
        print(p.go(arg))
    elif verb == "take":
        print(p.take(arg))
    elif verb == "look":
        print(p.room.description, "Exits:", ", ".join(sorted(p.room.exits)))
    elif verb == "inventory":
        print("You carry:", ", ".join(p.bag) or "nothing")
    elif verb == "quit":
        break
    else:
        print(f"I don't understand {verb!r}.")
print("moves:", p.moves)
print(textwrap.fill("The quick brown fox jumps over the lazy dog and runs away from the angry bear.", 30))
print(textwrap.dedent("""
    a
      b
""").strip())
