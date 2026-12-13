;;; unicode-internal-feature.el --- smoke test for the unicode-internal feature
;; The `unicode-internal' feature is provided unconditionally: the
;; internal text representation is always the UTF-8 unicode-internal one
;; (ADR 0006), and the old-Mule build was removed by ticket 217.  This
;; smoke test grades that promise.

(if (featurep 'unicode-internal)
    (message "PASS")
  (error "FAIL: unicode-internal feature not provided"))
