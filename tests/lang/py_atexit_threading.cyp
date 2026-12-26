# Functions of atexit run after the threads that are not daemons, whoever was there first.
import atexit, threading, time
names = ["a"]
turn = [-1]
def bye(): print("goodbye", names)
atexit.register(bye)
def slow(k: int):
    while turn[0] != k: time.sleep(0.001)
    names.append(f"thread {k}")
    print("thread", k)
    turn[0] += 1
for k in range(3): threading.Thread(target=slow, args=(k,)).start()
atexit.register(print, "last but one")
print("end")
turn[0] = 0
