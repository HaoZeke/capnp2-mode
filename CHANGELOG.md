# Changelog

## 0.1.0

A rewrite on `prog-mode`.
It needs Emacs 28.1 or later, up from 24.3, and no longer loads CC Mode.

- Visiting a `.capnp` file selects the mode, through an autoload cookie; `.capnp2` still does.
- The syntax follows the Cap'n Proto 1.4.0 lexer.
  A `#` comment ends at the newline after a backslash.
  An unterminated string ends at the end of its line.
  Backtick and hex binary strings are strings.
- Font lock reads each statement as the parser does.
  Keywords get a face only in keyword position.
  Declared names, fields, methods, parameters, enumerants, constants, aliases, type references, generic parameters, ordinals, ids, annotations and numbers get their own faces.
  The `capnp2-*-face` faces only inherit standard faces.
- Structural indentation, set by `capnp2-indent-offset` and `capnp2-indent-list-offset`.
  `indent-region` on a 21,459-line schema takes 0.56 s, against 56 s in 0.0.2.
- imenu, `which-function-mode`, and defun motion over nested declarations.
- `xref-find-definitions` and completion at point through imports and `using` aliases, with `capnp2-import-path` for imports that start with `/`.
  Imports are read as local files with file name handlers turned off, and only from local buffers.
- A Flymake backend and `capnp2-compile` when the `capnp` program is installed.
- `capnp2-insert-file-id` and `capnp2-insert-next-ordinal`.
- The example schema is now `examples/point.capnp`.

## 0.0.2

Highlighting and CC Mode indentation for `.capnp2` files.
