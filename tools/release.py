#!/usr/bin/env python3
"""Makes the files of a release, which install.ps1 and install.sh download. Needs only Python.

    python tools/release.py --windows cypra.exe --linux cypra [--out build/release]

  cypra-windows-x86_64.zip    cypra.exe, LICENSE, NOTICE
  cypra-linux-x86_64.tar.gz   cypra, LICENSE, NOTICE
  cypra-vscode.vsix           the extension for VS Code, from tools/vscode
  SHA256SUMS                  their check sums

The Linux program has to be linked statically (target x86_64-unknown-linux-musl), so that it runs on every distribution. The same input gives the same files.
Upload all four to a release of GitHub that is not a "pre-release": the installers take the one that GitHub calls the latest."""
import argparse, gzip, hashlib, io, json, pathlib, re, struct, sys, tarfile, zipfile
from xml.sax.saxutils import escape, quoteattr

ROOT = pathlib.Path(__file__).resolve().parents[1]
WHEN = (2026, 1, 1, 0, 0, 0)            # of every file in the archives


def zipped(files):
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name, data in files:
            i = zipfile.ZipInfo(name, WHEN); i.compress_type = zipfile.ZIP_DEFLATED; i.external_attr = 0o644 << 16; i.create_system = 3
            z.writestr(i, data)
    return out.getvalue()


def tarred(files):
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w", format=tarfile.USTAR_FORMAT) as t:
        for name, data, mode in files:
            i = tarfile.TarInfo(name); i.size = len(data); i.mode = mode; i.mtime = 1767225600
            t.addfile(i, io.BytesIO(data))
    return gzip.compress(out.getvalue(), 9, mtime=0)


def text(path):
    return path.read_bytes().replace(b"\r\n", b"\n")


def extension():
    """A .vsix is a zip with the extension in extension/, a manifest and a list of types."""
    folder = ROOT / "tools/vscode"; p = json.loads((folder / "package.json").read_text(encoding="utf-8"))
    files = [(f"extension/{f.relative_to(folder).as_posix()}", text(f)) for f in sorted(folder.rglob("*")) if f.is_file() and not f.name.startswith(".")]
    files.append(("extension/LICENSE.txt", text(ROOT / "LICENSE")))
    prop = lambda k, v: f"      <Property Id={quoteattr(k)} Value={quoteattr(v)} />\n"
    asset = lambda k, v: f"    <Asset Type={quoteattr(k)} Path={quoteattr('extension/' + v)} Addressable=\"true\" />\n"
    code, repo = "Microsoft.VisualStudio.Code.", p["repository"]["url"]
    manifest = f"""<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011" xmlns:d="http://schemas.microsoft.com/developer/vsx-schema-design/2011">
  <Metadata>
    <Identity Language="en-US" Id={quoteattr(p["name"])} Version={quoteattr(p["version"])} Publisher={quoteattr(p["publisher"])} />
    <DisplayName>{escape(p["displayName"])}</DisplayName>
    <Description xml:space="preserve">{escape(p["description"])}</Description>
    <Tags>{escape(",".join([*p["keywords"], "__ext_cyp"]))}</Tags>
    <Categories>{escape(",".join(p["categories"]))}</Categories>
    <GalleryFlags>Public</GalleryFlags>
    <Properties>
{prop(code + "Engine", p["engines"]["vscode"])}{prop(code + "ExtensionDependencies", "")}{prop(code + "ExtensionPack", "")}{prop(code + "ExtensionKind", "workspace")}{prop(code + "LocalizedLanguages", "")}\
{prop("Microsoft.VisualStudio.Services.Links.Source", repo)}{prop("Microsoft.VisualStudio.Services.Links.GitHub", repo)}{prop("Microsoft.VisualStudio.Services.Links.Support", p["bugs"]["url"])}{prop("Microsoft.VisualStudio.Services.Links.Learn", p["homepage"])}\
{prop("Microsoft.VisualStudio.Services.GitHubFlavoredMarkdown", "true")}    </Properties>
    <License>extension/LICENSE.txt</License>
  </Metadata>
  <Installation>
    <InstallationTarget Id="Microsoft.VisualStudio.Code" />
  </Installation>
  <Dependencies />
  <Assets>
{asset("Microsoft.VisualStudio.Code.Manifest", "package.json")}{asset("Microsoft.VisualStudio.Services.Content.Details", "README.md")}{asset("Microsoft.VisualStudio.Services.Content.License", "LICENSE.txt")}  </Assets>
</PackageManifest>
"""
    kinds = {".json": "application/json", ".js": "application/javascript", ".md": "text/markdown", ".txt": "text/plain", ".vsixmanifest": "text/xml"}
    unknown = {pathlib.PurePosixPath(n).suffix for n, _ in files} - kinds.keys()
    if unknown: sys.exit(f"release.py: no type for files with the ending {', '.join(sorted(unknown))}")
    types = '<?xml version="1.0" encoding="utf-8"?>\n<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' + "".join(f'<Default Extension="{k}" ContentType="{v}" />' for k, v in kinds.items()) + "</Types>\n"
    return zipped([("[Content_Types].xml", types.encode()), ("extension.vsixmanifest", manifest.encode()), *files])


def windows(data):
    """Only what every Windows has: no vcruntime140.dll, which comes with Visual C++."""
    if data[:2] != b"MZ" or struct.unpack_from("<H", data, struct.unpack_from("<I", data, 0x3C)[0] + 4)[0] != 0x8664: sys.exit("release.py: --windows is not a program for Windows on x86-64")
    if re.search(rb"vcruntime\d+\.dll", data, re.I): sys.exit("release.py: the Windows program needs vcruntime140.dll, which a fresh Windows does not have. Build it with compiler/.cargo/config.toml")
    return data


def linux(data):
    if data[:5] != b"\x7fELF\x02" or struct.unpack_from("<H", data, 18)[0] != 62: sys.exit("release.py: --linux is not a program for Linux on x86-64")
    at, size, count = struct.unpack_from("<Q", data, 32)[0], *struct.unpack_from("<HH", data, 54)
    if any(struct.unpack_from("<I", data, at + i * size)[0] == 3 for i in range(count)): sys.exit("release.py: the Linux program is linked dynamically. Build it for x86_64-unknown-linux-musl")
    return data


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--windows", required=True, type=pathlib.Path); a.add_argument("--linux", required=True, type=pathlib.Path); a.add_argument("--out", type=pathlib.Path, default=ROOT / "build/release")
    a = a.parse_args(); papers = [(n, text(ROOT / n)) for n in ("LICENSE", "NOTICE")]
    made = {
        "cypra-windows-x86_64.zip": zipped([("cypra.exe", windows(a.windows.read_bytes())), *papers]),
        "cypra-linux-x86_64.tar.gz": tarred([("cypra", linux(a.linux.read_bytes()), 0o755), *[(n, d, 0o644) for n, d in papers]]),
        "cypra-vscode.vsix": extension(),
    }
    a.out.mkdir(parents=True, exist_ok=True)
    for n, d in made.items(): (a.out / n).write_bytes(d); print(f"{len(d) / 1e6:6.1f} MB  {n}")
    (a.out / "SHA256SUMS").write_text("".join(f"{hashlib.sha256(d).hexdigest()}  {n}\n" for n, d in made.items()), encoding="ascii", newline="\n")
    print(f"           SHA256SUMS\nin {a.out}")


if __name__ == "__main__": main()
