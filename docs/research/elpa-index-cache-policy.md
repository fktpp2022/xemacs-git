# ELPA Index Cache Policy: TTL vs 404-Retry vs Session-Cache

Research findings for [issue #272](https://github.com/fktpp2022/xemacs-git/issues/272)
("[Research] Index cache policy: TTL vs 404-retry vs session-cache").

Sources consulted (all read in full or in the cited regions):

- **Primary source**: `lisp/elpa.el` (all functions: `elpa-refresh-contents`, `elpa--index`, `elpa--consult-archive`, `elpa-install`).
- **Research doc**: `docs/research/use-package-ensure-synchronous-install.md` (§7, §13.1, §5.3).
- **Planning docs**: `docs/planning/melpa-milestone-1.md` §3.2, `docs/planning/melpa-milestone-2.md` §5.3.
- **Manual**: `man/elpa.texi` (§"Refreshing the Index", §"Search Order").
- **ADR**: `docs/adr/0001-allowlist-only-trust-for-unsigned-package-archives.md`.
- **Issues**: #271 (map), #272 (this ticket), #274 (grilling), #31 (MELPA archive mechanics).
- **Tests**: `tests/automated/elpa-tests.el` (offline, network-free, local-directory fixture).

---

## Current Behavior

`lisp/elpa.el`'s index-fetching logic is defined by three key functions:

1. **`elpa-refresh-contents`** (`lisp/elpa.el:375-403`): Always re-fetches the index over the network (for HTTP archives) or re-reads the source file (for local directories). **Never consults the on-disk cache.** The result is written to `elpa--index-cache-file` (`lisp/elpa.el:358-373`).

2. **`elpa--index`** (`lisp/elpa.el:322-335`): **The only function that reads the on-disk cache.** If the in-memory `elpa--archive-index-alist` is empty and the cache file is readable, it parses the cached file. Otherwise, it calls `elpa-refresh-contents`.

3. **`elpa--consult-archive`** (`lisp/elpa.el:337-346`): Used by dependency resolution. Refreshes the archive **unconditionally** on first consultation during an install operation, then marks it as refreshed.

4. **`elpa-install`** (`lisp/elpa.el:483-505`): Calls `elpa-refresh-contents` **unconditionally** at L501 before any resolution.

**Result**: The install path **never uses the cache** — it always refreshes. The cache is write-only for the install path. The `elpa--index` function's cache-reading branch is **dead code on the install path** because `elpa-refresh-contents` always populates the in-memory alist first.

This is confirmed by the research doc (§7.1, §7.2): the cache is **write-only for the install path**, and **two separate installs cost two index downloads** where GNU's equivalent costs one.

---

## The Freshness Rationale

The rationale for "refresh-before-install" is stated explicitly in multiple places:

- `docs/planning/melpa-milestone-1.md` §3.2: *"A cached index is never trusted for a rolling archive: old artifacts 404, so a stale cache can point at a dead download."*
- `man/elpa.texi` §"Refresh": *"MELPA is a rolling-release archive, so `elpa-install` refreshes the index before resolving... A cached index is never trusted for a rolling archive: old artifacts 404, so a stale cache can point at a dead download."*
- `lisp/elpa.el` header (L28-31): *"MELPA is a rolling-release archive, so `elpa-install` refreshes the index before resolving, installs the build currently advertised, and may replace an older installed build."*

The rationale is specifically about **MELPA's rolling-release nature** — old artifacts are deleted and 404. The research doc (§7.3) notes this rationale applies to MELPA but the implementation applies it to **every archive**, including GNU ELPA whose artifacts do not 404.

---

## The Three Options

### A) TTL (time-to-live)

Refresh the index if the cached copy is older than N minutes.

### B) 404-retry

Trust the cached index; if an artifact 404s during download, refresh the index once and retry.

### C) Session-cache

Cache the index in memory for the session; a second `:ensure` for a different package finds its package already in the cached index and goes straight to install (no network).

---

## Constraint Analysis

| Constraint | A) TTL | B) 404-Retry | C) Session-Cache |
|---|---|---|---|
| **Rolling-release freshness** (MELPA artifacts deleted → stale index points to dead URL) | **PASS** — TTL ensures the index is periodically refreshed. If N minutes is reasonable (e.g., 24h), a stale index is unlikely to point to a deleted artifact. | **PASS** — The cache is trusted until a 404 forces a refresh. This satisfies the "stale cache 404s" concern directly. | **FAIL** — Session-cache never refreshes the index on disk. A stale index from a previous session persists. If MELPA deleted an artifact yesterday, the session-cache from today still points to it. |
| **No network on the "already installed" path** (when `elpa-installed-p` is true, `:ensure` returns immediately — zero network) | **PASS** — TTL only triggers a refresh when an install is *attempted* (i.e., `elpa-installed-p` is false). If the package is already installed, `elpa-install` is never called, so no refresh, no network. | **PASS** — Same as TTL. The 404-retry only happens during an artifact download, which only happens when installing. If the package is already installed, no network. | **PASS** — Session-cache is in-memory only. No network on the installed path. |
| **Minimal and testable** | **MODERATE** — Requires adding a timestamp to cache files and a time-comparison logic. Testable with mocked time or by manipulating file mtime. | **MODERATE** — Requires hooking the artifact download path to detect 404s and trigger a refresh. Testable with a fixture that returns 404. | **SIMPLE** — Already partially implemented: `elpa--index` already has an in-memory alist. Session-cache mainly needs to avoid calling `elpa-refresh-contents` on every install. |

### Detailed Failure Modes

**TTL:**
- The freshness rationale says *"a stale cache can point at a dead download."* TTL doesn't guarantee the index is fresh relative to *specific artifacts* — it's age-based, not content-based. A 1-minute-old index could still point to a deleted artifact if MELPA deleted it 30 seconds ago. However, in practice MELPA's index is rebuilt continuously, so a reasonable TTL (e.g., hours) makes this risk very small.
- **Does TTL violate "no network on the already-installed path"?** No. TTL only refreshes when `elpa-install` is called (i.e., when a package is *not* already installed). The "already installed" path short-circuits at `elpa-installed-p` before any refresh is attempted.

**404-Retry:**
- The freshness rationale is satisfied **directly**: the cache is trusted until it's proven wrong (by a 404). This is the most faithful implementation of *"a stale cache can point at a dead download"* — you only refresh when the dead download actually happens.
- **Limitation**: 404 is not the only failure mode. A stale index could point to an artifact that returns 200 but is actually corrupted or deprecated. Also, MELPA could return 410 (Gone), 403 (Forbidden), or 301 (Redirect) — should any of these trigger a refresh? The current code treats only 404 specially (`elpa--http-check-status` at L249-257). A 404-retry policy would need to decide: refresh on *any* non-200, or only on 404? The research doc's rationale specifically mentions 404, so limiting to 404 is defensible.
- **What about a stale but existing artifact URL that returns 200?** This is the fundamental weakness of 404-retry: if the artifact still exists (200), the cache is never refreshed, even if it's pointing to an old/deprecated version. This is acceptable if the goal is *"don't 404"* rather than *"always have the latest"*.

**Session-Cache:**
- **Fails freshness entirely.** Session-cache is orthogonal to the rolling-release problem. It addresses the *"N installs cost N index downloads"* inefficiency (measured in §7.2 Probe D) but does nothing to address the *"stale cache points at dead download"* concern. A session-cache from yesterday still has yesterday's index.
- Session-cache could be **combined** with TTL or 404-retry (i.e., cache in memory *and* refresh on TTL/404), but as a standalone policy it fails the freshness constraint.

---

## Comparison with GNU Emacs

GNU's `package.el` approach (§3.1 of the research doc):

1. At startup, `package-activate-all` reads the **cached** index from disk (`package-read-archive-contents` → `insert-file-contents` on `archives/<name>/archive-contents`).
2. `package-refresh-contents` populates `package-archive-contents` (the in-memory alist).
3. A **second** `:ensure` in the same session finds the package already in `package-archive-contents` and goes straight to `package-install` — **no second index download**.
4. GNU refreshes the index **at most once per session** (when `package-archive-contents` is empty).

GNU's model is effectively a **session-cache** + **lazy-once** refresh. The difference from this repo is that GNU's startup path *uses* the cache (reads from disk), while this repo's install path *never* uses the cache (always refreshes).

GNU's approach satisfies "no network on the already-installed path" (startup reads cache, doesn't refresh) and "minimal refreshes" (once per session). But GNU does **not** have a TTL or 404-retry mechanism — it trusts the cached index indefinitely until the user explicitly calls `package-refresh-contents`.

---

## Recommendation

**Option B (404-retry) combined with a session-level in-memory cache (like C, but with TTL/404 as the refresh trigger).**

### Why 404-retry over TTL?

1. **Faithfulness to the rationale.** The freshness rationale is *"old artifacts 404, so a stale cache can point at a dead download."* 404-retry implements this *directly*: the cache is trusted until a 404 proves it stale. TTL is an approximation — it refreshes on a time schedule regardless of whether the cache is actually stale.

2. **No unnecessary network calls.** TTL refreshes on a schedule, even if the cache is still valid. 404-retry only refreshes when a 404 is actually encountered. For a user whose index is already fresh, 404-retry adds **zero** network overhead.

3. **Testable.** The 404 path is already exercised in the test suite (`elpa--http-check-status` signals on 404). A 404-retry implementation would add a "refresh-on-404" branch in the artifact download path, which can be tested with a fixture that returns 404.

### Why combine with session-cache?

The research doc (§7.2 Probe D) measures that **two separate installs cost two index downloads** where GNU's cost is one. A session-level in-memory cache (tracking which archives have been refreshed in the current process) would eliminate this redundancy without adding complexity. This is essentially what `elpa--install-refreshed-archives` already does *per install operation* — it just needs to persist across the session (or at least across multiple `:ensure` forms in the same init file evaluation).

### Implementation Sketch

1. **In-memory session cache**: `elpa--session-refreshed-archives` (or extend `elpa--install-refreshed-archives` to persist across install calls in the same session).
2. **404-retry in artifact download**: In `elpa--acquire-artifact` (L698-723), if the HTTP download returns 404, call `elpa-refresh-contents` for that archive and retry the download once.
3. **TTL is not needed.** 404-retry handles the rolling-release concern without the overhead of scheduled refreshes.

This approach satisfies all three constraints:

- **Freshness**: 404-retry ensures the cache is refreshed when it's actually stale (artifact 404s).
- **No network on installed path**: `elpa-installed-p` short-circuits before any refresh or download.
- **Minimal and testable**: The changes are localized to `elpa--acquire-artifact` and the session-cache tracking. Both paths are testable with the existing fixture infrastructure.

---

## Open Uncertainties

1. **What HTTP status codes should trigger a refresh?** The current code treats only 404 as a "not found" error. Should 410 (Gone), 403 (Forbidden), or 301 (Redirect) also trigger a refresh? The research doc's rationale specifically mentions 404, so limiting to 404 is the minimal choice. A 410 is semantically similar to 404 (resource permanently gone), so it could be included.

2. **TTL interval if TTL is chosen.** If TTL were chosen, what N? 1 hour? 24 hours? 7 days? The research doc doesn't specify, and GNU's `package.el` doesn't use TTL. This is an open design decision.

3. **Session-cache scope.** Should the session cache persist across Emacs restarts (i.e., be backed by the on-disk cache) or be purely in-memory? The current on-disk cache *is* the session cache in GNU's model. In this repo, the on-disk cache is write-only for the install path, so a session-cache would need to be in-memory-only (or the cache-reading path in `elpa--index` would need to be used more broadly).

4. **Interaction with `elpa--consult-archive`.** Currently, `elpa--consult-archive` refreshes on first consultation per install operation. If a session-cache is added, should `elpa--consult-archive` check the session cache first and skip the refresh if the archive was already refreshed in this session? This is the key optimization that would reduce N installs to 1 refresh.

---

*Written by Claude Code as research for issue #272.*
