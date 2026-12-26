# expected (Python): body / fin, exit status 3   -- actual: body, exit status 3: exit() skips every finally block and __exit__
try:
    print("body")
    exit(3)
finally:
    print("fin")
