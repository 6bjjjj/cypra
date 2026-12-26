# json.loads
#
# The mean of the coordinates in a JSON text of 115 MB.
import json
from notify import notify, notify_with_pid

struct Coordinate:
    x: float
    y: float
    z: float

def calc(text: str) -> Coordinate:
    coordinates = json.loads(text)["coordinates"]
    x, y, z = 0.0, 0.0, 0.0
    for c in coordinates:
        x += float(c["x"])
        y += float(c["y"])
        z += float(c["z"])
    n = len(coordinates)
    return Coordinate(x / n, y / n, z / n)

def main():
    right = Coordinate(2.0, 0.5, 0.25)
    for text in ['{"coordinates":[{"x":2.0,"y":0.5,"z":0.25}]}', '{"coordinates":[{"y":0.5,"x":2.0,"z":0.25}]}']:
        assert calc(text) == right
    with open("/tmp/1.json") as f: text = f.read()

    notify_with_pid("Cypra (tree)")
    results = calc(text)
    notify("stop")
    print(results)
