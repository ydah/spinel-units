# frozen_string_literal: true

# stale.rb -- does a unit have to be compiled again for the interfaces it
# imports? The rule of docs/spec/manifest.md ("Compiling again").
#
#   ruby tools/stale.rb NAME.unit.json DIR
#
# DIR holds the current interface of each imported unit, UNIT.iface. Prints
# `unit NAME: up to date`, or `unit NAME: compile (REASON)` with the first
# reason. This checks the interfaces only; the driver also compiles a unit
# again when its sources, the compiler or its options change.
require "json"

module SpinelUnits
  module Stale
    # KEY => [digest, line] of the items of an .iface 2.
    def self.items(text)
      text.each_line.each_with_object({}) do |l, h|
        next unless (m = l.chomp.match(/\A# (class|module|def|inline|frozen|contract|const) (.*) d=(\h+)\z/))
        kind, rest, d = m[1], m[2], m[3]
        key = case kind
              when "class", "module" then rest.split(" ")[1]
              when "frozen" then "#{rest}@layout"
              else rest.split(" ")[0]
              end
        h[key] = [d, "#{kind} #{rest}"]
      end
    end

    def self.digest(text, group) = text[/^# digest #{group} (\h+)$/, 1]

    def self.reason(manifest, dir)
      manifest.fetch("uses", []).each do |use|
        path = File.join(dir, "#{use.fetch("unit")}.iface")
        return "#{use["unit"]} has no interface" unless File.exist?(path)
        text = File.read(path)
        return "the interface of #{use["unit"]} is not .iface 2" unless text.start_with?("# spinel-iface 2\n")
        now = items(text)
        if use["order"] && use["order"] != digest(text, "order")
          return "the order of the classes of #{use["unit"]} changed"
        end
        use.fetch("items", []).each do |it|
          cur = now[it.fetch("key")]
          return "uses #{it["key"]}, which #{use["unit"]} no longer has" if cur.nil?
          return "uses #{it["key"]}, now #{cur[1]}" if cur[0] != it.fetch("digest")
        end
        use.fetch("missing", []).each do |key|
          return "looked for #{key}, which #{use["unit"]} has now" if now.key?(key)
        end
      end
      nil
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort "usage: stale.rb NAME.unit.json DIR" unless ARGV.size == 2
  m = JSON.parse(File.read(ARGV[0]))
  r = SpinelUnits::Stale.reason(m, ARGV[1])
  puts "unit #{m.fetch("unit")}: #{r ? "compile (#{r})" : "up to date"}"
end
