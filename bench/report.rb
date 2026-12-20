# frozen_string_literal: true

# report.rb -- the indicators of the measurements, from the JSON rows of
# bench/m0.sh, m2.sh, m3.rb and m4.sh.
#
#   ruby bench/report.rb RESULTS.jsonl...                  a table of each file
#   ruby bench/report.rb --baseline OLD.jsonl NEW.jsonl    and fails on a regression
#
# An indicator is a ratio or a count, not a time, so that two runs on
# machines of one kind compare. A table has a column for each file, in the
# order given. With --baseline, the last file is compared with OLD: an
# indicator that is worse by more than SLACK (25 %), a count of units that
# grows, a method type that differs, or a build that failed is a regression,
# and the exit status is 1.
require "json"

SLACK = 1.25

# name => [value, better] where better is :lower, :higher or :zero
def indicators(rows)
  out = {}
  m2 = Hash.new { |h, k| h[k] = {} }
  rows.each do |r|
    case r["bench"]
    when "m0"
      out["M0 K=#{r["k"]}: whole / stubs analysis"] = [r["ratio"], :higher]
      out["M0 K=#{r["k"]}: method types that differ"] = [r["differ"], :zero]
    when "m2"
      m2[[r["k"], r["units"]]][[r["build"], r["change"]]] = r
    when "m3"
      out["M3 #{r["set"]}: RBS that .iface #{r["iface"]} accepts, %"] = [r["rbs"].zero? ? nil : (100.0 * r["accepted"] / r["rbs"]).round(1), :higher]
    when "m4"
      next if r["case"] == "same"
      out["M4 #{r["link"]}: #{r["case"]} / same"] = [r["ratio"], :lower]
    end
  end
  m2.each do |(k, n), b|
    at = "M2 K=#{k} N=#{n}"
    secs = ->(build, change) { b.dig([build, change], "seconds") }
    ratio = ->(x, y) { x && y && y.positive? ? (x / y).round(2) : nil }
    out["#{at}: cold, units / one file"] = [ratio.(secs.("units", "cold"), secs.("one-file", "cold")), :lower]
    out["#{at}: body, units / incremental"] = [ratio.(secs.("units", "body"), secs.("incremental", "body")), :lower]
    %w[add inline].each do |c|
      out["#{at}: #{c}, units / incremental"] = [ratio.(secs.("units", c), secs.("incremental", c)), :lower]
    end
    %w[body add type inline].each do |c|
      r = b[["units", c]]
      out["#{at}: #{c}, units compiled again"] = [r && r["compiled"].size, :lower] if r
    end
  end
  out
end

def worse?(now, base, better)
  return true if now.nil?
  return false if base.nil?
  case better
  when :zero then now != 0
  when :higher then now < base / SLACK
  else now.is_a?(Integer) ? now > base : now > base * SLACK
  end
end

base = (i = ARGV.index("--baseline")) ? ARGV.slice!(i, 2)[1] : nil
abort "usage: report.rb [--baseline OLD.jsonl] RESULTS.jsonl..." if ARGV.empty?
read = ->(f) { indicators(File.readlines(f).filter_map { |l| JSON.parse(l) if l.start_with?("{") }) }
files = ARGV.map { |f| [File.basename(f, ".jsonl"), read.(f)] }
names = files.flat_map { |_, h| h.keys }.uniq
puts "| indicator | #{files.map(&:first).join(" | ")} |"
puts "|---|#{"---|" * files.size}"
names.each { |n| puts "| #{n} | #{files.map { |_, h| h.dig(n, 0).nil? ? "-" : h.dig(n, 0) }.join(" | ")} |" }
exit 0 unless base

old = read.(base)
bad = files.last[1].select { |n, (v, better)| worse?(v, old.dig(n, 0), better) }
if bad.empty?
  puts "\nNo indicator is worse than in #{File.basename(base)}."
  exit 0
end
puts "\nWorse than in #{File.basename(base)}:"
bad.each { |n, (v, _)| puts "- #{n}: #{v.nil? ? "failed" : v} (was #{old.dig(n, 0).inspect})" }
exit 1
