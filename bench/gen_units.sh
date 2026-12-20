#!/bin/sh
# gen_units.sh K DIR [N] -- the program of test/scale/gen.sh K of spinel,
# split into N units with their interfaces and a plan for `spinel link
# --plan`, and DIR/whole.rb, the same program in one file.
#
# N is 3G+1: G groups of a model, a service and a presenter unit, and a
# main unit (4 and 16 are G = 1 and 5). With N = 4 the program is the one
# of test/scale/gen_units.sh of the fork. The K trios are cut into G runs;
# each group has its own Base and Scoring (Base0, Scoring0, ... when G > 1).
# ModelI#weight is transparent.
K=${1:-10}
D=${2:-.}
N=${3:-4}
G=$(( (N - 1) / 3 ))
[ $((3 * G + 1)) -eq "$N" ] && [ "$G" -ge 1 ] && [ "$G" -le "$K" ] || { echo "gen_units.sh: N must be 3G+1 with 1 <= G <= K" >&2; exit 2; }
mkdir -p "$D"
rm -f "$D"/*.rb "$D"/*.rbs "$D/app.plan"
awk -v K="$K" -v D="$D" -v G="$G" 'BEGIN {
  for (g = 0; g < G; g++) {
    sfx = G > 1 ? g : ""
    m = D "/model" sfx ".rb"; mr = D "/model" sfx ".rbs"
    base = "Base" sfx; sc = "Scoring" sfx
    print "class " base > m
    print "  def initialize(id) = @id = id" > m
    print "  def id = @id" > m
    print "  def describe = \"#{self.class.name}(#{@id})\"" > m
    print "end" > m
    print "module " sc > m
    print "  def score(xs) = xs.sum { |x| x * weight }" > m
    print "end" > m
    print "class " base > mr
    print "  def initialize: (Integer) -> void" > mr
    print "  def id: () -> Integer" > mr
    print "  def describe: () -> String" > mr
    print "end" > mr
    print "module " sc > mr
    print "  def score: (Array[Integer]) -> Integer" > mr
    print "end" > mr
  }
  for (i = 0; i < K; i++) {
    g = int(i * G / K); sfx = G > 1 ? g : ""
    m = D "/model" sfx ".rb"; mr = D "/model" sfx ".rbs"
    s = D "/service" sfx ".rb"; sr = D "/service" sfx ".rbs"
    p = D "/presenter" sfx ".rb"; pr = D "/presenter" sfx ".rbs"
    base = "Base" sfx; sc = "Scoring" sfx
    q = i > 0 ? i - 1 : 0
    printf "class Model%d < %s\n", i, base > m
    print  "  include " sc > m
    print  "  attr_reader :tags, :counts" > m
    printf "  def initialize(id)\n    super(id)\n    @tags = []\n    @counts = {}\n    @label = \"m%d\"\n    @extra = nil\n  end\n", i > m
    print  "  def weight = 2" > m
    print  "  def add(tag)" > m
    print  "    @tags << tag" > m
    print  "    @counts[tag] = (@counts[tag] || 0) + 1" > m
    print  "    self" > m
    print  "  end" > m
    print  "  def top(n) = @counts.sort_by { |k, v| -v }.first(n).map { |k, v| k }" > m
    print  "  def extra=(v)" > m
    print  "    @extra = v" > m
    print  "  end" > m
    print  "  def extra_s = @extra.nil? ? \"-\" : @extra.to_s" > m
    printf "  def label = \"#{@label}-#{@tags.size}\"\n" > m
    print  "end" > m
    printf "class Model%d < %s\n", i, base > mr
    print  "  def initialize: (Integer) -> void" > mr
    print  "  attr_reader tags: Array[String]" > mr
    print  "  attr_reader counts: Hash[String, Integer]" > mr
    print  "  %a{spinel:inline}" > mr
    print  "  def weight: () -> Integer" > mr
    printf "  def add: (String) -> Model%d\n", i > mr
    print  "  def score: (Array[Integer]) -> Integer" > mr
    print  "  def extra=: (Integer | String) -> void" > mr
    print  "  def extra_s: () -> String" > mr
    print  "  def label: () -> String" > mr
    print  "end" > mr
    # (Service0 of a group names the Service before it only within the group)
    if (i > 0 && int(q * G / K) != g) q = i
    printf "class Service%d\n", i > s
    printf "  def initialize\n    @models = []\n    @index = {}\n    @prev = Service%d\n  end\n", q > s
    printf "  def build(n)\n    n.times do |j|\n      m = Model%d.new(j)\n      m.add(\"t#{j %% 3}\").add(\"u\")\n      m.extra = j.even? ? j : \"odd\"\n      @models << m\n      @index[m.id] = m\n    end\n    self\n  end\n", i > s
    print  "  def find(id) = @index[id]" > s
    print  "  def total = @models.map { |m| m.score([1, 2, 3]) }.sum" > s
    print  "  def labels = @models.select { |m| m.id > 0 }.map(&:label)" > s
    print  "  def each_model" > s
    print  "    @models.each { |m| yield m }" > s
    print  "  end" > s
    print  "  def summary" > s
    print  "    h = Hash.new(0)" > s
    print  "    each_model { |m| m.tags.each { |t| h[t] += 1 } }" > s
    print  "    h.keys.sort.map { |k| \"#{k}=#{h[k]}\" }.join(\",\")" > s
    print  "  end" > s
    printf "  def self.make(n) = new.build(n)\n" > s
    print  "end" > s
    printf "class Service%d\n", i > sr
    print  "  def initialize: () -> void" > sr
    printf "  def build: (Integer) -> Service%d\n", i > sr
    printf "  def find: (Integer) -> Model%d?\n", i > sr
    print  "  def total: () -> Integer" > sr
    print  "  def labels: () -> Array[String]" > sr
    print  "  def summary: () -> String" > sr
    printf "  def self.make: (Integer) -> Service%d\n", i > sr
    print  "end" > sr
    printf "class Presenter%d\n", i > p
    printf "  def initialize(svc) = @svc = svc\n" > p
    print  "  def render" > p
    print  "    out = +\"\"" > p
    print  "    out << @svc.summary << \";\" << @svc.total.to_s" > p
    print  "    @svc.labels.each_with_index { |l, k| out << \" #{k}:#{l}\" }" > p
    print  "    m = @svc.find(1)" > p
    print  "    out << \" \" << (m ? m.describe + m.extra_s : \"none\")" > p
    print  "    out" > p
    print  "  end" > p
    print  "end" > p
    printf "class Presenter%d\n", i > pr
    printf "  def initialize: (Service%d) -> void\n", i > pr
    print  "  def render: () -> String" > pr
    print  "end" > pr
  }
  a = D "/main.rb"
  print "acc = 0" > a
  for (i = 0; i < K; i++) {
    printf "r%d = Presenter%d.new(Service%d.make(3)).render\n", i, i, i > a
    printf "acc += r%d.size\n", i > a
  }
  print "p acc" > a
}'
# class ids: each unit after the classes of the units it imports
B=$((K + 200))
if [ "$G" -eq 1 ]; then
  cat "$D/model.rb" "$D/service.rb" "$D/presenter.rb" "$D/main.rb" > "$D/whole.rb"
  cat > "$D/app.plan" <<EOF
unit model model.rb 100 iface=model.rbs
unit service service.rb $((100 + B)) iface=service.rbs use=model
unit presenter presenter.rb $((100 + 2 * B)) iface=presenter.rbs use=model,service
unit main main.rb $((100 + 3 * B)) use=model,service,presenter
EOF
  exit 0
fi
: > "$D/whole.rb"; : > "$D/app.plan"
j=0; all=""
for kind in model service presenter; do
  g=0
  while [ $g -lt "$G" ]; do
    cat "$D/$kind$g.rb" >> "$D/whole.rb"
    case $kind in
      model) use="" ;;
      service) use=" use=model$g" ;;
      presenter) use=" use=model$g,service$g" ;;
    esac
    echo "unit $kind$g $kind$g.rb $((100 + j * B)) iface=$kind$g.rbs$use" >> "$D/app.plan"
    all="$all,$kind$g"; j=$((j + 1)); g=$((g + 1))
  done
done
cat "$D/main.rb" >> "$D/whole.rb"
echo "unit main main.rb $((100 + j * B)) use=${all#,}" >> "$D/app.plan"
