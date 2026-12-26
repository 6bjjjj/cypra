# expected (Python): commit / rollback ValueError boom / caught
# happens:  commit / commit / caught. __exit__(self, kind, value, traceback) always receives None for all three, also when the block raised.
#           The most common use of a context manager (commit or roll back, save the file only when nothing went wrong) silently does
#           the wrong thing: a half finished transaction is committed.
class Tx:
    def __enter__(self): return self
    def __exit__(self, kind, value, traceback):
        if kind is None: print("commit")
        else: print("rollback", value)
        return False
with Tx(): pass
try:
    with Tx(): raise ValueError("boom")
except ValueError: print("caught")
