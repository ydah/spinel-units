# spinel-units: tools for the separate compilation of Spinel programs.
# See README.md and docs/development.md.

SPINEL_COMMIT := $(shell cat SPINEL_COMMIT)
SPINEL_REPO ?= https://github.com/matz/spinel.git
SPINEL_DIR ?= build/spinel
RUBY ?= ruby
# The fork with the units (docs/spinel-workarounds.md), for the checks that
# need `spinel --unit`, `spinel iface` and `spinel link`.
FORK_REPO ?= https://github.com/ydah/spinel.git
FORK_REF ?= units-iface
FORK_DIR ?= build/fork
NPROC := $(shell getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)

.PHONY: all spinel fork test bench bench-units upgrade_spinel check-spinel-master workarounds

all: test

# The spinel of SPINEL_COMMIT, built in SPINEL_DIR. Give SPINEL_DIR to use
# a checkout you built yourself; then this target does nothing.
spinel:
	@if [ "$(SPINEL_DIR)" = build/spinel ]; then \
	  [ -d build/spinel/.git ] || git clone -q --filter=blob:none $(SPINEL_REPO) build/spinel; \
	  git -C build/spinel fetch -q origin; \
	  git -C build/spinel checkout -q $(SPINEL_COMMIT); \
	  $(MAKE) -C build/spinel deps && $(MAKE) -C build/spinel -j$(NPROC) bin/spinel lib/libspinel_rt.a; \
	fi

# The head of FORK_REF of the fork, built in FORK_DIR. Give FORK_DIR to use
# a checkout you built yourself; then this target does nothing.
fork:
	@if [ "$(FORK_DIR)" = build/fork ]; then \
	  [ -d build/fork/.git ] || git clone -q --filter=blob:none -b $(FORK_REF) $(FORK_REPO) build/fork; \
	  git -C build/fork fetch -q origin $(FORK_REF); \
	  git -C build/fork checkout -q FETCH_HEAD; \
	  $(MAKE) -C build/fork deps && $(MAKE) -C build/fork -j$(NPROC) bin/spinel lib/libspinel_rt.a \
	    lib/libspinel_rt_mt.a runtime-unithost bin/spinel-iface bin/spinel-link bin/spin; \
	fi

# The reproducer of each entry of docs/spinel-workarounds.md, on the fork
# and on SPINEL_DIR. Fails when one shows other than the doc says.
workarounds: spinel fork
	sh tools/workaround_check.sh -f $(FORK_DIR) -p $(SPINEL_DIR)

test: spinel
	SPINEL_DIR=$(abspath $(SPINEL_DIR)) RUBY="$(RUBY)" sh test/run.sh

bench: spinel
	SPINEL_DIR=$(abspath $(SPINEL_DIR)) RUBY="$(RUBY)" sh bench/m0.sh 20 50 100 200

# M0, M2 and M4 of the units on the fork, as JSON rows in
# build/bench/results.jsonl, and their indicators (bench/report.rb). With
# BASELINE=OLD.jsonl, fails when an indicator is worse than in OLD.
bench-units: fork
	mkdir -p build/bench
	{ SPINEL_DIR=$(abspath $(FORK_DIR)) RUBY="$(RUBY)" sh bench/m0.sh --json 20 50 100 200 && \
	  SPINEL_DIR=$(abspath $(FORK_DIR)) sh bench/m2.sh --json && \
	  SPINEL_DIR=$(abspath $(FORK_DIR)) sh bench/m4.sh --json; } > build/bench/results.jsonl
	$(RUBY) bench/report.rb $(if $(BASELINE),--baseline $(BASELINE)) build/bench/results.jsonl

# Move the pin to the master of spinel, then test. Commit SPINEL_COMMIT
# when the test passes; see docs/development.md when it does not.
upgrade_spinel:
	git ls-remote $(SPINEL_REPO) refs/heads/master | cut -f1 > SPINEL_COMMIT
	@echo "SPINEL_COMMIT: $$(cat SPINEL_COMMIT)"
	$(MAKE) test

# Test on the master of spinel without moving the pin.
check-spinel-master:
	[ -d build/spinel-master/.git ] || git clone -q --filter=blob:none $(SPINEL_REPO) build/spinel-master
	git -C build/spinel-master fetch -q origin
	git -C build/spinel-master checkout -q origin/master
	$(MAKE) -C build/spinel-master deps
	$(MAKE) -C build/spinel-master -j$(NPROC) bin/spinel lib/libspinel_rt.a
	SPINEL_DIR=$(abspath build/spinel-master) RUBY="$(RUBY)" sh test/run.sh
