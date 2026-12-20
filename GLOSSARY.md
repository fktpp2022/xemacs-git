# XEmacs Fork Vocabulary

Vocabulary for this fork: running GNU-oriented Emacs Lisp packages on XEmacs (the ELPA client that installs them), the font configuration they ask for, the checks that prove either still holds, and the tree's multilingual, build, and document classes.

## Language

**The arc**:
The discovery path through the manuals an experienced GNU Emacs user walks to reach this fork's modern-feature functionality: the user manual's Packages chapter sections (ELPA client → `use-package` declaration → the cnfonts worked example), reaching `@node Per-script fonts with cnfonts`, with reference depth delegated to the `(elpa)` manual. A doc-graph path, not a code concept.
_Avoid_: feature tour, user journey

**Allowlist**:
The explicit list of packages the client may install; together with HTTPS transport, it is the entire trust boundary. Trust by name, spanning all configured archives.
_Avoid_: whitelist, trusted packages, package pinning

**Unsigned-by-design archive**:
An archive that publishes no signatures at all, as a property of the archive (MELPA). Allowing it is a posture, not a deferred feature.
_Avoid_: temporarily unsigned, insecure archive

**Verification-deferred archive**:
An archive that does sign its index and packages (GNU ELPA), whose checks this client does not perform yet.
_Avoid_: unsupported archive

**Target set**:
The packages a milestone promises to install-and-run out of the box; what the success test enforces. A support contract, not a user-facing restriction — users may extend the allowlist beyond it.
_Avoid_: supported packages, package list

**Success test**:
A milestone gate of two halves: a deterministic offline fixture that pins exact versions, plus a live HTTPS smoke test that pins nothing.
_Avoid_: acceptance test, integration test

**Shim**:
New compatibility code written by this effort to satisfy a package's GNU-only require on XEmacs. Distinct from consuming a prebuilt compat package. Milestone 1's target set is zero-shim; the milestone-2 compatibility layer is core provision, not a shim (see **Compatibility layer**).
_Avoid_: alias file, polyfill

**Compatibility layer**:
The milestone-2 core provision that lets unmodified GNU-oriented packages run on XEmacs. Core, not a package, and governed by the support contract.
_Avoid_: compat package, shim

**Support contract**:
The exact set of APIs a milestone guarantees for its targets, established by compiling, loading, and exercising them. Anything outside the contract is unsupported even if it happens to work.
_Avoid_: supported API, best effort

**Cross-archive dependency resolution**:
Resolving each dependency requirement against all configured archives in `elpa-archives` order and taking the first entry that satisfies the version floor; the dependent's own archive does not limit the search. Every dependency name that is not core-provided (and is not the `emacs` pseudo-dependency) is allowlisted at every depth.
_Avoid_: multi-archive install, cross-repo dependency

**Core-provided package**:
A requirement name that the XEmacs core satisfies without a download, from a private list that is not a Customize option.
_Avoid_: builtin package, ignored dependency

## Font configuration

Vocabulary for selecting fonts on XEmacs, where there is no fontset API and a font is chosen **per charset**.

**Per-charset selection**:
How XEmacs decides which font renders a character: the face's font specifier is resolved by the character's charset, not by a fontset entry or a codepoint range. The charset is the only key.
_Avoid_: fontset, font fallback chain

**Font descriptor**:
The device-independent description of a font — family, weight, style, size, registry, encoding. What a user means by "this family at this size, bold"; each backend turns it into its own name format.
_Avoid_: font spec, font name

**XLFD**:
The legacy X font name format — fourteen dash-separated fields naming a core X server font. Modern XEmacs builds speak fontconfig instead, but the format still appears wherever a name is parsed as fields rather than read as a whole.
_Avoid_: font name, font descriptor

**Font backend**:
The per-device machinery that turns a font descriptor into a name and lists the fonts a device has. XEmacs has four: X11 (whose modern Xft mode speaks fontconfig), GTK (Pango), MS Windows, and the terminal.
_Avoid_: window system, display

**Tag-set**:
The tag list attached to a font instantiator inside a font specifier, selecting which charsets that font applies to. Matched in redisplay; the charset is the only key it can select by.
_Avoid_: fontset charset list, range table

**Specifier tag**:
A named tag usable in a tag-set. It may carry a charset predicate, deciding which charsets it matches, and a device predicate. XEmacs's built-in charset-class specifier tags — `one-dimensional`, `two-dimensional`, `initial`, `final` — are registered in every build. A compatibility layer still registers its own names, so its tag-sets do not entangle another package's.
_Avoid_: charset tag, fontset charset list

**Charset tag**:
A name for a group of charsets, expandable to its members. Used in charset precedence lists. Distinct from a specifier tag, which attaches a charset predicate to a font instantiator.
_Avoid_: specifier tag, tag-set

**Stage**:
The two-pass ordering of font matching, expressed as the `initial` and `final` specifier tags. `initial` means the font matches the charset's own registries; `final` means a general fallback — any font whose repertoire covers the character, rendered through `iso10646-1`. A specifier tag whose charset predicate takes only a charset matches at both stages.
_Avoid_: priority, rank

**Final-stage fallback**:
A font attached under the `final` stage: it renders only characters that no `initial`-stage font covered. The XEmacs shape of a last-resort CJK font.
_Avoid_: default font, fallback chain

**Per-character fallback**:
Xft's last resort within a run: when the run's font has no glyph for a codepoint, an installed font that covers that codepoint is found for it alone. It changes the font, not the size — the fallback is opened at the run font's size unless a codepoint override says otherwise.
_Avoid_: fontset fallback, charset fallback

**Codepoint override**:
A configured family and size for a range of Unicode codepoints, consulted before the charset's font, so the range uses the override even where the charset's font has glyphs. It carries requests a charset cannot select — the symbol and phonetic scripts and the decorative ornament ranges.
_Avoid_: unicode-range rule, fontset entry

## Verification

Vocabulary for how this fork proves a package works, where the thing being proved often needs a live display and so cannot be proved in a batch run.

**Gate**:
A runnable check that grades one promised behaviour and reports PASS or FAIL per check plus a total, exiting nonzero on any failure. A gate asserts configuration and state, never appearance.
_Avoid_: test, assertion, check

**GUI gate**:
A gate that drives a live frame rather than a batch process, and prints SKIP and exits zero when no display is reachable, so a headless host skips instead of failing.
_Avoid_: display test, interactive test

**Probe**:
A script run against a live GUI build to answer one question — what this API does, where the pointer lands — whose answer goes into a decision, not into the tree. Probes are disposable; gates are kept.
_Avoid_: test, experiment

**Fixture**:
Pinned input a gate reads instead of the live thing: a vendored package archive, stand-in font family names, a seeded profile in a temporary directory. A fixture is data, chosen so the gate needs nothing installed.
_Avoid_: mock, stub, sample

**Harness**:
The code the gates share — counting and reporting, the fixtures, and the fakes that answer the platform for them. It holds no promises of its own; the gates do.
_Avoid_: framework, library, helper

**Command matrix**:
The table pairing each interactive command a package defines with the observable state that proves it ran. A command that arrives without a row of its own is a failure, not a gap.
_Avoid_: coverage list, command inventory

**Sweep**:
One pass over the **command matrix** in a fixed order, chosen so the side effects commands have on each other settle rather than compound.
_Avoid_: smoke test, run-through

**Editor session**:
The gate section that works an interactive UI as a user does, pressing what a user presses, so at least one action travels the widget code rather than the command beside it. The machine-checkable half of a **walkthrough**.
_Avoid_: integration test, e2e

**Walkthrough**:
A human running a fixed checklist by eye on a real frame, and the only judge of appearance — glyph shapes, alignment, empty boxes.
_Avoid_: manual test, visual check, QA pass

**Console clean**:
A session that writes nothing to the terminal's standard error: no debug logs, no recurring diagnostics, no startup warnings. A normal startup of a working install is console clean — the only stderr a default build produces today is the debug-log spam this effort removes.
_Avoid_: quiet console, silent startup, clean output

## Tree and documents

## Tree and documents

Vocabulary for the tree's multilingual feature, its build path, and its document classes.

**Mule**:
The always-on multilingual feature of XEmacs: charset registry, coding systems, input methods, and I18N. In this fork it names the feature, never an internal representation.
_Avoid_: old-Mule, non-Mule build, Mule support mode

**Old-Mule representation**:
The retired ISO-2022-based internal text encoding that preceded UTF-8-internal. Historical usage only; the feature it supported lives on as **Mule**.
_Avoid_: legacy Mule, old Mule

**Supported build path**:
The single way the fork builds XEmacs: the CMake build. The retired autotools path and the unmaintained `nt/` files are not supported paths.
_Avoid_: build system, autotools build, nmake build

**Normative documentation**:
A document a reader acts on — a manual, `INSTALL`, `CLAUDE.md`, a user-configuration example — kept true to the current tree. Wrong claims are rewritten, not preserved.
_Avoid_: active docs, current docs, live documentation

**Historical record**:
A document whose value is what was decided or believed at the time — an ADR, a ChangeLog, a research note — left intact as history. Amendments or status headers record what changed.
_Avoid_: stale docs, obsolete docs, legacy documentation
