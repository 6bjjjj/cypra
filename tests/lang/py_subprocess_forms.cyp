# What is captured is bytes, and text when the call says so
import subprocess, sys
from subprocess import PIPE, STDOUT, DEVNULL, Popen, check_output, CalledProcessError, TimeoutExpired
py = "python" if sys.platform == "win32" else "python3"
one = [py, "-c", "import sys; sys.stdout.buffer.write(b'a\\r\\nb\\rc\\n'); sys.stderr.buffer.write(b'e')"]
bad = [py, "-c", "import sys; sys.stdout.buffer.write(b'out\\n'); sys.stderr.buffer.write(b'err\\n'); sys.exit(3)"]
echo = [py, "-c", "import sys; d = sys.stdin.buffer.read(); sys.stdout.buffer.write(d.upper().replace(b'\\r\\n', b'\\n'))"]
r = subprocess.run(one, stdout=PIPE)
print(r.stdout, r.stderr, len(r.stdout), r.stdout.decode().split(), b"b\r" in r.stdout, r.returncode)
r = subprocess.run(one, capture_output=True)
print(r.stdout, r.stderr, r.stdout + r.stderr, r.stdout.strip(), r.stdout.splitlines())
r = subprocess.run(one, stdout=DEVNULL, stderr=DEVNULL)
print(r.stdout, r.stderr, r.stdout is None)
r = subprocess.run(one, stdout=PIPE, stderr=STDOUT)
print(sorted(r.stdout.replace(b"\r", b"")), r.stderr)
for t in [subprocess.run(one, capture_output=True, text=True), subprocess.run(one, capture_output=True, universal_newlines=True), subprocess.run(one, capture_output=True, encoding="utf-8"),
          subprocess.run(one, capture_output=True, errors="replace"), subprocess.run(one, stdout=PIPE, text=True), subprocess.run(one, capture_output=True, encoding="latin-1", text=False)]:
    print(repr(t.stdout), repr(t.stderr), t.returncode)
print(repr(check_output(one, stderr=DEVNULL)), repr(check_output(one, stderr=DEVNULL, text=True)), repr(check_output(one, stderr=DEVNULL, universal_newlines=True)))
print(check_output(echo, input=b"x\ny"), check_output(echo, input="x\ny", text=True), subprocess.run(echo, input=b"in", stdout=PIPE).stdout, subprocess.run(echo, input="in", capture_output=True, text=True).stdout)
try: check_output(bad, stderr=PIPE)
except CalledProcessError as e:
    print(e.returncode, e.output, e.stdout, e.stderr, e.output.decode().strip(), len(e.output), e.output == b"out\n" or e.output == b"out\r\n", str(e).split("]")[-1], e.cmd == bad, e.cmd[0] == py)
try: check_output(bad, stderr=PIPE, text=True)
except CalledProcessError as e:
    print(repr(e.output), e.stderr.strip(), e.output.upper(), "ut" in e.output, e.output == "out\n", f"[{e.stderr}]", e.stdout.splitlines())
try: subprocess.run(bad, check=True, stderr=DEVNULL, stdout=DEVNULL)
except CalledProcessError as e: print(e.output, e.stderr, e.output is None)
def output(cmd):
    try: return check_output(cmd, stderr=STDOUT, text=True)
    except CalledProcessError as e: return e.output
def raw(cmd):
    try: return check_output(cmd, stderr=DEVNULL)
    except CalledProcessError as e: return e.output
print(sorted(output(bad).split()), output(one).split()[0][0], raw(bad).strip(), raw(one)[:1])
p = Popen(one, stdout=PIPE, stderr=PIPE)
print(p.communicate(), p.returncode, p.stdin)
p = Popen(one, stdout=PIPE)
out, err = p.communicate()
print(out, err, out.decode().count("\n"))
q = Popen(echo, stdin=PIPE, stdout=PIPE, text=True)
print(q.communicate("two\nlines\n"), q.wait())
p = Popen(echo, stdin=PIPE, stdout=PIPE)
p.stdin.write(b"raw")
p.stdin.close()
print(p.stdout.read(), p.wait(), p.stderr)
with Popen(one, stdout=PIPE, stderr=DEVNULL) as p: print([line for line in p.stdout])
with Popen(one, stdout=PIPE, stderr=DEVNULL, text=True) as q: print([line for line in q.stdout])
with Popen(one, stdout=PIPE, stderr=DEVNULL, universal_newlines=True) as q: print(q.stdout.read().split())
if (r := subprocess.run(one, stdout=PIPE)).stdout: print("something", r)
sys.stdout.flush()
r = subprocess.run(one, stderr=PIPE)
if r.stdout: print("never", r.stdout.strip())
else: print("nothing", r.stdout, r.stderr)
flag = len(sys.argv) > 5
r = subprocess.run(one, capture_output=True, text=flag)
print(r.stdout, r.stdout.decode().split()[0], b"b" in r.stdout)
r = subprocess.run(one, capture_output=True, text=not flag)
print(repr(r.stdout), r.stdout.split()[0], "b" in r.stdout)
try: subprocess.run([py, "-c", "import time; time.sleep(30)"], timeout=0.5, capture_output=True, text=True)
except TimeoutExpired as e: print(e.timeout, str(e).split("]")[-1])
try: Popen([py, "-c", "import time; time.sleep(3)"]).wait(0.1)
except TimeoutExpired as e: print(e.timeout, e.output)
