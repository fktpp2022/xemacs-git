;;; unicode-precedence-tests.el --- Unicode precedence ASCII override tests
;; Copyright (C) 2026 XEmacs contributors.

;; The ASCII short-circuit in `unicode-to-charset-codepoint' may only hand a
;; codepoint to `ascii' when no higher-precedence charset maps it.  The
;; precedence array records the exact ASCII-range codepoints each such
;; charset overrides, so a charset whose Unicode table is still waiting to
;; be autoloaded counts too.

(defconst unicode-precedence-tests-charset 'unicode-precedence-test-cs
  "Charset mapping JIS X 0201's ASCII-range codepoints.

Its Unicode table lives in a file and is loaded lazily, so the precedence
array is built while the table is still pending." )

;; Define the charset with a file-backed Unicode map; nothing reads its
;; table yet, so it is in the autoload-pending state when the precedence
;; array below is first built.
(unless (find-charset unicode-precedence-tests-charset)
  (make-charset
   unicode-precedence-tests-charset
   "Charset for Unicode precedence tests."
   '(dimension 1
     chars 94
     offset 33
     unicode-map ("unicode/unicode-consortium/EASTASIA/OBSOLETE/JIS0201.TXT"
		  #x21 #x7F))))

(defun unicode-precedence-tests ()
  "Check ASCII overrides against a lazily-loaded higher-precedence charset."
  ;; Build the precedence array before touching the charset's Unicode table.
  (let ((override-first (list unicode-precedence-tests-charset 'ascii))
	(ascii-first (list 'ascii unicode-precedence-tests-charset))
	(no-ascii (list unicode-precedence-tests-charset)))
    (Assert (equal (unicode-to-charset-codepoint 65 override-first)
		   (list unicode-precedence-tests-charset 65))
	    "higher-precedence charset overrides mapped ASCII codepoint")
    (Assert (equal (unicode-to-charset-codepoint 32 override-first)
		   '(ascii 32))
	    "unmapped ASCII codepoint falls through to ascii")
    (Assert (equal (unicode-to-charset-codepoint 65 ascii-first)
		   '(ascii 65))
	    "ascii higher in the list wins the ASCII codepoint")
    ;; The gate asks about the codepoint, not about the list: a codepoint
    ;; no listed charset claims still takes the ASCII fast path, whether
    ;; or not `ascii' itself is listed.
    (Assert (equal (unicode-to-charset-codepoint 65 no-ascii)
		   (list unicode-precedence-tests-charset 65))
	    "higher-precedence charset overrides mapped ASCII codepoint
without ascii in the list")
    (Assert (equal (unicode-to-charset-codepoint 32 no-ascii)
		   '(ascii 32))
	    "unclaimed ASCII codepoint falls back to ascii without ascii
in the list")))

(unicode-precedence-tests)
