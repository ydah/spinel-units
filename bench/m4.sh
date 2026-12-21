#!/bin/sh
# m4.sh [--json] -- M4: what a call to another unit costs, and a Hash
# lookup keyed by another unit's object, against the same in one unit.
#
# Three units: hid has a class Hid; lib has Pt and returns a Hid as
# untyped; main uses lib alone, so a call on that Hid goes by name
# (sp_unit_send). Each case runs 10^8 times in a loop; a row gives the
# ns of one iteration less the ns of the loop with no call (the cost of the
# call), and the time of an iteration against one that calls a method of
# the same unit (C inlines that call, so its own cost is about 0). The program is built by `spinel link`,
# and again with --lto.
# Environment: SPINEL_DIR (a built checkout of the fork).
set -eu
: "${SPINEL_DIR:?set SPINEL_DIR to a built checkout of the fork}"
S=$SPINEL_DIR/bin/spinel
json=false; [ "${1-}" = --json ] && json=true
tmp=$(mktemp -d "${TMPDIR:-/tmp}/spinel-units-m4.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
# (bump keeps Hid and Pt reference classes: the typed function of a value class
# does not compile on the fork at 2dc324f684 nor 1456ed8589)
cat > hid.rb <<'EOF'
class Hid
  def initialize(x) = @x = x
  def add(n) = @x + n
  def bump = @x += 1
end
p Hid.new(1).add(1) + Hid.new(1).bump
EOF
cat > hid.rbs <<'EOF'
class Hid
  def initialize: (Integer) -> void
  def add: (Integer) -> Integer
  def bump: () -> Integer
end
EOF
cat > lib.rb <<'EOF'
class Pt
  def initialize(x) = @x = x
  def x = @x
  def add(n) = @x + n
  def tag(s) = s.size + @x
  def near = x + 1
  def self.other(x) = Hid.new(x)
  def bump = @x += 1
end
p Pt.new(1).add(1) + Pt.new(1).tag("a") + Pt.new(1).near + Pt.new(1).bump
EOF
cat > lib.rbs <<'EOF'
class Pt
  def initialize: (Integer) -> void
  def x: () -> Integer
  def add: (Integer) -> Integer
  def tag: (String) -> Integer
  %a{spinel:inline}
  def near: () -> Integer
  def self.other: (Integer) -> untyped
  def bump: () -> Integer
end
EOF
cat > main.rb <<'EOF'
class Loc
  def initialize(x) = @x = x
  def add(n) = @x + n
end
N = 100_000_000
def now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
def report(name, t0, acc) = puts "#{name} #{(now - t0).to_f / N} #{acc % 7}"
one = ARGV.size + 1
l = Loc.new(one)
o = Pt.new(one)
u = Pt.other(one)
s = "ab" * one
acc = 0; t0 = now; i = 0
while i < N
  acc += i; i += 1
end
report("loop", t0, acc)
acc = 0; t0 = now; i = 0
while i < N
  acc += l.add(i); i += 1
end
report("same", t0, acc)
acc = 0; t0 = now; i = 0
while i < N
  acc += o.near; i += 1
end
report("transparent", t0, acc)
acc = 0; t0 = now; i = 0
while i < N
  acc += o.add(i); i += 1
end
report("typed", t0, acc)
acc = 0; t0 = now; i = 0
while i < N
  acc += o.tag(s); i += 1
end
report("boxed", t0, acc)
acc = 0; t0 = now; i = 0
while i < N
  acc += u.add(i); i += 1
end
report("by_name", t0, acc)
hl = { l => 1 }
acc = 0; t0 = now; i = 0
while i < N
  acc += hl[l]; i += 1
end
report("hash_key_same", t0, acc)
h = { o => 1 }
acc = 0; t0 = now; i = 0
while i < N
  acc += h[o]; i += 1
end
report("hash_key_other", t0, acc)
EOF
printf 'unit hid hid.rb 100 iface=hid.rbs\nunit lib lib.rb 300 iface=lib.rbs use=hid\nunit main main.rb 500 use=lib\n' > app.plan
"$S" link --plan app.plan -o app > link.log 2>&1 || { cat link.log; exit 1; }
grep -q 'sp_unit_send("add"' app.units/main.c || { echo "m4.sh: the call by name is not one" >&2; exit 1; }
"$S" link --plan app.plan --lto -o app_lto > link.log 2>&1 || { cat link.log; exit 1; }
$json || { echo "| link | case | ns of the call | iteration against same |"; echo "|---|---|---|---|"; }
for app in app app_lto; do
  link=$([ $app = app ] && echo default || echo lto)
  ./$app > out
  awk -v link="$link" -v json="$json" '
    NF == 3 { ns[$1] = $2; order[n++] = $1 }
    END {
      for (i = 0; i < n; i++) {
        c = order[i]; if (c == "loop") continue
        v = ns[c] - ns["loop"]; r = ns[c] / ns["same"]
        if (json == "true") printf "{\"bench\":\"m4\",\"link\":\"%s\",\"case\":\"%s\",\"ns\":%.3f,\"ratio\":%.2f}\n", link, c, v, r
        else printf "| %s | %s | %.2f | %.2fx |\n", link, c, v, r
      }
    }' out
done
