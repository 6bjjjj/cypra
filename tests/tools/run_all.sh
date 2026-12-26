#!/usr/bin/env bash
# All tests of the tools (formatter, interactive session, language server, VS Code extension) and of the page of the chess program.
# Usage: tests/tools/run_all.sh [path to cypra]     (needs python and node)
here=$(cd "$(dirname "$0")" && pwd)
CYPRA=${1:-${CYPRA:-$here/../../build/bin/cypra.exe}}
# a full path, in Windows form under Git Bash
export CYPRA=$(cd "$(dirname "$CYPRA")" && { pwd -W 2>/dev/null || pwd; })/$(basename "$CYPRA") PYTHONIOENCODING=utf-8
[ -f "$CYPRA" ] || { echo "no such file: $CYPRA"; exit 2; }
cd "$here" || exit 1
status=0
for t in "python fmt_test.py" "python repl_test.py" "python lsp_test.py" "node vscode_test.js" "node chess_page_test.mjs"; do
  echo "== $t"
  out=$($t 2>&1) || { status=1; }
  grep -v '^ok ' <<<"$out"
done
exit $status
