;;; elpa-p3-smoke-tests.el --- P3 acceptance set behavior smoke runs

;; Copyright (C) 2026 XEmacs Development Team

;; This file is part of XEmacs.

;; XEmacs is free software: you can redistribute it and/or modify it
;; under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or (at your
;; option) any later version.

;; XEmacs is distributed in the hope that it will be useful, but WITHOUT
;; ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
;; FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
;; for more details.

;; You should have received a copy of the GNU General Public License
;; along with XEmacs.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; The P3 acceptance set (lexbinding-milestone.md, P3 work item 1) run for
;; real: the three packages that #51 excluded on closure grounds
;; (ctable, fix-word) plus the #33 witness (memoize) are installed from
;; the offline fixture and then EXERCISED, not merely installed.  Each
;; one leans on an escaping closure, which is exactly what the P2
;; closure conversion has to get right.
;;
;; memoize's default timeout schedules a GNU `run-at-time', which this
;; XEmacs does not provide, so `memoize-default-timeout' is bound to nil
;; for the run: the timer arm never fires.  That gap is a timer-API
;; issue, not a closure issue.

;;; Code:

(eval-when-compile
  (condition-case nil
      (require 'test-harness)
    (file-error
     (push "." load-path)
     (when (and (boundp 'load-file-name) (stringp load-file-name))
       (push (file-name-directory load-file-name) load-path))
     (require 'test-harness))))

(require 'elpa)

(defun elpa-p3-smoke-tests-fixture-path ()
  "Return the absolute path of the vendored P3 fixture archive."
  (file-name-as-directory
   (expand-file-name "../elpa/p3-fixture/melpa/"
                     (file-name-directory
                      (or test-harness-current-file
                          load-file-name
                          buffer-file-name)))))

(defun elpa-p3-smoke-tests-with-temp-user-dir (body)
  "Run BODY with a fresh temporary `elpa-user-dir'."
  (let ((elpa-user-dir (file-name-as-directory
                        (make-temp-file "elpa-p3-smoke-" t))))
    (unwind-protect
        (funcall body)
      (ignore-errors (delete-directory elpa-user-dir t)))))

(defun elpa-p3-smoke-tests-word-bounds (thing)
  "Return the bounds of THING at point, as (START . END).

`fix-word' defaults to GNU's `bounds-of-thing-at-point', which this
XEmacs does not have; this is the equivalent for a word."
  (save-excursion
    (let ((start (point)))
      (forward-word 1)
      (if (= start (point))
          nil
        (cons start (point))))))

(elpa-p3-smoke-tests-with-temp-user-dir
  (lambda ()
    (let ((elpa-archives (list (cons "p3" (elpa-p3-smoke-tests-fixture-path)))))
      (elpa-refresh-contents)
      (elpa-install 'ctable)
      (elpa-install 'fix-word)
      (elpa-install 'memoize)
      (elpa-activate-all)
      (require 'memoize)
      (require 'ctable)
      (require 'fix-word)

      ;; 1. memoize: the memoized function is an escaping closure over
      ;; the hash table; calling it must hit the cache the second time.
      ;; `memoize-default-timeout' is bound to nil because this XEmacs
      ;; has no `run-at-time' -- see the fixture's PROVENANCE.
      (let* ((calls 0)
             (f (lambda (x) (setq calls (1+ calls)) x))
             (memoized (memoize f nil))
             (memoize-default-timeout nil))
        (Assert (= (funcall memoized 1) 1) "memoize returns the value")
        (Assert (= (funcall memoized 1) 1) "memoize returns the cached value")
        (Assert (= (funcall memoized 2) 2) "memoize handles a new key")
        (Assert (= calls 2)
                "memoize calls the wrapped function once per key"))

      ;; 2. ctable: `ctbl:dest-init-buffer' builds a destination whose
      ;; clear-func is a closure over the destination's buffer; calling
      ;; it must erase that buffer and no other.  `ctbl:table-mode' puts
      ;; the destination buffer in read-only mode, so unlock it first.
      (let* ((buf (get-buffer-create "*ctbl-p3-smoke*"))
             (other (get-buffer-create "*ctbl-p3-other*"))
             (dest (ctbl:dest-init-buffer buf)))
        (with-current-buffer other
          (insert "keep me"))
        (with-current-buffer buf
          (setq buffer-read-only nil)
          (insert "erase me"))
        (Assert (> (buffer-size buf) 0) "the destination buffer has content")
        (ctbl:dest-clear dest)
        (Assert (= (buffer-size buf) 0)
                "ctbl:dest-clear erases the buffer its closure captured")
        (Assert (> (buffer-size other) 0)
                "ctbl:dest-clear leaves other buffers alone"))

      ;; 3. fix-word: `fix-word' returns a command closure over the
      ;; transformation function; invoking it must apply that function
      ;; to the word at point.
      (let ((command (fix-word (lambda (s) (upcase s))))
            (fix-word-bounds-of-thing-function
             #'elpa-p3-smoke-tests-word-bounds))
        (with-temp-buffer
          (insert "hello")
          (goto-char (point-max))
          (funcall command)
          (Assert (string= (buffer-string) "HELLO")
                  "fix-word's closure applies the captured transformation"))))))

;;; elpa-p3-smoke-tests.el ends here
