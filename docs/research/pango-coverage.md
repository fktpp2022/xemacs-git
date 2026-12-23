# Research: PangoCoverage for Charset Selection in GTK Backend

## Goal
Determine if `PangoCoverage` is a viable and correct replacement for the `FcCharSetIsSubset` logic used in the Xft/Fontconfig-based X backend for per-charset font selection.

## Verdict: Viable and Correct

`PangoCoverage` is the correct mechanism in the Pango API to determine if a specific font can render a given set of Unicode characters. It provides the necessary granularity to match the requirements of XEmacs's charset selection.

## Proposed Implementation

To implement `gtk_find_charset_font` (currently a no-op in `src/fontcolor-gtk.c`), the following Pango API sequence should be used:

1. **Obtain a `PangoFont`**:
   Use `pango_font_map_load_font()` or similar to get a concrete `PangoFont` matching the font description.

2. **Get the Coverage Object**:
   ```c
   PangoCoverage *coverage = pango_font_get_coverage(pf);
   ```

3. **Iterate and Check**:
   Iterate over the MULE charset's Unicode codepoints (similar to the logic in `mule_to_fc_charset` in `src/fontcolor-xlike-inc.c`). For each codepoint:
   ```c
   PangoCoverageLevel level = pango_coverage_get(coverage, unicode);
   if (level == PANGO_COVERAGE_NONE) {
       return Qnil; // Font does not cover the charset
   }
   ```

4. **Completion**:
   If all required codepoints return `PANGO_COVERAGE_APPROXIMATE` or `PANGO_COVERAGE_EXACT`, the font is considered a match for the charset.

## Comparison with Xft/Fontconfig Logic

| Feature | Fontconfig (`FcCharSetIsSubset`) | Pango (`PangoCoverage`) |
| :--- | :--- | :--- |
| **Mechanism** | Set algebra on `FcCharSet` (bit-trees). | Per-character query via `pango_coverage_get`. |
| **Performance** | Extremely fast for bulk subset checks. | Linear in the number of characters in the charset. |
| **Granularity** | Exact codepoint membership. | Distinguishes between exact and approximate coverage. |
| **API Level** | Low-level font configuration. | High-level layout engine API. |

### Performance Considerations
While `FcCharSetIsSubset` is more efficient for bulk checks, the performance impact of iterating over a charset during font selection is negligible, as this happens during the font-matching phase and not during the hot path of character rendering.

## Conclusion
The transition from `FcCharSetIsSubset` to `PangoCoverage` is conceptually sound and aligns with Pango's architectural design. The implementation will allow the GTK backend to properly respect per-charset font specifications, matching the behavior of the X backend.
