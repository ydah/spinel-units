# frozen_string_literal: true

# hooks_check.rb -- is every runtime hook passed on to the unit that owns
# the value?
#
#   ruby tools/hooks_check.rb [--allow FILE] FORK
#
# The runtime has one hook of each kind: a global function pointer
# (`extern T (*sp_x_fn)(...)`, or a variable of a `*_fn` type, in
# FORK/lib/*.h). A hook that the compiler (FORK/src/*.c) names is one the
# generated C may set, so each unit may set its own. lib/sp_unit.c takes a
# unit's hooks off when the unit joins, and passes a call on to the unit
# that owns the value (SP_UNIT_HOOKS, SP_UNIT_VHOOKS), or handles a hook by
# name. Any other hook is the last unit's for the whole process, and has
# to be in the allow list (default test/hooks.allow: NAME and why one hook
# serves every unit, or `open:` and the gap). Prints such a hook, and exits
# 1 when one is not in the list.
here = File.expand_path("..", __dir__)
allow_path = File.join(here, "test", "hooks.allow")
args = ARGV.dup
allow_path = args.slice!(args.index("--allow"), 2)[1] if args.include?("--allow")
fork = args.shift or abort "usage: hooks_check.rb [--allow FILE] FORK"

decl = /\A\s*(?:extern\s+|SP_UNIT_STATE\(\s*)?(?:const\s+)?[A-Za-z_][\w\s*]*\(\s*\*\s*(sp_\w+)\s*\)\s*\(/
typed = /\A\s*extern\s+(sp_\w+_fn)\s+(sp_\w+)\s*;/
hooks = {}
alias_of = {}   # a hook a unit reaches by another name (`#define sp_x_hook sp_x_hook_lib`)
Dir[File.join(fork, "lib", "*.h")].sort.each do |h|
  File.foreach(h).with_index(1) do |l, n|
    if (m = l.match(/\A\s*#\s*define\s+(sp_\w+)\s+(sp_\w+_lib)\s*\z/))
      alias_of[m[1]] = m[2]
    end
    next if l.include?("typedef")
    name = l[decl, 1] || l[typed, 2]
    next unless name && name.match?(/(_fn|_hook|_hook_lib|_lib)\z/)
    hooks[name] ||= "#{File.basename(h)}:#{n}"
  end
end
compiler = Dir[File.join(fork, "src", "*.c")].map { |f| File.read(f) }.join
hooks.select! { |name, _| compiler.match?(/\b#{name}\b/) }
unit = File.read(File.join(fork, "lib", "sp_unit.c"))
passed = unit.scan(/^\s*X\(\s*\w+\s*,\s*(sp_\w+)\s*,/).flatten
# the hooks sp_unit.c handles by name, apart from the tables
passed += hooks.keys.select { |name| unit.match?(/\b#{name}\b/) }
allow = File.exist?(allow_path) ? File.readlines(allow_path).map(&:strip).reject { |l| l.empty? || l.start_with?("#") }.to_h { |l| l.split(" ", 2) } : {}
bad = 0
hooks.sort.each do |name, at|
  next if passed.include?(name) || passed.include?(alias_of[name])
  if allow[name]
    puts "allowed  #{name} (#{at}): #{allow[name]}"
  else
    puts "MISSING  #{name} (#{at}): not passed on to its unit, and not in #{File.basename(allow_path)}"
    bad += 1
  end
end
(allow.keys - hooks.keys).each { |n| puts "stale    #{n}: in #{File.basename(allow_path)}, but no header declares it" }
n = hooks.keys.count { |k| passed.include?(k) || passed.include?(alias_of[k]) }
puts "hooks-check: #{hooks.size} hooks the generated C may set, #{n} passed on, #{bad} missing"
exit(bad.zero? ? 0 : 1)
