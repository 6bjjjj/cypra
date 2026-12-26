#!/usr/bin/env python3
"""Tests of install.ps1 (on Windows) and install.sh (on Linux) with a release made here. Usage: python tests/tools/install_test.py PROGRAM [-k part of a name]

PROGRAM is the cypra program of this system as it would be published. Everything happens below a temporary folder that stands for the home of a new user: neither the PATH in the
registry, nor the home, nor the VS Code of the person who runs the tests is touched. Nothing is downloaded from the network. GCC has to be there."""
import functools, hashlib, http.server, os, pathlib, shutil, subprocess, sys, tempfile, threading, time

ROOT = pathlib.Path(__file__).resolve().parents[2]; sys.path.insert(0, str(ROOT / "tools"))
import release

sys.stdout.reconfigure(encoding="utf-8", errors="replace"); WIN = os.name == "nt"; ARGS = sys.argv[1:]; PART = ARGS.pop(ARGS.index("-k") + 1) if "-k" in ARGS else ""; ARGS = [a for a in ARGS if a != "-k"]
if not ARGS: sys.exit(__doc__)
PROGRAM = pathlib.Path(ARGS[0]).resolve(); ARCHIVE = "cypra-windows-x86_64.zip" if WIN else "cypra-linux-x86_64.tar.gz"; failures = 0
POWERSHELL = pathlib.Path(os.environ.get("SystemRoot", "")) / "System32/WindowsPowerShell/v1.0/powershell.exe"; EXE = "cypra.exe" if WIN else "cypra"
GCC = pathlib.Path(shutil.which("gcc") or sys.exit("this test needs gcc")).parent


def expect(what, ok, got=""):
    global failures
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else "\n     got: " + str(got).replace("\n", "\n          "))); failures += not ok


def make_release(folder):
    papers = [(n, release.text(ROOT / n)) for n in ("LICENSE", "NOTICE")]; data = PROGRAM.read_bytes()
    made = {ARCHIVE: release.zipped([("cypra.exe", release.windows(data)), *papers]) if WIN else release.tarred([("cypra", release.linux(data), 0o755), *[(n, d, 0o644) for n, d in papers]]), "cypra-vscode.vsix": release.extension()}
    folder.mkdir()
    for n, d in made.items(): (folder / n).write_bytes(d)
    (folder / "SHA256SUMS").write_text("".join(f"{hashlib.sha256(d).hexdigest()}  {n}\n" for n, d in made.items()), newline="\n")


class User:
    """A new user: a home, and a PATH with the system's own folders only"""
    def __init__(self, home, base, gcc=True, code=True):
        self.home = home; self.base = base; self.tools = home / "tools"; self.tools.mkdir(parents=True); self.dir = home / ("AppData/Local/Programs/Cypra" if WIN else ".local/bin"); self.log = home / "code.log"
        (home / "AppData/Local/Temp").mkdir(parents=True)
        system = [str(POWERSHELL.parent), str(POWERSHELL.parents[2])] if WIN else []
        if not WIN:                                             # the usual programs without gcc: links in a folder of its own
            plain = home / "bin"; plain.mkdir(); system = [str(plain)]
            for n in "sh dash bash cat cp mv rm rmdir mkdir mktemp chmod grep awk head tail tar gzip sha256sum uname id dirname curl wget env sleep".split():
                if (p := shutil.which(n)): (plain / n).symlink_to(p)
            if gcc: system = [*os.environ["PATH"].split(":")]
        if WIN and gcc: system.append(str(GCC))
        if code:                                                # stands for VS Code: writes down what it is told
            if WIN: (self.tools / "code.cmd").write_text(f'@echo off\r\nchcp 65001 >nul\r\necho %* >> "{self.log}"\r\n', encoding="utf-8")
            else: (self.tools / "code").write_text(f'#!/bin/sh\necho "$@" >> "{self.log}"\n', encoding="utf-8"); (self.tools / "code").chmod(0o755)
        keep = ("SystemRoot", "SystemDrive", "ComSpec", "PATHEXT", "ProgramData", "NUMBER_OF_PROCESSORS", "PROCESSOR_ARCHITECTURE", "OS", "windir")
        self.env = {k: v for k, v in os.environ.items() if k.upper() in map(str.upper, keep)} if WIN else {"LANG": "C.UTF-8", "SHELL": "/bin/bash"}
        self.env.update(PATH=os.pathsep.join([str(self.tools), *system]), CYPRA_BASE=str(base))
        if WIN: self.env.update(USERPROFILE=str(home), LOCALAPPDATA=str(home / "AppData/Local"), APPDATA=str(home / "AppData/Roaming"), TEMP=str(home / "AppData/Local/Temp"), TMP=str(home / "AppData/Local/Temp"), ProgramFiles=str(home / "none"), CYPRA_NO_PATH="1")
        else: self.env.update(HOME=str(home), TMPDIR=str(home / "AppData/Local/Temp"))
        self.exe = self.dir / EXE

    def run(self, *options, piped=False, shell="sh", **env):
        """The script as a file; piped: as `irm ... | iex` and `curl ... | sh` run it"""
        if WIN:
            script = ROOT / "install.ps1"; cmd = [str(POWERSHELL), "-NoProfile", "-ExecutionPolicy", "Bypass"]
            if piped and options: cmd += ["-Command", f"& ([scriptblock]::Create((Get-Content -Raw -LiteralPath '{script}'))) {' '.join(options)}"]
            elif piped: cmd += ["-Command", f"Get-Content -Raw -LiteralPath '{script}' | iex; 'the window is still open'; cypra version"]
            else: cmd += ["-File", str(script), *options]
            feed = None
        else: script = ROOT / "install.sh"; cmd = [shell, "-s", "--", *options] if piped else [shell, str(script), *options]; feed = script.read_text(encoding="utf-8") if piped else None
        r = subprocess.run(cmd, input=feed, stdin=None if feed else subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8", errors="replace", env={**self.env, **env}, timeout=600, cwd=self.home, **({} if WIN else {"start_new_session": True}))      # a new session: no /dev/tty
        return r.returncode, r.stdout + r.stderr

    def told_code(self): return self.log.read_text(encoding="utf-8", errors="replace") if self.log.exists() else ""


def first_time(t, base):
    u = User(t / "home", base); code, out = u.run()
    expect("installing", code == 0 and "it printed: Hello from Cypra 285" in out and "Done." in out and u.exe.is_file(), out)
    expect("the extension goes to VS Code", "--install-extension" in u.told_code() and "cypra-vscode.vsix" in u.told_code() and "--force" in u.told_code(), u.told_code())
    expect("nothing is left in the temporary folder", not list((u.home / "AppData/Local/Temp").glob("cypra-*")) and (WIN or not list((u.home / "AppData/Local/Temp").iterdir())), list((u.home / "AppData/Local/Temp").iterdir()))
    before = u.exe.stat().st_mtime_ns; startup = None if WIN else (u.home / ".bashrc").read_text(); code, out = u.run()
    expect("a second time", code == 0 and "it printed: Hello from Cypra 285" in out and [p.name for p in sorted(u.dir.iterdir())] == ((["cypra.exe", "LICENSE.txt", "NOTICE.txt"]) if WIN else ["cypra"]), (out, list(u.dir.iterdir())))
    if not WIN:
        expect("one line in .bashrc, also after two times", startup == (u.home / ".bashrc").read_text() and startup.count("installer of Cypra") == 1, startup)
        r = subprocess.run(["bash", "-ic", "command -v cypra"], capture_output=True, text=True, env=u.env); expect("a new terminal finds cypra", r.stdout.strip() == str(u.exe), r)
    mine = u.home / "mine.cyp"; mine.write_text("print(1)\n"); code, out = u.run("-Uninstall" if WIN else "--uninstall")
    expect("uninstalling", code == 0 and not u.exe.exists() and not (u.home / ".cypra").exists() and "--uninstall-extension cypra.cypra" in u.told_code() and mine.exists(), (code, out))
    expect("no folder is left", not u.dir.exists() if WIN else not any(u.dir.iterdir()) and not (u.home / ".local/share/cypra").exists(), out)
    if not WIN: expect(".bashrc is as before", (u.home / ".bashrc").read_text() == "", (u.home / ".bashrc").read_text())
    code, out = u.run("-Uninstall" if WIN else "--uninstall"); expect("uninstalling when nothing is there", code == 0 and "there is no" in out, out)


def as_one_line(t, base):
    web = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(type("Quiet", (http.server.SimpleHTTPRequestHandler,), {"log_message": lambda *a: None}), directory=str(base))); threading.Thread(target=web.serve_forever, daemon=True).start()
    address = f"http://127.0.0.1:{web.server_port}"; u = User(t / "home", address)
    code, out = u.run(piped=True); expect("as one line, over http", code == 0 and "it printed: Hello from Cypra 285" in out and (not WIN or "the window is still open\ncypra " in out.replace("\r", "")), out)
    code, out = u.run("-Uninstall" if WIN else "--uninstall", piped=True); expect("uninstalling as one line", code == 0 and not u.exe.exists() and "Uninstalling" in out, out)
    code, out = u.run(piped=True, CYPRA_UNINSTALL="1"); expect("CYPRA_UNINSTALL=1", "Uninstalling" in out and "Installing" not in out, out)
    code, out = u.run(CYPRA_BASE=address + "/missing"); expect("a file that is not there", code == 1 and "Cannot get SHA256SUMS" in out and not u.exe.exists(), out)
    code, out = u.run(CYPRA_BASE="http://example.com/x"); expect("no http without s", code == 1 and "must begin with https" in out, out)
    if not WIN:
        for one in ("curl", "wget"):
            if not shutil.which(one): print(f"left out: {one} is not here"); continue
            (u.home / "bin" / {"curl": "wget", "wget": "curl"}[one]).unlink(missing_ok=True); code, out = u.run(PATH=f"{u.tools}:{u.home / 'bin'}", CYPRA_NO_PATH="1"); expect(f"with {one} alone", code == 0 and u.exe.exists(), out); u.exe.unlink(missing_ok=True)
            if (p := shutil.which({"curl": "wget", "wget": "curl"}[one])): (u.home / "bin" / {"curl": "wget", "wget": "curl"}[one]).symlink_to(p)
    web.shutdown()


def damaged(t, base):
    u = User(t / "home", t / "bad"); shutil.copytree(base, t / "bad"); a = t / "bad" / ARCHIVE; d = bytearray(a.read_bytes()); d[len(d) // 2] ^= 1; a.write_bytes(d)
    code, out = u.run(); expect("a damaged program is refused", code == 1 and "is damaged or was changed" in out and not u.exe.exists(), out)
    s = t / "bad/SHA256SUMS"; s.write_text(s.read_text().replace(ARCHIVE, "another"), newline="\n"); code, out = u.run(); expect("a program that the release does not name is refused", code == 1 and "does not name" in out and not u.exe.exists(), out)
    shutil.rmtree(t / "bad"); shutil.copytree(base, t / "bad"); (t / "bad/cypra-vscode.vsix").write_bytes(b"x"); code, out = u.run()
    expect("a damaged extension is refused", "is damaged or was changed" in out and "--install-extension" not in u.told_code() and code == 0, out)
    code, out = u.run(CYPRA_BASE=str(base)); expect("a good one afterwards", code == 0 and u.exe.exists(), out)
    good = u.exe.read_bytes(); shutil.rmtree(t / "bad"); shutil.copytree(base, t / "bad"); (t / "bad" / ARCHIVE).write_bytes(b"x"); code, out = u.run(); expect("a damaged update leaves the old program", code == 1 and u.exe.read_bytes() == good, out)


def strange_names(t, base):
    names = ["Zoë Müller", "a b", "علي"] + ([] if WIN else ["it's"])
    for n in names:
        u = User(t / n, base); code, out = u.run()
        expect(f"a home called {ascii(n)}", code == 0 and "it printed: Hello from Cypra 285" in out, out)
        code, out = u.run("-Uninstall" if WIN else "--uninstall"); expect(f"uninstalling there", code == 0 and not u.exe.exists(), out)
    u = User(t / "other", base); d = t / "my programs/ü [x]"; code, out = u.run(*(["-Dir", str(d)] if WIN else ["--dir", str(d)])); expect("another folder with spaces and brackets", code == 0 and (d / EXE).is_file(), out)


def without_gcc(t, base):
    u = User(t / "home", base, gcc=False); code, out = u.run()
    expect("without GCC: installed, and the way to get it", code == 0 and u.exe.exists() and "GCC is missing" in out and "cannot compile programs before GCC is there" in out and "Hello from Cypra" not in out, out)
    if WIN:
        (u.tools / "winget.cmd").write_text(f'@echo off\r\necho %* >> "{u.home / "winget.log"}"\r\n', encoding="utf-8"); code, out = u.run()
        expect("nobody is there to answer: winget is not started", code == 0 and not (u.home / "winget.log").exists() and "winget install" in out, out)
        # a window of its own, where somebody says yes. The PATH in the registry of this computer, which is only read, leads to the real GCC afterwards
        log = u.home / "window.txt"; (u.home / "w.ps1").write_text(f"function Read-Host($q) {{ $q; 'y' }}\n& '{ROOT / 'install.ps1'}' *> '{log}'\n", encoding="utf-8-sig")
        subprocess.run([str(POWERSHELL), "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(u.home / "w.ps1")], env=u.env, creationflags=subprocess.CREATE_NEW_CONSOLE, startupinfo=subprocess.STARTUPINFO(dwFlags=subprocess.STARTF_USESHOWWINDOW, wShowWindow=0), timeout=600)
        out = log.read_text(encoding="utf-16", errors="replace") if log.exists() else "no window.txt"; told = (u.home / "winget.log").read_text() if (u.home / "winget.log").exists() else ""
        expect("after a yes winget is started, without agreeing to anything", told.split() == "install --exact --id BrechtSanders.WinLibs.POSIX.UCRT".split(), (told, out)); expect("GCC is found without a new window", "it printed: Hello from Cypra 285" in out, out)
        (u.tools / "gcc.cmd").write_text("@echo off\r\nif %1==-dumpmachine (echo i686-w64-mingw32) else (echo gcc 6.3.0)\r\n"); (u.tools / "winget.cmd").unlink(); code, out = u.run(); expect("GCC for 32 bits does not count", code == 0 and "cannot be used" in out and "GCC is missing" in out, out)
    else:
        for tool, words in (("apt-get", "apt-get install gcc libc6-dev"), ("dnf", "dnf install gcc"), ("pacman", "pacman -S gcc"), ("zypper", "zypper install gcc")):
            f = u.home / "bin" / tool; f.write_text(f'#!/bin/sh\necho {tool} "$@" >> "{u.home}/packages.log"\n'); f.chmod(0o755); code, out = u.run()
            expect(f"{tool}: the command is shown, not started", code == 0 and words in out and not (u.home / "packages.log").exists(), out)
            if tool == "dnf":
                (u.home / "bin/sudo").write_text('#!/bin/sh\nexec "$@"\n'); (u.home / "bin/sudo").chmod(0o755)
                import pty                                      # a terminal where somebody answers
                for answer, started in ((b"n\n", False), (b"y\n", True)):
                    pid, fd = pty.fork()
                    if not pid: os.chdir(u.home); os.execve("/bin/sh", ["sh", "-c", f"cat '{ROOT / 'install.sh'}' | sh"], u.env)
                    seen = b""; said = False
                    while True:
                        try: d = os.read(fd, 4096)
                        except OSError: break
                        if not d: break
                        seen += d
                        if b"[Y/n]" in seen and not said: os.write(fd, answer); said = True
                    os.waitpid(pid, 0); expect(f"asked at the terminal, answer {answer!r}", said and (u.home / "packages.log").exists() == started, seen.decode(errors="replace"))
                (u.home / "packages.log").unlink()
            f.unlink()


def while_it_runs(t, base):
    u = User(t / "home", base); u.run(); server = subprocess.Popen([str(u.exe), "lsp"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=u.env)
    code, out = u.run(); expect("an update while the old program is running", code == 0 and server.poll() is None and "it printed: Hello from Cypra 285" in out, out)
    if WIN:
        code, out = u.run("-Uninstall"); expect("uninstalling the new one, the old one still runs", code == 0 and not u.exe.exists() and "still running" in out, out); server.kill(); server.wait(); time.sleep(0.5)
        code, out = u.run("-Uninstall"); expect("a second time removes the rest", code == 0 and not u.dir.exists(), out)
    else: server.kill(); server.wait()


def path_in_registry(t, base):
    """The functions that change the PATH of the user, on a registry file of their own"""
    if not WIN: return
    (t / "p.ps1").write_text(r"""
$tokens = $null; $e = $null; $tree = [Management.Automation.Language.Parser]::ParseFile('SCRIPT', [ref]$tokens, [ref]$e)
foreach ($f in $tree.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $true)) { if ('Test-SameFolder', 'Add-Folder', 'Remove-Folder', 'Read-Path', 'Write-Path' -contains $f.Name) { Invoke-Expression $f.Extent.Text } }
Add-Type -TypeDefinition 'public static class H { [System.Runtime.InteropServices.DllImport("advapi32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern int RegLoadAppKey(string f, out Microsoft.Win32.SafeHandles.SafeRegistryHandle k, int sam, int o, int r); }'
$h = $null; $r = [H]::RegLoadAppKey('HIVE', [ref]$h, 0xF003F, 0, 0); if ($r) { "no registry file: $r"; exit 1 }
$k = [Microsoft.Win32.RegistryKey]::FromHandle($h); $d = 'D:\home\me\Programs\Cypra'
function Show { "[$(Read-Path $k)] $(if ($k.GetValueNames() -contains 'Path') { $k.GetValueKind('Path') })" }
Write-Path $k (Add-Folder (Read-Path $k) $d); Show
$k.SetValue('Path', '%USERPROFILE%\bin;C:\a b;;C:\c\', 'ExpandString'); Write-Path $k (Add-Folder (Read-Path $k) $d); Show
Write-Path $k (Add-Folder (Read-Path $k) ($d.ToUpper() + '\')); Show
Write-Path $k (Remove-Folder (Read-Path $k) $d); Show
$k.SetValue('Path', 'C:\x;', 'String'); Write-Path $k (Add-Folder (Read-Path $k) $d); Show
$k.SetValue('Path', "$env:USERPROFILE\bin;C:\x", 'String'); Add-Folder (Read-Path $k) '%USERPROFILE%\bin'
Remove-Folder 'C:\Cypra2;C:\Cypra;C:\Cypra\sub' 'C:\Cypra'
$k.Dispose()
""".replace("SCRIPT", str(ROOT / "install.ps1")).replace("HIVE", str(t / "hive")), encoding="utf-8-sig")
    r = subprocess.run([str(POWERSHELL), "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(t / "p.ps1")], capture_output=True, text=True, env={**os.environ, "USERPROFILE": r"D:\home\me"}); d = r"D:\home\me\Programs\Cypra"
    want = [f"[{d}] ExpandString", rf"[%USERPROFILE%\bin;C:\a b;;C:\c\;{d}] ExpandString", rf"[%USERPROFILE%\bin;C:\a b;;C:\c\;{d}] ExpandString", r"[%USERPROFILE%\bin;C:\a b;;C:\c\] ExpandString", rf"[C:\x;{d}] String", r"D:\home\me\bin;C:\x", r"C:\Cypra2;C:\Cypra\sub"]
    expect("the PATH in the registry: added once, names in it stay, removed again", r.stdout.splitlines() == want, r.stdout + r.stderr)


def other_computers(t, base):
    script = (ROOT / ("install.ps1" if WIN else "install.sh")).read_text(encoding="utf-8"); u = User(t / "home", base)
    if WIN:
        assert script.count("$machine -ne 'AMD64'") == 1; (t / "arm.ps1").write_text(script.replace("if ($machine -ne 'AMD64')", "$machine = 'ARM64'; if ($machine -ne 'AMD64')"), encoding="utf-8"); cmd = [str(POWERSHELL), "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(t / "arm.ps1")]
        r = subprocess.run(cmd, capture_output=True, text=True, env=u.env, stdin=subprocess.DEVNULL); expect("ARM is refused", r.returncode == 1 and "Windows for ARM64" in r.stdout and not u.exe.exists(), r)
        small = pathlib.Path(os.environ["SystemRoot"]) / "SysWOW64/WindowsPowerShell/v1.0/powershell.exe"
        if small.exists(): r = subprocess.run([str(small), *cmd[1:-1], str(ROOT / "install.ps1")], capture_output=True, text=True, env=u.env, stdin=subprocess.DEVNULL); expect("a PowerShell of 32 bits on a Windows of 64", r.returncode == 0 and "it printed: Hello from Cypra 285" in r.stdout, r)
    else:
        for name, words in ((("-m", "aarch64"), "aarch64 processor"), (("-s", "Darwin"), "for Linux")):
            f = u.tools / "uname"; f.write_text(f'#!/bin/sh\n[ "$1" = {name[0]} ] && echo {name[1]} || exec {shutil.which("uname")} "$@"\n'); f.chmod(0o755); code, out = u.run(); expect(f"{name[1]} is refused", code == 1 and words in out and not u.exe.exists(), out)
        (u.tools / "uname").unlink()
        if shutil.which("dash"): code, out = u.run(shell="dash", piped=True); expect("with dash", code == 0 and "it printed: Hello from Cypra 285" in out, out)
        for sh, file in (("/usr/bin/zsh", ".zshrc"), ("/usr/bin/fish", ".config/fish/conf.d/cypra.fish"), ("/bin/sh", ".profile")):
            code, out = u.run(SHELL=sh); f = u.home / file; expect(f"the PATH for {sh}", code == 0 and f.exists() and str(u.dir) in f.read_text(), out)
        (u.home / ".profile").write_text("umask 022"); (u.home / ".zshrc").unlink(); u.run(SHELL="/bin/sh"); u.run("--uninstall"); expect("other lines of the file stay", (u.home / ".profile").read_text() == "umask 022\n" and not (u.home / ".config/fish/conf.d/cypra.fish").exists(), (u.home / ".profile").read_text())
        code, out = u.run("--nothing"); expect("an unknown option", code == 1 and "unknown option" in out, out)


with tempfile.TemporaryDirectory(prefix="cypra install ", ignore_cleanup_errors=True) as t:
    t = pathlib.Path(t).resolve(); make_release(t / "release")
    for test in (first_time, as_one_line, damaged, strange_names, without_gcc, while_it_runs, path_in_registry, other_computers):
        if PART in test.__name__: (t / test.__name__).mkdir(); test(t / test.__name__, t / "release")
print("all passed" if not failures else f"{failures} failed"); sys.exit(failures > 0)
