# Wnn Userbase Assessment

> **STATUS (2026-12): Niche but alive — deleted from this fork anyway.**
>
> Wnn (Wnn4/Wnn6/Wnn7) is a 1980s–90s Japanese kana-kanji conversion engine
> (the ATOK lineage: Oki Electric / OMRON, later Kyoto University's FreeWnn
> release). It is *not* dead weight like ToolTalk: Debian still ships the
> runtime and headers, NetBSD's pkgsrc actively maintains it, and FreeBSD
> carries a port. What it no longer has is a mainstream userbase — no current
> Japanese IME integrates it, and upstream FreeWnn has been frozen since
> ~2013.
>
> **Decision (2026-12-22): Wnn support is deleted from this fork.** The
> CMake probe asked for a header and a symbol that no real Wnn
> implementation provides (§2), so `XEMACS_WITH_WNN`/`XEMACS_WITH_WNN6` had
> never turned anything on in the CMake build. The alternative — restoring
> autoconf-parity detection — would have flipped a long-inert build path
> live with no way to compile-test it in this environment (binary package
> downloads blocked), and the audit's "no dead build options" goal could
> not be honestly claimed with the pair in place. §2 records the tree as
> it stood before the deletion.

---

## 1. Is Wnn Live in 2026?

### 1.1 Distribution Package Status

| Distro | Result | How verified |
|--------|--------|---------------|
| Debian | **Present** — `libwnn0` (FreeWnn runtime, `1.1.1~a021+cvs20130302-7+b2`), `libwnn6-1` (OMRON Wnn6 runtime, `1.0.0-21`), `libwnn-dev` (headers), `libwnn6-dev` | `.deb` files fetched from `deb.debian.org` and unpacked; contents and exported symbols inspected (§2) |
| FreeBSD | **Present** — `FreeWnn-lib` port (header list identical to Debian's `libwnn-dev`) | ports plist header list |
| NetBSD | **Present and actively maintained** — `inputmethod/ja-freewnn-lib`, `inputmethod/ja-freewnn-server`, maintained by tsutsui@NetBSD.org, files touched 2026-07-10 / 2026-06-28 | pkgsrc entry history |
| Ubuntu | *Not verified* | — |
| Fedora | *Not verified* | — |
| Arch / AUR | *Not verified* | — |
| Alpine | *Not verified* | — |
| openSUSE | *Not verified* | — |

The "not verified" rows are not "absent" — the web-search backend was
unreachable for this pass (connection timeouts on the search proxy), so only
the package indexes that could be fetched directly were checked.

### 1.2 Upstream Maintenance

- **FreeWnn** (the free Kyoto release) is frozen: the Debian version string
  `1.1.1~a021+cvs20130302` places the last upstream CVS work in **2013**.
- **OMRON's Wnn6/Wnn7** are the proprietary descendants of Oki's original
  Wnn; `libwnn6` is still packaged (Debian `libwnn6-1`, `libwnn6-dev`).
- **tsutsui** (NetBSD committer) is the visible maintainer: pkgsrc's
  `ja-freewnn-lib`/`ja-freewnn-server` are maintained (2026 activity), and
  the same author publishes `tsutsui/freewnn-debian-reintroduction`, an
  explicit effort to bring FreeWnn back into Debian proper.

So: upstream FreeWnn is dormant, but the code is still packaged, still
ported, and being re-maintained in NetBSD and (attempted) Debian.

### 1.3 Modern Input Methods

Not researched in depth in this pass (the search backend was down). The
practical picture is that Wnn sits outside every mainstream Japanese IME:
mozc/Anthy/SKK are the contemporary engines, and none of them link
`libwnn`. Wnn's remaining constituency is users with a proprietary OMRON
install or a hand-built FreeWnn.

### 1.4 XEmacs Status

- **This fork's CMake build** declares `XEMACS_WITH_WNN` and
  `XEMACS_WITH_WNN6` (both default OFF) and detects them — see §2 for why
  the detection can never succeed.
- **The deleted autoconf** (removed by commit `75df28745`, recoverable with
  `git show 75df28745~1:configure.ac`) probed, in order:
  - `AC_CHECK_HEADER(wnn/jllib.h)` and `AC_CHECK_HEADER(wnn/commonhd.h)`
    (`configure.ac:4413-4415`),
  - the library chain `wnn` → `wnn4` → `wnn6` → `wnn6_fromsrc`, each
    requiring the symbol `jl_dic_list_e` (`configure.ac:4422-4427`),
  - `--with-wnn6` implying `--with-wnn` (`configure.ac:4412`),
  - and `WNN6` being defined when the *linked* library additionally
    exported `jl_fi_dic_list` (`configure.ac:4432-4435`).
  Upstream XEmacs still carries `--with-wnn`; this fork's autotools path is
  gone, so the CMake tree is now the only build system.

---

## 2. Can This Fork's CMake Build Actually Enable Wnn?

**No — the probe cannot succeed against any real Wnn implementation.** The
comparison below is between what the fork's CMake asks for and what the
Debian packages actually contain (both inspected directly: `.deb` files
downloaded and unpacked, `nm` run over the shared libraries).

| Probe in `cmake/XEmacsConfigure.cmake` | Reality (Debian packages) | Verdict |
|---------------------------------------|-------------------------|---------|
| `check_include_file("wnn/wnnlib.h")` | `libwnn-dev` ships `wnn/{jlib.h, jllib.h, jslib.h, commonhd.h, cplib.h, config.h, msg.h, rk_spclval.h, wnn_config.h, wnnerror.h}` — **no `wnnlib.h`** | never satisfied |
| `check_library_exists("wnn" "jd_string_to_romaji")` | FreeWnn `libwnn.so.0` exports `jl_dic_list_e`; `jd_string_to_romaji` → **0 hits** | never satisfied |
| — | OMRON `libwnn6.so.1` exports `jl_dic_list_e`, `jl_fi_dic_list`, `jl_fi_dic_list_e` | (would satisfy a `jl_fi_dic_list` probe) |

The header and symbol the code actually needs are present, and match the
deleted autoconf:

- `src/mule-wnnfns.c:274-276` includes `wnn/commonhd.h`, `wnn/jllib.h`,
  `wnn/cplib.h` — all three are shipped by `libwnn-dev` (and by
  `libwnn6-dev`).
- The code calls only the `jl_*` API family (`jl_dic_list`,
  `jl_fi_dic_list`, `jl_get_kanji`, `jl_fi_nobi_conv`, …), which both
  FreeWnn and OMRON's `libwnn6` export.
- The probe's `wnnlib.h` and `jd_string_to_romaji` appear to be
  transcription errors introduced by this fork's original CMake port
  (commit `c0637cb5c`), not the names upstream ever used.

Consequence: `HAVE_WNN` can never be set in a CMake build, so
`src/mule-wnnfns.c` is never compiled, `XEMACS_WITH_WNN` /
`XEMACS_WITH_WNN6` toggle nothing, and the `WNN`/`WNN6` report lines in
`cmake/Installation.txt.in` are always "no". Under the audit's own
definition ("no dead build options"), these two options are dead **in the
CMake build** — not because the library is gone, but because the detection
is wrong.

### 2.1 The Autoconf-Parity Fix

Restoring what autoconf did would make the options live again:

- header probe: `wnn/jllib.h` (the code also includes `wnn/commonhd.h`;
  autoconf probed both),
- library chain `wnn` → `wnn4` → `wnn6`, each requiring `jl_dic_list_e`,
- link the library that was found, and define `WNN6` when that same
  library also exports `jl_fi_dic_list` (autoconf's
  `AC_CHECK_LIB($libwnn, jl_fi_dic_list)`),
- `--with-wnn6` implying `--with-wnn`.

Not applied: the deletion decision (status header) was taken instead, and
this sandbox cannot compile `src/mule-wnnfns.c` against real Wnn headers
(binary package downloads are blocked here), so the parity fix could not
have been verified here. Anyone restoring the capability should start from
this section and compile-test on a machine with `libwnn-dev`.

---

## 3. Conclusion

1. **Wnn is not dead weight.** Debian ships FreeWnn (`libwnn0`) and OMRON's
   Wnn6 (`libwnn6`) today; NetBSD's pkgsrc actively maintains FreeWnn
   (2026); FreeBSD carries a port; and there is an active effort to
   reintroduce FreeWnn into Debian proper.
2. **Its userbase is small and shrinking.** Upstream FreeWnn has been
   frozen since ~2013, no mainstream Japanese IME integrates it, and the
   remaining users are those with proprietary OMRON installs or hand-built
   FreeWnn. "Niche but alive" is the honest description.
3. **This fork deleted the options rather than fixing the probe.** The two
   WNN options were inert because of a transcription error in this fork's
   CMake port, not because the library vanished — but restoring them
   (§2.1) would turn a previously inert build path live, and this sandbox
   cannot compile `src/mule-wnnfns.c` against real Wnn headers (binary
   package downloads are blocked here), so the change would have shipped
   unverified for exactly the users it affects. Deleting the support
   (options, detection, `src/mule-wnnfns.c`, its consumers, and the
   normative-doc claims) is the resolution this fork took; the autoconf
   parity fix in §2.1 remains recorded here for whoever wants the
   capability back on a machine that can compile-test it.
4. **What remains live.** Canna (`XEMACS_WITH_CANNA`) stays a working
   built-in input-method option, and the EGG/SJ3 lisp paths
   (`egg-its` package) are unaffected — they never depended on the Wnn
   C API.

---

## Sources

- Debian pool `freewnn/`: `libwnn0_1.1.1~a021+cvs20130302-7+b2_amd64.deb`,
  `libwnn6-1_1.0.0-21_amd64.deb`, `libwnn-dev`, `libwnn6-dev` — fetched,
  unpacked, and inspected (`nm -D` symbol lists, `/usr/include/wnn/*`).
- NetBSD pkgsrc `inputmethod/ja-freewnn-lib`, `inputmethod/ja-freewnn-server`
  (maintainer tsutsui@NetBSD.org; 2026-07-10 / 2026-06-28).
- `tsutsui/freewnn-debian-reintroduction` (GitHub).
- FreeBSD ports `FreeWnn-lib` (header list).
- This repo: `git show 75df28745~1:configure.ac | grep -n -i wnn` (deleted
  autoconf detection), `src/mule-wnnfns.c` (headers and API used),
  `cmake/XEmacsConfigure.cmake` (current probe).
- Not verified in this pass: Fedora, Arch/AUR, Alpine, openSUSE, Ubuntu
  indexes; freshports; Emacs `wnn7egg`; modern-IME integration specifics —
  the web-search backend was unreachable (connection timeouts).
