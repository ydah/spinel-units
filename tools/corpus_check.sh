#!/bin/sh
# corpus_check.sh -- the fork's units-corpus against the known failures.
#
#   sh tools/corpus_check.sh FORK [-j N]
#
# Runs FORK/tools/units_corpus.sh: each test program of the fork built as
# one unit beside a root kernel. A failure is known when
# test/units-corpus.known names it (`NAME WHERE`: the W entry of
# docs/spinel-workarounds.md, the fix of the fork it waits for, or a limit
# of units). Prints the failures that are not known and, over the whole
# corpus, the known ones that no longer fail; exits 1 when a failure is not
# known.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
fork=$(cd "${1:?usage: corpus_check.sh FORK [-j N]}" && pwd); shift
known=$here/test/units-corpus.known
out=$(mktemp)
trap 'rm -f "$out"' EXIT
(cd "$fork" && sh tools/units_corpus.sh "$@") > "$out" 2>&1
tail -1 "$out"
bad=0
for n in $(sed -n 's/^FAIL \([^ ]*\).*/\1/p' "$out"); do
  if ! grep -q "^$n " "$known"; then
    grep "^FAIL $n " "$out"; bad=1
  fi
done
# (over the whole corpus: a known one that did not fail passes or is skipped now)
if [ $# -eq 0 ] || { [ "$1" = -j ] && [ $# -eq 2 ]; }; then
  for n in $(sed -n 's/^\([a-z0-9_]*\) .*/\1/p' "$known"); do
    grep -q "^FAIL $n " "$out" || echo "no longer fails: $n (take it out of test/units-corpus.known)"
  done
fi
[ $bad -eq 0 ] || echo "corpus-check: a failure that test/units-corpus.known does not name"
exit $bad
