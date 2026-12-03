# Lexical binding milestone: phase-by-phase implementation spec

Status: accepted in wayfinder [#139](https://github.com/fktpp2022/xemacs-git/issues/139),
strategy recorded in [ADR-0005](../adr/0005-lexical-binding-staged-commitment.md). Feeds
map [#128](https://github.com/fktpp2022/xemacs-git/issues/128) "give XEmacs byte-compiled
lexical binding". Phasing and landing policy decided in
[#137](https://github.com/fktpp2022/xemacs-git/issues/137); the go/no-go rule and its risk
gates in [#138](https://github.com/fktpp2022/xemacs-git/issues/138); the interpreted-path
environment shape in [#144](https://github.com/fktpp2022/xemacs-git/issues/144).

## Success test

The **thirteen** `lisp/` files that already declare the `-*- lexical-binding: t -*-` header —
`tabulated-list.el`, `macroexp.el`, `subr-x.el`, `cl-lib.el`, `bind-key.el`,
`use-package.el`, `use-package-core.el`, `use-package-bind-key.el`,
`use-package-delight.el`, `use-package-diminish.el`, `use-package-ensure.el`,
`use-package-xemacs.el`, `lexbind-dump-demo.el` — plus the upstream packages **`ctable`**,
**`fix-word`** and **`memoize`**, run **stock and byte-compiled**. Nothing is left to
decide before someone writes C.

(The count is thirteen, not the twelve the plan originally said: `lisp/lexbind-dump-demo.el`
carries the header too, added by P1-4. The header counts only on the *first line* — that is
where the byte compiler's `byte-compile-lexbind-cookie-p` and the loader both look — and
`lisp/bytecomp.el` and `lisp/update-elc-2.el` merely *mention* the header in a comment or a
docstring, so a plain `grep -l` over `lisp/*.el` over-counts them.)

Reference implementation (cite, do not merge): branch
[`prototype/lexbind-capture-spike`](https://github.com/fktpp2022/xemacs-git/tree/prototype/lexbind-capture-spike)
([#136](https://github.com/fktpp2022/xemacs-git/issues/136), ~450 insertions across 12
files). Evidence base: `docs/research/lexbind-gnu-semantics.md`,
`docs/research/lexbind-cconv-lift.md`, `docs/research/lexbind-c-surface.md`,
`docs/research/lexbind-reliance-audit.md`, `docs/research/lexical-binding.md` (its
`src/`/`lisp/` line references still check out; read its Correction notice),
`docs/research/lexbind-specpdl-coroutines.md` (still on its throwaway branch; landing it
is a #141 follow-up).

## Subset (the floor, from [#133](https://github.com/fktpp2022/xemacs-git/issues/133))

**Runtime variable capture, including escaping closures, with mutable cells — and nothing
else.** Local function bindings are *not* needed (nothing in the acceptance set calls
`cl-labels`; `bind-key`'s lone `cl-flet` is served by the existing dynamic shim); the
expansion-time environment is empty across the whole set; five of the thirteen headers
declare the feature and need none of it. (The audit counted six, but P3 reverted
`tabulated-list.el` to upstream's closure-based sorter, which needs the feature after all —
see `docs/research/lexbind-reliance-audit.md` for the addendum.) GNU-complete means Tier R
(`docs/research/lexbind-gnu-semantics.md` Bottom line): special-variable exemption via
`defvar`/`defconst`, lexical `let`/arg bindings, escaping closures, mutable capture,
`(eval FORM t)`, `special-variable-p`. P1 ships exactly this, interpreted; P2 adds Tier C
(cconv + VM); Tier M (`&environment`) stays in the fog until a route needs it — the
acceptance set needs none of it.

## P1 — interpreted GNU-complete subset, opt-in per file

One **atomic changeset** ([#144](https://github.com/fktpp2022/xemacs-git/issues/144) Q3):
closures + `macroexpand (&optional ENV)` + `macro-function` env-awareness + ALL
closure-tag consumers, in one PR. Any split recreates the measured half-activation state
([#136](https://github.com/fktpp2022/xemacs-git/issues/136) finding 1: defun-closures
without env-aware macroexpansion corrupt dynamic code — subr-x's `dolist` misresolves,
update-elc bootstrap crashes).

Environment shape — GNU's, not the spike's
([#144](https://github.com/fktpp2022/xemacs-git/issues/144) Q1):
`Vinternal_interpreter_environment` = `(t)` plus `(sym . value)` binding conses; `setq`
mutates the cons cdr (`XSETCDR`); bare symbols are `(defvar foo)` proclamations. Replace
the spike's `(sym . (value . t))` wrapper cells. Closure docstrings: GNU style, inside the
body (Q4). The env is specbound for lexical extents, so coroutines need **zero changes**
([#143](https://github.com/fktpp2022/xemacs-git/issues/143): `specpdl_unwind_range` /
`specpdl_rebind_range` / `specpdl_swap_one` handle a lexical `let` spanning a yield; GC
already marks the entries).

Work items, with touch points (spike diff is the reference for each):

1. **Loader header recognition** — `src/lread.c`: byte-scan the first 512 bytes for
   `lexical-binding: t` (spike patch at `src/lread.c`, +55 lines); specbind
   `internal-interpreter-environment` to `(t)` for the file's extent, behind the
   `load-lexical-files` whitelist. The cookie reader sits near the `;ELC` handling
   (`src/lread.c:700-707`) and the `.elc:.el:` search order (`src/lread.c:566-569`).
2. **`load-lexical-files`** — new user option (default nil) whitelisting file base names;
   documented XEmacs-only deviation ([#144](https://github.com/fktpp2022/xemacs-git/issues/144)
   Q2). P1 whitelist: **all twelve** lexbound files. The three preloaded ones MUST be on
   it before bootstrap can pass (see Fog fact 1 below).
3. **Interpreted closures** — `src/eval.c`: `Ffunction` (`src/eval.c:1305`), `Fdefun`
   (`:1346`), `Fdefmacro` (`:1360`) wrap under an active env → `(closure ENV ARGLIST . BODY)`;
   `funcall_lambda` (`:4466-4509`) gains the Qclosure branch, binding args into fresh cells
   extending the captured env; `Feval` (`:3729`) and `apply`/`funcall` dispatch
   (`Qlambda || Qclosure`) learn the tag. GCPRO the `Flet` varlist once the branch conses
   — the spike's one real segfault, and the exemplar of the allowed bug class.
4. **Lexical `let`/`let*`** — `src/eval.c:1060` (`FletX`) / `:1103` (`Flet`): bind into
   env conses, specbind the env around the body. Special-variable exemption: raw `flags`
   word in `Lisp_Symbol` (was 4 bytes of alignment padding — `src/lisp.h:2846-2902`; zero
   bytes, no dump-format change), set by `Fdefvar`/`Fdefconst`/`defvar_magic`
   (`src/eval.c`, `src/symbols.c`); `special-variable-p` subr; a special `let` specbinds
   dynamically. Never ride the value-cell magic (`docs/research/lexbind-c-surface.md` §3).
5. **Env-aware macroexpansion** — `Fmacroexpand` + `macro-function` thread
   `Vinternal_interpreter_environment` (`src/eval.c`). This is the half the spike missed
   first: `Fmacroexpand` consulted only the shadow alist, so `(macro closure …)` expander
   lookup misresolved (the measured `when` → `(if nil (progn))` failure).
6. **Closure-tag consumers** (all of them, per #144):
   `make-docfile` (the doc snarfer's `not lambda or autoload` case is fatal at dump time —
   spike patched `lisp/make-docfile.el`); documentation/help/Verify-documentation;
   `functionp`/`function_argcount`; printer and `equal` come free with GNU's list shape.
7. **C-zero trap** — `Lisp_Type_Record == 0`, so `CONSP` on an uninitialized
   `DEFVAR_LISP` global faults; every pre-`syms_of_eval` reader needs an explicit zero
   test (spike macro `LEXBIND_ENV_ACTIVE_P`), and `DEFVAR_LISP` does not initialize —
   keep the explicit `= Qnil` convention.
8. **Compile refusal stays** — `lisp/bytecomp.el` errors on a `lexical-binding: t` file
   ("no closure conversion yet") instead of silently dynamic-binding it; unchanged until
   P2. `byte-compile-bound-variables` (`lisp/bytecomp.el:417-420`) stays warning-only.

**Known open root cause, carried not blocking**: macroexpansion *inside a running
coroutine* under an active env misbinds the expander
([#143](https://github.com/fktpp2022/xemacs-git/issues/143) finding 2) — the coroutine
face of half-activation; investigate at P1 acceptance.

### P1 gate checklist (fires [#138](https://github.com/fktpp2022/xemacs-git/issues/138))

- [ ] Full dump green (recipe in #136 resolution: `temacs` + `xemacs` build, remove
      `.dmp`, `loadup.el` dump, image reloads the dumped closures).
- [ ] update-elc bootstrap green (`lisp/update-elc-2.el:53-64`, `:96`).
- [ ] `tests/elpa` fixtures green.
- [ ] `ctest -L gui` probes green (GUI probes: `docs/agents/gui-xemacs-probes.md`).
- [ ] All twelve whitelisted files load and run interpreted from the dumped image,
      including the three dumped ones (macroexp, tabulated-list, use-package-xemacs).
- [ ] Every bug found was in the proven class (GC-protection). **If P1 bootstrap fails
      repeatedly on the same out-of-class bug → trip-wire (i)**: re-decide stay-deferred
      at the P2 gate only.

## P2 — cconv rewrite, compiler env slot, `;ELC` bump

**Decision point: commit to P2 only if P1's gates stayed green**
([#138](https://github.com/fktpp2022/xemacs-git/issues/138)).

Work items:

1. **cconv rewrite against XEmacs's compiler** — a rewrite, not a lift
   ([#131](https://github.com/fktpp2022/xemacs-git/issues/131)): GNU's algorithm, XEmacs's
   shapes. The funnel is `byte-compile-variable-ref` (`lisp/bytecomp.el:3347-3409`),
   emitting `byte-varref`/`byte-varset`/`byte-varbind` (`:958-960`) via dispatch at `:3215`,
   `:4122`, `:4522`, `:4543`; `byte-compile-lambda` (`:2938-3045`) currently hands the
   arglist verbatim to `make-byte-code` with no captured-var analysis; the constants vector
   (`:3046-3074`, `byte-constant-limit` 64 at `:1149-1150`) interleaves vars and constants.
   **Trip-wire (ii): if the rewrite floor exceeds 2× the interpreted floor (~350–450
   lines), re-decide stay-deferred — at the P2 gate only.**
2. **Frame cells, not GNU's stack-as-frame** — XEmacs's value stack is a per-call `alloca`
   with no frame base (`src/bytecode.c:767-838`); keep `specbind`-style binding and carry
   captured cells in the env instead. Arg pre-binding stays off `SPECBIND` only where a
   closure's args need cells (`src/eval.c:3658-3691` for the shape today).
3. **Compiler env slot** — `environment` slot on `Lisp_Compiled_Function`
   (`src/bytecode.h:51-78`, 72 bytes now); one `{ XD_LISP_OBJECT, offsetof … }` row in
   `compiled_function_description` (`src/bytecode.c:2537-2547`) auto-marks and auto-dumps;
   zero `src/dumper.c` edits (`docs/research/lexbind-c-surface.md` §1).
4. **Opcodes** — `Blexref`/`Blexset` in the free gap before `Bconstant`
   (spike: 0270/0271, `src/bytecode-ops.h`, `src/bytecode.c:943-1053` for the dispatch
   neighbourhood); each new opcode needs an operand-size case in `optimize_byte_code` or
   the optimizer mis-aligns the stream (#136 finding 4).
5. **`make-byte-code` env argument** — optional 7th arg; `Fmake_byte_code` arity bump and
   `.elc` reader bound (`src/lread.c` `read_compiled_function`, `src/lread.c:3193-3275`
   region) per the no-backcompat decision — old ≤6-element `#[…]` still load.
6. **`;ELC` bump + full rebuild** — bump `byte-compile-version` (`lisp/bytecomp.el:13`)
   and the cookie check (`src/lread.c:700-707`). Exactly here, the only layout-changing
   phase; the cookie mismatch is the stale-`.elc` guard; no `pdump_header` change
   ([#137](https://github.com/fktpp2022/xemacs-git/issues/137)). Landing checklist
   includes a from-clean-configure rebuild.
7. **Benchmark ticket inside P2, before the `;ELC` bump ships**
   ([#138](https://github.com/fktpp2022/xemacs-git/issues/138) performance clause);
   go-if-within-budget is a P2-gate check, not an upfront rule.
8. **Retire the whitelist** — `load-lexical-files` sunset fires here: once the real
   compiler converts lexbound files, the cookie alone activates (GNU behaviour). Keep the
   variable one release as a no-op alias for diagnostics, then remove.
   ([#144](https://github.com/fktpp2022/xemacs-git/issues/144) Q2 sunset trigger: **cconv
   landing**, not P3.)
9. **Consumer updates** — `compiled_function_equal` (closures over different envs: not
   equal), `print_compiled_function` (`#[…]` readably), `compiled-function-annotation`
   path in `define-function` (`src/symbols.c:342`) still works (env slot orthogonal).

### P2 gate checklist

- [x] P1 gates all stayed green through P2 development (proven bug class only; **repeated
      out-of-class bootstrap failure → trip-wire (i)**).
- [x] Clean-configure rebuild green (from `rm -rf build && cmake …`, not incremental).
- [x] Full dump green on the bumped format; dumped compiled closures survive dump/reload.
- [x] update-elc bootstrap green after the `;ELC` bump — every tree `.elc` rebuilt.
- [x] `tests/elpa` fixtures green, byte-compiled path included.
- [x] `ctest -L gui` probes green.
- [x] Benchmark run and within budget (budget set by the benchmark ticket, against the
      stock dynamic build as baseline). See the **P2 gate verdicts** section below for the
      final numbers, the env-guard hoist, and the benchmark method requirements.
- [x] cconv floor ≤ 2× interpreted floor. **Above it → trip-wire (ii)**.

### P2 gate verdicts

Record of the P2 gate tickets, kept here so the landing does not need GitHub history:

| Ticket | Verdict | Notes |
|---|---|---|
| [#168](https://github.com/fktpp2022/xemacs-git/issues/168) | **Pass** | Precedence review: the env-vs-dynamic precedence (`lexbind_dynamic_shadows_env_p`, innermost binding wins) is sound. |
| [#169](https://github.com/fktpp2022/xemacs-git/issues/169) | **Pass** | Bytecode-stream review: `;ELC` 20→21 bump and the 7-element `#[…]` compiled-function form. |
| [#170](https://github.com/fktpp2022/xemacs-git/issues/170) | **Pass** | Loader/GC review: dump + reload of compiled closures with env slots. |
| [#166](https://github.com/fktpp2022/xemacs-git/issues/166) | **Fixed** | Root cause: a stale `.elc` left in the source tree by an in-source build was deep-copied into the build tree and never recompiled. Fixed by `cmake/CopyLispNoElc.cmake` (copies `lisp/` excluding `*.elc`), wired into `src/CMakeLists.txt`. |
| [#172](https://github.com/fktpp2022/xemacs-git/issues/172) | **Pass** | Clean-configure rebuild (`rm -rf build && cmake …`), not incremental. |
| [#173](https://github.com/fktpp2022/xemacs-git/issues/173) | **Pass after hoist** | P2 VM was materially slower than stock on the dynamic benchmark. The cost was the per-opcode `LEXBIND_ENV_ACTIVE_P()` guard in `execute_optimized_program`. Fixed by hoisting the guard to function entry (cached in a local, refreshed only at the cold env-mutation sites). Numbers below. |
| [#171](https://github.com/fktpp2022/xemacs-git/issues/171) | **Resolved** | Decide #166's disposition: fixed in this landing (see #166 above). |

**#173 benchmark (env-guard hoist).** `tests/lexbind-p2-bench.el`, identical stock-compiled
`.elc` under all three binaries, paired interleaved rounds, medians. Three binaries, all
`XEMACS_WITH_ERROR_CHECKING` identical (ON):

- stock = `origin/xemacs-cmake` Release; base = P2 HEAD; hoist = P2 HEAD + env-guard hoist.

```
stock   arith 0.0476  varref 0.0732  varset 0.0581
base    arith 0.0508  varref 0.0801  varset 0.0669   vs stock: +8.4% / +9.0% / +15.0%
hoist  arith 0.0460  varref 0.0755  varset 0.0574   vs stock: -1.5% / +0.7% / -1.0%
                                             vs base:    varref -7.0% (21/25 faster)
                                                          varset -14.8% (20/25 faster)
```

The hoist lands the P2 VM at stock parity on the dynamic fast path. Regression test:
`tests/automated/lexbind-hoist-tests.el` (env turned on mid-frame by `setq` and by `let` of
the env symbol; a read must see the new env — red on a hoist without refresh sites, green
with them).

**Benchmark method requirements (cost this landing in dead measurements).** Each one,
independently, produced a wrong number here:

1. **Same configure for every binary.** `XEMACS_WITH_ERROR_CHECKING` differs across trees
   (ON in the stock/P2 worktrees, OFF in `build_release`). Comparing an OFF binary against
   an ON binary reads as a 3× "speedup" that is purely the error-check instrumentation.
2. **Every binary must carry a fresh dump.** `make xemacs` relinks but does **not** regenerate
   `xemacs.dmp`; a stale dump loaded by a changed VM crashes with SIGSEGV in `print_charset`,
   which reads as a code bug. Rebuild with `make build-all`.
3. **A derivative build tree must build its own source.** Copying a configured tree with
   `cp -a` preserves CMake's absolute-path references, so the copy's `make` recompiles the
   *original* tree's source and the variant never lands — producing bit-identical binaries
   that all "pass" regardless of the edit.

**A pre-existing build tree can carry a stale compiler (#166 class), and no rebuild fixes
it.** `build_release/` was configured before the #166 compiler fix landed; its
`lisp/bytecomp.elc` predates the fix by a minute yet is newer than its `.el`, so `make`
never recompiles it, and the dumped/preloaded `bytecomp` stays the buggy version. Symptom:
`use-package-tests` aborts with `Blexref cell is not a cons`, and the two-capture probe
`(let ((a 1) (b 2)) (lambda () (list b a)))` yields `env=nil` instead of `env=[(1) (2)]`.
The hoist is innocent here — baseline and hoist fail identically in that tree. Verify with a
**fresh clean build tree** (a new out-of-tree directory, not `make` in the old one): the
clean tree passes `use-package-tests` 60/60 and the probe returns `env=[(1) (2)]`. Do not
trust a long-lived build directory across a compiler fix; rebuild from scratch or use a new
build dir. (`build_clean/` is that fresh tree.)

## P3 — acceptance-set conversion + vendor enablement

**Decision point: commit to P3 only if P2's gates stayed green.**

Work items:

1. **MELPA fixtures** — `ctable`, `fix-word`, `memoize` run stock and byte-compiled
   (`tests/automated/elpa-tests.el`; upstream pins in
   `docs/research/lexbind-reliance-audit.md`: ctable @ `48b7374`, fix-word @ `e29889f`,
   memoize @ `51b0759`). `lisp/elpa.el:1007-1022` compiles on install — the compiled path
   is exercised by every install.
2. **`tabulated-list.el` sorter reverts to upstream** — restore the closure-based sorter,
   dropping the two specials `tabulated-list--sort-column-index` /
   `tabulated-list--sorter` (`lisp/tabulated-list.el:79-117`) installed by PR #74. Adds
   two escaping closures, no new category
   ([#133](https://github.com/fktpp2022/xemacs-git/issues/133)). Deferred to P3, not P2:
   only once compiled lexbound `.elc` works.
3. **The vendored files verified** stock and byte-compiled (success test below). The set is
   the `lisp/` files carrying the `lexical-binding: t` cookie **on their first line** —
   **thirteen**, not twelve: the count in the plan predates `lisp/lexbind-dump-demo.el`,
   which P1-4 added. `tests/automated/lexbind-p3-acceptance-tests.el` derives the set
   from the tree and asserts it, so the count is pinned by a test rather than by prose.
4. Core XEmacs lisp is **not** converted (standing rule).

### P3 gate checklist

- [x] All prior gates still green.
- [x] Success test passes: the thirteen `lisp/` files + `ctable` + `fix-word` + `memoize`,
      stock **and** byte-compiled, fresh XEmacs process.
- [x] `ctest -L gui` probes green; dump + bootstrap green (dumped lexbound files compiled).

### P3 gate verdicts

| Gate item | Verdict | Notes |
|---|---|---|
| Acceptance set installs and runs | **Pass** | `tests/automated/elpa-p3-smoke-tests.el`: 32/32. `ctable`, `fix-word` and `memoize` install from the offline fixture and are then *exercised*, not merely installed — each behavior check runs twice, once against the package source loaded as source and once against the byte code `elpa-install` produced from it. |
| Vendored `lisp/` files, stock and compiled | **Pass** | `tests/automated/lexbind-p3-acceptance-tests.el`: 88/88. Each of the thirteen cookie files is byte-compiled from a scratch copy, loaded stock, and loaded byte-compiled; the four `(e)`-classified use-package files must additionally leave their entry points defined. |
| `tabulated-list.el` sorter back to upstream | **Pass** | `4e2b789d9` — the closure-based sorter is restored, dropping the two specials from PR #74. |
| `ctest` (whole suite) | **Pass** | 72/72 (`elpa-live-tests` skipped: network-labelled by design). |
| `ctest -L gui` | **Pass** | 4/4. |
| Dump + bootstrap | **Pass** | `cmake --build build_clean` green: full dump, then the `update-elc` bootstrap rebuilds every tree `.elc`. |
| Prior gates (P1, P2) still green | **Pass** | 291/291 across the ten `lexbind-*` test files. |

**Two defects found and fixed on the way to the gate.**

1. **`unwind-protect` cleanups lost their lexical environment** (`035f68c82`). The cleanup of
   an `unwind-protect` was compiled as a detached top-level body, which carries no
   environment, so any `Blexref` inside it failed at run time with "Blexref outside the
   function environment" — exactly memoize's shape. Cleanups that capture lexical variables
   are now compiled as closures. Regression test:
   `tests/automated/lexbind-cconv-tests.el`, `unwind-protect-lexical-cleanup`.
2. **The collector marked a freed cons** (`9c3c6ca8f`). `sched_condition_handlers` is a
   snapshot of the outer world's `Vcondition_handlers` chain, taken at coroutine swap-in and
   restored at swap-out; between ticks it is stale, and `condition_bind_unwind` /
   `condition_case_unwind` free the conses of a chain they unwind. The snapshot was
   `staticpro`'d, so the collector marked it at every collection and aborted the process
   with "marked a free lrecord" — surfacing only once the acceptance packages made the
   elpa client tick the scheduler. The snapshot is now rooted only while the interpreter
   runs inside a coroutine, which is where it is actually needed.

**Open, not blocking the gate:** memoize's default timeout calls GNU's `run-at-time`, which
this XEmacs does not provide. That is a timer-API gap, not a closure issue; at gate time the
tests bound `memoize-default-timeout` to nil so the timer arm never fired. **Since resolved**
by [#181](https://github.com/fktpp2022/xemacs-git/issues/181): a minimal `run-at-time` /
`cancel-timer` / `timerp` shim now sits over the preloaded itimer machinery (`lisp/timer.el`),
so the P3 smoke tests run the timer arm for real.

#### Open item: the timer-API gap (#181)

Issue filed as [#181](https://github.com/fktpp2022/xemacs-git/issues/181). The tracker write was not authorized in the P3 session, so this
lives here instead:

> **Title:** Timer API: GNU's `run-at-time` has no XEmacs equivalent
>
> **Label:** `needs-triage`
>
> Part of the lexbinding P3 work (PR #180), which surfaces this as a gap that is *not* a
> closure issue.
>
> GNU Emacs has `run-at-time`, `cancel-timer` and friends. XEmacs 21.5 has none of them. The
> acceptance package `memoize` uses `run-at-time` for its timeout arm:
>
> ```elisp
> ;; memoize.el (github.com/skeeto/emacs-memoize @ 51b0759)
> (if timeout
>     (run-at-time (lambda () ...) seconds))
> ```
>
> The P3 milestone installs `memoize` from the offline fixture and *runs* it
> (`tests/automated/elpa-p3-smoke-tests.el`). With the default timeout, the first cached call
> signals `void-function run-at-time`. The tests bind `memoize-default-timeout` to nil so the
> timer arm never fires — correct for a lexical-binding milestone, but the API gap stays for
> any package that wants a timer.
>
> Note the shape of the failure: memoize's timeout arm is an **escaping closure** — it
> captures the memoization table. It is the same shape `#33` (the original memoize witness)
> was about, so a future timer implementation has to keep lexical binding working through
> it, not just schedule a callback.
>
> Either port GNU's `run-at-time` (and `cancel-timer`) to XEmacs, or decide that XEmacs will
> not grow a timer API and record that the acceptance set must avoid `run-at-time`.
>
> Not blocking the P3 gate: the acceptance tests bind `memoize-default-timeout` to nil, and
> the gap is orthogonal to closure conversion.

## Deliberately unfrozen (fog, not decisions)

- What `lexical-let` (`lisp/cl-macs.el:1705-1745`) becomes once real binding exists —
  deprecated, kept, or rewritten. `lisp/subr.el`, `lisp/pcase.el` depend on it today.
- Tier M `&environment`, `macroexpand-all-environment`, `symbol-macrolet` — deferred to
  cconv-era work; the acceptance set needs none of it (#133).
- Debugger surface for lexical vars (minimum ~2-5 lines in `src/eval.c` + Lisp env walk;
  `backtrace_specials`, `src/eval.c:7096-7120`) — measured in #143, scheduled nowhere.
- Coroutine-context macroexpansion misbinding (#143 finding 2) — root cause open.
- Manual surface: `man/lispref/variables.texi:718`, `man/internals/internals.texi` still
  describe the gap.

## Fog facts resolved by this spec (from [#144](https://github.com/fktpp2022/xemacs-git/issues/144))

1. **Lexbind-marked preloaded files at bootstrap**: exactly three — `"macroexp"`,
   `"tabulated-list"`, `"use-package-xemacs"` (`lisp/dumped-lisp.el:309-311`), loaded by
   `loadup.el`'s `mapc #'load preloaded-file-list` (`lisp/loadup.el:113-119`) under
   `load-warn-when-source-only t` (`lisp/loadup.el:104-105`). They must be on the P1
   whitelist (or, post-sunset, carry only the cookie) **before** any bootstrap run, or the
   dump trips on half-activated source loads.
2. **defalias/Ffset routing**: XEmacs's `defalias` is an alias for `define-function`
   (`src/symbols.c:3539`), which calls `Ffset` directly (`src/symbols.c:342-360`) — it
   does **not** route through `Ffunction`. This already matches GNU's split: `fset` /
   `defalias` store raw and never wrap; only `Ffunction` / `Fdefun` / `Fdefmacro`
   (`src/eval.c:1305`, `:1346`, `:1360`) are closure producers. So no `Ffunction`-equivalent
   wrapping is needed in the fset path; the closure-tag consumers in P1 item 6 are the
   complete producer-side surface. `define-function`'s compiled-function annotation slot
   (`set_compiled_function_annotation`) is orthogonal to the env slot.
