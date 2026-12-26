//! Embeds the runtime sources and the standard library into the compiler.
use std::fmt::Write;
use std::path::Path;

fn collect(dir: &Path, prefix: &str, ext: &[&str], out: &mut Vec<(String, String)>) {
    println!("cargo:rerun-if-changed={}", dir.display());
    let Ok(rd) = std::fs::read_dir(dir) else { return };
    let mut entries: Vec<_> = rd.flatten().map(|e| e.path()).collect();
    entries.sort();
    for p in entries {
        let name = p.file_name().unwrap().to_string_lossy().to_string();
        if p.is_dir() {
            collect(&p, &format!("{prefix}{name}/"), ext, out);
        } else if ext.iter().any(|e| name.ends_with(e)) {
            println!("cargo:rerun-if-changed={}", p.display());
            out.push((format!("{prefix}{name}"), p.canonicalize().unwrap().to_string_lossy().trim_start_matches(r"\\?\").to_string()));
        }
    }
}

fn main() {
    let root = Path::new(&std::env::var("CARGO_MANIFEST_DIR").unwrap()).join("..");
    let mut code = String::new();
    for (var, dir, ext) in [("RUNTIME", "runtime", &[".c", ".h"][..]), ("STD", "std", &[".cyp"][..]), ("STD_HEADERS", "std", &[".h"][..])] {
        let mut v = vec![];
        collect(&root.join(dir), "", ext, &mut v);
        writeln!(code, "pub static {var}: &[(&str, &str)] = &[").unwrap();
        for (n, p) in v {
            writeln!(code, "    ({n:?}, include_str!({p:?})),").unwrap();
        }
        code.push_str("];\n");
    }
    std::fs::write(Path::new(&std::env::var("OUT_DIR").unwrap()).join("embedded.rs"), code).unwrap();
}
