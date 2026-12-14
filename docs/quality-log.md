# Quality log

A log of the quality rounds on split compilation: this repository and the
fork branches `units-runtime` and `units-iface` of ydah/spinel. Each entry
is a hypothesis, how it was checked, and the result.

## Round 1 (Spinel 08c8b1274666)

| Hypothesis | How verified | Result |
| --- | --- | --- |
| On Linux, a units host links the whole runtime archive, whose String#crypt needs libcrypt. | CI run 49095065556 (Ubuntu): units-test 3 passed, 6 failed, all on an undefined `crypt`. | Fixed in ydah/spinel#8. The units workflow now also runs for PRs to `units-*` branches. |
| `units_corpus.sh` links a unit that calls String#crypt without libcrypt. | Debian container: the three crypt programs pass 0 of 3 without `-lcrypt`, 3 of 3 with it. | Fixed in ydah/spinel#8 (from review). |
| `sp_unit_main_end` ran only the runnable threads: no at_exit hooks and no exit status from them, and no end of the other threads. | `thread_exit_kills_yielding_threads` failed in the corpus. A linked program whose hook calls `exit 7` ended with status 0. | Fixed in ydah/spinel#2: the root kernel defines `sp_unit_main_end`, which returns the hooks' status. Units interface change. |
| `spinel link` keeps a root kernel that an older compiler wrote. | After `sp_unit_main_end` was removed from `link-root.c`, the next link failed with an undefined `sp_unit_main_end`. | Fixed in ydah/spinel#2 (from review). The root is keyed on the compiler's version. |
| The root kernel interns dynamic Symbols for every unit but takes no lock unless it has Threads itself. | `test/units/symbols` (8 threads interning) crashed in 50 of 50 runs without the lock. | Fixed in ydah/spinel#9. |
| `units_corpus.sh` does not run a program the way make test does: it uses the wrong directory and keeps trailing CRs. | Five corpus failures depended on `__FILE__` or relative paths. issue_3325_poly_str_shl_store differed only in its CRs. | Fixed in ydah/spinel#10. |
| A program of units installs no default SIGINT and SIGTERM handlers. | `signal_default_term_and_int` and `process_spawn_signal_then_wait` died by SIGTERM. `test/units/signal` fails without the change. | Fixed in ydah/spinel#15 (`sp_unit_main_begin`). Units interface change. |
| `--ext-class all` loses `Array#flat_map`. | A minimal program on clean 08c8b1274666 raises NoMethodError, while CRuby prints `[1, 2]`. | Spinel bug, reported for a Spinel PR. Workaround W13. |
| `--ext-class all` makes `Process.kill` threaded. | A minimal program on clean 08c8b1274666 compiles to C marked `SPINEL_USES_THREADS` with the flag, and without that mark when the flag is off. | Spinel bug, reported for a Spinel PR. Workaround W14. |
| The classes of a builtin library (`require "set"`) get class ids below `--unit-base`. | `p` of a boxed Set in a unit prints `#<:0x...>`: Set has id 0 (`SPINEL_UNIT_SHIFT`), and `sp_unit_of(0)` finds no unit. Two units that both require set would share id 0. | Open (poly_block_mutator_beside_user). The fix moves such classes into the unit's range, a larger change. |
| `program_name_guard`: `__FILE__ == $0` in a unit. | In a program of units, `$0` is the program, not the unit's source. | Open: this is a design question, because no unit is the entry script. |
| object_method_bare_call_reaches_method_missing, step_boxed_float_step_walks_floats, bundle_misc_c_36, defined_call_on_boxed_class_value | Corpus diffs were seen: NoMethodError where NameError is expected, a different last Float digit, and `false` where `true` is expected. | Open: not diagnosed in this round. |
