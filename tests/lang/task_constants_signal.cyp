# A C function may call the functions that it is given, and not every function of the program: LIMIT has its value before the only line that can start a task
import signal
def stop(number, frame): print("stopped")
signal.signal(signal.SIGTERM, stop)
LIMIT = 7
def work(k: int) -> int: return LIMIT + k
def index(path: str) -> str:
    t = spawn work(len(path))
    return f"index {t.join()}"
def about(path: str) -> str: return "about"
routes = {"/": index, "/about": about}
for path in ["/", "/about"]: print(routes[path](path))
