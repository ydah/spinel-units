#!/bin/sh
# m2.sh [--json] [-k K]... [-n N]... -- M2: the time of a build and of the
# builds after an edit, of one program built as one file and as units.
#
# For each K and N (default: -k 100 -k 400, -n 4 -n 16), bench/gen_units.sh
# writes the program of K trios in N units. It is built as one file
# (plain, and --incremental) and as units (`spinel link --plan`), cold,
# then again after each of these edits, in this order:
#
#   body    a literal in a method body of Service0
#   add     a method added to Model0 (its RBS too): an interface grows
#   type    the declared type of Model0#extra= (the interface changes)
#   inline  the body of the transparent Model0#weight
#
# One file has no interface: its builds after `type` are not run. A row
# gives the wall seconds and, for units, the units compiled again.
# Environment: SPINEL_DIR (a built checkout of the fork).
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
: "${SPINEL_DIR:?set SPINEL_DIR to a built checkout of the fork}"
S=$SPINEL_DIR/bin/spinel
json=false; KS=""; NS=""
while [ $# -gt 0 ]; do
  case "$1" in
    --json) json=true; shift ;;
    -k) KS="$KS $2"; shift 2 ;;
    -n) NS="$NS $2"; shift 2 ;;
    *) echo "usage: m2.sh [--json] [-k K]... [-n N]..." >&2; exit 2 ;;
  esac
done
[ -n "$KS" ] || KS="100 400"
[ -n "$NS" ] || NS="4 16"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/spinel-units-m2.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }
# timed LOG CMD...: sets wall (seconds, or FAILED)
timed() {
  _log=$1; shift
  _t0=$(now)
  "$@" > "$_log" 2>&1; _rc=$?
  wall=$(awk -v a="$_t0" -v b="$(now)" 'BEGIN { printf "%.1f", b - a }')
  [ $_rc = 0 ] || { wall=FAILED; tail -3 "$_log" | sed 's/^/  /' >&2; }
}
# the unit of Model0 and Service0: model, or model0 when there are groups
sfx() { [ "$1" -eq 4 ] && echo "" || echo 0; }
# edit NAME FILE: make the edit to FILE (a unit's .rb or .rbs, or whole.rb)
edit() {
  case $1 in
    body) awk '!d && /m.add\("t#/ { sub(/"t#/, "\"s#"); d = 1 } { print }' "$2" > "$2.new" ;;
    add)
      case $2 in
        *.rbs) awk '/^class Model0 /{f=1} f && /^end$/ { print "  def extra2: () -> Integer"; f=0 } { print }' "$2" > "$2.new" ;;
        *) awk '/^class Model0 /{f=1} f && /^end$/ { print "  def extra2 = 2"; f=0 } { print }' "$2" > "$2.new" ;;
      esac ;;
    type) awk '/^class Model0 /{f=1} /^class Model1 /{f=0} f && /def extra=: \(Integer \| String\) -> void/ { sub(/String\)/, "String | nil)") } { print }' "$2" > "$2.new" ;;
    inline) awk '/^class Model0 /{f=1} /^class Model1 /{f=0} f && /def weight = 2/ { sub(/= 2/, "= 3") } { print }' "$2" > "$2.new" ;;
  esac
  mv "$2.new" "$2"
}
row() { # K N BUILD CHANGE COMPILED
  if $json; then
    c=$(printf '%s' "$5" | awk '{ for (i = 1; i <= NF; i++) printf "%s\"%s\"", (i > 1 ? "," : ""), $i }')
    s=$wall; [ "$s" = FAILED ] && s=null
    printf '{"bench":"m2","k":%s,"units":%s,"build":"%s","change":"%s","seconds":%s,"compiled":[%s]}\n' "$1" "$2" "$3" "$4" "$s" "$c"
  else
    printf '| %s | %s | %s | %s | %s |%s\n' "$1" "$2" "$3" "$4" "$wall" "${5:+ $5 |}"
  fi
}
$json || { echo "| K | units | build | change | wall (s) | compiled again |"; echo "|---|---|---|---|---|---|"; }
for K in $KS; do
  for N in $NS; do
    D=$tmp/k$K-n$N
    sh "$here/bench/gen_units.sh" "$K" "$D" "$N" || exit 2
    cd "$D" || exit 2
    cp whole.rb whole0.rb
    # one file, and --incremental (each edit from the cold program)
    for build in one-file incremental; do
      if [ $build = one-file ]; then set -- "$S" whole.rb -o whole
      else set -- env SPINEL_CACHE_DIR="$D/cache" SPINEL_INCREMENTAL_STRICT=1 "$S" whole.rb --incremental -o inc; fi
      cp whole0.rb whole.rb
      timed $build.log "$@"; row "$K" "$N" $build cold ""
      for e in body add inline; do
        cp whole0.rb whole.rb; edit $e whole.rb
        timed $build.$e.log "$@"; row "$K" "$N" $build $e ""
      done
    done
    cp whole0.rb whole.rb
    ./whole > whole.out 2>&1
    timed link.log "$S" link --plan app.plan -o app; row "$K" "$N" units cold ""
    ./app > app.out 2>&1
    cmp -s app.out whole.out || echo "m2.sh: K=$K N=$N: the units print another answer" >&2
    x=$(sfx "$N")
    for e in body add type inline; do
      case $e in
        body) edit body "service$x.rb" ;;
        add) edit add "model$x.rb"; edit add "model$x.rbs" ;;
        type) edit type "model$x.rbs" ;;
        inline) edit inline "model$x.rb" ;;
      esac
      timed link.$e.log "$S" link --plan app.plan -o app
      row "$K" "$N" units $e "$(sed -n 's/^unit \([a-z0-9]*\): compile$/\1/p' link.$e.log | tr '\n' ' ' | sed 's/ $//')"
    done
    cd "$tmp" || exit 2
  done
done
