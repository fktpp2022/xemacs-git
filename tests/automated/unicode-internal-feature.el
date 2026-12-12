(if (featurep 'unicode-internal)
    (message "PASS")
  (error "FAIL: unicode-internal feature not provided"))
