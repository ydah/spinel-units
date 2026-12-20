# frozen_string_literal: true

# fingerprint.rb -- the interface (.iface 2) of an RBS and its fingerprints,
# as docs/spec/iface.md defines them.
#
#   ruby tools/fingerprint.rb SIG.rbs        prints the api fingerprint
#   ruby tools/fingerprint.rb --iface [--unit NAME] [--src FILE]... SIG.rbs
#                                            prints the interface
#
# `spinel iface` of the fork is the implementation the compiler uses. This
# one is written apart from it, on the parser of the rbs gem, so that
# test/spec can check the two against each other.
#
# Exit status: 0 written, 1 refused (the message says why), 2 usage.
require "rbs"
require "prism"
require "digest"

module SpinelUnits
  class Refused < StandardError; end

  class Iface
    Klass = Struct.new(:kind, :name, :super_name, :index, :frozen, :inline, :ivars)
    Meth = Struct.new(:owner, :single, :name, :type, :ret, :inline, :line)
    Const = Struct.new(:name, :type, :ns)
    Contract = Struct.new(:name)

    attr_reader :unit

    def initialize(src, path: "sig.rbs", unit: nil, srcs: [])
      @path = File.basename(path)
      @src = src
      @unit = unit || @path.sub(/\..*\z/, "")
      refuse("--unit #{@unit}: the name must be a C identifier") unless @unit.match?(/\A[A-Za-z_]\w*\z/)
      @srcs = srcs
      @classes = []
      @entries = []
      @aliases = {}
      begin
        _, _, decls = RBS::Parser.parse_signature(src)
      rescue RBS::ParsingError => e
        refuse("#{@path}: #{e.message}")
      end
      collect_aliases(decls, "")
      walk(decls, "")
      new_of_initialize
    end

    # The fingerprint of a group: api, layout, inline or order.
    def digest(group)
      return sha(@classes.map { |k| k.name + "\n" }.join) if group == :order
      sha(items.select { |i| i[:group] == group }.map { |i| i[:digest] }.sort.map { |d| d + "\n" }.join)
    end

    def text
      out = +"# spinel-iface 2\n# unit #{@unit}\n"
      %i[api layout inline order].each { |g| out << "# digest #{g} #{digest(g)}\n" }
      items.each { |i| out << "# #{i[:line]}#{i[:digest] ? " d=#{i[:digest]}" : ""}\n" }
      @src.each_line do |l|
        s = l.strip
        out << "#rbs #{l.chomp}\n" unless s.empty? || s.start_with?("#")
      end
      sources.each { |key, body| out << "# source #{key}\n" << body }
      out
    end

    private

    def refuse(msg) = raise(Refused, msg)
    def sha(s) = Digest::SHA256.hexdigest(s)
    def at(node) = "#{@path}:#{node.location&.start_line}"

    # --- reading the RBS ---------------------------------------------------

    def collect_aliases(decls, ns)
      decls.each do |d|
        case d
        when RBS::AST::Declarations::TypeAlias
          name = d.name.to_s.delete_prefix("::")
          @aliases[name] ||= d
          @aliases["#{ns}::#{name}"] = d unless ns.empty?
        when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module
          collect_aliases(d.members, qualify(d.name, ns))
        end
      end
    end

    def qualify(name, ns)
      s = name.to_s
      return s.delete_prefix("::") if s.start_with?("::") || ns.empty?
      "#{ns}::#{s}"
    end

    def walk(decls, ns)
      decls.each do |d|
        case d
        when RBS::AST::Declarations::TypeAlias
          next
        when RBS::AST::Declarations::Global
          refuse("#{at(d)}: a global variable (#{d.name}) is not part of a unit boundary")
        when RBS::AST::Declarations::Constant
          @entries << Const.new(qualify(d.name, ns), d.type, ns)
        when RBS::AST::Declarations::Interface
          refuse("#{at(d)}: an interface inside a class") unless ns.empty?
          name = d.name.to_s.delete_prefix("::")
          @entries << Contract.new(name)
          members(d, name, nil)
        when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module
          klass(d, ns)
        else
          refuse("#{at(d)}: not understood: #{d.class.name.split("::").last}")
        end
      end
    end

    def klass(d, ns)
      kind = d.is_a?(RBS::AST::Declarations::Class) ? "class" : "module"
      name = qualify(d.name, ns)
      notes = d.annotations.map(&:string)
      refuse("#{at(d)}: a generic class is not supported at a unit boundary: #{name}") unless d.type_params.empty?
      refuse("#{at(d)}: #{name} is declared twice") if @classes.any? { |k| k.name == name }
      refuse("#{at(d)}: a transparent class: only a module can be %a{spinel:inline}") if kind == "class" && notes.include?("spinel:inline")
      refuse("#{at(d)}: only a class can be %a{spinel:frozen}") if kind == "module" && notes.include?("spinel:frozen")
      sup = kind == "class" && d.super_class ? d.super_class.name : nil
      sup = sup.absolute? ? sup.to_s.delete_prefix("::") : resolve(sup, ns) if sup
      k = Klass.new(kind, name, sup, @classes.size, notes.include?("spinel:frozen"), notes.include?("spinel:inline"), [])
      @classes << k
      @entries << k
      members(d, name, k)
    end

    def members(d, owner, k)
      d.members.each do |m|
        case m
        when RBS::AST::Members::MethodDefinition
          refuse("#{at(m)}: `def self?.` is not supported at a unit boundary") if m.kind == :singleton_instance
          refuse("#{at(m)}: an overload is not supported at a unit boundary; write one signature with a union") if m.overloads.size > 1 || m.overloading?
          refuse("#{at(m)}: a private method is not part of a unit boundary; leave it out of the interface") if m.visibility == :private
          inline = (k&.inline || m.annotations.map(&:string).include?("spinel:inline")) ? true : false
          @entries << Meth.new(owner, m.kind == :singleton, m.name.to_s, m.overloads.first.method_type, nil, inline, m.location&.start_line)
        when RBS::AST::Members::AttrReader, RBS::AST::Members::AttrWriter, RBS::AST::Members::AttrAccessor
          single = m.kind == :singleton
          inline = k&.inline ? true : false
          @entries << Meth.new(owner, single, m.name.to_s, [:reader, m.type], nil, inline, nil) unless m.is_a?(RBS::AST::Members::AttrWriter)
          @entries << Meth.new(owner, single, "#{m.name}=", [:writer, m.type], nil, inline, nil) unless m.is_a?(RBS::AST::Members::AttrReader)
        when RBS::AST::Members::InstanceVariable
          # the layout of a frozen class; any other class's ivars are its own detail
          k.ivars << [m.name.to_s, m.type] if k&.frozen
        when RBS::AST::Members::Include, RBS::AST::Members::Extend, RBS::AST::Members::Prepend,
             RBS::AST::Members::ClassInstanceVariable, RBS::AST::Members::ClassVariable
          next
        when RBS::AST::Members::Private
          refuse("#{at(m)}: a private method is not part of a unit boundary; leave it out of the interface")
        when RBS::AST::Members::Public
          next
        when RBS::AST::Declarations::Base
          refuse("#{at(m)}: a declaration inside an interface") if k.nil?
          walk([m], owner)
        else
          refuse("#{at(m)}: not understood: #{m.class.name.split("::").last}")
        end
      end
    end

    # `initialize` is called through `new`, a singleton method of the class.
    # A frozen class keeps it: a subclass in another unit calls it by super.
    def new_of_initialize
      @entries.each_with_index do |e, i|
        next unless e.is_a?(Meth) && e.name == "initialize" && !e.single
        k = @classes.find { |c| c.name == e.owner }
        next if k.nil? || k.frozen
        @entries[i] = Meth.new(e.owner, true, "new", e.type, e.owner, e.inline, e.line)
      end
    end

    # --- types --------------------------------------------------------------

    def type(t, ns) = plain(norm(t, ns).to_s)
    def plain(s) = s.gsub(/(?<![\w:])::/, "")

    # t with its aliases expanded, the names of its parameters dropped, and
    # a class of this RBS named in full (`Point` in Shapes to Shapes::Point).
    def norm(t, ns, depth = 0)
      refuse("#{@path}: a type alias that expands without end") if depth > 64
      case t
      when RBS::Types::ClassInstance
        t = RBS::Types::ClassInstance.new(name: RBS::TypeName.parse(resolve(t.name, ns)), args: t.args, location: nil) unless t.name.absolute?
        t.map_type { |x| norm(x, ns, depth + 1) }
      when RBS::Types::Alias
        d = @aliases[t.name.to_s.delete_prefix("::")]
        refuse("#{@path}: no type alias #{t.name}") unless d
        body = d.type
        body = body.sub(RBS::Substitution.build(d.type_params.map(&:name), t.args)) unless d.type_params.empty?
        norm(body, ns, depth + 1)
      when RBS::Types::Proc
        RBS::Types::Proc.new(type: func(t.type, ns, depth), block: t.block && block(t.block, ns, depth), location: nil)
      else
        t.respond_to?(:map_type) ? t.map_type { |x| norm(x, ns, depth + 1) } : t
      end
    end

    # The class a relative name in namespace ns names, by Ruby's lexical
    # lookup among the classes of this RBS; any other name as it is.
    def resolve(name, ns)
      parts = ns.split("::")
      parts.size.downto(0) do |i|
        full = (parts.first(i) + [name.to_s]).join("::")
        return full if @classes.any? { |k| k.name == full }
      end
      name.to_s
    end

    def func(f, ns, depth = 0)
      refuse("#{@path}: an untyped parameter list `(?)` is not supported at a unit boundary") unless f.is_a?(RBS::Types::Function)
      f = f.map_type { |x| norm(x, ns, depth + 1) }
      un = ->(p) { p && RBS::Types::Function::Param.new(type: p.type, name: nil) }
      f.update(required_positionals: f.required_positionals.map(&un), optional_positionals: f.optional_positionals.map(&un),
               rest_positionals: un.(f.rest_positionals), trailing_positionals: f.trailing_positionals.map(&un),
               required_keywords: f.required_keywords.transform_values(&un), optional_keywords: f.optional_keywords.transform_values(&un),
               rest_keywords: un.(f.rest_keywords))
    end

    def block(b, ns, depth = 0)
      RBS::Types::Block.new(type: func(b.type, ns, depth), required: b.required, self_type: nil)
    end

    def params(f)
      ps = f.required_positionals.map { |p| plain(p.type.to_s) }
      ps += f.optional_positionals.map { |p| "?#{plain(p.type.to_s(1))}" }
      ps << "*#{plain(f.rest_positionals.type.to_s(1))}" if f.rest_positionals
      ps += f.trailing_positionals.map { |p| plain(p.type.to_s) }
      ps += f.required_keywords.map { |n, p| "#{n}: #{plain(p.type.to_s)}" }
      ps += f.optional_keywords.map { |n, p| "?#{n}: #{plain(p.type.to_s)}" }
      ps << "**#{plain(f.rest_keywords.type.to_s(1))}" if f.rest_keywords
      ps
    end

    # `(String, Integer) { (Item) -> void } -> Cart` with single spaces.
    def sig(m)
      if m.type.is_a?(Array)
        t = type(m.type[1], m.owner)
        return m.type[0] == :reader ? "() -> #{t}" : "(#{t}) -> #{t}"
      end
      f = func(m.type.type, m.owner)
      s = +"(#{params(f).join(", ")})"
      if (b = m.type.block)
        bf = func(b.type, m.owner)
        s << " #{b.required ? "" : "?"}{ (#{params(bf).join(", ")}) -> #{plain(bf.return_type.to_s(1))} }"
      end
      s << " -> " << (m.ret || plain(f.return_type.to_s(1)))
    end

    # --- the items ----------------------------------------------------------

    def key(m) = "#{m.owner}#{m.single ? "." : "#"}#{m.name}"

    # Each item: its line (without its digest), the text its digest is of,
    # and its group.
    def items
      @items ||= @entries.flat_map do |e|
        case e
        when Klass
          head = "#{e.kind} #{e.name}#{e.super_name ? " < #{e.super_name}" : ""}"
          out = if e.inline
                  [item("#{e.kind} #{e.index} #{e.name} inline", "#{head} inline\n#{source(e.name)}", :inline)]
                else
                  [item("#{e.kind} #{e.index} #{head.split(" ", 2)[1]}", head, :api)]
                end
          if e.frozen
            ivars = e.ivars.map { |n, t| "ivar #{e.name} #{n} #{type(t, e.name)}" }
            out << item("frozen #{e.name}", (["frozen #{e.name}"] + ivars).join("\n"), :layout)
            out.concat(ivars.map { |l| { line: l } })
          end
          out
        when Contract then [item("contract #{e.name}", "contract #{e.name}", :api)]
        when Const
          line = "const #{e.name} #{type(e.type, e.ns)}"
          [item(line, line, :api)]
        when Meth
          line = "#{e.inline ? "inline" : "def"} #{key(e)} #{sig(e)}"
          e.inline ? [item(line, "#{line}\n#{source(key_of_source(e))}", :inline)] : [item(line, line, :api)]
        end
      end
    end

    def item(line, text, group) = { line: line, digest: sha(text), group: group }

    # A method of a transparent module comes with the module's source.
    def key_of_source(m)
      k = @classes.find { |c| c.name == m.owner }
      k&.inline ? m.owner : key(m)
    end

    def sources
      keys = @classes.select(&:inline).map(&:name)
      @entries.each { |e| keys << key(e) if e.is_a?(Meth) && e.inline && !keys.include?(key_of_source(e)) }
      keys.map { |k| [k, source(k)] }
    end

    # --- the sources of the transparent items --------------------------------

    def source(key)
      @source_index ||= index_sources
      @source_index[key] || refuse("the source of the transparent #{key} is in no --src file")
    end

    # "Item#cheap?", "Item.make" and "Helpers" (a module) to the lines of
    # their definitions, from the first --src file that has them.
    def index_sources
      idx = {}
      @srcs.each do |path|
        lines = File.read(path).lines
        res = Prism.parse(lines.join)
        refuse("#{File.basename(path)}: #{res.errors.first.message}") unless res.success?
        cut = ->(n) { lines[(n.location.start_line - 1)..(n.location.end_line - 1)].join.then { |s| s.end_with?("\n") ? s : "#{s}\n" } }
        visit = lambda do |n, ns, single|
          case n
          when Prism::ClassNode, Prism::ModuleNode
            full = qualify(n.constant_path.full_name, ns)
            idx[full] ||= cut.(n) if n.is_a?(Prism::ModuleNode)
            n.body && visit.(n.body, full, false)
          when Prism::SingletonClassNode
            n.body && visit.(n.body, ns, true) if n.expression.is_a?(Prism::SelfNode)
          when Prism::DefNode
            s = single || n.receiver.is_a?(Prism::SelfNode)
            idx["#{ns}#{s ? "." : "#"}#{n.name}"] ||= cut.(n)
          else
            n.compact_child_nodes.each { |c| visit.(c, ns, single) }
          end
        end
        visit.(res.value, "", false)
      end
      idx
    end
  end

  # The api fingerprint of an RBS.
  def self.fingerprint(src) = Iface.new(src).digest(:api)
end

if $PROGRAM_NAME == __FILE__
  iface = false
  unit = nil
  srcs = []
  path = nil
  args = ARGV.dup
  while (a = args.shift)
    case a
    when "--iface" then iface = true
    when "--unit" then unit = args.shift
    when "--src" then srcs << args.shift
    when /\A-/ then path = nil; break
    else path = a
    end
  end
  unless path && (iface || (unit.nil? && srcs.empty?))
    warn "usage: fingerprint.rb SIG.rbs\n       fingerprint.rb --iface [--unit NAME] [--src FILE]... SIG.rbs"
    exit 2
  end
  begin
    i = SpinelUnits::Iface.new(File.read(path), path: path, unit: unit, srcs: srcs)
    print iface ? i.text : "#{i.digest(:api)}\n"
  rescue SpinelUnits::Refused => e
    warn "fingerprint.rb: #{e.message}"
    exit 1
  end
end
