# The garbage collector, like Python's gc. It runs by itself; there is no reference counting, so enable() and disable() change nothing.
#     import gc
#     gc.collect()

extern def cy_gc_collect() threadsafe
_on = [True]
def collect(generation: int = 2) -> int:
    cy_gc_collect()
    return 0
def enable(): _on[0] = True
def disable(): _on[0] = False
def isenabled() -> bool: return _on[0]
def freeze(): pass
def unfreeze(): pass
def get_threshold() -> (int, int, int): return (2000, 10, 10)
def set_threshold(threshold0: int, threshold1: int = 10, threshold2: int = 10): pass
def get_count() -> (int, int, int): return (0, 0, 0)
