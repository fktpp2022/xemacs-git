# Research: GTK Menu Mnemonics and the Meta/Alt Key Conflict

## Goal

Determine how other Emacsen configure GTK menu mnemonics relative to the Meta/Alt
key, and what best practice a GTK XEmacs port should follow. The core tension:
in an Emacs that uses **Alt as Meta**, a GTK menubar mnemonic on Alt+<letter>
would steal Meta+<letter> away from editing commands (e.g. Alt+t for
`transpose-words`).

## 1. GNU Emacs (GTK Build) — the primary reference

### Menu bar construction: mnemonics are off by construction

GNU Emacs builds its GTK menu bar in `src/xmenu.c` (driven by `set_frame_menubar`,
line 928, which hands the tree to `xg_modify_menubar_widgets` / `xg_create_widget`,
lines 1154–1173) and `src/gtkutil.c`. The item-creation function is
`make_menu_item` (gtkutil.c lines 3253–3301), which for a plain item calls
`gtk_menu_item_new_with_label (utf8_label)`, for check items
`gtk_check_menu_item_new_with_label (utf8_label)`, and for radio items
`gtk_radio_menu_item_new_with_label (group, utf8_label)`.

`gtk_menu_item_new_with_label` creates its label via `gtk_label_new`. In GTK the
`GtkLabel` `use-underline` property **defaults to FALSE**, so underscores in the
text are *not* treated as mnemonics. Evidence:

- GTK 2 GtkMenuItem reference: "`use-underline` … Default value: `FALSE`"
  (<https://www.manpagez.com/html/gtk2/gtk2-2.24.29/GtkMenuItem.php>).
- GTK 4 `gtklabel.c`: `gtk_label_new` initializes `self->use_underline = FALSE;`
  and its text path calls `gtk_label_set_use_underline_internal (self, FALSE)`;
  the `use-underline` param spec default is `FALSE`
  (<https://raw.githubusercontent.com/GNOME/gtk/gtk-4.0/gtk/gtklabel.c>).
- The rust GTK4 Label docs note: "If the string contains underlines acting as
  mnemonics, you will have to set the use-underline property to true in order
  for the label to display them."
  (<https://gtk-rs.org/gtk4-rs/git/docs/gtk4/struct.Label.html>).

So in GNU Emacs's GTK build, **menubar items carry no mnemonics at all**:
labels are plain text (`use-underline` FALSE, no `_` underscore prefixed) and
there is no `gtk_label_set_use_underline (label, TRUE)` call anywhere in
`make_menu_item` / `make_widget_for_menu_item`. The menu's textual label comes
straight from the Emacs Lisp menu string, with no accelerator injection.

### Keybinding story: F10, not Alt

- `F10` is bound to `menu-bar-open` in `lisp/menu-bar.el`:
  `(global-set-key [f10] 'menu-bar-open)` (line 2877).
- `menu-bar-open` (menu-bar.el line 2821) dispatches to `x-menu-bar-open` on the
  GTK build; `x-menu-bar-open` is defined in `src/xmenu.c` (USE_GTK section,
  lines 578–613), which activates the first menubar item so the user can navigate
  with arrows.
- `Alt` is **Meta** in GNU Emacs by default on X11/GTK. Because the menubar has
  no mnemonics, Alt+<letter> is never intercepted by the toolkit and falls
  through to Emacs's normal keymap handling — so Meta+<letter> editing commands
  keep working. The user opens menus with F10 (or a mouse click), never with
  Alt+<letter>.

### Emacs-level option

GNU Emacs exposes **no** Emacs Lisp variable that controls GTK menu mnemonics
(or the menu accelerator). The "no mnemonics on menubar" outcome is produced
entirely by constructing labels with `use-underline = FALSE`. This is the
deliberate, durable design: Emacs leaves the Alt key free for Meta rather than
trading it for GTK mnemonics.

## 2. GTK itself (the API semantics we must respect)

### `gtk_window_set_mnemonic_modifier`

The documented function is terse ("Sets the mnemonic modifier for this window.",
see GTK 3 <https://docs.gtk.org/gtk3/class.Window.html>). The semantics come
from the source (`src/gtk/gtkwindow.c`, GTK 3.24 branch):

- Default: `priv->mnemonic_modifier = GDK_MOD1_MASK;` in `gtk_window_init`
  — i.e. **Alt** on typical X11 setups.
- Setter: `priv->mnemonic_modifier = modifier;` followed by
  `_gtk_window_notify_keys_changed (window);`.
- **A value of 0 (`GDK_NO_MODIFIER_MASK`) means the mnemonic activates on the
  bare key with no modifier.** The gate is in `gtk_window_mnemonic_activate`:
  `if (priv->mnemonic_modifier == (modifier & gtk_accelerator_get_default_mod_mask ()))`.
  With `mnemonic_modifier == 0`, that equality holds only when no modifiers are
  pressed, so a plain `f` (with no Alt) would open the File menu. That is
  unusable for an editor: ordinary typing would trigger menus.
  (<https://raw.githubusercontent.com/GNOME/gtk/gtk-3-24/gtk/gtkwindow.c>)

### The `gtk-enable-mnemonics` GtkSettings property

- GTK 3 `GtkSettings` documents it as "Whether labels and menu items should have
  visible mnemonics which can be activated." It is **deprecated since 3.10**
  (<https://docs.gtk.org/gtk3/class.Settings.html>).
- Its role in the label path: `gtk_menu_shell_key_press` only attempts mnemonic
  activation when the setting is TRUE, and `_gtk_menu_shell_update_mnemonics`
  makes the underlines visible only when it is TRUE (gtkmenushell.c,
  GTK 3.24).
- Users disable Alt+<letter> menus by setting `gtk-enable-mnemonics = 0` in
  `settings.ini` / `~/.gtkrc-2.0`; the Launchpad bug
  <https://bugs.launchpad.net/bugs/1113420> documents this as the standard
  workaround and describes the default (mnemonics on) as "Alt+F for the file
  menu, Alt+E for the edit menu." Two caveats in that bug thread: the setting is
  deprecated and does not reliably take effect in all apps/versions, and it is a
  *global* user setting, not something an application can turn on for itself
  portably.
- Note: `gtk-enable-mnemonics` is a **GTK 2/3** property. It is absent from GTK 4
  (`gtksettings.c` in the GTK 4 tree has `gtk-enable-accels` but no
  `gtk-enable-mnemonics`), so option (d) is GTK-2/3-only and not forward-proof.

### Menubar-item mnemonics vs. popup (popped-up) menu mnemonics

Two different regimes:

- **Inside a posted menu / popup (a `GtkMenu` that is up):** the menu "will
  always have a GTK grab and receive all key presses" and `gtk_menu_shell_activate`
  performs `gtk_grab_add` (gtkmenushell.c). Mnemonics of items *inside* an open
  menu are activatable by pressing the letter — but only while that menu has
  keyboard focus / is on screen. This is type-ahead within the open menu and is
  safe: it does not steal Alt from the buffer.
- **Menubar items (a `GtkMenuBar`, normally closed):** each menu item's label
  (when `use-underline` is TRUE) registers the mnemonic into the **window's
  mnemonic hash** (`_gtk_window_add_mnemonic` / the `gtk_window_get_mnemonic_hash`
  machinery in gtkwindow.c). The window consults that hash on
  Alt+<letter> (`gtk_window_mnemonic_activate`) so the *closed* menubar item can
  be activated with Alt+<letter> even when the menu is not up. This is precisely
  the behavior that collides with Alt-as-Meta: as soon as any menubar label has
  `use-underline = TRUE`, Alt+<letter> is claimed by the toolkit for that menu
  (confirmed by the Launchpad report: Alt+F opens File, Alt+E opens Edit).
  (<https://raw.githubusercontent.com/GNOME/gtk/gtk-3-24/gtk/gtkmenushell.c>,
   <https://raw.githubusercontent.com/GNOME/gtk/gtk-3-24/gtk/gtkwindow.c>)

Bottom line: a GtkMenuBar's item mnemonics are **activatable while the menu is
closed** (via the window mnemonic hash + Alt modifier). Popup/submenu mnemonics
are only active while the menu is on screen. So the two can be separated:
drop mnemonics on the menubar, keep them in popups.

## 3. XEmacs's own X11 backend (this repo) — the parity reference

### `%_` marker and menu accelerators

XEmacs menu names carry an accelerator marker `%_`, e.g. `"File"` →
`"%_File"`. `gui.c`'s `gui_name_accelerator` (lines 429–450) scans for `%_` and
returns the following (downcased) character as the accelerator; if there is no
`%_`, it defaults to the first character of the name. `gui-x.c`'s
`add_accel_and_to_external` (lines 367–395) converts a name to `%_` form,
prepending `%_` when none is present. The menubar X code (`menubar-x.c`) stores
these as `wv->accel` and `wv->name` for each top-level cascade (`menubar-x.c`
lines 160–163).

### Is Alt+letter a menubar accelerator on X11? Only when the menubar is active

The accelerator is applied via three variables (defined in `src/menubar.c`,
lines 666–703):

- `menu-accelerator-modifiers` — "Modifier keys which must be pressed to get to
  the top level menu accelerators." Default: `(list 'meta)` (line 684).
- `menu-accelerator-prefix` — "Prefix key(s) that must be typed before menu
  accelerators will be activated." Default: `nil` (line 672). This is the X11
  analog of an F10-like gate.
- `menu-accelerator-enabled` — "Whether menu accelerator keys can cause the
  menubar to become active." Default: **`nil`** (line 703). The doc explains:
  "Thus a top level menu with an accelerator of 'T' would be activated on a
  keypress of Meta-t if menu-accelerator-enabled is menu-force. However, if
  menu-accelerator-enabled is menu-fallback, then Meta-t will not activate the
  menubar and will instead run the function transpose-words, to which it is
  normally bound." (lines 695–699).

So **by default XEmacs on X11 does NOT let Alt+<letter> open a closed menubar**:
the accelerator machinery (`command_builder_find_menu_accelerator`,
`menubar-x.c` lines 1217–1323) only takes effect once the menubar is active
(`lw_menu_active`), and `menu-accelerator-enabled` is nil, so Meta-t runs
`transpose-words` as usual. The menu is opened by the mouse, by
`accelerate-menu` (`menubar-x.c` line 1331), or by binding a prefix key. This is
the X11-parity behavior the GTK port should reproduce: **Alt stays free for
Meta**, and the `%_` markers are used only *inside* menus once the menu is up.

## 4. Other Emacs implementations with a GTK port

- **GNU Emacs PGTK** (pure GTK port, `src/pgtkmenu.c`) shares the exact same
  `xg_create_widget` / `make_menu_item` construction as the X11 GTK build and
  inherits the same no-mnemonics-on-menubar behavior. No additional handling of
  the Alt/Meta conflict is present.
- **GNU Emacs non-GTK ports** (MS-Windows, Haiku, macOS) are not GTK and are out
  of scope; they use their own accelerator conventions.
- **Historical XEmacs GTK branches** (e.g. the 21.5-era gtk port that this
  `menubar-gtk.c` derives from): the original code always set
  `use_underline = TRUE` on menubar labels and used `convert_underscores`
  (see below) to inject a mnemonic at the front of each menubar label, and
  attached `GDK_MOD1_MASK` accelerators — i.e. it kept Alt+<letter> menubar
  mnemonics and so collided with Alt-as-Meta. That is the historical behavior
  this port is reversing.

## 5. The current XEmacs GTK port's own decision (for the record)

The working-tree `src/menubar-gtk.c` has already implemented option (c). In
`menu_convert` (lines 374–430) a comment states:

> "The always-mapped menubar must not carry GTK mnemonics: Alt is XEmacs's Meta
> key, and a mnemonic on a menubar item would steal either Alt+<key> (with the
> default mnemonic modifier) or, with the mnemonic modifier disabled, plain
> keystrokes. Menubar labels therefore get plain text with XEmacs's '%_' marker
> stripped and no MOD1 accelerator; popups and open submenus keep their
> mnemonics, which are only active while the menu is on screen."

Concretely: when `menubar_accel_group` is non-NULL (i.e. a menubar item), the
label text has `%_` stripped and `use_underline` is set FALSE (lines 382–400);
when it is a popup/submenu (`menubar_accel_group == NULL`), it calls
`convert_underscores` and sets `use_underline = TRUE` (lines 394–400). The
top-level menubar still gets a `GTK_ACCEL_LOCKED` MOD1 accelerator on the item
"activate" signal (lines 425–430), so once the menubar is active Alt+<letter>
navigates it — mirroring the X11 `menu-accelerator` behavior rather than GTK's
mnemonic hash.

## Recommendation

**Option (c): menubar labels carry no mnemonics; popups and open submenus keep
theirs; Alt stays free for Meta.** This is what both GNU Emacs and the XEmacs
X11 backend do, and it is already what the working-tree GTK backend implements.

Reasoning per option:

- **(a) Default mnemonic modifier on the menubar (Alt+letter opens menus):**
  rejects. With the default `GDK_MOD1_MASK`, Alt+F/E/… opens menus and **Meta
  editing commands are broken** — exactly the conflict the whole research
  question is about. Users could not type Alt+t as Meta-t. No surviving Emacs
  does this.
- **(b) `gtk_window_set_mnemonic_modifier(window, 0)` (bare letters open
  menus):** rejects outright. `mnemonic_modifier == 0` makes the mnemonic hash
  match with *no* modifier pressed, so a bare `f` or `e` would open a menu —
  plain typing would trigger menus constantly. Not viable for an editor.
- **(c) No mnemonics on menubar; popups keep theirs (recommended):** correct.
  - Typing plain text: unaffected.
  - M-commands (Alt = Meta): unaffected — the toolkit never intercepts Alt.
  - Opening menus by keyboard: requires F10 / a bound key / a click. This is
    GNU Emacs's own choice (`F10` → `menu-bar-open`), and XEmacs can expose the
    same via a key (the existing `menu-accelerator-prefix` / `accelerate-menu`
    machinery).
  - Popup type-ahead: preserved — open submenus and popups keep `use_underline =
    TRUE`, so their mnemonics work while on screen (the safe, grab-based regime).
- **(d) Drop mnemonics app-wide via `gtk-enable-mnemonics`:** not recommended.
  It is a global, user-owned GtkSettings property (not an app setting), it is
  deprecated since GTK 3.10, does not reliably apply, and it does not exist in
  GTK 4 at all. Relying on it would (i) discard popup type-ahead too and (ii)
  not be forward-proof. It is a fine user-side workaround but not a port
  decision.
- **(e) Alternatives considered:** `gtk_window_set_mnemonic_modifier` to some
  exotic modifier (e.g. Ctrl+Shift) would keep mnemonics but break the standard
  Alt convention and is non-idiomatic; no source supports it. Keeping the
  menubar's GTK accelerators on `GDK_MOD1_MASK` (as the current code does at
  menubar-gtk.c:425–430) preserves Alt+letter *navigation once the menubar is
  active* — consistent with X11 XEmacs — because accelerators, unlike the window
  mnemonic hash, are only consulted while the menubar has the grab.

**Practical consequence summary:**

| Concern | Option (c) outcome |
| :--- | :--- |
| Typing plain text | Never intercepted; safe. |
| M-commands (Alt = Meta) | Alt always free; Meta-t runs `transpose-words`. |
| Open menus by keyboard | Via F10 / bound key / click (as GNU Emacs). |
| Popup / open-submenu type-ahead | Mnemonics active while menu is up. |

**Evidence strongest for (c):** (1) GNU Emacs constructs every GTK menubar label
with `use-underline = FALSE` and opens menus with F10 (`make_menu_item`,
gtkutil.c:3253; `menu-bar.el:2877`); (2) XEmacs's own X11 backend defaults
`menu-accelerator-enabled` to nil and `menu-accelerator-modifiers` to Meta so
Alt is never captured while the menubar is closed (`menubar.c:666–703`);
(3) GTK's `gtk_window_mnemonic_activate` only consumes Alt+<letter> for menubar
items that have `use_underline = TRUE`, so setting it FALSE leaves Alt entirely
to the application (`gtkwindow.c`, GTK 3.24); (4) the working tree's
`menubar-gtk.c` already encodes exactly this split (comment at lines 374–381).

## Sources (primary)

- GNU Emacs `src/gtkutil.c` `make_menu_item` (lines 3253–3301)
  <https://raw.githubusercontent.com/emacs-mirror/emacs/master/src/gtkutil.c>
- GNU Emacs `src/xmenu.c` `set_frame_menubar` (928), `x-menu-bar-open` (578–613)
- GNU Emacs `lisp/menu-bar.el` `(global-set-key [f10] 'menu-bar-open)` (2877),
  `menu-bar-open` (2821)
- GTK 3.24 `gtk/gtkwindow.c` — default `GDK_MOD1_MASK`, setter, `gtk_window_mnemonic_activate`
  <https://raw.githubusercontent.com/GNOME/gtk/gtk-3-24/gtk/gtkwindow.c>
- GTK 3.24 `gtk/gtkmenushell.c` — grab in `gtk_menu_shell_activate`, mnemonic gating
  <https://raw.githubusercontent.com/GNOME/gtk/gtk-3-24/gtk/gtkmenushell.c>
- GTK 4 `gtk/gtklabel.c` — `use-underline` default FALSE
  <https://raw.githubusercontent.com/GNOME/gtk/gtk-4.0/gtk/gtklabel.c>
- GTK 3 `GtkSettings.gtk-enable-mnemonics` (deprecated 3.10)
  <https://docs.gtk.org/gtk3/class.Settings.html>
- GTK 2 `GtkMenuItem.use-underline` default FALSE
  <https://www.manpagez.com/html/gtk2/gtk2-2.24.29/GtkMenuItem.php>
- Launchpad bug 1113420 (Alt+key menu shortcuts; `gtk-enable-mnemonics = 0`)
  <https://bugs.launchpad.net/bugs/1113420>
- This repo: `src/menubar-gtk.c` (comment lines 374–381; code 382–430),
  `src/menubar-x.c` (accelerator machinery, `Faccelerate_menu` line 1331),
  `src/menubar.c` (666–703), `src/gui.c` `gui_name_accelerator` (429–450),
  `src/gui-x.c` `add_accel_and_to_external` (367–395)

## Unsourced / caveats

- The exact function names for the GTK menubar-to-window mnemonic registration
  (`_gtk_window_add_mnemonic`) and the precise body of `gtk_window_activate_key`
  could not be quoted from the GTK source because they fall outside the
  WebFetch excerpts; their existence and behavior are inferred from the
  `gtk_window_mnemonic_activate` gate, the window mnemonic-hash
  (`gtk_window_get_mnemonic_hash`) usage, and the Launchpad report that Alt+F/E
  open menus. The behavioral claim is nonetheless well confirmed.
- The claim that the *historical* XEmacs GTK port kept Alt+letter menubar
  mnemonics rests on the (already-reverted) `convert_underscores` +
  `use_underline = TRUE` path in the current file rather than on an archived
  release tag; it is consistent with the code but not re-verified against a
  historical tag.
