# float.fromhex: every bit, every rounding, the smallest and largest numbers, and what is no number
for t in ["0x1.8p+1", "1.8p1", "-0x.8", "0xA", "a.", "  0x1p-3 ", "+0x1.fffffffffffffp+1023", "0x1p-1074", "0x1p-1075", "0x1.8p-1075", "0x1.0000000000001p-1075", "0x0p0", "-0x0", "inf", "-Infinity", "0x1.00000000000008p0", "0x1.00000000000008000001p0",
          "0x1.00000000000018p0", "0x1.fffffffffffff8p0", "0x123456789abcdef123456789abcdefp-60", "0x.00000000000000000000001p80", "0x1p99999999999", "0x1p-99999999999", "0x1.fffffffffffff8p1023", "0x1p1024", "0x0.8p1024", "0x1.8p-1074", "0x1.0p-1073",
          "0x0.fffffffffffff8p-1022", "0x0.fffffffffffff7p-1022", "", "0x", ".", "0x1.2.3", "0x1p", "0x1p+", "0xg", "1 2", "0x1p1.5", "--1"]:
    try: print(t, repr(float.fromhex(t)))
    except ValueError as e: print(t, "ValueError", e)
    except OverflowError as e: print(t, "OverflowError", e)
print(float.fromhex("nan") != float.fromhex("nan"), (1.5).fromhex("0x2"))
