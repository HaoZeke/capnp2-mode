.PHONY: byte-compile test docs prose links check

EMACS ?= emacs

byte-compile:
	$(EMACS) -Q --batch -L . --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile capnp2-mode.el

test: byte-compile
	$(EMACS) -Q --batch -L . -l test/capnp2-highlight-test.el -f ert-run-tests-batch-and-exit

docs:
	$(EMACS) -Q --batch -l docs/export.el

prose:
	python3 test/prose_check.py

links: docs
	python3 test/check_links.py

check: test prose links
