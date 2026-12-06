# Research: Error Handling under Dual Encodings

## Overview
As XEmacs transitions to `UNICODE_INTERNAL`, the system must handle conversion errors consistently when moving between external encodings and the internal representation. This research examines the current use of `CONVERR_SUCCEED`, `CONVERR_SUBSTITUTE`, and `CONVERR_USE_PRIVATE` to determine the target policy for a UTF-8 internal world.

## Current Implementation Analysis

### 1. `CONVERR_SUCCEED`
- **Behavior**: Currently functions as an alias for `CONVERR_SUBSTITUTE`.
- **Unicode Internal**: Returns `UNICODE_REPLACEMENT_CHAR` (0xFFFD) in `HANDLE_UNICODE_ERROR`.
- **Charset Fallback**: Returns `Vcharset_ascii` with `CANT_CONVERT_CHAR_WHEN_ENCODING` ('?') in `HANDLE_CHARSET_CODEPOINT_ERROR`.
- **Call Sites**: Primarily used in GUI event handling (`event-Xt.c`, `console-gtk.c`) where a fallback is required to prevent crashes during key-to-char mapping.

### 2. `CONVERR_SUBSTITUTE`
- **Behavior**: Explicitly uses substitution characters to indicate a conversion failure.
- **Unicode Internal**: Returns `UNICODE_REPLACEMENT_CHAR` (0xFFFD).
- **Call Sites**: Used in `redisplay-x.c` and other display-related paths where "best effort" visualization is preferred over data preservation.

### 3. `CONVERR_USE_PRIVATE`
- **Behavior**: Maps charset codepoints to the private Unicode plane (typically $> 0x800000$) to avoid data loss.
- **Unicode Internal**: In `UNICODE_INTERNAL` mode, it may act as a pass-through for codepoints that are not "official" Unicode but are valid internal characters.
- **Call Sites**: Used in `file-coding.c` for handling error octets and in `mule-wnnfns.c`. This is the primary mechanism for ensuring round-trip stability of non-Unicode data.

## Evaluation for UTF-8 Internal Representation

When the internal representation is UTF-8 (Unicode), "conversion to UTF-8" typically refers to **decoding** (External $\rightarrow$ Internal).

- **The Data Loss Problem**: Using `CONVERR_SUBSTITUTE` (0xFFFD) during decoding is destructive. Once a byte sequence is replaced by `U+FFFD`, the original bytes cannot be recovered.
- **The Private Plane Solution**: `CONVERR_USE_PRIVATE` allows the system to store invalid sequences in the private plane. This preserves the original information, allowing the same bytes to be written back to the file if the user saves it in the same encoding.

## Recommended Policy

To balance data integrity and standard compliance, the following policy is recommended:

### 1. Decoding (External $\rightarrow$ Internal)
- **Priority**: Data Preservation.
- **Policy**: Use `CONVERR_USE_PRIVATE` as the default for file loading and stream decoding.
- **Exception**: Use `CONVERR_SUBSTITUTE` for interactive input or when the conversion is explicitly marked as "lossy" (e.g., certain display-only transformations).

### 2. Encoding (Internal $\rightarrow$ External)
- **Priority**: Standard Compliance.
- **Policy**: Use `CANT_CONVERT_CHAR_WHEN_ENCODING` ('?' for ASCII-compatible, 0xFFFD for Unicode-compatible). Encoding is inherently lossy when the target charset cannot represent a Unicode codepoint.

### 3. API Cleanup
- **Unify**: `CONVERR_SUCCEED` should be formally deprecated or merged into `CONVERR_SUBSTITUTE` to eliminate the current ambiguity where they are identical in behavior but different in name.
- **Consistency**: Ensure `CANT_CONVERT_CHAR_WHEN_DECODING` is always `UNICODE_REPLACEMENT_CHAR` when `UNICODE_INTERNAL` is active.
