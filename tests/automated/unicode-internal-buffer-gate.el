;;; unicode-internal-buffer-gate.el --- batch gate: buffer text over multibyte text

;; Copyright (C) 2026 XEmacs Development Team.

;; This file is part of XEmacs.

;; XEmacs is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by the
;; Free Software Foundation, either version 3 of the License, or (at your
;; option) any later version.

;; XEmacs is distributed in the hope that it will be useful, but WITHOUT
;; ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
;; FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
;; for more details.

;; You should have received a copy of the GNU General Public License
;; along with XEmacs.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; Ticket #210, under spec #208 (ADR 0006): the baseline batch gate for
;; the UTF-8 internal text representation.  It proves the batch binary
;; boots and that the basic buffer text primitives -- insert, delete,
;; cursor movement, search -- behave over multibyte text, so a
;; regression in the internal representation fails the suite
;; immediately.
;;
;; Per GLOSSARY.md this is a gate, not a harness suite: it prints PASS
;; or FAIL per check plus a total, and exits nonzero on any failure.  It
;; asserts configuration and state, never appearance.
;;
;; The buffer-level checks are representation-agnostic and are expected
;; to stay green under the default old-Mule build too.  The codepoint
;; checks assert the API promise that is specific to unicode-internal
;; (a character IS its Unicode codepoint) and are skipped, not failed,
;; on an old-Mule build.
;;
;; The glob in tests/CMakeLists.txt registers this file, so `ctest' runs
;; it in the standard invocation; its FAIL_REGULAR_EXPRESSION catches the
;; FAIL: markers and this gate's own nonzero exit backs them up.  Run it
;; directly with:
;;
;;   xemacs -batch -l tests/automated/unicode-internal-buffer-gate.el
;;
;; The harness evaluates this file twice (interpreted, then byte-compiled
;; in memory), so the gate is exercised under both execution modes and
;; reports one total per pass.

;;; Code:

(defvar uibg-checks 0
  "Number of gate checks evaluated in the current pass.")
(defvar uibg-failures 0
  "Number of gate checks that failed in the current pass.")
(setq uibg-checks 0 uibg-failures 0)

(defmacro uibg-check (description form)
  "Evaluate FORM as one gate check; report PASS or FAIL for DESCRIPTION."
  `(let ((desc ,description))
     (setq uibg-checks (1+ uibg-checks))
     (condition-case err
	 (if ,form
	     (message "PASS: %s" desc)
	   (setq uibg-failures (1+ uibg-failures))
	   (message "FAIL: %s" desc))
       (error
	(setq uibg-failures (1+ uibg-failures))
	(message "FAIL: %s (%S)" desc err)))))

(defconst uibg-cjk-bytes "\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e"
  "UTF-8 bytes of the three-character probe text (U+65E5 U+672C U+8A9E).")
(defconst uibg-cjk (decode-coding-string uibg-cjk-bytes 'utf-8)
  "The probe text as characters.")
(defconst uibg-cjk-middle (decode-coding-string "\xe6\x9c\xac" 'utf-8)
  "The probe text's second character (U+672C).")
(defconst uibg-cjk-last (decode-coding-string "\xe8\xaa\x9e" 'utf-8)
  "The probe text's third character (U+8A9E).")
(defconst uibg-emoji-bytes "\xf0\x9f\x98\x80"
  "UTF-8 bytes of U+1F600, an astral-plane character.")
(defconst uibg-emoji (decode-coding-string uibg-emoji-bytes 'utf-8)
  "U+1F600 as a character.")
(defconst uibg-plain "abc"
  "ASCII prefix the probe text is embedded between.")

(message "INFO: internal representation: %s"
	 (if (featurep 'unicode-internal)
	     "unicode-internal (UTF-8)" "old-Mule"))

;; Boot: the binary got this far in batch mode; assert it answered with
;; one of the two supported multibyte configurations.
(uibg-check "boot: the binary reports a supported multibyte configuration"
  (or (featurep 'unicode-internal) (featurep 'mule)))
(uibg-check "boot: utf-8 decode of the probe bytes answers three characters"
  (= (length uibg-cjk) 3))

;; Insert.
(uibg-check "insert: multibyte text lands in the buffer intact"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (equal (buffer-string) (concat uibg-plain uibg-cjk "def"))))
(uibg-check "insert: buffer positions count characters, not internal bytes"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (= (point-max) 10)))
(uibg-check "insert: buffer-string length counts characters"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (= (length (buffer-string)) 9)))
(uibg-check "insert: buffer-substring extracts whole multibyte characters"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (equal (buffer-substring 4 7) uibg-cjk)))
(uibg-check "insert: an astral-plane character occupies one buffer position"
  (with-temp-buffer
    (insert "x")
    (insert uibg-emoji)
    (insert "y")
    (and (= (point-max) 4)
	 (equal (buffer-substring 2 3) uibg-emoji))))

;; Delete.
(uibg-check "delete: delete-region removes exactly one multibyte character"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (delete-region 4 5)
    (equal (buffer-string)
	   (concat uibg-plain uibg-cjk-middle uibg-cjk-last "def"))))
(uibg-check "delete: delete-region removes a whole multibyte run"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (delete-region 4 7)
    (equal (buffer-string) "abcdef")))
(uibg-check "delete: deleting all text empties the buffer"
  (with-temp-buffer
    (insert uibg-cjk)
    (delete-region (point-min) (point-max))
    (= (point-max) (point-min))))

;; Cursor movement.
(uibg-check "cursor: char-after and char-before see the same character"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (and (= (char-after 4) (aref uibg-cjk 0))
	 (= (char-before 5) (aref uibg-cjk 0)))))
(uibg-check "cursor: forward-char steps over one multibyte character"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (goto-char 4)
    (forward-char)
    (and (= (point) 5)
	 (= (char-after 5) (aref uibg-cjk 1)))))
(uibg-check "cursor: backward-char steps back over one multibyte character"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (goto-char 5)
    (backward-char)
    (= (point) 4)))
(uibg-check "cursor: beginning-of-line and end-of-line span the line"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (and (= (progn (goto-char 5) (beginning-of-line) (point))
	    (point-min))
	 (= (progn (goto-char 5) (end-of-line) (point))
	    (point-max)))))

;; Search.
(uibg-check "search: search-forward finds the multibyte string"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (goto-char (point-min))
    (= (search-forward uibg-cjk nil t) 7)))
(uibg-check "search: search-forward finds a single multibyte character"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (goto-char (point-min))
    (= (search-forward uibg-cjk-last nil t) 7)))
(uibg-check "search: search-backward finds the multibyte string"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (goto-char (point-max))
    (= (search-backward uibg-cjk nil t) 4)))
(uibg-check "search: re-search-forward matches within multibyte text"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (goto-char (point-min))
    (= (re-search-forward (regexp-quote uibg-cjk-middle) nil t) 6)))
(uibg-check "search: a failed search leaves point alone"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (goto-char 4)
    (and (null (search-forward "xyz" nil t))
	 (= (point) 4))))

;; Round trip.
(uibg-check "round-trip: buffer text encodes back to the probe UTF-8 bytes"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (equal (encode-coding-string (buffer-string) 'utf-8)
	   (concat uibg-plain uibg-cjk-bytes "def"))))
(uibg-check "round-trip: delete then insert restores the original text"
  (with-temp-buffer
    (insert uibg-plain)
    (insert uibg-cjk)
    (insert "def")
    (delete-region 4 7)
    (goto-char 4)
    (insert uibg-cjk)
    (equal (buffer-string) (concat uibg-plain uibg-cjk "def"))))

;; Codepoints: the public API promise that is specific to
;; unicode-internal.  An old-Mule build answers its own internal
;; character values here, so these checks skip rather than fail there.
(if (featurep 'unicode-internal)
    (progn
      (uibg-check "featurep: the unicode-internal feature is provided"
	(featurep 'unicode-internal))
      (uibg-check "codepoints: buffer characters answer their Unicode codepoints"
	(with-temp-buffer
	  (insert uibg-plain)
	  (insert uibg-cjk)
	  (insert "def")
	  (and (= (char-int (char-after 4)) #x65E5)
	       (= (char-int (char-after 6)) #x8A9E))))
      (uibg-check "codepoints: an astral-plane character is one codepoint"
	(= (char-int (aref uibg-emoji 0)) #x1F600)))
  (message "SKIP: unicode-internal codepoint checks (old-Mule build)"))

(message "%d checks, %d failures" uibg-checks uibg-failures)
(when (> uibg-failures 0)
  (if noninteractive
      (kill-emacs 1)
    (error "%d of %d gate checks failed" uibg-failures uibg-checks)))

;;; unicode-internal-buffer-gate.el ends here
