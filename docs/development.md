# Development

## The spinel of the tests

`SPINEL_COMMIT` names the commit of spinel that `make test` builds and
uses. `make spinel` clones spinel into `build/spinel` and builds it there.
To use a spinel you built, give `SPINEL_DIR`:

```sh
make test SPINEL_DIR=$HOME/src/spinel
```

| Command | What it does |
|---|---|
| `make test` | `test/run.sh`: for each `test/fixtures/NAME.rbs`, the stubs and the driver, which ruby runs; then spinel compiles and runs them and infers `NAME.spinel.rbs` when it is there |
| `make bench` | `bench/m0.sh`: the M0 measurement (`bench/unit-m0.md`) |
| `make corpus` | `test/corpus.sh`: `tools/stub.rb` on the RBS that spinel infers for each 30th of its tests; one line per program (`ok`, `norbs`, `rbs`, `tool`, `ruby`) and the counts. Not in CI: it takes about 10 minutes |
| `make upgrade_spinel` | writes the master of spinel to `SPINEL_COMMIT` and runs `make test` |
| `make check-spinel-master` | runs the tests on the master of spinel in `build/spinel-master`, without moving the pin |

CI runs `make test` on the pin at every push, and `make check-spinel-master`
every week. The weekly job may fail: it tells that the next
`make upgrade_spinel` needs work.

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
| `NAME ruby` | the stubs or the driver are not valid Ruby, or the driver calls a stub with wrong arguments | a defect of `tools/stub.rb`: fix it |
| `inferred rbs` | spinel infers other types for the stubs, or writes RBS in another form | when the new types are at least as precise, write the new file to `test/fixtures/NAME.spinel.rbs`; when they are less precise, report it to spinel and keep the pin |
| `bench/m0.sh` stops | `test/scale/gen.sh` or `--timing` changed | change `bench/m0.sh` to the new form |
