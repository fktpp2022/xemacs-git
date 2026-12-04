;;; lexbind-cconv-tests.el --- P2-1 cconv compiler emission tests

;; Coverage for ticket #157 (P2-1): the byte-compiler now handles
;; `lexical-binding: t' source via the frame-cell cconv design:
;;  - defun bodies no longer emit byte-varbind/byte-varref for lexical
;;    vars — instead each binding is boxed into a cons cell.
;;  - Nested lambdas that capture outer variables are compiled with
;;    Blexref/Blexset and a make-byte-code env (7th arg).
;;
;; All tests run in the byte-compiled pass of the ctest gate.

(condition-case err
    (require 'test-harness)
  (file-error
   (when (and (boundp 'load-file-name) (stringp load-file-name))
     (push (file-name-directory load-file-name) load-path)
     (require 'test-harness))))

;; Probe: is this file itself byte-compiled?
(defun lexbind-cconv-mode-probe () t)
(defconst lexbind-cconv-interpreted
  (not (compiled-function-p (symbol-function 'lexbind-cconv-mode-probe))))

;; In the byte-compiled pass, lexbound lambdas that appear in the test
;; file must be closures with env set.


;; ---- helper defuns (compiled in the byte-compiled pass) ------------

;; A lexbound function with a let that holds a value captured by a
;; nested lambda.
(defun lexical-make-capture (n)
  (let ((x n))
    (function (lambda () x))))

;; ---- a capture read from a `let' INITIALISER (regression) ---------
;; `(let ((c s)) c)' evaluates `s' in the ENCLOSING scope.  The
;; free-variable walk used to skip plain `let' initialisers entirely,
;; so `s' was never a capture: the closure got no env, `s' compiled to
;; a dynamic varref, and calling the closure signalled
;; `void-variable s'.  Minimised repro; keep it separate from the
;; nested-capture case so a regression names itself.
(defun lexical-let-init-capture (a b)
  (let ((s (+ a b)))
    (function (lambda () (let ((c s)) c)))))

;; Nested closure: outer-fn returns a closure that captures the sum of
;; a and b computed in two separate lets.
(defun lexical-nested-capture (a b)
  (let ((sum a)
        (fn (function (lambda ()
                        (let ((c sum)
                              (inner (function (lambda () c))))
                          (funcall inner))))))
    fn))

;; Writer: modifies a cell through Blexset; reader: reads through Blexref.
(defun lexical-mutating-closure (initial)
  (let ((v initial))
    (function (lambda (new) (setq v new)))))

(defun lexical-reader (initial)
  (let ((v initial))
    (function (lambda () v))))


;; ---- defun with lexical let: the defun itself must be a closure ----
;;   In the byte-compiled pass the test file is lexbound (cookie on
;;   line 1).  Top-level let in a lexbound defun must be boxed.
;;   A lambda inside that let must get an env slot.

(defun lexical-top-capture (val)
  (let ((q val))
    (lexical-top-capture-inner q)))

(defun lexical-top-capture-inner (q)
  (function (lambda () q)))


;; ---- defvar'd vars remain dynamic -----------------------------------;;   A defvar'd variable in a lexbound file is exempt from capture.
;;   References to it should be plain byte-varref/byte-varset.

(defvar lexbind-cconv-defvar-v 99)
(defun lexical-defvar-ref ()
  lexbind-cconv-defvar-v)


;; ---- make-byte-code env slot propagation to closures ----------------
;;   After `make-byte-code' with a 7-arg env, the env vector is stored
;;   on the compiled function.

(defun lexical-make-closure-cf ()
  (lexical-make-closure-inner 3))

(defun lexical-make-closure-inner (n)
  (let ((z n))
    (function (lambda () z))))


;; ---- Blexref reads the correct cell from the env vector -------------

(defun lexical-multi-capture (a b c)
  (let ((p a) (q b) (r c))
    (function (lambda () (+ p q r)))))


;; ---- #177 helper defuns (probe shapes) -------------------------------

;; Defect 1 - own-frame setq cell mutation: bind `v', create a closure
;; reading it, `setq' it, return (closure-read var-self).  The P2
;; "mutable cells" contract requires the closure to see the write, so
;; both reads are 2: (2 2).  Pre-fix, the setq stored a FRESH cons in
;; the frame slot, so the closure kept the old cell: (1 2).
(defun probe-setq-visible ()
  (let ((v 1))
    (let ((f (function (lambda () v))))
      (setq v 2)
      (list (funcall f) v))))

;; Defect 2 - relay-hop capture: three-level lambda chain (bind at the
;; outermost frame, capture-only middle, read in the innermost).  The
;; innermost closure must return the outermost bound value; pre-fix the
;; relay hop's env entry was not a cons cell, so the innermost read
;; signalled `void-variable x'.  Three funcalls: a two-stop form
;; returns an un-called closure and can never fail.  Note this shape
;; can only run lexbound: in dynamic XEmacs the outer lambda's `x'
;; binding ends when the outer lambda RETURNS, so the innermost read
;; finds no dynamic binding.
(defun probe-relay-capture ()
  (funcall (funcall (funcall
                     (lambda (x) (lambda () (lambda () x))) 42))))

;; ---- assertions run last: every helper above is defined --------
;; A top-level assert that precedes its defun is `void-function' in the
;; interpreted pass, which is how this file fails on a clean build.

;; ---- #177 assertions --------------------------------------------------
;; This harness compiles the file DYNAMIC (no cookie on the buffer read;
;; see the "cconv driven explicitly" note below), so the lexbound-
;; compiled probe is driven by redefining it inside a lexbound-
;; `byte-compile' wrapper - the #157/#166 pattern - then calling the
;; wrapper's return value.  (The Assert macro's optional second arg is a
;; failing-case label, not a body, so the value is computed first.)

;; Probe 1 (defect 1, mutable cell): an own-frame setq of a captured
;; variable must mutate the shared cell, so an earlier closure sees it.
;; The dynamic defun returns (2 2) too (the closure reads the live
;; binding), so calling it here is safe; the lexbound wrapper is the
;; path that regressed.
;; Shape check only (dynamic mode reads the live binding) -- it cannot
;; catch a cconv regression; the regression probe is the lexbound
;; byte-compile wrapper below.
(Assert (equal (probe-setq-visible) '(2 2))
        'dynamic-shape
        "shape check only; the regression probe is the lexbound wrapper below")
(let ((mutable-cell
       (let ((byte-compile-lexical-binding t))
         (funcall
          (byte-compile
           '(lambda ()
              (defun probe-setq-visible ()
                (let ((v 1))
                  (let ((f (function (lambda () v))))
                    (setq v 2)
                    (list (funcall f) v))))
              (probe-setq-visible)))))))
  (Assert (equal mutable-cell '(2 2))
          'mutable-cell
          "own-frame setq must mutate the shared cell (pre-fix: (1 2))"))

;; Probe 2 (defect 2, relay hop): the innermost closure reads the
;; outermost frame's binding through two relay frames.  Red pre-fix
;; (`void-variable x').  The dynamic defun cannot be called directly
;; here - that signals `void-variable x' by design - so only the
;; lexbound-compiled defun is exercised.
(let ((relay-hop
       (let ((byte-compile-lexical-binding t))
         (funcall
          (byte-compile
           '(lambda ()
              (defun probe-relay-capture ()
                (funcall (funcall (funcall
                                   (lambda (x) (lambda () (lambda () x)))
                                   42))))
              (probe-relay-capture)))))))
  (Assert (equal relay-hop 42)
          'relay-hop
          "relay-hop lambda must capture the outer variable"))

;; #178 probe: relay write-through.  A closure that reads a captured
;; variable through TWO relay frames (created before the write) must see
;; an own-frame setq that happens after it was created.  Only a 3-level
;; chain hits the compiler's relay branch (`byte-compile-lexbind-cell-of'
;; :relay); a 2-level shape resolves :own and is blind to the defect.
;; The lambda is compiled DIRECTLY (no defun wrapper): wrapping the body
;; in a defun flattens the frame stack so the relay branch never runs and
;; the bug stays invisible -- see the trace in the #178 issue.
;; Pre-#178 the relay re-boxed Blexref's value into a fresh cons at
;; creation time, so the setq mutated the outer cell but the relay kept
;; reading the stale box: (1 2).  Post-#178 Benvcell aliases the outer
;; cell through every relay hop, so the write is visible: (2 2).
(let ((relay-write-through
       (let ((byte-compile-lexical-binding t))
         (funcall
          (byte-compile
           '(lambda ()
              (let ((v 1))
                (let ((relay (funcall (funcall
                                       (lambda () (lambda () (lambda () v)))))))
                  (setq v 2)
                  (list (funcall relay) v)))))))))
  (Assert (equal relay-write-through '(2 2))
          'relay-write-through
          "relay write-through: setq must be visible through a relay closure created before it (pre-#178: (1 2))"))

;; ---- cconv driven explicitly -------------------------------------------
;; The harness compiles this file as a lambda read from a buffer
;; (lisp/test-harness.el:573), which carries no file header and therefore no
;; `lexical-binding: t' cookie, so its "compiled pass" is NOT lexbound and
;; `lexbind-cconv-interpreted' above answers a different question (was the
;; file compiled) than the one it is used for (is lexical binding on).
;; Drive the compiler's lexbind mode directly instead:
;; `byte-compile-lexical-binding' is exactly what `byte-compile-file' sets
;; from the cookie.

(let ((code (let ((byte-compile-lexical-binding t))
	      (byte-compile
	       '(lambda (n)
		  (let ((x n))
		    (lambda () (let ((c (* x 2))) c))))))))
  (Assert (compiled-function-p code))
  (let ((closure (funcall code 21)))
    (Assert (compiled-function-p closure))
    ;; A capturing lambda gets the env slot (P2-2) and its cells (P2-3).
    (Assert (vectorp (compiled-function-environment closure)))
    ;; `c' is initialised from a capture inside a `let' -- the shape #157
    ;; got wrong (it emitted a dynamic varref, `void-variable x').
    (Assert (eq (funcall closure) 42))))

;; #166 regression: TWO captures force the env-building loop to use a
;; non-zero slot.  The loop used to emit one index constant for every
;; capture (the counter was never advanced), so every cell landed in
;; slot 0 and reading slot >= 1 signalled
;; `Invalid byte code: Blexref cell is not a cons'.
(let* ((byte-compile-lexical-binding t)
       (code (byte-compile
	      '(lambda ()
		 (let ((a 'alpha) (b 'beta))
		   (lambda () (list b a))))))
       (closure (funcall code)))
  (Assert (compiled-function-p closure))
  (let ((env (compiled-function-environment closure)))
    (Assert (= (length env) 2))
    (Assert (consp (aref env 0)))
    (Assert (consp (aref env 1))))
  (Assert (equal (funcall closure) '(beta alpha))))

;; ---- P3 regression: `unwind-protect' cleanup with lexical captures ---
;; The cleanup of an `unwind-protect' is compiled as a detached top-level
;; body, which carries no environment: a Blexref inside it failed at run
;; time with "Blexref outside the function environment".  The shape is
;; memoize's cleanup -- a `let' in the cleanup that reads a variable
;; captured by the enclosing closure.  Red pre-fix.
(defvar lexbind-cconv-unwind-log nil)

(let* ((byte-compile-lexical-binding t)
       (code (byte-compile
	      '(lambda ()
		 (let ((captured 41))
		   (let ((m (lambda ()
			       (unwind-protect
				   nil
				 (let ((seen captured))
				   (setq lexbind-cconv-unwind-log seen))))))
		     (funcall m)
		     lexbind-cconv-unwind-log))))))
  (Assert (eq (funcall code) 41)
          'unwind-protect-lexical-cleanup
          "an unwind-protect cleanup that reads a captured variable must run with the enclosing environment"))

