;; GUI probe: time (require 'cnfonts) with a real device present.
(setq standard-output 'external-debugging-output)
(condition-case err
    (progn
      (write-region (format "%.3f start\n" (float-time)) nil "/tmp/wf286/req-gui.log" t)
      (require 'cnfonts-xemacs)
      (add-to-list 'load-path "/tmp/wf286/home1/.emacs.d/elpa/cnfonts-20251223.636/")
      (write-region (format "%.3f path-set\n" (float-time)) nil "/tmp/wf286/req-gui.log" t)
      (let ((t0 (float-time)))
	(require 'cnfonts)
	(write-region (format "%.3f cnfonts-required: %.3f\n" (float-time)
			      (- (float-time) t0))
		      nil "/tmp/wf286/req-gui.log" t))
      (write-region (format "%.3f done\n" (float-time)) nil "/tmp/wf286/req-gui.log" t)
      (kill-emacs 0))
  (error
   (write-region (format "ERROR %S\n" err) nil "/tmp/wf286/req-gui.log" t)
   (kill-emacs 1)))
