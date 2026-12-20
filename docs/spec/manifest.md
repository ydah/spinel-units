# The manifest of a unit (schema 2)

Each compile of a unit writes `NAME.unit.json` beside its C. `spinel link`
reads the manifests of all units before it links them, and the driver
reads a unit's manifest to decide whether to compile the unit again. This
is the spec of schema 2. Interfaces are in [iface.md](iface.md).

Schema 1 is the manifest the fork writes today: JSON made by hand, which
`tools/link.rb` reads with regular expressions and `sp_unit_load` with
`strstr`. Schema 2 is JSON that a reader parses (the `json` package of
Spinel, or any JSON parser), and a C descriptor for loading at run time.

## The file

```json
{
  "schema": 2,
  "unit": "shop",
  "abi": {"compiler": "SPINEL_BUILD_REV", "int_overflow": "raise", "int_bits": 64,
          "threads": false, "gc": true},
  "classes": [{"index": 0, "name": "Cart", "super": "Object"}],
  "exports": [{"key": "Cart#total", "sig": "() -> Integer", "digest": "...", "typed": "shop_t_3"}],
  "uses": [{"unit": "geo",
            "order": "...",
            "items": [{"key": "Item#price", "digest": "..."}],
            "missing": ["Item#discount"]}],
  "layouts": [{"class": "Item", "slots": [{"ivar": "@name", "kind": "string", "nil": false},
                                          {"ivar": "@price", "kind": "int", "nil": false}]}],
  "link_objects": [],
  "symbols": ["total", "price"]
}
```

| Key | Value |
|---|---|
| `schema` | 2 |
| `unit` | the unit's name, a C identifier |
| `abi` | what two units must agree on to share a process: the compiler's build (`spinel --version`), `--int-overflow`, the width of an Integer, threads, the GC. Each is its own field, so a refusal names the field that differs |
| `classes` | the unit's classes and modules, by their index in the unit (the `class K` lines of its interface), with the superclass |
| `exports` | the unit's public methods: the item key, the signature and digest of its interface, and the typed function (`OWNER_t_K`) when the method has one |
| `uses` | one entry for each unit this unit imports; see below |
| `layouts` | the layout of each frozen class the unit defines or lays out. Until Spinel writes a layout descriptor, `slots` is the body of the C struct as one string, compared as text |
| `link_objects` | the native objects of the packages the unit uses, to add to the link |
| `symbols` | the Symbols the unit names, in the order of its table |

A reader refuses a manifest whose `schema` it does not know, and a set of
manifests of more than one schema: it asks to compile the units again.

## What a unit used

An entry of `uses` records what the unit took from one imported interface:

| Key | Value |
|---|---|
| `unit` | the imported unit |
| `order` | the order digest of its interface, while class ids are fixed when a unit is compiled |
| `items` | each item the unit used, with the digest the interface gave it |
| `missing` | each key the unit looked for in an imported class and did not find |

The key of an item is its KEY for a method (`Item#price`, `Item.new`), the
name for a class, module, contract or constant, and `NAME@layout` for the
layout of a frozen class.

A unit uses:

- a class it names, and the layout of a frozen class it lays out or
  subclasses;
- a method it calls, an implied call included (`to_s` of an interpolation,
  `each` of a `for`);
- a transparent item it compiles in;
- a constant it reads.

Until the analyzer records what it resolved, a unit uses every item whose
name is in the set of names the unit may call: the names of its calls, of
its implied calls, of the callbacks of the builtins it calls, and its
Symbol literals (`send(:price)`, `map(&:price)`). This set holds more
than the unit uses. A unit that passes `send` a name that is not a literal
uses every item.

## Compiling again

A unit is compiled again when one of these changed since its manifest was
written:

1. the compiler or its options;
2. a source of the unit;
3. the digest of an item in `items`, or the item is gone;
4. a key in `missing` is now in the interface;
5. `order`, while it is recorded.

The base of the unit's class ids is not one of them. Nothing else in an
imported interface is: an item the unit did not use may change, and a
method body never changes an interface, which is made from RBS.

Rule 4 is for speed: a call to a method the unit did not find goes by name
to its owner (`sp_unit_send`), which works. Compiled again, the call
becomes a direct one.

`spinel link --plan --explain` prints the first reason for each unit:

```
unit model: compile (interface changed: model.rbs)
unit service: compile (uses Model0#extra=, now def Model0#extra= (Integer | String | nil) -> void)
unit presenter: up to date
unit main: up to date
```

`tools/stale.rb` is the reference of rules 3 to 5; `test/spec/rebuild`
has a case for each change below, and `ruby test/spec/run.rb` runs them.

| Change in the owner | Compiled again |
|---|---|
| a method body, types kept | the owner |
| an opaque method added | the owner, and a unit that has its key in `missing` |
| the type of an opaque method | the owner, and a unit that uses it |
| the body of a transparent method | the owner, and a unit that uses it |
| a class added | the owner; while `order` is recorded, every importer |
| an instance variable of a frozen class | the owner, and a unit that uses its layout |
| a method removed | the owner, and a unit that used it |

## The descriptor of a loaded unit

For `Spinel::Unit.load`, a unit's C has `const sp_unit_desc
NAME_unit_desc`: the schema, each field of `abi`, the number of classes,
and the keys and digests of its exports. `load` compares these fields, not
JSON text, and a refusal names the field that differs. A plugin is
compatible with a contract when each item of the contract it implements
has the digest the host's contract gives it, so adding a method to a
contract does not refuse the plugins built before.
