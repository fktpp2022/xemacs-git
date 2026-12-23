# Why `use-package`'s `:ensure` install runs in the foreground at startup

Research findings for the question behind [issue #260](https://github.com/fktpp2022/xemacs-git/issues/260)
("use-package :ensure blocks startup for minutes"). Scope: **when** upstream `use-package`
performs a `:ensure` install, **whether** that foreground behaviour is by design, **what
GNU Emacs's own package machinery does instead**, **what this repo decided**, and **whether
the blocking cost is inherent or an avoidable implementation choice**.

Sources consulted (all read in full or in the cited regions):

- **Upstream `use-package`**: `jwiegley/use-package`, branch `master`, HEAD
  `2f09ce195f86c29aeb165c566398fae9b799793a` ("Note archiving of the repository on
  GitHub", 2025-08-23; the last *content* commit is `a6e856418` of 2023-04-27). The
  `use-package.el` header at that commit says `;; Version: 2.4.4`; GNU ELPA currently
  publishes a 2.4.6 tarball for `use-package`
  (`https://elpa.gnu.org/packages/archive-contents`). Files `use-package-ensure.el`,
  `use-package-core.el`, `use-package.el`, `use-package.texi`, `README.md`, `NEWS.md`;
  plus upstream issues #608, #810, #977, #988. The repo's own milestone doc calls this
  "upstream 2.4.6, archived" (`docs/planning/use-package-milestone.md` §3, §14).
- **GNU Emacs**: `emacs-mirror/emacs`, branch `master` (`lisp/emacs-lisp/package.el`;
  `lisp/use-package/use-package-{core,ensure}.el` — GNU's own copy of `use-package`,
  which has since diverged from the archived upstream) and branch `emacs-31`
  (`lisp/emacs-lisp/package.el`, `etc/NEWS.29`, `etc/NEWS.30`, `etc/NEWS.31`), plus the
  GNU Emacs Manual and the Emacs Lisp Reference Manual on gnu.org.
- **This repo**: `lisp/use-package.el`, `lisp/use-package-core.el`,
  `lisp/use-package-ensure.el`, `lisp/use-package-xemacs.el`, `lisp/elpa.el`,
  `lisp/async-core.el`, `lisp/actor.el`, `lisp/async-http.el`, `lisp/startup.el`,
  `src/async-scheduler.c`, `docs/planning/use-package-milestone.md`,
  `docs/planning/melpa-milestone-1.md`, `docs/planning/melpa-milestone-2.md`,
  `docs/adr/0001-allowlist-only-trust-for-unsigned-package-archives.md`,
  `man/elpa.texi`, and issues #260 and #261.
- **Measurements**: macroexpansion and `elpa.el` cache-behaviour probes run against this
  tree's build (`build/bin/xemacs`), in an isolated `HOME` under `/tmp`, against the
  repo's own **local-directory** archive fixture. No package was ever fetched from the
  network and no package was installed into the user's `~/.emacs.d`.

## Bottom line

1. **Upstream installs at macroexpansion time, not later.** `use-package-handler/:ensure`
   (`use-package-ensure.el:184-196` upstream) **evaluates the ensure function during
   macroexpansion** when the file is being byte-compiled, and otherwise emits a runtime
   call that executes **while the init file is evaluated**. Either way the install runs
   **in the foreground during startup**. The `:ensure` form is *not* wrapped in
   `eval-after-load` or an idle timer by `:defer`. Measured expansion in this tree:
   `(progn (use-package-ensure-elpa (quote zzz-no-such-pkg) (quote (t)) (quote nil)) …)`
   — the install call is the **first** form of the `progn`, and it is present verbatim
   under `:defer t`, `:defer 5`, and with no `:defer` at all.
2. **Yes, upstream's foreground behaviour is by design.** Upstream's own comment says so:
   *"We want to avoid installing packages when the `use-package` macro is being
   macro-expanded by elisp completion … but still install packages when byte-compiling,
   to avoid requiring `package` at runtime"* (`use-package-ensure.el:186-189` upstream).
   The installed package is then *loaded* eagerly at the top of the expansion unless
   `:defer` is given. Upstream offers **no** asynchronous or background install facility
   at all (verified by grep: no `async`, `background`, or deferred-install code in any
   upstream `use-package` file). **The current GNU Emacs copy of `use-package` has since
   deprecated the compile-time install** (`use-package-ensure-install-during-compile`,
   default `nil`, *"package installation happens only at run-time, which is much more
   sane since compilation is usually presumed to be a 'pure function'"*) — so upstream
   converged on *run-time but still synchronous*, not on background.
3. **GNU Emacs's `package.el` behaves differently, and the difference is the design point.**
   `package-install` is synchronous, but **the startup path never touches the network**:
   Emacs 27+ calls **`package-activate-all`** at startup (`lisp/startup.el` on `emacs-29`
   L1387, `emacs-30` L1408, `emacs-31` L1566, `master` L1576), and that function only
   loads autoloads from already-installed directories. The index is read from the
   **local cache** (`package-read-all-archive-contents` →
   `package-read-archive-contents` → `insert-file-contents` on
   `package-user-dir/archives/<name>/archive-contents`; `package.el:1553-1559`,
   `1523-1538`). And because `package-refresh-contents` **populates**
   `package-archive-contents`, GNU refreshes the index **at most once per session** —
   a second `:ensure` for a different package finds its package already in the cached
   index and goes straight to `package-install`. Emacs 31 added an **async**
   `package-refresh-contents` (`NEWS.31`: *"`package-refresh-contents` runs
   asynchronously"*), but only for the *interactive* path — the `ASYNC` argument still
   defaults to `nil` for Lisp callers (`package.el:1714-1724`), and upstream's own
   `package-menu-async` docstring says it plainly: *"only the refreshing of archive
   contents supports asynchronous operations. Package transactions are still done
   synchronously."*
4. **This repo made a deliberate, narrower decision, and it is not "synchronous at init".**
   The repo's `:ensure` backend contract is **"refresh-on-miss, warn-and-continue, reject
   pinning"** (`docs/planning/use-package-milestone.md` §6, ticket #66), and startup
   ordering is **"activate ELPA before init"** (ticket #68). The contract's own wording
   is *"If `(elpa-installed-p name)` is true, return immediately — zero network.
   Otherwise call `(elpa-install name)`"* — i.e. the *repo* intended a **miss** to cost
   one install, and expected the second startup to short-circuit. It did not specify that
   the miss would cost a **full archive-index re-download**, because the contract was
   written against `elpa.el` as it was then and did not address the index cost.
5. **The blocking cost is NOT inherent to the design — it is an avoidable implementation
   choice in `lisp/elpa.el`, and it is measurable.** `elpa-install` calls
   `elpa-refresh-contents` **unconditionally** (`lisp/elpa.el:501`), and the HTTP branch of
   `elpa-refresh-contents` (`lisp/elpa.el:385-393`) **always re-fetches** the whole index
   and overwrites the cache written by `elpa--cache-index` (`lisp/elpa.el:358-373`). The
   cache-reading path exists — `elpa--index` (`lisp/elpa.el:322-335`) reads
   `elpa--index-cache-file` (`lisp/elpa.el:164-168`) — but the **install path never reaches
   it**: it goes through `elpa--consult-archive` (`lisp/elpa.el:337-346`), which refreshes
   instead. Measured offline (see §7): with the archive's source index deleted but the
   cached index intact, `elpa--index` returns the cached entries while `elpa-install`
   fails with *"ELPA archive not found"*; a single install across two archives performs
   **2** refreshes, rewriting **both** cache files; and **two** separate installs perform
   **2** refreshes where GNU performs **1**.
6. **There is no supported way in this repo to background the install today.** `lisp/elpa.el`
   exposes no deferred/background install entry point; `elpa--sync-await`
   (`lisp/elpa.el:220-246`) is documented as *"the synchronous bridge that lets the install
   pipeline use the async HTTP transport from ordinary code"* — it ticks the async
   scheduler until the coroutine finishes. The async machinery (`src/async-scheduler.c`,
   `lisp/async-core.el`, `lisp/actor.el`, `lisp/async-http.el`) *does* exist, so a
   background install is architecturally possible, but nothing in `lisp/elpa.el` exposes it
   and the milestone docs never mention one.

---

## 1. When does upstream `use-package` perform the `:ensure` install?

### 1.1 The mechanism: macroexpansion-time evaluation

Upstream `jwiegley/use-package` `master` (`2f09ce19`), `use-package-ensure.el`:

```elisp
(defun use-package-handler/:ensure (name _keyword ensure rest state)
  (let* ((body (use-package-process-keywords name rest state)))
    ;; We want to avoid installing packages when the `use-package' macro is
    ;; being macro-expanded by elisp completion (see `lisp--local-variables'),
    ;; but still install packages when byte-compiling, to avoid requiring
    ;; `package' at runtime.
    (if (bound-and-true-p byte-compile-current-file)
        ;; Eval when byte-compiling,
        (funcall use-package-ensure-function name ensure state)
      ;;  or else wait until runtime.
      (push `(,use-package-ensure-function ',name ',ensure ',state)
            body))
    body))
```
(`use-package-ensure.el:184-196` upstream, `master`/`2f09ce19`; the same text is at
`lisp/use-package-ensure.el:184-196` in this repo, byte-identical — see §5.1.)

Read the branch carefully: **the non-byte-compiling branch pushes a runtime call into the
expansion body**. The install is therefore *not* performed by the macroexpander itself in
that case; it is performed by the **runtime evaluation of the `use-package` form**. The
upstream comment states the intent explicitly — the *only* thing the macroexpander must
avoid doing is installing during completion-driven macroexpansion.

The practical answer to "macroexpansion time or later?" is therefore: **neither of the two
framings is quite right.** Upstream splits the difference by *who* evaluates the form:

- When the init file is **byte-compiled**, `byte-compile-current-file` is bound, and the
  handler calls `(funcall use-package-ensure-function …)` **immediately, at
  macroexpansion time** — the install happens *while the init file is being compiled*.
- When the init file is **loaded** (the normal case for `~/.emacs` / `init.el`), the
  handler pushes `(use-package-ensure-function 'name '(…) 'state)` into the expansion, and
  that call runs **when the init file is evaluated** — i.e. at startup, in the foreground,
  in the same dynamic context as the rest of the init file.

Either way the install is **synchronous, in the foreground, during startup**. There is no
"after-init-hook", no idle timer, no autoload trigger, and no background task.

### 1.1a A note on versions: the archived upstream differs from GNU Emacs's current copy

The upstream consulted here is **`jwiegley/use-package` `master` = `2f09ce19`**, whose
`use-package.el` header says `;; Version: 2.4.4` (`use-package.el:8`) and whose repository
is archived. GNU ELPA currently publishes a **2.4.6** tarball for `use-package`
(`https://elpa.gnu.org/packages/archive-contents`, entry `use-package . [(2 4 6) …]`), and
GNU Emacs's own tree has since taken over `use-package` development with a **materially
different `:ensure` implementation** — `lisp/use-package/use-package-ensure.el` on
`emacs-mirror/emacs` `master`. That copy:

- **defaults install-during-compile to `nil`**:

  ```elisp
  (defvar use-package-ensure-install-during-compile nil
    "If non-nil, `:ensure' causes installation during compilation (deprecated).
  If nil, package installation happens only at run-time, which is much more
  sane since compilation is usually presumed to be a \"pure function\"
  with no other side-effects than saving the resulting `.elc' file.")
  ```
  (`lisp/use-package/use-package-ensure.el:38-42` on GNU `master`)

  and tests it with `use-package--macroexp-compiling-p` rather than the raw
  `byte-compile-current-file` (`use-package-core.el:689-692` on GNU `master`):

  ```elisp
  (defun use-package-handler/:ensure (name _keyword ensure rest state)
    (let* ((body (use-package-process-keywords name rest state))
           (ensure (and (not (plist-member rest :vc)) ensure)))
      (if (and use-package-ensure-install-during-compile
               (use-package--macroexp-compiling-p))
          ;; Eval when byte-compiling,
          (funcall use-package-ensure-function name ensure state)
        ;;  or else wait until runtime.
        (push `(,use-package-ensure-function ',name ',ensure ',state)
              body))
      body))
  ```
  (`lisp/use-package/use-package-ensure.el:174-185` on GNU `master`)

- splits the work into `use-package-ensure-elpa` (a `define-inline` that expands the
  install into the caller's code) and `use-package-ensure-installed` (the function that
  actually calls `package-refresh-contents` + `package-install`), with the same
  "consult `package-archive-contents` first, refresh only on a miss" logic as the archived
  copy.

**The net effect on this question: GNU Emacs's current `use-package` moved the install
from "possibly at compile time" to "always at run-time", and kept it synchronous.** The
runtime-blocking character of the `:ensure` install is therefore *not* an artifact of the
archived 2.4.4 copy — it is the behaviour of the current upstream too. (This repo
vendored the **archived 2.4.4-era** copy, per `docs/planning/use-package-milestone.md`
§3: *"Upstream is archived at 2f09ce19, so the usual drift objection does not apply"*.)
Because the archived copy's `:ensure` handler calls
`(funcall use-package-ensure-function name ensure state)` whenever
`byte-compile-current-file` is bound, **byte-compiling this repo's `init.el` would
install the package at compile time** — a behaviour GNU Emacs has since deprecated.

### 1.2 `:defer` defers LOADING, not INSTALLING — verified from source and by measurement

This is the single most load-bearing sub-claim, so it is established three ways.

**(a) Source.** Upstream orders keywords with the `use-package-keywords` defcustom
(`use-package-core.el:71-103`). Upstream `jwiegley/use-package` `master` does **not**
hardcode `:ensure`/`:pin` in that list; `use-package-ensure.el:207-208` adds them at
load time:

```elisp
(add-to-list 'use-package-keywords :ensure)
(add-to-list 'use-package-keywords :pin)
```

`add-to-list` without an `APPEND` argument adds to the **front** of the list, so the
effective order is `(:pin :ensure :disabled … :init :defer :demand :load :config)` —
`:ensure` second, `:defer` near the end. (GNU Emacs's own bundled copy, 30.1-era, bakes
the same order into the defcustom literally:
`lisp/use-package/use-package-core.el:71-74` → `'(:pin :ensure :disabled …)`.)

Because `use-package-process-keywords` (`use-package-core.el:703-728`) passes each
handler the **remaining** keywords as `rest` and the handler recurses on them, the
**first** keyword in the sorted list is the **outermost** wrapper: its handler runs last
and its pushed form lands at the **front** of the expansion. So the `:ensure` handler
wraps everything else, and its pushed runtime call becomes the **first** form of the
expansion — outside anything `:defer` produces. The `:defer` handler
(`use-package-core.el:1383-1395`) only wraps *its own* body:

```elisp
(defun use-package-handler/:defer (name _keyword arg rest state)
  (let ((body (use-package-process-keywords name rest state)))
    (use-package-concat
     ;; Load the package after a set amount of idle time, if the argument to
     ;; `:defer' was a number.
     (when (numberp arg)
       `((run-with-idle-timer ,arg nil #'require
                              ',(use-package-as-symbol name) nil t)))
     (if (or (not arg) (null body))
         body
       `((eval-after-load ',name ',(macroexp-progn body)))))))
```

`:defer` therefore governs *when the package body is loaded* — it wraps the `:load`/
`:config` forms in `eval-after-load`, or defers the `require` to an idle timer. It never
touches the `:ensure` form, which is already outside its scope.

**(b) Upstream documentation.** `use-package.texi` (§"Installing packages", upstream
`master`) says:

> The `:ensure` keyword makes use-package ask the Emacs package manager to install a
> package if it is not already present on your system.

and, in the same node, the `:defer` section (§"Deferring package loading") says:

> Using `:defer t` by itself like this is rarely useful. Typically, you would only use it
> together with a keyword like `:config` (Lisp Configuration), or `:ensure` (Installing
> packages).

Note the shape of that sentence: `:defer` is recommended **together with** `:ensure`, i.e.
`:defer` is understood to defer the *loading* while `:ensure` still *installs*. The manual
never says `:defer` defers the *install*.

**(c) Measurement in this tree.** Using this tree's build
(`build/bin/xemacs -batch`), with `use-package` loaded and a **nonexistent** package name
so that nothing can be fetched, the macroexpansion of
`(use-package zzz-no-such-pkg :ensure t :defer t :commands foo)` is:

```elisp
(progn
  (use-package-ensure-elpa (quote zzz-no-such-pkg) (quote (t)) (quote nil))
  (defvar use-package--warning64461 …)
  (condition-case-unless-debug err
      (unless (fboundp (quote foo)) (autoload (function foo) "zzz-no-such-pkg" nil t))
    (error (funcall use-package--warning64461 :catch err))))
```

The install call is the **first form of the `progn`**, and it is **not** wrapped in
`eval-after-load`. With `:defer 5` the expansion is
`(progn (use-package-ensure-elpa …) … (run-with-idle-timer 5 nil #'require …))` — again
the install first, the *load* deferred. With `:config` and no `:defer`, the install is
still first and the `require` + config follow. **`:defer` moves the load, never the
install.**

### 1.3 What upstream's ensure function does

Upstream's default backend (`use-package-ensure.el:153-181`, `master`):

```elisp
(defun use-package-ensure-elpa (name args _state &optional _no-refresh)
  (dolist (ensure args)
    (let ((package (or (and (eq ensure t) (use-package-as-symbol name)) ensure)))
      (when package
        (require 'package)
        …
        (unless (package-installed-p package)
          (condition-case-unless-debug err
              (progn
                …
                (if (assoc package package-archive-contents)
                    (package-install package)
                  (package-refresh-contents)
                  …
                  (package-install package))
                t)
            (error
             (display-warning 'use-package
                              (format "Failed to install %s: %s" name …) :error))))))))
```

`package-refresh-contents` and `package-install` are **synchronous network operations**
in GNU Emacs (see §3). So upstream's foreground install is not merely "not deferred" — it
is a blocking network fetch executed inline during init-file evaluation.

## 2. Is the foreground behaviour upstream's design, or an accident?

**It is design, and the design is stated in upstream's own comments and docs.**

**(a) The macroexpansion-time comment** (`use-package-ensure.el:186-189` upstream) is the
primary statement of intent. Upstream *deliberately* performs the install at
macroexpansion/compile time "to avoid requiring `package` at runtime" — i.e. the
foreground install is the price paid for not needing `package` loaded when the compiled
init file runs. The comment's *only* concern is the completion case
(`lisp--local-variables`), which upstream treats as a special case to avoid, not the
normal case.

**(b) The manual frames installation as a startup-time act.** `use-package.texi`
(upstream `master`), §"Loading Packages":

> use-package can interface with `package.el` to install packages **on Emacs start**.
> @xref{Installing packages} for details.

and §"Loading basics":

> In the simplest case, a `use-package` declaration loads a package when it is
> evaluated. […] If the declaration is in your init file, this happens automatically each
> time Emacs is started.

**(c) The README** (`README.md`, upstream `master`, "Package installation"):

> You can use `use-package` to load packages from ELPA with `package.el`. This is
> particularly useful if you share your `.emacs` among several machines; the relevant
> packages are **downloaded automatically once declared in your `.emacs`**.

**(d) The community reports the cost, and upstream treats it as inherent.** Upstream issue
[#988](https://github.com/jwiegley/use-package/issues/988) ("When using `:ensure` option
hosts are connected to for every package") is exactly this maintainer's symptom, filed
against upstream:

> I have about 50 packages in my use-package configuration and I use the ensure option,
> my start-up time is very slow, several minutes because use-package connects to
> elpa.gnu.org and elpa.nongnu.org for every package.

It was closed as a duplicate of [#977](https://github.com/jwiegley/use-package/issues/977),
whose resolution was a **`package.el` fix, not a `use-package` fix** (the upstream comment
points at `emacs-mirror/emacs@50a1927`, which changed `package-installed-p` so that
built-in packages are recognised). Upstream's stance is therefore: **the network contact
per uninstalled package is expected**; the bug was GNU's `package-installed-p`, not
`use-package`'s eagerness.

**(e) Upstream offers no background/async facility.** Verified by grep over
`use-package-core.el`, `use-package-ensure.el`, `use-package.el` upstream `master`: **no**
`async`, **no** `background`, **no** deferred-install machinery. The only deferred
primitive upstream has is the `:defer N` **idle timer** for *loading* a package
(`use-package-core.el:1389-1391`), which is exactly what §1.2 shows does not cover the
install. The README mentions a `use-package-pre-ensure-function` hook
(`README.md:959`) for overriding the package manager — but that variable **does not exist
anywhere in the upstream source** (`grep` over all upstream `.el` files: no match). It is
a stale README reference, and even if it existed it would be a *hook*, not an async
install facility.

## 3. What GNU Emacs's own package machinery does

Source: `emacs-mirror/emacs`, branch `emacs-31`, `lisp/emacs-lisp/package.el`.

### 3.1 The startup function — `package-activate-all` — does NOT touch the network

**Correction to a natural assumption:** in Emacs 27+ the function Emacs actually calls at
startup is **`package-activate-all`**, not `package-initialize`. Verified in `lisp/startup.el`
on `emacs-29` (line 1387), `emacs-30` (line 1408), `emacs-31` (line 1566) and `master`
(line 1576) — all four call `(package-activate-all)` and none calls `package-initialize`.
(The Emacs 24-era elisp manual said `package-initialize` was called at startup; that is
historical — `doc/lispref/package.texi` on the Emacs 24 branch says so, and the current
`doc/lispref/package.texi` says *"it automatically calls the function `package-activate-all`
… after loading the early init file, but before loading the regular init file"*.)

`package-activate-all` (`lisp/emacs-lisp/package-activate.el:440-474`) loads autoloads
from already-installed package directories and, if `package-quickstart` is in effect, loads
the precomputed quickstart file. **No network access.**

`package-initialize` — the function that *does* populate the archive index — is likewise
network-free:

```elisp
(defun package-initialize (&optional no-activate)
  "Load Emacs Lisp packages, and activate them.
…
  (setq package-alist nil)
  (package-load-all-descriptors)
  (package-read-all-archive-contents)
  (setq package--initialized t)
  (unless no-activate
    (package-activate-all))
  (package--build-compatibility-table))
```
(`package.el:1578-1605`, `emacs-31`)

The network-free step is `package-read-all-archive-contents`:

```elisp
(defun package-read-all-archive-contents ()
  "Read cached archive file for all archives in `package-archives'.
If successful, set or update `package-archive-contents'."
  (setq package-archive-contents nil)
  (setq package--old-archive-priorities package-archive-priorities)
  (dolist (archive package-archives)
    (run-hook-with-args 'package-read-archive-hook (car archive))))
```
(`package.el:1553-1559`, `emacs-31`)

whose default hook is `package-read-archive-contents` (`package.el:1547`), which reads the
**cached** file from disk:

```elisp
(defun package-read-archive-contents (archive)
  "Read cached archive file for ARCHIVE.
…
  (let* ((contents-file (format "archives/%s/archive-contents" archive))
         (contents (package--read-archive-file contents-file)))
    …
```
(`package.el:1523-1538`, `emacs-31`)

**So GNU's startup path reads a local cache and never re-downloads the index.** This is
the single most important structural difference from this repo's `elpa.el`, and the reason
GNU's `:ensure`-equivalent startup path is cheap.

**The second, equally important difference: GNU refreshes the index at most once per
session, and only when the index is actually needed.** `package-refresh-contents`
populates `package-archive-contents`, so a *second* `:ensure` for a *different* package
finds that package already in the (cached) index and goes straight to `package-install` —
**no second index download**. `package--archives-initialize` (`package.el:2068-2073`)
reflects the same discipline:

```elisp
(defun package--archives-initialize ()
  "Make sure the list of installed and remote packages are initialized."
  (unless package--initialized
    (package-initialize t))
  (unless package-archive-contents
    (package-refresh-contents)))
```

**Measured contrast in this tree (§7.2, Probe D):** two separate `elpa-install` calls cost
**2** index refreshes, because `elpa-install` refreshes unconditionally each time. GNU's
equivalent costs **1**.

### 3.2 `package-install` is synchronous

```elisp
(defun package-install (pkg &optional dont-select interactive)
  "Install the package PKG.
…
  (interactive …)
  (cl-check-type pkg (or symbol package-desc))
  (package--archives-initialize)
  …
```
(`package.el:2094-2152`, `emacs-31`)

The download goes through `package-download-transaction` → `package-install-from-archive`
→ `package--with-response-buffer` → `url-retrieve-synchronously` for the non-async path
(`package.el:1284-1330`, `1995`, `2049-2066`). So an *explicit* `package-install` is
synchronous and does hit the network.

### 3.3 `package-refresh-contents` — synchronous for Lisp callers, async interactively (Emacs 31)

```elisp
(defun package-refresh-contents (&optional async)
  "Download descriptions of all configured ELPA packages.
…
Optional argument ASYNC specifies whether to perform the
downloads in the background.  This is always the case when the command
is invoked interactively."
  (interactive (list t))
  (when async
    (message "Refreshing package contents..."))
  …
```
(`package.el:1714-1735`, `emacs-31`)

`emacs-31`'s `etc/NEWS.31` records the change:

> *** `package-refresh-contents` runs asynchronously.
> Refreshing the package index will no longer block when invoked interactively.

The async branch uses `url-retrieve` with a callback (`package.el:1284-1307`), the
synchronous branch `url-retrieve-synchronously` (`package.el:1309-1311`). **Crucially, the
`ASYNC` argument defaults to `nil` for non-interactive (Lisp) callers**, so
`use-package`'s own ensure path is *not* made async by this change.

### 3.4 Emacs 29 / 30 / 31 added nothing else relevant

Searching `etc/NEWS.29`, `etc/NEWS.30`, `etc/NEWS.31` for package/async/refresh/install
changes yields: NEWS.29 — `package-vc-install`, `package-install-upgrade-built-in`
(unrelated); NEWS.30 — `package-vc-install` project registration (unrelated);
NEWS.31 — `package-refresh-contents` async (above), `package-install-from-buffer` Dired
support, `package-isolate` installing, `package-autoremove`, `package-review-policy` (all
unrelated to startup blocking). **No upstream async *install* facility was added**, and
`package-install` remains synchronous.

### 3.5 What the Emacs manual says

The GNU Emacs Manual's package chapter (§50 "Emacs Lisp Packages", §50.3 "Package
Installation", `https://www.gnu.org/software/emacs/manual/html_node/emacs/Packages.html`
and `…/Package-Installation.html`) describes `package-install` as a *user-invoked*
command. §50.3 is explicit about what happens at startup — **activation, not
installation**:

> **Installed packages are automatically made available by Emacs in all subsequent
> sessions. This happens at startup, before processing the init file but after processing
> the early init file** (see The Early Init File). […]

and gives the two sanctioned ways to take even *that* off the startup path:

> To keep Emacs from automatically making packages available at startup, change the
> variable `package-enable-at-startup` to `nil`. You must do this in the early init file,
> as the variable is read before loading the regular init file. […]

> If you have set `package-enable-at-startup` to `nil`, you can still make packages
> available either during or after startup. To make installed packages available during
> startup, call the function `package-activate-all` in your init file. To make installed
> packages available **after startup**, invoke the command `M-:(package-activate-all) RET`.

and offers `package-quickstart` as the startup-time optimisation:

> If you have many packages installed, you can improve startup times by setting the user
> option `package-quickstart` to `t`. […]

The manual says **nothing** about installing packages during startup, nothing about a
deferred or background *install*, and nothing about `after-init-hook` for this purpose.
(There is also **no `package-activated` hook upstream** — `package-activated-list` is a
variable listing currently-activated packages; the upstream hooks that do exist are
`package-read-archive-hook`, `package-refresh-contents-hook`, and
`package--post-download-archives-hook`.)

The other startup-relevant statement is in §51.4.6 "The Early Init File"
(`…/Early-Init-File.html`):

> This file is loaded before the package system and GUI is initialized, so in it you can
> customize variables that affect the package initialization process, such as
> `package-enable-at-startup`, `package-load-list`, and `package-user-dir`. Note that
> variables like `package-archives` which only affect **the installation of new packages,
> and not the process of making already-installed packages available**, may be customized
> in the regular init file.

This is the manual's own distinction, and it is the same distinction this repo's
`elpa.el` blurs: **activation of already-installed packages** (cheap, local) versus
**installation of new packages** (expensive, network). GNU keeps the expensive half out
of the startup path by never auto-installing at startup.

### 3.6 The ELPA manual

**The URL in the task, `https://elpa.gnu.org/manual/`, no longer serves the manual.**
Measured on this machine: `https://elpa.gnu.org/manual/` returns **HTTP 404**
(with and without the Clash proxy, over both HTTP and HTTPS), and
`https://elpa.gnu.org/manual/elpa/` also returns **404**. The Wayback Machine has **no
archived snapshot** for `elpa.gnu.org/manual/elpa/`
(`archive.org/wayback/available?url=elpa.gnu.org/manual/elpa/` →
`{"archived_snapshots": {}}`). `elpa.gnu.org` itself is alive and redirects to
`/packages/`, and its surviving ELPA-published pages are
`https://elpa.gnu.org/contributing.html` ("Contributing to ELPA") and
`https://elpa.gnu.org/about.html` — but the "ELISP Library Packaging Architecture"
manual is **not retrievable at the cited URL**, and the "Contributing to ELPA" page
covers archive-membership policy, not installation or startup behaviour at all.
**Any claim about the ELPA manual's content is therefore unverified**; the GNU-side
findings above rest on the Emacs source and the Emacs manual, both of which were read.

**The node name "Library Indexing" does not exist upstream either.** The elisp manual
node `https://www.gnu.org/software/emacs/manual/html_node/elisp/Library-Indexing.html`
is **404**, and the phrase "Library Indexing" appears in **no** upstream `doc/lispref/*.texi`
across Emacs 22–31/master, and in neither the Emacs 20 nor 21 ELISP manuals. The real
upstream node for ELPA packaging architecture is **"Packaging"**
(`…/elisp/Packaging.html`, §44 "Preparing Lisp code for distribution"), whose
startup-relevant passage reads:

> Whenever Emacs starts up, it automatically calls the function `package-activate-all` to
> make installed packages available to the current session. This is done after loading the
> early init file, but before loading the regular init file.

(`doc/lispref/package.texi` on GNU `master`.) That is the authoritative upstream statement
on ELPA at startup, and it is the same one the repo's own
`docs/planning/use-package-milestone.md` §10 cites as **"GNU 27+ `package-initialize`
parity"** — the repo's `startup-activate-elpa` is the direct analogue of GNU's
`package-activate-all`, and both run *before* the init file.

## 4. Officially sanctioned ways to avoid blocking startup on installation

### 4.1 GNU ELPA / `package.el`

- **Do not install at startup.** `package-activate-all` activates what is already
  installed and reads a *local* cache; installation is an explicit user action
  (`package-activate.el:440-474`; `package.el:1578-1605`, `1523-1538`; §3.1 above).
- **`package-install` interactively is the sanctioned install path**, and in Emacs 31 the
  related `package-refresh-contents` is non-blocking when interactive
  (`NEWS.31`; `package.el:1714-1724`).
- **`early-init.el`** is the manual's sanctioned place for variables that must be set
  *before* the package system initialises (§3.5 above, `Early-Init-File.html`), and
  `package-enable-at-startup` set to `nil` there is the sanctioned way to take
  activation off the startup path entirely, with `M-:(package-activate-all) RET` as the
  documented way to do it *after* startup.
- **`package-quickstart`** is the manual's sanctioned startup-time optimisation for many
  installed packages (§3.5 above).
- The manual does **not** document an `after-init-hook` recipe for installation, and does
  not document a background install. Doing the install after startup is the *community*
  pattern (e.g. `auto-package-update`), but it is **not** documented by GNU upstream.

GNU upstream states the limitation in its own source, in `package-menu-async`'s
docstring (`package.el:402-409` on `master`):

> If non-nil, package-menu will use async operations when possible. Currently, **only
> the refreshing of archive contents supports asynchronous operations. Package
> transactions are still done synchronously.**

That is the upstream position in one sentence: **index refresh may be async; installing
a package never is.**

### 4.2 Upstream `use-package`

- **`:defer` is not a solution for installation.** Verified in §1.2: it defers *loading*.
- **There is no background/async install facility upstream** (§2(e)).
- The README's own advice for the "keep packages up to date" problem is a **third-party**
  package, `auto-package-update` (`README.md:891-903`), which is idle-timer based —
  i.e. upstream itself treats "don't block startup" as out of scope for `:ensure` and
  points at a separate tool.
- Upstream's `:ensure` docstring note (`README.md:891`):

  > **NOTE**: `:ensure` will install a package if it is not already installed, but it does
  > not keep it up-to-date.

  — i.e. `:ensure` is a one-shot install, not a sync mechanism; upstream does not offer a
  "refresh quietly in the background" mode for it.

## 5. How this repo's vendored copy differs from upstream, and what this repo decided

### 5.1 The vendored copy is essentially upstream, byte-for-byte

Measured by MD5 against upstream `jwiegley/use-package` `master` (`2f09ce19`):

| File | Upstream MD5 | Local MD5 | Result |
|---|---|---|---|
| `lisp/use-package.el` | `ca6d8f39c578d4c497fc1ac58bfc87e8` | `ca6d8f39c578d4c497fc1ac58bfc87e8` | **identical** |
| `lisp/use-package-ensure.el` | `844c5f9c289e4b31feae2…` | `844c5f9c289e4b31feae2…` | **identical** |
| `lisp/use-package-bind-key.el` | `01f076d213c8ff31101aa…` | `01f076d213c8ff31101aa…` | **identical** |
| `lisp/use-package-diminish.el` | `123a506338ecb97bc2b8…` | `123a506338ecb97bc2b8…` | **identical** |
| `lisp/use-package-delight.el` | `1ebc079178ca5…` | `1ebc079178ca5…` | **identical** |
| `lisp/use-package-core.el` | `bdd8105ba8645bdb8967…` | `d62d90f54da61d455ac3…` | **differs** |

The only `use-package-core.el` differences are **XEmacs compatibility edits**, not
semantic changes to the `:ensure` machinery. The full diff against upstream `master` is:

- `defsubst` → `defun` for ~15 helpers (XEmacs has no `defsubst`; commit `cae99aacb`
  "lisp: fix use-package-core miscompilation by replacing defsubst with defun").
- `(font-lock-add-keywords 'emacs-lisp-mode …)` → `(eval-after-load 'font-lock …)`.
- The `display-warning` in the parse-error path loses an `(ignore …)` wrapper (so the
  warning is actually shown on XEmacs).
- One comment-word change ("meaning:" vs a continuation line) in the statistics code.

Two claims in `docs/planning/use-package-milestone.md` §4 are **stale relative to the
tree** and should not be relied on: the "one guard patch" was the `tabulated-list` guard
that commit `470985f4c` **removed** once `lisp/tabulated-list.el` was added to the tree
(the vendored file's `(require 'tabulated-list)` at L34 is now satisfied by a real
port), and the "header block in `lisp/use-package.el` … records upstream commit
`2f09ce19`" does not exist — `lisp/use-package.el` is byte-identical to upstream.

**Crucially, `lisp/use-package-ensure.el` is byte-identical to upstream**, so the
macroexpansion-time behaviour of §1 is inherited wholesale. Nothing in this repo
changed *when* the install happens; only *what* the install does (the backend) changed.

The one substantive local change is the **backend**, not the timing:
`lisp/use-package-xemacs.el:52-77` defines `use-package-ensure-elpa-xemacs`, wired in by
`(setq-default use-package-ensure-function 'use-package-ensure-elpa)`
(`lisp/use-package-xemacs.el:87`) plus an `eval-after-load` `defalias` from
`use-package-ensure-elpa` to the XEmacs backend (`lisp/use-package-xemacs.el:89-90`).
Measured in this tree: `use-package-ensure-function` = `use-package-ensure-elpa`, and
`use-package-ensure-elpa` resolves to `use-package-ensure-elpa-xemacs`.

### 5.2 The repo's `:ensure` backend contract — "refresh-on-miss, warn-and-continue, reject pinning"

`docs/planning/use-package-milestone.md` §6, from ticket
[#66](https://github.com/fktpp2022/xemacs-git/issues/66) ("Grilling: the `:ensure` backend
contract"):

> Shape, in order:
>
> 1. **Allowlist check — hard error, before the `condition-case`.** If the resolved name is
>    not in `elpa-installable-packages`, signal an `error` naming the name and pointing at
>    the allowlist. […]
> 2. **Refresh-on-miss (R-a).** If `(elpa-installed-p name)` is true, return immediately —
>    **zero network**. Otherwise call `(elpa-install name)`, which refreshes the index and
>    installs internally (the milestone-1 refresh-before-install). **No new API.**
> 3. **Warn and continue (F-a).** Wrap the `elpa-install` call in a `condition-case`; on
>    error call `(display-warning 'use-package …)` and proceed. Init is not aborted; the
>    `:init` body still runs and `:config` fails later if the package never loads. This is
>    upstream parity.

The **header of §6** states the contract's three-part name, matching the ticket summary
in the doc's "Inputs" list:

> [#66](https://github.com/fktpp2022/xemacs-git/issues/66): the `:ensure` backend contract;
> **refresh-on-miss, warn-and-continue, reject pinning**.

This is the deciding text. Note what it does and does not say:

- It **does** say the miss path is "one `elpa-install` call", and that a hit costs "zero
  network". The intent is clearly that the *second* startup should be free.
- It **does not** say the miss path must re-download the whole archive index; it defers to
  `elpa.el`'s existing "milestone-1 refresh-before-install".
- It **does not** say the install is synchronous or asynchronous. It inherits whatever
  `elpa-install` does.
- It **does not** contemplate a background install at all — "No new API" is explicit.

### 5.3 The "refresh-before-install" rule is itself a documented decision — but about *freshness*, not *cost*

`docs/planning/melpa-milestone-1.md` §3.2 ("Floating install with refresh-before-install"):

> `elpa-install` refreshes the selected archive's index before resolving. **A cached index
> is never trusted for a rolling archive: old artifacts 404, so a stale cache can point at
> a dead download.** The local-directory "refresh" remains a file read, not a network fetch.

and `docs/planning/melpa-milestone-2.md` §5.3 ("Refresh"):

> Refresh is lazy and per consulted archive: the first time resolution consults an archive
> in an install operation, refresh it; **no TTL and no background refresh.** A top-level
> install keeps milestone 1's refresh-before-install.

`man/elpa.texi` §"Search Order" repeats it:

> Refresh is lazy and per consulted archive: the first time resolution consults an archive
> during an install operation, that archive's index is refreshed; later consultations
> reuse it. A top-level install still refreshes the first archive before resolving. There
> is **no time-to-live and no background refresh**.

So the *freshness* requirement is a deliberate, twice-documented decision, and its
rationale is specific and sound: **MELPA is a rolling archive whose old artifacts 404**,
so a stale cached index can name a dead download. But note what this rationale does and
does not cover:

- It justifies *not* trusting a possibly-stale index **for a rolling archive**. It says
  nothing about **GNU ELPA**, whose artifacts do not 404 — yet `elpa-refresh-contents`
  treats every archive identically.
- It says nothing about **how often** to refresh. "No TTL" means the index is re-fetched
  on *every* install operation, forever — the freshness argument ("a stale cache can
  point at a dead download") only requires re-fetching when the cached index is *older
  than the artifact it names*, which a TTL or a per-artifact existence check could
  decide, whereas the current rule re-fetches unconditionally.
- The file's own header comment (`lisp/elpa.el:29-31`) states the same intent in prose:

  > GNU ELPA and MELPA are supported; MELPA is a rolling-release archive, so
  > `elpa-install` refreshes the index before resolving, installs the build currently
  > advertised, and may replace an older installed build […]

Note the asymmetry in that sentence: the refresh is justified **by MELPA's** rolling
nature, but the implementation applies it to **every** archive.

### 5.4 The startup-ordering decision — "activate ELPA before init"

`docs/planning/use-package-milestone.md` §10, from ticket
[#68](https://github.com/fktpp2022/xemacs-git/issues/68) ("Grilling: startup ordering so
`:ensure` works from init"), with **A-c**:

> Move `startup-activate-elpa` to just before `load-init-file` in `normal-top-level` so
> both `(require 'elpa)` and `elpa-activate-all` run before site-start and the user init.
> This is **GNU 27+ `package-initialize` parity.**

The code agrees: `lisp/startup.el:777-786` calls `(startup-activate-elpa)` immediately
before `(load-init-file)`, and `lisp/startup.el:1719-1744` documents it. The decision
here is explicitly modelled on **GNU's `package-initialize`**, i.e. on the *activation*
half of GNU's model — not on GNU's install path, because GNU's install path is not part
of startup at all (§3.1).

**A precision worth recording:** the milestone doc's phrase *"GNU 27+ `package-initialize`
parity"* names the pre-27 function. The GNU 27+ startup function that `startup-activate-elpa`
actually parallels is **`package-activate-all`** (§3.1), and the repo's implementation is
its exact analogue — activate what is installed, before the init file, with no network
access. The reference is to the right behaviour under the wrong function name; the
startup *ordering* decision is sound.

So the repo's own intent, read end to end, is:

1. Activation of already-installed packages happens before init — **GNU parity**, cheap,
   local.
2. A `:ensure` in the init file **installs during init** — upstream `use-package` parity,
   foreground, synchronous.
3. The cost of a *miss* is one `elpa-install` call, and the *second* startup should be
   free (§13.1, assertion 4: *"A second startup with the same `elpa-user-dir` does not
   re-install (`:ensure` short-circuits on `elpa-installed-p`)"*).

**Point 3 is the assumption that breaks.** The design assumes the first install
*succeeds* and publishes the package, so that `elpa-installed-p` is true next time. Issue
[#261](https://github.com/fktpp2022/xemacs-git/issues/261) documents that the install
never publishes: the artifact downloads completely and the package directory never appears
under `elpa-user-dir`. When the install never publishes, `elpa-installed-p` stays false
forever, and the "second startup is free" property never holds — so **every** startup
pays the full index re-download. The design is not "synchronous at init"; it is
"one install at init, then free", and the *repetition* is a consequence of a separate
bug, not of the contract.

### 5.5 ADR 0001 — the trust half of the contract

`docs/adr/0001-allowlist-only-trust-for-unsigned-package-archives.md` fixes the trust
model (HTTPS + a flat per-package allowlist; no signatures, no checksums, no pinning).
It is the reason the repo's backend can say *"No new API"*: the client is deliberately
minimal, and §"Security & trust" of the milestone scope the allowlist as the only gate.
The ADR says nothing about timing or asynchrony.

## 6. Is there a supported way in THIS repo to make the install background?

**No.** There is no such facility today. What exists:

| Facility | Where | What it offers |
|---|---|---|
| `elpa--sync-await` | `lisp/elpa.el:220-246` | *"the **synchronous bridge** that lets the install pipeline use the async HTTP transport from ordinary code"* — spawns a coroutine, then loops `(async-scheduler-tick)` + `(sleep-for 0.01)` until it finishes. **Blocking by construction.** |
| `async-scheduler-tick`, `async-spawn-coroutine`, `async-coroutine-yield`, `actor-spawn-internal`, `actor-join-internal` | `src/async-scheduler.c:1077-1230` (DEFUNs) | The cooperative coroutine scheduler. **Capable of background work** — but nothing in `lisp/elpa.el` uses it to defer an install. |
| `await`, `async-let`, `async-yield` | `lisp/async-core.el` | Lisp-level async surface over the scheduler. Used by `lisp/elpa.el` only *inside* the synchronous bridge. |
| `actor-spawn`, `actor-send`, `actor-receive`, `actor-join` | `lisp/actor.el` | Actor model. **Not used by `lisp/elpa.el` at all.** |
| `http-get` / `http-download` | `lisp/async-http.el:6-30` | Async HTTP primitives. Used by `elpa.el` *through* `elpa--sync-await`. |

Searching `lisp/elpa.el` for any deferred/background install entry point: **none**. The
public surface is `elpa-install`, `elpa-installed-p`, `elpa-activate-all`,
`elpa-refresh-contents`, `elpa-package-info`, `elpa-version-join`. None of them can
return before the download completes.

The milestone docs say the same thing from the design side:

- `docs/planning/melpa-milestone-2.md` §5.3: *"no TTL and **no background refresh**."*
- `man/elpa.texi` §"Search Order": *"There is no time-to-live and **no background
  refresh**."*
- `docs/planning/use-package-milestone.md` §6: *"No new API."*

**Architecturally it is possible.** The repo has the scheduler, the coroutine API, the
actor model, and an async HTTP transport that writes bytes directly to disk without
materialising them in Lisp. A background install would need: (a) an `elpa-install`
variant that returns a handle instead of blocking; (b) a spawn into a coroutine that
drives the existing `elpa--install-1` pipeline; (c) a re-activation step when the
install completes (`elpa-activate-all` is already idempotent, `lisp/elpa.el:1047-1074`),
and (d) a place to run it — an idle timer, an `after-init-hook`, or the scheduler's own
tick. **None of that exists, and none of the design docs ask for it.** This is a gap, not
a decision.

### 6.1 Third-party and upstream-adjacent options (clearly NOT upstream `use-package`/ELPA)

- **`auto-package-update`** — third-party, on GNU ELPA. Upstream `use-package`'s own
  README recommends it for *keeping packages up to date*, precisely because `:ensure`
  does not do that (`README.md:891-903`). It is idle-timer based, so it does not block
  startup, but it is not upstream `use-package` and not part of GNU ELPA's core.
- **`elpaca`** — third-party (`progfolio/elpaca`), a package manager built around
  asynchronous downloads and a build queue. **Not** upstream `use-package`, **not** GNU
  `package.el`, and **not** vendored in this tree. It is also not a drop-in for this
  repo, whose trust model (ADR 0001) forbids the signature/checksum-free trust that
  elpaca's model implies for unsigned archives.
- **`straight.el`** — third-party; upstream's README names it as the one package manager
  that overrides `use-package-ensure-function` (`README.md:958-963`).

## 7. Sub-question: does `lisp/elpa.el`'s install path re-download the full archive index on every install, even when a cached index exists on disk?

**Yes — unconditionally, and the cache is written but never read by the install path.**
Here is the exact path, function by function.

### 7.1 The functions, and which path reads the cache

| Function | Line | Reads the on-disk cache? | Refreshes? |
|---|---|---|---|
| `elpa--index-cache-file` | `lisp/elpa.el:164-168` | — | Computes the cache path `~/.emacs.d/elpa/archives/<archive>/archive-contents`. |
| `elpa--cache-index` | `lisp/elpa.el:358-373` | no — **writes** | Parses ENTRIES, writes the raw index to the cache file, and registers the entries in the in-memory `elpa--archive-index-alist`. |
| `elpa-refresh-contents` | `lisp/elpa.el:375-403` | **no** | The HTTP branch (`:385-393`) **always** does `(elpa--http-get url …)` for `<archive>/archive-contents` and then `(elpa--cache-index …)`. The local-directory branch (`:394-401`) always re-reads the source file. **Never consults the cache.** |
| `elpa--index` | `lisp/elpa.el:322-335` | **YES** | Checks the in-memory alist; if absent, and the cache file is readable, parses the **cached** file and registers it; only if there is no readable cache does it call `elpa-refresh-contents`. |
| `elpa--consult-archive` | `lisp/elpa.el:337-346` | **no** | *"Refresh ARCHIVE once per install operation"*: if the archive is not in `elpa--install-refreshed-archives`, calls `(elpa-refresh-contents archive)` and marks it refreshed. **Never consults the cache.** |
| `elpa-package-info` | `lisp/elpa.el:348-356` | via `elpa--index` | Looks the package up in `(elpa--index archive)`. |
| `elpa-install` | `lisp/elpa.el:483-505` | **no** | Calls `(elpa-refresh-contents archive)` **unconditionally** at `:501`, then `(elpa--install-1 …)`. |
| `elpa--install-1` | `lisp/elpa.el:659-682` | via `elpa--resolve` → `elpa-package-info` → `elpa--index` | Resolves the top-level package; the in-memory alist is already populated by the refresh, so `elpa--index` hits the alist. |
| `elpa--resolve-dependency` | `lisp/elpa.el:523-551` | **no** — via `elpa--consult-archive` | Searches *every* archive in `elpa-archives` order, consulting each; each consulted archive is **refreshed** on first consultation. |

**The precise statement:** the *only* function that reads the on-disk cache is
`elpa--index`. `elpa--index` is reached from `elpa-package-info`, which is reached from
`elpa--resolve`, which is reached from `elpa--install-1` — but only **after**
`elpa-install` has already called `elpa-refresh-contents` and populated
`elpa--archive-index-alist`. So on the install path, `elpa--index`'s cache branch is
**dead**: the in-memory alist always answers first. The cache file is therefore
**write-only for the install path**.

Conversely, `elpa--consult-archive` — the function the *dependency* path uses — always
refreshes, and `elpa-refresh-contents`'s HTTP branch always re-fetches the **entire**
index over the network.

### 7.2 Measurement (offline, local-directory fixture, isolated `HOME`)

The network branch cannot be exercised without touching the network, so the measurement
uses the repo's own **local-directory** fixture, where "refresh" is a *file read* of the
same size and shape as the HTTP fetch of the whole index. Three probes, all run under
`HOME=/tmp/up-probe` with `elpa-user-dir` and the archives under `/tmp`:

**Probe A — cache read vs. install path.** Refresh a local archive once (so its cache
file exists), then **delete the archive's source `archive-contents`**, keeping the cache
intact, and reset the in-memory alist.

```
1. after refresh: cache exists = t
2. source deleted; cache still exists = t
3. elpa--index with empty alist -> 2 entries          <- read the ON-DISK CACHE
4. elpa-install with the source removed -> (ERR "ELPA archive not found: …/archive/archive-contents")
```

`elpa--index` **succeeds from the cache**; `elpa-install` **fails because it re-read the
source**. Decisive: the install path does not use the cache.

**Probe B — a single install re-downloads every consulted archive's index.** Two local
archives: "a" holds `needsqueue` (which requires `queue`), "b" holds `queue`. Both caches
are warmed, then **poisoned** by overwriting each cache file with the sentinel string
`SENTINEL-DO-NOT-TOUCH`. A single `elpa-install 'needsqueue` is then run with the
in-memory alist reset:

```
3. elpa-install 'needsqueue -> (ERR "Package artifact not found: …/b/queue-0.2.tar")
4. archive a: sentinel survived (cache used) = nil
5. archive b: sentinel survived (cache used) = nil
```

**Both** sentinels were overwritten — i.e. **both** archives' index caches were rewritten
during the **one** install. (The install then failed only at the artifact-download step,
which is expected: the probe fixtures contain no tarballs.)

**Probe C — counting the refreshes.** With `elpa-refresh-contents` wrapped by a counter
(`fset`, calling through to the original), the same two-archive install yields:

```
refresh count during ONE install = 2
refresh order (most recent first) = ("b" "a")
```

**Two full index downloads for one install** — one for the top-level archive
(`elpa-install` → `elpa-refresh-contents`, `lisp/elpa.el:501`) and one for the dependency
archive (`elpa--resolve-dependency` → `elpa--consult-archive` → `elpa-refresh-contents`).
With MELPA (≈2.6 MB index, per issue #260's measurement) plus GNU ELPA configured, a
single `:ensure` miss can therefore cost **two** full index downloads before any artifact
is fetched.

**Probe D — the per-session contrast with GNU.** Two *separate* installs (as two separate
`:ensure` forms would do), one archive, both packages in that archive's index:

```
refreshes for TWO separate installs = 2
refresh order (most recent first) = ("a" "a")
```

**Two installs, two index downloads.** GNU's equivalent costs **one**: after the first
`package-refresh-contents`, `package-archive-contents` is populated, so the second
`:ensure` finds its package already in the cached index and goes straight to
`package-install` without touching the network (§3.1). This repo's `elpa-install` has no
such short-circuit — it re-downloads the whole index for every install. With *N*
uninstalled `:ensure` forms in an init file, that is **N** full index downloads (upstream:
**1**).

### 7.3 So: inherent, or avoidable?

**Avoidable — this is an implementation choice, not a design requirement.** The reasoning:

- The **stated** reason for refresh-before-install is *"A cached index is never trusted for
  a rolling archive: old artifacts 404, so a stale cache can point at a dead download"*
  (`docs/planning/melpa-milestone-1.md` §3.2). That argument is about the **staleness of
  the index**, not about the **cost of re-fetching it**. It is satisfied by *any* policy
  that guarantees the index is not older than the artifact it names — a TTL, a
  per-artifact 404-retry-then-refresh, or a refresh triggered by a failed artifact fetch
  rather than before every install.
- The argument applies to **MELPA**, a rolling archive. `elpa-refresh-contents` applies it
  to **every** archive, including **GNU ELPA**, whose artifacts do not 404 — so the
  GNU ELPA index is re-downloaded on every install for a reason that does not apply to it.
- GNU Emacs solves the identical problem differently: the startup path reads the
  **cached** index from disk and never re-downloads it (`package-read-all-archive-contents`
  → `package-read-archive-contents` → `insert-file-contents` on the local
  `archive-contents`; `package.el:1553-1559`, `1523-1538`, §3.1), and
  `package-refresh-contents` populates `package-archive-contents` so that a **second**
  install in the same session consults that in-memory index instead of re-downloading.
  Measured contrast: §7.2 Probe D — two installs here cost **2** index downloads; GNU's
  cost **1**.
- The cost is **unbounded in frequency**: "no TTL" means the index is re-fetched on
  *every* install operation, and §7.2 Probes C and D show one install can trigger *two*
  fetches and *N* installs trigger *N* fetches.

**What is genuinely inherent** is the *synchronous* nature of the install call: the
`:ensure` backend must call `elpa-install` and `elpa-install` must publish the package
before the `:config` body can run, so the foreground blocking is structural **given the
current contract**. But the *magnitude* of the blocking — a full multi-megabyte index
re-download on every startup — is **not** required by the contract, and it is not what
the contract asked for (§5.2: the miss path was supposed to be "one `elpa-install` call",
with the second startup free).

**Therefore the two costs should be separated, because they have different owners:**

| Cost | Owner | Status |
|---|---|---|
| The install blocks startup (synchronous call) | the `:ensure` contract, inherited from upstream `use-package` | **by design**, upstream and here alike |
| The install re-downloads the whole index every time | `lisp/elpa.el`'s `elpa-install` / `elpa-refresh-contents` | **an implementation choice**, not a contract requirement, and not what the freshness rationale requires |
| *N* installs cost *N* index downloads (no in-memory short-circuit) | `lisp/elpa.el` — GNU's `package-archive-contents` has no analogue here | **an implementation choice**; measured: 2 installs → 2 downloads, where GNU does 1 (§7.2 Probe D) |
| Two index downloads per install (dependency archives) | `elpa--consult-archive` refreshes every consulted archive | **an implementation choice**; GNU's model refreshes nothing during startup |
| The install repeats on *every* startup | issue #261 (install never publishes) | **a separate bug**; once fixed, `elpa-installed-p` short-circuits and the "second startup is free" property of §13.1 holds |

## Measured facts

- **Macroexpansion shape** (this tree's build, `build/bin/xemacs -batch`, isolated
  `HOME=/tmp/up-probe`, nonexistent package name, expansion only — never evaluated):
  - `(use-package zzz-no-such-pkg :ensure t)` expands to a `progn` whose **first** form is
    `(use-package-ensure-elpa (quote zzz-no-such-pkg) (quote (t)) (quote nil))`, followed
    by the `require` and the `:catch` guard.
  - `(use-package zzz-no-such-pkg :ensure t :defer t :commands foo)` expands to a `progn`
    whose **first** form is the same `use-package-ensure-elpa` call, followed by the
    `autoload` form; the install is **not** wrapped in `eval-after-load`.
  - `(use-package zzz-no-such-pkg :ensure t :defer t :config (setq foo 1))` expands to
    `(progn (use-package-ensure-elpa …) … (eval-after-load 'zzz-no-such-pkg (setq foo 1)) …)`
    — the install stays outside the deferred region.
  - `(use-package zzz-no-such-pkg :ensure t :defer 5)` expands to
    `(progn (use-package-ensure-elpa …) … (run-with-idle-timer 5 nil #'require …) …)` —
    the *load* is deferred; the install is not.
  - Runtime values in this tree: `use-package-ensure-function` = `use-package-ensure-elpa`;
    `use-package-ensure-elpa` resolves to `use-package-ensure-elpa-xemacs`;
    `use-package-keywords` = `(:pin :ensure :disabled :load-path :requires :defines
    :functions :preface :if :when :unless :no-require :catch :after :custom :custom-face
    :bind :bind* :bind-keymap :bind-keymap* :interpreter :mode :magic :magic-fallback
    :hook :commands :autoload :init :defer :demand :load :config :diminish :delight)` —
    `:ensure` is second, `:defer` is 28th.
- **`elpa.el` cache behaviour** (offline, local-directory fixture, isolated `HOME`):
  - `elpa--index` with an empty in-memory alist returns the **cached** entries (2 entries
    read from `~/.emacs.d/elpa/archives/gnu/archive-contents` under `/tmp`).
  - `elpa-install` with the archive's **source** index deleted but the cache intact fails
    with `"ELPA archive not found: …"` — proving the install path re-reads the source.
  - One install across two archives **overwrites both** cache files (sentinel test) and
    performs **2** `elpa-refresh-contents` calls (counter test).
  - **Two** separate installs of two packages in one archive perform **2** refreshes —
    where GNU's equivalent performs **1** (`package-archive-contents` is populated by the
    first refresh, so the second `:ensure` goes straight to `package-install`).
- **Vendored-vs-upstream identity** (MD5 against `jwiegley/use-package` `master`
  `2f09ce19`): `use-package.el`, `use-package-ensure.el`, `use-package-bind-key.el`,
  `use-package-diminish.el`, `use-package-delight.el` **identical**;
  `use-package-core.el` differs only in `defsubst`→`defun`, an `eval-after-load` wrapper
  around `font-lock-add-keywords`, and one `display-warning` `(ignore …)` removal.
- **ELPA manual availability**: `https://elpa.gnu.org/manual/` → **HTTP 404**;
  `https://elpa.gnu.org/manual/elpa/` → **HTTP 404**; Wayback
  (`archive.org/wayback/available?url=elpa.gnu.org/manual/elpa/`) →
  `{"archived_snapshots": {}}`. **Not retrievable; claims about its contents are
  unverified.**

## Sources

**Upstream `use-package`** — `jwiegley/use-package`, branch `master`, HEAD
`2f09ce195f86c29aeb165c566398fae9b799793a` (archived 2025-08-23; last content commit
`a6e856418d2ebd053b34e0ab2fda328abeba731c`, 2023-04-27). Read: `use-package-ensure.el`
(esp. `:153-196`), `use-package-core.el` (`:71-103` keyword order, `:703-728`
`use-package-process-keywords`, `:1383-1395` `:defer` handler, `:1592-1611`
`use-package-core` macro), `use-package.el`, `use-package.texi` (§"Loading Packages",
§"Loading basics", §"Deferring package loading", §"Installing packages"),
`README.md` (§"Package installation"), `NEWS.md`. Issues consulted: #608, #810, #977,
#988 (with comments).

**GNU Emacs** — `emacs-mirror/emacs`: branch `master`, `lisp/emacs-lisp/package.el`,
`lisp/emacs-lisp/package-activate.el` (`:270-290`, `:440-474`),
`lisp/startup.el` (`:1545-1580`) and `lisp/use-package/use-package-{core,ensure}.el`
(GNU's own copy of `use-package`; `use-package-ensure.el:38-42`, `:174-185`,
`use-package-core.el:71-74`, `:689-692` on master); branch `emacs-31`,
`lisp/emacs-lisp/package.el` (`:1284-1330`, `:1523-1538`, `:1547-1559`, `:1578-1605`,
`:1714-1735`, `:1984-2066`, `:2068-2073`, `:2094-2152`); branch `emacs-29` and
`emacs-30`, `lisp/startup.el` (both call `package-activate-all`, lines 1387 and 1408) and
`lisp/emacs-lisp/package.el` (`:1858-1865` / `:1847-1854` for the pre-Emacs-31
`package-refresh-contents` interactive spec); `etc/NEWS.29`, `etc/NEWS.30`, `etc/NEWS.31`.
Manual: `https://www.gnu.org/software/emacs/manual/html_node/emacs/Packages.html`,
`…/Package-Installation.html`, `…/Package-Menu.html`, `…/Early-Init-File.html`;
`https://www.gnu.org/software/emacs/manual/html_node/elisp/Packaging.html`,
`…/elisp/Package-Information.html`, `…/elisp/Startup-Summary.html`.
**Not retrieved**: `https://elpa.gnu.org/manual/` and `https://elpa.gnu.org/manual/elpa/`
(both HTTP 404; no Wayback snapshot; see §3.6). ELPA's surviving published pages
(`https://elpa.gnu.org/contributing.html`, `https://elpa.gnu.org/about.html`) cover
archive policy, not installation behaviour. The node name "Library Indexing" and a
`package-activated` **hook** do not exist in any upstream Emacs manual or source — see
§3.6 and §3.5 respectively.

**This repo** — `lisp/use-package.el`, `lisp/use-package-core.el`,
`lisp/use-package-ensure.el`, `lisp/use-package-xemacs.el`, `lisp/elpa.el`
(`:29-31`, `:164-168`, `:220-246`, `:322-346`, `:348-373`, `:375-403`, `:459-505`,
`:523-551`, `:659-682`, `:1047-1074`), `lisp/async-core.el`, `lisp/actor.el`,
`lisp/async-http.el`, `lisp/startup.el` (`:777-786`, `:1719-1744`),
`src/async-scheduler.c` (`:1077-1230`),
`docs/planning/use-package-milestone.md` (§1, §3, §4, §6, §10, §13.1),
`docs/planning/melpa-milestone-1.md` (§3.2), `docs/planning/melpa-milestone-2.md` (§5.3),
`docs/adr/0001-allowlist-only-trust-for-unsigned-package-archives.md`, `man/elpa.texi`
(§"Search Order", §"Activation at Startup"), `docs/research/lexbind-c-surface.md` (house
style). Issues #260, #261, and tickets #63, #66, #68.
