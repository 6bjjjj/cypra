# A class without fields as JSON, as a dict, inside of others
import json
from dataclasses import dataclass, asdict

@dataclass
class Nothing: pass
@dataclass
class Holder:
    none: Nothing
    n: int

def main():
    print(asdict(Nothing()), len(asdict(Nothing())))
    print(json.dumps(asdict(Nothing())), json.dumps(asdict(Holder(Nothing(), 3))), json.dumps(asdict(Nothing()), sort_keys=True))
    print(json.dumps([asdict(Nothing()), asdict(Nothing())]))

if __name__ == "__main__": main()
