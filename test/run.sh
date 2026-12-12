#!/bin/sh
# run.sh -- the checks of `make test`. For each NAME.rbs of test/fixtures:
# 1. tools/stub.rb writes its stubs and driver as in NAME.stub.rb and
#    NAME.driver.rb, and ruby runs the stubs and the driver.
# 2. With SPINEL_DIR, spinel compiles the stubs and the driver and the
#    program runs. When NAME.spinel.rbs is there, it is the RBS that spinel
#    infers for the program.
# Then tools/fingerprint.rb ignores the layout of shop.rbs but not a change
# of a type, and ignores the order of the declarations of a class.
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
for sig in "$f"/*.rbs; do
  case $sig in *.spinel.rbs) continue ;; esac
  n=$(basename "$sig" .rbs)
  d=$tmp/$n
  mkdir "$d"
  $RUBY "$here/tools/stub.rb" stub "$sig" > "$d/stub.rb" 2>&1
  check "$n stub" "$f/$n.stub.rb" "$d/stub.rb"
  $RUBY "$here/tools/stub.rb" driver "$sig" > "$d/driver.rb" 2>&1
  check "$n driver" "$f/$n.driver.rb" "$d/driver.rb"
  cat "$d/stub.rb" "$d/driver.rb" > "$d/prog.rb"
  if (cd "$d" && $RUBY prog.rb > ruby.out 2>&1); then
    echo "ok   $n ruby"
  else
    echo "FAIL $n ruby"; sed -n 1,10p "$d/ruby.out"; fail=1
  fi
  if [ -z "${SPINEL_DIR:-}" ]; then
    echo "skip $n compile and run (no SPINEL_DIR)"
    continue
  fi
  if (cd "$d" && "$SPINEL_DIR/bin/spinel" prog.rb -o prog > spinel.out 2>&1 && ./prog); then
    echo "ok   $n compile and run"
  else
    echo "FAIL $n compile and run"; sed -n 1,10p "$d/spinel.out"; fail=1
  fi
  if [ -f "$f/$n.spinel.rbs" ]; then
    (cd "$d" && "$SPINEL_DIR/bin/spinel" prog.rb --emit-rbs -o prog.rbs > /dev/null 2>&1)
    check "$n inferred rbs" "$f/$n.spinel.rbs" "$d/prog.rbs"
  fi
done
{ echo "# a comment"; sed -n '7,$p' "$f/shop.rbs"; echo; sed -n 1,6p "$f/shop.rbs"; } > "$tmp/moved.rbs"
sed 's/-> Integer$/-> Float/' "$f/shop.rbs" > "$tmp/changed.rbs"
a=$($RUBY "$here/tools/fingerprint.rb" "$f/shop.rbs")
b=$($RUBY "$here/tools/fingerprint.rb" "$tmp/moved.rbs")
c=$($RUBY "$here/tools/fingerprint.rb" "$tmp/changed.rbs")
if [ -n "$a" ] && [ "$a" = "$b" ] && [ "$a" != "$c" ]; then echo "ok   fingerprint"; else echo "FAIL fingerprint ($a $b $c)"; fail=1; fi
printf 'class A\n  def f: () -> Integer\nend\nclass A\n  def g: () -> String\nend\n' > "$tmp/open1.rbs"
printf 'class A\n  def g: () -> String\nend\nclass A\n  def f: () -> Integer\nend\n' > "$tmp/open2.rbs"
a=$($RUBY "$here/tools/fingerprint.rb" "$tmp/open1.rbs")
b=$($RUBY "$here/tools/fingerprint.rb" "$tmp/open2.rbs")
if [ -n "$a" ] && [ "$a" = "$b" ]; then echo "ok   fingerprint of a class declared twice"; else echo "FAIL fingerprint of a class declared twice ($a $b)"; fail=1; fi
exit $fail
