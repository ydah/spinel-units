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

2026-12-21, the fork at units-iface 2dc324f684, over the 14322 programs of
its `test/`: 559 passed, 4908 failed, 8855 skipped.

| Where the failures go | Programs |
|---|---|
| fork: an imported class whose interface has no `initialize` has no `new` for its importers | 1998 |
| W15: optional, rest and keyword parameters written as required ones | 1111 |
| W15: no attributes or aliases in the RBS, so the owner does not export them | 406 |
| W5: a unit alone infers other types than the whole program | 286 |
| not reduced yet (listed by name) | 195 |
| fork: the typed function of a value class passes a pointer | 147 |
| W9: boundary types compared as C type names | 122 |
| W15: private methods written as public ones | 122 |
| fork: a call the analyzer cannot dispatch on a value of another unit | 122 |
| limit: a constant does not cross a boundary (the `const` items of .iface 2) | 95 |
| W5: a unit alone is compiled without the calls of the other part | 59 |
| W15: the block of a method dropped | 56 |
| W15: a type the program's own inline RBS contradicts | 51 |
| W15: a type without the nil the program passes | 32 |
| W12: a package's native objects known only to the driver | 29 |
| fork: the importer calls a block method of another unit by its owner's C name | 19 |
| limit: a subclass of another unit's class that is not frozen | 18 |
| fork: the C of a call across units does not match the owner's declaration | 16 |
| split_check.rb: a class the program builds at run time | 9 |
| limit: a method added to another unit's class | 9 |
| limit: a unit calls a method that only the other part makes known | 5 |
| W1: the pad modules of the prelude seen as constants | 1 |

| Why a program is skipped | Programs |
|---|---|
| it has no class | 5848 |
| it reopens a builtin class | 1063 |
| it runs code in a class body | 966 |
| it changes a class outside its body | 218 |
| its parts share a global variable | 132 |
| `spinel iface` refuses the RBS | 178 |
| a class reads a top-level method or constant | 366 |
| it reads stdin, arguments or its own file | 71 |
| it shares a line between a class and other code | 11 |

Most failures come from two places: the fork, which gives an imported
class no `new` when its interface has no `initialize` (the RBS of a class
that inherits its constructor has none), and `--emit-rbs`, which loses
what a boundary needs (W13-W15 of
[spinel-workarounds.md](spinel-workarounds.md)). With these fixed, the
check tells the next layer apart.
