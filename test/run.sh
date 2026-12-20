#!/bin/sh
# run.sh -- the checks of `make test`.
# 1. tools/stub.rb writes the stubs and the driver of test/fixtures/shop.rbs
#    as in shop.stub.rb and shop.driver.rb, and tools/fingerprint.rb
#    ignores the layout of an interface but not a change of a type.
#    test/spec/run.rb checks the spec of docs/spec (and SPINEL_IFACE, an
#    implementation of `spinel iface`, against it when it is given).
# 2. With SPINEL_DIR, spinel compiles the stubs and the driver, the program
#    runs, and the RBS that spinel infers for it is shop.spinel.rbs.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
RUBY=${RUBY:-ruby}
f=$here/test/fixtures
tmp=$(mktemp -d "${TMPDIR:-/tmp}/spinel-units-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fail=0
check() { # NAME EXPECTED ACTUAL
  if cmp -s "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; diff -u "$2" "$3" | sed -n 1,30p; fail=1; fi
}
$RUBY "$here/tools/stub.rb" stub "$f/shop.rbs" > "$tmp/stub.rb" 2>&1
check stub "$f/shop.stub.rb" "$tmp/stub.rb"
$RUBY "$here/tools/stub.rb" driver "$f/shop.rbs" > "$tmp/driver.rb" 2>&1
check driver "$f/shop.driver.rb" "$tmp/driver.rb"
# moved: a comment, a blank line, the classes and two methods swapped
{ echo "# a comment"; sed -n '7,$p' "$f/shop.rbs"; echo; sed -n '1,2p;4p;3p;5,6p' "$f/shop.rbs"; } > "$tmp/moved.rbs"
sed 's/-> Integer$/-> Float/' "$f/shop.rbs" > "$tmp/changed.rbs"
a=$($RUBY "$here/tools/fingerprint.rb" "$f/shop.rbs")
b=$($RUBY "$here/tools/fingerprint.rb" "$tmp/moved.rbs")
c=$($RUBY "$here/tools/fingerprint.rb" "$tmp/changed.rbs")
if [ -n "$a" ] && [ "$a" = "$b" ] && [ "$a" != "$c" ]; then echo "ok   fingerprint"; else echo "FAIL fingerprint ($a $b $c)"; fail=1; fi
order() { $RUBY "$here/tools/fingerprint.rb" --iface "$1" | sed -n 's/^# digest order //p'; }
if [ "$(order "$f/shop.rbs")" != "$(order "$tmp/moved.rbs")" ]; then echo "ok   order fingerprint"; else echo "FAIL order fingerprint"; fail=1; fi
$RUBY "$here/test/spec/run.rb" ${SPINEL_IFACE:+--impl "$SPINEL_IFACE"} || fail=1
if [ -n "${SPINEL_DIR:-}" ]; then
  cat "$tmp/stub.rb" "$tmp/driver.rb" > "$tmp/prog.rb"
  if (cd "$tmp" && "$SPINEL_DIR/bin/spinel" prog.rb -o prog > spinel.out 2>&1 && ./prog); then
    echo "ok   compile and run"
  else
    echo "FAIL compile and run"; sed -n 1,10p "$tmp/spinel.out"; fail=1
  fi
  (cd "$tmp" && "$SPINEL_DIR/bin/spinel" prog.rb --emit-rbs -o prog.rbs > /dev/null 2>&1)
  check "inferred rbs" "$f/shop.spinel.rbs" "$tmp/prog.rbs"
else
  echo "skip compile and run (no SPINEL_DIR)"
fi
exit $fail
