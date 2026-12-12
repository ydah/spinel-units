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
| U8 (prototype) | Fingerprint of an interface | `tools/fingerprint.rb`; no manifest yet |
| U1-U4 | Units in one process: one Symbol table, prefixed names, class ids per unit, hooks by class id | done on `units-runtime` |
| U5-U14 | Interfaces, imported classes, typed calls, checks, manifest, `spinel link`, `Spinel::Unit.load`, frozen classes, docs | done on `units-iface` (stacked on `units-runtime`) |
| Checks | `make test-corpus` and `tools/plan_check.sh` (U6b) of the fork; `make units-test`; `make units-corpus` (each test program as one unit) | test-corpus: no failure the pin does not have; plan_check: 0 conflicts; units-test 8/8; units-corpus 3381 pass, 16 fail of 3517 sampled |
| Pin | spinel master the fork and `SPINEL_COMMIT` are on | 08c8b1274666 (PR #14755); units-runtime ef5aa920f5, units-iface 2dc324f684 |

## Use

```sh
make test                 # builds the spinel of SPINEL_COMMIT in build/spinel
make test SPINEL_DIR=~/src/spinel   # or uses a spinel you built
make bench                # the M0 measurement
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
