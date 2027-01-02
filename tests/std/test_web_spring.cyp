from web.spring import spring

test "a spring starts at 0, ends at 1, and overshoots when it is loose":
    ease, ms = spring(170.0, 8.0)
    assert ease.startswith("linear(0,") and ease.endswith(",1)") and 500 < ms < 10001
    values = [float(x) for x in ease[7:-1].split(",")]
    assert max(values) > 1.05                                              # it swings past the end
    stiff = [float(x) for x in spring(170.0, 40.0)[0][7:-1].split(",")]
    assert max(stiff) <= 1.0 and all(a <= b + 1e-9 for a, b in zip(stiff, stiff[1:]))
