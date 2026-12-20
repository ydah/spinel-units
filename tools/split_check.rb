# frozen_string_literal: true

# split_check.rb -- split each test program into two units, link them, and
# compare what the program prints with what it prints as one program.
#
#   ruby tools/split_check.rb [-j N] [--sample K] [--triage FILE] FORK [FILE.rb...]
#
# FORK is a built checkout of the fork (bin/spinel, spinel iface, spinel
# link); the programs default to FORK/test/*.rb. --sample K takes every
# K-th program. A program is split this way:
#
#   lib   its top-level classes and modules, with the RBS that
#         `spinel --emit-rbs` infers for them as its interface;
#   main  the rest of it, which uses lib.
#
# A program is skipped (with the reason) when it has no .expected, reads
# stdin or arguments, has no class, reopens a builtin class, runs code in
# a class body, has classes that read a top-level method or constant, or
# changes a class outside its body (`def K.m`, `K.define_method`,
# `class << K`, a reopening inside an `if`), uses a global variable in
# both parts (each unit has its own), or reads its own file (`__FILE__`,
# `$0`, `DATA`); a top-level `require` goes to both parts;
# and when spinel iface refuses the inferred RBS (the reasons are the
# refusals of the boundary, as M3 counts them). Otherwise the program
# passes when the units print its .expected.
#
# A failure the triage file (default test/split/triage) lists is known. A
# line of it is `NAME WHERE` for one program, or `/REGEXP/ WHERE` for the
# failures whose reason matches; WHERE is a W entry of
# docs/spinel-workarounds.md or the fix it waits for. The exit status is 1
# when a failure is not known.
require "prism"
require "open3"
require "tmpdir"
require "timeout"

module SpinelUnits
  module Split
    module_function

    BUILTIN = Object.constants.map(&:to_s).to_h { |c| [c, true] }
    QUIET = [Prism::DefNode, Prism::AliasMethodNode, Prism::ConstantWriteNode, Prism::ClassNode,
             Prism::ModuleNode, Prism::SingletonClassNode, Prism::StringNode].freeze
    QUIET_CALLS = %w[attr_reader attr_writer attr_accessor include extend prepend private public protected
                     module_function alias_method private_constant private_class_method public_class_method].freeze

    # [lib, main] sources, or a reason to skip.
    def split(src)
      res = Prism.parse(src)
      return "does not parse" unless res.success?
      stmts = res.value.statements.body
      lines = src.lines
      text = ->(n) { lines[(n.location.start_line - 1)..(n.location.end_line - 1)].join }
      classes = stmts.select { |n| n.is_a?(Prism::ClassNode) || n.is_a?(Prism::ModuleNode) }
      return "has no class" if classes.empty?
      names = classes.map { |n| n.constant_path.slice.delete_prefix("::") }
      return "reopens a builtin class (#{names.find { |c| BUILTIN[c.split("::")[0]] }})" if names.any? { |c| BUILTIN[c.split("::")[0]] }
      (r = absolute_builtin(res.value)) && (return "reopens a builtin class (#{r})")
      return "shares a line between a class and other code" if classes.any? { |c| stmts.any? { |o| o != c && o.location.start_line <= c.location.end_line && o.location.end_line >= c.location.start_line } }
      classes.each { |c| (r = loud(c)) && (return "runs code in a class body (#{r})") }
      (r = outside(stmts - classes, names)) && (return "changes a class outside its body (#{r})")
      top_defs = stmts.grep(Prism::DefNode).map { |d| d.name.to_s }
      top_consts = stmts.grep(Prism::ConstantWriteNode).map { |d| d.name.to_s }
      classes.each do |c|
        if (r = reads(c, top_defs, top_consts))
          return "a class reads the top-level #{r}"
        end
      end
      gl = globals(classes)
      shared = globals(stmts - classes) & gl
      return "lib and main share a global variable (#{shared.first})" unless shared.empty?
      return "reads its own file (#{src[/__FILE__|__dir__|\$0|\$PROGRAM_NAME|DATA\b/]})" if src.match?(/__FILE__|__dir__|\$0\b|\$PROGRAM_NAME|^__END__$/)
      # a top-level require serves both parts
      reqs = (stmts - classes).select { |n| n.is_a?(Prism::CallNode) && n.receiver.nil? && %w[require require_relative].include?(n.name.to_s) }
      lib = reqs.map(&text).join + classes.map(&text).join
      main = (stmts - classes).map(&text).join
      modules = classes.select { |n| n.is_a?(Prism::ModuleNode) }.map { |n| n.constant_path.slice.delete_prefix("::") }
      [lib, main, names, modules]
    end

    META = %w[define_method define_singleton_method class_eval class_exec module_eval module_exec instance_eval
              instance_exec attr_reader attr_writer attr_accessor include extend prepend alias_method send
              public_send remove_method undef_method const_set private public].freeze

    # A `def K.m` or a `K.define_method` of a class K of names, outside it.
    def outside(stmts, names)
      stack = stmts.dup
      until stack.empty?
        n = stack.pop
        if (n.is_a?(Prism::ClassNode) || n.is_a?(Prism::ModuleNode)) && names.include?(n.constant_path.slice.delete_prefix("::"))
          return "reopens #{n.constant_path.slice} inside other code"
        end
        if n.is_a?(Prism::SingletonClassNode) && names.include?(n.expression.slice.delete_prefix("::"))
          return "class << #{n.expression.slice}"
        end
        recv = n.respond_to?(:receiver) ? n.receiver : nil
        if recv && (recv.is_a?(Prism::ConstantReadNode) || recv.is_a?(Prism::ConstantPathNode)) && names.include?(recv.slice.delete_prefix("::"))
          return "def #{recv.slice}.#{n.name}" if n.is_a?(Prism::DefNode)
          return "#{recv.slice}.#{n.name}" if n.is_a?(Prism::CallNode) && META.include?(n.name.to_s)
        end
        stack.concat(n.compact_child_nodes)
      end
      nil
    end

    # The global variables the nodes read or write; a unit has its own.
    def globals(nodes)
      out = []
      stack = nodes.dup
      until stack.empty?
        n = stack.pop
        out << n.name.to_s if n.respond_to?(:name) && n.class.name.start_with?("Prism::GlobalVariable")
        stack.concat(n.compact_child_nodes)
      end
      out.uniq - %w[$stdout $stderr $stdin $0 $PROGRAM_NAME $, $/ $; $! $@ $~ $_ $1 $2 $3 $4 $5 $6 $7 $8 $9]
    end

    # A `class ::Array` nested in another class or module, or a `class
    # Array` in a block or a method, outside any class.
    def absolute_builtin(node)
      stack = [[node, false]]
      until stack.empty?
        n, inside = stack.pop
        if n.is_a?(Prism::ClassNode) || n.is_a?(Prism::ModuleNode)
          path = n.constant_path.slice
          c = path.delete_prefix("::").split("::")[0]
          return c if BUILTIN[c] && (path.start_with?("::") || !inside)
          inside = true
        end
        n.compact_child_nodes.each { |k| stack << [k, inside] }
      end
      nil
    end

    # The first statement of a class body that does more than define.
    def loud(node)
      body = node.body
      return nil if body.nil?
      body.body.each do |s|
        next if QUIET.any? { |k| s.is_a?(k) }
        next if s.is_a?(Prism::CallNode) && s.receiver.nil? && QUIET_CALLS.include?(s.name.to_s)
        return s.slice.lines.first.strip[0, 40]
      end
      body.body.each { |s| (r = loud(s)) && (return r) if s.is_a?(Prism::ClassNode) || s.is_a?(Prism::ModuleNode) }
      nil
    end

    def reads(node, defs, consts)
      stack = [node]
      until stack.empty?
        n = stack.pop
        return "method #{n.name}" if n.is_a?(Prism::CallNode) && n.receiver.nil? && defs.include?(n.name.to_s)
        return "constant #{n.name}" if n.is_a?(Prism::ConstantReadNode) && consts.include?(n.name.to_s)
        stack.concat(n.compact_child_nodes)
      end
      nil
    end

    # The declarations of the RBS for the classes in names. spinel
    # --emit-rbs writes a module as a class (W13), and methods the compiler
    # made (`f#pf`, `__inc 0 v`, `__to_enum_each`, W14): the source says
    # which is a module, and which methods it defines.
    def lib_rbs(rbs, names, modules, src)
      out = +""
      keep = false
      rbs.each_line do |l|
        if (m = l.match(/\A(?:class|module) ([A-Z][\w:]*)/))
          keep = names.include?(m[1])
          l = "module #{m[1]}\n" if modules.include?(m[1])
        end
        if (m = l.match(/\A\s+def (?:self\.)?([^:]+):/))
          name = m[1].strip
          next if name.match?(/[\s#]/) || (name.start_with?("__") && !src.match?(/def (self\.)?#{Regexp.escape(name)}\b/))
        end
        out << l if keep
        keep = false if l.start_with?("end")
      end
      out
    end

    def run(cmd, chdir:, timeout: 300)
      out = +""
      st = nil
      Open3.popen2e(*cmd, chdir: chdir, pgroup: true) do |i, o, t|
        i.close
        reader = Thread.new { out << o.read }
        unless t.join(timeout)
          Process.kill("KILL", -t.pid) rescue nil
          t.join
        end
        reader.join
        st = t.value
      end
      [out, st&.success? ? 0 : 1]
    end

    # The line of a failed link that says why: spinel's, else the C compiler's.
    def why(out)
      ls = out.lines.map(&:strip)
      if (sym = out[/^\s*"_?(\w+)", referenced from/, 1] || out[/undefined reference to `(\w+)'/, 1])
        return "cc: undefined symbol #{sym}"
      end
      l = ls.find { |x| x.start_with?("spinel") && !x.include?("failed: ") && !x.include?("warning:") } ||
          ls.find { |x| x.include?("error:") }&.sub(/\A.*?error: /, "cc: ") || ls.last.to_s
      l.sub(/\A(spinel( link)?: )+/, "").sub(%r{\A\./(lib|main)\.rb:\d+: }, "\\1: ")[0, 200]
    end

    # PASS, SKIP or FAIL, and why.
    def check(fork, path, tmp)
      name = File.basename(path, ".rb")
      dir = File.dirname(path)
      exp = "#{path}.expected"
      return ["SKIP", "no .expected"] unless File.exist?(exp)
      return ["SKIP", "reads stdin or arguments"] if File.exist?("#{path}.stdin") || File.exist?("#{path}.args")
      r = split(File.read(path))
      return ["SKIP", r] if r.is_a?(String)
      lib, main, names, modules = r
      d = File.join(tmp, name)
      Dir.mkdir(d)
      spinel = File.join(fork, "bin", "spinel")
      out, rc = run([spinel, path, "--emit-rbs", "-o", File.join(d, "whole.rbs")], chdir: dir)
      return ["SKIP", "spinel refuses the program"] unless rc.zero?
      File.write(File.join(d, "lib.rbs"), lib_rbs(File.read(File.join(d, "whole.rbs")), names, modules, lib))
      File.write(File.join(d, "lib.rb"), lib)
      File.write(File.join(d, "main.rb"), main)
      out, rc = run([spinel, "iface", "lib.rbs", "--unit", "lib", "--base", "100", "--src", "lib.rb", "-o", "lib.iface"], chdir: d)
      return ["SKIP", "boundary: #{out.lines.first.to_s.strip.sub(/\Aspinel iface: (lib\.rbs:\d+: )?/, "")[0, 60]}"] unless rc.zero?
      File.write(File.join(d, "app.plan"), "unit lib lib.rb 100 iface=lib.rbs\nunit main main.rb 2000 use=lib\n")
      out, rc = run([spinel, "link", "--plan", "app.plan", "-o", "app"], chdir: d)
      return ["FAIL", "link: #{why(out)}"] unless rc.zero?
      got, = run([File.join(d, "app")], chdir: dir, timeout: 10)
      want = File.read(exp)
      return ["PASS", ""] if got == want
      g = got.lines
      i = want.lines.each_with_index.find { |l, k| g[k] != l }&.last || want.lines.size
      ["FAIL", "output: #{(g[i] || "(ends)").strip[0, 100]}"]
    ensure
      FileUtils.rm_rf(d) if d && !ENV["SPLIT_KEEP"]
    end
  end
end

if $PROGRAM_NAME == __FILE__
  require "fileutils"
  jobs = 4
  sample = 1
  triage_path = File.expand_path("../test/split/triage", __dir__)
  args = ARGV.dup
  while args.first&.start_with?("-")
    case args.shift
    when "-j" then jobs = Integer(args.shift)
    when "--sample" then sample = Integer(args.shift)
    when "--triage" then triage_path = args.shift
    else abort "usage: split_check.rb [-j N] [--sample K] [--triage FILE] FORK [FILE.rb...]"
    end
  end
  fork = File.expand_path(args.shift || abort("split_check.rb: no FORK"))
  files = args.empty? ? Dir[File.join(fork, "test", "*.rb")].sort : args.map { |f| File.expand_path(f) }
  files = files.each_slice(sample).map(&:first) if sample > 1
  triage = File.exist?(triage_path) ? File.readlines(triage_path).map(&:strip).reject { |l| l.empty? || l.start_with?("#") }.map { |l| l.match(%r{\A(/.*/|\S+)\s+(.*)\z}).captures } : []
  known = lambda do |n, why|
    triage.find { |k, _| k.start_with?("/") ? why.match?(Regexp.new(k[1..-2])) : k == n }&.last
  end
  results = {}
  q = Queue.new
  files.each { |f| q << f }
  Dir.mktmpdir("spinel-split") do |tmp|
    Array.new(jobs) do
      Thread.new do
        while (f = (q.pop(true) rescue nil))
          r = begin
            SpinelUnits::Split.check(fork, f, tmp)
          rescue StandardError => e
            ["FAIL", "split_check.rb: #{e.message[0, 80]}"]
          end
          results[File.basename(f, ".rb")] = r
        end
      end
    end.each(&:join)
  end
  unknown = 0
  results.sort.each do |n, (s, why)|
    next unless s == "FAIL"
    if (w = known.(n, why))
      puts "FAIL #{n} (#{why}) -- #{w}"
    else
      puts "FAIL #{n} (#{why})"
      unknown += 1
    end
  end
  skips = results.values.select { |s, _| s == "SKIP" }.map { |_, w| w.sub(/ \(.*\)\z/, "").sub(/\Aboundary: .*/) { |b| b[0, 50] } }.tally
  puts "skipped:"
  skips.sort_by { |_, c| -c }.each { |w, c| puts "  #{c} #{w}" }
  c = results.values.map(&:first).tally
  puts "split-check: #{c["PASS"].to_i} passed, #{c["FAIL"].to_i} failed (#{unknown} not in the triage), #{c["SKIP"].to_i} skipped"
  stale = triage.map(&:first).reject { |k| k.start_with?("/") }.select { |n| results[n] && results[n][0] != "FAIL" }
  puts "the triage lists #{stale.join(", ")}, which no longer fail" unless stale.empty?
  exit(unknown.zero? ? 0 : 1)
end
