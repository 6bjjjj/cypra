# Json::ParseMapping: the text becomes a list of points. The module json knows only trees of values, so the points are made out of one.
import json
from bench import Benchmark, config_i64, run_benchmarks
from helper import checksum_f64
from json_generate import coordinates, to_text

struct Point:
    x: float
    y: float
    z: float

def parse(text: str) -> list[Point]:
    return [Point(p["x"].as_float(), p["y"].as_float(), p["z"].as_float()) for p in json.loads(text)["coordinates"]]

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
