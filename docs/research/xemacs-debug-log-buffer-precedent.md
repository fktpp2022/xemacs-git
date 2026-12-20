# Is a "debug log buffer" an XEmacs / GNU Emacs precedent for subsystem debug logs?

Research memo for wayfinder ticket [#254](https://github.com/fktpp2022/xemacs-git/issues/254)
(input to [#251](https://github.com/fktpp2022/xemacs-git/issues/251), "Choose the
debug-log opt-in mechanism"). Branch:
`research/xemacs-debug-log-buffer-precedent`, base commit `f62eefdd7` (HEAD of
`xemacs-cmake` when written).

Scope: the **sink** only — where diagnostic output physically lands. This memo
records findings and a recommendation; it does not design the opt-in mechanism.

Line references are to this tree at the base commit. Upstream GNU Emacs claims
cite the file and function/variable name in the `emacs-mirror/emacs` mirror,
the version number from `etc/HISTORY`, and a URL where the text was consulted.

Prior memos read first and used as a starting point (not re-derived from
scratch, but every load-bearing claim below was re-checked against the code):

- `docs/research/xemacs-verbosity-controls.md`
  (branch `research/xemacs-verbosity-controls`) — §3.1–3.3, §4.1, §5.
- `docs/research/interactive-stderr-inventory.md`
  (branch `research/interactive-stderr-inventory`) — §1.1, §5, §6.

## Bottom line

1. **The requester's premise is false for XEmacs.** XEmacs has **no**
   debug-log buffer and **no** `*Messages*` buffer. Every one of the existing
   `debug-*` runtime variables writes to **stderr** (or to the `debug_out`
   multi-sink, whose first leg is stderr). The two Lisp-visible diagnostic
   buffers that do exist — ` *Message-Log*` (`lisp/simple.el:4389`) and
   `*Warnings*` (`lisp/simple.el:4880`) — are the echo-area message log and
   the warning log respectively; **neither** is a debug log, and the first is
   explicitly disabled in batch mode (`lisp/simple.el:4384`). The only
   "diagnostic-in-a-buffer" facility in XEmacs is `*Backtrace*`
   (`src/eval.c:784`), which is the Lisp debugger's stack view, not a log.

2. **The premise is also false for GNU Emacs, in a stronger way.** Upstream
   has **no** batch-mode `*stderr*` buffer at all: a code search for
   `"*stderr*"` in `emacs-mirror/emacs` returns exactly one hit, and it is a
   test fixture in `test/src/process-tests.el` that creates a buffer of that
   name to receive a *subprocess's* stderr. The upstream buffers that exist
   are `*Messages*` (an echo-area message log, introduced in **Emacs 19.29**,
   1995-06-19) and `*Backtrace*` (the debugger's stack view). Neither is a
   compile-gated debug log. There is no upstream "debug log buffer" facility
   to follow.

3. **So a log buffer would be a NEW facility, not an existing one** — in
   XEmacs *and* upstream. XEmacs's own precedent is uniformly "stderr + a
   default-off runtime flag", and upstream's out-of-band diagnostic convention
   is also stderr (`external-debugging-output`, batch `message`, batch error
   backtrace since Emacs 28.1).

4. **Verdict: the map's settled direction is SUPPORTED by primary sources.**
   "Enabled logs stay on stderr; no Lisp-visible log buffer"
   (issue [#248](https://github.com/fktpp2022/xemacs-git/issues/248), Notes)
   is the right sink decision. The research does surface one *middle path*
   worth naming — upstream's closest analogue to "compile-gated subsystem
   debug log with a runtime fallback" is the D-Bus `DBUS_DEBUG` /
   `dbus-debug` pair (`src/dbusbind.c:104-130`, `:2171-2180`), and that
   pattern emits via `message`, i.e. it lands in the echo area *and* in
   `*Messages*`, and on stderr in batch. That is a precedent for
   "compile-gated logs ride the message path", not for "compile-gated logs
   land in a dedicated debug buffer". Recommended trade-off: **stderr as the
   sink** (see §6).

## 1. XEmacs side: what sinks exist

### 1.1 The C-level sinks

| Sink | Definition | Where it lands |
|---|---|---|
| `stderr_out` | `src/doprnt.c:3455-3483` | stderr. Before `Qexternal_debugging_output` exists it calls `write_string_to_external_output_va(..., EXT_PRINT_STDERR)` (`src/doprnt.c:3472-3473`); afterwards `write_fmt_string_va(Qexternal_debugging_output, ...)` (`src/doprnt.c:3477`), which prints to stderr (`src/print.c:500-507`). Explicitly documented as safe when not initialized or when dying (`src/doprnt.c:3453-3454`). |
| `stderr_out_lisp` | `src/doprnt.c:3507-3520` | stderr, via `Qexternal_debugging_output`. |
| `debug_out` / `debug_out_lisp` / `debug_print` | `src/print.c:2870-2881`, `:2897-2913`, `:2885-2888` | `EXT_PRINT_ALL` (`src/lisp.h:5851-5858`): **stderr** + the alternate C char array + (MS Windows only) `OutputDebugString`. `debug_out` inhibits non-essential conversion so it works during init/death (`src/print.c:2863-2865`, `:2872`); `debug_out_lisp` forbids GC (`src/print.c:2900`). |
| `external-debugging-output` (Lisp primitive) | `src/print.c:2558-2600` | stderr, or stdout if the optional `STDOUT-P` argument is non-nil; under MS Windows the console window instead (`src/print.c:2558-2569`). |
| `alternate-debugging-output` (Lisp primitive) | `src/print.c:2478-2494` | an internal C `char *` array (`alternate_do_string`, `src/print.c:2474-2526`, allocated at `src/print.c:3169`), **not** a Lisp buffer. Read back via `dpa` (`src/print.c:2926-2933`). |

The key structural fact: **`alternate-debugging-output` is a C array, not a
Lisp buffer**, and `dpa` (its only reader) has no caller anywhere in the tree
(`src/print.c:2926` is the sole definition; no call site). So even the
"capture debug output somewhere" facility XEmacs has is not Lisp-visible.

### 1.2 The Lisp-visible diagnostic buffers that do exist

| Buffer | Created at | Contents | Batch mode |
|---|---|---|---|
| ` *Message-Log*` (leading space) | `lisp/simple.el:4389` (`get-buffer-create`) | the echo-area message log, written by `log-message` (`lisp/simple.el:4379-4407`) on `remove-message-hook` (`lisp/simple.el:4242`). Truncated to `log-message-max-size` (50000 bytes, `lisp/simple.el:4249-4253`). Read by `view-lossage` / `print-recent-messages` (`lisp/help.el:878-901`). Documented at `man/lispref/display.texi:311-330`. | **Not written**: `log-message` is guarded by `(not noninteractive)` (`lisp/simple.el:4384`). |
| `*Warnings*` | `lisp/simple.el:4880` (`get-buffer-create`) | the warning log, written by `display-warning` (`lisp/simple.el:4776-4903`). Levels `emergency … debug` (`lisp/simple.el:4654-4672`, `:4788-4806`); thresholds `log-warning-minimum-level` (default `info`) and `display-warning-minimum-level` (default `warning`) (`lisp/simple.el:4654-4672`, `:4675-4690`). Documented at `man/lispref/display.texi:473-502`. | Written (it is a buffer, so it works in batch). |
| `*Backtrace*` | `src/eval.c:784` and `src/eval.c:823` (`internal_with_output_to_temp_buffer`, `src/print.c:940-960`) | the Lisp call-stack dump shown when `debug-on-error` / `stack-trace-on-error` / `debug-on-signal` fire. This is the debugger's stack view, produced by `backtrace_259` (`src/eval.c:709-712`). Documented at `man/lispref/debugging.texi:213-283`, `man/xemacs/building.texi:454-471`. | **Not written**: the `noninteractive` branch calls `backtrace_259 (Qnil)` instead (`src/eval.c:788-789`, `:827-828`), i.e. the backtrace goes to the standard output stream rather than into a buffer. |

A full sweep of every buffer name created by `get-buffer-create` in the tree
(non-`build/`) finds no debug-log-shaped buffer. The nearest names are
`*Compile-Log*` (`lisp/bytecomp.el:1367`, `:1386`, `:1842`), `*Test-Log*`
(`lisp/test-harness.el:649`), `*Help*` (`src/event-stream.c:867`),
`*Echo Area*` (`lisp/simple.el:4417`), and the `*Bug*` fixture in
`tests/reproduce-crashes.el:126`. None is a general diagnostic log.

### 1.3 `*Messages*` does not exist in XEmacs

Grepping `*Messages*` across `*.c`, `*.h`, `*.el`, `*.texi` in this tree
yields exactly one hit, and it is a comment using the GNU name while
describing a GNU feature: `lisp/use-package-core.el:288` ("Printing to the
`*Messages*` buffer of slowly-evaluating forms"). XEmacs's equivalent buffer
is ` *Message-Log*` (`lisp/simple.el:4389`). There is no `*stderr*` buffer:
grepping `*stderr*` across the tree yields zero hits.

### 1.4 What the existing `debug-*` variables actually write to

This is the load-bearing table for the verdict. Every entry is a **stderr**
sink; none is a Lisp buffer.

| Variable | Definition | Gated by `DEBUG_XEMACS`? | Sink |
|---|---|---|---|
| `debug-emacs-events` | `src/event-stream.c:5432-5467` | yes (`src/event-stream.c:278-296`) | `Qexternal_debugging_output` → **stderr** (`src/event-stream.c:284-289`); the docstring says so explicitly ("Information is displayed on stderr", `src/event-stream.c:5435`). |
| `debug-x-events` | `src/event-Xt.c:4082-4090` | yes (`src/event-Xt.c:103-105`) | **stderr**: `stderr_out` at `src/event-Xt.c:1983-2022`, `describe_event` to `Qexternal_debugging_output` at `src/event-Xt.c:3781-3783`. Docstring: "Information is displayed on stderr" (`src/event-Xt.c:4085`). |
| `debug-allocation` | `src/alloc.c:5814-5825` | yes (`src/alloc.c:527-556`) | **stderr**: `stderr_out` in `INCREMENT_CONS_COUNTER` / `NOSEEUM_INCREMENT_CONS_COUNTER` (`src/alloc.c:530-533`, `:543-546`). Docstring: "print out information to stderr" (`src/alloc.c:5816`; also `man/lispref/building.texi:425-428`). |
| `debug-process-io` | `src/process.c:2792-2795` | **no** (always compiled) | **stderr**: `stderr_out ("Read: %s\n", chars)` at `src/process.c:1204-1208`. |
| `debug-xft` | `src/font-mgr.c:1434-1440` | **no** (`HAVE_XFT` only) | **stderr**: `DEBUG_XFT0..4` macros call `stderr_out` (`src/font-mgr.h:126-142`). Docstring: "Level of debugging messages to issue to stderr for Xft" (`src/font-mgr.c:1435`; mirrored in `man/xemacs/custom.texi:2649-2654` as `xft-debug-level`). `src/font-mgr.c:1433` notes the wish for "the generic debug facility". |
| `debug-x-faces` | `src/faces.c:2198-2203` | yes | **stderr**: `DEBUG_FACES` → `stderr_out` (`src/faces.c:81-99`). |
| `debug-x-fonts` | `src/fontcolor-x.c:1001-1005` | yes | `debug_out` → stderr + alternate + Win32 (`src/fontcolor-xlike-inc.c:36-96`). |
| `debug-gtk-fonts` | `src/fontcolor-gtk.c:726-730` | yes | `debug_out` (same multi-sink), e.g. `src/fontcolor-gtk.c:286-288`. |
| `debug-soe` | `src/extents.c:7359-7366` | yes | **stderr** + `debug_print` (`src/extents.c:1051-1075`). |
| `debug-coding-detection` | `src/file-coding.c:6506-6512` | yes | `Qexternal_debugging_output` without conversion → **stderr** (`src/file-coding.c:97-114`). |
| `debug-issue-ebola-notices` | `src/data.c:3890-3910` | yes | `Qexternal_debugging_output` → **stderr** (`src/data.c:86-99`; the source comment there even calls it "brain-dead print to Qexternal_debugging_output"). |
| `debug-mswindows-events` | `src/event-msw.c:5013-5023` | yes | the MS Windows console window (`debug_output_mswin_message`). Windows-only. |
| `debug-searches` | `src/search.c:4410-4414` | yes | **not a log stream at all**: it sets the Lisp symbol `search-algorithm-used` (`src/search.c:1752-1758`, `:1808-1814`). |
| `debug-regexps` | `src/search.c:4416-4434` | yes | regex-engine `printf` to **stdio** (`src/regex.c:751-771` and the `printf` calls at `src/regex.c:821`ff) — i.e. stdout, not stderr. |
| `debug-paths` | `src/emacs.c:3982-3985` | **no** | **stderr**: Lisp `princ` to `external-debugging-output` (`lisp/startup.el:1496-1547`). |

Manual references for the stderr convention: `man/lispref/building.texi:425-428`
(`debug-allocation` → stderr), `man/lispref/x-windows.texi:370-378`
(`x-debug-events` → "Information is displayed on stderr"),
`man/xemacs/custom.texi:2649-2654` (`xft-debug-level` → stderr),
`man/xemacs-faq.texi:4395` (recommends `debug-emacs-events`).

### 1.5 The two macros this ticket is actually about

`ASYNC_DEBUG` and `EVENT_DEBUG` are **compile-time only**, and their sink is
`stderr_out`:

- `ASYNC_DEBUG` — `src/async-scheduler.c:21-25`:
  `#ifdef DEBUG_XEMACS` → `stderr_out (__VA_ARGS__)`; else `((void)0)`. Twelve
  call sites: `src/async-scheduler.c:386`, `:496`, `:603`, `:611`, `:624`,
  `:653`, `:659`, `:663`, `:702`, `:794`, `:812`, `:861`.
- `EVENT_DEBUG` — `src/event-stream.c:299-304`: same shape. Seven call sites:
  `src/event-stream.c:1136`, `:1172`, `:1177`, `:1185`, `:1195`, `:2179`,
  `:3244`.
- A third direct `DEBUG_XEMACS` `stderr_out` site (X11-only) at
  `src/event-Xt.c:3099-3102`.

This matches the prior memos (`docs/research/xemacs-verbosity-controls.md`
§1; `docs/research/interactive-stderr-inventory.md` §1.1) and is re-verified
here against the current base.

### 1.6 The GC call site — why the sink must not allocate

`ASYNC_DEBUG` is called from the GC callback at `src/async-scheduler.c:861`,
inside `async_scheduler_mark_gcpros` (`src/async-scheduler.c:821`), which
`gc_mark_root_set` calls at `src/gc.c:1348`. `gc_mark_root_set` runs inside
`garbage_collect_1` (`src/gc.c:1419-1453`), with `gc_in_progress = 1` set at
`src/gc.c:1230` and `begin_gc_forbidden ()` bound at `src/gc.c:1430`.

Consequences for a sink choice:

- `stderr_out` is safe there: it writes bytes to a stdio stream, and it
  explicitly avoids conversion when not initialized (`src/doprnt.c:3453-3463`).
  This is why `stderr_out` is the right primitive at this call site and why
  the tree's other GC-time diagnostics use it (`src/gc.c:201`, `:338`, `:448-498`).
- A **Lisp buffer** sink is *not* safe there without extra machinery:
  creating or inserting into a buffer allocates Lisp objects, and the GC
  marking phase is exactly where XEmacs forbids that. `src/gc.c:1044-1047`
  states the rule for GC-time work: "it is during GC, so it's not safe…
  As a general rule, do not use Lisp objects here. And NEVER signal an
  error." `src/alloc.c:3407-3412` records the concrete hazard ("If we try to
  debug-print during GC, we'll likely get a crash…").
- A **warning** sink is also wrong here: `warn_when_safe`
  (`src/eval.c:7595-7610`) conses onto `Vpending_warnings` and defers
  dispatch to the next evaluator safe point (`src/eval.c:3944-3973`), so the
  warning would not appear until the evaluator next runs — the opposite of
  what a live event/GC trace wants.

### 1.7 The manual has no log-buffer facility

Searching `man/` for a documented debug/diagnostic log buffer finds nothing:
`grep -rniE 'debug log|log buffer' man/` matches only `man/xemacs-faq.texi:8617`
(a `ChangeLog` conversion command). The manual's diagnostic-buffer
documentation is limited to ` *Message-Log*` (`man/lispref/display.texi:311`),
`*Warnings*` (`man/lispref/display.texi:483`, `:497`), `*Backtrace*`
(`man/lispref/debugging.texi:213`, `:264`, `:400`, `:515`; `man/xemacs/building.texi:454`),
and `*Compile-Log*` (`man/lispref/debugging.texi:732`). XEmacs's batch-mode
behaviour is documented as "outputs to `stderr` only what would normally be
printed in the echo area under program control" (`man/xemacs/cmdargs.texi:124-130`).

## 2. GNU Emacs side (upstream comparison)

Primary sources only: the `emacs-mirror/emacs` GitHub mirror, `etc/NEWS.*`,
`etc/HISTORY`, the in-tree `.texi` manual sources, and the GNU Emacs manual
pages at gnu.org. (Access caveats are recorded in §5.)

### 2.1 `*Messages*` — an echo-area message log, introduced in Emacs 19.29

- **Version: Emacs 19.29 (1995-06-19)**, per `etc/HISTORY`. The NEWS entry
  is explicit: `etc/NEWS.19:1683-1685`, "Echo area messages are now logged in
  the `"*Messages*"` buffer. The size of this buffer is limited to
  'message-log-max' lines." The same release documents the control variable
  (`etc/NEWS.19:2860-2864`): "'message-log-max' controls how messages are
  logged in the `"*Messages*"` buffer. An integer value means to keep that
  many lines; `t` means to log with no limit; `nil` means disable message
  logging."
  **Correction to the ticket's premise:** `*Messages*` was *not* introduced in
  Emacs 26.1. Grepping `etc/NEWS.26` and `etc/NEWS.27` for "Messages" finds
  only unrelated hits (e.g. `etc/NEWS.26:858` "Messages from CMake are now
  recognized"), and neither mentions a new `*Messages*` buffer.
- **What it captures:** echo-area `message` output, and error messages.
  `message3` (`src/xdisp.c:12609-12617`) calls `log_message`
  (`src/xdisp.c:12584-12601`), which calls `message_dolog`
  (`src/xdisp.c:12359-12583`); `message_dolog` creates the buffer via
  `Fget_buffer_create (Vmessages_buffer_name, Qnil)` (`src/xdisp.c:12385`) and
  inserts the text there. `log_message` runs *before* the echo-area display
  (`src/xdisp.c:12613-12616`).
- **It is an echo-area message log, not a debug log.** The manual node
  "(elisp) Logging Messages" (`doc/lispref/display.texi:672`) says: "Almost
  all the messages displayed in the echo area are also recorded in the
  *Messages* buffer so that the user can refer back to them. This includes
  all the messages that are output with `message`."
  (https://www.gnu.org/software/emacs/manual/html_node/elisp/Logging-Messages.html).
  The manual's motivation is user recall, not diagnostics or scripting.
- **Controls:**
  - `message-log-max` — `src/xdisp.c:38904-38908`; default 1000 lines;
    `nil` disables logging entirely.
  - `messages-buffer-mode` (read-only major mode) and the `messages-buffer`
    function — added in **Emacs 24.4** (`etc/NEWS.24:164-166`: "The *Messages*
    buffer is created in 'messages-buffer-mode', a new major mode, with
    read-only status."); implemented at `lisp/simple.el:11319` and
    `lisp/simple.el:11324` on `master`.
  - `messages-buffer-name` — added in **Emacs 29.1** (`etc/NEWS.29:3764-3765`:
    "New variable 'messages-buffer-name'. This variable (defaulting to
    `"*Messages*"`) allows packages to override where messages are logged.");
    C variable at `src/xdisp.c:38642-38648`, documented at
    `doc/lispref/display.texi:699`. **This is the closest thing upstream has
    to a configurable log-sink buffer name.**
- **Batch mode:** the buffer *is* filled in batch mode as well. `message3`
  always calls `log_message` (`src/xdisp.c:12613`); the batch-specific
  routing to stderr happens separately, in `message3_frame_nolog`, which for
  an initial frame calls `message_to_stderr` (`src/xdisp.c:12632-12638`,
  `:12668-12675`). So in batch, upstream gives you *both* the stderr line and
  the `*Messages*` buffer. That is materially different from XEmacs, whose
  ` *Message-Log*` is skipped in batch (`lisp/simple.el:4384`).

### 2.2 There is **no** batch-mode `*stderr*` buffer upstream

This is the strongest correction to the ticket's premise, and it is negative:

- A GitHub code search for `"*stderr*"` in `emacs-mirror/emacs` returns
  **total_count 1**, and the sole hit is `test/src/process-tests.el:96` and
  `:121`, where a test does `(generate-new-buffer "*stderr*")` and passes it
  as the `:stderr` sink of a *subprocess*. It is not an Emacs facility.
- Grepping every `etc/NEWS*` file for `*stderr*` gives zero hits.
  Grepping `etc/NEWS.25` … `etc/NEWS.32` for "stderr" gives only unrelated
  items: the `:stderr` keyword of `make-process` (`etc/NEWS.25:1389`), the
  `&>` shell redirection in `call-process` (`etc/NEWS.29:2737`), `make-process`
  ptys (`:3200-3203`), and `eshell`'s stderr question (`etc/NEWS.31:1878`).
- The upstream "28.1 refinement" that the premise appears to recall is
  real but is about a **backtrace on stderr**, not a stderr buffer.
  `etc/NEWS.28:2884-2887`: "Emacs now prints a backtrace when signaling an
  error in batch mode… To get back the old behavior, set the new variable
  'backtrace-on-error-noninteractive' to a nil value."
- What upstream actually does with stderr in batch mode: `message` and `error`
  write to the standard error descriptor, `prin1`/`princ`/`print` to standard
  output — "(emacs) Batch Mode" (`doc/emacs/cmdargs.texi:271-275`) and "(elisp)
  Batch Mode" (`doc/lispref/os.texi:2899-2903`,
  https://www.gnu.org/software/emacs/manual/html_node/elisp/Batch-Mode.html).
  At the C level, `message_to_stderr` (`src/xdisp.c:12632`) and
  `vmessage` (`src/xdisp.c:12821`) write to fd 2.
- Upstream's *other* debug-output primitives are also stderr: the
  `external-debugging-output` primitive writes a character to stderr
  (`src/print.c:927-936`), and `redirect-debugging-output`
  (`src/print.c:948-990`) can redirect the whole stderr stream to a **file** —
  note: a file, not a buffer. That is upstream's answer to "I want the debug
  output captured somewhere": redirect fd 2, don't build a buffer.

### 2.3 `*Backtrace*` exists upstream — and it is a stack view, not a log

- Created by the debugger: `debugger-buffer (get-buffer-create "*Backtrace*")`
  in `lisp/emacs-lisp/debug.el:212`, with `debugger-setup-buffer`
  (`lisp/emacs-lisp/debug.el:353-354`) initializing it and `backtrace-mode`
  as its major mode.
- History: the debugger's buffer existed as `" *Backtrace"` at least since
  Emacs 1.2 (`etc/NEWS.1-17:2311`) and was renamed to `*Backtrace*` in Emacs
  17 (`etc/NEWS.1-17:752`). Emacs 27.1 added `backtrace-mode`
  fontification (`etc/NEWS.27`).
- Contents: the Lisp call stack for `debug-on-error`, `debug-on-quit`,
  `debug-on-entry`, `debug-on-next-call`, or an explicit `(debug)`. It is a
  *snapshot of the stack at the moment of an error*, not a rolling log.
- Interactive vs batch: interactive → the `*Backtrace*` buffer; **batch → the
  backtrace is printed on the standard error stream** (and, since Emacs 28.1,
  it is printed there by default). The "(elisp) Invoking the Debugger" manual
  node says: "In batch mode (more generally, when `noninteractive` is
  non-`nil`), this function shows the Lisp backtrace on the standard error
  stream" (`doc/lispref/debugging.texi:641`;
  https://www.gnu.org/software/emacs/manual/html_node/elisp/Invoking-the-Debugger.html).

### 2.4 Other upstream "debug-ish" buffers — all ad hoc, none central

Core Emacs has only a handful, and each is scoped to one feature:
`*Messages*` (§2.1), `*Backtrace*` (§2.3), `*Debugger-record*` (the debugger's
expression scratch pad, `lisp/emacs-lisp/debug.el:654`), `*Redisplay-trace*`
(added in Emacs 29.1 for `backtrace-on-redisplay-error`,
`etc/NEWS.29:1801-1805`; created at `lisp/emacs-lisp/debug-early.el:128`),
`*Thread Backtrace*`, `*ERT Backtrace*`, `*edebug-trace*` /
`*Edebug Backtrace*` / `*Edebug Results*`. Packages add their own
(`*imap-debug*`, `*ispell-debug*`, `*ediff-debug*`, `*flyspell-debug*`,
`*MPC-debug*`, …). **None of them is a general, compile-gated debug log
sink.**

### 2.5 Where upstream's compile-gated debug streams go

Upstream's compile-gated C debug macros are the closest analogues to
`ASYNC_DEBUG` / `EVENT_DEBUG`:

- `DBUS_DEBUG` (`src/dbusbind.c:104-130`): when the macro is defined,
  `XD_DEBUG_MESSAGE` formats into a stack buffer and calls **`message`**
  (`src/dbusbind.c:111`) — i.e. the echo area and `*Messages*`, and stderr in
  batch — plus a `printf` to stdout when interactive (`src/dbusbind.c:109-110`).
  When the macro is *not* defined, the same macro still fires if the runtime
  variable `dbus-debug` is non-nil (`src/dbusbind.c:123-129`; the variable is
  defined at `src/dbusbind.c:2171-2173` and defaults to `Qt` in `DBUS_DEBUG`
  builds, `Qnil` otherwise, `:2173-2180`).
- Other compile-gated core macros: `GLYPH_DEBUG` (`src/dispnew.c:91`,
  `:139`, `:1059-1072`), `CCL_DEBUG` (`src/ccl.c:718`, `:844-855`,
  `:898-923`, `:1805-1825`), `ITREE_DEBUG` (`src/buffer.c`).
- The **upstream pattern for "compile-gated log with a runtime fallback"** is
  therefore: *same messages, two gates, `message` as the sink.* Upstream does
  not route compile-gated debug output into a dedicated buffer.
- There is no upstream async/event-stream tracing facility analogous to
  XEmacs's `ASYNC_DEBUG`/`EVENT_DEBUG`. Upstream's `debug-on-event`,
  `debug-on-message`, `debug-on-signal` and `debug-ignored-errors` are
  *debugger triggers*, not log sinks.

## 3. Is a log buffer a precedent, or a new mechanism?

**It is a new mechanism.** Stated plainly:

- XEmacs has **no** debug log buffer. Its precedent is uniformly
  "stderr + a default-off runtime flag" (§1.4: twelve `debug-*` variables,
  every one writing to stderr; two that write to stdout; one that sets a
  symbol; one that is not a log at all).
- GNU Emacs has **no** debug log buffer either — no `*stderr*` buffer at all
  (§2.2), and `*Messages*` / `*Backtrace*` are message-log and stack-view
  facilities respectively (§2.1, §2.3).
- So a buffer would not be "following the precedent"; it would be
  **inventing a facility neither editor has**.

### 3.1 What a buffer would cost

**(a) Buffer lifecycle.** XEmacs has no facility for this. The two existing
diagnostic buffers show both shapes of the problem: ` *Message-Log*` is
created lazily on first use and never killed (`lisp/simple.el:4389`;
`log-message-max-size` trims its *content*, not the buffer), and `*Warnings*`
is created on first warning and popped up by `display-warning-tick` when
`display-warning-minimum-level` is reached (`lisp/simple.el:4675-4690`,
`:4880-4882`). A new debug buffer would need a name, a creation policy, a
size policy, a kill policy, and a display policy — none of which exist.

**(b) GC-safety of logging from the GC callback.** This is the sharpest
constraint. `ASYNC_DEBUG`'s `[gc]` site (`src/async-scheduler.c:861`) runs
inside `gc_mark_root_set` (`src/gc.c:1348`), i.e. with `gc_in_progress == 1`
(`src/gc.c:1230`) and GC forbidden (`src/gc.c:1430`). A buffer sink there
means allocating Lisp objects during the marking phase, which XEmacs's own
rules forbid (`src/gc.c:1044-1047`) and which has a documented crash
precedent (`src/alloc.c:3407-3412`). `stderr_out` sidesteps this entirely
because it writes bytes, not Lisp objects. A buffer sink would need either a
GC-deferred queue (i.e. a new deferred-log mechanism, with its own ordering
and loss semantics) or a "skip logging during GC" rule — which would silently
drop exactly the `[gc]` lines the log exists to show.

**(c) GC-safety of logging from the event loop.** The `EVENT_DEBUG` sites
(`src/event-stream.c:1136`…`:3244`) run on the event path, where inserting
into a buffer is possible but must not run arbitrary Lisp (no `with-output-to-temp-buffer`,
no `display-warning`, no `message`) — those allocate, can signal, and can
re-enter the event loop. `internal_with_output_to_temp_buffer`
(`src/print.c:940-960`) calls `Fget_buffer_create` and `Ferase_buffer`
(`src/print.c:928-931`), which is Lisp-level work. A buffer sink would
therefore need a low-level, allocation-safe insertion path with its own
rooting discipline — again new machinery.

**(d) Which buffer?** Three candidates, each with a mismatch:
- ` *Message-Log*` — wrong semantics (echo-area user-facing messages), and it
  is *disabled in batch mode* (`lisp/simple.el:4384`), so it would not work
  for the batch/headless use case that motivates the logs.
- `*Warnings*` — wrong semantics (it is a leveled warning log with its own
  thresholds and pop-up policy), and the C entry point defers dispatch to the
  next evaluator safe point (`src/eval.c:3944-3973`, `:7595-7610`), so lines
  would arrive late and out of order relative to the events they describe.
- A third, new buffer — a new user-visible name, a new lifecycle, and a new
  thing to document; plus it collides with the map's "Out of scope" list,
  which already names "Lisp-visible log buffer" as excluded
  (issue #248, "Out of scope").

**(e) Batch mode.** stderr is the *only* sink that works identically in all
three modes. In interactive mode, `message` goes to the echo area, not
stderr (`lisp/simple.el:4593-4611`, `lisp/simple.el:4535-4591`); in batch
mode it goes to stderr (`man/xemacs/cmdargs.texi:124-130`,
`lisp/simple.el:4588-4590`). ` *Message-Log*` is skipped in batch. So a
buffer sink would need a batch story of its own, whereas stderr already has
one that is exactly right for a log.

**(f) Consistency with the map's settled direction.** The map records, under
"Direction settled at charting": "Enabled logs stay on stderr; no
Lisp-visible log buffer" (issue #248, Notes). It also lists, under "Out of
scope", "New logging subsystems (file/syslog output, log rotation,
Lisp-visible log buffer)". A buffer sink is therefore both a new mechanism
*and* out of the map's stated scope.

### 3.2 The middle path, if one is wanted

The research does surface a defensible middle path, and it is upstream's own:
**stderr as the sink, plus an optional capture of that stderr to a file.**
Upstream provides exactly this shape with `redirect-debugging-output`
(`src/print.c:948-990`), which redirects the stderr stream to a file (and
resets it when passed `nil`), documented as "Redirect debugging output
(stderr stream) to file FILE." A user who wants the logs in a file gets a
file; a user who wants them in the terminal gets the terminal; nothing new is
invented; and no Lisp object is allocated on the GC or event path. If the
map ever wants to revisit the sink, that is the upstream-blessed form of
"also capture the log", and it is strictly cheaper than a buffer.

(The other middle path — "stderr, and *also* visible in ` *Message-Log*`" —
is what upstream's `DBUS_DEBUG` pattern effectively does, since it emits via
`message` and thus lands in both `*Messages*` and stderr-in-batch. But in
XEmacs that path is unusable for the reasons in §3.1(b)–(c): it requires
Lisp-level work that cannot run from the GC callback or the event loop, and
` *Message-Log*` is off in batch mode anyway.)

## 4. Verification of the prior memos

Both prior memos were read first and their load-bearing claims re-checked
against the code. Results:

| Prior claim | Status |
|---|---|
| `ASYNC_DEBUG` / `EVENT_DEBUG` are compile-time-only, expanding to `stderr_out` under `#ifdef DEBUG_XEMACS` | **Confirmed** — `src/async-scheduler.c:21-25`, `src/event-stream.c:299-304`. |
| No `*Messages*` buffer in XEmacs; the message log is ` *Message-Log*` | **Confirmed** — the only `*Messages*` hit in the tree is a comment at `lisp/use-package-core.el:288`; the buffer is created at `lisp/simple.el:4389`. |
| `message` is Lisp-level, routed to the echo area (TTY/batch → stderr), and `log-message` is skipped in batch | **Confirmed** — `lisp/simple.el:4621`, `:4593-4611`, `:4535-4591`, and the `(not noninteractive)` guard at `lisp/simple.el:4384`. |
| `warn_when_safe` queues onto `Vpending_warnings` and defers to the next evaluator safe point | **Confirmed** — `src/eval.c:7595-7610`, dispatch at `src/eval.c:3944-3973`. |
| Every existing `debug-*` variable writes to stderr (or stdout for `debug-regexps`) | **Confirmed** — §1.4. |
| `debug-searches` sets a Lisp slot rather than logging | **Confirmed** — `src/search.c:1752-1758`, `:1808-1814`. |
| `debug-paths` is CLI + env + Lisp and prints to `external-debugging-output` | **Confirmed** — `src/emacs.c:1129-1131`, `:2436`, `:3982-3985`; `lisp/startup.el:1557-1559`, `:1496-1547`. |
| `stderr_out` is safe when not initialized or when dying | **Confirmed** — `src/doprnt.c:3453-3454`. |
| `debug_out` writes to stderr + the alternate C array + MS Windows debug output | **Confirmed** — `src/print.c:2870-2881`, flags at `src/lisp.h:5842-5857`. |
| `alternate-debugging-output` writes to an internal C char array, not a Lisp buffer | **Confirmed**, and extended here: its only reader, `dpa` (`src/print.c:2926-2933`), has no call site in the tree. |
| The `[gc]` `ASYNC_DEBUG` site is in the GC callback | **Confirmed** — `src/async-scheduler.c:861` inside `async_scheduler_mark_gcpros` (`:821`), called from `src/gc.c:1348` inside `gc_mark_root_set` (`:1267`), called from `garbage_collect_1` (`:1419`) with `gc_in_progress = 1` (`:1230`). |
| `src/font-mgr.c:1433` wishes for "the generic debug facility" | **Confirmed** — the comment reads "#### I know, but the right fix is use the generic debug facility." |

One correction to the prior memos' framing, for the record: the memo
`docs/research/xemacs-verbosity-controls.md` §3.2 says "there is no
`*Messages*` buffer in XEmacs core" — correct — but a reader could take its
§3.2 title ("`message` and `*Messages*` routing") to imply the GNU name is
live. It is not; the buffer is ` *Message-Log*` (leading space).

## 5. Access notes and caveats

- **XEmacs side.** All claims were read directly from this tree at
  `f62eefdd7`; file:line citations above are exact for that commit.
- **GNU Emacs side.** Sources: the `emacs-mirror/emacs` GitHub mirror
  (<https://github.com/emacs-mirror/emacs>), `etc/NEWS.19`/`24`/`25`/`26`/
  `27`/`28`/`29`/`30`/`31`, `etc/NEWS` (32), `etc/HISTORY`,
  `src/xdisp.c`, `src/print.c`, `src/dbusbind.c`, `src/dispnew.c`,
  `src/ccl.c`, `lisp/simple.el`, `doc/lispref/display.texi`,
  `doc/lispref/os.texi`, `doc/lispref/debugging.texi`,
  `doc/emacs/cmdargs.texi`, and the GNU Emacs manual pages at
  <https://www.gnu.org/software/emacs/manual/html_node/elisp/Logging-Messages.html>,
  `…/elisp/Batch-Mode.html`, `…/elisp/Output-Streams.html`,
  `…/elisp/Invoking-the-Debugger.html`.
- **Fetch caveat.** `git.savannah.gnu.org/cgit/...` returned HTTP 502 from
  this environment and a release-tarball download from `ftp.gnu.org` was
  impractically slow, so upstream source was read via the GitHub mirror
  `emacs-mirror/emacs` (branch `master`, plus release tags `emacs-19.29`…,
  `emacs-24.5`, `emacs-25.3`, `emacs-26.1`, `emacs-27.1`, `emacs-28.1`,
  `emacs-30.1` for the version comparison) and the manual via gnu.org.
  Release dates come from the mirror's `etc/HISTORY`.
- **Mirror anomaly, disclosed.** In this mirror, `lisp/process.el`,
  `lisp/async.el` and `lisp/term/tty.el` are absent from `master` and from
  the 26–30 release branches, which does not match those releases as
  generally known; `make-process` / `get-process` are C primitives in
  `src/process.c` on `master` and on `emacs-30`. No load-bearing claim in
  this memo depends on those three files: the `*stderr*` finding rests on a
  whole-tree code search for the literal `"*stderr*"` plus a grep of every
  `etc/NEWS*` file, and the `*Messages*` / `*Backtrace*` findings rest on
  `src/xdisp.c`, `lisp/simple.el`, `lisp/emacs-lisp/debug.el` and the NEWS
  files. Re-cite the `process.el` / `async.el` details against
  `git.savannah.gnu.org/cgit/emacs.git/plain/lisp/process.el` or a release
  tarball if they are ever needed.

## 6. Verdict and recommendation

**Verdict: SUPPORT.** The primary-source research supports the map's settled
direction ("Enabled logs stay on stderr; no Lisp-visible log buffer", issue
#248). It does not contradict it, and the only middle path it surfaces
(stderr + optional capture to a *file*, via upstream's
`redirect-debugging-output` shape) is a cheaper variant of the same
conclusion, not an argument for a buffer.

Reasoning, in order of weight:

1. **XEmacs's own precedent is uniformly stderr + a default-off runtime
   flag.** Twelve `debug-*` variables, every one writing to stderr (two
   exceptions write to stdout; one sets a symbol; one is not a log) —
   §1.4. A new subsystem log that writes to a buffer would be the only
   debug log in the tree with a buffer sink.
2. **Neither editor has the mechanism to follow.** XEmacs has no debug log
   buffer at all (§1.3, §1.7); GNU Emacs has no `*stderr*` buffer at all
   (§2.2), and its `*Messages*` and `*Backtrace*` are a message log and a
   stack view (§2.1, §2.3). "Follow the precedent" is therefore not
   available as an argument for a buffer.
3. **Upstream's compile-gated debug pattern also lands on stderr / message,
   not on a dedicated buffer.** The one close analogue, `DBUS_DEBUG` +
   `dbus-debug` (`src/dbusbind.c:104-130`, `:2171-2180`), emits via
   `message`; upstream's out-of-band diagnostic convention throughout is
   stderr (`external-debugging-output` `src/print.c:927-934`; batch `message`
   and error backtrace `doc/emacs/cmdargs.texi:271`, `etc/NEWS.28:2884-2887`).
4. **A buffer sink is materially harder in XEmacs than it looks**, because
   one of the log's call sites is inside the GC marking phase
   (`src/async-scheduler.c:861` → `src/gc.c:1348`), where allocating Lisp
   objects is forbidden (`src/gc.c:1044-1047`; crash precedent
   `src/alloc.c:3407-3412`), and the event-loop sites forbid running Lisp
   either. A buffer sink would need a GC-deferred queue, a GC-safe
   low-level insertion path, a new buffer lifecycle, and a new batch story
   — a new facility, in a codebase with no precedent for one, in a
   direction the map has already excluded as out of scope.

**Recommendation for ticket #251 (sink only):**

- **Sink: stderr**, via `stderr_out` — the same primitive `ASYNC_DEBUG` and
  `EVENT_DEBUG` already use (`src/async-scheduler.c:22`,
  `src/event-stream.c:301`). A concrete sketch of what the opt-in would
  look like *in sink terms only*: keep the `#ifdef DEBUG_XEMACS` compile
  gate; add a plain C runtime flag checked before the `stderr_out` call;
  write to stderr and nowhere else; expose the flag to Lisp only if desired
  (a `DEFVAR_INT`/`DEFVAR_BOOL` under the same `#ifdef`), so that the
  `(boundp ...)` convention used by the existing `debug-*` variables is
  preserved. `debug_out` would be the alternative if the alternate C array
  were wanted, but it is not Lisp-visible and its only reader is dead
  (`src/print.c:2926`), so plain `stderr_out` is the cleaner sink.
- **Trade-off named.** The cost of the stderr sink is that the log is
  *outside* the editor: not scrollable, not searchable, not attachable to a
  bug report without a shell redirect. The cost of the buffer sink is a new
  user-visible facility, a GC-safety redesign of the `[gc]` call site, a new
  buffer lifecycle, a new batch story, and departure from a direction the
  map has already settled — in exchange for scrollability that
  `redirect-debugging-output` (or a plain `2>file`) already provides at a
  fraction of the cost. Given that the purpose of this opt-in is a
  developer-facing subsystem trace whose consumers are already at a shell
  prompt, the stderr sink is the right trade.
- **If the map wants the middle path later**, the upstream-shaped way to do
  it is a stderr-to-file redirect for the whole debug stream, not a buffer.

## Open questions

- Whether XEmacs should eventually grow a *generic* debug facility (the
  wish recorded at `src/font-mgr.c:1433`) is a real, separate question. This
  memo does not settle it, and it should not be settled as a side effect of
  the #251 sink decision. If it is taken up, the natural shape — borrowed
  from upstream's `messages-buffer-name` (`src/xdisp.c:38642-38648`) — is a
  *sink-name variable* rather than a dedicated buffer, so that the sink can
  be redirected without adding a new buffer to the user's session.
- The upstream `lisp/process.el` / `lisp/async.el` mirror anomaly (§5) was
  not resolved; no conclusion here depends on it, but any future claim about
  upstream `process.el` or `async.el` should be re-cited against savannah or
  a release tarball.
- Whether upstream has *any* facility that would satisfy the words "debug
  log buffer" that is not in the Emacs core (e.g. in a package) was not
  exhaustively searched; the core-tree search found none, and packages
  outside the core were not audited.
