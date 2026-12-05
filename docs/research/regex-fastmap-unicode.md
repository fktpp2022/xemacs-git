# Research: Regex Fastmap Correctness under UNICODE_INTERNAL

## Overview
Issue #192 investigates whether the regex fastmap logic in `src/regex.c` remains correct when XEmacs transitions to `UNICODE_INTERNAL` (where `Ichar` is a Unicode codepoint and the internal representation is UTF-8).

## The Fastmap Mechanism
The fastmap is a 256-byte bitmap (`struct re_pattern_buffer->fastmap`) used to quickly skip characters that cannot possibly start a match. It is indexed by the **first byte** (lead byte) of the character's internal representation.

During search, the engine checks `fastmap[*tempch]` (where `*tempch` is the lead byte of the character at the current position). If the value is 0, the engine knows the current character cannot start a match and skips it.

## Analysis of @@#### Markers

### 1. Monotonicity Assumption (Line 4497)
In the `charset_mule` case (handling ranges of characters), the code assumes that lead bytes are monotonically non-decreasing as character values increase:
```c
/* Ranges can span charsets. We depend on the fact that
   lead bytes are monotonically non-decreasing as
   character values increase. @@#### ... */
```
**Verdict: Correct.**
In UTF-8, as the Unicode codepoint increases, the leading byte is non-decreasing:
- ASCII: `0x00` to `0x7F`
- 2-byte: `0xC2` to `0xDF`
- 3-byte: `0xE0` to `0xEF`
- 4-byte: `0xF0` to `0xF4`
This property ensures that for any range of codepoints `[first, last]`, the set of possible lead bytes is exactly the range `[lead_byte(first), lead_byte(last)]` (after filtering out trailing bytes).

### 2. UTF-8 Range Calculation Warning (Line 4584)
In the `charset_mule_not` case (complement of ranges), the code determines if a range boundary aligns with a lead-byte boundary to decide if a lead byte should be added to the fastmap. It relies on `FIRST_TRAILING_BYTE` and `LAST_TRAILING_BYTE`.

**Verdict: Correct.**
The code uses `src/text.h` definitions:
- `FIRST_TRAILING_BYTE` = `0x80`
- `LAST_TRAILING_BYTE` = `0xBF`
In UTF-8, all trailing bytes are in the range `[0x80, 0xBF]`. A character is the first of its lead-byte group if its trailing bytes are the minimum possible (`0x80`), and the last if they are the maximum (`0xBF`). This logic correctly identifies whether a lead byte is "fully consumed" by the excluded range.

### 3. Syntax-spec Punts (Lines 4755, 4781)
For `syntaxspec` and `notsyntaxspec`, the code "punts" by marking all valid lead bytes in the fastmap:
```c
/* @@#### To be correct, we need to set the fastmap for any
   lead byte any of whose characters can have this syntax code.
   This is hard to calculate so we just punt for now. */
for (j = 0x80; j < 0x100; j++)
  if (ibyte_first_byte_p (j))
    fastmap[j] = 1;
```
**Verdict: Correct but Inefficient.**
Allowing all lead bytes is a conservative approximation. It increases false positives (the engine will try to match characters that cannot match), but it never causes false negatives (it won't skip a character that *could* match).

## Conclusion and Verdict

**Verdict: NOT A BLOCKER.**

The fastmap logic is correct under `UNICODE_INTERNAL`.
- The primary assumption (lead byte monotonicity) is a fundamental property of UTF-8.
- The range boundary logic correctly utilizes UTF-8 trailing byte properties.
- The "punts" for syntax specifications are safe.
- The trailing-byte clean-up loops (lines 4515-4518 and 4662-4665) correctly ensure that bytes in the range `[0x80, 0xBF]` are never treated as match-starters.

### Recommended Action
The `@@####` markers can be downgraded to notes or removed, as the logic is sound for the intended UTF-8 internal representation. No code changes are required for correctness.
