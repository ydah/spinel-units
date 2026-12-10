# M0: the app on stubs of the library

The question of M0: when the library of a program is replaced by stubs
that answer its interface, how much of the inference time goes away, and
does the app still get the same types?

## Method

`bench/m0.sh K` (`make bench`):

1. `test/scale/gen.sh K` of spinel writes a program of K model, service
   and presenter trios. The library is the classes; the app is the top
   level, which calls every presenter.
2. `spinel --emit-rbs` writes the interface of the whole program. In the
   design the interface is written by hand or kept from an earlier build;
   here it is the one spinel infers, so the two programs can be compared.
3. `tools/stub.rb stub` turns the interface into stubs: each method has
   its signature as inline RBS and returns one value of its return type.
4. spinel compiles the whole program, and the stubs with the app. A row
   gives the best of three `phase=analysis` times of each (`--timing`).
5. spinel infers the RBS of the stubbed program. `differ` counts the method
   signatures (all but `initialize`) that are not those of the whole program.

## Result

Spinel c37cf0644b0f, Apple M4 Pro, macOS. The machine ran other builds at
the same time, so the times are noisy; the ratio is the number to read.

| K | whole (ms) | stubs + app (ms) | ratio | methods | differ |
|---|---|---|---|---|---|
| 20 | 123.1 | 16.9 | 7.3x | 303 | 0 |
| 50 | 475.4 | 65.9 | 7.2x | 753 | 0 |
| 100 | 897.9 | 138.2 | 6.5x | 1503 | 0 |
| 200 | 2023.5 | 385.3 | 5.3x | 3003 | 0 |

- The analysis of the stubbed program takes 5 to 7 times less time. The
  stubs still go through the analysis; a compiler that reads the interface
  without stubs would save more.
- Every method signature of the stubbed program is the one of the whole
  program.
- The time of both grows faster than K. The stubs do not change the shape
  of the growth.

## What the stubs do not keep

`test/fixtures/shop.spinel.rbs` is what spinel infers for the stubs of a
hand-written interface (`test/fixtures/shop.rbs`):

- `Array[Item]` comes back as `untyped`, and `Hash[Symbol, String]` as
  `Hash[Symbol, untyped]`. The inline RBS of a method sets its return type
  as a hint; the value a stub returns decides the type spinel keeps.
- A block signature is dropped from the inferred RBS.
- `void` comes back as `nil`.

A stub of an Array or Hash of objects therefore loses the element type,
and the app's calls on the elements go through the slow path. M1 needs
spinel to take the declared type of a method as the type of its value.
