# structs filled by a reader of 100 lines, without a tree
#
# The mean of the coordinates in a JSON text of 115 MB.
from json_reader import Reader
from notify import notify, notify_with_pid

struct Coordinate:
    x: float
    y: float
    z: float

def read_coordinate(r: Reader) -> Coordinate:
    c = Coordinate(0, 0, 0)
    for key in r.members():
        if key == "x": c.x = r.number()
        elif key == "y": c.y = r.number()
        elif key == "z": c.z = r.number()
        else: r.skip()
    return c

def read_coordinates(data: list[u8]) -> list[Coordinate]:
    out: list[Coordinate] = []
    r = Reader(data)
    for key in r.members():
        if key == "coordinates":
            for _ in r.elements(): out.append(read_coordinate(r))
        else: r.skip()
    r.finish()
    return out

def calc(data: list[u8]) -> Coordinate:
    coordinates = read_coordinates(data)
    x, y, z = 0.0, 0.0, 0.0
    for c in coordinates:
        x += c.x
        y += c.y
        z += c.z
    n = len(coordinates)
    return Coordinate(x / n, y / n, z / n)

def main():
    right = Coordinate(2.0, 0.5, 0.25)
    for text in [b'{"coordinates":[{"x":2.0,"y":0.5,"z":0.25}]}', b'{"coordinates":[{"y":0.5,"x":2.0,"z":0.25}]}']:
        assert calc(text) == right
    with open("/tmp/1.json", "rb") as f: data = f.read()

    notify_with_pid("Cypra (typed)")
    results = calc(data)
    notify("stop")
    print(results)
