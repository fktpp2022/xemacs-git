# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

@AGENTS.md

## Build and Test Commands

### Build System (CMake)
The project uses CMake for out-of-source builds.

- **Configure** (`../install` is the local install tree; adjust for your layout):
  ```bash
  cmake -S . -B build -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_INSTALL_PREFIX="$(cd .. && pwd)/install"
  ```
- **Full Build**: `cmake --build build -j$(nproc)` (Compiles C, byte-compiles Lisp, builds modules, and creates the dump file)
- **Clean Rebuild**: `rm -rf build` then re-run Configure and Full Build; always verify clean builds after changing CMake target dependencies
- **Compile C Only**: `cmake --build build --target xemacs` (Relinks the raw binary; does NOT update Lisp files)
- **Byte-compile & Dump**: `cmake --build build --target dump` (Compiles `.el` $\rightarrow$ `.elc` and produces `xemacs.dmp`)
- **Build Info Pages**: `cmake --build build --target info_pages`
- **Install**: `cmake --install build` (installs into the configured prefix)

### Testing
Tests are integrated with CTest.

- **Run All Tests**: `ctest --test-dir build` or `make -C build check`
- **Run Specific Tests**: `ctest --test-dir build -R <regexp>` (e.g., `ctest --test-dir build -R module-tests`)
- **Verbose Output**: `ctest --test-dir build -V` or `ctest --test-dir build --output-on-failure`
- **List Tests**: `ctest --test-dir build -N`

## Architecture Overview

### Core Structure
- `src/`: Core C source code (the VM, Lisp evaluator, and core system).
- `lisp/`: Emacs Lisp source files.
- `lib-src/`: Utility programs (e.g., `etags`, `gnuserv`).
- `lwlib/`: Widget library for the GUI.
- `modules/`: Dynamic modules.
- `tests/automated/`: The automated test suite.
- `docs/adr/`: Architecture Decision Records (refer to these for the "why" behind design choices).
- `GLOSSARY.md`: Domain-specific vocabulary for the project's current focus (e.g., ELPA, font configuration).

### Key Technical Constraints
- **GC Rooting (C)**: When creating Lisp objects in C, they must be rooted using `NGCDECL1`/`NGCPRO1` (or `GCPRO1_ARRAY`) to prevent the Garbage Collector from sweeping them before they are stored in a rooted structure.
- **Bytecode Parity**: VM opcodes mirroring Lisp subrs (e.g., `Bvarset` vs `Fset`) must implement the same semantic guards (like `LEXBIND_ENV_ACTIVE_P`) to ensure consistency between interpreted and compiled code.
- **Lisp Pipeline**: Be aware that the `xemacs` target skips the Lisp pipeline. If you edit `.el` files, you must run the `dump` target or a full build to see changes in the dumped binary.
