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
require "tsort"

module SpinelUnits
  class Stub
    # A value of a class whose initialize needs a value of the class.
    class Cycle < StandardError; end

    # The methods that Ruby makes private when they are defined.
    PRIVATE = %i[initialize initialize_copy initialize_clone initialize_dup respond_to_missing?].freeze

    def initialize(src)
      _, _, decls = RBS::Parser.parse_signature(src)
      @decls = flatten(decls, nil)
      @classes = @decls.group_by(&:first).transform_values { |ds| ds.map(&:last) }
      @aliases = aliases(decls, nil)
    end

    # A class or module after its namespace, its superclass and the modules
    # it includes, so that each is defined when its stub is read.
    def stub
      deps = ->(n, &b) { dependencies(n).each(&b) }
      TSort.tsort(@classes.method(:each_key), deps).flat_map do |n|
        @classes[n].map { |d| stub_decl(n, d) }
      end.join("\n")
    end

    # One call of each public method, so that the program reaches them with
    # the types of the interface.
    def driver
      out = +""
      @classes.each do |name, decls|
        ms = decls.flat_map { |d| members(d) }.reject { |m| PRIVATE.include?(m.name) }
        var = "o_#{name.downcase.gsub("::", "_")}"
        if decls.any? { |d| d.is_a?(RBS::AST::Declarations::Class) }
          out << "#{var} = #{name}.new(#{args(initializer(name), [name])})\n"
          ms += included(decls).flat_map { |d| members(d) }.reject { |m| m.kind == :singleton }
        else
          ms = ms.select { |m| m.kind == :singleton } # a module has no instance
        end
        ms.each do |m|
          recv = m.kind == :singleton ? name : var
          out << call(recv, m) << "\n"
        end
      end
      out
    end

    private

    # [qualified name, declaration] of each class and module, nested ones too.
    def flatten(decls, ns)
      decls.flat_map do |d|
        next [] unless d.is_a?(RBS::AST::Declarations::Class) || d.is_a?(RBS::AST::Declarations::Module)
        n = ns ? "#{ns}::#{d.name}" : d.name.to_s.delete_prefix("::")
        [[n, d]] + flatten(d.members, n)
      end
    end

    # The type of each type alias, by its qualified name.
    def aliases(decls, ns)
      decls.each_with_object({}) do |d, h|
        n = ns ? "#{ns}::#{d.name}" : d.name.to_s.delete_prefix("::")
        case d
        when RBS::AST::Declarations::TypeAlias then h[n] = d.type
        when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module then h.merge!(aliases(d.members, n))
        end
      end
    end

    # The qualified name of class n of the interface, nil when it has none.
    # ponytail: a relative name is matched by its last segments, not by the
    # lexical scope of RBS; an ambiguous one is an error.
    def resolve(n)
      n = n.to_s.delete_prefix("::")
      return n if @classes.key?(n)
      found = @classes.keys.select { |k| k.end_with?("::#{n}") }
      raise "stub.rb: #{n} names #{found.join(" and ")}" if found.size > 1
      found.first
    end

    def aliased(t)
      n = t.name.to_s.delete_prefix("::")
      k = @aliases.key?(n) ? n : @aliases.keys.find { |a| a.end_with?("::#{n}") }
      raise "stub.rb: no type #{n} in the interface" unless k
      @aliases[k]
    end

    def expand(t)
      t = aliased(t) while t.is_a?(RBS::Types::Alias)
      t.respond_to?(:map_type) ? t.map_type { |x| expand(x) } : t
    end

    # t with the type aliases of the interface expanded and its names
    # qualified, as the stubs define them at the top level.
    def qualify(t)
      q = ->(x) { expand(x).map_type_name { |n, _, _| (k = resolve(n)) ? RBS::TypeName.parse(k) : n } }
      t.is_a?(RBS::MethodType) ? t.map_type(&q) : q.(t)
    end

    def dependencies(n)
      ns = n.rpartition("::").first
      names = @classes[n].flat_map do |d|
        sup = d.respond_to?(:super_class) && d.super_class ? [d.super_class.name] : []
        sup + d.members.grep(RBS::AST::Members::Include).map(&:name)
      end
      ([ns.empty? ? nil : ns] + names.map { |x| resolve(x) }).compact.uniq - [n]
    end

    # The declarations of the modules of the interface that decls include.
    def included(decls)
      decls.flat_map { |d| d.members.grep(RBS::AST::Members::Include) }
        .filter_map { |m| resolve(m.name) }.uniq.flat_map { |k| @classes[k] }
    end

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
      sup && (k = resolve(sup.name)) && initializer(k)
    end

    def stub_decl(n, d)
      kw = d.is_a?(RBS::AST::Declarations::Module) ? "module" : "class"
      sup = d.respond_to?(:super_class) && d.super_class ? " < #{resolve(d.super_class.name) || d.super_class.name}" : ""
      out = +"#{kw} #{n}#{sup}\n"
      d.members.each do |m|
        case m
        when RBS::AST::Members::Include
          out << "  include #{resolve(m.name) || m.name}\n"
        when RBS::AST::Members::Attribute
          out << stub_attribute(m, n)
        when RBS::AST::Members::MethodDefinition
          out << stub_method(m, n)
        end
      end
      out << "end\n"
    end

    def stub_attribute(m, own)
      t = qualify(m.type)
      prefix = m.kind == :singleton ? "self." : ""
      own = nil if m.kind == :singleton
      out = +""
      unless m.is_a?(RBS::AST::Members::AttrWriter)
        out << "  #: () -> #{t}\n  def #{prefix}#{m.name} = #{value(t, own)}\n"
      end
      unless m.is_a?(RBS::AST::Members::AttrReader)
        out << "  #: (#{t}) -> #{t}\n  def #{prefix}#{m.name}=(a0)\n    a0\n  end\n"
      end
      out
    end

    def stub_method(m, own)
      ft = qualify(m.overloads.first.method_type)
      fn = ft.type
      sig = "  #: #{ft}\n"
      head = m.kind == :singleton ? "self.#{m.name}" : m.name.to_s
      own = nil if m.kind == :singleton # self of a class method is the class
      names = params(fn, own)
      plist = names.empty? ? "" : "(#{names.join(", ")})"
      body = []
      if m.name == :initialize
        body << "nil"
      else
        if ft.block
          vals = block_params(ft.block).map { |t| value(t, own) }
          body << "yield #{vals.join(", ")}"
        end
        body << value(fn.return_type, own)
      end
      "#{sig}  def #{head}#{plist}\n    #{body.join("\n    ")}\n  end\n"
    end

    # The parameters of a stub of fn. An optional one defaults to a value of
    # its type. self in a stub of class own.
    def params(fn, own)
      i = -1
      pos = -> { "a#{i += 1}" }
      fn.required_positionals.map { pos.() } +
        fn.optional_positionals.map { |p| "#{pos.()} = #{value(p.type, own)}" } +
        (fn.rest_positionals ? ["*#{pos.()}"] : []) +
        fn.trailing_positionals.map { pos.() } +
        fn.required_keywords.keys.map { |k| "#{k}:" } +
        fn.optional_keywords.map { |k, p| "#{k}: #{value(p.type, own)}" } +
        (fn.rest_keywords ? ["**#{pos.()}"] : [])
    end

    # The arguments of a call of fn: a value of each parameter, one of a rest.
    def arguments(fn, seen = [])
      pos = fn.required_positionals + fn.optional_positionals + [fn.rest_positionals].compact + fn.trailing_positionals
      kw = fn.required_keywords.merge(fn.optional_keywords)
      pos.map { |p| value(p.type, nil, seen) } + kw.map { |k, p| "#{k}: #{value(p.type, nil, seen)}" }
    end

    def block_params(b)
      b.type.required_positionals.map(&:type)
    end

    def args(init, seen = [])
      return "" unless init
      arguments(init.overloads.first.method_type.type, seen).join(", ")
    end

    def call(recv, m)
      return attribute_calls(recv, m) if m.is_a?(RBS::AST::Members::Attribute)
      ft = m.overloads.first.method_type
      as = arguments(ft.type)
      a = as.join(", ")
      blk = ft.block ? " { |*xs| xs }" : ""
      name = m.name.to_s
      case name
      when /\A[A-Za-z_]\w*[?!]?\z/ then "#{recv}.#{name}#{a.empty? ? "" : "(#{a})"}#{blk}"
      when /\A[A-Za-z_]\w*=\z/ then "#{recv}.#{name.chomp("=")} = #{a}"
      when "[]" then "#{recv}[#{a}]"
      when "[]=" then "#{recv}[#{as[0...-1].join(", ")}] = #{as.last}"
      when "+@", "-@", "!", "~" then "#{name.delete("@")}#{recv}"
      else as.size == 1 ? "#{recv} #{name} #{a}" : "#{recv}.public_send(#{name.to_sym.inspect}#{as.map { |x| ", #{x}" }.join})"
      end
    end

    def attribute_calls(recv, m)
      calls = []
      calls << "#{recv}.#{m.name}" unless m.is_a?(RBS::AST::Members::AttrWriter)
      calls << "#{recv}.#{m.name} = #{value(m.type, nil)}" unless m.is_a?(RBS::AST::Members::AttrReader)
      calls.join("\n")
    end

    # One value of type t. self in a stub of class own.
    def value(t, own, seen = [])
      case t
      when RBS::Types::Bases::Bool then "true"
      when RBS::Types::Bases::Void, RBS::Types::Bases::Nil, RBS::Types::Bases::Any then "nil"
      when RBS::Types::Bases::Self, RBS::Types::Bases::Instance then "self"
      when RBS::Types::Optional
        begin
          value(t.type, own, seen)
        rescue Cycle
          "nil"
        end
      when RBS::Types::Union
        t.types.each do |x|
          return value(x, own, seen)
        rescue Cycle => e
          raise e if x.equal?(t.types.last)
        end
      when RBS::Types::Bases::Top then "nil"
      when RBS::Types::Literal then t.literal.is_a?(String) ? "+#{t.literal.inspect}" : t.literal.inspect
      when RBS::Types::Tuple then "[#{t.types.map { |x| value(x, own, seen) }.join(", ")}]"
      when RBS::Types::Record then "{ #{t.all_fields.map { |k, (x, _)| "#{k}: #{value(x, own, seen)}" }.join(", ")} }"
      when RBS::Types::ClassSingleton then resolve(t.name) || t.name.to_s.delete_prefix("::")
      when RBS::Types::Proc then "->(#{params(t.type, own).join(", ")}) { #{value(t.type.return_type, own, seen)} }"
      when RBS::Types::Alias then value(aliased(t), own, seen)
      when RBS::Types::ClassInstance
        n = t.name.to_s.delete_prefix("::")
        case n
        when "Integer" then "0"
        when "Float" then "0.0"
        when "String" then "+\"\""
        when "Symbol" then ":a"
        when "Array" then "[#{value(t.args[0], own, seen)}]"
        when "Hash" then "{ #{value(t.args[0], own, seen)} => #{value(t.args[1], own, seen)} }"
        when "Class" then "Object"
        when "Object" then "Object.new"
        when "NilClass" then "nil"
        when "TrueClass" then "true"
        when "FalseClass" then "false"
        when "Range" then "(#{value(t.args[0], own, seen)}..#{value(t.args[0], own, seen)})"
        when "Proc" then "->(*) { nil }"
        when "Regexp" then "//"
        when "Time" then "Time.at(0)"
        else
          k = resolve(n)
          raise "stub.rb: no class #{n} in the interface" unless k
          raise "stub.rb: no value of module #{k}" if @classes[k].none? { |d| d.is_a?(RBS::AST::Declarations::Class) }
          return "self" if own == k
          raise Cycle, "stub.rb: no value of #{k}: its initialize needs one" if seen.include?(k)
          "#{k}.new(#{args(initializer(k), seen + [k])})"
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
