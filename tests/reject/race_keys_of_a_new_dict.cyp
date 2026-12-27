# error: data race
class User:
    hits: int = 0
def main():
    users = [User()]
    parallel for i in range(1000000):
        seen: dict[User, int] = {}
        for u in users: seen[u] = 1
        for k in seen: k.hits += 1
    print(users[0].hits)
