import subprocess
from subprocess import CalledProcessError

extern def cys_platform() -> str
extern def cys_getenv(name: str) -> str?
extern def cys_cwd() -> str
extern def cys_tempdir() -> str
WIN = cys_platform() == "windows"

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"

test "run":
    cmd = ["cmd.exe", "/c", "echo", "hello"] if WIN else ["echo", "hello"]
    r = subprocess.run(cmd, capture_output=True, text=True)
    assert r.returncode == 0 and r.stdout == "hello\n" and r.stderr == "" and r.args == cmd
    assert subprocess.check_output(cmd, text=True) == "hello\n" and subprocess.check_output(["sort"], input="b\na\n", text=True).strip() == "a\nb"
    assert subprocess.check_output(cmd) == (b"hello\r\n" if WIN else b"hello\n")
    assert fails(lambda: print(subprocess.run(["no-such-program-x"]))) == "FileNotFoundError: [Errno 2] No such file or directory: 'no-such-program-x'"
    assert fails(lambda: print(subprocess.run([]))).startswith("ValueError")

test "shell":
    assert subprocess.getoutput("echo \"a b\" && echo c").replace("\"", "").replace(" \n", "\n") == "a b\nc"
    assert subprocess.shell("echo one| sort").stdout.strip() == "one" and subprocess.getstatusoutput("exit 7") == (7, "")
    r = subprocess.shell("echo err 1>&2")
    assert r.stdout == "" and r.stderr.strip() == "err"
    assert subprocess.getoutput("echo %OS%" if WIN else "echo $HOME") == (cys_getenv("OS" if WIN else "HOME") ?? "")
    assert subprocess.getoutput("echo 100%") == "100%"

test "exit codes":
    try:
        subprocess.shell("echo out && exit 3", check=True)
        assert False
    except CalledProcessError as e:
        assert e.returncode == 3 and e.stdout.strip() == "out" and str(e) == "Command 'echo out && exit 3' returned non-zero exit status 3."
    assert subprocess.call(["cmd.exe", "/c", "exit 4"] if WIN else ["sh", "-c", "exit 4"]) == 4

test "cwd and env":
    here = cys_cwd()
    show = "cd" if WIN else "pwd"
    assert subprocess.shell(show, cwd=cys_tempdir()).stdout.strip() != here and cys_cwd() == here
    env = {"CYPRA_ONLY": "1", "PATH": cys_getenv("PATH") ?? "", "SystemRoot": cys_getenv("SystemRoot") ?? ""}
    r = subprocess.run(["cmd.exe", "/c", "set"] if WIN else ["env"], env=env, capture_output=True, text=True)
    assert "CYPRA_ONLY=1" in r.stdout and "HOME" not in r.stdout and "USERNAME" not in r.stdout
    assert cys_getenv("CYPRA_ONLY") is None and (cys_getenv("USERNAME" if WIN else "HOME") ?? "") != ""
