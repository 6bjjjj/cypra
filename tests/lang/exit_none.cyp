def main():
    print("main")
try: raise SystemExit(main())
except SystemExit as e:
    print(e.code, repr(e))
    raise
