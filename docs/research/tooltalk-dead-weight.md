# ToolTalk Deprecation Assessment

> **STATUS (2026-12): Dead Weight.**
>
> ToolTalk is a 1990s Sun/DEC IPC protocol (used by CDE, OSF, Solaris `tool`/`ttsession`). It is not shipped as a library by any major Linux distribution, has no maintained standalone implementation, and is effectively obsolete. The XEmacs fork's CMake build system cannot enable ToolTalk. Deleting `src/tooltalk.c` (and its guarded consumers) is safe.
>
> The survey in §2 records the tree as it stood before the deletion; this same change then removed the option, `src/tooltalk.c`, the guarded consumer blocks, and `tests/tooltalk/*`.

---

## 1. Is ToolTalk Live in 2026?

### 1.1 Distribution Package Status

| Distro | Search Result |
|--------|---------------|
| Debian (all suites) | **No packages** containing "tooltalk" in names (`packages.debian.org`) |
| Ubuntu (all suites) | **No packages** (`packages.ubuntu.com`) |
| Fedora (44/45/EPEL) | **No results** (`packages.fedoraproject.org`) |
| Arch Linux (official) | **0 packages** (JSON API `archlinux.org/packages/search/json/`) |
| AUR (Arch User Repo) | **0 packages** (`aur.archlinux.org/rpc/v5/search/tooltalk`) |
| Alpine Linux | **No results** (`pkgs.alpinelinux.org`) |
| openSUSE | **No results** (`build.opensuse.org/search`) |

### 1.2 Maintained Open-Source Implementations

- **GitHub code search**: `libtooltalk` → 0 results. `tt_message_create` → 494 hits, dominated by [cdesktopenv/cde](https://github.com/cdesktopenv/cde) and its forks (calmsacibis995, dimmus, lkujaw, juddy, cddadr, arcfide, slapin, ThomasAdam). No independent `libtooltalk` library repos exist.
- **[cdesktopenv/cde](https://github.com/cdesktopenv/cde)**: Actively maintained (pushed 2026-07-09; `cde/lib/tt` commits 2026-06-03, C23 fixes 2025-12-31). ToolTalk implementation lives *inside* CDE, bundled, not packaged as a standalone system library.
- **[NsCDE](https://github.com/NsCDE/NsCDE)** (modern CDE desktop based on FVWM, pushed 2026-10-13): Explicitly criticizes CDE's "insecure RPC and obsolete tooltalk procedures" ([NsCDE doc](https://raw.githubusercontent.com/NsCDE/NsCDE/master/doc/docbook/NsCDE.txt)).
- **Other DEs** (GNOME, KDE, MATE, Cinnamon, Xfce, Budgie): 0 ToolTalk code hits in their orgs/repos.

### 1.3 Solaris/illumos Status

- **Oracle Solaris 10**: Patch readme ([updates.oracle.com/readme/10_Recommended](https://updates.oracle.com/readme/10_Recommended)) lists "CDE 1.6: Tooltalk Runtime patch for Solaris 10" (119955-05, obsoleted by 143733-03) and "CDE 1.6: ToolTalk RPC patch" (143733-01). Solaris 7/8 release-notes PDFs (docs.oracle.com) document ToolTalk patches (1998–2000 era).
- **Oracle Docs**: Current Oracle Help Center search for ToolTalk returns no relevant results; Solaris 11.4 man-page URLs (e.g. `tt_open(3TOOLTALK)`) return 404.
- **illumos-gate** (living Solaris derivative, pushed 2026-12-19): 
  - No `usr/src/lib/libtt`, `usr/src/cmd/ttsession`, `tt_c.h`, or `tt_message_create` (code search: 0 hits).
  - Only 3 hits for "tooltalk": SMF profile references (`generic_limited_net.xml`, `inetd_generic.xml`) and `mfsthistory` (manifest history file). The manifest `cde-ttdbserverd.xml` does not exist in the gate (404). ToolTalk implementation removed; profiles are stale.
- **OpenIndiana (oi-userland)**: `components/closed/tooltalk/` contains an **empty package** (Makefile: "for now only an empty package to satisfy the SunRay Server install requirements", commit 5ff2d82c6, 2025-07-04). The ToolTalk library is dead; only a placeholder stub package remains for a deprecated SunRay dependency.

### 1.4 Upstream XEmacs Status

- [zakinko/XEmacs](https://github.com/zakinko/XEmacs) (mirror of foss.heptapod.net/xemacs/xemacs):
  - Last `tooltalk.c` touch: f0a976292 2026-06-25 (mechanical LISP_OBJECT_HEADER refactor).
  - Last functional change: ~2002–2005 (CVS imports r19-14 to r21-2-22; mechanical sweeps 2010+).
  - `configure.ac` still has `--with-tooltalk` autodetect (checks `tt_c.h` + `-ltt`), but default is no.
  - INSTALL line 94–95: "Motif, CDE, Tooltalk: Mostly useful on Solaris systems (CDE and Tooltalk **may be obsolete**)."
  - No active ToolTalk development or packaging.

---

## 2. Is the XEmacs Code Path Reachable in a Live Build?

### 2.1 This Fork's CMake Build

The autotools build path was deleted by [#227](https://github.com/fktpp2022/xemacs-git/issues/227) (commit 75df28745, 2026-12-16). CMake is the only supported build.

- **Option `XEMACS_WITH_TOOLTALK`** (cmake/XEmacsOptions.cmake:45) is declared `OFF` but **consumed nowhere** (grep across all CMake files: only the option declaration).
- **`src/CMakeLists.txt:296`** tests `if(TOOLTALK)` — but `TOOLTALK` is **never set** by any CMake code (only `XEMACS_WITH_TOOLTALK` exists; no mapping).
- **`src/config.h.in.cmake:336-337`** contains `/* #undef TOOLTALK */` and `/* #undef HAVE_TOOLTALK */` as **literal comments** (not `#cmakedefine`). `configure_file(@ONLY)` passes them through verbatim. Thus `TOOLTALK` macro can **never** be defined in the generated config.h.
- Even if a user forced `-DTOOLTALK=ON` on the cmake command line, `tooltalk.c` would compile but fail at `#include TT_C_H_FILE` (TT_C_H_FILE is never defined — no `find_path`/`find_library` for `tt_c.h` or `libtt` anywhere in the CMake tree).
- **`HAVE_EXTERNAL_WIDGET`** similarly hardcoded `/* #undef */` in config.h.in.cmake:253; option `XEMACS_WITH_EXTERNAL_WIDGET` (XEmacsOptions.cmake:71) unused.

### 2.2 Source File Status

| File | In CMake Source List? | Compiled? |
|------|----------------------|-----------|
| `src/tooltalk.c` | Only if `TOOLTALK` (never) | **No** |
| `src/ExternalClient.c` | **No** (not in any CMake list) | **No** |
| `src/ExternalShell.c`, `extw-*.c` | **No** | **No** |

### 2.3 Consumer Code

- **`src/emacs.c`**: 4 `#ifdef TOOLTALK` blocks (450: include TT_C_H_FILE; 1590: `syms_of_tooltalk()`; 2057: `vars_of_tooltalk()`; 3297: `tt_session_quit()`). All preprocessed out.
- **`src/inline.c`**: 1 `#ifdef TOOLTALK` block (107: include "tooltalk.h"). Preprocessed out.
- **`src/ExternalClient.c`**: 4 `#ifdef TOOLTALK` blocks; file-level `#ifndef EXTERNAL_WIDGET #error` (never compiled, EXTERNAL_WIDGET never defined).
- **`src/symsinit.h`**: Declarations `syms_of_tooltalk`/`vars_of_tooltalk` (unconditional). No callers (calls guarded by `#ifdef TOOLTALK` in emacs.c).
- **`src/lrecord.h`**: Enum entries `lrecord_type_tooltalk_message/pattern` (309-310). Table slots never populated (tooltalk.c never compiled). alloc.c loops check `if (imp)` NULL — safe.
- **`src/process.c`/`procimpl.h`/`process-unix.c`**: `tooltalk_connection_p` process method. **UNCONDITIONAL** (not `#ifdef TOOLTALK`). Used by `connected_via_filedesc_p` (process.c:331) and `event-stream.c:3187` for generic fd-connected processes (also used by gpmevent.c:595 for GPM mouse events). **Must NOT be deleted** — it's live, generic infrastructure.
- **`src/text.h`**: `#define Qtooltalk_encoding Qnative` (unconditional, harmless unused macro).
- **`lisp/subr.el:1705`**: `tooltalk-error` in `error` docstring (documentation text only; error symbol never defined in live builds).
- **`lisp/check-features.el:37-45`**: `(when (featurep 'tooltalk) ...)` — feature never provided (Fprovide in tooltalk.c never runs).
- **`lisp/dumped-lisp.el:278-281`**: Commented-out tooltalk package loads.
- **`lisp/about.el:1677`**: John Rose credit line (documentation).
- **`man/xemacs-faq.texi:2071,2657,8274-8277`**; **`man/external-widget.texi:72`**: Documentation mentions.
- **`man/lispref/tooltalk.texi`** (a whole section of the Lisp reference manual, ~150 lines documenting `tooltalk-open-connection` etc.), included by **`man/lispref/lispref.texi:1263`** (`@include tooltalk.texi`); also referenced from **`man/lispref/errors.texi:138`** (`@xref{ToolTalk Support}`) and **`man/lispref/hooks.texi:232-234`** (three `tooltalk-*-handler-hook` items). `lispref` is a `SUBDIR_MANUAL` built by the `info_pages` CMake target (cmake/XEmacsInfo.cmake:24,74), so deleting `tooltalk.texi` without updating these four texi files breaks the `info_pages` build.

### 2.4 Test/Build Residue (not consumers, but files that name tooltalk)

- **`tests/tooltalk/*`**, **`etc/tests/external-widget/*`**: Hand-written Sun-era Makefiles (`cc -Xc`, `/usr/openwin`, `-ltt`). Not wired into CTest (grep tests/CMakeLists.txt: no tooltalk/external-widget references). `tests/tooltalk/*` was deleted together with the source by [#246](https://github.com/fktpp2022/xemacs-git/issues/246); `etc/tests/external-widget/*` is preserved as a historical record per [#227](https://github.com/fktpp2022/xemacs-git/issues/227) — its `test-ew-motif.c` lost the `#ifdef TOOLTALK` blocks with the source, and the Makefile's `-DTOOLTALK`/`-ltt` went with them.
- **`nt/xemacs.dsp:1204,1208`**, **`nt/xemacs.mak:1487`**: MSW nmake references (unmaintained `nt/` directory).
- **`cmake/Installation.txt.in:343,355`**: Autoconf-style `@if(HAVE_CDE)@`/`@if(HAVE_EXTERNAL_WIDGET)@` conditionals that `configure_file(@ONLY)` cannot evaluate; both the yes and no branches land verbatim in the generated `Installation.txt` (verified in `build/Installation.txt:343,355-358`). Neither variable is ever set.
- **`man/lispref/tooltalk.texi`** consumers (above): deleting the texi requires updating `lispref.texi:1263`, `errors.texi:138`, `hooks.texi:232-234` — otherwise the `info_pages` target breaks.
- **Lisp package mirror**: [fktpp2022/xemacs-pkg-tooltalk](https://github.com/fktpp2022/xemacs-pkg-tooltalk) (the `tooltalk` lisp package, `tooltalk-init.el`/`tooltalk-macros.el`/`tooltalk-util.el`, pushed 2026-04-08). Dormant: `check-features.el` only loads it when `(featurep 'tooltalk)`, which never holds in a live build.

### 2.5 Build Verdict

The XEmacs CMake build **cannot enable ToolTalk**:
- Option `XEMACS_WITH_TOOLTALK` declared but unwired.
- Config.h template hardcodes `/* #undef TOOLTALK */` (comment, not `#cmakedefine`).
- No `tt_c.h`/`libtt` detection.
- `tooltalk.c` only compiled under `if(TOOLTALK)` (never true).
- Even forced `-DTOOLTALK=ON` fails at `#include TT_C_H_FILE` (undefined).

**Deletion of `src/tooltalk.c` and guarded consumer blocks will not break any live build.**

---

## 3. Conclusion

1. **ToolTalk is dead in 2026** as a mainstream technology: not shipped by any major distro, no independent maintained implementation, only bundled inside the niche CDE desktop (which NsCDE explicitly calls "obsolete").
2. **The XEmacs ToolTalk code path is unreachable** in the CMake build: option unwired, config.h hardened against definition, no library detection.
3. **Deletion is safe**: `tooltalk.c` and `#ifdef TOOLTALK` blocks in `emacs.c`/`inline.c`/`ExternalClient.c` are dead code. The `tooltalk_connection_p` process method in `process.c`/`process-unix.c` must **remain** (it's generic fd-process infrastructure used by GPM events).

