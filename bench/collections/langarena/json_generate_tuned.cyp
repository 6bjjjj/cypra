# records, written into one text as it grows
import json
from bench import Benchmark, config_i64, run_benchmarks
from helper import next_float, next_int

struct Option:
    key: str
    num: int
    flag: bool
class Coordinate:
    x: float
    y: float
    z: float
    name: str
    opts: list[Option]

def quoted(s: str) -> str:                           # json.dumps() is needed for the few texts that have something to escape
    for b in s.encode():
        if b < 32 or b > 126 or b == ord('"') or b == ord("\\"): return json.dumps(s)
    return f'"{s}"'

def to_text(points: list[Coordinate], info: str) -> str:
    out = '{"coordinates":['
    for i, p in enumerate(points):
        if i > 0: out += ","
        out += f'{{"x":{p.x},"y":{p.y},"z":{p.z},"name":{quoted(p.name)},"opts":{{'
        for k, o in enumerate(p.opts):
            if k > 0: out += ","
            out += f"{quoted(o.key)}:[{o.num},{'true' if o.flag else 'false'}]"
        out += "}}"
    return out + f'],"info":{quoted(info)}}}'

class Generate(Benchmark):
    data: list[Coordinate] = []
    json_text: str = ""
    def prepare(self):
        self.data = [Coordinate(round(next_float(), 8), round(next_float(), 8), round(next_float(), 8), f"{next_float():.7f} {next_int(10000)}", [Option("1", 1, True)])
                     for _ in range(config_i64(self.name, "coords"))]
    def run(self, iteration: int):
        self.json_text = to_text(self.data, "some info")
        if self.json_text.startswith('{"coordinates":'): self.result += 1

def benchmarks() -> dict[str, Benchmark]: return {"Json::Generate": Generate()}
if __name__ == "__main__": run_benchmarks(benchmarks())
