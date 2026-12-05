# Big5 Strategy under Unicode-Internal

## Question

`README.unicode-internal` states that Big5 should be "one charset instead of two" under
unicode-internal, but commit `3c4c81890` (2017-10-06) dropped that attempt. What is the
canonical approach for Big5 encoding in the Unicode-internal architecture, and does it
matter for making unicode-internal the default?

**Recommendation: keep the split (two charsets), defer the question, and fix the stale
README.** See [Recommendation](#recommendation) for details.

---

## 1. What `README.unicode-internal` says (primary source)

The design document (repo root, last modified 2010-03-29; no commit after that date
touched it) makes two Big5-relevant statements:

1. Under "Characters, charsets" (lines 725-726):

   > "Character sets can be an arbitrary one or two-dimensional size -- not restricted
   > to 94 or 96 or 94x94 or 96x96.  Thus, big5 is one charset now instead of two."

2. Under "LIST OF CHANGES MADE" for `mule/chinese.el` etc. (lines 732-734):

   > "-- with unicode-internal, big5 is one charset instead of 2, so conditionalize
   > code that uses big5 charset(s) to work both ways, looking for
   > (find-charset 'chinese-big5-1)."

Additionally, the 2010 to-do list (lines 39-40, 66-69) records:

   > "4. At some point, eliminate Big5 and Shift-JIS coding systems in favor of
   > multibyte.  STATUS: NOT DONE"

and the longer-term section (lines 427-428):

   > "With implementation of the multibyte decoder, we could remove shift-jis and big5
   > as special cases except under old-Mule."

The "one charset" statement was introduced in 2010 (commits `9973e7df1` /
`903182012`, Ben Wing) and was **never updated** after the 2017 revert; the file has
been stale since 2010-03-29.

---

## 2. What commit `3c4c81890` actually did

- Author: Aidan Kehoe, 2017-10-06. Subject: "Drop Ben's attempt to make Big5 into one
  charset, unicode-internal."
- The commit message (verbatim, from `src/ChangeLog` and `lisp/ChangeLog` additions in
  the same commit) states:

  > "Remove the attempt to implement Big5 as one charset under unicode-internal; this
  > makes unicode-internal builds incompatible with byte-code compiled by 21.4 and
  > even source code, e.g. leim/quail/Punct-B5.el."

  > "This is incompatible with byte-compiled code from 21.4, which uses the hackish
  > chinese-big5-1, chinese-big5-2 charsets with ISO-2022 escapes to encode these
  > characters. **If at some point in the future where we use UTF-8 for compiled code
  > this could be revisited.**"

- What it changed: removed the unified `'chinese-big5'` charset (which existed only
  under `#ifdef UNICODE_INTERNAL`) and made `chinese-big5-1`/`chinese-big5-2`
  **unconditional** (both builds now use the two-charset layout). Affected files:
  `lisp/mule/mule-charset.el`, `lisp/mule/chinese.el`, `lisp/mule/mule-category.el`,
  `src/lisp.h`, `src/mule-charset.c`, `src/mule-coding.c`, `src/text.c`,
  `src/unicode.c`.
- `3c4c81890` is an ancestor of the current HEAD (`xemacs-cmake`), and is contained in
  tags `r21-5-35`, `r21-5-36`, `r21-5-latest-beta`.
- The last C-code remnants of the unified charset (`Vcharset_chinese_big5`
  declaration, `fontcolor-xlike-inc.c` charset table entry) were cleaned up in a
  follow-up commit `13078ea2e` (2017-11-05, "Remove the last of the unified Big5
  charset from the C code.").
- **The 2017 decision was explicitly contingent, not permanent:** the ChangeLog clause
  "If at some point in the future where we use UTF-8 for compiled code this could be
  revisited" makes the constraint the *file/byte-code format* used for
  `chinese-big5-1`/`chinese-big5-2`, not unicode-internal per se.

### Historical sequence of the single-charset design

| Commit | Date | Author | What it did |
|--------|------|--------|-------------|
| `e310ca588` | 2010-01-15 | Ben Wing | "Under Unicode-internal, single chinese-big5 charset" — introduced the single-charset design in `lisp/unicode.el`. |
| `4f8768681` | 2010-01-17 | Ben Wing | Moved official charset creation (incl. Big5) from C to `lisp/mule/mule-charset.el`. |
| `7704fc740` | 2010-02-20 | Ben Wing | "many bug fixes for ben-unicode-internal; fairly stable now" — merged `ben-unicode-internal` into mainline; Big5 single-charset stabilized in `src/mule-coding.c`. |
| `3c4c81890` | 2017-10-06 | Aidan Kehoe | **Reverted** the single-charset design for 21.4 byte-code compatibility. |
| `13078ea2e` | 2017-11-05 | Aidan Kehoe | Removed the last unified-charset C traces. |

---

## 3. Current state of Big5 charsets

### 3.1 How many Big5 charsets exist today?

**Exactly two, unconditional in all builds:**

- `'chinese-big5-1` — "Frequently used part (A141-C67F) of Big5 (Chinese
  traditional)", defined in `lisp/mule/mule-charset.el:1287` (dimension 2, 94 chars).
- `'chinese-big5-2` — "Less frequently used part (C940-FEFE) of Big5 (Chinese
  traditional)", defined in `lisp/mule/mule-charset.el:1300` (dimension 2, 94 chars,
  carries the `unicode-map` with the special `big5` load flag).

There is **no** `'chinese-big5` single charset, **no** `big5-hkscs` charset, and no
`charset-big5-*` variants in `lisp/` or `src/` (the string `"kHKSCS"` appears only in
a docstring at `lisp/descr-text.el:347`). The `Vcharset_chinese_big5_1` /
`Vcharset_chinese_big5_2` global slots in `src/mule-charset.c:63-64` are now
**unconditional** (not under any `#ifdef`), while `Vcharset_japanese_shift_jis`
(`src/mule-charset.c:65-67`) remains conditional on `UNICODE_INTERNAL` — the
conditional machinery for a unified Shift-JIS survived the 2017 revert, but the Big5
portion did not.

### 3.2 The C-side comment explaining why the split persists

`lisp/mule/mule-charset.el:1282-1285` (added by `3c4c81890`):

> "Since escape-quoted, used for byte-compiled files and auto-saves even on
> unicode-internal, is ISO 2022-based, it's not practical to switch, as Ben
> attempted to do, to a single Big5 charset for unicode-internal; doing this would
> mean byte-complied code from 21.4 would error on 21.5."

This comment is the in-repo record of the compatibility constraint.

### 3.3 How `big5` coding system works today

The `big5` coding system is a **native C coding-system type**, not a CCL program:

- `src/mule-coding.c:924` — `DEFINE_CODING_SYSTEM_TYPE_WITH_DATA (big5);`
- `src/mule-coding.c:939-941` — C-side rationale for the split:
  "Since the number of characters in Big5 is larger than maximum characters in Emacs'
  charset (96x96), it can't be handled as one charset. So, in XEmacs, Big5 is divided
  into two: `charset-big5-1` and `charset-big5-2`."
- `src/mule-coding.c:982-1002` — `DECODE_BIG5` macro assigns a decoded Big5 byte pair
  to `Vcharset_chinese_big5_1` if first byte `< 0xC9`, else to
  `Vcharset_chinese_big5_2` (offsetting `I`).
- `src/mule-coding.c:1004-1015` — `ENCODE_BIG5` macro inverts this.
- `src/mule-coding.c:1034-1076` — `big5_decode` / `big5_encode` use
  `DECODE_BIG5`/`ENCODE_BIG5` and the two-charset split unconditionally; there are no
  `#ifdef UNICODE_INTERNAL` branches around the Big5 code paths anymore.
- `lisp/mule/chinese.el:280-298` — `(make-coding-system 'big5 'big5 ...)` and
  `(define-coding-system-alias 'cn-big5 'big5)`; the CCL program
  `ccl-encode-big5-font` (for X font lookups only, `lisp/mule/chinese.el:300-317`)
  is wrapped in `(when (find-charset 'chinese-big5-1) ...)` — a guard that is
  currently always true.
- `src/mule-coding.c:4153-4155` (post-refactor location of `init_mule_coding`) —
  `Vbig5_precedence` is set to `(list2 chinese-big5-1 chinese-big5-2)`
  unconditionally.

The 2010 comment about "hackish" split in `src/mule-coding.c:943-947` (the algorithm
explanation for `DECODE_BIG5`) notes that the split is "according to Ken Lunde's CJKV
book, Big5 itself is split into 'Big Five Level 1' (rows A1-C6) and 'Big Five Level
2' (rows C9-F9)".

---

## 4. What "one charset vs two" actually costs under each encoding scheme

| Scheme | One charset feasible? | Cost of two charsets | Cost of one charset |
|--------|-----------------------|----------------------|---------------------|
| **Old-Mule** | **No** — hard cap is 96×96 per charset (`src/mule-coding.c:939-941`); Big5 is 94×157. | Unavoidable: two 94×94 charsets. N/A (impossible). |
| **Unicode-internal** | **Yes** (charset size is arbitrary under the rewrite; `README.unicode-internal:723-725`). | (a) One extra entry in `Vbig5_precedence` list (`list2` vs `list1`); (b) one extra branch in `DECODE_BIG5` (`if B1 < 0xC9` row test, `src/mule-coding.c:990-995`); (c) Lisp bookkeeping: `chinese-big5/list` tag, `predefined-category-list`, auto-fill-chars loop each enumerate two names instead of one; (d) a special `big5` load flag in `Fload_unicode_mapping_table` (`src/unicode.c`, see the "HACK HACK HACK!" comment at `lisp/mule/mule-charset.el:1310-1317`). | Removes (a)–(d) **but** breaks: (i) byte-compiled files produced by 21.4 or any build whose `.elc` format embeds `chinese-big5-1`/`-2` ISO-2022 escapes; (ii) `.el` source files (e.g. `leim/quail/Punct-B5.el`) that contain raw ISO-2022 escape bytes for the two-charset layout; (iii) autosaves/escape-quoted output. |

The internal text representation is Unicode codepoints under unicode-internal, so
buffers and in-memory data do **not** care which charset names appear in translation
tables — the cost of the split is purely Lisp-level bookkeeping and a two-branch
decode. The cost of unifying is real backward-compatibility breakage.

---

## 5. Would consolidating now break existing files/buffers/mule-data?

- **Buffers**: No. Under unicode-internal, in-buffer text is Unicode codepoints;
  charset identity only matters at the file-encoding boundary.
- **`.elc` files compiled by 21.4 (or by the current 21.5)**: **Yes, they error.**
  The `.elc` format uses `escape-quoted` (ISO-2022-based), which references
  `chinese-big5-1`/`chinese-big5-2` by name. A unified charset means those ISO-2022
  escape sequences no longer map to valid charset names, causing load errors
  (commit `3c4c81890` message, verbatim above).
- **`.el` source files with raw ISO-2022**: **Yes** — e.g. `leim/quail/Punct-B5.el`
  (named explicitly in the commit message).
- **Autosaves**: **Yes** — autosaves also use `escape-quoted` (`lisp/mule/mule-charset.el:1282-1285`).
- **`mule-data` / lcrecord printing**: The charset names appear in printed `.el`
  forms; renaming/removing one name breaks round-trips.

---

## 6. Is this on the critical path for "unicode-internal as default"?

**No.** The known blockers for enabling unicode-internal are:

1. `src/mule-ccl.c:57` — `#error "This file not currently compilable with
   Unicode-internal"` (CCL incompatibility).
2. `src/mule-coding.c:45` — `#error` when `ENABLE_COMPOSITE_CHARS` and
   `UNICODE_INTERNAL` are both defined.

The Big5 one-vs-two question does not block either of these. Furthermore, the
README's own LONGER-TERM plan (`README.unicode-internal:427-428`, lines 39-40)
anticipates eliminating Big5 *as a special-case coding system entirely* in favor of a
generalized multibyte decoder — which would subsume both the "one charset" and "two
charsets" options. The split is the correct canonical choice **given the current
constraint set**; it becomes revisit-able only when the `.elc` file format no longer
embeds ISO-2022 charset names.

---

## 7. Verification of prior research document

`docs/research/unicode-internal.md` (existing) states: "In 2017, commit `3c4c81890`
dropped Ben's attempt to make Big5 into one charset under unicode-internal, citing
incompatibility with byte-code compiled by XEmacs 21.4." — **Confirmed against
`git show 3c4c81890`** (the commit message explicitly says "byte-code compiled by
21.4" and "source code, e.g. leim/quail/Punct-B5.el").

The prior doc also says "Big5 becomes one charset instead of two" under
unicode-internal — **This is the README's 2010 statement and is no longer accurate
as of the current tree**; the 2017 revert superseded it. The prior doc does not
flag this contradiction, which this document resolves.

---

## Recommendation

**Keep the split (two charsets: `chinese-big5-1`, `chinese-big5-2`), defer the
question, and update `README.unicode-internal` to reflect the 2017 decision.**

Rationale:

1. The 2017 revert (`3c4c81890`) was made for a concrete compatibility reason
   (21.4 `.elc` files and `.el` sources using ISO-2022 escapes of the two-charset
   layout), not as a design preference. The commit message explicitly calls the
   decision revisitable ("If at some point in the future where we use UTF-8 for
   compiled code this could be revisited").

2. The split costs nothing under unicode-internal that matters: internal text is
   Unicode codepoints; the split only adds a two-entry precedence list and a row
   test in `DECODE_BIG5`.

3. Unifying now would break `.elc` files and source files across the installed
   ecosystem (21.4 and later builds that use the two-charset names), and would
   break autosaves, with no functional benefit to in-memory text handling.

4. This is **not on the critical path** for enabling unicode-internal; the blockers
   are `mule-ccl.c` (`#error`) and `ENABLE_COMPOSITE_CHARS` (`#error`), neither of
   which is affected by Big5 charset layout.

5. The correct next step is to **update `README.unicode-internal`** to record the
   2017 decision (stale since 2010-03-29), and to note that the one-charset option
   may be reconsidered once the `.elc` file format no longer embeds ISO-2022 charset
   names. The longer-term path (per the README itself) is to remove Big5 as a
   special case via the multibyte decoder, which subsumes this question.

### Concrete actions

- [ ] Update `README.unicode-internal` lines 725-726 and 732-734 to reflect that the
      one-charset design was reverted in `3c4c81890` for 21.4 compatibility, and that
      it is revisit-able once `.elc` format is UTF-8-based.
- [ ] No code change required at this time.
- [ ] Track as a deferred item; re-evaluate when `.elc` file format changes or when
      implementing the multibyte decoder that supersedes Big5/Shift-JIS special cases.

---

## Sources

- `README.unicode-internal` (repo root, 2010-03-29) — Big5 passages: lines 39-40,
  66-69, 427-428, 725-726, 732-734.
- `git show 3c4c81890` — full commit message and diff (2017-10-06, Aidan Kehoe).
- `git show 13078ea2e` — "Remove the last of the unified Big5 charset from the C
  code." (2017-11-05).
- `lisp/mule/mule-charset.el:1282-1319` — comment explaining the 21.4 constraint;
  `chinese-big5-1`/`chinese-big5-2` definitions.
- `src/mule-coding.c:924, 939-941, 982-1015, 1034-1076` — native Big5 coding
  system, `DECODE_BIG5`/`ENCODE_BIG5` macros.
- `src/mule-charset.c:63-67` — `Vcharset_chinese_big5_1/_2` unconditional;
  `Vcharset_japanese_shift_jis` still conditional on `UNICODE_INTERNAL`.
- `lisp/mule/chinese.el:280-317` — `make-coding-system 'big5 'big5`; CCL for font
  lookups.
- `tests/automated/mule-tests.el:166, 881` — `big5` in round-trip coding test;
  `chinese-big5-1` in `charsets-in-region` sorted list.
- `docs/research/unicode-internal.md` — prior investigation; §1.4 and §5.3 both
  correctly describe the 2017 revert.
