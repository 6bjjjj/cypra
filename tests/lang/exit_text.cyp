import sys
def check(name):
    if not name: sys.exit("usage: exit_text NAME")
try: check("")
finally: print("finally")
