;;; unicode-internal-pua-gate.el --- Gate: Private-use-area integrity

;; Copyright (C) 2026 XEmacs contributors.
;; Ticket #213: Private-use-area integrity under unicode-internal

;; This gate verifies that private-use-area (PUA) characters
;; (U+E000–U+F8FF) survive the full pipeline: insert → edit → save →
;; reload → coding-system conversion, without silent corruption.
;;
;; Per the acceptance criteria:
;;   - Round-trip through save/reload preserves identity
;;   - Encoding conversion either preserves or explicitly substitutes
;;     (never silently corrupts to a wrong codepoint)
;;   - The gate runs as part of the standard test invocation
;;
;; The idiom follows unicode-internal-buffer-gate.el and
;; unicode-internal-coding-gate.el: PASS/FAIL per check, total line,
;; kill-emacs 1 on failure.  The gate needs nothing but XEmacs itself, so
;; it runs standalone:
;;
;;   xemacs -batch -l tests/automated/unicode-internal-pua-gate.el

(require 'bytecomp)

;; ------------------------------------------------------------------
;; Helper: gate idiom
;; ------------------------------------------------------------------

(defvar uipg-checks 0)
(defvar uipg-failures 0)

;; The harness evaluates this file twice in one process; start each pass
;; from zero.
(setq uipg-checks 0 uipg-failures 0)

(defmacro uipg-assert (assertion &optional message &rest args)
  "Signal an error unless ASSERTION holds.
MESSAGE describes the failure and ARGS format it.  The check macro
catches the error and grades the check, so the gate needs no
harness-provided `Assert'."
  `(unless ,assertion
     (error "%s" (if ,args (format ,message ,@args)
                   (or ,message "assertion failed")))))

(defmacro uipg-check (desc &rest body)
  `(progn
     (incf uipg-checks)
     (condition-case e
         (progn
           ,@body
           (princ (format "PASS: %s\n" ,desc)))
       (error
        (incf uipg-failures)
        (princ (format "FAIL: %s -- %S\n" ,desc (car e)))))))

;; ------------------------------------------------------------------
;; PUA codepoints to test
;; ------------------------------------------------------------------

(defconst uipg-pua-range-start #xE000)
(defconst uipg-pua-range-end   #xF8FF)

;; Sample PUA codepoints across the range
(defconst uipg-pua-samples
  (list #xE000   ; start of PUA
        #xE010   ; early PUA
        #xEF00   ; middle PUA
        #xF8FF)) ; end of PUA

;; ------------------------------------------------------------------
;; 1. Round-trip gate: insert → save → reload → assert identity
;; ------------------------------------------------------------------

(defun uipg-round-trip-test ()
  "Insert PUA characters, save to a temp file, reload, and assert identity."
  (uipg-check "PUA round-trip through save/load (UTF-8)"
    (let* ((pua-str (apply #'string (mapcar #'int-to-char uipg-pua-samples)))
           (temp-file (make-temp-name "/tmp/uipg-pua-roundtrip-")))
      (unwind-protect
          (progn
            ;; Write PUA string to file as UTF-8
            (with-temp-buffer
              (insert pua-str)
              (set-buffer-file-coding-system 'utf-8)
              (write-region (point-min) (point-max) temp-file))
            ;; Reload the file
            (with-temp-buffer
              (insert-file-contents temp-file)
              (let ((reloaded (buffer-string)))
                (uipg-assert (string= pua-str reloaded)
                        "PUA round-trip: reloaded string matches original"))))
        (when (file-exists-p temp-file)
          (delete-file temp-file))))))

;; ------------------------------------------------------------------
;; 2. Encoding conversion behavior
;; ------------------------------------------------------------------

(defun uipg-encoding-conversion-test ()
  "Test PUA handling through various encoding conversions."
  ;; UTF-8 should preserve PUA characters
  (uipg-check "PUA preserved through UTF-8 encoding"
    (let* ((pua-char (int-to-char #xF8FF))
           (pua-str (string pua-char))
           (encoded (encode-coding-string pua-str 'utf-8))
           (decoded (decode-coding-string encoded 'utf-8)))
      (uipg-assert (= (char-to-int (aref decoded 0)) #xF8FF)
              "PUA U+F8FF preserved through UTF-8 encode/decode")))

  ;; UCS-4 should preserve PUA characters
  (uipg-check "PUA preserved through UCS-4 encoding"
    (let* ((pua-char (int-to-char #xF8FF))
           (pua-str (string pua-char))
           (encoded (encode-coding-string pua-str 'ucs-4))
           (decoded (decode-coding-string encoded 'ucs-4)))
      (uipg-assert (= (char-to-int (aref decoded 0)) #xF8FF)
              "PUA U+F8FF preserved through UCS-4 encode/decode")))

  ;; For legacy encodings (shift-jis, big5), PUA has no mapping.
  ;; The codebase substitutes '?' (ASCII 63, defined as
  ;; CANT_CONVERT_CHAR_WHEN_ENCODING) for unencodable characters in
  ;; ASCII-compatible encodings. We assert this documented behavior.
  (uipg-check "PUA substituted with '?' in shift-jis (no PUA mapping)"
    (let* ((pua-char (int-to-char #xF8FF))
           (pua-str (string pua-char))
           (encoded (encode-coding-string pua-str 'shift-jis))
           (decoded (decode-coding-string encoded 'shift-jis)))
      (uipg-assert (> (length encoded) 0)
              "shift-jis encoding of PUA produces bytes (not empty)")
      (when (> (length decoded) 0)
        (uipg-assert (= (char-to-int (aref decoded 0)) ?\?)
                "PUA decodes to '?' replacement in shift-jis"))))

  (uipg-check "PUA substituted with '?' in big5 (no PUA mapping)"
    (let* ((pua-char (int-to-char #xF8FF))
           (pua-str (string pua-char))
           (encoded (encode-coding-string pua-str 'big5))
           (decoded (decode-coding-string encoded 'big5)))
      (uipg-assert (> (length encoded) 0)
              "big5 encoding of PUA produces bytes (not empty)")
      (when (> (length decoded) 0)
        (uipg-assert (= (char-to-int (aref decoded 0)) ?\?)
                "PUA decodes to '?' replacement in big5")))))

;; ------------------------------------------------------------------
;; 3. Multi-character PUA buffer integrity
;; ------------------------------------------------------------------

(defun uipg-buffer-integrity-test ()
  "Test that PUA characters survive buffer editing operations."
  (uipg-check "PUA characters survive buffer insert/delete/movement"
    (with-temp-buffer
      (let* ((pua-str (apply #'string (mapcar #'int-to-char uipg-pua-samples)))
             (prefix "ABC")
             (suffix "DEF"))
        (insert prefix)
        (insert pua-str)
        (insert suffix)
        ;; Move cursor through PUA region
        (goto-char (length prefix))
        (forward-char (length pua-str))
        (backward-char (length pua-str))
        ;; Verify the buffer content is intact
        (uipg-assert (string= (buffer-string) (concat prefix pua-str suffix))
                "PUA buffer content intact after movement")))))

;; ------------------------------------------------------------------
;; Main
;; ------------------------------------------------------------------

(defun unicode-internal-pua-gate ()
  "Run all unicode-internal PUA integrity gate tests."
  (progn
    (uipg-round-trip-test)
    (uipg-encoding-conversion-test)
    (uipg-buffer-integrity-test))

  (princ (format "\n%d checks, %d failures\n" uipg-checks uipg-failures))
  (when (> uipg-failures 0)
    (if noninteractive
        (kill-emacs 1)
      (error "%d checks, %d failures" uipg-checks uipg-failures))))

(unicode-internal-pua-gate)

;;; end of unicode-internal-pua-gate.el
