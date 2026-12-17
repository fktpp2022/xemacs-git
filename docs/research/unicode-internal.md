# Unicode-Internal Feature in XEmacs

> **STATUS (2026-12): Pre-purge snapshot — historical, not maintained.**
>
> This note records the state of the unicode-internal work *before* the
> old-Mule/CCL purge (spec #208, #217). Its body still describes
> `-DXEMACS_WITH_UNICODE_INTERNAL=OFF` as a selectable fallback and cites
> sources deleted by the purge (e.g. `src/mule-ccl.c`); read it as the
> work log it is, not as a description of the current tree. The
> authoritative records are
> [ADR 0006](../adr/0006-unicode-internal-modernization.md) (the
> modernization decision) and `INSTALL` (the current build).

## Overview

The **unicode-internal** feature is a major architectural change to XEmacs's internal text representation. It replaces the legacy Mule (Multilingual Extension) encoding — which was ISO-2022-oriented and encoded characters via charset IDs with leading bytes — with **UTF-8** as the internal text format.

**Status: Enabled by default in the CMake build since ticket #216. The legacy old-Mule configuration remains selectable via `-DXEMACS_WITH_UNICODE_INTERNAL=OFF` for regression bisection.**

---

## 1. Current Status

### 1.1 Build Configuration

- The feature is controlled by the `--with-unicode-internal` configure option (or the `UNICODE_INTERNAL` C macro).
- **In the CMake build system, it is ON by default** (`cmake/XEmacsOptions.cmake` declares `XEMACS_WITH_UNICODE_INTERNAL ... ON`). A default `cmake ..` therefore selects the Unicode-internal configuration. Passing `-DXEMACS_WITH_UNICODE_INTERNAL=OFF` falls back to the old-Mule representation.
- `cmake/XEmacsConfigure.cmake` sets `UNICODE_INTERNAL 1` in `config.h` when the option is ON, and adds `--with-unicode-internal` to the recorded configuration options when enabled.

### 1.2 Code Base Coverage

The feature is guarded by `#ifdef UNICODE_INTERNAL` / `#ifndef UNICODE_INTERNAL` throughout the codebase. Key file counts:

| File | UNICODE_INTERNAL references |
|------|----------------------------|
| `src/mule-charset.c` | 29 |
| `src/charset.h` | 27 |
| `src/text.h` | 23 |
| `src/unicode.c` | 16 |
| `src/text.c` | 14 |
| `src/mule-coding.c` | 9 |
| `src/faces.c` | 8 |
| `src/buffer.h` | 8 |

There are **20 source files** with `@@####` markers — annotations explicitly stating "places that need work to get Unicode-internal working."

### 1.3 Known Blockers

- **`src/mule-ccl.c` (line 57)**: Contains `#error "This file not currently compilable with Unicode-internal"`. CCL (Code Conversion Layer) is not fully compatible with unicode-internal.
- **`src/mule-coding.c` (line 45)**: `#error "No prayer of getting these two working in its current shape"` when `ENABLE_COMPOSITE_CHARS` and `UNICODE_INTERNAL` are both defined.

### 1.4 Historical Context

- The `ben-unicode-internal` branch was merged into mainline around 2010 (commit `7704fc740`, 2010-02-20).
- The branch was closed in 2011 (`5fd0ea8e9`, 2011-12-29).
- In 2017, commit `3c4c81890` dropped Ben's attempt to make Big5 into one charset under unicode-internal, citing incompatibility with byte-code compiled by XEmacs 21.4.
- The `README.unicode-internal` document (last updated 2010-03-29) is the primary design record.

---

## 2. Overarching Goal

### 2.1 Problem with Old-Mule Encoding

The legacy Mule internal encoding was **ISO-2022-oriented**. It explicitly encoded the national character set associated with each character. A character's internal representation (Ichar) was a 21-bit integer with bits meaningfully arranged according to a complex charset/leading-byte scheme.

Key limitations:
- A character **explicitly encodes its charset** via leading bytes (0x80-0x9F range).
- It **cannot represent all of Unicode at once** — only the charsets explicitly defined.
- The encoding is complex and difficult to maintain (e.g., Big5 was split into two charsets: `chinese-big5-1` and `chinese-big5-2`).

### 2.2 Unicode-Internal Solution

The unicode-internal feature replaces this with **UTF-8 as the internal text format**:

- Characters **ARE Unicode codepoints** (ISO-10646 values).
- An Ichar directly reflects a Unicode codepoint (with some code values reserved for internal XEmacs purposes).
- Internal text is a contiguous array of **UTF-8 bytes** (1-6 bytes per character).
- Charsets are no longer encoded into the character itself; instead, a translation table maps Unicode codepoints to charset IDs.
- **Big5 becomes one charset instead of two.**
- **Leading bytes disappear** from the internal representation.

As documented in `src/lisp.h` (lines 624-628):

> "Under Mule, text can be represented in more than one way. The 'default' format is variable-width (1 to 4 bytes, or 1 to 6 bytes for unicode-internal) and compatible with ASCII — ASCII chars are stored in one byte, as themselves, and all other chars use only high bytes."

### 2.3 Expected Benefits

- **Simpler internal representation**: characters are just Unicode codepoints, no charset ID mangling.
- **Full Unicode support**: all 1,114,112 Unicode codepoints can be represented.
- **Better compatibility** with external Unicode-aware systems and libraries.
- **Unified handling** of all scripts without charset-specific encoding schemes.

---

## 3. Remaining Tasks

Based on `README.unicode-internal` (2010) and source code analysis, the following work remains:

### 3.1 Short-Term / Critical Items

1. **CCL Compatibility**: CCL (Code Conversion Layer) is not compilable with unicode-internal (`mule-ccl.c:57`). The README says CCL should be allowed and made to work "as well as possible."

2. **Composite Characters**: `ENABLE_COMPOSITE_CHARS` and `UNICODE_INTERNAL` cannot coexist (`mule-coding.c:45`).

3. **Testing**: Need to test under both unicode-internal and old-Mule, including:
   - iso2022-encoded file read/write
   - private Unicode space handling
   - symbol font display (continuation-glyphs)

4. **Error Handling**: Review all uses of `CONVERR_SUCCEED`, `CONVERR_USE_PRIVATE`, and `CONVERR_SUBSTITUTE`. Document private Unicode codepoint usage.

5. **Redisplay**: Fix `describe-char-display` in `descr-text.el` (removed `ccl-encode-to-ucs-2`).

### 3.2 Longer-Term Items

1. **Multibyte Coding System**:
   - Implement coding priorities (currently returns garbage: `no-conversion` or `iso-8-1`).
   - Implement a multibyte detector (NOT DONE as of 2010).
   - Eliminate Big5 and Shift-JIS coding systems in favor of multibyte (NOT DONE as of 2010).

2. **Unicode Precedence Lists**:
   - Implement buffer-local unicode-precedence list.
   - Convert precedence lists to structures with cached info (ASCII short-circuit, global vs. buffer-local).

3. **Font Handling**:
   - Remove charset-to-font mapping in `face_cachel`.
   - Implement character-based font mapping with caching.
   - Language-specific font lookup.

4. **Query Coding System Interface**:
   - New `struct convert_error` with `num_error_source`, `num_error_out`, `how_to_convert`.
   - New lstream methods: `read_from_converter()`, `write_to_converter()`.
   - This would enable precise error reporting during file I/O.

5. **Private Characters**:
   - Make private Unicode codepoints (for iso2022-preservation) function like normal characters.
   - Provide conversion functions from private to normal Unicode.

6. **Text Properties Serialization**:
   - Serialize text properties into byte streams for conversion routines.
   - Ensure all operations preserve text properties.

### 3.3 Documentation

The `README.unicode-internal` lists remaining documentation: `unicode.el`, `man/internals/internals.texi`, `nt/config.inc.samp`, `nt/xemacs.mak`, `src/Makefile.in.in`, `src/charset.h` — marked as "zzz.[ch]" (unfinished).

The `internals.texi` document does contain unicode-internal documentation (lines 10654-10661, 11500+), but it appears incomplete and may not reflect the current state.

---

## 4. Internal Encoding Details

### 4.1 Old-Mule vs. Unicode-Internal Comparison

| Aspect | Old-Mule | Unicode-Internal |
|--------|----------|------------------|
| **Character representation (Ichar)** | 21-bit integer, charset ID + leading bytes | Unicode codepoint (ISO-10646) |
| **Text in buffer** | Variable-width, 1-4 Ibytes, leading-byte encoded | UTF-8, 1-6 bytes |
| ** Charset encoding** | Explicit in character (leading byte) | Implicit via translation table |
| **Big5** | Two charsets (`chinese-big5-1`, `chinese-big5-2`) | One charset |
| **ASCII compatibility** | ASCII (0-127) stored as themselves | ASCII (0-127) stored as themselves |

### 4.2 Key Data Structures

- **`Ichar`**: `typedef int Ichar;` — the character value (Unicode codepoint under unicode-internal).
- **`Itext`**: `typedef Ibyte Itext;` under old-Mule; `typedef unsigned short Itext;` under `UTF16_IBYTE_FORMAT`.
- **`Raw_Ichar`**: The raw value as stored in the buffer (same as Ichar in default format).

### 4.3 The `@@####` Convention

In `src/lisp.h` (line 86):

> "@@#### marks places that need work to get Unicode-internal working, i.e. using UTF-8 as the internal text format."

These markers appear in 20 source files, indicating incomplete migration work.

---

## 5. Contradictions and Observations

1. **UTF-16 Plan vs. Ben's Assessment**: `text.c` section 8 ("Using UTF-16 as the default text format") outlines an extensive migration plan for UTF-16. However, `lisp.h` (lines 629-633) states Ben's view that fixed-width formats "is likely to give years of subtle bugs, so is not worth the work." This is a genuine contradiction between two documents by the same author.

2. **CCL Status**: The README says CCL should be allowed under unicode-internal, but `mule-ccl.c` has a hard `#error` preventing compilation.

3. **Big5 One-Charset Attempt**: The README says Big5 is one charset under unicode-internal, but commit `3c4c81890` (2017) dropped this attempt due to 21.4 incompatibility.

4. **Stale To-Do List**: The README's "STILL TO DO" list (line 761-763) references files that were already changed ("LIST OF CHANGES MADE" section), indicating the list is partially stale.

---

## 6. Central Files

| File | Role |
|------|------|
| `src/text.c` / `src/text.h` | Core text format definitions, Ichar/Itext, conversion routines |
| `src/lisp.h` | Typedefs, @@#### marker convention, internal encoding docs |
| `src/unicode.c` | Unicode tables, JIT charsets, `Fprovide("unicode")` |
| `src/charset.h` | Charset structure definition |
| `src/mule-charset.c` | Charset registry, fixed unicode charsets |
| `src/mule-coding.c` | Coding system conversions |
| `src/chartab.c` | Char tables (rewritten for unicode-internal) |
| `src/buffer.h` | Buffer structures, USED_IF_UNICODE_INTERNAL macros |
| `src/compiler.h` | `USED_IF_UNICODE_INTERNAL`, `USED_IF_MULE_NOT_UNICODE_INTERNAL` |
| `src/intl.c` | `Fprovide("unicode-internal")` feature |
| `README.unicode-internal` | Primary design document (770 lines, 2010) |
| `man/internals/internals.texi` | Internals manual with unicode-internal documentation |

---

## 7. Conclusion

The unicode-internal feature represents a **partially implemented, deferred major refactor** of XEmacs's text handling. The core infrastructure (Ichar as Unicode codepoint, UTF-8 internal text, charset translation tables) is in place and conditionally compilable, but key components (CCL, composite characters) remain broken, and the feature is not enabled in any standard build.

The design is sound in principle — UTF-8 as internal encoding is a modern, widely-supported choice — but the implementation has stalled, with blockers that would require significant work to resolve.

---

## Sources

- `README.unicode-internal` (repo root, 770 lines, last updated 2010-03-29)
- `src/config.h.in` line 661, `src/config.h.in.cmake` line 262 — `UNICODE_INTERNAL` macro definition
- `configure.ac` lines 892-900, 4360-4362 — `--with-unicode-internal` option
- `cmake/XEmacsConfigure.cmake` lines 391-392 — CMake deliberately does not set it
- `src/intl.c` lines 199-201 — `(featurep 'unicode-internal)` provision
- `src/lisp.h` lines 624-633, 86 — internal encoding docs, @@#### convention
- `src/text.c` lines 95-171, 1268-1963 — internal format discussion, unicode-internal code
- `src/text.h` lines 31-96 — text format notes, validation asserts
- `src/mule-ccl.c` line 57 — `#error` blocker
- `src/mule-coding.c` line 45 — `#error` blocker
- `src/unicode.c` lines 4307-4320 — `Fprovide("unicode")`
- `src/tests.c` lines 61-96 — unicode-internal test helpers
- `man/internals/internals.texi` lines 10654-10661, 11500-11725 — internals manual
- Git commit `7704fc740` (2010-02-20) — "many bug fixes for ben-unicode-internal; fairly stable now"
- Git commit `3c4c81890` (2017-10-06) — "Drop Ben's attempt to make Big5 into one charset, unicode-internal"
- Git branch `origin/ben-unicode-internal` — closed 2011-12-29

Co-Authored-By: Claude Code <noreply@anthropic.com>
