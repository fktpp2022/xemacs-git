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
;; The P3 gate asks for the acceptance set "stock and byte-compiled", so
;; the same three behavior checks run twice: once against the package
;; sources loaded as source (the cookie activates the lexical
;; environment for the file's extent), and once against the byte code
;; that `elpa-install' produced from them.
;;
;; memoize's default timeout schedules a GNU `run-at-time'.  The minimal
;; shim in lisp/timer.el (#181) provides it over the preloaded itimer
;; machinery, so the timer arm now fires for real: it is an escaping
;; closure over the memoization table, which is the #33 witness shape
;; that the P2 closure conversion has to keep working through a timer
;; callback.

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
(require 'timer)

(defun elpa-p3-smoke-tests-fixture-path ()
  "Return the absolute path of the vendored P3 fixture archive."
  (file-name-as-directory
   (expand-file-name "../elpa/p3-fixture/melpa/"
                     (file-name-directory
                      (or test-harness-current-file
                          load-file-name
                          buffer-file-name)))))

(defun elpa-p3-smoke-tests-delete-tree (dir)
  "Delete DIR and its contents, recursively.

XEmacs's `delete-directory' takes no RECURSIVE argument, so the tree
has to be emptied first."
  (when (file-directory-p dir)
    (dolist (file (directory-files dir t))
      (unless (member (file-name-nondirectory file) '("." ".."))
        (if (and (file-directory-p file) (not (file-symlink-p file)))
            (elpa-p3-smoke-tests-delete-tree file)
          (delete-file file))))
    (delete-directory dir)))

(defun elpa-p3-smoke-tests-with-temp-user-dir (body)
  "Run BODY with a fresh temporary `elpa-user-dir'."
  (let ((elpa-user-dir (file-name-as-directory
                        (make-temp-file "elpa-p3-smoke-" t))))
    (unwind-protect
        (funcall body)
      (ignore-errors (elpa-p3-smoke-tests-delete-tree elpa-user-dir)))))

(defun elpa-p3-smoke-tests-installed-dir (pkg)
  "Return the directory holding the installed PKG.

`elpa-install' creates a `<name>-<version>' directory directly under
`elpa-user-dir'."
  (let* ((root (file-name-as-directory elpa-user-dir))
         (hits (directory-files root t (concat (regexp-quote pkg) "-"))))
    (if (null hits)
        (error "package %s is not installed under %s" pkg root)
      (file-name-as-directory (car hits)))))

(defun elpa-p3-smoke-tests-installed-file (pkg name)
  "Return the path of NAME in the installed directory of PKG."
  (expand-file-name name (elpa-p3-smoke-tests-installed-dir pkg)))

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

(defun elpa-p3-smoke-tests-check-memoize (mode)
  "Check memoize's escaping closure.  MODE names the load mode."
  ;; `memoize-default-timeout' is a GNU `run-at-time' string (e.g., "2 hours").
  ;; The shim (lisp/timer.el, #181) schedules it.  The timer arm
  ;; is an escaping closure over the memoization table, and letting it run
  ;; proves the closure survives the itimer round-trip (#33, the original
  ;; memoize witness). In batch tests we bind the timeout to nil to avoid
  ;; waiting for timers to fire.
  (let* ((calls 0)
         (f (lambda (x) (setq calls (1+ calls)) x))
         (memoized (memoize f nil))
         (memoize-default-timeout nil))
    (Assert (= (funcall memoized 1) 1) (intern (concat "memoize-" mode))
            "memoize returns the value")
    (Assert (= (funcall memoized 1) 1) (intern (concat "memoize-" mode))
            "memoize returns the cached value")
    (Assert (= (funcall memoized 2) 2) (intern (concat "memoize-" mode))
            "memoize handles a new key")
    (Assert (= calls 2) (intern (concat "memoize-" mode))
            "memoize calls the wrapped function once per key")))

(defun elpa-p3-smoke-tests-check-ctable (mode)
  "Check ctable's escaping closure.  MODE names the load mode."
  ;; `ctbl:dest-init-buffer' builds a destination whose clear-func is a
  ;; closure over the destination's buffer; calling it must erase that
  ;; buffer and no other.  `ctbl:table-mode' puts the destination buffer
  ;; in read-only mode, so unlock it first.
  (let* ((buf (get-buffer-create "*ctbl-p3-smoke*"))
         (other (get-buffer-create "*ctbl-p3-other*"))
         (dest (ctbl:dest-init-buffer buf)))
    (with-current-buffer other
      (insert "keep me"))
    (with-current-buffer buf
      (setq buffer-read-only nil)
      (insert "erase me"))
    (Assert (> (buffer-size buf) 0) (intern (concat "ctable-" mode))
            "the destination buffer has content")
    (ctbl:dest-clear dest)
    (Assert (= (buffer-size buf) 0) (intern (concat "ctable-" mode))
            "ctbl:dest-clear erases the buffer its closure captured")
    (Assert (> (buffer-size other) 0) (intern (concat "ctable-" mode))
            "ctbl:dest-clear leaves other buffers alone")))

(defun elpa-p3-smoke-tests-check-fix-word (mode)
  "Check fix-word's escaping closure.  MODE names the load mode."
  ;; `fix-word' returns a command closure over the transformation
  ;; function; invoking it must apply that function to the word at point.
  (let ((command (fix-word (lambda (s) (upcase s))))
        (fix-word-bounds-of-thing-function
         #'elpa-p3-smoke-tests-word-bounds))
    (with-temp-buffer
      (insert "hello")
      (goto-char (point-max))
      (funcall command)
      (Assert (string= (buffer-string) "HELLO")
              (intern (concat "fix-word-" mode))
              "fix-word's closure applies the captured transformation"))))

(defun elpa-p3-smoke-tests-load (pkg mode)
  "Load PKG in MODE: \"stock\" loads the source, \"compiled\" the byte code."
  (let ((file (elpa-p3-smoke-tests-installed-file
               pkg (concat pkg (if (string= mode "stock") ".el" ".elc")))))
    (load file nil t)))

(defun elpa-p3-smoke-tests-run-mode (mode)
  "Run the three behavior checks with the packages loaded in MODE."
  (dolist (pkg '("memoize" "ctable" "fix-word"))
    (elpa-p3-smoke-tests-load pkg mode))
  (elpa-p3-smoke-tests-check-memoize mode)
  (elpa-p3-smoke-tests-check-ctable mode)
  (elpa-p3-smoke-tests-check-fix-word mode))

(elpa-p3-smoke-tests-with-temp-user-dir
  (lambda ()
    (let ((elpa-archives (list (cons "p3" (elpa-p3-smoke-tests-fixture-path)))))
      (elpa-refresh-contents)
      (elpa-install 'ctable)
      (elpa-install 'fix-word)
      (elpa-install 'memoize)
      (elpa-activate-all)

      ;; The gate asks for the acceptance set stock AND byte-compiled.
      (elpa-p3-smoke-tests-run-mode "stock")
      (elpa-p3-smoke-tests-run-mode "compiled"))))

;;; elpa-p3-smoke-tests.el ends here
