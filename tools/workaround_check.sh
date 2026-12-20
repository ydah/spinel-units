#!/bin/sh
# workaround_check.sh -- run the reproducer of each entry of
# docs/spinel-workarounds.md, and compare what it shows with the status the
# entry gives.
#
#   tools/workaround_check.sh [-f FORK] [-p SPINEL] [W...]
#
# FORK is a built checkout of the fork (branch units-iface: bin/spinel,
# its tools and tests), SPINEL a built spinel (the pin or master). Each
# entry runs on the one its reproducer needs, and is skipped without it.
# A line for each entry:
#
#   W2   open     spinel  7 `case N:` labels
#
# The second word is what the reproducer shows: open (the problem is
# there), fixed (it is not), or error (the reproducer did not run). The
# script exits 1 when an entry shows other than its status in the doc:
# update the doc, or the reproducer.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
FORK=""; PIN=""
while [ $# -gt 0 ]; do
  case "$1" in
    -f) FORK=$(cd "$2" && pwd); shift 2 ;;
    -p) PIN=$(cd "$2" && pwd); shift 2 ;;
    *) break ;;
  esac
done
[ -n "$FORK$PIN" ] || { echo "usage: workaround_check.sh [-f FORK] [-p SPINEL] [W...]" >&2; exit 2; }
F=${FORK:+$FORK/bin/spinel}
P=${PIN:+$PIN/bin/spinel}
# the plain spinel: the one given, else the fork's
S=${P:-$F}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/spinel-workarounds.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# Each wN prints a detail and answers 0 when the problem shows, 1 when it
# does not, 2 when the reproducer did not run.
w1() { # fork
  sh "$FORK/test/scale/gen_units.sh" 3 split > /dev/null && cd split || return 2
  "$F" link --plan app.plan -o app > link.log 2>&1 || { tail -1 link.log; return 2; }
  SPINEL_UNIT_SHIFT=0 "$F" presenter.rb -c --unit presenter --unit-base 506 --ext-class all \
    --iface app.units/presenter.iface --use app.units/model.iface --use app.units/service.iface -o pr.c > out 2>&1
  if grep -q "moved again" out; then echo "the class ids moved again"; return 0; fi
  echo "the presenter compiles with no shift"; return 1
}
w2() { # spinel
  printf 'class A\n  def x = 1\nend\np A.new.x\n' > x.rb
  "$S" x.rb -c -o x.c > /dev/null 2>&1 || return 2
  n=$(grep -c 'case [0-9]*:' x.c); echo "$n \`case N:\` labels"; [ "$n" -gt 0 ]
}
w3() { # spinel
  printf 'p :a\n' > s.rb
  "$S" s.rb -c -o s.c > /dev/null 2>&1 || return 2
  n=$(grep -c '(sp_sym)' s.c); echo "$n \`(sp_sym)N\` literals"; [ "$n" -gt 0 ]
}
w4() { # fork
  printf 'class K; attr_accessor :x; end\nclass L; attr_accessor :x; end\ndef set(o)\n  o.x, y = 3, 4\n  y\nend\nset(K.new); set(L.new)\n' > m.rb
  "$F" m.rb -c --unit m --unit-base 100 --ext-class all -o m.c > /dev/null 2>&1 || return 2
  a=$(grep -c 'sp_nomethod_msg("x=", ' m.c); b=$(grep -c 'sp_unit_send("x="' m.c)
  echo "$a NoMethodError arms, $b sp_unit_send arms for x="; [ "$a" -gt 0 ]
}
w5() { # spinel
  printf 'class V\n  def ==(o) = o.is_a?(V)\nend\n' > n.rb
  "$S" n.rb -c --ext-init n_init --ext-class all -o n.c > /dev/null 2>&1 || return 2
  d=$(grep '^static [^(]*sp_V__set_set(' n.c | head -1)
  [ -n "$d" ] || { echo "V#== is not compiled"; return 0; }
  case $d in *sp_RbVal*) echo "V#== has an untyped parameter: $d"; return 0 ;; esac
  echo "V#== is typed: $d"; return 1
}
w6() { # spinel
  printf 'def f = []\np f\n' > e.rb
  "$S" e.rb -c -o e.c > /dev/null 2>&1 || return 2
  if grep -q 'sp_PolyArray \* sp_f' e.c; then echo "f answers sp_PolyArray"; return 0; fi
  echo "f answers a typed Array"; return 1
}
w7() { # fork: a Range of another unit's objects, walked in a unit with a <=> of its own
  printf 'class Ver\n  def initialize(n) = @n = n\n  def n = @n\n  def succ = Ver.new(@n + 1)\n  def <=>(o) = @n <=> o.n\n  def to_s = "v#{@n}"\nend\n' > ver.rb
  printf 'class Ver\n  def initialize: (Integer) -> void\n  def n: () -> Integer\n  def succ: () -> Ver\n  def <=>: (Ver) -> Integer\n  def to_s: () -> String\nend\n' > ver.rbs
  printf 'class Own\n  attr_reader :k\n  def initialize(k) = @k = k\n  def succ = Own.new(@k + 2)\n  def <=>(o) = @k <=> o.k\nend\np (Own.new(1)..Own.new(5)).to_a.size\nputs (Ver.new(1)..Ver.new(3)).to_a.map(&:to_s).join(",")\n' > main.rb
  printf 'unit ver ver.rb 100 iface=ver.rbs\nunit main main.rb 200 use=ver\n' > app.plan
  "$F" link --plan app.plan -o app > link.log 2>&1 || { tail -1 link.log; return 2; }
  out=$(./app 2>&1 | tr '\n' ' ')
  if [ "$out" = "3 v1,v2,v3 " ]; then echo "the Range walks with its owner's arms"; return 1; fi
  echo "the Range prints: $out"; return 0
}
frozen() { # the fork's test/units/frozen, linked
  cp -R "$FORK/test/units/frozen/." . && "$F" link --plan app.plan -o app > link.log 2>&1 || { tail -1 link.log; return 2; }
}
w8() { # fork
  frozen || return 2
  if grep -q '@layout\\tsp_' app.units/geo.unit.json; then echo "the layout of Item is C text"; return 0; fi
  echo "the layout of Item is no C text"; return 1
}
w9() { # fork
  frozen || return 2
  n=$(grep -c '#[^"]*\\tsp_' app.units/geo.unit.json); echo "$n method slots as C type names"; [ "$n" -gt 0 ]
}
w10() { # fork: the importer (ids from 300) has rows of geo's Item (id 100)
  frozen || return 2
  n=$(grep -c '{ (&("\\xff" "[^"]*")\[1\]), [0-9]*, 100, ' app.units/app.c); echo "$n rows of the imported Item in the importer's table"; [ "$n" -gt 0 ]
}
w11() { # fork
  printf 'module M\n  def f(x) = x + 1\nend\nclass A\n  include M\n  def g(y) = y * 2\nend\np A.new.f(1)\np A.new.g(1)\n' > geo.rb
  printf 'module M\n  def f: (Integer) -> Integer\nend\nclass A\n  def initialize: () -> void\n  def g: (Integer) -> Integer\nend\n' > geo.rbs
  "$F" iface geo.rbs --unit geo --base 100 -o geo.iface > /dev/null 2>&1 &&
    "$F" geo.rb -c --unit geo --unit-base 100 --ext-class all --iface geo.iface -o geo.c > /dev/null 2>&1 || return 2
  if grep -q '"geo:M#f\\t' geo.unit.json; then echo "M#f has its C types in the manifest"; return 1; fi
  echo "M#f has no C types in the manifest"; return 0
}
w12() { # fork
  (cd "$FORK/test" && "$F" gc_one_cpu_sweeps_inline.rb -c --unit u --unit-base 100 -o "$OLDPWD/u.c") > /dev/null 2>&1 || return 2
  if grep -q link_objects u.unit.json; then echo "the manifest names the package objects"; return 1; fi
  grep -q '^extern [^(]*sp_Dir_mktmpdir_pps(' u.c || { echo "the unit names no package object"; return 2; }
  echo "sp_Dir_mktmpdir_pps is extern, and nothing names its object"; return 0
}

# the status of each entry in the doc: W1 open, ...
status() {
  awk -v w="$1" '/^### W[0-9]+\./ { cur = $2; sub(/\.$/, "", cur) } cur == w && /^- Status:/ { s = $3; sub(/\.$/, "", s); print s; exit }' \
    "$here/docs/spinel-workarounds.md"
}

[ $# -gt 0 ] || set -- W1 W2 W3 W4 W5 W6 W7 W8 W9 W10 W11 W12
rc=0
for w in "$@"; do
  n=$(echo "$w" | tr -d W)
  case $n in 2|3|5|6) need=spinel; have=$S ;; *) need=fork; have=$F ;; esac
  if [ -z "$have" ]; then printf '%-4s %-8s %-7s %s\n' "$w" skip "$need" "(needs -f)"; continue; fi
  [ $need = spinel ] && [ -z "$P" ] && need=fork
  mkdir -p "$tmp/$w"
  detail=$(cd "$tmp/$w" && "w$n" 2>&1); r=$?
  detail=$(printf '%s' "$detail" | tail -1)
  case $r in 0) shows=open ;; 1) shows=fixed ;; *) shows=error ;; esac
  doc=$(status "$w")
  note=""
  if [ "$shows" != "${doc:-open}" ]; then note=" (the doc says ${doc:-nothing})"; rc=1; fi
  printf '%-4s %-8s %-7s %s%s\n' "$w" "$shows" "$need" "$detail" "$note"
done
exit $rc
