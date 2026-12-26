# A class below SystemExit ends the program as SystemExit does
class Stop(SystemExit):
    def __init__(self, why: str, code: int):
        super().__init__(code)
        self.why = why
try: raise Stop("done", 12)
except SystemExit as e: print(e.code, e)
try: raise Stop("done", 13)
finally: print("finally")
