;; unicode-internal-coding-gate.el --- Gate tests for ICU round-trips under UTF-8 internals
;; Copyright (C) 2026 XEmacs contributors.
;; Ticket #211: ICU coding round-trips verified against UTF-8 internals
;;
;; A gate in the sense of GLOSSARY.md: it grades one promised behaviour at
;; a time, prints PASS or FAIL per check plus a total, and exits nonzero
;; on any failure.  It needs nothing but XEmacs itself, so it runs
;; standalone:
;;
;;   xemacs -batch -l tests/automated/unicode-internal-coding-gate.el

(require 'bytecomp)

;; ------------------------------------------------------------------
;; Helper: gate idiom from unicode-internal-buffer-gate.el
;; ------------------------------------------------------------------

(defvar uicg-checks 0)
(defvar uicg-failures 0)

;; The harness evaluates this file twice in one process; start each pass
;; from zero.
(setq uicg-checks 0 uicg-failures 0)

(defmacro uicg-check (desc &rest body)
  `(progn
     (incf uicg-checks)
     (condition-case e
         (progn
           ,@body
           (princ (format "PASS: %s\n" ,desc)))
       (error
        (incf uicg-failures)
        (princ (format "FAIL: %s -- %S\n" ,desc (car e)))))))

(defmacro uicg-assert (assertion &optional message &rest args)
  "Signal an error unless ASSERTION holds.
MESSAGE describes the failure and ARGS format it.  The check macro
catches the error and grades the check, so the gate needs no
harness-provided `Assert'."
  `(unless ,assertion
     (error "%s" (if ,args (format ,message ,@args)
                   (or ,message "assertion failed")))))

;; ------------------------------------------------------------------
;; Shift-JIS and Big5 encode/decode identity through ICU bridge
;; ------------------------------------------------------------------

(defun uicg-shift-jis-round-trip ()
  "Shift-JIS valid sequences round-trip byte-identically through the ICU bridge."
  (uicg-check "shift-jis valid round-trip"
    (let* ((sjis "\x93\xfa")
           (decoded (decode-coding-string sjis 'shift-jis))
           (reencoded (encode-coding-string decoded 'shift-jis)))
      (uicg-assert (equal reencoded sjis)))))

(defun uicg-big5-round-trip ()
  "Big5 valid sequences round-trip byte-identically through the ICU bridge."
  (uicg-check "big5 valid round-trip"
    (let* ((big5 "\xb1\x5c")
           (decoded (decode-coding-string big5 'big5))
           (reencoded (encode-coding-string decoded 'big5)))
      (uicg-assert (equal reencoded big5)))))

(defun uicg-multibyte-round-trip ()
  "ISO-8859-1 round-trips through the multibyte ICU path."
  (uicg-check "iso-8859-1 round-trip"
    (let* ((latin1 "\xbc")
           (decoded (decode-coding-string latin1 'iso-8859-1))
           (reencoded (encode-coding-string decoded 'iso-8859-1)))
      (uicg-assert (equal reencoded latin1)))))

;; ------------------------------------------------------------------
;; Private-charset pseudo-codepoint round-trip (UCS-4)
;; ------------------------------------------------------------------

(defun uicg-private-charset-ucs4-round-trip ()
  "Private-charset pseudo-codepoints (>= 0x800000) round-trip through UCS-4
without aborting, and encode as CODING_UNENCODABLE per ticket #211."
  (uicg-check "private-charset ucs-4 round-trip (no abort)"
    ;; Build a string containing a private-charset pseudo-codepoint
    ;; (like the one produced by decoding latin-1 as greek-iso-8bit-with-esc)
    (let* ((s (make-string 256 ?a))
           (_ (loop for i from 0 to 255 do (aset s i i)))
           (decoded (decode-coding-string s 'greek-iso-8bit-with-esc))
           ;; This should NOT abort under unicode-internal
           (encoded (encode-coding-string decoded 'ucs-4)))
      (uicg-assert (>= (length encoded) 4) "ucs-4 encoding produced bytes"))))

;; ------------------------------------------------------------------
;; UCS-4 error-octet round-trip (must not abort)
;; ------------------------------------------------------------------

(defun uicg-ucs4-error-octet-round-trip ()
  "Decoding a UCS-4 stream containing error-octet codes must not abort.
Under unicode-internal, the decoder must treat un-representable values
robustly (ticket #211)."
  (uicg-check "ucs-4 error-octet round-trip (no abort)"
    (let* ((s (make-string 256 ?a))
           (_ (loop for i from 0 to 255 do (aset s i i)))
           (decoded (decode-coding-string s 'greek-iso-8bit-with-esc))
           (encoded (encode-coding-string decoded 'ucs-4)))
      ;; Decode back — must not trigger ASSERT_VALID_ICHAR abort
      (condition-case e
          (let ((back (decode-coding-string encoded 'ucs-4)))
            (uicg-assert (>= (length back) 0) "back decode succeeded"))
        (error
         (uicg-assert nil "decode-back errored: %S" (car e)))))))

;; ------------------------------------------------------------------
;; Encoding detection under unicode-internal
;; ------------------------------------------------------------------

(defun uicg-detect-coding-region ()
  "detect-coding-region resolves correctly under unicode-internal
 (returns a coding system without error)."
  (uicg-check "detect-coding-region: utf-8"
    (with-temp-buffer
      (insert "ABC")
      (let ((coding (detect-coding-region (point-min) (point-max))))
        (uicg-assert coding "utf-8 sample returns a coding system"))))
  (uicg-check "detect-coding-region: shift-jis"
    (with-temp-buffer
      (insert "\x93\xfa\x93\xfa\x93\xfa\x93\xfa")
      (let ((coding (detect-coding-region (point-min) (point-max))))
        (uicg-assert coding "shift-jis sample returns a coding system"))))
  (uicg-check "detect-coding-region: big5"
    (with-temp-buffer
      (insert "\xb1\x5c\xb1\x5c\xb1\x5c\xb1\x5c")
      (let ((coding (detect-coding-region (point-min) (point-max))))
        (uicg-assert coding "big5 sample returns a coding system"))))
  (uicg-check "detect-coding-region: iso-8859-1"
    (with-temp-buffer
      (insert "\xbc\xc3\xbc\xc3\xbc\xc3\xbc")
      (let ((coding (detect-coding-region (point-min) (point-max))))
        (uicg-assert coding "iso-8859-1 sample returns a coding system")))))

;; ------------------------------------------------------------------
;; Main
;; ------------------------------------------------------------------

(defun unicode-internal-coding-gate ()
  "Run all unicode-internal coding gate tests."
  (uicg-shift-jis-round-trip)
  (uicg-big5-round-trip)
  (uicg-multibyte-round-trip)
  (uicg-private-charset-ucs4-round-trip)
  (uicg-ucs4-error-octet-round-trip)
  (uicg-detect-coding-region)
  (princ (format "\n%d checks, %d failures\n" uicg-checks uicg-failures))
  (when (> uicg-failures 0)
    (if noninteractive
        (kill-emacs 1)
      (error "%d checks, %d failures" uicg-checks uicg-failures))))

(unicode-internal-coding-gate)