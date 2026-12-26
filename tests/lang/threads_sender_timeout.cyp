# The main thread uses fibers (module threading), the spawned one does not: when nobody reads, its sending ends with the time that was set.
import net, threading, time
u = threading.Thread(target=lambda: time.sleep(0.001))
u.start()
u.join()
def send(port: int) -> str:
    c = net.connect("127.0.0.1", port)
    c.settimeout(0.2)
    data = b"x" * 1000000
    try:
        for i in range(200): c.send(data)
    except TimeoutError: return "timeout"
    return "sent"
s = net.listen()
t = spawn send(s.port)
c = s.accept()
print(t.join())
