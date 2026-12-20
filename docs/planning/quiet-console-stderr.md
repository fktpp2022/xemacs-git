# Quiet console stderr after XEmacs starts — implementation handoff spec

> **Implemented 2026-12-20** in commits `13af6803d` + `d83d8f719` (review fixes). Two necessary deviations from the change list: `debug_logs` storage is `EMACS_INT` (DEFVAR_INT forwards through `Fixnum *`; plain `int` corrupts memory), and the env seed runs in `reinit_complex_vars_of_print()` after `pdump_load` (`vars_of_print` executes only at dump time in a dumped XEmacs).

Produced by wayfinder map [Quiet console stderr after XEmacs starts](https://github.com/fktpp2022/xemacs-git/issues/248) (2026-12-20). Every decision behind this spec is closed and linked from the map; this document is self-contained — an implementer needs nothing else.

## Goal

A default interactive XEmacs run is **console clean** (see `GLOSSARY.md`, Verification): nothing on stderr during a normal interactive startup. Debug logging stays available behind an explicit opt-in; release builds (`XEMACS_WITH_DEBUG=OFF`) keep the zero-cost compile-time cut.

## Settled semantics

One C-level runtime gate, no new sink:

- **Storage**: plain `int debug_logs`, `0` = off, nonzero = on. A single global switch — no per-channel split. (The `int` storage leaves room for per-channel bits later without breaking anything.)
- **Lisp surface**: `debug-logs`, registered with `DEFVAR_INT` under `#ifdef DEBUG_XEMACS`. Lisp `(setq debug-logs 1)` overrides the env-seeded default.
- **Env surface**: `XEMACS_DEBUG_LOGS`, read **once at startup** in `vars_of_print` with plain `getenv()` — *not* `egetenv`, which needs `init_xemacs_process` (`src/emacs.c:2288`) and that runs after the `vars_of_*` block. Precedent for raw `getenv` before Lisp init: `src/dumper.c:3034`, `:3106`. Value convention: **presence enables; `0`, `off`, `false` (case-insensitive) disable** — a wrapper script exporting `XEMACS_DEBUG_LOGS=0` must not enable logging. Later `setenv` does not affect the read.
- **Sink**: stderr, as today.
- **GC constraint**: the gate check must not allocate Lisp objects or call Lisp — one gated site runs from the GC callback (`src/async-scheduler.c:898`, `gc_in_progress == 1`). A plain `if (debug_logs)` around `stderr_out` satisfies this.
- **Compile-time cut**: under `XEMACS_WITH_DEBUG=OFF` (`DEBUG_XEMACS` undefined) the debug macros expand to `((void)0)`, the log strings are absent from the binary, `debug-logs` is unbound, and `XEMACS_DEBUG_LOGS` is never read. A variable defined but ineffective was rejected: `boundp` would lie.

## Change list (apply in this order)

### 1. `src/lisp.h` — declaration

Under `#ifdef DEBUG_XEMACS` (near the `debug_issue_ebola_notices` precedent, `src/lisp.h:1832`):

```c
extern int debug_logs;
```

Plain `extern`, no `MODULE_API` — only core code reads it; no module does.

### 2. `src/print.c` — definition, registration, env seed

Beside `vars_of_print` (`src/print.c:3032`, called at `src/emacs.c:1933` inside the `!initialized` block):

```c
#ifdef DEBUG_XEMACS
int debug_logs;

/* presence enables; 0/off/false (case-insensitive) disable */
static int
debug_logs_from_env (void)
{
  const char *v = getenv ("XEMACS_DEBUG_LOGS");
  if (!v)
    return 0;
  if (!ascii_strcasecmp (v, "0") || !ascii_strcasecmp (v, "off")
      || !ascii_strcasecmp (v, "false"))
    return 0;
  return 1;
}
#endif
```

(`ascii_strcasecmp` has strcmp semantics, `src/lisp.h:6450`.) Inside `vars_of_print`, under `#ifdef DEBUG_XEMACS`, in the file's existing `DEFVAR_*` style:

```c
  DEFVAR_INT ("debug-logs", &debug_logs /*
Non-zero means the async scheduler, event stream and platform debug
logs write to stderr.  Default is 0.  The environment variable
XEMACS_DEBUG_LOGS seeds this value at startup; setting this variable
overrides it.  See also `debug-emacs-events', which is a separate
switch.  This variable exists only in builds configured with
XEMACS_WITH_DEBUG=ON.
*/ );
  debug_logs = debug_logs_from_env ();
#endif
```

### 3. `src/async-scheduler.c` — route `ASYNC_DEBUG` through the gate

Change the macro (`src/async-scheduler.c:22-26`); its 12 call sites are untouched:

```c
#ifdef DEBUG_XEMACS
#define ASYNC_DEBUG(...)                                        \
  do { if (debug_logs) stderr_out (__VA_ARGS__); } while (0)
#else
#define ASYNC_DEBUG(...) ((void)0)
#endif
```

### 4. `src/event-stream.c` — route `EVENT_DEBUG` through the gate

Same shape, macro at `src/event-stream.c:300-304`; its 7 call sites are untouched.

### 5. Platform-conditional direct sites — same gate

Sites already `#if(ddef) DEBUG_XEMACS`-guarded: add `if (debug_logs)` inside the existing guard, around the print:

| Site | What |
|---|---|
| `src/event-Xt.c:3100` | `[Xt-timeout]` `stderr_out`, every X11 timeout expiry |
| `src/ui-gtk.c:358` | flag marshalling `debug_out` |
| `src/ui-gtk.c:453` | enum marshalling `debug_out` |
| `src/ui-gtk.c:471` | `import_gtk_type` `stderr_out` (fires per gtype import) |
| `src/ui-gtk.c:793` | "Found function" `stderr_out` |
| `src/ui-gtk.c:868` | "Using marshaller" `stderr_out` |

**Not gated**: `src/ui-gtk.c:485` ("import_gtk_type unknown") is `DEBUG_XEMACS`-gated already but is deliberately left as-is — it fires only when a gtype is genuinely unknown, i.e. it reports a real condition, so it falls under Tier 2 below. (`Set policy for non-fatal startup diagnostics` enumerated the Tier 1 ui-gtk sites explicitly; `:485` is not among them.)

### 6. Unconditional sites — wrap in the compile-time guard, then the gate

These are **not** `DEBUG_XEMACS`-guarded today. Each becomes `#ifdef DEBUG_XEMACS if (debug_logs) <original call>; #endif` — the wrap is what keeps release builds compiling (no `debug_logs` there) and the strings out of the binary:

| Site | What |
|---|---|
| `src/ui-gtk.c:183` | "import_gtk_object_internal" per GType object import |
| `src/frame-gtk.c:686`, `:708`, `:715` | frame size allocation/request `debug_out`, every GTK resize |
| `src/event-gtk.c:1610` | "Ignoring event... (%s)", every ignored magic event |

Side benefit, free of charge: the `debug_out` sites also stop filling the `alternate-debugging-output` buffer (`debug_out` writes via `EXT_PRINT_ALL`, `src/print.c:2876`).

These five sites are not buildable in the reference macOS TTY build (no X11/GTK compiled) — they are gated by inspection and accepted per-platform.

### 7. `tests/automated/console-clean-tests.el` — new

Per *Define console-clean acceptance checks*:

- Spawn the built binary (`${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/xemacs`) as a child with `-batch -no-site-file -eval '(sleep-for 3)'`; stdout to a buffer, **stderr to a temp file**; `HOME` overridden to a temp dir (idiom: `tests/automated/elpa-tests.el:1409-1439`, `:270-293`).
- After the idle window, kill the child (always — even on assertion failure; a leftover XEmacs holds the terminal), read the stderr file, assert it is **empty**.
- Allowlist (never hit on the reference machine, kept so the gate doesn't flake): exact texts `"xemacs: select failed"`, `` "`getcwd' failed" ``, `"Not yet."`.
- Print the literal `FAIL:` on failure — the harness exits 0 even when an assertion fails and ctest grades on `FAIL:|aborted`.
- No CMake edit: the existing `CONFIGURE_DEPENDS` glob in `tests/CMakeLists.txt:16` picks it up; it inherits `TIMEOUT 120`, `FIXTURES_REQUIRED xemacs_build`. Batch mode runs the event loop and opens no display — measured today: 8 `[event-wakeup]`/`[async-tick]`/`[next-event]`/`[execute-event]` lines on stderr, exit 0. **No pty needed and no `gui` label.**

The *interactive* pty symptom is confirmed by hand, not ctest (the repo has no pty test harness): allocate a pty for stdin, a separate pipe for stderr, run `xemacs -no-init-file -no-site-file` a few seconds; with the gate in place the pipe stays empty.

### 8. `.github/workflows/cmake-build.yml` — second CI job

A job that configures with `-DXEMACS_WITH_DEBUG=OFF`, builds, and asserts the log strings are gone:

```
strings build/bin/xemacs | grep -c 'async-tick\|event-wakeup'   # must be 0
```

Baseline occurrences in the current debug build, for comparison: `async-tick` 7, `event-wakeup` 5, `next-event` 3, `execute-event` 1. The release binary must have 0 of each. (This is the May 2026 plan's Task 4 grep, preserved.)

## Must not change

- `XEMACS_WITH_DEBUG`, `DEBUG_XEMACS`, assertion, and error-checking **defaults** (`cmake/XEmacsOptions.cmake:60`, `cmake/XEmacsConfigure.cmake:434-436`).
- The already-default-off `debug-*` variables (`debug-emacs-events`, `debug-x-events`, `debug-allocation`, `debug-process-io`, `debug-xft`, …). Re-gating them behind `debug-logs` would make them harder to reach, not quieter.
- **Tier 2 one-shot diagnostics** — left exactly as they are (they report real conditions): `src/event-unixoid.c:384` "select failed"; `src/buffer.c:2849` "`getcwd' failed"; `src/redisplay-tty.c:541` "Not yet."; `src/minibuf.c:843`, `:913`; the X11 resource warnings (`src/device-x.c:860`, `:872`, `:880`, `src/redisplay-x.c:86`, `src/fontcolor-xlike-inc.c:333`, `:551`, `src/input-method-motif.c:94`); the GTK conversion errors (`src/ui-gtk.c:603`, `:1915`, `:2134`, `:2184`, `src/event-gtk.c:306`, `:1525`, `src/frame-gtk.c:1176`); `src/win32.c:288`; `src/ui-gtk.c:485` (see §5); `modules/base64/base64.c:334`; the startup missing-path `WARNING` blocks (`lisp/startup.el:1546-1547`, `:1686-1687`).
- Fatal errors, assertion failures, the crash handler, the init-file *error* path (`lwarn` → `*Warnings*`), and explicit user-requested output (`--help`, `--version`, `-t <device>`, `-debug-paths`, `EMACSDEBUGPATHS`, `debug-print`, `debug-backtrace`).
- No CLI flag for the gate: env var + Lisp variable are the whole surface.

## Documentation changes

Per *Decide how the debug-log opt-in and the superseded plan are documented*:

| File | Change |
|---|---|
| `man/lispref/building.texi` | New `@subsection` "Debug Logging" + entry in the file's own `@menu` (`:17-20`). The `@defvar` for `debug-logs` states: non-zero → async scheduler, event stream and platform debug logs write to stderr; default `0`; exists only in `XEMACS_WITH_DEBUG=ON` builds (else unbound, strings absent); **distinct from `debug-emacs-events`**, which remains its own switch. `XEMACS_DEBUG_LOGS` documented in the same paragraph (env seeds the default, Lisp overrides; presence enables, `0`/`off`/`false` disable). No new node, no top-level menu, no `man/Makefile.in` change. |
| `INSTALL-CMAKE.md` | One sentence in "Debug and Build Options" (`:354-359`): `XEMACS_WITH_DEBUG=ON` (default) compiles the debug-log code in but keeps it silent until `XEMACS_DEBUG_LOGS` or `debug-logs` turns it on; `OFF` removes the code entirely. The release recipe (`:593-604`) gains the §8 string check as its verification step. |
| `docs/superpowers/plans/2026-05-09-conditional-debug-logs.md` | ~5-line "Superseded" note at the top: the runtime `debug-logs` opt-in supersedes the plan's compile-time-only answer; the compile-time cut remains the release path; Task 4's grep lives on as the release-build acceptance check. Plan body untouched otherwise. |

`man/internals/async.texi` is untouched (it documents architecture, not log switches), and `man/xemacs/cmdargs.texi` gets no entry (no CLI flag).

## Pre-existing work in the tree

`GLOSSARY.md` already carries the **Console clean** entry (written during the decision session, currently uncommitted in the worktree); it rides along with the implementer's first commit rather than being part of this change list.

## Open implementation questions

None — every question the map surfaced is closed. The one judgment call an implementer might revisit, `src/ui-gtk.c:485`, is pinned above (§5): Tier 2, left alone.
