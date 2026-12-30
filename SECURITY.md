# Security notes

These notes describe `capnp2-mode` 0.0.2 in `capnp2-mode.el`.
The mode applies faces to schema text.
The buffer text stays the text you opened.

## Work the mode does

`capnp2-mode` derives from `c-mode`.
Enabling it runs `c-mode`, then sets these 7 buffer-local values:

- `font-lock-defaults` is `((capnp2-font-lock-keywords))`
- `comment-start` is `"# "`
- `comment-end` is `""`
- `indent-line-function` is `c-indent-line`
- `c-opt-cpp-prefix` is `` "a\\`" ``
- `c-anchored-cpp-prefix` is `` "a\\`" ``
- `c-opt-cpp-start` is `` "a\\`" ``

The `auto-mode-alist` entry is `("\\.capnp2\\'" . capnp2-mode)`.
That regexp matches `foo.capnp2`.
A name ending in `.capnp` does not match that regexp.
`string-match` returns nil for `foo.capnp`.
On Emacs 29.3, `string-match` of `\\.capnp2\\'` against `foo.capnp2` returns 3, and the match text is `.capnp2`.
`string-match` against `foo.capnp2.bak` returns nil.

The mode body sets these 7 values with `setq-local`.
It then resets the CC Mode macro cache, string fence markers, and state cache, and rescans the whole buffer with `c-before-change` and `c-after-change`.
The rescan runs inside `with-silent-modifications` and changes text properties only, so the buffer text and its modified flag stay the same.
Last, the body sets `c-in-after-change-fontification` to nil, the value it has after `c-mode`.
A search of `capnp2-mode.el` for `call-process` returns an empty result.
The same search for `start-process`, `make-process`, and `shell-command` returns an empty result.
`c-mode` adds `flymake-cc` to the buffer-local `flymake-diagnostic-functions`.
`flymake-cc` calls `make-process` when flymake runs that function.
The process reads the buffer text on standard input.
`flymake-cc-command` defaults to `flymake-cc-use-special-make-target`.
That function returns `make`, `check-syntax`, and `CHK_SOURCES=-x c -c -` when `make` is on `exec-path` and the major mode is not derived from `c++-mode`.
The `capnp` executable is a program you run yourself.
An `embed` path stays text in the buffer.
The schema text stays data while Emacs evaluates the mode.

## Hooks that run

`define-derived-mode` runs the `capnp2-mode` body before the mode hooks.
`c-mode` calls `run-mode-hooks` for `c-mode-common-hook` and `c-mode-hook` while `delay-mode-hooks` is non-nil.
Those hook functions run after the body.
In Emacs 29.3, `run-mode-hooks` runs these 6 hooks, in this order, when `buffer-file-name` is nil:

1. `change-major-mode-after-body-hook`
2. `prog-mode-hook`
3. `c-mode-common-hook`
4. `c-mode-hook`
5. `capnp2-mode-hook`
6. `after-change-major-mode-hook`

When `buffer-file-name` is non-nil, `hack-local-variables-hook` runs after `capnp2-mode-hook` and before `after-change-major-mode-hook`.
Setting `enable-local-variables` to nil leaves that hook in the same place.
When the file-local variable alist is non-nil, `before-hack-local-variables-hook` runs before `hack-local-variables-hook`.
After `c-mode` loads, `before-hack-local-variables-hook` is `(c-before-hack-hook)`.
`c-before-hack-hook` applies `c-file-style` when that entry is present.
A visited `.capnp2` file with a `#` list that sets `tab-width` to 7 stays in `capnp2-mode` with `tab-width` 7.
A visited `.capnp2` file with a `#` list that sets `c-file-style` to `"k&r"` stays in `capnp2-mode`, with `c-indentation-style` `k&r` and `c-basic-offset` 5.
A visit of a `.capnp2` file with a `#` list that sets `mode` to `text` and `tab-width` to 9 selects `text-mode`, and `tab-width` is 9.

When `c-mode-hook` runs, the buffer already has these values:

- `major-mode` is `capnp2-mode`
- `comment-start` is `"# "`
- `comment-end` is `""`
- `indent-line-function` is `c-indent-line`
- `font-lock-defaults` is `((capnp2-font-lock-keywords))`
- `comment-start-skip` is `"\\(?://+\\|/\\*+\\)\\s *"`
- `comment-end-skip` is nil

A function you put on `c-mode-hook` runs in a `.capnp2` buffer.
A hook that sends the buffer text sends the schema text.
A hook that checks for `major-mode` `c-mode` sees `capnp2-mode`.

## File-local variables

The mode leaves `enable-local-variables` at your setting.
Emacs applies your file-local variable policy when you visit a schema.
A schema can carry a local-variables list in a `#` comment.
That policy stays your Emacs configuration.

## Faces and validity

You run a schema compiler when you need a validity result.

The Cap'n Proto lexer in `lexer.c++` at commit `a375659ea6f8edb55e077b85b3aa0e94dfa573b8` sets `MAX_NESTING_DEPTH` to 64.
`capnp2-mode` fontifies `()`, `[]`, and `{}` with no depth counter.
A buffer of 200 nested parentheses fontifies, and Emacs keeps that buffer open.
A compiler that uses that lexer rejects input past depth 64.

`make-syntax-table` leaves `"` as a string quote, and the mode marks `#` as a comment starter.
Inside `"hello # there"`, the `#` keeps `font-lock-string-face`.
A backtick has punctuation syntax.
In `` `line # inside` `` from `test/highlight-sample.capnp2`, `#` takes `font-lock-comment-delimiter-face`.
The space after `#` takes `font-lock-comment-delimiter-face`.
`font-lock-default-fontify-syntactically` calls `comment-normalize-vars` because `comment-end-skip` is nil.
`looking-at` on the normalized `comment-start-skip` matches `"# "`.
After that space, `font-lock-comment-face` runs through the newline.
That span is `inside`, the closing backtick, the semicolon, and the newline.
The compiler lexer treats backtick text as a string literal.
The faces and the lexer disagree on that line.
You read that line in the compiler when the backtick text matters.

`capnp2-annotation-targets` asks for `font-lock-builtin-face`.
Earlier rules in `capnp2-font-lock-keywords` already assign a face to every alphabetic word in that list.
Font-lock keeps that earlier face.
The word-boundary regexp matches words.
`*` stays outside that match.
On `test/highlight-sample.capnp2`, 0 characters receive `font-lock-builtin-face`.

`capnp2-number-regexp`, `capnp2-type-regexp`, and `capnp2-annotation-regexp` keep each quantifier outside every other quantifier.
`capnp2-float-regexp` is the Lisp string `"\\_<[0-9]+\\.[0-9]*\\([eE][-+]?[0-9]+\\)?\\_>"`.
The optional exponent group contains `[-+]?` and `[0-9]+`.
On Emacs 29.3, `font-lock-ensure` fontifies 2000 copies of the line in `capnp2-long-buffer-fontifies`.
That line is 83 characters, including the newline, so the buffer holds 166000 characters.
The 3 runs took 0.040, 0.029, and 0.047 seconds.
`font-lock-ensure` on 200 nested parentheses took 0.000084 seconds in the slowest of 3 runs.
`test/capnp2-highlight-test.el` bounds the 2000-copy run at 5 seconds.
That file bounds the parenthesis run at 2 seconds.

## Schemas from other authors

You open a `.capnp2` file from someone else the way you open any other untrusted Emacs buffer.
You run the schema compiler, with its nesting limit, when you need a validity result.
The faces record highlighting.
The compiler records validity.

## Reports

The `Homepage` header in `capnp2-mode.el` is the public contact.
That header is <https://github.com/HaoZeke/capnp2-mode>.
You report a problem there.

Face-by-face coverage is in [docs/parity.org](docs/parity.org).
You export that page with `emacs -Q --batch -l docs/export.el` from the repository root.
The HTML file is `docs/parity.html`.
