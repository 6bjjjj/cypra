"""What the library says about its C functions. Usage: python tests/tools/c_words_test.py

Every `extern` of std/ either says `threadsafe`, or is a function of math.h that only calculates, or belongs to the known ones below, which are refused in parallel code on purpose:
they belong to the main thread (windows, drawing, controllers) or change something that the whole program has. A new C function without a word makes this test fail, so that someone
has to look at its C code. The same C function must say the same in all modules, and `changes` may only name parameters."""
import re, sys
from collections import defaultdict
from pathlib import Path

STD = Path(__file__).resolve().parents[2] / "std"
REFUSED = {
    "atexit.cyp": "cys_at_exit", "contextlib.cyp": "cys_capture_begin cys_capture_end", "signal.cyp": "cys_signal_function", "threading.cyp": "cys_finish_threads",
    "gpu.cyp": "cyg_about cyg_all cyg_available cyg_bind cyg_clock cyg_kept cyg_kept_is cyg_longs cyg_name cyg_number cyg_processor cyg_switch cyg_sync",
    "moderngl.cyp": "cygl_", "pygame/_window.cyp": "cygl_reason cyw_", "pygame/font.cyp": "cyf_", "pygame/joystick.cyp": "cyj_",
}
LINE = re.compile(r'extern (?:"([^"]+)" )?(?:link "[^"]+" )?def (\w+)\((.*)\)(?: -> ([^#]*?))?(?: (threadsafe)(?: changes ([\w, ]+))?)?\s*(?:#.*)?$')
NUMBER = re.compile(r"(?:int|float|bool|[iu](?:8|16|32|64)|f32|f64)$")
bad, said, seen = [], defaultdict(dict), 0
for p in sorted(STD.rglob("*.cyp")):
    name = p.relative_to(STD).as_posix()
    for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
        if not line.startswith("extern"): continue
        where, m = f"std/{name}:{n}", LINE.match(line)
        seen += 1
        if not m: bad.append(f"{where}: this test does not understand the declaration"); continue
        header, f, inside, result, word, changes = m.groups()
        params = [x.strip().split(":") for x in re.split(r",(?![^\[]*\])", inside) if x.strip()]
        names, types = [x[0].strip() for x in params], [x[1].strip() if len(x) > 1 else "" for x in params] + ([result.strip()] if result else [])
        changed = [c.strip() for c in (changes or "").split(",") if c.strip()]
        bad += [f"{where}: 'changes {c}', but {f} has no parameter with this name" for c in changed if c not in names]
        calculates = header == "math.h" and all(NUMBER.match(t) for t in types) and not re.search(r"gamma", f)
        known = any(f == k or k.endswith("_") and f.startswith(k) for k in REFUSED.get(name, "").split())
        if not word and not calculates and not known: bad.append(f"{where}: {f} says nothing about threads; look at its C code")
        if not calculates: said[f][bool(word), tuple(names.index(c) for c in changed if c in names)] = where
bad += [f"{f} says different things: " + ", ".join(v.values()) for f, v in said.items() if len(v) > 1]
print("\n".join(bad) if bad else f"{seen} declarations of C functions, all of them say what they do to threads")
sys.exit(bool(bad))
