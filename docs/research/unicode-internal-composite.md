# Composite Characters vs. Unicode Normalization

## Overview

XEmacs has a legacy "Composite Characters" feature that allows arbitrary strings of characters to be combined into a single internal character (`Ichar`) via "overstriking." The feature is implemented via a dedicated Mule charset (`Vcharset_composite`) and a hash-table mapping of strings to internal character codes.

The feature is disabled by default (guarded by the `ENABLE_COMPOSITE_CHARS` macro, which is not set in any current build configuration). A hard `#error` prevents it from being compiled alongside the `UNICODE_INTERNAL` feature.

**Recommendation: Remove or fully defer the legacy composite character system.** The feature is unused, architecturally obsolete, and fundamentally incompatible with the UTF-8 internal representation that `UNICODE_INTERNAL` aims to achieve.

---

## 1. What the Feature Does

The "Composite Characters" feature is a mechanism for **arbitrary overstriking**:

- `make-composite-char` (in `src/text.c:5696`) takes a string and converts it into a single `Ichar`.
- Internally, this `Ichar` is allocated from a special, 96x96 internal Mule charset called `Vcharset_composite` (defined in `src/mule-charset.c:2005`).
- `composite-char-string` (in `src/text.c:5708`) extracts the original string from the `Ichar`.
- In ISO-2022 encoding, composite strings are wrapped in `ESC 0` (start composing) and `ESC 1` (end composing) markers (`src/mule-coding.c:2256`).
- The feature is designed to "make new characters by overstriking other ones" (`man/lispref/mule.texi:22`).

This is distinct from Unicode normalization or combining character composition (e.g., combining an 'a' with an accent to make an 'á'). It is a general-purpose "bundle these N characters into one glyph" mechanism.

---

## 2. The Conflict

The `#error` guard in `src/mule-coding.c:45` explicitly prevents compilation if both `ENABLE_COMPOSITE_CHARS` and `UNICODE_INTERNAL` are defined:

```c
#if defined (ENABLE_COMPOSITE_CHARS) && defined (UNICODE_INTERNAL)
#error "No prayer of getting these two working in its current shape"
#endif
```

### Why they conflict:

- `UNICODE_INTERNAL` changes the internal character representation from Mule's bit-field `Ichar` (which encodes charset + codepoints) to a UTF-8-based `Ichar` (which encodes a Unicode codepoint).
- The legacy composite character system is built on `Vcharset_composite`, which is a Mule charset.
- The `Ichar` values generated for composite characters depend on the legacy charset grid layout.
- In `src/unicode.c:3731`, the `unicode_encode` function has a branch under `#ifdef ENABLE_COMPOSITE_CHARS` that assumes a legacy Mule `Ichar` and uses `charset_codepoint_to_ichar`. This would break under `UNICODE_INTERNAL`, where internal characters are Unicode codepoints, not Mule charset codepoints.
- In `src/mule-coding.c:2612`, `iso2022_decode` collects "composite" characters into a dynamic array and calls `lookup_composite_char`, which allocates an `Ichar` from the 96x96 `Vcharset_composite` grid.

---

## 3. Current Status and Usage

The feature is currently **inert** in the codebase:

- `ENABLE_COMPOSITE_CHARS` is not defined by `configure.ac`, `CMakeLists.txt`, or any build system configuration.
- No user-facing Lisp packages or standard library code actively use `make-composite-char` or `composite-char-string`.
- `lisp/mule/mule-composite.el` exists but is a "stub" wrapper that relies on the C-level `make-composite-char`, which is not compiled in.
- The manual admits "Composite characters are not yet completely implemented" (`man/lispref/mule.texi:604`).
- In `src/chartab.c:2265`, references to `COMPOSITE_CHAR_P` and `cmpchar_component` are undefined macros that would fail to compile if `ENABLE_COMPOSITE_CHARS` were enabled.

---

## 4. Can Unicode Normalization Replace It?

No. Standard Unicode normalization (NFC/NFD) and combining character composition do not provide a 1:1 replacement for arbitrary string-to-glyph overstriking. Unicode's composition rules are limited to predefined canonical sequences (like precomposed Latin characters or specific combining marks).

However, because the legacy composite character feature is unused and broken, there is no requirement to port it to Unicode internals. If a user needs to represent a specific "overstruck" character, the correct modern approach is to use a Unicode codepoint (such as a ligature, a combining character sequence, or a character from the Private Use Area).

---

## 5. How to Modify for Coexistence

If the legacy composite character system were a hard requirement, it would need to be modified to coexist with UTF-8 internals by:

1. **Replacing `Vcharset_composite` with a PUA-based mapping**: Instead of allocating composite characters from a Mule 2D charset grid, the system would need to map strings to codepoints in the Unicode Private Use Area (U+E000–U+F8FF).
2. **Updating `lookup_composite_char`**: The function would return a Unicode PUA codepoint instead of a Mule `Ichar`.
3. **Decoupling from Mule charsets**: All code that checks `EQ (charset, Vcharset_composite)` (e.g., in `src/unicode.c` and `src/mule-coding.c`) would need to be replaced with a check for "is this a PUA composite character?"
4. **Updating ISO-2022 and Unicode encoding/decoding**: The `ESC 0` / `ESC 1` mechanism would need to be mapped to/translated from PUA codepoints under UTF-8 internals.

This is a massive amount of work for a feature that is not currently active or used.

---

## 6. Summary

- **Is it a requirement?** No. The feature is disabled and unused.
- **Can it be replaced?** Not by standard Unicode composition, but it doesn't need to be.
- **How to fix the conflict?** Remove the `ENABLE_COMPOSITE_CHARS` support blocks from the codebase, or explicitly document that the feature is dead and incompatible with `UNICODE_INTERNAL`.
