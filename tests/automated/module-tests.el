;;; module-tests.el --- Tests for dynamic module loading

;; Copyright (C) 2026 Free Software Foundation, Inc.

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

;; Load every module CMake built, assert each provides its feature, and
;; exercise the base64/zlib functions.  Module libraries live in build/lib;
;; see docs/agents/modules.md.

;;; Code:

(eval-when-compile
  (condition-case nil
      (require 'test-harness)
    (file-error
     (push "." load-path)
     (when (and (boundp 'load-file-name) (stringp load-file-name))
       (push (file-name-directory load-file-name) load-path))
     (require 'test-harness))))

(let* ((module-load-path
        (cons (expand-file-name "../lib" invocation-directory)
              module-load-path))
       (modules (split-string-by-char
                 (or (getenv "XEMACS_TEST_MODULES") "base64") ?,)))
  (Assert (member "base64" modules))
  (dolist (module modules)
    (unless (equal module "")
      (load-module module)
      (Assert (featurep (if (equal module "canna_api")
                            'CANNA
                          (intern module))))))

  (Assert (equal (base64-encode "hello") "aGVsbG8="))
  (Assert (equal (base64-decode "aGVsbG8=") "hello"))
  (Assert (stringp (documentation 'base64-encode)))

  (when (member "zlib" modules)
    (Assert (fboundp 'compress))
    (Assert (fboundp 'decompress))))

;;; module-tests.el ends here
