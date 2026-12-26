# Security notes

These notes describe `capnp2-mode` 0.0.2 as implemented in `capnp2-mode.el`. The mode applies faces to schema text. The buffer text stays the text you opened.

## Work the mode does

`capnp2-mode` derives from `c-mode`. Enabling it runs `c-mode`, then sets these buffer-local values:

- `font-lock-defaults` is `((capnp2-font-lock-keywords))`
- `comment-start` is `"# "`
- `comment-end` is `""`
- `indent-line-function` is `c-indent-line`

The `auto-mode-alist` entry that the file evaluates is `("\\.capnp2\\'" . capnp2-mode)`. A file named `foo.capnp` does not match that regexp.

`capnp2-mode.el` contains no `call-process`, `start-process`, `make-process`, or `shell-command`. Enabling the mode does not run `capnp`, does not open `embed` paths, and does not evaluate the schema as Lisp.

## Hooks that run

`c-mode` runs `c-mode-hook` in the schema buffer before the `capnp2-mode` body. A function you added for C buffers runs for a `.capnp2` buffer too. `capnp2-mode-hook` runs after the body. A C hook that sends buffer text to a language server sends the schema text when you open the schema.

## File-local variables

The mode leaves `enable-local-variables` alone. Emacs applies your normal file-local variable policy when you visit a schema. A schema file can carry a local-variables list in a `#` comment. That policy is Emacs configuration, and this mode does not replace it.

## Faces are not a validity result

You still run a schema compiler when you need to know that a file is a legal schema.

The Cap'n Proto lexer in `lexer.c++` at commit `a375659ea6f8edb55e077b85b3aa0e94dfa573b8` defines `MAX_NESTING_DEPTH` as 64. `capnp2-mode` does not count `()`, `[]`, or `{}`. A buffer that contains 200 nested parentheses fontifies, and Emacs keeps the buffer open. A compiler that uses that lexer rejects input past the limit of 64.

`make-syntax-table` leaves `"` as a string quote, and the mode marks `#` as a comment starter. Inside `"hello # there"`, the `#` keeps `font-lock-string-face`. A backtick has punctuation syntax. In the line `` `line # inside` ``, `#` takes the comment delimiter face and the rest of the line, including the closing backtick, takes the comment face. The compiler's lexer treats backtick text as a string literal. The faces and the lexer disagree on that line, so you read the line in the compiler if the backtick text matters.

`capnp2-annotation-targets` asks for `font-lock-builtin-face`. Earlier rules in `capnp2-font-lock-keywords` already assign a face to every alphabetic word in that list, and font-lock keeps the earlier face. The word-boundary form of that regexp does not match `*`. On `test/highlight-sample.capnp2`, zero characters receive `font-lock-builtin-face`.

`capnp2-number-regexp`, `capnp2-float-regexp`, `capnp2-type-regexp`, and `capnp2-annotation-regexp` each use a single level of repetition. A quantifier there does not contain another quantifier. In Emacs 29.3, fontifying 4000 copies of one schema line (332000 characters) took 0.088 seconds, and fontifying 200 nested parentheses took less than 0.001 seconds. `test/capnp2-highlight-test.el` repeats both checks with a 5 second bound and a 2 second bound.

## Schemas you did not write

You open a `.capnp2` file from someone else the way you open any other untrusted Emacs buffer. You run the schema compiler, with its nesting limit, when you need a validity result. The faces do not answer that question.

## Reports

This repository does not list a private security contact. The `Homepage` header in `capnp2-mode.el` is <https://github.com/HaoZeke/capnp2-mode>. You can report a problem there.

Face-by-face coverage is in [docs/parity.org](docs/parity.org). You export that page to HTML with `emacs -Q --batch -l docs/export.el` from the repository root. The HTML file is `docs/parity.html`.
