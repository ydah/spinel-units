# Spinel workarounds

Each entry is a place where this work goes around a problem that Spinel
itself should fix. When Spinel fixes one, remove the workaround and mark
the entry fixed. Add an entry whenever a new workaround goes in.

"fork" means the branches `units-runtime` and `units-iface` of
[ydah/spinel](https://github.com/ydah/spinel), on top of the pin
`e5147b0cec26` (spinel master of 2026-12-21; merged into the fork as
`e05d0f4f09`). Commands use `F=<fork worktree>/bin/spinel` and
`P=<a build of the pin>/spinel`. Every reproducer below was run again on
2026-12-21 on the pin e5147b0cec26 (fork `units-iface` at 812c5b9ae5).

`tools/workaround_check.sh -f FORK -p SPINEL` runs the reproducer of each
entry and compares what it shows with the entry's status; it exits 1 when
they differ. CI runs it every week on the fork and on the master of
spinel. On 2026-12-21 it shows W1 and W7 fixed on the fork, W13 and W15
fixed upstream, and every other entry open. W13-W15 were found by
`tools/split_check.rb`.

## Open

### W1. A builtin library can take class ids before a unit's prelude

- Seen: fork on 08c8b1274666 (first on c37cf0644b0f).
- Symptom: the prelude of `--use` places pad modules so that a unit's
  classes and the imported stubs sit at fixed ids. A builtin library that
  the entry needs (`lib/builtins/*.rb`) defines its class or module before
  the entry's first line, so every id moves by one.
- Reproducer:
  ```sh
  sh test/scale/gen_units.sh 3 split && cd split
  $F link --plan app.plan -o app
  SPINEL_UNIT_SHIFT=0 $F presenter.rb -c --unit presenter --unit-base 506 \
    --ext-class all --iface app.units/presenter.iface \
    --use app.units/model.iface --use app.units/service.iface -o pr.c
  # spinel: --unit: the class ids moved again (1); cannot place the unit
  ```
- Workaround: `unit_pad_check` (fork `src/unit_iface.c`, called from
  `comp_class_new` in `src/compiler.c`) sees where the first pad landed and
  runs the compiler again with `SPINEL_UNIT_SHIFT=k`, which shortens the
  pads. A second move stops the compile.
- Also: the pad modules are constants a program sees: `const_get` and
  `constants` of a unit can answer `SpinelUnitPad1::P1`
  (`test/const_get_implicit_self.rb` split by `tools/split_check.rb`).
- Spinel fix: give the classes of builtin libraries ids after the
  program's, or let the compiler place a class at a given id
  (`comp_class_new`).
- Status: fixed. On the fork at 812c5b9ae5 (master e5147b0cec26 merged),
  the presenter compiles with `SPINEL_UNIT_SHIFT=0` (2026-12-21): no
  builtin library takes an id ahead of the pads any more. The shift of
  `unit_pad_check` is still on the fork, and the pads are still constants
  a program sees.

### W2. Class ids are fixed when a unit is compiled

- Seen: e5147b0cec26 (first on c37cf0644b0f).
- Symptom: codegen writes class ids as integer literals all over the C
  (`case 100:`, `sp_box_obj(p, 100)`, `(sp_Class){100}`), so a unit cannot
  be given its ids at link time as the design asks.
- Reproducer: `$P x.rb -c -o x.c && grep -c 'case [0-9]*:' x.c` for any
  program with a class.
- Workaround: `--unit-base N` fixes the ids at compile time; `spinel
  link` and `Spinel::Unit.load` refuse overlapping ranges.
- Spinel fix: write every class id through one helper (a base plus an
  index) in codegen.
- Status: open.

### W3. Passes over the text of the generated C

- Seen: e5147b0cec26 (first on c37cf0644b0f).
- Symptom: codegen has no single place that writes a Symbol literal, the
  NoMethodError of a call no class takes, or the body of a method.
- Workaround (fork `src/codegen.c`): `unit_sym_literals` rewrites each
  `(sp_sym)N` to the unit's table; `unit_dyn_sends` rewrites
  `(sp_raise_nomethod(sp_nomethod_msg_args(...)), sp_box_nil())` to
  `sp_unit_send(...)`; `unit_load_body` puts the call of `sp_unit_load`
  at the start of the stub `Spinel::Unit.load`. A literal written another
  way is missed.
- Reproducer: `$P s.rb -c -o s.c` with `p :a`; `grep '(sp_sym)' s.c`.
- Spinel fix: one emitter each for Symbol literals and for the
  no-method raise; a builtin for `Spinel::Unit.load`.
- Status: open.

### W4. Some arms still raise NoMethodError for another unit's object

- Seen: fork on e5147b0cec26 (first on c37cf0644b0f).
- Symptom: a call whose receiver's class the unit does not know goes to
  the owner (`sp_unit_send`), except in the writer arms of a multiple
  assignment and in `k.new` where the unit types `k` as its own classes.
- Reproducer:
  ```ruby
  class K; attr_accessor :x; end
  class L; attr_accessor :x; end
  def set(o)
    o.x, y = 3, 4
    y
  end
  set(K.new); set(L.new)
  ```
  `$F m.rb -c --unit m --unit-base 100 --ext-class all -o m.c`, then
  `grep -c 'sp_nomethod_msg("x=", ' m.c` is 1 and
  `grep -c 'sp_unit_send("x="' m.c` is 0.
- Workaround: none; documented as a limit (docs/units.md of the fork).
- Spinel fix: `src/codegen_stmt.c` (the multiple-assignment writer
  switch, near line 16904) and `src/codegen_call.c` (`k.new`, near line
  16016) should write their default arm through one helper, as
  `emit_writer_default` and `emit_unit_send_arm` of the fork do.
- Status: open.

### W5. A method nothing calls is not compiled

- Seen: e5147b0cec26 (first on c37cf0644b0f).
- Symptom: whole-program inference types a method from its calls. A
  method only another unit calls has no types, or is dropped.
- Reproducer: `class V; def ==(o) = o.is_a?(V); end` alone;
  `$P n.rb -c --ext-init n_init --ext-class all -o n.c` compiles `==` of V
  with an untyped parameter (`sp_V__set_set(sp_V *self, sp_RbVal lv_o)`);
  without `--ext-class`, V#== is not compiled at all.
- Workaround: an interface (`--iface`) seeds the types. Without one, the
  tests call such methods at the top level (`test/units/hooks/geo.rb`,
  the lines after "A unit with no interface infers its methods from its
  own calls"), and `tools/stub.rb driver` of this repo writes one call of
  each method.
- Spinel fix: take the methods `--ext-class` exports as roots, typed by
  RBS when there is one.
- Status: open.

### W6. An empty Array or Hash literal has no element type

- Seen: e5147b0cec26 (first on c37cf0644b0f).
- Symptom: `def f = []` answers the general `sp_PolyArray`.
- Reproducer: `printf 'def f = []\np f\n' > e.rb; $P e.rb -c -o e.c;
  grep 'sp_PolyArray \* sp_f' e.c`.
- Workaround: the stubs answer one element of the type (`[0]`), never an
  empty literal: `tools/stub.rb` here, `value` in `tools/iface.rb` of the
  fork.
- Spinel fix: type an empty literal from the method's RBS return.
- Status: open.

### W7. A Range of another unit's objects is walked by the unit's own walker

- Seen: fork on 08c8b1274666 (first on c37cf0644b0f).
- Symptom: `SP_ORANGE_WALK` in `lib/spinel_rt.h` is the kernel's static
  walker under `SPINEL_UNIT`; only `SPINEL_EXT_HOST` takes the runtime
  hook, so a unit walks `a..b` of another unit's objects with its own
  `succ` and `<=>` arms.
- Workaround: documented as a limit (docs/internals/unit.md of the fork).
- Reproducer: `tools/workaround_check.sh -f FORK W7` links a unit `ver`
  (a class with `succ` and `<=>`) and a unit `main` that has a class with
  a `<=>` of its own and prints `(Ver.new(1)..Ver.new(3)).to_a`.
- Spinel fix: route `SP_ORANGE_WALK` through `sp_orange_walk_lib` under
  `SPINEL_UNIT` too, once the walker no longer needs the kernel's arms.
- Status: fixed. On the fork at 2dc324f684, `SPINEL_UNIT` defines
  `SPINEL_EXT_HOST`, so a unit walks through `sp_orange_walk_lib`, and
  `lib/sp_unit.c` passes that hook on by the class id of the Range's
  first value: the reproducer prints `v1,v2,v3` (2026-12-20). The limit
  in docs/internals/unit.md of the fork is stale.

### W8. The layout of a frozen class is compared as C text

- Seen: fork on e5147b0cec26 (first on c37cf0644b0f).
- Symptom: Spinel has no description of a class's layout. A nil-able
  Integer ivar adds `iv__nilb` sized for the whole hierarchy, and the
  ivar types are inferred, so two units can lay one class out differently.
- Reproducer: `tools/workaround_check.sh -f FORK W8` links the fork's
  `test/units/frozen`; `geo.unit.json` holds
  `geo:Item@layout\tsp_int cls_id;sp_String * iv_name;sp_int iv_price;`.
- Workaround: `unit_layout_line` (fork `src/codegen.c`) writes the body of
  `struct sp_X_s` of each frozen class into the manifest; `spinel link`
  refuses two different texts. `tools/iface.rb` refuses a frozen ivar
  whose type may be nil.
- Spinel fix: a layout descriptor (fields, kinds, nil bytes) that codegen
  writes and the runtime can compare.
- Status: open.

### W9. Boundary types are compared as C type names

- Seen: fork on e5147b0cec26 (first on c37cf0644b0f).
- Symptom: a value crosses a unit boxed, but each side lays its slots out
  from its own inference.
- Reproducer: `tools/workaround_check.sh -f FORK W9`: the `ctypes` of
  `geo.unit.json` of `test/units/frozen` are C type names
  (`geo:Item#price\tsp_int()`).
- Workaround: `same_layout` in `tools/link.rb` of the fork compares the C
  types of each slot: `sp_RbVal` takes anything, `sp_oint` matches
  `sp_int`, a void return is ignored.
- Spinel fix: the same layout descriptor as W8, for method slots.
- Status: open.

### W10. The stubs of imported classes are exported by `--ext-class all`

- Seen: fork on e5147b0cec26 (first on c37cf0644b0f).
- Symptom: `ext_class_listed` (`src/analyze_util.c`) exports every class.
  Skipping the imported stubs broke a call by name to an imported method
  (`tags` in `test/units/hooks`).
- Reproducer: `tools/workaround_check.sh -f FORK W10`: `app.c` of
  `test/units/frozen` (class ids from 300) has 7 rows of geo's `Item`
  (id 100) in its method table.
- Workaround: the stubs stay in the method tables; nothing calls their
  rows.
- Spinel fix: let the forwarders of imported methods be the rows of the
  importer's table, and skip the stubs.
- Status: open.

### W11. A module method's slots are not checked against the interface

- Seen: fork on e5147b0cec26 (first on c37cf0644b0f).
- Symptom: a module's instance method is compiled once per class that
  includes it; its own scope holds no types.
- Reproducer: `tools/workaround_check.sh -f FORK W11`: a module `M` with
  `f` and a class `A` that includes it, compiled with `--iface`; the
  manifest has the C types of `A#g` and none of `M#f`. (The number of
  parameters of `M#f` is checked: a wrong one stops the compile.)
- Workaround: `unit_check` and `unit_ctypes` (fork `src/codegen.c`) skip
  module instance methods; the RBS seed still types each copy.
- Spinel fix: keep the types of each copy reachable from the module's
  scope.
- Status: open.

### W12. A package's native objects are known only to the driver

- Seen: e5147b0cec26 (first on c37cf0644b0f).
- Symptom: `spinel -c` writes the C of a program, but the objects of a
  package it uses (for example the C of `Dir.mktmpdir`'s package) are
  added only when spinel itself links. A unit's C names them as `extern`,
  and nothing says which objects to link.
- Reproducer: `cd test && $F gc_one_cpu_sweeps_inline.rb -c --unit u
  --unit-base 100 -o u.c`, compile it, and link it with a root kernel and
  `lib/libspinel_rt.a`: `sp_Dir_mktmpdir_pps` and `sp_Dir_systmpdir` are
  undefined.
- Workaround: `tools/units_corpus.sh` of the fork skips such a program;
  `spinel link` cannot link a unit that uses a package.
- Spinel fix: write the package objects a program needs into the output
  (a manifest line, or a `--print-link-objects` flag) so another linker
  can add them.
- Status: open.

### W13. `--emit-rbs` writes a module as a class

- Seen: 08c8b1274666.
- Symptom: `spinel x.rb --emit-rbs` writes `class M` for `module M`, and
  drops `include M`. An interface made from that RBS declares a class
  where the unit defines a module, and the unit does not compile (`M is
  not a module`).
- Reproducer: `tools/workaround_check.sh -p SPINEL W13`: `module M; def f
  = 1; end; class A; include M; end; p A.new.f` gives `class M`.
- Workaround: `tools/split_check.rb` wrote `module` for a name the source
  defined as a module; removed.
- Spinel fix: write the kind of each declaration as the program has it.
- Status: fixed. On e5147b0cec26 the reproducer gives `module M`
  (2026-12-21).

### W14. `--emit-rbs` writes methods the compiler made

- Seen: e5147b0cec26 (first on 08c8b1274666).
- Symptom: the RBS has methods the program does not define:
  `def send_action#pf:` (not RBS: the file does not parse), `def __inc 0
  v:`, `def __to_enum_each:`. On e5147b0cec26 such a name is quoted
  (`` def self.`__memo memo`: ``), so the file parses, but the methods are
  still there (`__enum_to_a_raw`, `__enum_to_a_args`, `__env_to_h`, ...).
- Reproducer: `tools/workaround_check.sh -p SPINEL W14`: the RBS of
  `test/each_entry_multi_yield.rb` has `def __enum_to_a_raw:`.
- Workaround: `tools/split_check.rb` drops a method whose name has a space
  or `#`, or starts with `__` and is not defined in the source.
- Spinel fix: write only the methods of the program.
- Status: open.

### W15. `--emit-rbs` loses what a boundary needs

- Seen: 08c8b1274666.
- Symptom: the RBS has no `attr_reader` or `attr_accessor` methods and no
  aliases, no blocks, optional, rest and keyword parameters as required
  ones, private methods as public ones, and a type without the nil a
  caller passes. A unit's interface made from it lacks methods that
  another unit calls, and the owner does not export them.
- Reproducer: `tools/workaround_check.sh -p SPINEL W15`: for `attr_reader
  :v`, `def each_v = yield(@v)` and `def opt(a, b = 2, k: 3)` the RBS has
  no `v`, `def each_v: () -> Integer` and `def opt: (Integer, Integer,
  Integer) -> Integer`.
- Workaround: none; `test/split/triage` sends these failures of
  `tools/split_check.rb` here.
- Spinel fix: write attributes, aliases, blocks, the kinds of parameters,
  the visibility and the nil of each method.
- Status: fixed. On e5147b0cec26 the reproducer gives `attr_reader v:
  Integer`, `def each_v: () ?{ (Integer) -> untyped } -> Integer` and
  `def opt: (Integer, ?Integer, ?k: Integer) -> Integer`, and the RBS
  keeps `alias`, `private def` and `Integer?` (2026-12-21).

## Fixed on fork branches

These are changes to Spinel itself on the fork, not workarounds.

- Every runtime hook a unit sets is passed on by class id
  (`lib/sp_unit.c`, `SP_UNIT_HOOKS`), and the static `_lib` hooks map to
  the runtime under `SPINEL_UNIT` (`lib/spinel_rt.h`).
- A unit installs the inspect and JSON hooks when it joins (units run no
  constructors).
- The threaded unithost runtime (`lib/libspinel_rt_mt_unithost.a`).
- `sp_unit_send` in the default arms of poly dispatch and writer switches;
  `sp_unit_exc_text` for exception text.
- An inherited `self.new` of an imported class keeps its seeded return
  (`src/analyze_rbs.c`).
- A unit always has the class machinery (`sp_poly_unbox_cls`).
- The runtime's unit types are `sp_unit_rec` and `sp_unit_hooks`: a Ruby
  class `Unit` compiled to `sp_Unit` and clashed.
- `k.new` on another unit's class (`sp_unit_new_hook`), ARGV for a program
  of units (`sp_unit_args`), a subclass of another unit's frozen class
  (`sp_unit_rec.superclass`).
- A top-level `return` in a unit's init (`void NAME_init`) wrote a value
  (`g_c_ret_void` in `src/codegen.c`).
- A program of units is threaded when a unit uses threads, and `spinel
  link`'s main ends with `sp_unit_main_end` (the exit drain of threads).
- `sp_unit_of` maps a singleton class and a `Class.new` class to its
  unit; the runtime asks the other units for their exception classes
  (`sp_exc_subclass_more_fn`).
- A unit's pad modules are no class values, a unit's Symbol is no static
  literal row, and a unit emits its class display hooks.
