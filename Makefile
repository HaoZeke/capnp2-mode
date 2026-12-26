.PHONY: byte-compile ert test docs prose links examples check

EMACS ?= emacs

byte-compile:
	$(EMACS) -Q --batch -L . --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile capnp2-mode.el

ert:
	$(EMACS) -Q --batch -L . -l test/capnp2-highlight-test.el -f ert-run-tests-batch-and-exit
	$(EMACS) -Q --batch -L . -l test/capnp2-mode-tests.el -f ert-run-tests-batch-and-exit

test: byte-compile
	status=0; \
	$(EMACS) -Q --batch -L . -l test/capnp2-highlight-test.el -f ert-run-tests-batch-and-exit || status=$$?; \
	if [ $$status -eq 0 ]; then \
	  $(EMACS) -Q --batch -L . -l test/capnp2-mode-tests.el -f ert-run-tests-batch-and-exit || status=$$?; \
	fi; \
	rm -f capnp2-mode.elc; \
	exit $$status

docs:
	rm -rf site docs/parity.html
	$(EMACS) -Q --batch -l docs/export.el

prose:
	python3 test/prose_check.py

links: docs
	python3 test/check_links.py
	python3 docs/check-links.py .

examples:
	python3 docs/run-blocks.py .

check: test prose links examples
