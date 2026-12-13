#!/bin/sh
# corpus.sh [N] -- tools/stub.rb on the RBS that spinel infers for its own
# tests: of each N-th test/*.rb of SPINEL_DIR (default 30), spinel writes
# the RBS, tools/stub.rb writes the stubs and the driver, and ruby runs them.
# A line per program: ok, norbs (spinel wrote no RBS), rbs (the RBS does not
# parse), tool (stub.rb stopped) or ruby (the program raised); then counts.
set -u
: "${SPINEL_DIR:?set SPINEL_DIR to a built spinel checkout}"
here=$(cd "$(dirname "$0")/.." && pwd)
RUBY=${RUBY:-ruby}
n=${1:-30}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/spinel-units-corpus.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
find "$SPINEL_DIR/test" -maxdepth 1 -name '*.rb' | sort | awk -v n="$n" 'NR % n == 0' | while read -r f; do
  t=$(basename "$f" .rb)
  d=$tmp/$t
  mkdir "$d"
  (cd "$d" && limit 60 "$SPINEL_DIR/bin/spinel" "$f" --emit-rbs -o in.rbs > /dev/null 2>&1)
  if [ ! -s "$d/in.rbs" ]; then echo "norbs $t"; continue; fi
  if ! $RUBY -rrbs -e 'RBS::Parser.parse_signature(File.read(ARGV[0]))' "$d/in.rbs" > /dev/null 2>&1; then echo "rbs   $t"; continue; fi
  if ! $RUBY "$here/tools/stub.rb" stub "$d/in.rbs" > "$d/s.rb" 2> "$d/err" ||
     ! $RUBY "$here/tools/stub.rb" driver "$d/in.rbs" > "$d/d.rb" 2>> "$d/err"; then
    echo "tool  $t: $(grep -m1 -oE 'stub.rb: [^(]*|[A-Z][A-Za-z:]*Error' "$d/err" | head -1)"; continue
  fi
  cat "$d/s.rb" "$d/d.rb" > "$d/p.rb"
  if (cd "$d" && limit 20 $RUBY p.rb > /dev/null 2> err); then
    echo "ok    $t"
  else
    echo "ruby  $t: $(grep -m1 -oE '[^ ]+ is not a class|[A-Z][A-Za-z:]*Error.*' "$d/err" | head -1 | cut -c1-100)"
  fi
done | tee "$tmp/out"
cut -c1-5 "$tmp/out" | sort | uniq -c
