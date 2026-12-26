# json.loads and json.dumps
import json
import sys
from hashlib import md5

def print_hash(data: json.Value): print(md5(json.dumps(data, separators=(",", ":"), ensure_ascii=False).encode()).hexdigest())

def main():
    with open(sys.argv[1] + ".json") as f: text = f.read()
    print_hash(json.loads(text))
    copies = [json.loads(text) for _ in range(int(sys.argv[2]))]
    print_hash(json.Value.List(copies))
main()
