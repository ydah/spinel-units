# spinel-units: tools for the separate compilation of Spinel programs.
# See README.md and docs/development.md.

SPINEL_COMMIT := $(shell cat SPINEL_COMMIT)
SPINEL_REPO ?= https://github.com/matz/spinel.git
SPINEL_DIR ?= build/spinel
RUBY ?= ruby
NPROC := $(shell getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)

.PHONY: all spinel test bench corpus upgrade_spinel check-spinel-master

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

test: spinel
	SPINEL_DIR=$(abspath $(SPINEL_DIR)) RUBY="$(RUBY)" sh test/run.sh

bench: spinel
	SPINEL_DIR=$(abspath $(SPINEL_DIR)) RUBY="$(RUBY)" sh bench/m0.sh 20 50 100 200

# tools/stub.rb on the RBS that spinel infers for each 30th of its tests.
corpus: spinel
	SPINEL_DIR=$(abspath $(SPINEL_DIR)) RUBY="$(RUBY)" sh test/corpus.sh 30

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
