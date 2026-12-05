# CCL (Code Conversion Layer) Under Unicode-internal

Ticket: #188 — "Decide: Support for Code Conversion Layer (CCL) under Unicode-internal"
Date: 2026-12-05

## Summary

CCL (Code Conversion Language) is a small, bytecode-like language for implementing code
conversions. It is used in XEmacs for two purposes:

1. **Font encoding**: Converting charset indices to font code points for charsets that
   need a non-trivial mapping (e.g. Big5, Ethiopic).
2. **CCL-based coding systems**: a generic coding-system type that uses CCL programs
   for encode/decode.

The `#error` in `src/mule-ccl.c:57` that blocked `UNICODE_INTERNAL` builds has been
**commented out since 2010** (commit `e10d60281`). CCL *compiles* under
`UNICODE_INTERNAL`, but its instructions still assume the old Mule charset model
(charset ID + 1–2 octets), which is fundamentally incompatible with a UTF-8 internal
representation.

## The `#error` — what it says and when it fires

The text on `src/mule-ccl.c:57` reads:

```c
/* #error This file not currently compilable with Unicode-internal */
```

It is inside an `#ifdef UNICODE_INTERNAL` block (line 32) and is **commented out**.
The long comment above it (lines 33–55) explains the design conflict: CCL instructions
stick the charset ID and the 1–2 octets of a national-character-set codepoint into
separate numeric registers, and some CCL programs hard-code internal charset-ID values.
The comment concludes that "with the adoption of internal Unicode support and the
expansion of the concept of a charset to cover any character set indexed by one or two
bytes, all of the current major CCL applications can be done in other fashions."

**Commit history**:
- `d0adc38b7` (2009-12-26) — `#error` introduced in the final CVS version of
  `ben-unicode-premerge`.
- `e10d60281` (2010-01-10) — Ben Wing commented out the `#error` and simultaneously
  removed the `HAVE_CCL` conditionalization: "Removed conditionalization on HAVE_CCL
  or (featurep 'ccl), it will be present even in Unicode-internal".

So the `#error` **does not fire** under `UNICODE_INTERNAL`. It is a historical
comment explaining why CCL cannot be ported *faithfully* (i.e., with the same
instruction semantics), not a hard build blocker.

## What depends on CCL at runtime

### Font-encoding use (charset `ccl-program` property)

`lisp/mule/chinese.el:302–317` defines `ccl-encode-big5-font` and attaches it to
`chinese-big5-1` and `chinese-big5-2` via `set-charset-ccl-program`.
`lisp/mule/ethiopic.el:41–60` does the same for the Ethiopic charset.

`src/redisplay-x.c:686–727` (`separate_textual_runs_mule`) checks
`XCHARSET_CCL_PROGRAM` and, if set, runs the CCL program to convert the internal
codepoint to the font-index bytes before rendering.

This path is the **primary live CCL use** under X11. It is gated behind
`#ifndef XEMACS_USE_XFT` (line 586 of `src/redisplay-x.c`). `XEMACS_USE_XFT` is
defined by `src/console-xlike-inc.h:110` when building the X flavor
(`THIS_IS_X` and `HAVE_XFT`), which is the default CMake build
(`cmake/XEmacsConfigure.cmake:542` sets `HAVE_XFT 1` when Xft is found and
X11 is enabled). So in the standard build, `separate_textual_runs_xft_mule`
(lines 515–583) is used instead; that function does **not** use CCL — it goes
directly through `buffer_ichar_to_charset_codepoint` and writes UTF-32
codepoints to the display. The CCL-based `separate_textual_runs_mule`
(line 602) is only reached in non-Xft X11 builds.

### Coding-system type `ccl`

`src/mule-coding.c:3877–3991` implements the `ccl` coding-system type
(`DEFINE_CODING_SYSTEM_TYPE_WITH_DATA (ccl)` at line 3912). No Lisp coding system
in the tree is defined with the `ccl` type: a grep of all
`make-coding-system` / `define-coding-system` calls in `lisp/mule/*.el`
shows only `'multibyte`, `'iso2022`, `'big5`, `'shift-jis`, and `'no-conversion`
types. The `README.unicode-internal` "CCL changes" section says the Koi8 CCL coding
system was replaced with a `multibyte` coding system (`README.unicode-internal:664`),
which is reflected in `lisp/mule/cyrillic.el:132` (`koi8-r` is `'multibyte`).

So the `ccl` coding-system type has **no in-tree users** and is dead infrastructure
from XEmacs' perspective.

### `ccl-execute` / `ccl-execute-on-string` / `register-ccl-program`

These are C subr defined in `src/mule-ccl.c` and exported to Lisp. Their users:

- `lisp/descr-text.el:987` — `describe-char-display` calls `ccl-execute` to
  compute the font index for a character when the charset has a `ccl-program`.
  The function is annotated with `@@####` on line 963: "We've eliminated
  ccl-encode-to-ucs-2 and encode-as-utf-8. … This whole function is pretty
  junky."
- `tests/automated/ccl-tests.el` — tests CCL directly.
- `tests/automated/mule-tests.el:810–844` — regression tests for CCL-related
  bugs.

### `lisp/mule/ccl.el`

The CCL compiler itself (1563 lines). It compiles CCL source into a vector of
integers that `ccl-driver` in `mule-ccl.c` executes. Loaded at startup by
`(require 'ccl)` in `lisp/mule/chinese.el:32`.

## What a port would require

The design conflict is fundamental: CCL instructions assume `r0` holds a charset ID
and `r1`/`r2` hold 1–2 octets of a national-charset codepoint. Under
`UNICODE_INTERNAL`:

- `r0` (charset ID) is still meaningful as a translation-table key, but the
  character value in `r1`/`r2` would be a UTF-8 codepoint fragment, not a
  charset index.
- `CCL_ReadMultibyteCharacter` and `CCL_WriteMultibyteCharacter` (lines ~1400–1580
  of `mule-ccl.c`) call `internal_to_external_charset_codepoint` and
  `external_to_internal_charset_codepoint`, which under `UNICODE_INTERNAL` map
  UTF-8 codepoints to charset indices via unicode translation tables. The
  semantics differ enough that existing CCL programs (which assume
  `read-multibyte-character` yields the raw charset index, not a Unicode
  codepoint) would silently produce wrong results.
- `CCL_MuleToUnicode` / `CCL_UnicodeToMule` are no-ops or errors under
  `UNICODE_INTERNAL` (the "Mule" concept no longer exists internally).

A faithful port would require rewriting the CCL instruction set or adding
compatibility shims for each `read-multibyte-character` /
`write-multibyte-character` / `translate-character` call site. Given that the
two in-tree CCL programs (`ccl-encode-big5-font`, `ccl-encode-ethio-font`)
use only basic arithmetic and `charset-id`, a limited "big5/ethiopic font
encoders" port is feasible — but the general-purpose `ccl` coding-system type
and the public `ccl-execute` / `ccl-compile` API would still be broken for
any program that uses charset I/O instructions.

## What removal would touch

Files that would need to be changed or removed:

- `src/mule-ccl.c` (2605 lines) — the interpreter itself.
- `src/mule-ccl.h` (125 lines) — API declarations.
- `src/charset.h` — `ccl_program` field in `Lisp_Charset` struct;
  `CHARSET_CCL_PROGRAM` / `XCHARSET_CCL_PROGRAM` macros.
- `src/mule-charset.c` — `set-charset-ccl-program`, charset property handling
  for `:ccl-program`.
- `src/mule-coding.c` — `ccl` coding-system type (~lines 3870–3995),
  `INITIALIZE_CODING_SYSTEM_TYPE_WITH_DATA (ccl)` call.
- `src/redisplay-x.c` — `need_ccl_conversion` path in
  `separate_textual_runs_mule`.
- `lisp/mule/ccl.el` (1563 lines) — the CCL compiler.
- `lisp/mule/chinese.el` — `define-ccl-program ccl-encode-big5-font` and
  `set-charset-ccl-program` calls.
- `lisp/mule/ethiopic.el` — same for Ethiopic.
- `lisp/descr-text.el:963–991` — `describe-char-display` CCL path.
- `tests/automated/ccl-tests.el` and CCL sections of
  `tests/automated/mule-tests.el`.

## Does GNU Emacs still ship CCL?

GNU Emacs has kept `lisp/mule/ccl.el` and `src/mule-ccl.c` in the source tree
through Emacs 29. `lisp/mule/ccl.el` in XEmacs is "synched up with FSF 21.0.90"
(line 24 of `lisp/mule/ccl.el`), so it tracks the same API. Users who write
CCL coding systems for GNU Emacs could conceivably use them under XEmacs with
`UNICODE_INTERNAL` off. Under `UNICODE_INTERNAL` the CCL-based coding-system
type is already broken (the `#error` was an admission of this). Removal of
the CCL coding-system type is therefore a loss for GNU-oriented Lisp users
only in the narrow case of writing new `ccl`-type coding systems — which is a
feature that was already not supported in a unicode-internal build.

## Recommendation

**Remove** the CCL coding-system type and the public `ccl-execute` /
`ccl-execute-on-string` / `register-ccl-program` API, but **keep** the
minimal font-encoding path needed for Big5 and Ethiopic charsets under
X11 non-Xft display.

Rationale:

1. The `ccl` coding-system type has zero in-tree users and is broken under
   `UNICODE_INTERNAL` by design (per the `mule-ccl.c` comment and Ben Wing's
   2010 commit message). Keeping it as dead code adds maintenance burden
   without user benefit.

2. The `define-ccl-program` / `set-charset-ccl-program` / font-encoding
   path is small (two CCL programs: `ccl-encode-big5-font` and
   `ccl-encode-ethio-font`). These two programs can be replaced by simple
   C functions (`big5-font-index` and `ethiopic-font-index`) attached to
   the charset via a new `font-index-function` property, eliminating the
   need for the CCL interpreter entirely.

3. The CCL interpreter (`mule-ccl.c`, 2605 lines) and CCL compiler
   (`lisp/mule/ccl.el`, 1563 lines) are large, obscure, and have no
   remaining users if the two font encoders are ported to plain C.

4. `ccl-tests.el` and the CCL sections of `mule-tests.el` would be
   removed.

The net result: `src/mule-ccl.c` and `lisp/mule/ccl.el` deleted;
`ccl` coding-system type removed from `mule-coding.c`; charset
`ccl-program` property replaced by a `font-index-function` property;
Big5 and Ethiopic font encoders rewritten as C functions. The `UNICODE_INTERNAL`
build is unblocked (it already is in practice since 2010, but the code no
longer carries dead CCL infrastructure).
