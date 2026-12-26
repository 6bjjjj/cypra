# Json::Generate: dicts and lists as in Python, written with json.dumps()
import json
from bench import Benchmark, config_i64, run_benchmarks
from helper import next_float, next_int

def coordinates(n: int) -> list[json.Value]:
    return [{
        "x": round(next_float(), 8), "y": round(next_float(), 8), "z": round(next_float(), 8),
        "name": f"{next_float():.7f} {next_int(10000)}",
        "opts": {"1": [1, True]},
    } for _ in range(n)]

def to_text(data: list[json.Value]) -> str:
    return json.dumps({"coordinates": data, "info": "some info"}, separators=(",", ":"))

class Generate(Benchmark):
    data: list[json.Value] = []
    text: str = ""
    def prepare(self): self.data = coordinates(config_i64(self.name, "coords"))
    def run(self, iteration: int):
        self.text = to_text(self.data)
        if self.text.startswith('{"coordinates":'): self.result += 1

def benchmarks() -> dict[str, Benchmark]: return {"Json::Generate": Generate()}
if __name__ == "__main__": run_benchmarks(benchmarks())
