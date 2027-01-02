# A thread with a name of its own does not count: the next one is Thread-1
import threading
def work(): print(threading.current_thread().name)
for name in ["mine", "", "yours", "", ""]:
    t = threading.Thread(target=work, name=name) if name else threading.Thread(target=work)
    t.start()
    t.join()
class Own(threading.Thread):
    def run(self): print(self.name)
o = Own()
o.start()
o.join()
