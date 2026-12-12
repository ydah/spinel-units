# frozen_string_literal: true

# fingerprint.rb -- the fingerprint of an interface RBS.
#
#   ruby tools/fingerprint.rb SIG.rbs   prints a SHA-256
#
# The fingerprint is of the declarations, not of the text: comments, blank
# lines, layout and the order of the declarations do not change it, nor
# the order of the declarations of a class declared twice. A unit that
# depends on an interface is compiled again only when it changes.
require "rbs"
require "digest"
require "stringio"

module SpinelUnits
  def self.fingerprint(src)
    _, _, decls = RBS::Parser.parse_signature(src)
    texts = decls.map do |d|
      out = StringIO.new
      RBS::Writer.new(out: out).write([d])
      [d.name.to_s, out.string.lines.reject { |l| l.strip.start_with?("#") || l.strip.empty? }.join]
    end
    Digest::SHA256.hexdigest(texts.sort.map(&:last).join)
  end
end

puts SpinelUnits.fingerprint(File.read(ARGV.fetch(0))) if $PROGRAM_NAME == __FILE__
