"""Builds Cypra on a Linux machine and runs the test suite there.

usage: python tests/linux.py [--root FOLDER] [arguments of tests/run.py, or: docs]

The machine is given as an ssh command in the variable CYPRA_LINUX or in the file build/linux_host.txt, for example:  ssh -i KEY user@host
It needs GCC, Python and Rust (in ~/cypra-test/rust, or in the PATH). Everything stays in the folder ~/cypra-test of that machine; each folder
that is tested keeps its build there, so that the next run is quick."""
import hashlib, io, os, subprocess, sys, tarfile, time
from pathlib import Path
sys.stdout.reconfigure(encoding="utf-8")
HERE = Path(__file__).resolve().parent.parent
args = sys.argv[1:]
if "--help" in args or "-h" in args: sys.exit(__doc__)
ROOT = HERE
if "--root" in args: i = args.index("--root"); ROOT = Path(args[i + 1]).resolve(); del args[i:i + 2]
note = next((d / "build/linux_host.txt" for d in (HERE, *HERE.parents) if (d / "build/linux_host.txt").exists()), None)
host = os.environ.get("CYPRA_LINUX") or (note.read_text().strip() if note else "")
if not host: sys.exit(__doc__)

pack = io.BytesIO()
with tarfile.open(fileobj=pack, mode="w:gz", compresslevel=5) as tar:
    for part in ("compiler/src", "compiler/Cargo.toml", "compiler/Cargo.lock", "compiler/build.rs", "runtime", "std", "tests", "examples", "docs", "README.md", "bench/src"):
        if (ROOT / part).exists():
            tar.add(ROOT / part, part, filter=lambda t: None if t.name.endswith((".exe", ".dll", ".pyc", ".o")) or "/cache/" in t.name else t)
    # copies of the project that were made before run.py knew CYPRA_SLOTS get the present one
    old, new = ROOT / "tests/run.py", HERE / "tests/run.py"
    if hashlib.md5(old.read_bytes().replace(b"\r\n", b"\n")).hexdigest()[:8] in ("2d53fe53", "8baf9c79"): tar.add(new, "tests/run.py")
name = hashlib.sha256(ROOT.as_posix().encode()).hexdigest()[:10]
# HOME moves, because Cypra keeps its cache in ~/.cypra
full = int(all(x.startswith("-") or x.isdigit() for x in args) and not os.environ.get("CYPRA_NOW"))  # CYPRA_NOW: a run that others wait for does not queue
remote = f'''set -e
renice -n 10 $$ > /dev/null || true  # measurements on the same machine go first
top=$HOME/cypra-test; dir=$top/suite/{name}; mkdir -p $dir $top/home $dir/tree; cd $dir
alive() {{ [ "$(ps -o ppid= -p $$ | tr -d ' ')" != 1 ]; }}  # the caller may be gone while we wait
exec 9> lock; until flock -w 5 9; do alive || exit 1; done
if [ {full} = 1 ]; then  # at most two complete runs at a time: more of them only slow one another down
  exec 8> ../full1.lock; flock -n 8 || {{ exec 8> ../full2.lock; flock -n 8 || {{ echo "waiting: two complete test runs are at work"; while alive || exit 1; do exec 8> ../full1.lock; flock -w 5 8 && break; exec 8> ../full2.lock; flock -w 5 8 && break; done; }}; }}
fi
rm -rf "$top/suite/{name}/tree"; mkdir tree; tar xzf - -C tree --no-same-owner; cd tree
[ -d $top/rust ] && export RUSTUP_HOME=$top/rust/rustup CARGO_HOME=$top/rust/cargo PATH=$top/rust/cargo/bin:$PATH
export HOME=$top/home CARGO_TARGET_DIR=$dir/target CYPRA_SLOTS=$top/slots; mkdir -p $CYPRA_SLOTS
touch compiler/build.rs
nice -n 10 flock $top/build.lock cargo build --release --manifest-path compiler/Cargo.toml 2>&1 | grep -E "^error|warning: unused|Finished" -A6
set +e
if [ "$1" = docs ]; then shift; nice -n 10 python3 tests/docs.py --cypra $dir/target/release/cypra "$@"
else nice -n 10 python3 tests/run.py -j 5 --cypra $dir/target/release/cypra "$@"; fi'''
start = time.time()
quote = lambda s: "'" + s.replace("'", "'\\''") + "'"
r = subprocess.run([*host.split(), "bash -c " + quote(remote) + " cypra " + " ".join(map(quote, args))], input=pack.getvalue())
print(f"{time.time() - start:.0f} s on Linux, {len(pack.getvalue()) / 1e6:.1f} MB sent")
sys.exit(r.returncode)
