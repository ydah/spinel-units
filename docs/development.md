# Development

## The spinel of the tests

`SPINEL_COMMIT` names the commit of spinel that `make test` builds and
uses. `make spinel` clones spinel into `build/spinel` and builds it there.
To use a spinel you built, give `SPINEL_DIR`:

```sh
make test SPINEL_DIR=$HOME/src/spinel
```

To take `build/spinel` and `build/fork` from a clone of spinel on this
machine, as worktrees of it and not as clones, give `SPINEL_GIT`:
`make test SPINEL_GIT=$HOME/src/spinel`.

| Command | What it does |
|---|---|
| `make test` | `test/run.sh`: the stubs and the driver of `test/fixtures/shop.rbs`, then spinel compiles and runs them and infers `shop.spinel.rbs`; the conformance tests of `docs/spec` (`test/spec/run.rb`) |
| `make bench` | `bench/m0.sh`: the M0 measurement (`bench/unit-m0.md`) |
| `make fork` | clones the fork (`FORK_REPO`, `FORK_REF`) into `build/fork` and builds it |
| `make workarounds` | `tools/workaround_check.sh`: runs the reproducer of each entry of `docs/spinel-workarounds.md`, and fails when one is fixed or open against the doc |
| `make hooks` | `tools/hooks_check.rb`: fails when a hook of the fork's runtime is neither passed on to its unit nor in `test/hooks.allow` |
| `make split-check` | `tools/split_check.rb`: splits each test program of the fork in two units and compares the output; fails on a failure `test/split/triage` does not name (`SAMPLE=10`: every tenth program) |
| `make units-corpus` | the fork's `tools/units_corpus.sh`: each test program built as one unit; fails on a failure `test/units-corpus.known` does not name |
| `make bench-units` | M0, M2, M3 and M4 of the units as JSON rows in `build/bench/results.jsonl`, and their indicators (`bench/report.rb`); `BASELINE=OLD.jsonl` fails on a regression |
| `make upgrade_spinel` | writes the master of spinel to `SPINEL_COMMIT` and runs `make test` |
| `make check-spinel-master` | runs the tests on the master of spinel in `build/spinel-master`, without moving the pin |

To check another implementation of `spinel iface` against the spec:
`SPINEL_IFACE="build/fork/bin/spinel iface" sh test/run.sh`.

CI runs `make test` on the pin at every push, and `make check-spinel-master`
every week. The weekly job may fail: it tells that the next
`make upgrade_spinel` needs work. Every week CI also runs the checks of
the units on the fork (the conformance of its `spinel iface`, the
workarounds on the pin and on the master of spinel, the hooks, the
units-corpus, the split check on every twentieth program) and
`make bench-units` against the results of the last weekly run, which it
keeps as the artifact `bench-units`.

## Moving the pin

1. `make upgrade_spinel`.
2. When the test passes, commit `SPINEL_COMMIT` alone.
3. When it fails, find the case in the table below, fix it, and commit the
   fix with `SPINEL_COMMIT`.

## When a change of spinel breaks a check

A workaround of this work may be the cause, or may become removable: see
[spinel-workarounds.md](spinel-workarounds.md), and update it.

| What fails | Likely cause | What to do |
|---|---|---|
| `make spinel` | the build of spinel changed (a new `make deps` step, a renamed target) | follow the README of spinel and change the target `spinel` of the Makefile |
| `stub` or `driver` | a change of the `rbs` gem, not of spinel | read the diff; when the new output is right, write it to `test/fixtures` |
| `compile and run` | spinel refuses a stub (inline RBS, `yield`, a literal) | reduce the stub to the line spinel refuses; change `tools/stub.rb` to avoid it, or report it to spinel |
| `inferred rbs` | spinel infers other types for the stubs, or writes RBS in another form | when the new types are at least as precise, write the new file to `test/fixtures/shop.spinel.rbs`; when they are less precise, report it to spinel and keep the pin |
| `bench/m0.sh` stops | `test/scale/gen.sh` or `--timing` changed | change `bench/m0.sh` to the new form |
