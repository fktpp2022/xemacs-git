;;; timer.el --- Minimal GNU-compatible timer shim for XEmacs
;;; Copyright (C) 2026 XEmacs Development Team

(provide 'timer)
(require 'itimer)

(defvar timer--counter 0
  "Monotonic counter for unique itimer names.")

(defun timer-parse-secs (time-val)
  "Convert TIME-VAL to a number of seconds.
TIME-VAL can be a number, t (meaning now), or a string like \"2 hours\",
\"10 minutes\", \"5 seconds\". Returns seconds as a number."
  (cond
   ((numberp time-val) time-val)
   ((eq time-val t) 0)
   ((stringp time-val)
    (let* ((trimmed (string-trim time-val))
           (m (string-match "^\\([0-9.]+\\)[ \t]*\\([a-zA-Z ]+\\)$" trimmed)))
      (if (not m)
          (error "Invalid timer time string: %s" time-val)
        (let* ((val (string-to-number (match-string 1 trimmed)))
               (unit (string-trim (match-string 2 trimmed))))
          (cond
           ((string-match-p "hour" unit) (* val 3600))
           ((string-match-p "min" unit) (* val 60))
           ((string-match-p "sec" unit) val)
           (t (error "Unknown time unit in timer string: %s" unit)))))))
   (t (error "Invalid type for run-at-time SECS: %S" time-val))))

;;;###autoload
(defun run-at-time (secs repeat function &rest args)
  "Schedule FUNCTION with ARGS to run after SECS seconds.
SECS can be a number, t, or a string (e.g., \"2 hours\").
REPEAT is nil (one-shot) or a number of seconds for repetition.
Returns a timer object (XEmacs itimer)."
  (let* ((seconds (timer-parse-secs secs))
         (restart (if (numberp repeat) repeat nil))
         (with-args (if args t nil)))
    (start-itimer
     (format "run-at-time-%d" (setq timer--counter (1+ timer--counter)))
     function
     seconds
     restart
     nil
     with-args
     args)))

;;;###autoload
(defun cancel-timer (timer)
  "Cancel the timer object TIMER."
  (delete-itimer timer))

;;;###autoload
(defun timerp (object)
  "Return non-nil if OBJECT is a timer."
  (itimerp object))
