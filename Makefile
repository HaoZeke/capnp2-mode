.PHONY: byte-compile test lint docs prose links examples check clean

EMACS ?= emacs
BATCH = $(EMACS) -Q --batch -L . -L test
TESTS = $(wildcard test/*-test.el)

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

check: test lint prose links examples

clean:
	rm -rf capnp2-mode.elc site .elpa
