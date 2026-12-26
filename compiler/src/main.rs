//! The `cypra` command.
mod ast;
mod calls;
mod cgen;
mod check;
mod diag;
mod driver;
mod effects;
mod fmt;
mod gpu;
mod bare;
mod hoist;
mod json;
mod lexer;
mod loader;
mod lsp;
mod parser;
mod repl;
mod sugar;
mod tast;
mod types;
mod values;

use driver::{explain as explain_all, *};
use std::path::{Path, PathBuf};

const USAGE: &str = "Cypra: reads like Python, compiles to C

usage:
  cypra run file.cyp [args...]     compile (cached) and run
  cypra build file.cyp [-o out]    produce a standalone executable
  cypra check file.cyp             type-check only; with --explain it says what the compiler makes of classes and loops, and why
  cypra test file.cyp              run the 'test' blocks
  cypra fmt [--check] path...      format source files (folders are searched)
  cypra repl                       interactive session
  cypra lsp                        language server for editors, on standard input and output
  cypra new name                   create a project folder
  cypra info                       what is recognised of the processor and the graphics card
  cypra prepare                    compile the runtime now and not with the first program (after installing)
  cypra version

options for run/build/test:
  --debug     no optimisation, full call stack in error reports
  --native    use every instruction of this CPU (the program may not run on others)
  --cores     run loops on all cores where the result stays the same
  --explain   the same, and say for every loop whether it does, and if not, why not (also for check)
  --emit-c    print the generated C code
  -v          show the C compiler command";

fn main() {
    std::panic::set_hook(Box::new(|p| {
        let what = p.payload().downcast_ref::<String>().cloned().or(p.payload().downcast_ref::<&str>().map(|s| s.to_string())).unwrap_or_default();
        let at = p.location().map(|l| format!(" ({}:{})", l.file().replace('\\', "/"), l.line())).unwrap_or_default();
        eprintln!("cypra: internal error: {what}{at}");
        match std::env::var_os("CYPRA_STD") {
            Some(d) => eprintln!("hint: CYPRA_STD is set. Does the library in {} belong to this compiler, cypra {}?", d.to_string_lossy(), env!("CARGO_PKG_VERSION")),
            None => eprintln!("this is a bug in Cypra"),
        }
    }));
    driver::plain_temporary_folder();
    // Deeply nested programs recurse deeply in the compiler.
    let t = std::thread::Builder::new().stack_size(512 << 20).spawn(real_main).unwrap();
    std::process::exit(t.join().unwrap_or(101));
}

fn fail(msg: impl AsRef<str>) -> i32 {
    eprintln!("{}", msg.as_ref().trim_end());
    1
}

/// What Cypra has recognised of this computer
const INFO: &str = r#"import gpu, platform
extern def cy_cpu_count() -> int
parallel for i in range(2): pass      # so that the runtime for all threads is there
name = gpu.processor()
print(f"processor: {name if name else platform.processor()}, {cy_cpu_count()} threads")
print(f"graphics:  {gpu.describe()}")
"#;

fn real_main() -> i32 {
    let mut args: Vec<String> = std::env::args().skip(1).collect();
    if args.is_empty() || matches!(args[0].as_str(), "help" | "-h" | "--help") {
        println!("{USAGE}");
        return 0;
    }
    if [".cyp", ".py"].iter().any(|e| args[0].ends_with(e)) {
        args.insert(0, "run".into());
    }
    let cmd = args.remove(0);
    match cmd.as_str() {
        "fmt" => return fmt::main(&args),
        "lsp" => return lsp::main(&args),
        "repl" => return repl::main(&args),
        _ => {}
    }
    let mut flags = Flags::default();
    let (mut out, mut emit, mut file, mut rest) = (None, false, None, vec![]);
    let mut it = args.into_iter();
    while let Some(a) = it.next() {
        if file.is_some() && cmd == "run" {
            rest.push(a);
            rest.extend(it.by_ref());
            break;
        }
        match a.as_str() {
            "--debug" | "-g" => flags.debug = true,
            "--native" => flags.native = true,
            "--fast" => flags.fast = true,
            "--cores" => flags.cores = true,
            "--explain" => (flags.cores, flags.explain) = (true, true),
            "--emit-c" => emit = true,
            "-v" | "--verbose" => flags.verbose = true,
            "-o" => out = it.next().map(PathBuf::from),
            _ if a.starts_with('-') && a != "-" => return fail(format!("cypra: unknown option '{a}'\n\n{USAGE}")),
            _ => file = Some(a),
        }
    }
    if matches!(cmd.as_str(), "version" | "--version" | "-V") {
        println!("cypra {}", env!("CARGO_PKG_VERSION"));
        return 0;
    }
    if cmd == "prepare" {
        return driver::prepare(&flags).map_or_else(|e| fail(format!("cypra: {e}")), |_| 0);
    }
    // `cypra info` is a program of its own: only a running program can ask the driver of the graphics card
    let (cmd, file) = if cmd == "info" { ("run".to_string(), Some("cypra info".to_string())) } else { (cmd, file) };
    let info = file.as_deref() == Some("cypra info");
    if !matches!(cmd.as_str(), "run" | "build" | "check" | "test" | "new") {
        return fail(format!("cypra: unknown command '{cmd}'\n\n{USAGE}"));
    }
    let Some(file) = file else { return fail(format!("cypra {cmd}: missing file name")) };
    if cmd == "new" {
        return new_project(&file);
    }
    let text = if info {
        Ok(INFO.to_string())
    } else if file == "-" {
        let mut s = String::new();
        std::io::Read::read_to_string(&mut std::io::stdin(), &mut s).map(|_| s)
    } else {
        std::fs::read_to_string(&file)
    };
    let text = match text {
        Ok(t) => t,
        Err(e) => return fail(format!("cypra: cannot read {file}: {e}")),
    };
    flags.test = cmd == "test";
    if !flags.debug && !flags.fast && !flags.native {
        // for tests, CYPRA_VERSIONS=2: a program that starts at once is made like one that is given to others; off: no function knows newer processors
        flags.wide = match std::env::var("CYPRA_VERSIONS").as_deref() {
            Ok("off") => Wide::No,
            Ok("2") => Wide::both(),
            _ if cmd == "build" => Wide::both(),
            _ => Wide::here(),
        };
    }
    let color = diag::use_color();
    if cmd == "check" {
        return match check(&file, text, true) {
            Ok(mut c) => {
                if flags.explain {
                    explain_all(&mut c).iter().for_each(|(p, text)| println!("{}:{}: {text}", diag::source_path(p.file), p.line));
                }
                println!("{file}: ok");
                0
            }
            Err(e) => fail(diag::render(&e, color)),
        };
    }
    if emit {
        return match compile(&file, text, &flags) {
            Ok(c) => {
                println!("{}", c.code);
                0
            }
            Err(e) => fail(diag::render(&e, color)),
        };
    }
    if cmd == "build" {
        let c = match compile(&file, text, &flags) {
            Ok(c) => c,
            Err(e) => return fail(diag::render(&e, color)),
        };
        let out = out.unwrap_or_else(|| PathBuf::from(Path::new(&file).file_stem().unwrap()).with_extension(std::env::consts::EXE_EXTENSION));
        let _ = std::fs::create_dir_all(cache_dir());
        let cf = cache_dir().join(format!("build-{}.c", std::process::id()));
        let src = Path::new(&file).parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."));
        if let Some(d) = out.parent().filter(|d| !d.as_os_str().is_empty() && !d.is_dir()) {
            return fail(format!("cypra: cannot write {}: the folder {} does not exist", out.display(), d.display()));
        }
        return match link(&c, &flags, &out, &cf, src) {
            Ok(()) => {
                let _ = std::fs::remove_file(&cf);
                println!("{}", out.display());
                0
            }
            Err(e) => fail(e),
        };
    }
    flags.lines = !flags.debug;
    let (exe, c) = match build_cached(&file, text, &flags) {
        Ok(x) => x,
        Err(e) => return fail(e),
    };
    // the program writes the calls that led to an uncaught error into this file
    let calls = cache_dir().join(format!("calls-{}.txt", std::process::id()));
    outlive_interrupts();
    let status = match std::process::Command::new(&exe).args(&rest).env("CYPRA_CALLS", &calls).status() {
        Ok(s) => s,
        Err(e) => return fail(format!("cypra: cannot run {}: {e}", exe.display())),
    };
    if let Ok(list) = std::fs::read_to_string(&calls) {
        let _ = std::fs::remove_file(&calls);
        let found = find_cc().ok().and_then(|(cc, _)| calls::text(&exe, &list, &c, &cc)).filter(|t| !t.is_empty());
        eprint!("{}", found.unwrap_or("hint: run it with --debug to see the calls that led here\n".into()));
    }
    exit_code(&status)
}
/// The exit code of a program; one that a signal has ended counts as in a shell.
fn exit_code(s: &std::process::ExitStatus) -> i32 {
    #[cfg(unix)]
    if let Some(n) = std::os::unix::process::ExitStatusExt::signal(s) {
        return 128 + n;
    }
    s.code().unwrap_or(1)
}
/// Ctrl+C reaches this process and the program that it runs. That one decides what happens, and may need some time for its `finally:` blocks.
fn outlive_interrupts() {
    // SAFETY: both functions of the system take a function that does nothing; a new program gets back the usual reaction
    #[cfg(windows)]
    unsafe {
        extern "system" fn stay(what: u32) -> i32 { (what < 2) as i32 }
        extern "system" {
            fn SetConsoleCtrlHandler(h: Option<extern "system" fn(u32) -> i32>, add: i32) -> i32;
        }
        SetConsoleCtrlHandler(Some(stay), 1);
    }
    #[cfg(unix)]
    unsafe {
        extern "C" fn stay(_: i32) {}
        extern "C" {
            fn signal(n: i32, f: extern "C" fn(i32)) -> usize;
        }
        signal(2, stay);
    }
}

fn new_project(name: &str) -> i32 {
    let dir = Path::new(name);
    if dir.exists() {
        return fail(format!("cypra new: '{name}' already exists"));
    }
    let main = "def greet(name: str) -> str:\n    return f\"Hello, {name}!\"\n\ntest \"greeting\":\n    assert greet(\"Cypra\") == \"Hello, Cypra!\"\n\ndef main():\n    print(greet(\"world\"))\n";
    let r = std::fs::create_dir_all(dir).and_then(|_| std::fs::write(dir.join("main.cyp"), main));
    match r {
        Ok(()) => {
            println!("created {name}/main.cyp\nrun it with: cypra run {name}/main.cyp");
            0
        }
        Err(e) => fail(format!("cypra new: {e}")),
    }
}
