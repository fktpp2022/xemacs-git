;;; unicode-internal-parity.el --- Gate: Lisp-facing parity for unicode-internal

;; Gate for #214: Lisp code must see modern Unicode semantics under the
;; UTF-8 internal representation.  Three promised behaviours:
;;
;;   1. `(featurep 'unicode-internal)' reports true when, and only when,
;;      the build was configured with UNICODE_INTERNAL.
;;   2. Character APIs return the actual Unicode codepoint for
;;      representative scripts (Latin, Greek, Cyrillic, Arabic, Hebrew,
;;      Devanagari, Thai, Kana, Hangul, Han, symbols, astral, PUA).
;;   3. Lisp byte-compiled under this configuration loads back into it.
;;
;; Prints PASS or FAIL per check plus a total.  Any failed check makes
;; the file signal, which the harness records as an aborted file and
;; ctest grades through FAIL_REGULAR_EXPRESSION "FAIL:|aborted".
;;
;; The harness evaluates this file twice (interpreted, then
;; byte-compiled in memory), so the gate itself is exercised under both
;; execution modes; checks 2 and 3 are unicode-internal-only promises
;; and are skipped, not failed, under old-Mule.

(require 'bytecomp)

;; The harness evaluates the file twice in one process; start each pass
;; from zero.
(defvar uip-passes 0)
(defvar uip-failures 0)
(setq uip-passes 0 uip-failures 0)

(defmacro uip-check (form description)
  "Grade FORM as one gate check and print PASS/FAIL per check.
An error while evaluating FORM counts as a failure, not an abort."
  `(let ((result (condition-case nil ,form (error nil))))
     (if result
	 (progn
	   (setq uip-passes (1+ uip-passes))
	   (princ (format "PASS: %s\n" ,description)))
       (setq uip-failures (1+ uip-failures))
       (princ (format "FAIL: %s\n" ,description)))))

(defconst uip-representative-codepoints
  (list #x0000E9		; Latin-1   e with acute
	#x0003B1		; Greek     alpha
	#x000434		; Cyrillic  de
	#x000627		; Arabic    alef
	#x0005D0		; Hebrew    alef
	#x000915		; Devanagari ka
	#x000E01		; Thai      ko kai
	#x003042		; Hiragana  a
	#x00D55C		; Hangul    han
	#x004E2D		; Han       zhong
	#x002603		; snowman
	#x01D54F		; astral    double-struck X
	#x00F8FF)		; private use
  "Codepoints across representative scripts, asserted as public API.")

;; ------------------------------------------------------------------
;; 1. The feature query reports the configured representation.
;; ------------------------------------------------------------------
(uip-check
 (eq (not (null (featurep 'unicode-internal)))
     (not (null (string-match-p "--with-unicode-internal"
				system-configuration-options))))
 "featurep 'unicode-internal matches the configured representation")

(when (featurep 'unicode-internal)
  ;; ----------------------------------------------------------------
  ;; 2. Character APIs return Unicode codepoints (new configuration).
  ;; ----------------------------------------------------------------
  (dolist (cp uip-representative-codepoints)
    (uip-check (= (char-to-unicode (int-to-char cp)) cp)
	       (format "char-to-unicode U+%04X returns the codepoint" cp))
    (uip-check (= (char-to-int (int-to-char cp)) cp)
	       (format "char-to-int U+%04X returns the codepoint" cp))
    (uip-check (= (char-to-int (aref (string (int-to-char cp)) 0)) cp)
	       (format "string storage of U+%04X keeps the codepoint" cp))
    (uip-check (= (char-to-int (unicode-to-char cp)) cp)
	       (format "unicode-to-char U+%04X round-trips" cp)))
  (uip-check (null (int-to-char #xD800))
	     "UTF-16 surrogate is not a character")

  ;; ----------------------------------------------------------------
  ;; 3. Lisp byte-compiled here loads back here.
  ;; ----------------------------------------------------------------
  ;; The fixture source is assembled from the codepoints above so the
  ;; compiled constants are real multibyte characters, then written out,
  ;; byte-compiled, and loaded back in the same build.
  (let* ((base (make-temp-name "/tmp/unicode-internal-parity-"))
	 (el (concat base ".el"))
	 (elc (concat base ".elc"))
	 (expected-string
	  (apply #'string
		 (mapcar #'int-to-char (list #x4E2D #x627 #x1D54F))))
	 (fixture-source
	  (format "(defconst uip-parity-fixture-text \"%s\")\n\
(defun uip-parity-fixture ()\n\
  \"Return multibyte text and the codepoint of its first char.\"\n\
  (cons uip-parity-fixture-text\n\
	(char-to-unicode (aref uip-parity-fixture-text 0))))\n"
		  expected-string)))
    (unwind-protect
	(progn
	  (with-temp-file el
	    (insert fixture-source))
	  (uip-check (byte-compile-file el)
		     "fixture byte-compiles under this configuration")
	  (uip-check (file-exists-p elc) "fixture .elc written")
	  (uip-check (load elc nil t)
		     "fixture .elc loads without error")
	  (uip-check (and (fboundp 'uip-parity-fixture)
			  (string= (car (uip-parity-fixture))
				   expected-string))
		     "loaded code returns the multibyte constant intact")
	  (uip-check (and (fboundp 'uip-parity-fixture)
			  (= (cdr (uip-parity-fixture)) #x4E2D))
		     "loaded code computes codepoints correctly"))
      (when (file-exists-p el)
	(delete-file el))
      (when (file-exists-p elc)
	(delete-file elc))
      (when (file-exists-p (concat el "~"))
	(delete-file (concat el "~")))
      (when (file-exists-p (concat elc "~"))
	(delete-file (concat elc "~"))))))

(princ (format "unicode-internal-parity: %d checks, %d failures\n"
	       (+ uip-passes uip-failures) uip-failures))
(when (> uip-failures 0)
  (error "FAIL: unicode-internal parity: %d of %d checks failed"
	 uip-failures (+ uip-passes uip-failures)))

;;; end of unicode-internal-parity.el
