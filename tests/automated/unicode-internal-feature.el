;;; unicode-internal-feature.el --- smoke test for the unicode-internal feature
;; The `unicode-internal' feature must be provided exactly when the build
;; selected the UTF-8 internal representation.  A build that advertises
;; --with-unicode-internal without providing the feature (or the other way
;; round) is misconfigured, so this smoke test grades both directions and
;; stays green in the old-Mule configuration.

(if (featurep 'unicode-internal)
    (if (string-match-p "--with-unicode-internal" system-configuration-options)
        (message "PASS")
      (error "FAIL: unicode-internal feature provided but build not configured with it"))
  (if (string-match-p "--with-unicode-internal" system-configuration-options)
      (error "FAIL: build configured with unicode-internal but feature not provided")
    (message "PASS")))
