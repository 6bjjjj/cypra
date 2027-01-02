# A constant whose value comes from a library that calls a function value (hashlib) is set before the first task: the function that starts the task has another type
import hashlib, threading

HASH = hashlib.sha256(b"text").hexdigest()
SOURCE = f"sha256-{HASH}"

def part(q: Channel[str]): q.send(SOURCE[:10])

def serve():
    q = Channel[str](1)
    spawn part(q)
    print(q.recv())

t = threading.Thread(target=serve)
t.start()
t.join()
