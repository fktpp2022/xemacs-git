# Research: Replacing Mule Charset Machinery with a 3rd-Party Encoding Library

## Question

Can XEmacs drop its Mule charset machinery for the multibyte coding system in favor of a mature 3rd-party industry library (iconv, ICU, etc.), and how does GNU Emacs handle encoding conversion and internal multibyte representation internally?

## 1. GNU Emacs Internal Representation

GNU Emacs stores internal text in a UTF-8-based multibyte format (called "emacs-utf-8"). The format is defined in `src/character.h`:

- **Character range:** Emacs supports character codes up to `MAX_CHAR` (0x3FFFFF). This includes:
  - 1-byte characters: 0–0x7F (ASCII)
  - 2-byte characters: 0x80–0x7FF (matches UTF-8)
  - 3-byte characters: 0x800–0xFFFF (matches UTF-8)
  - 4-byte characters: 0x10000–0x1FFFFF (matches UTF-8)
  - 5-byte characters: 0x200000–0x3FFF7F (exceeds standard UTF-8 range)
  - 8-bit raw characters: 0x3FFF80–0x3FFFFF (encoded as 2-byte sequences using the leading code 0xC0 or 0xC1)

- **String storage:** Multibyte characters are stored in string cons cells using the "multibyte" format. Unibyte strings store raw 8-bit bytes directly. The `STRING_MULTIBYTE()` macro distinguishes between the two.

GNU Emacs does **NOT** use `iconv` for its internal multibyte representation or for its coding system conversions. The core conversion logic lives in `src/coding.c` and is self-contained, relying on its own C tables for charset conversions (e.g., ISO-2022, Shift-JIS, Big5, UTF-8, UTF-16, and CCL). It uses standard C library functions like `wcslen` from `<wchar.h>` for UTF-16 handling on Windows, but the bulk of the conversion work is done by Emacs-specific code.

## 2. GNU Emacs Coding Systems

`src/coding.c` implements the coding system framework for GNU Emacs. Key points:

- **No `iconv` dependency:** The file does not call `iconv()`. It implements decoders and encoders directly in C for each supported coding system.
- **Built-in conversions:** The coding system supports UTF-8, UTF-16, ISO-2022, Shift-JIS, Big5, CCL, and raw 8-bit conversions without external libraries.
- **Charset-base systems:** For charset-based coding systems, it relies on `DECODE_CHAR()` and `ENCODE_CHAR()` macros that operate on Emacs' own charset maps.
- **Licensing:** GNU Emacs is GPL v3, and its source is self-contained with respect to encoding conversion, which avoids licensing complications with external C libraries.

This is a critical difference from XEmacs: GNU Emacs has chosen to keep encoding conversion entirely in-tree, avoiding the dependency on `iconv` or `ICU`.

## 3. Industry Encoding Libraries

### ICU (International Components for Unicode)

- **Maturity:** Widely used in major projects (Mozilla Firefox, Node.js, Apache Hadoop, LibreOffice, Android, etc.). The current release is ICU 79.
- **Cross-platform support:** ICU provides full support for Windows, macOS, and all major Linux distributions. It is actively maintained and well-documented.
- **Features:** Beyond just conversion, ICU provides collation, date/time formatting, text segmentation, bidirectional text handling, and normalization.
- **License:** ICU is released under a **nonrestrictive open source license** (Unicode license, similar to MIT), which is fully compatible with GPL.
- **Windows:** ICU builds natively on Windows and supports all major character sets, including legacy codepages like Big5 (CP950), Shift-JIS (CP932), and EUC-KR (CP949).

### iconv

- **Maturity:** The standard Unix `iconv` API has been around since the early 1990s and is POSIX.1-2001.
- **Windows:** The `iconv` functions are **NOT** part of the MSVC runtime. You must link against `libiconv` or use `MultiByteToWideChar` instead. On Windows, `libiconv` is an external dependency that can complicate packaging and builds.
- **License:** `libiconv` is released under the GNU LGPL (or a dual GPL/LGPL license). This is compatible with GPL, but it introduces an additional licensing layer.
- **Limitations:** `iconv` is primarily a charset conversion tool; it does not provide text segmentation, collation, or other Unicode-aware services that ICU offers.

### Windows Native API (`MultiByteToWideChar`)

- **Windows-specific:** `MultiByteToWideChar` and `WideCharToMultiByte` are part of the Windows API (kernel32.dll). They support many legacy codepages, including Big5, Shift-JIS, GBK, and EUC-KR.
- **Portability:** Not available on non-Windows platforms without an abstraction layer.
- **Limitations:** The Windows API does not cover all character sets that ICU or `iconv` support. For example, it has limited support for ISO-2022 encodings, and some less common locales may not be present.

## 4. License Compatibility with XEmacs (GPL)

- **ICU (Unicode license):** Fully compatible with GPL.
- **libiconv (LGPL):** Compatible with GPL (dynamic linking is generally acceptable).
- **Windows API:** No license issue for commercial use, but it is proprietary and not open source.

All three options are safe for a GPL-licensed project.

## 5. What Can Be Replaced in XEmacs?

The current `src/mule-coding.c` implements a multibyte coding system that uses a **precedence list** of charsets to convert between bytes and XEmacs' internal `Ichar` representation. The key functions are:

- `multibyte_decode()`: Converts a byte stream into `Ichar` values by checking the charset precedence list and calling `charset_codepoint_to_ichar()`.
- `multibyte_encode()`: Converts `Ichar` values back to bytes by calling `ichar_to_charset_codepoint()`.

If XEmacs moves to `ICU` or `iconv`, these functions can be replaced by calls to the library's conversion functions. The complexity of the precedence list and the interaction with `charset_codepoint_to_ichar()` can be eliminated.

However, some parts **cannot** be replaced:

- The `coding_stream` abstraction and its interaction with Lisp objects.
- The detection heuristics (which are currently embedded in `mule-coding.c` and might be better served by `ICU`'s `CharsetDetector`).
- The `CONVERR_FAIL` error-handling logic, which is XEmacs-specific.

## 6. Recommendation

For a modern, cross-platform XEmacs build:

1. **ICU** is the strongest candidate. It is mature, cross-platform, and GPL-compatible. It would replace the need for both `iconv` and custom charset logic.
2. **Windows support:** ICU builds cleanly on Windows and provides the same feature set as on Unix, which is a significant advantage over `iconv` (which requires an external `libiconv` on Windows).
3. **Internal format:** XEmacs should move to a UTF-8-based internal representation (as it already does with `UNICODE_INTERNAL`), matching GNU Emacs. The internal format should be a standard UTF-8-like encoding that can represent all Unicode codepoints.
4. **Coding systems:** The `multibyte` coding system in `mule-coding.c` should be replaced by a coding system that uses `ICU` for byte-to-character conversion. This would simplify the code and make it more maintainable.

## 7. Conclusion

GNU Emacs chose to keep encoding conversion entirely in-tree to avoid external dependencies. For XEmacs, using a 3rd-party library like **ICU** is a reasonable and modern choice that will simplify the `mule-coding.c` code and provide robust, cross-platform encoding support.

## Sources

- **GNU Emacs Source Code:**
  - `src/coding.c`: Implementation of coding systems.
  - `src/coding.h`: Definitions of coding system structures.
  - `src/character.h`: Definitions of internal multibyte representation.
- **ICU (International Components for Unicode):**
  - [ICU Home Page](https://icu.unicode.org/)
  - [Unicode License](https://unicode.org/license.html)
- **libiconv:**
  - [GNU libiconv Home Page](https://www.gnu.org/software/libiconv/)
- **Windows API:**
  - [MultiByteToWideChar Documentation](https://learn.microsoft.com/en-us/windows/win32/api/stringapiset/nf-stringapiset-multibytetowidechar)
- **XEmacs Source Code:**
  - `src/mule-coding.c`: Legacy multibyte coding system implementation.
  - `README.unicode-internal` & `docs/research/unicode-internal.md`: Design records for `UNICODE_INTERNAL`.
