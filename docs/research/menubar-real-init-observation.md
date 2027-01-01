# Real-init observation of the #281 blank-menubar window

Findings for [issue #286](https://github.com/fktpp2022/xemacs-git/issues/286), child of the fix map
[#283](https://github.com/fktpp2022/xemacs-git/issues/283), parent bug
[#281](https://github.com/fktpp2022/xemacs-git/issues/281). This closes the gap left by
research [#284](https://github.com/fktpp2022/xemacs-git/issues/284), which measured
synthetic init files only: here the **real init file** (exact copy under a scratch `HOME`)
was driven on the current tree, including the real network-wait path (live MELPA index
fetch).

Raw artifacts: `docs/research/menubar-real-init-observation/` (sampler logs
`run{1,2,3}-sampler.txt`, init timelines `timeline{2,3}.txt`, the map-time frame capture
`map-top.png`, and the tools: `sampler.c` — 60 ms-tick X-ink sampler; `snap.c` — first-map
PNG capture; `probe-require.el` — GUI require timing).

## Setup

- Build: `build-gtk/bin/xemacs` (2026-12-31 12:28, includes the initial-frame-position fix
  `69963ff2d`; `-geometry 80x30+100+50` lands at `+68+18`, i.e. requested position minus the
  32 px CSD shadow margin), GTK backend, WSLg/XWayland, `DISPLAY=:0`.
- Scratch `HOME`s holding an exact copy of `~/.xemacs/` (init.el, custom.el, cnfonts
  profiles) and `~/.emacs.d/elpa/` (MELPA index cache, `cnfonts-20251223.636`).
- Ink sampling: `sampler.c` ticks every 60 ms and reads four bands of the frame with
  `XGetImage` — title bar (rows 32–58), menubar (59–95), toolbar/text area (105–180), and
  modeline/echo (bottom 45 rows) — reporting ink pixels and merged word clusters per band
  (same 8 px merge as `tests/menubar-gtk-probe.c`). Milestone stamps: epoch
  `(float-time)` writes by an instrumented copy of the init (identical forms, stamps added).
- Network on the day: direct `https://melpa.org` reachable at ~18 KB/s (full 2.6 MB
  `archive-contents` ≈ 2.5 min).

## Answers to the ticket's questions

### 1. How long is the menubar blank, and when does it paint?

**Installed state (the normal startup; run 1 pure, run 2 instrumented):** the frame maps at
**+0.30 s** after exec with the menubar band **blank** (only 2 thin edge clusters of ink,
no labels), and the menubar labels paint at **+2.43 s** — together with the toolbar icons,
text area and modeline, at the first redisplay after init. Blank-menubar span: **~2.1 s**
(map → paint). Milestones (run 2, exec = 0):

| milestone | Δ from exec |
|---|---|
| frame viewable (menubar blank) | +0.30 s |
| init.el starts | +0.29 s |
| `(require 'cnfonts-xemacs)` done | +0.31 s |
| use-package form (expand + `:ensure` + load cnfonts) | +0.31 s → **+1.36 s** |
| `cnfonts-enable` | +1.37 s (11 ms) |
| `cnfonts-set-font` | +1.42 s (48 ms) |
| init-file-end | +1.42 s |
| `after-init-hook` | +1.83 s |
| **menubar painted** | **+2.12 s** (run 1: +2.43 s) |

The frame paints once, at the first redisplay after init — never during it.

**Map-time pixel state (`map-top.png`, captured at first viewable tick):** the title bar IS
painted at map — window buttons plus the title text (clusters at x 0–53, 298–432, 606–730 on
the 731 px frame) — while the menubar band is flat grey with **no labels** and the text area
is unpainted. So #281's "completely blank menubar" is precisely: everything except the GTK
titlebar waits for the first redisplay-driven draw cycle.

### 2. Busy compute or network wait — and does the wait yield?

**The blank span is entirely busy compute. The network wait does not stay blank.**

Installed state, the 2.1 s blank decomposes as:

- pre-init startup (frame creation): 0.30 s
- the `use-package cnfonts` form: 1.05 s — dominated by `(require 'cnfonts)`, which takes
  **1.062 s under the GUI device** (font queries in the package's top-level setup) vs
  **0.108 s in batch** (measured by `probe-require.el`); use-package macroexpansion is 0.000 s
  and the ensure check short-circuits (`use-package-ensure-elpa-xemacs` calls
  `elpa-installed-p`, which hits the local installed dir — **no network at all**)
- `cnfonts-enable` + `cnfonts-set-font`: 0.06 s (the font application itself is cheap)
- loading `custom.el` after the init file: **0.41 s** — a 192-byte file whose
  `custom-set-variables`/`custom-set-faces` take 0.405 s to evaluate (measured in batch);
  this is the whole init-file-end → `after-init-hook` gap. Not GC: a forced
  `garbage-collect` there takes 0.059 s (run 3 stamp).
- post-init command-line-1 → first redisplay: ~0.28 s

**Network-wait path (run 3: `cnfonts-20251223.636` removed from the scratch elpa dir, so
`:ensure` takes the real `elpa-install` → live MELPA index fetch, 159 s):** the frame
**paints at +1.30 s — during the fetch** (`elpa--sync-await` runs `(redisplay)` on tick 0
and every 50 ticks), shows the echo message
`ELPA: fetching package index from https://melpa.org/packages/archive-contents...`, and
**stays painted and interactive for the whole 159 s wait**: an XTest click on the File label
93 s into the wait opened the populated 280x455 File menu popup; Escape dismissed it.
Desktop screenshots taken mid-wait and post-init visually confirm the painted menubar with
all 8 labels (not committed — they capture the whole desktop; the X-window-only capture
`map-top.png` is committed). Timeline: fetch+install+load = 159.2 s, then
enable 9 ms + set-font 50 ms + custom.el 0.46 s, after-init-hook at +160.0 s, and the
cnfonts font application resizes the frame 731x635 → 806x810 at +160.1 s with the menubar
repainted (`menu=3397/11`).

### 3. How the real init differs from the sleeping synthetic of #284

The real init **never yields** when the package is installed — no sleeps, no awaits, no
`sit-for` — so the frame stays blank until the first post-init redisplay, exactly like
#284's tight busy-compute synthetic. #284's sleeping synthetic paints because sleeping
yields to the event loop; the real init only yields on the elpa network path, and there
`elpa--sync-await`'s periodic `(redisplay)` paints the frame ~1 s into the wait.

## What this means for the fix decision (#285)

- **Option C's premise is confirmed**: the network-wait path (the `use-package :ensure`
  await loop) already keeps the frame painted *and interactive*; it is not a blank-window
  contributor beyond the first ~1 s.
- **Option D's premise is confirmed**: the blank window in the normal (installed) case is
  fully explained by busy compute; no unexplained residual.
- Therefore the blank window that #281 actually sees is: *map → first redisplay after
  init*, all busy compute, and a single pre-`load-init-file` paint (option A:
  `(sit-for 0)` after `init-menubar-at-startup`, `lisp/startup.el:769`) would eliminate it
  in the installed case, while the network case is already painted by elpa's awaits.
  Yields during init (option B) would additionally keep repaints flowing during long busy
  inits, at the cost of init-semantics changes; nothing observed here makes them necessary
  for the reported symptom.
- The menubar band at map being grey with no labels (while the titlebar is painted) also
  confirms the widget-paint latency reading of #284: this is a draw-cycle problem, not a
  menubar-content problem.
