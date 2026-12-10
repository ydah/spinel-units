# frozen_string_literal: true

# fingerprint.rb -- the fingerprint of an interface RBS.
#
#   ruby tools/fingerprint.rb SIG.rbs   prints a SHA-256
#
# The fingerprint is of the declarations, not of the text: comments, blank
# lines, layout and the order of the classes do not change it. A unit that
# depends on an interface is compiled again only when it changes.
require "rbs"
require "digest"
require "stringio"

module SpinelUnits
  def self.fingerprint(src)
    _, _, decls = RBS::Parser.parse_signature(src)
    out = StringIO.new
    RBS::Writer.new(out: out).write(decls.sort_by { |d| d.name.to_s })
    text = out.string.lines.reject { |l| l.strip.start_with?("#") || l.strip.empty? }.join
    Digest::SHA256.hexdigest(text)
  end
end

puts SpinelUnits.fingerprint(File.read(ARGV.fetch(0))) if $PROGRAM_NAME == __FILE__
