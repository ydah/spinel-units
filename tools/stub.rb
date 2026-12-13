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
        ms = decls.flat_map { |d| members(d).map { |m| [m, name] } }.reject { |m, _| PRIVATE.include?(m.name) }
        var = "o_#{name.downcase.gsub("::", "_")}"
        if decls.any? { |d| d.is_a?(RBS::AST::Declarations::Class) }
          out << "#{var} = #{receiver(name, decls)}\n"
          ms += included(name).flat_map { |k| @classes[k].flat_map { |d| members(d).map { |m| [m, k] } } }
                              .reject { |m, _| m.kind == :singleton }
        else
          ms = ms.select { |m, _| m.kind == :singleton } # a module has no instance
        end
        ms.each do |m, ctx|
          recv = m.kind == :singleton ? name : var
          out << call(recv, m, ctx) << "\n"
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

    # [type, namespace] of each type alias, by its qualified name.
    def aliases(decls, ns)
      decls.each_with_object({}) do |d, h|
        n = ns ? "#{ns}::#{d.name}" : d.name.to_s.delete_prefix("::")
        case d
        when RBS::AST::Declarations::TypeAlias then h[n] = [d.type, n.rpartition("::").first]
        when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module then h.merge!(aliases(d.members, n))
        end
      end
    end

    # The qualified name in table of the name n written in the declaration
    # of ctx: Ruby looks in ctx, then in each namespace around it.
    def lookup(table, n, ctx)
      n = n.to_s
      return table.key?(n[2..]) ? n[2..] : nil if n.start_with?("::")
      scope = ctx.to_s.split("::")
      scope.size.downto(0) do |i|
        k = (scope.first(i) + [n]).join("::")
        return k if table.key?(k)
      end
      nil
    end

    # The qualified name of the class or module n of the interface, nil when
    # it has none.
    def resolve(n, ctx)
      lookup(@classes, n, ctx)
    end

    def outer(n)
      n.rpartition("::").first
    end

    # t, written in the declaration of ctx, with the type aliases of the
    # interface expanded and its names qualified, as the stubs define them at
    # the top level.
    def qualify(t, ctx)
      case t
      when RBS::MethodType then t.map_type { |x| qualify(x, ctx) }
      when RBS::Types::Alias
        k = lookup(@aliases, t.name, ctx)
        raise "stub.rb: no type #{t.name} in the interface" unless k
        type, ns = @aliases[k]
        qualify(type, ns)
      when RBS::Types::ClassInstance
        RBS::Types::ClassInstance.new(name: qualified(t.name, ctx), args: t.args.map { |x| qualify(x, ctx) }, location: t.location)
      when RBS::Types::ClassSingleton
        RBS::Types::ClassSingleton.new(name: qualified(t.name, ctx), location: t.location)
      when RBS::Types::Variable then RBS::Types::Bases::Any.new(location: t.location) # a stub is not generic
      else
        t.respond_to?(:map_type) ? t.map_type { |x| qualify(x, ctx) } : t
      end
    end

    def qualified(name, ctx)
      k = resolve(name, ctx)
      k ? RBS::TypeName.parse(k) : name
    end

    def dependencies(n)
      ns = outer(n)
      names = @classes[n].flat_map do |d|
        sup = d.respond_to?(:super_class) && d.super_class ? [resolve(d.super_class.name, ns)] : []
        sup + included(n)
      end
      ([@classes.key?(ns) ? ns : nil] + names).compact.uniq - [n]
    end

    # The names of the modules of the interface that class n includes.
    def included(n)
      @classes[n].flat_map { |d| d.members.grep(RBS::AST::Members::Include) }
        .filter_map { |m| resolve(m.name, n) }.uniq
    end

    def members(d)
      d.members.select { |m| m.is_a?(RBS::AST::Members::MethodDefinition) || m.is_a?(RBS::AST::Members::Attribute) }
    end

    def find_method(d, name)
      d.members.find { |m| m.is_a?(RBS::AST::Members::MethodDefinition) && m.name.to_s == name }
    end

    # The method type of the new of class n: its own `def self.new`, else its
    # initialize.
    def constructor(n)
      @classes.fetch(n, []).each do |d|
        m = d.members.find { |x| x.is_a?(RBS::AST::Members::MethodDefinition) && x.name == :new && x.kind == :singleton }
        return qualify(m.overloads.first.method_type, n) if m
      end
      initializer(n)
    end

    # The method type of the initialize of class n: of any declaration of n,
    # else of its superclass.
    def initializer(n)
      decls = @classes.fetch(n, [])
      decls.each do |d|
        m = find_method(d, "initialize")
        return qualify(m.overloads.first.method_type, n) if m
      end
      sup = decls.find { |d| d.respond_to?(:super_class) && d.super_class }&.super_class
      sup && (k = resolve(sup.name, outer(n))) && initializer(k)
    end

    def stub_decl(n, d)
      kw = d.is_a?(RBS::AST::Declarations::Module) ? "module" : "class"
      sup = d.respond_to?(:super_class) && d.super_class ? " < #{resolve(d.super_class.name, outer(n)) || d.super_class.name}" : ""
      out = +"#{kw} #{n}#{sup}\n"
      d.members.each do |m|
        case m
        when RBS::AST::Members::Include
          out << "  include #{resolve(m.name, n) || m.name}\n"
        when RBS::AST::Members::Attribute
          out << stub_attribute(m, n)
        when RBS::AST::Members::MethodDefinition
          out << stub_method(m, n)
        end
      end
      out << "end\n"
    end

    def stub_attribute(m, own)
      t = qualify(m.type, own)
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
      ft = qualify(m.overloads.first.method_type, own)
      fn = ft.type
      sig = "  #: #{ft}\n"
      head = m.kind == :singleton ? "self.#{m.name}" : m.name.to_s
      cls = own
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
        t = fn.return_type
        own_new = m.kind == :singleton && m.name == :new && t.is_a?(RBS::Types::ClassInstance) && t.name.to_s == cls
        body << (own_new ? "allocate" : value(t, own)) # a new of the class would call itself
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
      arguments(init.type, seen).join(", ")
    end

    # An instance of class n for the driver. A class of Ruby that the
    # interface reopens, as Integer, gets a value of its type, not a new.
    def receiver(n, decls)
      params = decls.map { |d| d.type_params.size }.max
      t = RBS::Types::ClassInstance.new(name: RBS::TypeName.parse(n), args: Array.new(params) { RBS::Types::Bases::Any.new(location: nil) }, location: nil)
      builtin(t, nil, []) || "#{n}.new(#{args(constructor(n), [n])})"
    end

    # The call of method m, written in the declaration of ctx, on recv.
    def call(recv, m, ctx)
      return attribute_calls(recv, m, ctx) if m.is_a?(RBS::AST::Members::Attribute)
      ft = qualify(m.overloads.first.method_type, ctx)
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

    def attribute_calls(recv, m, ctx)
      t = qualify(m.type, ctx)
      calls = []
      calls << "#{recv}.#{m.name}" unless m.is_a?(RBS::AST::Members::AttrWriter)
      calls << "#{recv}.#{m.name} = #{value(t, nil)}" unless m.is_a?(RBS::AST::Members::AttrReader)
      calls.join("\n")
    end

    # The i-th type argument of t, untyped when t has none, as `Array` alone.
    def arg(t, i)
      t.args[i] || RBS::Types::Bases::Any.new(location: nil)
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
      when RBS::Types::ClassSingleton then t.name.to_s.delete_prefix("::")
      when RBS::Types::Proc then "->(#{params(t.type, own).join(", ")}) { #{value(t.type.return_type, own, seen)} }"
      when RBS::Types::ClassInstance
        n = t.name.to_s.delete_prefix("::")
        builtin(t, own, seen) || begin
          k = resolve(n, nil)
          raise "stub.rb: no class #{n} in the interface" unless k
          raise "stub.rb: no value of module #{k}" if @classes[k].none? { |d| d.is_a?(RBS::AST::Declarations::Class) }
          return "self" if own == k
          raise Cycle, "stub.rb: no value of #{k}: its initialize needs one" if seen.include?(k)
          "#{k}.new(#{args(constructor(k), seen + [k])})"
        end
      else
        raise "stub.rb: no value for #{t}"
      end
    end

    # A value of t, an instance of a class of Ruby; nil for another class.
    def builtin(t, own, seen)
      case t.name.to_s.delete_prefix("::")
      when "Integer" then "0"
      when "Float" then "0.0"
      when "String" then "+\"\""
      when "Symbol" then ":a"
      when "Array" then "[#{value(arg(t, 0), own, seen)}]"
      when "Hash" then "{ #{value(arg(t, 0), own, seen)} => #{value(arg(t, 1), own, seen)} }"
      when "Class" then "Object"
      when "Object" then "Object.new"
      when "NilClass" then "nil"
      when "TrueClass" then "true"
      when "FalseClass" then "false"
      when "Range" then "(#{value(arg(t, 0), own, seen)}..#{value(arg(t, 0), own, seen)})"
      when "Proc" then "->(*) { nil }"
      when "Regexp" then "//"
      when "Time" then "Time.at(0)"
      when "Rational" then "0r"
      when "Complex" then "0i"
      when "IO" then "$stdout"
      when "File" then "File.new(__FILE__)"
      when "Method" then "0.method(:to_s)"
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
