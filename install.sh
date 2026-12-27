#!/bin/sh
# Installs Cypra for the current user on Linux (x86-64). No root rights.
#
#   curl -fsSL https://raw.githubusercontent.com/6bjjjj/cypra/main/install.sh | sh
#
# The same line updates it. To uninstall:
#
#   curl -fsSL https://raw.githubusercontent.com/6bjjjj/cypra/main/install.sh | sh -s -- --uninstall
#
# Options: --uninstall, --no-path, --no-vscode, --dir FOLDER. As environment variables: CYPRA_UNINSTALL=1, CYPRA_NO_PATH=1, CYPRA_NO_VSCODE=1,
# CYPRA_INSTALL_DIR. CYPRA_BASE: where the files of the release are, an https address or a folder.
set -eu

page=https://github.com/6bjjjj/cypra
mark='# added by the installer of Cypra'

say() { printf '%s\n' "$*"; }
fail() { printf '\nCypra: %s\n' "$*" >&2; say "Questions and faults: $page/issues" >&2; exit 1; }
have() { command -v "$1" > /dev/null 2>&1; }

# A question to the person at the terminal: the standard input may be this script. Without a terminal the answer is no.
ask() {
  (: < /dev/tty > /dev/tty) 2> /dev/null || return 1
  printf '%s [Y/n] ' "$1" > /dev/tty
  read -r answer < /dev/tty || return 1
  case $answer in '' | [yY]*) return 0 ;; *) return 1 ;; esac
}

# ------------------------------------------------------------------ files of the release

no_file() { fail "Cannot get $1 from $base
Is this computer online? The files of the release are at $page/releases"; }

fetch() { # NAME: into the temporary folder
  case $base in
    https://* | http://127.0.0.1[:/]* | http://localhost[:/]*)
      if have curl; then curl -fsSL -o "$temp/$1" "$base/$1" || no_file "$1"
      elif have wget; then wget -q -O "$temp/$1" "$base/$1" || no_file "$1"
      else fail "This needs curl or wget to download the program."; fi ;;
    http://*) fail "The address must begin with https: $base" ;;
    *) cp "$base/$1" "$temp/$1" || no_file "$1" ;;
  esac
}

fetch_checked() { # NAME: only when it is the file that the release lists
  want=$(awk -v n="$1" '$2 == n || $2 == "*" n { print $1 }' "$temp/SHA256SUMS")
  [ -n "$want" ] || fail "SHA256SUMS of the release does not name $1"
  fetch "$1"
  if have sha256sum; then got=$(sha256sum "$temp/$1"); elif have shasum; then got=$(shasum -a 256 "$temp/$1"); else fail "This needs sha256sum to check the download."; fi
  got=${got%% *}
  [ "$got" = "$want" ] || fail "$1 is damaged or was changed: its SHA-256 is $got, the release says $want. Nothing was installed from it."
}

# ------------------------------------------------------------------ PATH

in_path() { case ":${PATH:-}:" in *":$1:"*) return 0 ;; *) return 1 ;; esac; }

startup_file() { # the file that new terminals of the user read
  case ${SHELL##*/} in
    bash) say "$HOME/.bashrc" ;;
    zsh) say "${ZDOTDIR:-$HOME}/.zshrc" ;;
    fish) say "${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/cypra.fish" ;;
    *) say "$HOME/.profile" ;;
  esac
}

add_to_path() {
  file=$(startup_file)
  if [ -f "$file" ] && grep -qF "$mark" "$file"; then return; fi
  mkdir -p "$(dirname "$file")"
  case $file in
    *.fish) say "fish_add_path \"$dir\"  $mark" >> "$file" ;;
    *)
      if [ -s "$file" ] && [ -n "$(tail -c 1 "$file")" ]; then say >> "$file"; fi       # the last line had no end
      say "export PATH=\"$dir:\$PATH\"  $mark" >> "$file" ;;
  esac
  say "  added to your PATH in $file"
}

remove_from_path() {
  for file in "$HOME/.bashrc" "${ZDOTDIR:-$HOME}/.zshrc" "$HOME/.profile" "${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/cypra.fish"; do
    if [ -f "$file" ] && grep -qF "$mark" "$file"; then
      grep -vF "$mark" "$file" > "$temp/startup" || :      # status 1: nothing is left
      cat "$temp/startup" > "$file"                        # the file stays the same one, with its rights and links
      case $file in *.fish) [ -s "$file" ] || rm -f "$file" ;; esac
      say "  removed from your PATH in $file"
    fi
  done
}

# ------------------------------------------------------------------ GCC

find_gcc() { # prints the first line of its version; without GCC, that of a Clang that can take its place
  if [ -n "${CYPRA_CC:-}" ]; then say "CYPRA_CC = $CYPRA_CC"; return 0; fi
  for c in gcc clang; do
    have $c || continue
    case $($c -dumpmachine 2> /dev/null) in x86_64*) ;; *) continue ;; esac
    version=$($c --version 2> /dev/null | head -n 1)
    case $version in
      *clang*)
        number=$(say "$version" | sed 's/.*version \([0-9]*\).*/\1/')
        case $number in '' | *[!0-9]*) continue ;; esac
        [ "$number" -ge 16 ] || continue ;;
    esac
    say "$version"
    return 0
  done
  return 1
}

gcc_command() { # how this system installs it
  if [ "$(id -u)" = 0 ]; then s=; else s='sudo '; fi
  if have apt-get; then say "${s}apt-get update && ${s}apt-get install gcc libc6-dev"
  elif have dnf; then say "${s}dnf install gcc"
  elif have pacman; then say "${s}pacman -S gcc"
  elif have zypper; then say "${s}zypper install gcc"
  fi
}

# ------------------------------------------------------------------ the two jobs

install_cypra() {
  [ "$(uname -s)" = Linux ] || fail "This script is for Linux. For Windows there is install.ps1; for other systems see $page#build-from-source"
  case $(uname -m) in x86_64 | amd64) ;; *) fail "This computer has a $(uname -m) processor. Cypra runs on 64-bit Intel and AMD processors (x86-64) only." ;; esac
  say "Installing Cypra for you. No root rights are needed."
  say "  program  $dir/cypra"
  say "  GCC      Cypra needs it, or Clang 16, to compile programs. If both are missing, you are asked."
  [ -n "$no_vscode" ] || say "  VS Code  gets the Cypra extension, if VS Code is there"
  say ""
  say "Downloading ..."
  fetch SHA256SUMS
  fetch_checked cypra-linux-x86_64.tar.gz
  mkdir "$temp/new"
  tar -xzf "$temp/cypra-linux-x86_64.tar.gz" -C "$temp/new" || fail "Cannot unpack the program. Is there enough room in $temp?"
  version=$("$temp/new/cypra" version) || fail "The downloaded program does not start here."

  mkdir -p "$dir" "$papers" || fail "Cannot make the folder $dir"
  cp "$temp/new/cypra" "$dir/.cypra-new-$$" && chmod 755 "$dir/.cypra-new-$$" && mv -f "$dir/.cypra-new-$$" "$dir/cypra" || fail "Cannot write into $dir"
  cp "$temp/new/LICENSE" "$temp/new/NOTICE" "$papers/"
  say "  $version is in $dir"
  if ! in_path "$dir"; then
    new_path=1
    [ -n "$no_path" ] || add_to_path
    PATH=$dir:${PATH:-}; export PATH
  fi
  first=$(command -v cypra)
  [ "$first" = "$dir/cypra" ] || say "  Another cypra comes first in your PATH: $first"

  if ! gcc=$(find_gcc); then
    how=$(gcc_command)
    say ""
    if [ -z "$how" ]; then say "GCC is missing. Install it with the package manager of your system."
    elif ask "GCC is missing. Install it now with '$how'?"; then
      eval "$how" < /dev/tty || say "  That did not work."
      gcc=$(find_gcc) || gcc=
    fi
  fi
  if [ -n "$gcc" ]; then
    say "  C compiler: $gcc"
    say "Preparing the runtime and compiling a first program (once, up to a minute) ..."
    "$dir/cypra" prepare < /dev/null > "$temp/log" 2>&1 || { cat "$temp/log" >&2; fail "Cypra is installed, but this C compiler cannot build its runtime. It is tested with GCC 13 and Clang 16."; }
    say 'print("Hello from Cypra", sum(i * i for i in range(10)))' > "$temp/hello.cyp"
    hello=$("$dir/cypra" run "$temp/hello.cyp" 2>&1 < /dev/null) || fail "Cypra is installed, but the first program failed: $hello"
    [ "$hello" = "Hello from Cypra 285" ] || fail "Cypra is installed, but the first program printed something else: $hello"
    say "  it printed: $hello"
  fi

  if [ -z "$no_vscode" ]; then
    if have code; then
      if ! (fetch_checked cypra-vscode.vsix); then say "The extension was not installed in VS Code."
      elif code --install-extension "$temp/cypra-vscode.vsix" --force < /dev/null > "$temp/log" 2>&1; then say "The Cypra extension is in VS Code. If VS Code is open, restart it."
      else say "The extension was not installed in VS Code:"; cat "$temp/log"; fi
    else say "VS Code was not found. For later: run this script again, or install cypra-vscode.vsix from $page/releases"; fi
  fi

  say ""
  if [ -n "$gcc" ]; then say "Done. Write a program into hello.cyp, then: cypra run hello.cyp"
  else
    say "Cypra is installed, but it cannot compile programs before GCC is there${how:+:}"
    [ -z "$how" ] || say "  $how"
    say "Then try: cypra prepare"
  fi
  if [ -n "$new_path" ]; then
    if [ -n "$no_path" ]; then say "Your PATH was not changed: $dir"; else say "This terminal does not know the new PATH: open a new one."; fi
  fi
  say "Learn Cypra: $page/blob/main/docs/TUTORIAL.md"
}

uninstall_cypra() {
  say "Uninstalling Cypra from $dir"
  if [ -f "$dir/cypra" ]; then rm -f "$dir/cypra"; say "  the program is gone"; else say "  there is no $dir/cypra"; fi
  rm -f "$papers/LICENSE" "$papers/NOTICE"
  rmdir "$papers" 2> /dev/null || :
  [ -n "$no_path" ] || remove_from_path
  if [ -z "${CYPRA_CACHE:-}" ] && [ -d "$HOME/.cypra/cache" ]; then      # only what the compiler keeps there itself
    rm -rf "$HOME/.cypra/cache"
    rmdir "$HOME/.cypra" 2> /dev/null || :
    say "  removed the cache $HOME/.cypra/cache"
  fi
  if [ -z "$no_vscode" ] && have code && code --uninstall-extension cypra.cypra < /dev/null > /dev/null 2>&1; then say "  removed the extension from VS Code"; fi
  say "Done. GCC and your own programs were not touched."
}

main() {
  [ -n "${HOME:-}" ] || fail "HOME is not set."
  dir=${CYPRA_INSTALL_DIR:-$HOME/.local/bin}
  uninstall=${CYPRA_UNINSTALL:-} no_path=${CYPRA_NO_PATH:-} no_vscode=${CYPRA_NO_VSCODE:-} new_path='' how='' gcc=''
  while [ $# -gt 0 ]; do
    case $1 in
      --uninstall) uninstall=1 ;;
      --no-path) no_path=1 ;;
      --no-vscode) no_vscode=1 ;;
      --dir) [ $# -gt 1 ] || fail "--dir needs a folder"; dir=$2; shift ;;
      *) fail "unknown option $1 (there are --uninstall, --no-path, --no-vscode and --dir FOLDER)" ;;
    esac
    shift
  done
  case $dir in /*) ;; *) dir=$(pwd)/$dir ;; esac
  dir=${dir%/}
  case $dir in *[\"\$\`\\:]*) fail "The folder $dir cannot stand in a PATH." ;; esac
  papers=${XDG_DATA_HOME:-$HOME/.local/share}/cypra
  base=${CYPRA_BASE:-$page/releases/latest/download}
  base=${base%/}
  temp=$(mktemp -d) || fail "Cannot make a temporary folder."
  trap 'rm -rf "$temp"' EXIT
  trap 'exit 130' INT TERM HUP
  if [ -n "$uninstall" ]; then uninstall_cypra; else install_cypra; fi
}

main "$@"       # the last line: a download that breaks off runs nothing
