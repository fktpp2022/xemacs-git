# Is a menubar update or redisplay during normal-top-level safe?

Research findings for the question behind [issue #284](https://github.com/fktpp2022/xemacs-git/issues/284),
child of the fix map [#283](https://github.com/fktpp2022/xemacs-git/issues/283) and the root cause
diagnosis for [issue #281](https://github.com/fktpp2022/xemacs-git/issues/281) ("GTK menubar blank
during startup"). Scope: **what the XEmacs redisplay engine assumes** about when it runs and
whether anything between `frame-initialize` and `load-init-file` is not yet initialized; **what
GNU Emacs does** for the equivalent case; **whether a bare `update_frame_menubars` call is safe**
there. Also records a **correction to the #281/#284 premise**, verified against the code and by
measurement on this tree.

Sources consulted (read in full or in the cited regions):

- **This repo**: `src/redisplay.c`, `src/redisplay.h`, `src/menubar.c`, `src/menubar-gtk.c`,
  `src/menubar-x.c`, `src/frame.c`, `src/frame-gtk.c`, `src/frame-impl.h`, `src/window.c`,
  `src/window-impl.h`, `src/specifier.c`, `src/event-stream.c`, `lisp/startup.el`,
  `lisp/frame.el`, `lisp/menubar.el`, `lisp/menubar-items.el`, `lisp/dumped-lisp.el`,
  `lisp/loadup.el`, `lisp/subr.el`, `lisp/elpa.el`.
- **GNU Emacs**: `emacs-mirror/emacs`, branch `master`, fetched from
  `raw.githubusercontent.com/emacs-mirror/emacs/master` on 2026-12-31: `src/xmenu.c`,
  `src/xfns.c`, `lisp/startup.el`, `lisp/frame.el`. No local GNU Emacs installation exists on
  this machine (`/usr/share/emacs` has only `site-lisp`; no `emacs` binary).
- **Measurements** (this tree's own builds, no repo files modified, scratch `HOME` under `/tmp`):
  - batch probes of the dump state of `build/bin/xemacs` and `build-gtk/bin/xemacs`;
  - GUI runs of `build-gtk/bin/xemacs` under `DISPLAY=:0` with a scratch init file, plus the
    X-level probe `tests/menubar-gtk-probe.c` (taken from branch `fix/gtk-menubar-hover`, built
    standalone under `/tmp`) whose `items Y0 Y1` subcommand reads the mapped frame with
    `XGetImage` and reports ink clusters (label text) per band.

## Bottom line

1. **Redisplay is safe after `frame-initialize`.** The one hard guard, `assert (f->init_finished)`
   in `redisplay_frame` (`src/redisplay.c:6971`), is already satisfied: `f->init_finished = 1` is
   set at the end of `Fmake_frame` (`src/frame.c:972`) before `make-frame` returns to
   `frame-initialize` (`lisp/startup.el:752`). Faces, specifier caches, glyph/face cachels and the
   window tree are all in place by then. XEmacs already performs a full redisplay *during*
   `load-init-file` today: `elpa--sync-await` calls `(redisplay)` every 50 ticks while a
   `use-package :ensure` transfer is awaited (`lisp/elpa.el:223-224`, `:254-255`; `redisplay` is
   the `(sit-for 0)` shim at `lisp/subr.el:2505-2510`).
2. **GNU Emacs builds the menubar at frame creation, in C, before the frame is mapped.** Its
   `initialize_frame_menubar` (`src/xmenu.c:1268`) is called from `Fx_create_frame`
   (`src/xfns.c:5433`) and calls `set_frame_menubar (f, true)`, which rebuilds the widget from
   `menu_bar_items` (the keymaps) — the comment says it runs "before the first chance to redisplay
   the frame... so that the window is mapped with the menubar already there instead of us tacking
   it on later". GNU has no early forced redisplay for the menubar; the frame is created
   (`frame-initialize`, `lisp/frame.el:414-445`, called at `lisp/startup.el:1620`) before the init
   file is loaded (`startup--load-user-init-file`, `lisp/startup.el:1647`).
   **XEmacs's GTK code has the same design, with a near-verbatim comment**
   (`gtk_initialize_frame_menubar`, `src/menubar-gtk.c:1325-1334`).
3. **A bare `update_frame_menubars` is safe outside redisplay.** It is in fact already called
   during every `make-frame`, before the frame is mapped: the `menubar-visible-p` specifier's
   frame-level caching callback `menubar_visible_p_changed_in_frame` (`src/menubar.c:125-130`)
   calls `update_frame_menubars (f)`, and the specifier-cache recompute that fires it runs at
   `src/frame.c:932`, after the frame widgets exist (`src/frame.c:928-931`). The GTK backend's
   rebuild path (`set_frame_menubar (f, 0)`) is written to be entered with any current buffer
   (GCPRO + `record_unwind_protect (Fset_buffer, ...)`, `src/menubar-gtk.c:1304-1315`) and does
   not require the frame to be mapped.
4. **Correction to the #281/#284 premise.** The diagnosis the ticket carries — that
   `current-menubar` is still nil when `gtk_initialize_frame_menubar` runs because
   `menubar-items.el` is not preloaded — **does not hold on this tree**. `menubar-items.el` is
   preloaded via `lisp/dumped-lisp.el:63` (`(if (featurep 'menubar) '("menubar" "menubar-items" "font-menu"))`,
   loaded by `lisp/loadup.el:113,117`); the dump's default for `current-menubar` is non-nil (the
   default menubar, 9 top-level entries), verified by probe on both builds and at `make-frame`
   entry in the GUI; and the initial GTK frame is built with a populated, shown menubar at
   creation (`set_frame_menubar (f, 1)` reads `Fsymbol_value (Qcurrent_menubar)` — non-nil — and
   `gtk_create_widgets` calls `gtk_widget_show_all`, `src/frame-gtk.c:1079-1084`). Measurements
   show the menubar labels painted during a slow init with **no redisplay at all**, and the frame
   (menubar included) staying unpainted only while Lisp computes without yielding to the event
   loop. The residual blank window in #281 is therefore GTK paint/event-loop latency, not a
   menubar-rebuild dependency — with the caveats in §5.

---

## 1. What the redisplay engine assumes about when it runs

### 1.1 The guards, and why they are satisfied after `frame-initialize`

`command-line` (`lisp/startup.el:719-818`) runs, in order:

- `make-device` (`:748`),
- `frame-initialize` (`:752`) → `make-frame` (`lisp/frame.el:239`),
- `startup-initialize-custom-faces` (`:757`),
- `init-menubar-at-startup` (`:769`),
- `startup-activate-elpa` (`:782`),
- `load-init-file` (`:785`),
- `command-line-1` (`:818`), whose splash path calls `display-splash-screen` then `(sit-for 0)`
  (`:1161-1164`).

Inside `Fmake_frame` (`DEFUN` at `src/frame.c:777`, sequence at `:854-985`) the order is:
`allocate_frame_core` (`:854`),
`init_frame_1` (`:860`), `setup_normal_frame` / minibuffer setup (`:874-883`),
`update_frame_window_mirror` (`:885`), `recompute_all_cached_specifiers_in_frame` (`:932`),
`init_frame_faces` (`:936`), scrollbar/toolbar init (`:938-948`), face/glyph cachel resets
(`:955-962`), `change_frame_size` (`:964`), `init_frame_2` (`:967`), `init_frame_3` (`:969`,
GTK: `gtk_popup_frame`, which maps the frame — `src/frame-gtk.c:1286-1290`), then
`f->init_finished = 1` (`:972`).

What `redisplay_frame` and the top-level `redisplay` require:

- **`f->init_finished`** — `assert (f->init_finished)` (`src/redisplay.c:6971`). Set at
  `src/frame.c:972`, i.e. before `make-frame` returns, so any call after `frame-initialize`
  passes.
- **Not reentrant** — `if (in_display) return 1;` (`src/redisplay.c:6983`), with `in_display`
  set only inside the critical section (`:6895-6937`).
- **The critical-section contract** — no GC, no QUIT, no non-local exits, no frame-size changes,
  no deletion of buffers/windows/frames, no buffer text modification, no reentrant entry
  (`src/redisplay.c:6792-6831`). `enter_redisplay_critical_section` inhibits GC and QUIT and
  holds frame-size changes (`:6895-6927`); callers outside that protection must be prepared for
  GC — noted in the comment at `:7299-7307` and why `redisplay()`'s `run_pre_idle_hook ()`
  (`:7312`, `src/event-stream.c:2188-2198`) can run Lisp and GC.
- **Preemption** — `REDISPLAY_PREEMPTION_CHECK` unless the device opts out
  (`src/redisplay.c:6986-6997`, `:7165-7171`); `redisplay-frame`'s `NO-PREEMPT` binds
  `disable_preemption` (`:9639-9640`).

None of these is violated by calling redisplay (or `update_frame_menubars`, §3) after
`frame-initialize` from top-level Lisp: `in_display` is 0, and the caller is ordinary Lisp code
that can tolerate GC.

### 1.2 State that exists (and does not yet exist) between `frame-initialize` and `load-init-file`

Already in place at `startup.el:752` return:

- **Window tree and selected window/buffer** — `allocate_frame_core` (`src/frame.c:604-661`)
  allocates the root window immediately, sets `f->last_nonminibuf_window = root_window` (`:640`)
  and gives it a buffer with `Fset_window_buffer` (`:661`); `setup_normal_frame` (`:881`) adds
  the minibuffer window. Both windows exist before `init_frame_3` maps the frame.
- **Specifier caches** — window-level values are computed when the window gets its buffer
  (`recompute_all_cached_specifiers_in_window`, `src/window.c:3866`); frame-level values at
  `src/frame.c:932`. For `menubar-visible-p` this means the `w->menubar_visible_p` cache read by
  `set_frame_menubar` (`src/menubar-gtk.c:1281`) is already computed when the menubar widget is
  created in `init_frame_1`. The specifier's fallback is `t` (`src/menubar.c:753`).
- **Faces** — `init_frame_faces` runs in `Fmake_frame` (`src/frame.c:936`);
  `startup-initialize-custom-faces` (`startup.el:757`, `lisp/faces.el:1907-1923`) then resets the
  defface specs created during autoload loading. A redisplay between 757 and 785 therefore sees
  final face specs.
- **Glyph/face cachels** — reset at `src/frame.c:955-962`.
- **Device/selected frame** — `set_device_selected_frame` (`src/frame.c:979-980`) and console
  selection (`:985-988`).

What is *not* done before `load-init-file`: the user's init file (`load-init-file`), the
evaluation of command-line options (`command-line-1`), `frame-notice-user-settings`
(`startup.el:598`, after `command-line` returns), and the splash screen. None of those is a
redisplay prerequisite. The only ordering subtlety is cosmetic: `startup-initialize-custom-faces`
(`:757`) runs *after* the frame was created, so a redisplay in that narrow window would draw
with the pre-reset defface values, which the subsequent reset re-marks anyway.

### 1.3 Precedent: XEmacs already redisplays mid-startup

- **During `load-init-file`, for exactly the init path that reported #281**:
  `elpa--sync-await` (`lisp/elpa.el:228-266`) ticks the async scheduler and `sleep-for`s, and
  every `elpa--await-redisplay-ticks` (50, `:223-224`) calls `(redisplay)` (`:254-255`) — the
  comment says this is to show progress messages because "`sleep-for' does not update the
  display". `redisplay` here is the compatibility shim `(defun redisplay (&rest _) ... (sit-for 0))`
  (`lisp/subr.el:2505-2510`); `sit-for` runs the full top-level `redisplay ()`
  (`src/event-stream.c:3030-3031`, `src/redisplay.c:7310-7314`), including `run_pre_idle_hook`.
  So a full redisplay during `normal-top-level`, between the start of init and its end, is the
  status quo for any `:ensure` that waits on the network.
- **After `load-init-file`, before `frame-notice-user-settings`**: the splash screen
  `(display-splash-screen)` + `(sit-for 0)` at `startup.el:1161-1164`, inside `command-line-1`
  (`:818`), which runs before `after-command-line` calls `frame-notice-user-settings`
  (`startup.el:598`).
- **`sleep-for` does not redisplay** (`src/event-stream.c:2885-2892`: "Pause, without updating
  display"); `message` only writes the echo area and marks it garbaged, it does not run redisplay.

## 2. What GNU Emacs does for the equivalent case

GNU separates the frame's creation from the init file exactly as XEmacs does, and builds the
menu bar structurally at frame creation:

- **Order at startup** — `normal-top-level` calls `(frame-initialize)` (`lisp/startup.el:1620`,
  after `window-system-initialization` and `before-init-hook`), and only afterwards
  `(startup--load-user-init-file ...)` (`lisp/startup.el:1647`). `frame-initialize`
  (`lisp/frame.el:414-445`) creates the initial frame with `make-frame` (`:434`), before the init
  file is read.
- **Menu bar built in C at frame creation** — `Fx_create_frame` (`src/xfns.c:5429-5433`) calls
  `initialize_frame_menubar (f)` when the frame is not minibuffer-only and has an external menu
  bar; `initialize_frame_menubar` (`src/xmenu.c:1268-1275`) does
  `fset_menu_bar_items (f, menu_bar_items (FRAME_MENU_BAR_ITEMS (f)))` followed by
  `set_frame_menubar (f, true)` — a deep rebuild from the keymap-derived menu bar items. Its
  comment (`src/xmenu.c:1262-1267`):

  > Called from Fx_create_frame to create the initial menubar of a frame before it is mapped,
  > so that the window is mapped with the menubar already there instead of us tacking it on
  > later and thrashing the window after it is visible.

  and inside: "This function is called before the first chance to redisplay the frame. It has
  to be, so the frame will have the right size."

GNU does **not** force an early redisplay for the menu bar: the widget tree is populated from
the keymaps in C during frame creation, so it is already correct when the frame is mapped and
the init file starts loading. (GNU's `set_frame_menubar` (`src/xmenu.c:928`) is also called from
`update_menu_bar` during redisplay for later changes; the startup path does not need it.)

**XEmacs's GTK code is the same design** — its comment is nearly verbatim GNU's:

```c
/* Called from gtk_create_widgets() to create the initial menubar of a frame
   before it is mapped, so that the window is mapped with the menubar already
   there instead of us tacking it on later and thrashing the window after it
   is visible. */
int gtk_initialize_frame_menubar (struct frame *f)   /* menubar-gtk.c:1325-1334 */
```

and the X11 side likewise (`x_initialize_frame_menubar`, `src/menubar-x.c:637-645`, comment
"before it is mapped ... instead of us tacking it on later"). So the "mechanism XEmacs lacks"
framed in the ticket question is not missing: XEmacs has the GNU mechanism, and on this tree it
runs with a non-nil menubar description (§4).

## 3. Is a bare `update_frame_menubars` call safe at that point?

### 3.1 What the call does

`update_frame_menubars` (`src/menubar.c:98-105`):

```c
void update_frame_menubars (struct frame *f)
{
  if (f->menubar_changed || f->windows_changed)
    MAYBE_FRAMEMETH (f, update_frame_menubars, (f));
  f->menubar_changed = 0;
}
```

`MAYBE_FRAMEMETH` dispatches to the frame method only if the console type has it. So the call is
cheap when nothing changed, and clearing the flag is unconditional. `redisplay_frame` calls it
*before* `enter_redisplay_critical_section`, deliberately, because it evals Lisp
(`src/redisplay.c:7029-7040`).

### 3.2 GTK path

- `gtk_update_frame_menubars` (`src/menubar-gtk.c:1383-1404`): on a GTK2 build it returns early
  while the menu shell is active or has a grab; on a GTK3 build that guard is compiled out
  (`#ifdef HAVE_GTK2`, `:1386-1401`) — the same for a redisplay-driven update, so calling it
  directly adds no new hazard, and during startup no menu can be open. Then it calls
  `gtk_update_frame_menubar_internal`.
- `gtk_update_frame_menubar_internal` (`:1338-1381`): decides whether contents changed
  (`f->menubar_changed`, no cached data, or the last menubar buffer differs, `:1344-1348`);
  calls `set_frame_menubar (f, 0)`; compares `gtk_widget_get_visible` before/after and
  shows/hides the parent or `MARK_FRAME_SIZE_SLIPPED`s (`:1350-1381`).
- `set_frame_menubar (f, 0)` (`:1248-1323`): takes `w = XWINDOW (FRAME_LAST_NONMINIBUF_WINDOW (f))`
  (`:1254`) and evaluates `symbol_value_in_buffer (Qcurrent_menubar, w->buffer)` (`:1265`); nil
  falls back to `Vblank_menubar` and invisible (`:1274-1278`), otherwise
  `menubar_visible = !NILP (w->menubar_visible_p)` (`:1281`). It creates the widget if absent
  (`:1286-1289`), rebuilds only when the description differs from the cached one
  (`NILP (FRAME_GTK_MENUBAR_DATA (f)) || NILP (Fequal (XPTODATE, menubar))`, `:1301-1302`), and
  does the rebuild with the current buffer saved/restored by unwind-protect and the description
  GCPRO'd (`:1304-1315`). Ordering/GC-wise that is exactly what is needed when called from
  ordinary top-level Lisp.

Hidden assumptions, checked:

- **Selected window set up?** It does not use the selected window: it uses
  `FRAME_LAST_NONMINIBUF_WINDOW (f)` (`:1254`), set at `src/frame.c:640` in
  `allocate_frame_core`; the widget populate then temporarily sets the buffer to the selected
  window's buffer (`:1309`) under unwind-protect. `current_frame_menubar` (`src/menubar.c:132-137`)
  likewise uses `FRAME_LAST_NONMINIBUF_WINDOW`. Safe as soon as `make-frame` has progressed past
  `allocate_frame_core` — and certainly after `frame-initialize`.
- **Frame mapped?** No: `gtk_widget_get_visible` / `gtk_widget_show_all` / `gtk_widget_hide` /
  `MARK_FRAME_SIZE_SLIPPED` operate on widget state; GTK widgets may be shown before the toplevel
  is mapped (that is how `gtk_create_widgets` itself shows the menubar pre-map,
  `src/frame-gtk.c:1079-1084`). Bound of the evidence: not tested on an unmapped frame in a
  running process; by code it matches the pre-map call that `make-frame` already makes (§3.4).
- **The widget exists?** It is created in `init_frame_1` (`src/frame.c:860` →
  `gtk_init_frame_1` `src/frame-gtk.c:1222-1256` → `gtk_create_widgets` → `:1079` →
  `gtk_initialize_frame_menubar`). After `frame-initialize` it exists.

### 3.3 X11 path

- `x_update_frame_menubars` (`src/menubar-x.c:762-770`) → `x_update_frame_menubar_internal`
  (`:729-759`), same structure: contents-changed test, `set_frame_menubar (f, 0, 0)`, then
  `XtManageChild`/`XtUnmanageChild` plus `MARK_FRAME_SIZE_SLIPPED`.
- `set_frame_menubar` (`:549-634`) has the same `first_time_p` / buffer evaluation split
  (`:563-574`), `Vblank_menubar` fallback (`:576-579`), `w = FRAME_LAST_NONMINIBUF_WINDOW (f)`
  (`:556`). The initial call comes from `x_initialize_frame_menubar` (`:641-645`) from
  `x_create_widgets`, pre-map. Xt managing a child before the shell is mapped is normal.
  Same assumptions as GTK; no menu-grab early return exists here either.

### 3.4 Precedent: it already fires during `make-frame`, before mapping

`menubar_visible_p_changed_in_frame` (`src/menubar.c:125-130`) is the frame-level
`value_changed_in_frame` callback registered for the `menubar-visible-p` specifier
(`set_specifier_caching`, `src/menubar.c:754-758`) and calls `update_frame_menubars (f)`
directly, outside redisplay. It fires through:

```
Fmake_frame (frame.c:932)
  recompute_all_cached_specifiers_in_frame (specifier.c:3520-3531)
    recompute_one_cached_specifier_in_frame (specifier.c:3479-3505)
      menubar_visible_p_changed_in_frame (menubar.c:125-130)
        update_frame_menubars (menubar.c:98-105)
```

`src/frame.c:928-931` states the ordering explicitly: the recompute runs "after the init_frame
method is called because that may do things (e.g. create widgets) that are necessary for the
specifier value-changed methods to work OK". At that moment the frame is not mapped yet
(`init_frame_3` → `gtk_popup_frame` is at `:969`), yet the call runs. Whether the *method body*
runs is governed by `f->windows_changed`, which is already set: `allocate_frame_core` →
`Fset_window_buffer` → `MARK_WINDOWS_CHANGED (w)` (`src/window.c:3857`, sets
`f->windows_changed`) and `recompute_all_cached_specifiers_in_window` (`:3866`) computes
`menubar_visible_p` for the new root window (fallback `t`), so the value changes from nil and
`menubar_visible_p_changed` (`src/menubar.c:116-122`) marks menubars changed as well. This is a
strong precedent: the bare call outside redisplay, on an unmapped frame, is exercised at every
frame creation.

### 3.5 What a bare call does *not* do

It updates widget state but does not itself paint pixels: the GTK menu items are child widgets
drawn by GTK's layout/draw machinery, which needs a main-loop iteration. That matters for the
fix question (§4, §5) but not for safety.

## 4. Correction to the #281/#284 premise: the initial menubar is built populated

The ticket's background says: `gtk_initialize_frame_menubar` calls `set_frame_menubar (f, 1)`
"but `current-menubar` is still nil at that point (lisp/menubar-items.el is NOT in
lisp/loadup.el, so `(set-menubar default-menubar)` at menubar-items.el:1952 has not run), so the
menubar is built blank/hidden." On this tree that chain does not hold:

1. **`menubar-items.el` is preloaded.** `lisp/loadup.el:113,117` loads `dumped-lisp.el` then
   every entry of `preloaded-file-list`; `lisp/dumped-lisp.el:63` has
   `(if (featurep 'menubar) '("menubar" "menubar-items" "font-menu"))`. The `menubar` feature is
   provided by C before loadup (`Fprovide (intern ("menubar"))`, `src/menubar.c:740`). So
   `lisp/menubar-items.el:1952` `(set-menubar default-menubar)` ran at dump time, inside
   `(setq-default current-menubar (copy-sequence menubar))` (`lisp/menubar.el:64-68`).
2. **The dump's `current-menubar` is non-nil.** Batch probe of both `build/bin/xemacs` and
   `build-gtk/bin/xemacs`: `preloaded-file-list` contains `"menubar-items"`;
   `(default-value 'current-menubar)` is non-nil; `default-menubar` is bound and has 9 top-level
   entries; `(featurep 'menubar)` is `t`.
3. **At `make-frame` time in the GUI it is still non-nil.** A GUI probe wrapping `make-frame`
   from `XEMACSDEBUG` (evaluated at the top of `normal-top-level`, `lisp/startup.el:543-544`)
   logged, on entry: `current-menubar` global non-nil, default non-nil, current buffer `*scratch*`.
4. **The creation path then populates and shows it.**
   `gtk_initialize_frame_menubar` → `set_frame_menubar (f, 1)` uses
   `menubar = Fsymbol_value (Qcurrent_menubar)` for the first time (`src/menubar-gtk.c:1267-1272`);
   with a non-nil value it goes through `menu_create_menubar (f, menubar)` (`:1301-1315`) which
   builds and `gtk_widget_show_all`s each item (`src/menubar-gtk.c:1066-1126`), and
   `gtk_create_widgets` calls `gtk_widget_show_all (FRAME_GTK_MENUBAR_WIDGET (f))` when
   `menubar_visible` is true (`src/frame-gtk.c:1079-1084`). `menubar_visible` is
   `!NILP (w->menubar_visible_p)` (`src/menubar-gtk.c:1281`), and that cache was computed when
   the root window got its buffer in `allocate_frame_core` (`src/window.c:3866`, fallback `t` at
   `src/menubar.c:753`).

So on this tree the initial frame is mapped **with a populated, shown menubar built from
`default-menubar`**. (`-q` additionally gets the "Load init files" button from
`init-menubar-at-startup`, `lisp/menubar-items.el:1586-1601`, via `add-menu-button`.)

## Measured facts

All runs: `build-gtk/bin/xemacs` under `DISPLAY=:0` (WSLg), `HOME` pointed at a scratch
directory under `/tmp`, `-geometry 100x28+10+10`; the X-level probe's `items 40 80` scans the
menubar band (the layout on this setup is: top ~40 px of the window, then the menu labels in the
40-80 px band, text below). "Blank" below means no ink clusters in that band.

- **Dump state** (batch, both `build/` and `build-gtk/`): `preloaded-file-list` contains
  `menubar-items`; `current-menubar` default non-nil; `default-menubar` length 9.
- **`make-frame` entry (GUI, wrapped)**: `current-menubar` non-nil (global and default), buffer
  `*scratch*`.
- **Slow init, no redisplay** — init file: `(write-region ...)`, `(sleep-for 10)`, rest. `sleep-for`
  does not redisplay (`src/event-stream.c:2885-2892`), and nothing else in this init redisplays:
  - t≈1 s, t≈2 s: menubar band empty; t≈3 s, 4 s, 6 s, 8 s, 10 s: 8 menu label clusters plus the
    right-aligned items — i.e. the menubar was painted while init was still sleeping, with no
    XEmacs redisplay in between. The initial ~2 s is GTK/WSLg paint latency, not init duration.
- **Busy-compute init** — init file: `(write-region ...)`, tight Lisp `while` loop, then
  `sleep-for 3`: the frame (menubar band included) stays unpainted for the whole loop and until
  init yields. This is the shape of "blank menubar for as long as the init file takes": GTK gets
  no main-loop iteration while Lisp computes.
- **Mid-init `set-menubar` + `(redisplay)`** — init file: `(sleep-for 2)`, `(set-menubar (append
  default-menubar '("Probe" ["P" ignore])))`, `(sleep-for 1)`, `(redisplay)`, `(sleep-for 4)`:
  the menubar band was populated after the redisplay (not blanked, not rebuilt empty).
- **Mid-init `(redisplay)` alone** — same shape without `set-menubar`: populated after.
- **`-q`** (no init file): menubar band populated, plus the extra "Load init files" cluster
  from `init-menubar-at-startup`.

Bound of these measurements:

- The exact network-wait path (`use-package :ensure` fetching from MELPA) was **not** run: it
  would mutate the user's package state. The code shape it exercises — `sleep-for` ticks plus a
  `(redisplay)` every 50 ticks (`lisp/elpa.el:248-255`) — was tested directly instead (the
  redisplay test above), and `sleep-for` alone suffices for GTK to paint.
- The ~2-3 s paint latency is WSLg-specific; the qualitative result (no paint until the event
  loop gets an iteration; populated widget present from creation) is what matters.
- Clicks during a busy init do nothing because button-press events become command events and
  are not dispatched until the init yields (`Fsleep_for`'s switch queues them,
  `src/event-stream.c:2940-2944`); that is independent of whether the menubar widget is built.

## Consequences for the fix

Against the four options in the map (#283):

- **A (reorder startup so the menubar exists before `frame-initialize`) — ruled out.** The
  default menubar is already in the dump and the frame is created with it; nothing before
  `frame-initialize` clears `current-menubar`. Reordering buys nothing.
- **B (call `update_frame_menubars` after `init-menubar-at-startup`) — safe, but a no-op for the
  default menubar.** Safety is established (§3: callable outside redisplay, pre-map, with any
  current buffer; it is already invoked inside every `make-frame`). But on this tree
  `set_frame_menubar (f, 0)` compares the description with the frame's cached one
  (`Fequal`, `src/menubar-gtk.c:1301-1302`), and the cache set at creation already equals
  `current-menubar` — so no rebuild happens; and the call cannot paint pixels anyway. It would
  only matter if something between `frame-initialize` and `load-init-file` changed
  `current-menubar` (nothing does: `startup-activate-elpa` runs after it and only loads
  autoloads — `elpa-activate-all`, `lisp/elpa.el:1086-1110`).
- **C (force a full redisplay before `load-init-file`) — safe, and the only option that changes
  what is on screen before init starts.** Redisplay after `frame-initialize` satisfies the
  guards (§1) and has in-tree precedent performed during init (`elpa--sync-await`) and after it
  (splash `(sit-for 0)`). `(sit-for 0)` also pumps the event loop once, which is what lets GTK
  draw the mapped frame — menubar included — before `load-init-file` runs. It cannot keep the
  menubar visible while a **busy** init computes: GTK gets no main-loop iteration then,
  regardless of widgets or redisplays.
- **D (build from `default-menubar` in C at frame creation) — already the status quo.** The
  GTK creation path reads the (non-nil, dumped) global `current-menubar` and populates; that is
  `default-menubar` on this tree. The premise that motivated D (nil `current-menubar` at
  creation) is false here.

Net: on this tree the menubar is built populated at frame creation; the remaining #281 symptom
is the frame (menubar included) not being painted until the event loop is pumped — most visibly
while a busy init runs. A fix in the A-D space can make the frame paint **before** init starts
(option C, e.g. a `(sit-for 0)` / redisplay right after `init-menubar-at-startup`, or the
equivalent at the point the frame is mapped), but the "blank for as long as the init file takes"
part can only be addressed by yielding during init — which the `elpa--sync-await` await loop
already does for network waits, and where #281's "longer when the init file waits on the
network" observation should be re-checked against a build that has this tree's creation-time
population.

## Sources

- **XEmacs (this repo, `origin/xemacs-cmake` at `f61139fc9`)**: `src/redisplay.c` (`:6971`,
  `:6983`, `:6986-6997`, `:6792-6831`, `:6895-6937`, `:7029-7040`, `:7040`, `:7075-7134`,
  `:7237-7314`); `src/event-stream.c` (`:2188-2198`, `:2885-2952`, `:2954-3055`);
  `src/menubar.c` (`:90-105`, `:116-137`, `:396-433`, `:446`, `:740`, `:747-758`);
  `src/menubar-gtk.c` (`:1030-1157`, `:1224-1245`, `:1248-1323`, `:1325-1334`, `:1338-1404`);
  `src/menubar-x.c` (`:549-634`, `:637-645`, `:729-770`); `src/frame.c` (`:591-661`, `:604-661`,
  `:777`, `:854-985`, `:860`, `:881`, `:928-932`, `:936`, `:955-962`, `:964-972`, `:979-988`);
  `src/frame-gtk.c` (`:997-1110`, `:1077-1085`, `:1186-1214`, `:1222-1263`, `:1286-1290`);
  `src/frame-impl.h` (`:502`, `:420-430`); `src/window.c` (`:378-397`, `:3857`, `:3866`);
  `src/window-impl.h` (`:225-236`); `src/specifier.c` (`:3444-3531`);
  `lisp/startup.el` (`:536-616`, `:719-818`, `:1047-1123`, `:1132-1173`, `:1404-1423`);
  `lisp/frame.el` (`:213-265`); `lisp/menubar.el` (`:55-68`); `lisp/menubar-items.el`
  (`:1586-1601`, `:1951-1960`); `lisp/dumped-lisp.el` (`:63`); `lisp/loadup.el` (`:113-128`);
  `lisp/subr.el` (`:2498-2510`); `lisp/elpa.el` (`:223-266`, `:1086-1110`).
- **GNU Emacs**: `emacs-mirror/emacs` `master` (fetched 2026-12-31): `src/xmenu.c`
  (`:928` `set_frame_menubar`, `:1262-1275` `initialize_frame_menubar`), `src/xfns.c`
  (`:5429-5433` `Fx_create_frame` call), `lisp/frame.el` (`:414-445` `frame-initialize`),
  `lisp/startup.el` (`:1617-1620` `frame-initialize`, `:1647` `startup--load-user-init-file`).
- **Probes**: `tests/menubar-gtk-probe.c` (branch `fix/gtk-menubar-hover`, standalone build),
  `XGetImage` ink-cluster scans as described under "Measured facts".
