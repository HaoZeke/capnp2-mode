.PHONY: byte-compile test lint corpus bench fixtures docs prose links examples check clean

EMACS ?= emacs
CAPNP ?= capnp
ROUNDS ?= 5
OLD ?=
BATCH = $(EMACS) -Q --batch -L . -L test
TESTS = $(wildcard test/*-test.el)
FIXTURES = examples/point.capnp test/fixtures/main.capnp test/fixtures/lib/shapes.capnp \
	$(wildcard test/behaviour/*.capnp)

byte-compile:
	$(BATCH) --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile capnp2-mode.el

test: byte-compile
	status=0; \
	for t in $(TESTS); do \
	  $(BATCH) -l $$t -f ert-run-tests-batch-and-exit || status=1; \
	done; \
	rm -f capnp2-mode.elc; \
	exit $$status

lint:
	$(EMACS) -Q --batch -l test/lint.el -f capnp2-lint-batch

corpus:
	$(BATCH) -l test/corpus-check.el -f capnp2-corpus-check-batch test/corpus

bench:
	$(BATCH) -l test/bench.el -f capnp2-bench-batch $(ROUNDS) $(OLD)

fixtures:
	for f in $(FIXTURES); do \
	  $(CAPNP) compile -o- -I test/fixtures/include -I test/behaviour/include $$f > /dev/null || exit 1; \
	done

docs:
	rm -rf site
	$(EMACS) -Q --batch -l docs/export.el

prose:
	python3 test/prose_check.py

links: docs
	python3 test/check_links.py
	python3 docs/check-links.py .

examples:
	EMACS='$(EMACS)' python3 docs/run-blocks.py .

check: test lint corpus prose links examples

clean:
	rm -rf capnp2-mode.elc site .elpa
