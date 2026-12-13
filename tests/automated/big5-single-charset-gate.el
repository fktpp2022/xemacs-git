;;; big5-single-charset-gate.el --- Gate: Big5 as a single charset under unicode-internal

;; Gate for #212: Big5 handled as one charset under UTF-8 internals.
;; Acceptance criteria:
;;   1. Big5 text saved to a file and reopened is identical (ICU-backed
;;      file I/O round trip).
;;   2. The charset registry reports a single Big5 charset under the
;;      unicode-internal configuration.
;;   3. Logic gated on the historical split Big5 charsets is updated
;;      (checked here as: the registry no longer defines big5-1/big5-2,
;;      and the unified charset covers both Big5 levels).
;;   4. Legacy Big5 files keep converting through the ICU backend
;;      (both Big5 level-1 and level-2 bytes decode and re-encode).
;;
;; Prints PASS/FAIL per check plus a total.  Any failed check makes the
;; harness signal, which ctest grades through FAIL_REGULAR_EXPRESSION
;; "FAIL:|aborted".  unicode-internal-only checks SKIP (not FAIL) under
;; old-Mule, where the split charsets are still the supported shape.

(require 'bytecomp)

(defvar bsgc-checks 0)
(defvar bsgc-failures 0)
(setq bsgc-checks 0 bsgc-failures 0)

(defmacro bsgc-check (desc &rest body)
  "Grade BODY as one gate check; print PASS/FAIL per check.
An error inside BODY counts as a failure, not an abort."
  `(progn
     (incf bsgc-checks)
     (condition-case e
         (progn
           ,@body
           (princ (format "PASS: %s\n" ,desc)))
       (error
        (incf bsgc-failures)
        (princ (format "FAIL: %s -- %S\n" ,desc (car e)))))))

(defmacro bsgc-unicode-only (desc &rest body)
  "Run BODY only under unicode-internal; SKIP under old-Mule.
The split into chinese-big5-1/chinese-big5-2 is still the supported
representation under old-Mule, so these checks are skipped, not failed."
  `(if (featurep 'unicode-internal)
       (progn
         (incf bsgc-checks)
         (condition-case e
             (progn
               ,@body
               (princ (format "PASS: %s\n" ,desc)))
           (error
            (incf bsgc-failures)
            (princ (format "FAIL: %s -- %S\n" ,desc (car e))))))
     (princ (format "SKIP: %s (old-Mule)\n" ,desc))))

(defconst bsgc-level1-bytes "\xB1\x5C\xC1\x70\xA3\x40"
  "Big5 bytes from level 1 (first byte A1-C6: frequently-used range).
Every pair here is present in the unicode-consortium BIG5.TXT table, so
the same bytes map to a Unicode codepoint through both the charset
registry and the ICU converter.")

(defconst bsgc-level2-bytes "\xC9\x40\xF9\xD5"
  "Big5 bytes from level 2 (first byte C9-F9: less-used range).
Every pair here is present in the unicode-consortium BIG5.TXT table.")

(defconst bsgc-all-bytes
  (concat bsgc-level1-bytes bsgc-level2-bytes)
  "Mixed level-1 and level-2 Big5 bytes, exercised end to end.")

;; ------------------------------------------------------------------
;; 1 + 4. Legacy Big5 file round trip through the ICU backend.
;; ------------------------------------------------------------------

(defun bsgc-big5-string-round-trip (bytes label)
  "Decode and re-encode BYTES through the big5 coding system (ICU)."
  (bsgc-check (concat "big5 string round-trip: " label)
    (let* ((decoded (decode-coding-string bytes 'big5))
           (reencoded (encode-coding-string decoded 'big5)))
      (Assert (equal reencoded bytes)
              (format "re-encoded %s bytes differ" label)))))

(defun bsgc-big5-file-round-trip (bytes label)
  "Save BYTES (as big5 text) to a file and reopen it; contents must match."
  (bsgc-check (concat "big5 file I/O round-trip: " label)
    (let* ((file (make-temp-file "/tmp/big5-gate-" nil ".txt"))
           (text (decode-coding-string bytes 'big5)))
      (unwind-protect
          (progn
            (with-temp-file file
              (set-buffer-file-coding-system 'big5)
              (insert text))
            (with-temp-buffer
              (let ((coding-system-for-read 'big5))
                (insert-file-contents file))
              (Assert (equal (buffer-string) text)
                      (format "reopened %s file differs from the text saved" label))))
        (when (file-exists-p file)
          (delete-file file))
        (when (file-exists-p (concat file "~"))
          (delete-file (concat file "~")))))))

(defun bsgc-big5-round-trips ()
  (bsgc-big5-string-round-trip bsgc-level1-bytes "level-1")
  (bsgc-big5-string-round-trip bsgc-level2-bytes "level-2")
  (bsgc-big5-string-round-trip bsgc-all-bytes "mixed")
  (bsgc-big5-file-round-trip bsgc-level1-bytes "level-1")
  (bsgc-big5-file-round-trip bsgc-level2-bytes "level-2")
  (bsgc-big5-file-round-trip bsgc-all-bytes "mixed"))

;; ------------------------------------------------------------------
;; 2 + 3. The registry reports exactly one Big5 charset.
;; ------------------------------------------------------------------

(defun bsgc-big5-single-charset-registry ()
  "Under unicode-internal the registry holds exactly one Big5 charset:
`chinese-big5'.  The historical split pseudo-charsets
`chinese-big5-1'/`chinese-big5-2' (made for 21.4 compatibility, which
this effort explicitly does not preserve) are gone, and the unified
charset carries the Big5 unicode mapping table."
  (bsgc-unicode-only "registry reports a single Big5 charset"
    (let ((registered (charset-list))
          (big5-charsets
           (remove-if-not #'(lambda (cs)
                              (string-match-p "big5" (symbol-name cs)))
                          (charset-list))))
      (Assert (find-charset 'chinese-big5) "chinese-big5 is registered")
      (Assert (null (find-charset 'chinese-big5-1))
              "chinese-big5-1 is not registered")
      (Assert (null (find-charset 'chinese-big5-2))
              "chinese-big5-2 is not registered")
      (Assert (= (length big5-charsets) 1)
              (format "exactly 1 big5 charset expected, got %d: %s"
                      (length big5-charsets)
                      (mapconcat #'symbol-name big5-charsets " ")))
      (Assert (equal big5-charsets '(chinese-big5))
              "the single big5 charset is chinese-big5")
      ;; The unified charset must actually know the Big5 -> Unicode
      ;; mapping, or legacy Big5 text could not round trip through it.
      (let ((charset (find-charset 'chinese-big5)))
        (Assert (consp (charset-property charset 'unicode-map))
                "chinese-big5 has a unicode-map")))))

;; The unified charset must cover both historical levels: a level-1 and
;; a level-2 Big5 byte pair must decode to characters that are
;; convertibly Big5 charset codepoints through the big5 coding system's
;; own precedence list.  Unicode-internal-only: under old-Mule the
;; characters decoded from a Big5 file may live in other charsets
;; (the default unicode precedence list maps shared Han codepoints to
;; japanese-jisx0208 first), which is the pre-unification fragmentation
;; this ticket exists to remove, not an old-Mule regression.
(defun bsgc-big5-unified-coverage ()
  (bsgc-unicode-only "encode-big5-char/decode-big5-char cover both levels"
    (let ((level1 (decode-coding-string bsgc-level1-bytes 'big5))
          (level2 (decode-coding-string bsgc-level2-bytes 'big5)))
      (dolist (s (list level1 level2))
        (loop for i from 0 below (length s)
              for ch = (aref s i)
              when (>= (char-to-int ch) 128)
              do (let* ((codes (encode-big5-char ch))
                       (back (and codes (decode-big5-char codes))))
                  (Assert (and codes (consp codes))
                          (format "encode-big5-char on U+%04X produced codes"
                                  (char-to-int ch)))
                  (Assert (eq back ch)
                          (format "decode-big5-char round-trips U+%04X"
                                  (char-to-int ch)))))))))

;; ------------------------------------------------------------------
;; Main
;; ------------------------------------------------------------------

(defun big5-single-charset-gate ()
  "Run all Big5 single-charset gate checks."
  (bsgc-big5-round-trips)
  (bsgc-big5-single-charset-registry)
  (bsgc-big5-unified-coverage)
  (princ (format "\n%d checks, %d failures\n" bsgc-checks bsgc-failures))
  (when (> bsgc-failures 0)
    (if noninteractive
        (kill-emacs 1)
      (error "%d checks, %d failures" bsgc-checks bsgc-failures))))

(big5-single-charset-gate)
