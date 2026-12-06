# Research: Redisplay Assumptions on Mule Ichar under UTF-8 Internals (Issue #196)

## Research Scope
This research targets the specific `@@####` audit markers in the redisplay and font handling code. While the general concept of unicode-internal is a large task, we are cataloging the specific locations flagged in #187.

## Overview
The `@@####` audit (#187) flagged several locations in the redisplay and glyph handling code that rely on mapping characters (`Ichar`) to a "national charset" to determine font selection. Under `UNICODE_INTERNAL`, where `Ichar` is a Unicode codepoint, this mapping is fundamentally obsolete and potentially incorrect, as characters may not belong to a single discrete charset.

## Broken Assumptions Catalog

### 1. Font Lookup in Redisplay (`src/redisplay.c`)
- **Location**: line 1058 (inside `add_ichar_rune_1`)
- **Assumption**: Uses `buffer_ichar_charset_obsolete_me_baby` to find a charset for the current character, then uses that charset to retrieve/ensure a font instance from the `face_cachel`.
- **UNICODE_INTERNAL Impact**: Broken. Mapping a codepoint to a charset just to index a font cache is a legacy Mule behavior. Font lookup should be based on the codepoint itself.
- **Blast Radius**: `add_ichar_rune_1` and the surrounding rune generation logic.

### 2. String Coalescing (`src/redisplay-xlike-inc.c`)
- **Location**: lines 214, 229, 256 (inside `XLIKE_output_display_block`)
- **Assumption**: Uses the `charset` of the character to determine if a sequence of runes can be output as a single string. If the charset changes, the output string is broken.
- **UNICODE_INTERNAL Impact**: Broken. Coalescing should be based on the actual font instance used, not an intermediate charset identifier.
- **Blast Radius**: `XLIKE_output_display_block` and potentially other `XLIKE` output routines.

### 3. Widget Font Selection (`src/glyphs-msw.c`)
- **Location**: line 1820 (inside `charset_of_text`)
- **Assumption**: `charset_of_text` attempts to find the first non-ASCII charset in a string to decide which font to use for a widget.
- **UNICODE_INTERNAL Impact**: Broken. The concept of "the charset of a string" is invalid for Unicode text.
- **Blast Radius**: `charset_of_text` and callers like `mswindows_widget_hfont`.

### 4. Font Instantiation Mechanism (`src/fontcolor.c`)
- **Location**: line 1590 (comment block before `font_instantiate`)
- **Assumption**: The `MATCHSPEC` used in the font specifier mechanism is a cons of `(CHARSET . SECOND-STAGE-P)`. The system finds fonts by matching them against a `charset`.
- **UNICODE_INTERNAL Impact**: Broken. This is the root cause. The entire font instantiation pipeline (`find_charset_font` device methods, etc.) is designed around charsets.
- **Blast Radius**: **Deep**. Affects `font_instantiate`, `find_charset_font` (across all devices: X, GTK, MSW, TTY), and the `face_cachel` structure.

### 5. Widget Font Extraction (`src/glyphs-x.c`)
- **Location**: lines 2388, 2422 (inside `very_bogusly_return_only_the_first_needed_font` and `update_widget_face`)
- **Assumption**: Relies on `ensure_face_cachel_complete` to populate the cache, which is internally indexed by charsets. It then simply returns the first font found.
- **UNICODE_INTERNAL Impact**: Indirectly broken. While the "first font" bug is separate, the underlying cache it queries is built on the broken charset assumption.
- **Blast Radius**: Widget-specific font handling in `glyphs-x.c`.

### Related Documentation
See also `docs/research/unicode-internal.md` for the broader architecture of Unicode-internal support.

## Verdict

| Area | Effort | Type | Notes |
|-------|--------|------|------|
| Redisplay/XLIKE | Low/Medium | Logic Change | Replace `buffer_ichar_charset...` calls with direct font/rune lookups. |
| Glyphs (MSW/X) | Medium | Logic Change | Redefine how widgets determine their required fonts. |
| Fontcore/Specifiers | High | Architectural | **Deep Change**. Requires redefining `MATCHSPEC` and the `find_charset_font` device method to use characters/codepoints instead of charsets. |

## Summary of Blast Radius
The "blast radius" is extensive because the charset-based font lookup is a core piece of the XEmacs redisplay architecture. While fixing a few `@@####` markers in `redisplay.c` is easy, they are merely symptoms of the `MATCHSPEC` and `find_charset_font` design in `fontcolor.c`. A proper fix requires a coordinated update to the font specifier pipeline and the `face_cachel` indexing mechanism.
