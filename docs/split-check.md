# The split check

`tools/split_check.rb` (`make split-check`) takes each test program of the
fork, puts its top-level classes and modules in a unit `lib` and the rest
in a unit `main`, makes the interface of `lib` from what `spinel
--emit-rbs` writes, builds the two units with `spinel link`, and compares
what they print with the `.expected` of the program. A program whose
classes cannot stand apart from the rest (it reopens a builtin class, runs
code in a class body, changes a class from outside, shares a global
variable, reads its own file) is skipped; so is one whose RBS `spinel
iface` refuses.

A failure is known when `test/split/triage` names it: by a pattern of the
reason, or by the name of the program. The weekly CI runs every twentieth
program and fails on a failure that the triage does not name.

## Result

2026-12-21, the fork at units-iface 6a29977b3f (spinel master
e5147b0cec26 merged), over the 17024 programs of its `test/`: 786 passed,
3235 failed, 13003 skipped.

| Where the failures go | Programs |
|---|---|
| fork: an imported class whose interface has no `initialize` has no `new` for its importers | 1771 |
| W9: boundary types compared as C type names | 565 |
| not reduced yet (listed by name) | 265 |
| limit: a constant does not cross a boundary (the `const` items of .iface 2) | 133 |
| fork: the typed function of a value class passes a pointer | 103 |
| open: the other unit does not answer a method its RBS has | 87 |
| W5: a unit alone infers other types than the whole program | 56 |
| fork: the C of a call across units does not match the owner's declaration | 52 |
| open: the RBS of the whole program contradicts the inline RBS of the unit alone | 41 |
| limit: a subclass of another unit's class that is not frozen | 24 |
| W5: a unit alone is compiled without the calls of the other part | 22 |
| fork: a call the analyzer cannot dispatch on a value of another unit | 21 |
| open: a nil across the boundary | 20 |
| fork: an object of another unit's subclass of a builtin class fails the builtin's type check | 18 |
| W12: a package's native objects known only to the driver | 17 |
| split_check.rb: a class the program builds at run time | 14 |
| limit: RBS has no `protected`, so a protected method is written as a public one | 10 |
| limit: a method added to another unit's class | 6 |
| open: a call across the boundary passes other arguments | 4 |
| open: a block across the boundary is lost | 3 |
| limit: a unit calls a method that only the other part makes known | 3 |

| Why a program is skipped | Programs |
|---|---|
| it has no class | 6596 |
| `spinel iface` refuses the RBS | 2615 |
| it reopens a builtin class | 1499 |
| it runs code in a class body | 1286 |
| a class reads a top-level method or constant | 442 |
| it changes a class outside its body | 308 |
| its parts share a global variable | 166 |
| it reads stdin, arguments or its own file | 77 |
| it shares a line between a class and other code | 12 |
| it does not parse | 2 |

| Why `spinel iface` refuses the RBS | Programs |
|---|---|
| a block crosses a boundary only in some forms | 960 |
| only required positional parameters cross a boundary | 937 |
| it does not understand `private def` | 304 |
| it does not understand `alias` | 119 |
| it does not understand a class instance variable (`self.@x`) | 97 |
| it does not understand `prepend` | 94 |
| an overload or a union return | 74 |
| it does not understand a class-level `attr_*` | 30 |

Since spinel master e5147b0cec26, `--emit-rbs` writes attributes,
aliases, blocks, the kinds of parameters, the visibility and the nil of
each method (W15 and W13 of [spinel-workarounds.md](spinel-workarounds.md)
are fixed). On the pin before (08c8b1274666) the RBS lost these, and 1778
failures went to W15. Now the fork's `spinel iface` (.iface 1) refuses
most of them, so those programs are skipped, and what is left fails in
the fork: chiefly an imported class whose interface has no `initialize`
(the RBS of a class that inherits its constructor has none) has no `new`
for its importers. With that fixed, and .iface 1 taking what the RBS now
says (blocks, optional and keyword parameters, `private`, `alias`), the
check tells the next layer apart.
