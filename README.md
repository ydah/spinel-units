# spinel-units

Tools for the separate compilation of [Spinel](https://github.com/matz/spinel)
programs, with RBS as the boundary between the parts.

Spinel infers the types of a whole program at once. A large program pays
for the whole inference at every build. Here a program is split into
units: each unit is compiled on its own against the interfaces (RBS) of the
others, and the units share one runtime in the process.

The runtime side (units in one process, `spinel --unit`) is a branch of a
fork of spinel: `units-runtime` and, on top of it, `units-iface` of
[ydah/spinel](https://github.com/ydah/spinel/tree/units-iface). Its
`docs/units.md` is the user guide.

## Status

| Milestone | What | Status |
|---|---|---|
| M0 | Stubs from an interface; the inference time of the app on stubs | done: `tools/stub.rb`, `bench/unit-m0.md` |
| U8 (prototype) | Fingerprint of an interface | superseded by U15 |
| U1-U4 | Units in one process: one Symbol table, prefixed names, class ids per unit, hooks by class id | done on `units-runtime` |
| U5-U14 | Interfaces, imported classes, typed calls, checks, manifest, `spinel link`, `Spinel::Unit.load`, frozen classes, docs | done on `units-iface` (stacked on `units-runtime`) |
| Checks | `make test-corpus` and `tools/plan_check.sh` (U6b) of the fork; `make units-test`; `make units-corpus` (each test program as one unit) | test-corpus: no failure the pin does not have; plan_check: 0 conflicts; units-test 8/8; units-corpus 16350 pass, 81 fail, 593 skipped of 17024 (2026-12-22; 35 of the 81 passed on the fork's branches of 2026-12-13, not merged yet; `test/units-corpus.known`) |
| U15 | The spec of the boundary: .iface 2 and the manifest, with conformance tests | done: `docs/spec/iface.md`, `docs/spec/manifest.md`, `test/spec` (reference: `tools/fingerprint.rb`, `tools/stale.rb`); the fork's .iface 1 differs where `test/spec/differences` says |
| U16 | The reproducers of the workarounds in one script | done: `make workarounds`; W1 and W7 fixed on the fork, W13 and W15 fixed upstream, the rest open |
| U17 | M2 (incremental build), M3 (interfaces accepted), M4 (cost of a boundary), with a baseline | done: `make bench-units` (`bench/report.rb` compares a run with a baseline); no results recorded yet |
| U18 | Each test program split in two units | done: `make split-check`; 786 pass, 3235 fail, 13003 skipped of 17024 (`docs/split-check.md`) |
| U19 | The failures of units-corpus, each to a fix, a W entry or a limit | done: `test/units-corpus.known` |
| Hooks | Each runtime hook passed on to its unit | done: `make hooks`; 77 hooks, 62 passed on, 15 allowed (`test/hooks.allow`) |
| Fork | U20 and after: the fork's side of .iface 2, the manifest and the fixes the checks found | not here: in ydah/spinel |
| Pin | spinel master the fork and `SPINEL_COMMIT` are on | e5147b0cec26 (master of 2026-12-21); units-runtime 2ab7837867, units-iface 1456ed8589 |

## Use

```sh
make test                 # builds the spinel of SPINEL_COMMIT in build/spinel
make test SPINEL_DIR=~/src/spinel   # or uses a spinel you built
make bench                # the M0 measurement
make fork                 # builds the fork with the units in build/fork
make workarounds hooks split-check units-corpus bench-units   # the checks and measurements of the units
ruby tools/stub.rb stub   sig.rbs > stub.rb
ruby tools/stub.rb driver sig.rbs > driver.rb
```

`tools/stub.rb` needs the `rbs` gem (bundled with Ruby 3.4 and later).

## Development

`SPINEL_COMMIT` pins the spinel that the tests use. See
[docs/development.md](docs/development.md) for moving it and for what to
do when spinel breaks a check, and [CONTRIBUTING.md](CONTRIBUTING.md).
[docs/spinel-workarounds.md](docs/spinel-workarounds.md) lists where this
work goes around a problem that spinel should fix.

## License

MIT. See [LICENSE](LICENSE).
