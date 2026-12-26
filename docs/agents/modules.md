# Dynamic modules

How the CMake build compiles and loads the `modules/*/*.c` dynamic modules.

## What a module needs

- Module sources register Lisp entries with `DEFUN`/`DEFVAR` and define
  `syms_of_<name>` and `vars_of_<name>`.
- Every module also needs a generated init source, usually `<modname>_i.c`.
  It is produced by `ellcc --mode=init` and defines `emodule_compiler`,
  `emodule_name`, `emodule_version`, `emodule_title`, `emodule_coding`, and
  `docs_of_<name>`. `src/emodules.c` rejects a module missing any of these
  (`Invalid dynamic module: Missing symbol`).
- The init flow runs `lisp/make-docfile.el` in `-E` mode to collect
  `CDOCSUBR`/`CDOCSYM` docstrings. `lisp/ellcc.el` reads configuration through
  `lisp/config.el`, which loads the CMake-generated `config-values.el` from
  `build/lisp/` (CMake writes it at configure time from
  `cmake/config-values.el.in`; it ships with the Lisp tree).
- CMake compiles modules with `HAVE_CONFIG_H`, `EMACS_MODULE`,
  `XEMACS_MODULE`, `xemacs`, and `emacs`, matching `ellcc`; the module macros
  in `src/emodules.h` depend on `EMACS_MODULE`.
- With TLS enabled the module sources need the OpenSSL headers:
  `src/emodules.h` pulls in `src/lstream.h` → `src/tls.h` →
  `<openssl/ssl.h>`. Modules do not link `xemacs-core`, so they cannot
  inherit its include directories; `xemacs_add_openssl_includes` in
  `cmake/XEmacsConfigure.cmake` adds the path to both the core and the
  module targets.

## Symbol export

`dlopen` resolves a module's core imports (`Qstringp`, `Fprovide`, ...) from
the running executable's dynamic symbol table. The host must therefore export
its symbols. `src/CMakeLists.txt` sets `ENABLE_EXPORTS ON` for `xemacs` and
`temacs` when `HAVE_MODULES` is on (`-rdynamic` on ELF, the Darwin
equivalent). Without it, loading fails with `undefined symbol: Qstringp`.

## Build ordering

Module init generation needs the built `xemacs`, compiled `ellcc.elc`, and the
early-compiled `make-docfile.elc`, so module targets depend on `build-all`.
Do not depend on the `UPDATE-ELC-2-DONE` stamp file from `modules/CMakeLists.txt`:
CMake emits a separate rule for the same output in each directory, and parallel
builds race two `update-elc-2` invocations.

## Loading from the build tree

The dumped image sets `module-load-path` to `build/modules` (for module
autoloads), while CMake puts module libraries in `build/lib`. A test running
`build/bin/xemacs` must add `(expand-file-name "../lib" invocation-directory)`
to `module-load-path`, as `tests/automated/module-tests.el` does. Installed
modules land in `lib/xemacs-21.5-b36/<config>/modules`.

## References

- `modules/CMakeLists.txt`: current module targets and init generation.
- `lisp/ellcc.el`: compile/link/init driver.
- `lisp/make-docfile.el`: `-E` module documentation scanner.
- `src/emodules.c`: module loading and validation.
- `man/emodules.texi`: module writer documentation.
