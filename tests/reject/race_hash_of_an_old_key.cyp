# error: data race
class Key:
    hashed: int = 0
    def __hash__(self) -> int:
        self.hashed += 1
        return 1
def main():
    key = Key()
    parallel for i in range(1000000):
        m: dict[Key, int] = {}
        m[key] = 1
    print(key.hashed)
