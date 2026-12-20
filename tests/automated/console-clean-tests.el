;;; console-clean-tests.el --- console-clean acceptance checks -*- coding: utf-8 -*-

;; Copyright (C) 2026 FKtPp

;; Author: FKtPp <m_pupil@163.com>
;; Keywords: tests

;; This file is part of XEmacs.

;; XEmacs is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; XEmacs is distributed in the hope that it will be useful, but
;; WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
;; General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with XEmacs.  If not, see <http://www.gnu.org/licenses/>.

;;; Synched up with: Not in FSF.

;;; Commentary:

;; A default interactive XEmacs run must be console clean (GLOSSARY.md):
;; nothing on stderr during a normal startup.  Spawn a fresh child in
;; batch mode (runs the event loop, opens no display), send its stderr
;; to a temp file, and assert the file is empty apart from a small
;; allowlist of one-shot diagnostics that report real conditions.
;; Debug logging is opt-in via `debug-logs'/XEMACS_DEBUG_LOGS and stays
;; off by default, so the child must not emit any of it.

;;; Code:

;; One-shot diagnostics reporting real conditions (Tier 2), matched as
;; substrings of a stderr line because their suffixes vary (errno,
;; strerror text).  Never hit on the reference machine; kept so this
;; gate does not flake on a sick but working machine.
(defvar console-clean-tests-allowlist
  '("xemacs: select failed"
    "`getcwd' failed"
    "Not yet."))

(defun console-clean-tests-unclean-lines (stderr-text)
  "Return the stderr lines not covered by the allowlist."
  (let ((lines (split-string stderr-text "[\n\r]+" t)))
    (delq nil
	  (mapcar
	   #'(lambda (line)
	       (unless (let ((hit nil))
			 (dolist (pat console-clean-tests-allowlist hit)
			   (when (string-match (regexp-quote pat) line)
			     (setq hit t))))
		 line))
	   lines))))

(let* ((buffer (get-buffer-create " *console-clean-child-stdout*"))
       (stderr-file (make-temp-file "console-clean-child-err-"))
       (home (file-name-as-directory
	      (make-temp-file "console-clean-home-" t)))
       ;; call-process is synchronous: the child has always exited by the
       ;; time we assert below, so no leftover process can hold anything.
       (program (expand-file-name invocation-name invocation-directory))
       (process-environment
	(cons (format "HOME=%s" home) process-environment))
       status)
  (unwind-protect
      (progn
	(with-current-buffer buffer (erase-buffer))
	(setq status (call-process program nil (list buffer stderr-file) nil
				   "-batch" "-no-site-file"
				   "-eval" "(sleep-for 3)"))
	(let ((err (with-temp-buffer
		     (insert-file-contents stderr-file)
		     (buffer-string)))
	      (unclean nil))
	  (Assert (eql status 0)
		  (format "child exited %S, stderr follows:\n%s"
			  status err)
		  "console-clean child exits 0")
	  (setq unclean (console-clean-tests-unclean-lines err))
	  (Assert (null unclean)
		  (format "stderr was:\n%s" err)
		  "default run writes nothing unallowlisted to stderr")))
    ;; Always clean up, even on assertion failure.
    (ignore-errors (delete-file stderr-file))
    (ignore-errors (delete-directory home))))

;;; console-clean-tests.el ends here
