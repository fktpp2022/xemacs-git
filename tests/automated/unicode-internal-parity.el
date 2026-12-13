;;; unicode-internal-parity.el --- Gate: Lisp-facing parity for unicode-internal

;; Gate for #214: Lisp code must see modern Unicode semantics under the
;; UTF-8 internal representation.  Four promised behaviours:
;;
;;   1. `(featurep 'unicode-internal)' reports true: the internal
;;      representation is always unicode-internal.
;;   2. Character APIs return the actual Unicode codepoint for
;;      representative scripts (Latin, Greek, Cyrillic, Arabic, Hebrew,
;;      Devanagari, Thai, Kana, Hangul, Han, symbols, astral, PUA).
;;   3. Lisp byte-compiled under this configuration loads back into it.
;;   4. Bytecode written in an older format is refused, not misloaded
;;      (spec #208: stale files fail loudly).
;;
;; Prints PASS or FAIL per check plus a total.  Any failed check makes
;; the file signal, which the harness records as an aborted file and
;; ctest grades through FAIL_REGULAR_EXPRESSION "FAIL:|aborted".
;;
;; The harness evaluates this file twice (interpreted, then
;; byte-compiled in memory), so the gate itself is exercised under both
;; execution modes.

(require 'bytecomp)

;; The harness evaluates this file twice in one process; start each pass
;; from zero.
(defvar uip-passes 0)
(defvar uip-failures 0)
(setq uip-passes 0 uip-failures 0)

(defmacro uip-check (description form)
  "Grade FORM as one gate check and print PASS/FAIL for DESCRIPTION.
An error while evaluating FORM counts as a failure, not an abort."
  `(let ((desc ,description)
         (result (condition-case nil ,form (error nil))))
     (if result
	 (progn
	   (setq uip-passes (1+ uip-passes))
	   (princ (format "PASS: %s\n" desc)))
       (setq uip-failures (1+ uip-failures))
       (princ (format "FAIL: %s\n" desc)))))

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
 "featurep 'unicode-internal is provided for the single representation"
 (featurep 'unicode-internal))

(progn
  ;; ----------------------------------------------------------------
  ;; 2. Character APIs return Unicode codepoints.
  ;; ----------------------------------------------------------------
  (dolist (cp uip-representative-codepoints)
    (uip-check (format "char-to-unicode U+%04X returns the codepoint" cp)
	       (= (char-to-unicode (int-to-char cp)) cp))
    (uip-check (format "char-to-int U+%04X returns the codepoint" cp)
	       (= (char-to-int (int-to-char cp)) cp))
    (uip-check (format "string storage of U+%04X keeps the codepoint" cp)
	       (= (char-to-int (aref (string (int-to-char cp)) 0)) cp))
    (uip-check (format "unicode-to-char U+%04X round-trips" cp)
	       (= (char-to-int (unicode-to-char cp)) cp)))
  (uip-check "UTF-16 surrogate is not a character"
	     (null (int-to-char #xD800)))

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
	  (uip-check "fixture byte-compiles under this configuration"
		     (byte-compile-file el))
	  (uip-check "fixture .elc written" (file-exists-p elc))
	  (uip-check "fixture .elc loads without error"
		     (load elc nil t))
	  (uip-check "loaded code returns the multibyte constant intact"
		     (and (fboundp 'uip-parity-fixture)
			  (string= (car (uip-parity-fixture))
				   expected-string)))
	  (uip-check "loaded code computes codepoints correctly"
		     (and (fboundp 'uip-parity-fixture)
			  (= (cdr (uip-parity-fixture)) #x4E2D))))
      (when (file-exists-p el)
	(delete-file el))
      (when (file-exists-p elc)
	(delete-file elc))
      (when (file-exists-p (concat el "~"))
	(delete-file (concat el "~")))
      (when (file-exists-p (concat elc "~"))
	(delete-file (concat elc "~")))))

  ;; ----------------------------------------------------------------
  ;; 4. Bytecode written in an older format is refused, loudly.
  ;;    Spec #208 keeps no compatibility with 21.4-era bytecode: such a
  ;;    file's constants were produced for the retired internal
  ;;    representation, so loading it would misrender them.  The reader
  ;;    must refuse it and say which version it refused.
  ;; ----------------------------------------------------------------
  (defconst uip-bytecode-format-version 22
    "The `;ELC' format version this build writes and accepts.
Any other version is refused at load time; see spec #208.")

  (defun uip-elc-bytes (file)
    "Return FILE's bytes verbatim, as a unibyte string."
    (with-temp-buffer
      (set-buffer-file-coding-system 'no-conversion)
      (insert-file-contents file)
      (buffer-string)))

  (defun uip-write-elc-bytes (file bytes)
    "Write BYTES to FILE verbatim."
    (with-temp-file file
      (set-buffer-file-coding-system 'no-conversion)
      (insert bytes)))

  (let* ((base (make-temp-name "/tmp/unicode-internal-parity-elc-"))
	 (el (concat base ".el"))
	 (elc (concat base ".elc")))
    (unwind-protect
	(progn
	  (with-temp-file el
	    (insert "(defconst uip-stale-fixture \"stale\")\n"))
	  (uip-check "the stale-format fixture byte-compiles"
		     (and (byte-compile-file el) (file-exists-p elc)))
	  (uip-check (format "the .elc carries format version %d"
			     uip-bytecode-format-version)
		     (= (aref (uip-elc-bytes elc) 4)
			uip-bytecode-format-version))
	  ;; Version 20 is 21.4's; version 21 is this fork's own
	  ;; pre-unicode-internal format.  Neither can be represented
	  ;; correctly under the UTF-8 internals.
	  (dolist (stale '(20 21))
	    (let ((old (format "%s-v%d.elc" base stale)))
	      (uip-write-elc-bytes
	       old
	       (let ((bytes (uip-elc-bytes elc)))
		 (aset bytes 4 stale)
		 bytes))
	      (uip-check (format "a version-%d .elc is refused, not loaded"
				 stale)
			 (let ((err (condition-case e
				      (progn (load old nil t) nil)
				    (error e))))
			   (and (eq (car err) 'invalid-byte-code)
				(memq stale (cdr err))))))))
      (dolist (file (list el elc
			  (format "%s-v20.elc" base)
			  (format "%s-v21.elc" base)))
	(when (file-exists-p file)
	  (delete-file file))))))

(princ (format "unicode-internal-parity: %d checks, %d failures\n"
	       (+ uip-passes uip-failures) uip-failures))
(when (> uip-failures 0)
  (error "FAIL: unicode-internal parity: %d of %d checks failed"
	 uip-failures (+ uip-passes uip-failures)))

;;; end of unicode-internal-parity.el
