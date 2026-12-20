# frozen_string_literal: true

# m3.rb -- M3: how much of what --emit-rbs writes an interface accepts.
#
#   ruby bench/m3.rb [--json] [-j N] [--sample K] FORK
#
# For each program of FORK/test/*.rb (every K-th), each package of
# FORK/packages/*/NAME.rb and each FORK/tools/*.rb, writes its RBS with
# `FORK/bin/spinel X.rb --emit-rbs`, then makes an interface of it with
# `FORK/bin/spinel iface` (.iface 1) and with tools/fingerprint.rb --iface
# (.iface 2). Prints, for each set and each writer, how many RBS it accepts,
# and why it refuses the others (the reasons, with names taken out, by
# count). A program whose RBS spinel does not write is counted apart.
# With --json, prints one row per set and writer:
#   {"bench":"m3","set":"test","iface":"1","rbs":N,"accepted":N,"reasons":{...}}
require "json"
require "open3"
require "tmpdir"
require_relative "../tools/split_check"

here = File.expand_path("..", __dir__)
json = false
jobs = 4
sample = 1
args = ARGV.dup
until args.empty? || !args[0].start_with?("-")
  case (a = args.shift)
  when "--json" then json = true
  when "-j" then jobs = Integer(args.shift)
  when "--sample" then sample = Integer(args.shift)
  else abort "m3.rb: unknown option #{a}"
  end
end
fork = File.expand_path(args.shift || abort("usage: m3.rb [--json] [-j N] [--sample K] FORK"))
spinel = File.join(fork, "bin", "spinel")

sets = {
  "test" => Dir[File.join(fork, "test", "*.rb")].sort.each_slice(sample).map(&:first),
  "packages" => Dir[File.join(fork, "packages", "*")].sort.map { |d| File.join(d, "#{File.basename(d)}.rb") }.select { |f| File.file?(f) },
  "tools" => Dir[File.join(fork, "tools", "*.rb")].sort
}

# The reason of a refusal, with the names, numbers and paths taken out.
def reason(out, rbs)
  l = out.lines.map(&:strip).find { |x| !x.empty? && !x.start_with?("Ignoring ") } || "(no message)"
  if l.include?("Syntax error")
    return File.read(rbs).match?(/^\s*def (self\.)?(\S*#|\S+ \S)/) ? "the RBS does not parse (W14)" : "the RBS does not parse"
  end
  l.sub(/\A(spinel( iface)?|fingerprint\.rb): /, "").sub(/\A\S+\.rbs(:\d+)?: /, "")
   .gsub(%r{(/[^\s:]+)+}, "PATH").gsub(/`[^`]*`/, "`x`").gsub(/'[^']*'/, "'x'")
   .gsub(/\b[A-Z]\w*(::[A-Z]\w*)*([#.]\S+)?/, "K").gsub(/\d+/, "N")
   .then { |r| group(r) }
end

# One reason for the refusals of one rule.
def group(r)
  r.sub(/\Anot understood: def (self\.)?__.*/, "not understood: a method the compiler made (W14)")
   .sub(/\Anot understood: self\.@.*/, "not understood: self.@x")
   .sub(/(at a unit boundary|cross a unit boundary)\b.*/, "\\1")[0, 90]
end

def iface1(spinel, rbs)
  cmd = [spinel, "iface", rbs, "-o", rbs.sub(/\.rbs\z/, ".iface")]
  out, st = Open3.capture2e(*cmd)
  out, st = Open3.capture2e(*cmd, "--base", "0") if st.exitstatus == 2
  st.success? ? nil : reason(out, rbs)
end

def iface2(here, rbs)
  out, st = Open3.capture2e("ruby", File.join(here, "tools", "fingerprint.rb"), "--iface", rbs)
  st.success? ? nil : reason(out, rbs)
end

rows = []
Dir.mktmpdir("spinel-m3") do |tmp|
  sets.each do |set, files|
    queue = Queue.new
    files.each_with_index { |f, i| queue << [f, i] }
    results = []
    lock = Mutex.new
    Array.new(jobs) do
      Thread.new do
        while (job = (queue.pop(true) rescue nil))
          f, i = job
          rbs = File.join(tmp, "#{set}_#{i}.rbs")
          _, st = SpinelUnits::Split.run([spinel, f, "--emit-rbs", "-o", rbs], chdir: File.dirname(f), timeout: 120)
          r = st.zero? && File.file?(rbs) ? [iface1(spinel, rbs), iface2(here, rbs)] : :none
          lock.synchronize { results << r }
        end
      end
    end.each(&:join)
    written = results.reject { |r| r == :none }
    %w[1 2].each_with_index do |v, k|
      reasons = written.map { |r| r[k] }.compact.tally.sort_by { |w, n| [-n, w] }.to_h
      rows << { "bench" => "m3", "set" => set, "iface" => v, "programs" => files.size,
                "rbs" => written.size, "accepted" => written.count { |r| r[k].nil? }, "reasons" => reasons }
    end
  end
end

if json
  rows.each { |r| puts JSON.generate(r) }
else
  rows.each do |r|
    pct = r["rbs"].zero? ? 0 : (100.0 * r["accepted"] / r["rbs"]).round(1)
    puts "#{r["set"]} .iface #{r["iface"]}: #{r["accepted"]} of #{r["rbs"]} RBS accepted (#{pct} %), " \
         "#{r["programs"] - r["rbs"]} of #{r["programs"]} programs give no RBS"
    r["reasons"].first(10).each { |w, n| puts format("  %5d  %s", n, w) }
  end
end
