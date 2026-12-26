# Queues between threads, like Python's queue. They also work without threads.
#
#     from queue import Queue, Empty
#     q = Queue(maxsize=10);  q.put(1);  x = q.get();  q.task_done();  q.join()
#
# See the module threading for how threads take turns. A queue that nothing is put into in sight of its creation needs its type:
# Queue[int]().

import _fibers, heapq as _heapq
from collections import deque as _deque

class Empty(Exception): pass
class Full(Exception): pass
class ShutDown(Exception): pass

class Queue[T]:
    maxsize: int = 0
    _d: _deque[T]
    unfinished_tasks: int = 0
    _getters: _fibers.Waiters = _fibers.Waiters()
    _putters: _fibers.Waiters = _fibers.Waiters()
    _done: _fibers.Waiters = _fibers.Waiters()
    def __init__(self, maxsize: int = 0):
        self.maxsize = maxsize
        self._d = _deque[T]()
    def _add(self, x: T): self._d.append(x)
    def _take(self) -> T: return self._d.popleft()
    def _all(self) -> list[T]: return list(self._d)
    # As in Python, which does not show the elements
    def __repr__(self) -> str: return f"<queue.{type(self).__name__} object at 0x{id(self):x}>"
    def qsize(self) -> int: return len(self._d)
    def empty(self) -> bool: return self.qsize() == 0
    def full(self) -> bool: return 0 < self.maxsize <= self.qsize()
    def put(self, item: T, block: bool = True, timeout: float? = None):
        end = _fibers.cys_time_mono() + (timeout ?? 0.0)
        while self.full():
            left = end - _fibers.cys_time_mono()
            if not block or timeout is not None and left <= 0.0: raise Full()
            self._putters.wait(None if timeout is None else left)
        self._add(item)
        self.unfinished_tasks += 1
        self._getters.wake_one()
    def get(self, block: bool = True, timeout: float? = None) -> T:
        end = _fibers.cys_time_mono() + (timeout ?? 0.0)
        while self.empty():
            left = end - _fibers.cys_time_mono()
            if not block or timeout is not None and left <= 0.0: raise Empty()
            self._getters.wait(None if timeout is None else left)
        x = self._take()
        self._putters.wake_one()
        return x
    def put_nowait(self, item: T): self.put(item, False)
    def get_nowait(self) -> T: return self.get(False)
    def task_done(self):
        if self.unfinished_tasks == 0: raise ValueError("task_done() called too many times")
        self.unfinished_tasks -= 1
        if self.unfinished_tasks == 0: self._done.wake_all()
    # Waits until task_done() was called for everything that was put
    def join(self):
        while self.unfinished_tasks > 0: self._done.wait()
# Last in, first out
class LifoQueue[T](Queue[T]):
    def _take(self) -> T: return self._d.pop()
# The smallest first
class PriorityQueue[T](Queue[T]):
    _h: list[T] = []
    def _add(self, x: T): _heapq.heappush(self._h, x)
    def _take(self) -> T: return _heapq.heappop(self._h)
    def _all(self) -> list[T]: return self._h
    def qsize(self) -> int: return len(self._h)
class SimpleQueue[T](Queue[T]):
    def __init__(self): super().__init__(0)
    def __repr__(self) -> str: return f"<_queue.SimpleQueue object at 0x{id(self):x}>"
