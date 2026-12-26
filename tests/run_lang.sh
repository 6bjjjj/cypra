#!/usr/bin/env bash
# Runs tests/lang/*.cyp in parallel. py_* files must print exactly what Python prints; others compare with their .out file.
# Usage: tests/run_lang.sh [--update] [name-filter]
cd "$(dirname "$0")/lang" || exit 1
CYPRA=${CYPRA:-../../build/bin/cypra.exe}
export CYPRA PYTHONIOENCODING=utf-8 UPDATE=0
[ "$1" = "--update" ] && { UPDATE=1; shift; }
one() {
  f=$1; n=${f%.cyp}
  got=$(timeout 100 "$CYPRA" run "$f" 2>&1 | tr -d '\r' | grep -v '^cypra: preparing the runtime'); 
  case $f in py_*) want=$(python - <"$f" 2>&1 | tr -d '\r') ;; *) 
    if [ "$UPDATE" = 1 ]; then printf '%s\n' "$got" >"$n.out"; echo "updated $n"; exit 0; fi
    want=$(tr -d '\r' <"$n.out" 2>/dev/null) ;; esac
  if [ "$got" = "$want" ]; then echo "ok   $n"; else echo "FAIL $n"; diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") | head -${LINES_SHOWN:-12}; fi
}
export -f one
ls *"$1"*.cyp | xargs -P 8 -I{} bash -c 'one {}'
