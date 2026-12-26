# read straight into the points with json_reader.cyp
from bench import Benchmark, config_i64, run_benchmarks
from helper import checksum_f64
from json_generate import coordinates, to_text
from json_reader import Reader

struct Point:
    x: float
    y: float
    z: float

def parse_point(r: Reader) -> Point:
    p = Point(0, 0, 0)
    while r.member():
        if r.key_is("x"): p.x = r.number()
        elif r.key_is("y"): p.y = r.number()
        elif r.key_is("z"): p.z = r.number()
        else: r.skip()
    return p

def parse(text: str) -> list[Point]:
    points: list[Point] = []
    r = Reader(text)
    while r.member():
        if r.key_is("coordinates"):
            while r.element(): points.append(parse_point(r))
        else: r.skip()
    return points

def average(points: list[Point]) -> Point:
    x = y = z = 0.0
    for p in points:
        x += p.x
        y += p.y
        z += p.z
    n = len(points)
    return Point(x / n, y / n, z / n)

class ParseMapping(Benchmark):
    json_text: str = ""
    def prepare(self): self.json_text = to_text(coordinates(config_i64(self.name, "coords")))
    def run(self, iteration: int):
        p = average(parse(self.json_text))
        self.result = self.result +% checksum_f64(p.x) +% checksum_f64(p.y) +% checksum_f64(p.z)

def benchmarks() -> dict[str, Benchmark]: return {"Json::ParseMapping": ParseMapping()}
if __name__ == "__main__": run_benchmarks(benchmarks())
