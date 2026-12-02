;;; lexbind-p3-acceptance-tests.el --- P3 acceptance set: the vendored lisp/ files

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

;; P3 work item 3 (docs/planning/lexbinding-milestone.md): "The vendored
;; files verified stock and byte-compiled."
;;
;; The set is the lisp/ files whose FIRST line carries the
;; `lexical-binding: t' cookie.  There are thirteen of them.  (The
;; milestone plan says "twelve"; that count predates lisp/lexbind-dump-demo.el,
;; which P1-4 added -- the cookie set is derived from the tree below, not
;; hard-coded, so the assertion is what pins the count.)
;;
;; For each file this test:
;;
;;   (a) byte-compiles it, from a copy in a scratch directory so the
;;       build tree's .elc files are left alone.  A compilation error is a
;;       failure: the closure conversion (P2) has to survive compiling the
;;       whole file, not just the shapes the other lexbind tests cover.
;;   (b) loads it STOCK.  The cookie activates the lexical environment for
;;       the file's extent, so the file's own definitions are closures
;;       over their definition-time environment.
;;   (c) loads it BYTE-COMPILED, from the copy compiled in (a).
;;
;; The five files that the reliance audit classes as (e) -- the cookie is
;; inert for them, they declare it but nothing in the file needs it
;; (docs/research/lexbind-reliance-audit.md, P3 addendum: `macroexp.el`
;; was reclassified to (e)) -- get a load proof of their own: the load
;; must not merely avoid erroring, it must leave the file's entry points
;; defined and usable.

;;; Code:

(eval-when-compile
  (condition-case nil
      (require 'test-harness)
    (file-error
     (push "." load-path)
     (when (and (boundp 'load-file-name) (stringp load-file-name))
       (push (file-name-directory load-file-name) load-path))
     (require 'test-harness))))

;;; The acceptance set, in the order the cookie scan yields it.

(defconst lexbind-p3-acceptance-files
  '("bind-key.el"
    "cl-lib.el"
    "lexbind-dump-demo.el"
    "macroexp.el"
    "subr-x.el"
    "tabulated-list.el"
    "use-package-bind-key.el"
    "use-package-core.el"
    "use-package-delight.el"
    "use-package-diminish.el"
    "use-package-ensure.el"
    "use-package-xemacs.el"
    "use-package.el"))

;;; The (e)-classified files: the cookie is inert for them, so their
;;; entry points must survive the load unchanged.

(defconst lexbind-p3-inert-files
  '(("macroexp.el" . macroexp-progn)
    ("use-package.el" . use-package)
    ("use-package-delight.el" . use-package-normalize/:delight)
    ("use-package-ensure.el" . use-package-handler/:ensure)
    ("use-package-xemacs.el" . use-package-ensure-elpa-xemacs)))

(defun lexbind-p3-acceptance-lisp-dir ()
  "Return the directory holding this XEmacs's lisp/ sources.

The build tree's lisp/ directory holds both the .el sources and the
.elc files, so it is the one that can be byte-compiled from source."
  (let ((hit (catch 'lexbind-p3-lisp-dir
               (dolist (dir load-path)
                 (when (and (file-exists-p (expand-file-name "subr-x.el" dir))
                            (file-exists-p (expand-file-name "macroexp.el" dir)))
                   (throw 'lexbind-p3-lisp-dir
                          (file-name-as-directory dir)))))))
    (or hit (error "cannot find the lisp/ source directory on load-path"))))

(defun lexbind-p3-acceptance-first-line (file)
  "Return the first line of FILE as a string."
  (with-temp-buffer
    (insert-file-contents file)
    (car (split-string (buffer-string) "\n"))))

(defun lexbind-p3-acceptance-cookie-files (dir)
  "Return the sorted names of the .el files in DIR carrying the cookie.

The cookie counts only on the FIRST line: that is where the byte
compiler's `byte-compile-lexbind-cookie-p' looks for it, and where the
loader looks for it too."
  (let (result)
    (dolist (file (directory-files dir t "\\.el\\'"))
      (when (string-match "lexical-binding:[ \t]*t"
                          (lexbind-p3-acceptance-first-line file))
        (push (file-name-nondirectory file) result)))
    (sort result 'string<)))

(defun lexbind-p3-acceptance-load-ok (file)
  "Load FILE and return non-nil when it loads without erroring."
  (condition-case err
      (progn (load file nil t) t)
    (error
     (message "loading %s failed: %s" file (error-message-string err))
     nil)))

(defun lexbind-p3-acceptance-delete-tree (dir)
  "Delete DIR and its contents, recursively.

XEmacs's `delete-directory' takes no RECURSIVE argument, so the tree
has to be emptied first."
  (when (file-directory-p dir)
    (dolist (file (directory-files dir t))
      (unless (member (file-name-nondirectory file) '("." ".."))
        (if (and (file-directory-p file) (not (file-symlink-p file)))
            (lexbind-p3-acceptance-delete-tree file)
          (delete-file file))))
    (delete-directory dir)))

(defun lexbind-p3-acceptance-compile (file)
  "Byte-compile FILE and return the .elc path, or nil on failure.

FILE is expected to live in a scratch directory, so the .elc lands
there too and the build tree is untouched."
  (condition-case err
      (if (byte-compile-file file)
          (let ((elc (expand-file-name
                      (concat (file-name-nondirectory file) "c")
                      (file-name-directory file))))
            (and (file-exists-p elc) elc))
        (message "byte-compiling %s reported a compilation error" file)
        nil)
    (error
     (message "byte-compiling %s failed: %s" file (error-message-string err))
     nil)))

(defun lexbind-p3-acceptance-check-file (name lisp-dir)
  "Check the acceptance-set file NAME, found in LISP-DIR.

Byte-compiles it, then loads it stock and byte-compiled.  For the
files whose cookie is inert, also assert that the load left the file's
entry point defined."
  (let* ((source (expand-file-name name lisp-dir))
         (scratch (file-name-as-directory (make-temp-file "lexbind-p3-" t)))
         (copy (expand-file-name name scratch))
         (elc nil)
         (entry (cdr (assoc name lexbind-p3-inert-files))))
    (unwind-protect
        (progn
          (copy-file source copy)

          ;; (a) the byte-compile guard
          (setq elc (lexbind-p3-acceptance-compile copy))
          (Assert elc
                  name
                  (format "the acceptance-set file %s byte-compiles" name))

          ;; (b) the stock load
          (Assert (lexbind-p3-acceptance-load-ok source)
                  name
                  (format "the acceptance-set file %s loads stock" name))

          ;; (c) the byte-compiled load
          (Assert (lexbind-p3-acceptance-load-ok elc)
                  name
                  (format "the acceptance-set file %s loads byte-compiled" name))

          ;; (d) the load proof for the files whose cookie is inert
          (when entry
            (Assert (fboundp entry)
                    name
                    (format "the inert file %s leaves %s defined" name entry))))
      (lexbind-p3-acceptance-delete-tree scratch))))

(defun lexbind-p3-acceptance-run ()
  "Run the P3 acceptance-set checks over the lisp/ cookie files."
  (let* ((lisp-dir (lexbind-p3-acceptance-lisp-dir))
         (found (lexbind-p3-acceptance-cookie-files lisp-dir)))
    ;; Pin the build's lisp/ ahead of anything installed, so a shadowing
    ;; package in the xemacs-packages tree cannot serve a different
    ;; cl-lib.el to the loads below.
    (setq load-path (cons lisp-dir load-path))

    ;; The cookie set is derived from the tree, so a file that gains or
    ;; loses the cookie cannot slip past the guard unnoticed.
    (Assert (equal found lexbind-p3-acceptance-files)
            'cookie-set
            "the lisp/ files carrying the lexical-binding cookie are exactly the acceptance set")

    (dolist (name lexbind-p3-acceptance-files)
      (lexbind-p3-acceptance-check-file name lisp-dir))))

(lexbind-p3-acceptance-run)

;;; lexbind-p3-acceptance-tests.el ends here
