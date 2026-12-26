import threading, time, queue
r = []
def f(n): r.append(n * 2)
ts = [threading.Thread(target=f, args=(i,)) for i in range(3)]
for t in ts: t.start()
for t in ts: t.join()
print(sorted(r))
lock = threading.Lock()
total = 0
def add(k, times=1):
    global total
    for _ in range(times):
        with lock:
            old = total
            time.sleep(0.0001)
            total = old + k
ws = [threading.Thread(target=add, args=(2,), kwargs={"times": 5}) for _ in range(4)]
for w in ws: w.start()
for w in ws: w.join()
print("total", total)
q = queue.Queue(maxsize=3)
done = []
def producer():
    for i in range(8): q.put(i)
    q.put(-1)
def consumer():
    while True:
        x = q.get()
        q.task_done()
        if x < 0: break
        done.append(x)
a, b = threading.Thread(target=producer), threading.Thread(target=consumer, name="eater")
a.start(); b.start(); a.join(); b.join(); q.join()
print(done, b.name, b.is_alive(), q.empty())
class Worker(threading.Thread):
    def __init__(self, n):
        super().__init__()
        self.n = n
        self.result = 0
    def run(self):
        time.sleep(0.01)
        self.result = self.n ** 2
ks = [Worker(i) for i in range(4)]
for k in ks: k.start()
for k in ks: k.join()
print([k.result for k in ks])
ready = threading.Event()
log = []
def waiter():
    ready.wait()
    log.append("go")
w = threading.Thread(target=waiter)
w.start()
time.sleep(0.01)
log.append("set")
ready.set()
w.join()
print(log, ready.is_set(), ready.wait(0.01), threading.Event().wait(0.01))
cond = threading.Condition()
items = []
def take():
    with cond:
        while not items: cond.wait()
        print("took", items.pop())
c = threading.Thread(target=take)
c.start()
with cond:
    items.append("x")
    cond.notify()
c.join()
sem = threading.Semaphore(2)
active, most = 0, 0
two = threading.Barrier(2)
def limited():
    global active, most
    with sem:
        active += 1
        most = max(most, active)
        two.wait() # goes on only when two are inside at once, however slow the machine is
        active -= 1
ls = [threading.Thread(target=limited) for _ in range(6)]
for t in ls: t.start()
for t in ls: t.join()
print("never more than two", most <= 2)
t = threading.Timer(0.01, print, args=("timer", 1))
t.start()
t.join()
u = threading.Timer(10, print, args=("never",))
u.start()
u.cancel()
u.join()
print(threading.current_thread().name, threading.main_thread() is threading.current_thread(), threading.active_count())
rl = threading.RLock()
with rl:
    with rl: print("twice")
bar = threading.Barrier(3)
order = []
def meet(i):
    order.append(i)
    bar.wait()
    order.append(10)
ms = [threading.Thread(target=meet, args=(i,)) for i in range(3)]
for m in ms: m.start()
for m in ms: m.join()
print(sorted(order[:3]), order[3:]) # which one comes first is not said
try: lock.release()
except RuntimeError as e: print(e)
print(lock.acquire(timeout=0.01), lock.acquire(timeout=0.01), lock.locked())
p = queue.PriorityQueue()
for x in [(3, "c"), (1, "a"), (2, "b")]: p.put(x)
print(p.get(), p.get()[1], p.qsize())
l = queue.LifoQueue()
l.put(1); l.put(2)
print(l.get())
try: print(l.get(timeout=0.01) + l.get(timeout=0.01))
except queue.Empty: print("empty")
def late(): 
    time.sleep(0.02)
    print("late but before the end")
threading.Thread(target=late).start()
print("main ends")
