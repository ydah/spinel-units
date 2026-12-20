# frozen_string_literal: true

# run.rb -- the conformance tests of docs/spec/iface.md.
#
#   ruby test/spec/run.rb                  checks tools/fingerprint.rb
#   ruby test/spec/run.rb --write          writes the expected files again
#   ruby test/spec/run.rb --impl "SPINEL iface"
#                                          also checks another implementation
#
# Each NAME.rbs (with NAME.rb as its --src when there is one) is a case.
# NAME.iface is the interface it gives; NAME.error is the message of a
# refusal. Another implementation must accept and refuse the same cases and
# give the same items (the class, def, inline, frozen, ivar, contract and
# const lines, digests aside). A case where it may differ is listed in
# `differences` with the reason.
require "open3"
require "tmpdir"
require_relative "../../tools/fingerprint"
require_relative "../../tools/stale"

here = __dir__
write = ARGV.delete("--write")
impl = (i = ARGV.index("--impl")) ? ARGV[i + 1] : nil
known = File.readlines(File.join(here, "differences")).map(&:strip).reject { |l| l.empty? || l.start_with?("#") }.to_h { |l| l.split(" ", 2) }
fail = 0
report = ->(ok, what) { puts "#{ok ? "ok  " : "FAIL"} #{what}"; fail = 1 unless ok }

# The items of an interface of either version, digests and ids aside.
items = lambda do |text|
  text.lines.filter_map do |l|
    next unless (m = l.chomp.match(/\A# (class|module|def|inline|frozen|ivar|contract|const|interface) (.*)\z/))
    kind, rest = m[1], m[2].sub(/ d=\h+\z/, "")
    rest = rest.sub(/\A\d+ /, "") if %w[class module].include?(kind)
    kind = "contract" if kind == "interface"
    "#{kind} #{rest}"
  end.sort
end

Dir[File.join(here, "*.rbs")].sort.each do |rbs|
  name = File.basename(rbs, ".rbs")
  src = File.join(here, "#{name}.rb")
  srcs = File.exist?(src) ? [src] : []
  got = begin
    [:iface, SpinelUnits::Iface.new(File.read(rbs), path: rbs, srcs: srcs).text]
  rescue SpinelUnits::Refused => e
    [:error, "#{e.message}\n"]
  end
  want = File.join(here, "#{name}.#{got[0]}")
  other = File.join(here, "#{name}.#{got[0] == :iface ? :error : :iface}")
  if write
    File.delete(other) if File.exist?(other)
    File.write(want, got[1])
  end
  report.(File.exist?(want) && File.read(want) == got[1], "#{name} (#{got[0] == :iface ? "accepted" : "refused"})")
  next unless impl

  Dir.mktmpdir do |tmp|
    out = File.join(tmp, "out.iface")
    args = [rbs, "--unit", name, *srcs.flat_map { |s| ["--src", s] }, "-o", out]
    _, _, st = Open3.capture3("#{impl} #{args.map { |a| "'#{a}'" }.join(" ")}")
    # (an implementation of .iface 1 asks for --base)
    _, _, st = Open3.capture3("#{impl} #{(args + ["--base", "0"]).map { |a| "'#{a}'" }.join(" ")}") if st.exitstatus == 2
    theirs = st.exitstatus == 0 ? items.(File.read(out)) : :refused
    ours = got[0] == :iface ? items.(got[1]) : :refused
    if theirs == ours
      report.(true, "#{name}: --impl agrees")
      puts "     (#{name} is listed in test/spec/differences, and agrees now: remove it)" if known[name]
    elsif known[name]
      puts "ok   #{name}: --impl differs, as listed: #{known[name]}"
    else
      report.(false, "#{name}: --impl differs: #{theirs == :refused ? "it refuses" : (theirs - (ours == :refused ? [] : ours)).first(3).inspect}")
    end
  end
end
# The rule of compiling again (docs/spec/manifest.md): a unit imports geo,
# whose RBS and source go from old.* to new.*. `case` says what the unit
# recorded (use KEY, missing KEY, order) and what tools/stale.rb answers.
Dir[File.join(here, "rebuild", "*")].sort.each do |dir|
  name = File.basename(dir)
  iface = ->(v) { SpinelUnits::Iface.new(File.read(File.join(dir, "#{v}.rbs")), unit: "geo", srcs: [File.join(dir, "#{v}.rb")]).text }
  old = SpinelUnits::Stale.items(iface.("old"))
  lines = File.readlines(File.join(dir, "case"), chomp: true)
  use = { "unit" => "geo", "items" => [], "missing" => [] }
  expect = nil
  lines.each do |l|
    w, arg = l.split(" ", 2)
    case w
    when "use" then use["items"] << { "key" => arg, "digest" => old.fetch(arg)[0] }
    when "missing" then use["missing"] << arg
    when "order" then use["order"] = SpinelUnits::Stale.digest(iface.("old"), "order")
    when "expect" then expect = arg
    end
  end
  Dir.mktmpdir do |tmp|
    File.write(File.join(tmp, "geo.iface"), iface.("new"))
    r = SpinelUnits::Stale.reason({ "schema" => 2, "unit" => "shop", "uses" => [use] }, tmp)
    got = r ? "compile (#{r})" : "up to date"
    report.(got == expect, "rebuild #{name}#{got == expect ? "" : ": #{got}"}")
  end
end
exit fail
