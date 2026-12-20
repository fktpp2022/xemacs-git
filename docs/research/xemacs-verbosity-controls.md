# XEmacs verbosity and logging controls

Research memo for wayfinder ticket [#250](https://github.com/fktpp2022/xemacs-git/issues/250)
(input to follow-up ticket
[#251](https://github.com/fktpp2022/xemacs-git/issues/251), "Choose the debug-log
opt-in mechanism"). Branch: `research/xemacs-verbosity-controls`, base commit
`7708d57c6` (HEAD of `xemacs-cmake` when written). All line references are to
that base; the authoring tree's unrelated uncommitted changes were not used.
This memo records findings only; it does not choose the mechanism.

## Bottom line

1. **Today's `ASYNC_DEBUG` and `EVENT_DEBUG` are compile-time-only.**
   `ASYNC_DEBUG` (`src/async-scheduler.c:21-25`) and `EVENT_DEBUG`
   (`src/event-stream.c:299-304`) both expand directly to `stderr_out(...)`
   under `#ifdef DEBUG_XEMACS`, and to `((void)0)` otherwise. There is no
   runtime condition. `event-Xt.c` has one similar direct
   `#ifdef DEBUG_XEMACS` `stderr_out` (`src/event-Xt.c:3099-3102`). In the
   default CMake build, `XEMACS_WITH_DEBUG` is `ON`
   (`cmake/XEmacsOptions.cmake:60`), which sets `DEBUG_XEMACS`
   (`cmake/XEmacsConfigure.cmake:434-436`), so these logs are always on in a
   default build.

2. **The project's established pattern for subsystem debug logs is
   compile-time gate plus a separate runtime variable defaulting to 0.**
   `debug-x-events`, `debug-emacs-events`, `debug-x-faces`, `debug-x-fonts`,
   `debug-gtk-fonts`, `debug-allocation`, `debug-soe`,
   `debug-coding-detection`, `debug-searches`, `debug-regexps`,
   `debug-issue-ebola-notices`, and `debug-mswindows-events` are declared
   and registered under `#ifdef DEBUG_XEMACS`, with a `DEFVAR_*` the user can
   set at runtime; most write directly to stderr (or `debug_out`), while
   `debug-searches` sets a Lisp slot and `debug-regexps` prints via stdio
   `printf` (see the table in 4.1). Two other examples, `debug-xft` and
   `debug-process-io`, are runtime variables without a `DEBUG_XEMACS` gate. There is no generic debug facility or shared
   verbosity variable; `src/font-mgr.c:1433` explicitly notes that one is a
   future wish.

3. **`--extra-verbosity` and `extra_verbosity` do not exist.** The only
   occurrence is a stale comment at `configure.ac:1263` (also present in
   pre-autoconf-2.59 history). There is no `AC_ARG_WITH`/`XE_MERGED_ARG`, no
   `AC_DEFINE`, no C variable, no CMake option, and no manual entry. The
   build-time debug knob is configure's `--with-debug`
   (`configure.ac:1014-1025`, defining `DEBUG_XEMACS` at
   `configure.ac:1277-1281`) or CMake's `XEMACS_WITH_DEBUG`. The configure
   shell variable `verbose` (`configure.ac:1219-1221`, set by autoconf's
   `--verbose`) only controls configure's own progress output.

4. **The closest existing runtime precedents are the per-subsystem
   `debug-*` Lisp/C variables and the `debug-paths` trio (Lisp variable,
   `--debug-paths` CLI flag, `EMACSDEBUGPATHS` environment variable).**
   `debug-x-events` already has integer levels 1/2 (`src/event-Xt.c:4082-4090`);
   `debug-xft` uses a level threshold `debug_xft > level` with four levels
   (`src/font-mgr.h:124-142`); `debug-emacs-events` is an existing
   event-stream diagnostic (`src/event-stream.c:5432-5467`), though it prints
   every event in a different format and does not cover the async scheduler.
   `XEMACSDEBUG` (`lisp/startup.el:541-544`) is a general Lisp-expression
   injection hook evaluated at the top of `normal-top-level`; it can set any
   debug variable but runs after C initialization and cannot affect logs
   emitted earlier. No C-side diagnostic/verbosity environment variable
   exists.

5. **The warning and message facilities are not suitable as the runtime
   opt-in for these logs.** `warn_when_safe`/`warn_when_safe_lispobj` queue
   warnings for Lisp dispatch (`src/eval.c:3944-3973, 7571-7608`), which
   writes a `*Warnings*` Lisp buffer and an echo-area message, allocates, and
   the Lisp side defers pre-init warnings (`lisp/simple.el:4763-4776,
   4865-4903`). It is not stderr-only and cannot safely run from GC or tight
   event-loop code.
   `message` (`lisp/simple.el:4621`) is Lisp-level echo-area output; its log
   buffer is ` *Message-Log*` (leading space), not `*Messages*`, and is
   disabled in batch mode (`lisp/simple.el:4379-4389`). Both conflict with the
   agreed direction ("enabled logs stay on stderr; no Lisp-visible log
   buffer"). `stderr_out` remains the right sink; the missing piece is a
   cheap C-level gate checked before it.

6. **Timing and context constraints for #251.** `egetenv` is usable only
   after `init_xemacs_process` (`src/emacs.c:2288`, called before
   `init_event_stream` at `src/emacs.c:2316` and `init_async_scheduler` at
   `src/emacs.c:2317`), but `vars_of_async_scheduler` /
   `vars_of_event_stream` run earlier in the `!initialized` block
   (`src/emacs.c:1829-2068`). `egetenv` returns a pointer into Lisp string
   data that is invalid after GC (`src/process.c:2524-2554`). A Lisp variable
   set in `.emacs` or via `XEMACSDEBUG` is unavailable to any log emitted
   before `normal-top-level` evaluates that code. If a new runtime gate is
   read from the environment in C, read it after `init_xemacs_process` (or
   copy/parse it immediately); if it is exposed to Lisp, the C-level variable
   must still work without Lisp. The `[gc]` log site
   (`src/async-scheduler.c:859-863`) shows why the gate must be a plain C
   global, not a Lisp call.

## 1. Current async/event debug logging

| Item | Definition | Runtime gate | Output |
|---|---|---|---|
| `ASYNC_DEBUG` | `src/async-scheduler.c:21-25` | none; compile-time `#ifdef DEBUG_XEMACS` only | `stderr_out` |
| `EVENT_DEBUG` | `src/event-stream.c:299-304` | none; compile-time `#ifdef DEBUG_XEMACS` only | `stderr_out` |
| `[Xt-timeout]` log | `src/event-Xt.c:3099-3102` | none; direct `#ifdef DEBUG_XEMACS` | `stderr_out` |

Call sites at this base:

- `ASYNC_DEBUG`: 12 sites in `src/async-scheduler.c` — `[coro-spawn]`
  (`:386`), `[coro-yield]` (`:496`), `[async-tick]` unforbid/forbid/blocked/
  phase 2/skip/runnable/returned (`:603, 611, 624, 653, 659, 663, 702`),
  `[async-wakeup]` (`:794`), `[async-timer-cb]` (`:812`), and the GC
  callback `[gc]` log (`:861`).
- `EVENT_DEBUG`: 7 sites in `src/event-stream.c` — `[event-wakeup]`
  generate/resignal/checking/error/found (`:1136, 1172, 1177, 1185, 1195`),
  `[next-event]` (`:2179`), `[execute-event]` (`:3244`).

The prior plan `docs/superpowers/plans/2026-05-09-conditional-debug-logs.md:5-7`
introduced these macros specifically to compile logs out of release builds;
it did not add a runtime opt-in (and says "replace 11 stderr_out calls" at
`:17`, while this base has 12 `ASYNC_DEBUG` call sites).

## 2. Compile-time / configuration controls

### CMake (current build system)

- `XEMACS_WITH_DEBUG` — `cmake/XEmacsOptions.cmake:60`, default **ON**
  ("Enable debug build"). Setting it ON emits `DEBUG_XEMACS` in config.h via
  `cmake/XEmacsConfigure.cmake:434-436`. It is also used to add `tests.c` to
  the build (`src/CMakeLists.txt:280-282`).
- `XEMACS_WITH_ERROR_CHECKING` (`cmake/XEmacsOptions.cmake:61`, default ON) ->
  `ERROR_CHECK_*` (`cmake/XEmacsConfigure.cmake:446-456`);
  `XEMACS_WITH_ASSERTIONS` (default ON, `:62` -> `USE_ASSERTIONS`, `:438-440`);
  `XEMACS_WITH_MEMORY_USAGE_STATS` (default ON, `:63` -> `MEMORY_USAGE_STATS`,
  `:442-444`).
- With `XEMACS_WITH_DEBUG=OFF`, `DEBUG_XEMACS` is undefined; the
  `ASYNC_DEBUG`/`EVENT_DEBUG` call sites compile to `((void)0)`, and the
  `DEFVAR`s guarded by `#ifdef DEBUG_XEMACS` disappear from Lisp. The
  planned release-build check is
  `docs/superpowers/plans/2026-05-09-conditional-debug-logs.md:315-335`.
- There is no CMake option named `extra-verbosity` or equivalent.

### Autoconf (still present in tree)

- `--with-debug` — `configure.ac:1014-1025`. In the debug block
  (`configure.ac:1259-1283`), `with_debug` defaults to the beta flag
  (`:1277`); when enabled it forces `with_assertions=yes`,
  `with_memory_usage_stats=yes`, and defines `DEBUG_XEMACS` (`:1278-1280`).
  Unlike CMake, the configure path couples those three knobs.
- `--with-error-checking[=CLASS|all|none]` (`configure.ac:1032-1053`),
  `--with-assertions` (`:1054-1056`), `--with-memory-usage-stats`
  (`:1057-1059`), plus `--with-valgrind` (`:1081`).
- `--extra-verbosity`: only the stale comment at `configure.ac:1263`; no
  option is defined. The `verbose` variable (`configure.ac:1219-1221`, set
  from `--verbose` in generated `configure`) controls configure's build
  progress messages, not XEmacs runtime output.
- `src/config.h.in:617-619` documents `DEBUG_XEMACS` as "extra debugging code
  compiled in".

### Lisp-visible compile-time probe

- `(featurep 'debug-xemacs)` is provided only under `#ifdef DEBUG_XEMACS`
  (`src/emacs.c:4364-4366`). It is used to make loadup and startup errors
  abort into a debugger (`lisp/loadup.el:36-45`,
  `lisp/startup.el:531-533`) and to skip tests in non-debug builds
  (`tests/automated/search-tests.el:241-244` tests
  `(boundp 'debug-searches)`). A new runtime variable guarded by
  `DEBUG_XEMACS` would follow this same "not bound in release builds"
  convention; if it is defined outside the guard it should have no effect
  when the call sites are compiled out.

## 3. Runtime output helpers

### 3.1 `stderr_out` and the streams around it

- `stderr_out(const CIbyte *fmt, ...)`: declared `src/lisp.h:4676-4678`,
  defined `src/doprnt.c:3440-3482`. It formats to stderr (or the equivalent
  console under MS Windows), translates the format through `GETTEXT` when
  initialized, performs external-format conversion, and flushes when done
  (`src/doprnt.c:3440-3442`; flush at `src/print.c:190-241, 289-297`).
  Early, before `Qexternal_debugging_output` exists, it calls
  `write_string_to_external_output_va(..., EXT_PRINT_STDERR)`
  (`src/doprnt.c:3465-3474`); otherwise `Qexternal_debugging_output` is
  routed to `stderr` (`src/print.c:500-507`). The comment explicitly says it
  is safe when not initialized or when dying (`src/doprnt.c:3453-3454`).
  It has no runtime or compile-time gating of its own; it is used widely in
  `src/*.c` (277 matching lines, including the definition, at this base).
- `stderr_out_lisp` (`src/doprnt.c:3505-3518`) and `stdout_out`
  (`src/doprnt.c:3490`) are siblings.
- `external-debugging-output` is the Lisp stream name for the same stderr
  sink (`src/print.c:2558-2570`), and `alternate-debugging-output` writes to
  an internal C char array (`src/print.c:2478-2520`). Used by
  `debug-paths` and early error handling (e.g. `lisp/startup.el:1496-1547`,
  `lisp/startup.el:496-507`).
- `debug_out` / `debug_out_lisp` / `debug_print` (`src/print.c:2854-2914`)
  write simultaneously to stderr, the alternate C buffer, and MS Windows
  debug output (`EXT_PRINT_ALL`, `src/lisp.h:5839-5857`). They inhibit
  non-essential conversion so they work during initialization/death
  (`src/print.c:2863-2865`). `debug_print`/`debug_out_lisp` forbid GC and
  avoid consing (`src/print.c:2661-2664, 2692-2723, 2897-2914`). About 40
  matching lines in `src/*.c` (including the definitions).
- Neither helper has a runtime switch; callers supply one, as the older
  `debug-*` variables do.

### 3.2 `message` and `*Messages*` routing

There is **no `*Messages*` buffer** in XEmacs core; the only hit is a GNU
terminology comment in `lisp/use-package-core.el:288`. The XEmacs message
log is ` *Message-Log*` (leading space).

- `message` is a Lisp function in `lisp/simple.el:4621-4631`; it delegates to
  `display-message` (`:4593-4609`), which goes through `append-message`
  (`:4498`) and `raw-append-message` (`:4535-4591`). For stream frames
  (TTY/batch), `send-string-to-terminal` writes to stderr unless `stdout-p`
  is non-nil (`:4588-4590`; docstring `:4597-4598`); other frames use the
  echo area via `redisplay-echo-area-function`. The manual confirms batch
  mode sends echo-area output to stderr (`man/xemacs/cmdargs.texi:124-130`).
- Message logging is `remove-message-hook` -> `log-message`
  (`lisp/simple.el:4242, 4379-4407`), which writes to ` *Message-Log*`
  (`:4389`), filtered by `log-message-filter-function` and
  `log-message-max-size` (`:4249-4253, 4357-4407`). It is explicitly
  skipped when `noninteractive` (`:4384`), so batch runs do not populate it.
  `view-lossage`/`print-recent-messages` reads it (`lisp/help.el:878-945`).
- Labels and filtering (`lisp/simple.el:4269-4308, 4593-4607`) are
  subsystem/UI-oriented; the message stack is an echo-area mechanism.
- **Fit for `ASYNC_DEBUG`/`EVENT_DEBUG`:** poor. It is Lisp-level (not
  callable from the GC callback or scheduler hot path), allocates, is routed
  to the echo area/GUI (not guaranteed stderr), logs into a Lisp buffer
  (contrary to the agreed direction), and is not logged in batch mode.
  `lmessage`/`display-message` do not change that.

### 3.3 Warnings (`warn_when_safe`, `display-warning`)

- C entry points: `warn_when_safe_lispobj` and `warn_when_safe`
  (`src/eval.c:7571-7608`). They only enqueue a warning onto
  `Vpending_warnings` (three-element list: class, level, message); actual
  Lisp work is deferred to `display-warning` in the evaluator
  (`src/eval.c:3944-3973`). Before enqueueing, `warning_will_be_discarded`
  drops `debug`-level warnings unless `log-warning-minimum-level` is exactly
  `debug` (`src/eval.c:7562-7568`).
- `warn_when_safe` formats with `emacs_vsprintf_string` (`src/eval.c:7603-7605`)
  and `warn_when_safe_lispobj` conses (`:7577-7584`), so the "safe" name
  means safe to queue from C contexts, not that it is allocation-free or
  immediately visible.
- Lisp side: `display-warning` (`lisp/simple.el:4776-4903`), `warn`/`lwarn`
  (`:4905-4925`), `display-warning-buffer` (`:4930`). Levels are
  `emergency, critical, error, warning, alert, notice, info, debug`
  (`:4654-4718, 4776`). Variables:
  `log-warning-minimum-level` (C `Vlog_warning_minimum_level`, default
  `Qinfo`, `src/eval.c:7938-7941`; Lisp defcustom `lisp/simple.el:4654`),
  `display-warning-minimum-level` (default `warning`,
  `lisp/simple.el:4675`), `log-warning-suppressed-classes` (`:4698`),
  `display-warning-suppressed-classes` (`:4710`). Warnings before the init
  file is loaded are deferred (`lisp/simple.el:4763-4776, 4865-4866`).
- Output: `*Warnings*` buffer (`lisp/simple.el:4880`), then `message` for the
  echo-area line (`:4903`); forced buffer display is driven from redisplay
  through `display-warning-tick` and `inhibit-warning-display`
  (`src/redisplay.c:7305-7314, 10238-10251`). The manual documents the
  threshold variables at `man/lispref/display.texi:473-502`.
- `debug` level is used by C for debugging notices (e.g.
  `ERROR_ME_DEBUG_WARN` at `src/eval.c:2877, 2895`, and
  `ISSUE_WARNINGS_AT_DEBUG_LEVEL` at `src/eval.c:511-518`), and by glyph
  loading (`lisp/glyphs.el:840-850`).
- **Fit for `ASYNC_DEBUG`/`EVENT_DEBUG`:** poor for the same reasons as
  `message`, plus: output is not stderr-only (GUI echo area / `*Warnings*`
  buffer), dispatch waits for the next evaluator safe point, and enqueueing
  allocates. `log-warning-minimum-level` is the closest thing to a generic
  runtime debug threshold, but it is a warning-buffer control, not a
  diagnostic-log switch. It is useful precedent for terminology/granularity,
  not for routing.

### 3.4 Related error/debugger controls (not verbosity)

`debug-on-error`, `debug-on-signal`, `debug-on-quit`, `debug-on-next-call`,
`debug-ignored-errors`, `stack-trace-on-error`, `stack-trace-on-signal`, and
`debugger` (`src/eval.c:7772-7886`) are runtime Lisp controls that enter the
Lisp debugger or print a backtrace on errors; they do not control subsystem
log verbosity. `debug-ignored-errors` filters conditions, and
`debug-on-error` can be a list of condition symbols. In initialization,
`startup.el` binds `debugger` to `early-error-handler`
(`lisp/startup.el:722-723`), which calls `force-debugging-signal` when the
`debug-xemacs` feature is present (`:531-533`); the C `really-early-error-handler`
does the analogous check when `Vdebug_on_error` is non-nil
(`src/cmdloop.c:139-162`). The `debug-on-error` docstring mentions batch-mode
C-debugger breakage and `XEMACSDEBUG` (`src/eval.c:7816-7832`), and says
`#define XEMACS_DEBUG`, though the actual configure define is `DEBUG_XEMACS`
(`configure.ac:1280`). `Debug on Error/Quit/Signal` menu items and Custom
entries exist (`lisp/menubar-items.el:942-956`, `lisp/cus-start.el:48, 90-100`).
Also adjacent: `-debug-init` (`src/emacs.c:2464`, handled at
`lisp/startup.el:692`) enters the debugger on init-file errors.
These are debugging entry points, not logging opt-ins.

## 4. Runtime variables, environment variables, and CLI flags

### 4.1 Existing `debug-*` Lisp/C variables

"Gated" means the declaration, `DEFVAR`, and uses are inside
`#ifdef DEBUG_XEMACS`; the variable is then unbound when built with
`XEMACS_WITH_DEBUG=OFF` (see the `debug-searches` skip in
`tests/automated/search-tests.el:241-244`). Enable flags default to 0/nil;
the backtrace-length companions default to 2 and 32
(`src/alloc.c:5824`, `src/data.c:3908`).

| Variable | Definition / gating | Type, levels | Output destination | Notes |
|---|---|---|---|---|
| `debug-emacs-events` | `src/event-stream.c:5432-5467`; declaration `:278-279`; macro `DEBUG_PRINT_EMACS_EVENT` `:283-296`; gated | int, nonzero (no formal levels) | `Qexternal_debugging_output` (stderr) via `:284-289`; call sites `:2064, 2079, 2087, 2136, 2160, 2382, 2400, 2415, 3378` | Existing event-stream diagnostic; very noisy per-event output, different format from `EVENT_DEBUG`; does not cover async scheduler. |
| `debug-x-events` | `src/event-Xt.c:4082-4090`; declaration `:103-105`; gated | int, 1 = non-verbose, 2 = verbose | `stderr_out` (`:1983-2022`) and `describe_event` to `Qexternal_debugging_output` (`:3781-3783`) | Closest existing level-bearing event debug variable; X11-only. |
| `debug-mswindows-events` | `src/event-msw.c:5013-5023`; declaration `:167-174`; gated | int, 1/2/3 | console window (`debug_output_mswin_message`, uses `:2536` etc.) | Windows-only; 3 levels. |
| `debug-x-faces` | `src/faces.c:2198-2203`; decl `:75-77`; macros `DEBUG_FACES` `:81-99`; gated | int, bool | `stderr_out` (`src/faces.c:82-92`) | Faces subsystem. |
| `debug-x-fonts` | `src/fontcolor-x.c:1000-1005`; decl `:48-50`; gated | int, bool | `debug_out` via `DEBUG_FONTS*` (`src/fontcolor-xlike-inc.c:35-96`) | X11 fonts; uses `debug_out` (stderr + alternate + MS debug). |
| `debug-gtk-fonts` | `src/fontcolor-gtk.c:725-730`; decl `:48-50`; gated | int, bool | `debug_out` (`:287, 499, 524, 549, 596`) | GTK fonts. |
| `debug-xft` | `src/font-mgr.c:1434-1440`; decl `:83`; **not** `DEBUG_XEMACS`-gated (Xft/`HAVE_XFT` builds) | int threshold `debug_xft > level`; comment describes 1/2/3 (`src/font-mgr.h:124-142`) | `stderr_out` | Runtime-only integer level precedent; registration only when `HAVE_XFT` (`src/emacs.c:2025-2027`). Comment at `src/font-mgr.c:1433` calls for a generic debug facility. |
| `debug-allocation`, `debug-allocation-backtrace-length` | `src/alloc.c:5813-5825`; decl `:87-89`; macros `:527-556`; gated | int (allocation logs at >0 for normal, >1 for noseeum, `:530, 543`) | `stderr_out` + `debug_short_backtrace` | Allocation debugging; demonstrates level-by-threshold pattern. |
| `debug-soe` | `src/extents.c:7359-7366`; decl `:405`; uses gated `:1050-1236` | bool | `stderr_out` + `debug_print` (`:1052-1075`) | Stack-of-extents debug. |
| `debug-coding-detection` | `src/file-coding.c:6506-6512`; decl/helper `:96-114`; gated; uses `src/fileio.c:2914, 3389` | bool | `Qexternal_debugging_output` without conversion (`src/file-coding.c:100-109`) | Coding detection tracing. |
| `debug-process-io` | `src/process.c:2792-2795`; decl `:164`; **not** gated | int, bool | `stderr_out` (`:1204-1208, 1303-1311`) | Always compiled; useful precedent if the release build should still expose a toggle (it has no effect except at log sites that exist). |
| `debug-searches` | `src/search.c:4410-4414`; decl `:47-50`; gated | int, bool | Sets `search-algorithm-used` Lisp symbol (`:1752-1758, 1808-1814`) | Test-support debug variable; not a log stream. |
| `debug-regexps` | `src/search.c:4416-4434`; decl `:54-55`; gated | Lisp list (`compilation`, `failure-point`, `matching`) | regex engine `printf` to stdio (`src/regex.c:751-771` and following print helpers) | Not stderr-based. |
| `debug-issue-ebola-notices`, `debug-ebola-backtrace-length` | `src/data.c:3890-3910`; decl/function `:77-101`; gated | bool + int | `Qexternal_debugging_output` + `debug_short_backtrace` (`:86-99`) | Char/int comparison warning; prints on stderr. |
| `debug-paths` | `src/emacs.c:3982-3985`; CLI `:1129-1131, 2436`; env `lisp/startup.el:1557-1559`; output `lisp/startup.el:1496-1547, 1574` | bool | Lisp `princ` to `external-debugging-output` | The only env+CLI+Lisp diagnostic toggle precedent; not `DEBUG_XEMACS`-gated. See 4.2. |

No core C code has a single `verbose`/`verbosity` variable; the Lisp
`*-verbose` names are feature/package UI options (`byte-compile-verbose`
`lisp/bytecomp.el:280`, `font-lock-verbose` `lisp/font-lock.el:166`,
`pui-list-verbose` `lisp/package-ui.el:54`, `ldap-verbose` `lisp/ldap.el:153`,
`eval-interactive-verbose` `lisp/lisp-mode.el:423`). `src/font-mgr.c:1433`
comments that each subsystem hand-rolling this is due for a generic debug
facility.

### 4.2 `debug-paths`: the env + CLI + Lisp precedent

`debug-paths` is a boolean C variable (`src/emacs.c:614`) registered as a Lisp
`DEFVAR_BOOL` (`src/emacs.c:3982-3985`). It can be enabled three ways:

1. `--debug-paths` / `-debug-paths` on the command line, matched in the early
   C argument pass (`src/emacs.c:1129-1131`; standard-args table
   `src/emacs.c:2436`); the manual documents it at
   `man/xemacs/cmdargs.texi:151-153` and `man/xemacs/startup.texi:134-137`.
2. `EMACSDEBUGPATHS` in the environment: `startup-setup-paths` does
   `(setq debug-paths (or debug-paths (and (getenv "EMACSDEBUGPATHS") t)))`
   (`lisp/startup.el:1557-1559`), so presence enables it.
3. `(setq debug-paths t)` from Lisp or `XEMACSDEBUG`.

When enabled, the startup path code prints variables via Lisp
`princ ... 'external-debugging-output` (`lisp/startup.el:1496-1547`), i.e.
stderr. This is the closest precedent for a runtime diagnostic toggle that is
usable from the environment, command line, and Lisp; note that its env read is
in Lisp startup, not C, so it would be too late for logs emitted before
`normal-top-level`.

### 4.3 `XEMACSDEBUG`

`normal-top-level` reads `(getenv "XEMACSDEBUG")` and evaluates its content
as Lisp via `(eval (read ...))` at the very top of startup
(`lisp/startup.el:536-544`; comment `:781`). This is the established escape
hatch for setting any Lisp debug variable from the environment, e.g.
`export XEMACSDEBUG='(setq debug-on-error t)'` (docstring
`src/eval.c:7828-7832`; FAQ `man/xemacs-faq.texi:4367-4392`; internals
`man/internals/internals.texi:15670-15685`). Tests use it to inject startup
variables (`tests/automated/elpa-tests.el:1166-1180`).

Properties relevant to #251:

- Runtime and unrestricted: it can set a new Lisp debug variable if one is
  `DEFVAR`ed, but only after C initialization and before `.emacs`; any log
  emitted during earlier C/startup work is already out.
- It evaluates arbitrary Lisp, so it is not a minimal/safe opt-in by itself,
  and it is unavailable to C code that must decide before Lisp runs.

### 4.4 Environment mechanics and timing

- `egetenv(const CIbyte *)` is declared in `src/process.h:60` and defined at
  `src/process.c:2524-2554`. It reads `Vprocess_environment` via
  `getenv_internal` (`src/process.c:2407-2436`), which asserts `env_initted`
  under error checking (`:2414-2416`). It returns a pointer into Lisp string
  data that becomes invalid after GC (`src/process.c:2540-2542`); copy or
  parse the value immediately if it is needed long-term.
- `init_xemacs_process` (`src/process.c:2566-2592`) copies `environ` into
  `Vprocess_environment` and sets `env_initted = 1`. It is called from
  `main_1` at `src/emacs.c:2288`, before `init_event_stream`
  (`src/emacs.c:2316`) and `init_async_scheduler` (`src/emacs.c:2317`), but
  after the `vars_of_*` initialization block (`src/emacs.c:1829-2068`, which
  contains `vars_of_event_stream` at `:1871` and `vars_of_async_scheduler` at
  `:1872`). Do not call `egetenv` in `vars_of_*`; `Vprocess_environment` is
  not yet initialized there. Very early C code uses raw `getenv()` instead
  (e.g. `src/dumper.c:3034, 3106`), with the caveat in `src/process.c:2527-2538`
  that direct `getenv` is not Mule-encoded and does not see Lisp `setenv`
  changes.
- Lisp `setenv` modifies `process-environment` (`lisp/process.el:679-735`;
  C variable `Vprocess_environment` at `src/process.c:2836-2843`), so
  `egetenv` observes Lisp environment changes after init. Reading the env
  once into a C flag at startup is simpler and avoids GC/pointer concerns.
- Existing C-side `egetenv` calls are for `TERM`, `DISPLAY`, `HOME`, `SHELL`,
  `PWD`, `PATH`-adjacent paths, etc. (e.g. `src/console-tty.c:97`,
  `src/emacs.c:1293`, `src/termcap.c:332-342`, `src/editfns.c:519-544`); none
  is a diagnostic/verbosity switch.

### 4.5 CLI flags

Beyond `--debug-paths`, the related early flags are `-debug-init` /
`--debug-init` (`src/emacs.c:2464`, `lisp/startup.el:692`) and `-debug-paths`
above. There is no `--verbose`, `--debug-log`, or `--extra-verbosity` runtime
flag. `--batch` sets `noninteractive` (`src/emacs.c:1108-1111`) and causes
echo-area `message` output to go to stderr (`man/xemacs/cmdargs.texi:124-130`).

## 5. Suitability as the runtime opt-in for `ASYNC_DEBUG`/`EVENT_DEBUG`

| Candidate | Runtime/compile-time | Output / routing | Suitability |
|---|---|---|---|
| `stderr_out` as-is | neither (wrapper only) | stderr, flushed, works early/dying (`src/doprnt.c:3440-3482`) | Right **sink**; must be wrapped by a runtime check. |
| `debug_out` | neither | stderr + alternate C buffer + MS debug output (`src/print.c:2854-2880`) | Good if extra outputs are wanted; if the agreed contract is "stderr only", `stderr_out` is cleaner. |
| New C bool/int variable under `#ifdef DEBUG_XEMACS`, checked in `ASYNC_DEBUG`/`EVENT_DEBUG` | compile-time gate + runtime variable | `stderr_out` | **Direct match** for existing pre-`DEBUG_XEMACS` subsystem vars (`debug-x-events`, `debug-emacs-events`, `debug-allocation`); zero-cost when `XEMACS_WITH_DEBUG=OFF`; safe in GC/event-loop contexts. Optionally mirror into a `DEFVAR_INT`/`DEFVAR_BOOL` (under the same guard) for Lisp control. |
| Reuse `debug-emacs-events` | gated + runtime | stderr (existing event printer) | Existing event-stream debug switch, but its format/scope is per-event and unrelated to the new `[event-wakeup]`/`[async-tick]` chatter; does not cover async. Sharing it would make existing users see new, very noisy output. |
| `debug-xft` pattern | runtime int levels (no `DEBUG_XEMACS` gate) | stderr | Good model for integer verbosity/threshold (`debug_xft > level`); not a shared global and should not become available in release builds if zero-cost is required. |
| `debug-paths` pattern | always compiled; env + CLI + Lisp | stderr via Lisp `external-debugging-output` | Good model for "env var + CLI + Lisp variable"; its env read lives in Lisp startup, so a C fast path would be needed if early logs matter. |
| `XEMACSDEBUG` | runtime Lisp eval at `normal-top-level` | user-controlled Lisp | Can set a new Lisp variable without new plumbing, but is late for early logs and is arbitrary code; useful as fallback, not the core gate. |
| `warn_when_safe` / `display-warning` | runtime warning subsystem | `*Warnings*` buffer + echo area/minibuffer, Lisp dispatch | Not suitable: allocates, deferred to evaluator safe point, not stderr-only, adds a Lisp-visible buffer, wrong abstraction for periodic subsystem logs. |
| `message` / `lmessage` / ` *Message-Log*` | runtime Lisp | echo area/TTY stderr; log skipped in batch | Not suitable: Lisp-level, echo-area lifecycle, no batch log, no `*Messages*` buffer. |
| `log-warning-minimum-level` as a generic threshold | runtime Lisp + C default | warning subsystem only | Only controls warnings, not raw stderr logs; its level names (`debug`/`info`/...) are a possible vocabulary reference, not a routing solution. |

### Constraints / implications for #251

- **Keep the compile-time gate.** All existing debug logging is compiled out
  by `DEBUG_XEMACS`; `XEMACS_WITH_DEBUG=OFF` should still remove the strings
  and checks (see plan's grep check at
  `docs/superpowers/plans/2026-05-09-conditional-debug-logs.md:332-335`).
- **Default the runtime gate to off.** The reported symptom is that a default
  `RelWithDebInfo` build prints recurring logs on stderr; no existing
  `debug-*` variable defaults on (all initialize to 0).
- **Use a plain C read in the macro.** `ASYNC_DEBUG` includes a site called
  from GC (`src/async-scheduler.c:859-863`) and both macros run from the event
  loop; avoid Lisp, warning queues, or console/echo-area routines in the
  check. A macro of the form `if (flag) stderr_out(...)` preserves argument
  evaluation only when enabled and matches `DEBUG_FACES`, `DEBUG_FONTS*`,
  `DEBUG_XFT*`, and `INCREMENT_CONS_COUNTER`.
- **Read environment/CLI early enough if offered.** `init_xemacs_process`
  (`src/emacs.c:2288`) runs before `init_event_stream`/`init_async_scheduler`,
  while `vars_of_*` runs before both (`src/emacs.c:1829-2068`). A C startup
  read should be placed after `init_xemacs_process` (and copy the string, not
  retain the `egetenv` pointer); a Lisp-only read (e.g. `EMACSDEBUGPATHS`
  style in `startup-setup-paths`, or `XEMACSDEBUG`) cannot affect logs before
  `normal-top-level`.
- **Decide how the variable behaves when `DEBUG_XEMACS` is off.** Precedents
  differ: most `debug-*` vars are absent unless `DEBUG_XEMACS`
  (`debug-searches` is the test-skip example), while `debug-xft`,
  `debug-process-io`, and `debug-paths` are always defined. If the new gate
  is `DEFVAR`ed under `DEBUG_XEMACS`, Lisp `(boundp ...)` and C env/CLI set
  paths should agree, and release builds should remain silent.
- **Naming/granularity precedents.** Names are `debug-<subsystem>` (e.g.
  `debug-x-events`, `debug-emacs-events`, `debug-xft`) and `async-*` for
  scheduler options (`async-coroutine-stack-size`, `src/async-scheduler.c:1216`);
  env vars are `XEMACSDEBUG` and `EMACSDEBUGPATHS`; CLI is `--debug-paths`.
  Integer levels have precedent (`debug-x-events` 1/2, `debug-mswindows-events`
  1/2/3, `debug-xft` threshold 0..3) as do booleans (`debug-paths`,
  `debug-soe`, `debug-coding-detection`). `ASYNC_DEBUG`'s 12 sites span
  coroutine spawn/yield, scheduler tick, timer, and GC; `EVENT_DEBUG`'s 7
  sites span timeout wakeup, next-event, and execute-event, so a single shared
  flag versus per-subsystem flags is a real choice for #251.
- **Tests.** Existing debug-variable tests condition on `(boundp ...)` for
  `DEBUG_XEMACS` builds (`tests/automated/search-tests.el:241-244`), and the
  prior release-build verification is at
  `docs/superpowers/plans/2026-05-09-conditional-debug-logs.md:315-335`.
- **Cleanup note.** If #251 touches configure documentation, the stale
  `--extra-verbosity` comment at `configure.ac:1263` has no implementation to
  connect to.
