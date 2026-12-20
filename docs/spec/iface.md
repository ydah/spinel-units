# The interface of a unit (.iface 2)

This is the spec of the file `spinel iface` writes from the RBS of a unit,
and of its fingerprints. A unit that imports another reads only this file,
so the file is the whole boundary between the two.

The interface is made from the RBS alone, with no inference. So the
interfaces of all units can be made before any unit is inferred, and every
unit can be inferred at the same time as the others.

There are two implementations:

- `spinel iface` (`tools/iface.rb` of the fork, compiled by Spinel), which
  the compiler uses. It cannot use the rbs gem.
- `tools/fingerprint.rb` here, written apart from it on the parser of the
  rbs gem.

`test/spec` holds an RBS and the interface it gives for each rule below.
`ruby test/spec/run.rb` checks `tools/fingerprint.rb` against them, and
`--impl "SPINEL iface"` checks another implementation against them too
(see [Conformance](#conformance)).

## The file

```
# spinel-iface 2
# unit geo
# digest api 3c1f0e...
# digest layout 9a4077...
# digest inline 5e2b19...
# digest order 77b1c0...
# class 0 Item d=1b7c2a...
# frozen Item d=77d0c3...
# ivar Item @name String
# ivar Item @price Integer
# def Item#initialize (String, Integer) -> void d=0f3a61...
# def Item#price () -> Integer d=a90b4e...
# inline Item#cheap? () -> bool d=8b22f0...
#rbs %a{spinel:frozen}
#rbs class Item
#rbs   @name: String
#rbs   @price: Integer
#rbs   def initialize: (String, Integer) -> void
#rbs   def price: () -> Integer
#rbs   %a{spinel:inline}
#rbs   def cheap?: () -> bool
#rbs end
# source Item#cheap?
  def cheap? = price < 100
```

A digest is the SHA-256 of a text, in 64 lowercase hex digits. Lines end
with `\n`. The parts come in this order:

1. `# spinel-iface 2`. A reader of another version refuses the file.
2. `# unit NAME`: the unit's name, a C identifier. It is `--unit`, or the
   name of the RBS file up to its first `.`.
3. The four `# digest GROUP HEX` lines, in the order api, layout, inline,
   order ([Fingerprints](#fingerprints)).
4. The items, one line each ([Items](#items)).
5. `#rbs LINE`: each line of the RBS that is not blank and is not a
   comment line, as written. A compiler that takes declarations reads the
   types from here. These lines are not part of any digest.
6. `# source KEY` and the source of each transparent item
   ([Transparent items](#transparent-items)).
7. `# stub` and Ruby stubs, for a compiler that cannot take declarations.
   This part is optional, is not part of any digest, and is not compared
   by the conformance tests.

## Items

The items come in the order of the RBS. A class or module line is followed
by its `frozen` and `ivar` lines when the class is frozen. Each line but
`ivar` ends with ` d=HEX`, the digest of the item's text.

| Line | Item | Text of the digest |
|---|---|---|
| `class K NAME [< SUPER]` | a class; K is its index in the unit, from 0, in the order of the RBS | `class NAME [< SUPER]` |
| `module K NAME` | a module; it takes an index as a class does | `module NAME` |
| `module K NAME inline` | a transparent module | `module NAME inline`, a newline, its source |
| `frozen NAME` | the layout of a frozen class | `frozen NAME`, then each of its `ivar` lines, joined by newlines |
| `ivar NAME @IVAR TYPE` | an instance variable of a frozen class, in order; `T?` when it may be nil | (part of `frozen`) |
| `contract _NAME` | an RBS `interface`: what a unit loaded by `Spinel::Unit.load` has to answer | `contract _NAME` |
| `const NAME TYPE` | a constant | the line |
| `def KEY SIG` | an opaque method | the line |
| `inline KEY SIG` | a transparent method | the line, a newline, its source |

The index of a class does not take part in its digest, so moving a class
changes only the order digest.

KEY is `CLASS#NAME` for an instance method and `CLASS.NAME` for a class
method. The methods of a contract are `def _NAME#METHOD` lines.

An attribute is one or two methods: `attr_reader x: T` is `x () -> T`,
`attr_writer x: T` is `x= (T) -> T`, and `attr_accessor` is both.

`initialize` of a class that is not frozen is `def CLASS.new (ARGS) ->
CLASS`: an importer calls it through `new`. A frozen class keeps
`def CLASS#initialize`, because a subclass in another unit calls it with
`super`.

These are not part of the boundary and give no item: `include`, `extend`,
`prepend`, the instance variables of a class that is not frozen, the
variables of a class object (`self.@x`, `@@x`), and type aliases (they are
expanded where they are used).

## Normal form

A type and a signature are written in one way, so that two RBS files that
say the same thing give the same items:

- A type alias is expanded, with the arguments of a generic one.
- A class of the RBS named by a relative name is named in full, by Ruby's
  lexical lookup: `Point` inside `module Shapes` is `Shapes::Point` when
  the RBS has `Shapes::Point`. Any other name is kept.
- No name starts with `::`.
- A parameter has no name: `(String name)` is `(String)`.
- Spaces are those of the rbs gem's `to_s` of each type, with single
  spaces between the parts of a signature.

## Signatures

A signature is `(PARAMS)[ BLOCK] -> RETURN`:

| Part | Written |
|---|---|
| a required positional | `T` |
| an optional positional | `?T` |
| a rest positional | `*T` |
| a required keyword | `k: T` |
| an optional keyword | `?k: T` |
| a rest keyword | `**T` |
| a block | `{ (PARAMS) -> T }`; `?{ ... }` when the block is optional |
| a union return | `(A \| B)` |

Parameters come in that order, joined by `, `. `()` is written when there
are none. These cross a boundary this way:

- Optional, rest and keyword parameters pass as one boxed array of the
  arguments. The owner evaluates the default values.
- The block of an opaque method passes as a Proc.
- A union return and a type that may be nil pass boxed.

## Transparent items

`%a{spinel:inline}` on a method makes it transparent; on a module it makes
the module and all its methods transparent. An importer compiles the
source of a transparent item, so the source is part of its digest.

The source is cut from the `--src` files (else nothing has it, and the RBS
is refused). It is the lines of the definition, from the line of `def` (or
`module`) to the line of its `end`, as written, with their indentation and
a final newline. The first `--src` file that defines the item wins. A
method of a transparent module comes with the source of the module:
`# source NAME` once for the module, and no source of its own.

`# source` parts come in this order: the transparent modules, then the
transparent methods, each in the order of the RBS.

## Fingerprints

| Group | Of | What an importer that records it is compiled again for |
|---|---|---|
| `api` | the class, module, contract, const and def items | a change of a type, a class or a constant |
| `layout` | the frozen items | an instance variable added, moved or typed again |
| `inline` | the inline items and the transparent modules | a change of a transparent source |
| `order` | the names of the classes and modules in the order of their indexes | a class added, removed or moved |

The digest of a group is the SHA-256 of the digests of its items, sorted,
each followed by a newline. The digest of an empty group is the SHA-256 of
the empty text. The order digest is the SHA-256 of each name followed by a
newline, in the order of the indexes.

So comments, blank lines, the order of the methods and the order of the
classes do not change `api`; a change of a type does. While the class ids
of a unit are fixed when it is compiled, the order of the classes is part
of the ABI, so it has its own digest, `order`, and an importer records it
as well as `api`. A single digest cannot be both blind and not blind to
the order of the classes; that is why there are two.

An importer records the digest of each item it uses (see
[manifest.md](manifest.md)), so a change of one item compiles again only
the units that use it.

## Refusals

`spinel iface` writes nothing, says why, and exits with 1 for:

| RBS | Why |
|---|---|
| an overload (`def f: (A) -> B \| (C) -> D`) | an importer calls one function; write one signature with a union |
| `def self?.f` | a module function is not supported at a boundary |
| `private` | a boundary holds public methods only; leave the private ones out |
| `%a{spinel:inline}` on a class | only a module can be transparent |
| `%a{spinel:frozen}` on a module | only a class has a layout |
| a generic class (`class Box[T]`) | Spinel has no generic classes |
| a global variable (`$x: T`) | each unit has its own globals |
| an `interface` inside a class | a contract is a top-level declaration |
| a class declared twice | the index of a class would be ambiguous |
| `(?)`, an untyped parameter list | the importer cannot type the call |
| any other member (`alias`, a class variable, ...) | not understood |

A method of another unit's class, and a subclass of another unit's class
that is not frozen, are refused when the importer is compiled, not here:
this file does not know the other units.

The message names the RBS file and line: `shop.rbs:3: an overload is not
supported at a unit boundary; write one signature with a union`.

## Conformance

`ruby test/spec/run.rb` checks `tools/fingerprint.rb` against
`test/spec/NAME.iface` (accepted) and `test/spec/NAME.error` (refused).
`--write` writes them again from `tools/fingerprint.rb`; read the diff.

`ruby test/spec/run.rb --impl "SPINEL iface"` runs another implementation
on each case (adding `--base 0` when it asks for it, as `.iface 1` does)
and compares what it accepts and refuses and its items, digests and
indexes aside. Where it may differ, `test/spec/differences` names the
case and the reason, which is a rule of this spec. The fork's `.iface 1`
differs in the listed cases.

## Versions

`.iface 1` is what the fork writes today: `# base N`, one `fingerprint` of
the class order and all method types, one `inline-fingerprint`, and stubs.
`.iface 2` differs in this:

- No `# base` line: a class line has its index in the unit, and the base
  is given when the C is compiled.
- Each item has a digest, and there are four group digests.
- A transparent item's source is in `# source`, not in a stub.
- `# stub` is written only for a compiler that reads `.iface 1`.

A reader of `.iface 2` reads `.iface 1` while units of both are about. A
reader of `.iface 1` refuses `.iface 2` by its first line.
