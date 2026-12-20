# Interactive stderr emissions inventory

Research for wayfinder ticket [#249](https://github.com/fktpp2022/xemacs-git/issues/249)
("Inventory interactive stderr emissions"), at HEAD `7708d57c6` (`xemacs-cmake`).

Question: which `stderr` / `stderr_out` writes can appear during normal
interactive XEmacs operation (TTY, X11/GTK, macOS bundle, Windows) after
startup — which are compile-time debug logs, which are `DEBUG_XEMACS`-gated,
which are unconditional non-fatal warnings, and which are fatal/error or
user-requested paths?

Scope: writes to file descriptor 2 / `stderr` / `stderr_out` (including
`debug_out`, `debug_print`, `external-debugging-output` and `fprintf(stderr)`
equivalents) from `src/`, `lisp/`, `modules/` and `lwlib/`. Build-time and
`lib-src/` standalone utilities are noted only where a path could be confused
with the interactive editor; the `etags`, `hexl`, `movemail`, `gnuserv` and
similar `lib-src` programs have their own stderr output and are not part of
the interactive binary. Batch mode is included where it is explicitly
user-requested or is the batch counterpart of an interactive path.

Line references are to this tree unless a generated file is named explicitly.

## Reference build and reachability baseline

The reference "default macOS/TTY build" is the existing `build/` tree:

| Fact | Evidence |
|---|---|
| CMake `XEMACS_WITH_DEBUG` defaults ON | `cmake/XEmacsOptions.cmake:60`; `build/CMakeCache.txt` has `XEMACS_WITH_DEBUG:BOOL=ON` |
| `DEBUG_XEMACS` is defined when that option is ON | `cmake/XEmacsConfigure.cmake:434-436`; `build/src/config.h:248` (`#define DEBUG_XEMACS 1`) |
| TTY support present | `build/src/config.h:44` (`HAVE_TTY 1`), `:466` (`HAVE_UNIXOID_EVENT_LOOP`) |
| X11 absent | `build/src/config.h:47` (`/* #undef HAVE_X_WINDOWS */`) — even though the cached option `XEMACS_WITH_X11` is ON, X11 was not detected |
| GTK absent | `build/src/config.h:62-64` (`HAVE_GTK`, `GTK2`, `GTK3` undefined) |
| macOS/window-system GUI absent | no `HAVE_MS_WINDOWS`, no `HAVE_GTK`, no `HAVE_X_WINDOWS`; there are no `.m`/Cocoa sources |
| Xft/TIFF/native sound absent | `build/src/config.h:51-54`, `:204`, `:210` |
| C font-lock compiled | `build/src/config.h:538` (`#define USE_C_FONT_LOCK`) |
| Assertions/error checking compiled | `build/src/config.h:238-239`, `:247` (`USE_ASSERTIONS`, `ERROR_CHECK_BYTE_CODE`, `ERROR_CHECK_TYPES`) |
| `HAVE_GETLOADAVG` / `HAVE_SNPRINTF` | `build/src/config.h:111`, `:157` (the fallback `main` and `snprintf` code is not compiled) |
| Modules built | `XEMACS_WITH_MODULES` ON; `build/lib/base64.so` is built |
| App bundle is packaging only | `cmake/XEmacsCPackAppBundle.cmake` copies the same executable/dump into `XEmacs.app`; no separate runtime stderr path (only a path comment at `src/dumper.c:2779`) |

Runtime spot checks against `build/bin/xemacs` confirm the source reading:

- `build/bin/xemacs --version` writes only stdout; stderr is empty.
- `build/bin/xemacs --help` writes 5308 bytes to stderr and 0 to stdout
  (`lisp/startup.el:264` uses `external-debugging-output`).
- `featurep 'debug-xemacs` is `t`; `debug-on-error` is `nil`; `debug-soe` is
  `nil`; `debug-x-faces`, `debug-emacs-events`, `debug-allocation` and
  `debug-process-io` are `0`; `debug-coding-detection` and
  `debug-issue-ebola-notices` are `nil`.
- `-batch -eval '(message "hi")'` emits `hi` on stderr (plus a newline on
  stdout). `-batch -eval '(let ((stack-trace-on-error t)) (error "boom"))'`
  prints the backtrace on stdout and `xemacs exiting.` on stderr.

The reference build is therefore a **TTY-only binary with `DEBUG_XEMACS`
enabled**. X11, GTK, Windows and XIM/Xft code paths below are compiled out of
it and are listed for the other platforms asked about in the ticket.

### How `stderr_out` routes output

`src/doprnt.c:3440-3481` implements `stderr_out`. Very early (before
`Qexternal_debugging_output` is initialized) it calls
`write_string_to_external_output_va(..., EXT_PRINT_STDERR)`; later it calls
`write_fmt_string_va(Qexternal_debugging_output, ...)`. In
`src/print.c:500-507` printing to `Qexternal_debugging_output` calls
`write_string_to_stdio_stream(stderr, ...)`. Under MS Windows, if there is no
useful stdio handle the output is sent to the console window
(`src/print.c:197-228`, `:221-227`). `stderr_out_lisp` is the Lisp-object
variant (`src/doprnt.c:3507-3518`), and `debug_out`/`debug_print` also include
stderr via `EXT_PRINT_ALL` (`src/print.c:2867-2912`, `:2876`, `:2887`).

`src/lisp.h:5839-5857` defines `EXT_PRINT_STDERR`/`EXT_PRINT_ALL`.
`src/print.c:2558-2600` implements the Lisp primitive
`external-debugging-output` (stderr unless `STDOUT-P` is non-nil); Lisp code
commonly reaches it through `send-string-to-terminal`
(`lisp/subr.el:688`) or `(princ ... 'external-debugging-output)`.

## 1. Compile-time debug logs

### 1.1 Active in the reference default build: `DEBUG_XEMACS`, no runtime toggle

These are the only **recurring** stderr writes reachable in normal interactive
operation in the reference TTY build. They are compiled in because
`DEBUG_XEMACS` is defined, and they have no runtime enable variable.

#### `ASYNC_DEBUG` — `src/async-scheduler.c`

Macro: `src/async-scheduler.c:21-25` (line numbers are from HEAD, not the
dirty main worktree):

```c
#ifdef DEBUG_XEMACS
#define ASYNC_DEBUG(...) stderr_out (__VA_ARGS__)
#else
#define ASYNC_DEBUG(...) ((void)0)
#endif
```

All 12 call sites:

| Line | Message prefix |
|---|---|
| `src/async-scheduler.c:386` | `[coro-spawn] new coro=...` |
| `src/async-scheduler.c:496` | `[coro-yield] coro=... reason=...` |
| `src/async-scheduler.c:603` | `[async-tick] unforbid: forbidden=...` |
| `src/async-scheduler.c:611` | `[async-tick] forbid_start: forbidden=...` |
| `src/async-scheduler.c:624` | `[async-tick] BLOCKED: ...` |
| `src/async-scheduler.c:653` | `[async-tick] Phase 2: checking ... coros` |
| `src/async-scheduler.c:659` | `[async-tick]   coro ... (skip)` |
| `src/async-scheduler.c:663` | `[async-tick]   coro ... RUNNABLE -> running` |
| `src/async-scheduler.c:702` | `[async-tick] coro ... returned, state=...` |
| `src/async-scheduler.c:794` | `[async-wakeup] arming wakeup: ... ms` |
| `src/async-scheduler.c:812` | `[async-timer-cb] tick-from-timer called...` |
| `src/async-scheduler.c:861` | `[gc] coro=... state=...` |

This matches the reported recurring `[async-tick] forbid_start/unforbid`
lines.

#### `EVENT_DEBUG` — `src/event-stream.c`

Macro: `src/event-stream.c:300-304`, same shape as `ASYNC_DEBUG`, also
compiled unconditionally whenever `DEBUG_XEMACS` is defined. All 7 call sites:

| Line | Message prefix |
|---|---|
| `src/event-stream.c:1136` | `[event-wakeup] generate: ...` |
| `src/event-stream.c:1172` | `[event-wakeup] resignal: ...` |
| `src/event-stream.c:1177` | `[event-wakeup]   checking: ...` |
| `src/event-stream.c:1185` | `[event-wakeup]   ERROR: no match found!` |
| `src/event-stream.c:1195` | `[event-wakeup]   found: ...` |
| `src/event-stream.c:2179` | `[next-event] returning: ...` |
| `src/event-stream.c:3244` | `[execute-event] timeout_event: ...` |

This is the source of the recurring `[event-wakeup] generate/resignal` lines.

The plan that introduced the macros is
`docs/superpowers/plans/2026-05-09-conditional-debug-logs.md`; the
`XEMACS_WITH_DEBUG` default is the reason a "default" build gets them. Both
macro families would need a runtime gate (or a change to the default /
compile-out) to be quiet by default.

#### Other `DEBUG_XEMACS`-gated logs with no runtime toggle (other platforms)

- `src/event-Xt.c:3099-3102`: `[Xt-timeout] to_emacs_event: timeout=...
  interval_id=...` in `Xt_timeout_to_emacs_event()`. X11-only, but it is the
  exact analogue of the wakeup logs: any `DEBUG_XEMACS` X11 build prints it on
  timeouts with no toggle.
- `src/ui-gtk.c:470-472` (`import_gtk_type ...`), `:790-795`
  (`Found function ...`), `:865-870` (`Using marshaller ...`), and
  `:357-360` / `:452-455` (`debug_out` for imported GTK flags/enums). GTK-only,
  active in GTK `DEBUG_XEMACS` builds without a runtime variable. (Separately,
  `src/ui-gtk.c:183` is not even `DEBUG_XEMACS`-gated; see §2.)

### 1.2 `DEBUG_XEMACS`-gated, runtime opt-in (default off)

These variables only exist when `DEBUG_XEMACS` is compiled in (except where
noted) and default to 0/nil. They are user-controllable and quiet unless set.

| Flag (Lisp variable) | Default | Definition / output sites | Reachability |
|---|---|---|---|
| `debug-x-faces` | 0 | `src/faces.c:75-98` (`DEBUG_FACES` macro, only defined under `DEBUG_XEMACS`), uses at `src/faces.c:1124,1139,1162,1181,1203`; `DEFVAR_INT` at `:2198-2202` | Reference TTY build (variables are in the dumped image) |
| `debug-soe` | nil | `src/extents.c:405` (declaration), `DEFVAR_BOOL` at `:7360-7365`; guarded writes in `soe_move`/`soe_dump` at `:1020,1024,1030,1034,1037,1039,1054,1056,1064,1072,1088,1090,1098,1106,1130,1149,1237` | Reference TTY build |
| `debug-allocation` | 0 | `src/alloc.c:82-89` declarations; `INCREMENT_CONS_COUNTER`/`NOSEEUM_INCREMENT_CONS_COUNTER` stderr at `:527-560`; `DEFVAR_INT` at `:5813-5824` | Reference TTY build |
| `debug-allocation-backtrace-length` | 2 | `src/alloc.c:89,524,5821-5824`; only consulted when `debug-allocation` is non-zero | Reference TTY build |
| `debug-coding-detection` | nil | `src/file-coding.c:96-115` (`DEBUG_DETECTION`, `debug_out_no_conversion` at `:100-105`), `DEFVAR_BOOL` at `:6506-6511`; uses `:4718-4752,5457` and `DEBUG_DETECTION` at `:4774,5023,5053,5078,5090,5116,5124,5139,5152,5169,5183,5205,5214,5227,5245` | Reference TTY build |
| `debug-issue-ebola-notices` | nil | `src/data.c:75-100` (`eq_with_ebola_notice`), `DEFVAR_BOOL` at `:3891-3908`; `debug-ebola-backtrace-length` default 32 at `:3904-3908` | Reference TTY build |
| `debug-emacs-events` | 0 | `src/event-stream.c:279` variable, `:283-297` `external_debugging_print_event` / `DEBUG_PRINT_EMACS_EVENT`, `DEFVAR_INT` at `:5432-5467`; event sites `:2064,2079,2087,2136,2160,2382,2400,2415,3378` | Reference TTY build |
| `debug-x-events` | 0 | `src/event-Xt.c:104`, uses at `:1984-2020` (XIM status), `:3781-3784` (`describe_event`); `DEFVAR_INT` at `:4082-4089` | X11 only |
| `debug-mswindows-events` | 0 | `src/event-msw.c:168`; uses at `:2535-2538,2568-2571,2656-2659,2764-2772,3227-3275,4643-4975`; `DEFVAR_INT` at `:5013-5022` | Windows only |
| `debug-gtk-fonts` | 0 | `src/fontcolor-gtk.c:49`, uses at `:287,499,524,549,596`; `DEFVAR_INT` at `:726-729` | GTK only |
| `debug-x-fonts` | 0 | `src/fontcolor-x.c:49`, `DEFVAR_INT` at `:1001-1004`; `DEBUG_FONTS1..4`/`DEBUG_FONTS_LISP1..4` macros at `src/fontcolor-xlike-inc.c:35-88` (e.g. `:230`) | X11/Xft only |
| `debug-xft` | 0 (docstring says 1, code sets 0) | `src/font-mgr.c:83,183,1434-1440`; `DEBUG_XFT0..4` macros `src/font-mgr.h:125-142`; uses `src/fontcolor-x.c:228,280,307,313,427` and guarded block `:383-393` | X11/Xft only |

Notes:

- `debug-regexps` (`src/search.c:54-55,4260-4280,4416-4426`, `DEBUG_XEMACS`
  only, default 0) drives regexp debug output, but `src/regex.c:78-80` defines
  `DEBUG` and its `DEBUG_*_PRINT` macros use `printf` (`src/regex.c:1195-1220`
  and following), i.e. **stdout**, not stderr. `debug-searches` only sets a
  Lisp variable (`src/search.c:4257,4410-4414`) and writes nothing.
- The `DEBUG_FACES` / `DEBUG_FONTS` / `DEBUG_XFT` macros are also
  compile-time gated on `DEBUG_XEMACS` or `HAVE_XFT`; with `DEBUG_XEMACS`
  enabled they are merely runtime-gated.

### 1.3 Runtime debug flags that are not `DEBUG_XEMACS`-gated

These are compiled into the reference TTY build regardless of
`DEBUG_XEMACS`, and default off.

| Flag | Default | Sites | Notes |
|---|---|---|---|
| `debug-process-io` | 0 | `src/process.c:164`, `if (debug_process_io)` at `:1204-1207` and `:1303-1310`; `DEFVAR_INT` at `:2792-2795` | User-settable Lisp variable. Prints `Read: ...` / `Writing: ...` to stderr for process I/O. |
| `font_lock_debug` | 0 | `src/font-lock.c:118`; guarded writes at `:167,178,190,199,207,217,224,284,293,303,311,353,361,373` | Compiled in the reference build (`USE_C_FONT_LOCK` at `config.h:538`). **No `DEFVAR`/Lisp variable was found**; only settable from a debugger. |
| `debug_string_purity` | 0 | `src/alloc.c:5186-5209` (`debug_string_purity_print` at `:5192-5207`); `if (debug)` in `sweep_strings` at `:5214-5221` | Static local, debugger-only; inside an `#if 1 /* Hack to debug missing purecopy's */` block. |
| `testing_mule` | 0 | `src/lread.c:316-323` in `readchar`, `src/lread.c:365-369` (`fprintf(stderr, ...)` in `unreadchar`) | Static local, debugger-only; inside `#ifdef DEBUG_XEMACS`. |

### 1.4 Compile-time debug macros with no build-system definition (dead by default)

A repository-wide search of `cmake/`, `configure.ac`, and generated
`build/src/config.h` found **no definition** of any of the following; their
bodies compile out unless a developer adds `-D...` manually:

- `DEBUG_WIDGETS`: `src/glyphs-widget.c:71,866-877`; `src/glyphs.c:4517,4743,4772`;
  `src/gutter.c:626-627`; `src/glyphs-x.c:401`; `src/glyphs-msw.c:1758`
- `DEBUG_WIDGET_OUTPUT`: `src/glyphs-widget.c:410-411,1148,1223,1423,1446`;
  `src/glyphs-msw.c:2674-2676,2717-2719,2892-2894`
- `DEBUG_GUTTERS`: `src/gutter.c:396-397`
- `DEBUG_GC_CACHE`: `src/gccache-x.c:227-228,283-284,298-299,343-344`
  (X11 only; also interacts with `DEBUG_XEMACS` at `:298-300,343-345`)
- `DEBUG_XIM`: `src/input-method-xlib.c:423,468,618,707-708` (X11/XIM only)
- `DEBUG_XEMACS`-gated but developer/debugger-only helpers:
  - `src/extents.c:1008-1042` `soe_dump` (called only under `debug_soe`)
  - `src/window.c:5625-5633` `debug_print_window` (debugger-only)
  - `src/gccache-x.c:365-435` `describe_gc_cache` (called under `DEBUG_GC_CACHE`)
  - `src/input-method-xlib.c:838-1064` `describe_XIM` / `describe_XIC` /
    `describe_XFontSet` / `describe_XIMStyle` / `describe_XIMStyles`
    (X11 + XIM; exported in `src/console-x.h:190-194` for developer use; no
    internal callers found)
  - `src/gc.c:448-580` KKCC detailed backtrace (only after GC errors)
  - `src/emacs.c:4364-4366` provides the `debug-xemacs` feature;
    `lisp/loadup.el:39-45` and `lisp/startup.el:531-533` use it on errors

Dead `#if 0` / comment blocks (not emitted by any build):

- `src/select-x.c:499,520,570,586,827,845,1070,1107,1137,1145,1150` (all
  `#if 0`)
- `src/ui-gtk.c:1758-1821` (`#if 0` value dump)
- `src/event-Xt.c:3149` (`#if 0`), `src/event-gtk.c:708,1131-1134,1660`
  (`#if 0`)
- `src/device-x.c:1217` (`#if 0`), `src/menubar-x.c:1009-1011`
  (`LWLIB_MENUBARS_LUCID` + `#if 0`), `src/scrollbar-msw.c:151,377,386`
  (`#if 0`/comments), `src/extents.c:2732-2735` (comments),
  `src/glyphs-gtk.c:747,2356` (comments)
- `src/emacs.c:1235` (`#if 0` alternate `-t` message)
- `src/event-msw.c:2442-2456,2503` (`#if 0` or comments)
- `src/input-method-xlib.c:1083-1086,1115-1127` (`#if 0`)
- `src/alloca.c:421,442` (CRAY-only; not macOS), `src/glyphs-eimage.c:1308`
  (`HAVE_TIFF` undefined in reference build), `src/dumper.c:2581`
  (`!HAVE_SNPRINTF`), `src/linuxplay.c:245` (`LINUXPLAYSTANDALONE`),
  `src/termcap.c:65` (`#ifndef emacs`; not in CMake sources), `src/getloadavg.c:653`
  (`#ifdef TEST` `main`; `HAVE_GETLOADAVG` is defined), `src/extw-Xt.c:96`
  (`#ifndef emacs`; external-widget utility not in the reference build)
- `src/native-gtk-toolbar.c:199` ("We should draw toolbars") is not listed in
  `src/CMakeLists.txt` source lists (the built GTK file is `toolbar-gtk.c`).

## 2. Unconditional / conditionally reached non-fatal warnings and diagnostics

These paths do not require a debug flag. In the reference TTY build, none of
them fires during ordinary successful operation; they are error/edge paths,
startup diagnostics, or explicit option output. Each is listed with the
condition that reaches it.

### Reference build (TTY)

| Location | Text | Trigger / reachability |
|---|---|---|
| `src/redisplay-tty.c:541` | `Not yet.\n` | `tty_clear_frame()` when the terminal terminfo has no `clr_frame` capability (the `#else` of `#ifdef NOT_SURE`). Reference TTY build, but only on terminals lacking clear-screen; non-fatal. |
| `src/event-unixoid.c:384` | `xemacs: select failed: errno = %d\n` | `event_unixoid` select loop when `select()` fails with `errno != EINTR`. Non-fatal (returns 0), but only on OS/select failure. Reference TTY build. |
| `src/buffer.c:2849` | `` `getcwd' failed: ... changing default directory to ... `` | `init_initial_directory()` when `PWD` is not accurate and `getcwd()` fails. Startup warning; reference TTY build. |
| `src/minibuf.c:843` | `\n` | `clear_echo_area_internal()` when Lisp `clear-message` is not `fboundp` (very early or broken Lisp load). Reference TTY build. |
| `src/minibuf.c:913` | (echo-area text) via `write_string_1(Qexternal_debugging_output, ...)` | `echo_area_append()` when Lisp `append-message` is not `fboundp`. Normally Lisp is loaded, so not reached in normal interactive use. Reference TTY build. |
| `lisp/startup.el:1537-1547` | `\nWARNING:\nCouldn't find an obvious default for the root of the XEmacs hierarchy.` | `startup-setup-paths-missing-emacs-roots-warning()`, called from `startup.el:1568` when `emacs-roots` is null. Startup; normal installs do not hit it. |
| `lisp/startup.el:1661-1687` | `\nWARNING:\nCouldn't find obvious defaults for: ...` | `startup-setup-paths-warning()`, when `lisp-directory`/`exec-directory`/`data-directory`/`doc-directory`/`load-path` are missing. Startup; normal installs do not hit it. |
| `modules/base64/base64.c:334` | `fprintf (stderr, "%d\n", bits)` | Unconditional inside `Fbase64_decode` (`DEFUN "base64-decode"` at `:205`) for every decoded character. `base64.so` is built in the reference tree; only reached if the module is loaded and `base64-decode` called. |

`src/redisplay.c:10046,10053,10061` are startup fatal paths (not warnings) and
are listed in §3. `src/emacs.c:1237`, `lisp/startup.el:264`, `:1498-1535` are
user-requested; see §4.

### X11 / Xft / Motif

| Location | Text | Notes |
|---|---|---|
| `src/device-x.c:860-862` | `Invalid Depth specification in %s... ignoring...` | User `.emacsVisual` resource has invalid depth. X11. |
| `src/device-x.c:872-874` | `Can't match the requested visual %s... using defaults` | X11 resource; non-fatal. |
| `src/device-x.c:880-882` | `Invalid Visual specification in %s... ignoring.` | X11 resource; non-fatal. |
| `src/device-x.c:1306-1313` | `Fatal I/O Error ...` | X11 display connection loss with no other frame; fatal. |
| `src/redisplay-x.c:86-88` | `Help! x_get_gc got a bogus fg value! fg = ` + `debug_print(fg)` | Unexpected non-color foreground value in `x_get_gc`; non-fatal workaround. X11. |
| `src/fontcolor-xlike-inc.c:333` | `Failed fontconfig initialization` | `XEMACS_USE_XFT` (X11/Xft); returns nil, non-fatal. |
| `src/fontcolor-xlike-inc.c:551-553` | `Cannot find a font for ASCII, deleting device on %s` | `!HAVE_GTK` (X11) when fontconfig cannot find an ASCII font; deletes device. |
| `src/input-method-motif.c:94` | `Can't get fontset resource for Input Method` | Motif only; returns after warning. |
| `src/font-mgr.c:183` | `debug_xft` block | Runtime-gated by `debug-xft`; default 0. |
| `src/fontcolor-x.c:383-393` | font dimensions / initialized font | Runtime-gated by `debug_xft > 0`; default 0. |

### GTK

| Location | Text | Notes |
|---|---|---|
| `src/frame-gtk.c:686-687` | `debug_out ("frame size allocation  %d %d\n", ...)` | **Unconditional** in `size_allocate_cb` (no `DEBUG_XEMACS`, no runtime flag). Every GTK frame allocation/resize emits to stderr. |
| `src/frame-gtk.c:708,715` | `debug_out ("frame size request  %d %d\n", ...)` | **Unconditional** in `size_request_cb`; emitted twice per request. |
| `src/ui-gtk.c:183` | `import_gtk_object_internal %s\n` | **Unconditional** in `import_gtk_object_internal`; every GType object import. |
| `src/ui-gtk.c:603-604` | `type_to_marshaller type %s, fundamental %s` | Unknown GType in marshaller selection; followed by fallback. |
| `src/ui-gtk.c:1915-1917` | `Do not know how to convert ``%s'' to lisp!\n` | Unknown GType in GTK-to-Lisp conversion; followed by `ABORT()` (fatal). |
| `src/ui-gtk.c:2134-2135` | `Don't know how to convert to boxed!` | Unknown boxed type in Lisp-to-GValue conversion; sets null boxed value (non-fatal). |
| `src/ui-gtk.c:2184-2187` | `Do not know how to convert ``%s'' %d from lisp!\n` | Only under `#ifdef JSPARKES`; followed by `ABORT()`. |
| `src/frame-gtk.c:1176` | `POINTER_IMAGE_INSTANCEP (f->pointer) failed!` | Bad pointer image instance; non-fatal warning. |
| `src/event-gtk.c:306-307` | `Unknown scroll direction %d` | Unknown GDK scroll direction; non-fatal. |
| `src/event-gtk.c:1525-1526` | `Got a %s event for a non-XEmacs widget` | Event delivered to non-XEmacs widget; returns FALSE. |
| `src/event-gtk.c:1610-1611` | `Ignoring event... (%s)` | Magic event ignored; non-fatal. |
| `src/native-gtk-toolbar.c:199` | `We should draw toolbars` | Stub; file is not in `src/CMakeLists.txt` (`toolbar-gtk.c` is used instead), so not built. |

`src/ui-gtk.c:357-360,452-455,470-472,485-486,790-795,865-870` are
`DEBUG_XEMACS`-gated (see §1.1); `:1758-1821` is `#if 0`.

### Windows

| Location | Text | Notes |
|---|---|---|
| `src/win32.c:288-289` | `last error during %s is %d: %s\n` | `mswindows_output_last_error()`, called from `src/glyphs-msw.c:1899,1957,1991` after mapping/unmapping/resizing errors. Windows only. |
| `src/event-msw.c` | all debug sites | `DEBUG_XEMACS` + `debug-mswindows-events` (default 0); see §1.2. |

### X11 `lwlib` widget library

`lwlib` is only added to the build when `HAVE_X_WINDOWS`
(`CMakeLists.txt:188-190`), so it is absent from the reference TTY build. It
has its own direct `fprintf(stderr, ...)` writes:

- Unconditional failures/warnings:
  - `lwlib/lwlib.c:927-928` — `No creation function for widget type %s` then `abort()`
  - `lwlib/lwlib-colors.c:100-101` — `x_allocate_nearest_color: bad visual` (then fallback)
  - `lwlib/lwlib-fonts.c:104-105` — `Unable to find any usable XFT font, even the defaults!` then `abort()`
  - `lwlib/xlwtabs.c:913` — `Urk! label is resizable!`
  - `lwlib/xlwtabs.c:955-960` — throttled `ridiculous %s request #%d: %d > %d` (emits on powers of two)
  - `lwlib/xlwgauge.c:611` — `Gauge failed to get selection, try again` (non-fatal retry)
- Debug output gated by file-local counters:
  - `lwlib/xlwtabs.c:430` `debug_tabs = 0`; uses at `:1089,1614,1640,1708,1720,1728,1740,1992,1995,2063,2067,2075,2098,2125`
  - `lwlib/lwlib-colors.c:34` `debug_colors = 1`; `>1` uses at `:62-63,68-69`
  - `lwlib/lwlib-Xaw.c:779` `debug_gauge = 0`; `lwlib-Xaw.c:782-825` helper called only when `debug_gauge > 0` (`:861-864`)
  - `lwlib/xlwscrollbar.c:90` `#define DBUG(x)` empty; `:1049,1343,1366` compile to nothing
  - `lwlib/xlwmenu.c:3114-3116` is inside `#if 0`

## 3. Fatal / error paths

These are stderr writes on unrecoverable or serious error paths. They are not
normal-operation output, but they explain expected stderr on startup failure,
crash, assertion failure, or OS error.

### Reference TTY build

| Location | Text / behavior |
|---|---|
| `src/print.c:365-373` | `fatal()` writes `\nXEmacs: fatal error: ` + formatted message + `\n` and `exit(1)`. Reached by all `fatal()` callers (startup/configuration/resource failures). |
| `src/emacs.c:3225-3227`, `:3228-3295` (`shut_down_emacs`, defined at `:3184`, ends `:3304`) | Crash report on fatal signal: `\nFatal error.\n` or `\nFatal error (%d).\n`, auto-save / bug-report text, and the `gdb ... core` command built at `:3268-3280` (`which %s`, `%s/%s`, `%s%s` at `:3273,3275,3277`). |
| `src/emacs.c:3408-3410` (`guts_of_fatal_error_signal`, defined at `:3390`) | `WARNING: Unable to auto-save your files properly.` when fatal-error handling recurses (auto-save already failed). |
| `src/emacs.c:3423-3424` | `\nLisp backtrace follows:\n\n` followed by `debug_backtrace()` during fatal error handling. |
| `src/emacs.c:3585-3591` (`assert_failed`, defined at `:3560`) | Recursive assertion failure: two direct `fprintf(stderr, ...)` calls (`Fatal error: recursive assertion failure...` and `Original assertion failure...`). `fprintf` is used deliberately to avoid recursive `stderr_out` failure. |
| `src/emacs.c:3599-3600` | `\nFatal error: assertion failed, file %s, line %d, %s\n` (normal assertion failure). Enabled in reference build by `USE_ASSERTIONS`. |
| `src/cmdloop.c:133-137` (`Freally_early_error_handler`, defined at `:114`) | `*** Error in XEmacs initialization`, printed Lisp object, `*** Backtrace`, `Fbacktrace`, `*** Killing XEmacs`. |
| `src/cmdloop.c:158` | `XEmacs exiting to debugger.` — only when `DEBUG_XEMACS` and `Vdebug_on_error` non-nil (startup failures). |
| `lisp/startup.el:484-533` (`early-error-handler`) | Dumps `*Warnings*`, prints `Initialization error` + error + directories + backtrace to `external-debugging-output`; in a `DEBUG_XEMACS` build (`featurep 'debug-xemacs` at `:531`) also prints `XEmacs exiting to debugger.` and calls `force-debugging-signal`. |
| `src/eval.c:2629-2630` | `Error before initialization is complete!` followed by `ABORT()`. |
| `src/bytecode.c:162-163` | `Internal error! NULL pointer in opcode_name_table, opcode %d` during bytecode assertion reporting (`assert_failed_with_remembered_ops`); compiled in reference because `ERROR_CHECK_BYTE_CODE` is defined. |
| `src/redisplay.c:10046-10047` (inside `HAVE_TTY`) | `XEmacs: standard input is not a tty` then `exit(1)`; startup when no display and stdin is not a tty. |
| `src/redisplay.c:10053-10054` (inside `HAVE_TTY`) | `Please set the environment variable TERM; see tset(1).` then `exit(1)`; startup. |
| `src/redisplay.c:10061-10063` (`#else` no `HAVE_TTY`) | `XEmacs: Cannot open display.` + `Please set the environmental variable DISPLAY...`; not compiled in reference (`HAVE_TTY` is defined). |
| `src/console.c:685-687` | `  Autosaving and exiting...` then `Fkill_emacs(70)` when deleting a frame on I/O error (`from_io_error`). |
| `src/event-unixoid.c:479-482` | `perror("XEmacs: can't open pipe")` then `exit(-1)` at event-loop init failure. |
| `src/process-unix.c:862-863` | `Error while setting up child: %s` then `_exit(1)` in a forked child when relocating stdio fds fails. |
| `src/process-unix.c:1231` | `perror("create_process/tcsetattr LDISC1 failed\\n")` — guarded by `HAVE_TERMIOS` + `LDISC1`; `LDISC1` is not defined in the reference `config.h`, so not compiled. |
| `src/gc.c:201,338,647,674,957,993-994` | Internal GC/KKCC errors: `Unsupported count type`, `Unsupported dump type`, `stack init/realloc failed`, `Unsupported description type`, `KKCC: Invalid mark_object call...`; each follows with `ABORT()`. Reference build compiles all. |
| `src/gc.c:448-498,580` | `DEBUG_XEMACS` additional KKCC backtrace detail after GC errors (not a normal path). |
| `src/dumper.c:658-696,992-993,2226-2228` | Dump/undump diagnostics and `ABORT()`: `pdump backtrace`, `Unsupported dump type`, `Backtrace overflow`, `Undumpable object type`, `Undumpable types list`. Build/dump-time (`dump-emacs`) or portable-dump error paths, not normal interactive startup. |
| `lisp/cmdloop.el:176-178` | Batch `command-error`: `(message "\n%s exiting.\n" emacs-program-name)`; via stream `message` this goes to stderr (`console-stream.c:76`), then `kill-emacs -1`. Verified with `build/bin/xemacs -batch`. |
| `lisp/ellcc.el:142-197` | Module compiler helper: `fatal` and process-failure paths write to `external-debugging-output` (stderr) in batch. Development/build tooling, not normal interactive editing. |
| `lisp/ellcc.el:185-197` | Process stderr filter forwards subprocess stderr to `external-debugging-output`; only when using `ellcc` module build/exec workflow. |

### X11 / GTK / Windows fatal and error paths

| Location | Notes |
|---|---|
| `src/device-x.c:1306-1313` | Fatal X I/O error report (X11). |
| `src/ui-gtk.c:1915-1917` | Unknown GType conversion; `ABORT()` (GTK). |
| `src/ui-gtk.c:2184-2187` | `#ifdef JSPARKES`; unknown conversion; `ABORT()` (GTK). |
| `src/emacs.c:2834-2836` | `WIN32_ANY`: `Win32 system without native Unicode, no longer supported.` then `exit(1)`. |
| `lwlib/lwlib.c:927-928`; `lwlib/lwlib-fonts.c:104-105` | X11 `lwlib` messages followed by `abort()`. |
| `src/input-method-motif.c:94` | Motif warning; returns (not fatal). |
| `src/frame-gtk.c:1176` | GTK bad pointer instance warning (not fatal). |

## 4. Explicit user-requested output

| Location | Behavior | Stream / verification |
|---|---|---|
| `lisp/startup.el:262-...` (`command-line-do-help`) | `-help`/`--help` usage text; binds `standard-output` to `external-debugging-output` (`:264`). | **stderr**. Verified: 5308 bytes stderr, 0 stdout. User requested (and `--help` also sets `noninteractive` at `src/emacs.c:1171-1172`). |
| `lisp/startup.el:472-475` (`command-line-do-version`) | `-version`/`--version`/`-V`; uses `princ` with default output. | **stdout** (verified: stderr empty). |
| `src/emacs.c:1237` | `Using %s` for `-t <device>`; `#if 0` alternate at `:1235`. | stderr; emitted whenever the explicit `-t` option is used, before display setup. |
| `lisp/startup.el:1498-1535,1557-1575` (`-debug-paths` / `EMACSDEBUGPATHS`) | Prints path-debug dump and individually marked variables to `external-debugging-output`. | stderr; only when `-debug-paths` or `EMACSDEBUGPATHS` is set. |
| `lisp/simple.el:4956-4978` (`debug-print`) | Interactive helper; binds `standard-output` to `external-debugging-output`. | stderr; user/code invoked. |
| `lisp/simple.el:4980-4984` (`debug-backtrace`) | Calls `(backtrace nil t)` into `external-debugging-output`. | stderr; user/code invoked. |
| `src/print.c:2558-2600` (`external-debugging-output`) and `lisp/subr.el:688` (`send-string-to-terminal`) | Direct `write_string_to_stdio_stream(stderr, ...)` unless `STDOUT-P` non-nil; on Windows uses console window when needed. | stderr by default; explicit Lisp call. |
| Batch messages (`lisp/simple.el:4618-4633` `message` → `display-message` → stream console) | Under `-batch`, the stream console has `err = stderr` (`src/console-stream.c:76`) and `send-string-to-terminal` defaults to stderr; verified `-batch -eval '(message "hi")'` writes `hi` to stderr. | stderr in batch; interactive TTY uses the TTY/echo area, not stderr. |
| Batch errors (`lisp/cmdloop.el:145-179` `command-error`) | `(display-error error-object t)` printed the error object on **stdout** in the reference test, then `(message "\n%s exiting.\n" ...)` printed on **stderr**. `stack-trace-on-error` in batch printed the backtrace on **stdout** (via `Fbacktrace(nil, Qt)` → `canonicalize_printcharfun(nil)` → `standard-output`) despite the comment at `src/eval.c:788,827` saying "we want this going to stderr". | Verified on `build/bin/xemacs`; note the comment/source mismatch. |
| `lisp/loadup.el:108-110` | `Using load-path %s` / `Using module-load-path %s` to `external-debugging-output`. | stderr, but only during dump/loadup creation, not normal interactive startup. |

`-debug-init` (`src/emacs.c:2464`, `lisp/startup.el:692,1059-1110`) enters the
interactive Lisp debugger (a `*Backtrace*` buffer), not stderr; only init
errors outside the interactive path go through `early-error-handler` (§3) or
batch `stack-trace-on-error` (above).

## 5. What is *not* a direct stderr writer (common false positives)

- `warn_when_safe()` / `warn_when_safe_lispobj()` (`src/eval.c:7571-7610`)
  queue warnings into `Vpending_warnings`; `display-warning`
  (`lisp/simple.el:4776` onward) logs them to `*Warnings*` / minibuffer, not
  directly to `stderr`. This covers the `sound_perror` macro
  (`src/sound.h:52-62`), `warn_when_safe` calls in `device-x.c`, `event-Xt.c`,
  `glyphs-eimage.c`, `search.c`, etc. Only `early-error-handler` dumps the
  warning buffer to stderr during initialization failure.
- Interactive `message` / echo-area output goes through the selected frame /
  console, not stderr (the stream console is the batch case).
- `src/print.c` `debug_print` / `debug_backtrace` / `debug_short_backtrace`
  (`src/print.c:2842-2993`) do write to `EXT_PRINT_ALL` (stderr + alternate
  buffer + Windows debug output), but are developer/debugger entry points;
  their production callers are off by default or error-only as noted above.
- `src/regex.c` debug macros (`DEBUG_COMPILATION` etc) use `printf`, i.e.
  stdout, not stderr; see §1.2 note.
- `src/termcap.c:65` and `src/extw-Xt.c:96` are guarded by `#ifndef emacs` and
  are not in the CMake target sources; `lib-src/` utilities write their own
  stderr when run as separate programs.

## 6. Bottom line for ticket #249

1. **Reference default macOS/TTY build** (`DEBUG_XEMACS=1`, TTY only): after
   startup, the only recurring default stderr emissions are
   `ASYNC_DEBUG` (`src/async-scheduler.c:21-25` + 12 call sites) and
   `EVENT_DEBUG` (`src/event-stream.c:300-304` + 7 call sites). Both are
   compile-time-gated on `DEBUG_XEMACS` but have **no runtime enable flag**.
   They are the direct cause of the observed `[event-wakeup]` and
   `[async-tick]` noise.
2. All other `DEBUG_XEMACS` debug output in the TTY build is runtime-opt-in
   and default off (`debug-x-faces`, `debug-soe`, `debug-allocation`,
   `debug-coding-detection`, `debug-issue-ebola-notices`, `debug-emacs-events`)
   or debugger-only (`font_lock_debug`, `debug_string_purity`, `testing_mule`).
   `debug-process-io` is compiled even without `DEBUG_XEMACS` and defaults to 0.
3. Reference-build non-debug stderr writes are confined to startup/error/edge
   paths (no tty/TERM, `fatal()`, crash/assert handling, `select` failure,
   `getcwd` failure, missing-clear-capability TTY, child setup failure) and
   user-requested output (`--help` to stderr, `-t`, `-debug-paths`,
   `debug-print`/`external-debugging-output`, batch `message`/exit notice).
4. Other platform builds have additional default-visible paths that the
   reference TTY build does not compile: `event-Xt.c:3099-3102` (X11
   `DEBUG_XEMACS`, no runtime gate), `frame-gtk.c:686,708,715` (GTK
   unconditional `debug_out` on resize), and `ui-gtk.c:183` (GTK unconditional
   type-import log), plus `lwlib` and `event-gtk`/`device-x` warnings.
5. The macOS `.app` bundle adds no separate stderr code path; it packages the
   same configured executable. Any quieting fix at the `ASYNC_DEBUG` /
   `EVENT_DEBUG` macro level covers TTY, X11, GTK, Windows and bundle builds
   consistently, while keeping the existing opt-in variables.
