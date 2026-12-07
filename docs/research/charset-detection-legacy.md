# Research: Character-Encoding Detection and Legacy Charset Preservation

This document investigates industry best practices for character-encoding detection of byte streams and the representation of legacy/non-Unicode characters within a Unicode-internal text representation, specifically to inform the implementation of `UNICODE_INTERNAL` in XEmacs.

## 1. Character-Encoding Detection

### 1.1 How Detection Works in Practice

Character encoding detection is fundamentally a heuristic process. Because a byte stream lacks intrinsic metadata, libraries must rely on statistical analysis and structural validation.

#### ICU CharsetDetector
ICU (International Components for Unicode) uses a **statistical and probabilistic approach**. It analyzes:
- **Byte Order Marks (BOM):** Immediate identification of UTF-8, UTF-16, or UTF-32.
- **Byte Patterns:** Analysis of common byte sequences.
- **Language-specific n-grams:** Using statistical models of languages to assign a "confidence" score to various possible encodings.
- **Reference:** [ICU Charset Detection Documentation](https://unicode-org.github.io/icu/userguide/conversion/detection.html)

#### uchardet / chardet (Mozilla/Python)
These libraries utilize **Coding State Machines (CSM)**. For each supported encoding (e.g., Big5, EUC-JP, Shift-JIS), a state machine verifies if the byte sequence is "legal" according to that encoding's specification.
- If a state machine reaches an "ERROR" state (illegal byte sequence), that encoding is immediately disqualified.
- Among the remaining "legal" candidates, statistical scoring (e.g., character frequency) is used to determine the most likely encoding.
- **Reference:** [Mozilla Universal Charset Detection](https://www-archive.mozilla.org/projects/intl/universalcharsetdetection), [chardet Documentation](https://chardet.readthedocs.io/en/latest/how-it-works.html)

#### WHATWG Encoding Standard
The WHATWG standard defines a deterministic algorithm for web browsers:
1. **BOM Detection:** High priority.
2. **Labels/Overrides:** If the HTTP header or `<meta>` tag specifies an encoding, it is used.
3. **Prescan:** A "sniffing" phase examines the first 1024 bytes of the stream.
4. **UTF-8 Preference:** The algorithm is heavily biased toward UTF-8. If the stream is valid UTF-8, it is generally assumed to be such.
- **Reference:** [WHATWG Encoding Standard](https://encoding.spec.whatwg.org/)

### 1.2 Best Practices for Text Editors

For a professional text editor, the following hierarchy is recommended:
1. **Explicit Hint $\rightarrow$ BOM $\rightarrow$ Auto-detection $\rightarrow$ Default.**
2. **Confidence Thresholds:** Only apply auto-detection if the confidence score is high. Otherwise, prompt the user or use a safe default.
3. **Lossless Guardrails:** Some editors only apply a detected encoding if the file can be round-tripped (decoded and then re-encoded) to the exact same byte sequence. If not, the file is opened in a "safe" mode (e.g., read-only or with visible hex markers for illegal bytes) to prevent silent corruption.

---

## 2. Legacy Charset Preservation (Round-Tripping)

When a text editor uses a Unicode-internal representation (where every character is a Unicode codepoint), it must handle bytes from legacy charsets (like Mule's Big5 or GB) that do not have a mapping in the Unicode Standard.

### 2.1 The Role of the Private Use Area (PUA)

The **Unicode Private Use Area (PUA)** is explicitly designed for this purpose. According to the Unicode Standard, PUA characters have no assigned meaning, allowing "private agreement" between cooperating users or internal use by a single application.

- **Industry Standard:** Mapping non-Unicode bytes to PUA codepoints is a recognized "transfer-encoding-syntax." It allows a system to move data from a legacy encoding $\rightarrow$ Unicode $\rightarrow$ legacy encoding without losing a single bit of information.
- **Reference:** [Unicode FAQ - Private-Use Characters](https://unicode.org/faq/private_use.html), [Unicode Mailing List Archive (Roundtripping)](https://unicode.org/mail-arch/unicode-ml/y2004-m12/0404.html)

### 2.2 Fallback Strategies in Mature Systems

#### ICU (International Components for Unicode)
ICU uses `.ucm` mapping files with **precision indicators**. A mapping marked with `|0` is a full roundtrip. When a character is unmappable, ICU can be configured to use a "fallback" mapping to a PUA codepoint, which can then be converted back to the original legacy byte sequence.
- **Reference:** [ICU Conversion Data](https://unicode-org.github.io/icu/userguide/conversion/data.html)

#### GNU Emacs
Emacs employs a more aggressive strategy. Instead of limiting itself to the official Unicode range (`U+0000` to `U+10FFFF`), Emacs extends its internal codespace (up to `U+3FFFFF`).
- **Raw Byte Preservation:** Emacs maps invalid UTF-8 bytes or unmappable legacy bytes to a dedicated internal range that is a superset of Unicode. This ensures that any arbitrary byte stream can be represented and saved back identically.
- **Reference:** [Emacs Lisp Reference - Non-ASCII Characters](https://github.com/emacs-mirror/emacs/blob/541f693c/doc/lispref/nonascii.texi)

---

## 3. Recommendations for XEmacs

To integrate legacy Mule charsets (Big5, GB, CP932, CP936, CP949, CP950, ISO-2022-JP) into a `UNICODE_INTERNAL` build while maintaining round-trip safety, XEmacs should:

1. **Implement a Dedicated PUA Mapping:** 
   Assign specific sub-ranges of the Unicode PUA (e.g., `U+E000..U+F8FF` or Planes 15/16) to the "legacy overflow" of each Mule charset. 
   - *Example:* If a byte sequence in `chinese-big5` is invalid in Unicode, map it to `PUA_BASE_BIG5 + offset`.

2. **Adopt a Two-Tiered Detection Pipeline:**
   - Use a **structural prober** (similar to `uchardet`) to disqualify impossible encodings.
   - Use a **statistical scorer** (similar to ICU) to choose between the remaining legal candidates.
   - Prioritize UTF-8 $\rightarrow$ BOM $\rightarrow$ detected $\rightarrow$ user-default.

3. **Ensure "Round-Trip" Validation:**
   During the "Open File" phase, if an encoding is guessed, XEmacs should ideally verify that the first $N$ bytes can be converted back to the original bytes. If they cannot, the detection should be flagged as "low confidence."

4. **Consider Internal Codespace Extension:**
   If the PUA ranges are insufficient or clash with other extensions, XEmacs can follow the GNU Emacs model of extending the `Ichar` range beyond `U+10FFFF`. This provides a clean, non-clashing space for "raw bytes" while keeping the internal representation conceptually Unicode-like.
