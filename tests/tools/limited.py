"""run(cmd, seconds): like subprocess.run with a time limit that also ends what the command has started. `cypra run` starts the program as a process of its own:
stopping only the compiler leaves an endless program behind, which then takes a processor for hours. Returns None when the time was over."""
import collections, os, signal, subprocess
Result = collections.namedtuple("Result", "returncode stdout stderr")
def run(cmd, seconds, **more):
    apart = {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP} if os.name == "nt" else {"start_new_session": True}
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL, encoding="utf-8", errors="replace", **apart, **more)
    try: o, e = p.communicate(timeout=seconds); return Result(p.returncode, o, e)
    except subprocess.TimeoutExpired:
        if os.name == "nt": subprocess.run(["taskkill", "/F", "/T", "/PID", str(p.pid)], capture_output=True)
        else: os.killpg(p.pid, signal.SIGKILL)
        p.communicate(); return None
if __name__ == "__main__":      # python tests/tools/limited.py: does it end the child of a child, too?
    import sys, tempfile, time
    mark = os.path.join(tempfile.gettempdir(), f"limited_{os.getpid()}"); child = f"import time\nfor i in range(100):\n    open({mark!r}, 'w').write(str(i)); time.sleep(.1)"
    assert run([sys.executable, "-c", f"import subprocess, sys; subprocess.run([sys.executable, '-c', {child!r}])"], 2) is None; a = open(mark).read(); time.sleep(1); b = open(mark).read(); os.remove(mark)
    print("ok" if a == b and int(a) > 3 else f"the child went on: {a}, {b}"); sys.exit(a != b)
