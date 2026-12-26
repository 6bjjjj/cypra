"""One card plays the part of many. Usage: python tests/cards.py [--cypra PATH] [--only CARD,CARD] [TEST ...]
On Linux with Mesa's software card (llvmpipe), which needs no hardware. TEST: gpu, gpu_cards, gpu_blocks, gpu_fours, gpu_rows, gpu_steps, gpu_draw, moderngl, gl2d, quality; all of them without a name.
What a card lacks is taken away by Mesa's own variables, by CYPRA_GL_MOST (std/glold.h: no version above this, no extension) and by CYPRA_GPU_LIMITS (std/gpucard.h).
The results have to be the same on all of them, and nothing may crash: what is missing is replaced, done by the processor, or explained by an error that the tests expect."""
import os, subprocess, sys, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
def mesa(v, most=True):
    e = {"MESA_GL_VERSION_OVERRIDE": f"{v // 100}.{v // 10 % 10}", "MESA_GLSL_VERSION_OVERRIDE": str(v)}
    return dict(e, CYPRA_GL_MOST=str(v)) if most else e
CARDS = {
    "all": {},                                                              # what the driver has; 4.5 here
    "careful": {"CYPRA_GPU_CAREFUL": "1"},                                   # always the texts with all tests
    "own": {"CYPRA_GPU_LIMITS": "own"},                                      # memory of its own
    "nomap": {"CYPRA_GPU_LIMITS": "nomap"},                                  # no memory that both sides see
    "small": {"CYPRA_GPU_LIMITS": "blocks=5,block=70000,group=128,sleep"},   # few and small buffers, larger groups
    "nolong": {"MESA_EXTENSION_OVERRIDE": "-GL_ARB_gpu_shader_int64"},      # no whole numbers with 64 bits
    "nodouble": {"CYPRA_GPU_LIMITS": "nodouble"},
    "room": {"CYPRA_GPU_LIMITS": "room=32768"},                              # what OpenGL promises for the memory of a group, no more
    "little": {"CYPRA_GPU_LIMITS": "room=16384"},                            # less than any card has: products and running sums do not fit
    "threads": {"CYPRA_GPU_LIMITS": "threads=128,group=64"},                 # groups that are too small for blocks
    "alone": {"CYPRA_GPU_LIMITS": "alone"},                                  # the threads of a group do not share loops
    "phone": {"CYPRA_GPU_LIMITS": "room=32768,threads=128,nodouble,blocks=8", "MESA_EXTENSION_OVERRIDE": "-GL_ARB_gpu_shader_int64 -GL_KHR_shader_subgroup"},
    "nogroups": {"MESA_EXTENSION_OVERRIDE": "-GL_KHR_shader_subgroup"},
    "440": mesa(440), "430": mesa(430), "420": mesa(420), "410": mesa(410), "330": mesa(330),
    "off": {"CYPRA_GPU": "0"},
}
args, cypra, only = sys.argv[1:], os.environ.get("CYPRA", "cypra"), list(CARDS)
if "--cypra" in args: k = args.index("--cypra"); cypra = args[k + 1]; del args[k:k + 2]
if "--only" in args: k = args.index("--only"); only = args[k + 1].split(","); del args[k:k + 2]
bad = 0
def run(what, card, cmd, extra={}, want=None):
    global bad
    t = time.time()
    try:
        r = subprocess.run([cypra, *cmd], capture_output=True, text=True, errors="replace", cwd=HERE / "std", env={**os.environ, **CARDS[card], **extra}, timeout=600)
        out, code = r.stdout + r.stderr, r.returncode
    except subprocess.TimeoutExpired as e: out, code = "no end after 600 s", 1
    fine = code == 0 and (want is None or out == want)
    bad += not fine
    lines = [l for l in out.splitlines() if l.strip() and not l.startswith("  ok") and "cannot be disabled" not in l]
    print(f"{'ok   ' if fine else 'FAIL '} {what} on {card} ({time.time() - t:.0f} s){'' if fine else ''.join(chr(10) + '        ' + l[:300] for l in lines[:40])}", flush=True)
for test in args or ["gpu", "gpu_cards", "gpu_blocks", "gpu_fours", "gpu_rows", "gpu_steps", "gpu_draw", "moderngl", "gl2d", "quality"]:
    for card in only: run(test, card, ["test", f"test_{test}.cyp"])
if not args or "gpu" in args: # the card goes away while the program runs: one error, then everything on the processor
    for card in ("all", "own", "nomap"):
        l = CARDS[card].get("CYPRA_GPU_LIMITS")
        run("a card that is lost", card, ["run", "lost_card.cyp"], {"CYPRA_GPU_LIMITS": "lose=5" + ("," + l if l else "")}, "one error, after 4 steps\nFalse True\n600.0 [2, 4, 6, 8, 10] 3.0\n")
print("all cards are fine" if not bad else f"{bad} failures")
sys.exit(bad != 0)
