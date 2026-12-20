#!/bin/sh
# m0.sh [--json] K... -- milestone M0: the inference time of a whole program against
# the time of its app on stubs of the library (bench/unit-m0.md).
#
# For each K, test/scale/gen.sh of spinel writes a program of K model,
# service and presenter trios. The library is its classes; the app is its
# top level. tools/stub.rb turns the RBS that spinel infers for the whole
# program into stubs, and spinel compiles the stubs and the app. A row
# gives the best of three `phase=analysis` times of each, and how many
# method signatures of the stubbed program differ from the whole one's.
# --json writes a JSON object for each row (bench/report.rb reads them).
# Environment: SPINEL_DIR (a built spinel checkout), RUBY (needs rbs).
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
: "${SPINEL_DIR:?set SPINEL_DIR to a built spinel checkout}"
S=$SPINEL_DIR/bin/spinel
RUBY=${RUBY:-ruby}
json=false; [ "${1-}" = --json ] && { json=true; shift; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/spinel-units-m0.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
best() {
  b=""
  for i in 1 2 3; do
    a=$("$S" "$1" -c -o "$tmp/x.c" --timing 2>&1 | awk '/phase=analysis ms=/ { sub("ms=", "", $3); print $3 }')
    if [ -z "$b" ] || [ "$(echo "$a < $b" | bc)" = 1 ]; then b=$a; fi
  done
  echo "$b"
}
sigs() { grep "def " "$1" | grep -v "def initialize" | sed 's/ #.*//'; }
$json || { echo "| K | whole (ms) | stubs + app (ms) | ratio | methods | differ |"; echo "|---|---|---|---|---|---|"; }
for k in "$@"; do
  sh "$SPINEL_DIR/test/scale/gen.sh" "$k" > "$tmp/g.rb"
  n=$(grep -n '^acc = 0' "$tmp/g.rb" | cut -d: -f1)
  "$S" "$tmp/g.rb" --emit-rbs -o "$tmp/g.rbs" > /dev/null 2>&1
  $RUBY "$here/tools/stub.rb" stub "$tmp/g.rbs" > "$tmp/s.rb"
  tail -n +"$n" "$tmp/g.rb" >> "$tmp/s.rb"
  "$S" "$tmp/s.rb" --emit-rbs -o "$tmp/s.rbs" > /dev/null 2>&1
  sigs "$tmp/g.rbs" > "$tmp/a"; sigs "$tmp/s.rbs" > "$tmp/b"
  m=$(wc -l < "$tmp/a" | tr -d ' ')
  d=$(diff "$tmp/a" "$tmp/b" | grep -c '^<' || true)
  w=$(best "$tmp/g.rb"); s=$(best "$tmp/s.rb")
  if $json; then
    printf '{"bench":"m0","k":%s,"whole_ms":%s,"stubs_ms":%s,"ratio":%.2f,"methods":%s,"differ":%s}\n' "$k" "$w" "$s" "$(echo "$w / $s" | bc -l)" "$m" "$d"
  else
    printf '| %s | %s | %s | %.1fx | %s | %s |\n' "$k" "$w" "$s" "$(echo "$w / $s" | bc -l)" "$m" "$d"
  fi
done
