# A float that is no number, or infinite, fails with the same words for every type of whole numbers (u64 had its own way), and so does one that is too large.
def t(name: str, f) -> str:
    try: return f"{name} {f()}"
    except (ArithmeticError, ValueError) as e: return f"{name} {type(e).__name__}: {e}"
for v in ("nan", "inf", "-inf", "-1.5", "-0.9", "1e30", "18446744073709549568", "18446744073709551616"):
    y = float(v)
    print(v, t("int", lambda: str(int(y))), t("i8", lambda: str(i8(y))), t("i16", lambda: str(i16(y))), t("i32", lambda: str(i32(y))), sep=" | ")
    print("   ", t("u8", lambda: str(u8(y))), t("u16", lambda: str(u16(y))), t("u32", lambda: str(u32(y))), t("u64", lambda: str(u64(y))), sep=" | ")
