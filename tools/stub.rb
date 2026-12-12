# frozen_string_literal: true

# stub.rb -- Ruby stubs and drivers from an interface RBS (milestone M0).
#
#   ruby tools/stub.rb stub   SIG.rbs > stub.rb     classes with no bodies
#   ruby tools/stub.rb driver SIG.rbs > driver.rb   one call of each method
#
# A stub method has its type pinned with inline RBS and answers one value
# of its return type: 0 for Integer, [0] for Array[Integer]. An empty Array
# or Hash has no element type, so a stub never answers one. A method with
# a block yields one value of each block parameter.
require "rbs"

module SpinelUnits
  class Stub
    def initialize(src)
      _, _, @decls = RBS::Parser.parse_signature(src)
      @classes = @decls.group_by { |d| d.name.to_s }
    end

    def stub
      @decls.map { |d| stub_decl(d) }.join("\n")
    end

    # One call of each public method, so that the program reaches them with
    # the types of the interface.
    def driver
      out = +""
      @decls.each do |d|
        next unless d.is_a?(RBS::AST::Declarations::Class)
        name = d.name.to_s
        init = initializer(name)
        var = "o_#{name.downcase.gsub("::", "_")}"
        out << "#{var} = #{name}.new(#{args(init)})\n"
        members(d).each do |m|
          next if m.name == :initialize
          recv = m.kind == :singleton ? name : var
          out << call(recv, m) << "\n"
        end
      end
      out
    end

    private

    def members(d)
      d.members.select { |m| m.is_a?(RBS::AST::Members::MethodDefinition) || m.is_a?(RBS::AST::Members::Attribute) }
    end

    def method(d, name)
      d.members.find { |m| m.is_a?(RBS::AST::Members::MethodDefinition) && m.name.to_s == name }
    end

    # The initialize of class n: of any declaration of n, else of its
    # superclass.
    def initializer(n)
      decls = @classes.fetch(n, [])
      decls.each do |d|
        m = method(d, "initialize")
        return m if m
      end
      sup = decls.find { |d| d.respond_to?(:super_class) && d.super_class }&.super_class
      sup && initializer(sup.name.to_s.delete_prefix("::"))
    end

    def stub_decl(d)
      kw = d.is_a?(RBS::AST::Declarations::Module) ? "module" : "class"
      sup = d.respond_to?(:super_class) && d.super_class ? " < #{d.super_class.name}" : ""
      out = +"#{kw} #{d.name}#{sup}\n"
      d.members.each do |m|
        case m
        when RBS::AST::Members::Include
          out << "  include #{m.name}\n"
        when RBS::AST::Members::Attribute
          out << stub_attribute(m, d)
        when RBS::AST::Members::MethodDefinition
          out << stub_method(m, d)
        end
      end
      out << "end\n"
    end

    def stub_attribute(m, d)
      prefix = m.kind == :singleton ? "self." : ""
      d = nil if m.kind == :singleton
      out = +""
      unless m.is_a?(RBS::AST::Members::AttrWriter)
        out << "  #: () -> #{m.type}\n  def #{prefix}#{m.name} = #{value(m.type, d)}\n"
      end
      unless m.is_a?(RBS::AST::Members::AttrReader)
        out << "  #: (#{m.type}) -> #{m.type}\n  def #{prefix}#{m.name}=(a0)\n    a0\n  end\n"
      end
      out
    end

    def stub_method(m, d)
      ft = m.overloads.first.method_type
      fn = ft.type
      sig = "  #: #{ft}\n"
      head = m.kind == :singleton ? "self.#{m.name}" : m.name.to_s
      d = nil if m.kind == :singleton # self of a class method is the class
      names = params(fn, d)
      plist = names.empty? ? "" : "(#{names.join(", ")})"
      body = []
      if m.name == :initialize
        body << "nil"
      else
        if ft.block
          vals = block_params(ft.block).map { |t| value(t, d) }
          body << "yield #{vals.join(", ")}"
        end
        body << value(fn.return_type, d)
      end
      "#{sig}  def #{head}#{plist}\n    #{body.join("\n    ")}\n  end\n"
    end

    # The parameters of a stub of fn. An optional one defaults to a value of
    # its type. self in a stub of class d.
    def params(fn, d)
      i = -1
      pos = -> { "a#{i += 1}" }
      fn.required_positionals.map { pos.() } +
        fn.optional_positionals.map { |p| "#{pos.()} = #{value(p.type, d)}" } +
        (fn.rest_positionals ? ["*#{pos.()}"] : []) +
        fn.trailing_positionals.map { pos.() } +
        fn.required_keywords.keys.map { |k| "#{k}:" } +
        fn.optional_keywords.map { |k, p| "#{k}: #{value(p.type, d)}" } +
        (fn.rest_keywords ? ["**#{pos.()}"] : [])
    end

    # The arguments of a call of fn: a value of each parameter, one of a rest.
    def arguments(fn)
      pos = fn.required_positionals + fn.optional_positionals + [fn.rest_positionals].compact + fn.trailing_positionals
      kw = fn.required_keywords.merge(fn.optional_keywords)
      (pos.map { |p| value(p.type, nil) } + kw.map { |k, p| "#{k}: #{value(p.type, nil)}" }).join(", ")
    end

    def block_params(b)
      b.type.required_positionals.map(&:type)
    end

    def args(init)
      return "" unless init
      arguments(init.overloads.first.method_type.type)
    end

    def call(recv, m)
      return attribute_calls(recv, m) if m.is_a?(RBS::AST::Members::Attribute)
      ft = m.overloads.first.method_type
      a = arguments(ft.type)
      blk = ft.block ? " { |*xs| xs }" : ""
      name = m.name.to_s
      if name.end_with?("=")
        "#{recv}.#{name.chomp("=")} = #{a}"
      else
        "#{recv}.#{name}#{a.empty? ? "" : "(#{a})"}#{blk}"
      end
    end

    def attribute_calls(recv, m)
      calls = []
      calls << "#{recv}.#{m.name}" unless m.is_a?(RBS::AST::Members::AttrWriter)
      calls << "#{recv}.#{m.name} = #{value(m.type, nil)}" unless m.is_a?(RBS::AST::Members::AttrReader)
      calls.join("\n")
    end

    # One value of type t. self in a stub of class d.
    def value(t, d)
      case t
      when RBS::Types::Bases::Bool then "true"
      when RBS::Types::Bases::Void, RBS::Types::Bases::Nil, RBS::Types::Bases::Any then "nil"
      when RBS::Types::Bases::Self, RBS::Types::Bases::Instance then "self"
      when RBS::Types::Optional then value(t.type, d)
      when RBS::Types::Union then value(t.types.first, d)
      when RBS::Types::ClassInstance
        n = t.name.to_s.delete_prefix("::")
        case n
        when "Integer" then "0"
        when "Float" then "0.0"
        when "String" then "+\"\""
        when "Symbol" then ":a"
        when "Array" then "[#{value(t.args[0], d)}]"
        when "Hash" then "{ #{value(t.args[0], d)} => #{value(t.args[1], d)} }"
        when "Class" then "Object"
        else
          return "self" if d && d.name.to_s == n
          raise "stub.rb: no class #{n} in the interface" unless @classes.key?(n)
          "#{n}.new(#{args(initializer(n))})"
        end
      else
        raise "stub.rb: no value for #{t}"
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  mode, path = ARGV
  s = SpinelUnits::Stub.new(File.read(path))
  case mode
  when "stub" then print s.stub
  when "driver" then print s.driver
  else abort "usage: stub.rb stub|driver SIG.rbs"
  end
end
