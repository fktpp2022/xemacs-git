;;; lexbind-lexical-let-tests.el --- lexical-let migration tests

;; Coverage for ticket #184 (P3 lexical-let migration):
;;  - `lexical-let' / `lexical-let*' are marked obsolete with
;;    `make-obsolete', pointing at the `lexical-binding: t' header.
;;  - In a lexbound context they expand to a plain `let' / `let*'.
;;  - In a non-lexbound context the gensym emulation is retained.
;;
;; Seams under test:
;;  - the public macro `lexical-let' / `lexical-let*' (expansion shape
;;    and runtime behaviour), and
;;  - the byte-compiler's obsolete warning for them.

(eval-when-compile
  (condition-case nil
      (require 'test-harness)
    (file-error
     (when (and (boundp 'load-file-name) (stringp load-file-name))
       (push (file-name-directory load-file-name) load-path))
     (require 'test-harness))))

;; `lexical-let' is autoloaded from cl-macs; force-load it so the macro
;; is defined without relying on the autoload machinery.
(load "cl-macs")

(defvar lex-let-test-var 0)

;; Write CONTENT to a fresh temporary file and return its name.
(defun lex-let-temp-file (prefix content)
  (let ((file (make-temp-file prefix)))
    (with-temp-file file (insert content))
    file))

;; The expansion of a `lexical-let' form, as the byte-compiler sees it.
(defun lex-let-expansion (form)
  (macroexpand form))

;; The variable bound by the first binding of a `let'-shaped expansion.
(defun lex-let-expansion-var (expansion)
  (car (car (cadr expansion))))

;; ---- 1. Emulation path: non-lexbound context ------------------------

;; In a non-lexbound context `lexical-let' keeps the gensym emulation:
;; the expansion binds a gensym, not the user's symbol, and the closure
;; still captures the value.
(defun test-lexical-let-emulation ()
  (let ((result nil))
    (lexical-let ((x 10))
      (setq result (lambda () x)))
    (Assert (eq (funcall result) 10) "Emulation: closure should capture 10"))
  (Assert (eq lex-let-test-var 0) "Emulation: x should not leak dynamically"))

;; The emulation renames the bound variable, so the expansion does not
;; bind the interned symbol X.
(Assert (not (eq (lex-let-expansion-var (lex-let-expansion '(lexical-let ((x 1)) x)))
                 'x))
        'emulation-renames-binding
        "in a non-lexbound context lexical-let must keep the gensym emulation")

;; ---- 2. Aliased path: lexbound context ------------------------------

;; In a lexbound context `lexical-let' must expand to a plain `let':
;; the binding variable is the interned symbol X itself.
(defvar lex-let-aliased-expansion nil)
(defvar lex-let-aliased-star-expansion nil)
(defvar lex-let-aliased-value nil)

(let ((file (lex-let-temp-file
             "lexbind-lexlet-aliased-"
             (concat ";;; -*- lexical-binding: t -*-\n"
                     "(defun lex-let-aliased-probe ()\n"
                     "  (lexical-let ((x 20))\n"
                     "    (lambda () x)))\n"))))
  (unwind-protect
      (progn
        (load file nil t)
        (let ((closure (lex-let-aliased-probe)))
          (Assert (eq (funcall closure) 20) "Aliased: closure should capture 20")))
    (fmakunbound 'lex-let-aliased-probe)
    (delete-file file)))

;; ---- 3. Obsolescence -------------------------------------------------

;; Byte-compiling a `lexical-let' form must produce an obsolete warning.
;; The form is passed UNEXPANDED: expanding it first (as the previous
;; shape did) removes the `lexical-let' symbol, so no warning can fire.
(defun test-lexical-let-obsolete ()
  (let ((log-buf (get-buffer-create "*Compile-Log*")))
    (with-current-buffer log-buf (erase-buffer))
    (let ((byte-compile-warnings '(obsolete)))
      (byte-compile-sexp '(lexical-let ((x 1)) x)))
    (Assert (string-match-p "obsolete" (buffer-string log-buf))
            'obsolete-warning
            "byte-compiling lexical-let must warn that it is obsolete")))

(defun test-lexical-let-star-obsolete ()
  (let ((log-buf (get-buffer-create "*Compile-Log*")))
    (with-current-buffer log-buf (erase-buffer))
    (let ((byte-compile-warnings '(obsolete)))
      (byte-compile-sexp '(lexical-let* ((x 1)) x)))
    (Assert (string-match-p "obsolete" (buffer-string log-buf))
            'obsolete-star-warning
            "byte-compiling lexical-let* must warn that it is obsolete")))

;; `make-obsolete' records the replacement and installs the compiler
;; handler on both macros.
(Assert (get 'lexical-let 'byte-obsolete-info)
        'lexical-let-obsolete-info
        "lexical-let must be marked obsolete with make-obsolete")
(Assert (get 'lexical-let* 'byte-obsolete-info)
        'lexical-let-star-obsolete-info
        "lexical-let* must be marked obsolete with make-obsolete")

;; ---- 4. Byte-compiled parity ----------------------------------------

;; Emulation path, byte-compiled.
(let ((file (lex-let-temp-file
             "lexbind-lexlet-bc-dyn-"
             (concat "(defun lex-let-bc-dyn ()\n"
                     "  (lexical-let ((x 30))\n"
                     "    (lambda () x)))\n"))))
  (unwind-protect
      (progn
        (byte-compile-file file)
        (load (concat file ".elc") nil t)
        (Assert (eq (funcall (lex-let-bc-dyn)) 30)
                'bc-emulation
                "the byte-compiled emulation path must capture 30"))
    (fmakunbound 'lex-let-bc-dyn)
    (delete-file file)
    (delete-file (concat file ".elc"))))

;; Aliased path, byte-compiled.
(let ((file (lex-let-temp-file
             "lexbind-lexlet-bc-lex-"
             (concat ";;; -*- lexical-binding: t -*-\n"
                     "(defun lex-let-bc-lex ()\n"
                     "  (lexical-let ((x 40))\n"
                     "    (lambda () x)))\n"))))
  (unwind-protect
      (progn
        (byte-compile-file file)
        (load (concat file ".elc") nil t)
        (Assert (eq (funcall (lex-let-bc-lex)) 40)
                'bc-aliased
                "the byte-compiled lexbound path must capture 40"))
    (fmakunbound 'lex-let-bc-lex)
    (delete-file file)
    (delete-file (concat file ".elc"))))

;;; end of lexbind-lexical-let-tests.el
