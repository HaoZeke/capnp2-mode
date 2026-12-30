# Security notes

These notes describe `capnp2-mode` 0.1.0.

## What runs when you visit a schema

Visiting a `.capnp` or `.capnp2` file runs `capnp2-mode`.
The mode sets buffer-local variables and hooks, applies syntax properties and faces, and reads the buffer text.
It does not evaluate schema text and does not start a process.

Two parts read other files:

- `M-.` and completion read the files that the schema imports.
  They are found next to the schema, on `capnp2-import-path`, or in `bin/../include` of the `capnp` installation.
- Completion inside `import "..."` lists directory entries.

They only read those files, and they skip unreadable files.
Every file operation on a name taken from an import string or from `capnp2-import-path` runs with file name handlers turned off.
Emacs then reads each such name as a local file name, so no spelling of it, such as `"//ssh:host:/x.capnp"` or `"../../ssh:host:x.capnp"`, reaches Tramp or another handler.
An imported file is followed only when it exists locally and no file name handler would claim its resolved name.
In a remote buffer, `M-.` and completion do not follow imports.
`capnp2-import-path` is safe as a file-local variable whenever it is a list of strings, because its entries are used only as local directory names.

## What runs only when you ask

| Feature | Process | When |
|---|---|---|
| Flymake backend | `capnp2-program compile -o- -I DIR ... -- FILE` | after you turn on `flymake-mode`, and only if `capnp2-program` was found when the mode started in a local buffer |
| `capnp2-compile` (`C-c C-c`) | `capnp2-compile-command`, or the command above with its output sent to the null device, through `compilation-start` and a shell | when you run it |
| `C-u C-c C-i` | `capnp2-program id` | when you run it |

`capnp compile -o-` writes the compiled request to standard output and starts no code generator plugin.
The Flymake backend passes its arguments as a list, without a shell.
For a buffer with unsaved changes or without a file it writes a temporary `.flymake-*.capnp` file next to the schema.
When that directory is not writable, the file goes to `temporary-file-directory`.
The backend deletes the file when the check ends, when it fails to start, or when you kill the buffer.
The mode does not add the backend in a remote buffer; called there, it starts no process and reports that it supports only local buffers.

`capnp2-program` and `capnp2-compile-command` name programs, so a file-local variable cannot set them without the usual Emacs prompt.

## Reporting a problem

Open an issue at [HaoZeke/capnp2-mode](https://github.com/HaoZeke/capnp2-mode/issues).
For a private report, write to the maintainer at the address in `capnp2-mode.el`.
